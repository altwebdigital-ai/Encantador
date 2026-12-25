# Behaviour spec, part 2 (main file, lines 8615-17714)

Clean-room behaviour description of the second half of the main file of an installed enchanting-service addon (client interface 16001/16002, "Forever"; a modern-engine client with classic content). The range starts inside the Triggers and Filters window builder, so that window is covered from its beginning. Function names are listed only as factual references to behaviour defined elsewhere.

General look shared by all addon windows: flat dark panels, 1 px border, 25 px title bar with centred title, bottom bar (about 24 px), flat text buttons whose text turns yellow on hover, scroll bars with stripped or flat-coloured textures. Every window is draggable with the left button unless noted. Settings-type windows use the FULLSCREEN strata. Most are resizable from the bottom-right corner through a shared helper (min/max sizes given per window) with the size remembered under a per-window key.

---

## A. Settings windows

### 1. Triggers and Filters window

**Sees/does.** Title "Triggers and Filters". 800x604 (width resizable 800-1400, height fixed by the resize helper but recalculated by the layout: base 528, +128 when any generated-filter option is on, +76 when any generated-trigger option is on, taller if the Test result needs room). Key `Triggers`.

```
[title]
 (intro text: words are comma separated; triggers = invite, filters = ignore; filters win;
  filters search the whole text, triggers match at word starts; to ignore a player use Ignored Players)
        [x] Filter requests likely from other cities
        [x] Filter requests for enchants I have not learned
        [x] Filter profession links
 Filtered Words:  [multiline box 610x80, scroll]        ("hover me" hint under the label)
 Generated Filters: [read-only 610x55, scroll]          (only when a filter option is on)
                        [Enchant Specific Triggers] [Question Triggers]
        [x] Build specific triggers list for favourite enchants
        [x] Trigger on requests for enchants I have learned
 Trigger Words:   [multiline box 610x60]
 Generated Triggers: [read-only 610x55]                 (only when a trigger option is on)
 Inv Words:       [multiline box 610x40]
 Test: [Player Name 130] [Test Message 370] [Test] [Breakdown]
       (result text, grows downward)
 [Close]                thanks line              [Reset Triggers and Filters?]
```

**Controls and rules.**
- Checkboxes write `ExpCityFilters`, `ExpUnlearnedFilters`, `ExpProfessionLinkFilter`, `ExpFavoriteTriggers`, `ExpLearnedTriggers`, then rebuild the generated boxes (ticking the city one also re-reads the current city; ticking favourites also refreshes an open Enchant Specific Triggers window).
- Header labels "Filtered Words", "Trigger Words", "Inv Words", "Generated Filters", "Generated Triggers" have hover tooltips with syntax examples:
  - filter/trigger word syntax: plain word (substring), `[word]` (whole word only, punctuation around it is fine), `^` / `$` anchors (message start/end), `*` wildcard; a shared helper adds the symbol help to the tooltip.
  - invite words: examples like `inv`, `invite`, `!inv`, or any custom word; the word must start a word in the whisper.
  - generated filters are never saved into the user's list; they match whole words; the profession-link filter matches the hidden `trade:` link code.
  - generated triggers are only phrases that cannot also mean an unlearned enchant; checked after the user's own words; the user's filters still win.
- **Filtered Words / Trigger Words boxes**: saved on every text change (split on commas, trimmed, empties dropped), also on Enter/Escape (which release focus). An empty box is stored as a single long sentinel "word" saying the feature is disabled and to remove the sentence and add a word to re-enable.
- **Inv Words box**: same rules and sentinel, but saved only on changes typed by the player (not programmatic SetText) and on Enter/Escape.
- **Generated Filters box** content: an orange "Profession links:" line with `trade:` when that option is on; city line ("waiting until you are in a major city", or "you are in X, filtering Y, Z:" followed by the words); "Not learned (N enchants / M craftables):" followed by the words, or a note that every enchant is known.
- **Generated Triggers box** content depends on the two trigger options: favourites on + learned on = "see Enchant Specific Triggers for favourites", then other learned enchants' phrases (favourites skipped); favourites on only = a note with the favourite count; learned only = list with covered count, or "no enchants known yet"; both off = empty.
- **Test** (button): reads the player name (default "Player", max 12 letters, realm suffix removed) and message (max 255, prefilled with a sample request). Runs the filter check; if nothing filters it, runs every trigger in the combined trigger list until one breaks the loop. Result text: passed on an ordinary trigger (the trigger is marked with a green `*` inside the lower-cased message); passed on a specific/generated trigger (names the word; for a specific trigger also shows the whisper that would be sent and which enchant goes on the work order); sender is filtered/ignored; a filter word hit; "no successful triggers found"; otherwise the raw detail. With debug level below 1, an "inside a word" match is printed to chat.
- **Breakdown**: opens window 2 with the same player and message.
- **Question Triggers** / **Enchant Specific Triggers**: open sub-pages in the same screen position.
- **Reset Triggers and Filters?**: restores the three word lists to factory lists immediately (no confirmation) and refreshes the boxes.
- **Close**: saves all three lists, hides, shows the main settings window.
- **OnShow** re-reads checkboxes, generated text and all three boxes. **OnHide** saves all three lists and prints a warning for trigger/filter words with an unfinished special character (those are skipped when matching).

**Edge cases.** Long read-only text is split into several font strings of at most 12000 characters, cut after ", " or a newline (the client truncates a single string near 30000 characters, which used to hide the end of long lists). Parent height = sum of pieces; re-fitted on width change. The window grows downward for a long test result so it never overlaps.

### 2. Message Breakdown window

800x600, not resizable, opened from Triggers and Filters in its place; title is a breadcrumb.
- Player Name box (max 40), Test Message box (max 255), Test button; Enter in either box re-runs; Escape releases focus.
- Result line (orange label).
- Two half-width boxes (170 high): "Filters (every one that says no)", "Triggers (every one that hits)"; one full-width box (220 high): "Enchant in the message". Each scrolls, reset to top on refresh.
- "< Back to Triggers and Filters" returns at the same position.
- Data comes from one function returning `result`, `filters[]`, `triggers[]`, `enchant[]`.

### 3. High Value Enchants window

800x360, opened from settings (Trades and Enchants > Tag high value enchants). Text explains: tag enchants worth charging more for; tagged ones get a gold coin on buttons in the Enchants window and trade window and a tooltip line; list is shared by all characters.
- "Add enchant:" box with live suggestion dropdown searching **all** enchants (learned or not). Picking adds and clears; Enter adds the first match (only if box is not empty); Escape closes the list; on focus loss the list hides after 0.2 s unless the mouse is over it.
- Scroll list: coin icon, name plus grey stats, `x` button (tooltip "Remove"); 22 px rows; empty-state text.
- Close returns to main settings. Hiding the window hides the dropdown.

### 4. Ignored Players window

800x360, resizable to 1400x1000 (`IgnoredPlayers`).
- Text: comma-separated names; these players are never treated as potential customers and cannot get an invite by whispering an invite word; case-insensitive; temporary ignores also appear here until next login.
- Multiline box, saves as typed, on Enter/Escape and on hide.
- Checkbox "Use Global Ignore List" (`UseGlobalIgnoreList`): also ignore that other addon's list.
- Checkbox "Make temp ignores permanent" (`PermanentIgnores`): right-click menu, popup Ignore button and `/peignore` add here for good.
- Read-only line under them: "not installed"; or count with hint to tick the box; or the names (as many as fit in about 330 characters) plus "+N more".
- Close returns to main settings.

### 5. Enchant suggestion dropdown (shared)

300 px wide, up to 8 rows of 18 px, TOOLTIP strata, placed under the edit box that asked. Lists learned enchants (or all, if the box is flagged) containing the typed text. Hover highlight; click fills the box with the enchant name, releases focus and runs the box's pick callback. Hidden when there are no matches.

### 6. Enchant Specific Triggers window

800x430, resizable (min 800x330, max 1400x1200, `EnchantTriggers`). Sub-page of Triggers and Filters with a Back button.
- Purpose: one line per enchant = learned enchant + custom whisper + comma-separated trigger words. Checked before ordinary trigger words; the enchant is added to the customer's work order when it opens (right-click in the trade window removes it).
- Columns: Enchant (220), Message (290), Trigger Words (160). Top row is "new line" (message prefilled with a default template) plus **Add**. Saved lines below in a scroll area, each with **X**.
- Enchant boxes turn green when they name a learned enchant, red for anything else, white when empty; they open the dropdown on focus and typing.
- Enter in any box of a saved line saves it; Tab cycles the three boxes; losing focus saves silently. Emptying both enchant and trigger words then Enter removes the line. An invalid enchant typed in a saved line reverts to the saved value after focus loss.
- Validation (messages printed in yellow): must be a real enchant; must be learned on this character; only one line per enchant. New line also requires at least one trigger word. Blank message becomes the default.
- After a change: warns if the message, filled with a long sample name, would exceed 255 characters (measured after plain-link conversion); warns again about bad words.
- Placeholders: `CUSTOMER` (their name), `ENCHANT` (clickable enchant link).
- When "favourite triggers" is on, a read-only section lists auto-generated lines for favourite enchants (words, or a note that no unambiguous word exists, or that your own line is used), or a hint to right-click enchants in the Enchants window to favourite them.
- Reset of the new-line fields on each show. Suggestion list closes on hide; a slow click on it still counts (close is re-deferred while the mouse is over it).

### 7. Whisper Trigger Commands (!commands) window

800x350, resizable (min 800x250, max 1400x1200, `WhisperCommands`); opened from main settings.
- Instructions block with a "Hide/Show Instructions" toggle: commands must start with `!`; both fields required; responses under ~255 characters (counter to the right of each); `[itemID]` inside a response becomes an item link (stated max 5); Enter saves; to delete, empty both fields and press Enter; customers can also whisper `!enchant name` for materials (exact name).
- New-command row: command box (100 wide) and response box (550, grows with window). Enter in either adds it; silently nothing if a field is empty; "Duplicate found" for an existing command; "must start with !" otherwise. Tab moves between the two.
- "Existing Commands": one row per command with command box, response box and a length counter (grey, red from 256). Enter saves the row; clearing both deletes it and compacts the list; clearing only one rebuilds (reverts).
- **Reset commands?** restores factory commands (no confirmation). **Import/Export** opens window 8. **Close** returns to settings. Rows are rebuilt on every show.

### 8. Commands Import/Export window

800x700, fixed size.
- One large multiline box holding all commands, one per line as `!command,response`.
- **Import/Export** button: replaces the whole command list with the parsed lines (split at the first comma; lines without both parts are dropped; a leading `!` is not enforced); confirmation print. "Export" is simply copying the text.
- On show: red backup warning printed and text regenerated. Collapsible longer instructions (format, overwrite warning, Ctrl+A/C/V, a community Discord link for premade lists).
- Close returns to window 7.

---

## B. Gold, money and logs

### 9. Gold Log window

500x600, resizable (min 500x300, max 1400x1200, `GoldLog`). Read-only (mouse and keyboard disabled) multiline text. Intro: gold traded to you while the addon window is open, approximate.
- Three-state button cycling **Load Top 100** -> **Load All** -> **Load Session**.
- **Reset Session**: sets `GoldSessionDate` to the current session date, empties the session log, zeroes the session gold total, reloads the view, prints confirmation. No confirmation prompt.
- **Close**. Every show/hide returns to the session view.
- Text content is produced by functions defined elsewhere.

### 10. Gold-per-hour mini window

Small movable frame (initial 280x88, TOOLTIP strata) with read-only text that auto-sizes to the widest line and line count (extra room so the Reset button does not cover the last line).
- Refreshes every 1 s via OnUpdate while shown, and immediately on show.
- **Reset** (bottom right): first click turns into red "Confirm" for 3 s; second click within that time resets the gold-per-hour session (separate from the Gold Log session; never resets by itself) and prints.
- Text content and the open command (`/pegph`) are defined elsewhere.

### 11. Customer Chat Log window

450x350, resizable (min 450x250, max 1400x1200, `MessageLog`). Read-only, mouse-enabled text with custom hyperlinks `addon:ProEnchanters:<type>:<info>:<name>`.
- Left-click a name link: opens a whisper to that player. Right-click: context menu (feature 12).
- **Cleanse Logs** (tooltip if tooltips on): clears logs of every logged player who has no open work order, then redraws the current view.
- **Refresh**: redraws using the name in the main window's customer box.
- **Close**.

### 12. Chat-log context menu

110x115 dark popup at the cursor (offset -20,+20, scaled to its effective scale). A full-screen invisible click catcher closes it on any click. Title is the customer's name in cyan. Entries:
- Whisper Inv Msg: sends that customer's invite message (specific-trigger message or default) and marks it sent; if the message is blank, just opens a whisper.
- Invite: invites through the addon's invite routine.
- Create Work Order: creates/focuses the order, fills the name box, shows main and Enchants windows.
- Temp Ignore / Ignore (label depends on `PermanentIgnores`): toggles the player on the ignore list, prints added/removed.

### 13. What gets logged into the chat log (background)
- Say/yell lines (from the channel handler) when a "should log" test passes for that author (type say/yell).
- Party and raid lines, under the sender; your own group line is instead filed under the customers in the group.
- Every incoming whisper.
- Every outgoing whisper (yours or the addon's), filed under the recipient.
- On load, logs are cleared/pruned and redrawn; closing a work order clears that customer's logs.

---

## C. Work orders

### 14. Creating a work order

**Triggers:** Create Workorder button, trade window opening, clicking a name in the trade panel with no history, chat-log context menu, right-click menus and invite/join flows (elsewhere).

**Rules:** name is lower-cased; empty name prints an "invalid customer" error. If an open (not completed) order exists for that name (and no bypass flag), it is reused: pending specific-trigger enchant is applied, the list scrolls to it, history is redrawn. Otherwise a new card is appended with id = count of all orders (open and closed) + 1; the "invited from message: ..." first history line is added if the player was auto-invited from a chat message (square brackets stripped, then the pending entry removed); the customer's history table is created; pending specific-trigger enchant applied; layout recomputed; if the customer name box is empty it receives the capitalised name; list scrolls to it when the main window is visible.

**Card (410x160, laid out by an external routine, width follows the window):**
```
 [name - Work Order#N]              [Minimize] [Req Mats] [X]
 +-- scrollable read-only history with clickable lines -------+
```

### 15. Work-order title button
Left-click: put the (capitalised) name in the customer box (focus this order). Right-click: build an Auctionator shopping list for this customer. Tooltip when tooltips on.

### 16. Req Mats button
Tooltip changes live as Shift/Alt/Ctrl are pressed.
- **Click:** announce the summed materials for all requested enchants (nothing if none).
- **Shift+click:** announce the list of requested enchants (short form).
- **Ctrl+click:** remove all requested enchants from the open order; if the focused customer is the current trade partner, rebuild the trade panel buttons and text.
- **Routing, in order:** if "one item per line" is on, use the line-per-item sender (mats mode can send two titled sections: requested enchants then mats); else if `WhisperMats` and a name: whisper; else if the customer is in your group: RAID/PARTY with their name first; else whisper; else party/raid.
- Long lists arrive pre-split into chunks; chunk 2+ is prefixed with a "continued" marker.

### 17. Work-order history box
Read-only multiline text; focusing it sets the customer box to this customer. Hover shows a tooltip that updates with modifiers. Hyperlinks:
- **Ctrl+click:** remove that custom request line, or remove that requested enchant (and, if this customer is the current trade partner, refresh the trade panel buttons and text).
- **Shift+click:** send the custom request text, or "<enchant name and stats> Mats Required: <reagents>", using the same routing order as Req Mats (whisper if `WhisperMats`, else group chat with name, else whisper, else group).

### 18. Minimize / close
- **Minimize** toggles the card collapsed; expanding it also focuses the customer.
- **X** closes the order: resets minimized state, hides it, appends an "end of work order #N" line to history, marks it completed, removes the customer's shopping list, forgets the pending invite message, clears their chat logs, re-lays out the list, and clears the customer box if it held this customer.
- **Ctrl+X** also adds the customer to the ignore list.

### 19. Create Workorder button logic
If the box is empty, `UseTargetForWorkOrder` is on and the target is a player, use the target's full name (skipping "secret" values via `issecretvalue`), write it into the box. Create the order; if the name is non-empty and the main window is visible, expand and scroll to it.

### 20. Session cleanup of work orders
At load, every order left open from the previous session is marked completed, its shopping list removed, and two "closed on session end" lines are added to history.

---

## D. Trade window

### 21. Trade side panel

Two frames attached to the Blizzard trade window, DIALOG strata, scaled to the trade window's own scale (not the addon's window-scale setting), parented to UIParent:
```
 [TradeFrame][ enchant buttons column, 180 wide, same height ]
 [ lower panel: trade-window wide x 180 ]
   [Min] <customer name>            Expense? [x]  Use all mats? [x]
   [scrolling read-only text: requested enchants / mats]
                                          Expense: [70px box]
   [ Announce current missing mats ]
 (essence Convert buttons hang below the right column)
```
- **Min/Max:** collapses the lower panel to its 20 px header.
- **Customer name button:** creates history/order if missing, refreshes buttons, focuses the customer.
- **Announce current missing mats:** refresh, then send the missing materials for this customer.
- **Use all mats?** (`UseAllMats`): recompute text and buttons (counting your own bags).
- **Expense?** (`ExpenseCheckbox`): shows/hides the Expense box; box cleared each time it is shown; its text is passed to the trade-completion record.
- Tooltips on both checkboxes.
- The panel is rebuilt/re-bound for each customer; old contents removed first.

**When shown:** on TRADE_SHOW, unless `disabletradestuff` is on or the player is in combat, if the main window is visible, or "work while closed" is on, or `AlwaysShowTradeButtons` is on. Hidden on TRADE_CLOSED.

### 22. Enchant buttons in the trade panel
- One button (145x45) per enchant, created once, sorted naturally by key; text = name split at the dash onto lines plus stats without brackets and plus signs.
- Each is in a state: **ready** (normal colour), **missing from customer** (inactive colour plus speaker icon in the corner), or **missing from your bags** (inactive colour, no icon). The state and position are decided by external routines.
- Extras: gold coin if high value; bottom-left count of how many casts your Bind-on-Pickup materials allow.
- Visibility: requested enchants at the bottom, a search box, then the others above (layout routine elsewhere; filtered by the item slot placed in slot 7).
- **Left-click when ready:** cast the enchant with `C_TradeSkillUI.CraftEnchant(spellID, 1)` and immediately click `TradeRecipientItem7ItemButton` (applies it to the customer's item). Needs the hardware click.
- **Left-click (release) when not ready:** if bags: print what is missing from your bags; else announce this enchant's missing materials to the customer.
- **Right-click (release):** toggle the enchant on/off the customer's work order (button moves between groups).
- **Tooltip:** enchant details plus state-dependent variant; adds a right-click hint ("add to" / "remove from this customer's order") when applicable.

### 23. Trade panel search box
132x18, max 30 letters, placeholder "Search enchants...". Every change re-lays out buttons to those whose name or stats contain the text (lower-case). Enter releases focus; Escape clears. Cleared when the panel hides. Tooltip.

### 24. Essence conversion (secure buttons)
- One 145x30 button per convertible item name (list defined elsewhere), stacked below the right column (first at -10, step 35). Uses `SecureActionButtonTemplate` with attribute `type = item`, `item = <name>`; registers LeftButtonUp and LeftButtonDown; label "Convert / name"; tooltip "Convert essence".
- PostClick on button-down: hide the button, print which was pressed, read the current bag count of that item, then after 1.2 s run the conversion bookkeeping (passing the earlier count so it can tell whether the conversion really happened) and refresh the panel.

### 25. Trade session handling (events)
- **TRADE_SHOW:** show panel (rules above); start a new trade session (forgets the last one, reads the partner into a global). Then, when "work while closed" is on, or the main window is visible: play the new-trade sound if enabled; create/reuse the work order; fill the empty customer box; send `TradeMsg` to PARTY/RAID (nothing if it is an empty string; a built-in fallback if unset). Regardless of those conditions: create/reuse the work order, fill the box, move the partner's order to the top (setting handled elsewhere), build the panel buttons (two paths depending on whether slot 7 already has an item) and the text.
- **TRADE_REQUEST:** no behaviour. **TRADE_UPDATE:** registered, no behaviour.
- **TRADE_MONEY_CHANGED:** re-capture partner; if a snapshot is still allowed, record your money and theirs (`GetPlayerTradeMoney`, `GetTargetTradeMoney`).
- **TRADE_PLAYER_ITEM_CHANGED / TRADE_TARGET_ITEM_CHANGED:** record all 7 slots for both sides (link, quantity). Slots 1-6 are always recorded; slot 7 (will-not-be-traded) only when it carries an enchant (your side: 5th return of `GetTradePlayerItemInfo`; theirs: 6th return of `GetTradeTargetItemInfo`). Refresh buttons: immediately, or 0.3 s later when slot 7 changed (item data not ready yet) and only if the trade window is still open. Update text.
- **TRADE_ACCEPT_UPDATE:** capture partner, record items and money, refresh. Once both accept, the record is locked. If later neither side is accepted and then one accepts again (trade did not go through, window still open), the lock is released.
- **Snapshot guard:** once both accepted or the window closed, readings go to a scratch copy and the recorded trade is restored, so the emptying window cannot erase the record.
- **TRADE_REQUEST_CANCEL:** discard trade data, mark trade not open.
- **UI_INFO_MESSAGE / UI_ERROR_MESSAGE:** compare the message with `ERR_TRADE_BAG_FULL`, `ERR_TRADE_TARGET_BAG_FULL`, `ERR_TRADE_CANCELLED`, `ERR_TRADE_TARGET_MAX_LIMIT_CATEGORY_COUNT_EXCEEDED_IS`: reset data (cancel also marks closed; full-bag errors re-capture the partner because the window stays open). On `ERR_TRADE_COMPLETE`: finalise the trade (history, gold, tips, enchant completion, thanks) with the Expense box text.
- **TRADE_CLOSED:** mark closed, clear panel contents and hide, but keep the recorded data because "trade complete" can arrive afterwards.
- **GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT:** debug printing only (level 67).

---

## E. Chat monitoring and automation

All chat and loot handling is skipped inside instances.

### 26. Invite confirmation -> invite whisper (CHAT_MSG_SYSTEM)
When the system says you invited someone (localised strings, default English): take the name, get the invite message (per-enchant specific message or `AutoInviteMsg`). Only when "work while closed" is on or the main window is visible. If blank, just print "Inviting X". Otherwise, after `DelayInviteMsgTime` seconds (0 = now):
1. skip if this player was whispered recently;
2. stamp `recentwhispers[name] = GetTime()`, increment whisper counter; warn if over 60;
3. send only if the invite was made by the addon with type "invitemessage" and is still fresh; mark it "msgsent".

### 27. Join detection (CHAT_MSG_SYSTEM)
"X joins the party/raid" (Korean, Taiwanese, Chinese have no space between name and phrase) -> external routine handles welcome message, sound, work order, raid icon.

### 28. Invite failed, already grouped (CHAT_MSG_SYSTEM)
Uses the last player the addon invited as the name. Message = specific-trigger message if pending, else `FailInvMsg` with `CUSTOMER`. Same visibility gate, delay, recent-whisper throttle, counter and "addon invited, fresh" check as feature 26; blank message prints "Invite failed for X".

### 29. Potential-customer detection in chat (SAY, YELL, CHANNEL)
- Author realm suffix stripped.
- Exactly one source branch is chosen, in this order, each only if its setting is on and the channel name contains the localised name: Trade, LFG, World, Services, LocalDefense, General (setting `LocalCity`); otherwise, if `SayYell` is on and there is no channel name, say/yell.
- Run the filter check (ignored sender / filtered word). If clean, try every trigger in the combined list until the matcher says stop. On first pass: if invites are paused, stop; else hand off to the potential-customer routine (popup or auto-invite, elsewhere) with message type "invitemessage".
- Debug levels 1/2/3 print progressively more (pass only; plus filter/sender hits; plus no-trigger).

### 30. Invite by whisper
On an incoming whisper that is not a `!` command: stop if invites paused or sender ignored. For each invite word: the word must begin a word of the lower-cased whisper (so "need invite" matches, "binv" or "!inv" do not for plain "inv"). On match, if "work while closed" is on or the main window is visible, invite (type "whisperinvite"). The Auto Invite checkbox is not consulted.

### 31. `!command` auto-replies (whisper, outgoing whisper, party, raid, guild)
- A `!` counts only when it is the first character or follows a space (only the first `!` is examined).
- Disabled entirely by `DisableWhisperCommands`.
- The whole message (case-insensitive) must equal a stored command. Response: `[itemID]` tokens replaced by item links; sent back on the same medium (whisper / RAID or PARTY / GUILD).

### 32. `!enchant` material lookup
If no command matched, the message is searched for an enchant name in any supported language (returns key and language).
- Learned/enabled (character filter true): reply "<name><stats> Mats Required: <reagents>" in that language.
- Disabled (filter false): suggest enabled enchants for the same slot and same last type word, sorted by the first number in the stats, highest first: one line "X not available, similar enchants for <slot>:" then the list split into up to three 255-character chunks; if none, a "nothing similar, want something else?" line.
- Unknown: a line asking for the exact enchant name with an example.

### 33. Outgoing-whisper commands
Your own outgoing whispers go through the same command logic as incoming ones (typing a command to someone sends the reply to them).

### 34. Crafting-mode refresh (CHAT_MSG_LOOT)
When crafting mode is on and the loot line is about yourself, rebuild the craftables buttons after 1 s. Ignored in instances.

### 35. Relayed chat from other addons (LayerCake)
- Sources list (currently one). Listens to `CHAT_MSG_CHANNEL` channels whose name contains `lcakerelay` or `lcakezone`, and `CHAT_MSG_ADDON` with prefix `LayerCakeComms` (registered with pcall). Channel `lcakebcn` is ignored entirely.
- Line format: tag `LCR` or `MSG`, then layer, origin, channel key, zone, text, separated by `~`. The addon whisper payloads are also used to learn which ruleset a relayer is on.
- Channel key -> setting: trade and tradelocal -> Trade; general -> LocalCity; localdefense -> LocalDefense; services -> Services. Processed only if that setting is on.
- Safety, in order: clean origin (strip control chars, pipes, realm; collapse spaces; letters/spaces/apostrophes only, 2-48 chars); skip own lines; skip other ruleset/faction; limit each relayer to 20 lines per 10 s; strip control chars and all `|` escapes, then rebuild links from tokens `<i ID:Name>` and `<L~type~data~Name>` (types enchant, trade, spell, quest, currency, with a safe character set, else plain `[Name]`); skip duplicates; record; skip players the game previously said it could not find.
- Duplicate guard: lines heard in normal channels (and relayed ones) are kept 30 s (max 300), compared on a flattened lower-case form; equal, or same first 20+ characters (tolerates "..." truncation). Hearing someone in a normal channel clears their "unreachable" mark.
- Matching as feature 29; on pass the player is first probed with a hidden whisper and only then invited/popped up.
- `/peaddonchannel layercake` toggles the source (`AddonChannels.layercake`), printing ON/OFF or "unknown source".

### 36. New-version check
- Addon prefix `PEVersion`, hidden custom channel `ProEnchantersVersion`, messages `H:<version>` (hello) and `R:<version>` (reply), sends wrapped in pcall. Own version read from TOC metadata.
- Guild hello 15 s after entering world (once). Channel join/hello: 5 s after /reload, 900 s after login, and only once no channel has changed for 30 s (retry every 30 s, at most 10 tries). Not joined if you are in no channels or it would leave fewer than 2 free slots (limit default 10). Joined with `JoinTemporaryChannel`, then removed from all chat windows 3 s later; join/leave notices filtered out of chat.
- Heard newer version: wait 5 s for an even higher one, then print once per session "using {current}, {new} available".
- Heard an older hello: answer after random 2-8 s unless someone with same or newer version replies first; once per sender; at most one reply per 10 s; guild replies to guild, channel to channel.
- Versions compared numerically part by part.

---

## F. Startup, commands, global behaviour

### 37. Addon load
On `ADDON_LOADED`: initialise option tables; colours (feature 38); register chat, trade, loot, item-info, UI message and combat events; default every enchant's filter (account true, character copies account) and favourite (false); seed empty word lists and commands with factory lists; one-time word-list update (15.0.1) and one-time move of capitalised names from filters to Ignored Players (`IgnoredPlayersMoved`); apply defaults; reset per-session data (recent whispers, whisper counts, debug level 0, crafting mode off, dev mode off); force recipe auto-sync on once per character; if "work while closed" and auto invite were both left on, turn auto invite off and say so; build craftable and localised tables; create all windows; apply enchant filters and window scale; print a welcome line; refresh item cache when the version changed; register unit/chat context menus; close leftover orders; clear temporary ignores, addon-invite marks and message logs; pre-cache enchanting reagent items. Also registers a Blizzard Settings > AddOns page and a "What's New" shown on first open after update.

### 38. Theme colours
Saved RGB triples for: top bar, secondary bar, main background, bottom bar, enchant button, inactive enchant button, border, main button, settings background, scroll bar; plus opacity (0.5). Missing/empty entries take the Default preset. Each gets opaque and translucent variants; scroll-bar pushed = +25%, disabled = -50% at alpha 0.5, highlight = +50%. Old saved scroll-bar or settings-background value of 22/255 red is migrated to the newer default. Fallbacks (0-255): top/main/bottom/buttons 22,26,48; secondary and settings bg 49,48,77; inactive 71,71,71; border 2,2,2; scroll 75,75,120.

### 39. Escape and combat
- `CloseOnEscape` adds the main window to `UISpecialFrames`, except when the client's gamepad UI is on.
- `PLAYER_REGEN_DISABLED` (entering combat) hides: main, Enchants, options, triggers, ignored, specific triggers, question triggers, breakdown, data centre (only if opened from settings), commands, import, gold log, credits, colours.

### 40. Sounds
Three selectable sounds: party join, potential customer, new trade (new-trade off by default). Master toggle `EnableSounds`.

### 41. Context menus
Registered at load on unit and chat right-click menus (implementation in the first half).

### 42. Slash commands `/pe`, `/proenchanters`
| Argument | Effect |
|---|---|
| (none) | toggle main + Enchants windows (positions reset on open) |
| `reset` | full reset of window positions |
| `minimap` | show/hide minimap icon (LibDBIcon) |
| `wwc`, `workwhileclosed` | toggle work while closed, sync checkboxes |
| `ai`, `autoinvite` | toggle auto invite |
| `pi`, `pauseinvites`, `pause` | toggle pause invites |
| `goldreset` | reset session gold and session log |
| `gphreset` | reset gold-per-hour session |
| `cleartempignores` | clear temporary ignores |
| `msglogclear` | clear chat logs |
| `cacheitems` | refresh item cache |
| `debugresult` | raise chat buffer to 1000 lines and print the debug log newest first |
| `devmode` | toggle dev mode |
| `proflink` | print the profession link and put it in the chat edit box |
| `msgtest [text]` | expand message variables, show length of 255, whisper it to yourself (default text exercises LOCATION, MAPPIN, PROFLINK) |
| anything else | "not found" plus option list |

Arguments are matched exactly (case-sensitive).

### 43. Help `/pehelp`, `/proenchantershelp`
No argument: overview (open command, macro tip, reset commands, sections, recipe sync advice, right-click players, popup invite behaviour, modifier-click buttons, minimising, detachable Enchants window, invites by the addon send messages while manual invites do not). Sections `main`, `enchants`, `trade`, `settings`; `credits` opens the credits window; unknown section says so.
Documented behaviours of the Enchants window (implemented elsewhere): click adds to focused order (repeatable); Ctrl+click removes; Alt+click adds to trade partner's order; Ctrl+Alt+click removes from trade partner; Ctrl+Alt+Shift+click hides the enchant; Shift+click announces name and mats; Shift+right-click sends the recipe link.

### 44. Other slash commands
- `/pefontsize N` (`/proenchantersfontsize`): set font size, needs /reload; non-number rejected.
- `/pedebug N` (`/proenchantersdebug`): set debug level (0 off; 1-3 trigger tracing; 8 crafting; 40, 50 debug log; 66/67 trade; 69 log channel lines; 77; 88 craftables/commands; 99 misc); no number prints current.
- `/peclearhistory [yes]`: without `yes` prints three warnings (irreversible, back up saved variables, /reload advised); with `yes` wipes trade history.
- `/peignore <name>`: toggle ignore.
- `/peafkmode [message]`: AFK mode (elsewhere).
- `/peaddonchannel <source>`: feature 35.

---

## Settings (`ProEnchantersOptions` unless noted)

| Key | Type | Default | Meaning |
|---|---|---|---|
| filters[enchantKey] | bool | true | enchant enabled (account) |
| favorites[enchantKey] | bool | false | favourite |
| favoritecrafts | table | {} | favourite craftables |
| craftables | table | rebuilt each load | profession data |
| whispertriggers | list of {cmd = response} | factory | !commands |
| triggerwords / filteredwords / invwords | string lists | factory | word lists |
| ignoredplayers | table | {} | ignored names |
| enchantTriggers | list {enchant, message, triggers[]} | {} | specific triggers |
| IgnoredPlayersMoved | bool | set once | migration flag |
| UseGlobalIgnoreList | bool | false | |
| PermanentIgnores | bool | false | |
| ExpCityFilters | bool | true | generated city filters |
| ExpUnlearnedFilters | bool | true | generated unlearned filters |
| ExpProfessionLinkFilter | bool | unset (off) | filter profession links |
| ExpLearnedTriggers | bool | true | generated triggers |
| ExpFavoriteTriggers | bool | false | favourite specific triggers |
| Colors.* | RGB tables | preset | theme |
| Colors.OpacityAmount | number | 0.5 | translucency |
| FontSize | number | 12 | |
| MaxPartySize | number | 40 | stop inviting at this size |
| BypassMaxPartySize | bool | false | |
| DelayInviteTime | s | 0 | delay before invite |
| DelayInviteMsgTime | s | 0 | delay before invite whisper |
| InviteDelayCheck | bool | false | re-invite delay on |
| RecentWhispersMinutes | number | 3 | whisper cooldown |
| RecentInvitesMinutes | number | 3 | invite cooldown |
| DebounceSeconds | number | 7 | thank-you debounce |
| recentwhispers / whispercount | tables | wiped each load | throttle state |
| whispercountwarn | bool | true | warn on many whispers |
| PopUpWhispersOnly | bool | false | |
| AlwaysNewestPopup | bool | false | popup shows newest request |
| TrimServerName | bool | false | (copied to character option) |
| UseTargetForWorkOrder | bool | false | |
| RaidIcon | number | 0 | icon on joiners (0 none) |
| AcceptGoldPopups | bool | false | |
| CloseOnEscape | bool | true | |
| EnableTooltips | bool | true | |
| EnableSounds | bool | true | |
| EnablePartyJoinSound | bool | true | |
| EnablePotentialCustomerSound | bool | true | |
| EnableNewTradeSound | bool | false | |
| PartyJoinSound / PotentialCustomerSound / NewTradeSound | sound id | three built-ins | |
| AlwaysShowTradeButtons | bool | true | |
| disabletradestuff | bool | false | no trade panel |
| UseAllMats | bool | false | |
| ExpenseCheckbox | bool | false | |
| DelayWorkOrder | bool | false | |
| DisableContextMenu | bool | false | |
| WhisperMats | bool | false | announce by whisper |
| OneItemPerLine | bool | false | |
| SimplifyTips | bool | true | |
| AlwaysWhisperThanks | bool | false | |
| WhisperWelcomeMsg | bool | false | |
| NoWelcomeManualInvites | bool | false | |
| CraftingMode | bool | forced false | |
| DisableWhisperCommands | bool | false | |
| AutoInviteMsg, FailInvMsg, FullInvMsg, WelcomeMsg, TradeMsg, TipMsg | string | built-in | templates |
| TipEmote | string | "thank" | emote after a tip |
| AllChannels.{SayYell, LocalCity, TradeChannel, LFGChannel, LocalDefense} | bool | true when table empty | monitored sources |
| AllChannels.{Services, World} | bool | see Not confirmed | |
| AddonChannels.{layercake} | bool | on unless false | |
| SortBy | string | "Default" | enchant sorting |
| DevMode | bool | forced false | |
| DebugLevel | number | forced 0 | |
| CurrentVersion | string | | item-cache refresh marker |
| GoldSessionDate | value | | gold session start |

Per character (`ProEnchantersCharOptions`): filters[key]; AutoInvite (false); PauseInvites (false); WorkWhileClosed (false); TrimServerName; AutoSyncRecipes (true) and AutoSyncRecipesForcedOn (one-time); EnchantingProfessionLink (remembered link).

## Saved data
Account: `ProEnchantersOptions`, `ProEnchantersLog`, `ProEnchantersSessionLog`, `ProEnchantersTradeHistory`, `ProEnchantersWorkOrderFrames`, `ProEnchantersDB` (minimap: `profile.minimap.hide`), `ProEnchantersTables`, `ProEnchantersMsgLogHistory`. Per character: `ProEnchantersCharOptions`.
- TradeHistory[lowercase name] = array of display lines (with colour codes and custom hyperlinks).
- WorkOrderFrames[id] = {Frame (with customerName, frameID), Completed, Enchants}.
- Tables: DebugResult (array of strings), ItemCache, Locales[key].
- MsgLogHistory.loggedPlayers = list of names (plus per-player logs, defined elsewhere).

## Game API and events used; client workarounds
Events: ADDON_LOADED, PLAYER_REGEN_DISABLED, PLAYER_ENTERING_WORLD, CHAT_MSG_{SAY,YELL,CHANNEL,GUILD,PARTY,PARTY_LEADER,RAID,RAID_LEADER,SYSTEM,WHISPER,WHISPER_INFORM,LOOT,ADDON,CHANNEL_NOTICE,CHANNEL_NOTICE_USER}, CHANNEL_UI_UPDATE, TRADE_{SHOW,CLOSED,REQUEST,REQUEST_CANCEL,MONEY_CHANGED,ACCEPT_UPDATE,UPDATE,PLAYER_ITEM_CHANGED,TARGET_ITEM_CHANGED}, UI_INFO_MESSAGE, UI_ERROR_MESSAGE, ITEM_DATA_LOAD_RESULT, GET_ITEM_INFO_RECEIVED.
API: C_TradeSkillUI.CraftEnchant, TradeRecipientItem7ItemButton:Click, GetTrade{Player,Target}ItemInfo/Link, Get{Player,Target}TradeMoney, C_Item.GetItemInfo, SendChatMessage (the addon overrides/wraps it to expand message variables), C_ChatInfo.{RegisterAddonMessagePrefix,SendAddonMessage}, C_AddOns.GetAddOnMetadata, JoinTemporaryChannel, GetChannelName, GetChannelList, ChatFrame_RemoveChannel, ChatFrame_AddMessageEventFilter, ChatEdit_ActivateChat, UnitAffectingCombat, IsInInstance, IsInRaid, IsInGuild, GetZoneText, GetNormalizedRealmName, GetCraftSkillLine, UnitName, GetUnitName, UnitIsPlayer, issecretvalue, C_Timer.After, GetTime, LibDBIcon.
Workarounds: full "First Last" names via an own unit-name helper; secret-value guard; pcall around addon messaging, channel join and channel removal; delayed slot-7 refresh; trade snapshot locking; trade panel not shown in combat; secure button for item use; long-text splitting; delayed channel join so the hidden channel never takes a user's channel number; no Escape registration under gamepad UI; message filter rather than errors for bad patterns (words with unfinished special characters are skipped).

## Message templates (purpose and variables)
| Template | Purpose | Variables |
|---|---|---|
| AutoInviteMsg | greet, ask what is needed, say an invite is coming | CUSTOMER and shared variables |
| FailInvMsg | greet when invite failed because they are grouped | CUSTOMER |
| FullInvMsg | group is full, will invite later | CUSTOMER |
| WelcomeMsg | hello on join, trade when ready | CUSTOMER |
| TradeMsg | tell party/raid who you are trading now | CUSTOMER |
| TipMsg | thank for a tip | CUSTOMER, MONEY |
| Specific trigger message | answer for one enchant | CUSTOMER, ENCHANT |
| Mats lines | requested enchants / total mats / one enchant's mats | enchant name, stats, reagent list; continuation marker |
| Lookup replies | mats, unavailable + alternatives, unknown name | enchant name, slot |
| Version alert (local print) | new version available | {current}, {new} |
Shared variables usable in messages: LOCATION, MAPPIN (moves your own map pin), PROFLINK.

## Edge cases and defects observed (do not reproduce the defects)
- Invite-failed handler overwrites the parsed name with the last-invited name; errors if there is none.
- A misspelled variable means the saved FailInvMsg global is never loaded (the option itself is used, so harmless).
- Ready trade buttons fire on both mouse down and up (cast and slot click twice).
- Any `!word` in party/guild/whisper that is not a command or enchant gets an "unknown enchant" reply.
- The "unknown enchant" reply itself contains a space followed by `!enchant`, and outgoing whispers are processed too: risk of a reply loop.
- Alternative-enchant search errors if the enchant name has a single-word type or no slot; chunking can cut words and drops text beyond 765 characters.
- Whisper invite ignores the Auto Invite checkbox.
- History Ctrl+click compares a lower-case stored name with the game's cased name, so the trade panel may not refresh.
- The test view uses the trigger as a Lua pattern when highlighting.
- Disabled scroll colour uses the green delta for blue.
- Commands import does not check the `!` prefix; command keys cannot contain commas; deleting a command compacts with unordered iteration; some edit boxes share global names between windows.
- Guards present: empty-list sentinels, save-on-type (so /reload keeps edits), 255-character warnings, reply throttles, duplicate guards, relayer flood limit, sanitised wire text.

## Feature list
1. Triggers and Filters window (word lists, generated filters/triggers, test, reset)
2. Message Breakdown window
3. High Value Enchants window
4. Ignored Players window (incl. Global Ignore List, permanent ignores)
5. Enchant suggestion dropdown
6. Enchant Specific Triggers window
7. !Command editor window
8. Command import/export
9. Gold Log window
10. Gold-per-hour mini window
11. Customer Chat Log window
12. Chat-log context menu
13. Chat logging behaviour
14. Work order creation and card
15. Work-order title button (focus / shopping list)
16. Req Mats button (mats, enchants, clear)
17. Work-order history with clickable lines
18. Minimize / close / close-and-ignore
19. Create Workorder button with target fallback
20. Leftover work orders closed at login
21. Trade side panel (mats text, announce, use all mats, expense, minimise)
22. One-click enchant buttons on the trade window
23. Trade panel enchant search
24. Secure essence conversion buttons
25. Trade event handling and recording
26. Invite confirmation whisper
27. Party/raid join detection
28. Already-grouped invite failure whisper
29. Potential-customer detection in channels, say, yell
30. Invite by whispered keyword
31. !Command auto-replies
32. !Enchant material lookup and alternatives
33. Outgoing-whisper command processing
34. Crafting-mode loot refresh
35. Relayed chat monitoring (LayerCake) and `/peaddonchannel`
36. New-version check
37. Load initialisation and migrations
38. Theme colours
39. Escape and combat auto-hide
40. Sounds
41. Unit/chat context menus
42. `/pe` subcommands
43. `/pehelp`
44. Other slash commands

## Functions defined elsewhere that this range calls
First half of the same file: PEGetUnitName, PEOpenWhisper, PESound, InviteUnitPEAddon, findEnchantByKeyAndLanguage, PEOnPlayerJoinedGroup, FilterEnchantButtons, FullResetFrames, ResetFrames, LoadCraftablesButtons, PECreateBlizzardSettingsPage, PEDefaultColor, PEGamepadUIOn, ScrollToActiveWorkOrder, tooltipFormat, updateTooltipWithModifier, addProEnchantersContextMenus, ProEnchantersCreate{Options, Colors, Credits, Popup, Sounds, WorkOrder, WorkOrderEnchants}Frame.

Helper_Forever.lua:
- Ignore/invite state: AddToTempIgnored, ClearTempIgnored, ClearAllTempIgnored, CheckIfTempIgnored, PEIsIgnoredPlayer, PEIgnoreListWord, PEIgnoresArePermanent, PEGetGlobalIgnoreNames, PESetIgnoredPlayersFromText, SetIgnoredPlayersEditBox, PEMoveNamesFromFilters, CheckIfAddonInvited, UpdateAddonInvited, ClearAllAddonInvited, PEAddonInviteFresh, PEIsUnreachable, PEClearUnreachable, PENoteRelayOrigin, PEProbeThenInvite, PEPotentialCustomerInvite, MaxPartySizeCheck, CheckIfPartyMember.
- Whisper throttle: CheckRecentlyWhispered, AddWhisperCount, GetWhisperCount, WarnWhisperCounter, PEDelayMinutes, PEThanksDebounceSeconds, SendChatMessage (override).
- Matching: PEfilterCheck, PEMsgCheck, PEGetTriggerWordList, PEInviteWordMatches, PEMessageBreakdown, PEMatchEnchantTrigger, PEInviteMessageFor, PEGetSpecificPending, PEApplySpecificPending, PEGetEnchantTriggers, PEParseEnchantTriggerWords, PEFillEnchantTriggerMessage, PEPlainChatLinks, PEIsBadTriggerWord, PEWarnBadWord, PEWarnBadWords, PEUpdateWordLists1501, PEAddWordSymbolsHelp, PEUpdateCurrentCity, PEGetExperimentalFilters, PEGetExperimentalTriggers, PEGetFavoriteTriggers, PEGetLearnedFavoriteKeys, PEFavoriteTriggersOn, PEBuildLearnedTriggerPhrases.
- Enchant data: GetEnchantName, ProEnchants_GetReagentList, PESearchLearnedEnchants, PEFindEnchantKeyByName, PEIsEnchantLearned, PEHighValueEnchantKeys, PESetHighValueEnchant, PEAddHighValueIcon, PEAddBoPCount, PECreateLocaleProfessionsTable, PECreateLocalesAllEnchants, PEItemCache, PETestItemCacheTimed.
- Work orders/history: PELayoutWorkOrders, PEOpenWorkOrderInfo, PEOpenFocusedWorkOrder, PESetWorkOrderMinimized, PEWorkOrderTraded, AddTradeLine, UpdateTradeHistory, GetAllReqMats, GetAllReqEnchNoLink, RemoveAllRequestedEnchant, RemoveRequestedEnchant, RemoveRequestedTradeLine, PECreateCustomerShoppingList, PERemoveCustomerShoppingList, CapFirstLetter.
- Trade: PEStartTradeSession, PECaptureTradeWho, PETradeSnapshotAllowed, PEdoTrade, PEresetCurrentTradeData, RemoveTradeWindowInfo, ProEnchantersUpdateTradeWindowButtons, ProEnchantersUpdateTradeWindowText, ProEnchantersConvertMats, PESearchInventoryForItems, PETradeWindowLayout, PETradeToggleRequestedEnchant, PETradeIsRequested, PETradeIsOther, PETradeBagMissingText, PEMatchTradeFrameScale, LinkMissingMats, LinkAllMissingMats, PETradeTrace (`/petradedebug`).
- Logs, gold, UI: PELogMsg, PELogOwnGroupLine, PECheckIfMsgShouldLog, PEClearMsgLogs, PEClearPlayerMsgLogs, PEUpdateMsgLog, PEGoldLogText, PEGoldLogText100, PEGoldSessionLogText, PEGetSessionDate, ResetGoldTraded, PEResetGoldTracking, PEUpdateGoldPerHourFrame, PEMakeResizable, PEApplyUIScale, PERestoreEnchantsFrame, RemoveWhisperTriggers, PEafkMode.

Other files: PEExpandMessageVariables, PESendAnnounceList, PESendAnnounceSections (MessageVariables); PECreateQuestionTriggersFrame, PEOpenQuestionTriggers (QuestionTriggers); PEWhatsNewSetup (WhatsNew). Note the addon compartment and other slash commands (`/peadvert`, `/pepopups`, `/pelist`, `/peshop`, `/pegph`, `/petradedebug`, `/pedata`, `/pewhatsnew`, `/pealtreset`) are registered in other files.

## Not understood / not confirmed
- `Services` and `World` are defaulted only if a field on the addon's main table is set; it is probably never set, so they may stay off until ticked.
- Whether saved `ProEnchantersWorkOrderFrames` entries are ever pruned; numbering appears to keep growing.
- Secure convert buttons hide on mouse-down; whether the item use still fires when the client acts on key-up was not tested.
- Protected behaviour of creating/showing secure buttons if the trade panel is rebuilt during combat.
- The reply-loop risk in feature 33 was inferred from reading, not observed.
- `DelayInviteTime`, `AcceptGoldPopups`, `SimplifyTips`, `AlwaysWhisperThanks`, `PopUpWhispersOnly`, `DelayWorkOrder` and similar are only initialised in this range; their use is in other parts.
- The exact contents of factory word lists and commands, and the default specific-trigger message, are defined elsewhere.
- `/petradedebug` output format and `/peafkmode` behaviour are outside this range.
