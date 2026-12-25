-- Encantador - janela principal: moldura, cabecalho (atendimento, convite, ouro,
-- marca, anuncio), abas e troca de pagina. As paginas sao outros arquivos, achados
-- na hora por NS.UI[nome] (contrato em docs/arq/TELAS-CONTRATO.md).
--
-- A janela guarda botoes seguros: em combate o jogo nao deixa abrir, fechar nem
-- mexer nela. Por isso ela fecha antes da luta, nunca entra na lista do Esc do
-- jogo (Kit.ProxyEscape) e a linha do botao de marcar so se arruma fora de combate.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local Main = {}
NS.UI.Main = Main

NS.Defaults("ui", {
    opacity = 1, awayOn = false, away = 0.5, locked = false, esc = "fecha",
    hideCombat = true, moreOptions = {}, tourDone = false,
    page = "pedidos", colLeft = 230, colMid = 330, slotsFolded = false,
    sub = {}, closed = {}, saved = {}, scaleAuto = false,
})
NS.Defaults("minimap", { angle = 215, hide = false })
NS.Defaults("gph", { on = false })
NS.Defaults("news", { auto = true, seen = "", tip = 0, version = true })

-- chave salva, texto da aba, tabela em NS.UI
local PAGES = {
    { key = "pedidos", label = "Pedidos", mod = "Orders", tip = "Clientes, pedidos e materiais" },
    { key = "desencantar", label = "Desencantar", mod = "DE", tip = "Fila de desencantar, histórico e resultados" },
    { key = "encantar", label = "Encantar", mod = "Enchant", tip = "Encantar os seus próprios itens" },
    { key = "compras", label = "Compras", mod = "Shop", tip = "Materiais que faltam comprar" },
    { key = "historico", label = "Histórico", mod = "History", tip = "Pagamentos, clientes e conversas" },
    { key = "mensagens", label = "Mensagens", mod = "Messages", tip = "Textos, anúncio, comandos e palavras" },
    { key = "opcoes", label = "Opções", mod = "Options", tip = "Tudo que dá para ajustar" },
}
Main.PAGES = PAGES
local BY_KEY = {}
for _, p in ipairs(PAGES) do BY_KEY[p.key] = p end

local WIDTH, HEIGHT = 960, 640
local MIN_W, MIN_H, MAX_W, MAX_H = 780, 420, 1600, 1000
local TABS, GAP = 28, 8                 -- faixa das abas e o espaco embaixo dela
local NARROW = 880                      -- abaixo disto ouro e anuncio viram icone
local COLS = { colLeft = 230, colMid = 330 }

local win, tabs, area
local head = {}                         -- pecas do cabecalho
local state = {}                        -- [pagina] = { holder, built }
local current                           -- pagina escolhida
local shownPage                         -- pagina que recebeu Show e ainda nao Hide
local nextShow                          -- { sub, arg } pra quando a janela aparecer
local usable = false                    -- ultimo JANELA avisado
local afterFight = false                -- escondi por causa do combate
local dropped = false                   -- o jogador tirou a escolha do cliente de proposito

local function UI() return NS.DB().ui end

local function Results(ok, ...)
    if ok then return ... end
end
-- NS[mod][fn](...) se existir; erro la dentro nao derruba o cabecalho
local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end

local function PageTable(key)
    local def = BY_KEY[key]
    local m = def and NS.UI[def.mod]
    return type(m) == "table" and m or nil
end
-- funcao opcional da pagina (so depois de montada)
local function PageCall(key, fn, ...)
    local m, s = PageTable(key), state[key]
    if not (m and s and s.built) or type(m[fn]) ~= "function" then return nil end
    return Results(NS.Safe(m[fn], ...))
end

local function Protected(f) return f ~= nil and f:IsProtected() == true end

-------------------------------------------------------------------------------
-- Cabecalho: medidas
-------------------------------------------------------------------------------
local function TextWidth(text)
    head.ruler:SetText(text)
    return ceil(NS.Kit.TextWidth(head.ruler))
end

-- Largura antes do texto: assim a letra nunca encolhe pra caber na largura velha.
local function Dress(b, text, icon)
    b:SetWidth(text == "" and 34 or max(48, TextWidth(text) + 60))
    b:SetIcon(icon)
    b:SetLabel(text)
    if text ~= "" then
        b:SetWidth(b:Needs())
        b:SetLabel(text)
    end
end

local MODE = {
    sempre = "Atendendo sempre", janela = "Atendendo com a janela", desligado = "Atendimento desligado",
}
local function ModeOptions()
    return {
        { value = "sempre", label = MODE.sempre, tip = "Lê o chat o tempo todo, com a janela aberta ou não." },
        { value = "janela", label = MODE.janela, tip = "Só lê o chat com esta janela aberta." },
        { value = "desligado", label = MODE.desligado, tip = "Não lê pedidos, não convida e não responde ninguém." },
    }
end

local function Estado() return NS.Char().estado or {} end
local function Mode()
    local m = Estado().mode
    return MODE[m] and m or "sempre"
end
local WHY = {
    desligado = "Atendimento desligado.",
    instancia = "Parado: você está numa masmorra ou campo de batalha.",
    janela = "Parado: só atende com esta janela aberta.",
}

local function AutoText()
    local e = Estado()
    if not e.autoInvite then return "Convite automático: não" end
    if e.pause or Call("Chat", "Working") == false then return "Convite automático: pausado" end
    return "Convite automático: sim"
end

local function Duration(seconds)
    local m = floor((tonumber(seconds) or 0) / 60)
    if m < 60 then return NS.T("%d min", m) end
    return NS.T("%d h %02d min", floor(m / 60), m % 60)
end
Main.Duration = Duration

local function GoldText()
    local total = tonumber(Call("Ledger", "Total", "sessao")) or 0
    local rate = tonumber((Call("Ledger", "PerHour")))
    if rate then return NS.T("Sessão %s · %s/h", NS.Kit.Money(total), NS.Kit.Money(rate)) end
    return NS.T("Sessão %s", NS.Kit.Money(total))
end

-------------------------------------------------------------------------------
-- Cabecalho: dicas e menus
-------------------------------------------------------------------------------
local function GoldTip()
    local lines = {}
    for _, s in ipairs({ { "sessao", "Nesta sessão" }, { "hoje", "Hoje" }, { "personagem", "Este personagem" }, { "conta", "Conta toda" } }) do
        local v = tonumber(Call("Ledger", "Total", s[1]))
        if v then lines[#lines + 1] = { s[2], NS.Money(v) } end
    end
    local rate, info
    if NS.Ledger and NS.Ledger.PerHour then
        local ok
        ok, rate, info = NS.Safe(NS.Ledger.PerHour)
        if not ok then rate, info = nil, nil end
    end
    if type(info) == "table" then
        lines[#lines + 1] = { "Por hora", rate and (NS.Money(rate) .. " (" .. Duration(info.elapsed) .. ")")
            or info.state == "calculando" and "calculando..." or "começa no primeiro cliente" }
    end
    local rows = Call("Ledger", "List", nil, 1, 10)
    if type(rows) == "table" and #rows > 0 then
        lines[#lines + 1] = " "
        lines[#lines + 1] = "Últimos pagamentos"
        for _, r in ipairs(rows) do
            local v = tonumber(r.signed) or 0
            lines[#lines + 1] = { tostring(r.name or "-"), NS.Money(v ~= 0 and v or tonumber(r.copper) or 0) }
        end
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = "Clique: histórico de pagamentos. Botão direito: menu."
    return lines
end

local function GoldMenu()
    local pinned = NS.DB().gph.on == true
    return {
        { label = "Ouro", title = true },
        { label = "Ver pagamentos", onClick = function() Main.Open("historico", "pagamentos") end },
        { label = "Janelinha de ouro por hora", checked = pinned, onClick = function()
            if NS.UI.GoldHour and NS.UI.GoldHour.Toggle then NS.Safe(NS.UI.GoldHour.Toggle) end
        end },
        { label = "Zerar só o ouro por hora", onClick = function() Call("Ledger", "ResetHour") end },
        { label = "Começar sessão nova", onClick = function()
            NS.Confirm(NS.T("Zerar a sessão de ouro? O histórico de pagamentos fica."), function() Call("Ledger", "ResetSession") end)
        end },
    }
end

local function AdTip()
    local lines = { "Publica no próximo canal marcado que já pode." }
    if NS.Ads and NS.Ads.Text then
        local ok, text, info = NS.Safe(NS.Ads.Text)
        if ok and type(text) == "string" and text ~= "" then
            lines[#lines + 1] = " "
            lines[#lines + 1] = text
            if type(info) == "table" and tonumber(info.length) then
                lines[#lines + 1] = NS.T("%d de 255 caracteres", info.length)
            end
        elseif ok then
            lines[#lines + 1] = "O anúncio está vazio: marque receitas favoritas ou escreva um texto em Mensagens."
        end
    end
    lines[#lines + 1] = "Botão direito: escolher o canal."
    return lines
end

local function Told(ok, why)
    if ok then
        NS.Kit.Toast("Anúncio publicado.", "ok")
    else
        NS.Kit.Toast(NS.T("Não anunciei: %s.", NS.T(tostring(why or "o chat recusou a mensagem"))), "warn")
    end
end
local function AdNext()
    if not (NS.Ads and NS.Ads.Next) then return end
    local fine, ok, _, why = NS.Safe(NS.Ads.Next)
    Told(fine and ok, why)
end
local function AdPost(where)
    if not (NS.Ads and NS.Ads.Post) then return end
    local fine, ok, why = NS.Safe(NS.Ads.Post, where)
    Told(fine and ok, why)
end
local function AdMenu()
    local rows = { { label = "Anunciar em", title = true } }
    for _, c in ipairs(Call("Ads", "Channels") or {}) do
        local label = tostring(c.label)
        local wait = tonumber(c.readyIn) or 0
        if wait > 0 then label = NS.T("%s (anunciou há pouco, espere %d s)", label, wait) end
        rows[#rows + 1] = { label = label, disabled = not c.available, onClick = function() AdPost(c.key) end }
    end
    rows[#rows + 1] = { label = "Guilda", onClick = function() AdPost("guild") end }
    rows[#rows + 1] = { label = "Editar o anúncio", onClick = function() Main.Open("mensagens", "anuncio") end }
    return rows
end

-------------------------------------------------------------------------------
-- Cabecalho: arrumar
-------------------------------------------------------------------------------
-- Linha 1: tudo solto, pode mudar em combate. nivel = quantas pecas viram icone.
local function LayoutTop()
    local row = head.row1
    local width = row:GetWidth() or 0
    if width < 100 then return end
    local e = Estado()
    local auto, gold = AutoText(), GoldText()
    local mode = head.mode
    local modeW = TextWidth(MODE[Mode()]) + 2 * NS.Kit.PlatePad(9999, 24) + 17
    local level = (win:GetWidth() or WIDTH) < NARROW and 1 or 0
    while true do
        Dress(head.gold, level >= 1 and "" or gold, "coin")
        Dress(head.auto, level >= 2 and "" or auto, "group")
        local rest = head.gold:GetWidth() + head.auto:GetWidth() + 16 + 18
        if level >= 2 or rest + modeW <= width then
            mode:SetWidth(max(80, min(modeW, width - rest)))
            break
        end
        level = level + 1
    end
    head.level = level
    local x = 16
    for _, b in ipairs({ mode, head.auto }) do
        b:ClearAllPoints()
        b:SetPoint("LEFT", row, "LEFT", x, 0)
        x = x + b:GetWidth() + 6
    end
end

-- Linha 2: tem botao seguro. So fora de combate.
local waiting = false
local function LayoutBottom()
    if NS.InCombat() then
        if not waiting then
            waiting = true
            NS.AfterCombat(function()
                waiting = false
                LayoutBottom()
            end)
        end
        return
    end
    local row = head.row2
    local width = row:GetWidth() or 0
    if width < 100 then return end
    local narrow = (win:GetWidth() or WIDTH) < NARROW
    local x = 0                                 -- quanto ja foi usado a direita
    local function Put(b, gap)
        b:ClearAllPoints()
        b:SetPoint("RIGHT", row, "RIGHT", -x, 0)
        x = x + b:GetWidth() + gap
    end
    Put(head.lock, 6)
    Dress(head.tour, narrow and "" or "Tour", "play")
    Put(head.tour, 6)
    Put(head.adMenu, 1)
    Dress(head.ad, narrow and "" or "Anunciar", "send")
    Put(head.ad, 6)

    local markState = Call("Mark", "State") or "desligada"
    local icon = tonumber(NS.DB().mark and NS.DB().mark.icon) or 0
    local on = head.markSecure ~= nil and icon >= 1 and icon <= 8
    local clear = on and markState == "ligada" and head.clearSecure ~= nil
    local function Secure(button, skin, show)
        skin:SetShown(show)
        if not button then return end
        if show then
            button:ClearAllPoints()
            button:SetPoint("RIGHT", row, "RIGHT", -x, 0)
            button:SetSize(skin:GetWidth(), skin:GetHeight())
            Put(skin, 6)
        end
        button:SetShown(show)
    end
    Secure(head.clearSecure, head.clear, clear)
    if on then
        Dress(head.mark, narrow and "" or markState == "refazer" and "Refazer marca" or markState == "ligada" and "Marcado" or "Marcar-me", "pin")
        head.mark:SetOn(markState ~= "desligada")
    end
    Secure(head.markSecure, head.mark, on)
    head.sub:Fit(max(40, width - x - 6))
end

local function SkillText()
    if not NS.Prof then return NS.T("sem dados de Encantamento"), "dim" end
    if Call("Prof", "Known") == false then return NS.T("Este personagem não tem Encantamento"), "amber" end
    local learned = tonumber((Call("Prof", "Count"))) or 0
    if learned == 0 then return NS.T("Nenhuma receita lida: abra Encantamento uma vez"), "amber" end
    local ok, level, top = NS.Safe(NS.Prof.Skill)
    if ok and tonumber(level) then
        return NS.T("Encantamento %d/%d · %d receitas", level, tonumber(top) or level, learned), "dim"
    end
    return NS.T("%d receitas", learned), "dim"
end

local function RefreshHeader()
    if not win then return end
    local text, color = SkillText()
    head.sub:SetColor(color)
    head.sub:SetText(text)
    local works = Call("Chat", "Working")
    local e = Estado()
    head.dot:SetFill(Mode() == "desligado" and "grey" or (works == false or e.pause) and "amber" or "green", 1)
    head.mode:Refresh()
    head.auto:SetOn(e.autoInvite == true)
    head.lock:SetOn(UI().locked == true)
    LayoutTop()
    LayoutBottom()
end

local function RefreshBadges()
    if not win then return end
    for _, p in ipairs(PAGES) do
        local m = PageTable(p.key)
        local n
        if m and type(m.Badge) == "function" then n = Results(NS.Safe(m.Badge)) end
        n = tonumber(n)
        n = n and n == n and floor(n) or 0
        tabs:SetBadge(p.key, n > 0 and (n > 99 and "99+" or n) or nil)
    end
end

-- Uma tela pro Kit.Queue: junta os sinais e so desenha com a janela a vista.
local Header = { Refresh = RefreshHeader }
local Badges = { Refresh = RefreshBadges }

local function BuildHeader()
    local Kit = NS.Kit
    local h2 = win.header2
    local row1, row2 = h2.rows[1], h2.rows[2]
    head.row1, head.row2 = row1, row2
    Header.frame, Badges.frame = h2, tabs
    head.ruler = Kit.Text(h2, 12, "text")
    head.ruler:Hide()

    -- bolinha do estado: folha quadrada recortada em circulo
    head.dot = Kit.Fill(row1, "green", 1, "ARTWORK")
    head.dot:SetSize(10, 10)
    head.dot:SetPoint("LEFT", 1, 0)
    if row1.CreateMaskTexture and head.dot.AddMaskTexture then
        local mask = row1:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(head.dot)
        pcall(head.dot.AddMaskTexture, head.dot, mask)
    end
    head.mode = Kit.Dropdown(row1, 180, ModeOptions, Mode, function(v)
        if NS.Chat and NS.Chat.SetMode then
            NS.Safe(NS.Chat.SetMode, v)
        else
            Estado().mode = v
            NS.Emit("TRABALHO")
        end
    end, nil, "normal")
    head.mode:SetTip("Atendimento", function()
        local lines = { "Sempre: lê o chat e avisa os pedidos o tempo todo.", "Com a janela: só enquanto esta janela estiver aberta.",
            "Desligado: não lê, não convida e não responde." }
        local works, why
        if NS.Chat and NS.Chat.Working then
            local ok
            ok, works, why = NS.Safe(NS.Chat.Working)
            if not ok then works = nil end
        end
        lines[#lines + 1] = " "
        lines[#lines + 1] = works == false and (WHY[why] or WHY.desligado) or "Agora: ouvindo o chat."
        return lines
    end)
    -- um botao so para os convites: em pausa, o clique retoma; senao liga e desliga
    head.auto = Kit.Button(row1, "", 80, 24, function()
        if Estado().autoInvite and Estado().pause then
            if NS.Chat and NS.Chat.SetPause then NS.Safe(NS.Chat.SetPause, false) else Estado().pause = false NS.Emit("TRABALHO") end
            return
        end
        local on = not Estado().autoInvite
        if NS.Group and NS.Group.SetAuto then
            NS.Safe(NS.Group.SetAuto, on)
        else
            Estado().autoInvite = on
            NS.Emit("TRABALHO")
        end
    end)
    head.auto:SetTip("Convite automático", function()
        local lines = { "Ligado: quem pede um encantamento que você faz é convidado sozinho.", "Desligado: você convida no clique. Pausar por um tempo: Opções > Geral." }
        if AutoText() == "Convite automático: pausado" then
            lines[2] = Estado().pause and "Pausado agora: os convites estão em pausa." or "Pausado agora: o atendimento está parado."
        end
        return lines
    end)
    head.gold = Kit.Button(row1, "", 80, 24, function(self, mouse)
        if mouse == "RightButton" then
            Kit.Menu(self, GoldMenu)
        else
            Main.Open("historico", "pagamentos")
        end
    end)
    head.gold:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    head.gold:SetPoint("RIGHT", row1, "RIGHT", 0, 0)
    head.gold:SetTip("Ouro dos clientes", GoldTip)

    head.sub = Kit.Text(row2, 12, "dim")
    head.sub:SetPoint("LEFT", 1, 0)
    head.lock = Kit.IconButton(row2, "lock", 22, nil, function()
        UI().locked = not UI().locked
        NS.Emit("OPCAO", "ui", "locked")
    end)
    head.lock:SetTip("Cadeado", function()
        return UI().locked and "Janelas travadas: não andam nem mudam de tamanho. Clique para soltar."
            or "Janelas soltas: arraste pelo título. Clique para travar."
    end)
    head.tour = Kit.Button(row2, "", 60, 24, function() if NS.UI.News and NS.UI.News.Tour then NS.Safe(NS.UI.News.Tour) end end)
    head.tour:SetTip("Tour", "Um passeio curto por tudo que o Encantador faz. Pode pular quando quiser.")
    head.adMenu = Kit.IconButton(row2, "down", 22, "Escolher onde anunciar", function(self) Kit.Menu(self, AdMenu) end)
    head.ad = Kit.Button(row2, "", 80, 24, function(self, mouse)
        if mouse == "RightButton" then Kit.Menu(self, AdMenu) else AdNext() end
    end, nil, "primary")
    head.ad:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    head.ad:SetTip("Anunciar", AdTip)

    -- marcar: o botao seguro e invisivel e fica por cima da placa do Kit, preso na
    -- linha (nunca na placa: ela viraria protegida tambem)
    head.mark = Kit.Button(row2, "", 80, 24)
    head.clear = Kit.IconButton(row2, "close", 22)
    head.markSecure, head.clearSecure = Call("Mark", "Button", row2), Call("Mark", "ClearButton", row2)
    for _, pair in ipairs({
        { head.markSecure or false, head.mark, "Marcar-me", { "Põe o ícone de raide em cima de você (e dos clientes, se ligado).", "O ícone se escolhe em Opções > Convites." } },
        { head.clearSecure or false, head.clear, "Tirar a marca", "Tira os ícones de raide." },
    }) do
        local button, skin = pair[1], pair[2]
        skin:EnableMouse(false)
        skin:Hide()
        if button then
            button:SetFrameLevel((skin:GetFrameLevel() or 1) + 2)
            Kit.Tooltip(button, pair[3], pair[4])
            button:HookScript("OnEnter", NS.Wrap(function() skin.hot = true skin:Skin() end))
            button:HookScript("OnLeave", NS.Wrap(function() skin.hot = false skin:Skin() end))
        end
    end
end

-------------------------------------------------------------------------------
-- Paginas
-------------------------------------------------------------------------------
local ShowPage

local function NewHolder()
    local h = CreateFrame("Frame", nil, area)
    h:SetAllPoints(area)
    h:Hide()
    return h
end

local function EnsurePage(key)
    local s = state[key]
    if s and s.built then return s end
    local m = PageTable(key)
    local ready = m ~= nil and type(m.Build) == "function"
    if s and s.missing and not ready then return s end
    s = s or {}
    state[key] = s
    s.missing = not ready
    if s.holder then s.holder:Hide() end        -- sobra de uma montagem que falhou
    s.holder = NewHolder()
    if ready then
        local ok, frame = NS.Safe(m.Build, s.holder)
        if ok and type(frame) == "table" then
            s.frame, s.built = frame, true
            return s
        end
        -- o que a pagina chegou a desenhar fica escondido no quadro velho
        s.holder:Hide()
        s.holder = NewHolder()
        NS.Kit.Empty(s.holder, "Esta tela deu erro. Os detalhes estão em /enc erros.", "Tentar de novo", function() ShowPage(key) end)
        return s
    end
    if key == "opcoes" then
        NS.Kit.Empty(s.holder, "Esta tela ainda não existe.", "Fechar", function() Main.Close() end)
    else
        NS.Kit.Empty(s.holder, "Esta tela ainda não existe.", "Abrir Opções", function() Main.Open("opcoes") end)
    end
    return s
end

local function HideCurrent()
    if not shownPage then return end
    local key = shownPage
    shownPage = nil
    PageCall(key, "Hide")
end

-- Nada escolhido (e o jogador nao tirou de proposito): o primeiro cliente ativo,
-- senao o primeiro pedido.
local function PickOrder(arg)
    if not NS.Orders then return end
    if type(arg) == "string" then
        Call("Orders", "Select", arg)
        return
    end
    if dropped or Call("Orders", "Selected") then return end
    local list = Call("Orders", "List", "ativo")
    if type(list) ~= "table" or not list[1] then list = Call("Orders", "List", "pedido") end
    if type(list) == "table" and list[1] then Call("Orders", "Select", list[1].key) end
end

local function ShowCurrent(sub, arg)
    if current == "pedidos" then PickOrder(arg) end
    shownPage = current
    PageCall(current, "Show", sub, arg)
    PageCall(current, "Refresh")
    if NS.UI.News and type(NS.UI.News.Card) == "function" then NS.Safe(NS.UI.News.Card, area, current) end
end

-- A janela apareceu, sumiu ou foi minimizada: avisa a pagina e o resto do addon.
local function Sync()
    local on = Main.IsShown()
    if on and shownPage ~= current then
        HideCurrent()
        local n = nextShow or {}
        nextShow = nil
        ShowCurrent(n[1], n[2])
    elseif not on then
        HideCurrent()
    end
    if on ~= usable then
        usable = on
        NS.Emit("JANELA", on)
    end
    if head.escape then head.escape:Sync() end
    if win and head.mini then head.mini:SetIcon(win.minimized and "plus" or "minus") end
end

-- Troca a pagina de cima. false = o combate nao deixa.
local function SetPage(key)
    if key == current and state[key] and state[key].built then return true end
    local old = current and state[current]
    if NS.InCombat() then
        local s = state[key]
        if not (s and s.built) or Protected(s.holder) or (old and Protected(old.holder)) then
            NS.Kit.Toast("Em combate não dá para trocar para esta tela.", "warn")
            if current then tabs:Select(current, true) end
            return false
        end
    end
    HideCurrent()
    NS.Kit.CloseMenus()
    if old and old.holder then old.holder:Hide() end
    local s = EnsurePage(key)
    current = key
    UI().page = key
    s.holder:Show()
    tabs:Select(key, true)
    return true
end

ShowPage = function(key, sub, arg)
    if not SetPage(key) then return false end
    if Main.IsShown() then
        shownPage = nil                         -- de novo na mesma pagina: Show com o pedido novo
        nextShow = { sub, arg }
        Sync()
    end
    return true
end

-------------------------------------------------------------------------------
-- Janela
-------------------------------------------------------------------------------
local function AreaSize()
    local w, h = area and area:GetWidth() or 0, area and area:GetHeight() or 0
    if win and w > 1 and h > 1 then return w, h end
    return WIDTH - 72, HEIGHT - 112 - 32 - TABS - GAP
end

local function Resized()
    if not (win and tabs) then return end
    LayoutTop()
    LayoutBottom()
    local w, h = AreaSize()
    for key, s in pairs(state) do if s.built then PageCall(key, "OnSize", w, h) end end
end

local function Build()
    local Kit = NS.Kit
    win = Kit.Window("Main", "Encantador", WIDTH, HEIGHT, { headerRows = 2, noFooter = true })
    head.mini = win:AddHeaderButton("minus", nil, function() Main.Minimize(not win.minimized) end)
    head.mini:SetTip(function() return win.minimized and "Abrir a janela inteira" or "Deixar só o cabeçalho" end, "")
    win:AddHeaderButton("help", "Como funciona esta tela", function()
        if Main.IsShown() and NS.UI.News and NS.UI.News.Card then NS.Safe(NS.UI.News.Card, area, current, true) end
    end)
    win.close:SetTip("Fechar", "/enc abre de novo.")
    win.close:SetOnClick(function() Main.Close() end)

    local defs = {}
    for i, p in ipairs(PAGES) do defs[i] = { key = p.key, label = p.label, tip = p.tip } end
    tabs = Kit.Tabs(win.body, defs, function(key)
        if key ~= current or not Main.IsShown() then ShowPage(key) end
    end)
    tabs:SetPoint("TOPLEFT")
    tabs:SetPoint("TOPRIGHT")
    area = CreateFrame("Frame", nil, win.body)
    area:SetPoint("TOPLEFT", 0, -(TABS + GAP))
    area:SetPoint("BOTTOMRIGHT")
    area._bounds = true
    BuildHeader()
    -- a largura das linhas pode chegar um quadro depois da montagem
    head.row1:HookScript("OnSizeChanged", NS.Wrap(LayoutTop))
    head.row2:HookScript("OnSizeChanged", NS.Wrap(LayoutBottom))
    win:OnShowRefresh(function()
        RefreshHeader()
        RefreshBadges()
        -- tema, idioma ou letra mudou com a janela aberta
        if shownPage then PageCall(shownPage, "Refresh") end
    end)

    Kit.Resizable(win, "main", MIN_W, MIN_H, MAX_W, MAX_H, Resized)
    Kit.Away(win)
    head.escape = Kit.ProxyEscape("EncantadorEsc", function()
        local how = UI().esc
        if how == "nada" or not win:IsShown() then return false end
        return not (how == "minimiza" and win.minimized)
    end, function()
        if UI().esc == "minimiza" then Main.Minimize(true) else Main.Close() end
    end)
    win:HookScript("OnShow", NS.Wrap(Sync))
    win:HookScript("OnHide", NS.Wrap(Sync))
    NS.Ticker(60, function() if win:IsShown() then RefreshHeader() end end)
end

local function Ensure()
    if win then return true end
    if NS.InCombat() then
        NS.Kit.Toast("Em combate não dá para abrir esta janela.", "warn")
        return false
    end
    local ok = NS.Safe(Build)
    if not (ok and win and tabs and area and head.escape) then
        -- montagem pela metade nao serve: avisa e tenta do zero na proxima
        if win then NS.Safe(win.Hide, win) end
        win, tabs, area = nil, nil, nil
        head, state = {}, {}
        NS.Print("A janela deu erro ao abrir. Veja /enc erros.")
        return false
    end
    if UI().minimized == true then NS.Kit.Minimize(win, true) end
    return true
end

local function ValidPage(key) return BY_KEY[key] and key or nil end

-- Abre na pagina pedida, inteira. sub = sub-aba; arg = o que escolher nela.
function Main.Open(page, sub, arg)
    if page ~= nil and not ValidPage(page) then page = nil end
    if not Ensure() then return false end
    -- fechada em combate: o Kit avisa e recusa, sem mexer na pagina
    if not win:IsShown() and NS.InCombat() and Protected(win) then return win:Open() end
    if win.minimized and not Main.Minimize(false) then return false end
    page = page or ValidPage(UI().page) or "pedidos"
    if win:IsShown() then return ShowPage(page, sub, arg) end
    if not SetPage(page) then return false end
    nextShow = { sub, arg }
    return win:Open()
end

function Main.Close()
    if not win then return true end
    return win:Close()
end

function Main.IsShown()
    return win ~= nil and win:IsShown() and not win.minimized
end

function Main.Minimize(on)
    if not Ensure() then return false end
    if NS.Kit.Minimize(win, on) == false then return false end
    Sync()
    return true
end

function Main.OpenSetting(key) return Main.Open("opcoes", nil, key) end
function Main.Page() return Main.IsShown() and current or nil end
function Main.Window() return win end
function Main.Area() return AreaSize() end

-- /enc, tecla e minimapa. Mesma pagina ja na tela: fecha.
function NS.Toggle(page)
    page = ValidPage(page)
    if Main.IsShown() and (page == nil or page == current) then return Main.Close() end
    if not page and not (win and win:IsShown()) then
        -- volta do jeito que ficou, inteira ou so o cabecalho
        if not Ensure() then return false end
        if not SetPage(ValidPage(UI().page) or "pedidos") then return false end
        return win:Open()
    end
    return Main.Open(page)
end

function Main.Reset()
    NS.Kit.ResetAll()
    for key, v in pairs(COLS) do
        UI()[key] = v
        NS.Emit("OPCAO", "ui", key)
    end
    Sync()
    NS.Kit.Toast("Janelas de volta ao lugar e ao tamanho de fábrica.", "ok")
end

-------------------------------------------------------------------------------
-- Tamanho automatico: a escala do jogo abaixo de 1 e compensada (nunca menos de 1)
-------------------------------------------------------------------------------
local ours = false
local function AutoScale()
    if UI().scaleAuto ~= true then return end
    local game = tonumber(UIParent:GetScale()) or 1
    local want = max(1, min(1.6, game > 0 and 1 / game or 1))
    want = floor(want * 100 + 0.5) / 100
    if want == UI().scale then return end
    ours = true
    NS.Kit.SetScale(want)
    ours = false
end
NS.OnLogin(AutoScale)
NS.On("UI_SCALE_CHANGED", AutoScale)
NS.On("DISPLAY_SIZE_CHANGED", AutoScale)

-------------------------------------------------------------------------------
-- Sinais e eventos
-------------------------------------------------------------------------------
NS.Listen("OPCAO", function(_, section, key)
    if section == "ui" then
        if key == "scaleAuto" then
            AutoScale()
        elseif key == "scale" and not ours and UI().scaleAuto == true then
            -- escolheu um tamanho na mao: o automatico sai do caminho
            UI().scaleAuto = false
            NS.Emit("OPCAO", "ui", "scaleAuto")
        end
        if head.escape then head.escape:Sync() end
    end
    if win and (section == "ui" or section == "mark" or section == "estado") then NS.Kit.Queue(Header) end
end)

for _, signal in ipairs({ "PAGAMENTO", "TRABALHO", "RECEITAS", "PEDIDOS", "FILA", "GRUPO", "PROFISSAO" }) do
    NS.Listen(signal, function() if win then NS.Kit.Queue(Header) end end)
end
for _, signal in ipairs({ "PEDIDOS", "PEDIDO_NOVO", "FILA", "COMPRAS", "BOLSAS" }) do
    NS.Listen(signal, function() if win then NS.Kit.Queue(Badges) end end)
end

-- Tirou a escolha com o cliente ainda na lista: foi de proposito.
local lastSelected
NS.Listen("SELECAO", function(_, key)
    if key ~= nil then
        dropped, lastSelected = false, key
        return
    end
    dropped = lastSelected ~= nil and Call("Orders", "Get", lastSelected) ~= nil
end)

-- Este evento ainda deixa esconder quadro protegido.
NS.On("PLAYER_REGEN_DISABLED", function()
    afterFight = false
    if not (win and win:IsShown()) or UI().hideCombat == false or NS.InCombat() then return end
    afterFight = win:Close() == true
end)
NS.On("PLAYER_REGEN_ENABLED", function()
    if not afterFight then return end
    afterFight = false
    if win and not win:IsShown() then win:Open() end
end)

-------------------------------------------------------------------------------
-- Comandos
-------------------------------------------------------------------------------
NS.Slash("janela", function(arg)
    if strtrim(tostring(arg or "")):lower() == "reset" then
        Main.Reset()
    else
        Main.Open()
    end
end, "abre a janela (reset: volta ao lugar e ao tamanho de fábrica)")

NS.Slash("escala", function(arg)
    arg = strtrim(tostring(arg or "")):lower():gsub("%%", ""):gsub(",", ".")
    if arg == "auto" then
        UI().scaleAuto = true
        NS.Emit("OPCAO", "ui", "scaleAuto")
        NS.Print("Tamanho automático: %d%%.", floor(UI().scale * 100 + 0.5))
        return
    end
    local v = tonumber(arg)
    if not v or v ~= v then
        NS.Print("Use /enc escala 60 a 160, ou /enc escala auto. Agora: %d%%.", floor((tonumber(UI().scale) or 1) * 100 + 0.5))
        return
    end
    if v > 3 then v = v / 100 end
    NS.Kit.SetScale(v)
    NS.Print("Tamanho das janelas: %d%%.", floor(UI().scale * 100 + 0.5))
end, "tamanho das janelas (60 a 160, ou auto)")

NS.Locale.Add({
    ["Tour"] = "Tour",
    ["Um passeio curto por tudo que o Encantador faz. Pode pular quando quiser."] = "A short walk through everything Encantador does. Skip it whenever you like.",
    ["Desligado: você convida no clique. Pausar por um tempo: Opções > Geral."] = "Off: you invite with a click. To pause for a while: Options > General.",
    ["Pedidos"] = "Orders", ["Desencantar"] = "Disenchant", ["Encantar"] = "Enchant", ["Compras"] = "Shopping",
    ["Histórico"] = "History", ["Mensagens"] = "Messages", ["Opções"] = "Options",
    ["Clientes, pedidos e materiais"] = "Customers, orders and materials",
    ["Fila de desencantar, histórico e resultados"] = "Disenchant queue, history and results",
    ["Encantar os seus próprios itens"] = "Enchant your own items",
    ["Materiais que faltam comprar"] = "Materials you still need to buy",
    ["Pagamentos, clientes e conversas"] = "Payments, customers and conversations",
    ["Textos, anúncio, comandos e palavras"] = "Texts, advertisement, commands and words",
    ["Tudo que dá para ajustar"] = "Everything you can adjust",
    ["Atendendo sempre"] = "Serving always", ["Atendendo com a janela"] = "Serving with the window",
    ["Atendimento desligado"] = "Service off",
    ["Lê o chat o tempo todo, com a janela aberta ou não."] = "Reads chat all the time, window open or not.",
    ["Só lê o chat com esta janela aberta."] = "Only reads chat while this window is open.",
    ["Não lê pedidos, não convida e não responde ninguém."] = "Reads no requests, invites nobody, answers nobody.",
    ["Atendimento desligado."] = "Service is off.",
    ["Parado: você está numa masmorra ou campo de batalha."] = "Stopped: you are in a dungeon or battleground.",
    ["Parado: só atende com esta janela aberta."] = "Stopped: it only serves while this window is open.",
    ["Convite automático: não"] = "Auto invite: no", ["Convite automático: pausado"] = "Auto invite: paused", ["Convite automático: sim"] = "Auto invite: yes",
    ["%d min"] = "%d min", ["%d h %02d min"] = "%d h %02d min",
    ["Sessão %s · %s/h"] = "Session %s · %s/h", ["Sessão %s"] = "Session %s",
    ["Nesta sessão"] = "This session", ["Hoje"] = "Today", ["Este personagem"] = "This character", ["Conta toda"] = "Whole account",
    ["Por hora"] = "Per hour", ["calculando..."] = "calculating...", ["começa no primeiro cliente"] = "starts with the first customer",
    ["Últimos pagamentos"] = "Latest payments",
    ["Clique: histórico de pagamentos. Botão direito: menu."] = "Click: payment history. Right-click: menu.",
    ["Ouro"] = "Gold", ["Ver pagamentos"] = "Show payments", ["Janelinha de ouro por hora"] = "Small gold per hour window",
    ["Zerar só o ouro por hora"] = "Reset only gold per hour", ["Começar sessão nova"] = "Start a new session",
    ["Zerar a sessão de ouro? O histórico de pagamentos fica."] = "Reset the gold session? The payment history stays.",
    ["Publica no próximo canal marcado que já pode."] = "Posts in the next ticked channel that is ready.",
    ["%d de 255 caracteres"] = "%d of 255 characters",
    ["O anúncio está vazio: marque receitas favoritas ou escreva um texto em Mensagens."] = "The advertisement is empty: tick favourite recipes or write a text in Messages.",
    ["Botão direito: escolher o canal."] = "Right-click: choose the channel.",
    ["Anúncio publicado."] = "Advertisement posted.", ["Não anunciei: %s."] = "Not advertised: %s.",
    ["Anunciar em"] = "Advertise in", ["%s (anunciou há pouco, espere %d s)"] = "%s (posted recently, wait %d s)",
    ["Guilda"] = "Guild", ["Editar o anúncio"] = "Edit the advertisement",
    ["Retomar convites"] = "Resume invites", ["Pausar convites"] = "Pause invites",
    ["Anunciar"] = "Advertise", ["Refazer marca"] = "Mark again", ["Marcado"] = "Marked", ["Marcar-me"] = "Mark me",
    ["sem dados de Encantamento"] = "no Enchanting data",
    ["Este personagem não tem Encantamento"] = "This character does not have Enchanting",
    ["Nenhuma receita lida: abra Encantamento uma vez"] = "No recipe read yet: open Enchanting once",
    ["Encantamento %d/%d · %d receitas"] = "Enchanting %d/%d · %d recipes", ["%d receitas"] = "%d recipes",
    ["Atendimento"] = "Service",
    ["Sempre: lê o chat e avisa os pedidos o tempo todo."] = "Always: reads chat and alerts requests all the time.",
    ["Com a janela: só enquanto esta janela estiver aberta."] = "With the window: only while this window is open.",
    ["Desligado: não lê, não convida e não responde."] = "Off: does not read, invite or answer.",
    ["Agora: ouvindo o chat."] = "Now: listening to chat.",
    ["Convite automático"] = "Auto invite",
    ["Ligado: quem pede um encantamento que você faz é convidado sozinho."] = "On: whoever asks for an enchant you can do is invited automatically.",
    ["Pausado agora: os convites estão em pausa."] = "Paused now: invites are on hold.",
    ["Pausado agora: o atendimento está parado."] = "Paused now: the service is stopped.",
    ["Nenhum convite sai sozinho enquanto estiver em pausa."] = "No invite goes out by itself while paused.",
    ["Os pedidos continuam entrando na lista."] = "Requests keep coming into the list.",
    ["Ouro dos clientes"] = "Gold from customers",
    ["Cadeado"] = "Lock",
    ["Janelas travadas: não andam nem mudam de tamanho. Clique para soltar."] = "Windows locked: they do not move or resize. Click to unlock.",
    ["Janelas soltas: arraste pelo título. Clique para travar."] = "Windows unlocked: drag the title. Click to lock.",
    ["Escolher onde anunciar"] = "Choose where to advertise",
    ["Põe o ícone de raide em cima de você (e dos clientes, se ligado)."] = "Puts the raid icon over you (and your customers, if enabled).",
    ["O ícone se escolhe em Opções > Convites."] = "Choose the icon in Options > Invites.",
    ["Tirar a marca"] = "Remove the mark", ["Tira os ícones de raide."] = "Removes the raid icons.",
    ["Esta tela deu erro. Os detalhes estão em /enc erros."] = "This page failed. The details are in /enc erros.",
    ["Tentar de novo"] = "Try again", ["Esta tela ainda não existe."] = "This page does not exist yet.",
    ["Abrir Opções"] = "Open Options",
    ["Em combate não dá para trocar para esta tela."] = "You can't switch to this page in combat.",
    ["Abrir a janela inteira"] = "Open the whole window", ["Deixar só o cabeçalho"] = "Keep only the header",
    ["Como funciona esta tela"] = "How this page works", ["/enc abre de novo."] = "/enc opens it again.",
    ["A janela deu erro ao abrir. Veja /enc erros."] = "The window failed to open. See /enc erros.",
    ["Janelas de volta ao lugar e ao tamanho de fábrica."] = "Windows are back to their original place and size.",
    ["abre a janela (reset: volta ao lugar e ao tamanho de fábrica)"] = "opens the window (reset: original place and size)",
    ["Tamanho automático: %d%%."] = "Automatic size: %d%%.",
    ["Use /enc escala 60 a 160, ou /enc escala auto. Agora: %d%%."] = "Use /enc escala 60 to 160, or /enc escala auto. Now: %d%%.",
    ["Tamanho das janelas: %d%%."] = "Window size: %d%%.",
    ["tamanho das janelas (60 a 160, ou auto)"] = "window size (60 to 160, or auto)",
})
