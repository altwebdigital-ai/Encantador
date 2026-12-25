-- Profissao: leitura das receitas, catalogo, efeito curto, limites, links.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- Cliente de mentira: profissoes, feiticos e janela
-------------------------------------------------------------------------------
local G = { open = nil, linked = false, guild = false, recipes = {}, order = {}, spells = {}, desc = {}, level = 225, max = 300,
    asked = {}, opens = 0, openWorks = true, link = "|Htrade:ench|h[Enchanting]|h" }

local function recipe(id, name, reagents, learned)
    if not G.recipes[id] then G.order[#G.order + 1] = id end
    G.recipes[id] = { recipeID = id, name = name, learned = learned ~= false, reagents = reagents or {} }
    G.spells[id] = learned ~= false or nil
end

function GetProfessions() return nil, 7, nil, 9 end
function GetProfessionInfo(i)
    if i == 7 then return "Enchanting", 1, G.level, G.max, 1, 0, 333 end
    return "Cooking", 1, 10, 75, 1, 0, 185
end
function IsPlayerSpell(id) return G.spells[id] == true end
C_SpellBook = { IsSpellKnown = function(id) return G.spells[id] == true end }
C_Spell = {
    GetSpellDescription = function(id) return G.desc[id] or "" end,
    RequestLoadSpellData = function(id) G.asked[#G.asked + 1] = id end,
    GetSpellName = function() return nil end,
    GetSpellLink = function(id) return "|Hspell:" .. id .. "|h[x]|h" end,
}
Enum.CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2, Automatic = 3 }
C_TradeSkillUI = {
    IsTradeSkillLinked = function() return G.linked end,
    IsTradeSkillGuild = function() return G.guild end,
    IsTradeSkillGuildMember = function() return false end,
    IsDataSourceChanging = function() return G.changing or false end,
    GetBaseProfessionInfo = function() return { professionID = G.open or 0, skillLevel = G.level, maxSkillLevel = G.max } end,
    GetAllRecipeIDs = function()
        local out = {}
        for i, id in ipairs(G.order) do if not G.only or i <= G.only then out[#out + 1] = id end end
        return out
    end,
    GetRecipeInfo = function(id) return G.recipes[id] end,
    GetRecipeSchematic = function(id)
        if G.noSchematic then return nil end
        local slots = {}
        for i, r in ipairs(G.recipes[id].reagents) do
            slots[i] = { reagentType = r.kind or 1, required = r.required, quantityRequired = r[2], reagents = { { itemID = r[1] }, { itemID = 1 } } }
        end
        return { reagentSlotSchematics = slots }
    end,
    GetTradeSkillListLink = function() return G.link end,
    GetRecipeLink = function(id) return G.recipes[id] and ("|Henchant:" .. id .. "|h[" .. G.recipes[id].name .. "]|h") or nil end,
    GetTradeSkillLineForRecipe = function(id) return G.lineOf and G.lineOf[id] or 0 end,
    OpenTradeSkill = function(line)
        G.opens = G.opens + 1
        if G.openWorks then
            C_Timer.After(0.2, function() G.open = line T.fire("TRADE_SKILL_SHOW") end)
        end
        return G.openReturns
    end,
}
local function open(line) G.open = line or 333 T.fire("TRADE_SKILL_SHOW") end
local function close() G.open = nil T.fire("TRADE_SKILL_CLOSE") end

local DUST, ESS, SHARD, ORB = 10940, 10939, 14344, 12811
recipe(7001, "Enchant Bracer - Lesser Intellect", { { DUST, 2 }, { ESS, 1 } })
recipe(7002, "Enchant Weapon - Crusader", { { SHARD, 4 }, { ORB, 2 } })
recipe(7003, "Enchant Gloves - Fire Power", { { SHARD, 2 }, { 7078, 4 } })
recipe(7004, "Enchant 2H Weapon - Agility", { { SHARD, 10 } })
recipe(7005, "Enchant Chest - Restore Mana", { { DUST, 5 } })
recipe(7006, "Runed Copper Rod", { { DUST, 1 }, { 6217, 1 } })
recipe(7007, "Enchant Boots - Greater Stamina", { { DUST, 6 }, { DUST, 4 }, { 99, 1, kind = 0 }, { 98, 1, required = false }, { 97, nil, kind = 2 } })
recipe(7008, "Enchant Weapon - Mighty Versatility", { { 12735, 1 }, { DUST, 1 } }, false)
G.desc[7001] = "Permanently enchant bracers to increase the Intellect of the wearer by 5."
G.desc[7002] = "Permanently enchant a melee weapon so that often when attacking in melee it has a chance to heal for 75 to 125 and increase Strength by 100 for 15 sec."
G.desc[7003] = "Permanently enchant gloves to increase fire damage by up to 7."
G.desc[7004] = "Permanently enchant a two-handed melee weapon to increase Agility by 25."
G.desc[7005] = "Permanently enchant a piece of chest armor to restore 4 mana per 5 sec."
G.desc[7007] = "Permanently enchant boots to give +7 Stamina."

T.item(DUST, { name = "Strange Dust", ilvl = 10, classID = 7 }) T.item(ESS, { name = "Greater Magic Essence", ilvl = 15, classID = 7 })
T.item(SHARD, { name = "Large Brilliant Shard", ilvl = 60, classID = 7 }) T.item(ORB, { name = "Righteous Orb", ilvl = 60, classID = 7 })
T.item(7078, { name = "Essence of Fire", ilvl = 55, classID = 7 }) T.item(6217, { name = "Copper Rod", ilvl = 5 })

-- banco estragado antes de abrir: nada disso pode dar erro
EncantadorCharDB = {
    prof = { recipes = { [1] = "x", y = {}, [2] = { name = 5, reagents = "z" } }, skill = "alto", alt = 7, book = {} },
    fav = { list = { [1] = "x", a = true } }, oculto = "x", limites = { list = { [7001] = "muito", [5] = {} } }, estado = 3,
}
EncantadorDB = { catalogo = { recipes = { [3] = false, [4] = { name = {}, reagents = { 1, { "a" }, { id = 5, count = -2 } } } } }, altoValor = 9 }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Bags.lua", "Prof.lua" })
local Prof = NS.Prof

-- vocabulario minimo (o verdadeiro e de outro arquivo)
local SLOTWORD = { chest = "chest", bracer = "bracer", gloves = "gloves", weapon = "weapon", ["2h weapon"] = "2h", boots = "boots", shield = "shield" }
local Vocab = {
    SlotOfName = function(name)
        local where, effect = name:match("^Enchant (.-) %- (.+)$")
        if not where then return "other", name end
        return SLOTWORD[where:lower()] or "other", effect
    end,
    SlotLabel = function(slot) return ({ ["2h"] = "2M", bracer = "Bracer", weapon = "Weapon" })[slot] or slot end,
    STAT = { ["intellect"] = { short = "Int", word = "intellect" }, ["mana per 5 sec"] = { short = "MP5", word = "mana regeneration" }, estranho = "x" },
}

local receitas, profissao = 0, {}
NS.Listen("RECEITAS", function() receitas = receitas + 1 end)
NS.Listen("PROFISSAO", function(_, on) profissao[#profissao + 1] = on end)
local function printed(pat)
    for i = #T.printed, 1, -1 do if T.printed[i]:find(pat, 1, true) then return T.printed[i] end end
end
local function hush() for i = #T.printed, 1, -1 do T.printed[i] = nil end end
local function char() return NS.Char() end

-------------------------------------------------------------------------------
-- Banco estragado e vazio
-------------------------------------------------------------------------------
eq(Prof.Learned(1), false, "entrada torta nao conta") eq(Prof.Get(1), nil, "sem ficha") eq(Prof.Get(4), nil, "nome torto")
eq(Prof.Get(nil), nil, "Get nil") eq(Prof.Get(T.SECRET), nil, "Get secreto") eq(Prof.Get("abc"), nil, "Get texto")
eq(#Prof.Favs(), 0, "favoritas tortas") eq(Prof.Limit(7001), nil, "limite torto") eq(Prof.Limit(5), nil, "limite tabela")
eq(Prof.Book(1), nil, "sem link") eq(Prof.Book(2), nil, "sem outra profissao")
eq(Prof.Craftable(2), 0, "receita torta") eq(#Prof.Missing(2), 0, "sem materiais") eq(next(Prof.Reagents()), nil, "nenhum material")
eq(Prof.Label(12345), "#12345", "desconhecida") eq(Prof.Full(7999), "", "sem descricao") eq(Prof.Link(nil), "", "link de nada")
eq(#Prof.All(), 0, "nada pra mostrar")
T.noErrors("banco estragado")
char().prof.recipes = {}
NS.DB().catalogo.recipes = {}
NS.RunSlash("lista") ok(printed("abra Encantamento uma vez"), "/enc lista sem receitas")
hush()

-------------------------------------------------------------------------------
-- Profissao
-------------------------------------------------------------------------------
eq((Prof.Known()), true, "tem Encantamento") eq(select(2, Prof.Known()), nil, "com certeza")
local lv, mx = Prof.Skill()
eq(lv, 225, "skill") eq(mx, 300, "maximo")
eq((Prof.KnowsDisenchant()), false, "nao sabe desencantar")
G.spells[13262] = true
eq((Prof.KnowsDisenchant()), true, "sabe desencantar")
local kp, ki, ks, kb = GetProfessions, GetProfessionInfo, IsPlayerSpell, C_SpellBook
GetProfessions = function() return 9 end
eq((Prof.Known()), false, "so culinaria") eq(Prof.Skill(), nil, "sem skill")
G.spells[7411] = true
eq((Prof.Known()), true, "pelo feitico da profissao")
G.spells[7411] = nil
GetProfessions, GetProfessionInfo, IsPlayerSpell, C_SpellBook = nil, nil, nil, nil
local known, note = Prof.Known()
eq(known, true, "sem API: supoe que tem") eq(note, "não consegui confirmar", "e avisa")
eq(select(2, Prof.KnowsDisenchant()), "não consegui confirmar", "desencantar tambem")
GetProfessions, GetProfessionInfo, IsPlayerSpell, C_SpellBook = kp, ki, ks, kb

-------------------------------------------------------------------------------
-- Leitura
-------------------------------------------------------------------------------
eq(Prof.IsOpen(), false, "janela fechada")
local r, why = Prof.Update()
eq(r, false, "sem clique nao abre") eq(why, "fechada", "motivo") eq(G.opens, 0, "nao chamou o jogo")

G.guild = true open() T.advance(4)
eq((Prof.Count()), 0, "janela da guilda recusada") eq(Prof.IsOpen(), false, "da guilda nao e minha")
G.guild, G.linked = false, true
open() T.advance(4)
eq((Prof.Count()), 0, "janela de link recusada")
G.linked = false
open(185) T.advance(4)
eq((Prof.Count()), 0, "outra profissao") eq(#profissao, 0, "sem PROFISSAO") eq(#T.printed, 0, "recusa em silencio")
close()

receitas = 0
open()
eq(profissao[1], true, "PROFISSAO true") eq(Prof.IsOpen(), true, "minha janela")
eq((Prof.Count()), 0, "espera juntar")
T.fire("TRADE_SKILL_LIST_UPDATE")
T.advance(0.7)
local learned, seen = Prof.Count()
eq(learned, 7, "aprendidas") eq(seen, 8, "catalogo tem todas") eq(receitas, 1, "um RECEITAS")
ok(printed("Receitas novas: "), "conta as novas") ok(printed("(+1)"), "ate 6 nomes e +N")
eq(char().prof.skill, 225, "skill salva") eq(char().prof.max, 300, "maximo salvo") eq(char().prof.stale, false, "em dia") eq(char().prof.readAt, NS.Now(), "hora da leitura")
eq(Prof.Book(1), G.link, "link do livro")
eq(NS.DB().catalogo.recipes[7008].en, "Enchant Weapon - Mighty Versatility", "nome em ingles")
eq(NS.DB().catalogo.recipes[7008].learned, nil, "catalogo nao diz aprendida")
eq(Prof.Learned(7008), false, "nao aprendida") eq(Prof.Learned(7001), true, "aprendida")
local boots = Prof.Get(7007)
eq(#boots.reagents, 1, "so material basico e obrigatorio") eq(boots.reagents[1].id, DUST, "po") eq(boots.reagents[1].count, 10, "mesmo item em dois espacos soma")

hush() receitas = 0
eq((Prof.Update(true)), true, "atualizar com a janela aberta")
ok(printed("Receitas em dia (7)."), "em dia") eq(receitas, 0, "nada mudou: sem sinal") eq(G.opens, 0, "ja estava aberta")

-- nome secreto: pula so aquela receita, e nao a tira do livro
local keepName = G.recipes[7001].name
G.recipes[7001].name = T.SECRET
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(3)
eq((Prof.Count()), 7, "nome secreto nao apaga") eq(Prof.Get(7001).name, keepName, "fica o nome antigo")
G.recipes[7001].name = keepName

-- lista meio carregada
hush() receitas = 0
G.only = 3
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(0.7)
eq((Prof.Count()), 7, "metade da lista nao apaga o livro")
G.only = nil
T.advance(2)
eq((Prof.Count()), 7, "carregou o resto") eq(printed("saíram"), nil, "nao anuncia saida")
G.only = 0
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(5)
eq((Prof.Count()), 7, "lista vazia nao apaga")
G.only = 3
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(0.7)
eq((Prof.Count()), 7, "primeira leitura menor: espera")
close() T.advance(3)
eq((Prof.Count()), 7, "fechou antes da segunda: fica como estava") eq(profissao[#profissao], false, "PROFISSAO false")
open() T.advance(2)
eq((Prof.Count()), 3, "duas leituras iguais: vale") ok(printed("saíram da lista: 4"), "anuncia quantas sairam")
eq(select(2, Prof.Count()), 8, "catalogo nunca encolhe")
G.only = nil
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(1)
eq((Prof.Count()), 7, "voltaram")
for _, rec in pairs(G.recipes) do rec.was, rec.learned = rec.learned, false end
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(5)
eq((Prof.Count()), 7, "nenhuma aprendida = nao carregou")
for _, rec in pairs(G.recipes) do rec.learned = rec.was end

-- tenta de novo enquanto a lista nao vem
close()
char().prof.recipes = {}
G.changing = true
open() T.advance(0.7)
eq((Prof.Count()), 0, "ainda carregando")
G.changing = false
T.advance(0.6)
eq((Prof.Count()), 7, "nova tentativa sozinha")

-- materiais que nao vieram: guarda os que ja tinha
G.noSchematic = true
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(3)
eq(#Prof.Get(7001).reagents, 2, "materiais ficam")
recipe(7009, "Enchant Chest - Health", { { DUST, 1 } })
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(3)
eq(#Prof.Get(7009).reagents, 0, "receita sem materiais lidos") eq(Prof.Craftable(7009), 0, "nao da pra contar") eq(Prof.NeedsBoP(7009), nil, "nao se sabe")
G.noSchematic = false
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(1)
eq(#Prof.Get(7009).reagents, 1, "agora leu")
G.level = 226
T.fire("SKILL_LINES_CHANGED") T.advance(2)
eq(char().prof.skill, 226, "skill subiu")

-------------------------------------------------------------------------------
-- Atualizar com a janela fechada (so por clique)
-------------------------------------------------------------------------------
close() T.advance(1) hush()
r, why = Prof.Update(true)
eq(r, true, "abrindo") eq(why, "abrindo", "motivo") eq(G.opens, 1, "abriu uma vez")
T.advance(1)
ok(printed("Receitas em dia (8)."), "leu e respondeu")
close() T.advance(1) hush()
G.openWorks = false
Prof.Update(true) T.advance(2.5)
eq(#T.printed, 0, "ainda espera") T.advance(1)
ok(printed("Abra a janela de Encantamento e clique de novo."), "nao abriu: ensina")
hush() G.openReturns = false
r, why = Prof.Update(true)
eq(r, false, "o jogo recusou") eq(why, "nao_abriu", "motivo") ok(printed("Abra a janela"), "avisa na hora")
G.openReturns = nil
hush() T.combat = true
local before = G.opens
r, why = Prof.Update(true)
eq(why, "combate", "em combate nao abre") eq(G.opens, before, "nem tenta") ok(printed("Saia do combate"), "avisa")
T.combat = false
local keepOpen = C_TradeSkillUI.OpenTradeSkill
C_TradeSkillUI.OpenTradeSkill = function() error("bloqueado") end
eq(select(2, Prof.Update(true)), "nao_abriu", "erro do jogo nao passa")
C_TradeSkillUI.OpenTradeSkill = keepOpen
local keepUI = C_TradeSkillUI
C_TradeSkillUI = nil
hush()
eq(select(2, Prof.Update(true)), "sem_api", "sem API") ok(printed("não deixa ler"), "avisa") eq(Prof.IsOpen(), false, "IsOpen sem API")
C_TradeSkillUI = keepUI
G.openWorks = true
before = G.opens
T.fire("NEW_RECIPE_LEARNED", 7001) T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7001) T.fire("SKILL_LINES_CHANGED") T.advance(10)
eq(G.opens, before, "evento e relogio nunca abrem a janela")

-------------------------------------------------------------------------------
-- Efeito curto
-------------------------------------------------------------------------------
eq(Prof.Get(7001).slot, "other", "sem vocabulario: other") eq(Prof.Get(7001).effect, "Enchant Bracer - Lesser Intellect", "e o nome inteiro")
eq(Prof.Short(7001), "+5 Int", "sem vocabulario: reserva") eq(Prof.Short(7003), "+7 Fire Power", "reserva: Fire Power") eq(Prof.Short(7005), "+4 MP5", "reserva: MP5")
NS.Vocab = Vocab
NS.Emit("RECEITAS")
local int = Prof.Get(7001)
eq(int.short, "+5 Int", "+5 Int") eq(int.slot, "bracer", "slot") eq(int.effect, "Lesser Intellect", "efeito") eq(int.rank, 3, "lesser = 3")
eq(int.value, 5, "valor") eq(int.stats[1].word, "intellect", "palavra inteira") eq(int.stats[1].value, 5, "valor do atributo") eq(int.stats[1].pct, false, "sem %")
eq(int.learned, true, "aprendida") eq(int.bop, false, "sem preso") eq(int.en, int.name, "ingles")
eq(Prof.Get(7001), int, "ficha guardada ate RECEITAS")
eq(Prof.Get(7002).short, "Proc", "Crusader dispara as vezes") eq(#Prof.Get(7002).stats, 0, "sem numero de atributo") eq(Prof.Short(7002), "Crusader", "a tela mostra o nome")
eq(Prof.Short(7003), "+7 Fire Power", "escola com Power") eq(Prof.Short(7005), "+4 MP5", "mana per 5 sec")
eq(Prof.Get(7005).stats[1].word, "mana regeneration", "NS.Vocab.STAT vale por cima da reserva")
eq(Prof.Short(7004), "+25 Agi", "agilidade") eq(Prof.Short(7007), "+7 Stam", "numero antes")
eq(Prof.Label(7004), "2M - Agility", "etiqueta traduzida") eq(Prof.Label(7006), "Runed Copper Rod", "vara")
eq(Prof.Short(7006), "Runed Copper Rod", "sem descricao: nome") eq(Prof.Full(7001), G.desc[7001], "texto inteiro")

local nextID = 8000
local function short(name, desc)
    nextID = nextID + 1
    NS.DB().catalogo.recipes[nextID] = { name = name, en = name, locale = "enUS", reagents = {} }
    G.desc[nextID] = desc
    return Prof.Get(nextID)
end
local CASES = {
    { "Enchant Chest - Greater Stats", "Permanently enchant a piece of chest armor to grant +4 to all stats.", "+4 All Stats" },
    { "Enchant Chest - Major Health", "Permanently enchant a piece of chest armor to give +1,000 health.", "+1000 HP" },
    { "Enchant Shield - Lesser Protection", "Permanently enchant a shield to increase armor by 30.", "+30 Armor" },
    { "Enchant Bracer - Deflection", "Permanently enchant bracers to increase defense by 3.", "+3 Def" },
    { "Enchant Cloak - Subtlety", "Permanently enchant a cloak to reduce threat by 2%.", "-2% Threat" },
    { "Enchant Gloves - Threat", "Permanently enchant gloves to increase threat from all attacks and spells by 2%.", "+2% Threat" },
    { "Enchant Cloak - Greater Resistance", "Permanently enchant a cloak so that it increases resistance to all schools of magic by 5.", "+5 All Res" },
    { "Enchant Cloak - Fire Resistance", "Permanently enchant a cloak to give 7 additional Fire Resistance.", "+7 Fire Res" },
    { "Enchant Weapon - Healing Power", "Permanently enchant a melee weapon to add up to 55 healing to healing spells.", "+55 Heal" },
    { "Enchant Boots - Oddity", "Permanently enchant boots to increase Strength and Stamina by 5.", "+5 Str +5 Stam" },
    { "Enchant Boots - Duo", "Permanently enchant boots to increase armor by 30 and Stamina by 5.", "+30 Armor +5 Stam" },
    { "Enchant Boots - Trio", "Permanently enchant boots to grant 1 strength, 2 agility and 3 spirit.", "+1 Str +2 Agi" },
    { "Enchant Boots - Mix", "Permanently enchant boots to give 4 health and increase movement speed by 8%.", "+4 HP +8% Move" },
    { "Enchant Cloak - Dodge", "Permanently enchant a cloak to increase your chance to dodge by 1%.", "+1% Dodge" },
    { "Enchant Chest - Absorption", "Enchant a piece of chest armor so it has a 2% chance per hit of giving you 10 points of damage absorption.", "Proc" },
    { "Enchant Boots - Minor Speed", "Permanently enchant boots to give a slight movement speed increase.", "Minor Speed" },
    { "Enchant Gloves - Cunning", "Permanently enchant gloves to grant 3 points of lockpicking.", "Cunning" },
    { "Enchant Gloves - Tailor", "Permanently enchant gloves to grant 3 points of tailor luck.", "+3 Tailor" },
    { "Enchant Boots - Rush", "Permanently enchant boots to allow a sprint for 15 sec.", "Rush" },
    { "Enchant Chest - Plain", "Permanently enchant a piece of chest armor.", "Plain" },
    { "Enchant Chest - Half", "Permanently enchant a piece of chest armor\r\nto increase |cffffffffSpirit|r by 1.5.", "+1.5 Spi" },
}
for _, c in ipairs(CASES) do eq(short(c[1], c[2]).short, c[3], c[1]) end
eq(short("Smelt", "Creates 5 bars of tin.").short, "Smelt", "fora de encantamento nao inventa numero")
eq(short("Enchant Boots - Neg", "Permanently enchant boots to decrease stealth by 3.").value, -3, "valor negativo")

-- descricao que chega depois
local late = short("Enchant Boots - Lesser Agility", nil)
eq(late.short, "Lesser Agility", "enquanto nao vem: nome do efeito")
eq(G.asked[#G.asked], nextID, "pediu ao jogo")
local asks = #G.asked
NS.Emit("RECEITAS") Prof.Get(nextID)
eq(#G.asked, asks, "nao pede duas vezes ao mesmo tempo")
G.desc[nextID] = "Permanently enchant boots to increase Agility by 3."
T.fire("SPELL_DATA_LOAD_RESULT", 999999, true) T.fire("SPELL_DATA_LOAD_RESULT", T.SECRET, true)
receitas = 0
T.fire("SPELL_DATA_LOAD_RESULT", nextID, true) T.advance(1)
eq(receitas, 1, "chegou: RECEITAS") eq(Prof.Short(nextID), "+3 Agi", "e o curto muda")
local never = short("Enchant Boots - Never", nil)
local neverID = nextID
for _ = 1, 10 do T.fire("SPELL_DATA_LOAD_RESULT", neverID, true) T.advance(1) Prof.Get(neverID) end
local n = 0
for _, id in ipairs(G.asked) do if id == neverID then n = n + 1 end end
eq(n, 3, "descricao que nunca vem: no maximo 3 pedidos") eq(never.short, "Never", "nome")
G.desc[neverID] = T.SECRET
NS.Emit("RECEITAS")
eq(Prof.Short(neverID), "Never", "descricao secreta")

-- cliente em outro idioma: numero da descricao, atributo do nome em ingles
local keepLocale = GetLocale
GetLocale = function() return "ptBR" end
local function foreign(name, desc, en)
    local rec = short(name, desc) and NS.DB().catalogo.recipes[nextID]
    rec.en, rec.locale = en, "ptBR"
    NS.Emit("RECEITAS")
    return Prof.Get(nextID)
end
local pt = foreign("Encantar Braçadeira - Intelecto Inferior", "Encanta permanentemente braçadeiras para aumentar o Intelecto em 5.", "Enchant Bracer - Lesser Intellect")
eq(pt.short, "+5 Int", "curto em ingles") eq(pt.slot, "bracer", "slot pelo nome em ingles") eq(pt.rank, 3, "degrau pelo ingles") eq(pt.name, "Encantar Braçadeira - Intelecto Inferior", "nome do cliente")
local odd = foreign("Encantar Arma - Cruzado", "Encanta uma arma para dar 100 de algo.", "Enchant Weapon - Crusader")
eq(odd.short, "Crusader", "sem atributo: efeito em ingles")
GetLocale = keepLocale
for id = 8001, nextID do NS.DB().catalogo.recipes[id] = nil end
NS.Emit("RECEITAS")

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
hush() NS.RunSlash("lista") ok(printed("Nenhum encantamento dá para fazer"), "/enc lista sem materiais")
T.put(0, 1, DUST, { count = 5 })
eq(Prof.Craftable(7001), 0, "falta essencia") eq(Prof.Craftable(7001, { [ESS] = 9 }), 2, "com o que o cliente deu") eq(Prof.Craftable(7001, "x"), 0, "extra torto")
T.put(0, 2, ESS, { count = 1 })
eq(Prof.Craftable(7001), 1, "um")
hush() NS.RunSlash("lista") ok(printed("1x Bracer - Lesser Intellect"), "/enc lista") eq(printed("Crusader"), nil, "so o que da")
NS.RunSlash("lista tudo") ok(printed("0x Weapon - Crusader"), "/enc lista tudo")
NS.RunSlash("efeitos fire") ok(printed("Fire Power = +7 Fire Power"), "/enc efeitos")
local miss = Prof.Missing(7001, 3)
eq(#miss, 2, "faltam dois tipos") eq(miss[1].id, DUST, "po") eq(miss[1].have, 5, "tem") eq(miss[1].need, 6, "precisa") eq(miss[1].missing, 1, "falta 1")
eq(#Prof.Missing(7001, 1), 0, "pra um nao falta nada")
local set = Prof.Reagents()
eq(set[DUST], true, "material usado") eq(set[12735], nil, "de receita nao aprendida nao")

-------------------------------------------------------------------------------
-- Preso ao pegar, disponivel, limite, oculta
-------------------------------------------------------------------------------
eq(Prof.NeedsBoP(7002), false, "Righteous Orb nao prende") eq(Prof.BoPLeft(7002), nil, "sem material preso")
G.recipes[7008].learned = true G.spells[7008] = true
open() T.advance(1)
eq(Prof.NeedsBoP(7008), true, "conhecido preso sem esperar o item") eq(Prof.BoPLeft(7008), 0, "nenhum na bolsa")
r, why = Prof.Available(7008)
eq(r, false, "falta o material preso") eq(why, "sem_bop", "sem_bop")
T.put(0, 3, 12735, { count = 2 })
eq((Prof.Available(7008)), true, "agora sim, na hora") eq(Prof.BoPLeft(7008), 2, "da pra dois")
eq(select(2, Prof.Available(424242)), "nao_aprendida", "nao_aprendida")
recipe(7010, "Enchant Boots - Spirit", { { 555, 1 } })
T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(1)
eq(Prof.NeedsBoP(7010), nil, "item carregando: nao se sabe")
T.item(555, { name = "Soul", bind = 1, ilvl = 40 })
receitas = 0
T.fire("GET_ITEM_INFO_RECEIVED", 555, true) T.advance(1)
eq(receitas, 1, "item chegou: RECEITAS") eq(Prof.NeedsBoP(7010), true, "preso") eq(Prof.Get(7010).bop, true, "na ficha")

eq(Prof.Limit(7001), nil, "sem limite") eq(Prof.UseLimit(7001, 5), nil, "gastar sem limite nao cria")
hush()
Prof.SetLimit(7001, 2)
eq(Prof.Limit(7001), 2, "limite 2") eq((Prof.Available(7001)), true, "ainda faz")
eq(Prof.UseLimit(7001, 2), 0, "gastou") ok(printed("Bracer - Lesser Intellect: acabou o limite, desliguei"), "avisa")
r, why = Prof.Available(7001)
eq(r, false, "desligada") eq(why, "desligada", "motivo")
hush() eq(Prof.UseLimit(7001, 1), 0, "continua em 0") eq(#T.printed, 0, "sem repetir o aviso")
Prof.SetLimit(7001, 3) Prof.UseLimit(7001) eq(Prof.Limit(7001), 2, "sem numero = 1")
Prof.UseLimit(7001, 99) eq(Prof.Limit(7001), 0, "nao fica negativo")
Prof.SetLimit(7001, nil) eq(Prof.Limit(7001), nil, "limite tirado")
Prof.SetLimit(7001, -3) eq(Prof.Limit(7001), nil, "negativo = sem limite") Prof.SetLimit(nil, 3) Prof.SetLimit(T.SECRET, 3)

receitas = 0
eq(Prof.ToggleFav(7001), true, "favorita") eq(Prof.IsFav(7001), true, "IsFav") eq(receitas, 1, "RECEITAS avisa a tela")
eq(Prof.ToggleFav(7001), false, "tirou") eq(Prof.IsFav(7001), false, "nao e mais") eq(char().fav.list[7001], nil, "sai do banco")
Prof.SetHigh(7002, true) eq(Prof.IsHigh(7002), true, "valor alto") eq(NS.DB().altoValor.list[7002], true, "da conta")
Prof.SetHigh(7002, false) eq(Prof.IsHigh(7002), false, "tirou valor alto")
Prof.SetHidden(7001, true)
eq(select(2, Prof.Available(7001)), "oculta", "oculta") eq(Prof.Learned(7001), true, "mas continua aprendida")

-------------------------------------------------------------------------------
-- Sincronia sem a janela
-------------------------------------------------------------------------------
close() T.advance(1) hush()
char().prof.recipes[7001], char().prof.recipes[7004] = nil, nil
receitas = 0
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7004) T.advance(1)
eq(Prof.Learned(7004), true, "aprendeu sem abrir a janela") eq(#Prof.Get(7004).reagents, 1, "com materiais do catalogo") eq(receitas, 1, "RECEITAS")
eq(Prof.Learned(7001), true, "voltou a aprendida") eq(Prof.IsHidden(7001), true, "a oculta segue oculta depois da sincronia")
ok(printed("Receitas novas: "), "conta quais")
Prof.SetHidden(7001, false)
eq(char().prof.stale, false, "nada pendente")
G.spells[7005] = nil
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7004) T.advance(1)
eq(Prof.Learned(7005), false, "desaprendeu uma")
G.spells[7005] = true
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7005) T.advance(1)
local full = (Prof.Count())
local keepSpells = G.spells
G.spells = {}
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7005) T.advance(1)
eq((Prof.Count()), full, "feiticos ainda nao carregados: nao apaga nada")
G.spells = { [7001] = true }
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7005) T.advance(1)
eq((Prof.Count()), full, "sumiu quase tudo: nao acredita")
G.spells = keepSpells
-- a janela mostra e IsPlayerSpell nao ve
G.spells[7006] = nil
open() T.advance(1) close() T.advance(1)
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7005) T.advance(1)
eq(Prof.Learned(7006), true, "a janela manda mais que IsPlayerSpell")
-- receita que o catalogo nao tem
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 6673) T.advance(1)
eq(char().prof.stale, false, "grito de guerra nao e receita")
G.lineOf = { [9100] = 185, [9200] = 333 }
T.fire("NEW_RECIPE_LEARNED", 9100) T.advance(1)
eq(char().prof.stale, false, "receita de culinaria")
T.fire("NEW_RECIPE_LEARNED", 9200) T.advance(1)
eq(char().prof.stale, true, "encantamento novo sem dados: abrir a janela uma vez")
T.fire("NEW_RECIPE_LEARNED", T.SECRET) T.fire("NEW_RECIPE_LEARNED") T.advance(1)
char().estado.autoSync = false
char().prof.recipes[7004] = nil
T.fire("LEARNED_SPELL_IN_SKILL_LINE", 7004) T.advance(1)
eq(Prof.Learned(7004), false, "desligada: nao sincroniza")
char().estado.autoSync = true
NS.Emit("OPCAO", "estado", "autoSync") T.advance(1)
eq(Prof.Learned(7004), true, "religou: sincroniza")
open() T.advance(1)
eq(char().prof.stale, false, "abriu: em dia")
close()

-------------------------------------------------------------------------------
-- Cabe na peca
-------------------------------------------------------------------------------
local staff = T.item(501, { equipLoc = "INVTYPE_2HWEAPON", classID = 2 })
local dagger = T.item(502, { equipLoc = "INVTYPE_WEAPON", classID = 2 })
local wrist = T.item(503, { equipLoc = "INVTYPE_WRIST", classID = 4 })
eq(Prof.Fits(7004, staff), true, "2h em 2h") eq(Prof.Fits(7004, dagger), false, "2h em uma mao") eq(Prof.Fits(7002, dagger), true, "arma em uma mao") eq(Prof.Fits(7002, staff), true, "arma em 2h")
eq(Prof.Fits(7001, wrist), true, "pulso") eq(Prof.Fits(7001, dagger), false, "pulso em arma") eq(Prof.Fits(7006, dagger), false, "vara")
eq(Prof.Fits(7001, nil), false, "sem peca") eq(Prof.Fits(7001, T.SECRET), false, "peca secreta") eq(Prof.Fits(1, wrist), false, "receita desconhecida") eq(Prof.Fits(7001, T.item(504, {})), false, "nao equipa")
recipe(7011, "Enchant Weapon - Quick Hand", { { DUST, 1 } })
G.desc[7011] = "Permanently enchant a one-handed melee weapon to increase Agility by 9."
open() T.advance(1) close()
eq(Prof.OneHandOnly(7011), true, "so uma mao") eq(Prof.Fits(7011, staff), false, "so uma mao recusada em 2h") eq(Prof.Fits(7011, dagger), true, "em uma mao vale")

-------------------------------------------------------------------------------
-- Forca, ordem, lista
-------------------------------------------------------------------------------
ok(Prof.Strength(7002) > Prof.Strength(7001), "Crusader mais forte") eq(Prof.Strength(123), 0, "desconhecida")
local st = Prof.Strength(7001)
T.items[DUST].unloaded, T.items[ESS].unloaded = true, true
NS.Emit("RECEITAS")
eq(Prof.Strength(7001), st, "material de encantar: mesma forca com ou sem o item carregado")
T.items[DUST].unloaded, T.items[ESS].unloaded = nil, nil
local all = Prof.All({ learned = true })
eq(#all, (Prof.Count()), "todas as aprendidas")
for i = 2, #all do ok(all[i - 1].strength >= all[i].strength, "da mais forte pra mais fraca") end
local ids = Prof.Sort({ 7004, 7001, 7003 }, "nome")
eq(table.concat(ids, ","), "7004,7001,7003", "aceita ids; por nome")
Prof.ToggleFav(7003)
eq(Prof.Sort({ 7004, 7001, 7003 }, "nome")[1], 7003, "favorita primeiro")
NS.DB().receitas.favFirst = false
eq(Prof.Sort({ 7004, 7001, 7003 }, "nome")[1], 7004, "sem favorita primeiro")
eq(table.concat(Prof.Sort({ 7004, 7001, 7005 }, "slot"), ","), "7005,7001,7004", "por slot")
eq(table.concat(Prof.Sort({ 7001, 7004, 7002 }, "atributo"), ","), "7004,7001,7002", "por atributo, sem atributo no fim")
eq(Prof.Sort({ 7004, 7001 }, "nivel")[1], 7001, "nivel: a mais baixa primeiro") eq(Prof.Sort({ 7001, 7004 })[1], 7004, "forca e o padrao")
NS.DB().catalogo.recipes[7001].skill = 300 NS.DB().catalogo.recipes[7004].skill = 290 NS.Emit("RECEITAS")
eq(Prof.Get(7001).skill, 300, "skill exigida do catalogo") eq(Prof.Sort({ 7004, 7001 })[1], 7001, "skill conhecida vale antes da forca")
NS.DB().receitas.favFirst = true
eq(#Prof.Sort(nil), 0, "Sort de nada") eq(#Prof.Sort({ 999999, "x" }), 2, "Sort com lixo")
eq(Prof.Favs()[1], 7003, "Favs") eq(#Prof.Favs(), 1, "uma")
eq(#Prof.All({ slot = "bracer" }), 1, "por slot") eq(#Prof.All({ fav = true }), 1, "por favorita") eq(Prof.All({ text = "  INTEL " })[1].id, 7001, "por texto") eq(Prof.All({ text = "+25 agi" })[1].id, 7004, "pelo efeito curto")
eq(#Prof.All({ text = "%" }), 0, "simbolo nao e padrao")
Prof.SetHidden(7001, true)
eq(#Prof.All({ slot = "bracer" }), 0, "oculta fica fora") eq(#Prof.All({ hidden = true }), 1, "so as ocultas") eq(#Prof.All({ slot = "bracer", hidden = "todas" }), 1, "todas")
Prof.SetHidden(7001, false)
Prof.SetLimit(7001, 0)
for _, rec in ipairs(Prof.All({ available = true })) do ok(rec.id ~= 7001 and rec.learned, "so o que da pra oferecer") end
Prof.SetLimit(7001, nil)

-------------------------------------------------------------------------------
-- Links e comandos
-------------------------------------------------------------------------------
eq(Prof.Link(7001), "|Henchant:7001|h[Enchant Bracer - Lesser Intellect]|h", "link da receita")
eq(Prof.Link(31337), "|Hspell:31337|h[x]|h", "link do feitico")
C_Spell.GetSpellLink = nil
eq(Prof.Link(31337), "#31337", "sem link nenhum")
G.link = "|Htrade:cook|h[Cooking]|h" open(185)
G.link = "|Htrade:tail|h[Tailoring]|h" open(197)
G.link = "|Htrade:alch|h[Alchemy]|h" open(171)
eq(Prof.Book(2), "|Htrade:alch|h[Alchemy]|h", "alquimia vem antes") eq(Prof.Book(3), "|Htrade:tail|h[Tailoring]|h", "alfaiataria") eq(Prof.Book(4), nil, "culinaria nao entra")
G.linked = true G.link = "|Htrade:dele|h[x]|h" open(171)
eq(Prof.Book(2), "|Htrade:alch|h[Alchemy]|h", "link de outro jogador nao entra")
G.linked = false G.link = T.SECRET open(171)
eq(Prof.Book(2), "|Htrade:alch|h[Alchemy]|h", "link secreto recusado")
close() T.advance(2) hush()
NS.RunSlash("links") ok(printed("Alchemy"), "/enc links")
NS.RunSlash("links limpar") eq(Prof.Book(2), nil, "limpou") ok(Prof.Book(1), "o de Encantamento fica")
NS.RunSlash("catalogo") ok(printed("Catálogo: 11 receitas"), "/enc catalogo")
before = G.opens
G.link = "|Htrade:ench|h[Enchanting]|h"
NS.RunSlash("receitas") eq(G.opens, before + 1, "/enc receitas abre a janela") T.advance(2)
close()
T.noErrors("ate aqui")

-------------------------------------------------------------------------------
-- Reabrir o jogo: o livro salvo basta; login sincroniza sozinho
-------------------------------------------------------------------------------
local count = (Prof.Count())
T.advance(1)
_G.EncantadorNS = nil
NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Bags.lua", "Prof.lua" })
EncantadorCharDB.prof.recipes[7001] = nil
eq((NS.Prof.Count()), count - 1, "livro salvo")
T.advance(4)
eq((NS.Prof.Count()), count, "3 s depois do login, sincronizou")

-------------------------------------------------------------------------------
-- Semente (Data/Enchants.lua)
-------------------------------------------------------------------------------
local E = NS.Enchants
eq(type(E.Seed()), "table", "Seed e tabela")
local function check(seed)
    for id, e in pairs(seed) do
        ok(type(id) == "number", "id numerico") ok(type(e.en) == "string" and e.en ~= "", "nome")
        ok(type(e.skill) == "number" and e.skill >= 1 and e.skill <= 300, "skill 1..300")
        ok(#e.reagents >= 1, "material")
        for _, m in ipairs(e.reagents) do ok((m.count or m[2]) >= 1 and (m.id or m[1]) > 0, "quantidade") end
    end
end
check(E.Seed())
local sample = { [7777] = { en = "Enchant Shield - Stamina", skill = 155, reagents = { { DUST, 3 } } } }
check(sample)
E.Seed = function() return sample end
local fromSeed = NS.Prof.Get(7777)
eq(fromSeed.learned, false, "da semente: nao aprendida") eq(fromSeed.skill, 155, "skill da semente") eq(fromSeed.reagents[1].count, 3, "materiais da semente")
E.Seed = function() return "x" end
NS.Emit("RECEITAS")
eq(NS.Prof.Get(7777), nil, "semente torta")
NS.Enchants = nil
eq(NS.Prof.Get(7777), nil, "sem o arquivo da semente")

T.done("prof")
