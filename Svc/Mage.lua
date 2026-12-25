-- Encantador - mago: pedidos de portal e de comida ou agua. Em outra classe
-- tudo responde "nao". Contrato em docs/arq/40-atendimento.md, secao 10.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pairs, ipairs, tostring, pcall = type, pairs, ipairs, tostring, pcall

local Mage = {}
NS.Mage = Mage

NS.Defaults("mage", { on = true, autoPortal = false, autoFood = false, offDest = {}, offDish = {} }, true)

-- palavras, magias e cidades moram no Vocab; aqui so o que e da leitura
local function Words() return NS.Vocab and NS.Vocab.MAGE end

local DISHES = { { key = "agua", name = "Água", vocab = "water" }, { key = "comida", name = "Comida", vocab = "food" } }

-- "port if possible": o "if" ali nao e Ironforge
local CONDITION = {}
for w in ("possible you u anyone someone any i not so can its it there available ur your"):gmatch("%S+") do
    CONDITION[w] = true
end

local function Table(v)
    return type(v) == "table" and v or {}
end

local function Town(key)
    for _, t in ipairs(Table(NS.Vocab and NS.Vocab.TOWNS)) do
        if t.key == key then return t end
    end
    return { key = key, name = key, strong = {} }
end

local function Known(id)
    for _, fn in ipairs({ IsPlayerSpell or false, C_SpellBook and C_SpellBook.IsSpellKnown or false, IsSpellKnown or false }) do
        if fn then
            local ok, known = pcall(fn, id)
            if ok and not NS.IsSecret(known) and known == true then return true end
        end
    end
    return false
end

function Mage.On()
    if not NS.Char().mage.on or not UnitClass then return false end
    local ok, _, class = pcall(UnitClass, "player")
    return ok and not NS.IsSecret(class) and class == "MAGE"
end

local function TownName(key)
    if NS.City and NS.City.Name then
        local ok, name = NS.Safe(NS.City.Name, key)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return Town(key).name
end

function Mage.Dests()
    local vocab = Mage.On() and Words()
    if not vocab then return {} end
    local off, out = NS.Char().mage.offDest, {}
    for i, key in ipairs(vocab.order) do
        local id = vocab.portals[key]
        out[i] = { key = key, name = TownName(key), spellID = id, known = Known(id), on = not off[key] }
    end
    return out
end

-- spellID = a maior graduacao que eu sei (ou a primeira)
function Mage.Dishes()
    local vocab = Mage.On() and Words()
    if not vocab then return {} end
    local off, out = NS.Char().mage.offDish, {}
    for i, d in ipairs(DISHES) do
        local ranks, best = vocab.spells[d.vocab], nil
        for _, id in ipairs(ranks) do
            if Known(id) then best = id end
        end
        out[i] = { key = d.key, name = NS.T(d.name), spellID = best or ranks[1], known = best ~= nil, on = not off[d.key] }
    end
    return out
end

local function Switch(list, map, key, on)
    for _, d in ipairs(list) do
        if d.key == key then
            map[key] = not on and true or nil
            NS.Emit("OPCAO", "mage", key)
            return true
        end
    end
    return false
end
function Mage.SetDest(key, on) return Switch(Mage.Dests(), NS.Char().mage.offDest, key, on) end
function Mage.SetDish(key, on) return Switch(DISHES, NS.Char().mage.offDish, key, on) end

-- "water", "food" ou "food and water": vai pro cliente, em ingles
function Mage.ItemText(dishes)
    local has = {}
    for k, v in pairs(type(dishes) == "table" and dishes or {}) do
        has[type(v) == "string" and v or k] = true
    end
    if has.agua and not has.comida then return "water" end
    if has.comida and not has.agua then return "food" end
    return "food and water"
end

local function Clean(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    text = (NS.Vocab and NS.Vocab.Lower and NS.Vocab.Lower(text)) or text:lower()
    text = text:sub(1, 500):gsub("[%p%c%s]+", " ")
    return " " .. strtrim(text) .. " "
end

local function HasPhrase(text, list)
    for _, phrase in pairs(list) do
        if type(phrase) == "string" and text:find(" " .. phrase .. " ", 1, true) then return true end
    end
    return false
end

-- destinos citados, na ordem do texto; "if" e "darn" so ao lado de "portal", "to"...
local function Named(text, words, vocab)
    local out, seen = {}, {}
    local function Add(key, at)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { key = key, at = at }
    end
    for _, key in ipairs(vocab.order) do
        for _, w in ipairs(Town(key).strong) do
            local at = text:find(" " .. w .. " ", 1, true)
            if at then Add(key, at) end
        end
    end
    local at = 1
    for i, w in ipairs(words) do
        if (w == "if" or w == "darn") and (vocab.near[words[i - 1] or ""] or vocab.near[words[i + 1] or ""])
            and not (w == "if" and CONDITION[words[i + 1] or ""]) then
            Add(w, at)
        end
        at = at + #w + 1
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

-- Mage.Read(texto) -> { service = "portal"|"comida", dest, dishes, offered, reason } ou nil
function Mage.Read(text)
    if NS.IsSecret(text) or type(text) ~= "string" or not Mage.On() then return nil end
    local vocab = Words()
    if not vocab then return nil end
    local clean = Clean(text)
    if HasPhrase(clean, vocab.offer) or HasPhrase(clean, Table(NS.Vocab.OFFER_PHRASES)) then return nil end
    local request = Table(NS.Vocab.REQUEST_WORDS)
    local words, asks, portal, dishes = {}, HasPhrase(clean, Table(NS.Vocab.REQUEST_PHRASES)), false, {}
    for w in clean:gmatch("%S+") do
        words[#words + 1] = w
        asks = asks or request[w] == true or vocab.request[w] == true
        portal = portal or vocab.portal[w] == true
    end
    if not asks then return nil end

    if portal then
        local named = Named(clean, words, vocab)
        if #named == 0 then
            local any = false
            for _, d in ipairs(Mage.Dests()) do any = any or (d.known and d.on) end
            return { service = "portal", dishes = {}, offered = any,
                reason = not any and NS.T("você não tem portal ligado") or nil }
        end
        local offers = {}
        for _, d in ipairs(Mage.Dests()) do offers[d.key] = d end
        for _, n in ipairs(named) do
            local d = offers[n.key]
            if d.known and d.on then
                return { service = "portal", dest = d.key, dishes = {}, offered = true }
            end
        end
        local d = offers[named[1].key]
        return { service = "portal", dest = d.key, dishes = {}, offered = false,
            reason = d.known and NS.T("portal desligado: %s", d.name) or NS.T("você não sabe o portal: %s", d.name) }
    end

    local asked = false
    local can = {}
    for _, d in ipairs(Mage.Dishes()) do can[d.key] = d.known and d.on end
    for _, d in ipairs(DISHES) do
        if HasPhrase(clean, vocab[d.vocab]) then
            asked = true
            if can[d.key] then dishes[#dishes + 1] = d.key end
        end
    end
    if not asked then return nil end
    return { service = "comida", dishes = dishes, offered = #dishes > 0,
        reason = #dishes == 0 and NS.T("você não conjura isso ou desligou") or nil }
end

NS.Slash("testemago", function(text)
    text = strtrim(tostring(text or ""))
    if not Mage.On() then
        NS.Print("Só para mago, com os serviços de mago ligados.")
        return
    end
    local read = Mage.Read(text)
    if not read then
        NS.Print("Não é pedido de portal nem de comida.")
    elseif read.service == "portal" then
        NS.Print("Portal: %s. %s", read.dest or "-", read.offered and NS.T("Você atende.") or read.reason)
    else
        NS.Print("Comida ou água: %s. %s", #read.dishes > 0 and table.concat(read.dishes, ", ") or "-",
            read.offered and NS.T("Você atende.") or read.reason)
    end
end, "mostra como uma frase é lida como pedido de mago")

NS.Locale.Add({
    ["Água"] = "Water", ["Comida"] = "Food",
    ["você não tem portal ligado"] = "you have no portal turned on",
    ["portal desligado: %s"] = "portal turned off: %s",
    ["você não sabe o portal: %s"] = "you do not know the portal: %s",
    ["você não conjura isso ou desligou"] = "you cannot conjure it or it is turned off",
    ["Só para mago, com os serviços de mago ligados."] = "Only for mages, with the mage services on.",
    ["Não é pedido de portal nem de comida."] = "Not a portal or food request.",
    ["Portal: %s. %s"] = "Portal: %s. %s",
    ["Comida ou água: %s. %s"] = "Food or water: %s. %s",
    ["Você atende."] = "You can serve it.",
    ["mostra como uma frase é lida como pedido de mago"] = "shows how a sentence is read as a mage request",
})
