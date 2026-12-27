-- Encantador - pagina "Encantar": Meus itens, Converter essências, Ofício.
-- Contrato em docs/arq/60-ui.md secao 7 e docs/arq/TELAS-CONTRATO.md. A tela so
-- le e chama Apply, Convert e Craft; nenhuma regra mora aqui.
--
-- Este arquivo publica tambem NS.UI.PageKit: o que as paginas Encantar, Compras,
-- Historico e Mensagens dividem (sub-abas, barras que crescem com a letra,
-- opcao ligada a uma marca). Por isso carrega antes das outras tres no .toc.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tonumber, tostring, select = type, pairs, ipairs, tonumber, tostring, select
local floor, min, max, ceil = math.floor, math.min, math.max, math.ceil

local P = {}
NS.UI.PageKit = P

-------------------------------------------------------------------------------
-- Dados
-------------------------------------------------------------------------------
local function Results(ok, ...)
    if ok then return ... end
end

-- NS[mod][fn](...) se existir. Erro la dentro fica no registro e volta nil.
function P.Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    return Results(NS.Safe(m[fn], ...))
end
local Do = P.Do

function P.List(v)
    if type(v) == "table" and not NS.IsSecret(v) then return v end
    return {}
end
local List = P.List

function P.Num(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end
local Num = P.Num

function P.Str(v)
    if type(v) ~= "string" or NS.IsSecret(v) or v == "" then return nil end
    return v
end
local Str = P.Str

function P.Trim(v)
    v = Str(v) or ""
    return (v:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", ""))
end

-- "svc.welcome" (conta) ou "char:ads.lfw" (personagem) -> tabela, chave, secao
local function Where(path)
    local mine = path:match("^char:(.+)$")
    local root = mine and NS.Char() or NS.DB()
    local section, key = (mine or path):match("^([^%.]+)%.(.+)$")
    local t = root[section]
    return type(t) == "table" and t or nil, key, section
end
function P.Opt(path)
    local t, key = Where(path)
    return t and t[key]
end
function P.SetOpt(path, value)
    local t, key, section = Where(path)
    if not t then return end
    t[key] = value
    NS.Emit("OPCAO", section, key)
end

-- Hora curta: "14:32" hoje, "25/12 14:32" antes. English = mes antes do dia.
function P.When(t)
    t = Num(t)
    if not t or t <= 0 or not date then return "" end
    local today = date("%Y%m%d", t) == date("%Y%m%d", NS.Now())
    return date(today and "%H:%M" or (NS.Lang() == "en" and "%m/%d %H:%M" or "%d/%m %H:%M"), t)
end

-- Resultado de um clique: ok = aviso verde (se houver texto), senao o motivo.
function P.Tell(good, why, text)
    if good then
        if text then NS.Kit.Toast(text, "ok") end
    else
        NS.Kit.Toast(Str(why) and NS.T(why) or NS.T("não deu certo"), "warn")
    end
    return good
end

-- "[Enchant Chest - Stats]" -> "Enchant Chest - Stats"
function P.Plain(text)
    text = Str(text) or ""
    return (text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Cor de link do jogo clara demais pro pergaminho (o amarelo dos encantamentos)
-- vira a cor de link do tema. Cor de qualidade de item quem acerta e o Kit.
function P.Ink(text)
    text = Str(text) or ""
    return (text:gsub("|c%x%x%x%x%x%x%x%x(|H%a+:)", function(link)
        if link == "|Hitem:" then return nil end
        return NS.Kit.Hex("accent") .. link
    end))
end

-------------------------------------------------------------------------------
-- Pecas que crescem com a letra
-------------------------------------------------------------------------------
local labels = {}                       -- celulas de texto: medir de novo quando a letra muda

-- Celula de altura fixa dentro de uma Flow: o que vai dentro fica no meio da linha.
-- make(cell) cria o widget com a celula como pai.
function P.Cell(flow, make, h)
    local c = CreateFrame("Frame", nil, flow)
    c:SetSize(10, h or 24)
    local w = make(c)
    c.widget = w
    w:SetPoint("LEFT")
    local isText = w.GetObjectType and w:GetObjectType() == "FontString"
    function c:Size()
        local wide = isText and ceil(NS.Kit.TextWidth(w)) + 1 or w:GetWidth() or 10
        if wide ~= self:GetWidth() then
            self:SetWidth(max(1, wide))
            flow:Layout()
        end
    end
    if isText then
        labels[#labels + 1] = c
        function c:SetText(t)
            w:SetText(t)
            self:Size()
        end
    else
        w:HookScript("OnSizeChanged", NS.Wrap(function() c:Size() end))
    end
    c:Size()
    return flow:Add(c)
end

function P.Label(flow, text, color, size)
    return P.Cell(flow, function(c)
        local t = NS.Kit.Text(c, size or 12, color or "dim")
        t:SetText(text or "")
        return t
    end)
end

local function Remeasure()
    for _, c in ipairs(labels) do c:Size() end
end
NS.Listen("IDIOMA", Remeasure)
NS.Listen("OPCAO", function(_, section, key)
    if section == "ui" and (key == "fontScale" or key == "scale") then Remeasure() end
end)

-- Barra presa no alto ou no pe de "parent", com filas e textos empilhados. A
-- altura dela segue o conteudo: ancore a lista nela e nada encavala.
function P.Dock(parent, side, gap)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(max(60, parent:GetWidth() or 0), 1)
    if side then
        f:SetPoint(side .. "LEFT")
        f:SetPoint(side .. "RIGHT")
    end
    local stack = NS.Kit.Stack(f, gap or 6)
    local notes = {}
    stack.onHeight = function(h) f:SetHeight(max(1, h)) end
    function f:Layout() stack:Layout() end
    function f:Add(widget, wide, before)
        stack:Add(widget, before, 0, wide)
        if widget.HookScript then widget:HookScript("OnSizeChanged", NS.Wrap(function() stack:Layout() end)) end
        return widget
    end
    function f:Flow(space, before)
        return self:Add(NS.Kit.Flow(self, max(60, self:GetWidth() or 0), space), true, before)
    end
    -- texto de varias linhas, na largura toda; vazio nao ocupa lugar
    function f:Note(size, color, justify)
        local t = NS.Kit.Text(self, size or 12, color or "dim", justify):Wrap(max(60, self:GetWidth() or 0))
        notes[#notes + 1] = t
        t:Hide()
        stack:Add(t)
        return t
    end
    function f:Put(note, text, color)
        if color then note:SetColor(color) end
        note:SetText(text)
        note:SetShown(text ~= nil and text ~= "")
        stack:Layout()
    end
    function f:Show1(widget, on)
        if widget:IsShown() == (on and true or false) then return end
        widget:SetShown(on)
        stack:Layout()
    end
    f:HookScript("OnSizeChanged", NS.Wrap(function(self)
        local w = max(20, self:GetWidth() or 0)
        if w == self.lastWide then return end
        self.lastWide = w
        for _, t in ipairs(notes) do t:SetWidth(w) end
        stack:Layout()
    end))
    return f
end

-- Area rolavel com blocos de altura propria, um embaixo do outro.
-- area:Group("Titulo") -> secao; ponha as pecas em secao.dock.
function P.Column(parent)
    local area = NS.Kit.Scroll(parent, max(100, parent:GetWidth() or 0), 200)
    local stack = NS.Kit.Stack(area.content, 10)
    stack.onHeight = function(h) area:SetContentHeight(h) end
    area.groups = {}
    function area:Group(title)
        local sec = NS.Kit.Section(self.content, title, max(80, self.content:GetWidth() or 0), 80)
        sec.dock = P.Dock(sec.body, "TOP", 7)
        local function Fit()
            local h = 33 + 9 + ceil(sec.dock:GetHeight() or 0)
            if h ~= sec:GetHeight() then
                sec:SetHeight(h)
                stack:Layout()
            end
        end
        sec.dock:HookScript("OnSizeChanged", NS.Wrap(Fit))
        stack:Add(sec, nil, 0, true)
        Fit()
        self.groups[#self.groups + 1] = sec
        return sec
    end
    function area:Layout() stack:Layout() end
    return area
end

-- Lista que ocupa o espaco entre duas barras (ou a beira do pai). Janela baixa
-- demais pra ela: some em vez de encavalar nas barras.
function P.Between(widget, parent, top, bottom, gap)
    gap = gap or 8
    local hold = CreateFrame("Frame", nil, parent)
    if top then hold:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -gap) else hold:SetPoint("TOPLEFT") end
    if bottom then hold:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT", 0, gap) else hold:SetPoint("BOTTOMRIGHT") end
    widget:SetParent(hold)
    widget:ClearAllPoints()
    widget:SetAllPoints(hold)
    local function Fit()
        if NS.InCombat() then return end            -- pode haver botao seguro dentro
        local h = (parent:GetHeight() or 0) - (top and top:GetHeight() + gap or 0) - (bottom and bottom:GetHeight() + gap or 0)
        hold:SetShown(h >= 44)
    end
    for _, f in ipairs({ parent, top or parent, bottom or parent }) do f:HookScript("OnSizeChanged", NS.Wrap(Fit)) end
    Fit()
    return widget
end

-- Dentro de uma area rolavel, a roda do mouse em cima da peca rola a area.
function P.PassWheel(widget, area)
    local own = widget:GetScript("OnMouseWheel")
    widget:SetScript("OnMouseWheel", NS.Wrap(function(self, d)
        local view = self.edit and self.edit:GetParent()
        if own and view and view.GetVerticalScrollRange and (view:GetVerticalScrollRange() or 0) > 1 then return own(self, d) end
        local turn = area:GetScript("OnMouseWheel")
        if turn then turn(area, d) end
    end))
    return widget
end

-- Lista inteira dentro de uma area rolavel: a altura acompanha as linhas.
function P.FullList(list, area)
    P.PassWheel(list, area)
    function list:SetAll(items, rowHeight, heading)
        local row = floor(rowHeight * max(1, NS.Kit.FontScale()) + 0.5)
        self:SetHeight((heading and 24 or 0) + row * max(1, #items))
        self:SetItems(items)
    end
    return list
end

-- Duas colunas: a esquerda leva "share" da largura.
function P.Split(pane, left, right, share, gap)
    gap = gap or 10
    left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT")
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", gap, 0)
    right:SetPoint("BOTTOMRIGHT")
    local function Fix(self)
        local w = self:GetWidth() or 0
        if w > 40 then left:SetWidth(max(20, floor((w - gap) * share))) end
    end
    pane:HookScript("OnSizeChanged", NS.Wrap(Fix))
    Fix(pane)
end

-- Marca ligada a uma opcao salva.
function P.Check(parent, label, path, tip, after)
    local c = NS.Kit.Check(parent, label, function() return P.Opt(path) end, function(v)
        P.SetOpt(path, v and true or false)
        if after then after(v) end
    end, tip)
    c.path = path
    return c
end
function P.CheckCell(flow, label, path, tip, after)
    return P.Cell(flow, function(c) return P.Check(c, label, path, tip, after) end)
end

-- Botoes de escolha que quebram de linha (o Segmented nao quebra).
function P.Choice(dock, defs, get, set)
    local flow = dock:Flow(4)
    flow.buttons = {}
    for i, d in ipairs(defs) do
        flow.buttons[i] = flow:Add(NS.Kit.Button(flow, d.label, nil, 22, function()
            set(d.value)
            flow:Refresh()
        end, d.tip or d.label, "quiet"))
        flow.buttons[i].value = d.value
    end
    function flow:Refresh()
        local ok, now = NS.Safe(get)
        for _, b in ipairs(self.buttons) do b:SetOn(ok and b.value == now) end
    end
    flow:Refresh()
    return flow
end

-- [-] [ 12 ] [+]   Shift = de 5 em 5
function P.Stepper(parent, get, set, tip, small)
    local f = CreateFrame("Frame", nil, parent)
    local h = small and 18 or 22
    f:SetSize(h * 2 + 46, h)
    local function Move(by) return function()
        set((Num(get()) or 0) + by * (IsShiftKeyDown and IsShiftKeyDown() and 5 or 1))
        f:Refresh()
    end end
    f.less = NS.Kit.IconButton(f, "minus", h, { "Menos um", "Shift: menos cinco" }, Move(-1))
    f.less:SetPoint("LEFT")
    f.box = NS.Kit.EditBox(f, 40, h, { numeric = true, maxLetters = 3, onCommit = function(v)
        if v then set(v) end
        f:Refresh()
    end })
    f.box:SetPoint("LEFT", f.less, "RIGHT", 3, 0)
    f.box:SetJustifyH("CENTER")
    f.box:SetTextInsets(2, 2, 0, 0)
    f.more = NS.Kit.IconButton(f, "plus", h, { "Mais um", "Shift: mais cinco" }, Move(1))
    f.more:SetPoint("LEFT", f.box, "RIGHT", 3, 0)
    if tip then NS.Kit.Tooltip(f.box, nil, tip) end
    function f:Refresh() if not self.box.focused then self.box:SetValue(Num(get()) or 0) end end
    f:Refresh()
    return f
end

-- Aviso no meio, com botao. e:Set(texto, botao, clique) mostra; e:Set(nil) some.
function P.Blank(parent)
    local e
    e = NS.Kit.Empty(parent, "", "?", function(self) if e.go then e.go(self) end end)
    function e:Set(text, label, go)
        if not text then
            self:Hide()
            return false
        end
        self.go = go
        self:SetText(text)
        if label and self.button:GetLabel() ~= label then self.button:SetLabel(label) end
        self.button:SetShown(label ~= nil)
        self:Show()
        return true
    end
    e:Hide()
    return e
end

-- Faixa escondida pra digitar um valor no pe da pagina.
-- bar:Open(texto, cobre, aoGravar(cobre), aoTirar ou nil, textoDoTirar)
function P.MoneyBar(dock)
    local Kit = NS.Kit
    local bar = dock:Flow(6)
    local save
    local function Close() dock:Show1(bar, false) end
    bar.text = P.Label(bar, "", "gold")
    local function Save()
        local v = bar.box:GetValue()
        if bar.box:GetText() == bar.shown then v = bar.exact end      -- a caixa esconde o cobre: sem mexer, vale o exato
        if not Num(v) or v <= 0 then return P.Tell(false, "escreva um valor, por exemplo 1g 50s") end
        Close()
        if save then save(v) end
    end
    bar.box = bar:Add(Kit.EditBox(bar, 110, 24, { money = true, placeholder = "1g 50s", onEnter = Save }))
    bar.save = bar:Add(Kit.Button(bar, "Gravar", nil, 24, Save, "Vale na hora"))
    bar.clear = bar:Add(Kit.Button(bar, "Tirar", nil, 24, function()
        Close()
        if bar.onClear then bar.onClear() end
    end, "Volta ao valor automático"))
    bar.cancel = P.Cell(bar, function(c) return Kit.IconButton(c, "close", 20, "Cancelar", Close) end)
    function bar:Open(text, copper, onSave, onClear)
        save, self.onClear = onSave, onClear
        self.text:SetText(text)
        self.box:SetValue(copper)
        self.shown, self.exact = copper and self.box:GetText(), copper
        self.clear:SetShown(onClear ~= nil)
        self:Layout()
        dock:Show1(self, true)
        self.box:SetFocus()
    end
    bar.Close = Close
    bar:Hide()
    return bar
end

-- O preco de um material, com fonte e idade (texto de dica).
function P.PriceLine(price, source, age)
    if not Num(price) then return NS.T("sem preço") end
    return NS.Money(price) .. " · " .. tostring(Do("Prices", "SourceText", source, age) or source or "?")
end

function P.Lower(text)
    if NS.Vocab and NS.Vocab.Lower then return NS.Vocab.Lower(text) end
    return tostring(text or "")
end

-------------------------------------------------------------------------------
-- Sub-abas de uma pagina. tabs = { { key, label, tip, build(pane), refresh(pane),
-- arg(pane, valor), hide(pane) } }. Cada uma e montada na primeira vez que
-- aparece; a que falhar mostra o aviso e as outras continuam.
-------------------------------------------------------------------------------
function P.Pages(Page, pageKey, tabs)
    local root, seg, body, current
    local panes, byKey = {}, {}
    for _, t in ipairs(tabs) do byKey[t.key] = t end

    local function Saved()
        local ui = NS.DB().ui
        if type(ui.sub) ~= "table" then ui.sub = {} end
        return ui.sub
    end
    local function Fail(pane)
        if not pane.failed then
            pane.failed = NS.Kit.Text(pane, 13, "red", "CENTER"):Wrap(360)
            pane.failed:SetPoint("CENTER")
            pane.failed:SetText("Esta tela deu erro. Veja /enc erros.")
        end
        pane.failed:Show()
    end
    local function Pane(tab)
        local pane = panes[tab.key]
        if pane then return pane end
        pane = CreateFrame("Frame", nil, body)
        pane:SetAllPoints(body)
        panes[tab.key] = pane
        if not NS.Safe(tab.build, pane) then
            pane.broken = true
            for _, child in ipairs({ pane:GetChildren() }) do child:Hide() end
            Fail(pane)
        end
        return pane
    end
    local function Draw()
        local tab = byKey[current]
        local pane = tab and panes[tab.key]
        if not pane or pane.broken then return end
        if tab.refresh and not NS.Safe(tab.refresh, pane) then Fail(pane)
        elseif pane.failed then pane.failed:Hide() end
    end
    local function Locked(pane) return pane ~= nil and pane:IsProtected() == true end
    local function Go(key)
        if not byKey[key] then key = tabs[1].key end
        if key ~= current then
            local old = byKey[current]
            -- quadro com botao seguro dentro nao aparece nem some em combate
            if NS.InCombat() and ((old and Locked(panes[old.key])) or Locked(panes[key])) then
                NS.Kit.Toast("Em combate não dá para trocar esta aba.", "warn")
                return
            end
            if old and panes[old.key] then
                if old.hide then NS.Safe(old.hide, panes[old.key]) end
                panes[old.key]:Hide()
            end
            current = key
            Saved()[pageKey] = key
        end
        local pane = Pane(byKey[key])
        if not pane:IsShown() then pane:Show() end
        seg:Refresh()
    end

    function Page.Build(parent)
        if root then return root end
        root = CreateFrame("Frame", nil, parent)
        root:SetAllPoints(parent)
        Page.frame = root
        seg = NS.Kit.Segmented(root, (function()
            local defs = {}
            for i, t in ipairs(tabs) do defs[i] = { value = t.key, label = t.label, tip = t.tip } end
            return defs
        end)(), function() return current end, function(key) Page.Go(key) end)
        seg:SetPoint("TOPLEFT")
        body = CreateFrame("Frame", nil, root)
        body:SetPoint("TOPLEFT", 0, -32)
        body:SetPoint("BOTTOMRIGHT")
        Page.tabs, Page.panes, Page.body = seg, panes, body
        Go(Str(Saved()[pageKey]))
        return root
    end
    function Page.Refresh()
        if root then Draw() end
    end
    function Page.Go(key, arg)
        if not root then return end
        Go(key)
        local tab = byKey[current]
        if key and byKey[key] and key ~= current then return end       -- recusado em combate
        if arg ~= nil and tab.arg and not panes[current].broken then NS.Safe(tab.arg, panes[current], arg) end
        Draw()
    end
    function Page.Show(sub, arg) Page.Go(Str(sub) or Str(Saved()[pageKey]) or current, arg) end
    function Page.Hide()
        local tab = byKey[current]
        if tab and tab.hide and panes[current] then NS.Safe(tab.hide, panes[current]) end
    end
    function Page.OnSize() if root then NS.Kit.Queue(Page) end end
    function Page.Sub() return current end
end

-- Atualiza a pagina (junto, e so se visivel) quando um destes sinais chegar.
function P.Follow(Page, signals)
    for _, s in ipairs(signals) do
        NS.Listen(s, function() if Page.frame and NS.Kit and NS.Kit.Queue then NS.Kit.Queue(Page) end end)
    end
end

-------------------------------------------------------------------------------
-- Pagina Encantar
-------------------------------------------------------------------------------
local Page = {}
NS.UI.Enchant = Page

local DIFF_COLOR = { "amber", "gold", "green", "grey" }

local function RecipeName(id) return tostring(Do("Prof", "Label", id) or "?") end

local function OpenGame()
    local good, why = Do("Apply", "OpenGame")
    if not good then P.Tell(false, why) end
end

-- Meus itens: receitas ------------------------------------------------------
local function DiffFilter()
    local diff = {}
    for i = 1, 4 do diff[i] = P.Opt("apply.d" .. i) ~= false end
    return diff
end

local function PickRecipe(id)
    if not id then return end
    if Do("Apply", "SelectRecipe", id) == false then return P.Tell(false, "você não aprendeu este encantamento") end
    if NS.UI.ProfWindow then NS.Safe(NS.UI.ProfWindow.Choose, id) end      -- a janela do jogo acompanha
end

local function Shown()
    return List(Do("Apply", "Recipes", { diff = DiffFilter(), onlyMats = P.Opt("apply.onlyMats") == true }))
end

local function IsPicked(r) return r.id == Do("Apply", "Selection") end

local DIFF = { { "Laranja", "Sobe a perícia quase sempre" }, { "Amarela", "Sobe a perícia muitas vezes" },
    { "Verde", "Sobe a perícia de vez em quando" }, { "Cinza", "Não sobe mais a perícia" } }
local function DiffChips(pane, parent)
    local flow = NS.Kit.Flow(parent, max(60, parent:GetWidth() or 0), 4)
    pane.chips = {}
    for i, d in ipairs(DIFF) do
        pane.chips[i] = flow:Add(NS.Kit.Button(flow, d[1], nil, 22, function()
            P.SetOpt("apply.d" .. i, P.Opt("apply.d" .. i) == false)
        end, d[2], "quiet"))
    end
    pane.onlyMats = P.CheckCell(flow, "Só com material", "apply.onlyMats", "Mostra só o que dá para fazer com as bolsas de agora")
    return flow
end

-- Lista simples, pra quando a coluna de receitas nao existe ou falhou.
local function PlainRecipes(pane, host)
    local Kit = NS.Kit
    local top = P.Dock(host, "TOP")
    top:Add(DiffChips(pane, top), true)
    local list = Kit.List(host, {
        columns = {
            { key = "name", label = "Encantamento", flex = true, minWidth = 120 },
            { key = "craftable", label = "Dá", width = 38, align = "RIGHT", tip = "Quantas vezes dá com os materiais das bolsas" },
        },
        empty = "Nenhum encantamento com estes filtros.",
        isSelected = IsPicked,
        onClick = function(r) PickRecipe(r.id) end,
        draw = function(row, r)
            local c = row.cells
            c.name:SetColor(DIFF_COLOR[r.diff] or "text")
            c.name:SetText(RecipeName(r.id))
            c.craftable:SetColor((Num(r.craftable) or 0) > 0 and "green" or "dim")
            c.craftable:SetText(tostring(Num(r.craftable) or 0))
        end,
    })
    P.Between(list, host, top)
    return { list = list, Refresh = function() list:SetItems(Shown()) end }
end

local function BuildColumn(pane, host)
    local R = NS.UI.Recipes
    if type(R) == "table" and type(R.Build) == "function" then
        local good, column = NS.Safe(R.Build, host, {
            mode = "encantar", source = Shown, isSelected = IsPicked,
            emptyText = "Nenhum encantamento com estes filtros.",
            extra = function(parent) return DiffChips(pane, parent) end,
            onClick = function(r, button, mods)
                if button ~= "LeftButton" or mods.shift or mods.ctrl or mods.alt then return false end
                PickRecipe(r.id)
                return true
            end,
            titleColor = function(r) return DIFF_COLOR[r.diff] end,
            note = function(r)
                if r.diff == 4 and P.Opt("apply.warnGrey") then return NS.T("não sobe mais a perícia"), "grey" end
            end,
        })
        if good and type(column) == "table" and type(column.Refresh) == "function" then return column end
        for _, child in ipairs({ host:GetChildren() }) do child:Hide() end
    end
    return PlainRecipes(pane, host)
end

-- Meus itens: alvos -----------------------------------------------------------
local function SameTarget(a, b)
    if not a or not b then return false end
    if a.guid and b.guid then return a.guid == b.guid end
    return a.link == b.link and a.bag == b.bag and a.slot == b.slot and a.equip == b.equip
end

local function TargetName(t)
    local name = Str(t.name) or P.Plain(t.link)
    return NS.Kit.QualityHex(Num(t.quality) or 1) .. (name ~= "" and name or "?") .. "|r"
end

local function BuildTargets(pane, sec)
    local Kit = NS.Kit
    local top = P.Dock(sec.body, "TOP")
    local bar = top:Flow(6)
    pane.source = bar:Add(Kit.Segmented(bar, {
        { value = "bolsas", label = "Bolsas" }, { value = "vestidos", label = "Vestidos" }, { value = "ambos", label = "Ambos" },
    }, function() return P.Opt("apply.source") end, function(v) P.SetOpt("apply.source", v) end))

    local foot = P.Dock(sec.body, "BOTTOM", 7)
    pane.foot = foot
    -- plano
    local plan = Kit.Section(foot, "Plano", 200, 100)
    pane.plan = plan
    plan.list = Kit.List(plan.body, {
        rowHeight = 20,
        columns = { { key = "text", flex = true, pad = 18 } },
        makeRow = function(row)
            row.mark = row:CreateTexture(nil, "ARTWORK")
            row.mark:SetSize(13, 13)
            row:Place(row.mark, "text")
        end,
        draw = function(row, step)
            row.mark:SetShown(step.done == true)
            if step.done then Kit.SetIcon(row.mark, "check", "green") end
            row.cells.text:SetColor(step.gone and "red" or step.done and "dim" or "text")
            row.cells.text:SetText(TargetName(List(step.target)) .. "  ·  " .. RecipeName(step.id)
                .. (step.gone and "  ·  " .. NS.T("o item saiu das bolsas") or ""))
        end,
    })
    plan.list:SetAllPoints(plan.body)
    foot:Add(plan, true)
    plan:Hide()

    pane.status = foot:Note(13, "text")
    local act = foot:Flow(8)
    pane.actions = act
    local button = Do("Apply", "Button", act)
    if button then pane.apply = act:Add(button) end
    P.Label(act, "Vezes", "text")
    pane.times = P.Cell(act, function(c)
        return P.Stepper(c, function() return Do("Apply", "Left") or 1 end, function(n) Do("Apply", "SetRepeat", n) end,
            "Quantas vezes seguidas: um clique em Encantar para cada uma")
    end)
    pane.addPlan = act:Add(Kit.Button(act, "Adicionar ao plano", nil, 24, function()
        local id, target = Do("Apply", "Selection")
        if not (id and target) then return P.Tell(false, "escolha um encantamento e um item") end
        P.Tell(Do("Apply", "PlanAdd", id, target), "este encantamento não serve nesse item")
    end, { "Junta este item e este encantamento à lista.", "Depois é só clicar em Encantar: um clique por item." }))
    pane.clearPlan = act:Add(Kit.Button(act, "Limpar plano", nil, 24, function(self)
        Kit.Ask(self, "Limpar mesmo?", 3, function() Do("Apply", "PlanClear") end)
    end, "Esvazia o plano. Nada que já foi encantado muda.", "danger"))

    pane.targets = P.Between(Kit.List(sec.body, {
        columns = {
            { key = "name", label = "Item", flex = true, minWidth = 190, pad = 28, sortable = true },
            { key = "ilvl", label = "Nv", width = 30, align = "RIGHT", sortable = true, descFirst = true, tip = "Nível do item" },
            { key = "where", label = "Onde", width = 54, sortable = true },
            { key = "current", label = "Encantamento atual", width = 110, sortable = true },
        },
        rowHeight = 26, empty = "",
        isSelected = function(t) return SameTarget(t, (select(2, Do("Apply", "Selection")))) end,
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 22)
            row.icon.onClick = function(_, button) row:Click(button) end
            row:Place(row.icon, "name")
        end,
        onClick = function(t)
            if t.ok == false then return P.Tell(false, t.reason) end
            Do("Apply", "SelectTarget", t)
        end,
        draw = function(row, t)
            local c = row.cells
            row.icon:SetItem(t.link or t.id)
            c.name:SetText(t.ok == false and NS.T(Str(t.reason) or "carregando") or TargetName(t))
            if t.ok == false then c.name:SetColor("grey") end
            c.ilvl:SetText(Num(t.ilvl) and tostring(floor(t.ilvl)) or "")
            c.where:SetColor("dim")
            c.where:SetText(t.where == "corpo" and "vestido" or "bolsa")
            c.current:SetColor(t.current and "accent" or "dim")
            c.current:SetText(t.current or "-")
        end,
    }), sec.body, top, foot)
    pane.noTargets = P.Blank(pane.targets.view)
end

local STATE_COLOR = { pronta = "green", substituir = "amber", sem_material = "red", combate = "red", sem_api = "red" }

local items = { key = "itens", label = "Meus itens", tip = "Encantar o que é seu: um item, ou vários em sequência" }
function items.build(pane)
    local Kit = NS.Kit
    pane.left = CreateFrame("Frame", nil, pane)
    pane.right = Kit.Section(pane, "Item", 300, 200)
    P.Split(pane, pane.left, pane.right, 0.44)
    pane.column = BuildColumn(pane, pane.left)
    BuildTargets(pane, pane.right)
    pane.blank = P.Blank(pane)
end

local function RefreshPlan(pane)
    local plan, done = List(Do("Apply", "Plan")), 0
    for _, step in ipairs(plan) do if step.done then done = done + 1 end end
    pane.foot:Show1(pane.plan, #plan > 0)
    pane.clearPlan:SetShown(#plan > 0)
    pane.actions:Layout()
    if #plan == 0 then return end
    local low = (pane:GetHeight() or 0) < 360          -- janela baixa: so a faixa do titulo
    pane.plan.note:SetText(NS.T("%d de %d feitos", done, #plan))
    pane.plan.list:SetItems(plan)
    local row = floor(20 * max(1, NS.Kit.FontScale()) + 0.5)
    pane.plan.list:SetShown(not low)
    pane.plan:SetHeight(low and 29 or 33 + 9 + min(3, #plan) * row)
end

function items.refresh(pane)
    local learned = Num(Do("Prof", "Count")) or 0
    local none = learned == 0
    pane.left:SetShown(not none)
    pane.right:SetShown(not none)
    pane.blank:Set(none and "Ainda não li suas receitas. Abra a janela de Encantamento uma vez e elas aparecem aqui." or nil,
        "Abrir Encantamento", OpenGame)
    if none then return end

    for i, b in ipairs(pane.chips) do b:SetOn(P.Opt("apply.d" .. i) ~= false) end
    pane.onlyMats.widget:Refresh()
    pane.source:Refresh()
    NS.Safe(pane.column.Refresh, pane.column)

    local id = Do("Apply", "Selection")
    local targets = id and List(Do("Apply", "Targets", id, P.Opt("apply.source"))) or {}
    pane.targets:SetItems(targets)
    pane.right:SetTitle(id and RecipeName(id) or "Item")
    pane.right.note:SetText(#targets > 0 and NS.T("%d servem", #targets) or "")
    if not id then
        pane.noTargets:Set("Escolha um encantamento na lista ao lado.")
    else
        pane.noTargets:Set(#targets == 0 and "Nenhum item seu aceita este encantamento." or nil,
            P.Opt("apply.source") ~= "ambos" and "Procurar em tudo" or nil, function() P.SetOpt("apply.source", "ambos") end)
    end
    RefreshPlan(pane)

    local state, text = Do("Apply", "Status")
    pane.foot:Put(pane.status, text or "", STATE_COLOR[state] or "dim")
    pane.times.widget:Refresh()
    pane.addPlan:SetEnabled(id ~= nil)
    local armed = Do("Apply", "Armed")
    if pane.apply then
        pane.apply:SetWidth(armed and 260 or 150)
        if pane.apply.Repaint then NS.Safe(pane.apply.Repaint, pane.apply) end
        pane.actions:Layout()
    end
    -- a pergunta "Substituir?" vale 5 s: depois o botao volta sozinho
    if armed and not pane.waiting then
        pane.waiting = true
        NS.After(5.1, function()
            pane.waiting = nil
            NS.Kit.Queue(Page)
        end)
    end
end
function items.arg(_, value)
    local id = Num(value) or Num((Str(value) or ""):match("enchant:(%d+)"))
    if id then PickRecipe(id) end
end
function items.hide() Do("Apply", "CloseGame") end

-------------------------------------------------------------------------------
-- Converter essências. As linhas tem botao seguro dentro: so mudam fora de
-- combate, e por isso nao sao uma Kit.List (que recicla linhas a qualquer hora).
-------------------------------------------------------------------------------
local ROWS = 10

local function SideTip(e, id, count)
    local price, source, age = Do("Prices", "Get", id)
    return { NS.T("%dx %s", count, tostring(Do("Mats", "Name", id) or "?")),
        NS.T("est.: %s cada", P.PriceLine(price, source, age)), e.hint }
end

local function NewSide(row)
    local Kit = NS.Kit
    local s = { icon = Kit.ItemIcon(row, 30), name = Kit.Text(row, 13, "text"), info = Kit.Text(row, 11, "dim") }
    s.name:SetWordWrap(false)
    s.hover = CreateFrame("Frame", nil, row)
    s.hover:EnableMouse(true)
    return s
end

local function PlaceSide(row, s, x, w, high)
    local textW = max(30, w - 38)
    s.icon:ClearAllPoints()
    s.icon:SetPoint("LEFT", row, "LEFT", x, 0)
    s.name:ClearAllPoints() s.info:ClearAllPoints()
    s.name:SetPoint("TOPLEFT", row, "TOPLEFT", x + 38, -7)
    s.info:SetPoint("TOPLEFT", row, "TOPLEFT", x + 38, -(9 + high))
    s.name:Fit(textW)
    s.info:Fit(textW)
    s.hover:ClearAllPoints()
    s.hover:SetPoint("TOPLEFT", row, "TOPLEFT", x + 38, -4)
    s.hover:SetSize(textW, row:GetHeight() - 8)
end

local function LayoutConvert(row)
    local Kit = NS.Kit
    local high = Kit.TextHeight("A", 13, 200)
    row:SetHeight(max(42, 16 + high + Kit.TextHeight("A", 11, 200)))
    local w = row:GetWidth() or 0
    local side = max(80, floor((w - 130 - 34 - 24) / 2))
    PlaceSide(row, row.from, 8, side, high)
    row.arrow:ClearAllPoints()
    row.arrow:SetPoint("LEFT", 8 + side + 8, 0)
    PlaceSide(row, row.to, 8 + side + 34, side, high)
end

local function ConvertRow(pane, i)
    local Kit = NS.Kit
    local row = CreateFrame("Frame", nil, pane.area.content)
    row:SetSize(max(60, pane.area.content:GetWidth()), 42)
    Kit.Fill(row, "band", i % 2 == 0 and 0.12 or 0.06):SetAllPoints()
    row.from, row.to = NewSide(row), NewSide(row)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetSize(16, 16)
    Kit.OnPaint(row, function() Kit.SetIcon(row.arrow, "next", "text") end)
    row.face = Kit.Button(row, "Converter", 118, 26)
    row.face:SetPoint("RIGHT", -8, 0)
    row.face:EnableMouse(false)
    local b = Do("Convert", "Button", i, row)
    if b then
        b:ClearAllPoints()
        b:SetAllPoints(row.face)
        b:SetFrameLevel(row.face:GetFrameLevel() + 1)
        Kit.Tooltip(b, "Converter", function()
            local e = row.entry
            if not e then return nil end
            return { NS.T("Um clique, uma conversão. Dá para fazer %d.", Num(e.times) or 0), Str(e.reason) or e.hint }
        end)
        b:HookScript("OnEnter", NS.Wrap(function() row.face.hot = true row.face:Skin() end))
        b:HookScript("OnLeave", NS.Wrap(function() row.face.hot = false row.face:Skin() end))
    end
    row.secure = b
    row:HookScript("OnSizeChanged", NS.Wrap(function(self)
        if self:GetWidth() == self.lastWide or NS.InCombat() then return end
        self.lastWide = self:GetWidth()
        LayoutConvert(self)
    end))
    row:Hide()
    return row
end

local essences = { key = "converter", label = "Converter essências", tip = "Três essências menores viram uma maior, e o contrário" }
function essences.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    pane.top = top
    pane.note = top:Note(12, "dim")
    top:Put(pane.note, "Um clique faz uma conversão. O lado que vale mais agora aparece em verde (preços estimados: passe o mouse para ver a fonte).")
    pane.area = P.Between(Kit.Scroll(pane, 300, 200), pane, top)
    pane.stack = Kit.Stack(pane.area.content, 4)
    pane.stack.onHeight = function(h) pane.area:SetContentHeight(h) end
    pane.rows = {}
    pane.blank = P.Blank(pane)
end

local function FillSide(s, e, id, count, value, better, extra)
    s.icon:SetItem(id, count)
    local info = NS.ItemInfo(id)
    s.name:SetText(NS.Kit.QualityHex(info and info.quality or 1) .. tostring(Do("Mats", "Name", id) or "?") .. "|r")
    s.info:SetColor(better and "green" or "dim")
    s.info:SetText((extra or "") .. NS.T("%d = %s", count, value and NS.Money(value) .. " " .. NS.T("est.") or NS.T("sem preço")))
    NS.Kit.Tooltip(s.hover, nil, function() return SideTip(e, id, count) end)
end

local function DrawConvert(pane)
    local list = List(Do("Convert", "List", "tudo"))
    for i = 1, ROWS do
        local e = list[i]
        local row = pane.rows[i]
        if e and not row then
            row = ConvertRow(pane, i)
            pane.rows[i] = row
            pane.stack:Add(row, nil, 0, true)
        end
        if row then
            row.entry = e
            Do("Convert", "Assign", i, e and e.id or nil)
            row:SetShown(e ~= nil)
            if e then
                FillSide(row.from, e, e.id, e.take, e.valueFrom, e.better == "de", NS.T("tem %d", Num(e.have) or 0) .. " · ")
                FillSide(row.to, e, e.to, e.give, e.valueTo, e.better == "para")
                row.face:SetEnabled(e.reason == nil)
                row.face:SetLabel(e.reason and e.reason or "Converter")
                LayoutConvert(row)
            end
        end
    end
    pane.stack:Layout()
    pane.top:Show1(pane.note, #list > 0)
    pane.blank:Set(#list == 0 and "Nenhuma essência nas bolsas. Ao desencantar ou comprar essências, elas aparecem aqui para juntar ou separar." or nil,
        "Ver o que desencantar", function() if NS.UI.Main and NS.UI.Main.Open then NS.UI.Main.Open("desencantar") end end)
end
function essences.refresh(pane)
    if NS.InCombat() then
        if not pane.later then
            pane.later = true
            NS.AfterCombat(function()
                pane.later = nil
                NS.Kit.Queue(Page)
            end)
        end
        return
    end
    DrawConvert(pane)
end

-------------------------------------------------------------------------------
-- Ofício
-------------------------------------------------------------------------------
local function LineOf(line)
    for _, l in ipairs(List(Do("Craft", "Lines"))) do if l.line == line then return l end end
end

local function SendMenu(owner, id, n)
    local order = Do("Orders", "Selected")
    local who = type(order) == "table" and Str(order.name)
    local function Send(what) return function()
        P.Tell(Do("Craft", "Send", id, n, what))
    end end
    NS.Kit.Menu(owner, {
        { label = who and NS.T("Mandar para %s", who) or "Escolha um cliente em Pedidos", title = true },
        { label = "Mandar os materiais", disabled = not who, onClick = Send("materiais") },
        { label = "Mandar o link", disabled = not who, onClick = Send("link") },
    })
end

local craft = { key = "oficio", label = "Ofício", tip = "Criar itens de qualquer profissão sua" }
function craft.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(8)
    pane.line = bar:Add(Kit.Dropdown(bar, 180, function()
        local out = {}
        for i, l in ipairs(List(Do("Craft", "Lines"))) do out[i] = { value = l.line, label = l.name } end
        return out
    end, function() return Do("Craft", "Line") end, function(v) Do("Craft", "SetLine", v) end, "Profissão"))
    pane.search = bar:Add(Kit.EditBox(bar, 190, 24, { placeholder = "Procurar receita", onChange = function(_, mine)
        if mine then Kit.Queue(Page) end
    end }))
    pane.all = P.CheckCell(bar, "Mostrar tudo", "char:oficio.showAll", "Também o que não dá para fazer com as bolsas de agora",
        function() Kit.Queue(Page) end)

    local foot = P.Dock(pane, "BOTTOM", 7)
    pane.foot = foot
    pane.chosen = foot:Note(13, "gold")
    local act = foot:Flow(8)
    pane.make = act:Add(Kit.Button(act, "Criar", 120, 26, function()
        P.Tell(Do("Craft", "Make"))
        Kit.Queue(Page)
    end, { "Cria a quantidade escolhida.", "Se for um lote, deixe a janela da profissão aberta até acabar." }, "primary"))
    P.Label(act, "Quantos", "text")
    pane.qty = P.Cell(act, function(c)
        return P.Stepper(c, function() return Do("Craft", "Qty") or 1 end, function(n) Do("Craft", "SetQty", n) end)
    end)
    pane.maxed = act:Add(Kit.Button(act, "Máx", nil, 24, function()
        local id = Do("Craft", "Selected")
        for _, r in ipairs(List(Do("Craft", "List", { showAll = true }))) do
            if r.id == id then Do("Craft", "SetQty", max(1, r.amount)) end
        end
        pane.qty.widget:Refresh()
    end, "Tudo que dá com as bolsas de agora"))
    pane.send = act:Add(Kit.Button(act, "Mandar ao cliente", nil, 24, function(self)
        SendMenu(self, Do("Craft", "Selected"), Do("Craft", "Qty"))
    end, "Link ou materiais desta receita para o cliente selecionado"))

    pane.list = P.Between(Kit.List(pane, {
        columns = {
            { key = "fav", label = "", width = 22 },
            { key = "name", label = "Nome", flex = true, pad = 28 },
            { key = "amount", label = "Dá para fazer", width = 100, align = "RIGHT", tip = "Com os materiais das bolsas" },
        },
        rowHeight = 26, empty = "",
        isSelected = function(r) return r.id == Do("Craft", "Selected") end,
        onClick = function(r, button, row)
            Do("Craft", "Select", r.id)
            if button == "RightButton" then SendMenu(row, r.id, Do("Craft", "Qty")) end
        end,
        makeRow = function(row)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(22, 22)
            row:Place(row.icon, "name")
            row.star = Kit.IconButton(row, "star", 20, "Favorita: aparece primeiro", function()
                if row.item then Do("Craft", "ToggleFav", row.item.id) end
            end)
            row:Place(row.star, "fav")
        end,
        draw = function(row, r)
            Kit.SetIcon(row.icon, r.icon or 134400)
            row.star:SetOn(r.fav == true)
            row.star:SetAlpha(r.fav and 1 or 0.4)
            row.cells.name:SetColor(DIFF_COLOR[r.diff] or "text")
            row.cells.name:SetText(Str(r.name) or "?")
            row.cells.amount:SetColor((Num(r.amount) or 0) > 0 and "green" or "dim")
            row.cells.amount:SetText(tostring(Num(r.amount) or 0))
        end,
    }), pane, top, foot)
    pane.blank = P.Blank(pane.list.view)
end

function craft.refresh(pane)
    local line = Do("Craft", "Line")
    local info = LineOf(line)
    pane.line:Refresh()
    pane.all.widget:Refresh()
    local rows = List(Do("Craft", "List", { text = pane.search:GetText() }))
    pane.list:SetItems(rows)
    local searching = P.Trim(pane.search:GetText()) ~= ""
    if not (info and info.read) then
        local name = info and Str(info.name) or NS.T("a profissão")
        pane.blank:Set(NS.T("Ainda não li as receitas de %s. Abra a janela dela uma vez.", name), NS.T("Abrir %s", name), function()
            P.Tell(Do("Craft", "Open"))
        end)
    elseif #rows == 0 and searching then
        pane.blank:Set("Nenhuma receita com esse nome.", "Limpar busca", function()
            pane.search:SetValue(nil)
            NS.Kit.Queue(Page)
        end)
    else
        pane.blank:Set(#rows == 0 and "Nada para criar com os materiais das bolsas." or nil,
            P.Opt("char:oficio.showAll") ~= true and "Mostrar tudo" or nil, function()
                P.SetOpt("char:oficio.showAll", true)
                NS.Kit.Queue(Page)
            end)
    end
    local id, name, amount = Do("Craft", "Selected"), nil, 0
    if id then
        for _, r in ipairs(List(Do("Craft", "List", { showAll = true }))) do
            if r.id == id then name, amount = r.name, Num(r.amount) or 0 end
        end
    end
    pane.foot:Put(pane.chosen, name and (amount > 0 and NS.T("%s · dá para %d", name, amount) or NS.T("%s · faltam materiais", name))
        or "Escolha uma receita na lista.", name and "gold" or "dim")
    pane.make:SetEnabled(name ~= nil and amount > 0)
    pane.maxed:SetEnabled(name ~= nil and amount > 0)
    pane.send:SetEnabled(name ~= nil)
    pane.qty.widget:Refresh()
end

-------------------------------------------------------------------------------
P.Pages(Page, "encantar", { items, essences, craft })
P.Follow(Page, { "RECEITAS", "BOLSAS", "ENCANTOU", "PROFISSAO", "APLICAR", "CONVERTEU", "OFICIO", "PRECOS", "IDIOMA", "TEMA", "SELECAO", "OPCAO" })
NS.On("PLAYER_EQUIPMENT_CHANGED", function() if Page.frame and NS.Kit then NS.Kit.Queue(Page) end end)

function Page.Card()
    return { title = NS.T("Encantar"), lines = {
        NS.T("Escolha o encantamento, depois o item, e clique em Encantar: um clique por item."),
        NS.T("Se o item já tem encantamento, o botão pergunta antes de substituir."),
        NS.T("Em Converter essências e Ofício ficam as outras coisas da profissão."),
    } }
end

NS.Locale.Add({
    ["não deu certo"] = "that did not work",
    ["Menos um"] = "One less", ["Mais um"] = "One more", ["Shift: menos cinco"] = "Shift: five less", ["Shift: mais cinco"] = "Shift: five more",
    ["Em combate não dá para trocar esta aba."] = "This tab can't be switched in combat.",
    ["Esta tela deu erro. Veja /enc erros."] = "This screen hit an error. See /enc erros.",
    ["sem preço"] = "no price",
    ["escreva um valor, por exemplo 1g 50s"] = "type an amount, for example 1g 50s", ["Gravar"] = "Save", ["Vale na hora"] = "Takes effect right away",
    ["Tirar"] = "Remove", ["Volta ao valor automático"] = "Goes back to the automatic value", ["Cancelar"] = "Cancel",
    ["Meus itens"] = "My items", ["Converter essências"] = "Convert essences", ["Ofício"] = "Crafting",
    ["Encantar o que é seu: um item, ou vários em sequência"] = "Enchant your own gear: one item, or several in a row",
    ["Três essências menores viram uma maior, e o contrário"] = "Three lesser essences become one greater, and back",
    ["Criar itens de qualquer profissão sua"] = "Craft items from any of your professions",
    ["Encantamento"] = "Enchant", ["Item"] = "Item", ["Dá"] = "Can",
    ["Quantas vezes dá com os materiais das bolsas"] = "How many times you can with the materials in your bags",
    ["não sobe mais a perícia"] = "no more skill-ups",
    ["Nenhum encantamento com estes filtros."] = "No enchant matches these filters.",
    ["você não aprendeu este encantamento"] = "you have not learned this enchant",
    ["Laranja"] = "Orange", ["Amarela"] = "Yellow", ["Verde"] = "Green", ["Cinza"] = "Grey",
    ["Sobe a perícia quase sempre"] = "Almost always raises your skill", ["Sobe a perícia muitas vezes"] = "Often raises your skill",
    ["Sobe a perícia de vez em quando"] = "Sometimes raises your skill", ["Não sobe mais a perícia"] = "No longer raises your skill",
    ["Só com material"] = "Have materials", ["Mostra só o que dá para fazer com as bolsas de agora"] = "Shows only what your bags can make right now",
    ["Bolsas"] = "Bags", ["Vestidos"] = "Equipped", ["Ambos"] = "Both",
    ["Plano"] = "Plan", ["%d de %d feitos"] = "%d of %d done", ["o item saiu das bolsas"] = "the item left the bags",
    ["Vezes"] = "Times", ["Quantas vezes seguidas: um clique em Encantar para cada uma"] = "How many times in a row: one click on Enchant for each",
    ["Adicionar ao plano"] = "Add to plan", ["escolha um encantamento e um item"] = "choose an enchant and an item",
    ["este encantamento não serve nesse item"] = "this enchant doesn't fit that item",
    ["Junta este item e este encantamento à lista."] = "Adds this item and this enchant to the list.",
    ["Depois é só clicar em Encantar: um clique por item."] = "Then just click Enchant: one click per item.",
    ["Limpar plano"] = "Clear plan", ["Limpar mesmo?"] = "Really clear?",
    ["Esvazia o plano. Nada que já foi encantado muda."] = "Empties the plan. Nothing already enchanted changes.",
    ["Nv"] = "Lv", ["Nível do item"] = "Item level", ["Onde"] = "Where", ["Encantamento atual"] = "Current enchant",
    ["vestido"] = "equipped", ["bolsa"] = "bag", ["carregando"] = "loading",
    ["Ainda não li suas receitas. Abra a janela de Encantamento uma vez e elas aparecem aqui."] = "I haven't read your recipes yet. Open the Enchanting window once and they show up here.",
    ["Abrir Encantamento"] = "Open Enchanting", ["%d servem"] = "%d fit",
    ["Escolha um encantamento na lista ao lado."] = "Choose an enchant from the list on the left.",
    ["Nenhum item seu aceita este encantamento."] = "None of your items takes this enchant.",
    ["Procurar em tudo"] = "Look everywhere",
    ["%dx %s"] = "%dx %s", ["est.: %s cada"] = "est.: %s each", ["est."] = "est.",
    ["Converter"] = "Convert", ["Um clique, uma conversão. Dá para fazer %d."] = "One click, one conversion. You can do %d.",
    ["Um clique faz uma conversão. O lado que vale mais agora aparece em verde (preços estimados: passe o mouse para ver a fonte)."] = "One click makes one conversion. The side worth more right now is shown in green (estimated prices: hover to see the source).",
    ["%d = %s"] = "%d = %s", ["tem %d"] = "have %d",
    ["Nenhuma essência nas bolsas. Ao desencantar ou comprar essências, elas aparecem aqui para juntar ou separar."] = "No essences in your bags. When you disenchant or buy essences, they show up here to combine or split.",
    ["Ver o que desencantar"] = "See what to disenchant",
    ["Mandar para %s"] = "Send to %s", ["Escolha um cliente em Pedidos"] = "Choose a customer in Orders",
    ["Mandar os materiais"] = "Send the materials", ["Mandar o link"] = "Send the link",
    ["Profissão"] = "Profession", ["Procurar receita"] = "Search recipe", ["Mostrar tudo"] = "Show everything",
    ["Também o que não dá para fazer com as bolsas de agora"] = "Also what your bags can't make right now",
    ["Criar"] = "Create", ["Cria a quantidade escolhida."] = "Creates the chosen amount.",
    ["Se for um lote, deixe a janela da profissão aberta até acabar."] = "For a batch, keep the profession window open until it finishes.",
    ["Quantos"] = "How many", ["Máx"] = "Max", ["Tudo que dá com as bolsas de agora"] = "Everything your bags allow right now",
    ["Mandar ao cliente"] = "Send to customer",
    ["Link ou materiais desta receita para o cliente selecionado"] = "Link or materials of this recipe to the selected customer",
    ["Nome"] = "Name", ["Dá para fazer"] = "Can make", ["Com os materiais das bolsas"] = "With the materials in your bags",
    ["Favorita: aparece primeiro"] = "Favourite: shown first", ["a profissão"] = "the profession",
    ["Ainda não li as receitas de %s. Abra a janela dela uma vez."] = "I haven't read the %s recipes yet. Open its window once.",
    ["Abrir %s"] = "Open %s", ["Nenhuma receita com esse nome."] = "No recipe with that name.", ["Limpar busca"] = "Clear search",
    ["Nada para criar com os materiais das bolsas."] = "Nothing to create with the materials in your bags.",
    ["%s · dá para %d"] = "%s · can make %d", ["%s · faltam materiais"] = "%s · missing materials",
    ["Escolha uma receita na lista."] = "Choose a recipe from the list.",
    ["Encantar"] = "Enchant",
    ["Escolha o encantamento, depois o item, e clique em Encantar: um clique por item."] = "Choose the enchant, then the item, and click Enchant: one click per item.",
    ["Se o item já tem encantamento, o botão pergunta antes de substituir."] = "If the item is already enchanted, the button asks before replacing it.",
    ["Em Converter essências e Ofício ficam as outras coisas da profissão."] = "Convert essences and Crafting hold the profession's other tasks.",
})
