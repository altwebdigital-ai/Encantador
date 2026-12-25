-- Fila + AH/Scan.lua de verdade: compra pela AH, chega ao lado de uma copia
-- velha, e a comprada (so ela) entra, e desencantada e sai das pendentes.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local guidOn = true
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
C_Item.GetItemGUID = function(loc)
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    return guidOn and s and s.guid or nil
end
function IsPlayerSpell() return true end
C_Item.IsUsableItem = function() return true end
function GetInventoryItemLink() return T.items[900].link end
SOUNDKIT = { TELL_MESSAGE = 3081 }
local offers, bids = {}, 0
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return true end,
    SendBrowseQuery = function() end, GetBrowseResults = function() return offers.browse or {} end, HasFullBrowseResults = function() return true end,
    GetItemKeyInfo = function() end, SendSearchQuery = function() end, SearchForItemKeys = function() end,
    GetNumItemSearchResults = function() return #offers end, GetItemSearchResultInfo = function(_, i) return offers[i] end,
    HasFullItemSearchResults = function() return true end, PlaceBid = function() bids = bids + 1 end,
}
AuctionHouseFrame = T.mock("AuctionHouseFrame")

local CHEST = 9001
T.item(900, { name = "Best", quality = 4, classID = 4, ilvl = 99, equipLoc = "INVTYPE_CHEST" })
local link = T.item(CHEST, { name = "Robe", quality = 2, classID = 4, subclassID = 1, equipLoc = "INVTYPE_CHEST", ilvl = 60, bind = 2 })
T.item(16204, { name = "Illusion Dust", quality = 1, classID = 7, stack = 20 })

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Sound.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "DE/Queue.lua", "AH/Scan.lua" })
local Q, Scan, P = NS.Queue, NS.Scan, NS.Prices
P.SetManual(16204, 2400) P.SetManual(16203, 30000) P.SetManual(14344, 19000)
T.fire("PLAYER_ENTERING_WORLD", true, false)
local btn = Q.Button(CreateFrame("Frame"))
-- verde desligado: so a peca comprada pode entrar na fila
NS.DB().guard.q2 = false
local consumed, realConsumed = 0, Scan.Consumed
Scan.Consumed = function(p) consumed = consumed + 1 return realConsumed(p) end

local function put(slot, guid, bound)
    T.put(0, slot, CHEST, { bound = bound })
    T.bags[0][slot].guid = guid
end
local function settle() T.fire("BAG_UPDATE", 0) T.fire("BAG_UPDATE_DELAYED") T.advance(1) end
-- so o que chega com a caixa de correio aberta pode ser a comprada
local function mail(slot, guid) T.fire("MAIL_SHOW") put(slot, guid, false) settle() T.fire("MAIL_CLOSED") T.advance(4) end

-- compra como o jogador compra: busca, confere, segundo clique
local auction = 100
local function buy(price)
    auction = auction + 1
    AuctionHouseFrame._shown = true T.fire("AUCTION_HOUSE_SHOW") T.advance(1)
    local key = { itemID = CHEST, itemLevel = 60, itemSuffix = 0, battlePetSpeciesID = 0 }
    offers = { browse = { { itemKey = key, minPrice = price, totalQuantity = 1 } } }
    ok(Scan.Start("completa"), "busca") T.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") T.advance(1)
    local row
    for _, r in ipairs(Scan.Rows("achados")) do if r.id == CHEST then row = r end end
    ok(row, "achou")
    offers[1] = { auctionID = auction, buyoutAmount = price, quantity = 1, itemLink = link, containsOwnerItem = false }
    T.advance(1) ok(Scan.Inspect(row), "confere") T.fire("ITEM_SEARCH_RESULTS_UPDATED", key)
    ok(Scan.Quote(), "cotacao") eq(Scan.Buy(), true, "compra")
    T.money = T.money - price T.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", auction)
    AuctionHouseFrame._shown = false T.fire("AUCTION_HOUSE_CLOSED") T.advance(1)
end

local casts = 0
local function press()
    btn._scripts.PreClick(btn, "LeftButton", true) btn._scripts.PostClick(btn, "LeftButton", true)
    btn._scripts.PreClick(btn, "LeftButton", false)
    local slot = btn:GetAttribute("type") and btn:GetAttribute("target-slot") or nil
    btn._scripts.PostClick(btn, "LeftButton", false)
    return slot
end
local function disenchant(qty)
    local slot = press()
    if not slot then return nil end
    casts = casts + 1
    local guid, cast = T.bags[0][slot].guid, "C" .. casts
    T.bags[0][slot].isLocked = true
    T.fire("UNIT_SPELLCAST_SENT", "player", "", cast, 13262) T.fire("UNIT_SPELLCAST_START", "player", cast, 13262) T.advance(3)
    T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, 13262)
    T.bags[0][slot] = nil
    local dust = T.bags[0][16]
    T.put(0, 16, 16204, { count = (dust and dust.stackCount or 0) + qty })
    settle()
    return guid
end

-------------------------------------------------------------------------------
-- A comprada e a velha
-------------------------------------------------------------------------------
put(1, "velha", false) settle()
eq(#Q.List(), 0, "a velha nao entra") eq(Q.Out()[1].reason, "qualidade_desligada", "motivo")
buy(3000) eq(bids, 1, "um lance") eq(#Scan.Pending(), 1, "uma pendente")
settle() eq(#Q.List(), 0, "comprada ainda no correio: a velha nao vira comprada")
mail(2, "nova")
eq(#Q.List(), 1, "so uma entra") eq(Q.Current().entry.guid, "nova", "a comprada") eq(Q.Current().bought, 3000, "com o custo") eq(select(2, Q.Count()).bought, 1, "contada")
-- as duas trocam de lugar sem aviso, entre a proposta e o aperto
T.bags[0][1], T.bags[0][2] = T.bags[0][2], T.bags[0][1]
eq(disenchant(2), "nova", "desencantou a comprada") eq(T.bags[0][2].guid, "velha", "a velha ficou")
eq(consumed, 1, "avisa o Scan uma vez") eq(#Scan.Pending(), 0, "nao esta mais pendente")
local row = Q.Log(1)[1]
eq(row.cost, 3000, "diario: custo") eq(row.worth, 4560, "diario: valor") eq(row.profit, 1560, "diario: lucro") eq(Scan.Totals().profit, 1560, "o Scan le o mesmo lucro")
eq(#Q.List(), 0, "a velha continua de fora") T.advance(1) eq(press(), nil, "nada pra apertar") T.advance(10) eq(consumed, 1, "nada mais")

-------------------------------------------------------------------------------
-- A copia que o jogador vestia na hora da compra volta pra bolsa
-------------------------------------------------------------------------------
T.bags = {} settle() buy(3100)
put(3, "vestida", true) settle()
eq(#Q.List(), 0, "a vestida nao e a comprada") eq(Scan.Pending()[1].guid, "", "nem gasta a compra")
mail(1, "nova2")
eq(#Q.List(), 1, "so a comprada") eq(Q.Current().entry.guid, "nova2", "a que veio do correio") eq(disenchant(1), "nova2", "a certa") eq(T.bags[0][3].guid, "vestida", "a vestida ficou")
eq(consumed, 2, "uma vez") eq(#Scan.Pending(), 0, "paga") eq(Q.Log(1)[1].profit, 2280 - 3100, "prejuizo tambem aparece")

-------------------------------------------------------------------------------
-- Cliente sem guid: pela contagem
-------------------------------------------------------------------------------
T.bags = {} guidOn = false put(1, "velha", false) settle() buy(3200)
settle() eq(#Q.List(), 0, "sem guid: no correio, nada entra")
mail(2, "nova3")
eq(#Q.List(), 1, "sem guid: uma so entra") eq(Q.Current().bought, 3200, "sem guid: custo")
eq(disenchant(1), "nova3", "sem guid: a ultima") eq(consumed, 3, "sem guid: uma vez") eq(#Scan.Pending(), 0, "sem guid: paga") eq(Q.Log(1)[1].cost, 3200, "sem guid: custo no diario") eq(#Q.List(), 0, "sem guid: a velha fica")
T.done("fila com o Scan de verdade")
