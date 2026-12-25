-- Encantador - materiais de encantamento que saem do desencantar.
-- O unico arquivo que conhece familia, nivel e conversao de cada material.
-- ids do jogo (Classic). en = nome em ingles, usado enquanto o item nao
-- carregou; na tela vale o nome que o cliente devolver.
--
-- Registro (constante: quem recebe nao altera):
--   { id, en, kind, tier, size, pair, vendor }
--   kind = "dust" | "essence" | "shard" | "crystal"
--   tier = 1..5, so pra ordenar e escolher icone (Astral usa 1.5: fica entre
--          Magic e Mystic)
--   size = "lesser" | "greater" | "small" | "large" | nil
--   pair = id do outro tamanho; vendor = vendedor comum vende

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Mats = {}
NS.Mats = Mats

local floor, huge = math.floor, math.huge

-- Itens comuns de receita que qualquer vendedor de material tem.
local VENDOR = {
    [3371] = true, [3372] = true, [8925] = true, [18256] = true,    -- frascos
    [4470] = true, [11291] = true,                                  -- madeiras
}

local list, byID, position = {}, {}, {}      -- list ja nasce na ordem de tela

local function Add(id, en, kind, tier, size, pair)
    byID[id] = { id = id, en = en, kind = kind, tier = tier, size = size, pair = pair,
        vendor = VENDOR[id] == true }
    list[#list + 1] = id
    position[id] = #list
end

local function Pair(kind, tier, sizeA, idA, enA, sizeB, idB, enB)
    Add(idA, enA, kind, tier, sizeA, idB)
    Add(idB, enB, kind, tier, sizeB, idA)
end

Add(10940, "Strange Dust", "dust", 1)
Add(11083, "Soul Dust", "dust", 2)
Add(11137, "Vision Dust", "dust", 3)
Add(11176, "Dream Dust", "dust", 4)
Add(16204, "Illusion Dust", "dust", 5)

Pair("essence", 1, "lesser", 10938, "Lesser Magic Essence", "greater", 10939, "Greater Magic Essence")
Pair("essence", 1.5, "lesser", 10998, "Lesser Astral Essence", "greater", 11082, "Greater Astral Essence")
Pair("essence", 2, "lesser", 11134, "Lesser Mystic Essence", "greater", 11135, "Greater Mystic Essence")
Pair("essence", 3, "lesser", 11174, "Lesser Nether Essence", "greater", 11175, "Greater Nether Essence")
Pair("essence", 4, "lesser", 16202, "Lesser Eternal Essence", "greater", 16203, "Greater Eternal Essence")

Pair("shard", 1, "small", 10978, "Small Glimmering Shard", "large", 11084, "Large Glimmering Shard")
Pair("shard", 2, "small", 11138, "Small Glowing Shard", "large", 11139, "Large Glowing Shard")
Pair("shard", 3, "small", 11177, "Small Radiant Shard", "large", 11178, "Large Radiant Shard")
Pair("shard", 4, "small", 14343, "Small Brilliant Shard", "large", 14344, "Large Brilliant Shard")

Add(20725, "Nexus Crystal", "crystal", 5)

-- id utilizavel como chave, ou nil (secreto, texto solto, zero, quebrado)
local function ID(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v < 1 or v >= huge or v ~= floor(v) then return nil end
    return v
end

function Mats.Get(itemID)
    local id = ID(itemID)
    return id and byID[id] or nil
end

function Mats.Is(itemID)
    return Mats.Get(itemID) ~= nil
end

-- Todos os ids na ordem de tela (copia: pode mexer a vontade).
function Mats.All()
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

-- Posicao em Mats.All(); 999 pro que nao e material.
function Mats.Order(itemID)
    local id = ID(itemID)
    return id and position[id] or 999
end

-- { to, take, give }: "take" deste viram "give" de "to". So essencia converte
-- (3 menores = 1 maior). Fragmento nao converte no Classic: nil.
function Mats.Convert(itemID)
    local m = Mats.Get(itemID)
    if not m or m.kind ~= "essence" then return nil end
    if m.size == "lesser" then return { to = m.pair, take = 3, give = 1 } end
    return { to = m.pair, take = 1, give = 3 }
end

-- Nome pra tela. Nunca nil.
function Mats.Name(itemID)
    local id = ID(itemID)
    if not id then return "?" end
    local info = NS.ItemInfo(id)
    local name = info and NS.Plain(info.name)
    if type(name) == "string" and name ~= "" then return name end
    local m = byID[id]
    return m and m.en or ("item " .. string.format("%d", id))
end

-- Um vendedor comum vende? Lista fixa, mais o que NS.Prices ja viu em vendedor.
function Mats.IsVendor(itemID)
    local id = ID(itemID)
    if not id then return false end
    if VENDOR[id] then return true end
    local prices = NS.Prices
    return (prices and prices.Vendor and prices.Vendor(id) ~= nil) or false
end
