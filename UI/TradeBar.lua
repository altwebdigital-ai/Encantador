-- Encantador - barra ao lado da janela de troca (encantamentos que servem na peca
-- do quadro de baixo) e painel de materiais embaixo dela.
-- Contrato em docs/arq/60-ui.md, secao 10.
--
-- Nenhum botao seguro aqui: a barra some no meio do combate se a troca fechar. O
-- clique numa linha chama Apply.OnTrade direto (um clique de verdade basta pro
-- CraftEnchant). Os botoes de converter essencia sao seguros e moram no suporte do
-- Convert (Convert.Holder), que so se mexe fora de combate.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Bar = {}
NS.UI.TradeBar = Bar

local type, ipairs, tostring, tonumber = type, ipairs, tostring, tonumber
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local WIDTH, TALL = 190, 424            -- tamanho da janela de troca quando ela nao diz o dela
local CONVERT = 3                       -- botoes de essencia
local CONVERT_W, CONVERT_H = 210, 24

local bar, panel                        -- quadros; nil antes da primeira troca
local lastStamp, lastKey, lastOpen
local text = ""                         -- busca

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
end

local function Table(v) return type(v) == "table" and v or {} end
local function DB() return NS.DB().trade end
local function Color(key, s) return NS.Kit.Hex(key) .. s .. "|r" end
local function LineH(size) return NS.Kit.TextHeight("Ag", size, 400) end
local function FontUp() return max(1, NS.Kit.FontScale()) end

local function State()
    local s = Do("Trade", "State")
    s = Table(s)
    s.slot7 = Table(s.slot7)
    return s
end

local function Name(id)
    local r = Table(Do("Prof", "Get", id))
    local short = tostring(Do("Prof", "Short", id) or "#" .. tostring(id))
    if not r.slot or r.slot == "other" then return short end
    return tostring(Do("Vocab", "SlotLabel", r.slot) or "") .. " " .. short
end

local MESSAGE = {
    vazio = { "Peça o item no quadro de baixo da troca.", "dim" },
    nao_encantavel = { "Este item não aceita encantamento.", "red" },
    lendo = { "Lendo o item...", "dim" },
    sem_receita = { "Você não tem encantamento para esta peça.", "amber" },
}

-------------------------------------------------------------------------------
-- Uma linha = um encantamento
-------------------------------------------------------------------------------
local function Lack(e, from)
    local out = {}
    for _, m in ipairs(Table(e.missing)) do
        if m.from == from then
            out[#out + 1] = (m.need - m.have) .. "x " .. tostring(Do("Mats", "Name", m.id) or m.id)
        end
    end
    return table.concat(out, ", ")
end

-- 2a linha do botao: estado, cor
local function StateText(e)
    local armed = Do("Apply", "Armed")
    if type(armed) == "table" and armed.kind == "troca" and armed.id == e.id then
        return armed.text .. " " .. NS.T("Clique de novo."), "red"
    end
    if e.cast then return NS.T("encantado: falta fechar a troca"), "green" end
    if e.state == "pronto" then return NS.T("pronto: clique para encantar"), "green" end
    if e.state == "desligado" then return NS.T("desligado para clientes"), "grey" end
    if e.state == "falta_cliente" then return NS.T("falta %s", Lack(e, "cliente")), "red" end
    if e.tip and e.tip ~= "" then return tostring(e.tip), "amber" end
    return NS.T("na sua bolsa falta %s", Lack(e, "bolsa")), "amber"
end

local function RowHeight(e, w)
    local Kit = NS.Kit
    return 6 + Kit.TextHeight(Name(e.id), 12, w - 52) + 2 + Kit.TextHeight((StateText(e)), 11, w - 18) + 7
end

local function RowTip(row, e)
    local r = Table(Do("Prof", "Get", e.id))
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(tostring(Do("Prof", "Label", e.id) or "?"), 1, 0.82, 0, 1, true)
    local full = Do("Prof", "Full", e.id)
    if type(full) == "string" and full ~= "" then GameTooltip:AddLine(full, 1, 1, 1, true) end
    local lack = {}
    for _, m in ipairs(Table(e.missing)) do lack[m.id] = m end
    for _, m in ipairs(Table(r.reagents)) do
        local l = lack[m.id]
        local who = l and (l.from == "cliente" and NS.T("falta do cliente") or NS.T("falta na sua bolsa")) or NS.T("ok")
        GameTooltip:AddDoubleLine((l and l.have or m.count) .. "/" .. m.count .. "  " .. tostring(Do("Mats", "Name", m.id) or m.id), who,
            1, 1, 1, l and 1 or 0.5, l and 0.6 or 0.9, l and 0.5 or 0.55)
    end
    if e.tip then GameTooltip:AddLine(tostring(e.tip), 1, 0.8, 0.36, true) end
    local now = State().slot7.enchanted
    if now then GameTooltip:AddLine(NS.T("O item já tem: %s", tostring(now)), 1, 0.6, 0.5, true) end
    GameTooltip:AddLine(NS.T(e.state == "falta_cliente" and "Clique: avisa o cliente do que falta" or "Clique: encanta o item dele"), 0.6, 0.85, 0.6, true)
    GameTooltip:AddLine(NS.T(e.want > 0 and "Direito: tira do pedido dele" or "Direito: põe no pedido dele"), 0.6, 0.85, 0.6, true)
    GameTooltip:Show()
end

local function MakeRow(row)
    local Kit = NS.Kit
    row.edge = Kit.Edges(row, "green", 1, 1, "ARTWORK", 1)
    row.back = Kit.Fill(row, "card", 0.55, "BACKGROUND", 1)
    row.back:SetPoint("TOPLEFT", 1, -1)
    row.back:SetPoint("BOTTOMRIGHT", -1, 1)
    row.name = Kit.Text(row, 12, "text"):Wrap()
    row.name:SetPoint("TOPLEFT", 9, -6)
    row.state = Kit.Text(row, 11, "dim"):Wrap()
    row.side = Kit.Text(row, 11, "gold", "RIGHT")
    row.side:SetPoint("TOPRIGHT", -8, -6)
    row.coin = row:CreateTexture(nil, "OVERLAY")
    row.coin:SetSize(12, 12)
end

local function DrawRow(row, e)
    local Kit = NS.Kit
    local w, label = row:GetWidth(), Name(e.id)
    row.name:SetWidth(w - 52)
    row.name:SetText(label)
    row.name:SetColor(e.state == "desligado" and "grey" or e.group == "pedido" and "gold" or "text")
    local h = Kit.TextHeight(label, 12, w - 52)
    local state, color = StateText(e)
    row.state:ClearAllPoints()
    row.state:SetPoint("TOPLEFT", 9, -(6 + h + 2))
    row.state:SetWidth(w - 18)
    row.state:SetText(state)
    row.state:SetColor(color)
    row.edge:Set(e.state == "pronto" and "green" or "edge", e.state == "pronto" and 1 or 0.45)
    -- pedido: feitos/quantos; senao, quantas vezes o material preso alcanca
    local side = e.want > 0 and e.done .. "/" .. e.want or e.bopLeft and e.bopLeft > 0 and NS.T("%d usos", e.bopLeft) or ""
    row.side:SetText(side)
    row.side:Fit(44)
    row.coin:SetShown(e.high == true)
    if e.high then
        Kit.SetIcon(row.coin, "coin", "amber")
        row.coin:ClearAllPoints()
        row.coin:SetPoint("TOPRIGHT", -8 - (side ~= "" and row.side:GetWidth() + 3 or 0), -7)
    end
end

-------------------------------------------------------------------------------
-- Barra
-------------------------------------------------------------------------------
local function BuildBar()
    local Kit = NS.Kit
    bar = Kit.Panel(UIParent, WIDTH, TALL, { small = true })
    bar:Hide()
    bar._path = "TradeBar"
    bar:SetFrameStrata("HIGH")                  -- por cima da lista de missoes: senao o texto dela atravessa
    bar:SetToplevel(true)
    local head = CreateFrame("Button", nil, bar.body)
    head._kitButton = true
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(22)
    head.text = Kit.Text(head, 13, "gold")
    head.text:SetPoint("LEFT")
    head.text:SetPoint("RIGHT", -24, 0)
    head.text:Shrink(0.8)
    local function Toggle()
        DB().folded = not DB().folded
        NS.Emit("OPCAO", "trade", "folded")
        Bar.Refresh()
    end
    head:SetScript("OnClick", NS.Wrap(Toggle))
    Kit.Tooltip(head, "Encantamentos desta troca", "Clique para dobrar ou abrir.")
    bar.fold = Kit.IconButton(head, "minus", 18, "Dobrar ou abrir", Toggle)
    bar.fold:SetPoint("RIGHT")
    bar.head = head

    local top = CreateFrame("Frame", nil, bar.body)
    top:SetPoint("TOPLEFT", 0, -26)
    top:SetPoint("TOPRIGHT", 0, -26)
    top:SetHeight(60)
    local stack = Kit.Stack(top, 5)
    bar.top, bar.stack = top, stack
    local item = CreateFrame("Frame", nil, top)
    item:SetHeight(28)
    item.icon = Kit.ItemIcon(item, 26)
    item.icon:SetPoint("LEFT", 0, 0)
    item.name = Kit.Text(item, 12, "text")
    item.name:SetPoint("TOPLEFT", 32, 0)
    item.now = Kit.Text(item, 11, "amber")
    bar.item = stack:Add(item, nil, 0, true)
    bar.message = stack:Add(Kit.Text(top, 12, "dim"):Wrap())
    bar.search = stack:Add(Kit.EditBox(top, 120, 24, { placeholder = "Procurar", maxLetters = 60, onChange = function(t, user)
        if not user or t == text then return end
        text = t
        NS.Debounce("tradebar.search", 0.15, Bar.Refresh)
    end }), nil, 0, true)
    Kit.Tooltip(bar.search, "Procurar", "Nome ou efeito. Mostra todos os que servem, não só os primeiros.")

    local area = CreateFrame("Frame", nil, bar.body)
    area:SetPoint("BOTTOMRIGHT")
    area:SetPoint("TOPLEFT", 0, -90)
    bar.area = area
    bar.list = Kit.List(area, {
        columns = { { key = "void", flex = true } }, rowHeight = RowHeight, makeRow = MakeRow, draw = DrawRow,
        empty = "Nenhum encantamento serve aqui.",
        onEnter = function(e, row)
            bar.hot = e
            -- no quadro seguinte: o Kit fecha a dica da linha ao conferir texto cortado
            NS.After(0, function() if bar.hot == e and row:IsVisible() then RowTip(row, e) end end)
        end,
        onLeave = function() bar.hot = nil end,
        onClick = function(e, button)
            if button == "RightButton" then
                Do("Trade", "Toggle", e.id)
            elseif not Do("UI", "TradeSpotPick", e.id) then    -- com o destaque ligado, a escolha vai para o meio da tela
                Do("Apply", "OnTrade", e.id)
            end
            Bar.Refresh()
        end,
    })
    bar.list:SetAllPoints()
    stack.onHeight = function(h)
        top:SetHeight(max(1, h))
        area:SetPoint("TOPLEFT", 0, -(26 + h + 6))
    end
end

local function RefreshBar(s)
    local Kit = NS.Kit
    local list = Table(Do("Trade", "Enchants", strtrim(text) ~= "" and text or nil))
    bar.head.text:SetText(NS.T("Encantos") .. " " .. #list)
    bar.head:SetHeight(max(22, LineH(13) + 2))
    local folded = DB().folded == true
    bar.fold:SetIcon(folded and "plus" or "minus")
    bar.top:SetShown(not folded)
    bar.area:SetShown(not folded)
    local frame = _G.TradeFrame
    local tall = type(frame) == "table" and frame.GetHeight and frame:GetHeight() or 0
    bar:SetWidth(floor(WIDTH * min(1.35, FontUp())))
    bar:SetHeight(folded and bar.head:GetHeight() + 22 or max(300, tall > 100 and tall or TALL))
    if folded then return end

    local seven = s.slot7
    bar.item:SetShown(seven.link ~= nil or seven.name ~= nil)
    if bar.item:IsShown() then
        local w = max(20, bar:GetWidth() - 24 - 34)
        bar.item.icon:SetItem(seven.link)
        bar.item.name:SetText(tostring(seven.name or "?"))
        bar.item.name:Fit(w)
        bar.item.now:SetPoint("TOPLEFT", 32, -(LineH(12) + 1))
        bar.item.now:SetText(seven.enchanted and NS.T("já tem: %s", tostring(seven.enchanted)) or "")
        bar.item.now:Fit(w)
        bar.item:SetHeight(max(28, LineH(12) + LineH(11) + 2))
    end
    local say = MESSAGE[seven.state or ""]
    bar.message:SetShown(say ~= nil)
    if say then
        bar.message:SetWidth(bar:GetWidth() - 24)
        bar.message:SetText(say[1])
        bar.message:SetColor(say[2])
    end
    bar.stack:Layout()
    local useless = seven.state == "nao_encantavel" or seven.state == "sem_receita"
    bar.list:SetEmpty(useless and "" or "Nenhum encantamento serve aqui.")
    bar.list:SetItems(useless and {} or list)
end

-------------------------------------------------------------------------------
-- Painel de materiais
-------------------------------------------------------------------------------
local function BuildPanel()
    local Kit = NS.Kit
    panel = Kit.Panel(UIParent, 520, 120, { small = true })
    panel:Hide()
    panel._path = "TradePanel"
    panel:SetFrameStrata("HIGH")
    local stack = Kit.Stack(panel.body, 6)
    panel.stack = stack
    panel.who = stack:Add(Kit.Link(panel.body, "", function()
        local s = State()
        if s.key then Do("Orders", "Select", s.key) end
    end, "Escolhe este cliente na página Pedidos"))
    panel.who.label:SetFontSize(14)
    panel.mats = stack:Add(Kit.Text(panel.body, 12, "text"):Wrap())
    panel.extra = stack:Add(Kit.Text(panel.body, 12, "accent"):Wrap())
    local flow = Kit.Flow(panel.body, 300, 10)
    flow:HookScript("OnSizeChanged", NS.Wrap(function() stack:Layout() end))
    panel.tell = flow:Add(Kit.Button(flow, "Avisar o que falta", nil, 24, function() Do("Trade", "Announce") end))
    panel.tell:SetTip("Manda para ele o que ainda falta do pedido inteiro", "Já conta o que ele pôs na troca.")
    panel.mine = flow:Add(Kit.Check(flow, "usar meus materiais", function() return DB().useMine end, function(v)
        DB().useMine = v
        NS.Emit("OPCAO", "trade", "useMine")
        Bar.Refresh()
    end))
    panel.mine:SetTip("Encantar com material meu", "O que sair das suas bolsas é anotado como custo.")
    panel.expense = flow:Add(Kit.Check(flow, "despesa", function() return DB().expense end, function(v)
        DB().expense = v
        NS.Emit("OPCAO", "trade", "expense")
        Bar.SetExpense()
        Bar.Refresh()
    end))
    panel.expense:SetTip("Anotar uma despesa junto com esta troca", "Entra no caixa só se a troca terminar.")
    panel.cost = flow:Add(Kit.EditBox(flow, 84, 24, { money = true, placeholder = "1g 50s", onChange = function() Bar.SetExpense() end }))
    panel.flow = stack:Add(flow, 8, 0, true)
    stack.onHeight = function(h) panel:SetHeight(h + 24) end
end

-- O que esta na caixa vai pra troca; texto que nao se le fica vermelho e nao vale.
function Bar.SetExpense()
    if not panel or not panel.cost then return end
    local raw = panel.cost:GetText() or ""
    local copper = raw ~= "" and Do("Trade", "Expense", raw) or nil
    if raw ~= "" and not copper then panel.cost:SetBox("input", 0.96, "red", 1) end
    Do("Trade", "SetExpense", DB().expense and copper or nil)
end

local function MatsText(s)
    local mats = s.key and Do("Orders", "Mats", s.key)
    local left = {}
    for _, m in ipairs(Table(s.key and Do("Trade", "Missing", s.key))) do left[m.id] = m.missing end
    local out = {}
    for _, m in ipairs(Table(Table(mats).list)) do
        local missing = left[m.id] or 0
        out[#out + 1] = Color(missing > 0 and "red" or "green", (m.need - missing) .. "/" .. m.need) .. " "
            .. tostring(Do("Mats", "Name", m.id) or m.id)
    end
    for _, m in ipairs(Table(Table(mats).extras)) do
        out[#out + 1] = Color("amber", NS.T("sobra %d", m.count)) .. " " .. tostring(Do("Mats", "Name", m.id) or m.id)
    end
    return table.concat(out, "  ·  "), next(left) ~= nil
end

local function RefreshPanel(s)
    local frame = _G.TradeFrame
    local wide = type(frame) == "table" and frame.GetWidth and frame:GetWidth() or 0
    local w = (wide > 100 and wide or 336) + bar:GetWidth() + 2
    panel:SetWidth(w)
    local inner = w - 24
    local order = Table(s.order)
    panel.who:SetLabel(s.name and tostring(Do("People", "Display", s.name) or s.name) or "Não li o nome dele")
    panel.who:SetHeight(max(18, LineH(14) + 3))
    panel.who:SetEnabled(s.key ~= nil and Do("Orders", "Get", s.key) ~= nil)
    local mats, lacks = MatsText(s)
    panel.mats:SetWidth(inner)
    panel.mats:SetText(mats ~= "" and mats or NS.T("Nada no pedido dele. Botão direito num encantamento põe no pedido."))
    panel.mats:SetColor(mats ~= "" and "text" or "dim")
    local extra = {}
    for _, c in ipairs(Table(order.custom)) do
        if not c.done then extra[#extra + 1] = "\"" .. tostring(c.text) .. "\"" end
    end
    panel.extra:SetShown(#extra > 0)
    panel.extra:SetWidth(inner)
    panel.extra:SetText(NS.T("Pedido extra: %s", table.concat(extra, ", ")))
    panel.tell:SetEnabled(lacks and s.name ~= nil)
    panel.mine:Refresh()
    panel.expense:Refresh()
    panel.cost:SetShown(DB().expense == true)
    panel.flow:Layout()
    panel.stack:Layout()
end

-------------------------------------------------------------------------------
-- Botoes de essencia, no suporte do Convert (seguro: so fora de combate)
-------------------------------------------------------------------------------
local skins = {}
local FIRST = 10             -- os botoes 1 a 10 sao da tela Converter

local function ConvertLabel(e)
    if e.take > e.give then return NS.T("%d menores viram %d maior", e.take, e.give) end
    return NS.T("%d maior vira %d menores", e.take, e.give)
end

local function RefreshConvert(shown)
    if NS.InCombat() or not (NS.Convert and NS.Convert.Holder) then return end
    local rows = shown and Table(Do("Convert", "List", "troca")) or {}
    local n = min(CONVERT, #rows)
    if n == 0 and #skins == 0 then return end
    local holder = Do("Convert", "Holder")
    if type(holder) ~= "table" then return end
    for i = 1, max(n, #skins) do
        local e, b = i <= n and rows[i] or nil, Do("Convert", "Button", FIRST + i)
        if b and not skins[i] then
            local skin = NS.Kit.Button(holder, "", CONVERT_W, CONVERT_H)
            skin:SetPoint("TOPLEFT", 0, -(i - 1) * (CONVERT_H + 4))
            skin:EnableMouse(false)
            b:SetSize(CONVERT_W, CONVERT_H)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * (CONVERT_H + 4))
            b:SetFrameLevel(skin:GetFrameLevel() + 2)
            NS.Kit.Tooltip(b, function() return skin.entry and tostring(Do("Mats", "Name", skin.entry.id)) end,
                function() return skin.entry and { skin.entry.hint, "Clique para converter." } end)
            b:HookScript("OnEnter", function() skin.hot = true skin:Skin() end)
            b:HookScript("OnLeave", function() skin.hot = false skin:Skin() end)
            skins[i] = skin
        end
        if skins[i] then
            skins[i].entry = e
            skins[i]:SetShown(e ~= nil)
            if e then skins[i]:SetLabel(ConvertLabel(e)) end
        end
        Do("Convert", "Assign", FIRST + i, e and e.id or nil)
    end
    if n > 0 then
        holder:SetSize(CONVERT_W, n * (CONVERT_H + 4))
        Do("Convert", "Place", panel:IsShown() and panel or bar, 0, -4)
    else
        Do("Convert", "Place", nil)
    end
end

-------------------------------------------------------------------------------
-- Mostrar, esconder, lugar
-------------------------------------------------------------------------------
local function Wanted(s)
    -- com o destaque no meio da tela, a barra e o painel nao repetem a mesma coisa
    local spot = NS.UI.TradeSpot
    if spot and spot.Covers and spot.Covers() then return false end
    if s.fake then return true end
    if not s.open or not DB().bar then return false end
    return DB().whenOff == true or Do("Chat", "Working") == true
end

local function Place(s)
    local frame = _G.TradeFrame
    -- vale mesmo antes de o jogo mostrar a janela dele: a ancora acompanha
    local there = not s.fake and type(frame) == "table" and frame.GetEffectiveScale ~= nil
    local mine = there and frame:GetEffectiveScale() or 1
    local base = UIParent:GetEffectiveScale() or 1
    if NS.IsSecret(mine) or type(mine) ~= "number" or mine <= 0 or base <= 0 then mine, base = 1, 1 end
    local scale = there and mine / base or 1
    if bar.placed == there and bar.scaled == scale then return end
    bar.placed, bar.scaled = there, scale
    for _, f in ipairs({ bar, panel }) do
        f:SetScale(scale)
        f:ClearAllPoints()
    end
    if there then
        bar:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, 0)
        panel:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -2)
    else
        bar:SetPoint("TOPLEFT", UIParent, "CENTER", 100, 220)
        panel:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -2)
    end
end

function Bar.IsShown() return bar ~= nil and bar:IsShown() end

function Bar.Refresh()
    local s = State()
    local want = Wanted(s)
    -- em combate nao abre; a que ja estava aberta fica ate a troca fechar
    if want and not Bar.IsShown() and NS.InCombat() then
        NS.AfterCombat(Bar.Refresh)
        return
    end
    if not want then
        if bar then
            bar:Hide()
            panel:Hide()
            RefreshConvert(false)
        end
        return
    end
    if not bar then
        BuildBar()
        BuildPanel()
    end
    if s.key ~= lastKey or not bar:IsShown() then
        lastKey, text = s.key, ""
        bar.search:SetValue(nil)
        panel.cost:SetValue(nil)
    end
    Place(s)
    bar:Show()
    panel:SetShown(DB().panel == true)
    NS.Safe(RefreshBar, s)
    if panel:IsShown() then NS.Safe(RefreshPanel, s) end
    NS.Safe(RefreshConvert, true)
end

function Bar.Frames() return bar, panel end

local function Later() NS.Kit.Queue(Bar.Refresh) end

NS.Listen("TROCA", function(_, s)
    s = Table(s)
    local open, stamp = s.open == true or s.fake ~= nil, Table(s.slot7).stamp
    if open ~= lastOpen then
        lastOpen = open
        Bar.Refresh()
    else
        Later()
    end
    -- peca nova no quadro 7: o nome e o encantamento dela chegam um pouco depois
    if stamp ~= lastStamp then
        lastStamp = stamp
        NS.Debounce("tradebar.item", 0.3, function() if Bar.IsShown() then Bar.Refresh() end end)
    end
end)
for _, signal in ipairs({ "BOLSAS", "PEDIDOS", "RECEITAS", "APLICAR", "CONVERTEU", "TRABALHO", "TEMA", "IDIOMA" }) do
    NS.Listen(signal, function() if lastOpen then Later() end end)
end
NS.Listen("OPCAO", function(_, section) if lastOpen and (section == "trade" or section == "ui") then Later() end end)

NS.Locale.Add({
    ["Peça o item no quadro de baixo da troca."] = "Ask for the item in the bottom slot of the trade.",
    ["Este item não aceita encantamento."] = "This item cannot be enchanted.", ["Lendo o item..."] = "Reading the item...",
    ["Você não tem encantamento para esta peça."] = "You have no enchant for this item.", ["Clique de novo."] = "Click again.",
    ["encantado: falta fechar a troca"] = "enchanted: finish the trade", ["pronto: clique para encantar"] = "ready: click to enchant",
    ["desligado para clientes"] = "turned off for customers", ["falta %s"] = "missing %s", ["na sua bolsa falta %s"] = "your bags are missing %s",
    ["falta do cliente"] = "missing from the customer", ["falta na sua bolsa"] = "missing in your bags", ["ok"] = "ok",
    ["O item já tem: %s"] = "The item already has: %s", ["Clique: avisa o cliente do que falta"] = "Click: tells the customer what is missing",
    ["Clique: encanta o item dele"] = "Click: enchants their item", ["Direito: tira do pedido dele"] = "Right-click: removes it from their order",
    ["Direito: põe no pedido dele"] = "Right-click: adds it to their order", ["%d usos"] = "%d uses",
    ["Encantamentos desta troca"] = "Enchants for this trade", ["Clique para dobrar ou abrir."] = "Click to fold or unfold.", ["Dobrar ou abrir"] = "Fold or unfold",
    ["Procurar"] = "Search", ["Nome ou efeito. Mostra todos os que servem, não só os primeiros."] = "Name or effect. Shows every one that fits, not just the first ones.",
    ["Nenhum encantamento serve aqui."] = "No enchant fits here.", ["Encantos"] = "Enchants", ["já tem: %s"] = "has: %s",
    ["Escolhe este cliente na página Pedidos"] = "Selects this customer on the Orders page", ["Avisar o que falta"] = "Say what is missing",
    ["Manda para ele o que ainda falta do pedido inteiro"] = "Sends them what is still missing for the whole order", ["Já conta o que ele pôs na troca."] = "Already counts what they put in the trade.",
    ["usar meus materiais"] = "use my materials", ["Encantar com material meu"] = "Enchant with my own materials",
    ["O que sair das suas bolsas é anotado como custo."] = "Whatever leaves your bags is recorded as cost.", ["despesa"] = "expense",
    ["Anotar uma despesa junto com esta troca"] = "Record an expense with this trade", ["Entra no caixa só se a troca terminar."] = "Only recorded if the trade completes.",
    ["sobra %d"] = "%d extra", ["Não li o nome dele"] = "Could not read their name",
    ["Nada no pedido dele. Botão direito num encantamento põe no pedido."] = "Nothing in their order. Right-click an enchant to add it.",
    ["Pedido extra: %s"] = "Extra request: %s", ["%d menores viram %d maior"] = "%d lesser become %d greater", ["%d maior vira %d menores"] = "%d greater becomes %d lesser",
    ["Clique para converter."] = "Click to convert.",
})
