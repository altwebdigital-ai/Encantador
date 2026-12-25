# Behaviour spec, part 1: main addon file, lines 1-9000

Source covered: the "Forever" main file of the Pro Enchanters addon, lines 1-9000 (the Triggers window builder was followed to its end, about line 9620). Load-time defaults and slash registration (about lines 14186-15005) were also consulted so that every setting used here has a default. This document describes behaviour only, for a clean-room rewrite. Message texts are paraphrased.

Parts of the behaviour that live in other files are named only; they are listed at the end.

---

## 0. Overview

An assistant for a player selling enchanting services. Main pieces:

1. Main window "Work Orders": one card per customer.
2. "Enchants" window docked to the right of it: a grid of enchant buttons; it also has a crafting mode for all professions.
3. Trade window helper (other part).
4. Chat scanning, auto invite, auto messages (mostly other parts; the invite and join logic is here).
5. Settings window with tabs and sub-pages, popup queue window, message logs, gold log.

Client facts the code relies on:
- WoW Forever is detected as `WOW_PROJECT_ID == 18`. It runs the mainline UI engine with Classic-era content.
- Character names are "First Last". `UnitName` returns only the first name (the last name comes back in the realm position). `GetUnitName(unit, true)` gives the full name, which is what chat events carry. All work orders and history are keyed by the full chat name. On other clients `UnitName` is used.
- Addon chat output is routed to an optional dedicated chat tab (falls back to normal print).
- All outgoing chat goes through a queue (defined elsewhere): lines to the same player/party/raid/guild are sent in order, one after the previous one is confirmed sent, and placeholders (LOCATION, MAPPIN, PROFLINK) are expanded at send time. Resolved at call time, so file load order does not matter.

---

## 1. Minimap button and addon compartment button

**What the player sees**
- A minimap button (LibDataBroker + LibDBIcon, custom icon). Compartment entries are declared in the TOC (handlers defined elsewhere).
- Tooltip (anchored below-left of the button) lists the click actions. Each toggle line is coloured green when the state is on, red when off.

**Controls**

| Input | Effect |
|---|---|
| Left click | Show/hide the main window and the Enchants window together |
| Shift + left | Toggle Auto Invite (per character), chat confirmation, tooltip rebuilt, title bar checkbox synced, bag/BoP state refreshed |
| Alt + left | Toggle Pause Invites (per character), same feedback |
| Ctrl + left | Hide the minimap button (re-enable with `/pe minimap`) |
| Right click | Toggle Work While Closed (per character), syncs both checkboxes, refreshes BoP state |
| Shift + right | Reset window position and size |

Order of modifier checks on left click: Ctrl, then Alt, then Shift, then plain.

**Saved**: hidden flag in an AceDB database `ProEnchantersDB`, profile field `minimap.hide` (default false).

---

## 2. Sounds

- 34 short voice-line sound files (orc, druid, dwarf, human, tauren, troll, plus a sci-fi alert) are registered in LibSharedMedia under type "sound", so the sound lists also show other addons' registered sounds.
- A single play function: plays only when the master setting EnableSounds is true, on the "Master" channel.
- Every addon invite attempt also plays the game's map-ping sound (`SOUNDKIT.MAP_PING`), independent of EnableSounds.
- Party-join sound plays when a customer joins (section 7).

## 3. Fonts and theme

- A bundled narrow sans font is used everywhere. On Chinese, Taiwanese and Korean clients the game font is used instead (the bundled one lacks glyphs); fallback chain: GameFontHighlight's file, STANDARD_TEXT_FONT, then per-locale game font files. An empty font path must never be passed (it errors).
- Base font size 12, overridable by `/pefontsize N` (applies after reload).
- Colors: ten theme slots plus an opacity value, read once at load into the windows (changes need a reload). Derived scroll-bar shades: pushed = base + 25%, highlight = base + 50%, disabled/track = base - 50% at half alpha.
- Window borders are 1 px; inner bars are drawn 1 px inside so the border stays visible.

---

## 4. Name handling and whisper opening

- "Unit name" helper: full name on Forever, short name elsewhere.
- "Open whisper to X": uses `ChatFrameUtil.SendTell`, else `ChatFrame_SendTell`, else opens the chat box with "/w X ". The helpers are preferred because "/w First Last" would treat "Last" as the message.
- Self comparison uses the whole name, so a customer whose first name equals yours is still invited.

---

## 5. Invite engine

**Triggers**: chat triggers, invite-word whispers, popup "Invite", context menu "Invite Customer", work order and message log invite buttons. Each passes a name and an invite type string (for example "whisperinvite", "contextinvite", "invitemessage"; default "nonexist").

**Rules, in order**
1. Remember the last invited name. Build comparison keys for target and self.
2. Max party size = MaxPartySize (fallback 40). For type "whisperinvite" with BypassMaxPartySize on, max = 40.
3. Current size = `GetNumGroupMembers()` if in a group, else 0.
4. Play the map-ping sound.
5. If DelayInviteTime > 0, do the rest after that many seconds (`C_Timer.After`). Note: the party size was read before the delay.
6. If max > current:
   - If not in a raid and current >= 4: call `C_PartyInfo.ConfirmConvertToRaid()`, print a notice, and send the invite 1 second later.
   - Never invite yourself.
   - Record the name in the "addon invited" list (with the invite type) BEFORE inviting, so an instant accept is still recognised.
   - Invite with `C_PartyInfo.InviteUnit`, using the name with the "-realm" suffix removed if the per-character TrimServerName option is on, else the name as received.
7. Else (group full): build the "group full" message (CUSTOMER replaced by the trimmed name). Only if Work While Closed is on, or the main window is visible: whisper it; if the template is empty, print a local notice instead.

The addon-invited list is cleared at login.

---

## 6. Legacy popup dialogs (mostly unused)

Three `StaticPopupDialogs` are defined: invite-a-potential-customer (Invite / Cancel / Temp Ignore), custom request text entry, and "create work order for X?". The code that showed them is commented out; the custom popup window (section 23) replaced them. The logic of the invite dialog still documents the intended "Invite" behaviour:
- Store the customer's message; apply any enchant-specific trigger match (adds the enchant to the future work order and changes the message).
- If PopUpWhispersOnly: do not invite. Send the invite whisper (only if non-empty and not recently whispered), record the time, increment the whisper counter, warn if more than 60, mark as "msgsent" in the addon-invited list.
- Else invite (type "invitemessage") and log the message.

Custom request: creates a clickable custom hyperlink line (link data: customer name and request text) on that customer's work order.

---

## 7. Player joins your group: welcome message, work order

**Trigger**: system messages "X joins the party" / "X has joined the raid group" (parsed in the chat handler elsewhere).

**Rules, in order**
1. Ignore an empty name. Clear the "recently auto-invited" delay for this player (they accepted; a later request can invite them again).
2. Require that you are the group leader. A freshly formed group may not mark you as leader yet: if no one else is leader and you are not an assistant, retry every 0.5 s, up to 20 attempts (10 seconds). If it is not your group, remove them from the addon-invited list and stop. Each joining player is processed independently.
3. Ensure a message log entry exists for them.
4. Continue only if Work While Closed is on or the main window is visible; otherwise drop them from the addon-invited list and stop.
5. Read whether the addon invited them, then consume that entry.
6. Apply the configured raid icon to yourself (RaidIcon setting). On Forever `SetRaidTarget` is protected (ADDON_ACTION_FORBIDDEN), so a glowing button with the icon is shown for the player to click; implemented elsewhere.
7. If EnablePartyJoinSound: play PartyJoinSound.
8. Send the welcome message immediately (even if the work order is delayed):
   - Template = WelcomeMsg (default if nil); CUSTOMER replaced by the capitalised name.
   - Empty template: send nothing.
   - NoWelcomeManualInvites on and not addon-invited: send nothing.
   - WhisperWelcomeMsg on: whisper; else raid chat if in raid, else party chat.
9. If DelayWorkOrder on and the player was NOT addon-invited: queue a "delayedwo" popup (create work order?). Otherwise create the work order now (lower-case name).
10. If the customer name box of the main window is empty, fill it with their name.

---

## 8. Right-click unit menu entries

- Added via `Menu.ModifyMenu` to: MENU_UNIT_SELF, MENU_UNIT_PLAYER, MENU_UNIT_PARTY, MENU_UNIT_RAID, MENU_UNIT_FRIEND, MENU_CHAT, MENU_VEHICLE, MENU_NAMEPLATE.
- Not added at all if DisableContextMenu is on, if the Gamepad UI is active, or if the Menu API is missing.
- No entries when the menu has no usable player name (nil, empty, or a secret value checked with `issecretvalue`).
- Full name = name plus `surname` field when present and not secret.
- Section titled with the addon name:
  - "Invite Customer" (hidden for yourself): an addon invite (counts for the welcome rules). The game's own Invite stays a manual invite.
  - "Create Work Order": creates it, puts the name in the customer box, opens both windows if closed.
  - "Focus Player": only puts the name in the customer box.
  - "Add/Remove Temp Ignore" (label becomes "Add/Remove Ignore" when permanent ignores are on).

**Gamepad UI detection** (Forever): `InputUtil.IsGamepadUIEnabled()` in pcall, else CVar `InputDeviceInterfaceStyle` == "1". Reason: any addon menu entry breaks controller navigation and taints Blizzard's gamepad code. Checked once at load (switching style reloads the UI).

---

## 9. Blizzard Settings > AddOns page

- A canvas page: 64 px icon, title with author, version (from `C_AddOns.GetAddOnMetadata` or `GetAddOnMetadata`), two lines of help text, and an "Open Pro Enchanters" button.
- Registered with `Settings.RegisterCanvasLayoutCategory` + `Settings.RegisterAddOnCategory`, fallback `InterfaceOptions_AddCategory`.
- Button: closes the Blizzard settings panel and game menu (`HideUIPanel`), EXCEPT with the Gamepad UI (closing Blizzard windows from addon code breaks the controller), then shows the main window and Enchants window.

---

## 10. Window reset

- "Reset Frame Pos and Size": if the main window is minimised (height < 240) restore it first; centre it; size 455x630; Enchants window to minimum width, re-docked; restore a hidden Enchants window; chat confirmation.
- `/pe reset` variant: anchors the main window 200 px below the top, shows all its parts, size 455x630, re-docks Enchants.
- Docking the Enchants window: top-left to main window's top-right (-1 px); if the main window is not minimised, also bottom to bottom (same height) and clamp width to min..max. Frame level 1. The "<" snap button is hidden.

---

## 11. Enchant data preparation

- Enchant table is data defined elsewhere: key -> name, stats string, slot, level (skill required), spell_id, reagents.
- Entries whose spell does not exist on this client (`C_Spell.GetSpellName` returns nil) are removed at load (Season of Discovery leftovers).
- Three orderings:
  - Default: skill level descending (missing level = 0, goes last), then name, then key.
  - Slot View: slot, then stat type, then stat value descending, then key.
  - Stat View: stat type, then value descending, then key.
  - Stat value = first number in the stats text; stat type = the words after "+N ".
- "Find enchant by typed name" (used by !commands): drop the first character (the "!"), lower-case, remove all spaces, compare with every localised enchant name processed the same way; returns the key and language or nothing.

---

## 12. Shared widgets

- Small dropdown (LibUIDropDownMenu): blizzard textures hidden, flat background; width = longest item + 20 px (optional minimum); checkmark on the current value; calls a change callback.
- Scrollable list dropdown (used for sounds): 250 px wide, 10 visible rows of 20 px, the title shows the last pick; flat-coloured scroll bar with "-" on both arrow buttons.
- All scroll bars are restyled flat (thumb and arrows solid colour).

---

## 13. Tooltips (only when EnableTooltips is on)

Contextual tooltips on most buttons. The enchant-button tooltip changes live while modifier keys are held (checked every frame; rebuilds on change):

| Held keys | Tooltip says |
|---|---|
| none | Left: add to focused work order. Right: toggle favourite |
| Shift | Left+Shift: send mats list to focused customer (party/raid/whisper). Right+Shift: send the enchant link |
| Shift+Ctrl | Forced whisper of the mats |
| Ctrl | Remove from focused work order |
| Alt | Quick add to the trade partner's work order |
| Ctrl+Alt | Remove from the trade partner's work order |
| Shift+Ctrl+Alt | "Un-sync" (hide) this enchant; re-enable in settings |

A footer lists the combos. High-value enchants add a gold-price line (elsewhere).

Other tooltips defined here (their widgets may live in other parts): the Create button (names the customer; says it scrolls to an existing order), Target, Finish All, Gold Traded (left: log, right: pin gold/hour), Popup Window, Msg Logs, title (Shift-click advertises, click minimises), crafting title (show/hide crafts lacking mats), Custom Request, Add Expense, customer card title (left: focus; right: generate an Auctionator shopping list), "use all mats" (count inventory materials in the trade buttons), expense checkbox (explains the money format: forms like 3g50s10c, spelled units, decimals; a bare number means gold; "k" is not supported; added to the order on trade accept; fixable with Add Expense), trade history box (left: focus; Shift+left on an enchant: send mats; Ctrl+left: remove it), card minimise, card close (left: finish and close; Ctrl+left: also ignore the customer), customer "all mats" button (click: send all required mats; Shift: send list of requested enchants; Ctrl: remove all requested enchants), trade-window enchant buttons (apply enchant; link missing mats; "you need a set of mats in bags").

---

## 14. Main window "Work Orders"

Size 455x630, resizable 455-1100 wide, 250-2000 high; movable by drag; strata DIALOG; default position top, -200; window scale applied. Re-lays out cards when resized (if height >= 240).

```
+------------------------------------------------------------+
|       "Pro Enchanters - Work Orders"      WWC[ ] AI[ ] PI[ ] |  25 px title
+------------------------------------------------------------+
| Customer: [__________] [Create]        [Msg Logs] [Target] |  35 px
+------------------------------------------------------------+
| work-order bar: Min All / Min Done / Details / History / Size (20 px)
| scrollable list of work order cards                     [>]|
|                                                            |
+------------------------------------------------------------+
| Close  Settings  Finish All Work Orders   Popup Window  Gold Traded: X  (grip)
+------------------------------------------------------------+
```
(The three checkboxes sit at the right end of the title bar.)

**Title bar**
- PI = Pause all addon invites; AI = Auto Invite; WWC = Work While Closed. All per character, each with a one-line tooltip. AI and WWC refresh the BoP material state.
- Title button: click = minimise/maximise; Shift-click = post the advertisement to the next ticked channel (same as `/peadvert cycle`).
- Minimise: remember height, shrink to 60 px (title + customer bar only), hide list, bars, bottom buttons; hide the Enchants window too only if it is docked. Maximise restores.
- On show: refresh BoP state; show the ">" button if the Enchants window was minimised; if the window is minimised, maximise it.
- ">" button (right edge, only when Enchants was minimised): brings the Enchants window back and re-docks it.

**Customer bar**
- Name box, max 25 characters, no autofocus. Enter = same as Create. Every text change updates the Target button.
- Create: creates a work order for the name (or scrolls to the existing one; with UseTargetForWorkOrder and an empty box uses your target), clears focus, refreshes that customer's history.
- Msg Logs: toggles the message log window for the customer in the box.
- Target button is a secure action button (macro type, registered for both click phases): macro clears target and targets the name. If the name is your own (compared with full and short forms) the label becomes "Ping" and the macro pings yourself using the client's localised ping slash command (ping type configurable by a global, default plain). In combat the macro cannot be changed: the last requested name is kept and applied on `PLAYER_REGEN_ENABLED`.

**Bottom bar**
- Close: hides the window.
- Settings: if the settings window or any settings sub-page is open, close all; else open settings. Always closes all sub-pages first. State is decided from what is visible (not from a flag).
- Finish All Work Orders (NO confirmation): for each open order: mark completed, hide, remove its auction shopping list, append an "end of work order #N" line to that customer's trade history, clear their message logs. Then refresh the log window, clear the customer box, clear the enchant filter (not while in crafting mode, whose sentinel filter text keeps enchant buttons hidden), reset the list layout.
- Popup Window: opens the popup window.
- "Gold Traded: <money>": shows the session total (session gold log, loaded at login). Hover shows the gold-per-hour panel; right-click pins/unpins it; left-click opens the gold log.
- Resize grip (bottom right).

**On hide**: closes settings, every settings sub-page, gold log, message log and its context menu.

**Escape**: if CloseOnEscape and not Gamepad UI, the main window is added to `UISpecialFrames`.

---

## 15. "Enchants" window

Child of the main window, docked to its right. Width 240 (min) to 840 (4 columns of 200 px), height follows the main window while docked; independently movable and resizable.

```
+------------------------------+
|        "Enchants"      CM[ ] |  title; "<" snap button appears when detached
| Filter: [Sort v] [____] [Clear]
| [icon|Name\nstats        *$] |  buttons 195x30, row height 35
| ...                          |
| Custom Request | Add Expense |  grip
+------------------------------+
```

**Header**
- Sort dropdown: Default / Slot View / Stat View (saved in SortBy).
- Filter box: live, case-insensitive, plain substring over "name + stats (parentheses removed)". Enter clears focus. "Clear" empties it.
- Title button "Enchants": click minimises the whole Enchants window (saved EnchantsFrameHidden, stays hidden across openings and reloads until ">" is used).

**Grid rules**
- Only enchants enabled in the character filter are shown.
- Favourites first (in the current order), then the rest, filling left to right then down; column count depends on width; grid re-flows when the column count changes.
- Every disabled enchant must have ALL its pieces hidden (button, background, star, icon, info hotspot).

**Each button**
- Two-line label: enchant name without the "Enchant " prefix, then stats without "()+".
- Slot icon (character-sheet slot art tinted by main stat) at bottom left; hovering that 20x30 hotspot shows the game's spell tooltip (loads the spell first; shows "loading" meanwhile) plus the high-value line. Uses `GameTooltip:AddSpellByID` or, on mainline, `SetSpellByID`.
- Favourite star top right. Gold coin bottom right for high-value enchants. For enchants needing bind-on-pickup materials, a number on the icon shows how many casts your bags allow.

**Clicks** (customer = name box; all clicks clear filter focus)

| Click | Action |
|---|---|
| Right + Shift (no Ctrl/Alt) | Send the enchant's clickable profession link to the customer |
| Any other right | Toggle favourite, re-sort, notify the advertisement auto-update |
| Left + Shift+Ctrl+Alt | Disable this enchant for the character (also unticks it in settings) |
| Left + Shift+Ctrl | Whisper "name+stats, mats required: list" to the customer; mark as recently whispered. Prints a notice if no customer |
| Left + Shift | Same text: whisper if WhisperMats and customer; else if customer is in your group, group chat prefixed with their name; else whisper; else (no customer) group chat. Mark recently whispered |
| Left + Ctrl+Alt | Remove the enchant from the trade partner's work order, keep the name box unchanged, refresh trade buttons |
| Left + Ctrl | Remove from the focused customer's order; refresh trade buttons if they are the trade partner |
| Left + Alt | Add to the trade partner's order, keep the name box unchanged, refresh trade buttons |
| Left | Add to the focused customer's order; refresh trade buttons if they are the trade partner |

Trade partner = unit "NPC". "Refresh trade buttons" = if trade slot 7 (the will-not-be-traded slot, `GetTradeTargetItemInfo(7)`) holds an item, update the buttons, else reload the trade helper frame; then update its text.

**Dock / detach**
- Dragging the window shows a "<" button ("Snap to Main Window") that re-docks it.
- Resizing while docked re-docks on release.
- On show: if flagged hidden, hide itself and show ">" on the main window; else re-dock.

**Footer**
- Custom Request: opens a "cusreq" popup for the customer (or yourself if the box is empty). If one is already queued for that name, jumps to it instead of doing nothing.
- Add Expense: same behaviour with an "expense" popup.

---

## 16. Crafting mode (CM checkbox in the Enchants window)

Turning it on: copies the enchant filter text into a craft filter, hides enchant buttons (by putting a sentinel text in the hidden enchant filter), hides sort/filter controls, shows the craft controls and the list. Turning it off reverses and carries the filter text back. Never persists across sessions (forced off at load). Also requests item data for the profession's reagents (Enchanting's on exit).

```
+ Show|Hide (title)        [Profession v]  CM[x]
| [Craft] [qty] Filter:[___][Clear]
| [ N x Item name            (star) ]
```

- Professions (ordered list from data): Enchanting, Cooking, First Aid, Fishing, Alchemy, Blacksmithing, Engineering, Herbalism, Leatherworking, Mining, Skinning, Tailoring (skill line IDs 333, 185, 129, 356, 171, 164, 202, 182, 165, 186, 393, 197; order as defined in data). Names are localised from the skill line; names may not be loaded at first launch, so the dropdown is rebuilt once per second up to 10 times, and again whenever shown.
- Previous/next profession arrow buttons exist but are never shown.
- List: recipes whose spell name resolves; each row "amountCraftable x name", favourites (full star) first, then others (dim star). Clicking the star toggles the favourite. Font shrinks (down to 8) until the text fits 195 px (not on CJK clients). The selected recipe is highlighted; if none is selected the first listed becomes selected. Hover: spell tooltip.
- Title toggle: by default only recipes craftable with current mats (>= 1) are listed (title reads "Show"); clicking lists all (title reads "Hide").
- Quantity box: numeric, max 3 digits, default 1, clicking selects all; empty or <1 resets to 1; clamped to the craftable amount when something is craftable.

**Row clicks** (any click selects the recipe)

| Click | Effect |
|---|---|
| Right | quantity = max craftable |
| Right + Shift+Ctrl | +1 (up to max) |
| Right + Shift (no Alt) | send the recipe link to the customer |
| Right + Ctrl | -1 (min 1) |
| Right + Alt | quantity = 1 |
| Left + Shift+Ctrl | whisper customer: header line "item x N, mats required" plus a line with reagent links |
| Left + Shift | same two lines: whisper if WhisperMats; else group chat if customer is in group; else whisper; else group chat |

The item title is read from the first tooltip text line.

**Craft button** (tooltip: instructions + "currently set to craft Nx name")
1. Needs a selected, craftable recipe; quantity clamped to available; >= 1.
2. Enchanting: call `C_TradeSkillUI.CraftEnchant(id, 1)` (works without the window, one per click).
3. Otherwise the call must happen inside the click (hardware event): determine the profession skill line (from data; fallback `GetTradeSkillLineForRecipe`, mapped to parent line with `GetProfessionInfoBySkillLineID`); remember whether a profession window was open and which; never switch away from a linked or guild recipe view; `OpenTradeSkill(line)` if different; `CraftRecipe(id, qty)`; restore the previous profession, or close the window if it was not open and qty < 2 (closing would stop a batch).

---

## 17. Learned-recipe sync (which enchant buttons exist for this character)

Result of any sync: every enchant gets a per-character boolean = learned; buttons hidden/shown; settings checkboxes updated; chat line with count (silent for automatic).

- Manual "Sync Recipes" button (settings): if a Classic `CraftFrame` is visible, check it is Enchanting and match craft names against localised enchant names (`GetNumCrafts`, `GetCraftInfo`), else error "open the Enchanting window". On Forever (no CraftFrame): if `C_TradeSkillUI` currently holds your own Enchanting (skill line 333; not linked/guild; recipe list loaded; the frame need not be visible) use recipes with `learned`; else use `IsPlayerSpell` for every enchant spell ID (Forever only, needs no window); else print an error with the reason (another player's profession open, other profession open, list not loaded).
- Automatic (AutoSyncRecipes, per character): on `PLAYER_ENTERING_WORLD`, `LEARNED_SPELL_IN_SKILL_LINE`, `NEW_RECIPE_LEARNED` (each registered inside pcall), Forever only, silent. It overwrites manual ticks and the Ctrl+Shift+Alt hide. Turning the checkbox on syncs immediately. It was forced on once for every character (flag AutoSyncRecipesForcedOn).

---

## 18. Settings window

Strata FULLSCREEN, 800x490, resizable 800-1400 x 300-1200, movable. Title, tab bar (4 tabs of 160 px), scrollable page, bottom bar. The last tab is remembered during the session; returning from a sub-page restores the window at the sub-page's position. Each row: checkbox in front of wrapping text. Opening it refreshes the message boxes from saved values and closes all sub-pages.

Bottom bar: Close, Credits, Colors, Data Center, What's New, a "/pehelp" hint; on the Messages tab "Reset Msgs"; on Trades & Enchants "Sync Recipes".

### Tab "General"
- Working: Work While Closed; Always force newest popup to show; Use current target when creating a work order with an empty name; Move trade partner's work order to top.
- Windows and display: window scale presets + reset window sizes (elsewhere); Close main window on Escape (greyed with explanation under Gamepad UI, saved value kept); Enable tooltips; Disable right-click menu (enabling needs reload; disabling adds entries immediately); Hide minimap button; Own chat tab for addon messages (flashes, keeps history).
- Sounds: Enable sounds; button "set sounds" (sub-page).

### Tab "Invites"
- Channels to scan for customers, one checkbox each: Say and Yell, Current City, Trade, LFG, Local Defense, World, Services.
- Inviting: Max party size (numeric; empty or negative -> 1, over 40 -> 40; 0 allowed); whisper invites bypass max (still 40); delay before invite in ms (0-9999, stored as seconds); delay after invite before the follow-up message in ms (0-9999, stored as seconds); delay work order for manually invited players; trim server name when inviting (per character); popup Invite only whispers, never invites; raid icon dropdown None/Star/Circle/Diamond/Triangle/Moon/Square/Cross/Skull (0-8; a movable button appears when the group forms).
- Triggers, filters and whispers: buttons to Triggers and Filters, Whisper !Commands, Ignored Players; Disable whisper !commands; delay between invite whispers to the same player (checkbox + minutes dropdown 1,2,3,5,10,15,30); delay between auto invites to the same player (checkbox + same dropdown; chat triggers only, ends when they join; whispered invites and questions still invite); warn on whisper spam (more than 60 per 5 minutes).

### Tab "Messages"
- Help text listing placeholders: CUSTOMER, MAPPIN (map pin at your location), PROFLINK / PROFLINKALT (profession links), LOCATION (area name).
- Six single-line boxes (600 px), saved on every change: Auto Invite, Failed Invite, Full Group, Party Welcome, Trade Started, Tip Received. Plus "Tip Emote" (120 px; blank disables).
- Advertisements block: line, channels, cycle timeout, macro (elsewhere).
- How messages are sent: welcome by whisper; no welcome to manual invites; always whisper the thank-you; debounce thank-you (checkbox) + timer in seconds (1-300, default 7, applied on focus lost; repeated trades restart it); always whisper mats instead of party chat; materials as plain text instead of links (tooltip: saves about 40 hidden characters per link out of 255); enchants as plain text; plain text in lower case; one item per chat line; short money format (g/s/c) instead of words.
- "Reset Msgs" restores all six messages to defaults (not the emote).

### Tab "Trades & Enchants"
- Fully disable trade window buttons and panel (overrides the next one); show trade buttons even when WWC is on and the main window is closed.
- Enchant list: auto sync; "Tag high value enchants" (sub-page).
- A two-column list with a checkbox per enchant ("name (stats)", natural alphanumeric sort) to hide it from the addon (per character).

### Sub-pages
Sounds, Triggers and Filters, Whisper !Commands, Ignored Players, High Value Enchants, Colors: open where the settings window is (which hides), title becomes "Settings > page", their Close becomes "< Back to Settings"; going back restores the settings window at the same spot.

---

## 19. Credits window
400x400, strata TOOLTIP: author picture, author credit, a button that puts the Discord invite URL into the chat edit box for copying, a scroll list of supporter names, version, Close.

---

## 20. Colors page

800x615. Left: ten rows (swatch, name, description, R/G/B boxes 0-255). Right: live preview mock-up of a window, then presets.

- Slots: title bars, secondary bars, main background, bottom bars, enchant buttons, unavailable enchant buttons, borders, buttons, settings background, scroll bars/highlights.
- Swatch: left click opens the game colour picker (strata raised; new `SetupColorPickerAndShow` or legacy API; cancel restores), right click resets that slot.
- RGB boxes: only user typing applies; >255 clamps; Tab moves across boxes and rows; emptied boxes restore on focus loss.
- Transparency slider 0-100% (main window background opacity).
- Presets: Default (50%), Red, Green, Blue (50%), Purple (80%), Light (50%), Dark (75%), Blizzard, Royal, Emerald, Arcane, Slate (80%). Buttons painted in the preset's title colour with dark text on light bars.
- Custom button: right click saves current colours and opacity; left click applies them (message if none saved).
- Note "changed: reload to apply"; "Reload to apply" button calls `ReloadUI`. Closing hides the colour picker.

---

## 21. Sounds page
800x350. Three columns: Party Join, Potential Customer, New Trade; each an enable checkbox and a scrollable sound list; selecting a sound saves and previews it.

---

## 22. Whisper-spam and recently-whispered bookkeeping (as used here)
Recently whispered times are kept per name (cleared at login); a running whisper count warns above 60. Details elsewhere.

---

## 23. Popup window (queue of pending actions)

600x140, strata TOOLTIP, movable, top -200. Grows in height when the customer message is taller than 30 px (width fixed).

```
[map]                  title                          #index
     Player Name (speech bubble)  (specific enchant)
     their message
  "In: Zone"   [Button1] [Button2] [Button3]
 Close   Prev  Popups in Queue: N  Next         Clear Queue
```

- Empty state: "no pop up to display".
- Four types sharing one queue (queue table is cleared by "Clear Queue"):
  - invite: name (clickable: opens a whisper; icon and name light up on hover), message, buttons Invite / Cancel / Ignore.
  - cusreq: "custom request for X", free text box; Accept / Cancel.
  - expense: "add expense for X", Gold (4 digits), Silver (2), Copper (2); buttons Expense / Addition / Cancel.
  - delayedwo: "X, create work order?"; Create / Cancel.
- Map button (types with a player): runs /who for that player directly in the click (a hardware event is required) and shows their zone; stays with that popup.
- Prev/Next wrap around. Close only hides the window.
- Queue add, load and button actions are implemented elsewhere; adding a duplicate returns the existing index.

---

## 24. Triggers and Filters page

800 x dynamic height (base 604), width resizable to 1400.

Sections from top:
1. Help: comma separated, case-insensitive; filters override triggers; filters search the whole text, triggers the start of each word; use Ignored Players for people.
2. Three checkboxes: "filter requests likely from other cities" (also refreshes your current city), "filter requests for enchants I have not learned", "filter messages containing profession links" (link data beginning with "trade:").
3. Filtered Words (multi-line box); hover-help with examples of the syntax: plain substring, [word] for a whole word, * wildcard. (Also ^ and $ anchors, per the trigger help; full symbol help elsewhere.)
4. Generated Filters (read-only, visible only if a filter option is on; matches whole words; never saved into the user's list).
5. Checkboxes "trigger on requests for enchants I have learned" and "build specific triggers list for favourite enchants"; buttons "Enchant Specific Triggers" and "Question Triggers".
6. Trigger Words box.
7. Generated Triggers (read-only, visible if a trigger option is on; only phrases that cannot mean an unlearned enchant; checked after user triggers; user filters still win).
8. Inv Words box (hover-help: words in a whisper that cause an invite).
9. Test row: Player Name (max 12 chars), Test Message (255), "Test", "Breakdown".
10. Bottom: Close, "Reset Triggers and Filters" (restores the three default lists, no confirmation).

**Saving**: Filtered and Trigger boxes save on every change; Inv box saves on user typing only; all save again on Enter, Escape, Close and hide. Items are trimmed. An empty box is saved as a sentence saying the feature is disabled (so defaults are not re-seeded). On hide, words with unfinished special characters are reported in chat.

**Test**: runs the real filter check (player + message); if not filtered, walks the trigger list until one decides. Result shows: which trigger passed (marked inside the message), or for specific/generated triggers the matched word, the whisper that would be sent and the enchant that would be added; or the filter/ignore reason; or "no trigger". The window grows to fit the result. Breakdown opens a window listing every filter and trigger hit and the enchant named (elsewhere).

**Default lists**
- Triggers: ench, chanter.
- Invite words: inv, invite.
- Filters: the raid icon tags {rt1}-{rt8}, {star}, {circle}, {coin}, {diamond}, {triangle}, {moon}, {square}, {cross}, {skull}; wts, sell, service, needs, lfw, tips, [all], free, lfm, lfg, your mats, recipe, formula, every, work, sham, etc, item, [learn], [craft].
- Whisper commands: !help, !info, !addon (purposes in "Message templates"). !help also teaches that "!<enchant name>" returns that enchant's materials.

---

## 25. Slash commands (registered outside this range; listed for completeness)

`/pe` or `/proenchanters` (no argument: toggle windows) with: `reset`, `debugresult`, `msglogclear`, `cacheitems`, `gphreset`, `goldreset`, `devmode`, `minimap`, `cleartempignores`, `wwc`/`workwhileclosed`, `ai`/`autoinvite`, `pi`/`pauseinvites`/`pause`, `proflink`, `msgtest [text]`. Others: `/pehelp`, `/proenchantershelp`, `/pefontsize N`, `/pedebug N`, `/peclearhistory [yes]`, `/peignore name`, `/peafkmode [text]`, `/peaddonchannel`; `/peadvert` defined elsewhere. Full behaviour: see the part 2 spec.

---

## Settings

Account-wide = `ProEnchantersOptions`; per character = `ProEnchantersCharOptions`.

| Name | Scope | Type | Default | Meaning |
|---|---|---|---|---|
| WorkWhileClosed | char | bool | false | Act with window closed |
| AutoInvite | char | bool | false | Auto invite from triggers; forced off at login if WWC is also on (with notice) |
| PauseInvites | char | bool | false | Stop all addon invites |
| TrimServerName | char (seeded from account) | bool | false | Strip realm before inviting |
| AutoSyncRecipes | char | bool | true (forced once) | Sync enchant list to learned |
| AutoSyncRecipesForcedOn | char | bool | - | One-time flag |
| filters[key] | char and account | bool | true | Enchant enabled |
| UseChatTab | char | bool | (ChatTab file) | Own chat tab |
| EnchantingProfessionLink | char | string | nil | Remembered profession link |
| favorites[key] | account | bool | false | Favourite enchant |
| favoritecrafts[spellID] | account | bool/nil | nil | Favourite craft |
| SortBy | account | "Default"/"Slot View"/"Stat View" | Default | Grid order |
| FontSize | account | number | 12 | UI font size |
| MaxPartySize | account | number | 40 | Invite stop size |
| BypassMaxPartySize | account | bool | false | Whisper invites ignore max |
| DelayInviteTime | account | seconds | 0 | Before invite |
| DelayInviteMsgTime | account | seconds | 0 | Before follow-up message |
| RaidIcon | account | 0-8 | 0 | Self raid marker |
| DelayWorkOrder | account | bool | false | Ask before order for manual joiners |
| UseTargetForWorkOrder | account | bool | false | Use target if name empty |
| TradeTargetToTop | account | bool | false | Order sorting by last trade |
| EnchantsFrameHidden | account | bool | nil | Enchants window minimised |
| AcceptGoldPopups | account | bool | false | (used elsewhere) |
| CloseOnEscape | account | bool | true | Escape closes |
| EnableTooltips | account | bool | true | Tooltips |
| DisableContextMenu | account | bool | false | No unit menu entries |
| EnableSounds | account | bool | true | Master sound switch |
| EnablePartyJoinSound | account | bool | true | |
| EnablePotentialCustomerSound | account | bool | true | |
| EnableNewTradeSound | account | bool | false | |
| PartyJoinSound | account | sound name | orc "work" line | |
| PotentialCustomerSound | account | sound name | orc "need something" line | |
| NewTradeSound | account | sound name | orc "what you want" line | |
| AllChannels.{SayYell, LocalCity, TradeChannel, LFGChannel, LocalDefense} | account | bool | true | Scanned channels |
| AllChannels.{World, Services} | account | bool | unset (off) | Scanned channels |
| AlwaysShowTradeButtons | account | bool | true | |
| disabletradestuff | account | bool | false | |
| AlwaysNewestPopup | account | bool | false | Jump to newest popup |
| PopUpWhispersOnly | account | bool | false | Popup never invites |
| recentwhisperscheck | account | bool | true | Whisper cooldown |
| RecentWhispersMinutes | account | 1,2,3,5,10,15,30 | 3 | |
| InviteDelayCheck | account | bool | false | Invite cooldown |
| RecentInvitesMinutes | account | same choices | 3 | |
| whispercountwarn | account | bool | true | Spam warning |
| DisableWhisperCommands | account | bool | false | |
| WhisperWelcomeMsg | account | bool | false | |
| NoWelcomeManualInvites | account | bool | false | |
| AlwaysWhisperThanks | account | bool | false | |
| DebounceThankyous | account | bool | unset (off) | |
| DebounceSeconds | account | 1-300 | 7 | |
| WhisperMats | account | bool | false | |
| PlainMats / PlainEnchants / PlainLowercase | account | bool | off | |
| OneItemPerLine | account | bool | false | |
| SimplifyTips | account | bool | true | g/s/c format |
| AutoInviteMsg, FailInvMsg, FullInvMsg, WelcomeMsg, TradeMsg, TipMsg, TipEmote | account | string | see templates; emote "thank" | |
| triggerwords, filteredwords, invwords | account | list of strings | lists above | |
| whispertriggers | account | list of {command = reply} | 3 entries | |
| enchantTriggers | account | list of rows (enchant, message, ...) | empty | |
| ignoredplayers | account | table | empty | |
| UseGlobalIgnoreList / PermanentIgnores | account | bool | false | |
| ExpCityFilters | account | bool | true (see bugs) | |
| ExpUnlearnedFilters | account | bool | true | |
| ExpLearnedTriggers | account | bool | true | |
| ExpFavoriteTriggers | account | bool | false | |
| ExpProfessionLinkFilter | account | bool | unset (off) | |
| Colors | account | 10 RGB triples 0-1 + OpacityAmount 0-1 | "Default" preset, 0.5 | |
| CustomColors | account | {name, opacity %, colors 0-255} | nil | |
| UseAllMats, ExpenseCheckbox | account | bool | false | Trade panel checkboxes |
| CraftingMode, DevMode, DebugLevel | account | - | reset to off/off/0 at every login | |
| recentwhispers, whispercount | account | table | wiped at login | |
| IgnoredPlayersMoved | account | bool | - | One-time migration: capitalised filter words -> ignored players |
| GoldSessionDate, CurrentVersion, craftables | account | - | - | Session/date, update detection, per-profession recipe cache rebuilt each login |

## Saved data

SavedVariables: `ProEnchantersOptions`, `ProEnchantersLog`, `ProEnchantersSessionLog` (session gold), `ProEnchantersTradeHistory` (customer name -> list of text lines, may contain hyperlinks), `ProEnchantersWorkOrderFrames` (overwritten empty at load), `ProEnchantersDB` (AceDB, minimap), `ProEnchantersTables`, `ProEnchantersMsgLogHistory` (keys `orderedTimes`, `loggedPlayers`, `timesTables`). Per character: `ProEnchantersCharOptions`. Runtime only: popup queue `ProEnchantersPopupLog`, temp ignores and addon-invited list (cleared at login), message logs cleared at login.

Work order runtime entry (as used here): `Completed` flag, `Frame` with `customerName` and `frameID`, `TradeOrder`.

## Game API and events used in this part

- Events: `ADDON_LOADED`, `PLAYER_REGEN_ENABLED` (deferred target macro), `PLAYER_ENTERING_WORLD`, `LEARNED_SPELL_IN_SKILL_LINE`, `NEW_RECIPE_LEARNED`. Main handler registers (after load) the chat events SAY, YELL, CHANNEL, GUILD, PARTY, RAID, PARTY_LEADER, RAID_LEADER, SYSTEM, WHISPER, WHISPER_INFORM, plus TRADE_SHOW, TRADE_CLOSED, TRADE_REQUEST, TRADE_MONEY_CHANGED, TRADE_ACCEPT_UPDATE, TRADE_REQUEST_CANCEL, TRADE_UPDATE, TRADE_PLAYER_ITEM_CHANGED, TRADE_TARGET_ITEM_CHANGED, UI_INFO_MESSAGE, UI_ERROR_MESSAGE, CHAT_MSG_LOOT, ITEM_DATA_LOAD_RESULT, GET_ITEM_INFO_RECEIVED.
- Group: `C_PartyInfo.InviteUnit`, `C_PartyInfo.ConfirmConvertToRaid`, `IsInGroup`, `IsInRaid`, `GetNumGroupMembers`, `UnitIsGroupLeader`, `UnitIsGroupAssistant`, `UnitExists`, `UnitIsUnit`.
- Spells/professions: `C_Spell.GetSpellName`, `Spell:CreateFromSpellID():ContinueOnSpellLoad`, `IsPlayerSpell`, `C_TradeSkillUI` (GetBaseProfessionInfo, GetAllRecipeIDs, GetRecipeInfo, IsTradeSkillLinked, IsTradeSkillGuild, CraftEnchant, CraftRecipe, OpenTradeSkill, CloseTradeSkill, GetTradeSkillLineForRecipe, GetProfessionInfoBySkillLineID), legacy `CraftFrame`, `GetNumCrafts`, `GetCraftInfo`.
- UI/other: `GetUnitName`, `UnitName`, `GetTradeTargetItemInfo(7)`, `GetMoneyString`, `InCombatLockdown`, `UISpecialFrames`, `ColorPickerFrame`, `Menu.ModifyMenu`, `Settings.*`, `ReloadUI`, `PlaySound`, `PlaySoundFile`, `hooksecurefunc`, `issecretvalue`, `C_Timer.After`.
- Libraries: LibSharedMedia-3.0, LibUIDropDownMenu-4.0 (avoids dropdown taint), AceAddon-3.0, AceDB-3.0, LibDataBroker-1.1, LibDBIcon-1.0.

**Workarounds to keep**: protected raid marking (click button), secure target button with combat deferral, Gamepad UI restrictions (no menu entries, no Escape list, no closing Blizzard panels), secret-value checks on menu names, surname field in menu context, `SetSpellByID` fallback, pcall around event registration and CVar reads, /who only from a click, CraftRecipe only from a click, delayed font/skill-name retries, leader-status retry, long read-only texts split into pieces (the client truncates around 30000 characters; pieces of 12000).

## Message templates (purpose and placeholders)

| Template | When | Placeholders |
|---|---|---|
| Auto Invite | Whisper sent with a chat-trigger invite: says you are an enchanter, asks what they need, announces an invite | CUSTOMER, MAPPIN, LOCATION, PROFLINK(ALT) |
| Failed Invite | Invite could not happen: shorter version without the invite announcement | same |
| Full Group | Group at limit: apologises, will invite later | CUSTOMER |
| Party Welcome | Customer joined: greets, invites them to open trade | CUSTOMER |
| Trade Started | Trade opened: announces trading with them | CUSTOMER |
| Tip Received | After a tip: thanks them for the amount | CUSTOMER, MONEY |
| Tip emote | Emote performed on tip (default a thank emote); blank disables | - |
| Mats list | Manual: enchant name + stats + required reagents (with counts/links); prefixed with "Name:" in group chat | - |
| Craft mats | Manual: "item x quantity, mats required" then a reagent line | - |
| !help / !info / !addon | Automatic replies to whispered commands: how to use commands; why you use the addon; where to get it | - |

Placeholders are expanded by the send queue. Chat line limit is 255 characters.

## Edge cases guarded, and bugs/oddities seen (do not replicate)

Guarded: never invite yourself; record invite before sending; welcome/order works for multiple simultaneous joins and late leader flag; no menu entries without a usable name; combat lockdown on the target macro; Escape list and settings under Gamepad UI; hidden enchants leaving orphan stars; client-missing spells removed; duplicate popups jump to the existing one; settings open/close state derived from visibility; crafting never hijacks linked/guild profession views; scale/size reset restores a minimised window first.

Bugs/oddities:
1. `ProEnchantersTables` is always reset to empty at load (the fallback expression never applies).
2. The "Delay work order" checkbox reads a differently-capitalised key, so it shows unticked even when on.
3. World and Services channel defaults are never applied (the condition tests the wrong table).
4. Experimental filters default ON although comments and intent say off.
5. A saved Failed Invite message is loaded into a misspelled variable at login.
6. With DelayInviteTime the party size is stale; several pending invites can exceed the maximum.
7. MaxPartySize: an empty box saves 1.
8. Finish All Work Orders and Reset Triggers have no confirmation; Finish All assumes a history list exists for every customer.
9. Enchant buttons act on mouse-up even if the pointer left the button.
10. Manual enchant hides are undone by automatic sync.
11. Dropdown item order comes from unordered table iteration.
12. Test player name box allows only 12 characters (Forever full names are longer).
13. Close/hide of the Triggers page can store empty entries from stray commas.
14. `/pe ai` (outside range) does not update the runtime auto-invite variable as the other toggles do.

---

## Feature list

1. Minimap button with modifier-click toggles and live tooltip
2. Addon compartment button
3. Voice-line sound pack, master sound switch, invite ping
4. Theme fonts with CJK fallback and font size setting
5. Full-name handling and whisper opening for Forever
6. Invite engine (limit, delay, raid conversion, group-full message)
7. Join handling with leader retry
8. Welcome message
9. Automatic / delayed work order on join, customer box autofill
10. Self raid icon on group formation
11. Unit right-click menu entries
12. Gamepad UI safety mode
13. Blizzard AddOns settings page
14. Window position/size reset
15. Main window shell, resize, minimise, Escape close, window scale
16. WWC / Auto Invite / Pause Invites toggles
17. Customer name box and Create
18. Secure Target / Ping button
19. Msg Logs button
20. Work-order toolbar and scroll list
21. Settings open/close button
22. Finish All Work Orders
23. Gold Traded display, pinned gold-per-hour, gold log
24. Popup Window button
25. Title Shift-click advertise
26. Docked/detachable Enchants window with snap, hide and restore
27. Multi-column enchant grid
28. Sort modes
29. Live enchant filter
30. Favourite enchants
31. Enchant icons: slot, high-value coin, BoP cast count
32. Spell tooltip on enchant icon
33. Add/remove enchant for focused customer
34. Quick add/remove for trade partner with trade panel refresh
35. Send mats list (party/whisper logic, forced whisper)
36. Send enchant link
37. Per-character enchant hiding
38. Modifier-aware tooltips across the UI
39. Custom request
40. Manual expense
41. Crafting mode with profession dropdown
42. Craft list with craftable counts, filter, favourites, show all
43. Quantity controls
44. Craft button (keeps and restores profession window)
45. Send craft mats / recipe link
46. Manual recipe sync
47. Automatic recipe sync
48. Tabbed resizable settings window with sub-pages
49. Channel selection
50. Invite limits and delays settings
51. Whisper and invite cooldown settings, spam warning
52. Editable automatic messages and reset
53. Chat format options (plain, lowercase, per line, short money, debounce)
54. Trade window options
55. Credits window
56. Colors editor with preview, presets, custom preset
57. Sounds page
58. Popup queue window (invite, custom request, expense, delayed order, /who zone)
59. Triggers, filters and invite words editor
60. Experimental/generated filters and triggers
61. Trigger test and breakdown
62. Default lists and reset

## Functions defined elsewhere that this range calls

PEPrint, PEApplyRaidIcon, PEQueueChatMessage, PESendChatMessage, PEExpandMessageVariables, PEAddonInviteKey, CapFirstLetter, AddToAddonInvited, RemoveFromAddonInvited, PEWasAddonInvited, ClearAllAddonInvited, PEClearAutoInviteDelay, PEMatchEnchantTrigger, PENoteCustomerRequest, PEInviteMessageFor, CheckRecentlyWhispered, AddWhisperCount, GetWhisperCount, WarnWhisperCounter, PEMarkRecentlyWhispered, PELogMsg, AddToTempIgnored, ClearTempIgnored, ClearAllTempIgnored, CheckIfTempIgnored, PEIgnoresArePermanent, PEIgnoreKey, PEIgnoreListWord, GroupLeaderCheck, PECheckIfMsgShouldLog, CreateCusWorkOrder, OnCreateWorkorderButtonClick, UpdateTradeHistory, AddTradeLine, PEAddToPopUpQueue, PEPopUpLoad, PEPopupButtonHandler, PEPopupGetLocation, PEPopupShowHandler, PEGetSessionGoldLogs, ResetGoldTraded, PEResetGoldTracking, PEScrollToWorkOrder, PELayoutWorkOrders, UpdateScrollChildHeight, PECreateWorkOrderBar, PEOpenWorkOrderInfo, PESetResizeLimits, PEScaleWindow, PEMakeResizable, PEApplyUIScale, PECreateScaleSetting, PERestoreEnchantsFrame, PEEnchantColumns, PERefreshBoPState, PEAddBoPCount, PEApplyEnchantSlotIcon, PEAddHighValueIcon, PEAddHighValueTooltipLine, PEOnEnchantUnfavorited, PEAdvertFavoritesChanged, PEAdvertCycle, PECreateAdvertSettings, PESendEnchantLink, PESendCraftLink, ProEnchants_GetReagentList, GetEnchantName, CheckIfPartyMember, AddRequestedEnchant, RemoveRequestedEnchant, ProEnchantersUpdateTradeWindowButtons, ProEnchantersLoadTradeWindowFrame, ProEnchantersUpdateTradeWindowText, PETestCastable, PECreateItemLocalizations, PEReplaceItemNamesWithLinks, PEItemCache, PETestItemCacheTimed, PEGetSkillName, PEGetSpellName, PECreateLocaleProfessionsTable, PECreateLocalesAllEnchants, UpdateCheckboxesBasedOnFilters, IsCurrentTradeSkillEnchanting, PEChatTabSetEnabled, PECreateTradeTargetToTopSetting, PEDelayChoiceTexts, PEDelayMinutes, PESetDelayMinutes, PEThanksDebounceSeconds, PERaidIconOptionChanged, PEOpenDataCenterFromSettings, PEToggleWhatsNew, PEWhatsNewSetup, PEafkMode, PERemoveCustomerShoppingList, PEClearPlayerMsgLogs, PEUpdateMsgLog, PEClearMsgLogs, PEfilterCheck, PEMsgCheck, PEGetTriggerWordList, PEFillEnchantTriggerMessage, PEUpdateExperimentalText, PEUpdateCurrentCity, PEWarnBadWords, PEAddWordSymbolsHelp, PEOpenEnchantTriggers, PEOpenQuestionTriggers, PECreateQuestionTriggersFrame, PEUpdateWordLists1501, PEMoveNamesFromFilters, ShowOpenWorkOrders, plus the other window constructors (trade, ignored players, high value, breakdown, enchant triggers, whisper triggers, import, gold, gold per hour, message log and its context menu).

## Not understood / not confirmed

- `PETestCastable` return values: assumed (item name, number craftable).
- Whether `CraftEnchant` / `CraftRecipe` / `ConfirmConvertToRaid` behave as intended on the live Forever client was not tested; the source itself comments the raid conversion call with doubt.
- Whether "DelayInviteMsgTime" is honoured: it is only stored in this range.
- The `UseAllMats`, `ExpenseCheckbox`, `AcceptGoldPopups`, `ProEnchantersLog` behaviours are used outside this range.
- Raid icon click-button details and the movable button live in the helper file.
- The Import window is built and closed from here but no button in this range opens it.
- Full wildcard/anchor syntax of filters and triggers is implemented elsewhere; only the help tooltips were seen.
