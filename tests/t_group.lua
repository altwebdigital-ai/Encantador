-- Grupo: convites, fila, respostas do jogo, botao Convidar, entradas e saidas.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- cliente de mentira (textos em portugues, de proposito) --------------------------
ERR_INVITE_PLAYER_S = "Você convidou %s para o seu grupo."
ERR_ALREADY_IN_GROUP_S = "%s já faz parte de um grupo."
ERR_DECLINE_GROUP_S = "%s recusou seu convite de grupo."
ERR_BAD_PLAYER_NAME_S = "Não foi possível encontrar o jogador \"%s\"."
UNKNOWNOBJECT = "Desconhecido"

local G = { others = {}, raid = false, leader = "player", assistant = false, invites = {}, accepted = 0, hidden = 0 }
local function size() return #G.others > 0 and #G.others + 1 or 0 end
function IsInGroup() return #G.others > 0 end
function IsInRaid() return G.raid end
function GetNumGroupMembers() return size() end
local function nameOf(unit)
    local kind, i = unit:match("^(%a-)(%d+)$")
    i = tonumber(i)
    if kind == "party" and not G.raid then return G.others[i] end
    if kind == "raid" and G.raid then return i == 1 and "Eu Mesmo" or G.others[i - 1] end
end
function UnitIsUnit(a) return G.raid and a == "raid1" end
function GetUnitName(unit) return nameOf(unit) end
function GetRaidRosterInfo(i) return nameOf("raid" .. i) end
function UnitIsGroupLeader(unit) return #G.others > 0 and G.leader == unit end
function UnitIsGroupAssistant() return G.assistant end
C_PartyInfo = {
    InviteUnit = function(n) if G.failInvite then error("x") end G.invites[#G.invites + 1] = n end,
    ConfirmConvertToRaid = function() if G.convert ~= false then C_Timer.After(0.4, function() G.raid = true end) end end,
}
function AcceptGroup() G.accepted = G.accepted + 1 end
function StaticPopup_Hide() G.hidden = G.hidden + 1 end

local NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/Group.lua" })
local Group = NS.Group

-- modulos de mentira ---------------------------------------------------------------
local L = {}
local function note(name, ...) L[name] = L[name] or {} table.insert(L[name], { ... }) end
local function calls(name) return #(L[name] or {}) end
local orders, ignored, working, unavailable = {}, {}, true, {}
local Key = function(n)
    if type(n) ~= "string" then return nil end
    local k = strtrim((n:gsub("%-.*$", ""):gsub("%s+", " "))):lower()
    return k ~= "" and k or nil
end
NS.People = {
    Key = Key, Me = function() return "eu mesmo" end,
    IsMe = function(n) n = Key(n) return n == "eu mesmo" or n == "eu" end,
    Same = function(a, b)
        a, b = Key(a), Key(b)
        if a == b then return true end
        return (not a:find(" ") and b:match("^%S+") == a) or (not b:find(" ") and a:match("^%S+") == b)
    end,
    UnitFull = function(u) return nameOf(u) end,
    Ignored = function(n) return ignored[n] == true end,
}
local function order(name, fields)
    local o = { key = Key(name), name = name, state = "pedido", ids = {}, sure = {}, maybe = {}, asked = {}, items = {}, slots = {},
        openSlots = {}, notice = "" }
    for k, v in pairs(fields or {}) do o[k] = v end
    orders[o.key] = o
    return o
end
NS.Orders = {
    Get = function(k) return orders[k] end,
    Find = function(n) return orders[Key(n)] end,
    Ensure = function(n, s) note("Ensure", n, s) return orders[Key(n)] or order(n) end,
    Start = function(k, why) note("Start", k, why) orders[k].state = "ativo" orders[k].joined = true end,
    Note = function(k, e) note("Note", k, e) end,
    Request = function(info) note("Request", info) return orders[Key(info.name)] or order(info.name, { ids = info.ids }) end,
}
NS.Chat = {
    Working = function() return working end,
    Words = function() return { "inv", "invite" } end,
    Info = function(text, author, source, v) return { key = Key(author), name = author, text = text, ids = v.read.ids } end,
    Specific = function() return { { id = 1, text = "Hi {name}, crusader!", words = { "x" } }, { id = 2, text = "", words = { "y" } } } end,
}
NS.Match = {
    Read = function(t) return { ids = t:find("crusader") and { 1 } or {}, sure = { [1] = true } } end,
    Compile = function(w) return w end,
    Find = function(t, c) return t:find("%f[%w]" .. c .. "%f[%W]") end,
    Normalize = function(t) return " " .. t:lower() .. " " end,
}
NS.Prof = { Count = function() return 2, 2 end, All = function() return {} end, Available = function(id) return not unavailable[id] end, IsFav = function(id) return id == 2 end, Link = function(id) return "L" .. id end }
local city, who = {}, {}
NS.City = {
    Mine = function() return city.mine end, Name = function(t) return "Cidade " .. t end,
    Elsewhere = function(o) return o.towns or (o.zone and o.zone ~= "Orgrimmar" and "uc") or nil end,
    InText = function(t) return t:find(" org ", 1, true) and { org = true } or {} end,
}
local askDone
NS.Who = {
    Result = function(n) return who[Key(n)] end,
    Ask = function(k, fn) note("Ask", k) if G.canAsk then askDone = fn return true end return false, "clique" end,
}
local mute = {}
NS.Msg = { Send = function(key, target, vars, opts) note("Send", key, target, vars, opts) return not mute[key] end }
NS.Mark = { Remind = function() note("Remind") end, Reset = function() note("Reset") end }
NS.Sound = { Play = function(c) note("Sound", c) end }

local svc, estado = NS.DB().svc, NS.Char().estado
local function sent(key)
    local n = 0
    for _, c in ipairs(L.Send or {}) do if c[1] == key then n = n + 1 end end
    return n
end
local function group(...)
    G.others = { ... }
    T.fire("GROUP_ROSTER_UPDATE")
    T.advance(0.3)
end
local function fresh()
    T.advance(700)              -- vence toda trava de tempo
    G.others, G.raid, G.leader, G.assistant, G.invites, G.failInvite = {}, false, "player", false, {}, false
    T.fire("GROUP_ROSTER_UPDATE")
    T.advance(1)
    L, orders, ignored, working, T.printed = {}, {}, {}, true, {}
    who, city, mute, unavailable = {}, {}, {}, {}
end
T.fire("PLAYER_ENTERING_WORLD", true, false)
T.advance(5)

-- 1. convite basico ------------------------------------------------------------------
fresh()
local o = order("Ana Maria", { ids = { 1 } })
eq(select(1, Group.Invite("Ana Maria", "pedido")), true, "convidou")
eq(G.invites[1], "Ana Maria", "nome completo")
eq(o.invitedBy, "addon", "quem convidou")
eq(o.invitedAt, NS.Now(), "quando")
eq(L.Note[1][2].k, "convite", "anotado no pedido")
eq(sent("invite"), 0, "sussurro espera o jogo confirmar")
T.fire("CHAT_MSG_SYSTEM", "Você convidou |Hplayer:Ana Maria|h[Ana Maria]|h para o seu grupo.")
eq(sent("invite"), 1, "confirmado: sussurro")
T.advance(3)
eq(sent("invite"), 1, "um sussurro so")
eq(o.messaged, true, "marcado como avisado")
eq(select(1, Group.Invite("Ana Maria", "pedido")), false, "automatico: nao repete antes de 60 s")
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "botao: depois de 3 s pode")
eq(select(1, Group.Invite("Ana Maria", "botao")), false, "botao: antes de 3 s nao")
T.advance(61)
eq(select(1, Group.Invite("Ana Maria", "pedido")), false, "automatico respeita os 3 minutos")
T.advance(120)
eq(select(1, Group.Invite("Ana Maria", "pedido")), true, "passou o tempo")

fresh()
eq(select(1, Group.Invite("Eu Mesmo", "botao")), false, "nunca eu mesmo")
eq(select(1, Group.Invite("Eu", "botao")), false, "nem so pelo primeiro nome")
eq(select(1, Group.Invite("", "botao")), false, "nome vazio")
eq(select(1, Group.Invite("a|Hx|h", "botao")), false, "nome com codigo")
eq(select(1, Group.Invite(T.SECRET, "botao")), false, "nome secreto")
eq(select(1, Group.Invite(nil, "botao")), false, "sem nome")
estado.pause = true
eq(select(2, Group.Invite("Ana Maria", "pedido")), "convites pausados", "pausa para o automatico")
eq(select(1, Group.Invite("Ana Maria", "palavra")), false, "pausa vale para a palavra")
eq(#G.invites, 0, "nada saiu")
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "clique do jogador passa")
estado.pause = false
working = false
eq(select(1, Group.Invite("Beto Dias", "pedido")), false, "desligado: nada automatico")
working = true
ignored["Beto Dias"] = true
eq(select(1, Group.Invite("Beto Dias", "pedido")), false, "ignorado")

-- sem resposta do jogo em 1,5 s: manda assim mesmo; parcial depois
fresh()
o = order("Ana Maria", { openSlots = { boots = true, ["2h"] = true } })
Group.Invite("Ana Maria", "botao")
T.advance(1.4)
eq(sent("invite"), 0, "ainda esperando")
T.advance(0.3)
eq(sent("invite"), 1, "1,5 s: manda")
eq(L.Send[2][1], "partial", "depois o que falta")
eq(L.Send[2][3].missing, "2h weapon, boots", "pecas em ingles")

-- textos por tipo de pedido
fresh()
order("Ana Maria", { specific = 1 }) order("Beto Dias", { service = "portal", dest = "org" }) order("Caio Luz", { service = "comida" })
Group.Invite("Ana Maria", "botao") T.advance(0.6)
Group.Invite("Beto Dias", "mago") T.advance(0.6)
Group.Invite("Caio Luz", "mago") T.advance(3)
eq(L.Send[1][4].text, "Hi {name}, crusader!", "texto do gatilho")
eq(L.Send[2][1], "magePortal", "portal")
eq(L.Send[2][3].dest, "Orgrimmar", "destino em ingles")
eq(L.Send[3][1], "mageFood", "comida")

-- atraso do sussurro e opcao desligada
fresh()
svc.msgDelay = 4
Group.Invite("Ana Maria", "botao")
T.advance(3)
eq(sent("invite"), 0, "espera o atraso")
T.advance(4)
eq(sent("invite"), 1, "manda depois")
svc.msgDelay, svc.inviteWhisper = 0, false
Group.Invite("Beto Dias", "botao")
T.advance(3)
eq(sent("invite"), 1, "opcao desligada")
svc.inviteWhisper = true

-- respostas do jogo
fresh()
o = order("Ana Maria")
Group.Invite("Ana Maria", "pedido")
T.fire("CHAT_MSG_SYSTEM", "Ana Maria já faz parte de um grupo.")
eq(sent("inviteFail"), 1, "linha em portugues reconhecida")
eq(o.invitedBy, nil, "nao conta como convidado")
eq(o.notice, "já está em grupo", "aviso no pedido")
T.advance(3)
eq(sent("invite"), 0, "sem 'convite enviado'")
Group.Invite("Beto Dias", "botao")
order("Beto Dias")
T.fire("CHAT_MSG_SYSTEM", "Beto recusou seu convite de grupo.")
eq(orders["beto dias"].notice, "recusou o convite", "so o primeiro nome tambem serve")
eq(Group.Free(), 4, "quem recusou devolve a vaga")
T.advance(1)
order("Caio Luz")
Group.Invite("Caio Luz", "botao")
T.fire("CHAT_MSG_SYSTEM", "Não foi possível encontrar o jogador \"Caio Luz\".")
eq(orders["caio luz"].notice, "jogador não encontrado", "nome errado")
T.fire("CHAT_MSG_SYSTEM", T.SECRET)
T.fire("CHAT_MSG_SYSTEM", "Bem-vindo ao jogo (100%).")
T.noErrors("linhas de sistema")

-- dois convidados com o mesmo primeiro nome: a linha curta nao escolhe um
fresh()
order("Beto Dias") order("Beto Lima")
Group.Invite("Beto Dias", "botao") T.advance(0.6) Group.Invite("Beto Lima", "botao")
T.fire("CHAT_MSG_SYSTEM", "Beto recusou seu convite de grupo.")
eq(orders["beto dias"].notice .. orders["beto lima"].notice, "", "ambiguo: nao adivinha")

-- convite feito pela mao, fora do addon
fresh()
o = order("Ana Maria")
T.fire("CHAT_MSG_SYSTEM", "Você convidou Ana Maria para o seu grupo.")
eq(o.invitedBy, "manual", "anota convite manual")
eq(select(1, Group.Invite("Ana Maria", "pedido")), false, "e nao convida de novo")
eq(Group.Free(), 3, "conta como vaga")

-- o jogo recusa a chamada
fresh()
o = order("Ana Maria")
G.failInvite = true
eq(select(1, Group.Invite("Ana Maria", "botao")), false, "erro na chamada")
eq(o.invitedAt, nil, "volta como estava")
G.failInvite = false
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "pode tentar logo")

svc.trimRealm = true
fresh()
Group.Invite("Ana Maria-Outro", "botao")
eq(G.invites[1], "Ana Maria", "tira o reino")
svc.trimRealm = false

-- 2. vagas e fila ----------------------------------------------------------------------
fresh()
G.others = { "Beto Dias" }
for _, n in ipairs({ "A Um", "A Dois", "A Tres" }) do Group.Invite(n, "botao") end
eq(#G.invites, 1, "um de cada vez")
T.advance(0.55)
eq(#G.invites, 2, "meio segundo entre convites")
T.advance(1)
eq(#G.invites, 3, "todos sairam")
eq(Group.Free(), 0, "tres convites pendentes contam")
eq(select(2, Group.Invite("A Quatro", "botao")), "grupo cheio", "sem vaga")
eq(sent("full"), 1, "avisa o cliente")
mute.full = true
Group.Invite("A Cinco", "botao")
ok(T.printed[#T.printed]:find("Grupo cheio", 1, true), "sem sussurro: aviso local")
Group.Invite("A Seis", "pedido")
eq(sent("full"), 2, "quem so postou no canal nao recebe 'grupo cheio'")
T.advance(61)
eq(Group.Free(), 3, "convite sem resposta vence em 60 s")

-- atraso, com o grupo enchendo no meio
fresh()
svc.inviteDelay = 5
eq(select(1, Group.Invite("Ana Maria", "pedido")), true, "agendado")
eq(select(1, Group.Invite("Ana Maria", "pedido")), false, "pedido repetido nao entra duas vezes na fila")
eq(#G.invites, 0, "espera")
G.others = { "B Um", "B Dois", "B Tres", "B Quatro" }
T.advance(6)
eq(#G.invites, 0, "encheu durante a espera: nao convida")
fresh()
Group.Invite("Ana Maria", "pedido")
T.advance(2)
Group.Invite("Ana Maria", "botao")
eq(#G.invites, 1, "o clique passa na frente")
T.advance(10)
eq(#G.invites, 1, "e o agendado nao repete")
fresh()
Group.Invite("Ana Maria", "pedido")
estado.pause = true
NS.Emit("TRABALHO")
T.advance(10)
eq(#G.invites, 0, "pausar limpa a fila")
estado.pause = false
svc.inviteDelay = 0

-- lideranca e limite
fresh()
G.others, G.leader = { "Beto Dias" }, "party1"
eq(select(2, Group.Invite("Ana Maria", "botao")), "você não é o líder", "nao sou lider")
G.assistant = true
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "assistente pode")
fresh()
svc.maxParty = 40
eq(Group.Free(), 4, "acima de 5 so em raide")
G.others, G.raid = { "a b", "c d", "e f", "g h", "i j", "k l" }, true
eq(Group.Free(), 33, "em raide vale o limite")
svc.maxParty = 999
eq(Group.Free(), 33, "limite nunca passa de 40")
svc.maxParty = "abc"
ok(Group.Free() >= 0, "valor estranho nao da erro")
svc.maxParty = 5

-- virar raide
fresh()
svc.maxParty, svc.toRaid = 10, true
G.others = { "a b", "c d", "e f", "g h" }
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "vai virar raide")
eq(#G.invites, 0, "espera virar")
T.advance(1)
eq(#G.invites, 1, "virou: convida")
G.raid, G.convert, G.invites = false, false, {}
T.advance(5)
Group.Invite("Beto Dias", "botao")
T.advance(3)
eq(#G.invites, 0, "nao virou em 2 s: nao convida")
Group.Invite("Beto Dias", "botao")
G.raid = true
T.advance(1)
eq(#G.invites, 1, "a fila nao ficou presa")
G.convert, svc.maxParty, svc.toRaid = nil, 5, false

-- 3. entradas -----------------------------------------------------------------------------
fresh()
o = order("Ana Maria")
Group.Invite("Ana Maria", "pedido")
T.fire("CHAT_MSG_SYSTEM", "Você convidou Ana Maria para o seu grupo.")
group("Ana Maria")
eq(o.state, "ativo", "pedido vira ativo")
eq(sent("welcome"), 1, "boas-vindas")
eq(L.Send[2][2], "GRUPO", "no grupo")
eq(L.Sound[1][1], "entrou", "som")
eq(calls("Remind"), 1, "lembra de marcar")
for _ = 1, 50 do T.fire("GROUP_ROSTER_UPDATE") end
T.advance(2)
eq(sent("welcome"), 1, "boas-vindas uma vez so")
eq(calls("Start"), 1, "um inicio so")
local signals = 0
local fn = NS.Listen("GRUPO", function() signals = signals + 1 end)
for _ = 1, 200 do T.fire("GROUP_ROSTER_UPDATE") end
T.advance(1)
eq(signals, 1, "chuva de eventos vira um sinal")
NS.Unlisten("GRUPO", fn)
eq(select(2, Group.Invite("Ana Maria", "botao")), "já está no seu grupo", "ja no grupo")
ok(Group.Has("Ana") and Group.Has("ana maria"), "acha pelo nome curto")
eq(Group.Members()["ana maria"], "Ana Maria", "membros")
-- saiu e pediu de novo: a trava foi limpa quando entrou
group()
eq(calls("Reset"), 1, "grupo acabou: limpa a marca")
eq(select(1, Group.Invite("Ana Maria", "pedido")), true, "quem ja entrou pode ser convidado de novo")

-- dois ao mesmo tempo
fresh()
Group.Invite("Ana Maria", "botao")
T.advance(0.6)
Group.Invite("Beto Dias", "botao")
group("Ana Maria", "Beto Dias")
eq(sent("welcome"), 2, "cada um recebe o tratamento inteiro")
eq(calls("Start"), 2, "dois pedidos ativos")
eq(L.Ensure[1][2], "grupo", "convidado pelo addon sem pedido: cria")

-- entrou antes de o jogo responder ao convite
fresh()
o = order("Ana Maria")
Group.Invite("Ana Maria", "botao")
group("Ana Maria")
T.fire("CHAT_MSG_SYSTEM", "Você convidou Ana Maria para o seu grupo.")
T.advance(3)
eq(sent("invite"), 0, "ja entrou: sem 'convite enviado'")
eq(o.invitedBy, "addon", "linha atrasada nao vira convite manual")
eq(Group.Free(), 3, "nem ocupa vaga")

-- saiu antes de entrar de verdade (lider atrasado)
fresh()
G.leader = nil
group("Ana Maria")
T.advance(2)
group()
G.leader = "player"
T.advance(12)
eq(calls("Start") + sent("welcome"), 0, "saiu antes de eu ser lider: nada")
T.noErrors("eventos fora de ordem")

-- lider atrasado 5 s; outro lider; nunca lider
fresh()
G.leader = nil
Group.Invite("Ana Maria", "botao")
group("Ana Maria")
T.advance(4.5)
eq(sent("welcome"), 0, "ainda sem lider")
G.leader = "player"
T.advance(1)
eq(sent("welcome"), 1, "lider 5 s depois: atende")
fresh()
G.leader = "party1"
group("Ana Maria")
G.leader = "player"
T.advance(12)
eq(sent("welcome"), 0, "grupo de outro lider: nada")

-- entrada manual
fresh()
svc.welcomeManual = false
group("Ana Maria")
eq(calls("Ensure"), 1, "manual: cria pedido")
eq(sent("welcome"), 0, "sem boas-vindas a quem eu convidei na mao")
svc.welcomeManual, svc.orderOnJoin = true, false
group("Ana Maria", "Beto Dias")
eq(calls("Ensure"), 1, "opcao desligada: nao cria")
svc.orderOnJoin, svc.delayOrder = true, true
group("Ana Maria", "Beto Dias", "Caio Luz")
eq(calls("Ensure"), 1, "pergunta antes")
T.answer(true)
eq(calls("Ensure"), 2, "sim: cria")
svc.delayOrder = false
fresh()
working = false
group("Ana Maria")
eq(calls("Ensure") + calls("Sound") + sent("welcome"), 0, "desligado: nada")

-- boas-vindas por sussurro com ajuda
fresh()
svc.welcomeWhisper, svc.welcomeHelp = true, true
NS.DB().answers = { cmds = true }
group("Ana Maria")
eq(L.Send[1][2].name, "Ana Maria", "sussurro")
eq(L.Send[2][1], "cmdHelp", "ajuda dos comandos")
svc.welcomeWhisper, svc.welcomeHelp = false, false

-- nome que demora a chegar
fresh()
group("Desconhecido")
eq(sent("welcome"), 0, "sem nome ainda")
G.others = { "Ana Maria" }
T.advance(0.8)
eq(sent("welcome"), 1, "nome chegou: atende")
fresh()
group("Desconhecido")
T.advance(20)
eq(sent("welcome"), 0, "nome nunca veio: desiste")
T.noErrors("nome desconhecido")

-- /reload com grupo formado
fresh()
G.others = { "Ana Maria" }
T.fire("PLAYER_ENTERING_WORLD", false, true)
T.advance(2)
T.fire("GROUP_ROSTER_UPDATE")
T.advance(5)
eq(sent("welcome") + calls("Start"), 0, "quem ja estava no grupo nao 'entrou'")

-- 4. palavra de convite --------------------------------------------------------------------
fresh()
local handled = Group.OnInviteWord("Ana Maria", "inv crusader pls")
eq(handled, true, "palavra reconhecida")
eq(#G.invites, 1, "um convite")
eq(L.Request[1][1].ids[1], 1, "leu o encantamento")
Group.Invite("Ana Maria", "pedido") Group.Invite("Ana Maria", "pergunta")
T.advance(3)
eq(#G.invites, 1, "outra regra na mesma mensagem nao convida de novo")
eq(sent("invite"), 0, "sem sussurro de convite para a palavra")
for _, t in ipairs({ "no inv", "dont inv me", "don't invite", "don\226\128\153t inv", "stop inv", "didn't inv", "invisible",
    "inv " .. ("x"):rep(40), "", "!inv" }) do
    eq(Group.InviteWord("Beto Dias", t), false, "nao convida: " .. t)
end
ok(Group.InviteWord("Beto Dias", "INV"), "maiuscula")
ok(Group.InviteWord("Beto Dias", "inv" .. (" aí"):rep(12)), "39 letras contam letras, nao bytes")
for _, t in ipairs({ "inv", "Inv!", "inv?", "inv me", "inv pls", "inv plz", "invite please", "can i get inv", "can i get an invite?", "could you inv me",
    "can u inv", "hi, inv please", "hey can i have an inv pls", "inv inv inv", "invite crusader", "inv crusader pls", "inv for crusader on my sword",
    "need inv", "yes inv me now", "ok im ready, inv", "inv to group pls", "me da inv", "pode me dar inv?", "manda inv por favor", "oi, inv pfv" }) do
    eq(Group.InviteWord("Beto Dias", t), true, "convida: " .. t)
end
for _, t in ipairs({ "invite sent!", "sent you an invite", "ty for the inv", "thanks for the invite earlier", "thx for inv", "did you get my invite?",
    "sorry wrong inv", "didnt mean to inv you", "i cant inv you, make room", "who sent the inv", "Hi Azr, invite sent for a portal", "ill inv you to guild",
    "I'll inv you", "invite me to your guild?", "guild inv?", "my inv expired", "got your inv", "i can inv you", "i can inv", "i will inv", "can i inv you",
    "you have an invite", "inv me to the raid", "inv for strat?", "inv u for crusader", "ty for the inv, crusader works great", "crusader done, inv sent",
    "accept my invite", "why did you inv me", "obrigado pelo inv", "valeu pelo inv", "desculpa, inv errado", "vou te mandar inv", "te mandei inv",
    "inv da guilda?", "nao consigo te dar inv", "não precisa de inv", "inv enviado" }) do
    eq(Group.InviteWord("Beto Dias", t), false, "nao convida: " .. t)
end
svc.invWord = false
eq(Group.OnInviteWord("Beto Dias", "inv"), false, "opcao desligada")
svc.invWord = true
estado.pause = true
eq(Group.OnInviteWord("Beto Dias", "inv"), false, "pausado")
estado.pause = false
ignored["Beto Dias"] = true
eq(Group.OnInviteWord("Beto Dias", "inv"), false, "ignorado")
eq(Group.OnInviteWord(T.SECRET, T.SECRET), false, "secreto")
fresh()
svc.bypassMax = true
G.others, G.raid = { "a b", "c d", "e f", "g h", "i j" }, true
Group.OnInviteWord("Ana Maria", "inv")
eq(#G.invites, 1, "bypassMax vale para a palavra")
svc.bypassMax = false

-- 5. botao Convidar ------------------------------------------------------------------------
fresh()
eq(Group.Push("ninguem"), "recusado", "sem pedido")
o = order("Ana Maria", { slots = { boots = true } })
eq(Group.Push(o.key), "aviso", "primeiro clique: avisa que nao tem encantamento")
eq(#G.invites, 0, "sem convite")
eq(Group.Push(o.key), "convidado", "segundo clique: convida")
o = order("Teste", { test = true })
eq(Group.Push(o.key), "recusado", "pedido de teste nunca convida")

fresh()
city.mine, svc.cityCheck, svc.minLevelOn = "org", true, true
o = order("Ana Maria", { ids = { 1 }, level = 12 })
eq(Group.Push(o.key), "aviso", "nivel baixo")
ok(o.levelOk, "marcado")
eq(Group.Push(o.key), "aviso", "sem busca possivel: avisa")
eq(o.checkFailed, true, "busca falhou")
eq(Group.Push(o.key), "convidado", "terceiro clique convida")

fresh()
city.mine = "org"
o = order("Beto Dias", { ids = { 1 } })
ok(Group.NeedsCheck(o.key), "precisa de /who")
G.canAsk = true
eq(Group.Push(o.key), "verificando", "busca em andamento")
who["beto dias"] = { zone = "Undercity", level = 60, t = NS.Now() }
o.zone = "Undercity"
askDone(who["beto dias"])
eq(#G.invites, 0, "esta em outra cidade")
eq(sent("otherCity"), 1, "avisa o cliente")
eq(Group.Push(o.key), "recusado", "continua recusado")
eq(sent("otherCity"), 1, "sem repetir o aviso em 15 min")
o = order("Caio Luz", { ids = { 1 } })
Group.Push(o.key)
who["caio luz"] = { zone = "Orgrimmar", level = 60, t = NS.Now() }
askDone(who["caio luz"])
eq(G.invites[1], "Caio Luz", "mesma cidade: convida sozinho")
o = order("Dora Reis", { ids = { 1 } })
Group.Push(o.key)
askDone(nil)
eq(#G.invites, 1, "nao achou: nao convida")
eq(Group.Push(order("Eva Paz", { channel = "chSay", levelOk = true }).key), "convidado", "falou perto: sem busca")
eq(Group.NeedsCheck(order("Fabio Sol", { text = "lf ench org", levelOk = true }).key), false, "disse a minha cidade")
G.canAsk, svc.cityCheck, svc.minLevelOn = false, false, false

-- 6. convite automatico ----------------------------------------------------------------------
fresh()
local function verdict(read, extra)
    local v = { kind = "pedido", author = "Ana Maria", read = read }
    for k, x in pairs(extra or {}) do v[k] = x end
    return v
end
local sure = { ids = { 1 }, sure = { [1] = true } }
eq(select(2, Group.AutoCheck(verdict(sure))), "convite automático desligado", "desligado por padrao")
Group.SetAuto(true)
ok(Group.AutoCheck(verdict(sure)), "pedido certo")
eq(#G.invites, 0, "so responde, nao convida")
eq(Group.AutoCheck(verdict(sure, { test = true })), false, "teste nao")
eq(Group.AutoCheck(verdict({ ids = {}, maybe = { 1, 2 } })), false, "incerto precisa do botao")
eq(Group.AutoCheck(verdict({ ids = { 1 }, sure = {} })), false, "nenhum certo")
eq(Group.AutoCheck(verdict({ ids = {} })), false, "geral nao")
svc.autoGeneral = true
ok(Group.AutoCheck(verdict({ ids = {} })), "geral com a opcao")
svc.favOnly = true
eq(Group.AutoCheck(verdict({ ids = {} })), false, "geral nao e favorito")
eq(Group.AutoCheck(verdict(sure)), false, "nao favorito")
ok(Group.AutoCheck(verdict({ ids = { 1, 2 }, sure = { [1] = true } })), "um favorito basta")
svc.autoGeneral, svc.favOnly = false, false
unavailable[1] = true
eq(Group.AutoCheck(verdict(sure)), false, "indisponivel")
unavailable = {}
eq(Group.AutoCheck(verdict({ ids = { 1 }, sure = { [1] = true }, isOffer = true })), false, "oferta")
svc.skipCities = true
eq(Group.AutoCheck(verdict({ ids = { 1 }, sure = { [1] = true }, towns = "uc" })), false, "outra cidade")
svc.skipCities = false
working = false
eq(Group.AutoCheck(verdict(sure)), false, "atendimento desligado")
working = true
G.others = { "Ana Maria" }
eq(Group.AutoCheck(verdict(sure)), false, "ja no grupo")
G.others = {}
Group.Invite("Ana Maria", "pedido")
eq(Group.AutoCheck(verdict(sure)), false, "acabou de ser convidado")
eq(Group.AutoCheck(nil), false, "sem veredito")
Group.SetAuto(false)
fresh()
eq(Group.AutoCheck(verdict({}, { kind = "mago", mage = { service = "portal", dest = "org" } })), false, "portal sem opcao")
NS.Char().mage = { autoPortal = true }
ok(Group.AutoCheck(verdict({}, { kind = "mago", mage = { service = "portal", dest = "org" } })), "autoPortal")
eq(Group.AutoCheck(verdict({}, { kind = "mago", mage = { service = "portal" } })), false, "portal sem destino nunca")

-- addon antigo ligado junto: nada sai sozinho, o clique continua
fresh()
Group.SetAuto(true)
local old
C_AddOns = { IsAddOnLoaded = function(n) return n == old end }
for _, name in ipairs({ "Enchanting4Ever", "ProEnchanters" }) do
    old = name
    local can, why = Group.AutoCheck(verdict(sure))
    eq(can, false, name .. ": sem convite automatico") ok(why:find(name, 1, true), "o motivo diz qual addon")
    for _, w in ipairs({ "pedido", "palavra", "pergunta", "mago" }) do eq(select(1, Group.Invite("Ana Maria", w)), false, name .. ": " .. w) end
    eq(Group.InviteWord("Ana Maria", "inv"), false, "palavra de convite segurada") eq(Group.OnInviteWord("Ana Maria", "inv"), false, "e nao cria nada")
end
eq(#G.invites, 0, "nada saiu")
eq(select(1, Group.Invite("Ana Maria", "botao")), true, "o clique passa")
T.advance(1)
eq(select(1, Group.Invite("Beto Dias", "menu")), true, "o menu passa")
eq(#G.invites, 2, "os dois sairam")
-- ligado depois de o convite entrar na fila
old, svc.inviteDelay = nil, 5
eq(select(1, Group.Invite("Caio Luz", "pedido")), true, "sem addon antigo: agenda")
old = "ProEnchanters"
T.advance(6)
eq(#G.invites, 2, "confere de novo na hora de sair")
old, svc.inviteDelay = "DisenchanterPlus", 0
ok(Group.InviteWord("Dora Reis", "inv"), "o de desencantar nao atrapalha")
C_AddOns = nil
Group.SetAuto(false)

-- 7. chaves que se excluem ------------------------------------------------------------------
local works = 0
NS.Listen("TRABALHO", function() works = works + 1 end)
Group.SetCityCheck(true)
eq(svc.cityCheck, true, "cidade ligada")
Group.SetAuto(true)
ok(estado.autoInvite and not svc.cityCheck, "ligar um desliga o outro")
eq(works, 1, "sinal TRABALHO")
Group.SetCityCheck(true)
ok(svc.cityCheck and not estado.autoInvite, "e o contrario")
Group.SetCityCheck(false)

-- 8. aceitar convite ---------------------------------------------------------------------------
fresh()
T.fire("PARTY_INVITE_REQUEST", "Ana Maria")
eq(G.accepted, 0, "desligado por padrao")
svc.accept = true
T.fire("PARTY_INVITE_REQUEST", "Ana Maria")
eq(G.accepted, 0, "so de cliente")
order("Ana Maria")
T.fire("PARTY_INVITE_REQUEST", "Ana Maria")
eq(G.accepted, 1, "cliente: aceita")
ok(G.hidden > 0, "fecha a caixa")
T.fire("PARTY_INVITE_REQUEST", T.SECRET)
svc.acceptOnly = false
ignored["Chato Silva"] = true
T.fire("PARTY_INVITE_REQUEST", "Chato Silva")
eq(G.accepted, 1, "secreto e ignorado nao")
svc.accept = false

-- 9. formatos do cliente --------------------------------------------------------------------------
local a = Group.MatchFormat("Orc 60 Ana", "%2$s %3$d %1$s")
ok(a[1] == "Ana" and a[2] == "Orc" and a[3] == "60", "ordem trocada")
eq(Group.MatchFormat("3 players total", "%d |4player:players; total")[1], "3", "plural")
eq(Group.MatchFormat("x", nil), nil, "formato ausente")

-- 10. banco corrompido -------------------------------------------------------------------------------
fresh()
NS.Char().estado.autoInvite = "sim"
NS.DB().svc.reinvite, NS.DB().svc.inviteDelay = "x", {}
order("Ana Maria", { invitedAt = "ontem", openSlots = 5, slots = "x", ids = 7, items = false })
EncantadorCharDB.estado.autoInvite = nil
Group.Push("ana maria")
T.advance(20)
EncantadorDB, EncantadorCharDB = nil, nil
ok(Group.Free() >= 0, "banco zerado")

-- 11. "nao tenho encantamento para isso", com Prof e Match de verdade -------------------------------------
C_Spell = { GetSpellDescription = function() return "" end, GetSpellName = function() end, RequestLoadSpellData = function() end }
local MATS = { { 10940, 5 } }
local CAT = { [7009] = { name = "Enchant Weapon - Lifestealing", en = "Enchant Weapon - Lifestealing", locale = "enUS", reagents = MATS } }
local function real(recipes)
    G.others, G.invites = {}, {}
    EncantadorDB, EncantadorCharDB = { catalogo = { recipes = CAT } }, { prof = { recipes = recipes } }
    local ns = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua",
        "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Group.lua" })
    ns.Orders = { Get = function(k) return orders[k] end, Find = function(n) return orders[ns.People.Key(n)] end }
    T.advance(5)
    local n = 0
    return function(text)
        n = n + 1
        local read = ns.Match.Read(text)
        local o = order("Cliente " .. string.char(96 + n), { ids = read.ids, sure = read.sure, maybe = read.maybe,
            unlearned = read.unlearned, slots = read.slots, text = text })
        local first = ns.Group.Push(o.key)
        if first == "aviso" then eq(ns.Group.Push(o.key), "convidado", "segundo clique convida: " .. text) end
        T.advance(130)
        return first
    end
end
local push = real({
    [7002] = { name = "Enchant Weapon - Crusader", reagents = MATS },
    [7005] = { name = "Enchant Boots - Minor Speed", reagents = MATS },
})
eq(push("wtb enchant boots"), "convidado", "peca que eu sei: sem aviso")
eq(push("wtb enchant cloak"), "aviso", "peca que eu nao sei: avisa")
eq(push("wtb enchant boots and cloak"), "convidado", "sei uma das pecas")
eq(push("wtb enchant 2h"), "convidado", "duas maos aceita encantamento de arma")
eq(push("lf ench crusader"), "convidado", "encantamento que eu sei")
eq(push("lf ench weapon lifestealing"), "aviso", "encantamento que eu nao sei, mesmo sabendo outros de arma")
eq(push("lf ench lifestealing"), "aviso", "idem sem dizer a peca")
eq(push("lf enchanter"), "convidado", "pedido geral")
eq(Group.Push(order("Zeca Rio", { service = "portal", unlearned = { 7009 } }).key), "convidado", "pedido de mago nao passa por aqui")
push = real({})
eq(push("wtb enchant boots"), "convidado", "receitas nunca lidas: nao afirma nada")
eq(push("lf ench lifestealing"), "convidado", "nem do encantamento pelo nome")

T.done("t_group")
