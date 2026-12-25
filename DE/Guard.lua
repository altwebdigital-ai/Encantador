-- Encantador - o que pode entrar na fila de desencantar.
-- Um lugar so decide. Nada chega ao botao sem passar aqui duas vezes: ao ser
-- listado e de novo no clique (DE/Queue.lua). Na duvida, a peca fica de fora.
--
-- Guard.Check(entry, info, cost) -> veredito, motivo, extra
--   "ok"         pode
--   "confirmar"  pode, com um segundo aperto
--   "fora"       fica fora da fila (o jogador pode liberar a peca)
--   "nunca"      nao, e ponto
-- entry = NS.Bags, info = NS.ItemInfo, cost = o que o jogador pagou se comprou
-- a peca pra desencantar (nil = nao comprou).
-- extra: "carregando" = link que falta carregar; "melhor_que_o_seu" = link da
-- peca vestida (nil = lugar vazio); "vale_mais_*" = { de, ah, vendor };
-- ok/confirmar = { skill, value } ou nil.
--
-- Salvo: guard.never[itemID], guard.cant[itemID], guard.keep[guid] (conta) e
-- filaChar.skip[guid ou link] (personagem, apagado em cada login novo), todos
-- { link, at }.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Guard = {}
NS.Guard = Guard

local DEFAULTS = {
    q2 = true, q3 = true, q4 = false,
    onlyBound = false,
    boe = "vale",               -- nao vinculado: "vale" | "nunca" | "sempre"
    sets = true, upgrade = true, enchanted = true,
    betterAH = true, margin = 20,
    maxIlvl = 0,                -- 0 = sem limite
    confirmEpic = true, confirmValue = 50000,
    never = {}, keep = {}, cant = {},
}
NS.Defaults("guard", DEFAULTS)
NS.Defaults("filaChar", { skip = {} }, true)

local type, pairs, ipairs, tonumber, pcall = type, pairs, ipairs, tonumber, pcall
local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local EPIC = 4
local LEVEL_AHEAD = 5           -- "vou poder usar logo"

-- Lugares do corpo onde a peca pode ir.
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_RELIC = { 18 },
}

-------------------------------------------------------------------------------
-- Leitura segura
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function ID(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v < 1 or v >= huge or v ~= floor(v) then return nil end
    return v
end

local function Text(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Opt()
    local db = NS.DB()
    if type(db.guard) ~= "table" then db.guard = NS.Copy(DEFAULTS) end
    return db.guard
end

local function Map(name)
    local opt = Opt()
    if type(opt[name]) ~= "table" then opt[name] = {} end
    return opt[name]
end

local function SkipMap()
    local char = NS.Char()
    if type(char.filaChar) ~= "table" then char.filaChar = {} end
    if type(char.filaChar.skip) ~= "table" then char.filaChar.skip = {} end
    return char.filaChar.skip
end

-- Opcao torta vale o padrao: protecao ligada continua ligada.
local function On(key)
    local v = Opt()[key]
    if type(v) ~= "boolean" then return DEFAULTS[key] end
    return v
end

local function Range(key, low, high)
    return min(high, max(low, Num(Opt()[key]) or DEFAULTS[key]))
end

local function Has(map, key)
    return key ~= nil and map[key] ~= nil and map[key] ~= false
end

-------------------------------------------------------------------------------
-- Listas
-------------------------------------------------------------------------------
local function Changed(list)
    NS.Emit("OPCAO", "guard", list)
end

local function LinkOf(id)
    local info = NS.ItemInfo(id)
    return info and Text(info.link) or nil
end

local function SetItem(list, itemID, on)
    local id = ID(itemID)
    if not id then return false end
    Map(list)[id] = on ~= false and { link = LinkOf(id), at = NS.Now() } or nil
    Changed(list)
    return true
end

-- "Nunca" vale pra todas as pecas deste item. on = false tira da lista.
function Guard.Never(itemID, on) return SetItem("never", itemID, on) end
function Guard.IsNever(itemID) return Has(Map("never"), ID(itemID)) end

-- O jogo disse que este item nao desencanta (DE.CanDisenchant le esta lista).
function Guard.Cant(itemID, on) return SetItem("cant", itemID, on) end

-- Guarda so esta peca. Sem guid nao ha como saber qual e: false.
function Guard.Keep(guid, on)
    guid = Text(guid)
    if not guid then return false end
    local row
    if on ~= false then
        local entry = NS.Bags and NS.Bags.Find and NS.Bags.Find(guid)
        row = { link = entry and Text(entry.link) or nil, at = NS.Now() }
    end
    Map("keep")[guid] = row
    Changed("keep")
    return true
end
function Guard.IsKept(guid) return Has(Map("keep"), Text(guid)) end

-- "Agora nao": por guid; sem guid, por link.
function Guard.Skip(entry)
    if type(entry) ~= "table" then return false end
    local link = Text(entry.link)
    local key = Text(entry.guid) or link
    if not key then return false end
    SkipMap()[key] = { link = link, at = NS.Now() }
    Changed("skip")
    return true
end
function Guard.IsSkipped(entry)
    if type(entry) ~= "table" then return false end
    local skip = SkipMap()
    return Has(skip, Text(entry.guid)) or Has(skip, Text(entry.link))
end
-- Tira uma so (key = guid; sem guid, o link, como em Guard.Lists().skip). As
-- outras ficam com a hora delas. true se tirou.
function Guard.Unskip(key)
    key = Text(key)
    local skip = SkipMap()
    if not Has(skip, key) then return false end
    skip[key] = nil
    Changed("skip")
    return true
end
function Guard.ClearSkips()
    wipe(SkipMap())
    Changed("skip")
end

-- "Desencantar mesmo assim": so esta peca, so nesta sessao (nem salva). Passa
-- por cima das regras 8 a 16, nunca das outras.
local allowed = {}
function Guard.Allow(guid, on)
    guid = Text(guid)
    if not guid then return false end
    allowed[guid] = on ~= false or nil
    Changed("allow")
    return true
end
function Guard.IsAllowed(guid)
    guid = Text(guid)
    return guid ~= nil and allowed[guid] == true
end

local LISTS = { "never", "keep", "skip", "cant" }

local function Rows(name)
    local out = {}
    for key, saved in pairs(name == "skip" and SkipMap() or Map(name)) do
        if saved ~= false then
            local row = type(saved) == "table" and saved or {}
            local isLink = type(key) == "string" and key:find("item:", 1, true) ~= nil
            local link = Text(row.link) or (isLink and key) or nil
            local id = type(key) == "number" and ID(key) or NS.ItemIDFrom(link)
            local info = id and NS.ItemInfo(id)
            out[#out + 1] = {
                id = id, guid = type(key) == "string" and not isLink and key or nil,
                link = link or (info and info.link) or nil,
                name = (link and link:match("%[(.-)%]")) or (info and info.name) or (id and "item " .. id) or "?",
                at = Num(row.at) or 0,
            }
        end
    end
    table.sort(out, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        if a.name ~= b.name then return a.name < b.name end
        return (a.guid or "") < (b.guid or "")
    end)
    return out
end

function Guard.Lists()
    local out = {}
    for _, name in ipairs(LISTS) do out[name] = Rows(name) end
    return out
end

function Guard.Clear(listName)
    if listName == "skip" then
        Guard.ClearSkips()
        return true
    end
    if listName ~= "never" and listName ~= "keep" and listName ~= "cant" then return false end
    wipe(Map(listName))
    Changed(listName)
    return true
end

NS.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
    if not NS.IsSecret(isInitialLogin) and isInitialLogin == true then Guard.ClearSkips() end
end)

-------------------------------------------------------------------------------
-- Perguntas ao jogo
-------------------------------------------------------------------------------
local refusedByTooltip = {}     -- [itemID] = true / false

-- O tooltip da peca diz "nao pode ser desencantado"?
local function TooltipRefuses(entry)
    local phrase = Text(ITEM_DISENCHANT_NOT_DISENCHANTABLE)
    if not phrase or not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
    if refusedByTooltip[entry.id] ~= nil then return refusedByTooltip[entry.id] end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, entry.bag, entry.slot)
    if not ok or NS.IsSecret(data) or type(data) ~= "table" then return false end
    local lines = NS.Plain(data.lines)
    if type(lines) ~= "table" or #lines == 0 then return false end
    local found = false
    for _, line in ipairs(lines) do
        local text = type(line) == "table" and not NS.IsSecret(line) and Text(line.leftText)
        if text and text:find(phrase, 1, true) then found = true end
    end
    refusedByTooltip[entry.id] = found
    return found
end

local setsFailed = false

-- Da pra saber quais pecas estao em conjunto? false, texto = a tela avisa.
function Guard.SetsReadable()
    if C_Container and type(C_Container.GetContainerItemEquipmentSetInfo) == "function" and not setsFailed then return true end
    return false, NS.T("não consigo ler os conjuntos deste cliente: use Nunca ou Guardar esta peça")
end

local function InSet(entry)
    local get = C_Container and C_Container.GetContainerItemEquipmentSetInfo
    if type(get) ~= "function" then return false end
    local ok, inSet = pcall(get, entry.bag, entry.slot)
    setsFailed = not ok
    if not ok then return false end
    if NS.IsSecret(inSet) then return true end      -- nao da pra saber: protege
    return inSet == true
end

-- Encantamento permanente = segundo campo do link do item.
local function Enchanted(link)
    local id = tonumber((link:match("item:%-?%d+:(%-?%d*)")))
    return id ~= nil and id ~= 0
end

local function CanWear(info)
    local level = UnitLevel and Num(UnitLevel("player")) or nil
    local need = Num(info.minLevel) or 0
    if level and need > level + LEVEL_AHEAD then return false end
    -- falta pouco nivel: o jogo ainda responde "nao pode", entao nao pergunta
    if level and need > level then return true end
    local usable = (C_Item and C_Item.IsUsableItem) or IsUsableItem
    if type(usable) ~= "function" then return true end
    local ok, can = pcall(usable, info.link)
    if not ok or NS.IsSecret(can) or can then return true end
    -- "nao pode" so vale se a pergunta funciona para equipamento neste cliente:
    -- a que esta vestida tem de responder "pode". Na duvida, protege a peca.
    for slot = 1, 18 do
        local got, worn
        if GetInventoryItemLink then got, worn = pcall(GetInventoryItemLink, "player", slot) end
        worn = got and Text(worn) or nil
        if worn then
            local fine, yes = pcall(usable, worn)
            if fine and not NS.IsSecret(yes) and yes then return false end
        end
    end
    return true
end

-- -> "melhor", link vestido (nil = lugar vazio) | "carregando", link | nil
local function Upgrade(info)
    local slots = SLOTS[info.equipLoc]
    if not slots or not CanWear(info) then return nil end
    local lowest, lowestLink
    for _, slot in ipairs(slots) do
        local ok, link
        if GetInventoryItemLink then ok, link = pcall(GetInventoryItemLink, "player", slot) end
        link = ok and Text(link) or nil
        if not link then return "melhor", nil end
        local worn = NS.ItemInfo(link)
        if not worn then return "carregando", link end
        if not lowest or worn.ilvl < lowest then lowest, lowestLink = worn.ilvl, link end
    end
    if (Num(info.ilvl) or 0) > lowest then return "melhor", lowestLink end
    return nil
end

-------------------------------------------------------------------------------
-- Decisao: a primeira regra que pega vale. Os numeros sao os da tabela em
-- docs/arq/20-desencantar.md, secao 3.
-------------------------------------------------------------------------------
-- Regras 8 a 16: preferencias, que o jogador pode liberar peca a peca.
local function Preferences(entry, info, bought, verdict)
    if Guard.IsSkipped(entry) then return "pulado" end                                              -- 8
    if not bought then
        if not On("q" .. info.quality) then return "qualidade_desligada" end                        -- 9
        local limit = Range("maxIlvl", 0, 400)
        if limit > 0 and (Num(info.ilvl) or huge) > limit then return "nivel_alto" end              -- 10
        if On("onlyBound") and not entry.bound then return "so_vinculado" end                       -- 11
    end
    if On("enchanted") and Enchanted(entry.link) then return "ja_encantado" end                     -- 12
    if bought then return nil end

    if On("upgrade") then                                                                           -- 13
        local what, link = Upgrade(info)
        if what == "carregando" then return "carregando", link end
        if what then return "melhor_que_o_seu", link end
    end
    local boe = Opt().boe
    if not entry.bound and boe == "nunca" then return "boe" end                                     -- 14
    -- 15: "vale" pede que desencantar seja o melhor uso do nao vinculado, mesmo
    -- com a opcao geral (betterAH) desligada
    local compare = On("betterAH") or (not entry.bound and boe ~= "sempre")
    if compare and (verdict.best == "ah" or verdict.best == "vendor") then
        local better
        if verdict.de then
            better = verdict[verdict.best] > verdict.de * (1 + Range("margin", 0, 200) / 100)
        else
            -- sem preco dos materiais nao da pra comparar: um preco de AH
            -- conhecido basta pra segurar; o do vendedor (toda peca tem) nao
            better = verdict.best == "ah"
        end
        if better then
            return verdict.best == "ah" and "vale_mais_na_ah" or "vale_mais_no_vendedor",
                { de = verdict.de, ah = verdict.ah, vendor = verdict.vendor }
        end
    end
    if not entry.bound and boe ~= "sempre" and not verdict.ah and info.quality >= 3 then            -- 16
        return "boe_sem_preco"
    end
    return nil
end

function Guard.Check(entry, info, cost)
    local link = type(entry) == "table" and Text(entry.link) or nil
    if type(info) ~= "table" or not link then return "fora", "carregando", link end                 -- 1
    -- dados de outro item: quem chamou se enganou, e o erro nao pode virar "ok"
    if entry.id and info.id and entry.id ~= info.id then return "fora", "erro" end
    local can, reason = NS.DE.CanDisenchant(info)
    if not can then return "nunca", reason end                                                      -- 2
    if TooltipRefuses(entry) then return "nunca", "jogo_recusa" end                                 -- 3
    if Guard.IsNever(info.id) or Guard.IsNever(entry.id) then return "nunca", "lista_nunca" end     -- 4
    if Guard.IsKept(entry.guid) then return "nunca", "peca_guardada" end                            -- 5
    if entry.locked then return "fora", "travado" end                                               -- 6
    if On("sets") and InSet(entry) then return "nunca", "conjunto" end                              -- 7

    if entry.bound and not info.bound then
        info = NS.Copy(info)            -- a tabela do Core e compartilhada
        info.bound = true
    end
    local verdict = NS.DE.Verdict(info, cost)
    if not Guard.IsAllowed(entry.guid) then                                                         -- 8 a 16
        local why, extra = Preferences(entry, info, Num(cost) ~= nil, verdict)
        if why then return "fora", why, extra end
    end

    local extra
    local skill = NS.DETable.SkillFor(info.quality, info.ilvl)
    local mine = NS.Prof and NS.Prof.Skill and Num((NS.Prof.Skill()))
    if skill and mine and skill > mine then extra = { skill = skill } end
    if info.quality == EPIC and On("confirmEpic") then return "confirmar", "epico", extra end       -- 17
    local limit = max(0, Num(Opt().confirmValue) or DEFAULTS.confirmValue)
    local value = max(verdict.ah or 0, verdict.vendor or 0, verdict.expected and verdict.expected.net or 0)
    if limit > 0 and value >= limit then                                                            -- 18
        extra = extra or {}
        extra.value = value
        return "confirmar", "valioso", extra
    end
    return "ok", nil, extra                                                                         -- 19
end

-------------------------------------------------------------------------------
-- Motivo em palavras
-------------------------------------------------------------------------------
local REASON = {
    carregando = "carregando os dados do item",
    tipo = "não é arma nem armadura",
    qualidade_baixa = "qualidade baixa demais para desencantar",
    qualidade_alta = "qualidade alta demais para desencantar",
    nao_equipa = "este tipo de peça não desencanta",
    ferramenta = "ferramenta não desencanta",
    jogo_recusa = "o jogo não deixa desencantar",
    lista_nunca = "está na sua lista Nunca",
    peca_guardada = "você guardou esta peça",
    travado = "o item está travado agora",
    conjunto = "parte de um conjunto de equipamento",
    pulado = "você disse agora não",
    qualidade_desligada = "esta qualidade está desligada",
    nivel_alto = "nível de item acima do seu limite",
    so_vinculado = "não está vinculado a você",
    ja_encantado = "a peça tem um encantamento",
    melhor_que_o_seu = "você não usa nada neste lugar",
    boe = "não vinculado: você escolheu nunca desencantar",
    vale_mais_na_ah = "vale mais na casa de leilões",
    vale_mais_no_vendedor = "vale mais no vendedor",
    boe_sem_preco = "não vinculado e sem preço na casa de leilões",
    epico = "item épico: aperte de novo para confirmar",
    valioso = "item valioso: aperte de novo para confirmar",
    erro = "deu erro ao conferir (veja /enc erros)",
    sem_preco = "sem preço dos materiais",
}

function Guard.Reason(reason, extra)
    local t = type(extra) == "table" and not NS.IsSecret(extra) and extra or {}
    if NS.IsSecret(reason) then reason = nil end
    if reason == "pericia" then
        return NS.T("pode exigir Encantamento %d (não confirmado no Forever)", Num(t.skill) or 1)
    end
    local text = reason and REASON[reason]
    if not text then return NS.T("fora da fila") end
    if reason == "melhor_que_o_seu" and Text(extra) then
        return NS.T("melhor que a peça que você usa: %s", extra)
    end
    if reason == "vale_mais_na_ah" or reason == "vale_mais_no_vendedor" then
        local other, de = Num(t[reason == "vale_mais_na_ah" and "ah" or "vendor"]), Num(t.de)
        if other then
            return NS.T(text) .. ": " .. NS.Money(other) .. " x " .. (de and NS.Money(de) or NS.T(REASON.sem_preco))
        end
    end
    if reason == "valioso" and Num(t.value) then
        return NS.T("vale %s: aperte de novo para confirmar", NS.Money(t.value))
    end
    return NS.T(text)
end

NS.Locale.Add({
    ["fora da fila"] = "not in the queue",
    ["não consigo ler os conjuntos deste cliente: use Nunca ou Guardar esta peça"] = "I cannot read this client's equipment sets: use Never or Keep this piece",
    ["carregando os dados do item"] = "loading the item data",
    ["não é arma nem armadura"] = "not a weapon or armor",
    ["qualidade baixa demais para desencantar"] = "quality too low to disenchant",
    ["qualidade alta demais para desencantar"] = "quality too high to disenchant",
    ["este tipo de peça não desencanta"] = "this kind of piece cannot be disenchanted",
    ["ferramenta não desencanta"] = "tools cannot be disenchanted",
    ["o jogo não deixa desencantar"] = "the game does not allow disenchanting it",
    ["está na sua lista Nunca"] = "it is on your Never list",
    ["você guardou esta peça"] = "you chose to keep this piece",
    ["o item está travado agora"] = "the item is locked right now",
    ["parte de um conjunto de equipamento"] = "part of an equipment set",
    ["você disse agora não"] = "you said not now",
    ["esta qualidade está desligada"] = "this quality is switched off",
    ["nível de item acima do seu limite"] = "item level above your limit",
    ["não está vinculado a você"] = "not soulbound",
    ["a peça tem um encantamento"] = "the piece has an enchant",
    ["melhor que a peça que você usa: %s"] = "better than the piece you wear: %s",
    ["você não usa nada neste lugar"] = "you wear nothing in this slot",
    ["não vinculado: você escolheu nunca desencantar"] = "unbound: you chose never to disenchant these",
    ["vale mais na casa de leilões"] = "worth more at the auction house",
    ["vale mais no vendedor"] = "worth more at a vendor",
    ["não vinculado e sem preço na casa de leilões"] = "unbound and without an auction price",
    ["item épico: aperte de novo para confirmar"] = "epic item: press again to confirm",
    ["item valioso: aperte de novo para confirmar"] = "valuable item: press again to confirm",
    ["vale %s: aperte de novo para confirmar"] = "worth %s: press again to confirm",
    ["deu erro ao conferir (veja /enc erros)"] = "the check failed (see /enc erros)",
    ["sem preço dos materiais"] = "no price for the materials",
    ["pode exigir Encantamento %d (não confirmado no Forever)"] = "may need Enchanting %d (not confirmed on Forever)",
})
