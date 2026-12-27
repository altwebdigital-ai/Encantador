-- Encantador - destaque: marca no chat do jogo as linhas que seriam convidadas.
-- So le e pinta; nunca manda nada. Contrato em docs/arq/40-atendimento.md, secao 18.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pairs, ipairs, tonumber, pcall, select = type, pairs, ipairs, tonumber, pcall, select
local floor, max, min = math.floor, math.max, math.min

local Highlight = {}
NS.Highlight = Highlight

NS.Defaults("hl", { on = true, all = false, color = 1, text = 1, bar = true, alpha = 0.35, block = 14, icon = 14 })

local COLORS = {
    { "Verde", 0.20, 0.85, 0.30 }, { "Amarelo", 1.00, 0.85, 0.15 }, { "Laranja", 1.00, 0.55, 0.10 },
    { "Vermelho", 0.95, 0.20, 0.20 }, { "Rosa", 1.00, 0.45, 0.75 }, { "Roxo", 0.65, 0.35, 0.95 },
    { "Ciano", 0.20, 0.85, 0.95 }, { "Branco", 1.00, 1.00, 1.00 },
}
local TEXT_COLORS = {
    { "Padrão" }, { "Branco", 1, 1, 1 }, { "Preto", 0, 0, 0 }, { "Amarelo", 1.00, 0.85, 0.15 },
    { "Ciano", 0.20, 0.85, 0.95 }, { "Verde", 0.20, 0.85, 0.30 }, { "Laranja", 1.00, 0.55, 0.10 },
    { "Vermelho", 0.95, 0.20, 0.20 },
}
local BLACK = 3
-- textura transparente do jogo com um recorte so nosso: e por ela que a barra
-- acha a linha marcada
local MARKER = "|TInterface\\Common\\spacer:1:1:0:0:8:8:1:7:2:6|t"
-- so chat publico: sussurro, guilda e grupo passam sem o Encantador encostar
local EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_CHANNEL" }

local barsFailed = false

local function Setting(key, low, high)
    local v = tonumber(NS.DB().hl[key]) or low
    return max(low, min(high, v))
end

local function List(source)
    local out = {}
    for i, c in ipairs(source) do out[i] = { index = i, name = NS.T(c[1]), r = c[2], g = c[3], b = c[4] } end
    return out
end
function Highlight.Colors() return List(COLORS) end
function Highlight.TextColors() return List(TEXT_COLORS) end

function Highlight.CanBar()
    return not barsFailed
end

local function Color()
    return COLORS[floor(Setting("color", 1, #COLORS))]
end

local function BarsOn()
    return NS.DB().hl.bar and not barsFailed
end

local function Hex(c)
    return ("|cff%02x%02x%02x"):format(floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5), floor(c[4] * 255 + 0.5))
end

local function Paint(text)
    local color, bars = Color(), BarsOn()
    local index = floor(Setting("text", 1, #TEXT_COLORS))
    local ink = TEXT_COLORS[index]
    -- letra preta so se le em cima da barra; sem barra, a cor do destaque vai na letra
    if index == BLACK and not bars then ink = color end
    if not ink[2] and barsFailed then ink = color end
    if ink[2] then
        local open = Hex(ink)
        text = open .. text:gsub("|r", "|r" .. open) .. "|r"
    end
    local parts = {}
    if bars then parts[1] = MARKER end
    local block, icon = floor(Setting("block", 0, 30)), floor(Setting("icon", 0, 30))
    if block > 0 then
        parts[#parts + 1] = ("|TInterface\\Buttons\\WHITE8X8:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(block, block,
            floor(color[2] * 255 + 0.5), floor(color[3] * 255 + 0.5), floor(color[4] * 255 + 0.5))
    end
    if icon > 0 then
        parts[#parts + 1] = ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:%d:%d|t"):format(icon, icon)
    end
    local head = table.concat(parts)
    if block > 0 or icon > 0 then head = head .. " " end
    return head .. text
end

function Highlight.Sample()
    return Paint("LF enchanter, +7 stam to chest pls")
end

-------------------------------------------------------------------------------
-- Barra atras da linha inteira
-------------------------------------------------------------------------------
local holders = {}          -- quadro de chat -> { frame, bars = { texturas } }
local ticker, lastSeen, firstMark, everFound = nil, 0, nil, false

local function Lines(chat)
    if type(chat.visibleLines) == "table" then return chat.visibleLines end
    local box = chat.FontStringContainer or chat
    return { box:GetRegions() }
end

local function Holder(chat)
    local h = holders[chat]
    if h then return h end
    local box = chat.FontStringContainer or chat
    local frame = CreateFrame("Frame", nil, box)
    frame:SetAllPoints(box)
    frame:SetClipsChildren(true)
    frame:SetFrameLevel(max(0, (tonumber(box:GetFrameLevel()) or 1) - 1))
    frame:EnableMouse(false)
    h = { frame = frame, bars = {} }
    holders[chat] = h
    return h
end

local function Marked(line)
    if type(line) ~= "table" or not line.GetText then return false end
    local ok, text = pcall(line.GetText, line)
    if not ok or NS.IsSecret(text) or type(text) ~= "string" or not text:find(MARKER, 1, true) then return false end
    return line:IsShown() and true or false
end

local function PaintBars(chat)
    local n = 0
    local h = holders[chat]
    if NS.DB().hl.on and BarsOn() and chat:IsVisible() then
        local color, alpha = Color(), Setting("alpha", 0.1, 0.8)
        for _, line in ipairs(Lines(chat)) do
            if Marked(line) then
                h = h or Holder(chat)
                n = n + 1
                local bar = h.bars[n]
                if not bar then
                    bar = h.frame:CreateTexture(nil, "BACKGROUND")
                    h.bars[n] = bar
                end
                bar:SetColorTexture(color[2], color[3], color[4], 1)
                bar:ClearAllPoints()
                bar:SetPoint("TOPLEFT", line, "TOPLEFT", -2, 1)
                bar:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 2, -1)
                bar:SetAlpha(alpha * (tonumber(NS.Plain(line:GetAlpha())) or 1))
                bar:Show()
            end
        end
    end
    if h then
        for i = n + 1, #h.bars do h.bars[i]:Hide() end
    end
    return n
end

local watched = {}
local function StopTicker()
    if ticker then ticker:Cancel() end
    ticker = nil
end

local function Step()
    local found, visible = 0, false
    for chat in pairs(watched) do
        local ok, n = pcall(PaintBars, chat)
        if ok then found = found + n end
        if chat:IsVisible() then visible = true end
    end
    local now = NS.Clock()
    if found > 0 then
        everFound, lastSeen = true, now
        return
    end
    if not everFound and visible and firstMark and now - firstMark >= 3 then
        barsFailed = true
        StopTicker()
        NS.Print("A barra atrás da linha não funciona neste chat: o destaque fica na cor da letra.")
        return
    end
    if now - lastSeen >= 5 then StopTicker() end
end

local function WatchBars(chat)
    if not BarsOn() or type(chat) ~= "table" or not chat.IsVisible then return end
    -- aba escondida nao mostra a linha: nao conta como falha
    if not chat:IsVisible() then return end
    watched[chat] = true
    lastSeen = NS.Clock()
    firstMark = firstMark or lastSeen
    if not ticker then ticker = NS.Ticker(0.1, Step) end
end

-------------------------------------------------------------------------------
-- Filtro do chat
-------------------------------------------------------------------------------
local function InInstance()
    if not IsInInstance or NS.DB().svc.inInstance then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and not NS.IsSecret(inside) and (inside == true or inside == 1)
end

local function Wants(event, text, author, channelName, zoneChannelID, baseName, lineID, guid)
    local Chat = NS.Chat
    if not (Chat and Chat.EvaluateLine) or InInstance() then return false end
    local source = Chat.EventSource(event, channelName, zoneChannelID, baseName)
    if not source or Chat.IsMine(text, author, source, guid) then return false end
    -- mesma resposta que o chat ao vivo usou, guardada 5 s por linha
    local verdict = Chat.EvaluateLine(lineID, text, author, source)
    if type(verdict) ~= "table" then return false end
    return verdict.wouldInvite or (NS.DB().hl.all and verdict.pass) or false
end

local function Filter(chat, event, text, author, ...)
    if NS.IsSecret(text) or NS.IsSecret(author) or type(text) ~= "string" or type(author) ~= "string" then return false end
    if not NS.DB().hl.on or text:find(MARKER, 1, true) then return false end
    local _, channelName, _, _, zoneChannelID, _, baseName, _, lineID, guid = ...
    local ok, wants = pcall(Wants, event, text, author, channelName, zoneChannelID, baseName, lineID, guid)
    if not ok or not wants then return false end
    local painted
    ok, painted = pcall(Paint, text)
    if not ok then return false end
    pcall(WatchBars, chat)
    return false, painted, author, ...
end

NS.OnLogin(function()
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if not add then return end
    for _, event in ipairs(EVENTS) do pcall(add, event, Filter) end
end)

NS.Listen("OPCAO", function(_, section)
    if section ~= "hl" then return end
    for chat in pairs(watched) do pcall(PaintBars, chat) end
end)

NS.Slash("destaque", function()
    local chat = DEFAULT_CHAT_FRAME
    if not chat or not chat.AddMessage then
        NS.Write(Highlight.Sample())
        return
    end
    for _ = 1, 3 do chat:AddMessage(Highlight.Sample()) end
    pcall(WatchBars, chat)
end, "mostra linhas de exemplo do destaque no chat")

NS.Locale.Add({
    ["Verde"] = "Green", ["Amarelo"] = "Yellow", ["Laranja"] = "Orange", ["Vermelho"] = "Red", ["Rosa"] = "Pink",
    ["Roxo"] = "Purple", ["Ciano"] = "Cyan", ["Branco"] = "White", ["Padrão"] = "Default", ["Preto"] = "Black",
    ["A barra atrás da linha não funciona neste chat: o destaque fica na cor da letra."] =
        "The bar behind the line does not work in this chat: the highlight uses the text colour.",
    ["mostra linhas de exemplo do destaque no chat"] = "shows sample highlighted lines in the chat",
})
