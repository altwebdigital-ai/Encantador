-- Motor da aba Desencantar: valor, busca, candidatos, conferir, comprar, compras lembradas.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near

-------------------------------------------------------------------------------
-- AH de mentira
-------------------------------------------------------------------------------
local A = {
    browse = {}, full = true, ready = true, offers = {}, fullItem = true, keyInfo = {}, fail = {},
    n = { browse = 0, more = 0, keys = 0, search = 0, moreItem = 0, bid = 0 }, bids = {}, searched = {}, batches = {},
}
local function call(name) A.n[name] = A.n[name] + 1 if A.fail[name] then error("recusado") end end
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return A.ready end,
    SendBrowseQuery = function(q) call("browse") A.query = q end,
    SearchForItemKeys = function(keys, sorts) call("keys") A.batches[#A.batches + 1] = keys A.sorts = sorts end,
    GetBrowseResults = function() return A.browse end,
    HasFullBrowseResults = function() return A.full end,
    RequestMoreBrowseResults = function() call("more") end,
    GetItemKeyInfo = function(key) return A.keyInfo[key.itemID] end,
    SendSearchQuery = function(key, sorts, separate) call("search") A.searched[#A.searched + 1] = key A.separate = separate end,
    SendSellSearchQuery = function() end,
    GetNumItemSearchResults = function(key) return #(A.offers[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return (A.offers[key.itemID] or {})[i] end,
    HasFullItemSearchResults = function() return A.fullItem end,
    RequestMoreItemSearchResults = function() call("moreItem") end,
    PlaceBid = function(id, price)
        A.bids[#A.bids + 1] = { id, price }
        call("bid")
        if A.onBid then A.onBid(id, price) end
    end,
}
AuctionHouseFrame = T.mock("AuctionHouseFrame")
AuctionHouseFrame._shown = false

-- guid das pecas
local guidOn = true
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
function ItemLocation:CreateFromEquipmentSlot(slot) return { worn = slot } end
local worn = {}         -- [espaco] = { id, guid, link }
function GetInventoryItemID(unit, slot) return unit == "player" and worn[slot] and worn[slot].id or nil end
function GetInventoryItemLink(unit, slot) return unit == "player" and worn[slot] and worn[slot].link or nil end
C_Item.GetItemGUID = function(loc)
    if loc.worn then return guidOn and worn[loc.worn] and worn[loc.worn].guid or nil end
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    return guidOn and s and s.guid or nil
end
local function put(slot, id, guid, link)
    T.put(0, slot, id, { link = link })
    if id then T.bags[0][slot].guid = guid end
    T.fire("BAG_UPDATE_DELAYED")
    T.advance(0.2)
end

-- itens
local BOW, CHEST, RING, SHIRT, LATE, SHIELD, HAMMER = 8183, 9001, 9002, 9003, 9004, 9005, 9006
local bowLink = T.item(BOW, { name = "Precision Bow", quality = 2, classID = 2, equipLoc = "INVTYPE_RANGED", ilvl = 27 })
T.item(CHEST, { name = "Chest of Test", quality = 2, classID = 4, equipLoc = "INVTYPE_CHEST", ilvl = 27 })
T.item(RING, { name = "Blue Ring", quality = 3, classID = 4, equipLoc = "INVTYPE_FINGER", ilvl = 58 })
T.item(SHIRT, { name = "Shirt", quality = 2, classID = 4, equipLoc = "INVTYPE_BODY", ilvl = 27 })
T.item(LATE, { name = "Late Sword", quality = 2, classID = 2, equipLoc = "INVTYPE_WEAPON", ilvl = 27, unloaded = true })
T.item(SHIELD, { name = "Shield", quality = 2, classID = 4, equipLoc = "INVTYPE_SHIELD", ilvl = 27 })
T.item(HAMMER, { name = "Hammer", quality = 2, classID = 2, equipLoc = "INVTYPE_WEAPON", ilvl = 58 })
T.item(2589, { name = "Linen Cloth", quality = 1, classID = 7, stack = 20 })
-- a mesma peca, com sufixo e nivel menor
local lowLink = "|cff1eff00|Hitem:9001::::::55:9:60:::::|h[Chest of the Bear]|h|r"
T.items[lowLink] = { id = CHEST, name = "Chest of the Bear", quality = 2, classID = 4, equipLoc = "INVTYPE_CHEST", ilvl = 12, link = lowLink }
local chestLink = T.items[CHEST].link

-- banco salvo com lixo: nada disso pode dar erro
EncantadorDB = { ah = {
    minProfit = "muito", budget = {}, view = 3, sortKey = "nada", lastScan = "x",
    list = { [1] = "x", ["a"] = {}, ["b"] = { id = "9001" }, ["c"] = { id = 9001, ilvl = "z", suffix = {}, max = -5, name = 7 } },
    bought = { "x", {}, { id = 5 }, { id = 8183, cost = "1" }, { id = 9005, cost = 700, had = 3, guid = 9, char = {}, t = "ontem", used = "sim" } },
} }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Sound.lua", "Prices.lua", "Bags.lua", "DE/Learn.lua", "DE/Value.lua", "AH/Scan.lua" })
local Scan, P, DE = NS.Scan, NS.Prices, NS.DE
local opt = NS.DB().ah
local signals = { SCAN = 0, COMPRAS_DE = 0, AH = {} }
NS.Listen("SCAN", function() signals.SCAN = signals.SCAN + 1 end)
NS.Listen("COMPRAS_DE", function() signals.COMPRAS_DE = signals.COMPRAS_DE + 1 end)
NS.Listen("AH", function(_, on) signals.AH[#signals.AH + 1] = on end)

local function openAH() AuctionHouseFrame._shown = true T.fire("AUCTION_HOUSE_SHOW") T.advance(0.3) end
local function closeAH() AuctionHouseFrame._shown = false T.fire("AUCTION_HOUSE_CLOSED") end
local function row(id, ilvl, price, qty, suffix)
    return { itemKey = { itemID = id, itemLevel = ilvl, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }, minPrice = price, totalQuantity = qty or 1 }
end
local function mode() return Scan.State().mode end
local function says(text) return Scan.State().text:find(text, 1, true) ~= nil end
local function answer(rows, full, event)
    A.browse, A.full = rows, full ~= false
    T.fire(event or "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
-- uma busca completa do comeco ao fim
local function fullScan(rows)
    T.advance(1)
    local started, why = Scan.Start("completa")
    ok(started, "a busca sai: " .. tostring(why))
    answer(rows)
    T.advance(0.5)
end
local function find(rows, id) for _, r in ipairs(rows) do if r.id == id then return r end end end
local function results(id, ilvl, suffix, event)
    T.fire(event or "ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = ilvl or 27, itemSuffix = suffix or 0, battlePetSpeciesID = 0 })
end
local function offer(auction, price, link, more)
    local o = { auctionID = auction, buyoutAmount = price, quantity = 1, itemLink = link, containsOwnerItem = false }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end
local function inspect(r, ilvl)
    T.advance(1)
    local sentOK, why = Scan.Inspect(r)
    ok(sentOK, "confere: " .. tostring(why))
    results(r.id, ilvl or r.ilvl, r.itemKey.itemSuffix)
end

-------------------------------------------------------------------------------
-- Banco estragado
-------------------------------------------------------------------------------
eq(opt.minProfit, 2000, "tipo errado volta ao padrao")
local listed = Scan.Rows("lista")
eq(#listed, 1, "da lista estragada so uma entrada presta")
eq(listed[1].id, CHEST, "a do peito") eq(listed[1].max, 0, "teto negativo vira 0")
eq(listed[1].reason, "sem_preco", "sem preco de material ainda")
eq(#Scan.Pending(), 1, "das compras estragadas so uma presta")
eq(Scan.Pending()[1].cost, 700, "a do escudo") eq(#Scan.Pending()[1].had, 0, "had torto vira vazio")
eq(Scan.Totals().pendingCost, 700, "totais") eq(Scan.Totals().profit, nil, "sem fila, sem lucro real")
Scan.ListClear()
eq(#Scan.Rows("lista"), 0, "lista limpa") eq(#Scan.Rows("comprados"), 1, "comprados")
eq(Scan.Forget(1), true, "esquece a compra") eq(Scan.Forget(1), false, "nao ha mais") eq(Scan.Forget({}), false, "compra estranha")
opt.bought = {}
opt.sortKey = "profit"
eq(Scan.State().mode, "parado", "parado") eq(Scan.IsRunning(), false, "nao roda") eq(Scan.Quote(), nil, "sem cotacao")
T.noErrors("banco estragado")

-------------------------------------------------------------------------------
-- Quando pode buscar
-------------------------------------------------------------------------------
local function cannot(text, m)
    local can, why = Scan.CanSearch()
    eq(can, false, m)
    ok(why:find(text, 1, true), m .. ": " .. tostring(why))
    local started = Scan.Start("completa")
    eq(started, false, m .. ": Start")
    eq(A.n.browse, 0, m .. ": nenhuma busca saiu")
end
cannot("abra a casa", "AH fechada")
T.fire("AUCTION_HOUSE_SHOW")
cannot("abra a casa", "evento sem a janela na tela")
openAH()
eq(signals.AH[#signals.AH], true, "sinal AH aberta")
cannot("Ler preços", "sem preco nenhum")
-- materiais: Soul 552, G.Astral 4498, L.Glimmering 7980, L.Brilliant 21122
P.SetManual(11083, 552) P.SetManual(11082, 4498) P.SetManual(11084, 7980) P.SetManual(14344, 21122)
T.advance(1)
T.combat = true cannot("combate", "em combate") T.combat = false
A.ready = false cannot("ocupada", "AH ocupada") A.ready = true
MercadorNS = { Scanner = { IsRunning = function() return true end, Busy = function() return false end } }
cannot("Mercador", "Mercador varrendo")
MercadorNS.Scanner = { IsRunning = function() return false end, Busy = function() return true end }
cannot("Mercador", "Mercador comprando")
MercadorNS.Scanner = { IsRunning = function() error("x") end, Busy = "sim" }
eq(Scan.CanSearch(), true, "Mercador com erro conta como livre")
MercadorNS = nil
Auctionator = { FullScan = { State = { InProgress = true } } }
cannot("Auctionator", "Auctionator lendo tudo")
Auctionator = nil
eq(Scan.CanSearch(), true, "livre")
opt.q2, opt.q3 = false, false
eq(Scan.Start("completa"), false, "nenhuma qualidade marcada") ok(says("qualidade"), "explica")
opt.q2, opt.q3 = true, true
eq(Scan.Start("outra"), false, "modo desconhecido")
eq(A.n.browse, 0, "nada saiu ate aqui")
A.fail.browse = true
eq(Scan.Start("completa"), false, "a AH recusou") eq(mode(), "parado", "parado de novo")
A.fail.browse = nil

-------------------------------------------------------------------------------
-- Valor de uma linha e "compre ate"
-------------------------------------------------------------------------------
-- arma 27: 552*.20*1.5 + 4498*.75*1.5 + 7980*.05 = 165.6 + 5060.25 + 399 = 5624.85 -> 5624 -> 5342
local net, e = Scan.Value(BOW, 27, 2, 2)
eq(e.value, 5624, "valor do arco") eq(net, 5342, "liquido do arco") eq(e.complete, true, "completo")
eq(Scan.Value(CHEST), 2250, "peito, pelos dados do item") eq(Scan.Value(SHIRT), nil, "camisa nao desencanta")
eq(Scan.Value(nil), nil, "sem id") eq(Scan.Value(T.SECRET), nil, "id secreto") eq(Scan.Value(LATE), nil, "ainda carregando")
-- arma 58, fragmento de 3 %: Illusion 1000 (22 %, media 1.5), G.Eternal 10000 (75 %, 1.5), L.Brilliant 21122 (3 %)
P.SetManual(16204, 1000) P.SetManual(16203, 10000)
net, e = Scan.Value(HAMMER)
eq(e.value, 330 + 11250 + 633, "fragmento pesa so 3 %") eq(net, 11602, "liquido")
eq(Scan.MaxPay(HAMMER), 9602, "aqui o lucro minimo de 20s limita")
-- exemplo da spec: liquido 12000, lucro 1000, retorno 20 -> 10000
local realExpected = DE.Expected
DE.Expected = function() return { net = 12000, value = 12632, complete = true, safe = 12000, safeComplete = true, yields = {} } end
opt.minProfit = 1000
eq(Scan.MaxPay(HAMMER), 10000, "compre ate = 10000")
opt.minProfit = 5000 eq(Scan.MaxPay(HAMMER), 7000, "lucro minimo limita")
opt.maxPrice = 6000 eq(Scan.MaxPay(HAMMER), 6000, "preco maximo limita")
opt.minProfit, opt.maxPrice = 20000, 0 eq(Scan.MaxPay(HAMMER), nil, "nunca paga: nil")
DE.Expected = function() return { net = 12000, value = 12632, complete = false, safe = 12000, safeComplete = false, yields = {} } end
opt.minProfit = 0 eq(Scan.MaxPay(HAMMER), nil, "valor parcial: sem compre ate")
DE.Expected = realExpected
opt.minProfit = 2000
P.SetManual(16204, nil) P.SetManual(16203, nil)
T.advance(1)

-------------------------------------------------------------------------------
-- Busca completa
-------------------------------------------------------------------------------
eq(A.n.browse, 1, "so a busca recusada ate aqui")
eq(Scan.Start("completa"), true, "procura sai")
eq(A.n.browse, 2, "uma busca")
eq(A.query.searchString, "", "sem texto") eq(A.query.minLevel, 0, "nivel minimo") eq(A.query.maxLevel, 0, "nivel maximo")
eq(#A.query.itemClassFilters, 2, "armas e armaduras") eq(A.query.itemClassFilters[1].classID, 2, "arma")
eq(table.concat(A.query.filters, ","), "5,6", "verde e azul") eq(A.query.sorts[1].reverseSort, false, "barato primeiro")
eq(mode(), "completa", "modo") eq(Scan.IsRunning(), true, "rodando") eq(Scan.Start("completa"), false, "segunda busca nao sai")
eq(A.n.browse, 2, "continua uma")
-- resposta de outra busca (so pano): ignorada
local cloth = {}
for i = 1, 25 do cloth[i] = row(2589, 0, 10 + i) end
answer(cloth)
eq(Scan.State().done, 0, "resposta alheia ignorada") eq(Scan.IsRunning(), true, "segue esperando")
-- pagina 1
answer({ row(CHEST, 27, 100, 3), row(SHIRT, 27, 100), row(2589, 0, 200), row(LATE, 27, 2000), row(BOW, 27, 3021, 50) }, false)
eq(Scan.State().done, 4, "4 linhas de equipamento (o pano ficou fora)")
eq(A.n.more, 0, "respeita o intervalo entre pedidos")
T.advance(0.6)
eq(A.n.more, 1, "pediu a pagina 2")
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") T.advance(0.6)
eq(A.n.more, 1, "aviso repetido da mesma pagina nao pede outra")
-- pagina 2 com repetida, so lance e secretas
A.browse[6], A.browse[7] = row(BOW, 27, 3021, 50), row(SHIELD, 27, 0)
A.browse[8] = { itemKey = { itemID = T.SECRET }, minPrice = 3022 }
A.browse[9] = { itemKey = T.SECRET, minPrice = 3022 }
A.browse[10] = T.SECRET
A.browse[11] = { itemKey = { itemID = SHIELD, itemLevel = T.SECRET, itemSuffix = T.SECRET }, minPrice = T.SECRET }
A.browse[12] = "lixo"
A.browse[13] = row(RING, 58, 15000)
A.full = true
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
eq(Scan.State().done, 5, "repetida, sem compra direta e secretas nao contam")
eq(mode(), "esperando", "espera os dados da espada") ok(says("carregando 1"), "diz que carrega")
T.advance(4)
eq(Scan.IsRunning(), false, "terminou") ok(says("5 itens vistos, 3 valem a pena"), "resumo") ok(says("carregando 1"), "a espada nao some calada")
eq(opt.lastScan.seen, 5, "ultimo scan: vistos") eq(opt.lastScan.found, 3, "achados") eq(opt.lastScan.mode, "completa", "modo") eq(opt.lastScan.pages, 2, "paginas")
ok(signals.SCAN > 0, "sinal SCAN")
ok(T.sounds > 0, "som de achado")

local rows, hidden = Scan.Rows("achados")
eq(#rows, 3, "arco, peito e anel")
eq(rows[1].id, RING, "maior lucro primeiro") eq(rows[2].id, BOW, "arco") eq(rows[3].id, CHEST, "peito")
eq(hidden.carregando, 1, "uma carregando") eq(hidden.nao_desencanta, 1, "camisa fora") eq(hidden.prejuizo, 0, "sem prejuizo")
local bow = rows[2]
eq(bow.key, "8183:27:0", "chave") eq(bow.profit, 5342 - 3021, "lucro") near(bow.roi, 76.8, 0.1, "retorno")
eq(bow.maxPay, 3342, "compre ate") eq(bow.quantity, 50, "a venda") eq(bow.complete, true, "completo") eq(bow.reason, nil, "sem motivo")
eq(bow.listed, false, "fora da lista") eq(bow.name, "Precision Bow", "nome") eq(bow.seenAt, NS.Now() - 4, "hora em que foi visto")
-- risco: po (20 %) nunca paga 3021; a essencia paga (4498*.95 = 4273)
near(bow.loss, 0.20, 0.001, "20 % de chance de perder") eq(bow.worst, 524, "pior caso: 1 po")

-- item que carregou depois entra
T.items[LATE].unloaded = nil
T.fire("GET_ITEM_INFO_RECEIVED", LATE, true)
T.advance(0.5)
eq(#Scan.Rows(), 4, "espada carregou e entrou") eq(Scan.State().loading, 0, "nada carregando")

-- regras, uma por uma
local function count(m, n, reason)
    local list, hid = Scan.Rows()
    eq(#list, n, m)
    if reason then ok((hid[reason] or 0) > 0, m .. ": motivo " .. reason) end
end
opt.minProfit = 3000 count("lucro minimo", 2, "prejuizo") opt.minProfit = 2000
opt.minROI = 100 count("retorno minimo", 2, "prejuizo") opt.minROI = 20
opt.maxPrice = 1600 count("preco maximo", 1, "caro") opt.maxPrice = 0
opt.maxLoss = 10 count("risco maximo", 2, "risco") opt.maxLoss = 100
opt.weapon = false count("sem armas", 2, "filtro") opt.weapon = true
opt.q3 = false count("sem azul", 3, "filtro") opt.q3 = true
opt.sortKey, opt.sortDesc = "price", false
eq(Scan.Rows()[1].id, CHEST, "ordem por preco crescente")
opt.sortKey, opt.sortDesc = "name", true
eq(Scan.Rows()[1].name, "Precision Bow", "ordem por nome decrescente")
opt.sortKey, opt.sortDesc = T.SECRET, true
eq(#Scan.Rows(), 4, "ordem estragada nao quebra")
opt.sortKey = "profit"
-- giro e estoque (Mercador): desconhecido passa
local realInfo = P.Info
P.Info = function(id) return id == 11082 and { salesPerDay = 2, stockDays = 9 } or {} end
opt.minSales = 5 count("giro: a essencia, principal no arco e no peito, vende 2 por dia", 1, "giro") opt.minSales = 0
opt.maxStockDays = 5 count("estoque: tudo com essencia astral sai", 1, "estoque") opt.maxStockDays = 0
P.Info = realInfo
-- preco sem dado some por "sem_preco"
P.SetManual(11082, nil) T.advance(1)
count("sem preco da essencia", 1, "sem_preco")
P.SetManual(11082, 4498) T.advance(1)
count("preco voltou", 4)
local before = bow.profit
P.SetManual(11082, 9000) T.advance(1)
ok(bow.profit > before, "material mais caro: a linha e refeita") P.SetManual(11082, 4498) T.advance(1)

-- regra de parada: passou do melhor desencante possivel
local cap = DE.BestCase({ 2, 3 })
Scan.Start("completa") A.n.more = 0
answer({ row(BOW, 27, 3021), row(RING, 58, cap + 1) }, false) T.advance(1)
eq(Scan.IsRunning(), false, "pagina passou do teto: para") eq(A.n.more, 0, "sem pedir mais")
-- fora de ordem: a regra nao vale
Scan.Start("completa")
answer({ row(BOW, 27, 9000), row(CHEST, 27, 100), row(RING, 58, cap + 1) }, false) T.advance(1)
eq(Scan.IsRunning(), true, "fora de ordem: continua") eq(A.n.more, 1, "pediu mais")
-- limite de paginas
opt.pages = 2
A.browse[4] = row(SHIELD, 27, 500) T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED") T.advance(1)
eq(Scan.IsRunning(), false, "limite de paginas") ok(says("página 2"), "explica") opt.pages = 30
-- vazia
T.advance(1) Scan.Start("completa") answer({}) eq(Scan.IsRunning(), true, "vazio de cara: espera") T.advance(2.6)
eq(Scan.IsRunning(), false, "fechou") ok(says("nada à venda"), "diz que nao ha nada")
-- lista que encolheu: recomeca sem repetir
Scan.Start("completa") answer({ row(BOW, 27, 100), row(CHEST, 27, 200), row(SHIELD, 27, 300) }, false) T.advance(0.6)
answer({ row(RING, 58, 400) }) T.advance(0.3)
eq(Scan.State().done, 4, "resposta trocada em vez de aumentada")
-- resposta grande, em fatias, com aviso no meio
local big = {}
for i = 1, 250 do big[i] = row(BOW, 27, 1000 + i, 1, i) end
T.advance(1) Scan.Start("completa") answer(big)
eq(Scan.State().done, 100, "100 linhas por fatia")
for i = 251, 320 do big[i] = row(BOW, 27, 1000 + i, 1, i) end
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED") T.advance(0.3)
eq(Scan.State().done, 320, "todas, uma vez so") eq(Scan.IsRunning(), false, "terminou") eq(#Scan.Rows(), 320, "todas valem")
-- sem resposta: uma tentativa a mais e para
T.advance(1) A.n.browse = 0 Scan.Start("completa") T.advance(10.5)
eq(A.n.browse, 2, "tentou de novo uma vez") T.advance(11)
eq(Scan.IsRunning(), false, "desistiu") ok(says("não respondeu"), "avisa") eq(A.n.browse, 2, "so duas")
-- AH segura o pedido
Scan.Start("completa") A.n.browse = 0
T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") eq(A.n.browse, 0, "nao repete na hora") T.advance(1.2)
eq(A.n.browse, 1, "repetiu depois do intervalo")
for _ = 1, 6 do T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") T.advance(2.5) end
eq(Scan.IsRunning(), false, "segurou demais: para") ok(says("ocupada demais"), "explica")
-- busca alheia no meio
T.advance(2) Scan.Start("completa") C_AuctionHouse.SendBrowseQuery({})
eq(Scan.IsRunning(), false, "busca de outro para a nossa") eq(Scan.State().stopReason, "outra busca", "motivo")
answer({ row(BOW, 27, 100) }) eq(Scan.State().done, 0, "a resposta do outro nao entra")
-- combate, parar, fechar
T.advance(2) Scan.Start("completa") T.fire("PLAYER_REGEN_DISABLED") eq(Scan.IsRunning(), false, "combate para")
T.advance(2) Scan.Start("completa") eq(Scan.Stop(), true, "parar") ok(says("parado"), "texto") eq(Scan.Stop(), false, "nada pra parar")
T.advance(2) Scan.Start("completa") closeAH() eq(Scan.IsRunning(), false, "fechar para") eq(signals.AH[#signals.AH], false, "sinal AH fechada")
T.advance(1) eq(Scan.Start("completa"), false, "fechada nao busca") openAH()
-- ritmo: com 20 por minuto, 15 pra leitura e 5 guardados pro jogador
T.advance(61) opt.perMinute = 20 A.n.more, A.n.browse = 0, 0
Scan.Start("completa") local page = {}
for i = 1, 25 do page[i] = row(BOW, 27, 1000 + i, 1, i) answer(page, false) T.advance(1.1) end
eq(A.n.browse + A.n.more, 15, "15 pedidos no minuto") eq(mode(), "esperando", "esperando a vez")
A.offers[BOW] = {}
eq(Scan.Inspect(find(Scan.Rows(), BOW)), true, "o clique do jogador ainda passa") eq(A.n.search, 1, "e sai na hora")
Scan.Stop() opt.perMinute = 60 T.advance(61)
T.noErrors("busca completa")

-------------------------------------------------------------------------------
-- Conferir (1o clique)
-------------------------------------------------------------------------------
fullScan({ row(CHEST, 27, 100, 3), row(BOW, 27, 3021, 50) })
bow = find(Scan.Rows(), BOW)
local chest = find(Scan.Rows(), CHEST)
eq(Scan.Buy(), false, "sem cotacao nao compra")
eq(Scan.Inspect(nil), false, "linha nenhuma") eq(Scan.Inspect({}), false, "linha torta")
A.n.search = 0
A.offers[BOW] = {
    offer(70, 100, bowLink, { containsOwnerItem = true }),          -- do proprio jogador
    offer(71, 101, bowLink, { containsOwnerItem = T.SECRET }),
    offer(72, 102, bowLink, { quantity = 5 }),
    offer(73, nil, bowLink), offer(74, T.SECRET, bowLink), offer(T.SECRET, 103, bowLink),
    offer(75, 104, chestLink),                                      -- link de outro item
    offer(76, 105, nil, { quantity = T.SECRET }), T.SECRET, "lixo",
    offer(78, 3300, bowLink), offer(77, 3021, bowLink),
}
T.advance(1)
eq(Scan.Inspect(bow), true, "confere a linha") eq(A.n.search, 1, "uma busca de item") eq(A.separate, true, "leiloes separados")
eq(mode(), "conferindo", "conferindo") eq(A.searched[#A.searched].itemID, BOW, "do item certo")
results(CHEST) eq(Scan.Quote(), nil, "resposta de outro item ignorada")
results(BOW, 27, 9) eq(Scan.Quote(), nil, "outro sufixo ignorado")
T.fire("ITEM_SEARCH_RESULTS_UPDATED", T.SECRET) T.fire("ITEM_SEARCH_RESULTS_UPDATED", nil) T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = T.SECRET })
eq(mode(), "conferindo", "chave secreta ignorada")
results(BOW, 28)
local q = Scan.Quote()
eq(q.auctionID, 77, "o mais barato que passa (proprios, agrupados e estranhos fora)") eq(q.price, 3021, "preco")
eq(q.net, 5342, "liquido") eq(q.profit, 2321, "lucro") near(q.loss, 0.2, 0.001, "risco") eq(q.link, bowLink, "link") eq(q.row, bow, "linha")
eq(q["until"], NS.Clock() + 8, "vale 8 s") eq(mode(), "confirmar", "esperando o segundo clique") ok(says("comprar por 30s 21c"), "texto do botao")
eq(#A.bids, 0, "conferir nao compra")
-- vence
T.advance(8.3) eq(Scan.Quote(), nil, "venceu") eq(Scan.Buy(), false, "vencida nao compra") eq(#A.bids, 0, "nenhum lance") eq(mode(), "parado", "parado")
-- o mesmo item em nivel menor e revalorizado pelo link
A.offers[CHEST] = { offer(80, 90, lowLink), offer(81, 150, chestLink) }
inspect(chest)
q = Scan.Quote()
eq(q.auctionID, 81, "o de nivel 12 nao paga: pega o de nivel 27") eq(q.ilvl, 27, "nivel de verdade")
Scan.CancelQuote() eq(Scan.Quote(), nil, "cancelada") eq(Scan.CancelQuote(), false, "nada a cancelar")
-- nenhum passa
A.offers[BOW] = { offer(90, 5000, bowLink) }
inspect(bow)
eq(Scan.Quote(), nil, "caro: sem cotacao") ok(says("50s: não vale mais"), "explica") eq(bow.price, 5000, "linha com o preco de agora")
eq(find(Scan.Rows(), BOW), nil, "saiu dos achados")
A.offers[BOW] = { offer(91, 3000, bowLink) } inspect(bow) ok(Scan.Quote(), "voltou a valer") Scan.CancelQuote()
-- sem link: vale o nivel da chave; sem nivel nenhum, nao cota
A.offers[BOW] = { offer(92, 3000, nil) } inspect(bow) ok(Scan.Quote(), "sem link: nivel da chave") Scan.CancelQuote()
T.advance(1) Scan.Inspect(bow) results(BOW, 0) eq(Scan.Quote(), nil, "sem link e sem nivel: nao arrisca") ok(says("carregando"), "explica")
-- agrupado, vazio, mercadoria
A.offers[CHEST] = { offer(93, 100, chestLink, { quantity = 3 }) } inspect(chest) eq(Scan.Quote(), nil, "agrupado") ok(says("juntos"), "explica")
A.offers[CHEST] = {} inspect(chest) ok(says("nenhum à venda"), "sumiu") eq(find(Scan.Rows(), CHEST), nil, "linha sai")
A.keyInfo[BOW] = { isCommodity = true, quality = 2 }
T.advance(1) A.n.search = 0 eq(Scan.Inspect(bow), false, "mercadoria recusada") eq(A.n.search, 0, "nem busca") A.keyInfo[BOW] = nil
-- mais paginas, no maximo 3
A.fullItem, A.n.moreItem = false, 0
A.offers[BOW] = { offer(94, 3100, bowLink) }
T.advance(1) Scan.Inspect(bow) results(BOW) eq(Scan.Quote(), nil, "espera o resto") T.advance(1) eq(A.n.moreItem, 1, "pagina 2")
results(BOW, 27, 0, "ITEM_SEARCH_RESULTS_ADDED") T.advance(1) eq(A.n.moreItem, 2, "pagina 3")
A.offers[BOW][2] = offer(95, 3000, bowLink) results(BOW, 27, 0, "ITEM_SEARCH_RESULTS_ADDED")
eq(Scan.Quote().auctionID, 95, "a da ultima pagina, mais barata") eq(A.n.moreItem, 2, "nao passa de 3 paginas") A.fullItem = true
-- cotacao some com busca alheia, combate e nova busca
C_AuctionHouse.SendSearchQuery({}) eq(Scan.Quote(), nil, "busca alheia cancela a cotacao")
inspect(bow) T.fire("PLAYER_REGEN_DISABLED") eq(Scan.Quote(), nil, "combate cancela")
T.advance(1) Scan.Inspect(bow) C_AuctionHouse.SendSellSearchQuery() eq(mode(), "parado", "busca alheia para a conferencia")
results(BOW) eq(Scan.Quote(), nil, "resposta depois disso nao vale")
-- sem resposta / segurada / erro / recusada
T.advance(1) Scan.Inspect(bow) T.advance(10.6) eq(mode(), "parado", "sem resposta") ok(says("clique de novo"), "avisa")
Scan.Inspect(bow) T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") eq(mode(), "parado", "segurada libera")
T.advance(2) Scan.Inspect(bow) T.fire("AUCTION_HOUSE_SHOW_ERROR", 1) eq(mode(), "parado", "erro libera")
T.advance(2) A.fail.search = true eq(Scan.Inspect(bow), false, "busca recusada") eq(mode(), "parado", "parado") A.fail.search = nil
-- AH ocupada: o clique espera a vez
T.advance(2) A.ready = false A.n.search = 0 eq(Scan.Inspect(bow), true, "aceita o clique") eq(A.n.search, 0, "ainda nao saiu")
results(BOW) eq(Scan.Quote(), nil, "resposta antes do pedido nao e nossa")
A.ready = true T.advance(0.3) eq(A.n.search, 1, "saiu quando liberou") results(BOW) ok(Scan.Quote(), "cotou") Scan.CancelQuote()
-- conferir no meio da busca
T.advance(2) Scan.Start("completa") answer({ row(BOW, 27, 3000, 50), row(CHEST, 27, 3001) }, false)
bow = find(Scan.Rows(), BOW)
eq(Scan.Inspect(bow), true, "confere com a busca rodando") eq(Scan.IsRunning(), false, "a busca parou") ok(#Scan.Rows() > 0, "os achados ficam")
T.advance(1) results(BOW) ok(Scan.Quote(), "cotou") Scan.CancelQuote()
T.noErrors("conferir")

-------------------------------------------------------------------------------
-- Comprar (2o clique)
-------------------------------------------------------------------------------
local function bid(auction, price)
    A.offers[BOW] = { offer(auction, price or 3000, bowLink) }
    inspect(bow)
    ok(Scan.Quote(), "cotacao pronta")
    return Scan.Buy()
end
local function lastBid() return A.bids[#A.bids] end
put(1, BOW, "G-velho")          -- um arco que o jogador ja tinha
local bids = #A.bids

A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow)
A.offers[BOW][1].buyoutAmount = 3100
eq(Scan.Buy(), false, "preco subiu") ok(says("mudou"), "explica") eq(Scan.Quote(), nil, "cotacao cai")
A.offers[BOW][1].buyoutAmount = 3000 inspect(bow) A.offers[BOW][1].buyoutAmount = 2000
eq(Scan.Buy(), false, "ate preco menor pede nova conferencia")
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) A.offers[BOW] = { offer(101, 3000, bowLink) }
eq(Scan.Buy(), false, "outro leilao pelo mesmo preco nao serve")
local bow20 = bowLink:gsub("60:::::", "61:::::") T.items[bow20] = { id = BOW, name = "Precision Bow", quality = 2, classID = 2, equipLoc = "INVTYPE_RANGED", ilvl = 28, link = bow20 }
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) A.offers[BOW][1].itemLink = bow20
eq(Scan.Buy(), false, "mesmo leilao e preco, mas a peca e de outro nivel")
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) T.now = T.now + 8
eq(Scan.Buy(), false, "vencida no instante exato, antes do relogio passar") ok(says("venceu"), "explica")
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) A.offers[BOW] = {}
eq(Scan.Buy(), false, "sumiu")
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) T.combat = true
eq(Scan.Buy(), false, "em combate nao compra") T.combat = false
A.ready = false eq(Scan.Buy(), false, "AH ocupada") A.ready = true ok(Scan.Quote(), "mas a cotacao continua")
T.money = 2999 eq(Scan.Buy(), false, "ouro insuficiente") ok(says("ouro insuficiente"), "explica") T.money = 10000000
inspect(bow) P.SetManual(11082, 100) eq(Scan.Buy(), false, "material caiu de preco entre os cliques") ok(says("não vale mais"), "explica")
P.SetManual(11082, 4498) T.advance(1)
opt.budget = 2999 inspect(bow) eq(Scan.Buy(), false, "orcamento da sessao") ok(says("orçamento"), "explica") opt.budget = 0
eq(#A.bids, bids, "nenhum lance ate aqui")

-- compra de verdade; dois cliques rapidos = um lance
bow.quantity = 50
eq(bid(100), true, "compra sai") eq(#A.bids, bids + 1, "um lance") eq(lastBid()[1], 100, "leilao do botao") eq(lastBid()[2], 3000, "preco do botao")
eq(Scan.Buy(), false, "segundo clique nao faz nada") eq(#A.bids, bids + 1, "continua um") eq(mode(), "comprando", "comprando")
eq(Scan.Start("completa"), false, "nao busca comprando") eq(Scan.Inspect(bow), false, "nem confere") eq(Scan.ReadMats(), false, "nem le precos")
C_AuctionHouse.SendBrowseQuery({}) eq(mode(), "comprando", "busca alheia nao derruba a compra")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999) eq(mode(), "comprando", "confirmacao de outro leilao ignorada")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", T.SECRET) eq(mode(), "comprando", "numero secreto nao confirma nada")
eq(#Scan.Pending(), 0, "nada anotado ainda")
T.money = T.money - 3000 T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 100)
eq(mode(), "parado", "confirmada") eq(Scan.Spent(), 3000, "gasto da sessao") eq(#Scan.Pending(), 1, "uma compra")
local p = Scan.Pending()[1]
eq(p.id, BOW, "compra: item") eq(p.cost, 3000, "custo") eq(p.auctionID, 100, "leilao") eq(p.link, bowLink, "link") eq(p.ilvl, 27, "nivel")
eq(p.had[1], "G-velho", "o que ja estava na bolsa") eq(p.used, false, "por desencantar") eq(p.char, "Player-1-0001", "personagem pelo identificador unico")
eq(bow.quantity, 49, "sobram 49") eq(bow.price, nil, "preco do proximo desconhecido") eq(bow.reason, "conferir", "confira o proximo")
ok(find(Scan.Rows(), BOW), "a linha fica") eq(Scan.State().next, bow, "botao oferece o proximo")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 100) eq(#Scan.Pending(), 1, "confirmacao repetida nao anota de novo") eq(Scan.Spent(), 3000, "nem gasta")
T.advance(0.3) ok(signals.COMPRAS_DE > 0, "sinal COMPRAS_DE")
-- leilao ja comprado que ainda aparece na resposta
A.offers[BOW] = { offer(100, 3000, bowLink) } inspect(bow) eq(Scan.Quote(), nil, "o mesmo leilao nao e oferecido de novo") bow.quantity = 50

-- 12 s sem resposta, com o ouro descontado: comprado, uma vez
eq(bid(102), true, "compra") T.money = T.money - 3000 T.advance(11) eq(mode(), "comprando", "11 s: espera") T.advance(1.5)
eq(#Scan.Pending(), 2, "ouro saiu: comprado") ok(says("confirmado pelo ouro"), "explica")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 102) eq(#Scan.Pending(), 2, "confirmacao atrasada nao repete") eq(Scan.Spent(), 6000, "gasto certo")
-- 12 s sem resposta e ouro igual
bids = #A.bids
eq(bid(103), true, "compra") T.advance(13) eq(mode(), "parado", "libera") ok(says("correio"), "manda ver o correio") eq(#Scan.Pending(), 2, "nao anota")
T.advance(30) eq(#A.bids, bids + 1, "nunca tenta de novo sozinho")
A.offers[BOW] = { offer(103, 3000, bowLink), offer(104, 3050, bowLink) } inspect(bow) eq(Scan.Quote().auctionID, 104, "o leilao duvidoso fica bloqueado")
opt.budget = 6000 + 3000 + 3049 eq(Scan.Buy(), false, "a compra duvidosa conta no orcamento") opt.budget = 0
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 103) T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 103) eq(#Scan.Pending(), 3, "confirmacao atrasada e anotada, uma vez") eq(Scan.Spent(), 9000, "gasto") bow.quantity = 50
-- ouro mudou por outro motivo: nao inventa
eq(bid(105), true, "compra") T.money = T.money - 777 T.advance(13) ok(says("correio"), "valor diferente: sem confirmacao") eq(#Scan.Pending(), 3, "nao anota")
-- erro ou pedido jogado fora com um lance no ar: pode ser de outra busca, entao espera
bids = #A.bids
eq(bid(106), true, "compra") T.fire("AUCTION_HOUSE_SHOW_ERROR", 3) eq(mode(), "comprando", "erro nao libera") ok(says("esperando para saber"), "explica") ok(not says("recusou"), "nunca diz que recusou sem saber")
eq(Scan.Buy(), false, "nao compra outro no meio") eq(Scan.Inspect(bow), false, "nem confere") T.advance(13) eq(mode(), "parado", "12 s: libera") ok(says("sem confirmação"), "vira duvida") eq(#A.bids, bids + 1, "um lance so")
eq(bid(107), true, "compra") T.money = T.money - 3000 T.fire("AUCTION_HOUSE_SHOW_ERROR", 3) eq(#Scan.Pending(), 4, "erro com o ouro descontado: comprado")
eq(bid(108), true, "compra") T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") eq(mode(), "comprando", "pedido jogado fora: segue esperando")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 108) eq(#Scan.Pending(), 5, "e a confirmacao vale") eq(mode(), "parado", "acabou") bow.quantity = 50
-- a sequencia da revisao: aviso alheio, segundo lance, orcamento de 30s. O segundo nao passa.
local spentNow = Scan.Spent()
A.offers[BOW] = { offer(150, 3000, bowLink), offer(151, 3000, bowLink) } inspect(bow) eq(Scan.Quote().auctionID, 150, "o primeiro") eq(Scan.Buy(), true, "compra") bids = #A.bids
T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") A.offers[BOW] = { offer(151, 3000, bowLink) } eq(Scan.Inspect(bow), false, "ainda esperando") T.advance(13)
inspect(bow) eq(Scan.Quote().auctionID, 151, "outro leilao pode ser conferido") opt.budget = spentNow + 9000 + 2999 eq(Scan.Buy(), false, "mas o lance em duvida conta (com os dois de antes, 9000)") eq(#A.bids, bids, "nenhum lance") ok(says("orçamento"), "explica") opt.budget = 0
T.money = T.money - 3000 T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 150) eq(Scan.Spent(), spentNow + 3000, "confirmada depois: gasto certo") eq(#Scan.Pending(), 6, "anotada") bow.quantity = 50
T.advance(3)
-- PlaceBid com erro
A.fail.bid = true eq(bid(109), false, "o jogo recusou") eq(mode(), "parado", "parado") A.fail.bid = nil
A.offers[BOW] = { offer(109, 3000, bowLink) } inspect(bow) eq(Scan.Quote(), nil, "nao oferece aquele de novo")
-- resposta dentro da propria chamada
A.onBid = function(id, price) T.money = T.money - price T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", id) end
eq(bid(110), true, "confirmacao imediata") eq(#Scan.Pending(), 7, "anotada uma vez") A.onBid = nil bow.quantity = 50
-- clique duplo dentro da chamada
A.onBid = function() eq(Scan.Buy(), false, "clique dentro do clique") end
bids = #A.bids eq(bid(111), true, "compra") eq(#A.bids, bids + 1, "um lance so") A.onBid = nil
-- AH fechada no meio
closeAH() eq(mode(), "parado", "fechou") ok(says("correio"), "sem confirmacao") eq(Scan.Buy(), false, "fechada nao compra")
openAH() eq(bid(112), true, "compra") T.money = T.money - 3000 closeAH() eq(#Scan.Pending(), 8, "fechou com o ouro descontado: comprado") openAH()
-- combate no meio da compra: a compra segue esperando
eq(bid(113), true, "compra") T.fire("PLAYER_REGEN_DISABLED") eq(mode(), "comprando", "combate nao perde a compra")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 113) eq(#Scan.Pending(), 9, "anotada")
eq(Scan.Totals().pending, 9, "totais: por desencantar")
NS.Queue = { Totals = function(range) return { profit = range == "tudo" and 4242 or 0 } end }
eq(Scan.Totals().profit, 4242, "lucro real vem da fila") NS.Queue = nil
eq(#Scan.Rows("comprados"), 9, "pagina comprados") eq(Scan.Rows("comprados")[1].purchase.auctionID, 113, "mais nova primeiro")
T.noErrors("comprar")

-------------------------------------------------------------------------------
-- Qual peca foi comprada aqui
-------------------------------------------------------------------------------
opt.bought = {}
-- entrega pelo correio: a caixa abre, as bolsas mudam, a caixa fecha
local function mail(fn) T.fire("MAIL_SHOW") fn() T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) T.fire("MAIL_CLOSED") T.advance(4) end
local function entry(slot) return NS.Bags.Slot(0, slot) end
opt.bought = { { t = 1, id = BOW, cost = 10, had = { "G-velho" }, link = bowLink, ilvl = 27, char = "Player-1-0001" },
    { t = 2, id = BOW, cost = 20, had = { "G-velho" }, link = bowLink, ilvl = 27, char = "Player-1-0001" } }
opt.bought[1].t, opt.bought[2].t = NS.Now() - 20, NS.Now() - 10
eq(Scan.Bought(entry(1)), nil, "o arco velho nao vira 'comprado'")
mail(function() put(2, BOW, "G-novo1") put(3, BOW, "G-novo2") put(4, BOW, "G-novo3") end)
eq(Scan.Bought(entry(2)), 10, "a mais velha primeiro") eq(Scan.Bought(entry(2)), 10, "a mesma peca, a mesma compra")
eq(Scan.Bought(entry(3)), 20, "a segunda") eq(Scan.Bought(entry(4)), nil, "acabaram as compras")
eq(Scan.Bought(nil), nil, "sem peca") eq(Scan.Bought({ id = T.SECRET }), nil, "id secreto")
eq(Scan.Consumed({ guid = "G-velho", id = BOW }), nil, "desencantar o velho nao gasta compra") eq(#Scan.Pending(), 2, "ainda duas")
eq(Scan.Consumed({ guid = "G-novo1", id = BOW, bought = 10 }), 10, "desencantou a primeira") eq(#Scan.Pending(), 1, "sobra uma")
eq(Scan.Consumed({ guid = "G-novo1", id = BOW }), nil, "so uma vez") eq(Scan.Consumed(nil), nil, "nada")
eq(Scan.Forget(1), true, "vai ficar com a segunda") eq(Scan.Bought(entry(3)), nil, "deixou de ser comprada")
-- compra nova: a peca guardada e a velha nao podem virar "comprada"
table.insert(opt.bought, { t = NS.Now(), id = BOW, cost = 30, had = {}, link = bowLink, ilvl = 27, char = "Player-1-0001", guid = "", hadN = 0, seen = {} })
eq(Scan.Bought(entry(3)), nil, "a guardada continua guardada")
-- sufixo e nivel do link
opt.bought = { { t = NS.Now(), id = CHEST, cost = 90, had = {}, link = lowLink, ilvl = 12, char = "Player-1-0001" } }
mail(function() put(5, CHEST, "G-peito") end) eq(Scan.Bought(entry(5)), nil, "outro sufixo: nao e a comprada")
mail(function() put(6, CHEST, "G-urso", lowLink) end) eq(Scan.Bought(entry(6)), 90, "o do Urso e")
-- sem guid: pela contagem
guidOn = false
opt.bought = { { t = NS.Now(), id = BOW, cost = 40, had = {}, hadN = 3, link = bowLink, ilvl = 27, char = "Player-1-0001" } }
T.put(0, 4, nil) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) mail(function() put(4, BOW, "x") end)
eq(Scan.Bought(entry(1)), nil, "sem guid: velho") eq(Scan.Bought(entry(3)), nil, "sem guid: velho") eq(Scan.Bought(entry(4)), 40, "sem guid: so uma, a ultima")
eq(Scan.Consumed({ id = BOW, link = bowLink }), nil, "sem guid e sem marca: nao gasta") eq(Scan.Consumed({ id = BOW, link = bowLink, bought = 40 }), 40, "com marca: gasta")
guidOn = true

-- outro personagem: o que ele ja tinha nao foi comprado; o que chegar depois foi
local function login(player, bought)
    -- a sessao anterior acabou: ela dividiria o mesmo banco salvo
    for _, f in ipairs(T.frames) do if rawget(f, "_scripts").OnEvent then rawset(f, "_events", {}) end end
    EncantadorDB = { ah = { bought = bought } }
    T.player = player
    function UnitGUID(unit) return unit == "player" and ("Player-1-" .. player) or nil end
    local ns = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Sound.lua", "Prices.lua", "Bags.lua", "DE/Learn.lua", "DE/Value.lua", "AH/Scan.lua" })
    return ns
end
local now = GetServerTime()
local day = 24 * 3600
T.bags = {}
T.put(0, 1, BOW) T.bags[0][1].guid = "ALT-velho"
local alt = login("Banco Teste", {
    { t = now - 5, id = BOW, cost = 50, had = {}, link = bowLink, ilvl = 27, char = "Player-1-0001" },
    { t = now - 40 * day, id = RING, cost = 60, had = {}, char = "Player-1-0001" },
    { t = now - 40 * day, usedAt = now - 2 * day, id = RING, cost = 61, used = true, guid = "x", char = "Player-1-0001" },
    { t = now - 40 * day, usedAt = now - 31 * day, id = RING, cost = 62, used = true, guid = "y", char = "Player-1-0001" },
})
eq(alt.Scan.Bought({ id = BOW, guid = "ALT-velho", link = bowLink, bag = 0, slot = 1 }), nil, "antes de olhar as bolsas: nao marca")
T.fire("PLAYER_ENTERING_WORLD", true, false) T.advance(0.5)
eq(alt.Scan.Bought(alt.Bags.Slot(0, 1)), nil, "o que ele ja tinha nao e compra")
mail(function() T.put(0, 2, BOW) T.bags[0][2].guid = "ALT-novo" end)
eq(alt.Scan.Bought(alt.Bags.Slot(0, 2)), 50, "o que chegou depois e")
eq(#EncantadorDB.ah.bought, 2, "30 dias: sairam a perdida e a gasta velha")
local told = false
for _, line in ipairs(T.printed) do if line:find("não chegou às bolsas", 1, true) then told = true end end
ok(told, "avisa da compra que nunca chegou")
T.noErrors("compras lembradas")

-------------------------------------------------------------------------------
-- Sessao nova: lista salva, candidatos, busca rapida, precos
-------------------------------------------------------------------------------
T.bags = {}
AuctionHouseFrame._shown = false
NS = login("Azr Teste", {})
Scan, P, opt = NS.Scan, NS.Prices, NS.DB().ah
P.SetManual(11083, 552) P.SetManual(11082, 4498) P.SetManual(11084, 7980) P.SetManual(14344, 21122)
T.advance(1)

-- lista
eq(Scan.ListAdd(2589), false, "pano nao entra") eq(Scan.ListAdd("abc"), false, "texto nao entra") eq(Scan.ListAdd(nil), false, "nada") eq(Scan.ListAdd(T.SECRET), false, "secreto")
local kBow = Scan.ListAdd(bowLink, 2500)
eq(kBow, "8183:27:0", "chave do link") eq(opt.list[kBow].max, 2500, "teto do jogador") eq(opt.list[kBow].src, "manual", "origem") eq(opt.list[kBow].name, "Precision Bow", "nome")
local kLow = Scan.ListAdd(lowLink) eq(kLow, "9001:12:55", "com sufixo")
local lrow = find(Scan.Rows("lista"), BOW)
eq(lrow.maxPay, 2500, "compre ate = teto do jogador") eq(lrow.listed, true, "na lista") eq(lrow.reason, "nao_visto", "ainda nao procurado")
Scan.ListSetMax(kBow, 99999) eq(find(Scan.Rows("lista"), BOW).maxPay, 3342, "teto do jogador nunca passa do calculado")
Scan.ListSetMax(kBow, nil) eq(opt.list[kBow].max, 0, "sem teto: usa o calculado") eq(Scan.ListSetMax("nada", 5), false, "chave errada") eq(Scan.ListSetMax(T.SECRET, 5), false, "chave secreta")
eq(Scan.ListRemove(kLow), true, "tira") eq(Scan.ListRemove(kLow), false, "ja saiu") eq(#Scan.Rows("lista"), 1, "sobra o arco")

-- candidatos sem Mercador
local cand, pend, why = Scan.Candidates()
eq(#cand, 0, "sem Mercador: vazio") eq(pend, 0, "nada pendente") eq(why, "Mercador sem dados", "com motivo")
MercadorNS = { Market = { Each = function() error("quebrou") end } }
cand, pend, why = Scan.Candidates(true) eq(#cand, 0, "Mercador quebrado") ok(why:find("erro", 1, true), "motivo")
-- dados tortos
T.items[LATE].unloaded = true
MercadorNS = { Market = {
    AgeHours = function() return 6 end,
    Each = function(fn)
        fn("x", {}) fn(nil, nil) fn(BOW, nil) fn(T.SECRET, { minBuyout = 5 }) fn(RING, "x") fn(SHIELD, { minBuyout = T.SECRET, reference = "1" })
        fn(2589, { minBuyout = 1 })
        fn(BOW, { minBuyout = 3000, reference = 9000 }) fn(CHEST, { reference = 100 }) fn(HAMMER, { minBuyout = 9999999 })
        fn(LATE, { minBuyout = 2000 })
        return 5
    end,
} }
cand, pend = Scan.Candidates(true)
eq(#cand, 2, "arco e peito") eq(pend, 1, "a espada carrega") eq(find(cand, BOW).price, 3000, "menor anuncio") eq(find(cand, CHEST).price, 100, "sem ele, a referencia")
eq(find(cand, BOW).src, "mercador", "origem") eq(find(cand, BOW).marketAge, 6, "idade do dado") eq(Scan.IsRunning(), false, "nada busca na AH")
T.items[LATE].unloaded = nil T.advance(1)          -- chegou sem evento
cand, pend = Scan.Candidates() eq(#cand, 3, "a espada chegou") eq(pend, 0, "nada pendente")
opt.minProfit = 2300 eq(#Scan.Rows("candidatos"), 2, "regras valem aqui tambem") opt.minProfit = 2000
eq(Scan.ListAdd(find(cand, CHEST)), "9001:0:0", "candidato vai pra lista so com o id") eq(opt.list["9001:0:0"].src, "mercador", "origem") Scan.ListRemove("9001:0:0")
-- item que nunca carrega: desiste
T.items[LATE].unloaded = true
NS = login("Azr Teste", {}) NS.Prices.SetManual(11083, 552) NS.Prices.SetManual(11082, 4498) NS.Prices.SetManual(11084, 7980) NS.Prices.SetManual(14344, 21122)
cand, pend = NS.Scan.Candidates() eq(pend, 1, "carregando") T.advance(12) cand, pend = NS.Scan.Candidates() eq(pend, 0, "desistiu depois de 10 s") eq(#cand, 2, "os outros ficam")
T.items[LATE].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", LATE, true) eq(#NS.Scan.Candidates(), 3, "mas se chegar, entra")
-- sem Market.Each: tabela crua, conferida campo a campo
MercadorNS = {}
MercadorMarket = { stamp = GetServerTime() - 7200, data = { [BOW] = { 3000, 3500, 0, 0, 0, 1, 1, 0 }, [CHEST] = { 0, 100 }, [RING] = "x", [HAMMER] = {}, x = { 5 }, [SHIELD] = { T.SECRET } } }
cand = NS.Scan.Candidates(true) eq(#cand, 2, "tabela crua") near(find(cand, BOW).marketAge, 2, 0.01, "idade pelo carimbo") eq(find(cand, CHEST).price, 100, "mediana")
MercadorMarket.data = "x" cand, pend, why = NS.Scan.Candidates(true) eq(why, "Mercador sem dados", "tabela torta")
MercadorMarket.data = { [BOW] = { 3000 } } MercadorMarket.stamp = MercadorMarket.stamp + 60 eq(#NS.Scan.Candidates(), 1, "carimbo novo: le de novo")

-- vigiar no Mercador
local watched = {}
MercadorNS.Watch = { Add = function(id, most) watched[#watched + 1] = { id, most } return true end }
Scan = NS.Scan opt = NS.DB().ah
local cbow = Scan.Candidates()[1]
eq(Scan.WatchInMercador(cbow), true, "vigia") eq(watched[1][1], BOW, "id") eq(watched[1][2], 3342, "ate o compre ate")
eq(Scan.WatchInMercador({ id = 1, itemKey = { itemSuffix = 5 }, maxPay = 9 }), false, "com sufixo nao") eq(Scan.WatchInMercador({ id = 1, itemKey = { itemSuffix = 0 } }), false, "sem valor nao") eq(Scan.WatchInMercador(nil), false, "nada")
MercadorNS.Watch.Add = function() error("x") end eq(Scan.WatchInMercador(cbow), false, "erro do Mercador") MercadorNS.Watch = nil eq(Scan.WatchInMercador(cbow), false, "sem Mercador")
eq(#watched, 1, "so o clique vigiou")

-- busca rapida
openAH() A.n.keys, A.batches = 0, {}
eq(Scan.Start("lista"), false, "lista vazia") ok(Scan.State().text:find("vazia", 1, true), "explica")
Scan.ListAdd(RING) Scan.ListAdd(SHIELD)
eq(Scan.Start("rapida"), true, "busca rapida sai") eq(A.n.keys, 1, "uma busca por chaves") eq(#A.batches[1], 3, "lista e candidatos") eq(mode(), "candidatos", "modo") eq(Scan.State().total, 3, "total")
answer(cloth) T.advance(0.3) eq(Scan.IsRunning(), true, "resposta alheia ignorada")
answer({ row(BOW, 27, 2900, 4), row(RING, 58, 15000) })
T.advance(0.3) eq(Scan.IsRunning(), true, "falta o escudo: espera 0,4 s") T.advance(0.5) eq(Scan.IsRunning(), false, "seguiu")
eq(#Scan.Rows(), 2, "arco e anel") eq(find(Scan.Rows("lista"), SHIELD).reason, "sem_leilao", "nenhum a venda agora") eq(find(Scan.Rows("lista"), RING).price, 15000, "a lista mostra o preco achado")
eq(find(Scan.Rows(), RING).listed, true, "marcado como da lista") eq(opt.lastScan.mode, "rapida", "modo salvo")
-- lotes de 100
for i = 1, 230 do local id = 20000 + i T.item(id, { name = "Axe" .. i, quality = 2, classID = 2, equipLoc = "INVTYPE_WEAPON", ilvl = 27 }) Scan.ListAdd(id) end
A.n.keys, A.batches = 0, {} T.advance(1) Scan.Start("lista")
for b = 1, 3 do
    local out = {} for i, key in ipairs(A.batches[b]) do out[i] = row(key.itemID, 27, 1000 + i) end
    answer(out) T.advance(1.5)
end
eq(A.n.keys, 3, "tres lotes") eq(#A.batches[1], 100, "100 por lote") eq(#A.batches[3], 32, "o resto") eq(Scan.IsRunning(), false, "terminou") eq(#Scan.Rows(), 231, "todas valem, menos o escudo (lucro abaixo do minimo)")
-- lote sem resposta: 6 s cada, depois avisa
Scan.ListClear() Scan.ListAdd(RING) T.advance(1) Scan.Start("lista") T.advance(5.5) eq(Scan.IsRunning(), true, "5,5 s: espera") T.advance(1) eq(Scan.IsRunning(), false, "6 s: desiste")
ok(Scan.State().text:find("não respondeu", 1, true), "avisa") eq(find(Scan.Rows("lista"), RING).reason, "nao_visto", "sem resposta nao e 'nenhum a venda'")
-- dados do item chegam tarde: espera ate 1,2 s
T.item(9100, { name = "Slow", quality = 2, classID = 2, ilvl = 27, equipLoc = "INVTYPE_WEAPON", unloaded = true })
Scan.ListClear() Scan.ListAdd(9100) A.n.keys = 0 T.advance(1) Scan.Start("lista") eq(A.n.keys, 0, "espera os dados") T.advance(1.6) eq(A.n.keys, 1, "vai assim mesmo") Scan.Stop()
-- sem a busca por chaves: le tudo e avisa
local realKeys = C_AuctionHouse.SearchForItemKeys C_AuctionHouse.SearchForItemKeys = nil
A.n.browse = 0 T.advance(1) eq(Scan.Start("lista"), true, "cai na completa") eq(A.n.browse, 1, "busca de categoria") answer({ row(BOW, 27, 3000) }) T.advance(0.5)
ok(Scan.State().text:find("não tem a busca rápida", 1, true), "avisa") eq(Scan.ReadMats(), false, "sem ela nao le materiais") C_AuctionHouse.SearchForItemKeys = realKeys

-- teto da lista vale na conferencia
Scan.ListClear() Scan.ListAdd(BOW, 2500) A.offers[BOW] = { offer(200, 2600, bowLink) } T.advance(1)
bow = Scan.Rows("lista")[1] inspect(bow, 27) eq(Scan.Quote(), nil, "acima do teto da lista") A.offers[BOW] = { offer(201, 2400, bowLink) } inspect(bow, 27) eq(Scan.Quote().price, 2400, "dentro do teto") Scan.CancelQuote()

-- ler precos dos materiais, sem preco nenhum antes
for id in pairs(NS.DB().prices.manual) do NS.DB().prices.manual[id] = nil end
MercadorNS, MercadorMarket = nil, nil
T.fire("PLAYER_LOGIN") NS.Emit("OPCAO", "prices") T.advance(6)
eq(Scan.CanSearch(), false, "sem preco nao procura item")
NS.Prof = { Reagents = function() return { [7078] = true, [3371] = true, [11083] = true } end }
A.n.keys, A.batches = 0, {} local kept = #Scan.Rows("lista")
eq(Scan.ReadMats(), true, "mas le preco") eq(#A.batches[1], #NS.Mats.All() + 1, "materiais e reagentes, sem os de vendedor e sem repetir") ok(Scan.State().text:find("lendo preço de 25", 1, true), "texto")
answer({ row(11083, 0, 552), row(7078, 0, 9000) }) T.advance(1.5) eq(Scan.IsRunning(), false, "terminou") ok(Scan.State().text:find("2 de 25", 1, true), "resumo")
eq(NS.Prices.Get(11083), 552, "o Prices guardou") eq(NS.Prices.Get(7078), 9000, "reagente tambem") eq(#Scan.Rows("lista"), kept, "a lista nao mexe") eq(opt.lastScan.mode, "completa", "ler precos nao conta como busca")
eq(Scan.ReadMats({ 3371 }), false, "so vendedor: nada a buscar") T.advance(1) eq(Scan.ReadMats({ 7078, "x", T.SECRET }), true, "lista propria") eq(#A.batches[2], 1, "um item") Scan.Stop()

-------------------------------------------------------------------------------
-- Casos maldosos
-------------------------------------------------------------------------------
P = NS.Prices
P.SetManual(11083, 552) P.SetManual(11082, 4498) P.SetManual(11084, 7980) P.SetManual(14344, 21122)
T.advance(2) Scan.ListClear()
-- busca rapida enquanto o Mercador ainda carrega itens: espera, e so entao pergunta
T.items[LATE].unloaded = true
local fourth = login("Azr Teste", {})
fourth.Prices.SetManual(11083, 552) fourth.Prices.SetManual(11082, 4498) fourth.Prices.SetManual(11084, 7980)
MercadorNS = { Market = { Each = function(fn) fn(LATE, { minBuyout = 2000 }) fn(BOW, { minBuyout = 3000 }) return 2 end } }
T.fire("AUCTION_HOUSE_SHOW") T.advance(1) A.n.keys, A.batches = 0, {}
eq(fourth.Scan.Start("rapida"), true, "aceita o clique") eq(A.n.keys, 0, "ainda le o Mercador") ok(fourth.Scan.State().text:find("faltam 1", 1, true), "diz quantos faltam")
T.items[LATE].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", LATE, true) T.advance(1)
eq(A.n.keys, 1, "saiu com os dados") eq(#A.batches[1], 2, "os dois candidatos") fourth.Scan.Stop()
-- fechar a AH nessa espera
T.items[LATE].unloaded = true
fourth = login("Azr Teste", {})
fourth.Prices.SetManual(11083, 552) fourth.Prices.SetManual(11082, 4498) fourth.Prices.SetManual(11084, 7980)
T.fire("AUCTION_HOUSE_SHOW") T.advance(1) A.n.keys = 0 eq(fourth.Scan.Start("rapida"), true, "de novo") closeAH() T.items[LATE].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", LATE, true) T.advance(20)
eq(A.n.keys, 0, "AH fechada: nada sai") eq(fourth.Scan.IsRunning(), false, "parado") MercadorNS = nil
Scan, P, opt = fourth.Scan, fourth.Prices, fourth.DB().ah NS = fourth P.SetManual(14344, 21122)
openAH() T.advance(1)
-- a busca falhou no servidor: uma tentativa a mais
A.n.browse = 0 Scan.Start("completa") T.fire("AUCTION_HOUSE_BROWSE_FAILURE") T.advance(1.5) eq(A.n.browse, 2, "falha: tenta de novo uma vez") T.fire("AUCTION_HOUSE_BROWSE_FAILURE") eq(Scan.IsRunning(), false, "segunda falha: para") T.advance(20) eq(A.n.browse, 2, "e nao insiste")
-- a AH nunca mais libera
Scan.Start("completa") answer({ row(BOW, 27, 3000, 9) }, false) A.ready = false T.advance(35) eq(Scan.IsRunning(), false, "AH travada: nao espera pra sempre") eq(#Scan.Rows(), 1, "o que leu fica") A.ready = true
-- aviso de liberada adianta o pedido
T.advance(1) Scan.Start("completa") A.ready = false A.n.more = 0 answer({ row(BOW, 27, 3000, 9) }, false) T.advance(1) eq(A.n.more, 0, "segurado") A.ready = true T.fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") eq(A.n.more, 1, "saiu no aviso")
answer({ row(BOW, 27, 3000, 9), row(BOW, 40, 3000, 9) }) T.advance(1)
-- resposta atrasada de outra linha do mesmo item (outro nivel) nao vira cotacao desta
A.offers[BOW] = { offer(300, 3000, bowLink) } bow = find(Scan.Rows(), BOW) T.advance(1)
local r27 for _, r in ipairs((Scan.Rows())) do if r.ilvl == 27 then r27 = r end end
Scan.Inspect(r27) results(BOW, 40) eq(Scan.Quote(), nil, "nivel 40 e de outra linha") results(BOW, 27) ok(Scan.Quote(), "nivel 27 e desta")
-- ouro ilegivel: nao compra
local realMoney = GetMoney GetMoney = function() return T.SECRET end bids = #A.bids eq(Scan.Buy(), false, "ouro secreto") eq(#A.bids, bids, "nenhum lance") GetMoney = realMoney
-- depois de tudo, um clique ainda compra um, e so um
inspect(r27) eq(Scan.Buy(), true, "compra") T.advance(60) eq(#A.bids, bids + 1, "um lance em um minuto") eq(Scan.Rows("comprados")[1], nil, "sem confirmacao nada e anotado")
-- resultados ficam com a AH fechada, mas nao se compra deles
closeAH() ok(#Scan.Rows() > 0, "achados continuam na tela") eq(Scan.Inspect(r27), false, "sem AH nao confere") eq(Scan.Buy(), false, "nem compra")
T.noErrors("casos maldosos")

-------------------------------------------------------------------------------
-- Copias que nao sao a comprada: vinculada, vestida, de saque ou troca
-------------------------------------------------------------------------------
local fifth
local function fresh(bought)
    T.bags, worn = {}, {}
    fifth = login("Azr Teste", bought or {})
    fifth.Prices.SetManual(11083, 552) fifth.Prices.SetManual(11082, 4498) fifth.Prices.SetManual(11084, 7980)
    T.fire("PLAYER_ENTERING_WORLD", true, false) T.advance(1)
end
local function bag(slot, guid, bound)
    T.put(0, slot, guid and BOW, { bound = bound })
    if guid then T.bags[0][slot].guid = guid end
end
local function bags() T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) end
local function costAt(slot) return fifth.Scan.Bought(fifth.Bags.Slot(0, slot)) end
local function buyBow(auction)
    Scan = fifth.Scan
    if not Scan.State().open then openAH() end
    fullScan({ row(BOW, 27, 3000, 9) })
    A.offers[BOW] = { offer(auction, 3000, bowLink) }
    inspect(find(Scan.Rows(), BOW)) ok(Scan.Buy(), "compra") T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", auction)
    return Scan.Pending()[#Scan.Pending()]
end
-- vestida na hora da compra, depois tirada pra bolsa
fresh() worn[18] = { id = BOW, guid = "V-vestido", link = bowLink } worn[1] = { id = CHEST, guid = "V-peito" } worn[2] = { id = T.SECRET, link = T.SECRET }
bag(1, "V-bolsa") bags()
local bought5 = buyBow(400)
eq(table.concat(bought5.had, ","), "V-bolsa,V-vestido", "ja havia: bolsas e vestidas") eq(bought5.hadN, 2, "duas")
worn[18] = nil bag(2, "V-vestido") bags() eq(costAt(2), nil, "a que estava vestida nao vira comprada") eq(costAt(1), nil, "nem a da bolsa")
-- vinculada nunca
bag(3, "V-novo", true) bags() eq(costAt(3), nil, "vinculada nao e comprada") eq(fifth.Scan.Bought({ id = BOW, guid = "V-x", link = bowLink, bound = T.SECRET }), nil, "vinculo secreto: na duvida, nao")
bag(3) bags() mail(function() bag(3, "V-novo2") end) eq(costAt(3), 3000, "solta e nova: e a comprada") bag(3, "V-novo2", true) eq(costAt(3), nil, "vinculou depois: deixou de ser")
-- sem guid: a vestida entra na conta das velhas, a vinculada nao recebe a marca
guidOn = false fresh() worn[18] = { id = BOW, link = bowLink } bag(1, "x") bags() eq(buyBow(401).hadN, 2, "sem guid: duas velhas")
worn[18] = nil bag(2, "x") bags() eq(costAt(1), nil, "sem guid: velha") eq(costAt(2), nil, "sem guid: a que estava vestida")
mail(function() bag(3, "x") bag(4, "x", true) end) eq(costAt(4), nil, "sem guid: vinculada") eq(costAt(3), 3000, "sem guid: a ultima solta e a comprada") guidOn = true
-- saque ou troca entre a compra e o correio
fresh() bags() buyBow(402)
bag(1, "M-saque") eq(costAt(1), nil, "antes mesmo de a bolsa avisar") bags() eq(costAt(1), nil, "de saque: nao e a comprada") eq(#fifth.Scan.Pending(), 1, "a compra continua esperando")
T.fire("MAIL_SHOW") bags() eq(costAt(1), nil, "abrir o correio nao transforma a de saque")
bag(2, "M-correio") bags() T.fire("MAIL_CLOSED") T.advance(20) eq(costAt(2), 3000, "a do correio e, mesmo perguntando depois") eq(costAt(1), nil, "a de saque nao")
-- bolsa que so avisa logo depois de fechar o correio
buyBow(403) T.fire("MAIL_SHOW") T.fire("MAIL_CLOSED") T.advance(2) bag(3, "M-atraso") bags() eq(costAt(3), 3000, "dentro da folga de 3 s") buyBow(404) T.fire("MAIL_SHOW") T.fire("MAIL_CLOSED") T.advance(4) bag(4, "M-tarde") bags() eq(costAt(4), nil, "depois da folga nao")
-- saque entre o clique e a confirmacao, sem outra leitura da bolsa ate o correio
fresh() Scan = fifth.Scan openAH() fullScan({ row(BOW, 27, 3000, 9) }) A.offers[BOW] = { offer(406, 3000, bowLink) } inspect(find(fifth.Scan.Rows(), BOW)) ok(fifth.Scan.Buy(), "lance") bag(1, "C-saque") bags() T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 406)
T.fire("MAIL_SHOW") bag(2, "C-correio") bags() T.fire("MAIL_CLOSED") T.advance(4) eq(costAt(1), nil, "a de saque ja estava la") eq(costAt(2), 3000, "a do correio")
-- cliente que nao avisa do correio: a janela dele na tela tambem prova
buyBow(405) MailFrame = T.mock("MailFrame") bag(5, "M-janela") bags() eq(costAt(5), 3000, "MailFrame aberta") MailFrame = nil
-- nunca se abriu o correio nesta sessao: nada e "comprado"
fresh({ { t = GetServerTime() - 5, id = BOW, cost = 3000, had = {}, link = bowLink, ilvl = 27, char = "Player-1-Azr Teste" } })
bag(1, "S-saque") bags() eq(costAt(1), nil, "saque antes do primeiro correio") mail(function() end) eq(costAt(1), nil, "nem depois dele")
-- ja estava na bolsa quando a sessao comecou: origem desconhecida, nao vale
guidOn = false fresh({ { t = GetServerTime() - 5, id = BOW, cost = 3000, had = {}, hadN = 0, link = bowLink, ilvl = 27, char = "Player-1-Azr Teste" } })
bag(1, "s") bags() eq(costAt(1), nil, "sem guid: saque nao vale") mail(function() bag(2, "s") end) eq(costAt(2), 3000, "sem guid: a do correio") eq(costAt(1), nil, "sem guid: a de saque continua fora") guidOn = true
closeAH()

-------------------------------------------------------------------------------
-- /reload: gasto, duvida e leiloes ja mandados continuam; login de verdade zera
-------------------------------------------------------------------------------
local function reload(initial, sudden)
    if not sudden then closeAH() end local char, saved = EncantadorCharDB, EncantadorDB.ah.bought
    fifth = login("Azr Teste", saved) EncantadorCharDB = char
    fifth.Prices.SetManual(11083, 552) fifth.Prices.SetManual(11082, 4498) fifth.Prices.SetManual(11084, 7980)
    T.fire("PLAYER_ENTERING_WORLD", initial, not initial) T.advance(1) openAH() Scan, opt = fifth.Scan, fifth.DB().ah
end
local function quote(...)       -- leiloes a venda -> o que foi cotado
    fullScan({ row(BOW, 27, 3000, 9) }) local list = {} for i, id in ipairs({ ... }) do list[i] = offer(id, 3000, bowLink) end
    A.offers[BOW] = list inspect(find(Scan.Rows(), BOW)) return Scan.Quote() and Scan.Quote().auctionID
end
fresh() buyBow(500) eq(Scan.Spent(), 3000, "gastou") eq(quote(501), 501, "outro") ok(Scan.Buy(), "lance") T.advance(13) ok(says("sem confirmação"), "em duvida")
reload(false) eq(Scan.Spent(), 3000, "o gasto sobrevive ao /reload")
eq(quote(500, 501, 502), 502, "o comprado e o duvidoso continuam fora") opt.budget = 8999 eq(Scan.Buy(), false, "gasto + duvida + este passam do orcamento") opt.budget = 9000 ok(quote(502) and Scan.Buy(), "no limite passa") opt.budget = 0
-- /reload no meio da compra: vira duvida, e a confirmacao atrasada ainda vale
eq(next(EncantadorCharDB.ahSessao.unsure) ~= nil, true, "salvo antes da resposta") reload(false, true) eq(Scan.State().mode, "parado", "nada esperando") eq(quote(502, 503), 503, "o lance no ar nao e oferecido de novo") opt.budget = 11999 eq(Scan.Buy(), false, "e conta no orcamento") opt.budget = 0
local before5 = #Scan.Pending() T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 502) eq(#Scan.Pending(), before5 + 1, "confirmada depois do /reload") eq(Scan.Spent(), 6000, "gasto") eq(Scan.Pending()[before5 + 1].cost, 3000, "custo") eq(Scan.Pending()[before5 + 1].name, "Precision Bow", "nome")
T.fire("PLAYER_ENTERING_WORLD", false, false) eq(Scan.Spent(), 6000, "trocar de zona nao zera") T.fire("PLAYER_ENTERING_WORLD", T.SECRET) eq(Scan.Spent(), 6000, "nem valor secreto")
reload(true) eq(Scan.Spent(), 0, "login de verdade: conta nova") eq(quote(501), 501, "e nada bloqueado")
-- salvo estragado
closeAH() EncantadorCharDB = { ahSessao = { spent = "x", skip = 5, unsure = { [1] = "x", a = {}, [2] = { price = -1, id = 5 }, [3] = { price = 3000 }, [501] = { price = 100, id = BOW } } } }
fifth = login("Azr Teste", {}) fifth.Prices.SetManual(11083, 552) fifth.Prices.SetManual(11082, 4498) fifth.Prices.SetManual(11084, 7980) T.fire("PLAYER_ENTERING_WORLD", false, true) T.advance(1) openAH() Scan, opt = fifth.Scan, fifth.DB().ah
eq(Scan.Spent(), 0, "gasto torto") eq(quote(3, 501), 3, "so o registro inteiro bloqueia") opt.budget = 3099 eq(Scan.Buy(), false, "e so ele conta") opt.budget = 3100 ok(quote(3) and Scan.Buy(), "3000 + 100") opt.budget = 0
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 3) T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 501) eq(Scan.Spent(), 3100, "registro sem nome nem link tambem fecha")

-------------------------------------------------------------------------------
-- Preco de material que nao serve pra comprar
-------------------------------------------------------------------------------
do
    fresh() Scan, P, opt = fifth.Scan, fifth.Prices, fifth.DB().ah openAH()
    P.SetManual(11082, nil) local key = "Forever-Horde"
    local function mats(units, price) fifth.DB().prices.seen[key] = nil answer({ row(11082, 0, price, units) }) T.advance(6) end
    -- a da revisao: uma unidade de essencia a 20g com o Mercador dizendo 40s
    MercadorNS = { Market = { Info = function(id) return id == 11082 and { reference = 4000, median = 4000, minBuyout = 4000, stamp = GetServerTime() - 3600, quantity = 200 } or nil end } }
    mats(1, 200000) local pay = Scan.MaxPay(BOW, 27, 2, 2) ok(pay and pay < 6000, "compre ate segue a referencia, nao o anuncio solitario: " .. tostring(pay))
    MercadorNS = nil mats(1, 200000) eq(Scan.MaxPay(BOW, 27, 2, 2), nil, "sem referencia: nao recomenda") local can, reason = Scan.CanSearch() eq(can, true, "os outros materiais ainda servem")
    opt.q3 = false eq(Scan.Start("completa"), true, "busca sai") answer({ row(BOW, 27, 100, 5), row(CHEST, 27, 101, 5) }) T.advance(1)
    local rows5, hid = Scan.Rows() eq(#rows5, 0, "barato, mas ninguem sabe quanto vale") eq(hid.preco_fraco, 2, "motivo") ok(Scan.ReasonText("preco_fraco"):find("poucos leilões", 1, true), "texto")
    -- o resto dos materiais ja pagaria: mesmo assim falta mais de 10 % do valor
    opt.minProfit = 100 T.advance(1) eq(Scan.MaxPay(CHEST, 27, 2, 4), nil, "sem compre ate") rows5, hid = Scan.Rows() eq(#rows5, 0, "nem com lucro minimo baixo") eq(hid.preco_fraco, 2, "pelo preco, nao pelo lucro") opt.minProfit = 2000
    mats(300, 4498) T.advance(1) eq(#Scan.Rows(), 2, "com 300 a venda, vale")
    -- fragmento (5 %) de preco velho nao trava, mas conta como perda no risco: 20 % + 5 %
    P.SetManual(11084, nil) fifth.DB().prices.seen[key][11084] = { 7980, GetServerTime() - 80 * 3600, 300 } T.advance(6) fifth.Emit("PRECOS") T.advance(1)
    A.offers[BOW] = { offer(602, 1100, bowLink) } bow = find(Scan.Rows(), BOW) opt.maxLoss = 22 inspect(bow) eq(Scan.Quote(), nil, "risco com o preco velho contado como perda") opt.maxLoss = 26 inspect(bow) ok(Scan.Quote(), "25 % cabe em 26 %") eq(Scan.Quote().net, 4963, "o liquido deixa o fragmento de fora") Scan.CancelQuote() opt.maxLoss = 100
    P.SetManual(11084, 7980) T.advance(1)
    -- o preco envelhece entre conferir e comprar
    A.offers[BOW] = { offer(601, 100, bowLink) } bow = find(Scan.Rows(), BOW) inspect(bow) ok(Scan.Quote(), "cotou") bids = #A.bids
    fifth.DB().prices.seen[key][11082][2] = GetServerTime() - 80 * 3600 fifth.Emit("OPCAO", "prices")
    eq(Scan.Buy(), false, "preco velho: nao compra") eq(#A.bids, bids, "nenhum lance") ok(says("preço de material velho"), "explica")
    -- so precos velhos ou fracos: nem procura
    for id in pairs(fifth.DB().prices.manual) do P.SetManual(id, nil) end T.advance(1) can, reason = Scan.CanSearch() eq(can, false, "nada serve") ok(reason:find("velhos ou de poucos leilões", 1, true), "diz por que: " .. tostring(reason)) 
    P.SetManual(20725, 90000) T.advance(1) eq(Scan.CanSearch(), true, "um preco bom existe") eq(Scan.Start("completa"), false, "mas nada do que se procura da esse material") ok(says("velhos ou de poucos leilões"), "explica") P.SetManual(20725, nil) opt.q3 = true
    closeAH()
end
T.noErrors("copias")

-- com a fila de verdade: a peca comprada aqui entra na fila com o custo, a velha nao
local hasQueue = io.open(base .. "DE/Queue.lua")
if hasQueue then
    hasQueue:close()
    function IsPlayerSpell() return true end
    T.bags = {}
    T.put(0, 1, BOW) T.bags[0][1].guid = "Q-velho"
    EncantadorDB = { ah = { bought = { { t = GetServerTime() - 5, id = BOW, cost = 3000, had = { "Q-velho" }, link = bowLink, ilvl = 27, char = UnitGUID("player") } } } }
    EncantadorCharDB = nil
    local q4 = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Sound.lua", "Prices.lua", "Bags.lua", "Prof.lua",
        "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "DE/Queue.lua", "AH/Scan.lua", "AH/Shop.lua" })
    q4.Prices.SetManual(11083, 552) q4.Prices.SetManual(11082, 4498) q4.Prices.SetManual(11084, 7980)
    T.fire("PLAYER_ENTERING_WORLD", true, false) T.advance(2) mail(function() T.put(0, 2, BOW) T.bags[0][2].guid = "Q-novo" end) T.advance(1)
    local costs = {}
    for _, item in ipairs(q4.Queue.List()) do costs[item.entry.guid] = item.bought or 0 end
    eq(costs["Q-novo"], 3000, "fila: comprada, com o custo") ok((costs["Q-velho"] or 0) == 0, "fila: a velha nao")
    eq(q4.Scan.Consumed({ guid = "Q-novo", id = BOW, link = bowLink, bought = 3000 }), 3000, "desencantou")
    eq(type(q4.Scan.Totals().profit), "number", "lucro real lido da fila de verdade")
    T.noErrors("fila de verdade")
end

-- ingles: todo texto tem traducao
NS, Scan = fifth, fifth.Scan NS.DB().ui.lang = "en"
closeAH() eq(select(2, Scan.CanSearch()), "open the auction house", "ingles") eq(Scan.ReasonText("prejuizo"), "below your minimum profit", "motivo em ingles") eq(Scan.ReasonText("?"), "", "motivo desconhecido")

T.done("scan")
