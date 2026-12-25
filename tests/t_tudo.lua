-- O addon inteiro, na ordem do .toc, no cliente de mentira: carrega, entra, abre
-- cada tela, passa por eventos, combate, idioma, tema e /reload sem erro.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local files = {}
for raw in io.lines(base .. "Encantador.toc") do
    local l = raw:gsub("\r", ""):gsub("\\", "/")
    if l ~= "" and l:sub(1, 1) ~= "#" then files[#files + 1] = l end
end
do  -- os dois .toc iguais, e nenhum arquivo .lua esquecido
    local a, b = assert(io.open(base .. "Encantador.toc", "rb")), assert(io.open(base .. "Encantador_Camelot.toc", "rb"))
    eq(a:read("a"), b:read("a"), "os dois .toc") a:close() b:close()
    local v
    for raw in io.lines(base .. "Encantador.toc") do v = v or raw:match("^## Version: ([%d%.]+)") end
    T.version = v
end
if not IsInInstance then function IsInInstance() return false, "none" end end
if not IsInGroup then function IsInGroup() return false end end
if not IsInRaid then function IsInRaid() return false end end
if not IsInGuild then function IsInGuild() return false end end

local PAGES = { "pedidos", "desencantar", "encantar", "compras", "historico", "mensagens", "opcoes" }
local function Session(tag)
    -- fecha a sessao anterior: os quadros velhos nao ouvem mais
    for _, f in ipairs(T.frames) do rawset(f, "_events", {}) end
    T.timers = T.timers and {} or T.timers
    local NS = T.load(base, files)
    T.fire("PLAYER_ENTERING_WORLD", true, false) T.advance(3)
    T.noErrors(tag .. ": entrar")
    eq(NS.VERSION, T.version, "versao do .toc = Core")
    local Main = NS.UI.Main
    for _, lang in ipairs({ "pt", "en" }) do
        NS.DB().ui.lang = lang NS.Emit("IDIOMA") T.advance(0.2)
        for _, p in ipairs(PAGES) do
            Main.Open(p) T.advance(0.3)
            T.noErrors(tag .. " " .. lang .. ": tela " .. p)
            ok(Main.IsShown(), tag .. ": janela aberta em " .. p)
            eq(Main.Page(), p, tag .. ": pagina")
        end
    end
    NS.DB().ui.lang = "pt" NS.Emit("IDIOMA")
    ok(not T.findText("esta tela ainda não existe"), "todas as telas existem")
    return NS, Main
end

local NS, Main = Session("primeira vez")
-- eventos comuns com e sem dados
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE",
    "GROUP_ROSTER_UPDATE", "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA", "MAIL_SHOW", "MAIL_CLOSED", "WHO_LIST_UPDATE",
    "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "LOOT_READY", "LOOT_CLOSED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS", "PLAYER_LEAVING_WORLD" }) do
    T.fire(e) T.advance(0.5) T.noErrors("evento " .. e)
end
for _, s in ipairs({ T.SECRET, "wtb crusader pst", "|cffffffff|Hitem:1:|h[x]|h|r wtb", "", "lf enchanter +15 agi 2h" }) do
    T.fire("CHAT_MSG_CHANNEL", s, "Fulano Teste", "", "2. Trade", "", "", 2, 2, "Trade", 0, 1, "Player-1-0009") T.advance(1)
    T.fire("CHAT_MSG_WHISPER", s, "Fulano Teste", "", "", "", "", 0, 0, "", 0, 2, "Player-1-0009") T.advance(1)
end
T.noErrors("chat")
-- combate: nada protegido pode ser tocado
Main.Open("desencantar") T.advance(0.3)
T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.advance(1)
T.fire("BAG_UPDATE_DELAYED") T.advance(1) for _, p in ipairs(PAGES) do Main.Open(p) T.advance(0.2) end Main.Close() NS.UI.QueueWindow.Toggle()
T.noErrors("em combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(2) T.noErrors("depois do combate")
-- comandos
for _, c in ipairs({ "", "ajuda", "fila", "ah", "avisos", "erros", "layout", "nao-existe" }) do
    NS.RunSlash(c) T.advance(0.3) T.noErrors("/enc " .. c)
end
-- a ajuda nao pode anunciar comando que nao existe
do
    local src = assert(io.open(base .. "UI/Options.lua", "rb")) local text = src:read("a") src:close()
    local n = 0
    for cmd in text:match("local COMMANDS = (%b{})"):gmatch('"/enc (%w+)') do
        n = n + 1
        local unknown = #T.printed
        NS.RunSlash(cmd) T.advance(0.3) T.noErrors("ajuda: /enc " .. cmd)
        for i = unknown + 1, #T.printed do ok(not tostring(T.printed[i]):find("Comandos:", 1, true), "comando anunciado existe: " .. cmd) end
        while #T.popups > 0 do T.answer(false) end
    end
    ok(n >= 20, "leu a lista de comandos")
    local db = NS.DB()
    NS.RunSlash("cidade org") eq(db.svc.town, "org", "cidade pela chave") NS.RunSlash("cidade Undercity") eq(db.svc.town, "uc", "cidade pelo nome")
    NS.RunSlash("cidade xyz") eq(db.svc.town, "uc", "cidade desconhecida nao muda") NS.RunSlash("cidade off") eq(db.svc.town, "off", "cidade off")
    NS.RunSlash("ignorar Fulano Chato") ok(NS.People.Ignored("Fulano Chato"), "ignorou") NS.RunSlash("ignorar fulano chato") ok(not NS.People.Ignored("Fulano Chato"), "voltou a ouvir")
    NS.RunSlash("limparignorados") NS.RunSlash("precos") NS.RunSlash("som teste") T.advance(10)
    local on = db.sound.on NS.RunSlash("som") eq(db.sound.on, not on, "som") NS.RunSlash("som") eq(db.sound.on, on, "som volta")
    NS.RunSlash("afk 40") eq(db.sound.afkVolume, 40, "volume afk") if NS.Sound.AfkOn() then NS.RunSlash("afk") end
    T.noErrors("comandos novos")
end
Encantador_CompartmentClick(nil, "LeftButton") Encantador_CompartmentEnter(nil, UIParent) Encantador_CompartmentLeave() T.noErrors("compartimento")
-- hora passando com tudo aberto
T.advance(120) T.noErrors("dois minutos parado")

-- /reload com os dados desta sessao
Session("reload")
-- dados salvos estragados
for _, bad in ipairs({ "texto", 5, true }) do
    local db = {}
    for k in pairs(EncantadorDB) do db[k] = bad end
    EncantadorDB = db
    local c = {}
    for k in pairs(EncantadorCharDB) do c[k] = bad end
    EncantadorCharDB = c
    Session("dados estragados (" .. tostring(bad) .. ")")
end
T.done("addon inteiro")
