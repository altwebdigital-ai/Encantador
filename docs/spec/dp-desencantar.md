# DisenchanterPlus 3.1.4.0: behaviour specification (clean-room)

Scope: what the installed addon does, written in our own words so that a new, original addon can be written without seeing the source. Game API names, event names, IDs, numbers and saved-data keys are facts. Nothing here is source code. UI texts are quoted only to identify controls; the new addon should write its own.

- Licence of the source addon: MIT, Copyright (c) 2024 osilvay.
- TOC shipped: only `DisenchanterPlus_Camelot.toc`, Interface `16001, 16002` (WoW "Forever", client 1.60.x). Category "Professions". SavedVariables `DisenchanterPlusDB`.
- Libraries: Ace3 (AceAddon, AceEvent, AceTimer, AceBucket, AceComm, AceConsole, AceDB, AceLocale, AceGUI, AceConfig), LibDataBroker-1.1, LibDBIcon-1.0.
- Locales: enUS (default), es, de, fr, it. No ptBR.
- The code also has TBC branches (marked "TBC only" below). The README mentions a TBC TOC that is not in the installed folder.

---

## 1. Client detection and start-up (background)

**Player sees:** one chat line about 1 s after login: "DP: Initialized vX.Y.Z.W".

**Trigger:** addon load, then `PLAYER_LOGIN` (through AceAddon's enable step).

**Rules, in order**
1. Client flags: "Forever" if the `GetBuildInfo()` version starts with `1.60.`, or `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` when that constant exists. Forever reports the Mainline project ID, so it is excluded from "Mainline" and treated as Classic for data. Other flags: TBC, Era, seasonal (`C_Seasons.HasActiveSeason`), Hardcore (`C_GameRules.IsHardcoreActive`).
2. Load DB (AceDB, shared "Default" profile). Character key is "Name - Realm".
3. Migration: if `priceSource` is absent, set it from the old boolean `auctionatorIntegration` ("auctionator" or "none"), then delete the old key.
4. On enable: abort with an error if the DB is missing; record character info; wipe the session ignore list.
5. Initialise minimap button, slash commands, settings window, data tables, tooltip hook, events, disenchant process.
6. After 1 s: print the init line and set a "started" flag (keybinding handlers do nothing before it); also install the enchant auto-confirm hooks; after 1 more second, check whether the character has Enchanting.
7. Also about 1 s after event setup: clear session ignore list, mark auto-disenchant as "wanted" if the setting is on, start the scan ticker, rebuild the permanent ignore list's display strings.

**Workaround:** the addon deliberately does not register `PLAYER_LOGIN` by hand during initialisation, because that moved its event frame ahead of ElvUI's unit-frame factory and broke ElvUI_BenikUI.

## 2. Profession detection

- Forever: loop the up to 7 results of `GetProfessions()`, read each with `GetProfessionInfo()`, match skill line ID `333` (Enchanting) or the localised name. The old `GetNumSkillLines`/`GetSkillLineInfo` globals do not exist there.
- Classic/TBC path: `GetNumSkillLines`/`GetSkillLineInfo`, match by localised name, fixed icon 136244.
- Result: index, name, icon, level. None means "no enchanting".
- Disenchant known check: `C_SpellBook.IsSpellKnown(13262)`.
- Spell IDs treated as "Enchanting casts": 13262, 7411, 7412, 7413, 13920, 28029, 51313, 74258. Any comparison of a spell ID is guarded with `issecretvalue()` (secret values cannot be compared by tainted code).
- "Own enchanting window open": `C_TradeSkillUI.GetBaseProfessionInfo()` is Enchanting, and not `IsTradeSkillLinked()` and not `IsTradeSkillGuild()`.

## 3. Bag scan for disenchant candidates

**Trigger:** every ticker pass, and on `BAG_UPDATE` (only to refresh the counter while the window is open).

**Rules, in order**
1. Bags 0 to 4 only (no reagent bag, no bank), slots in ascending order.
2. A slot qualifies only if ALL hold:
   - it has an item whose item info is already cached;
   - item type equals the localised "Armor" or "Weapon" string (the Enchanting Vellum ID 38682 also passes this test);
   - its item ID is not in the session ignore list and not in the permanent ignore list;
   - its quality is one of the enabled qualities (2 Uncommon, 3 Rare, 4 Epic);
   - if "Only soulbound" is on, the container item is bound.
3. The first qualifying slot (bag order, then slot order) becomes the proposed item. All qualifying slots are counted ("Items left").
4. Not checked: locked state, equipment sets, item level versus skill, disenchantability, BoE value, confirmation.

## 4. Auto-disenchant ticker and state machine

It never casts by itself: it only finds an item and shows the window. The player must click or press the key for every item.

**State:** ticker (present or not), "wanted" flag (false after Pause), "disenchanting" flag, "item pending" flag (process side), item ID shown (window side), GUID of the last sent disenchant cast.

**Start** (only if the ticker is absent and the setting is on): optional chat line "Starting auto disenchant"; repeating timer every `autoDisenchantDbTimeout` seconds (default 10, range 5 to 30); one immediate scan.

**Each scan, in order**
1. If the setting is off: cancel ticker and close window (execution continues).
2. Stop if `InCombatLockdown()` or `UnitAffectingCombat("player")`, or an item is already pending or being disenchanted.
3. Stop if spell 13262 is unknown.
4. If a qualifying item exists and the window holds none: mark pending, open the window with it, update "Items left".

**Events**
| Event | Filter | Effect |
|---|---|---|
| `UNIT_SPELLCAST_SENT` | player, 13262 | remember cast GUID |
| `UNIT_SPELLCAST_START` | player, 13262 | print "Disenchanting [icon] [link]", close window, cancel ticker silently |
| `UNIT_SPELLCAST_FAILED` | player, 13262, GUID equal to the remembered one (or nil) | print "cannot be disenchanted, added to ignored list", add that item ID to the SESSION ignore list, close window, restart ticker after 1 s if wanted |
| `UNIT_SPELLCAST_INTERRUPTED` | NONE (any unit, any spell) | clear flags; after 1 s restart ticker if wanted |
| `UNIT_SPELLCAST_STOP` | registered, does nothing | |
| `LOOT_CLOSED` | any loot window | after 1 s restart ticker if wanted |

So after a successful disenchant the next item is offered when the loot window closes plus 1 s (the restart does an immediate scan).

**Pause:** wanted = false, cancel ticker, chat line "Cancelling auto disenchant". **Resume/Play:** clear flags, wanted = true, start ticker.

**Window close (X):** closes and resets the item; the ticker keeps running, so the window returns on the next pass ("close until next iteration").

## 5. Ignore lists

- **Session list:** cleared at every login. Added by "Cancel" (button or key) and by a failed cast.
- **Permanent list:** per character. Added by "Ignore" (button or key).
- Both are keyed by item ID as a string; the value is a display string (icon plus link). Every copy and every random-suffix variant of an ID is ignored together.
- Adding an ID not yet listed: save, close window, reset, rescan after 0.5 s. Adding an already listed ID does nothing.
- Clearing a list (settings buttons): empties it, closes the window, rescans after 0.5 s, prints a confirmation.
- Removing one entry is done in the ignored-items window (section 9).

## 6. Disenchant window

Size 458 x 190, strata MEDIUM, movable by dragging anywhere on it; position saved as an offset from screen centre (default x 0, y 200), one decimal. Dark background, purple header, gold accents.

```
+--------------------------------------------------------------+
| [icon] Auto disenchant  [U][R][E]  [wand][play/pause][gear][?][X] |
|  [48x48 item]  [item link, large text]                       |
|                                                              |
|  skill / status line                                         |
|  Items left: N                                               |
|  [Ignore]  [ignored list]              [Cancel]  [Proceed]   |
+--------------------------------------------------------------+
```

**Controls** (all icon buttons have a tooltip)
- Quality toggles Uncommon / Rare / Epic: filled icon and gold background when enabled; click flips the setting. A missing value counts as enabled. They do not immediately re-evaluate the item already shown.
- Wand: request the enchant window (section 12); if it succeeds, play a sound and close this window.
- Play (when stopped) / Pause (when running): ignored in combat. Both close the window first. Play also forces the "enable auto disenchant" setting on. The minimap icon changes accordingly.
- Gear: close this window and open settings.
- Help (?): open the disenchant welcome window docked to the right.
- X: close until next pass.
- Item icon: tooltip is the real tooltip of the bag item currently targeted (`SetHyperlink`).
- "Ignore" (permanent), ignored-list toggle (shown only if at least one list has entries at the moment the window opens; highlighted while that window is open), "Cancel" (session), "Proceed". Their tooltips append the bound key.
- "Proceed" widens to fit its label (minimum 100 px); "Cancel" is re-anchored to its left so long translations never overlap.

**Status line**
- "You have enough skill level." (green) or "You don't have enough skill level." (red, button disabled). On Forever/Classic the check always passes.
- Without an item: "No item found to disenchant.", or "Auto disenchant process paused." if the ticker is off, or "You don't have the enchanting skill." (highest priority).

**Secure button configuration** (`SecureActionButtonTemplate`)
- Registered for both `LeftButtonDown` and `LeftButtonUp` (the client's `ActionButtonUseKeyDown` CVar decides which one acts).
- Attributes: type = spell, unit = none, spell = 13262, `target-bag` and `target-slot` of the proposed item. So the client casts Disenchant and then applies it to that bag position.
- Attributes are cleared when the window closes or has no item.
- The addon never styles the secure button directly; a plain frame behind it draws the skin and mirrors enabled/hover state.

**Opening and closing**
- Content is filled and the frame is shown after 0.2 s delays.
- While shown, the frame name is in `UISpecialFrames` (Escape closes it). The hide handler resets item state so the next pass can reopen it, and also closes the ignored window (out of combat); if the ignored window was open, it is reopened with the next opening.
- Closing is refused in combat.
- Opening by hand (minimap) shows an empty window; the next ticker pass fills it. While paused it stays empty.
- "Items left" updates on `BAG_UPDATE` for bags 0 to 4 while open.

## 7. Combat behaviour

- `PLAYER_REGEN_DISABLED`: disable Proceed, Cancel, Ignore; if "Hide windows" is on (default), hide disenchant, ignored and enchant windows.
- `PLAYER_REGEN_ENABLED`: re-enable those three buttons; re-show windows that were hidden by combat. The disenchant window reopens empty and is refilled by the next pass. The enchant window is closed instead if the profession was closed during combat.
- No scanning, opening, closing or dragging in combat; enchant window filter, dropdown and resize changes are refused too.

## 8. Learning database (loot attribution)

**Player sees:** nothing directly; the data appears in tooltips and in settings statistics.

**Trigger:** `ITEM_LOCKED`, `UNIT_SPELLCAST_SUCCEEDED`, `LOOT_READY`, `LOOT_CLOSED`.

**Rules, in order**
1. `ITEM_LOCKED(bag, slot)`: remember item ID, name and quality of that container slot ("last locked item"). With no slot argument (equipment lock) the memory is set to empty.
2. `UNIT_SPELLCAST_SUCCEEDED` by the player with an Enchanting spell ID: flag "loot comes from Enchanting".
3. `LOOT_READY` (processed once per loot window): at most 1000 slots; for each slot read `GetLootSlotLink` (in pcall), `GetLootSlotType`, `C_Item.GetItemInfoInstant`, `GetLootSlotInfo`. Stop the whole loop at the first slot without link or info, or whose item is not a known enchanting material.
4. For each loot source pair from `GetLootSourceInfo` (max 100 values, step 2) store a record. If the Enchanting flag is set and an item was locked, that locked item is the source: one item, the looted quantity.
5. `LOOT_CLOSED`: reset all flags.

**Stored twice (two indexes)**
- Per material (bucket dust/essence/shard/crystal): latest loot details plus `Source[sourceItemID]` with accumulated `Items`, `Quantity`, `Distribution[quantity] = times seen`.
- Per source item: name, link, quality, item level, required level, type, subtype, icon, plus `EnchantingItems[materialID]` with accumulated `Items`, `Quantity`, `Distribution`, name, quality.

**Known material IDs**
- Dust: 10940 Strange, 11083 Soul, 11137 Vision, 11176 Dream, 16204 Illusion, 22445 Arcane.
- Essence (lesser/greater): Magic 10938/10939, Astral 10998/11082, Mystic 11134/11135, Nether 11174/11175, Eternal 16202/16203, Planar 22447/22446.
- Shard (small/large): Glimmering 10978/11084, Glowing 11138/11139, Radiant 11177/11178, Brilliant 14343/14344, Prismatic 22448/22449.
- Crystal: 20725 Nexus, 22450 Void.

## 9. Ignored-items window

Size 458 x 240, placed 215 px below the disenchant window's saved position. Title "Items ignored", close button.

```
| Items ignored                                   [X] |
| [ Session items N ]        [ Permanent items N ]    |
|  icon [item link]                          [trash]  |
|  ... (32 px rows, 2 px gap, alternating, scroll)    |
```

- Two tabs with counts (gold if above 0, grey if 0), underline on the active one. Session is the default; the last tab is remembered until reload.
- Hovering a name shows the item tooltip (by item ID) and highlights the row; the trash button (tooltip "Remove.") deletes the entry and redraws.
- Scrollbar only when the content overflows.
- No own dragging: it is hidden while the disenchant window is dragged and re-placed afterwards.

## 10. Item tooltip: disenchant information

**Trigger:** item tooltips on `GameTooltip` only (not chat-link or comparison tooltips). Forever uses `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item)`, because `OnTooltipSetItem` no longer exists; other clients hook the script. Nothing is installed on pure Mainline. Item ID comes from `C_Item.GetItemIDForItemInfo(link)`.

**Gate, in order:** tooltips enabled; required modifier held (see settings); item is Armor/Weapon of quality 2 to 4, or is an enchanting material. Poor, common and legendary never show.

**Header** (if "Show title"): blank line, then "Disenchant" (addon colour) on the left and, on the right, item ID (only if "Show ItemID") followed by item level. With the title off the ID/level line is not drawn at all.

**A. Equipment: "Expected" block** (computed if expected materials are on, or a price source plus expected value are on)
- Table choice: quality 2 uses the armor or weapon table; quality 3 the rare table; quality 4 the epic table.
- Level used: item level on Forever and TBC; on Era the required level (item level if 0). First range that contains it wins. No match: "No data".
- One line per material with chance above 0: icon, link, quantity text ("2-5x"), chance with 2 decimals. Lines are sorted by material quality. Materials not yet cached are skipped.
- If a price source is set, a sub-line "Auction" (plus data age for auxForever) with the unit price; or, with "price range" on, unit price x min to unit price x max quantity; "No data" when unknown.
- "Expected mat value" (if enabled): sum over materials of price x average quantity x chance/100, rounded to copper; "No data" if any price or quantity is missing.
- Money: Auctionator's formatter when Auctionator is the source, otherwise gold/silver/copper with coin icons.

**Level ranges and materials.** Forever ranges are by item level; Era ranges (in parentheses) by required level. Format: range: dust qty; essence qty; shard; crystal.

| # | Forever ilvl (Era) | Dust | Essence | Shard | Crystal |
|--|--|--|--|--|--|
| 1 | 5-15 (1-10) | Strange 1-2 | Lesser Magic 1-2 | none | none |
| 2 | 16-20 (11-15) | Strange 2-3 | Greater Magic 1-2 | Small Glimmering 1 | none |
| 3 | 21-25 (16-20) | Strange 4-6 | Lesser Astral 1-2 | Small Glimmering 1 | none |
| 4 | 26-30 (21-25) | Soul 1-2 | Greater Astral 1-2 | Large Glimmering 1 | none |
| 5 | 31-35 (26-30) | Soul 2-5 | Lesser Mystic 1-2 | Small Glowing 1 | none |
| 6 | 36-40 (31-35) | Vision 1-2 | Greater Mystic 1-2 | Large Glowing 1 | none |
| 7 | 41-45 (36-40) | Vision 2-5 | Lesser Nether 1-2 | Small Radiant 1 | none |
| 8 | 46-50 (41-45) | Dream 1-2 | Greater Nether 1-2 | Large Radiant 1 | none |
| 9 | 51-55 (46-50) | Dream 2-5 | Lesser Eternal 1-2 | Small Brilliant 1 | none |
| 10 | 56-60 (51-55) | Illusion 1-2 | Greater Eternal 1-2 | Large Brilliant 1 | Nexus 1 |
| 11 | 61-999 (56-60) | Illusion 2-5 | Greater Eternal 1-3 | Large Brilliant 1 | Nexus 1 |

**Chances**
- Uncommon armor: dust 75, essence 20, shard 5. Uncommon weapon: dust 20, essence 75, shard 5. (Row 1 has no shard, so it totals 95.)
- Rare: shard 99.5 and crystal 0.5; shard 100 where the row has no crystal.
- Epic: crystal 100 (shard 0, hidden). Rows without a crystal therefore show "No data".

**TBC only:** items of level 81+ use extra rows: 57-63: Arcane Dust 1-2, Lesser Planar 1-3, Small Prismatic 1, crystal slot empty; 64-70: Arcane Dust 2-5, Greater Planar 1-3, Large Prismatic 1, Void Crystal 1. Lower rows as Era but starting at 5, row 11 is 55-60. Skill requirement (skill: ilvl range): uncommon 1:1-20, 25:21-25, 50:26-30, 75:31-35, 100:36-40, 125:41-45, 150:46-50, 175:51-55, 200:56-60, 225:61-99, 275:102-120; rare 25:10-25, then same steps to 200:56-60, 225:61-97, 275:100-115; epic 225:61-95, 300:100-164. Forever applies no skill requirement.

**B. Equipment: "Real" block** (if "real materials" on): from this item's learned history. One line per material: icon, link, total quantity, share of total quantity (not a drop chance), 2 decimals; rows sorted by material quality. If "Show distribution": under each, "xN (times) pct%" lines, largest N first. No history: "No data".

**C. Material tooltip** (only if "real materials" on and there is a record): "(N items)" line (if title on); source items sorted by times seen ascending, each with link, count and share of all disenchants; capped at "Items to show" (default 5), then a "more..." line with the remaining percentage; then an overall "Distribution" block if enabled.

## 11. Price integrations

- **Auctionator:** tooltip unit price via `Auctionator.Utilities.BasicDBKeyFromLink` + `Auctionator.Database:GetFirstPrice`; reagent costs via `Auctionator.API.v1.GetAuctionPriceByItemID(callerName, itemID)`; format via `Auctionator.Utilities.CreatePaddedMoneyString`.
- **auxForever:** `AuxForeverAPI.GetLatestPrice(link)` returns price and age in days (0 shown as "Today", else "N days ago"). Not used for enchant reagent costs.
- No other integrations. No TSM.

## 12. Enchant window: opening and closing

**Triggers**
- Forever: `TRADE_SKILL_SHOW` (handled 0.5 s later) and `TRADE_SKILL_CLOSE`. Other clients: `CRAFT_SHOW` / `CRAFT_CLOSE`.
- Wand button in the disenchant window; middle click on the minimap button.

**Rules**
1. If enchant module disabled: nothing opens.
2. On profession show: Forever checks that the open profession is Enchanting (skill line 333 or name); other clients require a previous Enchanting spell success. If it is another profession and the window is open, close it.
3. If Enchanting is known and not already open: 0.1 s later open and fill the list; the frame appears after another 0.2 s, only if the profession is still open.
4. Profession close: window closes after 0.1 s.
5. Wand button (refused in combat): on Forever, if the own Enchanting window is not already open and shown, call `C_TradeSkillUI.OpenTradeSkill(333)`; the show event then opens the addon window. It remembers whether Blizzard's window was already visible; when the addon window is closed it hides Blizzard's window (`HideUIPanel(ProfessionsFrame)`) only if the addon caused it to open. Both windows stay visible together. On failure: "You need to open the enchanting tradeskill book and click refresh."
6. Minimap middle click only fills/opens when the profession is already open; otherwise nothing visible happens.
7. Closing by X or Escape marks the profession window as not open for the addon, so it reopens on the next profession show.

## 13. Enchant window: layout

Default and minimum 624 x 336, strata HIGH, draggable, resizable from the bottom-right grip up to screen size, position and size saved. A faint 12 px vertical splitter (brighter on hover) resizes the two lists (each at least 200 px); the split width is saved.

```
| [icon] Item enchanter   [Opt][Med][Easy][Triv][refresh][gear][?][X] |
| [ [x] Have Materials        ] || [ source dropdown                ] |
|  [n] Recipe name        (v)   || [item link]                  (v)  |
|  -  Recipe name         (v)   ||                                   |
|  status text                                        [Enchant]   // |
```

- Difficulty toggles (saved): a missing value counts as on. Clicking one clears the selection and refreshes.
- Refresh: clears the recipe and item selection and rebuilds both lists.
- "Have Materials" checkbox (saved).
- Source dropdown: "Items in bags", "Items on me", "Both" (saved). Uses `WowStyle1FilterDropdownTemplate` when available, else an AceGUI dropdown. Changing it clears the item selection and scrolls to top.
- Rows are 32 px with a 34 px step; the whole row or its check icon selects; clicking again deselects. Hover and selected states have distinct backgrounds.

## 14. Enchant window: recipe list

**Data (Forever):** `C_TradeSkillUI.GetFilteredRecipeIDs` (so Blizzard's own filters apply), `GetRecipeInfo` (only learned, not dummy), `GetRecipeSchematic(id,false)` (first item of each reagent slot and its required quantity), `C_Item.GetItemCount` for owned amount, `GetRecipeDescription` (pcall), `GetCraftableCount`, `relativeDifficulty` mapped to optimal/medium/easy/trivial (unknown = optimal), `canSkillUp`. Only when the own Enchanting window is open.
**Classic/TBC:** `GetNumCrafts`, `GetCraftInfo`, `GetCraftNumReagents`, `GetCraftReagentInfo`, `GetCraftReagentItemLink`, `GetCraftDescription`, only when `GetCraftDisplaySkillLine` is Enchanting.

**Display rules** (a recipe is listed only if all hold)
1. Its difficulty toggle is on.
2. It is an item enchant: the lower-cased name contains a localised "enchant bracer / cloak / weapon / 2h weapon / chest / boots / gloves / shield".
3. Its name is not excluded (runed rods, wizard and mana oils, magic/mystic wands, enchanted thorium bar, enchanted leather, smoking heart of the mountain).
4. With "Have Materials" on and no native filter: at least one can be crafted.

The list does not depend on the selected item.

**Row text:** "[craftable count] name" or "- name", coloured by difficulty: optimal ff8040, medium ffff00, easy 40c040, trivial 808080. Selected row's icon is a green check if craftable, a red cross if not.

**Recipe tooltip:** coloured name, description, "Reagents:" with icon, name and required count; with Auctionator as source also the cost of the required quantity per reagent ("No data" if unpriced) and a total ("No data" if any missing). Owned amounts are collected but not displayed.

**Have Materials and native filters (Forever):** the saved value is authoritative and is pushed into Blizzard's "only makeable" filter (`C_TradeSkillUI.Get/SetOnlyShowMakeableRecipes`) on each list build; if the profession is closed or in combat it is stored as pending and applied later. Blizzard's filter dropdown is asked to revalidate its reset button.

**Empty-list status messages:** profession not loaded; no difficulty selected; none match the difficulty filters; none craftable with materials; none match filters.

## 15. Enchant window: item list

- Empty until a recipe is selected.
- Sources: equipped slots 1 to 19 and/or bags 0 to 4. Armor/Weapon of an enabled "enchant quality" (1 to 4; common is off by default). Bag items without a hyperlink are skipped. Vellum (38682) is always listed if in bags.
- Slot match by recipe: bracer: WRIST; cloak: CLOAK; weapon: WEAPON, MAINHAND, OFFHAND, 2H, HOLDABLE; 2h: 2HWEAPON; chest: CHEST, ROBE; boots: FEET; gloves: HAND; shield: SHIELD (all `INVTYPE_*`). Vellum matches any recipe.
- On Forever, Blizzard's inventory-slot filter (if active) also narrows the list (`GetAllFilterableInventorySlotsCount`, `GetFilterableInventorySlotName`, `IsInventorySlotFiltered`, matched by localised slot labels with aliases; vellum exempt).
- The selection survives rebuilds only if link, bag, slot and equipped slot are identical.
- No matches: "There are no items for this enchantment."
- Refresh triggers: `BAG_UPDATE_DELAYED`, `PLAYER_EQUIPMENT_CHANGED` (according to the source), `TRADE_SKILL_LIST_UPDATE` (recipes); deferred to `PLAYER_REGEN_ENABLED` if in combat.

## 16. Applying an enchant ("bulk" enchanting)

There is no queue: the selection stays, so the player presses "Enchant" (or its key) once per application.

**Ready check, in order:** not during a running enchant; selected recipe craftable (else "You don't have any materials for that enchantment."); recipe and item both selected and still in the lists; slot type matches. The button is disabled first and enabled 0.2 s later with "You can start to enchant." plus "won't increase your skill" when `canSkillUp` is false.

**Button configuration**
- Forever: the button's click handler is replaced (only `LeftButtonUp`, to avoid double execution) and secure attributes are cleared. The click builds an `ItemLocation` from bag+slot or equipment slot, checks `IsValid`, then calls `C_TradeSkillUI.CraftEnchant(recipeID, 1, nil, location)` inside pcall; errors are printed in red.
- Other clients, equipped item: secure macro casting the recipe by name then using the equipment slot number, both with `[nocombat]`.
- Other clients, bag item: secure spell = recipe name with `target-bag`/`target-slot`.
- Fallback: macro cast + use by item name.

**During the cast:** footer "Enchanting..."; button disabled after 0.2 s (not immediately, or the key-up never arrives); busy flag cleared and lists rebuilt after a fixed 5.5 s. No cast events are used.

**Vellum:** selecting a vellum applies the enchant to it, producing a scroll. There is no handling of using scrolls.

## 17. Auto-confirm "replace enchant"

- Listens (pcall-guarded registration) for `REPLACE_ENCHANT`, `TRADE_REPLACE_ENCHANT`, `REPLACE_TRADESKILL_ENCHANT`, and also post-hooks `StaticPopup_Show`.
- Active only while the addon enchant window is open or an addon enchant is in progress.
- Confirms in the same frame by clicking button 1 of the visible popup (`StaticPopup_OnClick`); fallback `C_Item.ReplaceEnchant` / `ReplaceTradeEnchant` / `ReplaceTradeskillEnchant` then hides the popup; retries once next frame.
- A 0.5 s debounce prevents double confirmation.
- No setting to turn it off.

## 18. Welcome windows

- One for enchanting, one for disenchanting; 540 x 430, strata DIALOG, draggable, clamped to screen.
- Content: addon name, "Welcome screen - <module>", scrollable card with "How does it work?", "Filters", "Good to know" bullets (open the profession window; select recipe and item / bags are scanned; Proceed one by one; Cancel = session; Ignore = permanent; pause/play; keybinds; refresh after learning recipes; replacement is auto-confirmed; vellums).
- "Hide welcome screen" checkbox (ticking closes it) and "Close" button.
- Shown automatically once per session per module, unless hidden or in combat. The help button always shows it, docked 10 px right of its main window.
- While open, Escape closes it rather than the main window; it closes if the main window hides.

## 19. Minimap button / LDB

- LibDataBroker "data source" registered with LibDBIcon; default angle 220; show/hide stored in the profile.
- Icon: running, paused, or disabled variant.
- Clicks: Left = open disenchant window; Shift+Left = resume (if enabled and stopped); Right = open/close settings; Shift+Right = pause (if running); Middle = enchant window (if enabled). Other windows are closed first.
- Tooltip: addon name with status "Running" (green) / "Stopped" (orange) / "Disabled" (red); click hints (middle only if enchant enabled; shift hints only if disenchant enabled).

## 20. Slash commands

- `/dplus` and `/disenchanterplus`.
- `config`: close windows, open settings after 0.2 s.
- `minimap`: toggle the minimap button and print the new state.
- anything else or empty: print help.

## 21. Keybindings

- Four entries in Blizzard's key bindings, category "Disenchanter Plus": accept disenchant, cancel (session ignore), ignore (permanent), confirm enchant.
- Also configurable in the addon settings. Assigning: release the previous key, warn in chat if the key belonged to another action ("Action X is no longer assigned"), otherwise "configured correctly", bind, save.
- Accept and confirm-enchant keys are additionally bound as real clicks on the respective secure button (`SetBindingClick`), re-applied when each window is created, so the protected action works from the keyboard.
- "Character-specific keybindings": saves to binding set 2 (copying the current bindings first), else to the current set (`SaveBindings`, `GetCurrentBindingSet`).

## 22. Sounds and chat output

- Custom sounds on the `SFX` channel (`PlaySoundFile`), 0.01 s delayed: window open, window close, button click, tab change (unused by current windows), money dialog. "Mute sounds" silences all.
- Chat prefix "DP:" in the addon colour. Levels: ERROR and INFO always; WARNING, DEBUG, LOG, TIME, DUMP only with debug on.

## 23. Settings window

Opened as an AceGUI frame 600 x 480 (not resizable) with a tree of tabs; also registered in Blizzard's AddOns options. Status bar shows name and version. While open, the disenchant ticker is cancelled; on close it restarts after 1 s and the enchant window is restored if the profession is open. Escape closes it.

| Tab | Setting (key) | Type | Default | Meaning |
|--|--|--|--|--|
| General | Disable all (`disableAll`) | toggle | false | turns tooltips, auto-disenchant and enchant off; unticking turns all three ON |
| General | Hide welcome screen (`hideWelcomeScreen`) | toggle | false | also closes open welcome windows |
| General | Mute sounds (`muteSounds`) | toggle | false | |
| General | Hide Minimap Icon (`profile.minimap.hide`) | toggle | false | untranslated label |
| General | Hide windows (`hideInCombat`) | toggle | true | hide during combat |
| General/Appearance | Font size (`profile.uiFontSize`) | range 10-18 | 15 | live |
| General/Appearance | Window opacity (`profile.uiOpacity`) | range 0.5-1, step 0.05 | 0.8 | window, card, header backgrounds |
| Enchant | Enable (`enchantEnabled`) | toggle | true | |
| Enchant | Filter without materials (`filterWithoutMaterials`) | toggle | false | same as Have Materials |
| Enchant | Craft types (`enchantCraftType` "1".."4") | multi | all true | optimal, medium, easy, trivial |
| Enchant | Item qualities (`enchantItemQuality` "1".."4") | multi | 2,3,4 true | items offered for enchanting |
| Disenchant | Enable (`autoDisenchantEnabled`) | toggle | true | starts/stops ticker, changes icon |
| Disenchant | Update time (`autoDisenchantDbTimeout`) | range 5-30 s | 10 | restarts ticker |
| Disenchant | Only soulbound (`onlySoulbound`) | toggle | false | |
| Disenchant | Show item qualities (`showItemQuality`) | toggle | true | has no effect |
| Disenchant | Item qualities (`itemQuality` "2".."4") | multi | all true | refreshes header toggles |
| Disenchant | Clean session list / Clean permanent list | buttons | | no confirmation |
| Tooltips | Enable (`tooltipsEnabled`) | toggle | true | |
| Tooltips | Press key to show (`pressKeyDown`) | select | `1_none` | `2_alt`, `3_shift`, `4_control`, `5_altShift`, `6_altControl`, `7_altShiftControl`, `8_shiftControl` |
| Tooltips | Show title (`showTitle`) | toggle | true | |
| Tooltips | Show ItemID (`showItemID`) | toggle | false | |
| Tooltips | Show zero values (`zeroValues`) | toggle | true | |
| Tooltips | Show expected materials (`showExpectedEssences`) | toggle | true | |
| Tooltips | Auction price range (`showAuctionPriceRange`) | toggle | false | needs price source |
| Tooltips | Expected material value (`showExpectedValue`) | toggle | false | needs price source |
| Tooltips | Real materials obtained (`showRealEssences`) | toggle | true | |
| Tooltips | Distribution (`showDistribution`) | toggle | true | |
| Tooltips | Items to show (`itemsToShow`) | range 1-20 | 5 | |
| Keybindings | Enable (`keybindingEnabled`) | toggle | false | only greys out the key fields |
| Keybindings | Character-specific (`keybindingCharacterSpecific`) | toggle | false | |
| Keybindings | Four keys (`acceptDisenchant`, `cancelDisenchant`, `ignoreDisenchant`, `confirmEnchant`) | keybinding | none | |
| Advanced | Enable debug (`advanced.debug`) | toggle | false | |
| Advanced/Integration | Price source (`priceSource`) | select | none | none, auctionator, auxforever |
| Maintenance | Stats | read-only | | enabled state, entry counts (items, dusts, essences, shards, crystals), memory KB/MB |
| Maintenance | Update / Consolidate / Clean up / Purge | buttons | | see section 24 |

## 24. Database maintenance

- **Update:** only prints a message (not implemented).
- **Consolidate** and **Clean up:** confirmation popup, then only print a message (not implemented).
- **Purge:** confirmation popup ("cannot be undone"), then empties items, dusts, essences, shards, crystals.
- Confirmation popup: 410 x 140 with Accept and Cancel; closing settings cancels it.
- Stats are computed once when the options table is built (at login), so they go stale. Memory is measured with `collectgarbage` + `UpdateAddOnMemoryUsage`, at most every 15 minutes.

## 25. Appearance (common)

Shared style: dark blue-grey panels with 1 physical pixel borders, purple header with a gold rule, gold-highlighted toggles, red-hover close button, Blizzard `MinimalScrollBar` in place of the template scrollbar, fonts that follow the size setting live, backgrounds that follow the opacity setting. Addon colour ED6BFF.

## 26. Saved data shape (`DisenchanterPlusDB`)

- `profileKeys` (AceDB).
- `profiles.<name>`: `minimap { hide, minimapPos }`, `uiFontSize`, `uiOpacity`.
- `global.data`: `items[itemID]`, `dusts[matID]`, `essences[matID]`, `shards[matID]`, `crystals[matID]`, `unknown` (unused), `characters["Name - Realm"] = true`.
  - `items[itemID]`: `ItemName, Quality, ItemLink, ItemLevel, ItemMinLevel, ItemType, ItemSubType, ItemTexture, EnchantingItems[matID] { ItemName, Quality, Items, Quantity, Distribution }` (tooltip code also leaves stray `Items`, `Quantity`, `ItemID` keys here).
  - material records: `ItemName, ItemID, ItemLink, ItemIcon, Quality, Quantity, Type, CurrencyID, Time, IsTradeSkill, EnchantingItemType, Tier, Source[itemID] { ItemName, Quality, Items, Quantity, Distribution }`.
- `global.characters["Name - Realm"].info`: realm, realmID, name, level, class, race, faction, locale.
- `char["Name - Realm"].general`: all keys of section 23 plus `disenchantFrameOffset {xOffset,yOffset}`, `enchantFrameOffset {xOffset,yOffset}`, `enchantFrameSize {width,height}`, `enchantListLeftWidth`, `enchantItemSource` ("bags", "equipped", "both"; migrated from boolean `enchantShowEquippedItems`), `permanentIgnoredItems`, `sessionIgnoredItems`, `pendingEnchantRecipeFilters`, `priceSource`; unused: `disenchanProcessEnabled`.
- `char[...].advanced.debug`.

## 27. API, events and client workarounds (summary)

**Events:** `UNIT_SPELLCAST_SENT/START/STOP/SUCCEEDED/FAILED/INTERRUPTED`, `LOOT_READY`, `LOOT_CLOSED`, `BAG_UPDATE`, `BAG_UPDATE_DELAYED`, `ITEM_LOCKED`, `PLAYER_REGEN_DISABLED/ENABLED`, `PLAYER_EQUIPMENT_CHANGED`, `TRADE_SKILL_SHOW/CLOSE/LIST_UPDATE`, `CRAFT_SHOW/CLOSE`, `REPLACE_ENCHANT`, `TRADE_REPLACE_ENCHANT`, `REPLACE_TRADESKILL_ENCHANT`.

**Main APIs:** `C_Container.GetContainerNumSlots/GetContainerItemInfo/GetContainerItemID`, `C_Item.GetItemInfo/GetItemInfoInstant/GetItemIconByID/GetItemIDForItemInfo/GetItemNameByID/GetItemCount/GetItemInventoryTypeByID/GetItemInventorySlotInfo`, `GetInventoryItemLink/ID`, `C_SpellBook.IsSpellKnown`, `GetProfessions`, `GetProfessionInfo`, `C_TradeSkillUI.*` (above), `ItemLocation`, loot functions, `SetBinding`, `SetBindingClick`, `SaveBindings`, `GetBindingAction`, `GetBindingText`, `UISpecialFrames`, `HideUIPanel`, `C_Timer.After/NewTicker`, `C_AddOns`.

**Workarounds**
- `issecretvalue` before comparing spell IDs.
- pcall around `CraftEnchant`, `GetRecipeDescription`, `GetLootSlotLink`, event registration, popup clicks, database writes.
- Combat: check both `InCombatLockdown` and `UnitAffectingCombat`.
- Secure button: register down and up; never disable it inside the same click; restore the template's original `OnClick` after using a custom one.
- `StaticPopup_Visible` returns (name, frame) on new clients, only the frame on old ones.
- Scroll child height must be grown by hand or long lists cannot scroll.
- Hiding a row under the mouse fires its leave script, so reset row tables only after hiding.
- `BackdropTemplateMixin` presence test.

**Client quirks revealed by CHANGELOG fixes**
- 3.1.1.0: icons disappeared when the image folder was removed (texture paths are hard dependencies).
- 3.0.4.3: keybinds reverted after `/reload` unless saved with `SaveBindings`.
- 3.0.4.2: hiding Blizzard's profession window from the addon broke its "Craft All" button layout on Forever.
- 3.0.4.1: refreshing lists while hovering a row raised a nil-index error; Escape left the disenchant window unable to reopen.
- 3.0.3.2: error when moving the enchant window during combat.
- 3.0.3.1: Forever disenchant predictions must use item level, not required level.
- 3.0.1.1: spell IDs can be "secret" values on Forever; non-English clients need Enchanting detected by skill line ID.
- 3.0.1.0: tooltip appeared on poor/common items.
- 3.0.0.3: Enchant button did nothing; lists did not scroll; duplicate frame names; replace popup had to be accepted; Escape blocked reopening.
- 3.0.0.1: the recipe list showed another profession's recipes; `SetFont` rejects the flag "NONE".
- 3.0.0.0: ElvUI_BenikUI broke because of early event registration.
- 2.0.1.4: protected-field access warnings; tooltips showed while disabled.
- 2.0.0.1: failed disenchants used to go to the PERMANENT ignore list.
- 1.0.8.x: spell events not restarting after failure/interrupt; combat lockdown with looting; missing auction price error.
- 1.0.4: `GetItemInfoFromHyperlink` problem with Blizzard_SharedXML.

---

## 28. Weak spots (do better in the new addon)

**Risk of destroying or altering a wanted item**
1. The bag and slot are stored when the item is proposed and never re-verified at click time. If the bags are sorted or the item moved, Disenchant hits whatever is now in that slot (the window still shows the old item). `BAG_UPDATE` only refreshes the counter.
2. No protection for equipment sets, unbound valuable items, high item level, upgrades, items not yet seen by the player; no lock feature beyond the two ignore lists; no confirmation for epics. Epic is enabled by default, and "Only soulbound" is off.
3. Keybind fires Proceed with no extra guard, so key repeat or spam can destroy the next item as soon as it loads.
4. Changing a quality toggle does not withdraw an already proposed item of a now-disabled quality.
5. Replace-enchant is auto-confirmed for ANY replacement while the window is open (it opens automatically with the profession), including manual ones and enchants on a trade partner's item; no option to disable.
6. Enchant application has no final check that the bag slot still holds the selected item.
7. Combat end re-enables Proceed even when there is no item or the skill is insufficient.

**Wrong behaviour**
8. Any failure reason (moving, stunned, mounted, a second click) reports "cannot be disenchanted" and session-ignores the item; the GUID filter does not stop a second attempt because it overwrites the GUID.
9. Interrupted-cast handler has no unit or spell filter: other units' interrupts reset the state.
10. Cancelling the ticker resets the "disenchanting" flag immediately after setting it.
11. Restart depends on `LOOT_CLOSED`/failure events; if none arrives the process stays stopped. Any loot window restarts it.
12. Closing settings restarts the ticker even if the user had paused.
13. Reading the targeted item after the slot was emptied passes nil to `GetItemInfo` and errors.
14. Loot loop stops at the first non-material or link-less slot (money, other items), losing data; a lock event without slot can cause a nil table key error and leave the "looting" flag stuck.
15. "Last locked item" can be an unrelated item the player moved, corrupting history.
16. Tooltip code writes into stored records while displaying them.
17. "Real" percentages for equipment are quantity shares, not drop rates; material tooltip lists least frequent sources first; the "more" line prints a count with decimals that is (disenchants minus limit), not hidden items.
18. Sort comparators built with boolean chains are unreliable when fields are nil.
19. Expected table: percentages are fixed approximations; row 1 totals 95%; epics below item level 56 show "No data".
20. Item type, recipe patterns, exclusions and profession checks depend on translated strings; on unsupported client languages (ptBR included) nothing qualifies or recipes vanish.
21. Holdable off-hands are offered for weapon enchants; shirts, tabards, picks, poles and other non-disenchantable gear are proposed and only rejected after a failed cast.
22. Uncached items are silently skipped in scans and tooltips (no retry).
23. Enchant busy state is a blind 5.5 s timer.
24. Ignore by item ID only; no per-instance or per-link ignore; no temporary "skip".
25. Secure attributes and button enabling are changed from delayed timers that can fire in combat (blocked action).
26. The close button of the disenchant window cannot dismiss it for good; it returns within the interval.
27. Keybinding "Enable" toggle does not actually enable or disable anything; binding an empty key is not handled.

**Fragile or dead code**
28. Update, Consolidate and Clean up do nothing; "Show item qualities" and `disenchanProcessEnabled` are unused; two near-identical keybinding setting modules.
29. Global leaks (percentage table, config registry, popup helpers); no schema version in the DB; no export/import; history grows without limit.
30. Skill requirement is never checked on Forever.

---

## Feature list

1. Forever/Classic/TBC client detection
2. Start-up sequence, init chat line, settings migration
3. Character registry in DB
4. Enchanting profession and Disenchant-spell detection
5. Bag scanning with filters (type, quality, soulbound, ignores)
6. "Items left" counter
7. Auto-disenchant ticker with configurable interval
8. Cast state machine (sent, start, failed, interrupted, loot close)
9. Disenchanting chat message
10. Auto session-ignore on failed disenchant
11. Disenchant window
12. One-click secure Proceed button (bag/slot targeting)
13. Cancel = skip for this session
14. Ignore = permanent ignore
15. Quality toggle buttons
16. Pause / Play
17. Close until next pass, Escape handling
18. Item icon tooltip and skill/status line
19. Ignored-items window with tabs, counts, removal
20. Clear session / permanent list buttons
21. Hide windows and disable actions in combat, restore after
22. Saved window positions, dragging
23. Loot learning database (per item and per material, distribution)
24. Tooltip: expected materials and chances
25. Tooltip: auction price per material and price range
26. Tooltip: expected material value
27. Tooltip: real history for equipment, with distribution
28. Tooltip: source items on enchanting materials
29. Tooltip: modifier key, title, item ID/level, zero values, item cap
30. Auctionator integration
31. auxForever integration
32. Enchant window auto open/close with profession
33. Wand button opens Enchanting and restores Blizzard window state
34. Recipe list with difficulty colours and craftable counts
35. Difficulty filters
36. Have Materials filter synced with native filter
37. Mirroring of native slot filters
38. Recipe tooltip with reagents and cost
39. Item list by recipe slot: bags, equipped, both
40. Common-to-epic quality filter for enchant targets
41. Vellum support
42. Apply enchant (CraftEnchant on Forever; secure spell/macro elsewhere), skill-up warning
43. Auto-confirm replace-enchant
44. Refresh button
45. Resizable window with draggable splitter
46. Welcome / help windows
47. Minimap / LDB button with status icons and clicks
48. Slash commands
49. Four keybindings, character-specific option
50. Custom sounds and mute
51. Appearance: font size, window opacity, shared style
52. Settings window (and Blizzard AddOns entry), Disable all
53. Maintenance: statistics, memory usage, purge with confirmation (plus three stub actions)
54. Debug mode and chat log levels
55. Localisation (5 languages)

## Not understood / not confirmed

- Nothing was run in game; everything here is from reading the source.
- Whether `C_TradeSkillUI.CraftEnchant` and the secure `target-bag`/`target-slot` disenchant work unchanged on the current Forever build (the code and changelog imply so).
- Whether the settings window flashes or stays visible at login: it is created (and AceGUI shows new frames) during start-up with no explicit hide.
- Whether `REPLACE_ENCHANT`-named events actually exist as registrable events on Forever (registration is pcall-guarded).
- Whether the disenchant percentages and item-level ranges are correct for Forever; they are the addon author's table, not verified against official sources.
- Whether Enchanting Vellum (38682) exists on Forever.
- Whether Forever imposes a skill requirement for disenchanting (the addon assumes none).
- The reagent cost call returns prices only for the Auctionator source; behaviour with auxForever for recipe costs is simply "no costs".
- Vendor libraries (`Libs/`) and non-English locales were not read, as instructed.
