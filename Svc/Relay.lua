-- Encantador - pedidos repassados de outras camadas pelo addon LayerCake.
-- Sem o LayerCake nada chega aqui. O texto vem de um desconhecido por meio de
-- outro: tudo e limpo antes de virar linha de chat, e link so e refeito a partir
-- das duas formas conhecidas, com letras seguras.
--
-- O nome de quem pediu pode ser forjado por quem repassa: o Chat nunca convida nem
-- sussurra sozinho a partir daqui, so com o clique do jogador. O Chat chama
-- Relay.Seen em toda linha publica normal.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Relay = {}
NS.Relay = Relay

local type, pairs, ipairs, tonumber = type, pairs, ipairs, tonumber

local PREFIX = "LayerCakeComms"
local PROBE = "EncantadorPing"          -- maximo 16 letras
local FLOOD_LINES, FLOOD_WINDOW = 20, 10
local DUP_SECONDS, DUP_LINES, DUP_PREFIX = 30, 300, 20
local PROBE_WAIT = 1.5
local OK_KEEP, LOST_KEEP = 300, 1800
local HIDE_ERROR = 5                    -- s: a linha de erro da sondagem some do chat
local TEXT_MAX = 500

NS.Defaults("relay", { on = true })

local function Ask(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b = NS.Safe(f, ...)
    if ok then return a, b end
    return nil
end

local function Str(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function Lower(s)
    return Str(Ask("Vocab", "Lower", s)) or s:lower()
end

local function KeyOf(name)
    return Str(Ask("People", "Key", name)) or strtrim(((NS.ShortName(name) or name):gsub("%s+", " "))):lower()
end

local function Same(a, b)
    if NS.People and NS.People.Same then return Ask("People", "Same", a, b) == true end
    return NS.SameName(a, b)
end

function Relay.On()
    return NS.DB().relay.on == true
end

-------------------------------------------------------------------------------
-- Linhas ja vistas: a mesma frase chega pelo chat normal e por varios repasses
-------------------------------------------------------------------------------
local seen = {}                 -- { { at, who, flat }, ... } da mais velha pra mais nova

-- minuscula, so palavras; link vira o nome (o "..." do corte some junto)
local function Flat(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^|:]*:", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|r", "")
    text = Lower(text):gsub("[%p%c%s]+", " ")
    return strtrim(text)
end

local function Prune()
    local now = NS.Clock()
    while seen[1] and (now - seen[1].at > DUP_SECONDS or #seen > DUP_LINES) do table.remove(seen, 1) end
end

local function IsRepeat(who, flat)
    Prune()
    for i = #seen, 1, -1 do
        local s = seen[i]
        if s.flat == flat or (#s.flat >= DUP_PREFIX and #flat >= DUP_PREFIX
            and s.flat:sub(1, DUP_PREFIX) == flat:sub(1, DUP_PREFIX)) then
            -- a mesma frase de outra pessoa e outro cliente
            if s.who == who or Same(s.who, who) then return true end
        end
    end
    return false
end

local function Remember(who, flat)
    seen[#seen + 1] = { at = NS.Clock(), who = who, flat = flat }
    Prune()
end

-------------------------------------------------------------------------------
-- Da pra alcancar o jogador? Um sussurro invisivel de addon; o jogo responde
-- "nao encontrado" ou nada.
-------------------------------------------------------------------------------
local reach = {}                -- [cliente] = { ok = bool, at = relogio }
local probing = {}              -- [cliente] = { name, at, waiting = { fn } }
local hideUntil = {}            -- [cliente] = relogio

local function Known(key)
    local r = reach[key]
    if not r then return nil end
    if NS.Clock() - r.at > (r.ok and OK_KEEP or LOST_KEEP) then
        reach[key] = nil
        return nil
    end
    return r.ok
end

local function Settle(key, ok)
    local p = probing[key]
    probing[key] = nil
    reach[key] = { ok = ok, at = NS.Clock() }
    for _, fn in ipairs(p and p.waiting or {}) do NS.Safe(fn, ok) end
end

local function Locked()
    local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not fn then return false end
    local ok, v = pcall(fn)
    return ok and not NS.IsSecret(v) and v and true or false
end

local filtered = false
-- A linha de erro que a nossa sondagem provocou nao interessa ao jogador.
local function HideOwnError(_, _, line)
    local name = Ask("Msg", "NotFoundName", line)
    if not name then return false end
    local t = hideUntil[KeyOf(name)]
    if t == nil or NS.Clock() > t then return false end
    -- o jogador tambem sussurrou para ele: o aviso e dele e tem de aparecer
    return not Ask("Msg", "PlayerWhispered", name)
end

local function InstallFilter()
    if filtered then return end
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if not add then return end
    filtered = pcall(add, "CHAT_MSG_SYSTEM", function(...)
        local ok, hide = pcall(HideOwnError, ...)
        return ok and hide == true
    end)
end

-- Relay.Reachable(nome, aoSaber) -> true, false ou nil. nil = ainda nao se sabe:
-- a sondagem comecou e aoSaber(bool) e chamado em ate 1,5 s.
function Relay.Reachable(name, onDone)
    name = Str(name)
    if not name or not name:find("%S") then return false end
    name = strtrim(name)
    local key = KeyOf(name)
    local known = Known(key)
    if known ~= nil then return known end
    local p = probing[key]
    if not p then
        local send = C_ChatInfo and C_ChatInfo.SendAddonMessage
        if not send or Locked() then return true end       -- sem como saber: segue
        InstallFilter()
        p = { name = name, waiting = {} }
        probing[key] = p
        hideUntil[key] = NS.Clock() + HIDE_ERROR
        if not pcall(send, PROBE, "1", "WHISPER", name) then
            probing[key], hideUntil[key] = nil, nil
            return true
        end
        NS.After(PROBE_WAIT, function()
            if probing[key] == p then Settle(key, true) end
        end)
        -- resposta na mesma hora
        if probing[key] ~= p then return Known(key) end
    end
    if type(onDone) == "function" then p.waiting[#p.waiting + 1] = onDone end
    return nil
end

NS.On("CHAT_MSG_SYSTEM", function(_, line)
    local name = Ask("Msg", "NotFoundName", line)
    if not name then return end
    local key = KeyOf(name)
    if probing[key] then
        Settle(key, false)
    elseif reach[key] then
        reach[key] = { ok = false, at = NS.Clock() }
    end
end)

-- Toda linha publica normal. Quem fala aqui esta na minha camada.
function Relay.Seen(author, text)
    author, text = Str(author), Str(text)
    if not author or not text or not Relay.On() then return end
    local key = KeyOf(author)
    if reach[key] and not reach[key].ok then reach[key] = nil end
    Remember(author, Flat(text))
end

-------------------------------------------------------------------------------
-- Limpeza do que veio pelo fio
-------------------------------------------------------------------------------
-- So letras (com acento), espaco e apostrofo, 2 a 48.
local function CleanOrigin(name)
    name = name:gsub("%c+", ""):gsub("|", "")
    name = strtrim((name:gsub("%-.*$", ""):gsub("%s+", " ")))
    if #name < 2 or #name > 48 or name:find("[^%a%s'\128-\255]") then return nil end
    return name
end

local function CleanName(name)
    name = strtrim((name:gsub("[^%w%s'%-:,%.%(%)%+/%%\128-\255]", ""):gsub("%s+", " ")))
    return name ~= "" and #name <= 100 and name or nil
end

local LINK_COLOR = { enchant = "ff71d5ff", spell = "ff71d5ff", trade = "ffffd000", quest = "ffffff00" }

local function ItemLink(id, name)
    name = CleanName(name)
    if not name then return "" end
    local info = NS.ItemInfo(tonumber(id))
    if info and Str(info.link) then return info.link end
    return "|cffffffff|Hitem:" .. id .. "::::::::::::|h[" .. name .. "]|h|r"
end

local function OtherLink(kind, data, name)
    name = CleanName(name)
    if not name then return "" end
    kind = kind:lower()
    if not LINK_COLOR[kind] or #data > 120 or not data:find("^[%w:%-_%.]+$") then return "[" .. name .. "]" end
    return "|c" .. LINK_COLOR[kind] .. "|H" .. kind .. ":" .. data .. "|h[" .. name .. "]|h|r"
end

local function CleanText(text)
    text = text:sub(1, TEXT_MAX):gsub("%c+", " ")
    -- codigo de link e de cor que veio cru: nada dele passa
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[TA].-|[ta]", ""):gsub("|[hrn]", ""):gsub("|", "")
    text = text:gsub("<i (%d%d?%d?%d?%d?%d?%d?):([^<>]*)>", ItemLink)
    text = text:gsub("<[Ll]~(%a+)~([^~<>]*)~([^<>]*)>", OtherLink)
    return strtrim((text:gsub("%s+", " ")))
end

-------------------------------------------------------------------------------
-- Uma linha repassada
-------------------------------------------------------------------------------
local SOURCE = { trade = "chTrade", tradelocal = "chTrade", general = "chGeneral", localdefense = "chDefense", services = "chServices" }
-- 14 PvP, 15 PvE, 16 RP, 18 RP-PvP
local RULESET = { ["14"] = true, ["15"] = true, ["16"] = true, ["18"] = true }
local FACTION = { alliance = "alliance", horde = "horde" }

local flood = {}                -- [quem repassa] = { relogios }
local myRules                   -- regra do meu reino, aprendida

local function Flooding(relayer)
    local now = NS.Clock()
    local list = flood[relayer]
    if not list then
        for who, times in pairs(flood) do
            if now - times[#times] > FLOOD_WINDOW then flood[who] = nil end
        end
        list = {}
        flood[relayer] = list
    end
    while list[1] and now - list[1] >= FLOOD_WINDOW do table.remove(list, 1) end
    if #list >= FLOOD_LINES then return true end
    list[#list + 1] = now
    return false
end

-- Marca de regra (14, 15, 16, 18) e faccao no campo da camada, quando houver.
local function Marks(layer)
    local rules, faction
    for word in layer:gmatch("%w+") do
        if RULESET[word] and layer:find("%D") then rules = rules or word end
        faction = faction or FACTION[word:lower()]
    end
    return rules, faction
end

local function IsMe(name)
    if NS.People and NS.People.IsMe then return Ask("People", "IsMe", name) == true end
    local me = Str(Ask("People", "Me"))
    if me then return KeyOf(name) == me end
    return KeyOf(name) == KeyOf(NS.Player())
end

-- Leitura de uma linha do fio -> { origin, source, text } | nil, motivo
local function ReadLine(line)
    local tag, layer, origin, channel, _, text = line:match("^([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)~(.*)$")
    if tag ~= "LCR" and tag ~= "MSG" then return nil, "formato" end
    origin = CleanOrigin(origin)
    if not origin then return nil, "nome" end
    local rules, faction = Marks(layer)
    if IsMe(origin) then
        myRules = rules or myRules          -- a minha propria linha diz a minha regra
        return nil, "minha"
    end
    if rules and myRules and rules ~= myRules then return nil, "regra" end
    if faction then
        local ok, mine = pcall(UnitFactionGroup or function() end, "player")
        mine = ok and Str(mine)
        if mine and FACTION[mine:lower()] and FACTION[mine:lower()] ~= faction then return nil, "faccao" end
    end
    local source = SOURCE[strtrim(channel):lower()]
    if not source then return nil, "canal" end
    if type(NS.DB().svc) == "table" and NS.DB().svc[source] == false then return nil, "canal" end
    return { origin = origin, source = source, text = text }
end

local function OnWire(line, relayer)
    line = Str(line)
    if not line or not Relay.On() then return end
    -- conta antes de ler: linha estragada tambem gasta a cota de quem repassa
    if Flooding(Str(relayer) or "?") then return end
    local read = ReadLine(line)
    if not read then return end
    local text = CleanText(read.text)
    if text == "" then return end
    local flat = Flat(text)
    if IsRepeat(read.origin, flat) then return end
    Remember(read.origin, flat)
    if Known(KeyOf(read.origin)) == false then return end
    Ask("Chat", "Process", text, read.origin, read.source, { relay = true })
end

NS.On("CHAT_MSG_CHANNEL", function(_, text, author, _, channelName, _, _, _, _, baseName)
    local name = ((Str(channelName) or "") .. " " .. (Str(baseName) or "")):lower()
    if name:find("lcakebcn", 1, true) then return end
    if name:find("lcakerelay", 1, true) or name:find("lcakezone", 1, true) then OnWire(text, author) end
end)

-- sussurro de addon qualquer jogador manda direto pra mim, e o LayerCake nunca usa
NS.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    channel = Str(channel)
    if Str(prefix) == PREFIX and channel and channel ~= "WHISPER" then OnWire(text, sender) end
end)

NS.OnLogin(function()
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix
    if register and Relay.On() then pcall(register, PREFIX) end
end)
