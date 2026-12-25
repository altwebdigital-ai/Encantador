-- Encantador - icone de encantamento: a peca encantada (espada, bota, luva...) num
-- espaco escuro como o da bolsa, com neon na cor do efeito e um selo do efeito.
--   local i = NS.Kit.EnchantIcon(parent, 30)   i:SetEnchant(receita ou id, apagado)
--   NS.Kit.EnchantColor(receita) -> r, g, b

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
local Kit = NS.Kit

local type, ipairs, tostring, tonumber, pcall = type, ipairs, tostring, tonumber, pcall
local floor, max = math.floor, math.max
local PATH = "Interface\\Icons\\"

local SLOT = {
    chest = "INV_Chest_Cloth_17", cloak = "INV_Misc_Cape_18", bracer = "INV_Bracer_07", gloves = "INV_Gauntlets_17",
    boots = "INV_Boots_05", weapon = "INV_Sword_27", ["2h"] = "INV_Axe_09", shield = "INV_Shield_04",
    neck = "INV_Jewelry_Necklace_07", offhand = "INV_Misc_Orb_01", ring = "INV_Jewelry_Ring_03",
    head = "INV_Helmet_08", legs = "INV_Pants_08", shoulder = "INV_Shoulder_09", other = "INV_Misc_Rune_01",
}
-- { r, g, b, selo }
local GOLD, ORANGE, GREEN, CYAN, BLUE, PURPLE, RED, WHITE = { 1, 0.80, 0.10 }, { 1, 0.42, 0.05 }, { 0.15, 1, 0.25 }, { 0.10, 0.90, 1 },
    { 0.20, 0.50, 1 }, { 0.75, 0.25, 1 }, { 1, 0.15, 0.20 }, { 0.90, 0.95, 1 }
-- nome do efeito (ingles): vale antes do atributo; o mais especifico primeiro
local BY_NAME = {
    { "crusader", GOLD, "Spell_Holy_CrusaderStrike" }, { "fiery", ORANGE, "Spell_Fire_Fire" }, { "lifestealing", RED, "Spell_Shadow_LifeDrain02" },
    { "unholy", PURPLE, "Spell_Shadow_CurseOfMannoroth" }, { "icy", CYAN, "Spell_Frost_FrostShock" }, { "demonslay", PURPLE, "Spell_Shadow_SummonFelHunter" },
    { "elemental", CYAN, "Spell_Nature_Lightning" }, { "beast", GREEN, "Ability_Hunter_BeastTaming" }, { "winter", CYAN, "Spell_Frost_FrostBolt02" },
    { "fire", ORANGE, "Spell_Fire_Fire" }, { "frost", CYAN, "Spell_Frost_FrostBolt02" }, { "shadow", PURPLE, "Spell_Shadow_ShadowBolt" },
    { "striking", RED, "Ability_Warrior_SavageBlow" }, { "impact", RED, "Ability_Warrior_SavageBlow" }, { "absorption", GOLD, "Spell_Holy_PowerWordShield" },
    { "resist", WHITE, "Spell_Frost_WizardMark" },
}
local BY_STAT = {
    strength = { RED, "Spell_Nature_Strength" }, agility = { GREEN, "Spell_Holy_BlessingOfAgility" }, stamina = { ORANGE, "Spell_Holy_WordFortitude" },
    intellect = { BLUE, "Spell_Holy_MagicalSentry" }, spirit = { WHITE, "Spell_Holy_DivineSpirit" }, ["all stats"] = { GOLD, "Spell_Nature_Regeneration" },
    health = { RED, "INV_Potion_54" }, mana = { BLUE, "INV_Potion_76" }, mp5 = { BLUE, "Spell_Magic_ManaGain" }, hp5 = { RED, "INV_Potion_54" },
    armor = { WHITE, "INV_Shield_06" }, defense = { WHITE, "Ability_Defend" }, block = { WHITE, "Ability_Defend" },
    ["spell power"] = { PURPLE, "Spell_Nature_WispSplode" }, healing = { GOLD, "Spell_Holy_FlashHeal" }, damage = { RED, "Ability_Warrior_SavageBlow" },
    ["attack power"] = { RED, "Ability_Warrior_BattleShout" }, ["all resistance"] = { WHITE, "Spell_Frost_WizardMark" },
    crit = { RED, "Ability_CriticalStrike" }, haste = { ORANGE, "Ability_Warrior_InnerRage" }, dodge = { GREEN, "Ability_Rogue_Feint" },
    ["movement speed"] = { CYAN, "Ability_Rogue_Sprint" }, ["mount speed"] = { CYAN, "Ability_Mount_RidingHorse" }, threat = { RED, "Ability_Physical_Taunt" },
    stealth = { PURPLE, "Ability_Stealth" }, mining = { ORANGE, "Trade_Mining" }, herbalism = { GREEN, "Trade_Herbalism" },
    fishing = { CYAN, "Trade_Fishing" }, skinning = { ORANGE, "INV_Misc_Pelt_Wolf_01" },
}

local function Look(r)
    if type(r) ~= "table" then return WHITE end
    local name = tostring(r.effect or ""):lower()
    for _, row in ipairs(BY_NAME) do
        if name:find(row[1], 1, true) then return row[2], row[3] end
    end
    local s = type(r.stats) == "table" and r.stats[1]
    local row = type(s) == "table" and BY_STAT[s.word]
    if row then return row[1], row[2] end
    return r.slot == "other" and CYAN or WHITE
end

function Kit.EnchantColor(r)
    local c = Look(r)
    return c[1], c[2], c[3]
end

-- textura que este cliente nao tem: sem selo, nunca um quadrado verde
local function Exists(path)
    if type(GetFileIDFromPath) ~= "function" then return true end
    local ok, id = pcall(GetFileIDFromPath, path)
    return not ok or NS.IsSecret(id) or (tonumber(id) or 0) ~= 0
end

function Kit.EnchantIcon(parent, size)
    size = size or 30
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    local neon = f:CreateTexture(nil, "BACKGROUND")
    neon:SetPoint("CENTER")
    neon:SetSize(size * 2, size * 2)
    neon:SetTexture(Kit.ART .. "Neon")
    local back = Kit.Fill(f, "black", 1, "BORDER")
    back:SetAllPoints()
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 2, -2)
    f.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    -- a borda acesa por cima do icone
    local rim = Kit.Edges(f, { 1, 1, 1 }, 1, 1, "OVERLAY")
    local n = max(9, floor(size * 0.44))
    local plate = Kit.Fill(f, "black", 1, "OVERLAY")
    plate:SetSize(n + 2, n + 2)
    plate:SetPoint("BOTTOMRIGHT", 3, -3)
    f.badge = f:CreateTexture(nil, "OVERLAY", nil, 3)
    f.badge:SetSize(n, n)
    f.badge:SetPoint("CENTER", plate, "CENTER")
    f.neon = neon

    function f:SetEnchant(r, off)
        if type(r) == "number" and NS.Prof then
            local ok, got = NS.Safe(NS.Prof.Get, r)
            r = ok and got or nil
        end
        self:SetShown(type(r) == "table")
        if type(r) ~= "table" then return end
        local c, badge = Look(r)
        neon:SetVertexColor(c[1], c[2], c[3])
        neon:SetAlpha(off and 0.25 or 1)
        rim:Set({ c[1], c[2], c[3] }, off and 0.4 or 1)
        Kit.SetIcon(self.icon, PATH .. (SLOT[r.slot or "other"] or SLOT.other))
        self.icon:SetDesaturated(off and true or false)
        local path = badge and PATH .. badge
        local on = path ~= nil and path ~= false and Exists(path)
        plate:SetShown(on)
        self.badge:SetShown(on)
        if on then
            Kit.SetIcon(self.badge, path)
            self.badge:SetDesaturated(off and true or false)
        end
    end
    return f
end
