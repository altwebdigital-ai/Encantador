-- Encantador - icone de raide em cima de mim (e dos clientes), so pelo clique
-- do jogador: a macro /tm mora em botao seguro. O addon nao consegue ler o icone
-- atual, entao o estado e o que o jogador clicou por ultimo.
-- Contrato em docs/arq/40-atendimento.md, secao 16.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, tonumber, pcall = type, tonumber, pcall
local floor = math.floor

local Mark = {}
NS.Mark = Mark

NS.Defaults("mark", { icon = 0, customers = true, float = true, pos = {} })

local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local state, markedSize = "desligada", 0
local setButton, clearButton, float

local function Game(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function Icon()
    local n = floor(tonumber(NS.DB().mark.icon) or 0)
    if n < 1 or n > 8 then return 0 end
    return n
end

local function Size()
    return tonumber(Game(GetNumGroupMembers)) or 0
end

-- primeiro tira, depois poe: repetir o mesmo icone tiraria o que ja esta la
local function MacroText(clear)
    local mine = Icon()
    if mine == 0 and not clear then return "" end
    local lines = {}
    local function Add(unit, icon)
        lines[#lines + 1] = "/tm [@" .. unit .. "] 0"
        if not clear then lines[#lines + 1] = "/tm [@" .. unit .. "] " .. icon end
    end
    Add("player", mine)
    if NS.DB().mark.customers and Game(IsInGroup) and not Game(IsInRaid) then
        local icon = 0
        for i = 1, 4 do
            local unit = "party" .. i
            if Game(UnitExists, unit) then
                icon = icon + 1
                if icon == mine then icon = icon + 1 end
                Add(unit, icon)
            end
        end
    end
    return table.concat(lines, "\n")
end

function Mark.State()
    if Icon() == 0 then return "desligada" end
    return state
end

local function SetState(new)
    if new == state then return end
    state = new
    NS.Emit("OPCAO", "mark", "state")
end

local function HideFloat()
    if not float then return end
    NS.AfterCombat(function() float:Hide() end)
end

local function Arm(button, clear)
    if NS.InCombat() then return end
    button:SetAttribute("macrotext", MacroText(clear))
end

local function Clicked(clear)
    if clear then
        SetState("desligada")
    elseif Icon() > 0 then
        markedSize = Size()
        SetState("ligada")
        HideFloat()
    else
        NS.Print("Escolha o ícone em Opções antes de marcar.")
    end
end

local function Secure(name, parent, clear)
    local button = CreateFrame("Button", name, parent or UIParent, "SecureActionButtonTemplate")
    button:RegisterForClicks("AnyDown", "AnyUp")
    -- atributo so fora de combate: se a janela nascer na luta, arma depois
    NS.AfterCombat(function()
        button:SetAttribute("type1", "macro")
        button:SetAttribute("useOnKeyDown", false)
        button:SetAttribute("macrotext", MacroText(clear))
    end)
    button:SetScript("PreClick", NS.Wrap(function(self) Arm(self, clear) end))
    button:SetScript("PostClick", NS.Wrap(function(_, mouse, down)
        if not down and (mouse == nil or mouse == "LeftButton") then Clicked(clear) end
    end))
    return button
end

local function Place(button, parent)
    if parent and button:GetParent() ~= parent then
        NS.AfterCombat(function() button:SetParent(parent) end)
    end
    return button
end

function Mark.Button(parent)
    setButton = setButton or Secure("EncantadorMarkButton", parent, false)
    return Place(setButton, parent)
end

function Mark.ClearButton(parent)
    clearButton = clearButton or Secure("EncantadorMarkClearButton", parent, true)
    return Place(clearButton, parent)
end

-------------------------------------------------------------------------------
-- Botao flutuante de lembrete
-------------------------------------------------------------------------------
local function PlaceFloat()
    local pos = NS.DB().mark.pos
    local x, y = tonumber(pos.x), tonumber(pos.y)
    float:ClearAllPoints()
    if x and y then
        float:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    else
        float:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
end

local function CreateFloat()
    float = Secure("EncantadorMarkFloat", UIParent, false)
    float:Hide()
    float:SetSize(48, 48)
    float:SetFrameStrata("HIGH")
    float:SetClampedToScreen(true)
    float:SetMovable(true)
    float:RegisterForDrag("RightButton")

    local glow = float:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER")
    glow:SetSize(90, 90)
    local pulse = glow:CreateAnimationGroup()
    if pulse then
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        if fade then
            fade:SetFromAlpha(0.25)
            fade:SetToAlpha(0.9)
            fade:SetDuration(0.8)
        end
        pulse:Play()
    end
    float.icon = float:CreateTexture(nil, "ARTWORK")
    float.icon:SetAllPoints()

    local dragging = false
    float:SetScript("OnDragStart", NS.Wrap(function(self)
        if NS.InCombat() then return end
        dragging = true
        self:StartMoving()
    end))
    float:SetScript("OnDragStop", NS.Wrap(function(self)
        if NS.InCombat() then return end
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        if type(x) == "number" and type(y) == "number" then
            NS.DB().mark.pos = { x = floor(x + 0.5), y = floor(y + 0.5) }
        end
        NS.After(0, function() dragging = false end)
    end))
    float:HookScript("PostClick", NS.Wrap(function(_, mouse, down)
        if mouse == "RightButton" and not down and not dragging then HideFloat() end
    end))
    float:SetScript("OnEnter", NS.Wrap(function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(NS.T("Marcar com ícone de raide"))
        GameTooltip:AddLine(NS.T("Clique: marcar. Botão direito: esconder. Arrastar com o direito: mover."), 1, 1, 1, true)
        GameTooltip:Show()
    end))
    float:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- alguem entrou: lembra de marcar (o clique e do jogador)
function Mark.Remind()
    if Icon() == 0 then return false end
    if state == "ligada" and Size() ~= markedSize then SetState("refazer") end
    if not NS.DB().mark.float or state == "ligada" then return false end
    NS.AfterCombat(function()
        if Icon() == 0 or state == "ligada" or not Game(IsInGroup) then return end
        if not float then CreateFloat() end
        float.icon:SetTexture(ICON .. Icon())
        PlaceFloat()
        float:Show()
    end)
    return true
end

function Mark.Reset()
    markedSize = 0
    SetState("desligada")
    HideFloat()
end

NS.Listen("GRUPO", function()
    if state == "ligada" and Size() ~= markedSize then SetState("refazer") end
end)

NS.Listen("OPCAO", function(_, section, key)
    if section ~= "mark" or key == "state" then return end
    if Icon() == 0 or not NS.DB().mark.float then HideFloat() end
end)

NS.Locale.Add({
    ["Escolha o ícone em Opções antes de marcar."] = "Choose the icon in Options before marking.",
    ["Marcar com ícone de raide"] = "Set the raid icon",
    ["Clique: marcar. Botão direito: esconder. Arrastar com o direito: mover."] =
        "Click: mark. Right-click: hide. Drag with the right button: move.",
})
