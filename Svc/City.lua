-- Encantador - cidades: onde estou, de qual cidade a mensagem fala, e se o
-- cliente esta em outro lugar. Contrato: docs/arq/40-atendimento.md, secao 2.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local City = {}
NS.City = City

local type, pairs, ipairs, pcall, next = type, pairs, ipairs, pcall, next

NS.Defaults("svc", { town = "off" })                    -- off, auto ou a chave de uma cidade
NS.Defaults("estado", { city = "" }, true)              -- ultima capital visitada

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Town(key)
    if NS.IsSecret(key) or type(key) ~= "string" then return nil end
    for _, t in ipairs(NS.Vocab.TOWNS) do if t.key == key then return t end end
end

function City.Name(key)
    local t = Town(key)
    if not t then return "" end
    return Text(Ask(C_Map and C_Map.GetAreaInfo, t.areaID)) or t.name
end

-- nome de zona (na lingua do cliente ou em ingles) -> chave da capital
local function KeyOfZone(zone)
    zone = Text(zone)
    if not zone then return nil end
    if Town(zone) then return zone end
    local low = NS.Vocab.Lower(zone)
    for _, t in ipairs(NS.Vocab.TOWNS) do
        if low == t.name:lower() or low == NS.Vocab.Lower(City.Name(t.key)) then return t.key end
    end
end

function City.Here()
    local map = Ask(C_Map and C_Map.GetBestMapForUnit, "player")
    for _, t in ipairs(NS.Vocab.TOWNS) do if map ~= nil and t.mapID == map then return t.key end end
    return KeyOfZone(Ask(GetRealZoneText))
end

function City.Last()
    local t = Town(NS.Char().estado.city)
    return t and t.key or nil
end

function City.Mine()
    local want = NS.DB().svc.town
    if want == "auto" then return City.Here() or City.Last() end
    local t = Town(want)
    return t and t.key or nil
end

-- A cidade e do meu lado? Faccao desconhecida: aceita.
function City.SameFaction(key)
    local t = Town(key)
    if not t then return false end
    local mine = Text(Ask(UnitFactionGroup, "player"))
    return (mine ~= "Horde" and mine ~= "Alliance") or mine == t.faction
end

-------------------------------------------------------------------------------
-- Cidades citadas. "if" e "darn" sao palavras comuns: so com "in"/"at" na frente,
-- e "in if you..." continua sendo a palavra comum.
-------------------------------------------------------------------------------
local AFTER_IF = {}
for w in ("you u i we they he she it possible any anyone someone not so that this the there"):gmatch("[^ ]+") do AFTER_IF[w] = true end

function City.InText(text)
    local out = {}
    text = Text(text)
    if not text then return out end
    local s = " " .. NS.Vocab.Lower(text):gsub("[^%w|\128-\255]+", " ") .. " "
    s = s:gsub("[ \t\r\n]+", " ")
    for _, t in ipairs(NS.Vocab.TOWNS) do
        for _, p in ipairs(t.strong) do
            if s:find(" " .. p .. " ", 1, true) then out[t.key] = true end
        end
        for _, p in ipairs(t.weak) do
            local _, to = s:find(" " .. p .. " ", 1, true)
            if to and not AFTER_IF[s:match("^([^ ]+)", to + 1) or ""] then out[t.key] = true end
        end
    end
    return out
end

-- Em que outra cidade esta quem escreveu (pedido ou leitura do Match)? nil = aqui,
-- ou nao da pra saber. Cidade da outra faccao nao conta: "sw" na Horda e outra coisa.
function City.Elsewhere(rec)
    if type(rec) ~= "table" then return nil end
    local mine = City.Mine() or City.Here()
    if not mine then return nil end
    local towns = type(rec.towns) == "table" and rec.towns or nil
    if not towns or next(towns) == nil then
        if Town(rec.town) then towns = { [rec.town] = true } else towns = City.InText(rec.text) end
    end
    if towns[mine] then return nil end
    for _, t in ipairs(NS.Vocab.TOWNS) do
        if towns[t.key] and City.SameFaction(t.key) then return t.key end
    end
    local zone = KeyOfZone(rec.zone)
    if zone and zone ~= mine then return zone end
    return nil
end

-------------------------------------------------------------------------------
-- Onde estou, em texto e em alfinete de mapa
-------------------------------------------------------------------------------
function City.Location()
    local zone = Text(Ask(GetRealZoneText)) or Text(Ask(GetZoneText)) or ""
    local sub = Text(Ask(GetSubZoneText))
    if sub and sub ~= zone then return zone ~= "" and (sub .. ", " .. zone) or sub end
    return zone
end

local restoring, original = false, nil                  -- o alfinete que o jogador tinha

local function Restore()
    restoring = false
    if original ~= nil then
        pcall(C_Map.SetUserWaypoint, original)
    elseif type(C_Map.ClearUserWaypoint) == "function" then
        pcall(C_Map.ClearUserWaypoint)
    end
    original = nil
end

function City.Pin()
    local place = City.Location()
    if not (C_Map and C_Map.SetUserWaypoint and C_Map.GetUserWaypointHyperlink and UiMapPoint) then return place end
    local map = Ask(C_Map.GetBestMapForUnit, "player")
    if not map or Ask(C_Map.CanSetUserWaypointOnMap, map) ~= true then return place end
    local pos = Ask(C_Map.GetPlayerMapPosition, map, "player")
    local point = pos and Ask(UiMapPoint.CreateFromVector2D, map, pos)
    if not point then return place end
    -- dois pedidos no mesmo segundo: o alfinete do jogador e o de antes do primeiro
    if not restoring then original = Ask(C_Map.GetUserWaypoint) end
    if not pcall(C_Map.SetUserWaypoint, point) then return place end
    local link = Text(Ask(C_Map.GetUserWaypointHyperlink))
    if not restoring then
        restoring = true
        NS.After(1, Restore)
    end
    return link or place
end

-------------------------------------------------------------------------------
-- Chegada numa capital
-------------------------------------------------------------------------------
local warned = {}

-- Um filtro do jogador que casa com o nome desta cidade esconderia os clientes
-- daqui: avisa uma vez por palavra.
local function WarnFilters(key)
    local db, Match = NS.DB().words, NS.Match
    local list = type(db) == "table" and db.filter
    if type(list) ~= "table" or not (Match and Match.Compile and Match.Find) then return end
    local town = Town(key)
    local names = { City.Name(key), town.name }
    for _, p in ipairs(town.strong) do names[#names + 1] = p end
    for _, word in ipairs(list) do
        if type(word) == "string" and not warned[key .. "\n" .. word] then
            local c = Match.Compile(word, "filtro")
            for _, name in ipairs(c and names or {}) do
                if Match.Find(name, c) then
                    warned[key .. "\n" .. word] = true
                    NS.Print("O filtro \"%s\" esconde pedidos que citam %s, a cidade em que você está.", word, City.Name(key))
                    break
                end
            end
        end
    end
end

local function Update()
    local here = City.Here()
    if not here then return end
    local state = NS.Char().estado
    local arrived = state.city ~= here
    state.city = here
    if arrived or not warned[here] then
        warned[here] = true
        WarnFilters(here)
    end
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do
    NS.On(event, function() NS.Debounce("city.onde", 1, Update) end)
end

NS.Locale.Add({
    ["O filtro \"%s\" esconde pedidos que citam %s, a cidade em que você está."] =
        "The filter \"%s\" hides requests that mention %s, the town you are in.",
})
