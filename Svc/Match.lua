-- Encantador - leitor de texto: transforma o que o cliente escreve em receitas.
-- Um leitor so pra pedidos, perguntas, comandos, gatilhos e pagina de teste.
-- Contrato: docs/arq/40-atendimento.md, secao 3. Vocabulario: Data/Vocab.lua.
--
-- Caminho de uma linha:
--   Prepare    tira links, cores e pontuacao -> palavras simples ("plain")
--   Canon      palavras -> fichas com classe (slot, stat, tier, num, ...)
--   Units      fichas -> pecas: slot | efeito (com degrau e numero) | item
--   Pair       casa cada efeito com um slot, vizinho ou emprestado
--   Judge      efeito + slot + degrau + numero -> receitas e grau de certeza
-- O indice (receitas por efeito e por atributo) nasce do NS.Prof.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Match = {}
NS.Match = Match

local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next
local concat, sort = table.concat, table.sort
local min, abs = math.min, math.abs

NS.Defaults("words", { aliases = {} })

local MAX_TEXT = 500
local NO_TIER = 4                                       -- receita sem degrau no nome
-- Valem como degrau so aqui: "Advanced Mining" e "Mining", "Mighty Intellect" e "Intellect"
local EXTRA_TIER = { advanced = 5.5, mighty = 8 }
local LETTER = "[%w\128-\255]"

local function Trim(s) return NS.Vocab.Trim(s) end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    return tonumber(v)
end

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok and not NS.IsSecret(v) then return v end
    return nil
end

local function Plain(text)                              -- minusculas sem acento
    return NS.Vocab.Fold(NS.Vocab.Lower(text))
end

-------------------------------------------------------------------------------
-- 1. Texto -> palavras simples
-------------------------------------------------------------------------------
-- Tira cores, icones e links. Cada link vira uma marca \1n\1 no texto.
local function CutLinks(text)
    local links = {}
    text = text:sub(1, 3000)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
    text = text:gsub("\1", " "):gsub("|T.-|t", " "):gsub("|A.-|a", " "):gsub("|K.-|k", " "):gsub("|n", " ")
    text = text:gsub("|H([^|]*)|h(.-)|h", function(data, label)
        links[#links + 1] = {
            kind = data:match("^(%a+)") or "", data = data, id = tonumber(data:match("^%a+:([0-9]+)")),
            label = (label:gsub("^[ \t\r\n]*%[", ""):gsub("%][ \t\r\n]*$", "")),
        }
        return " \1" .. #links .. "\1 "
    end)
    return text, links
end

-- Texto sem links -> lista de palavras; "|" separa partes, \1n\1 e um link.
local function SplitWords(text)
    local s = Plain(text)
    s = s:gsub("{%w+}", " ")                                                -- {star}
    s = s:gsub("\226\128[\152\153\155]", ""):gsub("\194\180", ""):gsub("['`]", "")
    s = s:gsub("\226[\128-\191][\128-\191]", " "):gsub("\194[\128-\191]", " ")
    s = s:gsub("\240[\128-\191][\128-\191][\128-\191]", " ")                -- carinhas
    s = s:gsub("[0-9]+%.[0-9]+", " "):gsub("([0-9])%+", "%1 ")
    -- 1 e 2 soltos costumam ser quantidade; com "+" sao valor: guardados como "02"
    s = s:gsub("%+([12]h)", " | %1"):gsub("%+([12])%f[^0-9]", " 0%1 "):gsub("%+([0-9])", " %1")
    s = s:gsub("[,;/&+|]", " | "):gsub("[^%w\1|\128-\255]", " ")
    local out = {}
    for w in s:gmatch("[^ ]+") do out[#out + 1] = w end
    return out
end

-- Dicionario do jogador (words.aliases): palavra ou frase -> o que ela quer dizer.
local function ApplyAliases(words)
    local db = NS.DB().words
    local map = type(db) == "table" and db.aliases
    if type(map) ~= "table" or next(map) == nil then return words end
    local list = {}
    for from, to in pairs(map) do
        if type(from) == "string" and type(to) == "string" then
            local a, b = concat(SplitWords(from), " "), concat(SplitWords(to), " ")
            if a ~= "" then list[#list + 1] = { from = a, to = b } end
        end
    end
    sort(list, function(x, y)
        if #x.from ~= #y.from then return #x.from > #y.from end
        return x.from < y.from
    end)
    -- a troca vira marca primeiro: um apelido nunca age sobre o resultado de outro
    local s = " " .. concat(words, "  ") .. " "
    for i, a in ipairs(list) do
        local at, find = 1, " " .. a.from:gsub(" ", "  ") .. " "
        while true do
            local p, q = s:find(find, at, true)
            if not p then break end
            s = s:sub(1, p) .. "\2" .. i .. "\2" .. s:sub(q)
            at = p + 1
        end
    end
    local out = {}
    for w in s:gmatch("[^ ]+") do
        local a = list[tonumber(w:match("^\2([0-9]+)\2$")) or 0]
        if a then
            for x in a.to:gmatch("[^ ]+") do out[#out + 1] = x end
        else
            out[#out + 1] = w
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- 2. Palavras -> fichas { w = canonica, c = classe }
-- classes: slot (s = slot), stat, tier (n), num (n), school, def, word (palavra de
-- efeito de alguma receita), ench, filler, sep, link, other
-------------------------------------------------------------------------------
local function OneEdit(a, b)
    local la, lb = #a, #b
    if abs(la - lb) > 1 then return false end
    local i = 1
    while i <= la and i <= lb and a:byte(i) == b:byte(i) do i = i + 1 end
    if la == lb then
        if a:sub(i + 1) == b:sub(i + 1) then return true end
        return a:sub(i, i) == b:sub(i + 1, i + 1) and a:sub(i + 1, i + 1) == b:sub(i, i) and a:sub(i + 2) == b:sub(i + 2)
    elseif la > lb then
        return a:sub(i + 1) == b:sub(i)
    end
    return a:sub(i) == b:sub(i + 1)
end

-- Palavra desconhecida de 6+ letras a uma letra de UMA palavra nossa (tambem de
-- 6+ e com a mesma inicial: "starts" nao vira "stats", nem "wealth" vira "health").
local function Spell(w, idx)
    if #w < 6 or not w:find("^[a-z]+$") or NS.Vocab.NO_FIX[w] then return w end
    local hit = idx.fixed[w]
    if hit then return hit end
    local V = NS.Vocab
    -- "crusade" e "crusader" dao no mesmo lugar: isso ainda e uma palavra so
    local function Meaning(x) return V.ENCHANT_WORDS[x] and "ench" or V.SLOT_WORDS[x] or V.ALIAS[x] or x end
    hit = w
    local found
    for _, good in ipairs(idx.fixable[w:sub(1, 1)] or {}) do
        if OneEdit(w, good) then
            if found and Meaning(found) ~= Meaning(good) then
                found = nil
                break
            end
            found = found or good
        end
    end
    if idx.fixedCount > 2000 then idx.fixed, idx.fixedCount = {}, 0 end
    idx.fixed[w] = found or hit
    idx.fixedCount = idx.fixedCount + 1
    return found or hit
end

-- A palavra pode vir colada num numero? ("30sp", "7stam", "agi15")
local function Gluable(w)
    local V = NS.Vocab
    local to = V.ALIAS[w] or w
    return V.STATWORD[to] ~= nil or V.SCHOOLS[to] == true or to == "spell" or to == "resistance" or to == "damage" or w == "def"
end

local function IsKnown(w, idx)
    return NS.Vocab.Known(w) or (idx ~= nil and idx.words[w] == true)
end

local function Class(w, idx)
    local V = NS.Vocab
    if w == "|" or V.SEPARATORS[w] then return "sep" end
    if w:find("^[0-9]+$") then return #w <= 5 and "num" or "other" end
    if V.SLOT_WORDS[w] then return "slot" end
    if V.Tier(w) or EXTRA_TIER[w] then return "tier" end
    if w == "def" then return "def" end
    if V.STATWORD[w] then return "stat" end
    if V.SCHOOLS[w] then return "school" end
    if V.ENCHANT_WORDS[w] then return "ench" end
    if V.FILLER[w] then return "filler" end
    if w:find("^\1[0-9]+\1$") then return "link" end
    if idx and idx.words[w] then return "word" end
    return "other"
end

local function Token(w, idx)
    local V = NS.Vocab
    local t = { w = w, c = Class(w, idx) }
    if t.c == "slot" then
        t.s = V.SLOT_WORDS[w]
        t.w = t.s
    elseif t.c == "tier" then
        t.n = V.Tier(w) or EXTRA_TIER[w]
    elseif t.c == "num" then
        t.n = tonumber(w)
        t.count = t.n <= 2 and w:sub(1, 1) ~= "0"
        t.w = string.format("%d", t.n)
    elseif t.c == "sep" then
        t.hard = w == "|"
        t.w = "|"
    end
    return t
end

-- 1a passada: erros, plural, numero colado. Devolve as palavras "simples", onde
-- as frases de pedido, oferta e cidade sao procuradas.
local function Tidy(words, idx)
    local V, out = NS.Vocab, {}
    for _, w in ipairs(words) do
        w = V.TYPO[w] or w
        if IsKnown(w, idx) or w:find("^[|\1]") or w:find("^[0-9]+$") then
            out[#out + 1] = w
        else
            local n, tail = w:match("^([0-9]+)([a-z\128-\255][a-z0-9\128-\255]*)$")
            local head, m = w:match("^([a-z]+)([0-9]+)$")
            local hand, weapon = w:match("^([12]h)([a-z]+)$")
            if n and Gluable(tail) then
                out[#out + 1] = n
                out[#out + 1] = tail
            elseif head and Gluable(head) then
                out[#out + 1] = head
                out[#out + 1] = m
            elseif hand and V.SLOT_WORDS[weapon] then
                out[#out + 1] = hand
            elseif w:find("^lf[0-9]+$") then
                out[#out + 1] = "lf"
            elseif #w >= 4 and w:sub(-1) == "s" and IsKnown(w:sub(1, -2), idx) and not V.WEAK_SLOT[w:sub(1, -2)] then
                out[#out + 1] = w:sub(1, -2)
            else
                out[#out + 1] = idx and Spell(w, idx) or w
            end
        end
    end
    return out
end

-- 2a passada: apelidos e pares -> fichas
local function Canon(words, idx)
    local V, a, out = NS.Vocab, {}, {}
    for i, w in ipairs(words) do
        local to = V.ALIAS[w]
        a[i] = (to and not to:find(" ", 1, true)) and to or w
    end
    local function Push(text)
        if V.STATWORD[text] or not text:find(" ", 1, true) then
            out[#out + 1] = Token(text, idx)
        else
            for w in text:gmatch("[^ ]+") do out[#out + 1] = Token(w, idx) end
        end
    end
    local i = 1
    while i <= #a do
        local used
        for n = min(4, #a - i + 1), 2, -1 do
            local to = V.Pair(concat(a, " ", i, i + n - 1))
            if to then
                Push(to)
                used = n
                break
            end
        end
        if not used then
            Push(V.ALIAS[a[i]] or a[i])
            used = 1
        end
        i = i + used
    end
    return out
end

-- Nomes de habilidade e de item que parecem encantamento saem do caminho.
local function DropAbilities(words)
    local s = " " .. concat(words, " ") .. " "
    local hit
    for _, phrase in ipairs(NS.Vocab.NOT_ENCHANT) do
        local p, q = s:find(" " .. phrase .. " ", 1, true)
        while p do
            s, hit = s:sub(1, p) .. "~" .. s:sub(q), true
            p, q = s:find(" " .. phrase .. " ", p, true)
        end
    end
    if not hit then return words end
    local out = {}
    for w in s:gmatch("[^ ]+") do out[#out + 1] = w end
    return out
end

local EFFECT_CLASS = { stat = true, school = true, def = true, word = true }
local SKIP = { filler = true, ench = true }             -- nao separam um efeito do seu slot

-- proxima ficha que importa na mesma parte (pula recheio); nil no separador
local function Next(tk, i, alsoTier)
    for j = i + 1, #tk do
        local c = tk[j].c
        if c == "sep" then return nil end
        if not SKIP[c] and not (alsoTier and c == "tier") then return tk[j], j end
    end
end

local function Prev(tk, i)
    for j = i - 1, 1, -1 do
        local c = tk[j].c
        if c == "sep" then return nil end
        if not SKIP[c] then return tk[j], j end
    end
end

-- "oh", "back", "hands" so viram slot com um vizinho que confirme.
local function WeakSlots(tk)
    local V = NS.Vocab
    local function Confirms(t, need)
        if not t then return false end
        if need then return need[t.w] == true end
        return t.c == "stat" or t.c == "ench" or t.c == "school" or t.c == "def" or (t.c == "num" and not t.unit)
    end
    for i, t in ipairs(tk) do
        local slot = V.WEAK_SLOT[t.w]
        if slot and t.c == "other" then
            local need = V.WEAK_ONLY_NEAR[t.w]
            local before, after = Prev(tk, i), tk[i + 1]
            local yes = Confirms(before, need) or Confirms(tk[i - 1], need)
            if not yes and not need then
                yes = Confirms(after)
            elseif not yes and after and (after.c == "tier" or after.c == "num") then
                yes = Confirms(Next(tk, i + 1), need) or Confirms(Next(tk, i, true), need)    -- "oh sup int", "oh 8 int"
            end
            if yes then t.c, t.s, t.w = "slot", slot, slot end
        end
    end
end

-- Numero que nao e valor: preco, nivel, minutos, skill do encantador.
local function MarkUnits(tk)
    local V = NS.Vocab
    for i, t in ipairs(tk) do
        if t.c == "num" then
            local a, b = tk[i + 1], tk[i - 1]
            t.unit = (a and (V.UNITS[a.w] or a.c == "ench")) and true or (b and V.BEFORE_NUMBER[b.w]) and true or false
            -- "min" ja virou "minor": "5 min" sem efeito depois sao minutos
            if a and a.c == "tier" and a.n == 2 and not (Next(tk, i, true) and EFFECT_CLASS[Next(tk, i, true).c]) then t.unit = true end
        end
    end
end

-------------------------------------------------------------------------------
-- 3. Indice de receitas
-------------------------------------------------------------------------------
local index                                             -- o que vale agora
local building = 0                                      -- senha da montagem em fatias
local phraseCache, generatedCache

local function Insert(root, words, value)
    local node = root
    for _, w in ipairs(words) do
        node.kids = node.kids or {}
        node.kids[w] = node.kids[w] or {}
        node = node.kids[w]
    end
    node.value = node.value or value
    return node.value
end

-- maior frase do indice a partir da ficha i (pulando recheio) -> valor, ultima ficha
local function Longest(root, tk, i)
    local node, value, last = root, nil, nil
    local j = i
    while j <= #tk do
        local t = tk[j]
        local kid = node.kids and node.kids[t.w]
        if kid then
            node = kid
            if node.value then value, last = node.value, j end
        elseif j == i or not SKIP[t.c] then
            break
        end
        j = j + 1
    end
    return value, last
end

local function NewIndex()
    return { rev = NS.Vocab.rev, list = {}, byID = {}, byKey = {}, byStat = {}, words = {}, names = {}, core = {}, other = {},
        fixed = {}, fixedCount = 0, fixable = {}, families = {} }
end

local function ExactKey(name)
    return (Trim(NS.Vocab.Lower(name)):gsub("[ \t\r\n]+", " "))
end

local function AddTo(map, key, e)
    local list = map[key]
    if not list then
        map[key] = { e }
    elseif list[#list] ~= e then
        list[#list + 1] = e
    end
end

-- Nome do efeito -> palavras sem degrau, degrau, slot escrito nele
local function ReadEffect(effect, slot)
    local tier, core = nil, {}
    local tk = Canon(Tidy(SplitWords(effect)))
    for i, t in ipairs(tk) do
        if t.c == "tier" and not tier and i == 1 then
            tier = t.n
        elseif t.c == "slot" and i == #tk and #core > 0 and (t.s == slot or t.s == "weapon") then
            break                                       -- "Fiery Weapon" = "fiery"
        elseif t.c ~= "filler" and t.c ~= "sep" and t.c ~= "ench" then
            core[#core + 1] = t.w
        end
    end
    return core, tier
end

local function AddRecipe(idx, r)
    local id = type(r) == "table" and Num(r.id)
    if not id or idx.byID[id] then return end
    local names = {}
    if Text(r.en) then names[1] = r.en end
    if Text(r.name) and r.name ~= r.en then names[#names + 1] = r.name end
    if #names == 0 then return end
    local V = NS.Vocab
    local e = { id = id, name = names[#names], en = names[1], learned = r.learned == true, tier = NO_TIER, keys = {}, stats = {},
        short = Text(r.short) or "", value = Num(r.value), strength = Num(r.strength) or 0,
        slot = V.SLOT_EN[Text(r.slot) or ""] and r.slot or "other" }
    for i, name in ipairs(names) do
        local slot, effect = V.SlotOfName(name)
        if e.slot == "other" then e.slot = slot end
        AddTo(idx.names, ExactKey(name), e)
        AddTo(idx.names, ExactKey((name:gsub("^[Ee]nchant[ \t\r\n]+", ""))), e)
        if slot ~= "other" or e.slot ~= "other" then
            local core, tier = ReadEffect(effect, e.slot)
            if #core == 0 then core = { Plain(effect) } end
            if tier then e.tier = tier end
            local key = concat(core, " ")
            e.keys[key] = true
            if i == 1 then e.key, e.effect = key, effect end
            e.last = e.last or core[#core]
            for _, w in ipairs(core) do for x in w:gmatch("[^ ]+") do idx.words[x] = true end idx.words[w] = true end
            Insert(idx.core, core, key)
            AddTo(idx.byKey, key, e)
        else
            -- vara, oleo, varinha: nome inteiro, sem "of/the", e "Y X" de "X of Y"
            local words, flat, swap = Tidy(SplitWords(name)), {}, nil
            for _, t in ipairs(Canon(words)) do
                if t.c ~= "filler" and t.c ~= "sep" then
                    flat[#flat + 1] = t.w
                    idx.words[t.w] = true
                end
            end
            for w in Plain(name):gmatch("[a-z]+") do if #w >= 4 then idx.words[w] = true end end
            local x, y = Plain(name):match("^(.-) of (.+)$")
            if x then
                swap = {}
                for _, t in ipairs(Canon(Tidy(SplitWords(y .. " " .. x)))) do
                    if t.c ~= "filler" and t.c ~= "sep" then swap[#swap + 1] = t.w end
                end
            end
            e.words = e.words or flat
            AddTo(Insert(idx.other, flat, {}), 1, e)
            if swap then AddTo(Insert(idx.other, swap, {}), 1, e) end
        end
    end
    -- valores: { atributo canonico, numero }
    for _, s in ipairs(type(r.stats) == "table" and r.stats or {}) do
        local word = type(s) == "table" and Text(s.word)
        if word then
            local tk = V.STATWORD[word] and { { w = word } } or Canon(Tidy(SplitWords(word)))
            local w = tk[1] and tk[1].w
            if w and #tk == 1 then
                -- "fire damage" na descricao e "fire power" no nome sao a mesma coisa
                w = V.Pair(w) or w
                e.stats[#e.stats + 1] = { w = w, v = Num(s.value) }
                AddTo(idx.byStat, w, e)
            end
        end
    end
    if #e.stats > 0 and not e.stats[1].v then e.stats[1].v = e.value end
    idx.list[#idx.list + 1] = e
    idx.byID[id] = e
end

local function Finish(idx)
    local seen = {}
    local function Fixable(w)
        if #w >= 6 and not seen[w] and w:find("^[a-z]+$") then
            seen[w] = true
            local first = w:sub(1, 1)
            idx.fixable[first] = idx.fixable[first] or {}
            table.insert(idx.fixable[first], w)
        end
    end
    for w in pairs(NS.Vocab.KnownWords()) do Fixable(w) end
    for w in pairs(idx.words) do Fixable(w) end
    for _, list in pairs(idx.fixable) do sort(list) end
    for _, e in ipairs(idx.list) do
        if e.key then AddTo(idx.families, e.slot .. "|" .. e.key, e) end
    end
    index, phraseCache, generatedCache = idx, nil, nil
end

-- ocultas tambem: o cliente nao sabe que a receita foi escondida
local function Recipes()
    local list = Ask(NS.Prof and NS.Prof.All, { hidden = "todas" })
    return type(list) == "table" and list or {}
end

function Match.Rebuild()
    building = building + 1
    local idx = NewIndex()
    for _, r in ipairs(Recipes()) do NS.Safe(AddRecipe, idx, r) end
    Finish(idx)
end

local function RebuildSliced()
    building = building + 1
    local mine, idx, list, at = building, NewIndex(), Recipes(), 1
    local function Slice()
        if mine ~= building then return end
        for i = at, min(at + 39, #list) do NS.Safe(AddRecipe, idx, list[i]) end
        at = at + 40
        if at > #list then Finish(idx) else NS.After(0, Slice) end
    end
    Slice()
end

NS.Listen("RECEITAS", function() NS.Debounce("match.indice", 0.5, RebuildSliced) end)

local function Index()
    if not index or index.rev ~= NS.Vocab.rev then Match.Rebuild() end
    return index
end

local function Learned(e)
    local f = NS.Prof and NS.Prof.Learned
    if type(f) == "function" then return Ask(f, e.id) == true end
    return e.learned
end

local function OneHandOnly(e)
    return Ask(NS.Prof and NS.Prof.OneHandOnly, e.id) == true
end

-- Vale sozinha, sem slot? ("crusader" sim; "speed" e "stamina" nao)
local function Distinctive(key)
    if NS.Vocab.STATWORD[key] then return false end
    local last = key:match("([^ ]+)$") or key
    return not NS.Vocab.EVERYDAY[last]
end

-- melhor primeiro: valor, degrau, forca, id
local function Best(list)
    sort(list, function(a, b)
        if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
        if a.tier ~= b.tier then return a.tier > b.tier end
        if a.strength ~= b.strength then return a.strength > b.strength end
        return a.id < b.id
    end)
    return list
end

-------------------------------------------------------------------------------
-- 4. Fichas -> pecas
-- { type = "s", slot } | { type = "e", keys, stats, tier, value } | { type = "o", list }
-- gap = palavras soltas entre esta peca e a anterior; part = parte da frase
-------------------------------------------------------------------------------
local function Effect(t, key)
    local u = { type = "e", key = key or t.w }
    if t.c == "school" and u.key == t.w then
        u.school, u.plain = t.w, true
    elseif t.c == "def" then
        u.def, u.plain = true, true
    else
        u.plain = not Distinctive(u.key)
    end
    return u
end

local function EffectAhead(tk, i)
    for j = i + 1, #tk do
        local c = tk[j].c
        if c == "sep" or c == "other" then return false end
        if EFFECT_CLASS[c] then return true end
    end
    return false
end

local function Units(tk, idx)
    local units, part, gap, loose = {}, 1, 0, 0         -- loose: palavras soltas desde a ultima peca, atravessa partes
    local tier, value, soft, others = nil, nil, nil, 0
    local function Amount(t) return { n = t.n, count = t.count } end
    local list = false                                  -- o ultimo separador foi virgula/barra?
    local function Push(u)
        u.part, u.gap, u.loose, u.comma = part, gap, loose, list
        units[#units + 1] = u
        gap, loose = 0, 0
    end
    local function Last(kind)
        local u = units[#units]
        if u and u.part == part and gap == 0 and u.type == kind then return u end
    end
    local i = 1
    while i <= #tk do
        local t, last = tk[i], nil
        local items
        if t.c ~= "sep" and not SKIP[t.c] and t.c ~= "num" then items, last = Longest(idx.other, tk, i) end
        if items then
            Push({ type = "o", list = items[1] })
            tier, value = nil, nil
            i = last
        elseif t.c == "sep" then
            part, gap, tier, value, list = part + 1, 0, nil, nil, t.hard
        elseif EFFECT_CLASS[t.c] then
            local key
            key, last = Longest(idx.core, tk, i)
            if key or t.c ~= "word" then
                local u = Effect(t, key)
                u.tier, u.value, u.soft = tier, value, soft
                u.of = tk[i - 1] ~= nil and tk[i - 1].w == "of" and Last("s") ~= nil
                Push(u)
                i = last or i
            else
                gap, loose, others = gap + 1, loose + 1, others + 1
            end
            tier, value, soft = nil, nil, nil
        elseif t.c == "slot" then
            local s = Last("s")
            if s and s.slot == t.s then
                s = nil
            elseif s and ((s.slot == "2h" and t.s == "weapon") or (s.slot == "weapon" and t.s == "2h")) then
                s.slot = "2h"                           -- "2h sword", "weapon 2h"
            elseif s and ((s.slot == "offhand" and t.s == "weapon") or (s.slot == "weapon" and t.s == "offhand")) then
                s.slot = "weapon"                       -- "off hand dagger"
            else
                Push({ type = "s", slot = t.s })
            end
        elseif t.c == "tier" then
            if EffectAhead(tk, i) then
                tier = t.n
            else
                local e = Last("e")
                if e and not e.tier then e.tier = t.n end
            end
        elseif t.c == "num" and not t.unit then
            local after, at = Next(tk, i, true)
            local e, s = Last("e"), Last("s")
            if after and EFFECT_CLASS[after.c] then
                -- "agi 15 str 15": o segundo atributo tem o proprio numero depois
                local n2 = Next(tk, at)
                if e and not e.value and n2 and n2.c == "num" and not n2.unit then e.value = Amount(t) else value, soft = Amount(t), nil end
            elseif after and after.c == "slot" then
                if e and not e.value then e.value, e.soft = Amount(t), true else value, soft = Amount(t), true end
            elseif e and not e.value then
                e.value = Amount(t)
            elseif s and units[#units - 1] then
                local before = units[#units - 1]        -- "stam chest +7"
                if before.type == "e" and before.part == part and not before.value then before.value, before.soft = Amount(t), true end
            end
        elseif t.c == "other" or t.c == "link" then
            gap, loose, others = gap + 1, loose + 1, others + 1
            tier, value, soft = nil, nil, nil
        end
        i = i + 1
    end
    return units, others
end

-------------------------------------------------------------------------------
-- 5. Efeito + slot -> receitas
-------------------------------------------------------------------------------
-- nomes de efeito e atributos que esta peca pode querer dizer naquele slot
local function Meanings(u, slot)
    local keys, stats = {}, {}
    if u.school then
        if slot then
            keys = { u.school .. " power", u.school .. " resistance" }
            stats = { u.school .. " power", u.school .. " resistance" }
            if u.school == "fire" and (slot == "weapon" or slot == "2h") then keys[3] = "fiery" end
        end
    elseif u.def then
        local def = NS.Vocab.DEF
        if slot then keys = { def[slot] or def.other } else keys = { "deflection", "defense" } end
        stats = { "defense" }
    else
        keys, stats = { u.key }, { u.key }
    end
    return keys, stats
end

-- "proprio" | "aceita" (serve) | "frouxo" (talvez) | nil
local function SlotFit(e, slot)
    if not slot or e.slot == slot then return "proprio" end
    if slot == "2h" and e.slot == "weapon" then return not OneHandOnly(e) and "aceita" or nil end
    if slot == "weapon" and e.slot == "2h" then return "frouxo" end
    if slot == "offhand" and e.slot == "weapon" then return "frouxo" end     -- arma na mao secundaria
    return nil
end

-- { { e, named, fit } } de todas as receitas com esse efeito nesse slot
local function Gather(u, slot, idx)
    local keys, stats = Meanings(u, slot)
    local out, seen = {}, {}
    local function Take(list, named)
        for _, e in ipairs(list or {}) do
            local fit = not seen[e.id] and SlotFit(e, slot)
            if fit then
                seen[e.id] = true
                out[#out + 1] = { e = e, named = named, fit = fit }
            end
        end
    end
    for _, k in ipairs(keys) do Take(idx.byKey[k], true) end
    for _, w in ipairs(stats) do Take(idx.byStat[w], false) end
    return out, stats
end

local function Keep(list, test)
    local out = {}
    for _, c in ipairs(list) do if test(c) then out[#out + 1] = c end end
    return out
end

-- o numero bate? true / false / nil (valor da receita ainda nao carregou)
local function ValueFits(c, value, stats)
    local any
    for _, s in ipairs(c.e.stats) do
        local mine = c.named
        for _, w in ipairs(stats) do mine = mine or s.w == w end
        if mine and s.v then
            if s.v == value then return true end
            any = true
        end
    end
    if any then return false end
    return nil
end

-- 0 nada; 1 existe; 2 com esse degrau; 3 com esse numero
local function Score(u, slot, idx)
    local list, stats = Gather(u, slot, idx)
    if #list == 0 then return 0 end
    local score = 1
    for _, c in ipairs(list) do
        if u.value and not u.value.count and ValueFits(c, u.value.n, stats) then return 3 end
        if u.tier and c.e.tier == u.tier then score = 2 end
    end
    return score
end

-- -> { ids, maybe, unlearned, how, sure, loose } ou nil
-- loose: so vale se a frase falar em encantar.
local function Judge(u, slot, idx)
    local list, stats = Gather(u, slot, idx)
    if #list == 0 then return nil end
    if u.tier then
        list = Keep(list, function(c) return c.e.tier == u.tier end)
        if #list == 0 then return nil end
    end
    local out = { ids = {}, maybe = {}, unlearned = {}, how = "nome" }
    local verified = false
    local value = u.value and u.value.n
    -- "2 stam bracers": 1 e 2 sem "+" so valem quando nao ha outra opcao
    if value and u.value.count and (#list > 1 or not ValueFits(list[1], value, stats)) then value = nil end
    if value then
        local yes = Keep(list, function(c) return ValueFits(c, value, stats) == true end)
        if #yes > 0 then
            list, verified, out.how = yes, true, "valor"
        elseif not u.soft and u.plain then
            -- nenhuma receita conhecida da esse numero: sobram as sem valor lido
            local best = 0
            for _, c in ipairs(list) do
                if Learned(c.e) then
                    for _, s in ipairs(c.e.stats) do if s.v and s.v > best then best = s.v end end
                end
            end
            local open = Keep(list, function(c) return ValueFits(c, value, stats) == nil end)
            for _, c in ipairs(open) do
                if Learned(c.e) then
                    out.maybe[#out.maybe + 1] = c.e
                elseif value > best then
                    out.unlearned[#out.unlearned + 1] = c.e
                end
            end
            if #out.maybe > 0 then out.unlearned = {} end
            if #out.maybe + #out.unlearned == 0 then return nil end
            Best(out.maybe)
            out.loose = not slot
            return out
        end
    end
    local function Prefer(test)
        local some = Keep(list, test)
        if #some > 0 then list = some end
    end
    if not verified then Prefer(function(c) return c.named end) end
    Prefer(function(c) return c.fit == "proprio" end)
    Prefer(function(c) return c.fit == "aceita" end)

    local first = list[1]
    local exact = first.named and first.e.tier == NO_TIER
    local strong = verified or (u.tier ~= nil and first.named) or (#list == 1 and exact)
    if first.fit == "frouxo" then strong = false end
    if not slot and u.plain and not verified then strong = false end          -- atributo solto nao diz a peca
    if not slot and #list > 1 and not (u.tier and not u.plain) then strong = false end

    local learned, unlearned = {}, {}
    for _, c in ipairs(list) do
        local to = Learned(c.e) and learned or unlearned
        to[#to + 1] = c.e
    end
    if #learned == 0 then
        out.unlearned = Best(unlearned)
    elseif strong or #list == 1 then
        out.ids = Best(learned)
        out.sure = strong and #list == 1
    else
        out.maybe = Best(learned)
    end
    if not strong then
        if not first.named then out.how = "atributo" end
        if #list == 1 or #learned == 0 then out.how = "solto" end
        -- "stam bracer" com varios degraus continua valendo se um deles for so "Stamina"
        local kept = not u.plain and first.fit ~= "frouxo"
        if slot and first.fit ~= "frouxo" then
            for _, c in ipairs(list) do kept = kept or (c.named and c.e.tier == NO_TIER) end
        end
        out.loose = not kept
    end
    return out
end

-------------------------------------------------------------------------------
-- 6. Quem fica com quem: slot vizinho, depois emprestado
-------------------------------------------------------------------------------
local function Pairing(units, idx, enchant)
    local maxGap = enchant and 3 or 0
    local i = 1
    while i < #units do
        local a, b = units[i], units[i + 1]
        local step = 1
        if a.part == b.part and b.gap <= maxGap and a.type ~= b.type and a.type ~= "o" and b.type ~= "o" then
            local e, s = a, b
            if a.type == "s" then e, s = b, a end
            if b.of and not enchant then
                e.skip, step = true, 2                  -- "sword of agility": nome de item
            else
                local score = Score(e, s.slot, idx)
                local c = units[i + 2]
                -- "chest 9 stam bracer": o numero diz de quem e o atributo
                if a.type == "s" and c and c.type == "s" and c.part == b.part and c.gap <= maxGap
                    and Score(e, c.slot, idx) > score then
                    a.alone = true
                elseif score > 0 then
                    e.slot, s.used, step = s.slot, e, 2
                elseif not e.plain and b.gap == 0 then
                    e.clash = true                      -- "crusader boots"
                end
            end
        end
        i = i + step
    end

    -- metade que faltou: do vizinho de antes; se nao houver, do de depois
    local function Seek(from, step, want)
        local j = from + step
        while units[j] do
            local gate = units[step > 0 and j or j + 1]
            if gate.loose > maxGap then return nil end
            if units[j].type == want and not units[j].skip then return units[j] end
            if units[j].type == "o" then return nil end
            j = j + step
        end
    end
    local extra = {}
    for n, u in ipairs(units) do
        if u.type == "e" and not u.slot and not u.skip and u.plain then
            local before, after = Seek(n, -1, "s"), Seek(n, 1, "s")
            -- "stam weapon chest": se o primeiro slot nao aceita, vale o colado nele
            for j = n + 1, #units - 1 do
                local s, nxt = units[j], units[j + 1]
                if s == after and nxt.type == "s" and nxt.loose <= maxGap and Score(u, s.slot, idx) == 0 then after = nxt end
            end
            if before and Score(u, before.slot, idx) > 0 then
                u.slot, before.used = before.slot, before.used or u
            elseif after and Score(u, after.slot, idx) > 0 then
                u.slot, after.used = after.slot, after.used or u
            elseif before or after then
                -- a peca foi dita e nao aceita isso ("agi bracer"): so um numero em
                -- outra parte da frase ainda decide ("4 stats chest, 25 agi")
                local near = before or after
                u.skip = near.part == u.part or not u.value
            end
        end
    end
    local named = {}
    for _, u in ipairs(units) do if u.type == "s" and u.used then named[u.slot] = true end end
    for n, u in ipairs(units) do
        if u.type == "s" and not u.used and not u.alone and not named[u.slot] then
            local before = Seek(n, -1, "e")
            local from = before or Seek(n, 1, "e")
            if from and Score(from, u.slot, idx) > 0 then
                local copy = { type = "e", key = from.key, school = from.school, def = from.def, plain = from.plain, tier = from.tier,
                    value = from.value, soft = before and true or from.soft, slot = u.slot, at = n }
                extra[#extra + 1] = copy
            end
        end
    end
    return extra
end

-------------------------------------------------------------------------------
-- 7. Leitura
-------------------------------------------------------------------------------
local function Blank()
    return { ids = {}, sure = {}, how = {}, maybe = {}, unlearned = {}, slots = {}, openSlots = {}, numbers = {},
        hasEnchant = false, hasRequest = false, isOffer = false, question = false, towns = {}, unknownLink = false }
end

-- O que um link quer dizer: "receita" (entra como id), "texto" (fica o nome) ou
-- "fora" (item qualquer, missao, jogador...).
local function LinkMeaning(l, idx)
    local named = idx.names[ExactKey((l.label:gsub("^[^:]+:[ \t\r\n]*", "")))] or idx.names[ExactKey(l.label)]
    if l.kind == "enchant" or l.kind == "spell" then
        local e = l.id and idx.byID[l.id] or (named and named[1])
        if e then return "receita", e end
        if l.kind == "enchant" or NS.Vocab.SlotOfName(l.label) ~= "other" then return "receita", nil end
        return "fora"
    elseif l.kind == "item" then
        if named and named[1].slot ~= "other" then return "receita", named[1] end
        if named then return "texto" end                -- vara, oleo: o item tem o nome da receita
        if l.label:find(":", 1, true) and NS.Vocab.SlotOfName(l.label) ~= "other" then return "receita", nil end
        return "fora"
    elseif l.kind == "trade" then
        return "texto"
    end
    return "fora"
end

local function Prepare(text, idx)
    local cut, links = CutLinks(text)
    local recipes, isRecipe = {}, false
    cut = cut:gsub("\1([0-9]+)\1", function(n)
        local l = links[tonumber(n)]
        if not l then return " " end
        local what, e = LinkMeaning(l, idx)
        if what == "receita" then
            isRecipe = true
            recipes[#recipes + 1] = e or false
            return " " .. l.label:gsub("[\1|]", " ") .. " "
        elseif what == "texto" then
            return " " .. l.label:gsub("[\1|]", " ") .. " "
        end
        return nil
    end)
    if #cut > MAX_TEXT then cut = cut:sub(1, MAX_TEXT) end
    local words = Tidy(ApplyAliases(SplitWords(cut)), idx)
    return words, links, isRecipe and recipes or nil, cut:find("?", 1, true) ~= nil, cut
end

-- slot do item linkado: "enchant for [Item]"
local function LinkSlot(l)
    if l.kind ~= "item" then return nil end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l.id and type(get) == "function" then
        local ok, _, _, _, loc = pcall(get, l.id)
        local set = ok and Text(loc) and NS.Vocab.SlotOfEquip(loc)
        if set then return set["2h"] and "2h" or next(set) end
    end
    local slot
    for _, t in ipairs(Canon(Tidy(SplitWords(l.label)))) do if t.c == "slot" then slot = t.s end end
    return slot
end

local function Has(s, phrase) return s:find(" " .. phrase .. " ", 1, true) end

-- pedido, oferta, encantador: sobre as palavras simples
local function Intent(read, words, question)
    local V = NS.Vocab
    local s = " " .. concat(words, " ") .. " "
    read.question = question
    for _, w in ipairs(words) do
        if V.ENCHANT_WORDS[w] then read.hasEnchant = true end
        if V.REQUEST_WORDS[w] then read.hasRequest = true end
    end
    for _, p in ipairs(V.REQUEST_PHRASES) do if Has(s, p) then read.hasRequest = true end end
    if question then read.hasRequest = true end
    for _, p in ipairs(V.OFFER_PHRASES) do
        local at = 1
        while true do
            local from, to = s:find(" " .. p .. " ", at, true)
            if not from then break end
            local before = s:sub(1, from):match("([^ ]+) $")
            if not (before and V.ASKERS[before]) then read.isOffer = true end
            at = to
        end
    end
    if not question then
        for _, p in ipairs(V.OFFER_START) do if s:sub(1, #p + 2) == " " .. p .. " " then read.isOffer = true end end
    end
    return s
end

-- Gatilhos do jogador contam como palavra de encantar e de pedido. Os que so
-- repetem o que o leitor ja conhece ("ench", "chanter") ficam com a regra daqui:
-- senao "enchanted leather" viraria pedido.
local function Triggers(read, text)
    local db = NS.DB().words
    local list = type(db) == "table" and db.trigger
    if type(list) ~= "table" then return end
    for _, word in ipairs(list) do
        if type(word) == "string" and not NS.Vocab.ENCHANT_WORDS[Plain(Trim(word))] then
            local c = Match.Compile(word, "gatilho")
            if c then
                local from, _, inside = Match.Find(text, c)
                if from and not inside then read.hasEnchant, read.hasRequest = true, true end
            end
        end
    end
end

local function AddUnique(list, seen, id)
    if not seen[id] then
        seen[id] = true
        list[#list + 1] = id
    end
end

local COVERS = { weapon = { "weapon", "2h" }, ["2h"] = { "2h", "weapon" }, offhand = { "offhand", "weapon" } }

local function CloseSlots(read, idx, named)
    local covered = {}
    for _, list in ipairs({ read.ids, read.maybe }) do
        for _, id in ipairs(list) do
            local slot = idx.byID[id] and idx.byID[id].slot
            if slot and slot ~= "other" then
                covered[slot] = true
                if list == read.ids then read.slots[slot] = true end
            end
        end
    end
    for slot in pairs(named) do
        read.slots[slot] = true
        local ok = false
        for _, other in ipairs(COVERS[slot] or { slot }) do ok = ok or covered[other] == true end
        if not ok then read.openSlots[slot] = true end
    end
end

-------------------------------------------------------------------------------
-- Anuncio de outro encantador: link do livro, "Peito: ... | Arma: ...", "whisper me"
-------------------------------------------------------------------------------
local function WordSet(s)
    local out = {}
    for w in s:gmatch("[^ ]+") do out[w] = true end
    return out
end
local CALLS = { "whisper me", "whisp me", "pst me", "msg me", "message me", "dm me", "pm me", "w me", "me sussurra", "me chama" }
local CROWD = WordSet("anyone anybody any1")
local NEEDS = WordSet("need needs want wants wanted looking interested")
local OTHERS = WordSet("you u ya youre if who anyone anybody any1 someone somebody some1")
local POLITE = WordSet("pls plz please")

-- Quem escreve pede pra si? ("lf", "wtb", "i need"). "if you need", "need enchants?"
-- e "anyone need" sao de quem oferece. -> pede, oferece
local function Asking(words, s, low, called)
    local V = NS.Vocab
    local asks, pitch = false, false
    for i, w in ipairs(words) do
        if V.REQUEST_WORDS[w] and w ~= "after" then
            if NEEDS[w] then
                if OTHERS[words[i - 1] or ""] or OTHERS[words[i - 2] or ""] or low:find(w .. " [%a ]-enchan%a*%s*%?") then
                    pitch = true
                else
                    asks = true
                end
            elseif CROWD[w] then
                if not NEEDS[words[i + 1] or ""] then asks = true end
            elseif not (POLITE[w] and called) then
                asks = true
            end
        end
    end
    for _, p in ipairs(V.REQUEST_PHRASES) do
        if p ~= "looking for" and Has(s, p) then asks = true end
    end
    return asks, pitch
end

-- quantas pecas diferentes aparecem como "Peca: encantamento"
local function SlotGroups(low)
    local seen, n = {}, 0
    for part, to in low:gmatch("([^:=|,;/&%.!%?\1]+)[:=]()") do
        local words = SplitWords(part)
        local from = math.max(1, #words - 1)
        local tk = Canon(Tidy({ words[from], words[from + 1] }))
        local last = tk[#tk]
        if last and last.c == "slot" and last.s and not seen[last.s] and low:find("^ *[%w+\128-\255]", to) then
            seen[last.s], n = true, n + 1
        end
    end
    return n
end

local function Advert(read, cut, links, words, count)
    for _, l in ipairs(links) do
        if l.kind == "trade" and (l.data:find(":333%f[%D]") or NS.Vocab.ENCHANT_WORDS[NS.Vocab.Lower(l.label)]) then
            read.isOffer, read.offerBy = true, read.isOffer and "frase" or "link"
            return
        end
    end
    if read.isOffer then
        read.offerBy = "frase"
        return
    end
    local s, low = " " .. concat(words, " ") .. " ", NS.Vocab.Lower(cut)
    local called = false
    for _, p in ipairs(CALLS) do called = called or Has(s, p) ~= nil end
    local asks, pitch = Asking(words, s, low, called)
    if asks then return end
    local groups = SlotGroups(low)
    if groups >= 2 and (called or pitch or not read.question) or called and (groups >= 1 or count >= 2 or read.hasEnchant) then
        read.isOffer, read.offerBy = true, "lista"
    end
end

local function DoRead(text, opts)
    local read = Blank()
    text = Text(text)
    if not text then return read end
    local idx = Index()
    local words, links, recipes, question, cut = Prepare(text, idx)
    local flat = Intent(read, words, question)
    Triggers(read, text)
    local towns = NS.City and Ask(NS.City.InText, flat)
    if type(towns) == "table" then read.towns = towns end

    -- link de encantamento: exatamente aquilo, nada mais
    if recipes then
        read.hasEnchant = true
        local seen, named = {}, {}
        for _, e in ipairs(recipes) do
            if not e then
                read.unknownLink = true
            elseif Learned(e) then
                AddUnique(read.ids, seen, e.id)
                read.sure[e.id], read.how[e.id] = true, "link"
            else
                AddUnique(read.unlearned, seen, e.id)
                read.how[e.id] = "link"
                if e.slot ~= "other" then named[e.slot] = true end
            end
        end
        CloseSlots(read, idx, named)
        Advert(read, cut, links, words, #recipes)
        return read
    end

    local assume = opts and opts.assumeEnchant == true
    local enchant = read.hasEnchant or assume
    local tk = Canon(DropAbilities(words), idx)
    for i, t in ipairs(tk) do
        if t.c == "link" then
            local slot = enchant and LinkSlot(links[tonumber(t.w:match("[0-9]+"))] or {})
            if slot then tk[i] = { w = slot, c = "slot", s = slot } end
        end
    end
    MarkUnits(tk)
    WeakSlots(tk)
    for _, t in ipairs(tk) do
        if t.c == "num" and not t.unit then read.numbers[#read.numbers + 1] = t.n end
    end

    local units, others = Units(tk, idx)
    local extra = Pairing(units, idx, enchant)
    local named, seenID, seenMaybe, seenNot, asked = {}, {}, {}, {}, 0
    local function Take(j)
        if not j or (j.loose and not enchant) then return end
        asked = asked + 1
        for _, e in ipairs(j.ids) do
            AddUnique(read.ids, seenID, e.id)
            read.how[e.id] = j.how
            if j.sure then read.sure[e.id] = true end
        end
        for _, e in ipairs(j.maybe) do
            AddUnique(read.maybe, seenMaybe, e.id)
            read.how[e.id] = read.how[e.id] or j.how
        end
        for _, e in ipairs(j.unlearned) do
            AddUnique(read.unlearned, seenNot, e.id)
            read.how[e.id] = read.how[e.id] or j.how
        end
    end
    local function TakeAt(n)
        for _, u in ipairs(extra) do if u.at == n then Take(Judge(u, u.slot, idx)) end end
    end
    for n, u in ipairs(units) do
        if u.type == "s" then
            named[u.slot] = true
            TakeAt(n)
        elseif u.type == "e" and not u.skip then
            if u.slot or not u.clash then
                Take(Judge(u, u.slot, idx))
            elseif enchant then
                local j = Judge(u, nil, idx)            -- "ench crusader chest": sem certeza
                if j then j.sure = false end
                Take(j)
            end
        elseif u.type == "o" then
            local j = { ids = {}, maybe = {}, unlearned = {}, how = "nome" }
            for _, e in ipairs(u.list) do table.insert(Learned(e) and j.ids or j.unlearned, e) end
            if #j.ids > 0 then j.unlearned = {} end
            j.sure = #u.list == 1
            Take(j)
        end
    end
    for i = #read.maybe, 1, -1 do
        if seenID[read.maybe[i]] then table.remove(read.maybe, i) end
    end

    -- "where does crusader drop?", "wtb crusader formula": nao e servico
    if not enchant then
        for _, w in ipairs(words) do
            if NS.Vocab.NOT_SERVICE[w] then read.hasRequest, read.sure = false, {} end
        end
    end
    -- Conversa que so cita um encantamento ("my crusader procs a lot today"): sem
    -- palavra de encantar nem de pedido e com frase em volta, nada e certo.
    if not enchant and not read.hasRequest and others >= 2 then read.sure = {} end
    -- Lista grande sem pedir nada e anuncio de outro encantador.
    if asked >= 5 and not read.hasRequest and not assume then read.isOffer = true end
    Advert(read, cut, links, words, asked)

    CloseSlots(read, idx, named)
    return read
end

-- opts.assumeEnchant: ja se sabe que o assunto e encantar (cliente, comando).
function Match.Read(text, opts)
    if type(opts) ~= "table" then opts = nil end
    local ok, read = NS.Safe(DoRead, text, opts)
    return ok and read or Blank()
end

-- Texto padronizado: " 7 stamina chest ". Serve pra comparar mensagens.
function Match.Normalize(text)
    text = Text(text)
    if not text then return " " end
    local idx = Index()
    local out = {}
    for _, t in ipairs(Canon(DropAbilities((Prepare(text, idx))), idx)) do
        if t.c ~= "link" then out[#out + 1] = t.w end
    end
    return " " .. concat(out, " ") .. (#out > 0 and " " or "")
end

-------------------------------------------------------------------------------
-- 8. Nome digitado -> receitas
-------------------------------------------------------------------------------
local function IDs(list)
    local out = {}
    for i, e in ipairs(list) do out[i] = e.id end
    return out
end

-- Nome completo primeiro (com ou sem "Enchant"); senao le como pedido. Aprendidas
-- antes; so sem nenhuma delas volta o que nao foi aprendido.
function Match.Resolve(query)
    query = Text(query)
    if not query then return {} end
    local exact = Index().names[ExactKey(query)]
    if exact then return IDs(exact), "nome" end
    local read = Match.Read(query, { assumeEnchant = true })
    for _, list in ipairs({ read.ids, read.maybe, read.unlearned }) do
        if #list > 0 then return list, read.how[list[1]] end
    end
    return {}
end

-- Sugestoes pra caixa de busca: pedaco do nome, depois todas as palavras em
-- qualquer ordem, depois apelidos ("stam bracer").
function Match.Search(text, limit, learnedOnly)
    text = Text(text)
    text = text and Trim(Plain(text)):gsub("[ \t\r\n]+", " ")
    if not text or text == "" then return {} end
    limit = Num(limit) or math.huge
    local idx, words = Index(), {}
    for w in text:gmatch("[^ ]+") do words[#words + 1] = w end
    local rows, seen, out = {}, {}, {}
    for _, e in ipairs(idx.list) do
        local learned = Learned(e)
        if learned or not learnedOnly then
            if not e.hay then
                e.hay = Plain(concat({ e.name, e.en, Text(Ask(NS.Prof and NS.Prof.Label, e.id)) or "",
                    Text(Ask(NS.Prof and NS.Prof.Short, e.id)) or e.short }, " ")):gsub("[ \t\r\n]+", " ")
            end
            local rank = e.hay:find(text, 1, true) and 1 or 2
            for _, w in ipairs(words) do if not e.hay:find(w, 1, true) then rank = 3 end end
            if rank < 3 then rows[#rows + 1] = { e = e, rank = rank, learned = learned and 0 or 1 } end
        end
    end
    sort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.learned ~= b.learned then return a.learned < b.learned end
        if a.e.strength ~= b.e.strength then return a.e.strength > b.e.strength end
        return a.e.id < b.e.id
    end)
    for _, row in ipairs(rows) do AddUnique(out, seen, row.e.id) end
    local read = Match.Read(text, { assumeEnchant = true })
    for _, list in ipairs({ read.ids, read.maybe, learnedOnly and {} or read.unlearned }) do
        for _, id in ipairs(list) do AddUnique(out, seen, id) end
    end
    for i = #out, 1, -1 do if i > limit then out[i] = nil end end
    return out
end

-------------------------------------------------------------------------------
-- 9. Frases de cada receita (pagina de palavras)
-------------------------------------------------------------------------------
-- frase -> { ids... } de todas as receitas, e as frases de cada uma
local function AllPhrases()
    local idx = Index()
    if phraseCache then return phraseCache end
    local V, cache = NS.Vocab, { byID = {}, owners = {} }
    local amounts = {}                                  -- "9 stamina" -> quantas receitas dao isso
    for _, e in ipairs(idx.list) do
        for _, s in ipairs(e.stats) do
            if s.v then
                local k = s.v .. " " .. s.w
                amounts[k] = (amounts[k] or 0) + 1
            end
        end
    end
    for _, e in ipairs(idx.list) do
        local mine = { sure = {}, alone = {} }
        local seen = {}
        local function Put(list, phrase)
            if seen[phrase] then return end
            seen[phrase] = true
            list[#list + 1] = phrase
            AddTo(cache.owners, phrase, e)
        end
        if e.words then
            Put(mine.sure, concat(e.words, " "))
        elseif e.key then
            local slot, effect = V.SLOT_EN[e.slot], concat(SplitWords(e.effect), " ")
            Put(mine.sure, slot .. " " .. effect)
            Put(mine.sure, effect .. " " .. slot)
            if Distinctive(e.key) and #idx.byKey[e.key] == 1 then Put(mine.alone, effect) end
            for _, s in ipairs(e.stats) do
                if s.v and s.v > 0 and s.v == math.floor(s.v) then
                    local v = (s.v <= 2 and "+" or "") .. string.format("%d", s.v)
                    Put(mine.sure, slot .. " " .. v .. " " .. s.w)
                    Put(mine.sure, v .. " " .. s.w .. " " .. slot)
                    Put(mine.sure, slot .. " " .. s.w .. " " .. v)
                    Put(mine.sure, s.w .. " " .. v .. " " .. slot)
                    if amounts[s.v .. " " .. s.w] == 1 then Put(mine.alone, v .. " " .. s.w) end
                end
            end
        end
        cache.byID[e.id] = mine
    end
    phraseCache = cache
    return cache
end

function Match.Phrases(id)
    id = Num(id)
    local mine = id and AllPhrases().byID[id]
    return mine and NS.Copy(mine) or { sure = {}, alone = {} }
end

-- Frases que decidem sozinhas:
--   unlearned: so receitas que o jogador nao tem (recusa); learned: so as que tem
--   (aceita); fav: frases que pertencem a uma favorita e a nenhuma outra.
function Match.Generated()
    local idx, all = Index(), AllPhrases()
    local learned, favs, stamp = {}, {}, {}
    for _, e in ipairs(idx.list) do
        learned[e.id] = Learned(e)
        stamp[#stamp + 1] = learned[e.id] and "1" or "0"
    end
    for _, id in ipairs(Ask(NS.Prof and NS.Prof.Favs) or {}) do
        if learned[id] then
            favs[#favs + 1] = id
            stamp[#stamp + 1] = "," .. id
        end
    end
    local key = concat(stamp)
    if generatedCache and generatedCache.key == key then return generatedCache.out end

    -- "stamina bracer" serve pra qualquer degrau: so decide se a familia toda concorda
    local function Agrees(e, want)
        if e.tier ~= NO_TIER or not e.key then return true end
        for _, other in ipairs(idx.families[e.slot .. "|" .. e.key] or {}) do
            if learned[other.id] ~= want then return false end
        end
        return true
    end
    local out = { unlearned = { phrases = {}, enchants = 0, crafts = 0 }, learned = { phrases = {}, covered = 0 }, fav = {} }
    local covered = {}
    for phrase, owners in pairs(all.owners) do
        local want, same = learned[owners[1].id], true
        for _, e in ipairs(owners) do
            if learned[e.id] ~= want or not Agrees(e, want) then same = false end
        end
        if same then
            local list = want and out.learned.phrases or out.unlearned.phrases
            list[#list + 1] = phrase
            for _, e in ipairs(owners) do covered[e.id] = true end
        end
    end
    sort(out.learned.phrases)
    sort(out.unlearned.phrases)
    for _, e in ipairs(idx.list) do
        if covered[e.id] and learned[e.id] then
            out.learned.covered = out.learned.covered + 1
        elseif covered[e.id] and e.slot == "other" then
            out.unlearned.crafts = out.unlearned.crafts + 1
        elseif covered[e.id] then
            out.unlearned.enchants = out.unlearned.enchants + 1
        end
    end
    for _, id in ipairs(favs) do
        local e, list = idx.byID[id], {}
        local mine = all.byID[id]
        -- sem degrau e com irmas, "stamina bracer" nao aponta pra favorita: so com numero
        local vague = e and e.key and e.tier == NO_TIER and #(idx.families[e.slot .. "|" .. e.key] or {}) > 1
        for _, group in ipairs(mine and { mine.sure, mine.alone } or {}) do
            for _, phrase in ipairs(group) do
                if #all.owners[phrase] == 1 and (not vague or phrase:find("[0-9]")) then list[#list + 1] = phrase end
            end
        end
        out.fav[id] = list
    end
    generatedCache = { key = key, out = out }
    return out
end

-------------------------------------------------------------------------------
-- 10. Palavras do jogador (filtros, gatilhos, convite)
-- texto = pedaco; [x] palavra inteira; * qualquer coisa; # numero; ^ comeco;
-- $ fim; % faz o simbolo seguinte valer como letra; um espaco casa varios.
-------------------------------------------------------------------------------
local KINDS = { filtro = true, gatilho = true, convite = true }
local SYMBOL = { ["["] = true, ["]"] = true, ["*"] = true, ["#"] = true, ["^"] = true, ["$"] = true, ["%"] = true }
local EDGE_IN, EDGE_OUT = "%f[%w\128-\255]", "%f[^%w\128-\255]"
local compiled, compiledCount = {}, 0

local function CompileNow(word, kind)
    word = Trim(NS.Vocab.Lower(word))
    if word == "" then return nil, "palavra vazia" end
    if #word > 200 then return nil, "palavra comprida demais" end
    local out = { word = word, kind = kind }
    local parts, stars, solid = {}, 0, false
    local group                                         -- posicao em parts do "[" aberto
    local groupText = ""
    local i = 1
    if word:sub(1, 1) == "^" then out.start, i = true, 2 end
    while i <= #word do
        local ch = word:sub(i, i)
        local nextCh = word:sub(i + 1, i + 1)
        local literal
        if ch == "%" and SYMBOL[nextCh] then
            literal, i = nextCh, i + 1
        elseif ch == "[" then
            if group then return nil, "colchete dentro de colchete" end
            group, groupText = #parts + 1, ""
            parts[group] = ""
        elseif ch == "]" then
            if not group then return nil, "falta abrir o colchete" end
            if Trim(groupText) == "" then return nil, "colchete vazio" end
            -- a borda so existe do lado que termina em letra: "[$5]", "[{rt1}]"
            parts[group] = groupText:find("^" .. LETTER) and EDGE_IN or ""
            parts[#parts + 1] = groupText:find(LETTER .. "$") and EDGE_OUT or ""
            group = nil
        elseif ch == "*" then
            if parts[#parts] ~= ".-" then
                stars = stars + 1
                parts[#parts + 1] = ".-"
            end
            groupText = groupText .. "\1"
        elseif ch == "#" then
            parts[#parts + 1] = "[0-9]+"
            solid = true
            groupText = groupText .. "0"
        elseif ch == "$" and i == #word then
            out.finish = true
        elseif (ch == " " or ch == "\t") then
            if parts[#parts] ~= "[ \t\r\n]+" then parts[#parts + 1] = "[ \t\r\n]+" end
            groupText = groupText .. " "
        else
            literal = ch
        end
        if literal then
            solid = true
            groupText = groupText .. literal
            parts[#parts + 1] = literal:find("%p") and ("%" .. literal) or literal
        end
        i = i + 1
    end
    if group then return nil, "falta fechar o colchete" end
    if not solid then return nil, "só símbolos: pegaria tudo" end
    if stars > 4 then return nil, "asteriscos demais" end
    out.pattern = (out.start and "^[ \t\r\n]*" or "") .. concat(parts) .. (out.finish and "[ \t\r\n]*$" or "")
    if not pcall(string.find, "teste", out.pattern) then return nil, "não consegui entender esta palavra" end
    return out
end

function Match.Compile(word, kind)
    if NS.IsSecret(word) or type(word) ~= "string" then return nil, NS.T("palavra vazia") end
    kind = KINDS[kind] and kind or "filtro"
    local key = kind .. "\n" .. word
    local hit = compiled[key]
    if not hit then
        if compiledCount >= 1000 then compiled, compiledCount = {}, 0 end
        local out, problem = CompileNow(word, kind)
        hit = { out = out, problem = problem }
        compiled[key] = hit
        compiledCount = compiledCount + 1
    end
    if hit.out then return hit.out end
    return nil, NS.T(hit.problem)
end

-- -> de, ate, dentroDePalavra (posicoes no texto dado). Gatilho achado so dentro
-- de uma palavra volta com true: quem chama nao conta como acerto.
function Match.Find(text, c)
    text = Text(text)
    if not text or type(c) ~= "table" or type(c.pattern) ~= "string" then return nil end
    text = NS.Vocab.Lower(text)
    local function Word(pos) return pos >= 1 and pos <= #text and text:sub(pos, pos):find(LETTER) ~= nil end
    local at, insideFrom, insideTo = 1, nil, nil
    while at <= #text do
        local ok, from, to = pcall(string.find, text, c.pattern, at)
        if not ok or not from then break end
        if c.start then from = text:find("[^ \t\r\n]") or from end
        if c.finish then to = #(text:gsub("[ \t\r\n]+$", "")) end
        if c.kind == "filtro" then return from, to, false end
        local open = not (Word(from) and Word(from - 1))
        if c.kind == "gatilho" then
            if open then return from, to, false end
        elseif open and not (Word(to) and Word(to + 1)) and text:sub(from - 1, from - 1) ~= "!" then
            return from, to, false
        end
        if not insideFrom then insideFrom, insideTo = from, to end
        if c.start then break end
        at = from + 1
    end
    if insideFrom and c.kind == "gatilho" then return insideFrom, insideTo, true end
    return nil
end

NS.Locale.Add({
    ["palavra vazia"] = "empty word",
    ["palavra comprida demais"] = "the word is too long",
    ["colchete dentro de colchete"] = "bracket inside a bracket",
    ["falta abrir o colchete"] = "missing opening bracket",
    ["colchete vazio"] = "empty brackets",
    ["falta fechar o colchete"] = "missing closing bracket",
    ["só símbolos: pegaria tudo"] = "only symbols: it would match everything",
    ["asteriscos demais"] = "too many asterisks",
    ["não consegui entender esta palavra"] = "I could not understand this word",
})
