-- Encantador - quanto vale desencantar um item, e o que rende mais:
-- desencantar, vender na AH ou vender no vendedor.
-- Tudo aqui e ESTIMATIVA: media de muitos desencantes, com os precos de agora.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local DE = {}
NS.DE = DE

NS.Defaults("de", {
    ahMargin = 20,      -- so manda vender na AH se render pelo menos isto (%) a mais que desencantar
})

local floor = math.floor
local WEAPON, ARMOR = 2, 4

-- Equipaveis que o jogo nao deixa desencantar.
local NO_DE = {
    [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true,
    INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_THROWN = true,
}

-- DE.CanDisenchant(info) -> true | false, motivo
-- motivo: "dados" (item nao carregado), "tipo", "qualidade", "slot", "nivel"
function DE.CanDisenchant(info)
    if type(info) ~= "table" then return false, "dados" end
    if info.classID ~= WEAPON and info.classID ~= ARMOR then return false, "tipo" end
    local q = tonumber(info.quality) or 0
    if q < 2 or q > 4 then return false, "qualidade" end
    if info.equipLoc ~= nil and NO_DE[info.equipLoc] then return false, "slot" end
    if not NS.DETable.Lookup(q, info.classID, info.ilvl) then return false, "nivel" end
    return true
end

function DE.Table(quality, classID, ilvl)
    return NS.DETable.Lookup(quality, classID, ilvl)
end

-- Sufixo aleatorio do link ("of the Bear"): 0 = sem sufixo.
function DE.SuffixOf(link)
    if type(link) ~= "string" then return 0 end
    local body = link:match("item:([%-%d:]+)")
    if not body then return 0 end
    local n = 0
    for field in (body .. ":"):gmatch("([^:]*):") do
        n = n + 1
        if n == 7 then return tonumber(field) or 0 end
    end
    return 0
end

-- DE.Expected(info) -> nil se nao desencanta, senao
-- { value, net, yields, priced, total, partial, samples, outside, group, from, to }
--   value   cobre esperado em materiais (media por desencante), precos de venda
--   net     value menos a taxa da AH
--   yields  { { id, avg, chance, min, max, seen, price, source, age, value } }
--   priced / total   quantos materiais tem preco; partial = falta preco de algum
--   samples desencantes reais do jogador nesta faixa; outside = fora da tabela
function DE.Expected(info)
    if type(info) ~= "table" then return nil end
    local yields, meta, samples = NS.Learn.Yields(info.quality, info.classID, info.ilvl)
    if not yields then return nil end
    local value, priced = 0, 0
    for _, y in ipairs(yields) do
        local price, source, age = NS.Prices.Get(y.id)
        y.price, y.source, y.age = price, source, age
        if price then
            y.value = price * y.avg
            value = value + y.value
            priced = priced + 1
        else
            y.value = 0
        end
    end
    value = floor(value + 0.5)
    return {
        value = value, net = NS.Prices.Net(value), yields = yields,
        priced = priced, total = #yields, partial = priced < #yields,
        samples = samples or 0, outside = meta.outside, group = meta.group, from = meta.from, to = meta.to,
    }
end

-- DE.Verdict(info, opts) -> nil se o item nao desencanta, senao
-- { best = "de" | "ah" | "vendor", de, ah, vendor, ahSource, ahWeak, expected, value, profit }
--   opts.bound = true  item preso a alma: nao vai pra AH
--   opts.cost  = cobre pago pelo item (pra calcular profit)
--   ahWeak = item com sufixo aleatorio: o preco da AH e do item-base, pouco confiavel
function DE.Verdict(info, opts)
    opts = opts or {}
    if not DE.CanDisenchant(info) then return nil end
    local expected = DE.Expected(info)
    if not expected then return nil end
    local v = { expected = expected, de = expected.net }
    if (tonumber(info.vendor) or 0) > 0 then v.vendor = info.vendor end
    if not opts.bound and info.id then
        local price, source = NS.Prices.Get(info.id)
        if price then
            v.ah, v.ahSource = NS.Prices.Net(price), source
            v.ahWeak = DE.SuffixOf(info.link) ~= 0
        end
    end

    local best, value = "de", v.de
    if v.vendor and v.vendor > value then best, value = "vendor", v.vendor end
    if v.ah then
        local margin = 1 + (tonumber(NS.DB().de.ahMargin) or 20) / 100
        local floorValue = math.max(v.de, v.vendor or 0)
        if v.ah >= floorValue * margin and v.ah > value then best, value = "ah", v.ah end
    end
    v.best, v.value = best, value
    if opts.cost then v.profit = value - opts.cost end
    return v
end

-- Texto curto de um material esperado: "Soul Dust 75% (1-2)" ou "~1.4 por item"
function DE.YieldText(y)
    local name = NS.Mats.Name(y.id)
    local pct = floor((y.chance or 0) * 1000 + 0.5) / 10
    local pctText = (pct == floor(pct)) and string.format("%d%%", pct) or string.format("%.1f%%", pct)
    if y.min and y.max then
        local range = (y.min == y.max) and tostring(y.min) or (y.min .. "-" .. y.max)
        return string.format("%s %s (%s)", name, pctText, range)
    end
    return string.format("%s %s", name, pctText)
end
