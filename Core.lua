-- Encantador - nucleo: espaco compartilhado (NS), erros, eventos, sinais,
-- banco salvo, relogio, item, dinheiro, chat e comandos.
-- Todo arquivo pega o mesmo NS. Fora do jogo (testes) ele mora em
-- _G.EncantadorNS, porque ali ninguem entrega a tabela privada do addon.
--
-- Contrato (o que os outros arquivos podem usar) esta em docs/ARQUITETURA.md.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.ADDON = "Encantador"
NS.VERSION = "0.1.7"
NS.SCHEMA = 1

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor = math.floor

-------------------------------------------------------------------------------
-- Erros: nada do addon derruba outra parte dele. Todo retorno de evento,
-- relogio e clique passa por NS.Safe; o erro vai pro BugGrabber e fica em
-- NS.errors (os 30 ultimos) pra /enc erros.
-------------------------------------------------------------------------------
NS.errors = NS.errors or {}

local function OnError(err)
    local list = NS.errors
    list[#list + 1] = {
        t = time and time() or 0,
        msg = tostring(err),
        stack = debugstack and debugstack(2, 6, 0) or "",
    }
    while #list > 30 do table.remove(list, 1) end
    local handler = geterrorhandler and geterrorhandler()
    if handler then pcall(handler, err) end
    return err
end

-- NS.Safe(fn, ...) -> ok, retornos...
function NS.Safe(fn, ...)
    if type(fn) ~= "function" then return false end
    return xpcall(fn, OnError, ...)
end

-- Embrulha uma funcao pra usar direto em SetScript / C_Timer.
function NS.Wrap(fn)
    return function(...) return select(2, NS.Safe(fn, ...)) end
end

-- Valor "secreto" do cliente (nao pode ser comparado nem usado como chave).
function NS.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

function NS.Plain(v)
    if NS.IsSecret(v) then return nil end
    return v
end

-------------------------------------------------------------------------------
-- Texto e idioma. O codigo escreve em portugues; NS.T troca pelo ingles quando
-- o idioma e "en". Cada arquivo registra o proprio ingles com NS.Locale.Add.
-------------------------------------------------------------------------------
NS.Locale = NS.Locale or { en = {} }

function NS.Locale.Add(pt, en)
    if type(pt) == "table" then
        for k, v in pairs(pt) do NS.Locale.en[k] = v end
    elseif type(pt) == "string" and type(en) == "string" then
        NS.Locale.en[pt] = en
    end
end

function NS.Lang()
    local db = NS.dbTable
    return (db and db.ui and db.ui.lang) or "pt"
end

function NS.T(s, ...)
    if type(s) ~= "string" then return s end
    if NS.Lang() == "en" then s = NS.Locale.en[s] or s end
    if select("#", ...) > 0 then
        local ok, out = pcall(string.format, s, ...)
        if ok then return out end
    end
    return s
end

-- Saida de texto. NS.Sink (posto pelo ChatTab) pode levar a linha pra aba do
-- addon; se nao existir, recusar ou falhar, a linha sai no chat normal.
function NS.Write(line)
    line = tostring(line)
    local sink = NS.Sink
    if type(sink) == "function" then
        local ok, taken = pcall(sink, line)
        if ok and taken then return end
    end
    print(line)
end

function NS.Print(msg, ...)
    NS.Write("|cffe8c66aEncantador:|r " .. tostring(NS.T(tostring(msg), ...)))
end

-------------------------------------------------------------------------------
-- Dinheiro (sempre em cobre)
-------------------------------------------------------------------------------
function NS.Money(copper)
    copper = floor((tonumber(copper) or 0) + 0.5)
    local neg = copper < 0
    if neg then copper = -copper end
    local g = floor(copper / 10000)
    local s = floor(copper / 100) % 100
    local c = copper % 100
    local out
    if g > 0 then
        out = s > 0 and string.format("%dg %02ds", g, s) or (g .. "g")
    elseif s > 0 then
        out = c > 0 and string.format("%ds %02dc", s, c) or (s .. "s")
    else
        out = c .. "c"
    end
    return neg and ("-" .. out) or out
end

-- "85" = 85g | "85g50s" | "85.5g" | "50s" | "12c"; nil se nao der pra ler
function NS.ParseMoney(text)
    text = tostring(text or ""):lower():gsub("%s+", ""):gsub(",", ".")
    if text == "" then return nil end
    if text:match("^%d+%.?%d*$") then
        return floor(tonumber(text) * 10000 + 0.5)
    end
    local g = tonumber(text:match("(%d+%.?%d*)g"))
    local s = tonumber(text:match("(%d+)s"))
    local c = tonumber(text:match("(%d+)c"))
    if not (g or s or c) then return nil end
    return floor((g or 0) * 10000 + (s or 0) * 100 + (c or 0) + 0.5)
end

-------------------------------------------------------------------------------
-- Relogio
-------------------------------------------------------------------------------
function NS.Now()
    return (GetServerTime and GetServerTime()) or time()
end

function NS.Clock()
    return (GetTime and GetTime()) or 0
end

function NS.After(seconds, fn)
    C_Timer.After(seconds or 0, function() NS.Safe(fn) end)
end

-- Repete a cada N segundos. Devolve um objeto com :Cancel().
function NS.Ticker(seconds, fn)
    local handle = { cancelled = false }
    local function Step()
        if handle.cancelled then return end
        NS.Safe(fn)
        if not handle.cancelled then C_Timer.After(seconds, Step) end
    end
    function handle:Cancel() self.cancelled = true end
    C_Timer.After(seconds, Step)
    return handle
end

-- Junta varias chamadas seguidas numa so (a ultima funcao vale).
local debounced = {}
function NS.Debounce(key, seconds, fn)
    if debounced[key] then
        debounced[key] = fn
        return
    end
    debounced[key] = fn
    C_Timer.After(seconds or 0, function()
        local f = debounced[key]
        debounced[key] = nil
        NS.Safe(f)
    end)
end

-------------------------------------------------------------------------------
-- Eventos do jogo: um quadro so. NS.On(evento, fn) -> fn(evento, ...)
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame", "EncantadorEvents")
local handlers = {}

function NS.On(event, fn)
    if type(event) ~= "string" or type(fn) ~= "function" then return end
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then list.dead = true end     -- evento que este cliente nao tem
    end
    list[#list + 1] = fn
    return fn
end

function NS.Off(event, fn)
    local list = handlers[event]
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == fn then table.remove(list, i) end
    end
end

-- O cliente conhece o evento? (registrou sem erro)
function NS.HasEvent(event)
    local list = handlers[event]
    return list ~= nil and not list.dead
end

local function Dispatch(list, name, ...)
    if not list then return end
    -- copia: um retorno pode registrar ou tirar outro no meio
    local n = #list
    if n == 1 then
        NS.Safe(list[1], name, ...)
        return
    end
    local copy = {}
    for i = 1, n do copy[i] = list[i] end
    for i = 1, n do NS.Safe(copy[i], name, ...) end
end

-------------------------------------------------------------------------------
-- Sinais internos: NS.Listen("PRECOS", fn) / NS.Emit("PRECOS", ...)
-------------------------------------------------------------------------------
local listeners = {}

function NS.Listen(signal, fn)
    if type(signal) ~= "string" or type(fn) ~= "function" then return end
    listeners[signal] = listeners[signal] or {}
    table.insert(listeners[signal], fn)
    return fn
end

function NS.Unlisten(signal, fn)
    local list = listeners[signal]
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == fn then table.remove(list, i) end
    end
end

function NS.Emit(signal, ...)
    Dispatch(listeners[signal], signal, ...)
end

-------------------------------------------------------------------------------
-- Combate: o que mexe em quadro protegido espera o fim da luta.
-------------------------------------------------------------------------------
local afterCombat = {}

-- Um dos tres add-ons que o Encantador substitui esta rodando agora? -> nome ou nil
local OLD = { "Enchanting4Ever", "ProEnchanters", "DisenchanterPlus" }
function NS.OldAddon(any)
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(loaded) ~= "function" then return nil end
    for i = 1, any and 3 or 2 do            -- o DisenchanterPlus nao fala com ninguem
        local ok, on = pcall(loaded, OLD[i])
        if ok and on then return OLD[i] end
    end
end

function NS.InCombat()
    return InCombatLockdown ~= nil and InCombatLockdown() == true
end

function NS.AfterCombat(fn)
    if not NS.InCombat() then
        NS.Safe(fn)
        return true
    end
    afterCombat[#afterCombat + 1] = fn
    return false
end

-------------------------------------------------------------------------------
-- Banco salvo. Cada modulo declara os proprios padroes ao carregar:
--   NS.Defaults("de", { minProfit = 5000 })            conta
--   NS.Defaults("fila", { ... }, true)                 por personagem
-- NS.DB() / NS.Char() devolvem o banco ja saneado: campo faltando ganha o
-- padrao, tipo errado volta ao padrao, o resto fica como o jogador deixou.
-- Padrao {} (tabela vazia) = lista ou mapa livre: so garante que e tabela.
-------------------------------------------------------------------------------
local DEFAULTS = { schema = NS.SCHEMA, ui = { lang = "pt" } }
local CHAR_DEFAULTS = { schema = NS.SCHEMA }
local migrations = {}

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
NS.Copy = Copy

local function Fill(dst, defaults)
    for k, def in pairs(defaults) do
        local cur = dst[k]
        if cur == nil or type(cur) ~= type(def) then
            dst[k] = Copy(def)
        elseif type(def) == "table" and next(def) ~= nil then
            Fill(cur, def)
        end
    end
    return dst
end

function NS.Defaults(section, values, perChar)
    if type(section) ~= "string" or type(values) ~= "table" then return end
    local root = perChar and CHAR_DEFAULTS or DEFAULTS
    root[section] = root[section] or {}
    for k, v in pairs(values) do root[section][k] = v end
    -- banco ja aberto (arquivo carregado depois): aplica agora
    local open = perChar and NS.charTable or NS.dbTable
    if open then
        if type(open[section]) ~= "table" then open[section] = {} end
        Fill(open[section], root[section])
    end
end

-- NS.Migrate(2, function(db, char) ... end): roda uma vez quando o banco
-- salvo e de versao menor que a dada.
function NS.Migrate(version, fn)
    migrations[#migrations + 1] = { v = version, fn = fn }
    table.sort(migrations, function(a, b) return a.v < b.v end)
end

local function Open(globalName, defaults, cacheKey)
    local saved = _G[globalName]
    if type(saved) == "table" and saved == NS[cacheKey] then return saved end
    if type(saved) ~= "table" then
        saved = {}
        _G[globalName] = saved
    end
    local from = tonumber(saved.schema) or 0
    Fill(saved, defaults)
    NS[cacheKey] = saved
    saved.schemaFrom = (from > 0 and from < NS.SCHEMA) and from or nil
    return saved
end

function NS.DB()
    return Open("EncantadorDB", DEFAULTS, "dbTable")
end

function NS.Char()
    return Open("EncantadorCharDB", CHAR_DEFAULTS, "charTable")
end

local function RunMigrations()
    local db, char = NS.DB(), NS.Char()
    local from = math.min(db.schemaFrom or NS.SCHEMA, char.schemaFrom or NS.SCHEMA)
    for _, m in ipairs(migrations) do
        if m.v > from and m.v <= NS.SCHEMA then NS.Safe(m.fn, db, char) end
    end
    db.schema, char.schema = NS.SCHEMA, NS.SCHEMA
    db.schemaFrom, char.schemaFrom = nil, nil
end

-------------------------------------------------------------------------------
-- Ciclo de vida: NS.OnLoad (banco pronto) e NS.OnLogin (personagem no mundo).
-- Registrado depois da hora, roda na hora.
-------------------------------------------------------------------------------
local onLoad, onLogin = {}, {}
NS.loaded, NS.loggedIn = NS.loaded or false, NS.loggedIn or false

function NS.OnLoad(fn)
    if NS.loaded then NS.Safe(fn) else onLoad[#onLoad + 1] = fn end
end

function NS.OnLogin(fn)
    if NS.loggedIn then NS.Safe(fn) else onLogin[#onLogin + 1] = fn end
end

local function RunAll(list)
    for i = 1, #list do NS.Safe(list[i]) end
    for i = #list, 1, -1 do list[i] = nil end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) == NS.ADDON and not NS.loaded then
            -- o jogo acabou de trocar as globais salvas: reabre e saneia
            NS.dbTable, NS.charTable = nil, nil
            RunMigrations()
            NS.loaded = true
            RunAll(onLoad)
        end
    elseif event == "PLAYER_LOGIN" then
        if not NS.loggedIn then
            NS.loggedIn = true
            RunAll(onLogin)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if #afterCombat > 0 then
            local run = afterCombat
            afterCombat = {}
            for i = 1, #run do NS.Safe(run[i]) end
        end
    end
    Dispatch(handlers[event], event, ...)
end)
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
NS.eventFrame = eventFrame

-------------------------------------------------------------------------------
-- Jogador e nomes
-------------------------------------------------------------------------------
function NS.Player()
    return (UnitName and UnitName("player")) or "?"
end

-- "Fulano-Reino" -> "Fulano"
function NS.ShortName(name)
    if type(name) ~= "string" then return nil end
    return (name:match("^([^%-]+)")) or name
end

function NS.SameName(a, b)
    a, b = NS.ShortName(a), NS.ShortName(b)
    return a ~= nil and b ~= nil and a:lower() == b:lower()
end

-------------------------------------------------------------------------------
-- Item
-------------------------------------------------------------------------------
-- "|Hitem:123:...|h" ou 123 ou "123" -> 123
function NS.ItemIDFrom(item)
    if type(item) == "number" then return item > 0 and floor(item) or nil end
    if type(item) ~= "string" then return nil end
    local id = item:match("item:(%d+)") or item:match("^%s*(%d+)%s*$")
    id = tonumber(id)
    return id and id > 0 and id or nil
end

local itemCache, itemCacheSize = {}, 0

-- Dados do item ja carregados no cliente, ou nil (ainda nao veio do servidor).
-- item = id ou link. Com link, ilvl e o nivel real daquela peca.
-- Campos: id, name, link, quality, ilvl, minLevel, stack, equipLoc, icon,
--         vendor (cobre), classID, subclassID, bind
function NS.ItemInfo(item)
    if item == nil or NS.IsSecret(item) then return nil end
    local hit = itemCache[item]
    if hit then return hit end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local name, link, quality, ilvl, minLevel, _, _, stack, equipLoc, icon, vendor, classID, subclassID, bind = get(item)
    if not name or not link then return nil end
    if type(item) == "string" and C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, real = pcall(C_Item.GetDetailedItemLevelInfo, item)
        if ok and type(real) == "number" and real > 0 then ilvl = real end
    end
    local info = {
        id = NS.ItemIDFrom(link) or NS.ItemIDFrom(item), name = name, link = link,
        quality = tonumber(quality) or 0, ilvl = tonumber(ilvl) or 0, minLevel = tonumber(minLevel) or 0,
        stack = tonumber(stack) or 1, equipLoc = equipLoc or "", icon = icon,
        vendor = tonumber(vendor) or 0, classID = tonumber(classID), subclassID = tonumber(subclassID),
        bind = tonumber(bind) or 0,
    }
    if itemCacheSize >= 3000 then itemCache, itemCacheSize = {}, 0 end
    itemCache[item] = info
    itemCacheSize = itemCacheSize + 1
    return info
end

-- Chama fn(info) quando o item carregar; fn(nil) se nao vier em 6 s.
local waiting = {}
function NS.WhenItem(item, fn)
    local info = NS.ItemInfo(item)
    if info then
        NS.Safe(fn, info)
        return
    end
    local id = NS.ItemIDFrom(item)
    if not id then
        NS.Safe(fn, nil)
        return
    end
    local entry = { item = item, fn = fn, done = false }
    waiting[id] = waiting[id] or {}
    table.insert(waiting[id], entry)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    NS.After(6, function()
        if entry.done then return end
        entry.done = true
        NS.Safe(fn, NS.ItemInfo(item))
    end)
end

NS.On("GET_ITEM_INFO_RECEIVED", function(_, id)
    local list = id and waiting[id]
    if not list then return end
    waiting[id] = nil
    for _, entry in ipairs(list) do
        if not entry.done then
            entry.done = true
            NS.Safe(entry.fn, NS.ItemInfo(entry.item))
        end
    end
end)

-------------------------------------------------------------------------------
-- Chat: um ponto so pra mandar mensagem (os testes olham aqui).
-- kind = "WHISPER" | "SAY" | "YELL" | "PARTY" | "RAID" | "CHANNEL" | "EMOTE"
-- target = nome (WHISPER) ou numero do canal (CHANNEL). Corta em 255.
-------------------------------------------------------------------------------
function NS.SendChat(text, kind, target)
    text = tostring(text or "")
    if text == "" or not kind then return false end
    if #text > 255 then text = text:sub(1, 255) end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    NS.sendingChat = true               -- o vigia de Svc/Msg.lua separa as nossas das do jogador
    local ok = pcall(send, text, kind, nil, target)
    NS.sendingChat = false
    return ok
end

-------------------------------------------------------------------------------
-- Confirmacao antes do que nao tem volta: NS.Confirm(texto, aoSim, aoNao)
-------------------------------------------------------------------------------
-- Uma pergunta por vez: a segunda espera a primeira ser respondida (a caixa
-- do jogo e uma so; trocar os retornos dela no meio faria o "Nao" de uma
-- rodar o codigo da outra).
local confirmQueue, confirmNow, confirmBusy = {}, nil, false

local function ConfirmNext()
    if confirmNow or confirmBusy then return end
    local q = table.remove(confirmQueue, 1)
    if not q then return end
    confirmNow = q
    local shown = pcall(StaticPopup_Show, "ENCANTADOR_CONFIRM", q.text)
    if not shown then
        confirmNow = nil
        if q.onNo then NS.Safe(q.onNo) end
        return ConfirmNext()
    end
end

local function ConfirmAnswer(yes)
    local q = confirmNow
    if not q then return end
    confirmNow = nil
    -- a proxima so no quadro seguinte: o jogo esconde a caixa depois do clique, e
    -- uma pergunta feita dentro da resposta seria respondida "Nao" por esse OnHide
    confirmBusy = true
    local fn
    if yes then fn = q.onYes else fn = q.onNo end
    if fn then NS.Safe(fn) end
    NS.After(0, function()
        confirmBusy = false
        ConfirmNext()
    end)
end

function NS.Confirm(text, onYes, onNo)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        -- sem a caixa do jogo nao da pra perguntar: nao faz
        if onNo then NS.Safe(onNo) end
        return false
    end
    if not StaticPopupDialogs["ENCANTADOR_CONFIRM"] then
        StaticPopupDialogs["ENCANTADOR_CONFIRM"] = {
            text = "%s", button1 = YES or "Yes", button2 = NO or "No",
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
            OnAccept = function() ConfirmAnswer(true) end,
            OnCancel = function() ConfirmAnswer(false) end,
            -- fechada sem resposta (outra caixa tomou o lugar, tela de carga): vale Nao
            OnHide = function() ConfirmAnswer(false) end,
        }
    end
    if #confirmQueue >= 20 then
        if onNo then NS.Safe(onNo) end
        return false
    end
    confirmQueue[#confirmQueue + 1] = { text = tostring(text), onYes = onYes, onNo = onNo }
    ConfirmNext()
    return true
end

-------------------------------------------------------------------------------
-- Comandos: /enc e /encantador. NS.Slash("fila", fn, "abre a fila")
-------------------------------------------------------------------------------
local commands, commandOrder = {}, {}

function NS.Slash(name, fn, help)
    name = tostring(name):lower()
    if not commands[name] then commandOrder[#commandOrder + 1] = name end
    commands[name] = { fn = fn, help = help }
end

local function RunSlash(msg)
    msg = strtrim(tostring(msg or ""))
    local name, rest = msg:match("^(%S+)%s*(.*)$")
    name = name and name:lower() or ""
    local cmd = commands[name]
    if cmd then
        NS.Safe(cmd.fn, rest or "")
    elseif name == "" and NS.Toggle then
        NS.Safe(NS.Toggle)
    else
        NS.Print("Comandos:")
        for _, n in ipairs(commandOrder) do
            NS.Write("  |cffe8c66a/enc " .. n .. "|r  " .. tostring(NS.T(commands[n].help or "")))
        end
    end
end
NS.RunSlash = RunSlash

SLASH_ENCANTADOR1, SLASH_ENCANTADOR2 = "/enc", "/encantador"
SlashCmdList["ENCANTADOR"] = RunSlash

NS.Slash("erros", function()
    if #NS.errors == 0 then
        NS.Print("Nenhum erro nesta sessão.")
        return
    end
    NS.Print("Erros desta sessão: %d", #NS.errors)
    for i = math.max(1, #NS.errors - 4), #NS.errors do
        NS.Write("  " .. tostring(NS.errors[i].msg))
    end
end, "mostra os últimos erros do addon")

NS.Slash("lang", function(arg)
    arg = tostring(arg or ""):lower()
    local db = NS.DB()
    if arg ~= "pt" and arg ~= "en" then arg = (db.ui.lang == "pt") and "en" or "pt" end
    db.ui.lang = arg
    NS.Emit("IDIOMA", arg)
    NS.Print(arg == "en" and "Language: English." or "Idioma: português.")
end, "troca o idioma (pt / en)")

NS.Locale.Add({
    ["Comandos:"] = "Commands:",
    ["Nenhum erro nesta sessão."] = "No errors this session.",
    ["Erros desta sessão: %d"] = "Errors this session: %d",
    ["mostra os últimos erros do addon"] = "shows the add-on's latest errors",
    ["troca o idioma (pt / en)"] = "switches the language (pt / en)",
})
