-- Encantador - mais pecas de tela na mesma tabela NS.Kit (carrega logo depois
-- de UI/Kit.lua; nunca redefine um nome dele). API com exemplos: docs/arq/kit.md.
-- Perguntas no proprio botao, menu, copiar texto, tecla de atalho, etiquetas,
-- sugestoes, cor, divisoria, redimensionar, minimizar, Esc, fila de
-- atualizacao, restaurar janelas e lista em grupos.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Kit = NS.Kit

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local BACKDROP = BackdropTemplateMixin and "BackdropTemplate" or nil

NS.Defaults("ui", { sizes = {}, customTheme = {}, minimized = false })

local function UI() return NS.DB().ui end
local function Clamp(v, lo, hi) return max(lo, min(hi, v)) end
local function Number(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

-- Quadro com botao seguro dentro: em combate nao abre, fecha, anda nem estica.
local function Blocked(f) return NS.InCombat() and f:IsProtected() == true end

local function GamePad()
    if not (C_GamePad and C_GamePad.IsEnabled) then return false end
    local ok, on = pcall(C_GamePad.IsEnabled)
    return ok and on == true
end

-- O que depende do tamanho do texto: refaz quando o idioma ou a letra muda.
-- (Os ouvintes do Kit foram registrados antes: aqui os textos ja trocaram.)
local relayouts = {}
local function OnRelayout(fn) relayouts[#relayouts + 1] = fn end
local function RunRelayouts()
    for i = 1, #relayouts do NS.Safe(relayouts[i]) end
    Kit.Settle()                                -- etiquetas e cores mudaram de tamanho: arruma as pilhas
end
NS.Listen("IDIOMA", RunRelayouts)
NS.Listen("OPCAO", function(_, section, key)
    if section == "ui" and (key == nil or key == "fontScale") then RunRelayouts() end
end)

-- Cartao de canto redondo, com as cores do tema.
local function Card(f, bg, edge)
    if BACKDROP and f.SetBackdrop then
        f:SetBackdrop({ bgFile = Kit.FLAT, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        Kit.OnPaint(f, function(self)
            local a, b = Kit.Color(bg), Kit.Color(edge)
            self:SetBackdropColor(a[1], a[2], a[3], 1)
            self:SetBackdropBorderColor(b[1], b[2], b[3], 1)
        end)
    else
        Kit.Fill(f, bg, 1):SetAllPoints()
        Kit.Edges(f, edge, 1)
    end
end

-------------------------------------------------------------------------------
-- Tema "custom": existe sempre; vazio, e igual ao tema em uso
-------------------------------------------------------------------------------
local function RegisterCustom()
    local own = UI().customTheme
    if next(own) ~= nil then return Kit.AddTheme("custom", own) end
    local now = Kit.Theme()
    return Kit.AddTheme("custom", { base = now ~= "custom" and now or nil })
end
NS.OnLoad(RegisterCustom)
NS.Listen("TEMA", function(_, key)
    if key ~= "custom" and next(UI().customTheme) == nil then RegisterCustom() end
end)

-------------------------------------------------------------------------------
-- Kit.Ask(botao, pergunta, segundos, aoSim) -> true quando confirmou.
-- Chamar dentro do clique do botao. O segundo clique so vale depois de 0,5 s
-- (clique duplo nao confirma) e antes de acabar o prazo.
-------------------------------------------------------------------------------
local ASK_MIN = 0.5

local function AskEnd(button)
    local a = button._ask
    if not a then return end
    button._ask = nil
    if button.SetLabel and a.label ~= nil then button:SetLabel(a.label) end
end

function Kit.Ask(button, question, seconds, onYes)
    seconds = max(1, tonumber(seconds) or 3)
    question = tostring(question or "Tem certeza?")
    local now, a = NS.Clock(), button._ask
    -- outra pergunta no mesmo botao (linha de lista reciclada): comeca de novo
    if a and (a.question ~= question or now >= a.at + a.seconds) then
        AskEnd(button)
        a = nil
    end
    if a then
        if now - a.at < ASK_MIN then return false end
        AskEnd(button)
        if onYes then NS.Safe(onYes) end
        return true
    end
    a = { question = question, at = now, seconds = seconds }
    if button.SetLabel and button.GetLabel then
        a.label = button:GetLabel() or ""
        button:SetLabel(question)
    else
        Kit.Toast(question, "warn")             -- botao so de icone: a pergunta vai no aviso
    end
    button._ask = a
    if not button._askHide then
        button._askHide = true
        button:HookScript("OnHide", NS.Wrap(AskEnd))
    end
    NS.After(seconds, function() if button._ask == a then AskEnd(button) end end)
    return false
end

-------------------------------------------------------------------------------
-- Kit.Menu(dono, linhas): menu de contexto. O do jogo quando existe; senao (ou
-- com controle) o popup do Kit.
-- linha = { label=, onClick=, disabled=, title=, checked=, tip= }
-------------------------------------------------------------------------------
local menuHost, menuRows = nil, {}

local function TipLines(tip)
    if type(tip) == "function" then
        local ok, t = NS.Safe(tip)
        tip = ok and t or nil
    end
    if type(tip) ~= "table" then tip = { tip } end
    return tip
end

local function GameMenu(owner, rows)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, r in ipairs(rows) do
            local text = NS.T(tostring(r.label or ""))
            local item
            if r.title then
                item = root:CreateTitle(text)
            else
                local function Run() if r.onClick then NS.Safe(r.onClick) end end
                if r.checked ~= nil then
                    item = root:CreateCheckbox(text, function() return r.checked and true or false end, Run)
                else
                    item = root:CreateButton(text, Run)
                end
                if r.disabled and item then item:SetEnabled(false) end
                if r.tip and item and item.SetTooltip then
                    item:SetTooltip(NS.Wrap(function(tooltip)
                        for i, line in ipairs(TipLines(r.tip)) do
                            if i == 1 then tooltip:SetText(NS.T(tostring(line)), 1, 1, 1, 1, true)
                            else tooltip:AddLine(NS.T(tostring(line)), 1, 1, 1, true) end
                        end
                    end))
                end
            end
        end
    end)
end

-- O popup e o da escolha em lista: um Dropdown invisivel por cima do dono.
local function KitMenu(owner, rows)
    if menuHost and menuHost:IsOpen() then
        local same = menuHost.menuOwner == owner
        menuHost:Close()
        if same then return end                 -- clicar de novo no dono fecha
    end
    menuRows = {}
    for i, r in ipairs(rows) do
        local label = NS.T(tostring(r.label or ""))
        if r.checked then label = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14|t " .. label end
        menuRows[i] = { value = i, label = label, header = r.title, disabled = r.disabled, tip = r.tip, run = r.onClick }
    end
    if not menuHost then
        menuHost = Kit.Dropdown(owner, 60, function() return menuRows end, function() return nil end, function(i)
            local r = menuRows[i]
            if r and r.run then NS.Safe(r.run) end
        end)
        menuHost.Skin = function() end
        menuHost:EnableMouse(false)
        menuHost.label:Hide()
        menuHost._piece = nil                   -- nao e peca da tela: /enc layout ignora
        -- depois da pintura do proprio Dropdown, que mexe no alfa
        Kit.OnPaint(menuHost, function(self) self:SetAlpha(0) end)
    end
    menuHost.menuOwner = owner
    menuHost:SetParent(owner)
    menuHost:ClearAllPoints()
    local w, x = owner:GetWidth() or 60, 0
    if w > 240 then
        -- dono largo (linha de lista): o menu abre onde esta o mouse
        local scale, left = owner:GetEffectiveScale() or 1, owner:GetLeft() or 0
        x = Clamp((GetCursorPosition() or 0) / (scale > 0 and scale or 1) - left, 0, w - 60)
        w = 60
    end
    menuHost:SetPoint("TOPLEFT", owner, "TOPLEFT", x, 0)
    menuHost:SetSize(max(20, w), max(10, owner:GetHeight() or 20))
    menuHost:SetAlpha(0)
    menuHost:Show()
    menuHost:Click()
end

function Kit.Menu(owner, rows)
    if type(rows) == "function" then
        local ok, r = NS.Safe(rows)
        rows = ok and r or nil
    end
    local list = {}
    for _, r in ipairs(type(rows) == "table" and rows or {}) do
        if type(r) == "table" then list[#list + 1] = r end      -- "false" no meio = linha pulada
    end
    if #list == 0 then return false end
    GameTooltip:Hide()
    if MenuUtil and MenuUtil.CreateContextMenu and not GamePad() then
        if pcall(GameMenu, owner, list) then return true end
    end
    KitMenu(owner, list)
    return true
end

-------------------------------------------------------------------------------
-- Kit.CopyBox(titulo, texto): janela com o texto marcado, pronto pro Ctrl+C
-------------------------------------------------------------------------------
local copy

function Kit.CopyBox(title, text)
    if NS.IsSecret(text) then text = nil end
    text = tostring(text or "")
    if not copy then
        local win = Kit.Window("Copy", title, 480, 300, { escClose = true, medal = false, strata = "DIALOG", icon = "scroll" })
        local box
        local function Select()
            box:SetFocus()
            box:HighlightText()
        end
        box = Kit.EditBox(win.body, win.bodyWidth, win.bodyHeight, {
            multiline = true,
            -- so leitura: tecla errada nao estraga o texto
            onChange = function(now, byPlayer)
                if byPlayer and now ~= win.copyText then
                    box:SetValue(win.copyText)
                    Select()
                end
            end,
        })
        box:SetPoint("TOPLEFT")
        box:SetPoint("BOTTOMRIGHT")
        box.edit:SetScript("OnEscapePressed", NS.Wrap(function() win:Close() end))
        win.box, win.Select = box, Select
        win:OnShowRefresh(function(self) self.footer:SetText("Ctrl+C copia. Esc fecha.") end)
        copy = win
    end
    copy.copyText = text
    copy:SetTitle(title or "Copiar")
    copy.box:SetValue(text)
    copy:Open()
    copy.Select()
    return copy
end

-------------------------------------------------------------------------------
-- Kit.KeyBox(parent, nomeDoAtalho): mostra e troca a tecla de um atalho
-------------------------------------------------------------------------------
local keyBoxes = {}
local MODIFIER = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1, UNKNOWN = 1 }
local MOUSE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function KeysOf(name)
    if not GetBindingKey then return {} end
    local r = { pcall(GetBindingKey, name) }
    local out = {}
    if r[1] then for i = 2, #r do if type(r[i]) == "string" then out[#out + 1] = r[i] end end end
    return out
end

local function KeyText(key)
    if GetBindingText then
        local ok, t = pcall(GetBindingText, key)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return key
end

local function ActionName(action)
    if GetBindingName then
        local ok, t = pcall(GetBindingName, action)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return action
end

-- key nil = so limpar. Devolve false (e volta como estava) se o jogo recusar.
local function Bind(name, key)
    if NS.InCombat() or not SetBinding then return false end
    local old = KeysOf(name)
    for _, k in ipairs(old) do pcall(SetBinding, k) end
    if key then
        local ok, done = pcall(SetBinding, key, name)
        if not ok or done == false then
            for _, k in ipairs(old) do pcall(SetBinding, k, name) end
            return false
        end
    end
    local save = SaveBindings or AttemptToSaveBindings
    local set = GetCurrentBindingSet and GetCurrentBindingSet() or 1
    if save and (set == 1 or set == 2) then pcall(save, set) end
    return true
end

function Kit.KeyBox(parent, bindingName)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(190, 24)
    f._piece, f.binding = true, bindingName
    f.button = Kit.Button(f, "", 164, 24, nil, function()
        return { "Clique e aperte a tecla nova.", "Esc cancela. O x tira a tecla." }
    end, "quiet")
    f.button:SetPoint("LEFT")
    f.clear = Kit.IconButton(f, "close", 20, "Tirar a tecla")
    f.clear:SetPoint("RIGHT")

    local function Refused() Kit.Toast("Em combate não dá para mudar teclas.", "warn") end
    function f:GetKey() return KeysOf(bindingName)[1] end
    function f:Refresh()
        local keys = KeysOf(bindingName)
        for i, k in ipairs(keys) do keys[i] = KeyText(k) end
        self.button:SetLabel(self.listening and "Aperte uma tecla..." or #keys > 0 and table.concat(keys, " / ") or "sem tecla")
        self.button:SetOn(self.listening)
        self.clear:SetEnabled(#keys > 0 and not self.listening)
    end
    function f:Stop()
        if not self.listening then return end
        self.listening = false
        self:EnableKeyboard(false)
        self:Refresh()
    end
    -- key ja com os modificadores ("CTRL-SHIFT-F"); "" limpa
    function f:SetKey(key)
        if NS.InCombat() then Refused() return false end
        if key == "" then key = nil end
        local ok = Bind(bindingName, key)
        if not ok then Kit.Toast("O jogo não aceitou essa tecla.", "error") end
        self:Refresh()
        return ok
    end
    local function Take(key)
        f:Stop()
        if IsMetaKeyDown and IsMetaKeyDown() then return end
        -- ordem que o jogo usa
        if IsShiftKeyDown() then key = "SHIFT-" .. key end
        if IsControlKeyDown() then key = "CTRL-" .. key end
        if IsAltKeyDown() then key = "ALT-" .. key end
        local ok, action = false, nil
        if GetBindingAction then ok, action = pcall(GetBindingAction, key) end
        if ok and type(action) == "string" and action ~= "" and action ~= bindingName then
            NS.Confirm(NS.T("%s já faz: %s. Trocar?", KeyText(key), ActionName(action)), function() f:SetKey(key) end)
            return
        end
        f:SetKey(key)
    end

    f:EnableKeyboard(false)
    f:SetScript("OnKeyDown", NS.Wrap(function(self, key)
        if not self.listening or MODIFIER[key] then return end
        if key == "ESCAPE" then self:Stop() return end
        Take(key)
    end))
    f.button:RegisterForClicks("AnyUp")
    f.button:SetOnClick(function(_, mouse)
        if f.listening then
            if MOUSE[mouse] then Take(MOUSE[mouse]) else f:Stop() end
            return
        end
        if mouse ~= nil and mouse ~= "LeftButton" then return end
        if NS.InCombat() then Refused() return end
        for _, k in ipairs(keyBoxes) do k:Stop() end
        f.listening = true
        f:SetPropagateKeyboardInput(false)
        f:EnableKeyboard(true)
        f:Refresh()
    end)
    f.clear:SetOnClick(function() f:SetKey("") end)
    f:HookScript("OnHide", NS.Wrap(f.Stop))
    f:HookScript("OnShow", NS.Wrap(f.Refresh))
    keyBoxes[#keyBoxes + 1] = f
    f:Refresh()
    return f
end

NS.On("UPDATE_BINDINGS", function() for _, f in ipairs(keyBoxes) do f:Refresh() end end)

-------------------------------------------------------------------------------
-- Kit.Chips(parent, w, opts): etiquetas que quebram de linha
-- opts: items() -> { { key=, label=, tip=, bad= } }, onRemove(key),
-- onAdd(texto) (devolver false deixa o texto na caixa), placeholder,
-- onHeight(h)
-------------------------------------------------------------------------------
function Kit.Chips(parent, w, opts)
    opts = opts or {}
    local f = Kit.Flow(parent, w or 240, 5)
    f.chips = {}
    local input, lastH

    local function NewChip(i)
        local c = CreateFrame("Frame", nil, f)
        c._piece, c._kitButton = true, true     -- texto cortado: a dica e da etiqueta toda
        c.fill, c.edge = Kit.Fill(c, "card", 0.75), Kit.Edges(c, "edge", 0.7)
        c.fill:SetAllPoints()
        c.label = Kit.Text(c, 11, "text")
        c.label:SetPoint("LEFT", 7, 0)
        if opts.onRemove then
            c.remove = Kit.IconButton(c, "close", 15, "Tirar", function()
                local key = c.key
                if key == nil then return end
                NS.Safe(opts.onRemove, key)
                f:Refresh()
            end)
            c.remove:SetPoint("RIGHT", -3, 0)
        end
        f.chips[i] = c
        return c
    end

    if opts.onAdd then
        input = Kit.EditBox(f, min(130, max(60, (w or 240) - 4)), 22, { placeholder = opts.placeholder or "Adicionar..." })
        f.input = input
        input.edit:SetScript("OnEnterPressed", NS.Wrap(function()
            local text = strtrim(input.edit:GetText() or "")
            if text == "" then input:ClearFocus() return end
            local ok, kept = NS.Safe(opts.onAdd, text)
            if ok and kept ~= false then input:SetValue(nil) end
            f:Refresh()
        end))
    end

    function f:Refresh()
        local ok, items = true, opts.items
        if type(items) == "function" then ok, items = NS.Safe(items) end
        if not ok or type(items) ~= "table" then items = {} end
        local wide = max(60, self:GetWidth() or 0)
        local extra = opts.onRemove and 29 or 14
        self.items = {}
        for i, it in ipairs(items) do
            local c = self.chips[i] or NewChip(i)
            c.key = it.key
            c.fill:SetFill(it.bad and "red" or "card", it.bad and 0.10 or 0.75)
            c.edge:Set(it.bad and "red" or "edge", 0.7)
            c.label:SetColor(it.bad and "red" or "text")
            c.label:SetText(tostring(it.label or it.key))
            c.label:Fit(max(20, wide - extra))
            c:SetSize(min(wide, ceil(c.label:GetWidth() or 20) + extra), 22)
            Kit.Tooltip(c, nil, it.tip)
            c:Show()
            self.items[i] = c
        end
        for i = #items + 1, #self.chips do
            self.chips[i].key = nil
            self.chips[i]:Hide()
        end
        if input then self.items[#self.items + 1] = input end
        self:Layout()
        local h = self:GetHeight()
        if h ~= lastH then
            lastH = h
            if opts.onHeight then NS.Safe(opts.onHeight, h) end
        end
    end
    local lastW
    f:HookScript("OnSizeChanged", NS.Wrap(function(self)
        local now = self:GetWidth()
        if now ~= lastW then
            lastW = now
            self:Refresh()
        end
    end))
    f:HookScript("OnShow", NS.Wrap(function(self) self:Refresh() end))
    OnRelayout(function() f:Refresh() end)
    f:Refresh()
    return f
end

-------------------------------------------------------------------------------
-- Kit.Suggest(caixa, procurar, aoEscolher): lista embaixo da caixa de texto
-- procurar(texto) -> { { value=, label= } }; aoEscolher(value, label)
-------------------------------------------------------------------------------
local SUGGEST_MAX, SUGGEST_ROW = 8, 22
local pop                                       -- um popup so, da caixa em uso

local function CloseSuggest(owner)
    if not pop or not pop:IsShown() or (owner and pop.owner ~= owner) then return end
    pop.owner = nil
    pop:Hide()
end

local function SuggestPopup()
    if pop then return pop end
    pop = CreateFrame("Frame", nil, UIParent, BACKDROP)
    pop:Hide()
    pop:SetFrameStrata("FULLSCREEN_DIALOG")
    pop:SetClampedToScreen(true)
    pop:EnableMouse(true)
    Card(pop, "card", "edge")
    pop.list = Kit.List(pop, {
        rowHeight = SUGGEST_ROW, columns = { { key = "label", flex = true } },
        onClick = function(item) if pop.owner then pop.owner.pick(item) end end,
    })
    pop.list:SetPoint("TOPLEFT", 5, -5)
    pop.list:SetPoint("BOTTOMRIGHT", -5, 5)
    return pop
end

function Kit.Suggest(editBox, search, onPick)
    local e = editBox.edit or editBox
    local S = { rows = {} }
    local focused = false

    function S.IsOpen() return pop ~= nil and pop:IsShown() and pop.owner == S end
    function S.Close() CloseSuggest(S) end
    function S.pick(item)
        S.Close()
        e:SetText(tostring(item.label or ""))
        e:ClearFocus()
        if onPick then NS.Safe(onPick, item.value, item.label) end
    end
    function S.Update()
        local text = strtrim(e:GetText() or "")
        local ok, found = true, nil
        if text ~= "" then ok, found = NS.Safe(search, text) end
        S.rows = {}
        for _, r in ipairs(ok and type(found) == "table" and found or {}) do
            if #S.rows >= SUGGEST_MAX then break end
            S.rows[#S.rows + 1] = { value = r.value, label = tostring(r.label or r.value) }
        end
        if #S.rows == 0 then S.Close() return end
        local p = SuggestPopup()
        p.owner = S
        local base = UIParent:GetEffectiveScale() or 1
        p:SetScale((editBox:GetEffectiveScale() or 1) / (base > 0 and base or 1))
        p:SetSize(max(160, editBox:GetWidth() or 0), #S.rows * floor(SUGGEST_ROW * max(1, Kit.FontScale()) + 0.5) + 10)
        p:ClearAllPoints()
        p:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -2)
        p:Show()
        p.list:SetItems(S.rows)
        p.list:ScrollTo(1)
    end
    -- O clique numa linha tira o foco da caixa antes de o clique valer: so fecha
    -- depois de um respiro, e nunca com o mouse em cima da lista.
    local function Leaving()
        if not S.IsOpen() or focused then return end
        if pop:IsMouseOver() then NS.After(0.2, Leaving) else S.Close() end
    end

    e:HookScript("OnTextChanged", NS.Wrap(function(_, byPlayer) if byPlayer then S.Update() end end))
    e:HookScript("OnEditFocusGained", NS.Wrap(function() focused = true end))
    e:HookScript("OnEditFocusLost", NS.Wrap(function()
        focused = false
        NS.After(0.2, Leaving)
    end))
    e:HookScript("OnHide", NS.Wrap(S.Close))
    local enter, escape = e:GetScript("OnEnterPressed"), e:GetScript("OnEscapePressed")
    e:SetScript("OnEnterPressed", NS.Wrap(function(...)
        if S.IsOpen() and S.rows[1] then S.pick(S.rows[1]) return end
        if enter then enter(...) end
    end))
    e:SetScript("OnEscapePressed", NS.Wrap(function(...)
        if S.IsOpen() then S.Close() return end
        if escape then escape(...) end
    end))
    editBox.suggest = S
    return S
end

-------------------------------------------------------------------------------
-- Kit.Swatch(parent, get, set, label): quadrado de cor + R, G, B (0 a 255)
-- get() -> { r, g, b } (0 a 1); set({ r, g, b })
-------------------------------------------------------------------------------
function Kit.Swatch(parent, get, set, label)
    local f = CreateFrame("Frame", nil, parent)
    f._piece = true
    local pending, autoWidth

    local function Read()
        local ok, c = NS.Safe(get)
        if not ok or type(c) ~= "table" then c = {} end
        local out = {}
        for i = 1, 3 do out[i] = Number(c[i]) and Clamp(c[i], 0, 1) or 0 end
        return out
    end
    local function Commit(c)
        pending = nil
        NS.Safe(set, c)
        f:Refresh()
    end
    -- arrastar no seletor manda muitas cores seguidas: grava 20 por segundo no maximo
    local function Soon(c)
        local first = pending == nil
        pending = c
        f:Paint(c)
        if first then NS.After(0.05, function() if pending then Commit(pending) end end) end
    end

    f.square = CreateFrame("Button", nil, f)
    f.square:SetSize(22, 22)
    f.square:SetPoint("LEFT")
    local color = Kit.Fill(f.square, { 0, 0, 0 }, 1, "ARTWORK")
    color:SetPoint("TOPLEFT", 1, -1)
    color:SetPoint("BOTTOMRIGHT", -1, 1)
    Kit.Edges(f.square, "edge", 1, 1, "OVERLAY")
    Kit.Tooltip(f.square, nil, "Abrir o seletor de cores do jogo")

    f.boxes = {}
    for i, letter in ipairs({ "R", "G", "B" }) do
        local b = Kit.EditBox(f, 40, 22, { numeric = true, maxLetters = 3, placeholder = letter, onCommit = function(v)
            local c = Read()
            if v then c[i] = Clamp(v, 0, 255) / 255 end
            Commit(c)
        end })
        f.boxes[i] = b
    end
    -- as caixas acompanham a letra; a largura do conjunto tambem, se a tela nao mudou
    local function Layout()
        local k = Kit.FontScale()
        local box = 16 + ceil(23 * k)
        for i, b in ipairs(f.boxes) do
            b:SetWidth(box)
            b:ClearAllPoints()
            b:SetPoint("RIGHT", -(3 - i) * (box + 4), 0)
        end
        if autoWidth == nil or f:GetWidth() == autoWidth then
            autoWidth = 35 + ceil(95 * k) + 3 * (box + 4)
            local room = parent:GetWidth() or 0
            if room >= 230 then autoWidth = min(autoWidth, floor(room)) end
            f:SetWidth(autoWidth)
        end
    end
    f:SetHeight(24)
    Layout()
    OnRelayout(Layout)
    f.label = Kit.Text(f, 12, "text")
    f.label:SetPoint("LEFT", f.square, "RIGHT", 7, 0)
    f.label:SetPoint("RIGHT", f.boxes[1], "LEFT", -6, 0)
    f.label:Shrink(0.8)
    f.label:SetText(label or "")

    function f:Paint(c)
        color:SetFill(c, 1)
        for i = 1, 3 do self.boxes[i]:SetValue(floor(c[i] * 255 + 0.5)) end
    end
    function f:Refresh() self:Paint(Read()) end
    function f:SetEnabled(on)
        self.square:SetEnabled(on and true or false)
        for i = 1, 3 do self.boxes[i].edit:SetEnabled(on and true or false) end
        self:SetAlpha(on and 1 or 0.45)
    end

    f.square:SetScript("OnClick", NS.Wrap(function()
        local picker = ColorPickerFrame
        if not picker then return end
        local old = Read()
        local function Changed()
            local r, g, b = picker:GetColorRGB()
            if Number(r) and Number(g) and Number(b) then Soon({ r, g, b }) end
        end
        local function Cancelled() Commit(old) end
        if picker.SetupColorPickerAndShow then
            picker:SetupColorPickerAndShow({ r = old[1], g = old[2], b = old[3], hasOpacity = false,
                swatchFunc = NS.Wrap(Changed), cancelFunc = NS.Wrap(Cancelled) })
        else
            -- a cor entra antes do retorno: mudar a cor inicial nao e escolha
            picker:Hide()
            picker.func, picker.opacityFunc, picker.cancelFunc = nil, nil, nil
            picker.hasOpacity = false
            picker:SetColorRGB(old[1], old[2], old[3])
            picker.func, picker.cancelFunc = NS.Wrap(Changed), NS.Wrap(Cancelled)
            picker:Show()
        end
    end))
    f:Refresh()
    return f
end

-------------------------------------------------------------------------------
-- Kit.Splitter(parent, get, set, onMove): divisoria vertical entre colunas
-- get() -> valor, minimo, maximo (lidos ao comecar a arrastar)
-- onMove(valor) enquanto arrasta; set(valor) ao soltar. A tela ancora a barra.
-------------------------------------------------------------------------------
local dragging

local function CursorX(f)
    local x = GetCursorPosition()
    local s = f:GetEffectiveScale() or 1
    return (x or 0) / (s > 0 and s or 1)
end

function Kit.Splitter(parent, get, set, onMove)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(8, 100)
    local line = Kit.Fill(b, "line", 0.35, "ARTWORK")
    line:SetWidth(1)
    line:SetPoint("TOP")
    line:SetPoint("BOTTOM")
    local grip = Kit.Fill(b, "line", 0.55, "ARTWORK", 1)
    grip:SetSize(4, 28)
    grip:SetPoint("CENTER")
    local function Paint(hot)
        line:SetFill(hot and "gold" or "line", hot and 0.8 or 0.35)
        grip:SetFill(hot and "gold" or "line", hot and 1 or 0.55)
    end

    function b:Stop()
        if dragging ~= self then return end
        dragging = nil
        self:SetScript("OnUpdate", nil)
        Paint(false)
        if self.value ~= nil then NS.Safe(set, self.value) end
    end
    b:SetScript("OnEnter", NS.Wrap(function() Paint(true) end))
    b:SetScript("OnLeave", NS.Wrap(function(self) if dragging ~= self then Paint(false) end end))
    b:SetScript("OnMouseDown", NS.Wrap(function(self, mouse)
        if mouse ~= nil and mouse ~= "LeftButton" then return end
        if Blocked(parent) then return end
        local ok, v, lo, hi = NS.Safe(get)
        if not ok or not Number(v) then return end
        lo, hi = Number(lo) and lo or 0, Number(hi) and hi or math.huge
        hi = max(lo, hi)
        local from, start = CursorX(self), Clamp(v, lo, hi)
        self.value, dragging = start, self
        self:SetScript("OnUpdate", NS.Wrap(function(me)
            local now = Clamp(floor(start + CursorX(me) - from + 0.5), lo, hi)
            if now ~= me.value then
                me.value = now
                if onMove then NS.Safe(onMove, now) end
            end
        end))
    end))
    b:SetScript("OnMouseUp", NS.Wrap(b.Stop))
    b:SetScript("OnHide", NS.Wrap(b.Stop))
    Kit.Tooltip(b, nil, "Arraste para mudar a largura das colunas")
    return b
end

-------------------------------------------------------------------------------
-- Kit.Resizable(win, key, minW, minH, maxW, maxH, onSize)
-------------------------------------------------------------------------------
local sizing

-- Prende pelo canto de cima a esquerda (minimizar encolhe pra cima).
local function PinTopLeft(win)
    local left, top = win:GetLeft(), win:GetTop()
    if not left or not top then return end
    win:ClearAllPoints()
    win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    Kit.SavePosition(win, win.key or "?")
end

function Kit.Resizable(win, key, minW, minH, maxW, maxH, onSize)
    if win.sizer then return win.sizer end
    key = tostring(key or win.key)
    local s = { key = key, w = win:GetWidth(), h = win:GetHeight() }
    win.sizer = s
    minW, minH = max(120, tonumber(minW) or 300), max(80, tonumber(minH) or 200)
    maxW, maxH = max(minW, tonumber(maxW) or 1600), max(minH, tonumber(maxH) or 1000)

    -- nunca maior que a tela (salvo num monitor grande, aberto num pequeno)
    local function Limits()
        local scale = win._scale or 1
        local sw, sh = (UIParent:GetWidth() or 0) / scale, (UIParent:GetHeight() or 0) / scale
        return max(minW, sw > 600 and min(maxW, floor(sw)) or maxW), max(minH, sh > 400 and min(maxH, floor(sh)) or maxH)
    end
    local function Bounds()
        local w, h = Limits()
        if win.SetResizeBounds then
            win:SetResizeBounds(minW, minH, w, h)
        else
            if win.SetMinResize then win:SetMinResize(minW, minH) end
            if win.SetMaxResize then win:SetMaxResize(w, h) end
        end
    end
    -- tamanho salvo, saneado; sem um que preste, o de fabrica
    function s:Apply()
        local saved = UI().sizes[key]
        local w, h = s.w, s.h
        if type(saved) == "table" and Number(saved.w) and Number(saved.h) then w, h = saved.w, saved.h end
        local hiW, hiH = Limits()
        w, h = Clamp(floor(w + 0.5), minW, hiW), Clamp(floor(h + 0.5), minH, hiH)
        if win.minimized then
            win._fullH = h
            win:SetWidth(w)
        else
            win:SetSize(w, h)
        end
    end

    local grip = CreateFrame("Button", nil, win)
    s.grip = grip
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel((win:GetFrameLevel() or 1) + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    Kit.Tooltip(grip, nil, "Arraste para mudar o tamanho da janela")

    function s:Stop()
        if sizing ~= s then return end
        sizing = nil
        win:StopMovingOrSizing()
        if win.SetUserPlaced then pcall(win.SetUserPlaced, win, false) end
        UI().sizes[key] = { w = floor((win:GetWidth() or s.w) + 0.5), h = floor((win:GetHeight() or s.h) + 0.5) }
        Kit.SavePosition(win, win.key or "?")
    end
    grip:SetScript("OnMouseDown", NS.Wrap(function(_, mouse)
        if mouse ~= nil and mouse ~= "LeftButton" then return end
        if win.minimized or UI().locked == true or Blocked(win) then return end
        Bounds()
        sizing = s
        win:StartSizing("BOTTOMRIGHT")
    end))
    grip:SetScript("OnMouseUp", NS.Wrap(function() s:Stop() end))
    win:HookScript("OnHide", NS.Wrap(function() s:Stop() end))

    local waiting = false
    win:HookScript("OnSizeChanged", NS.Wrap(function()
        if not onSize or waiting or win.minimized then return end
        waiting = true
        NS.After(0.05, function()
            waiting = false
            if not win.minimized then onSize(win:GetWidth(), win:GetHeight()) end
        end)
    end))

    win:SetResizable(true)
    NS.AfterCombat(function()
        Bounds()
        s:Apply()
    end)
    return s
end

-- O evento vem antes do bloqueio de combate: ainda da pra soltar tudo.
NS.On("PLAYER_REGEN_DISABLED", function()
    if sizing then sizing:Stop() end
    if dragging and dragging:GetParent():IsProtected() == true then dragging:Stop() end
    for _, k in ipairs(keyBoxes) do k:Stop() end
end)

-------------------------------------------------------------------------------
-- Kit.Minimize(win, ligado) -> true se mudou (ou ja estava)
-- Fica so a faixa do titulo (e as linhas de win:SetHeaderRows); o canto de cima
-- a esquerda nao sai do lugar.
-------------------------------------------------------------------------------
local HEADER, MEDAL = 40, 68
local MAIN = "EncantadorMain"                   -- a unica que lembra entre sessoes

-- Peca da faixa de cima: presa em cima e com a altura dela (ou a do medalhao).
local function InHeader(win, region, medal)
    if region == win.title or (medal and region == win.icon) then return true end
    local p, _, rp = region:GetPoint(1)
    if type(p) ~= "string" or type(rp) ~= "string" or not p:find("^TOP") or not rp:find("^TOP") then return false end
    local h = floor((region:GetHeight() or 0) + 0.5)
    return h == HEADER or (medal and h == MEDAL)
end

-- Fundo das linhas do cabecalho quando a pagina some.
local function MiniBack(win)
    if win._miniBack then return win._miniBack end
    local back = {}
    for i, c in ipairs({ "wood", "metal", "bg" }) do
        local t = Kit.Fill(win, c, 1, "BACKGROUND", i - 4)
        t:SetPoint("TOPLEFT", i, 2 - HEADER)
        t:SetPoint("BOTTOMRIGHT", -i, i)
        back[i] = t
    end
    win._miniBack = back
    return back
end

function Kit.Minimize(win, on)
    on = on and true or false
    if (win.minimized or false) == on then return true end
    if Blocked(win) then
        Kit.Toast("Em combate não dá para mudar esta janela.", "warn")
        return false
    end
    if not win._miniHooked then
        win._miniHooked = true
        -- solta de um arrasto: a altura encolhida nao pode virar a referencia
        win.drag:HookScript("OnDragStop", NS.Wrap(function() if win.minimized then PinTopLeft(win) end end))
    end
    if win.sizer then win.sizer:Stop() end
    PinTopLeft(win)
    if on then
        win._fullH = win:GetHeight()
        win._mini = {}
        -- com linhas no cabecalho o medalhao cabe inteiro
        local height = win.headHeight or HEADER
        local medal = win.hasMedal and height >= MEDAL
        for _, r in ipairs({ win:GetRegions() }) do
            if r ~= win.icon and r:IsShown() and not InHeader(win, r, medal) then
                r:Hide()
                win._mini[#win._mini + 1] = r
            end
        end
        if height > HEADER then for _, t in ipairs(MiniBack(win)) do t:Show() end end
        if not medal then
            -- o medalhao nao cabe: o icone vai pro soquete da ponta
            win._iconW = win.icon:GetWidth()
            win._iconPoint = { win.icon:GetPoint(1) }
            win.icon:ClearAllPoints()
            win.icon:SetSize(17, 17)
            win.icon:SetPoint("CENTER", win, "TOPLEFT", 15, -14.5)
        end
        win.minimized = true
        win.body:Hide()
        if win.sizer then win.sizer.grip:Hide() end
        win:SetHeight(height)
    else
        win.minimized = false
        win:SetHeight(win._fullH or 400)
        for _, r in ipairs(win._mini or {}) do r:Show() end
        win._mini = nil
        for _, t in ipairs(win._miniBack or {}) do t:Hide() end
        local p = win._iconPoint
        if p then
            win._iconPoint = nil
            win.icon:ClearAllPoints()
            win.icon:SetSize(win._iconW, win._iconW)
            win.icon:SetPoint(p[1], p[2], p[3], p[4], p[5])
        end
        win.body:Show()
        if win.sizer then win.sizer.grip:Show() end
        if win:IsVisible() then win:Refresh() end
    end
    if win.key == MAIN then UI().minimized = on end
    return true
end

-------------------------------------------------------------------------------
-- Kit.Float(nome, w, h, opts): quadro pequeno arrastavel, lugar em ui.pos[nome].
-- opts: title, close = true (x), point = { "TOP", x, y } (lugar de fabrica),
-- strata, bare = true (sem fundo: so carrega cartoes, que viram alca com
-- f:AddHandle(cartao)). Nunca por botao seguro dentro: ele precisa abrir,
-- fechar e andar em combate.
-------------------------------------------------------------------------------
local floats, floatByName = {}, {}
Kit.floats = floats

function Kit.Float(name, w, h, opts)
    name = tostring(name or "?")
    if floatByName[name] then return floatByName[name] end
    opts = opts or {}
    local f = Kit.Panel(UIParent, max(48, w or 200), max(48, h or 80), { small = true, bare = opts.bare, follow = true })
    f:Hide()
    f.key, f._path = name, name
    floats[#floats + 1], floatByName[name] = f, f
    f:SetFrameStrata(opts.strata or "MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    local point = type(opts.point) == "table" and opts.point or {}

    local moving = false
    function f:StopDrag()
        if not moving then return end
        moving = false
        self:StopMovingOrSizing()
        if self.SetUserPlaced then pcall(self.SetUserPlaced, self, false) end
        PinTopLeft(self)                        -- crescer (mais avisos) desce, nao anda
    end
    local function Start()
        if UI().locked == true then return end
        moving = true
        f:StartMoving()
    end
    local function Stop() f:StopDrag() end
    -- outro quadro de dentro que tambem arrasta o conjunto
    function f:AddHandle(handle)
        handle:EnableMouse(true)
        handle:RegisterForDrag("LeftButton")
        handle:HookScript("OnDragStart", NS.Wrap(Start))
        handle:HookScript("OnDragStop", NS.Wrap(Stop))
        return handle
    end
    if not opts.bare then f:AddHandle(f) end
    f:HookScript("OnHide", NS.Wrap(Stop))
    f:HookScript("OnShow", NS.Wrap(function(self)
        if self:IsProtected() == true and not self._warned then
            self._warned = true
            error("Kit.Float \"" .. name .. "\": botao seguro dentro trava o quadro em combate; use Kit.Window")
        end
    end))

    function f:RestorePosition() Kit.RestorePosition(self, name, point[1] or "TOP", point[2] or 0, point[3] or -140) end
    function f:ResetPosition()
        self:StopDrag()
        UI().pos[name] = nil
        self:RestorePosition()
    end
    function f:ApplyScale()
        self._scale = Kit.UIScale()
        self:SetScale(self._scale)
        self:RestorePosition()
    end
    function f:Open() self:Show() return true end
    function f:Close() self:Hide() return true end
    function f:Toggle() self:SetShown(not self:IsShown()) return true end

    if opts.close then
        f.close = Kit.IconButton(f, "close", 18, "Fechar", function() f:Close() end)
        f.close:SetPoint("TOPRIGHT", -8, -8)
    end
    if opts.title then
        f.title = Kit.Text(f, 13, "gold")
        f.title:SetPoint("TOPLEFT", 12, -10)
        f.title:SetPoint("TOPRIGHT", opts.close and -30 or -12, -10)
        f.title:Shrink(0.8)
        f.title:SetText(opts.title)
        f.body:ClearAllPoints()
        f.body:SetPoint("TOPLEFT", 12, -33)
        f.body:SetPoint("BOTTOMRIGHT", -12, 11)
    end
    function f:SetTitle(t) if self.title then self.title:SetText(t) end end
    f:ApplyScale()
    return f
end

NS.Listen("OPCAO", function(_, section)
    if section ~= "ui" then return end
    for _, f in ipairs(floats) do if f._scale ~= Kit.UIScale() then f:ApplyScale() end end
end)

-------------------------------------------------------------------------------
-- Kit.Away(win, getOn, getAlpha): a janela esmaece com o mouse longe dela.
-- Sem as funcoes, usa ui.awayOn e ui.away. So ha relogio com a opcao ligada e
-- a janela na tela. Nao esmaece: escrevendo numa caixa dela, com um menu
-- aberto, arrastando, nem com controle. Valor que nao fica abaixo da
-- opacidade normal (ui.opacity) nao muda nada.
-------------------------------------------------------------------------------
local AWAY_CHECK, AWAY_FADE = 0.2, 0.2

function Kit.Away(win, getOn, getAlpha)
    if win.away then return win.away end
    local A = { alpha = 1 }
    win.away = A
    local clock, target

    local function On()
        if GamePad() then return false end
        if not getOn then return UI().awayOn == true end
        local ok, v = NS.Safe(getOn)
        return ok and v and true or false
    end
    local function Value()
        local v
        if getAlpha then
            local ok, x = NS.Safe(getAlpha)
            v = ok and x or nil
        else
            v = UI().away
        end
        v = Clamp(Number(v) and v or 0.5, 0.1, 1)
        local normal = UI().opacity
        return v < Clamp(Number(normal) and normal or 1, 0.5, 1) and v or 1
    end
    local function Writing()
        local e = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() or nil
        for _ = 1, 30 do
            if not e then return false end
            if e == win then return true end
            e = e.GetParent and e:GetParent() or nil
        end
        return false
    end
    local function Here()
        local menu = _G.EncantadorKitPopup
        return win:IsMouseOver() == true or Writing() or (win.sizer ~= nil and sizing == win.sizer)
            or (menu ~= nil and menu:IsShown()) or (pop ~= nil and pop:IsShown())
    end

    local fader = CreateFrame("Frame", nil, win)
    local function Set(a)
        A.alpha = a
        win:SetAlpha(a)
    end
    local function Go(to)
        if to == target then return end
        target = to
        fader:SetScript("OnUpdate", NS.Wrap(function(self, elapsed)
            local step = (elapsed or 0) / AWAY_FADE
            local now = A.alpha < target and min(target, A.alpha + step) or max(target, A.alpha - step)
            Set(now)
            if now == target then self:SetScript("OnUpdate", nil) end
        end))
    end
    local function Rest()
        if clock then clock:Cancel() end
        clock, target = nil, 1
        fader:SetScript("OnUpdate", nil)
        if A.alpha ~= 1 then Set(1) end
    end
    -- chamar se getOn mudar sem passar pelo sinal OPCAO
    function A:Sync()
        if not win:IsVisible() or not On() then Rest() return end
        if not clock then
            target = A.alpha
            clock = NS.Ticker(AWAY_CHECK, function() A:Check() end)
        end
    end
    function A:Check()
        if not win:IsVisible() or not On() then Rest() return end
        Go(Here() and 1 or Value())
    end
    function A:IsRunning() return clock ~= nil end
    win:HookScript("OnShow", NS.Wrap(function() A:Sync() end))
    win:HookScript("OnHide", NS.Wrap(Rest))
    NS.Listen("OPCAO", function(_, section) if section == "ui" then A:Sync() end end)
    A:Sync()
    return A
end

-------------------------------------------------------------------------------
-- Kit.ProxyEscape(nome, ativo, aoEsc): Esc em janela com botao seguro.
-- A janela nunca entra na lista do jogo (ele chamaria Hide em quadro
-- protegido). Quem entra e um quadro vazio, visivel so enquanto o Esc deve
-- agir; quando o jogo o esconde, a tela decide o que fazer.
-- Um Esc = uma acao: primeiro as janelas pequenas (copiar, novidades), depois
-- a ultima janela ativada.
-------------------------------------------------------------------------------
local proxies, proxyNames = {}, {}
local proxySeq = 0
local handled = false                           -- este Esc ja fez alguma coisa

local function SyncAll() for _, p in ipairs(proxies) do p:Sync() end end

local function Handle()
    if handled then return end
    handled = true
    NS.After(0, function()
        handled = false
        SyncAll()
    end)
end

-- Janelas do addon na lista do jogo. A lista e percorrida na ordem: a que vem
-- antes ja fechou quando chega a vez do proxy (o gancho avisa); a que vem
-- depois ainda esta aberta.
local function SubOpen()
    local open = false
    for _, name in ipairs(UISpecialFrames or {}) do
        if type(name) == "string" and name:find("^Encantador") and not proxyNames[name] then
            local w = _G[name]
            if type(w) == "table" and w.IsShown then
                if not w._escHook then
                    w._escHook = true
                    w:HookScript("OnHide", NS.Wrap(Handle))
                end
                open = open or w:IsShown()
            end
        end
    end
    return open
end

function Kit.ProxyEscape(name, isActive, onEscape)
    if proxyNames[name] then return proxyNames[name] end
    local p = CreateFrame("Frame", name, UIParent)
    p:SetSize(1, 1)
    p:SetPoint("TOPLEFT")
    p:Hide()
    proxyNames[name] = p
    proxies[#proxies + 1] = p
    p.seq = 0
    local ours = false

    -- chamar quando a janela abre, fecha, minimiza ou a opcao muda
    function p:Sync()
        local on = false
        if not NS.InCombat() and not GamePad() then
            local ok, v = NS.Safe(isActive)
            on = ok and v and true or false
        end
        if on and not self.active then
            proxySeq = proxySeq + 1
            self.seq = proxySeq
        end
        self.active = on
        if on then SubOpen() end                -- poe o gancho nas janelas ja criadas
        if self:IsShown() ~= on then
            ours = true
            self:SetShown(on)
            ours = false
        end
    end
    p:SetScript("OnHide", NS.Wrap(function(self)
        -- IsShown ainda verdadeiro: foi a interface inteira que sumiu (Alt+Z), nao o Esc
        if ours or self:IsShown() then return end
        local mine = self.active and not handled and not SubOpen() and not NS.InCombat()
        if mine then
            for _, o in ipairs(proxies) do
                if o.active and o.seq > self.seq then mine = false end
            end
        end
        if mine then
            Handle()
            NS.Safe(onEscape)
        else
            NS.After(0, SyncAll)                -- nao era a vez desta: volta a esperar
        end
    end))
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    p:Sync()
    return p
end

NS.On("PLAYER_REGEN_DISABLED", SyncAll)
NS.On("PLAYER_REGEN_ENABLED", SyncAll)

-------------------------------------------------------------------------------
-- Kit.Queue(tela): junta pedidos de atualizacao (um a cada 0,1 s, so visivel)
-- tela = tabela com Refresh() e, se tiver, frame ou IsShown(); um quadro com
-- :Refresh(); ou uma funcao. Escondida, atualiza quando aparecer (com frame).
-------------------------------------------------------------------------------
local queued = {}

local function RunQueued(screen)
    queued[screen] = nil
    if type(screen) == "function" then NS.Safe(screen) return end
    local isFrame = screen.GetObjectType ~= nil
    local frame = isFrame and screen or screen.frame
    local visible = true
    if type(frame) == "table" and frame.IsVisible then
        visible = frame:IsVisible() and true or false
        if not visible and not frame._queueHook then
            frame._queueHook = true
            frame:HookScript("OnShow", NS.Wrap(function() if screen._stale then Kit.Queue(screen) end end))
        end
    elseif type(screen.IsShown) == "function" then
        local ok, v = NS.Safe(screen.IsShown)
        visible = ok and v and true or false
    end
    screen._stale = not visible
    if not visible or type(screen.Refresh) ~= "function" then return end
    if isFrame then NS.Safe(screen.Refresh, screen) else NS.Safe(screen.Refresh) end
end

function Kit.Queue(screen)
    if type(screen) ~= "table" and type(screen) ~= "function" then return false end
    if queued[screen] then return true end
    queued[screen] = true
    NS.After(0.1, function() RunQueued(screen) end)
    return true
end

-------------------------------------------------------------------------------
-- Kit.ResetAll(): lugar, tamanho, escala e minimizado de todas as janelas.
-- Janela protegida em combate volta ao lugar quando a luta acabar.
-------------------------------------------------------------------------------
local function ResetWindow(win)
    if Blocked(win) then
        NS.AfterCombat(function() ResetWindow(win) end)
        return
    end
    if win.minimized then Kit.Minimize(win, false) end
    if win.sizer then
        win.sizer:Stop()
        UI().sizes[win.sizer.key] = nil
        win.sizer:Apply()
    end
    win:ResetPosition()
end

function Kit.ResetAll()
    local ui = UI()
    ui.pos, ui.sizes, ui.minimized = {}, {}, false
    Kit.SetScale(1)
    for _, win in ipairs(Kit.windows) do NS.Safe(ResetWindow, win) end
    for _, f in ipairs(floats) do NS.Safe(f.ResetPosition, f) end
    NS.Emit("OPCAO", "ui", "pos")
end

-------------------------------------------------------------------------------
-- Kit.Groups(itens, grupos) -> lista plana pra Kit.List, com linha de titulo
-- grupo = { key=, label=, test = fn(item), folded=, always= }
-- Sem test, entra o item com item.group == key. Cada item vai no primeiro
-- grupo que o aceita; o que nao cabe em nenhum fica no fim, sem titulo.
-------------------------------------------------------------------------------
function Kit.Groups(items, groups)
    local flat, inside, rest = {}, {}, {}
    groups = type(groups) == "table" and groups or {}
    for i = 1, #groups do inside[i] = {} end
    for _, item in ipairs(type(items) == "table" and items or {}) do
        local home
        for i, g in ipairs(groups) do
            local ok
            if g.test then
                local ran, v = NS.Safe(g.test, item)
                ok = ran and v
            else
                ok = type(item) == "table" and g.key ~= nil and item.group == g.key
            end
            if ok then home = i break end
        end
        local list = home and inside[home] or rest
        list[#list + 1] = item
    end
    for i, g in ipairs(groups) do
        local n = #inside[i]
        if n > 0 or g.always then
            flat[#flat + 1] = { header = NS.T(tostring(g.label or g.key or "")), key = g.key, count = n, folded = g.folded and true or false }
            if not g.folded then for _, item in ipairs(inside[i]) do flat[#flat + 1] = item end end
        end
    end
    for _, item in ipairs(rest) do flat[#flat + 1] = item end
    return flat
end

NS.Locale.Add({
    ["Tem certeza?"] = "Are you sure?",
    ["Copiar"] = "Copy",
    ["Ctrl+C copia. Esc fecha."] = "Ctrl+C copies. Esc closes.",
    ["Clique e aperte a tecla nova."] = "Click, then press the new key.",
    ["Esc cancela. O x tira a tecla."] = "Esc cancels. The x removes the key.",
    ["Tirar a tecla"] = "Remove the key",
    ["Aperte uma tecla..."] = "Press a key...",
    ["sem tecla"] = "no key",
    ["Em combate não dá para mudar teclas."] = "Keys can't be changed in combat.",
    ["O jogo não aceitou essa tecla."] = "The game refused that key.",
    ["%s já faz: %s. Trocar?"] = "%s already does: %s. Replace it?",
    ["Tirar"] = "Remove",
    ["Adicionar..."] = "Add...",
    ["Abrir o seletor de cores do jogo"] = "Open the game's colour picker",
    ["Arraste para mudar a largura das colunas"] = "Drag to change the column widths",
    ["Arraste para mudar o tamanho da janela"] = "Drag to resize the window",
    ["Em combate não dá para mudar esta janela."] = "This window can't be changed in combat.",
})
