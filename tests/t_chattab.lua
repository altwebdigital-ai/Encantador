-- Aba de chat: criar/achar, fila, historico e queda para o print.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local lockdown, flashes, opened = false, 0, 0
C_ChatInfo.InChatMessagingLockdown = function() return lockdown end

local windows = {}
local function setWindow(i, name, open)
    local f = { name = name, messages = {}, shown = false, isDocked = open and 1 or nil }
    function f:AddMessage(text)
        if self.broken then error("AddMessage quebrou") end
        self.messages[#self.messages + 1] = text
    end
    function f:IsShown() return self.shown end
    windows[i] = f
    _G["ChatFrame" .. i] = f
    return f
end
local function clearWindows()
    for i = 1, 10 do windows[i] = nil; _G["ChatFrame" .. i] = nil end
    setWindow(1, "General", true)
    setWindow(2, "Log", true)
end
NUM_CHAT_WINDOWS = 10
function GetChatWindowInfo(i)
    local f = windows[i]
    if not f then return "", 14, 1, 1, 1, 1, false, false, nil end
    return f.name, 14, 1, 1, 1, 1, f.shown, false, f.isDocked
end
function FCF_GetNumActiveChatFrames()
    local n = 0
    for _, f in pairs(windows) do if f.isDocked then n = n + 1 end end
    return n
end
local function openWindow(name)
    opened = opened + 1
    for i = 1, 10 do
        if not (windows[i] and windows[i].isDocked) then return setWindow(i, name, true) end
    end
end
FCF_OpenNewWindow = openWindow
function FCF_Close(f) f.isDocked = nil; f.shown = false end
function FCF_StartAlertFlash() flashes = flashes + 1 end

local FILES = { "Core.lua", "ChatTab.lua" }
local NS, C
local function reload()
    for i = #T.frames, 1, -1 do T.frames[i] = nil end
    T.timers = {}
    NS = T.load(base, FILES)
    C = NS.ChatTab
end
local function enter() T.fire("PLAYER_ENTERING_WORLD"); T.advance(2) end
local function fresh()
    EncantadorDB, EncantadorCharDB = nil, nil
    clearWindows()
    lockdown, opened, flashes = false, 0, 0
    FCF_OpenNewWindow = openWindow
    T.combat = false
    T.printed = {}
    reload()
end
local function printed(text)
    local n = 0
    for _, l in ipairs(T.printed) do if l:find(text, 1, true) then n = n + 1 end end
    return n
end
local function tab()
    for _, f in pairs(windows) do if f.name == "Encantador" and f.isDocked then return f end end
end
local function count(f, text)
    local n = 0
    for _, l in ipairs(f.messages) do if l:find(text, 1, true) then n = n + 1 end end
    return n
end

-- desligado: igual ao Core
fresh() enter()
eq(C.On(), false, "vem desligado")
NS.Print("ola %d", 7)
eq(T.printed[#T.printed], "|cffe8c66aEncantador:|r ola 7", "print normal")
C.Write("direto")
eq(T.printed[#T.printed], "direto", "Write desligado usa print")
eq(opened, 0, "nenhuma janela")

-- ligado: cria a aba uma vez, escreve nela, pisca quando escondida
C.SetOn(true)
eq(C.On(), true, "ligado")
eq(opened, 1, "criou")
local w = tab()
ok(w, "aba existe")
eq(count(w, "Aba do Encantador ligada."), 1, "confirmacao na aba")
T.printed = {}
NS.Print("ola %d", 8)
eq(count(w, "Encantador:|r ola 8"), 1, "linha na aba")
eq(printed("ola 8"), 0, "nao repete no chat principal")
ok(flashes > 0, "pisca escondida")
local n = flashes
w.shown = true
NS.Print("visivel")
eq(flashes, n, "a mostra nao pisca")
eq(opened, 1, "nao cria de novo")

-- desligar: volta pro principal e explica como fechar
T.printed = {}
C.SetOn(false)
eq(printed("Fechar janela"), 1, "nota de como fechar")
NS.Print("depois")
eq(printed("depois"), 1, "voltou pro principal")
eq(count(w, "depois"), 0, "aba nao recebe")

-- sessao nova: acha a aba pelo nome e repoe o historico uma vez
C.SetOn(true)
NS.Print("antes do reload")
reload()
enter()
eq(opened, 1, "achou a aba, nao criou outra")
eq(count(w, "sessão anterior"), 1, "cabecalho uma vez")
eq(count(w, "antes do reload"), 2, "linha reposta")
NS.Print("nova")
C.SetOn(false) C.SetOn(true)
eq(count(w, "sessão anterior"), 1, "nao repoe de novo")

-- 301 linhas ficam 300
fresh() enter()
C.SetOn(true)
for i = 1, 301 do C.Write("linha " .. i) end
local lines = NS.Char().abaChat.lines
eq(#lines, 300, "300 linhas")
eq(lines[300], "linha 301", "a ultima fica")
eq(lines[1], "linha 2", "as velhas saem")

-- antes de PLAYER_ENTERING_WORLD a linha espera
fresh()
NS.Char().estado.useChatTab = true
NS.Print("cedo")
eq(opened, 0, "nao cria cedo")
eq(printed("cedo"), 0, "guardada")
T.advance(5)
eq(opened, 0, "continua esperando")
enter()
eq(count(tab(), "cedo"), 1, "entregue depois")
T.advance(3)
eq(#T.timers, 0, "relogio parou")

-- logo depois de entrar as janelas ainda estao sendo montadas: nao cria antes
fresh()
NS.Char().estado.useChatTab = true
T.fire("PLAYER_ENTERING_WORLD")
NS.Print("montando")
eq(opened, 0, "nao cria antes das janelas")
setWindow(3, "Encantador", true)
T.advance(2)
eq(opened, 0, "achou a janela restaurada")
eq(count(tab(), "montando"), 1, "entregue nela")

-- trava do chat: espera, depois entrega em ordem, sem criar janela na trava
fresh() enter()
lockdown = true
C.SetOn(true)
NS.Print("um") NS.Print("dois")
eq(opened, 0, "nao cria na trava")
eq(printed("um"), 0, "esperando")
T.advance(3)
eq(opened, 0, "ainda na trava")
lockdown = false
T.advance(1.5)
w = tab()
eq(count(w, "um"), 1, "entregue depois") eq(count(w, "dois"), 1, "a segunda tambem")
ok(w.messages[#w.messages]:find("dois", 1, true), "em ordem")
T.advance(3)
eq(#T.timers, 0, "relogio parou")

-- fila cheia: o excesso vai pro chat principal, nada se perde
lockdown = true
T.printed = {}
for i = 1, 105 do C.Write("fila " .. i .. ";") end
eq(#T.printed, 5, "5 sairam no principal")
eq(T.printed[1], "fila 1;", "as mais velhas")
lockdown = false
T.advance(2)
eq(count(tab(), "fila "), 100, "100 na aba")

-- desligar com fila: nada some
lockdown = true
T.printed = {}
C.Write("presa")
C.SetOn(false)
eq(printed("presa"), 1, "a fila sai no principal")
lockdown = false

-- em combate nao cria: principal agora, aba depois
fresh() enter()
T.combat = true
C.SetOn(true)
NS.Print("na luta")
eq(opened, 0, "nao cria em combate")
eq(printed("na luta"), 1, "chega no principal")
T.combat = false
NS.Print("fim da luta")
eq(opened, 1, "criou depois")
eq(count(tab(), "fim da luta"), 1, "na aba")

-- sem FCF_OpenNewWindow: print
fresh() enter()
FCF_OpenNewWindow = nil
C.SetOn(true)
NS.Print("sem api")
eq(printed("sem api"), 1, "caiu no print")

-- sem janela livre: avisa uma vez
fresh() enter()
for i = 3, 10 do setWindow(i, "x" .. i, true) end
C.SetOn(true)
NS.Print("a1") NS.Print("a2")
eq(printed("janela de chat livre"), 1, "avisa uma vez")
eq(printed("a1"), 1, "principal") eq(printed("a2"), 1, "principal")
eq(opened, 0, "nem tenta")

-- criar da erro: print, sem erro pro jogo
fresh() enter()
FCF_OpenNewWindow = function() error("boom") end
C.SetOn(true)
NS.Print("b1") NS.Print("b2")
eq(printed("Não consegui criar a aba"), 1, "avisa uma vez")
eq(printed("b1"), 1, "b1 chegou") eq(printed("b2"), 1, "b2 chegou")

-- AddMessage quebrado: print
fresh() enter()
C.SetOn(true)
tab().broken = true
NS.Print("quebrada")
eq(printed("quebrada"), 1, "caiu no print")

-- jogador fechou a aba: principal ate trocar a opcao, mesmo depois do reload
fresh() enter()
C.SetOn(true)
FCF_Close(tab())
NS.Print("fechada")
eq(printed("fechada"), 1, "principal")
eq(opened, 1, "nao recria")
reload() enter()
NS.Print("ainda fechada")
eq(printed("ainda fechada"), 1, "principal depois do reload")
eq(opened, 1, "nao recria no reload")
C.SetOn(false) C.SetOn(true)
eq(opened, 2, "opcao trocada recria")

-- fechada sem o aviso do FCF_Close: percebe na proxima linha
fresh() enter()
C.SetOn(true)
w = tab()
w.isDocked = nil
NS.Print("sumiu")
eq(printed("sumiu"), 1, "principal")
eq(opened, 1, "nao recria")

-- opcao mudada pela tela
fresh() enter()
NS.Char().estado.useChatTab = true
NS.Emit("OPCAO", "estado", "useChatTab")
eq(opened, 1, "cria na hora")

-- valor secreto nao e guardado
C.Write(T.SECRET)
eq(#NS.Char().abaChat.lines, 0, "segredo fora do historico")

T.done("aba de chat")
