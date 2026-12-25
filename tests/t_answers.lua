-- Respostas: comandos "!", perguntas soltas, precos, importar e exportar.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local group, guild
function IsInGroup(cat) return cat == nil and group == true end
function IsInRaid() return false end
function IsInGuild() return guild == true end

EncantadorDB = { answers = { commands = { { cmd = "!info", reply = "mine" }, "lixo", { cmd = 5 }, { cmd = "semponto", reply = "x" } } } }
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Svc/Msg.lua", "Svc/Answers.lua" })
local A, M = NS.Answers, NS.Msg
local function o() return NS.DB().answers end

-- modulos de mentira --------------------------------------------------------
local function key(n) return (n:gsub("%-.*", ""):gsub("%s+", " "):lower()) end
local ignored, working, inGroup, invited, orders, added = {}, true, {}, {}, {}, {}
NS.People = { Key = key, Me = function() return "azr teste" end, Same = function(a, b) return key(a) == key(b) end,
    Ignored = function(n) return ignored[key(n)] == true end }
NS.Chat = { Working = function() return working end, Specific = function() return { { id = 3, text = "", words = { "zerker special" } } } end }
NS.Group = { Has = function(n) return inGroup[key(n)] == true end, Invite = function(n, why) invited[#invited + 1] = n .. ":" .. why return true end }
NS.Orders = {
    Find = function(n) return orders[key(n)] end,
    Ensure = function(n, src) local k = key(n) orders[k] = orders[k] or { key = k, source = src, items = {} } return orders[k] end,
    Add = function(k, id, d) added[#added + 1] = k .. ":" .. id .. ":" .. d orders[k].items[id] = { want = d } end,
}
local DUST = { { id = 16204, count = 10 } }
local R = {
    [1] = { id = 1, name = "Enchant Weapon - Crusader", slot = "weapon", stats = {}, short = "Crusader", word = "crusader", learned = true, can = true },
    [2] = { id = 2, name = "Enchant Weapon - Fiery Weapon", slot = "weapon", stats = {}, short = "Fiery Weapon", word = "fiery", learned = true, can = true },
    [3] = { id = 3, name = "Enchant Gloves - Agility", slot = "gloves", stats = { { word = "agility", value = 7 } }, value = 7, short = "+7 Agi", word = "agi gloves", learned = true, can = true },
    [4] = { id = 4, name = "Enchant Gloves - Greater Agility", slot = "gloves", stats = { { word = "agility", value = 15 } }, value = 15, short = "+15 Agi", word = "greater agi gloves", learned = false },
    [5] = { id = 5, name = "Enchant Gloves - Strength", slot = "gloves", stats = { { word = "strength", value = 9 } }, value = 9, short = "+9 Str", word = "str gloves", learned = true, can = true },
    [6] = { id = 6, name = "Enchant Ring - Stats", slot = "ring", stats = {}, short = "+4 Stats", word = "ring stats", learned = false },
    [7] = { id = 7, name = "Enchant Chest - Orb", slot = "chest", stats = {}, short = "Orb", word = "orb chest", learned = true, can = false, why = "sem_bop" },
    [8] = { id = 8, name = "Enchant Chest - Off", slot = "chest", stats = {}, short = "Off", word = "offy", learned = true, can = false, why = "desligada" },
}
for _, r in pairs(R) do r.en, r.reagents = r.name, DUST end
NS.Prof = {
    Get = function(id) return R[id] end, Learned = function(id) return R[id] ~= nil and R[id].learned end,
    Available = function(id) local r = R[id] if not r or not r.learned then return false, "nao_aprendida" end return r.can, r.why end,
    Link = function(id) return R[id] and "|cff71d5ff|Henchant:" .. id .. "|h[" .. R[id].name .. "]|h|r" end,
    Short = function(id) return R[id] and R[id].short end,
    Book = function() return nil end,
    Missing = function() return { { id = 16204, have = 0, need = 1, missing = 1 }, { id = 12811, have = 0, need = 1, missing = 1 } } end,
    All = function(f) local out = {} for i = 1, 8 do if R[i].slot == f.slot and (not f.available or R[i].can) then out[#out + 1] = R[i] end end return out end,
}
-- leitor simples: acha a palavra da receita; "agi" sozinho serve em varias
local function Read(text)
    local low = " " .. text:lower():gsub("[^%w|:%[%]]+", " ") .. " "
    local out = { ids = {}, sure = {}, how = {}, maybe = {}, unlearned = {}, slots = {}, openSlots = {} }
    local link = tonumber(text:match("|Henchant:(%d+)"))
    if link then
        if R[link].learned then out.ids[1] = link out.sure[link] = true out.how[link] = "link" else out.unlearned[1] = link end
        out.hasEnchant = true
        return out
    end
    if low:find(" greater agi gloves ") then out.unlearned[1] = 4
    else
        for i, r in ipairs(R) do
            if low:find(" " .. r.word .. " ", 1, true) then
                if r.learned then out.ids[#out.ids + 1] = i out.sure[i] = true else out.unlearned[#out.unlearned + 1] = i end
            end
        end
    end
    if low:find(" 4 ", 1, true) then out.ids, out.sure = {}, {} end      -- numero que nao bate
    if low:find(" agi ") and #out.ids + #out.unlearned == 0 then out.maybe = { 3, 5 } end
    out.hasEnchant = low:find(" ench") ~= nil
    out.hasRequest = text:find("?", 1, true) ~= nil or low:find(" lf ") ~= nil
    return out
end
NS.Match = {
    Read = Read,
    Resolve = function(q) local r = Read(q) local ids = {} for _, id in ipairs(r.ids) do ids[#ids + 1] = id end for _, id in ipairs(r.maybe) do ids[#ids + 1] = id end return ids, "x" end,
}
T.item(16204, { name = "Illusion Dust" }) T.item(12811, { name = "Righteous Orb", bind = 1 }) T.item(19019, { name = "Thunderfury", unloaded = true })

local function reset() T.advance(400) T.sent, T.printed, invited, added, orders = {}, {}, {}, {}, {} end
local function last() return T.sent[#T.sent] or {} end

-- comandos salvos -----------------------------------------------------------
local list = A.Commands()
eq(#list, 3, "de fabrica, sem o lixo salvo") eq(list[1].cmd, "!info", "o do jogador fica") eq(list[1].reply, "mine", "texto dele") eq(o().seeded, 1, "semeado uma vez")
A.ResetCommands() list = A.Commands() eq(list[1].cmd, "!help", "ordem de fabrica") eq(list[1].reply, M.Get("cmdHelp"), "segue o modelo") ok(list[3].reply:find("Encantador", 1, true), "info de fabrica")
eq((A.SetCommand(nil, "!Preco  Lista", "see [12811]")), true, "novo") eq(A.Commands()[4].cmd, "!preco lista", "minuscula, um espaco")
eq(select(2, A.SetCommand(nil, "semponto", "x")), "o comando precisa começar com !", "sem !") eq(select(2, A.SetCommand(nil, "!help", "x")), "comando repetido", "repetido")
eq(select(2, A.SetCommand(nil, "!a", " ")), "falta a resposta", "sem resposta") eq((A.SetCommand(nil, "!" .. ("a"):rep(30), "x")), false, "longo") eq((A.SetCommand(nil, "!", "x")), false, "so o !")
eq((A.SetCommand(nil, T.SECRET, T.SECRET)), false, "secreto") eq((A.SetCommand(nil, "!a,b", "x")), false, "virgula quebra a exportacao")
ok(A.SetCommand(1, "!help", M.Get("cmdHelp")), "salvar sem mudar") M.Set("cmdHelp", "novo") eq(A.Commands()[1].reply, "novo", "ainda segue o modelo") M.Reset()
ok(A.SetCommand(1, "!help", "do meu jeito"), "editar") eq(A.Commands()[1].reply, "do meu jeito", "texto proprio") eq(A.RemoveCommand(99), false, "linha que nao existe")
-- importar e exportar
local text = A.ExportText() ok(text:find("!help,do meu jeito\n", 1, true), "exporta")
local n, problems = A.ImportText("!gold,10g, or so\nsemponto,x\n!vazio,\n!sovirgula\n\n!gold,again\n!HELP,dup")
eq(n, 1, "uma boa") eq(#problems, 5, "cinco explicadas") ok(problems[1]:find("linha 2", 1, true), "diz a linha") eq(A.Commands()[5].reply, "10g, or so", "so a primeira virgula separa")
n = A.ImportText("lixo\noutro", true) eq(n, 0, "nada bom") eq(#A.Commands(), 5, "e nao apaga nada") n = A.ImportText(text, true) eq(n, 4, "troca tudo") eq(A.ExportText(), text, "ida e volta")
eq((A.ImportText(nil)), 0, "nil") A.ImportText("!help,x", true) A.ResetCommands() eq(#A.Commands(), 3, "restaurado")

-- comando por sussurro ------------------------------------------------------
reset() eq(A.Command("Ana Maria", "!crusader", "whisper"), false, "desligado de fabrica") eq(#T.sent, 0, "nada mandado")
o().cmds = true
eq(A.Command("Ana Maria", "  !Crusader mats please", "whisper"), true, "comando") eq(last().target, "Ana Maria", "sussurra de volta") T.advance(8) ok(T.sent[1].text:find("[Enchant Weapon - Crusader]|h|r materials:", 1, true), "titulo: " .. T.sent[1].text) ok(T.sent[2].text:find("10x", 1, true), "material") eq(last().text, M.Get("cmdFree"), "sem preco") A.Command("Ana Maria", "!crusader", "whisper") T.advance(3) local sentNow = #T.sent
eq(A.Command("Ana Maria", "!help", "whisper"), true, "em 4 s: engolido") eq(#T.sent, sentNow, "sem resposta") T.advance(5)
A.Command("Ana Maria", "!HELP", "whisper") eq(last().text, M.Get("cmdHelp"), "help") T.advance(5)
A.Command("Ana Maria", "!mats", "whisper") eq(last().text, M.Get("cmdHelp"), "so palavra opcional = help") reset()
A.Command("Ana Maria", "!banana", "whisper") eq(last().text, "I couldn't find that enchant.", "nao entendi (sem livro salvo)") reset()
A.Command("Ana Maria", "!agi", "whisper") ok(last().text:find("Which one do you mean: ", 1, true) and last().text:find("?", 1, true), "duas opcoes") reset()
A.Command("Ana Maria", "!greater agi gloves", "whisper") ok(last().text:find("I don't have", 1, true), "nao tenho, mas...")
local a, s = last().text:find("- Agility]", 1, true), last().text:find("- Strength]", 1, true) ok(a and s and a < s, "mesmo atributo primeiro, mesmo com valor menor") reset()
A.Command("Ana Maria", "!ring stats", "whisper") ok(last().text:find("I haven't learned", 1, true), "sem parecido") reset()
A.Command("Ana Maria", "!|cff71d5ff|Henchant:2|h[Fiery]|h|r", "whisper") ok(T.sent[1].text:find("Fiery Weapon]", 1, true) and T.sent[1].text:find("materials:", 1, true), "link no comando") reset()
eq(A.Command("Ana Maria", "!!!", "whisper"), false, "grito") eq(A.Command("Ana Maria", "wow !help", "whisper"), false, "! no meio") eq(A.Command("Azr Teste", "!help", "whisper"), false, "eu mesmo")
ignored["ana maria"] = true eq(A.Command("Ana Maria", "!help", "whisper"), true, "ignorado: engole") ignored = {} working = false eq(A.Command("Ana Maria", "!help", "whisper"), false, "parado") working = true eq(#T.sent, 0, "nada mandado")
eq(A.Command(T.SECRET, "!help", "whisper"), false, "autor secreto") eq(A.Command("Ana", T.SECRET, "whisper"), false, "texto secreto") eq(A.Command("Ana", "!help", "channel"), false, "canal nunca")
-- muitas opcoes
local old = NS.Match.Resolve NS.Match.Resolve = function() return { 1, 2, 3, 5, 1, 2 } end
A.Command("Ana Maria", "!x", "whisper") local all = {} T.advance(9) for _, m in ipairs(T.sent) do all[#all + 1] = m.text end ok(table.concat(all, " "):find("+2 more?", 1, true), "ate 4 e +2 more") NS.Match.Resolve = old reset()
-- item na resposta
A.SetCommand(nil, "!orb", "I need [12811] and [19019] [7]") A.Command("Ana Maria", "!orb", "whisper") eq(#T.sent, 0, "espera o item") T.items[19019].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", 19019) T.advance(0.1)
ok(last().text:find("|h[Righteous Orb]|h|r and |c", 1, true) and last().text:find("[Thunderfury]", 1, true), "dois links") ok(last().text:find("[7]", 1, true), "numero que nao e item fica") reset()
T.item(18000, { name = "Lento", unloaded = true }) A.SetCommand(nil, "!slow", "x [18000]") A.Command("Ana Maria", "!slow", "whisper") T.advance(2.1) eq(last().text, "x [18000]", "2 s e manda assim mesmo") reset()
A.SetCommand(nil, "!loop", "!help {name} {foo}") A.Command("Ana Maria", "!loop", "whisper") eq(last().text, "help Ana Maria", "resposta nunca comeca com !") reset()

-- grupo e guilda
group, guild = true, true
eq(A.Command("Ana Maria", "!help", "party"), false, "grupo desligado") o().cmdsGroup = true
eq(A.Command("Ana Maria", "!lol", "guild"), false, "!lol na guilda: silencio") eq(A.Command("Ana Maria", "!mats", "party"), false, "vazio no grupo: silencio") eq(#T.sent, 0, "nada")
eq(A.Command("Ana Maria", "!crusader", "raid"), true, "conhecido responde") eq(last().kind, "WHISPER", "por sussurro") reset()
o().whisperReply = false A.Command("Ana Maria", "!crusader", "party") eq(last().kind, "PARTY", "no mesmo chat") reset() A.Command("Ana Maria", "!help", "guild") eq(last().kind, "GUILD", "na guilda") o().whisperReply = true reset()

-- eu digitei o comando pra alguem
o().cmds = false ok(A.Own("Bia Lu", "!help", "whisper"), "manual nao precisa do modo") eq(last().target, "Bia Lu", "vai pra ela") eq(A.Own("Bia Lu", "!helpme", "whisper"), false, "so texto exato") reset()
ok(A.Own(nil, "!info", "party"), "no grupo") eq(last().kind, "PARTY", "mesmo chat") o().cmdsOwn = false eq(A.Own("Bia Lu", "!help", "whisper"), false, "desligado") o().cmdsOwn = true reset()
eq(A.Own(nil, "!help", "whisper"), false, "sussurro sem destino") group, guild = false, false o().cmds = true

-- precos --------------------------------------------------------------------
local p, charge = A.Price(1) eq(p, nil, "sem preco") eq(charge, false, "sem cobrar")
o().stdPrice = "2" eq((A.Price(1)), "2g", "padrao; numero solto e ouro") A.SetPrice(1, "5g") eq((A.Price(1)), "5g", "proprio") eq((A.Price(2)), "2g", "outro no padrao")
A.SetPrice(1, "5g", false) p, charge = A.Price(1) eq(p, "5g", "guardado") eq(charge, false, "sem cobrar") A.SetPrice(1, "") eq(o().prices[1], nil, "vazio limpa") A.SetPrice(1, "", false) eq((A.Price(1)), nil, "de graca vale mais que o padrao")
A.SetPrice(1, "") o().stdPrice = "" eq(A.SetPrice("x", "1"), false, "id errado")

-- 25+ frases ------------------------------------------------------------------
local link = "|cff71d5ff|Henchant:1|h[Enchant Weapon - Crusader]|h|r"
local FRASES = {
    { "how much for crusader?", "preco", "qFree", 1 }, { "price on fiery", "preco", "qFree", 2 }, { "whats ur fee for agi gloves", "preco", "qFree", 3 },
    { "how mutch for crusader", "preco", "qFree", 1 }, { "crusader hm", "preco", "qFree", 1 }, { "How much 4 crusader", "preco", "qFree", 1 },
    { "how much is " .. link .. "?", "preco", "qFree", 1 }, { "what mats for crusader", "mats", "qMats", 1 }, { "crusader reagents?", "mats", "qMats", 1 },
    { "what do i need for str gloves", "mats", "qMats", 5 }, { "what do I bring for fiery?", "mats", "qMats", 2 }, { "mats for greater agi gloves?", "mats", "qMats", 4 },
    { "can you do crusader?", "pode", "qCan", 1 }, { "can u do crusader, i have mats", "pode", "qCan", 1 }, { "do you have fiery", "pode", "qCan", 2 },
    { "anyone got crusader", "pode", "qCan", 1 }, { "lf crusader", "pode", "qCan", 1 }, { "crusader?", "pode", "qCan", 1 },
    { "can you do greater agi gloves?", "pode", "qNotLearned", 4 }, { "how much for ring stats", "preco", "qNotLearned", 6 }, { "can you do orb chest", "pode", "qNoBop", 7 },
    { "can you enchant my boots?", "pode", "qUnknown" }, { "how much for an enchant", "preco", "qUnknown" }, { "how much for agi?", "preco", "qUnknown" },
    { "can you do zerker special enchant?", "pode", "qCan", 3 },
    { "can you do offy?", "pode", nil, 8, "desligada" }, { "do you sell crusader?", nil, nil, nil, "outra_pergunta" }, { "where do i get crusader", nil, nil, nil, "outra_pergunta" },
    { "how much is the !crusader", nil, nil, nil, "comando" }, { "hello there", nil, nil, nil, "sem_pergunta" }, { "how much is that sword", nil, nil, nil, "sem_pergunta" },
    { "can you come to the bank", nil, nil, nil, "sem_pergunta" }, { "", nil, nil, nil, "vazia" },
}
ok(#FRASES >= 25, "tabela grande")
for _, f in ipairs(FRASES) do
    local r = A.Read(f[1], "whisper", "Ana Maria")
    eq(r.kind, f[2], "tipo: " .. f[1]) eq(r.reply, f[3], "resposta: " .. f[1]) eq(r.id, f[4], "encantamento: " .. f[1])
    if f[5] then eq(r.reason, f[5], "motivo: " .. f[1]) else ok(#r.lines > 0, "linhas: " .. f[1]) end
end
eq(#T.sent, 0, "ler nunca manda") eq(A.Read("how much for agi?", "guild").reply, nil, "duvida em grupo: calado") eq(A.Read(T.SECRET).reason, "vazia", "secreto")
eq(A.Read("crusader, how much?").learned, true, "aprendido")
A.SetPrice(1, "5g") eq(A.Read("how much for crusader").reply, "qPrice", "com preco") eq(A.Read("can you do crusader?").reply, "qPrice", "pode tambem diz o preco") ok(A.Read("how much for crusader").lines[1]:find("is 5g plus", 1, true), "preco no texto")
A.SetPrice(1, "5g", false) eq(A.Read("how much for crusader").reply, "qFree", "preco sem cobrar") A.SetPrice(1, "")
o().stdPrice = "3g" eq(A.Read("how much for an enchant").reply, "qUnknownPrice", "padrao na duvida") o().stdPrice = ""
-- palavras do jogador e lista pronta
o().words.preco = { "Quanto Custa", T.SECRET, 5 } eq(A.Read("quanto custa crusader").kind, "preco", "palavra do jogador") eq(A.Read("quanto custa?").reply, "qUnknown", "vale ate sem encantamento")
o().common.preco = false eq(A.Read("price for crusader").kind, nil, "lista pronta desligada") o().common.preco = true o().words.preco = {}
M.Set("qCan", "") eq(A.Read("can you do crusader?").reason, "mensagem_desligada", "modelo vazio nao responde") M.Reset()

-- respondendo ----------------------------------------------------------------
reset() eq(A.Question("Ana Maria", "how much for crusader?", "whisper"), false, "desligado de fabrica") o().on = true
eq(A.Question("Ana Maria", "how much for crusader?", "whisper"), true, "respondeu") eq(last().target, "Ana Maria", "por sussurro") ok(last().text:find("^No fixed price"), "texto")
T.advance(10) eq(A.Question("Ana Maria", "price for crusader", "whisper"), false, "mesma pergunta em 60 s") eq(A.Question("Ana Maria", "mats for crusader", "whisper"), true, "outra pergunta pode")
eq(A.Question("Ana Maria", "how much for fiery", "whisper"), false, "4 s entre respostas") T.advance(61) eq(A.Question("Ana Maria", "price for crusader", "whisper"), true, "depois de 60 s") reset()
-- sem laco: nossas respostas nao sao perguntas
for _, f in ipairs(FRASES) do
    for _, line in ipairs(A.Read(f[1], "whisper", "Ana Maria").lines) do eq(A.Read(line, "whisper", "Outro Addon").reply, nil, "laco: " .. line) end
end
for _, k in ipairs(M.Keys()) do if not k.key:find("^ad") and k.key ~= "noMats" then for _, line in ipairs(M.Preview(k.key)) do eq(A.Read(line).reply, nil, "modelo devolvido: " .. k.key) end end end
eq(A.Question("Azr Teste", "how much for crusader?", "whisper"), false, "eu mesmo") M.Say({ name = "Ana Maria" }, "can you do crusader?") eq(A.Question("Ana Maria", "can you do crusader?", "party"), false, "eco do que mandei") reset()
eq(A.Question("Ana Maria", "how much for crusader?", "guild"), false, "guilda desligada") eq(A.Question("Ana Maria", "how much for crusader?", "channel"), false, "canal nunca") eq(A.Question("Ana Maria", T.SECRET, "whisper"), false, "secreto")
working = false eq(A.Question("Ana Maria", "how much for crusader?", "whisper"), false, "parado") working = true
group = true eq(A.Question("Ana Maria", "how much for crusader?", "raid"), true, "grupo") eq(last().kind, "WHISPER", "por sussurro") reset() o().whisperReply = false A.Question("Ana Maria", "how much for crusader?", "party") eq(last().kind, "PARTY", "no chat do grupo") o().whisperReply = true group = false reset()
o().delay = 5 ok(A.Question("Ana Maria", "how much for crusader?", "whisper"), "com espera") eq(#T.sent, 0, "ainda nao") T.advance(5.1) eq(#T.sent, 1, "5 s depois") o().delay = 0 reset()
-- pedido e convite
o().addOrder, o().invite = true, true NS.DB().words = { invite = { "inv" } }
A.Question("Ana Maria", "can you do crusader?", "whisper") eq(added[1], "ana maria:1:1", "no pedido") eq(orders["ana maria"].source, "pergunta", "origem") eq(invited[1], "Ana Maria:pergunta", "convidada")
T.advance(70) A.Question("Ana Maria", "can you do crusader?", "whisper") eq(#added, 1, "uma vez so") reset()
A.Question("Ana Maria", "can you do crusader? inv", "whisper") eq(#invited, 0, "palavra de convite: o Group cuida") eq(#added, 1, "pedido sim") reset()
inGroup["ana maria"] = true A.Question("Ana Maria", "can you do crusader?", "whisper") eq(#invited, 0, "ja no grupo") inGroup = {} reset() NS.Char().estado = { pause = true } A.Question("Ana Maria", "can you do crusader?", "whisper") eq(#invited, 0, "pausado") NS.Char().estado = nil reset()
A.Question("Ana Maria", "can you do greater agi gloves?", "whisper") eq(#added + #invited, 0, "nao aprendido: nem pedido nem convite") o().addOrder, o().invite = false, false reset()

-- banco estragado -------------------------------------------------------------
EncantadorDB.answers = { commands = 5, prices = "x", words = { preco = 7, mats = T.SECRET }, common = "a", delay = "z", stdPrice = {}, on = true, cmds = true, seeded = 1 }
NS.dbTable = nil eq(#A.Commands(), 0, "sem comandos") ok(A.Question("Ana Maria", "how much for crusader?", "whisper"), "ainda responde") T.advance(5) ok(A.Command("Bia Lu", "!crusader", "whisper"), "ainda le comando")
o().prices[1] = 5 eq((A.Price(1)), nil, "preco estragado") o().prices[1] = { text = 9 } eq((A.Price(1)), nil, "texto do preco estragado") o().words = { preco = { {} } } ok(A.Read("price for crusader").kind == "preco", "palavras estragadas")
-- sem os outros modulos
NS.People, NS.Chat, NS.Match, NS.Prof, NS.Orders, NS.Group = nil, nil, nil, nil, nil, nil
eq(A.Command("Ana Maria", "!help", "whisper"), false, "sem Chat nada e automatico") eq(A.Question("Ana Maria", "how much for crusader?", "whisper"), false, "idem") eq(A.Read("how much for crusader?").kind, nil, "sem leitor nao inventa")
T.done("answers")
