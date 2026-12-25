-- Encantador - o que cada item da ao desencantar.
-- Fonte: tabelas de desencantar do WoW Classic (era 1.12), por nivel de ITEM,
-- qualidade e arma/armadura. O Forever usa nivel de item (nao o nivel exigido).
-- NAO esta confirmado que o Forever usa as mesmas chances: por isso o
-- DE/Learn.lua mistura estes numeros com o que o jogador realmente tirou.
-- Acima do nivel 65 nao ha tabela: vale a ultima faixa, marcada "fora"
-- (palpite fraco ate o jogador ter desencantes proprios nessa faixa).
--
-- Linha: { de, ate, { chave, chance%, min, max }, ... }  (chave = Data/Mats.lua)

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local DETable = {}
NS.DETable = DETable

DETable.MAX_KNOWN = 65      -- ultima faixa com numero de tabela
DETable.SOURCE = "WoW Classic"

local GREEN_ARMOR = {
    { 5, 15, { "strange", 80, 1, 2 }, { "lMagic", 20, 1, 2 } },
    { 16, 20, { "strange", 75, 2, 3 }, { "gMagic", 20, 1, 2 }, { "sGlimmering", 5, 1, 1 } },
    { 21, 25, { "strange", 75, 4, 6 }, { "lAstral", 15, 1, 2 }, { "sGlimmering", 10, 1, 1 } },
    { 26, 30, { "soul", 75, 1, 2 }, { "gAstral", 20, 1, 2 }, { "lGlimmering", 5, 1, 1 } },
    { 31, 35, { "soul", 75, 2, 5 }, { "lMystic", 20, 1, 2 }, { "sGlowing", 5, 1, 1 } },
    { 36, 40, { "vision", 75, 1, 2 }, { "gMystic", 20, 1, 2 }, { "lGlowing", 5, 1, 1 } },
    { 41, 45, { "vision", 75, 2, 5 }, { "lNether", 20, 1, 2 }, { "sRadiant", 5, 1, 1 } },
    { 46, 50, { "dream", 75, 1, 2 }, { "gNether", 20, 1, 2 }, { "lRadiant", 5, 1, 1 } },
    { 51, 55, { "dream", 75, 2, 5 }, { "lEternal", 20, 1, 2 }, { "sBrilliant", 5, 1, 1 } },
    { 56, 60, { "illusion", 75, 1, 2 }, { "gEternal", 20, 1, 2 }, { "lBrilliant", 5, 1, 1 } },
    { 61, 65, { "illusion", 75, 2, 5 }, { "gEternal", 20, 2, 3 }, { "lBrilliant", 5, 1, 1 } },
}

local GREEN_WEAPON = {
    { 5, 15, { "strange", 20, 1, 2 }, { "lMagic", 80, 1, 2 } },
    { 16, 20, { "strange", 20, 2, 3 }, { "gMagic", 75, 1, 2 }, { "sGlimmering", 5, 1, 1 } },
    { 21, 25, { "strange", 15, 4, 6 }, { "lAstral", 75, 1, 2 }, { "sGlimmering", 10, 1, 1 } },
    { 26, 30, { "soul", 20, 1, 2 }, { "gAstral", 75, 1, 2 }, { "lGlimmering", 5, 1, 1 } },
    { 31, 35, { "soul", 20, 2, 5 }, { "lMystic", 75, 1, 2 }, { "sGlowing", 5, 1, 1 } },
    { 36, 40, { "vision", 20, 1, 2 }, { "gMystic", 75, 1, 2 }, { "lGlowing", 5, 1, 1 } },
    { 41, 45, { "vision", 20, 2, 5 }, { "lNether", 75, 1, 2 }, { "sRadiant", 5, 1, 1 } },
    { 46, 50, { "dream", 20, 1, 2 }, { "gNether", 75, 1, 2 }, { "lRadiant", 5, 1, 1 } },
    { 51, 55, { "dream", 22, 2, 5 }, { "lEternal", 75, 1, 2 }, { "sBrilliant", 3, 1, 1 } },
    { 56, 60, { "illusion", 22, 1, 2 }, { "gEternal", 75, 1, 2 }, { "lBrilliant", 3, 1, 1 } },
    { 61, 65, { "illusion", 22, 2, 5 }, { "gEternal", 75, 2, 3 }, { "lBrilliant", 3, 1, 1 } },
}

-- azul: arma e armadura dao o mesmo
local BLUE = {
    { 1, 25, { "sGlimmering", 100, 1, 1 } },
    { 26, 30, { "lGlimmering", 100, 1, 1 } },
    { 31, 35, { "sGlowing", 100, 1, 1 } },
    { 36, 40, { "lGlowing", 100, 1, 1 } },
    { 41, 45, { "sRadiant", 100, 1, 1 } },
    { 46, 50, { "lRadiant", 100, 1, 1 } },
    { 51, 55, { "sBrilliant", 100, 1, 1 } },
    { 56, 65, { "lBrilliant", 99.5, 1, 1 }, { "nexus", 0.5, 1, 1 } },
}

-- epico; abaixo do nivel 40 vale a tabela do azul
local PURPLE = {
    { 40, 45, { "sRadiant", 100, 2, 4 } },
    { 46, 50, { "lRadiant", 100, 2, 4 } },
    { 51, 55, { "sBrilliant", 100, 2, 4 } },
    { 56, 60, { "nexus", 100, 1, 1 } },
    { 61, 65, { "nexus", 100, 1, 2 } },
}

local WEAPON, ARMOR = 2, 4

local function Pick(quality, classID)
    if quality == 2 then
        if classID == WEAPON then return GREEN_WEAPON, "w" end
        if classID == ARMOR then return GREEN_ARMOR, "a" end
    elseif quality == 3 then
        return BLUE, "x"
    elseif quality == 4 then
        return PURPLE, "x"
    end
end

local function Row(rows, ilvl)
    for _, r in ipairs(rows) do
        if ilvl >= r[1] and ilvl <= r[2] then return r, false end
    end
    local last = rows[#rows]
    if ilvl > last[2] then return last, true end
end

-- DETable.Lookup(quality, classID, ilvl) ->
--   yields = { { id, chance (0..1), min, max }, ... }, meta = { from, to, group, outside }
-- nil quando o item nao desencanta por esta tabela.
-- meta.group identifica a faixa (ex.: "2a26") e e a chave do aprendizado.
function DETable.Lookup(quality, classID, ilvl)
    quality, classID, ilvl = tonumber(quality), tonumber(classID), tonumber(ilvl)
    if not (quality and classID and ilvl) then return nil end
    if classID ~= WEAPON and classID ~= ARMOR then return nil end
    local rows, tag = Pick(quality, classID)
    if not rows then return nil end
    local row, outside = Row(rows, ilvl)
    if not row and quality == 4 then
        -- epico abaixo do 40: como azul
        rows, tag = BLUE, "x"
        row, outside = Row(rows, ilvl)
    end
    if not row then return nil end
    local yields = {}
    for i = 3, #row do
        local y = row[i]
        local mat = NS.Mats.byKey[y[1]]
        yields[#yields + 1] = { id = mat.id, chance = y[2] / 100, min = y[3], max = y[4] }
    end
    -- a qualidade real entra na chave: epico baixo usa os numeros do azul,
    -- mas aprende separado. Fora da tabela, cada 5 niveis aprende por si.
    local from, to = row[1], row[2]
    if outside then
        from = math.floor((ilvl - 1) / 5) * 5 + 1
        to = from + 4
    end
    return yields, { from = from, to = to, group = quality .. tag .. from, outside = outside or false }
end

-- Chave de aprendizado da faixa, mesmo sem tabela (nil se nao e arma/armadura
-- verde, azul ou epica).
function DETable.Group(quality, classID, ilvl)
    local _, meta = DETable.Lookup(quality, classID, ilvl)
    return meta and meta.group or nil
end
