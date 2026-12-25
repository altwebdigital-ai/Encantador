-- Encantador - motor da aba "Desencantar" da casa de leiloes. Sem tela: a aba
-- (UI/AHTab.lua) so le e chama.
--
-- 1. PROCURAR (clique): uma busca de categoria (armas e armaduras, verdes e
--    azuis, do mais barato pro mais caro). Cada linha da resposta traz o item,
--    o nivel dele e o menor preco. A conta e: materiais esperados x preco
--    de venda, menos 5% da AH, menos o preco pedido = lucro estimado.
--    Para de pedir paginas quando o mais barato da pagina ja custa mais que
--    o melhor desencante possivel (dali pra frente nada da lucro).
-- 2. CONFERIR (clique na linha): busca aquele item ao vivo e monta uma
--    cotacao do leilao mais barato, valida por alguns segundos.
-- 3. COMPRAR (segundo clique): confere de novo que e o MESMO leilao pelo MESMO
--    preco e so entao chama PlaceBid. Nada e comprado sem esse clique.
-- O que foi comprado fica anotado com o custo, pra fila de desencantar marcar
-- "comprado pra desencantar" e o historico mostrar o lucro de verdade.
--
-- O snipe do Mercador se pausa sozinho quando outra busca acontece; aqui so
-- esperamos se ele estiver no meio de uma compra.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Scan = {}
NS.Scan = Scan

NS.Defaults("scan", {
    minProfit = 2000,       -- lucro minimo por item, em cobre (20s)
    minROI = 20,            -- retorno minimo sobre o preco pago, em %
    budget = 0,             -- preco maximo por item (0 = sem teto)
    green = true, blue = true, epic = false,
    weapons = true, armor = true,
    onlyPriced = true,      -- esconde item cujo material nao tem preco
    maxStockDays = 0,       -- esconde se o material mais lento leva mais que isto pra vender (0 = desligado)
    maxPages = 40,          -- paginas da busca, no maximo
    quoteSeconds = 8,       -- validade da cotacao
    sound = true,           -- som ao terminar com achados
    bought = {},            -- historico: { t, id, name, ilvl, quality, cost, net }
    pending = {},           -- [itemID] = { custo, custo, ... } ainda nao desencantados
})

local floor = math.floor
local WEAPON, ARMOR = 2, 4
local PAGE_TIMEOUT, DETAIL_TIMEOUT, PURCHASE_TIMEOUT = 10, 10, 12
local MAX_BOUGHT = 500

local S = {
    ahOpen = false, phase = "idle",     -- idle | browse | detail | purchase
    status = "", rows = {}, byKey = {}, seen = 0, pages = 0, done = false,
    pending = nil, quote = nil, selected = nil, ceiling = 0, ticker = nil,
    spent = 0, buys = 0,
}
Scan.state = S

local function Opt() return NS.DB().scan end
local function AH() return _G.C_AuctionHouse end
local function clock() return NS.Clock() end

local function Sorts()
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
    return { { sortOrder = order, reverseSort = false } }
end

local function Notify()
    NS.Debounce("scan", 0.1, function() NS.Emit("SCAN") end)
end

local function SetStatus(text, ...)
    S.status = NS.T(text, ...)
    Notify()
end

local function Ready()
    local A = AH()
    if not (S.ahOpen and A) or NS.InCombat() then return false end
    if A.IsThrottledMessageSystemReady then
        local ok, ready = pcall(A.IsThrottledMessageSystemReady)
        if ok and ready == false then return false end
    end
    return true
end

-- O Mercador esta no meio de uma compra dele?
local function MercadorBuying()
    local sc = _G.MercadorNS and _G.MercadorNS.Scanner
    local st = type(sc) == "table" and sc.state
    local p = type(st) == "table" and st.pending
    return type(p) == "table" and p.kind == "purchase"
end

local function KeyString(key)
    return tostring(key.itemID) .. ":" .. tostring(key.itemLevel or 0) .. ":" .. tostring(key.itemSuffix or 0)
end

-------------------------------------------------------------------------------
-- A conta de uma linha
-------------------------------------------------------------------------------
local function InstantClass(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, _, _, _, equipLoc, _, classID = pcall(get, id)
    if ok then return tonumber(classID), equipLoc end
end

-- Maior tempo, em dias, que algum material da linha leva pra vender (ou nil).
local function SlowestDays(expected)
    local worst
    for _, y in ipairs(expected.yields) do
        local info = NS.Prices.Info(y.id)
        local d = info and tonumber(info.stockDays)
        if d and (not worst or d > worst) then worst = d end
    end
    return worst
end

-- Preenche a linha com o valor esperado. false = ainda sem dados do item.
local function Evaluate(row)
    local key = row.key
    local info = NS.ItemInfo(key.itemID)
    local quality = info and info.quality
    local name = info and info.name
    local A = AH()
    if A and A.GetItemKeyInfo then
        local ok, ki = pcall(A.GetItemKeyInfo, key)
        if ok and type(ki) == "table" then
            if not quality and type(NS.Plain(ki.quality)) == "number" then quality = ki.quality end
            if type(NS.Plain(ki.itemName)) == "string" and ki.itemName ~= "" then name = ki.itemName end
        end
    end
    local classID, equipLoc = InstantClass(key.itemID)
    if not classID and info then classID, equipLoc = info.classID, info.equipLoc end
    local ilvl = tonumber(key.itemLevel) or 0
    if ilvl <= 0 then ilvl = info and info.ilvl or 0 end
    if not (quality and classID) or ilvl <= 0 then return false end

    row.id, row.name, row.link = key.itemID, name or ("item " .. key.itemID), info and info.link or nil
    row.quality, row.classID, row.ilvl, row.equipLoc = quality, classID, ilvl, equipLoc or (info and info.equipLoc) or nil
    row.ready = true
    local item = { id = row.id, quality = quality, classID = classID, ilvl = ilvl, equipLoc = row.equipLoc }
    local can, why = NS.DE.CanDisenchant(item)
    if not can then
        row.skip = why
        return true
    end
    local e = NS.DE.Expected(item)
    row.skip = nil
    row.expected, row.net = e, e.net
    row.profit = e.net - row.price
    row.roi = row.price > 0 and (row.profit / row.price * 100) or 0
    row.partial, row.samples, row.outside = e.partial, e.samples, e.outside
    row.slowDays = SlowestDays(e)
    return true
end
Scan.Evaluate = Evaluate

local function Passes(row, opt)
    if not row.ready or row.skip or not row.expected then return false end
    if row.gone then return false end
    if row.quality == 2 and not opt.green then return false end
    if row.quality == 3 and not opt.blue then return false end
    if row.quality == 4 and not opt.epic then return false end
    if row.classID == WEAPON and not opt.weapons then return false end
    if row.classID == ARMOR and not opt.armor then return false end
    if opt.onlyPriced and row.partial then return false end
    if row.profit < (opt.minProfit or 0) then return false end
    if row.roi < (opt.minROI or 0) then return false end
    if (opt.budget or 0) > 0 and row.price > opt.budget then return false end
    if (opt.maxStockDays or 0) > 0 and row.slowDays and row.slowDays > opt.maxStockDays then return false end
    return true
end

-- Linhas que passam nos filtros, do maior lucro pro menor.
function Scan.Rows()
    local opt, out = Opt(), {}
    for _, row in ipairs(S.rows) do
        if Passes(row, opt) then out[#out + 1] = row end
    end
    table.sort(out, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.keyStr < b.keyStr
    end)
    return out
end

function Scan.All() return S.rows end

-- O melhor desencante possivel com os precos de agora (cobre, ja sem a taxa).
-- Acima disso nenhum item da lucro.
function Scan.Ceiling()
    local opt, best = Opt(), 0
    local qualities = {}
    if opt.green then qualities[#qualities + 1] = 2 end
    if opt.blue then qualities[#qualities + 1] = 3 end
    if opt.epic then qualities[#qualities + 1] = 4 end
    for _, q in ipairs(qualities) do
        for _, c in ipairs({ WEAPON, ARMOR }) do
            for ilvl = 5, NS.DETable.MAX_KNOWN do
                local e = NS.DE.Expected({ quality = q, classID = c, ilvl = ilvl })
                if e and e.net > best then best = e.net end
            end
        end
    end
    return best
end

-------------------------------------------------------------------------------
-- 1. Procurar
-------------------------------------------------------------------------------
local function Query()
    local opt = Opt()
    local filters = {}
    local F = Enum and Enum.AuctionHouseFilter or {}
    if opt.green and F.UncommonQuality then filters[#filters + 1] = F.UncommonQuality end
    if opt.blue and F.RareQuality then filters[#filters + 1] = F.RareQuality end
    if opt.epic and F.EpicQuality then filters[#filters + 1] = F.EpicQuality end
    local classes = {}
    if opt.weapons then classes[#classes + 1] = { classID = WEAPON } end
    if opt.armor then classes[#classes + 1] = { classID = ARMOR } end
    return { searchString = "", sorts = Sorts(), filters = filters, itemClassFilters = classes }
end

local function Finish(text, ...)
    S.phase, S.pending, S.done = "idle", nil, true
    local good = #Scan.Rows()
    if text then
        SetStatus(text, ...)
    elseif good > 0 then
        SetStatus("Pronto: %d itens vistos, %d dão lucro. Clique numa linha pra conferir.", S.seen, good)
    else
        SetStatus("Pronto: %d itens vistos, nenhum dá lucro com as regras de agora.", S.seen)
    end
    if good > 0 and Opt().sound and PlaySound then pcall(PlaySound, 8959, "Master") end
end

function Scan.IsRunning() return S.phase == "browse" end
function Scan.Phase() return S.phase end
function Scan.Status() return S.status end
function Scan.Progress() return { seen = S.seen, pages = S.pages, done = S.done, ceiling = S.ceiling } end
function Scan.Quote() return S.quote end
function Scan.Selected() return S.selected end

function Scan.Stop(text)
    if S.phase == "browse" then
        S.phase, S.pending = "idle", nil
        SetStatus(text or "Parado: %d itens vistos.", S.seen)
    end
end

-- Comeca a procura. Devolve true se a busca saiu.
function Scan.Start()
    local A = AH()
    if not S.ahOpen then SetStatus("Abra a casa de leilões.") return false end
    if not (A and A.SendBrowseQuery and A.GetBrowseResults) then
        SetStatus("Este cliente não tem a busca de categoria da AH.")
        return false
    end
    if S.phase == "purchase" then SetStatus("Esperando a AH confirmar a compra...") return false end
    if MercadorBuying() then SetStatus("O Mercador está comprando: espere ele terminar.") return false end
    if NS.InCombat() then SetStatus("Em combate: procure depois da luta.") return false end
    local opt = Opt()
    if not (opt.green or opt.blue or opt.epic) or not (opt.weapons or opt.armor) then
        SetStatus("Marque pelo menos uma qualidade e um tipo de item.")
        return false
    end
    if not Ready() then SetStatus("A AH está ocupada. Clique de novo em 1 segundo.") return false end

    S.ceiling = Scan.Ceiling()
    if S.ceiling <= 0 then
        SetStatus("Sem preço de material: atualize o Mercador ou pesquise os materiais na AH.")
        return false
    end
    S.rows, S.byKey, S.seen, S.pages, S.done = {}, {}, 0, 1, false
    S.quote, S.selected = nil, nil
    S.phase = "browse"
    S.pending = { kind = "browse", untilAt = clock() + PAGE_TIMEOUT, pages = 1 }
    local ok = pcall(A.SendBrowseQuery, Query())
    if not ok then
        S.phase, S.pending = "idle", nil
        SetStatus("A AH não aceitou a busca. Tente de novo.")
        return false
    end
    SetStatus("Lendo a AH...")
    return true
end

local function OnBrowse()
    local p = S.pending
    if not (S.phase == "browse" and p and p.kind == "browse") then return end
    local A = AH()
    local ok, results = pcall(A.GetBrowseResults)
    if not ok or type(results) ~= "table" then return end
    local added, cheapest = 0, nil
    for _, r in ipairs(results) do
        local key, price = r.itemKey, NS.Plain(r.minPrice)
        if type(key) == "table" and type(NS.Plain(key.itemID)) == "number" and type(price) == "number" and price > 0 then
            local ks = KeyString(key)
            local row = S.byKey[ks]
            if not row then
                row = {
                    key = { itemID = key.itemID, itemLevel = key.itemLevel or 0, itemSuffix = key.itemSuffix or 0,
                        battlePetSpeciesID = key.battlePetSpeciesID or 0 },
                    keyStr = ks, price = price, qty = tonumber(NS.Plain(r.totalQuantity)) or 1,
                }
                S.byKey[ks] = row
                S.rows[#S.rows + 1] = row
                S.seen = S.seen + 1
                added = added + 1
                if not cheapest or price < cheapest then cheapest = price end
                if not Evaluate(row) then
                    NS.WhenItem(key.itemID, function()
                        if S.byKey[ks] == row and Evaluate(row) then Notify() end
                    end)
                end
            elseif row.price ~= price then
                row.price = price
                if row.ready and row.expected then
                    row.profit = row.net - price
                    row.roi = price > 0 and (row.profit / price * 100) or 0
                end
            end
        end
    end
    p.untilAt = clock() + PAGE_TIMEOUT
    -- resposta vazia logo de cara pode ser a AH ainda montando a lista:
    -- espera um pouco (o relogio fecha se nada vier)
    if S.seen == 0 and #results == 0 then
        p.emptyAt = p.emptyAt or clock()
        return
    end
    p.emptyAt = nil
    local full = true
    if A.HasFullBrowseResults then
        local okF, f = pcall(A.HasFullBrowseResults)
        if okF then full = f ~= false end
    end
    if full then return Finish() end
    -- pagina nova so com item mais caro que o melhor desencante: acabou
    if added > 0 and cheapest and cheapest > S.ceiling then return Finish() end
    if p.pages >= (Opt().maxPages or 40) then
        return Finish("Parei em %d páginas: %d itens vistos. Aumente o limite nos ajustes pra ler mais.", p.pages, S.seen)
    end
    p.more = true           -- o relogio pede a proxima pagina quando a AH liberar
    SetStatus("Lendo a AH: %d itens vistos...", S.seen)
end

-------------------------------------------------------------------------------
-- 2. Conferir: leiloes de um item, o mais barato primeiro
-------------------------------------------------------------------------------
local function SameKey(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.itemID ~= b.itemID then return false end
    -- a resposta pode vir sem nivel ou sufixo: so compara o que veio
    if a.itemSuffix ~= nil and b.itemSuffix ~= nil and (a.itemSuffix or 0) ~= (b.itemSuffix or 0) then return false end
    if (a.itemLevel or 0) > 0 and (b.itemLevel or 0) > 0 and a.itemLevel ~= b.itemLevel then return false end
    return true
end

local function Collect(key)
    local A = AH()
    local offers = {}
    local okN, n = pcall(A.GetNumItemSearchResults, key)
    n = okN and tonumber(n) or 0
    for i = 1, n do
        local ok, x = pcall(A.GetItemSearchResultInfo, key, i)
        if ok and type(x) == "table" and not x.containsOwnerItem then
            local link = NS.Plain(x.itemLink)
            local linked = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            local buyout = NS.Plain(x.buyoutAmount)
            if (not linked or linked == key.itemID) and type(buyout) == "number" and buyout > 0 then
                offers[#offers + 1] = { auction = NS.Plain(x.auctionID), price = buyout,
                    qty = math.max(1, tonumber(NS.Plain(x.quantity)) or 1), link = link, index = i }
            end
        end
    end
    table.sort(offers, function(a, b)
        if a.price ~= b.price then return a.price < b.price end
        return a.index < b.index
    end)
    return offers
end

-- Por que esta oferta nao pode virar compra (nil = pode).
local function BuyBlock(row, offer)
    local opt = Opt()
    if not offer then return "O leilão sumiu: alguém comprou ou cancelou." end
    if offer.qty ~= 1 then return "Vários leilões juntos nesse preço: compre pela aba Comprar da AH." end
    if not offer.auction then return "O jogo não deu o número do leilão." end
    local profit = row.net - offer.price
    if profit < (opt.minProfit or 0) then
        return NS.T("O preço agora é %s: o lucro cai pra %s, abaixo do seu mínimo.", NS.Money(offer.price), NS.Money(profit))
    end
    local roi = offer.price > 0 and (profit / offer.price * 100) or 0
    if roi < (opt.minROI or 0) then
        return NS.T("O preço agora é %s: o retorno cai pra %d%%, abaixo do seu mínimo.", NS.Money(offer.price), floor(roi))
    end
    if (opt.budget or 0) > 0 and offer.price > opt.budget then
        return NS.T("Acima do seu teto por item (%s).", NS.Money(opt.budget))
    end
    if GetMoney and offer.price > (GetMoney() or 0) then return "Ouro insuficiente." end
end

function Scan.CancelQuote()
    if S.quote then
        S.quote = nil
        Notify()
    end
end

-- Clique na linha: busca ao vivo e monta a cotacao.
function Scan.Inspect(row)
    local A = AH()
    if type(row) ~= "table" or not row.key then return false end
    if S.phase == "purchase" then SetStatus("Esperando a AH confirmar a compra...") return false end
    if not (A and A.SendSearchQuery) then SetStatus("Este cliente não tem a busca de item da AH.") return false end
    if not row.ready or row.skip or not row.expected then SetStatus("Este item não tem conta de desencantar.") return false end
    if S.phase == "browse" then Scan.Stop("Procura pausada pra conferir o item.") end
    if MercadorBuying() then SetStatus("O Mercador está comprando: espere ele terminar.") return false end
    if not Ready() then SetStatus("A AH está ocupada. Clique de novo em 1 segundo.") return false end
    S.selected, S.quote = row, nil
    S.phase = "detail"
    S.pending = { kind = "detail", row = row, untilAt = clock() + DETAIL_TIMEOUT, pages = 1 }
    local ok = pcall(A.SendSearchQuery, row.key, Sorts(), true)
    if not ok then
        S.phase, S.pending = "idle", nil
        SetStatus("A AH não aceitou a busca. Tente de novo.")
        return false
    end
    SetStatus("Conferindo ao vivo: %s", row.name or "?")
    return true
end

local function OnItemResults(key)
    local p = S.pending
    if not (S.phase == "detail" and p and p.kind == "detail" and SameKey(key, p.row.key)) then return end
    local A = AH()
    local useKey = (type(key) == "table" and (key.itemLevel or 0) > 0) and key or p.row.key
    if A.HasFullItemSearchResults and p.pages < 3 then
        local ok, full = pcall(A.HasFullItemSearchResults, useKey)
        if ok and full == false then
            p.more, p.moreKey = true, useKey
            p.untilAt = clock() + DETAIL_TIMEOUT
            return
        end
    end
    local row = p.row
    S.phase, S.pending = "idle", nil
    local offers = Collect(useKey)
    local first = offers[1]
    if not first then
        row.gone = true
        return SetStatus("Nada listado agora nesse item.")
    end
    if first.price ~= row.price then
        row.price = first.price
        row.profit = row.net - first.price
        row.roi = first.price > 0 and (row.profit / first.price * 100) or 0
    end
    local block = BuyBlock(row, first)
    if block then return SetStatus(block) end
    S.quote = {
        auction = first.auction, price = first.price, row = row, key = useKey, link = first.link,
        profit = row.net - first.price, untilAt = clock() + (Opt().quoteSeconds or 8),
    }
    SetStatus("Confirma: %s por %s (lucro estimado %s). Clique em Comprar.", row.name or "?", NS.Money(first.price),
        NS.Money(S.quote.profit))
end

-------------------------------------------------------------------------------
-- 3. Comprar: sempre clique do jogador
-------------------------------------------------------------------------------
function Scan.Buy()
    local A = AH()
    local q = S.quote
    if not q then return false end
    if S.phase ~= "idle" or not Ready() then
        SetStatus("A AH está ocupada. Clique de novo em 1 segundo.")
        return false
    end
    if clock() >= q.untilAt then
        S.quote = nil
        SetStatus("A cotação venceu. Clique na linha pra conferir de novo.")
        return false
    end
    -- confere de novo: o mesmo leilao, o mesmo preco
    local first = Collect(q.key)[1]
    if not first or first.auction ~= q.auction or first.price ~= q.price then
        S.quote = nil
        SetStatus("O leilão mudou. Clique na linha pra conferir de novo.")
        return false
    end
    local block = BuyBlock(q.row, first)
    if block then
        S.quote = nil
        SetStatus(block)
        return false
    end
    if not A.PlaceBid then
        S.quote = nil
        SetStatus("Este cliente não deixa comprar por aqui: compre pela aba Comprar da AH.")
        return false
    end
    S.phase = "purchase"
    S.pending = { kind = "purchase", auction = q.auction, row = q.row, cost = q.price, untilAt = clock() + PURCHASE_TIMEOUT }
    S.quote = nil
    local ok = pcall(A.PlaceBid, q.auction, q.price)
    if not ok then
        S.phase, S.pending = "idle", nil
        SetStatus("A AH recusou a compra. Confira na AH normal.")
        return false
    end
    SetStatus("Esperando a AH confirmar a compra...")
    return true
end

local function OnPurchase(auctionID)
    local p = S.pending
    if not (S.phase == "purchase" and p and p.kind == "purchase") then return end
    if auctionID ~= nil and NS.Plain(auctionID) ~= nil and auctionID ~= p.auction then return end
    S.phase, S.pending = "idle", nil
    local row, opt = p.row, Opt()
    opt.bought[#opt.bought + 1] = { t = NS.Now(), id = row.id, name = row.name, ilvl = row.ilvl,
        quality = row.quality, cost = p.cost, net = row.net }
    while #opt.bought > MAX_BOUGHT do table.remove(opt.bought, 1) end
    if type(opt.pending[row.id]) ~= "table" then opt.pending[row.id] = {} end
    table.insert(opt.pending[row.id], p.cost)
    S.spent, S.buys = S.spent + p.cost, S.buys + 1
    row.qty = (row.qty or 1) - 1
    if row.qty <= 0 then row.gone = true end
    S.selected = nil
    SetStatus("Comprado: %s por %s. Ele chega no correio.", row.name or "?", NS.Money(p.cost))
    NS.Emit("COMPROU", row.id, p.cost)
end

-------------------------------------------------------------------------------
-- O que foi comprado pra desencantar
-------------------------------------------------------------------------------
-- Custo do item mais antigo comprado e ainda nao desencantado (ou nil).
function Scan.CostOf(itemID)
    local list = Opt().pending[tonumber(itemID) or 0]
    if type(list) == "table" then return tonumber(list[1]) end
end

-- Quantos deste item foram comprados e ainda nao desencantados.
function Scan.PendingCount(itemID)
    local list = Opt().pending[tonumber(itemID) or 0]
    return type(list) == "table" and #list or 0
end

-- Tira um da lista (o item foi desencantado, vendido ou descartado). -> custo ou nil
function Scan.Consume(itemID)
    itemID = tonumber(itemID) or 0
    local pending = Opt().pending
    local list = pending[itemID]
    if type(list) ~= "table" or #list == 0 then return nil end
    local cost = tonumber(table.remove(list, 1))
    if #list == 0 then pending[itemID] = nil end
    return cost
end

function Scan.Bought() return Opt().bought end
function Scan.Session() return { spent = S.spent, buys = S.buys } end

-------------------------------------------------------------------------------
-- Falhas e relogio
-------------------------------------------------------------------------------
local function OnThrottled()
    local p = S.pending
    if not p then return end
    if p.kind == "browse" then
        p.more = true
        p.retryAt = clock() + 1
    elseif p.kind == "detail" then
        S.phase, S.pending = "idle", nil
        SetStatus("A AH segurou a busca. Clique na linha de novo.")
    end
end

local function OnError()
    local p = S.pending
    if p and p.kind == "purchase" then
        S.phase, S.pending = "idle", nil
        return SetStatus("A AH deu erro na compra. Confira o correio e a AH normal antes de tentar de novo.")
    end
    OnThrottled()
end

local function Tick()
    local p, now = S.pending, clock()
    if S.quote and now >= S.quote.untilAt then
        S.quote = nil
        SetStatus("A cotação venceu. Clique na linha pra conferir de novo.")
    end
    if not p then return end
    local A = AH()
    if p.more and (not p.retryAt or now >= p.retryAt) and Ready() then
        p.more, p.retryAt = nil, nil
        p.pages = p.pages + 1
        p.untilAt = now + ((p.kind == "browse") and PAGE_TIMEOUT or DETAIL_TIMEOUT)
        if p.kind == "browse" then
            S.pages = p.pages
            if not (A.RequestMoreBrowseResults and pcall(A.RequestMoreBrowseResults)) then Finish() end
        elseif p.kind == "detail" then
            if not (A.RequestMoreItemSearchResults and pcall(A.RequestMoreItemSearchResults, p.moreKey or p.row.key)) then
                p.pages = 99
                OnItemResults(p.moreKey or p.row.key)
            end
        end
        return
    end
    if p.kind == "browse" and p.emptyAt and now - p.emptyAt >= 2 then
        return Finish("Nada à venda com esses filtros agora.")
    end
    if now < p.untilAt then return end
    -- sem resposta
    if p.kind == "browse" then
        if S.seen > 0 then
            Finish("A AH parou de responder: %d itens vistos.", S.seen)
        else
            S.phase, S.pending = "idle", nil
            SetStatus("A AH não respondeu. Tente de novo.")
        end
    elseif p.kind == "detail" then
        S.phase, S.pending = "idle", nil
        SetStatus("A AH não respondeu. Clique na linha de novo.")
    elseif p.kind == "purchase" then
        S.phase, S.pending = "idle", nil
        SetStatus("Compra sem confirmação. Confira o correio antes de tentar de novo.")
    end
end
Scan.Tick = Tick

NS.On("AUCTION_HOUSE_SHOW", function()
    S.ahOpen = true
    if S.status == "" or S.phase == "idle" then SetStatus("Clique em Procurar pra ler a AH.") end
    if not S.ticker then S.ticker = NS.Ticker(0.25, Tick) end
    NS.Emit("AH", true)
end)

NS.On("AUCTION_HOUSE_CLOSED", function()
    S.ahOpen = false
    if S.ticker then S.ticker:Cancel() S.ticker = nil end
    local buying = S.pending and S.pending.kind == "purchase"
    S.phase, S.pending, S.quote = "idle", nil, nil
    if buying then
        SetStatus("AH fechada no meio da compra. Confira o correio.")
    else
        SetStatus("AH fechada.")
    end
    NS.Emit("AH", false)
end)

NS.On("PLAYER_REGEN_DISABLED", function()
    if S.phase == "browse" then Scan.Stop("Pausado: entrou em combate.") end
end)

NS.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", OnBrowse)
NS.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", OnBrowse)
NS.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key) OnItemResults(key) end)
NS.On("ITEM_SEARCH_RESULTS_ADDED", function(_, key) OnItemResults(key) end)
NS.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID) OnPurchase(auctionID) end)
NS.On("AUCTION_HOUSE_SHOW_ERROR", OnError)
NS.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", OnThrottled)

-- Precos mudaram no meio: refaz a conta das linhas ja lidas.
NS.Listen("PRECOS", function()
    if #S.rows == 0 then return end
    for _, row in ipairs(S.rows) do
        if row.ready then Evaluate(row) end
    end
    Notify()
end)

NS.Locale.Add({
    ["Abra a casa de leilões."] = "Open the auction house.",
    ["Este cliente não tem a busca de categoria da AH."] = "This client has no auction house category search.",
    ["Este cliente não tem a busca de item da AH."] = "This client has no auction house item search.",
    ["Esperando a AH confirmar a compra..."] = "Waiting for the auction house to confirm the purchase...",
    ["O Mercador está comprando: espere ele terminar."] = "Mercador is buying: wait for it to finish.",
    ["Em combate: procure depois da luta."] = "In combat: search after the fight.",
    ["Marque pelo menos uma qualidade e um tipo de item."] = "Tick at least one quality and one item type.",
    ["A AH está ocupada. Clique de novo em 1 segundo."] = "The auction house is busy. Click again in 1 second.",
    ["Sem preço de material: atualize o Mercador ou pesquise os materiais na AH."] = "No material prices: update Mercador or search the materials on the auction house.",
    ["A AH não aceitou a busca. Tente de novo."] = "The auction house refused the search. Try again.",
    ["Lendo a AH..."] = "Reading the auction house...",
    ["Lendo a AH: %d itens vistos..."] = "Reading the auction house: %d items seen...",
    ["Pronto: %d itens vistos, %d dão lucro. Clique numa linha pra conferir."] = "Done: %d items seen, %d are profitable. Click a row to check it.",
    ["Pronto: %d itens vistos, nenhum dá lucro com as regras de agora."] = "Done: %d items seen, none is profitable with the current rules.",
    ["Parado: %d itens vistos."] = "Stopped: %d items seen.",
    ["Nada à venda com esses filtros agora."] = "Nothing for sale with these filters right now.",
    ["Parei em %d páginas: %d itens vistos. Aumente o limite nos ajustes pra ler mais."] = "Stopped at %d pages: %d items seen. Raise the limit in the settings to read more.",
    ["O leilão sumiu: alguém comprou ou cancelou."] = "The auction is gone: someone bought or cancelled it.",
    ["Vários leilões juntos nesse preço: compre pela aba Comprar da AH."] = "Several auctions grouped at this price: buy from the auction house Buy tab.",
    ["O jogo não deu o número do leilão."] = "The game did not give the auction number.",
    ["O preço agora é %s: o lucro cai pra %s, abaixo do seu mínimo."] = "The price is now %s: profit drops to %s, below your minimum.",
    ["O preço agora é %s: o retorno cai pra %d%%, abaixo do seu mínimo."] = "The price is now %s: return drops to %d%%, below your minimum.",
    ["Acima do seu teto por item (%s)."] = "Above your per-item cap (%s).",
    ["Ouro insuficiente."] = "Not enough gold.",
    ["Este item não tem conta de desencantar."] = "This item has no disenchant estimate.",
    ["Procura pausada pra conferir o item."] = "Search paused to check the item.",
    ["Conferindo ao vivo: %s"] = "Checking live: %s",
    ["Nada listado agora nesse item."] = "Nothing listed for this item right now.",
    ["Confirma: %s por %s (lucro estimado %s). Clique em Comprar."] = "Confirm: %s for %s (estimated profit %s). Click Buy.",
    ["A cotação venceu. Clique na linha pra conferir de novo."] = "The quote expired. Click the row to check again.",
    ["O leilão mudou. Clique na linha pra conferir de novo."] = "The auction changed. Click the row to check again.",
    ["Este cliente não deixa comprar por aqui: compre pela aba Comprar da AH."] = "This client cannot buy from here: buy from the auction house Buy tab.",
    ["A AH recusou a compra. Confira na AH normal."] = "The auction house refused the purchase. Check the normal auction house.",
    ["Comprado: %s por %s. Ele chega no correio."] = "Bought: %s for %s. It arrives in the mail.",
    ["A AH segurou a busca. Clique na linha de novo."] = "The auction house held the search. Click the row again.",
    ["A AH deu erro na compra. Confira o correio e a AH normal antes de tentar de novo."] = "The auction house reported an error on the purchase. Check your mail and the normal auction house before trying again.",
    ["A AH parou de responder: %d itens vistos."] = "The auction house stopped answering: %d items seen.",
    ["A AH não respondeu. Tente de novo."] = "The auction house did not answer. Try again.",
    ["A AH não respondeu. Clique na linha de novo."] = "The auction house did not answer. Click the row again.",
    ["Compra sem confirmação. Confira o correio antes de tentar de novo."] = "Purchase not confirmed. Check your mail before trying again.",
    ["Clique em Procurar pra ler a AH."] = "Click Search to read the auction house.",
    ["AH fechada no meio da compra. Confira o correio."] = "Auction house closed during the purchase. Check your mail.",
    ["AH fechada."] = "Auction house closed.",
    ["Pausado: entrou em combate."] = "Paused: you entered combat.",
})
