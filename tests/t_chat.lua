-- Chat: fontes, avaliador, linha ao vivo, palavras, gatilhos, modos.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- cliente de mentira -----------------------------------------------------------
local G = { inside = false, raid = false, channels = {}, zone = {} }
function UnitGUID() return "Player-1-ME" end
function UnitFactionGroup() return "Horde" end
function IsInInstance() return G.inside, G.inside and "party" or "none" end
function IsInRaid() return G.raid end
function EnumerateServerChannels() return unpack(G.channels) end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.GetChannelInfoFromIdentifier = function(name) return G.zone[name] and { zoneChannelID = G.zone[name] } or nil end

local NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/Chat.lua" })
local Chat = NS.Chat

-- modulos de mentira -----------------------------------------------------------
local L = {}                    -- chamadas anotadas
local function note(name, ...) L[name] = L[name] or {} table.insert(L[name], { ... }) end
local function calls(name) return #(L[name] or {}) end
local function reset() L = {} end

local ignored, orders, learned, available = {}, {}, { [1] = true, [2] = true, [3] = true }, { [1] = true, [2] = true, [3] = true }
local NAMES = { [1] = "Enchant Weapon - Crusader", [2] = "Enchant Chest - Major Stamina", [3] = "Enchant Boots - Agility" }
NS.People = {
    Key = function(n)
        if type(n) ~= "string" then return nil end
        local k = strtrim((n:gsub("%-.*$", ""):gsub("%s+", " "))):lower()
        return k ~= "" and k or nil
    end,
    Me = function() return "eu mesmo" end,
    Ignored = function(n) return ignored[n] == true end,
}
NS.Prof = {
    Available = function(id) return available[id] == true end,
    Learned = function(id) return learned[id] == true end,
    Get = function(id) return NAMES[id] and { id = id, name = NAMES[id], en = NAMES[id] } or nil end,
    Label = function(id) return ({ "Arma - Crusader", "Peitoral - Vigor", "Botas - Agilidade" })[id] end,
    Link = function(id) return NAMES[id] end,
}
local WORDS = { crusader = 1, stam = 2, agi = 3 }
local city = {}
NS.Match = {
    Normalize = function(t) return " " .. strtrim((t:lower():gsub("[%p%s]+", " "))) .. " " end,
    Read = function(t)
        local n = " " .. t:lower():gsub("|hitem:.-|h.-|h", ""):gsub("|h.-|h(.-)|h", "%1"):gsub("[%p%s]+", " ") .. " "
        local r = { ids = {}, sure = {}, how = {}, maybe = {}, unlearned = {}, slots = {}, openSlots = {}, numbers = {}, towns = {} }
        for w, id in pairs(WORDS) do
            if n:find(" " .. w .. " ", 1, true) then r.ids[#r.ids + 1] = id r.sure[id] = true end
        end
        table.sort(r.ids)
        if n:find(" spirit ", 1, true) then r.maybe[1] = 77 end
        if n:find(" mongoose ", 1, true) then r.unlearned[1] = 99 end
        r.hasEnchant = n:find(" ench", 1, true) ~= nil
        r.hasRequest = (n:find(" lf ", 1, true) or n:find(" wtb ", 1, true) or n:find(" need ", 1, true)) ~= nil
        r.isOffer = n:find(" wts ", 1, true) ~= nil
        for _, town in ipairs({ "org", "uc", "sw" }) do if n:find(" " .. town .. " ", 1, true) then r.towns[town] = true end end
        return r
    end,
    -- so o que os testes usam: [x] inteira, o resto pedaco
    Compile = function(w, kind)
        if w == "[ruim" then return nil, "falta fechar" end
        local whole = w:match("^%[(.-)%]$")
        return { kind = kind, whole = whole ~= nil or kind == "convite", text = whole or (w:gsub("[%[%]]", "")) }
    end,
    Find = function(t, c)
        t = t:lower()
        local at = 1
        while true do
            local from, to = t:find(c.text, at, true)
            if not from then return nil end
            local open = from == 1 or not t:sub(from - 1, from - 1):find("%w")
            local close = to == #t or not t:sub(to + 1, to + 1):find("%w")
            if c.whole then
                if open and close then return from, to, false end
            elseif c.kind ~= "gatilho" or open then
                return from, to, false
            end
            at = from + 1
        end
    end,
    Generated = function() return { fav = { [3] = { "agility boots" } } } end,
}
NS.City = {
    Mine = function() return city.mine end, Here = function() return city.here end, Last = function() return city.last end,
    Elsewhere = function(x)
        local home = city.mine or city.here
        if not home then return nil end
        for t in pairs(x.towns or {}) do if not x.towns[home] and t ~= home then return t end end
        return nil
    end,
}
NS.Orders = {
    Get = function(k) return orders[k] end,
    Find = function(n) return orders[NS.People.Key(n)] end,
    Request = function(info)
        note("Request", info)
        local o = orders[info.key]
        local isNew, isRepeat = not o, o ~= nil and o.text == info.text
        if not o then o = { key = info.key, name = info.name, state = "pedido" } orders[info.key] = o end
        o.text, o.ids, o.sure = info.text, info.ids, info.sure
        NS.Emit("PEDIDO_NOVO", info.key, isRepeat)
        return o, isNew, isRepeat
    end,
    Mention = function(...) note("Mention", ...) end,
}
local autoYes = false
NS.Group = {
    AutoCheck = function(v) if v.test then return false, "teste" end return autoYes, not autoYes and "desligado" or nil end,
    Invite = function(...) note("Invite", ...) local o = orders[NS.People.Key((...))] if o then o.invitedAt = NS.Now() end return true end,
    InviteWord = function(_, t) return t:lower():find("^inv") ~= nil end,
    OnInviteWord = function(a, t)
        if not t:lower():find("^inv") then return false end
        note("InviteWord", a, t)
        local o = NS.Orders.Request({ key = NS.People.Key(a), name = a, text = t, ids = NS.Match.Read(t).ids })
        NS.Group.Invite(a, "palavra")
        return true, o
    end,
}
local mage
NS.Mage = { Read = function() return mage end }
NS.Log = { Add = function(...) note("Log", ...) end }
local sentByMe, consume, answer = {}, false, false
NS.Msg = {
    SentByMe = function(t) return sentByMe[t] == true end,
    Fill = function(t, v) return (t:gsub("{name}", v.name)) end, Length = function(t) return #t end,
}
NS.Answers = {
    Command = function(...) note("Command", ...) return consume end,
    Own = function(...) note("Own", ...) end,
    Question = function(...) note("Question", ...) return answer end,
}
NS.Relay = { Seen = function(...) note("Seen", ...) end }
NS.Sound = { Play = function(...) note("Sound", ...) return true end }
local popups = 0
NS.Listen("PEDIDO_NOVO", function(_, _, rep) if not rep then popups = popups + 1 end end)

local lineID = 0
local function say(event, text, author, zone, name, guid)
    lineID = lineID + 1
    T.fire(event, text, author, "", name or "", "", "", zone or 0, 1, name or "", 0, lineID, guid or "Player-1-OTHER")
end
local function trade(text, author) say("CHAT_MSG_CHANNEL", text, author, 2, "Trade - City") end
local function fresh() reset() orders = {} popups = 0 T.printed = {} end

-- 1. listas semeadas -----------------------------------------------------------
eq(#Chat.Words("trigger"), 2, "gatilhos de fabrica")
eq(#Chat.Words("filter"), 25, "filtros de fabrica")
eq(#Chat.SetWords("trigger", ""), 0, "lista vazia aceita")
eq(#Chat.Words("trigger"), 0, "lista vazia quer dizer nenhuma palavra")
Chat.ResetWords("trigger")
eq(Chat.Words("trigger")[1], "ench", "restaurar fabrica")
local problems = Chat.SetWords("filter", "boost, [ruim, boost ,  ")
eq(#Chat.Words("filter"), 2, "separa por virgula, tira repetida e vazia")
eq(problems[1].word, "[ruim", "palavra quebrada avisada")
eq(#Chat.Words("nada"), 0, "lista desconhecida")
Chat.ResetWords()
ok(#Chat.Suggested("filter") >= 7, "sugestoes nao semeadas")

-- 2. canais --------------------------------------------------------------------
eq(Chat.SourceOf("2. Handel - Stadt", 2), "chTrade", "alemao pelo numero")
eq(Chat.SourceOf("Handel - Stadt", 0), "chTrade", "alemao so pelo nome")
G.channels, G.zone = { "Plaudern" }, { Plaudern = 1 }
eq(Chat.SourceOf("Plaudern - Orgrimmar", 0), "chGeneral", "nome que o cliente traduziu")
eq(Chat.SourceOf("3. Trade (Services) - City", 0), "chServices", "servicos")
eq(Chat.SourceOf("world", 0), "chWorld", "world")
eq(Chat.SourceOf("traders of azeroth", 0), "chOther", "canal particular")
eq(Chat.SourceOf("xlcakerelayx", 0), nil, "canal de outro addon")
eq(Chat.SourceOf(T.SECRET, T.SECRET), "chOther", "secreto nao da erro")
eq(Chat.SourceOf("LookingForGroup", 26), "chLFG", "lfg")
eq(#Chat.Sources(), 10, "dez fontes")

-- 3. avaliador -----------------------------------------------------------------
local function ev(text, source, opts) return Chat.Evaluate(text, "Ana Maria", source or "chTrade", opts) end
local v = ev("lf crusader")
ok(v.pass and v.kind == "pedido" and v.read.ids[1] == 1, "pedido com encantamento")
eq(ev("wts crusader").reason, "oferta", "oferta recusada")
v = ev("lf someone to enchant boots")
ok(v.pass and #v.read.ids == 0, "pedido geral")
NS.DB().svc.general = false
eq(ev("lf someone to enchant boots").reason, "geral_desligado", "geral desligado")
NS.DB().svc.general = true
eq(ev("hello there").reason, "sem_pedido", "conversa")
eq(ev("lf mongoose").reason, "nao_aprendida", "nao aprendida")
ok(ev("crusader").pass, "nome certo basta (genLearned)")
NS.DB().words.genLearned = false
eq(ev("crusader").reason, "sem_pedido", "sem genLearned precisa pedir")
NS.DB().words.genLearned = true
Chat.SetWords("trigger", "")
eq(ev("i am an enchanter").reason, "sem_pedido", "modo normal pede palavra de pedido")
NS.DB().svc.strict = "amplo"
ok(ev("i am an enchanter").pass, "modo amplo aceita so a palavra")
NS.DB().svc.strict = "normal"
Chat.ResetWords("trigger")
eq(ev("wtb |Hitem:1|h[Major Healing]|h").reason, "sem_pedido", "item nao e pedido")
eq(ev("wtb |cff1eff00|Hitem:8170|h[Enchanted Leather]|h|r").reason, "sem_pedido", "nome de item linkado nao e gatilho")
v = ev("|Hitem:8170|h[Ench Item]|h ench crusader")
eq(v.triggers[1].from, 13, "a posicao do gatilho pula o item")
NS.DB().words.genLinks = true
eq(ev("lf crusader |Htrade:a:b:333|h[Enchanting]|h").reason, "link_de_profissao", "link de profissao")
NS.DB().words.genLinks = false
ok(ev("lf crusader |Htrade:a:b:333|h[Enchanting]|h").pass, "link de profissao liberado")
NS.DB().svc.chTrade = false
eq(ev("lf crusader").reason, "fonte_desligada", "canal desligado")
NS.DB().svc.chTrade = true
ignored["Ana Maria"] = true
eq(ev("lf crusader").reason, "ignorado", "ignorado")
ignored = {}

-- filtros
eq(ev("{star} lf crusader").reason, "filtro", "marcador de raide")
Chat.SetWords("filter", "major stamina")
v = ev("lf stam")
eq(v.reason, "filtro", "filtro no nome da receita")
eq(v.filters[1].where, "nome", "diz que foi o nome")
Chat.SetWords("filter", "[all]")
ok(ev("lf crusader all stats").pass, "all stats nao e filtrado")
ok(ev("lf crusader all res").pass, "all res nao e filtrado")
eq(ev("lf crusader all stats all night").reason, "filtro", "outro all e")
eq(ev("lf crusader, all resale").reason, "filtro", "all resale nao e resistencia")
Chat.SetWords("filter", "boost, crus")
v = ev("lf crusader boost", nil, { all = true })
eq(#v.filters, 2, "all lista todos os filtros")
eq(v.filters[1].from, 13, "posicao no texto")
eq(v.pass, false, "all continua recusando")
ok(ev("lf enchanter chanter", nil, { all = true }).triggers[2] ~= nil, "all lista todos os gatilhos")
Chat.ResetWords()

-- gatilho por encantamento
eq(select(1, Chat.SaveSpecific(nil, { id = 50, words = { "x" } })), false, "nao aprendido recusado")
eq(select(1, Chat.SaveSpecific(nil, { id = 1, words = {} })), false, "sem palavra recusado")
eq(select(1, Chat.SaveSpecific(nil, nil)), false, "linha vazia recusada")
eq(select(1, Chat.SaveSpecific(nil, { id = 1, words = { "holy sword" }, text = "" })), true, "salvo")
eq(select(1, Chat.SaveSpecific(nil, { id = 1, words = { "y" } })), false, "uma linha por encantamento")
local saved, warn = Chat.SaveSpecific(1, { id = 1, words = { "holy sword" }, text = ("x"):rep(250) .. "{name}" })
ok(saved and warn, "mensagem longa: avisa mas salva")
v = ev("holy sword anyone")
ok(v.pass and v.read.ids[1] == 1 and v.read.sure[1] and v.specificIndex == 1, "gatilho vira pedido certo")
available[1] = nil
eq(ev("holy sword anyone").pass, false, "gatilho de encantamento indisponivel nao vale")
available[1] = true
eq(Chat.RemoveSpecific(5), false, "remover fora da lista")
ok(Chat.RemoveSpecific(1) and #Chat.Specific() == 0, "removido")
NS.DB().words.genFav = true
v = ev("agility boots")
ok(v.pass and v.read.ids[1] == 3, "gatilho gerado do favorito")
NS.DB().words.genFav = false

-- cidade
city = { here = "org" }
eq(ev("lf crusader in uc").reason, "outra_cidade", "outra cidade da faccao")
eq(ev("lf crusader in uc").step, 9, "no filtro gerado")
ok(ev("lf crusader org or uc").pass, "cita a minha tambem")
ok(ev("lf crusader in uc", "chWhisper").pass, "sussurro nunca recusa por cidade")
eq(ev("lf crusader in sw").step, 11, "cidade da outra faccao: so no passo 11")
NS.DB().words.genCity, NS.DB().svc.hideCities = false, false
v = ev("lf crusader in uc")
ok(v.pass and v.town == "uc", "sem filtro: aparece com a etiqueta")
NS.DB().words.genCity, NS.DB().svc.hideCities = true, true
city = {}
ok(ev("lf crusader in uc").pass, "fora de capital e sem escolha: nao filtra")

-- mago
mage = { service = "portal", dest = "org", offered = true }
eq(ev("lf port org").kind, "mago", "pedido de portal")
mage = { service = "portal", offered = false }
v = ev("lf port org and crusader")
ok(v.kind == "pedido" and v.read.ids[1] == 1, "portal que nao posso + encantamento")
mage = { service = "portal", dest = "org", offered = true }
orders["ana maria"] = { key = "ana maria", state = "ativo" }
eq(ev("lf port org").kind, "nada", "cliente ativo nao vira pedido de mago")
mage, orders = nil, {}

-- entradas estranhas
for _, bad in ipairs({ T.SECRET, 5, {}, false }) do ok(Chat.Evaluate(bad, bad, bad).pass == false, "texto invalido") end
eq(Chat.Evaluate(nil, nil, nil).reason, "sem_pedido", "nil")
ok(Chat.Evaluate("lf crusader").pass, "sem autor nem fonte (pagina de teste)")
local before = NS.Match.Read
local fixed = before("lf crusader")
NS.Match.Read = function() return fixed end
Chat.Evaluate("ench crusader", "Ana Maria", "chTrade")
eq(fixed.hasEnchant, false, "a leitura do Match nao e alterada")
NS.Match.Read = before

-- 4. linha ao vivo -------------------------------------------------------------
fresh()
trade("lf crusader and agi", "Ana Maria")
eq(calls("Request"), 1, "pedido criado")
eq(L.Request[1][1].key, "ana maria", "chave")
eq(L.Request[1][1].channel, "chTrade", "canal")
eq(popups, 1, "um aviso")
ok(T.printed[1]:find("Ana Maria quer Arma - Crusader (+1)", 1, true), "linha de alerta")
eq(L.Sound[1][1], "pedido", "som")
eq(calls("Invite"), 0, "sem convite automatico")
eq(orders["ana maria"].inviteReason, "desligado", "motivo guardado")
eq(calls("Seen"), 1, "Relay viu a linha")
eq(L.Log[1][1], "channel", "registro recebe a linha")
trade("lf crusader and agi", "Ana Maria")
eq(popups, 1, "postagem repetida: um aviso so")
eq(#T.printed, 1, "sem alerta repetido")
eq(calls("Sound"), 1, "sem som repetido")

-- tenho a receita ou nao
ok(T.printed[1]:find("você tem as receitas", 1, true), "duas receitas")
fresh()
trade("lf crusader", "Bia") ok(T.printed[1]:find("Bia quer Arma - Crusader: você tem a receita", 1, true), "tem a receita")
fresh()
trade("lf crusader and mongoose", "Caio") ok(T.printed[1]:find("mas falta a de", 1, true), "tem uma, falta outra")
fresh()
trade("lf mongoose", "Duda") eq(#T.printed, 1, "sem receita avisa") ok(T.printed[1]:find("você não tem a receita", 1, true), "diz que nao tem")
eq(calls("Request") + popups + calls("Invite") + calls("Send"), 0, "sem pedido, convite nem mensagem")
trade("lf mongoose", "Duda") eq(#T.printed, 1, "nao repete")
trade("mongoose is great", "Edu") eq(#T.printed, 1, "conversa nao avisa")
trade("wts mongoose", "Fabi") eq(#T.printed, 1, "oferta nao avisa")
NS.Prof.Count = function() return 0, 0 end
trade("lf mongoose", "Gabi") ok(T.printed[2]:find("Abra a janela de Encantamento", 1, true), "lista ainda nao lida")
NS.Prof.Count = nil
NS.DB().svc.tellMissing = false
trade("lf mongoose", "Hugo") eq(#T.printed, 2, "desligado")
NS.DB().svc.tellMissing = true

-- convite automatico: repetido nunca convida duas vezes
fresh()
autoYes = true
trade("lf crusader", "Ana Maria")
trade("lf crusader", "Ana Maria")
eq(calls("Invite"), 1, "pedido repetido: um convite so")
eq(L.Invite[1][2], "pedido", "motivo do convite")
autoYes = false

-- minha linha
fresh()
say("CHAT_MSG_CHANNEL", "lf crusader", "Outro Nome", 2, "Trade", "Player-1-ME")
say("CHAT_MSG_SAY", "lf crusader", "Eu Mesmo-Forever")
sentByMe["need stam"] = true
say("CHAT_MSG_PARTY", "need stam", "Fulano")
eq(calls("Request") + calls("Mention") + calls("Question"), 0, "linha minha nunca vira pedido (GUID, nome, eco)")
eq(calls("Own"), 2, "comando proprio so do que eu digitei")
eq(calls("Log"), 3, "mas entra no registro")
sentByMe = {}
fresh()
T.fire("CHAT_MSG_WHISPER_INFORM", "!help", "Ana Maria")
eq(L.Own[1][1], "Ana Maria", "sussurro meu: alvo")
eq(L.Log[1][4], "Ana Maria", "registro do sussurro enviado")

-- cliente que so da o meu primeiro nome, sem GUID
fresh()
NS.People.IsMe = function(n) return NS.People.Key(n) == "eu" end
T.fire("CHAT_MSG_SAY", "lf crusader", "Eu")
eq(calls("Request"), 0, "primeiro nome sem GUID: sou eu")
say("CHAT_MSG_SAY", "lf crusader", "Eu")
eq(calls("Request"), 1, "GUID de outro: nao sou eu")
local learned2 = {}
NS.People.Learn = function(g, n) learned2[g] = n end
say("CHAT_MSG_SAY", "oi", "Ana Maria", 0, "", "Player-1-ANA")
eq(learned2["Player-1-ANA"], "Ana Maria", "guarda o nome inteiro de quem fala")

-- ignorado
fresh()
ignored["Chato Silva"] = true
trade("lf crusader", "Chato Silva")
say("CHAT_MSG_WHISPER", "inv crusader", "Chato Silva")
say("CHAT_MSG_WHISPER", "!crusader", "Chato Silva")
eq(calls("Request") + calls("InviteWord") + calls("Command") + calls("Question") + calls("Mention"), 0, "ignorado: nada")
ignored = {}

-- secretos
fresh()
trade(T.SECRET, "Ana Maria")
trade("lf crusader", T.SECRET)
T.fire("CHAT_MSG_WHISPER_INFORM", T.SECRET, T.SECRET)
T.fire("CHAT_MSG_CHANNEL", "lf crusader", "Ana Maria", T.SECRET, T.SECRET, T.SECRET, T.SECRET, T.SECRET, T.SECRET, T.SECRET, T.SECRET,
    T.SECRET, T.SECRET)
eq(calls("Request"), 0, "texto ou autor secreto: ignorado sem erro (canal desconhecido desligado)")
T.noErrors("secretos")

-- comandos
fresh()
consume = true
say("CHAT_MSG_WHISPER", "!crusader", "Ana Maria")
eq(calls("Command"), 1, "comando entregue")
eq(calls("Mention"), 0, "consumido: para")
consume = false
say("CHAT_MSG_WHISPER", "  !crusader", "Ana Maria")
eq(calls("Request"), 0, "!crusader nunca vira pedido, nem com comandos desligados")
eq(L.Command[1][3], "whisper", "meio do comando")

-- palavra de convite e pergunta
fresh()
autoYes = true
say("CHAT_MSG_WHISPER", "inv crusader", "Ana Maria")
eq(calls("Invite"), 1, "convite + encantamento no mesmo sussurro: um convite")
eq(calls("Request"), 1, "e um pedido so")
eq(calls("Sound"), 1, "com som")
ok(T.printed[1]:find("Crusader", 1, true), "alerta diz o encantamento")
fresh()
answer = true
say("CHAT_MSG_WHISPER", "need crusader how much", "Ana Maria")
eq(calls("Request"), 0, "respondeu a pergunta: nao vira pedido")
eq(calls("Mention"), 1, "mas a mencao conta")
answer, autoYes = false, false

-- grupo e guilda
fresh()
say("CHAT_MSG_PARTY", "need crusader", "Ana Maria")
eq(calls("Request"), 0, "grupo nao cria pedido")
eq(L.Mention[1][3], "party", "mencao do grupo")
say("CHAT_MSG_GUILD", "need crusader", "Ana Maria")
eq(calls("Request"), 0, "guilda nao cria pedido")
eq(calls("Log"), 1, "guilda fora do registro")

-- masmorra
fresh()
G.inside = true
say("CHAT_MSG_PARTY", "need crusader", "Ana Maria")
say("CHAT_MSG_SAY", "lf crusader", "Ana Maria")
say("CHAT_MSG_WHISPER", "lf crusader", "Ana Maria")
eq(calls("Log"), 1, "dentro de masmorra so o registro do grupo")
eq(calls("Request") + calls("Mention"), 0, "e nada mais")
eq(select(2, Chat.Working()), "instancia", "atendimento parado na masmorra")
NS.DB().svc.inInstance = true
say("CHAT_MSG_WHISPER", "lf crusader", "Ana Maria")
eq(calls("Request"), 1, "opcao libera")
NS.DB().svc.inInstance, G.inside = false, false

-- rajada
fresh()
for i = 1, 30 do trade("lf crusader", "Cliente Numero" .. string.char(96 + (i % 26) + 1) .. (i > 26 and "x" or "")) end
eq(calls("Request"), 30, "rajada de 30 linhas em um segundo")
T.noErrors("rajada")

-- modulo com erro nao derruba a linha
fresh()
local add = NS.Log.Add
NS.Log.Add = function() error("log quebrado") end
trade("lf crusader", "Ana Maria")
eq(calls("Request"), 1, "erro no registro nao perde o pedido")
ok(#T.errors > 0, "o erro foi anotado")
T.errors = {}
NS.Log.Add = add

-- 5. modos ---------------------------------------------------------------------
fresh()
local works = 0
NS.Listen("TRABALHO", function() works = works + 1 end)
ok(Chat.SetMode("desligado"), "desligar")
eq(works, 1, "sinal")
Chat.SetMode("desligado")
eq(works, 1, "sem mudanca, sem sinal")
eq(Chat.SetMode("banana"), false, "modo invalido")
trade("lf crusader", "Ana Maria")
eq(calls("Request"), 1, "desligado: so lista")
eq(calls("Sound") + #T.printed, 0, "em silencio")
Chat.SetMode("janela")
eq(select(2, Chat.Working()), "janela", "janela fechada")
NS.Emit("JANELA", true)
ok(Chat.Working(), "janela aberta")
NS.Emit("JANELA", false)
eq(Chat.Working(), false, "janela fechada de novo")
Chat.SetMode("sempre")
Chat.SetPause(true)
eq(NS.Char().estado.pause, true, "pausa")
Chat.SetPause(false)

NS.Char().estado.autoInvite = true
T.printed = {}
T.fire("PLAYER_ENTERING_WORLD", false, true)
eq(#T.printed, 0, "reload nao avisa")
T.fire("PLAYER_ENTERING_WORLD", true, false)
eq(#T.printed, 1, "login avisa do convite automatico")
works = 0
G.inside = true
T.fire("PLAYER_ENTERING_WORLD", false, false)
eq(works, 1, "entrar na masmorra emite TRABALHO")
G.inside = false
T.fire("PLAYER_ENTERING_WORLD", false, false)

-- 6. teste e simulacao ---------------------------------------------------------
fresh()
autoYes = true
NS.RunSlash("teste lf crusader")
eq(calls("Request"), 0, "teste nao cria nada")
ok(#T.printed >= 2, "teste explica")
NS.RunSlash("simular lf crusader")
eq(calls("Request"), 1, "simular cria o pedido")
eq(orders["cliente teste"].test, true, "marcado como teste")
eq(calls("Invite") + calls("Log") + calls("Question"), 0, "sem convite nem sussurro")
NS.RunSlash("atender janela")
eq(NS.Char().estado.mode, "janela", "comando de modo")
NS.RunSlash("atender")
eq(NS.Char().estado.mode, "desligado", "sem argumento: proximo")
NS.RunSlash("atender sempre")
autoYes = false

-- 7. relay: qualquer um forja uma linha repassada; nunca convida sozinho ------------
fresh()
autoYes = true
NS.Relay.Reachable = function(_, fn) note("Reachable") if fn then fn(true) end return true end
v = Chat.Process("lf crusader", "Ana Maria", "trade", { relay = true })
eq(L.Request[1][1].source, "relay", "fonte relay")
eq(v.wouldInvite, false, "o veredito ja diz que nao")
ok(orders["ana maria"].inviteReason:find("clique", 1, true), "o cartao diz que precisa do clique")
T.advance(5)
eq(calls("Invite") + calls("InviteWord") + calls("Command") + calls("Question") + calls("Mention"), 0, "nada automatico")
eq(calls("Seen"), 0, "linha do relay nao volta pro relay")
trade("lf crusader", "Ana Maria")
eq(calls("Invite"), 1, "a propria pessoa falando: vale a regra normal")
autoYes = false

-- 8. mesma linha, mesmo veredito --------------------------------------------------
local n, real = 0, NS.Match.Read
NS.Match.Read = function(...) n = n + 1 return real(...) end
local a = Chat.EvaluateLine(9001, "lf crusader", "Ana Maria", "chTrade")
local b = Chat.EvaluateLine(9001, "lf crusader", "Ana Maria", "chTrade")
ok(a == b and n == 1, "memoria por linha")
T.advance(6)
Chat.EvaluateLine(9001, "lf crusader", "Ana Maria", "chTrade")
eq(n, 2, "depois de 5 s avalia de novo")
for i = 1, 400 do Chat.EvaluateLine(10000 + i, "lf crusader", "Ana Maria", "chTrade") end
NS.Match.Read = real

-- 9. banco corrompido -------------------------------------------------------------
local w = NS.DB().words
w.trigger, w.filter = { 5, {}, "ench", false }, { [3] = "x" }
w.specific = { 7, { id = "abc" }, { id = 1, words = "nao e lista", text = 9 }, { id = 2, words = { 1, "stamx" } } }
NS.Char().estado.mode = "lixo"
eq(#Chat.Words("trigger"), 1, "so texto vale")
eq(#Chat.Specific(), 2, "linhas aproveitaveis")
ok(Chat.Working(), "modo estranho vale como sempre")
ok(ev("lf crusader").pass, "avalia com lixo salvo")
EncantadorDB = { words = "x", svc = 5 }
EncantadorCharDB = { estado = { mode = 3, pause = "sim" } }
ok(ev("lf crusader").pass, "secao com tipo errado volta ao padrao")
eq(NS.Char().estado.pause, false, "pausa com tipo errado")

T.done("t_chat")
