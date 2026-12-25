-- Nucleo: erros isolados, eventos, sinais, banco, relogio, item, dinheiro, comandos.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- banco salvo torto de uma sessao antiga: tipo errado volta ao padrao
EncantadorDB = { ui = "lixo", de = { minProfit = "abc", keep = 7 }, livre = { a = 1 } }

local chunk = assert(loadfile(base .. "Core.lua"))
local NS = {}
chunk("Encantador", NS)
T.NS = NS

NS.Defaults("de", { minProfit = 5000, keep = 1, lista = {}, sub = { x = 1, y = "a" } })
NS.Defaults("fila", { tecla = "" }, true)

local loads, logins = 0, 0
NS.OnLoad(function() loads = loads + 1 end)
NS.OnLogin(function() logins = logins + 1 end)
eq(loads, 0, "OnLoad espera o ADDON_LOADED")

T.fire("ADDON_LOADED", "OutroAddon")
eq(loads, 0, "ADDON_LOADED de outro addon nao conta")
T.fire("ADDON_LOADED", "Encantador")
T.fire("PLAYER_LOGIN")
eq(loads, 1, "OnLoad rodou uma vez")
eq(logins, 1, "OnLogin rodou uma vez")
NS.OnLoad(function() loads = loads + 1 end)
eq(loads, 2, "OnLoad depois da carga roda na hora")

-- banco
local db = NS.DB()
eq(type(db.ui), "table", "ui torto virou tabela")
eq(db.ui.lang, "pt", "idioma padrao")
eq(db.de.minProfit, 5000, "numero salvo como texto volta ao padrao")
eq(db.de.keep, 7, "valor bom do jogador fica")
eq(type(db.de.lista), "table", "lista livre criada")
eq(db.de.sub.x, 1, "padrao aninhado")
eq(db.livre.a, 1, "secao desconhecida fica intacta")
eq(NS.Char().fila.tecla, "", "padrao por personagem")
eq(NS.DB(), db, "mesmo banco na segunda chamada")
NS.Defaults("novo", { ligado = true })
eq(NS.DB().novo.ligado, true, "padrao declarado depois da carga entra na hora")
db.de.lista[1] = "x"
eq(NS.DB().de.lista[1], "x", "lista livre nao e apagada")

-- erros isolados
local seen = {}
NS.On("BAG_UPDATE_DELAYED", function() error("quebrou de proposito") end)
NS.On("BAG_UPDATE_DELAYED", function(e) seen[#seen + 1] = e end)
T.fire("BAG_UPDATE_DELAYED")
eq(seen[1], "BAG_UPDATE_DELAYED", "um retorno quebrado nao impede o seguinte")
eq(#NS.errors, 1, "erro guardado em NS.errors")
eq(#T.errors, 1, "erro entregue ao BugGrabber")
T.errors = {}
NS.errors = {}

-- evento que o cliente nao tem: nao explode
T.badEvents = { EVENTO_QUE_NAO_EXISTE = true }
NS.On("EVENTO_QUE_NAO_EXISTE", function() end)
eq(NS.HasEvent("EVENTO_QUE_NAO_EXISTE"), false, "evento desconhecido marcado")
eq(NS.HasEvent("BAG_UPDATE_DELAYED"), true, "evento conhecido")

-- Off dentro do proprio retorno
local hits = 0
local h
h = NS.On("PLAYER_MONEY", function() hits = hits + 1 NS.Off("PLAYER_MONEY", h) end)
T.fire("PLAYER_MONEY") T.fire("PLAYER_MONEY")
eq(hits, 1, "Off tira o retorno")

-- sinais
local got
NS.Listen("PRECOS", function(sig, a, b) got = sig .. a .. b end)
NS.Emit("PRECOS", 1, 2)
eq(got, "PRECOS12", "sinal entrega os argumentos")
NS.Emit("NINGUEM_OUVE")

-- relogio
local ran = 0
NS.After(2, function() ran = ran + 1 end)
T.advance(1)
eq(ran, 0, "After espera")
T.advance(1.1)
eq(ran, 1, "After roda")
local ticks = 0
local tk = NS.Ticker(1, function() ticks = ticks + 1 end)
T.advance(3.05)
eq(ticks, 3, "Ticker 3 vezes em 3 s")
tk:Cancel()
T.advance(3)
eq(ticks, 3, "Ticker cancelado para")
local deb = {}
NS.Debounce("k", 0.5, function() deb[#deb + 1] = "a" end)
NS.Debounce("k", 0.5, function() deb[#deb + 1] = "b" end)
T.advance(0.6)
eq(#deb, 1, "Debounce junta as chamadas")
eq(deb[1], "b", "Debounce: vale a ultima")

-- combate
local late = 0
T.combat = true
eq(NS.AfterCombat(function() late = late + 1 end), false, "em combate: fica na fila")
eq(late, 0, "nao roda em combate")
T.combat = false
T.fire("PLAYER_REGEN_ENABLED")
eq(late, 1, "roda ao sair do combate")
eq(NS.AfterCombat(function() late = late + 1 end), true, "fora de combate roda na hora")

-- dinheiro
eq(NS.Money(123456), "12g 34s", "ouro e prata")
eq(NS.Money(120000), "12g", "ouro redondo")
eq(NS.Money(-250), "-2s 50c", "negativo")
eq(NS.Money(7), "7c", "cobre")
eq(NS.Money(nil), "0c", "nil vira 0")
eq(NS.ParseMoney("85"), 850000, "numero puro = ouro")
eq(NS.ParseMoney("1g 50s"), 15000, "1g 50s")
eq(NS.ParseMoney("2,5g"), 25000, "virgula decimal")
eq(NS.ParseMoney("abc"), nil, "lixo = nil")

-- item
local link = T.item(8183, { name = "Precision Bow", quality = 2, ilvl = 32, classID = 2, equipLoc = "INVTYPE_RANGED", vendor = 2800 })
eq(NS.ItemIDFrom(link), 8183, "id do link")
eq(NS.ItemIDFrom("8183"), 8183, "id do texto")
eq(NS.ItemIDFrom("nada"), nil, "sem id")
local info = NS.ItemInfo(link)
eq(info.id, 8183, "info.id") eq(info.ilvl, 32, "info.ilvl") eq(info.classID, 2, "info.classID")
eq(NS.ItemInfo(99999), nil, "item desconhecido = nil")
eq(NS.ItemInfo(T.SECRET), nil, "valor secreto = nil")
local late1, late2
T.item(500, { unloaded = true })
NS.WhenItem(500, function(i) late1 = i and i.id or "nil" end)
eq(late1, nil, "WhenItem espera o item")
T.items[500].unloaded = nil
T.fire("GET_ITEM_INFO_RECEIVED", 500, true)
eq(late1, 500, "WhenItem chama ao carregar")
T.item(501, { unloaded = true })
NS.WhenItem(501, function(i) late2 = i and i.id or "nil" end)
T.advance(6.5)
eq(late2, "nil", "WhenItem desiste em 6 s")

-- nomes (no Forever o nome tem espaco: "Nome Sobrenome")
eq(NS.ShortName("Jam Xd-Forever"), "Jam Xd", "tira o reino")
eq(NS.SameName("jam xd", "Jam Xd-Forever"), true, "mesmo nome")
eq(NS.SameName(nil, "x"), false, "nil nao e nome")

-- chat
eq(NS.SendChat("oi", "WHISPER", "Jam Xd"), true, "manda")
eq(T.sent[1].target, "Jam Xd", "alvo do sussurro")
eq(NS.SendChat("", "SAY"), false, "vazio nao manda")
NS.SendChat(string.rep("a", 400), "SAY")
eq(#T.sent[2].text, 255, "corta em 255")

-- idioma
NS.Locale.Add("Olá %s", "Hello %s")
eq(NS.T("Olá %s", "Azr"), "Olá Azr", "pt")
NS.RunSlash("lang en")
eq(NS.T("Olá %s", "Azr"), "Hello Azr", "en")
eq(NS.T("sem tradução"), "sem tradução", "sem ingles: fica o texto")
NS.RunSlash("lang pt")

-- comandos
local arg1
NS.Slash("teste", function(a) arg1 = a end, "ajuda")
NS.RunSlash("TESTE  um dois ")
eq(arg1, "um dois", "comando recebe o resto")
local toggled = 0
NS.Toggle = function() toggled = toggled + 1 end
NS.RunSlash("")
eq(toggled, 1, "/enc sozinho abre a janela")
NS.RunSlash("naoexiste")
ok(#T.printed > 0, "comando desconhecido lista a ajuda")

-- confirmacao
local yes, no = 0, 0
NS.Confirm("Tem certeza?", function() yes = yes + 1 end, function() no = no + 1 end)
T.answer(true)
NS.Confirm("Tem certeza?", function() yes = yes + 1 end, function() no = no + 1 end)
T.answer(false)
eq(yes, 1, "Sim") eq(no, 1, "Nao") T.flush(0)

-- duas perguntas ao mesmo tempo: uma por vez, cada resposta roda o codigo certo
local got = {}
NS.Confirm("Primeira?", function() got[#got + 1] = "1s" end, function() got[#got + 1] = "1n" end)
NS.Confirm("Segunda?", function() got[#got + 1] = "2s" end, function() got[#got + 1] = "2n" end)
eq(#T.popups, 1, "so a primeira esta na tela")
eq(T.popups[1].text, "Primeira?", "a primeira")
T.answer(false)
eq(got[1], "1n", "o Nao da primeira roda o codigo da primeira")
eq(#T.popups, 0, "a segunda espera o quadro seguinte")
T.advance(0.1)
eq(T.popups[1] and T.popups[1].text, "Segunda?", "agora a segunda")
T.answer(true)
eq(got[2], "2s", "o Sim da segunda")
eq(#got, 2, "cada resposta rodou uma vez so")
-- caixa fechada sem resposta vale Nao
NS.Confirm("Terceira?", function() got[#got + 1] = "3s" end, function() got[#got + 1] = "3n" end)
T.dismiss()
eq(got[3], "3n", "fechada sem resposta = Nao")
eq(#got, 3, "uma vez so")

-- valor secreto
eq(NS.IsSecret(T.SECRET), true, "secreto")
eq(NS.Plain(T.SECRET), nil, "Plain esconde o secreto")
eq(NS.Plain(5), 5, "Plain passa o normal")

-- pergunta feita dentro do "Sim" de outra: nao pode ser respondida pelo OnHide da primeira
do
    local got = {}
    NS.Confirm("primeira?", function() NS.Confirm("segunda?", function() got[#got + 1] = "sim2" end, function() got[#got + 1] = "nao2" end) end)
    T.answer(true)
    eq(#got, 0, "a segunda ainda espera resposta")
    T.flush(1)
    ok(T.popups[#T.popups].text:find("segunda", 1, true), "a segunda apareceu")
    T.answer(true) T.flush(1)
    eq(got[1], "sim2", "a segunda recebeu o Sim") eq(#got, 1, "uma resposta so")
end

T.done("core")
