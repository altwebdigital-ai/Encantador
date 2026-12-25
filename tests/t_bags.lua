-- Bolsas: indice, a mesma peca, contagem, diferenca, sinal BOLSAS.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-- APIs que o mock nao tem
local guidOn = true
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
C_Item.GetItemGUID = function(loc)
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    if not s then error("espaco vazio") end
    return guidOn and s.guid or nil
end
local newItem = {}
C_NewItems = { IsNewItem = function(bag, slot) return newItem[bag .. ":" .. slot] == true end }

local function put(bag, slot, id, opt)
    T.put(bag, slot, id, opt)
    if id then T.bags[bag][slot].guid = opt and opt.guid end
end

local swordLink = T.item(100, { name = "Sword", quality = 2, classID = 2, ilvl = 20 })
T.item(200, { name = "Robe", quality = 3, classID = 4, ilvl = 30 })
T.item(10940, { name = "Strange Dust", quality = 1, classID = 7 })

put(1, 3, 200, { guid = "G-robe", bound = true })
put(0, 2, 100, { guid = "G-a" })
put(0, 5, 10940, { count = 7, guid = "G-dust" })

local NS = T.load(base, { "Core.lua", "Bags.lua" })
local Bags = NS.Bags
local signals = 0
NS.Listen("BOLSAS", function() signals = signals + 1 end)
local function drain() T.advance(5) signals = 0 end

local function each()
    local out = {}
    Bags.Each(function(e) out[#out + 1] = e end)
    return out
end

-------------------------------------------------------------------------------
-- Each, Slot, List
-------------------------------------------------------------------------------
local list = each()
eq(#list, 3, "tres espacos cheios")
eq(list[1].id, 100, "ordem: bolsa e depois espaco") eq(list[2].id, 10940, "0:5") eq(list[3].id, 200, "1:3")
eq(list[1].bag, 0, "bolsa") eq(list[1].slot, 2, "espaco") eq(list[1].guid, "G-a", "guid") eq(list[1].link, swordLink, "link")
eq(list[2].count, 7, "quantidade") eq(list[3].bound, true, "preso") eq(list[1].bound, false, "nao preso")
eq(list[3].quality, 3, "qualidade") eq(list[1].new, false, "nao e novo") eq(list[1].locked, false, "sem trava")
list[1].id = 999
eq(each()[1].id, 100, "a entrada e copia: mexer nela nao estraga o indice")
newItem["0:2"] = true
eq(Bags.Slot(0, 2).new, true, "Slot le na hora: novo")
eq(Bags.Slot(0, 1), nil, "espaco vazio")
eq(Bags.Slot(nil, nil), nil, "sem numero") eq(Bags.Slot("x", 1), nil, "tipo errado")
eq(Bags.Each(nil), nil, "Each sem funcao nao quebra")
eq(table.concat(Bags.List(), ","), "0,1,2,3,4", "bolsas comuns")
local oldSlots = C_Container.GetContainerNumSlots
C_Container.GetContainerNumSlots = function(bag) if bag == 5 then return 10 end return oldSlots(bag) end
eq(table.concat(Bags.List(), ","), "0,1,2,3,4,5", "com bolsa de reagente")
put(5, 1, 10940, { count = 3, guid = "G-dust2" })
T.fire("BAG_UPDATE_DELAYED")
eq(#each(), 4, "a bolsa de reagente entra no indice") eq(each()[4].bag, 5, "por ultimo")
eq(Bags.Count(10940), 10, "contagem inclui a de reagente")
C_Container.GetContainerNumSlots = oldSlots
put(5, 1, nil)

-------------------------------------------------------------------------------
-- Rajada, indice velho
-------------------------------------------------------------------------------
drain()
for _ = 1, 5 do T.fire("BAG_UPDATE_DELAYED") end
eq(signals, 0, "espera a rajada acabar")
T.advance(0.3)
eq(signals, 1, "5 eventos = 1 BOLSAS")
put(2, 1, 100, { guid = "G-b" })
T.fire("BAG_UPDATE", 2)
eq(#each(), 4, "Each depois do BAG_UPDATE ja ve o item novo")
T.fire("BAG_UPDATE_DELAYED") T.fire("PLAYER_EQUIPMENT_CHANGED", 16, true) T.fire("PLAYER_ENTERING_WORLD")
T.advance(0.3)
eq(signals, 2, "outra rajada, outro sinal")
T.combat = true
T.fire("BAG_UPDATE_DELAYED") T.advance(0.3)
eq(signals, 3, "funciona em combate")
T.combat = false

-------------------------------------------------------------------------------
-- Trava
-------------------------------------------------------------------------------
drain()
T.fire("ITEM_LOCK_CHANGED", 0, 2) T.advance(0.3)
eq(signals, 0, "trava igual: sem sinal")
T.bags[0][2].isLocked = true
T.fire("ITEM_LOCK_CHANGED", 0, 2) T.advance(0.3)
eq(signals, 1, "trava mudou: um sinal") eq(each()[1].locked, true, "indice com a trava")
T.bags[0][2].isLocked = false
T.fire("ITEM_LOCK_CHANGED", 16) T.advance(0.3)
eq(signals, 1, "peca vestida nao interessa")
T.fire("ITEM_LOCK_CHANGED", 0, 2) T.advance(0.3)
eq(each()[1].locked, false, "destravou")

-------------------------------------------------------------------------------
-- A mesma peca
-------------------------------------------------------------------------------
local old = Bags.Slot(0, 2)
eq(Bags.Same(old), true, "no lugar")
put(0, 2, nil)
eq(Bags.Same(old), false, "saiu do lugar") 
put(3, 7, 100, { guid = "G-a" })
local now = Bags.Find("G-a", swordLink)
eq(now.bag, 3, "achou pela guid: bolsa") eq(now.slot, 7, "achou pela guid: espaco")
put(0, 2, 100, { guid = "G-c" })
eq(Bags.Same(old), false, "outra peca com o mesmo link nao e a mesma")
eq(Bags.Find("G-zzz", swordLink), nil, "guid que sumiu nao cai pro link")
eq(Bags.Find(T.SECRET, swordLink), nil, "guid secreta") eq(Bags.Find(nil, nil), nil, "sem nada")
eq(Bags.Same(nil), false, "Same sem entrada") eq(Bags.Same({}), false, "Same vazia") eq(Bags.Same("x"), false, "Same texto")
guidOn = false
eq(Bags.Find(nil, swordLink), nil, "links iguais sem guid: nao arrisca")
put(0, 2, nil) put(2, 1, nil)
eq(Bags.Find(nil, swordLink).bag, 3, "link unico sem guid")
local noGuid = Bags.Slot(3, 7)
eq(noGuid.guid, nil, "sem guid") eq(Bags.Same(noGuid), true, "compara pelo link")
put(3, 7, 200)
eq(Bags.Same(noGuid), false, "link diferente")
local keepLoc = ItemLocation
ItemLocation = nil
eq(Bags.Slot(3, 7).guid, nil, "cliente sem ItemLocation")
ItemLocation = keepLoc
guidOn = true

-------------------------------------------------------------------------------
-- Contagem
-------------------------------------------------------------------------------
eq(Bags.Count(10940), 7, "Count") eq(Bags.Count(999), 0, "nao tem") eq(Bags.Count(nil), 0, "nil") eq(Bags.Count(T.SECRET), 0, "secreto")
local snap = Bags.Snapshot({ 10940, 11083, 100 })
eq(snap[10940], 7, "foto") eq(snap[11083], 0, "foto do que nao tem")
eq(next(Bags.Delta(snap)), nil, "nada mudou")
T.bags[0][5].stackCount = 10
local d = Bags.Delta(snap)
eq(d[10940], 3, "chegaram 3") eq(d[11083], nil, "so o que mudou") eq(d[100], nil, "igual fica de fora")
T.bags[0][5].stackCount = 5
eq(Bags.Delta(snap)[10940], -2, "sairam 2")
eq(Bags.Snapshot({ [10940] = true })[10940], 5, "aceita conjunto")
eq(next(Bags.Snapshot(nil)), nil, "foto de nada") eq(next(Bags.Delta("x")), nil, "delta de nada")
eq(next(Bags.Delta({ [1] = "x", y = 2 })), nil, "foto estragada")
local keepCount, keepGlobal = C_Item.GetItemCount, GetItemCount
C_Item.GetItemCount, GetItemCount = nil, nil
T.fire("BAG_UPDATE_DELAYED")
eq(Bags.Count(10940), 5, "sem GetItemCount: soma o indice")
C_Item.GetItemCount = function() error("x") end
eq(Bags.Count(10940), 5, "GetItemCount com erro")
C_Item.GetItemCount, GetItemCount = keepCount, keepGlobal

-------------------------------------------------------------------------------
-- Espaco livre
-------------------------------------------------------------------------------
eq(Bags.Free(), 16 * 5 - 3, "livres")
local keepFree = C_Container.GetContainerNumFreeSlots
C_Container.GetContainerNumFreeSlots = function(bag) if bag == 4 then return 16, 64 end return keepFree(bag) end
eq(Bags.Free(), 16 * 4 - 3, "bolsa de encantamento nao conta")
C_Container.GetContainerNumFreeSlots = nil
eq(Bags.Free(), 0, "sem API")
C_Container.GetContainerNumFreeSlots = keepFree

-------------------------------------------------------------------------------
-- Item ainda carregando
-------------------------------------------------------------------------------
drain()
put(4, 1, 300, { guid = "G-x" })
T.fire("BAG_UPDATE_DELAYED") T.advance(0.2)
eq(signals, 1, "primeira leitura") 
list = each()
eq(list[#list].id, 300, "entra no indice") eq(list[#list].link, nil, "sem link")
T.bags[4][1].hyperlink = T.item(300, { name = "Late" })
T.advance(0.6)
eq(signals, 2, "leu de novo sozinho") 
list = each()
ok(list[#list].link, "agora com link")
T.advance(5)
eq(signals, 2, "carregou: para")
T.bags[4][1].hyperlink = nil
T.fire("BAG_UPDATE_DELAYED") T.advance(20)
eq(signals, 2 + 1 + 5, "no maximo 5 tentativas seguidas")
T.fire("BAG_UPDATE_DELAYED") T.advance(20)
eq(signals, 8 + 6, "evento novo recomeca a conta")
put(4, 1, nil)

-------------------------------------------------------------------------------
-- Valor secreto e API com erro
-------------------------------------------------------------------------------
T.bags[4][2] = { itemID = T.SECRET, hyperlink = "x", stackCount = 1 }
T.bags[4][3] = { itemID = 100, hyperlink = T.SECRET, stackCount = T.SECRET, quality = T.SECRET, isBound = T.SECRET, isLocked = T.SECRET }
eq(Bags.Slot(4, 2), nil, "id secreto: ignora o espaco")
local s = Bags.Slot(4, 3)
eq(s.link, nil, "link secreto") eq(s.count, 1, "quantidade secreta") eq(s.bound, false, "preso secreto") eq(s.quality, nil, "qualidade secreta")
T.bags[4] = {}
local keepInfo = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function() error("quebrou") end
eq(Bags.Slot(0, 5), nil, "erro da API nao passa")
T.fire("BAG_UPDATE_DELAYED") T.advance(1)
eq(#each(), 0, "indice vazio")
C_Container.GetContainerItemInfo = keepInfo
local keepC = C_Container
C_Container = nil
eq(Bags.Slot(0, 5), nil, "sem C_Container") eq(Bags.Free(), 0, "sem C_Container: livre") eq(#Bags.List(), 5, "sem C_Container: lista")
C_Container = keepC
T.fire("BAG_UPDATE_DELAYED") T.advance(1)
ok(#each() > 0, "voltou")

T.done("bags")
