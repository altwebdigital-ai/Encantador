-- Mock do cliente do WoW Forever pros testes fora do jogo (via lupa).
-- Uso:
--   local T = dofile(base .. "tests/mock.lua")
--   local NS = T.load(base, { "Core.lua", "Prices.lua" })   -- dispara ADDON_LOADED e PLAYER_LOGIN
--   T.fire("BAG_UPDATE_DELAYED") ; T.advance(1.5) ; T.eq(a, b, "nome")
-- Relogio: C_Timer.After NAO roda na hora. T.advance(seg) anda o tempo e roda
-- o que venceu, em ordem. T.flush() roda tudo que esta pendente.
-- Cada teste pode trocar qualquer global depois do dofile (ex.: C_Container).

local T = {
    frames = {}, now = 1000, server = 1700000000, money = 1000 * 10000,
    sounds = 0, errors = {}, printed = {}, sent = {}, popups = {},
    items = {},      -- [id ou link] = { name=, quality=, ilvl=, classID=, subclassID=, equipLoc=, vendor=, stack=, bind=, minLevel= }
    bags = {},       -- [bag][slot] = { itemID=, hyperlink=, stackCount=, quality=, isBound=, isLocked= }
    combat = false, timers = {}, seq = 0,
}
local frames = T.frames
unpack = unpack or table.unpack
loadstring = loadstring or load
table.getn = table.getn or function(t) return #t end

-------------------------------------------------------------------------------
-- Quadros: metodo com Maiuscula que ninguem definiu vira no-op (devolve nil)
-------------------------------------------------------------------------------
local function mock(name, kind)
    local o = { _name = name, _kind = kind, _shown = true, _text = "", _scripts = {}, _enabled = true,
        _attrs = {}, _events = {}, _w = 100, _h = 20 }
    return setmetatable(o, { __index = function(t, k)
        if k == "SetTextColor" and t._kind == "Button" then return function() error("Button:SetTextColor nao existe no jogo") end end
        if k == "GetFontString" then return function(s) local f = rawget(s, "_fs") or mock(); rawset(s, "_fs", f); return f end end
        if k == "GetFont" then return function() return "font", 12, "" end end
        if k == "SetFont" then return function() return true end end
        if k == "SetSize" then return function(s, w, h) s._w, s._h = w or s._w, h or s._h end end
        if k == "SetWidth" then return function(s, w) s._w = w end end
        if k == "SetHeight" then return function(s, h) s._h = h end end
        if k == "GetWidth" or k == "GetStringWidth" then return function(s) return s._w end end
        if k == "GetHeight" or k == "GetStringHeight" then return function(s) return s._h end end
        if k == "GetFrameLevel" then return function() return 1 end end
        if k == "GetName" then return function(s) return s._name end end
        if k == "GetParent" then return function(s) return rawget(s, "_parent") end end
        if k == "IsShown" or k == "IsVisible" then return function(s) return s._shown end end
        if k == "IsEnabled" then return function(s) return s._enabled end end
        if k == "Enable" then return function(s) s._enabled = true end end
        if k == "Disable" then return function(s) s._enabled = false end end
        if k == "SetEnabled" then return function(s, v) s._enabled = v and true or false end end
        if k == "HasFocus" then return function() return false end end
        if k == "IsForbidden" then return function() return false end end
        if k == "Show" then return function(s) local w = s._shown; s._shown = true; if not w and s._scripts.OnShow then s._scripts.OnShow(s) end end end
        if k == "Hide" then return function(s) local w = s._shown; s._shown = false; if w and s._scripts.OnHide then s._scripts.OnHide(s) end end end
        if k == "SetShown" then return function(s, v) if v then s:Show() else s:Hide() end end end
        if k == "SetText" then return function(s, v) s._text = tostring(v or ""); if s._scripts.OnTextChanged then s._scripts.OnTextChanged(s, false) end end end
        if k == "GetText" then return function(s) return s._text end end
        if k == "SetNumber" then return function(s, v) s._text = tostring(v or "") end end
        if k == "GetNumber" then return function(s) return tonumber(s._text) or 0 end end
        if k == "SetChecked" then return function(s, v) s._checked = v and true or false end end
        if k == "GetChecked" then return function(s) return s._checked or false end end
        if k == "SetValue" then return function(s, v) s._value = v; if s._scripts.OnValueChanged then s._scripts.OnValueChanged(s, v) end end end
        if k == "GetValue" then return function(s) return s._value or 0 end end
        if k == "SetScript" then return function(s, e, f) s._scripts[e] = f end end
        if k == "HookScript" then return function(s, e, f) local old = s._scripts[e]; s._scripts[e] = function(...) if old then old(...) end f(...) end end end
        if k == "GetScript" then return function(s, e) return s._scripts[e] end end
        if k == "SetAttribute" then return function(s, a, v)
            if T.combat and (s._kind == "Button" or s._secure) then error("SetAttribute em combate (quadro protegido)") end
            s._attrs[a] = v
        end end
        if k == "GetAttribute" then return function(s, a) return s._attrs[a] end end
        if k == "RegisterEvent" then return function(s, e)
            if T.badEvents and T.badEvents[e] then error("evento desconhecido: " .. tostring(e)) end
            s._events[e] = true
        end end
        if k == "UnregisterEvent" then return function(s, e) s._events[e] = nil end end
        if k == "UnregisterAllEvents" then return function(s) s._events = {} end end
        if k == "IsEventRegistered" then return function(s, e) return s._events[e] == true end end
        if k == "Click" then return function(s, btn) if s._enabled and s._scripts.OnClick then s._scripts.OnClick(s, btn or "LeftButton", false) end end end
        if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
        if k == "GetCenter" then return function() return 500, 400 end end
        if k == "GetLeft" or k == "GetBottom" then return function() return 0 end end
        if k == "GetRight" then return function(s) return s._w end end
        if k == "GetTop" then return function(s) return s._h end end
        if k == "GetEffectiveScale" or k == "GetScale" then return function() return 1 end end
        if k == "NumLines" then return function() return 0 end end
        if k == "CreateFontString" or k == "CreateTexture" or k == "CreateLine" or k == "CreateMaskTexture" then
            return function(s) local m = mock(); rawset(m, "_parent", s); frames[#frames + 1] = m; return m end
        end
        if k == "CreateAnimationGroup" or k == "CreateAnimation" then return function() return mock() end end
        if type(k) == "string" and k:match("^%u") then return function() return nil end end
        return nil
    end })
end
T.mock = mock

function CreateFrame(kind, name, parent, template)
    local f = mock(name, kind)
    rawset(f, "_parent", parent)
    rawset(f, "_template", template)
    if type(template) == "string" and template:find("Secure", 1, true) then rawset(f, "_secure", true) end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end

UIParent = mock("UIParent"); WorldFrame = mock("WorldFrame"); Minimap = mock("Minimap")
GameTooltip = mock("GameTooltip"); ItemRefTooltip = mock("ItemRefTooltip")
function GameTooltip_Hide() end
BackdropTemplateMixin = {}; UISpecialFrames = {}; SlashCmdList = {}
StaticPopupDialogs = {}
function StaticPopup_Show(which, text) T.popups[#T.popups + 1] = { which = which, text = text } return mock() end
-- responde a ultima caixa de confirmacao: T.answer(true) = Sim
function T.answer(yes)
    if #T.popups == 0 then T.flush(0) end      -- a proxima caixa abre no quadro seguinte
    local p = T.popups[#T.popups]
    if not p then error("nenhuma caixa de confirmacao aberta", 2) end
    T.popups[#T.popups] = nil
    local d = StaticPopupDialogs[p.which]
    if yes then if d.OnAccept then d.OnAccept() end elseif d.OnCancel then d.OnCancel() end
    if d.OnHide then d.OnHide() end        -- o jogo esconde a caixa depois do clique
end
-- a caixa some sem resposta (outra caixa tomou o lugar, tela de carga)
function T.dismiss()
    if #T.popups == 0 then T.flush(0) end      -- a proxima caixa abre no quadro seguinte
    local p = T.popups[#T.popups]
    if not p then error("nenhuma caixa de confirmacao aberta", 2) end
    T.popups[#T.popups] = nil
    local d = StaticPopupDialogs[p.which]
    if d.OnHide then d.OnHide() end
end
YES, NO, OKAY, CANCEL = "Yes", "No", "Okay", "Cancel"
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"

-------------------------------------------------------------------------------
-- Lua do jogo
-------------------------------------------------------------------------------
-- como no jogo: o 2o argumento e o conjunto de letras a tirar das pontas
function strtrim(s, chars)
    if s == nil then error("strtrim: texto esperado, veio nil", 2) end
    local set = chars == nil and "%s" or tostring(chars):gsub("%W", "%%%0")
    return (tostring(s):gsub("^[" .. set .. "]+", ""):gsub("[" .. set .. "]+$", ""))
end
function strsplit(sep, s)
    local out = {}
    for piece in (tostring(s) .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
    return unpack(out)
end
function strjoin(sep, ...) return table.concat({ ... }, sep) end
strlower, strupper, strfind, strmatch, strsub, gsub, format, strlen = string.lower, string.upper, string.find, string.match, string.sub, string.gsub, string.format, string.len
tinsert, tremove, sort = table.insert, table.remove, table.sort
floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function tContains(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
function CopyTable(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == "table" and CopyTable(v) or v end return o end
function geterrorhandler() return function(e) T.errors[#T.errors + 1] = tostring(e) end end
function debugstack() return "" end
time = os.time
date = os.date
local realPrint = print
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    T.printed[#T.printed + 1] = table.concat(parts, " ")
    if T.echo then realPrint(...) end
end
T.say = realPrint

function hooksecurefunc(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end
function issecretvalue(v) return type(v) == "table" and rawget(v, "_secret") == true end
T.SECRET = { _secret = true }

-------------------------------------------------------------------------------
-- Relogio
-------------------------------------------------------------------------------
function GetTime() return T.now end
function GetServerTime() return T.server + math.floor(T.now - 1000) end
C_Timer = {
    After = function(sec, fn)
        T.seq = T.seq + 1
        T.timers[#T.timers + 1] = { at = T.now + (tonumber(sec) or 0), fn = fn, seq = T.seq }
    end,
    NewTicker = function(sec, fn, times)
        local h = { _cancelled = false }
        local left = times
        local function step()
            if h._cancelled then return end
            fn(h)
            if left then left = left - 1 if left <= 0 then return end end
            C_Timer.After(sec, step)
        end
        function h:Cancel() self._cancelled = true end
        function h:IsCancelled() return self._cancelled end
        C_Timer.After(sec, step)
        return h
    end,
}
C_Timer.NewTimer = function(sec, fn) return C_Timer.NewTicker(sec, fn, 1) end

local function runDue(limit)
    local guard = 0
    while true do
        local best, bi
        for i, t in ipairs(T.timers) do
            if t.at <= limit and (not best or t.at < best.at or (t.at == best.at and t.seq < best.seq)) then best, bi = t, i end
        end
        if not best then return end
        table.remove(T.timers, bi)
        if best.at > T.now then T.now = best.at end
        best.fn()
        guard = guard + 1
        if guard > 20000 then error("relogio em laco: mais de 20000 retornos", 3) end
    end
end

-- anda o tempo; roda relogios vencidos e OnUpdate (passo de 0.1 s)
function T.advance(seconds)
    local target = T.now + seconds
    while T.now < target - 1e-9 do
        local step = math.min(0.1, target - T.now)
        runDue(T.now + step)
        T.now = math.max(T.now, math.min(target, T.now + step))
        for _, f in ipairs(frames) do
            local u = rawget(f, "_scripts").OnUpdate
            if u and f._shown then u(f, step) end
        end
    end
    runDue(T.now)
end

-- roda o que esta agendado ate "segundos" a frente sem OnUpdate (padrao 0)
function T.flush(seconds) runDue(T.now + (seconds or 0)) end

-------------------------------------------------------------------------------
-- Jogador, combate, dinheiro, som, chat
-------------------------------------------------------------------------------
T.player = "Azr Teste"
function UnitName(unit) if unit == "player" then return T.player end return T.units and T.units[unit] end
function UnitExists(unit) return unit == "player" or (T.units and T.units[unit] ~= nil) end
function UnitGUID(unit) return unit == "player" and "Player-1-0001" or nil end
function UnitLevel() return 60 end
function UnitClass() return "Warrior", "WARRIOR", 1 end
function UnitFactionGroup() return "Horde", "Horde" end
function GetRealmName() return "Forever" end
function GetLocale() return "enUS" end
function InCombatLockdown() return T.combat end
function UnitAffectingCombat() return T.combat end
function GetMoney() return T.money end
function PlaySound() T.sounds = T.sounds + 1 return true end
function PlaySoundFile() T.sounds = T.sounds + 1 return true end
function IsShiftKeyDown() return T.shift or false end
function IsControlKeyDown() return T.ctrl or false end
function IsAltKeyDown() return T.alt or false end
function GetCursorPosition() return 0, 0 end
function Ambiguate(name) return name end
C_ChatInfo = {
    SendChatMessage = function(text, kind, lang, target)
        T.sent[#T.sent + 1] = { text = text, kind = kind, target = target }
        return true
    end,
}
function T.sentTo(target) local out = {} for _, m in ipairs(T.sent) do if m.target == target then out[#out + 1] = m.text end end return out end

-------------------------------------------------------------------------------
-- Itens e bolsas
-------------------------------------------------------------------------------
Enum = {
    ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Tradegoods = 7, Recipe = 9, Miscellaneous = 15 },
    ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
    AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
    AuctionHouseFilter = { UncommonQuality = 5, RareQuality = 6, EpicQuality = 7 },
    TooltipDataType = { Item = 0 },
}
local QUALITY_COLOR = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

local function itemKey(item)
    if type(item) == "string" then
        if T.items[item] then return item end
        local id = tonumber(item:match("item:(%d+)")) or tonumber(item)
        return id
    end
    return item
end

-- T.item(id, { name=, quality=, ilvl=, classID=, equipLoc=, ... }) -> link
function T.item(id, def)
    def = def or {}
    def.name = def.name or ("Item" .. id)
    def.quality = def.quality or 2
    def.link = def.link or ("|cff" .. (QUALITY_COLOR[def.quality] or "ffffff") .. "|Hitem:" .. id .. "::::::::60:::::|h[" .. def.name .. "]|h|r")
    T.items[id] = def
    return def.link
end

C_Item = {
    GetItemInfo = function(item)
        local d = T.items[itemKey(item)]
        if not d or d.unloaded then return nil end
        return d.name, d.link, d.quality, d.ilvl or 1, d.minLevel or 1, d.typeName or "", d.subTypeName or "",
            d.stack or 1, d.equipLoc or "", d.icon or 134400, d.vendor or 0, d.classID or 15, d.subclassID or 0, d.bind or 0
    end,
    GetItemInfoInstant = function(item)
        local key = itemKey(item)
        local d = T.items[key]
        if not d then return nil end
        return type(key) == "number" and key or d.id, d.typeName or "", d.subTypeName or "", d.equipLoc or "", d.icon or 134400, d.classID or 15, d.subclassID or 0
    end,
    GetDetailedItemLevelInfo = function(item) local d = T.items[itemKey(item)] return d and (d.ilvl or 1) or nil end,
    GetItemCount = function(item) local n = 0
        local id = itemKey(item)
        for _, bag in pairs(T.bags) do for _, s in pairs(bag) do if s.itemID == id then n = n + (s.stackCount or 1) end end end
        return n
    end,
    RequestLoadItemDataByID = function(id) T.requested = T.requested or {}; T.requested[#T.requested + 1] = id end,
    GetItemIconByID = function() return 134400 end,
    DoesItemExistByID = function(id) return T.items[id] ~= nil end,
}
GetItemInfo, GetItemCount = C_Item.GetItemInfo, C_Item.GetItemCount

-- T.put(bag, slot, id, { count=, bound=, locked=, link= }); T.put(bag, slot, nil) esvazia
function T.put(bag, slot, id, opt)
    T.bags[bag] = T.bags[bag] or {}
    if not id then T.bags[bag][slot] = nil return end
    opt = opt or {}
    local d = T.items[id] or {}
    T.bags[bag][slot] = { itemID = id, hyperlink = opt.link or d.link, stackCount = opt.count or 1,
        quality = d.quality or 1, isBound = opt.bound or false, isLocked = opt.locked or false, iconFileID = 134400 }
end
T.bagSize = 16
C_Container = {
    GetContainerNumSlots = function(bag) return (bag >= 0 and bag <= 4) and T.bagSize or 0 end,
    GetContainerItemInfo = function(bag, slot) return T.bags[bag] and T.bags[bag][slot] or nil end,
    GetContainerItemID = function(bag, slot) local s = T.bags[bag] and T.bags[bag][slot] return s and s.itemID or nil end,
    GetContainerItemLink = function(bag, slot) local s = T.bags[bag] and T.bags[bag][slot] return s and s.hyperlink or nil end,
    GetContainerNumFreeSlots = function(bag)
        local used = 0
        for _ in pairs(T.bags[bag] or {}) do used = used + 1 end
        return T.bagSize - used, 0
    end,
}
NUM_BAG_SLOTS = 4
function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end

-------------------------------------------------------------------------------
-- Carga e eventos
-------------------------------------------------------------------------------
function T.load(base, files, addon)
    addon = addon or "Encantador"
    T.NS = {}
    for _, f in ipairs(files) do
        local chunk, err = loadfile(base .. f)
        if not chunk then error("nao carregou " .. f .. ": " .. tostring(err), 2) end
        chunk(addon, T.NS)
    end
    T.fire("ADDON_LOADED", addon)
    T.fire("PLAYER_LOGIN")
    return T.NS
end

-- Como no jogo: so recebe quem registrou o evento.
function T.fire(e, ...)
    local list = {}
    for _, f in ipairs(frames) do list[#list + 1] = f end
    for _, f in ipairs(list) do
        local h = rawget(f, "_scripts").OnEvent
        if h and rawget(f, "_events")[e] then h(f, e, ...) end
    end
end

-------------------------------------------------------------------------------
-- Conferencias
-------------------------------------------------------------------------------
T.passed = 0
function T.eq(a, b, m)
    if a ~= b then error((m or "?") .. ": esperado " .. tostring(b) .. ", veio " .. tostring(a), 2) end
    T.passed = T.passed + 1
end
function T.ok(v, m)
    if not v then error((m or "?") .. ": esperado verdadeiro", 2) end
    T.passed = T.passed + 1
end
function T.near(a, b, tol, m)
    if type(a) ~= "number" or math.abs(a - b) > (tol or 0.5) then error((m or "?") .. ": esperado ~" .. tostring(b) .. ", veio " .. tostring(a), 2) end
    T.passed = T.passed + 1
end
-- nenhum erro capturado pelo addon ate aqui
function T.noErrors(m)
    if #T.errors > 0 then error((m or "sem erros") .. ": " .. T.errors[1], 2) end
    T.passed = T.passed + 1
end
function T.findText(pat)
    for _, f in ipairs(frames) do if f._shown and f._text:find(pat, 1, true) then return f end end
end
function T.done(name)
    T.noErrors(name)
    T.say(string.format("OK %s (%d conferencias)", name, T.passed))
end

return T
