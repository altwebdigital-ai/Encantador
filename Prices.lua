-- Encantador - precos. Um lugar so pra perguntar "quanto vale este item".
-- Fontes, nesta ordem:
--   manual       o jogador digitou
--   scan         leitura propria da casa de leiloes com menos de 24 h
--   mercador     banco do addon Mercador (se instalado)
--   auctionator  banco do Auctionator (se instalado)
--   antigo       leitura propria velha
-- E por cima: material que o vendedor NPC vende nunca vale mais que o preco
-- do NPC (fonte "vendedor"). Esse preco e lido quando o jogador abre um
-- vendedor; nada e inventado.
-- Tudo em cobre. Get = quanto da pra vender; Buy = quanto custa comprar agora.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Prices = {}
NS.Prices = Prices

NS.Defaults("prices", {
    own = {},               -- [itemID] = { p = cobre, t = hora do servidor }
    manual = {},            -- [itemID] = cobre
    vendor = {},            -- [itemID] = cobre por unidade no NPC
    useMercador = true,
    useAuctionator = true,
    freshHours = 24,        -- leitura propria "fresca"
    cut = 5,                -- taxa da AH, em %
})

local floor = math.floor
local CALLER = "Encantador"

local function Opt() return NS.DB().prices end

local function Positive(v)
    v = NS.Plain(v)
    if type(v) ~= "number" or v ~= v or v <= 0 or v == math.huge then return nil end
    return floor(v + 0.5)
end

function Prices.Net(copper)
    copper = tonumber(copper) or 0
    return floor(copper * (100 - (Opt().cut or 5)) / 100)
end

-------------------------------------------------------------------------------
-- Mercador
-------------------------------------------------------------------------------
local function Market()
    local m = _G.MercadorNS and _G.MercadorNS.Market
    if type(m) == "table" and type(m.Info) == "function" then return m end
end

-- -> info do Mercador (tabela) ou nil
local function MercadorInfo(id)
    if not Opt().useMercador then return nil end
    local m = Market()
    if not m then return nil end
    local ok, info = pcall(m.Info, id)
    if ok and type(info) == "table" then return info end
end

local function MercadorAge(info)
    local stamp = info and tonumber(info.stamp)
    if stamp and stamp > 0 then return math.max(0, (NS.Now() - stamp) / 3600) end
    local m = Market()
    if m and type(m.AgeHours) == "function" then
        local ok, h = pcall(m.AgeHours)
        if ok and type(h) == "number" then return h end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Auctionator
-------------------------------------------------------------------------------
local function AuctionatorPrice(id)
    if not Opt().useAuctionator then return nil end
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if type(api) ~= "table" or type(api.GetAuctionPriceByItemID) ~= "function" then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, id)
    price = ok and Positive(price) or nil
    if not price then return nil end
    local age
    if type(api.GetAuctionAgeByItemID) == "function" then
        local ok2, days = pcall(api.GetAuctionAgeByItemID, CALLER, id)
        if ok2 and type(days) == "number" then age = days * 24 end
    end
    return price, age
end

-------------------------------------------------------------------------------
-- Leitura propria
-------------------------------------------------------------------------------
local function Own(id)
    local e = Opt().own[id]
    if type(e) ~= "table" then return nil end
    local p = Positive(e.p)
    if not p then return nil end
    local age = math.max(0, (NS.Now() - (tonumber(e.t) or 0)) / 3600)
    return p, age
end

-- Grava o menor preco unitario visto agora na AH.
function Prices.Record(id, unit)
    id, unit = tonumber(id), Positive(unit)
    if not (id and unit) then return false end
    local own = Opt().own
    local old = own[id]
    local changed = not (type(old) == "table" and old.p == unit)
    own[id] = { p = unit, t = NS.Now() }
    if changed then
        NS.Debounce("precos", 0.5, function() NS.Emit("PRECOS") end)
    end
    return true
end

function Prices.SetManual(id, copper)
    id = tonumber(id)
    if not id then return end
    Opt().manual[id] = Positive(copper)
    NS.Emit("PRECOS", id)
end

function Prices.Manual(id)
    return Positive(Opt().manual[tonumber(id) or 0])
end

-------------------------------------------------------------------------------
-- Vendedor NPC: preco de compra visto na janela do vendedor
-------------------------------------------------------------------------------
function Prices.Vendor(id)
    return Positive(Opt().vendor[tonumber(id) or 0])
end

function Prices.SetVendor(id, unit)
    id, unit = tonumber(id), Positive(unit)
    if id and unit then Opt().vendor[id] = unit end
end

-- Le os precos do vendedor aberto (so itens sem estoque limitado: -1).
local function ReadMerchant()
    if not (GetMerchantNumItems and GetMerchantItemLink) then return end
    local n = GetMerchantNumItems() or 0
    for i = 1, n do
        local link = GetMerchantItemLink(i)
        local id = link and NS.ItemIDFrom(link)
        local price, qty, stock
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
            if ok and type(info) == "table" then
                price, qty, stock = info.price, info.stackCount, info.numAvailable
            end
        elseif GetMerchantItemInfo then
            local _, _, p, q, avail = GetMerchantItemInfo(i)
            price, qty, stock = p, q, avail
        end
        price, qty = Positive(price), Positive(qty) or 1
        if id and price and (stock == nil or stock == -1) then
            Prices.SetVendor(id, price / qty)
        end
    end
end
NS.On("MERCHANT_SHOW", function() NS.After(0.3, ReadMerchant) end)

-------------------------------------------------------------------------------
-- Consulta
-------------------------------------------------------------------------------
local function Resolve(id, toBuy)
    id = tonumber(id)
    if not id then return nil end
    local opt = Opt()
    local price, source, age

    local manual = Positive(opt.manual[id])
    local ownP, ownAge = Own(id)
    if manual then
        price, source, age = manual, "manual", 0
    elseif ownP and ownAge < (opt.freshHours or 24) then
        price, source, age = ownP, "scan", ownAge
    else
        local info = MercadorInfo(id)
        if info then
            local p
            if toBuy then
                p = Positive(info.minBuyout) or Positive(info.reference) or Positive(info.median)
            else
                p = Positive(info.reference) or Positive(info.median) or Positive(info.minBuyout)
            end
            if p then price, source, age = p, "mercador", MercadorAge(info) end
        end
        if not price then
            local p, a = AuctionatorPrice(id)
            if p then price, source, age = p, "auctionator", a end
        end
        if not price and ownP then
            price, source, age = ownP, "antigo", ownAge
        end
    end

    local vendor = Positive(opt.vendor[id])
    if vendor and (not price or vendor <= price) then
        price, source, age = vendor, "vendedor", 0
    end
    if not price then return nil end
    return price, source, age
end

-- Quanto da pra vender: preco, fonte, idade em horas (ou nil)
function Prices.Get(id)
    return Resolve(id, false)
end

-- Quanto custa comprar agora: preco, fonte, idade em horas (ou nil)
function Prices.Buy(id)
    return Resolve(id, true)
end

-- Tudo que se sabe do item: { price, source, age, salesPerDay, quantity, stockDays }
function Prices.Info(id)
    local price, source, age = Resolve(id, false)
    if not price then return nil end
    local out = { price = price, source = source, age = age }
    local info = MercadorInfo(tonumber(id))
    if info then
        out.salesPerDay = tonumber(info.salesPerDay)
        out.quantity = tonumber(info.quantity)
        out.stockDays = tonumber(info.stockDays)
    end
    return out
end

local SOURCE_LABEL = {
    manual = "seu preço", scan = "sua leitura da AH", mercador = "Mercador",
    auctionator = "Auctionator", antigo = "leitura antiga", vendedor = "vendedor",
}

function Prices.SourceLabel(source)
    return NS.T(SOURCE_LABEL[source] or "?")
end

-- "Mercador, há 6 h"
function Prices.Describe(source, age)
    local label = Prices.SourceLabel(source)
    if type(age) ~= "number" or source == "manual" or source == "vendedor" then return label end
    if age < 1 then return NS.T("%s, agora há pouco", label) end
    if age < 48 then return NS.T("%s, há %d h", label, floor(age + 0.5)) end
    return NS.T("%s, há %d dias", label, floor(age / 24 + 0.5))
end

-- Linhas pra tela: de onde vem o preco e a idade do dado.
function Prices.Status()
    local lines, opt = {}, Opt()
    local m = Market()
    if m and opt.useMercador then
        local h
        if type(m.AgeHours) == "function" then
            local ok, v = pcall(m.AgeHours)
            if ok and type(v) == "number" then h = v end
        end
        lines[#lines + 1] = { source = "mercador", age = h, stale = (h or 0) > 48,
            text = h and Prices.Describe("mercador", h) or Prices.SourceLabel("mercador") }
    elseif opt.useMercador then
        lines[#lines + 1] = { source = "mercador", missing = true, text = NS.T("Mercador não está ligado") }
    end
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if api and opt.useAuctionator then
        lines[#lines + 1] = { source = "auctionator", text = Prices.SourceLabel("auctionator") }
    end
    local n = 0
    for _ in pairs(opt.own) do n = n + 1 end
    lines[#lines + 1] = { source = "scan", count = n, text = NS.T("%d preços lidos por você", n) }
    return lines
end

-- Apaga leituras proprias com mais de N dias (padrao 30).
function Prices.Prune(days)
    local limit = NS.Now() - (days or 30) * 86400
    local own, removed = Opt().own, 0
    for id, e in pairs(own) do
        if type(e) ~= "table" or (tonumber(e.t) or 0) < limit then
            own[id] = nil
            removed = removed + 1
        end
    end
    return removed
end
NS.OnLogin(function() Prices.Prune(30) end)

NS.Locale.Add({
    ["seu preço"] = "your price",
    ["sua leitura da AH"] = "your AH reading",
    ["leitura antiga"] = "old reading",
    ["vendedor"] = "vendor",
    ["%s, agora há pouco"] = "%s, just now",
    ["%s, há %d h"] = "%s, %d h ago",
    ["%s, há %d dias"] = "%s, %d days ago",
    ["Mercador não está ligado"] = "Mercador is not enabled",
    ["%d preços lidos por você"] = "%d prices read by you",
})
