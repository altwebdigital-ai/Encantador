-- Encantador - mensagens pros outros jogadores: modelos editaveis, variaveis,
-- corte em linhas de 255 e uma fila de envio unica e em ordem.
--
-- Quem usa:
--   Msg.Send("recipe", { name = "Ana Maria" }, { enchant = 20034, mats = lista }, { auto = true })
--   Msg.Say("GRUPO", { "linha pronta" })
--   Msg.Post(texto, "YELL")      SO DENTRO DE UM CLIQUE OU TECLA (nunca de relogio)
--
-- vars: texto, numero ou LISTA. Passe lista (nao texto) quando houver item:
--   mats / missing / received = { { id, count|need|missing }, ... } ou { [itemID] = n }
--   order / list              = { spellID | "texto" | { id, count }, ... }
--   enchant = spellID ou texto; money / price = cobre ou texto
-- So com lista da pra esperar o nome do item carregar antes de mandar.
-- opts alem da spec: text = usa este texto no lugar do modelo; reply = true =
-- resposta a pergunta ou comando (sem o intervalo por pessoa, nunca comeca com "!").
--
-- O motivo de uma recusa volta em portugues (mostrar com NS.T).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Msg = {}
NS.Msg = Msg

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, min, max = math.floor, math.min, math.max

local LIMIT, TARGET = 255, 240      -- o chat corta em 255; a linha mira 240
local MIN_BREAK = 40                -- nao quebra linha antes disto
local LABEL_MAX = 60                -- rotulo de lista repetido na linha seguinte
local TEXT_MAX = 1000               -- modelo salvo
local QUEUE_MAX = 60
local ECHO_WAIT = 2                 -- s esperando o eco da linha anterior
local BURST, BURST_GAP, BURST_IDLE = 3, 0.35, 1.5
-- O limite de mensagens do jogo e um so para tudo (sussurro, guilda, grupo): a
-- automatica vai devagar e da a vez a quem digita, senao a mensagem do jogador e recusada.
local AUTO_GAP, PLAYER_FIRST, THROTTLE_WAIT = 0.8, 2, 10
local ITEM_WAIT = 2
local LOCK_WAIT = 60
local SENT_KEEP = 300
local COUNT_WINDOW, COUNT_WARN, COUNT_STOP = 300, 60, 90
local DUP_AUTO, DUP_HAND = 5, 3     -- mesmo texto pra mesma pessoa
local BOOK_GUESS, PIN_GUESS = 80, 105

NS.Defaults("msg", {
    text = {}, plainMats = false, plainEnchants = false, lower = false, onePerLine = false,
    whisperMats = false, shortMoney = true, gap = 3, spamWarn = true, greetBook = true,
})

-------------------------------------------------------------------------------
-- Modelos. Texto padrao em ingles, nosso; o jogador edita em Mensagens.
-------------------------------------------------------------------------------
local GENERAL_TAGS = { "name", "book", "book2", "book3", "mycity", "place", "pin" }

local G_INVITE, G_ORDER, G_LINKS = "Convite", "Pedido e materiais", "Links e comandos"
local G_ASK, G_PAY, G_MAGE, G_AD = "Perguntas", "Pagamento", "Mago", "Anúncio"

local DEFS, ORDER = {}, {}
local function Def(key, group, tags, title, when, text)
    DEFS[key] = { key = key, group = group, tags = tags, title = title, when = when, text = text }
    ORDER[#ORDER + 1] = key
end

Def("greet", G_INVITE, { "ask" }, "Saudação", "botão Mensagem, sem pedido montado",
    "Hi {name}! I'm an enchanter, happy to help. {ask:Which enchant would you like?}")
Def("invite", G_INVITE, {}, "Convite enviado", "depois de um convite feito pelo addon",
    "Hi {name}, invite sent! Open trade with me when you're ready.")
Def("inviteFail", G_INVITE, {}, "Já está em grupo", "o convidado já está em outro grupo",
    "Hi {name}, you're in another group right now. Whisper me when you're free and I'll enchant for you.")
Def("full", G_INVITE, {}, "Grupo cheio", "meu grupo está cheio",
    "Sorry {name}, my group is full at the moment. I'll invite you when a spot opens.")
Def("welcome", G_INVITE, {}, "Boas-vindas", "o cliente entrou no meu grupo",
    "Welcome, {name}! Open trade whenever you're ready.")
Def("otherCity", G_INVITE, { "city" }, "Outra cidade", "o cliente está em outra cidade",
    "I'm enchanting in {mycity} and it looks like you're in {city}. Come by if you'd like!")
Def("specific", G_INVITE, { "enchant" }, "Gatilho específico", "texto padrão de um gatilho específico",
    "Hi {name}! I can do {enchant}, invite on the way.")

Def("trade", G_ORDER, {}, "Troca aberta", "a janela de troca abriu (chat do grupo)",
    "Trading with {name} now.")
Def("order", G_ORDER, { "order" }, "Resumo do pedido", "lista do que foi pedido",
    "Your order: {order}.")
Def("mats", G_ORDER, { "mats" }, "Materiais", "total de materiais do pedido",
    "Materials needed: {mats}.")
Def("closing", G_ORDER, {}, "Fecho do resumo", "última linha do resumo do pedido",
    "Put your item in the bottom slot of the trade and I'll do the rest.")
Def("missing", G_ORDER, { "missing" }, "Falta material", "o que ainda falta chegar",
    "Still missing: {missing}.")
Def("received", G_ORDER, { "received" }, "Material recebido", "o que já chegou",
    "Received so far: {received}.")
Def("barMissing", G_ORDER, { "enchant", "missing" }, "Falta material na troca", "clique na barra da troca sem ter os materiais",
    "For {enchant} I still need {missing}.")
Def("partial", G_ORDER, { "missing" }, "Só parte do pedido", "só dá para fazer uma parte do pedido",
    "I can help, but I don't have an enchant for: {missing}.")
Def("noMats", G_ORDER, {}, "Sem materiais", "texto usado quando a receita não tem materiais",
    "no materials")

Def("book", G_LINKS, {}, "Meu livro", "link da profissão",
    "Here is everything I can enchant: {book}")
Def("recipe", G_LINKS, { "enchant", "mats" }, "Um encantamento", "um encantamento e os materiais dele",
    "{enchant} takes {mats}.")
Def("cmdMats", G_LINKS, { "enchant", "mats" }, "Resposta a um comando", "!fiery: o encantamento e os materiais",
    "{enchant} materials: {mats}")
Def("cmdPrice", G_LINKS, { "price" }, "Meu preço", "última linha da resposta a um comando, com preço definido",
    "My price: {price}.")
Def("cmdFree", G_LINKS, {}, "Sem preço definido", "última linha da resposta a um comando, sem preço",
    "No fixed price, tips are up to you.")
Def("cmdHelp", G_LINKS, {}, "Comando !help", "resposta ao !help",
    "Whisper me ! plus an enchant, for example !crusader, and I'll tell you the materials. !book shows my whole list.")
Def("cmdNone", G_LINKS, {}, "Comando não entendido", "o texto depois do ! não foi reconhecido",
    "I couldn't find that enchant. My list: {book}")
Def("cmdMaybe", G_LINKS, { "list", "more" }, "Comando com várias opções", "mais de um encantamento serve",
    "Which one do you mean: {list}{more}?")
Def("cmdOther", G_LINKS, { "enchant", "list" }, "Comando que não consigo fazer", "conheço o encantamento, mas não posso fazer agora",
    "I don't have {enchant}. For the same slot I can do: {list}.")
Def("loading", G_LINKS, {}, "Nomes carregando", "os nomes dos itens ainda não carregaram",
    "One moment, I'm still loading the names. Please ask me again.")

Def("qPrice", G_ASK, { "enchant", "price", "mats" }, "Preço", "perguntou o preço, com preço definido",
    "{enchant} is {price} plus materials ({mats}).")
Def("qCan", G_ASK, { "enchant", "mats" }, "Consigo fazer", "perguntou se eu faço, sem preço definido",
    "Yes, I can do {enchant}. Materials: {mats}.")
Def("qFree", G_ASK, { "enchant", "mats" }, "Sem preço fixo", "perguntou o preço, sem preço definido",
    "No fixed price for {enchant}, tips are up to you. Materials: {mats}.")
Def("qMats", G_ASK, { "enchant", "mats" }, "Quais materiais", "perguntou os materiais",
    "{enchant} takes {mats}.")
Def("qNotLearned", G_ASK, { "enchant" }, "Não aprendi", "perguntou de um encantamento que não tenho",
    "I haven't learned {enchant} yet, sorry. My list: {book}")
Def("qNoBop", G_ASK, { "enchant", "missing" }, "Falta material preso", "falta um material que não se troca",
    "I'm out of {missing} for {enchant} right now, sorry.")
Def("qUnknown", G_ASK, {}, "Qual encantamento?", "pergunta sem encantamento claro",
    "Which enchant do you have in mind? My list: {book}")
Def("qUnknownPrice", G_ASK, { "price" }, "Qual encantamento? (com preço)", "pergunta sem encantamento claro, com preço padrão",
    "I usually charge {price} plus materials. Which enchant do you need?")

Def("thanks", G_PAY, { "money" }, "Obrigado", "pagamento recebido",
    "Thank you, {name}! {money} is very kind.")

Def("magePortal", G_MAGE, { "dest" }, "Portal", "convite para um portal",
    "Hi {name}, invite sent for a portal to {dest}.")
Def("mageFood", G_MAGE, { "item" }, "Comida e água", "convite para comida ou água",
    "Hi {name}, invite sent. I'll make you some {item}.")

Def("adText", G_AD, { "lista" }, "Anúncio escrito", "texto do anúncio escrito por mim",
    "LFW Enchanter! Your mats, tips welcome. Whisper me the enchant you need. {book}")
Def("adTail", G_AD, {}, "Fim do anúncio", "fim do anúncio montado pelos favoritos",
    "whisper me!")
Def("adMore", G_AD, {}, "Anúncio cortado", "quando o anúncio não coube inteiro",
    "and more")

-- palavras antigas em maiuscula que o jogador pode ter colado
local SYNONYM = {
    CUSTOMER = "name", MONEY = "money", ENCHANT = "enchant", COST = "price", MATS = "mats",
    MISSING = "missing", LOCATION = "place", MAPPIN = "pin",
    PROFLINK = "book", PROFLINKALT = "book2", PROFLINKALT2 = "book3",
}

-- {star}, {rt1}... sao do proprio chat do jogo: ficam como estao
local RAID_ICON = { star = true, circle = true, coin = true, diamond = true, triangle = true, moon = true,
    square = true, cross = true, x = true, skull = true }
for i = 1, 8 do RAID_ICON["rt" .. i] = true end

-- mensagens automaticas pra estranhos: respeitam o intervalo por pessoa
local STRANGER = { invite = true, inviteFail = true, full = true, otherCity = true, specific = true,
    magePortal = true, mageFood = true }

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Opt() return NS.DB().msg end

-- Chama NS[mod][fn] se existir; o erro vai pro registro e volta nil.
local function Ask(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b = NS.Safe(f, ...)
    if ok then return a, b end
    return nil
end

-- Funcao do jogo que devolve sim/nao
local function Game(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return false end
    return v and true or false
end

local function Str(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Num(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v ~= v or v >= math.huge or v <= -math.huge then return nil end
    return v
end

local function ID(v)
    v = Num(v)
    return v and v > 0 and v == floor(v) and v or nil
end

local function Lower(s)
    return Str(Ask("Vocab", "Lower", s)) or s:lower()
end

local function KeyOf(name)
    return Str(Ask("People", "Key", name))
        or strtrim(((NS.ShortName(name) or name):gsub("%s+", " "))):lower()
end

local function Same(a, b)
    if NS.People and NS.People.Same then return Ask("People", "Same", a, b) == true end
    return NS.SameName(a, b)
end

local function Display(name)
    return Str(Ask("People", "Display", name)) or NS.ShortName(name) or name
end

-------------------------------------------------------------------------------
-- Links e barra vertical
-------------------------------------------------------------------------------
-- Fim do link que comeca em i, ou nil. Link inteiro = cor opcional + |H..|h[..]|h
local function LinkAt(s, i)
    if s:byte(i) ~= 124 then return nil end
    local _, e = s:find("^|c%x%x%x%x%x%x%x%x", i)
    if not e then _, e = s:find("^|cn[^|:]*:", i) end
    local h = e and e + 1 or i
    if s:sub(h, h + 1) ~= "|H" then return nil end
    local a = s:find("|h", h + 2, true)
    local b = a and s:find("|h", a + 2, true)
    if not b then return nil end
    local other = s:find("|H", h + 2, true)
    if other and other < b then return nil end      -- link quebrado, outro comeca antes
    local last = b + 1
    if e and s:sub(last + 1, last + 2) == "|r" then last = last + 2 end
    return last
end

-- Uma linha, sem caractere de controle, barra solta dobrada, link intacto.
-- Pode passar duas vezes: a segunda nao muda nada.
local function Clean(s)
    s = tostring(s or ""):gsub("%c+", " ")
    if not s:find("|", 1, true) then return s end
    local out, i = {}, 1
    while i <= #s do
        local p = s:find("|", i, true)
        if not p then
            out[#out + 1] = s:sub(i)
            break
        end
        out[#out + 1] = s:sub(i, p - 1)
        local e = LinkAt(s, p)
        if e then
            out[#out + 1] = s:sub(p, e)
            i = e + 1
        else
            out[#out + 1] = "||"
            i = s:sub(p + 1, p + 1) == "|" and p + 2 or p + 1
        end
    end
    return table.concat(out)
end

-- Proximo pedaco que nao pode ser cortado: link, "||" ou letra UTF-8.
local function AtomEnd(s, i)
    local e = LinkAt(s, i)
    if e then return e end
    if s:sub(i, i + 1) == "||" then return i + 1 end
    e = i
    if (s:byte(i) or 0) >= 192 then
        while e - i < 3 do
            local b = s:byte(e + 1)
            if not b or b < 128 or b > 191 then break end
            e = e + 1
        end
    end
    return e
end

-- Corta em no maximo n bytes sem partir letra nem link.
local function Cap(s, n)
    if #s <= n then return s end
    local i = 1
    while i <= #s do
        local e = AtomEnd(s, i)
        if e > n then break end
        i = e + 1
    end
    return s:sub(1, i - 1)
end

-- Mesmo tamanho do texto, com cada link trocado por \2 e cada "||" por \3:
-- da pra procurar virgula, espaco e rotulo sem olhar dentro do link.
local function Mask(s)
    if not s:find("|", 1, true) then return s end
    local out, i = {}, 1
    while i <= #s do
        local p = s:find("|", i, true)
        if not p then
            out[#out + 1] = s:sub(i)
            break
        end
        out[#out + 1] = s:sub(i, p - 1)
        local e = LinkAt(s, p)
        if e then
            out[#out + 1] = ("\2"):rep(e - p + 1)
        else
            e = s:sub(p + 1, p + 1) == "|" and p + 1 or p
            out[#out + 1] = ("\3"):rep(e - p + 1)
        end
        i = e + 1
    end
    return table.concat(out)
end

-------------------------------------------------------------------------------
-- Corte em linhas
-------------------------------------------------------------------------------
-- A virgula em p separa itens de lista? (o proximo e item, ou o anterior fecha um)
local function IsListComma(mask, p)
    if mask:find("^\2", p + 2) or mask:find("^%d+x ", p + 2) then return true end
    local before = mask:sub(p - 1, p - 1)
    return before == "\2" or before == ")"
end

-- Ultima quebra entre lo e hi. -> fim da linha, comeco da proxima
local function LastBreak(mask, kind, lo, hi)
    local e, n
    if kind == "list" or kind == "comma" then
        local p = mask:find(", ", 1, true)
        while p do
            local last = kind == "list" and p - 1 or p
            if last > hi then break end
            if last >= lo and (kind == "comma" or IsListComma(mask, p)) then e, n = last, p + 2 end
            p = mask:find(", ", p + 1, true)
        end
    elseif kind == "sep" then
        for p in mask:gmatch("()[%.!%?;] ") do
            if p >= lo and p <= hi and p > (e or 0) then e, n = p, p + 2 end
        end
        for p, q in mask:gmatch("() [%-\3]+ ()") do
            if p - 1 >= lo and p - 1 <= hi and p - 1 > (e or 0) then e, n = p - 1, q end
        end
    else
        for p in mask:gmatch("() ") do
            if p - 1 > hi then break end
            if p - 1 >= lo then e, n = p - 1, p + 1 end
        end
    end
    return e, n
end

local function FindBreak(text, mask, target, limit)
    local lo = min(MIN_BREAK, floor(target / 2))
    for _, kind in ipairs({ "list", "sep", "comma", "space" }) do
        local e, n = LastBreak(mask, kind, lo, target)
        if e then return e, n, kind end
    end
    local e, n = LastBreak(mask, "space", lo, limit)
    if not e then e, n = LastBreak(mask, "space", 1, limit) end
    if e then return e, n, "space" end
    -- palavra sem fim: corta entre duas letras
    e = #Cap(text, limit)
    if e < 1 then e = min(limit, #text) end
    return e, e + 1, "forced"
end

-- Rotulo da lista ("Materials needed: ") que fica valendo no fim da linha, ou "".
local function ListLabel(line, mask)
    local colon
    for p in mask:gmatch("(): ") do colon = p end
    if not colon or mask:find("[%.!%?] ", colon) then return "" end
    local from = 1
    for p in mask:sub(1, colon):gmatch("[%.!%?] ()") do from = p end
    local label = line:sub(from, colon + 1)
    if #label > LABEL_MAX or mask:sub(from, colon + 1):find("\2", 1, true) then return "" end
    return label
end

-- msg.onePerLine: cabecalho e um item por linha. nil = nao tem lista no texto.
local function PerLine(text, always)
    local mask = Mask(text)
    local commas = {}
    for p in mask:gmatch("(), ") do
        if IsListComma(mask, p) then commas[#commas + 1] = p end
    end
    if #commas == 0 and not always then return nil end
    local rows, from = {}, 1
    local label
    for p in mask:sub(1, commas[1] or #mask):gmatch("(): ") do label = p end
    if label then
        rows[1] = text:sub(1, label)
        from = label + 2
    end
    for _, p in ipairs(commas) do
        rows[#rows + 1] = text:sub(from, p - 1)
        from = p + 2
    end
    rows[#rows + 1] = text:sub(from)
    return rows
end

-- Link maior que uma linha nao da pra mandar: fica so o nome.
local function ShrinkLinks(text, limit)
    if not text:find("|H", 1, true) then return text end
    local out, i = {}, 1
    while i <= #text do
        local e = LinkAt(text, i)
        if e and e - i + 1 > limit then
            local label = text:sub(i, e):match("|H.-|h(.*)|h") or ""
            label = label:gsub("|A.-|a", ""):gsub("|T.-|t", ""):gsub("|", "")
            out[#out + 1] = Cap(label, limit)
            i = e + 1
        else
            e = e or ((text:find("|", i + 1, true) or #text + 1) - 1)
            out[#out + 1] = text:sub(i, e)
            i = e + 1
        end
    end
    return table.concat(out)
end

local function Cut(text, limit, perLine)
    text = strtrim(ShrinkLinks(Clean(text), limit))
    local lines = {}
    if text == "" then return lines end
    local rows = perLine and PerLine(text, perLine == "sempre")
    if rows then
        for _, row in ipairs(rows) do
            for _, line in ipairs(Cut(row, limit)) do lines[#lines + 1] = line end
        end
        return lines
    end
    local target = min(TARGET, limit)
    while #text > limit do
        local mask = Mask(text)
        local e, n, kind = FindBreak(text, mask, target, limit)
        local line = text:sub(1, e)
        local label = kind == "list" and ListLabel(line, mask:sub(1, e)) or ""
        lines[#lines + 1] = strtrim(line)
        text = label .. text:sub(n):gsub("^%s+", "")
    end
    if text ~= "" then lines[#lines + 1] = text end
    return lines
end

function Msg.Split(text, maxLen)
    local limit = Num(maxLen) or LIMIT
    limit = max(20, min(LIMIT, floor(limit)))
    if text == nil or NS.IsSecret(text) then return {} end
    return Cut(tostring(text), limit)
end

-------------------------------------------------------------------------------
-- Itens e encantamentos em texto
-------------------------------------------------------------------------------
local function MoneyText(copper)
    copper = max(0, floor(copper + 0.5))
    if Opt().shortMoney then return NS.Money(copper) end
    local parts = {}
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    if g > 0 then parts[#parts + 1] = string.format("%d gold", g) end
    if s > 0 then parts[#parts + 1] = string.format("%d silver", s) end
    if c > 0 or #parts == 0 then parts[#parts + 1] = string.format("%d copper", c) end
    return table.concat(parts, " ")
end

-- qual numero de { need, got, missing, count } vale pra cada etiqueta
local COUNT_FIELD = {
    mats = { "count", "need", 2 },
    missing = { "missing", "count", 2 },
    received = { "got", "count", 2 },
}
local COUNT_ANY = { "count", "missing", "need", 2 }

local function CountOf(e, tag)
    for _, k in ipairs(COUNT_FIELD[tag] or COUNT_ANY) do
        local n = Num(e[k])
        if n then return floor(n) end
    end
    return nil
end

-- Lista de materiais em qualquer forma -> { { id, count } | { text }, ... } na
-- ordem de Mats.Order, item repetido somado.
local function MatEntries(list, tag)
    local out, at = {}, {}
    local function Put(id, count, text)
        if text then
            out[#out + 1] = { text = text, order = 1000, pos = #out + 1 }
            return
        end
        id, count = ID(id), Num(count)
        count = count and floor(count)
        if not id or (count and count <= 0) then return end
        if at[id] then
            at[id].count = (at[id].count or 1) + (count or 1)
            return
        end
        at[id] = { id = id, count = count, order = Num(Ask("Mats", "Order", id)) or 999, pos = #out + 1 }
        out[#out + 1] = at[id]
    end
    local ids = {}
    for k, v in pairs(list) do
        if type(k) == "number" and not NS.IsSecret(v) then ids[#ids + 1] = k end
    end
    table.sort(ids)
    for _, k in ipairs(ids) do
        local v = list[k]
        if type(v) == "table" then
            Put(v.id or v[1], CountOf(v, tag))
        elseif type(v) == "string" then
            if v ~= "" then Put(nil, nil, v) end
        elseif type(v) == "number" then
            Put(k, v)
        end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.pos < b.pos
    end)
    return out
end

local function ItemText(id, count)
    local o, info = Opt(), NS.ItemInfo(id)
    local text = info and not o.plainMats and Str(info.link)
    if not text then
        text = (info and Str(info.name)) or Str(Ask("Mats", "Name", id)) or ("item " .. string.format("%d", id))
        if o.lower then text = Lower(text) end
    end
    if count then text = string.format("%dx ", count) .. text end
    return text
end

-- Texto da lista de materiais; "wait" (tabela) recebe os ids ainda sem nome.
local function MatsText(list, tag, wait)
    local parts = {}
    for _, e in ipairs(MatEntries(list, tag)) do
        if e.text then
            parts[#parts + 1] = e.text
        else
            if wait and not NS.ItemInfo(e.id) then wait[#wait + 1] = e.id end
            parts[#parts + 1] = ItemText(e.id, e.count)
        end
    end
    return table.concat(parts, ", ")
end

-- "10x [Illusion Dust], 4x [Large Brilliant Shard]". Lista vazia = modelo noMats.
-- Segundo retorno: false se algum nome ainda nao carregou (ja foi pedido).
function Msg.Mats(list)
    if type(list) ~= "table" or NS.IsSecret(list) then return Msg.Get("noMats"), true end
    local wait = {}
    local text = MatsText(list, nil, wait)
    for _, id in ipairs(wait) do NS.WhenItem(id, function() end) end
    if text == "" then text = Msg.Get("noMats") end
    return text, #wait == 0
end

-- Encantamento: link + efeito curto, ou so o nome com msg.plainEnchants.
function Msg.Links(id)
    id = ID(id)
    if not id then return "" end
    local o = Opt()
    local r = Ask("Prof", "Get", id)
    r = type(r) == "table" and r or {}
    local text = not o.plainEnchants and Str(Ask("Prof", "Link", id))
    local plain = not text
    text = text or Str(r.en) or Str(r.name) or string.format("#%d", id)
    -- efeito que dispara as vezes volta so o nome ("Crusader"): ja esta no link
    local short = Str(Ask("Prof", "Short", id))
    if short and short:find("%d") and not text:lower():find(short:lower(), 1, true) then
        text = text .. " (" .. short .. ")"
    end
    if plain and o.lower then text = Lower(text) end
    return text
end

local function EnchantsText(list)
    local parts = {}
    for _, entry in ipairs(list) do
        local v, n = entry, nil
        if type(entry) == "table" and not NS.IsSecret(entry) then
            v, n = entry.id or entry[1] or entry.text, Num(entry.count or entry.want or entry[2])
        end
        local text = Str(v)
        if not text and ID(v) then text = Msg.Links(v) end
        if text then
            if n and n > 1 then text = string.format("%dx ", n) .. text end
            parts[#parts + 1] = text
        end
    end
    return table.concat(parts, ", ")
end

-- Msg.List("Materials", itens, { kind = "mats"|"encantos", tail = "" }) -> linhas
function Msg.List(title, items, opts)
    opts = type(opts) == "table" and opts or {}
    items = type(items) == "table" and items or {}
    local kind = opts.kind or (type(items[1]) == "number" and "encantos") or "mats"
    local body = kind == "encantos" and EnchantsText(items) or MatsText(items)
    if body == "" then return {} end
    title = strtrim(Str(title) or "")
    if title ~= "" and not title:find("[%.!%?:]$") then title = title .. ":" end
    local text = (title ~= "" and title .. " " or "") .. body .. (Str(opts.tail) or "")
    return Cut(text, LIMIT, Opt().onePerLine)
end

-------------------------------------------------------------------------------
-- Preencher
-------------------------------------------------------------------------------
local function ZoneText()
    local place = Str(Ask("City", "Location"))
    if place then return place end
    if type(GetRealZoneText) ~= "function" then return nil end
    local ok, zone = pcall(GetRealZoneText)
    return ok and Str(zone) or nil
end

local GENERAL = {
    name = function(vars)
        local name = Str(vars.name)
        return name and Display(name)
    end,
    book = function() return Str(Ask("Prof", "Book", 1)) end,
    book2 = function() return Str(Ask("Prof", "Book", 2)) end,
    book3 = function() return Str(Ask("Prof", "Book", 3)) end,
    mycity = function()
        local key = Ask("City", "Mine") or Ask("City", "Here") or Ask("City", "Last")
        return (Str(key) and Str(Ask("City", "Name", key))) or ZoneText()
    end,
    place = ZoneText,
    pin = function() return Str(Ask("City", "Pin")) or ZoneText() end,
}

local LIST_TAG = { mats = "mats", missing = "mats", received = "mats", order = "encantos", list = "encantos" }

-- Valor de uma etiqueta: texto, "" (conhecida e vazia) ou nil (desconhecida aqui).
-- ctx: strip = tira a desconhecida; guess = tamanho estimado; safe = nao mexe no
-- mapa; wait = recebe os ids de item sem nome.
local function Value(tag, vars, ctx)
    local v = vars[tag]
    if NS.IsSecret(v) then return "" end
    if v == nil and tag == "mats" and ID(vars.enchant) then
        local r = Ask("Prof", "Get", vars.enchant)
        v = type(r) == "table" and type(r.reagents) == "table" and r.reagents or nil
    end
    if v == nil or tag == "name" then
        local fn = GENERAL[tag]
        if not fn then return nil end
        if tag == "pin" and ctx.guess then return ("p"):rep(PIN_GUESS) end
        if tag == "pin" and ctx.safe then return "[Map Pin]" end
        local s = fn(vars)
        if not s and ctx.guess and tag:find("^book") then return ("b"):rep(BOOK_GUESS) end
        return s or ""
    end
    if type(v) == "string" then return v end
    if type(v) == "number" then
        if tag == "money" or tag == "price" then return MoneyText(v) end
        if tag == "enchant" then return Msg.Links(v) end
        return tostring(v)
    end
    if type(v) == "table" and LIST_TAG[tag] then
        if LIST_TAG[tag] == "encantos" then return EnchantsText(v) end
        local text = MatsText(v, tag, ctx.wait)
        if text == "" and tag == "mats" then text = Msg.Get("noMats") end
        return text
    end
    return ""
end

local function CloseBrace(text, i)
    local depth = 0
    for p, c in text:sub(i):gmatch("()([{}])") do
        depth = depth + (c == "{" and 1 or -1)
        if depth == 0 then return i + p - 1 end
    end
    return nil
end

local function Parse(text, vars, ctx, parts, missing)
    local lit = {}
    local function Add(part)
        if #lit > 0 then
            parts[#parts + 1] = { s = table.concat(lit), lit = true }
            lit = {}
        end
        parts[#parts + 1] = part
    end
    local function Put(tag, v)
        if v == "" then
            missing[#missing + 1] = tag
            Add({ s = "", gone = true })
        else
            Add({ s = v })
        end
    end

    local i, n = 1, #text
    while i <= n do
        local stop = LinkAt(text, i)
        local c = text:sub(i, i)
        if stop then
            lit[#lit + 1] = text:sub(i, stop)
        elseif c == "{" then
            local close = CloseBrace(text, i)
            local inner = close and text:sub(i + 1, close - 1)
            local ask = inner and inner:match("^[Aa][Ss][Kk]:(.*)$")
            local tag = inner and inner:match("^[%w_]+$")
            tag = tag and tag:lower()
            if ask then
                stop = close
                if vars.ask == false then
                    Add({ s = "", gone = true })
                else
                    Add({ s = "" })
                    Parse(ask, vars, ctx, parts, missing)
                end
            elseif tag and not RAID_ICON[tag] then
                stop = close
                local v = Value(tag, vars, ctx)
                if v then
                    Put(tag, v)
                elseif ctx.strip then
                    Put(tag, "")
                else
                    missing[#missing + 1] = tag
                    Add({ s = "{" .. tag .. "}" })
                end
            else
                lit[#lit + 1] = c
            end
        elseif c:find("%u") and not (i > 1 and text:find("^[%w_]", i - 1)) then
            local word = text:match("^[%w_]+", i)
            stop = i + #word - 1
            -- sem valor aqui, a palavra e so uma palavra ("ENCHANT YOUR GEAR")
            local v = SYNONYM[word] and Value(SYNONYM[word], vars, ctx)
            if v then Put(SYNONYM[word], v) else lit[#lit + 1] = word end
        else
            lit[#lit + 1] = c
        end
        i = (stop or i) + 1
    end
    if #lit > 0 then parts[#parts + 1] = { s = table.concat(lit), lit = true } end
end

-- Etiqueta que saiu nao pode deixar resto feio: "My list: {book}" sem link perde
-- a frase, "Hi {name}!" sem nome vira "Hi!".
local function Join(parts)
    for i, p in ipairs(parts) do
        if p.gone then
            local prev, nxt = parts[i - 1], parts[i + 1]
            local before, after = prev and prev.s or "", nxt and nxt.s or ""
            local ends = after:find("^%s*[%.!%?]") ~= nil
            if not ends and after:find("^%s*$") then
                ends = true
                for j = i + 1, #parts do if parts[j].s:find("%S") then ends = false end end
            end
            if prev and prev.lit and ends and before:find(":%s*$") then
                local cut
                for at in before:gmatch("()[%.!%?]%s") do cut = at end
                local first = true
                for j = 1, i - 2 do if parts[j].s:find("%S") then first = false end end
                if cut or first then
                    prev.s = cut and before:sub(1, cut) or ""
                    if nxt then nxt.s = after:gsub("^%s*[%.!%?]", "") end
                else
                    prev.s = before:gsub("%s*:%s*$", "")
                end
            elseif prev and prev.lit and (after == "" or after:find("^[%s%.,!%?;:]")) then
                prev.s = before:gsub("%s+$", "")
            end
        end
    end
    local out = {}
    for i, p in ipairs(parts) do out[i] = p.s end
    return strtrim(table.concat(out))
end

local function Expand(text, vars, ctx)
    if text == nil or NS.IsSecret(text) or type(text) ~= "string" then return "", {} end
    vars = type(vars) == "table" and not NS.IsSecret(vars) and vars or {}
    local parts, missing = {}, {}
    Parse(text, vars, ctx or {}, parts, missing)
    return Clean(Join(parts)), missing
end

-- Troca as etiquetas. A desconhecida fica visivel no texto; "missing" lista as
-- que ficaram sem valor. {pin} aqui marca o mapa de verdade.
function Msg.Fill(text, vars)
    return Expand(text, vars, {})
end

-- Bytes que o texto ocupa depois de preenchido (o chat aceita 255). Livro que
-- ainda nao foi lido conta 80; ponto no mapa, 105.
function Msg.Length(text, vars)
    local v = { name = "Ana Maria" }
    if type(vars) == "table" and not NS.IsSecret(vars) then
        for k, x in pairs(vars) do v[k] = x end
    end
    return #(Expand(text, v, { guess = true, strip = true }))
end

-------------------------------------------------------------------------------
-- Modelos salvos
-------------------------------------------------------------------------------
function Msg.Get(key)
    local def = DEFS[key]
    if not def then return "" end
    local mine = Opt().text[key]
    if type(mine) == "string" then return mine end
    return def.text
end

function Msg.Set(key, text)
    local def = DEFS[key]
    if not def then return false end
    if text == nil then
        Msg.Reset(key)
        return true
    end
    if NS.IsSecret(text) then return false end
    text = Cap(tostring(text), TEXT_MAX)
    -- igual ao padrao = nunca editado (acompanha o padrao se ele melhorar)
    if text == def.text then text = nil end
    Opt().text[key] = text
    NS.Emit("MENSAGENS", key)
    return true
end

function Msg.Reset(key)
    if key == nil then
        wipe(Opt().text)
    elseif DEFS[key] then
        Opt().text[key] = nil
    else
        return
    end
    NS.Emit("MENSAGENS", key)
end

-- Linhas do editor: titulo e "quando" ja no idioma da tela; default = texto de fabrica.
function Msg.Keys()
    local out = {}
    for _, key in ipairs(ORDER) do
        local d = DEFS[key]
        local tags = {}
        for _, t in ipairs(d.tags) do tags[#tags + 1] = t end
        for _, t in ipairs(GENERAL_TAGS) do tags[#tags + 1] = t end
        out[#out + 1] = { key = key, group = NS.T(d.group), title = NS.T(d.title), when = NS.T(d.when),
            tags = tags, default = d.text }
    end
    return out
end

local function Sample(key)
    local mats = { { id = 16204, count = 12 }, { id = 16203, count = 4 }, { id = 14344, count = 2 } }
    local chest = "[Enchant Chest - Greater Stats] (+4 Stats)"
    return {
        name = "Ana Maria", enchant = chest, order = { chest, "[Enchant Weapon - Crusader]" },
        list = { chest, "[Enchant Chest - Major Health] (+100 HP)" }, more = " +2 more",
        mats = mats, received = mats, missing = key == "partial" and "boots, shield" or mats,
        money = 50000, price = "5g", city = "Ironforge", dest = "Orgrimmar", item = "water",
        lista = "Chest: +4 Stats | Weapon: Crusader",
        book = Str(Ask("Prof", "Book", 1)) or "[Enchanting]",
        book2 = Str(Ask("Prof", "Book", 2)) or "[Alchemy]", book3 = Str(Ask("Prof", "Book", 3)) or "[Tailoring]",
        mycity = GENERAL.mycity() or "Orgrimmar", place = ZoneText() or "Valley of Honor, Orgrimmar",
    }
end

-- Como a mensagem sai, cortada em linhas; etiqueta desconhecida em vermelho.
-- text: texto ainda nao salvo; vars: valores de verdade no lugar dos de exemplo.
function Msg.Preview(key, text, vars)
    if text == nil then text = Msg.Get(key) end
    local filled = Expand(text, type(vars) == "table" and vars or Sample(key), { safe = true })
    local lines = Cut(filled, LIMIT, Opt().onePerLine)
    for i, line in ipairs(lines) do
        lines[i] = line:gsub("{([%w_]+)}", function(tag)
            if RAID_ICON[tag:lower()] then return nil end
            return "|cffff4040{" .. tag .. "}|r"
        end)
    end
    return lines
end

-------------------------------------------------------------------------------
-- O que ja saiu: eco, repeticao, intervalo por pessoa, contagem
-------------------------------------------------------------------------------
local sentAt = {}               -- [texto] = relogio
local sentCount = 0
local recent = {}               -- [destino + texto] = relogio
local lastAny, lastAuto = {}, {}   -- [cliente] = relogio
local autoTimes = {}            -- relogio de cada sussurro automatico
local stopped, warned = false, false
local bookHinted = false

-- o eco volta com "||" ou "|", conforme o cliente
local function EchoForm(text)
    return (text:gsub("||", "|"))
end

local function Prune(map, keep)
    local now = NS.Clock()
    for k, t in pairs(map) do
        if now - t > keep then map[k] = nil end
    end
end

local function RememberSent(text)
    sentCount = sentCount + 1
    if sentCount % 50 == 0 then Prune(sentAt, SENT_KEEP) end
    sentAt[EchoForm(text)] = NS.Clock()
end

function Msg.SentByMe(text)
    text = Str(text)
    if not text then return false end
    local t = sentAt[EchoForm(text)]
    return t ~= nil and NS.Clock() - t <= SENT_KEEP
end

function Msg.WhisperCount()
    local now = NS.Clock()
    while autoTimes[1] and now - autoTimes[1] > COUNT_WINDOW do table.remove(autoTimes, 1) end
    return #autoTimes
end

local function Gap()
    local minutes = Num(Opt().gap) or 3
    return max(5, min(30, minutes) * 60)
end

function Msg.WhisperedRecently(name)
    name = Str(name)
    local t = name and lastAny[KeyOf(name)]
    return t ~= nil and NS.Clock() - t < Gap()
end

local function CountWhisper(auto, who)
    local now = NS.Clock()
    lastAny[KeyOf(who)] = now
    if not auto then return end
    autoTimes[#autoTimes + 1] = now
    local n = Msg.WhisperCount()
    if n <= COUNT_WARN then
        warned = false
    elseif not warned and Opt().spamWarn then
        warned = true
        NS.Print("Muitos sussurros automáticos: %d em 5 minutos. O jogo pode calar quem sussurra demais.", n)
    end
end

-------------------------------------------------------------------------------
-- Fila de envio
-------------------------------------------------------------------------------
local queue = {}                -- { m = mensagem, text = linha } ou { m, build = true }
local flight                    -- linha que espera o eco
local late = {}                 -- linhas que ja passaram dos 2 s sem eco
local burst, lastSent = 0, -1000
local pumpAt
local Pump

local function PumpIn(sec)
    local at = NS.Clock() + max(0, sec)
    if pumpAt and pumpAt <= at then return end
    pumpAt = at
    NS.After(max(0, sec), function()
        if pumpAt ~= at then return end
        pumpAt = nil
        Pump()
    end)
end

local function Locked()
    return Game(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)
end

local function DropMessage(m)
    for i = #queue, 1, -1 do
        if queue[i].m == m then table.remove(queue, i) end
    end
end

local LOCKED = "o chat está bloqueado agora"

local playerSent, throttled, playerTo = nil, nil, {}     -- hora da ultima mensagem digitada; pausa; [nome] = hora
-- O jogador sussurrou para esta pessoa agora ha pouco? (os avisos do jogo sobre ela sao dele)
function Msg.PlayerWhispered(name, seconds)
    local at = Str(name) and playerTo[KeyOf(name)]
    return at ~= nil and NS.Clock() - at <= (seconds or 10)
end

local function OnAnySend(_, kind, _, target)
    if NS.sendingChat then return end
    playerSent = NS.Clock()
    if Str(kind) == "WHISPER" and Str(target) then playerTo[KeyOf(target)] = playerSent end
end
if type(hooksecurefunc) == "function" then
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        pcall(hooksecurefunc, C_ChatInfo, "SendChatMessage", NS.Wrap(OnAnySend))
    elseif SendChatMessage then
        pcall(hooksecurefunc, "SendChatMessage", NS.Wrap(OnAnySend))
    end
end

-- Quanto a automatica ainda espera: o jogador acabou de falar, ou o jogo reclamou do ritmo.
local function AutoHold(now)
    return max(playerSent and playerSent + PLAYER_FIRST - now or 0, throttled and throttled + THROTTLE_WAIT - now or 0)
end

-- Chat bloqueado: a manual avisa e sai; a automatica espera ate 60 s.
local function WaitLocked()
    local now, byHand, old = NS.Clock(), false, 0
    for i = #queue, 1, -1 do
        local m = queue[i].m
        if not m.auto then
            byHand = true
            table.remove(queue, i)
        elseif now - m.at >= LOCK_WAIT then
            old = old + 1
            if m.key and m.who then lastAuto[KeyOf(m.who)] = nil end
            table.remove(queue, i)
        end
    end
    if byHand then NS.Print("Mensagem não enviada: o chat está bloqueado agora.") end
    if old > 0 then NS.Print("O chat ficou bloqueado: %d linhas automáticas descartadas.", old) end
    if #queue > 0 then PumpIn(1) end
end

local function AllLoaded(ids)
    for _, id in ipairs(ids) do if not NS.ItemInfo(id) then return false end end
    return true
end

-- Poe o texto na caixa de chat aberta (ou abre uma).
local function OpenBox(text)
    local U = ChatFrameUtil
    local active = (U and U.GetActiveWindow) or ChatEdit_GetActiveWindow
    if active then
        local ok, box = pcall(active)
        if ok and type(box) == "table" and box.Insert then return (pcall(box.Insert, box, text)) end
    end
    local open = (U and U.OpenChat) or ChatFrame_OpenChat
    return open ~= nil and (pcall(open, text))
end

local BOX_PREFIX = { PARTY = "/p ", RAID = "/raid ", GUILD = "/g ", INSTANCE_CHAT = "/i " }

-- O jogo recusou uma mensagem feita por clique: deixa pronta, so falta o Enter.
-- Sussurro abre pela ajuda de People ("/w Nome Sobrenome texto" seria lido errado);
-- sem ela nao poe nada na caixa, pra nao sair no canal errado.
local function HandToPlayer(m, text)
    if m.kind == "WHISPER" then
        if NS.People and NS.People.Whisper then
            Ask("People", "Whisper", m.who)
            OpenBox(text)
        end
    elseif BOX_PREFIX[m.kind] then
        OpenBox(BOX_PREFIX[m.kind] .. text)
    end
end

local function SendLine(e)
    local m = e.m
    RememberSent(e.text)
    flight = { text = e.text, kind = m.kind, who = m.who, at = NS.Clock() }
    lastSent, burst = flight.at, burst + 1
    if NS.SendChat(e.text, m.kind, m.who) then
        if m.kind == "WHISPER" then CountWhisper(m.auto, m.who) end
        return true
    end
    flight = nil
    DropMessage(m)
    NS.Print("O chat recusou a mensagem.")
    if not m.auto then HandToPlayer(m, e.text) end
    return false
end

function Pump()
    local now = NS.Clock()
    if flight then
        local left = ECHO_WAIT - (now - flight.at)
        if left > 0.001 then return PumpIn(left) end
        late[#late + 1] = flight
        while #late > 20 do table.remove(late, 1) end
        flight = nil
    end
    while queue[1] do
        if Locked() then return WaitLocked() end
        local e = queue[1]
        if e.build then
            local loaded = AllLoaded(e.m.wait)
            local left = e.m.at + ITEM_WAIT - now
            if not loaded and left > 0.001 then return PumpIn(min(0.25, left)) end
            table.remove(queue, 1)
            if loaded or e.m.auto then
                for i, line in ipairs(e.m.build()) do table.insert(queue, i, { m = e.m, text = line }) end
            else
                NS.Print("Mensagem não enviada: os nomes dos itens estão carregando, tente de novo.")
            end
        else
            if now - lastSent >= BURST_IDLE then burst = 0 end
            local left = (e.m.auto and AUTO_GAP or BURST_GAP) - (now - lastSent)
            if burst >= BURST and left > 0.001 then return PumpIn(left) end
            local hold = e.m.auto and AutoHold(now) or 0
            if hold > 0.001 then return PumpIn(hold) end
            table.remove(queue, 1)
            if SendLine(e) then
                -- sem eco em 2 s, segue assim mesmo
                if flight then PumpIn(ECHO_WAIT) end
                return
            end
        end
    end
end

-- Abre lugar pra n linhas, tirando as automaticas mais velhas.
local function MakeRoom(n)
    while #queue + n > QUEUE_MAX do
        local old
        for _, e in ipairs(queue) do
            if e.m.auto then
                old = e.m
                break
            end
        end
        if not old then return false end
        DropMessage(old)
    end
    return true
end

local function QueuedAuto()
    local n = 0
    for _, e in ipairs(queue) do if e.m.auto and e.m.kind == "WHISPER" then n = n + 1 end end
    return n
end

-- m = { kind, who, auto, key, build = fn -> linhas, wait = ids }
local function Submit(m, opts)
    if not m.auto and Locked() then return false, LOCKED end
    -- com um dos add-ons antigos ligado o cliente receberia tudo em dobro
    if m.auto and NS.OldAddon() then return false, "addon_antigo" end
    local lines = m.build()
    if #lines == 0 then return false, "sem texto para mandar" end

    local now = NS.Clock()
    local mark = m.kind .. "\1" .. (m.who and KeyOf(m.who) or "") .. "\1" .. table.concat(lines, "\1")
    if recent[mark] and now - recent[mark] < (m.auto and DUP_AUTO or DUP_HAND) then return false, "repetida" end

    local stranger
    if m.auto and m.kind == "WHISPER" then
        local n = Msg.WhisperCount() + QueuedAuto()
        if n > COUNT_STOP then stopped = true elseif n < COUNT_WARN then stopped = false end
        if stopped then return false, "sussurros demais, esperando baixar" end
        stranger = m.key and STRANGER[m.key] and not opts.reply and KeyOf(m.who)
        if stranger and lastAuto[stranger] and now - lastAuto[stranger] < Gap() then
            return false, "já avisei este jogador há pouco"
        end
    end
    if not stranger then m.key = nil end        -- so quem conta no intervalo devolve a vez

    local function Enqueue()
        m.at = NS.Clock()
        if m.wait and not AllLoaded(m.wait) then
            if not MakeRoom(1) then return false, "fila de mensagens cheia" end
            queue[#queue + 1] = { m = m, build = true }
            for _, id in ipairs(m.wait) do
                NS.WhenItem(id, function() if queue[1] and queue[1].build then PumpIn(0) end end)
            end
        else
            if m.wait then lines = m.build() end        -- carregou durante a espera
            if not MakeRoom(#lines) then return false, "fila de mensagens cheia" end
            for _, line in ipairs(lines) do queue[#queue + 1] = { m = m, text = line } end
        end
        Prune(recent, 10)
        recent[mark] = NS.Clock()
        if stranger then lastAuto[stranger] = NS.Clock() end
        Pump()
        return true
    end

    local delay = min(60, Num(opts.delay) or 0)
    if delay <= 0 then return Enqueue() end
    -- ja conta agora: duas chamadas durante a espera nao mandam duas vezes
    recent[mark] = now
    if stranger then lastAuto[stranger] = now end
    NS.After(delay, Enqueue)
    return true
end

-------------------------------------------------------------------------------
-- Eco e "jogador nao encontrado"
-------------------------------------------------------------------------------
local function OnEcho(text, kind, who)
    text = Str(text) and EchoForm(text)
    local now = NS.Clock()
    if text and not (flight and EchoForm(flight.text) == text) then
        -- eco atrasado de uma linha antiga: nao solta a que esta no ar
        for i, l in ipairs(late) do
            if l.kind == kind and now - l.at < 30 and EchoForm(l.text) == text then
                table.remove(late, i)
                return
            end
        end
    end
    if not flight or flight.kind ~= kind then return end
    if kind == "WHISPER" and not (Str(who) and Same(who, flight.who)) then return end
    flight = nil
    Pump()
end

NS.On("CHAT_MSG_WHISPER_INFORM", function(_, text, who) OnEcho(text, "WHISPER", who) end)

local GROUP_EVENT = {
    CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY", CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID",
    CHAT_MSG_INSTANCE_CHAT = "INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE_CHAT", CHAT_MSG_GUILD = "GUILD",
}
for event, kind in pairs(GROUP_EVENT) do
    NS.On(event, function(_, text, author, ...)
        if not flight and #late == 0 then return end
        local guid = NS.Plain((select(10, ...)))        -- 12o valor do evento
        local mine
        if guid ~= nil then
            mine = UnitGUID ~= nil and guid == NS.Plain(UnitGUID("player"))
        else
            mine = Str(author) ~= nil and Same(author, NS.Player())
        end
        if mine then OnEcho(text, kind) end
    end)
end

local notFound
-- Nome dentro da linha "jogador nao encontrado" do cliente, ou nil.
function Msg.NotFoundName(line)
    line = Str(line)
    if not line then return nil end
    if notFound == nil then
        local s = Str(ERR_CHAT_PLAYER_NOT_FOUND_S)
        notFound = s and "^" .. s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%%d*%%?%$?s", "(.+)") .. "$" or false
    end
    return notFound and line:match(notFound) or nil
end

NS.On("CHAT_MSG_SYSTEM", function(_, line)
    if Str(line) and line == Str(ERR_CHAT_THROTTLED) then throttled = NS.Clock() return end
    local name = Msg.NotFoundName(line)
    if not name then return end
    local key = KeyOf(name)
    local mine = flight ~= nil and flight.kind == "WHISPER" and Same(name, flight.who)
    for i = #queue, 1, -1 do
        local m = queue[i].m
        if m.kind == "WHISPER" and Same(name, m.who) then
            table.remove(queue, i)
            mine = true
        end
    end
    if not mine and not (lastAny[key] and NS.Clock() - lastAny[key] < 10) then return end
    local order = Ask("Orders", "Find", name)
    if type(order) == "table" then
        order.notice = "jogador não encontrado"
        NS.Emit("PEDIDOS", order.key)
    end
    if flight and flight.kind == "WHISPER" and Same(name, flight.who) then flight = nil end
    Pump()
end)

-------------------------------------------------------------------------------
-- Pra onde vai
-------------------------------------------------------------------------------
local function GroupKind()
    if LE_PARTY_CATEGORY_INSTANCE and Game(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if Game(IsInRaid) then return "RAID" end
    if Game(IsInGroup) then return "PARTY" end
    return nil
end

local NOBODY = "sem para quem mandar"

-- -> kind, who, prefixo | nil, motivo
local function Route(target, opts)
    if target == "GUILDA" then
        if Game(IsInGuild) then return "GUILD" end
        return nil, "você não está em uma guilda"
    end
    local name
    if type(target) == "table" and not NS.IsSecret(target) then
        name = Str(target.name)
    elseif target ~= "GRUPO" then
        name = Str(target)
    end
    name = name and strtrim(name)
    if name == "" then name = nil end
    local group = GroupKind()
    if not name then
        if group then return group end
        return nil, NOBODY
    end
    local route = opts.route or "auto"
    local toGroup = group and (route == "grupo"
        or (route == "auto" and not Opt().whisperMats and Ask("Group", "Has", name) == true))
    if toGroup then return group, nil, Display(name) .. ": " end
    return "WHISPER", name
end

-- A frase ja diz o nome da pessoa? (inteiro ou so o primeiro)
local function SaysName(text, name)
    if not name then return false end
    local first = name:match("^%S+") or name
    return (" " .. text:gsub("%p", " ") .. " "):lower():find(" " .. first:lower() .. " ", 1, true) ~= nil
end

local function Finish(text, prefix, opts, name)
    if opts.reply then text = text:gsub("^[%s!]+", "") end
    if text == "" then return {} end
    if type(opts.prefix) == "string" then
        prefix = opts.prefix
    elseif opts.prefix == false or SaysName(text, name) then
        prefix = nil                -- a frase ja diz com quem falo
    end
    local lines = Cut((prefix or "") .. text, LIMIT, opts.perLine and "sempre" or Opt().onePerLine)
    if opts.reply then
        for i, line in ipairs(lines) do lines[i] = line:gsub("^!+%s*", "") end
    end
    return lines
end

-- O cliente ja disse algum encantamento?
local function Named(name)
    local o = Ask("Orders", "Find", name)
    if type(o) ~= "table" then return false end
    for _, f in ipairs({ "items", "ids", "maybe", "unlearned" }) do
        if type(o[f]) == "table" and next(o[f]) ~= nil then return true end
    end
    return false
end

-- Manda um modelo. Automatica: quem chama ja conferiu Chat.Working() e a opcao.
function Msg.Send(key, target, vars, opts)
    opts = type(opts) == "table" and opts or {}
    if not DEFS[key] then return false, "mensagem desconhecida" end
    local raw = Str(opts.text) or Msg.Get(key)
    if not raw:find("%S") then return false, "mensagem desligada" end
    local kind, who, prefix = Route(target, opts)
    if not kind then return false, who end

    local v = {}
    if type(vars) == "table" and not NS.IsSecret(vars) then
        for k, x in pairs(vars) do v[k] = x end
    end
    local name = type(target) == "table" and Str(target.name) or who
    if v.name == nil then v.name = name end
    local low = raw:lower()
    if v.ask == nil and name and low:find("{ask:", 1, true) then v.ask = not Named(name) end
    -- o ponto no mapa muda o marcador do jogador: le uma vez so por mensagem
    if v.pin == nil and (low:find("{pin}", 1, true) or raw:find("MAPPIN", 1, true)) then
        v.pin = GENERAL.pin() or ""
    end

    local wait = {}
    local _, missing = Expand(raw, v, { strip = true, wait = wait })
    for _, tag in ipairs(missing) do
        if tag:find("^book") and not bookHinted then
            bookHinted = true
            NS.Print("Link do livro ainda não salvo: abra a janela da profissão uma vez. A mensagem vai sem ele.")
        end
    end
    local shown = name and Display(name)
    return Submit({
        kind = kind, who = who, auto = opts.auto and true or false, key = key, wait = #wait > 0 and wait or nil,
        build = function() return Finish((Expand(raw, v, { strip = true })), prefix, opts, shown) end,
    }, opts)
end

-- Manda linhas ja prontas (texto ou lista de textos), na ordem. opts.key = modelo
-- de onde o texto veio ("specific"...): conta no intervalo entre sussurros.
function Msg.Say(target, lines, opts)
    opts = type(opts) == "table" and opts or {}
    if type(lines) == "string" then lines = { lines } end
    if type(lines) ~= "table" or NS.IsSecret(lines) then return false, "sem texto para mandar" end
    local kind, who, prefix = Route(target, opts)
    if not kind then return false, who end
    local name = type(target) == "table" and Str(target.name) or who
    local ready = {}
    for _, raw in ipairs(lines) do
        local line = Str(raw)
        if line then
            local one = { prefix = false, reply = opts.reply }
            if #ready == 0 then one.prefix = opts.prefix end        -- so na primeira linha
            -- etiqueta que ninguem preencheu nunca chega ao cliente
            line = line:gsub("%s?{([%w_]+)}", function(tag) if not RAID_ICON[tag:lower()] then return "" end end)
            for _, l in ipairs(Finish(Clean(line), prefix, one, name and Display(name))) do ready[#ready + 1] = l end
        end
    end
    return Submit({ kind = kind, who = who, auto = opts.auto and true or false, key = opts.key,
        build = function() return ready end }, opts)
end

-------------------------------------------------------------------------------
-- Publicar num canal. CHAMAR SO DE UM CLIQUE OU TECLA: o jogo recusa SAY, YELL
-- e canal vindos de relogio ou evento. Uma linha por clique.
-------------------------------------------------------------------------------
local lastPost

local function ChannelReady(n)
    if type(GetChannelName) ~= "function" then return false end
    local ok, id = pcall(GetChannelName, n)
    id = ok and Num(id)
    return id and id > 0 or false
end

function Msg.Post(text, where)
    text = Str(text)
    if not text or not text:find("%S") then return false, "sem texto para mandar" end
    text = strtrim(Clean(text))
    if where == nil or NS.IsSecret(where) then return false, "canal desconhecido" end
    if where == "caixa" then
        if OpenBox(text) then return true end
        return false, "não consegui abrir a caixa de chat"
    end
    local channel = ID(where)
    local kind = channel and "CHANNEL" or tostring(where):upper()
    if kind == "GUILD" then
        if not Game(IsInGuild) then return false, "você não está em uma guilda" end
    elseif kind == "PARTY" or kind == "RAID" then
        local group = GroupKind()
        if not group then return false, "você não está em grupo" end
        if kind == "RAID" and group == "PARTY" then return false, "você não está em raide" end
        if group == "INSTANCE_CHAT" then kind = group end
    elseif kind == "CHANNEL" then
        if not channel or not ChannelReady(channel) then return false, "canal não disponível" end
    elseif kind ~= "SAY" and kind ~= "YELL" then
        return false, "canal desconhecido"
    end
    if kind == "GUILD" or kind == "PARTY" or kind == "RAID" or kind == "INSTANCE_CHAT" then
        return Submit({ kind = kind, auto = false, build = function() return Cut(text, LIMIT) end }, {})
    end

    if Locked() then return false, LOCKED end
    if #text > LIMIT then return false, NS.T("passou %d caracteres do limite", #text - LIMIT) end
    local now = NS.Clock()
    if lastPost == now then return false, "um envio por clique" end
    local mark = kind .. tostring(channel) .. "\1\1" .. text
    if recent[mark] and now - recent[mark] < DUP_HAND then return false, "repetida" end
    RememberSent(text)
    if not NS.SendChat(text, kind, channel) then return false, "o chat recusou a mensagem" end
    lastPost, recent[mark] = now, now
    return true
end

-- Lugares pra publicar, com os canais em que o jogador esta. key serve em Msg.Post.
function Msg.Places()
    local group = GroupKind()
    local out = {
        { key = "SAY", label = NS.T("Dizer"), enabled = true },
        { key = "YELL", label = NS.T("Gritar"), enabled = true },
        { key = "GUILD", label = NS.T("Guilda"), enabled = Game(IsInGuild) },
        { key = "PARTY", label = NS.T("Grupo"), enabled = group ~= nil },
        { key = "RAID", label = NS.T("Raide"), enabled = Game(IsInRaid) },
    }
    if type(GetChannelList) == "function" then
        -- ok, id, nome, desligado, id, nome, desligado...
        local list = { pcall(GetChannelList) }
        for i = 2, 200, 3 do
            local id, name = ID(list[i]), Str(list[i + 1])
            if not list[1] or not id then break end
            if name then
                out[#out + 1] = { key = id, label = string.format("%d. %s", id, name),
                    enabled = not NS.IsSecret(list[i + 2]) and not list[i + 2] }
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Comandos (digitar e apertar Enter conta como tecla do jogador)
-------------------------------------------------------------------------------
NS.Slash("livro", function(arg)
    local where = strtrim(tostring(arg or ""))
    local link = GENERAL.book()
    if not link then
        NS.Print("Link do livro ainda não salvo: abra a janela de Encantamento uma vez.")
        return
    end
    local text = Msg.Fill(Msg.Get("book"))
    if text == "" then text = link end
    local ok, why = Msg.Post(text, where == "" and "caixa" or where)
    if not ok then NS.Print("Não enviei: %s.", NS.T(why)) end
end, "manda o link do meu livro (say, yell, guild, party, raid, número do canal)")

NS.Slash("mensagem", function(arg)
    local me = Str(Ask("People", "UnitFull", "player")) or NS.Player()
    local text, missing = Msg.Fill(arg, { name = me })
    if text == "" then
        NS.Print("Escreva o texto depois do comando.")
        return
    end
    NS.Print("%d caracteres (limite 255 por linha).", #text)
    if #missing > 0 then NS.Print("Sem valor: %s", table.concat(missing, ", ")) end
    local ok, why = Msg.Say({ name = me }, text, { route = "sussurro" })
    if not ok then NS.Print("Não enviei: %s.", NS.T(why)) end
end, "mostra como um texto fica e sussurra para mim mesmo")

NS.Locale.Add({
    ["Convite"] = "Invite", ["Pedido e materiais"] = "Order and materials", ["Links e comandos"] = "Links and commands",
    ["Perguntas"] = "Questions", ["Pagamento"] = "Payment", ["Mago"] = "Mage", ["Anúncio"] = "Advertisement",
    ["Saudação"] = "Greeting", ["botão Mensagem, sem pedido montado"] = "Message button, no order built yet",
    ["Convite enviado"] = "Invite sent", ["depois de um convite feito pelo addon"] = "after an invite made by the add-on",
    ["Já está em grupo"] = "Already grouped", ["o convidado já está em outro grupo"] = "the invited player is in another group",
    ["Grupo cheio"] = "Group full", ["meu grupo está cheio"] = "my group is full",
    ["Boas-vindas"] = "Welcome", ["o cliente entrou no meu grupo"] = "the customer joined my group",
    ["Outra cidade"] = "Another city", ["o cliente está em outra cidade"] = "the customer is in another city",
    ["Gatilho específico"] = "Specific trigger", ["texto padrão de um gatilho específico"] = "default text of a specific trigger",
    ["Troca aberta"] = "Trade opened", ["a janela de troca abriu (chat do grupo)"] = "the trade window opened (group chat)",
    ["Resumo do pedido"] = "Order recap", ["lista do que foi pedido"] = "list of what was ordered",
    ["Materiais"] = "Materials", ["total de materiais do pedido"] = "total materials of the order",
    ["Fecho do resumo"] = "End of the recap", ["última linha do resumo do pedido"] = "last line of the order recap",
    ["Falta material"] = "Missing materials", ["o que ainda falta chegar"] = "what has not arrived yet",
    ["Material recebido"] = "Materials received", ["o que já chegou"] = "what has arrived",
    ["Falta material na troca"] = "Missing materials in the trade",
    ["clique na barra da troca sem ter os materiais"] = "trade bar click without the materials",
    ["Só parte do pedido"] = "Only part of the request", ["só dá para fazer uma parte do pedido"] = "only part of the request can be done",
    ["Sem materiais"] = "No materials", ["texto usado quando a receita não tem materiais"] = "text used when the recipe has no materials",
    ["Meu livro"] = "My book", ["link da profissão"] = "profession link",
    ["Resposta a um comando"] = "Answer to a command", ["!fiery: o encantamento e os materiais"] = "!fiery: the enchant and its materials",
    ["Meu preço"] = "My price", ["última linha da resposta a um comando, com preço definido"] = "last line of the answer to a command, when a price is set",
    ["Sem preço definido"] = "No price set", ["última linha da resposta a um comando, sem preço"] = "last line of the answer to a command, without a price",
    ["Um encantamento"] = "One enchant", ["um encantamento e os materiais dele"] = "one enchant and its materials",
    ["Comando !help"] = "!help command", ["resposta ao !help"] = "answer to !help",
    ["Comando não entendido"] = "Command not understood",
    ["o texto depois do ! não foi reconhecido"] = "the text after ! was not recognised",
    ["Comando com várias opções"] = "Command with several options", ["mais de um encantamento serve"] = "more than one enchant matches",
    ["Comando que não consigo fazer"] = "Command I cannot do",
    ["conheço o encantamento, mas não posso fazer agora"] = "I know the enchant but cannot do it now",
    ["Nomes carregando"] = "Names loading", ["os nomes dos itens ainda não carregaram"] = "the item names have not loaded yet",
    ["Preço"] = "Price", ["perguntou o preço, com preço definido"] = "asked the price, price set",
    ["Consigo fazer"] = "I can do it", ["perguntou se eu faço, sem preço definido"] = "asked if I can, no price set",
    ["Sem preço fixo"] = "No fixed price", ["perguntou o preço, sem preço definido"] = "asked the price, none set",
    ["Quais materiais"] = "Which materials", ["perguntou os materiais"] = "asked the materials",
    ["Não aprendi"] = "Not learned", ["perguntou de um encantamento que não tenho"] = "asked about an enchant I do not have",
    ["Falta material preso"] = "Bound material missing", ["falta um material que não se troca"] = "a material that cannot be traded is missing",
    ["Qual encantamento?"] = "Which enchant?", ["pergunta sem encantamento claro"] = "question without a clear enchant",
    ["Qual encantamento? (com preço)"] = "Which enchant? (with price)",
    ["pergunta sem encantamento claro, com preço padrão"] = "question without a clear enchant, standard price set",
    ["Obrigado"] = "Thanks", ["pagamento recebido"] = "payment received",
    ["Portal"] = "Portal", ["convite para um portal"] = "invite for a portal",
    ["Comida e água"] = "Food and water", ["convite para comida ou água"] = "invite for food or water",
    ["Anúncio escrito"] = "Typed advertisement", ["texto do anúncio escrito por mim"] = "advertisement text typed by me",
    ["Fim do anúncio"] = "End of the advertisement",
    ["fim do anúncio montado pelos favoritos"] = "end of the advertisement built from favourites",
    ["Anúncio cortado"] = "Advertisement cut", ["quando o anúncio não coube inteiro"] = "when the whole advertisement did not fit",

    ["mensagem desconhecida"] = "unknown message", ["mensagem desligada"] = "message switched off",
    ["sem texto para mandar"] = "nothing to send", ["repetida"] = "repeated",
    [NOBODY] = "nobody to send to", [LOCKED] = "chat is locked right now",
    ["sussurros demais, esperando baixar"] = "too many whispers, waiting",
    ["já avisei este jogador há pouco"] = "this player was told a moment ago",
    ["fila de mensagens cheia"] = "message queue full",
    ["você não está em uma guilda"] = "you are not in a guild", ["você não está em grupo"] = "you are not in a group",
    ["você não está em raide"] = "you are not in a raid", ["canal não disponível"] = "channel not available",
    ["canal desconhecido"] = "unknown channel", ["um envio por clique"] = "one message per click",
    ["o chat recusou a mensagem"] = "the chat refused the message",
    ["não consegui abrir a caixa de chat"] = "could not open the chat box",
    ["jogador não encontrado"] = "player not found",
    ["passou %d caracteres do limite"] = "%d characters over the limit",

    ["Muitos sussurros automáticos: %d em 5 minutos. O jogo pode calar quem sussurra demais."] = "Many automatic whispers: %d in 5 minutes. The game may silence players who whisper too much.",
    ["Mensagem não enviada: o chat está bloqueado agora."] = "Message not sent: chat is locked right now.",
    ["O chat ficou bloqueado: %d linhas automáticas descartadas."] = "Chat stayed locked: %d automatic lines dropped.",
    ["O chat recusou a mensagem."] = "The chat refused the message.",
    ["Mensagem não enviada: os nomes dos itens estão carregando, tente de novo."] = "Message not sent: item names are loading, try again.",
    ["Link do livro ainda não salvo: abra a janela da profissão uma vez. A mensagem vai sem ele."] = "Book link not saved yet: open the profession window once. The message goes without it.",
    ["Link do livro ainda não salvo: abra a janela de Encantamento uma vez."] = "Book link not saved yet: open the Enchanting window once.",
    ["Não enviei: %s."] = "Not sent: %s.",
    ["Escreva o texto depois do comando."] = "Type the text after the command.",
    ["%d caracteres (limite 255 por linha)."] = "%d characters (limit 255 per line).",
    ["Sem valor: %s"] = "No value: %s",
    ["Dizer"] = "Say", ["Gritar"] = "Yell", ["Guilda"] = "Guild", ["Grupo"] = "Party", ["Raide"] = "Raid",
    ["manda o link do meu livro (say, yell, guild, party, raid, número do canal)"] = "sends my book link (say, yell, guild, party, raid, channel number)",
    ["mostra como um texto fica e sussurra para mim mesmo"] = "shows how a text comes out and whispers it to myself",
})
