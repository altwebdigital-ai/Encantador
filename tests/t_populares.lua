-- Os encantamentos mais procurados: o apelido que se usa no chat acha o certo?
-- Nomes e efeitos: WoW Classic. So os aprendidos respondem.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok
function IsInGroup() return false end function IsInRaid() return false end function IsInGuild() return false end
function GetRealZoneText() return "Orgrimmar" end

local W, G, C, B, F, K, S = "Weapon", "Gloves", "Chest", "Bracer", "Boots", "Cloak", "Shield"
local E = {
    [20034] = { W, "Crusader", "Permanently enchant a melee weapon to often heal for 75 to 125 and increase Strength by 100 for 15 sec when attacking in melee." },
    [13898] = { W, "Fiery Weapon", "Permanently enchant a melee weapon to often strike for 40 additional fire damage." },
    [20032] = { W, "Lifestealing", "Permanently enchant a melee weapon to often steal life from the enemy and give it to the wielder." },
    [20033] = { W, "Unholy Weapon", "Permanently enchant a melee weapon to often inflict a curse on the target, inflicting 23 to 37 Shadow damage and reducing their melee damage by 15." },
    [20029] = { W, "Icy Chill", "Permanently enchant a melee weapon to often chill the target, reducing their movement and attack speed." },
    [13915] = { W, "Demonslaying", "Permanently enchant a melee weapon to have a chance of stunning and doing heavy damage to demons." },
    [20031] = { W, "Superior Striking", "Permanently enchant a melee weapon to do 5 additional points of damage." },
    [23800] = { W, "Agility", "Permanently enchant a melee weapon to grant +15 Agility." },
    [23799] = { W, "Strength", "Permanently enchant a melee weapon to increase Strength by 15." },
    [22749] = { W, "Spell Power", "Permanently enchant a melee weapon to add up to 30 damage to spells." },
    [22750] = { W, "Healing Power", "Permanently enchant a melee weapon to add up to 55 healing to healing spells." },
    [27837] = { "2H Weapon", "Agility", "Permanently enchant a two handed melee weapon to grant +25 Agility." },
    [20030] = { "2H Weapon", "Superior Impact", "Permanently enchant a two handed melee weapon to do 9 additional points of damage." },
    [20036] = { "2H Weapon", "Major Intellect", "Permanently enchant a two handed melee weapon to add 9 Intellect." },
    [20025] = { C, "Greater Stats", "Permanently enchant a piece of chest armor to grant +4 to all stats." },
    [13941] = { C, "Stats", "Permanently enchant a piece of chest armor to grant +3 to all stats." },
    [20026] = { C, "Major Health", "Permanently enchant a piece of chest armor to grant +100 health." },
    [20028] = { C, "Major Mana", "Permanently enchant a piece of chest armor to give +100 mana." },
    [20010] = { B, "Superior Strength", "Permanently enchant bracers to increase Strength by 9." },
    [20011] = { B, "Superior Stamina", "Permanently enchant bracers to increase Stamina by 9." },
    [23802] = { B, "Healing Power", "Permanently enchant bracers to add up to 24 to healing spells." },
    [23801] = { B, "Mana Regeneration", "Permanently enchant bracers to restore 4 mana every 5 seconds." },
    [20008] = { B, "Greater Intellect", "Permanently enchant bracers to increase Intellect by 7." },
    [20012] = { G, "Greater Agility", "Permanently enchant gloves to increase Agility by 7." },
    [20013] = { G, "Greater Strength", "Permanently enchant gloves to increase Strength by 7." },
    [13948] = { G, "Minor Haste", "Permanently enchant gloves to grant a +1% attack speed bonus." },
    [13947] = { G, "Riding Skill", "Permanently enchant gloves to grant a minor movement bonus while mounted." },
    [25072] = { G, "Threat", "Permanently enchant gloves to increase threat from all attacks and spells by 2%." },
    [20023] = { F, "Greater Agility", "Permanently enchant boots to increase Agility by 7." },
    [20020] = { F, "Greater Stamina", "Permanently enchant boots to increase Stamina by 7." },
    [13890] = { F, "Minor Speed", "Permanently enchant boots to give a slight movement speed increase." },
    [20014] = { K, "Greater Resistance", "Permanently enchant a cloak to give 5 to all resistances." },
    [20015] = { K, "Superior Defense", "Permanently enchant a cloak to give 70 additional armor." },
    [13882] = { K, "Lesser Agility", "Permanently enchant a cloak to give 3 Agility." },
    [20017] = { S, "Greater Stamina", "Permanently enchant a shield to increase Stamina by 7." },
}
C_Spell = { GetSpellDescription = function(id) return E[id] and E[id][3] end, GetSpellName = function(id) return E[id] and ("Enchant " .. E[id][1] .. " - " .. E[id][2]) end }
local mine, all = {}, {}
for id, e in pairs(E) do
    local r = { { id = 14344, count = 4 }, { id = 16204, count = 10 } }
    local name = "Enchant " .. e[1] .. " - " .. e[2]
    all[id] = { en = name, name = name, locale = "enUS", reagents = r }
    if id ~= 20032 then mine[id] = { name = name, reagents = r } end          -- Lifestealing: nao aprendido
end
EncantadorDB = { catalogo = { recipes = all } }
EncantadorCharDB = { prof = { recipes = mine, skill = 300, max = 300 } }
T.item(14344, { name = "Large Brilliant Shard" }) T.item(16204, { name = "Illusion Dust" })
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Bags.lua", "Prof.lua", "Prices.lua", "Svc/People.lua", "Svc/City.lua",
    "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua", "Svc/Group.lua", "Svc/Who.lua", "Svc/Chat.lua", "Svc/Answers.lua" })
T.advance(3)

local ASK = {
    [20034] = { "crusader", "crus", "crusader weapon" }, [13898] = { "fiery", "fiery weapon" }, [20033] = { "unholy" },
    [20029] = { "icy chill", "icy" }, [13915] = { "demonslaying" }, [20031] = { "superior striking", "5 dmg" },
    [23800] = { "15 agi", "+15 agi", "15 agility", "15 agi weapon" }, [23799] = { "15 str", "+15 strength" },
    [22749] = { "spell power", "30 sp", "spellpower", "30 spell power" }, [22750] = { "55 healing", "healing power weapon", "55 heal" },
    [27837] = { "25 agi", "2h agi", "25 agi 2h" }, [20030] = { "superior impact", "9 dmg 2h" }, [20036] = { "2h int", "2h intellect" },
    [20025] = { "greater stats", "4 stats", "+4 stats", "+4 all stats", "4 stats chest" }, [13941] = { "3 stats", "+3 stats" },
    [20026] = { "100 hp", "100 health", "major health", "100 hp chest" }, [20028] = { "100 mana", "major mana" },
    [20010] = { "9 str", "9 str bracers", "str bracers" }, [20011] = { "9 stam", "9 stam bracer", "stam bracers" },
    [23802] = { "24 healing", "healing bracers" }, [23801] = { "mp5", "mp5 bracers", "mana regen" }, [20008] = { "7 int", "int bracers" },
    [20012] = { "7 agi gloves", "agi gloves" }, [20013] = { "7 str", "7 str gloves", "str gloves" },
    [13948] = { "haste gloves", "minor haste" }, [13947] = { "riding", "riding skill" }, [25072] = { "threat", "threat gloves" },
    [20023] = { "7 agi boots", "agi boots" }, [20020] = { "7 stam boots", "stam boots" }, [13890] = { "minor speed", "run speed", "speed boots" },
    [20014] = { "5 res", "5 all res cloak", "greater resistance" }, [20015] = { "70 armor", "70 armor cloak" }, [13882] = { "3 agi cloak", "agi cloak" },
    [20017] = { "7 stam shield", "stam shield" },
}
local bad, n = {}, 0
for id, list in pairs(ASK) do
    for _, q in ipairs(list) do
        n = n + 1
        local r = NS.Match.Resolve(q) or {}
        if #r ~= 1 or r[1] ~= id then
            local got = {}
            for i, x in ipairs(r) do got[i] = E[x] and (E[x][1] .. " " .. E[x][2]) or tostring(x) end
            bad[#bad + 1] = "!" .. q .. " => " .. (#got > 0 and table.concat(got, " | ") or "nada") .. "  (era " .. E[id][1] .. " " .. E[id][2] .. ")"
        end
    end
end
table.sort(bad)
if #bad > 0 then error(#bad .. " de " .. n .. " apelidos falharam:\n" .. table.concat(bad, "\n"), 0) end
T.passed = T.passed + n

-- nao aprendido: nunca oferece os materiais dele, sugere o que faco na mesma peca
NS.DB().answers.cmds = true
T.fire("CHAT_MSG_WHISPER", "!lifestealing", "Ana Maria", "", "", "", "", 0, 0, "", 0, 1, "Player-2-1") T.advance(8)
local out = table.concat(T.sentTo("Ana Maria"), "\n")
ok(out:find("I don't have", 1, true) and out:find("Lifestealing", 1, true) and not out:find("materials:", 1, true), "nao aprendido: " .. out)
T.done("mais procurados")
