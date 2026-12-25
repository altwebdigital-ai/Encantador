-- Encantador - respostas automaticas: comandos "!" (!help, !crusader) e perguntas
-- soltas ("how much for crusader?", "what mats?", "can you do fiery?").
-- Desligado de fabrica: responder a estranho precisa do sim do jogador.
--
-- medium: "whisper", "party", "raid" ou "guild" (o Chat passa assim).
-- Answers.Read so le, nunca manda: serve a linha de teste da tela.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Answers = {}
NS.Answers = Answers

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, min, max = math.floor, math.min, math.max

local SEED = 1
local CMD_MAX, REPLY_MAX, ROWS_MAX = 30, 1000, 200
local FLOOR = 4                 -- s entre respostas a mesma pessoa
local REPEAT = 60               -- mesma pessoa, mesma pergunta
local ITEM_WAIT, ITEM_MAX = 2, 5
local MAYBE_MAX, OTHER_MAX = 4, 6

NS.Defaults("answers", {
    cmds = false, cmdsGroup = false, cmdsOwn = true, commands = {}, seeded = 0,
    cmdLines = true,            -- cada material numa linha, pra pessoa clicar e comprar
    on = false, whisper = true, party = true, guild = false, whisperReply = true,
    invite = false, addOrder = false, delay = 0, stdPrice = "", prices = {},
    words = { preco = {}, mats = {}, pode = {} },
    common = { preco = true, mats = true, pode = true },
})

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Opt() return NS.DB().answers end

local function Ask(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b = NS.Safe(f, ...)
    if ok then return a, b end
    return nil
end

local function Str(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function ID(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    return v and v > 0 and v < math.huge and v == floor(v) and v or nil
end

local function List(v)
    return type(v) == "table" and not NS.IsSecret(v) and v or {}
end

local function Lower(s)
    return Str(Ask("Vocab", "Lower", s)) or s:lower()
end

local function KeyOf(name)
    return Str(Ask("People", "Key", name)) or strtrim(((NS.ShortName(name) or name):gsub("%s+", " "))):lower()
end

local function Working()
    return (Ask("Chat", "Working")) == true
end

local function Mine(author)
    local me = Str(Ask("People", "Me"))
    return KeyOf(author) == (me or KeyOf(NS.Player()))
end

local MEDIUM = {
    whisper = "whisper", sussurro = "whisper", chwhisper = "whisper",
    party = "party", grupo = "party", raid = "party", raide = "party", instance = "party",
    guild = "guild", guilda = "guild",
}
local function Medium(m)
    if m == nil then return "whisper" end
    m = Str(m)
    return m and MEDIUM[m:lower()]
end

-- link vira so o nome entre colchetes
local function Visible(text)
    if not text:find("|", 1, true) then return text end
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^|:]*:", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|r", ""))
end

-- " so palavras " pra procurar frase inteira com busca simples
local function Norm(text)
    text = Lower(Visible(text)):gsub("\226\128\153", ""):gsub("['`]", ""):gsub("[%p%c%s]+", " ")
    return " " .. strtrim(text) .. " "
end

local function HasWord(norm, words)
    for _, w in ipairs(words) do
        if norm:find(" " .. w .. " ", 1, true) then return w end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Comandos salvos: { cmd = "!x", reply = "texto" } ou { cmd, key = modelo }
-------------------------------------------------------------------------------
local FACTORY = {
    { cmd = "!help", key = "cmdHelp" },
    { cmd = "!book", key = "book" },
    { cmd = "!info", reply = "I use Encantador to keep track of orders and materials. Whisper !help for commands." },
}
local FACTORY_KEY = { cmdHelp = true, book = true }

-- "  !Meus  Precos " -> "!meus precos"
local function CleanCommand(cmd)
    cmd = Str(cmd)
    if not cmd then return nil end
    return strtrim((Lower(cmd):gsub("%c", " "):gsub("%s+", " ")))
end

-- So as linhas que prestam (o banco pode ter vindo estragado).
local function Rows()
    local out = {}
    for _, r in ipairs(List(Opt().commands)) do
        if type(r) == "table" then
            local cmd = CleanCommand(r.cmd)
            local key = FACTORY_KEY[r.key] and r.key or nil
            local reply = Str(r.reply)
            local id = not key and ID(r.id) or nil      -- palavra do jogador para um encantamento
            if cmd and cmd:find("^!%S") and id then
                out[#out + 1] = { cmd = cmd, id = id }
            elseif cmd and cmd:find("^!%S") and (key or (reply and reply ~= "")) then
                out[#out + 1] = { cmd = cmd, key = key, reply = not key and reply or nil }
            end
        end
    end
    return out
end

local function Save(rows)
    Opt().commands = rows
    NS.Emit("MENSAGENS")
end

-- Poe os comandos de fabrica; os do jogador ficam.
local function PutFactory()
    local rows = Rows()
    for i, f in ipairs(FACTORY) do
        for n = #rows, 1, -1 do
            if rows[n].cmd == f.cmd then table.remove(rows, n) end
        end
        table.insert(rows, min(i, #rows + 1), NS.Copy(f))
    end
    Save(rows)
end

NS.OnLoad(function()
    local o = Opt()
    if o.seeded >= SEED then return end
    -- quem ja tem um comando com o mesmo nome (importado) fica com o dele
    local rows, have = Rows(), {}
    for _, r in ipairs(rows) do have[r.cmd] = true end
    for _, f in ipairs(FACTORY) do
        if not have[f.cmd] then rows[#rows + 1] = NS.Copy(f) end
    end
    o.commands = rows
    o.seeded = SEED
end)

local function ReplyText(row)
    if row.key then return Str(Ask("Msg", "Get", row.key)) or "" end
    if row.id then return "enchant:" .. row.id end
    return row.reply or ""
end

function Answers.Commands()
    local out = {}
    for i, r in ipairs(Rows()) do out[i] = { cmd = r.cmd, reply = ReplyText(r), key = r.key, id = r.id } end
    return out
end

-- -> comando limpo, resposta limpa | nil, problema
local function Check(rows, at, cmd, reply)
    cmd = CleanCommand(cmd)
    reply = Str(reply)
    reply = reply and strtrim((reply:gsub("%c+", " ")))
    if not cmd or not cmd:find("^!") then return nil, "o comando precisa começar com !" end
    if not cmd:find("^![^!%s]") then return nil, "falta o nome do comando" end
    if #cmd > CMD_MAX then return nil, "comando longo demais (máximo 30)" end
    if cmd:find(",", 1, true) then return nil, "o comando não pode ter vírgula" end
    if not reply or reply == "" then return nil, "falta a resposta" end
    if #reply > REPLY_MAX then return nil, "resposta longa demais" end
    for i, r in ipairs(rows) do
        if i ~= at and r.cmd == cmd then return nil, "comando repetido" end
    end
    return cmd, reply
end

-- "enchant:20034" = responde com os materiais e o preco desse encantamento
local function Row(cmd, text, key)
    local id = not key and ID(text:match("^enchant:(%d+)$")) or nil
    return { cmd = cmd, key = key, id = id, reply = not key and not id and text or nil }
end

-- i = linha a trocar; nil ou alem do fim = nova.
function Answers.SetCommand(i, cmd, reply)
    local rows = Rows()
    local at = ID(i)
    if not at or at > #rows then at = #rows + 1 end
    if at > ROWS_MAX then return false, "comandos demais" end
    local clean, text = Check(rows, at, cmd, reply)
    if not clean then return false, text end
    local old = rows[at]
    -- resposta de fabrica sem mudar o texto continua seguindo o modelo
    local key = old and old.key and ReplyText(old) == text and old.key or nil
    rows[at] = Row(clean, text, key)
    Save(rows)
    return true
end

function Answers.RemoveCommand(i)
    local rows = Rows()
    i = ID(i)
    if not i or not rows[i] then return false end
    table.remove(rows, i)
    Save(rows)
    return true
end

-- Volta os de fabrica ao original; os criados pelo jogador ficam.
function Answers.ResetCommands()
    PutFactory()
end

function Answers.ExportText()
    local out = {}
    for i, r in ipairs(Rows()) do out[i] = r.cmd .. "," .. ReplyText(r):gsub("%c+", " ") end
    return table.concat(out, "\n")
end

-- Uma por linha: !comando,resposta. -> quantas entraram, { problemas }.
-- replace = true apaga as atuais: a tela pergunta antes (NS.Confirm). Texto sem
-- nenhuma linha boa nunca apaga nada.
function Answers.ImportText(text, replace)
    text = Str(text) or ""
    local rows, problems, added, n = replace and {} or Rows(), {}, 0, 0
    for line in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        n = n + 1
        if line:find("%S") then
            local cmd, reply = line:match("^([^,]*),(.*)$")
            local clean, body
            if #rows >= ROWS_MAX then
                body = "comandos demais"
            else
                clean, body = Check(rows, nil, cmd or line, reply)
            end
            if clean then
                rows[#rows + 1] = Row(clean, body)
                added = added + 1
            else
                problems[#problems + 1] = NS.T("linha %d: %s", n, NS.T(body))
            end
        end
    end
    if added > 0 then Save(rows) end
    return added, problems
end

-------------------------------------------------------------------------------
-- Mandar
-------------------------------------------------------------------------------
local lastReply = {}            -- [pessoa] = relogio
local lastAsked = {}            -- [pessoa|tipo|encantamento] = relogio

local function Recent(map, key, seconds)
    local t = map[key]
    return t ~= nil and NS.Clock() - t < seconds
end

local function Mark(map, key)
    local now = NS.Clock()
    for k, t in pairs(map) do if now - t > REPEAT then map[k] = nil end end
    map[key] = now
end

-- Sussurro responde por sussurro; grupo e guilda conforme answers.whisperReply.
local function Send(author, medium, key, vars, opts)
    vars, opts = vars or {}, opts or {}
    vars.name = vars.name or author
    opts.reply = true
    if opts.auto == nil then opts.auto = true end
    if medium == "whisper" or (opts.auto and Opt().whisperReply) then
        opts.route = "sussurro"
        return (Ask("Msg", "Send", key, { name = author }, vars, opts))
    end
    return (Ask("Msg", "Send", key, medium == "guild" and "GUILDA" or "GRUPO", vars, opts))
end

local function Exists(id)
    if not (C_Item and C_Item.DoesItemExistByID) then return true end
    local ok, v = pcall(C_Item.DoesItemExistByID, id)
    return ok and not NS.IsSecret(v) and v and true or false
end

-- Troca [12345] pelo link do item (ate 5); espera o nome por no maximo 2 s.
local function WithItems(text, fn)
    local ids, want = {}, 0
    for n in text:gmatch("%[(%d+)%]") do
        local id = ID(n)
        if id and not ids[id] and want < ITEM_MAX and Exists(id) then
            ids[id] = true
            want = want + 1
        end
    end
    local done = false
    local function Finish()
        if done then return end
        done = true
        fn((text:gsub("%[(%d+)%]", function(n)
            local id = ID(n)
            if not id or not ids[id] then return nil end
            local info = NS.ItemInfo(id)
            if info then return info.link end
            return Ask("Mats", "Is", id) and Ask("Mats", "Name", id) or nil
        end)))
    end
    if want == 0 then return Finish() end
    local left = want
    for id in pairs(ids) do
        NS.WhenItem(id, function()
            left = left - 1
            if left == 0 then Finish() end
        end)
    end
    if not done then NS.After(ITEM_WAIT, Finish) end
end

local function SendRow(row, author, medium, opts)
    if row.key then return Send(author, medium, row.key, nil, opts) end
    WithItems(row.reply, function(text)
        opts = opts or {}
        opts.text = text
        Send(author, medium, "cmdHelp", nil, opts)
    end)
    return true
end

-- Encantamento, cada material numa linha e, no fim, quanto eu cobro.
local function SendRecipe(author, medium, vars, opts)
    opts = opts or {}
    opts.perLine = Opt().cmdLines
    local ok, why = Send(author, medium, "cmdMats", vars, opts)
    if not ok then return ok, why end
    local price, charge = Answers.Price(vars.enchant)
    if price and charge then
        Send(author, medium, "cmdPrice", { price = price }, { auto = opts.auto })
    else
        Send(author, medium, "cmdFree", {}, { auto = opts.auto })
    end
    return true
end

local function FindRow(text)
    local cmd = CleanCommand(text)
    if not cmd then return nil end
    for _, r in ipairs(Rows()) do if r.cmd == cmd then return r end end
    return nil
end

-------------------------------------------------------------------------------
-- Comandos "!"
-------------------------------------------------------------------------------
local OPTIONAL = { mats = true, mat = true, materials = true, recipe = true, need = true, needs = true,
    info = true, enchant = true }

local function Reagents(id)
    local r = Ask("Prof", "Get", id)
    return type(r) == "table" and List(r.reagents) or {}
end

-- Ate 6 encantamentos que posso fazer no mesmo lugar: mesmo atributo primeiro,
-- depois o maior valor.
local function Alternatives(id)
    local r = Ask("Prof", "Get", id)
    if type(r) ~= "table" or not r.slot or r.slot == "other" then return {} end
    local stats = {}
    for _, s in ipairs(List(r.stats)) do if type(s) == "table" and s.word then stats[s.word] = true end end
    local rows = {}
    for _, other in ipairs(List(Ask("Prof", "All", { slot = r.slot, learned = true, available = true }))) do
        if other.id ~= id and other.slot == r.slot and (Ask("Prof", "Available", other.id)) == true then
            local same, value = 0, tonumber(other.value) or 0
            for _, s in ipairs(List(other.stats)) do
                if type(s) == "table" and s.word and stats[s.word] then
                    same, value = 1, tonumber(s.value) or value
                    break
                end
            end
            rows[#rows + 1] = { id = other.id, same = same, value = value, pos = #rows }
        end
    end
    table.sort(rows, function(a, b)
        if a.same ~= b.same then return a.same > b.same end
        if a.value ~= b.value then return a.value > b.value end
        return a.pos < b.pos
    end)
    local out = {}
    for i = 1, min(OTHER_MAX, #rows) do out[i] = rows[i].id end
    return out
end

-- Resposta para um encantamento que ja se sabe qual e.
local function ForEnchant(id)
    if (Ask("Prof", "Available", id)) == true then
        local mats = Reagents(id)
        if #mats == 0 then return "loading", {} end
        return "recipe", { enchant = id, mats = mats }
    end
    local list = Alternatives(id)
    if #list == 0 then return "qNotLearned", { enchant = id } end
    return "cmdOther", { enchant = id, list = list }
end

-- "!mats crusader" -> "crusader"; com link, o texto fica como veio
local function Query(text)
    local body = strtrim((text:gsub("^[%s!]+", "")))
    if body:find("|H", 1, true) then return body end
    local out = {}
    for w in body:gmatch("%S+") do
        local bare = Lower(w):gsub("[%p]+$", "")
        if not OPTIONAL[bare] then out[#out + 1] = w end
    end
    return table.concat(out, " ")
end

-- -> chave do modelo, vars | nil (nao reconhecido)
local function Lookup(query)
    local ids = List((Ask("Match", "Resolve", query)))
    if #ids == 0 then
        local read = Ask("Match", "Read", query, { assumeEnchant = true })
        ids = type(read) == "table" and List(read.unlearned) or {}
    end
    if #ids == 0 then return nil end
    local can = {}
    for _, id in ipairs(ids) do
        if (Ask("Prof", "Available", id)) == true then can[#can + 1] = id end
    end
    if #can == 1 then
        local mats = Reagents(can[1])
        if #mats == 0 then return "loading", {} end
        return "recipe", { enchant = can[1], mats = mats }
    elseif #can > 1 then
        local list = {}
        for i = 1, min(MAYBE_MAX, #can) do list[i] = can[i] end
        return "cmdMaybe", { list = list, more = #can > #list and string.format(" +%d more", #can - #list) or "" }
    end
    local list = Alternatives(ids[1])
    if #list == 0 then return "qNotLearned", { enchant = ids[1] } end
    return "cmdOther", { enchant = ids[1], list = list }
end

-- Os mais pedidos no chat, na ordem em que aparecem na tela. Lista de costume
-- (WoW Classic), nao medida: so entram os que o jogador aprendeu.
local WANTED = { "crusader", "fiery", "15 agi", "spell power", "55 healing", "25 agi", "lifestealing", "15 str", "unholy", "icy chill",
    "superior impact", "superior striking", "4 stats", "100 health", "100 mana", "3 stats", "9 str bracers", "9 stam bracers",
    "7 int bracers", "24 healing", "mp5", "7 agi gloves", "7 str gloves", "minor haste", "riding", "7 agi boots", "7 stam boots", "minor speed",
    "5 res", "70 armor", "3 agi cloak", "7 stam shield", "demonslaying" }

-- -> { { cmd = "!crusader", id = 20034 }, ... } sem os que o jogador ja cadastrou
function Answers.Popular()
    local out, seen = {}, {}
    for _, r in ipairs(Rows()) do
        seen[r.cmd] = true
        if r.id then seen[r.id] = true end
    end
    for _, word in ipairs(WANTED) do
        local ids = List((Ask("Match", "Resolve", word)))
        local id = #ids == 1 and ids[1] or nil
        if id and not seen["!" .. word] and not seen[id] and (Ask("Prof", "Available", id)) == true then
            seen[id] = true
            out[#out + 1] = { cmd = "!" .. word, id = id }
        end
    end
    return out
end

-- O resto do que aprendi, cada um com uma palavra que so acha ele. Sem palavra
-- certa, fica de fora: a tela nunca mostra um comando que nao responde.
function Answers.Others()
    local out, seen, words = {}, {}, {}
    for _, r in ipairs(Rows()) do words[r.cmd] = true if r.id then seen[r.id] = true end end
    for _, p in ipairs(Answers.Popular()) do seen[p.id] = true end
    for _, r in ipairs(List(Ask("Prof", "All", { learned = true, available = true }))) do
        local effect = type(r) == "table" and Str(r.effect)
        if effect and r.slot ~= "other" and not seen[r.id] and (Ask("Prof", "Available", r.id)) == true then
            local low, slot = Lower(effect), Str(List(NS.Vocab and NS.Vocab.SLOT_EN)[r.slot])
            for _, word in ipairs({ low, slot and low .. " " .. Lower(slot) or low }) do
                local ids = List((Ask("Match", "Resolve", word)))
                if not seen[r.id] and #ids == 1 and ids[1] == r.id and #word < CMD_MAX and not word:find(",", 1, true) and not words["!" .. word] then
                    seen[r.id] = true
                    out[#out + 1] = { cmd = "!" .. word, id = r.id }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.cmd < b.cmd end)
    return out
end

-- true = a linha era um comando e acaba aqui (mesmo sem resposta).
function Answers.Command(author, text, medium)
    author, text, medium = Str(author), Str(text), Medium(medium)
    if not author or not text or not medium or not text:find("^%s*!") then return false end
    local o = Opt()
    if medium == "whisper" then
        if not o.cmds then return false end
    elseif not o.cmdsGroup then
        return false
    end
    if not Working() or Mine(author) or Ask("Msg", "SentByMe", text) == true then return false end
    if (Ask("People", "Ignored", author)) == true then return true end
    if not text:find("^%s*!%s*[^!%s%.%?]") then return false end        -- "!!!" e so um grito

    local who = KeyOf(author)
    local row = FindRow(text)
    local key, vars
    if not row then
        local query = Query(text)
        if query ~= "" then key, vars = Lookup(query) end
        if not key then
            if medium ~= "whisper" then return false end
            key = query == "" and "cmdHelp" or "cmdNone"
        end
    end
    if Recent(lastReply, who, FLOOR) then return true end
    Mark(lastReply, who)
    if row and row.id then key, vars = ForEnchant(row.id) end
    if key == "recipe" then
        SendRecipe(author, medium, vars)
    elseif key then
        Send(author, medium, key, vars)
    else
        SendRow(row, author, medium)
    end
    return true
end

-- Eu digitei um comando salvo pra alguem: a resposta vai pra ele. Fora do
-- sussurro (target nil) vai no mesmo chat.
function Answers.Own(target, text, medium)
    target, text, medium = Str(target), Str(text), Medium(medium)
    if not text or not medium or not text:find("^%s*!") or not Opt().cmdsOwn then return false end
    if medium == "whisper" and not target then return false end
    if Ask("Msg", "SentByMe", text) == true then return false end
    local row = FindRow(text)
    if not row then return false end
    if row.id then
        local key, vars = ForEnchant(row.id)
        if key == "recipe" then return SendRecipe(target or NS.Player(), medium, vars, { auto = false }) == true end
        return Send(target or NS.Player(), medium, key, vars, { auto = false }) == true
    end
    return SendRow(row, target or NS.Player(), medium, { auto = false }) == true
end

-------------------------------------------------------------------------------
-- Precos
-------------------------------------------------------------------------------
-- "5" sozinho e ouro
local function PriceText(text)
    if text:find("^%d+[%.,]?%d*$") then return text .. "g" end
    return text
end

local function Standard()
    local std = strtrim(Str(Opt().stdPrice) or "")
    return std ~= "" and PriceText(std) or nil
end

-- -> texto ou nil, cobrar. Preco proprio vale mais que o padrao; "nao cobrar"
-- neste encantamento vale mais que os dois.
function Answers.Price(id)
    id = ID(id)
    local own = id and Opt().prices[id]
    if type(own) == "table" then
        local text = strtrim(Str(own.text) or "")
        if own.charge == false then return text ~= "" and PriceText(text) or nil, false end
        if text ~= "" then return PriceText(text), true end
    end
    local std = Standard()
    return std, std ~= nil
end

function Answers.SetPrice(id, text, charge)
    id = ID(id)
    if not id then return false end
    text = strtrim(((Str(text) or ""):gsub("%c+", " "))):sub(1, 60)
    if text == "" and charge ~= false then
        Opt().prices[id] = nil
    else
        Opt().prices[id] = { text = text, charge = charge ~= false }
    end
    NS.Emit("OPCAO", "answers", "prices")
    return true
end

-------------------------------------------------------------------------------
-- Perguntas
-------------------------------------------------------------------------------
local KINDS = { "preco", "mats", "pode" }
local COMMON = {
    preco = { "price", "prices", "pricing", "priced", "cost", "costs", "charge", "charges", "charging", "fee", "fees",
        "how much", "how many gold", "how many g", "rate", "rates", "hm", "hmf",
        "howmuch", "how mutch", "how muc", "how mch", "how muhc", "pirce", "prise", "pice", "chrage", "csot" },
    mats = { "mats", "mat", "materials", "material", "reagents", "reagent", "regs", "what do i need", "what do i bring",
        "what should i bring", "what do you need", "what do u need", "whats needed", "what is needed",
        "matts", "matterials", "materails", "materiels", "regents" },
    pode = { "can you", "can u", "can ya", "could you", "could u", "would you", "would u", "will you", "will u",
        "do you have", "do you do", "do you know", "do you offer", "do u have", "do u do", "do u know", "do u offer",
        "anyone got", "anyone have", "able to", "possible", "available", "can i get", "could i get" },
}
-- "do you sell", "where does it drop": pergunta de outra coisa
local ELSEWHERE = { "sell", "sells", "drop", "drops", "dropped", "where do i get", "where do you get", "where can i get",
    "where to get", "where do i buy", "where can i buy", "where to buy", "where do i find", "where can i find" }
local MAT_WORD = { mats = true, mat = true, materials = true, material = true, reagents = true, reagent = true,
    regs = true, matts = true }
local OWNED = { have = true, got = true, my = true, own = true, with = true, has = true, ive = true }
local STARTS = { what = true, whats = true, which = true, how = true, ["do"] = true, does = true, is = true, are = true, any = true }

-- "i have mats": quem ja tem nao esta perguntando quais sao
local function OwnsMats(norm)
    local words = {}
    for w in norm:gmatch("%S+") do words[#words + 1] = w end
    if STARTS[words[1]] then return false end
    for i, w in ipairs(words) do
        if MAT_WORD[w] then
            for j = max(1, i - 3), i - 1 do if OWNED[words[j]] then return true end end
        end
    end
    return false
end

local function PlayerWords(kind)
    local out = {}
    for _, w in ipairs(List(List(Opt().words)[kind])) do
        w = Str(w)
        w = w and strtrim(Norm(w))
        if w and w ~= "" then out[#out + 1] = w end
    end
    return out
end

local function Common(kind)
    return List(Opt().common)[kind] ~= false
end

-- Textos nossos: a resposta de outro jogador com este addon nunca e pergunta.
local templates
NS.Listen("MENSAGENS", function() templates = nil end)

local SHORT_TEXT = { noMats = true, adMore = true, adTail = true, adText = true }

local function Templates()
    if templates then return templates end
    templates = {}
    local seen = {}
    local function Add(text)
        text = Str(text)
        if not text or seen[text] then return end
        seen[text] = true
        text = Lower(Visible(text)):gsub("{ask:(.-)}", "%1")
        local t = { open = text:find("^{") ~= nil }
        local letters = 0
        for part in (text .. "{x}"):gmatch("(.-){[^{}]*}") do
            if part ~= "" then
                t[#t + 1] = part
                letters = letters + select(2, part:gsub("[%a\128-\255]", ""))
                if #t == 1 then t.first = letters end
            end
        end
        -- sem livro salvo o fim do modelo some: a primeira frase inteira tambem serve
        local phrase = not t.open and t[1] and t[1]:match("^.-[%.!%?]%f[%s%z]")
        if phrase and select(2, phrase:gsub("[%a\128-\255]", "")) >= 12 then t.phrase = phrase end
        if letters >= 8 then templates[#templates + 1] = t end
    end
    for _, k in ipairs(List(Ask("Msg", "Keys"))) do
        if not SHORT_TEXT[k.key] then
            Add(k.default)
            Add(Ask("Msg", "Get", k.key))
        end
    end
    for _, r in ipairs(Rows()) do Add(ReplyText(r)) end
    return templates
end

local function IsTemplate(text)
    text = strtrim(Lower(Visible(text)))
    for _, t in ipairs(Templates()) do
        if not t.open and t.first >= 8 and text:sub(1, #t[1]) == t[1] then return true end
        if t.phrase and text:sub(1, #t.phrase) == t.phrase then return true end
        local at, all = 1, true
        for i, part in ipairs(t) do
            local a, b = text:find(part, at, true)
            if not a or (i == 1 and not t.open and a ~= 1) then
                all = false
                break
            end
            at = b + 1
        end
        if all then return true end
    end
    return false
end

-- gatilho especifico: a palavra mais longa que aparece na frase
local function Specific(text, norm)
    local best, size
    for _, row in ipairs(List(Ask("Chat", "Specific"))) do
        for _, w in ipairs(type(row) == "table" and List(row.words) or {}) do
            w = Str(w)
            if w and w ~= "" and ID(row.id) and #w > (size or 0) then
                local hit
                local compiled = Ask("Match", "Compile", w, "gatilho")
                if compiled then
                    local from, inside = nil, nil
                    local ok, a, _, c = NS.Safe(NS.Match.Find, text, compiled)
                    if ok then from, inside = a, c end
                    hit = from ~= nil and from ~= false and not inside
                end
                if not hit then
                    local plain = Norm(w)
                    hit = plain ~= "  " and norm:find(plain, 1, true) ~= nil
                end
                if hit then best, size = ID(row.id), #w end
            end
        end
    end
    return best
end

local function Learned(id)
    return Ask("Prof", "Learned", id) == true
end

-- O encantamento da pergunta, ou nil quando nao da pra ter certeza.
local function Choose(read, text, norm)
    local how, sure = List(read.how), List(read.sure)
    for _, id in ipairs(List(read.ids)) do if how[id] == "link" then return id end end
    if #List(read.unlearned) == 1 and #List(read.ids) == 0 and text:find("|Henchant:", 1, true) then
        return read.unlearned[1]
    end
    local id = Specific(text, norm)
    if id then return id end
    for _, one in ipairs(List(read.ids)) do if sure[one] then return one end end
    local only, count, seen = nil, 0, {}
    for _, list in ipairs({ List(read.ids), List(read.maybe) }) do
        for _, one in ipairs(list) do
            if not seen[one] and Learned(one) then
                seen[one] = true
                only, count = one, count + 1
            end
        end
    end
    if count == 1 then return only end
    if count == 0 and #List(read.unlearned) == 1 then return read.unlearned[1] end
    return nil
end

local function Names(read)
    return #List(read.ids) + #List(read.maybe) + #List(read.unlearned) > 0
end

-- "how much 4 crusader": o 4 e "for". So vale se com o 4 nada foi lido.
local function ReadText(text, asked)
    local read = Ask("Match", "Read", text, { assumeEnchant = true })
    read = type(read) == "table" and read or {}
    if asked and not Names(read) and not text:find("|H", 1, true) then
        local fixed = text:gsub("(%s)4(%s)", "%1for%2")
        if fixed ~= text then
            local again = Ask("Match", "Read", fixed, { assumeEnchant = true })
            if type(again) == "table" and Names(again) then return again end
        end
    end
    return read
end

local function KindOf(norm, read)
    local about = Names(read) or read.hasEnchant == true or read.unknownLink == true
    for _, kind in ipairs(KINDS) do
        local word = HasWord(norm, PlayerWords(kind))
        if word then return kind, word end
        if about and Common(kind) then
            word = HasWord(norm, COMMON[kind])
            if word and kind == "mats" and OwnsMats(norm) then word = nil end
            if word then return kind, word end
            if kind == "pode" and Names(read) and read.hasRequest then return kind, "?" end
        end
    end
    return nil
end

local function MissingBoP(id)
    local all = List(Ask("Prof", "Missing", id, 1))
    local out = {}
    for _, m in ipairs(all) do
        local info = type(m) == "table" and NS.ItemInfo(m.id)
        if info and info.bind == 1 then out[#out + 1] = m end
    end
    return #out > 0 and out or all
end

-- Le a pergunta sem mandar nada. reason diz por que nao ha resposta:
-- "vazia", "comando", "outra_pergunta", "modelo", "sem_pergunta",
-- "sem_encantamento", "desligada", "oculta", "mensagem_desligada".
function Answers.Read(text, medium, author)
    local out = { lines = {} }
    text, medium = Str(text), Medium(medium)
    local function No(reason)
        out.reason = reason
        return out
    end
    if not text or not text:find("%S") then return No("vazia") end
    if text:find("^!%a") or text:find("%s!%a") then return No("comando") end
    local norm = Norm(text)
    if HasWord(norm, ELSEWHERE) then return No("outra_pergunta") end
    if IsTemplate(text) then return No("modelo") end

    local asked = false
    for _, kind in ipairs(KINDS) do
        if HasWord(norm, COMMON[kind]) or HasWord(norm, PlayerWords(kind)) then asked = true end
    end
    local read = ReadText(text, asked)
    out.kind, out.word = KindOf(norm, read)
    if not out.kind then return No("sem_pergunta") end

    local kind, id = out.kind, Choose(read, text, norm)
    local reply, vars = nil, { name = Str(author) }
    if id then
        out.id, out.learned = id, Learned(id)
        vars.enchant, vars.mats = id, Reagents(id)
        local price, charge = Answers.Price(id)
        local can, why = Ask("Prof", "Available", id)
        if kind == "mats" and #vars.mats > 0 then
            reply = "qMats"
        elseif not out.learned then
            reply = "qNotLearned"
        elseif why == "sem_bop" and kind ~= "mats" then
            reply = "qNoBop"
            vars.missing = MissingBoP(id)
        elseif not can and (why == "desligada" or why == "oculta") then
            return No(why)
        elseif #vars.mats == 0 then
            reply = "loading"
        elseif price and charge then
            reply = "qPrice"
            vars.price = price
        else
            reply = kind == "preco" and "qFree" or "qCan"
        end
    else
        if medium ~= "whisper" then return No("sem_encantamento") end
        vars.price = Standard()
        reply = vars.price and "qUnknownPrice" or "qUnknown"
    end
    if not (Str(Ask("Msg", "Get", reply)) or ""):find("%S") then return No("mensagem_desligada") end
    out.reply, out.vars = reply, vars
    out.lines = List(Ask("Msg", "Preview", reply, nil, vars))
    return out
end

local HAVE = { qPrice = true, qCan = true, qFree = true, qMats = true }

local function AfterAnswer(author, read, text)
    if not (read.id and read.learned and HAVE[read.reply]) then return end
    local o = Opt()
    if o.addOrder then
        local order = Ask("Orders", "Ensure", author, "pergunta")
        if type(order) == "table" and not List(order.items)[read.id] then
            Ask("Orders", "Add", order.key, read.id, 1)
        end
    end
    if o.invite and not List(NS.Char().estado).pause and Ask("Group", "Has", author) ~= true then
        -- palavra de convite na mesma frase: o Group ja convidou
        local words = {}
        for _, w in ipairs(List(List(NS.DB().words).invite)) do
            if Str(w) then words[#words + 1] = strtrim(Norm(w)) end
        end
        if not HasWord(Norm(text), words) then Ask("Group", "Invite", author, "pergunta") end
    end
end

-- true = respondeu.
function Answers.Question(author, text, medium)
    author, text, medium = Str(author), Str(text), Medium(medium)
    local o = Opt()
    if not author or author == "" or not text or not medium then return false end
    if not o.on or not o[medium] or not Working() then return false end
    if Mine(author) or Ask("Msg", "SentByMe", text) == true then return false end
    if (Ask("People", "Ignored", author)) == true then return false end

    local read = Answers.Read(text, medium, author)
    if not read.reply then return false end
    local who = KeyOf(author)
    local mark = who .. "|" .. read.kind .. "|" .. tostring(read.id or "?")
    if Recent(lastAsked, mark, REPEAT) or Recent(lastReply, who, FLOOR) then return false end
    local delay = max(0, min(10, tonumber(o.delay) or 0))
    if not Send(author, medium, read.reply, read.vars, { delay = delay }) then return false end
    Mark(lastAsked, mark)
    Mark(lastReply, who)
    AfterAnswer(author, read, text)
    return true
end

NS.Locale.Add({
    ["o comando precisa começar com !"] = "the command must start with !",
    ["falta o nome do comando"] = "the command name is missing",
    ["comando longo demais (máximo 30)"] = "command too long (30 at most)",
    ["o comando não pode ter vírgula"] = "the command cannot contain a comma",
    ["falta a resposta"] = "the reply is missing", ["resposta longa demais"] = "reply too long",
    ["comando repetido"] = "repeated command", ["comandos demais"] = "too many commands",
    ["linha %d: %s"] = "line %d: %s",
})
