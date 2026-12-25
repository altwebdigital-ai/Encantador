-- Encantador - /who: cidade e nivel de um cliente, um de cada vez, sempre a
-- partir do clique do jogador num botao seguro posto por cima do botao comum.
-- Contrato em docs/arq/40-atendimento.md, secao 7.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, ipairs, tostring, tonumber, pcall = type, ipairs, tostring, tonumber, pcall
local abs = math.abs

local Who = {}
NS.Who = Who

local GAP = 5               -- entre duas buscas
local WAIT_CHAT, WAIT_LIST = 3, 6
local KEEP = 900

local cache = {}            -- chave -> { zone, level, t }
local pending               -- { key, name, clock, clicked, waiters, wait }
local recent                -- ultima busca, por 1 s: o filtro ainda esconde as linhas dela
local lastAsk = -100
local paused = {}           -- quadros que perderam WHO_LIST_UPDATE por enquanto
local token = 0

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Results(ok, ...)
    if ok then return ... end
end

local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end

local function Str(v)
    if NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function Key(name)
    if not Str(name) then return nil end
    if NS.People and NS.People.Key then return Call("People", "Key", name) end
    return strtrim((NS.ShortName(name):gsub("%s+", " "))):lower()
end

local function Same(a, b)
    if NS.People and NS.People.Same then return Call("People", "Same", a, b) == true end
    return NS.SameName(a, b)
end

local function OrderOf(key)
    local order = Call("Orders", "Get", key)
    return type(order) == "table" and order or nil
end

-- so o que cabe num nome entra na macro: nada de aspas, barra ou quebra de linha
local function SafeName(name)
    name = Str(name) and NS.ShortName(name)
    if not name then return nil end
    name = strtrim((name:gsub("[%c\"|;/%[%]]", ""):gsub("%s+", " ")))
    if name == "" or #name > 60 then return nil end
    return name
end

-------------------------------------------------------------------------------
-- Resposta guardada
-------------------------------------------------------------------------------
function Who.Result(name)
    local hit = cache[Key(name) or ""]
    if not hit then return nil end
    local age = NS.Now() - hit.t
    if age < 0 or age >= KEEP then return nil end
    return { zone = hit.zone, level = hit.level, t = hit.t }
end

function Who.Busy()
    return pending ~= nil
end

-------------------------------------------------------------------------------
-- Enquanto espera: a resposta vai pro chat (e nao abre a janela de amigos)
-------------------------------------------------------------------------------
local function ToChat()
    local set = C_FriendList and (C_FriendList.SetWhoToUi or C_FriendList.SetWhoToUI)
    if not set then return false end
    return (pcall(set, false))
end

local function PauseList()
    local list
    if GetFramesRegisteredForEvent then
        list = { pcall(GetFramesRegisteredForEvent, "WHO_LIST_UPDATE") }
        if not list[1] then list = nil else table.remove(list, 1) end
    end
    if not list then list = { FriendsFrame } end
    for _, frame in ipairs(list) do
        if type(frame) == "table" and frame ~= NS.eventFrame then
            local ok, on = pcall(frame.IsEventRegistered, frame, "WHO_LIST_UPDATE")
            if ok and on and pcall(frame.UnregisterEvent, frame, "WHO_LIST_UPDATE") then
                paused[#paused + 1] = frame
            end
        end
    end
end

local function ResumeList()
    local list = paused
    paused = {}
    for _, frame in ipairs(list) do pcall(frame.RegisterEvent, frame, "WHO_LIST_UPDATE") end
end

-------------------------------------------------------------------------------
-- Ler as linhas
-------------------------------------------------------------------------------
-- { name, level, zone } de uma linha do /who, ou nil
local function ParseLine(text)
    local match = NS.Group and NS.Group.MatchFormat
    if not match then return nil end
    -- com guilda primeiro: a linha dela tambem cabe no formato sem guilda
    for _, fmt in ipairs({ WHO_LIST_GUILD_FORMAT or false, WHO_LIST_FORMAT or false }) do
        local args = fmt and match(text, fmt)
        if args then
            -- os formatos comecam por link e nome; o ultimo argumento e a zona
            local name = NS.Group.CleanName(args[2]) or NS.Group.CleanName(args[1])
            local zone = Str(args[#args])
            if name and zone then return { name = name, level = tonumber(args[3]), zone = strtrim(zone) } end
        end
    end
    return nil
end

local function ParseTotal(text)
    local args = NS.Group and NS.Group.MatchFormat and NS.Group.MatchFormat(text, WHO_NUM_RESULTS)
    return args and tonumber(args[1]) or nil
end

-------------------------------------------------------------------------------
-- Uma busca
-------------------------------------------------------------------------------
local function Finish(result)
    local p = pending
    if not p then return end
    pending = nil
    recent = { name = p.name, untilClock = NS.Clock() + 1, foreign = p.foreign }
    NS.After(0.5, function() if not pending then ResumeList() end end)

    local order = OrderOf(p.key)
    if result then
        cache[p.key] = { zone = result.zone, level = result.level, t = NS.Now() }
        if order then
            order.zone, order.level, order.checkedAt, order.checkFailed = result.zone, result.level, NS.Now(), false
            order.notice = ""
        end
    elseif order and (p.clicked or #p.waiters > 0) then
        order.checkFailed = true
        order.notice = NS.T("não encontrei com /who: clique de novo para convidar assim mesmo")
    end
    if order then NS.Emit("PEDIDOS", p.key) end
    local found = result and Who.Result(p.name) or nil
    for _, fn in ipairs(p.waiters) do NS.Safe(fn, found) end
end

local InstallFilter

-- chamado de dentro do clique, antes de o /who sair
local function Begin(key, name)
    InstallFilter()
    token = token + 1
    local mine = token
    pending = { key = key, name = name, waiters = {}, clicked = false }
    lastAsk = NS.Clock()
    local chat = ToChat()
    PauseList()
    NS.After(chat and WAIT_CHAT or WAIT_LIST, function()
        if pending and token == mine then Finish(nil) end
    end)
end

NS.On("CHAT_MSG_SYSTEM", function(_, text)
    if not pending or not Str(text) then return end
    local line = ParseLine(text)
    if line then
        if Same(line.name, pending.name) then Finish(line) else pending.foreign = true end
        return
    end
    -- zero resultados e resposta nossa; "N jogadores" sem o nome e busca de outro
    if ParseTotal(text) == 0 then Finish(nil) end
end)

NS.On("WHO_LIST_UPDATE", function()
    if not pending or not C_FriendList then return end
    local ok, n = pcall(C_FriendList.GetNumWhoResults)
    n = ok and not NS.IsSecret(n) and tonumber(n) or 0
    for i = 1, n do
        local good, info = pcall(C_FriendList.GetWhoInfo, i)
        if good and type(info) == "table" and Str(info.fullName) and Same(info.fullName, pending.name) then
            Finish({ zone = Str(info.area) or "", level = tonumber(NS.Plain(info.level)) })
            return
        end
    end
end)

local function Blocked(_, addon)
    if pending and Str(addon) == NS.ADDON then Finish(nil) end
end
NS.On("ADDON_ACTION_BLOCKED", Blocked)
NS.On("ADDON_ACTION_FORBIDDEN", Blocked)

-- esconde do chat so as linhas da nossa busca
local function Hide(_, _, text)
    if not Str(text) then return false end
    local mine = pending or (recent and NS.Clock() <= recent.untilClock and recent) or nil
    if not mine then return false end
    local line = ParseLine(text)
    if line then return Same(line.name, mine.name) end
    return ParseTotal(text) ~= nil and not mine.foreign
end

local filterOn = false
function InstallFilter()
    if filterOn then return end
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if add and pcall(add, "CHAT_MSG_SYSTEM", function(...)
        local ok, hide = NS.Safe(Hide, ...)
        return ok and hide or false
    end) then filterOn = true end
end

-- Who.Ask(chave, aoTerminar) -> bool, motivo. aoTerminar(resultado ou nil).
-- Nunca manda o /who: quem manda e o clique no botao seguro (Who.Cover), que ja
-- deixou a busca em andamento quando a acao do botao chama esta funcao.
function Who.Ask(key, onDone)
    local order = OrderOf(key)
    local known = Who.Result(order and order.name or key)
    if known then
        if onDone then NS.Safe(onDone, known) end
        return true
    end
    if pending and pending.key == key then
        if onDone then pending.waiters[#pending.waiters + 1] = onDone end
        return true
    end
    if pending then return false, NS.T("outra busca em andamento") end
    if NS.InCombat() then return false, NS.T("em combate não dá para buscar") end
    if NS.Clock() - lastAsk < GAP then return false, NS.T("espere alguns segundos entre as buscas") end
    return false, NS.T("a busca precisa do seu clique no botão")
end

-------------------------------------------------------------------------------
-- Botao seguro por cima do botao comum
-------------------------------------------------------------------------------
local cover, under          -- under = { button, key, name, rect }
local TryCover

local function Rect(button)
    local ok, left, bottom, width, height = pcall(button.GetRect, button)
    if not ok or NS.IsSecret(left) or type(left) ~= "number" or type(height) ~= "number" then return nil end
    local mine, base = button:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if type(mine) ~= "number" or type(base) ~= "number" or base == 0 then return nil end
    local ratio = mine / base
    return { left * ratio, bottom * ratio, width * ratio, height * ratio }
end

local function HideCover()
    if not cover or NS.InCombat() then return end
    under = nil
    cover:Hide()
end

local function Moved(a, b)
    for i = 1, 4 do
        if abs(a[i] - b[i]) > 0.5 then return true end
    end
    return false
end

local function Watch()
    if not under or NS.InCombat() then return end
    local rect = under.button:IsVisible() and Rect(under.button)
    if not rect or Moved(rect, under.rect) or under.getKey() ~= under.key or cover:IsMouseOver() == false then
        HideCover()
    end
end

-- so uma vez por aperto: o jogo chama PreClick/PostClick ao apertar e ao soltar
local function PreClick()
    if not under or NS.InCombat() or under.fired then return end
    under.fired = true
    cover:SetAttribute("macrotext", "/who n-\"" .. under.name .. "\"")
    Begin(under.key, under.name)
end

local function PostClick(_, mouse, down)
    if down or not under then return end
    local button, key = under.button, under.key
    if pending and pending.key == key then pending.clicked = true end
    HideCover()
    local click = button:GetScript("OnClick")
    if click then NS.Safe(click, button, mouse or "LeftButton", false) end
end

local function Create()
    if cover then return cover end
    if NS.InCombat() then return nil end
    cover = CreateFrame("Button", "EncantadorWhoButton", UIParent, "SecureActionButtonTemplate")
    cover:Hide()
    cover:SetFrameStrata("TOOLTIP")
    cover:RegisterForClicks("AnyDown", "AnyUp")
    cover:SetAttribute("type", "macro")
    cover:SetAttribute("useOnKeyDown", false)
    cover:SetScript("PreClick", NS.Wrap(PreClick))
    cover:SetScript("PostClick", NS.Wrap(PostClick))
    cover:SetScript("OnLeave", NS.Wrap(HideCover))
    cover:SetScript("OnUpdate", NS.Wrap(Watch))
    return cover
end

function TryCover(button, getKey)
    if NS.InCombat() or pending or NS.Clock() - lastAsk < GAP then return false end
    local ok, key, always = NS.Safe(getKey)
    if not ok or not key then return false end
    local order = OrderOf(key)
    local name = SafeName(order and order.name or key)
    if not name or Who.Result(name) then return false end
    if not always and Call("Group", "NeedsCheck", key) ~= true then return false end
    local rect = button:IsVisible() and Rect(button)
    if not rect or not Create() then return false end
    under = { button = button, key = key, name = name, rect = rect,
        getKey = function() return (select(2, NS.Safe(getKey))) end }
    cover:ClearAllPoints()
    cover:SetSize(rect[3], rect[4])
    cover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", rect[1], rect[2])
    cover:Show()
    return true
end

-- Who.Cover(botao, getKey): getKey() -> chave do cliente, sempre. sempre = true:
-- busca mesmo sem a conferencia de cidade ligada (botao "Onde esta?").
function Who.Cover(button, getKey)
    if type(button) ~= "table" or type(getKey) ~= "function" then return end
    button:HookScript("OnEnter", NS.Wrap(function()
        if TryCover(button, getKey) then return end
        -- dentro do intervalo: tenta de novo assim que ele acabar
        local left = lastAsk + GAP - NS.Clock()
        if left > 0 then
            NS.After(left + 0.05, function()
                if not under and button:IsVisible() and button:IsMouseOver() then TryCover(button, getKey) end
            end)
        end
    end))
    -- o primeiro clique pode ter sido so um aviso: o segundo ja precisa da busca
    button:HookScript("OnClick", NS.Wrap(function()
        NS.After(0, function()
            if button:IsVisible() and button:IsMouseOver() then TryCover(button, getKey) end
        end)
    end))
    button:HookScript("OnHide", NS.Wrap(function()
        if under and under.button == button then HideCover() end
    end))
end

-- o evento chega um instante antes de o jogo travar os quadros
NS.On("PLAYER_REGEN_DISABLED", function() HideCover() end)

-- /enc quem Nome: comando digitado conta como gesto do jogador
NS.Slash("quem", function(arg)
    local name = SafeName(arg)
    if not name then
        NS.Print("Use: /enc quem Nome Sobrenome")
        return
    end
    if pending or NS.Clock() - lastAsk < GAP then
        NS.Print("Espere alguns segundos entre as buscas.")
        return
    end
    local send = C_FriendList and C_FriendList.SendWho
    if not send then
        NS.Print("Este cliente não deixa o addon buscar jogadores.")
        return
    end
    Begin(Key(name), name)
    pending.waiters[1] = function(found)
        if found then
            NS.Print("%s: nível %s, %s", name, tostring(found.level or "?"), tostring(found.zone))
        else
            NS.Print("Não encontrei %s.", name)
        end
    end
    if not pcall(send, "n-\"" .. name .. "\"") then Finish(nil) end
end, "procura um jogador com /who e mostra a resposta")

NS.Locale.Add({
    ["não encontrei com /who: clique de novo para convidar assim mesmo"] =
        "not found with /who: click again to invite anyway",
    ["outra busca em andamento"] = "another lookup is running",
    ["em combate não dá para buscar"] = "no lookups in combat",
    ["espere alguns segundos entre as buscas"] = "wait a few seconds between lookups",
    ["a busca precisa do seu clique no botão"] = "the lookup needs your click on the button",
    ["Use: /enc quem Nome Sobrenome"] = "Use: /enc quem First Last",
    ["Espere alguns segundos entre as buscas."] = "Wait a few seconds between lookups.",
    ["Este cliente não deixa o addon buscar jogadores."] = "This client does not let the add-on look players up.",
    ["%s: nível %s, %s"] = "%s: level %s, %s",
    ["Não encontrei %s."] = "Could not find %s.",
    ["procura um jogador com /who e mostra a resposta"] = "looks a player up with /who and shows the answer",
})
