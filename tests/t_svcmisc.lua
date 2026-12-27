-- Who, Mage, Mark, Menu e Highlight.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- cliente de mentira ------------------------------------------------------------------
WHO_LIST_FORMAT = "|Hplayer:%s|h[%s]|h: Nível %d %s %s - %s"
WHO_LIST_GUILD_FORMAT = "|Hplayer:%s|h[%s]|h: Nível %d %s %s <%s> - %s"
WHO_NUM_RESULTS = "%d |4jogador:jogadores; no total"
local G = { size = 0, raid = false, class = "MAGE", spells = {}, whoUi = nil, sent = {}, filters = {}, menus = {}, inside = false }
C_FriendList = {
    SetWhoToUi = function(v) G.whoUi = v end,
    SendWho = function(q) G.sent[#G.sent + 1] = q end,
    GetNumWhoResults = function() return #(G.list or {}) end,
    GetWhoInfo = function(i) return G.list[i] end,
}
local friends = CreateFrame("Frame", "FriendsFrame")
friends:RegisterEvent("WHO_LIST_UPDATE")
function GetFramesRegisteredForEvent(e)
    local out = {}
    for _, f in ipairs(T.frames) do if rawget(f, "_events") and f._events[e] then out[#out + 1] = f end end
    return unpack(out)
end
function ChatFrame_AddMessageEventFilter(e, fn) G.filters[e] = G.filters[e] or {} table.insert(G.filters[e], fn) end
function IsPlayerSpell(id) return G.spells[id] == true end
function UnitClass() return "Mago", G.class end
function GetNumGroupMembers() return G.size end
function IsInGroup() return G.size > 0 end
function IsInRaid() return G.raid end
function UnitExists(u) local i = tonumber(u:match("^party(%d)$")) return i ~= nil and i < G.size end
function IsInInstance() return G.inside end
function UnitIsPlayer(u) return u ~= "npc" end
function GetRealmName() return "Forever" end
Menu = { ModifyMenu = function(tag, fn)
    if tag == "MENU_UNIT_RAID" then error("etiqueta desconhecida") end
    G.menus[tag] = fn
end }

local NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/Chat.lua", "Svc/Group.lua", "Svc/Who.lua", "Svc/Mage.lua",
    "Svc/Mark.lua", "Svc/Menu.lua", "Svc/Highlight.lua" })
local Who, Mage, Mark, Highlight = NS.Who, NS.Mage, NS.Mark, NS.Highlight

local L, orders, ignored = {}, {}, {}
local function note(name, ...) L[name] = L[name] or {} table.insert(L[name], { ... }) end
local function calls(name) return #(L[name] or {}) end
local function Key(n)
    if type(n) ~= "string" then return nil end
    local k = strtrim((n:gsub("%-.*$", ""):gsub("%s+", " "))):lower()
    return k ~= "" and k or nil
end
NS.People = {
    Key = Key, Me = function() return "eu mesmo" end, Same = function(a, b) return Key(a) == Key(b) end,
    UnitFull = function(u) return u == "target" and "Ana Maria" or nil end,
    Ignored = function(n) return ignored[Key(n)] == true end,
    Ignore = function(n) ignored[Key(n)] = true end, Unignore = function(n) ignored[Key(n)] = nil end,
}
NS.Orders = {
    Get = function(k) return orders[k] end, Find = function(n) return orders[Key(n)] end,
    Ensure = function(n) local k = Key(n) orders[k] = orders[k] or { key = k, name = n, state = "pedido" } return orders[k] end,
    Select = function(k) note("Select", k) end,
}
NS.Msg = { Send = function(...) note("Send", ...) return true end }
local realNeeds, realHas, realPush = NS.Group.NeedsCheck, NS.Group.Has, NS.Group.Push

-- 1. Who ----------------------------------------------------------------------------------
local function filtered(text)
    for _, fn in ipairs(G.filters.CHAT_MSG_SYSTEM or {}) do if fn(nil, "CHAT_MSG_SYSTEM", text) then return true end end
    return false
end
local function line(name, level, zone, guild)
    return ("|Hplayer:%s|h[%s]|h: Nível %d Orc Guerreiro %s- %s"):format(name, name, level, guild and ("<" .. guild .. "> ") or "", zone)
end
local need, pushed = true, 0
NS.Group.NeedsCheck = function() return need end
orders["ana maria"] = { key = "ana maria", name = "Ana Maria", state = "pedido", notice = "" }
local result = "nada"
local button = CreateFrame("Button", nil, UIParent)
local rect = { 100, 200, 80, 20 }
rawset(button, "GetRect", function() return unpack(rect) end)
button:SetScript("OnClick", function() pushed = pushed + 1 result = Who.Ask("ana maria", function(r) result = r end) end)
Who.Cover(button, function() return "ana maria" end)
local function hover() button._scripts.OnEnter(button) end
local function press(c) c._scripts.PreClick(c, "LeftButton", true) c._scripts.PostClick(c, "LeftButton", true)
    c._scripts.PreClick(c, "LeftButton", false) c._scripts.PostClick(c, "LeftButton", false) end

T.combat = true
hover()
eq(EncantadorWhoButton, nil, "em combate o botao seguro nem nasce")
T.combat = false
need = false
hover()
eq(EncantadorWhoButton, nil, "sem precisar de busca: nada por cima")
eq(select(1, Who.Ask("ana maria")), false, "sem clique seguro nao ha busca")
need = true
hover()
local cover = EncantadorWhoButton
ok(cover and cover:IsShown(), "botao seguro por cima")
eq(cover._parent, UIParent, "filho da tela, nunca do botao")
press(cover)
eq(cover:GetAttribute("macrotext"), "/who n-\"Ana Maria\"", "macro")
eq(pushed, 1, "a acao do botao roda uma vez por clique")
eq(cover:IsShown(), false, "some depois do clique")
ok(Who.Busy(), "busca em andamento")
eq(G.whoUi, false, "resposta vai pro chat")
eq(friends:IsEventRegistered("WHO_LIST_UPDATE"), false, "janela de amigos nao abre")
ok(NS.eventFrame:IsEventRegistered("WHO_LIST_UPDATE"), "o nosso quadro continua ouvindo")
-- resposta de outra busca
T.fire("CHAT_MSG_SYSTEM", line("Beto Dias", 10, "Durotar"))
eq(filtered(line("Beto Dias", 10, "Durotar")), false, "linha alheia aparece")
ok(Who.Busy(), "continua esperando")
T.fire("CHAT_MSG_SYSTEM", T.SECRET)
ok(filtered(line("Ana Maria", 42, "Orgrimmar", "Minha Guilda")), "nossa linha some do chat")
T.fire("CHAT_MSG_SYSTEM", line("Ana Maria", 42, "Orgrimmar", "Minha Guilda"))
eq(result.zone, "Orgrimmar", "zona com guilda")
eq(result.level, 42, "nivel")
eq(orders["ana maria"].zone, "Orgrimmar", "pedido atualizado")
eq(Who.Busy(), false, "acabou")
T.advance(0.6)
ok(friends:IsEventRegistered("WHO_LIST_UPDATE"), "janela de amigos volta a ouvir")
eq(filtered("Oi"), false, "outras linhas passam")
eq(Who.Result("Ana Maria-Forever").level, 42, "guardada")
T.advance(901)
eq(Who.Result("Ana Maria"), nil, "vence em 15 min")

-- sem guilda; total zero; estouro do tempo; bloqueio
hover() press(cover)
T.fire("CHAT_MSG_SYSTEM", line("Ana Maria", 43, "Durotar"))
eq(result.zone, "Durotar", "zona sem guilda")
T.advance(901)
hover() press(cover)
T.fire("CHAT_MSG_SYSTEM", "0 jogadores no total")
eq(result, nil, "zero resultados: nao achou")
eq(orders["ana maria"].checkFailed, true, "anotado no pedido")
T.advance(1)
hover()
eq(cover:IsShown(), false, "5 s entre buscas")
eq(select(1, Who.Ask("ana maria")), false, "e a pergunta e recusada")
rawset(button, "IsMouseOver", function() return true end)
T.advance(5)
ok(cover:IsShown(), "acabou o intervalo com o mouse em cima: volta")
press(cover)
result = "nada"
T.advance(3.2)
eq(result, nil, "3 s sem resposta")
T.advance(0.6)
ok(friends:IsEventRegistered("WHO_LIST_UPDATE"), "ouvintes devolvidos depois do estouro")
T.advance(6)
cover:Hide() hover() press(cover)
T.fire("ADDON_ACTION_BLOCKED", "Encantador", "x")
eq(Who.Busy(), false, "acao bloqueada encerra")
T.advance(6)
cover:Hide() hover() press(cover)
G.list = { { fullName = "Outro Nome", level = 1, area = "x" }, { fullName = "Ana Maria", level = 60, area = "Orgrimmar" } }
T.fire("WHO_LIST_UPDATE")
eq(result.level, 60, "resposta pela lista")

-- some quando deve
T.advance(901)
rawset(button, "IsMouseOver", nil)
hover()
ok(cover:IsShown(), "de novo por cima")
T.fire("PLAYER_REGEN_DISABLED")
eq(cover:IsShown(), false, "combate esconde")
hover()
rect = { 300, 200, 80, 20 }
T.advance(0.2)
eq(cover:IsShown(), false, "botao andou: some")
hover()
button:Hide()
eq(cover:IsShown(), false, "botao sumiu: some")
button:Show()
hover()
cover._scripts.PreClick(cover, "LeftButton", true)
cover._scripts.OnLeave(cover)
orders["ana maria"].checkFailed = false
T.advance(4)
eq(orders["ana maria"].checkFailed, false, "apertou e soltou fora: nao marca falha")
T.advance(6)
T.printed = {}
NS.RunSlash("quem Ana\"Maria")
eq(G.sent[1], "n-\"AnaMaria\"", "nome limpo na busca digitada")
T.advance(4)
ok(#T.printed == 1, "resposta do comando")
NS.RunSlash("quem")
T.noErrors("who")
NS.Group.NeedsCheck = realNeeds

-- 2. Mage -----------------------------------------------------------------------------------
G.spells = { [11417] = true, [11416] = true, [5504] = true, [10139] = true }
local r = Mage.Read("lf port to if")
ok(r.service == "portal" and r.dest == "if" and r.offered, "if ao lado de to")
r = Mage.Read("lf port if possible")
ok(r.service == "portal" and r.dest == nil and r.offered, "'if possible' nao e Ironforge")
eq(Mage.Read("WTB water").dishes[1], "agua", "agua")
eq(Mage.Read("wtb bread pls").offered, false, "nao sei fazer comida")
eq(Mage.Read("free portals org"), nil, "oferta")
eq(Mage.Read("lf portal darnassus").offered, false, "portal que nao sei")
eq(Mage.Read("need portal uc or org").dest, "org", "primeiro que eu atendo")
eq(Mage.Read("portal"), nil, "sem pedir")
eq(Mage.Read("anyone selling water"), nil, "vendedor")
eq(Mage.Read(T.SECRET), nil, "secreto")
eq(Mage.Read(nil), nil, "nil")
eq(#Mage.Dests(), 6, "seis portais")
eq(Mage.Dishes()[1].spellID, 10139, "maior graduacao")
ok(Mage.SetDest("org", false), "desliga destino")
eq(Mage.Read("lf portal org").offered, false, "desligado nao e oferecido")
Mage.SetDest("org", true)
eq(Mage.SetDest("lua", false), false, "destino desconhecido")
Mage.SetDish("agua", false)
eq(Mage.Read("wtb water").offered, false, "agua desligada")
Mage.SetDish("agua", true)
eq(Mage.ItemText({ "agua" }), "water", "texto pro cliente")
eq(Mage.ItemText({ "agua", "comida" }), "food and water", "os dois")
NS.RunSlash("testemago lf port to if")
NS.Char().mage.on = false
eq(Mage.Read("lf port to if"), nil, "opcao desligada")
NS.Char().mage.on = true
G.class = "WARRIOR"
eq(Mage.Read("lf port to if"), nil, "guerreiro")
eq(#Mage.Dests(), 0, "guerreiro nao tem portal")
G.class = "MAGE"
T.noErrors("mago")

-- 3. Mark -------------------------------------------------------------------------------------
local mark = NS.DB().mark
local b = Mark.Button(UIParent)
eq(b._name, "EncantadorMarkButton", "nome do botao")
ok(Mark.Button(UIParent) == b, "um so")
local function click(f, mouse)
    f._scripts.PreClick(f, mouse or "LeftButton", true) f._scripts.PostClick(f, mouse or "LeftButton", true)
    f._scripts.PreClick(f, mouse or "LeftButton", false) f._scripts.PostClick(f, mouse or "LeftButton", false)
end
click(b)
eq(b:GetAttribute("macrotext"), "", "icone 0: macro vazia")
eq(Mark.State(), "desligada", "desligada")
mark.icon, G.size = 2, 4
click(b)
eq(b:GetAttribute("macrotext"), "/tm [@player] 0\n/tm [@player] 2\n/tm [@party1] 0\n/tm [@party1] 1\n/tm [@party2] 0\n/tm [@party2] 3\n/tm [@party3] 0\n/tm [@party3] 4",
    "tres clientes, icones diferentes, pulando o meu")
eq(Mark.State(), "ligada", "ligada")
T.combat = true
mark.icon = 5
click(b)
ok(b:GetAttribute("macrotext"):find("@player] 2", 1, true), "em combate a macro nao muda")
T.combat = false
mark.icon = 2
G.size = 5
NS.Emit("GRUPO")
eq(Mark.State(), "refazer", "grupo mudou: refazer")
G.raid = true
click(b)
eq(b:GetAttribute("macrotext"), "/tm [@player] 0\n/tm [@player] 2", "em raide so eu")
G.raid = false
local c = Mark.ClearButton(UIParent)
click(c)
ok(c:GetAttribute("macrotext"):find("^/tm %[@player%] 0\n/tm %[@party1%] 0"), "limpar usa 0")
eq(Mark.State(), "desligada", "limpou")
T.combat = true
ok(Mark.Remind(), "lembrete aceito")
eq(EncantadorMarkFloat, nil, "espera o combate acabar")
T.combat = false
T.fire("PLAYER_REGEN_ENABLED")
local float = EncantadorMarkFloat
ok(float and float:IsShown(), "botao flutuante aparece")
float._scripts.OnDragStart(float) float._scripts.OnDragStop(float)
click(float, "RightButton")
ok(float:IsShown(), "arrastar nao esconde")
eq(mark.pos.x, 500, "posicao salva")
T.advance(0.1)
click(float, "RightButton")
eq(float:IsShown(), false, "direito esconde")
Mark.Remind()
click(float)
eq(float:IsShown(), false, "marcou: some")
eq(Mark.State(), "ligada", "o flutuante tambem marca")
Mark.Reset()
eq(Mark.State(), "desligada", "grupo acabou")
mark.icon, mark.pos = "x", { x = "a" }
eq(Mark.Remind(), false, "icone invalido vale 0")
mark.icon = 99
eq(Mark.State(), "desligada", "fora da faixa")
T.noErrors("marca")

-- 4. Menu ---------------------------------------------------------------------------------------
local function open(tag, context)
    local list = {}
    local root = { CreateDivider = function() end, CreateTitle = function(_, t) list.title = t end,
        CreateButton = function(_, t, fn) list[#list + 1] = t list[t] = fn end }
    G.menus[tag](nil, root, context)
    return list
end
ok(G.menus.MENU_UNIT_PLAYER and G.menus.MENU_CHAT_ROSTER, "instalado")
eq(G.menus.MENU_UNIT_RAID, nil, "etiqueta desconhecida pulada sem erro")
eq(#open("MENU_UNIT_PLAYER", { name = T.SECRET }), 0, "nome secreto: nada")
eq(#open("MENU_UNIT_PLAYER", { name = "Ana", unit = T.SECRET }), 0, "unidade secreta: nada")
eq(#open("MENU_UNIT_PLAYER", {}), 0, "sem nome: nada")
eq(#open("MENU_UNIT_PLAYER", nil), 0, "sem contexto: nada")
eq(#open("MENU_UNIT_NAMEPLATE", { name = "Guarda", unit = "npc" }), 0, "NPC: nada")
eq(#open("MENU_UNIT_SELF", { name = "Eu", surname = "Mesmo" }), 0, "eu sem grupo: nada")
orders = {}
local pushedKey
NS.Group.Has = function() return false end
NS.Group.Push = function(k) pushedKey = k return "aviso", "motivo" end
local m = open("MENU_UNIT_TARGET", { name = "Ana", unit = "target" })
eq(m.title, "Encantador", "titulo")
eq(#m, 4, "quatro entradas sem pedido aberto")
m["Convidar cliente"]()
eq(pushedKey, "ana maria", "nome completo pela unidade")
m = open("MENU_UNIT_FRIEND", { name = "Beto", surname = "Dias", server = "Longe" })
m["Criar / abrir pedido"]()
eq(orders["beto dias"].name, "Beto Dias-Longe", "sobrenome e servidor")
eq(L.Select[1][1], "beto dias", "selecionado")
m = open("MENU_UNIT_FRIEND", { name = "Beto Dias", server = "Forever" })
ok(m["Focar"] ~= nil, "focar quando ja tem pedido")
m["Ignorar pedidos"]()
ok(open("MENU_UNIT_FRIEND", { name = "Beto Dias" })["Parar de ignorar"], "vira parar de ignorar")
m["Enviar meu livro"]()
eq(L.Send[1][1], "book", "livro")
NS.Group.Has = function() return true end
eq(open("MENU_UNIT_PARTY", { name = "Beto Dias" })["Convidar cliente"], nil, "ja no grupo: sem convidar")
NS.DB().menu.on = false
eq(#open("MENU_UNIT_FRIEND", { name = "Beto Dias" }), 0, "opcao desligada")
T.printed = {}
NS.Emit("OPCAO", "menu", "on")
ok(T.printed[1]:find("/reload", 1, true), "avisa do reload")
NS.DB().menu.on = true
eq(NS.Menu.Gamepad(), false, "sem controle")
C_CVar = { GetCVar = function() return "1" end }
eq(NS.Menu.Gamepad(), true, "controle pelo CVar")
InputUtil = { IsGamepadUIEnabled = function() return false end }
eq(NS.Menu.Gamepad(), false, "a funcao do jogo manda")
NS.Group.Has, NS.Group.Push = realHas, realPush
T.noErrors("menu")

-- 5. Highlight --------------------------------------------------------------------------------------
local hl = NS.DB().hl
local evals, verdict = 0, { wouldInvite = true, pass = true }
local realEval = NS.Chat.Evaluate
NS.Chat.Evaluate = function() evals = evals + 1 if verdict == "erro" then error("quebrou") end return verdict end
local lines = {}
local chat = CreateFrame("Frame", "ChatFrame1")
chat.visibleLines = lines
chat.FontStringContainer = CreateFrame("Frame")
local id = 100
local function filter(text, author, same)
    if not same then id = id + 1 end
    local fn = G.filters.CHAT_MSG_CHANNEL[1]
    return fn(chat, "CHAT_MSG_CHANNEL", text, author or "Ana Maria", "", "Trade", "", "", 2, 1, "Trade", 0, id, "Player-1-X", 7)
end
ok(G.filters.CHAT_MSG_SAY and G.filters.CHAT_MSG_YELL, "chat publico") ok(not G.filters.CHAT_MSG_WHISPER and not G.filters.CHAT_MSG_GUILD, "nao encosta em sussurro nem guilda")
local res = { filter("lf crusader") }
eq(res[1], false, "nunca esconde a linha")
ok(res[2]:find("lf crusader", 1, true) and res[2]:find("RaidTargetingIcon_1:14", 1, true), "marcada")
eq(res[3], "Ana Maria", "autor intacto")
eq(res[14], 7, "os outros argumentos passam")
filter("lf crusader", nil, true)
eq(evals, 1, "uma avaliacao por linha, mesmo com varias janelas")
eq(select("#", filter(T.SECRET)), 1, "texto secreto intacto")
eq(select("#", filter("x", T.SECRET)), 1, "autor secreto intacto")
eq(select("#", filter("lf crusader", "Eu Mesmo")), 1, "minha linha nao e marcada")
verdict = "erro"
eq(select("#", filter("lf crusader")), 1, "erro no avaliador: linha intacta")
verdict = { wouldInvite = false, pass = true }
eq(select("#", filter("lf crusader")), 1, "nao seria convidado")
hl.all = true
ok(select("#", filter("lf crusader")) > 1, "opcao: todo pedido")
hl.all = false
verdict = { wouldInvite = true, pass = true }
G.inside = true
eq(select("#", filter("lf crusader")), 1, "masmorra: nada")
G.inside = false
hl.on = false
eq(select("#", filter("lf crusader")), 1, "desligado")
hl.on = true
hl.block, hl.icon, hl.bar = 0, 0, false
eq(select(2, filter("lf crusader")), "lf crusader", "sem bloco, icone e barra: texto limpo")
hl.text = 4
eq(select(2, filter("a |cffffffff|Hitem:1|h[b]|h|r c")), "|cffffd926a |cffffffff|Hitem:1|h[b]|h|r|cffffd926 c|r", "a cor volta depois do link")
hl.text = 3
ok(not select(2, filter("oi")):find("cff000000", 1, true), "preto so com a barra")
hl.block, hl.icon, hl.bar, hl.text = 14, 14, true, 1

-- barra atras da linha
local fs = CreateFrame("FontString")
fs:SetText(select(2, filter("lf crusader")))
rawset(fs, "GetAlpha", function() return 0.5 end)
lines[1] = fs
lines[2] = CreateFrame("FontString")
rawset(lines[2], "GetText", function() return T.SECRET end)
T.advance(0.3)
ok(Highlight.CanBar(), "achou a marca: barra funciona")
lines[1], lines[2] = nil, nil
T.advance(10)
ok(Highlight.CanBar(), "linha saiu da tela: normal")
eq(#Highlight.Colors(), 8, "cores") eq(#Highlight.TextColors(), 8, "cores do texto")
ok(Highlight.Sample():find("LF enchanter", 1, true), "exemplo")
hl.color, hl.text, hl.alpha, hl.block = "x", -5, {}, "y"
ok(Highlight.Sample() ~= nil, "opcoes corrompidas")
NS.Chat.Evaluate = realEval
T.noErrors("destaque")

-- o chat ao vivo e o destaque dao a mesma resposta, em qualquer ordem
hl.color, hl.text, hl.alpha, hl.block = 1, 1, 0.35, 14
NS.Char().estado.autoInvite = true
NS.Match = {
    Read = function() return { ids = { 1 }, sure = { [1] = true }, hasRequest = true, hasEnchant = true } end,
    Compile = function(w) return w end, Find = function() return nil end, Normalize = function(t) return " " .. t .. " " end,
}
NS.Prof = { Available = function() return true end, Label = function() return "Crusader" end }
NS.Orders.Request = function(info) orders[info.key] = { key = info.key, name = info.name, state = "pedido" } return orders[info.key], true, false end
local invites = {}
C_PartyInfo = { InviteUnit = function(n) invites[#invites + 1] = n end }
G.size, orders, ignored = 0, {}, {}
T.fire("CHAT_MSG_CHANNEL", "lf crusader", "Gil Mar", "", "Trade", "", "", 2, 1, "Trade", 0, 5001, "Player-1-X")
eq(invites[1], "Gil Mar", "ao vivo: convidou")
id = 5000
ok(select("#", filter("lf crusader", "Gil Mar")) > 1, "destaque depois do convite: mesma resposta")

-- barra que nunca aparece: cai pra cor na letra (sessao nova)
G.filters = {}
NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/Chat.lua", "Svc/Highlight.lua" })
NS.Chat.EvaluateLine = function() return { wouldInvite = true, pass = true } end
chat:Hide()
filter("lf crusader")
T.advance(5)
ok(NS.Highlight.CanBar(), "aba escondida nao conta como falha")
chat:Show()
T.printed = {}
filter("lf crusader")
T.advance(4)
eq(NS.Highlight.CanBar(), false, "3 s sem achar a marca: barra desligada")
eq(#T.printed, 1, "um aviso so")
ok(select(2, filter("lf crusader")):find("|cff33d94dlf crusader|r", 1, true), "a cor vai pra letra")
eq(select(2, filter("lf crusader")):find("spacer", 1, true), nil, "sem a marca invisivel")

T.done("t_svcmisc")
