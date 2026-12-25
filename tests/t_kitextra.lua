-- Pecas extras (UI/KitExtra.lua): Ask, Menu, CopyBox, KeyBox, Chips, Suggest,
-- Swatch, Splitter, Resizable, Minimize, ProxyEscape, Queue, ResetAll, Groups.
local base = (arg and arg[1]) or "./"

-- jogo falso do que o mock nao tem
local binds, savedSet, refuse, padOn = {}, nil, nil, false
local cursor = 0
local tip = {}
local function fakeGame(T)
    binds, savedSet, refuse, padOn, cursor = {}, nil, nil, false, 0
    function GetBindingKey(name)
        local out = {}
        for k, v in pairs(binds) do if v == name then out[#out + 1] = k end end
        table.sort(out)
        return unpack(out)
    end
    function GetBindingAction(key) return binds[key] or "" end
    function GetBindingName(action) return action == "JUMP" and "Pular" or action end
    function GetBindingText(key) return key end
    function SetBinding(key, name) if name and key == refuse then return false end binds[key] = name return true end
    function SaveBindings(set) savedSet = set end
    function GetCurrentBindingSet() return 1 end
    function GetCursorPosition() return cursor, 0 end
    C_GamePad = { IsEnabled = function() return padOn end }
    MenuUtil = nil
    ColorPickerFrame = nil
    UIParent:SetSize(1600, 900)
    rawset(GameTooltip, "SetOwner", function(_, o) tip = { owner = o } end)
    rawset(GameTooltip, "SetText", function(_, t) tip[#tip + 1] = t end)
    rawset(GameTooltip, "AddLine", function(_, t) tip[#tip + 1] = t end)
end
local T = dofile(base .. "tests/mock.lua")
fakeGame(T)
local eq, ok = T.eq, T.ok
local before = {}
local NS = {}
-- carrega em duas etapas pra provar que nada do Kit e redefinido
for _, f in ipairs({ "Core.lua", "UI/Kit.lua" }) do assert(loadfile(base .. f))("Encantador", NS) end
for k, v in pairs(NS.Kit) do before[k] = v end
assert(loadfile(base .. "UI/KitExtra.lua"))("Encantador", NS)
local Kit = NS.Kit
for k, v in pairs(before) do eq(Kit[k], v, "KitExtra nao redefine " .. k) end
for _, k in ipairs({ "Ask", "Menu", "CopyBox", "KeyBox", "Chips", "Suggest", "Swatch", "Splitter", "Resizable", "Minimize", "ProxyEscape", "Queue", "ResetAll", "Groups", "Float", "Away" }) do
    eq(type(Kit[k]), "function", "existe Kit." .. k)
end
T.fire("ADDON_LOADED", "Encantador") T.fire("PLAYER_LOGIN")
T.noErrors("carregar")
local function run(f, script, ...) return f:GetScript(script)(f, ...) end
local host = CreateFrame("Frame", nil, UIParent)
host:SetSize(600, 400)

-------------------------------------------------------------------------------
-- Ask: 0,2 s ignorado, 1 s aceito, fora do prazo recomeca
-------------------------------------------------------------------------------
local yes = 0
local b = Kit.Button(host, "Limpar", 90, 24)
b:SetOnClick(function(self) Kit.Ask(self, "Limpar mesmo?", 3, function() yes = yes + 1 end) end)
b:Click() eq(b:GetLabel(), "Limpar mesmo?", "pergunta no botao") eq(yes, 0, "primeiro clique nao faz")
T.advance(0.2) b:Click() eq(yes, 0, "clique duplo nao confirma")
T.advance(0.8) b:Click() eq(yes, 1, "1 s: confirma") eq(b:GetLabel(), "Limpar", "texto volta")
b:Click() T.advance(3.2) eq(b:GetLabel(), "Limpar", "passou o prazo: volta sozinho")
b:Click() eq(yes, 1, "clique tardio so pergunta de novo") eq(b:GetLabel(), "Limpar mesmo?", "comecou outra vez")
b:Hide() eq(b:GetLabel(), "Limpar", "sumiu: desiste") b:Show()
eq(Kit.Ask(b, "Apagar A?", 3), false, "primeira") T.advance(1)
eq(Kit.Ask(b, "Apagar B?", 3, function() yes = 99 end), false, "outra pergunta recomeca") eq(yes, 1, "nao confirma a errada") eq(b:GetLabel(), "Apagar B?", "mostra a nova")
T.advance(1) eq(Kit.Ask(b, "Apagar B?", 3), true, "sem funcao: so devolve true") eq(b:GetLabel(), "Limpar", "texto original, nao a pergunta velha")
local ib = Kit.IconButton(host, "trash", 20)
rawset(ib, "SetLabel", false)                    -- no mock todo metodo "existe"; no jogo este nao
Kit.Ask(ib, "Apagar?", 3) eq(Kit.toasts[1].message, "Apagar?", "botao de icone pergunta no aviso")
T.advance(1) eq(Kit.Ask(ib, "Apagar?", 3), true, "e confirma") T.advance(6)

-------------------------------------------------------------------------------
-- Menu
-------------------------------------------------------------------------------
local ran
local function rows()
    return { { label = "Ana", title = true }, { label = "Convidar", onClick = function() ran = "convidar" end, tip = "x" }, false,
        { label = "Marcada", checked = true, onClick = function() ran = "marcada" end }, { label = "Fora", disabled = true, onClick = function() ran = "erro" end } }
end
eq(Kit.Menu(b, {}), false, "sem linha nao abre") eq(Kit.Menu(b, nil), false, "nil nao abre")
eq(Kit.Menu(b, rows()), true, "abre sem MenuUtil")
local pop = EncantadorKitPopup
eq(pop:IsShown(), true, "popup do kit") eq(#pop.list.items, 4, "linha false e pulada")
pop.list.rows[4]:Click() eq(ran, nil, "desligada nao roda") pop.list.rows[1]:Click() eq(ran, nil, "titulo nao roda")
pop.list.rows[2]:Click() eq(ran, "convidar", "roda") eq(pop:IsShown(), false, "e fecha")
Kit.Menu(b, rows) eq(pop:IsShown(), true, "aceita funcao") Kit.Menu(b, rows) eq(pop:IsShown(), false, "de novo no mesmo dono: fecha")
Kit.Menu(b, rows) Kit.Menu(ib, { { label = "So uma", onClick = function() ran = "ib" end } }) eq(#pop.list.items, 1, "outro dono troca") pop.list.rows[1]:Click() eq(ran, "ib", "e roda a dele")
Kit.Menu(b, { { label = "quebra", onClick = function() error("menu quebrou") end } }) pop.list.rows[1]:Click() eq(#T.errors, 1, "erro fica isolado") T.errors, NS.errors = {}, {}
Kit.Menu(host, rows) eq(pop:IsShown(), true, "dono largo") Kit.CloseMenus()
-- menu do jogo
local built
local function element() local e = {} function e:SetEnabled(v) self.on = v end function e:SetTooltip(f) self.tip = f end return e end
MenuUtil = { CreateContextMenu = function(owner, gen)
    built = { owner = owner }
    local function add(kind) return function(_, text, a, c) local e = element() e.kind, e.text, e.a, e.c = kind, text, a, c built[#built + 1] = e return e end end
    gen(owner, { CreateTitle = add("titulo"), CreateButton = add("botao"), CreateCheckbox = add("marca") })
end }
eq(Kit.Menu(b, rows()), true, "menu do jogo") eq(pop:IsShown(), false, "sem popup") eq(#built, 4, "linhas") eq(built[1].kind, "titulo", "titulo") eq(built[3].kind, "marca", "marcada") eq(built[3].a(), true, "estado") eq(built[4].on, false, "desligada")
built[2].a() eq(ran, "convidar", "clique") built[2].tip(GameTooltip) eq(tip[#tip], "x", "dica")
padOn = true Kit.Menu(b, rows()) eq(pop:IsShown(), true, "com controle usa o popup") Kit.CloseMenus() padOn = false
MenuUtil.CreateContextMenu = function() error("mudou a API") end
eq(Kit.Menu(b, rows()), true, "menu do jogo falhou: usa o nosso") eq(pop:IsShown(), true, "aberto") Kit.CloseMenus() MenuUtil = nil

-------------------------------------------------------------------------------
-- CopyBox
-------------------------------------------------------------------------------
local cb = Kit.CopyBox("Lista", "linha 1\nlinha 2")
eq(cb:IsShown(), true, "abre") eq(cb.box:GetValue(), "linha 1\nlinha 2", "texto")
cb.box.edit._text = "estragado" run(cb.box.edit, "OnTextChanged", true) eq(cb.box:GetValue(), "linha 1\nlinha 2", "so leitura")
eq(Kit.CopyBox("Outra", "b"), cb, "mesma janela") eq(cb.title:GetText(), "Outra", "titulo novo") eq(cb.box:GetValue(), "b", "texto novo")
run(cb.box.edit, "OnEscapePressed") eq(cb:IsShown(), false, "Esc fecha") Kit.CopyBox(nil, T.SECRET) eq(cb.box:GetValue(), "", "secreto vira vazio") cb:Close()

-------------------------------------------------------------------------------
-- KeyBox
-------------------------------------------------------------------------------
binds = { F = "ENCANTADOR_DE", SPACE = "JUMP" }
local kb = Kit.KeyBox(host, "ENCANTADOR_DE")
eq(kb:GetKey(), "F", "le a tecla") eq(kb.button:GetLabel(), "F", "mostra")
local function press(key) kb.button:Click() run(kb, "OnKeyDown", key) end
kb.button:Click() eq(kb.listening, true, "ouvindo") run(kb, "OnKeyDown", "LSHIFT") eq(kb.listening, true, "modificador sozinho nao vale")
run(kb, "OnKeyDown", "ESCAPE") eq(kb.listening, false, "Esc cancela") eq(kb:GetKey(), "F", "sem mudar") run(kb, "OnKeyDown", "G") eq(kb:GetKey(), "F", "sem ouvir, tecla nao pega")
T.shift, T.ctrl, T.alt = true, true, true press("G") T.shift, T.ctrl, T.alt = false, false, false
eq(kb:GetKey(), "ALT-CTRL-SHIFT-G", "modificadores na ordem do jogo") eq(binds.F, nil, "tecla velha solta") eq(savedSet, 1, "grava")
press("SPACE") eq(#T.popups, 1, "tecla ocupada pergunta") ok(T.popups[1].text:find("Pular", 1, true), "diz o que ela faz") T.answer(false) eq(binds.SPACE, "JUMP", "Nao: fica") eq(kb:GetKey(), "ALT-CTRL-SHIFT-G", "Nao: a nossa tambem")
T.advance(0.1) press("SPACE") T.answer(true) eq(binds.SPACE, "ENCANTADOR_DE", "Sim: troca") eq(kb.button:GetLabel(), "SPACE", "mostra a nova")
refuse = "Z" press("Z") eq(kb:GetKey(), "SPACE", "recusada: volta como estava") refuse = nil
kb.button:Click() kb.button:Click("MiddleButton") eq(kb:GetKey(), "BUTTON3", "botao do mouse")
kb.clear:Click() eq(kb:GetKey(), nil, "x limpa") eq(kb.button:GetLabel(), "sem tecla", "vazio") eq(kb:SetKey(""), true, "tecla vazia limpa")
T.combat = true kb.button:Click() eq(kb.listening or false, false, "em combate nao ouve") eq(kb:SetKey("H"), false, "nem grava") T.combat = false
kb.button:Click() T.fire("PLAYER_REGEN_DISABLED") eq(kb.listening, false, "entrou em combate: para")
binds.J = "ENCANTADOR_DE" T.fire("UPDATE_BINDINGS") eq(kb.button:GetLabel(), "J", "mudou por fora: atualiza")
local gb = GetBindingKey GetBindingKey = nil kb:Refresh() eq(kb.button:GetLabel(), "sem tecla", "API faltando nao quebra") GetBindingKey = gb kb:Refresh() T.advance(6)

-------------------------------------------------------------------------------
-- Chips
-------------------------------------------------------------------------------
local words = { "lf", "wtb" }
local heights = 0
local ch = Kit.Chips(host, 220, {
    items = function() local o = {} for _, w in ipairs(words) do o[#o + 1] = { key = w, label = w, tip = "palavra", bad = w == "((" } end return o end,
    onRemove = function(k) for i = #words, 1, -1 do if words[i] == k then table.remove(words, i) end end end,
    onAdd = function(t) if t == "nao" then return false end words[#words + 1] = t end,
    onHeight = function() heights = heights + 1 end,
})
eq(#ch.items, 3, "duas etiquetas e a caixa") eq(ch.items[3], ch.input, "caixa no fim")
ch.input:SetText("  enchant ") run(ch.input, "OnEnterPressed") eq(words[3], "enchant", "adiciona sem espacos") eq(ch.input:GetText(), "", "limpa a caixa") eq(#ch.items, 4, "aparece")
ch.input:SetText("nao") run(ch.input, "OnEnterPressed") eq(#words, 3, "recusada") eq(ch.input:GetText(), "nao", "texto fica pra corrigir")
ch.input:SetText("   ") run(ch.input, "OnEnterPressed") eq(#words, 3, "vazio nao entra")
ch.chips[1].remove:Click() eq(table.concat(words, ","), "wtb,enchant", "x tira a certa") eq(ch.chips[3]:IsShown(), false, "a que sobrou some")
words = {} for i = 1, 30 do words[i] = "palavra" .. i end ch:Refresh() ok(ch:GetHeight() > 60 and heights > 1, "muitas: desce de linha e avisa a altura")
words = { "((" } ch:Refresh() eq(#ch.items, 2, "reaproveita") run(ch.chips[1], "OnEnter") eq(tip[#tip], "palavra", "dica")
Kit.Chips(host, 200, { items = { { key = 1, label = "fixa" } } }) local ruim = true Kit.Chips(host, 200, { items = function() if ruim then error("x") end end }) eq(#T.errors, 1, "items quebrado fica isolado") T.errors, NS.errors, ruim = {}, {}, false

-------------------------------------------------------------------------------
-- Suggest
-------------------------------------------------------------------------------
local all = {} for i = 1, 20 do all[i] = { value = i, label = "Crusader " .. i } end
local picked, entered
local box = Kit.EditBox(host, 180, 24, { onEnter = function(t) entered = t end })
local sg = Kit.Suggest(box, function(t) if t == "quebra" then error("busca") end return t:find("cru", 1, true) and all or {} end, function(v, l) picked = v .. l end)
local function type_(t) box._text = t run(box, "OnTextChanged", true) end
run(box, "OnEditFocusGained")
type_("zzz") eq(sg.IsOpen(), false, "nada achado: fechada") type_("cru") eq(sg.IsOpen(), true, "abre") eq(#sg.rows, 8, "ate 8")
box:SetText("cru") type_("") eq(sg.IsOpen(), false, "vazio fecha")
type_("cru") run(box, "OnEnterPressed") eq(picked, "1Crusader 1", "Enter pega a primeira") eq(sg.IsOpen(), false, "fecha") eq(box:GetText(), "Crusader 1", "texto escolhido") eq(entered, nil, "nao manda o texto digitado")
run(box, "OnEnterPressed") eq(entered, "Crusader 1", "fechada: Enter normal")
type_("cru") run(box, "OnEscapePressed") eq(sg.IsOpen(), false, "Esc fecha")
-- clique numa linha: a caixa perde o foco antes, e o clique vale assim mesmo
local listOf
for _, f in ipairs(T.frames) do local l = rawget(f, "list") if l and f ~= pop then listOf = l end end
type_("cru") run(box, "OnEditFocusLost") T.advance(0.1) eq(sg.IsOpen(), true, "espera o clique") listOf.rows[3]:Click() eq(picked, "3Crusader 3", "clique depois de perder o foco")
run(box, "OnEditFocusGained") type_("cru") run(box, "OnEditFocusLost") T.advance(0.5) eq(sg.IsOpen(), false, "saiu sem clicar: fecha")
run(box, "OnEditFocusGained") type_("cru") rawset(listOf:GetParent(), "IsMouseOver", function() return true end) run(box, "OnEditFocusLost") T.advance(1) eq(sg.IsOpen(), true, "mouse em cima: fica (clique demorado)")
rawset(listOf:GetParent(), "IsMouseOver", nil) T.advance(0.5) eq(sg.IsOpen(), false, "mouse saiu: fecha")
type_("cru") box:Hide() eq(sg.IsOpen(), false, "caixa sumiu: fecha") box:Show()
type_("quebra") eq(#T.errors, 1, "busca quebrada fica isolada") T.errors, NS.errors = {}, {}

-------------------------------------------------------------------------------
-- Swatch
-------------------------------------------------------------------------------
local color, sets = { 0.2, 0.4, 1 }, 0
local sw = Kit.Swatch(host, function() return color end, function(c) color = c sets = sets + 1 end, "Texto")
eq(sw.boxes[1]:GetValue(), 51, "R") eq(sw.boxes[3]:GetValue(), 255, "B") eq(sets, 0, "montar nao grava")
sw.boxes[2]:SetText("999") run(sw.boxes[2], "OnEnterPressed") eq(color[2], 1, "teto 255") eq(sw.boxes[2]:GetText(), "255", "mostra o que valeu")
sw.boxes[2]:SetText("") run(sw.boxes[2], "OnEnterPressed") eq(color[2], 1, "vazio volta")
sw.square:Click()                                -- sem seletor no jogo: nada acontece
local info, rgb = nil, { 0, 0, 0 }
ColorPickerFrame = { SetupColorPickerAndShow = function(_, i) info = i end, GetColorRGB = function() return unpack(rgb) end }
sets = 0 local old = color sw.square:Click() eq(info.r, old[1], "abre na cor atual")
for i = 1, 10 do rgb = { i / 10, 0, 0 } info.swatchFunc() end eq(sets, 0, "arrastando: espera") T.advance(0.1) eq(sets, 1, "10 mudancas, uma gravacao") eq(color[1], 1, "vale a ultima")
rgb = { 0.5, 0.5, 0.5 } info.swatchFunc() info.cancelFunc() eq(color[1], old[1], "cancelar volta") eq(color[2], old[2], "inteira") T.advance(0.2) eq(color[1], old[1], "a mudanca pendente nao volta depois")
local p = { GetColorRGB = function() return 0.1, 0.2, 0.3 end, Hide = function() end, Show = function(s) s.shown = true end }
function p:SetColorRGB() if self.func then self.func() end end
ColorPickerFrame = p sets = 0 sw.square:Click() eq(p.shown, true, "seletor antigo") T.advance(0.1) eq(sets, 0, "abrir nao grava") p.func() T.advance(0.1) eq(color[3], 0.3, "seletor antigo grava") p.cancelFunc() eq(color[1], old[1], "e cancela")
color = "lixo" sw:Refresh() eq(sw.boxes[1]:GetValue(), 0, "cor torta vira preto, sem erro") color = { 0 / 0, 2, -1 } sw:Refresh() eq(sw.boxes[2]:GetValue(), 255, "fora da faixa e contida") sw:SetEnabled(false)

-------------------------------------------------------------------------------
-- Splitter
-------------------------------------------------------------------------------
local col, moved, sets2 = 230, nil, 0
local sp = Kit.Splitter(host, function() return col, 210, 420 end, function(v) col = v sets2 = sets2 + 1 end, function(v) moved = v end)
cursor = 100 run(sp, "OnMouseDown", "LeftButton") cursor = 150 T.advance(0.1) eq(moved, 280, "arrasta") eq(sets2, 0, "so grava ao soltar")
cursor = 9000 T.advance(0.1) eq(moved, 420, "maximo") cursor = -9000 T.advance(0.1) eq(moved, 210, "minimo") run(sp, "OnMouseUp") eq(col, 210, "gravou") eq(sets2, 1, "uma vez")
moved = nil cursor = 50 T.advance(0.2) eq(moved, nil, "solto nao segue o mouse")
run(sp, "OnMouseDown", "RightButton") cursor = 90 T.advance(0.1) eq(moved, nil, "so botao esquerdo")
col = "lixo" run(sp, "OnMouseDown", "LeftButton") T.advance(0.1) eq(moved, nil, "valor torto: nao arrasta") col = 230
rawset(host, "IsProtected", function() return true end)
run(sp, "OnMouseDown", "LeftButton") T.fire("PLAYER_REGEN_DISABLED") cursor = 300 T.advance(0.1) eq(moved, nil, "combate solta a divisoria de janela protegida")
T.combat = true run(sp, "OnMouseDown", "LeftButton") cursor = 400 T.advance(0.1) eq(moved, nil, "nem comeca em combate") T.combat = false rawset(host, "IsProtected", nil)

-------------------------------------------------------------------------------
-- Resizable
-------------------------------------------------------------------------------
local garbage = { { w = 0 / 0, h = 10 }, { w = "a" }, "lixo", { w = 1 / 0, h = -1 / 0 }, { w = 99999, h = 1 }, { w = 1, h = 99999 } }
for i, g in ipairs(garbage) do
    NS.DB().ui.sizes["k" .. i] = g
    local w = Kit.Window("G" .. i, "x", 640, 480)
    Kit.Resizable(w, "k" .. i, 500, 300, 1200, 800)
    ok(w:GetWidth() >= 500 and w:GetWidth() <= 1200 and w:GetHeight() >= 300 and w:GetHeight() <= 800, "tamanho salvo torto " .. i .. " e contido")
end
local sized = 0
NS.DB().ui.sizes.main = { w = 1000, h = 700 }
local win = Kit.Window("Main", "Encantador", 960, 640)
local rs = Kit.Resizable(win, "main", 780, 420, 1600, 1000, function(w, h) sized = sized + 1 end)
eq(win:GetWidth(), 1000, "volta no tamanho salvo") eq(Kit.Resizable(win, "main"), rs, "duas vezes nao duplica")
T.advance(0.2) sized = 0 for _ = 1, 10 do run(win, "OnSizeChanged") end T.advance(0.2) eq(sized, 1, "10 mudancas, um onSize")
local started = 0
rawset(win, "StartSizing", function() started = started + 1 end)
win:Open() run(rs.grip, "OnMouseDown", "LeftButton") eq(started, 1, "comeca") win:SetSize(1100, 710) run(rs.grip, "OnMouseUp") eq(NS.DB().ui.sizes.main.w, 1100, "salva a largura") eq(NS.DB().ui.sizes.main.h, 710, "e a altura") ok(NS.DB().ui.pos.EncantadorMain, "e o lugar")
NS.DB().ui.locked = true run(rs.grip, "OnMouseDown", "LeftButton") eq(started, 1, "travada nao estica") NS.DB().ui.locked = nil
rawset(win, "IsProtected", function() return true end)
run(rs.grip, "OnMouseDown", "LeftButton") local stops = 0 rawset(win, "StopMovingOrSizing", function() stops = stops + 1 end) T.fire("PLAYER_REGEN_DISABLED") eq(stops, 1, "combate: solta antes do bloqueio")
T.combat = true run(rs.grip, "OnMouseDown", "LeftButton") eq(started, 2, "protegida nao estica em combate")
-- limites novos (SetResizeBounds) e antigos
T.combat = false local bounds rawset(win, "SetResizeBounds", function(_, ...) bounds = { ... } end) run(rs.grip, "OnMouseDown") run(rs.grip, "OnMouseUp") eq(bounds[1], 780, "minimo") eq(bounds[3], 1600, "maximo")
UIParent:SetSize(1000, 900) run(rs.grip, "OnMouseDown") run(rs.grip, "OnMouseUp") eq(bounds[3], 1000, "nunca maior que a tela") UIParent:SetSize(1600, 900)
rawset(win, "SetResizeBounds", false) local mn rawset(win, "SetMinResize", function(_, w) mn = w end) run(rs.grip, "OnMouseDown") run(rs.grip, "OnMouseUp") eq(mn, 780, "API antiga")
rawset(win, "IsProtected", nil) win:SetSize(1100, 710)

-------------------------------------------------------------------------------
-- Minimize
-------------------------------------------------------------------------------
rawset(win, "GetLeft", function() return 200 end) rawset(win, "GetTop", function() return 700 end)
local at rawset(win, "SetPoint", function(_, ...) at = { ... } end)
-- o mock nao lista as texturas: uma peca da faixa do titulo e uma da pagina
local function piece(p, rp, h) local t = T.mock() rawset(t, "GetPoint", function() return p, nil, rp, 0, 0 end) t:SetHeight(h) return t end
local strip, page, already = piece("TOPLEFT", "TOPLEFT", 40), piece("TOPLEFT", "BOTTOMLEFT", 40), piece("LEFT", "LEFT", 9)
already:Hide()
rawset(win, "GetRegions", function() return win.title, win.footer, win.icon, strip, page, already end)
eq(Kit.Minimize(win, true), true, "minimiza") eq(win:GetHeight(), 40, "so a faixa") eq(win.body:IsShown(), false, "corpo some") eq(win.title:IsShown(), true, "titulo fica") eq(win.footer:IsShown(), false, "rodape some") eq(rs.grip:IsShown(), false, "sem alca") eq(strip:IsShown(), true, "faixa fica") eq(page:IsShown(), false, "pagina some")
eq(at[1], "TOPLEFT", "canto preso") eq(at[4], 200, "esquerda igual") eq(at[5], 700, "topo igual") eq(NS.DB().ui.minimized, true, "salvo")
sized = 0 run(win, "OnSizeChanged") T.advance(0.2) eq(sized, 0, "minimizar nao e onSize") eq(NS.DB().ui.sizes.main.h, 710, "nem estraga o tamanho salvo")
run(rs.grip, "OnMouseDown", "LeftButton") run(win.drag, "OnDragStart") run(win.drag, "OnDragStop") eq(at[1], "TOPLEFT", "arrastar minimizada continua presa pelo canto")
eq(Kit.Minimize(win, true), true, "de novo: nada") eq(Kit.Minimize(win, false), true, "volta") eq(win:GetHeight(), 710, "altura volta") eq(win.body:IsShown(), true, "corpo volta") eq(win.footer:IsShown(), true, "rodape volta") eq(page:IsShown(), true, "pagina volta") eq(already:IsShown(), false, "o que ja estava escondido continua") eq(NS.DB().ui.minimized, false, "salvo")
rawset(win, "IsProtected", function() return true end) T.combat = true eq(Kit.Minimize(win, true), false, "protegida em combate: nao") eq(win.minimized, false, "fica como esta") T.combat = false rawset(win, "IsProtected", nil)
local other = Kit.Window("Outra", "x", 400, 300) Kit.Minimize(other, true) eq(NS.DB().ui.minimized, false, "so a principal lembra") Kit.Minimize(other, false) T.advance(6)

-------------------------------------------------------------------------------
-- ProxyEscape. O Esc do jogo: esconde todos os quadros visiveis da lista.
-------------------------------------------------------------------------------
local function Esc()
    local found = false
    for _, name in ipairs(UISpecialFrames) do local f = _G[name] if f and f:IsShown() then f:Hide() found = true end end
    T.flush()
    return found
end
win:Close()
local mode, closes = "fecha", 0
local px = Kit.ProxyEscape("EncantadorEsc", function() return mode ~= "nada" and win:IsShown() and not (mode == "minimiza" and win.minimized) end,
    function() closes = closes + 1 if mode == "minimiza" then Kit.Minimize(win, true) else win:Close() end px:Sync() end)
_G.px = px
eq(Kit.ProxyEscape("EncantadorEsc"), px, "mesmo nome: o mesmo") ok(not tContains(UISpecialFrames, "EncantadorMain"), "a janela nunca entra na lista") eq(px:IsShown(), false, "fechada: escondido")
win:Open() px:Sync() eq(px:IsShown(), true, "aberta: esperando") eq(closes, 0, "aparecer nao dispara")
Esc() eq(closes, 1, "Esc fecha") eq(win:IsShown(), false, "fechou") eq(Esc(), false, "segundo Esc e do jogo") eq(closes, 1, "e nao repete")
win:Open() px:Sync() win:Close() px:Sync() eq(closes, 1, "fechar pelo X nao dispara")
mode = "nada" win:Open() px:Sync() eq(Esc(), false, "modo nada: Esc e do jogo") eq(win:IsShown(), true, "janela fica")
mode = "minimiza" px:Sync() Esc() eq(win.minimized, true, "modo minimiza") eq(win:IsShown(), true, "sem fechar") eq(Esc(), false, "minimizada: Esc e do jogo") Kit.Minimize(win, false) mode = "fecha" px:Sync()
-- janela pequena fecha primeiro, criada antes ou depois do proxy
closes = 0 Kit.CopyBox("a", "b") Esc() eq(cb:IsShown(), false, "copiar fechou") eq(closes, 0, "a principal ficou") eq(px:IsShown(), true, "e continua esperando") Esc() eq(closes, 1, "no Esc seguinte ela fecha")
win:Open() px:Sync() local late = Kit.Window("Tardia", "x", 300, 200, { escClose = true }) late:Open() Esc() eq(late:IsShown(), false, "criada depois") eq(closes, 1, "a principal ficou") eq(px:IsShown(), true, "esperando")
-- duas janelas protegidas: um Esc fecha uma so, a ultima ativada
local q = Kit.Window("Fila", "x", 460, 170, { medal = false }) local qc = 0
local qp = Kit.ProxyEscape("EncantadorEscFila", function() return q:IsShown() end, function() qc = qc + 1 q:Close() end)
q:Open() qp:Sync() Esc() eq(qc, 1, "a de cima fecha") eq(closes, 1, "a outra fica") eq(px:IsShown(), true, "e espera a vez") Esc() eq(closes, 2, "agora ela") eq(qc, 1, "e so ela")
-- combate, controle, Alt+Z
win:Open() px:Sync() T.combat = true T.fire("PLAYER_REGEN_DISABLED") eq(px:IsShown(), false, "combate: Esc nao mexe") eq(closes, 2, "esconder por nossa conta nao dispara") T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(px:IsShown(), true, "volta depois")
rawset(px, "IsShown", function() return true end) run(px, "OnHide") rawset(px, "IsShown", nil) eq(closes, 2, "Alt+Z (interface escondida) nao e Esc")
padOn = true px:Sync() eq(px:IsShown(), false, "com controle nao se usa") padOn = false win:Close() px:Sync()
local bad = true
local broken = Kit.ProxyEscape("EncantadorEscRuim", function() if bad then error("x") end end, function() end) eq(broken:IsShown(), false, "condicao quebrada: escondido") eq(#T.errors, 1, "erro registrado") T.errors, NS.errors, bad = {}, {}, false

-------------------------------------------------------------------------------
-- Queue
-------------------------------------------------------------------------------
local r, arg1 = 0, "x"
local screen = { frame = CreateFrame("Frame", nil, host), Refresh = function(...) r = r + 1 arg1 = select("#", ...) end }
for _ = 1, 10 do Kit.Queue(screen) end eq(r, 0, "espera") T.advance(0.15) eq(r, 1, "10 pedidos, uma atualizacao") eq(arg1, 0, "Refresh() sem argumento")
Kit.Queue(screen) T.advance(0.15) eq(r, 2, "e volta a aceitar")
screen.frame:Hide() Kit.Queue(screen) T.advance(0.15) eq(r, 2, "escondida nao atualiza") screen.frame:Show() T.advance(0.15) eq(r, 3, "atualiza ao aparecer") screen.frame:Hide() screen.frame:Show() T.advance(0.15) eq(r, 3, "sem novidade, nao repete")
local shown = false local s2 = { IsShown = function() return shown end, Refresh = function() r = r + 10 end } Kit.Queue(s2) T.advance(0.15) eq(r, 3, "IsShown falso") shown = true Kit.Queue(s2) T.advance(0.15) eq(r, 13, "IsShown verdadeiro")
Kit.Queue(function() r = 100 end) T.advance(0.15) eq(r, 100, "funcao") eq(Kit.Queue(nil), false, "nil") Kit.Queue({}) T.advance(0.15)
local wr = 0 win:Open() win:OnShowRefresh(function() wr = wr + 1 end) Kit.Queue(win) T.advance(0.15) eq(wr, 1, "janela do kit")
Kit.Queue({ Refresh = function() error("tela") end }) T.advance(0.15) eq(#T.errors, 1, "erro isolado") T.errors, NS.errors = {}, {}

-------------------------------------------------------------------------------
-- ResetAll
-------------------------------------------------------------------------------
Kit.Minimize(win, true) Kit.SetScale(1.3) NS.DB().ui.pos.EncantadorFora = { p = "CENTER", rp = "CENTER", x = 99999, y = 0 }
Kit.ResetAll()
eq(win.minimized, false, "abre a minimizada") eq(win:GetWidth(), 960, "largura de fabrica") eq(win:GetHeight(), 640, "altura de fabrica") eq(NS.DB().ui.scale, 1, "escala") eq(at[1], "CENTER", "no centro")
eq(next(NS.DB().ui.pos), nil, "sem posicao salva") eq(NS.DB().ui.sizes.main, nil, "sem tamanho salvo")
win:SetSize(1100, 710) rawset(win, "IsProtected", function() return true end) T.combat = true Kit.ResetAll() eq(win:GetWidth(), 1100, "protegida em combate espera") T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(win:GetWidth(), 960, "e volta depois da luta") rawset(win, "IsProtected", nil)

-------------------------------------------------------------------------------
-- Groups
-------------------------------------------------------------------------------
local a1, a2, r1, solto = { n = 1, group = "a" }, { n = 2, group = "a" }, { n = 3, group = "r" }, { n = 4 }
local flat = Kit.Groups({ r1, a1, solto, a2 }, { { key = "a", label = "CLIENTES" }, { key = "r", label = "PEDIDOS" }, { key = "v", label = "VAZIO" } })
eq(#flat, 6, "2 titulos + 4 itens") eq(flat[1].header, "CLIENTES", "titulo") eq(flat[1].count, 2, "quantos") eq(flat[2], a1, "o proprio item, na ordem") eq(flat[3], a2, "idem") eq(flat[4].header, "PEDIDOS", "segundo") eq(flat[6], solto, "sem grupo vai pro fim")
flat = Kit.Groups({ a1, r1 }, { { key = "r", label = "R", folded = true }, { key = "todos", label = "T", test = function() return true end }, { key = "x", label = "X", always = true } })
eq(flat[1].folded, true, "dobrado: so o titulo") eq(flat[2].header, "T", "o proximo vem logo") eq(flat[3], a1, "test") eq(flat[4].count, 0, "always mostra vazio")
eq(#Kit.Groups(nil, nil), 0, "nada") eq(#Kit.Groups("x", { { label = "a" } }), 0, "lixo")
local list = Kit.List(host, { columns = { { key = "n", flex = true } }, draw = function(row, it) row.cells.n:SetText(it.header or it.n) end }) list:SetItems(flat) eq(list.rows[2].cells.n:GetText(), "T", "serve na lista")

-------------------------------------------------------------------------------
-- Float
-------------------------------------------------------------------------------
for i, junk in ipairs({ "x", { p = "TOP", rp = "TOP", x = 0 / 0, y = 0 }, { p = 5, rp = "TOP", x = 1, y = 1 }, { x = "a" } }) do
    NS.DB().ui.pos["torto" .. i] = junk
    local realPoint
    local fj = Kit.Float("torto" .. i, 200, 80, { point = { "TOPRIGHT", -10, -20 } }) rawset(fj, "SetPoint", function(_, p, _, _, x) realPoint = { p, x } end) fj:RestorePosition()
    eq(realPoint[1], "TOPRIGHT", "posicao torta " .. i .. ": lugar de fabrica") eq(realPoint[2], -10, "x de fabrica")
end
local fl = Kit.Float("GoldHour", 190, 90, { title = "Ouro por hora", close = true })
eq(fl:IsShown(), false, "nasce escondido") eq(Kit.Float("GoldHour"), fl, "mesmo nome: o mesmo") ok(fl.body and fl.title, "corpo e titulo")
fl:Toggle() eq(fl:IsShown(), true, "abre") fl.close:Click() eq(fl:IsShown(), false, "x fecha") fl:Open()
local fp, mv = nil, 0 rawset(fl, "SetPoint", function(_, p, _, rp, x, y) fp = { p, rp, x, y } end) rawset(fl, "StartMoving", function() mv = mv + 1 end)
rawset(fl, "GetLeft", function() return 300 end) rawset(fl, "GetTop", function() return 500 end) rawset(fl, "GetPoint", function() return "TOPLEFT", UIParent, "BOTTOMLEFT", 300, 500 end)
run(fl, "OnDragStart") run(fl, "OnDragStop") eq(mv, 1, "arrasta") eq(NS.DB().ui.pos.GoldHour.x, 300, "salva em ui.pos[nome]") eq(fp[1], "TOPLEFT", "preso pelo alto: crescer desce")
NS.DB().ui.locked = true run(fl, "OnDragStart") eq(mv, 1, "cadeado") NS.DB().ui.locked = nil
T.combat = true run(fl, "OnDragStart") run(fl, "OnDragStop") eq(mv, 2, "em combate anda") fl:Close() eq(fl:IsShown(), false, "fecha") fl:Open() eq(fl:IsShown(), true, "e abre") T.combat = false
Kit.SetScale(0.8) eq(fp[3], 375, "tamanho menor: mesmo lugar na tela") Kit.SetScale(1)
run(fl, "OnDragStart") fl:Hide() local stopped = 0 rawset(fl, "StopMovingOrSizing", function() stopped = stopped + 1 end) run(fl, "OnDragStop") eq(stopped, 0, "sumiu arrastando: ja soltou")
Kit.ResetAll() eq(NS.DB().ui.pos.GoldHour, nil, "ResetAll limpa") eq(fp[1], "TOP", "e volta ao lugar de fabrica")
local pile = Kit.Float("Popup", 340, 200, { bare = true, point = { "TOP", 0, -100 } }) local card = pile:AddHandle(Kit.Panel(pile.body, 340, 90, { small = true })) local pm = 0 rawset(pile, "StartMoving", function() pm = pm + 1 end) pile:Open() run(card, "OnDragStart") run(card, "OnDragStop") eq(pm, 1, "cartao arrasta a pilha")
rawset(pile, "IsProtected", function() return true end) pile:Hide() pile:Open() eq(#T.errors, 1, "botao seguro dentro: avisa quem fez") pile:Hide() pile:Open() eq(#T.errors, 1, "uma vez") T.errors, NS.errors = {}, {} rawset(pile, "IsProtected", nil)
NS.DB().ui.opacity = 0.6 NS.Emit("OPCAO", "ui", "opacity") eq(fl:GetPageAlpha(), 0.6, "segue a opacidade") NS.DB().ui.opacity = nil NS.Emit("OPCAO", "ui", "opacity")

-------------------------------------------------------------------------------
-- Away
-------------------------------------------------------------------------------
local aw = Kit.Window("Longe", "x", 500, 400) local alpha = 1 rawset(aw, "SetAlpha", function(_, a) alpha = a end)
local over = false rawset(aw, "IsMouseOver", function() return over end)
local A = Kit.Away(aw) eq(Kit.Away(aw), A, "uma vez por janela")
Kit.CloseMenus() aw:Open() eq(A:IsRunning(), false, "opcao desligada: sem relogio") T.advance(1) eq(alpha, 1, "nem esmaece")
NS.DB().ui.awayOn, NS.DB().ui.away = true, 0.3 NS.Emit("OPCAO", "ui", "awayOn") eq(A:IsRunning(), true, "ligou") T.advance(0.3) ok(alpha < 1 and alpha >= 0.3, "vai aos poucos") T.advance(0.5) T.near(alpha, 0.3, 0.001, "mouse longe")
over = true T.advance(0.6) eq(alpha, 1, "mouse em cima volta") over = false T.advance(0.6) T.near(alpha, 0.3, 0.001, "saiu")
local box2 = Kit.EditBox(aw.body, 100, 24) rawset(box2, "GetParent", function() return aw.body end) rawset(aw.body, "GetParent", function() return aw end)
GetCurrentKeyBoardFocus = function() return box2 end T.advance(0.6) eq(alpha, 1, "escrevendo numa caixa dela: nao esmaece") GetCurrentKeyBoardFocus = function() return box end T.advance(0.6) T.near(alpha, 0.3, 0.001, "caixa de outra janela nao conta") GetCurrentKeyBoardFocus = nil
Kit.Menu(b, rows()) T.advance(0.6) eq(alpha, 1, "menu aberto") Kit.CloseMenus() T.advance(0.6)
padOn = true T.advance(0.6) eq(alpha, 1, "com controle nao") padOn = false NS.Emit("OPCAO", "ui", "awayOn") T.advance(0.6) T.near(alpha, 0.3, 0.001, "sem controle volta")
aw:Close() eq(A:IsRunning(), false, "escondida: sem relogio") eq(alpha, 1, "e inteira") aw:Open() eq(A:IsRunning(), true, "abriu: volta")
for _, junk in ipairs({ 0 / 0, "x", {}, -3 }) do NS.DB().ui.away = junk T.advance(0.8) ok(alpha >= 0.099 and alpha <= 1, "valor torto contido") end
NS.DB().ui.opacity, NS.DB().ui.away = 0.6, 0.8 T.advance(0.8) eq(alpha, 1, "acima da opacidade normal: nao mexe") NS.DB().ui.opacity = nil
NS.DB().ui.awayOn = false NS.Emit("OPCAO", "ui", "awayOn") eq(alpha, 1, "desligou: inteira na hora") eq(A:IsRunning(), false, "sem relogio") NS.DB().ui.awayOn, NS.DB().ui.away = nil, nil
local onNow = true local other2 = Kit.Window("Longe2", "x", 300, 200) local A2 = Kit.Away(other2, function() return onNow end, function() return 0.5 end) other2:Open() eq(A2:IsRunning(), true, "funcoes proprias") onNow = false A2:Sync() eq(A2:IsRunning(), false, "Sync") other2:Close() aw:Close()

-------------------------------------------------------------------------------
-- linhas do cabecalho sobrevivem a minimizar
-------------------------------------------------------------------------------
local hw = Kit.Window("Cab", "x", 700, 500, { headerRows = 1 }) local ring = piece("TOPLEFT", "TOPLEFT", 68)
rawset(hw, "GetRegions", function() return hw.title, hw.footer, hw.icon, strip, page, ring end) local iconMoved = 0 rawset(hw.icon, "SetSize", function() iconMoved = iconMoved + 1 end)
Kit.Minimize(hw, true) eq(hw:GetHeight(), 82, "faixa + linha") eq(hw.header2:IsShown(), true, "linha fica") eq(hw.body:IsShown(), false, "corpo some") eq(ring:IsShown(), true, "medalhao cabe") eq(iconMoved, 0, "icone nao sai do lugar") eq(hw._miniBack[3]:IsShown(), true, "fundo da linha")
Kit.SetTheme("noite") Kit.SetFontScale(1.6) NS.RunSlash("lang en") NS.RunSlash("lang pt") Kit.SetFontScale(1) Kit.SetTheme("livro") eq(hw:GetHeight(), 82, "tema, letra e idioma nao mexem")
Kit.Minimize(hw, false) eq(hw:GetHeight(), 500, "volta") eq(hw._miniBack[3]:IsShown(), false, "fundo some") eq(hw.footer:IsShown(), true, "rodape") Kit.Minimize(hw, true) hw:SetHeaderRows(2) eq(hw:GetHeight(), 110, "mudar as linhas minimizada") Kit.Minimize(hw, false) T.advance(6)

-------------------------------------------------------------------------------
-- tema, idioma e letra com tudo criado; cores do jogador
-------------------------------------------------------------------------------
for _, k in ipairs({ "noite", "livro", "custom", "noite" }) do eq(Kit.SetTheme(k), true, "tema " .. k) end
eq(Kit.SetTheme("custom"), true, "cores proprias") eq(Kit.C.paper, false, "vazio = igual ao tema em que estava")
local own = NS.DB().ui.customTheme own.text = { 0.1, 0.1, 0.1 } local done, fixed = Kit.AddTheme("custom", own) eq(done, true, "aplica") eq(fixed[1], "text", "e conta o que corrigiu") eq(own.base, "noite", "base salva")
Kit.SetTheme("livro") eq(own.text[1], 0.1, "trocar de tema nao apaga as cores")
NS.RunSlash("lang en") eq(kb.button:GetLabel(), "J", "tecla") eq(cb.box ~= nil, true, "copiar") kb:SetKey("") eq(kb.button.label:GetText(), "no key", "ingles") NS.RunSlash("lang pt") eq(kb.button.label:GetText(), "sem tecla", "portugues")
Kit.SetFontScale(1.6) Kit.SetFontScale(0.7) Kit.SetFontScale(1)
Kit.CopyBox("x", "y") Kit.Menu(b, rows()) run(kb, "OnShow") T.advance(6)
T.noErrors("caminho todo")

-- banco salvo torto e escolha "custom" guardada: nada quebra ao carregar
for _, ui in ipairs({ { sizes = "x", customTheme = 5, minimized = "sim", theme = "custom" }, { customTheme = { text = "lixo", bg = { 1 }, base = 9 }, theme = "custom" }, { customTheme = { bg = { 0.1, 0.1, 0.3 }, base = "noite" }, theme = "custom" } }) do
    EncantadorDB = { ui = ui }
    local T2 = dofile(base .. "tests/mock.lua")
    fakeGame(T2)
    local NS2 = T2.load(base, { "Core.lua", "UI/Kit.lua", "UI/KitExtra.lua" })
    eq(NS2.Kit.Theme(), "custom", "tema do jogador volta ao entrar") eq(type(NS2.DB().ui.sizes), "table", "sizes") eq(NS2.DB().ui.minimized, false, "minimized")
    if ui.base ~= nil or (type(ui.customTheme) == "table" and ui.customTheme.base == "noite") then eq(NS2.Kit.C.bg[3], 0.3, "com as cores dele") end
    T2.noErrors("banco torto")
end
EncantadorDB = nil

T.done("kitextra")
