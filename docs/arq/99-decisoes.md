# 99 - Decisions and open questions

One line per decision: what -> chosen behaviour (why). E4E = Enchanting4Ever, PE = ProEnchanters, DP = DisenchanterPlus. "Option" = both behaviours kept, default named.

## 1. Requests and chat

1. Work switch: E4E on/off, PE "Work While Closed" -> one mode with three states `sempre` (default) / `janela` / `desligado` (says exactly what happens; each old behaviour is one of them).
2. Pause invites (PE) kept as a separate switch: it stops invites without stopping the list.
3. Detector: E4E cascade + PE phrase index -> one reader with one index over the catalogue, plus value, tier and slot checks (PE is better with aliases, E4E with values and tiers).
4. One evaluator for live chat, highlight and test page (E4E ran similar rules twice, PE three times: they could disagree).
5. What counts as a request: E4E asks for a request word, PE accepts the word "ench" alone -> option `svc.strict`, default normal (fewer false alarms).
6. Offers: E4E's built-in seller phrases always on; PE's word list is editable, with a short factory list. PE's words free, tips, needs, recipe, every, work, item are only suggestions (they reject customers who write "will tip").
7. E4E ignore words and PE filter words -> one list, tested on the message and on the enchant names (superset of both).
8. Trigger words: one list with PE's symbols; a trigger counts as enchant word and request word (E4E).
9. Weak words "oh", "back", "hands" need an enchant or stat word beside them (E4E weak point).
10. Repeated post: merged into the same order, silent for 60 s (E4E replaced the record and lost the typed order; PE queued again).
11. Mage request I cannot serve no longer hides an enchant request in the same line (E4E bug).
12. Unlearned enchant requests: refused by default as in PE; the reason is visible in the test page.
13. Other-town requests: E4E hides, PE filters -> one rule, needs a chosen town or being in a capital.
14. Instances: PE ignores all chat inside instances, E4E does not -> option `svc.inInstance`, default off (quiet in dungeons).
15. Channel recognition by channel id, then name (works in any language). World off by default, Services on.
16. LayerCake kept, silent when the add-on is absent.
17. Language: 10 lists of enchant names (PE) -> word packs plus the client's own names (smaller, covers slang too, extensible with `AddPack` and the player's aliases).

## 2. Invites and group

18. Group limit: E4E never above 5, PE 40 with automatic raid conversion -> option, default 5 and no conversion (converting to raid stops quest credit; the player must choose it).
19. Pending invites count as taken seats and the size is read again after the delay (PE bug).
20. Invite text: E4E at once, PE after the game's confirmation -> after confirmation, with a 1.5 s fallback (no "invite sent" when he is already in a group).
21. Re-invite: E4E fixed 60 s, PE optional minutes -> 60 s floor plus `svc.reinvite` 3 min.
22. Invite word: one switch, independent of auto invite, max 40 characters, refusals respected; one invite even if the same whisper names an enchant.
23. Uncertain matches never trigger an automatic invite (E4E allowed several uncertain ones).
24. Joins: group roster comparison instead of parsing chat sentences (any language, several at once), keeping PE's 10 s wait for leadership.
25. Auto invite and city check stay mutually exclusive (E4E).
26. /who: E4E's secure cover for all lookups, including PE's popup location button (PE's direct call may be refused).
27. Raid icon: one macro for me and customers; default none (PE) with E4E's customer icons when used.

## 3. Orders, messages, money

28. One order model for lead, job and work order; states pedido / ativo; closed ones go to a structured history (PE saved coloured text lines and parsed them back).
29. Orders survive /reload and logins up to 12 h (E4E kept active ones, PE closed all).
30. "Finalizar todos", resets and purges always ask (PE did not).
31. Limits per enchant offered on every recipe, not only on bind-on-pickup ones (superset).
32. Manual hide of a recipe is not undone by the automatic sync (PE bug).
33. Placeholders `{name}` style, PE's capital words accepted as synonyms (less risk of replacing normal words).
34. All default texts are new; empty text = message off (both).
35. Welcome on by default (PE); command help on join off by default (E4E tied it to the commands).
36. Commands: whisper only by default, first character must be `!`; group and guild are an option and stay silent on unknown words (PE answered any `!word` and could loop).
37. Questions (PE) off by default: automatic answers to strangers need the player's yes.
38. Thanks: emote + whisper, debounced 7 s by default with the amounts summed (PE option turned on; avoids two whispers in split payments).
39. What is income: only trades with a customer, a cast or materials; others are listed and can be counted with one click (E4E counted everything).
40. Gold per hour: starts at the first payment or first enchant (PE), divided by at least 15 min (E4E); one session survives /reload.
41. Payment edit / net / undo from E4E plus PE's expenses and per-customer totals: one ledger.
42. Send queue with echo (PE) is the only way out for every message; E4E's line splitting between items is used.

## 4. Trade and enchanting

43. One trade handler: PE's frozen snapshot + E4E's cast counting; if the completion message is missing, bags and gold confirm it.
44. Ready buttons: PE's rule with reservation of other customers' materials; materials still inside the trade window are not usable yet and the button says so.
45. Bar size: E4E 5, PE 10 -> default 8, 2..12, with PE's search.
46. A trade click acts once, on release (PE acted on press and release).
47. Replacing an enchant: DP confirmed anything, E4E nothing -> our button asks "Substituir X?" and then answers the game's window only for that cast; manual enchants are never auto-confirmed. Option to skip the question.
48. Own items: E4E menu and DP window -> one page with recipe list, item list, repeat and plan.
49. Busy state by real cast events, not a 5.5 s timer (DP), and an abandoned cast can never count later (E4E).
50. Crafting page reads other professions when their window opens (PE shipped thousands of ids): always right for this client.
51. Essence conversion: PE's buttons, also usable outside trades.

## 5. Disenchanting and auction house

52. Tables: E4E's percentages (agree with Auctionator's public table for Classic) over DP's flat 75/20/5; epics below 56 follow E4E (DP showed "no data").
53. Item level, never required level, as DP does on Forever.
54. Real results change the estimate: 30 virtual samples of the table against the player's own (DP only showed them).
55. Real history as share of times, most frequent sources first (DP showed quantity share, least frequent first).
56. The button is unarmed until the click and re-checks place, identity and rules (DP used stored bag/slot: could destroy the wrong item).
57. Epic off by default, unbound items only when disenchanting is the best use, sets / upgrades / enchanted items protected (DP proposed everything).
58. Failed cast: only "cannot be disenchanted" marks the item (DP ignored it for any reason).
59. No polling: the queue follows the bags. Auto-opening window is an option, default off (DP opened every 10 s).
60. Ignore: "agora não" (session), "nunca" (item id) and "guardar esta peça" (only that copy).
61. Learning reads loot window or bag difference, only while no trade, mail, bank or merchant is open.
62. Price order as in ARQUITETURA; auxForever kept between Auctionator and old readings; bait readings below 50 % refused.
63. Price of an essence without data comes from its pair (3 to 1), shown as "convertido".
64. AH purchase: check, then a different click buys one auction at the price on the button; no batch buying.
65. Item-level cap logic: scan stops when the price passes the best possible result.
66. Shopping list from Mercador's data works away from the AH, and an item can be handed to Mercador's own sniper.
67. Material search uses Auctionator when present, else the game's search; TSM only as copied text.

## 6. Interface

68. One window with 7 pages instead of about 20 windows (PE) and two docked windows; small disenchant window, trade bar, popups and gold/hour stay separate.
69. PE's detachable Enchants grid -> resizable recipe column with all the same clicks.
70. Themes: the kit's `livro` and `noite` (Mercador family); PE's per-colour editor kept as "cores próprias", live instead of reload (needs `Kit.AddTheme`).
71. Popups: E4E's cards with PE's queue (previous/next, inputs, newest first).
72. Escape: E4E's three choices; gamepad safety from PE.
73. Minimap: clicks of the three merged; middle = disenchant.
74. Version notice only over guild and group; no hidden channel.
75. Old data can be imported once per old add-on; their message texts are not copied.

## 7. Suggested changes in Core.lua / ARQUITETURA.md / Kit.lua (coordinator decides)

0. `AH/Scan.lua` was written before `30-ah.md`: the table in 30 section 1.0 lists what changes.
1. `NS.Confirm` uses one shared popup: asking a second question while the first is open replaces its callbacks (the first "No" could run the second's code). Use a queue or two dialog names.
2. Done meanwhile: `NS.Write` / `NS.Sink` is the output hook used by ChatTab.
3. `NS.SameName` cannot match "Ana" with "Ana Maria": say in ARQUITETURA that player names use `People.Key` / `People.Same`.
4. ARQUITETURA: table with the new modules; signals of `00-visao.md` section 3 (`APRENDIZADO`, not `APRENDEU`; `COMPRAS_DE`, not `COMPROU`); price sources `"aux"` and `"convertido"`; the Learn/DE lines still describe the first version (`DE.Verdict(info, opts)`, `Learn.Total`, `Learn.Reset`), the target is `20-desencantar.md`: `DE.Verdict(info, cost)`, `Learn.Stats`, `Learn.Purge`.
5. State the seeded-list rule (non-empty default tables come back after the player deletes entries).
6. State that signal listeners receive the signal name first.
7. `Kit.AddTheme(key, palette)` in `UI/Kit.lua`, needed only for the own-colours editor.
8. `NS.Slash` help does not list unknown words as errors: `/enc ajuda` prints the list today; keep.
9. tests/mock.lua will need: loot, trade, trade skill, cursor, casting and equipment-set APIs (builders can fake them at the top of their tests meanwhile).

## 8. Questions only the user can answer

1. You disenchant to sell the materials or to use them? (Default: sell, value minus 5 %.)
2. What is the smallest profit per item worth your click? (Default 20s and 20 % return.)
3. Do you want blue items bought too, and epics? (Default green and blue.)
4. Do you sell enchants to strangers often enough to want the requests popping up everywhere, or only while the window is open? (Default everywhere, never in dungeons.)
5. Will you open Enchanting once so that the add-on learns the full recipe list of your client? (Needed; replaces PE's built-in list, whose GPL file cannot be copied.)
