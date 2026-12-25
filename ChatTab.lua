-- Encantador - aba de chat propria (opcional) que recebe o que o addon escreve.
-- Contrato em docs/arq/10-base.md, secao 9. Regra de ouro: se qualquer coisa
-- no caminho da aba falhar, a linha sai no chat principal com print.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, ipairs, tostring, pcall = type, ipairs, tostring, pcall
local tinsert, tremove = table.insert, table.remove

local ChatTab = {}
NS.ChatTab = ChatTab

NS.Defaults("estado", { useChatTab = false }, true)
NS.Defaults("abaChat", { lines = {}, closed = false }, true)

local NAME = "Encantador"
local PREFIX = "|cffe8c66aEncantador:|r "
local MAX_LINES, MAX_QUEUE, MAX_WINDOWS = 300, 100, 10

local frame, frameIndex         -- janela em uso nesta sessao
local gaveUp                    -- sem janela ate a opcao ser trocada
local previous                  -- linhas da sessao anterior (copia)
local replayed, entering, entered, hooked, busy = false, false, false, false, false
local queue, ticker = {}, nil

local function Plain(text)
    print(text)
end

function ChatTab.On()
    return NS.loaded == true and NS.Char().estado.useChatTab == true
end

-------------------------------------------------------------------------------
-- Historico
-------------------------------------------------------------------------------
local function Snapshot()
    if previous then return end
    previous = {}
    for _, line in ipairs(NS.Char().abaChat.lines) do
        if type(line) == "string" then previous[#previous + 1] = line end
    end
end

local function Remember(text)
    Snapshot()
    local lines = NS.Char().abaChat.lines
    lines[#lines + 1] = text
    while #lines > MAX_LINES do tremove(lines, 1) end
end

-------------------------------------------------------------------------------
-- Janela
-------------------------------------------------------------------------------
local function Lockdown()
    if not (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) then return false end
    local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
    return ok and locked == true
end

local function Truthy(v)
    return v ~= nil and v ~= false and v ~= 0
end

-- a janela i se chama Encantador e esta aberta (a mostra ou encaixada)?
local function Live(i, f)
    local ok, live = pcall(function()
        local name, shown, docked
        if GetChatWindowInfo then
            local a, _, _, _, _, _, g, _, h = GetChatWindowInfo(i)
            name, shown, docked = a, g, h
        else
            name = f.name
        end
        if name ~= NAME then return false end
        return Truthy(shown) or Truthy(docked) or Truthy(f.isDocked) or Truthy(f:IsShown())
    end)
    return ok and live == true
end

local function ActiveCount()
    if not FCF_GetNumActiveChatFrames then return nil end
    local ok, n = pcall(FCF_GetNumActiveChatFrames)
    if ok and type(n) == "number" then return n end
    return nil
end

local function Find()
    local last = NUM_CHAT_WINDOWS or MAX_WINDOWS
    local active = ActiveCount()
    if active and active > last then last = active end
    for i = 1, last do
        local f = _G["ChatFrame" .. i]
        if f and Live(i, f) then return f, i end
    end
    return nil
end

local function GiveUp(reason)
    gaveUp = true
    if reason then Plain(PREFIX .. NS.T(reason)) end
end

local function Create()
    if not FCF_OpenNewWindow then return nil end
    local active = ActiveCount()
    if active and active >= (NUM_CHAT_WINDOWS or MAX_WINDOWS) then
        GiveUp("Não há janela de chat livre: os avisos ficam no chat principal.")
        return nil
    end
    pcall(FCF_OpenNewWindow, NAME, true)
    local f, i = Find()
    if not f then
        GiveUp("Não consegui criar a aba: os avisos ficam no chat principal.")
    end
    return f, i
end

local function Replay(f)
    if replayed then return end
    replayed = true
    Snapshot()
    if #previous == 0 then return end
    pcall(f.AddMessage, f, "|cff808080--- " .. NS.T("sessão anterior") .. " ---|r")
    for _, line in ipairs(previous) do pcall(f.AddMessage, f, line) end
end

-- -> janela (ou nil), esperar (true = ainda nao da, guarde a linha)
local function Target()
    if not entered or Lockdown() then return nil, true end
    local data = NS.Char().abaChat
    if frame then
        if Live(frameIndex, frame) then return frame, false end
        frame, frameIndex = nil, nil
        data.closed = true          -- o jogador fechou a aba
    end
    local f, i = Find()
    if f then
        data.closed = false
    else
        if data.closed or gaveUp or NS.InCombat() then return nil, false end
        f, i = Create()
        if not f then return nil, false end
    end
    frame, frameIndex = f, i
    Replay(f)
    return f, false
end

local function Deliver(f, text)
    if f and pcall(function() f:AddMessage(text) end) then
        if FCF_StartAlertFlash then
            local ok, shown = pcall(f.IsShown, f)
            if ok and not shown then pcall(FCF_StartAlertFlash, f) end
        end
        return
    end
    Plain(text)
end

local function StopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function Spill()
    while #queue > 0 do Plain(tremove(queue, 1)) end
    StopTicker()
end

local Pump

local function Run()
    local f, wait = Target()
    if wait then
        -- fila cheia: a mais velha vai pro chat principal, nada se perde
        while #queue > MAX_QUEUE do Plain(tremove(queue, 1)) end
        if not ticker then ticker = NS.Ticker(1, Pump) end
        return
    end
    while #queue > 0 do Deliver(f, tremove(queue, 1)) end
    StopTicker()
end

function Pump()
    if busy then return end
    if not ChatTab.On() then Spill() return end
    busy = true
    local ok = NS.Safe(Run)
    busy = false
    if not ok then Spill() end
end

-- cria/acha a aba e repoe o historico mesmo sem linha nova
local function Open()
    if not ChatTab.On() or busy then return end
    busy = true
    NS.Safe(Target)
    busy = false
end

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
function ChatTab.Write(text)
    if NS.IsSecret(text) then Plain(text) return end
    text = tostring(text)
    -- busy: a propria criacao da janela escreveu algo
    if busy or not ChatTab.On() then Plain(text) return end
    local ok = pcall(Remember, text)
    if not ok then Plain(text) return end
    tinsert(queue, text)
    Pump()
end

local function Reset()
    frame, frameIndex, gaveUp = nil, nil, false
    NS.Char().abaChat.closed = false
end

function ChatTab.SetOn(on)
    on = on and true or false
    NS.Char().estado.useChatTab = on
    Reset()
    if on then
        NS.Print("Aba do Encantador ligada.")
    else
        Spill()
        NS.Print("Aba desligada: os avisos voltam pro chat principal. Para fechar a aba, clique nela com o botão direito e escolha Fechar janela.")
    end
end

NS.Listen("OPCAO", function(_, section, key)
    if section ~= "estado" or key ~= "useChatTab" then return end
    Reset()
    if ChatTab.On() then Open() else Spill() end
end)

-------------------------------------------------------------------------------
-- Toda linha do addon (NS.Print, NS.Write) passa por aqui: com a opcao ligada
-- vai pra aba; se algo falhar, o Core escreve no chat normal.
-------------------------------------------------------------------------------
NS.Sink = function(line)
    local ok, on = pcall(ChatTab.On)
    if not (ok and on) or NS.IsSecret(line) then return false end
    return (pcall(ChatTab.Write, line))
end

NS.On("PLAYER_ENTERING_WORLD", function()
    if entering then return end
    entering = true
    if not hooked and hooksecurefunc and FCF_Close then
        hooked = pcall(hooksecurefunc, "FCF_Close", function(closed)
            if closed and closed == frame and ChatTab.On() then
                frame, frameIndex = nil, nil
                NS.Char().abaChat.closed = true
            end
        end)
    end
    -- as janelas do chat ainda estao sendo montadas: espera um instante
    NS.After(1, function()
        entered = true
        Pump()
        Open()
    end)
end)

NS.Locale.Add({
    ["Não há janela de chat livre: os avisos ficam no chat principal."] =
        "No free chat window: messages stay in the main chat.",
    ["Não consegui criar a aba: os avisos ficam no chat principal."] =
        "Could not create the tab: messages stay in the main chat.",
    ["sessão anterior"] = "previous session",
    ["Aba do Encantador ligada."] = "Encantador tab on.",
    ["Aba desligada: os avisos voltam pro chat principal. Para fechar a aba, clique nela com o botão direito e escolha Fechar janela."] =
        "Tab off: messages go back to the main chat. To close the tab, right-click it and choose Close Window.",
})
