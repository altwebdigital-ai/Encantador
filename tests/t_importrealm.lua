-- Import: no Forever GetRealmName() devolve "" e o Enchanting4Ever guarda o personagem como "Nome-".
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

function IsInInstance() return false, "none" end
function IsInGroup() return false end
function IsInRaid() return false end
function IsInGuild() return false end
T.player = "Azr"
function GetRealmName() return "" end

Enchanting4EverDB = {
    chars = {
        ["Azr-"] = { skill = { level = 225, max = 300 }, recipes = {}, favorites = {}, limits = {}, gold = { total = 0, log = {} } },
        ["Outro-"] = { skill = { level = 10, max = 75 }, recipes = {} },
    },
}

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua",
    "Prices.lua", "Bags.lua", "Prof.lua", "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "Svc/People.lua",
    "Svc/Ledger.lua", "Svc/Answers.lua", "Svc/Chat.lua", "Import.lua" })
T.flush(2)

local lines = NS.Import.Run("e4e")
T.flush(2)
local text = table.concat(lines or {}, "\n")
ok(not text:find("deste personagem", 1, true), "achou o bloco do personagem com reino vazio: " .. text)
eq(NS.Prices.RealmKey():sub(1, 1), "-", "chave de reino com reino vazio")
T.noErrors("sem erros")
T.done("import com reino vazio")
