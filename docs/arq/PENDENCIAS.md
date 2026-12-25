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
