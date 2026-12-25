-- Encantador - vocabulario do chat: slots, atributos, degraus, girias, erros de
-- digitacao, palavras de pedido e de oferta, cidades e pacotes de idioma.
-- So dados e consultas simples; quem interpreta frases e o Svc/Match.
-- Contrato: docs/arq/10-base.md, secao 4.
--
-- Como as tabelas conversam (na ordem em que o Match usa):
--   TYPO    palavra errada -> palavra certa
--   ALIAS   palavra -> forma canonica. Alvo sem espaco vale antes de juntar pares;
--           alvo com espaco ("spell power") so entra se nenhum par usou a palavra
--   PAIRS   { "duas ou tres palavras", "forma canonica" }, da mais longa pra menor
--   SLOT_WORDS  palavra -> slot            STATWORD  atributo canonico -> curto
-- Forma canonica de atributo = o campo "word" de STAT (o mesmo que o Prof grava).
-- As chaves sao minusculas e sem acento (Vocab.Fold), menos STAT, que e lida
-- direto pelo Prof sobre a descricao do feitico.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Vocab = {}
NS.Vocab = Vocab

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring

-- Muda a cada pacote registrado: quem guarda indice pronto compara este numero.
Vocab.rev = 1

-- "a b c" -> { a = true, b = true, c = true }
local function Set(...)
    local out = {}
    for i = 1, select("#", ...) do
        for w in (select(i, ...)):gmatch("[^ ]+") do out[w] = true end
    end
    return out
end

-------------------------------------------------------------------------------
-- Letras: minusculas e sem acento em UTF-8 (o cliente so conhece ASCII).
-- lower(), %s e %a obedecem ao idioma do sistema e podem estragar os bytes de uma
-- letra acentuada: nos textos de jogador usamos so faixas escritas ([A-Z], [ \t]).
-------------------------------------------------------------------------------
local function Trim(s) return (s:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")) end
Vocab.Trim = Trim

-- Mesmo numero de bytes na entrada e na saida: posicoes continuam valendo.
function Vocab.Lower(text)
    if NS.IsSecret(text) or type(text) ~= "string" then return "" end
    text = text:gsub("[A-Z]+", string.lower)
    if not text:find("[\195\208]") then return text end
    text = text:gsub("\195([\128-\158])", function(c)
        if c == "\151" then return nil end                      -- sinal de vezes
        return "\195" .. string.char(c:byte() + 32)
    end)
    return (text:gsub("\208([\128-\175])", function(c)
        local b = c:byte()
        if b >= 160 then return "\209" .. string.char(b - 32) end   -- R..YA
        if b >= 144 then return "\208" .. string.char(b + 32) end   -- A..P
        return "\209" .. string.char(b + 16)                        -- YO e vizinhas
    end))
end

-- Primeira letra maiuscula, resto minusculo.
function Vocab.Capital(word)
    word = Vocab.Lower(word)
    local a, b = word:byte(1, 2)
    if not a then return "" end
    if a < 128 then return word:sub(1, 1):upper() .. word:sub(2) end
    if a == 195 and b and b >= 160 and b <= 190 and b ~= 183 then
        return "\195" .. string.char(b - 32) .. word:sub(3)
    elseif a == 208 and b and b >= 176 then
        return "\208" .. string.char(b - 32) .. word:sub(3)
    elseif a == 209 and b and b < 144 then
        return "\208" .. string.char(b + 32) .. word:sub(3)
    elseif a == 209 and b and b < 160 then
        return "\208" .. string.char(b - 16) .. word:sub(3)
    end
    return word
end

local FOLD = {}
do
    local groups = { a = "àáâãäå", c = "ç", e = "èéêë", i = "ìíîï", n = "ñ", o = "òóôõöø", u = "ùúûü", y = "ýÿ",
        ss = "ß", ae = "æ" }
    for plain, letters in pairs(groups) do
        for letter in letters:gmatch("[\195][\128-\191]") do FOLD[letter] = plain end
    end
end

-- Tira o acento de texto ja minusculo ("forca", "bracadeira"). Muda o tamanho.
function Vocab.Fold(text)
    if type(text) ~= "string" then return "" end
    if text:find("\195", 1, true) then text = text:gsub("\195[\128-\191]", FOLD) end
    if text:find("\209\145", 1, true) then text = text:gsub("\209\145", "\208\181") end      -- yo -> ye
    return text
end

local function Key(text) return Vocab.Fold(Vocab.Lower(text)) end

-------------------------------------------------------------------------------
-- Slots
-------------------------------------------------------------------------------
Vocab.SLOTS = { "chest", "cloak", "bracer", "gloves", "boots", "shield", "weapon", "2h", "neck", "offhand", "ring",
    "shoulder", "legs", "head", "other" }

local SLOT_PT = {
    chest = "Peitoral", cloak = "Capa", bracer = "Braçadeira", gloves = "Luvas", boots = "Botas", shield = "Escudo",
    weapon = "Arma", ["2h"] = "Arma de duas mãos", neck = "Colar", offhand = "Mão secundária", ring = "Anel",
    shoulder = "Ombros", legs = "Pernas", head = "Cabeça", other = "Outros",
}
-- em ingles, pra mensagem que vai a outro jogador
Vocab.SLOT_EN = {
    chest = "chest", cloak = "cloak", bracer = "bracer", gloves = "gloves", boots = "boots", shield = "shield",
    weapon = "weapon", ["2h"] = "2h weapon", neck = "neck", offhand = "off-hand", ring = "ring", shoulder = "shoulder",
    legs = "legs", head = "head", other = "other",
}

NS.Locale.Add({
    ["Peitoral"] = "Chest", ["Capa"] = "Cloak", ["Braçadeira"] = "Bracer", ["Luvas"] = "Gloves", ["Botas"] = "Boots",
    ["Escudo"] = "Shield", ["Arma"] = "Weapon", ["Arma de duas mãos"] = "2H weapon", ["Colar"] = "Neck",
    ["Mão secundária"] = "Off-hand", ["Anel"] = "Ring", ["Ombros"] = "Shoulder", ["Pernas"] = "Legs",
    ["Cabeça"] = "Head", ["Outros"] = "Other",
})

function Vocab.SlotLabel(slot)
    if NS.IsSecret(slot) or type(slot) ~= "string" then return NS.T(SLOT_PT.other) end
    return SLOT_PT[slot] and NS.T(SLOT_PT[slot]) or slot
end

local SLOT_WORDS = {}
Vocab.SLOT_WORDS = SLOT_WORDS
for slot, words in pairs({
    offhand = "offhand offhands orb",
    neck = "neck necklace amulet pendant",
    ring = "ring rings finger",
    shoulder = "shoulder shoulders",
    legs = "leg legs pants leggings",
    head = "head helm helmet",
    bracer = "bracer bracers wrist wrists",
    chest = "chest robe robes breastplate",
    cloak = "cloak cape",
    boots = "boot boots feet",
    gloves = "glove gloves gauntlets",
    shield = "shield",
    weapon = "weapon weap wep wpn 1h 1hand 1hander onehand mainhand mh sword mace axe dagger fist",
    ["2h"] = "2h 2hand 2hander twohand twohander staff staves polearm",
}) do
    for w in words:gmatch("[^ ]+") do SLOT_WORDS[w] = slot end
end

-- So contam com vizinho que confirme ("ench back", "agi on my back"): regra no Match.
Vocab.WEAK_SLOT = { oh = "offhand", back = "cloak", hands = "gloves" }
-- "oh" e exigente: so junto destes ("sup int oh")
Vocab.WEAK_ONLY_NEAR = { oh = Set("intellect spirit wisdom") }

-- slot de cada palavra em outra lingua, pra ler nome de receita: ver SlotOfName
local EQUIP = {
    INVTYPE_CHEST = { "chest" }, INVTYPE_ROBE = { "chest" }, INVTYPE_CLOAK = { "cloak" }, INVTYPE_WRIST = { "bracer" },
    INVTYPE_FEET = { "boots" }, INVTYPE_HAND = { "gloves" }, INVTYPE_SHIELD = { "shield" },
    INVTYPE_2HWEAPON = { "2h", "weapon" }, INVTYPE_WEAPON = { "weapon" }, INVTYPE_WEAPONMAINHAND = { "weapon" },
    INVTYPE_WEAPONOFFHAND = { "weapon" }, INVTYPE_HOLDABLE = { "offhand" }, INVTYPE_NECK = { "neck" },
    INVTYPE_FINGER = { "ring" }, INVTYPE_SHOULDER = { "shoulder" }, INVTYPE_LEGS = { "legs" }, INVTYPE_HEAD = { "head" },
}

function Vocab.SlotOfEquip(equipLoc)
    if NS.IsSecret(equipLoc) or type(equipLoc) ~= "string" then return nil end
    local list = EQUIP[equipLoc]
    if not list then return nil end
    local out = {}
    for _, slot in ipairs(list) do out[slot] = true end
    return out
end

-------------------------------------------------------------------------------
-- Degraus. nil = palavra sem degrau; receita sem degrau vale 4.
-------------------------------------------------------------------------------
local TIER = { inferior = 1, minor = 2, lesser = 3, greater = 5, superior = 6, major = 7 }

function Vocab.Tier(word)
    if NS.IsSecret(word) or type(word) ~= "string" then return nil end
    word = Key(word)
    return TIER[word] or TIER[Vocab.ALIAS[word] or ""]
end

-------------------------------------------------------------------------------
-- Atributos. STAT: frase da DESCRICAO do feitico -> { curto, canonico }. O Prof
-- casa o texto do feitico com isto; curto e canonico iguais aos dele.
-------------------------------------------------------------------------------
local STAT, STATWORD = {}, {}
Vocab.STAT, Vocab.STATWORD = STAT, STATWORD

local function S(short, word, ...)
    STATWORD[word] = short
    for i = 1, select("#", ...) do STAT[(select(i, ...))] = { short = short, word = word } end
end

S("Str", "strength", "strength")
S("Agi", "agility", "agility")
S("Stam", "stamina", "stamina")
S("Int", "intellect", "intellect")
S("Spi", "spirit", "spirit")
S("All Stats", "all stats", "all stats")
S("HP", "health", "health")
S("Mana", "mana", "mana")
S("Armor", "armor", "armor")
S("Def", "defense", "defense")
S("SP", "spell power", "spell power", "spell damage", "damage and healing")
S("Heal", "healing", "healing", "healing power")
S("AP", "attack power", "attack power")
S("RAP", "ranged attack power", "ranged attack power")
S("Dam", "damage", "damage", "points of damage", "additional damage", "additional points of damage")
S("All Res", "all resistance", "all resistance", "all resistances", "resistance to all schools",
    "resistance to all schools of magic")
S("Crit", "crit", "crit", "critical strike")
S("Hit", "hit", "hit")
S("Dodge", "dodge", "dodge")
S("Parry", "parry", "parry")
S("Block", "block", "block")
S("Haste", "haste", "haste", "attack speed")
S("Move", "movement speed", "movement speed", "run speed")
S("Mount Speed", "mount speed", "mount speed", "mounted speed", "mounted movement speed")
S("Threat", "threat", "threat")
S("Stealth", "stealth", "stealth")
S("Mine", "mining", "mining")
S("Herb", "herbalism", "herbalism")
S("Skin", "skinning", "skinning")
S("Fish", "fishing", "fishing")
S("MP5", "mp5")
S("HP5", "hp5")
for _, per in ipairs({ "per", "every", "each" }) do
    for _, unit in ipairs({ "sec", "seconds" }) do
        STAT["mana " .. per .. " 5 " .. unit] = { short = "MP5", word = "mp5" }
        STAT["health " .. per .. " 5 " .. unit] = { short = "HP5", word = "hp5" }
    end
end

-- Escolas: "fire gloves" e poder de fogo, "fire cloak" e resistencia. O Match
-- decide pelo slot.
Vocab.SCHOOLS = Set("fire frost nature shadow arcane holy")
for _, school in ipairs({ "Fire", "Frost", "Nature", "Shadow", "Arcane", "Holy" }) do
    local low = school:lower()
    S(school .. " Res", low .. " resistance", low .. " resistance")
    S(school .. " Dam", low .. " damage", low .. " damage")
    STATWORD[low .. " power"] = school .. " Power"
end

-- "def" muda de sentido com o slot
Vocab.DEF = { bracer = "deflection", neck = "deflection", other = "defense" }

-- Palavras de efeito que nao sao atributo
Vocab.EFFECT = Set("crusader fiery icy chill unholy lifestealing demonslaying beastslayer elemental slayer",
    "protection deflection absorption advanced mighty")

-- Efeito terminado nisto nunca vale sozinho: e palavra do dia a dia (atributos
-- de STATWORD tambem nao valem).
Vocab.EVERYDAY = Set("speed haste dodge mining fishing herbalism skinning riding skill mana armor strength power",
    "impact striking threat stealth subtlety block resistance protection deflection absorption defense",
    "wisdom insight recovery revelation fortitude vitality versatility agility stamina intellect spirit health")

-------------------------------------------------------------------------------
-- Formas canonicas
-------------------------------------------------------------------------------
Vocab.ALIAS = {
    str = "strength", agi = "agility", agil = "agility", agilty = "agility",
    int = "intellect", inte = "intellect", intel = "intellect", intelligence = "intellect",
    spi = "spirit", stam = "stamina", sta = "stamina", stat = "all stats", stats = "all stats",
    resist = "resistance", res = "resistance", resistance = "all resistance",
    dmg = "damage", dam = "damage", hp = "health", armour = "armor", defence = "defense",
    sp = "spell power", spellpower = "spell power", spelldamage = "spell power", spelldmg = "spell power",
    ap = "attack power", regen = "regeneration", heal = "healing", heals = "healing",
    fr = "fire resistance", nr = "nature resistance", sr = "shadow resistance", ar = "arcane resistance",
    critical = "crit", ms = "movement speed", speed = "movement speed", riding = "mount speed", prot = "protection",
    -- degraus
    gr = "greater", grt = "greater", great = "greater", sup = "superior", super = "superior",
    mjr = "major", maj = "major", inf = "inferior", min = "minor", less = "lesser", lsr = "lesser",
    -- apelidos
    crusade = "crusader", cru = "crusader", lifesteal = "lifestealing", lifestealer = "lifestealing",
    icy = "icy chill", demonslayer = "demonslaying", demonslay = "demonslaying",
    beastslaying = "beastslayer", beastslay = "beastslayer", ele = "elemental", adv = "advanced",
}

local pairList = {
    { "held in off hand", "offhand" }, { "off hand", "offhand" }, { "off hands", "offhand" }, { "2h weapon", "2h" },
    { "2 h", "2h" }, { "1 h", "weapon" }, { "main hand", "weapon" }, { "melee weapon", "weapon" },
    { "spell damage", "spell power" }, { "spell power", "spell power" }, { "sp damage", "spell power" },
    { "sp power", "spell power" },
    { "healing power", "healing" }, { "attack power", "attack power" }, { "ranged attack power", "ranged attack power" },
    { "all stats", "all stats" }, { "all stat", "all stats" }, { "all resistance", "all resistance" },
    { "mana regeneration", "mp5" }, { "mana per 5", "mp5" }, { "mana every 5", "mp5" }, { "health regeneration", "hp5" },
    { "movement speed", "movement speed" }, { "move speed", "movement speed" }, { "run speed", "movement speed" },
    { "mount speed", "mount speed" }, { "mounted speed", "mount speed" }, { "riding skill", "mount speed" },
    { "riding speed", "mount speed" }, { "attack speed", "haste" }, { "critical strike", "crit" },
    { "fire weapon", "fiery weapon" }, { "life steal", "lifestealing" }, { "life stealing", "lifestealing" },
    { "icy chill", "icy chill" },
}
for _, n in ipairs({ "1", "2", "one", "two" }) do
    local slot = (n == "1" or n == "one") and "weapon" or "2h"
    for _, form in ipairs({ "hand", "hander", "handed" }) do pairList[#pairList + 1] = { n .. " " .. form, slot } end
end
for _, slay in ipairs({ "slay", "slayer", "slaying" }) do
    pairList[#pairList + 1] = { "demon " .. slay, "demonslaying" }
    pairList[#pairList + 1] = { "beast " .. slay, "beastslayer" }
    pairList[#pairList + 1] = { "elemental " .. slay, "elemental slayer" }
end
for school in pairs(Vocab.SCHOOLS) do
    pairList[#pairList + 1] = { school .. " resistance", school .. " resistance" }
    pairList[#pairList + 1] = { school .. " power", school .. " power" }
    pairList[#pairList + 1] = { school .. " damage", school .. " power" }
    pairList[#pairList + 1] = { school .. " spell damage", school .. " power" }
end

Vocab.PAIRS = pairList
local pairMap = {}

local function SortPairs()
    table.sort(pairList, function(a, b)
        if #a[1] ~= #b[1] then return #a[1] > #b[1] end
        return a[1] < b[1]
    end)
    for k in pairs(pairMap) do pairMap[k] = nil end
    for _, p in ipairs(pairList) do pairMap[p[1]] = p[2] end
end

-- frase exata -> forma canonica, ou nil
function Vocab.Pair(phrase) return pairMap[phrase] end

-------------------------------------------------------------------------------
-- Erros de digitacao
-------------------------------------------------------------------------------
Vocab.TYPO = {}
for right, wrong in pairs({
    weapon = "weapons wapon wepon weapn wepaon waepon weaopn weopon weapin weapom weapo weaon waepons wapons wepons",
    bracer = "bracr bracor bracors baracer brasers braser",
    chest = "cheast chset", cloak = "cloack cloke", gloves = "glvoes golves glvs", shield = "sheild shiled shild",
    necklace = "neclace neckalce necklece neckless", boots = "bots",
    enchant = "enchnat enchat encahnt enhcant enchent encant enchanment",
    stamina = "stamia", crusader = "crusder cruasder",
}) do
    for w in wrong:gmatch("[^ ]+") do Vocab.TYPO[w] = right end
end

-- Palavras comuns a uma letra de uma palavra nossa: a ajuda de ortografia nao mexe.
Vocab.NO_FIX = Set("ability charter charters enchanted disenchant disenchants disenchanter armory heating hearing",
    "heading heaving impart strange stronger glover chained chanted chanced minors finder lesson weaponry")

-------------------------------------------------------------------------------
-- Intencao: pedido, oferta, encantador
-------------------------------------------------------------------------------
Vocab.ENCHANT_WORDS = Set("enchant enchants enchanting enchanter enchanters ench chanter chanters chant lfe",
    "enchantment enchantments")
Vocab.REQUEST_WORDS = Set("lf lfe need needs wtb want wanted wants looking anyone any1 anybody any pls plz please after")
Vocab.REQUEST_PHRASES = { "looking for", "who can", "can someone", "can anyone", "can you", "could you", "could use", "how much" }

-- Quem escreve isto e outro encantador ou vendedor. "service", "free" e "tips"
-- sozinhas ficam de fora de proposito: "will tip" e cliente.
Vocab.OFFER_PHRASES = {
    "wts", "selling", "lfw", "lf work", "lf customer", "lf customers", "lf client", "lf clients",
    "looking for work", "looking for customers", "looking for clients", "will enchant", "ill enchant",
    "i can enchant", "i enchant", "i do enchants", "i do enchanting", "doing enchants",
    "your mats", "my mats or yours", "enchanting service", "enchanting services", "enchant service",
    "enchant services", "free enchant", "free enchants", "free enchanting", "tips appreciated", "tips welcome",
    "enchanter for hire", "open for business", "at your service",
}
-- So no comeco da linha e sem "?": "any enchanter here?" e cliente.
Vocab.OFFER_START = { "enchanter here", "enchanter available", "enchanter online", "enchanting here", "300 enchanter",
    "300 enchanting", "max enchanter", "enchanting for tips", "offering" }
-- "anyone selling...", "who will enchant...": antes da oferta, vira pedido
Vocab.ASKERS = Set("who anyone anybody someone somebody you u any1 some1")

-- Sem palavra de encantar, estas dizem que o assunto e a receita ou onde ela cai
Vocab.NOT_SERVICE = Set("drop drops dropped farm farming formula formulas recipe recipes pattern")

Vocab.FILLER = Set("on onto for to my the a an me mine please pls plz some of with and")
-- alem de , ; / & +
Vocab.SEPARATORS = Set("and or plus")

-- Numero antes destas palavras nao e valor de encantamento ("5 gold", "60 min")
Vocab.UNITS = Set("g gold golds silver silvers s copper c lvl level lv min mins minute minutes sec secs second seconds",
    "hour hours hr hrs h k x pm am people person guys man stack stacks pcs piece pieces times gs")
-- e nem depois destas ("lvl 60")
Vocab.BEFORE_NUMBER = Set("lvl level lv x group skill")

-- Habilidades e itens que usam nome de encantamento
Vocab.NOT_ENCHANT = {
    "crusader aura", "crusader strike", "scarlet crusade", "scarlet crusader", "scarlet crusaders", "argent crusade",
    "argent crusader", "fiery core", "fiery cores", "fiery war axe", "fiery plate gauntlets", "icy veins",
    "icy touch", "unholy aura", "unholy blight",
}

-------------------------------------------------------------------------------
-- Cidades. weak: so com a preposicao, porque "if" e "darn" sao palavras comuns.
-------------------------------------------------------------------------------
Vocab.TOWNS = {
    { key = "org", name = "Orgrimmar", faction = "Horde", areaID = 1637, mapID = 1454,
        strong = { "orgrimmar", "orgri", "in org", "org" }, weak = {} },
    { key = "uc", name = "Undercity", faction = "Horde", areaID = 1497, mapID = 1458,
        strong = { "undercity", "under city", "in uc", "uc" }, weak = {} },
    { key = "tb", name = "Thunder Bluff", faction = "Horde", areaID = 1638, mapID = 1456,
        strong = { "thunder bluff", "thunderbluff", "in tb", "tb" }, weak = {} },
    { key = "sw", name = "Stormwind City", faction = "Alliance", areaID = 1519, mapID = 1453,
        strong = { "stormwind", "storm wind", "in sw", "sw" }, weak = {} },
    { key = "if", name = "Ironforge", faction = "Alliance", areaID = 1537, mapID = 1455,
        strong = { "ironforge", "iron forge" }, weak = { "in if", "at if" } },
    { key = "darn", name = "Darnassus", faction = "Alliance", areaID = 1657, mapID = 1457,
        strong = { "darnassus", "darna" }, weak = { "in darn", "at darn" } },
}

-------------------------------------------------------------------------------
-- Mago
-------------------------------------------------------------------------------
Vocab.MAGE = {
    request = Set("mage mages"),
    portal = Set("portal portals port ports porting tp tps teleport teleports teleporter"),
    -- "if"/"darn" so ao lado destas
    near = Set("to port portal tp"),
    portals = { org = 11417, uc = 11418, tb = 11420, sw = 10059, ["if"] = 11416, darn = 11419 },
    order = { "org", "uc", "tb", "sw", "if", "darn" },
    water = { "water", "drink", "drinks", "mage water", "conjured water" },
    food = { "food", "bread", "biscuit", "biscuits", "muffin", "muffins", "conjured food", "mage food" },
    spells = {
        water = { 5504, 5505, 5506, 6127, 10138, 10139, 10140 },
        food = { 587, 597, 990, 6129, 10144, 10145, 28612 },
    },
    -- alem de OFFER_PHRASES
    offer = { "free portals", "portals available", "offering" },
}

-------------------------------------------------------------------------------
-- Palavras que o leitor conhece (pra ortografia e plural). Refeita a cada pacote.
-------------------------------------------------------------------------------
local known
local function BuildKnown()
    known = {}
    local function All(text) for w in text:gmatch("[^ ]+") do known[w] = true end end
    for _, map in ipairs({ SLOT_WORDS, STATWORD, TIER, Vocab.EFFECT, Vocab.ENCHANT_WORDS, Vocab.REQUEST_WORDS,
        Vocab.FILLER, Vocab.SEPARATORS, Vocab.SCHOOLS, Vocab.WEAK_SLOT }) do
        for w in pairs(map) do All(w) end
    end
    for w, to in pairs(Vocab.ALIAS) do All(w) All(to) end
    for _, p in ipairs(pairList) do All(p[1]) end
    for _, town in ipairs(Vocab.TOWNS) do for _, p in ipairs(town.strong) do All(p) end end
end

function Vocab.Known(word)
    if not known then BuildKnown() end
    return known[word] == true
end

function Vocab.KnownWords()
    if not known then BuildKnown() end
    return known
end

-------------------------------------------------------------------------------
-- Pacotes de idioma: somam, nunca trocam uma palavra que ja existe.
-------------------------------------------------------------------------------
local packs, packSeen = {}, {}

local function Add(map, word, value)
    if type(word) ~= "string" then return end
    word = Trim(Key(word))
    if word ~= "" and map[word] == nil then map[word] = value end
end

local function AddCanon(word, value)
    if type(word) ~= "string" or type(value) ~= "string" then return end
    word, value = Trim(Key(word)), Vocab.Lower(value)
    if word == "" or word == value then return end
    if word:find(" ", 1, true) then
        if not pairMap[word] then
            pairList[#pairList + 1] = { word, value }
            pairMap[word] = value
        end
    elseif not SLOT_WORDS[word] and not STATWORD[word] and not TIER[word] then
        Add(Vocab.ALIAS, word, value)
    end
end

local function AddIntent(words, phrases, word)
    if type(word) ~= "string" then return end
    word = Trim(Key(word))
    if word == "" then return end
    if words and not word:find(" ", 1, true) then
        words[word] = true
        return
    end
    for _, p in ipairs(phrases) do if p == word then return end end
    phrases[#phrases + 1] = word
end

local function Each(t, fn)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do fn(k, v) end
end

-- Alem dos campos da spec aceita filler = {...} e sep = {...} (artigos e "e/ou").
function Vocab.AddPack(locale, pack)
    if type(locale) ~= "string" or locale == "" or type(pack) ~= "table" then return false end
    Each(pack.slots, function(word, slot)
        if type(word) ~= "string" or not Vocab.SLOT_EN[slot] then return end
        if word:find(" ", 1, true) then AddCanon(word, slot) else Add(SLOT_WORDS, word, slot) end
    end)
    Each(pack.stats, AddCanon)
    Each(pack.tiers, function(word, tier) if TIER[tier] then AddCanon(word, tier) end end)
    -- uma palavra nao pode ser pedido e oferta ao mesmo tempo: vale a primeira
    Each(pack.request, function(_, w)
        for _, p in ipairs(Vocab.OFFER_PHRASES) do if p == w then return end end
        AddIntent(Vocab.REQUEST_WORDS, Vocab.REQUEST_PHRASES, w)
    end)
    Each(pack.offer, function(_, w)
        if type(w) == "string" and not Vocab.REQUEST_WORDS[Key(w)] then AddIntent(nil, Vocab.OFFER_PHRASES, w) end
    end)
    Each(pack.enchant, function(_, w) AddIntent(Vocab.ENCHANT_WORDS, {}, w) end)
    Each(pack.filler, function(_, w) Add(Vocab.FILLER, w, true) end)
    Each(pack.sep, function(_, w) Add(Vocab.SEPARATORS, w, true) end)
    if not packSeen[locale] then
        packSeen[locale] = true
        packs[#packs + 1] = locale
    end
    SortPairs()
    known = nil
    Vocab.rev = Vocab.rev + 1
    return true
end

function Vocab.Packs()
    local out = {}
    for i, locale in ipairs(packs) do out[i] = locale end
    return out
end

local function Words(value, text)
    local out = {}
    for w in text:gmatch("[^,]+") do out[Trim(w)] = value end
    return out
end
local function List(text)
    local out = {}
    for w in text:gmatch("[^,]+") do out[#out + 1] = Trim(w) end
    return out
end
-- { alvo = "palavra, palavra" } -> { palavra = alvo }
local function Flip(t)
    local out = {}
    for target, text in pairs(t) do for w in pairs(Words(target, text)) do out[w] = target end end
    return out
end

-- De fora de proposito (existem em ingles com outro sentido): status, force, main,
-- inferior, no, stab, cure. "biete" tambem: "suche ... biete 5g" e cliente.
local PT = {
    slots = Flip({ chest = "peito, peitoral, robe, túnica", cloak = "capa, manto", bracer = "braçadeira, braçadeiras, bracelete, braceletes, pulso, pulsos",
        gloves = "luva, luvas, manopla, manoplas", boots = "bota, botas", shield = "escudo",
        weapon = "arma, espada, machado, adaga, uma mão", ["2h"] = "duas mãos, arma de duas mãos, 2 mãos, cajado",
        neck = "colar, pescoço", offhand = "mão secundária", ring = "anel, anéis", shoulder = "ombro, ombros",
        legs = "calça, calças, perneiras", head = "elmo, capacete" }),
    stats = Flip({ strength = "força", agility = "agilidade", stamina = "vigor, constituição", intellect = "intelecto, inteligência",
        spirit = "espírito", ["all stats"] = "atributos, todos atributos, todos os atributos", health = "vida", armor = "armadura",
        ["spell power"] = "poder mágico, dano mágico", healing = "cura" }),
    tiers = { menor = "lesser", maior = "greater" },
    request = List("procuro, procurando, preciso, quero, compro, alguém, algum"),
    enchant = List("encantar, encantador, encantadora, encantamento, encantamentos, encanta, encante"),
    offer = List("vendo, vendendo, encanto por, faço encantamentos"),
    filler = List("de, do, da, na, em, para, pra, pro, minha, meu, com, um, uma"),
    sep = List("e, ou"),
}
local ES = {
    slots = Flip({ chest = "pecho, pechera, toga", cloak = "capa", bracer = "brazal, brazales, muñeca, muñecas",
        gloves = "guante, guantes", boots = "bota, botas", shield = "escudo", weapon = "arma, espada, maza, hacha, daga, una mano",
        ["2h"] = "dos manos, arma de dos manos, 2 manos, bastón", neck = "collar, cuello", ring = "anillo",
        shoulder = "hombreras, hombros", legs = "pantalones, piernas", head = "casco, yelmo" }),
    stats = Flip({ strength = "fuerza", agility = "agilidad", stamina = "aguante", intellect = "intelecto", spirit = "espíritu",
        ["all stats"] = "estadísticas, todas las estadísticas", health = "salud", armor = "armadura",
        ["spell power"] = "poder con hechizos, daño con hechizos", healing = "sanación" }),
    tiers = { menor = "lesser", mayor = "greater" },
    request = List("busco, buscando, necesito, quiero, compro, alguien, algún"),
    enchant = List("encantar, encantador, encantadora, encantamiento, encantamientos"),
    offer = List("vendo, vendiendo"),
    filler = List("de, del, el, la, las, los, en, para, mi, mis, con, un, una"),
    sep = List("y, o"),
}
local DE = {
    slots = Flip({ chest = "brust, robe", cloak = "umhang", bracer = "armschiene, armschienen", gloves = "handschuh, handschuhe",
        boots = "stiefel", shield = "schild", weapon = "waffe, schwert, dolch, einhand, einhandwaffe",
        ["2h"] = "zweihand, zweihandwaffe, zweihänder", neck = "halskette, hals", offhand = "schildhand, nebenhand",
        shoulder = "schultern", legs = "beine", head = "kopf" }),
    stats = Flip({ strength = "stärke, staerke", agility = "beweglichkeit, bewe", stamina = "ausdauer", intellect = "intelligenz",
        spirit = "willenskraft", ["all stats"] = "werte, alle werte", health = "gesundheit", armor = "rüstung",
        ["spell power"] = "zaubermacht, zauberschaden", healing = "heilung" }),
    tiers = Flip({ lesser = "geringe, geringer, geringes", greater = "große, großer, großes" }),
    request = List("suche, sucht, brauche, jemand, kaufe"),
    enchant = List("verzauberer, verzaubern, verzauberung, verzauberungen, verzauberin, vz"),
    offer = List("verkaufe, verzaubere"),
    filler = List("auf, für, meine, meinen, mein, der, das, einen, eine, mit"),
    sep = List("und, oder"),
}
local FR = {
    slots = Flip({ chest = "plastron, torse, robe", cloak = "cape", bracer = "brassard, brassards, poignets, bracelets",
        gloves = "gant, gants", boots = "botte, bottes", shield = "bouclier", weapon = "arme, épée, dague, hache, une main",
        ["2h"] = "deux mains, arme à deux mains, arme 2 mains, 2 mains, bâton", neck = "collier", ring = "anneau",
        shoulder = "épaules", legs = "jambes, pantalon", head = "casque" }),
    stats = Flip({ agility = "agilité", stamina = "endurance", spirit = "esprit", ["all stats"] = "caractéristiques, toutes caractéristiques",
        health = "santé, vie", armor = "armure", ["spell power"] = "puissance des sorts, dégâts des sorts", healing = "soins" }),
    tiers = Flip({ minor = "mineur, mineure", lesser = "inférieur, inférieure", major = "majeur, majeure" }),
    request = List("cherche, recherche, besoin, quelquun, achète"),
    enchant = List("enchanteur, enchanteresse, enchantement, enchantements"),
    offer = List("vends, je vends"),
    filler = List("sur, pour, mes, mon, ma, le, les, avec, un, une, du, des, de"),
    sep = List("et, ou"),
}
local IT = {
    slots = Flip({ chest = "petto, corazza", cloak = "mantello", bracer = "bracciale, bracciali", gloves = "guanto, guanti",
        boots = "stivale, stivali", shield = "scudo", weapon = "arma, spada, ascia, pugnale, una mano", ["2h"] = "due mani, 2 mani, bastone",
        neck = "collana", ring = "anello", shoulder = "spalle", legs = "gambe", head = "elmo" }),
    stats = Flip({ strength = "forza", agility = "agilità", stamina = "tempra", intellect = "intelletto", spirit = "spirito",
        ["all stats"] = "statistiche, tutte le statistiche", health = "salute", armor = "armatura",
        ["spell power"] = "potenza magica" }),
    tiers = Flip({ minor = "minore", lesser = "inferiore", greater = "superiore", major = "maggiore" }),
    request = List("cerco, qualcuno, bisogno, compro"),
    enchant = List("incantatore, incantatrice, incantare, incantamento, incantamenti, incantesimo"),
    offer = List("vendo"),
    filler = List("su, per, di, il, la, le, gli, mio, mia, miei, con, un, una"),
    sep = List("e, o"),
}
local RU = {
    slots = Flip({ chest = "грудь, нагрудник", cloak = "плащ, накидка", bracer = "наручи, запястья, браслеты, брасы",
        gloves = "перчатки, перчатка", boots = "сапоги, ботинки, боты", shield = "щит", weapon = "оружие, пушку, пушка, меч, кинжал, топор, одноручное",
        ["2h"] = "двуручное, двуручка, двуручку, двуруч, посох, двуручное оружие", neck = "ожерелье, шея",
        offhand = "левая рука", ring = "кольцо", shoulder = "плечи", legs = "штаны, поножи", head = "шлем" }),
    stats = Flip({ strength = "сила, силу, силы", agility = "ловкость, ловкости, ловка, ловку", stamina = "выносливость, выносливости, стамина, стамину, стама",
        intellect = "интеллект, интеллекта, инта, инту, инт", spirit = "дух, духа", ["all stats"] = "статы, статов, характеристики, характеристикам",
        health = "здоровье, здоровья, хп", armor = "броня, броню", ["spell power"] = "спд, сила заклинаний, силу заклинаний",
        healing = "исцеление, исцеления, хил", crusader = "крузак, крузейдер, крусадер" }),
    request = List("ищу, нужен, нужна, нужно, нужны, куплю, кто нибудь, кто может, кто"),
    enchant = List("зачарователь, зачарователя, зачаровать, зачарование, зачарования, зачар, чант, чанты, чантер, чантера, энчант, энчантер, энчантера, инчант, инчантер, инчантера"),
    offer = List("продам, продаю, зачарую"),
    filler = List("на, для, мне, мой, с, в"),
    sep = List("и, или"),
}
SortPairs()
Vocab.AddPack("ptBR", PT)
Vocab.AddPack("ptPT", PT)
Vocab.AddPack("esES", ES)
Vocab.AddPack("esMX", ES)
Vocab.AddPack("deDE", DE)
Vocab.AddPack("frFR", FR)
Vocab.AddPack("itIT", IT)
Vocab.AddPack("ruRU", RU)

-------------------------------------------------------------------------------
-- Nome de receita -> slot, efeito
-------------------------------------------------------------------------------
-- slot escrito num trecho ("Enchant 2H Weapon", "Armschienen"), ou nil. Frase
-- vence palavra e 2h vence weapon.
local function SlotIn(text)
    text = Key(text):gsub("[^%w\128-\255]+", " ")
    local words = {}
    for w in text:gmatch("[^ ]+") do words[#words + 1] = w end
    local found
    for i = 1, #words do
        for n = 4, 1, -1 do
            if words[i + n - 1] then
                local phrase = table.concat(words, " ", i, i + n - 1)
                local slot = (n == 1) and (SLOT_WORDS[phrase] or Vocab.WEAK_SLOT[phrase]) or pairMap[phrase]
                if slot and SLOT_WORDS[slot] then slot = SLOT_WORDS[slot] end
                if slot and Vocab.SLOT_EN[slot] and slot ~= "other" and (not found or slot == "2h") then found = slot end
            end
        end
    end
    return found
end

-- "Enchant Chest - Major Health" -> "chest", "Major Health"
-- "Runed Golden Rod" -> "other", "Runed Golden Rod"
-- O traco pode ser o comprido; ha clientes que usam ":" ou "(efeito)": so valem
-- quando o comeco nomeia um slot.
function Vocab.SlotOfName(name)
    if NS.IsSecret(name) or type(name) ~= "string" then return "other", "" end
    name = Trim(name:gsub("[ \t\r\n]+", " "))
    for _, dash in ipairs({ " %- ", " \226\128\147 ", " \226\128\148 " }) do
        local before, effect = name:match("^(.-)" .. dash .. "(.+)$")
        if before then
            local slot = SlotIn(before)
            if slot then return slot, Trim(effect) end
        end
    end
    for _, form in ipairs({ "^([^:]+): (.+)$", "^([^%(]+) %((.+)%)$" }) do
        local before, effect = name:match(form)
        local slot = before and SlotIn(before)
        if slot then return slot, Trim(effect) end
    end
    return "other", name
end
