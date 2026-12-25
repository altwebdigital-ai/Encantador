-- Encantador - materiais de encantamento que saem do desencantar.
-- ids do jogo (Classic). name = nome em ingles pra mostrar enquanto o item
-- nao carregou; na tela vale o nome que o cliente devolver.
-- tier = degrau dentro da familia (1 = o mais baixo).
-- Essencia: 3 menores viram 1 maior; 1 maior vira 3 menores (uso do item).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Mats = { list = {}, byID = {}, byKey = {} }
NS.Mats = Mats

local function M(id, key, kind, tier, name)
    local m = { id = id, key = key, kind = kind, tier = tier, name = name }
    Mats.list[#Mats.list + 1] = m
    Mats.byID[id] = m
    Mats.byKey[key] = m
end

-- po
M(10940, "strange", "dust", 1, "Strange Dust")
M(11083, "soul", "dust", 2, "Soul Dust")
M(11137, "vision", "dust", 3, "Vision Dust")
M(11176, "dream", "dust", 4, "Dream Dust")
M(16204, "illusion", "dust", 5, "Illusion Dust")
-- essencia (menor / maior)
M(10938, "lMagic", "essence", 1, "Lesser Magic Essence")
M(10939, "gMagic", "essence", 2, "Greater Magic Essence")
M(10998, "lAstral", "essence", 3, "Lesser Astral Essence")
M(11082, "gAstral", "essence", 4, "Greater Astral Essence")
M(11134, "lMystic", "essence", 5, "Lesser Mystic Essence")
M(11135, "gMystic", "essence", 6, "Greater Mystic Essence")
M(11174, "lNether", "essence", 7, "Lesser Nether Essence")
M(11175, "gNether", "essence", 8, "Greater Nether Essence")
M(16202, "lEternal", "essence", 9, "Lesser Eternal Essence")
M(16203, "gEternal", "essence", 10, "Greater Eternal Essence")
-- fragmento (pequeno / grande)
M(10978, "sGlimmering", "shard", 1, "Small Glimmering Shard")
M(11084, "lGlimmering", "shard", 2, "Large Glimmering Shard")
M(11138, "sGlowing", "shard", 3, "Small Glowing Shard")
M(11139, "lGlowing", "shard", 4, "Large Glowing Shard")
M(11177, "sRadiant", "shard", 5, "Small Radiant Shard")
M(11178, "lRadiant", "shard", 6, "Large Radiant Shard")
M(14343, "sBrilliant", "shard", 7, "Small Brilliant Shard")
M(14344, "lBrilliant", "shard", 8, "Large Brilliant Shard")
-- cristal
M(20725, "nexus", "crystal", 1, "Nexus Crystal")

-- pares de essencia: [menor] = maior e [maior] = menor
local PAIRS = {
    { 10938, 10939 }, { 10998, 11082 }, { 11134, 11135 }, { 11174, 11175 }, { 16202, 16203 },
}
Mats.lesserOf, Mats.greaterOf = {}, {}
for _, p in ipairs(PAIRS) do
    Mats.greaterOf[p[1]] = p[2]
    Mats.lesserOf[p[2]] = p[1]
end
Mats.ESSENCE_RATIO = 3

function Mats.Is(id)
    return Mats.byID[id] ~= nil
end

function Mats.Get(id)
    return Mats.byID[id]
end

-- nome pra tela: o do cliente se ja carregou, senao o de reserva
function Mats.Name(id)
    local info = NS.ItemInfo and NS.ItemInfo(id)
    if info and info.name then return info.name end
    local m = Mats.byID[id]
    return m and m.name or ("item " .. tostring(id))
end

-- A outra essencia do par e quantas desta viram quantas da outra.
-- Mats.Convert(10938) -> 10939, 3, 1   (3 menores -> 1 maior)
-- Mats.Convert(10939) -> 10938, 1, 3   (1 maior  -> 3 menores)
function Mats.Convert(id)
    local up = Mats.greaterOf[id]
    if up then return up, Mats.ESSENCE_RATIO, 1 end
    local down = Mats.lesserOf[id]
    if down then return down, 1, Mats.ESSENCE_RATIO end
    return nil
end

local KIND_ORDER = { dust = 1, essence = 2, shard = 3, crystal = 4 }
-- ordem de tela: po, essencia, fragmento, cristal; dentro, do mais baixo ao mais alto
function Mats.Order(id)
    local m = Mats.byID[id]
    if not m then return 9999 end
    return KIND_ORDER[m.kind] * 100 + m.tier
end
