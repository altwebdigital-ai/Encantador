# 40 - Customer service

Covers, in load order: `Svc/People.lua` (`NS.People`), `Svc/City.lua` (`NS.City`), `Svc/Match.lua` (`NS.Match`), `Svc/Msg.lua` (`NS.Msg`), `Svc/Orders.lua` (`NS.Orders`), `Svc/Group.lua` (`NS.Group`), `Svc/Who.lua` (`NS.Who`), `Svc/Chat.lua` (`NS.Chat`), `Svc/Answers.lua` (`NS.Answers`), `Svc/Mage.lua` (`NS.Mage`), `Svc/Ledger.lua` (`NS.Ledger`), `Svc/Trade.lua` (`NS.Trade`), `Svc/Stats.lua` (`NS.Stats`), `Svc/Log.lua` (`NS.Log`), `Svc/Ads.lua` (`NS.Ads`), `Svc/Mark.lua` (`NS.Mark`), `Svc/Menu.lua` (`NS.Menu`), `Svc/Highlight.lua` (`NS.Highlight`), `Svc/Relay.lua` (`NS.Relay`).

Conventions: see the top of `10-base.md`. All cross-module calls happen at run time, never at file load.

## 0. Shared rules

**0.1 One customer key.** `People.Key(name)`: full chat name, realm suffix removed, spaces collapsed, `Vocab.Lower`. Forever names are "First Last"; `UnitName` gives only the first name, `GetUnitName(unit, true)` the full one. Everything saved uses the key; `name` keeps the text to display and to whisper.

**0.2 Work mode** (one switch replaces E4E "Work" and PE "Work While Closed"). `estado.mode` (char):
- `"sempre"` (default): requests pop up and allowed automations run even with the window closed.
- `"janela"`: only while the main window is shown and not minimised.
- `"desligado"`: requests are only listed silently and counted; nothing automatic.
`Chat.Working()` answers with this rule and is also false inside instances unless `svc.inInstance`. `estado.autoInvite` (char, default false) and `estado.pause` (char, default false: stops every invite made by the add-on, including invite words) are separate. Changing any of the three emits `TRABALHO`. On a fresh login with `mode = "sempre"` and `autoInvite` on, print one line reminding that auto invite is active.

**0.3 Nothing automatic without a switch.** Automatic whispers and invites need `Chat.Working()` and their own option. Manual buttons always work.

**0.4 Hardware events.** SAY, YELL and CHANNEL lines, `/who`, raid marks and casts happen only inside a click/key. WHISPER/PARTY/RAID/GUILD may be sent from code.

**0.5 Own lines.** A chat line is mine if the GUID equals `UnitGUID("player")`, or the key equals my full-name key, or (party/raid only) its text was sent by `Msg` in the last 300 s. Own lines never create requests or answers.

---

## 1. Svc/People.lua - `NS.People`

**Purpose.** Names and the ignore list.

**API**
- `People.Key(name) -> key or nil`; `People.Display(name) -> "First Last"` capitalised; `People.First(name) -> "First"`.
- `People.UnitFull(unit) -> name or nil`: `GetUnitName(unit, true)` with the realm separator normalised; nil for secret values.
- `People.Same(a, b) -> bool`: equal keys; or one is a single word equal to the first word of the other (units without surname).
- `People.Me() -> key`.
- `People.Ignored(name) -> bool, source` (`"lista"`, `"temporario"`, `"global"`).
- `People.Ignore(name, permanent)`, `People.Unignore(name)`, `People.IgnoredList() -> rows`, `People.SetIgnoredText(text)` (comma list editor), `People.ClearTemp()`.
- `People.GlobalInfo() -> { installed, count, names }` (Global Ignore List add-on: reads `GlobalIgnoreDB.ignoreList/typeList`, refreshed every 60 s, `pcall`).
- `People.Whisper(name)`: opens the chat box to whisper: `ChatFrameUtil.SendTell`, else `ChatFrame_SendTell`, else opens "/w Name ". (Helpers first: "/w First Last text" would be misread.)

**Rules.** Buttons "Ignorar" use `people.permanent`: false -> temporary (until the next fresh login, kept on /reload), true -> permanent. Ignoring removes the player's open request if it has no work started; active orders stay. Ignoring yourself is refused. Name length capped at 48 characters in every edit box.

**Settings / saved** (`people`): `permanent` false; `useGlobal` false; `ignored` {} map key -> { name, t }; `temp` {} same shape.

**Tests.** "Ana Maria-Forever" and "ana  maria" same key; `Same("Ana", "Ana Maria")` true, `Same("Ana Lu", "Ana Maria")` false; temp list cleared on initial login, not on reload; permanent switch.

---

## 2. Svc/City.lua - `NS.City`

**Purpose.** Where I am, which town a message talks about, whether a customer is elsewhere.

**API**
- `City.Mine() -> townKey or nil`: `svc.town` = `"off"` nil; `"auto"` the capital I am in, else the last one I was in; or a fixed key.
- `City.Here() -> townKey or nil` (by `C_Map.GetBestMapForUnit` mapID or `C_Map.GetAreaInfo(areaID)` = `GetRealZoneText()`), `City.Last() -> townKey`.
- `City.InText(normalizedText) -> { townKey = true }`; `City.Name(key) -> localised name`.
- `City.Elsewhere(order or read) -> townKey or nil`: the message names towns and none is mine; else a `/who` zone is known, is a capital and is not mine. Without a chosen town compares with `Here()`; outside a capital and with no choice: nil.
- `City.Location() -> "Subzone, Zone"`; `City.Pin() -> map pin link or location text`.

**Rules.** Events `PLAYER_ENTERING_WORLD`, `ZONE_CHANGED_NEW_AREA`, `ZONE_CHANGED`, `ZONE_CHANGED_INDOORS` (debounce 1 s) update `estado.city` (char). On arrival: if a filter word of the player would match the name of the town he is in, warn once. `Pin` sets the user waypoint (`CanSetUserWaypointOnMap`, `SetUserWaypoint`, `GetUserWaypointHyperlink`) and restores the previous waypoint 1 s later; any failure -> location text. Only same-faction towns are used by the generated town filter.

**Settings**: `svc.town` "off" (off, auto, org, uc, tb, sw, if, darn).

**Tests.** "lf enchanter if you can" names no town; "ench in if" names Ironforge; auto town keeps the last capital after leaving; pin failure returns text.

---

## 3. Svc/Match.lua - `NS.Match`

**Purpose.** Turns text into enchants. The single reader used by requests, mentions, questions, commands, triggers and the test page.

**API**
- `Match.Normalize(text) -> " words "`.
- `Match.Read(text, opts) -> read`; `opts = { assumeEnchant = bool }`.
  `read = { ids = { spellID, ... }, sure = { [id] = true }, how = { [id] = "link"|"nome"|"valor"|"atributo"|"solto" }, maybe = { id, ... }, unlearned = { id, ... }, slots = { slotKey = true }, openSlots = { slotKey = true }, numbers = { n, ... }, hasEnchant, hasRequest, isOffer, question = bool, towns = {...}, unknownLink = bool }`
  `ids` are learned recipes; `openSlots` = named slots that no id covers (used for "parcial").
- `Match.Resolve(query) -> { id, ... } , how`: typed or whispered name; exact name first, then `Read` with `assumeEnchant`.
- `Match.Search(text, limit, learnedOnly) -> { id, ... }`: suggestion dropdown (substring on name + short, then word match).
- `Match.Compile(word, kind) -> compiled or nil, problem`; `kind` = `"filtro"|"gatilho"|"convite"`; `Match.Find(text, compiled) -> from, to, insideWord`.
- `Match.Generated() -> { unlearned = { phrases, enchants, crafts }, learned = { phrases, covered }, fav = { [id] = phrases } }` for the words page.
- `Match.Phrases(id) -> { sure = {...}, alone = {...} }`.
- `Match.Rebuild()`.

**3.1 Normalisation, in order**
1. `Vocab.Lower`; cut at 500 characters.
2. Remember links (`enchant:ID`, `spell:ID`, `trade:`, `item:ID`), then remove colour codes, icons and link codes; keep the link's visible label except for item links whose label is not a formula/enchant. A second view keeps all labels ("enchant for [Item]").
3. Drop apostrophes; `+` before a digit dropped; other punctuation -> space, but `!` and `?` are recorded as flags; part separators (`,` `;` `/` `&` and the words and, or) become the token `|`.
4. Split number+letters when the letters are a known alias ("30sp", "7stam"); keep `1h`, `2h`, `mp5`.
5. Fix typos, join pairs, apply aliases (packs included), tier and slot canon. Result tokens have a class: slot, stat, tier, number, effect word, filler, separator, other.
6. Spelling help: an unknown word of 6+ letters one edit away (missing, extra, wrong, swapped letter) from exactly one vocabulary word is corrected; a trailing plural `s` is tolerated. "demons"/"beast" never become the slayer enchants without "slay".
7. Remove `Vocab.NOT_ENCHANT` phrases.

**3.2 Phrase index** (rebuilt on `RECEITAS`, debounce 0.5 s, sliced 40 recipes per frame). For every catalogue recipe (learned or not), with S slot token(s), E effect tokens, C effect without tier, V value, W stat words:
- strong: `S E`, `E S`, `S V W`, `V W S`, `S W V`, `W V S`;
- alone: `E` when it is distinctive (unique in the catalogue and its last word is not a plain stat or an everyday word: speed haste dodge mining fishing riding mana armor strength ... ; "mana regeneration" is allowed); `V W` when exactly one recipe gives that amount;
- loose: `S C`, `C S`, `S W`, `W S`.
Weapon recipes accept slot `weapon` and also `2h`, unless the description says one-handed only; `2h` recipes accept `2h`, and `weapon` only as loose. Recipes of slot `other` (rods, oils, wands): full name, name without of/the, both word orders of "X of Y".

**3.3 Reading**
1. Links to enchants or formulas: exactly those ids; learned -> `ids` sure "link"; unlearned -> `unlearned`; unknown -> `unknownLink`. If any enchant link exists nothing else is read.
2. Scan tokens left to right; at each position take the longest phrase (fillers skipped, never across `|`). Strong and alone -> candidate; loose -> `maybe`.
3. One slot, many stats ("stam and agi bracer") and one stat, many slots ("stam on bracer and chest"): a part that has only a stat or only a slot borrows the missing half from the previous part; result is `maybe` unless exactly one recipe fits.
4. **Tier check**: an explicit tier next to the stat that differs from the recipe's tier rejects it. No tier named and several tiers exist -> all go to `maybe`, best learned first.
5. **Value check**: a number next to the stat must equal the recipe's value when the value is known; a recipe whose value is not loaded yet stays `maybe`. Numbers explained by one part do not reject other parts. An amount above the best learned one of that stat and slot -> `unlearned`; an amount no recipe gives -> ignored.
6. **Slot check**: if slots are named, a candidate of another slot is dropped (2h accepts weapon as in 3.2).
7. Same phrase for learned and unlearned recipes -> learned ones, not sure. Only unlearned -> `unlearned`.
8. `sure[id]` = strong/alone/link and the only candidate for its phrase. Without enchant word (and without `assumeEnchant`) loose matches are ignored.
9. `slots` = named slots plus slots of ids; `openSlots`.
10. `hasEnchant`: enchant word, trigger word, or enchant link. `hasRequest`: request word/phrase, trigger word, or `?`. `isOffer`: offer phrase.

**3.4 Word syntax of the player's lists**: plain text = substring; `[x]` whole word; `*` anything; `#` a number; `^` start; `$` end; `%` makes the next symbol literal; one space matches several. Filters match anywhere; triggers only at a word start (a hit inside a word is reported as `insideWord` and does not count); invite words are whole words. Compiled to a Lua pattern with everything else escaped and always run in `pcall`; an invalid word is skipped and shown in red in the editor (never an error per message). Compiled words are cached until the list changes.

**Settings** (`words`, shared with Chat): `aliases` {} map word -> replacement (player's own dictionary; replaces PE's language-pack add-ons).

**Failure modes.** No recipes read: `Read` still gives flags and slots; ids empty. Description loading: values nil, matched by name only; index is rebuilt when they arrive.

**Tests** (at least): "lf ench 30 spell dmg 1 hander"; "+7 stam chest"; "stam chest +7"; "inf stam bracer"; "mjr stam chest" is not plain Stamina; "fiery"; "demon slaying wep"; "agi cloak and stam bracer" -> 2 ids; "stam on bracer and chest"; "crusader aura" -> none; "back to back" -> no slot; "sup int oh" offhand; formula link; unlearned "+25 agi 2h" -> unlearned; amount no one gives ignored; typo "crusadr"; Cyrillic text does not raise; 2000 random bytes do not raise; word syntax cases incl. "100%", "[all]", "^lf*ench", broken "[".

---

## 4. Svc/Msg.lua - `NS.Msg`

**Purpose.** Message templates, placeholders, splitting, the ordered send queue.

**API**
- `Msg.Get(key) -> text` (player's text, or default when never edited; "" = that message is off).
- `Msg.Set(key, text)`, `Msg.Reset(key or nil)`, `Msg.Keys() -> { { key, group, title, when, tags = {...} }, ... }`.
- `Msg.Fill(text, vars) -> text, missingTags`; `Msg.Preview(key) -> { lines }` with sample values.
- `Msg.Send(key, target, vars, opts) -> bool, reason`; `target = { name = } | "GRUPO" | "GUILDA"`; `opts = { auto = bool, delay, route = "sussurro"|"grupo"|"auto", prefix }`.
- `Msg.Say(target, lines, opts)`: already built lines. `Msg.List(title, items, opts) -> lines` (material/enchant lists).
- `Msg.Split(text, max) -> { lines }`; `Msg.Links(id)`; `Msg.Mats(list) -> text`.
- `Msg.Post(text, where) -> bool, reason`: SAY/YELL/GUILD/PARTY/RAID/channel number, or `"caixa"` = put into the open chat box. Must be called from a click.
- `Msg.Places() -> { { key, label, enabled }, ... }` for channel menus.
- `Msg.SentByMe(text) -> bool`; `Msg.Length(text) -> bytes after expansion`.
- `Msg.WhisperedRecently(name) -> bool`, `Msg.WhisperCount() -> n in 5 min`.

**4.1 Templates.** Default wording (new, English, editable). Every template accepts the general tags `{name}` `{book}` `{book2}` `{book3}` `{mycity}` `{place}` (subzone, zone) `{pin}`.

| key | when | extra tags | default text |
|---|---|---|---|
| greet | "Mensagem" button with no order yet | `{ask:text}` (kept only when nothing was named) | Hi {name}! I'm an enchanter, happy to help. {ask:Which enchant would you like?} |
| invite | after an invite made by the add-on | | Hi {name}, invite sent! Open trade with me when you're ready. |
| inviteFail | invited player is already in a group | | Hi {name}, you're in another group right now. Whisper me when you're free and I'll enchant for you. |
| full | my group is full | | Sorry {name}, my group is full at the moment. I'll invite you when a spot opens. |
| welcome | customer joined my group | | Welcome, {name}! Open trade whenever you're ready. |
| trade | trade window opened (group chat) | | Trading with {name} now. |
| order | order recap | `{order}` | Your order: {order}. |
| mats | total materials | `{mats}` | Materials needed: {mats}. |
| closing | last line of the recap | | Put your item in the bottom slot of the trade and I'll do the rest. |
| missing | what is still missing | `{missing}` | Still missing: {missing}. |
| received | what arrived | `{received}` | Received so far: {received}. |
| book | profession link | | Here is everything I can enchant: {book} |
| recipe | one enchant | `{enchant}` `{mats}` | {enchant} takes {mats}. |
| noMats | text used when a recipe has no materials | | no materials |
| barMissing | trade bar click without materials | `{enchant}` `{missing}` | For {enchant} I still need {missing}. |
| partial | only part of the request can be done | `{missing}` | I can help, but I don't have an enchant for: {missing}. |
| otherCity | customer is in another town | `{city}` | I'm enchanting in {mycity} and it looks like you're in {city}. Come by if you'd like! |
| thanks | payment received | `{money}` | Thank you, {name}! {money} is very kind. |
| cmdHelp | `!help` | | Whisper me ! plus an enchant, for example !crusader, and I'll tell you the materials. !book shows my whole list. |
| cmdNone | `!` text not understood | | I couldn't find that enchant. My list: {book} |
| cmdMaybe | several candidates | `{list}` `{more}` | Which one do you mean: {list}{more}? |
| cmdOther | known enchant that I cannot do, with alternatives | `{enchant}` `{list}` | I don't have {enchant}. For the same slot I can do: {list}. |
| loading | item names not loaded | | One moment, I'm still loading the names. Please ask me again. |
| specific | default text of a specific trigger | `{enchant}` | Hi {name}! I can do {enchant}, invite on the way. |
| qPrice | asked the price, price known | `{enchant}` `{price}` `{mats}` | {enchant} is {price} plus materials ({mats}). |
| qCan | asked if I can, no price set | `{enchant}` `{mats}` | Yes, I can do {enchant}. Materials: {mats}. |
| qFree | asked the price, none set | `{enchant}` `{mats}` | No fixed price for {enchant}, tips are up to you. Materials: {mats}. |
| qMats | asked the materials | `{enchant}` `{mats}` | {enchant} takes {mats}. |
| qNotLearned | I have not learned it | `{enchant}` | I haven't learned {enchant} yet, sorry. My list: {book} |
| qNoBop | bind-on-pickup material missing | `{enchant}` `{missing}` | I'm out of {missing} for {enchant} right now, sorry. |
| qUnknown | question without a clear enchant | | Which enchant do you have in mind? My list: {book} |
| qUnknownPrice | same, with a standard price | `{price}` | I usually charge {price} plus materials. Which enchant do you need? |
| magePortal | portal invite | `{dest}` | Hi {name}, invite sent for a portal to {dest}. |
| mageFood | food/water invite | `{item}` | Hi {name}, invite sent. I'll make you some {item}. |
| adText | typed advertisement | | Enchanter available! Whisper me your enchant. {book} |
| adTail | end of the generated ad | | whisper me! |
| adMore | when the ad was cut | | and more |

Groups for the editor: Convite, Pedido e materiais, Links e comandos, Perguntas, Pagamento, Mago, Anúncio. Old-style words CUSTOMER, MONEY, ENCHANT, COST, MATS, MISSING, LOCATION, MAPPIN, PROFLINK, PROFLINKALT, PROFLINKALT2 typed or pasted by the player are accepted as synonyms of `{name}` `{money}` `{enchant}` `{price}` `{mats}` `{missing}` `{place}` `{pin}` `{book}` `{book2}` `{book3}` (longest first, whole words, upper case only).

**4.2 Fill.** Values inserted literally (no pattern effects). An unknown `{tag}` stays visible in the preview in red and is removed when sent. `{book}` without a saved link: removed, plus one hint per session. Item names still loading: request, wait up to 2 s, then send; if still missing, auto messages use the English material name from `Mats.Name`, manual ones say "carregando, tente de novo". Never a half list.

**4.3 Building lists.** Item text = link, or plain name with `msg.plainMats`; enchant text = link + short effect in parentheses, or plain with `msg.plainEnchants`; `msg.lower` lower-cases plain text only. A lone `|` in player text is doubled; real link codes are preserved.

**4.4 Split.** Limit 255 bytes, target 240. Prefer breaking between list items (repeat no prefix; next line starts with the same list label), then at a separator, comma, space (not before byte 40). Never inside a link or a UTF-8 character. `msg.onePerLine`: header + one item per line. Items sorted by `Mats.Order`.

**4.5 Routing** `route = "auto"`: `msg.whisperMats` and a name -> whisper; else customer in my group -> RAID or PARTY with "Name: " in front; else whisper; no customer -> group; no group -> refuse "sem para quem mandar".

**4.6 Queue.** Lines to WHISPER/PARTY/RAID/GUILD/INSTANCE go in one ordered queue. Next line when the echo of the previous one arrives (`CHAT_MSG_WHISPER_INFORM` same target, or own GUID in group/guild) or after 2 s. At most 3 lines in a burst, then one each 0.35 s; the burst refills after 1.5 s idle. `ERR_CHAT_PLAYER_NOT_FOUND_S` for the target: drop his remaining lines, mark the order notice "jogador não encontrado". While `C_ChatInfo.InChatMessagingLockdown()` is true: automatic lines wait up to 60 s then drop with a note; manual ones report "o chat está bloqueado agora". Queue cap 60 lines (oldest automatic dropped). SAY/YELL/CHANNEL are sent at once inside the click, one per click.

**4.7 Whisper throttle** (automatic whispers to strangers: invite, inviteFail, full, otherCity, specific, answers). Same person at most once every `msg.gap` minutes (0 = only a 5 s floor); a reply to a direct question or command is exempt from the gap but has its own 4 s floor per sender. Count automatic whispers in a sliding 5 min window; above 60 print one warning (`msg.spamWarn`), above 90 stop automatic whispers until it falls below 60.

**4.8 Commands** (`!`) are in `Answers`.

**Settings** (`msg`): `text` {} (key -> player's text); `plainMats` false; `plainEnchants` false; `lower` false; `onePerLine` false; `whisperMats` false; `shortMoney` true ("12g 50s"; false = full words); `gap` 3 (0,1,2,3,5,10,15,30); `spamWarn` true; `greetBook` true (adds the book line to the greeting).

**Signals.** Emits `MENSAGENS` (template changed). **Tests.** Fill with "%1" in a name; `{ask:}` both ways; synonyms do not touch lower-case words; split of 14 links never cuts a link and each line <= 255; UTF-8 not cut; queue order with late echo; not-found releases the queue; throttle window; empty template not sent; lockdown.

---

## 5. Svc/Orders.lua - `NS.Orders`

**Purpose.** The one customer/order model (E4E leads and jobs + PE work orders).

**Record** (saved in `pedidos.open[key]`, char)
```
{ key, name, n = order number, state = "pedido"|"ativo", source = "chat"|"sussurro"|"grupo"|"troca"|"manual"|"mago"|"relay"|"pergunta",
  text, display, channel, at, seen = bool, manual = bool,
  ids = { spellID, ... }, sure = { [id]=true }, maybe = { id, ... }, asked = { id, ... }, unlearned = { id, ... }, slots = {}, openSlots = {},
  items = { [spellID] = { want, done, auto = bool } }, seq = { spellID, ... },
  custom = { { text, t, done }, ... },
  got = { [itemID]=n }, used = { [itemID]=n }, out = { [itemID]=n },
  paid = copper, spent = copper, pays = { payID, ... },
  invitedAt, invitedBy = "addon"|"manual"|nil, joined = bool, messaged = bool, welcomed = bool, thanked = bool, warned = bool, levelOk = bool,
  town, zone, level, checkedAt, checkFailed = bool, notice = "",
  service = "portal"|"comida"|nil, dest, dishes = {}, specific = triggerIndex|nil,
  folded = bool, log = { { t, k = kind, ... }, ... } }
```
Times are server time (never `GetTime`). `log` kinds: `pedido, convite, entrou, saiu, material, saida, ouro, encanto, meuitem, extra, despesa, nota, fim` with small typed fields (ids, quantities, copper), cap 200 per order.

**API**
- `Orders.Get(key) -> order`; `Orders.Find(name) -> order` (key, then `People.Same` when exactly ONE open order matches); `Orders.List(filter) -> { order, ... }`; `Orders.Count() -> pedidos, ativos, naoVistos`.
- `Orders.Request(info) -> order, isNew, isRepeat` (from Chat/Relay/Mage). `Orders.Ensure(name, source) -> order` (manual, trade, group, menu).
- `Orders.Start(key, why)` -> active; `Orders.Close(key, why)`; `Orders.Remove(key)` (request without work); `Orders.CloseAll(filter)`; `Orders.Seen()`.
- `Orders.Select(key or nil)`, `Orders.Selected() -> order`, `Orders.EnsureTarget() -> order` (selected, else my target if it is a player).
- `Orders.Add(key, id, delta)`, `Orders.Set(key, id, want)`, `Orders.AddRequested(key)`, `Orders.ClearItems(key)`, `Orders.Done(key, id, n)`, `Orders.ToggleDone(key, id)`, `Orders.Progress(order) -> done, total`.
- `Orders.AddCustom(key, text)`, `Orders.RemoveCustom(key, i)`, `Orders.Note(key, entry)`.
- `Orders.Mats(key) -> { list = { { id, need, got, missing }, ... }, extras = { { id, count } }, complete }` for the remaining work.
- `Orders.Receive(key, items)`, `Orders.Consume(key, id, n)`; `Orders.Held(itemID, exceptKey) -> n`.
- `Orders.Mention(author, text, source)`.
- `Orders.Send(key, what)`; `what` = `"recado"` (main button), `"pedido"`, `"materiais"`, `"faltando"`, `"recebido"`, `"encantos"` (short list), `"livro"`.
- `Orders.History(filter) -> { closed, ... }`; `Orders.DeleteHistory(n)`; `Orders.Reopen(n)`.

**Rules**
1. *New request*: one open record per key. If a **request** exists, MERGE: refresh text, time, channel, union ids into `ids` (new message's ids first), keep items typed by hand, invited/messaged flags and notices. `isRepeat` = same normalised text within `svc.dedupe` seconds (60): no alert, no sound, no popup, only the time changes. If the record is **active**: add new ids to `asked`, no popup.
2. `svc.autoFill`: every sure id, or the only id, goes to `items` with want 1, `auto = true`. Any manual change clears `auto` on all lines.
3. *Start* sets active, seen; logs; emits. Reasons: entered my group, gave materials in a trade (`svc.jobFromTrade`), started by hand, trade opened with him when he has items ordered.
4. *Quantities*: `want` 1..99; want <= 0 removes the line; done <= want. `Done` at completion: chat line "X pronto (1/2)", when all: "pedido completo".
5. *Materials*. need = sum over lines of `(want - done) * reagents`. `got` minus `used` minus `out` = held. `missing = max(0, need - held)`. When an enchant is done, `Consume` uses the customer's held materials first, never below zero: what I supplied is recorded in the `encanto` log line as `mine = { [itemID] = n }` (cost for profit).
6. `Held(itemID, exceptKey)`: materials other active customers gave and still need: sum of `min(held, their remaining need)`. The trade bar never spends them for somebody else.
7. *Mentions*: for listed customers, from whisper, say, party, raid: `Match.Read` with `assumeEnchant`; new ids go to `asked`, one chat line. With `svc.autoAsked`: add to items only sure ids not yet ordered, and not if the text is a price question or refusal (how much, price, cost, not, no, don't, n't, cancel).
8. *Leaving the group*: active stays with `joined = false`; thanks fallback (Ledger). *Joining*: request -> active.
9. *Expiry*: every 30 s remove requests with no items typed by hand older than `svc.lifetime` minutes (0 = never), unless selected or being hovered.
10. *Close*: append `fim`, archive to `historico.orders` (only if something happened: items, gold, materials or done > 0; plain requests are dropped), `Shop.RemoveLists` for him, clear his chat log if `log.clearOnClose`, unselect. "Fechar e ignorar" also ignores. `CloseAll` asks for confirmation with the number.
11. *Login*: orders survive /reload and short disconnects. On login, active orders idle for more than `svc.keepHours` (12) are archived with reason "sessão encerrada"; requests older than lifetime dropped; `joined` recomputed from the group.
12. Limits: 100 open requests (oldest without items dropped), history `historico.orders` cap 2000 newest.
13. *Send "recado"*: real (not auto) items -> `"pedido"`; else greeting (+ book line when `msg.greetBook` and a link exists). *"pedido"* = order line + mats line + partial line (if `openSlots`) + closing. *"materiais"*: if nothing arrived: full list; else only what is missing; complete -> "já está tudo aqui" and nothing sent. *"recebido"*: alphabetical list.

**Settings** in `svc`: `autoFill` false; `autoAsked` false; `jobFromTrade` true; `lifetime` 10 (0..60 min); `dedupe` 60 (0..600 s); `keepHours` 12 (1..72); `useTarget` true (Create with an empty name uses my target); `tradeTop` true (partner of the current trade goes to the top); `sort` "novos" ("novos", "nome", "ultima_troca").
Saved: `pedidos` (char): `open` {}, `selected` "", `last` 0. `historico` (account): `orders` {} array of `{ n, char, key, name, at, closed, why, items, custom, paid, spent, got, used, out, log }`, `n` 0.

**Signals.** Emits `PEDIDOS(key)`, `SELECAO(key)`, `PEDIDO_NOVO(key, isRepeat)`. Listens `GRUPO`, `RECEITAS`.

**Tests.** Repeat request keeps typed items and `invitedAt`; two customers sharing a first name -> `Find("Ana")` nil; consume with less than needed records `mine`; Held for two customers; done capped; reload restores; idle archive; merge of ids; mention with "how much for crusader" not added.

---

## 6. Svc/Group.lua - `NS.Group`

**Purpose.** Invites, joins, leaves, welcome, auto-accept.

**API**
- `Group.Invite(name, why) -> bool, reason`; `why` = `"botao"`, `"menu"`, `"pedido"` (automatic), `"palavra"` (invite word), `"pergunta"`, `"mago"`.
- `Group.Push(key) -> "convidado"|"aviso"|"verificando"|"recusado", reason`: the Invite button logic with checks.
- `Group.AutoCheck(verdict, order) -> bool, reason`: would an automatic invite be sent? (pure; used by Chat and Highlight)
- `Group.OnInviteWord(author, text) -> bool`.
- `Group.Has(name) -> bool`, `Group.Members() -> { key = name }`, `Group.IsLeader() -> bool`, `Group.Free() -> n`.
- `Group.SetAuto(on)`, `Group.SetCityCheck(on)`: mutually exclusive (turning one on turns the other off and says so).

**Invite, in order**
1. Name valid, not me, not already in my group. 2. `estado.pause` and why is not botao/menu -> "convites pausados". 3. In a group and neither leader nor assistant -> "você não é o líder". 4. Room: size now (`GetNumGroupMembers`) + invites sent in the last 60 s that did not answer < limit. Limit = `svc.maxParty` (default 5, 2..40); why `"palavra"` with `svc.bypassMax` -> 40; and never above 5 unless in a raid or `svc.toRaid`. Full: send `full` (throttled) or a local note. 5. Same person: manual -> 3 s; automatic -> at least 60 s and `svc.reinvite` minutes since the last invite (cleared when he joins). 6. Delay `svc.inviteDelay` seconds (0..10, automatic only): afterwards steps 1-5 run AGAIN. 7. Party of 5, limit above 5, `svc.toRaid`: `C_PartyInfo.ConfirmConvertToRaid()` (or `ConvertToRaid`), wait for `IsInRaid()` up to 2 s, then invite. 8. Save `invitedAt = now`, `invitedBy = "addon"` BEFORE calling `C_PartyInfo.InviteUnit(name)` / `InviteUnit` (`pcall`). Realm suffix removed when `svc.trimRealm`.
Several pending invites go one by one, 0.5 s apart.

**After the invite.** System lines are matched with patterns built from the client's own strings (`ERR_INVITE_PLAYER_S`, `ERR_ALREADY_IN_GROUP_S`, `ERR_DECLINE_GROUP_S`, `ERR_BAD_PLAYER_NAME_S`), so any language works:
- invited -> if `svc.inviteWhisper` (automatic and button; not for invite words) and working, after `svc.msgDelay` seconds send `specific` text, `magePortal`/`mageFood`, or `invite`; then `partial` if `openSlots`. If no system line came in 1.5 s, send anyway.
- already in group -> `inviteFail` instead, `invitedBy = nil`, notice "já está em grupo".
- declined / not found -> notice on the order.

**Push** (button), in order:
1. No match warning (`svc.warnNoMatch`): request names slots, has no ids, items or asked, is not manual/active and was not warned -> notice "não tenho encantamento para isso: clique de novo para convidar assim mesmo", mark `warned`.
2. Level block: `svc.cityCheck` and `svc.minLevelOn`, level known and below `svc.minLevel`, not `levelOk` -> refuse once, set `levelOk`.
3. Needs city check = `svc.cityCheck`, `City.Mine()` set, and not known nearby (say/yell, manual, active, in group, message names my town). Message names another town -> step 6.
4. Neither city nor level lookup needed, or verified in the last 900 s -> invite.
5. Lookup already failed -> invite. Pending -> nothing. Else `Who.Ask` (the secure cover of `Who` is what really fires it); if it cannot run now -> `checkFailed`, "não dá para verificar agora: clique de novo para convidar".
6. Other town -> not invited; if I have something for him (ids or items) and not told in 900 s send `otherCity`; notice.

**AutoCheck** (automatic invite on request): `estado.autoInvite`, `Chat.Working()`, not paused, not a test; request has ids, or `svc.autoGeneral` for general requests; with `svc.favOnly` at least one id is a favourite; every id `Prof.Available`; not `isOffer`; not in my group; leader or alone; room; reinvite window; `svc.skipCities` and `City.Elsewhere` -> no, with reason; requested ids not only `maybe` (uncertain requests need the button).

**Invite word** (whisper only): `svc.invWord`, working, not paused, author not ignored; text <= 40 characters after trimming; contains an invite word (`words.invite`, default inv, invite) as whole word and no refusal (no, not, don't, n't, stop). Creates/merges the order, reads enchants from the same text, invites with why `"palavra"`. The Auto Invite switch is not needed: this has its own switch. One invite per message whatever other rule also matches.

**Joining** (`GROUP_ROSTER_UPDATE`, compared with the previous roster; language independent). For each new member (names from `GetRaidRosterInfo` / `UnitFull`; a nil or "Unknown" name -> retry in 0.5 s, max 20):
1. Only continue if I am the leader; a group just formed may take up to 10 s to say so: retry each 0.5 s while nobody else is leader.
2. Order: exists -> `Orders.Start`; no order and invited by the add-on -> `Orders.Ensure` + Start; manual join and `svc.delayOrder` -> popup "criar pedido para X?"; manual join otherwise -> create when `Chat.Working()` and `svc.orderOnJoin`.
3. Sound `entrou`; `Mark.Remind()`.
4. `welcome` when working, `svc.welcome`, and (invited by the add-on or `svc.welcomeManual`); to group or whisper (`svc.welcomeWhisper`); once per join. If `answersCommands` are on (`answers.cmds`) and `svc.welcomeHelp`: whisper `cmdHelp`.
5. When several join in the same event each one gets the whole treatment.

**Leaving**: `Orders` note; if the group ended, `Mark.Reset`.

**Accept invites**: `PARTY_INVITE_REQUEST(name)`: `svc.accept` and (`svc.acceptOnly` false or `Orders.Find(name)`), name not secret, not ignored -> `C_PartyInfo.AcceptInvite` / `AcceptGroup`, `StaticPopup_Hide("PARTY_INVITE")`, print.

**Settings** (`svc`): `maxParty` 5; `bypassMax` false; `toRaid` false; `inviteDelay` 0; `msgDelay` 0 (0..10); `reinvite` 3 (0,1,2,3,5,10,15,30 min; 0 = only the 60 s floor); `trimRealm` false; `inviteWhisper` true; `favOnly` false; `autoGeneral` false; `skipCities` false; `cityCheck` false; `minLevelOn` false; `minLevel` 60; `warnNoMatch` true; `invWord` true; `welcome` true; `welcomeManual` true; `welcomeWhisper` false; `welcomeHelp` false; `orderOnJoin` true; `delayOrder` false; `accept` false; `acceptOnly` true.

**Signals.** Emits `GRUPO`. Listens `TRABALHO`.

**Tests.** Delay with the group filling meanwhile -> not invited; 3 pending invites count for room; already-in-group line in Portuguese string; welcome once; two joins at once; leader late by 5 s; invite word + enchant in one whisper -> 1 invite; "no inv" ignored; Push sequence of two clicks; auto/city exclusive.

---

## 7. Svc/Who.lua - `NS.Who`

**Purpose.** `/who` for town and level, one at a time, from real clicks.

**API**
- `Who.Cover(button, getKey)`: on mouse-over of an Invite or "Onde está" button that needs a lookup, places the secure button over it.
- `Who.Ask(key, onDone) -> bool, reason`; `Who.Result(name) -> { zone, level, t } or nil`; `Who.Busy()`.

**Rules**
1. The client refuses `/who` from ordinary add-on buttons, so `EncantadorWhoButton` (`SecureActionButtonTemplate`, macro `/who n-"First Last"`) is parented to UIParent and laid over the button by screen coordinates (`GetRect` and scale ratio), never anchored to it. Hidden on leave, on `PLAYER_REGEN_DISABLED`, when the button under it moves, hides or changes customer. Not used in combat. PreClick writes the macro (out of combat), PostClick (once per press) hides it and calls the button's own action. `RegisterForClicks("AnyDown","AnyUp")`.
2. 5 s between lookups, 3 s timeout for the `CHAT_MSG_SYSTEM` answer (6 s for `WHO_LIST_UPDATE`), answers cached 900 s.
3. While pending: `C_FriendList.SetWhoToUi(false)`; other frames' `WHO_LIST_UPDATE` registration removed and restored 0.5 s after the end, always, also on error (`GetFramesRegisteredForEvent`, else `FriendsFrame`); a `CHAT_MSG_SYSTEM` filter hides only the lines of this lookup.
4. Parse: patterns from `WHO_LIST_FORMAT`, `WHO_LIST_GUILD_FORMAT`, `WHO_NUM_RESULTS` client strings; the name must be `People.Same`; other results are somebody else's query: keep waiting.
5. Not found, timeout or blocked action -> `checkFailed` on the order with the text "clique de novo para convidar assim mesmo".

**Tests.** Parse of a line with guild and without; foreign result ignored; listeners restored after timeout; cover not created in combat.

---

## 8. Svc/Chat.lua - `NS.Chat`

**Purpose.** Listens to chat and routes each line. One evaluator shared by the live flow, the highlight and the test page.

**API**
- `Chat.Working() -> bool, why`; `Chat.SetMode(mode)`, `Chat.SetPause(on)`.
- `Chat.Evaluate(text, author, source, opts) -> verdict` (pure). `verdict = { kind = "nada"|"pedido"|"mago"|"convite", pass = bool, step, reason, detail, read, filters = { { word, list, from, to } }, triggers = { ... }, specific = row|nil, town, wouldInvite = bool, inviteReason }`; `opts.all = true` collects every filter and trigger hit (breakdown page).
- `Chat.Process(text, author, source, extra)`: live path (also used by Relay and by `/enc teste`, with `extra.test`).
- `Chat.Sources() -> list` with on/off; `Chat.SourceOf(channelName, zoneChannelID) -> settingKey`.
- `Chat.Words(list) -> words`, `Chat.SetWords(list, text or array) -> problems`, `Chat.ResetWords(list or nil)`.
- `Chat.Specific() -> rows`, `Chat.SaveSpecific(i, row) -> bool, problem`, `Chat.RemoveSpecific(i)`.

**Events.** `CHAT_MSG_SAY, YELL, CHANNEL, WHISPER, WHISPER_INFORM, PARTY, PARTY_LEADER, RAID, RAID_LEADER, INSTANCE_CHAT(_LEADER), GUILD, SYSTEM`. Text and author secret or not strings -> ignored.

**Live order for one line**
1. My own line? -> `Log`, own commands (`Answers.Own`), stop.
2. Inside an instance and not `svc.inInstance` -> only `Log` for group lines, stop.
3. `Log.Add`.
4. Whisper starting with `!` -> `Answers.Command`; consumed -> stop.
5. Whisper: `Group.OnInviteWord` (does not stop the reading below, but marks "already invited").
6. Whisper/party/raid/guild -> `Answers.Question`; if it answered, the line still goes on to 8 (never to 7).
7. Whisper/say/yell/channel -> `Evaluate`; pass -> `Orders.Request`, sound, alert, popup, automatic invite.
8. `Orders.Mention` for listed customers.

**Evaluate, in order** (first refusal stops unless `opts.all`)
1. Author ignored -> `"ignorado"`. Source switched off -> `"fonte_desligada"`.
2. `read = Match.Read(text)`.
3. Mage first look: `Mage.Read` says a portal/food request that I can serve -> kind `"mago"`, pass. If I cannot serve it, continue as enchant (fixes E4E swallowing the line).
4. Profession link in the text and `words.genLinks` -> refuse `"link_de_profissao"`.
5. `read.isOffer` -> refuse `"oferta"`.
6. Player's filter words, tested on the raw lower-case text AND on the names of the ids read -> refuse `"filtro"` with the word. A word "all" (any form) is skipped when followed by stats, resist, res.
7. Specific triggers (`words.specific`, available enchants only; longest word wins; a word without symbols also matches through the normaliser), then generated favourite triggers when `words.genFav` -> pass with that id sure.
8. Player's trigger words (word start) -> count as enchant word and request word.
9. Generated town filter (`words.genCity`): text names a same-faction town other than mine/last -> refuse `"outra_cidade"` (only when I am in a capital or chose a town). With it off the request is listed and tagged.
10. Decision: `ids` or `maybe` not empty: pass if `hasRequest` or `hasEnchant` or (`words.genLearned` and every id sure). Nothing read: `unlearned` not empty and `words.genUnlearned` -> refuse `"nao_aprendida"`; `hasEnchant` and `hasRequest` -> general request, pass if `svc.general`; `hasEnchant` only: pass if `svc.strict = "amplo"`; else `"sem_pedido"`.
11. `svc.hideCities` and `City.Elsewhere(read)` and public source -> refuse `"outra_cidade"`.
12. `wouldInvite, inviteReason = Group.AutoCheck`.
In whispers steps 9 and 11 do not apply (he is talking to me).

**On pass**: `Orders.Request`; not a repeat and working: chat alert line (`svc.alert`: "Ana quer +7 Vigor no peitoral (+1)"), `Sound.Play("pedido")`, `PEDIDO_NOVO`; the popup screen listens. Then automatic invite if `wouldInvite`; its reason when not is stored for the card's tooltip.

**Sources** (`svc`): `chSay`, `chYell`, `chWhisper`, `chTrade`, `chGeneral`, `chLFG`, `chDefense`, `chServices` true; `chWorld`, `chOther` false. Channel recognised by `zoneChannelID` (1 General, 2 Trade, 22 LocalDefense, 26 LookingForGroup) and, when 0, by the channel name compared with localised names from `EnumerateServerChannels()` plus "world", "services".

**Words** (`words`; seeded lists): `trigger` {ench, chanter}; `invite` {inv, invite}; `filter` {raid marker tokens `{rt1}`..`{rt8}` `{star}` `{circle}` `{coin}` `{diamond}` `{triangle}` `{moon}` `{square}` `{cross}` `{skull}`, `[wts]`, `[selling]`, `[sells]`, `[lfw]`, `[lfm]`, `[lfg]`, `your mats`, `[all] mats`}; `specific` {} rows `{ id = spellID, text = "", words = { ... } }`; `genCity` true; `genUnlearned` true; `genLinks` false; `genLearned` true; `genFav` false; `seeded` 0. PE's other factory words (needs, tips, free, recipe, every, work, item, etc.) are not seeded: they reject real customers; the page lists them as suggestions one click away. An empty list simply means "no words" (no sentinel sentence).

**Specific trigger validation**: real and learned enchant; one row per enchant; at least one word; filled message <= 255 with a 24-letter sample name (warning, not refusal); empty message = `specific` template.

**Settings** (`svc`): sources above; `general` true; `strict` "normal" ("normal" needs a request word, "amplo" accepts the enchant word alone); `alert` true; `inInstance` false; `hideCities` true.

**Tests.** The three Evaluate consumers agree (same verdict for highlight and live); offer "wts crusader" refused; "lf someone to enchant boots" general; filter hit on recipe name; mage request I can't do + enchant -> enchant read; repeated post -> one popup; own echo ignored; whisper "!crusader" never creates a request; channel name in German; instance rule; `opts.all` lists every hit.

---

## 9. Svc/Answers.lua - `NS.Answers`

**Purpose.** `!commands` and natural questions (how much / materials / can you).

**API**
- `Answers.Command(author, text, medium) -> consumed`; `Answers.Own(target, text, medium)`.
- `Answers.Question(author, text, medium) -> answered`; `Answers.Read(text, medium, author) -> { kind = "preco"|"mats"|"pode"|nil, word, id, learned, reply = key, reason, lines }` (pure; test line).
- `Answers.Price(id) -> text or nil, charge`; `Answers.SetPrice(id, text, charge)`.
- `Answers.Commands() -> { { cmd, reply }, ... }`, `SetCommand(i, cmd, reply) -> bool, problem`, `RemoveCommand(i)`, `ResetCommands()`, `ExportText() -> text`, `ImportText(text, replace) -> added, problems`.

**Commands**
1. Whisper: `answers.cmds` on and working. Party/raid/guild: only with `answers.cmdsGroup`; there an unknown command is ignored in silence (fixes "unknown enchant" noise for every `!word`).
2. The `!` must be the first character (after spaces). 4 s per sender: extra ones swallowed.
3. Whole text equal (lower case) to a stored command -> its reply; `[12345]` in the reply becomes an item link (max 5, waits for loading 2 s); general tags work. Factory commands, seeded, texts of our own: `!help` -> template `cmdHelp`; `!book` -> `book`; `!info` -> "I use Encantador to keep track of orders and materials. Whisper !help for commands."
4. Else drop optional words (mats, mat, materials, recipe, need, needs, info, enchant); empty -> `cmdHelp`. `Match.Resolve`: one -> `recipe` message; several -> `cmdMaybe` with up to 4 names and "+N more"; known but not available -> `cmdOther` with up to 6 available enchants of the same slot, same stat first, highest value first, split only between items (nothing similar -> `qNotLearned`); none -> `cmdNone` (whisper only).
5. A reply never starts with `!` and lines sent by `Msg` are never read as commands: no reply loops.
6. `Own`: I typed exactly a stored command to somebody -> the reply is sent to him (`answers.cmdsOwn`).
7. Import: one per line `!command,reply`; first comma splits; lines without `!`, without reply or duplicated are reported, not dropped silently; replace asks for confirmation. Command <= 30, reply counter turns red above 255 (it will be split).

**Questions** (`answers.on`, working, medium enabled; not own, not an answer-like line, not ignored)
1. Skip: contains a `!command`; "sell/drop/where do I get" questions; looks like one of our own templates (8+ letters equal); same person + kind + enchant in the last 60 s; my line echoes.
2. Kind, tested in order: *preco* (price, cost, charge, fee, how much, how many gold, rate, hm, hmf, typos), *mats* (mats, materials, reagents, regs, what do i need, what do i bring; not "i have mats" unless the line starts as a question), *pode* (can/could/would/will you, do you have/do/know/offer, anyone got, able to, possible, available, can i get; or a named enchant with a request word or `?`). Each kind: player's extra words `answers.words[kind]` always count; the built-in list only with `answers.common[kind]` and only if the line names an enchant or an enchant word. "X 4 Y" after a question word reads "for".
3. Enchant: link; specific trigger words; `Match.Read` (assumeEnchant). Order of choice: learned sure, learned maybe (only if one), unlearned sure. Named slot without enchant, or a stat fitting several slots -> unknown.
4. Reply: mats -> `qMats`; not learned -> `qNotLearned`; bind-on-pickup missing -> `qNoBop`; price set (own or `answers.stdPrice`) and charge -> `qPrice` (kinds preco and pode); else preco -> `qFree`, pode -> `qCan`; unknown enchant -> `qUnknownPrice` when a standard price exists, else `qUnknown`, only in whispers. Empty template = no answer.
5. Wait `answers.delay` (0..10 s). Whisper questions are answered by whisper; group/guild ones by whisper when `answers.whisperReply`, else in the same chat.
6. After answering about an enchant I have: `answers.addOrder` adds it once to his order; `answers.invite` invites (why `"pergunta"`), not if grouped, paused or the text had an invite word.

**Settings** (`answers`): `cmds` false; `cmdsGroup` false; `cmdsOwn` true; `commands` {} seeded; `seeded` 0; `on` false; `whisper` true; `party` true; `guild` false; `whisperReply` true; `invite` false; `addOrder` false; `delay` 0; `stdPrice` ""; `prices` {} map spellID -> { text, charge = bool }; `words` { preco = {}, mats = {}, pode = {} }; `common` { preco = true, mats = true, pode = true }.

**Tests.** Table of 25 sentences -> kind + reply; loop test (reply fed back is ignored); alternatives when slot has one word; `!lol` in guild silent; import with bad lines; price text with charge off -> `qFree`.

---

## 10. Svc/Mage.lua - `NS.Mage`

**Purpose.** Portal and food/water requests for a mage player. On other classes every function answers "no".

**API**: `Mage.On() -> bool`; `Mage.Read(text) -> { service, dest, dishes, offered = bool, reason } or nil`; `Mage.Dests() -> { { key, name, spellID, known, on }, ... }`; `Mage.Dishes()` same shape; `Mage.SetDest(key, on)`; `Mage.SetDish(key, on)`.

**Rules**
1. On = class MAGE and `mage.on`. 2. Offer phrase -> nil. Needs a request word or mage word. 3. Portal words -> portal; the destinations named; `if`/`darn` only beside to/port/portal/tp. 4. Else water/food words. 5. Offered = spell known (`IsPlayerSpell`) and not switched off; first offered destination wins; destinations named but none offered -> not offered; none named -> generic portal request (listed, never auto invited). 6. Customers with an active order are skipped. 7. Request goes through `Orders.Request` with `service`; automatic invite when `estado.autoInvite`, or `mage.autoPortal` / `mage.autoFood`, with all other `Group` rules. TBC cities are not included (other game version).

**Settings** (`mage`, char): `on` true; `autoPortal` false; `autoFood` false; `offDest` {}; `offDish` {}.
**Tests.** "lf port to if", "wtb water", "free portals org" (offer), unknown spell not offered, warrior -> nil.

---

## 11. Svc/Ledger.lua - `NS.Ledger`

**Purpose.** Gold in and out, sessions, gold per hour, thanks.

**API**
- `Ledger.Add(p) -> id`; `p = { kind = "pagamento"|"extra"|"despesa"|"outro"|"saldo", key, name, copper, casts = { [spellID]=n }, theirs = { [itemID]=n }, mine = { [itemID]=n }, order = n, src }`.
- `Ledger.Edit(id, copper)`, `Ledger.Remove(id)`, `Ledger.Net(id) -> bool, reason`, `Ledger.UndoNet(id)`, `Ledger.SetKind(id, kind)`.
- `Ledger.List(filter, from, count) -> rows, total`; `Ledger.Top(n) -> { { name, copper } }`.
- `Ledger.Total(scope) -> copper`; scope `"sessao"`, `"personagem"`, `"conta"`, `"hoje"`.
- `Ledger.PerHour() -> copper or nil, info = { elapsed, last, lastAt, tips, paying, served, state }`; `Ledger.ResetSession()`, `Ledger.ResetHour()`, `Ledger.Wipe()`.
- `Ledger.Thank(key, copper)`; `Ledger.Served(key)`.

**Rules**
1. Kinds `pagamento`, `extra` (typed income) and `saldo` add to totals; `despesa` subtracts (from session and total, shown apart); `outro` is only listed. Copper > 0 always; sign comes from the kind.
2. *What is a payment?* A trade with money counts as `pagamento` if the partner has an active order, or an enchant was cast in the trade, or he handed enchanting materials. Otherwise `outro`, with a toast "Recebeu 5g de Ana: contar como gorjeta?" (one click -> `SetKind`). Fixes "every trade is income".
3. Money I give in a trade with a customer = `despesa` when he is active, else ignored.
4. *Net*: subtract the cost, at current prices, of the materials I supplied (`mine`); keeps the original amount; never below 0; greyed when `mine` is empty; shows "+?" with unpriced items. Editing an amount clears the net state.
5. Remove/edit also corrects session and the order's `paid` (never below 0).
6. *Per hour*: clock starts at the first payment or the first enchant on a customer's item after a reset; under 60 s "calculando"; elapsed is floored at 15 min so one tip does not read as 200 g/h; typed income and expenses count. Survives /reload (saved with server time); a fresh login after more than 30 min offline starts a new session.
7. *Thanks*, on each payment from a customer: emote `msgPag.emote` (DoEmote in `pcall`; "" = none) and, if `msgPag.thanks` and working, template `thanks` with the amount; whisper, or group chat with `msgPag.route = "grupo"`. Debounce `msgPag.debounce` seconds (0 = off, default 7): several payments in a row are summed in one message. If he leaves or the order closes and he paid but was not thanked: send then.
8. Money texts to players: `msg.shortMoney`.
9. Log cap 2000 newest; removed ones are first folded into one `saldo` entry per character so totals stay right.

**Settings / saved**: `msgPag`: `thanks` true; `emote` "THANK"; `route` "sussurro"; `debounce` 7 (0..300). `ledger` (account): `log` {} entries `{ id, t, char, ...p, orig, net = bool }`; `nextId` 1. `sessao` (char): `start` 0, `gold` 0, `spent` 0, `hourStart` 0, `hourGold` 0, `served` {} , `paying` {}, `seen` 0.

**Signals.** Emits `PAGAMENTO(id)`.

**Tests.** Trade with a friend -> outro; net and undo; edit after net; debounce sums 3 tips; per hour with 5 min; cap folding keeps `Total`; new session after 31 min; thank on leave once.

---

## 12. Svc/Trade.lua - `NS.Trade`

**Purpose.** The trade window: who, what, money, which enchants can be cast, and a record that survives the closing window.

**API**
- `Trade.State() -> { open, key, name, order, mine = { items, copper }, theirs = { items, copper }, slot7 = { link, id, name, equipLoc, slots, enchanted = text|nil, state }, accepted, locked, casts = {...}, reading }`.
- `Trade.Enchants(filterText) -> { { id, group = "pedido"|"pronto"|"falta", state = "pronto"|"falta_cliente"|"falta_bolsa"|"desligado", missing = { { id, have, need, from } }, want, done, fav, high, bopLeft }, ... }`.
- `Trade.Missing(key) -> list` for the whole order, counting the current offer; `Trade.Announce(id or nil)`: sends what is missing.
- `Trade.Toggle(id)`: put/remove on the partner's order.
- `Trade.Expense(text) -> copper or nil`; `Trade.SetExpense(copper)`: registered when the trade completes.
- `Trade.Cast(id)`: called by Apply after a successful cast on slot 7.

**Rules**
1. `TRADE_SHOW`: capture name now: `UnitFull("NPC")` (fallback `TradeFrameRecipientNameText`), GUID, class. Secret or nil -> retry 0.2 s x 5; still nil -> trade recorded as "desconhecido" with a warning. Find the order; if working (or `trade.whenOff`) and `trade.autoOrder`, `Orders.Ensure(name, "troca")` as a request (not yet active). Sound `troca`. Message `trade` to the group if `trade.announce` and in a group. `svc.tradeTop`.
2. Snapshot on `TRADE_PLAYER_ITEM_CHANGED`, `TRADE_TARGET_ITEM_CHANGED`, `TRADE_MONEY_CHANGED`, `TRADE_ACCEPT_UPDATE`: slots 1-6 both sides (`GetTradePlayerItemLink/Info`, `GetTradeTargetItemLink/Info`, `pcall`, secret checks; account by itemID), money (`GetPlayerTradeMoney`, `GetTargetTradeMoney`), slot 7 separately (never counted as given).
3. **Lock**: when both accepted, freeze the snapshot; if afterwards someone un-accepts (0) while the window is open, unfreeze. After `TRADE_CLOSED` the last frozen (or last full) snapshot is kept 3 s waiting for the completion message. Emptying slots during closing never overwrite it.
4. Slot 7: equip slot by `GetItemInfoInstant`; name-only or not loaded -> `reading`, retry every 0.4 s up to 8 times; states: `vazio`, `nao_encantavel`, `lendo`, `sem_receita`, `ok`. `enchanted` = existing enchant text from the item link / 6th return of `GetTradeTargetItemInfo`.
5. *List for the bar*: filter by `Prof.Fits(slot7)` when known, else all available; drop hidden, limit 0; order lines already complete are left out unless they fit nothing else. State: customer materials = held for him + current offer; own = `Bags.Count` minus `Orders.Held` of others. `pronto` if for every reagent `own bags >= need` AND (offer+held covers it, or `trade.useMine`, or the reagent is bind-on-pickup). Note: materials still in the trade window are not in my bags yet: a recipe covered only by the current offer is `falta_bolsa` with the tip "aceite a troca dos materiais primeiro". `falta_cliente` when he still owes something; `falta_bolsa` when my bags lack it.
   Sort: order lines (ready first), then favourite+ready, ready, favourite+missing, by fewest missing, then strength. At most `trade.count` buttons without search; the search shows all matches.
6. Click handling is in `Apply.OnTrade`; click on `falta_cliente` -> `Trade.Announce(id)`; `falta_bolsa` -> local list. Right click `Toggle`.
7. *Cast count*: `Apply` reports success; additionally `UNIT_SPELLCAST_SUCCEEDED` (player, id is a known recipe, trade open) counts casts made from Blizzard's window; the same castGUID counts once.
8. *Completion*: `UI_INFO_MESSAGE` with an argument equal to `ERR_TRADE_COMPLETE`:
   a. `Orders.Receive` their items, `out` mine; b. each cast: `Orders.Done`, `Consume`, `Prof.UseLimit`; c. if the partner gave enchanting materials of any known recipe and `svc.jobFromTrade`, or a cast happened, or he had items ordered -> `Orders.Start`; d. money -> `Ledger.Add` (rule 2 there); e. expense box; f. log lines; g. thanks; h. emit.
   Bag full, cancelled, limit (`ERR_TRADE_BAG_FULL`, `ERR_TRADE_TARGET_BAG_FULL`, `ERR_TRADE_CANCELLED`, ...): nothing is recorded; casts are dropped (an enchant in slot 7 only becomes real when the trade completes).
   If the completion message does not come within 3 s after closing with both accepted: compare money and bags with the values before; changed as expected -> treat as complete with the mark "confirmado pelas bolsas"; else discard.
9. An own-item enchant during the trade is not counted as a customer's.
10. In combat the bar does not open (secure buttons may be needed); recording always works.

**Settings** (`trade`): `bar` true; `count` 8 (2..12); `folded` false; `panel` true (materials panel under the window); `whenOff` true (bar also when the mode is off); `useMine` false ("usar meus materiais"); `expense` false; `announce` false; `autoOrder` true; `debug` false (`/enc troca` prints events).

**Signals.** Emits `TROCA(state)`. Listens `BOLSAS`, `RECEITAS`, `PEDIDOS`.

**Tests.** Accept, close, empty events, complete -> full record; accept then un-accept then change; complete before closed and after closed; cancelled records nothing; cast on slot 7 then cancel -> not done; other customer's dust reserved; offer not in bags -> `falta_bolsa`; partner name unknown; money both ways.

---

## 13. Svc/Stats.lua - `NS.Stats`

**Purpose.** Numbers over `historico` and `ledger` (the old "data center"). Stores nothing.

**API**: `Stats.Enchants(range) -> rows { id, name, times, gold, each, orders }, totals`; `Stats.Orders(id, range) -> rows`; `Stats.Customers(range)`; `Stats.Days(n) -> { { day, gold, casts } }`.

**Rules.** Range: today, 7, 30 days, all. Gold is credited to an enchant only for orders with a single kind of enchant; mixed orders are listed grey. Sort by times, then name. Deleting an order from history needs confirmation and keeps payments (they belong to the ledger). Computed on demand, cached until `PEDIDOS`/`PAGAMENTO`; 2000 orders processed in slices of 200.

**Tests.** Mixed order gives no per-enchant gold; deletion does not change `Ledger.Total`.

---

## 14. Svc/Log.lua - `NS.Log`

**Purpose.** Chat history with customers.

**API**: `Log.Add(kind, author, text, toName)`; `Log.List(key or nil, limit) -> rows newest first`; `Log.Clear(key or nil)`; `Log.CleanIdle()` (players without an open order).

**Rules.** Kept: every whisper in/out; party/raid lines of group members (mine are filed under each customer present, shown once in "Todos"); say/yell/channel lines only when they became a request or the author is a customer. Text saved with links. Cap `log.max` lines in total, 80 per player. Lives in `conversas` (char), cleared on a fresh login unless `log.keep`.

**Settings** (`log`): `on` true; `max` 600 (100..2000); `keep` false; `clearOnClose` true. Saved `conversas.lines` {} (char).
**Signals.** `REGISTRO`. **Tests.** Caps; own group line shown once in "Todos" and under each customer.

---

## 15. Svc/Ads.lua - `NS.Ads`

**Purpose.** Advertisement text and posting, one channel per click or key.

**API**: `Ads.Text() -> text, info = { generated, cut, length, left }`; `Ads.Post(where) -> bool, reason`; `Ads.Next() -> bool, where, reason` (next ticked channel whose cooldown is over); `Ads.Channels() -> { { key, label, ticked, readyIn, available }, ... }`; `Ads.Macro() -> bool, reason`; `Ads.SetText(text)`.

**Rules**
1. *Generated* (`ads.fromFav` and there is an available favourite): group by slot in `Vocab.SLOTS` order; entries `Prof.Short`; same number with one-word stats merged ("+5 Str/Agi/Sta"); famous or proc enchants by name (when `short` has no number); biggest first; duplicates removed. Format "Chest: +4 Stats, +100 HP | Boots: ...", then " - " + `adTail`. *Typed*: template `adText`.
2. `ads.auto`: with the player's own edited text, only the generated part between the marks `{lista}` is refreshed when favourites change. `{lista}` in the typed text is replaced by the generated list.
3. `ads.lfw` puts "LFW " first. Book link: `{book}` in place, or after LFW when generated.
4. Length: real length after expansion <= 255. Generated: drop entries from the end and add `adMore` until it fits. Typed too long: refuse, say how many characters over. Unknown book link: estimate 80; pin 105. No link saved: post without, warn.
5. *Post* from click/key: SAY, YELL, GUILD, PARTY, RAID or channel number (`GetChannelName`; Trade by zone channel 2, else a channel whose name begins with trade). Unavailable -> reason. Cooldown per channel `ads.cooldown` s: `Post` from a menu ignores it with a note under 15 s; `Next` respects it.
6. *Macro* "Enc Anúncio" with `/enc anuncio proximo`: `GetMacroIndexByName`, `CreateMacro`/`EditMacro`, not in combat; if a macro with that name has other lines keep them and only ensure our line; no free slot -> reason.

**Settings** (`ads`, char): `fromFav` true; `lfw` false; `auto` true; `channels` {} (key -> bool, Trade on when empty); `cooldown` 90 (10..3600); `last` {}.
**Tests.** Merge of stats; cut with `adMore` <= 255; typed over the limit refused with the count; `Next` order Trade, Yell, Say, General, LFG, LocalDefense, World, Services and cooldown.

---

## 16. Svc/Mark.lua - `NS.Mark`

**Purpose.** Raid icon over my head (and customers), only by the player's click.

**API**: `Mark.Button(parent) -> secure button` (`EncantadorMarkButton`), `Mark.ClearButton(parent)` (`EncantadorMarkClearButton`), `Mark.Remind()`, `Mark.State() -> "desligada"|"ligada"|"refazer"`, `Mark.Reset()`.

**Rules.** `SecureActionButtonTemplate`, macro text `/tm [@player] N`; with `mark.customers` and in a party (not raid) also `/tm [@party1] M`... with distinct icons in order 1-8 skipping N; clear uses 0. Macro text is written in PreClick out of combat. `SetRaidTarget` from code is forbidden and the current icon is secret: the state is what the player last clicked; a change in group size while on -> `refazer`. `mark.icon` 0 = off. `Remind` (after a join, `mark.float` on): shows a floating glowing secure button of its own (`EncantadorMarkFloat`, same macro), right-drag moves (saved in `mark.pos`), right-click hides; waits out combat. Setting the same icon twice removes it, therefore the macro first clears then sets.

**Settings** (`mark`): `icon` 0 (0..8); `customers` true; `float` true; `pos` {}.
**Tests.** Macro text for 3 party members; combat -> unchanged; state on roster change.

---

## 17. Svc/Menu.lua - `NS.Menu`

**Purpose.** Entries in the game's right-click player menu.

**Rules.** `Menu.ModifyMenu` in `pcall` for `MENU_UNIT_SELF, PLAYER, PARTY, RAID, RAID_PLAYER, FRIEND, TARGET, NAMEPLATE` and `MENU_CHAT_ROSTER`/`MENU_CHAT`; missing API or unknown tag -> skipped. Not when `menu.on` is false, when the gamepad UI is active (`InputUtil.IsGamepadUIEnabled` in `pcall`, else CVar `InputDeviceInterfaceStyle` = "1"; checked at login), or when the name is nil/secret. Name = context name + surname + "-Server" for other realms.
Entries (title "Encantador"): "Convidar cliente" (not me, not grouped) `Group.Push`; "Criar / abrir pedido" (`Orders.Ensure`, select, open window); "Focar" (only select); "Enviar meu livro" ; "Ignorar pedidos" / "Parar de ignorar".

**API**: `Menu.Install()`; `Menu.Gamepad() -> bool` (also used by Main for Escape and by Options).
**Settings** (`menu`): `on` true. Turning off needs /reload to remove (say so).
**Tests.** Secret name -> no entries; unknown tag does not raise.

---

## 18. Svc/Highlight.lua - `NS.Highlight`

**Purpose.** Marks in the game chat the lines that would be invited.

**API**: `Highlight.Colors()`, `Highlight.TextColors()`, `Highlight.Sample() -> text`, `Highlight.CanBar() -> bool`.

**Rules.** `ChatFrame_AddMessageEventFilter` for SAY, YELL, CHANNEL, WHISPER (`ChatFrameUtil` version if that is what the client has). The filter calls `Chat.Evaluate` inside `pcall`, memoised by line id for 5 s because each chat frame runs the filter; never changes a line that is secret; never sends anything. When `wouldInvite` (or, with `hl.all`, any passing request): colour block `hl.block` px, star icon `hl.icon` px, text colour, and an invisible marker texture. Bar behind the whole line: every 0.1 s, only while marked lines are visible, look for the marker in visible font strings and draw a texture behind, clipped, following alpha. Marker not found within 3 s -> bars off for the session, coloured text instead, one hint.
**Settings** (`hl`): `on` true; `all` false; `color` 1 (Green, Yellow, Orange, Red, Pink, Purple, Cyan, White); `text` 1 (Default, White, Black, Yellow, Cyan, Green, Orange, Red; dark only with the bar); `bar` true; `alpha` 0.35 (0.1..0.8); `block` 14 (0..30); `icon` 14 (0..30).
**Tests.** Evaluate error -> line untouched; block 0 and icon 0 leave text without empty textures.

---

## 19. Svc/Relay.lua - `NS.Relay`

**Purpose.** Requests relayed from other layers by the LayerCake add-on.

**API**: `Relay.Seen(author, text)` (called by Chat for every normal line), `Relay.Reachable(name)`; `Relay.On()`.

**Rules.** Sources: channels whose name contains `lcakerelay`/`lcakezone`, and `CHAT_MSG_ADDON` prefix `LayerCakeComms` (`pcall`); `lcakebcn` ignored. Line = tag (`LCR`/`MSG`), layer, origin, channel key, zone, text separated by `~`. Channel key -> source switch (trade, tradelocal; general; localdefense; services). Safety: origin only letters, spaces, apostrophes, 2..48 characters; not me; other ruleset (`14 PvP, 15 PvE, 16 RP, 18 RP-PvP`) or faction dropped; 20 lines per 10 s per relayer; strip control characters and every `|`; rebuild links only from `<i ID:Name>` and `<L~type~data~Name>` with types enchant, trade, spell, quest and a safe character set. Duplicate guard: 30 s, 300 lines, equal text or same first 20+ characters. Then `Chat.Process(text, author, source, { relay = true })`. Before an automatic invite: reachability probe by a hidden add-on whisper (`C_ChatInfo.SendAddonMessage`), 1.5 s; "not found" -> skipped 30 min, reachable cached 5 min; the error line of our probe is filtered from chat.
**Settings** (`relay`): `on` true (no effect without LayerCake).
**Tests.** Malicious text with `|H` is neutralised; flood limit; duplicate with "..." cut.
