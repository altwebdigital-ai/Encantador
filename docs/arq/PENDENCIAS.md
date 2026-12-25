# Integration notes (from the builders' reports)

Facts about the REAL modules that differ from, or add to, the specs. Screen builders and the integration pass read this file. The coordinator keeps it.

## Real shapes
- `Prof` recipe reagents: named fields `{ { id = itemID, count = n }, ... }`. `Prof.Missing` lists only what is short (`{ id, have, need, missing }`). `Prof.All(filter)` hides hidden recipes by default (`hidden = true` only those, `"todas"` both). Proc enchants: record `short = "Proc"`, `Prof.Short(id)` returns the effect name. Extra: `Prof.OneHandOnly(id)`; option `receitas.favFirst` (account, true).
- `Bags.Each` also visits the reagent bag: disenchant code skips `bag > NUM_BAG_SLOTS`.
- `Learn.Yields` returns only the yields list (each with `avg` per drop, `dist`); `Learn.Import` returns items, disenchants. `DE.Verdict(info, cost)` always returns a table. `DE.CanDisenchant` reasons: `carregando, tipo, qualidade_baixa, qualidade_alta, nao_equipa, ferramenta, jogo_recusa`. `Prices.Status()` lines have `text, ok, source`.
- `Group.Members()` excludes the player. Extra public: `Group.InviteWord/NeedsCheck/MatchFormat/CleanName`; `Chat.Info/IsMine/EventSource/SourceLabel/Suggested/ReasonText/Visible/EvaluateLine`; `Mage.ItemText`.
- `Orders.Request` returns `isRepeat = true` for active customers. Extra: `Orders.DoneCustom(key, i)`, `Orders.Hover(key)`. Order fields added: `owe, edited, touchedAt, startedAt, tradeAt, test, inviteReason`. Orders made by `/enc simular` carry `order.test`.
- `Ledger.Add` ignores a second entry with the same unique `src` (one containing ":"). `Ledger.Thank(key)` without copper = "send now if owed". `Ledger.Total("hoje")` covers the whole account.
- Mark state changes emit `OPCAO("mark", "state")`.

## Owed between modules
- Trade -> Ledger: pass `src = "troca:<unique>"` on each trade payment.
- Relay: `Relay.Reachable(name, callback)` returns true/false, or nil and calls back later (Chat calls it).
- Who: `Who.Cover` `getKey()` may return `key, true` to force a lookup.
- Shop: `Shop.RemoveLists` receives the customer's display name.
- Msg: accept material lists as `{ { id, count } }` (positional) and as `{ { id = , count = } }` (named) for `order` / `mats` / `missing`, and copper numbers for `money`.

## For the screens
- UI.Orders: call `Orders.Hover(key or nil)`; use `Orders.DoneCustom` for extra lines; the x button uses `Orders.Close` when `Orders.Remove` returns false; `order.inviteReason` holds the "not invited" reason.
- UI.Popup: the `contar` card receives `{ id, key, name, copper }`; one click calls `Ledger.SetKind(id, "pagamento")`.
- Ask with `NS.Confirm` before `Orders.DeleteHistory`, `Ledger.Wipe`, `Learn.Purge`: none of them asks by itself.
- A window that contains a secure button cannot be shown or hidden in combat: use `win:Open()/Close()` and never `escClose` on it (use `Kit.ProxyEscape`).
- Kit: use `Kit.Stack` / `Kit.Flow` instead of fixed positions (bigger fonts overlap fixed layouts).

## To verify in game (beyond `00-visao.md` section 7)
- `IsPlayerSpell` for recipe spells; `OpenTradeSkill(333)`; `TRADE_SKILL_CLOSE` after a new `TRADE_SKILL_SHOW`.
- `/who` macro through the cover, `WHO_*` strings, `SetWhoToUi`; channel ids 42 (Services) and 23 (WorldDefense); `/tm 0` then `/tm N` in one click; `inviteAccepted` flag; raid conversion from code.
- `C_ChatInfo.PerformEmote` / emote from code; group list ready within 10 s of login.
- `FCF_OpenNewWindow` taint; sound kits 5958, 7194, 8959.
- `MenuUtil`, colour picker, `SetBinding`, `SetResizeBounds`, Esc order of `UISpecialFrames`.

## Added after the second wave of reports

### Real shapes
- Queue list item also has `key, guard, reason, extra`. Extra API: `Guard.Allow`, `Guard.IsAllowed`, `Guard.SetsReadable`, `Queue.Snooze`, `Queue.CAST_MODE`. Without an item guid, "Guardar peça" and "Desencantar mesmo assim" return false: the screen says so. `filaChar` also has `session`, `total.mats`. Only the LEFT mouse button arms the disenchant button. The Queue already hides and restores its window around combat: screens do not duplicate that.
- QueueWindow must expose `IsShown()`; its X calls `Queue.Snooze()`; `Close()` alone does not snooze.
- Trade: `Trade.Reread`, `Trade.Entry(id)`, `Trade.MissingText`, `Trade.Fake`; `Trade.State().accepted = { mine, theirs }`, `casts = { [id] = n }`. Payments use `src = "troca:<time>-<n>"`.
- Apply: `Apply.Armed()` (text "Substituir X?"), `Apply.Casting`, `Apply.KindOf`, `Apply.OpenGame`, `Apply.CloseGame` (call when the Encantar page closes). Convert: `Convert.Place(frame, dx, dy)` puts its standalone holder beside the trade window; `Convert.Holder()`. Craft: `Craft.Open()`.
- New signals: `APLICAR`, `CONVERTEU(id, n)`, `OFICIO(line)`. New char data: `apply.diff`.
- Vocab extras: `Vocab.SLOT_EN`, `Vocab.Fold`, `Vocab.Capital`, `Vocab.Trim`. People: `People.IgnoredText`, `People.MAX_NAME`. City: `City.SameFaction`.
- Player text: `string.lower`, `%s`, `%a`, `%d` corrupt accented bytes: use `Vocab.Lower` / `Vocab.Trim`.

### To verify in game (add)
- Disenchant button: order PreClick, action, PostClick; `target-bag` / `target-slot` with spell 13262; `useOnKeyDown`; order of SENT, SUCCEEDED, LOOT_READY and the item leaving the bag; `SPELL_FAILED_*` texts equal to `UI_ERROR_MESSAGE`; `IsUsableItem` on gear; inventory slot 18. First test with a worthless green.
- `CraftEnchant(id, 1, nil, ItemLocation)` with Enchanting closed; `TradeRecipientItem7ItemButton` / `ClickTargetTradeButton(7)`; whether add-on code may answer the replace-enchant popup; 6th return of `GetTradeTargetItemInfo`; `type=item` with `item:ID` on essences.
- `GetUnitName(unit, true)` format; `ChatFrameUtil.SendTell`; non-English recipe name formats.

### AH engine (real `AH/Scan.lua`, `AH/Shop.lua`)
- Extra API: `Scan.ReadMats(ids)`, `Scan.Totals()`, `Scan.ReasonText(reason)`; `Scan.Candidates(refresh) -> rows, pending, reason`; `Scan.State()` also has `kind, pages, loading, next, open` (`next` = the row for "Conferir o próximo"); `Scan.Forget` takes a purchase (`row.purchase`) or its position in `Scan.Pending()`.
- `Shop.Cost(materials) -> { missing, all, unpriced, text }`; `Shop.SaveList(name, materials, ownerKey)`; `Shop.ForFavs("cada") -> { { id, name, materials } }`.
- UI.AHTab: the engine does not enforce the 0.5 s between the quote appearing and Buy: the screen ignores a Buy click earlier than 0.5 s after `quote.at`. Read the expiry as `quote["until"]` (Lua keyword). Extra `row.reason` values: `conferir`, `nao_visto`, `sem_leilao`. `hidden` may hold more keys than the three of the spec: show the ones the screen knows and sum the rest as "outros".
- A list item's `max` only lowers "compre até". Unconfirmed purchases count against the session budget.
- To verify in game: link suffix equals the AH key's `itemSuffix`; `SearchForItemKeys` with level and suffix 0; `PlaceBid` without extra confirmation; gold dropping before `AUCTION_HOUSE_SHOW_ERROR`; taint from `SearchBar:StartSearch`; Auctionator's full-scan flag (not found in the installed version).

### Outgoing messages (real `Svc/Msg.lua`, `Svc/Answers.lua`, `Svc/Ads.lua`, `Svc/Relay.lua`)
- `Msg.Send` opts: `text` (replaces the template), `reply`; `Msg.Say` opts: `key`. `Msg.Preview(key, text, vars)`, `Msg.Length(text, vars)`, `Msg.NotFoundName`; `Msg.Keys()` rows have `default`. Char key `ads.list` (frozen list when `ads.auto` is off).
- `Answers.ImportText(replace)` and the other destructive functions do not ask: the screen calls `NS.Confirm` / `Kit.Ask` first. Refusal reasons returned by Msg/Ads are shown through `NS.T`.
- Same text to the same target is refused for 3 s (manual) / 5 s (automatic).
- Owed: Orders and Trade pass `mats` to Msg as text; passing the material list lets Msg wait for item names (integration task).
- To verify in game: LayerCake line format (the layer filter may do nothing); whispers sent from timers; GUID as 12th chat argument; `GetChannelInfoFromIdentifier`; Services zone 42; macro limits.

### Rule that replaces `40-atendimento.md` section 8 steps 8 and 10 (as implemented and tested in `tests/t_chatreal.lua`)
- Step 8: a trigger-word hit is only recorded in `verdict.triggers`; `hasEnchant` / `hasRequest` come from `Match.Read` alone (player-added triggers count as both there, factory ones do not).
- Step 10: normal strictness needs a request AND an enchant word or recognised recipe; `strict = "amplo"` accepts an enchant word alone; `words.genLearned` on: a bare enchant (name, "+7 stam chest", enchant link) with no other conversation passes.

### Guard
- Rule 15 comparison runs when `guard.betterAH` is on, or the piece is unbound and `guard.boe` is not "sempre". A bound piece is never treated as bought.

### Facts read from the player's real saved files (2026-12-25, read-only)
- **`GetRealmName()` returns "" on Forever**: Enchanting4Ever keyed the character as `"Azr-"` and prices as `"-Horde"`; Ace add-ons as `"Name - "`. Never treat an empty realm as "unknown"; `Prices.RealmKey()` gives `"-Horde"`.
- `UnitName("player")` is the first name only; two characters of the account share it (the surname differs). Per-character data must live in `EncantadorCharDB`, never in a table keyed by `UnitName`.
- Import ran against the real files: 42 recipes + skill + 42 prices (E4E), 1 filter word (PE), 2 learned items + 3 never-disenchant items (DP); second run asks first. New signal `IMPORTADO(key, lines)`; `Import.Run` asks by itself (the screen does not ask again).
- Scan: new saved key `ah.mailSeen` (default false); a copy appearing with the mailbox closed is treated as old once `MAIL_SHOW` has fired. Buyer = `UnitGUID("player")`. To verify in game: `MAIL_SHOW` / `MAIL_CLOSED` fire.

### Screens (service, disenchant, AH)
- Saved keys to add to `00-visao.md`: `receitas.sort`, `ui.sub.desencantar`. Slash: `/enc avisos`, `/enc fila`, `/enc ah`. `Guard.Unskip(key)` (guid, or link without guid).
- "Poucos leilões" = fewer than 5 units of the main material on sale (chosen by the builder). Minimising an order card writes `order.folded` directly.
- To verify in game: `/targetexact First Last`; `CraftEnchant` from a list-row click; TradeFrame existing at `TRADE_SHOW`; `INV_*` icon names; AH tab with and without LibAHTab, frame levels over the AH; tooltip `data.guid`, `OnTooltipCleared`, `RefreshData`; `PlaceBid` from a Kit button; `GetBindingKey("CLICK EncantadorDEButton:LeftButton")`; real font widths.
