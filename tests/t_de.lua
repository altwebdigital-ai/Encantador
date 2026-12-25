-- Materiais, tabela de desencantar, precos, aprendizado e veredito.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Prices.lua", "DE/Learn.lua", "DE/Value.lua" })
local Mats, DET, P, L, DE = NS.Mats, NS.DETable, NS.Prices, NS.Learn, NS.DE
local G = 10000

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
eq(#Mats.list, 24, "24 materiais")
eq(Mats.Is(10940), true, "Strange Dust e material")
eq(Mats.Is(2589), false, "pano nao e")
local other, from, to = Mats.Convert(10938)
eq(other, 10939, "menor -> maior") eq(from, 3, "3 menores") eq(to, 1, "1 maior")
other, from, to = Mats.Convert(11175)
eq(other, 11174, "maior -> menor") eq(from, 1, "1 maior") eq(to, 3, "3 menores")
eq(Mats.Convert(10940), nil, "po nao converte")
eq(Mats.Name(11083), "Soul Dust", "nome de reserva")
ok(Mats.Order(10940) < Mats.Order(10938) and Mats.Order(10938) < Mats.Order(10978) and Mats.Order(14344) < Mats.Order(20725), "ordem po, essencia, fragmento, cristal")

-------------------------------------------------------------------------------
-- Tabela: toda faixa soma no maximo 100% e so usa material conhecido
-------------------------------------------------------------------------------
for _, q in ipairs({ 2, 3, 4 }) do
    for _, c in ipairs({ 2, 4 }) do
        for ilvl = 1, 90 do
            local y, meta = DET.Lookup(q, c, ilvl)
            if y then
                local sum = 0
                for _, e in ipairs(y) do
                    ok(Mats.Is(e.id), "material conhecido")
                    ok(e.min >= 1 and e.max >= e.min, "min/max coerentes")
                    sum = sum + e.chance
                end
                ok(sum > 0.94 and sum <= 1.0001, "chances somam ate 100% (q" .. q .. " c" .. c .. " ilvl" .. ilvl .. ")")
                ok(ilvl >= meta.from and ilvl <= meta.to, "faixa contem o nivel")
            end
        end
    end
end
local y, meta = DET.Lookup(2, 4, 27)
eq(y[1].id, 11083, "verde armadura 27: Soul Dust") near(y[1].chance, 0.75, 0.001, "75%")
eq(y[2].id, 11082, "Greater Astral") eq(y[3].id, 11084, "Large Glimmering")
eq(meta.group, "2a26", "chave da faixa")
y = DET.Lookup(2, 2, 27)
near(y[2].chance, 0.75, 0.001, "arma: essencia 75%")
eq(DET.Lookup(2, 4, 4), nil, "nivel 4 nao desencanta")
eq(DET.Lookup(1, 4, 30), nil, "branco nao")
eq(DET.Lookup(2, 7, 30), nil, "so arma e armadura")
eq(DET.Lookup(2, 4, nil), nil, "sem nivel")
y, meta = DET.Lookup(3, 4, 58)
eq(y[1].id, 14344, "azul 58: Large Brilliant")
y, meta = DET.Lookup(4, 2, 35)
eq(y[1].id, 11138, "epico 35 usa a tabela do azul") eq(meta.group, "4x31", "mas aprende separado")
y, meta = DET.Lookup(4, 4, 60)
eq(y[1].id, 20725, "epico 60: Nexus")
y, meta = DET.Lookup(2, 4, 72)
eq(meta.outside, true, "acima de 65: fora da tabela") eq(meta.group, "2a71", "faixa propria de 5 niveis") eq(meta.from, 71, "de 71")
y, meta = DET.Lookup(2, 4, 65)
eq(meta.outside, false, "65 ainda e tabela")

-------------------------------------------------------------------------------
-- Precos
-------------------------------------------------------------------------------
eq(P.Get(11083), nil, "sem fonte: nil")
eq(P.Net(10000), 9500, "5% da AH")

-- Auctionator
Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(caller, id) if id == 11083 then return 500 end end,
    GetAuctionAgeByItemID = function() return 2 end,
} } }
local price, source, age = P.Get(11083)
eq(price, 500, "Auctionator") eq(source, "auctionator", "fonte") eq(age, 48, "2 dias = 48 h")

-- Mercador ganha do Auctionator
local now = NS.Now()
MercadorNS = { Market = {
    Info = function(id)
        if id == 11083 then return { reference = 552, minBuyout = 543, median = 560, stamp = now - 6 * 3600, salesPerDay = 5659.5, quantity = 9014, stockDays = 1.6 } end
        if id == 11082 then return { reference = 4498, minBuyout = 4497, stamp = now - 6 * 3600 } end
        if id == 11084 then return { reference = 7980, minBuyout = 7980, stamp = now - 6 * 3600 } end
        if id == 777 then error("Mercador quebrou") end
    end,
    AgeHours = function() return 6 end,
} }
price, source, age = P.Get(11083)
eq(price, 552, "Mercador: referencia de venda") eq(source, "mercador", "fonte") near(age, 6, 0.01, "6 h")
eq((P.Buy(11083)), 543, "comprar: menor preco listado")
eq(P.Get(777), nil, "erro no Mercador nao vaza")
local info = P.Info(11083)
eq(info.quantity, 9014, "estoque") near(info.stockDays, 1.6, 0.001, "dias de estoque")

-- leitura propria fresca ganha
eq(P.Record(11083, 530), true, "grava leitura")
price, source = P.Get(11083)
eq(price, 530, "leitura propria") eq(source, "scan", "fonte scan")
eq(P.Record(11083, 0), false, "preco zero nao grava")
eq(P.Record(11083, T.SECRET), false, "valor secreto nao grava")
-- leitura velha: volta o Mercador
NS.DB().prices.own[11083].t = now - 30 * 3600
price, source = P.Get(11083)
eq(source, "mercador", "leitura com 30 h perde pro Mercador")
-- sem Mercador e sem Auctionator: a leitura velha serve
NS.DB().prices.useMercador = false
NS.DB().prices.useAuctionator = false
price, source = P.Get(11083)
eq(source, "antigo", "leitura velha como ultimo recurso") eq(price, 530, "preco velho")
NS.DB().prices.useMercador = true
NS.DB().prices.useAuctionator = true
NS.DB().prices.own[11083] = nil

-- manual ganha de tudo
P.SetManual(11083, 600)
eq((P.Get(11083)), 600, "manual") eq(select(2, P.Get(11083)), "manual", "fonte manual")
P.SetManual(11083, nil)
eq((P.Get(11083)), 552, "tirou o manual")

-- vendedor: teto
P.SetVendor(4470, 38)
eq((P.Get(4470)), 38, "so vendedor") eq(select(2, P.Get(4470)), "vendedor", "fonte vendedor")
P.SetVendor(11083, 100)
eq((P.Get(11083)), 100, "vendedor mais barato que a AH manda")
NS.DB().prices.vendor[11083] = nil

-- sinal PRECOS junta rajada
local sig = 0
NS.Listen("PRECOS", function() sig = sig + 1 end)
P.Record(1, 10) P.Record(2, 10) P.Record(3, 10)
T.advance(1)
eq(sig, 1, "tres leituras, um sinal")
ok(P.Describe("mercador", 6):find("6 h", 1, true) ~= nil, "descricao com idade")
ok(#P.Status() >= 2, "linhas de status")

-- vendedor NPC
GetMerchantNumItems = function() return 2 end
GetMerchantItemLink = function(i) return i == 1 and "|Hitem:11291:0|h[Star Wood]|h" or "|Hitem:9999:0|h[Limitado]|h" end
GetMerchantItemInfo = function(i) if i == 1 then return "Star Wood", 1, 4500, 1, -1 end return "Limitado", 1, 100, 1, 2 end
T.fire("MERCHANT_SHOW")
T.advance(0.5)
eq(P.Vendor(11291), 4500, "preco do vendedor lido")
eq(P.Vendor(9999), nil, "estoque limitado nao vira preco")

-------------------------------------------------------------------------------
-- Valor esperado
-------------------------------------------------------------------------------
local bow = { id = 8183, quality = 2, classID = 2, ilvl = 27, equipLoc = "INVTYPE_RANGED", vendor = 2800,
    link = "|Hitem:8183:0:0:0:0:0:0:0|h[Precision Bow]|h" }
eq(DE.CanDisenchant(bow), true, "arco verde desencanta")
local e = DE.Expected(bow)
-- arma 26-30: Soul 20% (1-2), G.Astral 75% (1-2), L.Glimmering 5% (1)
-- 552*0.2*1.5 + 4498*0.75*1.5 + 7980*0.05 = 165.6 + 5060.25 + 399 = 5624.85
eq(e.value, 5625, "valor esperado bate com a conta")
eq(e.net, 5343, "menos 5%")
eq(e.priced, 3, "3 materiais com preco") eq(e.partial, false, "nada faltando") eq(e.samples, 0, "sem amostras")
eq(#e.yields, 3, "3 linhas")

local ok1, why = DE.CanDisenchant({ quality = 2, classID = 4, ilvl = 30, equipLoc = "INVTYPE_BODY" })
eq(ok1, false, "camisa nao") eq(why, "slot", "motivo slot")
ok1, why = DE.CanDisenchant({ quality = 1, classID = 4, ilvl = 30, equipLoc = "INVTYPE_CHEST" })
eq(why, "qualidade", "branco: qualidade")
ok1, why = DE.CanDisenchant({ quality = 2, classID = 7, ilvl = 30, equipLoc = "" })
eq(why, "tipo", "material: tipo")
ok1, why = DE.CanDisenchant(nil)
eq(why, "dados", "sem dados")
ok1, why = DE.CanDisenchant({ quality = 5, classID = 2, ilvl = 60, equipLoc = "INVTYPE_WEAPON" })
eq(why, "qualidade", "lendario nao")
eq(DE.Expected({ quality = 2, classID = 4, ilvl = 2 }), nil, "nivel baixo: nil")

-- material sem preco: parcial
local chest = { id = 1, quality = 2, classID = 4, ilvl = 44, equipLoc = "INVTYPE_CHEST", vendor = 100 }
e = DE.Expected(chest)
eq(e.priced, 0, "nenhum preco") eq(e.partial, true, "parcial") eq(e.value, 0, "valor 0")

eq(DE.SuffixOf("|Hitem:8183:0:0:0:0:0:1234:0|h[x]|h"), 1234, "sufixo")
eq(DE.SuffixOf("|Hitem:8183:0:0:0:0:0:-12:0|h[x]|h"), -12, "sufixo negativo")
eq(DE.SuffixOf("|Hitem:8183:::::::|h[x]|h"), 0, "sem sufixo")
eq(DE.SuffixOf(nil), 0, "nil")

-------------------------------------------------------------------------------
-- Veredito
-------------------------------------------------------------------------------
local v = DE.Verdict(bow, { cost = 3021 })
eq(v.best, "de", "desencantar rende mais") eq(v.de, 5343, "valor de") eq(v.profit, 5343 - 3021, "lucro")
eq(v.vendor, 2800, "vendedor")
-- AH paga bem mais: vender
P.SetManual(8183, 20000)
v = DE.Verdict(bow)
eq(v.best, "ah", "AH rende mais") eq(v.ah, 19000, "AH liquido")
-- preso a alma: AH fora
v = DE.Verdict(bow, { bound = true })
eq(v.best, "de", "preso: nao vai pra AH") eq(v.ah, nil, "sem valor de AH")
-- AH so um pouco acima: nao compensa (margem 20%)
P.SetManual(8183, 6000)     -- liquido 5700, menos de 5343 * 1.2
v = DE.Verdict(bow)
eq(v.best, "de", "AH dentro da margem: desencanta")
P.SetManual(8183, nil)
-- vendedor paga mais
local junk = { id = 2, quality = 2, classID = 4, ilvl = 27, equipLoc = "INVTYPE_CHEST", vendor = 9000 }
v = DE.Verdict(junk)
eq(v.best, "vendor", "vendedor paga mais")
eq(DE.Verdict({ quality = 1, classID = 4, ilvl = 30, equipLoc = "INVTYPE_CHEST" }), nil, "nao desencanta: nil")
v = DE.Verdict({ id = 3, quality = 2, classID = 2, ilvl = 27, equipLoc = "INVTYPE_WEAPON", vendor = 0,
    link = "|Hitem:3:0:0:0:0:0:55:0|h[x]|h" })
eq(v.vendor, nil, "sem preco de vendedor")

-------------------------------------------------------------------------------
-- Aprendizado
-------------------------------------------------------------------------------
eq(L.Samples(2, 2, 27), 0, "sem amostras")
eq(L.Record(bow, { [2589] = 3 }), false, "loot sem material nao grava")
eq(L.Record({ quality = 1, classID = 2, ilvl = 27 }, { [11083] = 1 }), false, "item que nao desencanta nao grava")
-- 75 desencantes que so deram Soul Dust x2 (bem diferente da tabela)
for _ = 1, 75 do L.Record(bow, { [11083] = 2 }) end
eq(L.Samples(2, 2, 27), 75, "75 amostras")
eq(L.Total(), 75, "total")
local ys, m2, n = L.Yields(2, 2, 27)
eq(n, 75, "amostras no retorno")
local soul
for _, yy in ipairs(ys) do if yy.id == 11083 then soul = yy end end
-- (0.2*1.5*25 + 150) / 100 = 1.575
near(soul.avg, 1.575, 0.0001, "media puxada pro que foi visto")
near(soul.chance, (0.2 * 25 + 75) / 100, 0.0001, "chance puxada")
e = DE.Expected(bow)
ok(e.value < 5625, "valor caiu: o jogador nunca viu essencia")
eq(e.samples, 75, "amostras no esperado")
-- material fora da tabela aparece
L.Record(bow, { [10940] = 4 })
ys = L.Yields(2, 2, 27)
local strange
for _, yy in ipairs(ys) do if yy.id == 10940 then strange = yy end end
ok(strange ~= nil and strange.avg > 0, "material que a tabela nao previa entra")
eq(ys[1].id, 10940, "ordenado: po mais baixo primeiro")
-- desligado: volta a tabela pura
NS.DB().learn.on = false
e = DE.Expected(bow)
eq(e.value, 5625, "aprendizado desligado: tabela pura")
NS.DB().learn.on = true
-- historico do item
local it = L.Item(8183)
eq(it.n, 76, "item visto 76 vezes") eq(it.mats[11083], 150, "150 Soul Dust")
eq(L.Item(42), nil, "item nunca visto")
-- fora da tabela: peso menor
local hi = { id = 9, quality = 2, classID = 4, ilvl = 72, equipLoc = "INVTYPE_CHEST" }
for _ = 1, 5 do L.Record(hi, { [16204] = 6 }) end
ys = L.Yields(2, 4, 72)
local ill
for _, yy in ipairs(ys) do if yy.id == 16204 then ill = yy end end
-- (0.75*3.5*5 + 30) / 10 = 4.3125
near(ill.avg, 4.3125, 0.0001, "fora da tabela: 5 amostras ja pesam metade")
-- banco torto nao quebra
NS.DB().learn.groups["2w26"] = "lixo"
ok(L.Yields(2, 2, 27) ~= nil, "grupo torto e ignorado")
eq(L.Record(bow, { [11083] = 1 }), true, "e regravado limpo")
L.Reset()
eq(L.Total(), 0, "zerado")

eq(DE.YieldText({ id = 11083, chance = 0.75, min = 1, max = 2 }), "Soul Dust 75% (1-2)", "texto do material")
eq(DE.YieldText({ id = 20725, chance = 0.005, min = 1, max = 1 }), "Nexus Crystal 0.5% (1)", "meio por cento")

T.done("de")
