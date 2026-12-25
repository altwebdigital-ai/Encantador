-- Encantador - aprende com os desencantes de verdade.
-- A tabela (Data/DETable.lua) e o ponto de partida; cada desencante do
-- jogador puxa a conta pro que o jogo realmente da. A tabela pesa como N
-- desencantes imaginarios (padrao 25; 5 quando a faixa esta fora da tabela):
--   media = (media da tabela * N + total visto) / (N + desencantes vistos)
-- Com poucos desencantes quase nada muda; com centenas, vale o que ele viu.
--
-- Salvo (conta): learn.groups[faixa] = { n = desencantes, mats = { [id] = { q = total, h = vezes } } }
--                learn.items[itemID] = { n =, t = ultima vez, mats = { [id] = total } }

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Learn = {}
NS.Learn = Learn

NS.Defaults("learn", {
    on = true,          -- usar o aprendizado na conta
    prior = 25,         -- peso da tabela, em desencantes
    priorOutside = 5,   -- peso da tabela quando a faixa esta fora dela
    groups = {},
    items = {},
    total = 0,          -- desencantes gravados desde sempre
})

local MAX_ITEMS = 600

local function Opt() return NS.DB().learn end

-- So material de encantamento conta. -> tabela limpa { [id] = qtd } e total
local function Clean(loot)
    local out, any = {}, false
    if type(loot) ~= "table" then return out, false end
    for rawID, rawQty in pairs(loot) do
        local id, qty = tonumber(rawID), tonumber(rawQty)
        if id and qty and qty > 0 and NS.Mats.Is(id) then
            out[id] = (out[id] or 0) + math.floor(qty)
            any = true
        end
    end
    return out, any
end

local function TrimItems(items)
    local n = 0
    for _ in pairs(items) do n = n + 1 end
    if n <= MAX_ITEMS then return end
    local list = {}
    for id, e in pairs(items) do list[#list + 1] = { id = id, t = tonumber(e.t) or 0 } end
    table.sort(list, function(a, b) return a.t < b.t end)
    for i = 1, n - MAX_ITEMS do items[list[i].id] = nil end
end

-- Grava um desencante. info = NS.ItemInfo do item; loot = { [matID] = qtd }.
-- Devolve true se gravou.
function Learn.Record(info, loot)
    if type(info) ~= "table" then return false end
    local group = NS.DETable.Group(info.quality, info.classID, info.ilvl)
    if not group then return false end
    local mats, any = Clean(loot)
    if not any then return false end
    local opt = Opt()

    local g = opt.groups[group]
    if type(g) ~= "table" then
        g = { n = 0, mats = {} }
        opt.groups[group] = g
    end
    if type(g.mats) ~= "table" then g.mats = {} end
    g.n = (tonumber(g.n) or 0) + 1
    for id, qty in pairs(mats) do
        local m = g.mats[id]
        if type(m) ~= "table" then
            m = { q = 0, h = 0 }
            g.mats[id] = m
        end
        m.q = (tonumber(m.q) or 0) + qty
        m.h = (tonumber(m.h) or 0) + 1
    end

    if info.id then
        local it = opt.items[info.id]
        if type(it) ~= "table" then
            it = { n = 0, mats = {} }
            opt.items[info.id] = it
        end
        if type(it.mats) ~= "table" then it.mats = {} end
        it.n = (tonumber(it.n) or 0) + 1
        it.t = NS.Now()
        for id, qty in pairs(mats) do it.mats[id] = (tonumber(it.mats[id]) or 0) + qty end
        TrimItems(opt.items)
    end

    opt.total = (tonumber(opt.total) or 0) + 1
    NS.Emit("APRENDEU", group)
    return true
end

-- Quantos desencantes ja vistos nesta faixa.
function Learn.Samples(quality, classID, ilvl)
    local group = NS.DETable.Group(quality, classID, ilvl)
    local g = group and Opt().groups[group]
    return (type(g) == "table" and tonumber(g.n)) or 0
end

-- O que se espera de um desencante: tabela misturada com o que ja foi visto.
-- -> yields, meta, amostras
--    yields = { { id, avg (media por desencante), chance (0..1), min, max, seen (qtd vista) }, ... }
--    meta   = { from, to, group, outside }  (de DETable.Lookup)
-- nil quando o item nao desencanta.
function Learn.Yields(quality, classID, ilvl)
    local base, meta = NS.DETable.Lookup(quality, classID, ilvl)
    if not base then return nil end
    local opt = Opt()
    local g = opt.on and opt.groups[meta.group] or nil
    local n = (type(g) == "table" and tonumber(g.n)) or 0
    local seenMats = (n > 0 and type(g.mats) == "table") and g.mats or {}
    local weight = meta.outside and (tonumber(opt.priorOutside) or 5) or (tonumber(opt.prior) or 25)
    if weight < 0 then weight = 0 end
    if weight == 0 and n == 0 then weight = 1 end

    local yields, have = {}, {}
    for _, y in ipairs(base) do
        local prior = y.chance * (y.min + y.max) / 2
        local s = seenMats[y.id]
        local q = (type(s) == "table" and tonumber(s.q)) or 0
        local h = (type(s) == "table" and tonumber(s.h)) or 0
        yields[#yields + 1] = {
            id = y.id, min = y.min, max = y.max,
            avg = (prior * weight + q) / (weight + n),
            chance = (y.chance * weight + h) / (weight + n),
            seen = q,
        }
        have[y.id] = true
    end
    -- material que a tabela nao previa mas o jogador tirou
    for id, s in pairs(seenMats) do
        if not have[id] and type(s) == "table" and NS.Mats.Is(id) then
            local q, h = tonumber(s.q) or 0, tonumber(s.h) or 0
            if q > 0 then
                yields[#yields + 1] = { id = id, avg = q / (weight + n), chance = h / (weight + n), seen = q }
            end
        end
    end
    table.sort(yields, function(a, b) return NS.Mats.Order(a.id) < NS.Mats.Order(b.id) end)
    return yields, meta, n
end

-- Historico de um item: { n, mats = { [id] = total } } ou nil.
function Learn.Item(itemID)
    local it = Opt().items[tonumber(itemID) or 0]
    if type(it) == "table" and (tonumber(it.n) or 0) > 0 then return it end
end

function Learn.Total()
    return tonumber(Opt().total) or 0
end

-- Apaga o aprendizado (com confirmacao de quem chama).
function Learn.Reset()
    local opt = Opt()
    opt.groups, opt.items, opt.total = {}, {}, 0
    NS.Emit("APRENDEU")
end
