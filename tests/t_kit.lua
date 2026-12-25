-- Pecas de tela (UI/Kit.lua): cria cada uma no mock e exercita uso, tema,
-- idioma, lista de 0 e 5.000 itens, popup, posicao salva, combate e falta de arte.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near

-- O mock nao tem tipo de objeto nem conta por tipo; aqui tem.
local noArt = false
local created = {}
local realCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = realCreate(kind, name, parent, template)
    created[kind] = (created[kind] or 0) + 1
    rawset(f, "GetObjectType", function() return kind end)
    local makeTexture = f.CreateTexture
    rawset(f, "CreateTexture", function(self, ...)
        local t = makeTexture(self, ...)
        rawset(t, "SetTexture", function(s, p)
            rawset(s, "_tex", p)
            if noArt and type(p) == "string" and p:find("Encantador", 1, true) then return false end
            return true
        end)
        rawset(t, "SetColorTexture", function(s, r, g, b, a) rawset(s, "_solid", { r, g, b, a }) end)
        return t
    end)
    local makeText = f.CreateFontString
    rawset(f, "CreateFontString", function(self, ...)
        local t = makeText(self, ...)
        rawset(t, "SetTextColor", function(s, r, g, b) rawset(s, "_color", { r, g, b }) end)
        rawset(t, "SetFont", function(s, font, px) rawset(s, "_px", px) return true end)
        return t
    end)
    return f
end

local NS = T.load(base, { "Core.lua", "UI/Kit.lua" })
NS.DB().ui.fontScale = 1        -- os numeros deste teste sao da letra em 100%
local Kit, C = NS.Kit, NS.Kit.C
T.noErrors("carregar")

-- dica do jogo: guarda o que foi escrito
local tip = {}
rawset(GameTooltip, "SetOwner", function(s, o) tip = { owner = o } end)
rawset(GameTooltip, "SetText", function(s, t) tip[#tip + 1] = t end)
rawset(GameTooltip, "AddLine", function(s, t) tip[#tip + 1] = t end)
rawset(GameTooltip, "AddDoubleLine", function(s, a, b) tip[#tip + 1] = a .. "=" .. b end)
rawset(GameTooltip, "SetHyperlink", function(s, l) tip[#tip + 1] = l end)
local function run(f, script, ...) return f:GetScript(script)(f, ...) end

-------------------------------------------------------------------------------
-- paleta e temas: todo texto le bem no fundo (contraste 4.5 ou mais)
-------------------------------------------------------------------------------
local function lum(c)
    local function ch(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * ch(c[1]) + 0.7152 * ch(c[2]) + 0.0722 * ch(c[3])
end
local function contrast(a, b)
    a, b = lum(a), lum(b)
    if a < b then a, b = b, a end
    return (a + 0.05) / (b + 0.05)
end
local function hex(s) return { tonumber(s:sub(5, 6), 16) / 255, tonumber(s:sub(7, 8), 16) / 255, tonumber(s:sub(9, 10), 16) / 255 } end
for _, theme in ipairs(Kit.Themes()) do
    eq(Kit.SetTheme(theme.value), true, "troca pro tema " .. theme.value)
    for _, k in ipairs({ "bg", "card", "edge", "gold", "text", "dim", "accent", "line", "primary", "green", "red", "amber", "grey", "blue" }) do
        eq(type(C[k]), "table", theme.value .. ": cor " .. k)
    end
    for _, back in ipairs({ "bg", "card" }) do
        for _, k in ipairs({ "text", "dim", "gold", "accent", "green", "red", "amber", "grey", "blue" }) do
            local v = contrast(C[k], C[back])
            ok(v >= 4.5, string.format("%s: %s sobre %s le bem (%.1f)", theme.value, k, back, v))
        end
        for q = 0, 6 do
            local v = contrast(hex(Kit.QualityHex(q)), C[back])
            ok(v >= 4.5, string.format("%s: qualidade %d sobre %s le bem (%.1f)", theme.value, q, back, v))
        end
    end
    for _, k in ipairs({ "btnText", "btnGold" }) do ok(contrast(C[k], C.primary) >= 4.5, k .. " no botao vinho") end
    for _, k in ipairs({ "btnText", "btnGold", "btnDanger" }) do ok(contrast(C[k], C.plaque) >= 4.5, k .. " na placa") end
    ok(contrast(C.inputDim, C.input) >= 4.5, "dica da caixa de escrever")
end
eq(Kit.SetTheme("naoexiste"), false, "tema desconhecido nao troca")
Kit.SetTheme("livro")
eq(Kit.C, C, "a tabela de cores e sempre a mesma")
eq(Kit.Hex({ 1, 0, 0.5 }), "|cffff0080", "Hex de cor")
eq(Kit.Hex("primary"), Kit.Hex(C.primary), "Hex de chave")

-------------------------------------------------------------------------------
-- texto
-------------------------------------------------------------------------------
local host = CreateFrame("Frame", nil, UIParent)
host:SetSize(600, 400)
NS.Locale.Add("Olá", "Hello")
local fs = Kit.Text(host, 12, "text")
fs:SetText("Olá")
eq(fs:GetText(), "Olá", "texto em portugues")
near(fs._color[1], C.text[1], 0.001, "cor da paleta")
fs:SetText("|cffffffff|Hitem:1|h[Arco]|h|r")
ok(not fs:GetText():find("ffffffff"), "branco vira tinta no pergaminho")
fs:SetText(T.SECRET)
ok(true, "valor secreto nao quebra o texto")
fs:SetText(nil)
eq(fs:GetText(), "", "nil vira vazio")
local fill = Kit.Fill(host, "card", 0.5)
eq(fill._solid[1], C.card[1], "Fill com chave")

-- corte: texto maior que o limite mostra o inteiro na dica
local long = Kit.Text(host, 12, "text")
rawset(long, "GetUnboundedStringWidth", function(s) return #s._text * 6 end)
local before = #T.frames
long:SetText("um nome de item bem comprido mesmo")
long:Fit(80)
eq(long:GetWidth(), 80, "Fit limita a largura")
local hover = T.frames[#T.frames]
ok(#T.frames > before and hover:GetScript("OnEnter"), "Fit cria a area da dica")
run(hover, "OnEnter")
eq(tip[1], "um nome de item bem comprido mesmo", "dica com o texto inteiro")
long:SetText("curto")
eq(long:GetWidth(), 31, "Fit abraca texto curto")
tip = {}
run(hover, "OnEnter")
eq(#tip, 0, "texto que cabe nao abre dica")

-------------------------------------------------------------------------------
-- janela
-------------------------------------------------------------------------------
local refreshed = 0
local win = Kit.Window("Teste", "Título", 640, 480, { escClose = true })
eq(win:GetName(), "EncantadorTeste", "nome ganha o prefixo")
eq(win:IsShown(), false, "nasce escondida")
ok(tContains(UISpecialFrames, "EncantadorTeste"), "Esc fecha")
ok(win.body and win.footer, "tem corpo e rodape")
win:OnShowRefresh(function() refreshed = refreshed + 1 end)
eq(win:Toggle(), true, "abre")
eq(refreshed, 1, "atualiza ao abrir")
win:SetTitle("Outro") eq(win.title:GetText(), "Outro", "troca o titulo")
win.close:Click()
eq(win:IsShown(), false, "X fecha")

-- posicao: salva ao soltar, volta igual, sobrevive a troca de tamanho
local placed
local function spy(w)
    rawset(w, "SetPoint", function(_, p, rel, rp, x, y) placed = { p, rel, rp, x, y } end)
end
spy(win)
win:Open()
rawset(win, "GetPoint", function() return "TOPLEFT", UIParent, "TOPLEFT", 40, -60 end)
run(win.drag, "OnDragStart") run(win.drag, "OnDragStop")
eq(NS.DB().ui.pos.EncantadorTeste.x, 40, "x salvo") eq(NS.DB().ui.pos.EncantadorTeste.y, -60, "y salvo")
win:RestorePosition()
eq(placed[1], "TOPLEFT", "volta no mesmo ponto") eq(placed[4], 40, "volta no mesmo x")
Kit.SetScale(0.8)
near(placed[4], 50, 0.001, "tamanho menor: mesmo lugar na tela")
Kit.SetScale(9) eq(NS.DB().ui.scale, 1.6, "tamanho tem teto")
Kit.SetScale(1)
NS.DB().ui.pos.EncantadorTeste = { p = "LIXO", x = "a" }
win:RestorePosition() eq(placed[1], "CENTER", "posicao torta volta pro centro")
NS.DB().ui.pos.EncantadorTeste = { p = "TOP", rp = "TOP", x = 1, y = 2 }
win:ResetPosition() eq(NS.DB().ui.pos.EncantadorTeste, nil, "ResetPosition limpa")

-- em combate, janela com botao seguro nao mexe (senao o jogo bloqueia)
rawset(win, "IsProtected", function() return true end)
T.combat = true
eq(win:Close(), false, "protegida nao fecha em combate") eq(win:IsShown(), true, "continua aberta")
eq(#Kit.toasts, 1, "e avisa")
local moves = 0
rawset(win, "StartMoving", function() moves = moves + 1 end)
run(win.drag, "OnDragStart") eq(moves, 0, "nem anda")
T.combat = false
eq(win:Close(), true, "fora de combate fecha")
rawset(win, "IsProtected", nil)
T.advance(6)

local gear = win:AddHeaderButton("gear", "Ajustes", function() refreshed = -1 end)
gear:Click() eq(refreshed, -1, "botao da moldura")
ok(Kit.Window("Pequena", "Oi", 300, 200, { medal = false, noFooter = true }), "janela pequena")
local panel = Kit.Panel(host, 500, 300)
ok(panel.body and panel.footer and panel.OnShowRefresh, "painel tem os mesmos campos")

-------------------------------------------------------------------------------
-- botoes
-------------------------------------------------------------------------------
local clicks = 0
for _, kind in ipairs({ "primary", "normal", "quiet", "danger" }) do
    local b = Kit.Button(host, "Comprar", 90, 24, function() clicks = clicks + 1 end, "Dica", kind)
    b:Click() run(b, "OnEnter") run(b, "OnMouseDown") run(b, "OnMouseUp") run(b, "OnLeave")
    b:SetOn(true) eq(b:IsOn(), true, kind .. ": ligado") b:SetOn(false)
    b:Disable() b:Click() b:Enable() b:SetEnabled(false) b:SetEnabled(true)
    b:SetLabel("Vender") eq(b.label:GetText(), "Vender", kind .. ": troca o texto")
    b:SetIcon("cart") b:SetIcon(nil)
end
eq(clicks, 4, "clique so com o botao ligado")
local b = Kit.Button(host, "Oi", nil, 24, function() error("tela quebrou") end, { "Título", "linha" })
run(b, "OnEnter") eq(tip[2], "linha", "dica em lista")
b:Click() eq(#T.errors, 1, "erro da tela fica isolado") T.errors, NS.errors = {}, {}
Kit.IconButton(host, "refresh", 22, "Ler de novo", function() clicks = 10 end):Click()
eq(clicks, 10, "botao de icone")
Kit.IconButton(host, 134400, 30)
local link = Kit.Link(host, "Ver mais", function() clicks = 11 end, "abre")
link:Click() eq(clicks, 11, "link") link:Disable()

-------------------------------------------------------------------------------
-- dica por funcao
-------------------------------------------------------------------------------
local owner = CreateFrame("Frame", nil, host)
local n = 1
Kit.Tooltip(owner, "Valor", function() return { "linha " .. n, { "Preço", "3g" } } end)
run(owner, "OnEnter") eq(tip[2], "linha 1", "funcao") eq(tip[3], "Preço=3g", "par")
n = 2 run(owner, "OnEnter") eq(tip[2], "linha 2", "funcao roda a cada vez")
Kit.Tooltip(owner, "Outra") run(owner, "OnEnter") eq(tip[1], "Outra", "chamar de novo troca") eq(#tip, 1, "sem duplicar")

-------------------------------------------------------------------------------
-- abas e grupo
-------------------------------------------------------------------------------
local picked
local tabs = Kit.Tabs(host, { { key = "a", label = "Comprar" }, { key = "b", label = "Pedidos", tip = "x" }, { key = "c", label = "Ajustes" } }, function(k) picked = k end)
eq(tabs:Select("b"), true, "escolhe") eq(picked, "b", "avisa a tela") eq(tabs:Selected(), "b", "Selected")
tabs.tabs.a:Click() eq(tabs:Selected(), "a", "clique escolhe")
tabs:SetEnabled("c", false) eq(tabs:Select("c"), false, "aba desligada") eq(tabs:Selected(), "a", "fica onde estava")
picked = nil tabs:Select("b", true) eq(picked, nil, "silencioso")
tabs:SetBadge("a", 3) eq(tabs.tabs.a.badge:IsShown(), true, "selo aparece")
tabs:SetBadge("a", nil) eq(tabs.tabs.a.badge:IsShown(), false, "selo some")
tabs:SetBadge("zzz", 1) eq(tabs:Select("zzz"), false, "chave errada nao quebra")
-- sem espaco: letra diminui ate o piso e a soma nunca passa da largura
for _, t in ipairs(tabs.order) do rawset(t.label, "GetUnboundedStringWidth", function(s) return #s._text * (s._px or 12) * 0.6 end) end
for _, w in ipairs({ 600, 260, 150 }) do
    tabs:SetSize(w, 28) tabs.Layout()
    ok(tabs.usedWidth <= w, "abas cabem em " .. w)
    ok(tabs.order[1].label._px >= 9, "letra da aba nao passa do piso")
end

local seg = "v"
local sg = Kit.Segmented(host, { { value = "v", label = "Verde" }, { value = "a", label = "Azul" } }, function() return seg end, function(v) seg = v end)
sg.buttons[2]:Click() eq(seg, "a", "grupo grava") eq(sg.buttons[2].on, true, "marca") eq(sg.buttons[1].on, false, "desmarca")
seg = "v" sg:Refresh() eq(sg.buttons[1].on, true, "Refresh le de novo")

-------------------------------------------------------------------------------
-- marcar, barra deslizante, caixa de escrever
-------------------------------------------------------------------------------
local on = false
local ck = Kit.Check(host, "Só com lucro", function() return on end, function(v) on = v end, "dica")
ck:Click() eq(on, true, "marca") eq(ck:GetChecked(), true, "mostra")
on = false ck:Refresh() eq(ck:GetChecked(), false, "Refresh")
ck:SetMaxWidth(80)

local val, sets = 20, 0
local sl = Kit.Slider(host, "Lucro", 0, 100, 5, function() return val end, function(v) val = v sets = sets + 1 end, "%d%%")
eq(sl.value:GetText(), "20%", "mostra o valor") eq(sets, 0, "montar nao grava")
sl.slider:SetValue(42) eq(val, 40, "encaixa no passo") eq(sl.value:GetText(), "40%", "texto acompanha")
sl.slider:SetValue(41) eq(sets, 1, "mesmo passo nao regrava")
val = 999 sl:Refresh() eq(sl:GetValue(), 100, "fora da faixa: vai pro limite") eq(sets, 1, "Refresh nao grava")
local dec = Kit.Slider(host, "Tamanho", 0.6, 1.6, 0.05, function() return val end, function(v) val = v end, function(v) return string.format("%.2f", v) end, { onRelease = true })
val = "intacto" dec.slider:SetValue(1.1499)
eq(val, "intacto", "onRelease: espera soltar") run(dec.slider, "OnMouseUp") near(val, 1.15, 1e-9, "grava ao soltar, sem sobra de conta")

local entered, changed, commit
local eb = Kit.EditBox(host, 120, 24, { money = true, placeholder = "Preço", onEnter = function(t, v) entered = v end,
    onChange = function(t, user) changed = t end, onCommit = function(v) commit = v end })
eq(eb.placeholder:IsShown(), true, "dica no vazio") eq(eb:GetValue(), nil, "vazio = nil")
eb:SetValue(12500) eq(eb:GetText(), "1g 25s", "mostra dinheiro") eq(eb:GetValue(), 12500, "le dinheiro") eq(eb.placeholder:IsShown(), false, "dica some")
eb:SetText("2,5g") eq(changed, "2,5g", "onChange") eq(eb:GetValue(), 25000, "virgula")
run(eb, "OnEnterPressed") eq(entered, 25000, "onEnter") eq(commit, 25000, "onCommit") eq(eb:GetText(), "2g 50s", "arruma o texto")
eb:SetText("abc") eq(eb:GetValue(), nil, "lixo = nil") run(eb, "OnEditFocusLost") eq(eb:GetValue(), 25000, "sair com lixo volta ao ultimo valor")
eb:SetText("") run(eb, "OnEditFocusLost") eq(eb:GetValue(), nil, "da pra limpar")
run(eb, "OnEditFocusGained") run(eb, "OnEscapePressed")
local nb = Kit.EditBox(host, 60, 24, { numeric = true }) nb:SetValue(7) eq(nb:GetValue(), 7, "numero")
local tb = Kit.EditBox(host, 60, 24, { maxLetters = 20 }) tb:SetValue("oi") eq(tb:GetValue(), "oi", "texto")
local mb = Kit.EditBox(host, 200, 80, { multiline = true, placeholder = "Mensagem" })
mb:SetValue("a\nb") eq(mb:GetValue(), "a\nb", "varias linhas") eq(mb:GetText(), "a\nb", "GetText da caixa grande")
run(mb.edit, "OnCursorChanged", 0, -30, 1, 14) run(mb, "OnMouseWheel", -1)

-------------------------------------------------------------------------------
-- lista
-------------------------------------------------------------------------------
local made, drawn, clicked, entered2, left2 = 0, 0, nil, nil, nil
local list = Kit.List(host, {
    width = 400, height = 224, rowHeight = 20,
    columns = { { key = "name", label = "Item", flex = true, sortable = true }, { key = "price", label = "Preço", width = 80, align = "RIGHT", sortable = true, descFirst = true }, { key = "act", label = "", width = 60 } },
    makeRow = function(r) made = made + 1 r.btn = Kit.Button(r, "Ir", 50, 18) r:Place(r.btn, "act") end,
    draw = function(r, it, i) drawn = drawn + 1 r.cells.name:SetText(it.name) r.cells.price:SetText(Kit.Money(it.price)) end,
    onClick = function(it, button) clicked = it.name .. button end,
    onEnter = function(it) entered2 = it end, onLeave = function(it) left2 = it end,
    isSelected = function(it) return it.price == 3 end, empty = "Nada",
})
eq(list:VisibleRows(), 10, "224 de altura, 24 de cabecalho: 10 linhas") eq(made, 0, "sem item nao cria linha")
list:SetItems({}) eq(list.emptyText:IsShown(), true, "vazia mostra o texto") list:SetItems(nil) list:SetEmpty("Outro") eq(list.emptyText:GetText(), "Outro", "SetEmpty")

local big = {}
local lo, hi = math.huge, 0
for i = 1, 5000 do
    big[i] = { name = "Item " .. i, price = (i * 7919) % 5003 }
    lo, hi = math.min(lo, big[i].price), math.max(hi, big[i].price)
end
list:SetItems(big)
eq(made, 10, "5.000 itens: so 10 linhas criadas") eq(drawn, 10, "e so 10 desenhadas") eq(list.bar:IsShown(), true, "barra aparece")
for _ = 1, 50 do run(list, "OnMouseWheel", -1) end
eq(list:GetOffset(), 150, "roda anda 3 linhas") eq(list.rows[1].item, big[151], "linha mostra o item certo")
list:ScrollTo(5000) eq(list:GetOffset(), 4990, "ScrollTo no fim") eq(list.rows[10].item, big[5000], "ultima linha")
run(list, "OnMouseWheel", -1) eq(list:GetOffset(), 4990, "nao passa do fim")
list:ScrollTo(1) eq(list:GetOffset(), 0, "volta ao topo")
list.bar:SetValue(200.4) eq(list:GetOffset(), 200, "arrastar a barra")
eq(#list.rows, 10, "rolar nao cria linha") eq(made, 10, "makeRow uma vez por linha")

list:SetSort("price", false)
eq(list:GetOffset(), 0, "ordenar volta ao topo") eq(list.items[1].price, lo, "crescente") eq(big[1].name, "Item 1", "o array da tela fica intacto")
list.heads.price:Click() eq(list.items[1].price, hi, "clique inverte")
list.heads.name:Click() eq(select(1, list:GetSort()), "name", "troca de coluna") eq(select(2, list:GetSort()), false, "comeca crescente")
list.heads.price:Click() eq(select(2, list:GetSort()), true, "descFirst comeca decrescente")
list.heads.act:Click() eq(select(1, list:GetSort()), "price", "coluna sem ordem nao responde")
list:SetItems({ { name = "b" }, { name = "a", price = 3 }, { name = "c", price = 0 / 0 }, { name = "d", price = 9 } })
eq(list.items[1].name .. list.items[2].name .. list.items[3].name .. list.items[4].name, "dabc", "sem valor vai pro fim, na ordem original")
eq(list.rows[2].mark:IsShown(), true, "linha escolhida marcada") eq(list.rows[5]:IsShown(), false, "linha sobrando some") eq(list.bar:IsShown(), false, "barra some")
list.rows[1]:Click("RightButton") eq(clicked, "dRightButton", "clique entrega item e botao")
run(list.rows[1], "OnEnter") eq(entered2.name, "d", "onEnter")
list:SetItems({ { name = "z", price = 1 } }) eq(left2.name, "d", "o item embaixo do mouse mudou: onLeave do velho") eq(entered2.name, "z", "e onEnter do novo")
run(list.rows[1], "OnLeave") eq(left2.name, "z", "onLeave")

list:SetSize(400, 424) list:SetItems(big) eq(#list.rows, 20, "lista maior: cria as que faltam")
list:SetSize(400, 104) run(list, "OnSizeChanged") eq(list:VisibleRows(), 4, "lista menor") eq(list.rows[5]:IsShown(), false, "esconde o resto")
list:SetSize(400, 10) list:Refresh() eq(list:VisibleRows(), 0, "sem altura nao quebra")
-- larguras: a soma das colunas nunca passa da lista
for _, w in ipairs({ 90, 200, 400, 900 }) do
    list:SetSize(w, 224) list:Refresh()
    local used = 0
    for _, k in ipairs({ "name", "price", "act" }) do used = used + list.rows[1].cells[k]:GetWidth() end
    ok(used + 4 * 8 <= math.max(w, 90) + 1, "colunas cabem em " .. w)
end
local broken = true
local bad = Kit.List(host, { columns = { { key = "a", flex = true } }, draw = function(_, it) if it == 2 and broken then error("linha ruim") end drawn = it end })
bad:SetItems({ 1, 2, 3 }) eq(drawn, 3, "uma linha quebrada nao derruba as outras") eq(#T.errors, 1, "erro registrado") T.errors, NS.errors, broken = {}, {}, false
local asked
local ext = Kit.List(host, { columns = { { key = "a", label = "A", sortable = true, flex = true } }, onSort = function(k, d) asked = k .. tostring(d) end })
ext:SetItems({ { a = 2 }, { a = 1 } }) ext.heads.a:Click() eq(asked, "afalse", "onSort pede pra tela") eq(ext.items[1].a, 2, "e a lista nao mexe na ordem")
eq(ext.rows[1].cells.a:GetText(), "2", "desenho padrao")

-------------------------------------------------------------------------------
-- escolha em lista
-------------------------------------------------------------------------------
local choice = "a"
local options = { { header = true, label = "Tipo" }, { value = "a", label = "Pó" }, { value = "b", label = "Essência", tip = "x" }, { value = "c", label = "Fora", disabled = true } }
local dd = Kit.Dropdown(host, 140, function() return options end, function() return choice end, function(v) choice = v end, "dica")
eq(dd.label:GetText(), "Pó", "mostra o atual")
dd:Click() eq(dd:IsOpen(), true, "abre")
local pop = EncantadorKitPopup
eq(#pop.list.items, 4, "opcoes no popup")
pop.list.rows[4]:Click() eq(dd:IsOpen(), true, "opcao desligada nao escolhe") pop.list.rows[1]:Click() eq(choice, "a", "titulo nao escolhe")
pop.list.rows[3]:Click() eq(choice, "b", "escolhe") eq(dd:IsOpen(), false, "e fecha") eq(dd.label:GetText(), "Essência", "mostra a nova")
dd:Click() dd:Click() eq(dd:IsOpen(), false, "segundo clique fecha")
dd:Click() T.fire("GLOBAL_MOUSE_DOWN", "LeftButton") eq(dd:IsOpen(), false, "clique fora fecha")
dd:Click() rawset(pop, "IsMouseOver", function() return true end) T.fire("GLOBAL_MOUSE_DOWN", "LeftButton") eq(dd:IsOpen(), true, "clique dentro nao fecha") rawset(pop, "IsMouseOver", nil)
run(pop, "OnKeyDown", "A") T.advance(0.1) eq(dd:IsOpen(), true, "outra tecla nao fecha")
run(pop, "OnKeyDown", "ESCAPE") T.advance(0.1) eq(dd:IsOpen(), false, "Esc fecha")
dd:Click() dd:Hide() eq(pop:IsShown(), false, "sumiu o dono, fecha junto") dd:Show()
-- em combate o jogo proibe devolver a tecla: o popup nao pode ouvir o teclado
local keys, touched = nil, 0
rawset(pop, "EnableKeyboard", function(_, v) keys = v end)
rawset(pop, "SetPropagateKeyboardInput", function() touched = touched + 1 end)
T.combat = true dd:Click() eq(keys, false, "em combate nao prende o teclado") eq(touched, 0, "nem chama a funcao proibida") dd:Click()
T.combat = false dd:Click() eq(keys, true, "fora de combate ouve o Esc")
T.combat = true T.fire("PLAYER_REGEN_DISABLED") eq(keys, false, "entrou em combate: solta o teclado") T.combat = false dd:Click()
choice = "zzz" dd:Refresh() eq(dd.label:GetText(), "Escolher...", "valor fora da lista")
local other = Kit.Dropdown(host, 100, options, function() return "a" end, function() end)
dd:Click() other:Click() eq(dd:IsOpen(), false, "um popup por vez") eq(other:IsOpen(), true, "o segundo abre") Kit.CloseMenus()

-------------------------------------------------------------------------------
-- secao, pilha, fila, etiqueta, rolagem, vazio, barra
-------------------------------------------------------------------------------
local sec = Kit.Section(host, "Regras", 200, 100)
sec.note:SetText("3 itens") sec:SetTitle("Outra") sec:SetTitle(nil) ok(sec.body, "secao")
local st = Kit.Stack(host, 10)
local s1, s2, s3 = CreateFrame("Frame", nil, host), CreateFrame("Frame", nil, host), CreateFrame("Frame", nil, host)
for _, s in ipairs({ s1, s2, s3 }) do s:SetSize(50, 20) st:Add(s) end
eq(st.height, 80, "pilha soma alturas e vaos") s2:Hide() eq(st:Layout(), 50, "escondido nao deixa buraco")
local fl = Kit.Flow(host, 110, 10)
for _ = 1, 3 do local x = CreateFrame("Frame", nil, fl) x:SetSize(50, 20) fl:Add(x) end
eq(fl:GetHeight(), 50, "fila desce o que nao cabe")
Kit.Tag(host):Set("Lucro", "green") ok(Kit.Rule(host), "fio")
local sc = Kit.Scroll(host, 200, 100) sc:SetContentHeight(300)
local reach = sc.view:GetHeight()
sc:ScrollTo(9999) eq(sc:GetScroll(), 300 - reach, "rolagem para no fim") run(sc, "OnMouseWheel", 1) ok(sc:GetScroll() < 300 - reach, "roda sobe")
local went = 0
local em = Kit.Empty(host, "Nada aqui", "Ler agora", function() went = 1 end) em.button:Click() eq(went, 1, "botao do vazio") em:SetText("Outro")
local bar = Kit.Bar(host, 100, 14)
bar:Set(0.5, "5 de 10") eq(bar.bar:GetValue(), 0.5, "barra") bar:Set(7) eq(bar.fraction, 1, "teto") bar:Set(0 / 0) eq(bar.fraction, 0, "NaN vira 0") bar:Set(nil) eq(bar.fraction, 0, "nil vira 0")

-------------------------------------------------------------------------------
-- icone de item
-------------------------------------------------------------------------------
local l1 = T.item(8183, { name = "Precision Bow", quality = 3, icon = 111 })
local ic = Kit.ItemIcon(host, 24)
ic:SetItem(l1, 5) eq(ic.count:GetText(), "5", "quantidade") eq(ic.link, l1, "link")
run(ic, "OnEnter") eq(tip[1], l1, "dica do item")
local chat, dressed, plain
ChatEdit_InsertLink = function(l) chat = l end DressUpItemLink = function(l) dressed = l end ic.onClick = function(_, b2) plain = b2 end
T.shift = true ic:Click() T.shift = false eq(chat, l1, "Shift: link no chat")
T.ctrl = true ic:Click() T.ctrl = false eq(dressed, l1, "Ctrl: provador") ic:Click() eq(plain, "LeftButton", "clique simples")
T.item(700, { name = "Tarde", unloaded = true, icon = 222 }) T.item(701, { name = "Outro", icon = 333 })
ic:SetItem(700) ic:SetItem(701) T.items[700].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", 700, true)
eq(ic.link, T.items[701].link, "item que chegou tarde nao troca o icone de outro") ic:SetItem(nil) eq(ic.link, nil, "limpa")
rawset(GameTooltip, "SetHyperlink", function() error("link invalido") end) ic:SetItem(701) run(ic, "OnEnter")

-------------------------------------------------------------------------------
-- avisos e dinheiro
-------------------------------------------------------------------------------
for i = 1, 5 do Kit.Toast("aviso " .. i, i == 1 and "error" or "ok") end
eq(#Kit.toasts, 3, "no maximo 3 avisos") eq(Kit.toasts[3].message, "aviso 5", "o novo sempre aparece")
Kit.Toast("aviso 5", "warn") eq(#Kit.toasts, 3, "repetido so renova") Kit.Toast("") Kit.Toast(nil)
T.advance(3.5) eq(#Kit.toasts, 3, "ainda na tela") T.advance(1) eq(#Kit.toasts, 0, "somem em 4 s")

local function plainText(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
eq(plainText(Kit.Money(123456)), "12g 34s", "dinheiro") eq(Kit.Money(nil), "?", "sem dado")
eq(plainText(Kit.Signed(5000)), "+50s", "lucro") ok(Kit.Signed(5000):find(Kit.Hex("green"), 1, true), "verde")
eq(plainText(Kit.Signed(-5000)), "-50s", "perda") ok(Kit.Signed(-1):find(Kit.Hex("red"), 1, true), "vermelho") eq(Kit.Signed(nil), "?", "sem dado")

-------------------------------------------------------------------------------
-- tema, idioma e tamanho da letra com tudo criado
-------------------------------------------------------------------------------
local signal
NS.Listen("TEMA", function(_, k) signal = k end)
win:Open() refreshed = 0
fs:SetText("Olá")
eq(Kit.SetTheme("noite"), true, "noite") eq(signal, "noite", "sinal TEMA") eq(NS.DB().ui.theme, "noite", "tema salvo")
near(fs._color[1], C.text[1], 0.001, "texto repintado") eq(fill._solid[1], C.card[1], "Fill repintado") eq(refreshed, 1, "janela aberta se atualiza")
NS.RunSlash("lang en") eq(fs:GetText(), "Hello", "idioma ao vivo") eq(dd.label:GetText(), "Choose...", "pecas do kit em ingles") eq(refreshed, 2, "atualiza no idioma")
NS.RunSlash("lang pt") eq(fs:GetText(), "Olá", "volta ao portugues")
local px = fs._px
Kit.SetFontScale(1.5) eq(fs._px, 18, "letra maior") eq(refreshed, 4, "atualiza na letra") Kit.SetFontScale(1) eq(fs._px, px, "letra volta")
NS.DB().ui.theme = "livro" NS.Emit("OPCAO", "ui", "theme") eq(Kit.Theme(), "livro", "opcao trocada pela tela vale na hora")

-------------------------------------------------------------------------------
-- conferencia de layout
-------------------------------------------------------------------------------
eq(#Kit.CheckLayout(nil), 0, "sem quadro")
local fr = CreateFrame("Frame", nil, UIParent) fr:SetSize(100, 50)
local function fake(text, l, r, t, b, natural)
    local o = T.mock() o:SetText(text)
    for k, v in pairs({ GetObjectType = "FontString", GetLeft = l, GetRight = r, GetTop = t, GetBottom = b, GetStringWidth = r - l, GetWidth = r - l, GetUnboundedStringWidth = natural or r - l, GetJustifyH = "LEFT" }) do rawset(o, k, function() return v end) end
    return o
end
local regions = { fake("certo", 0, 40, 50, 40) }
rawset(fr, "GetRegions", function() return unpack(regions) end)
eq(#Kit.CheckLayout(fr), 0, "tela certa: nenhum problema")
regions[2] = fake("cortado", 0, 40, 30, 20, 90) eq(#Kit.CheckLayout(fr), 1, "acha texto cortado")
regions[2] = fake("vaza", 60, 140, 30, 20) eq(#Kit.CheckLayout(fr), 1, "acha texto fora do quadro")
regions[2] = fake("em cima", 10, 50, 48, 42) eq(#Kit.CheckLayout(fr), 1, "acha texto por cima de texto")
NS.RunSlash("layout")

-------------------------------------------------------------------------------
-- sem os arquivos de arte: cor chapada no lugar, nada quebra
-------------------------------------------------------------------------------
noArt = true
local bare = Kit.Window("SemArte", "Sem arte", 500, 300)
local plate = Kit.Button(bare.body, "Comprar", 90, 24, nil, nil, "primary")
bare:Open() Kit.SetTheme("noite") Kit.SetTheme("livro") Kit.IconButton(bare.body, "gear", 22) Kit.Panel(bare.body, 200, 200)
local solid = 0
for _, f in ipairs(T.frames) do if rawget(f, "_flat") then solid = solid + 1 ok(rawget(f, "_solid"), "textura que faltou tem cor") end end
ok(solid > 20, "moldura e botoes viraram cor chapada")
noArt = false

-------------------------------------------------------------------------------
-- temas do jogador (Kit.AddTheme): cor torta nao quebra, par ilegivel e corrigido
-------------------------------------------------------------------------------
eq(Kit.AddTheme("livro", {}), false, "tema de fabrica nao muda") eq(Kit.AddTheme("", {}), false, "sem nome") eq(Kit.AddTheme(nil, {}), false, "nome nil") eq(Kit.AddTheme("x", "lixo"), false, "palette torta")
local INK = { "text", "dim", "gold", "accent", "green", "red", "amber", "grey", "blue" }
local function has(list, k) for _, v in ipairs(list) do if v == k then return true end end return false end
Kit.SetTheme("livro")
local good, fixed = Kit.AddTheme("igual", {})
eq(good, true, "palette vazia vale") eq(#fixed, 0, "copia do tema em uso: nada a corrigir")
local function reads(name)
    Kit.SetTheme(name)
    for _, back in ipairs({ "bg", "card" }) do
        for _, k in ipairs(INK) do ok(contrast(C[k], C[back]) >= 4.5, name .. ": " .. k .. " sobre " .. back) end
        for q = 0, 6 do ok(contrast(hex(Kit.QualityHex(q)), C[back]) >= 4.5, name .. ": qualidade " .. q .. " sobre " .. back) end
        for code in Kit.Money(123456):gmatch("|c%x%x%x%x%x%x%x%x") do ok(contrast(hex(code), C[back]) >= 4.5, name .. ": moeda sobre " .. back) end
    end
    for _, k in ipairs({ "btnText", "btnGold" }) do ok(contrast(C[k], C.primary) >= 4.5, name .. ": " .. k .. " no vinho") end
end
local mine = { text = { 0.8, 0.75, 0.6 }, primary = { 1, 0.9, 0.2 }, red = "lixo", blue = { 0 / 0, 0, 0 }, dim = { 5, -3, 0 } }
good, fixed = Kit.AddTheme("claro", mine)
ok(good and has(fixed, "text") and has(fixed, "primary") and has(fixed, "dim"), "diz o que corrigiu") ok(not has(fixed, "red") and not has(fixed, "blue"), "cor torta vira a da base")
eq(mine.text[1], 0.8, "a escolha do jogador fica como ele fez") eq(mine.base, "livro", "e a base fica anotada")
reads("claro")
-- qualquer fundo, ate cinza do meio e cartao do lado oposto
for i, bg in ipairs({ { 0, 0, 0 }, { 1, 1, 1 }, { 0.46, 0.46, 0.46 }, { 0.5, 0.5, 0.5 }, { 0.1, 0.12, 0.3 }, { 0.9, 0.2, 0.1 }, { 0.2, 0.7, 0.2 } }) do
    Kit.AddTheme("fundo" .. i, { bg = bg, card = { 1 - bg[1], 1 - bg[2], 1 - bg[3] }, base = i % 2 == 0 and "noite" or "livro" })
    reads("fundo" .. i)
end
eq(Kit.AddTheme("fundo1", { bg = { 0, 0, 0.1 } }), true, "registrar de novo troca")
local n0 = #Kit.Themes() Kit.AddTheme("fundo1", {}) eq(#Kit.Themes(), n0, "sem repetir na lista")
signal = nil Kit.SetTheme("fundo2") Kit.AddTheme("fundo2", { text = { 1, 0, 0 } }) eq(signal, "fundo2", "tema em uso repinta na hora") near(fs._color[1], C.text[1], 0.001, "e o texto acompanha")
eq(Kit.SetTheme("livro"), true, "volta") near(contrast(C.text, C.bg), contrast({ 0.13, 0.07, 0.03 }, { 0.89, 0.80, 0.63 }), 0.001, "livro intacto")

-- o kit repassa opts.resizable (a peca mora no KitExtra)
local passed
Kit.Resizable = function(...) passed = { ... } end
local rw = Kit.Window("Estica", "x", 500, 400, { resizable = { 300, 200, 900, 800 } })
eq(passed[1], rw, "janela") eq(passed[2], "EncantadorEstica", "chave") eq(passed[6], 800, "limites") Kit.Resizable = nil

-------------------------------------------------------------------------------
-- opacidade da pagina: so a pagina, nunca letra nem moldura
-------------------------------------------------------------------------------
local function layers(f)                         -- alfa das texturas da pagina e da cor de base
    local pages, solid = {}, {}
    for _, t in ipairs(T.frames) do
        if rawget(t, "_parent") == f and type(rawget(t, "_tex")) == "string" and t._tex:find("Art\\Page", 1, true) then pages[#pages + 1] = t end
    end
    return pages
end
local ow = Kit.Window("Opaca", "x", 500, 400)
local pageA = {}
for _, t in ipairs(layers(ow)) do rawset(t, "SetAlpha", function(s, a) pageA[s] = a end) end
eq(#layers(ow), 9, "nove pecas de pagina")
local windowAlpha = 0 rawset(ow, "SetAlpha", function() windowAlpha = windowAlpha + 1 end)
eq(ow:SetPageAlpha(0.7), 0.7, "aplica") local count = 0 for _, a in pairs(pageA) do eq(a, 0.7, "peca da pagina") count = count + 1 end eq(count, 9, "todas") eq(windowAlpha, 0, "a janela (letra, moldura) nao muda")
eq(ow:SetPageAlpha(0.1), 0.5, "piso 0,5") eq(ow:SetPageAlpha(7), 1, "teto 1") eq(ow:SetPageAlpha(0 / 0), 1, "NaN") eq(ow:SetPageAlpha("x"), 1, "lixo")
NS.DB().ui.opacity = 0.6 NS.Emit("OPCAO", "ui", "opacity") eq(ow:GetPageAlpha(), 0.6, "segue ui.opacity") eq(panel:GetPageAlpha(), 1, "painel embutido nao segue")
ow:SetPageAlpha(0.9) NS.Emit("OPCAO", "ui", "opacity") eq(ow:GetPageAlpha(), 0.9, "valor da tela manda") ow:SetPageAlpha(nil) eq(ow:GetPageAlpha(), 0.6, "nil volta a seguir")
Kit.SetTheme("noite") for _, a in pairs(pageA) do eq(a, 0.6, "tema novo mantem") end Kit.SetTheme("livro")
eq(Kit.Window("Opaca2", "x", 500, 400):GetPageAlpha(), 0.6, "janela nova ja nasce assim")
for _, lixo in ipairs({ "x", {}, 0 / 0, -5 }) do NS.DB().ui.opacity = lixo NS.Emit("OPCAO", "ui", "opacity") ok(ow:GetPageAlpha() >= 0.5 and ow:GetPageAlpha() <= 1, "opacidade salva torta") end
NS.DB().ui.opacity = nil NS.Emit("OPCAO", "ui", "opacity")

-------------------------------------------------------------------------------
-- lista com altura variavel
-------------------------------------------------------------------------------
local asked2, widths = 0, {}
local cards = {} for i = 1, 40 do cards[i] = { n = i, h = 30 + (i % 4) * 25 } end      -- 55, 80, 105, 30...
local drew, vmade, rowAt = {}, 0, {}
local vl = Kit.List(host, { width = 300, height = 224, columns = { { key = "n", label = "N", flex = true, top = 6 }, { key = "m", width = 80, wrap = true, top = 20 } },
    rowHeight = function(it, w) asked2 = asked2 + 1 widths[w] = true if it.h == "erro" then error("altura") end return it.h end,
    makeRow = function(r) vmade = vmade + 1 rawset(r, "SetPoint", function(row, _, _, y) rowAt[row] = y end) r.b = Kit.Button(r, "x", 20, 18) r:Place(r.b, "m", "RIGHT", 0, 4) end,
    draw = function(r, it) drew[#drew + 1] = it.n r.cells.n:SetText(it.n) end })
vl:SetItems(cards)
local sum = 0 for _, c in ipairs(cards) do sum = sum + c.h end
eq(vl:VisibleRows(), 3, "55 + 80 + 105: tres linhas em 200 px") eq(vmade, 3, "so as que aparecem") eq(vl.rows[2]:GetHeight(), 80, "altura do item") eq(vl.bar:IsShown(), true, "barra")
ok(widths[300] and widths[288], "mede com a barra descontada") eq(vl.rows[1].item, cards[1], "primeira") eq(vl:ColumnWidth("m"), 80, "largura da coluna")
asked2 = 0 run(vl, "OnMouseWheel", -1)
eq(asked2, 0, "rolar nao mede de novo") eq(vl.rows[1].item, cards[2], "60 px: a primeira (55) saiu") eq(rowAt[vl.rows[1]], 5, "e a segunda esta 5 px cortada em cima") eq(vl:GetOffset(), 1, "GetOffset")
-- em qualquer rolagem: linhas coladas, na ordem, cobrindo a vista, sem repetir item
for step = 0, 200 do
    vl.bar:SetValue(step * 14)
    local y, want = rowAt[vl.rows[1]], vl:GetOffset() + 1
    for k = 1, vl:VisibleRows() do
        local r = vl.rows[k]
        if r.item ~= cards[want + k - 1] or rowAt[r] ~= y then error("linha " .. k .. " errada na rolagem " .. step) end
        y = y - r:GetHeight()
    end
    if y > -200 and vl:GetOffset() + vl:VisibleRows() < 40 then error("buraco embaixo na rolagem " .. step) end
end
ok(vmade <= 8, "reaproveita as linhas (" .. vmade .. ")")
vl:ScrollTo(40) eq(vl.rows[vl:VisibleRows()].item, cards[40], "ScrollTo no fim") eq(rowAt[vl.rows[vl:VisibleRows()]] - cards[40].h, -200, "inteira, encostada embaixo")
vl:ScrollTo(1) eq(vl:GetOffset(), 0, "volta") vl:ScrollTo(20) local seen20 for k = 1, vl:VisibleRows() do seen20 = seen20 or vl.rows[k].item == cards[20] end ok(seen20, "ScrollTo no meio mostra o item")
vl:SetItems({ { n = 1, h = 900 }, { n = 2, h = 30 } }) eq(vl:VisibleRows(), 2, "encurtou: a rolagem se contem no fim novo") vl:ScrollTo(1) eq(vl:VisibleRows(), 1, "item mais alto que a lista aparece") vl:ScrollTo(2) eq(vl.rows[vl:VisibleRows()].item.n, 2, "e da pra passar dele") vl:ScrollTo(1) eq(vl:GetOffset(), 0, "comeco dele")
vl:SetItems({ { n = 1, h = "erro" } }) eq(vl.rows[1]:GetHeight(), 24, "altura quebrada: padrao") eq(#T.errors, 1, "erro registrado") T.errors, NS.errors = {}, {}
vl:SetItems({ { n = 1, h = 0 / 0 }, { n = 2, h = -5 }, { n = 3, h = "x" }, { n = 4, h = 1 / 0 }, { n = 5 } }) eq(vl:VisibleRows(), 5, "alturas tortas") eq(vl.rows[2]:GetHeight(), 12, "minimo") eq(vl.bar:IsShown(), false, "cabe: sem barra") eq(vl.innerWidth, 300, "largura inteira")
vl:SetItems({}) eq(vl.emptyText:IsShown(), true, "vazia") run(vl, "OnMouseWheel", -1)
vl:SetItems(cards) cards[1].h = 150 vl:Refresh() eq(vl.rows[1]:GetHeight(), 150, "Refresh mede de novo") cards[1].h = 55
vl:SetSort("n", true) eq(vl.rows[1].item, cards[40], "ordena") eq(vl:GetOffset(), 0, "do topo")
local many = {} for i = 1, 5000 do many[i] = { n = i, h = 20 + i % 30 } end
vl:SetSort(nil) vl:SetItems(many) vl:ScrollTo(5000) eq(vl.rows[vl:VisibleRows()].item, many[5000], "5.000 itens") ok(#vl.rows < 14, "poucas linhas (" .. #vl.rows .. ")")
Kit.SetFontScale(1.6) Kit.SetTheme("noite") NS.RunSlash("lang en") NS.RunSlash("lang pt") Kit.SetTheme("livro") Kit.SetFontScale(1) eq(vl.rows[vl:VisibleRows()].item ~= nil, true, "letra, tema e idioma")
eq(Kit.TextHeight("", 12, 100), 0, "sem texto, sem altura") eq(Kit.TextHeight(nil), 0, "nil") eq(Kit.TextHeight(T.SECRET, 12, 100), 0, "secreto") ok(Kit.TextHeight("oi", 12, 100) > 0, "mede")

-------------------------------------------------------------------------------
-- cadeado, linhas do cabecalho, posicao torta, /enc layout
-------------------------------------------------------------------------------
local lw = Kit.Window("Presa", "x", 500, 400) local went2 = 0 rawset(lw, "StartMoving", function() went2 = went2 + 1 end)
NS.DB().ui.locked = true run(lw.drag, "OnDragStart") run(lw.drag, "OnDragStop") eq(went2, 0, "cadeado: nao anda") NS.DB().ui.locked = nil run(lw.drag, "OnDragStart") run(lw.drag, "OnDragStop") eq(went2, 1, "sem cadeado anda")
local where rawset(lw, "SetPoint", function(_, p, _, rp, x, y) where = { p, rp, x, y } end)
for i, junk in ipairs({ "x", 5, {}, { p = "TOP" }, { p = {}, rp = "TOP", x = 1, y = 1 }, { p = "TOP", rp = "TOP", x = 0 / 0, y = 1 }, { p = "TOP", rp = "TOP", x = 1 / 0, y = 1 }, { p = "TOP", rp = "LADO", x = 1, y = 1 } }) do
    NS.DB().ui.pos.EncantadorPresa = junk lw:RestorePosition() eq(where[1], "CENTER", "posicao torta " .. i) eq(where[3], 0, "no centro " .. i)
end
local hw = Kit.Window("Cab", "x", 700, 500, { headerRows = 1 })
eq(hw.headerRows, 1, "opts.headerRows") ok(hw.header2 and hw.header2.rows[1], "linha") eq(hw.header2:IsShown(), true, "a vista") local h1 = hw.bodyHeight
hw:SetHeaderRows(2) eq(#hw.header2.rows, 2, "duas") eq(hw.bodyHeight, h1 - 28, "o corpo desce junto") hw:SetHeaderRows(1) eq(hw.header2.rows[2]:IsShown(), false, "sobrou, some")
hw:SetHeaderRows(0) eq(hw.header2:IsShown(), false, "nenhuma") eq(hw.headHeight, 40, "so a faixa") hw:SetHeaderRows("lixo") hw:SetHeaderRows(99) eq(hw.headerRows, 3, "no maximo 3")
local out = {} NS.Sink = function(l) out[#out + 1] = l return true end
local printed = #T.printed win:Open() rawset(win, "GetRegions", function() return fake("cortado", 0, 40, 30, 20, 90) end) NS.RunSlash("layout") NS.Sink = nil rawset(win, "GetRegions", nil)
ok(#out >= 2 and out[1]:find("cortado", 1, true), "/enc layout sai por NS.Write") eq(#T.printed, printed, "e nao pelo print")

-------------------------------------------------------------------------------
-- defeitos achados pelas telas
-------------------------------------------------------------------------------
do
    -- letra que mede de verdade: largura = letras x tamanho x 0,6; cabe ou nao na largura do quadro
    local function real(fs, owner, margin)
        rawset(fs, "GetUnboundedStringWidth", function(s) return #s._text * (s._px or 12) * 0.6 end)
        if owner then rawset(fs, "GetWidth", function() return owner:GetWidth() - margin end) end
        return fs
    end
    local broken = {}                            -- junta todos: um defeito nao esconde o outro
    local function check(v, m) if not v then broken[#broken + 1] = m end T.passed = T.passed + 1 end

    -- 1. botao de largura automatica: texto comprido depois de um curto
    local fresh = Kit.Button(host, "x", nil, 24) real(fresh.label, fresh, 26) fresh:SetLabel("Desencantar tudo agora")
    local reused = Kit.Button(host, "x", nil, 24) real(reused.label, reused, 26)
    reused:SetLabel("Ok") reused:SetLabel("Desencantar tudo agora")
    local full = math.ceil(22 * 12 * 0.6) + 2 * Kit.PlatePad(9999, 24) + 2      -- texto + as duas pontas
    check(reused:GetWidth() == full, "1: largura " .. reused:GetWidth() .. ", devia ser " .. full)
    check(fresh:GetWidth() == full, "1: botao novo") check(reused.label._px == 12, "1: letra inteira, veio " .. tostring(reused.label._px))
    reused:SetLabel("Ok") check(reused:GetWidth() == math.max(48, math.ceil(2 * 12 * 0.6) + 2 * Kit.PlatePad(9999, 24) + 2), "1: encolhe de volta")

    -- a letra nunca fica mais alta que o botao, e a largura e medida com ela
    local low = Kit.Button(host, "x", nil, 20) real(low.label, low, 26) low:SetLabel("Por tudo")
    Kit.SetFontScale(1.6) check(low.label._px == 16, "1: letra 160% em botao de 20 px: " .. low.label._px) check(low:GetWidth() == math.ceil(8 * 16 * 0.6) + 2 * Kit.PlatePad(9999, 20) + 2, "1: largura com ela") check(reused.label._px == 19, "1: em botao de 24 px, inteira")
    Kit.SetFontScale(1) check(low.label._px == 12, "1: volta")

    -- 2. fila e pilha: na troca de letra e de idioma, com o tamanho final dos botoes
    local col = CreateFrame("Frame", nil, host) col:SetSize(400, 300)
    local stack = Kit.Stack(col, 5)
    local flow = Kit.Flow(col, 400, 10) stack:Add(flow)
    local under = CreateFrame("Frame", nil, col) under:SetSize(50, 20) stack:Add(under)
    local at = {}
    local function spyAt(w) rawset(w, "SetPoint", function(s, _, _, _, x, y) at[s] = { x, y } end) end
    NS.Locale.Add("Ir", "Go to the next one")
    local b1, b2 = Kit.Button(flow, "Ir", nil, 24), Kit.Button(flow, "Comprar tudo", nil, 24)
    for _, w in ipairs({ b1, b2 }) do real(w.label, w, 26) w:SetLabel(w:GetLabel()) spyAt(w) flow:Add(w) end
    spyAt(under) stack:Layout()
    local function apart(when)
        check(at[b2][1] == b1:GetWidth() + 10 or at[b2][2] < 0, "2: botoes encavalados " .. when)
        check(at[under][2] == -(flow:GetHeight() + 5), "2: pilha com a altura velha da fila " .. when)
    end
    apart("no comeco") Kit.SetFontScale(1.6) apart("com letra 160%")
    flow:SetSize(220, 24) flow:Layout() stack:Layout() apart("estreita") Kit.SetFontScale(1) apart("com letra 100%")
    NS.RunSlash("lang en") apart("em ingles") NS.RunSlash("lang pt") apart("em portugues")
    -- a tela troca o texto do botao no proprio Refresh (roda na troca de tema)
    flow:SetSize(400, 24) local pan = Kit.Panel(host, 300, 200) pan:OnShowRefresh(function() b1:SetLabel("Texto bem mais comprido") end)
    Kit.SetTheme("noite") apart("depois do tema") Kit.SetTheme("livro") b1:SetLabel("Ir") flow:Layout() stack:Layout()

    -- 3. link acompanha a letra
    local ln = Kit.Link(host, "Ver mais") check(ln:GetHeight() == 18, "3: 100% continua 18")
    Kit.SetFontScale(1.6) check(ln:GetHeight() >= 19 * 1.2, "3: baixo demais a 160%: " .. ln:GetHeight()) Kit.SetFontScale(1) check(ln:GetHeight() == 18, "3: volta")

    -- 4. Fit num texto da linha nao apaga a dica da linha
    local shown, who = false, nil
    local keep = { rawget(GameTooltip, "SetOwner") }
    rawset(GameTooltip, "SetOwner", function(_, o) tip = { owner = o } shown, who = false, o end)
    rawset(GameTooltip, "Show", function() shown = true end) rawset(GameTooltip, "Hide", function() shown = false end)
    rawset(GameTooltip, "IsShown", function() return shown end) rawset(GameTooltip, "GetOwner", function() return who end)
    local quiet = false
    local function rowList(onEnter)
        local l = Kit.List(host, { columns = { { key = "a", flex = true } }, onEnter = onEnter,
            makeRow = function(r) r.x = real(Kit.Text(r, 12)) r.x:SetText("texto comprido que nao cabe") r.x:Fit(60) end, draw = function() end })
        l:SetItems({ { a = 1 } }) return l.rows[1]
    end
    local function own(_, r) if quiet then return end GameTooltip:SetOwner(r) GameTooltip:SetText("dica da linha") GameTooltip:Show() end
    local row = rowList(own) run(row, "OnEnter") check(shown and tip[1] == "dica da linha" and #tip == 1, "4: texto cortado apagou a dica da linha: " .. tostring(tip[1]))
    run(row, "OnLeave") row.x:SetText("ok") run(row, "OnEnter") check(shown and tip[1] == "dica da linha", "4: texto que cabe escondeu a dica da linha")
    run(row, "OnLeave") check(not shown, "4: sair fecha") quiet = true row.x:SetText("texto comprido que nao cabe") run(row, "OnEnter") check(shown and tip[1] == "texto comprido que nao cabe", "4: linha sem dica para este item mostra o cortado") run(row, "OnLeave") quiet = false
    local plain = rowList(nil) run(plain, "OnEnter") check(shown and tip[1] == "texto comprido que nao cabe", "4: linha sem dica mostra o cortado") run(plain, "OnLeave")
    -- o mesmo num botao comum com dica propria posta pela tela
    local bt = CreateFrame("Button", nil, host) bt:SetScript("OnEnter", function(s) own(nil, s) end) local bx = real(Kit.Text(bt, 12)) bx:SetText("curto") bx:Fit(200)
    run(bt, "OnEnter") check(shown and tip[1] == "dica da linha", "4: botao com dica propria e texto que cabe")
    for _, k in ipairs({ "Show", "Hide", "IsShown", "GetOwner" }) do rawset(GameTooltip, k, nil) end
    if #broken > 0 then error(table.concat(broken, "\n"), 0) end
end

T.noErrors("nenhum erro no caminho todo")

-- escolha salva de um tema que so sera registrado depois: nao se perde
do
    local T3 = dofile(base .. "tests/mock.lua")
    EncantadorDB = { ui = { theme = "custom" } }
    local NS3 = T3.load(base, { "Core.lua", "UI/Kit.lua" })
    eq(NS3.Kit.Theme(), "livro", "mostra o padrao enquanto espera") eq(NS3.DB().ui.theme, "custom", "sem apagar a escolha")
    NS3.Kit.AddTheme("custom", { base = "noite" }) eq(NS3.Kit.Theme(), "custom", "registrou, vale")
    EncantadorDB = nil
    T3.noErrors("tema registrado depois")
end

-- cliente sem o evento de clique global: a folha invisivel fecha o popup
do
    local T2 = dofile(base .. "tests/mock.lua")
    T2.badEvents = { GLOBAL_MOUSE_DOWN = true }
    local NS2 = T2.load(base, { "Core.lua", "UI/Kit.lua" })
    local d2 = NS2.Kit.Dropdown(CreateFrame("Frame"), 100, options, function() return "a" end, function() end)
    d2:Click() eq(d2:IsOpen(), true, "abre sem o evento")
    ok(EncantadorKitPopup.catcher:IsShown(), "folha ligada")
    run(EncantadorKitPopup.catcher, "OnMouseDown") eq(d2:IsOpen(), false, "clique fora fecha")
    eq(EncantadorKitPopup.catcher:IsShown(), false, "folha some junto")
    T2.noErrors("sem GLOBAL_MOUSE_DOWN")
end

do  -- tipo de letra: troca na hora, titulo fica, chave errada volta a do jogo
    local used = {}
    local fs = NS.Kit.Text(UIParent, 12) local old = fs.SetFont
    fs.SetFont = function(self, face, px) used[#used + 1] = face return true end
    NS.Kit.SetFace("limpa") T.advance(0.2) eq(used[#used], "Fonts\\ARIALN.TTF", "letra limpa")
    NS.Kit.SetFace("xyz") T.advance(0.2) eq(NS.DB().ui.font, "jogo", "chave errada") ok(used[#used] ~= "Fonts\\ARIALN.TTF", "volta a do jogo") fs.SetFont = old
end
T.done("kit")
