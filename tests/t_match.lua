-- Leitor de texto: normalizacao, indice, certeza, tabela de frases reais, palavras do jogador.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua" })
local Match = NS.Match

-------------------------------------------------------------------------------
-- Livro de mentira: { id, nome, atributo, valor, aprendida, so uma mao }
-------------------------------------------------------------------------------
local BOOK = {
    { 101, "Enchant Bracer - Minor Stamina", "stamina", 1, true },
    { 102, "Enchant Bracer - Lesser Stamina", "stamina", 3, true },
    { 103, "Enchant Bracer - Stamina", "stamina", 5, true },
    { 104, "Enchant Bracer - Superior Stamina", "stamina", 9, true },
    { 105, "Enchant Bracer - Inferior Stamina", "stamina", 2, true },
    { 106, "Enchant Bracer - Deflection", "defense", 2, true },
    { 107, "Enchant Bracer - Mana Regeneration", "mp5", 4, true },
    { 108, "Enchant Bracer - Healing Power", "healing", 24, false },
    { 109, "Enchant Bracer - Superior Strength", "strength", 9, false },
    { 111, "Enchant Chest - Stamina", "stamina", 7, true },
    { 112, "Enchant Chest - Major Health", "health", 100, true },
    { 113, "Enchant Chest - Stats", "all stats", 3, true },
    { 114, "Enchant Chest - Greater Stats", "all stats", 4, true },
    { 121, "Enchant Cloak - Agility", "agility", 3, true },
    { 122, "Enchant Cloak - Fire Resistance", "fire resistance", 7, true },
    { 123, "Enchant Cloak - Greater Fire Resistance", "fire resistance", 15, true },
    { 124, "Enchant Cloak - Superior Defense", "armor", 70, true },
    { 131, "Enchant Gloves - Greater Agility", "agility", 7, true },
    { 132, "Enchant Gloves - Superior Agility", "agility", 15, false },
    { 133, "Enchant Gloves - Fire Power", "fire power", 20, true },
    { 134, "Enchant Gloves - Riding Skill", "mount speed", 2, true },
    { 135, "Enchant Gloves - Mining", "mining", 2, true },
    { 136, "Enchant Gloves - Advanced Mining", "mining", 5, true },
    { 141, "Enchant Boots - Minor Speed", nil, nil, true },
    { 142, "Enchant Boots - Greater Stamina", "stamina", 7, true },
    { 151, "Enchant Shield - Greater Stamina", "stamina", 7, false },
    { 161, "Enchant Weapon - Crusader", nil, nil, true },
    { 162, "Enchant Weapon - Fiery Weapon", nil, nil, true },
    { 163, "Enchant Weapon - Spell Power", "spell power", 30, true },
    { 164, "Enchant Weapon - Healing Power", "healing", 55, true },
    { 165, "Enchant Weapon - Demonslaying", nil, nil, true },
    { 166, "Enchant Weapon - Lesser Beastslayer", "beastslayer", 6, true },
    { 167, "Enchant Weapon - Lifestealing", nil, nil, false },
    { 168, "Enchant Weapon - Agility", "agility", 15, true },
    { 169, "Enchant Weapon - Icy Chill", nil, nil, true },
    { 170, "Enchant Weapon - Unholy Weapon", nil, nil, true, true },
    { 171, "Enchant Weapon - Winter's Might", "frost power", 7, true },
    { 172, "Enchant 2H Weapon - Agility", "agility", 25, false },
    { 173, "Enchant 2H Weapon - Lesser Impact", "damage", 3, true },
    { 174, "Enchant 2H Weapon - Superior Impact", "damage", 9, true },
    { 181, "Enchant Off-Hand - Superior Intellect", "intellect", 8, true },
    { 182, "Enchant Necklace - Deflection", "defense", 2, true },
    { 191, "Runed Copper Rod", nil, nil, true },
    { 192, "Minor Wizard Oil", nil, nil, false },
    { 193, "Orb of the Tides", nil, nil, true },
}
local G = { recipes = {}, oneHand = {}, favs = {} }
local function fill(rows)
    G.recipes = {}
    for _, r in ipairs(rows) do
        local slot, effect = NS.Vocab.SlotOfName(r[2])
        G.recipes[#G.recipes + 1] = { id = r[1], name = r[2], en = r[2], slot = slot, effect = effect,
            short = r[4] and ("+" .. r[4]) or effect, stats = r[3] and { { word = r[3], value = r[4] } } or {}, value = r[4],
            reagents = {}, learned = r[5], strength = r[1] }
        G.oneHand[r[1]] = r[6]
    end
end
fill(BOOK)
NS.Prof = {
    All = function() return G.recipes end,
    Learned = function(id) for _, r in ipairs(G.recipes) do if type(r) == "table" and r.id == id then return r.learned end end return false end,
    OneHandOnly = function(id) return G.oneHand[id] == true end,
    Favs = function() return G.favs end,
}
local function name(id)
    for _, r in ipairs(BOOK) do if r[1] == id then return r[2] end end
    return tostring(id)
end
local function list(t) return table.concat(t, ",") end
local function set(t) local o = {} for k in pairs(t) do o[#o + 1] = tostring(k) end table.sort(o) return table.concat(o, ",") end

-- resumo de uma leitura: "103! 131 ?103,104 -172" (! certo, ? talvez, - nao aprendida)
local function brief(r)
    local out = {}
    for _, id in ipairs(r.ids) do out[#out + 1] = id .. (r.sure[id] and "!" or "") end
    if #r.maybe > 0 then out[#out + 1] = "?" .. list(r.maybe) end
    if #r.unlearned > 0 then out[#out + 1] = "-" .. list(r.unlearned) end
    return table.concat(out, " ")
end
-- o que o Chat faria (secao 8, passo 10), sem filtros nem cidade
local function verdict(r)
    if r.isOffer then return "oferta" end
    if #r.ids + #r.maybe > 0 then
        local sure = #r.ids > 0 and #r.maybe == 0
        for _, id in ipairs(r.ids) do sure = sure and r.sure[id] end
        return (r.hasRequest or r.hasEnchant or sure) and "pedido" or "nada"
    end
    if #r.unlearned > 0 then return "nao tenho" end
    return (r.hasEnchant and r.hasRequest) and "geral" or "nada"
end


-------------------------------------------------------------------------------
-- Casos da especificacao
-------------------------------------------------------------------------------
local function read(text, assume) return Match.Read(text, assume and { assumeEnchant = true } or nil) end
local function check(text, want, msg) eq(brief(read(text)), want, msg or text) end

check("lf ench 30 spell dmg 1 hander", "163!")
check("+7 stam chest", "111!") check("stam chest +7", "111!") check("chest +7 stam", "111!") check("chest stam +7", "111!")
eq(read("+7 stam chest").how[111], "valor", "como: valor")
check("inf stam bracer", "105!") eq(read("inf stam bracer").how[105], "nome", "como: nome")
check("mjr stam chest", "", "degrau que nao existe nao vira Stamina simples")
check("fiery", "162!") check("fire weapon", "162!") check("fire on my weapon pls", "162!")
check("demon slaying wep", "165!") check("demonslayer", "165!") check("demons weapon pls", "", "demons sem slay nao e nada")
check("need beast lord pants", "", "beast sem slay")
check("lf stam on bracer and chest", "111! ?104,103,102,105,101")
check("crusader aura", "") check("crusader strike pls", "")
eq(set(read("back to back").slots), "", "back to back: nenhum slot")
eq(set(read("sup int oh").slots), "offhand", "oh = mao secundaria") check("sup int oh", "181!")
eq(set(read("oh nice").slots), "", "oh sozinho") eq(set(read("oh stam ench").slots), "", "oh so com int/spi")
eq(set(read("hands down the best").slots), "", "hands down")
eq(set(read("ench hands agi").slots), "gloves", "hands ao lado de ench")
check("+25 agi 2h", "-172", "so a nao aprendida")
eq(set(read("+25 agi 2h").openSlots), "2h", "slot aberto")
check("lf ench +99 stam chest", "", "quantidade que ninguem da")
check("crusadr", "161!", "erro de uma letra") check("crusaedr", "161!", "letras trocadas")
check("lf 15 agi gloves", "-132", "acima da minha, nao aprendida")
eq(read("lf ench 9 stam bracer +4 stats chest").sure[114], true, "numero de uma parte nao derruba a outra")
do local r = read("lf ench 9 stam bracer +4 stats chest") eq(brief(r), "104! 114!", "duas partes sem separador") eq(list(r.numbers), "9,4", "numeros") end
do local r = read("crusader? 5 gold, lvl 60") eq(#r.numbers, 0, "preco e nivel nao sao valores") eq(r.question, true, "pergunta") eq(r.hasRequest, true, "? conta como pedido") end
check("enchant 2 stam bracers pls", "?104,103,102,105,101", "2 e quantidade") check("+2 stam bracer pls", "105!", "+2 e valor")
check("unholy 2h pls", "", "so uma mao") check("crusader 2h pls", "161!", "2h aceita encantamento de arma")
check("agi 25 weapon", "", "2h numa arma: so talvez, sem palavra de encantar nao vale")
check("lf ench chest 9 stam bracer", "104!", "o numero escolhe o slot vizinho")
eq(set(read("lf ench chest 9 stam bracer").openSlots), "chest", "peitoral ficou aberto")
check("agi 15 stam 7 weapon chest", "168! 111!", "cada numero acha o seu slot")
check("orb of the tides pls", "193!") check("tides orb pls", "193!") check("lf runed copper rod", "191!")
check("wtb minor wizard oil", "-192")
check("winter's might pls", "171!")
-- atributo que nao existe no slot dito: nao cai em outro slot
check("lf ench agi bracer", "")
-- livro com um so de cada: "2 ids"
fill({ { 1, "Enchant Cloak - Agility", "agility", 3, true }, { 2, "Enchant Bracer - Stamina", "stamina", 5, true }, { 3, "Enchant Chest - Stamina", "stamina", 7, true } })
Match.Rebuild()
eq(brief(read("agi cloak and stam bracer")), "1! 2!", "dois pedidos, duas certezas")
eq(brief(read("stam on bracer and chest")), "2! 3!", "um atributo, dois slots")
eq(brief(read("bracer and chest stam")), "2! 3!", "slots antes do atributo")
-- atributos emprestam o slot seguinte
fill({ { 1, "Enchant Bracer - Agility", "agility", 1, true }, { 2, "Enchant Bracer - Stamina", "stamina", 5, true } }) Match.Rebuild()
eq(brief(read("stam and agi bracer")), "2! 1!", "dois atributos, um slot")
-- valor ainda nao lido: talvez; aprendida e nao aprendida com o mesmo sentido
fill({ { 1, "Enchant Chest - Stamina", nil, nil, true } }) Match.Rebuild()
eq(brief(read("+7 stam chest")), "?1", "sem valor lido")
fill({ { 1, "Enchant Weapon - Agility", "agility", 15, true }, { 2, "Enchant Weapon - Greater Agility", "agility", 15, false } }) Match.Rebuild()
eq(brief(read("15 agi weapon")), "1", "aprendida na frente, sem certeza")
fill({}) Match.Rebuild()
do
    local r = read("lf enchanter 7 stam chest, wts")
    eq(#r.ids, 0, "sem receitas") eq(r.hasEnchant, true, "ainda ve o encantador") eq(r.isOffer, true, "e a oferta") eq(set(r.slots), "chest", "e o slot")
end
fill(BOOK) Match.Rebuild()

-------------------------------------------------------------------------------
-- Links
-------------------------------------------------------------------------------
local function link(kind, id, label) return "|cffffffff|H" .. kind .. ":" .. id .. ":0:0|h[" .. label .. "]|h|r" end
do
    local r = read("lf " .. link("enchant", 161, "Enchant Weapon - Crusader") .. " and 7 stam chest")
    eq(brief(r), "161!", "link vence o resto") eq(r.how[161], "link", "como: link") eq(r.hasEnchant, true, "link e palavra de encantar")
    eq(brief(read(link("item", 16252, "Formula: Enchant Weapon - Crusader"))), "161!", "formula")
    eq(brief(read(link("enchant", 172, "Enchant 2H Weapon - Agility") .. " pls")), "-172", "link que nao aprendi")
    r = read("need " .. link("enchant", 999, "Enchant Ring - Nada"))
    eq(r.unknownLink, true, "link desconhecido") eq(brief(r), "", "sem ids")
    eq(read(link("spell", 133, "Fireball") .. " pls").unknownLink, false, "feitico qualquer nao e encantamento")
    eq(brief(read(link("spell", 161, "Enchant Weapon - Crusader"))), "161!", "link de feitico")
    eq(brief(read("wtb " .. link("item", 5, "Crusader's Shield of Stamina"))), "", "item comum nao vira pedido")
    eq(brief(read(link("quest", 5, "The Crusader") .. " pls")), "", "missao nao vira pedido")
    T.item(4001, { name = "Boots of X", equipLoc = "INVTYPE_FEET" })
    r = read("lf enchanter 7 stam for " .. T.items[4001].link)
    eq(brief(r), "142!", "o item linkado diz o slot") eq(set(r.slots), "boots", "slot do item")
    eq(brief(read("lf " .. link("item", 6218, "Runed Copper Rod"))), "191!", "item feito por mim")
    eq(read("|Htrade:x:1:2|h[Enchanting]|h").hasEnchant, true, "link da profissao")
end

-------------------------------------------------------------------------------
-- Frases reais. "resumo da leitura | o que o Chat faria"
-------------------------------------------------------------------------------
local LINES = {
    -- pedidos claros
    { "LF enchanter", "| geral" }, { "lf ench", "| geral" }, { "LF chanter in org pst", "| geral" },
    { "any enchanters around? will tip", "| geral" }, { "any enchanter here?", "| geral" },
    { "lf someone to enchant boots", "| geral" }, { "who will enchant my bracers?", "| geral" },
    { "LFE crusader, have mats", "161! | pedido" }, { "need crusader pls", "161! | pedido" },
    { "wtb crusader enchant 20g tip", "161! | pedido" }, { "can someone do crusader on my sword", "161! | pedido" },
    { "anyone selling crusader enchant?", "161! | pedido" }, { "crusader?", "161! | pedido" },
    { "how much for crusader", "161! | pedido" }, { "yo any1 with 30 spellpower?", "163! | pedido" },
    { "LF Enchanter: 9 stam bracers, 4 stats chest", "104! 114! | pedido" },
    { "chest 4 stats, boots 7 stam, gloves 7 agi pls", "114! 142! 131! | pedido" },
    { "lf ench 7stam boots,7agi gloves,100hp chest", "142! 131! 112! | pedido" },
    { "LF chanter +15agi and crusader for daggers", "168! 161! | pedido" },
    { "crusader+fiery pls", "161! 162! | pedido" }, { "lf 55 healing on mace", "164! | pedido" },
    { "lf ench 1h sword for lifesteal", "-167 | nao tenho" }, { "need life stealing", "-167 | nao tenho" },
    { "lf 24 healing bracers", "-108 | nao tenho" }, { "sup impact 2h pls", "174! | pedido" },
    { "lf icy chill", "169! | pedido" }, { "icy weapon ench pls", "169! | pedido" },
    { "lf ench def bracer", "106! | pedido" }, { "lf ench def neck", "182! | pedido" }, { "lf ench mp5 bracers", "107! | pedido" },
    { "mana regen bracer pls", "107! | pedido" },
    { "lf ench 20 fire gloves", "133! | pedido" }, { "15 fire cloak pls", "123! | pedido" }, { "need fr cloak ench", "?123,122 | pedido" },
    { "lf riding skill gloves", "134! | pedido" }, { "mount speed gloves pls", "134! | pedido" },
    { "adv mining gloves pls", "136! | pedido" }, { "lf ench minor speed boots", "141! | pedido" },
    { "lf 70 armor cloak", "124! | pedido" }, { "need 3 agi back enchant", "121! | pedido" }, { "lf ench agi on my back", "121! | pedido" },
    { "can u put 4 stats on my chest?", "114! | pedido" }, { "greater agi gloves pls", "131! | pedido" },
    { "ench beast slaying weapon", "166 | pedido" }, { "lf ench stam bracer", "?104,103,102,105,101 | pedido" },
    -- erros de digitacao
    { "lf enchnat 30 sp on wepon", "163! | pedido" }, { "lf ench neckless def", "182! | pedido" },
    { "encahnt cheast 100 hp pls", "112! | pedido" }, { "need fiery on my wepaon", "162! | pedido" },
    { "glvoes 7 agilty pls", "131! | pedido" },
    -- outras linguas
    { "procuro encantador vigor no peitoral", "111! | pedido" }, { "Procuro alguém para encantar botas 7 vigor", "142! | pedido" },
    { "suche verzauberer 7 ausdauer brust", "111! | pedido" }, { "Suche Rüstung 70 Umhang Verzauberung", "124! | pedido" },
    { "busco encantador agilidad capa", "121! | pedido" }, { "cherche enchanteur agilité cape", "121! | pedido" },
    { "cerco incantatore 7 agilità guanti", "131! | pedido" }, { "ищу чантера 7 выносливости на грудь", "111! | pedido" },
    { "ИЩУ ЗАЧАРОВАТЕЛЯ", "| geral" },
    -- ofertas
    { "WTS crusader 30g your mats", "161! | oferta", loose = true }, { "Enchanter LFW crusader fiery 4 stats", "161! 162! 114! | oferta" },
    { "Enchanter here! crusader, fiery, 30sp", "161! 162! 163! | oferta" }, { "I can enchant boots, pst", "| oferta" },
    { "free enchants in org today, tips welcome", "| oferta" }, { "selling fiery and crusader", "162! 161! | oferta" },
    { "crusader | fiery | 30 sp | 4 stats chest | 15 agi wep pst", "161! 162! 163! 114! 168! | oferta" },
    { "verkaufe crusader", "161! | oferta" }, { "Зачарую: крузейдер", "161! | oferta" }, { "vendo crusader", "161! | oferta" },
    -- conversa
    { "oh nice", "| nada" }, { "be right back", "| nada" }, { "back in 5 min", "| nada" }, { "hands down best guild", "| nada" },
    { "my hands are cold need sleep", "| nada" }, { "if you can hold on a sec", "| nada" }, { "darn that hurt", "| nada" },
    { "lf tank and healer for sm armory", "| nada" }, { "LFM ZG need 1 heal 2 dps", "| nada" }, { "lf port to org", "| nada" },
    { "guild charter sigs needed pls", "| nada" }, { "does anyone have the ability to help", "| nada" }, { "starts at 8 pls", "| nada" },
    { "wtb enchanted leather", "| nada" }, { "wtb fiery core x5", "| nada" }, { "WTB mining bag", "| nada" },
    { "wtb sword of agility", "| nada" }, { "WTB cloak of agility 5g", "| nada" }, { "lf rogue to open 2 chests", "| nada" },
    { "any paladin with crusader aura?", "| nada" }, { "anyone for scarlet crusade quests", "| nada" }, { "i want that ring so bad", "| nada" },
    { "sup guys", "| nada" }, { "need int gear for my mage", "| nada" }, { "unholy aura is great pls", "| nada" },
    { "where does crusader drop?", "161 | nada" }, { "wtb crusader formula", "161 | nada" },
    { "my crusader procs so much lately haha", "161 | nada" }, { "the crusader keeps proccing", "161 | nada" },
    { "got crusader on my sword and it rocks lol gz", "161 | nada" },
}
local bad = {}
for _, l in ipairs(LINES) do
    local r = read(l[1])
    local got = brief(r) .. " | " .. verdict(r)
    if got:sub(1, 1) == " " then got = got:sub(2) end
    local want = l[2]
    if l.loose then got, want = got:gsub("!", ""), want:gsub("!", "") end
    if got ~= want then bad[#bad + 1] = l[1] .. "\n      veio     " .. got .. "\n      esperado " .. want end
end
if #bad > 0 then error(#bad .. " frase(s):\n  " .. table.concat(bad, "\n  "), 0) end
ok(#LINES >= 60, "pelo menos 60 frases") T.passed = T.passed + #LINES

-- cliente ja em atendimento: atributo solto vira sugestao
eq(brief(read("also crusader", true)), "161!", "mencao") eq(brief(read("agi", true)), "?168,131,121", "sugestoes")
eq(brief(read("agi")), "", "sem contexto nao")
-- cidade
eq(set(read("ench in if").towns), "if", "in if") eq(set(read("lf enchanter if you can").towns), "", "if comum")

-------------------------------------------------------------------------------
-- Texto padronizado
-------------------------------------------------------------------------------
eq(Match.Normalize("+7 STAM, Chest!!"), " 7 stamina | chest ", "padronizado") eq(Match.Normalize(""), " ", "vazio")
eq(Match.Normalize("30sp"), " 30 spell power ", "numero colado") eq(Match.Normalize("1h 2h mp5"), " weapon 2h mp5 ", "1h, 2h e mp5 inteiros")
eq(Match.Normalize("LF  crusader!"), Match.Normalize("lf crusader"), "mesma mensagem")
eq(Match.Normalize(nil), " ", "nil") eq(Match.Normalize(T.SECRET), " ", "secreto")

-------------------------------------------------------------------------------
-- Dicionario do jogador
-------------------------------------------------------------------------------
NS.DB().words.aliases = { bufinho = "crusader", ["mata demonio"] = "demonslaying", crusader = "fiery", [5] = "x", x = {}, [""] = "y" }
eq(brief(read("bufinho pls")), "161!", "apelido") eq(brief(read("mata demônio pls")), "165!", "apelido de duas palavras")
eq(brief(read("crusader pls")), "162!", "troca do jogador vence, sem repetir em cima")
NS.DB().words.aliases = "lixo" eq(brief(read("crusader pls")), "161!", "dicionario estragado")
NS.DB().words.aliases = {}
-- gatilhos do jogador: palavra de encantar e de pedido; os de fabrica nao afrouxam a regra
NS.DB().words.trigger = { "ench", "chanter", "brilho", "[", 7 }
do local r = read("alguem com brilho") eq(r.hasEnchant and r.hasRequest, true, "gatilho proprio") end
eq(read("wtb enchanted leather").hasEnchant, false, "ench nao pega enchanted") eq(read("sembrilho").hasEnchant, false, "gatilho so no comeco da palavra")
NS.DB().words.trigger = nil

-------------------------------------------------------------------------------
-- Resolve e Search
-------------------------------------------------------------------------------
local function resolve(q) local ids, how = Match.Resolve(q) return list(ids), how end
do
    local ids, how = resolve("Enchant Bracer - Stamina") eq(ids, "103", "nome inteiro") eq(how, "nome", "exato")
    eq((resolve("bracer - STAMINA")), "103", "sem Enchant") eq((resolve("crusader")), "161", "apelido")
    eq((resolve("stam bracer")), "104,103,102,105,101", "varias, melhor primeiro") eq((resolve("lifestealing")), "167", "nao aprendida por ultimo")
    eq((resolve("nada disso")), "", "nada") eq((resolve(nil)), "", "nil") eq((resolve(T.SECRET)), "", "secreto")
end
eq(list(Match.Search("crus")), "161", "pedaco") eq(list(Match.Search("bracer superior")), "104,109", "palavras soltas, aprendida antes")
eq(list(Match.Search("bracer superior", nil, true)), "104", "so aprendidas") eq(#Match.Search("e", 5), 5, "limite")
eq(list(Match.Search("stam boots")), "142", "apelidos") eq(#Match.Search(""), 0, "vazio") eq(#Match.Search(T.SECRET), 0, "secreto")

-------------------------------------------------------------------------------
-- Frases geradas: o leitor entende as proprias frases
-------------------------------------------------------------------------------
do
    local p = Match.Phrases(104)
    ok(table.concat(p.sure, ";"):find("bracer superior stamina", 1, true), "S E") ok(table.concat(p.sure, ";"):find("9 stamina bracer", 1, true), "V W S")
    eq(list(p.alone), "9 stamina", "valor que so uma receita da") eq(list(Match.Phrases(161).alone), "crusader", "nome que fala sozinho")
    eq(list(Match.Phrases(141).alone), "", "palavra do dia a dia nunca sozinha")
    eq(list(Match.Phrases(191).sure), "runed copper rod", "vara: nome inteiro") eq(#Match.Phrases(5).sure, 0, "id desconhecido") eq(#Match.Phrases(nil).sure, 0, "nil")
    local missed = {}
    for _, r in ipairs(G.recipes) do
        local mine = Match.Phrases(r.id)
        for _, group in ipairs({ "sure", "alone" }) do
            for _, phrase in ipairs(mine[group]) do
                local got = read(phrase)
                local found = false
                for _, l in ipairs({ got.ids, got.maybe, got.unlearned }) do for _, id in ipairs(l) do found = found or id == r.id end end
                if not found then missed[#missed + 1] = r.id .. " '" .. phrase .. "' -> " .. brief(got) end
            end
        end
    end
    eq(table.concat(missed, "\n"), "", "toda frase gerada acha a propria receita")
end
do
    G.favs = { 161, 103, 172 }
    local g = Match.Generated()
    local un, le = ";" .. table.concat(g.unlearned.phrases, ";") .. ";", ";" .. table.concat(g.learned.phrases, ";") .. ";"
    ok(un:find(";lifestealing;", 1, true), "recusa lifestealing") ok(un:find(";25 agility 2h weapon;", 1, true), "recusa 25 agi 2h")
    ok(not un:find("crusader", 1, true), "nunca recusa o que tenho") ok(le:find(";crusader;", 1, true), "aceita crusader")
    ok(le:find(";runed copper rod;", 1, true), "aceita a vara")
    eq(g.unlearned.enchants, 6, "encantamentos que nao tenho") eq(g.unlearned.crafts, 1, "oleo que nao tenho")
    eq(g.learned.covered, #G.recipes - 7, "todas as minhas cobertas")
    ok(table.concat(g.fav[161], ";"):find("crusader", 1, true), "favorita") ok(not (";" .. table.concat(g.fav[103], ";") .. ";"):find(";bracer stamina;", 1, true), "frase de varios degraus nao e da favorita")
    eq(g.fav[172], nil, "favorita nao aprendida fica fora") ok(Match.Generated() == g, "guardado")
    G.recipes[1].learned = false
    ok(Match.Generated() ~= g, "refeito quando aprende") G.recipes[1].learned = true
    G.favs = {}
end

-------------------------------------------------------------------------------
-- Indice em fatias, no RECEITAS
-------------------------------------------------------------------------------
do
    local many = {}
    for i = 1, 100 do many[i] = { 1000 + i, "Enchant Ring - Zumbido" .. string.rep("a", i % 7) .. "x" .. i, nil, nil, true } end
    for _, r in ipairs(BOOK) do if r[1] == 161 then many[101] = r end end
    fill(many)
    NS.Emit("RECEITAS") NS.Emit("RECEITAS")
    eq(brief(read("crusader pls")), "161!", "indice velho ate o novo ficar pronto")
    eq(brief(read("7 stam chest")), "-111", "livro antigo ainda vale; aprendida ou nao e sempre a de agora")
    T.advance(0.45) eq(brief(read("7 stam chest")), "-111", "espera 0,5 s") T.advance(0.3)
    eq(brief(read("7 stam chest")), "", "livro novo") eq(brief(read(many[70][2])), "1070!", "todas as fatias")
    fill(BOOK) NS.Emit("RECEITAS") T.advance(1) eq(brief(read("7 stam chest")), "111!", "de volta")
    -- pacote novo: refaz sozinho
    NS.Vocab.AddPack("xxXX", { slots = { zpeito = "chest" }, stats = { zvigor = "stamina" }, request = { "zquero" } })
    eq(brief(read("zquero 7 zvigor zpeito")), "111!", "pacote de outro addon")
end

-------------------------------------------------------------------------------
-- Entradas ruins
-------------------------------------------------------------------------------
for _, v in ipairs({ T.SECRET, 5, {}, true }) do eq(#Match.Read(v).ids, 0, "entrada torta") end
eq(#Match.Read(nil).ids, 0, "nil") eq(#Match.Read("").ids, 0, "vazio") eq(#Match.Read("crusader pls", "x").ids, 1, "opts torto")
do
    local seed = 7
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648 return math.floor(seed / 65536) % n end
    for _ = 1, 40 do
        local b = {}
        for i = 1, 2000 do b[i] = string.char(rnd(256)) end
        local text = table.concat(b)
        Match.Read(text) Match.Normalize(text) Match.Search(text:sub(1, 40)) Match.Resolve(text:sub(1, 60)) Match.Compile(text:sub(1, 20), "filtro")
    end
    for _ = 1, 400 do                                   -- palavras do proprio vocabulario fora de ordem
        local pool, w = { "7", "stam", "chest", "and", "|", "oh", "back", "2h", "sup", "fire", "ench", "of", "crusader", "+4", "stats", "min", "/", "def", "lf", "xyz", "|Hitem:5|h[a]|h" }, {}
        for i = 1, 12 do w[i] = pool[rnd(#pool) + 1] end
        Match.Read(table.concat(w, " "))
    end
    T.noErrors("texto sem sentido")
end
Match.Read(("crusader "):rep(400)) Match.Read("чантер ёЖЪ нужен крусадер") T.noErrors("texto comprido e cirilico")
-- receitas tortas nao derrubam o indice
G.recipes = { "x", 5, {}, { id = "a", name = "b" }, { id = 1, name = 5 }, { id = 2, name = "Enchant Weapon - Crusader", stats = 7, slot = {}, learned = 1 },
    { id = 3, name = "Enchant Chest - Stats", stats = { 1, { word = 5 }, { word = "all stats", value = "x" }, { word = "all stats", value = 4 } }, value = "z", learned = true },
    { id = 4, name = T.SECRET }, { id = 6, name = "Enchant Weapon - Weapon" }, { id = 7, name = "Enchant" }, { id = 8, name = "" } }
Match.Rebuild() eq(brief(read("4 stats chest")), "3!", "livro torto") Match.Generated() T.noErrors("livro torto")
local realProf = NS.Prof
NS.Prof = nil Match.Rebuild() eq(#Match.Read("lf ench crusader").ids, 0, "sem Prof") NS.Prof = { All = function() error("x") end }
Match.Rebuild() eq(Match.Read("lf ench").hasRequest, true, "Prof com erro") NS.Prof = realProf
local saved = NS.DB().words NS.DB().words = nil eq(#Match.Read("oi").ids, 0, "secao sumiu") NS.DB().words = saved
fill(BOOK) Match.Rebuild()

-------------------------------------------------------------------------------
-- Palavras do jogador
-------------------------------------------------------------------------------
local function find(word, kind, text)
    local c, problem = Match.Compile(word, kind)
    if not c then return "erro", problem end
    local from, to, inside = Match.Find(text, c)
    if not from then return "" end
    return text:sub(from, to) .. (inside and " (dentro)" or "")
end
local WORDS = {
    -- palavra, tipo, texto, resultado
    { "wts", "filtro", "LF WTS crusader", "WTS" }, { "ell", "filtro", "selling", "ell" }, { "[ell]", "filtro", "selling", "" },
    { "[all] mats", "filtro", "small mats", "" }, { "[all] mats", "filtro", "have all   mats", "all   mats" },
    { "100%", "filtro", "tip 100% sure", "100%" }, { "100% legit", "filtro", "100% legit guy", "100% legit" }, { "100%", "filtro", "tip 100 sure", "" },
    { "^lf*ench", "filtro", "LF an ench", "LF an ench" }, { "^lf*ench", "filtro", "any lf ench", "" },
    { "pst$", "filtro", "crusader pst ", "pst" }, { "pst$", "filtro", "pst crusader", "" }, { "^inv$", "filtro", "inv", "inv" }, { "^inv$", "filtro", "inv me", "" },
    { "#g", "filtro", "tip 25g ok", "25g" }, { "%#g", "filtro", "tip 25g ok", "" }, { "%*", "filtro", "a*b", "*" }, { "%[x]", "filtro", "a", "erro" },
    { "%[x%]", "filtro", "[x]", "[x]" }, { "{rt1}", "filtro", "{rt1} wts", "{rt1}" }, { "[{rt1}]", "filtro", "a{rt1}b", "{rt1}" },
    { "a.b", "filtro", "axb", "" }, { "a-b(c)+?", "filtro", "x a-b(c)+? y", "a-b(c)+?" }, { "$5", "filtro", "so $5", "$5" },
    { "ação", "filtro", "UMA AÇÃO", "AÇÃO" }, { "[ação]", "filtro", "reação", "" }, { "[ação]", "filtro", "sem ação!", "ação" }, { "чант", "filtro", "ищу ЧАНТЕРА", "ЧАНТ" },
    { "ench", "gatilho", "lf Enchanter", "Ench" }, { "ench", "gatilho", "lf bench", "ench (dentro)" }, { "ench", "gatilho", "bench ench", "ench" }, { "éa", "gatilho", "réa", "éa (dentro)" },
    { "inv", "convite", "inv pls", "inv" }, { "inv", "convite", "invite", "" }, { "inv", "convite", "!inv", "" }, { "inv", "convite", "(inv)", "inv" }, { "inv me", "convite", "pls INV me", "INV me" },
    { "[", "filtro", "a", "erro" }, { "[abc", "filtro", "abc", "erro" }, { "abc]", "filtro", "abc", "erro" }, { "[]", "filtro", "a", "erro" }, { "[[a]]", "filtro", "a", "erro" },
    { "", "filtro", "a", "erro" }, { "   ", "filtro", "a", "erro" }, { "*", "filtro", "a", "erro" }, { "^$", "filtro", "a", "erro" }, { "a*b*c*d*e*f", "filtro", "a", "erro" },
}
for i, w in ipairs(WORDS) do
    local got, problem = find(w[1], w[2], w[3])
    eq(got, w[4], "palavra " .. i .. " <" .. w[1] .. "> em <" .. w[3] .. ">")
    if got == "erro" then ok(type(problem) == "string" and problem ~= "", "motivo de " .. w[1]) end
end
eq(Match.Compile(T.SECRET, "filtro"), nil, "palavra secreta") eq(Match.Compile(nil), nil, "nil") eq(Match.Find("a", nil), nil, "sem palavra compilada")
eq(Match.Find(T.SECRET, Match.Compile("a", "filtro")), nil, "texto secreto") ok(Match.Compile("abc", "filtro") == Match.Compile("abc", "filtro"), "guardada")

-------------------------------------------------------------------------------
-- Com o Prof de verdade: livro salvo + descricao do feitico -> leitura
-------------------------------------------------------------------------------
do
    local DESC = {
        [7001] = "Permanently enchant bracers to increase the Intellect of the wearer by 5.",
        [7002] = "Permanently enchant a melee weapon so that often when attacking in melee it has a chance to heal for 75 to 125 and increase Strength by 100 for 15 sec.",
        [7003] = "Permanently enchant gloves to increase fire damage by up to 7.",
        [7004] = "Permanently enchant a two-handed melee weapon to increase Agility by 25.",
        [7005] = "Permanently enchant bracers to restore 4 mana per 5 sec.",
        [7006] = "Permanently enchant a piece of chest armor to increase all stats by 4.",
        [7007] = "Permanently enchant boots to give +7 Stamina.",
        [7008] = "Permanently enchant a one-handed melee weapon to add up to 30 damage to spells.",
    }
    local NAMES = { [7001] = "Enchant Bracer - Lesser Intellect", [7002] = "Enchant Weapon - Crusader", [7003] = "Enchant Gloves - Fire Power",
        [7004] = "Enchant 2H Weapon - Agility", [7005] = "Enchant Bracer - Mana Regeneration", [7006] = "Enchant Chest - Greater Stats",
        [7007] = "Enchant Boots - Greater Stamina", [7008] = "Enchant Weapon - Spell Power" }
    C_Spell = { GetSpellDescription = function(id) return DESC[id] or "" end, RequestLoadSpellData = function() end }
    EncantadorDB, EncantadorCharDB = nil, nil
    local N = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua", "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua" })
    for id, n in pairs(NAMES) do
        N.DB().catalogo.recipes[id] = { en = n, name = n, locale = "enUS", reagents = { { id = 10940, count = 1 } } }
        if id ~= 7004 then N.Char().prof.recipes[id] = { name = n, reagents = { { id = 10940, count = 1 } } } end
    end
    N.Emit("RECEITAS") T.advance(1)
    local function b(text) return brief(N.Match.Read(text)) end
    eq(b("5 int bracer pls"), "7001!", "Prof: valor") eq(b("lf crusader"), "7002!", "Prof: proc") eq(b("7 fire gloves pls"), "7003!", "Prof: poder de fogo")
    eq(b("25 agi 2h pls"), "-7004", "Prof: nao aprendida") eq(b("4 mp5 bracer pls"), "7005!", "Prof: mp5") eq(b("4 stats chest"), "7006!", "Prof: todos os atributos")
    eq(b("7 stam boots"), "7007!", "Prof: vigor") eq(b("30 sp 1h"), "7008!", "Prof: poder magico") eq(b("30 sp 2h ench pls"), "", "Prof: so uma mao")
    eq(list(N.Match.Search("+4")), "7006,7005", "busca pelo valor curto")
    N.Prof.SetHidden(7002, true) T.advance(1) eq(b("lf crusader"), "7002!", "oculta continua reconhecida")
end
T.done("match")
