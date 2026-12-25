-- Encantador - indice das bolsas, um so pra todos os modulos. Sinal BOLSAS.
-- Contrato em docs/arq/10-base.md, secao 6.
--
-- O indice (Each) e refeito quando o jogo avisa. Slot, Find e Same leem o jogo
-- na hora: sao eles que protegem o clique de desencantar/encantar.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Bags = {}
NS.Bags = Bags

local type, pairs, ipairs, tonumber, pcall = type, pairs, ipairs, tonumber, pcall
local floor = math.floor

local JOIN = 0.1            -- junta a rajada de eventos
local LOAD_WAIT = 0.5       -- item ainda sem link: tenta de novo
local LOAD_TRIES = 5

local index = {}            -- entradas da ultima leitura, em ordem
local dirty = true          -- as bolsas mudaram depois da ultima leitura
local loadTries = 0
local loadPending = false

-- pcall que joga fora erro e valor secreto (so o primeiro retorno)
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function LastBag()
    return tonumber(NUM_BAG_SLOTS) or 4
end

local function ReagentBag()
    return (Enum and Enum.BagIndex and tonumber(Enum.BagIndex.ReagentBag)) or 5
end

local function Slots(bag)
    return tonumber(Ask(C_Container and C_Container.GetContainerNumSlots, bag)) or 0
end

local function GuidOf(bag, slot)
    if not (ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.GetItemGUID) then return nil end
    local loc = Ask(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if not loc then return nil end
    local guid = Ask(C_Item.GetItemGUID, loc)
    return type(guid) == "string" and guid ~= "" and guid or nil
end

-- Le o espaco agora. nil = vazio (ou ilegivel).
local function Read(bag, slot)
    if type(bag) ~= "number" or type(slot) ~= "number" then return nil end
    local info = Ask(C_Container and C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return nil end
    local id = tonumber((NS.Plain(info.itemID)))
    if not id then return nil end
    local link = NS.Plain(info.hyperlink)
    return {
        bag = bag, slot = slot, id = id,
        link = type(link) == "string" and link ~= "" and link or nil,
        count = tonumber((NS.Plain(info.stackCount))) or 1,
        quality = tonumber((NS.Plain(info.quality))),
        bound = NS.Plain(info.isBound) == true,
        locked = NS.Plain(info.isLocked) == true,
        guid = GuidOf(bag, slot),
        new = Ask(C_NewItems and C_NewItems.IsNewItem, bag, slot) == true,
    }
end

-- Bolsas 0..4 e, se houver, a de reagentes.
function Bags.List()
    local out = {}
    for bag = 0, LastBag() do out[#out + 1] = bag end
    local reagent = ReagentBag()
    if reagent > LastBag() and Slots(reagent) > 0 then out[#out + 1] = reagent end
    return out
end

-- fn(entrada) devolve true pra parar
local function Walk(fn)
    for _, bag in ipairs(Bags.List()) do
        for slot = 1, Slots(bag) do
            local e = Read(bag, slot)
            if e and fn(e) then return end
        end
    end
end

local Flush

local function Rebuild()
    local list, loading = {}, false
    Walk(function(e)
        list[#list + 1] = e
        if not e.link then loading = true end
    end)
    index, dirty = list, false
    if not loading then
        loadTries = 0
    elseif not loadPending and loadTries < LOAD_TRIES then
        loadPending = true
        loadTries = loadTries + 1
        NS.After(LOAD_WAIT, function()
            loadPending = false
            dirty = true
            Flush()
        end)
    end
end

-- So a trava mudou de lugar? Atualiza o indice; true se algo mudou.
local function RefreshLocks()
    local changed = false
    for _, e in ipairs(index) do
        local info = Ask(C_Container and C_Container.GetContainerItemInfo, e.bag, e.slot)
        local locked = type(info) == "table" and NS.Plain(info.isLocked) == true
        if locked ~= e.locked then
            e.locked = locked
            changed = true
        end
    end
    return changed
end

function Flush()
    if dirty then
        Rebuild()
        NS.Emit("BOLSAS")
    elseif RefreshLocks() then
        NS.Emit("BOLSAS")
    end
end

local function Soon()
    NS.Debounce("bags.flush", JOIN, Flush)
end

local function OnContent()
    dirty = true
    loadTries = 0
    Soon()
end

NS.On("BAG_UPDATE_DELAYED", OnContent)
NS.On("PLAYER_ENTERING_WORLD", OnContent)
NS.On("PLAYER_EQUIPMENT_CHANGED", OnContent)
-- o conteudo ja mudou, mas o jogo ainda vai mandar o BAG_UPDATE_DELAYED:
-- quem chamar Each neste meio tempo nao pode ver o indice velho
NS.On("BAG_UPDATE", function() dirty = true end)
NS.On("ITEM_LOCK_CHANGED", function(_, _, slot)
    if slot ~= nil then Soon() end      -- sem espaco = peca vestida
end)

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
-- Entradas sao copias: pode guardar. entry.link nil = item ainda carregando.
function Bags.Each(fn)
    if type(fn) ~= "function" then return end
    if dirty then Rebuild() end
    local list = index
    for i = 1, #list do
        local copy = {}
        for k, v in pairs(list[i]) do copy[k] = v end
        fn(copy)
    end
end

function Bags.Slot(bag, slot)
    return Read(bag, slot)
end

-- Onde esta agora aquela mesma peca. Com guid so vale o guid: outra peca com o
-- mesmo link nao e "a mesma". Sem guid, so se o link estiver num espaco so.
function Bags.Find(guid, link)
    if NS.IsSecret(guid) or NS.IsSecret(link) then return nil end
    if type(guid) == "string" then
        local found
        Walk(function(e)
            if e.guid == guid then found = e return true end
        end)
        return found
    end
    if type(link) ~= "string" then return nil end
    local found, many
    Walk(function(e)
        if e.link == link then
            if found then many = true return true end
            found = e
        end
    end)
    if many then return nil end
    return found
end

function Bags.Same(entry)
    if type(entry) ~= "table" then return false end
    local now = Read(entry.bag, entry.slot)
    if not now then return false end
    if entry.guid ~= nil then return now.guid == entry.guid end
    return entry.link ~= nil and now.link == entry.link
end

function Bags.Count(itemID)
    if NS.IsSecret(itemID) or not tonumber(itemID) then return 0 end
    itemID = tonumber(itemID)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    local n = tonumber(Ask(get, itemID))
    if n then return n > 0 and floor(n) or 0 end
    n = 0
    if dirty then Rebuild() end
    for _, e in ipairs(index) do
        if e.id == itemID then n = n + e.count end
    end
    return n
end

-- ids = lista { id, ... } ou conjunto { [id] = true }
function Bags.Snapshot(ids)
    local out = {}
    if type(ids) ~= "table" then return out end
    for k, v in pairs(ids) do
        local id = (type(v) == "number" and v) or (v == true and type(k) == "number" and k) or nil
        if id then out[id] = Bags.Count(id) end
    end
    return out
end

function Bags.Delta(snapshot)
    local out = {}
    if type(snapshot) ~= "table" then return out end
    for id, before in pairs(snapshot) do
        if type(id) == "number" and type(before) == "number" then
            local change = Bags.Count(id) - before
            if change ~= 0 then out[id] = change end
        end
    end
    return out
end

-- Espacos livres onde qualquer item cabe (aljava e bolsa de profissao nao contam).
function Bags.Free()
    local get = C_Container and C_Container.GetContainerNumFreeSlots
    if type(get) ~= "function" then return 0 end
    local total = 0
    for bag = 0, LastBag() do
        local ok, free, family = pcall(get, bag)
        if ok then
            free, family = tonumber((NS.Plain(free))), tonumber((NS.Plain(family)))
            if free and free > 0 and (family or 0) == 0 then total = total + free end
        end
    end
    return total
end
