-- DE/Learn.lua: gravar, misturar com a tabela, historico, importar, limites.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near

-- Banco salvo torto ------------------------------------------------------------
EncantadorDB = { learn = { on = "x", weight = "y", since = {}, imported = 5,
    rows = { ["2:a:26"] = "lixo", ["2:w:26"] = { n = "3", mats = 7 }, ["3:x:26"] = { n = 4, mats = { [11084] = { times = "a", qty = {}, dist = "z" }, abc = 1, [11178] = false } },
        ["2:a:31"] = { n = 2, mats = { [11083] = { times = 5, qty = 1, dist = { x = 1, [2] = "b", [3] = 1 } } } }, [7] = true, ["9:z:1"] = { n = 50 } },
    items = { [1] = "lixo", x = {}, [2] = { n = 1 }, [3] = { n = 2, name = {}, link = 4, mats = { [11083] = { times = 2 } } } } } }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "DE/Learn.lua" })
local L = NS.Learn
local function db() return NS.DB().learn end
local signals = 0
NS.Listen("APRENDIZADO", function() signals = signals + 1 end)
local function find(list, id) for _, y in ipairs(list) do if y.id == id then return y end end end
local function size(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function sum(list) local s = 0 for _, y in ipairs(list) do s = s + y.chance end return s end

eq(db().on, true, "on volta ao padrao") eq(db().weight, 30, "peso volta a 30")
for _, q in ipairs({ 2, 3, 4 }) do for _, c in ipairs({ 2, 4 }) do for ilvl = 1, 70 do
    local ys = L.Yields(q, c, ilvl)
    ok(#ys >= 1, "Yields com banco torto")
    for _, y in ipairs(ys) do ok(y.min >= 1 and y.max >= y.min and y.avg >= y.min - 1e-9 and y.avg <= y.max + 1e-9, "numeros coerentes") end
end end end
eq(L.Item(1), nil, "item torto") eq(#L.Item(2).mats, 0, "item sem materiais") eq(L.Item(3).mats[1].qty, 2, "quantidade nunca menor que as vezes")
eq(L.Sources(11083)[1].name, "item 3", "nome torto vira reserva") eq(L.Sources(11083)[1].link, nil, "link torto")
eq(type(L.Stats().disenchants), "number", "Stats") eq(type(L.Compare()), "table", "Compare")
eq(L.Record({ id = 1, quality = 2, classID = 4, ilvl = 27 }, { [11083] = 1 }), true, "grava por cima do lixo")
eq(L.Samples(2, 4, 27), 1, "linha refeita") eq(L.Item(1).n, 1, "item refeito")
L.Purge()
T.noErrors("banco torto")

-------------------------------------------------------------------------------
-- Sem amostras: e a tabela
-------------------------------------------------------------------------------
local ys = L.Yields(2, 4, 58)
eq(#ys, 3, "3 materiais") eq(ys[1].id, 16204, "po primeiro") eq(ys[1].chance, 0.75, "75%") eq(ys[1].avg, 1.5, "media 1,5") eq(ys[1].seen, 0, "nada visto")
eq(ys[1].min, 1, "min") eq(ys[1].max, 2, "max") near(ys[1].dist[1], 0.5, 1e-9, "metade 1") near(ys[1].dist[2], 0.5, 1e-9, "metade 2")
eq(L.Samples(2, 4, 58), 0, "zero amostras") eq(L.Item(9), nil, "item nunca visto")
eq(L.Yields(1, 4, 58), nil, "branco") eq(L.Yields(2, 4, nil), nil, "sem nivel") eq(L.Yields(T.SECRET, 4, 58), nil, "secreto") eq(L.Samples(2, 4, T.SECRET), 0, "secreto")

-------------------------------------------------------------------------------
-- Gravar e misturar
-------------------------------------------------------------------------------
local robe = { id = 100, name = "Robe", link = "|Hitem:100|h[Robe]|h", quality = 2, classID = 4, ilvl = 58 }
signals = 0
for _ = 1, 30 do eq(L.Record(robe, { [16204] = 2 }), true, "grava") end
eq(signals, 30, "sinal por desencante") eq(L.Samples(2, 4, 58), 30, "30 amostras")
ys = L.Yields(2, 4, 58)
near(ys[1].chance, 0.875, 1e-9, "(30*0,75+30)/60") near(sum(ys), 1, 1e-9, "soma 1") eq(ys[1].seen, 30, "visto 30 vezes")
near(ys[1].avg, (30 * 0.75 * 1.5 + 60) / (30 * 0.75 + 30), 1e-9, "media quando sai")
near(ys[1].dist[2], (30 * 0.75 / 2 + 30) / 52.5, 1e-9, "distribuicao puxada")
near(ys[1].dist[1] + ys[1].dist[2], 1, 1e-9, "distribuicao soma 1")
near(ys[2].chance, 0.1, 1e-9, "essencia caiu pela metade")
eq(L.Samples(2, 2, 58), 0, "arma e outra faixa") eq(L.Samples(2, 4, 61), 0, "61 e outra faixa")

-- quantidade e material fora da tabela
L.Record(robe, { [16204] = 5 })
ys = L.Yields(2, 4, 58)
eq(ys[1].max, 5, "max vira o maior visto") eq(ys[1].min, 1, "min da tabela")
L.Record(robe, { [10940] = 4 })
ys = L.Yields(2, 4, 58)
eq(ys[1].id, 10940, "material que a tabela nao previa entra, em ordem") near(ys[1].chance, 1 / 62, 1e-9, "chance dele") eq(ys[1].avg, 4, "media dele") eq(ys[1].min, 4, "min dele")
-- dois materiais no mesmo desencante: contam no mesmo evento
local n = L.Samples(2, 4, 58)
L.Record(robe, { [16204] = 1, [14344] = 1 })
eq(L.Samples(2, 4, 58), n + 1, "um evento so") eq(db().rows["2:a:56"].mats[14344].times, 1, "fragmento visto")

-- formato salvo
local row = db().rows["2:a:56"]
eq(row.n, 33, "n") eq(row.mats[16204].times, 32, "times") eq(row.mats[16204].qty, 66, "qty") eq(row.mats[16204].dist[2], 30, "dist")
local it = db().items[100]
eq(it.name, "Robe", "nome") eq(it.quality, 2, "qualidade") eq(it.ilvl, 58, "nivel") eq(it.classID, 4, "classe") eq(it.n, 33, "n do item") eq(it.last, NS.Now(), "ultima vez") ok(db().since > 0, "desde")

-- material raro some
NS.DB().learn.rows["3:x:56"] = { n = 5000, mats = { [14344] = { times = 5000, qty = 5000, dist = { [1] = 5000 } } } }
eq(#L.Yields(3, 4, 58), 1, "Nexus abaixo de 0,1% sai")
NS.DB().learn.rows["3:x:56"] = nil

-- acima de 65: faixa propria
local high = { id = 200, name = "Alto", quality = 2, classID = 4, ilvl = 72 }
L.Record(high, { [16204] = 6 })
eq(db().rows["2:a:66"].n, 1, "chave 66") eq(L.Samples(2, 4, 63), 0, "nao mistura com 61-65") eq(L.Samples(2, 4, 66), 1, "66") eq(L.Samples(2, 4, 90), 1, "90 na mesma")
eq(L.Yields(2, 4, 70)[1].max, 6, "usa a faixa 66")

-- recusas: nada gravado
local before = L.Stats().disenchants
signals = 0
for _, bad in ipairs({ { [2589] = 3 }, { [16204] = 1, [2589] = 1 }, {}, { [16204] = 0 }, { [16204] = T.SECRET }, { [16204] = "x" }, "x", T.SECRET, 5 }) do
    eq(L.Record(robe, bad), false, "loot recusado")
end
eq(L.Record(robe, nil), false, "sem loot") eq(L.Record(nil, { [16204] = 1 }), false, "sem info") eq(L.Record(T.SECRET, { [16204] = 1 }), false, "info secreta")
eq(L.Record({ id = 5, quality = 1, classID = 4, ilvl = 58 }, { [16204] = 1 }), false, "branco")
eq(L.Record({ id = 5, quality = T.SECRET, classID = 4, ilvl = 58 }, { [16204] = 1 }), false, "qualidade secreta")
eq(db().items[5], nil, "nada guardado") eq(L.Stats().disenchants, before, "nada contado") eq(signals, 0, "sem sinal")
eq(L.Record({ quality = 2, classID = 4, ilvl = 58, name = T.SECRET }, { [16204] = 1 }), true, "sem id: so a faixa")

-- desligado
db().on = false
eq(L.Record(robe, { [16204] = 1 }), false, "desligado nao grava") eq(L.Yields(2, 4, 58)[1].chance, 0.75, "desligado: tabela pura") eq(L.Samples(2, 4, 58), 0, "desligado: nenhuma amostra na conta")
db().on = true
-- peso: limites
db().weight = 1
near(find(L.Yields(2, 4, 72), 16204).chance, (5 * 0.75 + 1) / 6, 1e-9, "peso minimo 5")
db().weight = 9999
near(find(L.Yields(2, 4, 72), 16204).chance, (200 * 0.75 + 1) / 201, 1e-9, "peso maximo 200")
db().weight = 30

-------------------------------------------------------------------------------
-- Historico e fontes
-------------------------------------------------------------------------------
L.Purge()
local function rec(id, times, mat, qty)
    for _ = 1, times do L.Record({ id = id, name = "Item " .. id, link = "link" .. id, quality = 2, classID = 4, ilvl = 10 }, { [mat or 10940] = qty or 1 }) end
end
rec(1, 5) rec(2, 1) rec(3, 9) rec(4, 1) rec(1, 7, 10938, 2)
local h = L.Item(1)
eq(h.n, 12, "12 desencantes") eq(h.mats[1].id, 10938, "o mais frequente primeiro") eq(h.mats[1].qty, 14, "quantidade") eq(h.mats[1].dist[2], 7, "distribuicao") eq(h.mats[2].times, 5, "5 vezes po")
h.mats[1].dist[2] = 99
eq(L.Item(1).mats[1].dist[2], 7, "Item devolve copia")
local src, hidden, share = L.Sources(10940, 2)
eq(#src, 2, "limite 2") eq(src[1].id, 3, "mais frequente") eq(src[2].id, 1, "segundo") near(src[1].share, 9 / 16, 1e-9, "parte") eq(src[1].link, "link3", "link")
eq(hidden, 2, "2 escondidos") near(share, 2 / 16, 1e-9, "parte escondida")
src, hidden, share = L.Sources(10940)
eq(#src, 4, "sem limite") eq(src[3].id, 2, "empate pelo id") eq(hidden, 0, "nada escondido") eq(share, 0, "0")
eq(#L.Sources(16204), 0, "material nunca visto") eq(#L.Sources(T.SECRET), 0, "secreto") eq(#L.Sources(nil), 0, "nil")

local s = L.Stats()
eq(s.disenchants, 23, "total") eq(s.items, 4, "itens") eq(s.rows, 1, "faixas") eq(s.mats[10940], 16, "po") eq(s.mats[10938], 14, "essencia") ok(s.since > 0, "desde")

local cmp = L.Compare()
eq(#cmp, 2, "uma linha por material") eq(cmp[1].matID, 10940, "po") eq(cmp[1].n, 23, "n") near(cmp[1].table, 0.80, 1e-9, "tabela") near(cmp[1].real, 16 / 23, 1e-9, "medido")
eq(cmp[1].key, "2:a:5", "chave") eq(cmp[1].label, "Incomum, armadura, nível 5 a 15", "rotulo") eq(cmp[1].order, nil, "sem campo interno")
NS.DB().ui.lang = "en" eq(L.Compare()[1].label, "Uncommon, armor, level 5 to 15", "rotulo em ingles") NS.DB().ui.lang = "pt"
for _ = 1, 9 do L.Record({ quality = 3, classID = 2, ilvl = 58 }, { [14344] = 1 }) end
eq(#L.Compare(), 2, "9 desencantes: ainda nao entra")
L.Record({ quality = 3, classID = 2, ilvl = 58 }, { [16204] = 1 })
cmp = L.Compare()
eq(#cmp, 5, "10: entra, com o Nexus nunca visto e o po inesperado") eq(cmp[3].matID, 16204, "po fora da tabela") eq(cmp[3].table, 0, "tabela 0") eq(cmp[5].real, 0, "Nexus nunca visto") eq(cmp[4].label, "Raro, nível 56 a 65", "azul sem grupo")
for _ = 1, 10 do L.Record({ quality = 2, classID = 2, ilvl = 80 }, { [16203] = 2 }) end
eq(L.Compare()[3].label, "Incomum, arma, nível 66+", "acima da tabela")

-------------------------------------------------------------------------------
-- Importar
-------------------------------------------------------------------------------
L.Purge()
eq(size(db().rows) + size(db().items) + size(db().imported) + db().since, 0, "Purge esvazia tudo") eq(L.Stats().disenchants, 0, "zerado") eq(L.Samples(2, 4, 10), 0, "sem amostras")
T.item(300, { name = "Espada", quality = 2, ilvl = 12, classID = 2 })
local list = {
    { id = 300, name = "Espada velha", quality = 2, ilvl = 12, n = 1, mats = { [10940] = { times = 1, qty = 2, dist = { [2] = 1 } } } },
    { id = 301, name = "Peito", quality = 2, classID = 4, ilvl = 58, n = 4, mats = { [16204] = { times = 3, qty = 5 }, [16203] = { 1, 1, { 1 } }, [22445] = { times = 9, qty = 9 } } },
    { id = 302, quality = 2, ilvl = 12, mats = { [10940] = { times = 1, qty = 1 } } },           -- classe desconhecida
    { id = 303, quality = 2, classID = 4, ilvl = 12, mats = { [2589] = { times = 1, qty = 1 } } },  -- nada aproveitavel
    { id = 304, quality = 2, classID = 4, ilvl = 12, mats = { [10940] = { times = "x" }, [10938] = 3, x = {} } },
    "lixo", T.SECRET, {}, { id = T.SECRET },
}
signals = 0
local items, count = L.Import(list)
eq(items, 2, "2 itens") eq(count, 5, "5 desencantes") eq(signals, 1, "um sinal")
eq(L.Item(300).mats[1].qty, 2, "1 Strange Dust x2") eq(L.Samples(2, 2, 12), 1, "classe veio do cliente") eq(L.Samples(2, 4, 58), 4, "faixa somada")
eq(L.Item(301).mats[1].times, 3, "vezes") eq(L.Item(302), nil, "sem classe: pulado")
eq(db().rows["2:a:56"].mats[22445], nil, "material de TBC fora")
near(find(L.Yields(2, 4, 58), 16204).avg, (22.5 * 1.5 + 5) / 25.5, 1e-9, "media importada")
near(find(L.Yields(2, 4, 58), 16204).dist[1] * 25.5, 11.25 + 1, 1e-9, "sem distribuicao: 3 vezes, 5 unidades = 1 de 1 e 2 de 2")
items, count = L.Import(list)
eq(items, 0, "importar de novo nao dobra") eq(count, 0, "nada") eq(L.Stats().disenchants, 5, "mesmo total") eq(signals, 1, "sem sinal")
for _, bad in ipairs({ "x", 3, T.SECRET, {} }) do eq((L.Import(bad)), 0, "lista ruim") end
eq((L.Import(nil)), 0, "nil")
L.Purge()
eq((L.Import(list)), 2, "depois de apagar, importa outra vez")

-------------------------------------------------------------------------------
-- Limite de itens
-------------------------------------------------------------------------------
L.Purge()
for id = 1, 3000 do db().items[id] = { n = 1, last = id, mats = {} } end
db().rows["2:a:5"] = { n = 3000, mats = {} }
rec(5000, 1)
eq(size(db().items), 2701, "3001 itens: saem 300") eq(db().items[300], nil, "saiu o mais velho") ok(db().items[301] and db().items[5000], "ficaram os novos")
eq(L.Samples(2, 4, 10), 3001, "a faixa guarda o total")
rec(5000, 1)
eq(size(db().items), 2701, "item repetido nao corta")

T.done("learn")
