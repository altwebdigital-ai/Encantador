-- Encantador - entradas no menu do botao direito do jogo.
-- Contrato em docs/arq/40-atendimento.md, secao 17.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, ipairs, tostring, pcall = type, ipairs, tostring, pcall

local Mod = {}
NS.Menu = Mod

NS.Defaults("menu", { on = true })

local TAGS = {
    "MENU_UNIT_SELF", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID", "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_FRIEND", "MENU_UNIT_TARGET", "MENU_UNIT_NAMEPLATE", "MENU_CHAT_ROSTER", "MENU_CHAT",
}
local installed = false

local function Results(ok, ...)
    if ok then return ... end
end

local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end

local function Str(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

-- no modo controle qualquer entrada de addon quebra a navegacao do menu do jogo
function Mod.Gamepad()
    if InputUtil and InputUtil.IsGamepadUIEnabled then
        local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
        if ok and not NS.IsSecret(on) then return on == true end
    end
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return false end
    local ok, value = pcall(get, "InputDeviceInterfaceStyle")
    return ok and not NS.IsSecret(value) and tostring(value) == "1"
end

local function MyRealm(server)
    for _, fn in ipairs({ GetNormalizedRealmName or false, GetRealmName or false }) do
        if fn then
            local ok, realm = pcall(fn)
            if ok and Str(realm) and realm:gsub("%s", "") == server:gsub("%s", "") then return true end
        end
    end
    return false
end

-- nome completo do dono do menu; nil = secreto, sem nome, ou nao e jogador
local function NameOf(context)
    if type(context) ~= "table" then return nil end
    if NS.IsSecret(context.name) or NS.IsSecret(context.unit) then return nil end
    local unit, name = Str(context.unit), Str(context.name)
    if unit and UnitIsPlayer then
        local ok, player = pcall(UnitIsPlayer, unit)
        if ok and not NS.IsSecret(player) and player == false then return nil end
    end
    if name then
        if NS.IsSecret(context.surname) then return nil end
        local surname = Str(context.surname)
        if surname and not name:find(" ", 1, true) then name = name .. " " .. surname end
    end
    if unit and not (name and name:find(" ", 1, true)) then name = Str(Call("People", "UnitFull", unit)) or name end
    if not name then return nil end
    local server = Str(context.server)
    if server and not name:find("-", 1, true) and not MyRealm(server) then name = name .. "-" .. server end
    return name
end

local function Open(name)
    local order = Call("Orders", "Ensure", name, "manual")
    if type(order) ~= "table" then return end
    Call("Orders", "Select", order.key)
    if NS.UI and NS.UI.Main and NS.UI.Main.Open then
        NS.Safe(NS.UI.Main.Open, "pedidos")
    end
end

local function Invite(name)
    local order = Call("Orders", "Ensure", name, "manual")
    if type(order) ~= "table" then return end
    local result, reason = Call("Group", "Push", order.key)
    if result ~= "convidado" and reason then NS.Print("%s: %s", name, reason) end
end

local function ToggleIgnore(name, ignored)
    if ignored then
        Call("People", "Unignore", name)
        NS.Print("%s não é mais ignorado.", name)
    else
        Call("People", "Ignore", name, NS.DB().people and NS.DB().people.permanent or false)
        NS.Print("Pedidos de %s ignorados.", name)
    end
end

local function Fill(_, root, context)
    if not NS.DB().menu.on or type(root) ~= "table" then return end
    local name = NameOf(context)
    if not name then return end
    local key = Call("People", "Key", name)
    if not key then return end
    local me = key == Call("People", "Me")
    local function Add(text, fn) root:CreateButton(NS.T(text), NS.Wrap(fn)) end
    local function Book(target)
        Call("Msg", "Send", "book", target, { name = name }, { route = type(target) == "table" and "sussurro" or "grupo" })
    end
    local grouped = Call("Group", "Has", name) == true
    if me then
        -- no meu proprio menu so cabe o livro, e so com grupo pra ler
        if next(Call("Group", "Members") or {}) == nil then return end
        root:CreateDivider()
        root:CreateTitle("Encantador")
        Add("Enviar meu livro", function() Book("GRUPO") end)
        return
    end
    root:CreateDivider()
    root:CreateTitle("Encantador")
    if not grouped then Add("Convidar cliente", function() Invite(name) end) end
    Add("Criar / abrir pedido", function() Open(name) end)
    local order = Call("Orders", "Find", name)
    if type(order) == "table" then Add("Focar", function() Call("Orders", "Select", order.key) end) end
    Add("Enviar meu livro", function() Book({ name = name }) end)
    local ignored = Call("People", "Ignored", name) == true
    Add(ignored and "Parar de ignorar" or "Ignorar pedidos", function() ToggleIgnore(name, ignored) end)
end

-- Menu.Install() -> bool. Uma vez por sessao; etiqueta que o cliente nao tem e pulada.
function Mod.Install()
    if installed then return true end
    if not NS.DB().menu.on or Mod.Gamepad() then return false end
    local modify = _G.Menu and _G.Menu.ModifyMenu
    if type(modify) ~= "function" then return false end
    for _, tag in ipairs(TAGS) do
        if pcall(modify, tag, NS.Wrap(Fill)) then installed = true end
    end
    return installed
end

NS.OnLogin(function() Mod.Install() end)

NS.Listen("OPCAO", function(_, section, key)
    if section ~= "menu" or key ~= "on" then return end
    if NS.DB().menu.on then
        Mod.Install()
    elseif installed then
        NS.Print("Menu do botão direito desligado. Use /reload para tirar tudo do menu do jogo.")
    end
end)

NS.Locale.Add({
    ["Convidar cliente"] = "Invite customer",
    ["Criar / abrir pedido"] = "Create / open order",
    ["Focar"] = "Focus",
    ["Enviar meu livro"] = "Send my book",
    ["Ignorar pedidos"] = "Ignore requests",
    ["Parar de ignorar"] = "Stop ignoring",
    ["%s não é mais ignorado."] = "%s is no longer ignored.",
    ["Pedidos de %s ignorados."] = "Requests from %s ignored.",
    ["Menu do botão direito desligado. Use /reload para tirar tudo do menu do jogo."] =
        "Right-click menu off. Use /reload to remove everything from the game menu.",
})
