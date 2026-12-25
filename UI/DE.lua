-- Encantador - pagina "Desencantar" da janela principal (NS.UI.DE).
-- Quatro sub-abas: Fila, Ignorados, Meus resultados, Diario. A tela so le os
-- modulos (Queue, Guard, Learn, DE) e chama uma funcao deles por controle.
--
-- O botao seguro de desencantar NAO mora aqui: ele e da janelinha
-- (UI/QueueWindow.lua). O cartao "Proximo" abre a janelinha.
--
-- Contrato com o Main (docs/arq/TELAS-CONTRATO.md): Build, Refresh, Show, Hide,
-- Badge, OnSize, Card. Usado tambem por QueueWindow e AHTab:
--   Page.Toggles(fila, secao, defs) -> refresh()   botoes liga/desliga de opcao
--   Page.When(hora) -> "hoje 14:32" / "12/03 09:10"
--   Page.Risk(item) -> chance de perder (0..1), contra quanto (cobre) ou nil

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Page = {}
NS.UI.DE = Page

local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local concat = table.concat

local KEY = "desencantar"           -- chave da pagina em ui.sub
local FEW = 30                      -- menos que isto = "poucos dados"
local SUBS = { fila = true, ignorados = true, resultados = true, diario = true }

local Kit                           -- NS.Kit, lido ao montar
local root, tabs
local areas = {}                    -- [sub] = quadro
local builders, refreshers = {}, {}
local current                       -- sub-aba na tela

local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

-- chama um modulo; erro ou retorno que nao e tabela vira tabela vazia
local function List(fn, ...)
    local ok, v = NS.Safe(fn, ...)
    return ok and type(v) == "table" and v or {}
end

local function FontScale()
    return min(1.6, max(0.7, Num(NS.DB().ui.fontScale) or 1))
end

local function SetOption(section, key, value)
    local db = NS.DB()
    if type(db[section]) ~= "table" then db[section] = {} end
    db[section][key] = value
    NS.Emit("OPCAO", section, key)
end

local function Subs()
    local ui = NS.DB().ui
    if type(ui.sub) ~= "table" then ui.sub = {} end
    return ui.sub
end

-------------------------------------------------------------------------------
-- Pecas usadas tambem pelas outras telas de desencantar
-------------------------------------------------------------------------------
function Page.When(t)
    t = Num(t)
    if not t or t <= 0 then return "-" end
    if date("%Y%m%d", t) == date("%Y%m%d", NS.Now()) then return NS.T("hoje %s", date("%H:%M", t)) end
    return date(NS.Lang() == "en" and "%m/%d %H:%M" or "%d/%m %H:%M", t)
end
local When = Page.When

-- Troca o rotulo de um botao de largura automatica. O Kit encolhe a letra pra
-- largura antiga antes de medir a nova; largo primeiro, ele mede certo.
function Page.Label(b, text)
    if b.said == text and b.saidLang == NS.Lang() then return end
    b.said, b.saidLang = text, NS.Lang()
    b:SetWidth(900)
    b:SetLabel(text)
end
local Label = Page.Label

-- defs = { { key, rotulo, dica }, ... }
function Page.Toggles(flow, section, defs)
    local K, buttons = NS.Kit, {}
    for i, def in ipairs(defs) do
        local key = def[1]
        buttons[i] = flow:Add(K.Button(flow, def[2], nil, 22, function()
            local s = NS.DB()[section]
            SetOption(section, key, not (type(s) == "table" and s[key] == true))
        end, def[3], "quiet"))
        buttons[i].option = key
    end
    return function()
        local s = NS.DB()[section]
        for _, b in ipairs(buttons) do b:SetOn(type(s) == "table" and s[b.option] == true) end
    end, buttons
end

Page.QUALITIES = {
    { "q2", "Verdes", "Mostrar itens verdes (incomuns) na fila." },
    { "q3", "Azuis", "Mostrar itens azuis (raros) na fila." },
    { "q4", "Épicos", "Mostrar itens épicos na fila. Eles pedem confirmação." },
}

-- Comprado: chance de render menos que o preco pago. Da bolsa: chance de
-- render menos do que vender a peca.
function Page.Risk(item)
    if type(item) ~= "table" then return nil end
    local v = type(item.verdict) == "table" and item.verdict or {}
    local against = Num(item.bought) or max(Num(v.ah) or 0, Num(v.vendor) or 0)
    if against <= 0 or not item.expected or not item.expected.complete then return nil end
    local ok, loss = NS.Safe(NS.DE.Risk, item.info, against)
    return ok and Num(loss) or nil, against
end

function Page.NameOf(info, link)
    link = type(link) == "string" and link or "?"
    local name = info and info.name or link:match("%[(.-)%]") or link
    return NS.Kit.QualityHex(info and info.quality or 1) .. name .. "|r"
end

-- valor esperado de uma peca, com a cor do tema
local function ValueText(e)
    if not e or e.priced == 0 then return Kit.Hex("dim") .. NS.T("sem preço") .. "|r" end
    return Kit.Money(e.net) .. (e.complete and "" or " +?")
end
Page.ValueText = function(e)
    Kit = Kit or NS.Kit
    return ValueText(e)
end

-- texto dentro de uma fila de botoes, centrado na altura deles
local function FlowText(flow, size, color)
    local f = CreateFrame("Frame", nil, flow)
    f:SetSize(10, 24)
    f.text = NS.Kit.Text(f, size or 12, color or "text")
    f.text:SetPoint("LEFT")
    function f:Set(t)
        self.text:SetText(t)
        self:SetWidth(NS.Kit.TextWidth(self.text) + 4)
        flow:Layout()
    end
    return flow:Add(f)
end
Page.FlowText = FlowText

-- fila de controles de ponta a ponta no alto de um quadro
local function TopBar(parent)
    local bar = Kit.Flow(parent, 300, 6)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    return bar
end

local function Fill(list, above, gap)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -(gap or 8))
    list:SetPoint("BOTTOMRIGHT", above:GetParent(), "BOTTOMRIGHT")
    return list
end

local function Say(text, kind) Kit.Toast(text, kind or "ok") end

local NO_GUID = "Este cliente não identifica a peça: use Nunca."

local function GoAH()
    local tab = NS.UI.AHTab
    if tab and type(tab.Open) == "function" then return tab.Open() end
    Say("Abra a casa de leilões primeiro.", "warn")
end

-------------------------------------------------------------------------------
-- Fila
-------------------------------------------------------------------------------
local F = {}                        -- pecas da sub-aba Fila
local USE = { de = "desencantar", ah = "AH", vendor = "vendedor" }

local function UseText(v)
    if type(v) ~= "table" or not v.best then return Kit.Hex("dim") .. NS.T("sem preço") .. "|r" end
    if v.best == "de" then return Kit.Hex("green") .. NS.T("desencantar") .. "|r" end
    return Kit.Hex("amber") .. NS.T(USE[v.best]) .. " " .. NS.Money(v[v.best]) .. "|r"
end

-- avisos de um item da fila: pede confirmacao, pericia, sem preco, tabela
local function Notes(item)
    local out = {}
    if item.confirm then out[#out + 1] = NS.Guard.Reason(item.reason, item.extra) end
    if item.note then out[#out + 1] = NS.Guard.Reason(item.note, item.extra) end
    if item.uncertain then out[#out + 1] = NS.T("tabela sem fonte para este nível") end
    return out
end
Page.Notes = Notes

local function Entry(row) return { link = row.entry.link, bag = row.entry.bag, slot = row.entry.slot, guid = row.entry.guid } end

local function Skip(entry) if NS.Guard.Skip(entry) then Say("Fica para depois, nesta sessão.") end end
local function Never(info)
    if NS.Guard.Never(info.id, true) then Say(NS.T("%s: nunca desencantar. Para desfazer: Ignorados.", info.name)) end
end
local function Keep(entry)
    if NS.Guard.Keep(entry.guid, true) then Say("Peça guardada. Para desfazer: Ignorados.") else Say(NO_GUID, "warn") end
end

local function RowMenu(row, item)
    local info = item.info
    Kit.Menu(row, {
        { label = info and info.name or "?", title = true },
        { label = "Mostrar como próximo", onClick = function() NS.Queue.Select(item.key) end },
        { label = "Agora não", onClick = function() Skip(item.entry) end },
        { label = "Nunca este item", onClick = function() Never(info) end },
        { label = "Guardar esta peça", onClick = function() Keep(item.entry) end },
    })
end

-- narrow: janela pequena ou letra grande, sem "Vira" (esta no cartao ao
-- lado e na dica), pra o nome do item caber.
local function QueueList(parent, narrow)
    local columns = {
        { key = "name", label = "Item", flex = true, pad = 26, minWidth = 130 },
        { key = "ilvl", label = "Nv", width = 32, align = "RIGHT", tip = "Nível de item" },
    }
    if not narrow then
        columns[3] = { key = "yields", label = "Vira (est.)", flex = true, minWidth = 110, color = "dim",
            tip = "O material que mais sai, com a chance e a quantidade. Os outros aparecem no cartão ao lado." }
    end
    columns[#columns + 1] = { key = "value", label = "Vale (est.)", width = 78, align = "RIGHT",
        tip = "Média dos materiais pelos preços de agora, já sem a taxa da AH." }
    columns[#columns + 1] = { key = "use", label = "Melhor uso", width = 104 }
    return Kit.List(parent, {
        rowHeight = 26,
        columns = columns,
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "name")
        end,
        draw = function(row, item)
            row.icon:SetItem(item.entry.link)
            row.cells.name:SetText(Page.NameOf(item.info, item.entry.link))
            row.cells.ilvl:SetText(tostring(item.info.ilvl))
            row.cells.value:SetText(ValueText(item.expected))
            -- a comprada ja foi escolhida para desencantar: mostra quanto custou
            row.cells.use:SetText(item.bought and Kit.Hex("blue") .. NS.T("comprado %s", NS.Money(item.bought)) .. "|r" or UseText(item.verdict))
            if narrow then return end
            row.cells.yields:SetText(NS.UI.Tooltip.YieldText(item.expected, 1))
        end,
        isSelected = function(item)
            local now = NS.Queue.Current()
            return now ~= nil and now.key == item.key
        end,
        onClick = function(item, button, row)
            if button == "RightButton" then return RowMenu(row, item) end
            if not NS.Queue.Select(item.key) then Say("Espere o desencante terminar.", "warn") end
        end,
        onEnter = function(item, row)
            local extras = Notes(item)
            extras[#extras + 1] = NS.T("Clique: mostrar como próximo. Botão direito: mais opções.")
            NS.UI.Tooltip.Show(row, Entry(item), extras)
        end,
        empty = "",
    })
end

-- motivos que o jogador pode passar por cima, peca a peca
local FREE = { pulado = true, qualidade_desligada = true, nivel_alto = true, so_vinculado = true, ja_encantado = true,
    melhor_que_o_seu = true, boe = true, vale_mais_na_ah = true, vale_mais_no_vendedor = true, boe_sem_preco = true }

local function OutAction(item)
    if FREE[item.reason] then
        return "Desencantar mesmo assim", "Põe só esta peça na fila, só nesta sessão. Nada é desencantado sem o seu clique.", function()
            if not NS.Queue.Allow(item.entry.guid) and not NS.Guard.IsAllowed(item.entry.guid) then Say(NO_GUID, "warn") end
        end
    elseif item.reason == "lista_nunca" then
        return "Tirar do Nunca", "Tira este item da sua lista Nunca.", function() NS.Guard.Never(item.entry.id, false) end
    elseif item.reason == "peca_guardada" then
        return "Não guardar", "Esta peça volta a poder entrar na fila.", function() NS.Guard.Keep(item.entry.guid, false) end
    end
end

local function OutList(parent)
    return Kit.List(parent, {
        rowHeight = 26,
        columns = {
            { key = "name", flex = true, minWidth = 130, pad = 26 },
            { key = "ilvl", width = 32, align = "RIGHT" },
            { key = "why", flex = true, minWidth = 130, color = "dim" },
            { key = "act", width = 112 },
        },
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "name")
            row.act = Kit.Button(row, "", 100, 20, function()
                local _, _, run = OutAction(row.item)
                if run then run() end
            end, function()
                local _, tip = OutAction(row.item)
                return tip
            end, "quiet")
            row:Place(row.act, "act", "RIGHT")
        end,
        draw = function(row, item)
            row.icon:SetItem(item.entry.link or item.entry.id)
            row.cells.name:SetText(Page.NameOf(item.info, item.entry.link))
            row.cells.ilvl:SetText(item.info and tostring(item.info.ilvl) or "")
            row.cells.why:SetText(item.text)
            local label = OutAction(item)
            row.act:SetShown(label ~= nil)
            if label then
                local room = F.out:ColumnWidth("act")
                if FREE[item.reason] then label = "Liberar" end
                row.act:SetWidth(room)
                row.act:SetLabel(label)
            end
        end,
        onEnter = function(item, row) NS.UI.Tooltip.Show(row, Entry(item), { NS.T("Fora da fila: %s", item.text) }) end,
        empty = "",
    })
end

-- a lista certa pra largura de agora
local function PickList()
    local key = (F.main:GetWidth() or 0) < 600 * max(1, FontScale()) and "narrow" or "wide"
    if not F[key] then
        F[key] = QueueList(F.main, key == "narrow")
        F[key]:ClearAllPoints()
        F[key]:SetAllPoints(F.main)
    end
    if F.list and F.list ~= F[key] then F.list:Hide() end
    F.list = F[key]
end

-- Divide a altura entre a fila e "Fora da fila"; a de fora nunca passa de 45%.
local function SplitFila()
    if not F.main then return end
    local area = areas.fila
    local h = (area:GetHeight() or 0) - (F.bar:GetHeight() or 0) - 8
    local n, scale = #F.out:GetItems(), max(1, FontScale())
    local outH, title = 0, floor(20 * scale)
    if n > 0 and h > 60 then outH = max(26 * scale, min(n * floor(26 * scale + 0.5), h * 0.45 - title)) end
    F.outTitle:SetShown(outH > 0)
    F.out:SetShown(outH > 0)
    F.out:SetHeight(max(1, outH))
    F.main:ClearAllPoints()
    F.main:SetPoint("TOPLEFT", F.bar, "BOTTOMLEFT", 0, -8)
    if outH > 0 then
        F.main:SetPoint("BOTTOMRIGHT", F.outTitle, "TOPRIGHT", 0, 6)
    else
        F.main:SetPoint("BOTTOMRIGHT", F.card, "BOTTOMLEFT", -10, 0)
    end
end

local function FitHead()
    local h = max(36, F.name:GetStringHeight() + 2)
    if h == F.headH then return end
    F.headH = h
    F.head:SetHeight(h)
    F.col:Layout()
end

local function BuildCard(area)
    local card = Kit.Section(area, "Próximo", 240, 200)
    card:SetPoint("TOPRIGHT", F.bar, "BOTTOMRIGHT", 0, -8)
    card:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT")
    F.card = card
    -- tudo rola junto: com letra grande e janela baixa nada fica de fora
    local scroll = Kit.Scroll(card.body, 220, 100)
    scroll:SetAllPoints(card.body)
    local col = Kit.Stack(scroll.content, 7)
    col.onHeight = function(h) scroll:SetContentHeight(h) end
    F.scroll, F.col = scroll, col

    F.head = col:Add(CreateFrame("Frame", nil, scroll.content), nil, 0, true)
    F.icon = Kit.ItemIcon(F.head, 36)
    F.icon:SetPoint("TOPLEFT")
    F.icon:SetScript("OnEnter", NS.Wrap(function(self)
        local item = NS.Queue.Current()
        if item then NS.UI.Tooltip.Show(self, Entry(item), Notes(item)) end
    end))
    F.name = Kit.Text(F.head, 14, "gold"):Wrap()
    F.name:SetPoint("TOPLEFT", 44, -1)
    F.name:SetPoint("TOPRIGHT", 0, -1)
    -- o nome quebra conforme a largura, que so se sabe depois de assentar
    F.head:HookScript("OnSizeChanged", NS.Wrap(FitHead))
    F.value = col:Add(Kit.Text(scroll.content, 15, "text"):Wrap(), nil, 0, true)
    F.info = col:Add(Kit.Text(scroll.content, 12, "text"):Wrap(), 3, 0, true)
    F.gives = col:Add(Kit.Text(scroll.content, 11, "dim"):Wrap(), nil, 0, true)
    F.best = col:Add(Kit.Text(scroll.content, 12, "text"):Wrap(), nil, 0, true)
    F.note = col:Add(Kit.Text(scroll.content, 12, "amber"):Wrap(), nil, 0, true)
    F.open = col:Add(Kit.Button(scroll.content, "Desencantar...", 150, 28, function()
        local w = NS.UI.QueueWindow
        if w and type(w.Open) == "function" then w.Open(false) end
    end, { "Abre a janelinha de desencantar.", "O botão que desencanta fica lá: um clique, um item." }, "primary"), nil, 0, true)
    F.acts = col:Add(Kit.Flow(scroll.content, 200, 5), nil, 0, true)
    F.acts:Add(Kit.Button(F.acts, "Agora não", nil, 22, function()
        if not NS.Queue.Skip() then Say("Espere o desencante terminar.", "warn") end
    end, "Tira esta peça da fila até você entrar de novo no jogo.", "quiet"))
    F.acts:Add(Kit.Button(F.acts, "Nunca", nil, 22, function()
        local item = NS.Queue.Current()
        if item and NS.Queue.Never() then
            Say(NS.T("%s: nunca desencantar. Para desfazer: Ignorados.", item.info.name))
        else
            Say("Espere o desencante terminar.", "warn")
        end
    end, "Nunca propor este item. Dá para desfazer em Ignorados.", "quiet"))
    F.acts:Add(Kit.Button(F.acts, "Guardar peça", nil, 22, function()
        local item = NS.Queue.Current()
        if not item then return end
        if NS.Queue.KeepPiece() then
            Say("Peça guardada. Para desfazer: Ignorados.")
        else
            Say(item.entry.guid and "Espere o desencante terminar." or NO_GUID, "warn")
        end
    end, "Protege só esta peça, não as outras iguais.", "quiet"))
end

function builders.fila(area)
    local bar = TopBar(area)
    F.bar = bar
    F.pause = bar:Add(Kit.Button(bar, "Pausar", nil, 24, function()
        if NS.Queue.IsPaused() then NS.Queue.Resume() else NS.Queue.Pause() end
    end, "Pausa ou continua a fila. Pausada, o botão de desencantar não faz nada."))
    F.count = FlowText(bar, 13, "gold")
    F.worth = FlowText(bar, 12, "text")
    Kit.Tooltip(F.worth, "Quanto vale a fila (est.)", function()
        local _, unpriced = NS.Queue.Value()
        local out = { "Média dos materiais que devem sair, pelos preços de agora, já sem a taxa da AH." }
        local item = NS.Queue.Current()
        local source = item and NS.UI.Tooltip.ValueSource(item.expected)
        if source then out[#out + 1] = { "Preço dos materiais", source } end
        if (Num(unpriced) or 0) > 0 then out[#out + 1] = NS.T("%d itens sem preço completo", unpriced) end
        return out
    end)
    F.toggles = Page.Toggles(bar, "guard", Page.QUALITIES)
    F.orderLabel = FlowText(bar, 11, "dim")
    F.order = bar:Add(Kit.Dropdown(bar, 158, {
        { value = "seguro", label = "Seguro primeiro", tip = "Comprados primeiro, depois os de menor valor." },
        { value = "valor", label = "Maior valor", tip = "O que rende mais primeiro." },
        { value = "bolsa", label = "Ordem das bolsas" },
    }, function() return NS.DB().fila.order end, function(v) SetOption("fila", "order", v) end,
        "Em que ordem os itens são propostos. Os que pedem confirmação ficam sempre por último."))

    BuildCard(area)
    F.out = OutList(area)
    F.out:ClearAllPoints()
    F.out:SetPoint("BOTTOMLEFT")
    F.out:SetPoint("BOTTOMRIGHT", F.card, "BOTTOMLEFT", -10, 0)
    F.outTitle = Kit.Text(area, 12, "gold")
    F.outTitle:SetPoint("BOTTOMLEFT", F.out, "TOPLEFT", 2, 4)
    F.outTitle:SetPoint("BOTTOMRIGHT", F.out, "TOPRIGHT", 0, 4)
    F.main = CreateFrame("Frame", nil, area)
    F.empty = Kit.Empty(F.main, "", "Procurar barato na AH", GoAH)
    F.bar:HookScript("OnSizeChanged", NS.Wrap(SplitFila))
    area:HookScript("OnSizeChanged", NS.Wrap(SplitFila))
    -- aviso unico: sem isto o jogador acharia que os conjuntos estao protegidos
    local readable, why = NS.Guard.SetsReadable()
    if not readable then Say(why, "warn") end
end

local function DrawCard(item)
    F.card:SetWidth(max(210, min(270, floor((areas.fila:GetWidth() or 0) * 0.28))))
    F.icon:SetItem(item.entry.link)
    F.name:SetText(Page.NameOf(item.info, item.entry.link))
    FitHead()
    local info = { NS.T("nível %d", item.info.ilvl),
        item.bought and NS.T("comprado por %s", NS.Money(item.bought)) or NS.T("das suas bolsas") }
    local loss = Page.Risk(item)
    if loss then info[#info + 1] = NS.T("risco %s", NS.UI.Tooltip.Percent(loss)) end
    F.value:SetText(NS.T("Vale %s (est.)", ValueText(item.expected)))
    F.info:SetText(concat(info, " · "))
    F.gives:SetText(NS.UI.Tooltip.YieldText(item.expected))
    F.best:SetText(NS.T("Melhor uso: %s", UseText(item.verdict)))
    local notes = Notes(item)
    local state, text = NS.Queue.State()
    if state ~= "pronta" then table.insert(notes, 1, text) end
    F.note:SetText(concat(notes, "\n"))
    F.note:SetShown(#notes > 0)
    F.acts:Layout()             -- a letra mudou: os botoes mudaram de largura
    F.col:Layout()
end

-- fila vazia: o que dizer e o que oferecer
local function EmptyState(state, text)
    if state == "sem_magia" then return "Este personagem não sabe desencantar.\nAprenda Encantamento com um instrutor." end
    if state == "parada" and NS.DB().fila.on == false then
        return "A fila está desligada.", "Ligar a fila", function() SetOption("fila", "on", true) end
    end
    if state == "vazia" and text and text ~= NS.T("nada para desencantar") then return text end
    return "Nada para desencantar nas bolsas.", "Procurar barato na AH", GoAH
end

function refreshers.fila()
    local Q = NS.Queue
    local list, out, item = List(Q.List), List(Q.Out), Q.Current()
    local state, text = Q.State()
    Label(F.pause, Q.IsPaused() and "Continuar" or "Pausar")
    F.pause:SetIcon(Q.IsPaused() and "play" or "pause")
    F.pause:SetOn(Q.IsPaused())
    F.count:Set(NS.T("Fila: %d", #list))
    local net, unpriced = Q.Value()
    net = Num(net) or 0
    F.worth:SetShown(#list > 0)
    F.worth:Set(net > 0 and NS.T("vale %s (est.)", Kit.Money(net) .. ((Num(unpriced) or 0) > 0 and " +?" or ""))
        or NS.T("sem preço dos materiais"))
    F.toggles()
    F.orderLabel:Set(NS.T("Ordem:"))
    F.order:Refresh()
    F.bar:Layout()

    F.card:SetTitle("Próximo")
    F.scroll:SetShown(item ~= nil)
    if item then DrawCard(item) else F.card:SetTitle("Nada na vez") end
    F.outTitle:SetText(NS.T("Fora da fila: %d (e por quê)", #out))
    F.out:SetItems(out)
    SplitFila()
    F.out:Refresh()
    PickList()
    F.list:SetItems(list)
    F.list:SetShown(#list > 0)
    F.empty:SetShown(#list == 0)
    if #list == 0 then
        local say, label, run = EmptyState(state, text)
        F.empty:SetText(say)
        F.empty.button:SetShown(label ~= nil)
        if label then
            Label(F.empty.button, label)
            F.empty.button:SetOnClick(run)
        end
    end
end

-------------------------------------------------------------------------------
-- Ignorados
-------------------------------------------------------------------------------
local I = { which = "skip" }
local IGNORED = {
    { key = "skip", label = "Nesta sessão", tip = "Você disse Agora não. Voltam quando entrar de novo no jogo.",
        empty = "Nenhuma peça deixada para depois." },
    { key = "never", label = "Nunca", tip = "Itens que nunca entram na fila.", empty = "Sua lista Nunca está vazia." },
    { key = "keep", label = "Peças guardadas", tip = "Só aquela peça fica protegida, não as iguais.",
        empty = "Nenhuma peça guardada." },
    { key = "cant", label = "O jogo recusou", tip = "O jogo disse que estes itens não podem ser desencantados.",
        empty = "O jogo ainda não recusou nenhum item." },
}

local function Remove(row)
    if I.which == "never" then
        NS.Guard.Never(row.id, false)
    elseif I.which == "keep" then
        NS.Guard.Keep(row.guid, false)
    elseif I.which == "cant" then
        NS.Guard.Cant(row.id, false)
    else
        NS.Guard.Unskip(row.guid or row.link)
    end
end

function builders.ignorados(area)
    local bar = TopBar(area)
    I.bar, I.buttons = bar, {}
    for i, def in ipairs(IGNORED) do
        I.buttons[i] = bar:Add(Kit.Button(bar, def.label, nil, 24, function()
            I.which = def.key
            Page.Refresh()
        end, def.tip, "quiet"))
    end
    I.clear = bar:Add(Kit.Button(bar, "Limpar a lista", nil, 24, function()
        local which = I.which
        NS.Confirm(NS.T("Tirar todos os itens de \"%s\"?", NS.T(I.def.label)), function() NS.Guard.Clear(which) end)
    end, "Esvazia a lista que está na tela. Pergunta antes.", "danger"))
    I.list = Fill(Kit.List(area, {
        rowHeight = 26,
        columns = {
            { key = "name", label = "Item", flex = true, pad = 26, sortable = true },
            { key = "at", label = "Desde", width = 110, sortable = true, descFirst = true, color = "dim" },
            { key = "act", label = "", width = 90 },
        },
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "name")
            row.act = Kit.Button(row, "Tirar", 86, 20, function() Remove(row.item) end,
                "Tira da lista: o item volta a poder entrar na fila.", "quiet")
            row:Place(row.act, "act", "RIGHT")
        end,
        draw = function(row, item)
            row.icon:SetItem(item.link or item.id)
            row.cells.name:SetText(item.link and item.link:gsub("|h%[(.-)%]|h", "|h%1|h") or item.name)
            row.cells.at:SetText(When(item.at))
            row.act:SetWidth(I.list:ColumnWidth("act"))
        end,
        onEnter = function(item, row) NS.UI.Tooltip.Show(row, { link = item.link, id = item.id }) end,
        empty = "",
    }), bar)
    I.empty = Kit.Empty(I.list, "", "Ver a fila", function() Page.Show("fila") end)
end

function refreshers.ignorados()
    local lists = List(NS.Guard.Lists)
    for i, def in ipairs(IGNORED) do
        local rows = type(lists[def.key]) == "table" and lists[def.key] or {}
        Label(I.buttons[i], NS.T(def.label) .. "  " .. #rows)
        I.buttons[i]:SetOn(I.which == def.key)
        if I.which == def.key then
            I.def = def
            I.list:SetItems(rows)
            I.clear:SetEnabled(#rows > 0)
            I.empty:SetShown(#rows == 0)
            I.empty:SetText(def.empty)
        end
    end
    I.bar:Layout()
end

-------------------------------------------------------------------------------
-- Meus resultados
-------------------------------------------------------------------------------
local R = { view = "tabela", lists = {} }

local function MatsText(mats, limit)
    local ids, parts = {}, {}
    for id, qty in pairs(mats) do ids[#ids + 1] = { id = id, qty = qty } end
    table.sort(ids, function(a, b)
        if a.qty ~= b.qty then return a.qty > b.qty end
        return a.id < b.id
    end)
    for i, m in ipairs(ids) do
        if limit and i > limit then
            parts[#parts + 1] = NS.T("e mais %d", #ids - limit)
            break
        end
        parts[i] = m.qty .. "x " .. NS.Mats.Name(m.id)
    end
    return concat(parts, " · ")
end
Page.MatsText = MatsText

local function MemoryText()
    local update = _G.UpdateAddOnMemoryUsage or (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage)
    local get = _G.GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
    if type(update) ~= "function" or type(get) ~= "function" then return nil end
    pcall(update)
    local ok, kb = pcall(get, NS.ADDON)
    kb = ok and Num(kb) or nil
    return kb and string.format("%.1f MB", kb / 1024) or nil
end

local VIEWS = {}

VIEWS.tabela = {
    empty = "Com 10 desencantes de uma mesma faixa de nível, a comparação aparece aqui.",
    rows = function() return List(NS.Learn.Compare) end,
    build = function(parent)
        return Kit.List(parent, {
            columns = {
                { key = "label", label = "Faixa", flex = true, minWidth = 140 },
                { key = "mat", label = "Material", flex = true, minWidth = 130 },
                { key = "n", label = "Desencantes", width = 92, align = "RIGHT" },
                { key = "table", label = "Tabela", width = 66, align = "RIGHT", tip = "Chance na tabela do Classic." },
                { key = "real", label = "Real", width = 66, align = "RIGHT", tip = "Chance medida nos seus desencantes." },
                { key = "few", label = "", width = 96, color = "amber" },
            },
            draw = function(row, item)
                row.cells.label:SetText(item.label)
                row.cells.mat:SetText(NS.Mats.Name(item.matID))
                row.cells.n:SetText(tostring(item.n))
                row.cells.table:SetText(NS.UI.Tooltip.Percent(item.table))
                row.cells.real:SetText(NS.UI.Tooltip.Percent(item.real))
                row.cells.few:SetText(item.n < FEW and "poucos dados" or "")
            end,
            empty = "",
        })
    end,
}

-- Todos os itens ja desencantados: juntados pelas origens de cada material.
local function ItemRows()
    local seen, out = {}, {}
    local stats = List(NS.Learn.Stats)
    for matID in pairs(type(stats.mats) == "table" and stats.mats or {}) do
        for _, s in ipairs(List(NS.Learn.Sources, matID)) do
            if not seen[s.id] then
                seen[s.id] = true
                local real = List(NS.Learn.Item, s.id)
                if real.n then
                    local mats = {}
                    for i, m in ipairs(real.mats) do
                        mats[i] = NS.UI.Tooltip.Percent(m.times / real.n) .. " " .. NS.Mats.Name(m.id) .. " ("
                            .. NS.T("média %s", NS.UI.Tooltip.Decimal(m.qty / m.times)) .. ")"
                    end
                    out[#out + 1] = { id = s.id, link = s.link, name = s.name, n = real.n, last = real.last, gives = concat(mats, " · ") }
                end
            end
        end
    end
    return out
end

VIEWS.itens = {
    empty = "Nenhum desencante anotado ainda. Eles entram aqui sozinhos.",
    rows = ItemRows,
    build = function(parent)
        return Kit.List(parent, {
            rowHeight = 26, sortKey = "n", sortDesc = true,
            columns = {
                { key = "name", label = "Item", flex = true, pad = 26, sortable = true },
                { key = "n", label = "Vezes", width = 60, align = "RIGHT", sortable = true, descFirst = true },
                { key = "last", label = "Último", width = 104, sortable = true, descFirst = true, color = "dim" },
                { key = "gives", label = "Virou", flex = true, minWidth = 180 },
            },
            makeRow = function(row)
                row.icon = Kit.ItemIcon(row, 20)
                row:Place(row.icon, "name")
            end,
            draw = function(row, item)
                row.icon:SetItem(item.link or item.id)
                row.cells.name:SetText(Page.NameOf(item.link and NS.ItemInfo(item.link), item.link or item.name))
                row.cells.n:SetText(tostring(item.n))
                row.cells.last:SetText(When(item.last))
                row.cells.gives:SetText(item.gives)
            end,
            onEnter = function(item, row)
                NS.UI.Tooltip.Show(row, { link = item.link, id = item.id }, { NS.T("Virou: %s", item.gives) })
            end,
            empty = "",
        })
    end,
}

local function SourceLines(matID, limit)
    local ok, rows, hidden, share = NS.Safe(NS.Learn.Sources, matID, limit)
    local out = {}
    for _, s in ipairs(ok and rows or {}) do out[#out + 1] = { s.name, NS.UI.Tooltip.Percent(s.share), s.times } end
    if ok and (hidden or 0) > 0 then out[#out + 1] = { NS.T("e mais %d itens", hidden), NS.UI.Tooltip.Percent(share) } end
    return out
end

VIEWS.materiais = {
    empty = "Nenhum desencante anotado ainda. Eles entram aqui sozinhos.",
    rows = function()
        local out, stats = {}, List(NS.Learn.Stats)
        for id, qty in pairs(type(stats.mats) == "table" and stats.mats or {}) do
            local parts = {}
            for i, s in ipairs(SourceLines(id, 3)) do parts[i] = s[1] .. " " .. s[2] end
            out[#out + 1] = { id = id, qty = qty, name = NS.Mats.Name(id), order = NS.Mats.Order(id), from = concat(parts, " · ") }
        end
        table.sort(out, function(a, b) return a.order < b.order end)
        return out
    end,
    build = function(parent)
        return Kit.List(parent, {
            rowHeight = 26,
            columns = {
                { key = "name", label = "Material", flex = true, pad = 26, sortable = true },
                { key = "qty", label = "Total", width = 64, align = "RIGHT", sortable = true, descFirst = true },
                { key = "from", label = "Vem de", flex = true, minWidth = 200 },
            },
            makeRow = function(row)
                row.icon = Kit.ItemIcon(row, 20)
                row:Place(row.icon, "name")
            end,
            draw = function(row, item)
                row.icon:SetItem(item.id)
                row.cells.name:SetText(item.name)
                row.cells.qty:SetText(tostring(item.qty))
                row.cells.from:SetText(item.from)
            end,
            onEnter = function(item, row)
                local lines = { NS.T("vem de") }
                for _, s in ipairs(SourceLines(item.id, 12)) do
                    lines[#lines + 1] = { s[1], (s[3] and s[3] .. "x · " or "") .. s[2] }
                end
                NS.UI.Tooltip.Show(row, { id = item.id }, lines)
            end,
            empty = "",
        })
    end,
}

function builders.resultados(area)
    R.stats = Kit.Text(area, 12, "text"):Wrap()
    R.stats:SetPoint("TOPLEFT")
    R.stats:SetPoint("TOPRIGHT")
    R.bar = Kit.Flow(area, 300, 8)
    R.bar:SetPoint("TOPLEFT", R.stats, "BOTTOMLEFT", 0, -8)
    R.bar:SetPoint("TOPRIGHT", R.stats, "BOTTOMRIGHT", 0, -8)
    R.pick = R.bar:Add(Kit.Segmented(R.bar, {
        { value = "tabela", label = "Tabela x real", tip = "A chance da tabela do Classic ao lado do que você viu." },
        { value = "itens", label = "Por item", tip = "O que cada item já virou." },
        { value = "materiais", label = "Por material", tip = "De que itens cada material veio." },
    }, function() return R.view end, function(v)
        R.view = v
        Page.Refresh()
    end))
    R.about = R.bar:Add(Kit.IconButton(R.bar, "help", 22, nil, nil))
    R.about:SetTip("Como o addon aprende", function()
        local out = { "Cada desencante seu corrige a chance da tabela. Quanto mais você desencanta, mais a estimativa é a do seu jogo." }
        local memory = MemoryText()
        if memory then out[#out + 1] = { "Memória usada pelo addon", memory } end
        return out
    end)
    R.wipe = R.bar:Add(Kit.Button(R.bar, "Apagar aprendizado", nil, 22, function()
        NS.Confirm(NS.T("Apagar tudo o que o addon aprendeu com os seus desencantes? Não tem volta."), NS.Learn.Purge)
    end, "Apaga os resultados anotados. Pergunta antes; não tem volta.", "danger"))
    R.main = CreateFrame("Frame", nil, area)
    Fill(R.main, R.bar)
    R.empty = Kit.Empty(R.main, "", "Ver a fila", function() Page.Show("fila") end)
end

function refreshers.resultados()
    local stats = List(NS.Learn.Stats)
    local n = Num(stats.disenchants) or 0
    if n == 0 then
        R.stats:SetText("Nenhum desencante anotado ainda.")
    else
        local text = NS.T("%d desencantes de %d itens", n, Num(stats.items) or 0)
        if (Num(stats.since) or 0) > 0 then text = text .. " " .. NS.T("desde %s", When(stats.since)) end
        R.stats:SetText(text .. "\n" .. MatsText(type(stats.mats) == "table" and stats.mats or {}, 5))
    end
    R.pick:Refresh()
    R.wipe:SetEnabled(n > 0)
    R.bar:Layout()
    for key, list in pairs(R.lists) do list:SetShown(key == R.view) end
    local view = VIEWS[R.view]
    local list = R.lists[R.view]
    if not list then
        list = view.build(R.main)
        list:ClearAllPoints()
        list:SetAllPoints(R.main)
        R.lists[R.view] = list
    end
    local rows = view.rows()
    list:SetItems(rows)
    list:SetShown(#rows > 0)
    R.empty:SetText(view.empty)
    R.empty:SetShown(#rows == 0)
end

-------------------------------------------------------------------------------
-- Diario
-------------------------------------------------------------------------------
local D = { range = "hoje" }

function builders.diario(area)
    D.bar = TopBar(area)
    D.pick = D.bar:Add(Kit.Segmented(D.bar, {
        { value = "sessao", label = "Sessão" }, { value = "hoje", label = "Hoje" },
        { value = "7dias", label = "7 dias" }, { value = "tudo", label = "Tudo" },
    }, function() return D.range end, function(v)
        D.range = v
        Page.Refresh()
    end))
    D.total = Kit.Text(area, 12, "text"):Wrap()
    D.total:SetPoint("TOPLEFT", D.bar, "BOTTOMLEFT", 0, -7)
    D.total:SetPoint("TOPRIGHT", D.bar, "BOTTOMRIGHT", 0, -7)
    D.main = CreateFrame("Frame", nil, area)
    Fill(D.main, D.total, 7)
    D.list = Kit.List(D.main, {
        rowHeight = 26,
        columns = {
            { key = "t", label = "Quando", width = 88, color = "dim" },
            { key = "name", label = "Item", flex = true, pad = 26 },
            { key = "mats", label = "Virou", flex = true, minWidth = 140 },
            { key = "worth", label = "Valeu (est.)", width = 80, align = "RIGHT", tip = "Preço dos materiais na hora, já sem a taxa da AH." },
            { key = "cost", label = "Custou", width = 70, align = "RIGHT", tip = "O que você pagou na AH, se comprou para desencantar." },
            { key = "profit", label = "Lucro (est.)", width = 80, align = "RIGHT" },
        },
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "name")
        end,
        draw = function(row, item)
            row.icon:SetItem(item.link or item.id)
            row.cells.t:SetText(When(item.t))
            row.cells.name:SetText(Page.NameOf(item.link and NS.ItemInfo(item.link), item.link))
            if item.unread then
                row.cells.mats:SetColor("dim")
                row.cells.mats:SetText("resultado não lido")
                row.cells.worth:SetText("-")
                row.cells.profit:SetText("-")
            else
                row.cells.mats:SetText(MatsText(item.mats))
                row.cells.worth:SetText(Kit.Money(item.worth) .. ((item.unpriced or 0) > 0 and " +?" or ""))
                row.cells.profit:SetText(Kit.Signed(item.profit))
            end
            row.cells.cost:SetText(item.cost and Kit.Money(item.cost) or "-")
        end,
        onEnter = function(item, row)
            NS.UI.Tooltip.Show(row, { link = item.link, id = item.id },
                not item.unread and { NS.T("Virou: %s", MatsText(item.mats)) } or nil)
        end,
        empty = "",
    })
    D.list:ClearAllPoints()
    D.list:SetAllPoints(D.main)
    D.empty = Kit.Empty(D.main, "Nenhum desencante neste período.", "Ver a fila", function() Page.Show("fila") end)
end

function refreshers.diario()
    local t = List(NS.Queue.Totals, D.range)
    local n = Num(t.n) or 0
    local parts = { NS.T("%d desencantes", n) }
    if n > 0 then
        parts[2] = NS.T("valeram %s (est.)", Kit.Money(Num(t.worth) or 0))
        parts[3] = NS.T("custaram %s", Kit.Money(Num(t.cost) or 0))
        parts[4] = NS.T("lucro %s (est.)", Kit.Signed(Num(t.profit) or 0))
    end
    local text = concat(parts, " · ")
    if type(t.mats) == "table" and next(t.mats) then text = text .. "\n" .. MatsText(t.mats, 5) end
    D.total:SetText(text)
    D.pick:Refresh()
    -- o diario vem do mais novo pro mais velho: as n primeiras sao as do periodo
    local rows = n > 0 and List(NS.Queue.Log, n) or {}
    D.list:SetItems(rows)
    D.list:SetShown(#rows > 0)
    D.empty:SetShown(#rows == 0)
end

-------------------------------------------------------------------------------
-- Pagina
-------------------------------------------------------------------------------
local function Pick(sub)
    current = sub
    Subs()[KEY] = sub
    if not areas[sub] then
        local area = CreateFrame("Frame", nil, root)
        area:SetPoint("TOPLEFT", 0, -36)
        area:SetPoint("BOTTOMRIGHT")
        area._bounds = true
        areas[sub] = area
        local ok = NS.Safe(builders[sub], area)
        if not ok then
            area.broken = true
            local text = Kit.Text(area, 13, "red"):Wrap()
            text:SetPoint("TOPLEFT", 8, -8)
            text:SetPoint("TOPRIGHT", -8, -8)
            text:SetText("esta tela deu erro, veja /enc erros")
        end
    end
    for key, area in pairs(areas) do area:SetShown(key == sub) end
    Page.Refresh()
end

function Page.Build(parent)
    if root then return root end
    Kit = NS.Kit
    root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints(parent)
    Page.frame = root
    tabs = Kit.Tabs(root, {
        { key = "fila", label = "Fila", tip = "Os itens das bolsas que vale a pena desencantar." },
        { key = "ignorados", label = "Ignorados", tip = "O que você mandou deixar de fora." },
        { key = "resultados", label = "Meus resultados", tip = "O que saiu de verdade nos seus desencantes." },
        { key = "diario", label = "Diário", tip = "Cada desencante, com valor, custo e lucro." },
    }, Pick)
    tabs:SetPoint("TOPLEFT")
    tabs:SetPoint("TOPRIGHT")
    Page.tabs = tabs
    return root
end

function Page.Refresh()
    if not root or not current then return end
    local n = NS.Queue.Count()
    tabs:SetBadge("fila", (Num(n) or 0) > 0 and n or nil)
    if areas[current].broken then return end
    NS.Safe(refreshers[current])
end

-- arg = link, guid ou chave de um item da fila
function Page.Show(sub, arg)
    if not root then return end
    if not SUBS[sub or 0] then sub = arg ~= nil and "fila" or Subs()[KEY] end
    if not SUBS[sub or 0] then sub = "fila" end
    if type(arg) == "string" and not NS.Queue.Select(arg) then
        for _, item in ipairs(List(NS.Queue.List)) do
            if item.entry.link == arg then NS.Queue.Select(item.key) break end
        end
    end
    tabs:Select(sub)
end

function Page.Hide()
    if Kit then Kit.CloseMenus() end
end

function Page.Badge()
    local ok, n = NS.Safe(NS.Queue.Count)
    n = ok and Num(n) or 0
    return n > 0 and n or nil
end

function Page.OnSize() Page.Refresh() end

function Page.Card()
    return { title = NS.T("Desencantar"), lines = {
        NS.T("A lista junta o que vale a pena desencantar nas suas bolsas e diz por que o resto ficou de fora."),
        NS.T("Nada é desencantado sozinho: um clique, um item."),
        NS.T("Agora não tira a peça até você entrar de novo. Nunca tira o item para sempre. Dá para desfazer em Ignorados."),
    } }
end

for _, signal in ipairs({ "FILA", "APRENDIZADO", "COMPRAS_DE", "PRECOS", "TEMA", "IDIOMA" }) do
    NS.Listen(signal, function() if root then NS.Kit.Queue(Page) end end)
end
local MINE = { guard = true, fila = true, de = true, learn = true, prices = true, ui = true }
NS.Listen("OPCAO", function(_, section) if root and MINE[section] then NS.Kit.Queue(Page) end end)

NS.Locale.Add({
    ["Não guardar"] = "Stop keeping", ["O material que mais sai, com a chance e a quantidade. Os outros aparecem no cartão ao lado."] = "The most likely material, with chance and amount. The others are on the card beside it.",
    ["hoje %s"] = "today %s",
    ["Verdes"] = "Greens", ["Azuis"] = "Blues", ["Épicos"] = "Epics",
    ["Mostrar itens verdes (incomuns) na fila."] = "Show green (uncommon) items in the queue.",
    ["Mostrar itens azuis (raros) na fila."] = "Show blue (rare) items in the queue.",
    ["Mostrar itens épicos na fila. Eles pedem confirmação."] = "Show epic items in the queue. They ask for confirmation.",
    ["Este cliente não identifica a peça: use Nunca."] = "This client can't tell pieces apart: use Never.",
    ["Abra a casa de leilões primeiro."] = "Open the auction house first.",
    ["tabela sem fonte para este nível"] = "no source for this level's table",
    ["Fica para depois, nesta sessão."] = "Left for later, this session.",
    ["%s: nunca desencantar. Para desfazer: Ignorados."] = "%s: never disenchant. To undo: Ignored.",
    ["Peça guardada. Para desfazer: Ignorados."] = "Piece kept. To undo: Ignored.",
    ["Mostrar como próximo"] = "Show as next",
    ["Agora não"] = "Not now",
    ["Nunca este item"] = "Never this item",
    ["Guardar esta peça"] = "Keep this piece",
    ["Item"] = "Item", ["Nv"] = "Lv", ["Nível de item"] = "Item level",
    ["Vira (est.)"] = "Gives (est.)",
    ["O que costuma sair ao desencantar, com a chance e a quantidade."] = "What usually comes out, with chance and amount.",
    ["Vale (est.)"] = "Worth (est.)",
    ["Média dos materiais pelos preços de agora, já sem a taxa da AH."] = "Average of the materials at current prices, after the AH cut.",
    ["Melhor uso"] = "Best use", ["Origem"] = "From",
    ["comprado %s"] = "bought %s", ["bolsas"] = "bags",
    ["Espere o desencante terminar."] = "Wait for the disenchant to finish.",
    ["Clique: mostrar como próximo. Botão direito: mais opções."] = "Click: show as next. Right-click: more options.",
    ["Desencantar mesmo assim"] = "Disenchant anyway",
    ["Liberar"] = "Allow",
    ["Põe só esta peça na fila, só nesta sessão. Nada é desencantado sem o seu clique."] = "Puts only this piece in the queue, only this session. Nothing is disenchanted without your click.",
    ["Tirar do Nunca"] = "Remove from Never",
    ["Tira este item da sua lista Nunca."] = "Takes this item off your Never list.",
    ["Não guardar mais"] = "Stop keeping",
    ["Esta peça volta a poder entrar na fila."] = "This piece may enter the queue again.",
    ["Próximo"] = "Next",
    ["Nada na vez"] = "Nothing up next",
    ["Desencantar..."] = "Disenchant...",
    ["Abre a janelinha de desencantar."] = "Opens the small disenchant window.",
    ["O botão que desencanta fica lá: um clique, um item."] = "The button that disenchants is there: one click, one item.",
    ["Tira esta peça da fila até você entrar de novo no jogo."] = "Takes this piece off the queue until you log in again.",
    ["Nunca"] = "Never",
    ["Nunca propor este item. Dá para desfazer em Ignorados."] = "Never offer this item. You can undo it in Ignored.",
    ["Guardar peça"] = "Keep piece",
    ["Protege só esta peça, não as outras iguais."] = "Protects only this piece, not others like it.",
    ["Pausar"] = "Pause", ["Continuar"] = "Resume",
    ["Pausa ou continua a fila. Pausada, o botão de desencantar não faz nada."] = "Pauses or resumes the queue. While paused the disenchant button does nothing.",
    ["Quanto vale a fila (est.)"] = "What the queue is worth (est.)",
    ["Média dos materiais que devem sair, pelos preços de agora, já sem a taxa da AH."] = "Average of the materials that should come out, at current prices, after the AH cut.",
    ["Preço dos materiais"] = "Material prices",
    ["%d itens sem preço completo"] = "%d items without a full price",
    ["Seguro primeiro"] = "Safest first",
    ["Comprados primeiro, depois os de menor valor."] = "Bought items first, then the least valuable.",
    ["Maior valor"] = "Highest value",
    ["O que rende mais primeiro."] = "The most profitable first.",
    ["Ordem das bolsas"] = "Bag order",
    ["Em que ordem os itens são propostos. Os que pedem confirmação ficam sempre por último."] = "The order in which items are offered. Those that ask for confirmation always come last.",
    ["Procurar barato na AH"] = "Find cheap ones on the AH",
    ["comprado por %s"] = "bought for %s",
    ["das suas bolsas"] = "from your bags",
    ["risco %s"] = "risk %s",
    ["Vale %s (est.)"] = "Worth %s (est.)",
    ["Este personagem não sabe desencantar.\nAprenda Encantamento com um instrutor."] = "This character can't disenchant.\nLearn Enchanting from a trainer.",
    ["A fila está desligada."] = "The queue is switched off.",
    ["Ligar a fila"] = "Switch the queue on",
    ["Nada para desencantar nas bolsas."] = "Nothing to disenchant in your bags.",
    ["Fila: %d"] = "Queue: %d",
    ["vale %s (est.)"] = "worth %s (est.)",
    ["Ordem:"] = "Order:",
    ["Fora da fila: %d (e por quê)"] = "Not in the queue: %d (and why)",
    ["Nesta sessão"] = "This session",
    ["Você disse Agora não. Voltam quando entrar de novo no jogo."] = "You said Not now. They come back when you log in again.",
    ["Nenhuma peça deixada para depois."] = "No pieces left for later.",
    ["Itens que nunca entram na fila."] = "Items that never enter the queue.",
    ["Sua lista Nunca está vazia."] = "Your Never list is empty.",
    ["Peças guardadas"] = "Kept pieces",
    ["Só aquela peça fica protegida, não as iguais."] = "Only that piece is protected, not others like it.",
    ["Nenhuma peça guardada."] = "No kept pieces.",
    ["O jogo recusou"] = "Refused by the game",
    ["O jogo disse que estes itens não podem ser desencantados."] = "The game said these items cannot be disenchanted.",
    ["O jogo ainda não recusou nenhum item."] = "The game has not refused any item yet.",
    ["Limpar a lista"] = "Clear the list",
    ["Tirar todos os itens de \"%s\"?"] = "Remove every item from \"%s\"?",
    ["Esvazia a lista que está na tela. Pergunta antes."] = "Empties the list on screen. Asks first.",
    ["Desde"] = "Since", ["Tirar"] = "Remove",
    ["Tira da lista: o item volta a poder entrar na fila."] = "Takes it off the list: the item may enter the queue again.",
    ["Ver a fila"] = "See the queue",
    ["e mais %d"] = "and %d more",
    ["Com 10 desencantes de uma mesma faixa de nível, a comparação aparece aqui."] = "After 10 disenchants in the same level range, the comparison shows up here.",
    ["Faixa"] = "Range", ["Material"] = "Material", ["Desencantes"] = "Disenchants",
    ["Tabela"] = "Table", ["Real"] = "Real",
    ["Chance na tabela do Classic."] = "Chance in the Classic table.",
    ["Chance medida nos seus desencantes."] = "Chance measured in your disenchants.",
    ["poucos dados"] = "little data",
    ["Nenhum desencante anotado ainda. Eles entram aqui sozinhos."] = "No disenchants recorded yet. They are added on their own.",
    ["Vezes"] = "Times", ["Último"] = "Last", ["Virou"] = "Gave", ["Virou: %s"] = "Gave: %s",
    ["e mais %d itens"] = "and %d more items",
    ["Total"] = "Total", ["Vem de"] = "Comes from",
    ["Tabela x real"] = "Table vs real",
    ["A chance da tabela do Classic ao lado do que você viu."] = "The Classic table chance next to what you saw.",
    ["Por item"] = "By item", ["O que cada item já virou."] = "What each item has given.",
    ["Por material"] = "By material", ["De que itens cada material veio."] = "Which items each material came from.",
    ["Como o addon aprende"] = "How the add-on learns",
    ["Cada desencante seu corrige a chance da tabela. Quanto mais você desencanta, mais a estimativa é a do seu jogo."] = "Each of your disenchants corrects the table's chance. The more you disenchant, the closer the estimate gets to your game.",
    ["Memória usada pelo addon"] = "Memory used by the add-on",
    ["Apagar aprendizado"] = "Erase what it learned",
    ["Apagar tudo o que o addon aprendeu com os seus desencantes? Não tem volta."] = "Erase everything the add-on learned from your disenchants? This can't be undone.",
    ["Apaga os resultados anotados. Pergunta antes; não tem volta."] = "Erases the recorded results. Asks first; can't be undone.",
    ["Nenhum desencante anotado ainda."] = "No disenchants recorded yet.",
    ["%d desencantes de %d itens"] = "%d disenchants of %d items",
    ["desde %s"] = "since %s",
    ["Sessão"] = "Session", ["Hoje"] = "Today", ["7 dias"] = "7 days", ["Tudo"] = "All",
    ["Quando"] = "When", ["Valeu (est.)"] = "Worth (est.)", ["Custou"] = "Cost", ["Lucro (est.)"] = "Profit (est.)",
    ["Preço dos materiais na hora, já sem a taxa da AH."] = "Material prices at that moment, after the AH cut.",
    ["O que você pagou na AH, se comprou para desencantar."] = "What you paid on the AH, if you bought it to disenchant.",
    ["resultado não lido"] = "result not read",
    ["Nenhum desencante neste período."] = "No disenchants in this period.",
    ["%d desencantes"] = "%d disenchants",
    ["valeram %s (est.)"] = "worth %s (est.)",
    ["custaram %s"] = "cost %s",
    ["lucro %s (est.)"] = "profit %s (est.)",
    ["esta tela deu erro, veja /enc erros"] = "this screen failed, see /enc erros",
    ["Fila"] = "Queue", ["Ignorados"] = "Ignored", ["Meus resultados"] = "My results", ["Diário"] = "Journal",
    ["Os itens das bolsas que vale a pena desencantar."] = "The items in your bags worth disenchanting.",
    ["O que você mandou deixar de fora."] = "What you told the add-on to leave out.",
    ["O que saiu de verdade nos seus desencantes."] = "What really came out of your disenchants.",
    ["Cada desencante, com valor, custo e lucro."] = "Each disenchant, with value, cost and profit.",
    ["A lista junta o que vale a pena desencantar nas suas bolsas e diz por que o resto ficou de fora."] = "The list gathers what is worth disenchanting in your bags and says why the rest was left out.",
    ["Nada é desencantado sozinho: um clique, um item."] = "Nothing is disenchanted on its own: one click, one item.",
    ["Agora não tira a peça até você entrar de novo. Nunca tira o item para sempre. Dá para desfazer em Ignorados."] = "Not now leaves the piece out until you log in again. Never leaves the item out for good. You can undo both in Ignored.",
})
