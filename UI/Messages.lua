-- Encantador - pagina "Mensagens": textos, anúncio, comandos, perguntas, palavras
-- e o teste de uma frase. Contrato em docs/arq/60-ui.md secao 17. A tela so le e
-- chama Msg, Ads, Answers, Chat, Match e People; o que apaga pergunta antes, aqui.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local min, max = math.min, math.max
local concat, sort = table.concat, table.sort

local Page = {}
NS.UI.Messages = Page

local P = NS.UI.PageKit         -- UI/Enchant.lua, que carrega antes
local Do, List, Num, Str = P.Do, P.List, P.Num, P.Str

local LIMIT, TEXT_MAX = 255, 500

local function Refresh() NS.Kit.Queue(Page) end
local function Enchant(id) return tostring(Do("Prof", "Label", id) or "?") end
local function Me() return Str(Do("People", "UnitFull", "player")) or NS.Player() end

-- Altura de uma caixa de n linhas com a letra de agora.
local function BoxHeight(n) return NS.Kit.TextHeight("A", 12, 200) * n + 16 end

local function MultiBox(dock, opts, area)
    opts.multiline = true
    local box = dock:Add(NS.Kit.EditBox(dock, max(80, dock:GetWidth()), BoxHeight(opts.lines or 2), opts), true)
    function box:Fit() self:SetHeight(BoxHeight(opts.lines or 2)) end
    if area then P.PassWheel(box, area) end
    return box
end

-- Nao mexe no que o jogador esta escrevendo.
local function Fill(box, text)
    if not box.focused and box:GetText() ~= (text or "") then box:SetValue(text) end
end

-- caixa que sugere encantamentos; box.id = o escolhido
local function EnchantBox(bar, width, learnedOnly)
    local box
    box = bar:Add(NS.Kit.EditBox(bar, width, 24, { placeholder = "Encantamento", onChange = function(_, mine) if mine then box.id = nil end end }))
    NS.Kit.Suggest(box, function(text)
        local out = {}
        for i, id in ipairs(List(Do("Match", "Search", text, 8, learnedOnly))) do out[i] = { value = id, label = Enchant(id) } end
        return out
    end, function(id) box.id = id end)
    function box:Pick(id)
        self:SetValue(id and Enchant(id) or nil)
        self.id = id
    end
    return box
end

local function Red(text) return NS.Kit.Hex("red") .. text .. "|r" end

-- "faltam 120" ou "passou 14" do limite de uma linha do chat
local function Room(n, split)
    if n <= LIMIT then return NS.T("cabem mais %d", LIMIT - n) end
    if split then return NS.T("sai em mais de uma linha (%d letras)", n) end
    return Red(NS.T("passou %d", n - LIMIT))
end

-------------------------------------------------------------------------------
-- Textos
-------------------------------------------------------------------------------
-- Interruptores ao lado de cada grupo. Chave = nome do grupo em portugues.
local SWITCHES = {
    ["Convite"] = {
        { "svc.inviteWhisper", "Sussurrar depois do convite" }, { "svc.welcome", "Dar boas-vindas no grupo" },
        { "svc.welcomeWhisper", "Boas-vindas por sussurro" }, { "svc.welcomeManual", "Também para quem convidei à mão" },
    },
    ["Pedido e materiais"] = {
        { "msg.onePerLine", "Um material por linha" }, { "msg.whisperMats", "Materiais sempre por sussurro" },
        { "msg.plainMats", "Materiais sem link" }, { "msg.plainEnchants", "Encantamentos sem link" }, { "msg.lower", "Tudo em minúsculas" },
    },
    ["Links e comandos"] = { { "msg.greetBook", "Pôr o meu livro na saudação" }, { "answers.cmds", "Responder aos comandos com !" } },
    ["Perguntas"] = { { "answers.on", "Responder perguntas sozinho" } },
    ["Pagamento"] = { { "msgPag.thanks", "Agradecer quando pagarem" }, { "msg.shortMoney", "Valor curto (12g 50s)" } },
    ["Mago"] = { { "char:mage.autoPortal", "Convidar sozinho para portal" }, { "char:mage.autoFood", "Convidar sozinho para comida" } },
    ["Anúncio"] = { { "char:ads.fromFav", "Montar o anúncio pelas favoritas" } },
}
local GROUPS = { "Convite", "Pedido e materiais", "Links e comandos", "Perguntas", "Pagamento", "Mago", "Anúncio" }
local group = GROUPS[1]
local CARDS = 12

local texts = { key = "textos", label = "Textos", tip = "O que o addon escreve para os outros jogadores" }

local function CardPreview(card, text)
    local def = card.def
    if not def then return end
    if not text:find("%S") then
        card.note:SetText(NS.Kit.Hex("amber") .. NS.T("desligada") .. "|r")
        card.dock:Put(card.preview, NS.T("Vazio: esta mensagem não é enviada."), "amber")
        return
    end
    local lines = List(Do("Msg", "Preview", def.key, text))
    local size = Num(Do("Msg", "Length", concat(lines, " "))) or #text
    if #lines > 1 then card.note:SetText(NS.T("sai em %d linhas", #lines))
    else card.note:SetText(Room(size, true)) end
    card.dock:Put(card.preview, P.Ink(concat(lines, "\n")), "accent")
end

local function SaveCard(card)
    if card.def then Do("Msg", "Set", card.def.key, card.box:GetText()) end
end

local function SendTest(card)
    local lines = {}
    SaveCard(card)
    for i, l in ipairs(List(Do("Msg", "Preview", card.def.key))) do lines[i] = l:gsub("|cffff4040(.-)|r", "%1") end
    if #lines == 0 then return P.Tell(false, "mensagem desligada") end
    P.Tell(Do("Msg", "Say", { name = Me() }, lines, { route = "sussurro" }))
end

local function TagTip(tag)
    local TIP = { name = "Nome do cliente", book = "Link do meu livro de Encantamento", book2 = "Link do 2º livro", book3 = "Link do 3º livro",
        mycity = "Cidade em que estou", place = "Lugar exato em que estou", pin = "Marca no mapa", ask = "Este pedaço só vai se ele ainda não disse o que quer",
        enchant = "Encantamento", mats = "Lista de materiais", missing = "O que ainda falta", received = "O que já chegou", order = "Lista do pedido",
        money = "Valor recebido", price = "O seu preço", city = "Cidade em que ele está", list = "Lista de encantamentos", more = "Quantos ficaram de fora",
        dest = "Destino do portal", item = "Comida ou água", lista = "Lista montada pelas favoritas" }
    return TIP[tag] or tag
end

local function NewCard(area)
    local Kit = NS.Kit
    local card = area:Group("")
    local dock = card.dock
    card.when = dock:Note(11, "dim")
    card.box = MultiBox(dock, { maxLetters = TEXT_MAX, lines = 2,
        onChange = function(text) if card.preview then CardPreview(card, text) end end,
        onCommit = function() SaveCard(card) end }, area)
    card.preview = dock:Note(12, "accent")
    local bar = dock:Flow(4)
    card.bar, card.tags = bar, {}
    card.reset = bar:Add(Kit.Button(bar, "Padrão", nil, 20, function()
        local key = card.def.key
        card.box:ClearFocus()
        Do("Msg", "Reset", key)
        card.box:SetValue(Do("Msg", "Get", key))
    end, "Volta ao texto que veio com o addon"))
    card.test = bar:Add(Kit.Button(bar, "Mandar teste para mim", nil, 20, function() SendTest(card) end, "Sussurra para você mesmo, com valores de exemplo"))
    return card
end

local function FillTags(card, tags)
    local Kit = NS.Kit
    for i, tag in ipairs(tags) do
        local b = card.tags[i]
        if not b then
            b = Kit.Button(card.bar, "", nil, 20, function(self)
                card.box:Insert(self.insert)
                card.box:SetFocus()
            end, function(self) return NS.T(TagTip(card.tags[i].tag)) end, "quiet")
            card.tags[i] = b
            card.bar:Add(b)
        end
        b.tag = tag
        b.insert = tag == "ask" and "{ask:Which enchant would you like?}" or "{" .. tag .. "}"
        b:SetLabel(tag == "ask" and "{ask:...}" or b.insert)
        b:Show()
    end
    for i = #tags + 1, #card.tags do card.tags[i]:Hide() end
    card.bar:Layout()
end

function texts.build(pane)
    local top = P.Dock(pane, "TOP", 7)
    pane.top = top
    local defs = {}
    for i, g in ipairs(GROUPS) do defs[i] = { value = g, label = g } end
    pane.choice = P.Choice(top, defs, function() return group end, function(v)
        group = v
        pane.area:ScrollTo(0)
        Refresh()
    end)
    pane.switches = top:Flow(10)
    pane.checks = {}
    for _, g in ipairs(GROUPS) do
        for _, s in ipairs(SWITCHES[g]) do
            local c = P.CheckCell(pane.switches, s[2], s[1])
            c.group = g
            pane.checks[#pane.checks + 1] = c
        end
    end
    pane.area = P.Between(P.Column(pane), pane, top)
    pane.cards = {}
    pane.blank = P.Blank(pane)
end

function texts.refresh(pane)
    pane.choice:Refresh()
    for _, c in ipairs(pane.checks) do
        c:SetShown(c.group == group and P.Opt(c.widget.path) ~= nil)
        c.widget:Refresh()
    end
    pane.switches:Layout()
    local n, want = 0, NS.T(group)
    for _, def in ipairs(List(Do("Msg", "Keys"))) do
        if def.group == want and n < CARDS then
            n = n + 1
            local card = pane.cards[n] or NewCard(pane.area)
            pane.cards[n] = card
            local same = card.def and card.def.key == def.key
            -- trocou de grupo com a caixa em uso: grava no texto certo antes
            if not same and card.box.focused then card.box:ClearFocus() end
            card.def = def
            card:Show()
            card:SetTitle(def.title)
            card.dock:Put(card.when, NS.T("Quando: %s", def.when))
            card.box:Fit()
            FillTags(card, List(def.tags))
            if not same or not card.box.focused then card.box:SetValue(Do("Msg", "Get", def.key)) end
            CardPreview(card, card.box:GetText())
            card.reset:SetEnabled(card.box:GetText() ~= def.default)
        end
    end
    for i = n + 1, #pane.cards do
        pane.cards[i].def = nil
        pane.cards[i]:Hide()
    end
    pane.area:Layout()
    pane.blank:Set(n == 0 and "Não consegui ler os textos." or nil, "Tentar de novo", Refresh)
end
-- grupo ("Perguntas") ou chave de um texto ("qPrice")
function texts.arg(_, which)
    for _, g in ipairs(GROUPS) do if g == which then group = g return end end
    for _, def in ipairs(List(Do("Msg", "Keys"))) do
        if def.key == which then
            for _, g in ipairs(GROUPS) do if NS.T(g) == def.group then group = g end end
        end
    end
end

-------------------------------------------------------------------------------
-- Anúncio
-------------------------------------------------------------------------------
local ads = { key = "anuncio", label = "Anúncio", tip = "O texto e os canais do seu anúncio" }

local function Tick(key, on)
    local map = {}
    for _, c in ipairs(List(Do("Ads", "Channels"))) do map[c.key] = c.ticked == true end
    map[key] = on
    P.SetOpt("char:ads.channels", map)
end

local function Post(where)
    P.Tell(Do("Ads", "Post", where))
    Refresh()
end

local function BuildAdText(pane)
    local Kit = NS.Kit
    pane.area = P.Column(pane.left)
    pane.area:ClearAllPoints()
    pane.area:SetAllPoints(pane.left)
    local sec = pane.area:Group("Texto")
    pane.text = sec
    local dock = sec.dock
    local opts = dock:Flow(10)
    pane.fromFav = P.CheckCell(opts, "Montar pelas favoritas", "char:ads.fromFav", "A lista das suas receitas favoritas, as mais fortes primeiro")
    pane.lfw = P.CheckCell(opts, "Começar com LFW", "char:ads.lfw")
    pane.auto = P.CheckCell(opts, "Atualizar a lista sozinho", "char:ads.auto", "Quando as favoritas mudam, a parte {lista} do seu texto muda junto")
    pane.hint = dock:Note(11, "dim")
    pane.box = MultiBox(dock, { maxLetters = TEXT_MAX, lines = 3,
        onCommit = function(text) if pane.source == "adText" then Do("Ads", "SetText", text) else Do("Msg", "Set", pane.source, text) end end }, pane.area)
    local bar = dock:Flow(4)
    for _, tag in ipairs({ "{lista}", "{book}", "{mycity}", "{place}" }) do
        bar:Add(Kit.Button(bar, tag, nil, 20, function()
            pane.box:Insert(tag)
            pane.box:SetFocus()
        end, TagTip(tag:match("%w+")), "quiet"))
    end
    bar:Add(Kit.Button(bar, "Padrão", nil, 20, function()
        pane.box:ClearFocus()
        if pane.source == "adText" then Do("Ads", "SetText", nil) else Do("Msg", "Reset", pane.source) end
        Refresh()
    end, "Volta ao texto que veio com o addon"))
    local out = pane.area:Group("Sai assim")
    pane.out = out
    pane.preview = out.dock:Note(13, "accent")
    pane.warn = out.dock:Note(12, "amber")
    local act = out.dock:Flow(6)
    act:Add(Kit.Button(act, "Pôr na caixa de chat", nil, 24, function() Post("caixa") end, "Abre a caixa de chat com o texto, para você mandar onde quiser"))
end

local function BuildChannels(pane)
    local Kit = NS.Kit
    local sec = pane.right
    local foot = P.Dock(sec.body, "BOTTOM", 6)
    pane.wait, pane.keys = foot, {}
    local wait = foot:Flow(6)
    P.Label(wait, "Repetir após", "text")
    pane.cool = wait:Add(Kit.EditBox(wait, 54, 24, { numeric = true, maxLetters = 4, onCommit = function(v)
        P.SetOpt("char:ads.cooldown", min(3600, max(10, Num(v) or 90)))
    end }))
    P.Label(wait, "segundos", "text")
    for _, k in ipairs({ { "ENCANTADOR_ANUNCIO_PROXIMO", "Tecla: próximo canal" }, { "ENCANTADOR_ANUNCIO_TRADE", "Tecla: Comércio" }, { "ENCANTADOR_ANUNCIO_YELL", "Tecla: Gritar" } }) do
        local row = foot:Flow(8)
        pane.keys[#pane.keys + 1] = row
        row:Add(Kit.KeyBox(row, k[1]))
        P.Label(row, k[2], "text")
    end
    local act = foot:Flow(6)
    pane.next = act:Add(Kit.Button(act, "Anunciar no próximo", nil, 26, function()
        local good, where, why = Do("Ads", "Next")
        P.Tell(good, why, where and NS.T("Anúncio enviado"))
        Refresh()
    end, "Um clique, um canal: o primeiro marcado que já pode repetir", "primary"))
    pane.macro = act:Add(Kit.Button(act, "Criar macro", nil, 26, function()
        P.Tell(Do("Ads", "Macro"))
    end, "Cria a macro Enc Anúncio: arraste para a barra e anuncie com um botão"))
    pane.list = P.Between(Kit.List(sec.body, {
        columns = {
            { key = "tick", width = 20 }, { key = "label", flex = true, minWidth = 90 },
            { key = "state", width = 108, color = "dim", align = "RIGHT" }, { key = "go", width = 84 },
        },
        rowHeight = 24, empty = "Nenhum canal.",
        makeRow = function(row)
            row.tick = Kit.Check(row, "", function() return row.item and row.item.ticked end, function(v) if row.item then Tick(row.item.key, v) end end,
                "Entra na volta do botão Anunciar no próximo")
            row:Place(row.tick, "tick")
            row.go = Kit.Button(row, "Anunciar", nil, 20, function() if row.item then Post(row.item.key) end end, "Anuncia só aqui, agora")
            row:Place(row.go, "go", "RIGHT")
        end,
        onClick = function(c) Tick(c.key, not c.ticked) end,
        draw = function(row, c)
            row.tick:Refresh()
            row.cells.label:SetColor(c.available and "text" or "grey")
            row.cells.label:SetText(c.label)
            local left = Num(c.readyIn) or 0
            row.cells.state:SetColor(c.available and left <= 0 and "green" or "dim")
            row.cells.state:SetText(not c.available and "fora daqui" or left > 0 and NS.T("em %d s", left) or "pode")
            row.go:SetEnabled(c.available == true)
        end,
    }), sec.body, nil, foot)
end

function ads.build(pane)
    pane.left = CreateFrame("Frame", nil, pane)
    pane.right = NS.Kit.Section(pane, "Onde", 300, 200)
    P.Split(pane, pane.left, pane.right, 0.54)
    BuildAdText(pane)
    BuildChannels(pane)
    -- contagem regressiva dos canais, so com a pagina na tela
    NS.Ticker(1, function()
        if pane:IsVisible() then pane.list:SetItems(List(Do("Ads", "Channels"))) end
    end)
end

function ads.refresh(pane)
    for _, c in ipairs({ pane.fromFav, pane.lfw, pane.auto }) do c.widget:Refresh() end
    local text, info = Do("Ads", "Text")
    text, info = Str(text) or "", List(info)
    -- pelas favoritas so se edita o fim; escrito, o texto inteiro
    pane.source = info.generated and "adTail" or "adText"
    pane.text.dock:Put(pane.hint, info.generated and "A lista vem das suas favoritas. Aqui você escreve o que vai depois dela:"
        or P.Opt("char:ads.fromFav") and "Nenhuma favorita disponível: vale o texto escrito aqui." or "Escreva o anúncio. {lista} vira a lista das suas favoritas:")
    pane.box:Fit()
    Fill(pane.box, Do("Msg", "Get", pane.source))
    pane.out.note:SetText(text ~= "" and Room(LIMIT - (Num(info.left) or LIMIT)) or "")
    pane.out.dock:Put(pane.preview, text ~= "" and P.Ink(text) or NS.T("Anúncio vazio."), text ~= "" and "accent" or "dim")
    pane.out.dock:Put(pane.warn, info.cut and NS.T("Não coube tudo: %d ficaram de fora.", Num(info.dropped) or 0)
        or info.noBook and NS.T("Ainda sem o link do livro: abra a janela de Encantamento uma vez.") or "")
    for _, row in ipairs(pane.keys) do pane.wait:Show1(row, (pane:GetHeight() or 0) >= 360) end     -- janela baixa: os canais primeiro
    if not pane.cool.focused then pane.cool:SetValue(P.Opt("char:ads.cooldown")) end
    pane.list:SetItems(List(Do("Ads", "Channels")))
end

-------------------------------------------------------------------------------
-- Comandos !
-------------------------------------------------------------------------------
local cmds = { key = "comandos", label = "Comandos !", tip = "O que o addon responde quando sussurram !algo" }

local function EditCommand(pane, i, row)
    pane.at = i
    pane.auto = row and row.auto and row.id or nil          -- ja responde sozinho: aqui so muda o preco
    pane.cmd:SetValue(row and row.cmd)
    local id = row and row.id
    pane.of:Pick(id)
    pane.reply:SetValue(row and not id and row.reply or nil)
    local own = id and List(P.Opt("answers.prices"))[id]
    pane.cost:SetValue(own and own.charge ~= false and Str(own.text) or nil)
    pane.save:SetLabel(pane.auto and "Gravar preço" or i and "Gravar" or "Adicionar")
end

local function Import(pane, replace)
    local text = pane.import.box:GetText()
    local function Run()
        local added, problems = Do("Answers", "ImportText", text, replace)
        added, problems = Num(added) or 0, List(problems)
        pane.foot:Put(pane.result, #problems > 0 and concat(problems, "\n") or "", "red")
        P.Tell(added > 0, "nenhuma linha boa para importar", NS.T("%d comandos importados", added))
        if added > 0 and #problems == 0 then
            pane.import.box:SetValue(nil)
            pane.foot:Show1(pane.import, false)
        end
    end
    if replace then NS.Confirm(NS.T("Trocar todos os seus comandos pelos desta lista?"), Run) else Run() end
end

function cmds.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(10)
    pane.checks = { P.CheckCell(bar, "Responder comandos por sussurro", "answers.cmds", "Quem sussurrar !crusader recebe os materiais"),
        P.CheckCell(bar, "Um material por linha", "answers.cmdLines", "Cada material sai com link numa linha, e o seu preço no fim"),
        P.CheckCell(bar, "Também em grupo e guilda", "answers.cmdsGroup"),
        P.CheckCell(bar, "Também os que eu mandar", "answers.cmdsOwn", "Você sussurra !book para alguém e a resposta vai para a pessoa") }

    local foot = P.Dock(pane, "BOTTOM", 7)
    pane.foot = foot
    -- linha 1: a palavra, o encantamento (escolhido numa lista) e o preco dele
    local edit = foot:Flow(8)
    P.Label(edit, "Palavra", "text")
    pane.cmd = edit:Add(Kit.EditBox(edit, 130, 24, { placeholder = "!comando", maxLetters = 30 }))
    P.Label(edit, "responde", "text")
    pane.of = edit:Add(Kit.Dropdown(edit, 250, function()
        local out = { { value = false, label = "Um texto meu (escrito abaixo)" } }
        local rows = {}
        for _, r in ipairs(List(Do("Prof", "All", { learned = true }))) do
            if type(r) == "table" and r.slot ~= "other" then rows[#rows + 1] = { value = r.id, label = Enchant(r.id) } end
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
        for _, r in ipairs(rows) do out[#out + 1] = r end
        return out
    end, function() return pane.of and pane.of.id or false end, function(v)
        pane.of.id = v or nil
        pane.reply:SetShown(not pane.of.id)
        pane.row2:Layout()
        pane.foot:Layout()
    end, "Escolha o encantamento: a resposta manda os materiais dele e o seu preço."))
    function pane.of:Pick(id)
        self.id = id
        self:Refresh()
        if pane.reply then
            pane.reply:SetShown(not id)
            pane.row2:Layout()
        end
    end
    P.Label(edit, "Meu preço", "text")
    pane.cost = edit:Add(Kit.EditBox(edit, 96, 24, { placeholder = "Ex.: 5g", maxLetters = 60 }))
    -- linha 2: texto livre (so sem encantamento) e os botoes
    local edit2 = foot:Flow(8)
    pane.row2 = edit2
    pane.reply = edit2:Add(Kit.EditBox(edit2, 430, 24, { placeholder = "Texto da resposta. [12345] vira o link do item.", maxLetters = TEXT_MAX }))
    edit = edit2
    pane.save = edit:Add(Kit.Button(edit, "Adicionar", nil, 24, function()
        local cmd, id, cost = P.Trim(pane.cmd:GetText()), pane.of.id, P.Trim(pane.cost:GetText())
        if cmd ~= "" and cmd:sub(1, 1) ~= "!" then cmd = "!" .. cmd end
        if pane.auto and id == pane.auto and cmd == pane.autoCmd then
            if P.Tell(Do("Answers", "SetPrice", id, cost, true), nil, "Preço gravado") then EditCommand(pane) end
            return
        end
        local good, why = Do("Answers", "SetCommand", pane.at, cmd, id and "enchant:" .. id or pane.reply:GetText())
        if good and id then
            local own = List(P.Opt("answers.prices"))[id]
            if cost ~= "" or (own and own.charge ~= false) then Do("Answers", "SetPrice", id, cost, true) end
        end
        if not P.Tell(good, why, "Comando gravado") then return end
        EditCommand(pane)
        if P.Opt("answers.cmds") ~= true and not pane.asked then        -- uma vez por sessao
            pane.asked = true
            NS.Confirm(NS.T("Responder sozinho quando alguém sussurrar os seus comandos?"), function() P.SetOpt("answers.cmds", true) end)
        end
    end, "Com encantamento: responde os materiais, um por linha, e o seu preço. Sem ele: responde o seu texto ([12345] vira o link do item).", "primary"))
    pane.new = edit:Add(Kit.Button(edit, "Novo", nil, 24, function() EditCommand(pane) end, "Limpa as caixas para escrever outro"))

    local import = P.Dock(foot, nil, 6)
    foot:Add(import, true)
    pane.import = import
    import.box = MultiBox(import, { lines = 4, placeholder = "Uma linha para cada: !comando,resposta" })
    local ibar = import:Flow(6)
    ibar:Add(Kit.Button(ibar, "Juntar aos meus", nil, 24, function() Import(pane, false) end, "Mantém os que você já tem"))
    ibar:Add(Kit.Button(ibar, "Trocar todos", nil, 24, function() Import(pane, true) end, "Apaga os seus e fica só com estes. Pergunta antes.", "danger"))
    import:Hide()
    pane.result = foot:Note(12, "red")
    local act = foot:Flow(6)
    act:Add(Kit.Button(act, "Importar", nil, 24, function() foot:Show1(import, not import:IsShown()) end, "Cola uma lista de comandos"))
    act:Add(Kit.Button(act, "Exportar", nil, 24, function()
        Kit.CopyBox(NS.T("Meus comandos"), Str(Do("Answers", "ExportText")) or "")
    end, "Abre a lista em texto, para copiar"))
    act:Add(Kit.Button(act, "Restaurar os de fábrica", nil, 24, function()
        NS.Confirm(NS.T("Voltar !help, !book e !info ao texto original? Os seus outros comandos ficam."), function() Do("Answers", "ResetCommands") end)
    end, "Só os que vieram com o addon. Pergunta antes."))

    pane.list = P.Between(Kit.List(pane, {
        width = 900,
        columns = {
            { key = "cmd", label = "Comando", width = 130, color = "accent" },
            { key = "reply", label = "Resposta", flex = true },
            { key = "price", label = "Meu preço", width = 118, tip = "Quanto você cobra por este encantamento. Vale na hora." },
            { key = "size", label = "Letras", width = 60, align = "RIGHT", color = "dim", tip = "Acima de 255 a resposta sai em mais de uma linha" },
            { key = "x", label = "", width = 20 },
        },
        rowHeight = 24, empty = "",
        isSelected = function(r) return (r.i ~= nil and r.i == pane.at) or (r.auto and r.id == pane.auto) or false end,
        makeRow = function(row)
            row.x = Kit.IconButton(row, "trash", 18, "Remover: clique duas vezes, com calma", function(self)
                local r = row.item
                if not r or not r.i then return end
                Kit.Ask(self, NS.T("Remover %s? Clique de novo.", r.cmd), 4, function()
                    Do("Answers", "RemoveCommand", r.i)
                    EditCommand(pane)
                end)
            end)
            row:Place(row.x, "x")
            -- o preco e deste encantamento; a linha pode trocar de dono ao rolar, por isso guarda quem e
            row.price = Kit.EditBox(row, 108, 22, { placeholder = "Ex.: 5g", maxLetters = 60, onCommit = function(v)
                if row.priceOf then Do("Answers", "SetPrice", row.priceOf, P.Trim(v), true) end
            end })
            row:Place(row.price, "price")
        end,
        onClick = function(r)
            if r.title then return end
            pane.autoCmd = r.cmd
            EditCommand(pane, r.i, r)
            pane.list:Refresh()
        end,
        draw = function(row, r)
            local c = row.cells
            row.x:SetShown(r.i ~= nil)
            if row.priceOf ~= r.id then
                if row.price.focused then row.price:ClearFocus() end        -- grava no dono antigo
                row.priceOf = r.id
            end
            row.price:SetShown(r.id ~= nil)
            if r.id and not row.price.focused then
                local own = List(P.Opt("answers.prices"))[r.id]
                row.price:SetValue(own and own.charge ~= false and Str(own.text) or nil)
            end
            if r.title then
                c.cmd:SetText("")
                c.reply:SetText(Kit.Hex("accent") .. NS.T(r.title) .. "|r")
                c.size:SetText("")
                return
            end
            local n = Num(Do("Msg", "Length", r.reply)) or #r.reply
            c.cmd:SetText(r.cmd)
            if r.id then
                c.reply:SetText(Enchant(r.id))
                c.size:SetText("")
                return
            end
            c.reply:SetText(P.Ink(r.reply))
            c.size:SetColor(n > LIMIT and "red" or "dim")
            c.size:SetText(tostring(n))
        end,
    }), pane, top, foot)
    pane.blank = P.Blank(pane.list.view)
end

function cmds.refresh(pane)
    for _, c in ipairs(pane.checks) do c.widget:Refresh() end
    local rows = {}
    for i, r in ipairs(List(Do("Answers", "Commands"))) do rows[i] = { i = i, cmd = Str(r.cmd) or "?", reply = Str(r.reply) or "", id = r.id } end
    if pane.at and not rows[pane.at] then EditCommand(pane) end
    local wanted = List(Do("Answers", "Popular"))
    for _, g in ipairs({ { wanted, "Mais procurados que você aprendeu: já respondem sozinhos" },
        { List(Do("Answers", "Others")), "Os outros que você aprendeu" } }) do
        if #g[1] > 0 then rows[#rows + 1] = { title = g[2], reply = "", cmd = "" } end
        for _, w in ipairs(g[1]) do rows[#rows + 1] = { cmd = w.cmd, id = w.id, reply = "", auto = true } end
    end
    pane.list:SetItems(rows)
    pane.import.box:Fit()
    pane.blank:Set(#rows == 0 and "Nenhum comando. Escreva um embaixo, ou volte com os de fábrica." or nil, "Pôr os de fábrica",
        function() Do("Answers", "ResetCommands") end)
end

-------------------------------------------------------------------------------
-- Perguntas
-------------------------------------------------------------------------------
local asks = { key = "perguntas", label = "Perguntas", tip = "Responder sozinho a quanto custa, quais materiais, você faz" }
local KINDS = { { "preco", "Preço", "Quanto custa, price, how much..." }, { "mats", "Materiais", "Quais materiais, mats, what do I need..." },
    { "pode", "Você faz?", "Can you, do you have..." } }
local KIND_NAME = { preco = "pergunta de preço", mats = "pergunta de materiais", pode = "pergunta se você faz" }
local NO_ANSWER = {
    vazia = "nada escrito", comando = "é um comando com !", outra_pergunta = "pergunta de outra coisa", modelo = "parece uma mensagem do próprio addon",
    sem_pergunta = "não parece uma pergunta", sem_encantamento = "não achei o encantamento", desligada = "este encantamento está desligado",
    oculta = "este encantamento está oculto", mensagem_desligada = "o texto desta resposta está vazio",
}

local function WordChips(sec, path, kind)
    local chips
    local function Words() return List(P.Opt(path))[kind] end
    local function Save(words)
        local all = NS.Copy(List(P.Opt(path)))
        all[kind] = words
        P.SetOpt(path, all)
    end
    chips = sec.dock:Add(NS.Kit.Chips(sec.dock, max(100, sec.dock:GetWidth()), {
        items = function()
            local out = {}
            for i, w in ipairs(List(Words())) do if Str(w) then out[#out + 1] = { key = i, label = w } end end
            return out
        end,
        onRemove = function(i)
            local words = NS.Copy(List(Words()))
            table.remove(words, i)
            Save(words)
        end,
        onAdd = function(text)
            local words = NS.Copy(List(Words()))
            words[#words + 1] = P.Lower(P.Trim(text)):sub(1, 60)
            Save(words)
        end,
        placeholder = "Outra...",
    }), true)
    return chips
end

local function ReadAnswer(pane)
    local text = pane.try:GetText()
    if P.Trim(text) == "" then return pane.test.dock:Put(pane.answer, NS.T("Escreva a frase como um cliente escreveria."), "dim") end
    local r = List(Do("Answers", "Read", text, "whisper", "Ana Maria"))
    local head = {}
    if r.kind then head[#head + 1] = NS.T(KIND_NAME[r.kind] or r.kind) .. (Str(r.word) and " (" .. r.word .. ")" or "") end
    if r.id then head[#head + 1] = Enchant(r.id) .. (r.learned == false and " " .. NS.T("(não aprendi)") or "") end
    if r.reply then
        pane.test.dock:Put(pane.answer, NS.T("Entendi: %s.", concat(head, " · ")) .. "\n" .. NS.T("Resposta: %s", P.Ink(concat(List(r.lines), "\n"))), "green")
    else
        pane.test.dock:Put(pane.answer, NS.T("Não respondo: %s.", NS.T(NO_ANSWER[r.reason] or "não parece uma pergunta"))
            .. (#head > 0 and " " .. NS.T("Entendi: %s.", concat(head, " · ")) or ""), "amber")
    end
end

local function EditPrice(pane, id)
    local own = id and List(P.Opt("answers.prices"))[id]
    pane.priceOf:Pick(id)
    pane.priceText:SetValue(own and Str(own.text) or nil)
    pane.charge = not own or own.charge ~= false
    pane.chargeBox.widget:Refresh()
end

local function BuildPrices(pane, sec)
    local Kit = NS.Kit
    local dock = sec.dock
    local std = dock:Flow(6)
    P.Label(std, "Preço padrão", "text")
    pane.std = std:Add(Kit.EditBox(std, 130, 24, { placeholder = "Ex.: 1g", maxLetters = 60, onCommit = function(v) P.SetOpt("answers.stdPrice", P.Trim(v)) end }))
    P.Label(std, "vale para o que não está na tabela; vazio = sem preço")
    pane.prices = dock:Add(Kit.List(dock, {
        width = 800, height = 60,
        columns = {
            { key = "name", label = "Encantamento", flex = true, minWidth = 130 },
            { key = "text", label = "Preço", width = 150, align = "RIGHT" },
            { key = "charge", label = "", width = 100, color = "dim" },
            { key = "x", label = "", width = 20 },
        },
        rowHeight = 22, empty = "Nenhum preço próprio ainda.",
        makeRow = function(row)
            row.x = Kit.IconButton(row, "close", 18, "Tirar este preço", function() if row.item then Do("Answers", "SetPrice", row.item.id, "", true) end end)
            row:Place(row.x, "x")
        end,
        onClick = function(r) EditPrice(pane, r.id) end,
        draw = function(row, r)
            row.cells.name:SetText(r.name)
            row.cells.text:SetText(r.text ~= "" and r.text or "-")
            row.cells.charge:SetText(r.charge and "" or "não cobrar")
        end,
    }), true)
    P.FullList(pane.prices, pane.area)
    local bar = dock:Flow(6)
    pane.priceOf = EnchantBox(bar, 220)
    pane.priceText = bar:Add(Kit.EditBox(bar, 120, 24, { placeholder = "Ex.: 5g", maxLetters = 60 }))
    pane.charge = true
    pane.chargeBox = P.Cell(bar, function(c)
        return Kit.Check(c, "Cobrar", function() return pane.charge end, function(v) pane.charge = v end, "Desligado: a resposta diz que não tem preço fixo")
    end)
    pane.savePrice = bar:Add(Kit.Button(bar, "Gravar preço", nil, 24, function()
        local id = pane.priceOf.id
        if not id then return P.Tell(false, "escolha um encantamento da lista que aparece ao digitar") end
        local text = P.Trim(pane.priceText:GetText())
        if text == "" and pane.charge then return P.Tell(false, "escreva o preço, ou desligue Cobrar") end
        if P.Tell(Do("Answers", "SetPrice", id, text, pane.charge), nil, "Preço gravado") then EditPrice(pane, nil) end
    end, "Põe na tabela"))
end

function asks.build(pane)
    local Kit = NS.Kit
    pane.area = P.Column(pane)
    pane.area:ClearAllPoints()
    pane.area:SetAllPoints(pane)
    local main = pane.area:Group("Responder")
    local bar = main.dock:Flow(10)
    pane.checks = {}
    for _, c in ipairs({ { "answers.on", "Responder perguntas sozinho" }, { "answers.whisper", "Sussurros" }, { "answers.party", "Grupo e raide" }, { "answers.guild", "Guilda" },
        { "answers.whisperReply", "Sempre por sussurro", "Desligado: responde no mesmo chat da pergunta" },
        { "answers.addOrder", "Pôr no pedido dele", "O encantamento perguntado entra no pedido da pessoa" },
        { "answers.invite", "Convidar depois de responder" } }) do
        pane.checks[#pane.checks + 1] = P.CheckCell(bar, c[2], c[1], c[3])
    end
    local bar2 = main.dock:Flow(10)
    pane.delay = bar2:Add(Kit.Slider(bar2, "Esperar antes de responder", 0, 10, 1, function() return P.Opt("answers.delay") end,
        function(v) P.SetOpt("answers.delay", v) end, "%d s", { width = 300 }))
    pane.toTexts = P.Cell(bar2, function(c)
        return Kit.Button(c, "Mudar os textos das respostas", nil, 24, function() Page.Go("textos", "Perguntas") end, "Abre Textos > Perguntas")
    end, 36)

    pane.test = pane.area:Group("Testar uma frase")
    pane.try = pane.test.dock:Add(Kit.EditBox(pane.test.dock, 400, 24, { placeholder = "how much for crusader?", onChange = function(_, mine)
        if mine then ReadAnswer(pane) end
    end }), true)
    pane.answer = pane.test.dock:Note(12, "dim")

    pane.priceSec = pane.area:Group("Preços")
    BuildPrices(pane, pane.priceSec)

    pane.words = {}
    for i, k in ipairs(KINDS) do
        local sec = pane.area:Group("Palavras")
        local line = sec.dock:Flow(10)
        sec.name = k[2]
        sec.common = P.Cell(line, function(c)
            return Kit.Check(c, "Usar a lista pronta", function() return List(P.Opt("answers.common"))[k[1]] ~= false end, function(v)
                local all = NS.Copy(List(P.Opt("answers.common")))
                all[k[1]] = v
                P.SetOpt("answers.common", all)
            end, k[3])
        end)
        P.Label(line, k[3])
        sec.chips = WordChips(sec, "answers.words", k[1])
        pane.words[i] = sec
    end
end

function asks.refresh(pane)
    for _, c in ipairs(pane.checks) do c.widget:Refresh() end
    pane.delay:Refresh()
    ReadAnswer(pane)
    Fill(pane.std, P.Opt("answers.stdPrice"))
    local rows = {}
    for id, own in pairs(List(P.Opt("answers.prices"))) do
        if Num(id) and type(own) == "table" then rows[#rows + 1] = { id = id, name = Enchant(id), text = Str(own.text) or "", charge = own.charge ~= false } end
    end
    sort(rows, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
    pane.prices:SetAll(rows, 22, true)
    pane.chargeBox.widget:Refresh()
    for _, sec in ipairs(pane.words) do
        sec:SetTitle(NS.T("Palavras: %s", NS.T(sec.name)))
        sec.common.widget:Refresh()
        sec.chips:Refresh()
    end
    pane.area:Layout()
end

-------------------------------------------------------------------------------
-- Palavras
-------------------------------------------------------------------------------
local words = { key = "palavras", label = "Palavras", tip = "O que vira pedido, o que convida e o que é ignorado no chat" }
local LISTS = {
    { "trigger", "Gatilhos: isto parece um pedido", "Uma destas palavras no começo de uma palavra da frase já conta como pedido de encantamento.", "gatilho" },
    { "invite", "Convite: quem sussurrar isto é convidado", "Vale a palavra inteira. O convite sai mesmo que a frase não peça nada.", "convite" },
    { "filter", "Filtros: frases com isto são ignoradas", "Também valem para o nome do encantamento.", "filtro" },
}

local function Problems(list)
    local bad = List(list)
    if #bad == 0 then return "" end
    local out = {}
    for i, p in ipairs(bad) do out[i] = NS.T("%s: %s", tostring(p.word), tostring(p.problem)) end
    return concat(out, "\n")
end

local function ListGroup(pane, def)
    local Kit = NS.Kit
    local key, kind = def[1], def[4]
    local sec = pane.area:Group(def[2])
    local dock = sec.dock
    dock:Put(dock:Note(11, "dim"), def[3])
    local function Save(value) dock:Put(sec.bad, Problems(Do("Chat", "SetWords", key, value)), "red") end
    sec.chips = dock:Add(Kit.Chips(dock, max(100, dock:GetWidth()), {
        items = function()
            local out = {}
            for i, w in ipairs(List(Do("Chat", "Words", key))) do
                local fine, why = Do("Match", "Compile", w, kind)
                out[i] = { key = w, label = w, bad = not fine, tip = not fine and why or nil }
            end
            return out
        end,
        onRemove = function(w)
            local keep = {}
            for _, x in ipairs(List(Do("Chat", "Words", key))) do if x ~= w then keep[#keep + 1] = x end end
            Save(keep)
        end,
        onAdd = function(text)
            local all = NS.Copy(List(Do("Chat", "Words", key)))
            for piece in text:gmatch("[^,]+") do all[#all + 1] = P.Trim(piece) end
            Save(all)
        end,
        placeholder = "Outra...",
    }), true)
    sec.bad = dock:Note(12, "red")
    if key == "filter" then
        local flow = dock:Flow(4)
        sec.ideas, sec.ideaLabel = flow, P.Label(flow, "Sugestões:")
        for _, w in ipairs(List(Do("Chat", "Suggested", key))) do
            local b = flow:Add(Kit.Button(flow, "+ " .. w, nil, 20, function()
                local all = NS.Copy(List(Do("Chat", "Words", key)))
                all[#all + 1] = w
                Save(all)
            end, "Cuidado: também pode esconder clientes de verdade", "quiet"))
            b.word = w
        end
    end
    sec.box = MultiBox(dock, { lines = 4, placeholder = "Palavras separadas por vírgula" }, pane.area)
    sec.box:Hide()
    local act = dock:Flow(6)
    sec.act = act
    sec.edit = act:Add(Kit.Button(act, "Editar como texto", nil, 22, function()
        if sec.box:IsShown() then
            Save(sec.box:GetText())
            dock:Show1(sec.box, false)
            sec.edit:SetLabel("Editar como texto")
        else
            sec.box:SetValue(concat(List(Do("Chat", "Words", key)), ", "))
            dock:Show1(sec.box, true)
            sec.edit:SetLabel("Gravar o texto")
        end
        act:Layout()
    end, "A lista inteira numa caixa, para colar ou apagar várias de uma vez"))
    act:Add(Kit.Button(act, "Restaurar", nil, 22, function()
        NS.Confirm(NS.T("Voltar esta lista às palavras de fábrica? As suas saem."), function() Do("Chat", "ResetWords", key) end)
    end, "Volta à lista que veio com o addon. Pergunta antes."))
    sec.key = key
    return sec
end

local GENERATED = {
    { "words.genLearned", "Aceitar o que eu sei fazer", "learned", "Frases que só podem ser um encantamento seu contam como pedido" },
    { "words.genUnlearned", "Recusar o que eu não aprendi", "unlearned", "Pedido claro de algo que você não faz não aparece" },
    { "words.genFav", "Gatilho para cada favorita", "fav", "O nome de uma favorita já basta, mesmo sem outra palavra" },
    { "words.genCity", "Recusar quem está em outra cidade" },
    { "words.genLinks", "Recusar quem mostra link de profissão", nil, "Costuma ser outro encantador anunciando" },
}

local function GeneratedText(which)
    local g = List(List(Do("Match", "Generated"))[which])
    if which ~= "fav" then return concat(List(g.phrases), "\n"), #List(g.phrases) end
    local out, n = {}, 0
    for id, phrases in pairs(g) do
        n = n + #List(phrases)
        out[#out + 1] = Enchant(id) .. ": " .. concat(List(phrases), ", ")
    end
    sort(out)
    return concat(out, "\n"), n
end

local function BuildGenerated(pane)
    local Kit = NS.Kit
    local sec = pane.area:Group("Listas automáticas")
    pane.gen = { rows = {} }
    sec.dock:Put(sec.dock:Note(11, "dim"), "Feitas sozinhas com as suas receitas. Não dá para editar, só ligar e desligar.")
    for i, g in ipairs(GENERATED) do
        local row = sec.dock:Flow(10)
        row.check = P.CheckCell(row, g[2], g[1], g[4])
        if g[3] then
            row.count = P.Label(row, "")
            row.see = row:Add(Kit.Button(row, "Ver", nil, 20, function()
                Kit.CopyBox(NS.T(g[2]), (GeneratedText(g[3])))
            end, "Mostra a lista toda"))
            row.which = g[3]
        end
        pane.gen.rows[i] = row
    end
end

local function SpecificBad(r)
    if Do("Prof", "Learned", r.id) ~= true then return "você não aprendeu este encantamento" end
    for _, w in ipairs(List(r.words)) do
        local fine, why = Do("Match", "Compile", w, "gatilho")
        if not fine then return Str(why) or "não dá para ler esta palavra" end
    end
    if #List(r.words) == 0 then return "falta a palavra" end
end

local function EditSpecific(pane, i, r)
    pane.specAt = i
    pane.specOf:Pick(r and r.id)
    pane.specWords:SetValue(r and concat(List(r.words), ", ") or nil)
    pane.specText:SetValue(r and r.text or nil)
    pane.specSave:SetLabel(i and "Gravar" or "Adicionar")
end

local function BuildSpecific(pane)
    local Kit = NS.Kit
    local sec = pane.area:Group("Gatilhos de um encantamento")
    local dock = sec.dock
    pane.spec = sec
    dock:Put(dock:Note(11, "dim"), "Quem escrever uma destas palavras quer este encantamento. O texto é a resposta; vazio usa o texto padrão.")
    pane.specList = dock:Add(Kit.List(dock, {
        width = 800, height = 60,
        columns = {
            { key = "name", label = "Encantamento", width = 210 },
            { key = "words", label = "Palavras", width = 180, color = "accent" },
            { key = "text", label = "Resposta", flex = true, minWidth = 100, color = "dim" },
            { key = "x", label = "", width = 20 },
        },
        rowHeight = 22, empty = "Nenhum ainda.",
        isSelected = function(r) return r.i == pane.specAt end,
        makeRow = function(row)
            row.x = Kit.IconButton(row, "trash", 18, "Remover: clique duas vezes, com calma", function(self)
                local r = row.item
                if not r then return end
                Kit.Ask(self, NS.T("Remover %s? Clique de novo.", r.name), 4, function()
                    Do("Chat", "RemoveSpecific", r.i)
                    EditSpecific(pane)
                end)
            end)
            row:Place(row.x, "x")
        end,
        onClick = function(r) EditSpecific(pane, r.i, r) end,
        draw = function(row, r)
            local c = row.cells
            if r.bad then for _, k in ipairs({ "name", "words", "text" }) do c[k]:SetColor("red") end end
            c.name:SetText(r.name)
            c.words:SetText(concat(r.words, ", "))
            c.text:SetText(r.bad and NS.T(r.bad) or r.text ~= "" and r.text or "texto padrão")
        end,
    }), true)
    P.FullList(pane.specList, pane.area)
    local bar = dock:Flow(6)
    pane.specOf = EnchantBox(bar, 200, true)
    pane.specWords = bar:Add(Kit.EditBox(bar, 180, 24, { placeholder = "Palavras" }))
    pane.specText = bar:Add(Kit.EditBox(bar, 260, 24, { placeholder = "Resposta (vazio = padrão)", maxLetters = TEXT_MAX }))
    pane.specSave = bar:Add(Kit.Button(bar, "Adicionar", nil, 24, function()
        local list = {}
        for w in pane.specWords:GetText():gmatch("[^,]+") do list[#list + 1] = P.Trim(w) end
        local good, why = Do("Chat", "SaveSpecific", pane.specAt, { id = pane.specOf.id, text = P.Trim(pane.specText:GetText()), words = list })
        if P.Tell(good, why, why or "Gatilho gravado") then EditSpecific(pane) end
    end, "Grava este gatilho"))
    bar:Add(Kit.Button(bar, "Novo", nil, 24, function() EditSpecific(pane) end, "Limpa as caixas para escrever outro"))
end

local function BuildPeople(pane)
    local Kit = NS.Kit
    local sec = pane.area:Group("Jogadores ignorados")
    pane.people = sec
    local dock = sec.dock
    dock:Put(dock:Note(11, "dim"), "Nomes separados por vírgula. Nada do que eles escrevem vira pedido ou resposta.")
    pane.ignored = MultiBox(dock, { lines = 2, placeholder = "Ninguém ignorado" }, pane.area)
    local bar = dock:Flow(10)
    bar:Add(Kit.Button(bar, "Gravar nomes", nil, 24, function()
        local n = Do("People", "SetIgnoredText", pane.ignored:GetText())
        pane.ignored:ClearFocus()
        NS.Kit.Toast(NS.T("%d nomes na lista", Num(n) or 0), "ok")
        Refresh()
    end, "Troca a lista pelo que está escrito"))
    pane.permanent = P.CheckCell(bar, "O botão Ignorar vale para sempre", "people.permanent", "Desligado: vale até sair do jogo")
    pane.temp = P.Label(bar, "")
    pane.clearTemp = bar:Add(Kit.Button(bar, "Perdoar os de hoje", nil, 24, function() Do("People", "ClearTemp") end, "Tira os ignorados só até sair do jogo"))
end

local function SaveAliases(map)
    P.SetOpt("words.aliases", map)
    Do("Match", "Rebuild")
end

local function BuildAliases(pane)
    local Kit = NS.Kit
    local sec = pane.area:Group("Meu dicionário")
    sec.dock:Put(sec.dock:Note(11, "dim"), "Ensine uma gíria: escreva palavra = o que ela quer dizer. Exemplo: sader = crusader")
    pane.aliases = sec.dock:Add(Kit.Chips(sec.dock, max(100, sec.dock:GetWidth()), {
        items = function()
            local out = {}
            for k, v in pairs(List(P.Opt("words.aliases"))) do if Str(k) and Str(v) then out[#out + 1] = { key = k, label = k .. " = " .. v } end end
            sort(out, function(a, b) return a.key < b.key end)
            return out
        end,
        onRemove = function(k)
            local map = NS.Copy(List(P.Opt("words.aliases")))
            map[k] = nil
            SaveAliases(map)
        end,
        onAdd = function(text)
            local from, to = text:match("^([^=]+)=(.+)$")
            from, to = P.Lower(P.Trim(from)), P.Lower(P.Trim(to))
            if from == "" or to == "" or #from > 60 or #to > 60 then
                P.Tell(false, "escreva assim: sader = crusader")
                return false
            end
            local map = NS.Copy(List(P.Opt("words.aliases")))
            map[from] = to
            SaveAliases(map)
        end,
        placeholder = "a = b",
    }), true)
end

function words.build(pane)
    pane.area = P.Column(pane)
    pane.area:ClearAllPoints()
    pane.area:SetAllPoints(pane)
    pane.lists = {}
    for i, def in ipairs(LISTS) do pane.lists[i] = ListGroup(pane, def) end
    BuildGenerated(pane)
    BuildSpecific(pane)
    BuildPeople(pane)
    BuildAliases(pane)
    local help = pane.area:Group("Como escrever uma palavra")
    help.dock:Put(help.dock:Note(12, "text"), "ench  pega qualquer texto com ench\n[all]  só a palavra inteira\nlf*ench  qualquer coisa no meio\n#g  um número antes do g\n^wts  só no começo da frase\nmats$  só no fim da frase\n%#  o símbolo depois de % vale como letra")
end

function words.refresh(pane)
    for _, sec in ipairs(pane.lists) do
        sec.box:Fit()
        sec.chips:Refresh()
        sec.note:SetText(tostring(#List(Do("Chat", "Words", sec.key))))
        if sec.ideas then
            local have, any = {}, false
            for _, w in ipairs(List(Do("Chat", "Words", sec.key))) do have[P.Lower(w)] = true end
            for _, b in ipairs(sec.ideas.items) do
                if b.word then
                    b:SetShown(not have[b.word])
                    any = any or not have[b.word]
                end
            end
            sec.ideaLabel:SetShown(any)
            sec.ideas:Layout()
        end
    end
    for _, row in ipairs(pane.gen.rows) do
        row.check.widget:Refresh()
        if row.which then
            local _, n = GeneratedText(row.which)
            row.count:SetText(NS.T("%d frases", n))
            row.see:SetEnabled(n > 0)
        end
    end
    local rows, broken = {}, 0
    for i, r in ipairs(List(Do("Chat", "Specific"))) do
        rows[i] = { i = i, id = r.id, name = Enchant(r.id), text = Str(r.text) or "", words = List(r.words), bad = SpecificBad(r) }
        if rows[i].bad then broken = broken + 1 end
    end
    if pane.specAt and not rows[pane.specAt] then EditSpecific(pane) end
    pane.specList:SetAll(rows, 22, true)
    pane.spec.note:SetText(broken > 0 and Red(NS.T("%d com problema", broken)) or "")
    pane.ignored:Fit()
    Fill(pane.ignored, Do("People", "IgnoredText"))
    pane.permanent.widget:Refresh()
    local temp = 0
    for _, r in ipairs(List(Do("People", "IgnoredList"))) do if r.source == "temporario" then temp = temp + 1 end end
    pane.temp:SetText(temp > 0 and NS.T("%d só até sair do jogo", temp) or "")
    pane.temp:SetShown(temp > 0)
    pane.clearTemp:SetShown(temp > 0)
    pane.clearTemp:GetParent():Layout()
    pane.aliases:Refresh()
    pane.area:Layout()
end

-------------------------------------------------------------------------------
-- Testar
-------------------------------------------------------------------------------
local try = { key = "testar", label = "Testar", tip = "Veja como o addon entende uma frase, sem mandar nada" }
local source = "chTrade"
local HOW = { link = "link", nome = "pelo nome", valor = "pelo valor", atributo = "pelo atributo", solto = "por aproximação", gatilho = "por gatilho seu" }

-- Pinta na frase as palavras que pegaram. Busca simples: a palavra do jogador
-- nunca vira padrao de Lua aqui.
local function Highlight(text, verdict)
    local low, marks = P.Lower(text), {}
    local function Mark(list, color)
        for _, hit in ipairs(List(list)) do
            local word = P.Lower(P.Trim((tostring(hit.word or ""):gsub("[%[%]%*#%^%$%%]", " "))))
            local from, to
            if word ~= "" then from, to = low:find(word, 1, true) end
            if from then marks[#marks + 1] = { from, to, color } end
        end
    end
    Mark(verdict.filters, "red")
    Mark(verdict.triggers, "green")
    sort(marks, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] > b[2] end)
    local out, at = {}, 1
    for _, m in ipairs(marks) do
        if m[1] >= at then
            out[#out + 1] = text:sub(at, m[1] - 1):gsub("|", "||")
            out[#out + 1] = NS.Kit.Hex(m[3]) .. text:sub(m[1], m[2]):gsub("|", "||") .. "|r"
            at = m[2] + 1
        end
    end
    out[#out + 1] = text:sub(at):gsub("|", "||")
    return concat(out)
end

local function Names(ids, how)
    local out = {}
    for i, id in ipairs(List(ids)) do
        out[i] = Enchant(id) .. (how and HOW[how[id]] and " (" .. NS.T(HOW[how[id]]) .. ")" or "")
    end
    return concat(out, ", ")
end

local function HitWords(list)
    local out, seen = {}, {}
    for _, h in ipairs(List(list)) do
        local w = Str(h.word)
        if w and not seen[w] then
            seen[w] = true
            out[#out + 1] = w .. (h.where == "nome" and " " .. NS.T("(no nome do encantamento)") or "")
        end
    end
    return concat(out, ", ")
end

-- O que sairia daqui, em linhas.
local function WouldSend(v, text, medium)
    local out = {}
    local function Add(lines) for _, l in ipairs(List(lines)) do if Str(l) then out[#out + 1] = l end end end
    if medium == "whisper" and text:find("^[ \t]*!") then
        local want = P.Lower(P.Trim(text))
        for _, c in ipairs(List(Do("Answers", "Commands"))) do
            if c.cmd == want then Add({ c.reply }) return out end
        end
        local ids = List(Do("Match", "Resolve", (want:gsub("^!", ""))))
        if #ids == 1 then Add(Do("Msg", "Preview", "cmdMats", nil, { enchant = ids[1], mats = List(List(Do("Prof", "Get", ids[1])).reagents) })) end
        return out
    end
    if v.wouldInvite and P.Opt("svc.inviteWhisper") ~= false then
        local own = type(v.specific) == "table" and Str(v.specific.text)
        local key = v.specific and "specific" or "invite"
        Add(Do("Msg", "Preview", key, own, { name = v.author, enchant = v.specific and v.specific.id or nil }))
    end
    if medium and P.Opt("answers.on") then
        local r = List(Do("Answers", "Read", text, medium, v.author))
        if r.reply then Add(r.lines) end
    end
    return out
end

local function Explain(text, name)
    local v = Do("Chat", "Evaluate", text, name, source, { all = true, test = true })
    if type(v) ~= "table" then return {} end
    local rows, read = {}, List(v.read)
    local function Row(label, value, color) if value and value ~= "" then rows[#rows + 1] = { label = label, text = value, color = color } end end
    if v.kind == "mago" then Row("Resultado", NS.T("Vira um pedido de mago."), "green")
    elseif v.pass then Row("Resultado", NS.T("Vira um pedido."), "green")
    elseif v.kind == "convite" then Row("Resultado", NS.T("Não vira pedido, mas a palavra de convite convida a pessoa."), "green")
    else Row("Resultado", NS.T("Não vira pedido: %s.", tostring(Do("Chat", "ReasonText", v) or "?")), "red") end
    Row("Frase", Highlight(P.Plain(text), v))
    Row("O que entendi", Names(read.ids, List(read.how)), "accent")
    Row("Talvez", Names(read.maybe), "text")
    Row("Não aprendi", Names(read.unlearned), "dim")
    local slots = {}
    for slot in pairs(List(read.slots)) do slots[#slots + 1] = tostring(Do("Vocab", "SlotLabel", slot) or slot) end
    sort(slots)
    Row("Peças citadas", concat(slots, ", "))
    Row("Gatilhos que pegaram", HitWords(v.triggers), "green")
    Row("Filtros que pegaram", HitWords(v.filters), "red")
    if v.pass or v.kind == "convite" then
        Row("Convite", v.wouldInvite and NS.T("Convidaria sozinho.") or NS.T("Não convida sozinho: %s.", Str(v.inviteReason) or NS.T("convite automático desligado")),
            v.wouldInvite and "green" or "dim")
    end
    local medium = ({ chWhisper = "whisper", party = "party", guild = "guild" })[source]
    local lines = WouldSend(v, text, medium)
    Row("Mandaria", #lines > 0 and P.Ink(concat(lines, "\n")) or NS.T("nada"), #lines > 0 and "accent" or "dim")
    return rows
end

local function RunTest(pane)
    local text = P.Trim(pane.text:GetText())
    local name = P.Trim(pane.name:GetText())
    pane.asked = text ~= ""
    if text == "" then
        P.Tell(false, "escreva uma frase")
    else
        pane.list:SetItems(Explain(text, name ~= "" and name or "Ana Maria"))
    end
    pane.blank:SetShown(not pane.asked)
end

function try.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(8)
    pane.name = bar:Add(Kit.EditBox(bar, 140, 24, { placeholder = "Ana Maria", maxLetters = 48, onEnter = function() RunTest(pane) end }))
    pane.source = bar:Add(Kit.Dropdown(bar, 160, function()
        local out = {}
        for i, s in ipairs(List(Do("Chat", "Sources"))) do out[i] = { value = s.key, label = s.label } end
        return out
    end, function() return source end, function(v)
        source = v
        if pane.asked then RunTest(pane) end
    end, "Onde a frase foi escrita"))
    pane.text = top:Add(Kit.EditBox(top, 500, 26, { placeholder = "Cole ou escreva a frase, por exemplo: lf enchanter crusader pst", onEnter = function() RunTest(pane) end }), true)
    local act = top:Flow(8)
    pane.go = act:Add(Kit.Button(act, "Testar", 110, 26, function() RunTest(pane) end, "Não manda nada para ninguém", "primary"))
    local list
    list = Kit.List(pane, {
        columns = { { key = "label", width = 160, color = "gold", top = 7 }, { key = "text", flex = true, wrap = true, top = 7, size = 13 } },
        rowHeight = function(r)
            return max(Kit.TextHeight("A", 13, 100), Kit.TextHeight(r.text, 13, list and list:ColumnWidth("text") or 400)) + 14
        end,
        empty = "",
        onEnter = function() end,
        draw = function(row, r)
            row.cells.label:SetText(r.label)
            row.cells.text:SetColor(r.color or "text")
            row.cells.text:SetText(r.text)
        end,
    })
    pane.list = P.Between(list, pane, top)
    pane.blank = P.Blank(pane.list.view)
end

function try.refresh(pane)
    pane.source:Refresh()
    if pane.asked and P.Trim(pane.text:GetText()) ~= "" then return RunTest(pane) end
    pane.list:SetItems({})
    pane.blank:Set("Escreva uma frase do chat e eu digo se ela vira pedido, o que entendi e o que mandaria.", "Usar um exemplo", function()
        pane.text:SetValue("lf enchanter for crusader and 9 stam to bracer, have mats")
        RunTest(pane)
    end)
end
function try.arg(pane, text)
    pane.text:SetValue(Str(text))
    pane.asked = Str(text) ~= nil
end

-------------------------------------------------------------------------------
P.Pages(Page, "mensagens", { texts, ads, cmds, asks, words, try })
P.Follow(Page, { "MENSAGENS", "OPCAO", "RECEITAS", "IDIOMA", "TEMA", "TRABALHO" })

function Page.Card()
    return { title = NS.T("Mensagens"), lines = {
        NS.T("O que vai para outros jogadores sai em inglês; aqui você muda cada texto."),
        NS.T("As palavras entre chaves, como {name}, viram o valor na hora de mandar."),
        NS.T("Em Testar você escreve uma frase e vê como eu entendo, sem mandar nada."),
    } }
end

NS.Locale.Add({
    ["Palavra"] = "Word", ["responde"] = "answers", ["Um texto meu (escrito abaixo)"] = "My own text (written below)", ["Texto da resposta. [12345] vira o link do item."] = "Answer text. [12345] becomes the item link.",
    ["Escolha o encantamento: a resposta manda os materiais dele e o seu preço."] = "Pick the enchant: the answer sends its materials and your price.",
    ["Meu preço"] = "My price", ["Quanto você cobra por este encantamento. Vale na hora."] = "What you charge for this enchant. Takes effect at once.", ["Os outros que você aprendeu"] = "The others you have learned",
    ["Mais procurados que você aprendeu: já respondem sozinhos"] = "Most wanted you have learned: they already answer",
    ["ou um texto seu"] = "or your own text", ["Preço: 5g"] = "Price: 5g", 
    ["Cada material sai com link numa linha, e o seu preço no fim"] = "Each material goes out as a link on its own line, with your price at the end",
    ["Responder sozinho quando alguém sussurrar os seus comandos?"] = "Answer by itself when someone whispers your commands?",
    ["Com encantamento: responde os materiais, um por linha, e o seu preço. Sem ele: responde o seu texto ([12345] vira o link do item)."] = "With an enchant: answers the materials, one per line, and your price. Without: answers your text ([12345] becomes the item link).",
    ["Mensagens"] = "Messages", ["Encantamento"] = "Enchant",
    ["cabem mais %d"] = "%d left", ["sai em mais de uma linha (%d letras)"] = "goes out in more than one line (%d letters)", ["passou %d"] = "%d over",
    ["Sussurrar depois do convite"] = "Whisper after the invite", ["Dar boas-vindas no grupo"] = "Welcome them in the group",
    ["Boas-vindas por sussurro"] = "Welcome by whisper", ["Também para quem convidei à mão"] = "Also for people I invited by hand",
    ["Um material por linha"] = "One material per line", ["Materiais sempre por sussurro"] = "Materials always by whisper",
    ["Materiais sem link"] = "Materials without links", ["Encantamentos sem link"] = "Enchants without links", ["Tudo em minúsculas"] = "All lower case",
    ["Pôr o meu livro na saudação"] = "Add my recipe book to the greeting", ["Responder aos comandos com !"] = "Answer ! commands",
    ["Responder perguntas sozinho"] = "Answer questions by itself", ["Agradecer quando pagarem"] = "Say thanks when they pay",
    ["Valor curto (12g 50s)"] = "Short amounts (12g 50s)", ["Convidar sozinho para portal"] = "Invite by itself for portals",
    ["Convidar sozinho para comida"] = "Invite by itself for food", ["Montar o anúncio pelas favoritas"] = "Build the ad from my favourites",
    ["Textos"] = "Texts", ["O que o addon escreve para os outros jogadores"] = "What the add-on writes to other players",
    ["desligada"] = "off", ["Vazio: esta mensagem não é enviada."] = "Empty: this message is not sent.", ["sai em %d linhas"] = "goes out in %d lines",
    ["mensagem desligada"] = "message switched off",
    ["Nome do cliente"] = "Customer's name", ["Link do meu livro de Encantamento"] = "Link to my Enchanting book", ["Link do 2º livro"] = "Link to the 2nd book",
    ["Link do 3º livro"] = "Link to the 3rd book", ["Cidade em que estou"] = "The city I'm in", ["Lugar exato em que estou"] = "The exact place I'm in",
    ["Marca no mapa"] = "Map pin", ["Este pedaço só vai se ele ainda não disse o que quer"] = "This part is only sent if they haven't said what they want",
    ["Lista de materiais"] = "List of materials", ["O que ainda falta"] = "What is still missing", ["O que já chegou"] = "What has arrived",
    ["Lista do pedido"] = "The order's list", ["Valor recebido"] = "Amount received", ["O seu preço"] = "Your price", ["Cidade em que ele está"] = "The city they are in",
    ["Lista de encantamentos"] = "List of enchants", ["Quantos ficaram de fora"] = "How many were left out", ["Destino do portal"] = "Portal destination",
    ["Comida ou água"] = "Food or water", ["Lista montada pelas favoritas"] = "List built from your favourites",
    ["Padrão"] = "Default", ["Volta ao texto que veio com o addon"] = "Goes back to the text that came with the add-on",
    ["Mandar teste para mim"] = "Send me a test", ["Sussurra para você mesmo, com valores de exemplo"] = "Whispers yourself, with sample values",
    ["Quando: %s"] = "When: %s", ["Não consegui ler os textos."] = "Couldn't read the texts.", ["Tentar de novo"] = "Try again",
    ["Anúncio"] = "Advertisement", ["O texto e os canais do seu anúncio"] = "The text and channels of your advert", ["Texto"] = "Text",
    ["Montar pelas favoritas"] = "Build from favourites", ["A lista das suas receitas favoritas, as mais fortes primeiro"] = "The list of your favourite recipes, strongest first",
    ["Começar com LFW"] = "Start with LFW", ["Atualizar a lista sozinho"] = "Keep the list updated",
    ["Quando as favoritas mudam, a parte {lista} do seu texto muda junto"] = "When your favourites change, the {lista} part of your text changes too",
    ["Sai assim"] = "It goes out like this", ["Pôr na caixa de chat"] = "Put in the chat box",
    ["Abre a caixa de chat com o texto, para você mandar onde quiser"] = "Opens the chat box with the text, so you can send it anywhere",
    ["Repetir após"] = "Repeat after", ["segundos"] = "seconds",
    ["Tecla: próximo canal"] = "Key: next channel", ["Tecla: Comércio"] = "Key: Trade", ["Tecla: Gritar"] = "Key: Yell",
    ["Anunciar no próximo"] = "Post to the next", ["Anúncio enviado"] = "Advert sent",
    ["Um clique, um canal: o primeiro marcado que já pode repetir"] = "One click, one channel: the first ticked one that is ready",
    ["Criar macro"] = "Create macro", ["Cria a macro Enc Anúncio: arraste para a barra e anuncie com um botão"] = "Creates the Enc Anúncio macro: drag it to your bar and post with one button",
    ["Nenhum canal."] = "No channels.", ["Entra na volta do botão Anunciar no próximo"] = "Included when you click Post to the next",
    ["Anunciar"] = "Advertise", ["Anuncia só aqui, agora"] = "Posts only here, right now", ["fora daqui"] = "not here", ["em %d s"] = "in %d s", ["pode"] = "ready", ["Onde"] = "Where",
    ["A lista vem das suas favoritas. Aqui você escreve o que vai depois dela:"] = "The list comes from your favourites. Here you write what goes after it:",
    ["Nenhuma favorita disponível: vale o texto escrito aqui."] = "No favourite available: the text written here is used.",
    ["Escreva o anúncio. {lista} vira a lista das suas favoritas:"] = "Write the advert. {lista} becomes the list of your favourites:",
    ["Anúncio vazio."] = "Empty advert.", ["Não coube tudo: %d ficaram de fora."] = "It didn't all fit: %d were left out.",
    ["Ainda sem o link do livro: abra a janela de Encantamento uma vez."] = "No book link yet: open the Enchanting window once.",
    ["Comandos !"] = "! commands", ["O que o addon responde quando sussurram !algo"] = "What the add-on answers when someone whispers !something",
    ["Gravar"] = "Save", ["Adicionar"] = "Add", ["nenhuma linha boa para importar"] = "no good line to import", ["%d comandos importados"] = "%d commands imported",
    ["Trocar todos os seus comandos pelos desta lista?"] = "Replace all your commands with the ones on this list?",
    ["Responder comandos por sussurro"] = "Answer commands by whisper", ["Quem sussurrar !crusader recebe os materiais"] = "Whoever whispers !crusader gets the materials",
    ["Também em grupo e guilda"] = "Also in party and guild", ["Também os que eu mandar"] = "Also the ones I send",
    ["Você sussurra !book para alguém e a resposta vai para a pessoa"] = "You whisper !book to someone and the answer goes to them",
    ["!comando"] = "!command", ["Resposta. [12345] vira o link do item."] = "Answer. [12345] becomes the item's link.", ["Comando gravado"] = "Command saved",
    ["Grava este comando"] = "Saves this command", ["Novo"] = "New", ["Limpa as caixas para escrever outro"] = "Clears the boxes to write another",
    ["Uma linha para cada: !comando,resposta"] = "One line each: !command,answer", ["Juntar aos meus"] = "Add to mine", ["Mantém os que você já tem"] = "Keeps the ones you have",
    ["Trocar todos"] = "Replace all", ["Apaga os seus e fica só com estes. Pergunta antes."] = "Deletes yours and keeps only these. Asks first.",
    ["Importar"] = "Import", ["Cola uma lista de comandos"] = "Paste a list of commands", ["Exportar"] = "Export", ["Meus comandos"] = "My commands",
    ["Abre a lista em texto, para copiar"] = "Opens the list as text, ready to copy", ["Restaurar os de fábrica"] = "Restore the originals",
    ["Voltar !help, !book e !info ao texto original? Os seus outros comandos ficam."] = "Put !help, !book and !info back to the original text? Your other commands stay.",
    ["Só os que vieram com o addon. Pergunta antes."] = "Only the ones that came with the add-on. Asks first.",
    ["Comando"] = "Command", ["Resposta"] = "Answer", ["Letras"] = "Letters", ["Acima de 255 a resposta sai em mais de uma linha"] = "Above 255 the answer goes out in more than one line",
    ["Remover: clique duas vezes, com calma"] = "Remove: click twice, slowly", ["Remover %s? Clique de novo."] = "Remove %s? Click again.",
    ["Nenhum comando. Escreva um embaixo, ou volte com os de fábrica."] = "No commands. Write one below, or bring back the originals.", ["Pôr os de fábrica"] = "Bring back the originals",
    ["Perguntas"] = "Questions", ["Responder sozinho a quanto custa, quais materiais, você faz"] = "Answer how much, which materials and can you do it by itself",
    ["Preço"] = "Price", ["Quanto custa, price, how much..."] = "Price, how much, cost...", ["Materiais"] = "Materials", ["Quais materiais, mats, what do I need..."] = "Mats, materials, what do I need...",
    ["Você faz?"] = "Can you?", ["Can you, do you have..."] = "Can you, do you have...",
    ["pergunta de preço"] = "price question", ["pergunta de materiais"] = "materials question", ["pergunta se você faz"] = "asks if you can do it",
    ["nada escrito"] = "nothing written", ["é um comando com !"] = "it's a ! command", ["pergunta de outra coisa"] = "it asks about something else",
    ["parece uma mensagem do próprio addon"] = "it looks like one of the add-on's own messages", ["não parece uma pergunta"] = "it doesn't look like a question",
    ["não achei o encantamento"] = "I couldn't find the enchant", ["este encantamento está desligado"] = "this enchant is turned off",
    ["este encantamento está oculto"] = "this enchant is hidden", ["o texto desta resposta está vazio"] = "the text of this answer is empty",
    ["Outra..."] = "Another...", ["Escreva a frase como um cliente escreveria."] = "Write the sentence the way a customer would.",
    ["(não aprendi)"] = "(not learned)", ["Entendi: %s."] = "Understood: %s.", ["Resposta: %s"] = "Answer: %s", ["Não respondo: %s."] = "I don't answer: %s.",
    ["Preço padrão"] = "Standard price", ["Ex.: 1g"] = "E.g. 1g", ["vale para o que não está na tabela; vazio = sem preço"] = "used for what is not in the table; empty = no price",
    ["Nenhum preço próprio ainda."] = "No price of your own yet.", ["Tirar este preço"] = "Remove this price", ["não cobrar"] = "don't charge", ["Ex.: 5g"] = "E.g. 5g",
    ["Cobrar"] = "Charge", ["Desligado: a resposta diz que não tem preço fixo"] = "Off: the answer says there is no fixed price", ["Gravar preço"] = "Save price",
    ["escolha um encantamento da lista que aparece ao digitar"] = "choose an enchant from the list that shows as you type",
    ["escreva o preço, ou desligue Cobrar"] = "type the price, or turn Charge off", ["Preço gravado"] = "Price saved", ["Põe na tabela"] = "Adds it to the table",
    ["Responder"] = "Answer", ["Sussurros"] = "Whispers", ["Grupo e raide"] = "Party and raid", ["Guilda"] = "Guild", ["Sempre por sussurro"] = "Always by whisper",
    ["Desligado: responde no mesmo chat da pergunta"] = "Off: answers in the same chat as the question", ["Pôr no pedido dele"] = "Add to their order",
    ["O encantamento perguntado entra no pedido da pessoa"] = "The enchant asked about goes into the person's order", ["Convidar depois de responder"] = "Invite after answering",
    ["Esperar antes de responder"] = "Wait before answering", ["Mudar os textos das respostas"] = "Change the text of the answers", ["Abre Textos > Perguntas"] = "Opens Texts > Questions",
    ["Testar uma frase"] = "Test a sentence", ["Preços"] = "Prices", ["Palavras"] = "Words", ["Usar a lista pronta"] = "Use the ready-made list", ["Palavras: %s"] = "Words: %s",
    ["O que vira pedido, o que convida e o que é ignorado no chat"] = "What becomes an order, what invites and what is ignored in chat",
    ["Gatilhos: isto parece um pedido"] = "Triggers: this looks like a request",
    ["Uma destas palavras no começo de uma palavra da frase já conta como pedido de encantamento."] = "One of these at the start of any word in the sentence counts as an enchant request.",
    ["Convite: quem sussurrar isto é convidado"] = "Invite: whoever whispers this gets invited",
    ["Vale a palavra inteira. O convite sai mesmo que a frase não peça nada."] = "Whole words only. The invite goes out even if the sentence asks for nothing.",
    ["Filtros: frases com isto são ignoradas"] = "Filters: sentences with this are ignored", ["Também valem para o nome do encantamento."] = "They also apply to the enchant's name.",
    ["Sugestões:"] = "Suggestions:", ["Cuidado: também pode esconder clientes de verdade"] = "Careful: it may also hide real customers",
    ["Palavras separadas por vírgula"] = "Words separated by commas", ["Editar como texto"] = "Edit as text", ["Gravar o texto"] = "Save the text",
    ["A lista inteira numa caixa, para colar ou apagar várias de uma vez"] = "The whole list in one box, to paste or delete several at once", ["Restaurar"] = "Restore",
    ["Voltar esta lista às palavras de fábrica? As suas saem."] = "Put this list back to the original words? Yours are removed.",
    ["Volta à lista que veio com o addon. Pergunta antes."] = "Goes back to the list that came with the add-on. Asks first.",
    ["Aceitar o que eu sei fazer"] = "Accept what I can do", ["Frases que só podem ser um encantamento seu contam como pedido"] = "Sentences that can only be one of your enchants count as requests",
    ["Recusar o que eu não aprendi"] = "Refuse what I haven't learned", ["Pedido claro de algo que você não faz não aparece"] = "A clear request for something you can't do doesn't show up",
    ["Gatilho para cada favorita"] = "A trigger for each favourite", ["O nome de uma favorita já basta, mesmo sem outra palavra"] = "A favourite's name is enough, even with no other word",
    ["Recusar quem está em outra cidade"] = "Refuse people in another city", ["Recusar quem mostra link de profissão"] = "Refuse people showing a profession link",
    ["Costuma ser outro encantador anunciando"] = "Usually another enchanter advertising", ["Listas automáticas"] = "Automatic lists",
    ["Feitas sozinhas com as suas receitas. Não dá para editar, só ligar e desligar."] = "Built by themselves from your recipes. They can't be edited, only turned on and off.",
    ["Ver"] = "See", ["Mostra a lista toda"] = "Shows the whole list", ["você não aprendeu este encantamento"] = "you have not learned this enchant",
    ["não dá para ler esta palavra"] = "this word cannot be read", ["falta a palavra"] = "the word is missing", ["Gatilhos de um encantamento"] = "Triggers for one enchant",
    ["Quem escrever uma destas palavras quer este encantamento. O texto é a resposta; vazio usa o texto padrão."] = "Whoever writes one of these words wants this enchant. The text is the answer; empty uses the default text.",
    ["Nenhum ainda."] = "None yet.", ["texto padrão"] = "default text", ["Resposta (vazio = padrão)"] = "Answer (empty = default)",
    ["Gatilho gravado"] = "Trigger saved", ["Grava este gatilho"] = "Saves this trigger", ["Jogadores ignorados"] = "Ignored players",
    ["Nomes separados por vírgula. Nada do que eles escrevem vira pedido ou resposta."] = "Names separated by commas. Nothing they write becomes a request or an answer.",
    ["Ninguém ignorado"] = "Nobody ignored", ["Gravar nomes"] = "Save names", ["%d nomes na lista"] = "%d names on the list", ["Troca a lista pelo que está escrito"] = "Replaces the list with what is written",
    ["O botão Ignorar vale para sempre"] = "The Ignore button is permanent", ["Desligado: vale até sair do jogo"] = "Off: lasts until you leave the game",
    ["Perdoar os de hoje"] = "Forgive today's", ["Tira os ignorados só até sair do jogo"] = "Removes the ones ignored only until you leave the game",
    ["Meu dicionário"] = "My dictionary", ["Ensine uma gíria: escreva palavra = o que ela quer dizer. Exemplo: sader = crusader"] = "Teach a slang word: write word = what it means. Example: sader = crusader",
    ["escreva assim: sader = crusader"] = "write it like this: sader = crusader", ["Como escrever uma palavra"] = "How to write a word",
    ["ench  pega qualquer texto com ench\n[all]  só a palavra inteira\nlf*ench  qualquer coisa no meio\n#g  um número antes do g\n^wts  só no começo da frase\nmats$  só no fim da frase\n%#  o símbolo depois de % vale como letra"] = "ench  matches any text with ench\n[all]  only the whole word\nlf*ench  anything in between\n#g  a number before the g\n^wts  only at the start of the sentence\nmats$  only at the end of the sentence\n%#  the symbol after % counts as a letter",
    ["%d frases"] = "%d phrases", ["%d com problema"] = "%d with problems", ["%d só até sair do jogo"] = "%d only until you leave the game", ["%s: %s"] = "%s: %s", ["%d s"] = "%d s",
    ["Testar"] = "Test", ["Veja como o addon entende uma frase, sem mandar nada"] = "See how the add-on understands a sentence, without sending anything",
    ["link"] = "link", ["pelo nome"] = "by name", ["pelo valor"] = "by amount", ["pelo atributo"] = "by stat", ["por aproximação"] = "best guess", ["por gatilho seu"] = "by your trigger",
    ["(no nome do encantamento)"] = "(in the enchant's name)", ["Resultado"] = "Result", ["Vira um pedido de mago."] = "Becomes a mage request.", ["Vira um pedido."] = "Becomes a request.",
    ["Não vira pedido, mas a palavra de convite convida a pessoa."] = "Doesn't become a request, but the invite word invites the person.",
    ["Não vira pedido: %s."] = "Doesn't become a request: %s.", ["Frase"] = "Sentence", ["O que entendi"] = "What I understood", ["Talvez"] = "Maybe", ["Não aprendi"] = "Not learned",
    ["Peças citadas"] = "Slots mentioned", ["Gatilhos que pegaram"] = "Triggers that matched", ["Filtros que pegaram"] = "Filters that matched",
    ["Convidaria sozinho."] = "Would invite by itself.", ["Não convida sozinho: %s."] = "Doesn't invite by itself: %s.", ["convite automático desligado"] = "auto invite is off",
    ["Mandaria"] = "Would send", ["nada"] = "nothing", ["escreva uma frase"] = "write a sentence", ["Onde a frase foi escrita"] = "Where the sentence was written",
    ["Cole ou escreva a frase, por exemplo: lf enchanter crusader pst"] = "Paste or write the sentence, for example: lf enchanter crusader pst",
    ["Não manda nada para ninguém"] = "Sends nothing to anyone",
    ["Escreva uma frase do chat e eu digo se ela vira pedido, o que entendi e o que mandaria."] = "Write a chat sentence and I'll say whether it becomes a request, what I understood and what I would send.",
    ["Usar um exemplo"] = "Use an example",
    ["O que vai para outros jogadores sai em inglês; aqui você muda cada texto."] = "What goes to other players is in English; here you change each text.",
    ["As palavras entre chaves, como {name}, viram o valor na hora de mandar."] = "Words in braces, like {name}, become the real value when sent.",
    ["Em Testar você escreve uma frase e vê como eu entendo, sem mandar nada."] = "In Test you write a sentence and see how I understand it, without sending anything.",
})
