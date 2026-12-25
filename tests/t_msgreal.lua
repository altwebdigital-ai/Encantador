-- Mensagens, respostas, anuncios e repasses com os modulos DE VERDADE em volta
-- (Prof, Match, Orders, Ledger, Group, Chat): os formatos batem entre si?
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

function IsInGroup() return false end
function IsInRaid() return false end
function IsInGuild() return true end
function GetRealZoneText() return "Orgrimmar" end
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
local probes, invites = {}, {}
C_ChatInfo.SendAddonMessage = function(_, _, _, who) probes[#probes + 1] = who return 0 end
C_PartyInfo = { InviteUnit = function(n) invites[#invites + 1] = n end }

local E = {
    [20034] = { "Enchant Weapon - Crusader", { { 12811, 2 }, { 14344, 4 } }, "Permanently enchant a melee weapon to often heal for 75 to 125 and increase Strength by 100 for 15 sec. Has a chance to fail." },
    [13898] = { "Enchant Weapon - Fiery Weapon", { { 11177, 4 } }, "Permanently enchant a melee weapon to have a chance to strike for 40 additional fire damage." },
    [13815] = { "Enchant Gloves - Agility", { { 11174, 1 }, { 11137, 1 } }, "Permanently enchant gloves to increase Agility by 5." },
    [13887] = { "Enchant Gloves - Strength", { { 11174, 2 }, { 11137, 3 } }, "Permanently enchant gloves to increase Strength by 5." },
    [20012] = { "Enchant Gloves - Greater Agility", { { 16202, 3 }, { 16204, 3 } }, "Permanently enchant gloves to increase Agility by 7.", true },
    [20025] = { "Enchant Chest - Greater Stats", { { 14344, 4 }, { 16204, 15 }, { 16203, 10 } }, "Permanently enchant a piece of chest armor to increase all stats by 4." },
}
C_Spell = { GetSpellDescription = function(id) return E[id] and E[id][3] end, GetSpellName = function(id) return E[id] and E[id][1] end }
local mine, all = {}, {}
for id, e in pairs(E) do
    local r = {}
    for i, x in ipairs(e[2]) do r[i] = { id = x[1], count = x[2] } end
    all[id] = { en = e[1], name = e[1], locale = "enUS", reagents = r }
    if not e[4] then mine[id] = { name = e[1], reagents = r } end
end
EncantadorDB = { catalogo = { recipes = all } }
EncantadorCharDB = { prof = { recipes = mine, skill = 300, max = 300 }, fav = { list = { [20034] = true, [20025] = true, [13815] = true, [13887] = true } } }
for id, name in pairs({ [12811] = "Righteous Orb", [14344] = "Large Brilliant Shard", [11177] = "Small Radiant Shard", [11174] = "Lesser Nether Essence",
    [11137] = "Vision Dust", [16204] = "Illusion Dust", [16203] = "Greater Eternal Essence", [16202] = "Lesser Eternal Essence" }) do T.item(id, { name = name }) end

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua", "Svc/People.lua", "Svc/City.lua",
    "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua", "Svc/Group.lua", "Svc/Who.lua", "Svc/Chat.lua", "Svc/Answers.lua", "Svc/Mage.lua", "Svc/Ledger.lua",
    "Svc/Log.lua", "Svc/Ads.lua", "Svc/Relay.lua" })
T.advance(5)
local M, A = NS.Msg, NS.Answers
local line = 0
local function whisper(text, who) line = line + 1 T.fire("CHAT_MSG_WHISPER", text, who, "", "", "", "", 0, 0, "", 0, line, "Player-2-" .. line) end
local function sentTo(who) local out = T.sentTo(who) return table.concat(out, "\n"), #out end

-- formatos aceitos: por posicao e por nome
eq(M.Fill("{mats}", { mats = { { 16204, 10 }, { 14344, 2 } } }), M.Fill("{mats}", { mats = { { id = 14344, count = 2 }, { id = 16204, count = 10 } } }), "mats nas duas formas")
eq(M.Fill("{missing}", { missing = { { 16204, 3 } } }), M.Fill("{missing}", { missing = { { id = 16204, count = 3 } } }), "missing nas duas formas") ok(M.Fill("{missing}", { missing = { { 16204, 3 } } }):find("^3x "), "quantidade")
eq(M.Fill("{order}", { order = { { 20034, 2 } } }), M.Fill("{order}", { order = { { id = 20034, count = 2 } } }), "order nas duas formas") ok(M.Fill("{order}", { order = { { 20034, 2 } } }):find("^2x "), "quantidade")
eq(M.Fill("{money}", { money = 52500 }), "5g 25s", "cobre")

-- perguntas com o leitor de verdade
for _, f in ipairs({ { "how much for crusader?", "qFree", 20034 }, { "How much 4 crusader", "qFree", 20034 }, { "mats for crusader?", "qMats", 20034 },
    { "what do i need for greater stats chest", "qMats", 20025 }, { "can u do agi gloves", "qCan", 13815 }, { "can you do 7 agi to gloves?", "qNotLearned", 20012 },
    { "can you enchant my boots?", "qUnknown" }, { "lf crusader, i have mats", "qCan", 20034 }, { "how much for 4 stats chest", "qFree", 20025 },
    { "can you come to the bank" }, { "do you sell crusader" } }) do
    local r = A.Read(f[1], "whisper", "Ana Maria") eq(r.reply, f[2], f[1]) eq(r.id, f[3], "id: " .. f[1])
end

-- sussurros ao vivo pelo Chat
NS.DB().answers.cmds, NS.DB().answers.on = true, true
whisper("!crusader", "Ana Maria") T.advance(8) ok(sentTo("Ana Maria"):find("Crusader.* materials:\n4x .*Large Brilliant Shard.*\n2x .*Righteous Orb.*\nNo fixed price"), "comando: " .. sentTo("Ana Maria")) eq(NS.Orders.Find("Ana Maria"), nil, "comando nao vira pedido")
whisper("!greater agi gloves", "Bia Lu") T.advance(3) ok(sentTo("Bia Lu"):find("I don't have.*Greater Agility.*%- Agility.*%- Strength"), "alternativas, mesmo atributo antes")
whisper("how much for fiery?", "Cid Rei") T.advance(3) local _, n = sentTo("Cid Rei") eq(n, 1, "pergunta: uma resposta so")

-- pedido, obrigado
local o = NS.Orders.Ensure("Dora Luz", "manual") NS.Orders.Add(o.key, 20034, 1) NS.Orders.Add(o.key, 20025, 1)
ok(NS.Orders.Send(o.key, "recado"), "resumo") T.advance(15) local text = sentTo("Dora Luz")
ok(text:find("Your order: ", 1, true) and text:find("Materials needed: ", 1, true) and text:find("bottom slot", 1, true), "as tres linhas") ok(text:find("8x ", 1, true), "materiais somados") ok(text:find("Your order.*Materials.*bottom slot"), "em ordem")
NS.Orders.Start(o.key, "manual") NS.Ledger.Add({ kind = "pagamento", key = o.key, name = "Dora Luz", copper = 52500 }) T.advance(12) ok(sentTo("Dora Luz"):find("Thank you, Dora Luz! 5g 25s", 1, true), "obrigado com o valor")

-- anuncio com receitas de verdade
text = NS.Ads.Text() ok(text:find("^Chest: %+4 .-Stats || Gloves: %+5 Agi/Str || Weapon: Crusader %- whisper me!$"), "anuncio: " .. text)

-- repasse: aparece na lista, mas nunca convida nem sussurra sozinho
NS.Char().estado.autoInvite = true
local function relay(who) T.fire("CHAT_MSG_CHANNEL", "LCR~2~" .. who .. "~trade~Org~lf enchanter crusader " .. who, "Rep Um", "", "5. lcakerelay", "", "", 0, 5, "lcakerelay") end
relay("Edu Sol") eq(NS.Orders.Find("Edu Sol").source, "relay", "pedido repassado") T.advance(4) eq(#invites, 0, "repasse nao convida") local _, told = sentTo("Edu Sol") eq(told, 0, "nem sussurra") ok(NS.Orders.Find("Edu Sol").inviteReason:find("clique", 1, true), "o cartao diz por que")
-- palavra do jogador -> encantamento: materiais separados e o preco dele no fim
do
    NS.DB().answers.cmds = true
    ok(A.SetCommand(nil, "!stats", "enchant:20025"), "palavra propria") eq(A.Commands()[#A.Commands()].id, 20025, "guarda o encantamento")
    ok(A.SetPrice(20025, "5g", true), "preco") T.advance(120)
    whisper("!stats", "Rui Costa") T.advance(15)
    local out = T.sentTo("Rui Costa")
    for i, l in ipairs(out) do out[i] = l:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    eq(#out, 5, "titulo, 3 materiais, preco: " .. table.concat(out, " / "))
    ok(out[1]:find("materials:$"), "titulo: " .. out[1])
    for i = 2, 4 do ok(out[i]:find("%d+") and out[i]:find("%[") and not out[i]:find(","), "um material: " .. out[i]) end
    eq(out[5], "My price: 5g.", "preco no fim")
    A.SetPrice(20025, "7g", true) T.advance(120) whisper("!stats", "Rui Costa") T.advance(15)
    eq(T.sentTo("Rui Costa")[10], "My price: 7g.", "preco mudado vale na hora")
    T.advance(120) whisper("!fiery", "Leo Souza") T.advance(15)       -- sem cadastrar nada
    local leo = T.sentTo("Leo Souza") ok(leo[2]:find("^4x .*Small Radiant Shard"), "fiery: " .. table.concat(leo, " / ")) eq(leo[#leo], "No fixed price, tips are up to you.", "sem preco")
    NS.DB().answers.cmdLines = false T.advance(120) whisper("!stats", "Bia Lima") T.advance(15) ok(#T.sentTo("Bia Lima") < 5, "opcao desligada: materiais juntos")
    NS.DB().answers.cmdLines = true
    local text = A.ExportText() ok(text:find("!stats,enchant:20025", 1, true), "exporta") A.ImportText(text, true) local n = 0 for _, c in ipairs(A.Commands()) do if c.id == 20025 then n = n + 1 end end eq(n, 1, "importa de volta")
end

T.done("msgreal")
