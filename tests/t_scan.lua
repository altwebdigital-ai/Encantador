-- Motor da aba Desencantar: procurar, conferir, comprar, falhas.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- AH de mentira ---------------------------------------------------------------
local AHm = { browse = {}, full = true, ready = true, offers = {}, calls = { browse = 0, more = 0, search = {}, bid = {} },
    keyInfo = {}, failBrowse = false, failBid = false }
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return AHm.ready end,
    SendBrowseQuery = function(q) if AHm.failBrowse then error("x") end AHm.calls.browse = AHm.calls.browse + 1 AHm.query = q end,
    GetBrowseResults = function() return AHm.browse end,
    HasFullBrowseResults = function() return AHm.full end,
    RequestMoreBrowseResults = function() AHm.calls.more = AHm.calls.more + 1 end,
    GetItemKeyInfo = function(key) return AHm.keyInfo[key.itemID] end,
    SendSearchQuery = function(key) AHm.calls.search[#AHm.calls.search + 1] = key end,
    GetNumItemSearchResults = function(key) return #(AHm.offers[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return (AHm.offers[key.itemID] or {})[i] end,
    HasFullItemSearchResults = function() return true end,
    RequestMoreItemSearchResults = function() end,
    PlaceBid = function(auction, price) if AHm.failBid then error("x") end AHm.calls.bid[#AHm.calls.bid + 1] = { auction, price } end,
}

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Prices.lua", "DE/Learn.lua", "DE/Value.lua", "AH/Scan.lua" })
local Scan, P = NS.Scan, NS.Prices
local signals = 0
NS.Listen("SCAN", function() signals = signals + 1 end)

local function row(id, ilvl, price, qty, suffix)
    return { itemKey = { itemID = id, itemLevel = ilvl, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }, minPrice = price, totalQuantity = qty or 1 }
end
local function status(pt) return Scan.Status():find(pt, 1, true) ~= nil end

-- itens: arco verde 27, peito verde 27, anel azul 58, pano (nao desencanta), item sem dados
T.item(8183, { name = "Precision Bow", quality = 2, classID = 2, equipLoc = "INVTYPE_RANGED", ilvl = 27 })
T.item(9001, { name = "Chest of Test", quality = 2, classID = 4, equipLoc = "INVTYPE_CHEST", ilvl = 27 })
T.item(9002, { name = "Blue Ring", quality = 3, classID = 4, equipLoc = "INVTYPE_FINGER", ilvl = 58 })
T.item(9003, { name = "Shirt", quality = 2, classID = 4, equipLoc = "INVTYPE_BODY", ilvl = 27 })
T.item(9004, { name = "Late Sword", quality = 2, classID = 2, equipLoc = "INVTYPE_WEAPON", ilvl = 27, unloaded = true })

-- sem AH aberta
eq(Scan.Start(), false, "AH fechada: nao procura")
ok(status("Abra a casa"), "avisa pra abrir a AH")

T.fire("AUCTION_HOUSE_SHOW")
T.advance(0.3)
ok(status("Procurar"), "AH aberta: convida a procurar")

-- sem preco de material: nao adianta procurar
eq(Scan.Start(), false, "sem preco: nao procura")
ok(status("Sem preço de material"), "explica a falta de preco")
eq(AHm.calls.browse, 0, "nenhuma busca saiu")

-- precos (de venda): Soul 552, G.Astral 4498, L.Glimmering 7980, L.Brilliant 21122
P.SetManual(11083, 552) P.SetManual(11082, 4498) P.SetManual(11084, 7980) P.SetManual(14344, 21122)
-- arma 26-30 = 5625 bruto -> 5343 liquido ; armadura 26-30 = 552*.75*1.5 + 4498*.2*1.5 + 7980*.05 = 2369.4 -> 2369 -> 2250
-- azul 56-65 = 21122*.995 = 21016.39 (nexus sem preco) -> parcial

-- combate
T.combat = true
eq(Scan.Start(), false, "em combate nao procura")
T.combat = false

-- AH ocupada
AHm.ready = false
eq(Scan.Start(), false, "AH ocupada: nao procura")
ok(status("ocupada"), "avisa que esta ocupada")
AHm.ready = true

-- busca recusada
AHm.failBrowse = true
eq(Scan.Start(), false, "busca recusada")
eq(Scan.Phase(), "idle", "volta a parado")
AHm.failBrowse = false

-- procura normal: pagina 1 incompleta
eq(Scan.Start(), true, "procura sai")
eq(AHm.calls.browse, 1, "uma busca")
eq(#AHm.query.itemClassFilters, 2, "armas e armaduras")
eq(#AHm.query.filters, 2, "verde e azul (epico desligado)")
eq(Scan.IsRunning(), true, "rodando")
AHm.full = false
AHm.browse = { row(8183, 27, 3021, 50), row(9001, 27, 100, 3), row(9003, 27, 100), row(9004, 27, 2000) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Scan.Progress().seen, 4, "4 itens vistos")
eq(Scan.IsRunning(), true, "ainda rodando (ha mais paginas)")
T.advance(0.5)
eq(AHm.calls.more, 1, "pediu a pagina 2")
-- pagina 2: o anel azul e um item caro
AHm.browse[#AHm.browse + 1] = row(9002, 58, 15000)
AHm.browse[#AHm.browse + 1] = row(8183, 27, 3021, 50)      -- repetido: nao conta de novo
AHm.full = true
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
eq(Scan.Progress().seen, 5, "5 itens (repetido ignorado)")
eq(Scan.IsRunning(), false, "terminou")
ok(Scan.Progress().done, "marcado como pronto")
T.advance(0.3)
ok(signals > 0, "sinal SCAN saiu")

local rows = Scan.Rows()
eq(#rows, 2, "arco e peito dao lucro (camisa nao desencanta, azul parcial escondido, espada sem dados)")
eq(rows[1].id, 8183, "maior lucro primeiro")
eq(rows[1].profit, 5343 - 3021, "lucro do arco")
eq(rows[2].id, 9001, "peito depois") eq(rows[2].profit, 2250 - 100, "lucro do peito")
ok(rows[1].roi > 76 and rows[1].roi < 77, "retorno do arco ~76,9%")

-- item que carregou depois entra na lista
T.items[9004].unloaded = nil
T.fire("GET_ITEM_INFO_RECEIVED", 9004, true)
T.advance(0.3)
rows = Scan.Rows()
eq(#rows, 3, "espada carregou e entrou")

-- filtros
local opt = NS.DB().scan
opt.minProfit = 2500
eq(#Scan.Rows(), 1, "lucro minimo 25s: sobra a espada (3343)")
opt.minProfit = 2000
opt.minROI = 100
eq(#Scan.Rows(), 2, "retorno minimo 100%: espada e peito")
opt.minROI = 20
opt.budget = 1600
eq(#Scan.Rows(), 1, "teto 16s: so o peito")
opt.budget = 0
opt.weapons = false
eq(#Scan.Rows(), 1, "sem armas: so o peito")
opt.weapons = true
opt.onlyPriced = false
eq(#Scan.Rows(), 4, "mostrando parciais: entra o anel azul")
opt.onlyPriced = true
opt.blue = false
eq(#Scan.Rows(), 3, "azul desligado")
opt.blue = true

-- teto: pagina so com item mais caro que o melhor desencante encerra a procura
AHm.calls.more = 0
Scan.Start()
AHm.full = false
AHm.browse = { row(8183, 27, 3021, 50) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
T.advance(0.5)
eq(AHm.calls.more, 1, "pediu mais")
AHm.browse[2] = row(9001, 27, 9999999)
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
eq(Scan.IsRunning(), false, "pagina cara demais: para")

-- limite de paginas
opt.maxPages = 2
Scan.Start()
AHm.browse = { row(8183, 27, 3021, 50) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
T.advance(0.5)
AHm.browse[2] = row(9001, 27, 1500, 3)
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
eq(Scan.IsRunning(), false, "parou no limite de paginas")
ok(status("páginas"), "explica o limite")
opt.maxPages = 40

-- resposta vazia: espera 2 s e fecha com mensagem certa
Scan.Start()
AHm.browse = {}
AHm.full = true
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Scan.IsRunning(), true, "vazio de cara: espera")
T.advance(2.5)
eq(Scan.IsRunning(), false, "fechou")
ok(status("Nada à venda"), "mensagem de nada a venda")

-- AH muda: sem resposta nenhuma
Scan.Start()
T.advance(11)
eq(Scan.Phase(), "idle", "sem resposta: desiste")
ok(status("não respondeu"), "avisa")

-- lista de novo pro fluxo de compra
Scan.Start()
AHm.full = true
AHm.browse = { row(8183, 27, 3021, 50), row(9001, 27, 100, 3) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
rows = Scan.Rows()
local bow = rows[1]
eq(bow.id, 8183, "arco na lista")

-------------------------------------------------------------------------------
-- Conferir e comprar
-------------------------------------------------------------------------------
AHm.offers[8183] = {
    { auctionID = 77, buyoutAmount = 3021, quantity = 1, itemLink = "|Hitem:8183:0|h[Precision Bow]|h" },
    { auctionID = 78, buyoutAmount = 3500, quantity = 1, itemLink = "|Hitem:8183:0|h[Precision Bow]|h" },
    { auctionID = 79, buyoutAmount = 100, quantity = 1, containsOwnerItem = true },     -- leilao do proprio jogador: fora
}
eq(Scan.Buy(), false, "sem cotacao nao compra")
eq(Scan.Inspect(bow), true, "confere a linha")
eq(#AHm.calls.search, 1, "busca do item saiu")
eq(Scan.Phase(), "detail", "conferindo")
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9001, itemLevel = 27, itemSuffix = 0 })
eq(Scan.Quote(), nil, "resposta de outro item e ignorada")
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
local q = Scan.Quote()
ok(q ~= nil, "cotacao montada")
eq(q.auction, 77, "o leilao mais barato") eq(q.price, 3021, "preco")
ok(status("Confirma"), "pede confirmacao")

-- o leilao muda antes do clique: nao compra
AHm.offers[8183][1].buyoutAmount = 3100
eq(Scan.Buy(), false, "preco mudou: nao compra")
eq(#AHm.calls.bid, 0, "nenhum lance")
ok(status("mudou"), "avisa que mudou")
AHm.offers[8183][1].buyoutAmount = 3021

-- cotacao vence
Scan.Inspect(bow)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
T.advance(9)
eq(Scan.Quote(), nil, "cotacao venceu sozinha")
eq(Scan.Buy(), false, "vencida nao compra")

-- compra de verdade
Scan.Inspect(bow)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
eq(Scan.Buy(), true, "compra sai no clique")
eq(AHm.calls.bid[1][1], 77, "lance no leilao certo") eq(AHm.calls.bid[1][2], 3021, "pelo preco certo")
eq(Scan.Phase(), "purchase", "esperando confirmacao")
eq(Scan.Buy(), false, "segundo clique no meio da compra nao faz nada")
eq(Scan.Start(), false, "nao procura no meio da compra")
eq(#AHm.calls.bid, 1, "um lance so")
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
eq(Scan.Phase(), "purchase", "confirmacao de outro leilao e ignorada")
local bought
NS.Listen("COMPROU", function(_, id, cost) bought = id .. ":" .. cost end)
T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
eq(Scan.Phase(), "idle", "compra confirmada")
eq(bought, "8183:3021", "sinal COMPROU")
eq(Scan.CostOf(8183), 3021, "custo anotado")
eq(Scan.PendingCount(8183), 1, "um arco esperando desencante")
eq(#Scan.Bought(), 1, "historico de compras")
eq(Scan.Session().spent, 3021, "gasto da sessao")
eq(bow.qty, 49, "sobram 49 na linha")
eq(Scan.Consume(8183), 3021, "desencantou: tira da lista")
eq(Scan.Consume(8183), nil, "nao ha mais")
eq(Scan.PendingCount(8183), 0, "lista vazia")

-- linha agrupada: nao compra por aqui
AHm.offers[9001] = { { auctionID = 90, buyoutAmount = 1500, quantity = 3 } }
local chest = Scan.Rows()[2]
Scan.Inspect(chest)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9001, itemLevel = 27, itemSuffix = 0 })
eq(Scan.Quote(), nil, "agrupado: sem cotacao")
ok(status("juntos"), "explica")

-- preco subiu e o lucro caiu abaixo do minimo
AHm.offers[9001] = { { auctionID = 91, buyoutAmount = 2200, quantity = 1 } }
Scan.Inspect(chest)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9001, itemLevel = 27, itemSuffix = 0 })
eq(Scan.Quote(), nil, "lucro abaixo do minimo: sem cotacao")
ok(status("abaixo do seu mínimo"), "explica")
eq(chest.price, 2200, "linha atualizada com o preco de agora")

-- sem ouro
AHm.offers[9001] = { { auctionID = 92, buyoutAmount = 100, quantity = 1 } }
T.money = 50
Scan.Inspect(chest)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9001, itemLevel = 27, itemSuffix = 0 })
ok(status("Ouro insuficiente"), "sem ouro")
T.money = 1000 * 10000

-- leilao sumiu
AHm.offers[9001] = {}
Scan.Inspect(chest)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9001, itemLevel = 27, itemSuffix = 0 })
ok(status("Nada listado"), "sumiu")
eq(#Scan.Rows(), 1, "linha sem leilao sai da lista")

-- compra recusada pelo jogo
AHm.offers[8183] = { { auctionID = 80, buyoutAmount = 3021, quantity = 1 } }
bow = Scan.Rows()[1]
Scan.Inspect(bow)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
AHm.failBid = true
eq(Scan.Buy(), false, "PlaceBid deu erro")
eq(Scan.Phase(), "idle", "volta a parado")
AHm.failBid = false

-- compra sem confirmacao (12 s)
Scan.Inspect(bow)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
eq(Scan.Buy(), true, "compra sai")
T.advance(13)
eq(Scan.Phase(), "idle", "sem confirmacao: libera")
ok(status("sem confirmação"), "manda conferir o correio")
eq(Scan.PendingCount(8183), 0, "nao anota compra nao confirmada")

-- erro da AH no meio da compra
Scan.Inspect(bow)
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
Scan.Buy()
T.fire("AUCTION_HOUSE_SHOW_ERROR")
eq(Scan.Phase(), "idle", "erro libera")
ok(status("erro na compra"), "avisa do erro")

-- conferencia segurada pela AH
Scan.Inspect(bow)
T.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
eq(Scan.Phase(), "idle", "busca segurada: libera")

-- conferencia sem resposta
Scan.Inspect(bow)
T.advance(11)
eq(Scan.Phase(), "idle", "sem resposta: libera")

-- Mercador comprando: espera
MercadorNS = { Scanner = { state = { pending = { kind = "purchase" } } } }
eq(Scan.Start(), false, "Mercador comprando: nao procura")
eq(Scan.Inspect(bow), false, "nem confere")
MercadorNS.Scanner.state.pending = nil
eq(Scan.Inspect(bow), true, "Mercador livre: confere")

-- fechar a AH no meio da compra
T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 8183, itemLevel = 27, itemSuffix = 0 })
Scan.Buy()
T.fire("AUCTION_HOUSE_CLOSED")
eq(Scan.Phase(), "idle", "AH fechada: parado")
ok(status("correio"), "manda conferir o correio")
eq(Scan.Buy(), false, "nada a comprar com a AH fechada")

-- preco de material muda: a conta das linhas e refeita
T.fire("AUCTION_HOUSE_SHOW")
local before = bow.profit
P.SetManual(11082, 9000)
T.advance(1)
ok(bow.profit > before, "essencia mais cara: lucro da linha sobe")

-- item com valor secreto na resposta nao quebra
Scan.Start()
AHm.browse = { { itemKey = { itemID = T.SECRET }, minPrice = 10 }, { itemKey = { itemID = 8183, itemLevel = 27 }, minPrice = T.SECRET }, row(8183, 27, 3021, 1) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(Scan.Progress().seen, 1, "linhas secretas ignoradas")

T.done("scan")
