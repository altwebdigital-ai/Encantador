-- Encantador - janelinha de desencantar (NS.UI.QueueWindow).
-- Mostra UM item por vez e e a unica dona do botao seguro EncantadorDEButton
-- (criado por DE/Queue.lua). O que o botao faz, e quando, e tudo da Queue: aqui
-- so se desenha.
--
-- Por ter um botao seguro dentro, a janela e protegida: em combate ela nao
-- abre, nao fecha e nao muda de tamanho. Regras que saem disso:
--   * abrir e fechar so por win:Open() / win:Close();
--   * Layout() (tamanho e lugar do botao) so fora de combate;
--   * o botao seguro e ancorado no corpo da janela, nunca na "pele" (o
--     Kit.Button que ele cobre): assim a pele pode mudar de texto na luta.
-- A altura depende so da letra e do idioma, nunca do item: o botao nao pode
-- andar debaixo do mouse de um item pro outro.
--
-- Quem esconde a janela no combate e a devolve depois e a Queue.
-- Fechar com X, Esc ou tecla chama Queue.Snooze(); Close() puro nao.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local QueueWindow = {}
NS.UI.QueueWindow = QueueWindow

local type, ipairs, tostring, pcall = type, ipairs, tostring, pcall
local floor, max, min, ceil, huge = math.floor, math.max, math.min, math.ceil, math.huge

local W = 470                       -- largura com letra normal
local BUTTON_H = 32
local BINDING = "CLICK EncantadorDEButton:LeftButton"

local Kit
local win, failed
local P = {}                        -- pecas da janela
local esc                           -- Kit.ProxyEscape

local function FontScale()
    local v = NS.DB().ui.fontScale
    if type(v) ~= "number" or v ~= v then return 1 end
    return min(1.6, max(0.7, v))
end

local function Say(text, kind) Kit.Toast(text, kind or "ok") end

-------------------------------------------------------------------------------
-- Texto do botao
-------------------------------------------------------------------------------
local function KeyText()
    if type(GetBindingKey) ~= "function" then return nil end
    local ok, key = pcall(GetBindingKey, BINDING)
    if not ok or type(key) ~= "string" or key == "" then return nil end
    if type(GetBindingText) == "function" then
        local fine, text = pcall(GetBindingText, key)
        if fine and type(text) == "string" and text ~= "" then return text end
    end
    return key
end

local LABEL = { confirmar = "Confirmar?", lancando = "Desencantando...", saque = "Desencantando...", combate = "Em combate" }
local LIVE = { pronta = true, confirmar = true, lancando = true, saque = true }

local function LabelFor(state)
    local text = NS.T(LABEL[state] or "Desencantar")
    local key = (state == "pronta" or state == "confirmar") and KeyText()
    return key and (text .. " (" .. key .. ")") or text
end

-------------------------------------------------------------------------------
-- Medidas (so fora de combate)
-------------------------------------------------------------------------------
-- Maior rotulo possivel: a largura do botao nao muda de um estado pro outro.
local function ButtonWidth()
    local widest = 0
    for _, state in ipairs({ "pronta", "confirmar", "lancando", "combate" }) do
        P.ruler:SetText(LabelFor(state))
        widest = max(widest, Kit.TextWidth(P.ruler))
    end
    return ceil(max(150, widest + 44))
end

local function Layout()
    if not win or NS.InCombat() then return end
    local scale = FontScale()
    local bw = ButtonWidth()
    -- "Nunca" + "Agora nao" + o botao, numa linha so
    local side = P.skip:GetWidth() + P.never:GetWidth() + 6
    win:SetWidth(max(floor(W * max(1, min(1.25, scale))), ceil(bw + side + 16 + 72)))
    P.toggles:SetWidth(max(60, win:GetWidth() - 72 - Kit.TextWidth(P.left) - 10))
    P.toggles:Layout()
    P.acts:SetWidth(side + 2)
    P.acts:Layout()

    local height = floor(BUTTON_H * max(1, min(1.25, scale)))
    P.skin:SetSize(bw, height)
    local secure = NS.Queue.Button(win.body)
    if secure then
        secure:ClearAllPoints()
        secure:SetPoint("BOTTOMRIGHT", win.body, "BOTTOMRIGHT", 0, 0)
        secure:SetSize(bw, height)
        secure:SetFrameLevel((P.skin:GetFrameLevel() or 1) + 3)
        if not P.secure then
            P.secure = secure
            Kit.Tooltip(secure, "Desencantar", function()
                local out = { "Um clique, um item. Item valioso ou épico pede um segundo clique." }
                local key = KeyText()
                out[2] = key and NS.T("Tecla: %s", key) or "Dá para pôr uma tecla em Opções."
                return out
            end)
            secure:HookScript("OnEnter", NS.Wrap(function() P.skin.hot = true P.skin:Skin() end))
            secure:HookScript("OnLeave", NS.Wrap(function() P.skin.hot, P.skin.down = false, false P.skin:Skin() end))
            secure:HookScript("OnMouseDown", NS.Wrap(function() P.skin.down = true P.skin:Skin() end))
            secure:HookScript("OnMouseUp", NS.Wrap(function() P.skin.down = false P.skin:Skin() end))
        end
    end

    -- linhas do item: uma para o nome, uma por informacao, duas para o recado
    local one, small = Kit.TextHeight("Ag", 12, 1000), Kit.TextHeight("Ag", 11, 1000)
    local y = 0
    local function Line(fs, size, gap)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", P.item, "TOPLEFT", 58, -y)
        fs:SetPoint("TOPRIGHT", P.item, "TOPRIGHT", 0, -y)
        y = y + size + gap
    end
    Line(P.name, Kit.TextHeight("Ag", 15, 1000), 3)
    Line(P.info, one, 3)
    Line(P.gives, small, 5)
    Line(P.status, one * 2 + 2, 0)
    P.status:SetHeight(one * 2 + 2)
    P.item:SetHeight(max(50, y))
    P.top:SetHeight(max(24, P.toggles:GetHeight()))
    local body = P.top:GetHeight() + 8 + P.item:GetHeight() + 8 + height
    win:SetHeight(ceil(body + 54 + 32))
end

-------------------------------------------------------------------------------
-- Ajuda
-------------------------------------------------------------------------------
local HELP = {
    "A janela mostra um item por vez: o próximo da fila.",
    "Desencantar destrói a peça e dá materiais. Um clique, um item; nunca sozinho.",
    "Agora não deixa a peça para outra hora. Nunca tira o item da fila para sempre. Botão direito no ícone guarda só aquela peça.",
    "Os valores são estimativas: a média do que costuma sair, pelos preços de agora.",
}

local function ToggleHelp()
    local f = P.help
    if not f then
        f = Kit.Float("QueueHelp", 340, 180, { title = "Como funciona", close = true, point = { "CENTER", 0, 190 }, strata = "DIALOG" })
        P.help = f
        local col = Kit.Stack(f.body, 8)
        for _, text in ipairs(HELP) do
            local line = Kit.Text(f.body, 12, "text"):Wrap()
            col:Add(line, nil, 0, true)
            line:SetText(text)
        end
        col.onHeight = function(h) f:SetHeight(ceil(h) + 46) end
        f:OnShowRefresh(function() col:Layout() end)
    end
    f:Toggle()
end

-------------------------------------------------------------------------------
-- Montagem (uma vez, fora de combate)
-------------------------------------------------------------------------------
local function CloseByHand()
    if NS.Queue.Snooze then NS.Safe(NS.Queue.Snooze) end
    return QueueWindow.Close("jogador")
end

local function Busy() Say("Espere o desencante terminar.", "warn") end

local function BuildItem()
    local item = CreateFrame("Frame", nil, win.body)
    P.item = item
    item:SetPoint("TOPLEFT", P.top, "BOTTOMLEFT", 0, -8)
    item:SetPoint("TOPRIGHT", P.top, "BOTTOMRIGHT", 0, -8)
    P.icon = Kit.ItemIcon(item, 48)
    P.icon:SetPoint("TOPLEFT")
    P.icon:SetScript("OnEnter", NS.Wrap(function(self)
        local now = NS.Queue.Current()
        if not now then return end
        local extras = NS.UI.DE.Notes(now)
        extras[#extras + 1] = NS.T("Botão direito: guardar esta peça.")
        local e = now.entry
        NS.UI.Tooltip.Show(self, { link = e.link, bag = e.bag, slot = e.slot, guid = e.guid }, extras)
    end))
    P.icon.onClick = function(_, button)
        local now = NS.Queue.Current()
        if button ~= "RightButton" or not now then return end
        if NS.Queue.KeepPiece() then
            Say("Peça guardada. Para desfazer: Ignorados.")
        elseif now.entry.guid then
            Busy()
        else
            Say("Este cliente não identifica a peça: use Nunca.", "warn")
        end
    end
    P.name = Kit.Text(item, 15, "gold"):Shrink(0.75)
    P.info = Kit.Text(item, 12, "text"):Shrink(0.75)
    P.gives = Kit.Text(item, 11, "dim"):Fit(300)
    P.status = Kit.Text(item, 12, "dim"):Wrap()
end

local function Build()
    Kit = NS.Kit
    -- HIGH: sempre por cima da casa de leiloes e da janela principal
    win = Kit.Window("QueueWindow", "Desencantar", W, 240, { medal = false, noFooter = true, y = -150, strata = "HIGH" })
    win.close:SetOnClick(CloseByHand)
    P.gear = win:AddHeaderButton("gear", "Opções da fila: o que entra, o que fica protegido.", function()
        local main = NS.UI.Main
        if main and type(main.OpenSetting) == "function" then
            main.OpenSetting("guard")
        else
            Say("As opções ainda não abriram: use /enc.", "warn")
        end
    end)
    P.helpButton = win:AddHeaderButton("help", "Como funciona esta janela.", ToggleHelp)
    P.pause = win:AddHeaderButton("pause", nil, function()
        if NS.Queue.IsPaused() then NS.Queue.Resume() else NS.Queue.Pause() end
    end)
    P.pause:SetTip(function() return NS.Queue.IsPaused() and "Continuar a fila." or "Pausar a fila. Pausada, o botão não faz nada." end)

    P.ruler = Kit.Text(win.body, 12, "text")
    P.ruler:Hide()
    P.top = CreateFrame("Frame", nil, win.body)
    P.top:SetPoint("TOPLEFT")
    P.top:SetPoint("TOPRIGHT")
    P.top:SetHeight(24)
    P.left = Kit.Text(P.top, 12, "gold", "RIGHT")
    P.left:SetPoint("RIGHT")
    P.toggles = Kit.Flow(P.top, 300, 5)
    P.toggles:SetPoint("TOPLEFT")
    P.drawToggles = NS.UI.DE.Toggles(P.toggles, "guard", NS.UI.DE.QUALITIES)

    BuildItem()

    P.skin = Kit.Button(win.body, "Desencantar", 160, BUTTON_H, nil, nil, "primary")
    P.skin:SetPoint("BOTTOMRIGHT")
    P.skin:EnableMouse(false)
    P.acts = Kit.Flow(win.body, 200, 6)
    P.acts:SetPoint("BOTTOMLEFT", 0, 3)
    P.never = P.acts:Add(Kit.Button(P.acts, "Nunca", nil, 26, function()
        local now = NS.Queue.Current()
        if not now then return end
        if NS.Queue.Never() then
            Say(NS.T("%s: nunca desencantar. Para desfazer: Ignorados.", now.info.name))
        else
            Busy()
        end
    end, "Nunca propor este item. Dá para desfazer em Ignorados."))
    P.skip = P.acts:Add(Kit.Button(P.acts, "Agora não", nil, 26, function()
        if NS.Queue.Current() and not NS.Queue.Skip() then Busy() end
    end, "Tira esta peça da fila até você entrar de novo no jogo."))

    P.empty = CreateFrame("Frame", nil, win.body)
    P.empty:SetAllPoints(P.item)
    P.emptyText = Kit.Text(P.empty, 13, "dim", "CENTER"):Wrap()
    P.emptyText:SetPoint("TOPLEFT", 8, -8)
    P.emptyText:SetPoint("TOPRIGHT", -8, -8)
    P.emptyButton = Kit.Button(P.empty, "Procurar barato na AH", nil, 24, function()
        local tab = NS.UI.AHTab
        if tab and type(tab.Open) == "function" then tab.Open() end
    end, "Abre a aba Desencantar da casa de leilões.", "quiet")
    P.emptyButton:SetPoint("BOTTOM", 0, 2)

    win:OnShowRefresh(QueueWindow.Refresh)
    esc = Kit.ProxyEscape("EncantadorQueueEsc", function()
        return win:IsShown() and NS.DB().ui.esc ~= "nada"
    end, CloseByHand)
    win:HookScript("OnShow", NS.Wrap(function() esc:Sync() end))
    win:HookScript("OnHide", NS.Wrap(function()
        esc:Sync()
        if P.help and P.help:IsShown() then P.help:Close() end
    end))
end

-------------------------------------------------------------------------------
-- Desenho
-------------------------------------------------------------------------------
local function InfoText(item)
    local DE = NS.UI.DE
    local parts = { NS.T("nível %d", item.info.ilvl), NS.T("vale %s (est.)", DE.ValueText(item.expected)) }
    local loss = DE.Risk(item)
    if loss then parts[#parts + 1] = NS.T("risco %s", NS.UI.Tooltip.Percent(loss)) end
    if item.bought then parts[#parts + 1] = NS.T("comprado por %s", NS.Money(item.bought)) end
    return table.concat(parts, " · ")
end

local function StatusText(item, state, text)
    if state == "pronta" then
        -- um recado da fila vale mais que o aviso fixo do item
        if text ~= NS.T("pronto para desencantar") then return text, "amber" end
        local notes = NS.UI.DE.Notes(item)
        if #notes > 0 then return notes[1], "amber" end
        return text, "green"
    elseif state == "lancando" or state == "saque" then
        return text, "text"
    end
    return text, state == "bolsa_cheia" and "red" or "amber"
end

function QueueWindow.Refresh()
    if not win then return end
    local Q = NS.Queue
    local item, state, text = Q.Current(), Q.State()
    local n = Q.Count()
    P.left:SetText(NS.T("Faltam: %d", n or 0))
    P.drawToggles()
    Layout()
    P.pause:SetIcon(Q.IsPaused() and "play" or "pause")
    P.pause:SetOn(Q.IsPaused())

    P.item:SetShown(item ~= nil)
    P.empty:SetShown(item == nil)
    P.never:SetEnabled(item ~= nil)
    P.skip:SetEnabled(item ~= nil)
    if item then
        P.icon:SetItem(item.entry.link)
        P.name:SetText(NS.UI.DE.NameOf(item.info, item.entry.link))
        P.info:SetText(InfoText(item))
        P.gives:Fit(max(60, (win.body:GetWidth() or 0) - 58))
        P.gives:SetText(NS.UI.Tooltip.YieldText(item.expected))
        local said, color = StatusText(item, state, text)
        P.status:SetColor(color)
        P.status:SetText(said)
    else
        local plain = state == "vazia" and text == NS.T("nada para desencantar")
        P.emptyText:SetText(plain and "Nada para desencantar nas bolsas." or text)
        P.emptyButton:SetShown(state == "vazia")
    end
    P.skin:SetLabel(LabelFor(state))
    P.skin:SetEnabled(item ~= nil and LIVE[state] == true)
    P.skin:SetOn(state == "confirmar")
end

-------------------------------------------------------------------------------
-- Abrir e fechar
-------------------------------------------------------------------------------
function QueueWindow.IsShown() return win ~= nil and win:IsShown() == true end

-- auto = aberta pela fila, sem o jogador pedir (nao reclama do combate)
function QueueWindow.Open(auto)
    if QueueWindow.IsShown() then return true end
    if failed then
        NS.Print("esta tela deu erro, veja /enc erros")
        return false
    end
    if NS.InCombat() then
        if not auto then NS.Kit.Toast("Em combate não dá para abrir esta janela.", "warn") end
        return false
    end
    if not win then
        local ok = NS.Safe(Build)
        if not ok then
            failed = true
            if win then win:Hide() end
            win = nil
            NS.Print("esta tela deu erro, veja /enc erros")
            return false
        end
        QueueWindow.frame = win
    end
    return win:Open()
end

function QueueWindow.Close()
    if not win then return true end
    return win:Close()
end

function QueueWindow.Toggle()
    if QueueWindow.IsShown() then return CloseByHand() end
    return QueueWindow.Open(false)
end

local function Soon() if win then NS.Kit.Queue(QueueWindow) end end
for _, signal in ipairs({ "FILA", "PRECOS", "APRENDIZADO", "TEMA", "IDIOMA" }) do NS.Listen(signal, Soon) end
NS.Listen("OPCAO", function(_, section, key)
    if section == "guard" or section == "fila" or section == "de" or section == "ui" then Soon() end
    if section == "ui" and key == "esc" and esc then esc:Sync() end
end)
NS.On("UPDATE_BINDINGS", Soon)
NS.On("PLAYER_REGEN_ENABLED", Soon)

NS.Slash("fila", function() QueueWindow.Toggle() end, "abre ou fecha a janela de desencantar")

NS.Locale.Add({
    ["Confirmar?"] = "Confirm?",
    ["Desencantando..."] = "Disenchanting...",
    ["Em combate"] = "In combat",
    ["Um clique, um item. Item valioso ou épico pede um segundo clique."] = "One click, one item. A valuable or epic item asks for a second click.",
    ["Tecla: %s"] = "Key: %s",
    ["Dá para pôr uma tecla em Opções."] = "You can set a key in Options.",
    ["Como funciona"] = "How it works",
    ["A janela mostra um item por vez: o próximo da fila."] = "The window shows one item at a time: the next in the queue.",
    ["Desencantar destrói a peça e dá materiais. Um clique, um item; nunca sozinho."] = "Disenchanting destroys the piece and gives materials. One click, one item; never on its own.",
    ["Agora não deixa a peça para outra hora. Nunca tira o item da fila para sempre. Botão direito no ícone guarda só aquela peça."] = "Not now leaves the piece for later. Never keeps the item out for good. Right-click the icon to keep just that piece.",
    ["Os valores são estimativas: a média do que costuma sair, pelos preços de agora."] = "Values are estimates: the average of what usually comes out, at current prices.",
    ["Botão direito: guardar esta peça."] = "Right-click: keep this piece.",
    ["Opções da fila: o que entra, o que fica protegido."] = "Queue options: what gets in, what stays protected.",
    ["As opções ainda não abriram: use /enc."] = "The options are not open yet: use /enc.",
    ["Como funciona esta janela."] = "How this window works.",
    ["Continuar a fila."] = "Resume the queue.",
    ["Pausar a fila. Pausada, o botão não faz nada."] = "Pause the queue. While paused the button does nothing.",
    ["Abre a aba Desencantar da casa de leilões."] = "Opens the auction house's Disenchant tab.",
    ["Faltam: %d"] = "Left: %d",
    ["abre ou fecha a janela de desencantar"] = "opens or closes the disenchant window",
})
