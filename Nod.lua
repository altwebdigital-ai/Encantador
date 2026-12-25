-- Encantador - confirma sozinho as perguntas do jogo que atrapalham encantar
-- ("substituir o encantamento?", "isto vai prender o item"...). Mesma ideia do
-- add-on AutoNod, reescrita aqui. Comportamento em docs/spec/autonod.md.
--
-- Clica no primeiro botao da caixa do jogo um quadro depois que ela aparece.
-- Shift apertado = nao confirma. A pergunta de substituir pela janela de
-- Encantamento e protegida (codigo nao pode clicar): ali vale uma tecla.
-- Quando o Encantador lancou o encanto, quem decide e o Apply (ele confere se a
-- peca ainda e a mesma).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Nod = {}
NS.Nod = Nod

local type, tostring, pcall = type, tostring, pcall

NS.Defaults("nod", {
    on = true, replace = true, bind = true, key = true,
    equip = false, loot = false, use = false, roll = false, chat = true,
})

local GROUP = {
    REPLACE_ENCHANT = "replace", TRADE_REPLACE_ENCHANT = "replace",
    BIND_ENCHANT = "bind", ACTION_WILL_BIND_ITEM = "bind",
    EQUIP_BIND = "equip", LOOT_BIND = "loot", USE_BIND = "use", CONFIRM_LOOT_ROLL = "roll",
}
local PROTECTED = "REPLACE_TRADESKILL_ENCHANT"
local KEY = "SPACE"
local LABEL = { replace = "substituir o encantamento", bind = "prender o item ao encantar", equip = "prender ao vestir",
    loot = "prender ao saquear", use = "prender ao usar", roll = "disputar item que prende" }

local function DB() return NS.DB().nod end

local function Loaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    local ok, on = pcall(fn, name)
    return ok and not NS.IsSecret(on) and on and true or false
end

-- O AutoNod de verdade esta rodando: fica com ele, pra nao confirmar em dobro.
function Nod.Quiet() return Loaded("AutoNod") end

-- -> caixa na tela para esta pergunta, botao 1 dela
local function Dialog(which)
    if type(StaticPopup_Visible) ~= "function" then return nil end
    local ok, name, frame = pcall(StaticPopup_Visible, which)
    if not ok or NS.IsSecret(name) or not name then return nil end
    if type(frame) ~= "table" then frame = type(name) == "string" and _G[name] or nil end
    if type(frame) ~= "table" or frame.which ~= which then return nil end      -- a caixa e reaproveitada
    local button = type(frame.GetButton1) == "function" and select(2, pcall(frame.GetButton1, frame)) or frame.button1
    if type(button) ~= "table" and type(name) == "string" then button = _G[name .. "Button1"] end
    if type(button) ~= "table" then return nil end
    return frame, button
end

local function Usable(button)
    return type(button.IsShown) == "function" and button:IsShown() and (type(button.IsEnabled) ~= "function" or button:IsEnabled())
        and true or false
end

local last = {}
local function Tell(group)
    Nod.count = (Nod.count or 0) + 1
    if not DB().chat then return end
    local now = NS.Clock()
    if last[group] and now - last[group] < 2 then return end
    last[group] = now
    NS.Print("Confirmei sozinho: %s. Shift apertado não confirma.", NS.T(LABEL[group]))
end

-- true = confirmou
function Nod.Answer(which)
    local group = GROUP[which]
    local o = DB()
    if not group or not o.on or not o[group] or Nod.Quiet() then return false end
    if IsShiftKeyDown and IsShiftKeyDown() then return false end
    -- encanto lancado pelo Encantador: o Apply responde (ou deixa a pergunta pro jogador)
    if NS.Apply and NS.Apply.Asking and NS.Apply.Asking(which) then return false end
    local frame, button = Dialog(which)
    if not frame or not Usable(button) or type(StaticPopup_OnClick) ~= "function" then return false end
    if not pcall(StaticPopup_OnClick, frame, 1) then return false end
    Tell(group)
    return true
end

-------------------------------------------------------------------------------
-- Pergunta protegida: uma tecla aperta o botao da caixa
-------------------------------------------------------------------------------
local presser, bound, hooked = nil, false, {}

local function Unbind()
    if not bound or not presser then return end
    if NS.InCombat() then return NS.AfterCombat(Unbind) end
    bound = false
    if ClearOverrideBindings then pcall(ClearOverrideBindings, presser) end
end

local function Bind(which)
    local o = DB()
    if not o.on or not o.key or Nod.Quiet() or NS.InCombat() then return false end
    local frame, button = Dialog(which)
    if not frame or not Usable(button) or type(SetOverrideBindingClick) ~= "function" then return false end
    if not presser then
        presser = CreateFrame("Button", "EncantadorNodButton", UIParent, "SecureActionButtonTemplate")
        presser:RegisterForClicks("AnyDown", "AnyUp")
        presser:SetAttribute("type", "click")
    end
    presser:SetAttribute("clickbutton", button)
    if not pcall(SetOverrideBindingClick, presser, true, KEY, "EncantadorNodButton", "LeftButton") then return false end
    bound = true
    if not hooked[frame] and type(frame.HookScript) == "function" then
        hooked[frame] = true
        pcall(frame.HookScript, frame, "OnHide", function() Unbind() end)
    end
    local name = KEY
    if GetBindingText then
        local ok, text = pcall(GetBindingText, KEY)
        if ok and type(text) == "string" and text ~= "" then name = text end
    end
    if NS.Kit and NS.Kit.Toast then NS.Kit.Toast(NS.T("Aperte %s para substituir o encantamento.", name), "ok") end
    return true
end
function Nod.Bound() return bound end

NS.On("PLAYER_REGEN_DISABLED", function()
    -- ainda da tempo: o bloqueio de combate comeca depois deste aviso
    if bound and presser and ClearOverrideBindings then
        bound = false
        pcall(ClearOverrideBindings, presser)
    end
end)
NS.Listen("OPCAO", function(_, section) if section == "nod" and not (DB().on and DB().key) then Unbind() end end)

NS.OnLoad(function()
    if type(hooksecurefunc) ~= "function" or type(StaticPopup_Show) ~= "function" then return end
    pcall(hooksecurefunc, "StaticPopup_Show", function(which)
        if NS.IsSecret(which) or type(which) ~= "string" then return end
        if GROUP[which] then
            NS.After(0, function() NS.Safe(Nod.Answer, which) end)
        elseif which == PROTECTED then
            NS.After(0, function() NS.Safe(Bind, which) end)
        end
    end)
end)

NS.OnLogin(function()
    if Nod.Quiet() and DB().on then
        NS.After(9, function() NS.Print("O AutoNod está ligado: deixo as confirmações com ele. Desligue-o na lista de add-ons para usar as do Encantador.") end)
    end
end)

NS.Locale.Add({
    ["substituir o encantamento"] = "replace the enchant", ["prender o item ao encantar"] = "bind the item when enchanting",
    ["prender ao vestir"] = "bind on equip", ["prender ao saquear"] = "bind on pickup", ["prender ao usar"] = "bind on use",
    ["disputar item que prende"] = "roll on an item that binds",
    ["Confirmei sozinho: %s. Shift apertado não confirma."] = "Confirmed for you: %s. Holding Shift does not confirm.",
    ["Aperte %s para substituir o encantamento."] = "Press %s to replace the enchant.",
    ["O AutoNod está ligado: deixo as confirmações com ele. Desligue-o na lista de add-ons para usar as do Encantador."] = "AutoNod is enabled: I leave the confirmations to it. Disable it in the add-on list to use Encantador's.",
})
