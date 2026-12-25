# AutoNod 1.5.1: behaviour spec (MIT, client "Forever", Interface 16001)

## 1. Prompts handled

Fixed groups, each a player toggle. All are answered by pressing the popup's first button.

| Purpose | StaticPopup `which` | Default |
|---|---|---|
| Replace an enchant (own item, or in trade) | `REPLACE_ENCHANT`, `TRADE_REPLACE_ENCHANT` | on |
| Enchant or action will soulbind the item | `BIND_ENCHANT`, `ACTION_WILL_BIND_ITEM` | on |
| Equip binds | `EQUIP_BIND` | off |
| Loot binds | `LOOT_BIND` | off |
| Use binds | `USE_BIND` | off |
| Confirm a loot roll on a bind-on-pickup item | `CONFIRM_LOOT_ROLL` | off |
| Replace enchant from the profession window (protected) | `REPLACE_TRADESKILL_ENCHANT` | player's key, on |

Delete, abandon quest, death, hearth binding, trade and gold dialogs are deliberately not in the fixed list. There is no dedicated sell or buyback feature.

**Learning list.** Every other popup that appears is remembered (up to 150; oldest unticked dropped first) with its text, count and last-seen time. Text comes from the popup definition with placeholders blanked, so no player names are stored. The player ticks those to be auto-confirmed (all unticked by default). Entries carry display-only notes (needs typing, money, deletion, lost progress, dangerous) and a category.

**Confirm all** (default off; turning it on asks in the add-on's own window, never a StaticPopup). Clicks button1 of every popup, ticked or not, including deletions and gold. It skips popups with no definition or no visible button1, a button1 labelled Cancel or No (definition or live text), an edit box, money input or dropdown, or a disabled button (typed confirmation, countdown).

## 2. Detection and confirmation

- Detection: `hooksecurefunc("StaticPopup_Show", ...)`, installed on `ADDON_LOADED`. No item events, no OnShow scanning.
- It acts one frame later (`C_Timer.After(0)`), once the dialog is set up.
- Before clicking: Shift not held; `StaticPopup_Visible(which)` returns a frame whose `.which` still matches (frames get reused).
- Click: `StaticPopup_OnClick(dialog, 1)`. It never calls `ReplaceEnchant`, `ConfirmLootSlot`, `EquipPendingItem`, `ConfirmBindOnUse` or similar; Blizzard's own accept handler does the work.
- Button lookup: `dialog:GetButton1()`, falling back to the global `<frameName>Button1` for legacy frames.

**Protected dialogs** are never clicked by code (`ReplaceTradeskillEnchant` raises `ADDON_ACTION_BLOCKED`). Instead:
- A hidden button using `SecureActionButtonTemplate`, type `click`, registered for down and up, gets `clickbutton` set to the dialog's button1.
- `SetOverrideBindingClick` maps the chosen key (default Space; modifier chords allowed, Escape refused) to it, with priority.
- The binding is removed when the dialog hides, on `PLAYER_REGEN_DISABLED`, or when the option is turned off; if in lockdown, on `PLAYER_REGEN_ENABLED`. It is never bound in combat.
- `PreClick`/`PostClick` only read state, to count a press when the dialog actually closed.

**Self-learning protection.** If `ADDON_ACTION_BLOCKED` or `ADDON_ACTION_FORBIDDEN` fires while it clicks a learned popup, that entry is marked protected, unticked, and can only be opted into the key.

**Forever notes.** Dialog names and behaviour were taken from the 1.60.1 UI source. Some popups (logout countdown) have no button1, yet clicking index 1 would still run their accept action. The generic confirmation popup sets its button label on show, hence the live label check.

## 3. Strom.lua

Not a game feature. It is the custom UI kit: colours, font, rounded shapes, animations and widgets (checks, switches, list rows, tiles, search field, key cap) used by the options window, key hint and toast. A re-implementation can skip it.

## 4. Options, feedback, limits

| Option | Default |
|---|---|
| Six prompt groups | as above |
| Key for protected dialogs, and which key | on, Space |
| Chat line per confirmation | on |
| Toast | on |
| Toast position (drag, or reset to popup location) | popup location |
| Confirm all | off |
| Learned entry tick / key tick | off |
| Debug trace of every popup | off |
| Minimap button | shown |

Also: reset to defaults (keeps the list and statistics, clears ticks), clear unticked entries, slash command `/autonod` with per-group toggles. Statistics: prompts shown, confirmations, today's count, top three, estimated time saved (2 s each).

- **Toast:** small pill naming the confirmed prompt, where the popup was (or the saved spot), about 2 s with fade; newest replaces old; click-through. Not shown for key presses.
- **Key hint:** pulsing arrow, key cap and "yes" label below the protected dialog's button.
- **Suspend modifier:** Shift held when the click would happen.
- **Exclusions and limits:** none for combat (except the key), instance or group. No item quality, value or item-type checks at all; epics are confirmed like anything else.

## 5. Risks and limitations

- The profession-window enchant replace cannot be automated; only a hardware key press works, and not in combat.
- Confirm all is risky by design (deleting, gold, other add-ons' dialogs). One popup's button1 disables an add-on and reloads; another permits dangerous scripts. These get warnings but are not excluded if their button1 passes the checks.
- Only learned entries detect blocked clicks; fixed groups do not.
- The bundled font lacks Cyrillic, Hangul and Han, so game font is used there.
- Observation from reading the code: fixed-group clicks do not check whether the button is shown or enabled, and the group toggle is not rechecked after the one-frame delay. A re-implementation should do both.
