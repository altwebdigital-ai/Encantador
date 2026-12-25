# Screens: contract between UI/Main and the pages (coordinator)

`docs/arq/60-ui.md` says what each screen shows and calls. This file fixes how the pieces plug together, so that four builders can write the screens at the same time. `docs/arq/kit.md` is the authority for the kit; `docs/arq/PENDENCIAS.md` lists facts about the real modules.

## Pages of the main window

| Key (`ui.page`) | Tab label | Module table | File |
|---|---|---|---|
| pedidos | Pedidos | `NS.UI.Orders` | UI/Orders.lua |
| desencantar | Desencantar | `NS.UI.DE` | UI/DE.lua |
| encantar | Encantar | `NS.UI.Enchant` | UI/Enchant.lua |
| compras | Compras | `NS.UI.Shop` | UI/Shop.lua |
| historico | Histórico | `NS.UI.History` | UI/History.lua |
| mensagens | Mensagens | `NS.UI.Messages` | UI/Messages.lua |
| opcoes | Opções | `NS.UI.Options` | UI/Options.lua |

Every file starts with the usual header plus `NS.UI = NS.UI or {}`. Main finds a page at run time by this table (`NS.UI[name]`); a page whose table or `Build` is missing shows "esta tela ainda não existe" and the others keep working.

### What a page module provides
- `Page.Build(parent) -> frame` (required). Called once, the first time the page is shown, by Main inside `NS.Safe`. `parent` is the page area (a plain frame under the tabs). The page creates ONE root frame with `SetAllPoints(parent)` and returns it. It must not create anything at file load.
- `Page.Refresh()` (required). Redraws everything from the modules. Safe to call before `Build` (does nothing) and when hidden.
- `Page.Show(sub, arg)` (optional). Called every time the page becomes visible; `sub` = sub-tab key or nil (then the page uses `ui.sub[pageKey]`), `arg` = what to select (customer key, option key, item link...).
- `Page.Hide()` (optional). Called when another page takes its place or the window closes.
- `Page.Badge() -> number or nil` (optional). Number shown on the tab (requests waiting, items in the queue, missing materials). Main asks on `PEDIDOS`, `FILA`, `COMPRAS`, `BOLSAS` (debounced).
- `Page.OnSize(w, h)` (optional). After the window was resized (at most once per 0.05 s).
- `Page.Card() -> { title, lines = { ... } }` (optional). Text of the first-use card of that page (UI/News draws it).

Pages listen to signals themselves and call `Kit.Queue(Page)` (coalesced, only when visible; a hidden page refreshes when shown).

### What Main provides
- `NS.Toggle(page)`, `Main.Open(page, sub, arg)`, `Main.Close()`, `Main.IsShown()`, `Main.Minimize(on)`, `Main.Reset()`, `Main.OpenSetting(key)` (= `Main.Open("opcoes", nil, key)`), as in `60-ui.md` section 2.
- `Main.Page() -> key` of the page on screen (nil when closed); `Main.Window() -> the Kit.Window or nil`; `Main.Area() -> width, height` of the page area (before the first build: the default 960x640 window gives about 920 x 500).
- Main never reaches inside a page.

## Shared pieces
- `NS.UI.Recipes.Build(parent, opts) -> column` (UI/Recipes.lua, `60-ui.md` section 4): the recipe column used by Pedidos and Encantar; `column:Refresh()`, `column:SetFilter(...)`, `opts.onClick(recipe, button, modifiers)`, `opts.onHover(recipe or nil)`. Its builder documents the exact `opts` in the file header; the Encantar page builder reads that header.
- Separate windows (not pages): `NS.UI.QueueWindow` (`Toggle()`, `Open()`, `Close()`, `IsShown()`), `NS.UI.TradeBar`, `NS.UI.Popup` (`Push(card)`), `NS.UI.GoldHour` (`Toggle()`), `NS.UI.News` (`Open()`), `NS.UI.AHTab` (`Open()`), `NS.UI.Minimap`, `NS.UI.Tooltip` (`Lines(link, context)`, `Install()`).
- Options: every option of every module is declared once in `Options.DEF` (UI/Options.lua) from the tables in `00-visao.md` section 2 and the module specs; a control bound to an option writes the saved value and emits `OPCAO(section, key)`. Other screens that show a quick toggle for an option write the same key and emit the same signal.

## Tests every screen builder writes (`tests/t_ui_<group>.lua`)
Load the real modules (all of them exist; if one fails to load at the moment you test, fake only that one). For each screen:
1. Build it with empty data: no error, the empty state has a text and a button.
2. Fill the modules with realistic data (use their public functions, not their saved tables), refresh: the rows show the right texts and numbers (check through the kit's test helpers, see `tests/t_kit.lua`).
3. Click every button and row action the way `tests/t_kit.lua` does and check that the right module function was called with the right arguments (wrap the function), and that destructive ones asked first (`T.popups`).
4. Switch language to "en" (`NS.DB().ui.lang = "en"` + signal `IDIOMA`), theme to "noite", font scale to 1.6: refresh without error; `Kit.CheckLayout` reports no overlap and no text outside its box.
5. Corrupted saved data and a module returning nil where a table is expected: the screen shows its empty/error state and does not raise.
6. In combat (`T.combat = true`): no protected call (the mock raises on `SetAttribute`), screens with secure buttons do not open or close.
