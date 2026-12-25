-- Encantador - destaque da troca: o cliente pos o item no espaco de baixo e um
-- quadro aceso aparece no meio da tela, com o item dele e os encantamentos que
-- ele pediu. Um clique no encantamento encanta (Apply.OnTrade, dentro do clique).
--
-- Sem botao seguro: aparece, some e anda em combate. Lugar (arraste), tamanho,
-- brilho, som e quantos botoes sao do jogador (Opcoes > Troca).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Spot = {}
NS.UI.TradeSpot = Spot

local type, ipairs, tostring, tonumber = type, ipairs, tostring, tonumber
local max, min, floor, sin = math.max, math.min, math.floor, math.sin

local WIDTH, ROW = 340, 50

local f, rows = nil, {}
local shownStamp, closedStamp, rang = nil, nil, nil
local picked = nil            -- encantamento que o jogador escolheu para esta troca (lista de Encantos)
local others = false          -- o jogador pediu a barra completa ao lado da troca (vale ate a troca fechar)

local function DB() return NS.DB().trade end
local function Table(v) return type(v) == "table" and v or {} end
local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
end

local function StateText(e)
    if e.cast then return NS.T("encantado nesta troca"), "green" end
    if e.state == "pronto" then return NS.T("Clique para encantar"), "green" end
    if e.state == "desligado" then return NS.T("desligado nos seus limites"), "grey" end
    local names = {}
    for i, m in ipairs(Table(e.missing)) do
        if i <= 4 then names[#names + 1] = (m.need - m.have) .. "x " .. tostring(Do("Mats", "Name", m.id) or m.id) end
    end
    local what = table.concat(names, ", ") .. (#Table(e.missing) > 4 and "..." or "")
    if e.state == "falta_cliente" then return NS.T("falta do cliente: %s", what), "red" end
    return e.tip and tostring(e.tip) or NS.T("falta na sua bolsa: %s", what), e.tip and "accent" or "red"
end

local function Row(i)
    local row = rows[i]
    if row then return row end
    local Kit = NS.Kit
    row = CreateFrame("Button", nil, f.body)
    row._kitButton = true
    row:SetHeight(ROW)
    row.back = Kit.Fill(row, "card", 0.7, "BACKGROUND", 1)
    row.back:SetAllPoints()
    row.edge = Kit.Edges(row, "edge", 0.6, 1, "ARTWORK", 1)
    row.glow = Kit.Fill(row, { 1, 0.85, 0.55 }, 0.14, "ARTWORK")
    row.glow:SetAllPoints()
    row.glow:SetBlendMode("ADD")
    row.glow:Hide()
    row.icon = Kit.EnchantIcon(row, 32)
    row.icon:SetPoint("LEFT", 8, 0)
    row.name = Kit.Text(row, 14, "text")
    row.name:SetPoint("TOPLEFT", 50, -6)
    row.state = Kit.Text(row, 12, "dim"):Wrap()      -- a linha do que falta quebra em vez de cortar
    row.state:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.side = Kit.Text(row, 11, "gold", "RIGHT")
    row.side:SetPoint("TOPRIGHT", -8, -7)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnEnter", NS.Wrap(function(self) self.glow:Show() end))
    row:SetScript("OnLeave", NS.Wrap(function(self) self.glow:Hide() end))
    row:SetScript("OnClick", NS.Wrap(function(self)
        if not self.entry then return end
        Do("Apply", "OnTrade", self.entry.id)       -- o motivo de nao lancar o Apply ja diz no chat
        Spot.Refresh()
    end))
    f:AddHandle(row)                                -- arrastar por cima de uma linha tambem move
    rows[i] = row
    return row
end

local function Build()
    local Kit = NS.Kit
    f = Kit.Float("TradeSpot", WIDTH, 120, { point = { "CENTER", 0, 110 }, strata = "HIGH" })
    f.neon = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    f.neon:SetTexture(Kit.ART .. "Neon")
    f.neon:SetPoint("TOPLEFT", -34, 34)
    f.neon:SetPoint("BOTTOMRIGHT", 34, -34)
    f.item = Kit.ItemIcon(f.body, 34)
    f.item:SetPoint("TOPLEFT")
    f.name = Kit.Text(f.body, 14, "gold")
    f.name:SetPoint("TOPLEFT", 42, -1)
    f.who = Kit.Text(f.body, 12, "text")
    f.who:SetPoint("TOPLEFT", 42, -20)
    f.close = Kit.IconButton(f.body, "close", 18, "Fechar até o item mudar", function()
        closedStamp = shownStamp
        f:Close()
        Do("UI", "TradeBarRefresh")                  -- fechou o destaque: a barra ao lado volta
    end)
    f.close:SetPoint("TOPRIGHT")
    f.note = Kit.Text(f.body, 11, "amber")
    -- rodape: o que antes ficava repetido na barra e no painel da troca
    f.foot = Kit.Flow(f.body, WIDTH - 24, 8)
    f.tell = f.foot:Add(Kit.Button(f.foot, "Avisar o que falta", nil, 22, function() Do("Trade", "Announce") end,
        "Manda para ele o que ainda falta do pedido inteiro"))
    f.more = f.foot:Add(Kit.Button(f.foot, "Outros", nil, 22, function()
        others = not others
        Spot.Refresh()
    end, "Mostra ou esconde a barra ao lado da troca, com todos os encantamentos e a busca", "quiet"))
    f.mine = f.foot:Add(Kit.Check(f.foot, "usar meus materiais", function() return DB().useMine end, function(v)
        DB().useMine = v
        NS.Emit("OPCAO", "trade", "useMine")
    end))
    f.mine:SetTip("Encantar com material meu", "O que sair das suas bolsas é anotado como custo.")
    local t = 0
    f:SetScript("OnUpdate", NS.Wrap(function(self, elapsed)
        t = t + (tonumber(elapsed) or 0)
        self.neon:SetAlpha(DB().spotGlow and (0.55 + 0.35 * sin(t * 3.2)) or 0)
    end))
end

-- o que mostrar agora: { estado, linhas } ou nil
local function Want()
    local o = DB()
    if not o.spot then return nil end
    local s = Table(Do("Trade", "State"))
    if not (s.open or s.fake) or type(s.slot7) ~= "table" or s.slot7.state ~= "ok" or not (s.slot7.link or s.slot7.name) then return nil end
    -- primeiro o que o jogador escolheu: na lista de Encantos da troca ou na pagina Encantar
    local out, seen, chosen = {}, {}, false
    for _, id in ipairs({ picked or false, (Do("Apply", "Selection")) or false }) do
        if id and not seen[id] and Do("Trade", "Fits", id) then
            local e = Do("Trade", "Entry", id)
            if type(e) == "table" then
                e.chosen = true
                seen[id], chosen = true, true
                out[#out + 1] = e
            end
        end
    end
    local list, asked = {}, false
    for _, e in ipairs(Table(Do("Trade", "Enchants"))) do
        if e.group == "pedido" then asked = true end
        list[#list + 1] = e
    end
    if #out == 0 and (#list == 0 or (o.spotOnlyAsked and not asked)) then return nil end
    -- depois os pedidos, se ele pediu; sem pedido nem escolha, os primeiros que servem
    local cap = max(1, min(6, floor(tonumber(o.spotCount) or 3)))
    for _, e in ipairs(list) do
        if #out < cap and not seen[e.id] and (e.group == "pedido" or not (asked or chosen)) then out[#out + 1] = e end
    end
    return s, out
end

function Spot.Refresh()
    local s, list = Want()
    if not s or (closedStamp ~= nil and closedStamp == s.slot7.stamp) then
        local was = f and f:IsShown()
        if was then f:Close() end
        if not s then shownStamp, closedStamp, others, picked = nil, nil, false, nil end
        if was then Do("UI", "TradeBarRefresh") end      -- a barra volta quando o destaque sai
        return false
    end
    if not f and not NS.Safe(Build) then
        f = nil
        return false
    end
    local Kit = NS.Kit
    local o, seven = DB(), s.slot7
    f:SetScale(Kit.UIScale() * max(0.6, min(1.8, tonumber(o.spotScale) or 1)))
    local w = f.body:GetWidth() or (WIDTH - 24)
    f.item:SetItem(seven.link)
    f.name:SetText(tostring(seven.name or seven.link or ""))
    f.name:Fit(max(60, w - 42 - 24))
    f.who:SetText(s.name and NS.T("de %s", tostring(Do("People", "Display", s.name) or s.name)) or "")
    f.who:Fit(max(60, w - 42 - 24))
    local y = 46
    f.note:SetShown(seven.enchanted ~= nil)
    if seven.enchanted then
        f.note:ClearAllPoints()
        f.note:SetPoint("TOPLEFT", 0, -y)
        f.note:SetText(NS.T("já tem: %s", tostring(seven.enchanted)))
        f.note:Fit(w)
        y = y + Kit.TextHeight("Ag", 11, 400) + 4
    end
    local armed = Table(Do("Apply", "Armed"))
    for i, e in ipairs(list) do
        local row = Row(i)
        row.entry = e
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row.icon:SetEnchant(e.id, e.state ~= "pronto")
        row.name:SetText(tostring(Do("Prof", "Label", e.id) or "?"))
        row.name:SetColor((e.group == "pedido" or e.chosen) and "gold" or "text")
        row.name:Fit(max(60, w - 50 - 46))
        local text, color = StateText(e)
        if armed.kind == "troca" and armed.id == e.id and armed.text then text, color = tostring(armed.text), "red" end
        local sw = max(60, w - 58)
        row.state:SetWidth(sw)
        row.state:SetText(text)
        row.state:SetColor(color)
        local high = max(ROW, 6 + Kit.TextHeight("Ag", 14, 400) + 3 + Kit.TextHeight(text, 12, sw) + 8)
        row:SetHeight(high)
        row.side:SetText(e.want > 0 and e.done .. "/" .. e.want or e.chosen and NS.T("escolhido") or "")
        row.edge:Set(e.state == "pronto" and "green" or "edge", e.state == "pronto" and 1 or 0.5)
        row:Show()
        y = y + high + 4
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    local lacks = s.key and next(Table(Do("Trade", "Missing", s.key))) ~= nil
    f.tell:SetShown(lacks and s.name ~= nil)
    f.more.on = others
    f.more:Skin()
    f.mine:Refresh()
    f.foot:SetWidth(w)
    f.foot:Layout()
    f.foot:ClearAllPoints()
    f.foot:SetPoint("TOPLEFT", 0, -(y + 2))
    y = y + 2 + (f.foot:GetHeight() or 22) + 4
    f:SetHeight(y + 22)
    local r, g, b = Kit.EnchantColor(Do("Prof", "Get", list[1].id))
    f.neon:SetVertexColor(r, g, b)
    shownStamp = seven.stamp
    local opened = not f:IsShown()
    if opened then f:Open() end
    if opened or f.others ~= others then                -- a barra ao lado sai (ou volta) junto
        f.others = others
        Do("UI", "TradeBarRefresh")
    end
    if rang ~= seven.stamp then                     -- um toque por item posto, nunca a cada atualizacao
        rang = seven.stamp
        Do("Sound", "Play", "item")
    end
    return true
end

function Spot.Frame() return f end
-- O jogador escolheu um encantamento na lista: ele vai para o destaque, pronto para o clique.
-- false = o destaque nao esta em uso agora (quem chamou encanta do jeito antigo).
function Spot.Pick(id)
    local s = Table(Do("Trade", "State"))
    if not DB().spot or not (s.open or s.fake) or type(s.slot7) ~= "table" or s.slot7.state ~= "ok" then return false end
    if not Do("Trade", "Fits", id) then return false end
    picked, others, closedStamp = id, false, nil
    return Spot.Refresh()
end
function Spot.Picked() return picked end

-- o destaque esta na tela e cuida da troca sozinho: a barra ao lado nao repete
function Spot.Covers() return f ~= nil and f:IsShown() and not others end
function NS.UI.TradeSpotPick(id) return Spot.Pick(id) end
function NS.UI.TradeBarRefresh() if NS.UI.TradeBar and NS.UI.TradeBar.Refresh then NS.UI.TradeBar.Refresh() end end
function Spot.Reset() if f then f:ResetPosition() end end

NS.Listen("TROCA", function() Spot.Refresh() end)
for _, signal in ipairs({ "APLICAR", "BOLSAS", "PEDIDOS", "RECEITAS", "IDIOMA" }) do
    NS.Listen(signal, function() if f and f:IsShown() then NS.Debounce("tradespot", 0.1, Spot.Refresh) end end)
end
NS.Listen("OPCAO", function(_, section) if section == "trade" or section == "ui" then Spot.Refresh() end end)

NS.Locale.Add({
    ["encantado nesta troca"] = "enchanted in this trade", ["Clique para encantar"] = "Click to enchant",
    ["desligado nos seus limites"] = "switched off in your limits", ["falta do cliente: %s"] = "customer still owes: %s",
    ["falta na sua bolsa: %s"] = "missing in your bags: %s", ["Fechar até o item mudar"] = "Close until the item changes",
    ["de %s"] = "from %s", ["Outros"] = "Others", ["escolhido"] = "chosen",
    ["Mostra ou esconde a barra ao lado da troca, com todos os encantamentos e a busca"] = "Shows or hides the bar beside the trade, with every enchant and the search",
})
