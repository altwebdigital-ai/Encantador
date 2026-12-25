-- Encantador - pecas de tela (NS.Kit). Nenhuma tela desenha quadro cru: usa
-- daqui. API completa, com exemplos, em docs/arq/kit.md.
-- Visual: moldura de madeira com ouro, pagina de pergaminho, tinta escura,
-- placa de titulo, botao principal vinho. A moldura e recortada em pecas
-- (Art/Frame): so o miolo estica, entao serve pra janela de qualquer tamanho.
-- Embaixo de cada textura ha uma cor chapada: sem o arquivo, a tela continua
-- legivel.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Kit = {}
NS.Kit = Kit

local type, pairs, ipairs, tostring, tonumber, select = type, pairs, ipairs, tostring, tonumber, select
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local TITLE_FONT = "Fonts\\MORPHEUS.TTF"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local ROUND_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local ART = "Interface\\AddOns\\Encantador\\Art\\"
local BACKDROP = BackdropTemplateMixin and "BackdropTemplate" or nil
Kit.FONT, Kit.TITLE_FONT, Kit.FLAT, Kit.ART = FONT, TITLE_FONT, FLAT, ART

NS.Defaults("ui", { theme = "livro", scale = 1, fontScale = 1.1, font = "jogo", clickSound = true, pos = {} })

local function UI() return NS.DB().ui end
local function Clamp(v, lo, hi) return max(lo, min(hi, v)) end

-------------------------------------------------------------------------------
-- Temas. So cor e a textura da pagina: o layout nunca muda.
-------------------------------------------------------------------------------
local THEMES = {
    livro = {
        label = "Livro (pergaminho)", paper = true, page = "Page",
        bg = { 0.89, 0.80, 0.63 }, card = { 0.95, 0.88, 0.73 }, edge = { 0.42, 0.27, 0.12 },
        gold = { 0.42, 0.12, 0.04 }, text = { 0.13, 0.07, 0.03 }, dim = { 0.30, 0.19, 0.10 },
        accent = { 0.46, 0.18, 0.00 }, line = { 0.35, 0.20, 0.08 }, primary = { 0.45, 0.10, 0.08 },
        green = { 0.05, 0.33, 0.10 }, red = { 0.58, 0.07, 0.05 }, amber = { 0.44, 0.22, 0.00 },
        grey = { 0.34, 0.28, 0.22 }, blue = { 0.08, 0.25, 0.52 }, band = { 0.38, 0.20, 0.07 },
    },
    noite = {
        label = "Noite (página escura)", paper = false, page = "PageDark",
        -- azul-noite com dourado: combina com o brilho roxo do icone e nao vira barro
        bg = { 0.085, 0.085, 0.135 }, card = { 0.150, 0.145, 0.215 }, edge = { 0.60, 0.49, 0.28 },
        gold = { 1.00, 0.82, 0.36 }, text = { 0.95, 0.94, 0.92 }, dim = { 0.74, 0.73, 0.80 },
        accent = { 1.00, 0.80, 0.44 }, line = { 0.80, 0.66, 0.38 }, primary = { 0.45, 0.10, 0.08 },
        green = { 0.44, 0.86, 0.55 }, red = { 1.00, 0.50, 0.44 }, amber = { 0.95, 0.72, 0.29 },
        grey = { 0.68, 0.65, 0.60 }, blue = { 0.55, 0.78, 1.00 }, band = { 0.52, 0.50, 0.80 },
    },
}
local THEME_ORDER = { "livro", "noite" }
-- Iguais nos dois temas: texto claro sobre peca escura (placa, caixa de escrever).
local FIXED = {
    btnText = { 1.00, 0.92, 0.74 }, btnGold = { 1.00, 0.82, 0.30 }, btnDanger = { 1.00, 0.62, 0.52 },
    plaque = { 0.17, 0.12, 0.08 }, wood = { 0.13, 0.09, 0.05 }, metal = { 0.72, 0.55, 0.26 },
    input = { 0.13, 0.09, 0.06 }, inputText = { 0.98, 0.94, 0.85 }, inputDim = { 0.72, 0.66, 0.56 },
    white = { 1, 1, 1 }, black = { 0, 0, 0 },
}

local C = {}
Kit.C = C               -- a tabela e sempre a mesma: da pra guardar num local
local themeKey

local function LoadPalette(key)
    themeKey = key
    for k in pairs(C) do C[k] = nil end
    for k, v in pairs(FIXED) do C[k] = v end
    for k, v in pairs(THEMES[key]) do C[k] = v end
end
LoadPalette("livro")

local function Color(c)
    if type(c) == "table" then return c end
    local v = C[c or "text"]
    return type(v) == "table" and v or C.text
end
Kit.Color = Color

function Kit.Hex(c)
    c = Color(c)
    return string.format("|cff%02x%02x%02x", floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
end

-------------------------------------------------------------------------------
-- Registros: o que precisa ser repintado (tema) ou remedido (idioma, fonte).
-------------------------------------------------------------------------------
local fonts = setmetatable({}, { __mode = "k" })      -- [FontString] = estado
local fills = setmetatable({}, { __mode = "k" })      -- [Texture] = { cor, alfa }
local painters, relayouts = {}, {}
local windows, panels = {}, {}
Kit.windows = windows

-- Pintura propria de uma tela: roda agora e a cada troca de tema.
function Kit.OnPaint(obj, fn)
    painters[#painters + 1] = { obj, fn }
    NS.Safe(fn, obj)
    return obj
end

-- Medida que depende do texto: roda na troca de idioma e do tamanho da letra.
local function OnRelayout(fn) relayouts[#relayouts + 1] = fn end
-- Quem arruma outras pecas (Flow, Stack) vem depois delas: ver Settle.
local containers = {}

local function FontScale()
    return Clamp(tonumber(UI().fontScale) or 1, 0.7, 1.6)
end

-- Letra dos textos e numeros (os titulos ficam com a deles). As duas vem com o jogo.
local FACES = { jogo = FONT, limpa = "Fonts\\ARIALN.TTF" }
local function Face() return FACES[UI().font] or FONT end
Kit.FontScale = FontScale

-------------------------------------------------------------------------------
-- Texturas
-------------------------------------------------------------------------------
-- Arquivo do addon; se o cliente disser que nao carregou, vira cor chapada.
local function UseArt(t, file, fallback)
    if t:SetTexture(ART .. file) == false then
        t._flat = true
        local c = Color(fallback or "plaque")
        t:SetColorTexture(c[1], c[2], c[3], 1)
        return false
    end
    t._flat = nil
    return true
end

-- Recorte x, y, w, h (pixels) de uma folha tw x th; flip = espelhado.
-- Meio pixel pra dentro: nao sangra o vizinho.
local function Crop(t, x, y, w, h, tw, th, flip)
    local l, r = (x + 0.5) / tw, (x + w - 0.5) / tw
    if flip then l, r = r, l end
    t:SetTexCoord(l, r, (y + 0.5) / th, (y + h - 0.5) / th)
end

function Kit.Fill(parent, c, alpha, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    function t:SetFill(color, a)
        local d = fills[self] or {}
        d[1], d[2] = color or d[1] or "card", a or d[2] or 1
        fills[self] = d
        local k = Color(d[1])
        self:SetColorTexture(k[1], k[2], k[3], d[2])
    end
    t:SetFill(c, alpha)
    return t
end
local Fill = Kit.Fill

-- Contorno de 1 px (ou size) por dentro da beira do quadro.
local function Edges(f, c, alpha, size, layer, inset)
    size, inset = size or 1, inset or 0
    local e = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = Fill(f, c, alpha, layer or "BORDER", 2)
        if side == "TOP" or side == "BOTTOM" then
            local y = side == "TOP" and -inset or inset
            t:SetHeight(size)
            t:SetPoint(side .. "LEFT", inset, y)
            t:SetPoint(side .. "RIGHT", -inset, y)
        else
            local x = side == "LEFT" and inset or -inset
            t:SetWidth(size)
            t:SetPoint("TOP" .. side, x, -inset)
            t:SetPoint("BOTTOM" .. side, x, inset)
        end
        e[#e + 1] = t
    end
    function e:Set(color, a) for i = 1, 4 do self[i]:SetFill(color, a) end end
    function e:SetShown(on) for i = 1, 4 do self[i]:SetShown(on) end end
    return e
end
Kit.Edges = Edges

-- Caixa de canto redondo (borda de tooltip do jogo) com cor do tema.
-- f:SetBox(fundo, alfa, borda, alfaDaBorda) troca depois.
local function Box(f, bg, bgA, edge, edgeA)
    local flat, lines
    if BACKDROP and f.SetBackdrop then
        f:SetBackdrop({ bgFile = FLAT, edgeFile = ROUND_EDGE, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    else
        flat, lines = Fill(f, bg, bgA), Edges(f, edge, edgeA)
    end
    function f:SetBox(a, aa, b, ba)
        bg, bgA, edge, edgeA = a or bg, aa or bgA, b or edge, ba or edgeA
        if flat then
            flat:SetFill(bg, bgA)
            lines:Set(edge, edgeA)
        else
            local x, y = Color(bg), Color(edge)
            self:SetBackdropColor(x[1], x[2], x[3], bgA or 1)
            self:SetBackdropBorderColor(y[1], y[2], y[3], edgeA or 1)
        end
    end
    return Kit.OnPaint(f, function(self) self:SetBox() end)
end

-- Icones da folha Art/Icons (brancos, tingidos pelo texto ao lado).
local ICONS = {}
for i, k in ipairs({ "gear", "up", "down", "close", "prev", "next", "coin", "bag", "book", "chat", "search", "clock",
    "chart", "star", "scale", "cart", "pouch", "scroll", "barrel", "shield", "flask", "leaf", "ore", "spool",
    "home", "list", "filter", "eye", "lock", "gavel", "bell", "play", "check", "plus", "minus", "refresh",
    "trash", "user", "group", "send", "wand", "sparkle", "trade", "pin", "pause", "stop", "sound", "help" }) do
    ICONS[k] = { ((i - 1) % 16) * 64, floor((i - 1) / 16) * 64 }
end

-- icon = nome da folha, caminho ou numero de textura do jogo.
-- Devolve true se for da folha.
local function SetIcon(t, icon, color)
    local r = ICONS[icon]
    if r then
        t._icon = nil
        if UseArt(t, "Icons", "btnGold") then Crop(t, r[1], r[2], 64, 64, 1024, 256) end
        local c = Color(color or "btnText")
        t:SetVertexColor(c[1], c[2], c[3])
        return true
    end
    t:SetTexture(icon or 134400)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t:SetVertexColor(1, 1, 1)
    return false
end
Kit.SetIcon = SetIcon

-- Pagina em 9 pecas (cantos fixos), com a cor chapada embaixo.
-- size = canto na tela (menor em quadro pequeno). Da ao quadro
-- f:SetPageAlpha(a): so a pagina fica transparente, nunca texto nem moldura.
-- a = 0.5 a 1; nil volta a seguir a opcao ui.opacity (se o quadro a segue).
local function PageOpacity(v)
    v = tonumber(v)
    return v and v == v and Clamp(v, 0.5, 1) or 1
end

local function PageBackground(f, l, t, r, b, size, follows)
    local base = Fill(f, "bg", 1, "BACKGROUND", -7)
    base:SetPoint("TOPLEFT", l, -t)
    base:SetPoint("BOTTOMRIGHT", -r, b)
    local X0, Y0, X1, Y1, K = 18, 38, 494, 495, 44
    local cols = { { X0, K }, { X0 + K, X1 - X0 - 2 * K }, { X1 - K, K } }
    local rows = { { Y0, K }, { Y0 + K, Y1 - Y0 - 2 * K }, { Y1 - K, K } }
    local p = {}
    for i = 1, 9 do p[i] = f:CreateTexture(nil, "BACKGROUND", nil, -6) end
    for _, i in ipairs({ 1, 3, 7, 9 }) do p[i]:SetSize(size or K, size or K) end
    local own, alpha = nil, 1
    -- sem a pagina pintada (ou inteira) a cor chapada fica embaixo; transparente,
    -- so uma das duas aparece, senao as duas somadas tapam mais que o pedido
    local function ShowAlpha()
        base:SetFill(nil, (alpha >= 1 or not C.page) and alpha or 0)
        for i = 1, 9 do p[i]:SetAlpha(C.page and alpha or 0) end
    end
    function f:SetPageAlpha(a)
        if type(a) ~= "number" or a ~= a then a = nil end
        own = a
        alpha = PageOpacity(own or (follows and UI().opacity) or 1)
        ShowAlpha()
        return alpha
    end
    function f:GetPageAlpha() return alpha end
    function f:FollowPageAlpha() if follows and own == nil then self:SetPageAlpha(nil) end end
    p[1]:SetPoint("TOPLEFT", l, -t)
    p[3]:SetPoint("TOPRIGHT", -r, -t)
    p[7]:SetPoint("BOTTOMLEFT", l, b)
    p[9]:SetPoint("BOTTOMRIGHT", -r, b)
    local function Between(i, a, ap, z, zp)
        p[i]:SetPoint("TOPLEFT", p[a], ap)
        p[i]:SetPoint("BOTTOMRIGHT", p[z], zp)
    end
    Between(2, 1, "TOPRIGHT", 3, "BOTTOMLEFT")
    Between(8, 7, "TOPRIGHT", 9, "BOTTOMLEFT")
    Between(4, 1, "BOTTOMLEFT", 7, "TOPRIGHT")
    Between(6, 3, "BOTTOMLEFT", 9, "TOPRIGHT")
    Between(5, 1, "BOTTOMRIGHT", 9, "TOPLEFT")
    Kit.OnPaint(f, function()
        for i = 1, 9 do
            local c, w = cols[(i - 1) % 3 + 1], rows[floor((i - 1) / 3) + 1]
            local tint = C.pageTint
            if C.page and UseArt(p[i], C.page, "bg") then
                Crop(p[i], c[1], w[1], c[2], w[2], 512, 512)
                p[i]:SetVertexColor(tint and tint[1] or 1, tint and tint[2] or 1, tint and tint[3] or 1)
            else
                p[i]:SetVertexColor(1, 1, 1)
            end
        end
        ShowAlpha()
    end)
    f:SetPageAlpha(nil)
end

-------------------------------------------------------------------------------
-- Texto
-------------------------------------------------------------------------------
-- Cor de link do jogo some na pagina clara (branco, verde) ou na escura
-- (azul, roxo): troca pelo mesmo tom, com contraste.
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff", "00ccff" }
local ON_PAPER = { ["9d9d9d"] = "55504a", ["ffffff"] = "2a1a0c", ["1eff00"] = "175a0e", ["0070dd"] = "0a4488",
    ["a335ee"] = "661b9c", ["ff8000"] = "8a4200", ["e6cc80"] = "694c10", ["00ccff"] = "005a72" }
local ON_DARK = { ["0070dd"] = "5aa9ff", ["a335ee"] = "c88cff", ["9d9d9d"] = "a9a9a9" }

local COIN = {
    paper = { g = "7d4f00", s = "4c4c55", c = "7a3410" },
    dark = { g = "ffd24a", s = "c9ced6", c = "e59a62" },
}

local function QualityHex(q)
    local hex = QUALITY[tonumber(q) or 1] or QUALITY[1]
    return (C.itemHex or (C.paper and ON_PAPER or ON_DARK))[hex] or hex
end
function Kit.QualityHex(q) return "|cff" .. QualityHex(q) end

local function Readable(s)
    if not s:find("|c", 1, true) then return s end
    s = s:gsub("|cnIQ(%d+):", function(q) return "|cff" .. QualityHex(q) end)
    local map = C.itemHex or (C.paper and ON_PAPER or ON_DARK)
    return (s:gsub("|c%x%x(%x%x%x%x%x%x)", function(hex)
        local to = map[hex:lower()]
        return to and ("|cff" .. to) or nil
    end))
end
Kit.Readable = Readable

local function Font(fs, px)
    local d = fonts[fs]
    local face = d.font or Face()
    if d.px == px and d.face == face then return end
    d.px, d.face = px, face
    if fs:SetFont(face, px, "") == false or not fs:GetFont() then fs:SetFont(FONT, px, "") end
end

-- Largura do texto inteiro, sem corte.
local function Natural(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
    if not w then w = fs:GetStringWidth() end
    return w or 0
end
Kit.TextWidth = Natural

local function IsCut(fs)
    local wraps = (fs.CanWordWrap and fs:CanWordWrap()) or (fs.GetWordWrap and fs:GetWordWrap())
    if wraps then return fs:IsTruncated() == true end
    return fs:IsTruncated() == true or Natural(fs) > (fs:GetWidth() or 0) + 1
end

-- Tamanho escolhido, sem o encolhimento do Shrink. d.cap = teto (letra que
-- precisa caber na altura do botao).
local function FullSize(fs)
    local d = fonts[fs]
    local px = max(7, min(floor(d.size * FontScale() + 0.5), d.cap or 99))
    Font(fs, px)
    return px
end

-- Reajusta uma letra depois de mudar texto, largura ou tamanho.
local function Adjust(fs)
    local d = fonts[fs]
    if not d then return end
    local base = FullSize(fs)
    if d.fitMax then
        fs:SetWidth(max(1, min(ceil(Natural(fs)) + 1, d.fitMax)))
    elseif d.shrink then
        local have = fs:GetWidth() or 0
        if have < 8 then return end
        local need = Natural(fs)
        if need > have then
            local low = max(7, floor(base * d.shrink))
            local px = max(low, floor(base * have / need))
            Font(fs, px)
            if px > low and Natural(fs) > have then Font(fs, px - 1) end
        end
    end
end

-- Dica do jogo -------------------------------------------------------------
local function AddLines(lines, first)
    if type(lines) == "function" then lines = lines() end
    if lines == nil or lines == "" then return first end
    if type(lines) ~= "table" then lines = { lines } end
    for _, l in ipairs(lines) do
        if type(l) == "table" then
            if first then GameTooltip:SetText(" ", 1, 1, 1) end
            GameTooltip:AddDoubleLine(NS.T(tostring(l[1])), NS.T(tostring(l[2])), 1, 1, 1, 1, 0.92, 0.74)
        elseif first then
            GameTooltip:SetText(NS.T(tostring(l)), 1, 1, 1, 1, true)
        else
            GameTooltip:AddLine(NS.T(tostring(l)), 1, 1, 1, true)
        end
        first = false
    end
    return first
end

-- Textos cortados do quadro, inteiros; nil se nenhum esta cortado.
local function CutTexts(cuts, out)
    for _, fs in ipairs(cuts or {}) do
        local d = fonts[fs]
        if d and d.raw and d.raw ~= "" and fs:IsVisible() and IsCut(fs) then
            out = out or {}
            out[#out + 1] = d.raw
        end
    end
    return out
end

local function ShowTip(owner)
    local tip, cuts = owner._tip, CutTexts(owner._cuts)
    local title, lines
    if tip then
        title, lines = tip[1], tip[2]
        if type(title) == "function" then title = title() end
        if type(lines) == "function" then lines = lines() end
        if title == "" then title = nil end
        if lines == "" or (type(lines) == "table" and #lines == 0) then lines = nil end
    end
    -- sem nada a dizer, ou so um texto cortado com a dica da tela ja aberta:
    -- nao mexer nela
    if not (cuts or title or lines) then return end
    if not (title or lines) and GameTooltip:IsShown() and GameTooltip:GetOwner() == owner then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    local first = AddLines(cuts, true)
    if title then
        if first then GameTooltip:SetText(NS.T(tostring(title)), 1, 0.82, 0, 1, true)
        else GameTooltip:AddLine(NS.T(tostring(title)), 1, 0.82, 0, true) end
        first = false
    end
    AddLines(lines, first)
    GameTooltip:Show()
end

local function HookHover(owner)
    if owner._hoverHooked then return end
    owner._hoverHooked = true
    if owner.IsMouseEnabled and owner:IsMouseEnabled() == false then owner:EnableMouse(true) end
    owner:HookScript("OnEnter", NS.Wrap(function(self)
        if self._tip or self._cuts then ShowTip(self) end
    end))
    owner:HookScript("OnLeave", NS.Wrap(function() GameTooltip:Hide() end))
end

-- lines: texto, lista de textos (ou pares { esquerda, direita }) ou funcao
-- que devolve um dos dois. title pode ser nil ou funcao. Chamar de novo troca.
function Kit.Tooltip(owner, title, lines)
    owner._tip = (title ~= nil or lines ~= nil) and { title, lines } or nil
    if owner._tip then HookHover(owner) end
    return owner
end

local CLICKABLE = { Button = true, CheckButton = true, EditBox = true, Slider = true }
-- Texto cortado mostra o inteiro ao passar o mouse. Em botao, no botao todo;
-- em quadro comum, so em cima do texto (o clique continua passando).
local function WatchCut(fs)
    local d = fonts[fs]
    if d.watched then return end
    d.watched = true
    local owner = fs:GetParent()
    if not owner then return end
    if owner._listRow then                      -- a lista decide: a dica da linha vem primeiro
        owner._cuts = owner._cuts or {}
        table.insert(owner._cuts, fs)
        return
    end
    if owner._kitButton or CLICKABLE[owner:GetObjectType() or ""] then
        owner._cuts = owner._cuts or {}
        table.insert(owner._cuts, fs)
        HookHover(owner)
        return
    end
    local h = CreateFrame("Frame", nil, owner)
    h:SetAllPoints(fs)
    h:EnableMouse(true)
    if h.SetMouseClickEnabled then h:SetMouseClickEnabled(false) end
    h._cuts = { fs }
    d.hover = h
    HookHover(h)
end

function Kit.Text(parent, size, color, justify, font)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    local d = { size = size or 12, color = color or "text", font = font }
    fonts[fs] = d
    Font(fs, max(7, floor(d.size * FontScale() + 0.5)))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)

    local setText, setColor = fs.SetText, fs.SetTextColor
    -- Passa por NS.T e pela troca de cores ilegiveis. Guarda o original pra
    -- refazer quando o tema ou o idioma mudar.
    function fs:SetText(t)
        if NS.IsSecret(t) then
            d.raw = nil
            return setText(self, t)
        end
        d.raw = t == nil and "" or tostring(t)
        setText(self, Readable(NS.T(d.raw)))
        Adjust(self)
    end
    function fs:SetFormattedText(f, ...) self:SetText(NS.T(f, ...)) end
    -- chave da paleta (acompanha o tema) ou { r, g, b }
    function fs:SetColor(key)
        d.color = key or "text"
        local c = Color(d.color)
        setColor(self, c[1], c[2], c[3])
        local dark = d.shadow
        self:SetShadowOffset(1, -1)
        self:SetShadowColor(0, 0, 0, (dark or not C.paper) and 0.9 or 0)
    end
    -- sombra sempre ligada (texto claro sobre placa escura)
    function fs:OnDark() d.shadow = true self:SetColor(d.color) return self end
    function fs:SetFontSize(px) d.size = px Adjust(self) end
    -- corta com reticencias na largura dada; o inteiro aparece ao passar o mouse
    function fs:Fit(maxWidth)
        d.fitMax, d.shrink, d.cutOk = maxWidth, nil, true
        self:SetWordWrap(false)
        WatchCut(self)
        Adjust(self)
        return self
    end
    -- encolhe a letra ate caber na largura (piso: ratio do tamanho); depois corta
    function fs:Shrink(ratio)
        d.shrink, d.fitMax = ratio or 0.78, nil
        WatchCut(self)
        Adjust(self)
        return self
    end
    -- varias linhas na largura dada
    function fs:Wrap(width)
        d.shrink, d.fitMax = nil, nil
        self:SetWordWrap(true)
        self:SetJustifyV("TOP")
        if width then self:SetWidth(width) end
        return self
    end
    fs:SetColor(d.color)
    return fs
end
local Text = Kit.Text

-------------------------------------------------------------------------------
-- Tema, tamanho e idioma ao vivo
-------------------------------------------------------------------------------
local function Retext()
    for fs, d in pairs(fonts) do
        if d.raw then NS.Safe(fs.SetText, fs, d.raw) end
    end
end

-- Arruma filas e pilhas com as pecas ja no tamanho final. O de dentro costuma
-- nascer depois do de fora: de tras pra frente, e duas vezes pra quem nasceu
-- na outra ordem.
local function Settle()
    for _ = 1, 2 do
        for i = #containers, 1, -1 do NS.Safe(containers[i].Layout, containers[i]) end
    end
end
Kit.Settle = Settle

local function RefreshOpen()
    for _, list in ipairs({ windows, panels }) do
        for _, f in ipairs(list) do
            if f:IsVisible() then f:Refresh() end
        end
    end
    Settle()                                    -- a tela pode ter trocado o texto de um botao
end

local function Relayout()
    for i = 1, #relayouts do NS.Safe(relayouts[i]) end
    Settle()
end

local function Repaint()
    for t in pairs(fills) do NS.Safe(t.SetFill, t) end
    for fs, d in pairs(fonts) do NS.Safe(fs.SetColor, fs, d.color) end
    for i = 1, #painters do NS.Safe(painters[i][2], painters[i][1]) end
    Retext()
end

function Kit.Themes()
    local out = {}
    for i, k in ipairs(THEME_ORDER) do out[i] = { value = k, label = THEMES[k].label } end
    return out
end
function Kit.Theme() return themeKey end

local function UseTheme(key)
    LoadPalette(key)
    Repaint()
    RefreshOpen()
end

function Kit.SetTheme(key)
    if not THEMES[key] then return false end
    UI().theme = key
    if key ~= themeKey then UseTheme(key) end
    NS.Emit("TEMA", key)
    return true
end

local appliedScale, appliedFont
local function UIScale() return Clamp(tonumber(UI().scale) or 1, 0.6, 1.6) end
Kit.UIScale = UIScale

-- Aplica o que estiver em ui.* (chamado ao carregar e no sinal OPCAO).
local function ApplyUI()
    local ui = UI()
    -- tema que ainda nao existe (quem o registra carrega depois): mostra o
    -- padrao sem apagar a escolha salva
    local want = THEMES[ui.theme] and ui.theme or "livro"
    if want ~= themeKey then
        UseTheme(want)
        NS.Emit("TEMA", want)
    end
    local s = UIScale()
    if s ~= appliedScale then
        appliedScale = s
        for _, w in ipairs(windows) do w:ApplyScale() end
    end
    for _, list in ipairs({ windows, panels }) do
        for _, f in ipairs(list) do if f.FollowPageAlpha then f:FollowPageAlpha() end end
    end
    local f = FontScale() .. Face()
    if f ~= appliedFont then
        appliedFont = f
        for fs in pairs(fonts) do NS.Safe(Adjust, fs) end
        Relayout()
        RefreshOpen()
    end
end

function Kit.SetScale(v)
    UI().scale = Clamp(floor((tonumber(v) or 1) * 100 + 0.5) / 100, 0.6, 1.6)
    NS.Emit("OPCAO", "ui", "scale")
end
function Kit.SetFontScale(v)
    UI().fontScale = Clamp(floor((tonumber(v) or 1) * 100 + 0.5) / 100, 0.7, 1.6)
    NS.Emit("OPCAO", "ui", "fontScale")
end

function Kit.SetFace(key)
    UI().font = FACES[key] and key or "jogo"
    NS.Emit("OPCAO", "ui", "font")
    NS.Emit("OPCAO", "ui", "fontScale")         -- tudo e medido de novo com a letra nova
end

-- Tema do jogador e temas extras ------------------------------------------
local PALETTE = { "bg", "card", "edge", "gold", "text", "dim", "accent", "line", "primary", "green", "red", "amber",
    "grey", "blue", "band" }
Kit.PALETTE = PALETTE
local INK = { "text", "dim", "gold", "accent", "green", "red", "amber", "grey", "blue" }
local BLACK, WHITE = { 0, 0, 0 }, { 1, 1, 1 }
local READS = 4.52                              -- 4.5 com folga pro arredondamento

local function Contrast(a, b)
    local function Lum(c)
        local sum = 0
        for i, k in ipairs({ 0.2126, 0.7152, 0.0722 }) do
            local v = c[i]
            sum = sum + k * (v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4)
        end
        return sum
    end
    local x, y = Lum(a), Lum(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
end

-- Anda de c ate o alvo, de 2 em 2%, so o quanto precisa pra passar em ok(cor).
local function Nudge(c, target, ok)
    if ok(c) then return c, false end
    for i = 1, 50 do
        local t, n = i / 50, {}
        for k = 1, 3 do n[k] = c[k] + (target[k] - c[k]) * t end
        if ok(n) then return n, true end
    end
    return { target[1], target[2], target[3] }, true
end

local function CleanColor(c)
    if type(c) ~= "table" then return nil end
    local out = { c[1] or c.r, c[2] or c.g, c[3] or c.b }
    for i = 1, 3 do
        local v = out[i]
        if type(v) ~= "number" or v ~= v then return nil end
        out[i] = Clamp(v, 0, 1)
    end
    return out
end

local function HexColor(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

-- Kit.AddTheme(key, palette) -> true, { chaves corrigidas }  |  false
-- palette: qualquer chave de Kit.PALETTE = { r, g, b }; o que faltar (ou vier
-- torto) sai de palette.base ("livro"/"noite"; sem base, o tema em uso, e ela
-- fica anotada na propria palette). Par letra/fundo abaixo de 4.5:1 e
-- corrigido so no tema: a palette do jogador fica como ele escolheu.
-- Registrar de novo troca; se for o tema em uso, repinta na hora.
function Kit.AddTheme(key, palette)
    if type(key) ~= "string" or key == "" or type(palette) ~= "table" then return false end
    local old = THEMES[key]
    if old and not old.custom then return false end          -- livro e noite nao mudam
    local base = palette.base
    if not (type(base) == "string" and THEMES[base] and not THEMES[base].custom) then
        base = old and old.base or (THEMES[themeKey].custom and THEMES[themeKey].base) or themeKey
    end
    local t = { custom = true, base = base, label = type(palette.label) == "string" and palette.label
        or (key == "custom" and "Cores próprias") or key }
    local own = false
    for _, k in ipairs(PALETTE) do
        local c = CleanColor(palette[k])
        own = own or c ~= nil
        c = c or THEMES[base][k]
        t[k] = { c[1], c[2], c[3] }
    end
    if own then palette.base = base end

    -- fundo claro pede letra escura, e o contrario; o cartao fica do mesmo lado
    local fixed = {}
    local ink = Contrast(BLACK, t.bg) >= Contrast(WHITE, t.bg) and BLACK or WHITE
    t.paper = ink == BLACK
    local moved
    t.card, moved = Nudge(t.card, t.bg, function(c) return Contrast(ink, c) >= READS end)
    if moved then fixed[#fixed + 1] = "card" end
    local function Reads(c) return Contrast(c, t.bg) >= READS and Contrast(c, t.card) >= READS end
    for _, k in ipairs(INK) do
        t[k], moved = Nudge(t[k], ink, Reads)
        if moved then fixed[#fixed + 1] = k end
    end
    -- primary e fundo de letra clara
    t.primary, moved = Nudge(t.primary, BLACK, function(c)
        return Contrast(FIXED.btnText, c) >= READS and Contrast(FIXED.btnGold, c) >= READS
    end)
    if moved then fixed[#fixed + 1] = "primary" end

    -- cores de item e de moeda seguem o mesmo cuidado
    local function FixHex(h)
        local c = Nudge(HexColor(h), ink, Reads)
        return string.format("%02x%02x%02x", floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
    end
    local map = t.paper and ON_PAPER or ON_DARK
    t.itemHex, t.coin = {}, {}
    for _, h in pairs(QUALITY) do t.itemHex[h] = FixHex(map[h] or h) end
    for unit, h in pairs(t.paper and COIN.paper or COIN.dark) do t.coin[unit] = FixHex(h) end

    -- a textura do pergaminho so sabe escurecer: fundo mais claro que ela fica liso
    local sheet = THEMES.livro.bg
    if t.bg[1] <= sheet[1] and t.bg[2] <= sheet[2] and t.bg[3] <= sheet[3] then
        t.page = "Page"
        t.pageTint = { t.bg[1] / sheet[1], t.bg[2] / sheet[2], t.bg[3] / sheet[3] }
    end

    if not old then THEME_ORDER[#THEME_ORDER + 1] = key end
    THEMES[key] = t
    if themeKey == key then
        UseTheme(key)
        NS.Emit("TEMA", key)
    elseif NS.loaded and UI().theme == key then
        ApplyUI()                               -- a escolha salva esperava por este registro
    end
    return true, fixed
end

NS.OnLoad(ApplyUI)
NS.Listen("OPCAO", function(_, section) if section == "ui" then ApplyUI() end end)
NS.Listen("IDIOMA", function()
    Retext()
    Relayout()
    RefreshOpen()
end)

local function ClickSound()
    if PlaySound and UI().clickSound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    end
end

-------------------------------------------------------------------------------
-- Botoes
-------------------------------------------------------------------------------
-- Medida unica das placas: a ponta tem CAP da altura, e o desenho dela ocupa
-- quatro quintos disso. Texto e icone comecam depois (PlatePad).
local CAP, CAP_INK = 0.9, 0.95
local function PlateCap(w, h) return max(4, min(floor(h * CAP), floor(w * 0.22))) end
local function PlatePad(w, h) return ceil(PlateCap(w, h) * CAP_INK) end
Kit.PlatePad = PlatePad

-- Placa em 3 pecas: pontas fixas, meio estica. row 0 escura, 1 vinho.
local function Plaque(b)
    local p = { b:CreateTexture(nil, "BACKGROUND"), b:CreateTexture(nil, "BACKGROUND"), b:CreateTexture(nil, "BACKGROUND") }
    p[1]:SetPoint("TOPLEFT") p[1]:SetPoint("BOTTOMLEFT")
    p[3]:SetPoint("TOPRIGHT") p[3]:SetPoint("BOTTOMRIGHT")
    p[2]:SetPoint("TOPLEFT", p[1], "TOPRIGHT") p[2]:SetPoint("BOTTOMRIGHT", p[3], "BOTTOMLEFT")
    function p:Row(row)
        if self.row == row then return end
        self.row = row
        local y = row * 64
        for i = 1, 3 do UseArt(self[i], "Buttons", row == 1 and "primary" or "plaque") end
        Crop(self[1], 0, y, 76, 64, 512, 128)
        Crop(self[2], 76, y, 360, 64, 512, 128)
        Crop(self[3], 436, y, 76, 64, 512, 128)
    end
    function p:Shape(w, h)
        local cap = PlateCap(w, h)
        p[1]:SetWidth(cap)
        p[3]:SetWidth(cap)
        return cap
    end
    function p:Tint(k) for i = 1, 3 do self[i]:SetVertexColor(k, k, k) end end
    function p:Gray(on) for i = 1, 3 do self[i]:SetDesaturated(on and true or false) end end
    return p
end

-- Liga hover/apertar/desligar num Button e chama b:Skin() a cada mudanca.
local function Interactive(b, onClick)
    b._kitButton, b._piece = true, true
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    b.onClick = onClick
    b:SetScript("OnClick", NS.Wrap(function(self, button, down)
        if not self:IsEnabled() then return end
        ClickSound()
        if self.onClick then self.onClick(self, button, down) end
    end))
    b:SetScript("OnEnter", NS.Wrap(function(self) self.hot = true self:Skin() end))
    b:SetScript("OnLeave", NS.Wrap(function(self) self.hot, self.down = false, false self:Skin() end))
    b:SetScript("OnMouseDown", NS.Wrap(function(self) self.down = true self:Skin() end))
    b:SetScript("OnMouseUp", NS.Wrap(function(self) self.down = false self:Skin() end))
    b:HookScript("OnHide", NS.Wrap(function(self) self.hot, self.down = false, false self:Skin() end))
    for _, name in ipairs({ "Enable", "Disable", "SetEnabled" }) do
        local native = b[name]
        b[name] = function(self, ...)
            native(self, ...)
            self:Skin()
        end
    end
    function b:SetTip(title, lines)
        if lines == nil then title, lines = nil, title end
        Kit.Tooltip(self, title, lines)
    end
    function b:SetOnClick(fn) self.onClick = fn end
end

-- kind: "primary" (vinho) | "normal" (placa escura) | "quiet" (sem placa) |
-- "danger" (placa com letra vermelha). w nil = largura do texto.
function Kit.Button(parent, label, w, h, onClick, tip, kind)
    local b = CreateFrame("Button", nil, parent)
    kind, h = kind or "normal", h or 24
    b.kind = kind
    local quiet = kind == "quiet"
    local plate, fill, edge
    if quiet then
        fill, edge = Fill(b, "card", 0.55), Edges(b, "edge", 0.6)
        fill:SetAllPoints()
    else
        plate = Plaque(b) b._plaque = true
    end
    local glow = Fill(b, { 1, 0.85, 0.55 }, 0.16, "ARTWORK")
    glow:SetPoint("TOPLEFT", 3, -3)
    glow:SetPoint("BOTTOMRIGHT", -3, 3)
    glow:SetBlendMode("ADD")
    glow:Hide()
    b.label = Text(b, 12, quiet and "text" or "btnText", "CENTER")
    b.text = b.label

    local pad = 8
    -- letra a 160% nao cabe num botao de 20 px: a altura limita
    local function CapFont(self)
        local bh = self:GetHeight() or 0
        fonts[self.label].cap = max(8, floor((bh >= 4 and bh or h) * 0.8))
    end
    local function Shape(self)
        local bw, bh = self:GetWidth() or 0, self:GetHeight() or 0
        if bw < 4 or bh < 4 then return end
        CapFont(self)
        -- o enfeite das pontas nao e lugar de texto nem de icone
        if plate then plate:Shape(bw, bh) pad = PlatePad(bw, bh) end
        local icon = self.icon and self.icon:IsShown() and self.icon:GetWidth() or 0
        local gap = icon > 0 and self.label:GetText() ~= nil and self.label:GetText() ~= "" and 2 or 0
        local air = icon > 0 and floor(icon * 0.17) or 0     -- folga transparente em volta do desenho do icone
        self.label:ClearAllPoints()
        self.label:SetPoint("LEFT", pad + icon + gap, 0)
        self.label:SetPoint("RIGHT", -pad, 0)
        Adjust(self.label)
        if icon > 0 then
            -- icone e texto sao um grupo so, no meio do botao
            local room = max(0, bw - 2 * pad - icon - gap)
            local text = gap > 0 and min(room, ceil(Natural(self.label))) or 0
            local x = floor((bw - (icon - air) - gap - text) / 2 + 0.5) - air
            self.icon:ClearAllPoints()
            self.icon:SetPoint("LEFT", x, 0)
            if gap > 0 then
                self.label:ClearAllPoints()
                self.label:SetPoint("LEFT", x + icon + gap, 0)
                self.label:SetWidth(max(1, text + 4))
            end
        else
            self.label:SetWidth(0)
        end
    end
    local function AutoWidth(self)
        if not self._auto then return end
        CapFont(self)
        FullSize(self.label)                    -- medir com a letra ja encolhida daria um botao estreito
        self:SetWidth(self:Needs())
    end

    -- largura em que o texto de agora (e o icone) cabe inteiro, sem tocar nas pontas
    function b:Needs()
        CapFont(self)
        FullSize(self.label)
        local icon = self.icon and self.icon:IsShown() and self.icon:GetWidth() + 5 or 0
        local bh = self:GetHeight() or 0
        local ends = quiet and 26 or 2 * PlatePad(9999, bh >= 4 and bh or h) + 2
        return max(48, ceil(Natural(self.label)) + icon + max(26, ends))
    end

    function b:Skin()
        local on, off = self.on, not self:IsEnabled()
        local hot = self.hot and not off
        if quiet then
            -- o seletor aberto nao vira vinho: so acende a borda em dourado
            local open = on and self.isDropdown
            fill:SetFill(on and not open and "primary" or "card", (on or hot) and 1 or 0.55)
            edge:Set(open and "gold" or "edge", (hot or open) and 1 or 0.6)
            self.label:SetColor(on and not open and "btnText" or "text")
        else
            plate:Row((kind == "primary" or on) and 1 or 0)
            plate:Tint(self.down and not off and 0.72 or 1)
            plate:Gray(off)
            self.label:SetColor(on and "btnGold" or kind == "danger" and "btnDanger" or "btnText")
        end
        glow:SetShown(hot and not self.down and not quiet)
        self:SetAlpha(off and 0.5 or 1)
    end
    function b:SetLabel(t)
        self.label:SetText(t)
        AutoWidth(self)
        Shape(self)
    end
    function b:GetLabel() return fonts[self.label].raw end
    function b:SetOn(on) self.on = on and true or false self:Skin() end
    function b:IsOn() return self.on == true end
    -- icone antes do texto (nome da folha ou textura); nil tira
    function b:SetIcon(icon)
        self.icon = self.icon or self:CreateTexture(nil, "ARTWORK", nil, 2)
        self.icon:SetShown(icon ~= nil)
        if icon then
            local n = max(10, (self:GetHeight() or h) - 9)
            self.icon:SetSize(n, n)
            SetIcon(self.icon, icon, quiet and "text" or "btnText")
        end
        AutoWidth(self)
        Shape(self)
    end

    Interactive(b, onClick)
    if not quiet then b.label:OnDark() end
    b._auto = w == nil
    b:SetSize(w or 60, h)
    b:HookScript("OnSizeChanged", NS.Wrap(Shape))
    b.label:Shrink(0.78)
    b:SetLabel(label or "")
    if tip then b:SetTip(tip) end
    Kit.OnPaint(b, b.Skin)
    OnRelayout(function() AutoWidth(b) Shape(b) end)
    return b
end

-- Icone da folha: medalhao redondo escuro. Textura do jogo: quadrado com aro.
function Kit.IconButton(parent, icon, size, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    size = size or 22
    b:SetSize(size, size)
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("CENTER")
    local edge = Edges(b, "metal", 1, 1, "OVERLAY")
    local glyph
    function b:Skin()
        local off = not self:IsEnabled()
        local k = self.down and 0.7 or 1
        back:SetVertexColor(k, k, k)
        if glyph then
            local c = Color((self.hot or self.on) and "btnGold" or "btnText")
            self.icon:SetVertexColor(c[1] * k, c[2] * k, c[3] * k)
        else
            self.icon:SetVertexColor(k, k, k)
            edge:Set((self.hot or self.on) and "btnGold" or "metal", 1)
        end
        self.icon:SetDesaturated(off)
        self:SetAlpha(off and 0.45 or 1)
    end
    function b:SetIcon(i)
        glyph = SetIcon(self.icon, i)
        local n = floor((self:GetWidth() or size) * (glyph and 0.62 or 1) + 0.5) - (glyph and 0 or 2)
        self.icon:SetSize(n, n)
        back:SetShown(glyph)
        edge:SetShown(not glyph)
        self:Skin()
    end
    function b:SetOn(on) self.on = on and true or false self:Skin() end
    UseArt(back, "BtnRound", "plaque")
    Interactive(b, onClick)
    b:SetIcon(icon)
    if tip then b:SetTip(tip) end
    return b
end

function Kit.Link(parent, text, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b.label = Text(b, 12, "accent")
    b.label:SetPoint("LEFT", 0, 1)
    b.text = b.label
    local u = Fill(b, "accent", 0.6, "ARTWORK")
    u:SetHeight(1)
    u:SetPoint("BOTTOMLEFT", 0, 1)
    u:SetPoint("BOTTOMRIGHT", 0, 1)
    local function Size()
        local px = fonts[b.label].px or 12
        b:SetSize(ceil(Natural(b.label)) + 2, max(18, ceil(px * 1.2) + 3))
    end
    function b:Skin()
        local off = not self:IsEnabled()
        self.label:SetColor(off and "grey" or (self.hot and "gold" or "accent"))
        u:SetFill(off and "grey" or "accent", self.hot and 1 or 0.6)
        u:SetShown(not off)
    end
    function b:SetLabel(t) self.label:SetText(t) Size() end
    Interactive(b, onClick)
    b:SetLabel(text or "")
    if tip then b:SetTip(tip) end
    b:Skin()
    OnRelayout(Size)
    return b
end

-------------------------------------------------------------------------------
-- Abas e grupo exclusivo
-------------------------------------------------------------------------------
local TAB_FLOOR = 9

function Kit.Tabs(parent, defs, onSelect)
    local f = CreateFrame("Frame", nil, parent)
    f.tabs, f.order = {}, {}
    local selected
    local H, GAP = 28, 4

    local function Layout()
        local avail = f:GetWidth() or 0
        if avail < 40 then return end
        local n = #f.order
        local base = max(TAB_FLOOR, floor(13 * FontScale() + 0.5))
        local px, pad = base, PlatePad(9999, H)
        local widths, total
        local function Measure()
            total = GAP * (n - 1)
            widths = {}
            for i, b in ipairs(f.order) do
                Font(b.label, px)
                local w = ceil(Natural(b.label)) + 1 + 2 * pad
                if b.badge:IsShown() then w = w + b.badge:GetWidth() + 5 end
                widths[i], total = w, total + w
            end
        end
        Measure()
        while total > avail and pad > 16 do pad = pad - 1 Measure() end
        while total > avail and px > TAB_FLOOR do px = px - 1 Measure() end
        local k = 1
        if total > avail and n > 0 then
            local gaps = GAP * (n - 1)
            k = max(0.1, (avail - gaps) / (total - gaps))
        end
        local x = 0
        for i, b in ipairs(f.order) do
            local w = floor(widths[i] * k)
            local badge = b.badge:IsShown() and b.badge:GetWidth() + 5 or 0
            b:ClearAllPoints()
            b:SetPoint("LEFT", f, "LEFT", x, 0)
            b:SetSize(w, H)
            b.plate:Shape(w, H)
            b.label:SetWidth(max(1, w - 2 * pad - badge))
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", pad, 0)
            b.badge:ClearAllPoints()
            b.badge:SetPoint("RIGHT", -pad, 0)        -- depois do nome, antes do enfeite
            x = x + w + GAP
        end
        f.usedWidth = max(0, x - GAP)
    end

    for _, def in ipairs(defs or {}) do
        local b = CreateFrame("Button", nil, f)
        b.key = def.key
        b.plate = Plaque(b)
        b.label = Text(b, 13, "btnText", "CENTER"):OnDark()
        fonts[b.label].tab = true
        b.badge = CreateFrame("Frame", nil, b)
        b.badge:SetSize(18, 15)
        b.badge:SetPoint("RIGHT", -9, 0)
        Fill(b.badge, "btnGold", 1):SetAllPoints()
        b.badge.text = Text(b.badge, 10, { 0.16, 0.06, 0.02 }, "CENTER")
        b.badge.text:SetPoint("CENTER")
        b.badge:Hide()
        local bar = Fill(b, "btnGold", 1, "ARTWORK")
        bar:SetHeight(2)
        bar:SetPoint("BOTTOMLEFT", 12, 2)
        bar:SetPoint("BOTTOMRIGHT", -12, 2)
        function b:Skin()
            local off = not self:IsEnabled()
            local on = selected == self.key
            self.plate:Row(on and 1 or 0)
            self.plate:Tint(on and 1 or (self.hot and not off and 0.95 or 0.72))
            self.plate:Gray(off)
            self.label:SetColor(on and "btnGold" or "btnText")
            bar:SetShown(on)
            self:SetAlpha(off and 0.45 or 1)
        end
        Interactive(b, function(self) f:Select(self.key) end)
        WatchCut(b.label)
        b.label:SetText(def.label or def.key)
        if def.tip then b:SetTip(def.tip) end
        b:Skin()
        f.tabs[def.key] = b
        f.order[#f.order + 1] = b
    end

    -- Marca a aba e chama onSelect(key). silent = so marca.
    function f:Select(key, silent)
        local b = self.tabs[key]
        if not b or not b:IsEnabled() then return false end
        selected = key
        for _, t in ipairs(self.order) do t:Skin() end
        if onSelect and not silent then NS.Safe(onSelect, key) end
        return true
    end
    function f:Selected() return selected end
    function f:SetBadge(key, text)
        local b = self.tabs[key]
        if not b then return end
        text = text ~= nil and tostring(text) or ""
        local had = fonts[b.badge.text].raw or ""
        if text == had and b.badge:IsShown() == (text ~= "") then return end
        b.badge.text:SetText(text)
        b.badge:SetWidth(max(16, ceil(Natural(b.badge.text)) + 8))
        b.badge:SetShown(text ~= "")
        Layout()
    end
    function f:SetEnabled(key, on)
        local b = self.tabs[key]
        if b then b:SetEnabled(on and true or false) end
    end
    f.Layout = Layout
    f:SetSize(max(60, parent:GetWidth() or 300), H)
    f:HookScript("OnSizeChanged", NS.Wrap(Layout))
    f:HookScript("OnShow", NS.Wrap(Layout))
    OnRelayout(Layout)
    Layout()
    return f
end

function Kit.Segmented(parent, defs, get, set)
    local f = CreateFrame("Frame", nil, parent)
    f.buttons = {}
    local H = 22
    local function Layout()
        local x = 0
        for _, b in ipairs(f.buttons) do
            local w = max(30, ceil(Natural(b.label)) + 20)
            b:ClearAllPoints()
            b:SetPoint("LEFT", x, 0)
            b:SetSize(w, H)
            x = x + w - 1
        end
        f:SetSize(max(1, x + 1), H)
    end
    for i, def in ipairs(defs or {}) do
        local b = CreateFrame("Button", nil, f)
        b.value = def.value
        if b.value == nil then b.value = def.key end
        local fill, edge = Fill(b, "card", 0.6), Edges(b, "edge", 0.8)
        fill:SetAllPoints()
        b.label = Text(b, 11, "text", "CENTER")
        b.label:SetPoint("CENTER")
        function b:Skin()
            local on, off = self.on, not self:IsEnabled()
            fill:SetFill(on and "primary" or "card", (on or (self.hot and not off)) and 1 or 0.6)
            edge:Set("edge", 0.8)
            self.label:SetColor(on and "btnText" or "text")
            self:SetAlpha(off and 0.45 or 1)
        end
        Interactive(b, function(self)
            set(self.value)
            f:Refresh()
        end)
        b.label:SetText(def.label or tostring(b.value))
        if def.tip then b:SetTip(def.tip) end
        f.buttons[i] = b
    end
    function f:Refresh()
        local ok, cur = NS.Safe(get)
        for _, b in ipairs(self.buttons) do
            b.on = ok and b.value == cur
            b:Skin()
        end
    end
    function f:SetEnabled(on) for _, b in ipairs(self.buttons) do b:SetEnabled(on and true or false) end end
    Layout()
    OnRelayout(Layout)
    f:Refresh()
    return f
end

-------------------------------------------------------------------------------
-- Marcar, barra deslizante, caixa de escrever
-------------------------------------------------------------------------------
function Kit.Check(parent, label, get, set, tip)
    local b = CreateFrame("Button", nil, parent)
    local box = CreateFrame("Frame", nil, b)
    box:SetSize(18, 18)
    local fill, edge = Fill(box, "input", 1), Edges(box, "metal", 1)
    fill:SetAllPoints()
    local mark = box:CreateTexture(nil, "OVERLAY")
    mark:SetSize(16, 16)
    mark:SetPoint("CENTER")
    SetIcon(mark, "check", "btnGold")
    b.label = Text(b, 12, "text")
    b.label:SetPoint("LEFT", box, "RIGHT", 7, 0)
    b.text = b.label
    local maxWidth
    local function Layout()
        box:ClearAllPoints()
        local natural = ceil(Natural(b.label)) + 1
        if maxWidth and natural + 25 > maxWidth then
            b.label:Wrap(maxWidth - 25)
            b:SetSize(maxWidth, max(20, ceil(b.label:GetStringHeight() or 14) + 4))
        else
            b.label:SetWordWrap(false)
            b.label:SetWidth(natural)
            b:SetSize(natural + 25, 20)
        end
        box:SetPoint("LEFT")
    end
    function b:Skin()
        local off = not self:IsEnabled()
        edge:Set(self.hot and not off and "btnGold" or "metal", 1)
        self:SetAlpha(off and 0.45 or 1)
    end
    function b:Refresh()
        local ok, v = NS.Safe(get)
        self.checked = ok and v and true or false
        mark:SetShown(self.checked)
    end
    function b:GetChecked() return self.checked end
    function b:SetLabel(t) self.label:SetText(t) Layout() end
    -- quebra o texto em linhas quando passar desta largura
    function b:SetMaxWidth(w) maxWidth = w Layout() return self end
    Interactive(b, function(self)
        set(not self.checked)
        self:Refresh()
    end)
    b:SetLabel(label or "")
    if tip then b:SetTip(tip) end
    b:Skin()
    b:Refresh()
    OnRelayout(Layout)
    return b
end

-- fmt: texto de string.format ("%d%%") ou funcao(valor) -> texto.
-- opts (opcional): width (200), onRelease = true (so grava ao soltar).
function Kit.Slider(parent, label, minV, maxV, step, get, set, fmt, opts)
    opts = opts or {}
    step = step and step > 0 and step or 1
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(opts.width or 200, 36)
    f._piece = true
    f.value = Text(f, 12, "gold", "RIGHT")
    f.value:SetPoint("TOPRIGHT", 0, 0)
    f.label = Text(f, 12, "text")
    f.label:SetPoint("TOPLEFT", 0, 0)
    f.label:SetPoint("RIGHT", f.value, "LEFT", -8, 0)
    f.label:Shrink(0.8)
    local s = CreateFrame("Slider", nil, f)
    f.slider = s
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(16)
    s:SetPoint("BOTTOMLEFT", 0, 0)
    s:SetPoint("BOTTOMRIGHT", 0, 0)
    local track = Fill(s, "input", 1)
    track:SetHeight(6)
    track:SetPoint("LEFT") track:SetPoint("RIGHT")
    local rim = Fill(s, "metal", 0.9, "BACKGROUND", -1)
    rim:SetPoint("TOPLEFT", track, -1, 1)
    rim:SetPoint("BOTTOMRIGHT", track, 1, -1)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    UseArt(thumb, "BtnRound", "metal")
    thumb:SetSize(18, 18)
    s:SetThumbTexture(thumb)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

    local current, quietly, pending
    local function Snap(v)
        v = minV + floor(((tonumber(v) or minV) - minV) / step + 0.5) * step
        return Clamp(floor(v * 10000 + 0.5) / 10000, minV, maxV)
    end
    local function Show(v)
        local out
        if type(fmt) == "function" then
            local ok, t = NS.Safe(fmt, v)
            out = ok and t or v
        elseif type(fmt) == "string" then
            local ok, t = pcall(string.format, fmt, v)
            out = ok and t or v
        else
            out = v
        end
        f.value:SetText(tostring(out))
        Adjust(f.label)
    end
    local function Commit()
        if pending == nil then return end
        local v = pending
        pending = nil
        NS.Safe(set, v)
    end
    s:SetScript("OnValueChanged", NS.Wrap(function(_, v)
        if quietly then return end
        v = Snap(v)
        if v == current then return end
        current, pending = v, v
        Show(v)
        if not opts.onRelease then Commit() end
    end))
    s:SetScript("OnMouseUp", NS.Wrap(Commit))
    s:HookScript("OnHide", NS.Wrap(Commit))
    function f:GetValue() return current end
    function f:Refresh()
        local ok, v = NS.Safe(get)
        current, pending = Snap(ok and v or minV), nil
        quietly = true
        s:SetValue(current)
        quietly = false
        Show(current)
    end
    function f:SetEnabled(on)
        s:SetEnabled(on and true or false)
        self:SetAlpha(on and 1 or 0.45)
    end
    f.label:SetText(label or "")
    f:Refresh()
    if opts.tip then Kit.Tooltip(s, nil, opts.tip) end
    return f
end

-- opts: numeric (inteiro), decimal, money (cobre), placeholder, multiline,
-- maxLetters, onEnter(texto, valor), onChange(texto, doJogador, valor),
-- onCommit(valor) (Enter ou sair da caixa, so se mudou).
function Kit.EditBox(parent, w, h, opts)
    opts = opts or {}
    h = h or (opts.multiline and 80 or 24)
    local shell = CreateFrame(opts.multiline and "Frame" or "EditBox", nil, parent, BACKDROP)
    shell:SetSize(w or 120, h)
    shell._piece = true
    Box(shell, "input", 0.96, "metal", 0.85)
    local e, scroll = shell, nil
    if opts.multiline then
        scroll = CreateFrame("ScrollFrame", nil, shell)
        scroll:SetPoint("TOPLEFT", 8, -7)
        scroll:SetPoint("BOTTOMRIGHT", -8, 7)
        e = CreateFrame("EditBox", nil, scroll)
        e:SetMultiLine(true)
        e:SetWidth(max(20, (w or 120) - 16))
        e:SetHeight(max(10, h - 14))
        scroll:SetScrollChild(e)
        shell:EnableMouse(true)
        shell:SetScript("OnMouseDown", NS.Wrap(function() e:SetFocus() end))
        shell:HookScript("OnSizeChanged", NS.Wrap(function(self)
            e:SetWidth(max(20, (self:GetWidth() or 0) - 16))
        end))
        local function Scroll(to)
            local range = scroll:GetVerticalScrollRange() or 0
            scroll:SetVerticalScroll(Clamp(to, 0, range))
        end
        shell:EnableMouseWheel(true)
        shell:SetScript("OnMouseWheel", NS.Wrap(function(_, d) Scroll((scroll:GetVerticalScroll() or 0) - d * 24) end))
        e:SetScript("OnCursorChanged", NS.Wrap(function(_, _, y, _, lineH)
            y, lineH = -(y or 0), lineH or 14
            local top, view = scroll:GetVerticalScroll() or 0, scroll:GetHeight() or 0
            if y < top then Scroll(y) elseif y + lineH > top + view then Scroll(y + lineH - view) end
        end))
    else
        e:SetTextInsets(8, 8, 0, 0)
    end
    shell.edit = e
    e:SetAutoFocus(false)
    if opts.maxLetters then e:SetMaxLetters(opts.maxLetters) end
    if opts.numeric and not opts.decimal then e:SetNumeric(true) end
    local function EditFont()
        local px = max(8, floor(12 * FontScale() + 0.5))
        if e:SetFont(Face(), px, "") == false then e:SetFont(FONT, px, "") end
        e:SetTextColor(FIXED.inputText[1], FIXED.inputText[2], FIXED.inputText[3])
    end
    EditFont()
    OnRelayout(EditFont)

    local hint = Text(e, 12, "inputDim"):OnDark()
    hint:SetPoint(opts.multiline and "TOPLEFT" or "LEFT", opts.multiline and 1 or 9, opts.multiline and -1 or 0)
    if not opts.multiline then hint:SetPoint("RIGHT", -6, 0) end
    hint:SetText(opts.placeholder or "")
    shell.placeholder = hint

    local last                                  -- ultimo valor aceito
    local setText = e.SetText
    local function Raw() return e:GetText() or "" end
    local function Parse(t)
        if opts.money then return NS.ParseMoney(t) end
        if opts.numeric or opts.decimal then return tonumber((t:gsub(",", "."))) end
        return t
    end
    local function Paint()
        local t = Raw()
        hint:SetShown(t == "")
        local bad = t ~= "" and Parse(t) == nil
        shell:SetBox("input", 0.96, bad and "red" or (shell.focused and "btnGold" or "metal"), shell.focused and 1 or 0.85)
    end
    function shell:GetValue() return Parse(Raw()) end
    function shell:SetValue(v)
        local t = ""
        if v ~= nil then
            if opts.money then t = NS.Money(max(0, tonumber(v) or 0)) else t = tostring(v) end
        end
        setText(e, t)
        if opts.multiline ~= true then e:SetCursorPosition(0) end
        last = Parse(t)
        Paint()
    end
    -- arruma o que ficou escrito; texto que nao da pra ler volta ao ultimo valor
    local function Commit()
        local t = Raw()
        local v = Parse(t)
        if (opts.money or opts.numeric or opts.decimal) then
            local before = last
            if v == nil and t ~= "" then v = last end
            shell:SetValue(v)
            last = v
            if v ~= before and opts.onCommit then NS.Safe(opts.onCommit, v) end
        elseif t ~= last then
            last = t
            if opts.onCommit then NS.Safe(opts.onCommit, t) end
        end
    end
    e:SetScript("OnTextChanged", NS.Wrap(function(_, user)
        Paint()
        if opts.onChange then opts.onChange(Raw(), user and true or false, Parse(Raw())) end
    end))
    e:SetScript("OnEscapePressed", NS.Wrap(function(self) self:ClearFocus() end))
    if not opts.multiline then
        e:SetScript("OnEnterPressed", NS.Wrap(function(self)
            local t = Raw()
            Commit()
            self:ClearFocus()
            if opts.onEnter then opts.onEnter(t, shell:GetValue()) end
        end))
    end
    e:SetScript("OnEditFocusGained", NS.Wrap(function(self)
        shell.focused = true
        if opts.money or opts.numeric or opts.decimal then self:HighlightText() end
        Paint()
    end))
    e:SetScript("OnEditFocusLost", NS.Wrap(function(self)
        shell.focused = false
        self:HighlightText(0, 0)
        Commit()
        Paint()
    end))
    function shell:SetPlaceholder(t) hint:SetText(t) end
    if scroll then
        for _, name in ipairs({ "GetText", "SetText", "SetFocus", "ClearFocus", "HasFocus", "HighlightText", "Insert", "SetMaxLetters" }) do
            shell[name] = function(_, ...) return e[name](e, ...) end
        end
    end
    shell:SetValue(nil)
    return shell
end

-------------------------------------------------------------------------------
-- Barra de rolagem fina: aparece so quando precisa.
-------------------------------------------------------------------------------
local BAR_W = 8
local function ScrollBar(parent, onScroll)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("VERTICAL")
    s:SetWidth(BAR_W)
    Fill(s, "band", 0.18):SetAllPoints()
    local thumb = Fill(s, "band", 0.75, "ARTWORK")
    thumb:SetSize(BAR_W, 24)
    s:SetThumbTexture(thumb)
    s:SetMinMaxValues(0, 0)
    s:SetValueStep(1)
    s:EnableMouse(true)
    local quietly
    s:SetScript("OnValueChanged", NS.Wrap(function(_, v)
        if not quietly then onScroll(v) end
    end))
    s:SetScript("OnEnter", NS.Wrap(function() thumb:SetFill("band", 1) end))
    s:SetScript("OnLeave", NS.Wrap(function() thumb:SetFill("band", 0.75) end))
    -- range = maximo da rolagem, share = parte visivel (0..1), at = posicao
    function s:Update(range, share, at)
        self:SetShown(range > 0)
        if range <= 0 then return end
        quietly = true
        local h = self:GetHeight() or 0
        thumb:SetHeight(max(18, floor(h * Clamp(share, 0, 1))))
        self:SetMinMaxValues(0, range)
        self:SetValue(at)
        quietly = false
    end
    s:Hide()
    return s
end

-- Area rolavel pra paginas longas (Ajustes). Encha area.content e diga a
-- altura com area:SetContentHeight(h).
function Kit.Scroll(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 200, h or 200)
    local view = CreateFrame("ScrollFrame", nil, f)
    view:SetPoint("TOPLEFT")
    view:SetPoint("BOTTOMRIGHT", -(BAR_W + 6), 0)
    local content = CreateFrame("Frame", nil, view)
    content:SetSize(max(1, (w or 200) - BAR_W - 6), 1)
    view:SetScrollChild(content)
    f.content, f.view = content, view
    local total, at = 1, 0
    local bar
    local function Update()
        local vh = view:GetHeight() or 0
        local range = max(0, total - vh)
        at = Clamp(at, 0, range)
        view:SetVerticalScroll(at)
        bar:Update(range, total > 0 and vh / total or 1, at)
    end
    bar = ScrollBar(f, function(v) at = v Update() end)
    bar:SetPoint("TOPRIGHT")
    bar:SetPoint("BOTTOMRIGHT")
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", NS.Wrap(function(_, d) at = at - d * 40 Update() end))
    f:HookScript("OnSizeChanged", NS.Wrap(function(self)
        content:SetWidth(max(1, (self:GetWidth() or 0) - BAR_W - 6))
        Update()
    end))
    function f:SetContentHeight(v) total = max(1, v or 1) content:SetHeight(total) Update() end
    function f:ScrollTo(y) at = y or 0 Update() end
    function f:GetScroll() return at end
    return f
end

-- Altura do texto quebrado em linhas numa largura (com a letra escolhida pelo
-- jogador): pra calcular opts.rowHeight de lista com altura variavel.
local ruler
function Kit.TextHeight(text, size, width)
    if text == nil or text == "" or NS.IsSecret(text) then return 0 end
    if not ruler then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetSize(10, 10)
        f:SetPoint("TOPLEFT")                   -- sem ancora o texto nao tem largura pra quebrar
        f:Hide()
        ruler = Text(f, 12, "text"):Wrap(100)
        ruler:SetPoint("TOPLEFT")
    end
    ruler:SetFontSize(size or 12)
    ruler:SetWidth(max(1, width or 100))
    ruler:SetText(text)
    return ceil(ruler:GetStringHeight() or 0)
end

-------------------------------------------------------------------------------
-- Lista virtual: so existem as linhas que cabem na tela.
-- opts.rowHeight = numero (rola de linha em linha) ou funcao(item, largura) ->
-- altura (rola por pixel; a linha cortada na beira continua certa).
-------------------------------------------------------------------------------
local ROW_MIN = 12
local function SortValue(col, item)
    local v
    if col.sortValue then
        local ok, r = NS.Safe(col.sortValue, item)
        v = ok and r or nil
    elseif type(item) == "table" then
        v = item[col.key]
    end
    if NS.IsSecret(v) then return nil end
    if type(v) == "boolean" then v = v and 1 or 0 end
    if type(v) == "string" then return v:lower() end
    if type(v) ~= "number" or v ~= v then return nil end
    return v
end

function Kit.List(parent, opts)
    opts = opts or {}
    local columns = opts.columns or { { key = "text", flex = true } }
    local L = CreateFrame("Frame", nil, parent)
    L:SetSize(opts.width or 300, opts.height or 200)
    L.rows, L.items = {}, {}
    local source, byKey = {}, {}
    local offset, visible = 0, 0
    local sortKey, sortDesc = opts.sortKey, opts.sortDesc and true or false
    local GAP = 8
    local slots = {}                            -- [key] = { x, w }
    local lastW, lastH, lastBar, lastFont
    local hasHeader = false
    for _, c in ipairs(columns) do
        byKey[c.key] = c
        if c.label then hasHeader = true end
    end
    local HEAD = hasHeader and 24 or 0
    local heightOf = type(opts.rowHeight) == "function" and opts.rowHeight or nil
    -- altura variavel: topo e altura de cada item, soma e rolagem, em pixels
    local tops, heights, total, scroll, viewH = {}, {}, 0, 0, 0

    local function RowHeight() return floor((opts.rowHeight or 24) * max(1, FontScale()) + 0.5) end

    -- cabecalho
    local head = CreateFrame("Frame", nil, L)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(max(1, HEAD))
    head:SetShown(hasHeader)
    Fill(head, "band", 0.16):SetAllPoints()
    local rule = Fill(head, "line", 0.45, "BORDER")
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT") rule:SetPoint("BOTTOMRIGHT")
    L.heads = {}

    local view = CreateFrame("Frame", nil, L)
    view:SetPoint("TOPLEFT", 0, -HEAD)
    view:SetPoint("BOTTOMRIGHT")
    L.view = view
    if heightOf then
        view._scrolls = true                    -- CheckLayout: linha cortada na beira e normal
        if view.SetClipsChildren then view:SetClipsChildren(true) end
    end
    local empty = Text(view, 12, "dim", "CENTER")
    empty:SetPoint("LEFT", 16, 0)
    empty:SetPoint("RIGHT", -16, 0)
    empty:SetWordWrap(true)
    empty:SetText(opts.empty or "Nada por aqui.")
    empty:Hide()
    L.emptyText = empty

    local function Total() return #L.items end
    local function MaxOffset() return max(0, Total() - visible) end

    local bar = ScrollBar(L, function(v)
        v = floor(v + 0.5)
        if heightOf then
            if v ~= scroll then
                scroll = v
                L:DrawRows()
            end
        elseif v ~= offset then
            offset = v
            L:Refresh()
        end
    end)
    bar:SetPoint("TOPRIGHT", 0, -HEAD - 2)
    bar:SetPoint("BOTTOMRIGHT", 0, 2)
    L.bar = bar

    local function PaintHeads()
        for key, b in pairs(L.heads) do
            local on = sortKey == key
            b.label:SetColor((on or b.hot) and "gold" or "dim")
            b.arrow:SetShown(on)
            if on then SetIcon(b.arrow, sortDesc and "down" or "up", "gold") end
        end
    end

    -- larguras: colunas fixas acompanham a letra enquanto couber; a flex fica
    -- com o resto; se nao couber, todas encolhem juntas (nunca passa da borda)
    local function Columns(width)
        local fixed, flexMin, flexes, hard = 0, 0, 0, 0
        for _, c in ipairs(columns) do
            if c.flex then
                flexes = flexes + 1
                flexMin = flexMin + (c.minWidth or 150)
                hard = hard + min(60, c.minWidth or 60)
            else
                fixed = fixed + (c.width or 60)
            end
        end
        local room = max(1, width - GAP * (#columns + 1))
        local k = 1
        if fixed > 0 then
            k = min(max(1, FontScale()), (room - flexMin) / fixed)
            if k < 1 then k = Clamp((room - hard) / fixed, 0.3, 1) end
        end
        local rest = max(0, room - fixed * k)
        local x = GAP
        for _, c in ipairs(columns) do
            local w = max(1, floor(c.flex and rest / flexes or (c.width or 60) * k))
            slots[c.key] = { x = x, w = w }
            x = x + w + GAP
        end
    end

    local function LayoutHead()
        for _, c in ipairs(columns) do
            local b, s = L.heads[c.key], slots[c.key]
            if b and s then
                b:ClearAllPoints()
                b:SetPoint("LEFT", s.x, 0)
                b:SetSize(s.w, HEAD)
                local arrow = c.sortable and 14 or 0
                b.label:ClearAllPoints()
                b.arrow:ClearAllPoints()
                b.label:SetWidth(max(1, s.w - arrow))
                if c.align == "RIGHT" then
                    b.label:SetPoint("RIGHT", 0, 0)
                    b.arrow:SetPoint("RIGHT", b.label, "RIGHT", -(ceil(min(Natural(b.label), s.w - arrow)) + 2), 0)
                elseif c.align == "CENTER" then
                    b.label:SetPoint("CENTER", 0, 0)
                    b.arrow:SetPoint("LEFT", b.label, "CENTER", ceil(min(Natural(b.label), s.w - arrow) / 2) + 1, 0)
                else
                    b.label:SetPoint("LEFT", 0, 0)
                    b.arrow:SetPoint("LEFT", b.label, "LEFT", ceil(min(Natural(b.label), s.w - arrow)) + 2, 0)
                end
                Adjust(b.label)
            end
        end
    end

    local function LayoutRow(row)
        for _, c in ipairs(columns) do
            local s, cell = slots[c.key], row.cells[c.key]
            local pad = c.pad or 0
            cell:ClearAllPoints()
            if c.top then cell:SetPoint("TOPLEFT", s.x + pad, -c.top) else cell:SetPoint("LEFT", s.x + pad, 0) end
            cell:SetWidth(max(1, s.w - pad))
        end
        for _, p in ipairs(row.placed) do
            local s = slots[p.key]
            if s then
                p.widget:ClearAllPoints()
                local dx = p.align == "RIGHT" and s.x + s.w or p.align == "CENTER" and s.x + s.w / 2 or s.x
                if p.top then
                    local at = p.align == "RIGHT" and "TOPRIGHT" or p.align == "CENTER" and "TOP" or "TOPLEFT"
                    p.widget:SetPoint(at, row, "TOPLEFT", dx + p.dx, -p.top)
                else
                    p.widget:SetPoint(p.align, row, "LEFT", dx + p.dx, 0)
                end
            end
        end
    end

    for _, c in ipairs(columns) do
        if hasHeader then
            local b = CreateFrame("Button", nil, head)
            b.label = Text(b, 11, "dim", c.align or "LEFT")
            b.arrow = b:CreateTexture(nil, "OVERLAY")
            b.arrow:SetSize(12, 12)
            b.arrow:Hide()
            b.Skin = PaintHeads
            Interactive(b, function()
                if not c.sortable then return end
                local desc = c.descFirst and true or false
                if sortKey == c.key then desc = not sortDesc end
                L:SetSort(c.key, desc)
            end)
            b.label:Shrink(0.8)
            b.label:SetText(c.label or "")
            if c.tip then b:SetTip(c.tip) end
            b:SetEnabled(c.sortable and true or false)
            L.heads[c.key] = b
        end
    end

    local function CutTip(row)
        local lines
        for _, c in ipairs(columns) do
            local cell = row.cells[c.key]
            local raw = fonts[cell].raw
            if raw and raw ~= "" and IsCut(cell) then
                lines = lines or {}
                lines[#lines + 1] = raw
            end
        end
        lines = CutTexts(row._cuts, lines)
        if not lines then return end
        GameTooltip:SetOwner(row, "ANCHOR_TOP")
        AddLines(lines, true)
        GameTooltip:Show()
    end
    local Leave
    local function Enter(row)
        row.hot = true
        row.hover:Show()
        row:SetScript("OnUpdate", function(self) if not self:IsMouseOver() then Leave(self) end end)
        if row.item == nil then return end
        if opts.onEnter then
            GameTooltip:Hide()
            NS.Safe(opts.onEnter, row.item, row)
            if GameTooltip:IsShown() then return end
        end
        if not row._tip then CutTip(row) end    -- com Kit.Tooltip(row, ...), ele mostra a dica
    end
    Leave = function(row)
        if not row.hot then return end
        row.hot = false
        row:SetScript("OnUpdate", nil)
        row.hover:Hide()
        GameTooltip:Hide()
        if opts.onLeave and row.item ~= nil then NS.Safe(opts.onLeave, row.item, row) end
    end

    local function NewRow(i)
        local row = CreateFrame("Button", nil, view)
        row._kitButton, row._listRow = true, true
        row.cells, row.placed = {}, {}
        row.stripe = Fill(row, "band", 0.05)
        row.stripe:SetAllPoints()
        row.stripe:SetShown(i % 2 == 0)
        row.mark = Fill(row, "band", 0.26, "BACKGROUND", 1)
        row.mark:SetAllPoints()
        row.mark:Hide()
        row.hover = Fill(row, "band", 0.16, "BACKGROUND", 2)
        row.hover:SetAllPoints()
        row.hover:Hide()
        local line = Fill(row, "line", 0.18, "BORDER")
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT") line:SetPoint("BOTTOMRIGHT")
        for _, c in ipairs(columns) do
            local cell = Text(row, c.size or 12, c.color or "text", c.align or "LEFT")
            if c.wrap then cell:Wrap() end
            fonts[cell].cutOk = true
            row.cells[c.key] = cell
        end
        -- prende um botao/icone da linha a uma coluna (reposiciona sozinho);
        -- top = distancia do alto da linha (sem ele, no meio)
        function row:Place(widget, key, align, dx, top)
            self.placed[#self.placed + 1] = { widget = widget, key = key, align = align or "LEFT", dx = dx or 0, top = top }
        end
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", NS.Wrap(function(self, button)
            if self.item ~= nil and opts.onClick then opts.onClick(self.item, button, self) end
        end))
        row:SetScript("OnEnter", NS.Wrap(function(self) if not self.hot then Enter(self) end end))
        -- em cima de um botao da propria linha ela continua acesa
        row:SetScript("OnLeave", NS.Wrap(function(self)
            if not self:IsMouseOver() then Leave(self) end
        end))
        row:SetScript("OnHide", NS.Wrap(Leave))
        if opts.makeRow then NS.Safe(opts.makeRow, row) end
        L.rows[i] = row
        return row
    end

    local function DefaultDraw(row, item)
        for _, c in ipairs(columns) do
            local v = type(item) == "table" and item[c.key] or nil
            if type(item) ~= "table" and c == columns[1] then v = item end
            row.cells[c.key]:SetText(v == nil and "" or tostring(v))
        end
    end

    local function Measure()
        local w, h = L:GetWidth() or 0, L:GetHeight() or 0
        local rowH = RowHeight()
        visible = max(0, floor((h - HEAD) / rowH))
        local needBar = Total() > visible
        if w == lastW and h == lastH and needBar == lastBar and lastFont == FontScale() then return end
        lastW, lastH, lastBar, lastFont = w, h, needBar, FontScale()
        local inner = max(1, w - (needBar and BAR_W + 4 or 0))
        Columns(inner)
        LayoutHead()
        for i, row in ipairs(L.rows) do
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
            row:SetSize(inner, rowH)
            LayoutRow(row)
        end
        L.innerWidth, L.rowHeight = inner, rowH
    end

    local function Fill1(row, item, index)
        local hot = row.hot and row.item ~= item
        if hot then Leave(row) end
        row.item, row.index = item, index
        for _, c in ipairs(columns) do row.cells[c.key]:SetColor(c.color or "text") end
        row.mark:SetShown(opts.isSelected ~= nil and select(2, NS.Safe(opts.isSelected, item)) and true or false)
        row:Show()
        NS.Safe(opts.draw or DefaultDraw, row, item, index)
        if hot then Enter(row) end
    end
    local function HideFrom(n)
        for i = n, #L.rows do
            local row = L.rows[i]
            row:Hide()
            row.item, row.index = nil, nil
        end
        empty:SetShown(Total() == 0)
    end

    -- Altura variavel ------------------------------------------------------
    local function Heights(inner)
        Columns(inner)
        local y = 0
        for i, item in ipairs(L.items) do
            local ok, v = NS.Safe(heightOf, item, inner)
            if not ok or type(v) ~= "number" or v ~= v or v == math.huge then v = 24 end
            v = max(ROW_MIN, floor(v + 0.5))
            tops[i], heights[i] = y, v
            y = y + v
        end
        total = y
    end
    local function MeasureItems()
        local w, h = L:GetWidth() or 0, L:GetHeight() or 0
        viewH = max(0, h - HEAD)
        local inner = max(1, w)
        Heights(inner)
        if total > viewH then
            inner = max(1, w - BAR_W - 4)       -- a barra tira largura: o texto pode quebrar mais
            Heights(inner)
        end
        if inner ~= L.innerWidth or lastFont ~= FontScale() then
            L.innerWidth, lastFont = inner, FontScale()
            LayoutHead()
            for _, row in ipairs(L.rows) do
                row:SetWidth(inner)
                LayoutRow(row)
            end
        end
    end
    -- primeiro item que aparece na rolagem atual (busca binaria)
    local function FirstAt(y)
        local lo, hi = 1, Total()
        while lo < hi do
            local mid = floor((lo + hi) / 2)
            if tops[mid] + heights[mid] > y then hi = mid else lo = mid + 1 end
        end
        return lo
    end
    -- so desenha: a rolagem nao precisa medir de novo
    function L:DrawRows()
        scroll = Clamp(scroll, 0, max(0, total - viewH))
        local n, i = 0, FirstAt(scroll)
        offset = i - 1
        while i <= Total() and tops[i] - scroll < viewH do
            n = n + 1
            local row = self.rows[n]
            if not row then
                row = NewRow(n)
                row:SetWidth(self.innerWidth)
                LayoutRow(row)
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, scroll - tops[i])
            row:SetSize(self.innerWidth, heights[i])
            row.stripe:SetShown(i % 2 == 0)
            Fill1(row, self.items[i], i)
            i = i + 1
        end
        visible = n
        HideFrom(n + 1)
        bar:Update(max(0, total - viewH), total > 0 and viewH / total or 1, scroll)
    end
    -- largura util de uma coluna agora (serve dentro de rowHeight)
    function L:ColumnWidth(key)
        local s, c = slots[key], byKey[key]
        return s and max(1, s.w - (c.pad or 0)) or 0
    end

    -- Redesenha so as linhas visiveis (e mede de novo, se a altura varia).
    function L:Refresh()
        if (self:GetWidth() or 0) < 20 then return end
        if heightOf then
            MeasureItems()
            self:DrawRows()
            return
        end
        Measure()
        offset = Clamp(offset, 0, MaxOffset())
        local n = min(visible, Total() - offset)
        for i = 1, n do
            local row = self.rows[i]
            if not row then
                row = NewRow(i)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowHeight)
                row:SetSize(self.innerWidth, self.rowHeight)
                LayoutRow(row)
            end
            Fill1(row, self.items[offset + i], offset + i)
        end
        HideFrom(n + 1)
        bar:Update(MaxOffset(), Total() > 0 and visible / Total() or 1, offset)
    end

    local function ApplySort()
        local col = sortKey and byKey[sortKey]
        L.items = {}
        for i = 1, #source do L.items[i] = source[i] end
        if not col or opts.onSort then return end
        local keys = {}
        for i, item in ipairs(source) do keys[i] = { v = SortValue(col, item), i = i, item = item } end
        table.sort(keys, function(a, b)
            local x, y = a.v, b.v
            if x == nil or y == nil then
                if x == nil and y == nil then return a.i < b.i end
                return y == nil                  -- sem valor vai pro fim, sempre
            end
            if type(x) ~= type(y) then return type(x) == "number" end
            if x == y then return a.i < b.i end
            if sortDesc then return x > y end
            return x < y
        end)
        for i = 1, #keys do L.items[i] = keys[i].item end
    end

    -- A lista guarda uma copia: mexer no array depois pede outro SetItems.
    function L:SetItems(items)
        source = {}
        if type(items) == "table" then for i = 1, #items do source[i] = items[i] end end
        ApplySort()
        self:Refresh()
    end
    function L:GetItems() return self.items end
    -- Com opts.onSort a tela ordena e chama SetItems; sem ele a lista ordena.
    function L:SetSort(key, desc)
        sortKey, sortDesc = key, desc and true or false
        PaintHeads()
        if opts.onSort then
            NS.Safe(opts.onSort, sortKey, sortDesc)
        else
            ApplySort()
        end
        offset, scroll = 0, 0
        self:Refresh()
    end
    function L:GetSort() return sortKey, sortDesc end
    function L:ScrollTo(index)
        index = Clamp(floor(tonumber(index) or 1), 1, max(1, Total()))
        if heightOf then
            local y, h = tops[index], heights[index]
            if y then
                -- item mais alto que a lista: mostra o comeco dele
                if y < scroll or h >= viewH then scroll = y
                elseif y + h > scroll + viewH then scroll = y + h - viewH end
            end
            self:Refresh()
            return
        end
        if index <= offset then offset = index - 1
        elseif index > offset + visible then offset = index - visible end
        self:Refresh()
    end
    function L:GetOffset() return offset end
    function L:VisibleRows() return visible end
    function L:SetEmpty(t) empty:SetText(t) end

    L:EnableMouseWheel(true)
    L:SetScript("OnMouseWheel", NS.Wrap(function(_, d)
        if heightOf then
            local at = scroll
            scroll = Clamp(scroll - d * 60, 0, max(0, total - viewH))
            if scroll ~= at then L:DrawRows() end
            return
        end
        local to = Clamp(offset - d * 3, 0, MaxOffset())
        if to ~= offset then
            offset = to
            L:Refresh()
        end
    end))
    L:HookScript("OnSizeChanged", NS.Wrap(function(self) self:Refresh() end))
    L:HookScript("OnShow", NS.Wrap(function(self) self:Refresh() end))
    Kit.OnPaint(L, PaintHeads)
    OnRelayout(function() lastW = nil L:Refresh() end)
    L:Refresh()
    return L
end

-------------------------------------------------------------------------------
-- Escolha em lista (popup proprio: o menu do jogo contamina a interface).
-------------------------------------------------------------------------------
local popup
local POPUP_ROWS = 12

local function ClosePopup() if popup and popup:IsShown() then popup:Hide() end end
Kit.CloseMenus = ClosePopup

-- O teclado so e ouvido fora de combate: em luta o jogo proibe devolver a
-- tecla, e o popup engoliria os atalhos do jogador.
local function PopupKeys(on)
    if not popup then return end
    if on and not NS.InCombat() then
        popup:SetPropagateKeyboardInput(true)
        popup:EnableKeyboard(true)
    else
        popup:EnableKeyboard(false)
    end
end

local function GetPopup()
    if popup then return popup end
    popup = CreateFrame("Frame", "EncantadorKitPopup", UIParent, BACKDROP)
    popup:Hide()
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:EnableKeyboard(false)
    Box(popup, "card", 1, "edge", 1)
    popup.list = Kit.List(popup, {
        rowHeight = 22, columns = { { key = "label", flex = true, pad = 18 } },
        empty = "Nada para escolher.",
        makeRow = function(row)
            row.check = row:CreateTexture(nil, "ARTWORK")
            row.check:SetSize(13, 13)
            row:Place(row.check, "label")
        end,
        draw = function(row, o)
            row.cells.label:SetColor(o.header and "gold" or o.disabled and "grey" or "text")
            row.cells.label:SetText(o.label or tostring(o.value))
            local on = not o.header and o.value == popup.current
            row.check:SetShown(on)
            if on then SetIcon(row.check, "check", "gold") end
        end,
        onEnter = function(o, row)
            if o.tip then
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                AddLines(o.tip, true)
                GameTooltip:Show()
            end
        end,
        onClick = function(o)
            if o.header or o.disabled then return end
            local pick = popup.pick
            ClosePopup()
            if pick then pick(o.value) end
        end,
    })
    popup.list:SetPoint("TOPLEFT", 5, -5)
    popup.list:SetPoint("BOTTOMRIGHT", -5, 5)
    popup.measure = Text(popup, 12, "text")
    popup.measure:Hide()
    popup:SetScript("OnKeyDown", NS.Wrap(function(self, key)
        if key ~= "ESCAPE" then return end
        -- fecha so o popup; a janela atras fica
        if not NS.InCombat() then self:SetPropagateKeyboardInput(false) end
        NS.After(0, ClosePopup)
    end))
    popup:SetScript("OnHide", NS.Wrap(function(self)
        PopupKeys(false)
        if self.catcher then self.catcher:Hide() end
        local owner = self.owner
        self.owner, self.pick = nil, nil
        if owner then owner:SetOn(false) end
    end))
    if UISpecialFrames then table.insert(UISpecialFrames, "EncantadorKitPopup") end
    -- cliente sem o evento de clique global: uma folha invisivel pega o clique
    if not NS.HasEvent("GLOBAL_MOUSE_DOWN") then
        local c = CreateFrame("Button", nil, UIParent)
        c:SetFrameStrata("FULLSCREEN")
        c:SetAllPoints(UIParent)
        c:SetScript("OnMouseDown", NS.Wrap(ClosePopup))
        c:Hide()
        popup.catcher = c
    end
    return popup
end

NS.On("GLOBAL_MOUSE_DOWN", function()
    if not (popup and popup:IsShown()) then return end
    if popup:IsMouseOver() or (popup.owner and popup.owner:IsMouseOver()) then return end
    ClosePopup()
end)
NS.On("PLAYER_REGEN_DISABLED", function() PopupKeys(false) end)
NS.On("PLAYER_REGEN_ENABLED", function() if popup and popup:IsShown() then PopupKeys(true) end end)

local function OpenPopup(owner, options, current, pick)
    local p = GetPopup()
    ClosePopup()
    p.owner, p.current, p.pick = owner, current, pick
    local w = owner:GetWidth() or 120
    for i = 1, min(#options, 200) do
        p.measure:SetText(options[i].label or tostring(options[i].value))
        w = max(w, min(380, ceil(Natural(p.measure)) + 18 + 16 + 24))
    end
    local rowH = floor(22 * max(1, FontScale()) + 0.5)
    local rows = Clamp(#options, 1, POPUP_ROWS)
    local h = rows * rowH + 10
    local base = UIParent:GetEffectiveScale() or 1
    p:SetScale((owner:GetEffectiveScale() or 1) / (base > 0 and base or 1))
    p:SetSize(w, h)
    p:ClearAllPoints()
    local bottom, top = owner:GetBottom(), owner:GetTop()
    if bottom and top and bottom - h < 4 and top + h < (UIParent:GetHeight() or 768) / (p:GetScale() or 1) then
        p:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 2)
    else
        p:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    end
    if p.catcher then p.catcher:Show() end
    p:Show()
    PopupKeys(true)
    p.list:SetItems(options)
    p.list:ScrollTo(1)
    for i, o in ipairs(options) do
        if not o.header and o.value == current then p.list:ScrollTo(i) break end
    end
    owner:SetOn(true)
end

-- options: { { value=, label=, tip=, disabled=, header= }, ... } ou funcao.
-- kind = "normal": com a placa dos botoes, pra ficar numa fila com eles
function Kit.Dropdown(parent, w, options, get, set, tip, kind)
    local b = Kit.Button(parent, "", w or 140, 24, nil, tip, kind or "quiet")
    b.isDropdown = true
    local arrow = b:CreateTexture(nil, "ARTWORK", nil, 2)
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -7, 0)
    -- o texto fica a esquerda e termina antes da seta
    local function Place()
        b.label:ClearAllPoints()
        local pad = kind and PlatePad(b:GetWidth() or 140, b:GetHeight() or 24) or 8
        b.label:SetPoint("LEFT", pad, 0)
        b.label:SetPoint("RIGHT", -pad - 15, 0)
        b.label:SetJustifyH("LEFT")
        arrow:ClearAllPoints()
        arrow:SetPoint("RIGHT", kind and -pad or -7, 0)
        Adjust(b.label)
    end
    b:HookScript("OnSizeChanged", NS.Wrap(Place))
    local skin = b.Skin
    function b:Skin()
        skin(self)
        SetIcon(arrow, self.on and "up" or "down", kind and "btnText" or self.on and "gold" or "text")
    end
    local function Options()
        local o = options
        if type(o) == "function" then
            local ok, r = NS.Safe(o)
            o = ok and r or nil
        end
        return type(o) == "table" and o or {}
    end
    function b:Refresh()
        local ok, v = NS.Safe(get)
        local label
        for _, o in ipairs(Options()) do
            if not o.header and ok and o.value == v then label = o.label or tostring(o.value) break end
        end
        self:SetLabel(label or "Escolher...")
        Place()
    end
    function b:SetOptions(o) options = o self:Refresh() end
    function b:IsOpen() return popup ~= nil and popup:IsShown() and popup.owner == self end
    function b:Close() if self:IsOpen() then ClosePopup() end end
    b:SetOnClick(function(self)
        if self:IsOpen() then ClosePopup() return end
        local _, v = NS.Safe(get)
        OpenPopup(self, Options(), v, function(value)
            NS.Safe(set, value)
            self:Refresh()
        end)
    end)
    b:HookScript("OnHide", NS.Wrap(function(self) self:Close() end))
    Kit.OnPaint(b, function(self) self:Skin() end)
    OnRelayout(Place)
    b:Refresh()
    return b
end

-------------------------------------------------------------------------------
-- Janela, painel e secao
-------------------------------------------------------------------------------
local function Refreshable(f)
    local list = {}
    -- fn roda quando a tela aparece, e de novo se o tema, o idioma ou a letra
    -- mudar com ela aberta
    function f:OnShowRefresh(fn) list[#list + 1] = fn return self end
    function f:Refresh() for i = 1, #list do NS.Safe(list[i], self) end end
    f:HookScript("OnShow", NS.Wrap(function(self) self:Refresh() end))
end

-- Posicao em ui.pos[chave], em unidades de tela (trocar o tamanho nao tira o
-- quadro do lugar). Salvo torto (tipo errado, NaN, longe demais) = padrao.
local POINTS = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 1, CENTER = 1, RIGHT = 1, BOTTOMLEFT = 1, BOTTOM = 1, BOTTOMRIGHT = 1 }
local function Offset(v) return type(v) == "number" and v == v and abs(v) < 20000 end

function Kit.SavePosition(f, key)
    local p, _, rp, x, y = f:GetPoint(1)
    if not p then return end
    local s = f._scale or 1
    UI().pos[key] = { p = p, rp = rp or p, x = floor((x or 0) * s + 0.5), y = floor((y or 0) * s + 0.5) }
end

-- p, x, y = lugar de fabrica
function Kit.RestorePosition(f, key, p, x, y)
    local s, saved = f._scale or 1, UI().pos[key]
    f:ClearAllPoints()
    if type(saved) == "table" and POINTS[saved.p or 0] and POINTS[saved.rp or 0] and Offset(saved.x) and Offset(saved.y) then
        f:SetPoint(saved.p, UIParent, saved.rp, saved.x / s, saved.y / s)
    else
        p = POINTS[p or 0] and p or "CENTER"
        f:SetPoint(p, UIParent, p, (x or 0) / s, (y or 0) / s)
    end
end

-- Quadro que ganhou botao seguro dentro nao abre, fecha nem anda em combate.
local function Blocked(f) return NS.InCombat() and f:IsProtected() == true end

-- Peca da moldura (recorte de Art/Frame) em tamanho natural.
local function Piece(f, x, y, w, h, flip, layer, sub)
    local t = f:CreateTexture(nil, layer or "BORDER", nil, sub or 0)
    if UseArt(t, "Frame", "wood") then Crop(t, x, y, w, h, 512, 512, flip) end
    t:SetSize(w, h)
    return t
end

local HEADER = 40

local function WoodFrame(win, medal, icon)
    -- madeira so embaixo da moldura: atras da pagina fica vazio, pra
    -- SetPageAlpha mostrar o jogo
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 40 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 19 },
        { "TOPLEFT", "BOTTOMLEFT", 20 }, { "TOPRIGHT", "BOTTOMRIGHT", 20 } }) do
        local under = Fill(win, "wood", 1, "BACKGROUND", -8)
        under:SetPoint(side[1])
        under:SetPoint(side[2])
        if side[3] then under:SetWidth(side[3]) else under:SetHeight(side[4]) end
    end
    PageBackground(win, 18, 38, 18, 17, nil, true)
    -- lados: voluta em cima e embaixo, meio liso que estica
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local flip = side == "LEFT"
        local a = Piece(win, 492, HEADER, 20, 72, flip)
        a:SetPoint("TOP" .. side, 0, -HEADER)
        local z = Piece(win, 492, 410, 20, 83, flip)
        z:SetPoint("BOTTOM" .. side, 0, 19)
        local m = Piece(win, 492, 160, 20, 200, flip)
        m:SetPoint("TOPLEFT", a, "BOTTOMLEFT")
        m:SetPoint("BOTTOMRIGHT", z, "TOPRIGHT")
    end
    -- embaixo: rebites nos cantos
    local bl = Piece(win, 0, 493, 88, 19)
    bl:SetPoint("BOTTOMLEFT")
    local br = Piece(win, 424, 493, 88, 19)
    br:SetPoint("BOTTOMRIGHT")
    local bm = Piece(win, 110, 493, 290, 19)
    bm:SetPoint("TOPLEFT", bl, "TOPRIGHT")
    bm:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    -- em cima: canto, voluta, liso, corrente, ponta | placa | o mesmo espelhado
    local top = {
        strip = Piece(win, 407, 0, 16, HEADER),
        corner = Piece(win, 482, 0, 30, HEADER, false, "BORDER", 2),
        left = Piece(win, 482, 0, 30, HEADER, true, "BORDER", 2),
        mid = Piece(win, 176, 0, 160, HEADER, false, "BORDER", 2),
    }
    top.strip:SetPoint("TOPLEFT")
    top.strip:SetPoint("TOPRIGHT")
    top.corner:SetPoint("TOPRIGHT")
    top.left:SetPoint("TOPLEFT")
    top.mid:SetPoint("TOP")
    for _, side in ipairs({ "L", "R" }) do
        local flip = side == "L"
        top["cap" .. side] = Piece(win, 338, 0, 22, HEADER, flip, "BORDER", 2)
        top["chain" .. side] = Piece(win, 360, 0, 46, HEADER, flip, "BORDER", 1)
        top["scroll" .. side] = Piece(win, 424, 0, 58, HEADER, flip, "BORDER", 1)
    end
    top.capL:SetPoint("TOPRIGHT", top.mid, "TOPLEFT")
    top.capR:SetPoint("TOPLEFT", top.mid, "TOPRIGHT")
    top.chainL:SetPoint("TOPRIGHT", top.capL, "TOPLEFT")
    top.chainR:SetPoint("TOPLEFT", top.capR, "TOPRIGHT")
    local cornerL = medal and 66 or 30
    top.scrollL:SetPoint("TOPLEFT", cornerL, 0)
    top.scrollR:SetPoint("TOPRIGHT", -30, 0)

    local art = win:CreateTexture(nil, "ARTWORK", nil, 2)
    win.icon = art
    if medal then
        local ring = Piece(win, 0, 0, 68, 68, false, "ARTWORK", 1)
        ring:SetPoint("TOPLEFT")
        ring:SetShown(not ring._flat)
        art:SetSize(48, 48)
        art:SetPoint("CENTER", win, "TOPLEFT", 32.5, -32.5)
        if win.CreateMaskTexture and art.AddMaskTexture then
            local m = win:CreateMaskTexture()
            m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            m:SetAllPoints(art)
            pcall(art.AddMaskTexture, art, m)
        end
    else
        art:SetSize(17, 17)
        art:SetPoint("CENTER", win, "TOPLEFT", 15, -14.5)
    end
    SetIcon(art, icon or ART .. "Icon")

    -- a placa acompanha o titulo; enfeite so entra se couber
    return function(titleWidth, buttons)
        local w = win:GetWidth() or 0
        local right = 30 + (buttons or 0)
        local room = w - 2 * (max(cornerL, right) + 22)
        local mid = Clamp(titleWidth + 16, 90, max(90, room))
        top.mid:SetWidth(mid)
        local half = w / 2 - mid / 2 - 22
        for _, s in ipairs({ { "L", cornerL }, { "R", right } }) do
            local free = half - s[2]
            top["chain" .. s[1]]:SetShown(free >= 46)
            top["scroll" .. s[1]]:SetShown(free >= 104 and (s[1] == "L" or right == 30))
        end
        return mid
    end
end

-- opts: escClose, strata, icon (textura do medalhao), medal = false (janela
-- pequena, sem medalhao), noFooter, x, y,
-- resizable = { minW, minH, maxW, maxH, onSize } (Kit.Resizable, do KitExtra),
-- headerRows = n (SetHeaderRows).
function Kit.Window(name, title, w, h, opts)
    opts = opts or {}
    if type(name) == "string" and not name:find("^Encantador") then name = "Encantador" .. name end
    local win = CreateFrame("Frame", name, UIParent)
    win:Hide()
    win.key = name
    win:SetSize(w or 640, h or 480)
    win:SetFrameStrata(opts.strata or "MEDIUM")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    if win.SetDontSavePosition then win:SetDontSavePosition(true) end
    Refreshable(win)

    local medal = opts.medal ~= false
    local shapeTop = WoodFrame(win, medal, opts.icon)
    win.title = Text(win, 19, "btnGold", "CENTER", TITLE_FONT):OnDark()
    win.title:SetPoint("CENTER", win, "TOP", 0, -19)
    fonts[win.title].cutOk = true

    local headButtons = 0
    local function Top()
        Font(win.title, max(10, floor(19 * min(FontScale(), 1.15) + 0.5)))
        local need = ceil(Natural(win.title)) + 2
        local mid = shapeTop(need, headButtons)
        local px = fonts[win.title].px
        while need > mid + 16 and px > 11 do
            px = px - 1
            Font(win.title, px)
            need = ceil(Natural(win.title)) + 2
        end
        win.title:SetWidth(mid + 18)
    end
    function win:SetTitle(t)
        self.title:SetText(t)
        Top()
    end

    -- area do titulo: arrasta; Ctrl + roda = tamanho, Shift + roda = letra
    local drag = CreateFrame("Frame", nil, win)
    win.drag = drag
    drag:SetPoint("TOPLEFT")
    drag:SetPoint("TOPRIGHT")
    drag:SetHeight(HEADER)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    local moving
    local function Stop()
        if not moving then return end
        moving = false
        win:StopMovingOrSizing()
        if win.SetUserPlaced then pcall(win.SetUserPlaced, win, false) end
        Kit.SavePosition(win, win.key or "?")
    end
    drag:SetScript("OnDragStart", NS.Wrap(function()
        if UI().locked == true or Blocked(win) then return end
        moving = true
        win:StartMoving()
    end))
    drag:SetScript("OnDragStop", NS.Wrap(Stop))
    win:HookScript("OnHide", NS.Wrap(Stop))
    NS.On("PLAYER_REGEN_DISABLED", Stop)         -- em combate o jogo nao deixa mais soltar a janela
    drag:EnableMouseWheel(true)
    drag:SetScript("OnMouseWheel", NS.Wrap(function(_, d)
        if IsControlKeyDown() then Kit.SetScale(UIScale() + d * 0.05)
        elseif IsShiftKeyDown() then Kit.SetFontScale(FontScale() + d * 0.05) end
    end))

    function win:RestorePosition() Kit.RestorePosition(self, self.key or "?", "CENTER", opts.x, opts.y) end
    function win:ResetPosition()
        UI().pos[self.key or "?"] = nil
        if not Blocked(self) then self:RestorePosition() end
    end
    function win:ApplyScale()
        if Blocked(self) then
            NS.AfterCombat(function() self:ApplyScale() end)
            return
        end
        self._scale = UIScale()
        self:SetScale(self._scale)
        self:RestorePosition()
    end

    -- abrir e fechar por aqui: avisa em vez de dar erro do jogo em combate
    function win:Open()
        if self:IsShown() then return true end
        if Blocked(self) then
            Kit.Toast("Em combate não dá para abrir esta janela.", "warn")
            return false
        end
        self:Show()
        if self.Raise then self:Raise() end
        return true
    end
    function win:Close()
        if not self:IsShown() then return true end
        if Blocked(self) then
            Kit.Toast("Em combate não dá para fechar esta janela.", "warn")
            return false
        end
        self:Hide()
        return true
    end
    function win:Toggle() if self:IsShown() then return self:Close() end return self:Open() end

    -- fechar: o soquete vermelho ja esta pintado na moldura
    local close = CreateFrame("Button", nil, win)
    win.close = close
    close:SetSize(24, 24)
    close:SetPoint("CENTER", win, "TOPRIGHT", -15.5, -14.5)
    close:SetFrameLevel((drag:GetFrameLevel() or 1) + 5)
    local x = close:CreateTexture(nil, "ARTWORK")
    x:SetSize(13, 13)
    x:SetPoint("CENTER")
    SetIcon(x, "close")
    function close:Skin()
        local c = Color(self.hot and "white" or "btnText")
        local k = self.down and 0.7 or 1
        x:SetVertexColor(c[1] * k, c[2] * k, c[3] * k)
    end
    Interactive(close, function() win:Close() end)
    close:SetTip("Fechar")

    -- botao redondo na moldura, a esquerda do fechar
    function win:AddHeaderButton(icon, tip, onClick)
        local b = Kit.IconButton(self, icon, 22, tip, onClick)
        b:SetPoint("CENTER", self, "TOPRIGHT", -15.5 - 27 - headButtons, -18)
        b:SetFrameLevel((drag:GetFrameLevel() or 1) + 5)
        headButtons = headButtons + 25
        Top()
        return b
    end

    win.footer = Text(win, 11, "dim")
    win.footer:SetPoint("BOTTOMLEFT", 42, 30)
    win.footer:SetPoint("BOTTOMRIGHT", -42, 30)
    win.footer:Shrink(0.85)
    win.footer:SetShown(not opts.noFooter)
    win.body = CreateFrame("Frame", nil, win)
    win.body:SetPoint("TOPLEFT", 36, medal and -66 or -54)
    win.body:SetPoint("BOTTOMRIGHT", -36, opts.noFooter and 32 or 48)
    win.body._bounds = true
    win.bodyWidth = (w or 640) - 72
    win.bodyHeight = (h or 480) - (medal and 66 or 54) - (opts.noFooter and 32 or 48)
    win.headHeight, win.hasMedal = HEADER, medal

    -- n linhas de controles entre a moldura e o corpo (0 a 3), que continuam
    -- na tela quando a janela e minimizada. win.header2.rows[i] = uma linha de
    -- 26 px de altura. Chamar ao montar a janela.
    function win:SetHeaderRows(n)
        n = Clamp(floor(tonumber(n) or 0), 0, 3)
        if Blocked(self) then return self.header2 end
        local h2 = self.header2
        if not h2 then
            h2 = CreateFrame("Frame", nil, self)
            h2:SetFrameLevel((drag:GetFrameLevel() or 1) + 2)
            h2:SetPoint("TOPLEFT", medal and 76 or 36, -50)
            h2:SetPoint("TOPRIGHT", -36, -50)
            h2._bounds = true
            h2.rows = {}
            self.header2 = h2
        end
        for i = 1, n do
            local row = h2.rows[i]
            if not row then
                row = CreateFrame("Frame", nil, h2)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
                row:SetPoint("TOPRIGHT", 0, -(i - 1) * 28)
                row:SetHeight(26)
                h2.rows[i] = row
            end
            row:Show()
        end
        for i = n + 1, #h2.rows do h2.rows[i]:Hide() end
        h2:SetHeight(max(1, n * 28 - 2))
        h2:SetShown(n > 0)
        self.headerRows = n
        self.headHeight = n > 0 and 54 + 28 * n or HEADER
        local top = n > 0 and 56 + 28 * n or (medal and 66 or 54)
        self.body:ClearAllPoints()
        self.body:SetPoint("TOPLEFT", 36, -top)
        self.body:SetPoint("BOTTOMRIGHT", -36, opts.noFooter and 32 or 48)
        self.bodyHeight = (h or 480) - top - (opts.noFooter and 32 or 48)
        if self.minimized then self:SetHeight(self.headHeight) end
        return h2
    end

    win:HookScript("OnSizeChanged", NS.Wrap(Top))
    win:HookScript("OnHide", NS.Wrap(ClosePopup))
    win:SetTitle(title or "Encantador")
    OnRelayout(Top)
    if opts.escClose and name and UISpecialFrames then table.insert(UISpecialFrames, name) end
    windows[#windows + 1] = win
    win:ApplyScale()
    if opts.headerRows then win:SetHeaderRows(opts.headerRows) end
    local rs = opts.resizable
    if type(rs) == "table" and Kit.Resizable then
        Kit.Resizable(win, win.key, rs[1], rs[2], rs[3], rs[4], rs[5])
    end
    return win
end

-- Painel de pagina pra embutir (aba da casa de leiloes). w/h nil = a tela ancora.
-- opts: small = cartao pequeno (beira fina, margem 12, sem rodape; minimo 48 px),
-- bare = sem fundo nem margem (so agrupa), follow = segue ui.opacity.
function Kit.Panel(parent, w, h, opts)
    opts = opts or {}
    local small, bare = opts.small, opts.bare
    local f = CreateFrame("Frame", nil, parent)
    if w and h then f:SetSize(w, h) end
    f:EnableMouse(not bare)
    Refreshable(f)
    if not bare then
        PageBackground(f, 2, 2, 2, 2, small and 20 or nil, opts.follow)
        Edges(f, "wood", 1, 2)
        Edges(f, "metal", 0.9, 1, "BORDER", 2)
    end
    f.footer = Text(f, 11, "dim")
    f.footer:SetPoint("BOTTOMLEFT", 26, 17)
    f.footer:SetPoint("BOTTOMRIGHT", -26, 17)
    f.footer:Shrink(0.85)
    f.footer:SetShown(not small and not bare)
    f.body = CreateFrame("Frame", nil, f)
    local side, top, bottom = 20, 16, 36
    if bare then side, top, bottom = 0, 0, 0 elseif small then side, top, bottom = 12, 11, 11 end
    f.body:SetPoint("TOPLEFT", side, -top)
    f.body:SetPoint("BOTTOMRIGHT", -side, bottom)
    f.body._bounds = true
    panels[#panels + 1] = f
    return f
end

function Kit.Section(parent, title, w, h)
    local s = CreateFrame("Frame", nil, parent, BACKDROP)
    if w and h then s:SetSize(w, h) end
    Box(s, "band", 0.08, "edge", 0.6)
    local band = Fill(s, "band", 0.17, "BACKGROUND", 2)
    band:SetPoint("TOPLEFT", 3, -3)
    band:SetPoint("TOPRIGHT", -3, -3)
    band:SetHeight(23)
    local rule = Fill(s, "line", 0.45, "BORDER")
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT")
    s.note = Text(s, 11, "dim", "RIGHT")
    s.note:SetPoint("RIGHT", band, "RIGHT", -8, 0)
    s.title = Text(s, 13, "gold")
    s.title:SetPoint("LEFT", band, "LEFT", 8, 0)
    s.title:SetPoint("RIGHT", s.note, "LEFT", -10, 0)
    s.title:Shrink(0.8)
    -- a nota muda de largura: o titulo se ajusta junto
    local setNote = s.note.SetText
    function s.note:SetText(t) setNote(self, t) Adjust(s.title) end
    s.body = CreateFrame("Frame", nil, s)
    s._piece, s.body._bounds = true, true
    function s:SetTitle(t)
        local has = t ~= nil and t ~= ""
        self.title:SetText(t or "")
        band:SetShown(has)
        rule:SetShown(has)
        self.body:ClearAllPoints()
        self.body:SetPoint("TOPLEFT", 10, has and -33 or -10)
        self.body:SetPoint("BOTTOMRIGHT", -10, 9)
    end
    s:SetTitle(title)
    return s
end

-- Fio horizontal fino. Ancorar pelas pontas.
function Kit.Rule(parent, alpha)
    local t = Fill(parent, "line", alpha or 0.35, "ARTWORK")
    t:SetHeight(1)
    return t
end

-- Pilha: um embaixo do outro. Remede sozinha quando a letra, o idioma ou o
-- tamanho mudam; item escondido nao deixa buraco (chamar :Layout()).
local function Later(box, frame)         -- com botao seguro dentro, em combate, nada pode ser movido
    if not NS.InCombat() or not frame.IsProtected or not frame:IsProtected() then return false end
    if not box.waiting then
        box.waiting = true
        NS.AfterCombat(function() box.waiting = nil box:Layout() end)
    end
    return true
end

function Kit.Stack(parent, gap)
    local s = { items = {}, height = 0 }
    gap = gap or 8
    -- before = espaco antes deste (padrao: gap); indent = recuo;
    -- wide = true: vai de ponta a ponta do pai
    function s:Add(widget, before, indent, wide)
        self.items[#self.items + 1] = { w = widget, gap = before or gap, x = indent or 0, wide = wide }
        self:Layout()
        return widget
    end
    function s:Layout()
        if Later(self, parent) then return self.height end
        local y = 0
        for _, it in ipairs(self.items) do
            local w = it.w
            if w:IsShown() then
                if y > 0 then y = y + it.gap end
                w:ClearAllPoints()
                w:SetPoint("TOPLEFT", parent, "TOPLEFT", it.x, -y)
                if it.wide then w:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y) end
                y = y + ceil((fonts[w] and w:GetStringHeight() or w:GetHeight()) or 0)
            end
        end
        self.height = y
        if self.onHeight then NS.Safe(self.onHeight, y) end
        return y
    end
    parent:HookScript("OnSizeChanged", NS.Wrap(function() s:Layout() end))
    parent:HookScript("OnShow", NS.Wrap(function() s:Layout() end))
    containers[#containers + 1] = s
    return s
end

-- Fila de botoes: um ao lado do outro; o que nao cabe desce pra linha de baixo.
function Kit.Flow(parent, w, gap)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 200, 24)
    f.items = {}
    gap = gap or 6
    function f:Layout()
        if Later(self, self) then return end
        local wide = self:GetWidth() or 0
        if wide < 10 then return end
        if self.wasGrid and not self.grid then      -- saiu da grade: cada um volta a sua largura
            for _, it in ipairs(self.items) do if it.Needs and it._auto then it:SetWidth(it:Needs()) end end
        end
        self.wasGrid = self.grid
        if self.grid then                       -- todos da mesma largura, linhas cheias
            local shown, need = {}, 1
            for _, it in ipairs(self.items) do
                if it:IsShown() then
                    shown[#shown + 1] = it
                    need = max(need, it.Needs and it:Needs() or it:GetWidth() or 0)
                end
            end
            local cols = max(1, #shown)
            while cols > 1 and (wide - gap * (cols - 1)) / cols < need * self.grid do cols = cols - 1 end
            -- a ultima linha nunca com uma peca sozinha
            if #shown > cols then cols = ceil(#shown / ceil(#shown / cols)) end
            local each = floor((wide - gap * (cols - 1)) / cols)
            for _, it in ipairs(shown) do it:SetWidth(each) end
        end
        local x, y, line = 0, 0, 0
        for _, it in ipairs(self.items) do
            if it:IsShown() then
                local iw, ih = it:GetWidth() or 0, it:GetHeight() or 0
                if x > 0 and x + iw > wide + 0.5 then x, y, line = 0, y + line + gap, 0 end
                it:ClearAllPoints()
                it:SetPoint("TOPLEFT", self, "TOPLEFT", x, -y)
                x, line = x + iw + gap, max(line, ih)
            end
        end
        self:SetHeight(max(1, y + line))
    end
    -- aperto = quanto o texto pode encolher antes de abrir outra linha (1 = nada)
    function f:SetGrid(aperto) self.grid = aperto or 1 self:Layout() return self end
    function f:Add(widget)
        self.items[#self.items + 1] = widget
        self:Layout()
        return widget
    end
    f:HookScript("OnSizeChanged", NS.Wrap(function(self) self:Layout() end))
    containers[#containers + 1] = f
    return f
end

-- Etiqueta curta de estado: tag:Set("Lucro", "green")
function Kit.Tag(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(40, 17)
    local fill, edge = Fill(f, "grey", 0.14), Edges(f, "grey", 0.7)
    fill:SetAllPoints()
    f.text = Text(f, 11, "grey", "CENTER")
    f.text:SetPoint("CENTER")
    local function Size() f:SetWidth(max(30, ceil(Natural(f.text)) + 14)) end
    function f:Set(text, color)
        color = color or "grey"
        fill:SetFill(color, 0.14)
        edge:Set(color, 0.7)
        self.text:SetColor(color)
        self.text:SetText(text)
        Size()
    end
    OnRelayout(Size)
    return f
end

-------------------------------------------------------------------------------
-- Icone de item
-------------------------------------------------------------------------------
local function InsertLink(link)
    if ChatEdit_InsertLink then return ChatEdit_InsertLink(link) end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then return ChatFrameUtil.InsertLink(link) end
end

function Kit.ItemIcon(parent, size)
    local b = CreateFrame("Button", nil, parent)
    size = size or 24
    b:SetSize(size, size)
    b._piece = true
    Fill(b, "wood", 1):SetAllPoints()
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon = icon
    local edge = Edges(b, "metal", 1, 1, "OVERLAY")
    b.count = Text(b, max(9, min(13, floor(size * 0.42))), "white", "RIGHT"):OnDark()
    b.count:SetPoint("BOTTOMRIGHT", -1, 1)
    local token = 0

    local function Border(q)
        local hex = QUALITY[q or -1]
        if hex and q > 1 then
            edge:Set({ tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }, 1)
        else
            edge:Set("metal", 1)
        end
    end
    function b:SetItem(item, count)
        token = token + 1
        local mine = token
        if NS.IsSecret(item) then item = nil end
        self.item, self.link = item, type(item) == "string" and item:find("item:", 1, true) and item or nil
        count = tonumber(count) or 0
        self.count:SetText(count > 1 and tostring(count) or "")
        icon:SetShown(item ~= nil)
        Border(nil)
        if item == nil then return end
        local tex
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, _, _, _, _, t = pcall(C_Item.GetItemInfoInstant, item)
            tex = ok and t or nil
        end
        SetIcon(icon, tex or 134400)
        NS.WhenItem(item, function(info)
            if mine ~= token or not info then return end      -- a linha ja mostra outro item
            self.link = self.link or info.link
            SetIcon(icon, info.icon or tex or 134400)
            Border(info.quality)
        end)
    end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- clique simples: b.onClick(self, botao), se a tela definir
    b:SetScript("OnClick", NS.Wrap(function(self, button)
        if self.link and IsShiftKeyDown() then
            InsertLink(self.link)
        elseif self.link and IsControlKeyDown() then
            if DressUpItemLink then DressUpItemLink(self.link) end
        elseif self.onClick then
            self.onClick(self, button)
        end
    end))
    b:SetScript("OnEnter", NS.Wrap(function(self)
        local id = NS.ItemIDFrom(self.item)
        local link = self.link or (id and "item:" .. id)
        if not link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() else GameTooltip:Hide() end
    end))
    b:SetScript("OnLeave", NS.Wrap(function() GameTooltip:Hide() end))
    b:SetItem(nil)
    return b
end

-------------------------------------------------------------------------------
-- Estado vazio, barra, avisos
-------------------------------------------------------------------------------
function Kit.Empty(parent, text, buttonLabel, onClick)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("CENTER")
    f.text = Text(f, 13, "dim", "CENTER")
    f.text:SetPoint("TOP")
    if buttonLabel then
        f.button = Kit.Button(f, buttonLabel, nil, 26, onClick, nil, "primary")
        f.button:SetPoint("TOP", f.text, "BOTTOM", 0, -14)
    end
    local function Layout()
        local pw = parent:GetWidth() or 0
        local w = Clamp(pw - 40, 160, 360)
        f.text:Wrap(w)
        f:SetSize(w, ceil(f.text:GetStringHeight() or 16) + (f.button and 40 or 0))
    end
    function f:SetText(t) self.text:SetText(t) Layout() end
    f:SetText(text or "")
    parent:HookScript("OnSizeChanged", NS.Wrap(Layout))
    f:HookScript("OnShow", NS.Wrap(Layout))
    OnRelayout(Layout)
    return f
end

function Kit.Bar(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 160, h or 16)
    Fill(f, "input", 1):SetAllPoints()
    Edges(f, "metal", 0.9, 1, "OVERLAY")
    local s = CreateFrame("StatusBar", nil, f)
    s:SetPoint("TOPLEFT", 1, -1)
    s:SetPoint("BOTTOMRIGHT", -1, 1)
    s:SetMinMaxValues(0, 1)
    s:SetStatusBarTexture(FLAT)
    s:SetStatusBarColor(0.56, 0.16, 0.10)
    f.bar = s
    f.text = Text(s, 11, "inputText", "CENTER"):OnDark()
    f.text:SetPoint("LEFT", 5, 0)
    f.text:SetPoint("RIGHT", -5, 0)
    f.text:Shrink(0.8)
    function f:Set(fraction, text)
        fraction = tonumber(fraction) or 0
        if fraction ~= fraction then fraction = 0 end
        self.fraction = Clamp(fraction, 0, 1)
        s:SetValue(self.fraction)
        self.text:SetText(text or "")
    end
    f:Set(0)
    return f
end

local TOAST_MAX, TOAST_SECONDS, TOAST_FADE = 3, 4, 0.4
local toasts, toastPool = {}, {}
Kit.toasts = toasts

local function PlaceToasts()
    local y = -24
    for _, f in ipairs(toasts) do
        f:ClearAllPoints()
        f:SetPoint("TOP", UIParent, "TOP", 0, y)
        y = y - (f:GetHeight() or 34) - 6
    end
end

local function DropToast(f)
    for i, t in ipairs(toasts) do
        if t == f then
            table.remove(toasts, i)
            f:Hide()
            toastPool[#toastPool + 1] = f
            break
        end
    end
    PlaceToasts()
end

local function NewToast()
    local f = CreateFrame("Frame", nil, UIParent, BACKDROP)
    f:Hide()
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    Box(f, "input", 0.96, "metal", 1)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(16, 16)
    f.icon:SetPoint("LEFT", 12, 0)
    f.text = Text(f, 13, "inputText"):OnDark()
    f.text:SetPoint("LEFT", 36, 0)
    f:SetScript("OnUpdate", NS.Wrap(function(self)
        local left = (self.untilTime or 0) - NS.Clock()
        if left <= 0 then DropToast(self) return end
        self:SetAlpha(left < TOAST_FADE and left / TOAST_FADE or 1)
    end))
    return f
end

local TOAST_KIND = {
    ok = { "check", { 0.50, 0.90, 0.58 } }, warn = { "bell", { 1.00, 0.80, 0.36 } }, error = { "close", { 1.00, 0.55, 0.48 } },
}

-- Ate 3 ao mesmo tempo; o quarto tira o mais velho. Texto repetido so renova.
function Kit.Toast(text, kind)
    text = NS.T(tostring(text or ""))
    if text == "" then return end
    local look = TOAST_KIND[kind] or TOAST_KIND.ok
    local f
    for _, t in ipairs(toasts) do if t.message == text then f = t end end
    if not f then
        while #toasts >= TOAST_MAX do DropToast(toasts[1]) end
        f = table.remove(toastPool) or NewToast()
        toasts[#toasts + 1] = f
    end
    f.message, f.kind, f.untilTime = text, TOAST_KIND[kind] and kind or "ok", NS.Clock() + TOAST_SECONDS
    SetIcon(f.icon, look[1], look[2])
    f.text:SetWordWrap(false)
    f.text:SetWidth(0)
    f.text:SetText(text)
    local w = ceil(Natural(f.text)) + 2
    if w > 420 then w = 420 f.text:SetWordWrap(true) end
    f.text:SetWidth(w)
    f:SetSize(w + 50, max(34, ceil(f.text:GetStringHeight() or 14) + 18))
    f:SetAlpha(1)
    f:Show()
    PlaceToasts()
    return f
end

-------------------------------------------------------------------------------
-- Dinheiro com cor
-------------------------------------------------------------------------------
function Kit.Money(copper)
    if copper == nil then return "?" end
    local k = C.coin or (C.paper and COIN.paper or COIN.dark)
    return (NS.Money(copper):gsub("([gsc])", function(u) return "|cff" .. k[u] .. u .. "|r" end))
end
function Kit.Signed(copper)
    copper = tonumber(copper)
    if not copper then return "?" end
    if floor(copper + 0.5) == 0 then return Kit.Hex("dim") .. NS.Money(0) .. "|r" end
    return Kit.Hex(copper > 0 and "green" or "red") .. (copper > 0 and "+" or "") .. NS.Money(copper) .. "|r"
end

-------------------------------------------------------------------------------
-- Conferencia de layout (/enc layout): texto cortado, saindo do quadro ou por
-- cima de outro. Texto com corte previsto (fs:Fit, celula de lista) nao conta.
-------------------------------------------------------------------------------
local function Rect(o)
    local l, r, t, b = o:GetLeft(), o:GetRight(), o:GetTop(), o:GetBottom()
    if l and r and t and b then return l, r, t, b end
end

-- Onde o texto aparece de verdade (o FontString pode ser mais largo que ele).
local function TextRect(fs)
    local l, r, t, b = Rect(fs)
    if not l then return end
    local w = min(r - l, fs:GetStringWidth() or (r - l))
    local j = fs:GetJustifyH()
    if j == "RIGHT" then l = r - w
    elseif j == "CENTER" then
        local mid = (l + r) / 2
        l, r = mid - w / 2, mid + w / 2
    else r = l + w end
    return l, r, t, b
end

function Kit.CheckLayout(frame)
    local out, seen = {}, 0
    local function Path(f)
        local parts, guard = {}, 0
        while f and f ~= UIParent and guard < 6 do
            local n = f:GetName() or f._path
            parts[#parts + 1] = n or "-"
            if n then break end
            f, guard = f:GetParent(), guard + 1
        end
        return parts[#parts] or "?"
    end
    -- box = { esq, dir, cima, baixo, escala } do corpo de janela/secao mais perto
    local function Outside(l, r, t, b, box, slack)
        return box and (l < box[1] - slack or r > box[2] + slack or t > box[3] + slack or b < box[4] - slack)
    end
    local function Walk(f, box)
        seen = seen + 1
        if seen > 4000 or not f:IsVisible() or f:IsForbidden() then return end
        local scale = f:GetEffectiveScale()
        local pl, pr, pt, pb = Rect(f)
        local own = pl and { pl, pr, pt, pb } or nil
        if f:GetObjectType() == "ScrollFrame" or f._scrolls then box = nil end   -- o que rola pode sobrar
        if f._bounds and own then own[5] = scale box = own end
        if box and box[5] ~= scale then box = nil end
        local texts = {}
        for _, r in ipairs({ f:GetRegions() }) do
            local t = r:GetObjectType() == "FontString" and r:IsVisible() and r:GetText() or nil
            if t and not NS.IsSecret(t) and t ~= "" then
                local d = fonts[r]
                local where = string.format("\"%s\" (%s)", t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 60), Path(f))
                if IsCut(r) and not (d and d.cutOk) then out[#out + 1] = NS.T("cortado: %s", where) end
                local l, rr, tt, b = TextRect(r)
                if l and (Outside(l, rr, tt, b, own, 2) or Outside(l, rr, tt, b, box, 2)) then
                    out[#out + 1] = NS.T("fora do quadro: %s", where)
                end
                if l then
                    for _, o in ipairs(texts) do
                        if min(rr, o[2]) - max(l, o[1]) > 2 and min(tt, o[3]) - max(b, o[4]) > 2 then
                            out[#out + 1] = NS.T("um por cima do outro: %s e %s", where, o[5])
                        end
                    end
                    texts[#texts + 1] = { l, rr, tt, b, where }
                end
            end
        end
        -- pecas (botao, caixa, secao): dentro do quadro e sem encavalar
        local pieces = {}
        for _, c in ipairs({ f:GetChildren() }) do
            local l, r, t, b = Rect(c)
            if c._piece and l and c:IsVisible() then
                local fs = c.label or c.title
                local d = fs and fonts[fs]
                local where = string.format("[%s] (%s)", d and d.raw or tostring(c:GetObjectType()), Path(f))
                -- so vale medir quadros na mesma escala
                if c:GetEffectiveScale() == scale then
                    if Outside(l, r, t, b, own, 3) or Outside(l, r, t, b, box, 3) then
                        out[#out + 1] = NS.T("fora do quadro: %s", where)
                    end
                    for _, o in ipairs(pieces) do
                        if min(r, o[2]) - max(l, o[1]) > 3 and min(t, o[3]) - max(b, o[4]) > 3 then
                            out[#out + 1] = NS.T("um por cima do outro: %s e %s", where, o[5])
                        end
                    end
                    pieces[#pieces + 1] = { l, r, t, b, where }
                end
            end
            Walk(c, box)
        end
    end
    if frame then Walk(frame) end
    return out
end

NS.Slash("layout", function()
    local n = 0
    for _, list in ipairs({ windows, panels }) do
        for _, f in ipairs(list) do
            if f:IsVisible() then
                for _, p in ipairs(Kit.CheckLayout(f)) do
                    n = n + 1
                    NS.Write("  " .. p)
                end
            end
        end
    end
    NS.Print("Layout: %d problema(s) nas janelas abertas.", n)
end, "confere texto cortado nas janelas abertas")

NS.Locale.Add({
    ["Livro (pergaminho)"] = "Book (parchment)",
    ["Noite (página escura)"] = "Night (dark page)",
    ["Cores próprias"] = "My own colours",
    ["Nada por aqui."] = "Nothing here.",
    ["Nada para escolher."] = "Nothing to choose.",
    ["Escolher..."] = "Choose...",
    ["Fechar"] = "Close",
    ["Em combate não dá para abrir esta janela."] = "This window can't be opened in combat.",
    ["Em combate não dá para fechar esta janela."] = "This window can't be closed in combat.",
    ["cortado: %s"] = "cut off: %s",
    ["fora do quadro: %s"] = "outside its frame: %s",
    ["um por cima do outro: %s e %s"] = "overlapping: %s and %s",
    ["Layout: %d problema(s) nas janelas abertas."] = "Layout: %d problem(s) in the open windows.",
    ["confere texto cortado nas janelas abertas"] = "checks the open windows for cut-off text",
})
