-- Encantador - o que cada item da ao desencantar.
-- Fonte: tabelas de desencantar do WoW Classic, por nivel de ITEM (o Forever
-- usa o nivel do item, nunca o nivel exigido), qualidade e arma/armadura.
-- NAO esta confirmado que o Forever usa as mesmas chances: por isso o
-- DE/Learn.lua mistura estes numeros com o que o jogador realmente tirou.
--
-- DETable.Row(qualidade, classe, nivel) -> linha ou nil
--   { key, lo, hi, yields = { { id, chance (0..1), min, max }, ... },
--     uncertain, source = "Classic" }
--   key = "qualidade:grupo:lo" (grupo "w" arma e "a" armadura no verde, "x" no
--   azul e no epico) e e a chave que o Learn usa.
--   uncertain = nivel que a tabela nao cobre: 1 a 4 usa a primeira faixa,
--   acima de 65 usa a ultima, epico abaixo de 40 usa a do azul.
-- As linhas sao constantes compartilhadas: quem recebe NAO altera.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local DETable = {}
NS.DETable = DETable

local floor = math.floor
local WEAPON, ARMOR = 2, 4
local FIRST_LEVEL, MAX_LEVEL = 5, 65

local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local L_MAGIC, G_MAGIC, L_ASTRAL, G_ASTRAL = 10938, 10939, 10998, 11082
local L_MYSTIC, G_MYSTIC, L_NETHER, G_NETHER = 11134, 11135, 11174, 11175
local L_ETERNAL, G_ETERNAL = 16202, 16203
local S_GLIMMERING, L_GLIMMERING, S_GLOWING, L_GLOWING = 10978, 11084, 11138, 11139
local S_RADIANT, L_RADIANT, S_BRILLIANT, L_BRILLIANT = 11177, 11178, 14343, 14344
local NEXUS = 20725

-- Verde: { de, ate, po {id, min, max, % armadura, % arma}, essencia {idem}, fragmento {idem} }
local GREEN = {
    { 5, 15, { STRANGE, 1, 2, 80, 20 }, { L_MAGIC, 1, 2, 20, 80 } },
    { 16, 20, { STRANGE, 2, 3, 75, 20 }, { G_MAGIC, 1, 2, 20, 75 }, { S_GLIMMERING, 1, 1, 5, 5 } },
    { 21, 25, { STRANGE, 4, 6, 75, 15 }, { L_ASTRAL, 1, 2, 15, 75 }, { S_GLIMMERING, 1, 1, 10, 10 } },
    { 26, 30, { SOUL, 1, 2, 75, 20 }, { G_ASTRAL, 1, 2, 20, 75 }, { L_GLIMMERING, 1, 1, 5, 5 } },
    { 31, 35, { SOUL, 2, 5, 75, 20 }, { L_MYSTIC, 1, 2, 20, 75 }, { S_GLOWING, 1, 1, 5, 5 } },
    { 36, 40, { VISION, 1, 2, 75, 20 }, { G_MYSTIC, 1, 2, 20, 75 }, { L_GLOWING, 1, 1, 5, 5 } },
    { 41, 45, { VISION, 2, 5, 75, 20 }, { L_NETHER, 1, 2, 20, 75 }, { S_RADIANT, 1, 1, 5, 5 } },
    { 46, 50, { DREAM, 1, 2, 75, 20 }, { G_NETHER, 1, 2, 20, 75 }, { L_RADIANT, 1, 1, 5, 5 } },
    { 51, 55, { DREAM, 2, 5, 75, 22 }, { L_ETERNAL, 1, 2, 20, 75 }, { S_BRILLIANT, 1, 1, 5, 3 } },
    { 56, 60, { ILLUSION, 1, 2, 75, 22 }, { G_ETERNAL, 1, 2, 20, 75 }, { L_BRILLIANT, 1, 1, 5, 3 } },
    { 61, 65, { ILLUSION, 2, 5, 75, 22 }, { G_ETERNAL, 2, 3, 20, 75 }, { L_BRILLIANT, 1, 1, 5, 3 } },
}

-- Azul e epico: { de, ate, { id, min, max, % }, ... }; arma e armadura iguais
local BLUE = {
    { 1, 25, { S_GLIMMERING, 1, 1, 100 } },
    { 26, 30, { L_GLIMMERING, 1, 1, 100 } },
    { 31, 35, { S_GLOWING, 1, 1, 100 } },
    { 36, 40, { L_GLOWING, 1, 1, 100 } },
    { 41, 45, { S_RADIANT, 1, 1, 100 } },
    { 46, 50, { L_RADIANT, 1, 1, 100 } },
    { 51, 55, { S_BRILLIANT, 1, 1, 100 } },
    { 56, 65, { L_BRILLIANT, 1, 1, 99.5 }, { NEXUS, 1, 1, 0.5 } },
}
local EPIC = {
    { 40, 45, { S_RADIANT, 2, 4, 100 } },
    { 46, 50, { L_RADIANT, 2, 4, 100 } },
    { 51, 55, { S_BRILLIANT, 2, 4, 100 } },
    { 56, 60, { NEXUS, 1, 1, 100 } },
    { 61, 65, { NEXUS, 1, 2, 100 } },
}

-- Monta as linhas de um grupo. pct = posicao da porcentagem em cada material.
local function Build(quality, group, defs, pct)
    local set = { rows = {} }
    local function Make(def, lo, hi, uncertain)
        local yields = {}
        for i = 3, #def do
            local y = def[i]
            yields[#yields + 1] = { id = y[1], chance = y[pct] / 100, min = y[2], max = y[3] }
        end
        return { key = quality .. ":" .. group .. ":" .. lo, lo = lo, hi = hi, yields = yields,
            uncertain = uncertain, source = "Classic" }
    end
    if quality == 4 then
        -- epico abaixo do 40: numeros do azul, aprendizado separado
        for _, def in ipairs(BLUE) do
            if def[1] < 40 then
                set.rows[#set.rows + 1] = Make(def, def[1], math.min(def[2], 39), true)
            end
        end
    end
    for _, def in ipairs(defs) do set.rows[#set.rows + 1] = Make(def, def[1], def[2], false) end
    local first, last = quality == 4 and BLUE[1] or defs[1], defs[#defs]
    set.below = Make(first, first[1], first[2], true)
    set.above = Make(last, last[1], last[2], true)
    return set
end

local GREEN_ARMOR, GREEN_WEAPON = Build(2, "a", GREEN, 4), Build(2, "w", GREEN, 5)
local RARE, PURPLE = Build(3, "x", BLUE, 4), Build(4, "x", EPIC, 4)

local function Num(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v ~= v then return nil end
    return v
end

function DETable.Row(quality, classID, ilvl)
    quality, classID, ilvl = Num(quality), Num(classID), Num(ilvl)
    if not (quality and classID and ilvl) or ilvl < 1 then return nil end
    if classID ~= WEAPON and classID ~= ARMOR then return nil end
    local set
    if quality == 2 then
        set = classID == WEAPON and GREEN_WEAPON or GREEN_ARMOR
    elseif quality == 3 then
        set = RARE
    elseif quality == 4 then
        set = PURPLE
    else
        return nil
    end
    if ilvl < FIRST_LEVEL then return set.below end
    if ilvl >= MAX_LEVEL + 1 then return set.above end
    ilvl = floor(ilvl)
    for _, row in ipairs(set.rows) do
        if ilvl >= row.lo and ilvl <= row.hi then return row end
    end
    return nil
end

-- Pericia de Encantamento que o Classic/TBC pedia. So conselho: o Forever pode
-- nao exigir. Azul de nivel 10 a 25 pedia 25.
local SKILL = {
    { 20, 1 }, { 25, 25 }, { 30, 50 }, { 35, 75 }, { 40, 100 }, { 45, 125 },
    { 50, 150 }, { 55, 175 }, { 60, 200 },
}

function DETable.SkillFor(quality, ilvl)
    quality, ilvl = Num(quality), Num(ilvl)
    if not (quality and ilvl) or ilvl < 1 then return nil end
    if quality ~= 2 and quality ~= 3 and quality ~= 4 then return nil end
    if quality == 3 and ilvl >= 10 and ilvl < 21 then return 25 end
    for _, step in ipairs(SKILL) do
        if ilvl < step[1] + 1 then return step[2] end
    end
    return 225
end

-- Ultimo nivel com numero de tabela.
function DETable.MaxLevel()
    return MAX_LEVEL
end
