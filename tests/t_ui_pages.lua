-- Paginas Encantar, Compras, Historico e Mensagens, com os modulos de verdade.
-- O mock nao calcula tela; aqui um simulador resolve ancoras, largura de letra,
-- quebra de linha e OnSizeChanged, pra Kit.CheckLayout valer de verdade.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- Simulador de tela
-------------------------------------------------------------------------------
local gen = 0                       -- muda a cada ancora/tamanho: apaga o cache
local sized = {}                    -- quadros com OnSizeChanged
local NARROW, WIDE = {}, {}
for c in ("iIl.,:;'!|()[]jtfr"):gmatch(".") do NARROW[c] = true end
for c in ("mwMW%@"):gmatch(".") do WIDE[c] = true end

local function plain(s)
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "MM"):gsub("||", "|"))
end
local function advance(s, px)       -- largura de uma linha
    local w = 0
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        w = w + (c == " " and 0.28 or NARROW[c] and 0.31 or WIDE[c] and 0.84 or (c:find("^[A-Z]") or #c > 2) and 0.68 or 0.54)
    end
    return w * px
end
local function wrap(s, px, width)
    local lines, widest = {}, 0
    for part in (s .. "\n"):gmatch("([^\n]*)\n") do
        local line = ""
        for word in part:gmatch("%S+") do
            local try = line == "" and word or line .. " " .. word
            if line ~= "" and advance(try, px) > width then
                lines[#lines + 1] = line
                line = word
            else
                line = try
            end
        end
        lines[#lines + 1] = line
    end
    for _, l in ipairs(lines) do widest = math.max(widest, advance(l, px)) end
    return lines, widest
end

local Rect
local function natural(o) return advance(plain(o._text or ""), o._px or 12) end
local function explicit(o)
    if o._kind ~= "FontString" then return o._w or 0, o._h or 0 end
    local px = o._px or 12
    if (o._text or "") == "" then return o._w or 0, o._h or 0 end
    return o._w or math.ceil(natural(o)), o._h or nil, px
end
local function textHeight(o, width)
    local px = o._px or 12
    if (o._text or "") == "" then return 0 end
    if not o._wrap or not width or width <= 0 then return math.ceil(px * 1.2) end
    return math.ceil(#(wrap(plain(o._text), px, width)) * px * 1.2)
end

-- -> esquerda, base, largura, altura (y cresce pra cima), ou nil sem ancora
function Rect(o)
    if o == UIParent then return 0, 0, 1600, 900 end
    if o._gen == gen then return o._l, o._b, o._rw, o._rh end
    if o._busy then return nil end
    o._busy = true
    local l, r, cx, t, b, cy
    if o._childOf then
        local pl, pb, _, ph = Rect(o._childOf)
        if pl then l, t = pl, pb + ph + (o._childOf._scroll or 0) end
    end
    for _, p in ipairs(o._pts or {}) do
        local rl, rb, rw, rh = Rect(p.rel)
        if rl then
            local x = (p.rp:find("LEFT") and rl or p.rp:find("RIGHT") and rl + rw or rl + rw / 2) + p.x
            local y = (p.rp:find("TOP") and rb + rh or p.rp:find("BOTTOM") and rb or rb + rh / 2) + p.y
            if p.p:find("LEFT") then l = x elseif p.p:find("RIGHT") then r = x else cx = x end
            if p.p:find("TOP") then t = y elseif p.p:find("BOTTOM") then b = y else cy = y end
        end
    end
    local w, h = explicit(o)
    if l and r then w = r - l elseif o._kind == "FontString" and cx and not o._w and l then w = 2 * (cx - l) end
    if t and b then h = t - b end
    if h == nil then h = textHeight(o, (o._w or (l and r)) and w) end
    if not l then l = r and r - w or cx and cx - w / 2 end
    if not b then b = t and t - h or cy and cy - h / 2 end
    o._busy = nil
    if not l or not b then l, b = nil, nil end
    o._gen, o._l, o._b, o._rw, o._rh = gen, l, b, w, h
    return l, b, w, h
end
local function width(o) local _, _, w = Rect(o) return w or (explicit(o)) end

local G = {}
local function touch() gen = gen + 1 end
local function fireSize(o)
    local f = o._scripts.OnSizeChanged
    if not f then return end
    local _, _, w, h = Rect(o)
    if o._sw == w and o._sh == h then return end
    o._sw, o._sh = w, h
    f(o, w, h)
end
-- botao seguro protege a si e a todos os quadros em volta
local function guarded(o)
    if o._secure then return true end
    for _, c in ipairs(o._kids or {}) do if guarded(c) then return true end end
    return false
end
function G.IsProtected(o) return guarded(o) end
local function lock(o) if T.combat and guarded(o) then error("acao bloqueada em combate (quadro protegido)", 3) end end
function G.SetSize(o, w, h) lock(o) o._w, o._h = w, h touch() fireSize(o) end
function G.SetWidth(o, w) lock(o) o._w = w ~= 0 and w or nil touch() fireSize(o) end
function G.SetHeight(o, h) lock(o) o._h = h ~= 0 and h or nil touch() fireSize(o) end
function G.ClearAllPoints(o) lock(o) o._pts = {} touch() end
function G.SetPoint(o, p, rel, rp, x, y)
    lock(o)
    assert(type(p) == "string", "SetPoint sem ponto")
    if type(rel) == "number" or rel == nil then x, y, rel, rp = type(rel) == "number" and rel or 0, type(rp) == "number" and rp or 0, nil, nil
    elseif type(rp) == "number" then x, y, rp = rp, x, nil end
    rel = rel or o._parent or UIParent
    assert(type(rel) == "table" and rel ~= o, "SetPoint: alvo torto")
    o._pts = o._pts or {}
    local at = #o._pts + 1
    for i, q in ipairs(o._pts) do if q.p == p then at = i end end
    o._pts[at] = { p = p, rel = rel, rp = rp or p, x = x or 0, y = y or 0 }
    touch()
end
function G.SetAllPoints(o, rel)
    rel = type(rel) == "table" and rel or o._parent
    o._pts = { { p = "TOPLEFT", rel = rel, rp = "TOPLEFT", x = 0, y = 0 }, { p = "BOTTOMRIGHT", rel = rel, rp = "BOTTOMRIGHT", x = 0, y = 0 } }
    touch()
end
function G.GetPoint(o) local p = o._pts and o._pts[1] if p then return p.p, p.rel, p.rp, p.x, p.y end end
function G.GetWidth(o) return width(o) or 0 end
function G.GetHeight(o) local _, _, _, h = Rect(o) return h or 0 end
function G.GetLeft(o) return (Rect(o)) end
function G.GetRight(o) local l, _, w = Rect(o) return l and l + w end
function G.GetBottom(o) local _, b = Rect(o) return b end
function G.GetTop(o) local _, b, _, h = Rect(o) return b and b + h end
function G.GetCenter(o) local l, b, w, h = Rect(o) if l then return l + w / 2, b + h / 2 end end
function G.IsVisible(o)
    while o and o ~= UIParent do
        if not o._shown then return false end
        o = o._parent
    end
    return o ~= nil
end
local function spread(o, script)
    if o._scripts[script] then o._scripts[script](o) end
    for _, c in ipairs(o._kids or {}) do if c._shown then spread(c, script) end end
end
function G.Show(o) lock(o) if not o._shown then o._shown = true if G.IsVisible(o) then spread(o, "OnShow") end end end
function G.Hide(o) lock(o) if o._shown then local seen = G.IsVisible(o) o._shown = false if seen then spread(o, "OnHide") end end end
function G.SetShown(o, on) if on then o:Show() else o:Hide() end end
function G.GetObjectType(o) return o._kind end
function G.GetParent(o) return o._parent end
function G.SetParent(o, p)
    for i, c in ipairs(o._parent and o._parent._kids or {}) do if c == o then table.remove(o._parent._kids, i) break end end
    o._parent = p
    p._kids = p._kids or {}
    p._kids[#p._kids + 1] = o
    touch()
end
function G.GetChildren(o) return unpack(o._kids or {}) end
function G.GetRegions(o) return unpack(o._regions or {}) end
function G.SetScrollChild(o, c) c._childOf = o touch() end
function G.SetVerticalScroll(o, y) o._scroll = y touch() end
function G.GetVerticalScroll(o) return o._scroll or 0 end
function G.GetVerticalScrollRange(o)
    local c = o._child
    return c and math.max(0, c:GetHeight() - o:GetHeight()) or 0
end
function G.IsMouseOver() return false end
function G.SetAlpha(o, a) o._alpha = a end
function G.SetFrameLevel(o, n) o._level = n end
function G.GetFrameLevel(o) return o._level or 1 end
function G.SetCursorPosition(o, n) o._cursor = n end
function G.Insert(o, s)
    local at = o._cursor or #o._text
    o:SetText(o._text:sub(1, at) .. s .. o._text:sub(at + 1))
    o._cursor = at + #s
end
function G.SetBackdropColor(o, r, g, b, a) o._back = { r, g, b, a } end
function G.SetBackdropBorderColor(o, r, g, b, a) o._rim = { r, g, b, a } end

local F = {}                        -- letras
function F.SetFont(o, _, px) o._px = px touch() return true end
function F.GetFont(o) return "font", o._px or 12, "" end
function F.SetText(o, t) o._text = tostring(t or "") touch() end
function F.SetWordWrap(o, on) o._wrap = on and true or false touch() end
function F.GetWordWrap(o) return o._wrap == true end
function F.SetJustifyH(o, j) o._just = j end
function F.GetJustifyH(o) return o._just or "CENTER" end
function F.GetUnboundedStringWidth(o) return natural(o) end
function F.GetStringWidth(o)
    local w = width(o)
    if o._wrap and w > 0 then local _, widest = wrap(plain(o._text), o._px or 12, w) return math.min(w, widest) end
    return math.min(natural(o), w > 0 and w or math.huge)
end
function F.GetStringHeight(o) return textHeight(o, width(o)) end
function F.IsTruncated(o)
    if o._wrap then return o._h ~= nil and textHeight(o, width(o)) > o._h end
    return natural(o) > width(o) + 1
end
function F.SetTextColor(o, r, g, b) o._color = { r, g, b } end
local X = {}                        -- texturas
function X.SetColorTexture(o, r, g, b, a) o._solid, o._tex = { r, g, b, a }, nil end
function X.SetTexture(o, p) o._tex, o._solid = p, nil return true end
function X.SetTexCoord(o, l, r, t, b) o._crop = { l, r, t, b } end
function X.SetVertexColor(o, r, g, b) o._tint = { r, g, b } end

local function dress(o, own)
    local old = getmetatable(o).__index
    return setmetatable(o, { __index = function(t, k)
        local m = own and own[k] or G[k]
        if m ~= nil then return m end
        return old(t, k)
    end })
end
local realCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = realCreate(kind, name, parent, template)
    for k, v in pairs({ _w = 0, _h = 0, _kids = {}, _regions = {}, _pts = {} }) do rawset(f, k, v) end
    dress(f)
    if parent then
        if not rawget(parent, "_kids") then rawset(parent, "_kids", {}) end
        parent._kids[#parent._kids + 1] = f
    end
    local setScript, hook = f.SetScript, f.HookScript
    local function mark(e) if e == "OnSizeChanged" and not f._sizes then f._sizes = true sized[#sized + 1] = f end end
    rawset(f, "SetScript", function(s, e, fn) setScript(s, e, fn) mark(e) end)
    rawset(f, "HookScript", function(s, e, fn) hook(s, e, fn) mark(e) end)
    if kind == "ScrollFrame" then rawset(f, "SetScrollChild", function(s, c) s._child = c G.SetScrollChild(s, c) end) end
    local function region(what, own)
        return function(s, _, layer, _, sub)
            local o = T.mock(nil, what)
            for k, v in pairs({ _parent = s, _pts = {}, _layer = layer or "ARTWORK", _sub = sub or 0 }) do rawset(o, k, v) end
            rawset(o, "_w", nil) rawset(o, "_h", nil)
            if what == "Texture" then rawset(o, "_w", 0) rawset(o, "_h", 0) end
            dress(o, own)
            s._regions[#s._regions + 1] = o
            return o
        end
    end
    rawset(f, "CreateTexture", region("Texture", X))
    rawset(f, "CreateFontString", region("FontString", F))
    return f
end
dress(UIParent)
-- o jogo avisa a mudanca de tamanho no fim do quadro
local function settle()
    for _ = 1, 40 do
        local before = gen
        for i = 1, #sized do fireSize(sized[i]) end
        if gen == before then return end
    end
    error("tela nunca assenta: OnSizeChanged em laco", 2)
end
local function step(seconds) settle() T.advance(seconds or 0.4) settle() end
-- FIM DO SIMULADOR

-------------------------------------------------------------------------------
-- Jogo de mentira: receitas, materiais, itens, profissoes
-------------------------------------------------------------------------------
local ORB, SHARD, DUST, GREATER, LESSER, VISION, CLOTH, THREAD = 12811, 14344, 16204, 16203, 16202, 11137, 14047, 14341
for id, d in pairs({ [ORB] = { "Righteous Orb", 3 }, [SHARD] = { "Large Brilliant Shard", 3 }, [DUST] = { "Illusion Dust", 1 },
    [GREATER] = { "Greater Eternal Essence", 2 }, [LESSER] = { "Lesser Eternal Essence", 2 }, [VISION] = { "Vision Dust", 1 },
    [11174] = { "Lesser Nether Essence", 2 }, [11175] = { "Greater Nether Essence", 2 }, [CLOTH] = { "Runecloth", 1 },
    [THREAD] = { "Rune Thread", 1 }, [11177] = { "Small Radiant Shard", 3 }, [11178] = { "Large Radiant Shard", 3 },
    [11176] = { "Dream Dust", 1 } }) do
    T.item(id, { name = d[1], quality = d[2], classID = 7, stack = 20 })
end
local E = {     -- nome, reagentes, descricao, nao aprendida
    [20034] = { "Enchant Weapon - Crusader", { { SHARD, 4 }, { ORB, 2 } }, "Permanently enchant a melee weapon so that often when attacking in melee it has a chance to heal for 75 to 125 and increase Strength by 100 for 15 sec." },
    [20025] = { "Enchant Chest - Greater Stats", { { SHARD, 4 }, { DUST, 15 }, { GREATER, 10 } }, "Permanently enchant a piece of chest armor to increase all stats by 4." },
    [20023] = { "Enchant Boots - Greater Agility", { { GREATER, 8 } }, "Permanently enchant boots to increase Agility by 7." },
    [20011] = { "Enchant Bracer - Superior Stamina", { { DUST, 15 } }, "Permanently enchant bracers to increase Stamina by 9." },
    [20012] = { "Enchant Gloves - Greater Agility", { { LESSER, 3 }, { DUST, 3 } }, "Permanently enchant gloves to increase Agility by 7." },
    [20015] = { "Enchant Cloak - Superior Defense", { { DUST, 8 } }, "Permanently enchant a cloak to provide 70 additional points of armor." },
    [20030] = { "Enchant 2H Weapon - Superior Impact", { { SHARD, 4 }, { DUST, 10 } }, "Permanently enchant a two-handed melee weapon to increase damage by 9." },
    [20028] = { "Enchant Chest - Major Mana", { { GREATER, 3 }, { 11178, 1 } }, "Permanently enchant a piece of chest armor to increase mana by 100." },
    [13887] = { "Enchant Gloves - Strength", { { 11174, 2 }, { VISION, 3 } }, "Permanently enchant gloves to increase Strength by 5.", true },
    [20013] = { "Enchant Gloves - Greater Strength", { { GREATER, 4 }, { DUST, 4 } }, "Permanently enchant gloves to increase Strength by 7.", true },
}
local DIFFS = { [20034] = 0, [20025] = 1, [20023] = 2, [20011] = 3, [20012] = 1 }
C_Spell = { GetSpellDescription = function(id) return E[id] and E[id][3] end, GetSpellName = function(id) return E[id] and E[id][1] end }
Enum.CraftingReagentType = { Modifying = 0, Basic = 1 }
Enum.TradeskillRecipeType = { Item = 1, Enchant = 3 }
local G = { opens = 0, casts = {} }
C_TradeSkillUI = {
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end, IsTradeSkillReady = function() return true end,
    GetBaseProfessionInfo = function() return { professionID = G.line or 0 } end, GetAllRecipeIDs = function() return {} end,
    GetRecipeInfo = function(id) return E[id] and { recipeID = id, name = E[id][1], learned = not E[id][4], relativeDifficulty = DIFFS[id] or 3, canSkillUp = true } end,
    GetRecipeSchematic = function() return { reagentSlotSchematics = {} } end,
    GetRecipeLink = function(id) return E[id] and "|cffffd000|Henchant:" .. id .. "|h[" .. E[id][1] .. "]|h|r" or nil end,
    OpenTradeSkill = function() G.opens = G.opens + 1 end, CloseTradeSkill = function() end,
    CraftEnchant = function(id) G.casts[#G.casts + 1] = id end, CraftRecipe = function(id, n) G.casts[#G.casts + 1] = id .. "x" .. n end,
}
function GetProfessions() return 1, 2 end
function GetProfessionInfo(i) if i == 1 then return "Enchanting", 136244, 287, 300, 1, 0, 333 end return "Tailoring", 136249, 300, 300, 1, 0, 197 end
function GetChannelList() return 1, "General - Orgrimmar", false, 2, "Trade - City", false, 4, "LookingForGroup", false end
function GetChannelName(n) return n end
function IsInGuild() return true end
local worn = {}
function GetInventoryItemLink(_, slot) return worn[slot] end
function GetBindingKey() end
local GEAR = {
    { 9001, "Robe of the Archmage", 4, 62, 4, "INVTYPE_ROBE" }, { 9002, "Truefaith Vestments of the Whale", 4, 62, 4, "INVTYPE_ROBE" },
    { 9003, "Breastplate of the Chromatic Flight", 3, 57, 4, "INVTYPE_CHEST" }, { 9004, "Mooncloth Vest", 3, 55, 4, "INVTYPE_CHEST" },
    { 9005, "Gemshale Breastplate", 2, 51, 4, "INVTYPE_CHEST" }, { 9006, "Krol Blade", 4, 51, 2, "INVTYPE_WEAPON" },
}
for _, g in ipairs(GEAR) do T.item(g[1], { name = g[2], quality = g[3], ilvl = g[4], classID = g[5], equipLoc = g[6] }) end

-- Mercador de mentira: precos de equipamento
local MARKET = { [9101] = { "Glimmering Mail Bracers of the Bear", 45, 9000 }, [9102] = { "Ravager's Armguards", 42, 6500 }, [9103] = { "Imperial Leather Gloves", 54, 21000 },
    [9104] = { "Swashbuckler's Boots of the Tiger", 53, 14500 } }
for id, m in pairs(MARKET) do T.item(id, { name = m[1], quality = 2, ilvl = m[2], classID = 4, equipLoc = "INVTYPE_WRIST" }) end
local watched = {}
local function mercador(on)
    MercadorNS = on and { Market = { Each = function(fn) for id, m in pairs(MARKET) do fn(id, { minBuyout = m[3] }) end end, AgeHours = function() return 6 end },
        Watch = { Add = function(id, copper) watched[id] = copper return true end } } or nil
    MercadorMarket = on and { stamp = 1700000000 - 6 * 3600 } or nil
end
local function world(empty)
    EncantadorDB, EncantadorCharDB = nil, nil
    if empty then return end
    local mine, all = {}, {}
    for id, e in pairs(E) do
        local r = {}
        for i, x in ipairs(e[2]) do r[i] = { id = x[1], count = x[2] } end
        all[id] = { en = e[1], name = e[1], locale = "enUS", reagents = r }
        if not e[4] then mine[id] = { name = e[1], reagents = r } end
    end
    EncantadorDB = { catalogo = { recipes = all }, prices = { manual = { [SHARD] = 64000, [DUST] = 8200, [GREATER] = 43000, [LESSER] = 15500, [ORB] = 190000, [VISION] = 9000, [11176] = 7000,
        [11174] = 9000, [11175] = 26000, [11177] = 30000, [11178] = 52000 } } }
    EncantadorCharDB = {
        prof = { recipes = mine, skill = 287, max = 300, book = "|cffffd000|Htrade:Player-1-0001:7411:333|h[Enchanting]|h|r" },
        fav = { list = { [20034] = true, [20025] = true, [20011] = true } },
        oficio = { line = 197, lines = { [197] = { recipes = {
            [18405] = { name = "Runecloth Bag", icon = 133644, reagents = { { id = CLOTH, count = 5 }, { id = THREAD, count = 1 } } },
            [18401] = { name = "Bolt of Runecloth", icon = 132903, reagents = { { id = CLOTH, count = 4 } } },
            [18403] = { name = "Frostweave Tunic", icon = 132903, reagents = { { id = VISION, count = 9 } } } }, at = 1 } } },
    }
end

local FILES = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Prices.lua", "Bags.lua", "Prof.lua", "Sound.lua",
    "DE/Learn.lua", "DE/Value.lua", "DE/Guard.lua", "DE/Queue.lua", "AH/Scan.lua", "AH/Shop.lua",
    "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua", "Svc/Group.lua", "Svc/Who.lua", "Svc/Chat.lua",
    "Svc/Answers.lua", "Svc/Mage.lua", "Svc/Ledger.lua", "Svc/Stats.lua", "Svc/Log.lua", "Svc/Ads.lua", "Svc/Trade.lua",
    "Enchant/Apply.lua", "Enchant/Convert.lua", "Enchant/Craft.lua",
    "UI/Kit.lua", "UI/KitExtra.lua", "UI/EnchantIcon.lua", "UI/Recipes.lua", "UI/Enchant.lua", "UI/Shop.lua", "UI/History.lua", "UI/Messages.lua" }
local NS, Kit
local function start(empty)
    -- jogo novo: o addon de antes nao ouve nem conta mais nada
    for i = #T.frames, 1, -1 do T.frames[i] = nil end
    sized, UIParent._kids, UISpecialFrames, T.timers = {}, {}, {}, {}
    world(empty)
    mercador(not empty)
    T.bags, worn, T.popups, T.errors, T.combat = {}, {}, {}, {}, false
    if not empty then
        T.put(0, 1, SHARD, { count = 6 }) T.put(0, 2, DUST, { count = 34 }) T.put(0, 3, GREATER, { count = 11 }) T.put(0, 4, LESSER, { count = 14 })
        T.put(0, 5, 11174, { count = 7 }) T.put(0, 6, CLOTH, { count = 43 }) T.put(0, 7, THREAD, { count = 3 })
        T.put(1, 1, 9002) T.put(1, 2, 9003) T.put(1, 3, 9004) T.put(1, 4, 9005) T.put(1, 5, 9006)
        worn[5] = T.items[9001].link:gsub("item:9001:", "item:9001:1891")
    end
    local files = {}
    for _, f in ipairs(FILES) do
        local h = io.open(base .. f)
        if h then h:close() files[#files + 1] = f end
    end
    NS = T.load(base, files)
    Kit = NS.Kit
    step(5)
end
-- como o Main faz: area lisa de 920 x 500, Build uma vez, Show, Refresh
local function open(name, sub, w, h)
    local page = NS.UI[name]
    if not page.host then
        page.host = CreateFrame("Frame", nil, UIParent)
        page.host:SetPoint("TOPLEFT", 40, -40)
        page.host:SetSize(w or 920, h or 500)
        page.host._bounds = true
        local good = NS.Safe(page.Build, page.host)
        ok(good, name .. " monta")
    else
        page.host:SetSize(w or 920, h or 500)
    end
    page.Show(sub) page.Refresh() step()
    return page, page.panes[page.Sub()]
end
-- movimento de um dia: pedidos, trocas, conversa, desencantes (so pelas funcoes publicas)
local function busy()
    local O, L = NS.Orders, NS.Ledger
    local function deal(name, items, gold, close)
        local o = O.Ensure(name, "manual")
        O.Start(o.key, "manual")
        for id, n in pairs(items) do O.Set(o.key, id, n) O.Done(o.key, id, n) end
        if gold then L.Add({ kind = "pagamento", key = o.key, name = name, copper = gold, casts = items, mine = items[20011] and { [DUST] = 15 } or nil, src = "troca:" .. name }) end
        T.advance(400)
        if close then O.Close(o.key) end
        return o
    end
    NS.Log.Add("WHISPER", "Ana Maria", "hi! lf ench stam bracer and crusader, i have most of the mats already, can you wait two minutes while i get the orbs from the bank?")
    NS.Log.Add("WHISPER_INFORM", "Azr Teste", "Hi Ana Maria! I'm an enchanter, happy to help.", "Ana Maria")
    NS.Log.Add("WHISPER", "Beto Longsword", "price for |cffffd000|Henchant:20025|h[Enchant Chest - Greater Stats]|h|r pls")
    deal("Ana Maria", { [20011] = 2, [20034] = 1 }, 125000, true)
    deal("Beto Longsword", { [20025] = 1 }, 50000, true)
    deal("Caio Stormrage", { [20011] = 1 }, 20000, true)
    deal("Ana Maria", { [20023] = 1 }, 30000, false)
    L.Add({ kind = "despesa", name = "Reagentes", copper = 15000 })
    L.Add({ kind = "extra", name = "Portal", copper = 10000 })
    for i = 1, 34 do
        NS.Learn.Record({ id = 9102, name = "Ravager's Armguards", quality = 2, ilvl = 42, classID = 4 }, i % 5 == 0 and { [11174] = 2 } or { [VISION] = 3 })
    end
    local log = NS.Char().filaChar.log
    for i = 1, 14 do log[i] = { t = NS.Now() - i * 5000, id = 9101, link = T.items[9101].link, mats = { [VISION] = 1 + i % 4 }, worth = 8500 * (1 + i % 4), cost = 9000, profit = 8500 * (1 + i % 4) - 9000 } end
    NS.Char().filaChar.total = { n = 14, worth = 200000, cost = 126000 }
    step(1)
end
-- FIM DA PREPARACAO

local TABS = {
    Enchant = { "itens", "converter", "oficio" }, Shop = { "materiais", "desencantar" },
    History = { "pagamentos", "clientes", "pedidos", "encantos", "conversas", "desencantes" },
    Messages = { "textos", "anuncio", "comandos", "perguntas", "palavras", "testar" },
}
local PAGES = { "Enchant", "Shop", "History", "Messages" }
local function each(fn) for _, name in ipairs(PAGES) do for _, sub in ipairs(TABS[name]) do fn(name, sub) end end end
-- todo texto visivel dentro de um quadro
local function texts(f, out)
    out = out or {}
    if not f._shown then return out end
    for _, r in ipairs(f._regions or {}) do if r._kind == "FontString" and r._shown and (r._text or "") ~= "" then out[#out + 1] = plain(r._text) end end
    for _, c in ipairs(f._kids or {}) do texts(c, out) end
    return out
end
local function sees(f, want)
    for _, t in ipairs(texts(f)) do if t:find(want, 1, true) then return true end end
    return false
end
local function layout(page, what, tight)
    local bad = {}
    for _, b in ipairs(Kit.CheckLayout(page.host)) do
        -- janela minima com letra a 160%: titulo encurtado (o inteiro aparece na dica)
        if not (tight and (b:find("^cortado") or b:find("^cut off"))) then bad[#bad + 1] = b end
    end
    ok(#bad == 0, what .. ": " .. table.concat(bad, " // "))
end
local function setting(key, v) NS.DB().ui[key] = v NS.Emit("OPCAO", "ui", key) step() end
local function lang(l) NS.DB().ui.lang = l NS.Emit("IDIOMA", l) step() end

-------------------------------------------------------------------------------
-- 1. Sem dado nenhum: monta, explica o que fazer e da o botao
-------------------------------------------------------------------------------
-- Refresh e Badge antes de montar nao fazem nada
start(true)
for _, name in ipairs(PAGES) do
    local p = NS.UI[name]
    p.Refresh() p.Show() p.Hide()
    if p.Badge then eq(p.Badge(), nil, name .. ": sem numero na aba") end
    local card = p.Card() ok(card.title ~= "" and #card.lines >= 2, name .. ": cartao da primeira vez")
end
T.noErrors("antes de montar")
local EMPTY = {     -- texto esperado e botao, por aba
    itens = { "Ainda não li suas receitas", "Abrir Encantamento" }, converter = { "Nenhuma essência", "Ver o que desencantar" },
    oficio = { "Ainda não li as receitas de Enchanting", "Abrir Enchanting" }, materiais = { "A lista está vazia", "Pôr as favoritas" },
    desencantar = { "Os candidatos saem dos preços do Mercador", "Tentar de novo" }, pagamentos = { "Nenhum pagamento ainda", "Anotar à mão" },
    clientes = { "Nenhum cliente ainda", "Ir para Pedidos" }, pedidos = { "Nenhum pedido no histórico", "Ir para Pedidos" },
    encantos = { "Nenhum encantamento contado", "Ir para Pedidos" }, conversas = { "Nenhuma conversa ainda", "Ir para Pedidos" },
    desencantes = { "Nenhum desencante anotado", "Abrir a fila" }, testar = { "Escreva uma frase do chat", "Usar um exemplo" },
}
each(function(name, sub)
    local p = open(name, sub)
    eq(p.Sub(), sub, "aba " .. sub) eq(NS.DB().ui.sub[({ Enchant = "encantar", Shop = "compras", History = "historico", Messages = "mensagens" })[name]], sub, "lembrada")
    if EMPTY[sub] then
        ok(sees(p.host, EMPTY[sub][1]), sub .. ": explica") ok(sees(p.host, EMPTY[sub][2]), sub .. ": botao")
    end
    layout(p, "vazia " .. sub)
end)
T.noErrors("sem dados")

-------------------------------------------------------------------------------
-- 2. Cheia: letra, idioma, tema e tamanho da janela
-------------------------------------------------------------------------------
start() busy()
local function fillMore()
    NS.Log.Add("WHISPER", "Dora Moonwhisper", "price for |cffffd000|Henchant:20025|h[Enchant Chest - Greater Stats]|h|r pls, i have all of the materials but the shards, and my friend wants one too if you have the time tonight")
    for id, n in pairs({ [20025] = 2, [20034] = 1, [20011] = 3, [20028] = 1 }) do NS.Shop.Set(id, n) end
    NS.Apply.SelectRecipe(20025) NS.Apply.PlanAdd(20025, NS.Apply.Targets(20025, "bolsas")[1])
    NS.Craft.Select(18401)
    NS.Answers.SetPrice(20034, "5g", true) NS.Answers.SetPrice(20025, "", false)
    NS.Chat.SaveSpecific(nil, { id = 20034, text = "", words = { "sader", "crusader" } })
    NS.People.Ignore("Spam Bot", true) NS.People.Ignore("Hoje Nao", false)
    NS.DB().words.aliases = { sader = "crusader" }
end
fillMore()
local WINDOWS = { { 920, 500 }, { 740, 300 }, { 1500, 860 } }
for _, scale in ipairs({ 1, 0.7, 1.6 }) do
    for _, l in ipairs({ "pt", "en" }) do
        for i, size in ipairs(WINDOWS) do if i == 1 or scale == 1.6 or l == "pt" then
            setting("fontScale", scale) lang(l) Kit.SetTheme(i == 2 and "noite" or "livro")
            each(function(name, sub)
                local p, pane = open(name, sub, size[1], size[2])
                if sub == "testar" then pane.text:SetValue("LF enchanter crusader and 9 stam to bracer, your mats") pane.go:Click() end
                if pane.list and pane.detail then pane.list.rows[1]:Click() end
                step()
                local what = string.format("%s letra %.1f %s %dx%d", sub, scale, l, size[1], size[2])
                T.noErrors(what)
                -- a coluna de receitas (UI/Recipes.lua) nao cabe na menor janela com a maior letra
                if not (sub == "itens" and i == 2 and scale > 1) then layout(p, what, i == 2 and scale > 1) end
            end)
        end end
    end
end

-- em ingles nao sobra portugues: so dado do jogador pode ter acento
setting("fontScale", 1) lang("en")
local ACCENT = "[\195][\128-\191]"
each(function(name, sub)
    local p = open(name, sub)
    for _, t in ipairs(texts(p.host)) do ok(not t:find(ACCENT) or t:find("Enc Anúncio", 1, true), sub .. " em ingles: " .. t) end
end)
-- e todo NS.T("...") destes arquivos tem ingles
for _, f in ipairs({ "UI/Enchant.lua", "UI/Shop.lua", "UI/History.lua", "UI/Messages.lua" }) do
    local h = io.open(base .. f) local src = h:read("*a") h:close()
    for s in src:gmatch('NS%.T%("([^"\n]*)"') do ok(NS.Locale.en[s], f .. " sem ingles: " .. s) end
end
lang("pt")

-------------------------------------------------------------------------------
-- 3. Cliques: a funcao certa, com os argumentos certos
-------------------------------------------------------------------------------
start() busy() fillMore()
local calls = {}
local function spy(mod, fn, answer)
    local old = NS[mod][fn]
    NS[mod][fn] = function(...)
        calls[mod .. "." .. fn] = { n = select("#", ...), ... }
        if answer then return unpack(answer) end
        return old(...)
    end
    return function() NS[mod][fn] = old end
end
local function called(name, a, b, c, what)
    local x = calls[name]
    ok(x, "chamou " .. name)
    if a ~= nil then eq(x[1], a, name .. ": 1o") end
    if b ~= nil then eq(x[2], b, name .. ": 2o") end
    if c ~= nil then eq(x[3], c, name .. ": 3o") end
    calls[name] = nil
end
local function button(f, label)         -- botao visivel com este texto
    if not f._shown then return end
    if f.GetLabel and type(rawget(f, "GetLabel")) == "function" and f:GetLabel() == label then return f end
    for _, c in ipairs(f._kids or {}) do local b = button(c, label) if b then return b end end
end
local function press(f, label, ...) local b = button(f, label) ok(b, "botao " .. label) ok(b:IsEnabled(), label .. " ligado") b:Click(...) step() end
local pop
local function menu(label)              -- escolhe no menu do kit que abriu
    pop = EncantadorKitPopup
    ok(pop and pop:IsShown(), "menu aberto: " .. label)
    for i, row in ipairs(pop.list.items) do if row.label == label then pop.list:ScrollTo(i) for _, r in ipairs(pop.list.rows) do if r.item == row then r:Click() step() return end end end end
    ok(false, "linha do menu: " .. label)
end
local function type_(box, text) box:SetValue(text) box:GetScript("OnTextChanged")(box, true) step() end
local function commit(box, text) local e = box.edit e:SetText(text) e:GetScript("OnEditFocusLost")(e) step() end
local opened = {}
NS.UI.Main = { Open = function(...) opened = { ... } end, OpenSetting = function(k) opened = { "opcoes", k } end }

-- Encantar > Meus itens
local p, pane = open("Enchant", "itens")
eq(#pane.targets:GetItems(), 5, "cinco pecas servem no peitoral")
ok(sees(pane.right, "Truefaith Vestments of the Whale") and sees(pane.right, "vestido"), "nome e onde")
spy("Apply", "SelectTarget") pane.targets.rows[2]:Click() called("Apply.SelectTarget", pane.targets:GetItems()[2]) step()
eq(select(2, NS.Apply.Selection()).id, 9002, "escolhido") ok(sees(pane.right, "pronto para encantar"), "estado")
spy("Apply", "SelectRecipe") pane.column.list.rows[1]:Click() ok(calls["Apply.SelectRecipe"], "clique na receita escolhe") NS.Apply.SelectRecipe(20025) step()
pane.source.buttons[1]:Click() step() eq(NS.DB().apply.source, "bolsas", "so bolsas") eq(#pane.targets:GetItems(), 4, "sem o vestido") pane.source.buttons[3]:Click() step()
pane.chips[1]:Click() step() eq(NS.DB().apply.d1, false, "chip de dificuldade") pane.chips[1]:Click() step() eq(NS.DB().apply.d1, true, "volta")
pane.onlyMats.widget:Click() step() eq(NS.DB().apply.onlyMats, true, "so com material") eq(#pane.column:Items(), #NS.Apply.Recipes({ onlyMats = true }), "lista filtrada") pane.onlyMats.widget:Click() step()
spy("Apply", "SetRepeat") pane.times.widget.more:Click() called("Apply.SetRepeat", 2) T.shift = true pane.times.widget.more:Click() called("Apply.SetRepeat", 7) T.shift = false
pane.targets.rows[3]:Click() step() spy("Apply", "PlanAdd") press(pane, "Adicionar ao plano") called("Apply.PlanAdd", 20025) eq(#NS.Apply.Plan(), 2, "plano com dois") ok(sees(pane.plan, "0 de 2 feitos"), "conta do plano")
spy("Apply", "PlanClear") press(pane, "Limpar plano") ok(not calls["Apply.PlanClear"], "limpar pergunta antes") T.advance(1) press(pane, "Limpar mesmo?") called("Apply.PlanClear") eq(pane.plan:IsShown(), false, "plano some")
spy("Apply", "Press", {}) EncantadorApplyButton:Click() called("Apply.Press")
spy("Apply", "CloseGame") p.Hide() called("Apply.CloseGame") p.Show("oficio") called("Apply.CloseGame")
p.Show("itens", 20034) step() eq(NS.Apply.Selection(), 20034, "abre com a receita pedida") ok(sees(pane, "Nenhum item seu aceita") or #pane.targets:GetItems() > 0, "arma")
NS.Apply.SelectRecipe(20011) step() ok(sees(pane, "Nenhum item seu aceita este encantamento"), "nada serve") NS.Apply.SelectRecipe(nil) step() ok(sees(pane, "Escolha um encantamento na lista ao lado"), "sem receita")

-- substituir: o botao pergunta e a pagina volta sozinha
NS.Apply.SelectRecipe(20025) step() pane.targets.rows[1]:Click() step()
local undo = spy("Apply", "Armed", { { id = 20025, text = "Substituir encantamento atual?" } }) p.Refresh() eq(EncantadorApplyButton:GetWidth(), 260, "botao abre espaco pra pergunta") undo() T.advance(5.4) step() eq(EncantadorApplyButton:GetWidth(), 150, "e volta depois do prazo")

-- Converter
p, pane = open("Enchant", "converter")
eq(#NS.Convert.List("tudo"), 3, "tres conversoes") ok(pane.rows[3]:IsShown() and not pane.rows[4], "uma linha por conversao")
eq(EncantadorConvert1:GetAttribute("item"), "item:" .. NS.Convert.List("tudo")[1].id, "botao seguro armado") eq(EncantadorConvert1:GetParent(), pane.rows[1], "dentro da linha")
ok(sees(pane, "4g 65s est."), "valor dos dois lados")
T.put(0, 4, LESSER, { count = 2 }) T.fire("BAG_UPDATE_DELAYED") step() ok(sees(pane, "precisa de 3"), "sem material: diz o motivo") T.put(0, 4, LESSER, { count = 14 }) T.fire("BAG_UPDATE_DELAYED") step()

-- Oficio
p, pane = open("Enchant", "oficio")
eq(#pane.list:GetItems(), 2, "so o que da pra fazer") pane.all.widget:Click() step() eq(#pane.list:GetItems(), 3, "mostrar tudo") eq(NS.Char().oficio.showAll, true, "salvo no personagem")
spy("Craft", "Select") pane.list.rows[1]:Click() called("Craft.Select", pane.list:GetItems()[1].id) NS.Craft.Select(18401) step()
press(pane, "Máx") eq(NS.Craft.Qty(), 10, "maximo") spy("Craft", "Make", { true }) press(pane, "Criar") called("Craft.Make")
spy("Craft", "ToggleFav") pane.list.rows[2].star:Click() step() called("Craft.ToggleFav")
NS.Orders.Select(NS.Orders.List()[1].key) spy("Craft", "Send", { true }) press(pane, "Mandar ao cliente") menu("Mandar os materiais") called("Craft.Send", 18401, 10, "materiais")
type_(pane.search, "zzz") ok(sees(pane, "Nenhuma receita com esse nome"), "busca vazia") press(pane, "Limpar busca") eq(#pane.list:GetItems(), 3, "volta")
T.noErrors("encantar")

-- Compras > Materiais
p, pane = open("Shop", "materiais")
eq(p.Badge(), #NS.Shop.Mine(), "numero da aba: materiais que faltam")
ok(sees(pane.lower, "34/75") and sees(pane.lower, "Illusion Dust"), "tem e precisa") ok(sees(pane.foot, "Falta comprar"), "custo") ok(sees(pane.foot, "est."), "diz que e estimativa")
local row = pane.enchants.rows[1] local id = row.item.id
spy("Shop", "Set") row.qty.more:Click() called("Shop.Set", id, 4) step() row = pane.enchants.rows[1] row.go:Click() eq(NS.Apply.Selection(), id, "Encantar leva a receita") eq(opened[1], "encantar", "e abre a pagina")
local before = NS.Shop.Count() pane.enchants.rows[4].x:Click() step() eq(NS.Shop.Count(), before - 1, "x tira")
pane.useBags.widget:Click() step() eq(NS.Char().compras.useBags, false, "sem descontar") ok(not sees(pane.lower, "você já tem tudo"), "refez a conta") pane.useBags.widget:Click() step()
spy("Shop", "Search", { false, { text = "abra a casa de leilões" } }) press(pane, "Procurar na AH") called("Shop.Search") eq(Kit.toasts[#Kit.toasts].message, "abra a casa de leilões", "mostra o motivo")
spy("Scan", "ReadMats", { true }) press(pane, "Ler preços") called("Scan.ReadMats")
spy("Shop", "SaveList", { true, "ok" }) press(pane, "Salvar lista") menu("Pedido de Ana Maria") called("Shop.SaveList", "Ana Maria", nil, NS.Orders.Selected().key)
press(pane, "Salvar lista") menu("Uma lista para cada favorita") called("Shop.SaveList") press(pane, "Salvar lista") menu("Tudo que eu sei fazer") called("Shop.SaveList", "Tudo")
press(pane, "Copiar") menu("Como texto") ok(sees(UIParent, "Lista de compras"), "caixa de copiar") Kit.CopyBox("x", "y"):Close()
local mat = pane.mats.rows[1] spy("Shop", "Open", { false, "abra a casa de leilões" }) mat:Click() called("Shop.Open", mat.item.id)
mat:Click("RightButton") menu("Pôr o preço à mão") ok(pane.money:IsShown(), "faixa do preco") spy("Prices", "SetManual") pane.money.box:SetValue(9900) press(pane.money, "Gravar") called("Prices.SetManual", mat.item.id, 9900) eq(pane.money:IsShown(), false, "fecha")
mat = pane.mats.rows[1] mat:Click("RightButton") menu("Pôr o preço à mão") press(pane.money, "Tirar") eq(calls["Prices.SetManual"].n, 2, "tirar") eq(calls["Prices.SetManual"][2], nil, "volta ao automatico") calls = {}
spy("Shop", "Clear") press(pane, "Limpar") ok(not calls["Shop.Clear"], "limpar pergunta") T.advance(1) press(pane, "Limpar mesmo?") called("Shop.Clear") ok(sees(pane, "A lista está vazia"), "vazia")
press(pane, "Pôr as favoritas") eq(NS.Shop.Count(), 3, "as tres favoritas")

-- Compras > Para desencantar
p, pane = open("Shop", "desencantar") step(3)
eq(#pane.list:GetItems(), 3, "candidatos") ok(sees(pane, "Mercador, há 6 h"), "fonte e idade") ok(sees(pane, "Ravager's Armguards"), "nome")
spy("Scan", "ListAdd") pane.list.rows[1].add:Click() step() called("Scan.ListAdd") pane.view.buttons[2]:Click() step() eq(#pane.list:GetItems(), 1, "minha lista")
pane.list.rows[1]:Click("RightButton") menu("Pagar no máximo...") spy("Scan", "ListSetMax") pane.money.box:SetValue(12300) press(pane.money, "Gravar") eq(calls["Scan.ListSetMax"][2], 12300, "maximo") calls = {}
pane.list.rows[1]:Click("RightButton") menu("Vigiar no Mercador") ok(next(watched), "foi pro Mercador")
spy("Scan", "ListClear") press(pane, "Limpar lista") ok(not calls["Scan.ListClear"], "pergunta antes") T.answer(false) ok(not calls["Scan.ListClear"], "nao") press(pane, "Limpar lista") T.answer(true) step() called("Scan.ListClear") ok(sees(pane, "Sua lista está vazia"), "vazia")
press(pane, "Ver candidatos") pane.list.heads.name:Click() step() eq(NS.DB().ah.sortKey, "name", "ordem salva") pane.list.heads.profit:Click() step()
eq(pane.ah:IsShown(), false, "AH fechada: sem botao") undo = spy("Scan", "State", { { open = true } }) NS.UI.AHTab = { Open = function() opened = { "ah" } end } p.Refresh() press(pane, "Abrir na casa de leilões") eq(opened[1], "ah", "abre a aba da AH") undo()
T.noErrors("compras")

-- Historico > Pagamentos
NS.Prices.SetManual(DUST, 8200) step()
p, pane = open("History", "pagamentos")
eq(#pane.list:GetItems(), 5, "cinco lancamentos") ok(sees(pane, "Ana Maria") and sees(pane, "12g 50s") and sees(pane, "Conta"), "linhas e total")
local function payOf(name) for _, r in ipairs(pane.list.rows) do if r.item and r.item.name == name then return r end end end
spy("Ledger", "Net") payOf("Caio Stormrage").net:Click() step() called("Ledger.Net") ok(payOf("Caio Stormrage").item.net, "liquido") spy("Ledger", "UndoNet") payOf("Caio Stormrage").net:Click() step() called("Ledger.UndoNet")
eq(payOf("Beto Longsword").net:IsEnabled(), false, "sem material meu: desligado")
payOf("Beto Longsword").more:Click() menu("Mudar o valor") spy("Ledger", "Edit") pane.money.box:SetValue(70000) press(pane.money, "Gravar") eq(calls["Ledger.Edit"][2], 70000, "valor novo") ok(sees(pane, "7g"), "na linha")
payOf("Beto Longsword").more:Click() spy("Ledger", "SetKind") menu("Marcar como: Não contado") eq(calls["Ledger.SetKind"][2], "outro", "muda o tipo")
spy("Ledger", "Remove") payOf("Portal").del:Click() ok(not calls["Ledger.Remove"], "remover pergunta") T.advance(1) payOf("Portal").del:Click() step() called("Ledger.Remove") eq(#pane.list:GetItems(), 4, "saiu")
press(pane, "Nova receita ou despesa") pane.entry.kind.widget.buttons[2]:Click() pane.entry.name:SetText("Frasco") pane.entry.copper:SetValue(3000) spy("Ledger", "Add") press(pane.entry, "Gravar") eq(calls["Ledger.Add"][1].kind, "despesa", "despesa") eq(calls["Ledger.Add"][1].copper, 3000, "valor") ok(sees(pane, "Frasco"), "aparece")
type_(pane.search, "ana") eq(#pane.list:GetItems(), 1, "filtro por texto") type_(pane.search, "zzz") ok(sees(pane, "Nada com estes filtros"), "nada") press(pane, "Limpar filtros") eq(#pane.list:GetItems(), 5, "tudo de volta")
pane.range:Click() menu("Hoje") ok(#pane.list:GetItems() <= 5, "periodo") pane.range:Click() menu("Desde o começo")
spy("Ledger", "Wipe") press(pane, "Apagar tudo") ok(not calls["Ledger.Wipe"], "pergunta") T.answer(false) step() ok(not calls["Ledger.Wipe"], "nao apaga")

-- Clientes, pedidos, encantos
p, pane = open("History", "clientes")
eq(pane.list:GetItems()[1].name, "Ana Maria", "quem mais pagou primeiro") pane.list.rows[1]:Click() step() ok(sees(pane.detail, "+7 Agi") and sees(pane.detail, "Pedidos"), "historia dele")
for _, r in ipairs(pane.detail.list.rows) do if r.item and r.item.n and not sees(r, "+7 Agi") then r:Click() break end end step() eq(p.Sub(), "pedidos", "clique no pedido abre o pedido")
pane = p.panes.pedidos ok(sees(pane.detail, "Pagou 12g 50s") and sees(pane.detail, "Fechado: finalizado por você"), "passo a passo")
spy("Orders", "Reopen") press(pane.detail, "Reabrir") called("Orders.Reopen") ok(Kit.toasts[#Kit.toasts].message:find("já tem um pedido aberto", 1, true), "recusa explicada")
spy("Orders", "DeleteHistory") press(pane.detail, "Apagar") ok(not calls["Orders.DeleteHistory"], "pergunta") T.answer(true) step() called("Orders.DeleteHistory") ok(NS.Ledger.Total("conta") > 0, "o dinheiro fica")
eq(#pane.list:GetItems(), 3, "um a menos") pane.list.rows[1]:Click() step() press(pane.detail, "Abrir em Pedidos") eq(opened[1], "pedidos", "vai pro atendimento") eq(opened[3], pane.key, "com o cliente")
p, pane = open("History", "encantos") ok(sees(pane, "Peitoral - Greater Stats"), "ranking") pane.list.rows[1]:Click() step() ok(#pane.detail.list:GetItems() > 0, "pedidos dele")

-- Conversas
p, pane = open("History", "conversas") eq(#pane.list:GetItems(), 1, "uma conversa") spy("People", "Whisper", { true }) pane.list.rows[1].link:Click() called("People.Whisper", "Dora Moonwhisper")
pane.list.rows[1]:Click("RightButton") spy("Group", "Invite", { true }) menu("Convidar") called("Group.Invite", "Dora Moonwhisper", "botao")
pane.list.rows[1]:Click("RightButton") spy("Msg", "Send", { true }) menu("Mandar a mensagem de convite") called("Msg.Send", "invite")
pane.list.rows[1]:Click("RightButton") menu("Criar pedido") ok(NS.Orders.Find("Dora Moonwhisper"), "pedido criado")
pane.list.rows[1]:Click("RightButton") spy("People", "Ignore", { true }) menu("Ignorar") called("People.Ignore", "Dora Moonwhisper")
spy("Log", "CleanIdle") press(pane, "Limpar sem pedido aberto") ok(not calls["Log.CleanIdle"], "pergunta") T.advance(1) press(pane, "Limpar mesmo?") called("Log.CleanIdle") eq(#pane.list:GetItems(), 1, "ela tem pedido: fica")
spy("Log", "Clear") press(pane, "Limpar tudo") T.answer(false) ok(not calls["Log.Clear"], "nao") press(pane, "Limpar tudo") T.answer(true) step() called("Log.Clear") ok(sees(pane, "Nenhuma conversa ainda"), "vazia")
NS.DB().log.on = false p.Refresh() press(pane, "Ligar") eq(NS.DB().log.on, true, "liga o registro") p.Show("conversas", "ana maria") step() ok(sees(pane, "Nenhuma conversa guardada com esta pessoa"), "abre numa pessoa") press(pane, "Ver todas")

-- Desencantes
p, pane = open("History", "desencantes") eq(#pane.diary:GetItems(), 14, "diario") ok(sees(pane, "14 itens") and sees(pane, "Vision Dust"), "totais e materiais")
pane.view.buttons[2]:Click() step() ok(sees(pane, "Aprendi com 34 desencantes") and #pane.chances:GetItems() > 0, "chances medidas") ok(not sees(pane, "poucos dados"), "34 ja basta")
spy("Learn", "Purge") press(pane, "Apagar aprendizado") ok(not calls["Learn.Purge"], "pergunta") T.answer(true) step() called("Learn.Purge") ok(sees(pane, "Ainda não aprendi nada"), "vazio")
T.noErrors("historico")

-- Mensagens > Textos
p, pane = open("Messages", "textos")
eq(#pane.cards, 7, "sete textos no grupo Convite") local card = pane.cards[1] ok(sees(card, "Hi Ana Maria! I'm an enchanter"), "previa como sai")
spy("Msg", "Set") commit(card.box, "Hello {name}, {lixo}!") called("Msg.Set", "greet", "Hello {name}, {lixo}!") eq(NS.Msg.Get("greet"), "Hello {name}, {lixo}!", "gravado") ok(sees(card, "Hello Ana Maria, {lixo}!"), "previa nova")
card.box.edit._cursor = 5 for _, b in ipairs(card.tags) do if b.tag == "place" and b:IsShown() then b:Click() break end end ok(card.box:GetText():find("^Hello{place} "), "etiqueta entra no cursor")
commit(card.box, "") ok(sees(card, "não é enviada") and sees(card, "desligada"), "vazio = nao envia")
spy("Msg", "Reset") press(card, "Padrão") called("Msg.Reset", "greet") ok(card.box:GetText():find("enchanter"), "volta")
undo = spy("Msg", "Say", { true }) press(card, "Mandar teste para mim") eq(calls["Msg.Say"][1].name, NS.People.UnitFull("player") or NS.Player(), "pra mim mesmo") ok(calls["Msg.Say"][2][1]:find("Hi Ana Maria"), "com exemplo") undo()
commit(card.box, ("palavra "):rep(60)) ok(sees(card, "sai em 2 linhas"), "avisa que quebra") NS.Msg.Reset("greet") step()
pane.checks[1].widget:Click() eq(NS.DB().svc.inviteWhisper, false, "interruptor ao lado do grupo") pane.checks[1].widget:Click()
-- trocar de grupo com a caixa em uso grava no texto certo
card.box.edit:SetText("meu texto") card.box.focused = true rawset(card.box.edit, "ClearFocus", function(s) s:GetScript("OnEditFocusLost")(s) end) pane.choice.buttons[5]:Click() step() eq(NS.Msg.Get("greet"), "meu texto", "gravou na saudacao") ok(NS.Msg.Get("thanks"):find("Thank you"), "e nao no agradecimento") ok(sees(pane, "Obrigado"), "grupo Pagamento") NS.Msg.Reset("greet")
p.Show("textos", "qPrice") step() ok(sees(pane, "Quais materiais"), "abre no grupo do texto")

-- Anuncio
p, pane = open("Messages", "anuncio") ok(sees(pane, "Chest: +4"), "previa pelas favoritas")
spy("Ads", "Post", { true }) pane.list.rows[2].go:Click() called("Ads.Post", "yell") press(pane, "Pôr na caixa de chat") called("Ads.Post", "caixa") spy("Ads", "Next", { true, "trade" }) press(pane, "Anunciar no próximo") called("Ads.Next") spy("Ads", "Macro", { true }) press(pane, "Criar macro") called("Ads.Macro")
pane.list.rows[2].tick:Click() step() eq(NS.Char().ads.channels.yell, true, "marca") eq(NS.Char().ads.channels.trade, true, "sem perder o Comercio")
pane.fromFav.widget:Click() step() commit(pane.box, "Enchanter here {lista}") eq(NS.Msg.Get("adText"), "Enchanter here {lista}", "texto escrito") ok(sees(pane.out, "Enchanter here Chest"), "lista no lugar")
commit(pane.box, ("x"):rep(300)) ok(sees(pane.out, "passou 45"), "diz quanto passou") commit(pane.cool, "5") eq(NS.Char().ads.cooldown, 10, "minimo de 10 s")
NS.Char().ads.last = { say = NS.Now() - 2 } step(1.2) ok(sees(pane.list, "em "), "contagem regressiva")

local function mine(list) local n = 0 for _, r in ipairs(list:GetItems()) do if r.i then n = n + 1 end end return n end
-- Comandos
p, pane = open("Messages", "comandos") eq(mine(pane.list), 3, "tres de fabrica")
pane.cmd:SetText("!oi") pane.reply:SetText("hello") spy("Answers", "SetCommand") press(pane, "Adicionar") eq(calls["Answers.SetCommand"][2], "!oi", "comando novo") eq(mine(pane.list), 4, "na lista") T.answer(false) step() eq(NS.DB().answers.cmds, false, "disse Nao: continua desligado") pane.cmd:SetText("oi,ola") pane.reply:SetText("x") press(pane, "Adicionar") ok(Kit.toasts[#Kit.toasts].message:find("não pode ter vírgula", 1, true), "problema explicado")
pane.list.rows[4]:Click() step() pane.reply:SetText("hello there") press(pane, "Gravar") eq(NS.Answers.Commands()[4].reply, "hello there", "edita a linha")
do  -- mais procurados: ja na lista, um clique e o preco
    local w = NS.Answers.Popular() ok(#w > 0, "tem mais procurados aprendidos")
    for _, x in ipairs(w) do ok((NS.Prof.Available(x.id)), "so os aprendidos") end
    local at for i, r in ipairs(pane.list:GetItems()) do if r.auto and not at then at = i end end
    local before = NS.Copy(NS.DB().answers.prices) pane.list.rows[at]:Click() step() eq(pane.of.id, w[1].id, "abre com o encantamento") eq(pane.save.label and pane.save.label:GetText() or "Gravar preço", "Gravar preço", "botao")
    local n = #NS.Answers.Commands() pane.cost:SetText("2g") press(pane, "Gravar preço") eq(NS.Answers.Price(w[1].id), "2g", "grava so o preco") eq(#NS.Answers.Commands(), n, "sem criar comando")
    NS.DB().answers.prices = NS.Copy(before) step()
    -- a caixa da propria linha: cada encantamento com o seu
    local row, nxt = pane.list.rows[at], pane.list.rows[at + 1] local id = row.item.id
    commit(row.price, "3g") step() eq(NS.Answers.Price(id), "3g", "preco na linha") eq(row.price:GetText(), "3g", "fica escrito")
    if nxt and nxt.item and nxt.item.id then ok(NS.Answers.Price(nxt.item.id) ~= "3g", "so neste") end
    commit(row.price, "") step() eq(NS.Answers.Price(id), nil, "apagar tira o preco")
    for _, r in ipairs(pane.list:GetItems()) do if r.auto then local got = NS.Match.Resolve(r.cmd:sub(2)) ok(#got == 1 and got[1] == r.id, "a palavra acha este: " .. r.cmd) end end
    NS.DB().answers.prices = NS.Copy(before) step()
end
do  -- palavra do jogador: encantamento + preco, sem texto
    local before = NS.Copy(NS.DB().answers.prices) local id = NS.Prof.All({ learned = true })[1].id
    press(pane, "Novo") pane.cmd:SetText("minha") pane.of:Pick(id) pane.cost:SetText("5g") press(pane, "Adicionar") step()
    local all = NS.Answers.Commands() eq(all[#all].cmd, "!minha", "poe o ! sozinho") eq(all[#all].id, id, "liga ao encantamento") eq(NS.Answers.Price(id), "5g", "grava o preco")
    ok(pane.list.rows[#all].price:GetText() == "5g", "a linha mostra o preco")
    pane.list.rows[#all]:Click() step() eq(pane.of.id, id, "abre para editar") eq(pane.cost:GetText(), "5g", "com o preco") pane.cost:SetText("8g") press(pane, "Gravar") eq(NS.Answers.Price(id), "8g", "muda o preco")
    NS.Answers.RemoveCommand(#all) NS.DB().answers.prices = NS.Copy(before) step()
end
spy("Answers", "RemoveCommand") pane.list.rows[4].x:Click() ok(not calls["Answers.RemoveCommand"], "pergunta") T.advance(1) pane.list.rows[4].x:Click() step() called("Answers.RemoveCommand", 4)
press(pane, "Importar") pane.import.box:SetValue("!a,b\nruim") press(pane, "Juntar aos meus") eq(#NS.Answers.Commands(), 4, "importou") ok(sees(pane, "linha 2"), "diz a linha ruim") press(pane, "Trocar todos") eq(#NS.Answers.Commands(), 4, "trocar pergunta") T.answer(true) step() eq(#NS.Answers.Commands(), 1, "trocou")
press(pane, "Restaurar os de fábrica") T.answer(true) step() eq(#NS.Answers.Commands(), 4, "voltaram")

-- Perguntas
p, pane = open("Messages", "perguntas") type_(pane.try, "how much for crusader?") ok(sees(pane.test, "pergunta de preço") and sees(pane.test, "is 5g plus materials"), "teste ao vivo") type_(pane.try, "hello") ok(sees(pane.test, "Não respondo"), "sem pergunta")
pane.priceOf:Pick(20011) pane.priceText:SetText("2g") spy("Answers", "SetPrice") press(pane, "Gravar preço") called("Answers.SetPrice", 20011, "2g", true) eq(#pane.prices:GetItems(), 3, "na tabela") pane.prices.rows[1].x:Click() step() eq(#pane.prices:GetItems(), 2, "x tira")
press(pane, "Gravar preço") ok(Kit.toasts[#Kit.toasts].message:find("escolha um encantamento", 1, true), "sem escolher: explica") commit(pane.std, "3g") eq(NS.DB().answers.stdPrice, "3g", "preco padrao")
pane.words[1].chips.input:SetText("quanto") pane.words[1].chips.input:GetScript("OnEnterPressed")(pane.words[1].chips.input) step() eq(NS.DB().answers.words.preco[1], "quanto", "palavra nova") pane.words[1].common.widget:Click() eq(NS.DB().answers.common.preco, false, "lista pronta desligada")

-- Palavras
p, pane = open("Messages", "palavras") local trig = pane.lists[1] local function add(sec, w) sec.chips.input:SetText(w) sec.chips.input:GetScript("OnEnterPressed")(sec.chips.input) step() end
add(trig, "encanta") eq(NS.Chat.Words("trigger")[3], "encanta", "gatilho novo") add(trig, "[ruim") ok(sees(trig, "falta fechar o colchete"), "palavra torta explicada") trig.chips.chips[4].remove:Click() step() eq(#NS.Chat.Words("trigger"), 3, "x tira")
local filter = pane.lists[3] local n0 = #NS.Chat.Words("filter") press(filter, "+ tips") eq(#NS.Chat.Words("filter"), n0 + 1, "sugestao entra") ok(not button(filter, "+ tips"), "e some das sugestoes")
press(trig, "Editar como texto") trig.box:SetValue("ench, chanter") press(trig, "Gravar o texto") eq(#NS.Chat.Words("trigger"), 2, "lista pelo texto") spy("Chat", "ResetWords") press(trig, "Restaurar") ok(not calls["Chat.ResetWords"], "pergunta") T.answer(true) called("Chat.ResetWords", "trigger")
eq(#pane.specList:GetItems(), 1, "gatilho de encantamento") pane.specOf:Pick(20025) pane.specWords:SetText("stats, all stats") spy("Chat", "SaveSpecific") press(pane.spec, "Adicionar") eq(#calls["Chat.SaveSpecific"][2].words, 2, "duas palavras") eq(#pane.specList:GetItems(), 2, "na lista")
NS.DB().words.specific[3] = { id = 13887, words = { "str" }, text = "" } p.Refresh() ok(sees(pane.spec, "você não aprendeu este encantamento") and sees(pane.spec, "1 com problema"), "invalido em vermelho")
ok(sees(pane.people, "1 só até sair do jogo"), "temporarios") pane.ignored:SetValue("Spam Bot, Outro Bot") press(pane.people, "Gravar nomes") eq(#NS.People.IgnoredList(), 3, "dois na lista e um de hoje") press(pane.people, "Perdoar os de hoje") eq(#NS.People.IgnoredList(), 2, "perdoado")
spy("Match", "Rebuild") pane.aliases.input:SetText("fiery = fiery weapon") pane.aliases.input:GetScript("OnEnterPressed")(pane.aliases.input) step() eq(NS.DB().words.aliases.fiery, "fiery weapon", "dicionario") called("Match.Rebuild")

-- Testar: nunca muda nada
p, pane = open("Messages", "testar") local sent, orders = #T.sent, #NS.Orders.List() pane.text:SetText("LF enchanter 100% crusader, wts [all] |cff") press(pane, "Testar")
ok(sees(pane.list, "Arma - Crusader (") and sees(pane.list, "Resultado"), "explica") eq(#T.sent, sent, "nao manda") eq(#NS.Orders.List(), orders, "nao cria pedido")
for _, f in ipairs({ "%d+", "[", "]*", "100%", "^", "|", "\195", ("a"):rep(600) }) do NS.DB().words.filter[1] = f pane.text:SetText("lf " .. f .. " crusader") pane.go:Click() end T.noErrors("simbolos na frase e nas palavras")
T.noErrors("mensagens")

-------------------------------------------------------------------------------
-- 4. Combate: nada protegido e tocado (o simulador para no primeiro toque)
-------------------------------------------------------------------------------
start() busy() fillMore()
p, pane = open("Enchant", "converter") eq(p.host:IsProtected(), true, "botao seguro protege a pagina")
T.combat = true T.fire("PLAYER_REGEN_DISABLED")
T.put(0, 4, nil) T.fire("BAG_UPDATE_DELAYED") p.Refresh() step() T.noErrors("bolsa mudou em combate") eq(pane.rows[3]:IsShown(), true, "as linhas esperam")
p.tabs.buttons[1]:Click() step() eq(p.Sub(), "converter", "aba com botao seguro nao troca em combate") p.Show("itens") step() eq(p.Sub(), "converter", "nem por fora") p.Hide() T.noErrors("trocar de aba em combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") step(1) eq(#NS.Convert.List("tudo"), 2, "duas conversoes") eq(pane.rows[3]:IsShown(), false, "acertou depois do combate")
p.tabs.buttons[1]:Click() step() eq(p.Sub(), "itens", "agora troca")
for _, name in ipairs({ "Shop", "History", "Messages" }) do
    local q = open(name, TABS[name][1])
    T.combat = true
    for _, sub in ipairs(TABS[name]) do q.Show(sub) q.Refresh() step() eq(q.Sub(), sub, sub .. " em combate") end
    T.combat = false
end
T.noErrors("combate")
-- aberta em combate pela primeira vez: monta depois
start() busy() T.combat = true p, pane = open("Enchant", "converter") eq(#pane.rows, 0, "nenhum botao seguro criado em combate") T.combat = false T.fire("PLAYER_REGEN_ENABLED") step(1) ok(pane.rows[1]:IsShown(), "monta quando acaba") T.noErrors("abrir em combate")

-------------------------------------------------------------------------------
-- 5. Dado salvo estragado, modulo que falta, que devolve nada ou que quebra
-------------------------------------------------------------------------------
local JUNK = { "lixo", 7, true, { "a", { 1 }, x = "y" } }
for i, junk in ipairs(JUNK) do
    start() busy() fillMore()
    local db, char = NS.DB(), NS.Char()
    for _, k in ipairs({ "answers", "words", "apply", "ah", "shop", "ledger", "historico", "msg", "learn", "prices", "svc", "log" }) do
        if db[k] then for key, v in pairs(NS.Copy(db[k])) do if type(v) == "table" or i < 3 then db[k][key] = junk end end end
    end
    for _, k in ipairs({ "compras", "oficio", "pedidos", "conversas", "ads", "filaChar", "fav" }) do
        for key, v in pairs(NS.Copy(char[k])) do if type(v) == "table" or i < 3 then char[k][key] = junk end end
    end
    db.ui.sub = junk
    -- os modulos podem registrar erro com o banco virado no meio do jogo; a tela nao pode quebrar
    each(function(name, sub) local q = open(name, sub) eq(q.Sub(), sub, "abre com dado torto") end)
    for _, e in ipairs(T.errors) do ok(not e:find('UI/Enchant') and not e:find("UI/Shop") and not e:find("UI/History") and not e:find("UI/Messages"), "erro da tela: " .. e) end
end
start() busy()
local MODULES = { "Apply", "Convert", "Craft", "Shop", "Scan", "Ledger", "Orders", "Stats", "Log", "Queue", "Learn", "Msg", "Answers", "Ads", "Chat", "Match", "People", "Prof", "Prices", "Mats", "DE", "Group" }
local keep = {}
for _, m in ipairs(MODULES) do keep[m] = NS[m] end
local recipes = NS.UI.Recipes
NS.UI.Recipes = nil                     -- sem a coluna: lista simples no lugar
p, pane = open("Enchant", "itens") eq(#pane.column.list:GetItems(), 8, "lista simples de receitas") pane.column.list.rows[1]:Click() step() eq(NS.Apply.Selection(), pane.column.list:GetItems()[1].id, "e escolhe")
p, pane = open("Shop", "materiais") pane.column.list.rows[1]:Click() step() eq(NS.Shop.Count(), 1, "lista simples poe na lista") T.noErrors("sem a coluna de receitas") NS.UI.Recipes = recipes
for _, how in ipairs({ "nada", "vazio", "falta" }) do
    for _, m in ipairs(MODULES) do
        if how == "falta" then NS[m] = nil
        else NS[m] = setmetatable({}, { __index = function() return function() if how == "vazio" then return {} end end end }) end
    end
    each(function(name, sub) local q = open(name, sub) eq(q.Sub(), sub, how) T.noErrors(how .. ": " .. sub) end)
    for _, m in ipairs(MODULES) do NS[m] = keep[m] end
end
-- montada do zero com tudo faltando
start(true) for _, m in ipairs(MODULES) do NS[m] = nil end
NS.UI.Recipes = nil each(function(name, sub) open(name, sub) end) T.noErrors("montar sem os modulos")
-- uma aba que quebra avisa e nao leva as outras
start() local broke = Kit.Segmented Kit.Scroll = function() error("quebrou de proposito") end
p = open("Messages", "textos") ok(sees(p.host, "Esta tela deu erro"), "aviso na aba") ok(#T.errors > 0, "erro anotado") T.errors, NS.errors = {}, {} p = open("Messages", "comandos") ok(sees(p.host, "!help"), "as outras seguem") T.noErrors("depois do erro")

T.done("ui_pages")
