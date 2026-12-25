-- Prices.lua: fontes, trava de isca, captura passiva, vendedor, textos.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near

-- Addons e APIs de mentira ----------------------------------------------------
local calls = { mercador = 0, auctionator = 0 }
local mercador = {}         -- [id] = tabela de Info, ou "erro"
local market = {
    Info = function(id)
        calls.mercador = calls.mercador + 1
        if mercador[id] == "erro" then error("Mercador quebrou") end
        return mercador[id]
    end,
    AgeHours = function() return 6 end,
}
local auc, aucAge, aucVendor = {}, {}, {}
local dbUpdate
local auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(caller, id)
        assert(caller == "Encantador")
        calls.auctionator = calls.auctionator + 1
        if auc[id] == "erro" then error("Auctionator quebrou") end
        return auc[id]
    end,
    GetAuctionAgeByItemID = function(_, id) return aucAge[id] end,
    GetVendorPriceByItemID = function(_, id) return aucVendor[id] end,
    RegisterForDBUpdate = function(caller, fn) assert(caller == "Encantador") dbUpdate = fn end,
} } }
Auctionator = auctionator
local browse, commodity = {}, {}
C_AuctionHouse = {
    GetBrowseResults = function() if browse == "erro" then error("x") end return browse end,
    GetNumCommoditySearchResults = function(id) return #(commodity[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return commodity[id][i] end,
}
local merchant = {}
GetMerchantNumItems = function() return #merchant end
GetMerchantItemLink = function(i) return merchant[i].link end
C_MerchantFrame = { GetItemInfo = function(i) return merchant[i] end }

-- Banco salvo torto: nada disto pode dar erro ------------------------------
local HORDE = "Forever-Horde"
EncantadorDB = { prices = { manual = "x", seen = { [HORDE] = { [11137] = "lixo", [11176] = { "a", "b" }, [16204] = { 900 }, [10998] = { T.SECRET, 1 } }, Outro = 3 },
    vendor = { [159] = "caro", [160] = -4 }, useMercador = "sim", baitPct = {} } }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Prices.lua" })
local P = NS.Prices
local signals = {}
NS.Listen("PRECOS", function(_, id) signals[#signals + 1] = id or "varios" end)
local function get(id) local price, source, age = P.Get(id) return tostring(price) .. " " .. tostring(source), age end
local function fresh() T.advance(6) end         -- vence a memoria de 5 s
local HOUR = 3600
local function ago(h) return NS.Now() - h * HOUR end
local function seen() return NS.DB().prices.seen[HORDE] end

eq(type(NS.DB().prices.manual), "table", "manual torto vira tabela")
eq(NS.DB().prices.useMercador, true, "opcao torta volta ao padrao") eq(NS.DB().prices.baitPct, 50, "baitPct volta a 50")
eq(P.Get(11137), nil, "leitura torta e ignorada") eq(P.Get(11176), nil, "registro torto") eq(P.Get(10998), nil, "secreto salvo")
eq(get(16204), "900 antigo", "leitura sem hora vale como antiga")
eq(P.Vendor(159), nil, "vendedor torto") eq(P.Vendor(160), nil, "vendedor negativo")
ok(#P.Status() >= 4, "status com banco torto")
NS.DB().prices.seen = {}
fresh()

-------------------------------------------------------------------------------
-- Taxa, chave do reino
-------------------------------------------------------------------------------
eq(P.Net(100), 95, "Net(100)") eq(P.Net(1), 0, "Net(1)") eq(P.Net(10000), 9500, "5%") eq(P.Net(nil), 0, "Net nil") eq(P.Net(T.SECRET), 0, "Net secreto")
for n = 20, 4000, 20 do ok(P.Net(n) == n * 19 / 20, "Net exato em " .. n) end
eq(P.RealmKey(), HORDE, "reino-faccao")

-------------------------------------------------------------------------------
-- Ordem das fontes
-------------------------------------------------------------------------------
eq(P.Get(11083), nil, "sem fonte: nil") eq(P.Info(11083), nil, "Info nil")
fresh()
P.Record(11083, 480)
seen()[11083][2] = ago(25)
fresh()
local text, age = get(11083)
eq(text, "480 antigo", "25 h e sem outra fonte: antigo") near(age, 25, 0.01, "idade")

-- auxForever: precisa do link
local auxLink
AuxForeverAPI = { GetLatestPrice = function(link) auxLink = link return 490, 3 end }
fresh()
eq(get(11083), "480 antigo", "item nao carregado: aux espera")
local link = T.item(11083, { name = "Soul Dust", quality = 1 })
fresh()
text, age = get(11083)
eq(text, "490 aux", "aux ganha do antigo") eq(age, 72, "3 dias = 72 h") eq(auxLink, link, "recebeu o link")

auc[11083], aucAge[11083] = 500, 2
fresh()
text, age = get(11083)
eq(text, "500 auctionator", "Auctionator ganha do aux") eq(age, 48, "2 dias = 48 h")
aucAge[11083] = nil
fresh()
text, age = get(11083)
eq(age, nil, "sem idade: desconhecida")

MercadorNS = { Market = market }
mercador[11083] = { reference = 552, median = 560, minBuyout = 543, stamp = ago(6), salesPerDay = 5659.5, quantity = 9014, stockDays = 1.6 }
fresh()
text, age = get(11083)
eq(text, "552 mercador", "Mercador ganha, pela referencia") near(age, 6, 0.01, "6 h")
eq((P.Buy(11083)), 543, "comprar: menor preco listado") eq(select(2, P.Buy(11083)), "mercador", "fonte da compra")
mercador[11082] = { median = 4400, minBuyout = 4300, stamp = ago(1) }
mercador[11084] = { minBuyout = 7980 }
eq(get(11082), "4400 mercador", "sem referencia: mediana")
text, age = get(11084)
eq(text, "7980 mercador", "so o menor preco") eq(age, 6, "sem hora no item: idade do banco")
mercador[10940] = { reference = 10, stamp = ago(-5) }
eq(select(2, get(10940)), 0, "hora no futuro: idade 0")

eq(P.Record(11083, 530), true, "leitura aceita")
text, age = get(11083)
eq(text, "530 scan", "leitura propria fresca ganha") near(age, 0, 0.01, "agora")
local info = P.Info(11083)
eq(info.price, 530, "Info: preco da leitura") eq(info.source, "scan", "Info: fonte")
eq(info.quantity, 9014, "giro vem do Mercador mesmo assim") near(info.stockDays, 1.6, 0.001, "dias de estoque") near(info.salesPerDay, 5659.5, 0.01, "vendas por dia")
info.price = 1
eq(P.Info(11083).price, 530, "Info devolve tabela nova")

signals = {}
eq(P.SetManual(11083, 600), true, "grava manual")
eq(get(11083), "600 manual", "manual ganha de tudo") eq(P.Manual(11083), 600, "Manual") eq(signals[1], 11083, "PRECOS com o id")

-- leitura de 25 h perde do Mercador
P.SetManual(11083, nil)
eq(P.Manual(11083), nil, "manual tirado")
seen()[11083][2] = ago(25)
fresh()
eq(get(11083), "552 mercador", "25 h perde do Mercador")

-- fontes desligadas
NS.DB().prices.useMercador = false NS.Emit("OPCAO", "prices", "useMercador")
eq(get(11083), "500 auctionator", "Mercador desligado")
NS.DB().prices.useAuctionator = false NS.Emit("OPCAO", "prices", "useAuctionator")
eq(get(11083), "490 aux", "Auctionator desligado")
NS.DB().prices.useAux = false NS.Emit("OPCAO", "prices", "useAux")
eq(get(11083), "530 antigo", "sobrou a propria leitura")
NS.DB().prices.useMercador, NS.DB().prices.useAuctionator, NS.DB().prices.useAux = true, true, true
NS.Emit("OPCAO", "prices")
eq(get(11083), "552 mercador", "religado")

-------------------------------------------------------------------------------
-- Vendedor
-------------------------------------------------------------------------------
aucVendor[11083] = 100
fresh()
text, age = get(11083)
eq(text, "100 vendedor", "vendedor mais barato manda") eq(age, 0, "idade 0")
eq(P.Vendor(11083), 100, "preco do vendedor")
P.SetManual(11083, 600)
eq(get(11083), "600 manual", "manual ganha ate do vendedor")
P.SetManual(11083, nil)
aucVendor[11083] = 900
fresh()
eq(get(11083), "552 mercador", "vendedor mais caro nao conta")
aucVendor[4470] = 38
eq(get(4470), "38 vendedor", "so o vendedor tem")
NS.DB().prices.useVendor = false NS.Emit("OPCAO", "prices")
eq(P.Get(4470), nil, "vendedor desligado")
NS.DB().prices.useVendor = true NS.Emit("OPCAO", "prices")
aucVendor[11083] = nil

merchant = {
    { link = "|Hitem:11291:0|h[Star Wood]|h", price = 4500, stackCount = 1, numAvailable = -1 },
    { link = "|Hitem:10940:0|h[Limitado]|h", price = 100, stackCount = 1, numAvailable = 2 },
    { link = "|Hitem:3371:0|h[Frasco]|h", price = 20, stackCount = 5, numAvailable = -1 },
    { link = "|Hitem:7000:0|h[Fichas]|h", price = 100, stackCount = 1, numAvailable = -1, hasExtendedCost = true },
    { link = T.SECRET, price = 100, stackCount = 1, numAvailable = -1 },
    { link = "|Hitem:7001:0|h[Secreto]|h", price = T.SECRET, stackCount = 1, numAvailable = -1 },
    { link = "|Hitem:7002:0|h[Barato]|h", price = 1, stackCount = 20, numAvailable = -1 },
}
signals = {}
T.fire("MERCHANT_SHOW")
T.advance(1)
eq(P.Vendor(11291), 4500, "preco lido no vendedor") eq(P.Vendor(3371), 4, "por unidade")
eq(P.Vendor(10940), nil, "estoque limitado nao vira preco") eq(P.Vendor(7000), nil, "custo em fichas nao e preco")
eq(P.Vendor(7001), nil, "preco secreto") eq(P.Vendor(7002), 1, "nunca menos de 1 cobre")
eq(NS.Mats.IsVendor(7002), true, "Mats.IsVendor usa o vendedor visto")
eq(#signals, 1, "um sinal por visita")
T.fire("MERCHANT_SHOW") T.advance(1)
eq(#signals, 1, "nada mudou: sem sinal")
-- cliente sem C_MerchantFrame
C_MerchantFrame = nil
GetMerchantItemInfo = function() return "Rod", 1, 77, 1, -1 end
merchant = { { link = "|Hitem:7003:0|h[Rod]|h" } }
T.fire("MERCHANT_SHOW") T.advance(1)
eq(P.Vendor(7003), 77, "API antiga de vendedor")

-------------------------------------------------------------------------------
-- Erro de outro addon: proxima fonte, 60 s de descanso, nada vaza
-------------------------------------------------------------------------------
mercador[777], auc[777] = "erro", 70
eq(get(777), "70 auctionator", "Mercador quebrou: proxima fonte")
T.noErrors("erro do Mercador nao vaza")
eq(P.Status()[1].text, "Mercador: erro ao ler", "status mostra o erro") eq(P.Status()[1].ok, false, "nao ok")
fresh()
eq(get(11083), "500 auctionator", "fonte em descanso")
T.advance(60)
eq(get(11083), "552 mercador", "voltou depois de 60 s")
mercador[777] = nil

-- memoria: nao repete a chamada
local before = calls.mercador
for _ = 1, 500 do P.Get(11083) P.Info(11083) end
ok(calls.mercador - before <= 1, "500 consultas, no maximo 1 chamada")
fresh()
before = calls.mercador
P.Get(11083)
eq(calls.mercador, before + 1, "depois de 5 s pergunta de novo")

-- atualizacao do Auctionator
signals = {}
mercador[11083] = nil
fresh() get(11083)
auc[11083] = 510
eq(get(11083), "500 auctionator", "ainda na memoria")
dbUpdate()
eq(get(11083), "510 auctionator", "banco novo limpa a memoria") eq(signals[1], "varios", "e avisa")

-------------------------------------------------------------------------------
-- Record: recusas, isca, menor em 10 min, sinal, limite
-------------------------------------------------------------------------------
NS.DB().prices.seen = {}
for _, bad in ipairs({ 0, -5, 0.4, "10", T.SECRET, {}, 0 / 0, math.huge }) do eq(P.Record(11137, bad), false, "preco recusado") end
eq(P.Record(11137, nil), false, "nil") eq(P.Record("x", 10), false, "id ruim") eq(P.Record(T.SECRET, 10), false, "id secreto") eq(P.Record(nil, 10), false, "sem id")
mercador[11137] = { reference = 1000, stamp = ago(10) }
fresh()
eq(P.Record(11137, 400), false, "isca de 40% recusada") eq(get(11137), "1000 mercador", "nada gravado")
eq(P.Record(11137, 600), true, "60% aceita") eq(get(11137), "600 scan", "gravou")
mercador[11176] = { reference = 1000, stamp = ago(80) }
eq(P.Record(11176, 400), true, "Mercador de 80 h nao serve de referencia")
mercador[11176], auc[11176] = { reference = 100, stamp = ago(80) }, 1000
NS.DB().prices.seen = {} fresh()
eq(P.Record(11176, 400), false, "referencia do Auctionator")
NS.DB().prices.baitPct = 30 NS.Emit("OPCAO", "prices")
eq(P.Record(11176, 400), true, "trava em 30%")
NS.DB().prices.baitPct = 50

eq(P.Record(11138, 900.9), true, "quebrado") eq((P.Get(11138)), 900, "arredonda pra baixo")
T.advance(60)
eq(P.Record(11138, 950), true, "mais caro em menos de 10 min") eq((P.Get(11138)), 900, "fica o menor")
P.Record(11138, 880) eq((P.Get(11138)), 880, "menor entra")
T.advance(400) P.Record(11138, 990) T.advance(250) P.Record(11138, 990)
eq((P.Get(11138)), 990, "10 min depois da menor, troca")

T.advance(1) signals = {}
P.Record(5001, 10) P.Record(5002, 10) P.Record(5003, 10)
T.advance(1)
eq(#signals, 1, "tres leituras, um sinal") eq(signals[1], "varios", "sem id")
P.Record(5004, 10) T.advance(1)
eq(signals[2], 5004, "um item so: vai o id")
P.Record(5004, 10) T.advance(1)
eq(#signals, 2, "mesmo preco: sem sinal")
seen()[5004][2] = ago(25)
P.Record(5004, 10) T.advance(1)
eq(#signals, 3, "mesmo preco, mas a leitura estava vencida: avisa")

NS.DB().prices.seen[HORDE] = {}
for id = 100001, 101500 do seen()[id] = { 5, ago(5) + id - 100000 } end
P.Record(200001, 5)
local n = 0 for _ in pairs(seen()) do n = n + 1 end
eq(n, 1201, "passou de 1500: saem os 300 mais velhos") eq(seen()[100001], nil, "saiu o velho") ok(seen()[200001], "ficou o novo")

-- outra faccao nao ve
UnitFactionGroup = function() return "Alliance", "Alliance" end
fresh()
eq(P.Get(200001), nil, "leitura e por reino e faccao")
UnitFactionGroup = function() return "Horde", "Horde" end

-------------------------------------------------------------------------------
-- Captura passiva
-------------------------------------------------------------------------------
NS.DB().prices.seen = {} fresh()
local function row(id, price) return { itemKey = { itemID = id }, minPrice = price, totalQuantity = 1 } end
browse = { row(16202, 50), row(16202, 40), row(16202, 45), row(2589, 7), row(16203, 0), row(T.SECRET, 5), row(16203, T.SECRET), T.SECRET, "lixo", { minPrice = 3 } }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(get(16202), "40 scan", "fica o menor da busca") eq(P.Get(2589), nil, "pano nao interessa") eq(P.Get(16203), nil, "sem preco ou secreto")
P.Watch(2589)
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
eq(get(2589), "7 scan", "Watch inclui o item")
NS.Prof = { Reagents = function() return { [4470] = true, lixo = true } end }
browse = { row(4470, 9), row(6000, 9) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(P.Get(4470), 38, "reagente ainda fora do conjunto")
NS.Emit("RECEITAS")
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(get(4470), "9 scan", "reagente de receita entra depois de RECEITAS") eq(P.Get(6000), nil, "outro nao")

-- lista longa em fatias; evento novo recomeca
browse = {}
for i = 1, 1200 do browse[i] = row(6000, 1) end
browse[1] = row(11134, 300) browse[1200] = row(11135, 900)
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq(P.Get(11135), nil, "ainda na primeira fatia")
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
T.flush(0.03)
fresh()
eq(get(11135), "900 scan", "leu ate o fim") eq(get(11134), "300 scan", "e o comeco")
-- outra busca no meio da leitura: o que ja foi visto nao se perde
browse = {}
for i = 1, 600 do browse[i] = row(6000, 1) end
browse[1] = row(11139, 70)
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
browse = { row(6000, 1) }
T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
fresh()
eq(get(11139), "70 scan", "leitura interrompida guarda o que viu")
browse = "erro" T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
browse = nil T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
browse = {} T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")

-- mercadoria: media das 20 primeiras; a isca de 1 cobre nao vira o preco
commodity[11174] = { { unitPrice = 1, quantity = 1 }, { unitPrice = 100, quantity = 9 }, { unitPrice = 200, quantity = 50 } }
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 11174)
eq((P.Get(11174)), 145, "(1 + 9*100 + 10*200) / 20 = 145")
commodity[11175] = { { unitPrice = 300, quantity = 2 }, { unitPrice = 100, quantity = 2 }, { unitPrice = T.SECRET, quantity = 9 }, T.SECRET }
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 11175)
eq((P.Get(11175)), 200, "menos de 20: media de todas")
mercador[14343] = { reference = 1000, stamp = ago(1) }
commodity[14343] = { { unitPrice = 300, quantity = 40 } }
fresh()
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 14343)
eq(get(14343), "300 scan", "media por profundidade dispensa a trava de isca")
commodity[6000] = { { unitPrice = 5, quantity = 5 } }
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 6000)
eq(P.Get(6000), nil, "mercadoria fora do conjunto")
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", nil) T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", T.SECRET) T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 11178)
C_AuctionHouse = nil
T.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 11174) T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
T.noErrors("captura com lixo nao da erro")

-------------------------------------------------------------------------------
-- Convertido, custo, textos, status
-------------------------------------------------------------------------------
P.SetManual(10939, 1000)
local price, source = P.Converted(10938)
eq(price, 333, "menor = maior / 3") eq(source, "convertido", "fonte")
P.SetManual(10998, 50)
eq((P.Converted(11082)), 150, "maior = menor * 3")
eq(P.Converted(16204), nil, "po nao converte") eq(P.Converted(11135) == nil, false, "par com preco") eq(P.Converted(T.SECRET), nil, "secreto")
P.SetManual(11135, 2)
eq(P.Converted(11134), nil, "menos de 1 cobre: nil")
P.SetManual(11135, nil)

P.SetManual(1, 10) P.SetManual(2, 25)
local total, unpriced = P.Cost({ { id = 1, count = 3 }, { 2, 2 }, { id = 3, count = 1 }, { id = 3, count = 9 } })
eq(total, 80, "custo do que tem preco") eq(unpriced, 1, "um item diferente sem preco")
total, unpriced = P.Cost({ { id = 3, count = 1 } })
eq(total, nil, "nada tem preco: nil") eq(unpriced, 1, "um sem preco")
eq(P.CostText({ { id = 1, count = 3 }, { id = 3, count = 1 } }), "30c +?", "texto parcial")
eq(P.CostText({ { id = 1, count = 3 } }), "30c", "texto") eq(P.CostText({ { id = 3, count = 1 } }), "sem preço", "sem preco")
eq(P.CostText({}), "0c", "lista vazia nao custa nada") eq(P.Cost(nil), nil, "nil") eq(select(2, P.Cost({ "x", T.SECRET, { id = T.SECRET, count = 2 }, { id = 1, count = T.SECRET } })), 0, "linhas ruins")
eq(P.SetManual(1, "abc"), false, "manual ruim") eq(P.SetManual(1, T.SECRET), false, "manual secreto") eq(P.Manual(1), 10, "e nao mexe no que havia") eq(P.SetManual(T.SECRET, 5), false, "id secreto")

eq(P.SourceText("mercador", 6), "Mercador, há 6 h", "horas") eq(P.SourceText("scan", 0.2), "sua leitura, há 12 min", "minutos")
eq(P.SourceText("auctionator", 48), "Auctionator, há 2 d", "dias") eq(P.SourceText("auctionator", 0), "Auctionator, hoje", "so sabe o dia")
eq(P.SourceText("auctionator", nil), "Auctionator, idade desconhecida", "sem idade")
eq(P.SourceText("vendedor", 0), "vendedor", "vendedor") eq(P.SourceText("manual", 0), "manual", "manual") eq(P.SourceText("antigo", 72), "leitura antiga, há 3 d", "antiga")
eq(P.SourceText("mercador (aprox.)", 6), "Mercador (aprox.), há 6 h", "fonte aproximada do veredito")
eq(P.SourceText(nil), "?", "nil") eq(P.SourceText(T.SECRET, T.SECRET), "?", "secreto")
NS.DB().ui.lang = "en"
eq(P.SourceText("scan", 6), "your reading, 6 h ago", "ingles") eq(P.CostText({ { id = 3, count = 1 } }), "no price", "ingles sem preco")
NS.DB().ui.lang = "pt"

local function line(source)
    for _, l in ipairs(P.Status()) do
        eq(type(l.text), "string", "texto") eq(type(l.ok), "boolean", "ok")
        if l.source == source then return l end
    end
end
eq(line("mercador").text, "Mercador: dado de 6 h", "status do Mercador") eq(line("mercador").ok, true, "ok")
market.AgeHours = function() return 50 end
eq(line("mercador").ok, false, "50 h: velho")
market.AgeHours = nil mercador = {} fresh()
eq(line("mercador").text, "Mercador: sem dado carregado", "sem dado")
MercadorNS = nil
eq(line("mercador").text, "Mercador: não instalado", "nao instalado")
eq(line("auctionator").text, "Auctionator: pronto", "Auctionator pronto")
auc = {} fresh()
eq(line("auctionator").text, "Auctionator: sem leitura da AH", "sem leitura")
Auctionator = nil
eq(line("auctionator").text, "Auctionator: não instalado", "sem Auctionator")
ok(line("aux").ok, "aux pronto") AuxForeverAPI = nil eq(line("aux"), nil, "sem aux: sem linha")
ok(line("scan").text:find("Suas leituras: ", 1, true), "leituras proprias") eq(line("manual").text, "Preços manuais: 4", "manuais")

-- addons com formato estranho
MercadorNS, Auctionator, AuxForeverAPI = "x", { API = 3 }, 7
fresh()
eq(P.Get(16204), nil, "globais estranhas nao quebram") ok(#P.Status() == 4, "status")
MercadorNS = { Market = { Info = function() return T.SECRET end } }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return T.SECRET end } } }
fresh()
eq(P.Get(16204), nil, "resposta secreta e ignorada")
MercadorNS = { Market = { Info = function() return { reference = T.SECRET, stamp = T.SECRET, quantity = T.SECRET, median = 40 } end } }
fresh()
eq((P.Get(16204)), 40, "campo secreto e pulado") eq(P.Info(16204).quantity, nil, "estoque secreto")

T.done("prices")
