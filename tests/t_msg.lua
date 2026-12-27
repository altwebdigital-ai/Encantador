-- Mensagens: modelos, preenchimento, corte, rota, fila com eco, limites,
-- chat bloqueado, publicar por clique e banco corrompido.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- grupo, canais, bloqueio e caixa de chat (nao existem no mock)
local group, guild, locked, refuse = nil, false, false, false
LE_PARTY_CATEGORY_INSTANCE = 2
function IsInGroup(cat) if cat == 2 then return group == "INSTANCE_CHAT" end return group ~= nil end
function IsInRaid() return group == "RAID" end
function IsInGuild() return guild end
function GetRealZoneText() return "Orgrimmar" end
function GetChannelList() return 1, "General - Orgrimmar", false, 2, "Trade - City", false, 5, "off", true end
function GetChannelName(n) if n == 1 or n == 2 then return n, "x", 0 end return 0, nil, 0 end
C_ChatInfo.InChatMessagingLockdown = function() return locked, 1 end
local rawSend = C_ChatInfo.SendChatMessage
C_ChatInfo.SendChatMessage = function(...) if refuse then error("bloqueado") end return rawSend(...) end
local boxText, boxOpen
ChatFrameUtil = {
    GetActiveWindow = function() return boxOpen end,
    OpenChat = function(text) boxText = text end,
}
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Svc/Msg.lua" })
local M = NS.Msg
local function db() return NS.DB().msg end
local function reset() T.sent = {}; T.printed = {}; T.advance(400) end
local function echo(text, who) T.fire("CHAT_MSG_WHISPER_INFORM", text, who) end
local function last() return T.sent[#T.sent] end
local function said(part)
    for _, l in ipairs(T.printed) do if l:find(part, 1, true) then return true end end
    return false
end

local function key(n) return (n:gsub("%-.*", ""):gsub("%s+", " "):lower()) end
local inGroup, orders, emitted, pins = {}, {}, {}, 0
NS.People = {
    Key = key,
    Display = function(n) return (n:gsub("%-.*", "")) end,
    Same = function(a, b) a, b = key(a), key(b) return a == b or a == b:match("^%S+") or b == a:match("^%S+") end,
    Whisper = function(n) boxText = "tell:" .. n end,
    UnitFull = function() return "Azr Teste" end,
}
NS.Group = { Has = function(n) return inGroup[key(n)] == true end }
NS.Orders = { Find = function(n) return orders[key(n)] end }
NS.City = {
    Mine = function() return "org" end, Name = function() return "Orgrimmar" end,
    Location = function() return "Valley of Honor, Orgrimmar" end,
    Pin = function() pins = pins + 1 return "|cffffff00|Hworldmap:1454:5000:5000|h[Map Pin]|h|r" end,
}
local BOOK = "|cffffd000|Htrade:Player-1-0001:7411:333|h[Enchanting]|h|r"
local book = BOOK
local recipes = {
    [101] = { id = 101, name = "Enchant Chest - Greater Stats", en = "Enchant Chest - Greater Stats", short = "+4 Stats",
        reagents = { { id = 14344, count = 2 }, { id = 16204, count = 12 }, { id = 16203, count = 4 } } },
    [102] = { id = 102, name = "Enchant Weapon - Crusader", en = "Enchant Weapon - Crusader", short = "Crusader", reagents = {} },
}
NS.Prof = {
    Get = function(id) return recipes[id] end,
    Short = function(id) return recipes[id] and recipes[id].short end,
    Link = function(id) return recipes[id] and "|cff71d5ff|Henchant:" .. id .. "|h[" .. recipes[id].name .. "]|h|r" end,
    Book = function(n) if n == 1 then return book end end,
}
NS.Listen("MENSAGENS", function(_, k) emitted[#emitted + 1] = tostring(k) end)
T.item(16204, { name = "Illusion Dust" }) T.item(16203, { name = "Greater Eternal Essence" })
T.item(14344, { name = "Large Brilliant Shard" })

-- modelos ------------------------------------------------------------------
local keys = M.Keys()
eq(#keys, 40, "todos os modelos da spec")
local groups, seen = {}, {}
for _, k in ipairs(keys) do
    groups[k.group] = true
    ok(not seen[k.key], "chave unica " .. k.key) seen[k.key] = true
    ok(k.title ~= "" and k.when ~= "" and #k.tags >= 7, "ficha completa " .. k.key)
    eq(M.Get(k.key), k.default, "padrao de " .. k.key)
    ok(#M.Preview(k.key) >= 1, "previa de " .. k.key)
    for _, l in ipairs(M.Preview(k.key)) do ok(not l:find("cffff4040", 1, true), "previa sem etiqueta desconhecida: " .. k.key .. ": " .. l) end
end
local n = 0 for _ in pairs(groups) do n = n + 1 end
eq(n, 7, "sete grupos")
NS.DB().ui.lang = "en"
for _, k in ipairs(M.Keys()) do ok(not (k.title .. k.when .. k.group):find("[\195]"), "ingles registrado: " .. k.key) end
NS.DB().ui.lang = "pt"
M.Set("mats", "Bring {mats}") eq(M.Get("mats"), "Bring {mats}", "texto do jogador") eq(emitted[#emitted], "mats", "sinal")
M.Set("mats", "Materials needed: {mats}.") eq(db().text.mats, nil, "igual ao padrao nao fica salvo")
M.Set("mats", "") eq(M.Get("mats"), "", "vazio = desligada")
M.Reset("mats") eq(M.Get("mats"), "Materials needed: {mats}.", "volta ao padrao")
M.Set("mats", "a") M.Set("book", "b") M.Reset() eq(next(db().text), nil, "restaura todas")
eq(M.Set("naoexiste", "x"), false, "chave estranha") eq(M.Get("naoexiste"), "", "chave estranha vazia")
M.Set("mats", ("é"):rep(900)) ok(#M.Get("mats") <= 1000 and #M.Get("mats") % 2 == 0, "teto sem partir letra") M.Reset()

-- preencher ----------------------------------------------------------------
eq(M.Fill("Hi {name}!", { name = "Ana %1 %d" }), "Hi Ana %1 %d!", "%1 no nome e literal")
eq(M.Fill("a {ask:Which?} b", {}), "a Which? b", "ask ligado")
eq(M.Fill("a. {ask:Which one, {name}?}", { ask = true, name = "Ana" }), "a. Which one, Ana?", "ask com etiqueta dentro")
eq(M.Fill("Hello. {ask:Which?}", { ask = false }), "Hello.", "ask desligado")
eq(M.Fill("mats money COST {price}", { price = "5g", mats = "x", money = "y" }), "mats money 5g 5g", "sinonimo so em maiuscula")
eq(M.Fill("MATSX XMATS CUSTOMER_1", { mats = "x", name = "Ana" }), "MATSX XMATS CUSTOMER_1", "sinonimo so palavra inteira")
eq(M.Fill("PROFLINKALT2 PROFLINK", { book = "B", book3 = "C" }), "C B", "o nome mais longo primeiro")
eq(M.Fill("ENCHANT YOUR GEAR", {}), "ENCHANT YOUR GEAR", "sem valor a palavra fica")
local text, missing = M.Fill("Hi {nothing} there", {})
eq(text, "Hi {nothing} there", "desconhecida fica visivel") eq(missing[1], "nothing", "e vai na lista")
eq(M.Fill("{star} WTS {rt1}", {}), "{star} WTS {rt1}", "icones do chat ficam")
eq(M.Fill("{NAME} {Name}", { name = "Ana" }), "Ana Ana", "etiqueta sem caixa")
eq(M.Fill("{mycity} / {place} / {book}", {}), "Orgrimmar / Valley of Honor, Orgrimmar / " .. BOOK, "gerais")
local before = pins M.Preview("greet", "go {pin}") M.Length("{pin}") eq(pins, before, "previa e tamanho nao mexem no mapa")
ok(M.Fill("{pin}", {}):find("worldmap", 1, true), "pin de verdade")
eq(M.Fill("{enchant}", { enchant = 101 }), "|cff71d5ff|Henchant:101|h[Enchant Chest - Greater Stats]|h|r (+4 Stats)", "encanto por id")
eq(M.Fill("{enchant}", { enchant = 102 }), "|cff71d5ff|Henchant:102|h[Enchant Weapon - Crusader]|h|r", "nome do efeito nao repete")
eq(M.Fill("a|b ||c {name}", { name = "x|Hy" }), "a||b ||c x||Hy", "barra solta dobrada")
eq(M.Fill("a\nb\tc", {}), "a b c", "uma linha so")
eq(M.Fill(nil), "", "nil") eq(M.Fill(T.SECRET, T.SECRET), "", "secreto") eq(M.Fill(12), "", "numero")
eq(M.Fill("Hi {name}!", { name = T.SECRET }), "Hi!", "nome secreto sai limpo")
eq(M.Fill("{ {", {}), "{ {", "chave solta") M.Fill(("{ask:"):rep(150), {})
eq(M.Fill("{money}", { money = 125000 }), "12g 50s", "dinheiro curto")
db().shortMoney = false eq(M.Fill("{money}", { money = 125000 }), "12 gold 50 silver", "por extenso")
eq(M.Fill("{money}", { money = 0 }), "0 copper", "zero") db().shortMoney = true
-- todas as etiquetas de uma vez
local all = "{name}{book}{book2}{book3}{mycity}{place}{pin}{order}{mats}{missing}{received}{enchant}{list}{more}{city}{money}{price}{dest}{item}{ask:q}"
local vars = { name = "Ana", book2 = "b2", book3 = "b3", order = { 102 }, mats = { [16204] = 1 }, missing = "m", received = "r",
    enchant = "e", list = { "l" }, more = "+", city = "c", money = 1, price = "p", dest = "d", item = "i" }
text, missing = M.Fill(all, vars)
eq(#missing, 0, "todas as etiquetas tem valor") ok(not text:find("[{}]"), "nenhuma sobrou")
-- sem livro a frase some, sem deixar "My list:"
book = nil
eq(M.Fill("I couldn't find it. My list: {book}", {}), "I couldn't find it.", "frase do livro sai")
eq(M.Fill("My list: {book}", {}), "", "so o livro: vazio")
eq(M.Length("{book}"), 80, "livro estimado") book = BOOK
eq(M.Length("{book}"), #BOOK, "livro real") eq(M.Length("a|b {pin}"), 4 + 1 + 105, "barra dobrada e pin")
eq(M.Preview("greet", "Hi {foo}")[1], "Hi |cffff4040{foo}|r", "previa pinta de vermelho")

-- listas -------------------------------------------------------------------
local L = function(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local list = recipes[101].reagents
eq(M.Mats(list), "12x " .. L(16204, "Illusion Dust") .. ", 4x " .. L(16203, "Greater Eternal Essence") .. ", 2x " .. L(14344, "Large Brilliant Shard"), "ordem de Mats")
eq(M.Mats({ [14344] = 2, [16204] = 12 }), "12x " .. L(16204, "Illusion Dust") .. ", 2x " .. L(14344, "Large Brilliant Shard"), "mapa id -> n")
eq(M.Mats({ { id = 16204, need = 10, got = 4, missing = 6 } }), "6x " .. L(16204, "Illusion Dust"), "o que falta")
eq(M.Fill("{mats}", { mats = { { id = 16204, need = 10, missing = 6 } } }), "10x " .. L(16204, "Illusion Dust"), "total em {mats}")
eq(M.Mats({}), "no materials", "vazia") eq(M.Mats("x"), "no materials", "tipo errado")
eq(M.Mats({ { id = 16204, count = 0 }, { id = "a" }, T.SECRET, false }), "no materials", "lixo na lista")
db().plainMats = true eq(M.Mats({ [16204] = 1 }), "1x Illusion Dust", "nome simples")
db().lower = true eq(M.Mats({ [16204] = 1 }), "1x illusion dust", "minuscula")
db().plainMats = false eq(M.Mats({ [16204] = 1 }), "1x " .. L(16204, "Illusion Dust"), "minuscula nao mexe em link")
db().lower = false
db().plainEnchants = true eq(M.Links(101), "Enchant Chest - Greater Stats (+4 Stats)", "encanto simples") db().plainEnchants = false
eq(M.Links(nil), "", "sem id") eq(M.Links(999), "#999", "id sem ficha")
eq(M.List("Materials", list)[1]:sub(1, 15), "Materials: 12x ", "lista com titulo")
eq(#M.List("x", {}), 0, "lista vazia sem linha")
db().onePerLine = true
eq(#M.List("Materials", list), 4, "um por linha: cabecalho + 3") eq(M.List("Materials", list)[1], "Materials:", "cabecalho")
db().onePerLine = false

-- corte --------------------------------------------------------------------
local links = {}
for i = 1, 14 do links[i] = i .. "x " .. L(16000 + i, "Some Long Material Name") end
local lines = M.Split("Materials needed: " .. table.concat(links, ", ") .. ".")
ok(#lines > 3, "varias linhas")
local count = 0
for i, l in ipairs(lines) do
    ok(#l <= 255, "linha cabe") eq(l:sub(1, 18), "Materials needed: ", "rotulo repetido " .. i)
    local _, h = l:gsub("|Hitem", "") local _, r = l:gsub("%]|h|r", "") eq(h, r, "link inteiro")
    count = count + h
end
eq(count, 14, "nenhum link perdido")
for _, l in ipairs(M.Split(("ação "):rep(120))) do
    ok(#l <= 255, "utf8 cabe") ok(not l:find("^[\128-\191]"), "nao comeca no meio da letra")
    ok(l:find("ação$") ~= nil, "nao corta palavra")
end
for _, l in ipairs(M.Split(("é"):rep(400))) do eq(#l % 2, 0, "palavra sem fim nao parte letra") end
local words = {}
for i = 1, 90 do words[i] = "word" .. i end
eq(table.concat(M.Split(table.concat(words, " ")), " "), table.concat(words, " "), "nada perdido")
eq(#M.Split(("a"):rep(255)), 1, "255 cabe") eq(#M.Split(("a"):rep(256)), 2, "256 nao")
eq(#M.Split(""), 0, "vazio") eq(#M.Split(nil), 0, "nil") eq(#M.Split(T.SECRET), 0, "secreto")
for _, l in ipairs(M.Split(("|"):rep(300))) do local _, p = l:gsub("|", "") eq(p % 2, 0, "barra dobrada inteira") end
eq(M.Split("|cffffffff|Hitem:1:" .. ("9"):rep(300) .. "|h[Big]|h|r")[1], "[Big]", "link gigante vira nome")
for _, l in ipairs(M.Split("Hi there, " .. ("lorem ipsum "):rep(20), 60)) do ok(#l <= 60, "limite pedido") end
math.randomseed(7)
for _ = 1, 200 do
    local b = {}
    for i = 1, 400 do b[i] = string.char(math.random(0, 255)) end
    for _, l in ipairs(M.Split(table.concat(b))) do if #l > 255 then error("linha grande com bytes ao acaso") end end
end

-- rota ---------------------------------------------------------------------
local ana = { name = "Ana Maria" }
reset()
local sent, why = M.Send("trade", "GRUPO", { name = "Ana Maria" }) eq(sent, false, "sem grupo") eq(why, "sem para quem mandar", "motivo")
eq((M.Send("trade", "GUILDA")), false, "sem guilda")
M.Send("mats", ana, { mats = list }) eq(last().kind, "WHISPER", "fora do grupo: sussurro") eq(last().target, "Ana Maria", "nome com espaco")
reset() group = "PARTY" inGroup["ana maria"] = true
M.Send("mats", ana, { mats = { [16204] = 1 } }) eq(last().kind, "PARTY", "no grupo") eq(last().text:sub(1, 11), "Ana Maria: ", "com o nome")
reset() M.Send("welcome", ana, nil, { route = "auto" }) eq(last().text:sub(1, 7), "Welcome", "a frase ja tem o nome")
reset() M.Send("welcome", ana, { name = "Ana" }) eq(last().text:sub(1, 8), "Welcome,", "so o primeiro nome tambem vale")
reset() M.Say(ana, "ok {foo} {star}") eq(last().text, "Ana Maria: ok {star}", "Say nunca manda etiqueta crua")
reset() group = "RAID" M.Send("mats", ana, { mats = list }) eq(last().kind, "RAID", "raide")
reset() group = "INSTANCE_CHAT" M.Say("GRUPO", "oi") eq(last().kind, "INSTANCE_CHAT", "instancia")
reset() group = "PARTY" db().whisperMats = true M.Send("mats", ana, { mats = list }) eq(last().kind, "WHISPER", "prefere sussurro") db().whisperMats = false
reset() M.Send("mats", ana, { mats = list }, { route = "sussurro" }) eq(last().kind, "WHISPER", "rota sussurro")
reset() M.Send("mats", ana, { mats = list }, { prefix = false }) eq(last().text:sub(1, 9), "Materials", "sem prefixo")
reset() M.Say(ana, { "um", "dois" }) eq(last().text, "Ana Maria: um", "Say no grupo leva o nome") T.advance(2.1) eq(last().text, "dois", "so na primeira linha")
reset() group = nil inGroup = {}
M.Send("mats", ana, { mats = list }, { route = "grupo" }) eq(last().kind, "WHISPER", "rota grupo sem grupo: sussurro")

-- mandar -------------------------------------------------------------------
reset()
M.Set("closing", "  ") sent, why = M.Send("closing", ana) eq(sent, false, "modelo vazio nao vai") eq(why, "mensagem desligada", "motivo") M.Reset("closing")
eq(select(2, M.Send("nada", ana)), "mensagem desconhecida", "chave errada")
M.Send("greet", ana) ok(last().text:find("Which enchant", 1, true), "pergunta quando nada foi dito")
reset() orders["ana maria"] = { key = "ana maria", ids = { 101 } } M.Send("greet", ana) ok(not last().text:find("Which", 1, true), "sem pergunta quando ja disse")
reset() orders = {} M.Send("closing", ana, {}, { text = "Hi {name} {foo}!" }) eq(last().text, "Hi Ana Maria!", "etiqueta desconhecida sai ao mandar")
reset() book = nil
eq((M.Send("book", ana)), false, "so o link e sem link: nao manda") ok(said("Link do livro"), "avisa") T.printed = {}
M.Send("cmdNone", ana) eq(last().text, "I couldn't find that enchant.", "sem a frase do livro") ok(not said("Link do livro"), "avisa uma vez por sessao")
book = BOOK
reset() before = pins M.Send("closing", ana, {}, { text = "{pin} MAPPIN" }) eq(pins, before + 1, "um ponto no mapa por mensagem")
reset() M.Send("closing", ana, {}, { delay = 5 }) eq(#T.sent, 0, "espera") T.advance(5.1) eq(#T.sent, 1, "mandou depois")
reset() M.Send("closing", ana, {}, { text = "!book !x", reply = true }) eq(last().text, "book !x", "resposta nunca comeca com !")

-- repetida
reset() ok(M.Send("closing", ana), "primeira") eq(select(2, M.Send("closing", ana)), "repetida", "clique duplo")
ok(M.Send("closing", { name = "Bia Lu" }), "outra pessoa pode") T.advance(6) ok(M.Send("closing", ana), "depois pode")

-- fila e eco ---------------------------------------------------------------
reset()
M.Say(ana, { "l1", "l2", "l3", "l4", "l5" })
eq(#T.sent, 1, "uma por vez") echo("l1", "Ana Maria-Forever") eq(last().text, "l2", "eco solta") echo("l2", "Ana") echo("l3", "Ana Maria")
eq(#T.sent, 3, "rajada de 3") T.advance(0.3) eq(#T.sent, 3, "espera 0,35") T.advance(0.2) eq(last().text, "l4", "quarta")
echo("l4", "Outra Pessoa") eq(#T.sent, 4, "eco de outro nao solta") T.advance(2.1) eq(last().text, "l5", "2 s sem eco: segue")
-- eco atrasado nao adianta a fila
reset()
M.Say(ana, { "a1", "a2", "a3" }) T.advance(2.1) eq(last().text, "a2", "a1 passou do tempo")
echo("a1", "Ana Maria") eq(#T.sent, 2, "eco velho nao solta a a3") echo("a2", "Ana Maria") eq(last().text, "a3", "ordem mantida")
echo(T.SECRET, T.SECRET) T.fire("CHAT_MSG_SYSTEM", T.SECRET)
-- eco de grupo pelo GUID
reset() group = "PARTY" M.Say("GRUPO", { "g1", "g2" })
T.fire("CHAT_MSG_PARTY", "g1", "Outro", "", "", "", "", 0, 0, "", 0, 1, "Player-9-9") eq(#T.sent, 1, "GUID alheio")
T.fire("CHAT_MSG_PARTY_LEADER", "g1", "Azr", "", "", "", "", 0, 0, "", 0, 1, "Player-1-0001") eq(#T.sent, 2, "meu GUID") group = nil
-- nao encontrado
reset() orders["ana maria"] = { key = "ana maria" }
local touched NS.Listen("PEDIDOS", function(_, k) touched = k end)
M.Say(ana, { "n1", "n2" }) M.Say({ name = "Bia Lu" }, "b1")
eq(M.NotFoundName("No player named 'Ana Maria' is currently playing."), "Ana Maria", "le o nome")
T.fire("CHAT_MSG_SYSTEM", "No player named 'Ana Maria' is currently playing.")
eq(last().text, "b1", "pula pro proximo") eq(#T.sent, 2, "resto dele cai")
eq(orders["ana maria"].notice, "jogador não encontrado", "aviso no pedido") eq(touched, "ana maria", "avisa a tela") orders = {}
-- recusada
reset() refuse = true M.Say(ana, { "r1", "r2" }) ok(said("recusou"), "avisa a recusa") eq(boxText, "r1", "manual fica pronta na caixa") T.advance(5) eq(#T.sent, 0, "resto cai")
refuse = false
-- teto da fila
reset()
for i = 1, 70 do M.Say({ name = "P" .. i }, "auto" .. i, { auto = true }) end
ok(M.Say(ana, "minha"), "a manual entra tirando automatica")
reset() T.advance(400)
for i = 1, 61 do sent = M.Say(ana, "m" .. i) end
ok(sent, "61: uma saiu, 60 na fila") sent, why = M.Say(ana, "m62") eq(sent, false, "cheia so de manuais") eq(why, "fila de mensagens cheia", "motivo")
T.advance(200)

-- itens carregando ---------------------------------------------------------
reset() T.items[14344].unloaded = true
T.advance(1) local NS2 = NS
local fresh = { [14344] = 2 }
-- o cache do nucleo ja conhece 14344: usa itens novos
T.item(12811, { name = "Righteous Orb", unloaded = true })
ok(M.Send("mats", ana, { mats = { [12811] = 1 } }), "aceita e espera") eq(#T.sent, 0, "nunca meia lista")
T.items[12811].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", 12811) T.advance(0.1)
ok(last() and last().text:find("[Righteous Orb]", 1, true), "manda quando carrega")
reset() M.Send("mats", ana, { mats = { [11178] = 1 } }) T.advance(2.2)
eq(#T.sent, 0, "manual nao manda pela metade") ok(said("tente de novo"), "e avisa")
reset() M.Send("mats", ana, { mats = { [11178] = 1 } }, { auto = true }) T.advance(2.2)
eq(last().text, "Materials needed: 1x Large Radiant Shard.", "automatica usa o nome em ingles")

-- intervalo entre sussurros automaticos ------------------------------------
reset()
ok(M.Send("invite", ana, nil, { auto = true }), "convite") ok(M.WhisperedRecently("ana  maria-Forever"), "sussurrei ha pouco")
eq(select(2, M.Send("full", ana, nil, { auto = true })), "já avisei este jogador há pouco", "dentro de 3 min")
ok(M.Send("qUnknown", ana, nil, { auto = true, reply = true }), "resposta nao conta")
ok(M.Send("full", ana), "manual sempre pode") T.advance(170) eq((M.Send("full", ana, nil, { auto = true })), false, "2:50")
T.advance(15) ok(M.Send("full", ana, nil, { auto = true }), "3:05") ok(not M.WhisperedRecently("Bia Lu"), "outra pessoa")
db().gap = 0 T.advance(4) eq((M.Send("invite", ana, nil, { auto = true })), false, "piso de 5 s") T.advance(2) ok(M.Send("invite", ana, nil, { auto = true }), "6 s") db().gap = 3
-- contagem em 5 min
reset() eq(M.WhisperCount(), 0, "janela limpa")
for i = 1, 130 do M.Send("invite", { name = "C" .. i }, nil, { auto = true }) T.advance(2.1) end
ok(M.WhisperCount() <= 92 and M.WhisperCount() >= 85, "para perto de 90: " .. M.WhisperCount())
local warns = 0 for _, l in ipairs(T.printed) do if l:find("Muitos sussurros", 1, true) then warns = warns + 1 end end
eq(warns, 1, "um aviso so") eq(select(2, M.Send("invite", { name = "Zed" }, nil, { auto = true })), "sussurros demais, esperando baixar", "parado")
ok(M.Send("closing", { name = "Zed" }), "manual continua") T.advance(301) ok(M.Send("invite", { name = "Zed" }, nil, { auto = true }), "volta")

-- chat bloqueado -----------------------------------------------------------
reset() locked = true
eq(select(2, M.Send("closing", ana)), "o chat está bloqueado agora", "manual avisa na hora")
ok(M.Send("invite", ana, nil, { auto = true }), "automatica espera") T.advance(30) eq(#T.sent, 0, "ainda nao") locked = false T.advance(1.1) eq(#T.sent, 1, "liberou, mandou")
reset() locked = true M.Send("invite", ana, nil, { auto = true }) T.advance(62) locked = false T.advance(5)
eq(#T.sent, 0, "passou de 60 s: descarta") ok(said("ficou bloqueado"), "com aviso") ok(M.Send("invite", ana, nil, { auto = true }), "e nao gasta a vez da pessoa")
reset() M.Say(ana, { "k1", "k2" }) locked = true echo("k1", "Ana Maria") ok(said("bloqueado agora"), "manual na fila avisa") locked = false T.advance(3) eq(#T.sent, 1, "e sai da fila")

-- publicar (clique) --------------------------------------------------------
reset()
ok(M.Post("hello", "YELL"), "grita") eq(last().kind, "YELL", "tipo") eq(select(2, M.Post("hi", "SAY")), "um envio por clique", "um por clique")
T.advance(0.1) ok(M.Post("hi", "say"), "minuscula vale") T.advance(0.1) ok(M.Post("wts", 2), "canal") eq(last().kind, "CHANNEL", "canal") eq(last().target, 2, "numero")
T.advance(0.1) ok(M.Post("wts2", "2"), "canal em texto") eq(select(2, M.Post("x", 7)), "canal não disponível", "canal fechado")
eq(select(2, M.Post("x", "banana")), "canal desconhecido", "lugar errado") eq((M.Post("x", nil)), false, "sem lugar") eq((M.Post("x", T.SECRET)), false, "secreto")
T.advance(1) ok(select(2, M.Post(("a"):rep(260), "SAY")):find("5", 1, true), "diz quanto passou") eq((M.Post("", "SAY")), false, "vazio")
eq((M.Post("x", "GUILD")), false, "sem guilda") guild = true ok(M.Post("g", "GUILD"), "guilda") guild = false T.advance(3)
eq((M.Post("x", "RAID")), false, "sem grupo") locked = true eq((M.Post("zz", "SAY")), false, "bloqueado") locked = false
ok(M.SentByMe("hello"), "sei que fui eu") ok(not M.SentByMe("outra"), "outra nao") eq(M.SentByMe(T.SECRET), false, "secreto") T.advance(301) ok(not M.SentByMe("hello"), "esquece em 5 min")
boxText = nil ok(M.Post("na caixa", "caixa"), "caixa") eq(boxText, "na caixa", "abre")
local inserted boxOpen = { Insert = function(_, t) inserted = t end } M.Post("junto", "caixa") eq(inserted, "junto", "poe na caixa aberta") boxOpen = nil
local places = M.Places() eq(#places, 8, "5 fixos + 3 canais") eq(places[7].key, 2, "canal 2") eq(places[7].label, "2. Trade - City", "nome") eq(places[8].enabled, false, "desligado") eq(places[4].enabled, false, "sem grupo")

-- comandos
reset() NS.RunSlash("mensagem Hi {name} {foo}") eq(last().target, "Azr Teste", "sussurra pra mim") ok(said("foo"), "diz o que ficou sem valor")
boxText = nil NS.RunSlash("livro") ok(boxText and boxText:find(BOOK, 1, true), "livro na caixa") NS.RunSlash("livro yell") eq(last().kind, "YELL", "livro gritado")
reset()

-- banco estragado ----------------------------------------------------------
EncantadorDB.msg.text = "lixo" NS.dbTable = nil eq(M.Get("invite"):sub(1, 2), "Hi", "tabela de textos volta")
EncantadorDB.msg.text = { invite = 5, mats = {}, full = false } eq(M.Get("invite"):sub(1, 2), "Hi", "numero vira padrao") ok(#M.Preview("mats") > 0, "tabela vira padrao")
EncantadorDB.msg = 7 NS.dbTable = nil ok(M.Send("closing", ana), "secao inteira errada")
EncantadorDB.msg.gap = "x" NS.dbTable = nil ok(M.WhisperedRecently("Ana Maria"), "gap errado volta a 3")
-- o jogador tem a vez: a automatica espera quem digitou e para quando o jogo reclama do ritmo
do
    ERR_CHAT_THROTTLED = "The number of messages that can be sent is limited, please wait to send another message."
    reset() C_ChatInfo.SendChatMessage("oi guilda", "GUILD")
    local n = #T.sent
    ok(M.Send("greet", "Vera", nil, { auto = true }), "automatica entra na fila") eq(#T.sent, n, "nao disputa com a mensagem do jogador")
    T.advance(2.1) eq(#T.sent, n + 1, "sai depois da vez dele") echo(last().text, "Vera")
    reset() T.fire("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED) n = #T.sent
    M.Send("greet", "Wanda", nil, { auto = true }) T.advance(5) eq(#T.sent, n, "limite do jogo: automatica parada") T.advance(6) eq(#T.sent, n + 1, "volta depois")
    echo(last().text, "Wanda")
    reset() C_ChatInfo.SendChatMessage("oi", "WHISPER", nil, "Xuxa") ok(M.PlayerWhispered("Xuxa"), "sabe com quem o jogador falou")
    ok(not M.PlayerWhispered("Yara"), "so com quem falou") T.advance(20) ok(not M.PlayerWhispered("Xuxa"), "esquece depois") reset()
    M.Send("greet", "Zeca", nil, { auto = true }) ok(not M.PlayerWhispered("Zeca"), "mensagem do add-on nao conta como dele") echo(last().text, "Zeca")
end
-- sem os outros modulos
NS.People, NS.Group, NS.Orders, NS.City, NS.Prof = nil, nil, nil, nil, nil
reset() ok(M.Send("greet", ana), "sem modulos") eq(last().text:sub(1, 13), "Hi Ana Maria!", "nome mesmo assim")
eq(M.Links(5), "#5", "encanto sem Prof") ok(#M.Preview("order") > 0, "previa sem Prof")
T.done("msg")
