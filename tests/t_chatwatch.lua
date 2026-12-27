-- Vigia do chat: o que chegou apareceu?
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local lines = {}
ChatFrame1 = { GetNumMessages = function() return #lines end, GetMessageInfo = function(_, i) return lines[i] end }
local filters = 0
function ChatFrame_AddMessageEventFilter() filters = filters + 1 end
ChatFrameUtil = { AddMessageEventFilter = ChatFrame_AddMessageEventFilter }

local NS = T.load(base, { "Core.lua", "Svc/ChatWatch.lua" })
local W = NS.ChatWatch
eq(filters, 0, "nao poe filtro nenhum")

local function hear(event, text, who, shown)
    T.fire(event, text, who)
    if shown then lines[#lines + 1] = shown end
    T.advance(1)
end

hear("CHAT_MSG_GUILD", "boa noite galera", "Ana", "|Hchannel:guild|h[G]|h [|cff112233Ana|r]: boa noite galera")
eq(select(2, W.Count("guilda")), 1, "apareceu") eq(#W.Hidden(), 0, "nada escondido")
hear("CHAT_MSG_GUILD", "olha |cff0070dd|Hitem:1|h[Espada Azul]|h|r {star}", "Ana", "[Ana]: |cffffffffolha|r |cff0070dd|Hitem:1|h[Espada Azul]|h|r |Ticone:14|t")
eq(select(2, W.Count("guilda")), 2, "link, cor e icone nao confundem")
hear("CHAT_MSG_WHISPER", "consegue encantar?", "Bia")
eq(#W.Hidden(), 1, "sumiu") eq(W.Hidden()[1].kind, "sussurro", "tipo") eq(W.Hidden()[1].who, "Bia", "quem")
hear("CHAT_MSG_WHISPER", T.SECRET, "Bia")
eq(select(3, W.Count("sussurro")), 1, "texto protegido so conta") eq(#W.Hidden(), 1, "sem acusar")
for i = 1, 15 do hear("CHAT_MSG_GUILD", "frase numero " .. i, "Caio") end
eq(#W.Hidden(), 10, "guarda so as dez ultimas")
T.printed = {}
SlashCmdList.ENCANTADOR("chat")
ok(#T.printed >= 12, "mostra a conta e a lista")

T.done("t_chatwatch")
