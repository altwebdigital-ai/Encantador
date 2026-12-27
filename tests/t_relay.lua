-- Repasses do LayerCake: limpeza, enxurrada, repetidas, alcance.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local probes, prefixes, filter, locked = {}, {}, nil, false
C_ChatInfo.SendAddonMessage = function(prefix, text, kind, target) probes[#probes + 1] = { prefix = prefix, kind = kind, target = target } return 0 end
C_ChatInfo.RegisterAddonMessagePrefix = function(p) prefixes[#prefixes + 1] = p return true end
C_ChatInfo.InChatMessagingLockdown = function() return locked end
ChatFrameUtil = { AddMessageEventFilter = function(event, fn) if event == "CHAT_MSG_SYSTEM" then filter = fn end end }
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."

local NS = T.load(base, { "Core.lua", "Svc/Msg.lua", "Svc/Relay.lua" })
local R = NS.Relay
local got = {}
NS.Chat = { Process = function(text, author, source, extra) got[#got + 1] = { text = text, author = author, source = source, relay = extra.relay } end }
NS.DB().svc = { chTrade = true, chGeneral = true, chDefense = true, chServices = false }
local function wire(line, who, channel) T.fire("CHAT_MSG_CHANNEL", line, who or "Repassador", "", channel or "5. lcakerelay1", "", "", 0, 5, "lcakerelay1") end
local function line(origin, text, channel, layer, tag) return (tag or "LCR") .. "~" .. (layer or "3") .. "~" .. origin .. "~" .. (channel or "trade") .. "~Orgrimmar~" .. text end
local function last() return got[#got] or {} end

eq(prefixes[1], "LayerCakeComms", "prefixo registrado") ok(R.On(), "ligado de fabrica")
wire(line("Ana Maria", "lf enchanter ~ crusader")) eq(last().text, "lf enchanter ~ crusader", "texto com ~") eq(last().author, "Ana Maria", "autor") eq(last().source, "chTrade", "fonte") eq(last().relay, true, "marca de repasse")
T.fire("CHAT_MSG_ADDON", "LayerCakeComms", line("Bia Lu", "need fiery", "general", nil, "MSG"), "CHANNEL", "Outro") eq(last().author, "Bia Lu", "pelo canal de addon") eq(last().source, "chGeneral", "geral")
local n = #got
T.fire("CHAT_MSG_ADDON", "OutroAddon", line("Cid", "need fiery"), "CHANNEL", "Outro") wire(line("Cid", "need fiery"), nil, "6. lcakebcn") T.fire("CHAT_MSG_CHANNEL", line("Cid", "need fiery"), "X", "", "2. Trade", "", "", 2, 2, "Trade")
wire("oi") wire("XXX~3~Cid~trade~Org~oi") wire("") wire(T.SECRET, T.SECRET) T.fire("CHAT_MSG_ADDON", T.SECRET, T.SECRET, "x", T.SECRET)
wire(line("Azr Teste", "need fiery")) wire(line("C1d", "need fiery")) wire(line("A", "need fiery")) wire(line(("a"):rep(49), "need fiery")) wire(line("Cid", "   ")) wire(line("Cid", "x", "banana")) wire(line("Cid", "need x", "services"))
eq(#got, n, "nada disso passa") wire(line("Zoé D'Arc-Reino", "need boots")) eq(last().author, "Zoé D'Arc", "acento, apostrofo e reino")

-- texto malicioso
T.advance(11)
wire(line("Eva", "hi |Hitem:1|h[Free Gold]|h |cffff0000red|r |TInterface\\x:0|t |K1|k ||\1 end")) ok(not last().text:find("|", 1, true), "nenhuma barra passa: " .. last().text) ok(last().text:find("end", 1, true), "o resto fica")
wire(line("Eva Dois", "need <L~enchant~20034~Enchant Weapon - Crusader> now")) eq(last().text, "need |cff71d5ff|Henchant:20034|h[Enchant Weapon - Crusader]|h|r now", "link de encantamento refeito")
wire(line("Eva Tres", "<L~enchant~20034;1~X> <L~player~Azr~Click> <L~spell~1 2~Y>")) ok(not last().text:find("|H", 1, true), "link estranho vira nome: " .. last().text) ok(last().text:find("[Click]", 1, true), "so o nome")
wire(line("Eva Quatro", "wtb <i 16204:Illusion Dust> <i 5:[|Hx|h]>")) ok(last().text:find("|Hitem:16204:", 1, true), "item refeito") local _, links = last().text:gsub("|H", "") ok(links <= 2 and not last().text:find("|Hx", 1, true), "nome do item limpo")
wire(line("Eva Cinco", ("lf ench "):rep(200))) ok(#last().text <= 500, "tamanho com teto")

-- sussurro de addon: qualquer um forja, e nenhum repasse vem assim
n = #got T.fire("CHAT_MSG_ADDON", "LayerCakeComms", line("Vitima Inocente", "lf enchanter crusader"), "WHISPER", "Trollador") T.fire("CHAT_MSG_ADDON", "LayerCakeComms", line("Vitima Dois", "lf ench"), T.SECRET, "Trollador") eq(#got, n, "sussurro e canal secreto: fora")
-- o cliente so da o meu primeiro nome
local full = GetUnitName NS.People = { Key = function(x) return x:lower() end, IsMe = function(x) return x:lower():match("^%S+") == "azr" end } wire(line("Azr Teste", "need fiery boots")) eq(#got, n, "eco do meu anuncio") NS.People = nil GetUnitName = full

-- nome sem o People: o jogo apara as letras do 2o argumento do strtrim (a contagem do gsub ia junto)
R.Reachable("Zed  Um1") eq(probes[#probes].target, "Zed  Um1", "sonda") T.advance(2) eq(R.Reachable("Zed Um1"), true, "chave inteira") eq(R.Reachable("Zed Um"), nil, "o 1 do fim nao some da chave") T.advance(2) probes = {}

-- repetidas
T.advance(40) got = {}
R.Seen("Ana Maria", "LF enchanter for crusader, will tip 5g") wire(line("Ana Maria", "lf enchanter for crusader will tip 5g!")) eq(#got, 0, "ja vi no chat normal")
wire(line("Ana Maria", "LF enchanter for crusad...")) eq(#got, 0, "cortada com ...") wire(line("Bia Lu", "LF enchanter for crusader, will tip 5g")) eq(#got, 1, "mesma frase de outra pessoa e outro cliente")
wire(line("Bia Lu", "LF enchanter for crusader, will tip 5g"), "Outro Repasse") eq(#got, 1, "dois repasses da mesma") T.advance(31) wire(line("Bia Lu", "LF enchanter for crusader, will tip 5g")) eq(#got, 2, "30 s depois vale de novo")
wire(line("Bia Lu", "wtb x")) wire(line("Bia Lu", "wtb y")) eq(#got, 4, "frases curtas diferentes passam")
for i = 1, 400 do R.Seen("P" .. i, "linha " .. i) end R.Seen(T.SECRET, "x") R.Seen("Ana", T.SECRET) R.Seen(nil, nil)

-- enxurrada
T.advance(40) got = {} for i = 1, 30 do wire(line("Dora " .. string.char(65 + i % 26) .. string.char(65 + math.floor(i / 26)), "need enchant " .. i), "Flooder") end eq(#got, 20, "20 linhas em 10 s")
wire(line("Dora Zz", "need enchant z"), "Honesto") eq(#got, 21, "outro repasse nao paga por ele") T.advance(10.1) wire(line("Dora Xy", "need enchant 99"), "Flooder") eq(#got, 22, "passou o tempo")

-- regra e faccao
T.advance(40) got = {} wire(line("Azr Teste", "x", nil, "3-15")) wire(line("Fay", "need a", nil, "3-14")) eq(#got, 0, "outra regra") wire(line("Gil", "need b", nil, "3-15")) wire(line("Hal", "need c", nil, "15")) eq(#got, 2, "mesma regra; camada 15 nao e regra")
wire(line("Ivo", "need d", nil, "3-Alliance")) eq(#got, 2, "outra faccao") wire(line("Jan", "need e", nil, "3-Horde")) eq(#got, 3, "minha faccao")

-- alcance
T.advance(40) local answer local function done(v) answer = v end
eq(R.Reachable("Kim Lee", done), nil, "ainda nao sabe") eq(probes[1].target, "Kim Lee", "sondagem escondida") eq(probes[1].kind, "WHISPER", "sussurro de addon") eq(#T.sent, 0, "nada no chat") T.advance(1.6) eq(answer, true, "sem erro em 1,5 s: alcanca")
eq(R.Reachable("Kim Lee"), true, "guardado") eq(#probes, 1, "sem sondar de novo") T.advance(301) eq(R.Reachable("Kim Lee"), nil, "5 min depois sonda") T.advance(2)
answer = nil local second R.Reachable("Leo Paz", done) R.Reachable("Leo Paz", function(v) second = v end) local err = "No player named 'Leo Paz' is currently playing." T.fire("CHAT_MSG_SYSTEM", err)
eq(answer, false, "nao encontrado") eq(second, false, "todos os que esperavam") eq(R.Reachable("Leo Paz"), false, "guardado") eq(filter(nil, "CHAT_MSG_SYSTEM", err), true, "a linha de erro some")
do local M, old = NS.Msg, nil if M then old = M.PlayerWhispered M.PlayerWhispered = function() return true end eq(filter(nil, "CHAT_MSG_SYSTEM", err), false, "sussurro do jogador: o aviso aparece") M.PlayerWhispered = old end end
 eq(filter(nil, "CHAT_MSG_SYSTEM", "No player named 'Outro' is currently playing."), false, "a dos outros fica") eq(filter(nil, "CHAT_MSG_SYSTEM", T.SECRET), false, "secreto fica")
got = {} wire(line("Leo Paz", "need mongoose")) eq(#got, 0, "fora de alcance: pula") T.advance(6) eq(filter(nil, "CHAT_MSG_SYSTEM", err), false, "so na hora da sondagem")
R.Seen("Leo Paz", "hello") wire(line("Leo Paz", "need fiery please")) eq(#got, 1, "falou perto: alcanca de novo")
R.Reachable("Mia") T.fire("CHAT_MSG_SYSTEM", "No player named 'Mia' is currently playing.") T.advance(1801) eq(R.Reachable("Mia"), nil, "30 min depois tenta") T.advance(2)
locked = true eq(R.Reachable("Nina"), true, "chat bloqueado: sem como saber") locked = false eq(R.Reachable(T.SECRET), false, "secreto") eq(R.Reachable(nil), false, "nil")
C_ChatInfo.SendAddonMessage = function() error("x") end eq(R.Reachable("Olga"), true, "falhou ao mandar") C_ChatInfo.SendAddonMessage = nil eq(R.Reachable("Pia"), true, "cliente sem a funcao")

-- desligado e banco estragado
T.advance(40) got = {} NS.DB().relay.on = false wire(line("Rui", "need x")) eq(#got, 0, "desligado") NS.DB().relay.on = true
EncantadorDB.relay = "x" EncantadorDB.svc = nil NS.dbTable = nil wire(line("Rui", "need x")) eq(#got, 1, "banco estragado volta ao padrao") NS.Chat = nil wire(line("Sol", "need x"))
T.done("relay")
