-- Encantador - precos. Um lugar so pra perguntar "quanto vale este item".
-- O unico arquivo que fala com o Mercador (dados de mercado), o Auctionator e
-- o auxForever. Fontes, nesta ordem (vale a primeira que responder):
--   manual       o jogador digitou (ganha de tudo, ate do vendedor)
--   scan         leitura propria da casa de leiloes com menos de 24 h
--   mercador     banco do addon Mercador
--   auctionator  banco do Auctionator
--   aux          banco do auxForever
--   antigo       leitura propria velha
-- E por cima: item que o vendedor NPC vende nunca vale mais que o preco do NPC
-- (fonte "vendedor"). Esse preco vem da janela do vendedor que o jogador abriu
-- ou do Auctionator; nada e inventado.
-- Fonte com 72 h ou mais (ou sem idade) so vale se nenhuma for mais nova.
-- Tudo em cobre. Get = quanto da pra vender; Buy = quanto custa comprar agora.
--
-- Um anuncio caro sozinho nao vira valor: a leitura propria nunca passa de 1,5x
-- a referencia nova (fonte "limitado"). Sem referencia, preco velho ou visto em
-- menos de 5 unidades aparece na tela, mas Prices.Doubt avisa que ele nao serve
-- pra decidir uma COMPRA.
--
-- Salvo (conta): prices.manual[id] = cobre
--                prices.seen["Reino-Faccao"][id] = { cobre, hora do servidor, unidades a venda }
--                prices.vendor[id] = cobre por unidade no NPC

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Prices = {}
NS.Prices = Prices

NS.Defaults("prices", {
    manual = {},
    seen = {},
    vendor = {},
    useMercador = true,
    useAuctionator = true,
    useAux = true,
    useVendor = true,
    baitPct = 50,       -- abaixo disto (% da referencia) a leitura e isca
})

local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local CALLER = "Encantador"
local FRESH_HOURS = 24          -- leitura propria "fresca"
local STALE_HOURS = 72          -- mais velho que isto nao serve de referencia nem pra comprar
local CAP = 1.5                 -- a leitura propria vale no maximo isto x a referencia
local FEW_UNITS = 5             -- menos que isto a venda, sem referencia: preco nao provado
local MANY_UNITS = 20           -- com isto a venda, preco baixo e queda, nao isca...
local ABSURD = 0.10             -- ...a menos que passe de 90% de queda
local MEMO_SECONDS = 5
local MEMO_MAX = 2000
local RETRY_SECONDS = 60        -- fonte que deu erro descansa
local KEEP_LOWER = 600          -- 10 min: entre duas leituras fica a menor
local SEEN_MAX, SEEN_DROP = 1500, 300
local SLICE, SLICE_WAIT = 500, 0.02
local DEPTH_UNITS = 20          -- profundidade da media de mercadoria
local DEPTH_ROWS = 500

-------------------------------------------------------------------------------
-- Leitura segura de valores
-------------------------------------------------------------------------------
-- numero de verdade (nem secreto, nem texto, nem infinito) ou nil
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

-- preco em cobre inteiro (1 ou mais) ou nil
local function Positive(v)
    v = Num(v)
    if not v then return nil end
    v = floor(v + 0.5)
    return v >= 1 and v or nil
end

local function ID(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v < 1 or v >= huge or v ~= floor(v) then return nil end
    return v
end

local function Opt()
    local db = NS.DB()
    if type(db.prices) ~= "table" then db.prices = {} end
    return db.prices
end

-- mapa salvo dentro da secao; torto vira vazio
local function Map(name)
    local opt = Opt()
    if type(opt[name]) ~= "table" then opt[name] = {} end
    return opt[name]
end

local function On(key) return Opt()[key] ~= false end

local function BaitPct()
    return min(90, max(10, Num(Opt().baitPct) or 50))
end

-- Depois da taxa de 5% da AH.
function Prices.Net(copper)
    return floor((Num(copper) or 0) * 95 / 100)
end

function Prices.RealmKey()
    local realm = GetRealmName and NS.Plain((GetRealmName()))
    local faction = UnitFactionGroup and NS.Plain((UnitFactionGroup("player")))
    return tostring(realm or "?") .. "-" .. tostring(faction or "?")
end

-------------------------------------------------------------------------------
-- Memoria curta: uma lista de 500 linhas nao consulta os addons 500 vezes por
-- desenho. Cada item guarda por 5 s o que as fontes responderam.
-------------------------------------------------------------------------------
local memo, memoSize = {}, 0

local function ClearMemo(id)
    if id then
        if memo[id] then memo[id], memoSize = nil, memoSize - 1 end
    else
        memo, memoSize = {}, 0
    end
end

local function Memo(id)
    local now = NS.Clock()
    local m = memo[id]
    if m and now >= m.at and now - m.at < MEMO_SECONDS then return m end
    if not m then
        if memoSize >= MEMO_MAX then ClearMemo() end
        memoSize = memoSize + 1
    end
    m = { at = now }
    memo[id] = m
    return m
end

-------------------------------------------------------------------------------
-- Aviso PRECOS: junta rajada; leva o id quando so um item mudou.
-------------------------------------------------------------------------------
local changedID, changedMany = nil, false

local function Changed(id)
    if changedID and changedID ~= id then changedMany = true end
    changedID = id
    NS.Debounce("prices.precos", 0.5, function()
        local one = not changedMany and changedID or nil
        changedID, changedMany = nil, false
        NS.Emit("PRECOS", one)
    end)
end

-------------------------------------------------------------------------------
-- Chamada a outro addon: erro la nao vaza aqui, e a fonte descansa 60 s.
-------------------------------------------------------------------------------
local failedAt = {}

local function Failing(source)
    local t = failedAt[source]
    return t ~= nil and NS.Clock() - t < RETRY_SECONDS
end

local function Call(source, fn, ...)
    if Failing(source) then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        failedAt[source] = NS.Clock()
        return nil
    end
    failedAt[source] = nil
    return a, b
end

-- Mercador ------------------------------------------------------------------
local function Market()
    local ns = _G.MercadorNS
    local m = type(ns) == "table" and ns.Market or nil
    if type(m) == "table" and type(m.Info) == "function" then return m end
end

local function MarketAge()
    local m = Market()
    if not m or type(m.AgeHours) ~= "function" then return nil end
    local ok, h = pcall(m.AgeHours)
    h = ok and Num(h) or nil
    return h and max(0, h) or nil
end

-- { sell, buy, age, salesPerDay, quantity, stockDays } ou nil
local function Mercador(id)
    if not On("useMercador") then return nil end
    local m = Market()
    if not m then return nil end
    local cell = Memo(id)
    if cell.mercador == nil then
        cell.mercador = false
        local info = Call("mercador", m.Info, id)
        if type(info) == "table" and not NS.IsSecret(info) then
            local reference, median, lowest = Positive(info.reference), Positive(info.median), Positive(info.minBuyout)
            local stamp = Num(info.stamp)
            cell.mercador = {
                sell = reference or median or lowest,
                buy = lowest or reference or median,
                age = (stamp and stamp > 0) and max(0, (NS.Now() - stamp) / 3600) or MarketAge(),
                salesPerDay = Num(info.salesPerDay), quantity = Num(info.quantity), stockDays = Num(info.stockDays),
            }
        end
    end
    return cell.mercador or nil
end

-- Auctionator ---------------------------------------------------------------
local function AuctionatorAPI(name)
    local a = _G.Auctionator
    local api = type(a) == "table" and type(a.API) == "table" and a.API.v1 or nil
    if type(api) == "table" and type(api[name]) == "function" then return api[name] end
end

local function AuctionatorPrice(id)
    if not On("useAuctionator") then return nil end
    local get = AuctionatorAPI("GetAuctionPriceByItemID")
    if not get then return nil end
    local cell = Memo(id)
    if cell.auctionator == nil then
        cell.auctionator = false
        local price = Positive((Call("auctionator", get, CALLER, id)))
        if price then
            local age
            local getAge = AuctionatorAPI("GetAuctionAgeByItemID")
            if getAge then
                local ok, days = pcall(getAge, CALLER, id)
                days = ok and Num(days) or nil
                age = days and max(0, days * 24) or nil
            end
            cell.auctionator = { price = price, age = age }
        end
    end
    if cell.auctionator then return cell.auctionator.price, cell.auctionator.age end
end

-- auxForever ----------------------------------------------------------------
local function AuxGet()
    local api = _G.AuxForeverAPI
    if type(api) == "table" and type(api.GetLatestPrice) == "function" then return api.GetLatestPrice end
end

local function AuxPrice(id)
    if not On("useAux") then return nil end
    local get = AuxGet()
    if not get then return nil end
    -- so aceita link: item que ainda nao carregou fica pra proxima
    local info = NS.ItemInfo(id)
    local link = info and NS.Plain(info.link)
    if type(link) ~= "string" then return nil end
    local cell = Memo(id)
    if cell.aux == nil then
        cell.aux = false
        local price, days = Call("aux", get, link)
        price, days = Positive(price), Num(days)
        if price then cell.aux = { price = price, age = days and max(0, days * 24) or nil } end
    end
    if cell.aux then return cell.aux.price, cell.aux.age end
end

-------------------------------------------------------------------------------
-- Leituras proprias (por reino e faccao)
-------------------------------------------------------------------------------
local function Seen(create)
    local seen, key = Map("seen"), Prices.RealmKey()
    if type(seen[key]) ~= "table" then
        if not create then return nil end
        seen[key] = {}
    end
    return seen[key]
end

-- registro salvo -> preco, hora, unidades (nil se torto)
local function Read(entry)
    if type(entry) ~= "table" then return nil end
    local price = Positive(entry[1])
    if not price then return nil end
    return price, Num(entry[2]) or 0, Positive(entry[3])
end

local function Own(id)
    local seen = Seen(false)
    if not seen then return nil end
    local price, t, units = Read(seen[id])
    if not price then return nil end
    return price, max(0, (NS.Now() - t) / 3600), units
end

local function TrimSeen(seen)
    local list = {}
    for id, entry in pairs(seen) do
        local _, t = Read(entry)
        list[#list + 1] = { id = id, t = t or 0 }
    end
    if #list <= SEEN_MAX then return end
    table.sort(list, function(a, b) return a.t < b.t end)
    for i = 1, SEEN_DROP do seen[list[i].id] = nil end
end

local function Fresh(age) return age ~= nil and age < STALE_HOURS end

-- Quanto outra fonte NOVA diz que o item vale, e se ela e independente: o
-- Auctionator e o aux leem as mesmas buscas que nos, entao podem so repetir o
-- mesmo anuncio solitario. nil = nenhuma.
local function Reference(id)
    local m = Mercador(id)
    if m and m.sell and Fresh(m.age) then return m.sell, true end
    local price, age = AuctionatorPrice(id)
    if price and Fresh(age) then return price, false end
    price, age = AuxPrice(id)
    if price and Fresh(age) then return price, false end
end

-- A leitura e isca? Muito abaixo da referencia nova e sem volume que explique.
local function IsBait(id, unit, units)
    local reference = Reference(id)
    if not reference or unit >= reference * BaitPct() / 100 then return false end
    return not (units and units >= MANY_UNITS and unit >= reference * ABSURD)
end

local function Few(units) return (units or 0) < FEW_UNITS end

-- averaged = preco ja medio por profundidade: dispensa a trava de isca
local function Store(rawID, rawUnit, averaged, rawUnits)
    local id, unit, units = ID(rawID), Num(rawUnit), Positive(rawUnits)
    unit = unit and floor(unit) or 0
    if not id or unit < 1 then return false end
    if not averaged and IsBait(id, unit, units) then return false end
    local seen, now = Seen(true), NS.Now()
    local old, t, oldUnits = Read(seen[id])
    local recent = old and now >= t and now - t < KEEP_LOWER
    -- a menor continua valendo, com a hora DELA: passados os 10 min, sai
    if recent and unit > old then return true end
    local isNew = seen[id] == nil
    seen[id] = { unit, now, units }
    if isNew then TrimSeen(seen) end
    ClearMemo(id)
    if old ~= unit or now - t >= FRESH_HOURS * 3600 or Few(oldUnits) ~= Few(units) then Changed(id) end
    return true
end

-- Grava o menor preco unitario visto agora na AH e quantas unidades havia a
-- venda (sem o numero, vale como "poucas"). false = recusado.
function Prices.Record(itemID, unitPrice, units)
    return Store(itemID, unitPrice, false, units)
end

-------------------------------------------------------------------------------
-- Preco digitado pelo jogador
-------------------------------------------------------------------------------
-- copper nil tira o preco. Valor que nao e preco nao mexe em nada (false).
function Prices.SetManual(itemID, copper)
    local id = ID(itemID)
    if not id then return false end
    local price
    if copper ~= nil then
        price = Positive(copper)
        if not price then return false end
    end
    Map("manual")[id] = price
    ClearMemo(id)
    NS.Emit("PRECOS", id)
    return true
end

function Prices.Manual(itemID)
    local id = ID(itemID)
    return id and Positive(Map("manual")[id]) or nil
end

-------------------------------------------------------------------------------
-- Vendedor NPC
-------------------------------------------------------------------------------
-- Preco do NPC por unidade: o que o jogador viu na janela; senao o Auctionator.
function Prices.Vendor(itemID)
    local id = ID(itemID)
    if not id then return nil end
    local own = Positive(Map("vendor")[id])
    if own then return own end
    local get = On("useAuctionator") and AuctionatorAPI("GetVendorPriceByItemID")
    if not get then return nil end
    local cell = Memo(id)
    if cell.vendor == nil then
        cell.vendor = Positive((Call("auctionator.vendedor", get, CALLER, id))) or false
    end
    return cell.vendor or nil
end

-- Preco, quantidade, estoque (-1 = sem limite), custo especial (fichas, honra)
local function MerchantRow(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if type(info) ~= "table" or NS.IsSecret(info) then return nil end
        return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
    elseif GetMerchantItemInfo then
        local _, _, price, qty, available, _, _, extended = GetMerchantItemInfo(i)
        return price, qty, available, extended
    end
end

-- So conta item sem limite de estoque e pago so em ouro.
local function ReadMerchant()
    if not (GetMerchantNumItems and GetMerchantItemLink) then return end
    local ok, n = pcall(GetMerchantNumItems)
    local vendor = Map("vendor")
    for i = 1, ok and Num(n) or 0 do
        local okLink, link = pcall(GetMerchantItemLink, i)
        local id = okLink and link ~= nil and not NS.IsSecret(link) and NS.ItemIDFrom(link) or nil
        local okRow, price, qty, stock, extended = pcall(MerchantRow, i)
        price, qty = okRow and Positive(price) or nil, okRow and Positive(qty) or 1
        extended = NS.IsSecret(extended) or extended
        if id and price and not extended and Num(stock) == -1 then
            local unit = max(1, floor(price / qty + 0.5))
            if vendor[id] ~= unit then
                vendor[id] = unit
                ClearMemo(id)
                Changed(id)
            end
        end
    end
end
NS.On("MERCHANT_SHOW", function() NS.Debounce("prices.vendedor", 0.3, ReadMerchant) end)
NS.On("MERCHANT_UPDATE", function() NS.Debounce("prices.vendedor", 0.3, ReadMerchant) end)

-------------------------------------------------------------------------------
-- Consulta
-------------------------------------------------------------------------------
-- A melhor fonte de fora ou leitura velha: a primeira NOVA na ordem; se todas
-- sao velhas, a menos velha.
local function Outside(id, toBuy, own, ownAge, ownUnits)
    local list = {}
    local function Add(price, source, age, units)
        if price then list[#list + 1] = { price = price, source = source, age = age, units = units } end
    end
    local m = Mercador(id)
    if m then Add(toBuy and m.buy or m.sell, "mercador", m.age, m.quantity) end
    local price, age = AuctionatorPrice(id)
    Add(price, "auctionator", age)
    price, age = AuxPrice(id)
    Add(price, "aux", age)
    Add(own, "antigo", ownAge, ownUnits)
    local best
    for _, r in ipairs(list) do
        if Fresh(r.age) then
            -- a nossa leitura viu poucas: a fonte que nao conta unidades nao prova nada
            if r.source ~= "mercador" and own and Fresh(ownAge) and Few(ownUnits) then r.doubt = "pouco" end
            return r
        end
        if not best or (r.age and (not best.age or r.age < best.age)) then best = r end
    end
    if best then best.doubt = "velho" end
    return best
end

-- { price, source, age, units, doubt = "velho" | "pouco" | nil } ou nil
local function Resolve(id, toBuy)
    local manual = Prices.Manual(id)
    if manual then return { price = manual, source = "manual", age = 0 } end

    local r
    local own, ownAge, ownUnits = Own(id)
    if own and ownAge < FRESH_HOURS then
        r = { price = own, source = "scan", age = ownAge, units = ownUnits }
        local reference, independent = Reference(id)
        if not independent and Few(ownUnits) then r.doubt = "pouco" end
        if reference and not toBuy and own > reference * CAP then
            r.price, r.source = max(1, floor(reference * CAP)), "limitado"
        end
    else
        r = Outside(id, toBuy, own, ownAge, ownUnits)
    end

    local vendor = On("useVendor") and Prices.Vendor(id) or nil
    if vendor and (not r or vendor < r.price) then
        -- o NPC so diz o maximo que alguem pagaria: nao prova que se vende por isso
        return { price = vendor, source = "vendedor", age = 0, doubt = not r and "pouco" or r and r.doubt or nil }
    end
    return r
end

local function Ask(itemID, toBuy)
    local id = ID(itemID)
    if not id then return nil end
    local cell, slot = Memo(id), toBuy and "buy" or "sell"
    if cell[slot] == nil then cell[slot] = Resolve(id, toBuy) or false end
    return cell[slot] or nil
end

-- Quanto da pra vender: preco, fonte, idade em horas (idade nil = desconhecida)
function Prices.Get(itemID)
    local r = Ask(itemID, false)
    if r then return r.price, r.source, r.age end
end

-- Quanto custa comprar agora: mesmos retornos (no Mercador, o menor listado)
function Prices.Buy(itemID)
    local r = Ask(itemID, true)
    if r then return r.price, r.source, r.age end
end

-- Por que o preco de venda (ou o convertido) nao serve pra decidir uma compra:
-- "velho" (72 h ou mais, ou idade desconhecida), "pouco" (menos de 5 unidades
-- vistas e nenhuma referencia nova e independente). nil = serve, ou nao ha preco.
function Prices.Doubt(itemID)
    local r = Ask(itemID, false)
    if r then return r.doubt end
    local c = NS.Mats.Convert(itemID)
    r = c and Ask(c.to, false)
    return r and r.doubt or nil
end

-- Tudo que se sabe: { price, source, age, listed, doubt, salesPerDay, quantity,
-- stockDays }. listed = unidades a venda na fonte que deu o preco (nil = ela nao
-- diz). Giro e estoque (quantity) vem do Mercador, seja qual for a fonte.
function Prices.Info(itemID)
    local r = Ask(itemID, false)
    if not r then return nil end
    local out = { price = r.price, source = r.source, age = r.age, listed = r.units, doubt = r.doubt }
    local m = Mercador(ID(itemID))
    if m then
        out.salesPerDay, out.quantity, out.stockDays = m.salesPerDay, m.quantity, m.stockDays
    end
    return out
end

-- Essencia sem preco: calcula pelo outro tamanho do par (3 menores = 1 maior).
function Prices.Converted(itemID)
    local c = NS.Mats.Convert(itemID)
    if not c then return nil end
    local price, _, age = Prices.Get(c.to)
    if not price then return nil end
    price = floor(price * c.give / c.take)
    if price < 1 then return nil end
    return price, "convertido", age
end

-- list = { { id, count }, ... } -> total (nil se nada tem preco), itens
-- diferentes sem preco. Aceita { id = , count = } ou { 123, 4 }.
function Prices.Cost(list)
    local total, unpriced, missing = nil, 0, {}
    if type(list) ~= "table" then return nil, 0 end
    for _, row in ipairs(list) do
        if type(row) == "table" and not NS.IsSecret(row) then
            local id = ID(row.id ~= nil and row.id or row[1])
            local count = row.count
            if count == nil then count = row[2] end
            count = count == nil and 1 or Num(count) or 0
            if id and count > 0 then
                local price = Prices.Get(id)
                if price then
                    total = (total or 0) + price * count
                elseif not missing[id] then
                    missing[id] = true
                    unpriced = unpriced + 1
                end
            end
        end
    end
    return total and floor(total), unpriced
end

function Prices.CostText(list)
    local total, unpriced = Prices.Cost(list)
    if not total then
        return unpriced > 0 and NS.T("sem preço") or NS.Money(0)
    end
    return NS.Money(total) .. (unpriced > 0 and " +?" or "")
end

-------------------------------------------------------------------------------
-- Texto da fonte e idade
-------------------------------------------------------------------------------
local SOURCE_LABEL = {
    manual = "manual", scan = "sua leitura", mercador = "Mercador", auctionator = "Auctionator",
    aux = "auxForever", antigo = "leitura antiga", limitado = "leitura limitada", vendedor = "vendedor", convertido = "convertido",
}
local BY_DAY = { auctionator = true, aux = true }     -- estas so sabem a idade em dias

local function AgeText(hours, byDay)
    if not hours then return NS.T("idade desconhecida") end
    if byDay and hours < 24 then return NS.T("hoje") end
    if hours < 1 then return NS.T("há %d min", max(1, floor(hours * 60))) end
    if hours < 48 then return NS.T("há %d h", floor(hours)) end
    return NS.T("há %d d", floor(hours / 24))
end

-- "Mercador, há 6 h". Aceita a fonte marcada "(aprox.)" do DE.Verdict.
function Prices.SourceText(source, ageHours)
    source = NS.Plain(source)
    if type(source) ~= "string" then return "?" end
    local key = source:match("^(.-) %(aprox%.%)$")
    local label = SOURCE_LABEL[key or source]
    label = label and NS.T(label) or (key or source)
    if key then label = label .. " (aprox.)" end
    if (key or source) == "manual" or (key or source) == "vendedor" then return label end
    return label .. ", " .. AgeText(Num(ageHours), BY_DAY[key or source])
end

-------------------------------------------------------------------------------
-- Estado das fontes, pra tela: { { text, ok, source }, ... }
-------------------------------------------------------------------------------
local function MercadorStatus()
    if not On("useMercador") then return NS.T("Mercador: desligado nas opções"), false end
    if not Market() then return NS.T("Mercador: não instalado"), false end
    if Failing("mercador") then return NS.T("Mercador: erro ao ler"), false end
    local age = MarketAge()
    if not age then
        for _, id in ipairs(NS.Mats.All()) do
            local m = Mercador(id)
            if m and m.age then
                age = m.age
                break
            end
        end
    end
    if Failing("mercador") then return NS.T("Mercador: erro ao ler"), false end
    if not age then return NS.T("Mercador: sem dado carregado"), false end
    return NS.T("Mercador: dado de %d h", floor(age)), age < 48
end

local function AuctionatorStatus()
    if not On("useAuctionator") then return NS.T("Auctionator: desligado nas opções"), false end
    if not AuctionatorAPI("GetAuctionPriceByItemID") then return NS.T("Auctionator: não instalado"), false end
    local ready = false
    for _, id in ipairs(NS.Mats.All()) do
        if AuctionatorPrice(id) then
            ready = true
            break
        end
    end
    if Failing("auctionator") then return NS.T("Auctionator: erro ao ler"), false end
    if not ready then return NS.T("Auctionator: sem leitura da AH"), false end
    return NS.T("Auctionator: pronto"), true
end

function Prices.Status()
    local lines = {}
    local function Line(source, text, ok)
        lines[#lines + 1] = { source = source, text = text, ok = ok == true }
    end
    Line("mercador", MercadorStatus())
    Line("auctionator", AuctionatorStatus())
    if AuxGet() then        -- opcional: so aparece pra quem tem
        if not On("useAux") then
            Line("aux", NS.T("auxForever: desligado nas opções"), false)
        elseif Failing("aux") then
            Line("aux", NS.T("auxForever: erro ao ler"), false)
        else
            Line("aux", NS.T("auxForever: pronto"), true)
        end
    end

    local count, newest = 0, nil
    for _, entry in pairs(Seen(false) or {}) do
        local price, t = Read(entry)
        if price then
            count = count + 1
            if not newest or t > newest then newest = t end
        end
    end
    if count > 0 then
        local age = max(0, (NS.Now() - newest) / 3600)
        Line("scan", NS.T("Suas leituras: %d, a mais nova %s", count, AgeText(age)), age < FRESH_HOURS)
    else
        Line("scan", NS.T("Suas leituras: nenhuma"), false)
    end

    local manual = 0
    for _, v in pairs(Map("manual")) do
        if Positive(v) then manual = manual + 1 end
    end
    Line("manual", NS.T("Preços manuais: %d", manual), manual > 0)
    return lines
end

-------------------------------------------------------------------------------
-- Captura passiva: qualquer busca na AH, feita por quem for, atualiza os
-- precos dos materiais. So guarda ids que interessam.
-------------------------------------------------------------------------------
local watched, captureSet = {}, nil

function Prices.Watch(itemID)
    local id = ID(itemID)
    if not id then return end
    watched[id] = true
    captureSet = nil
end

local function CaptureSet()
    if captureSet then return captureSet end
    local set = {}
    for _, id in ipairs(NS.Mats.All()) do set[id] = true end
    if NS.Prof and type(NS.Prof.Reagents) == "function" then
        local ok, reagents = NS.Safe(NS.Prof.Reagents)
        if ok and type(reagents) == "table" then
            for rawID in pairs(reagents) do
                local id = ID(rawID)
                if id then set[id] = true end
            end
        end
    end
    for id in pairs(watched) do set[id] = true end
    captureSet = set
    return set
end

local pass      -- em andamento: { rows, at, low = { [id] = menor preco }, units = { [id] = a venda } }

local function Commit(p)
    for id, unit in pairs(p.low) do Store(id, unit, false, p.units[id]) end
end

local function Step(p)
    if p ~= pass then return end
    local set, last = CaptureSet(), min(p.at + SLICE, #p.rows)
    for i = p.at + 1, last do
        local row = p.rows[i]
        local key = type(row) == "table" and not NS.IsSecret(row) and row.itemKey or nil
        local id = type(key) == "table" and not NS.IsSecret(key) and ID(key.itemID) or nil
        if id and set[id] then
            local unit = Positive(row.minPrice)
            if unit then
                if not p.low[id] or unit < p.low[id] then p.low[id] = unit end
                p.units[id] = (p.units[id] or 0) + (Positive(row.totalQuantity) or 0)
            end
        end
    end
    p.at = last
    if last < #p.rows then
        NS.After(SLICE_WAIT, function() Step(p) end)
    else
        pass = nil
        Commit(p)
    end
end

local function ReadBrowse()
    -- resposta nova no meio da leitura: guarda o que ja foi visto e recomeca
    local old = pass
    pass = nil
    if old then Commit(old) end
    if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
    local ok, rows = pcall(C_AuctionHouse.GetBrowseResults)
    if not ok or type(rows) ~= "table" or NS.IsSecret(rows) then return end
    pass = { rows = rows, at = 0, low = {}, units = {} }
    Step(pass)
end
NS.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", ReadBrowse)
NS.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", ReadBrowse)

-- Mercadoria: media das 20 unidades mais baratas, pra um anuncio isca de
-- 1 cobre nao virar o preco.
local function ReadCommodity(_, rawID)
    local id = ID(rawID)
    local ah = C_AuctionHouse
    if not id or not CaptureSet()[id] then return end
    if not (ah and ah.GetNumCommoditySearchResults and ah.GetCommoditySearchResultInfo) then return end
    local ok, n = pcall(ah.GetNumCommoditySearchResults, id)
    n = ok and Num(n) or 0
    local offers = {}
    for i = 1, min(n, DEPTH_ROWS) do
        local okRow, row = pcall(ah.GetCommoditySearchResultInfo, id, i)
        if okRow and type(row) == "table" and not NS.IsSecret(row) then
            local unit, qty = Num(row.unitPrice), Num(row.quantity)
            if unit and unit > 0 and qty and qty > 0 then offers[#offers + 1] = { unit, qty } end
        end
    end
    table.sort(offers, function(a, b) return a[1] < b[1] end)
    local units, sum, listed = 0, 0, 0
    for _, offer in ipairs(offers) do listed = listed + offer[2] end
    for _, offer in ipairs(offers) do
        local take = min(offer[2], DEPTH_UNITS - units)
        units, sum = units + take, sum + take * offer[1]
        if units >= DEPTH_UNITS then break end
    end
    if units > 0 then Store(id, sum / units, true, listed) end
end
NS.On("COMMODITY_SEARCH_RESULTS_UPDATED", ReadCommodity)

-------------------------------------------------------------------------------
-- Ligacoes
-------------------------------------------------------------------------------
NS.Listen("RECEITAS", function() captureSet = nil end)

NS.Listen("OPCAO", function(_, section)
    if section ~= "prices" then return end
    ClearMemo()
    failedAt = {}
end)

NS.OnLogin(function()
    local register = AuctionatorAPI("RegisterForDBUpdate")
    if not register then return end
    pcall(register, CALLER, NS.Wrap(function()
        ClearMemo()
        NS.Emit("PRECOS")
    end))
end)

NS.Locale.Add({
    ["sem preço"] = "no price",
    ["manual"] = "manual",
    ["sua leitura"] = "your reading",
    ["leitura antiga"] = "old reading",
    ["leitura limitada"] = "capped reading",
    ["vendedor"] = "vendor",
    ["convertido"] = "converted",
    ["idade desconhecida"] = "unknown age",
    ["hoje"] = "today",
    ["há %d min"] = "%d min ago",
    ["há %d h"] = "%d h ago",
    ["há %d d"] = "%d d ago",
    ["Mercador: desligado nas opções"] = "Mercador: off in the options",
    ["Mercador: não instalado"] = "Mercador: not installed",
    ["Mercador: erro ao ler"] = "Mercador: read error",
    ["Mercador: sem dado carregado"] = "Mercador: no data loaded",
    ["Mercador: dado de %d h"] = "Mercador: data from %d h ago",
    ["Auctionator: desligado nas opções"] = "Auctionator: off in the options",
    ["Auctionator: não instalado"] = "Auctionator: not installed",
    ["Auctionator: erro ao ler"] = "Auctionator: read error",
    ["Auctionator: sem leitura da AH"] = "Auctionator: no AH scan yet",
    ["Auctionator: pronto"] = "Auctionator: ready",
    ["auxForever: desligado nas opções"] = "auxForever: off in the options",
    ["auxForever: erro ao ler"] = "auxForever: read error",
    ["auxForever: pronto"] = "auxForever: ready",
    ["Suas leituras: %d, a mais nova %s"] = "Your readings: %d, the newest %s",
    ["Suas leituras: nenhuma"] = "Your readings: none",
    ["Preços manuais: %d"] = "Manual prices: %d",
})
