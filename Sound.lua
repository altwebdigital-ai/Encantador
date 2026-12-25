-- Encantador - som: todos os avisos sonoros, volume, mudo e o perfil AFK.
-- Contrato em docs/arq/10-base.md, secao 8.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local floor = math.floor

local Sound = {}
NS.Sound = Sound

NS.Defaults("sound", {
    on = true, volume = 100,
    pedido = true, entrou = true, troca = false, achado = true, pronto = true, clique = true, item = true,
    choice = {},        -- aviso -> chave da escolha
    afkVolume = 60, afk = false,
    saved = {},         -- valores originais do jogo (dialog, afk)
})

-- som de fabrica: numero de kit, ou nome de um campo do SOUNDKIT
local DEFAULT_CUE = {
    pedido = 5958,
    entrou = 7194,
    troca = "IG_CHARACTER_INFO_OPEN",
    achado = 8959,
    pronto = "TELL_MESSAGE",
    clique = "IG_MAINMENU_OPTION_CHECKBOX_ON",
    item = "RAID_WARNING",          -- o cliente pos o item na troca
}

local BUILTIN = {
    { 5958, "Aviso de pedido" },
    { 7194, "Aviso de cliente no grupo" },
    { 8959, "Aviso de achado" },
    { "IG_CHARACTER_INFO_OPEN", "Abrir janela" },
    { "TELL_MESSAGE", "Sussurro" },
    { "IG_MAINMENU_OPTION_CHECKBOX_ON", "Marcar caixa" },
    { "RAID_WARNING", "Aviso de raide" },
    { "READY_CHECK", "Chamada de pronto" },
}

local AFK_CVARS = {
    "Sound_EnableAllSound", "Sound_EnableSFX", "Sound_EnableMusic", "Sound_EnableAmbience",
    "Sound_EnableDialog", "Sound_EnableSoundWhenGameIsInBG", "Sound_MasterVolume",
}
local AFK_VALUE = {
    Sound_EnableAllSound = "1", Sound_EnableSFX = "0", Sound_EnableMusic = "0",
    Sound_EnableAmbience = "0", Sound_EnableDialog = "0", Sound_EnableSoundWhenGameIsInBG = "1",
}

local DUCK_SECONDS = 6
local duckToken = 0
local lastPlayed = {}

local function Settings()
    return NS.DB().sound
end

local function Clamp(v, low, high, default)
    v = tonumber(v) or default
    if v < low then return low end
    if v > high then return high end
    return v
end

-------------------------------------------------------------------------------
-- CVars
-------------------------------------------------------------------------------
local function GetVar(name)
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return nil end
    local ok, value = pcall(get, name)
    if not ok or value == nil or NS.IsSecret(value) then return nil end
    return tostring(value)
end

local function SetVar(name, value)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if not set then return false end
    local ok, result = pcall(set, name, value)
    return ok and result ~= false
end

-------------------------------------------------------------------------------
-- Escolha do som
-------------------------------------------------------------------------------
local function KitID(entry)
    if type(entry) == "number" then return entry end
    if type(SOUNDKIT) ~= "table" then return nil end
    return SOUNDKIT[entry]
end

local function LSM()
    if type(LibStub) ~= "table" and type(LibStub) ~= "function" then return nil end
    local ok, lib = pcall(LibStub, "LibSharedMedia-3.0", true)
    if ok and type(lib) == "table" then return lib end
    return nil
end

-- chave -> "kit"|"file", valor. nil se a chave nao presta.
local function Resolve(key)
    if type(key) ~= "string" then return nil end
    local kind, value = key:match("^(%a+):(.+)$")
    if kind == "kit" or kind == "file" then
        local n = tonumber(value)
        if n and n > 0 then return kind, n end
    elseif kind == "path" then
        return "file", value
    elseif kind == "lsm" then
        local lib = LSM()
        if lib and lib.Fetch then
            local ok, path = pcall(lib.Fetch, lib, "sound", value, true)
            if ok and (type(path) == "string" or type(path) == "number") then return "file", path end
        end
    end
    return nil
end

local function Chosen(cue)
    local kind, value = Resolve(Settings().choice[cue])
    if kind then return kind, value end
    local id = KitID(DEFAULT_CUE[cue]) or KitID("TELL_MESSAGE")
    if id then return "kit", id end
    return nil
end

-------------------------------------------------------------------------------
-- Volume: de 1 a 99 toca no canal Dialog com o volume dele baixado por 6 s.
-------------------------------------------------------------------------------
local function RestoreDialog()
    local saved = Settings().saved
    if saved.dialog == nil then return end
    if SetVar("Sound_DialogVolume", saved.dialog) then saved.dialog = nil end
end

local function Channel(volume)
    local s = Settings()
    -- no perfil AFK o volume e o geral do jogo, e so o canal Master fica ligado
    if s.afk or volume >= 100 then return "Master" end
    if GetVar("Sound_EnableDialog") == "0" then return "Master" end
    local current = GetVar("Sound_DialogVolume")
    if current == nil then return "Master" end
    local saved = s.saved
    local first = saved.dialog == nil
    -- guarda antes de mexer; com um som ja no ar, o original continua o primeiro
    if first then saved.dialog = current end
    if not SetVar("Sound_DialogVolume", tostring(volume / 100)) then
        if first then saved.dialog = nil end
        return "Master"
    end
    duckToken = duckToken + 1
    local mine = duckToken
    NS.After(DUCK_SECONDS, function()
        if mine == duckToken then RestoreDialog() end
    end)
    return "Dialog"
end

local function Emit(cue)
    local volume = floor(Clamp(Settings().volume, 0, 100, 100))
    if volume <= 0 then return false end
    local kind, value = Chosen(cue)
    if not kind then return false end
    local play
    if kind == "kit" then play = PlaySound else play = PlaySoundFile end
    if not play then return false end
    local ok = pcall(play, value, Channel(volume))
    if ok then lastPlayed[cue] = NS.Clock() end
    return ok
end

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
function Sound.Play(cue)
    if not DEFAULT_CUE[cue] then return false end
    local s = Settings()
    if not s.on or not s[cue] then return false end
    local last = lastPlayed[cue]
    if last and NS.Clock() - last < 1 then return false end
    return Emit(cue)
end

-- botao "Testar": ignora o aviso desligado e a trava de 1 s, nunca o mudo
function Sound.Test(cue)
    if not DEFAULT_CUE[cue] or not Settings().on then return false end
    return Emit(cue)
end

function Sound.Choices()
    local out, seen = {}, {}
    local function Add(key, label)
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = { key = key, label = label }
        end
    end
    for _, b in ipairs(BUILTIN) do
        local id = KitID(b[1])
        if id then Add("kit:" .. tostring(id), NS.T(b[2])) end
    end
    local lib = LSM()
    if lib and lib.List then
        local ok, list = pcall(lib.List, lib, "sound")
        if ok and type(list) == "table" then
            for _, name in ipairs(list) do
                if type(name) == "string" then Add("lsm:" .. name, name) end
            end
        end
    end
    -- sons proprios que o jogador ja escolheu (arquivo por id ou caminho)
    local choice = Settings().choice
    for cue in pairs(DEFAULT_CUE) do
        local key = choice[cue]
        if type(key) == "string" then
            local kind, value = key:match("^(%a+):(.+)$")
            if kind == "path" then
                Add(key, value:match("([^\\/]+)$") or value)
            elseif kind == "file" or kind == "kit" then
                Add(key, NS.T("Som %s", value))
            end
        end
    end
    return out
end

-- chave nil volta ao som de fabrica
function Sound.Set(cue, choiceKey)
    if not DEFAULT_CUE[cue] then return false end
    if choiceKey ~= nil then
        if type(choiceKey) ~= "string" then return false end
        local kind, value = choiceKey:match("^(%a+):(.+)$")
        if kind == "kit" or kind == "file" then
            if not value:match("^%d+$") then return false end
        elseif kind ~= "lsm" and kind ~= "path" then
            return false
        end
    end
    Settings().choice[cue] = choiceKey
    return true
end

-------------------------------------------------------------------------------
-- Perfil AFK
-------------------------------------------------------------------------------
local function AfkVolume()
    return tostring(floor(Clamp(Settings().afkVolume, 1, 100, 60)) / 100)
end

-- devolve cada valor guardado; o que nao deu pra devolver fica pra proxima
local function RestoreAfk()
    local s = Settings()
    local saved = s.saved.afk
    if type(saved) == "table" then
        for _, name in ipairs(AFK_CVARS) do
            if saved[name] ~= nil and SetVar(name, saved[name]) then saved[name] = nil end
        end
        if next(saved) ~= nil then return false end
    end
    s.saved.afk = nil
    s.afk = false
    return true
end

local function StartAfk()
    local s = Settings()
    if s.afk and type(s.saved.afk) == "table" then return true end
    RestoreDialog()
    local saved = {}
    for _, name in ipairs(AFK_CVARS) do saved[name] = GetVar(name) end
    if saved.Sound_MasterVolume == nil then return false end
    s.saved.afk = saved
    s.afk = true
    for _, name in ipairs(AFK_CVARS) do
        if saved[name] ~= nil then
            local value = name == "Sound_MasterVolume" and AfkVolume() or AFK_VALUE[name]
            if not SetVar(name, value) then
                RestoreAfk()
                return false
            end
        end
    end
    return true
end

-- Sound.Afk(on) -> true se ficou do jeito pedido
function Sound.Afk(on)
    if NS.InCombat() then
        NS.Print("Som AFK: espere o combate acabar.")
        return false
    end
    local was = Settings().afk
    local done
    if on then done = StartAfk() else done = RestoreAfk() end
    if not done then
        NS.Print("Som AFK: não consegui mexer no som do jogo.")
    elseif on and not was then
        NS.Print("Som AFK ligado: só os avisos do Encantador tocam. /enc afk desliga.")
    elseif was and not on then
        NS.Print("Som AFK desligado: som do jogo como antes.")
    end
    return done
end

function Sound.AfkOn()
    return Settings().afk == true
end

NS.Listen("OPCAO", function(_, section, key)
    if section == "sound" and key == "afkVolume" and Sound.AfkOn() then
        SetVar("Sound_MasterVolume", AfkVolume())
    end
end)

NS.On("PLAYER_LOGOUT", RestoreDialog)

-- o jogo caiu dentro dos 6 s: conserta o volume no proximo login
NS.OnLogin(function()
    RestoreDialog()
    if Sound.AfkOn() then
        NS.Print("Som AFK continua ligado. /enc afk desliga.")
    end
end)

-- "/enc afk 40": liga ja com esse volume
NS.Slash("afk", function(arg)
    local volume = tonumber((tostring(arg or ""):match("%d+")))
    if volume then
        Settings().afkVolume = math.max(1, math.min(100, volume))
        NS.Emit("OPCAO", "sound", "afkVolume")
        if Sound.AfkOn() then Sound.Afk(false) end
        Sound.Afk(true)
        return
    end
    Sound.Afk(not Sound.AfkOn())
end, "liga ou desliga o som AFK")

NS.Locale.Add({
    ["Aviso de pedido"] = "Request alert",
    ["Aviso de cliente no grupo"] = "Customer joined alert",
    ["Aviso de achado"] = "Bargain alert",
    ["Abrir janela"] = "Open window",
    ["Sussurro"] = "Whisper",
    ["Marcar caixa"] = "Checkbox tick",
    ["Aviso de raide"] = "Raid warning",
    ["Chamada de pronto"] = "Ready check",
    ["Som %s"] = "Sound %s",
    ["Som AFK: espere o combate acabar."] = "AFK sound: wait until combat ends.",
    ["Som AFK: não consegui mexer no som do jogo."] = "AFK sound: could not change the game sound settings.",
    ["Som AFK ligado: só os avisos do Encantador tocam. /enc afk desliga."] =
        "AFK sound on: only Encantador alerts play. /enc afk turns it off.",
    ["Som AFK desligado: som do jogo como antes."] = "AFK sound off: game sound as before.",
    ["Som AFK continua ligado. /enc afk desliga."] = "AFK sound is still on. /enc afk turns it off.",
    ["liga ou desliga o som AFK"] = "turns AFK sound on or off",
})
