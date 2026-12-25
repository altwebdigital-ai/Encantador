-- Som: avisos, volume (CVar do Dialog), escolhas e perfil AFK.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

SOUNDKIT = { IG_CHARACTER_INFO_OPEN = 839, TELL_MESSAGE = 3081, IG_MAINMENU_OPTION_CHECKBOX_ON = 856 }
local plays = {}
function PlaySound(id, channel) plays[#plays + 1] = { kind = "kit", id = id, channel = channel } return true end
function PlaySoundFile(file, channel) plays[#plays + 1] = { kind = "file", id = file, channel = channel } return true end

local ORIGINAL = {
    Sound_EnableAllSound = "0", Sound_EnableSFX = "1", Sound_EnableMusic = "1", Sound_EnableAmbience = "1",
    Sound_EnableDialog = "1", Sound_EnableSoundWhenGameIsInBG = "0", Sound_MasterVolume = "0.35",
    Sound_DialogVolume = "0.8",
}
local cvars, sets, failSet = {}, {}, {}
for k, v in pairs(ORIGINAL) do cvars[k] = v end
function GetCVar(name) return cvars[name] end
function SetCVar(name, value)
    if failSet[name] then error("SetCVar recusado") end
    cvars[name] = value
    sets[#sets + 1] = { name = name, value = value }
    return true
end
local function setsOf(name)
    local n = 0
    for _, s in ipairs(sets) do if s.name == name then n = n + 1 end end
    return n
end
local function last() return plays[#plays] end

local FILES = { "Core.lua", "Sound.lua" }
local NS = T.load(base, FILES)
local S = NS.Sound
local function db() return NS.DB().sound end

-- padroes
ok(S.Play("pedido"), "toca pedido")
eq(last().id, 5958, "kit de pedido") eq(last().channel, "Master", "volume 100 no Master")
S.Play("entrou") eq(last().id, 7194, "kit de entrou")
S.Play("achado") eq(last().id, 8959, "kit de achado")
S.Play("pronto") eq(last().id, 3081, "pronto = TELL_MESSAGE")
S.Play("clique") eq(last().id, 856, "clique")

-- trava de 1 s
local n = #plays
eq(S.Play("pedido"), false, "mesmo aviso em menos de 1 s nao toca")
eq(#plays, n, "nada tocou")
T.advance(1.1)
ok(S.Play("pedido"), "depois de 1 s toca")

-- aviso desligado, mudo, volume 0, aviso desconhecido
T.advance(2)
n = #plays
eq(S.Play("troca"), false, "troca vem desligado")
db().pedido = false
S.Play("pedido")
eq(#plays, n, "aviso desligado nao chama PlaySound")
ok(S.Test("pedido"), "Test toca aviso desligado")
eq(#plays, n + 1, "Test tocou")
db().pedido = true
db().on = false
n = #plays
S.Play("entrou") S.Test("entrou")
eq(#plays, n, "mudo geral cala tudo, ate o Test")
db().on = true
db().volume = 0
S.Play("entrou") S.Test("entrou")
eq(#plays, n, "volume 0 cala tudo")
db().volume = 100
eq(S.Play("nada"), false, "aviso desconhecido")
eq(S.Play(nil), false, "sem aviso")
eq(S.Test("nada"), false, "Test desconhecido")

-- SOUNDKIT sem o campo: cai no TELL_MESSAGE; sem os dois, silencio
T.advance(2)
db().troca = true
S.Play("troca") eq(last().id, 839, "troca")
T.advance(2)
local kit = SOUNDKIT
SOUNDKIT = { TELL_MESSAGE = 3081 }
S.Play("troca") eq(last().id, 3081, "campo faltando -> TELL_MESSAGE")
T.advance(2)
SOUNDKIT = nil
n = #plays
eq(S.Play("troca"), false, "sem SOUNDKIT fica quieto")
eq(#plays, n, "nada tocou")
SOUNDKIT = kit

-- volume 50: baixa o Dialog e devolve depois de 6 s, uma vez so
T.advance(10)
db().volume = 50
S.Play("pedido")
eq(last().channel, "Dialog", "canal Dialog")
eq(cvars.Sound_DialogVolume, "0.5", "volume baixado")
eq(db().saved.dialog, "0.8", "original guardado")
T.advance(3)
S.Play("entrou")
eq(db().saved.dialog, "0.8", "segundo som nao guarda o valor ja baixado")
local before = setsOf("Sound_DialogVolume")
T.advance(4)     -- 7 s do primeiro, 4 s do segundo
eq(cvars.Sound_DialogVolume, "0.5", "so o ultimo devolve")
T.advance(2.5)
eq(cvars.Sound_DialogVolume, "0.8", "devolveu o original")
eq(setsOf("Sound_DialogVolume"), before + 1, "devolveu uma vez so")
eq(db().saved.dialog, nil, "limpo")

-- Dialog desligado no jogo: Master sem mexer em nada
T.advance(2)
cvars.Sound_EnableDialog = "0"
before = #sets
S.Play("pedido")
eq(last().channel, "Master", "Dialog desligado usa Master")
eq(#sets, before, "nao mexeu em CVar")
cvars.Sound_EnableDialog = "1"

-- SetCVar que da erro: toca no Master, nada fica guardado, sem erro
T.advance(2)
failSet.Sound_DialogVolume = true
S.Play("pedido")
eq(last().channel, "Master", "falhou -> Master")
eq(db().saved.dialog, nil, "nada guardado")
failSet.Sound_DialogVolume = nil

-- sair do jogo dentro dos 6 s devolve na hora
T.advance(2)
S.Play("pedido")
T.fire("PLAYER_LOGOUT")
eq(cvars.Sound_DialogVolume, "0.8", "logout devolve")
T.advance(10)

-- queda dentro dos 6 s: conserta no proximo login
local function reload()
    for i = #T.frames, 1, -1 do T.frames[i] = nil end
    T.timers = {}
    NS = T.load(base, FILES)
    S = NS.Sound
end
S.Play("pedido")
eq(cvars.Sound_DialogVolume, "0.5", "baixado antes da queda")
reload()
eq(cvars.Sound_DialogVolume, "0.8", "login consertou")
eq(db().saved.dialog, nil, "limpo depois do conserto")
db().volume = 100

-- escolhas
T.advance(2)
ok(S.Set("pedido", "file:569593"), "escolhe arquivo por id")
S.Play("pedido") eq(last().kind, "file", "PlaySoundFile") eq(last().id, 569593, "id")
T.advance(2)
ok(S.Set("pedido", "path:Interface\\AddOns\\Encantador\\Sounds\\x.ogg"), "escolhe caminho")
S.Play("pedido") eq(last().id, "Interface\\AddOns\\Encantador\\Sounds\\x.ogg", "caminho")
local found
for _, c in ipairs(S.Choices()) do if c.label == "x.ogg" then found = true end end
ok(found, "arquivo proprio aparece na lista")
eq(S.Set("pedido", "kit:abc"), false, "kit invalido")
eq(S.Set("pedido", "qualquer"), false, "chave invalida")
eq(S.Set("nada", "kit:1"), false, "aviso invalido")
ok(S.Set("pedido", nil), "volta ao padrao")
T.advance(2)
S.Play("pedido") eq(last().id, 5958, "padrao de novo")

-- lsm: sem a biblioteca cai no padrao; com ela toca o arquivo e entra na lista
T.advance(2)
S.Set("pedido", "lsm:Sino")
S.Play("pedido") eq(last().id, 5958, "lsm sem biblioteca -> padrao")
T.advance(2)
function LibStub(name)
    if name ~= "LibSharedMedia-3.0" then return nil end
    return {
        Fetch = function(_, _, n2) if n2 == "Sino" then return "Sino.ogg" end end,
        List = function() return { "Sino", "Gongo" } end,
    }
end
S.Play("pedido") eq(last().id, "Sino.ogg", "som da biblioteca")
local keys = {}
for _, c in ipairs(S.Choices()) do
    ok(not keys[c.key], "sem chave repetida")
    keys[c.key] = c.label
    ok(type(c.label) == "string" and c.label ~= "", "rotulo")
end
ok(keys["kit:5958"] and keys["kit:3081"] and keys["lsm:Gongo"], "kits e biblioteca na lista")
LibStub = nil
S.Set("pedido", nil)

-- AFK: liga, recarrega, desliga, tudo volta
local function same(msg)
    for k, v in pairs(ORIGINAL) do eq(cvars[k], v, msg .. " " .. k) end
end
same("antes do AFK")
eq(S.AfkOn(), false, "comeca desligado")
ok(S.Afk(true), "liga AFK")
eq(S.AfkOn(), true, "ligado")
eq(cvars.Sound_EnableAllSound, "1", "som ligado")
eq(cvars.Sound_EnableSFX, "0", "sem efeitos") eq(cvars.Sound_EnableMusic, "0", "sem musica")
eq(cvars.Sound_EnableAmbience, "0", "sem ambiente") eq(cvars.Sound_EnableDialog, "0", "sem dialogo")
eq(cvars.Sound_EnableSoundWhenGameIsInBG, "1", "toca em segundo plano")
eq(cvars.Sound_MasterVolume, "0.6", "volume AFK")
ok(S.Afk(true), "ligar de novo")
eq(db().saved.afk.Sound_MasterVolume, "0.35", "ligar de novo nao perde o original")
db().volume = 50
T.advance(2)
S.Play("pedido") eq(last().channel, "Master", "AFK toca so no Master")
db().volume = 100
db().afkVolume = 80
NS.Emit("OPCAO", "sound", "afkVolume")
eq(cvars.Sound_MasterVolume, "0.8", "volume AFK muda na hora")

reload()
eq(S.AfkOn(), true, "continua ligado depois do reload")
NS.RunSlash("afk")
eq(S.AfkOn(), false, "/enc afk desliga")
same("depois do AFK")
ok(S.Afk(false), "desligar desligado e inofensivo")

-- combate recusa
T.combat = true
eq(S.Afk(true), false, "recusa em combate")
same("combate nao mexe")
T.combat = false

-- falha no meio ao ligar: desfaz; falha ao desligar: guarda pra tentar de novo
failSet.Sound_EnableMusic = true
eq(S.Afk(true), false, "falha ao ligar")
failSet.Sound_EnableMusic = nil
same("falha ao ligar desfaz")
-- o que falhou ficou guardado; a segunda tentativa de desligar limpa
ok(S.Afk(false), "limpa o que sobrou")
eq(S.AfkOn(), false, "desligado")
ok(S.Afk(true), "liga")
failSet.Sound_MasterVolume = true
eq(S.Afk(false), false, "nao conseguiu devolver tudo")
eq(S.AfkOn(), true, "continua marcado")
failSet.Sound_MasterVolume = nil
ok(S.Afk(false), "segunda tentativa")
same("tudo de volta")

-- sem API de CVar e sem PlaySound: nada quebra
local g, s2, p = GetCVar, SetCVar, PlaySound
GetCVar, SetCVar, PlaySound = nil, nil, nil
eq(S.Afk(true), false, "sem CVar o AFK recusa")
db().volume = 50
T.advance(2)
eq(S.Play("pedido"), false, "sem PlaySound fica quieto")
GetCVar, SetCVar, PlaySound = g, s2, p

T.done("som")
