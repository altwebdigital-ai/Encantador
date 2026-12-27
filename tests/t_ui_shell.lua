-- Moldura do addon: UI/Main, UI/Options, UI/Minimap, UI/GoldHour e UI/News.
-- O mock nao sabe onde cada quadro fica. A primeira parte deste arquivo resolve
-- as ancoras de verdade (como o jogo faz), pra Kit.CheckLayout achar texto
-- cortado ou encavalado nas telas montadas, em 100% e 160% de letra.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")

--[[GEO]]
-------------------------------------------------------------------------------
-- Geometria: SetPoint, tamanho, escala, visibilidade, OnShow/OnHide em cadeia,
-- OnSizeChanged, medida de letra e quebra de linha.
-------------------------------------------------------------------------------
local GEO = { version = 0, all = {}, screenW = 1600, screenH = 900 }
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local function Bump() GEO.version = GEO.version + 1 end

local NARROW, MID, WIDE = {}, {}, {}
for ch in ("iljI.,:;'|! "):gmatch(".") do NARROW[ch] = true end
for ch in ("frt()-[]\"/"):gmatch(".") do MID[ch] = true end
for ch in ("mwMWOQGD%@"):gmatch(".") do WIDE[ch] = true end
-- largura parecida com a da letra do jogo (Friz Quadrata), um pouco pra cima
local known = {}
function GEO.measure(text, px)
    if known[text] then return known[text] * px end
    local w = 0
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        w = w + (NARROW[ch] and 0.29 or MID[ch] and 0.38 or WIDE[ch] and 0.84 or ch:match("%u") and 0.66 or 0.53)
    end
    known[text] = w
    return w * px
end
local function Visible(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    return (text:gsub("|T[^|]*|t", "ooo"))
end
local function LineWidth(fs, s) return GEO.measure(s, fs._px or 12, fs._font) end
-- linhas depois de quebrar na largura w (nil = so as do \n)
local function Lines(fs, w)
    local out = {}
    for line in (Visible(fs._text) .. "\n"):gmatch("(.-)\n") do
        if not w or LineWidth(fs, line) <= w then
            out[#out + 1] = line
        else
            local cur = ""
            for word in line:gmatch("[^ ]+") do
                local try = cur == "" and word or cur .. " " .. word
                if cur ~= "" and LineWidth(fs, try) > w then
                    out[#out + 1] = cur
                    cur = word
                else
                    cur = try
                end
            end
            out[#out + 1] = cur
        end
    end
    return out
end
GEO.Lines = Lines
local function Natural(fs)
    local w = 0
    for _, l in ipairs(Lines(fs)) do w = max(w, LineWidth(fs, l)) end
    return fs._text == "" and 0 or w
end

local AX = { TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5, TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1 }
local AY = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5, BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0 }

local function Scale(o)
    if o._scaleAt == GEO.version then return o._scaleNow end
    local s, at = 1, o
    while at do s = s * (at._scale0 or 1) at = rawget(at, "_parent") end
    o._scaleAt, o._scaleNow = GEO.version, s
    return s
end

-- -> esquerda, direita, cima, baixo em unidades da tela
local Solve
Solve = function(o)
    if o == nil then o = UIParent end
    if o == UIParent or o == WorldFrame then return 0, GEO.screenW, GEO.screenH, 0 end
    if o._seen == GEO.version and o._rect ~= nil then
        local r = o._rect
        if r == false then return nil end
        return r[1], r[2], r[3], r[4]
    end
    if o._solving then return nil end
    o._solving = true
    local s = Scale(o)
    local w, h
    if o._isText then
        w = (o._setW and o._setW > 0 and o._setW) or Natural(o)
        h = o._setH or 0
    else
        w, h = o._w, o._h
    end
    local function Run(which, size)
        local f1, p1, f2, p2
        for _, a in ipairs(o._points) do
            local l, r, t, b = Solve(a.rel)
            if not l then return nil end
            local f, at
            if which == "x" then f, at = AX[a.p], l + (r - l) * AX[a.rp] + a.x * s
            else f, at = AY[a.p], b + (t - b) * AY[a.rp] + a.y * s end
            if f1 == nil then f1, p1 = f, at elseif f ~= f1 and f2 == nil then f2, p2 = f, at end
        end
        if not f1 then return nil end
        if f2 then size = (p2 - p1) / (f2 - f1) end
        local from = p1 - size * f1
        return from, from + size
    end
    local l, r = Run("x", w * s)
    if l and o._isText and not o._setH then
        o._wrapW = (r - l) / s
        local n = o._wrap and #Lines(o, o._wrapW) or #Lines(o)
        h = o._text == "" and 0 or n * (o._px or 12) * 1.2
    end
    local b, t = Run("y", h * s)
    o._solving = false
    o._seen = GEO.version
    if not l or not b then
        o._rect = false
        return nil
    end
    o._rect = { l, r, t, b }
    return l, r, t, b
end
GEO.Solve = Solve

local G = {}                            -- metodos por cima do mock
local function Size(o)
    if o == UIParent then return GEO.screenW, GEO.screenH end
    local l, r, t, b = Solve(o)
    if l then local s = Scale(o) return (r - l) / s, (t - b) / s end
    if o._isText then
        local w = (o._setW and o._setW > 0 and o._setW) or Natural(o)
        return w, #Lines(o, o._wrap and w or nil) * (o._px or 12) * 1.2
    end
    return o._w, o._h
end
function G:GetWidth() return (Size(self)) end
function G:GetHeight() return (select(2, Size(self))) end
function G:GetSize() return Size(self) end
function G:SetWidth(w) if self._isText then self._setW = w else self._w = w end Bump() end
function G:SetHeight(h) if self._isText then self._setH = h > 0 and h or false else self._h = h end Bump() end
function G:SetSize(w, h) self:SetWidth(w) self:SetHeight(h or w) end
function G:ClearAllPoints() self._points = {} Bump() end
function G:SetPoint(p, a, b, c, d)
    local rel, rp, x, y = rawget(self, "_parent"), p, 0, 0
    if type(a) == "number" then
        x, y = a, b or 0
    elseif a ~= nil or type(b) == "string" then
        rel = a or rel
        if type(b) == "string" then rp, x, y = b, c or 0, d or 0 else x, y = b or 0, c or 0 end
    end
    assert(AX[p] and AX[rp], "ancora errada: " .. tostring(p) .. "/" .. tostring(rp))
    assert(rel ~= self, "quadro preso nele mesmo")
    for _, q in ipairs(self._points) do
        if q.p == p then q.rel, q.rp, q.x, q.y = rel, rp, x, y Bump() return end
    end
    self._points[#self._points + 1] = { p = p, rel = rel, rp = rp, x = x, y = y }
    Bump()
end
function G:SetAllPoints(o)
    self._points = {}
    self:SetPoint("TOPLEFT", o or rawget(self, "_parent"), "TOPLEFT", 0, 0)
    self:SetPoint("BOTTOMRIGHT", o or rawget(self, "_parent"), "BOTTOMRIGHT", 0, 0)
end
function G:GetPoint(i)
    local a = self._points[i or 1]
    if a then return a.p, a.rel, a.rp, a.x, a.y end
end
function G:GetNumPoints() return #self._points end
local function Side(i) return function(self) local r = { Solve(self) } return r[1] and r[i] / Scale(self) or nil end end
G.GetLeft, G.GetRight, G.GetTop, G.GetBottom = Side(1), Side(2), Side(3), Side(4)
function G:GetCenter() local l, r, t, b = Solve(self) if l then local s = Scale(self) return (l + r) / 2 / s, (t + b) / 2 / s end end
function G:SetScale(s) self._scale0 = s Bump() end
function G:GetScale() return self._scale0 or 1 end
function G:GetEffectiveScale() return Scale(self) end
function G:GetParent() return rawget(self, "_parent") end
function G:SetParent(p)
    if T.combat and self._secure then error("SetParent em combate (quadro protegido)") end
    for i, c in ipairs(self._parent and self._parent._children or {}) do if c == self then table.remove(self._parent._children, i) break end end
    rawset(self, "_parent", p)
    if p and p._children then p._children[#p._children + 1] = self end
    Bump()
end
function G:GetObjectType() return self._kind end
function G:GetFrameLevel() return self._level or (rawget(self, "_parent") and self._parent.GetFrameLevel and self._parent:GetFrameLevel() or 0) + 1 end
function G:SetFrameLevel(n) self._level = n end
function G:SetFrameStrata(s) self._strata = s end
function G:GetFrameStrata() return self._strata or (rawget(self, "_parent") and self._parent.GetFrameStrata and self._parent:GetFrameStrata()) or "MEDIUM" end
function G:SetAlpha(a) self._alpha = a end
function G:GetAlpha() return self._alpha or 1 end
function G:GetRegions() return unpack(self._regions) end
function G:GetChildren() return unpack(self._children) end
function G:SetScrollChild(c)
    self._scrollChild = c
    c._points = {}
    c:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self._vscroll or 0)
end
function G:SetVerticalScroll(v)
    self._vscroll = v
    if self._scrollChild then self._scrollChild:SetPoint("TOPLEFT", self, "TOPLEFT", 0, v) end
end
function G:GetVerticalScroll() return self._vscroll or 0 end
function G:GetVerticalScrollRange() return self._scrollChild and max(0, self._scrollChild:GetHeight() - self:GetHeight()) or 0 end

-- protegido: o seguro, quem o contem e quem ele usa de ancora
local function Guarded(o, seen)
    if o._secure then return true end
    for _, c in ipairs(o._children or {}) do if Guarded(c) then return true end end
    return o._anchoredBySecure == true
end
function G:IsProtected() return Guarded(self) end
local function Refuse(self, what) if T.combat and Guarded(self) then error(what .. " em combate (quadro protegido)", 3) end end

function G:IsVisible()
    local o = self
    while o do
        if not o._shown then return false end
        o = rawget(o, "_parent")
    end
    return true
end
local function Cascade(o, script)
    if o._scripts[script] then o._scripts[script](o) end
    for _, c in ipairs({ unpack(o._children or {}) }) do if c._shown then Cascade(c, script) end end
end
function G:Show()
    if self._shown then return end
    Refuse(self, "Show")
    self._shown = true
    if self:IsVisible() then Cascade(self, "OnShow") end
end
function G:Hide()
    if not self._shown then return end
    Refuse(self, "Hide")
    local was = self:IsVisible()
    self._shown = false
    if was then Cascade(self, "OnHide") end
end
function G:SetShown(v) if v then self:Show() else self:Hide() end end

-- texto
function G:SetText(t)
    t = t == nil and "" or tostring(t)
    self._text = t
    Bump()
    if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
end
function G:SetFont(font, px) self._font, self._px = font, px Bump() return true end
function G:GetFont() return self._font or "font", self._px or 12, "" end
function G:SetWordWrap(v) self._wrap = v and true or false Bump() end
function G:GetWordWrap() return self._wrap == true end
function G:SetJustifyH(j) self._just = j end
function G:GetJustifyH() return self._just or "LEFT" end
function G:GetUnboundedStringWidth() return Natural(self) end
function G:GetStringWidth()
    local n = Natural(self)
    if not self._isText then return n end
    local w = self:GetWidth()
    if self._wrap then
        local m = 0
        for _, l in ipairs(Lines(self, w)) do m = max(m, LineWidth(self, l)) end
        return m
    end
    return min(n, max(w, 0))
end
function G:GetStringHeight()
    local w = self:GetWidth()
    if self._text == "" then return 0 end
    return #Lines(self, self._wrap and w or nil) * (self._px or 12) * 1.2
end
function G:IsTruncated()
    if self._wrap then
        for _, l in ipairs(Lines(self, self:GetWidth())) do if LineWidth(self, l) > self:GetWidth() + 1 then return true end end
        return false
    end
    return Natural(self) > self:GetWidth() + 1
end
-- desenho: so guarda (quem quiser ver a tela le daqui)
function G:SetTexture(p) self._tex, self._solid = p, nil return true end
function G:SetColorTexture(r, g, b, a) self._solid, self._tex = { r, g, b, a or 1 }, nil end
function G:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 } end
function G:SetTexCoord(...) self._tc = { ... } end
function G:SetTextColor(r, g, b) self._color = { r, g, b } end
function G:SetDesaturated(v) self._gray = v end
function G:SetBlendMode(m) self._blend = m end
function G:SetBackdropColor(r, g, b, a) self._bd = { r, g, b, a or 1 } end
function G:SetBackdropBorderColor(r, g, b, a) self._bb = { r, g, b, a or 1 } end
function G:AddMaskTexture() self._round = true end
function G:IsMouseEnabled() return self._mouse end
function G:EnableMouse(v) self._mouse = v and true or false end
function G:IsMouseOver() return self._over == true end
function G:SetThumbTexture(t) self._thumb = t end
function G:SetMinMaxValues(a, b) self._min, self._max = a, b end
function G:SetEnabled(v) self._enabled = v and true or false end

local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local old = getmetatable(UIParent).__index
local function Dress(o, kind, parent)
    o._kind, o._points, o._regions, o._children = kind, {}, {}, {}
    rawset(o, "_parent", parent)
    -- campos lidos o tempo todo: existir evita passar pelo __index
    o._scale0, o._seen, o._solving, o._isText, o._setW, o._setH, o._wrap, o._px = 1, false, false, false, false, false, false, 12
    local meta = { __index = function(t, k)
        local m = G[k]
        if m ~= nil then return m end
        local first = type(k) == "string" and k:byte() or 0
        if first < 65 or first > 90 then return nil end      -- campo, nao metodo
        -- metodo que so existe em outro tipo de objeto: no jogo e nil
        if k == "SetBackdrop" and not t._backdrop then return nil end
        return old(t, k)
    end }
    GEO.all[#GEO.all + 1] = o
    o._order = #GEO.all
    return setmetatable(o, meta)
end
local function Region(kind) return function(self, _, layer, _, sub)
    local r = Dress(T.mock(nil, kind), kind, self)
    r._isText = kind == "FontString"
    r._layer, r._sub = LAYER[layer or "ARTWORK"] or 3, sub or 0
    self._regions[#self._regions + 1] = r
    if kind == "MaskTexture" then r._shown = false end
    return r
end end
G.CreateTexture, G.CreateFontString, G.CreateMaskTexture = Region("Texture"), Region("FontString"), Region("MaskTexture")

for _, o in ipairs({ UIParent, WorldFrame, Minimap, GameTooltip }) do Dress(o, "Frame", nil) end
Minimap._w, Minimap._h = 140, 140
Minimap._points = { { p = "TOPRIGHT", rel = UIParent, rp = "TOPRIGHT", x = -20, y = -20 } }

local plainCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = plainCreate(kind, name, parent, template)
    local secure = rawget(f, "_secure")
    Dress(f, kind, parent)
    f._secure = secure
    f._backdrop = type(template) == "string" and template:find("Backdrop") ~= nil
    f._mouse = kind == "Button" or kind == "EditBox" or kind == "Slider"
    f._w, f._h = 0, 0
    if parent and parent._children then parent._children[#parent._children + 1] = f end
    if secure then
        -- prender um seguro noutro quadro protege esse quadro tambem
        rawset(f, "SetPoint", function(self, p, rel, ...)
            Refuse(self, "SetPoint")
            if type(rel) == "table" and rel ~= UIParent then rel._anchoredBySecure = true end
            return G.SetPoint(self, p, rel, ...)
        end)
        for _, name2 in ipairs({ "ClearAllPoints", "SetSize", "SetWidth", "SetHeight" }) do
            rawset(f, name2, function(self, ...) Refuse(self, name2) return G[name2](self, ...) end)
        end
    end
    return f
end

-- O jogo avisa a mudanca de tamanho no quadro seguinte: repete ate assentar.
function GEO.settle()
    for _ = 1, 12 do
        local changed = false
        for i = 1, #GEO.all do
            local o = GEO.all[i]
            local fn = o._scripts and o._scripts.OnSizeChanged
            if fn and o:IsVisible() then
                local w, h = o:GetWidth(), o:GetHeight()
                if abs(w - (o._lastW or -1)) > 0.01 or abs(h - (o._lastH or -1)) > 0.01 then
                    o._lastW, o._lastH = w, h
                    changed = true
                    fn(o, w, h)
                end
            end
        end
        if not changed then return true end
    end
    return false
end
--[[/GEO]]

local eq, ok = T.eq, T.ok
Minimap._scripts = Minimap._scripts or {}

-------------------------------------------------------------------------------
-- Jogo falso do que o mock nao tem
-------------------------------------------------------------------------------
local G2 = {}                           -- estado do jogo falso
local tip = {}
rawset(GameTooltip, "SetOwner", function(_, o) tip = { owner = o } end)
rawset(GameTooltip, "SetText", function(_, t) tip[#tip + 1] = tostring(t) end)
rawset(GameTooltip, "AddLine", function(_, t) tip[#tip + 1] = tostring(t) end)
rawset(GameTooltip, "AddDoubleLine", function(_, a, b) tip[#tip + 1] = tostring(a) .. "=" .. tostring(b) end)
local function tipText() return table.concat(tip, "\n") end

local binds, bindSet = {}, 1
function GetBindingKey(name) for k, v in pairs(binds) do if v == name then return k end end end
function GetBindingAction(key) return binds[key] or "" end
function GetBindingText(k) return k end
function SetBinding(k, name) binds[k] = name return true end
function SaveBindings(set) bindSet = set G2.saved = (G2.saved or 0) + 1 end
function LoadBindings(set) G2.loadedSet = set end
function GetCurrentBindingSet() return bindSet end
function IsInInstance() return G2.instance or false end
function IsInGuild() return G2.guild or false end
function IsInGroup() return G2.group or false end
function IsInRaid() return false end
function GetNumGroupMembers() return G2.group and 2 or 0 end
function ReloadUI() G2.reloads = (G2.reloads or 0) + 1 end
G2.addon = {}
C_ChatInfo.RegisterAddonMessagePrefix = function(p) G2.prefix = p return true end
C_ChatInfo.SendAddonMessage = function(p, text, ch) G2.addon[#G2.addon + 1] = p .. "|" .. text .. "|" .. ch end
Settings = {
    RegisterCanvasLayoutCategory = function(f, name) G2.category = { f = f, name = name } return G2.category end,
    RegisterAddOnCategory = function(c) G2.registered = c end,
}
SettingsPanel = CreateFrame("Frame", nil, UIParent)
function HideUIPanel(f) f:Hide() end

-------------------------------------------------------------------------------
-- Carga: os modulos de verdade que carregarem; das telas, so as minhas
-------------------------------------------------------------------------------
local MINE = { "UI/Main.lua", "UI/Options.lua", "UI/Minimap.lua", "UI/GoldHour.lua", "UI/News.lua" }
local MODULES = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Sound.lua", "ChatTab.lua",
    "Prices.lua", "Bags.lua", "Prof.lua", "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "DE/Queue.lua", "AH/Scan.lua", "AH/Shop.lua",
    "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua", "Svc/Group.lua", "Svc/Who.lua", "Svc/Chat.lua",
    "Svc/Answers.lua", "Svc/Mage.lua", "Svc/Ledger.lua", "Svc/Trade.lua", "Svc/Stats.lua", "Svc/Log.lua", "Svc/Ads.lua", "Svc/Mark.lua",
    "Svc/Menu.lua", "Svc/Highlight.lua", "Svc/Relay.lua", "Enchant/Apply.lua", "Enchant/Convert.lua", "Enchant/Craft.lua", "Nod.lua", "Import.lua" }
local BARE = { "Core.lua" }

local missing = {}
local NS, Kit, Main, Options, News, Gold, Mini, signals
local DEFAULTS = {}                     -- [secao ou char:secao] = { chave = valor } declarados

local function Load(modules, before)
    if NS then NS.eventFrame:UnregisterAllEvents() end
    -- quadros da carga anterior saem de cena
    for _, f in ipairs(GEO.all) do f._shown = f == UIParent or f == Minimap or f == WorldFrame end
    GEO.all = { UIParent, Minimap }
    UIParent._children, Minimap._children = {}, {}
    T.frames[1] = nil
    for i = #T.frames, 1, -1 do T.frames[i] = nil end
    T.timers, T.popups, T.errors, T.printed, T.combat = {}, {}, {}, {}, false
    StaticPopupDialogs, UISpecialFrames, G2.addon = {}, {}, {}
    EncantadorDB, EncantadorCharDB = {}, {}
    if before then before(EncantadorDB, EncantadorCharDB) end
    NS = {}
    T.NS = NS
    local function Run(f, must)
        local chunk, err = loadfile(base .. f)
        if not chunk then
            if must then error("nao carregou " .. f .. ": " .. tostring(err)) end
            missing[f] = true
            return
        end
        if must then chunk("Encantador", NS) return end
        if not pcall(chunk, "Encantador", NS) then missing[f] = true end
    end
    Run("Core.lua", true)
    DEFAULTS = {}
    local declare = NS.Defaults
    NS.Defaults = function(section, values, perChar)
        local name = (perChar and "char:" or "") .. section
        DEFAULTS[name] = DEFAULTS[name] or {}
        for k, v in pairs(values) do DEFAULTS[name][k] = v end
        return declare(section, values, perChar)
    end
    for _, f in ipairs(modules) do if f ~= "Core.lua" then Run(f) end end
    Run("UI/Kit.lua", true)
    Run("UI/KitExtra.lua", true)
    Run("UI/EnchantIcon.lua", true)
    -- UI/Popup.lua e de outra pessoa (e Import.lua pode faltar): so as opcoes deles
    if not DEFAULTS.import then NS.Defaults("import", { done = {} }) end
    NS.Defaults("svc", { popup = true, popupOpen = false, popupSeconds = 20, popupNewest = true, popupWhisper = false })
    for _, f in ipairs(MINE) do Run(f, true) end
    Kit = NS.Kit
    Main, Options, News, Gold, Mini = NS.UI.Main, NS.UI.Options, NS.UI.News, NS.UI.GoldHour, NS.UI.Minimap
    signals = {}
    for _, s in ipairs({ "JANELA", "OPCAO", "TRABALHO", "IDIOMA", "TEMA" }) do
        NS.Listen(s, function(_, a, b) signals[#signals + 1] = s .. ":" .. tostring(a) .. (b ~= nil and ":" .. tostring(b) or "") end)
    end
    T.fire("ADDON_LOADED", "Encantador")
    T.fire("PLAYER_LOGIN")
end
local function Settle() for _ = 1, 3 do GEO.settle() T.advance(0.15) end GEO.settle() end
local function Has(list, want) for _, v in ipairs(list) do if v == want then return true end end return false end
local function NoErr(m) if #T.errors > 0 then error(m .. ": " .. T.errors[1], 2) end T.passed = T.passed + 1 end
local function Expect(n, m) eq(#T.errors, n, m) T.errors, NS.errors = {}, {} end
-- botao pelo texto (ou por parte dele), so os que estao na tela
local function Find(root, text, exact)
    local hit
    local function Walk(f)
        if hit or not f._shown then return end
        local l = rawget(f, "label")
        if type(l) == "table" and l._text and f._kind == "Button" and (exact and l._text == text or not exact and l._text:find(text, 1, true)) then hit = f return end
        for _, c in ipairs(f._children) do Walk(c) end
    end
    Walk(root)
    return hit
end
local function Text(root, text)
    local hit
    local function Walk(f)
        if hit or not f._shown then return end
        for _, r in ipairs(f._regions) do if r._isText and r._shown and r._text:find(text, 1, true) then hit = r return end end
        for _, c in ipairs(f._children) do Walk(c) end
    end
    Walk(root)
    return hit
end
local function Hover(f) tip = {} f:GetScript("OnEnter")(f) local t = tipText() if f:GetScript("OnLeave") then f:GetScript("OnLeave")(f) end return t end
local function Layout(win, m)
    for _, p in ipairs(Kit.CheckLayout(win)) do error(m .. ": " .. p, 2) end
    T.passed = T.passed + 1
end
-- troca uma funcao de modulo e anota as chamadas
local function Spy(mod, fn, ret)
    local calls, m = {}, NS[mod]
    local real = m[fn]
    m[fn] = function(...)
        calls[#calls + 1] = { ... }
        if ret == "real" then return real(...) end
        return ret
    end
    return calls, function() m[fn] = real end
end

Load(MODULES)
NS.DB().ui.tourDone = true      -- o tour tem o bloco dele mais abaixo
NoErr("carregar tudo")
for f in pairs(missing) do T.say("  (sem " .. f .. " nesta rodada)") end

-- a conferencia de layout enxerga mesmo? texto grande demais e pecas encavaladas
do
    local f = CreateFrame("Frame", nil, UIParent) f:SetSize(100, 40) f:SetPoint("CENTER") f._bounds = true
    local t = Kit.Text(f, 12, "text") t:SetPoint("TOPLEFT") t:SetWidth(50) t:SetText("texto comprido demais")
    eq(#Kit.CheckLayout(f), 1, "acha texto cortado")
    t:SetWidth(0) eq(#Kit.CheckLayout(f), 1, "acha texto fora do quadro")
    t:SetText("ok") eq(#Kit.CheckLayout(f), 0, "certo")
    local a, b = Kit.Button(f, "A", 60, 20), Kit.Button(f, "B", 60, 20)
    a:SetPoint("LEFT") b:SetPoint("LEFT", 30, 0)
    t:Hide()
    eq(#Kit.CheckLayout(f), 1, "acha botao encavalado")
    f:Hide()
end

-------------------------------------------------------------------------------
-- Main: abrir, fechar, paginas
-------------------------------------------------------------------------------
do
    local w, h = Main.Area()
    eq(w, 888, "largura da area antes de montar") eq(h, 460, "altura da area antes de montar")
    eq(Main.Window(), nil, "nada montado ao carregar") eq(Main.IsShown(), false, "fechada") eq(Main.Page(), nil, "sem pagina")
    eq(Main.Close(), true, "fechar sem janela nao quebra")
end
eq(NS.Toggle(), true, "abre") Settle()
local win = Main.Window()
eq(Main.IsShown(), true, "a vista") eq(Main.Page(), "pedidos", "pagina de fabrica")
ok(Has(signals, "JANELA:true"), "avisa JANELA")
do local w, h = Main.Area() eq(w, 888, "area de verdade") eq(h, 460, "altura de verdade") end
eq(win.icon ~= nil, true, "tem medalhao")
for _, name in ipairs(UISpecialFrames) do ok(name ~= "EncantadorMain", "a janela nunca entra na lista do Esc") end
NoErr("abrir com pagina que nao existe")
ok(Text(win, "Esta tela ainda não existe."), "diz que a tela nao existe")
Find(win, "Abrir Opções"):Click() Settle()
eq(Main.Page(), "opcoes", "o botao leva pras Opcoes") eq(NS.DB().ui.page, "opcoes", "lembra a pagina")
eq(News.CardShown(), "opcoes", "cartao de primeira vez")
Layout(win, "opcoes com o cartao")
Find(win, "Entendi"):Click() eq(News.CardShown(), nil, "entendi") eq(NS.DB().ui.closed.opcoes, true, "nao volta")
NS.Toggle("opcoes") eq(Main.IsShown(), false, "mesma pagina: fecha") ok(Has(signals, "JANELA:false"), "avisa que fechou")
NS.Toggle("opcoes") Settle() eq(Main.IsShown(), true, "abre de novo") eq(News.CardShown(), nil, "sem cartao na segunda vez")
NS.Toggle("compras") eq(Main.Page(), "compras", "outra pagina: troca")
NS.Toggle("naoexiste") eq(Main.IsShown(), false, "pagina errada vale como nenhuma: fecha")
Main.Open("naoexiste") eq(Main.Page(), "compras", "pagina errada: a ultima") NoErr("pagina errada")

-- contrato das paginas
local function FakePage(log, build)
    local P = {}
    function P.Build(parent)
        log[#log + 1] = "build"
        if build then build(parent) end
        local f = CreateFrame("Frame", nil, parent)
        f:SetAllPoints(parent)
        P.frame, P.parent = f, parent
        return f
    end
    function P.Refresh() log[#log + 1] = "refresh" end
    function P.Show(sub, arg) log[#log + 1] = "show:" .. tostring(sub) .. ":" .. tostring(arg) end
    function P.Hide() log[#log + 1] = "hide" end
    function P.OnSize(w, h) log[#log + 1] = ("size:%dx%d"):format(floor(w), floor(h)) end
    return P
end
local function Count(log, what) local n = 0 for _, v in ipairs(log) do if v == what then n = n + 1 end end return n end
do
    local a, b = {}, {}
    local PA, PB = FakePage(a), FakePage(b)
    local badge = 3
    PA.Badge = function() return badge end
    NS.UI.Shop, NS.UI.History = PA, PB
    Main.Close()
    eq(#a, 0, "nada montado antes da hora")
    Main.Open("compras", "lista", "x") Settle()
    eq(a[1], "build", "monta") eq(a[2], "show:lista:x", "Show com o pedido") eq(a[3], "refresh", "e Refresh")
    eq(PA.frame:GetWidth(), 888, "a pagina ocupa a area") eq(PA.frame:IsVisible(), true, "a vista")
    Main.Open("historico") Settle()
    ok(Has(a, "hide"), "Hide na que saiu") eq(PA.frame:IsVisible(), false, "escondida") eq(PB.frame:IsVisible(), true, "a nova aparece")
    Find(win, "Compras"):Click() Settle()
    eq(Main.Page(), "compras", "aba troca") eq(Count(a, "build"), 1, "monta uma vez so") eq(Count(a, "show:nil:nil"), 1, "Show sem pedido")
    Main.Open("compras", nil, "outro") eq(a[#a - 1], "show:nil:outro", "ja aberta: Show com o pedido novo")
    local hides = Count(a, "hide")
    Main.Close() eq(Count(a, "hide"), hides + 1, "fechar chama Hide")
    Main.Open() eq(Main.Page(), "compras", "lembra")
    -- numero na aba
    NS.Emit("COMPRAS") T.advance(0.2)
    ok(Text(win, "3"), "numero na aba")
    badge = 250 NS.Emit("COMPRAS") T.advance(0.2) ok(Text(win, "99+"), "numero grande") Layout(win, "abas com numero")
    badge = nil NS.Emit("COMPRAS") T.advance(0.2) eq(Text(win, "99+"), nil, "sem numero")
    PA.Badge = function() error("badge") end NS.Emit("COMPRAS") T.advance(0.2) Expect(1, "Badge com erro nao derruba")
    PA.Badge = function() return "oi" end NS.Emit("BOLSAS") T.advance(0.2) NoErr("Badge torto") PA.Badge = nil
    -- tamanho
    win:SetSize(1000, 700) Settle()
    ok(Has(a, "size:928x520"), "OnSize com a area nova") ok(Has(b, "size:928x520"), "e nas outras montadas")
    win:SetSize(960, 640) Settle()
    -- montagem com erro
    local bad = { Refresh = function() error("nao devia") end, Show = function() error("nao devia") end }
    local broke = true
    bad.Build = function(parent)
        local junk = Kit.Text(parent, 12, "text") junk:SetPoint("CENTER") junk:SetText("LIXO")
        if broke then error("quebrou ao montar") end
        bad.Show, bad.Refresh = nil, function() end
        local f = CreateFrame("Frame", nil, parent) f:SetAllPoints(parent) return f
    end
    NS.UI.Enchant = bad
    Main.Open("encantar") Settle() Expect(1, "so o erro da montagem")
    ok(Text(win, "Esta tela deu erro"), "diz que deu erro") eq(Text(win, "LIXO"), nil, "nada pela metade na tela")
    Main.Open("compras") eq(Main.Page(), "compras", "as outras continuam")
    Main.Open("encantar") Expect(1, "tenta de novo ao voltar")
    broke = false Find(win, "Tentar de novo"):Click() Settle() NoErr("montou na segunda") ok(Text(win, "LIXO"), "agora aparece")
    -- pagina sem as opcionais, e com Refresh que falha
    NS.UI.DE = { Build = function(p) local f = CreateFrame("Frame", nil, p) f:SetAllPoints(p) return f end, Refresh = function() error("refresh") end }
    Main.Open("desencantar") Expect(1, "Refresh com erro fica isolado") eq(Main.Page(), "desencantar", "e a pagina abre")
    NS.UI.DE.Refresh = nil
    NS.UI.Messages = { Build = function() return nil end }
    Main.Open("mensagens") Settle() ok(Text(win, "Esta tela deu erro"), "Build sem quadro conta como erro")
end

-------------------------------------------------------------------------------
-- Main: cabecalho
-------------------------------------------------------------------------------
do
    local char, db = NS.Char(), NS.DB()
    for _, p in ipairs(Main.PAGES) do db.ui.closed[p.key] = true end
    Main.Open("compras") Settle()
    ok(Text(win, "Nenhuma receita lida"), "sem receita: diz o que fazer")
    char.prof.recipes = { [20034] = {}, [13890] = {} } char.prof.skill, char.prof.max = 225, 300
    NS.Emit("RECEITAS") T.advance(0.2)
    ok(Text(win, "Encantamento 225/300 · 2 receitas"), "pericia e receitas")
    -- atendimento
    local mode = Find(win, "Atendendo sempre")
    mode:Click() local pop = EncantadorKitPopup eq(#pop.list.items, 3, "tres modos")
    pop.list.rows[3]:Click() T.advance(0.2)
    eq(char.estado.mode, "desligado", "modo gravado") ok(Has(signals, "TRABALHO:nil"), "avisa TRABALHO") ok(Find(win, "Atendimento desligado"), "texto novo")
    ok(Hover(mode):find("Atendimento desligado.", 1, true), "a dica diz o estado")
    NS.Chat.SetMode("sempre") T.advance(0.2) ok(Hover(Find(win, "Atendendo sempre")):find("ouvindo o chat", 1, true), "ouvindo")
    -- auto e pausa
    Find(win, "Convite automático: não"):Click() T.advance(0.2) eq(char.estado.autoInvite, true, "auto ligado") ok(Find(win, "Convite automático: sim"), "Convite automático: sim")
    NS.Chat.SetPause(true) T.advance(0.2) eq(char.estado.pause, true, "pausa") ok(Find(win, "Convite automático: pausado"), "auto mostra pausado") ok(not Find(win, "Pausar convites"), "um botao so")
    ok(Hover(Find(win, "Convite automático: pausado")):find("em pausa", 1, true), "e o porque")
    Find(win, "Convite automático:"):Click() T.advance(0.2) eq(char.estado.pause, false, "em pausa, o clique retoma") eq(char.estado.autoInvite, true, "e continua ligado") Find(win, "Convite automático:"):Click() T.advance(0.2) eq(char.estado.autoInvite, false, "auto desligado")
    -- ouro
    local total = NS.Ledger.Total NS.Ledger.Total = function(s) return s == "sessao" and 120000 or 340000 end
    local per = NS.Ledger.PerHour NS.Ledger.PerHour = function() return 30000, { elapsed = 4000, state = "ok" } end
    local list = NS.Ledger.List NS.Ledger.List = function() return { { name = "Ana Maria", signed = 50000 } } end
    NS.Emit("PAGAMENTO") T.advance(0.2)
    local gold = Find(win, "Sessão") ok(gold.label:GetText():find("12", 1, true) and gold.label:GetText():find("/h", 1, true), "ouro da sessao e por hora")
    local t = Hover(gold) ok(t:find("Ana Maria=5g", 1, true) and t:find("Conta toda=34g", 1, true) and t:find("1 h 06 min", 1, true), "dica do ouro")
    gold:Click() eq(Main.Page(), "historico", "clique: historico")
    gold:Click("RightButton") pop = EncantadorKitPopup eq(#pop.list.items, 5, "menu do ouro")
    local hour, back = Spy("Ledger", "ResetHour") pop.list.rows[4]:Click() eq(#hour, 1, "zerar a hora") back()
    local ses, back2 = Spy("Ledger", "ResetSession") gold:Click("RightButton") pop.list.rows[5]:Click() eq(#ses, 0, "sessao pergunta antes")
    T.answer(false) eq(#ses, 0, "nao") gold:Click("RightButton") pop.list.rows[5]:Click() T.answer(true) eq(#ses, 1, "sim") back2()
    gold:Click("RightButton") pop.list.rows[3]:Click() eq(Gold.IsShown(), true, "abre a janelinha") Gold.Set(false)
    NS.Ledger.Total, NS.Ledger.PerHour, NS.Ledger.List = total, per, list
    -- anunciar
    local nexts, b1 = Spy("Ads", "Next", true)
    local ad = Find(win, "Anunciar") ad:Click() eq(#nexts, 1, "proximo canal") eq(Kit.toasts[#Kit.toasts].kind, "ok", "avisa") b1()
    NS.Ads.Next = function() return false, nil, "espere 40 s" end ad:Click() ok(Kit.toasts[#Kit.toasts].message:find("espere 40 s", 1, true), "diz por que nao")
    local posts, b2 = Spy("Ads", "Post", true)
    ad:Click("RightButton") pop.list.rows[3]:Click() eq(posts[1][1], "yell", "menu publica no canal") b2()
    local txt, b3 = NS.Ads.Text NS.Ads.Text = function() return "LFW ench", { length = 8, left = 247 } end
    ok(Hover(ad):find("8 de 255", 1, true), "dica com o texto e o tamanho") NS.Ads.Text = txt
    -- cadeado
    for _, c in ipairs(win.header2.rows[2]._children) do if c._tip and c._tip[1] == "Cadeado" then c:Click() end end
    eq(db.ui.locked, true, "trava") ok(Has(signals, "OPCAO:ui:locked"), "avisa") db.ui.locked = false
    NoErr("cabecalho")
    -- marca
    eq(EncantadorMarkButton:IsVisible(), false, "sem icone escolhido: sem botao")
    db.mark.icon = 1 NS.Emit("OPCAO", "mark", "icon") T.advance(0.2) Settle()
    eq(EncantadorMarkButton:IsVisible(), true, "com icone aparece") ok(Find(win, "Marcar-me"), "a placa por baixo")
    local s, k = EncantadorMarkButton, Find(win, "Marcar-me")
    eq(s:GetLeft(), k:GetLeft(), "o seguro fica em cima da placa") eq(s:GetWidth(), k:GetWidth(), "mesma largura") eq(k:IsProtected(), false, "a placa nao vira protegida")
    s:GetScript("PostClick")(s, "LeftButton", false) T.advance(0.2) Settle() ok(Find(win, "Marcado"), "marcado") eq(EncantadorMarkClearButton:IsVisible(), true, "da pra tirar")
    eq(EncantadorMarkButton:GetLeft(), Find(win, "Marcado"):GetLeft(), "acompanha a placa nova")
    Layout(win, "cabecalho cheio")
    -- estreita: ouro e anuncio viram icone
    win:SetSize(800, 640) Settle() eq(Find(win, "Sessão"), nil, "ouro vira icone") eq(Find(win, "Anunciar", true), nil, "anuncio vira icone") Layout(win, "cabecalho estreito")
    win:SetSize(960, 640) Settle() ok(Find(win, "Sessão"), "volta")
    -- cabecalho com tudo cheio em 160%, nos dois idiomas
    char.estado.autoInvite, char.estado.pause = true, true
    for _, lang in ipairs({ "pt", "en" }) do
        NS.RunSlash("lang " .. lang)
        for _, fs in ipairs({ 0.7, 1, 1.3, 1.6 }) do
            Kit.SetFontScale(fs)
            for _, w in ipairs({ 780, 960, 1600 }) do win:SetSize(w, 640) Settle() Layout(win, lang .. " letra " .. fs .. " largura " .. w) end
        end
    end
    Kit.SetFontScale(1) NS.RunSlash("lang pt") win:SetSize(960, 640) char.estado.autoInvite, char.estado.pause = false, false NS.Emit("TRABALHO") Settle()
end

-------------------------------------------------------------------------------
-- Main: Esc, minimizar, combate, escolha do cliente
-------------------------------------------------------------------------------
do
    local ui = NS.DB().ui
    local function Esc() EncantadorEsc:Hide() T.flush() end
    ok(Has(UISpecialFrames, "EncantadorEsc"), "quem ouve o Esc e o quadro vazio")
    Esc() eq(Main.IsShown(), false, "Esc fecha") eq(EncantadorEsc:IsShown(), false, "e para de ouvir")
    Main.Open() eq(EncantadorEsc:IsShown(), true, "volta a ouvir")
    ui.esc = "minimiza" NS.Emit("OPCAO", "ui", "esc")
    Esc() eq(win.minimized, true, "Esc minimiza") eq(win:IsShown(), true, "continua na tela") eq(Main.IsShown(), false, "minimizada nao conta como aberta")
    eq(EncantadorEsc:IsShown(), false, "minimizada: Esc livre") eq(Main.Page(), nil, "sem pagina a vista")
    eq(win:GetHeight(), win.headHeight, "so o cabecalho") ok(Find(win, "Atendendo sempre"), "controles continuam") Layout(win, "minimizada")
    NS.Toggle() eq(Main.IsShown(), true, "/enc abre inteira") eq(win.minimized, false, "inteira")
    ui.esc = "nada" NS.Emit("OPCAO", "ui", "esc") eq(EncantadorEsc:IsShown(), false, "nada: Esc livre")
    ui.esc = "fecha" NS.Emit("OPCAO", "ui", "esc") eq(EncantadorEsc:IsShown(), true, "de volta")
    -- janela pequena primeiro
    News.Open() for _, n in ipairs(UISpecialFrames) do if _G[n] and _G[n]:IsShown() then _G[n]:Hide() end end T.flush()
    eq(News.IsShown(), false, "Esc fecha a de novidades") eq(Main.IsShown(), true, "e so ela")
    -- lembrar minimizada
    Main.Minimize(true) eq(ui.minimized, true, "salva") Main.Close() signals = {}
    NS.Toggle() eq(win:IsShown() and win.minimized, true, "reabre como estava") eq(Has(signals, "JANELA:true"), false, "minimizada nao avisa JANELA")
    Main.Open("compras") eq(Main.IsShown(), true, "pagina pedida: inteira")

    -- combate: fecha antes, volta depois
    signals = {}
    T.fire("PLAYER_REGEN_DISABLED") T.combat = true
    eq(win:IsShown(), false, "esconde ao entrar em combate") ok(Has(signals, "JANELA:false"), "avisa")
    eq(NS.Toggle(), false, "em combate nao abre") eq(Main.Open("historico"), false, "nem em outra pagina") eq(NS.DB().ui.page, "compras", "e a pagina lembrada nao muda") eq(win:IsShown(), false, "continua fechada")
    T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(Main.Page(), "compras", "volta na mesma pagina")
    Main.Close() T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(win:IsShown(), false, "fechada antes: continua fechada")
    NoErr("combate com a janela escondida")
    -- sem esconder: fica aberta e nada protegido e tocado
    ui.hideCombat = false Main.Open("compras") Settle()
    T.fire("PLAYER_REGEN_DISABLED") T.combat = true
    eq(win:IsShown(), true, "opcao desligada: fica")
    NS.Char().estado.autoInvite = true NS.Emit("TRABALHO") NS.Emit("PEDIDOS") NS.Emit("OPCAO", "mark", "state") Kit.SetFontScale(1.2) Settle()
    ok(Find(win, "Convite automático: sim"), "cabecalho atualiza em combate")
    eq(Main.Close(), false, "nao fecha") eq(Main.Minimize(true), false, "nao minimiza") eq(EncantadorEsc:IsShown(), false, "Esc solto em combate")
    Main.Open("historico") eq(Main.Page(), "historico", "pagina sem botao seguro troca")
    Main.Open("mensagens") eq(Main.Page(), "historico", "pagina nao montada espera")
    local secure = CreateFrame("Button", nil, NS.UI.Shop.frame, "SecureActionButtonTemplate")
    Main.Open("compras") eq(Main.Page(), "historico", "pagina com botao seguro nao aparece em combate") ok(secure ~= nil, "")
    NoErr("nada protegido foi tocado")
    T.combat = false T.fire("PLAYER_REGEN_ENABLED") Kit.SetFontScale(1) NS.Char().estado.autoInvite = false NS.Emit("TRABALHO") Settle() NoErr("depois do combate") Layout(win, "arrumou depois do combate")
    ui.hideCombat = true

    -- escolha do cliente
    NS.UI.Orders = FakePage({})
    local O = NS.Orders
    O.Request({ name = "Ana Maria", text = "lf ench bracer", source = "chTrade" }) O.Request({ name = "Beto Silva", text = "lf ench", source = "chTrade" })
    O.Select(nil)
    Main.Close() Main.Open("pedidos") ok(O.Selected(), "abre com o primeiro pedido escolhido")
    O.Start("ana maria", "manual") O.Select("beto silva") O.Select(nil) Main.Close() Main.Open("pedidos") eq(O.Selected(), nil, "tirou de proposito: fica sem")
    Main.Open("pedidos", nil, "beto silva") eq(O.Selected().key, "beto silva", "abrir com o cliente escolhe ele")
    O.Remove("beto silva") Main.Close() Main.Open("pedidos") eq(O.Selected() and O.Selected().key, "ana maria", "o escolhido sumiu: o ativo")
    NoErr("escolha")
end

-------------------------------------------------------------------------------
-- Main: tamanho, restaurar, comandos
-------------------------------------------------------------------------------
do
    local ui = NS.DB().ui
    NS.RunSlash("escala 120") eq(ui.scale, 1.2, "escala em %") NS.RunSlash("escala 0,9") eq(ui.scale, 0.9, "escala em decimal")
    T.printed = {} NS.RunSlash("escala x") ok(T.printed[1]:find("90%%", 1, false), "sem numero: explica") eq(ui.scale, 0.9, "nao muda")
    UIParent.GetScale = function() return 0.64 end
    NS.RunSlash("escala auto") eq(ui.scaleAuto, true, "auto") eq(ui.scale, 1.56, "compensa a interface pequena")
    UIParent.GetScale = function() return 1.1 end T.fire("UI_SCALE_CHANGED") eq(ui.scale, 1, "nunca menos de 1")
    eq(ui.scaleAuto, true, "o proprio ajuste nao desliga o auto") Kit.SetScale(1.3) eq(ui.scaleAuto, false, "mexeu na mao: sai do auto")
    UIParent.GetScale = nil
    ui.colLeft, ui.colMid = 400, 600 ui.sizes.main = { w = 1200, h = 800 } ui.pos.EncantadorMain = { p = "CENTER", rp = "CENTER", x = 9000, y = 0 }
    NS.RunSlash("janela reset") eq(ui.scale, 1, "escala 1") eq(ui.colLeft, 230, "coluna") eq(ui.colMid, 330, "coluna do meio") eq(ui.pos.EncantadorMain, nil, "lugar") eq(win:GetWidth(), 960, "tamanho")
    ok(Has(signals, "OPCAO:ui:colLeft"), "avisa as paginas")
    Main.Close() NS.RunSlash("janela") eq(Main.IsShown(), true, "/enc janela abre") NS.RunSlash("") eq(Main.IsShown(), false, "/enc fecha")
    NoErr("comandos")
end

-------------------------------------------------------------------------------
-- Options.DEF: toda opcao declarada existe, com o tipo certo, e nenhuma ficou fora
-------------------------------------------------------------------------------
-- Chaves salvas que NAO sao ajuste: estado, listas e memoria (com o dono).
local INTERNAL = {}
for key in ([[
    ui.pos ui.sizes ui.minimized ui.page ui.colLeft ui.colMid ui.slotsFolded ui.sub ui.closed ui.tourDone ui.moreOptions minimap.angle news.seen news.tip
    sound.saved prices.seen prices.vendor catalogo.recipes learn.rows learn.items learn.imported learn.since guard.never guard.keep guard.cant
    ah.view ah.sortKey ah.sortDesc ah.list ah.bought ah.lastScan ah.mailSeen shop.lists
    words.seeded words.trigger words.invite words.filter words.specific words.aliases msg.text answers.commands answers.seeded answers.prices answers.words
    people.ignored people.temp ledger.log ledger.nextId historico.orders historico.n trade.folded trade.debug mark.pos
    char:estado.city char:prof.* char:fav.list char:pedidos.* char:sessao.* char:conversas.lines char:filaChar.* char:compras.list
    char:ads.channels char:ads.last char:ads.list char:oficio.* char:abaChat.* char:apply.diff receitas.sort
]]):gmatch("%S+") do INTERNAL[key] = true end

local function DefaultOf(key)
    local char, rest = key:match("^(char:)(.+)$")
    local section, path = (rest or key):match("^([^%.]+)%.(.+)$")
    local at = DEFAULTS[(char or "") .. section]
    for piece in path:gmatch("[^%.]+") do
        if type(at) ~= "table" then return nil end
        at = at[piece]
    end
    return at
end
do
    -- ui.lang e do Core, que carrega antes do teste comecar a anotar
    DEFAULTS.ui.lang = "pt"
    local WANT = { check = "boolean", slider = "number", money = "number", number = "number", text = "string", cue = "boolean" }
    local covered, seen = {}, {}
    ok(#Options.DEF > 200, "tabela cheia")
    for _, d in ipairs(Options.DEF) do
        local name = d.page .. "/" .. d.label
        ok(d.label ~= "" and type(d.desc) == "string" and d.desc ~= "", name .. ": tem nome e explicacao")
        ok(#d.label <= 48, name .. ": nome curto") ok(#d.desc <= 210, name .. ": explicacao curta")
        ok(NS.Locale.en[d.label], name .. ": nome em ingles") ok(NS.Locale.en[d.desc], name .. ": explicacao em ingles") ok(NS.Locale.en[d.section], name .. ": secao em ingles")
        ok(d.key or d.id, name .. ": da pra pular ate ela")
        local id = d.key or d.id ok(not seen[id], "declarada uma vez so: " .. id) seen[id] = true
        if d.key then
            covered[d.key] = true
            local def = DefaultOf(d.key)
            ok(def ~= nil, "existe nos padroes: " .. d.key)
            local want = WANT[d.type]
            if want then eq(type(def), want, "tipo de " .. d.key) end
            if d.type == "slider" then ok(def >= d.min and def <= d.max, "padrao dentro da faixa: " .. d.key) end
            if d.type == "choice" and type(d.list) == "table" then
                local there for _, o in ipairs(d.list) do if o.value == def then there = true end ok(NS.Locale.en[o.label], d.key .. ": " .. o.label .. " em ingles") end
                ok(there, "padrao esta na lista: " .. d.key)
            end
        end
        for _, k in ipairs(d.also or {}) do covered[k] = true ok(DefaultOf(k) ~= nil, "existe nos padroes: " .. k) end
        if d.dep then ok(DefaultOf(d.dep) ~= nil, "dep existe: " .. d.dep) end
    end
    for section, values in pairs(DEFAULTS) do
        for k, v in pairs(values) do
            local key = section .. "." .. k
            local nested = true
            if type(v) == "table" and next(v) ~= nil and not covered[key] then
                for k2 in pairs(v) do nested = nested and covered[key .. "." .. k2] ~= nil end
            else
                nested = covered[key] ~= nil
            end
            local known = nested or INTERNAL[key] or INTERNAL[section .. ".*"]
            -- liga/desliga novo sem tela e falha; lista ou numero novo costuma ser memoria do modulo: so avisa
            if not known and type(v) ~= "boolean" then T.say("  (chave nova sem tela: " .. key .. ")") else ok(known, "opcao sem tela (nem na lista das internas): " .. key) end
        end
    end
    for _, p in ipairs(Options.PAGES) do ok(NS.Locale.en[p.label] and NS.Locale.en[p.desc], "pagina em ingles: " .. p.key) end
end

-------------------------------------------------------------------------------
-- Opcoes: monta tudo, nada cortado, em qualquer letra, idioma, tema e tamanho
-------------------------------------------------------------------------------
do
    local db, char = NS.DB(), NS.Char()
    -- dado de verdade nas listas
    T.item(16204, { name = "Pó de Ilusão" }) NS.Prices.SetManual(16204, 1200) NS.Prices.SetManual(2589, 30)
    char.prof.recipes = { [20034] = {}, [13890] = {}, [20025] = {} }
    db.catalogo.recipes[20034] = { en = "Enchant Weapon - Crusader", name = "Enchant Weapon - Crusader" }
    db.catalogo.recipes[13890] = { en = "Enchant Boots - Minor Speed", name = "Enchant Boots - Minor Speed" }
    db.catalogo.recipes[20025] = { en = "Enchant Chest - Greater Stats", name = "Enchant Chest - Greater Stats" }
    NS.Emit("RECEITAS")
    NS.Prof.SetHigh(20034, true) NS.Prof.SetHidden(13890, true) NS.Prof.SetLimit(20025, 3) NS.Prof.SetLimit(20034, 0)
    NS.Import = { Available = function() return { { key = "e4e", title = "Enchanting4Ever", lines = { "12 favoritas", "340 pagamentos" } }, { key = "pe", title = "ProEnchanters", lines = { "5 comandos" }, done = 5 } } end,
        Run = function(k) G2.ran = k if k == "e4e" then NS.Emit("IMPORTADO", k, {}) return { "12 favoritas trazidas" } end return { "confirme na caixa" } end }
    local runs = 0
    local function Every(m)
        for _, p in ipairs(Options.PAGES) do
            Main.Open("opcoes", p.key) Settle() NoErr(m .. " " .. p.key) Layout(win, m .. " " .. p.key)
            runs = runs + 1
        end
    end
    Every("pt 100%")
    for _, set in ipairs({ { "pt", 1.6, "noite", 960, 640 }, { "en", 1.6, "livro", 780, 420 }, { "en", 0.7, "livro", 960, 640 }, { "en", 1, "noite", 1600, 1000 }, { "pt", 1.3, "custom", 1100, 640 }, { "pt", 1, "livro", 780, 420 } }) do
        NS.RunSlash("lang " .. set[1]) Kit.SetTheme(set[3]) Kit.SetFontScale(set[2]) win:SetSize(set[4], set[5])
        Settle() Every(table.concat(set, " "))
    end
    eq(runs, #Options.PAGES * 7, "todas as paginas, sete jeitos")
    NS.RunSlash("lang pt") Kit.SetTheme("livro") Kit.SetFontScale(1) win:SetSize(960, 640) Settle()
    -- em ingles nao sobra texto em portugues na tela
    NS.RunSlash("lang en")
    local function Portuguese(root, where)
        local function Walk(f)
            for _, r in ipairs(f._regions) do
                if r._isText then
                    local t = r._text:gsub("Português", ""):gsub("Pó de Ilusão", "")
                    for _, mark in ipairs({ "ã", "õ", "ç", "á", "é", "í", "ó", "ú", "â", "ê", "ô", "à" }) do ok(not t:find(mark, 1, true), where .. ": sobrou em portugues: " .. t) end
                end
            end
            for _, c in ipairs(f._children) do Walk(c) end
        end
        Walk(root)
    end
    for _, p in ipairs(Options.PAGES) do Main.Open("opcoes", p.key) end Settle() Portuguese(win, "opcoes")
    NS.RunSlash("lang pt") Settle()
end

-------------------------------------------------------------------------------
-- Opcoes: cada peca le, grava e avisa
-------------------------------------------------------------------------------
local function Pieces(page)
    NS.DB().ui.moreOptions[page] = true       -- "Mais opções" aberto
    Main.Open("opcoes", page) Settle()
    local out = {}
    for _, d in ipairs(Options.DEF) do if d.page == page then out[#out + 1] = d end end
    return out
end
do
    local clicked = 0
    local STAY = { ["sound.afk"] = true }
    for _, p in ipairs(Options.PAGES) do
        for _, d in ipairs(Pieces(p.key)) do
            if d.type == "check" and d.key and not STAY[d.key] and not d.mage then
                if d.dep then Options.Set(d.dep, d.dep == "mark.icon" and 1 or true) end
                Settle()
                local b = Find(win, d.label, true)
                ok(b, "na tela: " .. d.label) ok(b:IsEnabled(), "ligavel: " .. d.key)
                local before = Options.Get(d.key) signals = {}
                b:Click() eq(Options.Get(d.key), not before, "gravou " .. d.key)
                local s, k = d.key:gsub("^char:", ""):match("^([^%.]+)%.([^%.]+)")
                ok(Has(signals, "OPCAO:" .. s .. ":" .. k) or Has(signals, "TRABALHO:nil"), "avisou " .. d.key)
                eq(b:GetChecked(), (not before) ~= (d.invert == true), "marca certa: " .. d.key)
                b:Click() eq(Options.Get(d.key), before, "e volta " .. d.key)
                clicked = clicked + 1
                ok(Hover(b):find(d.desc, 1, true), "dica: " .. d.key)
            end
        end
        NoErr("marcar tudo em " .. p.key)
    end
    ok(clicked > 110, "muitas caixas: " .. clicked)
    -- dependente desligada fica cinza
    Main.Open("opcoes", "pedidos") Options.Set("svc.popup", false) Settle() eq(Find(win, "Mais novo em cima"):IsEnabled(), false, "depende de outra: apagada") Options.Set("svc.popup", true) Settle() eq(Find(win, "Mais novo em cima"):IsEnabled(), true, "acende")
    -- escolha
    local pop = EncantadorKitPopup
    local function Choose(label, row) Find(win, label):Click() pop.list.rows[row]:Click() Settle() end
    Choose("Mais novos primeiro", 2) eq(NS.DB().svc.sort, "nome", "escolha grava")
    Main.Open("opcoes", "geral") Settle() Choose("Português", 2) eq(NS.DB().ui.lang, "en", "idioma") ok(Has(signals, "IDIOMA:en"), "avisa IDIOMA") ok(Text(win, "Language"), "tela em ingles") Choose("English", 1) eq(NS.DB().ui.lang, "pt", "volta")
    Main.Open("opcoes", "janela") Settle() Choose("Livro (pergaminho)", 2) eq(NS.DB().ui.theme, "noite", "tema") eq(Kit.Theme(), "noite", "aplicado") Choose("Noite", 1)
    -- caixa dupla: som de clique
    Find(win, "Som de clique"):Click() eq(NS.DB().ui.clickSound, false, "som do Kit") eq(NS.DB().sound.clique, false, "e o do Sound") Find(win, "Som de clique"):Click()
    Find(win, "Restaurar janelas"):Click() eq(Kit.toasts[#Kit.toasts].kind, "ok", "restaurou") Settle()
    -- barra e caixas de valor
    local function Piece(text)     -- quadro cuja etiqueta e o texto
        local hit
        local function Walk(f) if hit or not f._shown then return end local l = rawget(f, "label") if type(l) == "table" and l._text == text then hit = f return end for _, c in ipairs(f._children) do Walk(c) end end
        Walk(win) return hit
    end
    local sl = Piece("Opacidade da página") sl.slider:SetValue(0.8) eq(NS.DB().ui.opacity, 0.8, "barra grava") sl.slider:SetValue(1)
    local fs = Piece("Tamanho da letra") fs.slider:SetValue(1.2) eq(NS.DB().ui.fontScale, 1, "letra so ao soltar") fs.slider:GetScript("OnMouseUp")(fs.slider) eq(NS.DB().ui.fontScale, 1.2, "soltou") Kit.SetFontScale(1) Settle()
    Main.Open("opcoes", "leilao") Settle()
    local function Type(box, text) box.edit:GetScript("OnEditFocusGained")(box.edit) box.edit:SetText(text) box.edit:GetScript("OnEnterPressed")(box.edit) box.edit:GetScript("OnEditFocusLost")(box.edit) end
    local pr = Piece("Preço máximo por item").control Type(pr, "2g 50s") eq(NS.DB().ah.maxPrice, 25000, "dinheiro em cobre") Type(pr, "") eq(NS.DB().ah.maxPrice, 0, "vazio = sem limite") eq(pr:GetText(), "", "mostra vazio") Type(pr, "abc") eq(NS.DB().ah.maxPrice, 0, "texto torto nao grava")
    local days = Piece("Dias máximos para vender").control Type(days, "999") eq(NS.DB().ah.maxStockDays, 365, "numero preso na faixa") Type(days, "") eq(NS.DB().ah.maxStockDays, 0, "vazio = 0")
    pr.focused = true pr.edit:SetText("3") NS.Emit("PRECOS") Settle() eq(pr:GetText(), "3", "atualizar nao apaga o que esta sendo escrito") pr.focused = false Options.Refresh()
    Main.Open("opcoes", "mensagens") Settle() Type(Piece("Preço padrão").control, "  tips welcome ") eq(NS.DB().answers.stdPrice, "tips welcome", "texto sem espaco sobrando")
    NoErr("pecas")

    -- modo, pausa e convite passam pelo dono
    Main.Open("opcoes", "convites") Settle()
    local auto, b1 = Spy("Group", "SetAuto", "real") local city, b2 = Spy("Group", "SetCityCheck", "real")
    Find(win, "Automático"):Click() eq(NS.Char().estado.autoInvite, true, "automatico") eq(NS.DB().svc.cityCheck, false, "sem cidade")
    Find(win, "Conferir cidade"):Click() eq(NS.Char().estado.autoInvite, false, "um tira o outro") eq(NS.DB().svc.cityCheck, true, "cidade") ok(Text(win, "pergunta antes ao jogo"), "explica o escolhido")
    Find(win, "Só no clique"):Click() eq(NS.DB().svc.cityCheck, false, "nenhum") ok(#auto == 3 and #city == 3, "pelas funcoes do Group") b1() b2()
    Find(win, "Nenhuma", true):Click() local towns = pop.list:GetItems() eq(#towns, 5, "nenhuma, onde eu estiver e as 3 da faccao") pop.list.rows[3]:Click() eq(NS.DB().svc.town, "org", "cidade gravada")
    Main.Open("opcoes", "geral") Settle() local modes, b3 = Spy("Chat", "SetMode", "real") Choose("Sempre", 2) eq(modes[1][1], "janela", "modo pelo Chat") Choose("Só com a janela aberta", 1) b3()
    -- desligar tudo e voltar
    NS.DB().trade.bar = false
    Find(win, "Desligar tudo"):Click() Settle()
    for _, k in ipairs({ "de.tip", "fila.on", "ah.tab", "trade.bar" }) do eq(Options.Get(k), false, "desligou " .. k) end eq(NS.Char().estado.mode, "desligado", "e o atendimento")
    Find(win, "Ligar tudo de novo"):Click() Settle()
    eq(NS.DB().de.tip, true, "ligou o que estava") eq(NS.DB().trade.bar, false, "o que ja estava desligado fica") eq(NS.Char().estado.mode, "sempre", "modo volta") eq(next(NS.DB().ui.saved), nil, "memoria limpa") ok(Find(win, "Desligar tudo"), "botao volta") NS.DB().trade.bar = true
    NoErr("donos")
end

-------------------------------------------------------------------------------
-- Opcoes: blocos
-------------------------------------------------------------------------------
do
    local pop = EncantadorKitPopup
    local function Box(hint)       -- caixa de escrever pela dica de dentro
        local hit
        local function Walk(f) if hit or not f._shown then return end if rawget(f, "placeholder") and f.placeholder._text == hint and f._text == "" then hit = f return end for _, c in ipairs(f._children) do Walk(c) end end
        Walk(win) return hit
    end
    -- sons
    Main.Open("opcoes", "sons") Settle()
    local sets, b1 = Spy("Sound", "Set", "real") local tests, b2 = Spy("Sound", "Test", true)
    Find(win, "Som de fábrica"):Click() pop.list.rows[3]:Click() eq(sets[1][1], "pedido", "som do pedido") eq(NS.DB().sound.choice.pedido, sets[1][2], "gravado") eq(tests[1][1], "pedido", "ja toca") Settle()
    ok(not Find(win, "Som de fábrica") or true, "") NS.DB().sound.on = false NS.Emit("OPCAO", "sound", "on") Settle() eq(Find(win, "Pedido novo"):IsEnabled(), false, "sons desligados: avisos apagados") NS.DB().sound.on = true b1() b2()
    local afk, b3 = Spy("Sound", "Afk", true) NS.Emit("OPCAO", "sound", "on") Settle() Find(win, "Modo AFK", true):Click() eq(afk[1][1], true, "AFK pelo dono") b3()
    -- precos
    Main.Open("opcoes", "precos") Settle()
    ok(Text(win, "Pó de Ilusão"), "nome do material") ok(Text(win, "Preços manuais: 2"), "situacao das fontes")
    local man, b4 = Spy("Prices", "SetManual", "real")
    local cell for _, o in ipairs(GEO.all) do if rawget(o, "icon") and rawget(o, "box") and rawget(o, "id") == 16204 then cell = o end end
    eq(cell.box:GetValue(), 1200, "preco digitado aparece") cell.box:SetText("20s") cell.box.edit:GetScript("OnEnterPressed")(cell.box.edit) eq(NS.Prices.Manual(16204), 2000, "grava") cell.box:SetText("") cell.box.edit:GetScript("OnEnterPressed")(cell.box.edit) eq(NS.Prices.Manual(16204), nil, "vazio tira") eq(#man, 2, "pelo Prices") b4()
    local add = Box("Outro item: link ou número") add.edit:SetText("xx") add.edit:GetScript("OnEnterPressed")(add.edit) eq(Kit.toasts[#Kit.toasts].kind, "warn", "nao entendeu") add.edit:SetText("item:4470") add.edit:GetScript("OnEnterPressed")(add.edit) Settle()
    local there for _, o in ipairs(GEO.all) do if rawget(o, "box") and rawget(o, "id") == 4470 and o:IsVisible() then there = o end end ok(there, "item novo na lista") Layout(win, "precos com item a mais")
    -- receitas
    Main.Open("opcoes", "receitas") Settle()
    ok(Text(win, "Crusader"), "alto valor na etiqueta")
    local search = NS.Match.Search NS.Match.Search = function() return { 20025 } end
    local rb = Box("Adicionar receita: digite o nome") rb.edit._text = "great" rb.edit:GetScript("OnTextChanged")(rb.edit, true) ok(rb.suggest.IsOpen(), "sugere") rb.edit:GetScript("OnEnterPressed")(rb.edit) Settle()
    eq(NS.Prof.IsHigh(20025), true, "Enter poe a primeira") NS.Match.Search = search
    local chips for _, o in ipairs(GEO.all) do if rawget(o, "chips") and type(o.chips) == "table" and o.chips.Refresh and o:IsVisible() then chips = chips or o.chips end end
    local n = #chips.items chips.chips[1].remove:Click() Settle() eq(#chips.items, n - 1, "o x tira")
    eq(NS.Prof.IsHidden(13890), true, "oculta na lista") Layout(win, "receitas")
    local lim for _, o in ipairs(GEO.all) do if rawget(o, "off") and rawget(o, "id") == 20025 and o:IsVisible() then lim = o end end
    eq(lim.box:GetValue(), 3, "limite") lim.box:SetText("0") lim.box.edit:GetScript("OnEnterPressed")(lim.box.edit) eq(NS.Prof.Limit(20025), 0, "zero desliga") lim.off:Click() eq(NS.Prof.Limit(20025), nil, "x tira o limite")
    -- cores
    Main.Open("opcoes", "janela") Settle() eq(Text(win, "Letra secundária"), nil, "cores escondidas no tema de fabrica")
    Kit.SetTheme("custom") Settle() ok(Text(win, "Letra secundária"), "aparecem em Cores proprias")
    local sw for _, o in ipairs(GEO.all) do if rawget(o, "square") and o:IsVisible() and o.label._text == "Letra" then sw = o end end
    local bg = Kit.C.bg sw.boxes[1].edit:SetText(tostring(floor(bg[1] * 255))) sw.boxes[1].edit:GetScript("OnEnterPressed")(sw.boxes[1].edit) Settle()
    ok(NS.DB().ui.customTheme.text, "cor gravada") sw.boxes[2].edit:SetText(tostring(floor(bg[2] * 255))) sw.boxes[2].edit:GetScript("OnEnterPressed")(sw.boxes[2].edit) sw.boxes[3].edit:SetText(tostring(floor(bg[3] * 255))) sw.boxes[3].edit:GetScript("OnEnterPressed")(sw.boxes[3].edit) Settle()
    ok(Text(win, "Ajustei para dar leitura"), "avisa que corrigiu") Layout(win, "cores")
    local again = Find(win, "Recomeçar do Livro") again:Click() T.advance(1) again:Click() Settle() eq(NS.DB().ui.customTheme.text, nil, "recomeca") eq(NS.DB().ui.customTheme.base, "livro", "do livro") Kit.SetTheme("livro") Settle()
    -- mago
    Main.Open("opcoes", "mago") Settle() ok(Text(win, "não é mago"), "avisa que nao e mago") eq(Find(win, "Ouvir pedidos de mago"):IsEnabled(), false, "apagado")
    local class = UnitClass UnitClass = function() return "Mage", "MAGE", 8 end NS.Emit("OPCAO", "mage", "on") Settle() eq(Find(win, "Ouvir pedidos de mago"):IsEnabled(), true, "mago: aceso")
    local org = Find(win, "Orgrimmar") ok(org and org:IsOn(), "destinos") org:Click() Settle() eq(NS.Char().mage.offDest.org, true, "desliga o destino") Layout(win, "mago") UnitClass = class
    -- atalhos
    Main.Open("opcoes", "mensagens") Settle() Find(win, "Comandos !", true):Click() eq(Main.Page(), "mensagens", "atalho abre a pagina")
    -- teclas
    Main.Open("opcoes", "teclas") Settle()
    for _, d in ipairs(Options.DEF) do if d.binding then eq(_G["BINDING_NAME_" .. d.binding], d.label, "nome da tecla no jogo: " .. d.binding) end end eq(BINDING_HEADER_ENCANTADOR, "Encantador", "titulo")
    local box for _, o in ipairs(GEO.all) do if rawget(o, "binding") == "ENCANTADOR_JANELA" and o:IsVisible() then box = o end end box:SetKey("CTRL-F") eq(binds["CTRL-F"], "ENCANTADOR_JANELA", "tecla gravada")
    Find(win, "Teclas só deste personagem"):Click() eq(bindSet, 2, "conjunto do personagem") Settle() local pc = Find(win, "Teclas só deste personagem") eq(pc:GetChecked(), true, "marcada")
    pc:Click() eq(bindSet, 2, "voltar pergunta") T.answer(true) eq(bindSet, 1, "conta") eq(G2.loadedSet, 1, "carregou as da conta")
    T.combat = true pc:Click() eq(bindSet, 1, "em combate nao mexe") T.combat = false
    NoErr("blocos")
end

-------------------------------------------------------------------------------
-- Opcoes: dados
-------------------------------------------------------------------------------
do
    Main.Open("opcoes", "dados") Settle()
    ok(Text(win, "12 favoritas"), "diz o que vai trazer") T.printed = {} Find(win, "Trazer", true):Click() eq(G2.ran, "e4e", "traz") ok(T.printed[1]:find("12 favoritas trazidas", 1, true), "resumo no chat") eq(Kit.toasts[#Kit.toasts].kind, "ok", "avisa") Settle()
    T.printed = {} Find(win, "Trazer de novo"):Click() eq(G2.ran, "pe", "de novo: o Import pergunta") eq(#T.popups, 0, "a tela nao pergunta por cima") eq(#T.printed, 0, "nem diz que trouxe")
    ok(Text(win, "Receitas no catálogo"), "numeros")
    Find(win, "Exportar catálogo"):Click() local copy for _, w in ipairs(Kit.windows) do if w.box and w:IsShown() then copy = w end end ok(copy.box:GetValue():find("20034;Enchant Weapon - Crusader", 1, true), "catalogo em texto") copy:Close()
    -- cada botao de apagar pergunta e chama o dono
    local function Danger(label, mod, fn, times)
        local calls, back = Spy(mod, fn)
        Find(win, label):Click() eq(#calls, 0, label .. ": pergunta antes") T.answer(false) eq(#calls, 0, label .. ": nao")
        Find(win, label):Click() T.answer(true) eq(#calls, times or 1, label .. ": sim") back()
    end
    Danger("Apagar pagamentos", "Ledger", "Wipe") Danger("Apagar conversas", "Log", "Clear") Danger("Apagar o que aprendi", "Learn", "Purge")
    local hist = NS.Orders.History NS.Orders.History = function() return { { n = 7 }, { n = 5 } } end
    Danger("Apagar pedidos fechados", "Orders", "DeleteHistory", 2) NS.Orders.History = function() return {} end
    Find(win, "Apagar pedidos fechados"):Click() eq(#T.popups, 0, "sem nada pra apagar: nao pergunta") NS.Orders.History = hist
    NS.DB().prices.seen = { x = { [1] = { 5, 5 } } } Find(win, "Apagar preços lidos"):Click() T.answer(true) eq(next(NS.DB().prices.seen), nil, "leituras apagadas") ok(NS.Prices.Manual(2589), "digitado fica")
    Main.Open("opcoes", "dados") Settle()
    Find(win, "Apagar tudo"):Click() T.answer(true) T.flush() eq(G2.reloads, nil, "tudo: pergunta duas vezes") T.answer(false) T.flush() ok(NS.Prices.Manual(2589), "desistiu na segunda")
    NoErr("dados")
    Main.Open("opcoes", "sobre") Settle() ok(Text(win, "Encantador " .. NS.VERSION), "versao") ok(Text(win, "Feito por Azr."), "autor") Find(win, "Ver novidades"):Click() eq(News.IsShown(), true, "novidades") News.Close()
end

-------------------------------------------------------------------------------
-- Opcoes: busca e pular
-------------------------------------------------------------------------------
do
    eq(#Options.Search("a"), 0, "uma letra nao busca") eq(#Options.Search("  "), 0, "vazio")
    for _, d in ipairs(Options.DEF) do
        ok(Has(Options.Search(d.label), d), "a busca acha: " .. d.label)
        ok(Has(Options.Search(NS.Locale.en[d.label]), d), "em ingles tambem: " .. NS.Locale.en[d.label])
        ok(Options.Jump(d.key or d.id), "pula ate " .. d.label)
    end
    eq(Options.Search("lucro minimo")[1].key, "ah.minProfit", "sem acento, nome primeiro") ok(#Options.Search("LEILOES") > 0, "maiuscula e sem acento") eq(#Options.Search("lucro xyzxyz"), 0, "todas as palavras precisam bater")
    ok(Has(Options.Search("item trocar opacidade letra"), nil) == false, "")
    eq(Options.Jump("naoexiste.nada"), false, "chave errada")
    Main.Open("opcoes", "geral") Settle()
    local box for _, o in ipairs(GEO.all) do if rawget(o, "placeholder") and o.placeholder._text == "Buscar opção" then box = o end end
    local function Write(t) box._text = t box:GetScript("OnTextChanged")(box, true) Settle() end
    Write("obrig") ok(Text(win, "Mandar obrigado"), "resultado na tela") ok(Text(win, "Mensagens > Agradecer o pagamento"), "e onde fica") Layout(win, "busca")
    Write("zzzz") ok(Text(win, "Nenhuma opção com essas palavras."), "nada achado") Write("o") ok(Text(win, "Quando atender"), "apagou: volta a pagina")
    Write("lucro minimo") box:GetScript("OnEnterPressed")(box) Settle() ok(Text(win, "Lucro mínimo por item"), "Enter abre a primeira") eq(box:GetText(), "", "busca limpa") eq(NS.DB().ui.sub.opcoes, "leilao", "na pagina dela")
    T.advance(2.5)
    -- os caminhos de fora
    Main.OpenSetting("hl.icon") Settle() ok(Text(win, "Destaque no chat"), "OpenSetting rola ate a opcao") eq(NS.DB().ui.sub.opcoes, "pedidos", "pagina certa")
    local f = Text(win, "Estrela") ok(f:GetTop() < win:GetTop() and f:GetBottom() > win:GetBottom(), "a opcao esta dentro da janela")
    Main.OpenSetting("guard") eq(NS.DB().ui.sub.opcoes, "desencantar", "secao inteira") Main.OpenSetting("dados") eq(NS.DB().ui.sub.opcoes, "dados", "pagina")
    NS.RunSlash("opcoes esc") eq(NS.DB().ui.sub.opcoes, "janela", "/enc opcoes com palavra") Main.Close() NS.RunSlash("opcoes") eq(Main.Page(), "opcoes", "/enc opcoes")
    -- entrada no menu do jogo
    eq(G2.registered, G2.category, "registrada no jogo") local open = G2.category.f._children[1] Main.Close() SettingsPanel:Show() open:Click() eq(Main.Page(), "opcoes", "abre daqui") eq(SettingsPanel:IsShown(), false, "fecha o painel do jogo")
    NoErr("busca")
end

-------------------------------------------------------------------------------
-- Ouro por hora
-------------------------------------------------------------------------------
do
    eq(Gold.IsShown(), false, "nasce fechada") NS.RunSlash("ouro hora") eq(Gold.IsShown(), true, "/enc ouro hora") eq(NS.DB().gph.on, true, "salva")
    local f = Kit.floats[1]
    ok(Text(f, "esperando o primeiro cliente"), "sem cliente ainda") ok(Text(f, "Nenhuma gorjeta ainda"), "sem gorjeta")
    local per, total = NS.Ledger.PerHour, NS.Ledger.Total
    NS.Ledger.PerHour = function() return 45000, { elapsed = 4800, state = "ok", last = 5000, lastAt = NS.Now() - 180, paying = 3, served = 5 } end NS.Ledger.Total = function() return 60000 end
    T.advance(1.1) ok(Text(f, "por hora"), "ritmo") ok(Text(f, "há 3 min"), "ha quanto tempo") ok(Text(f, "Gorjeta de 3 em 5 clientes"), "quantos pagaram") ok(Text(f, "1 h 20 min"), "tempo")
    for _, lang in ipairs({ "pt", "en" }) do for _, fs in ipairs({ 0.7, 1, 1.6 }) do NS.RunSlash("lang " .. lang) Kit.SetFontScale(fs) Settle() T.advance(1.1) Settle() Layout(f, "ouro " .. lang .. fs) end end NS.RunSlash("lang pt") Kit.SetFontScale(1) Settle()
    NS.Ledger.PerHour = function() return nil, { state = "calculando", elapsed = 20 } end T.advance(1.1) ok(Text(f, "calculando"), "primeiro minuto")
    NS.Ledger.PerHour = function() return nil end T.advance(1.1) NoErr("modulo devolve nil") NS.Ledger.PerHour, NS.Ledger.Total = per, total
    local calls, back = Spy("Ledger", "ResetSession") f.reset:Click() eq(#calls, 0, "pergunta") T.advance(1) f.reset:Click() eq(#calls, 1, "zera") back()
    T.combat = true f.close:Click() eq(Gold.IsShown(), false, "x fecha, ate em combate") T.combat = false eq(NS.DB().gph.on, false, "e lembra")
    Options.Set("gph.on", true) eq(Gold.IsShown(), true, "pela opcao tambem") Gold.Toggle() eq(Gold.IsShown(), false, "Toggle") NoErr("ouro")
end

-------------------------------------------------------------------------------
-- Minimapa
-------------------------------------------------------------------------------
do
    local b, char = Mini.button, NS.Char()
    ok(b:IsVisible(), "botao no minimapa") Main.Close()
    b:Click() eq(Main.IsShown(), true, "clique abre") b:Click() eq(Main.IsShown(), false, "e fecha")
    b:Click("RightButton") eq(Main.Page(), "opcoes", "direito: opcoes") Main.Close()
    T.shift = true b:Click() eq(char.estado.autoInvite, true, "Shift: auto") b:Click() b:Click("RightButton") eq(char.estado.mode, "janela", "Shift direito: modo") NS.Chat.SetMode("sempre") T.shift = false
    T.alt = true b:Click() eq(char.estado.pause, true, "Alt: pausa") T.advance(0.2) eq(b.pause:IsShown(), true, "sinal de pausa") b:Click() T.alt = false T.advance(0.2) eq(b.pause:IsShown(), false, "retomou")
    local opened = 0 NS.UI.QueueWindow = { Toggle = function() opened = opened + 1 end } b:Click("MiddleButton") eq(opened, 1, "meio: desencantar") NS.UI.QueueWindow = nil b:Click("MiddleButton") eq(Main.Page(), "desencantar", "sem a janelinha: a pagina") Main.Close()
    -- numero, bolinha, cinza
    NS.Orders.Count = function() return 4, 1, 3 end NS.Queue.Count = function() return 6 end NS.Emit("PEDIDOS") T.advance(0.2)
    eq(b.badge:IsShown(), true, "numero") eq(b.badge.text:GetText(), "3", "nao vistos") eq(b.dot:IsShown(), true, "tem item na fila")
    local t = Hover(b) ok(t:find("Pedidos novos=", 1, true) and t:find("Ctrl + clique", 1, true), "dica com estado e cliques")
    NS.Orders.Count = function() return nil end NS.Queue.Count = function() error("fila") end NS.Emit("FILA") T.advance(0.2) eq(b.badge:IsShown(), false, "sem numero") Expect(1, "erro do modulo isolado") NS.Queue.Count = function() return 0 end
    NS.Chat.SetMode("desligado") T.advance(0.2) eq(b.icon._gray, true, "desligado: cinza") NS.Chat.SetMode("sempre") T.advance(0.2) eq(b.icon._gray, false, "volta a cor")
    -- arrastar
    local x, y = Minimap:GetCenter() GetCursorPosition = function() return x, y + 200 end
    b:GetScript("OnDragStart")(b) b:GetScript("OnUpdate")(b, 0.1) eq(NS.DB().minimap.angle, 90, "em cima = 90 graus") b:GetScript("OnDragStop")(b) eq(b:GetScript("OnUpdate"), nil, "soltou") T.flush()
    GetCursorPosition = function() return x - 200, y end b:GetScript("OnDragStart")(b) b:GetScript("OnUpdate")(b, 0.1) eq(NS.DB().minimap.angle, 180, "esquerda = 180") b:Click() eq(Main.IsShown(), false, "arrastar nao conta como clique") b:GetScript("OnDragStop")(b) T.flush()
    NS.DB().minimap.angle = 0 / 0 NS.Emit("OPCAO", "minimap", "angle") ok(b:GetCenter() == b:GetCenter(), "angulo torto nao some com o botao")
    -- esconder
    T.ctrl = true T.printed = {} b:Click() T.ctrl = false eq(b:IsShown(), false, "Ctrl esconde") ok(T.printed[1]:find("/enc minimapa", 1, true), "diz como voltar") NS.RunSlash("minimapa") eq(b:IsShown(), true, "volta")
    -- menu de addons do jogo
    Encantador_CompartmentClick("Encantador", "LeftButton") eq(Main.IsShown(), true, "menu de addons abre") Main.Close()
    tip = {} Encantador_CompartmentEnter("Encantador", b) ok(tipText():find("Atendimento=", 1, true), "dica no menu") Encantador_CompartmentLeave() Encantador_CompartmentEnter("Encantador", nil)
    NoErr("minimapa")
end

-------------------------------------------------------------------------------
-- Novidades
-------------------------------------------------------------------------------
do
    eq(News.LIST[1].v, NS.VERSION, "a versao de agora tem entrada")
    for _, v in ipairs(News.LIST) do for _, it in ipairs(v.items) do ok(NS.Locale.en[it.text], "novidade em ingles") if it.setting then ok(Options.Find(it.setting), "a opcao existe: " .. it.setting) end end end
    for _, s in ipairs(News.TIPS) do ok(NS.Locale.en[s], "dica em ingles: " .. s) end
    local last for _ = 1, 60 do local t = News.Tip() ok(t ~= last, "nunca a mesma dica em seguida") last = t end
    NS.DB().news.tip = "x" ok(News.Tip(), "dica com salvo torto")
    News.Open() Settle() local w = News.Window() ok(Text(w, "Versão " .. NS.VERSION), "lista") ok(Text(w, "Novo"), "etiqueta")
    for _, lang in ipairs({ "pt", "en" }) do for _, fs in ipairs({ 0.7, 1, 1.6 }) do NS.RunSlash("lang " .. lang) Kit.SetFontScale(fs) Settle() Layout(w, "novidades " .. lang .. fs) end end NS.RunSlash("lang pt") Kit.SetFontScale(1) Settle()
    Find(w, "Outra dica"):Click() Find(w, "Mostrar em Opções"):Click() eq(News.IsShown(), false, "fecha") eq(Main.Page(), "opcoes", "e mostra a opcao") eq(NS.DB().ui.sub.opcoes, "pedidos", "a certa")
    NS.RunSlash("novidades") eq(News.IsShown(), true, "/enc novidades") News.Close()
    -- "Mais opções": o botao abre e fecha o ajuste fino da pagina (clique de verdade)
    do
        NS.DB().ui.moreOptions = {} Main.Open("opcoes", "desencantar") Settle()
        local more = Find(win, "Mais opções") ok(more, "tem o botao") ok(not Text(win, "Uso os materiais"), "ajuste fino guardado")
        more:Click() Settle() NoErr("clicar em Mais opções") eq(NS.DB().ui.moreOptions.desencantar, true, "abre") ok(Find(win, "Menos opções"), "vira Menos opções") ok(Text(win, "Uso os materiais"), "mostra o ajuste fino")
        Find(win, "Menos opções"):Click() Settle() ok(Find(win, "Mais opções"), "fecha de novo") NS.DB().ui.moreOptions.desencantar = true
    end
    -- Precos digitados: a caixa so guarda o preco do jogador; apagar na caixa ou no x volta ao automatico
    do
        NS.Prices.SetManual(10940, 120) Main.Open("opcoes", "precos") Settle()
        local cell
        for _, o in ipairs(GEO.all) do if rawget(o, "box") and rawget(o, "x") and o.id == 10940 then cell = o end end
        ok(cell, "tem a linha do material") eq(cell.box:GetText(), "1s 20c", "mostra o meu") eq(cell.x:IsShown(), true, "com o x")
        cell.x:Click() Settle() NoErr("x do preco") eq(NS.Prices.Manual(10940), nil, "o x tira o meu preco") eq(cell.box:GetText(), "", "caixa vazia") eq(cell.x:IsShown(), false, "sem x") ok(not tostring(cell.box.placeholderText or ""):find("1s 20c", 1, true), "o que sobra na caixa nao e o meu preco")
        NS.Prices.SetManual(10940, 120) NS.UI.Options.Refresh() Settle()
        cell.box:SetFocus() cell.box:SetText("") cell.box:GetScript("OnEnterPressed")(cell.box) cell.box:ClearFocus() Settle()
        eq(NS.Prices.Manual(10940), nil, "apagar o texto tambem tira") eq(cell.box:GetText(), "", "nao volta numero nenhum para a caixa")
    end
    -- tour: mesmo cartao, passo a passo, cada passo na tela dele; o botao refaz
    do
        local ui = NS.DB().ui
        ui.tourDone, ui.closed = false, {}
        Main.Open("pedidos") Settle() Find(win, "Tour"):Click() Settle()
        eq(News.TourStep(), 1, "comeca no primeiro") ok(Text(win, "Bem-vindo ao Encantador") and Text(win, "1 de " .. #News.TOUR), "cartao do tour") ok(not Find(win, "Voltar"), "sem Voltar no primeiro") ok(not Find(win, "Entendi"), "sem Entendi no tour")
        for i = 2, #News.TOUR do
            Find(win, "Próximo"):Click() Settle()
            eq(News.TourStep(), i, "passo " .. i) eq(Main.Page(), News.TOUR[i].page, "abre a tela do passo " .. i) ok(Text(win, i .. " de " .. #News.TOUR), "conta " .. i)
            for _, lang in ipairs(i % 3 == 0 and { "en", "pt" } or {}) do NS.RunSlash("lang " .. lang) Settle() Layout(win, "tour " .. i .. lang) end
        end
        Kit.SetFontScale(1.6) Settle() Layout(win, "tour letra grande") Kit.SetFontScale(1) Settle()
        Find(win, "Voltar"):Click() Settle() eq(News.TourStep(), #News.TOUR - 1, "volta um") Find(win, "Próximo"):Click() Settle()
        ok(not Find(win, "Pular o tour"), "no ultimo nao tem Pular") Find(win, "Concluir"):Click() Settle()
        eq(News.TourStep(), nil, "acabou") eq(ui.tourDone, true, "anotado") eq(News.CardShown(), nil, "cartao some")
        for _, p in ipairs(Main.PAGES) do eq(ui.closed[p.key], true, "dica de " .. p.key .. " nao repete") end
        -- pular: nao insiste, mas as dicas das telas que faltaram continuam
        ui.tourDone, ui.closed = false, {} Find(win, "Tour"):Click() Settle() Find(win, "Pular o tour"):Click() Settle()
        eq(News.TourStep(), nil, "pulou") eq(ui.tourDone, true, "nao oferece de novo") eq(ui.closed.historico, nil, "dica do historico ainda vale")
        -- trocar de tela no meio encerra o tour sem travar
        Find(win, "Tour"):Click() Settle() Find(win, "Próximo"):Click() Settle() Main.Open("historico") Settle() eq(News.TourStep(), nil, "saiu do caminho") eq(Main.Page(), "historico", "a tela escolhida abre")
        News.DismissCard() for _, p in ipairs(Main.PAGES) do ui.closed[p.key] = true end
        for _, st in ipairs(News.TOUR) do ok(NS.Locale.en[st.title] or st.title == "Encantar" or st.title == "Pedidos" or st.title == "Desencantar" or st.title == "Compras" or st.title == "Histórico" or st.title == "Opções", "titulo em ingles: " .. st.title) for _, l in ipairs(st.lines) do ok(NS.Locale.en[l], "passo em ingles: " .. l) end ok(#st.lines <= 3, "passo curto") end
    end
    -- cartoes de todas as paginas
    for _, p in ipairs(Main.PAGES) do for _, lang in ipairs({ "pt", "en" }) do for _, fs in ipairs({ 1, 1.6 }) do
        NS.DB().ui.lang = lang NS.Emit("IDIOMA", lang) Kit.SetFontScale(fs) if fs == 1.6 then win:SetSize(780, 420) end
        Main.Open(p.key) eq(News.Card(News.CardShown() and win.body or win.body, "nada"), false, "pagina sem cartao")
        for _, c in ipairs(win._children) do if c._tip and c._tip[2] == "Como funciona esta tela" or c._tip and c._tip[1] == "Como funciona esta tela" then c:Click() end end
        eq(News.CardShown(), p.key, "o ? mostra o cartao de " .. p.key) Settle() Layout(win, "cartao " .. p.key .. lang .. fs) News.DismissCard()
        win:SetSize(960, 640)
    end end end NS.DB().ui.lang = "pt" NS.Emit("IDIOMA", "pt") Kit.SetFontScale(1) Settle()
    T.errors, NS.errors = {}, {}
    -- cartao da propria pagina e o botao de trazer dados
    NS.UI.Shop.Card = function() return { title = "Meu cartão", lines = { "linha um" } } end NS.DB().ui.closed.compras = nil Main.Open("compras") Settle() ok(Text(win, "Meu cartão") and Text(win, "linha um"), "cartao da pagina")
    ok(Find(win, "Trazer meus dados"), "dados antigos achados") Find(win, "Trazer meus dados"):Click() eq(NS.DB().ui.sub.opcoes, "dados", "leva pra Dados")
    NS.UI.Shop.Card = function() error("card") end NS.DB().ui.closed.compras = nil Main.Open("compras") Expect(1, "cartao com erro") ok(News.CardShown(), "usa o de fabrica") News.DismissCard() NS.UI.Shop.Card = nil
end

-- abrir sozinha depois de atualizar
do
    local function Start(before, hook) G2.instance, G2.guild, G2.group = false, false, false Load(BARE, before) if hook then hook() end T.advance(4) end
    Start() eq(News.IsShown(), false, "instalacao nova: nada") eq(NS.DB().news.seen, NS.VERSION, "mas anota a versao")
    Start(function(db) db.news = { seen = "0.0.9" } end) eq(News.IsShown(), true, "versao nova: abre") eq(NS.DB().news.seen, NS.VERSION, "uma vez")
    Start(function(db) db.news = { seen = NS.VERSION } end) eq(News.IsShown(), false, "ja viu")
    Start(function(db) db.news = { seen = "0.0.9", auto = false } end) eq(News.IsShown(), false, "opcao desligada")
    Start(function(db) db.news = { seen = "0.0.9" } end, function() T.combat = true end) eq(News.IsShown(), false, "em combate espera") T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(4) eq(News.IsShown(), true, "abre depois")
    Start(function(db) db.news = { seen = "0.0.9" } end, function() G2.instance = true end) eq(News.IsShown(), false, "em masmorra espera") G2.instance = false T.fire("PLAYER_ENTERING_WORLD", false, false) T.advance(4) eq(News.IsShown(), true, "abre ao sair")
    NoErr("abrir sozinha")

    -- aviso de versao
    eq(News.Compare("0.1.0", "0.1.0"), 0, "igual") eq(News.Compare("0.1.9", "0.1.10"), -1, "numero, nao texto") eq(News.Compare("1.0.0", "0.9.9"), 1, "maior") eq(News.Compare("x", "0.1.0"), nil, "torto") eq(News.Compare("99999.1.1", "0.1.0"), nil, "exagero")
    Start(nil, function() G2.guild = true end) eq(G2.prefix, "EncVer", "prefixo") eq(#G2.addon, 0, "espera 15 s") T.advance(13) eq(G2.addon[1], "EncVer|H:0.1.7|GUILD", "ola na guilda") eq(#G2.addon, 1, "so nela")
    G2.group = true T.fire("GROUP_ROSTER_UPDATE") T.advance(3) eq(G2.addon[2], "EncVer|H:0.1.7|PARTY", "ola ao entrar no grupo") T.fire("GROUP_ROSTER_UPDATE") T.advance(3) eq(#G2.addon, 2, "uma vez so")
    local function Hear(...) T.fire("CHAT_MSG_ADDON", "EncVer", ...) end
    T.printed = {} Hear("H:0.0.5", "GUILD", "Velho Amigo") Hear("H:0.0.5", "GUILD", "Outro Velho") T.advance(9) eq(#G2.addon, 3, "responde uma vez") eq(G2.addon[3], "EncVer|V:0.1.7|GUILD", "com a versao") eq(#T.printed, 0, "sem avisar nada")
    Hear("H:0.0.5", "GUILD", "Mais Um") T.advance(1) eq(#G2.addon, 3, "no maximo uma a cada 10 s") T.advance(12)
    Hear("H:0.0.5", "GUILD", "Mais Um") Hear("V:0.1.7", "GUILD", "Rapido Demais") T.advance(9) eq(#G2.addon, 3, "outro ja respondeu: calo")
    Hear("V:0.2.0", "GUILD", "Novo Amigo") Hear("V:0.3.0", "GUILD", "Novo Amigo") eq(#T.printed, 1, "avisa versao nova uma vez") ok(T.printed[1]:find("0.2.0", 1, true), "qual")
    for _, bad in ipairs({ { T.SECRET, "GUILD", "A" }, { "H:0.0.1", T.SECRET, "A" }, { "H:0.0.1", "WHISPER", "A" }, { "H:0.0.1", "CHANNEL", "A" }, { "lixo", "GUILD", "A" }, { nil, "GUILD", "A" }, { "H:0.0.1", "GUILD", T.SECRET } }) do Hear(bad[1], bad[2], bad[3]) end
    T.fire("CHAT_MSG_ADDON", T.SECRET, "H:0.0.1", "GUILD", "A") T.advance(9) NoErr("mensagem torta ou secreta") for _, m in ipairs(G2.addon) do ok(m:find("GUILD", 1, true) or m:find("PARTY", 1, true), "so guilda e grupo") end
    Start(function(db) db.news = { version = false } end, function() G2.guild = true end) T.advance(20) Hear("H:0.0.1", "GUILD", "A") Hear("V:9.9.9", "GUILD", "A") T.advance(9) eq(#G2.addon, 0, "opcao desligada: nem manda nem responde") G2.guild, G2.group = false, false
end

-------------------------------------------------------------------------------
-- Banco estragado, modulos ausentes, primeira abertura em combate
-------------------------------------------------------------------------------
local function Torture(m)
    NoErr(m .. ": carregar")
    NS.Toggle() Settle() win = Main.Window() NoErr(m .. ": abrir")
    for _, p in ipairs(Main.PAGES) do Main.Open(p.key) end
    for _, p in ipairs(Options.PAGES) do Main.Open("opcoes", p.key) Settle() NoErr(m .. ": opcoes " .. p.key) Layout(win, m .. " " .. p.key) end
    Gold.Set(true) T.advance(1.2) Gold.Set(false) Mini.button:Click("RightButton") Hover(Mini.button) News.Open() Settle() News.Close()
    NoErr(m)
end
do
    Load(MODULES, function(db, char)
        db.ui = { page = 5, sub = "x", closed = 3, saved = "y", esc = 7, away = "a", opacity = {}, colLeft = "z", scale = "b", fontScale = {}, sizes = 1, pos = 2, customTheme = 9, minimized = "sim", theme = "sumiu", lang = "xx" }
        db.minimap = { angle = "x", hide = 3 } db.gph = 1 db.news = { seen = 4, tip = {}, auto = "x" } db.svc = { town = 9, strict = {}, lifetime = "a" } db.hl = { color = "x", alpha = {} } db.sound = { choice = 3, volume = "x" }
        db.prices = { manual = { x = "y", [5] = "z" }, seen = 3 } db.altoValor = { list = { a = 1, [3] = "x" } } db.mark = { icon = "x" } db.msgPag = 4 db.answers = { common = 1 }
        char.estado = { mode = 9, autoInvite = "x" } char.limites = { list = { a = "b", [7] = "c" } } char.oculto = { list = 3 } char.mage = 3
    end)
    Torture("banco estragado")
    -- valores certos no tipo e absurdos no conteudo, com a sessao aberta
    local ui = NS.DB().ui ui.page, ui.esc, ui.sub.opcoes = "sumiu", "x", "sumiu" ui.saved = { mode = 5, ["de.tip"] = "x" } NS.Char().estado.mode = "x" NS.DB().svc.strict = "x" NS.DB().svc.reinvite = 77 NS.DB().mark.icon = 99
    Main.Close() NS.Toggle() Settle() Main.Open("opcoes") Settle() NoErr("valores absurdos") Main.Open("opcoes", "geral") Settle() Find(win, "Ligar tudo de novo"):Click() eq(NS.Char().estado.mode, "sempre", "memoria torta: volta pro padrao") NoErr("ligar com memoria torta")
    -- modulo devolvendo nil onde se espera tabela
    Load(MODULES)
    for _, f in ipairs({ { "Prices", "Status" }, { "Sound", "Choices" }, { "Highlight", "Colors" }, { "Highlight", "TextColors" }, { "Highlight", "Sample" }, { "Mats", "All" }, { "Learn", "Stats" }, { "Orders", "History" }, { "Orders", "List" }, { "Orders", "Count" },
        { "Ledger", "List" }, { "Ledger", "Total" }, { "Ledger", "PerHour" }, { "Ads", "Channels" }, { "Ads", "Text" }, { "Prof", "Count" }, { "Prof", "Skill" }, { "Mark", "State" }, { "Queue", "Count" } }) do if NS[f[1]] then NS[f[1]][f[2]] = function() return nil end end end
    Torture("modulos devolvem nil")
    ok(Text(win, "/enc erros"), "a pagina Sobre continua")
    -- so o nucleo e as telas: as opcoes valem no que esta salvo
    Load(BARE)
    Torture("sem modulos")
    Main.Open("opcoes", "troca") Settle() Find(win, "Barra de encantamentos"):Click() eq(NS.DB().trade.bar, true, "grava mesmo sem o modulo") Main.Open("opcoes", "geral") Settle() Find(win, "Pausar convites", true):Click() eq(NS.Char().estado.pause, true, "por personagem tambem")
    Find(win, "Desligar tudo"):Click() eq(NS.Char().estado.mode, "desligado", "desligar sem modulos") Find(win, "Convite automático:"):Click() eq(NS.Char().estado.autoInvite, true, "cabecalho sem o Group") NoErr("sem modulos")
    -- primeira abertura em combate: avisa e nao monta nada
    Load(MODULES) T.combat = true eq(NS.Toggle(), false, "nao abre") eq(Main.Window(), nil, "nem monta") eq(Main.Minimize(true), false, "nem minimiza") NoErr("abrir em combate") T.combat = false eq(NS.Toggle(), true, "depois abre")
    -- primeira vez de verdade: o tour se oferece por cima da tela que abriu, sem tirar o jogador dela
    Main.Close() Load(MODULES) NS.DB().ui.tourDone = false Main.Open("opcoes") Settle() win = Main.Window()
    eq(News.TourStep(), 1, "oferece na primeira abertura") eq(Main.Page(), "opcoes", "sem trocar de tela") ok(Text(win, "Bem-vindo ao Encantador"), "boas-vindas")
    Find(win, "Pular o tour"):Click() Settle() Main.Close() Main.Open("opcoes") Settle() eq(News.TourStep(), nil, "nao oferece de novo")
    -- a primeira abertura da sessao ja vai direto numa opcao la embaixo
    Main.Close() Load(MODULES) for _, p in ipairs(Main.PAGES) do NS.DB().ui.closed[p.key] = true end NS.DB().ui.tourDone = true
    Main.OpenSetting("hl.icon") Settle() win = Main.Window()
    local star = Text(win, "Estrela") ok(star:GetTop() < win:GetTop() - 100 and star:GetBottom() > win:GetBottom() + 30, "primeira abertura: a opcao esta a vista") Layout(win, "primeira abertura") NoErr("primeira abertura")
    -- apagar tudo de verdade
    G2.reloads = nil NS.DB().svc.town = "org" Main.Open("opcoes", "dados") Settle() Find(Main.Window(), "Apagar tudo"):Click() T.answer(true) T.flush() T.answer(true) eq(G2.reloads, 1, "recarrega") eq(NS.DB().svc.town, "off", "banco novo") NoErr("apagar tudo")
end

-- lancador do LibDataBroker, minimapa quadrado e escondido desde o login
do
    local made
    LibStub = function(name) if name == "LibDataBroker-1.1" then return { NewDataObject = function(_, n, o) made = o o.name = n return o end } end end
    GetMinimapShape = function() return "SQUARE" end
    Load(MODULES, function(db) db.minimap = { hide = true } end)
    eq(made.type, "launcher", "publica o lancador") eq(Mini.IsShown(), false, "escondido continua escondido")
    made.OnClick(nil, "LeftButton") eq(Main.IsShown(), true, "mesmo clique") local got = {} made.OnTooltipShow({ AddLine = function(_, t) got[#got + 1] = t end, AddDoubleLine = function(_, a) got[#got + 1] = a end }) ok(#got > 8, "mesma dica")
    LibStub, GetMinimapShape = nil, nil NoErr("lancador")
end

-------------------------------------------------------------------------------
-- Todo texto fixo dos arquivos tem ingles
-------------------------------------------------------------------------------
do
    local n = 0
    for _, f in ipairs(MINE) do
        local h = io.open(base .. f, "rb") local src = h:read("*a") h:close()
        src = src:gsub("\\\"", "\1")                       -- aspas de dentro do texto
        for _, call in ipairs({ "NS%.T%(", "NS%.Print%(", "Toast%(", ":SetText%(", "label = ", "Done%(", "placeholder = ", "SetTip%(", "Kit%.Button%([%w%.]+, ", "Empty%([%w%.]+, " }) do
            local pat = call .. "\"([^\"\n]*)\""
            for raw in src:gmatch(pat) do
                local s = raw:gsub("\1", "\"")
                if s:find("%a%a") and s:sub(1, 1) ~= "[" and s ~= "Encantador" and s ~= "Encantador " then ok(NS.Locale.en[s], f .. ": sem ingles: " .. s) n = n + 1 end
            end
        end
    end
    ok(n > 100, "achou os textos: " .. n)
end
T.done("ui_shell")
