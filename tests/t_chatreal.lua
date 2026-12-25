-- Chat com o leitor de verdade (Vocab, People, City, Match, Prof): frases reais.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

function UnitName() return "Azr" end
function GetUnitName() return "Azr Teste" end
function UnitFactionGroup() return "Horde" end
function UnitClass() return "Warrior", "WARRIOR" end
function GetRealZoneText() return "Orgrimmar" end
C_Map = { GetBestMapForUnit = function() return 1454 end, GetAreaInfo = function(a) return a == 1637 and "Orgrimmar" or nil end }
local DESC = {
    [7001] = "Permanently enchant a 2H melee weapon to grant +15 Agility.",
    [7004] = "Permanently enchant a piece of chest armor to grant +7 Stamina.",
}
C_Spell = { GetSpellDescription = function(id) return DESC[id] or "" end, GetSpellName = function() end, RequestLoadSpellData = function() end }

-- livro do jogador, como o Prof salva; 7009 esta no catalogo sem ser aprendida
local MATS = { { 10940, 5 } }
EncantadorCharDB = { prof = { recipes = {
    [7001] = { name = "Enchant 2H Weapon - Agility", reagents = MATS },
    [7002] = { name = "Enchant Weapon - Crusader", reagents = MATS },
    [7003] = { name = "Enchant Weapon - Fiery Weapon", reagents = MATS },
    [7004] = { name = "Enchant Chest - Stamina", reagents = MATS },
    [7005] = { name = "Enchant Boots - Minor Speed", reagents = MATS },
} } }
EncantadorDB = { catalogo = { recipes = { [7009] = { name = "Enchant Weapon - Lifestealing", en = "Enchant Weapon - Lifestealing",
    locale = "enUS", reagents = MATS } } } }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua",
    "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Chat.lua" })
local Chat = NS.Chat
T.fire("PLAYER_ENTERING_WORLD", true, false)
T.advance(3)
ok(NS.Prof.Learned(7002) and not NS.Prof.Learned(7009), "livro de teste carregado")

local LINK = "|cffffffff|Henchant:7002|h[Enchant Weapon - Crusader]|h|r"
local wrong = {}
-- quer = "sim" ou o motivo da recusa; ids = encantamentos esperados (opcional)
local function check(rows, tag)
    for _, r in ipairs(rows) do
        local v = Chat.Evaluate(r[1], "Ana Maria", r.source or "chTrade")
        local got = v.pass and "sim" or v.reason
        local ids = table.concat(v.read.ids, ",")
        if got ~= r[2] or (r[3] and ids ~= r[3]) then
            wrong[#wrong + 1] = ("%s[%s] quer %s %s, veio %s %s"):format(tag or "", r[1], r[2], r[3] or "", tostring(got), ids)
        end
        T.passed = T.passed + 1
    end
end

local LINES = {
    -- pedidos
    { "lf enchanter crusader pst", "sim", "7002" },
    { "wtb +15 agi 2h", "sim", "7001" },
    { "any chanter around for fiery?", "sim", "7003" },
    { "LF ench crusader, will tip", "sim", "7002" },
    { "need crusader on my sword pls", "sim", "7002" },
    { "can someone enchant my boots with minor speed", "sim", "7005" },
    { "lf someone to enchant boots", "sim", "" },
    { "looking for an enchanter in org", "sim", "" },
    { "lf ench stam chest", "sim" },
    { "wtb " .. LINK, "sim", "7002" },
    { "lf enchanter pst", "sim", "" },
    -- so o encantamento, sem mais nada (genLearned)
    { "crusader", "sim", "7002" },
    { "ench crusader", "sim", "7002" },
    { "+7 stam chest", "sim", "7004" },
    { LINK, "sim", "7002" },
    -- conversa
    { "wtb enchanted leather", "sem_pedido" },
    { "wtb |cff1eff00|Hitem:8170|h[Enchanted Leather]|h|r x20", "sem_pedido" },
    { "enchanting is fun", "sem_pedido" },
    { "crusader is the best enchant for warriors", "sem_pedido" },
    { "my crusader procs a lot", "sem_pedido" },
    { "just learned " .. LINK .. " gz me", "sem_pedido" },
    { "i am an enchanter", "sem_pedido" },
    { "ench", "sem_pedido" },
    { "oh nice", "sem_pedido" },
    { "brb", "sem_pedido" },
    { "need port to org", "sem_pedido" },
    { "wtb 5 stacks runecloth", "sem_pedido" },
    { "lf tank and healer for strat", "sem_pedido" },
    { "enchanted thorium bars 2g each", "sem_pedido" },
    { "where does crusader drop?", "sem_pedido" },
    -- ofertas e filtros
    { "wts enchanting services your mats", "oferta" },
    { "lfw enchanter free enchants", "oferta" },
    { "wts crusader 10g", "oferta" },
    { "{star} lf ench crusader", "filtro" },
    -- outros motivos
    { "lf lifestealing", "nao_aprendida" },
    { "lf ench crusader in uc", "outra_cidade" },
    { "lf ench crusader in uc", "sim", "7002", source = "chWhisper" },
}
ok(#LINES >= 30, "trinta frases ou mais")
check(LINES)

-- modo amplo: a palavra de encantar sozinha basta, o resto nao muda
NS.DB().svc.strict = "amplo"
check({
    { "enchanting is fun", "sim" }, { "crusader is the best enchant for warriors", "sim", "7002" }, { "i am an enchanter", "sim" },
    { "wtb enchanted leather", "sem_pedido" }, { "my crusader procs a lot", "sem_pedido" }, { "oh nice", "sem_pedido" },
    { "wts crusader 10g", "oferta" },
}, "amplo ")
NS.DB().svc.strict = "normal"

-- sem genLearned, so com palavra de pedido
NS.DB().words.genLearned = false
check({ { "crusader", "sem_pedido" }, { "ench crusader", "sem_pedido" }, { "lf crusader", "sim", "7002" } }, "sem genLearned ")
NS.DB().words.genLearned = true

-- gatilho do jogador vale como palavra de encantar e de pedido; o de fabrica nao
Chat.SetWords("trigger", "ench, chanter, glowy, [buff my]")
check({
    { "glowy sword someday", "sim", "" }, { "buff my weapon", "sim", "" }, { "crusader glowy", "sim", "7002" },
    { "unglowy sword", "sem_pedido" }, { "enchanting is fun", "sem_pedido" }, { "wtb enchanted leather", "sem_pedido" },
    { "wts glowy sword", "oferta" },
}, "gatilho ")
local v = Chat.Evaluate("enchanting is fun", "Ana Maria", "chTrade", { all = true })
eq(v.triggers[1] and v.triggers[1].word, "ench", "acerto do gatilho de fabrica continua anotado")
eq(v.read.hasRequest, false, "mas nao vira pedido")
Chat.ResetWords("trigger")

-- anuncio de outro encantador, inclusive de quem usa este addon
local BOOK = "|cffffd000|Htrade:Player-1-0001:7411:333|h[Enchanting]|h|r"
check({
    { "[Enchanting] Chest: Stamina || Weapon: Crusader - whisper me!", "oferta" }, { BOOK .. " Chest: Stamina || Weapon: Crusader - whisper me!", "oferta" },
    { "[Enchanting] Weapon: Crusader - whisper me!", "oferta" }, { "Weapon: Crusader - whisper me!", "oferta" }, { BOOK, "oferta" },
    { BOOK .. " pst", "oferta" }, { "LFW " .. BOOK .. " Weapon: Crusader - whisper me!", "oferta" },
    { "LFW Enchanter! Your mats, tips welcome. Whisper me the enchant you need.", "oferta" }, { "LFW Enchanter! Your mats, tips welcome. Whisper me the enchant you need. " .. BOOK, "oferta" },
    { "Chest: +7 Stam, 2H Weapon: +15 Agi, Boots: Minor Speed", "oferta" }, { "chest: stamina / boots: minor speed / weapon: crusader pst me", "oferta" },
    { "Need enchants? Chest: Stamina | Weapon: Crusader | whisper me", "oferta" }, { "anyone need enchants? weapon: crusader, fiery, boots: minor speed", "oferta" },
    { "if you need an enchant: chest: stamina, weapon: crusader", "oferta" }, { "crusader, fiery, minor speed boots, msg me", "oferta" },
    { "Off-Hand: Intellect || Shoulder: Stats please whisper me", "oferta" }, { "enchanting! crusader and fiery weapon, whisper me", "oferta" },
}, "anuncio ")
-- cliente de verdade com as mesmas palavras
check({
    { "wtb +15 agi 2h, pst me", "sim", "7001" }, { "lf enchanter crusader, whisper me", "sim", "7002" }, { "LF enchanter for weapon: crusader", "sim", "7002" },
    { "wtb enchants chest: stamina, weapon: crusader", "sim" }, { "need chest: stamina and boots: minor speed pls", "sim" },
    { "can someone do weapon: crusader, boots: minor speed? whisper me", "sim" }, { "i need crusader, whisper me", "sim", "7002" },
    { "crusader pst", "sim", "7002" }, { "looking for enchanter, msg me", "sim", "" }, { "lf ench crusader, have [Alchemy] too", "sim", "7002" },
    { "lf ench crusader, can trade |Htrade:Player-1-1:2259:171|h[Alchemy]|h", "sim", "7002" },
    { "can you do crusader from " .. BOOK .. "?", "sim", "7002", source = "chWhisper" },
}, "cliente ")

if #wrong > 0 then error("frases erradas:\n" .. table.concat(wrong, "\n")) end
-- todo texto de anuncio que o proprio addon escreve
EncantadorCharDB.fav = { list = { [7001] = true, [7002] = true, [7004] = true, [7005] = true } }
NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua",
    "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Msg.lua", "Svc/Chat.lua", "Svc/Ads.lua" })
T.fire("PLAYER_ENTERING_WORLD", true, false)
T.advance(3)
local made = 0
for _, favs in ipairs({ { 7002 }, { 7001, 7002, 7004, 7005 }, { 7004, 7005 }, {} }) do
    NS.Char().fav.list = {}
    for _, id in ipairs(favs) do NS.Char().fav.list[id] = true end
    NS.Emit("RECEITAS")
    T.advance(1)
    for _, link in ipairs({ false, BOOK }) do
        NS.Prof.Book = function(n) return n == 1 and link or nil end
        for _, lfw in ipairs({ false, true }) do
            for _, gen in ipairs({ true, false }) do
                local o = NS.Char().ads
                o.lfw, o.fromFav = lfw, gen
                local ad = NS.Ads.Text()
                local got = NS.Chat.Evaluate(ad, "Outro Encantador", "chTrade")
                eq(got.pass, false, "anuncio nosso lido como cliente: " .. ad)
                made = made + 1
            end
        end
    end
end
eq(made, 32, "todas as combinacoes")

T.done("t_chatreal")
