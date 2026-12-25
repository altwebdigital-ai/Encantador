# 50 - Enchanting

Covers: `Enchant/Apply.lua` (`NS.Apply`), `Enchant/Convert.lua` (`NS.Convert`), `Enchant/Craft.lua` (`NS.Craft`).

Conventions: see the top of `10-base.md`. Uses `Prof`, `Bags`, `Mats`, `Prices`, `Trade`, `Orders`, `Shop`.

---

## 1. Enchant/Apply.lua - `NS.Apply`

**Purpose.** Apply an enchant to an own item, to the customer's item in trade slot 7, or many times in a row (skill-ups, several items). One press = one cast. Decides when a "replace the existing enchant?" question may be answered for the player.

### 1.1 API

- `Apply.Recipes(filter) -> { recipe, ... }` for the page: `filter = { slot, text, diff = { [1..4]=bool }, onlyMats = bool, fav }`; each with `craftable`, `diff` (1 orange, 2 yellow, 3 green, 4 grey), `skillUp` (bool or nil), `cost`.
- `Apply.Targets(spellID, source) -> { target, ... }`; `source` = `"bolsas"|"vestidos"|"ambos"`. `target = { where = "bolsa"|"corpo", bag, slot, equip, guid, link, id, name, quality, ilvl, current = text|nil, ok = bool, reason }`.
- `Apply.SelectRecipe(id)`, `Apply.SelectTarget(target)`, `Apply.Selection() -> id, target`.
- `Apply.Status() -> state, text, can = bool`; states `escolha_receita`, `escolha_item`, `sem_material`, `pronta`, `substituir`, `lancando`, `combate`, `sem_api`.
- `Apply.Button(parent) -> button` (named `EncantadorApplyButton`, one instance).
- `Apply.Press()`: what the button does (called only by its OnClick, i.e. mouse or key binding).
- `Apply.OnTrade(id) -> bool, reason`: trade bar click.
- `Apply.SetRepeat(n)`: how many casts are wanted (1..99); `Apply.Left() -> n`.
- `Apply.Plan() -> { { id, target, done }, ... }`, `Apply.PlanAdd(id, target)`, `Apply.PlanClear()`: list of different items to enchant, consumed one per press.
- `Apply.CurrentEnchant(link, context) -> text or nil`.

Called by: UI/Enchant, UI/TradeBar, UI/Shop ("Encantar" on a list row), key binding, `Trade`.

### 1.2 Own item: rules

*Targets.* Equipped slots 1..18 (skip 4 shirt; 19 tabard) first or bags first according to `source`; bags via `Bags.Each`. Item must be weapon/armor, `Prof.Fits(id, link)`, quality in `apply.q1..q4`. Off-hand frills only for `offhand` recipes. Enchanting Vellum (38682): offered for every recipe if `C_Item.DoesItemExistByID(38682)` and it is in the bags. Native slot filter of the profession window is ignored: our own chips decide. Items still loading are shown with "carregando" and are not selectable.
Selection survives a refresh by guid (then link + place). If it vanished: deselect with the text "o item saiu das bolsas".

*Press*, in order; the first failure shows its text and stops:
0. The button must be visible (`IsVisible()`); a key press with the page closed only opens the page. 1. In combat -> "não dá para encantar em combate". 2. State `lancando` -> ignore. 3. `C_TradeSkillUI.CraftEnchant` missing -> `sem_api`. 4. Recipe learned. 5. Materials for one (`Prof.Craftable >= 1`), else list what is missing. 6. Target chosen. 7. **Re-read the target now**: same guid/link in that bag slot (else find by guid) or equip slot; not locked. 8. `Prof.Fits` again. 9. Player casting, moving, or cursor busy -> text. 10. **Replacement**: if `CurrentEnchant(link)` is not nil and `apply.confirmReplace` -> state `substituir` for 5 s: button text "Substituir <atual>?"; needs a second, different press (0.5..5 s). 11. A trade is open with an item in slot 7: refuse ("feche a troca ou use a barra da troca") so that the cast cannot land in the wrong place.
12. `pending = { id, target, link, at, replace = bool, kind = "proprio" }`; build `ItemLocation` (`CreateFromBagAndSlot` / `CreateFromEquipmentSlot`), `IsValid()`; `C_TradeSkillUI.CraftEnchant(id, 1, nil, location)` in `pcall`.
13. If `pcall` failed: second way once, in the same click: `CraftEnchant(id, 1)` and, if `SpellIsTargeting()`, click the item with `C_Container.PickupContainerItem` / `PickupInventoryItem`. If the cursor is still targeting afterwards, text "aperte Esc e tente pela janela de Encantamento".

*Result.*
- `UNIT_SPELLCAST_START` player/id -> state `lancando` (bar with the cast time from `UnitCastingInfo`).
- `UNIT_SPELLCAST_SUCCEEDED` same id and castGUID -> wait `BOLSAS`/`PLAYER_EQUIPMENT_CHANGED` up to 1 s; check that the item's enchant id changed (information only). Then: `Left` - 1, plan step done, `Shop.Add(id, -1)` if the recipe is on the list, `Prof.UseLimit` NOT applied (limit is for customers), log if there is an open trade (`meuitem`), `ENCANTOU(id, "proprio")`.
- `FAILED`, `INTERRUPTED` same castGUID -> back to `pronta`, reason from `UI_ERROR_MESSAGE` within 0.3 s; nothing is counted.
- Nothing starts within 2 s after the click -> drop `pending`, "o jogo não lançou o encantamento". An abandoned `pending` can therefore never count a later cast (E4E weak point).

*Skill-ups.* `apply.warnGrey` shows "não sobe mais a perícia" for trivial recipes. With `Left > 1` the same item stays selected and each press casts once.

### 1.3 Customer's item in the trade (`OnTrade`)

1. Trade open, slot 7 has an item, not reading. 2. Out of combat. 3. Recipe learned, `Prof.Fits(slot7.link)`; name-only (unknown slot) -> allowed. 4. Limit not 0 (else "desligado para clientes"). 5. State from `Trade.Enchants` is `pronto`; otherwise the click is a request for materials (Trade rule 6). 6. **Replacement**: if `slot7.enchanted` and `apply.confirmTrade`: the button shows "Substituir <atual>?" for 5 s and needs a second press.
7. `pending = { id, kind = "troca", link = slot7.link, at, replace }`; `CraftEnchant(id, 1)` in `pcall`; then `TradeRecipientItem7ItemButton:Click()` if the spell is targeting. One click handler, registered for `LeftButtonUp` only (PE fired on down and up).
8. Success -> `Trade.Cast(id)`; the order is only marked done when the trade completes. If `CraftEnchant` errors: "abra a janela de Encantamento e clique de novo" and, on the next click, `C_TradeSkillUI.OpenTradeSkill(333)` first.

### 1.4 Answering the "replace enchant" question

Events (registered through `NS.On`, dead ones are harmless): `REPLACE_ENCHANT(current, new)`, `TRADE_REPLACE_ENCHANT(current, new)`, `REPLACE_TRADESKILL_ENCHANT`. Also a post-hook of `StaticPopup_Show` for the popups with those names.
Answer YES by itself only if ALL hold:
1. `apply.autoConfirm` is on (default true). 2. There is our `pending`, younger than 8 s. 3. The kind matches (`proprio` with REPLACE_ENCHANT / TRADESKILL, `troca` with TRADE_REPLACE_ENCHANT). 4. The replacement was already accepted by the player: `pending.replace` is true (second press), or the confirmation options are off. 5. Not answered yet for this pending.
Then in the same frame: click button 1 of the visible popup (`StaticPopup_Visible` returns name, frame on new clients), fallback `C_Item.ReplaceEnchant` / `ReplaceEnchant` / `ReplaceTradeEnchant` and hide the popup; retry once in the next frame. Otherwise the game's own popup stays for the player. Enchants made by hand in Blizzard's window or by another add-on are never auto-confirmed.
If the question appears and we did NOT know there was an enchant (link not read), leave the popup to the player and learn the name for the text.

### 1.5 Window behaviour

The "Encantar" page needs no Blizzard window. `apply.openWith` (default false): show our window at this page when the Enchanting window opens. Button "Abrir Encantamento" calls `C_TradeSkillUI.OpenTradeSkill(333)`; if our add-on opened Blizzard's window and `apply.closeGame` is on, it is closed again with `C_TradeSkillUI.CloseTradeSkill()` when the page closes (never by hiding the frame: that broke Blizzard's button layout). Never open or close it in combat or in gamepad mode.

### 1.6 Settings (`apply`)

`source` "ambos"; `q1` false; `q2` true; `q3` true; `q4` true; `onlyMats` false; `d1..d4` true (difficulty chips); `confirmReplace` true; `confirmTrade` true; `autoConfirm` true; `warnGrey` true; `openWith` false; `closeGame` true.
Difficulty comes from `GetRecipeInfo().relativeDifficulty` / `canSkillUp`, readable only while the profession data is loaded; otherwise the last known value is used and greyed.

**Tests.** Target moved between selection and press (new slot used); replaced by another item (stops); existing enchant needs two presses; auto-confirm only with pending of the same kind and age; popup from a manual enchant untouched; success reduces the shopping list once; 2 s without start clears pending and a later cast of the same recipe does not count; trade cast success then trade cancelled -> order not done; `CraftEnchant` raising -> second way once; 2h item offered for weapon recipe, off-hand frill not; combat.

---

## 2. Enchant/Convert.lua - `NS.Convert`

**Purpose.** Turn 3 lesser essences into 1 greater and back, with secure buttons.

**API**
- `Convert.List(scope) -> { { id, to, take, give, have, times, want, reason }, ... }`; `scope` = `"tudo"` (all convertible essences in bags) or `"troca"` (essences of the current customer whose conversion helps the order).
- `Convert.Button(i, parent) -> secure button` `EncantadorConvert1`..`EncantadorConvert10` (created once, out of combat).
- `Convert.Assign(i, itemID or nil)`.

**Rules**
1. `SecureActionButtonTemplate`, `type = "item"`, `item = "item:ID"`; `RegisterForClicks("AnyDown", "AnyUp")`; attributes change only out of combat. PreClick checks `Bags.Count(id) >= take`, free slot, no cast in progress; otherwise clears `type` for that press.
2. After the press: compare counts on `BOLSAS`, up to 1.5 s. Converted when the source fell by `take` (or `take * k`) and the target rose: with a customer selected in a trade, move the held materials of the order from one id to the other (`Orders.Note` kind `material`), so "missing" stays right. No change -> nothing is counted.
3. `want`: for scope "troca", how many conversions are needed so that the order's need is covered.
4. Hint of value: "3 menores = 2g 10s · 1 maior = 2g 40s" with `Prices`; the better side is highlighted.
5. On the trade bar the buttons live in their own holder, parented to UIParent and placed by screen coordinates, hidden at `PLAYER_REGEN_DISABLED`: the bar itself must stay unprotected because the trade can close in combat. Not shown in combat; in instances only from the page, not on the trade bar.
Settings: `convert.on` true (shows the buttons under the trade bar).
**Tests.** Two of the lesser -> disabled; conversion moves held materials; unchanged count after 1.5 s -> nothing.

---

## 3. Enchant/Craft.lua - `NS.Craft`

**Purpose.** "Ofício": simple crafting of any profession from our window, with quantity, favourites and messages about materials.

**API**
- `Craft.Lines() -> { { line, name, icon, known, read = bool }, ... }`; `Craft.Line() -> skillLine`; `Craft.SetLine(line)`.
- `Craft.List(filter) -> { { id, name, icon, amount, fav, link, diff }, ... }`; `filter = { text, showAll }`.
- `Craft.Select(id)`, `Craft.Selected()`, `Craft.SetQty(n)`, `Craft.Qty() -> n`, `Craft.ToggleFav(id)`.
- `Craft.Make() -> bool, reason`: inside a click.
- `Craft.Send(id, qty, what)`; `what` = `"materiais"` (header + list) or `"link"`.

**Rules**
1. Recipes of a profession are read live whenever the player opens that profession's window (his own; not linked or guild): `GetAllRecipeIDs`, `GetRecipeInfo` learned, schematic reagents; saved in `oficio.lines[skillLine]` (char). No shipped recipe lists. Not read yet -> empty state with button "Abrir <profissão>" (`OpenTradeSkill` in the click).
2. Lines known by the character: `GetProfessions` + `GetProfessionInfo`; ids 333, 185, 129, 356, 171, 164, 202, 182, 165, 186, 393, 197.
3. `amount` = min over reagents of `floor(Bags.Count/need)`. Default list: amount >= 1; "mostrar tudo" lists all. Favourites first, then name.
4. Quantity 1..999, typed; clamped to `amount` when amount > 0. Controls: "-", "+", "máx".
5. *Make*, inside the click: selected, `amount >= 1`, out of combat, not casting. Enchanting: rods and similar -> `CraftRecipe`; item enchants are sent to the "Encantar" page instead. Others: if another profession is loaded, never switch away from a linked/guild view (reason); remember which was open; `OpenTradeSkill(line)`; `CraftRecipe(id, qty)` in the same click; restore the previous profession, or close if none was open and qty < 2 (closing stops a batch). If the data of the line is not ready in the same click: "janela aberta: clique de novo".
6. Counts refresh on `BOLSAS` (this replaces the refresh by loot messages).
7. *Send*: to the selected customer with `Msg.Say`, route auto.

**Saved** (`oficio`, char): `lines` {} map skillLine -> { recipes = { [id] = { name, reagents, icon } }, at }; `fav` {} ; `line` 333; `showAll` false.
**Tests.** Amount; clamp; guild view refuses; previous profession restored; batch keeps the window open.
