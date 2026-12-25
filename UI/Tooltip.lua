-- Encantador - linhas de desencantar na dica de item do jogo.
-- Regras: docs/arq/20-desencantar.md, secao 5.
--
-- Tooltip.Lines(link, contexto) so monta o texto (testavel, nao toca na tela):
--   { { esquerda, direita, tipo }, ... }, "carregando" se o item ainda nao veio
--   contexto = { bag, slot, guid } do que se sabe da peca (ou nil)
--   tipo: titulo, material, valor, uso, aviso, bom, fraco
-- Tooltip.Install() liga na dica do jogo (uma vez; roda sozinho no login).
-- Pra outras telas:
--   Tooltip.Show(dono, { link, bag, slot, guid }, extras, ancora)  dica completa
--   Tooltip.YieldText(esperado, limite)  "75% Vision Dust 2-5 · 20% ..."
--   Tooltip.ValueSource(esperado)        "Mercador, há 6 h"
--   Tooltip.Percent(0..1), Tooltip.Decimal(n)

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Tooltip = {}
NS.UI.Tooltip = Tooltip

local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local concat = table.concat

local MIN_SAMPLES = 10          -- "seus dados" so aparece a partir daqui

-------------------------------------------------------------------------------
-- Leitura segura
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function Text(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local DEFAULT_OFF = { tipID = true, tipRange = true, tipDist = true }

local function Opt()
    local de = NS.DB().de
    return type(de) == "table" and de or {}
end

local function On(key)
    local v = Opt()[key]
    if type(v) ~= "boolean" then return not DEFAULT_OFF[key] end
    return v
end

-------------------------------------------------------------------------------
-- Numeros em texto
-------------------------------------------------------------------------------
local function Comma(s) return NS.Lang() == "en" and s or (s:gsub("%.", ",")) end

-- 2.5 -> "2,5"; 3 -> "3"
function Tooltip.Decimal(n)
    n = floor((Num(n) or 0) * 10 + 0.5) / 10
    if n == floor(n) then return string.format("%d", n) end
    return Comma(string.format("%.1f", n))
end

-- 0.75 -> "75%"; abaixo de 1%, uma casa: "0,5%"
function Tooltip.Percent(chance)
    local p = max(0, (Num(chance) or 0) * 100)
    if p >= 0.95 or p == 0 then return string.format("%d%%", floor(p + 0.5)) end
    return Comma(string.format("%.1f", max(0.1, p))) .. "%"
end
local Percent, Decimal = Tooltip.Percent, Tooltip.Decimal

local function Amount(y)
    local low, high = Num(y.min) or 0, Num(y.max) or 0
    if low == high then return string.format("%d", low) end
    return string.format("%d-%d", low, high)
end

local function IconOf(id)
    local get = C_Item and C_Item.GetItemIconByID
    local ok, icon = false, nil
    if type(get) == "function" then ok, icon = pcall(get, id) end
    if not ok or icon == nil or NS.IsSecret(icon) then return "" end
    return "|T" .. tostring(icon) .. ":14:14|t "
end

-- Materiais do mais provavel pro mais raro: "75% Vision Dust 2-5 · ..."
function Tooltip.YieldText(expected, limit)
    local yields = type(expected) == "table" and expected.yields
    if type(yields) ~= "table" then return "" end
    local sorted, parts = {}, {}
    for i, y in ipairs(yields) do sorted[i] = y end
    table.sort(sorted, function(a, b)
        if a.chance ~= b.chance then return a.chance > b.chance end
        return a.id < b.id
    end)
    for i, y in ipairs(sorted) do
        if limit and i > limit then break end
        parts[i] = Percent(y.chance) .. " " .. NS.Mats.Name(y.id) .. " " .. Amount(y)
    end
    return concat(parts, " · ")
end

-- De onde vem o valor: a fonte do material que mais pesa, com a idade do dado.
function Tooltip.ValueSource(expected)
    if type(expected) ~= "table" or type(expected.yields) ~= "table" then return nil end
    local best, source
    for _, y in ipairs(expected.yields) do
        local part = y.price and y.chance * y.avg * y.price
        if part and (not best or part > best) then best, source = part, y.source end
    end
    if not source then return nil end
    return NS.Prices.SourceText(source, expected.age)
end

-------------------------------------------------------------------------------
-- O que se sabe daquela peca nas bolsas
-------------------------------------------------------------------------------
local function Fits(entry, context)
    if type(entry) ~= "table" then return false end
    local guid = Text(context.guid)
    if guid and entry.guid then return entry.guid == guid end
    local bag, slot = Num(context.bag), Num(context.slot)
    return bag ~= nil and slot ~= nil and entry.bag == bag and entry.slot == slot
end

local function Each(name, fn)
    local get = NS.Queue and NS.Queue[name]
    if type(get) ~= "function" then return end
    local ok, rows = NS.Safe(get)
    for _, row in ipairs(ok and type(rows) == "table" and rows or {}) do
        if fn(row) then return row end
    end
end

-- -> motivo de estar fora da fila (texto), custo da compra, presa a alma
local function Piece(link, context)
    if not Text(context.guid) and not Num(context.bag) then return nil end
    -- o que esta no espaco pode ja nao ser o que a fila leu
    local function Same(row) return Fits(row.entry, context) and (type(link) ~= "string" or row.entry.link == link) end
    local item = Each("List", Same)
    if item then return nil, Num(item.bought), item.entry.bound == true end
    local row = Each("Out", Same)
    if row then return Text(row.text), nil, row.entry.bound == true end
    local entry
    if Num(context.bag) and Num(context.slot) then
        entry = NS.Bags.Slot(context.bag, context.slot)
    else
        entry = NS.Bags.Find(context.guid)
    end
    return nil, nil, entry ~= nil and entry.bound == true
end

-------------------------------------------------------------------------------
-- Blocos
-------------------------------------------------------------------------------
local function Put(out, left, right, kind) out[#out + 1] = { left, right, kind } end

local function Title(out, info)
    if not On("tipTitle") then return end
    local right = {}
    if On("tipIlvl") then right[#right + 1] = NS.T("nível %d", info.ilvl) end
    if On("tipID") then right[#right + 1] = string.format("ID %d", info.id) end
    Put(out, NS.T("Desencantar"), #right > 0 and concat(right, " · ") or nil, "titulo")
end

local function PriceOf(y)
    if On("tipRange") then
        if not y.price then return NS.T("sem preço") end
        local low, high = NS.Money(y.price * y.min), NS.Money(y.price * y.max)
        return low == high and low or NS.T("%s a %s", low, high)
    elseif On("tipPrices") then
        return y.price and NS.T("%s cada", NS.Money(y.price)) or NS.T("sem preço")
    end
end

local function Expected(out, e)
    if not On("tipExpected") then return end
    for _, y in ipairs(e.yields) do
        local price = PriceOf(y)
        Put(out, IconOf(y.id) .. NS.Mats.Name(y.id) .. "  " .. Amount(y) .. "x",
            Percent(y.chance) .. (price and "  · " .. price or ""), "material")
    end
    if (e.samples or 0) >= MIN_SAMPLES then Put(out, NS.T("seus dados: %d desencantes", e.samples), nil, "fraco") end
    if e.uncertain then Put(out, NS.T("(tabela sem fonte para este nível)"), nil, "aviso") end
end

local function Value(out, e)
    if not On("tipValue") then return end
    if e.priced == 0 then
        if On("tipZero") then Put(out, NS.T("Valor esperado"), NS.T("sem preço dos materiais"), "fraco") end
        return
    end
    local source = Tooltip.ValueSource(e)
    Put(out, NS.T(e.complete and "Valor esperado (est.)" or "Valor parcial (est.)"),
        NS.Money(e.net) .. (source and " · " .. source or ""), e.complete and "valor" or "aviso")
end

local USE = { de = "desencantar", ah = "AH", vendor = "vendedor" }

-- "desencantar 1g 20s · AH 80s · vendedor 12s": o melhor vem primeiro, em verde
function Tooltip.UseText(verdict, plain)
    if type(verdict) ~= "table" or not verdict.best then return nil end
    local order, parts = { verdict.best }, {}
    for _, key in ipairs({ "de", "ah", "vendor" }) do
        if key ~= verdict.best and Num(verdict[key]) then order[#order + 1] = key end
    end
    for i, key in ipairs(order) do
        local text = NS.T(USE[key]) .. " " .. NS.Money(verdict[key])
        if key == "ah" and tostring(verdict.ahSource):find("(aprox.)", 1, true) then text = text .. " (aprox.)" end
        parts[i] = (i == 1 and not plain) and "|cff5fe07a" .. text .. "|r" or text
    end
    return concat(parts, " · ")
end

local function Verdict(out, verdict, why)
    if On("tipVerdict") then
        local text = Tooltip.UseText(verdict)
        if text then
            Put(out, NS.T("Melhor uso: %s", text), nil, "uso")
        elseif On("tipZero") then
            Put(out, NS.T("Melhor uso: %s", NS.T("sem preço")), nil, "fraco")
        end
        if why then Put(out, NS.T("Fora da fila: %s", why), nil, "aviso") end
    end
end

local function Dist(dist, times)
    local amounts, parts = {}, {}
    for q in pairs(dist) do amounts[#amounts + 1] = q end
    table.sort(amounts, function(a, b) return a > b end)
    for i, q in ipairs(amounts) do parts[i] = q .. "x " .. Percent(dist[q] / times) end
    return concat(parts, " · ")
end

local function History(out, id)
    if not On("tipReal") then return end
    local real = NS.Learn.Item(id)
    if not real then return end
    Put(out, NS.T("Seus desencantes deste item: %d", real.n), nil, "fraco")
    local total = 0
    for _, m in ipairs(real.mats) do total = total + m.times end
    for _, m in ipairs(real.mats) do
        Put(out, IconOf(m.id) .. NS.Mats.Name(m.id),
            Percent(m.times / total) .. "  · " .. NS.T("média %s", Decimal(m.qty / m.times)), "material")
        if On("tipDist") and next(m.dist) then Put(out, "      " .. Dist(m.dist, m.times), nil, "fraco") end
    end
end

local function Material(out, id)
    local price, source, age = NS.Prices.Get(id)
    if not price then price, source, age = NS.Prices.Converted(id) end
    if price then
        Put(out, NS.T("Preço de venda (est.)"), NS.Money(price) .. " · " .. NS.Prices.SourceText(source, age), "valor")
    elseif On("tipZero") then
        Put(out, NS.T("Preço de venda (est.)"), NS.T("sem preço"), "fraco")
    end
    local have = NS.Bags.Count(id) or 0
    if have > 0 or On("tipZero") then Put(out, NS.T("nas bolsas"), string.format("%d", have), "material") end
    if not On("tipSources") then return end
    local limit = min(20, max(1, floor(Num(Opt().tipMax) or 5)))
    local rows, hidden, share = NS.Learn.Sources(id, limit)
    if #rows == 0 then return end
    Put(out, NS.T("vem de"), nil, "titulo")
    for _, s in ipairs(rows) do
        Put(out, "  " .. (s.link or s.name), string.format("%dx  · ", s.times) .. Percent(s.share), "material")
    end
    if hidden > 0 then Put(out, "  " .. NS.T("e mais %d itens (%s)", hidden, Percent(share)), nil, "fraco") end
end

-- Qualquer item: quanto vale na AH (e a pilha inteira) e no vendedor.
local function Market(out, id, context, isMat, info)
    local count = 1
    local entry = Num(context.bag) and Num(context.slot) and NS.Bags.Slot(context.bag, context.slot)
        or Text(context.guid) and NS.Bags.Find(context.guid) or nil
    if entry and entry.id == id then count = max(1, Num(entry.count) or 1) end
    local function Total(price)
        if count < 2 or not On("tipStack") then return "" end
        return "  · " .. NS.T("%d por %s", count, NS.Money(price * count))
    end
    -- preso a alma (ou que prende ao pegar) nao vai pra AH
    local bind = Num(info and info.bind)
    if On("tipAh") and not isMat and bind ~= 1 and not (entry and entry.bound) then
        local price, source, age = NS.Prices.Get(id)
        if price and source ~= "vendedor" and source ~= "vendor" then
            Put(out, NS.T("Preço na AH (est.)"), NS.Money(price) .. Total(price) .. " · " .. NS.Prices.SourceText(source, age), "valor")
        elseif On("tipZero") then
            Put(out, NS.T("Preço na AH (est.)"), NS.T("sem preço"), "fraco")
        end
    end
    if On("tipVendor") then
        local price = Num((NS.Prices.Vendor(id))) or Num(info and info.vendor)
        if price and price > 0 then Put(out, NS.T("Vendedor paga"), NS.Money(price) .. Total(price), "fraco") end
    end
end

-------------------------------------------------------------------------------
-- As linhas
-------------------------------------------------------------------------------
local KEYS = {
    alt = { alt = true }, shift = { shift = true }, ctrl = { ctrl = true },
    altshift = { alt = true, shift = true }, altctrl = { alt = true, ctrl = true },
    ctrlshift = { ctrl = true, shift = true }, todas = { alt = true, ctrl = true, shift = true },
}

local function Held()
    local want = KEYS[Opt().tipKey]
    if not want then return true end
    return (not want.alt or IsAltKeyDown()) and (not want.ctrl or IsControlKeyDown()) and (not want.shift or IsShiftKeyDown())
        and true or false
end

function Tooltip.Lines(link, context)
    local out = {}
    if link == nil or NS.IsSecret(link) or not On("tip") or not Held() then return out end
    local id = NS.ItemIDFrom(link)
    if not id then return out end
    if type(context) ~= "table" or NS.IsSecret(context) then context = {} end
    if NS.Mats.Is(id) then
        Material(out, id)
        Market(out, id, context, true, NS.ItemInfo(id))
        return out
    end
    local info = NS.ItemInfo(link)
    if not info then return out, "carregando" end
    if info.bind ~= 4 and info.classID ~= 12 then Market(out, id, context, false, info) end       -- 4 e classe 12: missao
    local can, reason = NS.DE.CanDisenchant(info)
    if not can then
        if reason == "jogo_recusa" then Put(out, NS.T("não pode ser desencantado"), nil, "fraco") end
        return out
    end
    local why, bought, bound = Piece(link, context)
    if bound then
        info = NS.Copy(info)            -- a tabela do Core e compartilhada
        info.bound = true
    end
    Title(out, info)
    local e = NS.DE.Expected(info)
    if e then
        Expected(out, e)
        Value(out, e)
    end
    Verdict(out, NS.DE.Verdict(info, bought), why)
    if bought then Put(out, NS.T("comprado para desencantar por %s", NS.Money(bought)), nil, "bom") end
    History(out, info.id)
    return out
end

-------------------------------------------------------------------------------
-- Pintar na dica do jogo. Nada e escrito no quadro do jogo: as marcas ficam
-- em tabelas nossas.
-------------------------------------------------------------------------------
local COLOR = {
    titulo = { 1, 0.82, 0, 0.8, 0.8, 0.8 }, material = { 0.95, 0.95, 0.95, 0.85, 0.85, 0.85 },
    valor = { 1, 0.92, 0.74, 1, 0.92, 0.74 }, uso = { 0.9, 0.9, 0.9 }, aviso = { 1, 0.72, 0.3, 1, 0.72, 0.3 },
    bom = { 0.37, 0.88, 0.48 }, fraco = { 0.65, 0.65, 0.65, 0.65, 0.65, 0.65 },
}
local WEAK = { __mode = "k" }
local showing = setmetatable({}, WEAK)      -- [dica] = { link, contexto }
local painted = setmetatable({}, WEAK)      -- [dica] = { link, linhas que ela tinha }

local function CountLines(tooltip) return Num(tooltip:NumLines()) or 0 end

local function Already(tooltip, link)
    local mark = painted[tooltip]
    -- menos linhas que antes: o jogo refez a dica, o nosso bloco sumiu
    return mark ~= nil and mark.link == link and CountLines(tooltip) >= mark.lines
end

local function Paint(tooltip, link, context)
    if Already(tooltip, link) then return true end
    local lines, why = Tooltip.Lines(link, context)
    if #lines == 0 then return false, why end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        local c = COLOR[line[3]] or COLOR.material
        if line[2] then
            tooltip:AddDoubleLine(line[1], line[2], c[1], c[2], c[3], c[4] or c[1], c[5] or c[2], c[6] or c[3])
        else
            tooltip:AddLine(line[1], c[1], c[2], c[3], true)
        end
    end
    painted[tooltip] = { link = link, lines = CountLines(tooltip) }
    return true
end

local function Forbidden(tooltip)
    if type(tooltip) ~= "table" then return true end
    return type(tooltip.IsForbidden) == "function" and tooltip:IsForbidden() == true
end

local function Wanted(tooltip)
    if tooltip == GameTooltip then return true end
    if not On("tipAll") then return false end
    return tooltip == ItemRefTooltip or tooltip == ShoppingTooltip1 or tooltip == ShoppingTooltip2
        or tooltip == ItemRefShoppingTooltip1 or tooltip == ItemRefShoppingTooltip2
end

local function LinkOf(tooltip, data)
    local link = data and Text(data.hyperlink)
    if link then return link end
    if TooltipUtil and TooltipUtil.GetDisplayedItem then
        local ok, _, shown = pcall(TooltipUtil.GetDisplayedItem, tooltip)
        link = ok and Text(shown) or nil
    elseif type(tooltip.GetItem) == "function" then
        local ok, _, shown = pcall(tooltip.GetItem, tooltip)
        link = ok and Text(shown) or nil
    end
    return link or (data and Num(data.id)) or nil
end

-- Bolsa e espaco pelo botao dono da dica (cliente sem o guid nos dados).
local function ContextOf(tooltip, data)
    local guid = data and Text(data.guid)
    if guid then return { guid = guid } end
    if type(tooltip.GetOwner) ~= "function" then return nil end
    local owner = tooltip:GetOwner()
    if type(owner) ~= "table" or NS.IsSecret(owner) or type(owner.GetBagID) ~= "function" or type(owner.GetID) ~= "function" then return nil end
    local bag, slot = Num(owner:GetBagID()), Num(owner:GetID())
    return bag and slot and { bag = bag, slot = slot } or nil
end

-- O item ainda vinha do servidor: pinta quando chegar, se a dica for a mesma.
local function Wait(tooltip, link)
    NS.WhenItem(link, function(info)
        local now = showing[tooltip]
        if not info or not now or now.link ~= link or not tooltip:IsShown() then return end
        if Paint(tooltip, link, now.context) then tooltip:Show() end
    end)
end

local function OnItem(tooltip, data)
    if Forbidden(tooltip) or not Wanted(tooltip) then return end
    data = type(data) == "table" and not NS.IsSecret(data) and data or nil
    local link = LinkOf(tooltip, data)
    if not link then return end
    local old = showing[tooltip]
    local context = ContextOf(tooltip, data)
    showing[tooltip] = { link = link, context = context }
    Tooltip.last = showing[tooltip]
    local done, why = Paint(tooltip, link, context)
    if not done and why == "carregando" and not (old and old.link == link) then Wait(tooltip, link) end
end

-- Erro na dica apareceria a cada movimento do mouse: conta so o primeiro.
local failed = false
local function Handler(tooltip, data)
    local ok, err = pcall(OnItem, tooltip, data)
    if ok or failed then return end
    failed = tostring(err)
    NS.Safe(error, err, 0)
end

local function Clear(tooltip) showing[tooltip], painted[tooltip] = nil, nil end

local installed = false
function Tooltip.Install()
    if installed then return true end
    installed = true
    local modern = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Item ~= nil
    if modern then
        modern = pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, Handler)
    end
    for _, name in ipairs({ "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
        "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2" }) do
        local tooltip = _G[name]
        if type(tooltip) == "table" and not Forbidden(tooltip) and type(tooltip.HookScript) == "function" then
            pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", Clear)
            -- segunda porta, a mesma do Auctionator: addon de bolsa que monta a dica por
            -- fora do processador ainda passa por aqui. Already() evita pintar duas vezes.
            if name == "GameTooltip" and hooksecurefunc and type(tooltip.SetBagItem) == "function" then
                pcall(hooksecurefunc, tooltip, "SetBagItem", function(self, bag, slot)
                    local entry = NS.Bags.Slot(bag, slot)
                    if not entry or not entry.link or painted[self] then return end
                    Handler(self, { hyperlink = entry.link, guid = entry.guid })
                    if painted[self] then self:Show() end
                end)
            end
            if not modern then pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self) Handler(self) end) end
        end
    end
    return true
end

-- Apertou ou soltou a tecla escolhida com a dica na tela: refaz.
NS.On("MODIFIER_STATE_CHANGED", function()
    local now = KEYS[Opt().tipKey] and showing[GameTooltip]
    if not now or Forbidden(GameTooltip) or not GameTooltip:IsShown() then return end
    if type(GameTooltip.RefreshData) == "function" and pcall(GameTooltip.RefreshData, GameTooltip) then return end
    if Held() and Paint(GameTooltip, now.link, now.context) then GameTooltip:Show() end
end)

-------------------------------------------------------------------------------
-- Dica completa de um item numa tela do addon: a do jogo (a da propria peca,
-- se ela esta nas bolsas), as linhas de desencantar e as extras da tela.
-- what = { link, bag, slot, guid }; extras = { texto | { esquerda, direita } }
-------------------------------------------------------------------------------
function Tooltip.Show(owner, what, extras, anchor)
    if type(what) ~= "table" then return false end
    local tip, link = GameTooltip, Text(what.link) or Num(what.id)
    if not link then return false end
    tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    Clear(tip)
    local done = false
    if Num(what.bag) and Num(what.slot) then
        local entry = NS.Bags.Slot(what.bag, what.slot)
        if entry and entry.link == link then done = pcall(tip.SetBagItem, tip, what.bag, what.slot) end
    end
    if not done then done = pcall(tip.SetHyperlink, tip, type(link) == "string" and link or "item:" .. link) end
    if not done then
        tip:Hide()
        return false
    end
    -- o gancho ja pode ter pintado com o link do proprio jogo
    if not painted[tip] then NS.Safe(Paint, tip, link, what) end
    if type(extras) == "table" and #extras > 0 then
        tip:AddLine(" ")
        for _, x in ipairs(extras) do
            if type(x) == "table" then
                tip:AddDoubleLine(x[1], x[2], 0.95, 0.95, 0.95, 1, 0.92, 0.74)
            else
                tip:AddLine(x, 1, 0.92, 0.74, true)
            end
        end
    end
    tip:Show()
    return true
end

NS.OnLogin(Tooltip.Install)

-- "/enc tooltip": por que a dica nao mostrou nada no ultimo item.
NS.Slash("tooltip", function()
    NS.Print(On("tip") and "Tooltip ligado." or "Tooltip desligado em Opções > Desencantar.")
    if failed then NS.Print("Erro no tooltip: %s", failed) end
    local last = showing[GameTooltip] or Tooltip.last
    if not last then NS.Print("O jogo ainda não me avisou de nenhum item. Passe o mouse num item e repita.") return end
    local lines, why = Tooltip.Lines(last.link, last.context)
    NS.Print("Último item: %s (%d linhas%s)", tostring(last.link), #lines, why and ", " .. why or "")
end, "diz por que o tooltip não mostrou nada")

NS.Locale.Add({
    ["Desencantar"] = "Disenchant",
    ["Preço na AH (est.)"] = "AH price (est.)", ["Vendedor paga"] = "Vendor pays", ["%d por %s"] = "%d for %s",
    ["Tooltip ligado."] = "Tooltip on.", ["Tooltip desligado em Opções > Desencantar."] = "Tooltip off in Options > Disenchant.",
    ["Erro no tooltip: %s"] = "Tooltip error: %s", ["O jogo ainda não me avisou de nenhum item. Passe o mouse num item e repita."] = "The game has not told me about any item yet. Hover an item and try again.",
    ["Último item: %s (%d linhas%s)"] = "Last item: %s (%d lines%s)", ["diz por que o tooltip não mostrou nada"] = "tells why the tooltip showed nothing",
    ["nível %d"] = "level %d",
    ["sem preço"] = "no price",
    ["%s a %s"] = "%s to %s",
    ["%s cada"] = "%s each",
    ["seus dados: %d desencantes"] = "your data: %d disenchants",
    ["(tabela sem fonte para este nível)"] = "(no source for this level's table)",
    ["Valor esperado"] = "Expected value",
    ["Valor esperado (est.)"] = "Expected value (est.)",
    ["Valor parcial (est.)"] = "Partial value (est.)",
    ["sem preço dos materiais"] = "no price for the materials",
    ["desencantar"] = "disenchant",
    ["AH"] = "AH",
    ["vendedor"] = "vendor",
    ["Melhor uso: %s"] = "Best use: %s",
    ["Fora da fila: %s"] = "Not in the queue: %s",
    ["Seus desencantes deste item: %d"] = "Your disenchants of this item: %d",
    ["média %s"] = "average %s",
    ["Preço de venda (est.)"] = "Sell price (est.)",
    ["nas bolsas"] = "in your bags",
    ["vem de"] = "comes from",
    ["e mais %d itens (%s)"] = "and %d more items (%s)",
    ["não pode ser desencantado"] = "cannot be disenchanted",
    ["comprado para desencantar por %s"] = "bought to disenchant for %s",
})
