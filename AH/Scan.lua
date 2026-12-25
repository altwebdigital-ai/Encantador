-- Encantador - motor da aba "Desencantar" da casa de leiloes. Sem tela: a aba
-- (UI/AHTab.lua) e a pagina Compras so leem e chamam. Contrato: docs/arq/30-ah.md.
--
-- 1. PROCURAR (clique): "completa" le armas e armaduras do mais barato pro mais
--    caro; "rapida" le so a lista salva e os candidatos do Mercador; "lista" so
--    a lista. Conta de cada linha: materiais esperados x preco de venda, menos
--    a taxa da AH, menos o preco pedido = lucro ESTIMADO.
-- 2. CONFERIR (clique na linha): busca aquele item ao vivo, refaz a conta com o
--    link de verdade de cada leilao e monta uma cotacao de poucos segundos.
-- 3. COMPRAR (outro clique): confere que e o MESMO leilao pelo MESMO preco e so
--    entao chama PlaceBid, uma vez. Nada e buscado ou comprado sem clique, um
--    clique compra no maximo um leilao, e nada e tentado de novo sozinho.
--
-- As respostas da AH nao dizem de quem e a busca. Por isso: esperamos o
-- Mercador e o Auctionator terminarem, e uma busca que nao e nossa no meio da
-- leitura para tudo ("outra busca").
--
-- Estado interno (S): job = leitura em andamento, check = conferencia, quote =
-- cotacao na tela, buy = compra esperando resposta. So um dos quatro por vez.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Scan = {}
NS.Scan = Scan

local DEFAULTS = {
    q2 = true, q3 = true, q4 = false,   -- qualidades procuradas
    weapon = true, armor = true,
    minProfit = 2000,       -- lucro minimo por item, em cobre
    minROI = 20,            -- retorno minimo, em %
    maxPrice = 0,           -- maximo por item (0 = sem limite)
    maxLoss = 100,          -- maior chance aceita de perder dinheiro, em %
    minSales = 0,           -- o material principal vende isto por dia
    maxStockDays = 0,       -- o material mais lento leva ate isto pra vender (0 = desligado)
    quoteSeconds = 8,       -- validade da cotacao
    budget = 0,             -- maximo por sessao (0 = sem limite)
    pages = 30, perMinute = 60,
    sound = true, tab = true,
    view = "achados", sortKey = "profit", sortDesc = true,
    list = {},              -- [chave] = { id, ilvl, suffix, max, name, quality, added, src }
    bought = {},            -- compras, da mais velha pra mais nova
    lastScan = {},          -- { t, seen, found, mode, pages }
}
NS.Defaults("ah", DEFAULTS)
-- Contas da sessao, por personagem: sobrevivem ao /reload, zeram no login.
NS.Defaults("ahSessao", {
    spent = 0,              -- cobre gasto em compras confirmadas
    skip = {},              -- [auctionID] = true: nao oferecer mais
    unsure = {},            -- [auctionID] = lance sem confirmacao (doubt = conta no orcamento)
}, true)

local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local WEAPON, ARMOR = 2, 4
local BROWSE_TIMEOUT, CHECK_TIMEOUT, BUY_TIMEOUT, BATCH_TIMEOUT = 10, 10, 12, 6
local BUSY_TIMEOUT = 30
local SLICE, SLICE_WAIT = 100, 0.02
local REVALUE_SLICE = 300
local KEYS_PER_BATCH, KEYS_MAX, KEY_PAGES, CHECK_PAGES = 100, 500, 4, 3
local GAP_MIN, GAP_MAX, KEPT_FOR_CLICKS = 0.3, 2, 5
local FOREIGN_ROWS = 20
local MAX_DROPS = 5
local OLD_PRICE = 72                    -- horas
local LIST_MAX, BOUGHT_MAX = 500, 500
local LAST_WORN_SLOT = 19
local MAIL_GRACE = 3                    -- segundos: a bolsa pode mudar depois de fechar o correio
local KEEP_DAYS = 30 * 24 * 3600
local EPSILON = 1e-9

-- limites das opcoes numericas: { minimo, maximo }
local RANGE = {
    minProfit = { 0, 1e9 }, minROI = { 0, 500 }, maxPrice = { 0, 1e10 }, maxLoss = { 0, 100 }, minSales = { 0, 1e6 },
    maxStockDays = { 0, 1e4 }, quoteSeconds = { 5, 15 }, budget = { 0, 1e11 }, pages = { 1, 100 }, perMinute = { 20, 90 },
}

local S = {
    ahOpen = false, text = "", stopReason = nil, startedAt = 0,
    rows = {}, byKey = {}, found = 0, done = 0, total = 0, pages = 0, kind = nil,
    job = nil, check = nil, quote = nil, buy = nil, next = nil, ticker = nil,
    listRows = {}, absent = {},
    rowOf = {},             -- [auctionID] = linha do lance (so desta carga)
}

-------------------------------------------------------------------------------
-- Leitura segura
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function Positive(v)
    v = Num(v)
    if not v then return nil end
    v = floor(v + 0.5)
    return v >= 1 and v or nil
end

local function ID(v)
    v = Num(v)
    return v and v >= 1 and v == floor(v) and v or nil
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Table(v)
    if NS.IsSecret(v) or type(v) ~= "table" then return nil end
    return v
end

local function Sec()
    local db = NS.DB()
    if type(db.ah) ~= "table" then db.ah = NS.Copy(DEFAULTS) end
    return db.ah
end

local function Opt(key)
    local range = RANGE[key]
    return min(range[2], max(range[1], Num(Sec()[key]) or DEFAULTS[key]))
end

local function On(key)
    local v = Sec()[key]
    if type(v) ~= "boolean" then return DEFAULTS[key] end
    return v
end

local function Session()
    local char = NS.Char()
    if type(char.ahSessao) ~= "table" then char.ahSessao = {} end
    local s = char.ahSessao
    if type(s.skip) ~= "table" then s.skip = {} end
    if type(s.unsure) ~= "table" then s.unsure = {} end
    s.spent = max(0, Num(s.spent) or 0)
    return s
end

-- Lance mandado e nunca confirmado, ou nil (registro torto nao conta).
local function Unsure(auctionID)
    local bid = Session().unsure[auctionID]
    if type(bid) ~= "table" or not Positive(bid.price) or not ID(bid.id) then return nil end
    bid.auctionID = auctionID
    return bid
end

-- Ouro que pode ter saido sem a AH confirmar.
local function Doubt()
    local sum = 0
    for auctionID in pairs(Session().unsure) do
        local bid = Unsure(auctionID)
        if bid and bid.doubt ~= false then sum = sum + bid.price end
    end
    return sum
end

local function Skipped(auctionID)
    if Session().skip[auctionID] then return true end
    local bid = Unsure(auctionID)
    return bid ~= nil and bid.doubt ~= false
end

local function AH() return _G.C_AuctionHouse end
local function clock() return NS.Clock() end

-- chama uma funcao do jogo; erro ou valor secreto viram nil
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

-- Quem comprou. No Forever o primeiro nome se repete entre personagens da mesma conta e o reino vem
-- vazio: o identificador unico do personagem vem primeiro, depois o nome completo.
local function Me()
    local guid = UnitGUID and Text(UnitGUID("player"))
    if guid then return guid end
    local full = NS.People and NS.People.Me and select(2, NS.Safe(NS.People.Me))
    if Text(full) then return Text(full) end
    local realm = GetRealmName and Text(GetRealmName()) or "?"
    return tostring(Text(NS.Player()) or "?") .. "-" .. realm
end

-------------------------------------------------------------------------------
-- Texto e sinal
-------------------------------------------------------------------------------
local CountFound

local function Notify()
    -- lendo a AH inteira: menos avisos, cada um refaz a contagem
    NS.Debounce("scan.sinal", S.job and 0.3 or 0.1, function()
        S.found = CountFound()
        NS.Emit("SCAN")
    end)
end

local function Say(text, ...)
    S.text = NS.T(text, ...)
    Notify()
    return S.text
end

local function Refuse(text, ...)
    return false, Say(text, ...)
end

local function BuysChanged()
    NS.Debounce("scan.compras", 0.1, function() NS.Emit("COMPRAS_DE") end)
    Notify()
end

-------------------------------------------------------------------------------
-- Dados de item chegando: lotes de 50 a cada 0.25 s, desiste apos 10 s sem
-- progresso. fn() devolve true quando conseguiu o que queria; quem nao
-- conseguiu continua esperando o evento do jogo.
-------------------------------------------------------------------------------
local Load = { wait = {}, queue = {}, head = 1, asked = {}, count = 0, running = false, last = 0 }
local LOAD_BATCH, LOAD_EVERY, LOAD_GIVE_UP = 50, 0.25, 10

local function Arrive(rawID)
    local id = ID(rawID)
    local waiting = id and Load.wait[id]
    if not waiting then return end
    local left = {}
    for _, fn in ipairs(waiting) do
        local ok, done = NS.Safe(fn)
        if ok and not done then left[#left + 1] = fn end
    end
    if #left == 0 then
        Load.wait[id] = nil
        Load.count = Load.count - 1
        Load.last = clock()
    else
        Load.wait[id] = left
    end
end

local function RequestItem(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local function Pump()
    -- o que foi pedido na rodada passada pode ter chegado sem evento
    local asked = Load.asked
    Load.asked = {}
    for _, id in ipairs(asked) do Arrive(id) end
    local n = 0
    while n < LOAD_BATCH and Load.head <= #Load.queue do
        local id = Load.queue[Load.head]
        Load.head = Load.head + 1
        if Load.wait[id] then
            RequestItem(id)
            Load.asked[#Load.asked + 1] = id
            n = n + 1
        end
    end
    if Load.head > #Load.queue then Load.queue, Load.head = {}, 1 end
    if n > 0 then Load.last = clock() end
    if Load.count == 0 or clock() - Load.last >= LOAD_GIVE_UP then
        Load.running = false
        Notify()
        return
    end
    NS.After(LOAD_EVERY, Pump)
end

local function Need(id, fn)
    local waiting = Load.wait[id]
    if not waiting then
        waiting = {}
        Load.wait[id] = waiting
        Load.count = Load.count + 1
        Load.queue[#Load.queue + 1] = id
    elseif not Load.running then
        Load.queue[#Load.queue + 1] = id
    end
    waiting[#waiting + 1] = fn
    if not Load.running then
        Load.running, Load.last = true, clock()
        NS.After(0, Pump)
    end
end

NS.On("GET_ITEM_INFO_RECEIVED", function(_, id) Arrive(id) end)
NS.On("ITEM_KEY_ITEM_INFO_RECEIVED", function(_, id) Arrive(id) end)

-------------------------------------------------------------------------------
-- O item de uma linha
-------------------------------------------------------------------------------
-- classe, lugar, subclasse (disponivel sem carregar o item)
local function Instant(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, _, _, _, equipLoc, _, classID, subclassID = pcall(get, id)
    if ok then return Num(classID), Text(equipLoc), Num(subclassID) end
end

local function IsGear(classID) return classID == WEAPON or classID == ARMOR end

local function CleanKey(key, id)
    return { itemID = id, itemLevel = max(0, Num(key.itemLevel) or 0), itemSuffix = Num(key.itemSuffix) or 0,
        battlePetSpeciesID = Num(key.battlePetSpeciesID) or 0 }
end

local function KeyString(key)
    return string.format("%d:%d:%d", key.itemID, key.itemLevel, key.itemSuffix)
end

local function KeyInfo(key)
    local A = AH()
    return Table(Ask(A and A.GetItemKeyInfo, key))
end

-- { id, quality, classID, subclassID, ilvl, equipLoc } pro DE, ou nil (carregando)
local function BuildItem(id, ilvl, quality, classID)
    local class, equipLoc, subclassID = Instant(id)
    local info = NS.ItemInfo(id)
    classID = Num(classID) or class or (info and info.classID)
    quality = Num(quality) or (info and info.quality)
    ilvl = Num(ilvl)
    if not ilvl or ilvl <= 0 then ilvl = info and info.ilvl or 0 end
    if not (classID and quality) or ilvl <= 0 then return nil end
    return { id = id, quality = quality, classID = classID, ilvl = ilvl,
        subclassID = subclassID or (info and info.subclassID), equipLoc = equipLoc or (info and info.equipLoc) }
end

-------------------------------------------------------------------------------
-- A conta e as regras
-------------------------------------------------------------------------------
-- Maior preco que ainda respeita lucro, retorno e preco maximos (nil = nenhum)
local function Ceiling(e)
    if not e or not e.safeComplete then return nil end
    local pay = min(e.safe - Opt("minProfit"), floor(e.safe * 100 / (100 + Opt("minROI"))))
    if Opt("maxPrice") > 0 then pay = min(pay, Opt("maxPrice")) end
    pay = floor(pay)
    return pay > 0 and pay or nil
end

local function Pays(price, net)
    local profit = net - price
    return profit >= Opt("minProfit") and profit * 100 >= Opt("minROI") * price - EPSILON
end

-- Regras 1 a 4 da spec 1.4. nil = passa; senao o motivo. So conta material com
-- preco que serve pra comprar (DE.Expected.safe): na duvida, nao recomenda.
local function Broken(price, e, loss, listMax)
    local doubt = e.doubt and (e.doubt == "velho" and "preco_velho" or "preco_fraco")
    if not e.complete then return "sem_preco" end
    if not e.safeComplete then return doubt or "sem_preco" end
    if not Pays(price, e.safe) then return doubt and Pays(price, e.net) and doubt or "prejuizo" end
    if Opt("maxPrice") > 0 and price > Opt("maxPrice") then return "caro" end
    if listMax and listMax > 0 and price > listMax then return "caro" end
    if (loss or 1) > Opt("maxLoss") / 100 + EPSILON then return "risco" end
end

-- Regras 6 e 7: giro do material principal e estoque do mais lento.
local function Slow(e)
    local wantSales, wantDays = Opt("minSales"), Opt("maxStockDays")
    if wantSales <= 0 and wantDays <= 0 then return nil end
    local main, best
    for _, y in ipairs(e.yields) do
        local part = y.price and y.chance * y.avg * y.price or 0
        if not best or part > best then main, best = y.id, part end
        if wantDays > 0 then
            local info = NS.Prices.Info(y.id)
            local days = info and Num(info.stockDays)
            if days and days > wantDays then return "estoque" end
        end
    end
    if wantSales > 0 and main then
        local info = NS.Prices.Info(main)
        local sales = info and Num(info.salesPerDay)
        if sales and sales < wantSales then return "giro" end
    end
end

local function Reprice(row)
    if row.price and row.expected then
        row.profit = row.net - row.price
        row.roi = row.profit * 100 / row.price
        row.loss, row.worst = NS.DE.Risk(row.item, row.price, true)
    else
        row.profit, row.roi, row.loss, row.worst = nil, nil, nil, nil
    end
end

local function Valuate(row)
    local can = NS.DE.CanDisenchant(row.item)
    local e = can and NS.DE.Expected(row.item) or nil
    row.expected = e
    -- a conta da linha e a da compra; sem ela, mostra a estimativa (que nao passa)
    row.value, row.net, row.complete = e and e.value, e and (e.safeComplete and e.safe or e.net), e ~= nil and e.complete
    row.samples, row.uncertain, row.age = e and e.samples or 0, e ~= nil and e.uncertain == true, e and e.age
    row.old = row.age ~= nil and row.age > OLD_PRICE
    row.maxPay = Ceiling(e)
    Reprice(row)
end

-- Preenche a linha. false = o jogo ainda nao mandou os dados do item.
local function Describe(row)
    local key = row.itemKey
    local info, keyInfo = NS.ItemInfo(row.id), KeyInfo(key)
    row.name = (keyInfo and Text(keyInfo.itemName)) or (info and info.name) or row.name
    row.link = row.link or (info and info.link)
    local quality = (info and info.quality) or (keyInfo and Num(keyInfo.quality))
    local item = BuildItem(row.id, key.itemLevel, quality)
    if not item then return false end
    row.item, row.loading = item, nil
    row.ilvl, row.quality, row.classID = item.ilvl, item.quality, item.classID
    Valuate(row)
    return true
end

local function NewRow(key, price, quantity)
    return { key = KeyString(key), itemKey = key, id = key.itemID, ilvl = key.itemLevel, price = price, quantity = quantity,
        name = "item " .. string.format("%d", key.itemID), listed = false, complete = false, samples = 0, uncertain = false,
        loading = true, seenAt = NS.Now() }
end

-- alive() falso = a linha ja foi jogada fora
local function Fill(row, alive)
    if Describe(row) then return end
    Need(row.id, function()
        if not alive() then return true end
        if not Describe(row) then return false end
        Notify()
        return true
    end)
end

-------------------------------------------------------------------------------
-- Lista salva
-------------------------------------------------------------------------------
local cleanList, listByID         -- listByID[id] = entradas daquele item

local function List()
    local ah = Sec()
    if type(ah.list) ~= "table" then ah.list = {} end
    local list = ah.list
    if cleanList == list then return list end
    local good = {}
    for key, e in pairs(list) do
        local id = type(e) == "table" and ID(e.id)
        if id and type(key) == "string" then
            e.ilvl, e.suffix = max(0, floor(Num(e.ilvl) or 0)), floor(Num(e.suffix) or 0)
            e.max = max(0, floor(Num(e.max) or 0))
            e.name, e.quality = Text(e.name) or "?", Num(e.quality) or 0
            e.added, e.src = Num(e.added) or 0, Text(e.src) or "manual"
            good[KeyString({ itemID = id, itemLevel = e.ilvl, itemSuffix = e.suffix })] = e
        end
    end
    for key in pairs(NS.Copy(list)) do list[key] = nil end
    for key, e in pairs(good) do list[key] = e end
    cleanList, listByID = list, nil
    return list
end

local function EntriesFor(id)
    local list = List()
    if not listByID then
        listByID = {}
        for _, e in pairs(list) do
            listByID[e.id] = listByID[e.id] or {}
            table.insert(listByID[e.id], e)
        end
    end
    return listByID[id]
end

local function EntryFits(e, row)
    if e.id ~= row.id then return false end
    if e.ilvl == 0 and e.suffix == 0 then return true end       -- so o id (veio do Mercador)
    if e.suffix ~= row.itemKey.itemSuffix then return false end
    return e.ilvl == 0 or e.ilvl == row.itemKey.itemLevel or e.ilvl == row.ilvl
end

local function EntryOf(row)
    local entries = EntriesFor(row.id)
    if not entries then return nil end
    local exact = List()[row.key]
    if exact then return exact end
    for _, e in ipairs(entries) do
        if EntryFits(e, row) then return e end
    end
end

-- Linha pronta pra tela: marca de lista, "compre ate" e motivo.
local function Judge(row, entry)
    row.listed = entry ~= nil
    row.max = entry and entry.max or nil
    if row.expected then
        row.maxPay = Ceiling(row.expected)
        if row.maxPay and entry and entry.max > 0 then row.maxPay = min(row.maxPay, entry.max) end
    end
    local reason
    if row.loading then
        reason = "carregando"
    elseif not row.expected then
        reason = "nao_desencanta"
    elseif not On("q" .. row.quality) or not On(row.classID == WEAPON and "weapon" or "armor") then
        reason = "filtro"
    elseif not row.complete then
        reason = "sem_preco"
    elseif not row.price then
        reason = row.recheck and "conferir" or "sem_leilao"
    else
        reason = Broken(row.price, row.expected, row.loss, row.max) or Slow(row.expected)
    end
    row.reason = reason
    return reason == nil or reason == "conferir"
end

local SORT = { name = true, ilvl = true, price = true, quantity = true, value = true, net = true, profit = true, roi = true,
    loss = true, worst = true, maxPay = true, quality = true, age = true, samples = true, seenAt = true }

local function SortRows(rows, key, desc)
    if not SORT[key] then key = "profit" end
    table.sort(rows, function(a, b)
        local x, y = a[key], b[key]
        if type(x) == "string" and type(y) == "string" then x, y = x:lower(), y:lower() end
        if x ~= y then
            if x == nil then return false end       -- sem valor: sempre no fim
            if y == nil then return true end
            if desc then return x > y end
            return x < y
        end
        return a.key < b.key
    end)
    return rows
end

local function Sorted(rows)
    local ah = Sec()
    return SortRows(rows, NS.Plain(ah.sortKey), On("sortDesc"))
end

function CountFound()
    local n = 0
    for _, row in ipairs(S.rows) do
        if Judge(row, EntryOf(row)) then n = n + 1 end
    end
    return n
end

local function ListRow(key, entry)
    local row = S.listRows[key]
    if not row then
        row = NewRow({ itemID = entry.id, itemLevel = entry.ilvl, itemSuffix = entry.suffix, battlePetSpeciesID = 0 }, nil, 0)
        row.name, row.src = entry.name, "lista"
        S.listRows[key] = row
        Fill(row, function() return S.listRows[key] == row end)
    end
    if not row.loading then entry.name, entry.quality = row.name, row.quality end
    return row
end

-------------------------------------------------------------------------------
-- Candidatos: dados do Mercador, funciona com a AH fechada
-------------------------------------------------------------------------------
local C = { raw = nil, stamp = nil, rows = {}, dirty = true, waiting = 0, reason = nil }

local function MarketStamp()
    local m = Table(_G.MercadorMarket)
    return m and Num(m.stamp) or nil
end

-- -> { [id] = preco } so de arma e armadura, ou nil e o motivo
local function ReadMarket()
    local raw, any = {}, false
    local function Take(id, price)
        id = ID(id)
        if not id or not price then return end
        any = true
        if IsGear((Instant(id))) then raw[id] = price end
    end
    local ns = Table(_G.MercadorNS)
    local market = ns and Table(ns.Market)
    if market and type(market.Each) == "function" then
        local ok = pcall(market.Each, function(id, info)
            info = Table(info)
            if info then Take(id, Positive(info.minBuyout) or Positive(info.reference)) end
        end)
        if not ok and not any then return nil, NS.T("Mercador: erro ao ler") end
    else
        -- Mercador sem Each: a tabela crua { minimo, mediana, media 7 d, ... }
        local db = Table(_G.MercadorMarket)
        local data = db and Table(db.data)
        if data then
            pcall(function()
                for id, r in pairs(data) do
                    r = Table(r)
                    if r then Take(id, Positive(r[1]) or Positive(r[2]) or Positive(r[3])) end
                end
            end)
        end
    end
    if not any then return nil, NS.T("Mercador sem dados") end
    return raw
end

local function BuildCandidates()
    C.dirty = false
    local cap = NS.DE.BestCase({ 2, 3, 4 }, true)
    for id in pairs(C.rows) do
        if not C.raw[id] then C.rows[id] = nil end
    end
    for id, price in pairs(C.raw) do
        local row = C.rows[id]
        if row then
            if row.src == "mercador" and not row.checked then row.price = price end
            if not row.loading then Valuate(row) end
        elseif price <= cap then            -- mais caro que o melhor desencante nunca paga
            local fresh = NewRow({ itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, price, 1)
            fresh.src = "mercador"
            C.rows[id] = fresh
            if not Describe(fresh) then
                C.waiting = C.waiting + 1
                Need(id, function()
                    if C.rows[id] ~= fresh then
                        C.waiting = C.waiting - 1
                        return true
                    end
                    if not Describe(fresh) then return false end
                    C.waiting = C.waiting - 1
                    Notify()
                    return true
                end)
            end
        end
    end
end

-- -> linhas que valem pelas regras, itens ainda carregando, motivo (sem dado)
function Scan.Candidates(refresh)
    if refresh or not C.raw or C.stamp ~= MarketStamp() then
        C.raw, C.reason = ReadMarket()
        C.stamp, C.dirty = MarketStamp(), true
        if refresh then
            for _, row in pairs(C.rows) do row.checked = nil end
        end
    end
    if not C.raw then return {}, 0, C.reason end
    if C.dirty then BuildCandidates() end
    local out = {}
    local market = _G.MercadorNS and Table(_G.MercadorNS.Market)
    local age = Num(Ask(market and market.AgeHours)) or (C.stamp and max(0, (NS.Now() - C.stamp) / 3600)) or nil
    for id, row in pairs(C.rows) do
        if Judge(row, EntryOf(row)) then
            row.marketAge, row.absent = age, S.absent[id] == true
            out[#out + 1] = row
        end
    end
    return Sorted(out), Load.running and C.waiting or 0, nil
end

-------------------------------------------------------------------------------
-- Pode buscar?
-------------------------------------------------------------------------------
local function FrameShown()
    local f = _G.AuctionHouseFrame
    if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
    return Ask(f.IsShown, f) == true
end

local function SystemReady()
    local A = AH()
    return not (A and A.IsThrottledMessageSystemReady) or Ask(A.IsThrottledMessageSystemReady) ~= false
end

local function MercadorBusy()
    local ns = Table(_G.MercadorNS)
    local scanner = ns and Table(ns.Scanner)
    if not scanner then return false end
    return Ask(scanner.IsRunning) == true or Ask(scanner.Busy) == true
end

local function AuctionatorScanning()
    local a = Table(_G.Auctionator)
    local full = a and Table(a.FullScan)
    local state = full and Table(full.State)
    return state ~= nil and NS.Plain(state.InProgress) == true
end

-- Por que os precos de material nao deixam procurar, ou nil.
local function MatPriceProblem()
    local any = false
    for _, id in ipairs(NS.Mats.All()) do
        if NS.Prices.Get(id) then
            if not NS.Prices.Doubt(id) then return nil end
            any = true
        end
    end
    if any then return NS.T("os preços de material são velhos ou de poucos leilões: clique em Ler preços primeiro") end
    return NS.T("sem preço de material: clique em Ler preços primeiro")
end

-- skip = { ready = , prices = } dispensa aquela conferencia
local function Blocked(skip)
    local A = AH()
    if not (S.ahOpen and FrameShown()) then return NS.T("abra a casa de leilões") end
    if NS.InCombat() then return NS.T("em combate: espere a luta acabar") end
    if not (A and A.SendBrowseQuery) then return NS.T("este cliente não tem a busca da casa de leilões") end
    if MercadorBusy() then return NS.T("o Mercador está varrendo: pause o snipe primeiro") end
    if AuctionatorScanning() then return NS.T("o Auctionator está lendo a AH inteira: espere ele terminar") end
    if not (skip and skip.ready) and not SystemReady() then return NS.T("a AH está ocupada: clique de novo em 1 segundo") end
    if S.buy then return NS.T("esperando a AH confirmar a compra") end
    if not (skip and skip.prices) then return MatPriceProblem() end
end

function Scan.CanSearch()
    local why = Blocked()
    if why then return false, why end
    return true
end

-------------------------------------------------------------------------------
-- Pedidos a AH: ritmo e marca de "este e nosso"
-------------------------------------------------------------------------------
local own = false
local sent, gap = {}, GAP_MIN

-- segundos ate poder pedir; os ultimos 5 do minuto sao dos cliques do jogador
local function Wait(byClick)
    local now = clock()
    while sent[1] and now - sent[1] >= 60 do table.remove(sent, 1) end
    local wait = 0
    if sent[#sent] then wait = sent[#sent] + gap - now end
    local limit = max(1, Opt("perMinute") - (byClick and 0 or KEPT_FOR_CLICKS))
    if #sent >= limit then wait = max(wait, sent[#sent - limit + 1] + 60 - now) end
    return wait > EPSILON and wait or 0
end

local function Request(fn, ...)
    if type(fn) ~= "function" then return false end
    sent[#sent + 1] = clock()
    own = true
    local ok = pcall(fn, ...)
    own = false
    return ok
end

local function GoodAnswer() gap = max(GAP_MIN, gap * 0.9) end
local function BadAnswer() gap = min(GAP_MAX, gap * 2) end

local function Sorts()
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
    return { { sortOrder = order, reverseSort = false } }
end

local function CancelQuote(text)
    if not S.quote then return false end
    S.quote = nil
    if text then Say(text) else Notify() end
    return true
end

function Scan.CancelQuote() return CancelQuote() end

-- Busca de outro (jogo, Mercador, Auctionator): as respostas se misturariam.
local function Foreign()
    if own then return end
    if S.job or S.check then Scan.Stop("outra busca") end
    CancelQuote("outra busca na AH: clique na linha para conferir de novo")
end

local hooked = {}
local function Hook()
    local A = AH()
    if not (A and hooksecurefunc) then return end
    for _, name in ipairs({ "SendBrowseQuery", "SearchForItemKeys", "SendSearchQuery", "SendSellSearchQuery", "SearchForFavorites" }) do
        if not hooked[name] and type(A[name]) == "function" then
            hooked[name] = pcall(hooksecurefunc, A, name, NS.Wrap(Foreign))
        end
    end
end
Hook()

-------------------------------------------------------------------------------
-- Leitura (job). Tres tipos de busca, um motor:
--   want     "first" (mandar a busca) | "more" (pedir a proxima pagina) | nil
--   at       quantas linhas da resposta ja foram lidas
--   untilAt  sem resposta ate aqui = tenta de novo uma vez, depois desiste
-------------------------------------------------------------------------------
local Finish, NextBatch

local function Loading()
    local n = 0
    for _, row in ipairs(S.rows) do
        if row.loading then n = n + 1 end
    end
    return n
end

local function End(job, text, ...)
    if S.job ~= job then return end
    job.want, job.phase = nil, "loading"
    job.endText = text and { text, ... } or nil
    job.loadUntil = clock() + 3
    if job.kind == "materiais" or Loading() == 0 then return Finish(job) end
    Say("carregando %d itens", Loading())
end

function Finish(job)
    S.job = nil
    local seconds = max(0, floor(clock() - job.at0 + 0.5))
    if job.kind == "materiais" then
        if job.answered then
            Say("preço de %d de %d materiais lido", job.gotCount, job.total)
        else
            Say("a AH não respondeu")
        end
        return
    end
    S.found = CountFound()
    if job.endText then
        Say(unpack(job.endText))
    else
        Say("%d itens vistos, %d valem a pena, em %d s", job.seen, S.found, seconds)
    end
    if job.note then S.text = NS.T(job.note) .. ": " .. S.text end
    local loading = Loading()
    if loading > 0 then S.text = S.text .. " (" .. NS.T("carregando %d itens", loading) .. ")" end
    Sec().lastScan = { t = NS.Now(), seen = job.seen, found = S.found, mode = job.kind, pages = job.pages }
    if S.found > 0 and On("sound") and NS.Sound and NS.Sound.Play then NS.Safe(NS.Sound.Play, "achado") end
end

local function Fail(job, text)
    if S.job == job then S.job = nil end
    Say(text)
end

local function Query()
    local F = Enum and Enum.AuctionHouseFilter or {}
    local filters, classes = {}, {}
    if On("q2") and F.UncommonQuality then filters[#filters + 1] = F.UncommonQuality end
    if On("q3") and F.RareQuality then filters[#filters + 1] = F.RareQuality end
    if On("q4") and F.EpicQuality then filters[#filters + 1] = F.EpicQuality end
    if On("weapon") then classes[#classes + 1] = { classID = WEAPON } end
    if On("armor") then classes[#classes + 1] = { classID = ARMOR } end
    return { searchString = "", minLevel = 0, maxLevel = 0, sorts = Sorts(), filters = filters, itemClassFilters = classes }
end

-- Manda o que o job quer, se a AH deixar agora. false = o jogo recusou.
local function Advance(job, byClick)
    if S.job ~= job or not job.want then return true end
    job.held = not SystemReady() or Wait(byClick) > 0
    if job.held then return true end
    local A, first, ok = AH(), job.want == "first", nil
    job.want = nil
    job.untilAt = clock() + (job.kind == "completa" and BROWSE_TIMEOUT or BATCH_TIMEOUT)
    if first then
        job.at, job.lastPrice, job.accepted, job.emptyAt, job.nextAt = 0, nil, false, nil, nil
        job.sent = true
        if job.kind == "completa" then
            job.pages = 1
            ok = Request(A.SendBrowseQuery, Query())
        else
            job.batchPages = 1
            ok = Request(A.SearchForItemKeys, job.batches[job.batch], Sorts())
        end
    else
        ok = Request(A.RequestMoreBrowseResults)
        if ok then
            if job.kind == "completa" then job.pages = job.pages + 1 else job.batchPages = job.batchPages + 1 end
        end
    end
    S.pages = job.pages
    if ok then return true end
    if first then
        Fail(job, "a AH não aceitou a busca: tente de novo")
    elseif job.kind == "completa" then
        End(job)
    else
        NextBatch(job)
    end
    return false
end

local function FullBrowse()
    local A = AH()
    if not (A and A.HasFullBrowseResults and A.RequestMoreBrowseResults) then return true end
    return Ask(A.HasFullBrowseResults) ~= false
end

-- Lote terminado: marca quem nao esta a venda e passa pro proximo.
function NextBatch(job)
    if S.job ~= job then return end
    local batch = job.batches[job.batch]
    if job.batchAnswered then
        for _, key in ipairs(batch) do
            if job.kind ~= "materiais" then
                S.absent[key.itemID] = (not job.got[key.itemID]) or nil
            end
        end
    end
    S.done = S.done + #batch
    job.batch, job.batchAnswered, job.nextAt, job.batchMatched = job.batch + 1, false, nil, 0
    if job.batch > #job.batches then
        if not job.answered and job.kind ~= "materiais" then return Fail(job, "a AH não respondeu") end
        return End(job)
    end
    job.want = "first"
    Advance(job)
end

-- Depois de ler tudo que chegou ate agora.
local function AfterRead(job, fresh)
    if fresh > 0 then GoodAnswer() end
    job.untilAt = clock() + (job.kind == "completa" and BROWSE_TIMEOUT or BATCH_TIMEOUT)
    if job.kind == "completa" then
        if job.at == 0 then
            -- vazio logo de cara pode ser a AH ainda montando a lista
            job.emptyAt = job.emptyAt or clock()
            return
        end
        job.emptyAt = nil
        if FullBrowse() then return End(job) end
        if fresh == 0 then return end           -- aviso repetido da mesma pagina
        if not job.disorder and job.lastPrice and job.lastPrice > job.cap then return End(job) end
        if job.pages >= Opt("pages") then
            return End(job, "parei na página %d: aumente em Opções", job.pages)
        end
        job.want = "more"
        Say("lendo página %d: %d itens vistos", job.pages + 1, job.seen)
        Advance(job)
        return
    end
    job.batchAnswered, job.answered = true, true
    local missing = false
    for _, key in ipairs(job.batches[job.batch]) do
        if not job.got[key.itemID] then missing = true break end
    end
    local full = FullBrowse()
    if not full and fresh > 0 and job.batchPages < KEY_PAGES then
        job.want, job.nextAt = "more", nil
        Advance(job)
    elseif full and not missing then
        NextBatch(job)
    else
        job.nextAt = clock() + (job.batchMatched > 0 and 0.4 or 1.2)
    end
end

local function AddRow(job, r)
    r = Table(r)
    local key = r and Table(r.itemKey)
    local id = key and ID(key.itemID)
    if not id then return end
    local price = Positive(r.minPrice)          -- 0 = so lance, sem compra direta
    if price then
        if job.lastPrice and price < job.lastPrice then job.disorder = true end
        job.lastPrice = price
    end
    if not job.accepts(id) then return end
    if job.got and not job.got[id] then
        job.got[id] = true
        job.gotCount = job.gotCount + 1
    end
    if job.got then job.batchMatched = job.batchMatched + 1 end
    if job.kind == "materiais" or not price then return end
    key = CleanKey(key, id)
    if key.battlePetSpeciesID ~= 0 then return end
    local ks, quantity = KeyString(key), Positive(r.totalQuantity) or 1
    local row = S.byKey[ks]
    if row then
        row.price, row.quantity, row.seenAt = price, quantity, NS.Now()
        if not row.loading then Reprice(row) end
        return
    end
    row = NewRow(key, price, quantity)
    row.src = "ah"
    S.byKey[ks] = row
    S.rows[#S.rows + 1] = row
    job.seen = job.seen + 1
    if job.kind == "completa" then S.done = job.seen end
    Fill(row, function() return S.byKey[ks] == row end)
end

local Read

local function Slice(job, results, start)
    if S.job ~= job then return end
    local last = min(job.at + SLICE, #results)
    for i = job.at + 1, last do NS.Safe(AddRow, job, results[i]) end
    job.at = last
    if last < #results then
        NS.After(SLICE_WAIT, function() Slice(job, results, start) end)
        return
    end
    job.slicing = false
    if job.again then
        job.again = false
        job.carry = last - start
        return Read(job)
    end
    AfterRead(job, last - start)
end

-- A resposta e da nossa busca? Olha as primeiras linhas.
local function IsForeign(job, results)
    for i = 1, min(FOREIGN_ROWS, #results) do
        local r = Table(results[i])
        local key = r and Table(r.itemKey)
        local id = key and ID(key.itemID)
        if id and job.accepts(id) then return false end
    end
    return #results > 0
end

function Read(job)
    if job.slicing then
        job.again = true
        return
    end
    local results = Table(Ask(AH() and AH().GetBrowseResults))
    if not results then
        if job.carry then AfterRead(job, job.carry) end
        job.carry = nil
        return
    end
    if not job.accepted then
        if IsForeign(job, results) then return end      -- de outra busca: segue esperando
        job.accepted = #results > 0
    end
    if #results < job.at then job.at, job.lastPrice = 0, nil end
    local carry = job.carry or 0
    job.carry = nil
    job.slicing = true
    Slice(job, results, job.at - carry)
    Notify()
end

local function OnBrowse()
    local job = S.job
    if not job or not job.sent or job.phase or job.want == "first" then return end
    Read(job)
end

-- A AH nao respondeu ou falhou: uma tentativa a mais, depois para.
local function NoAnswer(job)
    if job.kind ~= "completa" then
        -- cada lote tem o proprio prazo; sem resposta, segue pro proximo
        return NextBatch(job)
    end
    if not job.retried then
        job.retried = true
        job.want = job.at == 0 and "first" or "more"
        if job.want == "more" then job.pages = job.pages - 1 end
        Advance(job)
        return
    end
    if job.seen > 0 then return End(job, "a AH parou de responder: %d itens vistos", job.seen) end
    Fail(job, "a AH não respondeu")
end

local function StartJob(kind, job)
    S.check, S.next, S.stopReason = nil, nil, nil
    CancelQuote()
    job.kind, job.seen, job.pages, job.at, job.at0 = kind, 0, 0, 0, clock()
    S.job, S.kind, S.startedAt = job, kind, NS.Now()
    S.done, S.total, S.pages = 0, 0, 0
    return job
end

local function ClearRows()
    S.rows, S.byKey, S.found = {}, {}, 0
end

local function StartFull(note)
    local classes = { [WEAPON] = On("weapon"), [ARMOR] = On("armor") }
    local qualities = { [2] = On("q2"), [3] = On("q3"), [4] = On("q4") }
    if not (On("q2") or On("q3") or On("q4")) or not (On("weapon") or On("armor")) then
        return Refuse("marque pelo menos uma qualidade e um tipo de item")
    end
    local cap = NS.DE.BestCase(qualities, true)
    if cap <= 0 and NS.DE.BestCase(qualities) > 0 then
        return Refuse("os preços de material são velhos ou de poucos leilões: clique em Ler preços primeiro")
    end
    if cap <= 0 then return Refuse("sem preço de material: clique em Ler preços primeiro") end
    local rows, byKey = S.rows, S.byKey
    ClearRows()
    local job = StartJob("completa", {
        cap = cap, note = note, want = "first",
        accepts = function(id) return classes[Instant(id) or 0] == true end,
    })
    Say("lendo a AH")
    if not Advance(job, true) then
        S.rows, S.byKey = rows, byKey           -- nada saiu: os achados velhos ficam
        return false, S.text
    end
    return true
end

local function Batches(keys)
    local out = {}
    for i, key in ipairs(keys) do
        local b = floor((i - 1) / KEYS_PER_BATCH) + 1
        out[b] = out[b] or {}
        out[b][#out[b] + 1] = key
    end
    return out
end

local function BeginBatches(job, keys)
    local wanted = {}
    for _, key in ipairs(keys) do wanted[key.itemID] = true end
    job.accepts = function(id) return wanted[id] == true end
    job.batches, job.batch, job.batchMatched = Batches(keys), 1, 0
    job.got, job.gotCount, job.total = {}, 0, #keys
    S.total = #keys
    job.want = "first"
end

-- Chaves da busca rapida: a lista salva e, se pedido, os candidatos.
local function QuickKeys(withCandidates)
    local keys, have = {}, {}
    local function Add(id, ilvl, suffix)
        local key = { itemID = id, itemLevel = ilvl, itemSuffix = suffix, battlePetSpeciesID = 0 }
        local ks = KeyString(key)
        if have[ks] or #keys >= KEYS_MAX then return end
        have[ks] = true
        keys[#keys + 1] = key
    end
    local names = {}
    for ks in pairs(List()) do names[#names + 1] = ks end
    table.sort(names)
    for _, ks in ipairs(names) do
        local e = List()[ks]
        Add(e.id, e.ilvl, e.suffix)
    end
    if withCandidates then
        for _, row in ipairs(SortRows((Scan.Candidates()), "profit", true)) do Add(row.id, 0, 0) end
    end
    return keys
end

-- Pede os dados dos itens antes da busca e espera ate 1.2 s por eles.
local function PrepareKeys(job)
    local keys = QuickKeys(job.kind == "rapida")
    if #keys == 0 then
        S.job = nil
        Say("nada para conferir: a lista está vazia e o Mercador não trouxe candidatos")
        return false
    end
    BeginBatches(job, keys)
    job.phase, job.itemsUntil = "itens", clock() + 1.2
    for _, key in ipairs(keys) do
        if not NS.ItemInfo(key.itemID) then RequestItem(key.itemID) end
    end
    Say("conferindo %d itens na AH", #keys)
    return true
end

local function ItemsReady(job)
    for _, batch in ipairs(job.batches) do
        for _, key in ipairs(batch) do
            if not NS.ItemInfo(key.itemID) then return false end
        end
    end
    return true
end

local function SendKeys(job)
    job.phase = nil
    return Advance(job, true)
end

local function StartQuick(kind)
    if kind == "lista" and next(List()) == nil then return Refuse("sua lista está vazia") end
    if type(AH().SearchForItemKeys) ~= "function" then
        return StartFull("este cliente não tem a busca rápida, li tudo")
    end
    local pending = 0
    if kind == "rapida" then
        local _
        _, pending = Scan.Candidates()
    end
    local job = StartJob(kind, {})
    if pending > 0 then
        job.phase, job.dataUntil = "candidatos", clock() + 15
        Say("lendo dados do Mercador: faltam %d itens", pending)
    elseif not PrepareKeys(job) then
        return false, S.text
    end
    ClearRows()
    if job.phase == "itens" and ItemsReady(job) and not SendKeys(job) then return false, S.text end
    return true
end

-- Comeca a procurar. mode = "completa" | "rapida" | "lista". Sempre de um clique.
function Scan.Start(mode)
    mode = mode or "completa"
    if mode ~= "completa" and mode ~= "rapida" and mode ~= "lista" then return false, "?" end
    if S.job then return false, NS.T("já estou lendo a AH") end
    local why = Blocked()
    if why then
        Say(why)
        return false, why
    end
    if mode == "completa" then return StartFull() end
    return StartQuick(mode)
end

-- Le o preco dos materiais (sem ids = todos os que interessam). Quem guarda os
-- precos e o Prices.lua, que escuta as respostas. Sempre de um clique.
function Scan.ReadMats(ids)
    if S.job then return false, NS.T("já estou lendo a AH") end
    local why = Blocked({ prices = true })
    if why then
        Say(why)
        return false, why
    end
    if type(AH().SearchForItemKeys) ~= "function" then
        return Refuse("este cliente não tem a busca por lista: pesquise os materiais na AH")
    end
    local keys, have = {}, {}
    local function Add(rawID)
        local id = ID(rawID)
        if not id or have[id] or NS.Mats.IsVendor(id) then return end
        have[id] = true
        keys[#keys + 1] = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
        NS.Prices.Watch(id)
    end
    if type(ids) == "table" then
        for _, id in ipairs(ids) do Add(id) end
    else
        for _, id in ipairs(NS.Mats.All()) do Add(id) end
        local ok, reagents = false, nil
        if NS.Prof and NS.Prof.Reagents then ok, reagents = NS.Safe(NS.Prof.Reagents) end
        if ok and type(reagents) == "table" then
            local extra = {}
            for id in pairs(reagents) do extra[#extra + 1] = ID(id) end
            table.sort(extra)
            for _, id in ipairs(extra) do Add(id) end
        end
    end
    if #keys == 0 then return Refuse("nenhum material para pesquisar") end
    local job = StartJob("materiais", {})
    BeginBatches(job, keys)
    Say("lendo preço de %d materiais", #keys)
    if not Advance(job, true) then return false, S.text end
    return true
end

function Scan.IsRunning() return S.job ~= nil end

-- Para a leitura ou a conferencia. A compra ja mandada continua esperando.
function Scan.Stop(reason)
    if not (S.job or S.check) then return false end
    local seen = S.job and S.job.seen or 0
    S.job, S.check = nil, nil
    S.stopReason = Text(reason) or "parado"
    if Text(reason) then
        Say("parei: %s", NS.T(reason))
    else
        Say("parado: %d itens vistos", seen)
    end
    return true
end

-------------------------------------------------------------------------------
-- Conferir (1o clique)
-------------------------------------------------------------------------------
local REASON = {
    sem_preco = "falta preço de material", preco_velho = "preço de material velho: clique em Ler preços",
    preco_fraco = "preço de material visto em poucos leilões", prejuizo = "não dá o lucro mínimo", caro = "acima do preço máximo",
    risco = "risco acima do limite", giro = "o material vende pouco", estoque = "o material demora para vender",
    filtro = "qualidade ou tipo desligado", carregando = "carregando", nao_desencanta = "não pode ser desencantado",
    sem_leilao = "nenhum à venda agora", conferir = "confira o próximo", nao_visto = "ainda não procurado",
}

function Scan.ReasonText(reason)
    return REASON[reason] and NS.T(REASON[reason]) or ""
end

-- Nivel de verdade daquele leilao; nil = ainda nao da pra saber.
local function RealLevel(link, ...)
    if link then
        local level = Num(Ask(C_Item and C_Item.GetDetailedItemLevelInfo, link))
        if level and level > 0 then return level end
        local info = NS.ItemInfo(link)
        if info and info.ilvl > 0 then return info.ilvl end
    end
    for i = 1, select("#", ...) do
        local key = Table((select(i, ...)))
        local level = key and Num(key.itemLevel)
        if level and level > 0 then return level end
    end
end

-- Leiloes compraveis daquele item, do mais barato pro mais caro.
-- -> lista, quantos vem agrupados, quantos sem dados
local function Offers(key, id)
    local A = AH()
    local out, grouped, unknown = {}, 0, 0
    local n = Num(Ask(A and A.GetNumItemSearchResults, key)) or 0
    for i = 1, min(n, 500) do
        local x = Table(Ask(A.GetItemSearchResultInfo, key, i))
        -- "do proprio jogador" secreto conta como sim: na duvida, fora
        local mine = x and (NS.IsSecret(x.containsOwnerItem) or x.containsOwnerItem)
        local price, auctionID = x and Positive(x.buyoutAmount), x and Num(x.auctionID)
        local link = x and Text(x.itemLink)
        local linkID = link and NS.ItemIDFrom(link)
        if x and not mine and price and auctionID and not Skipped(auctionID) and (not link or linkID == id) then
            if Num(x.quantity) ~= 1 then
                grouped = grouped + 1
            else
                local level = RealLevel(link, x.itemKey, key)
                if level then
                    out[#out + 1] = { auctionID = auctionID, price = price, link = link, ilvl = level, index = i }
                else
                    unknown = unknown + 1
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.price ~= b.price then return a.price < b.price end
        return a.index < b.index
    end)
    return out, grouped, unknown
end

-- A oferta passa nas regras 1 a 4 com os precos de agora?
-- -> motivo (nil = passa), esperado, risco, pior, item
local function TryOffer(row, offer)
    local item = NS.Copy(row.item)
    item.ilvl = offer.ilvl
    local e = NS.DE.Expected(item)
    if not e then return "nao_desencanta" end
    local loss, worst = NS.DE.Risk(item, offer.price, true)
    local entry = EntryOf(row)
    return Broken(offer.price, e, loss, entry and entry.max), e, loss, worst, item
end

-- preco da linha mudou por uma conferencia ou compra
local function Settle(row)
    Reprice(row)
    Judge(row, EntryOf(row))
end

local function UpdateRow(row, offer)
    row.item = NS.Copy(row.item)
    row.item.ilvl, row.ilvl = offer.ilvl, offer.ilvl
    row.price, row.link = offer.price, offer.link or row.link
    row.recheck, row.checked, row.seenAt = nil, true, NS.Now()
    S.absent[row.id] = nil
    Valuate(row)
    Judge(row, EntryOf(row))
end

local function Decide(check, key)
    S.check = nil
    GoodAnswer()
    local row = check.row
    local offers, grouped, unknown = Offers(key, row.id)
    for _, offer in ipairs(offers) do
        local why, e, loss, worst = TryOffer(row, offer)
        if not why then
            UpdateRow(row, offer)
            local now = clock()
            S.quote = {
                row = row, auctionID = offer.auctionID, price = offer.price, link = offer.link or row.link, ilvl = offer.ilvl,
                net = e.safe, profit = e.safe - offer.price, roi = (e.safe - offer.price) * 100 / offer.price,
                loss = loss, worst = worst, key = key, at = now, ["until"] = now + Opt("quoteSeconds"),
            }
            Say("comprar por %s (lucro estimado %s)", NS.Money(offer.price), NS.Money(S.quote.profit))
            return
        end
    end
    local first = offers[1]
    if first then
        local why = TryOffer(row, first)
        UpdateRow(row, first)
        Say("o mais barato agora custa %s: não vale mais (%s)", NS.Money(first.price), Scan.ReasonText(why))
        return
    end
    if unknown > 0 then
        Say("os dados do item ainda estão carregando: clique de novo")
        return
    end
    row.price, row.recheck, row.checked = nil, nil, true
    if grouped > 0 then
        Settle(row)
        Say("vários leilões juntos nesse preço: compre na AH normal")
        return
    end
    row.quantity = 0
    S.absent[row.id] = true
    Settle(row)
    Say("nenhum à venda agora")
end

local function AdvanceCheck(check)
    if S.check ~= check or not check.want then return true end
    if not SystemReady() or Wait(true) > 0 then return true end
    local A, first, ok = AH(), check.want == "search", nil
    check.want = nil
    check.untilAt = clock() + CHECK_TIMEOUT
    if first then
        ok = Request(A.SendSearchQuery, check.row.itemKey, Sorts(), true)
        if not ok then
            S.check = nil
            Say("a AH não aceitou a busca: tente de novo")
        end
        return ok
    end
    check.pages = check.pages + 1
    ok = Request(A.RequestMoreItemSearchResults, check.key)
    if not ok then Decide(check, check.key) end
    return true
end

-- A resposta e do item conferido? O nivel pode vir um pouco diferente, desde
-- que nao seja o de outra linha conhecida.
local function SameItem(key, row)
    local mine = row.itemKey
    if ID(key.itemID) ~= row.id then return false end
    local level, suffix = Num(key.itemLevel) or 0, Num(key.itemSuffix) or 0
    local wide = mine.itemLevel == 0 and mine.itemSuffix == 0       -- linha so por id
    if suffix ~= mine.itemSuffix and not wide then return false end
    if level > 0 and mine.itemLevel > 0 and level ~= mine.itemLevel then
        return S.byKey[KeyString(CleanKey(key, row.id))] == nil
    end
    return true
end

local function OnItemResults(_, key)
    local check = S.check
    key = Table(key)
    if not check or check.want == "search" or not key or not SameItem(key, check.row) then return end
    local A = AH()
    if check.pages < CHECK_PAGES and A.HasFullItemSearchResults and A.RequestMoreItemSearchResults
        and Ask(A.HasFullItemSearchResults, key) == false then
        check.want, check.key = "more", key
        AdvanceCheck(check)
        return
    end
    Decide(check, key)
end

function Scan.Inspect(row)
    if type(row) ~= "table" or type(row.itemKey) ~= "table" or not ID(row.id) then return false, "?" end
    -- a AH ocupada so atrasa: a busca sai assim que ela liberar
    local why = Blocked({ ready = true })
    if why then
        Say(why)
        return false, why
    end
    if type(AH().SendSearchQuery) ~= "function" then return Refuse("este cliente não tem a busca de item da AH") end
    if row.loading or not row.item then return Refuse("os dados do item ainda estão carregando: clique de novo") end
    local info, keyInfo = NS.ItemInfo(row.id), KeyInfo(row.itemKey)
    if (info and info.stack > 1) or (keyInfo and NS.Plain(keyInfo.isCommodity) == true) then
        return Refuse("item vendido por quantidade: compre na AH normal")
    end
    if not row.expected then return Refuse("este item não pode ser desencantado") end
    if S.job then Scan.Stop("conferindo um item") end
    S.quote, S.next = nil, nil
    local check = { row = row, want = "search", pages = 1, untilAt = clock() + CHECK_TIMEOUT }
    S.check = check
    Say("conferindo ao vivo: %s", row.name)
    if not AdvanceCheck(check) then return false, S.text end
    return true
end

-- { row, auctionID, price, net, profit, roi, loss, worst, link, ilvl, at,
--   ["until"] } ou nil. at e until sao de NS.Clock.
function Scan.Quote()
    local q = S.quote
    if not q or clock() >= q["until"] then return nil end
    return q
end

-------------------------------------------------------------------------------
-- Compras lembradas: qual peca da bolsa foi comprada aqui
-------------------------------------------------------------------------------
local cleanBought
local altSeen = false           -- as bolsas deste personagem ja foram olhadas

local function Purchases()
    local ah = Sec()
    if type(ah.bought) ~= "table" then ah.bought = {} end
    local list = ah.bought
    if cleanBought == list then return list end
    local good, now = {}, NS.Now()
    for _, p in pairs(list) do
        local id, cost = type(p) == "table" and ID(p.id), type(p) == "table" and Positive(p.cost)
        if id and cost then
            p.cost, p.t = cost, min(now, Num(p.t) or 0)
            p.ilvl, p.suffix = Num(p.ilvl) or 0, Num(p.suffix) or 0
            p.link, p.char, p.guid = Text(p.link), Text(p.char) or "?", Text(p.guid) or ""
            p.used, p.kept, p.came = p.used == true, p.kept == true or nil, p.came == true or nil
            p.usedAt = Num(p.usedAt)
            if type(p.had) ~= "table" then p.had = {} end
            p.hadN = Num(p.hadN) or #p.had
            if type(p.seen) ~= "table" then p.seen = {} end
            good[#good + 1] = p
        end
    end
    -- mesma hora: vale a ordem em que estavam
    local order = {}
    for i, p in ipairs(list) do if type(p) == "table" then order[p] = i end end
    table.sort(good, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return (order[a] or 0) < (order[b] or 0)
    end)
    ah.bought, cleanBought = good, good
    return good
end

local function Open(p) return not p.used and not p.kept end

-- pecas daquele id nas bolsas agora: lista de entradas
local function Pieces(id)
    local out = {}
    if not (NS.Bags and NS.Bags.Each) then return out end
    NS.Safe(NS.Bags.Each, function(e)
        if e.id == id then out[#out + 1] = e end
    end)
    return out
end

-- As das bolsas e as vestidas: tudo que da pra ver sem abrir o banco.
local function Copies(id)
    local out = Pieces(id)
    for slot = 1, LAST_WORN_SLOT do
        local link = Text(Ask(GetInventoryItemLink, "player", slot))
        local worn = ID(Ask(GetInventoryItemID, "player", slot)) or NS.ItemIDFrom(link)
        if worn == id then
            local at = ItemLocation and C_Item and C_Item.GetItemGUID
                and Ask(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
            out[#out + 1] = { id = id, link = link, guid = at and Text(Ask(C_Item.GetItemGUID, at)), worn = slot }
        end
    end
    return out
end

local function Guids(pieces)
    local out = {}
    for _, e in ipairs(pieces) do
        if type(e.guid) == "string" then out[#out + 1] = e.guid end
    end
    return out
end

local function Has(list, value)
    for _, v in ipairs(list) do if v == value then return true end end
    return false
end

-- O link da peca bate com o da compra? (so compara o que os dois dizem)
local function LinkFits(p, link)
    link = Text(link)
    if not link or not p.link then return true end
    if NS.DE.SuffixOf(link) ~= NS.DE.SuffixOf(p.link) then return false end
    local info = NS.ItemInfo(link)
    return not info or p.ilvl <= 0 or info.ilvl == p.ilvl
end

-- A compra chega pelo correio: so peca que aparece com a caixa aberta (ou logo
-- depois) pode ser a comprada. Qualquer outra veio de saque, troca ou banco. Se
-- o jogo nunca avisar do correio, nada e marcado: a peca so perde o atalho e
-- passa pelas protecoes comuns.
local mailOpen, mailClosedAt = false, nil
local counts = {}               -- [id] = copias na ultima leitura (cliente sem guid)

local function MailOpen()
    if mailOpen then return true end
    local f = _G.MailFrame
    return type(f) == "table" and type(f.IsShown) == "function" and Ask(f.IsShown, f) == true
end

local function MayBeFromMail()
    return MailOpen() or (mailClosedAt ~= nil and clock() - mailClosedAt < MAIL_GRACE)
end

-- Compra de outro personagem so vale depois de olhar o que ja havia aqui.
local function Mine(p)
    local me = Me()
    return p.char == me or p.seen[me] ~= nil
end

local function OldCopies(p)
    local me = Me()
    return p.char == me and p.hadN or Num(p.seen[me]) or 0
end

function Scan.Bought(entry)
    local id = type(entry) == "table" and ID(entry.id)
    if not id then return nil end
    -- peca comprada nunca esta vinculada antes de desencantar
    if NS.IsSecret(entry.bound) or entry.bound then return nil end
    local list, guid = Purchases(), Text(entry.guid)
    if guid then
        for _, p in ipairs(list) do
            if p.guid == guid then return Open(p) and p.cost or nil end
        end
        if not MayBeFromMail() then return nil end
        for _, p in ipairs(list) do
            if p.id == id and Open(p) and p.guid == "" and Mine(p) and not Has(p.had, guid) and LinkFits(p, entry.link) then
                p.guid = guid
                BuysChanged()
                return p.cost
            end
        end
        return nil
    end
    -- sem guid: pela contagem do que chegou com o correio aberto (p.came). As
    -- pecas mais novas (as ultimas) sao as compradas.
    local open = {}
    for _, p in ipairs(list) do
        if p.id == id and Open(p) and p.came and p.guid == "" and Mine(p) and LinkFits(p, entry.link) then open[#open + 1] = p end
    end
    if #open == 0 then return nil end
    -- chegaram = todas menos as que ja havia; so as soltas podem ser as compradas
    local all, loose, position = 0, 0, nil
    for _, e in ipairs(Copies(id)) do
        if LinkFits(open[1], e.link) then
            all = all + 1
            if not e.worn and not e.bound then
                loose = loose + 1
                if e.bag == entry.bag and e.slot == entry.slot then position = loose end
            end
        end
    end
    local marked = min(#open, loose, max(0, all - OldCopies(open[1])))
    local index = position and position - (loose - marked)
    return index and index >= 1 and open[index] and open[index].cost or nil
end

-- A fila desencantou esta peca. -> custo ou nil
function Scan.Consumed(pending)
    if type(pending) ~= "table" then return nil end
    local guid, id, cost = Text(pending.guid), ID(pending.id), Num(pending.bought)
    local hit
    for _, p in ipairs(Purchases()) do
        if Open(p) then
            if guid then
                if p.guid == guid then hit = p break end
            elseif cost and p.id == id and p.guid == "" and LinkFits(p, pending.link) then
                if p.cost == cost then hit = p break end
                hit = hit or p
            end
        end
    end
    if not hit then return nil end
    hit.used, hit.usedAt = true, NS.Now()
    BuysChanged()
    return hit.cost
end

-- Compradas e ainda nao desencantadas, da mais velha pra mais nova.
function Scan.Pending()
    local out = {}
    for _, p in ipairs(Purchases()) do
        if Open(p) then out[#out + 1] = p end
    end
    return out
end

-- which = posicao em Scan.Pending() ou a propria compra. O jogador vai ficar
-- com a peca: ela deixa de ser "comprada pra desencantar" pra sempre.
function Scan.Forget(which)
    local p
    if type(which) == "table" then
        for _, x in ipairs(Purchases()) do if x == which and Open(x) then p = x end end
    else
        p = Scan.Pending()[Num(which) or 0]
    end
    if not p then return false end
    p.kept, p.usedAt = true, NS.Now()
    BuysChanged()
    return true
end

function Scan.Spent() return Session().spent end

-- Pagina "Comprados": { cost, count, pending, pendingCost, profit }
function Scan.Totals()
    local out = { cost = 0, count = 0, pending = 0, pendingCost = 0, profit = nil }
    for _, p in ipairs(Purchases()) do
        out.count, out.cost = out.count + 1, out.cost + p.cost
        if Open(p) then out.pending, out.pendingCost = out.pending + 1, out.pendingCost + p.cost end
    end
    if NS.Queue and NS.Queue.Totals then
        local ok, totals = NS.Safe(NS.Queue.Totals, "tudo")
        if ok and type(totals) == "table" then out.profit = Num(totals.profit) end
    end
    return out
end

-- Uma vez por sessao, com as bolsas ja lidas: o que este personagem ja tinha
-- nao foi comprado por outro; e compra velha sai da lista.
local function ReviewPurchases()
    if altSeen then return end
    altSeen = true
    local me, now = Me(), NS.Now()
    local list, keep, lost = Purchases(), {}, 0
    for _, p in ipairs(list) do
        if Open(p) and p.guid == "" and p.char ~= me and p.seen[me] == nil then
            local pieces = Copies(p.id)
            for _, guid in ipairs(Guids(pieces)) do p.had[#p.had + 1] = guid end
            p.seen[me] = #pieces
        end
        local stay = now - (p.usedAt or p.t) < KEEP_DAYS
        if not stay and Open(p) then
            if p.guid == "" then lost = lost + 1 else stay = Has(Guids(Copies(p.id)), p.guid) end
        end
        if stay then keep[#keep + 1] = p end
    end
    if #keep == #list then return end
    Sec().bought, cleanBought = keep, keep
    if lost > 0 then NS.Print("%d compra(s) de mais de 30 dias não chegou às bolsas: tirei da lista.", lost) end
    BuysChanged()
end

-- Assim que a bolsa muda: peca nova com o correio aberto e casada com a compra;
-- com ele fechado, vai pro "ja havia" e nunca mais e confundida.
local function ClassifyArrivals()
    local waiting = {}
    for _, p in ipairs(Purchases()) do
        if Open(p) and p.guid == "" and Mine(p) then
            waiting[p.id] = waiting[p.id] or {}
            table.insert(waiting[p.id], p)
        end
    end
    local fromMail, now = MayBeFromMail(), {}
    for id, list in pairs(waiting) do
        now[id] = #Copies(id)
        local arrived = fromMail and counts[id] and now[id] - counts[id] or 0
        for _, p in ipairs(list) do
            if arrived <= 0 then break end
            if not p.came then p.came, arrived = true, arrived - 1 end
        end
        for _, e in ipairs(Pieces(id)) do
            if Text(e.guid) and Text(e.link) then       -- sem link ainda: na proxima leitura
                if fromMail then
                    Scan.Bought(e)
                else
                    for _, p in ipairs(list) do
                        if p.guid ~= e.guid and not Has(p.had, e.guid) then p.had[#p.had + 1] = e.guid end
                    end
                end
            end
        end
    end
    counts = now
end

local function Remember(bid, how)
    local list = Purchases()
    list[#list + 1] = {
        t = NS.Now(), id = bid.id, ilvl = Num(bid.ilvl) or 0, suffix = NS.DE.SuffixOf(bid.link), link = Text(bid.link), cost = bid.price,
        auctionID = bid.auctionID, char = Me(), had = Table(bid.had) or {}, hadN = Num(bid.hadN) or 0, seen = {}, guid = "", used = false,
        name = Text(bid.name), quality = Num(bid.quality), net = Num(bid.net), how = how,
    }
    -- limite: sai primeiro o historico, nunca uma peca ainda esperando
    while #list > BOUGHT_MAX do
        local drop = 1
        for i, p in ipairs(list) do if not Open(p) then drop = i break end end
        table.remove(list, drop)
    end
    ClassifyArrivals()          -- o que ja esta na bolsa agora nao veio do correio
end

-------------------------------------------------------------------------------
-- Comprar (2o clique)
-------------------------------------------------------------------------------
local function MoneyNow() return Num(Ask(GetMoney)) end

-- O ouro baixou exatamente o preco do lance?
local function GoldSaysBought(buy)
    local now = MoneyNow()
    return now ~= nil and buy.before - now == buy.bid.price
end

local function Succeed(bid, how)
    local session, auctionID = Session(), bid.auctionID
    if S.buy and S.buy.bid == bid then S.buy = nil end
    session.unsure[auctionID], session.skip[auctionID] = nil, true
    session.spent = session.spent + bid.price
    Remember(bid, how)
    S.next = nil
    local row = S.rowOf[auctionID]
    if row then
        S.rowOf[auctionID] = nil
        row.quantity = max(0, (row.quantity or 1) - 1)
        -- o preco do proximo so se sabe conferindo de novo
        row.price, row.recheck = nil, row.quantity > 0 or nil
        Settle(row)
        if row.quantity > 0 then S.next = row end
    end
    local name = Text(bid.name) or "?"
    if how == "ouro" then
        Say("comprado: %s por %s (confirmado pelo ouro). Chega pelo correio.", name, NS.Money(bid.price))
    else
        Say("comprado: %s por %s. Chega pelo correio.", name, NS.Money(bid.price))
    end
    BuysChanged()
end

-- Acabou a espera. Se o ouro nao confirma, ninguem sabe se comprou: o lance
-- continua anotado como duvida (conta no orcamento), o leilao nao e oferecido
-- de novo, nada e tentado de novo, e a confirmacao atrasada ainda vale.
local function Settled(buy)
    if GoldSaysBought(buy) then return Succeed(buy.bid, "ouro") end
    S.buy = nil
    Session().skip[buy.bid.auctionID] = true
    Say("sem confirmação: confira o correio antes de tentar de novo")
end

-- Erro ou pedido jogado fora com um lance no ar. O aviso nao diz de quem e:
-- pode ser de outra busca. So o ouro ou a confirmacao decidem; senao, espera.
local function TroubleWhileBuying(buy)
    if GoldSaysBought(buy) then return Succeed(buy.bid, "ouro") end
    Say("a AH avisou um erro: esperando para saber se a compra saiu")
end

function Scan.Buy()
    if S.buy then return false, NS.T("esperando a AH confirmar a compra") end
    local q = S.quote
    if not q then return false, NS.T("confira o item primeiro") end
    if clock() >= q["until"] then
        S.quote = nil
        return Refuse("a cotação venceu: clique na linha para conferir de novo")
    end
    local why = Blocked()
    if why then
        Say(why)
        return false, why
    end
    local A, row = AH(), q.row
    if type(A.PlaceBid) ~= "function" then return Refuse("este cliente não deixa comprar por aqui: compre na AH normal") end
    -- o mesmo leilao, pelo mesmo preco que esta no botao
    local offer
    for _, o in ipairs((Offers(q.key, row.id))) do
        if o.auctionID == q.auctionID then offer = o break end
    end
    if not offer or offer.price ~= q.price or offer.ilvl ~= q.ilvl then
        S.quote = nil
        return Refuse("o leilão mudou: clique na linha para conferir de novo")
    end
    local money = MoneyNow()
    if not money or q.price > money then
        S.quote = nil
        return Refuse("ouro insuficiente")
    end
    local budget = Opt("budget")
    if budget > 0 and Scan.Spent() + Doubt() + q.price > budget then
        S.quote = nil
        return Refuse("passa do orçamento da sessão (%s)", NS.Money(budget))
    end
    local broken, e = TryOffer(row, offer)
    if broken then
        S.quote = nil
        UpdateRow(row, offer)
        return Refuse("não vale mais com os preços de agora (%s)", Scan.ReasonText(broken))
    end
    local pieces = Copies(row.id)
    local bid = {
        auctionID = q.auctionID, price = q.price, link = q.link, ilvl = q.ilvl, id = row.id, name = row.name, quality = row.quality,
        net = e.safe, had = Guids(pieces), hadN = #pieces, t = NS.Now(), doubt = true,
    }
    -- marcado e salvo ANTES do lance: um segundo clique ja encontra a compra em
    -- curso, e um /reload no meio dela a deixa como duvida
    S.quote, S.buy = nil, { bid = bid, before = money, untilAt = clock() + BUY_TIMEOUT }
    Session().unsure[bid.auctionID], S.rowOf[bid.auctionID] = bid, row
    Say("esperando a AH confirmar a compra")
    local buy = S.buy
    local ok = pcall(A.PlaceBid, bid.auctionID, bid.price)
    if not ok and S.buy == buy then
        -- a chamada em si deu erro: o lance nao saiu
        S.buy, bid.doubt = nil, false
        Session().skip[bid.auctionID] = true
        return Refuse("a AH recusou a compra: confira na AH normal")
    end
    return true
end

local function OnPurchase(_, rawID)
    local id, buy = Num(rawID), S.buy
    if buy and id == buy.bid.auctionID then return Succeed(buy.bid, "evento") end
    if id then
        local late = Unsure(id)
        if late then Succeed(late, "atrasado") end      -- de outro leilao: ignora
        return
    end
    -- numero ilegivel: so o ouro decide, e so se ja decidiu
    if buy and GoldSaysBought(buy) then Succeed(buy.bid, "ouro") end
end

-------------------------------------------------------------------------------
-- Relogio e falhas
-------------------------------------------------------------------------------
local function TickJob(job, now)
    if job.phase == "candidatos" then
        local _, pending = Scan.Candidates()
        if pending == 0 or now >= job.dataUntil then PrepareKeys(job) end
        return
    elseif job.phase == "itens" then
        if now >= job.itemsUntil or ItemsReady(job) then SendKeys(job) end
        return
    elseif job.phase == "loading" then
        if now >= job.loadUntil or Loading() == 0 then Finish(job) end
        return
    end
    if job.slicing then return end
    if job.want then
        Advance(job)
        -- a AH nao libera nunca: melhor parar do que ficar esperando calado
        if SystemReady() then
            job.busyAt = nil
        elseif S.job == job then
            job.busyAt = job.busyAt or now
            if now - job.busyAt >= BUSY_TIMEOUT then
                if job.seen > 0 then return End(job, "a AH parou de responder: %d itens vistos", job.seen) end
                Fail(job, "a AH está ocupada demais: tente mais tarde")
            end
        end
    elseif job.emptyAt and now - job.emptyAt >= 2 then
        End(job, "nada à venda com esses filtros agora")
    elseif job.nextAt then
        if now >= job.nextAt then NextBatch(job) end
    elseif now >= job.untilAt then
        NoAnswer(job)
    end
end

local function Tick()
    local now = clock()
    if S.quote and now >= S.quote["until"] then CancelQuote("a cotação venceu: clique na linha para conferir de novo") end
    if S.buy and now >= S.buy.untilAt then Settled(S.buy) end
    local check = S.check
    if check then
        AdvanceCheck(check)
        if S.check == check and now >= check.untilAt then
            S.check = nil
            Say("a AH não respondeu, clique de novo")
        end
    end
    if S.job then TickJob(S.job, now) end
end

-- A AH jogou fora um pedido: vai mais devagar e pede de novo.
local function OnDropped()
    BadAnswer()
    if S.buy then return TroubleWhileBuying(S.buy) end
    if S.check and S.check.want ~= "search" then
        S.check = nil
        Say("a AH segurou a busca: clique de novo")
    end
    local job = S.job
    if not job or job.phase or job.want or not job.sent then return end
    job.drops = (job.drops or 0) + 1
    if job.drops > MAX_DROPS then
        if job.seen > 0 then return End(job, "a AH parou de responder: %d itens vistos", job.seen) end
        return Fail(job, "a AH está ocupada demais: tente mais tarde")
    end
    if job.at == 0 then
        job.want = "first"
    else
        job.want = "more"
        if job.kind == "completa" then job.pages = job.pages - 1 else job.batchPages = job.batchPages - 1 end
    end
end

local function OnError()
    if S.buy then return TroubleWhileBuying(S.buy) end
    if S.check and S.check.want ~= "search" then
        S.check = nil
        Say("a AH deu erro na busca: clique de novo")
    end
end

local function OnBrowseFailure()
    local job = S.job
    if job and job.sent and not job.phase and not job.want and not job.slicing then NoAnswer(job) end
end

-------------------------------------------------------------------------------
-- Estado e linhas pra tela
-------------------------------------------------------------------------------
function Scan.State()
    local mode, job = "parado", S.job
    if S.buy then
        mode = "comprando"
    elseif S.check then
        mode = "conferindo"
    elseif Scan.Quote() then
        mode = "confirmar"
    elseif job then
        if job.held and job.want or job.phase == "loading" then
            mode = "esperando"
        else
            mode = job.kind == "completa" and "completa" or "candidatos"
        end
    end
    return { mode = mode, text = S.text, done = S.done, total = S.total, found = S.found, startedAt = S.startedAt,
        stopReason = S.stopReason, kind = S.kind, pages = S.pages, loading = Loading(), next = S.next, open = S.ahOpen }
end

local function BoughtRows()
    local list, out = Purchases(), {}
    for i = #list, 1, -1 do
        local p = list[i]
        out[#out + 1] = { key = string.format("%d:%d:%d", p.id, p.ilvl, p.suffix), id = p.id, ilvl = p.ilvl, link = p.link,
            name = Text(p.name) or "item " .. p.id, quality = Num(p.quality), price = p.cost, net = Num(p.net), quantity = 1,
            seenAt = p.t, purchase = p, arrived = p.guid ~= "", used = p.used, kept = p.kept == true, listed = false }
    end
    return out
end

local function ListRows()
    local list, out, taken, live = List(), {}, {}, {}
    for _, row in ipairs(S.rows) do
        live[row.id] = live[row.id] or {}
        table.insert(live[row.id], row)
    end
    for key, entry in pairs(list) do
        local best
        for _, row in ipairs(live[entry.id] or {}) do
            if not taken[row] and row.price and EntryFits(entry, row) and (not best or row.price < best.price) then best = row end
        end
        local row = best or ListRow(key, entry)
        taken[row] = true
        Judge(row, entry)
        row.listKey = key
        if not row.price and row.reason == "sem_leilao" and not S.absent[row.id] then row.reason = "nao_visto" end
        out[#out + 1] = row
    end
    return out
end

-- -> linhas, escondidas por motivo. view = "achados" | "lista" | "candidatos" | "comprados"
function Scan.Rows(view)
    local hidden = { sem_preco = 0, prejuizo = 0, caro = 0 }
    view = view or "achados"
    if view == "lista" then return Sorted(ListRows()), hidden end
    if view == "candidatos" then
        local rows = Scan.Candidates()
        return rows, hidden
    end
    if view == "comprados" then return BoughtRows(), hidden end
    local out = {}
    for _, row in ipairs(S.rows) do
        if Judge(row, EntryOf(row)) then
            out[#out + 1] = row
        else
            hidden[row.reason] = (hidden[row.reason] or 0) + 1
        end
    end
    return Sorted(out), hidden
end

-- -> valor liquido estimado, detalhes (DE.Expected); nil = sem dados ou nao desencanta
function Scan.Value(id, ilvl, quality, classID)
    id = ID(id)
    local item = id and BuildItem(id, ilvl, quality, classID)
    local e = item and NS.DE.Expected(item)
    if not e then return nil end
    return e.net, e
end

function Scan.MaxPay(id, ilvl, quality, classID)
    local _, e = Scan.Value(id, ilvl, quality, classID)
    return Ceiling(e)
end

-------------------------------------------------------------------------------
-- Editar a lista salva
-------------------------------------------------------------------------------
-- item = linha, link ou id. -> chave | false, motivo
function Scan.ListAdd(item, copper)
    local key, name, quality, src
    if type(item) == "table" and not NS.IsSecret(item) and type(item.itemKey) == "table" and ID(item.id) then
        key = CleanKey(item.itemKey, item.id)
        name, quality = Text(item.name), Num(item.quality)
        src = item.src == "mercador" and "mercador" or (item.src == "ah" and "achado") or "manual"
    else
        item = NS.Plain(item)
        local id = NS.ItemIDFrom(item)
        if not id then return false, NS.T("isso não é um item") end
        local link = type(item) == "string" and item:find("item:", 1, true) and item or nil
        local info = NS.ItemInfo(link or id)
        key = { itemID = id, itemLevel = info and info.ilvl or 0, itemSuffix = NS.DE.SuffixOf(link), battlePetSpeciesID = 0 }
        name = (info and info.name) or (link and link:match("|h%[(.-)%]|h"))
        quality, src = info and info.quality, "manual"
    end
    if not IsGear((Instant(key.itemID))) then return false, NS.T("só armas e armaduras") end
    local list, ks = List(), KeyString(key)
    local e = list[ks]
    if not e then
        local n = 0
        for _ in pairs(list) do n = n + 1 end
        if n >= LIST_MAX then return false, NS.T("a lista está cheia (%d itens)", LIST_MAX) end
        e = { id = key.itemID, ilvl = key.itemLevel, suffix = key.itemSuffix, max = 0, added = NS.Now(), src = src }
        list[ks], listByID = e, nil
    end
    e.name, e.quality = name or e.name or "item " .. key.itemID, quality or e.quality or 0
    if copper ~= nil then e.max = max(0, floor(Num(copper) or 0)) end
    Notify()
    return ks
end

function Scan.ListRemove(key)
    local list = List()
    if NS.IsSecret(key) or key == nil or not list[key] then return false end
    list[key], S.listRows[key], listByID = nil, nil, nil
    Notify()
    return true
end

-- copper 0 ou nil = usar o "compre ate" calculado
function Scan.ListSetMax(key, copper)
    local e = not NS.IsSecret(key) and key ~= nil and List()[key]
    if not e then return false end
    e.max = max(0, floor(Num(copper) or 0))
    Notify()
    return true
end

function Scan.ListClear()
    Sec().list, S.listRows = {}, {}
    Notify()
end

-- Entrega o item pro snipe do proprio Mercador, com o "compre ate". De um clique.
function Scan.WatchInMercador(row)
    if type(row) ~= "table" or type(row.itemKey) ~= "table" then return false, "?" end
    if row.itemKey.itemSuffix ~= 0 then return false, NS.T("o Mercador não separa itens com sufixo (\"do Urso\")") end
    if not row.maxPay then return false, NS.T("sem valor calculado para este item") end
    local ns = Table(_G.MercadorNS)
    local watch = ns and Table(ns.Watch)
    if not (watch and type(watch.Add) == "function") then return false, NS.T("Mercador não instalado") end
    local ok, added = pcall(watch.Add, row.id, row.maxPay)
    if not ok or added == false then return false, NS.T("o Mercador não aceitou o item") end
    Say("%s vigiado no Mercador até %s", row.name, NS.Money(row.maxPay))
    return true
end

-------------------------------------------------------------------------------
-- Ligacoes
-------------------------------------------------------------------------------
NS.On("AUCTION_HOUSE_SHOW", function()
    S.ahOpen = true
    Hook()
    if not S.ticker then S.ticker = NS.Ticker(0.25, Tick) end
    if #S.rows == 0 then Say("clique em Procurar tudo para ler a AH") end
    NS.Emit("AH", true)
end)

NS.On("AUCTION_HOUSE_CLOSED", function()
    local wasOpen = S.ahOpen
    S.ahOpen = false
    if S.ticker then
        S.ticker:Cancel()
        S.ticker = nil
    end
    S.quote, S.next = nil, nil
    Scan.Stop("casa de leilões fechada")
    if S.buy then Settled(S.buy) end
    Notify()
    if wasOpen then NS.Emit("AH", false) end
end)

NS.On("PLAYER_REGEN_DISABLED", function()
    Scan.Stop("entrou em combate")
    CancelQuote()
end)

NS.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", OnBrowse)
NS.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", OnBrowse)
NS.On("AUCTION_HOUSE_BROWSE_FAILURE", OnBrowseFailure)
NS.On("ITEM_SEARCH_RESULTS_UPDATED", OnItemResults)
NS.On("ITEM_SEARCH_RESULTS_ADDED", OnItemResults)
NS.On("AUCTION_HOUSE_PURCHASE_COMPLETED", OnPurchase)
NS.On("AUCTION_HOUSE_SHOW_ERROR", OnError)
NS.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", OnDropped)
NS.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
    if S.check then AdvanceCheck(S.check) end
    if S.job and not S.job.phase and not S.job.slicing then Advance(S.job) end
end)

-- Preco, aprendizado ou regra mudou: refaz a conta de tudo, em fatias.
local revaluing
local function Revalue()
    C.dirty = true
    local pass = {}
    revaluing = pass
    local todo = {}
    for _, row in ipairs(S.rows) do todo[#todo + 1] = row end
    for _, row in pairs(S.listRows) do todo[#todo + 1] = row end
    local at = 0
    local function Step()
        if revaluing ~= pass then return end
        local last = min(at + REVALUE_SLICE, #todo)
        for i = at + 1, last do
            if todo[i].item then Valuate(todo[i]) end
        end
        at = last
        if at < #todo then NS.After(SLICE_WAIT, Step) else Notify() end
    end
    Step()
end

local function RevalueSoon() NS.Debounce("scan.refaz", 0.3, Revalue) end
NS.Listen("PRECOS", RevalueSoon)
NS.Listen("APRENDIZADO", RevalueSoon)
NS.Listen("OPCAO", function(_, section)
    if section == "ah" or section == "de" or section == "prices" or section == "learn" then RevalueSoon() end
end)

NS.Listen("BOLSAS", function()
    ReviewPurchases()
    ClassifyArrivals()
end)
local function OnMail(open)
    if mailOpen and not open then mailClosedAt = clock() end
    mailOpen = open
end
NS.On("MAIL_SHOW", function() OnMail(true) end)
NS.On("MAIL_CLOSED", function() OnMail(false) end)

-- login de verdade: contas novas. /reload e troca de zona nao zeram nada.
NS.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
    if NS.IsSecret(isInitialLogin) or isInitialLogin ~= true then return end
    NS.Char().ahSessao = { spent = 0, skip = {}, unsure = {} }
    Notify()
end)

NS.Locale.Add({
    ["abra a casa de leilões"] = "open the auction house",
    ["em combate: espere a luta acabar"] = "in combat: wait until the fight is over",
    ["este cliente não tem a busca da casa de leilões"] = "this client has no auction house search",
    ["o Mercador está varrendo: pause o snipe primeiro"] = "Mercador is scanning: pause the snipe first",
    ["o Auctionator está lendo a AH inteira: espere ele terminar"] = "Auctionator is running a full scan: wait for it to finish",
    ["a AH está ocupada: clique de novo em 1 segundo"] = "the auction house is busy: click again in 1 second",
    ["esperando a AH confirmar a compra"] = "waiting for the auction house to confirm the purchase",
    ["sem preço de material: clique em Ler preços primeiro"] = "no material prices: click Read prices first",
    ["outra busca na AH: clique na linha para conferir de novo"] = "another auction house search: click the row to check again",
    ["carregando %d itens"] = "loading %d items",
    ["carregando"] = "loading",
    ["preço de %d de %d materiais lido"] = "read the price of %d of %d materials",
    ["a AH não respondeu"] = "the auction house did not answer",
    ["%d itens vistos, %d valem a pena, em %d s"] = "%d items seen, %d worth it, in %d s",
    ["a AH não aceitou a busca: tente de novo"] = "the auction house refused the search: try again",
    ["parei na página %d: aumente em Opções"] = "stopped at page %d: raise the limit in Options",
    ["lendo página %d: %d itens vistos"] = "reading page %d: %d items seen",
    ["a AH parou de responder: %d itens vistos"] = "the auction house stopped answering: %d items seen",
    ["marque pelo menos uma qualidade e um tipo de item"] = "tick at least one quality and one item type",
    ["lendo a AH"] = "reading the auction house",
    ["nada para conferir: a lista está vazia e o Mercador não trouxe candidatos"] = "nothing to check: the list is empty and Mercador brought no candidates",
    ["conferindo %d itens na AH"] = "checking %d items on the auction house",
    ["sua lista está vazia"] = "your list is empty",
    ["este cliente não tem a busca rápida, li tudo"] = "this client has no quick search, I read everything",
    ["lendo dados do Mercador: faltam %d itens"] = "reading Mercador data: %d items left",
    ["já estou lendo a AH"] = "already reading the auction house",
    ["este cliente não tem a busca por lista: pesquise os materiais na AH"] = "this client has no list search: search the materials on the auction house",
    ["nenhum material para pesquisar"] = "no material to search",
    ["lendo preço de %d materiais"] = "reading the price of %d materials",
    ["parei: %s"] = "stopped: %s",
    ["parado: %d itens vistos"] = "stopped: %d items seen",
    ["outra busca"] = "another search",
    ["conferindo um item"] = "checking an item",
    ["casa de leilões fechada"] = "auction house closed",
    ["entrou em combate"] = "you entered combat",
    ["falta preço de material"] = "a material price is missing",
    ["não dá o lucro mínimo"] = "below your minimum profit",
    ["acima do preço máximo"] = "above the maximum price",
    ["risco acima do limite"] = "risk above the limit",
    ["o material vende pouco"] = "the material sells slowly",
    ["o material demora para vender"] = "the material takes long to sell",
    ["qualidade ou tipo desligado"] = "quality or type switched off",
    ["não pode ser desencantado"] = "cannot be disenchanted",
    ["nenhum à venda agora"] = "none for sale right now",
    ["confira o próximo"] = "check the next one",
    ["ainda não procurado"] = "not searched yet",
    ["comprar por %s (lucro estimado %s)"] = "buy for %s (estimated profit %s)",
    ["o mais barato agora custa %s: não vale mais (%s)"] = "the cheapest is now %s: no longer worth it (%s)",
    ["os dados do item ainda estão carregando: clique de novo"] = "the item data is still loading: click again",
    ["vários leilões juntos nesse preço: compre na AH normal"] = "several auctions grouped at this price: buy on the normal auction house",
    ["este cliente não tem a busca de item da AH"] = "this client has no auction house item search",
    ["item vendido por quantidade: compre na AH normal"] = "item sold by quantity: buy on the normal auction house",
    ["este item não pode ser desencantado"] = "this item cannot be disenchanted",
    ["conferindo ao vivo: %s"] = "checking live: %s",
    ["%d compra(s) de mais de 30 dias não chegou às bolsas: tirei da lista."] = "%d purchase(s) older than 30 days never reached the bags: removed from the list.",
    ["comprado: %s por %s (confirmado pelo ouro). Chega pelo correio."] = "bought: %s for %s (confirmed by your gold). It comes by mail.",
    ["comprado: %s por %s. Chega pelo correio."] = "bought: %s for %s. It comes by mail.",
    ["sem confirmação: confira o correio antes de tentar de novo"] = "no confirmation: check your mail before trying again",
    ["a AH avisou um erro: esperando para saber se a compra saiu"] = "the auction house reported an error: waiting to know if the purchase went through",
    ["os preços de material são velhos ou de poucos leilões: clique em Ler preços primeiro"] = "the material prices are old or from few auctions: click Read prices first",
    ["preço de material velho: clique em Ler preços"] = "old material price: click Read prices",
    ["preço de material visto em poucos leilões"] = "material price seen in few auctions",
    ["confira o item primeiro"] = "check the item first",
    ["a cotação venceu: clique na linha para conferir de novo"] = "the quote expired: click the row to check again",
    ["este cliente não deixa comprar por aqui: compre na AH normal"] = "this client cannot buy from here: buy on the normal auction house",
    ["o leilão mudou: clique na linha para conferir de novo"] = "the auction changed: click the row to check again",
    ["ouro insuficiente"] = "not enough gold",
    ["passa do orçamento da sessão (%s)"] = "over the session budget (%s)",
    ["não vale mais com os preços de agora (%s)"] = "no longer worth it at current prices (%s)",
    ["a AH recusou a compra: confira na AH normal"] = "the auction house refused the purchase: check the normal auction house",
    ["nada à venda com esses filtros agora"] = "nothing for sale with these filters right now",
    ["a AH não respondeu, clique de novo"] = "the auction house did not answer, click again",
    ["a AH segurou a busca: clique de novo"] = "the auction house held the search: click again",
    ["a AH está ocupada demais: tente mais tarde"] = "the auction house is too busy: try later",
    ["a AH deu erro na busca: clique de novo"] = "the auction house reported a search error: click again",
    ["isso não é um item"] = "that is not an item",
    ["só armas e armaduras"] = "weapons and armor only",
    ["a lista está cheia (%d itens)"] = "the list is full (%d items)",
    ["o Mercador não separa itens com sufixo (\"do Urso\")"] = "Mercador cannot separate items with a suffix (\"of the Bear\")",
    ["sem valor calculado para este item"] = "no value calculated for this item",
    ["Mercador não instalado"] = "Mercador not installed",
    ["Mercador sem dados"] = "Mercador has no data",
    ["Mercador: erro ao ler"] = "Mercador: read error",
    ["o Mercador não aceitou o item"] = "Mercador did not accept the item",
    ["%s vigiado no Mercador até %s"] = "%s watched in Mercador up to %s",
    ["clique em Procurar tudo para ler a AH"] = "click Search all to read the auction house",
})
