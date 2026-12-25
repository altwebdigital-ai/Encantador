-- Encantador - importar: copia uma vez os dados DO JOGADOR que tres addons
-- antigos deixaram salvos (Enchanting4Ever, Pro Enchanters, DisenchanterPlus).
-- So le as tabelas deles; nunca escreve nelas. Textos e listas de fabrica deles
-- nao vem. Contrato em docs/arq/10-base.md, secao 10.
--
-- Cada origem e uma lista de blocos: ler() monta o que seria copiado (sem mexer
-- em nada) e aplicar() grava pelas funcoes publicas dos modulos. Uniao nas
-- listas, o nosso vale nos valores soltos. Cada bloco roda protegido.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Import = {}
NS.Import = Import

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, huge, sort, abs = math.floor, math.huge, table.sort, math.abs

NS.Defaults("import", { done = {} })

local OLD_TIME = 30 * 86400     -- saldo sem hora: fica atras, fora de "hoje"
local SAME_PAY = 60             -- s: a mesma gorjeta anotada pelos dois addons

-------------------------------------------------------------------------------
-- Leitura desconfiada: tudo que vem de fora pode ter qualquer tipo
-------------------------------------------------------------------------------
local function Tab(v)
    if type(v) == "table" and not NS.IsSecret(v) then return v end
    return nil
end

local function Dig(v, ...)
    for i = 1, select("#", ...) do
        v = Tab(v)
        if not v then return nil end
        v = v[(select(i, ...))]
    end
    return Tab(v)
end

local function Str(v)
    if NS.IsSecret(v) or type(v) ~= "string" then return nil end
    v = strtrim(v)
    if v == "" then return nil end
    return v
end

local function Num(v)
    if NS.IsSecret(v) or (type(v) ~= "number" and type(v) ~= "string") then return nil end
    v = tonumber(v)
    if not v or v ~= v or v >= 2 ^ 53 or v <= -2 ^ 53 then return nil end
    return v
end

local function Int(v)
    v = Num(v)
    return v and floor(v) or nil
end

local function Pos(v)
    v = Int(v)
    return v and v > 0 and v or nil
end

local function Low(s)
    if NS.Vocab and NS.Vocab.Lower then return NS.Vocab.Lower(s) end
    return (s:lower())
end

-- pares em ordem fixa (numeros antes, depois textos): duas leituras iguais
local function Sorted(t)
    local keys = {}
    for k in pairs(Tab(t) or {}) do
        if type(k) == "number" or type(k) == "string" then keys[#keys + 1] = k end
    end
    sort(keys, function(a, b)
        if type(a) ~= type(b) then return type(a) == "number" end
        return a < b
    end)
    local i = 0
    return function()
        i = i + 1
        local k = keys[i]
        if k ~= nil then return k, t[k] end
    end
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- { id, id } | { [id] = true } | { [id] = { ... } } -> { id, ... }
local function IDs(map)
    local out, seen = {}, {}
    map = Tab(map)
    if not map then return out end
    local length = #map
    for k, v in Sorted(map) do
        local id
        if type(k) == "number" and k >= 1 and k <= length and type(v) == "number" then
            id = Pos(v)
        elseif v ~= false then
            id = Pos(k)
        end
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    return out
end

-- { "Nome", ... } | { [nome] = true } | { [chave] = "Nome" } -> { nome, ... }
local function Names(map)
    local out = {}
    for k, v in Sorted(map) do
        local name
        if type(k) == "number" then
            name = Str(v) or (Tab(v) and Str(v.name))
        elseif v ~= false then
            name = Str(v) or (Tab(v) and Str(v.name)) or Str(k)
        end
        if name then out[#out + 1] = name end
    end
    return out
end

-- { "a", "b" } ou "a, b"
local function WordsOf(v)
    local out = {}
    if Str(v) then
        for piece in v:gmatch("[^,\r\n]+") do
            if Str(piece) then out[#out + 1] = Str(piece) end
        end
    else
        for _, w in Sorted(v) do
            if Str(w) then out[#out + 1] = Str(w) end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- O personagem de agora nas chaves deles ("Nome-Reino" ou "Nome - Reino")
-------------------------------------------------------------------------------
local function Squash(s) return (Low(s):gsub("[ \t'%-]", "")) end

local function MyNames()
    local out = {}
    local function Add(v)
        v = Str(v)
        if v then out[Squash(v)] = true end
    end
    if NS.People and NS.People.Me then
        local ok, me = NS.Safe(NS.People.Me)
        if ok then Add(me) end
    end
    if UnitName then
        local first, second = UnitName("player")
        first, second = Str(first), Str(second)
        Add(first)
        if first and second then Add(first .. " " .. second) end
    end
    return out
end

local function Mine(map)
    map = Tab(map)
    if not map then return nil end
    -- No Forever o reino vem vazio ("Azr-" nos dados do Enchanting4Ever): vazio e um reino valido.
    local realm = GetRealmName and GetRealmName()
    if NS.IsSecret(realm) then return nil end
    realm = Squash(Str(realm) or "")
    local names, short = MyNames(), nil
    local full = NS.People and NS.People.Me and select(2, NS.Safe(NS.People.Me))
    full = Str(full) and Squash(full) or nil
    for k, v in Sorted(map) do
        if Str(k) and Tab(v) then
            -- o reino e o que vem depois de um "-" (o nome do reino pode ter outro)
            for at in k:gmatch("()%-") do
                local name = Squash(k:sub(1, at - 1))
                if Squash(k:sub(at + 1)) == realm and names[name] then
                    if name == full then return v, k end
                    short = short or { v, k }
                end
            end
        end
    end
    if short then return short[1], short[2] end
    return nil
end

-------------------------------------------------------------------------------
-- Aplicadores comuns: -> copiados, nao reconhecidos
-------------------------------------------------------------------------------
local function ApplyIgnored(names)
    local People = NS.People
    if not (People and People.Ignore and People.IgnoredList) then return 0 end
    local have = {}
    for _, row in ipairs(People.IgnoredList()) do
        if row.source == "lista" then have[row.key] = true end
    end
    local n = 0
    for _, name in ipairs(names) do
        local key = People.Key(name)
        if key and not have[key] and People.Ignore(name, true) then
            have[key] = true
            n = n + 1
        end
    end
    return n
end

local function ApplyWords(list, words)
    local Chat = NS.Chat
    if not (Chat and Chat.Words and Chat.SetWords) then return 0 end
    local merged, have, added = Chat.Words(list), {}, 0
    for _, w in ipairs(merged) do have[Low(w)] = true end
    for _, w in ipairs(words) do
        local low = Low(w)
        if not have[low] and #w <= 60 then
            have[low] = true
            merged[#merged + 1] = w
            added = added + 1
        end
    end
    if added == 0 then return 0 end
    local before = #Chat.Words(list)
    Chat.SetWords(list, merged)
    return #Chat.Words(list) - before       -- a lista tem teto
end

-- O que ja esta no caixa e nao veio de importacao (os dois addons ligados juntos)
local function Twin(rows, key, copper, t)
    for _, row in ipairs(rows) do
        local who = row.key or (row.name and NS.People and NS.People.Key(row.name))
        if row.copper == copper and who == key and abs((row.t or 0) - t) <= SAME_PAY then return true end
    end
    return false
end

-- O Pro Enchanters so guarda o total por cliente, e nele ja estao os pagamentos que
-- o Enchanting4Ever anotou um a um: do total entra so a sobra, em qualquer ordem.
local function PaidInE4E(key)
    local sum = 0
    for _, row in ipairs(NS.Ledger.List({ key = key }, 1, 100000)) do
        if row.kind == "pagamento" and Str(row.src) and row.src:find("^import:e4e:") then sum = sum + (row.orig or row.copper) end
    end
    return sum
end

local function TakeFromPE(key, copper)
    for _, row in ipairs(NS.Ledger.List({ key = key, kind = "saldo" }, 1, 100000)) do
        if row.src == "import:pe:" .. key then
            if row.copper > copper then NS.Ledger.Edit(row.id, row.copper - copper) else NS.Ledger.Remove(row.id) end
            return
        end
    end
end

local function ApplyPayments(list)
    local Ledger = NS.Ledger
    if not (Ledger and Ledger.Add) then return 0 end
    local ours = {}
    if Ledger.List then
        for _, row in ipairs(Ledger.List(nil, 1, 100000)) do
            if not (Str(row.src) and row.src:find("^import:")) then ours[#ours + 1] = row end
        end
    end
    local n = 0
    for _, p in ipairs(list) do
        local key = p.name and NS.People and NS.People.Key(p.name) or nil
        if not (p.kind == "pagamento" and p.t and Twin(ours, key, p.copper, p.t)) then
            p = NS.Copy(p)
            local both = key and Ledger.List and Ledger.Edit and Ledger.Remove
            if both and p.kind == "saldo" and p.src:find("^import:pe:") then p.copper = p.copper - PaidInE4E(key) end
            local id, why
            if p.copper > 0 then id, why = Ledger.Add(p) end
            if id and why ~= "repetido" then
                n = n + 1
                if both and p.kind == "pagamento" then TakeFromPE(key, p.copper) end
            end
        end
    end
    return n
end

-------------------------------------------------------------------------------
-- Enchanting4Ever
-------------------------------------------------------------------------------
-- { { id, value }, ... } de um mapa por spellID
local function BySpell(map)
    local out = {}
    for k, v in Sorted(map) do
        local id = Pos(k)
        if id and v then out[#out + 1] = { id = id, v = v } end
    end
    return out
end

local function ReadRecipes(char)
    local out = {}
    local Prof = NS.Prof
    if not Prof then return out end
    if next(NS.Char().prof.recipes) ~= nil then return out end      -- ja temos: ficam as nossas
    for _, row in ipairs(BySpell(char.recipes)) do
        local e = Tab(row.v)
        local name = e and Str(e.name)
        if name then
            local reagents = {}
            for _, r in Sorted(e.reagents) do
                r = Tab(r)
                local item = r and Pos(r.itemID or r.id or r[1])
                local count = r and Pos(r.count or r[2] or 1)
                if item and count then reagents[#reagents + 1] = { id = item, count = count } end
            end
            out[#out + 1] = { id = row.id, name = name, reagents = reagents }
        end
    end
    return out
end

-- Prof nao tem funcao publica pra receber receitas: grava direto e avisa.
local function ApplyRecipes(list)
    local p = NS.Char().prof
    if next(p.recipes) ~= nil then return 0 end
    for _, r in ipairs(list) do p.recipes[r.id] = { name = r.name, reagents = NS.Copy(r.reagents) } end
    if #list > 0 then NS.Emit("RECEITAS") end
    return #list
end

local function ReadSkill(char)
    local skill = Tab(char.skill)
    local level = skill and Pos(skill.level)
    if not (level and NS.Prof) or NS.Char().prof.skill > 0 then return {} end
    return { { level = level, max = Pos(skill.max) or level } }
end

local function ApplySkill(list)
    local p, s = NS.Char().prof, list[1]
    if not s or p.skill > 0 then return 0 end
    p.skill, p.max = s.level, s.max
    NS.Emit("RECEITAS")
    return 1
end

local function ApplyFavs(list)
    local Prof = NS.Prof
    if not (Prof and Prof.ToggleFav) then return 0 end
    local n = 0
    for _, row in ipairs(list) do
        if not Prof.IsFav(row.id) then
            Prof.ToggleFav(row.id)
            n = n + 1
        end
    end
    return n
end

local function ReadLimits(char)
    local out = {}
    for _, row in ipairs(BySpell(char.limits)) do
        local v = Tab(row.v)
        local left = v and Int(v.left)
        if v and v.off == true then left = 0 end
        if left and left >= 0 then out[#out + 1] = { id = row.id, left = left } end
    end
    return out
end

local function ApplyLimits(list)
    local Prof = NS.Prof
    if not (Prof and Prof.SetLimit) then return 0 end
    local n = 0
    for _, row in ipairs(list) do
        if Prof.Limit(row.id) == nil then
            Prof.SetLimit(row.id, row.left)
            n = n + 1
        end
    end
    return n
end

local function Items(map)
    local out = {}
    for k, v in Sorted(map) do
        local id, n = Pos(k), Pos(v)
        if id and n then out[id] = n end
    end
    return next(out) and out or nil
end

local function ReadGold(char, charKey)
    local gold = Tab(char.gold)
    if not gold then return {} end
    local rows = {}
    for _, e in Sorted(gold.log) do
        e = Tab(e)
        if e and Pos(e.copper) then rows[#rows + 1] = e end
    end
    local out, seen, sum, oldest = {}, {}, 0, nil
    for _, e in ipairs(rows) do
        local copper, t = Pos(e.copper), Pos(e.time)
        local name = Str(e.name)
        local tag = tostring(Str(e.id) or Pos(e.id) or (name or "?") .. "/" .. copper) .. "@" .. tostring(t or 0)
        seen[tag] = (seen[tag] or 0) + 1
        if seen[tag] > 1 then tag = tag .. "#" .. seen[tag] end
        sum = sum + copper
        if t and (not oldest or t < oldest) then oldest = t end
        out[#out + 1] = {
            kind = "pagamento", name = name, copper = copper, t = t, casts = Items(e.casts),
            theirs = Items(e.theirMats), src = "import:e4e:" .. charKey .. ":" .. tag,
        }
    end
    local rest = (Pos(gold.total) or 0) - sum
    if rest > 0 then
        out[#out + 1] = {
            kind = "saldo", copper = rest, t = oldest and oldest - 1 or NS.Now() - OLD_TIME,
            src = "import:e4e:" .. charKey .. ":saldo",
        }
    end
    return out
end

-- { key = "Reino-Faccao", id, price, t }
local function ReadPrices(db)
    local out = {}
    for key, map in Sorted(db.prices) do
        if Str(key) and key:find("-", 1, true) then
            for k, v in Sorted(map) do
                v = Tab(v)
                local id, price = Pos(k), v and Pos(v.price or v[1])
                if id and price then
                    out[#out + 1] = { key = key, id = id, price = price, t = Pos(v.time or v[2]) or 0 }
                end
            end
        end
    end
    return out
end

-- Nenhuma funcao de Prices guarda a hora de fora (Record carimba "agora"):
-- grava direto no mapa de leituras, so onde ainda nao ha leitura nossa.
local function ApplyPrices(list)
    if not NS.Prices then return 0 end
    local opt = NS.DB().prices
    if type(opt.seen) ~= "table" then opt.seen = {} end
    local n, now = 0, NS.Now()
    for _, p in ipairs(list) do
        if type(opt.seen[p.key]) ~= "table" then opt.seen[p.key] = {} end
        local map = opt.seen[p.key]
        if map[p.id] == nil and Count(map) < 1500 then
            map[p.id] = { p.price, p.t < now and p.t or now }
            n = n + 1
        end
    end
    if n > 0 then NS.Emit("PRECOS") end
    return n
end

local function E4E(db)
    local char, charKey = Mine(db.chars)
    local blocks = {}
    local function Block(label, read, apply) blocks[#blocks + 1] = { label = label, read = read, apply = apply } end
    if char then
        -- receitas antes dos favoritos: e delas que saem os nomes
        Block("Receitas", function() return ReadRecipes(char) end, ApplyRecipes)
        Block("Nível de Encantamento", function() return ReadSkill(char) end, ApplySkill)
        Block("Favoritos", function()
            local out = {}
            for _, row in ipairs(BySpell(char.favorites)) do out[#out + 1] = { id = row.id } end
            return out
        end, ApplyFavs)
        Block("Limites", function() return ReadLimits(char) end, ApplyLimits)
        Block("Pagamentos", function() return ReadGold(char, charKey) end, ApplyPayments)
    end
    Block("Jogadores ignorados", function() return Names(db.ignoredPlayers) end, ApplyIgnored)
    Block("Palavras de filtro", function() return WordsOf(db.ignoreWords) end,
        function(w) return ApplyWords("filter", w) end)
    Block("Palavras de gatilho", function() return WordsOf(db.triggerWords) end,
        function(w) return ApplyWords("trigger", w) end)
    Block("Preços lidos", function() return ReadPrices(db) end, ApplyPrices)
    return blocks, (not char) and "Não achei dados deste personagem (só os da conta)." or nil
end

-------------------------------------------------------------------------------
-- Pro Enchanters
-------------------------------------------------------------------------------
local RAID_TOKENS = {
    "{rt1}", "{rt2}", "{rt3}", "{rt4}", "{rt5}", "{rt6}", "{rt7}", "{rt8}",
    "{star}", "{circle}", "{coin}", "{diamond}", "{triangle}", "{moon}", "{square}", "{cross}", "{skull}",
}
-- as de fabrica daqui (Svc/Chat nao mostra a lista) e as genericas que
-- recusariam cliente de verdade
local FACTORY_WORDS = {
    "ench", "chanter", "inv", "invite", "wts", "selling", "sells", "sell", "service", "lfw", "lfm", "lfg",
    "your mats", "all", "all mats", "needs", "tips", "free", "recipe", "formula", "every", "work", "sham",
    "etc", "item", "learn", "craft",
}
local FACTORY_COMMANDS = { ["!help"] = true, ["!info"] = true, ["!addon"] = true }

local function Bare(word)
    return (Low(word):gsub("[%[%]]", ""):gsub("[ \t]+", " "))
end

local function OwnWords(value)
    local skip = {}
    for _, w in ipairs(RAID_TOKENS) do skip[Bare(w)] = true end
    for _, w in ipairs(FACTORY_WORDS) do skip[w] = true end
    if NS.Chat and NS.Chat.Suggested then
        for _, list in ipairs({ "filter", "trigger", "invite" }) do
            for _, w in ipairs(NS.Chat.Suggested(list)) do skip[Bare(w)] = true end
        end
    end
    local out = {}
    for _, w in ipairs(WordsOf(value)) do
        local low = Low(w)
        -- a frase de "funcao desligada" que eles gravam numa lista vazia
        local sentence = #w > 60 or low:find("disabled", 1, true) or low:find("re-enable", 1, true)
        if not sentence and not skip[Bare(w)] then out[#out + 1] = w end
    end
    return out
end

local function ReadCommands(list)
    local out = {}
    local function Add(cmd, reply)
        cmd, reply = Str(cmd), Str(reply)
        if not (cmd and reply) then return end
        cmd = Low(cmd)
        if cmd:sub(1, 1) ~= "!" then cmd = "!" .. cmd end
        if not FACTORY_COMMANDS[cmd] then out[#out + 1] = { cmd = cmd, reply = reply } end
    end
    for k, v in Sorted(list) do
        if type(k) == "string" then
            Add(k, v)
        elseif Tab(v) then
            if v.cmd or v.command then
                Add(v.cmd or v.command, v.reply or v.response or v.msg)
            elseif type(v[1]) == "string" then
                Add(v[1], v[2])
            else
                for cmd, reply in Sorted(v) do Add(cmd, reply) end
            end
        end
    end
    return out
end

local function ApplyCommands(list)
    local Answers = NS.Answers
    if not (Answers and Answers.SetCommand and Answers.Commands) then return 0 end
    local have = {}
    for _, row in ipairs(Answers.Commands()) do have[row.cmd] = true end
    local n = 0
    for _, row in ipairs(list) do
        if not have[row.cmd] and Answers.SetCommand(nil, row.cmd, row.reply) then
            have[row.cmd] = true
            n = n + 1
        end
    end
    return n
end

local function Plain(name)
    name = Low(name):gsub("\226\128\147", "-"):gsub("\226\128\148", "-"):gsub("[ \t]+", " ")
    return (strtrim(name):gsub("^enchant ", ""))
end

-- chave deles (ENCH...), nome ou spellID -> spellID que o addon conhece
local function Resolver()
    local Prof = NS.Prof
    local byName, built = {}, false
    local locales = Dig(_G.ProEnchantersTables, "Locales") or {}
    local function Build()
        built = true
        if not (Prof and Prof.All) then return end
        for _, r in ipairs(Prof.All({ hidden = "todas" })) do
            if r.name then byName[Plain(r.name)] = r.id end
            if r.en then byName[Plain(r.en)] = r.id end
        end
    end
    -- nomes da chave: Locales[chave], Locales[chave][idioma] ou Locales[idioma][chave]
    local function NamesOf(key)
        local out = {}
        local direct = locales[key]
        if Str(direct) then out[#out + 1] = direct end
        for _, v in Sorted(Tab(direct)) do
            if Str(v) then out[#out + 1] = v end
        end
        for _, v in Sorted(locales) do
            if Tab(v) and Str(v[key]) then out[#out + 1] = v[key] end
        end
        out[#out + 1] = key
        return out
    end
    return function(value)
        local id = type(value) == "number" and Pos(value)
        if id then return Prof and Prof.Get(id) and id or nil end
        value = Str(value)
        if not value then return nil end
        if not built then Build() end
        for _, name in ipairs(NamesOf(value)) do
            local found = byName[Plain(name)]
            if found then return found end
        end
        return nil
    end
end

local function Flagged(map)
    local out = {}
    for k, v in Sorted(map) do
        if v == true or v == 1 or Tab(v) then out[#out + 1] = k end
    end
    return out
end

local function ApplyByKey(list, has, set)
    local resolve = Resolver()
    local n, unknown = 0, 0
    for _, key in ipairs(list) do
        local id = resolve(key)
        if not id then
            unknown = unknown + 1
        elseif not has(id) then
            set(id)
            n = n + 1
        end
    end
    return n, unknown
end

local function ReadCosts(options)
    local out = {}
    for k, v in Sorted(Dig(options, "QuestionTriggers", "Costs")) do
        v = Tab(v)
        if v then
            local text = Str(v.cost) or (Num(v.cost) and tostring(v.cost)) or ""
            local enchant = v.enchant or (type(k) == "string" and k) or nil
            if enchant and (text ~= "" or v.charge == false) then
                out[#out + 1] = { enchant = enchant, text = text, charge = v.charge ~= false }
            end
        end
    end
    return out
end

local function ApplyCosts(list)
    local Answers = NS.Answers
    if not (Answers and Answers.SetPrice) then return 0 end
    local resolve = Resolver()
    local n, unknown = 0, 0
    for _, row in ipairs(list) do
        local id = resolve(row.enchant)
        if not id then
            unknown = unknown + 1
        elseif NS.DB().answers.prices[id] == nil then
            -- so da pra saber se ja ha preco proprio olhando o salvo (Price mistura o padrao)
            if Answers.SetPrice(id, row.text, row.charge) then n = n + 1 end
        end
    end
    return n, unknown
end

local negatives = 0

local function ReadLog(log)
    local out = {}
    negatives = 0
    for name, amounts in Sorted(log) do
        if Str(name) and Tab(amounts) then
            local net = 0
            for _, v in Sorted(amounts) do net = net + (Int(v) or 0) end
            local key = NS.People and NS.People.Key(name) or Low(strtrim(name))
            if key and net ~= 0 then
                if net < 0 then negatives = negatives + 1 end
                out[#out + 1] = {
                    kind = net > 0 and "saldo" or "despesa", copper = abs(net),
                    name = NS.People and NS.People.Display(name) or name,
                    t = NS.Now() - OLD_TIME, src = "import:pe:" .. key,
                }
            end
        end
    end
    return out
end

local function PE()
    local options = Tab(_G.ProEnchantersOptions) or {}
    local blocks = {}
    local function Block(label, read, apply) blocks[#blocks + 1] = { label = label, read = read, apply = apply } end
    Block("Jogadores ignorados", function() return Names(options.ignoredplayers) end, ApplyIgnored)
    for _, w in ipairs({
        { "Palavras de gatilho", "triggerwords", "trigger" },
        { "Palavras de convite", "invwords", "invite" },
        { "Palavras de filtro", "filteredwords", "filter" },
    }) do
        Block(w[1], function() return OwnWords(options[w[2]]) end, function(list) return ApplyWords(w[3], list) end)
    end
    Block("Comandos com !", function() return ReadCommands(options.whispertriggers) end, ApplyCommands)
    Block("Preços cobrados", function() return ReadCosts(options) end, ApplyCosts)
    Block("Saldo por cliente", function() return ReadLog(_G.ProEnchantersLog) end, ApplyPayments)
    Block("Favoritos", function() return Flagged(options.favorites) end, function(list)
        return ApplyByKey(list, NS.Prof.IsFav, NS.Prof.ToggleFav)
    end)
    Block("Alto valor", function() return Flagged(options.HighValueEnchants) end, function(list)
        return ApplyByKey(list, NS.Prof.IsHigh, function(id) NS.Prof.SetHigh(id, true) end)
    end)
    return blocks
end

-------------------------------------------------------------------------------
-- DisenchanterPlus
-------------------------------------------------------------------------------
local CLASS_BY_TYPE = { armor = 4, armadura = 4, weapon = 2, arma = 2 }

local function ReadHistory(db)
    local items = Dig(db, "global", "data", "items") or Dig(db, "data", "items")
    local out = {}
    for k, e in Sorted(items) do
        local id = Pos(k)
        local found = id and Tab(e) and Tab(e.EnchantingItems)
        if found then
            local mats = {}
            for matKey, m in Sorted(found) do
                local matID = Pos(matKey)
                m = Tab(m)
                if matID and m then
                    local dist = {}
                    for amount, seen in Sorted(m.Distribution) do
                        if Pos(amount) and Pos(seen) then dist[Pos(amount)] = Pos(seen) end
                    end
                    -- Items = vezes que saiu, Quantity = quantidade somada
                    mats[matID] = { times = Pos(m.Items), qty = Pos(m.Quantity), dist = dist }
                end
            end
            if next(mats) then
                local kind = Str(e.ItemType)
                out[#out + 1] = {
                    id = id, name = Str(e.ItemName), link = Str(e.ItemLink), quality = Int(e.Quality),
                    ilvl = Pos(e.ItemLevel), classID = kind and CLASS_BY_TYPE[Low(kind)] or nil, mats = mats,
                }
            end
        end
    end
    return out
end

local function ApplyHistory(list)
    if not (NS.Learn and NS.Learn.Import) then return 0 end
    return (NS.Learn.Import(list))
end

local function ReadNever(db)
    local char = Mine(db.char)
    return IDs(Dig(char, "general", "permanentIgnoredItems"))
end

local function ApplyNever(list)
    local Guard = NS.Guard
    if not (Guard and Guard.Never) then return 0 end
    local n = 0
    for _, id in ipairs(list) do
        if not Guard.IsNever(id) and Guard.Never(id, true) then n = n + 1 end
    end
    return n
end

local function DP(db)
    return {
        { label = "Desencantes aprendidos (itens)", read = function() return ReadHistory(db) end, apply = ApplyHistory },
        { label = "Itens que nunca desencanto", read = function() return ReadNever(db) end, apply = ApplyNever },
    }
end

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
local SOURCES = {
    { key = "e4e", title = "Enchanting4Ever", globals = { "Enchanting4EverDB" }, build = E4E, templates = true },
    { key = "pe", title = "Pro Enchanters", globals = { "ProEnchantersOptions", "ProEnchantersLog" }, build = PE,
        templates = true },
    { key = "dp", title = "DisenchanterPlus", globals = { "DisenchanterPlusDB" }, build = DP },
}
local TEMPLATES = "Os textos das mensagens não são copiados: cole os seus em Mensagens se quiser."

local function Done() return NS.DB().import.done end

-- -> { { label, apply, data } }, nota | nil quando o addon antigo nao esta ligado
local function Plan(source)
    local present = false
    for _, name in ipairs(source.globals) do
        if Tab(_G[name]) then present = true end
    end
    if not present then return nil end
    local ok, blocks, note = NS.Safe(source.build, Tab(_G[source.globals[1]]) or {})
    if not ok or not blocks then return nil end
    local plan = {}
    for _, block in ipairs(blocks) do
        local read, data = NS.Safe(block.read)
        if not read or type(data) ~= "table" then
            plan[#plan + 1] = { label = block.label, failed = true }
        elseif #data > 0 then
            plan[#plan + 1] = { label = block.label, apply = block.apply, data = data }
        end
    end
    return plan, note
end

function Import.Available()
    local out = {}
    for _, source in ipairs(SOURCES) do
        local plan, note = Plan(source)
        local lines = {}
        for _, block in ipairs(plan or {}) do
            if block.data then lines[#lines + 1] = NS.T("%s: %d", NS.T(block.label), #block.data) end
        end
        if #lines > 0 then
            if note then lines[#lines + 1] = NS.T(note) end
            out[#out + 1] = { key = source.key, title = source.title, lines = lines, done = Num(Done()[source.key]) }
        end
    end
    return out
end

local function Apply(source)
    local plan, note = Plan(source)
    if not plan or #plan == 0 then return { NS.T("Nada para importar de %s.", source.title) } end
    local lines = {}
    for _, block in ipairs(plan) do
        local ok, n, unknown
        if not block.failed then ok, n, unknown = NS.Safe(block.apply, block.data) end
        if not ok then
            lines[#lines + 1] = NS.T("%s: não deu para ler (veja /enc erros).", NS.T(block.label))
        else
            local line = NS.T("%s: %d de %d copiados.", NS.T(block.label), tonumber(n) or 0, #block.data)
            if unknown and unknown > 0 then
                line = line .. " " .. NS.T("%d não reconhecidos: abra o Encantamento e importe de novo.", unknown)
            end
            lines[#lines + 1] = line
        end
    end
    if source.key == "pe" and negatives > 0 then
        lines[#lines + 1] = NS.T("Clientes com saldo negativo entraram como despesa: %d", negatives)
    end
    if note then lines[#lines + 1] = NS.T(note) end
    if source.templates then lines[#lines + 1] = NS.T(TEMPLATES) end
    Done()[source.key] = NS.Now()
    NS.Emit("IMPORTADO", source.key, lines)
    return lines
end

-- -> linhas do relatorio. Ja importado: pergunta antes, devolve o aviso, e o
-- relatorio sai no chat (e no sinal IMPORTADO) depois do "Sim".
function Import.Run(key)
    local source
    for _, s in ipairs(SOURCES) do
        if s.key == key then source = s end
    end
    if not source then return { NS.T("Nada para importar.") } end
    if not Done()[key] then return Apply(source) end
    if not Plan(source) then return { NS.T("Nada para importar de %s.", source.title) } end
    NS.Confirm(NS.T("Importar de %s de novo? Nada é duplicado, mas o que você apagou depois pode voltar.",
        source.title), function()
        for _, line in ipairs(Apply(source)) do NS.Print("%s", line) end
    end)
    return { NS.T("%s já foi importado: confirme na caixa para importar de novo.", source.title) }
end

NS.Locale.Add({
    ["Receitas"] = "Recipes",
    ["Nível de Encantamento"] = "Enchanting skill",
    ["Favoritos"] = "Favorites",
    ["Limites"] = "Limits",
    ["Pagamentos"] = "Payments",
    ["Jogadores ignorados"] = "Ignored players",
    ["Palavras de filtro"] = "Filter words",
    ["Palavras de gatilho"] = "Trigger words",
    ["Palavras de convite"] = "Invite words",
    ["Preços lidos"] = "Scanned prices",
    ["Comandos com !"] = "! commands",
    ["Preços cobrados"] = "Your prices",
    ["Saldo por cliente"] = "Balance per customer",
    ["Alto valor"] = "High value",
    ["Desencantes aprendidos (itens)"] = "Learned disenchants (items)",
    ["Itens que nunca desencanto"] = "Items I never disenchant",
    ["Não achei dados deste personagem (só os da conta)."] = "No data for this character (account data only).",
    ["Os textos das mensagens não são copiados: cole os seus em Mensagens se quiser."] =
        "Message templates are not copied: paste your own texts in Messages if you like.",
    ["Nada para importar de %s."] = "Nothing to import from %s.",
    ["Nada para importar."] = "Nothing to import.",
    ["%s: %d"] = "%s: %d",
    ["%s: não deu para ler (veja /enc erros)."] = "%s: could not be read (see /enc erros).",
    ["%s: %d de %d copiados."] = "%s: %d of %d copied.",
    ["%d não reconhecidos: abra o Encantamento e importe de novo."] =
        "%d not recognised: open Enchanting and import again.",
    ["Clientes com saldo negativo entraram como despesa: %d"] =
        "Customers with a negative balance were added as expenses: %d",
    ["Importar de %s de novo? Nada é duplicado, mas o que você apagou depois pode voltar."] =
        "Import from %s again? Nothing is duplicated, but things you deleted since may come back.",
    ["%s já foi importado: confirme na caixa para importar de novo."] =
        "%s was already imported: confirm in the box to import again.",
})
