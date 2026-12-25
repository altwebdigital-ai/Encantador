# 10 - Base modules

Covers: `Data/Mats.lua`, `Data/DETable.lua`, `Data/Enchants.lua`, `Data/Vocab.lua`, `Prices.lua`, `Bags.lua`, `Prof.lua`, `Sound.lua`, `ChatTab.lua`, `Import.lua`.

Read with `docs/ARQUITETURA.md` and `Core.lua`. Conventions used in every file of `docs/arq/`:

- `Mod.Fn(args) -> returns` is the exact public name on the module table (`NS.Mod`). Anything not listed is private.
- `section.key` is a saved option. "(char)" = declared with `NS.Defaults(section, values, true)` and read with `NS.Char()`. Everything else is account-wide and read with `NS.DB()`.
- Signal listeners receive the signal name first: `fn(signal, ...)` (that is how `NS.Emit` dispatches). Same for `NS.On`: `fn(event, ...)`.
- "now" = `NS.Now()` (server epoch, survives reload). "clock" = `NS.Clock()` (`GetTime`, only for waits inside a session). Never save a clock value.
- Money is copper. All divisions are floored unless a rule says otherwise.
- `NS.Defaults` fills missing keys of non-empty default tables on every load. Therefore any list or map from which the player can DELETE entries has the default `{}` and is seeded once by code (see "seeded lists" below). Toggles are stored as `false`, never `nil`.
- **Seeded lists**: a `seeded` number key in the section; on `NS.OnLoad`, if `seeded < N`, write the factory entries and set `seeded = N`. "Restore defaults" rewrites the factory entries.
- A value that may be secret (`NS.IsSecret`) is dropped before any comparison, concatenation or use as key.

---

## 1. Data/Mats.lua - `NS.Mats`

**Purpose.** The only place that knows enchanting material ids, families, tiers and essence conversions.

**API**
- `Mats.Get(itemID) -> { id, en, kind, tier, size, pair, vendor } or nil`. `kind` = `"dust" | "essence" | "shard" | "crystal"`; `tier` 1..5; `size` = `"lesser" | "greater" | "small" | "large" | nil`; `pair` = id of the other size.
- `Mats.Is(itemID) -> bool`
- `Mats.All() -> { itemID, ... }` in display order (dust by tier, essence by tier lesser then greater, shard by tier small then large, crystal).
- `Mats.Order(itemID) -> number` (position in `All`, 999 for others; used to sort yields and lists).
- `Mats.Convert(itemID) -> { to, take, give } or nil`: lesser essence takes 3 gives 1 greater; greater essence takes 1 gives 3 lesser. Shards: nil (Classic has no shard conversion).
- `Mats.Name(itemID) -> string`: client name if loaded (`NS.ItemInfo`), else the English name. Never nil.
- `Mats.IsVendor(itemID) -> bool`: ids a normal vendor sells: 3371, 3372, 8925, 18256 (vials), 4470, 11291 (woods). Also true when Auctionator reports a vendor price (`Prices.Vendor`).

Called by: Prices, DE/*, AH/*, Prof, Svc/Match, Enchant/Convert, UI.

**Data (ids)**

| Tier | Dust | Essence lesser / greater | Shard small / large |
|---|---|---|---|
| 1 | Strange 10940 | Magic 10938 / 10939; Astral 10998 / 11082 (tier 1b) | Glimmering 10978 / 11084 |
| 2 | Soul 11083 | Mystic 11134 / 11135 | Glowing 11138 / 11139 |
| 3 | Vision 11137 | Nether 11174 / 11175 | Radiant 11177 / 11178 |
| 4 | Dream 11176 | Eternal 16202 / 16203 | Brilliant 14343 / 14344 |
| 5 | Illusion 16204 | - | - |

Crystal: Nexus 20725. (`tier` is only for ordering and icons; Astral uses 1.5 so that it sorts between Magic and Mystic.)
TBC ids (22445..22450) are not listed: other game version.

**Tests.** `Get(16203).pair == 16202`; `Convert(16202)` = to 16203, take 3, give 1; `Convert(10940) == nil`; `Name` with item not loaded returns English text; `#All() == 5+10+8+1`.

---

## 2. Data/DETable.lua - `NS.DETable`

**Purpose.** The Classic disenchant tables, as data, with source and uncertainty flags.

**API**
- `DETable.Row(quality, classID, ilvl) -> row or nil`. `row = { key, lo, hi, yields = { { id, chance, min, max }, ... }, uncertain = bool, source = "Classic" }`; `chance` 0..1; `key` = `quality .. ":" .. group .. ":" .. lo` with `group` = `"w"` (classID 2), `"a"` (classID 4) for quality 2 and `"x"` for quality 3/4. The key is what `Learn` uses as bucket.
- `DETable.SkillFor(quality, ilvl) -> number or nil` (advice only, see below).
- `DETable.MaxLevel() -> 65`.

Called by: DE/Learn, DE/Value, DE/Guard. Nobody else reads the table directly: screens use `DE.Expected`.

**Rules**
1. quality must be 2, 3 or 4; classID 2 or 4; ilvl number >= 1. Otherwise nil.
2. Level used is the ITEM level (Forever), never the required level.
3. ilvl 1..4 uses the first row with `uncertain = true`. ilvl above 65 uses the last row with `uncertain = true`.
4. Returned rows are shared constants: callers must not modify them (tests check that `Row` twice returns equal content after a caller copied it).

**Uncommon (quality 2)** - percentages as armor / weapon; shard amount 1

| ilvl | Dust, amount, % a/w | Essence, amount, % a/w | Shard, % a/w |
|---|---|---|---|
| 5-15 | Strange 1-2, 80/20 | Lesser Magic 1-2, 20/80 | none |
| 16-20 | Strange 2-3, 75/20 | Greater Magic 1-2, 20/75 | Small Glimmering 5/5 |
| 21-25 | Strange 4-6, 75/15 | Lesser Astral 1-2, 15/75 | Small Glimmering 10/10 |
| 26-30 | Soul 1-2, 75/20 | Greater Astral 1-2, 20/75 | Large Glimmering 5/5 |
| 31-35 | Soul 2-5, 75/20 | Lesser Mystic 1-2, 20/75 | Small Glowing 5/5 |
| 36-40 | Vision 1-2, 75/20 | Greater Mystic 1-2, 20/75 | Large Glowing 5/5 |
| 41-45 | Vision 2-5, 75/20 | Lesser Nether 1-2, 20/75 | Small Radiant 5/5 |
| 46-50 | Dream 1-2, 75/20 | Greater Nether 1-2, 20/75 | Large Radiant 5/5 |
| 51-55 | Dream 2-5, 75/22 | Lesser Eternal 1-2, 20/75 | Small Brilliant 5/3 |
| 56-60 | Illusion 1-2, 75/22 | Greater Eternal 1-2, 20/75 | Large Brilliant 5/3 |
| 61-65 | Illusion 2-5, 75/22 | Greater Eternal 2-3, 20/75 | Large Brilliant 5/3 |

**Rare (quality 3)**, 100 %, amount 1: 1-25 Small Glimmering; 26-30 Large Glimmering; 31-35 Small Glowing; 36-40 Large Glowing; 41-45 Small Radiant; 46-50 Large Radiant; 51-55 Small Brilliant; 56-65 Large Brilliant 99.5 % + Nexus 0.5 %.

**Epic (quality 4)**: below 40 = the rare row of that level, `uncertain`; 40-45 Small Radiant 2-4; 46-50 Large Radiant 2-4; 51-55 Small Brilliant 2-4; 56-60 Nexus 1; 61-65 Nexus 1-2.

**Skill advice** (from the Classic/TBC requirement; Forever may not apply it): ilvl <=20: 1; 21-25: 25; 26-30: 50; 31-35: 75; 36-40: 100; 41-45: 125; 46-50: 150; 51-55: 175; 56-60: 200; 61+: 225. Never blocks by itself: `Guard` only shows a yellow note; a real refusal from the game is what blocks.

**Tests.** Every row sums to 1 (tolerance 1e-9); green cloth ilvl 60 -> Illusion 0.75 avg 1.5; green sword ilvl 60 -> Greater Eternal 0.75; blue 58 has Nexus 0.005; epic 63 Nexus 1-2; ilvl 70 -> last row, `uncertain`; quality 1 and 5 -> nil; ranges have no hole from 1 to 65.

---

## 3. Data/Enchants.lua - `NS.Enchants`

**Purpose.** Optional seed of the enchant catalogue: facts the live profession window may not give (English name when the client is not English, required skill) for enchants the player has not learned.

**Origin rule.** The seed is generated by the coordinator from the player's OWN client: `Prof` harvests every recipe the Enchanting window lists, learned or not, into `catalogo.recipes`; `/enc catalogo` prints how many there are. The file ships with whatever was exported that way, possibly empty. It must never be filled from ProEnchanters' data file (GPL) or Enchanting4Ever (all rights reserved).

**API**
- `Enchants.Seed() -> { [spellID] = { en, skill, reagents = { { itemID, count }, ... } } }` (may be empty).

**Behaviour when empty.** Everything works on learned recipes and on what was harvested. Consequences shown honestly: a request for an enchant never seen by the client is "not recognised" instead of "not learned".

**Tests.** Loads with an empty table; every entry of a non-empty seed has a string `en` beginning with "Enchant " or a non-empty name, skill 1..300, at least one reagent with count >= 1.

---

## 4. Data/Vocab.lua - `NS.Vocab`

**Purpose.** All language knowledge about chat text: slots, stats, tiers, slang, typos, request and offer words, towns, language packs, and which words are "weak". No matching logic (that is `Svc/Match`), no colours, no UI.

**API**
- `Vocab.SLOTS -> { key, ... }` display order: `chest, cloak, bracer, gloves, boots, shield, weapon, 2h, neck, offhand, ring, shoulder, legs, head, other`.
- `Vocab.SlotLabel(slotKey) -> string` (translated with `NS.T`).
- `Vocab.SlotOfName(recipeName) -> slotKey, effectText`: splits `<prefix slot> - <effect>`; English names by the slot words, other client languages by the pack of that locale; no dash = `"other"`, whole name.
- `Vocab.SlotOfEquip(equipLoc) -> { slotKey = true, ... } or nil`: CHEST/ROBE chest; CLOAK cloak; WRIST bracer; FEET boots; HAND gloves; SHIELD shield; 2HWEAPON 2h and weapon; WEAPON/WEAPONMAINHAND/WEAPONOFFHAND weapon; HOLDABLE offhand; NECK neck; FINGER ring; SHOULDER shoulder; LEGS legs; HEAD head (all with prefix `INVTYPE_`). Others nil.
- `Vocab.Tier(word) -> number or nil`: inferior 1, minor 2, lesser 3, (none 4), greater 5, superior 6, major 7.
- `Vocab.TOWNS -> { { key, name, faction, areaID, mapID, strong = { phrases }, weak = { phrases } }, ... }`.
- `Vocab.Lower(text) -> text`: UTF-8 aware lower case (ASCII, Latin-1 accents, Cyrillic).
- `Vocab.AddPack(locale, { slots = {word=slotKey}, stats = {word=statWord}, tiers = {word=tierWord}, request = {...}, enchant = {...}, offer = {...} })`: registers a language pack; `Match` rebuilds on `RECEITAS`. Also callable by another add-on through `_G.EncantadorNS`.
- `Vocab.Packs() -> { locale, ... }`
- Read-only tables used by `Match`: `ALIAS` (word -> word(s)), `PAIRS` (two or three words -> phrase, longest first), `TYPO`, `FILLER`, `ENCHANT_WORDS`, `REQUEST_WORDS`, `REQUEST_PHRASES`, `OFFER_PHRASES`, `WEAK_SLOT`, `STAT`, `NOT_ENCHANT` (ability names), `MAGE`.

**Data** (write as plain Lua tables; the lists below are the minimum content)

1. *Slot words.* offhand: "off hand", offhand, "held in off hand", orb; `oh` only under the weak rule. neck: neck, necklace, amulet, pendant. ring: ring, rings, finger. shoulder(s). legs: leg, legs, pants, leggings. head: head, helm, helmet. bracer: bracer, bracers, wrist, wrists. chest: chest, robe. cloak: cloak, cape; `back` weak. boots: boot, boots, feet. gloves: glove, gloves; `hands` weak. shield. weapon: weapon, weap, wep, wpn, "one hander", "one handed", "1 hander", "1 handed", 1h, "1 hand", "one hand", 1hand, mainhand, "main hand", mh, "melee weapon", sword, mace, axe, dagger, fist. 2h: 2h, 2hand, "2 hand", "two hand", "2h weapon", "two hander", "two handed", "2 hander", "2 handed", 2hander, staff, polearm.
2. *Weak slot words* (`oh`, `back`, `hands`): count as a slot only when, within the same message part, there is also an enchant word, a stat word or a number directly before or after them; `oh` additionally only next to intellect / spirit / wisdom. This fixes the false positives of "oh nice", "be right back", "hands down".
3. *Stat aliases*: str strength; agi agil agilty agility; int inte intellect; spi spirit; stam sta stamina; resist res resistance; dmg damage; hp health; sp spellpower "spell power"; "spell dmg", "spell damage" spell power; ap "attack power"; mp5 "mana regen" "mana regeneration"; def deflection (bracer, neck) or defense (others); fr nr sr ar + "fire/nature/shadow/arcane resistance" (`fr` = fire on cloak, frost never guessed); heal healing "healing power"; crit; hit; ms "movement speed"; "mount speed" riding "riding skill"; haste; armor.
4. *Tier aliases*: gr grt great greater; sup super superior; mjr maj major; inf inferior; min minor; less lsr lesser.
5. *Nicknames*: fiery / "fire weapon" -> fiery weapon; crusader crusade cru; lifesteal "life steal" lifestealing; icy "icy chill"; unholy; "demon slay*" demonslaying; "beast slay*" beastslayer/beastslaying (one word); "ele slayer" "elemental slayer".
6. *Typos*: weapon: weapons wapon wepon weapn wepaon waepon weaopn weopon weapin weapom weapo weaon waepons wapons wepons; bracer: bracr bracor bracors baracer brasers braser; chest: cheast chset; cloak: cloack cloke; gloves: glvoes golves glvs; shield: sheild shiled shild; necklace: neclace neckalce necklece neckless; boots: bots; enchant: enchnat enchat encahnt enhcant enchent encant enchanment.
7. *Enchant words*: enchant enchants enchanting enchanter enchanters ench chanter chanters chant lfe.
8. *Request words / phrases*: lf, lfe, need, needs, wtb, want, wanted, wants, looking, "looking for", anyone, anybody, any, "who can", "can someone", "can anyone", "can you", "could you", pls, plz, please, "could use", after.
9. *Offer phrases* (the author is another enchanter or a seller): wts, selling, "lf work", lfw, "lf customer(s)", "lf client(s)", "looking for work", "looking for customers", "will enchant", "i can enchant", "i enchant", "your mats", "enchanting service(s)", "free enchants", "tips appreciated", "tips welcome", "my mats or yours". `service`, `free`, `tips` alone are NOT offers (they block real customers: "will tip").
10. *Filler words* skipped by the phrase matcher: on onto for to my the a an me mine please pls plz some of with and.
11. *Not an enchant*: "crusader aura", "crusader strike".
12. *Towns* (areaID / uiMapID): Orgrimmar 1637/1454 strong orgrimmar orgri "in org" "org"; Undercity 1497/1458 strong undercity "under city" "in uc" uc; Thunder Bluff 1638/1456 strong "thunder bluff" thunderbluff "in tb" tb; Stormwind City 1519/1453 strong stormwind "storm wind" "in sw" sw; Ironforge 1537/1455 strong ironforge "iron forge", weak "in if" "at if"; Darnassus 1657/1457 strong darnassus darna, weak "in darn" "at darn". Weak town phrases need the preposition exactly as written; the bare words `if` and `darn` never count.
13. *Mage*: request words mage, mages; portal words portal(s) port(s) porting tp tps teleport(s) teleporter; destinations with portal spell ids org 11417, uc 11418, tb 11420, sw 10059, if 11416, darn 11419; water words water drink(s) "mage water" "conjured water"; food words food bread biscuit(s) muffin(s) "conjured food" "mage food"; conjure spells water 5504 5505 5506 6127 10138 10139 10140, food 587 597 990 6129 10144 10145 28612; offer phrases "free portals", "portals available", offering plus list 9.
14. *Packs shipped*: ptBR/ptPT, esES/esMX, deDE, frFR, itIT, ruRU: slot words, main stat words, enchant words, request words, offer words. koKR/zhCN/zhTW: no pack, only the `AddPack` door. Packs are additive: all shipped packs are active for chat reading because customers write in any language; a pack word equal to an English word with another meaning is not included.

**Tests.** `SlotOfName("Enchant 2H Weapon - Lesser Impact")` -> `2h`, "Lesser Impact"; `SlotOfName("Runed Golden Rod")` -> `other`; `SlotOfEquip("INVTYPE_2HWEAPON")` has 2h and weapon; `Lower("ÁÇÃO")`; every alias target is a known word; no word is both request and offer.

---

## 5. Prices.lua - `NS.Prices`

**Purpose.** One price for each item, with source and age. The only module that talks to Mercador's market data, Auctionator prices and auxForever.

**API** (first block is fixed in ARQUITETURA)
- `Prices.Get(itemID) -> price, source, ageHours` or nil.
- `Prices.Buy(itemID) -> price, source, ageHours` or nil: what it costs to BUY now (same order of sources; from Mercador the lowest listed price instead of the reference). `Get` = what it sells for. Values of disenchanting use `Get`; shopping costs (`Shop`) use `Buy`.
- `Prices.Info(itemID) -> { price, source, age, salesPerDay, quantity, stockDays } or nil`.
- `Prices.Net(copper) -> copper` = `floor(copper * 0.95)`.
- `Prices.Record(itemID, unitPrice) -> bool` (false = refused).
- `Prices.SetManual(itemID, copper or nil)`.
- `Prices.Status() -> { { text, ok = bool }, ... }` for the screens.
- `Prices.Vendor(itemID) -> copper or nil`: what an NPC charges per unit: read from the merchant window the player opened (`MERCHANT_SHOW`, saved in `prices.vendor`), else Auctionator's vendor price.
- `Prices.Manual(itemID) -> copper or nil`.
- `Prices.Converted(itemID) -> price, "convertido", ageHours` or nil: for an essence without a price, from its pair (`lesser = floor(greater/3)`, `greater = lesser*3`).
- `Prices.Cost(list) -> total, unpriced`: `list = { { id, count }, ... }`; `total` nil when nothing is priced; `unpriced` = number of different items without price.
- `Prices.CostText(list) -> string`: money, plus " +?" when some are unpriced, or "sem preço".
- `Prices.SourceText(source, ageHours) -> string`: e.g. "Mercador, há 6 h", "sua leitura, há 12 min", "Auctionator, há 2 d", "vendedor", "manual", "leitura antiga, há 3 d".
- `Prices.Watch(itemID)`: adds an item to the set of ids captured from AH searches.
- `Prices.RealmKey() -> "Realm-Faction"`.

Called by: everybody that shows or uses money for items.

**Rules**

*Order for `Get`* (first that answers): manual > own reading younger than 24 h (`"scan"`) > Mercador (`"mercador"`) > Auctionator (`"auctionator"`) > auxForever (`"aux"`) > own old reading (`"antigo"`). Then: if a vendor price exists and is lower than the found price, or nothing was found, return it as `"vendedor"` with age 0. Manual always wins, even over vendor.

*Mercador*: use only if `prices.useMercador` and `_G.MercadorNS.Market.Info` is a function; call in `pcall`. Price = `reference`; if nil, `median`, then `minBuyout`. Age = `(now - stamp)/3600`, floor 0. `Info` copies `salesPerDay, quantity, stockDays` whatever source won the price.

*Auctionator*: `prices.useAuctionator` and `Auctionator.API.v1.GetAuctionPriceByItemID("Encantador", itemID)` in `pcall`; must be a positive number. Age = `GetAuctionAgeByItemID` x 24 when it exists and answers, else nil (shown as "idade desconhecida"). On login register `Auctionator.API.v1.RegisterForDBUpdate("Encantador", fn)` when present -> clear memo, `NS.Emit("PRECOS")`.

*auxForever*: `prices.useAux` and `AuxForeverAPI.GetLatestPrice(link)` in `pcall` (needs an item link: skip while the item is not loaded); returns price, age in days.

*Memo*: results are memoised per itemID for 5 s of clock, cleared on `Record`, `SetManual`, DB update and option change (a list of 500 rows must not call the APIs 500 times per refresh).

*Record*:
1. Reject non-number, secret, <= 0, or itemID invalid.
2. **Bait guard**: if Mercador (stamp younger than 72 h) or Auctionator knows the item and `unitPrice < reference * prices.baitPct/100`, do not store; return false. Commodity readings already averaged by depth (below) skip this guard.
3. Store `prices.seen[RealmKey()][itemID] = { floor(unitPrice), now }`. Within 10 minutes of the previous reading keep the LOWER of both; after that replace.
4. If the value changed or the previous one was older than 24 h: debounce 0.5 s, `NS.Emit("PRECOS", itemID)` (or nil if several ids changed in the window).
5. Cap: when a realm table passes 1500 ids drop the oldest 300.

*Passive capture* (any AH search, by anyone). Events through `NS.On`: `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, `AUCTION_HOUSE_BROWSE_RESULTS_ADDED`: read `C_AuctionHouse.GetBrowseResults()` in `pcall`, for each row whose `itemKey.itemID` is in the capture set (all `Mats.All()`, `Prof.Reagents()`, ids passed to `Watch`), keep the lowest `minPrice`. If the list is longer than 500 rows, process 500 per 0.02 s slice; a new event restarts the pass. `COMMODITY_SEARCH_RESULTS_UPDATED(itemID)`: walk `GetNumCommoditySearchResults` / `GetCommoditySearchResultInfo` from cheapest; the unit price recorded is the weighted average of the first 20 units (or of all units if fewer), so one 1-copper bait unit does not set the price.

*Status lines*: Mercador: "dado de N h" (ok if < 48 h), "sem dado carregado", or "não instalado"; Auctionator: ready / no scan / not installed; own readings: count and age of the newest; manual: count.

**Settings** (`prices`)

| key | type | default | meaning |
|---|---|---|---|
| manual | map id -> copper | {} | prices typed by the player |
| seen | map realmKey -> map id -> {price, time} | {} | own readings |
| vendor | map id -> copper | {} | NPC prices seen by the player |
| useMercador / useAuctionator / useAux / useVendor | bool | true | sources on/off |
| baitPct | number 10..90 | 50 | below this % of the known reference a reading is bait |

**Signals.** Emits `PRECOS`. Listens `RECEITAS` (refresh capture set), `OPCAO` ("prices").

**Failure modes.** An external API error is swallowed by `pcall`, the source is skipped for 60 s and `Status` shows "erro ao ler" for it. No source at all: every price is nil and screens show "sem preço" with the hint "abra a AH e use Ler preços". Wrong realm data: readings are per realm + faction, so an alt on the other faction never sees them.

**Tests.** Order of sources with fakes for `MercadorNS` and `Auctionator`; reading 25 h old loses to Mercador but wins over nothing as `antigo`; vendor cheaper wins, manual beats vendor; Mercador `Info` raising an error -> next source, no error captured; bait 40 % refused, 60 % accepted; commodity depth average; `Converted`; `Cost` with one missing price -> unpriced 1; `Net(100) == 95`, `Net(1) == 0`; secret price ignored.

---

## 6. Bags.lua - `NS.Bags`

**Purpose.** One index of the bags, shared by all modules; emits `BOLSAS`.

**API**
- `Bags.Each(fn)`: `fn(entry)` for every filled slot, bag then slot. `entry = { bag, slot, id, link, count, quality, bound, locked, guid, new }` (fresh tables, safe to keep). `guid` from `C_Item.GetItemGUID(ItemLocation)` in `pcall`; nil if the API is missing.
- `Bags.Slot(bag, slot) -> entry or nil`: read NOW from the game, never from the index.
- `Bags.Find(guid, link) -> entry or nil`: where that very item is now (by guid; without guid: only if exactly one slot holds the same link).
- `Bags.Same(entry) -> bool`: re-reads the slot and compares guid, or link when there is no guid.
- `Bags.Count(itemID) -> number`: `C_Item.GetItemCount(id)` (bags incl. reagent bag, no bank).
- `Bags.Snapshot(ids) -> { [id] = count }`; `Bags.Delta(snapshot) -> { [id] = change }` (only non-zero).
- `Bags.Free() -> number` of free general slots.
- `Bags.List() -> { bagIndex, ... }`: 0..`NUM_BAG_SLOTS`, plus the reagent bag index if `C_Container.GetContainerNumSlots(5) > 0`.

**Rules.** Rebuild the index on `BAG_UPDATE_DELAYED` (debounce 0.1 s), `PLAYER_ENTERING_WORLD`, `PLAYER_EQUIPMENT_CHANGED`, `ITEM_LOCK_CHANGED` (locks only, no signal unless something changed). Emit `BOLSAS` after a rebuild. Disenchantable gear is only searched in general bags; reagent bag counts for materials. Rebuild works in combat (reading is allowed).

**Failure modes.** Slot with item but nil hyperlink (still loading): entry has `link = nil`; consumers must skip it, and `Bags` schedules one more rebuild after 0.5 s (max 5 in a row).

**Tests.** Item moved to another slot: `Find(guid)` returns the new slot, `Same(old)` false; two equal links without guid -> `Find` nil; `Delta` after adding 3 dust; burst of 5 events -> 1 `BOLSAS`.

---

## 7. Prof.lua - `NS.Prof`

**Purpose.** Everything about the Enchanting profession and its recipes: skill, live reading, catalogue, reagents, effect texts, availability, favourites, limits, hidden recipes, profession links. Other professions only for the links and for `Craft`.

**Recipe record** (what `Prof.Get` returns; built from saved data + live info, cached until `RECEITAS`)
`{ id = spellID, name, en, slot, effect, short, stats = { { word, value, pct }, ... }, value, reagents = { { id, count }, ... }, learned = bool, skill = number|nil, rank = number, bop = true|false|nil }`

**API**
- `Prof.Known() -> bool` character has Enchanting; `Prof.KnowsDisenchant() -> bool` (spell 13262 known).
- `Prof.Skill() -> level, max` (nil if unknown).
- `Prof.Get(spellID) -> recipe or nil`; `Prof.All(filter) -> { recipe, ... }` with `filter = { learned, slot, fav, text, available, hidden }`.
- `Prof.Learned(spellID) -> bool`.
- `Prof.Count() -> learned, catalogued`.
- `Prof.Update(byHand) -> bool, reason`: scan now, opening the window if needed (call from a click).
- `Prof.IsOpen() -> bool`: MY Enchanting window is the one loaded (not linked, not guild).
- `Prof.Label(spellID) -> string` "Slot - effect" translated; `Prof.Short(spellID) -> string` e.g. "+5 Int"; `Prof.Full(spellID) -> string` full description or "".
- `Prof.Link(spellID) -> link or name`; `Prof.Book(n) -> link or nil` (n = 1 Enchanting, 2 and 3 other professions).
- `Prof.Craftable(spellID, extra) -> number`: min over reagents of `floor((Bags.Count + (extra[id] or 0)) / need)`; 0 without reagents.
- `Prof.Missing(spellID, count) -> { { id, have, need, missing }, ... }`.
- `Prof.NeedsBoP(spellID) -> true|false|nil`; `Prof.BoPLeft(spellID) -> number or nil` casts the bags allow counting only bind-on-pickup reagents.
- `Prof.Available(spellID) -> bool, reason`: learned, not off/limit 0, not hidden, and BoP set in bags. Reasons: `"nao_aprendida"`, `"desligada"`, `"oculta"`, `"sem_bop"`.
- `Prof.Fits(spellID, itemLink) -> bool`: slot of the item is accepted (2h item takes `2h` and `weapon`; one-hand/off-hand weapons only `weapon`), and one-hand-only recipes are refused on two-handers.
- `Prof.Reagents() -> { [itemID] = true }` of all learned recipes.
- `Prof.IsFav(id)`, `Prof.ToggleFav(id)`, `Prof.Favs() -> { id, ... }`; `Prof.IsHigh(id)`, `Prof.SetHigh(id, on)` (high value tag); `Prof.IsHidden(id)`, `Prof.SetHidden(id, on)`.
- `Prof.Limit(id) -> nil | 0 | n`; `Prof.SetLimit(id, nil|0|n)`; `Prof.UseLimit(id, casts)`.
- `Prof.Strength(id) -> number` for sorting.
- `Prof.Sort(list, how)`: `"forca"` (default), `"nivel"`, `"slot"`, `"atributo"`, `"nome"`; stable; favourites first when `favFirst`.

**Rules**

*Detection.* `GetProfessions()` + `GetProfessionInfo()`, skill line 333. Fallback `IsPlayerSpell(7411)`. Disenchant: `C_SpellBook.IsSpellKnown(13262)` or `IsPlayerSpell(13262)`. If every API is missing: assume known, so the UI stays usable, and say "não consegui confirmar".

*Scan.* Triggers: `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `NEW_RECIPE_LEARNED`, `LEARNED_SPELL_IN_SKILL_LINE`, `SKILL_LINES_CHANGED`, the Update button, `/enc receitas`. Debounce 0.5 s; while the window is open and the read fails, retry 3 times, 0.5 s apart.
Refuse (with reason) when: `C_TradeSkillUI` missing; linked or guild view; base profession is not 333; `GetAllRecipeIDs` empty; no learned recipe.
For every recipe id: `GetRecipeInfo` (name, learned, difficulty), `GetRecipeSchematic(id, false).reagentSlotSchematics`: only slots that are required (`required ~= false`) and basic reagents; first option's itemID and `quantityRequired` (1 if nil). Learned ones go to `prof.recipes` (char); ALL go to `catalogo.recipes` (account, with `learned` not stored). Never delete from the catalogue. Replace `prof.recipes` completely only when at least one learned recipe was read (a half-loaded list must not wipe the book): if the new count is below 80 % of the old one, wait for a second equal read 1 s later before accepting.
Save skill, max, link of the profession (`GetTradeSkillListLink` in `pcall`, secret refused), `readAt`. Emit `RECEITAS` when something changed; print up to 6 new names (+N) and the count removed. By hand and nothing new: "em dia (N)".

*Without opening the window* (`estado.autoSync`, char, default true): on login (3 s) and on `LEARNED_SPELL_IN_SKILL_LINE`, for each catalogue id `IsPlayerSpell(id)`; adds or removes learned ids whose reagents are in the catalogue. A learned spell without catalogue data sets `prof.stale = true` ("abra Encantamento uma vez"). Hidden recipes (`oculto`) are kept separate from "learned", so the automatic sync never undoes a manual hide.

*Update by hand with the window closed*: `C_TradeSkillUI.OpenTradeSkill(333)` in `pcall`; wait for `TRADE_SKILL_SHOW` up to 3 s; failing that, "abra a janela de Encantamento e clique de novo".

*Other professions' links* (messages): on each profession window of the player, if skill line is one of 171, 164, 197, 202, 165 store its link in `prof.alt[skillLine]`; `Book(2)` and `Book(3)` are the first two in that order. `/enc links limpar` clears.

*Slot and effect.* `Vocab.SlotOfName`.

*Strength* = highest reagent item level x 10 + tier rank; unknown reagent levels count from `Mats` tier so that the order does not jump after loading. If `skill` is known, sort by skill first.

*BoP.* `NS.ItemInfo(reagent).bind == 1`; known set 12938, 12735, 12753, 13180 is BoP without waiting. nil while any reagent is loading (then `NS.WhenItem` and `RECEITAS` debounce 0.5 s).

*Short effect.* Input: `C_Spell.GetSpellDescription(id)`; empty -> `C_Spell.RequestLoadSpellData(id)`, `SPELL_DATA_LOAD_RESULT` clears the cache of that id. Until then `short = effect` (never blank). Algorithm:
 1. Lower-case, drop line breaks and punctuation except digits, `%`, spaces.
 2. Keep the text after the earliest "result" marker (to grant, to give, to increase, to add, to make, to provide, to improve, so that it, so it, so that, granting, giving); if none, drop the leading "permanently enchant a/an ..." clause. This avoids reading "armor" in "enchant a piece of chest armor".
 3. If "chance" appears: `Proc` and the effect name is what the screens show.
 4. Find stat phrases, longest first, without overlap, using `Vocab.STAT`; find numbers (with `%`) that are not inside a phrase (the 5 of "mana per 5 sec").
 5. Prefer the stat named in the recipe's own name; pair with the first free number. Otherwise pair each stat with the number after "<stat> by", else the nearest number before it within 16 characters, else after within 18. Reduce/decrease/lower before the number gives "-". At most two pairs. "Increase X by N" uses N, never another number of the sentence.
 6. School powers keep the school ("+7 Fire Power"). "All stats" is one stat.
 7. No stat but a number: "+N " and up to two following words, 12 characters. No number: effect name.
 Output strings are English ("+5 Int") because they go to customers; `stats` carries full words for the matcher. If the client is not English and the description gives nothing, use the catalogue's English fields.

*Favourites, high value, hidden, limits.* `fav` and `oculto`, `limites` per character; `altoValor` account-wide. `limites[id] = 0` off; `n` casts left; absent = no limit. `UseLimit` lowers and at 0 prints "X: acabou o limite, desliguei". The UI offers the limit on every recipe (E4E offered it only for BoP recipes; showing it always costs nothing and is more useful), but highlights BoP ones.

**Saved data**
- `prof` (char): `recipes = {}` map id -> { name, reagents }, `skill = 0`, `max = 0`, `stale = false`, `book = ""`, `alt = {}` map skillLine -> link, `readAt = 0`.
- `catalogo` (account): `recipes = {}` map id -> { en or name, locale, reagents, skill }.
- `fav = {}` -> key `fav.list` map id -> true (char); `oculto.list` (char); `limites.list` map id -> number (char); `altoValor.list` (account).

**Signals.** Emits `RECEITAS`, `PROFISSAO` (`true/false`: my Enchanting window opened/closed). Listens `BOLSAS` (availability cache, at most every 1 s).

**Failure modes.** Secret spell name -> skip recipe, not the whole scan. Recipe without schematic -> reagents empty, `Craftable` = 0 and tooltip "materiais ainda não lidos". Another profession open -> scan refused silently (not an error). No recipes at all -> screens show the "abra Encantamento uma vez" empty state with a button calling `Prof.Update(true)`.

**Tests.** Short effect: Crusader-like text with "increase strength by 100 for 15 sec" and "chance" -> Proc; "increase the Intellect of the wearer by 5" -> "+5 Int"; "restore 4 mana per 5 sec" -> "+4 MP5"; glove "increase fire damage by up to 7" named Fire Power -> "+7 Fire Power". Half list read does not wipe; guild view refused; reagent count; limit 2, `UseLimit(id,2)` -> 0 and `Available` false "desligada"; hidden survives auto sync; BoP missing -> "sem_bop"; one-hand-only refused on 2h.

---

## 8. Sound.lua - `NS.Sound`

**Purpose.** All sound cues, volume, mute, and the AFK sound profile.

**API**
- `Sound.Play(cue)`; cues: `pedido`, `entrou`, `troca`, `achado` (profitable AH item), `pronto` (disenchant done / queue has items), `clique`.
- `Sound.Test(cue)`: plays even when that cue is off (not when volume is 0).
- `Sound.Choices() -> { { key, label }, ... }`: built-in kits, plus every LibSharedMedia sound if `LibStub("LibSharedMedia-3.0", true)` exists, plus custom file entries.
- `Sound.Set(cue, choiceKey)`; `Sound.Afk(on) -> bool`; `Sound.AfkOn() -> bool`.

**Rules**
1. Nothing plays when `sound.on` is false, the cue is off, volume 0, or the same cue played less than 1 s ago.
2. Choice kinds: `kit:N` (`PlaySound`), `file:N` (`PlaySoundFile` by id), `lsm:Name`, `path:Interface\\AddOns\\Encantador\\Sounds\\x.ogg`. Defaults (game sound kits, no shipped audio files): pedido kit 5958, entrou kit 7194, troca `SOUNDKIT.IG_CHARACTER_INFO_OPEN`, achado kit 8959, pronto `SOUNDKIT.TELL_MESSAGE`, clique `SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON`. A missing `SOUNDKIT` field falls back to `TELL_MESSAGE`; if that is missing too, silence.
3. Volume 100: channel "Master". 1..99: save CVar `Sound_DialogVolume`, set the fraction, play on "Dialog", restore after 6 s (only the newest token restores) and on `PLAYER_LOGOUT`. If `Sound_EnableDialog` is 0 use Master. All CVar access in `pcall`. The saved original is also kept in `sound.saved`, so a crash in the 6 s window is repaired at next login.
4. AFK profile: saves the CVars `Sound_EnableAllSound`, `Sound_EnableSFX`, `Sound_EnableMusic`, `Sound_EnableAmbience`, `Sound_EnableDialog`, `Sound_EnableSoundWhenGameIsInBG`, `Sound_MasterVolume`; then only Master cues at `sound.afkVolume`, sound in background on. Off restores exactly. The flag and the saved values are in the DB: `/enc afk` after a reload still restores. Refused in combat.

**Settings** (`sound`): `on` true; `volume` 100 (0..100 step 5); `pedido` true; `entrou` true; `troca` false; `achado` true; `pronto` true; `clique` true (clicks inside windows are played by the Kit under `ui.clickSound`; the options page shows ONE check that sets both); `choice` {} (cue -> choiceKey); `afkVolume` 60 (1..100); `afk` false; `saved` {}.

**Tests.** Cue off -> no `PlaySound`; volume 50 changes and restores the CVar, two plays in 6 s restore once to the original; AFK on, reload (reopen DB), off -> original values.

---

## 9. ChatTab.lua - `NS.ChatTab`

**Purpose.** Optional chat window that receives everything the add-on prints.

**API**: `ChatTab.On() -> bool`; `ChatTab.SetOn(bool)`; `ChatTab.Write(text)`.

**Rules.** The file sets `NS.Sink = fn(line) -> taken` (Core's output hook: every add-on line goes through `NS.Write`; when the sink refuses or fails the line goes to the normal chat). With `estado.useChatTab` (char, default false) on: find the window by the stored name ("Encantador") over `FCF_GetNumActiveChatFrames`/10 windows, else create with `FCF_OpenNewWindow(name, true)`, never in combat nor while `C_ChatInfo.InChatMessagingLockdown()`; then `frame:AddMessage`. Lines written before `PLAYER_ENTERING_WORLD` or during lockdown wait in a queue (max 100) flushed by a 1 s ticker that stops when empty. Flash the tab when hidden (`FCF_StartAlertFlash`, in `pcall`). Keep the last 300 lines in `abaChat.lines` (char) and replay previous-session lines once under a grey "sessão anterior" line. Player closed the tab: use the main chat until the option is switched again. No free window: say so once and use the main chat. Turning off: main chat again and a note telling how to close the tab.
Errors and confirmations always reach the player: if anything in the tab path fails, `print` normally.

**Settings.** `estado.useChatTab` (char). Saved (char): `abaChat.lines` {}, `abaChat.closed` false (the player closed the tab).

**Tests.** Without `FCF_OpenNewWindow` falls back to print; 301 lines keep 300; writing during lockdown is flushed later.

---

## 10. Import.lua - `NS.Import`

**Purpose.** Before the player deletes the three old add-ons, copy THEIR OWN data (not the add-ons' texts) into Encantador. Reads the globals `Enchanting4EverDB`, `ProEnchantersOptions`, `ProEnchantersCharOptions`, `ProEnchantersLog`, `DisenchanterPlusDB`, which only exist while those add-ons are enabled.

**API**
- `Import.Available() -> { { key = "e4e"|"pe"|"dp", title, lines = { "..." }, done = time|nil }, ... }`: what would be copied, with counts.
- `Import.Run(key) -> report lines`.

**What is copied**
- e4e: favourites and limits of the current character (`chars["Name-Realm"]`), recipes and skill if ours are empty, `gold.log` and the total not covered by the log (one entry "saldo anterior"), `ignoredPlayers`, `ignoreWords`, `triggerWords`, own prices (`prices`) with their time.
- pe: `ignoredplayers`, player-added `triggerwords`, `invwords`, `filteredwords` (entries equal to PE's factory words are skipped by comparing with OUR factory list and a list of raid-marker tokens; the "feature disabled" sentence is skipped), `whispertriggers` (only commands other than help, info, addon), `QuestionTriggers.Costs` mapped by enchant name to spell id, `ProEnchantersLog` as one "saldo anterior" per customer, favourites and high value keys when the key can be mapped by name through the catalogue.
- dp: per item learned history (`items[id].EnchantingItems`): goes to `Learn.Import`; `permanentIgnoredItems` of the current character to `Guard.Never`.

Message templates are NOT copied (their default wording belongs to the old add-ons); the report says so, and the player can paste his own texts.

**Rules.** Everything in `pcall` per block; type-check each field; never overwrite something the player already set here (union for lists, keep ours for scalars); mark `import.done[key] = now`; running again asks for confirmation and does not duplicate (payments carry an `src` id). Never writes into the old add-ons' tables. When `Available()` finds something new, the welcome page and Opções > Dados show it.

**Settings.** `import.done` {}.

**Tests.** Fake DBs with wrong types do not raise; run twice -> same totals; PE sentinel sentence ignored; DP history of 1 Strange Dust x2 reaches `Learn.Import`.
