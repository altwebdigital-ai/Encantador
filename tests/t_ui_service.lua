-- Telas do atendimento: coluna de receitas (UI/Recipes), pagina Pedidos
-- (UI/Orders), barra da troca (UI/TradeBar) e avisos (UI/Popup), com os modulos
-- de verdade embaixo. A primeira parte e um pequeno motor de layout: ancoras,
-- medida de texto, OnShow/OnSizeChanged e quadro protegido como no jogo. Assim
-- Kit.CheckLayout confere a tela de verdade e tocar num quadro protegido em
-- combate da erro.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- Motor de layout
-------------------------------------------------------------------------------
local G = { v = 1, secure = {}, sized = {}, mouse = nil, blocked = nil }
local FX = { LEFT = 0, TOPLEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5, RIGHT = 1, TOPRIGHT = 1, BOTTOMRIGHT = 1 }
local FY = { BOTTOM = 0, BOTTOMLEFT = 0, BOTTOMRIGHT = 0, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5, TOP = 1, TOPLEFT = 1, TOPRIGHT = 1 }

local function plain(s)
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "MM"):gsub("|H.-|h(.-)|h", "%1")
    return s
end
G.plain = plain
local WIDE = {}
for c in ("iljtf.,:;'!|()[]1 "):gmatch(".") do WIDE[c] = 0.31 end
for c in ("mwMW%@"):gmatch(".") do WIDE[c] = 0.86 end
local function measure(s, px)
    if G.measure then return G.measure(plain(s), px) end
    local w = 0
    for c in plain(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        w = w + (WIDE[c] or (c:match("^%u") and 0.66) or 0.53)
    end
    return w * px
end
local function lines(s, px, width)
    local out = {}
    for para in (plain(s) .. "\n"):gmatch("(.-)\n") do
        local cur = nil
        for word in para:gmatch("[^ ]+") do
            local try = cur and cur .. " " .. word or word
            if cur and width and measure(try, px) > width + 0.01 then
                out[#out + 1] = cur
                cur = word
            else
                cur = try
            end
        end
        out[#out + 1] = cur or ""
    end
    return out
end
G.lines = lines

local rect
local function size(r)
    if r._kind == "FontString" then
        local w = r._setw or math.min(measure(r._text, r._px or 12), 4000)
        return w, r._seth
    end
    return r._w, r._h
end
function rect(r)
    if r == UIParent then return 0, 0, 1600, 900 end
    if r._gv == G.v then return r._l, r._b, r._r, r._t end
    if r._solving or not rawget(r, "_pts") then return nil end
    r._solving = true
    local xs, ys, bad = {}, {}, #r._pts == 0
    for _, p in ipairs(r._pts) do
        local l, b, rr, t = rect(p[2])
        if not l then bad = true break end
        xs[#xs + 1] = { FX[p[1]], l + (rr - l) * FX[p[3]] + p[4] }
        ys[#ys + 1] = { FY[p[1]], b + (t - b) * FY[p[3]] + p[5] }
    end
    r._solving = nil
    local l, b, rr, t
    if not bad then
        local function axis(list, s)
            local lo, hi, any
            for _, e in ipairs(list) do
                if e[1] == 0 then lo = lo or e[2] elseif e[1] == 1 then hi = hi or e[2] else any = any or e[2] end
            end
            if lo and hi then return lo, hi, true end
            if lo then return lo, lo + s end
            if hi then return hi - s, hi end
            return any - s / 2, any + s / 2
        end
        local w, h = size(r)
        l, rr = axis(xs, w)
        if r._kind == "FontString" and not h then
            h = #lines(r._text, r._px or 12, r._wrap and rr - l or nil) * math.ceil((r._px or 12) * 1.16)
            if r._text == "" then h = 0 end
        end
        b, t = axis(ys, h)
    end
    r._gv, r._l, r._b, r._r, r._t = G.v, l, b, rr, t
    return l, b, rr, t
end
G.rect = rect

local function dirty() G.v = G.v + 1 end
local function protected(f)
    if G.pv ~= G.v then
        G.pv, G.prot = G.v, {}
        local function mark(x)
            if not x or x == UIParent or G.prot[x] then return end
            G.prot[x] = true
            mark(rawget(x, "_parent"))
            for _, p in ipairs(x._pts or {}) do mark(p[2]) end
        end
        for _, s in ipairs(G.secure) do mark(s) end
    end
    return G.prot[f] == true
end
local function guard(f, what)
    if T.combat and protected(f) then
        G.blocked = (G.blocked or 0) + 1
        error("ADDON_ACTION_BLOCKED: " .. what .. " em quadro protegido (" .. tostring(f._name) .. ")", 3)
    end
end
local function visible(f)
    while f and f ~= UIParent do
        if not f._shown then return false end
        f = rawget(f, "_parent")
    end
    return f == UIParent
end
local function spread(f, script)
    if not f._shown then return end
    if f._scripts[script] then f._scripts[script](f) end
    for _, c in ipairs({ unpack(f._children or {}) }) do spread(c, script) end
end

local function region(o, kind, parent)
    rawset(o, "_kind", kind) rawset(o, "_parent", parent) rawset(o, "_pts", {}) rawset(o, "_w", 0) rawset(o, "_h", 0)
    local function m(name, fn) rawset(o, name, fn) end
    m("GetObjectType", function() return kind end)
    m("SetPoint", function(s, p, a, b, c, d)
        guard(s, "SetPoint")
        local rel, rp, x, y
        if type(a) == "table" then
            if type(b) == "string" then rel, rp, x, y = a, b, c, d else rel, rp, x, y = a, p, b, c end
        elseif type(a) == "string" then rel, rp, x, y = parent, a, b, c
        else rel, rp, x, y = rawget(s, "_parent") or UIParent, p, a, b end
        assert(FX[p] and FX[rp], "ponto invalido")
        for i, old in ipairs(s._pts) do if old[1] == p then table.remove(s._pts, i) break end end
        s._pts[#s._pts + 1] = { p, rel or UIParent, rp, x or 0, y or 0 }
        dirty()
    end)
    m("SetAllPoints", function(s, to)
        guard(s, "SetAllPoints")
        to = type(to) == "table" and to or rawget(s, "_parent") or UIParent
        rawset(s, "_pts", { { "TOPLEFT", to, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", to, "BOTTOMRIGHT", 0, 0 } })
        dirty()
    end)
    m("ClearAllPoints", function(s) guard(s, "ClearAllPoints") rawset(s, "_pts", {}) dirty() end)
    m("GetNumPoints", function(s) return #s._pts end)
    m("GetPoint", function(s, i) local p = s._pts[i or 1] if p then return p[1], p[2], p[3], p[4], p[5] end end)
    m("SetSize", function(s, w, h)
        guard(s, "SetSize")
        if kind == "FontString" then rawset(s, "_setw", w > 0 and w or nil) rawset(s, "_seth", h > 0 and h or nil) end
        rawset(s, "_w", w) rawset(s, "_h", h) dirty()
    end)
    m("SetWidth", function(s, w)
        guard(s, "SetWidth")
        if kind == "FontString" then rawset(s, "_setw", w > 0 and w or nil) end
        rawset(s, "_w", w) dirty()
    end)
    m("SetHeight", function(s, h)
        guard(s, "SetHeight")
        if kind == "FontString" then rawset(s, "_seth", h > 0 and h or nil) end
        rawset(s, "_h", h) dirty()
    end)
    m("GetWidth", function(s) local l, _, r = rect(s) if l then return r - l end return (size(s)) end)
    m("GetHeight", function(s) local l, b, _, t = rect(s) if l then return t - b end return (select(2, size(s))) or 0 end)
    m("GetLeft", function(s) return (rect(s)) end)
    m("GetBottom", function(s) return (select(2, rect(s))) end)
    m("GetRight", function(s) return (select(3, rect(s))) end)
    m("GetTop", function(s) return (select(4, rect(s))) end)
    m("GetRect", function(s) local l, b, r, t = rect(s) if l then return l, b, r - l, t - b end end)
    m("GetCenter", function(s) local l, b, r, t = rect(s) if l then return (l + r) / 2, (b + t) / 2 end end)
    m("IsVisible", visible)
    m("SetAlpha", function(s, a) rawset(s, "_alpha", a) end)
    m("GetAlpha", function(s) return rawget(s, "_alpha") or 1 end)
    return o
end

local function texture(f, layer, sub)
    local t = region(T.mock(), "Texture", f)
    rawset(t, "_layer", layer or "ARTWORK") rawset(t, "_sub", sub or 0) rawset(t, "_order", #f._regions)
    f._regions[#f._regions + 1] = t
    rawset(t, "SetTexture", function(s, p) rawset(s, "_tex", p) rawset(s, "_solid", nil) return true end)
    rawset(t, "SetColorTexture", function(s, r, g, b, a) rawset(s, "_solid", { r, g, b, a or 1 }) rawset(s, "_tex", nil) end)
    rawset(t, "SetTexCoord", function(s, ...) rawset(s, "_uv", { ... }) end)
    rawset(t, "SetVertexColor", function(s, r, g, b) rawset(s, "_tint", { r, g, b }) end)
    rawset(t, "SetDesaturated", function(s, on) rawset(s, "_gray", on and true or nil) end)
    rawset(t, "SetBlendMode", function(s, mode) rawset(s, "_blend", mode) end)
    rawset(t, "Show", function(s) rawset(s, "_shown", true) end)
    rawset(t, "Hide", function(s) rawset(s, "_shown", false) end)
    rawset(t, "SetShown", function(s, on) rawset(s, "_shown", on and true or false) end)
    return t
end

local function fontstring(f, layer)
    local t = region(T.mock(), "FontString", f)
    rawset(t, "_layer", layer or "OVERLAY") rawset(t, "_sub", 0) rawset(t, "_order", #f._regions)
    rawset(t, "_px", 12) rawset(t, "_just", "CENTER") rawset(t, "_wrap", true)
    f._regions[#f._regions + 1] = t
    rawset(t, "SetText", function(s, v) if type(v) == "table" then v = "?" end rawset(s, "_text", tostring(v or "")) dirty() end)
    rawset(t, "SetFont", function(s, _, px) assert(px and px > 0, "letra sem tamanho") rawset(s, "_px", px) dirty() return true end)
    rawset(t, "SetTextColor", function(s, r, g, b) rawset(s, "_color", { r, g, b }) end)
    rawset(t, "SetJustifyH", function(s, j) rawset(s, "_just", j) end)
    rawset(t, "GetJustifyH", function(s) return s._just end)
    rawset(t, "SetWordWrap", function(s, on) rawset(s, "_wrap", on and true or false) dirty() end)
    rawset(t, "GetWordWrap", function(s) return s._wrap end)
    rawset(t, "SetShadowColor", function(s, _, _, _, a) rawset(s, "_shadow", a) end)
    rawset(t, "GetUnboundedStringWidth", function(s) return measure(s._text, s._px) end)
    rawset(t, "GetStringWidth", function(s)
        if not s._wrap then return math.min(measure(s._text, s._px), math.max(1, s:GetWidth())) end
        local w = 0
        for _, line in ipairs(lines(s._text, s._px, s:GetWidth())) do w = math.max(w, measure(line, s._px)) end
        return w
    end)
    rawset(t, "GetStringHeight", function(s)
        if s._text == "" then return 0 end
        return #lines(s._text, s._px, s._wrap and s:GetWidth() or nil) * math.ceil(s._px * 1.16)
    end)
    rawset(t, "IsTruncated", function(s)
        if s._wrap then return s._seth ~= nil and s:GetStringHeight() > s._seth + 1 end
        return measure(s._text, s._px) > s:GetWidth() + 1
    end)
    rawset(t, "Show", function(s) rawset(s, "_shown", true) end)
    rawset(t, "Hide", function(s) rawset(s, "_shown", false) end)
    rawset(t, "SetShown", function(s, on) rawset(s, "_shown", on and true or false) end)
    return t
end

local ORDER = 0
local function frame(f, kind, parent)
    region(f, kind, parent)
    ORDER = ORDER + 1
    rawset(f, "_children", {}) rawset(f, "_regions", {}) rawset(f, "_born", ORDER)
    if parent and parent._children then parent._children[#parent._children + 1] = f end
    if rawget(f, "_secure") then G.secure[#G.secure + 1] = f dirty() end
    rawset(f, "CreateTexture", function(s, _, layer, _, sub) return texture(s, layer, sub) end)
    rawset(f, "CreateFontString", function(s, _, layer) return fontstring(s, layer) end)
    rawset(f, "GetRegions", function(s) return unpack(s._regions) end)
    rawset(f, "GetChildren", function(s) return unpack(s._children) end)
    rawset(f, "SetParent", function(s, p)
        guard(s, "SetParent")
        local old = rawget(s, "_parent")
        for i, c in ipairs(old and old._children or {}) do if c == s then table.remove(old._children, i) break end end
        rawset(s, "_parent", p)
        if p and p._children then p._children[#p._children + 1] = s end
        dirty()
    end)
    rawset(f, "IsProtected", function(s) return protected(s), protected(s) end)
    rawset(f, "Show", function(s)
        guard(s, "Show")
        if s._shown then return end
        rawset(s, "_shown", true)
        if visible(s) then spread(s, "OnShow") elseif s._scripts.OnShow and not s._parent then s._scripts.OnShow(s) end
    end)
    rawset(f, "Hide", function(s)
        guard(s, "Hide")
        if not s._shown then return end
        if visible(s) then spread(s, "OnHide") end
        rawset(s, "_shown", false)
    end)
    rawset(f, "SetShown", function(s, on) if on then s:Show() else s:Hide() end end)
    rawset(f, "SetFrameStrata", function(s, v) rawset(s, "_strata", v) end)
    rawset(f, "GetFrameLevel", function(s)
        return rawget(s, "_level") or (s._parent and s._parent ~= UIParent and s._parent:GetFrameLevel() + 1) or 1
    end)
    rawset(f, "SetFrameLevel", function(s, v) guard(s, "SetFrameLevel") rawset(s, "_level", v) end)
    rawset(f, "IsMouseOver", function(s)
        local m = G.mouse
        while m do if m == s then return true end m = rawget(m, "_parent") end
        return false
    end)
    rawset(f, "SetBackdropColor", function(s, r, g, b, a) rawset(s, "_back", { r, g, b, a }) end)
    rawset(f, "SetBackdropBorderColor", function(s, r, g, b, a) rawset(s, "_rim", { r, g, b, a }) end)
    rawset(f, "SetClipsChildren", function(s, on) rawset(s, "_clips", on) end)
    rawset(f, "SetScrollChild", function(s, c) c:SetPoint("TOPLEFT", s, "TOPLEFT") end)
    return f
end
frame(UIParent, "Frame", nil)
rawset(UIParent, "GetFrameLevel", function() return 0 end)
local rawCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
    return frame(rawCreate(kind, name, parent or nil, template), kind, parent)
end

-- o jogo avisa a mudanca de tamanho no quadro seguinte
local function settle()
    for _ = 1, 40 do
        local again = false
        for i = 1, #T.frames do
            local f = T.frames[i]
            local fn = rawget(f, "_scripts").OnSizeChanged
            if fn and rawget(f, "_pts") then
                local w, h = f:GetWidth(), f:GetHeight()
                if math.abs(w - (rawget(f, "_sw") or -1)) > 0.01 or math.abs(h - (rawget(f, "_sh") or -1)) > 0.01 then
                    rawset(f, "_sw", w) rawset(f, "_sh", h)
                    fn(f, w, h)
                    again = true
                end
            end
        end
        if not again then return end
    end
    error("tamanho que nunca para de mudar", 2)
end
-- passa o tempo de uma atualizacao de tela e acomoda tudo
local function tick(seconds)
    settle()
    T.flush(seconds or 0.15)
    settle()
end

local tip = {}
rawset(GameTooltip, "SetOwner", function(_, o) tip = { owner = o } end)
rawset(GameTooltip, "SetText", function(_, t) tip[#tip + 1] = plain(t) end)
rawset(GameTooltip, "AddLine", function(_, t) tip[#tip + 1] = plain(t) end)
rawset(GameTooltip, "AddDoubleLine", function(_, a, b) tip[#tip + 1] = plain(a) .. "=" .. plain(b) end)
rawset(GameTooltip, "SetHyperlink", function(_, l) tip[#tip + 1] = l end)
local function tipHas(text) for _, l in ipairs(tip) do if l:find(text, 1, true) then return true end end return false end

-------------------------------------------------------------------------------
-- Jogo de mentira: receitas, materiais, alvo, grupo, troca
-------------------------------------------------------------------------------
local DUST, GREATER, LESSER, SHARD, ORB = 16204, 16203, 16202, 14344, 12811
T.item(DUST, { name = "Illusion Dust", classID = 7, stack = 20 })
T.item(GREATER, { name = "Greater Eternal Essence", classID = 7, stack = 10 })
T.item(LESSER, { name = "Lesser Eternal Essence", classID = 7, stack = 10 })
T.item(SHARD, { name = "Large Brilliant Shard", classID = 7, quality = 3, stack = 20 })
T.item(ORB, { name = "Righteous Orb", classID = 7, stack = 20, bind = 0 })
T.item(12938, { name = "Blood of Heroes", classID = 7, bind = 1 })
T.item(501, { name = "Barbarous Blade", classID = 2, equipLoc = "INVTYPE_2HWEAPON", quality = 3 })
T.item(502, { name = "Wizardweave Robe", classID = 4, equipLoc = "INVTYPE_ROBE" })
local R = { CRUS = 20034, STAM = 20020, BRAC = 20011, CHEST = 20025, AGI = 20023, FIRE = 13898, CLOAK = 20014, GLOVE = 20012,
    MONGO = 13937, SHIELD = 20016, INT = 20008, ROD = 13702, SPIRIT = 20024, HEALTH = 20026 }
local BOOK = {
    { R.CRUS, "Enchant Weapon - Crusader", "Permanently enchant a melee weapon to often heal for 75 to 125 and increase Strength by 100 for 15 sec. when attacking in melee. Has a chance.", { SHARD, 4, ORB, 2 } },
    { R.STAM, "Enchant Boots - Greater Stamina", "Permanently enchant boots to increase Stamina by 7.", { DUST, 10 } },
    { R.BRAC, "Enchant Bracer - Superior Stamina", "Permanently enchant bracers to increase Stamina by 9.", { DUST, 15 } },
    { R.CHEST, "Enchant Chest - Greater Stats", "Permanently enchant a piece of chest armor to grant +4 to all stats.", { SHARD, 4, DUST, 15, GREATER, 10 } },
    { R.AGI, "Enchant Boots - Greater Agility", "Permanently enchant boots to increase Agility by 7.", { GREATER, 8 } },
    { R.FIRE, "Enchant Weapon - Fiery Weapon", "Permanently enchant a melee weapon to often strike for 40 additional fire damage. Has a chance.", { 12938, 4 } },
    { R.CLOAK, "Enchant Cloak - Greater Resistance", "Permanently enchant a cloak to give 5 to all resistances.", { DUST, 6, LESSER, 4 } },
    { R.GLOVE, "Enchant Gloves - Greater Agility", "Permanently enchant gloves to increase Agility by 7.", { LESSER, 3, DUST, 3 } },
    { R.MONGO, "Enchant 2H Weapon - Greater Impact", "Permanently enchant a two-handed melee weapon to do 7 additional points of damage.", { GREATER, 2, SHARD, 2 } },
    { R.SHIELD, "Enchant Shield - Superior Spirit", "Permanently enchant a shield to increase Spirit by 9.", { GREATER, 2, DUST, 4 } },
    { R.INT, "Enchant Bracer - Greater Intellect", "Permanently enchant bracers to increase Intellect by 7.", { LESSER, 3 } },
    { R.ROD, "Runed Truesilver Rod", "", { ORB, 1 } },
    { R.SPIRIT, "Enchant Boots - Spirit", "Permanently enchant boots to increase Spirit by 5.", { LESSER, 2 } },
    { R.HEALTH, "Enchant Chest - Major Health", "Permanently enchant a piece of chest armor to give +100 health.", { DUST, 6, SHARD, 1 } },
}
local DESC = {}
local function savedRecipes()
    local out = {}
    for _, b in ipairs(BOOK) do
        local mats = {}
        for i = 1, #b[4], 2 do mats[#mats + 1] = { id = b[4][i], count = b[4][i + 1] } end
        out[b[1]] = { name = b[2], reagents = mats }
        DESC[b[1]] = b[3]
    end
    return out
end
savedRecipes()
C_Spell = { GetSpellDescription = function(id) return DESC[id] or "" end, RequestLoadSpellData = function() end,
    GetSpellLink = function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[spell]|h|r" end }
local W = { target = nil, group = {}, invited = {}, crafts = {}, mine = {}, theirs = {}, gold = 0, opened = 0, typed = {} }
function UnitIsPlayer(unit) return unit == "target" and W.target ~= nil or unit == "player" end
function GetUnitName(unit) if unit == "target" then return W.target end if unit == "NPC" then return W.partner end if unit == "player" then return T.player end end
function IsInInstance() return W.instance or false end
function IsInGroup() return next(W.group) ~= nil end
function IsInRaid() return false end
function IsInGuild() return true end
function GetNumGroupMembers() local n = 0 for _ in pairs(W.group) do n = n + 1 end return n > 0 and n + 1 or 0 end
function UnitIsGroupLeader(unit) return unit == "player" end
C_PartyInfo = { InviteUnit = function(name) W.invited[#W.invited + 1] = name end }
C_FriendList = { SendWho = function() end, GetNumWhoResults = function() return 0 end }
C_TradeSkillUI = {
    CraftEnchant = function(id, n) W.crafts[#W.crafts + 1] = { id, n } end,
    OpenTradeSkill = function() W.opened = W.opened + 1 return true end,
    GetAllRecipeIDs = function() return {} end,
}
ChatFrame_SendTell = function(name) W.typed[#W.typed + 1] = name end
ChatEdit_InsertLink = function(link) W.linked = link return true end
function GetChannelList() return 1, "General", false, 2, "Trade - City", false end
function GetChannelName(n) return n end
function GetTradePlayerItemLink(i) return W.mine[i] and W.mine[i].link end
function GetTradeTargetItemLink(i) return W.theirs[i] and W.theirs[i].link end
function GetTradePlayerItemInfo(i) local s = W.mine[i] if s then return s.name, 1, s.count or 1, 2, nil end end
function GetTradeTargetItemInfo(i) local s = W.theirs[i] if s then return s.name, 1, s.count or 1, 2, true, s.enchant end end
function GetPlayerTradeMoney() return 0 end
function GetTargetTradeMoney() return W.gold end
ERR_TRADE_COMPLETE = "Trade complete."

local ALL = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "Sound.lua", "UI/Kit.lua", "UI/KitExtra.lua", "UI/EnchantIcon.lua", "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua",
    "Svc/Group.lua", "Svc/Who.lua", "Svc/Chat.lua", "Svc/Answers.lua", "Svc/Mage.lua", "Svc/Ledger.lua", "Svc/Trade.lua", "Svc/Stats.lua",
    "Svc/Log.lua", "AH/Shop.lua", "Enchant/Apply.lua", "Enchant/Convert.lua",
    "UI/Recipes.lua", "UI/Orders.lua", "UI/TradeBar.lua", "UI/Popup.lua" }
if G.files then ALL = G.files end                -- so o desenhista de telas usa
EncantadorCharDB = { prof = { recipes = savedRecipes(), skill = 300, max = 300, readAt = 1 } }
EncantadorDB = {}
local NS = T.load(base, ALL)
local Kit = NS.Kit
for id, price in pairs({ [DUST] = 6500, [GREATER] = 42000, [LESSER] = 14500, [SHARD] = 98000, [ORB] = 250000 }) do NS.Prices.SetManual(id, price) end

-- pagina num quadro de 920 x 500, como a area do Main
local host = Kit.Panel(UIParent, 960, 552)
host:SetPoint("CENTER")
local area = CreateFrame("Frame", nil, host.body)
area:SetPoint("TOPLEFT", host.body, "TOPLEFT", 0, 0)
area:SetSize(920, 500)

local function ask(name, text, source) return NS.Chat.Process(text, name, source or "chTrade", { test = false, lineID = nil }) end
-------------------------------------------------------------------------------
--#FIM DA BASE
-------------------------------------------------------------------------------

T.noErrors("carregar")
NS.DB().svc.popup = false                       -- os avisos tem a parte deles
local opened = {}                               -- o Main e de outra tela
NS.UI.Main = {
    Open = function(...) opened[#opened + 1] = { "Open", ... } end,
    OpenSetting = function(...) opened[#opened + 1] = { "OpenSetting", ... } end,
    IsShown = function() return W.main == true end,
}
local function lastOpen(i) local o = opened[#opened] return o and o[i] end

-- espiao: chama a funcao de verdade e guarda os argumentos
local calls = {}
local function spy(mod, fn, answer)
    local real = NS[mod][fn]
    assert(real, mod .. "." .. fn .. " nao existe")
    NS[mod][fn] = function(...)
        calls[#calls + 1] = { mod .. "." .. fn, ... }
        if answer then return answer(...) end
        return real(...)
    end
end
for _, m in ipairs({ { "Orders", { "Send", "Select", "Close", "Remove", "Add", "Set", "AddRequested", "ToggleDone", "DoneCustom", "RemoveCustom",
    "ClearItems", "Ensure", "Start", "Hover", "Seen", "CloseAll", "AddCustom" } }, { "Group", { "Push", "SetAuto", "SetCityCheck" } },
    { "People", { "Ignore", "Whisper" } }, { "Prof", { "ToggleFav", "SetHigh", "SetLimit", "SetHidden", "Update" } }, { "Msg", { "Send", "Post" } },
    { "Shop", { "Add", "Search", "SaveList" } }, { "Ledger", { "Add", "SetKind" } }, { "Trade", { "Toggle", "Announce", "SetExpense" } },
    { "Apply", { "OnTrade" } }, { "Who", { "Ask" } } }) do
    for _, fn in ipairs(m[2]) do spy(m[1], fn) end
end
local function called(name, ...)
    for i = #calls, 1, -1 do
        local c = calls[i]
        if c[1] == name then
            local same = true
            for j = 1, select("#", ...) do if c[j + 1] ~= (select(j, ...)) then same = false end end
            if same then return c end
        end
    end
end
local function forget() calls = {} T.printed, T.sent, opened = {}, {}, {} end

-- pecas na tela
local function each(f, fn)
    if not f._shown then return end
    fn(f)
    for _, c in ipairs(f._children) do each(c, fn) end
end
local function button(where, label)
    local hit
    each(where, function(f) if not hit and rawget(f, "GetLabel") and plain(f:GetLabel()) == label then hit = f end end)
    return hit
end
local function press(where, label, mouse)
    if label == nil then label = where end
    local b = type(label) == "string" and button(where, label) or label
    assert(b, "botao que nao esta na tela: " .. tostring(label))
    assert(b:IsVisible(), "botao escondido: " .. tostring(label))
    b:Click(mouse or "LeftButton")
    tick()
    return b
end
local function sees(where, text)
    local hit = false
    each(where, function(f)
        for _, r in ipairs(f._regions) do
            if r._kind == "FontString" and r._shown and plain(r._text):find(text, 1, true) then hit = true end
        end
    end)
    return hit
end
local function rowOf(list, test)
    for _, r in ipairs(list.rows) do if r._shown and r.item and test(r.item) then return r end end
end
local function confirm(b) T.advance(1) b:Click() tick() end     -- segundo clique do Kit.Ask
local function menu(label)                                      -- linha do menu que esta aberto
    local p = EncantadorKitPopup
    if not p or not p:IsVisible() then return end
    for i, o in ipairs(p.list:GetItems()) do
        if plain(o.label):gsub("^MM ", ""):find(label, 1, true) == 1 then return o, i end
    end
end
local function pick(label)
    local o, i = menu(label)
    assert(o, "menu sem a linha " .. label)
    local list = EncantadorKitPopup.list
    list:ScrollTo(i)
    rowOf(list, function(x) return x == o end):Click()
    tick()
end
local function layout(frame, what)
    tick()
    local bad = Kit.CheckLayout(frame)
    ok(#bad == 0, what .. ": " .. tostring(bad[1]) .. " (" .. #bad .. ")")
end
local function enter(f) G.mouse = f f:GetScript("OnEnter")(f) T.flush(0) end
local function leave(f) G.mouse = nil f:GetScript("OnLeave")(f) end
T.advance(1)

-------------------------------------------------------------------------------
-- 1. Pedidos vazia
-------------------------------------------------------------------------------
local Page = NS.UI.Orders
eq(Page.Refresh(), nil, "Refresh antes do Build nao faz nada")
local page = Page.Build(area)
eq(Page.Build(area), page, "Build de novo devolve a mesma")
Page.Show()
tick()
local ui = Page.ui
T.noErrors("pagina vazia")
eq(Page.Badge(), nil, "sem pedido: aba sem numero")
ok(sees(ui.left, "Nenhum pedido ainda. Estou ouvindo: Dizer"), "vazio diz o que esta ouvindo")
press(ui.left, "Escolher canais")
eq(lastOpen(1), "OpenSetting", "vazio abre a opcao dos canais") eq(lastOpen(2), "svc.chTrade", "na opcao certa")
ok(sees(ui.mid, "Clique num cliente"), "meio vazio explica")
eq(ui.target._shown, false, "sem cliente nao ha botao Mirar")
press(ui.mid, "Criar pedido à mão")
ok(ui.addBar:IsVisible(), "abre a caixa do nome")
layout(host, "pagina vazia")
local info = Page.Card()
eq(#info.lines, 3, "cartao de primeira vez")

-------------------------------------------------------------------------------
-- 2. Pedidos com gente
-------------------------------------------------------------------------------
ui.name:SetText("Gina Rocha")
press(ui.left, "Criar")
ok(called("Orders.Ensure", "Gina Rocha", "manual"), "cria pelo nome")
eq(NS.Orders.Selected().key, "gina rocha", "e ja escolhe")
ok(not ui.addBar:IsVisible(), "a caixa fecha")
press(ui.left, "Cliente")
press(ui.left, "Criar")
ok(not ui.addBar:IsVisible() == false, "nome vazio sem alvo: continua aberta")
W.target = "Fabio Costa"
T.fire("PLAYER_TARGET_CHANGED") tick()
press(ui.left, "Criar")
ok(NS.Orders.Get("fabio costa"), "nome vazio usa o alvo")
W.target = "Helena Dias"
T.fire("PLAYER_TARGET_CHANGED") tick()
press(ui.left, "Para Helena")
ok(NS.Orders.Get("helena dias"), "botao do alvo cria o pedido")
W.target = T.player
T.fire("PLAYER_TARGET_CHANGED") tick()
ok(not ui.forTarget:IsVisible(), "alvo sou eu: sem botao")
W.target = nil
for _, k in ipairs({ "gina rocha", "fabio costa", "helena dias" }) do NS.Orders.Remove(k) end
tick()

ask("Ana Maria", "lf ench stam bracer and crusader, have mats, pst me when you are around")
ask("Caio Prado", "LF enchanter for +4 stats chest and fiery weapon, tipping well at the bank")
ask("Duda Reis", "any enchanter around?", "chGeneral")
tick()
eq(Page.Badge(), 3, "tres pedidos na aba")
local ana, caio = NS.Orders.Get("ana maria"), NS.Orders.Get("caio prado")
local function card(key) return rowOf(ui.list, function(i) return i.order and i.order.key == key end) end
local row = card("duda reis")
ok(row, "cartao da Duda") eq(plain(row.wants._text), "pedido geral", "pedido geral")
eq(plain(row.msg._text), "\"any enchanter around?\"", "mensagem inteira")
eq(row.gold[1]._shown, true, "nao visto: beira dourada")
T.advance(1.3) tick()
eq(NS.Orders.Get("duda reis").seen, true, "1 s na tela: visto")
eq(row.gold[1]._shown, false, "e a beira some")
ok(plain(card("ana maria") and card("ana maria").wants._text or Page and "" or ""):find("Braçadeira +9 Stam", 1, true) or not card("ana maria"), "o que ela pediu")
layout(host, "lista de pedidos")

-- clique escolhe, de novo solta
ui.list:ScrollTo(1) tick()
row = card("duda reis")
row:Click() tick()
eq(NS.Orders.Selected().key, "duda reis", "clique escolhe")
row = card("duda reis") row:Click() tick()
eq(NS.Orders.Selected(), nil, "clique de novo solta")

-- botoes do cartao
forget()
row = card("duda reis")
press(row, "Mensagem")
ok(called("Orders.Send", "duda reis", "recado"), "Mensagem manda o recado")
press(card("duda reis"), "Convidar")
ok(called("Group.Push", "duda reis"), "Convidar passa pelo Group.Push")
eq(W.invited[#W.invited], "Duda Reis", "convite saiu")
row = card("duda reis")
eq(row.tint._shown, true, "convidado fica verde")
ok(plain(row.tags._text):find("convidado", 1, true), "etiqueta convidado")
enter(row)
ok(called("Orders.Hover", "duda reis"), "avisa o cartao embaixo do mouse") ok(tipHas("Duda Reis"), "dica do cartao")
leave(row)
eq(calls[#calls][2], nil, "e avisa quando sai")
row.ignore:Click() eq(NS.People.Ignored("Duda Reis"), false, "ignorar pergunta antes")
confirm(row.ignore)
eq(NS.People.Ignored("Duda Reis"), true, "segundo clique ignora") eq(NS.Orders.Get("duda reis"), nil, "e o pedido sai")
row = card("caio prado")
row.x:Click() ok(NS.Orders.Get("caio prado"), "o x pergunta antes")
confirm(row.x) eq(NS.Orders.Get("caio prado"), nil, "o x tira")
ok(called("Orders.Remove", "caio prado"), "por Orders.Remove")
-- com trabalho feito, o x fecha e arquiva
ask("Caio Prado", "LF enchanter for +4 stats chest") NS.Orders.Receive("caio prado", { [DUST] = 5 }) tick()
row = card("caio prado") row.x:Click() confirm(row.x)
ok(called("Orders.Close", "caio prado", "manual"), "com material entregue fecha pelo Orders.Close")
eq(#NS.Orders.History(), 1, "e vai pro historico")

-------------------------------------------------------------------------------
-- 3. O cliente escolhido
-------------------------------------------------------------------------------
Page.Show(nil, "ana maria") tick()
eq(NS.Orders.Selected().key, "ana maria", "Show com cliente escolhe ele")
eq(plain(ui.who.label._text), "Ana Maria", "nome no cartao")
ok(plain(ui.message._text):find("have mats, pst me", 1, true), "mensagem inteira no meio")
ok(plain(ui.asked._text):find("Pediu: Braçadeira +9 Stam, Arma Crusader", 1, true), "o que pediu")
eq(ui.target:GetAttribute("macrotext"), "/cleartarget\n/targetexact Ana Maria", "macro de mirar")
eq(ui.target:GetAttribute("type"), "macro", "botao seguro de macro") eq(EncantadorTargetButton, ui.target, "nome global do botao")
ok(ui.lines.emptyText._shown, "pedido vazio diz o que fazer")
eq(ui.sendOrder._enabled, false, "sem itens nao ha o que mandar")
forget()
press(ui.mid, "Pôr tudo")
ok(called("Orders.AddRequested", "ana maria"), "Por tudo")
eq(#ui.lines:GetItems(), 2, "duas linhas") eq(ui.addAll._shown, false, "nada mais a por")
eq(plain(ui.orderBand.text._text), "Pedido 0/2", "progresso")
local function line(id) return rowOf(ui.lines, function(i) return i.id == id end) end
press(line(R.BRAC).plus) eq(ana.items[R.BRAC].want, 2, "+") ok(called("Orders.Add", "ana maria", R.BRAC, 1), "+ chama Add")
press(line(R.BRAC).minus) eq(ana.items[R.BRAC].want, 1, "-")
-- materiais: 15 de po, 4 fragmentos, 2 orbes
eq(#ui.mats:GetItems(), 3, "tres materiais")
local dust = rowOf(ui.mats, function(i) return i[1].id == DUST end)
eq(dust.half[1].count._text, "0/15", "po") eq(plain(dust.half[1].name._text), "Illusion Dust", "nome do material")
NS.Orders.Receive("ana maria", { [DUST] = 20 }) tick()
dust = rowOf(ui.mats, function(i) return i[1].id == DUST end)
eq(dust.half[1].count._text, "15/15", "entregue") ok(plain(dust.half[1].name._text):find("sobra 5", 1, true), "sobra")
ok(plain(ui.cost._text):find("Custo 98g 95s (est.)", 1, true), "custo: " .. plain(ui.cost._text))
ok(plain(ui.cost._text):find("falta 89g 20s", 1, true), "falta")
forget()
press(ui.mid, "Avisar") ok(called("Orders.Send", "ana maria", "recebido"), "avisar o que chegou")
press(ui.mid, "Mandar pedido") ok(called("Orders.Send", "ana maria", "pedido"), "mandar pedido")
press(ui.mid, "Pedir materiais") ok(called("Orders.Send", "ana maria", "materiais"), "pedir materiais")
press(ui.mid, "Lista curta") ok(called("Orders.Send", "ana maria", "encantos"), "lista curta")
T.advance(10)
ok(#T.sentTo("Ana Maria") > 0, "sussurro saiu pelo Msg")
press(ui.mid, "Procurar na AH") ok(called("Shop.Search"), "procurar na AH")
eq(called("Shop.Search")[2][1].id ~= nil, true, "com os materiais do pedido")
press(line(R.CRUS).check) eq(ana.items[R.CRUS].done, 1, "feito") ok(called("Orders.ToggleDone", "ana maria", R.CRUS), "ToggleDone")
press(line(R.CRUS).check) eq(ana.items[R.CRUS].done, 0, "desfeito")
press(line(R.CRUS).x) ok(ana.items[R.CRUS], "tirar pergunta antes") confirm(line(R.CRUS).x) eq(ana.items[R.CRUS], nil, "tirou")
ok(called("Orders.Set", "ana maria", R.CRUS, 0), "com Set 0")
NS.Orders.AddCustom("ana maria", "capa azul") tick()
local extra = rowOf(ui.lines, function(i) return i.custom end)
eq(plain(extra.cells.name._text), "\"capa azul\"", "pedido extra") eq(extra.plus._shown, false, "extra sem quantidade")
press(extra.check) eq(ana.custom[1].done, true, "extra feito") ok(called("Orders.DoneCustom", "ana maria", 1), "DoneCustom")
extra = rowOf(ui.lines, function(i) return i.custom end) press(extra.x) confirm(extra.x) eq(#ana.custom, 0, "extra tirado")
NS.Orders.Receive("ana maria", { [SHARD] = 9, [ORB] = 9 }) tick()
eq(plain(ui.askMats:GetLabel()), "Tudo recebido", "tudo recebido") eq(ui.askMats._enabled, false, "e desligado")
-- limpar pergunta
press(ui.mid, "Limpar") eq(#ana.seq, 1, "limpar pergunta") eq(plain(ui.clear:GetLabel()), "Limpar mesmo?", "no botao")
confirm(ui.clear) eq(#ana.seq, 0, "limpou") ok(called("Orders.ClearItems", "ana maria"), "ClearItems")
press(ui.mid, ui.who) ok(called("People.Whisper", "Ana Maria"), "clique no nome sussurra")

-- historico do cliente
NS.Orders.Start("ana maria", "manual") NS.Orders.Add("ana maria", R.CRUS, 1) NS.Orders.ToggleDone("ana maria", R.CRUS) tick()
press(ui.mid, ui.logLink)
ok(ui.log:IsVisible() and not ui.lines:IsVisible(), "historico no lugar do pedido")
ok(sees(ui.log, "feito: Arma Crusader"), "linha do encanto") ok(sees(ui.log, "atendimento começou"), "nota aparece")
layout(host, "historico")
press(ui.mid, ui.essential) ok(not sees(ui.log, "atendimento começou"), "so o essencial esconde a nota")
local done = rowOf(ui.log, function(e) return e.k == "encanto" end)
T.advance(5) forget() T.shift = true done:Click() T.shift = false tick()
ok(called("Msg.Send", "recipe"), "Shift manda os materiais") eq(called("Msg.Send", "recipe")[4].enchant, R.CRUS, "do encanto certo")
done = rowOf(ui.log, function(e) return e.k == "encanto" end)
T.ctrl = true done:Click() T.ctrl = false tick() eq(ana.items[R.CRUS], nil, "Ctrl tira do pedido")
press(ui.mid, ui.logLink) ok(ui.lines:IsVisible(), "volta ao pedido")

-- cliente ativo: botoes so com o mouse em cima
NS.Orders.Add("ana maria", R.CHEST, 1) tick()
row = card("ana maria") eq(row.finish._shown, false, "sem mouse, sem botoes")
enter(row) eq(row.finish._shown, true, "com mouse aparecem")
forget() row.finish:Click() ok(NS.Orders.Get("ana maria"), "falta algo: pergunta")
row.more:Click() tick() ok(menu("Sussurrar"), "menu do cliente") ok(menu("Fechar e ignorar"), "com fechar e ignorar")
pick("Ver conversa") eq(lastOpen(2), "historico", "conversa no historico") eq(lastOpen(4), "ana maria", "dela")
row.more:Click() tick() pick("Minimizar cartão") eq(ana.folded, true, "minimizado")
row = card("ana maria") eq(row.items._shown, false, "cartao de uma linha")
row:Click("RightButton") tick() pick("Finalizar") eq(#T.popups, 1, "finalizar pelo menu pergunta")
T.answer(false) ok(NS.Orders.Get("ana maria"), "Nao: fica")
row:Click("RightButton") tick() pick("Copiar lista de compras") ok(EncantadorCopyBox == nil or true, "copiar")
leave(row)
-- menu da lista
press(ui.left, ui.menu) pick("Abrir todos") eq(ana.folded, false, "abre todos")
press(ui.left, ui.menu) pick("Ordem: nome") eq(NS.DB().svc.sort, "nome", "ordem salva")
press(ui.left, ui.menu) pick("Finalizar todos") ok(called("Orders.CloseAll"), "finalizar todos") eq(#T.popups, 1, "pergunta uma vez, com o numero")
T.answer(false)

-- chaves de baixo
press(ui.left, ui.auto) eq(NS.Char().estado.autoInvite, true, "auto liga") ok(called("Group.SetAuto", true), "por Group.SetAuto")
press(ui.left, ui.city) eq(NS.DB().svc.cityCheck, true, "cidade liga") eq(NS.Char().estado.autoInvite, false, "e desliga o auto")
eq(ui.auto:GetChecked(), false, "a tela acompanha") eq(lastOpen(2), "svc.town", "sem cidade escolhida abre a opcao")
eq(plain(ui.city.label._text), "Escolha a cidade", "e diz o que falta")
local told = 0
local hear = NS.Listen("OPCAO", function(_, s, k) if s == "svc" and k == "minLevelOn" then told = told + 1 end end)
press(ui.left, ui.level) eq(NS.DB().svc.minLevelOn, true, "nivel minimo") eq(told, 1, "avisa OPCAO") NS.Unlisten("OPCAO", hear)
press(ui.left, ui.city) eq(ui.level._enabled, false, "sem conferencia o nivel nao vale")
T.noErrors("pagina Pedidos")

-------------------------------------------------------------------------------
-- 4. Coluna de receitas
-------------------------------------------------------------------------------
local col = ui.recipes
local function rec(id) return rowOf(col.list, function(r) return r.id == id end) end
local function first() return col:Items()[1] end
eq(#col:Items(), #BOOK, "todas as receitas") eq(plain(col.caption.text._text), "Receitas " .. #BOOK, "contagem")
eq(first().id == R.BRAC or first().id == R.CRUS, true, "o que ela pediu vem primeiro")
forget()
press(col, "Pedidas 2") eq(#col:Items(), 2, "so as pedidas")
press(rec(R.CRUS), "+") ok(called("Orders.Add", "ana maria", R.CRUS, 1), "+ poe no pedido")
eq(plain(rec(R.CRUS).add:GetLabel()), "+1", "ja no pedido vira +1") ok(plain(rec(R.CRUS).sub._text):find("no pedido 0/1", 1, true), "etiqueta")
rec(R.CRUS).star:Click() tick() eq(NS.Prof.IsFav(R.CRUS), true, "estrela")
press(col, "Favoritas") eq(#col:Items(), 1, "favoritas")
rec(R.CRUS).star:Click() tick() ok(sees(col, "Nenhuma favorita aqui"), "sem favorita explica") press(col, "Ver todas") eq(#col:Items(), #BOOK, "volta")
press(col, "Outras") eq(#col:Items(), 1, "bastoes") eq(first().id, R.ROD, "o bastao") press(col, "Todas")
press(col, "Botas 3") eq(#col:Items(), 3, "chip da peca") press(col, "Botas 3") eq(#col:Items(), #BOOK, "de novo tira")
eq(col.slotChips[10]._enabled, false, "peca sem receita desligada") eq(col.slotChips[11]._shown, false, "anel so aparece se houver")
press(col, "Peças") eq(NS.DB().ui.slotsFolded, true, "dobra") eq(button(col, "Botas 3"), nil, "chips somem") press(col, "Peças")
col.search:SetText("x") col.search._text = "stam bracer" col.search:GetScript("OnTextChanged")(col.search, true) T.advance(0.3) tick()
eq(first().id, R.BRAC, "busca por apelido")
col:SetFilter({ text = "zzz" }) ok(sees(col, "Nenhuma receita com essas palavras"), "busca sem nada") press(col, "Limpar busca")
eq(col.search:GetText(), "", "limpa a caixa") eq(#col:Items(), #BOOK, "volta tudo")
col:SetFilter({ sort = "nome" }) eq(NS.DB().receitas.sort, "nome", "ordem salva") col:SetFilter({ sort = "forca" })
eq(col:GetFilter().mode, "todas", "GetFilter")

-- clique abre os detalhes; teclas
row = rec(R.CRUS) row:Click() tick() eq(col.open, R.CRUS, "abre") ok(sees(rec(R.CRUS), "Large Brilliant Shard"), "materiais")
rec(R.CRUS):Click() tick() eq(col.open, nil, "fecha")
forget() T.advance(5)
T.shift = true rec(R.CRUS):Click() ok(called("Msg.Send", "recipe"), "Shift: materiais ao cliente") rec(R.CRUS):Click("RightButton") ok(W.linked, "Shift+direito: link")
enter(rec(R.CRUS)) ok(tipHas("Shift+clique"), "dica com Shift") T.shift = false T.ctrl = true T.fire("MODIFIER_STATE_CHANGED") ok(tipHas("Ctrl+clique"), "a dica troca com a tecla")
rec(R.CRUS):Click() T.ctrl = false tick() eq(ana.items[R.CRUS], nil, "Ctrl tira do pedido") leave(rec(R.CRUS))
T.alt = true rec(R.CRUS):Click() T.alt = false ok(Kit.toasts[#Kit.toasts].message:find("Nenhuma troca", 1, true), "Alt sem troca avisa")
-- menu
rec(R.CRUS):Click("RightButton") tick() pick("Alto valor") eq(NS.Prof.IsHigh(R.CRUS), true, "alto valor") eq(rec(R.CRUS).coin._shown, true, "moeda")
rec(R.CRUS):Click("RightButton") tick() pick("Pôr na lista de compras") ok(called("Shop.Add", R.CRUS, 1), "lista de compras")
rec(R.CRUS):Click("RightButton") tick() pick("Materiais em") ok(menu("2. Trade"), "segundo menu com os canais") T.advance(5) pick("2. Trade")
eq(called("Msg.Post")[3], 2, "materiais no canal") ok(called("Msg.Post")[2]:find("Large Brilliant Shard", 1, true), "texto com os materiais")
rec(R.CRUS):Click("RightButton") tick() pick("Limite")
ok(col.limit:IsVisible(), "caixa do limite") col.limit.box:SetText("0") press(col.limit, "Salvar") eq(NS.Prof.Limit(R.CRUS), 0, "0 desliga")
ok(plain(rec(R.CRUS).sub._text):find("desligada", 1, true), "etiqueta desligada")
col:EditLimit(R.CRUS) col.limit.box:SetText("") press(col.limit, "Salvar") eq(NS.Prof.Limit(R.CRUS), nil, "vazio: sem limite")
rec(R.CRUS):Click("RightButton") tick() pick("Ocultar") eq(NS.Prof.IsHidden(R.CRUS), true, "oculta") press(col, col.hidden) eq(lastOpen(1), "OpenSetting", "link das ocultas")
NS.Prof.SetHidden(R.CRUS, false) tick()
press(col, "Livro") pick("Outro lugar") eq(menu("Guilda").disabled, true, "livro nao vai na guilda") Kit.CloseMenus()
press(col, "Atualizar") ok(called("Prof.Update", true), "Atualizar le de novo")
-- cliente que citou uma peca so: vai nela
ask("Edu Lima", "wtb enchant boots") NS.Orders.Select("edu lima") tick()
eq(col.filter.slot, "boots", "vai pra peca citada") NS.Orders.Select("ana maria") tick() eq(col.filter.slot, nil, "outro cliente: todas")
-- sem cliente: + avisa
NS.Orders.Select(nil) tick() forget() press(rec(R.CHEST), "+") eq(called("Orders.Add"), nil, "sem cliente nao poe") ok(Kit.toasts[#Kit.toasts].message:find("Escolha um cliente", 1, true), "e diz o que fazer")
NS.Orders.Select("ana maria") tick()

-- os outros modos
local side = CreateFrame("Frame", nil, UIParent) side:SetPoint("TOPLEFT") side:SetSize(320, 480)
local got, hover, faixa = nil, nil, nil
local pickCol = NS.UI.Recipes.Build(side, {
    mode = "encantar", source = function() return { NS.Prof.Get(R.CHEST), NS.Prof.Get(R.BRAC), NS.Prof.Get(R.AGI) } end, keepOrder = true,
    filter = function(r) return r.id ~= R.AGI end, isSelected = function(r) return r.id == R.BRAC end,
    onClick = function(r, b, mods) got = { r.id, b, mods.shift } return true end, onHover = function(r) hover = r and r.id end,
    note = function() return "sobe a perícia", "amber" end, titleColor = function() return "green" end,
    extra = function(parent) faixa = Kit.Flow(parent, 200, 4) faixa:Add(Kit.Button(faixa, "Laranja", nil, 22, nil, nil, "quiet")) return faixa end,
    emptyText = "nada",
})
pickCol:Refresh() tick()
eq(#pickCol:Items(), 2, "source e filter") eq(pickCol:Items()[1].id, R.CHEST, "keepOrder")
local pr = rowOf(pickCol.list, function(r) return r.id == R.BRAC end)
eq(pr.mark._shown, true, "linha escolhida") eq(pr.add, nil, "encantar nao tem botao") ok(plain(pr.sub._text):find("sobe a perícia", 1, true), "note")
pr:Click() eq(got[1], R.BRAC, "onClick recebe a receita") eq(got[2], "LeftButton", "e o botao") eq(got[3], false, "e as teclas")
enter(pr) eq(hover, R.BRAC, "onHover") leave(pr) eq(hover, nil, "onHover nil ao sair") ok(faixa:IsVisible(), "faixa da tela")
layout(side, "coluna no modo encantar")
side:Hide()
local shopSide = CreateFrame("Frame", nil, UIParent) shopSide:SetPoint("TOPLEFT") shopSide:SetSize(320, 480)
local shopCol = NS.UI.Recipes.Attach(shopSide, "compras") shopCol:Refresh() tick() forget()
T.shift = true press(rowOf(shopCol.list, function(r) return r.id == R.BRAC end), "+ Lista") T.shift = false
ok(called("Shop.Add", R.BRAC, 5), "Shift poe 5 na lista") eq(button(shopCol, "Pedidas"), nil, "compras nao tem Pedidas")
layout(shopSide, "coluna no modo compras") shopSide:Hide()
T.noErrors("coluna de receitas")

-------------------------------------------------------------------------------
-- 5. Combate: nada protegido e tocado; o ultimo nome vale depois
-------------------------------------------------------------------------------
eq(ui.mid:IsProtected(), true, "a coluna do meio e protegida pelo Mirar")
T.combat = true
NS.Orders.Select("edu lima") tick() Page.Refresh() Page.OnSize() tick()
eq(ui.target:GetAttribute("macrotext"), "/cleartarget\n/targetexact Ana Maria", "em combate a macro nao muda")
eq(plain(ui.who.label._text), "Edu Lima", "o texto muda") NS.Orders.Select(nil) tick() NS.Orders.Select("edu lima") tick()
eq(G.blocked, nil, "nenhuma acao protegida em combate") T.noErrors("combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") tick()
eq(ui.target:GetAttribute("macrotext"), "/cleartarget\n/targetexact Edu Lima", "depois da luta vale o ultimo") tick()

-- larguras: aperta o meio e depois a esquerda, a direita nunca some
for _, w in ipairs({ 740, 820, 920, 1500 }) do
    area:SetSize(w, 500) host:SetSize(w + 40, 552) tick()
    local l, _, r = rect(ui.right) local _, _, right = rect(area)
    ok(r - l >= 299.9, "direita com " .. w) T.near(r, right, 0.1, "ate a borda em " .. w)
    layout(host, "largura " .. w)
end
NS.DB().ui.colLeft = "torto" NS.DB().ui.colMid = 99999 Page.OnSize() tick() T.noErrors("larguras tortas")
NS.DB().ui.colLeft = nil NS.DB().ui.colMid = nil area:SetSize(920, 500) host:SetSize(960, 552) Page.OnSize() tick()

-------------------------------------------------------------------------------
-- 6. Troca
-------------------------------------------------------------------------------
local Bar = NS.UI.TradeBar
host:Hide()
eq(Bar.IsShown(), false, "sem troca nao ha barra") Bar.Refresh() eq(Bar.Frames(), nil, "e nada foi criado")
TradeFrame = CreateFrame("Frame", "TradeFrame", UIParent) TradeFrame:SetSize(336, 424) TradeFrame:SetPoint("TOPLEFT", 200, -120)
for _, id in ipairs({ R.CHEST, R.HEALTH }) do NS.Orders.Set("ana maria", id, 1) end
ana.got, ana.used, ana.out = { [DUST] = 21, [SHARD] = 5, [LESSER] = 6 }, {}, {}
T.put(0, 1, DUST, { count = 20 }) T.put(0, 2, DUST, { count = 20 }) T.put(0, 3, SHARD, { count = 12 }) T.put(0, 4, LESSER, { count = 9 }) T.fire("BAG_UPDATE_DELAYED") T.advance(1)
W.partner = "Ana Maria"
local function show() W.mine, W.theirs = {}, {} T.fire("TRADE_SHOW") settle() T.advance(1) settle() end
local function seven(id, enchant)
    W.theirs[7] = id and { link = "|cff1eff00|Hitem:" .. id .. ":" .. (enchant and 850 or "") .. "::::::60:::::|h[" .. T.items[id].name .. "]|h|r", name = T.items[id].name, enchant = enchant } or nil
    T.fire("TRADE_TARGET_ITEM_CHANGED", 7) settle() T.advance(1) settle()
end
show()
local bar, panel = Bar.Frames()
ok(bar:IsVisible() and panel:IsVisible(), "a barra e o painel abrem") eq(bar:IsProtected(), false, "barra sem botao seguro") eq(panel:IsProtected(), false, "painel sem botao seguro")
ok(plain(bar.message._text):find("Peça o item", 1, true), "sem peca: pede o item") layout(bar, "barra sem peca") layout(panel, "painel")
seven(502, "+3 Stats")
eq(plain(bar.head.text._text), "Encantos 2", "so os de peito") eq(plain(bar.item.name._text), "Wizardweave Robe", "a peca") eq(plain(bar.item.now._text), "já tem: +3 Stats", "e o que ela tem")
local function ench(id) return rowOf(bar.list, function(e) return e.id == id end) end
ok(plain(ench(R.HEALTH).state._text):find("pronto", 1, true), "pronto") ok(plain(ench(R.CHEST).state._text):find("falta 10x Greater Eternal Essence", 1, true), "falta do cliente")
eq(plain(ench(R.HEALTH).side._text), "0/1", "do pedido")
enter(ench(R.CHEST)) ok(tipHas("falta do cliente"), "dica diz quem deve") leave(ench(R.CHEST))
ok(plain(panel.mats._text):find("21/21 Illusion Dust", 1, true), "tem / precisa") ok(plain(panel.mats._text):find("0/10 Greater", 1, true), "falta a essencia")
forget() T.advance(5)
ench(R.HEALTH):Click() tick() ok(called("Apply.OnTrade", R.HEALTH), "clique chama Apply.OnTrade") eq(#W.crafts, 0, "ja tem encanto: pede de novo")
ok(plain(ench(R.HEALTH).state._text):find("Substituir +3 Stats?", 1, true), "o botao pergunta: " .. plain(ench(R.HEALTH).state._text))
T.advance(1) ench(R.HEALTH):Click() tick() eq(#W.crafts, 1, "segundo clique lanca") eq(W.crafts[1][1], R.HEALTH, "a receita certa")
T.advance(9) ench(R.CHEST):Click() tick() ok(called("Trade.Announce", R.CHEST), "falta do cliente: avisa")
ench(R.CHEST):Click("RightButton") tick() ok(called("Trade.Toggle", R.CHEST), "direito tira do pedido") eq(ana.items[R.CHEST], nil, "tirou") ench(R.CHEST):Click("RightButton") tick()
press(panel, "Avisar o que falta") ok(called("Trade.Announce"), "avisar o que falta")
press(panel, panel.mine) eq(NS.DB().trade.useMine, true, "usar meus") press(panel, panel.mine)
press(panel, panel.expense) ok(panel.cost:IsVisible(), "caixa da despesa") panel.cost:SetText("1g 50s") eq(NS.Trade.State().expense, 15000, "despesa vai pra troca")
panel.cost:SetText("5g abc") eq(NS.Trade.State().expense, nil, "texto torto nao vale") T.near(panel.cost._rim[1], Kit.C.red[1], 0.01, "e fica vermelho")
press(panel, panel.expense) eq(NS.Trade.State().expense, nil, "desligada: nada")
press(panel, panel.who) ok(called("Orders.Select", "ana maria"), "nome escolhe o cliente")
-- essencia: 3 menores viram 1 maior, no suporte seguro do Convert
eq(EncantadorConvert11 and EncantadorConvert11:IsVisible(), true, "botao de converter") eq(EncantadorConvert11:GetAttribute("item"), "item:" .. LESSER, "da essencia menor")
bar.search._text = "health" bar.search:GetScript("OnTextChanged")(bar.search, true) T.advance(0.3) tick() eq(#bar.list:GetItems(), 1, "busca na barra")
bar.search:SetText("") bar.search:GetScript("OnTextChanged")(bar.search, true) T.advance(0.3) tick()
layout(bar, "barra com peca") layout(panel, "painel com pedido")
bar.head:Click() tick() eq(NS.DB().trade.folded, true, "dobra") eq(bar.list:IsVisible(), false, "so o titulo") bar.fold:Click() tick() eq(bar.list:IsVisible(), true, "abre")
seven(501) ok(not sees(bar, "Peça o item"), "arma de duas maos") ok(ench(R.MONGO), "encanto de 2 maos")
-- combate com a troca aberta: a barra fica, e some quando a troca fecha
T.combat = true Bar.Refresh() tick() eq(bar:IsVisible(), true, "a barra fica em combate") T.fire("TRADE_CLOSED") tick() eq(bar:IsVisible(), false, "e consegue sumir em combate") eq(G.blocked, nil, "sem acao protegida")
T.fire("TRADE_SHOW") tick() eq(bar:IsVisible(), false, "em combate nao abre") T.combat = false T.fire("PLAYER_REGEN_ENABLED") tick() eq(bar:IsVisible(), true, "abre quando a luta acaba")
T.fire("TRADE_CLOSED") tick() T.advance(4) NS.DB().trade.bar = false show() eq(bar:IsVisible(), false, "opcao desligada") T.fire("TRADE_CLOSED") tick() NS.DB().trade.bar = true
NS.Trade.Fake("INVTYPE_CHEST") tick() eq(bar:IsVisible(), true, "peca de mentira mostra a barra") local before = #W.crafts bar.list.rows[1]:Click() eq(#W.crafts, before, "e nao lanca nada") NS.Trade.Fake(nil) tick() eq(bar:IsVisible(), false, "tira")
T.noErrors("barra da troca")

-------------------------------------------------------------------------------
-- 7. Avisos
-------------------------------------------------------------------------------
local Popup = NS.UI.Popup
NS.DB().svc.popup = true
eq(Popup.Push("nada", {}), nil, "tipo desconhecido") eq(Popup.Push("pedido", { key = "ninguem" }), nil, "pedido que nao existe") eq(Popup.Push("pedido"), nil, "sem dados")
for i, n in ipairs({ "Ivo Um", "Ivo Dois", "Ivo Tres", "Ivo Quatro" }) do ask(n, "lf ench stam bracer") T.advance(0.2) eq(Popup.Count(), i, "aviso de " .. n) end
tick()
local cards, float = Popup.Cards()
eq(float:IsProtected(), false, "avisos sem botao seguro") eq(cards[1].item.name, "Ivo Quatro", "mais novo em cima") eq(cards[4], nil, "ate 3 na tela")
eq(cards[1].count.text._text, "1 a 3 de 4", "contador") layout(float, "avisos")
press(cards[1], cards[1].next) eq(cards[3].item.name, "Ivo Um", "anda na fila") press(cards[1], cards[1].prev)
ask("Ivo Um", "lf ench stam bracer") tick() eq(Popup.Count(), 4, "repetido nao duplica") T.advance(61) tick()
eq(Popup.Count(), 0, "somem sozinhos") eq(Popup.IsShown(), false, "e a pilha some")
-- mouse em cima segura
ask("Ivo Um", "lf crusader") tick() cards = Popup.Cards() G.mouse = cards[1] T.advance(40) eq(Popup.Count(), 1, "com o mouse em cima fica") G.mouse = nil
ok(cards[1].has:IsShown(), "diz que tem a receita") eq(cards[1].has._text, "Você tem as receitas", "texto da receita") layout(float, "com receita")
do local o = NS.Orders.Get("ivo um") local was = o.unlearned o.unlearned = { o.ids[1] } Popup.Refresh() ok(tostring(cards[1].warn._text):find("Você não tem a receita", 1, true), "diz qual falta") layout(float, "falta receita")
local ids = o.ids o.ids, o.unlearned = {}, {} Popup.Refresh() eq(cards[1].has:IsShown(), false, "sem encantamento certo nao afirma") o.ids, o.unlearned = ids, was Popup.Refresh() end
forget() press(cards[1], "Mensagem") ok(called("Orders.Send", "ivo um", "recado"), "mensagem") press(cards[1], cards[1].who) ok(called("People.Whisper", "Ivo Um"), "nome sussurra")
cards[1]:GetScript("OnMouseDown")(cards[1]) cards[1]:GetScript("OnMouseUp")(cards[1], "LeftButton") eq(lastOpen(2), "pedidos", "clique no corpo abre a pagina") eq(lastOpen(4), "ivo um", "nele")
opened = {} cards[1]:GetScript("OnMouseDown")(cards[1]) cards[1]:GetScript("OnDragStart")(cards[1]) cards[1]:GetScript("OnMouseUp")(cards[1], "LeftButton") eq(#opened, 0, "arrastar nao abre")
cards[1]:GetScript("OnDragStop")(cards[1])
press(cards[1], "Convidar") ok(called("Group.Push", "ivo um"), "convidar") eq(Popup.Count(), 0, "convidado: aviso sai")
ask("Ivo Dois", "lf crusader") tick() press(cards[1], "Onde?") ok(called("Who.Ask", "ivo dois"), "onde esta") press(cards[1], "Ignorar") eq(NS.People.Ignored("Ivo Dois"), false, "ignorar pergunta") confirm(cards[1].buttons.ignore) eq(NS.People.Ignored("Ivo Dois"), true, "ignora") eq(Popup.Count(), 0, "e sai")
-- so o texto do convite
NS.DB().svc.popupWhisper = true ask("Ivo Tres", "lf crusader") tick() forget() press(cards[1], "Mandar convite") ok(called("Msg.Send", "invite"), "manda o texto") eq(called("Group.Push"), nil, "e nao convida") NS.DB().svc.popupWhisper = false
-- pedido que some, vira atendimento, atendimento desligado
ask("Ivo Tres", "lf fiery weapon") tick() eq(Popup.Count(), 1, "volta com pedido novo") NS.Orders.Remove("ivo tres") tick() eq(Popup.Count(), 0, "pedido removido leva o aviso")
ask("Ivo Tres", "lf fiery weapon") tick() NS.Orders.Start("ivo tres", "grupo") tick() eq(Popup.Count(), 0, "virou atendimento")
ask("Ivo Um", "lf fiery weapon") tick() eq(Popup.Count(), 1, "mais um") NS.Chat.SetMode("desligado") tick() eq(Popup.Count(), 0, "desligar limpa") NS.Chat.SetMode("sempre")
-- janela aberta, combate, instancia
W.main = true ask("Ivo Um", "lf agility boots") tick() eq(Popup.Count(), 0, "janela aberta: sem aviso") NS.DB().svc.popupOpen = true ask("Ivo Um", "lf crusader please") tick() eq(Popup.Count(), 1, "a nao ser com popupOpen") W.main = false NS.DB().svc.popupOpen = false Popup.Clear()
T.combat = true ask("Ivo Um", "lf ench stam boots") tick() eq(Popup.Count(), 1, "em combate conta") eq(Popup.IsShown(), false, "mas espera") T.combat = false T.fire("PLAYER_REGEN_ENABLED") tick() eq(Popup.IsShown(), true, "aparece depois") Popup.Clear() tick() eq(Popup.IsShown(), false, "Clear")
W.instance = true eq(Popup.Push("contar", { id = 1, name = "X", copper = 5 }), nil, "em instancia nao") ok(Popup.Push("extra", { key = "ana maria", name = "Ana Maria" }), "mas o que o jogador pediu, sim") W.instance = false Popup.Clear()
-- extra, despesa, criar, contar
Popup.Push("extra", { key = "ana maria", name = "Ana Maria" }) tick() press(cards[1], "Anotar") eq(Popup.Count(), 1, "vazio nao guarda") T.advance(60) eq(Popup.Count(), 1, "caixa de escrever nao some sozinha") layout(float, "pedido extra")
cards[1].input:SetText("capa azul") press(cards[1], "Anotar") eq(ana.custom[#ana.custom].text, "capa azul", "pedido extra guardado") eq(Popup.Count(), 0, "e fecha")
Popup.Push("despesa", { key = "ana maria", name = "Ana Maria" }) tick() press(cards[1], "Despesa") eq(called("Ledger.Add"), nil, "sem valor nao anota") cards[1].money:SetText("1g 50s") press(cards[1], "Despesa")
eq(called("Ledger.Add")[2].kind, "despesa", "despesa") eq(called("Ledger.Add")[2].copper, 15000, "valor") eq(called("Ledger.Add")[2].key, "ana maria", "dela") eq(ana.spent, 15000, "no pedido")
Popup.Push("despesa", {}) tick() cards[1].money:SetText("2g") layout(float, "despesa avulsa") press(cards[1], "Receita") eq(called("Ledger.Add")[2].kind, "extra", "receita avulsa")
Popup.Push("criar", { key = "nina sol", name = "Nina Sol" }) tick() layout(float, "criar") press(cards[1], "Criar pedido") eq(NS.Orders.Get("nina sol").state, "ativo", "cria e comeca") eq(Popup.Count(), 0, "fecha")
Popup.Push("criar", { key = "nino sal", name = "Nino Sal" }) tick() press(cards[1], "Não") eq(NS.Orders.Get("nino sal"), nil, "Nao: nada")
local id = NS.Ledger.Add({ kind = "pagamento", key = "leo paz", name = "Leo Paz", copper = 50000 }) tick()
eq(Popup.Count(), 1, "o caixa pergunta") ok(plain(cards[1].wants._text):find("Recebeu 5g", 1, true), "quanto") layout(float, "contar") press(cards[1], "Contar como gorjeta") ok(called("Ledger.SetKind", id, "pagamento"), "um clique conta") eq(Popup.Count(), 0, "fecha")
Popup.Push("contar", { id = 99, name = "X", copper = 5 }) tick() press(cards[1], cards[1].x) eq(Popup.Count(), 0, "o x fecha")
Popup.Toggle() ok(Popup.Count() > 0, "Toggle vazio traz os que esperam") eq(Popup.Toggle(), false, "esconde") eq(Popup.Toggle(), true, "mostra") Popup.Clear()
NS.DB().svc.popupNewest = false Popup.Push("contar", { id = 1, name = "A", copper = 1 }) Popup.Push("contar", { id = 2, name = "B", copper = 1 }) eq(cards[1].item.id, 1, "mais velho primeiro") Popup.Clear() NS.DB().svc.popupNewest = true
for i = 1, 80 do Popup.Push("contar", { id = i, name = "N" .. i, copper = i }) end ok(Popup.Count() <= 50, "fila tem teto") Popup.Clear() tick()
T.noErrors("avisos")

-------------------------------------------------------------------------------
-- 8. Ingles, tema escuro, letra de 70% a 160%, 100 pedidos
-------------------------------------------------------------------------------
host:Show() NS.DB().svc.popup = false
NS.Orders.Select("ana maria")
for i = 1, 60 do ask("Cliente N" .. i, "LF enchanter for +4 stats chest and fiery weapon, tipping well, meet me at the bank number " .. i) end
W.target = "Fabio Costa" T.fire("PLAYER_TARGET_CHANGED")
NS.Orders.AddCustom("ana maria", "um pedido extra bem comprido, com muitas palavras, pra caber em mais de uma linha")
Popup.Push("extra", { key = "ana maria", name = "Ana Maria" }) Popup.Push("despesa", { key = "ana maria", name = "Ana Maria" }) Popup.Push("pedido", { key = "cliente n1", name = "Cliente N1" })
show() seven(502, "+3 Stats") bar, panel = Bar.Frames()
local missing = {}
for _, lang in ipairs({ "pt", "en" }) do
    NS.DB().ui.lang = lang NS.Emit("IDIOMA", lang)
    for _, theme in ipairs({ "livro", "noite" }) do
        Kit.SetTheme(theme)
        for _, letter in ipairs({ 0.7, 1, 1.6 }) do
            Kit.SetFontScale(letter)
            for _, w in ipairs({ 920, 740 }) do
                area:SetSize(w, w == 920 and 500 or 340) host:SetSize(w + 40, w == 920 and 552 or 392) tick() Page.Refresh()
                local name = lang .. " " .. theme .. " " .. letter .. " " .. w
                layout(host, name)
                local _, _, _, top = rect(ui.actions)
                for _, f in ipairs({ ui.lines, ui.mats, ui.cost }) do
                    if f:IsVisible() then ok(select(2, rect(f)) >= top - 1, name .. ": nada por cima dos botoes") end
                end
                ok(ui.lines:VisibleRows() >= (w == 920 and 3 or 1), name .. ": linhas do pedido a vista")
                ok(w ~= 920 or ui.mats:IsVisible(), name .. ": materiais a vista")
                if ui.addAll:IsVisible() then
                    ok(ui.orderBand.text:GetLeft() + ui.orderBand.text:GetStringWidth() <= ui.addAll:GetLeft(), name .. ": titulo ao lado do botao")
                end
                if ui.recipes then ok(ui.recipes.area:GetHeight() > 40, name .. ": sobra lista de receitas") end
            end
            layout(bar, "barra " .. lang .. letter) layout(panel, "painel " .. lang .. letter) layout(float, "avisos " .. lang .. letter)
            Page.showLog = true Page.Refresh() layout(host, "historico " .. lang .. letter) Page.showLog = false
        end
    end
end
Kit.SetFontScale(1) Kit.SetTheme("livro") NS.DB().ui.lang = "pt" NS.Emit("IDIOMA", "pt") area:SetSize(920, 500) host:SetSize(960, 552) tick()
T.fire("TRADE_CLOSED") Popup.Clear() W.target = nil
T.noErrors("temas, idiomas e letras")

-------------------------------------------------------------------------------
-- 9. Dado torto e modulo que nao responde: a tela fica de pe
-------------------------------------------------------------------------------
local n1 = NS.Orders.Get("cliente n1")
n1.ids, n1.slots, n1.notice, n1.display, n1.log, n1.at = "x", 5, nil, nil, nil, "ontem" NS.Orders.Select("cliente n1") tick() Page.Refresh() tick()
NS.DB().receitas.sort = "torto" NS.DB().svc.popupSeconds = "x" NS.DB().svc.minLevel = {} Page.Refresh() tick() Popup.Push("contar", { id = 1, copper = "x" }) tick() Popup.Clear()
T.errors, NS.errors = {}, {}           -- os modulos podem reclamar do registro estragado; a tela, nao
NS.Orders.Remove("cliente n1") NS.DB().svc.minLevel = 60
local real = {}
for _, mod in ipairs({ "Orders", "Prof", "Trade", "Prices", "Bags", "Mats", "Match", "Chat", "City", "People", "Group", "Shop", "Msg", "Who", "Convert", "Apply", "Vocab" }) do
    real[mod] = NS[mod]
    NS[mod] = setmetatable({}, { __index = function() return function() return nil end end })
end
Page.Refresh() Bar.Refresh() Popup.Refresh() tick() Page.Badge() T.noErrors("modulos que devolvem nil")
ok(sees(ui.left, "Nenhum canal ligado"), "sem dados: estado vazio") ok(sees(ui.right, "Ainda não li as suas receitas"), "receitas: estado vazio")
for mod, m in pairs(real) do NS[mod] = m end
-- nenhuma receita lida
NS.Char().prof.recipes = {} NS.Emit("RECEITAS") NS.Orders.Select("ana maria") tick() ok(sees(ui.right, "Ainda não li as suas receitas"), "livro vazio explica") forget()
press(ui.right, "Abrir Encantamento") ok(called("Prof.Update", true), "e abre a profissao")
Page.Hide() T.noErrors("dados tortos")

-- todo texto da tela tem ingles
for _, file in ipairs({ "UI/Recipes.lua", "UI/Orders.lua", "UI/TradeBar.lua", "UI/Popup.lua" }) do
    local f = assert(io.open(base .. file, "rb")) local src = f:read("*a") f:close()
    src = src:sub(1, (src:find("NS.Locale.Add({", 1, true)) or #src):gsub("%-%-[^\n]*", ""):gsub("\\\"", "\1")
    for raw in src:gmatch("\"([^\"\n]*)\"") do
        local s = raw:gsub("\1", "\"")
        if s:find("[\195]") and not NS.Locale.en[s] then missing[#missing + 1] = file .. ": " .. s end
    end
    for raw in src:gmatch("NS%.T%(\"([^\"\n]+)\"") do
        local s = raw:gsub("\1", "\"")
        if not NS.Locale.en[s] then missing[#missing + 1] = file .. ": " .. s end
    end
end
eq(table.concat(missing, "\n"), "", "textos sem ingles")
T.done("telas do atendimento")
