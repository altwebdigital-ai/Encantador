-- Encantador - botao redondo no minimapa (proprio, sem biblioteca), entrada no
-- menu de addons do jogo e, se houver LibDataBroker, um lancador com os mesmos
-- cliques.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, ipairs, tostring, tonumber, pcall = type, ipairs, tostring, tonumber, pcall
local floor, max, min = math.floor, math.max, math.min

local Mini = {}
NS.UI.Minimap = Mini

local ICON = "Interface\\AddOns\\Encantador\\Art\\Icon"
local MODES = { "sempre", "janela", "desligado" }
local MODE_TEXT = { sempre = "sempre", janela = "só com a janela", desligado = "desligado" }
-- cores da dica do jogo (fundo escuro em qualquer tema)
local GREEN, AMBER, GREY = "|cff80e696", "|cffffcc5c", "|cffb0aca4"

local button, broker

local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(f, ...)
    if ok then return a, b, c end
end

local function Opt() return NS.DB().minimap end
local function Estado() return NS.Char().estado or {} end
local function Mode()
    local m = Estado().mode
    return MODE_TEXT[m] and m or "sempre"
end
local function Unseen()
    local _, _, n = Call("Orders", "Count")
    return tonumber(n) or 0
end
local function Queued() return tonumber((Call("Queue", "Count"))) or 0 end

-------------------------------------------------------------------------------
-- Cliques: os mesmos no minimapa, no menu de addons e no lancador
-------------------------------------------------------------------------------
local function NextMode()
    local now, at = Mode(), 1
    for i, m in ipairs(MODES) do if m == now then at = i end end
    local new = MODES[at % #MODES + 1]
    if NS.Chat and NS.Chat.SetMode then
        Call("Chat", "SetMode", new)
    else
        Estado().mode = new
        NS.Emit("TRABALHO")
    end
    NS.Print("Atendimento: %s.", NS.T(MODE_TEXT[new]))
end

function Mini.Hide(hide)
    Opt().hide = hide and true or false
    NS.Emit("OPCAO", "minimap", "hide")
    if hide then NS.Print("Botão do minimapa escondido. /enc minimapa traz de volta.") end
end

function Mini.Click(mouse)
    local ui = NS.UI
    if mouse == "MiddleButton" then
        if ui.QueueWindow and ui.QueueWindow.Toggle then
            NS.Safe(ui.QueueWindow.Toggle)
        elseif NS.Toggle then
            NS.Safe(NS.Toggle, "desencantar")
        end
    elseif mouse == "RightButton" then
        if IsShiftKeyDown() then NextMode() elseif ui.Main then NS.Safe(ui.Main.Open, "opcoes") end
    elseif IsControlKeyDown() then
        Mini.Hide(true)
    elseif IsShiftKeyDown() then
        local on = not Estado().autoInvite
        if NS.Group and NS.Group.SetAuto then
            Call("Group", "SetAuto", on)
        else
            Estado().autoInvite = on
            NS.Emit("TRABALHO")
        end
        NS.Print(on and "Convite automático ligado." or "Convite automático desligado.")
    elseif IsAltKeyDown() then
        local on = not Estado().pause
        if NS.Chat and NS.Chat.SetPause then
            Call("Chat", "SetPause", on)
        else
            Estado().pause = on
            NS.Emit("TRABALHO")
        end
        NS.Print(on and "Convites pausados." or "Convites retomados.")
    elseif NS.Toggle then
        NS.Safe(NS.Toggle)
    end
end

-- { { esquerda, direita } ou texto }: estado de agora em cor
function Mini.Lines()
    local mode, e = Mode(), Estado()
    local color = mode == "sempre" and GREEN or mode == "janela" and AMBER or GREY
    local n, q = Unseen(), Queued()
    local lines = {
        { "Atendimento", color .. NS.T(MODE_TEXT[mode]) .. "|r" },
        { "Convite automático", (e.autoInvite and GREEN .. NS.T("ligado") or GREY .. NS.T("desligado")) .. "|r" },
        { "Convites", (e.pause and AMBER .. NS.T("pausados") or GREEN .. NS.T("liberados")) .. "|r" },
        { "Pedidos novos", (n > 0 and AMBER or GREY) .. n .. "|r" },
        { "Itens para desencantar", (q > 0 and GREEN or GREY) .. q .. "|r" },
        " ",
        { "Clique", "abrir a janela" },
        { "Botão direito", "opções" },
        { "Botão do meio", "janela de desencantar" },
        { "Shift + clique", "convite automático" },
        { "Alt + clique", "pausar convites" },
        { "Shift + botão direito", "modo de atendimento" },
    }
    return lines
end

local function FullLines()
    local lines = Mini.Lines()
    lines[#lines + 1] = { "Ctrl + clique", "esconder este botão" }
    lines[#lines + 1] = { "Arrastar", "mover em volta do minimapa" }
    return lines
end

-- escreve as linhas numa dica que outro quadro ja abriu
local function Write(tip, lines)
    tip:AddLine("Encantador", 1, 0.82, 0)
    for _, l in ipairs(lines) do
        if type(l) == "table" then
            tip:AddDoubleLine(NS.T(l[1]), NS.T(l[2]), 1, 1, 1, 1, 0.92, 0.74)
        else
            tip:AddLine(NS.T(l), 1, 1, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- Botao
-------------------------------------------------------------------------------
local function Angle()
    local a = tonumber(Opt().angle)
    if not a or a ~= a or a == math.huge or a == -math.huge then a = 215 end
    return a % 360
end

local function Place()
    if not button then return end
    local a = math.rad(Angle())
    local x, y = math.cos(a), math.sin(a)
    local w, h = (Minimap:GetWidth() or 140) / 2 + 8, (Minimap:GetHeight() or 140) / 2 + 8
    local shape
    if type(GetMinimapShape) == "function" then
        local ok, s = pcall(GetMinimapShape)
        shape = ok and s or nil
    end
    if type(shape) == "string" and shape ~= "ROUND" then
        -- minimapa quadrado: anda pela beira
        x, y = max(-1, min(1, x * 1.42)), max(-1, min(1, y * 1.42))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * w, y * h)
end

local function Follow()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale() or 1
    if not (mx and cx) or s <= 0 then return end
    local dx, dy = cx / s - mx, cy / s - my
    if dx == 0 and dy == 0 then return end
    local a = math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx)
    Opt().angle = floor(math.deg(a) % 360 + 0.5) % 360
    Place()
end

local function Refresh()
    if button then
        local off, n = Mode() == "desligado", Unseen()
        button.icon:SetDesaturated(off)
        button.icon:SetAlpha(off and 0.6 or 1)
        button.pause:SetShown(Estado().pause == true and not off)
        button.dot:SetShown(Queued() > 0)
        button.badge:SetShown(n > 0)
        button.badge.text:SetText(n > 0 and (n > 99 and "99+" or tostring(n)) or "")
        button.badge:SetWidth(max(15, floor(NS.Kit.TextWidth(button.badge.text)) + 7))
        button:SetShown(Opt().hide ~= true)
    end
    if broker then broker.text = Unseen() > 0 and NS.T("%d pedidos", Unseen()) or "Encantador" end
end
Mini.Refresh = Refresh
Mini.IsShown = function() return button ~= nil and button:IsShown() end

local function Round(texture)
    if not (button.CreateMaskTexture and texture.AddMaskTexture) then return end
    local mask = button:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(texture)
    pcall(texture.AddMaskTexture, texture, mask)
end

local function Build()
    local Kit = NS.Kit
    local b = CreateFrame("Button", "EncantadorMinimapButton", Minimap)
    button = b
    Mini.button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
    b:SetClampedToScreen(true)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    b:RegisterForDrag("LeftButton")

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(ICON)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetSize(21, 21)
    b.icon:SetPoint("CENTER", 0, 0)
    Round(b.icon)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(54, 54)
    ring:SetPoint("TOPLEFT")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    b.pause = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.pause:SetSize(16, 16)
    b.pause:SetPoint("CENTER")
    Kit.SetIcon(b.pause, "pause", { 1, 0.9, 0.5 })
    b.dot = Kit.Fill(b, { 0.30, 0.90, 0.40 }, 1, "OVERLAY", 3)
    b.dot:SetSize(8, 8)
    b.dot:SetPoint("BOTTOMLEFT", 3, 3)
    Round(b.dot)
    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetSize(15, 14)
    b.badge:SetPoint("CENTER", b, "TOPRIGHT", -4, -5)
    b.badge:EnableMouse(false)
    Kit.Fill(b.badge, { 0.72, 0.08, 0.06 }, 1):SetAllPoints()
    Kit.Edges(b.badge, { 1, 0.82, 0.30 }, 0.9)
    b.badge.text = Kit.Text(b.badge, 10, "white", "CENTER"):OnDark()
    b.badge.text:SetPoint("CENTER")

    local dragging = false
    b:SetScript("OnClick", NS.Wrap(function(_, mouse) if not dragging then Mini.Click(mouse) end end))
    b:SetScript("OnDragStart", NS.Wrap(function(self)
        if NS.DB().ui.locked == true then return end
        dragging = true
        GameTooltip:Hide()
        self:SetScript("OnUpdate", NS.Wrap(Follow))
    end))
    local function Drop(self)
        if not dragging then return end
        self:SetScript("OnUpdate", nil)
        NS.After(0, function() dragging = false end)
    end
    b:SetScript("OnDragStop", NS.Wrap(Drop))
    b:SetScript("OnHide", NS.Wrap(Drop))
    Kit.Tooltip(b, "Encantador", FullLines)
    Place()
end

-------------------------------------------------------------------------------
-- LibDataBroker (so se outro addon ja a trouxe)
-------------------------------------------------------------------------------
local function Publish()
    local stub = _G.LibStub
    if broker or (type(stub) ~= "table" and type(stub) ~= "function") then return end
    local ok, lib = pcall(stub, "LibDataBroker-1.1", true)
    if not ok or type(lib) ~= "table" or type(lib.NewDataObject) ~= "function" then return end
    local made, obj = pcall(lib.NewDataObject, lib, "Encantador", {
        type = "launcher", label = "Encantador", text = "Encantador", icon = ICON,
        OnClick = NS.Wrap(function(_, mouse) Mini.Click(mouse) end),
        OnTooltipShow = NS.Wrap(function(tip) if tip and tip.AddLine then Write(tip, Mini.Lines()) end end),
    })
    if made and type(obj) == "table" then broker = obj end
end

-------------------------------------------------------------------------------
-- Menu de addons do jogo (nomes citados no .toc)
-------------------------------------------------------------------------------
function Encantador_CompartmentClick(_, mouse)
    NS.Safe(Mini.Click, mouse)
end
function Encantador_CompartmentEnter(_, owner)
    NS.Safe(function()
        if type(owner) ~= "table" then return end
        GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
        Write(GameTooltip, Mini.Lines())
        GameTooltip:Show()
    end)
end
function Encantador_CompartmentLeave()
    if GameTooltip then GameTooltip:Hide() end
end

NS.OnLogin(function()
    if Minimap and not button then NS.Safe(Build) end
    NS.Safe(Publish)
    Refresh()
end)

local function Soon() NS.Debounce("minimapa", 0.1, Refresh) end
for _, signal in ipairs({ "TRABALHO", "PEDIDOS", "PEDIDO_NOVO", "SELECAO", "FILA", "IDIOMA" }) do NS.Listen(signal, Soon) end
NS.Listen("OPCAO", function(_, section)
    if section == "minimap" then
        Place()
        Refresh()
    elseif section == "estado" then
        Soon()
    end
end)

NS.Slash("minimapa", function() Mini.Hide(Opt().hide ~= true) if not Opt().hide then NS.Print("Botão do minimapa de volta.") end end,
    "mostra ou esconde o botão do minimapa")

NS.Locale.Add({
    ["sempre"] = "always", ["só com a janela"] = "only with the window", ["desligado"] = "off", ["ligado"] = "on",
    ["pausados"] = "paused", ["liberados"] = "allowed",
    ["Atendimento: %s."] = "Service: %s.",
    ["Botão do minimapa escondido. /enc minimapa traz de volta."] = "Minimap button hidden. /enc minimapa brings it back.",
    ["Botão do minimapa de volta."] = "Minimap button is back.",
    ["Convite automático ligado."] = "Auto invite on.", ["Convite automático desligado."] = "Auto invite off.",
    ["Convites pausados."] = "Invites paused.", ["Convites retomados."] = "Invites resumed.",
    ["Atendimento"] = "Service", ["Convite automático"] = "Auto invite", ["Convites"] = "Invites",
    ["Pedidos novos"] = "New requests", ["Itens para desencantar"] = "Items to disenchant",
    ["Clique"] = "Click", ["abrir a janela"] = "open the window",
    ["Botão direito"] = "Right-click", ["opções"] = "options",
    ["Botão do meio"] = "Middle-click", ["janela de desencantar"] = "disenchant window",
    ["Shift + clique"] = "Shift + click", ["convite automático"] = "auto invite",
    ["Alt + clique"] = "Alt + click", ["pausar convites"] = "pause invites",
    ["Shift + botão direito"] = "Shift + right-click", ["modo de atendimento"] = "service mode",
    ["Ctrl + clique"] = "Ctrl + click", ["esconder este botão"] = "hide this button",
    ["Arrastar"] = "Drag", ["mover em volta do minimapa"] = "move around the minimap",
    ["%d pedidos"] = "%d requests",
    ["mostra ou esconde o botão do minimapa"] = "shows or hides the minimap button",
})
