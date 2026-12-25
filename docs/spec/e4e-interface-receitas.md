# Behaviour spec: main interface, recipes, shopping, prices, disenchant, What's New

Source analysed: "Enchanting4Ever" v0.37.1, client Interface number 16001 ("WoW Forever", a Classic-rules world on the modern retail-style API).
Scope: UI.lua, Recipes.lua, Shopping.lua, Prices.lua, Disenchant.lua, WhatsNew.lua, CHANGELOG.md. A few rules from Core.lua / Chat.lua / TradeBar.lua are summarised only where these files depend on them; the other spec owns those.
This document describes behaviour only. Wording of the original is not reproduced beyond short labels; write your own texts.

Conventions: "lead" = a customer record (potential client or client). "Recipe ID" = the enchant's spell ID.

---

## 0. Shared foundations

### 0.1 Internal event bus
Modules talk through named events. Each listener runs inside `xpcall` with `geterrorhandler()`, so one failing listener never stops the others.
Events used by this scope: READY, LEADS, SELECTION, ORDER, RECIPES, RECIPES_UPDATED, FAVORITES, RECEIVED, PRICES, GOLD, SHOPPING, SHOPTAB, WORKMODE, WINDOWLOCK, IGNORED, UNSEEN, MINIMAP.

Chat output: normal print (addon prefix) for results/errors; "hint" print for tips, suppressed when setting `chatHints` is false.

### 0.2 Saved variables (`Enchanting4EverDB`, account-wide)
| Key | Shape / meaning |
|---|---|
| `chars["Name-Realm"]` | per character: `recipes[id] = { name, reagents = { {itemID, count} } }`, `skill = {level, max}`, `recipesStale` (bool), `bookLink` (string), `favorites[id]=true`, `limits[id] = {off=true}` or `{left=n}`, `shopping[id]=quantity`, `shopUseBags` (nil means true), `gold = {total, log[]}`, `paymentID`, `jobs[]` (active leads saved at logout) |
| `gold.log[]` | newest first, max 50: `{name, copper, time, id, casts={[recipeID]=n}?, theirMats={[itemID]=n}?}` |
| `prices["Realm-Faction"][itemID]` | `{ price (copper), time (epoch) }` |
| `settings` | see 0.3 |
| `layout` | `{ leftW, midW, slotsCollapsed }` |
| `windowSize` | `{ w, h }` |
| `windowPos` | `{ point, relPoint, x, y }` |
| `minimized` | bool |
| `minimap` | `{ angle = 215, hide = false }` |
| `settingsTab`, `messagesTab` | last open settings tab / message group |
| `lastSeenVersion` | for What's New |
| `ignoreWords[]`, `ignoredPlayers[author]`, `triggerWords[]`, `alert`, `sounds`, `soundKits` | chat filtering and sounds |
| message templates | one string per key: `greeting`, `msgOrder`, `msgMats`, `closing`, `msgBook`, `msgMissing`, `msgReceived`, `msgAdvert`, `msgAdvertTail`, `msgAdvertMore`, `msgRecipe`, `msgNoMats`, `msgFastMissing`, `msgInvite`, `msgOtherCity`, `msgPartial`, `msgThanks`, `msgCommands`, `msgCommandNone`, `msgDidYouMean`, `msgLoading`, `msgMageInvite`, `msgMageFood` |

### 0.3 Settings (`db.settings` unless noted), type and default
Window: `scale` num 1; `opacity` num 0.96; `opacityAwayOn` bool false; `opacityAway` num 0.5; `locked` bool false; `escKeepsMini` bool false; `escIgnore` bool false; `chatHints` bool true; `theme` string "purple".
Requests: `popup` bool true (this is "Work ON/OFF"); `popupOpen` bool false; `popupSeconds` num 20; `channel`, `say`, `yell`, `whisper` bool true; `showGeneral` bool true; `db.alert` bool true; `hlInvite` bool true; `hlColor` index (nil = 1); `hlTextColor` index (nil = 1); `hlLine` bool true; `hlLineAlpha` num 0.35; `hlBlock` num (nil = 14); `hlIcon` num (nil = 14); `lifetime` minutes 10.
Jobs: `jobFromTrade` true; `autoFill` false; `autoAddAsked` false; `autoInviteRequests` false; `whoLookup` false (mutually exclusive with the previous); `minLevelOn` false; `minLevel` 60; `autoInviteFavoritesOnly` false; `skipOtherTowns` false; `autoInviteGeneral` false; `warnNoMatch` (nil = true); `autoInvite` true (invite whoever whispers "inv"); `townFilter` "off"; `hideOtherTowns` true; `markCustomers` (nil = true); `markIcon` 1; `autoAcceptInvites` false; `acceptOnlyClients` true; `tradeBar` true; `tradeBarCount` 5.
Messages: `adFromFavorites` true; `adLFW` false; `greetingBook` (nil = true); `inviteWhisper` true; `thanks` true; `answerCommands` false.
Sounds: `sound` true; `joinSound` true; `tradeSound` true; `soundVolume` (nil = 100).
Disenchant: `deTooltip` true.
Mage: `mageOn` (nil = true); `mageAutoInvite` (off); `mageOff[destKey]`; `mageConjureOff[water|food]`; `mageConjureInvite` (off).

---

## 1. Main window frame

**See / do.** One movable, resizable window, strata DIALOG, top-level, clamped to screen. Three columns under a 40 px header.

```
+--------------------------------------------------------------------------------------------+
| [icon] Title            [Work: ON][Mark: OFF]  Gold received 12g  3g/hr   [Advertise][Settings] | [lock][-][x]
|        Enchanting 225/300 - 87 recipes                                                      |
+----------------------+|+--------------------------------+|+---------------------------------+
| Potential Clients /  |||[Order][Shopping 2]    [Scan AH]|||Recipes 87      [Update][Link book]
| Clients  3           |||                                |||[slot chips 4 x 3]               |
| (client cards)       ||| customer card / order / mats   |||[All][Favorites][Other][Slots][search]
| (request cards)      |||                                |||recipe rows                      |
| [Auto invite: ..]    |||                                |||                                 |
| [City check: ..]     |||                                |||                                 |
| [Level check: ..]    ||| [Send order][Ask for mats][Clear]||                               (grip)
+----------------------+|+--------------------------------+|+---------------------------------+
```
(Actual right-side header order, right to left: close x, minimize -, padlock, thin divider, Settings/Back, Advertise.)

**Sizes.** Default 960x620; min 780x340; max 1600x950. Left column 230 (210..420); middle 330 (290..640); right column takes the rest, minimum 300. Splitters 8 px. List content leaves a 14 px gutter for a slim scroll bar.

**Rules.**
1. Size and layout are clamped on creation; missing layout keys get defaults.
2. Position: saved anchor, else centre.
3. When columns do not fit, shrink the middle first, then the left, never below their minimums.
4. Splitter drag: hover tints it with the accent and shows a "resize" tooltip; while held, an OnUpdate reads the cursor (divided by effective scale) and recomputes the layout.
5. Bottom-right grip resizes (`StartSizing`); on release the size is saved. Resize bounds use `SetResizeBounds`, falling back to `SetMinResize`/`SetMaxResize`.
6. Header drag moves the window unless `locked`; after dragging the window is re-anchored TOPLEFT relative to UIParent BOTTOMLEFT and saved.
7. While shown: refresh every 10 s (ticker cancelled on hide), and on BAG_UPDATE_DELAYED, PLAYER_TARGET_CHANGED (immediate) and GET_ITEM_INFO_RECEIVED, SPELL_DATA_LOAD_RESULT (debounced 0.3 s).
8. A full refresh in the main view marks all non-active leads as seen and fires UNSEEN.

**Workarounds.** The window is built in several functions because of Lua's 60-upvalue and 200-local limits. Window build and minimap build are each wrapped in `xpcall` so one cannot block the other; the Settings build is wrapped in `pcall`, and each settings page is wrapped separately.

## 2. Header title and recipe summary
Shows icon (Trade_Engraving), addon title, and below it "Enchanting cur/max - N recipes" (skill part omitted if unknown). With zero recipes an orange line asks the player to open the Enchanting window once.

## 3. Work ON/OFF button
Header button. Toggles `settings.popup` and fires WORKMODE. ON = green text, accent border; OFF = grey. Tooltip: ON lets requests pop up with the window closed and allows automatic invites; OFF stops automatic invites, requests only accumulate and are counted on the minimap badge. A minimized window counts as closed. Also `/ench work`.

## 4. Mark myself (header button)
**See.** "Mark: ON / OFF", or orange "Re-mark!".
**Trigger.** Click; GROUP_ROSTER_UPDATE.
**Rules.** It is a `SecureActionButtonTemplate` with attribute `type1 = "macro"`, registered for AnyUp and AnyDown; PreClick (skipped in combat) writes `macrotext1` from `ns.MarkMacroText(isOn)` (other spec). PostClick (ignored on the down phase and in combat) flips its own remembered state (the game hides the current raid icon from addons, so the state is tracked by the button). If the member count changes while ON/lost and count > 0: state becomes "lost", button says Re-mark!, a hint is printed; clicking restores. If count is 0, state resets to OFF.
**API.** `GetNumGroupMembers`, `InCombatLockdown`.
**Quirk.** Addons cannot place raid icons; only a real click on a secure button can.

## 5. Gold counter
**See.** "Gold received <coins>   <coins>/hr". Below 880 px window width the label is dropped (and Advertise becomes "Ad", 36 px instead of 80).
**Rules.** All-time total of this character. Per hour appears from `ns.GoldPerHour()` (computed over at least 15 minutes). Re-painted on GOLD, on resize and every 60 s.
**Controls.** Left click: `ns.TogglePayments(anchor)` (payments editor, other spec; if missing prints "restart the game"). Right click: `ns.ResetGoldSession()`. Hover (not while the payments panel is open): character total, session total, per hour with session length (h/m), all characters (`ns.AccountGold()`), up to 10 recent payments, and the click hints. `/ench gold reset` clears totals.

## 6. Advertise button
Opens a context menu (`MenuUtil.CreateContextMenu` with `ns.BuildAdvertMenu`); without MenuUtil prints a slash-command hint. Tooltip previews `ns.AdvertText()` cut at 110 characters and says whether it was generated from favorites.

## 7. Position lock (padlock)
Toggles `locked`; icon textures LockButton-Locked-Up (gold) / Unlocked-Up (grey); tooltip reflects state; stays in sync with the Settings toggle through WINDOWLOCK. (The click also calls an optional `ns.RefreshSettingsChecks` that does not exist, so an open settings page may not repaint until reopened.)

## 8. Minimize
"-"/"+" button. Pins the top-left corner first, stores `minimized`, hides grip, disables resizing, sets height to 42 (header only) or the saved height, hides the views, fires WORKMODE (so popups follow Work). Restored at next login. Clicking Settings, or opening on a specific lead/tab, restores it.

## 9. Escape key behaviour
Uses a hidden proxy frame (named, inserted into `UISpecialFrames`) instead of the window itself. The proxy is "shown" only while Esc should act: window shown, not `escIgnore`, and not (minimized and `escKeepsMini`). When the game hides the proxy (Esc): minimize if `escKeepsMini` and not minimized (inside pcall), else close. A "syncing" flag stops the addon's own hide from triggering this. Re-synced on window OnShow, OnHide, minimize, and setting changes. `escKeepsMini` and `escIgnore` are mutually exclusive.
Note: the window's OnShow/OnHide are set with SetScript, so the sync must live inside them (an earlier hook would be overwritten).

## 10. Opening and closing
`ns.ToggleWindow(target, lead)`: target "settings" or main. Closes if already shown with the same view and no lead given. If a lead is given it is selected. If nothing is selected, the player has not deliberately deselected, and there are leads: select the first active job, else the first lead. A given lead also switches the middle column to the Order tab.
`ns.IsWindowShown()` is false when minimized.
Entry points: `/ench`, `/ench settings|options`, minimap, addon compartment.

## 11. Minimap button
32 px button parented to Minimap; default angle 215 deg, radius = half minimap width + 5; drag moves it around the edge (angle saved). Left click window, right click settings. Red badge with the number of unseen non-active leads (hidden at 0). Tooltip: name, click actions, Work state, drag hint. `/ench minimap` hides/shows.

## 12. Addon compartment
`.toc` fields `AddonCompartmentFunc`, `...OnEnter`, `...OnLeave` point to three global functions: same click behaviour and a short tooltip.

## 13. Themes (accent colour)
Five swatches: Arcane (0.71,0.55,1.00), Frost (0.40,0.70,1.00), Nature (0.35,0.85,0.55), Gold (1.00,0.82,0.30), Fire (1.00,0.45,0.45). Changing recolours in place every registered border, primary button, accent texture, segmented switch and tab. Only "accent" elements change; backgrounds stay dark grey (window 0.065, buttons 0.135).
Look: flat 1 px border boxes built from WHITE8x8; `BackdropTemplate` only when `BackdropTemplateMixin` exists.

## 14. Custom slim scroll bar
Used by all lists. 6 px thumb (min height 18) inside the scroll frame's right side; hidden when nothing to scroll. Drag thumb, click track to page 90% of the view, mouse wheel 40 px per notch. Content width follows the frame width minus 14.
Quirk: the Blizzard template puts bar and arrows outside the frame, overlapping the next column.

---

# Left column

## 15. Potential client cards
**See.** Card with: name (gold), age ("Xs" under 60 s, else "Xm"), flags "M" (already messaged), "Invite sent", other town (orange). Second line by priority: "Order: N enchants" (or "Suggested:" when the order was auto-filled) / first matched enchant label plus "+N" / "Wants: <slots>" / "General request". Then the full chat message wrapped; card height follows the text. Buttons Message, Invite, Ignore, and x (dismiss; they may request again).
Card colour: selected = accent tint and accent border; invited and not selected = green.
**Rules.** Click selects/deselects (rule 17). Message: `ns.MessageLead`. Invite: `ns.CheckThenInvite(lead)`; if it returns "warned", `ns.CoverInvite(button, getter)` prepares the secure overlay used for the /who check; hover over Invite also calls CoverInvite. Ignore: `ns.IgnoreLead`. x: `ns.RemoveLead`. Slot names from `ns.SLOT_LABEL`; town from `ns.OtherTown(lead)`.
Re-wrap: when the column width changes, cards are re-measured next frame (text width must be set before the text to get the right height).
Empty state: text saying no potential clients yet and that chat is being watched.

## 16. Client cards (active jobs)
Listed above potential ones; section headers "CLIENTS n" and "POTENTIAL n". 50 px card with Finish button (`ns.FinishJob`), dot and name: in party (green dot, green card); started by trade and never grouped ("not in party", still green card); left the party (grey). Second line: "Order complete" / "N enchants d/t done" / "N enchants" / "N items received" / "no order", followed by " - <gold paid>".

## 17. Selection rules
Clicking the selected card deselects, except when the Shopping tab is open (then it just shows their order). A deliberate deselect is remembered (`userDeselected`) so reopening does not auto-pick. Fires SELECTION.

## 18. Quick invite switches (bottom of left column)
Three full-width buttons, repainted when the panel is shown and on WORKMODE:
- Auto invite: ON / OFF / "paused (Work OFF)". Click: `ns.SetAutoInvite(not current)` (turns City check off).
- City check: ON / OFF / "needs My town" (grey when `townFilter` is off). Click: `ns.SetCityCheck(not current)` (turns auto invite off).
- Level check: "needs City check" (disabled look, click ignored) or ON (min+) / OFF. Toggles `minLevelOn`.

---

# Middle column: Order tab

## 19. Customer card
Name large (gold) or "No customer selected". Status line: not in party yet / in your party / working, not in party / left your party; plus "added manually" (when the message field is empty or the manual marker), "paid <coins>", "order complete". Then the full message, then "Asked for: a, b, c +N more" (matches, max 3 shown) or "Mentioned: <slots>". Hovering the name shows a tooltip with message and asked line (for short windows). With no lead a sentence explains: select a customer or target a player and press + on a recipe.

## 20. "Order: <target>" button
Shown when the target is a player other than yourself and differs (case-insensitive short name) from the selected lead. Label uses the first 12 characters. Click: `ns.StartOrderFor(GetUnitName("target", true))`.
**Quirk.** `GetUnitName` may return a protected "secret" string: test with `issecretvalue`; if secret, hide the button (it cannot be compared or cut).

## 21. Order list
Title "ORDER", "ORDER d/t done" or "ORDER complete". Row (28 px pitch): label "Piece - <short effect>" (effect in gold; procs show the effect name; non "Enchant X - Y" recipes show the name minus "Enchant "; unknown recipe shows its ID), then buttons: done check "v" (`ns.ToggleDone`, all done or none), "-", quantity, "+", "x" (`ns.OrderAdd` with -1 / +1 / -999; quantity <= 0 removes the line). Finished rows: green border plus "Done"; partially done: "d/q done".
Casts on the customer's item during a completed trade mark lines done automatically (other spec).
Empty text depends on whether materials were already received.

## 22. "Add requested"
Visible when some matched enchant is not yet in the order; adds each missing one once.

## 23. Materials / Received block (customer side)
**Data.** `ns.MissingMats(lead)` returns (a) for each material of the whole order: need, received from the customer, missing; plus a completeness flag; (b) extra items the customer handed over that the order does not use. This is what the customer traded, not your bags.
**Lines.** "have/need  Name" (have capped at need; red while short, green when covered); extras "Nx Name (extra)" in blue (the "(extra)" tag only when there is an order). Last line "Material cost: 3g 36s" = `ns.CostOf(list,"need")` at known prices (with "+?" if some unknown); coin textures are converted to coloured letters g/s/c because icons misalign here. Header "MATERIALS", or "RECEIVED" with no order. Unloaded names show "...".
**Adaptive layout (keep at least 3 order rows).** Levels: 0 all; 1 hide customer message and mentioned line; 2 materials header/rule hidden (lines only) and its buttons hidden; 3 also drop the ORDER title. Pick the lowest level that fits the height. If more than 3 materials and level 1 does not fit, use two columns. Every material is always shown, one FontString per line (15 px). A truncated name abbreviates "Greater " to "Gr. " and "Lesser " to "Ls. ". Layout runs again next frame because wrapped text height is only known after layout.

## 24. Order action buttons
- **Send order** (accent primary, dimmed without a lead): if the order is empty, hint to pick an enchant; else `ns.SendOrder(lead)`.
- **Ask for mats**: shown when there is an order; calls `ns.AskForMats`. When everything has arrived it turns into green "All mats received" and does nothing.
- **Clear**: `ns.OrderClear`; hidden with no lead.
- **Tell them**: shown when something was received and the block is in full mode; `ns.TellReceived`.
- **Search AH**: shown when an unfinished enchant of the order needs something not in your bags (rule of feature 36) and block is full; calls `ns.SearchAH(ns.OrderMaterials(lead))`.

---

# Right column: recipes

## 25. Reading the recipe list (depends on Core; summarised)
**Trigger.** TRADE_SKILL_SHOW, TRADE_SKILL_LIST_UPDATE; NEW_RECIPE_LEARNED / SKILL_LINES_CHANGED (scan only if your Enchanting window is open; NEW_RECIPE_LEARNED otherwise sets `recipesStale` and hints).
**Rules.** Debounce 0.5 s; retry up to 3 times while the window is open and the list is not loaded. Refuse linked or guild profession views and any profession whose `professionID` is not 333. Keep only `learned` recipes: name from `GetRecipeInfo`, reagents from `GetRecipeSchematic(id,false).reagentSlotSchematics`, taking the first reagent option of each slot and `quantityRequired` (default 1). Save skill level/max. Save the book link from `C_TradeSkillUI.GetTradeSkillListLink` (pcall, reject secret), only obtainable while the window is open. Announce added (first 6 names) and removed counts. Fire RECIPES (and RECIPES_UPDATED if changed).

## 26. Update button and Link book button
- **Update**: `ns.UpdateRecipes()`: scan if window open, else `C_TradeSkillUI.OpenTradeSkill(333)` in pcall then scan; failing that, hint to open it. Red text and border while `recipesStale`; tooltip explains. Also `/ench scan`.
- **Link book**: without a saved link calls `ns.LinkBook()` (prints guidance). Else context menu `ns.BuildBookMenu` (whisper, chat box, channels; Guild greyed out because the game does not open that link from guild chat). Without MenuUtil puts it in the chat box.

## 27. Slot chips
Ten chips in rows of four: Cloak, Chest, Bracer, Gloves, Boots, Weapon, 2H, Shield, Neck, Off-Hand (keys: cloak, chest, bracer, gloves, boots, weapon, "2h weapon", shield, necklace, off-hand). Each shows the count of known enchants (grey label if zero). Width = (panel - 6 - 12)/4, min 40. Click filters; click again clears; choosing a slot while in Asked/Other mode returns to All.
Slot of a recipe = text between "Enchant " and " - " in the name, lower-cased, "neck" mapped to "necklace"; no match = "other" (rods, wands, oils). Slots such as ring/head/legs/shoulder have no chip.

## 28. Mode chips and Slots toggle
All (clears slot), Favorites (toggle; clears slot so all favorites show; pick a slot afterwards to narrow), Asked (label "Asked N"; recipes in the selected lead's `matches` or `asked`; occupies the two free cells of the third chip row, or sits in the mode row when chips are collapsed), Other (slot "other"). "Favorites N" shows the count. Slots toggle collapses the chips (`layout.slotsCollapsed`); collapsed it reads "Slots +" or "<active slot> +" (highlighted), expanded "Slots -".

## 29. Recipe search
Edit box, max 30 chars, placeholder, "x" clear button (tooltip) visible when non-empty; Esc/Enter drop focus. Rule: trimmed, lower-cased, plain substring of the recipe name (no aliases here; aliases belong to chat matching). Applies on top of every mode, on every keystroke.

## 30. Recipe list: filtering, ordering, rows
**Order of sorting.** (1) asked-for by the selected lead, (2) favorite, (3) slot mentioned by the lead, (4) strength descending, (5) name.
**Strength** (`ns.RecipeLevel`): highest item level among reagents x 10 + tier rank of the first word of the effect name (inferior 1, minor 2, lesser 3, none/other 4, greater 5, superior 6, major 7).
**Row** (32 px pitch): star; line 1 = tag ("Requested" accent, or "Slot" grey) + name without "Enchant " + suffix ("xN in order", or "xN on list" when the Shopping tab is open); line 2 = short effect, " - ", material cost. Buttons right to left: add (42 px "+ Add" or "+1" if already in order; 50 px "+ Shop" in shopping mode), Link (36), On/Off (44, only when needed). Name width shrinks when On/Off is shown. Requested rows are accent-tinted.
**Header** "Recipes N" (total known).
**Empty states**: no recipes yet; Asked with nothing asked; Favorites with none; otherwise "no match".
**Note.** A "craftable count" from bags is computed per row (`ns.CraftableCount` = min over reagents of floor(have/need); 0 with no reagents) but never displayed in this version. `/ench list` and `/ench all` print it (Core).

## 31. Auto-follow the customer's category
Only when the selected lead changes: collect slots of matched recipes, else slots mentioned. None: leave filters. Otherwise mode = All, scroll to top; exactly one slot that has a chip: filter to it.

## 32. Favorites
Star click toggles (`ns.ToggleFavorite`, fires FAVORITES); unfavorited star is desaturated at alpha 0.35. Favorites build the advertisement and limit auto-invite when `autoInviteFavoritesOnly`.

## 33. Row add, link, right-click, shift-click, tooltip
- Add in shopping mode: +1, or +5 with Shift. Otherwise `ns.EnsureClient()` (selected lead or one from the target); none: hint; else `ns.OrderAdd(lead,id,1)`.
- Link button or right-click on the row: context menu `ns.BuildRecipeMenu(id)` (whisper selected, chat box, add to shopping list and open it, channels). No MenuUtil: `ns.LinkRecipe(id)`.
- Shift+left-click row: insert link into chat box.
- Tooltip: name, full spell description, each material "Nx name" with price for that amount or "no price", total material cost or a hint to scan, usage hint.

## 34. Per-enchant On/Off and allowance (Bind on Pickup)
**Visibility.** Only if a reagent is Bind on Pickup (`bindType == 1`), or it is already Off or limited. BoP detection via `C_Item.GetItemInfo` 14th return (or `.bindType` if a table), else `GetItemInfo`; if not loaded, request load and report "unknown" (button hidden); result cached per recipe once known.
**Labels.** "On" green, "Off" red, "N left" gold.
**Left click** toggles Off / clears the limit. **Right click** opens a StaticPopup with a 4-char edit box pre-filled with the remaining count: empty = no limit, 0 = Off now, n = n casts left (floored); non-numeric ignored. Enter accepts, Esc closes, no timeout, usable while dead. Popup edit box obtained via `dialog:GetEditBox()` or `dialog.editBox` or `dialog.EditBox`.
**Effect.** Off enchants are never auto-invited. Each cast in a completed trade decrements; at 0 becomes Off and prints a notice.

## 35. Short effect text ("+5 Int")
Built from `C_Spell.GetSpellDescription(recipeID)`. If empty, secret or not a string: return nothing and call `C_Spell.RequestLoadSpellData`. Newlines become spaces. Developer sample recipes use their own text.
Algorithm, in order:
1. Exceptions by full recipe name: "Enchant Off-Hand - Wisdom" shows "Wisdom".
2. Normalise: lower-case, keep letters, digits, %, single spaces.
3. Keep only what follows the earliest grant marker: "to grant/give/increase/add/make/provide/improve", "so that it", "so it", "so that", "granting", "giving". Without a marker, strip the leading "permanently enchant a ..." item phrase. (The item phrase contains words like "armor" that must not count.)
4. If the word "chance" appears: "Proc".
5. Collect all numbers (with optional %) and all stat phrases, longest phrases first, never one inside another. Numbers inside a phrase (the 5 of "mana per 5 sec") are consumed.
   Phrase to label: ranged attack power RAP; attack power AP; additional/extra damage "Add. Dam"; beast/elemental/fire/frost/nature/shadow damage "<X> Dam" (Elem for elemental); mounted (movement) speed "Mount Speed"; movement/run speed Move; threat Threat; skinning Skin; mining Mine; herbalism Herb; fishing Fish; spell damage/spell power SP; healing (power) Heal; all resistance(s) "All Res"; all stats "All Stats"; fire/frost/nature/shadow/arcane resistance "<X> Res"; mana per 5 sec(onds) MP5; critical strike/crit Crit; stamina Stam; intellect Int; strength Str; agility Agi; spirit Spi; armor Armor; defense Def; health HP; mana Mana; damage Dam; hit, dodge, parry, block, haste capitalised.
6. Prefer the stat named in the recipe's own name (part after " - "): "<School> Power" for holy/arcane/natural/nature/fire/frost/shadow gives "<School> Power"; else a stat phrase; else name-only words: resistance "All Res", deflect Def, protection Armor, absorption Absorb, beastslayer "Beast Dam", fortitude HP, spell power SP. Combine with the first unused number: "+N Stat".
7. Otherwise pair each stat with a number: the one right after "<stat> by"; else the nearest preceding number within 16 characters; else a following one within 18. Use "-" if reduce/decrease/lower appears in the 30 characters before. At most two pairs, joined by a space, cut to 24 chars.
8. A number with an unknown stat: "+N" plus up to two following non-filler words (abbreviations Add., Dam, Res, Crit, Strike, Regen, Def, Atk, Move), total about 12 chars, never cutting a word.
9. No number: "Proc" (chance/when/strik), "Slow", "Heal", else up to 18 chars of the clause ending on a whole word, title-cased.
Debug: `/ench effects [all|word]` prints full text and short form (by default only those not cleanly "stat"), with a count of still-loading ones.

---

# Middle column: Shopping tab

## 36. Material totals and "Use bag items"
`MaterialsFor(entries of {recipeID, count})`: aggregate reagent x count in first-appearance order; `have` = `C_Item.GetItemCount` (fallback `GetItemCount`; bags only, no bank); `missing` = max(need - have, 0) if Use bags, else need. `vendor` = hard-coded IDs 3371, 3372, 8925, 18256 (vials), 4470, 11291 (woods), or price source "vendor".
Order variant: per line count = ordered - done.
"Use bag items" is per character, default ON, affects both the Shopping tab and the order's Search AH.

## 37. Tabs "Order" / "Shopping N" and "Scan AH"
Strip at the top of the middle column (26 px). N = number of different known enchants on the list. Active tab has accent border and gold text. Selecting a lead switches to Order. Switching fires SHOPTAB so recipe rows change mode. `/ench shop` and the recipe menu open the window on Shopping (without accidentally closing an open window). Scan AH is feature 41.

## 38. Shopping enchant list
**Data.** `shopping[recipeID] = quantity`, 1..999; 0 removes; sorted by name; unknown recipes are hidden but kept.
**Row** (24 px): name (minus "Enchant ") + gold short effect; buttons Enchant (alpha 0.45 when bags lack materials for one), "-", quantity, "+" (Shift = 5), "x" (remove).
**Tooltip**: full name, material cost for one and for the quantity.
**Height**: rows = clamp(count, 2, max(2, floor(paneHeight x 0.38 / 24))). Empty text explains "+ Shop".

## 39. Materials to buy
Header "MATERIALS" plus "N to buy" or "nothing to buy". Row (18 px): "have/need" (green when covered, red otherwise; have capped) or "Nx" when bags ignored; name; "(vendor)". Right: cost of missing amount, "?" when no price, blank when nothing missing. Click: if nothing missing, print "enough"; else search AH for that one. Tooltip: in bags, needed, price each with source ("vendor", "from Auctionator", "seen N min ago" for own readings including old ones), vendor note or click hint.
Footer: "To buy: X     All materials: Y" ("+?" when partial; "nothing" when all covered), or a "scan first" note when nothing is priced.

## 40. Shopping buttons and refresh
Search AH (primary; dimmed with no materials; empty list prints a message), Clear (empties the list, hidden when empty), checkbox "Use bag items" (label also clickable).
Refresh on SHOPPING, RECIPES, RECEIVED, PRICES; while visible, BAG_UPDATE_DELAYED, GET_ITEM_INFO_RECEIVED, SPELL_DATA_LOAD_RESULT and resizes are coalesced 0.3 s.

## 41. Search AH and Scan AH (Auctionator)
**Open check**: `AuctionHouseFrame` or legacy `AuctionFrame` shown; else message.
**Requires** `Auctionator.API.v1.MultiSearchAdvanced(callerName, terms)`; else message. Called in pcall; error printed.
**Search**: for every material with missing > 0: vendor items are listed in chat as "buy from a vendor" and excluded; items whose names are still loading are counted and the user is told to press again; others become `{searchString = name, isExact = true, quantity = missing}`. Nothing needed: "you have everything" message. Buying itself is done by the player in Auctionator.
**Scan**: all materials used by any known recipe (cached set, reset on RECIPES), excluding those whose current price source is "vendor", terms `{searchString, isExact}` sorted by name; prints how many are being checked.

## 42. Price reading and lookup
**Capture** (passive, from any AH search): AUCTION_HOUSE_BROWSE_RESULTS_UPDATED, AUCTION_HOUSE_BROWSE_RESULTS_ADDED (registered in pcall) read `C_AuctionHouse.GetBrowseResults()` (itemKey.itemID, minPrice; keep lowest); COMMODITY_SEARCH_RESULTS_UPDATED(itemID) reads `GetNumCommoditySearchResults` / `GetCommoditySearchResultInfo(...).unitPrice`, lowest. Only recipe materials, plus disenchant materials when `deTooltip` is on. Secret values rejected everywhere; calls in pcall. Stored floored with `time()`; if the value changed (or the old one was stale) a single redraw (PRICES) fires 0.5 s later.
**Lookup** `ns.Price(itemID) -> copper, source, time`:
1. own reading younger than 24 h: "scan";
2. else Auctionator `GetAuctionPriceByItemID` (rounded up): "auctionator";
3. else the old own reading: "old";
4. then if Auctionator `GetVendorPriceByItemID` exists and is <= that price (or there is none): use it, "vendor".
**Totals**: `CostOf(items, field)` returns total and number of items without price; cost text is nil when total is 0, otherwise coins with "+?" for unknowns. Money format uses Blizzard coin textures, zero parts omitted.

## 43. Enchant your own item (Shopping "Enchant")
**Flow.** Click: if materials for one are missing, print the list. Build candidate items: equipped slots 1..18 first, then bags 0..4, whose equip location (`C_Item.GetItemInfoInstant`) maps to the recipe's slot. Mapping (from TradeBar): chest/robe -> chest; cloak; wrist -> bracer; feet -> boots; hand -> gloves; shield; 2H -> "2h weapon" and "weapon"; 1H/main/off-hand weapon -> weapon; holdable -> off-hand; neck; finger -> ring; shoulder; legs; head. None: message. No MenuUtil: tell to use the Enchanting window.
Context menu: title, "Worn" section, "In your bags" (max 20), entries show the item link and its item tooltip on hover.
**Cast** (`EnchantOwn`): refuse in developer mode, in combat (`InCombatLockdown`), with missing materials, or without `C_TradeSkillUI.CraftEnchant`. Try `CraftEnchant(recipeID, 1, {}, ItemLocation)` (from bag+slot or equipment slot) in pcall. If that fails, call `CraftEnchant(recipeID, 1)` then click the item with `C_Container.PickupContainerItem`/`PickupContainerItem` or `PickupInventoryItem`; if the cursor is still targeting or holding an item, `SpellStopTargeting` + `ClearCursor` and print guidance.
**Counting.** UNIT_SPELLCAST_SUCCEEDED / FAILED / INTERRUPTED for "player" (RegisterUnitEvent in pcall), matched on spellID = the pending recipe: success reduces the list by 1.

## 44. Applying an enchant to a customer's trade item (owned by the TradeBar spec)
For reference: item read from trade target slot 7 (`GetTradeTargetItemLink`/`Info`, pcall, secret check); cast with `CraftEnchant(id,1)` then `TradeRecipientItem7ItemButton:Click()`.

---

# Disenchant

## 45. Disenchant results in item tooltips
**Trigger.** `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item)`; fallback: hook `OnTooltipSetItem` on GameTooltip, ItemRefTooltip, ShoppingTooltip1/2 and re-Show. Skip forbidden tooltips; whole handler in pcall.
**Rules.** Need `deTooltip`; item link from `tooltip:GetItem()` (string, not secret); from `C_Item.GetItemInfo`: quality, item level, equip location, classID (not secret). Only classID 2 (weapon) or 4 (armor, includes trinkets, rings, necks); quality 2..4; skip BODY (shirt), TABARD, BAG, QUIVER, AMMO, THROWN and non-equippable. Level = `C_Item.GetDetailedItemLevelInfo` when positive, else base. Level above 65: nothing.
**Output.** Blank line, header, then per result: icon (14 px) + name, and "chance% (min-max x unit price or ?)".
**Debug.** `/ench dedebug` toggles a chat log saying why a tooltip got nothing.
**Value function** (available but not printed in the tooltip): sum of price x average amount x chance / 100, floored, plus count of unpriced results.

**Result items (IDs).** Dusts: Strange 10940, Soul 11083, Vision 11137, Dream 11176, Illusion 16204. Essences (lesser/greater): Magic 10938/10939, Astral 10998/11082, Mystic 11134/11135, Nether 11174/11175, Eternal 16202/16203. Shards (small/large): Glimmering 10978/11084, Glowing 11138/11139, Radiant 11177/11178, Brilliant 14343/14344. Nexus Crystal 20725.

**Green (quality 2)** — columns: item level: dust (armor% / weapon%, amount); essence (armor% / weapon%, amount); shard (armor% / weapon%, amount 1)
| Level | Dust | Essence | Shard |
|---|---|---|---|
| 5-15 | Strange 80/20, 1-2 | L.Magic 20/80, 1-2 | none |
| 16-20 | Strange 75/20, 2-3 | G.Magic 20/75, 1-2 | S.Glimmering 5/5 |
| 21-25 | Strange 75/15, 4-6 | L.Astral 15/75, 1-2 | S.Glimmering 10/10 |
| 26-30 | Soul 75/20, 1-2 | G.Astral 20/75, 1-2 | L.Glimmering 5/5 |
| 31-35 | Soul 75/20, 2-5 | L.Mystic 20/75, 1-2 | S.Glowing 5/5 |
| 36-40 | Vision 75/20, 1-2 | G.Mystic 20/75, 1-2 | L.Glowing 5/5 |
| 41-45 | Vision 75/20, 2-5 | L.Nether 20/75, 1-2 | S.Radiant 5/5 |
| 46-50 | Dream 75/20, 1-2 | G.Nether 20/75, 1-2 | L.Radiant 5/5 |
| 51-55 | Dream 75/22, 2-5 | L.Eternal 20/75, 1-2 | S.Brilliant 5/3 |
| 56-60 | Illusion 75/22, 1-2 | G.Eternal 20/75, 1-2 | L.Brilliant 5/3 |
| 61-65 | Illusion 75/22, 2-5 | G.Eternal 20/75, 2-3 | L.Brilliant 5/3 |

**Blue** (100%, 1): 1-25 S.Glimmering; 26-30 L.Glimmering; 31-35 S.Glowing; 36-40 L.Glowing; 41-45 S.Radiant; 46-50 L.Radiant; 51-55 S.Brilliant; 56-65 L.Brilliant 99.5% + Nexus 0.5%.
**Epic**: 40-45 S.Radiant 2-4; 46-50 L.Radiant 2-4; 51-55 S.Brilliant 2-4; 56-60 Nexus 1; 61-65 Nexus 1-2. Epics below 40 use the blue table.

---

# Settings view

## 46. Settings shell
"Settings"/"Back" swaps the three columns for a 560 px wide scrollable page with a tab strip: Window, Requests, Jobs & Trade, Messages, !commands, Sounds, Disenchant, Mage (grey label on non-mages). A near-opaque backing (0.97) keeps text readable on a see-through window. Last tab remembered; scroll resets on change; all controls re-read their values each time the view opens (and on WORKMODE).
Widgets: switch rows (click anywhere; tooltip with bullet points made by splitting at newlines and sentence ends), sliders (label, value, accent fill, step snap), titled cards, message cards, segmented switcher, tabs.

## 47. Settings search
Box top right of the tab strip (140 px, max 40 chars). From 2 characters shows up to 9 results "Tab > label"; all words must match; label matches rank before description matches. Index = every labelled control plus every other visible text on the pages. Enter picks the first; click goes to the tab, scrolls so the item is about 30 px from top, and flashes it gold, fading over about 1.25 s (a newer flash cancels the older). Esc clears. "No setting found".
`ns.OpenSetting(text)` (used by What's New): open window, Settings, raise, jump to the first label containing the text.

## 48. Window tab
Card "Window": Size slider 0.7-1.4 step 0.05; Opacity 0.55-1.0; Different opacity when mouse away (switch); Away opacity 0.1-1.0; Lock position; Esc minimizes instead of closing; Esc does nothing; Show tips in chat.
Card "Look": Accent colour swatches; Reset window layout button (default column widths and 960x620).
**Opacity rule**: background alpha = normal; if away-mode, window shown and mouse not over it: if away < normal fade the whole window by away/normal (floor 0.05), else raise only the background to away. Checked every 0.15 s with `IsMouseOver`; only applies changes.

## 49. Requests tab
Card "Popups": Work; pop up while window open; popup duration 5-60 s.
Card "Listening": checkboxes Channels, Say, Yell, Whispers; Show general requests; Chat alert on match; Highlight invited requests; highlight colour swatches (`ns.HL_COLORS`); message text colour swatches (`ns.HL_TEXT_COLORS`, one "default"); Highlight whole message (changing it resets the cached availability); bar strength 0.1-0.8; block size 0-30; star size 0-30; live sample line rendered with `ns.HighlightDecorate` plus bar (hidden if disabled or the client disallows); Keep requests for 1-30 min.
Below: **Ignore words** (edit max 40, Add/Enter, lower-cased, no duplicates; chips with red x, wrapping), **Ignored players** (chips of short names, click to un-ignore via `ns.Unignore`; list cleared at each fresh login, kept on reload), **Trigger words** (edit max 60, commas add several, via `ns.SetTriggerWords`; chips removable).

## 50. Jobs & Trade tab
- "New jobs": start job on receiving mats; auto-fill order; add later asks.
- "Inviting": three-way choice Auto invite / City check / Neither with an explanatory sentence (warns when City check has no town; mentions min level); Minimum level switch + slider 1-60; Only my favorites; Skip other towns; Also invite general requests; Warn when none match; Invite anyone who whispers "inv". Options irrelevant to the current mode are dimmed to 0.4.
- "My town": Off, Auto, Org, UC, TB, SW, IF, Darn (also `/ench town`); Hide requests naming another town.
- "Mark myself": Also mark customers; 8 raid icon choices (cut from UI-RaidTargetingIcons); secure "Mark me" and "Clear" buttons (macro `/tm [@player] 0` for clear).
- "Party invites": Auto-accept; Only from my clients.
- "Trade window": Fast-enchant buttons; Buttons shown 2-8.

## 51. Messages tab (whisper editor)
"Reset to default" for all templates; note "book saved (skill x/y)" or "open your Enchanting window once". Four groups in a segmented switcher (remembered):
1. Advertisement: build from favorites; start with LFW; live preview of exactly what will be posted with "fits, N left" / "N too long" (255 limit); two key binding rows; cards Ad cut short, Ad ending, Typed ad.
2. Order & materials: Greeting, add-book-link switch, Order, Materials, Closing, Still missing, Received so far.
3. Links: Recipe link, No materials, Enchanting book, One item short.
4. Invite & thanks: whisper on Invite switch; Invite, Other city, Partial; thank switch (sent with /thank when paid); Thank-you.
**Message card**: title, when sent, edit box (max 250), per-card Reset, clickable tag chips that insert `{tag}` at the cursor (tooltips explain), live example with sample values highlighted; empty box = not sent. Greeting with `{ask:question}` shows two variants (enchant named or not; the question is only kept when none was named). Order-type cards preview Order + Materials + Closing joined in one line.
Tags: name, order, mats, missing, received, book, recipe, enchant, mytown, town, dest, item, list, more, ask.

## 52. Key bindings for posting the ad
`Bindings.xml` declares two bindings in category ADDONS: post to Trade and post as Yell (global functions call `ns.PostAdvert`). In settings: click the key button, press a key (modifiers alone ignored, Esc cancels), stored as ALT-CTRL-SHIFT-KEY via `SetBinding`/`SaveBindings(GetCurrentBindingSet())`, previous key removed, warns if the key was doing something else; Clear button. Refused in combat; listening stops if hidden; uses `EnableKeyboard` and `SetPropagateKeyboardInput(false)`. A new Bindings file needs a full game restart.

## 53. !commands tab
Switch "Answer !commands"; cards How to ask, Not sure which, Did you mean, Still loading. (Behaviour in Chat spec.)

## 54. Sounds tab
Request, Join, Trade sound switches each with a Test button (`ns.PlayCue`); volume 0-100 step 5 (below 100 plays on the Dialog channel); note about custom files in the addon's Sounds folder (request/join/trade) and `/ench sound`.

## 55. Disenchant tab
One switch and an explanatory note.

## 56. Mage tab
Portals: look for requests; auto invite; per-destination switches (learned or not noted; TBC cities only if the spell exists). Water/food: offer switches; auto invite. Two invite message cards. On non-mages the page is covered by a shade that swallows clicks. Uses `ns.IsMage`, `ns.MageKnows`, `ns.MageSpellExists`, `ns.MAGE_DESTS`, `ns.MAGE_CONJURE`.

---

# What's New

## 57. Login popup
**Trigger.** PLAYER_LOGIN, then 3 s delay; if `InCombatLockdown`, wait for PLAYER_REGEN_ENABLED.
**Rules.** Version from `C_AddOns.GetAddOnMetadata` (fallback `GetAddOnMetadata`), leading "v" stripped; unparseable (unpackaged) = do nothing. Store `lastSeenVersion = current` immediately. If never stored: show only when some character already has recipes or gold (an existing user). If seen >= current: nothing. Else list entries newer than seen and not newer than current, at most 5 versions. Versions compare numerically part by part.

## 58. What's New window
540 px wide, centred slightly high, draggable, DIALOG strata, Esc closes (UISpecialFrames), close X and OK. Title bar, gold header band with icon and "What's New in X" (orange "(preview)" if newer than installed). One card per change (gold left edge, 40 px icon, title, text); older versions separated by a small version label. Height fits content up to min(560, screen - 120), then wheel scroll with a gold scroll bar and "Scroll down for more" (hidden near the end). "Older updates" button (only if more exist) appends five more versions keeping the scroll position. "Show me in Settings" button on cards with a setting name: opens it (feature 47) and moves this window beside the main one if they overlap. Scroll bar is recomputed again next frame.

## 59. /ench news
Always shows the latest 5 versions, including unreleased ones (marked preview).

## 60. Developer mode (supporting feature; data in DevData.lua / Core)
`/ench dev` loads 172 sample recipes in memory (never saved, restored on logout; sample IDs from 900000, items from 990000); `/ench dev stock` pretends 999 of each material; `/ench dev trade INVTYPE_X` fakes a trade item. Casting is refused.

---

# Calls into modules owned by the other spec
Core: Register, Fire, Print, Hint, DEFAULT_MESSAGES, FormatMoney, PlayCue, GoldPerHour, AccountGold, ResetGoldSession, goldSession, goldSessionStart, GetBookLink, LinkBook, BuildBookMenu, LinkRecipe, BuildRecipeMenu, AdvertText, AdvertMessage, BuildAdvertMenu, MarkMacroText, CountItem, ItemName, RecipeSlot, RecipeLevel, CraftableCount, IsFavorite, ToggleFavorite, RecipeNeedsBoP, CanDo, CraftsLeft, SetCanDo, SetCraftLimit, UpdateRecipes, SetAutoInvite, SetCityCheck.
Chat: leads, selected, SLOT_LABEL, ShortName, ShortRecipe, OtherTown, MessageLead, CheckThenInvite, IgnoreLead, RemoveLead, FinishJob, StartOrderFor, EnsureClient, OrderAdd, OrderClear, OrderDoneCount, ToggleDone, MissingMats, SendOrder, AskForMats, TellReceived, SetTriggerWords, Unignore, HL_COLORS, HL_TEXT_COLORS, HighlightDecorate, HighlightLinesAvailable.
Payments: TogglePayments, PaymentsShown. Popup: CoverInvite. TradeBar: EQUIP_SLOT. Mage: IsMage, MageKnows, MageSpellExists, MAGE_DESTS, MAGE_CONJURE.
Provided by this scope to others: ui toolkit (Skin, MakeButton, MakeScroll, BorderColor, Hex, ACCENT, PANEL, AccentTexture, BT, midColumn, midPanel, rightPanel), AddBullets, ToggleWindow, IsWindowShown, OpenSetting, OpenShop, ShowMiddleTab, IsShopOpen, ShopAdd, ShopCount, RefreshRecipes, RecipeShort, RecipeFull, RecipeLabel, Price, CostOf, EnchantCost, CostText, AuctionHouseOpen, SearchAH, ScanPrices, MaterialsFor, OrderMaterials, DisenchantResults, ShowWhatsNew, DumpEffects, ToggleDisenchantDebug.

# Client quirks and fixed bugs (from code and changelog)
- Values may be "secret" (target name, chat names, spell text, links, prices): check `issecretvalue` before compare/cut; fixed a Lua error from a protected target name.
- Right-clicking a player whose name is hidden errored; menu entries are skipped then.
- Raid markers cannot be set by addon code (blocked-action warning); only secure clicks; marker index reads may also be secret.
- Automatic party markers were removed for that reason, then re-done with secure buttons.
- The Enchanting book link only exists while your own Enchanting window is open; it does not open from guild chat (nor, per one entry, from a whisper; that workaround was later removed).
- Recipes can only be read with the window open; loading is late, so retry.
- Spell descriptions and item names load asynchronously; request and redraw later.
- Blizzard scroll template draws outside its frame.
- A FontString without word wrap shows only its first line: use one FontString per material.
- Wrapped text height is valid only after layout: re-layout next frame.
- Coin textures look misaligned inside some text blocks; use letters there.
- Window anchored by centre jumped when minimizing: anchor top-left.
- Esc-minimize failed after /reload until re-toggled (OnShow SetScript overwrote the hook).
- Lua limits (200 locals, 60 upvalues) force splitting large UI files.
- A new Bindings file or new source file needs a full client restart (the code prints "restart the game" when a function is missing).
- Addon windows may be covered by others: use DIALOG strata and Toplevel.
- Matching/label fixes: "Increase ... by N" gives the amount (Crusader showed 125 instead of 100); proc enchants must not show damage numbers; enchants with no number are shown by name; glove school powers must be distinguished; "Favorites" must ignore the slot filter.
- Non-Latin trigger words were once stripped by normalisation.
- Automatic whispers/invites must not happen while Work is OFF, even with the window open or minimized.

# Weak points worth fixing in a rewrite (observed in code, not intended behaviour)
- A pending own-item cast that is abandoned without any spell event stays armed; a later cast of the same recipe would reduce the shopping list.
- The ItemLocation cast path is assumed successful if the call does not error.
- No handling of the "replace existing enchant" confirmation.
- Strength sorting depends on reagent item info being cached, so order can shift after first open.
- Scan AH excludes only items Auctionator knows as vendor-priced, not the hard-coded vendor list.
- Disenchant tooltip does not consider non-disenchantable special items or the player's Enchanting skill; expected value is computed but not shown.
- Craftable count is computed but not displayed.

---

# Feature list
1. Main three-column window (move, resize, splitters, saved layout)
2. Header title and skill/recipe summary
3. Work ON/OFF button
4. Mark-myself secure header button with Re-mark
5. Gold counter, gold per hour, tooltip, reset, payments access
6. Advertise button and menu
7. Position lock
8. Minimize to header bar
9. Configurable Escape behaviour
10. Open/close logic and auto-selection
11. Minimap button with unseen badge
12. Addon compartment entry
13. Accent themes
14. Custom slim scroll bars
15. Potential client cards
16. Active client cards
17. Selection rules
18. Quick invite / city / level switches
19. Customer card
20. Order-for-target button
21. Order list with quantities and done marks
22. Add requested
23. Materials/Received block with adaptive layout and cost
24. Order action buttons (send, ask, clear, tell, search)
25. Recipe scanning
26. Update and Link book buttons
27. Slot chips
28. Mode chips and slot collapse
29. Recipe search box
30. Recipe list sorting, rows, empty states
31. Follow the customer's category
32. Favorites
33. Row add/link/right-click/shift-click/tooltip
34. Per-enchant On/Off and allowance
35. Short effect text generation
36. Material totals and Use bag items
37. Order/Shopping tabs
38. Shopping enchant list
39. Materials-to-buy list and cost
40. Shopping buttons and auto refresh
41. Search AH and Scan AH via Auctionator
42. Price capture, storage and lookup
43. Enchant your own items
44. Apply to trade item (reference)
45. Disenchant tooltip
46. Settings shell and widgets
47. Settings search and jump-to-setting
48. Window settings and away opacity
49. Requests settings (highlight, ignore words/players, triggers)
50. Jobs & Trade settings
51. Messages editor with tags and previews
52. Key bindings for the ad
53. !commands settings
54. Sounds settings
55. Disenchant settings
56. Mage settings
57. What's New login popup
58. What's New window
59. /ench news preview
60. Developer mode

# Not understood / not confirmed
- Nothing was run in the game; all behaviour is from reading the code.
- Whether `CraftEnchant` with an ItemLocation really applies the enchant on this client, or whether the cursor fallback is ever reached.
- Whether UNIT_SPELLCAST_SUCCEEDED's spell ID always equals the recipe ID on this client (the code assumes so).
- Whether Auctionator on this client shows the requested quantities, and whether `AuctionFrame` (legacy) is ever present.
- Whether the Classic disenchant table matches this server's actual rates.
- Accuracy of Bind on Pickup detection for reagents returned as a table by `C_Item.GetItemInfo`.
- Whether optional/finishing reagent slots can appear in enchant schematics (they would be counted).
- Internals of invite/city-check cover, chat matching, whisper sending, payments editor, popup, trade bar, mage detection: covered by the other spec.
- Very old changelog entries (first public version) describe features now changed; only current code behaviour is specified above.
