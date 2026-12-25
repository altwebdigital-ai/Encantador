-- Telas de desencantar com os modulos de verdade embaixo: dica de item
-- (UI/Tooltip), pagina Desencantar (UI/DE), janelinha (UI/QueueWindow) e aba da
-- casa de leiloes (UI/AHTab, com e sem a LibAHTab). A primeira parte e o motor
-- de layout dos testes de tela: ancoras, medida de texto, OnShow/OnSizeChanged e
-- quadro protegido como no jogo. Assim Kit.CheckLayout confere a tela de
-- verdade e tocar num quadro protegido em combate da erro.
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
        local seen = visible(s)
        rawset(s, "_shown", false)          -- no OnHide o IsShown ja responde falso
        if not seen then return end
        if s._scripts.OnHide then s._scripts.OnHide(s) end
        for _, c in ipairs({ unpack(s._children) }) do spread(c, "OnHide") end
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
    if not seconds or seconds < 0.5 then T.now = math.max(T.now, T.now) end
    settle()
end


-- foco das caixas de escrever, como no jogo (uma por vez)
local focused
local engineCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = engineCreate(kind, name, parent, template)
    if kind == "EditBox" then
        rawset(f, "HasFocus", function(s) return focused == s end)
        rawset(f, "SetFocus", function(s)
            if focused and focused ~= s then focused:ClearFocus() end
            focused = s
            if s._scripts.OnEditFocusGained then s._scripts.OnEditFocusGained(s) end
        end)
        rawset(f, "ClearFocus", function(s)
            if focused ~= s then return end
            focused = nil
            if s._scripts.OnEditFocusLost then s._scripts.OnEditFocusLost(s) end
        end)
    end
    return f
end
local function type_(box, text)         -- o jogador escreve e aperta Enter
    box:SetFocus()
    box:SetText(text)
    box._scripts.OnEnterPressed(box)
end

local tip = {}
local tipHook                           -- o que o jogo chama ao montar a dica
rawset(GameTooltip, "SetOwner", function(_, o) tip = { owner = o } GameTooltip:Show() end)
rawset(GameTooltip, "SetText", function(_, t) tip[#tip + 1] = plain(t) end)
rawset(GameTooltip, "AddLine", function(_, t) tip[#tip + 1] = plain(t) end)
rawset(GameTooltip, "AddDoubleLine", function(_, a, b) tip[#tip + 1] = plain(a) .. "=" .. plain(b) end)
rawset(GameTooltip, "NumLines", function() return #tip end)
rawset(GameTooltip, "SetHyperlink", function(s, l) tip[#tip + 1] = "item " .. l if tipHook then tipHook(s, { hyperlink = l }) end end)
rawset(GameTooltip, "SetBagItem", function(s, bag, slot)
    local i = T.bags[bag][slot]
    tip[#tip + 1] = "bolsa " .. bag .. ":" .. slot
    tip.bag = true
    if tipHook then tipHook(s, { hyperlink = i.hyperlink, guid = i.guid }) end
end)
local function tipHas(text) for _, l in ipairs(tip) do if l:find(text, 1, true) then return true end end return false end
local function hover(f) tip = {} f._scripts.OnEnter(f) return tip end

-------------------------------------------------------------------------------
-- Jogo de mentira: bolsas com guid, magia, casa de leiloes
-------------------------------------------------------------------------------
local W = { guid = true, knows = true, worn = nil, key = nil }
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
C_Item.GetItemGUID = function(loc)
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    return W.guid and s and s.guid or nil
end
function IsPlayerSpell(id) return id == 13262 and W.knows end
function GetInventoryItemLink() return W.worn end
function GetBindingKey(name) return name == "CLICK EncantadorDEButton:LeftButton" and W.key or nil end
C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
    local s = T.bags[bag] and T.bags[bag][slot]
    return s ~= nil and s.set == true
end
function GetNumLootItems() return 0 end
function UpdateAddOnMemoryUsage() end
function GetAddOnMemoryUsage() return 3276.8 end

local DUST, ESS, SHARD = 11137, 11174, 11177          -- Vision, Lesser Nether, Small Radiant
for id, d in pairs({ [10940] = { "Strange Dust", 1 }, [11083] = { "Soul Dust", 1 }, [DUST] = { "Vision Dust", 1 }, [11176] = { "Dream Dust", 1 },
    [16204] = { "Illusion Dust", 1 }, [10938] = { "Lesser Magic Essence", 2 }, [10939] = { "Greater Magic Essence", 2 }, [10998] = { "Lesser Astral Essence", 2 },
    [11082] = { "Greater Astral Essence", 2 }, [11134] = { "Lesser Mystic Essence", 2 }, [11135] = { "Greater Mystic Essence", 2 }, [ESS] = { "Lesser Nether Essence", 2 },
    [11175] = { "Greater Nether Essence", 2 }, [16202] = { "Lesser Eternal Essence", 2 }, [16203] = { "Greater Eternal Essence", 2 },
    [10978] = { "Small Glimmering Shard", 3 }, [11084] = { "Large Glimmering Shard", 3 }, [11138] = { "Small Glowing Shard", 3 }, [11139] = { "Large Glowing Shard", 3 },
    [SHARD] = { "Small Radiant Shard", 3 }, [11178] = { "Large Radiant Shard", 3 }, [14343] = { "Small Brilliant Shard", 3 }, [14344] = { "Large Brilliant Shard", 3 },
    [20725] = { "Nexus Crystal", 4 } }) do T.item(id, { name = d[1], quality = d[2], classID = 7, stack = 20 }) end
local PRICES = { [10940] = 220, [11083] = 900, [DUST] = 2100, [11176] = 3900, [16204] = 5200, [10938] = 700, [10939] = 2100, [10998] = 1500, [11082] = 4498,
    [11134] = 1900, [11135] = 5600, [ESS] = 6400, [11175] = 19000, [16202] = 9000, [16203] = 27000, [10978] = 2500, [11084] = 7980, [11138] = 5200, [11139] = 9900,
    [SHARD] = 14000, [11178] = 26000, [14343] = 15000, [14344] = 42000, [20725] = 190000 }

-- armas e armaduras: id, nome, qualidade, nivel, classe, lugar, vendedor
for _, g in ipairs({
    { 9801, "Robe of the Night Owl", 2, 42, 4, "INVTYPE_ROBE" }, { 9802, "Glimmering Mail Bracers of the Bear", 2, 45, 4, "INVTYPE_WRIST" },
    { 9803, "Imperial Leather Gloves", 2, 48, 4, "INVTYPE_HAND" }, { 9804, "Ravager's Armguards", 2, 41, 4, "INVTYPE_WRIST" },
    { 9805, "Swashbuckler's Boots", 2, 43, 4, "INVTYPE_FEET" }, { 9806, "Precision Bow", 2, 27, 2, "INVTYPE_RANGED" },
    { 9807, "Sword of Serenity", 3, 44, 2, "INVTYPE_WEAPON" }, { 9808, "Blackstone Ring", 3, 49, 4, "INVTYPE_FINGER" },
    { 9809, "Breastplate of the Chromatic Flight", 3, 57, 4, "INVTYPE_CHEST" }, { 9810, "Eye of the Beast", 4, 60, 4, "INVTYPE_TRINKET" },
    { 9811, "Fancy Shirt", 2, 40, 4, "INVTYPE_BODY" }, { 9812, "Aurora Pants", 2, 41, 4, "INVTYPE_LEGS" },
    { 9813, "Late Helm", 2, 42, 4, "INVTYPE_HEAD" },
}) do T.item(g[1], { name = g[2], quality = g[3], ilvl = g[4], classID = g[5], subclassID = 1, equipLoc = g[6], vendor = 900, bind = 2 }) end
T.item(9900, { name = "Best in Slot", quality = 4, ilvl = 99, classID = 4, equipLoc = "INVTYPE_CHEST" })
T.item(9807, { name = "Sword of Serenity", quality = 3, ilvl = 44, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", vendor = 9000, bind = 2 })

local guidN = 0
local function put(bag, slot, id, opt)
    opt = opt or {}
    if opt.bound == nil then opt.bound = true end
    T.put(bag, slot, id, opt)
    guidN = guidN + 1
    local s = T.bags[bag][slot]
    s.guid, s.set = opt.guid or "Item-" .. guidN, opt.set
    return s.guid
end

-- casa de leiloes
local A = { browse = {}, full = true, offers = {}, bids = {}, keys = 0, search = 0 }
local MODE = { Buy = { "BrowseResultsFrame" }, Sell = { "ItemSellFrame" } }
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return true end,
    SendBrowseQuery = function(q) A.query = q end, SearchForItemKeys = function() A.keys = A.keys + 1 end,
    GetBrowseResults = function() return A.browse end, HasFullBrowseResults = function() return A.full end, RequestMoreBrowseResults = function() end,
    GetItemKeyInfo = function() end, SendSearchQuery = function() A.search = A.search + 1 end, SendSellSearchQuery = function() end,
    GetNumItemSearchResults = function(key) return #(A.offers[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return (A.offers[key.itemID] or {})[i] end,
    HasFullItemSearchResults = function() return true end, RequestMoreItemSearchResults = function() end,
    PlaceBid = function(id, price) A.bids[#A.bids + 1] = { id, price } end,
}
function PanelTemplates_SelectTab(tab) tab:Disable() rawset(tab, "_on", true) end
function PanelTemplates_DeselectTab(tab) tab:Enable() rawset(tab, "_on", false) end
function PanelTemplates_TabResize(tab, pad) tab:SetSize(measure(tab._text, 12) + (pad or 0) * 2, 32) end

local function makeAH()
    local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    f:SetSize(800, 538)
    f:SetPoint("TOPLEFT", 16, -116)
    f:SetFrameLevel(10)
    f._shown = false
    f.Tabs = {}
    for i, name in ipairs({ "Buy", "Sell", "Auctions" }) do
        local tab = CreateFrame("Button", "AuctionHouseFrame" .. name .. "Tab", f)
        rawset(tab, "_text", name)
        tab:SetSize(80, 32)
        if i == 1 then tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 20, 2) else tab:SetPoint("TOPLEFT", f.Tabs[i - 1], "TOPRIGHT", 3, 0) end
        tab:SetScript("OnClick", function() f:SetDisplayMode(i == 1 and MODE.Buy or MODE.Sell) end)
        f.Tabs[i] = tab
    end
    rawset(f, "SetTitle", function(s, t) rawset(s, "_title", t) end)
    -- como o jogo: no mesmo modo nao repinta as abas
    rawset(f, "SetDisplayMode", function(s, mode)
        if s.displayMode == mode then return end
        rawset(s, "displayMode", mode)
        for i, tab in ipairs(s.Tabs) do
            if (mode == MODE.Buy and i == 1) or (mode == MODE.Sell and i == 2) then PanelTemplates_SelectTab(tab) else PanelTemplates_DeselectTab(tab) end
        end
    end)
    rawset(f, "displayMode", nil)
    f:SetDisplayMode(MODE.Buy)
    return f
end

-- Biblioteca de abas de mentira: so o comportamento que a tela usa.
local function makeLib()
    local lib = { made = {}, order = {}, calls = 0 }
    function lib:DoesIDExist(id) return self.made[id] ~= nil end
    function lib:CreateTab(id, frame, label, header)
        assert(AuctionHouseFrame and type(id) == "string" and type(frame) == "table" and type(label) == "string" and type(header) == "string")
        assert(not self.made[id], "aba repetida")
        self.calls = self.calls + 1
        local tab = CreateFrame("Button", nil, AuctionHouseFrame)
        tab:SetSize(90, 32)
        local last = self.order[#self.order] or AuctionHouseFrame.Tabs[3]
        tab:SetPoint("TOPLEFT", last, "TOPRIGHT", 3, 0)
        rawset(tab, "_text", label)
        rawset(tab, "page", frame) rawset(tab, "header", header)
        self.made[id] = tab
        self.order[#self.order + 1] = tab
        frame:Hide()
        tab:SetScript("OnClick", function() lib:SetSelected(id) end)
        if #self.order == 1 then
            hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function(_, mode)
                if mode and #mode > 0 then for _, t in ipairs(lib.order) do t.page:Hide() end end
            end)
        end
    end
    function lib:GetButton(id) return self.made[id] end
    function lib:SetSelected(id)
        AuctionHouseFrame:SetDisplayMode({})
        rawset(AuctionHouseFrame, "displayMode", nil)
        for _, t in ipairs(self.order) do t.page:Hide() end
        AuctionHouseFrame:SetTitle(self.made[id].header)
        self.made[id].page:Show()
    end
    return lib
end

local FILES = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Sound.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "DE/Queue.lua", "AH/Scan.lua",
    "UI/Kit.lua", "UI/KitExtra.lua", "UI/EnchantIcon.lua", "UI/Tooltip.lua", "UI/DE.lua", "UI/QueueWindow.lua", "UI/AHTab.lua" }
local NS, Kit, host

-- Sessao nova. opt: empty (sem bolsas nem precos), lib (com LibAHTab), db, char
local function start(opt)
    opt = opt or {}
    settle()
    T.flush(60)                         -- relogios da sessao anterior
    for _, f in ipairs(T.frames) do     -- quadros da sessao anterior saem de cena
        if rawget(f, "_scripts") then rawset(f, "_scripts", {}) rawset(f, "_events", {}) end
        if rawget(f, "_parent") == UIParent then rawset(f, "_shown", false) end
    end
    for i = #T.frames, 1, -1 do T.frames[i] = nil end
    G.secure = {}
    T.bags, T.popups, T.combat, T.money = {}, {}, false, 500 * 10000
    A.browse, A.offers, A.bids, A.search, A.keys = {}, {}, {}, 0, 0
    W.guid, W.knows, W.worn, W.key = true, opt.knows ~= false, T.items[9900].link, nil
    TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) eq(kind, 0, "gancho de item") tipHook = fn end }
    if opt.oldTooltip then TooltipDataProcessor, tipHook = nil, nil end
    local lib = opt.lib and makeLib() or nil
    LibStub = lib and function(name) return name == "LibAHTab-1-0" and lib or nil end or nil
    MercadorNS, MercadorMarket = nil, nil
    AuctionHouseFrame = nil
    EncantadorDB, EncantadorCharDB = opt.db, opt.char
    UISpecialFrames, StaticPopupDialogs = {}, {}
    NS = T.load(base, FILES)
    Kit = NS.Kit
    if not opt.empty then
        for id, price in pairs(PRICES) do NS.Prices.Record(id, price, 200) end
        if opt.bags then opt.bags() end
    end
    T.fire("PLAYER_ENTERING_WORLD", true, false)
    T.fire("BAG_UPDATE_DELAYED")
    T.advance(1)
    settle()
    host = nil
    return lib
end
local function bagsChanged() T.fire("BAG_UPDATE_DELAYED") T.advance(0.5) settle() end

-- como o Main faz: quadro liso, Build uma vez, Show
local function openPage(sub, w, h)
    local Page = NS.UI.DE
    if not host then
        host = Kit.Window("Host", "Encantador", (w or 920) + 72, (h or 500) + 114)
        host:Show()
        local area = CreateFrame("Frame", nil, host.body)
        area:SetAllPoints(host.body)
        host.area = area
        local good, root = NS.Safe(Page.Build, area)
        ok(good and root, "a pagina monta")
        eq(Page.Build(area), root, "monta uma vez so")
    end
    Page.Show(sub)
    tick()
    return Page
end
local function resize(w, h) host:SetSize(w + 72, h + 114) settle() NS.UI.DE.OnSize(w, h) tick() end

local function eachFrame(f, fn)
    if not f._shown then return end
    fn(f)
    for _, c in ipairs(f._children) do eachFrame(c, fn) end
end
-- botao na tela pelo rotulo que o jogador le
local function button(root, label)
    local hit
    eachFrame(root, function(f)
        if not hit and f._kitButton and f.label and plain(f.label._text) == label and visible(f) then hit = f end
    end)
    return hit
end
local function press(root, label)
    local b = button(root, label)
    ok(b, "botao na tela: " .. label)
    ok(b:IsEnabled(), "botao ligado: " .. label)
    b:Click()
    tick()
    return b
end
local function shows(root, text)
    local hit = false
    eachFrame(root, function(f)
        for _, r in ipairs(f._regions) do
            if r._kind == "FontString" and r._shown and plain(r._text):find(text, 1, true) then hit = true end
        end
    end)
    return hit
end
local function said(text) return shows(UIParent, text) end       -- em qualquer lugar da tela (avisos)
local function cell(row, key) return plain(row.cells[key]._text) end
local function rows(list) local out = {} for _, r in ipairs(list.rows) do if r._shown and r.item then out[#out + 1] = r end end return out end
local function rowOf(list, name) for _, r in ipairs(rows(list)) do if cell(r, "name"):find(name, 1, true) then return r end end end
-- a lista visivel dentro de um quadro (a primeira com linhas que tem a coluna)
local function listWith(root, column)
    local hit
    eachFrame(root, function(f) if not hit and f.rows and f.heads and f.items and #f.rows > 0 and f.rows[1].cells[column] then hit = f end end)
    return hit
end
local function noLayoutProblem(frame, m)
    settle()
    local list = Kit.CheckLayout(frame)
    if #list > 0 then error(m .. ": " .. table.concat(list, "\n   "), 2) end
    T.passed = T.passed + 1
end
local function wrap(tbl, name)          -- anota as chamadas de uma funcao de modulo
    local calls, real = {}, tbl[name]
    tbl[name] = function(...) calls[#calls + 1] = { ... } return real(...) end
    return calls, function() tbl[name] = real end
end
local function option(section, key, value) NS.DB()[section][key] = value NS.Emit("OPCAO", section, key) end
-- idioma, tema e letra do pior caso (ou de volta)
local function look(lang, theme, font)
    NS.DB().ui.lang = lang
    NS.Emit("IDIOMA", lang)
    Kit.SetTheme(theme)
    Kit.SetFontScale(font)
    tick()
end

local function fullBags()
    local g = {}
    g.robe = put(0, 1, 9801) g.bracers = put(0, 2, 9802) g.gloves = put(0, 3, 9803) put(0, 4, 9804) put(0, 5, 9805)
    put(0, 6, 9806) g.sword = put(0, 7, 9807) put(0, 8, 9812) g.robe2 = put(0, 9, 9801)
    g.epic = put(1, 1, 9810) g.set = put(1, 2, 9808, { set = true }) g.boe = put(1, 3, 9809, { bound = false }) put(1, 4, 9811)
    T.put(2, 1, DUST, { count = 12 })
    W.g = g
end

-- resultados anotados, como a fila faz a cada desencante
local function history()
    local loot = { { [DUST] = 3 }, { [DUST] = 5 }, { [DUST] = 2 }, { [ESS] = 1 }, { [DUST] = 4 }, { [SHARD] = 1 } }
    for i = 1, 36 do NS.Learn.Record(NS.ItemInfo(({ 9801, 9804, 9812 })[i % 3 + 1]), loot[i % 6 + 1]) end
    for _ = 1, 12 do NS.Learn.Record(NS.ItemInfo(9806), { [11082] = 1 }) end
    T.advance(1)
end
local function journal(now)
    now = now or T.server
    local link = function(id) return T.items[id].link end
    return { filaChar = { session = now - 3000, since = now - 9 * 86400,
        total = { n = 4, worth = 33500, cost = 9000, mats = { [DUST] = 7, [SHARD] = 1 } },
        log = {
            { t = now - 60, id = 9801, link = link(9801), mats = { [DUST] = 4 }, worth = 7980, cost = 6000, profit = 1980 },
            { t = now - 600, id = 9804, link = link(9804), mats = {}, worth = 0, profit = 0, unread = true },
            { t = now - 3 * 86400, id = 9807, link = link(9807), mats = { [SHARD] = 1 }, worth = 13300, profit = 13300 },
            { t = now - 9 * 86400, id = 9812, link = link(9812), mats = { [DUST] = 3 }, worth = 5985, cost = 3000, profit = 2985, unpriced = 1 },
            "lixo", { t = "ontem" },
        } } }
end
--#FIM DA BASE

-------------------------------------------------------------------------------
-- UI/Tooltip: as linhas
-------------------------------------------------------------------------------
do
    T.item(9821, { name = "Green Sword", quality = 2, ilvl = 60, classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON", vendor = 1200, bind = 2 })
    T.item(9822, { name = "Old Epic", quality = 4, ilvl = 35, classID = 4, equipLoc = "INVTYPE_CHEST", bind = 1 })
    T.item(9823, { name = "Refused Ring", quality = 2, ilvl = 42, classID = 4, equipLoc = "INVTYPE_FINGER" })
    start({ bags = function()
        fullBags()
        put(2, 2, 9804, { guid = "Item-comprado", bound = false })
    end, db = { ah = { bought = { { t = T.server, id = 9804, cost = 6000, had = {}, guid = "Item-comprado", char = "Azr Teste-Forever" } } } } })
    local Tip = NS.UI.Tooltip
    local function text(link, context)
        local out = {}
        for i, l in ipairs(Tip.Lines(link, context)) do out[i] = plain(l[1]) .. (l[2] and " = " .. plain(l[2]) or "") end
        return table.concat(out, "\n")
    end
    local function has(s, part, m) ok(s:find(part, 1, true), (m or part) .. " em:\n" .. s) end
    local function hasnt(s, part, m) ok(not s:find(part, 1, true), "nao devia ter " .. (m or part) .. ":\n" .. s) end
    local function link(id) return T.items[id].link end
    eq(Tip.Percent(0.75), "75%", "75%") eq(Tip.Percent(0.005), "0,5%", "meio por cento") eq(Tip.Percent(0.0001), "0,1%", "nunca 0,0%")
    eq(Tip.Percent(0.0099), "1%", "arredonda") eq(Tip.Percent(nil), "0%", "sem chance") eq(Tip.Percent(T.SECRET), "0%", "secreto")
    eq(Tip.Decimal(2.5), "2,5", "decimal") eq(Tip.Decimal(3), "3", "inteiro") eq(Tip.Decimal(2.96), "3", "3,0 vira 3")

    local s = text(link(9821))
    has(s, "Desencantar = nível 60") has(s, "Illusion Dust  1-2x = 22%  · 52s cada") has(s, "Greater Eternal Essence  1-2x = 75%  · 2g 70s cada")
    has(s, "Large Brilliant Shard  1x = 3%") has(s, "Valor esperado (est.) = ") has(s, "sua leitura, há 1 min", "fonte e idade")
    has(s, "Melhor uso: desencantar") has(s, "vendedor 12s") hasnt(s, "ID 9821") hasnt(s, "seus dados") hasnt(s, "Seus desencantes")
    eq(#Tip.Lines(9821), #Tip.Lines(link(9821)), "aceita id")
    local e = NS.DE.Expected(NS.ItemInfo(9821))
    has(s, NS.Money(e.net), "valor liquido") eq(Tip.YieldText(e, 1), "75% Greater Eternal Essence 1-2", "mais provavel primeiro") eq(Tip.YieldText(nil), "", "sem dados")
    s = text(link(9822)) has(s, "Small Glowing Shard  1x = 100%", "epico velho") has(s, "tabela sem fonte") hasnt(s, "AH ", "preso ao pegar nao vai pra AH")
    ok(text(link(9811)):find("^Preço na AH %(est%.%) = sem preço") and not text(link(9811)):find("Desencantar"), "camisa: so o mercado") eq(text(link(9900)):find("Desencantar") ~= nil, true, "epico normal")
    eq(#Tip.Lines(nil), 0, "nil") eq(#Tip.Lines(T.SECRET), 0, "secreto") eq(#Tip.Lines("|Hspell:1|h"), 0, "nao e item") eq(#Tip.Lines(4444), 0, "desconhecido")
    eq(#Tip.Lines(link(9821), T.SECRET), #Tip.Lines(link(9821)), "contexto secreto")
    NS.Guard.Cant(9823, true)
    eq(text(link(9823)), "Preço na AH (est.) = sem preço\nnão pode ser desencantado", "recusado pelo jogo")

    -- da propria peca: motivo de estar fora, preco pago, presa a alma
    has(text(link(9810), { guid = W.g.epic }), "Fora da fila: esta qualidade está desligada")
    has(text(link(9808), { bag = 1, slot = 2 }), "Fora da fila: parte de um conjunto")
    hasnt(text(link(9801), { bag = 1, slot = 2 }), "Fora da fila", "outra peca no espaco")
    has(text(link(9804), { guid = "Item-comprado", bound = false }), "comprado para desencantar por 60s")
    hasnt(text(link(9801), { guid = W.g.robe }), "comprado para")
    eq(text(link(9801), { guid = "Item-que-nao-existe" }), text(link(9801)), "peca que nao esta nas bolsas")

    -- opcoes
    local function with(key, value, fn) local old = NS.DB().de[key] option("de", key, value) fn() option("de", key, old) end
    with("tip", false, function() eq(#Tip.Lines(link(9821)), 0, "desligado") end)
    with("tipID", true, function() has(text(link(9821)), "ID 9821") end)
    with("tipIlvl", false, function() hasnt(text(link(9821)), "nível 60") end)
    with("tipTitle", false, function() hasnt(text(link(9821)), "Desencantar =") end)
    with("tipRange", true, function() has(text(link(9821)), "75%  · 2g 70s a 5g 40s") end)
    with("tipPrices", false, function() hasnt(text(link(9821)), "cada") end)
    with("tipExpected", false, function() hasnt(text(link(9821)), "Illusion Dust") end)
    with("tipValue", false, function() hasnt(text(link(9821)), "Valor esperado") end)
    with("tipVerdict", false, function() hasnt(text(link(9810), { guid = W.g.epic }), "Fora da fila") end)
    with("tip", "torto", function() ok(#Tip.Lines(link(9821)) > 0, "opcao torta vale o padrao") end)
    for key, held in pairs({ alt = { "alt" }, shift = { "shift" }, ctrl = { "ctrl" }, altshift = { "alt", "shift" }, altctrl = { "alt", "ctrl" },
        ctrlshift = { "ctrl", "shift" }, todas = { "alt", "ctrl", "shift" } }) do
        with("tipKey", key, function()
            eq(#Tip.Lines(link(9821)), 0, key .. ": sem a tecla, nada")
            for i, k in ipairs(held) do
                T[k] = true
                eq(#Tip.Lines(link(9821)) > 0, i == #held, key .. ": com " .. i .. " tecla(s)")
            end
            T.alt, T.ctrl, T.shift = nil, nil, nil
        end)
    end

    -- resultados de verdade
    history()
    s = text(link(9801))
    has(s, "seus dados: 36 desencantes") has(s, "Seus desencantes deste item: 12") has(s, "média 3") hasnt(s, "3x 100%")
    with("tipDist", true, function() has(text(link(9804)), "5x 50% · 4x 50%", "maior quantidade primeiro") end)
    with("tipReal", false, function() hasnt(text(link(9801)), "Seus desencantes") end)

    -- material: preco, bolsas, de onde vem
    s = text(DUST)
    has(s, "Preço de venda (est.) = 21s · sua leitura") has(s, "nas bolsas = 12") has(s, "vem de") has(s, "Ravager's Armguards] = 12x  · 50%") hasnt(s, "e mais")
    for i = 1, 7 do
        T.item(9830 + i, { name = "Source " .. i, quality = 2, ilvl = 42, classID = 4, equipLoc = "INVTYPE_HEAD" })
        for _ = 1, 8 - i do NS.Learn.Record(NS.ItemInfo(9830 + i), { [10940] = 2 }) end
    end
    s = text(10940)
    has(s, "Source 1] = 7x  · 25%") has(s, "Source 5]") hasnt(s, "Source 6]") has(s, "e mais 2 itens (11%)")
    with("tipMax", 1, function() has(text(10940), "e mais 6 itens") end)
    with("tipMax", "x", function() has(text(10940), "e mais 2 itens") end)
    with("tipSources", false, function() hasnt(text(10940), "vem de") end)

    -- sem precos: parcial, nada, e tipZero
    NS.DB().prices.seen = {}
    NS.Prices.SetManual(16203, 27000) NS.Prices.SetManual(16204, nil) T.advance(1)
    NS.Emit("PRECOS") T.advance(1)
    s = text(link(9821))
    has(s, "Valor parcial (est.)") has(s, "22%  · sem preço")
    NS.Prices.SetManual(16203, nil) NS.Emit("PRECOS") T.advance(6)
    s = text(link(9821))
    has(s, "Valor esperado = sem preço dos materiais") hasnt(s, "0c")
    with("tipZero", false, function()
        hasnt(text(link(9821)), "Valor esperado")
        hasnt(text(10978), "sem preço") hasnt(text(10978), "nas bolsas")
    end)
    look("en", "livro", 1)
    has(text(link(9821)), "Disenchant = level 60") has(text(link(9821)), "no price")
    look("pt", "livro", 1)
    T.noErrors("linhas da dica")
end

-------------------------------------------------------------------------------
-- UI/Tooltip: na dica do jogo
-------------------------------------------------------------------------------
do
    ItemRefTooltip = CreateFrame("Frame", "ItemRefTooltip", UIParent)
    local ref = 0
    rawset(ItemRefTooltip, "AddLine", function() ref = ref + 1 end) rawset(ItemRefTooltip, "AddDoubleLine", function() ref = ref + 1 end)
    start({ bags = fullBags })
    local function count(what) local n = 0 for _, l in ipairs(tip) do if l:find(what, 1, true) then n = n + 1 end end return n end
    eq(NS.UI.Tooltip.Install(), true, "instalar de novo nao faz nada")
    local bow = T.items[9806].link
    GameTooltip:SetOwner(UIParent) GameTooltip:SetHyperlink(bow)
    eq(count("Desencantar"), 1, "pintou")
    tipHook(GameTooltip, { hyperlink = bow }) eq(count("Desencantar"), 1, "um bloco so por dica")
    tip = {} tipHook(GameTooltip, { hyperlink = bow }) eq(count("Desencantar"), 1, "a dica foi refeita: pinta de novo")
    GameTooltip._scripts.OnTooltipCleared(GameTooltip)
    tipHook(GameTooltip, { hyperlink = bow }) eq(count("Desencantar"), 2, "limpa e pintada de novo")
    tip = {} tipHook(GameTooltip, { hyperlink = T.SECRET }) tipHook(GameTooltip, T.SECRET) tipHook(GameTooltip, nil) eq(#tip, 0, "link secreto: nada")
    GameTooltip:SetOwner(UIParent) GameTooltip:SetBagItem(1, 1) eq(count("esta qualidade está desligada"), 1, "motivo pelo guid da peca")

    -- quadro proibido e outros quadros
    local no = CreateFrame("Frame") rawset(no, "IsForbidden", function() return true end) rawset(no, "AddLine", function() error("tocou no proibido") end)
    tipHook(no, { hyperlink = bow }) tipHook(CreateFrame("Frame"), { hyperlink = bow })
    tipHook(ItemRefTooltip, { hyperlink = bow }) ok(ref > 0, "link clicado no chat tambem")
    ref = 0 option("de", "tipAll", false) ItemRefTooltip._scripts.OnTooltipCleared(ItemRefTooltip)
    tipHook(ItemRefTooltip, { hyperlink = bow }) eq(ref, 0, "tipAll desligado: so a dica principal") option("de", "tipAll", true)

    -- item que ainda nao carregou: pinta quando chega, se a dica for a mesma
    T.items[9813].unloaded = true
    local late = T.items[9813].link
    GameTooltip:SetOwner(UIParent) tipHook(GameTooltip, { hyperlink = late }) eq(#tip, 0, "carregando: nada ainda")
    T.items[9813].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", 9813, true) eq(count("Desencantar"), 1, "chegou: pinta")
    T.items[9812].unloaded = true
    local other = T.items[9812].link:gsub("Aurora", "Outra")
    T.items[other] = nil
    GameTooltip:SetOwner(UIParent) tipHook(GameTooltip, { hyperlink = other }) tipHook(GameTooltip, { hyperlink = bow })
    local before = #tip
    T.items[9812].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", 9812, true) eq(#tip, before, "a dica ja mostra outro item: nao suja")

    -- tecla apertada com a dica na tela
    option("de", "tipKey", "alt")
    GameTooltip:SetOwner(UIParent) tipHook(GameTooltip, { hyperlink = bow }) eq(#tip, 0, "sem Alt")
    local redone = 0
    rawset(GameTooltip, "RefreshData", function() redone = redone + 1 end)
    T.alt = true T.fire("MODIFIER_STATE_CHANGED", "LALT", 1) eq(redone, 1, "apertou Alt: o jogo refaz a dica")
    rawset(GameTooltip, "RefreshData", false) T.fire("MODIFIER_STATE_CHANGED", "LALT", 1) eq(count("Desencantar"), 1, "sem essa funcao, pinta") T.alt = nil
    option("de", "tipKey", "nenhuma")

    -- erro la dentro nao vaza pro jogo e conta uma vez
    local real = NS.DE.CanDisenchant
    NS.DE.CanDisenchant = function() error("quebrou") end
    local n = #T.errors
    GameTooltip:SetOwner(UIParent) tipHook(GameTooltip, { hyperlink = bow }) tipHook(GameTooltip, { hyperlink = T.items[9801].link })
    eq(#T.errors, n + 1, "um erro anotado, nenhum no jogo") T.errors = {}
    NS.DE.CanDisenchant = real

    -- Tooltip.Show: a peca da bolsa, sem linha repetida; peca que mudou de lugar usa o link
    local owner = CreateFrame("Frame", nil, UIParent)
    eq(NS.UI.Tooltip.Show(owner, { link = T.items[9801].link, bag = 0, slot = 1, guid = W.g.robe }, { "extra", { "a", "b" } }), true, "mostra")
    ok(tip.bag and tip.owner == owner, "a dica da propria peca") eq(count("Desencantar"), 1, "sem repetir") ok(tipHas("extra") and tipHas("a=b"), "extras")
    NS.UI.Tooltip.Show(owner, { link = bow, bag = 0, slot = 1 }) ok(not tip.bag and tipHas("item "), "outra peca no espaco: pelo link")
    tipHook = nil
    NS.UI.Tooltip.Show(owner, { link = bow }) eq(count("Desencantar"), 1, "sem gancho a tela pinta") eq(NS.UI.Tooltip.Show(owner, {}), false, "sem item")

    -- cliente antigo: OnTooltipSetItem
    local got = bow
    rawset(GameTooltip, "GetItem", function() return "x", got end)
    rawset(GameTooltip, "_scripts", {})
    start({ bags = fullBags, oldTooltip = true })
    GameTooltip:SetOwner(UIParent) GameTooltip._scripts.OnTooltipSetItem(GameTooltip) eq(count("Desencantar"), 1, "gancho antigo")
    GameTooltip._scripts.OnTooltipCleared(GameTooltip)
    rawset(GameTooltip, "GetOwner", function() return { GetBagID = function() return 1 end, GetID = function() return 1 end } end)
    got = T.items[9810].link tip = {}
    GameTooltip._scripts.OnTooltipSetItem(GameTooltip) eq(count("Fora da fila"), 1, "bolsa e espaco pelo botao dono da dica")
    got = T.SECRET tip = {} GameTooltip._scripts.OnTooltipSetItem(GameTooltip) eq(#tip, 0, "link secreto")
    rawset(GameTooltip, "GetOwner", nil) rawset(GameTooltip, "GetItem", nil)
    T.noErrors("dica do jogo")
end

-------------------------------------------------------------------------------
-- UI/DE: vazia, sem magia, desligada
-------------------------------------------------------------------------------
do
    start({ empty = true })
    local Page = NS.UI.DE
    Page.Refresh() Page.Show() Page.Hide() eq(Page.Badge(), nil, "antes de montar nada quebra")
    ok(#Page.Card().lines > 0 and Page.Card().title ~= "", "cartao de primeira vez")
    openPage()
    eq(NS.DB().ui.sub.desencantar, "fila", "guarda a sub-aba")
    ok(shows(host, "Nada para desencantar nas bolsas."), "fila vazia explica")
    local opened = 0
    NS.UI.AHTab.Open = function() opened = opened + 1 end
    press(host, "Procurar barato na AH") eq(opened, 1, "e leva pra AH")
    for sub, say in pairs({ ignorados = "Nenhuma peça deixada para depois.", resultados = "Com 10 desencantes", diario = "Nenhum desencante neste período." }) do
        openPage(sub) ok(shows(host, say), sub .. ": vazio explica") ok(button(host, "Ver a fila"), sub .. ": e tem botao")
        noLayoutProblem(host, sub .. " vazio")
    end
    press(host, "Ver a fila") eq(NS.DB().ui.sub.desencantar, "fila", "botao volta pra fila")
    option("fila", "on", false) T.advance(1) tick()
    ok(shows(host, "A fila está desligada."), "desligada") press(host, "Ligar a fila") eq(NS.DB().fila.on, true, "liga")
    noLayoutProblem(host, "fila vazia") T.noErrors("vazia")
    start({ bags = fullBags, knows = false }) openPage()
    ok(shows(host, "não sabe desencantar"), "sem a magia") eq(button(host, "Procurar barato na AH"), nil, "sem botao inutil")
    T.noErrors("sem magia")
end

-------------------------------------------------------------------------------
-- UI/DE: fila cheia
-------------------------------------------------------------------------------
do
    start({ bags = function() fullBags() put(2, 2, 9804, { guid = "Item-comprado", bound = false }) end,
        db = { ah = { bought = { { t = T.server, id = 9804, cost = 6000, had = {}, guid = "Item-comprado", char = "Azr Teste-Forever" } } } } })
    local Q, Guard = NS.Queue, NS.Guard
    local Page = openPage("fila", 1000, 560)
    local n = Q.Count()
    eq(Page.Badge(), n, "numero na aba") ok(shows(host, "Fila: " .. n), "conta") ok(shows(host, "(est.)"), "estimativa diz que e")
    local list = listWith(host, "value")
    eq(#rows(list), n, "uma linha por peca")
    local first = rows(list)[1]
    eq(cell(first, "name"), "Ravager's Armguards", "o comprado vem primeiro") eq(cell(first, "use"), "comprado 60s", "quanto custou")
    eq(cell(first, "yields"), "75% Vision Dust 2-5", "o que mais sai")
    eq(cell(first, "value"), NS.Money(Q.List()[1].expected.net), "quanto vale") eq(cell(rows(list)[2], "use"), "desencantar", "melhor uso") eq(cell(first, "ilvl"), "41", "nivel")
    ok(shows(host, "Próximo") and shows(host, "comprado por 60s") and shows(host, "risco "), "cartao do proximo")
    noLayoutProblem(host, "fila cheia")

    -- escolher outra linha, por clique e por Show(arg)
    local robe = rowOf(list, "Robe of the Night Owl")
    robe:Click("LeftButton") tick() eq(Q.Current().entry.guid, robe.item.entry.guid, "clicar mostra como proximo")
    Page.Show(nil, T.items[9806].link) tick() eq(Q.Current().info.id, 9806, "Show com link") Page.Show(nil, W.g.gloves) tick() eq(Q.Current().entry.guid, W.g.gloves, "Show com guid")
    Page.Show("naoexiste", "nada") tick() eq(NS.DB().ui.sub.desencantar, "fila", "sub-aba torta")
    hover(rowOf(list, "Precision Bow")) ok(tip.bag and tipHas("Desencantar") and tipHas("Botão direito"), "dica da linha")

    -- botao direito: menu
    local menu
    local realMenu = Kit.Menu
    Kit.Menu = function(_, entries) menu = entries end
    rowOf(list, "Imperial Leather Gloves"):Click("RightButton") Kit.Menu = realMenu
    eq(menu[1].label, "Imperial Leather Gloves", "menu do item") eq(#menu, 5, "quatro acoes")
    menu[3].onClick() T.advance(1) tick() eq(rowOf(list, "Imperial"), nil, "Agora nao tira da fila") eq(#Guard.Lists().skip, 1, "sessao")
    menu[4].onClick() eq(Guard.IsNever(9803), true, "Nunca") menu[5].onClick() eq(Guard.IsKept(W.g.gloves), true, "Guardar")
    Guard.Never(9803, false) Guard.Keep(W.g.gloves, false) Guard.ClearSkips() T.advance(1) tick()

    -- controles do alto
    press(host, "Pausar") eq(Q.IsPaused(), true, "pausa") ok(shows(host, "a fila está pausada"), "o cartao diz") press(host, "Continuar") eq(Q.IsPaused(), false, "continua")
    local signals = {}
    NS.Listen("OPCAO", function(_, s, k) signals[#signals + 1] = s .. "." .. k end)
    press(host, "Azuis") eq(NS.DB().guard.q3, false, "azuis desligados") eq(signals[1], "guard.q3", "sinal") T.advance(1) tick()
    eq(rowOf(list, "Sword of Serenity"), nil, "saiu da fila") press(host, "Azuis") T.advance(1) tick() ok(rowOf(list, "Sword of Serenity"), "voltou")
    press(host, "Seguro primeiro")
    local pick
    for _, f in ipairs(T.frames) do if visible(f) and f._kind == "Button" and f._scripts.OnClick then for _, r in ipairs(f._regions) do if r._text == "Maior valor" then pick = f end end end end
    ok(pick, "lista de ordens aberta") pick:Click() T.advance(1) tick() eq(NS.DB().fila.order, "valor", "ordem gravada") eq(cell(rows(list)[1], "name"), "Sword of Serenity", "maior valor primeiro")
    option("fila", "order", "seguro") T.advance(1) tick()

    -- cartao
    local win = NS.UI.QueueWindow
    press(host, "Desencantar...") eq(win.IsShown(), true, "abre a janelinha") win.Close()
    local now = Q.Current()
    press(host, "Agora não") eq(Guard.IsSkipped(now.entry), true, "agora nao") Guard.ClearSkips() T.advance(1) tick()
    now = Q.Current() press(host, "Nunca") eq(Guard.IsNever(now.info.id), true, "nunca") ok(said("nunca desencantar. Para desfazer"), "aviso diz como desfazer") Guard.Never(now.info.id, false) T.advance(1) tick()
    now = Q.Current() press(host, "Guardar peça") eq(Guard.IsKept(now.entry.guid), true, "guarda a peca") T.advance(1) tick()

    -- fora da fila
    local out
    for _, f in ipairs(T.frames) do if rawget(f, "rows") and #f.rows > 0 and f.rows[1].cells.why and visible(f) then out = f end end
    eq(cell(rowOf(out, "Eye of the Beast"), "why"), "esta qualidade está desligada", "motivo")
    eq(rowOf(out, "Blackstone Ring").act._shown, false, "conjunto: sem botao, a regra nao se passa por cima")
    local kept = rowOf(out, now.info.name) eq(plain(kept.act.label._text), "Não guardar", "guardada") kept.act:Click() T.advance(1) tick() eq(Guard.IsKept(now.entry.guid), false, "solta")
    Guard.Never(9806, true) T.advance(1) tick() local never = rowOf(out, "Precision Bow") eq(plain(never.act.label._text), "Tirar do Nunca", "nunca") never.act:Click() eq(Guard.IsNever(9806), false, "tira") T.advance(1) tick()
    local calls, undo = wrap(Q, "Allow")
    rowOf(out, "Eye of the Beast").act:Click() eq(calls[1][1], W.g.epic, "libera so esta peca") undo() T.advance(1) tick()
    eq(Q.Current().entry.guid, W.g.epic, "e ela vira a proxima") ok(shows(host, "aperte de novo para confirmar"), "epico avisa que confirma")
    hover(rowOf(out, "Blackstone Ring")) ok(tipHas("Fora da fila: parte de um conjunto"), "dica com o motivo")
    noLayoutProblem(host, "com fora da fila")

    -- pior caso: ingles, noite, letra 1.6, janela no minimo
    for _, size in ipairs({ { 1000, 560 }, { 920, 500 }, { 740, 300 }, { 1500, 860 } }) do
        for _, v in ipairs({ { "en", "noite", 1.6 }, { "pt", "livro", 1.6 }, { "pt", "livro", 1 }, { "en", "livro", 0.7 } }) do
            resize(size[1], size[2]) look(v[1], v[2], v[3]) resize(size[1], size[2])
            noLayoutProblem(host, "fila " .. size[1] .. "x" .. size[2] .. " " .. v[1] .. " " .. v[3])
            ok(#rows(listWith(host, "value")) >= 1, "sempre cabe uma linha")
        end
    end
    T.noErrors("fila")
end

-------------------------------------------------------------------------------
-- UI/DE: ignorados, resultados, diario
-------------------------------------------------------------------------------
do
    start({ bags = fullBags, char = journal() })
    history()
    local Guard = NS.Guard
    Guard.Never(9804, true) Guard.Keep(W.g.sword, true) Guard.Cant(9805, true)
    Guard.Skip(NS.Bags.Slot(0, 1)) Guard.Skip(NS.Bags.Slot(0, 2)) Guard.Skip(NS.Bags.Slot(0, 3)) T.advance(1)
    openPage("ignorados")
    local list = listWith(host, "at")
    eq(#rows(list), 3, "tres deixadas pra depois") ok(button(host, "Nunca  1") and button(host, "Peças guardadas  1") and button(host, "O jogo recusou  1"), "contagens")
    rowOf(list, "Robe of the Night Owl").act:Click() T.advance(1) tick()
    eq(#Guard.Lists().skip, 2, "tira so uma") eq(Guard.IsSkipped(NS.Bags.Slot(0, 1)), false, "a certa") ok(button(host, "Nesta sessão  2"), "conta de novo")
    press(host, "Limpar a lista") eq(#T.popups, 1, "limpar pergunta") T.answer(false) eq(#Guard.Lists().skip, 2, "Nao: fica")
    press(host, "Limpar a lista") T.answer(true) T.advance(1) tick() eq(#Guard.Lists().skip, 0, "Sim: limpa") ok(not button(host, "Limpar a lista"):IsEnabled(), "nada pra limpar")
    for label, check in pairs({ ["Nunca  1"] = function() return Guard.IsNever(9804) end, ["Peças guardadas  1"] = function() return Guard.IsKept(W.g.sword) end,
        ["O jogo recusou  1"] = function() return #Guard.Lists().cant == 1 end }) do
        press(host, label) eq(#rows(list), 1, label) ok(check(), "estava") hover(rows(list)[1]) ok(tipHas("item "), "dica") noLayoutProblem(host, label)
        rows(list)[1].act:Click() T.advance(1) tick() ok(not check(), "tirou") eq(#rows(list), 0, "vazia")
    end

    openPage("resultados")
    ok(shows(host, "48 desencantes de 4 itens"), "resumo") list = listWith(host, "real")
    eq(cell(rows(list)[1], "table"), "75%", "tabela") eq(cell(rows(list)[1], "real"), "67%", "real") eq(cell(rows(list)[1], "few"), "", "36: dados bastam") eq(cell(rows(list)[4], "few"), "poucos dados", "12: poucos")
    press(host, "Por item") list = listWith(host, "gives") eq(#rows(list), 4, "um por item") eq(cell(rowOf(list, "Precision Bow"), "gives"), "100% Greater Astral Essence (média 1)", "o que virou")
    hover(rows(list)[1]) ok(tipHas("Virou: "), "dica")
    press(host, "Por material") list = listWith(host, "qty") eq(cell(rows(list)[1], "qty"), "84", "total do po") ok(cell(rows(list)[1], "from"):find("Ravager's Armguards 50%", 1, true), "de onde vem")
    hover(rows(list)[1]) ok(tipHas("Ravager's Armguards=12x · 50%"), "dica com as origens") noLayoutProblem(host, "materiais")
    local help
    eachFrame(host, function(f) if f._kind == "Button" and f._tip and f._tip[1] == "Como o addon aprende" then help = f end end)
    hover(help) ok(tipHas("Memória usada pelo addon=3.2 MB"), "memoria so quando pede")
    press(host, "Apagar aprendizado") eq(#T.popups, 1, "pergunta") T.answer(false) eq(NS.Learn.Stats().disenchants, 48, "Nao: fica")
    press(host, "Apagar aprendizado") T.answer(true) T.advance(1) tick() eq(NS.Learn.Stats().disenchants, 0, "Sim: apaga") ok(shows(host, "Nenhum desencante anotado ainda."), "vazio")

    openPage("diario")
    list = listWith(host, "profit")
    eq(#rows(list), 2, "hoje") eq(cell(rows(list)[1], "profit"), "+19s 80c", "lucro") eq(cell(rows(list)[1], "cost"), "60s", "custo") eq(cell(rows(list)[1], "mats"), "4x Vision Dust", "virou")
    eq(cell(rows(list)[2], "mats"), "resultado não lido", "nao lido") eq(cell(rows(list)[2], "profit"), "-", "sem lucro inventado") ok(shows(host, "2 desencantes · valeram 79s 80c (est.) · custaram 60s · lucro +19s 80c (est.)"), "totais")
    press(host, "7 dias") eq(#rows(list), 3, "semana") press(host, "Tudo") eq(#rows(list), 4, "tudo, sem o lixo") ok(cell(rows(list)[4], "worth"):find("+?", 1, true), "preco que faltou")
    press(host, "Sessão") eq(#rows(list), 0, "sessao nova") ok(shows(host, "Nenhum desencante neste período."), "vazia") NS.Char().filaChar.session = T.server - 3000 press(host, "Sessão") eq(#rows(list), 2, "sessao") hover(rows(list)[1]) ok(tipHas("Virou: 4x Vision Dust"), "dica")
    history()
    for _, sub in ipairs({ "ignorados", "resultados", "diario" }) do
        openPage(sub)
        for _, view in ipairs(sub == "resultados" and { 1, 2, 3 } or { 1 }) do
            look("pt", "livro", 1) resize(920, 500)
            if sub == "resultados" then press(host, ({ "Tabela x real", "Por item", "Por material" })[view]) end
            noLayoutProblem(host, sub .. view)
            look("en", "noite", 1.6) noLayoutProblem(host, sub .. view .. " en 1.6") resize(740, 300) noLayoutProblem(host, sub .. view .. " en 1.6 pequena")
        end
    end
    T.noErrors("outras sub-abas")
end

-------------------------------------------------------------------------------
-- UI/DE: banco estragado, modulo quebrado, sem guid, em combate
-------------------------------------------------------------------------------
do
    start({ bags = fullBags, db = { ui = { sub = 5, fontScale = "x" }, guard = { q2 = "x", never = 3, keep = "y" }, learn = { items = 5, rows = "x" }, fila = 7, de = "x" },
        char = { filaChar = { log = { 5, "x", { t = {} } }, total = "x", skip = 9 } } })
    local Page = openPage()
    for _, sub in ipairs({ "fila", "ignorados", "resultados", "diario" }) do openPage(sub) end
    press(host, "Tudo") T.noErrors("banco estragado")
    -- modulos devolvendo nil
    local Q = NS.Queue
    local real = {}
    for _, name in ipairs({ "List", "Out", "Current", "Log", "Totals", "Value", "Count" }) do real[name] = Q[name] Q[name] = function() end end
    local lists, stats, compare = NS.Guard.Lists, NS.Learn.Stats, NS.Learn.Compare
    NS.Guard.Lists, NS.Learn.Stats, NS.Learn.Compare = function() end, function() end, function() end
    for _, sub in ipairs({ "fila", "ignorados", "resultados", "diario" }) do openPage(sub) end
    openPage("fila") ok(shows(host, "Nada para desencantar nas bolsas."), "sem dados: estado vazio") eq(Page.Badge(), nil, "sem numero") T.noErrors("modulos vazios")
    NS.Guard.Lists, NS.Learn.Stats, NS.Learn.Compare = lists, stats, compare
    -- modulo com erro: a tela fica de pe, o erro e anotado
    Q.List = function() error("fila quebrada") end
    Page.Refresh() ok(#T.errors > 0, "erro anotado") T.errors = {}
    for name, fn in pairs(real) do Q[name] = fn end
    -- sub-aba que nao monta
    start({ bags = fullBags })
    local chips = Kit.Segmented
    Kit.Segmented = function() error("sem peca") end
    openPage("diario") ok(shows(host, "esta tela deu erro, veja /enc erros"), "sub-aba quebrada avisa") Page.Refresh() T.errors = {}
    Kit.Segmented = chips openPage("fila") ok(#rows(listWith(host, "value")) > 0, "as outras seguem") T.noErrors("sub-aba quebrada")

    -- sem guid: guardar e liberar dizem que nao da
    W.guid = false bagsChanged() tick()
    press(host, "Guardar peça") ok(said("não identifica a peça"), "diz por que nao guarda")
    local out
    for _, f in ipairs(T.frames) do if rawget(f, "rows") and #f.rows > 0 and f.rows[1].cells.why and visible(f) then out = f end end
    rowOf(out, "Eye of the Beast").act:Click() eq(NS.Queue.List()[1].info.id ~= 9810, true, "nao libera")
    W.guid = true bagsChanged() tick()
    -- conjuntos ilegiveis: avisa
    local sets = C_Container.GetContainerItemEquipmentSetInfo
    C_Container.GetContainerItemEquipmentSetInfo = nil
    start({ bags = fullBags }) openPage() ok(said("não consigo ler os conjuntos"), "aviso dos conjuntos") C_Container.GetContainerItemEquipmentSetInfo = sets

    -- em combate a pagina segue viva e nada protegido e tocado
    G.blocked = nil T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.advance(3) tick()
    ok(shows(host, "em combate: a fila espera"), "diz que espera") openPage("diario") openPage("fila") press(host, "Desencantar...")
    eq(NS.UI.QueueWindow.IsShown(), false, "a janelinha nao abre em combate") ok(said("Em combate não dá para abrir"), "e avisa") eq(G.blocked, nil, "nada bloqueado")
    T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(1) T.noErrors("combate")
end

-------------------------------------------------------------------------------
-- UI/QueueWindow
-------------------------------------------------------------------------------
do
    start({ bags = fullBags })
    local QW, Q, Guard = NS.UI.QueueWindow, NS.Queue, NS.Guard
    local btn = EncantadorDEButton
    QW.Refresh() eq(QW.IsShown(), false, "nao nasce sozinha") eq(QW.Close(), true, "fechar fechada")
    W.key = "F"
    eq(QW.Open(), true, "abre") T.advance(1) tick()
    local win = QW.frame
    eq(btn:GetParent(), win.body, "a janela e a dona do botao seguro") eq(btn:IsVisible(), true, "a mostra") ok(win:IsProtected(), "e por isso protegida")
    eq(tContains(UISpecialFrames, win:GetName()), false, "o jogo nunca fecha a janela por fora")
    ok(shows(win, "Precision Bow") and shows(win, "nível 27 · vale ") and shows(win, "(est.)") and shows(win, "Faltam: 9") and shows(win, "pronto para desencantar"), "o item")
    local skin = button(win, "Desencantar (F)") ok(skin, "rotulo com a tecla")
    eq(btn:GetLeft(), skin:GetLeft(), "o seguro cobre a pele") eq(btn:GetTop(), skin:GetTop(), "em cima") eq(btn:GetWidth(), skin:GetWidth(), "mesma largura") ok(btn:GetFrameLevel() > skin:GetFrameLevel(), "por cima")
    noLayoutProblem(win, "janelinha")
    btn._scripts.OnEnter(btn) eq(skin.hot, true, "a pele acende") ok(tipHas("Tecla: F"), "dica com a tecla") btn._scripts.OnLeave(btn) eq(skin.hot, false, "apaga")

    -- o aperto de verdade arma pelo botao da janela
    local item = Q.Current()
    btn._scripts.PreClick(btn, "LeftButton", true) eq(btn:GetAttribute("type"), "spell", "armou") eq(btn:GetAttribute("target-slot"), item.entry.slot, "a peca certa")
    T.fire("UNIT_SPELLCAST_SENT", "player", nil, "cast-1", 13262) btn._scripts.PostClick(btn, "LeftButton", true) T.advance(0.3) tick()
    ok(button(win, "Desencantando..."), "rotulo lancando") press(win, "Agora não") ok(said("Espere o desencante terminar."), "no meio do lancamento avisa")
    T.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-1", 13262) T.advance(7) tick() ok(button(win, "Desencantar (F)"), "pronta de novo")

    -- a altura e o botao nao mudam de um item pro outro
    local top, height, names = btn:GetTop(), win:GetHeight(), {}
    for _ = 1, 4 do
        names[#names + 1] = Q.Current().info.name
        press(win, "Agora não") T.advance(1) tick()
        eq(win:GetHeight(), height, "mesma altura") eq(btn:GetTop(), top, "botao no mesmo lugar")
    end
    eq(#Guard.Lists().skip, 4, "quatro puladas") Guard.ClearSkips() T.advance(1) tick()
    item = Q.Current() press(win, "Nunca") eq(Guard.IsNever(item.info.id), true, "nunca") Guard.Never(item.info.id, false) T.advance(1) tick()

    -- icone: dica da peca, botao direito guarda
    local icon
    eachFrame(win, function(f) if f.SetItem and f.count then icon = f end end)
    hover(icon) ok(tip.bag and tipHas("guardar esta peça"), "dica da propria peca")
    item = Q.Current() icon:Click("LeftButton") eq(Guard.IsKept(item.entry.guid), false, "esquerdo nao faz nada") icon:Click("RightButton") eq(Guard.IsKept(item.entry.guid), true, "direito guarda")
    Guard.Keep(item.entry.guid, false) W.guid = false bagsChanged() tick() icon:Click("RightButton") ok(said("não identifica a peça"), "sem guid diz") W.guid = true bagsChanged() tick()

    -- qualidade, pausa, opcoes, ajuda
    press(win, "Azuis") eq(NS.DB().guard.q3, false, "qualidade") press(win, "Azuis") T.advance(1) tick()
    local function head(name) local hit eachFrame(win, function(f) local t = f._tip and f._tip[2] if t == name or (type(t) == "function" and t() == name) then hit = f end end) ok(hit, name) return hit end
    head("Pausar a fila. Pausada, o botão não faz nada."):Click() tick() eq(Q.IsPaused(), true, "pausa") ok(shows(win, "a fila está pausada"), "diz") ok(not skin:IsEnabled(), "botao apagado")
    head("Continuar a fila."):Click() T.advance(1) tick() eq(Q.IsPaused(), false, "continua")
    local gear = head("Opções da fila: o que entra, o que fica protegido.")
    gear:Click() ok(said("As opções ainda não abriram"), "sem o Main avisa")
    local setting NS.UI.Main = { OpenSetting = function(k) setting = k end } gear:Click() eq(setting, "guard", "abre as opcoes da fila") eq(Q.IsPaused(), false, "abrir opcoes nao pausa")
    head("Como funciona esta janela."):Click() tick() ok(said("Desencantar destrói a peça"), "ajuda") noLayoutProblem(EncantadorQueueWindow, "com ajuda")

    -- confirmar epico
    option("guard", "q2", false) option("guard", "q3", false) option("guard", "q4", true) T.advance(7) tick() eq(Q.Current().info.id, 9810, "so o epico")
     ok(shows(win, "item épico"), "avisa antes") btn._scripts.PreClick(btn, "LeftButton", true) btn._scripts.PostClick(btn, "LeftButton", true) tick()
    ok(button(win, "Confirmar? (F)"), "pede o segundo aperto") eq(btn:GetAttribute("type"), nil, "e nao armou") T.advance(5) tick() ok(button(win, "Desencantar (F)"), "passou o tempo")
    option("guard", "q2", true) option("guard", "q3", true) option("guard", "q4", false) T.advance(1) tick()

    -- X, Esc e tecla adiam a abertura automatica; Close puro nao
    local snooze, undo = wrap(Q, "Snooze")
    win.close:Click() eq(QW.IsShown(), false, "X fecha") eq(#snooze, 1, "e adia") eq(said("Desencantar destrói a peça"), false, "a ajuda fecha junto")
    QW.Toggle() eq(QW.IsShown(), true, "tecla abre") QW.Toggle() eq(#snooze, 2, "tecla fecha e adia")
    QW.Open() QW.Close() eq(#snooze, 2, "Close puro nao adia")
    QW.Open() T.flush(0) eq(EncantadorQueueEsc:IsShown(), true, "Esc vale") EncantadorQueueEsc:Hide() eq(QW.IsShown(), false, "Esc fecha") eq(#snooze, 3, "e adia") T.flush(0)
    NS.DB().ui.esc = "nada" QW.Open() T.flush(0) eq(EncantadorQueueEsc:IsShown(), false, "ui.esc = nada") NS.DB().ui.esc = "fecha" NS.Emit("OPCAO", "ui", "esc") eq(EncantadorQueueEsc:IsShown(), true, "opcao ao vivo") undo()

    -- combate: a Queue esconde e devolve
    G.blocked = nil
    T.fire("PLAYER_REGEN_DISABLED") eq(QW.IsShown(), false, "some antes da trava") T.combat = true T.advance(1) eq(QW.Open(), false, "nao abre na luta") eq(QW.Toggle(), false, "nem pela tecla")
    NS.Emit("FILA") T.advance(1) T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(1) tick() eq(QW.IsShown(), true, "volta depois")
    -- com hideCombat desligado ela fica, apagada, e nada protegido e tocado
    NS.DB().ui.hideCombat = false T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.advance(1) tick() eq(QW.IsShown(), true, "fica")
    ok(button(win, "Em combate") and not skin:IsEnabled(), "apagada") Kit.SetTheme("noite") NS.DB().ui.lang = "en" NS.Emit("IDIOMA", "en") option("ui", "fontScale", 1.6) T.advance(1) tick()
    NS.DB().ui.lang = "pt" NS.Emit("IDIOMA", "pt") eq(QW.Close(), false, "nem fecha") eq(G.blocked, nil, "nada protegido tocado na luta") T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(1) tick()
    T.noErrors("janela na luta")
    noLayoutProblem(win, "letra mudou na luta: acerta depois")

    for _, key in ipairs({ "F", "CTRL-SHIFT-F" }) do
        W.key = key T.fire("UPDATE_BINDINGS")
        for _, v in ipairs({ { "en", "noite", 1.6 }, { "pt", "livro", 1.6 }, { "pt", "livro", 1 }, { "en", "livro", 0.7 } }) do
            look(v[1], v[2], v[3]) noLayoutProblem(win, key .. " " .. v[1] .. " " .. v[3])
            eq(btn:GetWidth(), skin:GetWidth(), "seguro e pele iguais")
        end
    end
    look("pt", "livro", 1) W.key = nil T.fire("UPDATE_BINDINGS") tick() ok(button(win, "Desencantar"), "sem tecla")

    -- vazia
    for bag in pairs(T.bags) do T.bags[bag] = {} end bagsChanged() tick()
    ok(shows(win, "Nada para desencantar nas bolsas.") and shows(win, "Faltam: 0"), "vazia") ok(not button(win, "Nunca"):IsEnabled() and not skin:IsEnabled(), "botoes apagados")
    local opened = 0 NS.UI.AHTab.Open = function() opened = opened + 1 end press(win, "Procurar barato na AH") eq(opened, 1, "leva pra AH") noLayoutProblem(win, "vazia")
    look("en", "noite", 1.6) noLayoutProblem(win, "vazia 1.6")
    T.noErrors("janelinha")

    -- /enc fila, abrir pela primeira vez na luta, erro na montagem
    start({ bags = fullBags }) QW = NS.UI.QueueWindow
    T.combat = true NS.RunSlash("fila") eq(QW.IsShown(), false, "primeira vez na luta: nao") eq(QW.Open(true), false, "nem sozinha") T.combat = false NS.RunSlash("fila") eq(QW.IsShown(), true, "/enc fila") T.noErrors("abrir")
    start({ bags = fullBags }) QW = NS.UI.QueueWindow
    local real = Kit.ItemIcon Kit.ItemIcon = function() error("quebrou") end
    eq(QW.Open(), false, "nao montou") eq(QW.Open(), false, "e nao tenta de novo") eq(#T.errors, 1, "um erro so") Kit.ItemIcon = real T.errors = {} QW.Refresh() NS.Emit("FILA") T.advance(1)

    -- abre sozinha quando a opcao manda
    start({ bags = fullBags, db = { fila = { auto = true } } }) T.advance(1) eq(NS.UI.QueueWindow.IsShown(), true, "automatica")
    NS.UI.QueueWindow.frame.close:Click() bagsChanged() eq(NS.UI.QueueWindow.IsShown(), false, "fechada no X nao volta na hora") T.noErrors("automatica")
end

-------------------------------------------------------------------------------
-- UI/AHTab
-------------------------------------------------------------------------------
local function openAH()
    if not AuctionHouseFrame then makeAH() end
    AuctionHouseFrame:Show()
    T.fire("AUCTION_HOUSE_SHOW") T.advance(1) settle()
end
local function closeAH() AuctionHouseFrame:Hide() T.fire("AUCTION_HOUSE_CLOSED") T.advance(0.5) settle() end
local function found(id, price, qty, ilvl)
    return { itemKey = { itemID = id, itemLevel = ilvl or T.items[id].ilvl, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = price, totalQuantity = qty or 1 }
end
local RESULTS = function() return { found(9806, 900, 4), found(9801, 2100, 3), found(9804, 2300), found(9805, 3100, 2), found(9803, 5200, 2), found(9807, 5900), found(9808, 7000), found(9809, 60000) } end
local function scanAll(panel, label)
    press(panel, label or "Procurar tudo")
    A.browse = RESULTS()
    T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") T.advance(6) tick()
end
local function answer(id, offers)
    A.offers[id] = offers
    T.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = T.items[id].ilvl, itemSuffix = 0, battlePetSpeciesID = 0 })
    T.advance(0.3) tick()
end
local function auction(n, id, price) return { auctionID = n, buyoutAmount = price, quantity = 1, itemLink = T.items[id].link } end

do  -- a aba, com a biblioteca
    local lib = start({ bags = fullBags, lib = true })
    local Tab = NS.UI.AHTab
    Tab.Refresh() eq(Tab.IsShown(), false, "nada antes da AH") eq(Tab.Open(), false, "AH fechada") ok(said("Abra a casa de leilões primeiro."), "avisa") eq(lib.calls, 0, "nao cria no login")
    -- a janela do jogo chega um instante depois do aviso
    T.fire("AUCTION_HOUSE_SHOW") T.advance(0.3) eq(lib.calls, 0, "espera a janela") makeAH() AuctionHouseFrame:Show() T.advance(0.5) settle()
    eq(lib.calls, 1, "cria a aba") eq(lib.made.EncantadorDE._text, "Desencantar", "nome") eq(Tab.IsShown(), false, "sem abrir sozinha") eq(EncantadorAHTabButton, nil, "sem botao proprio")
    closeAH() openAH() eq(lib.calls, 1, "uma vez so")
    lib.made.EncantadorDE:Click() tick() eq(Tab.IsShown(), true, "clique abre") eq(AuctionHouseFrame._title, "Encantador: desencantar", "titulo da AH")
    AuctionHouseFrame.Tabs[1]:Click() eq(Tab.IsShown(), false, "outra aba esconde") eq(Tab.Open(), true, "Open pela biblioteca")
    look("en", "livro", 1) eq(lib.made.EncantadorDE._text, "Disenchant", "aba no idioma") look("pt", "livro", 1)
    option("ah", "tab", false) eq(lib.made.EncantadorDE._shown, false, "opcao desliga") eq(Tab.Open(), false, "e nao abre") option("ah", "tab", true) eq(lib.made.EncantadorDE._shown, true, "liga de novo")
    T.noErrors("com biblioteca")
    -- biblioteca que da erro: botao proprio
    lib = start({ bags = fullBags, lib = true }) lib.CreateTab = function() error("biblioteca velha") end
    openAH() ok(EncantadorAHTabButton and EncantadorAHTabButton._shown, "cai no botao proprio") eq(NS.UI.AHTab.Open(), true, "e funciona") T.noErrors("biblioteca com erro")
    -- opcao desligada: nem cria
    EncantadorAHTabButton = nil
    lib = start({ bags = fullBags, lib = true, db = { ah = { tab = false } } }) openAH() eq(lib.calls, 0, "ah.tab desligado: sem aba") option("ah", "tab", true) T.advance(0.5) eq(lib.calls, 1, "ligar com a AH aberta cria")
end

do  -- sem a biblioteca
    start({ bags = fullBags })
    local Tab = NS.UI.AHTab
    makeAH()
    -- outro addon com aba propria, depois das do jogo
    local foreign = CreateFrame("Button", nil, AuctionHouseFrame) foreign:SetSize(90, 32) foreign:SetPoint("TOPLEFT", AuctionHouseFrame.Tabs[3], "TOPRIGHT", 3, 0)
    openAH()
    local own = EncantadorAHTabButton
    ok(own and own:IsVisible(), "botao de aba proprio") ok(own:GetLeft() >= foreign:GetRight(), "depois da ultima aba, sem cobrir") eq(own:GetTop(), foreign:GetTop(), "na mesma linha")
    local buy = AuctionHouseFrame.Tabs[1]
    eq(buy:IsEnabled(), false, "a aba Comprar do jogo esta escolhida")
    own:Click() tick() eq(Tab.IsShown(), true, "abre por cima") eq(buy:IsEnabled(), true, "a do jogo apaga (e da pra clicar nela)") eq(own._on, true, "a nossa acende")
    ok(Tab.frame:GetFrameLevel() > AuctionHouseFrame:GetFrameLevel() + 100, "por cima do conteudo") ok(Tab.frame:GetBottom() >= AuctionHouseFrame:GetBottom(), "dentro da janela")
    buy:Click() eq(Tab.IsShown(), false, "mesma aba do jogo: volta") eq(buy:IsEnabled(), false, "e ela acende de novo") eq(own._on, false, "a nossa apaga")
    own:Click() AuctionHouseFrame.Tabs[2]:Click() eq(Tab.IsShown(), false, "outra aba do jogo") eq(buy:IsEnabled(), true, "sem duas acesas")
    own:Click() closeAH() openAH() eq(Tab.IsShown(), false, "fechar a AH fecha o painel") eq(EncantadorAHTabButton, own, "o mesmo botao")
    option("ah", "tab", false) eq(own._shown, false, "opcao desliga") option("ah", "tab", true) T.advance(0.2) eq(own._shown, true, "liga")
    NS.RunSlash("ah") eq(Tab.IsShown(), true, "/enc ah") T.noErrors("sem biblioteca")
end

do  -- procurar, conferir, comprar
    start({ bags = fullBags, empty = false })
    NS.DB().prices.seen = {} T.advance(6) NS.Emit("PRECOS") T.advance(1)
    openAH()
    local Tab, Scan = NS.UI.AHTab, NS.Scan
    Tab.Open() tick()
    local panel = Tab.frame
    ok(shows(panel, "Ainda não sei o preço de nenhum material"), "sem precos explica")
    local mats, undo = wrap(Scan, "ReadMats") press(panel, "Ler preços dos materiais") eq(#mats, 1, "le os precos") eq(A.keys, 1, "pediu pra AH") undo()
    ok(not button(panel, "Procurar tudo"):IsEnabled(), "lendo: nao comeca outra") Scan.Stop() T.advance(1) tick()
    for id, price in pairs(PRICES) do NS.Prices.Record(id, price, 200) end T.advance(1) tick()
    ok(shows(panel, "Clique em Procurar tudo: vejo armas"), "primeira vez") noLayoutProblem(panel, "AH vazia")
    for label, say in pairs({ ["Minha lista  0"] = "Sua lista está vazia", ["Candidatos  0"] = "os candidatos vêm dos dados dele", ["Comprados  0"] = "Nada comprado por aqui ainda." }) do
        press(panel, label) ok(shows(panel, say), label .. ": explica") noLayoutProblem(panel, label) press(panel, "Achados  0")
    end

    scanAll(panel)
    ok(button(panel, "Achados  7"), "sete valem") local list = listWith(panel, "roi") eq(#rows(list), 7, "sete linhas")
    local ring = rowOf(list, "Blackstone Ring") eq(cell(ring, "price"), "70s", "preco") eq(cell(ring, "profit"), "+" .. NS.Money(ring.item.profit), "lucro") eq(cell(ring, "roi"), math.floor(ring.item.roi + 0.5) .. "%", "retorno")
    ok(rows(list)[1].item.profit >= rows(list)[2].item.profit, "maior lucro primeiro") noLayoutProblem(panel, "achados")
    hover(ring) ok(tipHas("compre até (est.)=") and tipHas("sua leitura") and tipHas("Não compra"), "dica: teto, fonte e idade")
    -- ordenar
    list.heads.price:Click() tick() eq(NS.DB().ah.sortKey, "price", "ordem gravada") eq(rows(list)[1].item.id, 9806, "mais barato primeiro") list.heads.profit:Click() tick() eq(NS.DB().ah.sortDesc, true, "maior primeiro")
    -- + lista
    ring = rowOf(list, "Blackstone Ring") ring.add:Click() tick() eq(ring.item.listed, true, "na lista") ok(not ring.add:IsEnabled(), "uma vez so") ok(button(panel, "Minha lista  1"), "conta")

    -- 1o clique: confere
    local inspect = wrap(Scan, "Inspect") local buys = wrap(Scan, "Buy")
    ring:Click("LeftButton") tick() eq(inspect[1][1], ring.item, "clique na linha confere") eq(A.search, 1, "uma busca") ok(not button(panel, "Comprar"):IsEnabled(), "comprar apagado")
    ring:Click("LeftButton") tick() eq(#inspect, 1, "clique duplo nao pede de novo") eq(#A.bids, 0, "e nao compra")
    A.offers[9808] = { auction(77, 9808, 7000), auction(78, 9808, 9000) }
    T.fire("ITEM_SEARCH_RESULTS_UPDATED", ring.item.itemKey)
    -- a cotacao acabou de aparecer: clique nao vale
    Tab.Refresh() local buy = button(panel, "Comprar por 70s (8 s)") ok(buy and buy:IsEnabled(), "botao com o preco")
    buy:Click() eq(#buys, 0, "clique junto com a cotacao nao compra") T.advance(0.3) buy:Click() eq(#buys, 0, "nem 0,3 s depois")
    noLayoutProblem(panel, "com cotacao") T.advance(1) tick() ok(button(panel, "Comprar por 70s (7 s)"), "conta os segundos") ok(shows(panel, "Mais barato agora: 70s"), "linha do preco")
    -- linha de outro item enquanto ha cotacao; a cotacao troca, o botao mostra antes de valer
    buy:Click() eq(#buys, 1, "agora sim") eq(#A.bids, 1, "um lance") eq(A.bids[1][1], 77, "o leilao mostrado") eq(A.bids[1][2], 7000, "pelo preco do botao") buy:Click() eq(#A.bids, 1, "segundo clique nao compra outro") tick()
    ok(button(panel, "Comprando..."), "esperando") T.money = T.money - 7000 T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77) T.advance(0.5) tick()
    ok(shows(panel, "Gastou nesta sessão: 70s"), "gasto") ok(button(panel, "no correio: 1"), "a caminho") ok(button(panel, "Comprados  1"), "comprados") eq(NS.UI.QueueWindow.IsShown(), false, "nada abre sozinho")
    press(panel, "no correio: 1") ok(said("chegam pelo correio"), "manda pegar no correio")

    -- cotacao que vence volta o botao
    local bow = rowOf(list, "Precision Bow") bow:Click() answer(9806, { auction(90, 9806, 900) }) ok(button(panel, "Comprar por 9s (8 s)"), "cotacao") T.advance(9) tick() ok(not button(panel, "Comprar"):IsEnabled(), "venceu") ok(shows(panel, "A cotação venceu"), "e diz")
    -- mais de um a venda: confere o proximo
    press(panel, "Conferir") answer(9806, { auction(90, 9806, 900), auction(91, 9806, 950) }) T.advance(1) tick() button(panel, "Comprar por 9s (7 s)"):Click() T.money = T.money - 900 T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 90) T.advance(0.5) tick()
    press(panel, "Conferir o próximo") eq(inspect[#inspect][1].id, 9806, "o mesmo item") Scan.Stop() T.advance(1) tick()

    -- a peca chega do correio
    T.fire("MAIL_SHOW") put(3, 1, 9808, { guid = "Item-anel", bound = false }) bagsChanged() T.fire("MAIL_CLOSED") tick() ok(button(panel, "Prontos para desencantar: 1 · no correio: 1"), "chegou") press(panel, "Prontos para desencantar: 1 · no correio: 1") eq(NS.UI.QueueWindow.IsShown(), true, "abre a janelinha") NS.UI.QueueWindow.Close()
    press(panel, "Comprados  2") list = listWith(panel, "where") eq(cell(rowOf(list, "Blackstone"), "where"), "nas bolsas", "situacao") eq(cell(rowOf(list, "Precision"), "where"), "no correio", "situacao") ok(shows(panel, "2 compras: 79s"), "totais") noLayoutProblem(panel, "comprados")
    hover(rows(list)[1]) ok(tipHas("comprado por="), "dica") rowOf(list, "Blackstone").keep:Click() eq(#T.popups, 1, "ficar com a peca pergunta") T.answer(false) eq(#Scan.Pending(), 2, "Nao") rowOf(list, "Blackstone").keep:Click() T.answer(true) T.advance(0.5) tick() eq(#Scan.Pending(), 1, "Sim") eq(cell(rowOf(list, "Blackstone"), "where"), "ficou com você", "marcada")

    -- minha lista: compre ate, tirar
    press(panel, "Minha lista  1") list = listWith(panel, "max") local row = rows(list)[1] type_(row.max, "50s") eq(Scan.Rows("lista")[1].max, 5000, "teto gravado") tick()
    row.max:SetFocus() row.max:SetText("80s") Tab.Refresh() eq(row.max:GetText(), "80s", "refresh nao apaga o que se escreve") row.max:ClearFocus() eq(Scan.Rows("lista")[1].max, 8000, "sair da caixa grava")
    type_(row.max, "") eq(Scan.Rows("lista")[1].max, 0, "vazio: a conta do addon") noLayoutProblem(panel, "lista") hover(row) ok(tipHas("Agora: "), "motivo na dica")
    row.del:Click() tick() ok(button(panel, "Minha lista  0"), "tirou")

    -- filtros e chaves
    press(panel, "Filtros") noLayoutProblem(panel, "filtros") local box = {} eachFrame(panel, function(f) if f.key and f.box then box[f.key] = f.box end end)
    type_(box.minProfit, "1g") eq(NS.DB().ah.minProfit, 10000, "lucro minimo") type_(box.budget, "5g") eq(NS.DB().ah.budget, 50000, "orcamento") type_(box.budget, "") eq(NS.DB().ah.budget, 0, "vazio = sem limite") type_(box.pages, "12") eq(NS.DB().ah.pages, 12, "paginas") type_(box.maxPrice, "xx") eq(NS.DB().ah.maxPrice, 0, "texto torto nao grava")
    hover(box.maxLoss) ok(tipHas("render menos"), "dica") press(panel, "Voltar para a lista") scanAll(panel) type_(box.minProfit, "90g") T.advance(1) tick() press(panel, "Achados  0") ok(shows(panel, "Nada com lucro agora. Escondidos: ") and shows(panel, "sem o lucro mínimo"), "conta os escondidos") press(panel, "Mexer nos filtros") ok(shows(panel, "Lucro mínimo (est.)"), "leva aos filtros")
    type_(box.minProfit, "20s") press(panel, "Filtros") T.advance(1) tick() press(panel, "Armas") eq(NS.DB().ah.weapon, false, "classe") T.advance(1) tick() press(panel, "Armas") press(panel, "Azuis") eq(NS.DB().ah.q3, false, "qualidade") press(panel, "Azuis") T.advance(1) tick()

    -- parar e busca rapida
    local start2 = wrap(Scan, "Start") Scan.ListAdd(T.items[9801].link) press(panel, "Busca rápida") eq(start2[1][1], "rapida", "rapida") press(panel, "Parar") eq(Scan.IsRunning(), false, "parou") T.advance(1) tick()
    T.combat = true press(panel, "Procurar tudo") ok(said("em combate: espere"), "motivo em aviso") T.combat = false T.advance(5) tick()

    -- vigiar no Mercador, candidatos, avisos em ambar
    local watched = {}
    MercadorNS = { Watch = { Add = function(id, copper) watched[id] = copper return true end }, Market = { AgeHours = function() return 6 end, Info = function(id) return { reference = PRICES[id], minBuyout = PRICES[id], quantity = 2 } end,
        Each = function(fn) fn(9805, { minBuyout = 2000 }) fn(9812, { minBuyout = 90000 }) end } } MercadorMarket = { stamp = T.server - 100 * 3600 }
    NS.Prices.Record(DUST, PRICES[DUST], 2) T.advance(1) tick()        -- a leitura usada viu 2 a venda; o Mercador nao manda no aviso
    scanAll(panel) list = listWith(panel, "roi") row = rowOf(list, "Robe of the Night Owl") row:Click() answer(9801, { auction(120, 9801, 2100) }) press(panel, "Vigiar no Mercador") eq(watched[9801], row.item.maxPay, "ate o teto calculado")
    ok(cell(row, "name"):find("poucos leilões", 1, true), "aviso na linha") hover(row) ok(tipHas("Poucos leilões: só 2 de"), "e na dica")
    Scan.Candidates(true) T.advance(6) press(panel, "Achados  7") Scan.CancelQuote() T.advance(6) tick() press(panel, "Candidatos  1") list = listWith(panel, "roi") eq(#rows(list), 1, "so o que da lucro") hover(rows(list)[1]) ok(tipHas("confira na AH"), "diz que e do Mercador") noLayoutProblem(panel, "candidatos")
    T.noErrors("AH")

    -- preco velho ou de poucos leiloes: aparece marcado, nao e recomendado, e a tela diz o que fazer
    MercadorNS, MercadorMarket = nil, nil T.advance(61) NS.Emit("OPCAO", "prices")
    for id, price in pairs(PRICES) do NS.Prices.Record(id, price, 200) end NS.DB().prices.seen["Forever-Horde"][DUST] = { PRICES[DUST], NS.Now(), 1 } NS.DB().prices.seen["Forever-Horde"][11174] = { PRICES[11174], NS.Now() - 80 * 3600, 200 }
    T.advance(6) NS.Emit("PRECOS") T.advance(1) T.advance(5) tick() scanAll(panel) press(panel, "Achados  " .. #Scan.Rows("achados"))
    local _, hid = Scan.Rows("achados") ok((hid.preco_velho or 0) > 0, "peitos verdes 41-45 ficam de fora") for _, x in ipairs(Scan.Rows("achados")) do ok(x.id ~= 9801, "e nao sao recomendados") end
    Scan.ListAdd(T.items[9801].link) press(panel, "Minha lista  1") list = listWith(panel, "max") row = rows(list)[1] ok(cell(row, "name"):find("preço velho", 1, true) and cell(row, "name"):find("poucos leilões", 1, true), "marcado: " .. cell(row, "name")) eq(row.item.maxPay, nil, "sem compre ate") hover(row) ok(tipHas("preço de material velho: clique em Ler preços"), "e o motivo")
    Scan.ListClear() NS.DB().ah.view = "achados" for _, e in pairs(NS.DB().prices.seen["Forever-Horde"]) do e[2] = NS.Now() - 80 * 3600 end T.advance(6) NS.Emit("PRECOS") T.advance(1) Tab.Refresh() T.advance(5) tick()
    ok(shows(panel, "são velhos ou de poucos leilões"), "nenhum preco serve: diz") ok(button(panel, "Ler preços dos materiais"), "e oferece ler") noLayoutProblem(panel, "precos velhos")
    for id, price in pairs(PRICES) do NS.Prices.Record(id, price, 200) end T.advance(1) tick() T.noErrors("precos duvidosos")

    -- pior caso de letra, em todas as vistas
    for _, v in ipairs({ { "en", "noite", 1.6 }, { "pt", "livro", 1.6 }, { "en", "livro", 0.7 } }) do
        look(v[1], v[2], v[3])
        for _, view in ipairs({ "achados", "lista", "candidatos", "comprados" }) do
            NS.DB().ah.view = view Tab.Refresh() tick() noLayoutProblem(panel, view .. " " .. v[1] .. " " .. v[3])
        end
        press(panel, v[1] == "en" and "Filters" or "Filtros") noLayoutProblem(panel, "filtros " .. v[1] .. " " .. v[3]) press(panel, v[1] == "en" and "Filters" or "Filtros")
    end
    look("pt", "livro", 1)
    -- fechou a AH: o relogio da cotacao para, nada roda escondido
    closeAH() T.advance(3) eq(Tab.IsShown(), false, "fechada") NS.Emit("SCAN") T.advance(1) T.noErrors("fechar")
end

do  -- banco estragado e motor devolvendo nil
    start({ bags = fullBags, db = { ah = { view = 7, sortKey = {}, sortDesc = "x", minProfit = "x", list = 3, bought = "x", tab = "sim", budget = {} } } })
    openAH() eq(NS.UI.AHTab.Open(), true, "abre com banco estragado") tick() local panel = NS.UI.AHTab.frame
    for _, view in ipairs({ "Minha lista  0", "Candidatos  0", "Comprados  0", "Achados  0", "Filtros" }) do press(panel, view) end
    T.noErrors("AH com banco estragado") press(panel, "Filtros")
    local S = NS.Scan local rowsFn, queue = S.Rows, NS.Queue.Count
    S.Rows = function() end NS.Queue.Count = function() end NS.UI.AHTab.Refresh() ok(shows(panel, "Procurar tudo"), "motor sem linhas: vazio com botao") S.Rows, NS.Queue.Count = rowsFn, queue T.noErrors("motor vazio")
    -- painel que nao monta nao derruba a AH nem tenta de novo
    start({ bags = fullBags }) local real = Kit.Panel Kit.Panel = function() error("sem painel") end
    openAH() eq(#T.errors, 1, "um erro") closeAH() openAH() eq(#T.errors, 1, "nao insiste") eq(NS.UI.AHTab.Open(), false, "nao abre") Kit.Panel = real T.errors = {}
end

T.done("telas de desencantar")
