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
| `Kit.OnPaint(obj, fn)` | pintura propria: roda agora e a cada tema |

Opcoes salvas em `NS.DB().ui`: `theme, scale, fontScale, clickSound, pos`. Quem mudar direto no banco
emite `NS.Emit("OPCAO", "ui", chave)` e o Kit aplica.

## Janela

`Kit.Window(name, title, w, h, opts)`: nasce escondida, arrasta pelo titulo, posicao salva por nome.
Ctrl + roda no titulo = tamanho; Shift + roda = letra.
- `opts`: `escClose`, `strata` ("MEDIUM"), `icon` (textura do medalhao), `medal = false` (janela pequena, ate
  uns 400 px), `noFooter`, `x`, `y` (posicao inicial a partir do centro).
- Campos: `body`, `footer` (texto), `title`, `close`, `bodyWidth`, `bodyHeight` (medidas iniciais).
- Metodos: `SetTitle(t)`, `OnShowRefresh(fn)` (ao abrir, e se tema/idioma/letra mudar com ela aberta),
  `Refresh()`, `Open()`, `Close()`, `Toggle()`, `ResetPosition()`, `AddHeaderButton(icon, tip, onClick)`.

```lua
local win = Kit.Window("Main", "Encantador", 860, 600, { escClose = true })
win:AddHeaderButton("gear", "Ajustes", function() end)
win:OnShowRefresh(function(self) self.footer:SetText("Mercador: dado de 6 h") end)
win:Open()
```

`Kit.Panel(parent, w, h)`: a pagina sem a madeira, pra aba da casa de leiloes. `w, h` nil = ancore voce.
Campos `body`, `footer`; metodos `OnShowRefresh`, `Refresh`.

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
- `Fit(maxWidth)`: corta com reticencias e mostra o inteiro ao passar o mouse.
- `Shrink(piso)`: encolhe a letra ate caber na largura (padrao 0.78), depois corta.
- `Wrap(width)`: varias linhas. `OnDark()`: sombra, pra letra clara sobre peca escura.

Cor de link de item (`|cff1eff00`) e trocada por uma que se le no tema.

```lua
local nome = Kit.Text(win.body, 13, "gold")
nome:SetPoint("TOPLEFT", 0, -44)
nome:SetText("Essência Astral Maior")
nome:Fit(140)
```

`Kit.TextWidth(fs)` = largura do texto inteiro. `Kit.Fill(parent, cor, alpha, layer)` = textura de cor;
`t:SetFill(cor, alpha)` troca. `Kit.Edges(frame, cor, alpha, espessura)` = contorno.

```lua
Kit.Fill(sec.body, "card", 0.3):SetAllPoints()
```

## Botoes

`Kit.Button(parent, label, w, h, onClick, tip, kind)`; `onClick(self, botao)`.
- `kind`: `"primary"` (vinho, um por tela), `"normal"`, `"quiet"` (discreto), `"danger"`.
- `w = nil`: largura do texto. `h` padrao 24. `tip`: texto, lista ou funcao.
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

`Kit.Link(parent, text, onClick, tip)`: acao secundaria; `SetLabel`. O que o jogador precisa achar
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
