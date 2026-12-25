-- Import: copiar os dados do jogador dos tres addons antigos, sem duplicar.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

function IsInInstance() return false, "none" end
function IsInGroup() return false end
function IsInRaid() return false end
function IsInGuild() return false end

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua",
    "Prices.lua", "Bags.lua", "Prof.lua", "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "Svc/People.lua",
    "Svc/Ledger.lua", "Svc/Answers.lua", "Svc/Chat.lua", "Import.lua" })
local I = NS.Import
T.flush(2)

local function find(key) for _, row in ipairs(I.Available()) do if row.key == key then return row end end end
local function has(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end
local function size(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function dump(v, seen)
    if type(v) ~= "table" then return tostring(v) end
    seen = seen or {}
    if seen[v] then return "ciclo" end
    seen[v] = true
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k], seen) end
    seen[v] = nil
    return "{" .. table.concat(out, ",") .. "}"
end

-- Nada ligado ------------------------------------------------------------------
eq(#I.Available(), 0, "nada pra importar")
ok(I.Run("e4e")[1], "Run sem addon") ok(I.Run("zzz")[1], "chave desconhecida") ok(I.Run(nil)[1], "sem chave")
eq(size(NS.DB().import.done), 0, "nada marcado")

-- Lixo de todo tipo ------------------------------------------------------------
local junk = { "lixo", 5, true, false, T.SECRET, {}, { 1, "a", {} }, { x = { x = { x = 1 } } }, { [{}] = 1, [1.5] = "x" } }
local function Bad(v)
    return {
        e4e = { chars = { ["Azr Teste-Forever"] = { recipes = v, skill = v, favorites = v, limits = v, gold = v },
            ["x"] = v }, ignoredPlayers = v, ignoreWords = v, triggerWords = v, prices = v },
        pe = { ignoredplayers = v, triggerwords = v, invwords = v, filteredwords = v, whispertriggers = v,
            QuestionTriggers = { Costs = v }, favorites = v, HighValueEnchants = v },
        dp = { global = { data = { items = v } }, char = { ["Azr Teste - Forever"] = { general = { permanentIgnoredItems = v } } } },
    }
end
local before = dump(NS.DB())
for _, v in ipairs(junk) do
    local shapes = { Bad(v), Bad({ v, v }), Bad({ [1] = v, ["Fulano-Forever"] = v, ["12"] = v, a = v }) }
    shapes[#shapes + 1] = { e4e = v, pe = v, dp = v }
    shapes[#shapes + 1] = { e4e = { chars = v, prices = { ["Forever-Horde"] = v, ["a-b"] = { v } } },
        pe = { QuestionTriggers = v }, dp = { global = v, char = v, data = v } }
    for _, s in ipairs(shapes) do
        Enchanting4EverDB, ProEnchantersOptions, DisenchanterPlusDB = s.e4e, s.pe, s.dp
        ProEnchantersLog, ProEnchantersTables = v, { Locales = v }
        for _, row in ipairs(I.Available()) do ok(row.key and row.lines, "linha com lixo") end
        for _, key in ipairs({ "e4e", "pe", "dp" }) do
            NS.DB().import.done[key] = nil
            ok(#I.Run(key) >= 1, "Run com lixo")
        end
    end
end
T.noErrors("lixo nao quebra")
-- o que sobrou continua legivel pelos donos
ok(type(NS.People.IgnoredList()) == "table" and type(NS.Ledger.List()) == "table", "listas inteiras")
ok(type(NS.Prof.All()) == "table" and type(NS.Guard.Lists()) == "table", "receitas e guard")

-- Banco limpo pra valer --------------------------------------------------------
Enchanting4EverDB, ProEnchantersOptions, DisenchanterPlusDB, ProEnchantersLog, ProEnchantersTables = nil, nil, nil, nil, nil
EncantadorDB, EncantadorCharDB = nil, nil
NS.dbTable, NS.charTable = nil, nil
NS.Emit("RECEITAS")
NS.Chat.ResetWords()
NS.DB().words.seeded = 1
ok(before, "antes")

-- nosso: o que ja existe nao e trocado
NS.Prof.SetLimit(7418, 9)
NS.People.Ignore("Ja Estava", true)
NS.Answers.SetCommand(nil, "!precos", "os meus")
NS.Answers.SetPrice(13503, "99g", true)
NS.Prices.Record(10940, 111)
NS.Ledger.Add({ name = "Ana Boa", copper = 70000, src = "troca:1", casts = { [13503] = 1 } })
local mineNow = NS.Now()

Enchanting4EverDB = {
    chars = {
        ["Azr-Forever"] = { favorites = { [999] = true } },
        ["Azr Teste-Forever"] = {
            recipes = {
                [7418] = { name = "Enchant Bracer - Minor Health", reagents = { { itemID = 10940, count = 1 } } },
                [13503] = { name = "Enchant Weapon - Lesser Striking", reagents = { { itemID = 10940, count = 4 } } },
            },
            skill = { level = 225, max = 300 },
            favorites = { [7418] = true },
            limits = { [7418] = { off = true }, [13503] = { left = 3 } },
            gold = { total = 500000, log = {
                { name = "Beto Silva", copper = 100000, time = mineNow - 5000, id = 2, casts = { [7418] = 2 }, theirMats = { [10940] = 3 } },
                { name = "Ana Boa", copper = 70000, time = mineNow, id = 3 },
                { name = "Caio", copper = 30000, time = mineNow - 9000, id = 1 },
            } },
        },
        ["Outro Cara-Forever"] = { favorites = { [20000] = true } },
    },
    ignoredPlayers = { ["Chato Um"] = true, ["Ja Estava"] = true, ["Nao Mais"] = false },
    ignoreWords = { "gold seller", "Gold Seller" },
    triggerWords = { "enchanter pls" },
    prices = { ["Forever-Horde"] = { [10940] = { price = 500, time = 1600000000 }, [16204] = { price = 900, time = 1600000000 } } },
}
ProEnchantersOptions = {
    ignoredplayers = { "Spammer Dois" },
    triggerwords = { "ench", "my own trigger" },
    invwords = { "inv", "invite", "sumon me" },
    filteredwords = { "{rt1}", "{Skull}", "wts", "[all]", "[learn]", "recipe", "boost",
        "This feature is disabled, remove this sentence and add a word to re-enable it" },
    whispertriggers = { { ["!help"] = "their help" }, { ["!info"] = "x" }, { ["!addon"] = "y" }, { ["!tip"] = "tips welcome" },
        { ["!precos"] = "os deles" }, { cmd = "!where", reply = "Org bank" } },
    QuestionTriggers = { Costs = {
        { enchant = "Enchant Bracer - Minor Health", cost = "5g", charge = true },
        { enchant = "Enchant Weapon - Lesser Striking", cost = "1g", charge = true },
        { enchant = "Enchant Nada - Nada", cost = "1g" },
    } },
    favorites = { ENCH1002 = true, ENCH1003 = false, ENCH1999 = true },
    HighValueEnchants = { ENCH1002 = true },
}
ProEnchantersLog = { ["dora linda"] = { 20000, 30000, -5000 }, ["devedor"] = { -100 }, ["zero"] = { 5, -5 }, ["x"] = "lixo" }
ProEnchantersTables = { Locales = { ENCH1002 = "Enchant Weapon - Lesser Striking" } }
DisenchanterPlusDB = {
    global = { data = { items = {
        [4000] = { ItemName = "Luvas", Quality = 2, ItemLevel = 15, ItemType = "Armor",
            EnchantingItems = { [10940] = { Items = 1, Quantity = 2, Distribution = { [2] = 1 } } } },
    } } },
    char = { ["Azr Teste - Forever"] = { general = { permanentIgnoredItems = { [5000] = true, [5001] = true } } } },
}
local frozen = dump({ Enchanting4EverDB, ProEnchantersOptions, ProEnchantersLog, ProEnchantersTables, DisenchanterPlusDB })

local rows = I.Available()
eq(#rows, 3, "tres origens")
eq(find("e4e").title, "Enchanting4Ever", "titulo")
eq(find("e4e").done, nil, "ainda nao")
ok(has(find("e4e").lines, "Pagamentos: 4"), "conta pagamentos (3 + saldo)")
ok(has(find("pe").lines, "Palavras de filtro: 1"), "fabrica, marcas e frase desligada fora")
ok(has(find("pe").lines, "Comandos com !: 3"), "comandos proprios")
ok(has(find("dp").lines, "Itens que nunca desencanto: 2"), "nunca")
eq(NS.Prof.Count(), 0, "Available nao grava")

-- Learn.Import recebe o historico
local seen
local realImport = NS.Learn.Import
NS.Learn.Import = function(list) seen = list return realImport(list) end

local function snapshot()
    local l = NS.Ledger.List()
    return #l, NS.Ledger.Total("conta"), #NS.People.IgnoredList(), #NS.Chat.Words("filter"), #NS.Chat.Words("trigger"),
        #NS.Chat.Words("invite"), #NS.Answers.Commands(), NS.Learn.Stats().disenchants
end

local signals = 0
NS.Listen("IMPORTADO", function() signals = signals + 1 end)
local baseIgnored = #NS.People.IgnoredList()
local report = I.Run("e4e")
ok(has(report, "Pagamentos: 3 de 4 copiados."), "um ja era nosso: " .. table.concat(report, " | "))
ok(has(report, "Jogadores ignorados: 1 de 2 copiados."), "uniao")
ok(report[#report]:find("Mensagens", 1, true), "avisa dos textos")
I.Run("pe")
I.Run("dp")
T.noErrors("importar")
eq(signals, 3, "sinal por origem")

eq(NS.Prof.Count(), 2, "receitas")
ok(NS.Prof.Learned(13503), "aprendida")
eq(NS.Prof.Get(13503).reagents[1].count, 4, "reagente")
eq(NS.Prof.Skill(), 225, "nivel")
ok(NS.Prof.IsFav(7418), "favorito e4e") ok(not NS.Prof.IsFav(999), "outro personagem (primeiro nome)")
ok(not NS.Prof.IsFav(20000), "outro personagem")
eq(NS.Prof.Limit(7418), 9, "nosso limite fica") eq(NS.Prof.Limit(13503), 3, "limite importado")
ok(NS.Prof.IsFav(13503), "favorito pe pela chave") ok(NS.Prof.IsHigh(13503), "alto valor")

-- caixa: 70000 nosso + 100000 + 30000 + saldo 300000 + dora 45000 - devedor 100
local total = NS.Ledger.Total("conta")
eq(total, 70000 + 100000 + 30000 + 300000 + 45000 - 100, "total")
eq(NS.Ledger.Total("hoje"), 70000 + (os.date("%Y-%m-%d", mineNow - 5000) == os.date("%Y-%m-%d", mineNow) and 100000 or 0)
    + (os.date("%Y-%m-%d", mineNow - 9000) == os.date("%Y-%m-%d", mineNow) and 30000 or 0), "saldos fora de hoje")
eq(NS.Ledger.Total("sessao"), 70000, "importado nao conta na sessao")

ok(NS.People.Ignored("Chato Um"), "ignorado e4e") ok(NS.People.Ignored("Spammer Dois"), "ignorado pe")
ok(not NS.People.Ignored("Nao Mais"), "false fica fora")
eq(#NS.People.IgnoredList(), baseIgnored + 2, "sem repetir")

local filter = NS.Chat.Words("filter")
ok(has(filter, "gold seller") and has(filter, "boost"), "filtro proprio")
ok(not has(filter, "wts") and not has(filter, "[learn]") and not has(filter, "recipe") and not has(filter, "[all]"), "fabrica deles fora")
ok(has(NS.Chat.Words("trigger"), "my own trigger") and has(NS.Chat.Words("trigger"), "enchanter pls"), "gatilhos")
ok(has(NS.Chat.Words("invite"), "sumon me"), "convite")

local cmds = {}
for _, row in ipairs(NS.Answers.Commands()) do cmds[row.cmd] = row.reply end
eq(cmds["!tip"], "tips welcome", "comando") eq(cmds["!where"], "Org bank", "forma cmd/reply")
eq(cmds["!precos"], "os meus", "o nosso fica") eq(cmds["!addon"], nil, "fabrica deles fora")
ok(cmds["!help"] ~= "their help", "help nosso")

eq(NS.Answers.Price(7418), "5g", "preco cobrado")
eq(NS.Answers.Price(13503), "99g", "nosso preco fica")

local seenPrices = NS.DB().prices.seen["Forever-Horde"]
eq(seenPrices[10940][1], 111, "nossa leitura fica")
eq(seenPrices[16204][1], 900, "leitura importada") eq(seenPrices[16204][2], 1600000000, "com a hora dela")

eq(#seen, 1, "historico chegou") eq(seen[1].id, 4000, "item") eq(seen[1].mats[10940].qty, 2, "1 po estranho x2")
eq(seen[1].mats[10940].times, 1, "uma vez")
eq(NS.Learn.Stats().disenchants, 1, "aprendeu")
ok(NS.Guard.IsNever(5000) and NS.Guard.IsNever(5001), "nunca")

eq(dump({ Enchanting4EverDB, ProEnchantersOptions, ProEnchantersLog, ProEnchantersTables, DisenchanterPlusDB }), frozen,
    "tabelas antigas intactas")
ok(find("e4e").done, "marcado")

-- De novo: pergunta, e nao duplica -----------------------------------------------
local a = { snapshot() }
local popups = #T.popups
for _, key in ipairs({ "e4e", "pe", "dp" }) do
    local lines = I.Run(key)
    eq(#lines, 1, "so o aviso") eq(#T.popups, popups + 1, "pergunta")
    T.answer(false)
    T.flush(1)
    I.Run(key)
    T.answer(true)
    T.flush(1)
end
eq(signals, 6, "so os confirmados")
local b = { snapshot() }
for i = 1, #a do eq(b[i], a[i], "mesmo total " .. i) end
eq(NS.Ledger.Total("conta"), total, "mesmo dinheiro")
T.noErrors("segunda vez")

-- ingles e listas em outras formas ------------------------------------------------
NS.DB().ui.lang = "en"
NS.DB().import.done = {}
Enchanting4EverDB = nil
ProEnchantersOptions = { ignoredplayers = { ["tres nomes"] = "Tres Nomes" }, filteredwords = "alpha, beta" }
ProEnchantersLog = nil
DisenchanterPlusDB = { data = { items = {} }, char = { ["Azr Teste - Forever"] = { general = { permanentIgnoredItems = { 6000, 6001 } } } } }
ok(has(find("pe").lines, "Filter words: 2"), "ingles e texto unico")
I.Run("pe") I.Run("dp")
ok(NS.People.Ignored("Tres Nomes"), "mapa nome=texto")
ok(NS.Guard.IsNever(6000) and NS.Guard.IsNever(6001), "lista simples de ids")
ok(not NS.Guard.IsNever(1) and not NS.Guard.IsNever(2), "indice nao vira item")

-- a mesma gorjeta nos dois addons: o total por cliente do Pro Enchanters ja inclui as do Enchanting4Ever
local function both(first, second, pe)
    NS.DB().ledger.log = {} NS.DB().import.done = {}
    ProEnchantersOptions, DisenchanterPlusDB = {}, nil
    ProEnchantersLog = pe
    Enchanting4EverDB = { chars = { ["Azr Teste-Forever"] = { gold = { total = 80000, log = {
        { name = "Ana Maria", copper = 50000, time = NS.Now() - 5000, id = "1" }, { name = "Bia Lu", copper = 30000, time = NS.Now() - 6000, id = "2" } } } } } }
    local before = NS.Ledger.Total("conta")
    I.Run(first) T.flush(1) I.Run(second) T.flush(1)
    local once = NS.Ledger.Total("conta") - before
    for _, key in ipairs({ first, second }) do I.Run(key) T.answer(true) T.flush(1) end
    eq(NS.Ledger.Total("conta") - before, once, "de novo: mesmo total")
    return once
end
for _, way in ipairs({ { "e4e", "pe" }, { "pe", "e4e" } }) do
    local tag = way[1] .. " primeiro: "
    eq(both(way[1], way[2], { ["Ana Maria"] = { 50000 } }), 80000, tag .. "conta uma vez")
    eq(both(way[1], way[2], { ["ana maria"] = { 50000, 20000 }, ["Caio Luz"] = { 1000 } }), 101000, tag .. "so a sobra entra")
    eq(both(way[1], way[2], { ["Ana Maria"] = { 40000 } }), 80000, tag .. "total menor nao vira negativo")
    eq(both(way[1], way[2], { ["Ana Maria"] = { -500 } }), 79500, tag .. "despesa fica")
end

T.done("t_import")
