-- Vocabulario: letras, slots, degraus, consistencia das tabelas, pacotes de idioma.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok
local NS = T.load(base, { "Core.lua", "Data/Vocab.lua" })
local V = NS.Vocab
local function set(t) local o = {} for k in pairs(t or {}) do o[#o + 1] = tostring(k) end table.sort(o) return table.concat(o, ",") end

-- letras
eq(V.Lower("ÁÇÃO"), "áção", "acentos") eq(V.Lower("Ünïcode ÑÕ ß ×"), "ünïcode ñõ ß ×", "latinas, menos o sinal de vezes")
eq(V.Lower("ЧАНТЕР Ёж Яя Пп"), "чантер ёж яя пп", "cirilico") eq(V.Lower("ABC xyz 1"), "abc xyz 1", "ascii")
eq(V.Lower(nil), "", "nil") eq(V.Lower(T.SECRET), "", "secreto") eq(#V.Lower("ÁÇÃO ЧАН"), #"ÁÇÃO ЧАН", "mesmo tamanho")
eq(V.Fold(V.Lower("Força BRAÇADEIRA Größe ёлка")), "forca bracadeira grosse елка", "sem acento") eq(V.Fold(7), "", "Fold torto")
eq(V.Capital("ana"), "Ana", "maiuscula") eq(V.Capital("ÁLVARO"), "Álvaro", "maiuscula com acento") eq(V.Capital("жанна"), "Жанна", "cirilico")
eq(V.Capital("рита"), "Рита", "cirilico alto") eq(V.Capital("ёж"), "Ёж", "yo") eq(V.Capital(""), "", "vazia")

-- slots
eq(#V.SLOTS, 15, "quinze slots") eq(V.SLOTS[1], "chest", "comeca no peito") eq(V.SLOTS[15], "other", "termina em outros")
for _, s in ipairs(V.SLOTS) do ok(V.SlotLabel(s) ~= s and V.SLOT_EN[s], "nome de " .. s) end
eq(V.SlotLabel("bracer"), "Braçadeira", "pt") NS.DB().ui.lang = "en" eq(V.SlotLabel("bracer"), "Bracer", "en") NS.DB().ui.lang = "pt"
eq(V.SlotLabel("nada"), "nada", "desconhecido") eq(V.SlotLabel(nil), "Outros", "nil")
local function named(name, slot, effect)
    local s, e = V.SlotOfName(name)
    eq(s, slot, name .. ": slot") eq(e, effect, name .. ": efeito")
end
named("Enchant 2H Weapon - Lesser Impact", "2h", "Lesser Impact") named("Runed Golden Rod", "other", "Runed Golden Rod")
named("Enchant Weapon - Fiery Weapon", "weapon", "Fiery Weapon") named("Enchant Chest - Major Health", "chest", "Major Health")
named("Enchant Off-Hand - Superior Intellect", "offhand", "Superior Intellect") named("Enchant Necklace - Deflection", "neck", "Deflection")
named("Enchant Gloves  -  Riding Skill", "gloves", "Riding Skill") named("Formula: Enchant Boots - Minor Speed", "boots", "Minor Speed")
named("Armschiene - Ausdauer", "bracer", "Ausdauer") named("Encantar arma de duas mãos - Agilidade", "2h", "Agilidade")
named("Ench. de bracelets (Endurance)", "bracer", "Endurance") named("Encantar capa: agilidad", "cloak", "agilidad")
named("Чары для плаща", "other", "Чары для плаща") named("Чары на плащ - Ловкость", "cloak", "Ловкость")
named("Smoking Heart - Test", "other", "Smoking Heart - Test") named("Lesser Magic Wand", "other", "Lesser Magic Wand")
eq((V.SlotOfName(nil)), "other", "nil") eq((V.SlotOfName(T.SECRET)), "other", "secreto") eq((V.SlotOfName("")), "other", "vazio")
eq(set(V.SlotOfEquip("INVTYPE_2HWEAPON")), "2h,weapon", "2h aceita as duas") eq(set(V.SlotOfEquip("INVTYPE_ROBE")), "chest", "tunica")
eq(set(V.SlotOfEquip("INVTYPE_HOLDABLE")), "offhand", "segurar") eq(set(V.SlotOfEquip("INVTYPE_WEAPONOFFHAND")), "weapon", "arma na outra mao")
eq(V.SlotOfEquip("INVTYPE_TRINKET"), nil, "berloque") eq(V.SlotOfEquip(nil), nil, "nil") eq(V.SlotOfEquip(T.SECRET), nil, "secreto")
do local a = V.SlotOfEquip("INVTYPE_CHEST") a.x = true eq(set(V.SlotOfEquip("INVTYPE_CHEST")), "chest", "tabela nova a cada chamada") end

-- degraus
for w, n in pairs({ inferior = 1, minor = 2, lesser = 3, greater = 5, superior = 6, major = 7, mjr = 7, GRT = 5, sup = 6 }) do eq(V.Tier(w), n, "degrau " .. w) end
eq(V.Tier("stamina"), nil, "sem degrau") eq(V.Tier(nil), nil, "nil") eq(V.Tier(T.SECRET), nil, "secreto")

-- tabelas consistentes
local function known(text)
    if V.STATWORD[text] then return true end
    for w in text:gmatch("[^ ]+") do if not V.Known(w) then return false end end
    return true
end
for w, to in pairs(V.ALIAS) do
    ok(known(to), "alvo conhecido: " .. w .. " -> " .. to)
    ok(w == V.Fold(V.Lower(w)), "chave minuscula sem acento: " .. w)
end
local size = math.huge
for _, p in ipairs(V.PAIRS) do
    ok(known(p[2]), "alvo do par: " .. p[1]) ok(p[1]:find(" ", 1, true), "par tem duas palavras: " .. p[1])
    ok(#p[1] <= size, "da mais longa pra menor") size = #p[1]
    eq(V.Pair(p[1]), p[2], "par repetido: " .. p[1])
end
for w, to in pairs(V.TYPO) do ok(V.Known(to), "erro corrigido: " .. w) ok(not V.SLOT_WORDS[w] and not V.STATWORD[w], "erro que e palavra: " .. w) end
for text, s in pairs(V.STAT) do ok(type(s.short) == "string" and V.STATWORD[s.word], "atributo " .. text) end
eq(V.STAT["intellect"].short, "Int", "formato do Prof") eq(V.STAT["intellect"].word, "intellect", "formato do Prof")
for w in pairs(V.SLOT_WORDS) do ok(not V.STATWORD[w] and not V.ALIAS[w] and not V.FILLER[w], "slot com dois sentidos: " .. w) end
for w in pairs(V.ENCHANT_WORDS) do ok(not V.FILLER[w] and not V.SLOT_WORDS[w], "encantar com dois sentidos: " .. w) end
local request = {}
for w in pairs(V.REQUEST_WORDS) do request[w] = true end
for _, p in ipairs(V.REQUEST_PHRASES) do request[p] = true end
for _, p in ipairs(V.OFFER_PHRASES) do ok(not request[p], "pedido e oferta: " .. p) end
for _, p in ipairs(V.MAGE.offer) do ok(not request[p], "mago: pedido e oferta: " .. p) end
for _, w in ipairs({ "service", "free", "tips" }) do for _, p in ipairs(V.OFFER_PHRASES) do ok(p ~= w, w .. " sozinha nao e oferta") end end
-- palavras inglesas com outro sentido nao entram pelos pacotes
for _, w in ipairs({ "status", "force", "main", "no", "is", "in", "i", "stab", "cure", "hose", "if", "darn" }) do
    ok(not (V.ALIAS[w] or V.SLOT_WORDS[w] or V.FILLER[w] or V.SEPARATORS[w] or V.REQUEST_WORDS[w]), "pacote trouxe " .. w)
end
eq(#V.TOWNS, 6, "seis cidades")
for _, t in ipairs(V.TOWNS) do
    ok(t.areaID and t.mapID and t.name and (t.faction == "Horde" or t.faction == "Alliance") and #t.strong > 0 and t.weak, "cidade " .. t.key)
    ok(V.MAGE.portals[t.key], "portal de " .. t.key)
    for _, p in ipairs(t.strong) do ok(p ~= "if" and p ~= "darn", "palavra comum nao e cidade") end
end

-- pacotes
eq(table.concat(V.Packs(), ","), "ptBR,ptPT,esES,esMX,deDE,frFR,itIT,ruRU", "pacotes de fabrica")
eq(V.ALIAS["forca"], "strength", "forca") eq(V.SLOT_WORDS["bracadeira"], "bracer", "bracadeira") eq(V.ALIAS["ausdauer"], "stamina", "ausdauer")
local rev = V.rev
eq(V.AddPack("zz", { slots = { Zpeito = "chest", zbad = "nada", ["z duas"] = "2h", chest = "boots" }, stats = { ["Zvíg"] = "stamina", stamina = "agility" },
    tiers = { zmaior = "major", zz = "nada" }, request = { "zquero", "wts", 5 }, offer = { "zvendo", "lf" }, enchant = { "zencanta" } }), true, "pacote novo")
eq(V.rev, rev + 1, "versao mudou") eq(V.SLOT_WORDS.zpeito, "chest", "slot") eq(V.SLOT_WORDS.zbad, nil, "slot invalido") eq(V.Pair("z duas"), "2h", "slot de duas palavras")
eq(V.SLOT_WORDS.chest, "chest", "nao troca o que existe") eq(V.ALIAS.zvig, "stamina", "sem acento") eq(V.ALIAS.stamina, nil, "nao troca atributo")
eq(V.Tier("zmaior"), 7, "degrau") eq(V.Tier("zz"), nil, "degrau invalido") eq(V.REQUEST_WORDS.zquero, true, "pedido") eq(V.REQUEST_WORDS.wts, nil, "oferta nao vira pedido")
eq(V.ENCHANT_WORDS.zencanta, true, "encantar") eq(V.Known("zvig"), true, "conhecidas refeitas") eq(#V.Packs(), 9, "listado")
V.AddPack("zz", {}) eq(#V.Packs(), 9, "sem repetir") eq(V.AddPack("a", nil), false, "torto") eq(V.AddPack(nil, {}), false, "sem nome")
eq(V.AddPack("b", { slots = 5, stats = "x", request = { {} }, offer = { 7 }, enchant = false }), true, "campos tortos")
T.done("vocab")
