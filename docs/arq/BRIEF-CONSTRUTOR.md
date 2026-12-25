# Builder brief (common to every builder)

Encantador is a World of Warcraft add-on for the "Forever" client (Interface 16001: modern retail-style API such as `C_Container`, `C_Item`, `C_TradeSkillUI`, `C_AuctionHouse`, `C_ChatInfo`, on Classic-era content). One add-on for enchanting and disenchanting. The bar is excellence and bug-proof code: the owner tests in game only at the very end, so everything must be proven by offline tests first.

## Read first, in this order
1. `docs/ARQUITETURA.md`: code rules 1-14. The ones builders break most often:
   - File header: `local ADDON, NS = ...; NS = NS or _G.EncantadorNS or {}; _G.EncantadorNS = NS`. One module table per file (`NS.Name`).
   - Game events only through `NS.On(event, fn)` (handler receives `event, ...`). Timers only through `NS.After`, `NS.Ticker`, `NS.Debounce`. Signals through `NS.Emit/NS.Listen` (listener receives `signal, ...`).
   - Saved data only through `NS.Defaults(section, values, perChar)` at file load and `NS.DB()` / `NS.Char()` at RUN time (never at file load). Declare only the keys your module owns; several modules may add keys to the same section.
   - Every game API call is guarded: existence check + `pcall`. Anything the game returned is checked with `NS.IsSecret` before it is compared, concatenated or used as a table key.
   - Protected actions (casting, trading, targeting, inviting through secure paths, raid marks, /who) happen only from a player click on a secure button; secure attributes are set only out of combat.
   - Player names on Forever have a space ("First Last"). Compare names only with `NS.SameName` or the customer key of `NS.People`.
   - Text shown to the player is Portuguese with accents in the code, with English registered through `NS.Locale.Add({ [pt] = en })` and shown through `NS.T`. Text sent to OTHER players (whispers, ads) is English by default and editable.
   - Money is copper; show it with `NS.Money`.
   - Lua 5.1 only (no `goto`, no integer division, no bit operators). NEVER assign to a for-loop variable: the tests run on Lua 5.5, where that is an error.
   - No external libraries. Nothing (code, text, tables) copied from any other add-on: work only from the documents of this project.
2. `Core.lua`: the API you build on.
3. `tests/mock.lua`: the fake game client used by tests (the header explains `T.load`, `T.fire`, `T.advance`, `T.flush`, `T.item`, `T.put`, `T.answer`, `T.sent`, `T.printed`, `T.combat`, `T.SECRET`, the asserts and `T.done`). Look at `tests/t_scan.lua` for an example of faking a game API at the top of a test file.
4. The conventions at the top of `docs/arq/10-base.md`, then the spec sections named in your task. `docs/spec/*.md` are behaviour notes of older add-ons: background only, read a part only when a rule in your spec is unclear.

## Ownership
You own only the files named in your task. Do not edit any other file: not `Core.lua`, not `tests/mock.lua`, not the docs, not another module. Do not run git commands that change anything. Other builders are writing other files in the same folder at the same time, so a full test run may show failures that are not yours: judge only your own test files.

- A game API missing from `tests/mock.lua`: fake it at the top of YOUR test file, before `T.load`.
- A module of this add-on that is not written yet (or is being rewritten): call it at run time only, exactly as its spec says, behind an existence check (`NS.X and NS.X.Fn`) with a safe fallback; in your tests, either load the real file if it exists and passes, or define a small fake `NS.X` after `T.load`.
- Something you need changed in `Core.lua`, `tests/mock.lua` or another module's spec: do not do it; put it in your report.

## Done means
- Every public function in your spec sections exists with the exact name, arguments and return shape; every rule, setting key and failure mode is implemented; every "Tests." bullet is covered by a check, plus corrupted saved data (wrong types never raise) and secret values where the game supplies the data.
- From the project folder: `python -I tests/run.py . <your test files>` ends OK.
- `python tools/luacheck.py <your lua and test files>` OK; `python tools/escapes.py <your lua files>` reports 0; `python tools/globals.py <your lua files>` lists only real game API globals (check each one exists in a modern client; guard the doubtful ones).

## Report (your final message, plain text, under 400 words)
Files with line counts; number of checks per test file; every deviation from the spec and why; requests for `Core.lua` / `tests/mock.lua` / other modules; anything about the real client you could not verify. If the task is beyond what you can do well, answer `ESCALAR: <reason>` instead of delivering something weak.
