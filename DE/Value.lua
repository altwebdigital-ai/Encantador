-- Encantador - quanto vale desencantar um item, o risco, e o melhor uso dele:
-- desencantar, vender na AH ou vender no vendedor.
-- Tudo aqui e ESTIMATIVA: media de muitos desencantes, com os precos de agora.
--
-- info = tabela de NS.ItemInfo, ou a forma curta { quality, classID, ilvl }.
-- Peca presa a alma: quem chama passa uma COPIA com bound = true.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local DE = {}
NS.DE = DE

NS.Defaults("de", {
    keepMats = false,       -- materiais pra uso proprio: sem o corte de 5% da AH
    -- linhas do tooltip (desenhadas por UI/Tooltip.lua)
    tip = true, tipAll = true, tipKey = "nenhuma",
    tipTitle = true, tipIlvl = true, tipID = false,
    tipExpected = true, tipPrices = true, tipRange = false,
    tipValue = true, tipVerdict = true, tipReal = true, tipDist = false,
    tipAh = true, tipStack = true, tipVendor = true,        -- preco na AH, da pilha e do vendedor, em qualquer item
    tipSources = true, tipMax = 5, tipZero = true,
})

local floor, max, huge = math.floor, math.max, math.huge
local WEAPON, ARMOR = 2, 4
local EPSILON = 1e-6            -- 0.1 + 0.2 nao pode tirar 1 cobre do valor
local COMPLETE = 0.90           -- parte dos resultados que precisa ter preco
local AGE_SHARE = 0.80          -- idade: a dos materiais que fazem 80% do valor
local SLOW_SALES, SLOW_FACTOR = 0.2, 2
local CACHE_SECONDS = 60        -- o Mercador atualiza sem avisar
local BIND_PICKUP, BIND_QUEST = 1, 4

-- Equipaveis que o jogo nao deixa desencantar.
local NO_EQUIP = {
    [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true,
    INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_THROWN = true,
}
local TOOL = { [14] = true, [20] = true }       -- arma diversa e vara de pesca

local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function KeepMats()
    local de = NS.DB().de
    return type(de) == "table" and de.keepMats == true
end

-- cobre que fica na mao
local function Take(copper)
    return KeepMats() and floor(copper) or NS.Prices.Net(copper)
end

-- O jogo ja recusou este item antes? (lista do DE/Guard.lua, se existir)
local function Refused(id)
    local guard = id and NS.DB().guard
    local cant = type(guard) == "table" and guard.cant
    return type(cant) == "table" and cant[id] ~= nil and cant[id] ~= false
end

-- -> true | false, motivo ("carregando", "tipo", "qualidade_baixa",
-- "qualidade_alta", "nao_equipa", "ferramenta", "jogo_recusa")
function DE.CanDisenchant(info)
    if type(info) ~= "table" or NS.IsSecret(info) then return false, "carregando" end
    local classID, quality = Num(info.classID), Num(info.quality) or 0
    if classID ~= WEAPON and classID ~= ARMOR then return false, "tipo" end
    if quality < 2 then return false, "qualidade_baixa" end
    if quality > 4 then return false, "qualidade_alta" end
    local equipLoc = NS.Plain(info.equipLoc)        -- nil = forma curta
    if equipLoc ~= nil and NO_EQUIP[equipLoc] then return false, "nao_equipa" end
    if classID == WEAPON and TOOL[Num(info.subclassID) or -1] then return false, "ferramenta" end
    if Refused(Num(info.id)) then return false, "jogo_recusa" end
    return true
end

-- So a tabela do Classic, sem aprendizado (copia: pode alterar).
function DE.Table(quality, classID, ilvl)
    local row = NS.DETable.Row(quality, classID, ilvl)
    return row and NS.Copy(row.yields) or nil
end

-- Sufixo aleatorio do link ("of the Bear"): 0 = sem sufixo.
function DE.SuffixOf(link)
    link = NS.Plain(link)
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

-------------------------------------------------------------------------------
-- Valor esperado
-------------------------------------------------------------------------------
local cache = {}

function DE.ClearCache()
    cache = {}
end

-- Idade do valor: a maior entre os materiais que fazem 80% dele.
local function OldestAge(yields, total)
    if total <= 0 then return nil end
    local parts = {}
    for _, y in ipairs(yields) do
        if y.price then parts[#parts + 1] = { part = y.chance * y.avg * y.price, age = y.age } end
    end
    table.sort(parts, function(a, b) return a.part > b.part end)
    local sum, oldest = 0, nil
    for _, p in ipairs(parts) do
        if p.age and (not oldest or p.age > oldest) then oldest = p.age end
        sum = sum + p.part
        if sum >= total * AGE_SHARE - EPSILON then break end
    end
    return oldest
end

local function Compute(quality, classID, ilvl)
    local yields = NS.Learn.Yields(quality, classID, ilvl)
    if not yields then return nil end
    local value, priced, chance, pricedChance = 0, 0, 0, 0
    -- a mesma conta so com preco que serve pra decidir compra (Prices.Doubt)
    local safe, safeChance, doubt = 0, 0, nil
    for _, y in ipairs(yields) do
        local price, source, age = NS.Prices.Get(y.id)
        if not price then price, source, age = NS.Prices.Converted(y.id) end
        y.price, y.source, y.age = price, source, age
        chance = chance + y.chance
        if price then
            value = value + y.chance * y.avg * price
            priced = priced + 1
            pricedChance = pricedChance + y.chance
            y.doubt = NS.Prices.Doubt(y.id)
            if not y.doubt then
                safe, safeChance = safe + y.chance * y.avg * price, safeChance + y.chance
            elseif doubt ~= "velho" then
                doubt = y.doubt
            end
        end
    end
    table.sort(yields, function(a, b) return NS.Mats.Order(a.id) < NS.Mats.Order(b.id) end)
    local copper = floor(value + EPSILON)
    return {
        value = copper, net = Take(copper), yields = yields, priced = priced, total = #yields,
        samples = NS.Learn.Samples(quality, classID, ilvl),
        uncertain = NS.DETable.Row(quality, classID, ilvl).uncertain,
        complete = priced > 0 and pricedChance >= COMPLETE * chance - EPSILON,
        age = OldestAge(yields, value),
        safe = Take(floor(safe + EPSILON)), doubt = doubt,
        safeComplete = safeChance > 0 and safeChance >= COMPLETE * chance - EPSILON,
    }
end

-- nil se nao desencanta, senao { value, net, yields = { { id, chance, min, max,
-- avg, price, source, age } }, priced, total, samples, uncertain, complete, age }
--   value  cobre esperado em material; net = depois da taxa da AH
--   complete false = falta preco: valor parcial (priced 0 = "sem preco", nunca "0c")
--   safe, safeComplete, doubt: pra decidir COMPRA. Material de preco velho ou
--   visto em poucas unidades conta zero em safe; doubt = "velho" | "pouco" | nil
-- O resultado e compartilhado (cache): quem recebe NAO altera.
function DE.Expected(info)
    if not DE.CanDisenchant(info) then return nil end
    local quality, classID, ilvl = Num(info.quality), Num(info.classID), Num(info.ilvl)
    if not ilvl then return nil end
    local key, now = quality .. ":" .. classID .. ":" .. ilvl, NS.Clock()
    local hit = cache[key]
    if hit and now >= hit.at and now - hit.at < CACHE_SECONDS then return hit.expected end
    local expected = Compute(quality, classID, ilvl)
    if expected then cache[key] = { at = now, expected = expected } end
    return expected
end

-- Maior valor liquido entre todas as faixas das qualidades dadas ({ 2, 3 } ou
-- { [2] = true }; nil = verde, azul e epico). 0 = nenhuma tem preco.
-- buying = so com preco que serve pra comprar.
function DE.BestCase(qualities, buying)
    local want = {}
    if type(qualities) == "table" then
        for k, v in pairs(qualities) do
            if v == true then want[k] = true elseif Num(v) then want[v] = true end
        end
    else
        want = { [2] = true, [3] = true, [4] = true }
    end
    local best, last = 0, NS.DETable.MaxLevel()
    for quality = 2, 4 do
        if want[quality] then
            for _, classID in ipairs({ WEAPON, ARMOR }) do
                local ilvl = 1
                while ilvl <= last + 1 do       -- last + 1 = a faixa acima da tabela
                    local e = DE.Expected({ quality = quality, classID = classID, ilvl = ilvl })
                    if e then best = max(best, buying and e.safe or e.net) end
                    local row = NS.DETable.Row(quality, classID, ilvl)
                    ilvl = (row and ilvl <= last) and row.hi + 1 or last + 2
                end
            end
        end
    end
    return best
end

-------------------------------------------------------------------------------
-- Risco: a media engana quando quase todo o valor vem de um resultado raro.
-------------------------------------------------------------------------------
-- -> chance (0..1) de o resultado valer menos que o custo, pior e melhor
-- resultado em cobre liquido. Material sem preco conta 0. nil se nao desencanta.
-- buying = material de preco duvidoso tambem conta 0.
function DE.Risk(info, cost, buying)
    local e = DE.Expected(info)
    if not e then return nil end
    cost = Num(cost) or 0
    local total, loss, worst, best = 0, 0, nil, nil
    for _, y in ipairs(e.yields) do
        for amount, share in pairs(y.dist) do
            local counts = y.price and not (buying and y.doubt)
            local money, p = counts and Take(amount * y.price) or 0, y.chance * share
            total = total + p
            if money < cost then loss = loss + p end
            worst = worst and math.min(worst, money) or money
            best = best and max(best, money) or money
        end
    end
    if total <= 0 then return nil end
    if best < cost then
        loss = 1
    elseif worst >= cost then
        loss = 0
    else
        loss = loss / total
    end
    return loss, worst, best
end

-------------------------------------------------------------------------------
-- Veredito
-------------------------------------------------------------------------------
local REASON = { de = "materiais_valem_mais", ah = "ah_vale_mais", vendor = "vendedor_vale_mais" }

-- Quanto a AH pagaria (liquido), fonte, idade, vendas por dia
local function AuctionValue(info)
    local bind = Num(info.bind)
    if NS.IsSecret(info.bound) or info.bound then return nil end
    if bind == BIND_PICKUP or bind == BIND_QUEST then return nil end
    local market = NS.Prices.Info(info.id)
    -- "vendedor" e quanto o NPC cobra, nao um preco de venda na AH
    if not market or market.source == "vendedor" then return nil end
    local source = market.source
    if DE.SuffixOf(info.link) ~= 0 then source = source .. " (aprox.)" end
    return NS.Prices.Net(market.price), source, market.age, market.salesPerDay
end

-- { best = "de"|"ah"|"vendor"|nil, de, ah, vendor, cost, profit, ahSource,
--   ahAge, reason, expected }
--   de = nil quando falta preco de material ou o item nao desencanta
--   cost = cobre pago pelo item (ou nil); profit = melhor uso - custo
function DE.Verdict(info, cost)
    local v = { cost = Num(cost), reason = "sem_preco" }
    if type(info) ~= "table" or NS.IsSecret(info) then return v end
    v.expected = DE.Expected(info)
    if v.expected and v.expected.complete then v.de = v.expected.net end
    local vendor = Num(info.vendor)
    if vendor and vendor > 0 then v.vendor = vendor end
    local sales
    v.ah, v.ahSource, v.ahAge, sales = AuctionValue(info)

    -- empate: desencantar, depois AH, depois vendedor
    local others = max(v.de or 0, v.vendor or 0)
    local ahCounts = v.ah and not (sales and sales < SLOW_SALES and v.ah < others * SLOW_FACTOR)
    local value
    local function Try(name, amount)
        if amount and (not value or amount > value) then v.best, value = name, amount end
    end
    Try("de", v.de)
    if ahCounts then Try("ah", v.ah) end
    Try("vendor", v.vendor)
    if value then
        v.profit = value - (v.cost or 0)
        v.reason = REASON[v.best]
    end
    return v
end

-- Texto curto de um material esperado: "Soul Dust 75% (1-2)"
function DE.YieldText(y)
    if type(y) ~= "table" then return "?" end
    local pct = floor((Num(y.chance) or 0) * 1000 + 0.5) / 10
    local text = pct == floor(pct) and string.format("%d%%", pct) or string.format("%.1f%%", pct)
    if NS.Lang() ~= "en" then text = text:gsub("%.", ",") end
    local low, high = Num(y.min), Num(y.max)
    if low and high then
        text = text .. " (" .. (low == high and string.format("%d", low) or string.format("%d-%d", low, high)) .. ")"
    end
    return NS.Mats.Name(y.id) .. " " .. text
end

-------------------------------------------------------------------------------
-- O valor so depende de precos, aprendizado e opcoes.
-------------------------------------------------------------------------------
NS.Listen("PRECOS", DE.ClearCache)
NS.Listen("APRENDIZADO", DE.ClearCache)
NS.Listen("OPCAO", function(_, section)
    if section == "de" or section == "prices" or section == "learn" then DE.ClearCache() end
end)
