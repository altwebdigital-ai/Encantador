# 20 - Disenchanting

Covers: `DE/Value.lua` (`NS.DE`), `DE/Learn.lua` (`NS.Learn`), `DE/Guard.lua` (`NS.Guard`), `DE/Queue.lua` (`NS.Queue`), and the rules of the disenchant lines in item tooltips (drawn by `UI/Tooltip.lua`).

Conventions: see the top of `10-base.md`. Uses `Mats`, `DETable`, `Prices`, `Bags`, `Prof`, `Sound`.

Load order: Value, Learn, Guard, Queue. `DE.Expected` calls `Learn` at run time only, so the order is safe.

Common term **info**: a table from `NS.ItemInfo(link)` (id, link, quality, ilvl, classID, equipLoc, vendor, bind...). `DE.Expected` and `DE.Table` also accept the short form `{ quality, classID, ilvl }`. A caller that knows the piece is soulbound passes a COPY with `bound = true` (never modify the cached table).

---

## 1. DE/Value.lua - `NS.DE`

**Purpose.** What an item becomes when disenchanted, how much that is worth, the risk, and the best use of the item.

**API**
- `DE.CanDisenchant(info) -> bool, reason`
- `DE.Table(quality, classID, ilvl) -> { { id, chance, min, max }, ... } or nil` (pure Classic table: `DETable.Row(...).yields` copied).
- `DE.Expected(info) -> { value, net, yields = { { id, chance, min, max, avg, price, source, age } }, priced, total, samples, uncertain, complete, age } or nil`
- `DE.Risk(info, cost) -> chanceOfLoss (0..1), worst, best`
- `DE.Verdict(info, cost) -> { best, de, ah, vendor, cost, profit, ahSource, ahAge, reason }`
- `DE.BestCase(qualities) -> copper`: highest `net` over all rows of the given qualities (AH/Scan uses it to stop paging).
- `DE.ClearCache()`
- `DE.SuffixOf(link) -> number` (random suffix, 0 = none); `DE.YieldText(yield) -> string` ("Pó da Ilusão 75% (1-2)").

Called by: Guard, Queue, AH/Scan, UI (tooltip, queue window, AH tab, DE page).

**Rules**

*CanDisenchant* (static properties only; first failure wins; reasons are keys translated by the UI)
1. info nil -> false, `"carregando"`.
2. classID not 2 or 4 -> `"tipo"`.
3. quality < 2 -> `"qualidade_baixa"`; > 4 -> `"qualidade_alta"`.
4. equipLoc empty or one of `INVTYPE_BODY, INVTYPE_TABARD, INVTYPE_BAG, INVTYPE_QUIVER, INVTYPE_AMMO, INVTYPE_THROWN, INVTYPE_NON_EQUIP, INVTYPE_NON_EQUIP_IGNORE` -> `"nao_equipa"`.
5. classID 2 with subclassID 20 (fishing pole) or 14 (miscellaneous weapon) -> `"ferramenta"`.
6. `guard.cant[id]` true (the game refused it before) -> `"jogo_recusa"`.
7. true.

*Expected*
1. `CanDisenchant` false (except `"jogo_recusa"`, still nil) -> nil. Short form: only quality/class/ilvl checks.
2. `yields = Learn.Yields(quality, classID, ilvl)`; nil -> nil.
3. For each yield: `price, source, age = Prices.Get(id)`; nil -> `Prices.Converted(id)`. `priced` counts yields with price; `total` counts yields.
4. `value = floor(sum(chance * avg * price))` over priced yields. `net` = `Prices.Net(value)`, or `value` when `de.keepMats` is true (the player uses the materials himself, no AH cut).
5. `complete` = the summed chance of priced yields >= 0.90 of the total chance. If false, screens show "valor parcial" and AH/Scan does not call the row profitable.
6. `samples = Learn.Samples(...)`; `uncertain` from the table row; `age` = oldest age among priced yields that make up 80 % of the value.
7. Sort yields by `Mats.Order`.
8. Cache by `quality:classID:ilvl` until `PRECOS`, `APRENDIZADO` or `OPCAO` ("de","prices"). (The value depends on nothing else.)

*Risk*. Expand every yield into its quantities min..max with equal probability (`chance/(max-min+1)` each; if `Learn` has a measured distribution for the row use it). Net money of an outcome = quantity x price, minus 5 % unless `keepMats`; unpriced = 0. `chanceOfLoss` = sum of probabilities whose net money < cost. `worst`, `best` = extremes of net money.

*Verdict*
- `de` = `Expected.net` (nil if not complete); `vendor` = `info.vendor` (0 -> nil).
- `ah`: only if the item can be sold: `not info.bound` and `info.bind ~= 1` (BoP) and `bind ~= 4` (quest). `Prices.Info(info.id)` price through `Prices.Net`. Items with a random suffix share the id: mark `ahSource .. " (aprox.)"`.
- `best` = the largest of the three; ties: `de`, then `ah`, then `vendor`. All nil -> best nil.
- With `salesPerDay` known and < 0.2, the AH option needs to be 2x better to win (it does not sell).
- `profit = max(...) - (cost or 0)`.
- `reason` = short key: `"materiais_valem_mais"`, `"ah_vale_mais"`, `"vendedor_vale_mais"`, `"sem_preco"`.

**Settings** (`de`)

| key | type | default | meaning |
|---|---|---|---|
| keepMats | bool | false | materials are for own use: no 5 % cut in the value |
| tip... | | | tooltip keys, section 5 below |

**Failure modes.** Item not loaded -> nil and the caller uses `NS.WhenItem`. No prices -> `value` 0, `priced` 0: screens print "sem preço dos materiais", never "0c".

**Tests.** Green armor ilvl 60 with Illusion 2400, Greater Eternal 30000, Large Brilliant 19000: `0.75*1.5*2400 + 0.20*1.5*30000 + 0.05*1*19000 = 12650`, net 12017. Blue 58 without Nexus price: complete (0.995). Green weapon without essence price: complete false. Risk with cost above best = 1, cost 0 = 0. Verdict: BoP item ignores AH; vendor 3g above DE 1g -> vendor. Shirt, tabard, fishing pole refused. `keepMats` -> net == value.

---

## 2. DE/Learn.lua - `NS.Learn`

**Purpose.** Records what the player's disenchants really gave and blends it with the Classic table, so that estimates become Forever's real rates.

**API**
- `Learn.Record(info, loot) -> bool`; `loot = { [matID] = qty }`.
- `Learn.Yields(quality, classID, ilvl) -> { { id, chance, min, max, avg, seen }, ... } or nil`
- `Learn.Samples(quality, classID, ilvl) -> n`
- `Learn.Item(itemID) -> { n, last, mats = { { id, times, qty, dist = { [q] = times } }, ... } } or nil`
- `Learn.Sources(matID, limit) -> { { id, name, link, times, share }, ... }, hiddenCount, hiddenShare`: most frequent sources first.
- `Learn.Import(list) -> n` (from old add-on): `list = { { id, name, quality, classID?, ilvl, n, mats = { [matID] = { times, qty, dist } } } }`.
- `Learn.Stats() -> { disenchants, items, rows, mats = { [matID] = qty }, since }`
- `Learn.Purge()`; `Learn.Compare() -> { { key, label, n, matID, table, real }, ... }` for the statistics screen (table chance x measured chance, rows with n >= 10).

Called by: DE/Value, DE/Queue (`Record`), Import, UI.

**Rules**

*Record*: ignore if `learn.on` false, info nil, loot empty or with an id that is not in `Mats`. Bucket key = `DETable.Row(...).key`. If ilvl is above 65 use key `quality:group:66` (own bucket, never mixed). Update: row bucket `n += 1`, for each material `times += 1`, `qty += q`, `dist[q] += 1`; same for the item. One disenchant normally gives one material; if two came, both count as seen in the same event (chances may then sum above 1: keep as is). Save the item's name, link, quality, ilvl, classID. Emit `APRENDIZADO`.

*Yields* (blend). `W = learn.weight` (default 30 virtual samples).
1. `row = DETable.Row`, `b` = bucket of its key, `n = b.n or 0`.
2. For each material in table or bucket: `chance = (W * tableChance + times) / (W + n)`.
3. `avg = (W * tableChance * tableAvg + qty) / (W * tableChance + times)`; `min/max` = widest of table and seen quantities.
4. Drop a material whose final chance < 0.001.
5. With `learn.on` false or n = 0 this equals the table. With no table row (impossible today) use the bucket alone when n >= 5, else nil.
Consequence: 30 real samples weigh as much as the table; 300 samples weigh 10 to 1.

*Item history* is shown, but estimates use only the row bucket (an item has too few samples).

*Limits.* At most 3000 item records: beyond that drop the 300 with oldest `last` (buckets keep their totals). Display code never writes into records.

**Settings / saved** (`learn`): `on` true; `weight` 30 (5..200); `rows` {} map key -> { n, mats = { [id] = { times, qty, dist } } }; `items` {} map itemID -> { name, link, quality, ilvl, classID, n, last, mats }; `since` 0.

**Tests.** n = 0 returns the table; after 30 records all giving dust: dust chance `(30*0.75+30)/60 = 0.875`; sum of chances = 1; `Record` with a non-material -> false and nothing stored; import twice through `Import.Run` does not double; `Sources` order and hidden share; purge empties all.

---

## 3. DE/Guard.lua - `NS.Guard`

**Purpose.** One place that decides whether a concrete bag item may enter the disenchant queue. Nothing reaches the button without passing here twice (when listed, and at the click).

**API**
- `Guard.Check(entry, info, cost) -> verdict, reason, extra`; `verdict` = `"ok"`, `"confirmar"` (allowed, needs a second press), `"fora"` (not in queue; shown in the "Fora da fila" list) or `"nunca"` (hard no). `entry` from `Bags`, `cost` = purchase cost if bought to disenchant, else nil.
- `Guard.Reason(reason, extra) -> string` translated sentence.
- `Guard.Never(itemID, on)`; `Guard.IsNever(itemID)`; `Guard.Keep(guid, on)` (protect just this piece); `Guard.IsKept(guid)`.
- `Guard.Skip(entry)`; `Guard.IsSkipped(entry)`; `Guard.ClearSkips()` (session "agora não").
- `Guard.Cant(itemID, on)`: the game said it cannot be disenchanted.
- `Guard.Lists() -> { never = {...}, keep = {...}, skip = {...}, cant = {...} }` rows `{ id, guid, link, name, at }`.
- `Guard.Clear(listName)`.

Called by: Queue, UI (DE page, bag item menu), Import.

**Decision order** (first hit wins)

| # | Test | Verdict, reason |
|---|---|---|
| 1 | info nil or entry.link nil | fora, `carregando` (request with `NS.WhenItem`, queue refreshes) |
| 2 | `DE.CanDisenchant` false | nunca, its reason |
| 3 | game tooltip of the slot contains `ITEM_DISENCHANT_NOT_DISENCHANTABLE` (via `C_TooltipInfo.GetBagItem`, `pcall`, only if the global string exists; cached per itemID) | nunca, `jogo_recusa` |
| 4 | `guard.never[id]` | nunca, `lista_nunca` |
| 5 | `guard.keep[guid]` | nunca, `peca_guardada` |
| 6 | entry.locked | fora, `travado` |
| 7 | part of an equipment set (`C_Container.GetContainerItemEquipmentSetInfo(bag, slot)` first return true; `pcall`) and `guard.sets` | nunca, `conjunto` |
| 8 | skipped this session | fora, `pulado` |
| 9 | quality switched off (`guard.q2/q3/q4`) and not bought | fora, `qualidade_desligada` |
| 10 | `guard.maxIlvl` > 0 and ilvl above it, not bought | fora, `nivel_alto` |
| 11 | `guard.onlyBound` and not entry.bound and not bought | fora, `so_vinculado` |
| 12 | has a permanent enchant (second field of the item string is a non-zero number) and `guard.enchanted` | fora, `ja_encantado` |
| 13 | `guard.upgrade`, not bought, usable by the player (armor/weapon proficiency through `C_Item.IsUsableItem` or `IsUsableItem`, `minLevel` <= player level + 5) and ilvl > lowest equipped ilvl in its slot(s), or that slot is empty | fora, `melhor_que_o_seu`, extra = equipped link |
| 14 | not bound, not bought: `guard.boe` = `"nunca"` | fora, `boe` |
| 15 | not bought, `guard.betterAH`: `DE.Verdict` best is `ah` or `vendor` and beats `de` by more than `guard.margin` % | fora, `vale_mais_na_ah` / `vale_mais_no_vendedor`, extra = both values |
| 16 | `guard.boe` = `"vale"` and not bound, not bought, and the item's AH price unknown and quality >= 3 | fora, `boe_sem_preco` |
| 17 | quality 4 and `guard.confirmEpic` | confirmar, `epico` |
| 18 | value of the item (max of ah, vendor) or `DE.Expected.net` >= `guard.confirmValue` (> 0) | confirmar, `valioso` |
| 19 | otherwise | ok |

"Bought" = matched to a purchase of the AH tab (`Scan.Bought(entry)`); it bypasses 9-11, 13-16 and never 1-8, 12, 17.
Rows with verdict `fora` offer "Desencantar mesmo assim" in the UI: it adds the guid to a session allow list (`Queue.Allow(guid)`), which bypasses 8-16 for that piece only.

Skill advice (not a verdict): `extra.skill = DETable.SkillFor` when above `Prof.Skill()`; the queue shows a yellow note "pode exigir Encantamento N (não confirmado no Forever)".

**Settings** (`guard`)

| key | type | default | meaning |
|---|---|---|---|
| q2 / q3 / q4 | bool | true / true / false | qualities offered (same switches as the window's quality buttons) |
| onlyBound | bool | false | only soulbound items |
| boe | "vale"/"nunca"/"sempre" | "vale" | unbound items: only when disenchanting is the best use / never / always |
| sets | bool | true | protect equipment sets |
| upgrade | bool | true | protect items better than the equipped one |
| enchanted | bool | true | protect items that carry an enchant |
| betterAH | bool | true | leave out what sells for more |
| margin | 0..200 | 20 | by how many % |
| maxIlvl | 0..400 | 0 | 0 = no limit |
| confirmEpic | bool | true | second press for epics |
| confirmValue | copper | 50000 | second press from this value; 0 = off |
| never / keep / cant | maps | {} | never[itemID] = {link, at}; keep[guid] = {link, at}; cant[itemID] = {link, at} |

Session lists (memory + `filaChar.skip`, char, cleared on a fresh login, kept on /reload): skip by guid (by link when there is no guid).

**Failure modes.** Missing equipment-set API: rule 7 is skipped and the DE page shows once "não consigo ler os conjuntos deste cliente: use Nunca ou Guardar esta peça". Missing `C_TooltipInfo`: rule 3 skipped. An error inside `Check` (caught by the caller with `NS.Safe`) counts as `fora`, `erro`: never as ok.

**Tests.** Each row of the table with a minimal fake; bought item passes 9-16 but not a set; order (never beats confirm); allow list bypass; epic with q4 on -> confirmar; error -> fora; upgrade check with two ring slots uses the lower one.

---

## 4. DE/Queue.lua - `NS.Queue`

**Purpose.** The ordered list of items to disenchant, the secure button, the cast life cycle, the loot result, and the history of disenchants.

**API**
- `Queue.List() -> { item, ... }`; `item = { entry, info, expected, verdict, bought = cost|nil, confirm = bool, note = reasonKey|nil, uncertain }`.
- `Queue.Out() -> { { entry, info, reason, extra, text }, ... }` the "Fora da fila" list.
- `Queue.Current() -> item or nil` the proposed item.
- `Queue.Count() -> n, bySource = { bought = n }`; `Queue.Value() -> net, unpriced`.
- `Queue.State() -> state, text`; states: `parada`, `vazia`, `pronta`, `confirmar`, `lancando`, `saque`, `combate`, `sem_magia`, `bolsa_cheia`.
- `Queue.Pause()`, `Queue.Resume()`, `Queue.IsPaused()`.
- `Queue.Select(guid)`: propose a chosen item; `Queue.Allow(guid)`.
- `Queue.Skip()` (session), `Queue.Never()` (permanent, this item id), `Queue.KeepPiece()` (this piece), all on the current item, from click or key.
- `Queue.Button(parent) -> secure button`: creates the single button `EncantadorDEButton` on first call and re-parents it only outside combat.
- `Queue.Refresh(why)`.
- `Queue.Log(limit) -> { { t, id, link, mats = { [id] = q }, worth, cost, profit }, ... }`; `Queue.Totals(range) -> { n, worth, cost, profit, mats }` with `range` = `"sessao"`, `"hoje"`, `"7dias"`, `"tudo"`.

Called by: UI/QueueWindow, UI/DE, UI/Minimap (badge), AH/Scan (after purchases arrive), slash commands, key bindings.

**Building the list** (`Refresh`; debounce 0.2 s; triggers `BOLSAS`, `PRECOS`, `APRENDIZADO`, `COMPRAS_DE`, `OPCAO` in ("guard","fila","de"), leaving combat, `NS.WhenItem` completions)
1. Not in combat (state `combate`, keep the old list).
2. `Prof.KnowsDisenchant()` false -> state `sem_magia`, list empty.
3. For each `Bags.Each` entry with classID 2/4 (`C_Item.GetItemInfoInstant`): get info; `Guard.Check` inside `NS.Safe`; ok/confirmar -> list, fora -> out, nunca -> out only for reasons `lista_nunca`, `peca_guardada`, `conjunto`, `jogo_recusa`.
4. Items still loading: show "carregando N itens" and wait for them; never drop them silently.
5. Order `fila.order`: `"seguro"` (default): bought first, then lower quality, then lower best-use value, then bag/slot; `"valor"`: higher net first; `"bolsa"`: bag order. Items that need confirmation go last in every order.
6. Keep the current item if its guid is still in the list and nobody changed its verdict; else propose the first. Withdraw it at once if its quality was switched off.
7. Emit `FILA` when list, current or state changed.

**The secure button.** `CreateFrame("Button", "EncantadorDEButton", parent, "SecureActionButtonTemplate")`, `RegisterForClicks("AnyDown", "AnyUp")`. **Principle: the button is always unarmed.** It is armed only inside `PreClick`, after every check, and unarmed again in `PostClick`. So a key press in combat, a stale item or moved bags do nothing.

**Press and phases.** One physical press gives two phases, down and up; the client acts on only one of them (CVar `ActionButtonUseKeyDown`, or the `useOnKeyDown` attribute where supported), so BOTH phases must be able to arm. `press` = a number that grows on each down phase; an up phase within 5 s of the last down belongs to the same press; an up without a down is its own press. Rules 5 and 13 count presses, not phases. If the down phase already sent the cast, the state is `lancando` (or `pending` has a castGUID) and the up phase stops at rule 4.

`PreClick(self, mouse, down)` in order; the first failure leaves it unarmed, shows the text (once per press) and returns:
1. `NS.InCombat()` -> return (attributes cannot be touched; they are already empty).
2. Clear attributes (`type`, `spell`, `unit`, `target-bag`, `target-slot`).
3. Button not visible on screen (`IsVisible()` false: key pressed with the window closed) -> open the queue window and stop; the player must SEE the item before a press can destroy it. Paused -> "a fila está pausada". No current item -> "nada para desencantar".
4. State `lancando` or `saque` -> ignore silently.
5. A NEW press less than 0.4 s after the last armed press, or a press that began less than 0.35 s after the current item was shown -> ignore the whole press (protects against key spam destroying the next item).
6. `UnitCastingInfo("player")` or `UnitChannelInfo("player")` -> "espere o lançamento atual".
7. `GetUnitSpeed("player") > 0` -> "pare de andar".
8. Loot window open (`LootFrame` shown or our loot flag) -> "feche o saque".
9. Cursor holding something (`GetCursorInfo()`) or `SpellIsTargeting()` -> "solte o que está no cursor".
10. `Bags.Free() == 0` and no partial stack of a likely material -> "bolsa cheia" (state `bolsa_cheia`).
11. **Same item check**: `Bags.Same(current.entry)`; if false, `Bags.Find(guid, link)`; found elsewhere -> update bag/slot, continue only if the link is identical; not found -> refresh, "as bolsas mudaram: confira o item".
12. Fresh `NS.ItemInfo(link)` and `Guard.Check` again on the re-read entry (respecting the allow list). `fora`/`nunca` -> refresh with that reason.
13. Verdict `confirmar` and not yet confirmed for this guid: state `confirmar` for 4 s, button label "Confirmar?", return. A different press inside 4 s (and at least 0.5 s after the first began) continues.
14. Remember `pending = { guid, link, id, info, bag, slot, bought, mats = Bags.Snapshot(Mats.All()), armedAt = clock }`; set `type="spell"`, `spell=13262`, `unit="none"`, `target-bag`, `target-slot`, `useOnKeyDown=false`.

`PostClick`: outside combat clear the attributes after each phase. If nothing was sent 1.5 s after the last arming of that press (no `UNIT_SPELLCAST_SENT` of 13262): drop `pending`, back to `pronta`, text "o jogo não lançou: tente de novo" (append the last `UI_ERROR_MESSAGE` if it came in that window).

Because the button acts on release or press depending on the client, both phases run the same checks; the cast state (rule 4) prevents acting twice for one press.

**Cast life cycle** (spell id compared after `NS.IsSecret` check; unit must be "player")

| Event | Effect |
|---|---|
| `UNIT_SPELLCAST_SENT` 13262 | if `pending`: keep castGUID, state `lancando`. If not pending (player cast by hand): `manual = { castGUID, snapshot, at }` |
| `UNIT_SPELLCAST_START` 13262 | manual cast: find the single locked slot that holds a disenchantable item -> it becomes `pending` for learning only; none or more than one -> not learned |
| `UNIT_SPELLCAST_SUCCEEDED` same GUID (or 13262 if GUID secret) | state `saque`, wait up to 6 s for the result |
| `UNIT_SPELLCAST_FAILED`, `_FAILED_QUIET`, `_INTERRUPTED` same GUID | see failure table; back to `pronta` |

*Failure reason*: the `UI_ERROR_MESSAGE` text received between 0.3 s before and 0.3 s after:
- equals `SPELL_FAILED_CANT_BE_DISENCHANTED` -> `Guard.Cant(id, true)`, "o jogo não deixa desencantar este item".
- equals `SPELL_FAILED_CANT_BE_DISENCHANTED_SKILL` or `SPELL_FAILED_LOW_CASTLEVEL` -> `Guard.Skip`, "falta perícia de Encantamento".
- anything else (moving, stunned, interrupted, out of range...) -> no list is touched; the item stays, the reason is shown.

**Result of a disenchant** (state `saque`)
1. Source A: `LOOT_READY` / `LOOT_OPENED` within 6 s after success: read every slot `1..GetNumLootItems()` with `GetLootSlotLink`, `GetLootSlotInfo` in `pcall`; keep only ids in `Mats`; ignore other lines without stopping.
2. Source B (auto-loot, fast-loot add-ons, no loot window): `Bags.Delta(pending.mats)` on `BOLSAS` until it shows a positive change and the item's guid is gone; valid only if no trade, mail, bank or merchant window is open.
3. Use A if it has materials; else B. Accept when the original guid no longer exists in the bags (without guid: that slot no longer holds the link).
4. `Learn.Record(info, loot)`; log entry with `worth` = net at current prices, `cost` = purchase cost; tell `Scan.Consumed(pending)`; chat line if `fila.chat` ("Desencantado: [item] -> 2x Pó de Ilusão (4s)"); `Sound.Play("pronto")` only when the queue became empty; clear pending; `Refresh`.
5. Timeout 6 s with no result: item gone -> log "resultado não lido" without learning; item still there -> back to `pronta`.
The next item is proposed after the loot window closed (`LOOT_CLOSED`) or at once if none opened, always with a fresh 0.35 s guard.

**Automatic window** (the old "auto disenchant ticker", without polling). `fila.auto` false by default: the queue only updates the badge. With it true, the queue window opens by itself when there is an item, outside combat, instances, trade, AH, mail and merchant; closing it with X snoozes the auto-open for `fila.snooze` minutes or until a new disenchantable item arrives, whichever is first. Opening the options does not change the paused state. The tool never disenchants by itself.

**Protected window.** A frame that contains a secure button cannot be shown, hidden or moved in combat. So the container is hidden at `PLAYER_REGEN_DISABLED` (before the lockdown starts), opened/closed only with `win:Open()/Close()`, and never listed directly in `UISpecialFrames` (see Escape in `60-ui.md`).

**Combat.** `PLAYER_REGEN_DISABLED`: unarm the button (still allowed at this event), state `combate`, window hidden if `ui.hideCombat`. `PLAYER_REGEN_ENABLED`: refresh, show again only if it was hidden by combat; the buttons follow the real state, not a blanket enable.

**Settings / saved**

| key | type | default | meaning |
|---|---|---|---|
| fila.on | bool | true | module on |
| fila.auto | bool | false | window opens by itself |
| fila.snooze | 1..30 min | 5 | after closing by hand |
| fila.order | seguro/valor/bolsa | seguro | |
| fila.chat | bool | true | line for each disenchant |
| filaChar (char) | paused false; skip {}; log {} (newest first, cap 500); total {n=0, worth=0, cost=0}; since 0 | | |

`paused` survives reload. Totals keep counting when the log is trimmed.

**Signals.** Emits `FILA`. Listens as above.

**Tests.** (a) Item moved between proposal and press: attributes hold the NEW slot; other item now in the slot and original gone: attributes stay empty. (b) Press in combat: no `SetAttribute` call (the mock raises an error if there is one). (c) Two presses 0.1 s apart arm once; down then up of ONE press arms in both phases when nothing was sent on down, and only on down when `UNIT_SPELLCAST_SENT` came in between; a slow press (up 0.8 s after down) does not count as the confirmation. (d) Epic needs two presses 0.5..4 s apart. (e) `UNIT_SPELLCAST_INTERRUPTED` of "target" is ignored. (f) FAILED "moving" leaves lists unchanged; CANT_BE_DISENCHANTED fills `guard.cant`. (g) Loot window with money, then dust, then an unrelated item: only the dust is learned. (h) No loot window: delta path records. (i) Trade open during delta: not learned. (j) Quality switched off withdraws the proposal. (k) After success and before loot the button ignores presses. (l) PostClick always leaves `type` nil. (m) Paused stays paused after opening options.

---

## 5. Tooltip rules (drawn by `UI/Tooltip.lua`)

Function: `UI.Tooltip.Lines(link, context) -> { { left, right, kind }, ... }` is pure and testable; the hook only paints it. `context` = `{ bag, slot }` when known.

**Where.** `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)`; fallback `HookScript("OnTooltipSetItem")`. On `GameTooltip` always; on `ItemRefTooltip` and the comparison tooltips when `de.tipAll`. Skip forbidden tooltips; whole handler in `pcall`; only one block per tooltip refresh (mark the tooltip with the link just painted and clear on `OnTooltipCleared`).

**Gate.** `de.tip` on; modifier `de.tipKey` held (`nenhuma, alt, shift, ctrl, altshift, altctrl, ctrlshift, todas`); then:
- weapon/armor quality 2..4 that passes `DE.CanDisenchant`: blocks 1-4;
- enchanting material: block 5 and the price line;
- reason `jogo_recusa`: one grey line "não pode ser desencantado"; anything else: nothing.
Item not loaded: nothing now, repaint when `NS.WhenItem` answers and the tooltip still shows the same link.

**Blocks**
1. Title (`de.tipTitle`): "Desencantar" left; right "nível N" (`de.tipIlvl`), "ID n" (`de.tipID`).
2. Expected (`de.tipExpected`): per yield "icon name  min-max x" and right "75%  · 4s 10c cada" (`de.tipPrices`); with `de.tipRange` the right side shows price x min to price x max. Unknown price "sem preço". A yield under 1 % is written "0,5%". Mixed with own results: small "seus dados: N desencantes" when n >= 10; `uncertain` -> "(tabela sem fonte para este nível)".
3. Value (`de.tipValue`): "Valor esperado" right `net` + source and age of the data; partial -> "valor parcial".
4. Verdict (`de.tipVerdict`): "Melhor uso: desencantar 1g 20s · AH 80s · vendedor 12s", best one highlighted. If in the queue/guard with a reason: "Fora da fila: parte de um conjunto".
   Real history (`de.tipReal`): "Seus desencantes deste item: N", per material times and average quantity (share of TIMES, not of quantity); with `de.tipDist` the quantity distribution, largest quantity first.
5. Material: price with source; "vem de" (`de.tipSources`): up to `de.tipMax` items, most frequent first, with times and share, then "e mais N itens (x%)".
6. With `de.tipZero` false, blocks that would only say "sem dado" are not drawn.
High value enchants and enchant recipe tooltips are separate (UI/Recipes).

**Settings** (`de`): `tip` true; `tipAll` true; `tipKey` "nenhuma"; `tipTitle` true; `tipIlvl` true; `tipID` false; `tipExpected` true; `tipPrices` true; `tipRange` false; `tipValue` true; `tipVerdict` true; `tipReal` true; `tipDist` false; `tipSources` true; `tipMax` 5 (1..20); `tipZero` true.

**Tests.** `Lines` for: green sword ilvl 60 (dust 22 %, essence 75 %, shard 3 %), epic below 40, shirt (empty), Strange Dust with 7 sources and max 5, modifier not held (empty), partial prices.
