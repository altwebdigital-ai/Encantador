# NS.Kit - pecas de tela (UI/Kit.lua)

Nenhuma tela desenha quadro cru: usa daqui. Todos os exemplos abaixo rodam em sequencia
(`Kit = NS.Kit`, `win` e a janela do primeiro exemplo).

## Regras de uso (ler antes)

- **Texto**: escreva em portugues; o Kit passa tudo por `NS.T` e refaz sozinho na troca de idioma.
  Texto montado (`NS.T("Fila: %d", n)`) quem refaz e a tela: ponha a montagem em `win:OnShowRefresh(fn)`.
- **Cor**: sempre chave da paleta (`"green"`), nunca numero: assim acompanha o tema. Para mudar a cor de
  um texto use `fs:SetColor(chave)`, nao `SetTextColor` (o tema apagaria).
- **Posicao**: a letra pode ir de 70% a 160% e o texto pode crescer. Nao empilhe por numero fixo de
  pixels: use `Kit.Stack` (coluna) e `Kit.Flow` (fila de botoes). Largura de botao: deixe `nil`.
- **`SetScript` em peca pronta apaga o hover dela.** Use `HookScript`, `b:SetOnClick(fn)` ou `b:SetTip(...)`.
- **Botao seguro** (desencantar, encantar) dentro de uma janela torna a janela protegida: ela nao abre nem
  fecha em combate. Use `win:Open()/Close()/Toggle()` (avisam em vez de dar erro), nunca `Show/Hide` direto.
  O Esc do jogo chama `Hide` por fora: janela com botao seguro nao deve usar `escClose`.
- `Kit.C` e sempre a mesma tabela (pode guardar num local); os valores mudam com o tema.
- Conferir a tela no jogo: abra e rode `/enc layout`. Zero problemas antes de entregar.

## Paleta e tema

Chaves de `Kit.C`: `bg card edge gold text dim accent line primary green red amber grey blue`.
Sobre peca escura (placa, caixa de escrever): `btnText btnGold btnDanger inputText inputDim`.
`gold` = titulo; `dim` = texto secundario; `accent` = link. Contraste minimo 4.5 conferido em teste.

| Funcao | O que faz |
|---|---|
| `Kit.Hex(chaveOuCor)` | `"\|cffrrggbb"` |
| `Kit.Color(chaveOuCor)` | `{ r, g, b }` |
| `Kit.QualityHex(q)` | cor da qualidade do item, legivel no tema atual |
| `Kit.SetTheme(chave)` | `"livro"` ou `"noite"`; repinta tudo, salva e emite `TEMA` |
| `Kit.Theme()` / `Kit.Themes()` | atual / `{ { value=, label= }, ... }` (serve no Dropdown) |
| `Kit.SetScale(v)` / `Kit.SetFontScale(v)` | 0.6 a 1.6 / 0.7 a 1.6; salva e emite `OPCAO` |
| `Kit.AddTheme(chave, palette)` | tema do jogador ou extra; ver o fim deste documento |
| `Kit.OnPaint(obj, fn)` | pintura propria: roda agora e a cada tema |

Opcoes salvas em `NS.DB().ui`: `theme, scale, fontScale, clickSound, pos`. Quem mudar direto no banco
emite `NS.Emit("OPCAO", "ui", chave)` e o Kit aplica.

## Janela

`Kit.Window(name, title, w, h, opts)`: nasce escondida, arrasta pelo titulo, posicao salva por nome.
Ctrl + roda no titulo = tamanho; Shift + roda = letra.
- `opts`: `escClose`, `strata` ("MEDIUM"), `icon` (textura do medalhao), `medal = false` (janela pequena, ate
  uns 400 px), `noFooter`, `x`, `y` (posicao inicial a partir do centro), `resizable = { minW, minH, maxW, maxH,
  onSize }` (chama `Kit.Resizable`), `headerRows = n`.
- Campos: `body`, `footer` (texto), `title`, `close`, `bodyWidth`, `bodyHeight` (medidas iniciais).
- Metodos: `SetTitle(t)`, `OnShowRefresh(fn)` (ao abrir, e se tema/idioma/letra mudar com ela aberta),
  `Refresh()`, `Open()`, `Close()`, `Toggle()`, `ResetPosition()`, `AddHeaderButton(icon, tip, onClick)`,
  `SetHeaderRows(n)`, `SetPageAlpha(a)`.
- **Cabecalho com controles**: `SetHeaderRows(n)` (0 a 3; na montagem) abre `n` linhas de 26 px entre a moldura e o
  `body` e devolve `win.header2`; ponha os controles em `win.header2.rows[i]`. Elas continuam na tela quando a
  janela e minimizada. O `body` desce sozinho.
- **Opacidade**: `SetPageAlpha(a)` (0.5 a 1) mexe so na pagina, nunca em letra nem moldura. Sem chamar, a janela
  segue `ui.opacity`; `nil` volta a seguir.
- `ui.locked = true` trava arrastar (Window e Float) e redimensionar.

```lua
local win = Kit.Window("Main", "Encantador", 860, 600, { escClose = true })
win:AddHeaderButton("gear", "Ajustes", function() end)
win:OnShowRefresh(function(self) self.footer:SetText("Mercador: dado de 6 h") end)
win:Open()
```

```lua
local cab = Kit.Window("Cabecalho", "Com controles", 700, 400, { headerRows = 1 })
local controles = Kit.Flow(cab.header2.rows[1], 560)
controles:SetPoint("TOPLEFT")
controles:Add(Kit.Button(controles, "Anunciar", nil, 24, function() end))
cab:SetPageAlpha(0.8)
```

`Kit.Panel(parent, w, h, opts)`: a pagina sem a madeira, pra aba da casa de leiloes. `w, h` nil = ancore voce.
Campos `body`, `footer`; metodos `OnShowRefresh`, `Refresh`, `SetPageAlpha`. `opts`: `small` (cartao: beira fina,
margem 12, sem rodape, minimo 48 px), `bare` (sem fundo: so agrupa), `follow` (segue `ui.opacity`).

```lua
local panel = Kit.Panel(UIParent)
panel:SetPoint("TOPLEFT", 20, -20)
panel:SetPoint("BOTTOMRIGHT", UIParent, "TOPLEFT", 600, -420)
```

`Kit.Section(parent, title, w, h)`: caixa com faixa de titulo. Campos `body`, `note` (texto a direita),
`title`; `SetTitle(t)` (nil tira a faixa).

```lua
local sec = Kit.Section(win.body, "Regras", 250, 300)
sec:SetPoint("TOPRIGHT", 0, -40)
sec.note:SetText("3 ligadas")
```

## Organizar

`Kit.Stack(parent, gap)`: coluna. `:Add(widget, antes, recuo, pontaAPonta)` devolve o widget; `:Layout()`
depois de esconder/mostrar item; `.height`; `stack.onHeight = fn(h)`. Aceita texto do Kit.
`Kit.Flow(parent, w, gap)`: fila; o que nao cabe desce de linha. `:Add(widget)`, `:Layout()`. O widget e
criado com a propria fila como pai.
Os dois se arrumam sozinhos, com o tamanho final das pecas, na troca de letra, idioma e tema (depois do `Refresh` das
telas abertas). `Kit.Settle()` arruma todos na hora; trocou o texto de um botao fora disso, chame `:Layout()`.

```lua
local col = Kit.Stack(sec.body, 8)
local fila = Kit.Flow(sec.body, 228)
fila:Add(Kit.Button(fila, "Desencantar", nil, 26, function() end, nil, "primary"))
fila:Add(Kit.Button(fila, "Limpar", nil, 26, function() end, nil, "danger"))
col:Add(fila)
```

`Kit.Scroll(parent, w, h)`: area rolavel (Ajustes). `.content`, `:SetContentHeight(h)`, `:ScrollTo(y)`.

```lua
local area = Kit.Scroll(win.body, 300, 200)
area:SetPoint("BOTTOMLEFT")
local paginas = Kit.Stack(area.content, 8)
paginas.onHeight = function(h) area:SetContentHeight(h) end
```

`Kit.Rule(parent, alpha)`: fio horizontal; ancore as duas pontas.

```lua
local fio = Kit.Rule(win.body)
fio:SetPoint("TOPLEFT", 0, -34)
fio:SetPoint("TOPRIGHT", 0, -34)
```

## Texto e cor

`Kit.Text(parent, size, colorKey, justify, font)`: uma linha. `font = Kit.TITLE_FONT` pra titulo grande.
- `SetText(t)`, `SetFormattedText(f, ...)`, `SetColor(chave)`, `SetFontSize(n)`.
- `Fit(maxWidth)`: corta com reticencias e mostra o inteiro ao passar o mouse. Em linha de lista (ou botao com dica
  propria aberta) a dica da tela vem primeiro; o texto cortado so aparece se ela nao mostrar nada.
- `Shrink(piso)`: encolhe a letra ate caber na largura (padrao 0.78), depois corta.
- `Wrap(width)`: varias linhas. `OnDark()`: sombra, pra letra clara sobre peca escura.

Cor de link de item (`|cff1eff00`) e trocada por uma que se le no tema.

```lua
local nome = Kit.Text(win.body, 13, "gold")
nome:SetPoint("TOPLEFT", 0, -44)
nome:SetText("Essência Astral Maior")
nome:Fit(140)
```

`Kit.TextWidth(fs)` = largura do texto inteiro. `Kit.TextHeight(texto, tamanho, largura)` = altura dele quebrado em
linhas, ja com a letra do jogador (`""` = 0). `Kit.Fill(parent, cor, alpha, layer)` = textura de cor;
`t:SetFill(cor, alpha)` troca. `Kit.Edges(frame, cor, alpha, espessura)` = contorno.

```lua
Kit.Fill(sec.body, "card", 0.3):SetAllPoints()
```

## Botoes

`Kit.Button(parent, label, w, h, onClick, tip, kind)`; `onClick(self, botao)`.
- `kind`: `"primary"` (vinho, um por tela), `"normal"`, `"quiet"` (discreto), `"danger"`.
- `w = nil`: largura do texto, medida com a letra inteira; a letra nunca passa de 80% da altura do botao (a 160%, `h`
  20 usa letra 16). `h` padrao 24. `tip`: texto, lista ou funcao.
- `SetLabel`, `GetLabel`, `SetOn(bool)`, `IsOn`, `SetIcon(icon)`, `SetTip(titulo, linhas)` ou `SetTip(linhas)`,
  `SetOnClick(fn)`, `Enable/Disable/SetEnabled`. A dica aparece tambem com o botao desligado: diga o porque.

```lua
local buy = Kit.Button(win.body, "Comprar", nil, 26, function(self) self:Disable() end, "Compra um item por clique.", "primary")
buy:SetPoint("BOTTOMRIGHT")
```

`Kit.IconButton(parent, icon, size, tip, onClick)`: `SetIcon`, `SetOn`, `SetTip`. Nome da folha = medalhao
redondo; caminho ou numero = icone do jogo, quadrado.
Nomes: `gear up down close prev next coin bag book chat search clock chart star scale cart pouch scroll barrel
shield flask leaf ore spool home list filter eye lock gavel bell play check plus minus refresh trash user group
send wand sparkle trade pin pause stop sound help`. Em textura propria: `Kit.SetIcon(textura, icon, cor)`.

```lua
local ler = Kit.IconButton(win.body, "refresh", 22, "Ler de novo", function() end)
ler:SetPoint("RIGHT", buy, "LEFT", -8, 0)
```

`Kit.Link(parent, text, onClick, tip)`: acao secundaria; `SetLabel`; a altura (18) cresce com a letra. O que o jogador precisa achar
rapido vai em botao, nao em link.

```lua
Kit.Link(win.body, "Ver histórico", function() end):SetPoint("BOTTOM")
```

## Abas e grupo

`Kit.Tabs(parent, { { key=, label=, tip= }, ... }, onSelect)`: `Select(key, silencioso)` (chama
`onSelect(key)`; devolve false se nao existe ou esta desligada), `Selected()`, `SetBadge(key, texto|nil)`,
`SetEnabled(key, bool)`. Nenhuma vem escolhida: chame `Select`. Ancore as duas pontas pra ela saber a largura.

```lua
local tabs = Kit.Tabs(win.body, { { key = "comprar", label = "Comprar" }, { key = "fila", label = "Fila" } }, function(key) end)
tabs:SetPoint("TOPLEFT")
tabs:SetPoint("TOPRIGHT")
tabs:Select("comprar")
tabs:SetBadge("fila", 3)
```

`Kit.Segmented(parent, defs, get, set)`: `defs = { { value=, label=, tip= } }`; `Refresh()`, `SetEnabled(bool)`.

```lua
local filtro = "verde"
col:Add(Kit.Segmented(sec.body, { { value = "verde", label = "Verde" }, { value = "azul", label = "Azul" } },
    function() return filtro end, function(v) filtro = v end))
```

## Campos

Todos leem por `get()` e gravam por `set(v)`; `:Refresh()` le de novo. Se outra tela precisa saber,
o `set` emite `OPCAO`.

- `Kit.Check(parent, label, get, set, tip)`: `GetChecked`, `SetLabel`, `SetMaxWidth(w)` (quebra texto longo).
- `Kit.Slider(parent, label, min, max, step, get, set, fmt, opts)`: `fmt` = `"%d%%"` ou funcao; `opts`:
  `width`, `tip`, `onRelease = true` (grava so ao soltar: use no tamanho da janela). `GetValue`, `SetEnabled`.
- `Kit.Dropdown(parent, w, options, get, set, tip)`: `options` = lista ou funcao que devolve
  `{ { value=, label=, tip=, disabled=, header= } }`. `SetOptions`, `IsOpen`, `Close`; `Kit.CloseMenus()`.
- `Kit.EditBox(parent, w, h, opts)`: `GetValue()`, `SetValue(v)`, `SetPlaceholder(t)`, mais `GetText/SetText/
  SetFocus/ClearFocus`. `opts`: `numeric`, `decimal`, `money` (valor em cobre), `placeholder`, `multiline`,
  `maxLetters`, `onEnter(texto, valor)`, `onChange(texto, doJogador, valor)`, `onCommit(valor)` (Enter ou sair,
  so se mudou: o certo pra gravar opcao). Texto que nao se le fica com borda vermelha e, ao sair, volta ao
  ultimo valor bom. Vazio = `nil`.

```lua
local cfg = { on = true, pct = 20, q = 2, min = 5000 }
col:Add(Kit.Check(sec.body, "Só com lucro", function() return cfg.on end, function(v) cfg.on = v end))
col:Add(Kit.Slider(sec.body, "Lucro mínimo", 0, 100, 5, function() return cfg.pct end, function(v) cfg.pct = v end, "%d%%", { width = 228 }))
col:Add(Kit.Dropdown(sec.body, 228, { { value = 2, label = "Verdes" }, { value = 3, label = "Azuis" } }, function() return cfg.q end, function(v) cfg.q = v end))
local preco = col:Add(Kit.EditBox(sec.body, 120, 24, { money = true, placeholder = "Ex.: 1g 50s", onCommit = function(v) cfg.min = v end }))
preco:SetValue(cfg.min)
```

## Lista

`Kit.List(parent, opts)`: so cria as linhas que cabem (5.000 itens = as mesmas ~15 linhas).
- `opts.columns`: `{ key=, label=, width=, align=, sortable=, tip= }`; uma com `flex = true` fica com o resto.
  Extras: `pad` (recuo do texto, pra caber um icone), `descFirst` (primeiro clique = maior primeiro),
  `sortValue = function(item)`, `color`, `size`, `minWidth`.
- `opts`: `rowHeight` (24), `draw(row, item, i)`, `makeRow(row)`, `onClick(item, botao, row)`,
  `onEnter(item, row)`, `onLeave(item, row)`, `isSelected(item)`, `empty`, `sortKey`, `sortDesc`,
  `onSort(key, desc)`, `width`, `height`.
- Metodos: `SetItems(lista)` (copia: mudou a lista, chame de novo; mantem a rolagem), `Refresh()`,
  `SetSort(key, desc)`, `GetSort()`, `ScrollTo(i)`, `SetEmpty(t)`, `GetItems()`, `VisibleRows()`.
- **Altura variavel**: `rowHeight = function(item, largura) -> altura` (minimo 12). A lista rola por pixel, corta a
  linha na beira e mede de novo em `SetItems`, `Refresh`, tamanho, letra e idioma; rolar nao mede. Calcule com
  `Kit.TextHeight`, nunca com numero fixo de linhas. Colunas ganham `top = y` (distancia do alto, em vez do meio) e
  `wrap = true`; `row:Place(widget, key, align, dx, top)`; `list:ColumnWidth(key)`. O resto do cartao se cria em
  `makeRow` e se ajusta em `draw`, com `row:GetWidth()`. Ate uns milhares de itens a funcao pode ser simples; ela
  roda para todos.
- **Ordem**: sem `onSort` a lista ordena por `item[key]` (sem valor vai pro fim); com `onSort`, a tela
  ordena e chama `SetItems`.
- Linha: `row.item`, `row.index`, `row.cells[key]` (textos; cor volta ao padrao a cada desenho).
  `row:Place(widget, key, align, dx)` prende um widget a uma coluna. As linhas sao recicladas: em `draw`,
  defina sempre o estado inteiro, e em clique leia `row.item` na hora, nunca o item de quando criou.
- Sem `onEnter`, passar o mouse mostra o texto inteiro das celulas cortadas.

```lua
local list = Kit.List(win.body, {
    columns = {
        { key = "name", label = "Item", flex = true, pad = 26, sortable = true },
        { key = "profit", label = "Lucro", width = 80, align = "RIGHT", sortable = true, descFirst = true },
        { key = "buy", label = "", width = 76 },
    },
    sortKey = "profit", sortDesc = true, empty = "Nenhum item com lucro agora.",
    makeRow = function(row)
        row.icon = Kit.ItemIcon(row, 20)
        row:Place(row.icon, "name")
        row.buy = Kit.Button(row, "Comprar", 74, 20, function() local item = row.item end, nil, "primary")
        row:Place(row.buy, "buy")
    end,
    draw = function(row, item)
        row.icon:SetItem(item.id, item.count)
        row.cells.name:SetText(item.name)
        row.cells.profit:SetText(Kit.Signed(item.profit))
    end,
})
list:ClearAllPoints()
list:SetPoint("TOPLEFT", 0, -70)
list:SetPoint("BOTTOMRIGHT", -262, 210)
list:SetItems({ { id = 8183, name = "Arco de Precisão", profit = 5200, count = 1 } })
```

Cartoes com a mensagem inteira:

```lua
local titulo = function() return Kit.TextHeight("A", 13, 100) end
local pedidos = Kit.List(cab.body, {
    columns = { { key = "who", flex = true, top = 7, size = 13, color = "gold" }, { key = "age", width = 60, align = "RIGHT", top = 8 } },
    rowHeight = function(item, w) return 7 + titulo() + 4 + Kit.TextHeight(item.msg, 12, w - 16) + 8 end,
    makeRow = function(row) row.msg = Kit.Text(row, 12, "text"):Wrap() end,
    draw = function(row, item)
        row.cells.who:SetText(item.who)
        row.cells.age:SetText(item.age)
        row.msg:ClearAllPoints()
        row.msg:SetPoint("TOPLEFT", 8, -(11 + titulo()))
        row.msg:SetWidth(row:GetWidth() - 16)
        row.msg:SetText(item.msg)
    end,
})
pedidos:SetAllPoints()
pedidos:SetItems({ { who = "Ana Maria", age = "40 s", msg = "lf ench stam bracer and crusader, have mats, pst" } })
```

## Item, dica, estado, avisos

`Kit.ItemIcon(parent, size)`: `SetItem(idOuLink, count)` (espera o item carregar; `nil` limpa), `.link`.
Dica do jogo ao passar o mouse, Shift = link no chat, Ctrl = provador, `icon.onClick = fn(self, botao)`.

```lua
local ic = Kit.ItemIcon(win.body, 28)
ic:SetPoint("BOTTOMRIGHT", buy, "TOPRIGHT", 0, 8)
ic:SetItem(8183, 5)
```

`Kit.Tooltip(owner, title, lines)`: `lines` = texto, lista (um item pode ser `{ esquerda, direita }`) ou
funcao, lida a cada vez. Chamar de novo troca; `Kit.Tooltip(owner)` tira.

```lua
Kit.Tooltip(sec, "Regras", function() return { "O que entra na lista.", { "Lucro mínimo", Kit.Money(cfg.min) } } end)
```

`Kit.Empty(parent, text, buttonLabel, onClick)`: centralizado; `SetText`, `.button`, `SetShown`.
`Kit.Bar(parent, w, h)`: `Set(fracao, texto)`. `Kit.Tag(parent)`: `Set(texto, cor)`.

```lua
Kit.Empty(panel.body, "Nenhuma leitura ainda.", "Ler a casa de leilões", function() end)
col:Add(Kit.Bar(sec.body, 228, 16)):Set(0.42, "8 de 19")
col:Add(Kit.Tag(sec.body)):Set("Vale", "green")
```

`Kit.Toast(text, kind)`: `"ok"`, `"warn"`, `"error"`. Ate 3 por vez, 4 s; o quarto tira o mais velho.
`Kit.Money(cobre)` e `Kit.Signed(cobre)`: texto colorido; `nil` = `"?"`. A cor e a do tema na hora: monte em
`draw` ou `OnShowRefresh`.

```lua
Kit.Toast("Item comprado", "ok")
win.footer:SetText("Hoje: " .. Kit.Signed(125000))
```

`Kit.CheckLayout(frame)`: lista de textos com o que esta cortado, fora do quadro ou encavalado. Corte
previsto (`Fit`, celula de lista) nao conta.

```lua
for _, problema in ipairs(Kit.CheckLayout(win)) do print(problema) end
```

## Arte

`Art/`: `Frame` (moldura recortada em pecas), `Page`, `PageDark`, `Buttons`, `Icons`, `BtnRound`. Geradas por
`Art/make_art.py` a partir da arte do Mercador; o Kit nao precisa do Mercador instalado. Arquivo que faltar
vira cor chapada. Arquivo novo so aparece reiniciando o jogo.

## Temas do jogador: `Kit.AddTheme(key, palette)`

Devolve `true, corrigidas` (lista de chaves mudadas pra dar leitura) ou `false` (nome vazio, tema de fabrica,
palette que nao e tabela). `palette[chave] = { r, g, b }` para qualquer chave de `Kit.PALETTE`; o que faltar ou
vier torto sai de `palette.base` (`"livro"`/`"noite"`; sem base, o tema em uso, e ela fica anotada na propria
tabela). `palette.label` = nome na lista.
- Letra contra `bg` e `card` abaixo de 4.5:1 e escurecida (ou clareada) so o necessario; `card` do lado oposto
  do `bg` e trazido pra perto; `primary` escurece ate a letra clara ler. A tabela do jogador fica como ele fez.
- Registrar de novo troca; sendo o tema em uso, repinta na hora e emite `TEMA`.
- `primary` pinta as pecas lisas (grupo, escolha aberta); a placa vinho dos botoes e imagem e nao muda.
- O tema `"custom"` existe sempre: o KitExtra registra com `NS.DB().ui.customTheme` ao entrar (vazio = copia do
  tema em uso). No editor: gravar a cor na tabela e chamar `AddTheme` de novo.

```lua
local own = NS.DB().ui.customTheme
own.text = { 0.8, 0.7, 0.5 }
local certo, corrigidas = Kit.AddTheme("custom", own)
if certo and #corrigidas > 0 then win.footer:SetText("Ajustei para dar leitura: " .. table.concat(corrigidas, ", ")) end
```

# KitExtra (UI/KitExtra.lua)

Mesma tabela `NS.Kit`, carrega logo depois do Kit. Opcoes que declara: `ui.sizes`, `ui.customTheme`, `ui.minimized`.

## Perguntar, menu, copiar

`Kit.Ask(button, question, seconds, onYes)`: confirma no proprio botao. Chamar **dentro do clique**. O 1o clique
troca o texto e devolve `false`; outro, entre 0,5 s e `seconds` (3), roda `onYes` e devolve `true`. Pergunta
diferente no mesmo botao recomeca: em linha de lista, ponha o nome do item na pergunta (as linhas sao recicladas).
Botao so de icone pergunta por aviso. O que nao tem volta pede `NS.Confirm`.

```lua
local limpar = Kit.Button(win.body, "Limpar", nil, 24)
limpar:SetPoint("BOTTOMRIGHT", -200, 0)
limpar:SetOnClick(function(self) Kit.Ask(self, "Limpar mesmo?", 3, function() list:SetItems({}) end) end)
```

`Kit.Menu(owner, rows)`: `rows` = lista ou funcao; linha `{ label=, onClick=, disabled=, title=, checked=, tip= }`;
`false` no meio e pulado (`cond and { ... }`). Menu do jogo quando existe; senao, ou com controle, o do Kit
(chamar de novo no mesmo dono fecha). Devolve `false` se nao ha linha.

```lua
ler:HookScript("OnMouseDown", function(self, botao)
    if botao == "RightButton" then
        Kit.Menu(self, { { label = "Ana Maria", title = true }, { label = "Convidar", onClick = function() end },
            { label = "Favorita", checked = true, onClick = function() end } })
    end
end)
```

`Kit.CopyBox(title, text)`: janela com o texto marcado; so leitura; devolve a janela (uma so, reaproveitada).

```lua
Kit.CopyBox("Lista de compras", "4x Pó de Ilusão"):Close()
```

## Campos

`Kit.KeyBox(parent, bindingName)`: 190x24. Clicar e apertar a tecla (ou botao do meio/lateral do mouse); Esc
cancela; o x tira. Tecla ocupada pergunta antes. Fora de combate so. `:GetKey()`, `:SetKey("CTRL-F")` (`""` limpa),
`:Refresh()`. Grava no conjunto de teclas atual: "so este personagem" e da tela (`SaveBindings(2)` antes).

```lua
local teclas = Kit.Window("Teclas", "Teclas", 460, 420, { resizable = { 420, 300, 700, 600 } })
local linhas = Kit.Stack(teclas.body, 10)
linhas:Add(Kit.KeyBox(teclas.body, "ENCANTADOR_DESENCANTAR"))
```

`Kit.Chips(parent, w, opts)`: etiquetas que quebram de linha. `opts.items` = funcao (ou lista) de
`{ { key=, label=, tip=, bad= } }`; `onRemove(key)` poe o x; `onAdd(texto)` poe a caixa no fim (devolver `false`
deixa o texto la, pra corrigir); `placeholder`; `onHeight(h)`: dentro de um Stack, chame `stack:Layout()`.
Depois de tirar ou por, ela relê `items` sozinha. `:Refresh()`, `.input`.

```lua
local palavras = { "lf", "wtb" }
linhas:Add(Kit.Chips(teclas.body, 380, {
    items = function()
        local out = {}
        for i, p in ipairs(palavras) do out[i] = { key = i, label = p } end
        return out
    end,
    onRemove = function(i) table.remove(palavras, i) end,
    onAdd = function(texto) palavras[#palavras + 1] = texto end,
    onHeight = function() linhas:Layout() end,
}))
```

`Kit.Suggest(editBox, search, onPick)`: `search(texto)` -> `{ { value=, label= } }` (mostra 8), so quando o jogador
digita. Enter pega a primeira, Esc fecha, clique vale. Poe o `label` na caixa e chama `onPick(value, label)` (que
pode limpar com `SetValue(nil)`). Devolve `{ IsOpen, Close, Update }`. Uma por caixa.

```lua
local busca = linhas:Add(Kit.EditBox(teclas.body, 220, 24, { placeholder = "Encantamento" }))
Kit.Suggest(busca, function(texto) return { { value = 20034, label = "Crusader" } } end, function(id) busca:SetValue(nil) end)
```

`Kit.Swatch(parent, get, set, label)`: quadrado (abre o seletor do jogo; cancelar volta) + R, G, B de 0 a 255.
`get()` -> `{ r, g, b }` de 0 a 1; `set({ r, g, b })`. `:Refresh()`, `:SetEnabled(bool)`. Reserve uns 330 px por
causa da letra a 160% (`SetWidth` muda).

```lua
linhas:Add(Kit.Swatch(teclas.body, function() return Kit.C.text end, function(cor) own.text = cor end, "Letra"))
```

## Janela

`Kit.Splitter(parent, get, set, onMove)`: barra de 8 px entre colunas; a tela a ancora. `get()` -> `valor, minimo,
maximo` (lidos ao comecar); `onMove(v)` enquanto arrasta; `set(v)` ao soltar. Quem esta a direita da barra e
crescer pra esquerda inverte a conta no proprio `get/onMove`.

```lua
local largura = 230
local barra = Kit.Splitter(win.body, function() return largura, 210, 420 end, function(v) largura = v end, function(v) end)
barra:SetPoint("TOPRIGHT", sec, "TOPLEFT", -2, 0)
barra:SetPoint("BOTTOMRIGHT", sec, "BOTTOMLEFT", -2, 0)
```

`Kit.Resizable(win, key, minW, minH, maxW, maxH, onSize)`: alca no canto; salva `ui.sizes[key]`; `onSize(w, h)` no
maximo a cada 0,05 s. Tamanho salvo torto ou maior que a tela e contido. Nao funciona minimizada, com `ui.locked`
nem em combate (janela protegida).
`Kit.Minimize(win, on)`: so a faixa do titulo, canto de cima a esquerda parado; `win.minimized`. Some tudo que
estiver em `win.body`; os botoes de `AddHeaderButton` e as linhas de `SetHeaderRows` ficam. Salva `ui.minimized` so para a janela `"Main"` (ela
chama `Kit.Minimize(win, NS.DB().ui.minimized)` ao abrir). Devolve `false` se o combate impediu.

```lua
Kit.Resizable(win, "main", 780, 420, 1600, 1000, function(w, h) list:Refresh() end)
Kit.Minimize(win, true)
Kit.Minimize(win, false)
```

`Kit.ProxyEscape(name, isActive, onEscape)`: Esc em janela com botao seguro (que nunca usa `escClose`).
`isActive()` = o Esc deve agir agora? `onEscape()` fecha ou minimiza. **Chamar `:Sync()`** do que ela devolve quando
a janela abre, fecha, minimiza ou a opcao muda. O Kit ja cuida de: combate, controle, Alt+Z, janelas pequenas
primeiro, e um Esc por janela quando ha duas. Em teste, `T.flush()` depois de cada Esc.

```lua
local esc = Kit.ProxyEscape("EncantadorEsc", function() return win:IsShown() and not win.minimized end, function() win:Close() end)
win:HookScript("OnShow", function() esc:Sync() end)
win:HookScript("OnHide", function() esc:Sync() end)
esc:Sync()
```

`Kit.Float(name, w, h, opts)`: quadro pequeno arrastavel, com o lugar em `ui.pos[name]` (o nome como veio, sem
prefixo). `opts`: `title`, `close = true`, `point = { "TOP", x, y }` (lugar de fabrica), `strata`, `bare = true` (sem
fundo: carrega uma pilha de cartoes). Campos `body`, `title`; metodos `Open/Close/Toggle`, `SetTitle`,
`OnShowRefresh`, `ResetPosition`, `AddHandle(quadro)` (outro quadro que tambem arrasta o conjunto), `SetPageAlpha`.
Fica preso pelo alto: mudar a altura cresce pra baixo. **Nunca por botao seguro dentro** (ele abre, fecha e anda em
combate): o Kit registra um erro se houver.

```lua
local ouro = Kit.Float("GoldHour", 230, 110, { title = "Ouro por hora", close = true, point = { "TOPRIGHT", -200, -20 } })
Kit.Text(ouro.body, 16, "gold"):SetPoint("TOPLEFT")
ouro:Open()
local pilha = Kit.Float("Popup", 340, 220, { bare = true, point = { "TOP", 0, -120 } })
local cartoes = Kit.Stack(pilha.body, 6)
cartoes:Add(pilha:AddHandle(Kit.Panel(pilha.body, 340, 100, { small = true })))
```

`Kit.Away(win, getOn, getAlpha)`: a janela esmaece com o mouse longe. Sem as funcoes usa `ui.awayOn` e `ui.away`
(0.1 a 1; so vale abaixo da opacidade normal). Sem relogio com a opcao desligada ou a janela escondida. Fica inteira
enquanto se escreve numa caixa dela, com menu aberto, redimensionando e com controle. Reage ao sinal `OPCAO`; com funcoes
proprias, chame `:Sync()` do que ela devolve.

```lua
Kit.Away(win)
```

**Botao seguro com a cara do Kit**: o seguro e invisivel e fica por cima de um `Kit.Button` sem mouse.

```lua
local seguro = CreateFrame("Button", nil, win.body, "SecureActionButtonTemplate")
seguro:SetSize(150, 26)
seguro:SetPoint("BOTTOMLEFT", 320, 40)
local pele = Kit.Button(win.body, "Desencantar", 150, 26, nil, nil, "primary")
pele:SetPoint("BOTTOMLEFT", 320, 40)
pele:EnableMouse(false)
seguro:SetFrameLevel(pele:GetFrameLevel() + 1)
Kit.Tooltip(seguro, "Desencantar", "Um clique, um item.")
seguro:HookScript("OnEnter", function() pele.hot = true pele:Skin() end)
seguro:HookScript("OnLeave", function() pele.hot = false pele:Skin() end)
```

`Kit.ResetAll()`: lugar, tamanho, escala e minimizado de todas as janelas do Kit e lugar dos Floats; a protegida espera
o combate acabar. Larguras de coluna e outras dobras sao da tela dona delas.

```lua
Kit.ResetAll()
```

## Atualizar e agrupar

`Kit.Queue(screen)`: junta pedidos, uma atualizacao a cada 0,1 s e so visivel. `screen` = modulo com `Refresh()` e
`frame` (escondido, atualiza quando aparecer) ou `IsShown()`; um quadro com `:Refresh()`; ou uma funcao.

```lua
local Tela = { frame = win.body, Refresh = function() list:Refresh() end }
NS.Listen("BOLSAS", function() Kit.Queue(Tela) end)
```

`Kit.Groups(items, groups)`: lista plana pra `Kit.List`. Grupo: `{ key=, label=, test = fn(item), folded=, always= }`;
sem `test` entra o item com `item.group == key`; o primeiro que aceita fica. Linha de titulo: `{ header=, key=,
count=, folded= }`. Trate `item.header` em `draw`, `onClick` e `onEnter`. Nao use `sortKey` nessa lista: ordene antes.

```lua
local todos = { { name = "Ana", ativo = true }, { name = "Caio" } }
list:SetSort(nil)
list:SetItems(Kit.Groups(todos, {
    { label = "CLIENTES", test = function(c) return c.ativo end },
    { label = "PEDIDOS", test = function(c) return not c.ativo end },
}))
```
