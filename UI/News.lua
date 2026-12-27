-- Encantador - novidades: lista de versoes, dica do dia, cartao de primeira vez
-- de cada pagina e aviso de versao nova entre jogadores (guilda, grupo e raide).
--
-- News.LIST (mais nova primeiro), escrita junto com o CHANGELOG.md:
--   { v = "0.1.0", date = "25/12/2026", items = { { kind = "novo"|"melhor"|"corrigido",
--     text = "...", setting = "secao.opcao" ou nil } } }
-- setting = opcao que o link "Mostrar em Opcoes" abre.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, ipairs, tostring, tonumber, pcall = type, ipairs, tostring, tonumber, pcall
local floor, max, min, random = math.floor, math.max, math.min, math.random

local News = {}
NS.UI.News = News

News.LIST = {
    { v = "0.1.8", date = "27/12/2026", items = {
        { kind = "melhor", text = "Reencantar a mesma peça para subir perícia pede menos cliques." },
        { kind = "melhor", text = "Página Encantar e janela de Encantamento do jogo ficam sempre com a mesma receita." },
    } },
    { v = "0.1.7", date = "27/12/2026", items = {
        { kind = "novo", text = "Pediram um encantamento no chat? O aviso diz se você tem a receita ou não.", setting = "svc.alert" },
        { kind = "novo", text = "/enc chat confere se os sussurros e a guilda estão aparecendo no seu chat." },
    } },
    { v = "0.1.6", date = "27/12/2026", items = {
        { kind = "corrigido", text = "As mensagens automáticas dão a vez às suas e não travam mais sussurro nem guilda." },
    } },
    { v = "0.1.5", date = "25/12/2026", items = {
        { kind = "melhor", text = "Troca num lugar só: o destaque do meio cuida de tudo e a barra ao lado não repete." },
        { kind = "novo", text = "O encantamento que você escolher na lista vai direto para o destaque do meio." },
    } },
    { v = "0.1.4", date = "25/12/2026", items = {
        { kind = "melhor", text = "Botões alinhados e uma lista para escolher o encantamento em Mensagens > Comandos." },
        { kind = "corrigido", text = "O botão Mais opções abre, e os preços digitados têm um x para apagar." },
    } },
    { v = "0.1.3", date = "25/12/2026", items = {
        { kind = "novo", text = "Tour: um passeio curto por tudo que o Encantador faz. O botão Tour, no alto da janela, mostra de novo." },
        { kind = "melhor", text = "Um botão só para os convites no alto da janela." },
    } },
    { v = "0.1.2", date = "25/12/2026", items = {
        { kind = "novo", text = "Confirmar sozinho: o Encantador responde por você quando o jogo pergunta se pode substituir o encantamento.", setting = "nod.on" },
        { kind = "novo", text = "Destaque da troca: o item do cliente aparece no meio da tela com o encantamento pedido. Um clique encanta.", setting = "trade.spot" },
        { kind = "novo", text = "Ícone próprio do Encantador." },
    } },
    { v = "0.1.1", date = "25/12/2026", items = {
        { kind = "novo", text = "Tooltip em qualquer item: preço na casa de leilões, da pilha inteira e do vendedor.", setting = "de.tip" },
        { kind = "novo", text = "Faixa embaixo da janela de Encantamento, com custo, o seu preço e atalhos.", setting = "apply.profBar" },
        { kind = "melhor", text = "Botões padronizados e opções mais simples: o ajuste fino fica em Mais opções." },
    } },
    { v = "0.1.0", date = "25/12/2026", items = {
        { kind = "novo", text = "Um add-on só para encantar e desencantar, no lugar de Enchanting4Ever, ProEnchanters e DisenchanterPlus. Tudo numa janela: /enc." },
        { kind = "novo", text = "Pedidos do chat viram uma lista com o encantamento, os materiais e o convite.", setting = "svc.strict" },
        { kind = "novo", text = "Fila de desencantar com um clique por item. Conjuntos, peças melhores que as suas e itens que valem mais na casa de leilões ficam de fora.", setting = "guard.sets" },
        { kind = "novo", text = "Aba Desencantar na casa de leilões: acha armas e armaduras baratas que rendem mais em material do que custam.", setting = "ah.minProfit" },
        { kind = "novo", text = "A conta do desencante aprende com os seus resultados e corrige a tabela aos poucos.", setting = "learn.on" },
        { kind = "novo", text = "Preços com fonte e idade: o seu, a sua leitura da casa de leilões, Mercador e Auctionator.", setting = "prices.useMercador" },
        { kind = "novo", text = "Barra na janela de troca, pagamentos, ouro por hora e mensagem de obrigado.", setting = "trade.bar" },
        { kind = "novo", text = "Dois temas, letra e tamanho ajustáveis, português e inglês.", setting = "ui.theme" },
    } },
}

News.TIPS = {
    "Ctrl + roda do mouse no título muda o tamanho da janela. Shift + roda muda a letra.",
    "Em Opções, a busca acha qualquer ajuste: digite duas letras e aperte Enter.",
    "Marque receitas favoritas: elas vêm primeiro na lista e entram no anúncio sozinhas.",
    "Botão do meio no minimapa abre a janelinha de desencantar.",
    "Um item que você nunca quer desencantar: use Nunca. Só para esta peça: use Guardar.",
    "Preço digitado por você vale mais que qualquer outra fonte. Fica em Opções > Preços.",
    "O botão Pausar convites para os convites sem esconder os pedidos.",
    "Teste uma frase do chat em Mensagens > Testar e veja o que o add-on entende.",
    "Dá para pôr tecla em quase tudo: desencantar, pular, anunciar. Veja Opções > Teclas.",
    "O botão de ouro no cabeçalho mostra os últimos pagamentos ao passar o mouse.",
}

-- cartao de primeira vez; a pagina pode trazer o dela em Page.Card()
local CARDS = {
    pedidos = { title = "Como funcionam os Pedidos", lines = {
        "Quem pede encantamento no chat aparece à esquerda.",
        "Clique no cliente para ver o pedido, os materiais e as mensagens.",
        "À direita, clique numa receita para pôr no pedido dele." } },
    desencantar = { title = "Como funciona o Desencantar", lines = {
        "A fila mostra o que vale a pena desencantar nas suas bolsas.",
        "Cada clique no botão desencanta um item, nunca mais de um.",
        "O que ficou de fora aparece com o motivo." } },
    encantar = { title = "Como funciona o Encantar", lines = {
        "Escolha a receita e depois o item, seu ou das bolsas.",
        "O botão encanta um item por clique e avisa antes de substituir.",
        "Não precisa da janela de Encantamento do jogo." } },
    compras = { title = "Como funcionam as Compras", lines = {
        "Junte as receitas que vai fazer: a conta dos materiais sai sozinha.",
        "O que já está nas bolsas é descontado.",
        "Na casa de leilões, um clique procura tudo que falta." } },
    historico = { title = "Como funciona o Histórico", lines = {
        "Pagamentos, clientes, pedidos e conversas ficam guardados aqui.",
        "Dá para corrigir um valor ou descontar o material que era seu.",
        "Um pedido fechado pode ser reaberto." } },
    mensagens = { title = "Como funcionam as Mensagens", lines = {
        "Aqui ficam os textos que o add-on manda. Texto vazio não é enviado.",
        "Palavras diz o que conta como pedido e o que é ignorado.",
        "Testar mostra como uma frase é lida, sem mandar nada." } },
    opcoes = { title = "Como funcionam as Opções", lines = {
        "Escolha o assunto à esquerda ou digite na busca.",
        "Passe o mouse numa opção para ver o que ela muda.",
        "Tudo vale na hora, sem botão de salvar." } },
}

local KIND = { novo = { "Novo", "green" }, melhor = { "Melhor", "blue" }, corrigido = { "Corrigido", "amber" } }
local RECENT = 5                        -- versoes antes de "mais antigas"

local function Opt() return NS.DB().news end
local function Table(v) return type(v) == "table" and v or {} end

local function InInstance()
    if type(IsInInstance) ~= "function" then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and not NS.IsSecret(inside) and (inside == true or inside == 1)
end

-------------------------------------------------------------------------------
-- Dica do dia: nunca a mesma duas vezes seguidas
-------------------------------------------------------------------------------
function News.Tip()
    local n = #News.TIPS
    if n == 0 then return "" end
    local last = tonumber(Opt().tip) or 0
    local i = random(1, n)
    if i == last then i = i % n + 1 end
    Opt().tip = i
    return News.TIPS[i]
end

-------------------------------------------------------------------------------
-- Janela
-------------------------------------------------------------------------------
local win, scroll, stack, tipText
local blocks = {}                       -- uma por versao: { title, items = { linha } }
local showAll = false

local function NewItem(parent, item)
    local Kit = NS.Kit
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(100, 20)
    local kind = KIND[item.kind] or KIND.novo
    f.tag = Kit.Tag(f)
    f.tag:Set(kind[1], kind[2])
    f.tag:SetPoint("TOPLEFT", 0, 0)
    f.text = Kit.Text(f, 12, "text"):Wrap(100)
    f.text:SetText(item.text)
    if type(item.setting) == "string" then
        f.link = Kit.Link(f, "Mostrar em Opções", function()
            local main = NS.UI.Main
            if main and main.OpenSetting and NS.Safe(main.OpenSetting, item.setting) then win:Close() end
        end)
    end
    function f:Fit(width, left)
        -- etiqueta e link do Kit tem altura fixa: acompanham a letra aqui
        local line = floor(16 * NS.Kit.FontScale()) + 4
        self.tag:SetHeight(max(17, line - 2))
        self.text:ClearAllPoints()
        self.text:SetPoint("TOPLEFT", left, -2)
        self.text:Wrap(max(60, width - left))
        local h = max(line, floor((self.text:GetStringHeight() or 14) + 0.99) + 4)
        if self.link then
            self.link:SetHeight(max(18, line))
            self.link:ClearAllPoints()
            self.link:SetPoint("TOPLEFT", left, -h)
            h = h + max(18, line) + 2
        end
        self:SetHeight(h)
    end
    return f
end

local function Older() return #News.LIST - RECENT end

local function Layout()
    local width = scroll.content:GetWidth() or 0
    if width < 60 then return end
    local left = 0
    for _, b in ipairs(blocks) do
        for _, f in ipairs(b.items) do left = max(left, (f.tag:GetWidth() or 0) + 8) end
    end
    for i, b in ipairs(blocks) do
        local on = showAll or i <= RECENT
        b.title:SetShown(on)
        for _, f in ipairs(b.items) do
            f:SetShown(on)
            f:Fit(width - 4, left)
        end
    end
    win.older:SetShown(not showAll and Older() > 0)
    stack:Layout()
end

local function Build()
    local Kit = NS.Kit
    win = Kit.Window("News", "Novidades", 580, 520, { escClose = true, strata = "HIGH", noFooter = true, medal = false })
    local card = Kit.Section(win.body, "Dica", nil, nil)
    card:SetPoint("BOTTOMLEFT")
    card:SetPoint("BOTTOMRIGHT")
    win.tipCard = card
    tipText = Kit.Text(card.body, 12, "text"):Wrap(300)
    tipText:SetPoint("TOPLEFT")
    win.another = Kit.Button(card.body, "Outra dica", nil, 22, function()
        tipText:SetText(News.Tip())
        win:Refresh()
    end)
    scroll = Kit.Scroll(win.body, 500, 300)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT", card, "TOPRIGHT", 0, 10)
    stack = Kit.Stack(scroll.content, 8)
    stack.onHeight = function(h) scroll:SetContentHeight(h) end
    for i, ver in ipairs(News.LIST) do
        local b = { items = {} }
        blocks[i] = b
        b.title = Kit.Text(scroll.content, 15, "gold")
        b.title:SetText(NS.T("Versão %s", tostring(ver.v or "?")) .. (ver.date and "  ·  " .. tostring(ver.date) or ""))
        stack:Add(b.title, 16)
        for _, item in ipairs(Table(ver.items)) do
            b.items[#b.items + 1] = stack:Add(NewItem(scroll.content, item), 8, 0, true)
        end
    end
    win.older = Kit.Button(scroll.content, "Versões mais antigas", nil, 24, function()
        showAll = true
        Layout()
    end)
    stack:Add(win.older, 14)
    win:OnShowRefresh(function()
        for i, ver in ipairs(News.LIST) do
            if blocks[i] then
                blocks[i].title:SetText(NS.T("Versão %s", tostring(ver.v or "?")) .. (ver.date and "  ·  " .. tostring(ver.date) or ""))
            end
        end
        -- o cartao da dica acompanha o texto e a letra
        local width = max(120, (win:GetWidth() or 580) - 72 - 20)
        tipText:Wrap(width)
        local h = floor((tipText:GetStringHeight() or 14) + 0.99)
        win.another:ClearAllPoints()
        win.another:SetPoint("TOPLEFT", 0, -(h + 6))
        card:SetHeight(33 + h + 6 + 22 + 9)
        Layout()
    end)
    scroll.content:HookScript("OnSizeChanged", NS.Wrap(Layout))
end

function News.Open()
    if not win and not NS.Safe(Build) then
        win, scroll, stack, blocks = nil, nil, nil, {}
        return false
    end
    showAll = false
    tipText:SetText(News.Tip())
    Opt().seen = NS.VERSION
    if win:IsShown() then win:Refresh() else win:Open() end
    scroll:ScrollTo(0)
    return true
end
function News.Close() return win == nil or win:Close() end
function News.IsShown() return win ~= nil and win:IsShown() end
function News.Window() return win end

-- Depois de atualizar, uma vez. Instalacao nova nao ve nada.
local tried = false
local function AutoOpen()
    if tried then return end
    local seen = Opt().seen
    if seen == NS.VERSION then
        tried = true
        return
    end
    if seen == "" or not Opt().auto then
        Opt().seen, tried = NS.VERSION, true
        return
    end
    if NS.InCombat() or InInstance() then return end        -- fica pra proxima chance
    tried = true
    News.Open()
end

-------------------------------------------------------------------------------
-- Cartao de primeira vez, por cima da pagina
-------------------------------------------------------------------------------
local cover, cardPage
local tour, lastParent, offered          -- passo do tour (nil = fora dele)

-- Tour: uma volta curta por tudo, com o mesmo cartao. Cada passo abre a tela dele.
local TOUR = {
    -- o primeiro nao tem tela: aparece por cima de onde a janela abriu
    { title = "Bem-vindo ao Encantador", lines = {
        "Pedidos, encantar, desencantar e compras numa janela só.",
        "Este tour mostra tudo em um minuto. Pode pular: o botão Tour, no alto da janela, mostra de novo." } },
    { page = "pedidos", title = "Pedidos", lines = {
        "Quem pede encantamento no chat aparece à esquerda, com um aviso na tela.",
        "Clique no cliente para ver o pedido e os materiais. O + de uma receita põe no pedido dele." } },
    { page = "pedidos", title = "Na troca", lines = {
        "Quando o cliente põe o item na troca, um quadro aceso aparece no meio da tela: um clique encanta.",
        "Se o jogo perguntar se pode substituir o encantamento, eu confirmo por você. Shift não confirma." } },
    { page = "desencantar", sub = "fila", title = "Desencantar", lines = {
        "A fila junta o que vale a pena desencantar nas suas bolsas. Um clique, um item.",
        "Peça boa, de conjunto ou que vale mais vendida fica de fora, com o motivo." } },
    { page = "compras", sub = "desencantar", title = "Casa de leilões", lines = {
        "Na casa de leilões, a aba Desencantar acha itens baratos que rendem mais em material do que custam.",
        "A compra é sempre em dois cliques seus: Conferir e Comprar." } },
    { page = "encantar", sub = "itens", title = "Encantar", lines = {
        "Escolha o encantamento, depois o item, e clique em Encantar.",
        "Converter essências e Ofício ficam nas abas ao lado." } },
    { page = "compras", sub = "materiais", title = "Compras", lines = {
        "O + Lista de um encantamento soma os materiais e desconta o que já está nas bolsas.",
        "Com a casa de leilões aberta, um clique procura tudo que falta." } },
    { page = "mensagens", sub = "comandos", title = "Comandos e mensagens", lines = {
        "Quem sussurrar !fiery recebe os materiais, um por linha, e o seu preço. Ponha o preço de cada um aqui.",
        "Em Textos você muda tudo que vai para os clientes." } },
    { page = "historico", sub = "pagamentos", title = "Histórico", lines = {
        "As gorjetas das trocas entram sozinhas, com o ouro por hora.",
        "Clique num cliente ou num pedido para ver a história dele." } },
    { page = "opcoes", title = "Opções", lines = {
        "O essencial fica à vista; o ajuste fino está em Mais opções. A busca acha qualquer opção.",
        "Pronto! O ? mostra a dica de cada tela, e o botão Tour refaz este passeio." } },
}
News.TOUR = TOUR

local function OldData()
    local import = NS.Import
    if type(import) ~= "table" or type(import.Available) ~= "function" then return false end
    local ok, list = NS.Safe(import.Available)
    for _, row in ipairs(ok and Table(list) or {}) do
        if type(row) == "table" and not row.done then return true end
    end
    return false
end

local function CardOf(page)
    local main = NS.UI.Main
    for _, p in ipairs(main and main.PAGES or {}) do
        local m = p.key == page and NS.UI[p.mod]
        if type(m) == "table" and type(m.Card) == "function" then
            local ok, card = NS.Safe(m.Card)
            if ok and type(card) == "table" and type(card.lines) == "table" then return card end
        end
    end
    return CARDS[page]
end

-- finished = foi ate o fim (as dicas de tela nao precisam mais aparecer)
local function EndTour(finished)
    if not tour then return end
    tour = nil
    local ui = NS.DB().ui
    ui.tourDone = true
    if finished then
        local main = NS.UI.Main
        for _, p in ipairs(main and main.PAGES or {}) do ui.closed[p.key] = true end
    end
    cardPage = nil
    if cover then cover:Hide() end
end

local function Dismiss()
    if tour then return EndTour(false) end
    if cardPage then NS.DB().ui.closed[cardPage] = true end
    cardPage = nil
    if cover then cover:Hide() end
end

local function LayoutCard()
    if not (cover and (cardPage or tour)) then return end
    local card = cover.card
    local w = max(260, min(560, (cover:GetWidth() or 0) - 24))
    card:SetWidth(w)
    local inner = w - 28
    card.title:Wrap(tour and inner - 64 or inner)
    for _, l in ipairs(card.lines) do l:Wrap(inner - 18) end
    card.buttons:SetWidth(inner)
    card.buttons:Layout()
    local y = floor((card.title:GetStringHeight() or 16) + 0.99) + 8
    for i, l in ipairs(card.lines) do
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 18, -y)
        card.bullets[i]:ClearAllPoints()
        card.bullets[i]:SetPoint("TOPLEFT", 2, -(y + 5))
        if l:IsShown() then y = y + floor((l:GetStringHeight() or 14) + 0.99) + 6 end
    end
    card.buttons:ClearAllPoints()
    card.buttons:SetPoint("TOPLEFT", 0, -(y + 6))
    card:SetHeight(y + 6 + (card.buttons:GetHeight() or 26) + 26)
end

local function BuildCard(parent)
    local Kit = NS.Kit
    cover = CreateFrame("Frame", nil, parent)
    cover:Hide()
    cover:SetAllPoints(parent)
    cover:SetFrameLevel((parent:GetFrameLevel() or 1) + 60)
    cover:EnableMouse(true)
    cover:EnableMouseWheel(true)
    cover:SetScript("OnMouseWheel", function() end)     -- a pagina embaixo nao rola
    Kit.Fill(cover, "black", 0.35):SetAllPoints()
    -- frente: um cartao de pagina, centralizado
    local card = Kit.Panel(cover, 500, 200, { small = true })
    card:SetPoint("CENTER")
    card.body:ClearAllPoints()
    card.body:SetPoint("TOPLEFT", 14, -13)
    card.body:SetPoint("BOTTOMRIGHT", -14, 13)
    cover.card = card
    card.title = Kit.Text(card.body, 15, "gold"):Wrap(400)
    card.title:SetPoint("TOPLEFT")
    card.lines, card.bullets = {}, {}
    for i = 1, 4 do
        card.lines[i] = Kit.Text(card.body, 12, "text"):Wrap(400)
        local dot = Kit.Fill(card.body, "gold", 0.9, "ARTWORK")
        dot:SetSize(5, 5)
        card.bullets[i] = dot
    end
    card.step = Kit.Text(card.body, 11, "dim", "RIGHT")
    card.step:SetPoint("TOPRIGHT")
    card.buttons = Kit.Flow(card.body, 400, 8)
    card.next = card.buttons:Add(Kit.Button(card.buttons, "Próximo", nil, 26, function() News.TourGo(1) end, nil, "primary"))
    card.back = card.buttons:Add(Kit.Button(card.buttons, "Voltar", nil, 26, function() News.TourGo(-1) end))
    card.skip = card.buttons:Add(Kit.Button(card.buttons, "Pular o tour", nil, 26, function() EndTour(false) end, "O botão Tour, no alto da janela, mostra de novo."))
    card.ok = card.buttons:Add(Kit.Button(card.buttons, "Entendi", nil, 26, Dismiss, "O ? no alto da janela mostra de novo.", "primary"))
    card.import = card.buttons:Add(Kit.Button(card.buttons, "Trazer meus dados", nil, 26, function()
        Dismiss()
        if NS.UI.Main and NS.UI.Main.OpenSetting then NS.UI.Main.OpenSetting("dados") end
    end, "Achei dados dos add-ons antigos: favoritas, pagamentos, listas."))
    card:OnShowRefresh(LayoutCard)
    cover:HookScript("OnSizeChanged", NS.Wrap(LayoutCard))
end

local function Fill(title, lines)
    local c = cover.card
    c.title:SetText(tostring(title or ""))
    for i, l in ipairs(c.lines) do
        local t = lines[i]
        l:SetText(type(t) == "string" and t or "")
        l:SetShown(type(t) == "string")
        c.bullets[i]:SetShown(type(t) == "string")
    end
    local on = tour ~= nil
    c.step:SetShown(on)
    c.next:SetShown(on)
    c.back:SetShown(on and tour > 1)
    c.skip:SetShown(on and tour < #TOUR)
    c.ok:SetShown(not on)
    c.import:SetShown(not on and OldData())
    if on then
        c.step:SetText(NS.T("%d de %d", tour, #TOUR))
        c.next:SetLabel(tour < #TOUR and "Próximo" or "Concluir")
    end
    cover:Show()
    LayoutCard()
end

local function ShowStep(parent)
    local step = TOUR[tour]
    if not cover or cover:GetParent() ~= parent then BuildCard(parent) end
    cardPage = nil
    if step.page then NS.DB().ui.closed[step.page] = true end      -- a dica desta tela ja foi dada aqui
    Fill(step.title, step.lines)
    return true
end

-- Abre a tela do passo; a propria tela chama News.Card, que desenha o cartao.
local function GoStep()
    local step, main = tour and TOUR[tour], NS.UI.Main
    if not step or not main then return false end
    if step.page then NS.Safe(main.Open, step.page, step.sub) end
    if tour and lastParent then ShowStep(lastParent) end        -- mesma tela, passo novo: a tela nao chama de novo
    return tour ~= nil
end

-- delta 1 = proximo (no ultimo, conclui), -1 = voltar
function News.TourGo(delta)
    if not tour then return false end
    local to = tour + (delta or 1)
    if to > #TOUR then
        EndTour(true)
        return false
    end
    tour = to < 1 and 1 or to
    return GoStep()
end

-- O botao Tour: do comeco, quando quiser.
function News.Tour()
    tour = 1
    return GoStep()
end
function News.TourStep() return tour end

-- Chamado por Main ao mostrar uma pagina. force = o jogador clicou no "?".
-- Devolve true se o cartao ficou na tela.
function News.Card(parent, page, force)
    if type(page) ~= "string" then return false end
    lastParent = parent
    if force then
        tour = nil                              -- o ? e a dica desta tela, nao o tour
    elseif tour then
        if TOUR[tour].page == nil or TOUR[tour].page == page then return ShowStep(parent) end
        EndTour(false)                          -- o jogador foi para outra tela: o tour sai do caminho
    elseif not offered and NS.DB().ui.tourDone ~= true then
        offered = true                          -- primeira vez: o tour se oferece uma vez
        tour = 1
        return ShowStep(parent)
    end
    local card = CardOf(page)
    if not card or (not force and NS.DB().ui.closed[page] == true) then
        cardPage = nil
        if cover then cover:Hide() end
        return false
    end
    if not cover or cover:GetParent() ~= parent then BuildCard(parent) end
    cardPage = page
    Fill(card.title, card.lines)
    return true
end
-- idioma ou letra mudou com o cartao na tela: o texto muda de altura
local function Relay()
    if not (cover and cover:IsShown()) then return end
    if tour and lastParent then ShowStep(lastParent) else LayoutCard() end
end
NS.Listen("IDIOMA", function() Relay() NS.After(0, Relay) end)
NS.Listen("OPCAO", function(_, section) if section == "ui" then Relay() NS.After(0, Relay) end end)

function News.CardShown() return cover ~= nil and cover:IsShown() and cardPage or nil end
News.DismissCard = Dismiss

-------------------------------------------------------------------------------
-- Aviso de versao: mensagem invisivel de addon, so em guilda, grupo e raide
-------------------------------------------------------------------------------
local PREFIX = "EncVer"
local ANSWER_GAP = 10
local told, lastAnswer, answering = false, -ANSWER_GAP, {}

local function Parse(v)
    if NS.IsSecret(v) or type(v) ~= "string" or #v > 20 then return nil end
    local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
    if not a or #a > 4 or #b > 4 or #c > 4 then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) }
end

-- -1, 0 ou 1; nil se uma das duas nao e versao
function News.Compare(a, b)
    a, b = Parse(a), Parse(b)
    if not a or not b then return nil end
    for i = 1, 3 do
        if a[i] ~= b[i] then return a[i] < b[i] and -1 or 1 end
    end
    return 0
end

local function Is(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    return ok and not NS.IsSecret(v) and v == true or false
end

-- grupo de verdade: o montado pelo jogo pra masmorra usa outro canal
local function GroupChannel()
    local home = LE_PARTY_CATEGORY_HOME
    if Is(IsInRaid, home) then return "RAID" end
    if Is(IsInGroup, home) then return "PARTY" end
    return nil
end

local ALLOWED = { GUILD = true, PARTY = true, RAID = true }
local function Send(kind, channel)
    if Opt().version ~= true or not ALLOWED[channel or ""] then return end
    local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage
    if type(fn) == "function" then pcall(fn, PREFIX, kind .. ":" .. NS.VERSION, channel) end
end

local function Reachable(channel)
    if channel == "GUILD" then return Is(IsInGuild) end
    return GroupChannel() == channel
end

local function OnMessage(_, prefix, text, channel, sender)
    if NS.IsSecret(prefix) or prefix ~= PREFIX or Opt().version ~= true then return end
    if NS.IsSecret(text) or NS.IsSecret(channel) or type(text) ~= "string" or not ALLOWED[channel or ""] then return end
    if not NS.IsSecret(sender) and NS.SameName(sender, NS.Player()) then return end
    local kind, version = text:match("^([HV]):(.+)$")
    local order = kind and News.Compare(version, NS.VERSION)
    if not order then return end
    if order > 0 and not told then
        told = true
        NS.Print("Saiu uma versão nova do Encantador: %s (a sua é %s).", version, NS.VERSION)
    end
    if kind == "V" or order >= 0 then
        -- alguem ja respondeu por aqui (ou quem perguntou esta em dia)
        if kind == "V" and order >= 0 then answering[channel] = nil end
        return
    end
    -- quem disse ola esta atrasado: respondo, sem todo mundo falar junto
    if answering[channel] or NS.Clock() - lastAnswer < ANSWER_GAP then return end
    local mine = {}
    answering[channel] = mine
    NS.After(2 + random() * 6, function()
        if answering[channel] ~= mine then return end
        answering[channel] = nil
        if NS.Clock() - lastAnswer < ANSWER_GAP or not Reachable(channel) then return end
        lastAnswer = NS.Clock()
        Send("V", channel)
    end)
end

local wasIn
local function GroupChanged()
    local now = GroupChannel()
    if now and not wasIn then NS.Debounce("encver", 2, function() Send("H", GroupChannel()) end) end
    wasIn = now ~= nil
end

NS.OnLogin(function()
    if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    wasIn = GroupChannel() ~= nil
    NS.After(3, AutoOpen)
    NS.After(15, function()
        if Is(IsInGuild) then Send("H", "GUILD") end
        Send("H", GroupChannel())
    end)
end)
NS.On("CHAT_MSG_ADDON", OnMessage)
NS.On("GROUP_ROSTER_UPDATE", GroupChanged)
NS.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    if NS.Plain(isLogin) or NS.Plain(isReload) then return end      -- o login ja marcou os 3 s
    if not tried then NS.After(3, AutoOpen) end
end)
NS.On("PLAYER_REGEN_ENABLED", function() if NS.loggedIn and not tried then NS.After(3, AutoOpen) end end)

NS.Slash("novidades", function() News.Open() end, "mostra o que mudou em cada versão")

NS.Locale.Add({
    ["Pediram um encantamento no chat? O aviso diz se você tem a receita ou não."] = "Someone asked for an enchant in chat? The notice says whether you have the recipe.",
    ["Página Encantar e janela de Encantamento do jogo ficam sempre com a mesma receita."] = "The Enchant page and the game's Enchanting window keep the same recipe picked.",
    ["Reencantar a mesma peça para subir perícia pede menos cliques."] = "Re-enchanting the same item for skill-ups takes fewer clicks.",
    ["/enc chat confere se os sussurros e a guilda estão aparecendo no seu chat."] = "/enc chat checks whether whispers and guild chat are appearing in your chat.",
    ["As mensagens automáticas dão a vez às suas e não travam mais sussurro nem guilda."] = "Automatic messages give way to yours and no longer hold up whispers or guild chat.",
    ["O encantamento que você escolher na lista vai direto para o destaque do meio."] = "The enchant you pick in the list goes straight to the spotlight.",
    ["Troca num lugar só: o destaque do meio cuida de tudo e a barra ao lado não repete."] = "Trade in one place: the spotlight handles everything and the side bar no longer repeats it.",
    ["O botão Mais opções abre, e os preços digitados têm um x para apagar."] = "The More options button opens, and typed prices have an x to clear them.",
    ["Botões alinhados e uma lista para escolher o encantamento em Mensagens > Comandos."] = "Aligned buttons and a list to pick the enchant in Messages > Commands.",
    ["Tour: um passeio curto por tudo que o Encantador faz. O botão Tour, no alto da janela, mostra de novo."] = "Tour: a short walk through everything Encantador does. The Tour button at the top of the window shows it again.",
    ["Um botão só para os convites no alto da janela."] = "A single button for invites at the top of the window.",
    ["Clique num cliente ou num pedido para ver a história dele."] = "Click a customer or an order to see its story.",
    ["Bem-vindo ao Encantador"] = "Welcome to Encantador",
    ["Pedidos, encantar, desencantar e compras numa janela só."] = "Orders, enchanting, disenchanting and shopping in one window.",
    ["Este tour mostra tudo em um minuto. Pode pular: o botão Tour, no alto da janela, mostra de novo."] = "This tour shows everything in a minute. You can skip it: the Tour button at the top of the window shows it again.",
    ["Quem pede encantamento no chat aparece à esquerda, com um aviso na tela."] = "Whoever asks for an enchant in chat shows on the left, with a notice on screen.",
    ["Clique no cliente para ver o pedido e os materiais. O + de uma receita põe no pedido dele."] = "Click the customer to see the order and materials. The + on a recipe adds it to their order.",
    ["Na troca"] = "In a trade",
    ["Quando o cliente põe o item na troca, um quadro aceso aparece no meio da tela: um clique encanta."] = "When the customer puts the item in the trade, a glowing frame shows in the middle of the screen: one click enchants.",
    ["Se o jogo perguntar se pode substituir o encantamento, eu confirmo por você. Shift não confirma."] = "If the game asks whether to replace the enchant, I confirm for you. Holding Shift does not confirm.",
    ["A fila junta o que vale a pena desencantar nas suas bolsas. Um clique, um item."] = "The queue gathers what is worth disenchanting in your bags. One click, one item.",
    ["Peça boa, de conjunto ou que vale mais vendida fica de fora, com o motivo."] = "Good gear, set pieces and items worth more when sold stay out, with the reason.",
    ["Casa de leilões"] = "Auction house",
    ["Na casa de leilões, a aba Desencantar acha itens baratos que rendem mais em material do que custam."] = "At the auction house, the Disenchant tab finds cheap items that give more in materials than they cost.",
    ["A compra é sempre em dois cliques seus: Conferir e Comprar."] = "Buying always takes two clicks of yours: Check and Buy.",
    ["Escolha o encantamento, depois o item, e clique em Encantar."] = "Pick the enchant, then the item, and click Enchant.",
    ["Converter essências e Ofício ficam nas abas ao lado."] = "Convert essences and Crafting are in the tabs beside it.",
    ["O + Lista de um encantamento soma os materiais e desconta o que já está nas bolsas."] = "The + List on an enchant adds up the materials and takes off what is already in your bags.",
    ["Com a casa de leilões aberta, um clique procura tudo que falta."] = "With the auction house open, one click searches for everything missing.",
    ["Comandos e mensagens"] = "Commands and messages",
    ["Quem sussurrar !fiery recebe os materiais, um por linha, e o seu preço. Ponha o preço de cada um aqui."] = "Whoever whispers !fiery gets the materials, one per line, and your price. Set each price here.",
    ["Em Textos você muda tudo que vai para os clientes."] = "In Texts you change everything that goes to customers.",
    ["As gorjetas das trocas entram sozinhas, com o ouro por hora."] = "Tips from trades are recorded by themselves, with gold per hour.",
    ["O essencial fica à vista; o ajuste fino está em Mais opções. A busca acha qualquer opção."] = "The essentials are in sight; fine tuning is under More options. The search finds any option.",
    ["Pronto! O ? mostra a dica de cada tela, e o botão Tour refaz este passeio."] = "Done! The ? shows each screen's tip, and the Tour button runs this walk again.",
    ["Próximo"] = "Next",
    ["Voltar"] = "Back",
    ["Concluir"] = "Finish",
    ["Pular o tour"] = "Skip the tour",
    ["%d de %d"] = "%d of %d",
    ["O botão Tour, no alto da janela, mostra de novo."] = "The Tour button at the top of the window shows it again.",
    ["Destaque da troca: o item do cliente aparece no meio da tela com o encantamento pedido. Um clique encanta."] = "Trade spotlight: the customer's item shows in the middle of the screen with the enchant asked for. One click enchants.",
    ["Confirmar sozinho: o Encantador responde por você quando o jogo pergunta se pode substituir o encantamento."] = "Confirm for me: Encantador answers for you when the game asks whether to replace the enchant.",
    ["Ícone próprio do Encantador."] = "Encantador has its own icon.",
    ["Tooltip em qualquer item: preço na casa de leilões, da pilha inteira e do vendedor."] = "Tooltip on any item: auction price, whole stack and vendor.",
    ["Faixa embaixo da janela de Encantamento, com custo, o seu preço e atalhos."] = "Strip under the Enchanting window, with cost, your price and shortcuts.",
    ["Botões padronizados e opções mais simples: o ajuste fino fica em Mais opções."] = "Uniform buttons and simpler options: fine tuning is under More options.",
    ["Um add-on só para encantar e desencantar, no lugar de Enchanting4Ever, ProEnchanters e DisenchanterPlus. Tudo numa janela: /enc."] =
        "One add-on for enchanting and disenchanting, replacing Enchanting4Ever, ProEnchanters and DisenchanterPlus. Everything in one window: /enc.",
    ["Pedidos do chat viram uma lista com o encantamento, os materiais e o convite."] =
        "Chat requests become a list with the enchant, the materials and the invite.",
    ["Fila de desencantar com um clique por item. Conjuntos, peças melhores que as suas e itens que valem mais na casa de leilões ficam de fora."] =
        "Disenchant queue, one click per item. Sets, upgrades and items worth more at the auction house stay out.",
    ["Aba Desencantar na casa de leilões: acha armas e armaduras baratas que rendem mais em material do que custam."] =
        "Disenchant tab at the auction house: finds cheap weapons and armor that give more in materials than they cost.",
    ["A conta do desencante aprende com os seus resultados e corrige a tabela aos poucos."] =
        "The disenchant estimate learns from your results and corrects the table little by little.",
    ["Preços com fonte e idade: o seu, a sua leitura da casa de leilões, Mercador e Auctionator."] =
        "Prices with source and age: yours, your auction house reading, Mercador and Auctionator.",
    ["Barra na janela de troca, pagamentos, ouro por hora e mensagem de obrigado."] =
        "Bar on the trade window, payments, gold per hour and thank-you message.",
    ["Dois temas, letra e tamanho ajustáveis, português e inglês."] =
        "Two themes, adjustable font and size, Portuguese and English.",
    ["Ctrl + roda do mouse no título muda o tamanho da janela. Shift + roda muda a letra."] =
        "Ctrl + mouse wheel on the title changes the window size. Shift + wheel changes the font.",
    ["Em Opções, a busca acha qualquer ajuste: digite duas letras e aperte Enter."] =
        "In Options, the search finds any setting: type two letters and press Enter.",
    ["Marque receitas favoritas: elas vêm primeiro na lista e entram no anúncio sozinhas."] =
        "Mark favourite recipes: they come first in the list and go into the advertisement by themselves.",
    ["Botão do meio no minimapa abre a janelinha de desencantar."] = "Middle-click on the minimap button opens the small disenchant window.",
    ["Um item que você nunca quer desencantar: use Nunca. Só para esta peça: use Guardar."] =
        "An item you never want to disenchant: use Never. Only this piece: use Keep.",
    ["Preço digitado por você vale mais que qualquer outra fonte. Fica em Opções > Preços."] =
        "A price you type beats every other source. It lives in Options > Prices.",
    ["O botão Pausar convites para os convites sem esconder os pedidos."] = "Pause invites stops the invites without hiding the requests.",
    ["Teste uma frase do chat em Mensagens > Testar e veja o que o add-on entende."] =
        "Test a chat sentence in Messages > Test and see what the add-on understands.",
    ["Dá para pôr tecla em quase tudo: desencantar, pular, anunciar. Veja Opções > Teclas."] =
        "Almost everything can have a key: disenchant, skip, advertise. See Options > Keys.",
    ["O botão de ouro no cabeçalho mostra os últimos pagamentos ao passar o mouse."] =
        "The gold button in the header shows the latest payments when you hover it.",

    ["Como funcionam os Pedidos"] = "How Orders works",
    ["Quem pede encantamento no chat aparece à esquerda."] = "Whoever asks for an enchant in chat shows up on the left.",
    ["Clique no cliente para ver o pedido, os materiais e as mensagens."] = "Click a customer to see the order, the materials and the messages.",
    ["À direita, clique numa receita para pôr no pedido dele."] = "On the right, click a recipe to put it in the order.",
    ["Como funciona o Desencantar"] = "How Disenchant works",
    ["A fila mostra o que vale a pena desencantar nas suas bolsas."] = "The queue shows what is worth disenchanting in your bags.",
    ["Cada clique no botão desencanta um item, nunca mais de um."] = "Each click on the button disenchants one item, never more.",
    ["O que ficou de fora aparece com o motivo."] = "What was left out is listed with the reason.",
    ["Como funciona o Encantar"] = "How Enchant works",
    ["Escolha a receita e depois o item, seu ou das bolsas."] = "Choose the recipe, then the item, worn or in your bags.",
    ["O botão encanta um item por clique e avisa antes de substituir."] = "The button enchants one item per click and warns before replacing.",
    ["Não precisa da janela de Encantamento do jogo."] = "The game's Enchanting window is not needed.",
    ["Como funcionam as Compras"] = "How Shopping works",
    ["Junte as receitas que vai fazer: a conta dos materiais sai sozinha."] = "Collect the recipes you will make: the materials are added up for you.",
    ["O que já está nas bolsas é descontado."] = "What is already in your bags is subtracted.",
    ["Na casa de leilões, um clique procura tudo que falta."] = "At the auction house, one click searches everything missing.",
    ["Como funciona o Histórico"] = "How History works",
    ["Pagamentos, clientes, pedidos e conversas ficam guardados aqui."] = "Payments, customers, orders and conversations are kept here.",
    ["Dá para corrigir um valor ou descontar o material que era seu."] = "You can correct an amount or subtract materials that were yours.",
    ["Um pedido fechado pode ser reaberto."] = "A closed order can be reopened.",
    ["Como funcionam as Mensagens"] = "How Messages works",
    ["Aqui ficam os textos que o add-on manda. Texto vazio não é enviado."] = "These are the texts the add-on sends. An empty text is not sent.",
    ["Palavras diz o que conta como pedido e o que é ignorado."] = "Words decides what counts as a request and what is ignored.",
    ["Testar mostra como uma frase é lida, sem mandar nada."] = "Test shows how a sentence is read, without sending anything.",
    ["Como funcionam as Opções"] = "How Options works",
    ["Escolha o assunto à esquerda ou digite na busca."] = "Choose a subject on the left or type in the search.",
    ["Passe o mouse numa opção para ver o que ela muda."] = "Hover an option to see what it changes.",
    ["Tudo vale na hora, sem botão de salvar."] = "Everything applies at once, there is no save button.",

    ["Novo"] = "New", ["Melhor"] = "Better", ["Corrigido"] = "Fixed",
    ["Mostrar em Opções"] = "Show in Options", ["Novidades"] = "What's new", ["Dica"] = "Tip", ["Outra dica"] = "Another tip",
    ["Versão %s"] = "Version %s", ["Versões mais antigas"] = "Older versions",
    ["Entendi"] = "Got it", ["O ? no alto da janela mostra de novo."] = "The ? at the top of the window shows it again.",
    ["Trazer meus dados"] = "Bring my data",
    ["Achei dados dos add-ons antigos: favoritas, pagamentos, listas."] = "Found data from the old add-ons: favourites, payments, lists.",
    ["Saiu uma versão nova do Encantador: %s (a sua é %s)."] = "A new version of Encantador is out: %s (yours is %s).",
    ["mostra o que mudou em cada versão"] = "shows what changed in each version",
})
