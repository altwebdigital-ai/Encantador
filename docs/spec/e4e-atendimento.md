# E4E "customer service" behaviour specification

Scope: chat lead detection, orders, invites, whispers, trade window, payments, popups, right-click menu, mage services, developer mode, core (settings, recipes cache, sounds, gold, advertisement, slash commands, keybindings).
Source addon version: Enchanting4Ever v0.37.1 (interface 16001). SavedVariables: `Enchanting4EverDB`.
Out of scope here (other spec): main window UI, recipe list, shopping, prices, disenchant. `WhatsNew` is covered by neither scope.

Behaviour only, described in own words. All automatic message wording must be written anew.

---

## 0. Shared concepts

### 0.1 Lead (a customer / request)
Held in a session list, newest first, max 100. Fields:
`author` (full name, may carry realm or surname), `name` (short display name), `text` (raw message), `display` (message with colour codes removed and links shown as their bracket label; "Added manually" style marker for hand-added ones), `time`, `state` (`prospect` or `active`), `unseen`, `messaged`, `invited`, `inviteTime`, `inParty`, `viaTrade`, `matches` (recipe IDs the message asks for), `slots` (item slot keys named), `asked` (recipes mentioned later), `order` (recipeID -> quantity), `orderList` (recipe IDs in order of addition), `done` (recipeID -> finished count), `received` (itemID -> count handed over in trades), `paid` (copper), `payments` (set of payment IDs), `autoOrder` (order was guessed by the addon), `towns`, `zone`, `zoneChecked`, `checking`, `checkFailed`, `level`, `levelOverride`, `matchWarned`, `notice` (reason text shown in popup), `thanked`, `nearby`, `service` (`portal` or `conjure`), `dest`, `destName`, `itemName`.

### 0.2 "Work" switch and "working"
- `settings.popup` is the "Work" switch (default true).
- "Working" = Work is ON, or the main window is shown.
- Not working: requests are still listed silently (no popup, chat line or sound); automatic whispers (invite text, thanks, party-join help, `!` answers) are suppressed. Automatic invites (request, "inv" whisper, mage) require Work ON specifically; an open window is not enough.

### 0.3 Name matching
Two names are the same player if, after realm shortening (`Ambiguate(name, "short")`) and lower-casing, they are equal, or one equals the first word of the other (handles "first + surname" names).

### 0.4 Cross-file functions this part calls
- UI: `ns.ToggleWindow(page, lead)`, `ns.IsWindowShown()`, `ns.RecipeLabel(id)`, `ns.ui.MakeButton`, `ns.ui.Skin`, `ns.ui.BT()`, `ns.ui.Hex()`, `ns.ui.BorderColor()`, constant `ns.ui.PANEL`, and the shared `ns.selected`.
- Recipes: `ns.RecipeShort(id)` (short bonus text such as "+N Stat"), `ns.RecipeFull(id)` (full description), `ns.DumpEffects(arg)`.
- Shopping: `ns.ShopAdd(recipeID, qty)`, `ns.OpenShop()`.
- Prices: `ns.CostOf(items, countKey)` returning (copper or nil, number of unpriced items).
- Disenchant: `ns.ToggleDisenchantDebug()`.
- WhatsNew: `ns.ShowWhatsNew(force)`.
- Internal event bus (register / fire, each listener isolated so one error does not stop the others): `RECIPES`, `RECIPES_UPDATED`, `READY`, `LEADS`, `NEWLEAD`, `ORDER`, `SELECTION`, `GOLD`, `FAVORITES`, `IGNORED`, `MINIMAP`, `WORKMODE`, `RECEIVED`, `JOB_STARTED`.

---

## 1. Startup, settings, defaults, migrations
**Player sees:** a "loaded, type /ench or use minimap button" hint; a second hint to open the Enchanting window if no recipes are saved.
**Trigger:** `ADDON_LOADED` for itself; `PLAYER_LOGIN`; `PLAYER_LOGOUT` (also fires on /reload).
**Rules:**
1. Create the DB, minimap settings (angle 215, visible), per-character table keyed `UnitName-GetRealmName`.
2. Migrate old account-wide recipes/skill into the character, then delete the old keys.
3. Restore saved active jobs into the lead list (their time set to now, unseen cleared, missing tables filled); empty the saved jobs list.
4. Fill missing settings with defaults (section 36). If both auto-invite and city-check are on, auto-invite wins.
5. One-time greeting migration (`askMerged`): the "which enchant do you need?" question is embedded in the greeting as a conditional `{ask:...}` segment (applies to fresh installs too). Old separate `msgAsk` key removed.
6. Any missing message template gets its default; an old default thank-you text is replaced by the new one.
7. Fire `RECIPES` then `READY`.
- `PLAYER_LOGIN` with `isInitialLogin` true: clear the ignored-players list (ignores last only one login session; survive /reload). If recipes are flagged stale, hint to open Enchanting.
- `PLAYER_LOGOUT`: leave developer mode; save only `active` leads into `jobs` (prospects are lost); restore Dialog volume.

## 2. Hint vs print
All lines have a coloured addon prefix. "Hints" (tips, follow-ups) are hidden when `settings.chatHints` is false; results and errors always print.

## 3. Recipe scanning and cache
**Player sees:** on change, a line naming up to 6 newly learned enchants (plus ellipsis) and a count of removed ones; with manual Update and no change, an "up to date (N)" hint; on manual failure a "scan failed: reason" line.
**Trigger:** `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `NEW_RECIPE_LEARNED`, `SKILL_LINES_CHANGED` (registered inside pcall), the Update button, `/ench scan`.
**Rules:**
1. Debounce 0.5 s (`C_Timer.NewTimer`, cancel previous). If it fails while the Enchanting window is open, retry up to 3 times.
2. Refuse when: dev mode on; API missing; `C_TradeSkillUI.IsTradeSkillLinked`; `IsTradeSkillGuild`; no profession; `GetBaseProfessionInfo().professionID` is not 333; empty `GetAllRecipeIDs`; zero learned recipes.
3. Per learned recipe (`GetRecipeInfo().learned`): name plus reagents from `GetRecipeSchematic(id,false).reagentSlotSchematics` (first option's itemID, `quantityRequired` or 1).
4. Save skill level/max; save the profession book link from `C_TradeSkillUI.GetTradeSkillListLink` (pcall, secret-value rejected) because it is only obtainable while the window is open.
5. Fire `RECIPES`; also `RECIPES_UPDATED` when something was added or removed.
- New recipe learned while window closed: set `recipesStale`, hint once (it may be another profession's recipe).
- Update with window closed: try `C_TradeSkillUI.OpenTradeSkill(333)` (pcall) then scan; on failure hint to open it manually.

## 4. Recipe helpers
- **Slot:** from names of the form "Enchant <slot> - <effect>", lower-cased; "neck" normalised to "necklace"; everything else "other".
- **Short name:** strip the leading "Enchant ".
- **Strength rank** (no required-skill data): highest reagent item level x 10 + tier word rank (inferior 1, minor 2, lesser 3, greater 5, superior 6, major 7, none 4).
- **Craftable count:** min over reagents of floor(bag count / needed); 0 if no reagents. Bag count via `C_Item.GetItemCount` / `GetItemCount`.
- **Item name:** `C_Item.GetItemNameByID` / `GetItemInfo`; nil while loading, then `C_Item.RequestLoadItemDataByID`. Every whisper builder aborts with a "still loading, try again" hint instead of sending partial text.
- **Missing text:** "name have/need" list.
- **Needs Bind-on-Pickup reagent:** bindType 1 on any reagent; returns unknown while loading; results cached per session.
- **Recipe link:** `C_Spell.GetSpellLink` / `GetSpellLink` under pcall and secret-value check; fallback to the name.

## 5. Favorites
Star per recipe (saved per character). Toggling fires `FAVORITES`. Used by: advertisement, trade bar ordering, "only invite for favorites".

## 6. "Can do" switch and craft limits
**Player:** per recipe On/Off (UI shows it only for recipes needing a BoP material) and an optional "only N more casts".
**Rules:** `limits[id] = {off=true}` or `{left=n}`; nil = unlimited. `n<=0` means off; n floored. A request whose matches include any non-doable recipe never gets an automatic invite (nor chat highlight). Each completed trade subtracts the casts made in it; reaching 0 switches off and prints a notice. Does not block manual actions or the trade bar.

## 7. Chat listening and source filtering
**Events:** `CHAT_MSG_CHANNEL`, `CHAT_MSG_SAY`, `CHAT_MSG_YELL`, `CHAT_MSG_WHISPER`, plus party/raid and their leader variants (mention tracking only).
**Order of handling:**
1. Ignore own messages (secret-value guard on author).
2. Party/raid: only mention tracking (section 20).
3. Whisper: `!command` handler first; if it consumes the message, stop. Then "inv" auto-invite check.
4. Request processing.
5. Whisper and say: mention tracking.
**Request processing guards:** DB ready; text and author are strings and not secret values; author not ignored; source toggle on (`settings.channel/say/yell/whisper`, each default true).

## 8. Message normalisation
1. Lower-case, including Cyrillic (manual UTF-8 byte mapping).
2. Remove colour codes; replace hyperlinks by their bracket label; every non-alphanumeric ASCII char becomes a space (high bytes kept).
3. Split digit+letters glued tokens when the letters are a known abbreviation or "spell" ("6sp" -> number + stat).
4. "fire" becomes "fiery" unless the next word is res/resist/resistance.
5. Aliases: str->strength; agi/agil/agilty->agility; int/inte->intellect; spi->spirit; stam/sta->stamina; resist/res->resistance; dmg->damage; hp->health; gr/grt->greater; sp/spellpower->spell power.
6. Typos -> weapon (weapons wapon wepon weapn wepaon waepon weaopn weopon weapin weapom weapo weaon waepons wapons wepons wpn), bracer (bracr bracor bracors baracer brasers braser), chest (cheast chset), cloak (cloack cloke), gloves (glvoes golves glvs), shield (sheild shiled shild), necklace (neclace neckalce necklece neckless).
7. "demon slay..." and "beast slay..." are joined into one word.
8. Result is padded with spaces; all phrase tests are whole-word.

## 9. Request recognition (step order)
1. If the player is a mage with mage features on and the message is a portal/food/water request, it goes to the mage flow (section 29) and nothing else.
2. Build two views: full text, and text with item links removed (item links whose label contains "Enchant " are kept, i.e. recipe items).
3. "Has enchant word" = the item-link-free view contains: enchanter, enchanters, enchanting, enchant, enchants, ench, or a user trigger word; or the raw text has an enchant hyperlink. If true, the full view is used for matching (so "enchant for [item]" counts the item name); otherwise the link-free view.
4. **Negative filter** (advertiser): drop if containing: wts, selling, service, services, lfw, lf work, lf customer(s), lf client(s), looking for work, looking for customers, will enchant, i can enchant, i enchant.
5. **Request word required:** lf, lfe, need, wtb, looking for, anyone, any, who can, can someone, can anyone, want, wanted, pls, plz, please, or a user trigger word.
6. Resolve matches (sections 10-12).
7. Drop if no enchant word and no match. Drop if no match and `settings.showGeneral` is false.
8. Drop if an ignore word/phrase (whole word, normalised) is in the message or in any matched recipe name (`ignoreWords`).
9. Drop if the sender already has an active job.
10. Create the lead (unseen, towns named).
11. **Replacement/dedupe:** one lead per author (exact author string); an older one is removed, keeping selection and its `asked` list.
12. Public sources only (not whisper, not test): if `hideOtherTowns`, "my town" is set and the lead is elsewhere, do not list it (and remove older ones).
13. Say/yell marks the sender as nearby; a recently cached /who zone is attached.
14. Slots = slots detected in the message plus the slot of each match.
15. If `autoFill` and (match certain or exactly one match): put each match in the order with quantity 1 and mark it a guess.
16. Deliver: insert at top; trim to 100; if matches, `alert` on and working, print "<name> wants <up to 3 enchants>"; if `sound` and working, play request cue; try auto-invite; fire `LEADS`, `NEWLEAD`.

No per-sender cooldown exists for re-posted requests: each repeat re-alerts, re-sounds and re-pops.

## 10. Matching recipes
Matchers are built (on `RECIPES`) only for "Enchant <slot> - <effect>" recipes: effect words (the word "advanced" is optional when there are others), core words (effect words minus tier words inferior/minor/lesser/greater/major/superior/advanced), and a trailing word equal to the slot is not required ("Fiery Weapon" matches "fiery").

**Word equality:** exact; or both 5+ letters sharing a prefix of max(5, shorter-3); or both 6+ letters, same first letter, one edit/transposition apart. Words under 5 letters must be exact. "demon(s)" / "beast(s)" never match a word more than one letter longer than themselves.

**Cascade:**
1. **Links** (`enchant`, `spell`, or `item` links starting "Formula: Enchant"): only the linked enchant(s), matched by ID or full name. If any such link exists, nothing else is considered (unknown linked enchant -> no match). Certain.
2. Slot phrase present + all effect words. A match whose words are a strict subset of another same-slot match is dropped. Certain.
3. Effect words alone: exactly one -> certain; several and enchant word present -> uncertain suggestions.
4. Without enchant word: stop. With it: slot phrase + core words only -> uncertain.

**Filters after cascade (not for links):**
- **Tier:** if a different tier word sits right before the effect's first core word (slot words in between are skipped; "advanced" ignored), the match is rejected.
- **Slot:** if the message names slots, keep only matches fitting them. A "2h weapon" request also accepts "weapon" recipes, unless the spell description says one-handed only (`C_Spell.GetSpellDescription`, requested via `C_Spell.RequestLoadSpellData`; unknown counts as fits; cached).

**Slot vocabulary:** off-hand: off hand, offhand, held in off hand, orb, oh. necklace: neck, necklace, amulet, pendant. ring: ring, rings, finger. shoulder(s). legs: legs, leg, pants, leggings. head: head, helm, helmet. bracer: bracer(s), wrist(s). chest. cloak: cloak, back. boots: boots, boot, feet. gloves: gloves, glove, hands. shield. weapon: weapon, weap, wep, one hander, one handed, 1 hander, 1 handed, 1h, 1 hand, one hand, 1hand, mainhand, main hand, melee weapon, sword, mace, axe, dagger. 2h weapon: 2h, 2hand, 2 hand, two hand, 2h weapon, two hander, two handed, 2 hander, 2 handed, 2hander. If both 2h and weapon are detected only because of the phrase "2h weapon", drop plain weapon.

## 11. Matching by value ("+N stat")
1. If the message has no standalone numbers: return the name matches.
2. Otherwise, if there is an enchant word or a named slot, also gather every recipe in the named slots (or all, if none; 2h counts for "weapon") whose short bonus number is in the message and whose stat word is in the message.
3. Keep only candidates (name or value) whose bonus number appears in the message -> certain ("value verified").
4. If all numbers are thereby explained, also keep name matches for other slots that had no number.
5. If nothing agrees: keep only name matches whose value is not yet loaded (uncertain); matches with a different known value are dropped.
**Bonus-text parsing:** sign, number, optional %, then stat label mapped to a word: Stam, Int, Str, Agi, Spi, "Add. Dam"/Dam -> damage, Beast Dam, Elem Dam, Armor, All Res/Fire/Frost/Nature/Shadow/Arcane Res, HP -> health, MP5 -> mana, Def, AP -> attack, SP -> spell, Heal -> healing, Crit, Hit, Move -> speed.

## 12. Trigger words
`/ench trigger word one, word two` replaces the list (comma separated, lower-cased, punctuation stripped, non-Latin kept); `off` clears; no argument shows it. A trigger word counts both as "enchant word" and "request word".

## 13. Town filter and city awareness
Towns: Orgrimmar (orgrimmar, org, orgri; area 1637), Undercity (undercity, under city, uc; 1497), Thunder Bluff (thunder bluff, thunderbluff, tb; 1638), Stormwind City (stormwind, storm wind, sw; 1519), Ironforge (ironforge, iron forge, "in if", "at if"; 1537), Darnassus (darnassus, darna, "in darn", "at darn"; 1657). Zone compare uses the English name or `C_Map.GetAreaInfo(area)` for other locales.
- **My town:** `townFilter` = off (default) / auto (the capital you stand in via `GetRealZoneText`) / org uc tb sw if darn. `/ench town [value]` sets and reports it.
- **"Other town":** if the message names towns and none is yours (only evaluated when "my town" is set or `skipOtherTowns` is on; without "my town" compare to current zone); else if a /who zone is known and differs from my town.
- `ZONE_CHANGED_NEW_AREA` refreshes the lead list.

## 14. Automatic invite on request
**Conditions, in order:** `autoInviteRequests` and Work ON, not test source, request qualifies:
- qualifies if it has matches; with `autoInviteFavoritesOnly`, at least one must be a favorite; a match-less "general" request qualifies only with `autoInviteGeneral` on and favorites-only off; any match marked can't-do disqualifies.
- not already in your party/raid; if grouped, you must be leader.
- if `skipOtherTowns` and the lead is elsewhere: print reason, no invite.
- not in raid and group size >= 5: print "party full".
- not if this lead was invited less than 60 s ago.
Then print "inviting", call the common invite (section 17). It never performs the /who city/level checks.
`SetAutoInvite(on)` and `SetCityCheck(on)` are mutually exclusive.

## 15. "inv" whisper auto-invite
**Trigger:** incoming whisper, `autoInvite` (default on) and Work ON.
**Rules:** max 40 characters; contains whole word "inv" or "invite"; no "not", "no" or "n't"; sender not ignored, not grouped; you are leader or solo; group not full (print notice). Adds the sender as a customer, 60 s anti-repeat, invites WITHOUT the invite whisper.

## 16. Manual Invite push: check-then-invite
**Trigger:** Invite button (popup, list row, right-click menu).
**Rules in order:**
1. **No-match warning** (`warnNoMatch`, default on): if the request named slots but no matching/ordered/asked enchant (not active, not manual, not already grouped, not warned yet), only warn; the second push proceeds.
2. **Level block:** city check on + `minLevelOn` + `minLevel`>0, level known and below it, and not overridden -> refuse once; next push invites. Not applied to manual or active leads.
3. City check needed = `whoLookup` on, my town set, and not "known nearby" (say/yell, manual, active, in group, or message names my town). If the message names other towns: treat as other city (step 6).
4. If neither city nor level needs a lookup (or already verified): invite.
5. If a previous lookup failed: invite. If one is pending: do nothing. Otherwise mark failed and show "cannot check (during combat); push again to invite anyway".
6. **Other city:** not invited; if you have something for them (matches or order), template non-empty and not told in the last 900 s, whisper them (your city and theirs); show the reason.

Reasons appear as a red line in their open popup, else in chat.

## 17. Invite and invite whisper
`C_PartyInfo.InviteUnit` or `InviteUnit`; mark invited; clear notice. Unless quiet: if `inviteWhisper`, template non-empty and working, whisper the invite text (portal or food variant for mage leads); then, if part of the request is not covered, a second "partial" whisper.

## 18. /who lookup (city and level)
**Client constraint:** /who can only be sent from a real key press/click. Addon-button clicks are refused, so a **secure "macro" button** (`SecureActionButtonTemplate`, named frame) is laid exactly over the Invite button on mouse-over when a lookup is needed.
**Rules:**
- Cover is parented to UIParent and placed by screen coordinates (`GetRect`, scale ratio), never anchored to the popup/row (avoids tainting them in combat). Not created/shown in combat; hidden on `PLAYER_REGEN_DISABLED`; hidden on leave, or when the underlying button moves, hides or changes lead. PreClick sets the macro text (`/who n-"Name"`) once; PostClick hides and runs a follow-up.
- Gap between lookups 5 s; timeout 3 s; cached answer valid 900 s (by short name).
- While pending: `C_FriendList.SetWhoToUi/UI(false)` (answer goes to chat); other frames' `WHO_LIST_UPDATE` registrations are temporarily removed (`GetFramesRegisteredForEvent`, fallback FriendsFrame) and restored 0.5 s later; own answer lines hidden by a `CHAT_MSG_SYSTEM` filter until 1 s after finish.
- Answer read from `CHAT_MSG_SYSTEM` (player link or bracket name line with level and trailing zone; "N ... total" line) or `WHO_LIST_UPDATE` (`GetNumWhoResults`, `GetWhoInfo`, table or multi-return). Zero results = not found; a list without the name is someone else's query, keep waiting.
- Result: ignored if sender now ignored; no zone -> "couldn't find, push again"; wrong city -> other-city flow; else verified, then level check, else invite.
- `ADDON_ACTION_BLOCKED/FORBIDDEN` logged when debugging. Zone text and level parsing assume English "level"/"total" wording.
- Debug: `/ench whodebug` toggles logs; `/ench whotest <name>` sends one with `C_FriendList.SendWho` (typed command counts as hardware input).

## 19. Party join / leave tracking
**Trigger:** `GROUP_ROSTER_UPDATE`.
- A listed prospect who is now in the group becomes an active job (even if never invited).
- An active customer who leaves stays listed, flagged not in party; fallback thank-you (section 25).
**Job start:** state active, unseen cleared, chat line (joined, or traded materials), if `answerCommands` and working (join only) whisper the command help, join sound if `joinSound`, fire `LEADS`, `JOB_STARTED`.
**Finish:** fallback thank-you, then remove the lead.

## 20. Mention tracking ("asked")
For listed customers (matched by same-name), from whisper, say, party, raid: split the message on " and ", commas, semicolons, "&" (plus the whole message), resolve each as if it said "enchant"; new recipes are appended to `asked` and reported in one line. If `autoAddAsked`: add to the order only recipes that a part named uniquely, only if not already ordered, and not when the text looks like a price question or refusal (how much, price, cost, n't, not, no). The order's "guess" flag is preserved. Never removes anything.

## 21. `!` whisper commands
**Setting:** `answerCommands` (default off); requires working. Whisper starting with "!".
- Per-sender cooldown 4 s (extra ones swallowed silently).
- `!commands/command/cmds/cmd/help` -> help text. `!book` -> book link message (if no link saved, falls through to matching). Optional lead words mats, mat, materials, recipe, need, needs, info, enchant are skipped. Empty query -> help.
- One match -> the recipe message (or "still loading"). Several -> "did you mean" with up to 4 sorted names plus "+N more". None -> "not sure" message with book.
- Consumed messages never create leads. Only known recipes are answered.

## 22. Order management
- Add/remove quantity (`+/-`): at <=0 removes recipe and its done count; done is capped to quantity. Any manual change clears the "guess" flag.
- Clear order. Mark done (+count, capped; prints "x done (n/m)", and "order complete" when all). Toggle done (all/none) as fallback.
- Done/total counted by quantity. Totals = combined reagents x quantity in stable order.
- Missing materials = need vs `received` per item, plus a separate list of received items the order does not need.
- Partial coverage: slots named in the request not covered by any matched or ordered recipe (weapon covered by 2h).

## 23. Outgoing order messages
- **Message button (quick reply):** if a real (non-guessed) order exists, send the order; else one whisper with greeting (its `{ask:}` part only if the request named nothing) and, if `greetingBook` and a link exists, the book message.
- **Send order:** quantities with enchant links and bonus in parentheses, combined materials, partial note, closing line; joined with a visible separator into as few whispers as possible. No greeting.
- **Ask for mats:** refused with a note if complete; same order list; once anything has arrived, send only what is still missing (if that template is emptied, keep the full list); no closing line.
- **Tell received:** alphabetical list of everything handed over.
- **Send book:** book link whisper (hint if none saved).
- **Recipe message:** link, bonus, materials; destinations: whisper selected customer (or current player target, auto-added) marking messaged, chat box, or channel.
- **Splitting:** lines longer than 240 chars are broken per list item repeating prefix/suffix; final safety split at 255 preferring separator, comma, space (not before position 40), never through a hyperlink.
- A single pipe starts a chat escape, so separators are sent as doubled pipes.

## 24. Trade window tracking
**Events:** `TRADE_SHOW`, `TRADE_TARGET_ITEM_CHANGED`, `TRADE_MONEY_CHANGED`, `TRADE_ACCEPT_UPDATE`, `TRADE_CLOSED`, `UI_INFO_MESSAGE`, `UNIT_SPELLCAST_SUCCEEDED` (player).
**Rules:**
1. On show: partner = unit `NPC` (short and full name captured now, the unit vanishes on completion), find lead; reset pending data; snapshot; trade sound if `tradeSound`.
2. Snapshot on each change: partner's slots 1-6 (`GetTradeTargetItemLink/Info`, pcall; itemID from link, stack count) and `GetTargetTradeMoney`. Slot 7 (not traded) excluded.
3. Spell succeeded while `TradeFrame` shown: if the spell ID (or name, via `C_Spell.GetSpellName`) is in the partner's order, count pending done; if the recipe has a limit, count pending cast.
4. Completion = `UI_INFO_MESSAGE` with either argument equal to `ERR_TRADE_COMPLETE`. Then:
   a. if `jobFromTrade` and any offered item is a reagent of any known recipe: create the lead if needed (upgrading to the full realm name for whispers) and start the job ("trade" reason);
   b. add offered items to `received`, fire `RECEIVED`;
   c. money > 0: record payment for anyone (with casts and their mats); thank if listed;
   d. apply pending done, then decrement limits; reset.
5. On close: forget partner after 1 s unless a new trade is open.

## 25. Thank-you
`thanks` setting (default on). On every payment from a listed customer: `DoEmote("THANK", name)` (pcall; even when not working) and, if working and template non-empty, a whisper. Fallback on Finish or party leave only for an active job that paid and was not thanked.

## 26. Gold tracking
- Totals: per character all-time, account sum over characters, session (memory only), gold per hour (null before first payment; elapsed floored to 15 min; rounded down to silver).
- Log: newest first, 50 entries, each with incrementing ID; records which casts and customer mats the trade had. Chat line "<name> paid you <coins>".
- Coin formatting with game coin icons, zero parts omitted.
- Money parsing: bare number = gold (decimals ok), or "Xg Ys Zc" in that order; spaces ignored; zero/garbage -> nil.
- Reset session (from header counter); `/ench gold` shows session, total, last 10; `/ench gold reset` wipes total and log.

## 27. Payments panel
**Player:** opens under the gold counter (toggle). 10 rows (date, name, amount, "net" mark), mouse-wheel scroll with range text, footer all-time total, empty text, close button.
- **Edit:** inline box pre-filled "Xg Ys Zc" (max 20 chars), Enter/Save, Esc/Cancel; invalid input hints format. A typed amount becomes final (net data cleared).
- **Remove:** two-click confirm; subtracts from total, session (only if counted this session) and the customer's paid (never below 0).
- **Net / Undo:** subtract cost of the mats you supplied (recipe reagents x casts minus customer's mats, at current prices) and keep the original for undo; greyed when no casts recorded; tooltip shows cost ("+?" if some unpriced) and hints accordingly. Result never below 0.
- Closing resets edit/confirm/scroll. Payer resolved by payment ID; very old entries by name.

## 28. Trade bar ("Fast enchant")
**Player:** panel docked to the right of the trade window (width 190), header with collapse "-"/"+" (state saved, header click too; collapsed shows count), tooltips.
**Settings:** `tradeBar` (default on), `tradeBarCount` (default 5; code fallback 10), `tradeBarCollapsed`.
**Triggers:** `TRADE_SHOW`, `TRADE_CLOSED`, `TRADE_TARGET_ITEM_CHANGED` (refresh after 0.3 s), `TRADE_PLAYER_ITEM_CHANGED`, `BAG_UPDATE_DELAYED`, `GET_ITEM_INFO_RECEIVED`, internal `RECEIVED`.
**Rules:**
1. Read partner's slot 7 (link, else name; secret-value guard) and its equip location via `C_Item.GetItemInfoInstant`.
2. Messages: no item; item cannot be enchanted; still reading (retry every 0.4 s, up to 8); you know no enchant for that slot.
3. Mapping: CHEST/ROBE->chest, CLOAK, WRIST->bracer, FEET->boots, HAND->gloves, SHIELD, 2HWEAPON->2h + weapon, WEAPON/MAINHAND/OFFHAND->weapon, HOLDABLE->off-hand, NECK, FINGER->ring, SHOULDER, LEGS, HEAD (all `INVTYPE_` prefixed).
4. Order: (a) customer's ordered enchants (even if short), (b) craftable now, (c) others by fewest missing. Within: favorites, strength rank, name. Total capped by the count.
5. Button: name (with "Order" tag) and bonus/"Ready" in accent border, or "Missing: first item +N more" in red. Tooltip: full effect, each reagent with bag count colour-coded, click hint.
6. Click ready: `C_TradeSkillUI.CraftEnchant(id,1)` under pcall, then `TradeRecipientItem7ItemButton:Click()`; error line if unsupported. Click short: whisper the partner what is missing (placeholders name, missing, enchant) and print confirmation.
`ns.EQUIP_SLOT` is shared with Shopping.

## 29. Mage services
**Active only if** `settings.mageOn` (default on) and class is MAGE.
**Recognition:** offer filter (wts, selling, offering, service(s), lfw, lf work, lf customer(s)/client(s), looking for work/customers, free portals, portals available); request word (lf, lfp, need, wtb, looking for, anyone, any, who can, can someone, can anyone, want, wanted, pls, plz, please, mage, mages, lf mage).
- Portal if any of: portal(s), port(s), porting, tp(s), teleport(s), teleporter. Destinations (portal spell IDs): org 11417, uc 11418, tb 11420, sw 10059, if 11416, darn 11419, shatt 33691/35717, smc 32267, exo 32266 (last three TBC, `MageSpellExists` checks). "if"/"darn" count only next to to/port/portal/tp.
- Otherwise conjure: water (water, drink(s), mage water, conjured water; spells 5504 5505 5506 6127 10138 10139 10140) and/or food (food, bread, biscuit(s), muffin(s), conjured food, mage food; 587 597 990 6129 10144 10145 28612).
**Offer rules:** destination offered if known (`IsPlayerSpell`/`IsSpellKnown`) and not in `mageOff`; first offered one wins; named destinations none offered -> ignored; no destination -> listed generically. Conjure: keep only kinds you know and not in `mageConjureOff`; none -> ignored. Skip if sender has an active job.
**Lead:** `service`, `dest`, `destName` or `itemName`; one per author; cap 100; alert line, sound, `LEADS`, `NEWLEAD`.
**Auto-invite:** if `autoInviteRequests`, or conjure with `mageConjureInvite`, or destination with `mageAutoInvite`; never for portal without destination; Work ON, not test, not grouped, leader or solo, group <5, 60 s. Invite whisper uses mage templates.
**Debug:** `/ench portal <text>` (shows how it reads, offered status).

## 30. Request popup
**Player:** up to 3 stacked popups (340 wide, min 98 high, 6 gap), default top-centre 140 below; drag moves the stack and position is saved (`popupPos`). Contents: name ("wants an enchanter" or "is in <town>"), summary (ordered names max 2 +N / asked enchant +N / wanted slots / general), full message, red warnings (other town; no enchant for this; last refusal reason); buttons Invite (greys to "Invited"), Message (becomes "Messaged", popup stays), Ignore; "x" close; click body opens window on that lead.
**Trigger:** `NEWLEAD`. Shown if window open and `popupOpen`, or window closed and Work on.
**Rules:** one per author (newer replaces); oldest dropped over 3; 1 s ticker removes after `popupSeconds` (20) unless mouse is over; actions restart timer. Invite closes the popup unless refused or warned. Turning Work off closes all; `LEADS` removes popups of vanished leads and checked-then-invited ones; `ORDER` refreshes.

## 31. Right-click player menu
`Menu.ModifyMenu` (each tag in pcall; skipped if `Menu` absent) on `MENU_UNIT_PLAYER, PARTY, RAID, RAID_PLAYER, FRIEND, TARGET`. Not for yourself or when the name is a secret value. Adds a titled section: Start Order (add/select and open window), Invite (hidden if grouped; adds customer and runs check-then-invite), Send Enchanting Book (anyone), Ignore Requests / Stop Ignoring (ignore also removes their non-active lead). Cross-realm names get "-Server" appended.

## 32. Ignore, manual clients, expiry
- Ignore (popup/list/menu): add author to `ignoredPlayers`, remove lead. Unignore reverses.
- Add manual client: reuse a same-name lead, else create at top. Start order for a name selects it. "Ensure client" uses selection else the current player target.
- Expiry: every 30 s remove non-active leads with no order older than `lifetime` minutes (default 10).

## 33. Auto-accept party invites
`autoAcceptInvites` (default off) on `PARTY_INVITE_REQUEST`; with `acceptOnlyClients` (default on) only from listed customers. `C_PartyInfo.AcceptInvite` / `AcceptGroup`, hide the popup (`StaticPopup_Hide`), print.

## 34. Raid marks
Macro text generator: `/tm [@player] icon` (default icon 1); if `markCustomers` (default on) and in a party (not raid), each of up to 4 other members gets a distinct other icon in fixed order 1-8. Clear variant uses 0. Must run from secure buttons (buttons live in the UI files) because marking is protected and existing marks are hidden from addons.

## 35. Advertisement, book link, posting
**Player:** Advertise menu, `/ench ad <where>`, two key bindings (Trade, Yell).
**Text:** if `adFromFavorites` (default on) and favorites exist: "Slot: bonus, bonus | Slot: ..." plus tail after a dash; else the free-text ad template.
- Slot order: chest, cloak, bracer, gloves, boots, shield, weapon, 2h, necklace, off-hand, ring, shoulder, legs, head, other, then unknown alphabetically.
- Famous enchants are shown by name (Insight, Recovery, Revelation, Crusader, Fiery, Icy Chill, Lifestealing, Unholy, Demonslaying, the Beastslayer and Elemental Slayer ones); vague bonuses (empty, Proc, Slow, Heal) use the name.
- Shorten Stamina/Stam->Sta, Add. Damage->Dmg, slight/minor speed->Speed. Within a slot merge same-number one-word stats ("+5 Str/Sta/Int", order Str, Agi, Sta, Int, Spi) and school powers ("+N Holy/Arcane/... Power"); biggest first, then named effects alphabetically, duplicates removed.
- Length budget: 255 minus book link, tail, doubled pipes, 4 for "LFW " and 12 for a city placeholder; if too long, drop entries from the end and append the "and much more" text.
**Line:** optional "LFW " (`adLFW`), then the book link, then text; any typed `{book}` removed; `{mytown}` replaced; lone pipes doubled (real escape codes preserved). Empty -> message; no link -> warn but post; over 255 -> refuse with how many characters too long.
**Posting targets:** say, yell, party, guild, raid, channel number, trade (by `GetChannelName("Trade")`, else first channel starting with "trade"); none -> insert into open chat box (`ChatEdit_InsertLink`) or `ChatFrame_OpenChat`. Send via `SendChatMessage` / `C_ChatInfo.SendChatMessage`.
**Menus** (book, advert, recipe link): Say, Yell, Guild, Party, Raid (greyed when unavailable; Guild always greyed for the book because the link does not open there), then every joined channel not disabled. Book menu also whisper selected / chat box; recipe menu also "Add to shopping list".

## 36. Settings (name: default, meaning)
scale 1; opacity 0.96; locked false; theme "purple"; opacityAwayOn false; opacityAway 0.5; escKeepsMini false; escIgnore false (window behaviour, UI).
chatHints true. showGeneral true (list unspecific requests). sound true (request cue). joinSound true. tradeSound true. soundVolume nil=100. lifetime 10 (min).
channel/say/yell/whisper true (sources). popup true (Work). popupOpen false. popupSeconds 20.
tradeBar true; tradeBarCount 5; tradeBarCollapsed nil.
autoFill false; autoAddAsked false; jobFromTrade true; answerCommands false; markIcon 1; markCustomers nil=on.
autoInvite true ("inv" whisper); autoInviteRequests nil=off; autoInviteFavoritesOnly off; autoInviteGeneral off; skipOtherTowns off; warnNoMatch nil=on.
autoAcceptInvites false; acceptOnlyClients true.
inviteWhisper true; thanks true; greetingBook nil=on.
adFromFavorites true; adLFW off.
townFilter "off"; whoLookup false; hideOtherTowns true; minLevelOn false; minLevel 60.
hlInvite true; hlLine true; hlLineAlpha 0.35; hlColor 1; hlTextColor 1; hlBlock 14; hlIcon 14.
mageOn nil=on; mageAutoInvite off; mageConjureInvite off; mageOff {}; mageConjureOff {}.
deTooltip true (disenchant, other scope).
Outside `settings`: `alert` true (chat alert for matches).

## 37. Message templates (purpose and placeholders)
All editable; every one accepts `{name}`, `{book}`, `{mytown}` (current/chosen city). Empty template generally disables that message.
| Key | Purpose | Extra placeholders |
|---|---|---|
| greeting | introduce yourself; conditional question segment | `{ask:question}` |
| closing | ask to trade mats once grouped | |
| msgOrder | order recap line | `{order}` |
| msgMats | total materials line | `{mats}` |
| msgMissing | materials still lacking | `{missing}` |
| msgReceived | materials received so far | `{received}` |
| msgBook | share everything you can enchant | `{book}` |
| msgRecipe | one enchant and its mats | `{recipe}`, `{mats}` |
| msgNoMats | filler when a recipe has none | |
| msgFastMissing | trade bar request for lacking mats | `{missing}`, `{enchant}` |
| msgInvite | say the invite is coming, trade mats | |
| msgMageInvite | portal invite, tips note | `{dest}` |
| msgMageFood | food/water invite | `{item}` |
| msgOtherCity | you are elsewhere, invite them over | `{town}` |
| msgPartial | can only do part of the request | `{missing}`, `{enchant}` |
| msgThanks | thank for tip | |
| msgCommands | how to use `!` commands | |
| msgCommandNone | command not understood | |
| msgDidYouMean | several candidates | `{list}`, `{more}` |
| msgLoading | retry shortly | |
| msgAdvert | manual ad (default is a sample enchant list with "your mats, tips welcome") | |
| msgAdvertTail / msgAdvertMore | ad ending / truncation filler | |

`/ench greeting <text>` and `/ench closing <text>` set or show those two.

## 38. Chat highlight of auto-invite requests
**Player:** the original chat line of a request that would be auto-invited gets a colour block, a star icon (raid target 1) and a coloured bar behind the whole line.
**Trigger:** `ChatFrame_AddMessageEventFilter` on the four public/whisper events.
**Rules:** same checks as auto-invite (side-effect free, under pcall, secret-value guard). Colour choices: Green, Yellow, Orange, Red, Pink, Purple, Cyan, White. Text colour choices: Default, White, Black, Yellow, Cyan, Green, Orange, Red (dark colour only with the bar). Block size and icon size 0 hides them.
**Bar:** invisible marker texture at line start; every 0.1 s scan visible chat frames' font strings (`visibleLines`, else regions, else `FontStringContainer`), draw a background texture behind marked lines, clipped to the frame, following line alpha. If a marked line is never found within 3 s, fall back to coloured text and hint. `/ench hltest` injects sample lines; `/ench hldebug` reports per frame.

## 39. Sounds
Cues: request, join, trade. Priority: custom file `Sounds\<cue>.ogg` then `.mp3`; saved sound file ID; saved sound kit (defaults request 5958 goblin greeting, join 7194 peon greeting); fallback `SOUNDKIT` (join READY_CHECK; trade AUCTION_WINDOW_OPEN / IG_CHARACTER_INFO_OPEN / READY_CHECK; else TELL_MESSAGE).
**Volume:** 100 -> Master channel; 0 -> muted; in between -> save `Sound_DialogVolume`, set it to the fraction, play on Dialog, restore after 6 s (token so only the latest restores) and on logout; if `Sound_EnableDialog` is 0 use Master. CVars via `C_CVar` or legacy.
**Commands:** `/ench sound test` (request, join at 2.5 s, trade at 5 s); `/ench sound <cue> <fileID | kit N | goblin (5958) | goblin2 (5964) | reset>`; otherwise usage text. New files need a full client restart.

## 40. Slash command `/ench`
(empty) toggle window; `settings`/`options`; `scan`; `shop`; `dedebug`; `town [off|auto|org|uc|tb|sw|if|darn]`; `whotest <name>`; `whodebug`; `news`; `list` (craftable from bags, sorted by count); `all` (also missing mats); `alert` (toggle match alerts); `sound ...`; `work` (toggle Work, fires `WORKMODE`); `dev`, `dev stock`, `dev trade <INVTYPE_...|off>`; `trigger ...`; `test <text>` (run as a fake request from a test player, never invites, skips source and town-hiding filters); `hltest`; `hldebug`; `linkdebug` (show saved and fresh book link and ad line, pipes made visible, line count); `greeting`; `closing`; `gold [reset]`; `portal <text>`; `match <text>` (dry run: enchant word, request word, slots, town, matches and method); `book [where]`; `ad|advert <where>`; `effects [name|all]`; `received` (per-customer have/need); `job <name>` (force start a job); `minimap` (toggle button); anything else prints help.

## 41. Key bindings and addon compartment
Two bindings under AddOns: post ad to Trade, post ad as Yell (global functions). Compartment entry (defined in UI): left click window, right click settings, tooltip.

## 42. Developer mode
`/ench dev` swaps the recipe cache in memory with sample recipes (IDs 900000+, materials by name with made-up IDs 990000+, skill 300/300, 172 entries), restored on toggle-off and before saving; removes dev IDs from favorites and shopping on exit; blocks scanning. `dev stock` pretends 999 of each sample material; `dev trade <equipLoc>` shows the trade bar without a trade (unknown types list the valid ones).

## 43. Saved data (`Enchanting4EverDB`)
- `minimap {angle, hide}`; `ignoredPlayers {author=true}`; `ignoreWords[]`; `triggerWords[]`; `sounds {cue=fileID}`; `soundKits {cue=kitID}`; `layout`, `windowSize` (UI); `popupPos {point, relPoint, x, y}`; `alert`; `askMerged`; `greeting`, `closing`, all `msg*`; `settings {}`.
- `chars["Name-Realm"]`: `recipes {[id]={name, reagents[{itemID,count}]}}`, `skill {level,max}`, `bookLink`, `recipesStale`, `favorites {[id]=true}`, `limits {[id]={off}|{left}}`, `jobs[]` (active leads, whole lead tables), `gold {total, log[{name,copper,time,id,casts{[recipeID]=n},theirMats{[itemID]=n},gross?,mats?}]}`, `paymentID`, `shopping` (other scope).

## 44. Client workarounds (summary)
- `issecretvalue` checks on chat text/author, names, links, zone text, inviter, GetText results.
- `pcall` around optional events, menu tags, trade APIs, spell link, book link, OpenTradeSkill, CraftEnchant, DoEmote, SendWho, channel list, button SetEnabled, line painting.
- Dual API fallbacks (`C_*` vs legacy) for chat send, CVars, items, invites, spells, chat filters.
- Secure buttons for /who and raid marks; never modify them in combat.
- Capture trade partner name before completion.
- `xpcall` + `geterrorhandler` per event-bus listener.

## 45. Edge cases and bugs
Guarded: own messages; ignored players; active customers not re-listed; item names not requests; link names exact enchant; wrong tier/value/slot never suggested; typos; full party / non-leader; 60 s invite repeat; /who spam and hijacked results; long messages and links; pipe escaping; loading item data; Dialog volume restore; dev data never saved.

Weaknesses observed (the new addon should fix):
1. A repeat request from a prospect replaces the lead, losing manual order, messaged/invited flags, warnings and `inviteTime` (so auto-invite can fire again inside 60 s). An "inv ... pls + enchant" whisper can invite twice.
2. No cooldown/dedupe on repeated identical posts: re-alert, re-sound, re-popup.
3. A mage request that is rejected (cannot make it) still swallows the message, so an enchant request in the same text is lost.
4. Slot words "oh", "back", "hands" cause false positives.
5. Trade bar ignores the one-hand-only restriction and can-do limits; already-done ordered enchants stay listed.
6. `GetTime()`-based fields (inviteTime, time) persist in saved jobs; after a reboot a restored customer's stale inviteTime may block "inv" invites (inferred).
7. Every trade with money is counted as income, hence manual edit/remove.
8. /who and chat parsing depend on English wording; request/offer keywords are English only (trigger words are the workaround).
9. `NoteMentions` fires `ORDER` with no lead argument.

---

## Feature list
1. Startup, per-character data, migrations
2. Print/hint control
3. Recipe scanning and change report
4. Recipe helpers (slot, rank, craftable, names, BoP, links)
5. Favorites
6. Can-do switch and craft limits
7. Chat source listening and toggles
8. Text normalisation, aliases, typos, Cyrillic
9. Request recognition and lead creation
10. Recipe matching (links, slot+effect, effect, loose, tier, slot)
11. Value matching
12. Custom trigger words
13. Ignore words
14. Town filter and other-city detection
15. Automatic invite on request
16. "inv" whisper invite
17. Check-then-invite with no-match warning and level block
18. Invite whisper and partial-coverage notice
19. /who city and level lookup with secure cover button
20. Party join/leave job tracking, finish
21. Mention ("asked") tracking and auto-add
22. `!` whisper commands
23. Order management and materials accounting
24. Order / mats / received / book / recipe whispers with splitting
25. Trade window tracking and job-from-trade
26. Thank-you (emote and whisper)
27. Gold tracking and session rate
28. Payments panel (edit, remove, net)
29. Trade bar fast enchant
30. Mage portals
31. Mage food and water
32. Request popups
33. Player right-click menu
34. Ignore players, manual clients, expiry
35. Auto-accept party invites
36. Raid mark macros
37. Advertisement builder and posting
38. Book link and channel menus
39. Editable message templates
40. Chat line highlight
41. Sound cues and volume
42. Slash commands
43. Key bindings and compartment
44. Developer mode
45. Diagnostics commands (match, test, portal, linkdebug, hl*, who*, received)

## Not understood / not confirmed
- Whether `UNIT_SPELLCAST_SUCCEEDED` for a trade-slot enchant fires before the trade-complete message while `TradeFrame` is still shown (done counting and limits depend on it).
- Whether `C_TradeSkillUI.CraftEnchant` works with the Enchanting window closed on this client; it is only pcall-guarded.
- Whether `Sound_DialogVolume`, `ChatFrame_AddMessageEventFilter` and the chat line internals behave as assumed on client 16001 (the code has fallbacks for some).
- Exact output of `ns.RecipeShort` (other scope) drives value matching and ad merging.
- Use of DB keys `layout`/`windowSize`, mark button states ("re-mark"), minimap button and compartment are UI-owned.
- `CHANGELOG.md` and `WhatsNew.lua` were not analysed. `Sounds/` ships only a readme (no audio files).
- Nothing was run in game; all behaviour is from static reading.
