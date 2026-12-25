# 00 - Overview

Encantador = one add-on for selling enchants, enchanting own items, disenchanting, and buying cheap items to disenchant. This file is the map; each module is specified in 10..60 (the screen pieces already built are in `kit.md`); decisions and open questions are in 99.

Contents: 1 file list, 2 saved data, 3 signals, 4 dependencies, 5 secure buttons / key bindings / slash commands, 6 coverage matrix, 7 client facts to verify in game, 8 build order.

---

## 1. Files in load order

| # | File | Table | Spec | Purpose |
|---|---|---|---|---|
| 1 | Core.lua | NS | - | core (coordinator) |
| 2 | Data/Mats.lua | NS.Mats | 10 | enchanting materials |
| 3 | Data/DETable.lua | NS.DETable | 10 | Classic disenchant tables |
| 4 | Data/Enchants.lua | NS.Enchants | 10 | optional catalogue seed (own client harvest) |
| 5 | Data/Vocab.lua | NS.Vocab | 10 | chat vocabulary, towns, language packs |
| 6 | Sound.lua | NS.Sound | 10 | sounds, volume, AFK profile |
| 7 | ChatTab.lua | NS.ChatTab | 10 | own chat tab |
| 8 | Prices.lua | NS.Prices | 10 | prices |
| 9 | Bags.lua | NS.Bags | 10 | bag index |
| 10 | Prof.lua | NS.Prof | 10 | profession, recipes, favourites, limits |
| 11 | DE/Value.lua | NS.DE | 20 | expected value, verdict |
| 12 | DE/Learn.lua | NS.Learn | 20 | real results |
| 13 | DE/Guard.lua | NS.Guard | 20 | what must not be disenchanted |
| 14 | DE/Queue.lua | NS.Queue | 20 | queue and secure button |
| 15 | AH/Scan.lua | NS.Scan | 30 | find and buy items to disenchant |
| 16 | AH/Shop.lua | NS.Shop | 30 | shopping list of materials |
| 17 | Svc/People.lua | NS.People | 40 | names, ignore list |
| 18 | Svc/City.lua | NS.City | 40 | towns, location |
| 19 | Svc/Match.lua | NS.Match | 40 | text -> enchants |
| 20 | Svc/Msg.lua | NS.Msg | 40 | templates, send queue |
| 21 | Svc/Orders.lua | NS.Orders | 40 | customers and orders |
| 22 | Svc/Group.lua | NS.Group | 40 | invites, joins, welcome |
| 23 | Svc/Who.lua | NS.Who | 40 | /who lookups |
| 24 | Svc/Chat.lua | NS.Chat | 40 | chat listening and evaluation |
| 25 | Svc/Answers.lua | NS.Answers | 40 | ! commands, questions, prices |
| 26 | Svc/Mage.lua | NS.Mage | 40 | portals, food and water |
| 27 | Svc/Ledger.lua | NS.Ledger | 40 | payments, gold per hour, thanks |
| 28 | Svc/Trade.lua | NS.Trade | 40 | trade window |
| 29 | Svc/Stats.lua | NS.Stats | 40 | statistics |
| 30 | Svc/Log.lua | NS.Log | 40 | conversations |
| 31 | Svc/Ads.lua | NS.Ads | 40 | advertisements |
| 32 | Svc/Mark.lua | NS.Mark | 40 | raid icon |
| 33 | Svc/Menu.lua | NS.Menu | 40 | right-click menu |
| 34 | Svc/Highlight.lua | NS.Highlight | 40 | chat highlight |
| 35 | Svc/Relay.lua | NS.Relay | 40 | LayerCake relay |
| 36 | Enchant/Apply.lua | NS.Apply | 50 | apply enchants |
| 37 | Enchant/Convert.lua | NS.Convert | 50 | essence conversion |
| 38 | Enchant/Craft.lua | NS.Craft | 50 | crafting page |
| 39 | Import.lua | NS.Import | 10 | data of the three old add-ons |
| 40 | UI/Kit.lua | NS.Kit (and `NS.UI = NS.UI or {}`) | kit.md | screen pieces |
| 40b | UI/KitExtra.lua | NS.Kit (adds pieces) | 60 | menu, copy box, key box, chips, suggestions, splitter, resize, escape proxy |
| 41 | UI/Tooltip.lua | NS.UI.Tooltip | 20 + 60 | item tooltip lines |
| 42 | UI/Main.lua | NS.UI.Main | 60 | main window |
| 43 | UI/Recipes.lua | NS.UI.Recipes | 60 | recipe column |
| 44 | UI/Orders.lua | NS.UI.Orders | 60 | page Pedidos |
| 45 | UI/DE.lua | NS.UI.DE | 60 | page Desencantar |
| 46 | UI/QueueWindow.lua | NS.UI.QueueWindow | 60 | small disenchant window |
| 47 | UI/Enchant.lua | NS.UI.Enchant | 60 | page Encantar |
| 48 | UI/Shop.lua | NS.UI.Shop | 60 | page Compras |
| 49 | UI/AHTab.lua | NS.UI.AHTab | 60 | auction house tab |
| 50 | UI/TradeBar.lua | NS.UI.TradeBar | 60 | trade bar |
| 51 | UI/Popup.lua | NS.UI.Popup | 60 | popups |
| 52 | UI/History.lua | NS.UI.History | 60 | page Histórico |
| 53 | UI/Messages.lua | NS.UI.Messages | 60 | page Mensagens |
| 54 | UI/Options.lua | NS.UI.Options | 60 | page Opções |
| 55 | UI/Minimap.lua | NS.UI.Minimap | 60 | minimap and compartment |
| 56 | UI/GoldHour.lua | NS.UI.GoldHour | 60 | gold per hour window |
| 57 | UI/News.lua | NS.UI.News | 60 | what's new, first-use cards, version notice |

Also `Bindings.xml` (section 5, loaded by the game by itself, not listed in the .toc) and the .toc: `SavedVariables: EncantadorDB`, `SavedVariablesPerCharacter: EncantadorCharDB`, `OptionalDeps: Mercador, Auctionator, Enchanting4Ever, ProEnchanters, DisenchanterPlus` (so that their data is loaded before ours), `AddonCompartmentFunc*` = the three globals of UI/Minimap. All owned by the coordinator.

A file missing or broken must not stop the others: modules check `NS.X and NS.X.Fn` only for modules loaded AFTER them or optional; everything else may assume the table exists.

---

## 2. Saved data

Rules: see the top of `10-base.md` (free maps `{}`, seeded lists, no nil defaults, server time only). Account = `EncantadorDB`, character = `EncantadorCharDB`.

### 2.1 Account sections

| Section | Keys: type = default |
|---|---|
| ui | lang "pt"; theme "livro"; customTheme {}; scale 1; scaleAuto false; fontScale 1; clickSound true; opacity 1; awayOn false; away 0.5; locked false; esc "fecha"; tips true; hints true; hideCombat true; pos {}; sizes {}; minimized false; page "pedidos"; colLeft 230; colMid 330; slotsFolded false; sub {}; closed {}; saved {} (options remembered by "desligar tudo") |
| minimap | angle 215; hide false |
| gph | on false |
| news | auto true; seen ""; tip 0; version true |
| sound | on true; volume 100; pedido true; entrou true; troca false; achado true; pronto true; clique true; choice {}; afkVolume 60; afk false; saved {} |
| prices | manual {}; seen {}; vendor {}; useMercador true; useAuctionator true; useAux true; useVendor true; baitPct 50 |
| catalogo | recipes {} |
| altoValor | list {} |
| de | keepMats false; tip true; tipAll true; tipKey "nenhuma"; tipTitle true; tipIlvl true; tipID false; tipExpected true; tipPrices true; tipRange false; tipValue true; tipVerdict true; tipReal true; tipDist false; tipSources true; tipMax 5; tipZero true |
| learn | on true; weight 30; rows {}; items {}; since 0 |
| guard | q2 true; q3 true; q4 false; onlyBound false; boe "vale"; sets true; upgrade true; enchanted true; betterAH true; margin 20; maxIlvl 0; confirmEpic true; confirmValue 50000; never {}; keep {}; cant {} |
| fila | on true; auto false; snooze 5; order "seguro"; chat true |
| ah | q2 true; q3 true; q4 false; weapon true; armor true; minProfit 2000; minROI 20; maxPrice 0; maxLoss 100; minSales 0; maxStockDays 0; quoteSeconds 8; budget 0; pages 30; perMinute 60; sound true; tab true; view "achados"; sortKey "profit"; sortDesc true; list {}; bought {}; lastScan {} |
| shop | provider "auto"; lists {} |
| words | seeded 0; trigger {}; invite {}; filter {}; specific {}; aliases {}; genCity true; genUnlearned true; genLinks false; genLearned true; genFav false |
| svc | chSay true; chYell true; chWhisper true; chTrade true; chGeneral true; chLFG true; chDefense true; chServices true; chWorld false; chOther false; general true; strict "normal"; alert true; inInstance false; hideCities true; town "off"; autoFill false; autoAsked false; jobFromTrade true; lifetime 10; dedupe 60; keepHours 12; useTarget true; tradeTop true; sort "novos"; maxParty 5; bypassMax false; toRaid false; inviteDelay 0; msgDelay 0; reinvite 3; trimRealm false; inviteWhisper true; favOnly false; autoGeneral false; skipCities false; cityCheck false; minLevelOn false; minLevel 60; warnNoMatch true; invWord true; welcome true; welcomeManual true; welcomeWhisper false; welcomeHelp false; orderOnJoin true; delayOrder false; accept false; acceptOnly true; popup true; popupOpen false; popupSeconds 20; popupNewest true; popupWhisper false |
| hl | on true; all false; color 1; text 1; bar true; alpha 0.35; block 14; icon 14 |
| msg | text {}; plainMats false; plainEnchants false; lower false; onePerLine false; whisperMats false; shortMoney true; gap 3; spamWarn true; greetBook true |
| msgPag | thanks true; emote "THANK"; route "sussurro"; debounce 7 |
| answers | cmds false; cmdsGroup false; cmdsOwn true; commands {}; seeded 0; on false; whisper true; party true; guild false; whisperReply true; invite false; addOrder false; delay 0; stdPrice ""; prices {}; words {preco={}, mats={}, pode={}}; common {preco=true, mats=true, pode=true} |
| people | permanent false; useGlobal false; ignored {}; temp {} |
| ledger | log {}; nextId 1 |
| historico | orders {}; n 0 |
| log | on true; max 600; keep false; clearOnClose true |
| trade | bar true; count 8; folded false; panel true; whenOff true; useMine false; expense false; announce false; autoOrder true; debug false |
| apply | source "ambos"; q1 false; q2 true; q3 true; q4 true; onlyMats false; d1 true; d2 true; d3 true; d4 true; confirmReplace true; confirmTrade true; autoConfirm true; warnGrey true; openWith false; closeGame true |
| convert | on true |
| mark | icon 0; customers true; float true; pos {} |
| menu | on true |
| relay | on true |
| import | done {} |

### 2.2 Per-character sections

| Section | Keys: type = default |
|---|---|
| estado | mode "sempre"; autoInvite false; pause false; autoSync true; useChatTab false; city "" |
| prof | recipes {}; skill 0; max 0; stale false; book ""; alt {}; readAt 0 |
| fav | list {} |
| oculto | list {} |
| limites | list {} |
| pedidos | open {}; selected ""; last 0 |
| sessao | start 0; gold 0; spent 0; hourStart 0; hourGold 0; served {}; paying {}; seen 0 |
| conversas | lines {} |
| filaChar | paused false; skip {}; log {}; total {n=0, worth=0, cost=0}; since 0 |
| compras | list {}; useBags true |
| ads | fromFav true; lfw false; auto true; channels {}; cooldown 90; last {} |
| mage | on true; autoPortal false; autoFood false; offDest {}; offDish {} |
| oficio | lines {}; fav {}; line 333; showAll false |
| abaChat | lines {}; closed false |

Record shapes: order in 40 section 5; payment in 40 section 11; purchase and list entry in 30 section 1.1; learn rows in 20 section 2.

"Fresh login" = `PLAYER_ENTERING_WORLD` with `isInitialLogin` true. Cleared then: `people.temp`, `filaChar.skip`, `conversas.lines` (unless `log.keep`). A /reload clears nothing.

---

## 3. Signals

From ARQUITETURA: `BOLSAS`, `PRECOS(itemID|nil)`, `RECEITAS`, `PEDIDOS(key|nil)`, `FILA`, `AH(open)`, `TROCA(state)`, `GRUPO`, `OPCAO(section, key)`, `IDIOMA(lang)`, `TEMA(key)`.

| Added signal | When | Arguments | Emitted by |
|---|---|---|---|
| TRABALHO | mode, auto invite or pause changed; also entering/leaving an instance | - | Chat, Group |
| SELECAO | selected customer changed | key or nil | Orders |
| PEDIDO_NOVO | a request passed | key, isRepeat | Orders |
| PAGAMENTO | ledger changed | id or nil | Ledger |
| APRENDIZADO | a disenchant was learned / purged / imported | - | Learn |
| COMPRAS_DE | bought-to-disenchant list changed | - | Scan |
| SCAN | AH scan state, rows or quote changed | - | Scan |
| COMPRAS | material shopping list changed | - | Shop |
| ENCANTOU | an enchant was applied | spellID, "proprio" or "troca" | Apply |
| PROFISSAO | own Enchanting window opened / closed | bool | Prof |
| MENSAGENS | a template or command changed | key | Msg, Answers |
| REGISTRO | conversation log changed | key or nil | Log |
| JANELA | main window shown / hidden / minimised | bool (usable) | UI.Main |

Emitters of the fixed ones: BOLSAS Bags; PRECOS Prices; RECEITAS Prof (also favourites, limits, hidden); PEDIDOS Orders; FILA Queue; AH Scan; TROCA Trade; GRUPO Group; OPCAO UI.Options and any control bound to an option; IDIOMA Core; TEMA Kit.

---

## 4. Dependencies (who calls whom)

Level 0: Core. Level 1 (data): Mats, DETable, Enchants, Vocab. A module may call its own level or lower freely; calls to a HIGHER level (marked ^) are only made at run time, never while loading.

| Module | Calls |
|---|---|
| Sound, ChatTab | Core |
| Prices | Mats, Prof^ (reagent set), external: Mercador, Auctionator, auxForever |
| Bags | Core |
| Prof | Enchants, Vocab, Mats, Bags |
| DE | DETable, Learn^, Prices, Mats |
| Learn | DETable, Mats |
| Guard | DE, Bags, Prof, Scan^ (Bought) |
| Queue | Guard, DE, Learn, Bags, Prof, Mats, Prices, Sound, Scan^ (Consumed) |
| Scan | DE, Prices, Mats, Bags, Prof, Queue, Sound, external: Mercador (Market, Scanner, Watch) |
| Shop | Prof, Prices, Mats, Bags, Scan, Orders^, external: Auctionator, TSM |
| People, City | Vocab, Core |
| Match | Vocab, Prof, City |
| Msg | Prof, Mats, City, People, Group^, Orders^ |
| Orders | People, Prof, Match, Msg, Shop, City, Log^ |
| Group | People, Orders, Msg, City, Who, Prof, Sound, Chat^, Mark^ |
| Who | People, Orders |
| Chat | People, City, Match, Orders, Group, Answers^, Mage^, Log^, Relay^, Sound, Prof |
| Answers | Match, Msg, Prof, Orders, Group, People, Chat |
| Mage | Vocab, Core |
| Ledger | Orders, Msg, Prices, Prof |
| Trade | People, Orders, Ledger, Prof, Bags, Msg, Sound, Chat |
| Stats | Orders, Ledger, Prof |
| Log | People, Orders |
| Ads | Prof, Msg, Vocab |
| Mark, Menu, Highlight, Relay | Orders, Group, Chat, People, Msg |
| Apply | Prof, Bags, Trade, Shop, Orders |
| Convert | Mats, Bags, Prices, Orders, Trade |
| Craft | Bags, Msg, Orders |
| Import | Prices, Prof, Learn, Guard, People, Ledger, Answers, Chat |
| UI.* | Kit and any module; no module calls UI.* except through signals, `NS.Toggle`, and `NS.UI.Popup.Push` (Group, Ledger) guarded with `NS.UI and NS.UI.Popup` |

---

## 5. Secure buttons, key bindings, commands

### 5.1 Secure buttons (attributes written only out of combat; "armed" in PreClick)

| Name | Type | Owner | Action |
|---|---|---|---|
| EncantadorDEButton | spell 13262 + target-bag/slot | Queue | disenchant the shown item |
| EncantadorConvert1..10 | item | Convert | combine / split essences |
| EncantadorWhoButton | macro `/who` | Who | town/level lookup cover |
| EncantadorMarkButton, EncantadorMarkClearButton, EncantadorMarkFloat | macro `/tm` | Mark | raid icon |
| EncantadorTargetButton | macro target / ping | UI.Orders | target the customer |

A window that contains one of these is itself protected in combat (see `60-ui.md` sections 1.2 and 2). The trade bar and the popups must not contain any. A key bound to one of these buttons does nothing destructive while its window is hidden.

Not secure, but must run inside a real click or key: `EncantadorApplyButton`, trade bar buttons (`CraftEnchant`), Craft "Criar", AH "Conferir"/"Comprar", ad posting.

### 5.2 Key bindings (`Bindings.xml`, category ADDONS, header ENCANTADOR)

| Binding | Does |
|---|---|
| CLICK EncantadorDEButton:LeftButton | disenchant (or confirm) the proposed item. If its window is hidden the first press only opens the window |
| ENCANTADOR_PULAR | `Queue.Skip` |
| ENCANTADOR_NUNCA | `Queue.Never` |
| CLICK EncantadorApplyButton:LeftButton | apply the selected enchant (page must be visible) |
| ENCANTADOR_ANUNCIO_TRADE / _YELL / _PROXIMO | `Ads.Post("trade")`, `Ads.Post("yell")`, `Ads.Next()` |
| ENCANTADOR_JANELA / ENCANTADOR_FILA | main window / disenchant window |

Labels in `BINDING_NAME_*`, registered in PT or EN by UI.Options. All unbound by default.

### 5.3 Slash commands (`/enc`, `/encantador`)

| Command | Module | Effect |
|---|---|---|
| (none) | UI.Main | open/close the window |
| erros, lang | Core | |
| opcoes | UI.Options | options page |
| janela [reset] | UI.Main | open / restore positions and sizes |
| escala <n, auto> | UI.Main | window scale |
| minimapa | UI.Minimap | show/hide the button |
| novidades | UI.News | what's new |
| receitas | Prof | read recipes now |
| lista [tudo] | Prof | print craftable enchants (tudo = also without materials) |
| catalogo | Prof | catalogue counts / export box |
| links [limpar] | Prof | profession links |
| livro [onde] | Msg | send the profession link |
| efeitos [texto] | Prof | print short effects (diagnosis) |
| fila | UI.QueueWindow | disenchant window |
| pausar | Queue | pause/resume the queue |
| ah | UI.AHTab | open the AH tab |
| compras | UI.Shop | shopping page |
| precos | Prices | print the price sources |
| atender [sempre, janela, desligado] | Chat | mode (no argument: next one) |
| auto, pausa | Group, Chat | auto invite / pause invites |
| cidade [off, auto, org, uc, tb, sw, if, darn] | City | my town |
| anuncio [proximo, macro, trade, yell, say, guild, party, raid, N] | Ads | post |
| pedido <nome> | Orders | create and open an order |
| ignorar <nome>, limparignorados | People | toggle ignore / clear temporary ones |
| ouro [zerar, hora, apagar] | Ledger | totals / new session / gold per hour window / wipe (asks) |
| conversas [limpar] | Log | conversation log |
| som [teste], afk [volume] | Sound | test cues / AFK profile |
| importar | Import | bring data from the old add-ons |
| teste <frase>, testemago <frase> | Chat, Mage | how a sentence is read; creates nothing |
| simular <frase> | Chat | same sentence as a fake request on screen, never invites or whispers |
| mensagem <texto> | Msg | expand tags, show length, whisper myself |
| troca | Trade | print trade events (diagnosis); `troca INVTYPE_X` shows the bar with a fake item |
| quem <nome> | Who | one lookup with the parsed answer (diagnosis) |
| destaque | Highlight | sample highlighted lines in chat |

---

## 6. Coverage matrix

Status: **C** covered by its own implementation; **M** merged (one implementation serves this and the equivalent of another add-on); **D** dropped (reason given). "Part" notes tell when a small part is left out.

### 6.1 e4e-atendimento.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Startup, per-character data, migrations | C | Core.lua, Prof; old data through Import.lua |
| 2 | Print/hint control | C | Core.lua (`NS.Print`) + `ui.hints` |
| 3 | Recipe scanning and change report | M | Prof.lua |
| 4 | Recipe helpers (slot, rank, craftable, names, BoP, links) | M | Prof.lua |
| 5 | Favorites | M | Prof.lua |
| 6 | Can-do switch and craft limits | C | Prof.lua (`limites`) |
| 7 | Chat source listening and toggles | M | Svc/Chat.lua |
| 8 | Text normalisation, aliases, typos, Cyrillic | M | Data/Vocab.lua, Svc/Match.lua |
| 9 | Request recognition and lead creation | M | Svc/Chat.lua, Svc/Orders.lua |
| 10 | Recipe matching | M | Svc/Match.lua |
| 11 | Value matching | M | Svc/Match.lua (3.3 step 5) |
| 12 | Custom trigger words | M | Svc/Chat.lua (`words.trigger`) |
| 13 | Ignore words | M | Svc/Chat.lua (`words.filter`, also tested on recipe names) |
| 14 | Town filter and other-city detection | M | Svc/City.lua, Svc/Chat.lua |
| 15 | Automatic invite on request | M | Svc/Group.lua |
| 16 | "inv" whisper invite | M | Svc/Group.lua |
| 17 | Check-then-invite with warnings | C | Svc/Group.lua (`Push`) |
| 18 | Invite whisper and partial notice | M | Svc/Group.lua, Svc/Msg.lua |
| 19 | /who lookup with secure cover | M | Svc/Who.lua |
| 20 | Party join/leave job tracking, finish | M | Svc/Group.lua, Svc/Orders.lua |
| 21 | Mention tracking and auto-add | C | Svc/Orders.lua (`Mention`) |
| 22 | `!` whisper commands | M | Svc/Answers.lua |
| 23 | Order management and materials accounting | M | Svc/Orders.lua |
| 24 | Order/mats/received/book/recipe whispers with splitting | M | Svc/Msg.lua, Svc/Orders.lua |
| 25 | Trade tracking and job-from-trade | M | Svc/Trade.lua |
| 26 | Thank-you (emote and whisper) | M | Svc/Ledger.lua |
| 27 | Gold tracking and session rate | M | Svc/Ledger.lua |
| 28 | Payments panel (edit, remove, net) | C | Svc/Ledger.lua, UI/History.lua |
| 29 | Trade bar fast enchant | M | Svc/Trade.lua, UI/TradeBar.lua, Enchant/Apply.lua |
| 30 | Mage portals | C | Svc/Mage.lua (TBC cities out: other game version) |
| 31 | Mage food and water | C | Svc/Mage.lua |
| 32 | Request popups | M | UI/Popup.lua |
| 33 | Player right-click menu | M | Svc/Menu.lua |
| 34 | Ignore players, manual clients, expiry | M | Svc/People.lua, Svc/Orders.lua |
| 35 | Auto-accept party invites | C | Svc/Group.lua |
| 36 | Raid mark macros | M | Svc/Mark.lua |
| 37 | Advertisement builder and posting | M | Svc/Ads.lua |
| 38 | Book link and channel menus | C | Prof.lua, Svc/Msg.lua (`Places`) |
| 39 | Editable message templates | M | Svc/Msg.lua, UI/Messages.lua |
| 40 | Chat line highlight | C | Svc/Highlight.lua |
| 41 | Sound cues and volume | M | Sound.lua |
| 42 | Slash commands | M | section 5.3 |
| 43 | Key bindings and compartment | M | section 5.2, UI/Minimap.lua |
| 44 | Developer mode | D | developer tool (fake recipes/stock); the useful parts live in tests/mock.lua, `/enc simular`, `/enc troca INVTYPE_X` |
| 45 | Diagnostics commands | M | `/enc teste, testemago, simular, quem, destaque, livro, efeitos` and UI/Messages.lua > Testar |

### 6.2 e4e-interface-receitas.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Main three-column window | M | UI/Main.lua, UI/Orders.lua |
| 2 | Header title and skill summary | C | UI/Main.lua |
| 3 | Work ON/OFF button | M | UI/Main.lua (`estado.mode`) |
| 4 | Mark-myself header button with re-mark | M | Svc/Mark.lua, UI/Main.lua |
| 5 | Gold counter, tooltip, reset, payments access | M | UI/Main.lua, Svc/Ledger.lua |
| 6 | Advertise button and menu | M | UI/Main.lua, Svc/Ads.lua |
| 7 | Position lock | C | UI/Main.lua (`ui.locked`) |
| 8 | Minimize to header bar | M | UI/Main.lua |
| 9 | Configurable Escape | M | UI/Main.lua (`ui.esc`) |
| 10 | Open/close logic and auto-selection | C | UI/Main.lua |
| 11 | Minimap button with unseen badge | M | UI/Minimap.lua |
| 12 | Addon compartment entry | M | UI/Minimap.lua |
| 13 | Accent themes | M | UI/Kit.lua (themes + own colours) |
| 14 | Custom slim scroll bars | C | UI/Kit.lua |
| 15 | Potential client cards | C | UI/Orders.lua |
| 16 | Active client cards | M | UI/Orders.lua |
| 17 | Selection rules | C | Svc/Orders.lua, UI/Orders.lua |
| 18 | Quick invite / city / level switches | C | UI/Orders.lua |
| 19 | Customer card | C | UI/Orders.lua |
| 20 | Order-for-target button | M | UI/Orders.lua |
| 21 | Order list with quantities and done marks | M | UI/Orders.lua |
| 22 | Add requested | C | Svc/Orders.lua (`AddRequested`) |
| 23 | Materials/Received block, adaptive layout, cost | M | UI/Orders.lua |
| 24 | Order action buttons | M | UI/Orders.lua |
| 25 | Recipe scanning | M | Prof.lua |
| 26 | Update and Link book buttons | M | UI/Recipes.lua |
| 27 | Slot chips | M | UI/Recipes.lua |
| 28 | Mode chips and slot collapse | C | UI/Recipes.lua |
| 29 | Recipe search box | M | UI/Recipes.lua |
| 30 | Recipe list sorting, rows, empty states | M | UI/Recipes.lua |
| 31 | Follow the customer's category | C | UI/Recipes.lua |
| 32 | Favorites | M | Prof.lua |
| 33 | Row add/link/right-click/shift-click/tooltip | M | UI/Recipes.lua |
| 34 | Per-enchant On/Off and allowance | C | Prof.lua, UI/Recipes.lua |
| 35 | Short effect text generation | C | Prof.lua |
| 36 | Material totals and Use bag items | M | AH/Shop.lua |
| 37 | Order/Shopping tabs | M | UI/Orders.lua and UI/Shop.lua (pages) |
| 38 | Shopping enchant list | C | AH/Shop.lua, UI/Shop.lua |
| 39 | Materials-to-buy list and cost | M | AH/Shop.lua, UI/Shop.lua |
| 40 | Shopping buttons and auto refresh | C | UI/Shop.lua |
| 41 | Search AH and Scan AH via Auctionator | M | AH/Shop.lua, AH/Scan.lua (`ReadMats`, also without Auctionator) |
| 42 | Price capture, storage and lookup | M | Prices.lua |
| 43 | Enchant your own items | M | Enchant/Apply.lua |
| 44 | Apply to trade item | M | Enchant/Apply.lua (`OnTrade`) |
| 45 | Disenchant tooltip | M | DE/Value.lua, UI/Tooltip.lua |
| 46 | Settings shell and widgets | M | UI/Options.lua, UI/Kit.lua |
| 47 | Settings search and jump-to-setting | C | UI/Options.lua, `Main.OpenSetting` |
| 48 | Window settings and away opacity | M | UI/Options.lua, UI/Main.lua |
| 49 | Requests settings | M | UI/Options.lua, UI/Messages.lua > Palavras |
| 50 | Jobs & Trade settings | M | UI/Options.lua |
| 51 | Messages editor with tags and previews | M | UI/Messages.lua |
| 52 | Key bindings for the ad | M | UI/KitExtra.lua (`KeyBox`), UI/Messages.lua, UI/Options.lua |
| 53 | !commands settings | M | UI/Messages.lua |
| 54 | Sounds settings | M | UI/Options.lua |
| 55 | Disenchant settings | M | UI/Options.lua |
| 56 | Mage settings | C | UI/Options.lua |
| 57 | What's New login popup | M | UI/News.lua |
| 58 | What's New window | M | UI/News.lua |
| 59 | /ench news preview | M | UI/News.lua (`/enc novidades`) |
| 60 | Developer mode | D | developer tool, see 6.1 #44 |

### 6.3 pe-parte1.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Minimap button with modifier clicks and live tooltip | M | UI/Minimap.lua |
| 2 | Addon compartment button | M | UI/Minimap.lua |
| 3 | Voice-line sound pack, master switch, invite ping | M | Sound.lua: game kits + LibSharedMedia sounds + own files. The shipped voice files are not copied (third-party media); the invite ping follows the sound switch |
| 4 | Theme fonts with CJK fallback and font size | M | UI/Kit.lua |
| 5 | Full-name handling and whisper opening | M | Svc/People.lua |
| 6 | Invite engine | M | Svc/Group.lua |
| 7 | Join handling with leader retry | M | Svc/Group.lua |
| 8 | Welcome message | C | Svc/Group.lua, Svc/Msg.lua |
| 9 | Automatic/delayed work order on join | M | Svc/Group.lua (`orderOnJoin`, `delayOrder`) |
| 10 | Self raid icon on group formation | M | Svc/Mark.lua (`Remind`) |
| 11 | Unit right-click menu entries | M | Svc/Menu.lua |
| 12 | Gamepad UI safety mode | C | Svc/Menu.lua (`Gamepad`), UI/Main.lua |
| 13 | Blizzard AddOns settings page | M | UI/Options.lua |
| 14 | Window position/size reset | M | UI/Main.lua (`Reset`) |
| 15 | Main window shell, resize, minimise, Escape, scale | M | UI/Main.lua, UI/Kit.lua |
| 16 | WWC / Auto Invite / Pause Invites | M | Svc/Chat.lua, Svc/Group.lua (`estado`) |
| 17 | Customer name box and Create | M | UI/Orders.lua |
| 18 | Secure Target / Ping button | C | UI/Orders.lua |
| 19 | Msg Logs button | M | UI/Orders.lua -> UI/History.lua > Conversas |
| 20 | Work-order toolbar and scroll list | M | UI/Orders.lua |
| 21 | Settings open/close button | M | UI/Main.lua (tab Opções) |
| 22 | Finish All Work Orders | C | Svc/Orders.lua (`CloseAll`, now with confirmation) |
| 23 | Gold Traded display, pinned gold/hour, gold log | M | UI/Main.lua, UI/GoldHour.lua, UI/History.lua |
| 24 | Popup Window button | M | UI/Orders.lua header menu -> `Popup.Toggle` |
| 25 | Title Shift-click advertise | M | UI/Main.lua (Anunciar button, key binding) |
| 26 | Docked/detachable Enchants window | M | UI/Recipes.lua column with splitter; can be widened. Second free window not kept: same content, one window less to lose |
| 27 | Multi-column enchant grid | M | UI/Recipes.lua (rows; wide column shows cost and level) |
| 28 | Sort modes | C | Prof.lua (`Sort`), UI/Recipes.lua |
| 29 | Live enchant filter | M | UI/Recipes.lua |
| 30 | Favourite enchants | M | Prof.lua |
| 31 | Enchant icons: slot, high-value coin, BoP count | C | UI/Recipes.lua, UI/TradeBar.lua |
| 32 | Spell tooltip on enchant icon | M | UI/Recipes.lua |
| 33 | Add/remove enchant for focused customer | M | UI/Recipes.lua, Svc/Orders.lua |
| 34 | Quick add/remove for trade partner | C | UI/Recipes.lua (Alt), Svc/Trade.lua (`Toggle`) |
| 35 | Send mats list (party/whisper logic) | M | Svc/Msg.lua (routing 4.5) |
| 36 | Send enchant link | M | UI/Recipes.lua, Svc/Msg.lua |
| 37 | Per-character enchant hiding | C | Prof.lua (`oculto`) |
| 38 | Modifier-aware tooltips | C | UI/Kit.lua (`Tooltip` with a function), UI/Recipes.lua |
| 39 | Custom request | C | Svc/Orders.lua (`AddCustom`), UI/Popup.lua |
| 40 | Manual expense | C | Svc/Ledger.lua, UI/Popup.lua, UI/History.lua |
| 41 | Crafting mode with profession dropdown | C | Enchant/Craft.lua, UI/Enchant.lua > Ofício |
| 42 | Craft list with counts, filter, favourites, show all | C | Enchant/Craft.lua |
| 43 | Quantity controls | C | Enchant/Craft.lua, UI/Enchant.lua |
| 44 | Craft button (keeps/restores window) | C | Enchant/Craft.lua (`Make`) |
| 45 | Send craft mats / recipe link | C | Enchant/Craft.lua (`Send`) |
| 46 | Manual recipe sync | M | Prof.lua (`Update`). The Classic `CraftFrame` path is out: other game version |
| 47 | Automatic recipe sync | M | Prof.lua (`estado.autoSync`) |
| 48 | Tabbed resizable settings with sub-pages | M | UI/Options.lua |
| 49 | Channel selection | M | Svc/Chat.lua, UI/Options.lua |
| 50 | Invite limits and delays settings | C | Svc/Group.lua, UI/Options.lua |
| 51 | Whisper and invite cooldown, spam warning | C | Svc/Msg.lua (4.7), Svc/Group.lua |
| 52 | Editable automatic messages and reset | M | UI/Messages.lua |
| 53 | Chat format options | C | Svc/Msg.lua (`msg.*`), `msgPag.debounce` |
| 54 | Trade window options | M | UI/Options.lua |
| 55 | Credits window | C | UI/Options.lua > Sobre (our own credits) |
| 56 | Colors editor with preview, presets, custom | M | UI/Kit.lua themes, UI/KitExtra.lua (`Swatch`), UI/Options.lua > Janela |
| 57 | Sounds page | M | UI/Options.lua > Sons |
| 58 | Popup queue window | M | UI/Popup.lua |
| 59 | Triggers, filters and invite words editor | M | UI/Messages.lua > Palavras |
| 60 | Experimental/generated filters and triggers | C | Svc/Match.lua (`Generated`), Svc/Chat.lua |
| 61 | Trigger test and breakdown | M | UI/Messages.lua > Testar |
| 62 | Default lists and reset | C | Svc/Chat.lua (`ResetWords`) |

### 6.4 pe-parte2.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Triggers and Filters window | M | UI/Messages.lua > Palavras |
| 2 | Message Breakdown window | M | UI/Messages.lua > Testar |
| 3 | High Value Enchants window | C | Prof.lua (`SetHigh`), UI/Options.lua > Receitas |
| 4 | Ignored Players window (Global Ignore List, permanent) | M | Svc/People.lua, UI/Messages.lua > Palavras |
| 5 | Enchant suggestion dropdown | C | UI/KitExtra.lua (`Suggest`) + `Match.Search` |
| 6 | Enchant Specific Triggers window | C | Svc/Chat.lua (`Specific`), UI/Messages.lua |
| 7 | !Command editor window | M | UI/Messages.lua > Comandos |
| 8 | Command import/export | C | Svc/Answers.lua (`ExportText`, `ImportText`) |
| 9 | Gold Log window | M | UI/History.lua > Pagamentos / Clientes |
| 10 | Gold-per-hour mini window | C | UI/GoldHour.lua |
| 11 | Customer Chat Log window | C | Svc/Log.lua, UI/History.lua > Conversas |
| 12 | Chat-log context menu | C | UI/History.lua |
| 13 | Chat logging behaviour | C | Svc/Log.lua |
| 14 | Work order creation and card | M | Svc/Orders.lua, UI/Orders.lua |
| 15 | Work-order title button (focus / shopping list) | M | UI/Orders.lua (click, menu) |
| 16 | Req Mats button (mats, enchants, clear) | M | UI/Orders.lua (Pedir materiais, Lista curta, Limpar) |
| 17 | Work-order history with clickable lines | C | UI/Orders.lua (`order.log`) |
| 18 | Minimize / close / close-and-ignore | C | UI/Orders.lua, Svc/Orders.lua |
| 19 | Create button with target fallback | M | UI/Orders.lua (`svc.useTarget`) |
| 20 | Leftover work orders closed at login | M | Svc/Orders.lua rule 11 (kept on /reload, archived after `svc.keepHours`) |
| 21 | Trade side panel | M | UI/TradeBar.lua, Svc/Trade.lua |
| 22 | One-click enchant buttons on the trade window | M | UI/TradeBar.lua, Enchant/Apply.lua |
| 23 | Trade panel enchant search | C | UI/TradeBar.lua |
| 24 | Secure essence conversion buttons | C | Enchant/Convert.lua |
| 25 | Trade event handling and recording | M | Svc/Trade.lua |
| 26 | Invite confirmation whisper | M | Svc/Group.lua |
| 27 | Party/raid join detection | M | Svc/Group.lua (roster, any language) |
| 28 | Already-grouped failure whisper | C | Svc/Group.lua (`inviteFail`) |
| 29 | Potential-customer detection | M | Svc/Chat.lua |
| 30 | Invite by whispered keyword | M | Svc/Group.lua |
| 31 | !Command auto-replies | M | Svc/Answers.lua |
| 32 | !Enchant lookup and alternatives | M | Svc/Answers.lua (`cmdOther`) |
| 33 | Outgoing-whisper command processing | C | Svc/Answers.lua (`Own`) |
| 34 | Crafting-mode loot refresh | M | Enchant/Craft.lua (by `BOLSAS`) |
| 35 | Relayed chat (LayerCake) | C | Svc/Relay.lua |
| 36 | New-version check | C | UI/News.lua (guild and group). Hidden public channel out: it takes a channel slot and moves channel numbers (a defect listed in the spec) |
| 37 | Load initialisation and migrations | M | Core.lua, seeded lists, Import.lua |
| 38 | Theme colours | M | UI/Kit.lua |
| 39 | Escape and combat auto-hide | M | UI/Main.lua (`ui.hideCombat`) |
| 40 | Sounds | M | Sound.lua |
| 41 | Unit/chat context menus | M | Svc/Menu.lua |
| 42 | `/pe` subcommands | M | section 5.3 |
| 43 | `/pehelp` | M | `/enc ajuda` (any unknown word prints the list, Core) + first-use cards |
| 44 | Other slash commands | M | section 5.3 (font size and debug levels are options / `/enc troca`) |

### 6.5 pe-apoio.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Built-in catalogue of 170 enchants | C | Data/Enchants.lua + `catalogo` harvested from the player's client |
| 2 | Recipe learned-state sync per character | M | Prof.lua |
| 3 | BoP-aware availability and cast counters | C | Prof.lua (`Available`, `BoPLeft`) |
| 4 | Localised enchant/channel names, language packs | M | client names live, client global strings, Data/Vocab.lua packs + `AddPack` |
| 5 | Potential customer detection | M | Svc/Chat.lua |
| 6 | User trigger words with symbols and typo fixes | M | Svc/Match.lua (3.4) |
| 7 | User filter words | M | Svc/Chat.lua |
| 8 | Whispered invite words | M | Svc/Group.lua |
| 9 | Ignored players, temp, permanent, Global Ignore List | M | Svc/People.lua |
| 10 | Alias/typo/filler-tolerant matching | M | Svc/Match.lua |
| 11 | Generated triggers from learned enchants | C | Svc/Match.lua |
| 12 | Generated filters for unlearned enchants and items | C | Svc/Match.lua, Svc/Chat.lua |
| 13 | Generated other-city filters with own-filter warning | M | Svc/City.lua, Svc/Chat.lua |
| 14 | Profession-link filter | C | Svc/Chat.lua (`words.genLinks`) |
| 15 | Enchant Specific Triggers | C | Svc/Chat.lua |
| 16 | Favorite-generated specific triggers | C | Svc/Chat.lua (`words.genFav`) |
| 17 | Auto invite with limit, pause, delays, sound | M | Svc/Group.lua |
| 18 | Pop-up queue | M | UI/Popup.lua |
| 19 | Pop-up location lookup | M | Svc/Who.lua |
| 20 | Click pop-up name to whisper | C | UI/Popup.lua |
| 21 | Invite/whisper throttling and spam warning | C | Svc/Msg.lua, Svc/Group.lua |
| 22 | LayerCake support, ruleset check, probe | C | Svc/Relay.lua |
| 23 | Question Triggers with 8 replies | C | Svc/Answers.lua |
| 24 | Per-enchant and standard pricing | C | Svc/Answers.lua |
| 25 | Delayed replies, auto invite and order from questions | C | Svc/Answers.lua |
| 26 | Question test line | C | UI/Messages.lua > Perguntas |
| 27 | Message Breakdown page and Test | M | UI/Messages.lua > Testar |
| 28 | Message variables | M | Svc/Msg.lua (4.1, 4.2) |
| 29 | Ordered outgoing queue with splitting | M | Svc/Msg.lua (4.4, 4.6) |
| 30 | Plain-text / lowercase link options | C | Svc/Msg.lua |
| 31 | Announce mats lists, routed | M | Svc/Msg.lua (`List`, 4.5) |
| 32 | Send recipe link with Shift+Right-click | M | UI/Recipes.lua |
| 33 | Customisable invite/fail/full/welcome/trade/tip messages | M | Svc/Msg.lua |
| 34 | Thank-you debounce | C | Svc/Ledger.lua (`msgPag.debounce`) |
| 35 | Whisper !commands with import/export | M | Svc/Answers.lua |
| 36 | Work orders per customer with history | M | Svc/Orders.lua |
| 37 | Work order view controls | C | UI/Orders.lua |
| 38 | Move trade partner's order to top | C | Svc/Orders.lua (`svc.tradeTop`) |
| 39 | Custom requests | C | Svc/Orders.lua |
| 40 | Trade cast buttons: search, fit, readiness, reservation | M | Svc/Trade.lua |
| 41 | Right-click add/remove on trade buttons | C | UI/TradeBar.lua |
| 42 | Required-vs-received panel and missing announce | M | UI/TradeBar.lua, Svc/Trade.lua |
| 43 | Essence conversion buttons | C | Enchant/Convert.lua |
| 44 | Reliable trade recording and debug trace | M | Svc/Trade.lua (`/enc troca`) |
| 45 | Expense entry on trade window and pop-up | C | Svc/Trade.lua, UI/Popup.lua |
| 46 | Persistent gold log with sessions | M | Svc/Ledger.lua |
| 47 | Gold per hour and tipping-customer count | M | Svc/Ledger.lua, UI/GoldHour.lua |
| 48 | Data center with drill-down and deletion | C | Svc/Stats.lua, UI/History.lua > Encantos |
| 49 | Message log with per-player view | C | Svc/Log.lua |
| 50 | Shopping lists (Auctionator/TSM) | M | AH/Shop.lua |
| 51 | Advertisement generator, editor, auto-update | M | Svc/Ads.lua |
| 52 | Advert cycle macro, channels, cooldown | C | Svc/Ads.lua |
| 53 | Favorites, sort, filter box, hide/show | M | Prof.lua, UI/Recipes.lua |
| 54 | High value enchant tags | C | Prof.lua (`altoValor`) |
| 55 | Slot icons coloured by stat | C | UI/Recipes.lua |
| 56 | Crafting mode for other professions | C | Enchant/Craft.lua |
| 57 | Own chat tab with history | C | ChatTab.lua |
| 58 | What's New with notes and tips | M | UI/News.lua |
| 59 | Version check | C | UI/News.lua (see 6.4 #36) |
| 60 | Minimap button and compartment | M | UI/Minimap.lua |
| 61 | Right-click player menu entries | M | Svc/Menu.lua |
| 62 | Tabbed settings, colour presets, opacity, font size | M | UI/Options.lua, UI/Kit.lua |
| 63 | Window scale, resizable windows, reset, Escape, tooltips | M | UI/Kit.lua, UI/Main.lua |
| 64 | Sounds with shared media and custom sounds | M | Sound.lua |
| 65 | AFK sound mode | C | Sound.lua (`Afk`) |
| 66 | Raid icon secure button | M | Svc/Mark.lua |
| 67 | Gamepad and combat/instance safety | C | Svc/Menu.lua, UI/Main.lua, Svc/Chat.lua, `NS.AfterCombat` |

### 6.6 dp-desencantar.md

| # | Feature | St | Where |
|---|---|---|---|
| 1 | Forever/Classic/TBC client detection | D | other game versions; the .toc only allows Forever (Interface 16001) |
| 2 | Start-up sequence, settings migration | M | Core.lua, Import.lua |
| 3 | Character registry in DB | M | per-character data is separate (`EncantadorCharDB`); ledger/history keep the character name |
| 4 | Enchanting and Disenchant-spell detection | M | Prof.lua |
| 5 | Bag scanning with filters | C | Bags.lua, DE/Guard.lua, DE/Queue.lua |
| 6 | "Items left" counter | C | DE/Queue.lua (`Count`) |
| 7 | Auto-disenchant ticker with interval | C | DE/Queue.lua (`fila.auto`, by events, `fila.snooze`) |
| 8 | Cast state machine | C | DE/Queue.lua |
| 9 | Disenchanting chat message | C | DE/Queue.lua (`fila.chat`) |
| 10 | Auto session-ignore on failed disenchant | C | DE/Queue.lua (only for a real "cannot be disenchanted") |
| 11 | Disenchant window | C | UI/QueueWindow.lua |
| 12 | One-click secure Proceed button | C | DE/Queue.lua (re-checks at the click) |
| 13 | Cancel = skip for this session | C | DE/Queue.lua (`Skip`) |
| 14 | Ignore = permanent | C | DE/Guard.lua (`Never`, plus `Keep` for one piece) |
| 15 | Quality toggle buttons | C | UI/QueueWindow.lua, `guard.q2..q4` |
| 16 | Pause / Play | C | DE/Queue.lua |
| 17 | Close until next pass, Escape | C | `fila.snooze`, UI/QueueWindow.lua |
| 18 | Item icon tooltip and status line | C | UI/QueueWindow.lua |
| 19 | Ignored-items window with tabs | C | UI/DE.lua > Ignorados |
| 20 | Clear session / permanent list buttons | C | UI/DE.lua |
| 21 | Hide in combat, restore after | M | DE/Queue.lua, `ui.hideCombat` |
| 22 | Saved window positions, dragging | M | UI/Kit.lua |
| 23 | Loot learning database | C | DE/Learn.lua |
| 24 | Tooltip: expected materials and chances | M | UI/Tooltip.lua |
| 25 | Tooltip: price per material and range | C | UI/Tooltip.lua |
| 26 | Tooltip: expected value | M | UI/Tooltip.lua |
| 27 | Tooltip: real history with distribution | C | UI/Tooltip.lua |
| 28 | Tooltip: source items on materials | C | UI/Tooltip.lua |
| 29 | Tooltip: modifier key, title, ID/level, zero, cap | C | `de.tip*` |
| 30 | Auctionator integration | M | Prices.lua, AH/Shop.lua |
| 31 | auxForever integration | C | Prices.lua (source "aux") |
| 32 | Enchant window auto open/close with profession | C | Enchant/Apply.lua (`apply.openWith`) |
| 33 | Wand button opens Enchanting and restores Blizzard's window | C | Enchant/Apply.lua 1.5 |
| 34 | Recipe list with difficulty colours and counts | M | UI/Enchant.lua, UI/Recipes.lua |
| 35 | Difficulty filters | C | `apply.d1..d4` |
| 36 | Have Materials filter | C | `apply.onlyMats`. Pushing it into Blizzard's own filter is left out: it changed a setting of the game's window behind the player's back (part) |
| 37 | Mirroring of native slot filters | M | own slot chips (UI/Recipes.lua) do the same job without reading Blizzard's window |
| 38 | Recipe tooltip with reagents and cost | M | UI/Recipes.lua |
| 39 | Item list by recipe slot: bags, equipped, both | M | Enchant/Apply.lua (`Targets`) |
| 40 | Quality filter for enchant targets | C | `apply.q1..q4` |
| 41 | Vellum support | C | Enchant/Apply.lua (only if the item exists on the client) |
| 42 | Apply enchant, skill-up warning | M | Enchant/Apply.lua (secure macro/spell path of old clients is out: other game versions) |
| 43 | Auto-confirm replace-enchant | C | Enchant/Apply.lua 1.4 (only what the player asked for) |
| 44 | Refresh button | M | UI/Recipes.lua (Atualizar); lists refresh by signals |
| 45 | Resizable window with splitter | M | UI/Main.lua, UI/Kit.lua |
| 46 | Welcome / help windows | M | UI/News.lua first-use cards, "?" buttons |
| 47 | Minimap / LDB button | M | UI/Minimap.lua |
| 48 | Slash commands | M | section 5.3 |
| 49 | Four keybindings, character-specific option | C | section 5.2, UI/Options.lua > Teclas |
| 50 | Custom sounds and mute | M | Sound.lua |
| 51 | Font size, opacity, shared style | M | UI/Kit.lua |
| 52 | Settings window, Blizzard entry, Disable all | M | UI/Options.lua |
| 53 | Maintenance: statistics, memory, purge | C | UI/DE.lua > Meus resultados, UI/Options.lua > Dados. The three stub actions (update, consolidate, clean up) are out: dead code |
| 54 | Debug mode and chat log levels | D | developer tool; `/enc erros` and `/enc troca` remain |
| 55 | Localisation (5 languages) | M | PT and EN on screen (user's decision); customers' languages through Vocab packs |

---

## 7. Client facts to verify in game

For each: what the code assumes, and what happens if it is false.

1. **Secure disenchant** (`type=spell`, 13262, `target-bag/slot`). False -> after 1.5 s "o jogo não lançou" and nothing is lost; plan B in Queue: attribute `type=macro` with `/cast` of the localised spell name and `/use bag slot`, chosen by one constant.
2. **`useOnKeyDown` attribute / which phase acts.** Both phases arm, so either way works.
3. **`SetAttribute` in `PostClick` before the secure action ran?** Expected order: PreClick, action, PostClick, in the same call. If the action ran later the button would never cast: test first; then disarm 0.1 s later by timer (out of combat only).
4. **`UNIT_SPELLCAST_SENT` timing** relative to the up phase: if late, a press might arm twice; the second cast fails because the item is locked and "locked" is rule 6 of Guard.
5. **Loot of a disenchant**: loot window, or straight to bags. Both read (sources A and B).
6. **Real disenchant rates and item-level ranges**: table is Classic; `Learn` corrects with samples and screens say "tabela".
7. **Skill needed to disenchant**: only a yellow note; the game's refusal decides.
8. **`ITEM_DISENCHANT_NOT_DISENCHANTABLE` in the tooltip**: if absent, the first failed cast fills `guard.cant`.
9. **`C_Item.GetItemGUID` / equipment set API**: without GUID use slot + link and refuse when ambiguous; without sets say it once.
10. **`CraftEnchant` with an ItemLocation as 4th argument** and with the profession window closed: else second way with the cursor, else text telling to open Enchanting.
11. **Spell id of the cast equals the recipe id**: else success is detected by the changed enchant id of the item (own item) or by the 6th return of `GetTradeTargetItemInfo` (trade).
12. **`UNIT_SPELLCAST_SUCCEEDED` before the trade completes**: if it comes after, casts are attached for 3 s after completion.
13. **REPLACE_ENCHANT events exist**: `NS.On` ignores unknown ones; the popup hook covers it.
14. **AH browse query by class and quality**, order by price, results per page (`GetBrowseResults` growing or replaced on ADDED): the reader works by index and restarts from 1 if the list got shorter; order violation disables the stop rule.
15. **`itemKey.itemLevel` filled for gear**: 0 -> base level, and `Inspect` revalues with the real link before buying.
16. **`PlaceBid` with the buyout amount buys at once**, no extra confirmation: Mercador does the same today. If a confirmation appears it is the player's.
17. **Materials are commodities**: if not, prices are read from the browse `minPrice` with the bait guard.
18. **LibAHTab present** (Auctionator ships it): else the fallback button.
19. **`GetAllRecipeIDs` lists unlearned recipes**: if only learned ones come, "não aprendida" answers and filters only work for what the catalogue has; everything else works.
20. **Whisper from timers is allowed, SAY/YELL/CHANNEL are not**: if whispers are blocked too, `Msg` reports "o chat recusou" and the message goes to the chat box for the player to press Enter.
21. **/who from the secure cover**; answer in chat or in the window: both parsed; else "clique de novo para convidar".
22. **`GetUnitName(unit, true)` format for "First Last"** and for other realms: `People.Key` normalises; test with a real customer.
23. **"NPC" unit holds the trade partner's full name**: else the text on the trade frame.
24. **`MENU_UNIT_*` tags with surname field**; **gamepad** detection.
25. **Dialog volume CVar** on this client: missing -> always Master.
26. **Enchanting Vellum exists**: `C_Item.DoesItemExistByID(38682)`.
27. **Zone channel ids** (2 Trade, 1 General...) and names of Services / World.
28. **Raid conversion** call: failure -> stays at 5 and says so.
29. **Chat bar behind highlighted lines** (font string internals): fallback to coloured text.
30. **System sentence strings** (`ERR_INVITE_PLAYER_S` ...) still used by the client: if no line is recognised, the invite text goes after 1.5 s.

---

## 8. Build order (suggested)

1. 10-base (Mats, DETable, Vocab, Prices, Bags, Prof) and Kit. 2. 20-desencantar + QueueWindow + Tooltip + DE page. 3. 30-ah + AHTab + Shop page (the user's first request). 4. People, City, Match, Msg, Orders, Group, Chat + Orders page + Popup. 5. Trade, Apply, Ledger + TradeBar, Enchant page. 6. The rest of Svc, Messages, History, Options, Import, News.
Each step can be tested in game alone.
