-- Encantador - aba "Desencantar" na janela da casa de leiloes (NS.UI.AHTab).
-- So tela: quem procura, confere e compra e o AH/Scan.lua.
--
-- A ABA. Um botao de aba de verdade, embaixo da janela da AH, depois das abas
-- do jogo e dos outros addons. Com a LibAHTab-1-0 (Auctionator e Mercador
-- trazem) quem cria e troca e a biblioteca; sem ela, um botao nosso e o painel
-- por cima do conteudo, escondido quando o jogador escolhe outra aba
-- (gancho em SetDisplayMode). Nasce no AUCTION_HOUSE_SHOW, uma vez.
--
-- COMPRAR sao dois cliques em lugares diferentes: na linha (ou em Conferir) e
-- no botao Comprar, que so acende com uma cotacao viva. Clique em Comprar a
-- menos de 0,5 s de a cotacao aparecer nao vale: clique duplo nunca compra.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local AHTab = {}
NS.UI.AHTab = AHTab

local type, pairs, ipairs, tostring, pcall = type, pairs, ipairs, tostring, pcall
local floor, max, min, ceil, huge = math.floor, math.max, math.min, math.ceil, math.huge
local concat = table.concat

local TAB_ID = "EncantadorDE"
local BUY_GUARD = 0.5               -- segundos entre a cotacao aparecer e valer o clique
local OLD_PRICE_NOTE = 72           -- horas (a regra e do Scan; aqui so o texto)
local FEW_UNITS = 5                 -- material com menos que isto a venda: preco fragil

local Kit
local panel                         -- a pagina
local P = {}                        -- pecas
local lists = {}                    -- [tipo] = Kit.List
local selected                      -- linha escolhida
local filtering = false             -- mostrando os filtros no lugar da lista
local seenQuote, seenAt             -- cotacao que esta no botao e desde quando
local ticker
local made, lib, ownTab             -- aba criada?; biblioteca usada; botao proprio

local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

-- lista do motor; qualquer outra coisa vale lista vazia
local function Table(v) return type(v) == "table" and v or {} end

local function AHFrame()
    local f = _G.AuctionHouseFrame
    return type(f) == "table" and type(f.IsShown) == "function" and f or nil
end

local function Opt()
    local db = NS.DB()
    return type(db.ah) == "table" and db.ah or {}
end

local function SetOption(key, value)
    local db = NS.DB()
    if type(db.ah) ~= "table" then db.ah = {} end
    db.ah[key] = value
    NS.Emit("OPCAO", "ah", key)
end

local function FontScale() return min(1.6, max(0.7, Num(NS.DB().ui.fontScale) or 1)) end

local function Say(text, kind) Kit.Toast(text, kind or "ok") end

-- resultado { false, motivo } do motor vira aviso (o texto ja vem traduzido)
local function Report(ok, why)
    if ok == false and type(why) == "string" and why ~= "?" then NS.Kit.Toast(why, "warn") end
    AHTab.Refresh()
    return ok
end

local VIEWS = { achados = true, lista = true, candidatos = true, comprados = true }
local function View()
    local v = Opt().view
    return VIEWS[v or 0] and v or "achados"
end

local function SetView(v)
    filtering = false
    selected = nil
    local db = NS.DB()
    if type(db.ah) == "table" then db.ah.view = v end
    AHTab.Refresh()
end

-------------------------------------------------------------------------------
-- Avisos em ambar de uma linha
-------------------------------------------------------------------------------
-- material que carrega a maior parte do valor
local function MainMat(row)
    local best, part
    for _, y in ipairs(row.expected and row.expected.yields or {}) do
        local p = y.price and y.chance * y.avg * y.price
        if p and (not part or p > part) then best, part = y.id, p end
    end
    return best
end

local function Marks(row)
    local short, long = {}, {}
    local doubt = row.expected and row.expected.doubt
    if row.old or doubt == "velho" then
        short[#short + 1] = NS.T("preço velho")
        long[#long + 1] = NS.T("Preço velho: o preço dos materiais tem mais de %d h. Leia os preços de novo.", OLD_PRICE_NOTE)
    end
    if row.uncertain then
        short[#short + 1] = NS.T("tabela sem fonte")
        long[#long + 1] = NS.T("Tabela sem fonte: não há dado confirmado do que sai neste nível de item.")
    end
    local mat = MainMat(row)
    local info = mat and NS.Prices.Info(mat)
    -- unidades a venda na fonte que deu o preco (nao no banco de outro addon)
    local units = info and Num(info.listed)
    if units and units < FEW_UNITS then
        short[#short + 1] = NS.T("poucos leilões")
        long[#long + 1] = NS.T("Poucos leilões: só %d de %s à venda, o preço pode ser falso.", units, NS.Mats.Name(mat))
    elseif doubt == "pouco" then
        short[#short + 1] = NS.T("poucos leilões")
        long[#long + 1] = NS.T("Poucos leilões: um dos materiais quase não estava à venda, e o preço dele não conta para comprar.")
    end
    return short, long
end

local function NameText(row)
    local text = (row.loading and Kit.Hex("dim") or Kit.QualityHex(row.quality)) .. tostring(row.name) .. "|r"
    local short = Marks(row)
    if #short > 0 then text = text .. "  " .. Kit.Hex("amber") .. concat(short, ", ") .. "|r" end
    return text
end

-------------------------------------------------------------------------------
-- Clique na linha = conferir ao vivo (1o clique)
-------------------------------------------------------------------------------
local function Inspect(row)
    if not row then return end
    selected = row
    local q, state = NS.Scan.Quote(), NS.Scan.State()
    -- ja esta conferindo, ou com o preco desta linha na tela: nada a pedir
    if (q and q.row == row) or state.mode == "conferindo" and P.checking == row then return AHTab.Refresh() end
    local ok, why = NS.Scan.Inspect(row)
    P.checking = ok and row or nil
    Report(ok, why)
end

local function RowTip(row, item)
    local _, extras = Marks(item)
    if item.expected then
        table.insert(extras, 1, { NS.T("compre até (est.)"), item.maxPay and NS.Money(item.maxPay) or "-" })
        if item.loss then
            table.insert(extras, 2, { NS.T("chance de perder dinheiro (est.)"), NS.UI.Tooltip.Percent(item.loss) })
        end
    end
    if Num(item.marketAge) then
        extras[#extras + 1] = NS.T("Preço do Mercador, há %d h: confira na AH.", floor(item.marketAge))
        extras[#extras + 1] = NS.T("O Mercador guarda um preço por item: não separa sufixo nem nível.")
    end
    local why = item.reason and NS.Scan.ReasonText(item.reason) or ""
    if why ~= "" then extras[#extras + 1] = NS.T("Agora: %s", why) end
    extras[#extras + 1] = NS.T("Clique: conferir o preço ao vivo. Não compra.")
    NS.UI.Tooltip.Show(row, { link = item.link, id = item.id }, extras)
end

-------------------------------------------------------------------------------
-- Listas (uma por tipo de colunas, criadas quando aparecem)
-------------------------------------------------------------------------------
local function OnSort(key, desc)
    local db = NS.DB()
    if type(db.ah) == "table" then db.ah.sortKey, db.ah.sortDesc = key, desc end
    AHTab.Refresh()
end

local function MakeIcon(row)
    row.icon = Kit.ItemIcon(row, 20)
    row:Place(row.icon, "name")
    row.icon.onClick = function() Inspect(row.item) end
end

local function DrawNumbers(row, item)
    local c = row.cells
    row.icon:SetItem(item.link or item.id)
    c.name:SetText(NameText(item))
    c.ilvl:SetText((item.ilvl or 0) > 0 and tostring(item.ilvl) or "")
    c.price:SetText(item.price and Kit.Money(item.price) or "-")
    -- a conta da compra (item.net) deixa de fora material de preco duvidoso
    local e = item.expected
    c.net:SetText(e and e.safeComplete and e.doubt and item.net and Kit.Money(item.net) or NS.UI.DE.ValueText(e))
    c.profit:SetText(item.profit and Kit.Signed(item.profit) or "-")
end

local COLUMNS = {
    name = { key = "name", label = "Item", flex = true, pad = 26, minWidth = 150, sortable = true },
    ilvl = { key = "ilvl", label = "Nv", width = 34, align = "RIGHT", sortable = true, tip = "Nível de item" },
    price = { key = "price", label = "Preço", width = 74, align = "RIGHT", sortable = true, tip = "O leilão mais barato visto." },
    net = { key = "net", label = "Vira", width = 78, align = "RIGHT", sortable = true, descFirst = true,
        tip = "Estimativa: média dos materiais que saem, já sem a taxa da AH. Fonte e idade na dica da linha." },
    profit = { key = "profit", label = "Lucro", width = 78, align = "RIGHT", sortable = true, descFirst = true,
        tip = "Estimativa: o que vira menos o preço do leilão." },
}

local function FoundList(parent)
    return Kit.List(parent, {
        rowHeight = 25, sortKey = Opt().sortKey, sortDesc = Opt().sortDesc, onSort = OnSort, empty = "",
        columns = {
            COLUMNS.name, COLUMNS.ilvl, COLUMNS.price, COLUMNS.net, COLUMNS.profit,
            { key = "roi", label = "Retorno", width = 66, align = "RIGHT", sortable = true, descFirst = true,
                tip = "Estimativa: lucro sobre o preço pago." },
            { key = "loss", label = "Risco", width = 52, align = "RIGHT", sortable = true,
                tip = "Estimativa: chance de um desencante render menos que o preço." },
            { key = "quantity", label = "Qtd.", width = 52, align = "RIGHT", sortable = true, tip = "Quantos leilões deste item estão à venda." },
            { key = "act", label = "", width = 66 },
        },
        makeRow = function(row)
            MakeIcon(row)
            row.add = Kit.Button(row, "+ lista", 62, 20, function()
                local ok, why = NS.Scan.ListAdd(row.item)
                Report(ok and true or false, why)
            end, function()
                return row.item and row.item.listed and "Já está na sua lista."
                    or "Guarda o item na sua lista: a busca rápida procura só ele e os candidatos."
            end, "quiet")
            row:Place(row.add, "act", "RIGHT")
        end,
        draw = function(row, item)
            DrawNumbers(row, item)
            local c = row.cells
            c.roi:SetText(item.roi and floor(item.roi + 0.5) .. "%" or "-")
            c.loss:SetText(item.loss and NS.UI.Tooltip.Percent(item.loss) or "-")
            if (item.loss or 0) >= 0.5 then c.loss:SetColor("red") end
            c.quantity:SetText((item.quantity or 0) > 0 and tostring(item.quantity) or "-")
            row.add:SetWidth(lists.achados:ColumnWidth("act"))
            row.add:SetLabel(item.listed and "na lista" or "+ lista")
            row.add:SetEnabled(not item.listed)
        end,
        isSelected = function(item) return item == selected end,
        onClick = function(item) Inspect(item) end,
        onEnter = function(item, row) RowTip(row, item) end,
    })
end

local function SavedList(parent)
    return Kit.List(parent, {
        rowHeight = 27, sortKey = Opt().sortKey, sortDesc = Opt().sortDesc, onSort = OnSort, empty = "",
        columns = {
            COLUMNS.name, COLUMNS.ilvl, COLUMNS.price, COLUMNS.net, COLUMNS.profit,
            { key = "max", label = "Compre até", width = 92, tip = "O mais que você quer pagar. Vazio: a conta do addon." },
            { key = "why", label = "Agora", width = 116 },
            { key = "act", label = "", width = 24 },
        },
        makeRow = function(row)
            MakeIcon(row)
            row.max = Kit.EditBox(row, 88, 21, { money = true, onCommit = function(v)
                -- a chave de quando se escreveu: a linha pode ja mostrar outro item
                if row.maxKey then NS.Scan.ListSetMax(row.maxKey, v or 0) end
            end })
            row:Place(row.max, "max")
            row.del = Kit.IconButton(row, "trash", 20, "Tirar da lista", function()
                local item = row.item
                NS.Scan.ListRemove(item.listKey or item.key)
                if selected == item then selected = nil end
                AHTab.Refresh()
            end)
            row:Place(row.del, "act", "RIGHT")
        end,
        draw = function(row, item)
            DrawNumbers(row, item)
            local key = item.listKey or item.key
            if row.maxKey ~= key then
                if row.max:HasFocus() then row.max:ClearFocus() end     -- grava no item de antes
                row.maxKey = key
            end
            if not row.max:HasFocus() then
                row.max:SetWidth(lists.lista:ColumnWidth("max"))
                row.max:SetValue((item.max or 0) > 0 and item.max or nil)
                row.max:SetPlaceholder(item.maxPay and NS.Money(item.maxPay) or "-")
            end
            local why = item.reason and NS.Scan.ReasonText(item.reason) or ""
            row.cells.why:SetColor(item.reason and "dim" or "green")
            row.cells.why:SetText(item.reason and (why ~= "" and why or "-") or "vale a pena")
        end,
        isSelected = function(item) return item == selected end,
        onClick = function(item) Inspect(item) end,
        onEnter = function(item, row) RowTip(row, item) end,
    })
end

local function BoughtState(item)
    if item.used then return "desencantado", "dim" end
    if item.kept then return "ficou com você", "dim" end
    if item.arrived then return "nas bolsas", "green" end
    return "no correio", "amber"
end

local function BoughtList(parent)
    return Kit.List(parent, {
        rowHeight = 26, empty = "",
        columns = {
            { key = "name", label = "Item", flex = true, pad = 26 },
            { key = "t", label = "Quando", width = 96, color = "dim" },
            { key = "price", label = "Pagou", width = 80, align = "RIGHT" },
            { key = "net", label = "Vira", width = 80, align = "RIGHT", tip = "Estimativa na hora da compra, já sem a taxa da AH." },
            { key = "where", label = "Situação", width = 112 },
            { key = "act", label = "", width = 110 },
        },
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "name")
            row.keep = Kit.Button(row, "Ficar com ela", 106, 20, function()
                local item = row.item
                NS.Confirm(NS.T("Ficar com %s? Ela deixa de contar como comprada para desencantar.", tostring(item.name)),
                    function() NS.Scan.Forget(item.purchase) end)
            end, "Você decidiu usar ou vender a peça: ela sai da conta de desencantar. Pergunta antes.", "quiet")
            row:Place(row.keep, "act", "RIGHT")
        end,
        draw = function(row, item)
            row.icon:SetItem(item.link or item.id)
            row.cells.name:SetText(Kit.QualityHex(item.quality) .. tostring(item.name) .. "|r")
            row.cells.t:SetText(NS.UI.DE.When(item.seenAt))
            row.cells.price:SetText(Kit.Money(item.price))
            row.cells.net:SetText(item.net and Kit.Money(item.net) or "?")
            local text, color = BoughtState(item)
            row.cells.where:SetColor(color)
            row.cells.where:SetText(text)
            row.keep:SetShown(not item.used and not item.kept)
            row.keep:SetWidth(lists.comprados:ColumnWidth("act"))
        end,
        onEnter = function(item, row)
            local extras = { { NS.T("comprado por"), NS.Money(item.price) } }
            local p = item.purchase
            if type(p) == "table" and type(p.char) == "string" then extras[2] = { NS.T("personagem"), p.char } end
            NS.UI.Tooltip.Show(row, { link = item.link, id = item.id }, extras)
        end,
    })
end

-- a mesma lista serve achados e candidatos
local KIND = { achados = "achados", candidatos = "achados", lista = "lista", comprados = "comprados" }
local MAKE = { achados = FoundList, lista = SavedList, comprados = BoughtList }

local function ListFor(view)
    local kind = KIND[view]
    if not lists[kind] then
        local list = MAKE[kind](P.main)
        lists[kind] = list
        list:ClearAllPoints()
        list:SetAllPoints(P.main)
        list:Refresh()
    end
    for key, list in pairs(lists) do list:SetShown(key == kind) end
    return lists[kind]
end

-------------------------------------------------------------------------------
-- Filtros
-------------------------------------------------------------------------------
local FILTERS = {
    { "minProfit", "Lucro mínimo (est.)", "Só mostra o que deve render pelo menos isto por item.", money = true },
    { "minROI", "Retorno mínimo (%)", "Lucro estimado sobre o preço. 20 = pagar 1g e ganhar 20s." },
    { "maxPrice", "Preço máximo", "O mais que você paga por um item. Vazio: sem limite.", money = true, none = "sem limite" },
    { "maxLoss", "Risco máximo (%)", "Maior chance aceita de um desencante render menos que o preço. 100 = qualquer uma." },
    { "minSales", "Vendas por dia", "O material principal precisa vender pelo menos isto por dia no Mercador. Vazio: tanto faz.",
        none = "tanto faz" },
    { "maxStockDays", "Dias para vender", "O material mais lento pode levar até tantos dias para vender. Vazio: tanto faz.",
        none = "tanto faz" },
    { "budget", "Gasto por sessão", "Para de comprar ao chegar neste total. Vazio: sem limite.", money = true,
        none = "sem limite" },
    { "pages", "Páginas da AH", "Até onde a busca completa lê, de 1 a 100." },
}

local function BuildFilters(parent)
    local scroll = Kit.Scroll(parent, 300, 100)
    scroll:SetAllPoints(parent)
    P.filters = scroll
    local col = Kit.Stack(scroll.content, 10)
    col.onHeight = function(h) scroll:SetContentHeight(h) end
    local intro = Kit.Text(scroll.content, 12, "dim"):Wrap()
    col:Add(intro, nil, 0, true)
    intro:SetText("Valem para a busca, os candidatos e a sua lista. Tudo aqui é estimativa: a média dos materiais pelos preços de agora.")
    local flow = Kit.Flow(scroll.content, 300, 14)
    col:Add(flow, nil, 0, true)
    P.fields = {}
    for i, def in ipairs(FILTERS) do
        local f = CreateFrame("Frame", nil, flow)
        f.key, f.none = def[1], def.none
        f.label = Kit.Text(f, 12, "text")
        f.label:SetPoint("TOPLEFT")
        f.label:SetText(def[2])
        f.box = Kit.EditBox(f, 130, 24, { money = def.money, numeric = not def.money, maxLetters = 12, placeholder = def.none, onCommit = function(v)
            SetOption(f.key, v or 0)
        end })
        f.box:SetPoint("BOTTOMLEFT")
        Kit.Tooltip(f.box, def[2], def[3])
        f:SetSize(150, 44)
        flow:Add(f)
        P.fields[i] = f
    end
    P.doneFlow = Kit.Flow(scroll.content, 300, 8)
    col:Add(P.doneFlow, nil, 0, true)
    P.doneFlow:Add(Kit.Button(P.doneFlow, "Voltar para a lista", nil, 26, function()
        filtering = false
        AHTab.Refresh()
    end, "Os filtros já estão valendo."))
    P.filterCol, P.filterFlow = col, flow
end

local function DrawFilters()
    local ah = Opt()
    for _, f in ipairs(P.fields) do
        local v = Num(ah[f.key]) or 0
        if not f.box:HasFocus() then f.box:SetValue((v ~= 0 or not f.none) and v or nil) end
        f:SetSize(max(150, ceil(Kit.TextWidth(f.label)) + 6), Kit.TextHeight("Ag", 12, 1000) + 28)
    end
    P.filterFlow:Layout()
    P.filterCol:Layout()
end

-------------------------------------------------------------------------------
-- Rodape do item: conferir -> comprar
-------------------------------------------------------------------------------
local function Buy()
    local q = NS.Scan.Quote()
    -- outra cotacao (ou nenhuma) que nao a do botao: mostra antes de valer
    if not q or q ~= seenQuote then return AHTab.Refresh() end
    if NS.Clock() - max(q.at or 0, seenAt or 0) < BUY_GUARD then return end
    Report(NS.Scan.Buy())
end

local function BuildDetail(body)
    local box = Kit.Section(body, nil, 300, 96)
    box:SetPoint("BOTTOMLEFT")
    box:SetPoint("BOTTOMRIGHT")
    P.detail = box
    P.icon = Kit.ItemIcon(box.body, 36)
    P.icon:SetPoint("TOPLEFT")
    P.right = CreateFrame("Frame", nil, box.body)
    P.right:SetPoint("TOPLEFT", 46, 0)
    P.right:SetPoint("TOPRIGHT")
    P.right:SetHeight(76)
    local col = Kit.Stack(P.right, 4)
    P.col = col
    P.name = col:Add(Kit.Text(P.right, 14, "gold"):Wrap(), nil, 0, true)
    P.gives = col:Add(Kit.Text(P.right, 11, "dim"):Wrap(), nil, 0, true)
    P.price = col:Add(Kit.Text(P.right, 12, "text"):Wrap(), nil, 0, true)
    P.acts = col:Add(Kit.Flow(P.right, 300, 8), 7, 0, true)
    P.check = P.acts:Add(Kit.Button(P.acts, "Conferir", nil, 26, function()
        local nextRow = NS.Scan.State().next
        Inspect(nextRow or selected)
    end, { "Procura este item na AH agora e mostra o preço de verdade.", "Não compra nada." }))
    P.buy = P.acts:Add(Kit.Button(P.acts, "Comprar", nil, 26, Buy, function()
        if not NS.Scan.Quote() then return { "Compra um leilão.", "Primeiro clique em Conferir." } end
        return { "Compra este leilão, pelo preço do botão. Um clique, um leilão.", "O item chega pelo correio." }
    end, "primary"))
    P.watch = P.acts:Add(Kit.Button(P.acts, "Vigiar no Mercador", nil, 26, function()
        if selected then
            local ok, why = NS.Scan.WatchInMercador(selected)
            if ok then Say("O snipe do Mercador agora procura este item.") end
            Report(ok, why)
        end
    end, "Entrega o item ao snipe do Mercador, até o preço de compre até.", "quiet"))
    P.upTo = NS.UI.DE.FlowText(P.acts, 12, "dim")
    local function Fit(h)
        P.right:SetHeight(max(1, h))
        box:SetHeight(max(56, ceil(h) + 19))
    end
    col.onHeight = Fit
    Fit(col.height)
end

local function StopTicker()
    if ticker then ticker:Cancel() end
    ticker = nil
end

-- So o botao Comprar: roda tambem no relogio da contagem.
local function DrawBuy()
    local q, state = NS.Scan.Quote(), NS.Scan.State()
    if q ~= seenQuote then seenQuote, seenAt = q, NS.Clock() end
    if q then
        local left = max(0, ceil((q["until"] or 0) - NS.Clock()))
        NS.UI.DE.Label(P.buy, NS.T("Comprar por %s (%d s)", NS.Money(q.price), left))
    else
        NS.UI.DE.Label(P.buy, state.mode == "comprando" and "Comprando..." or "Comprar")
    end
    P.buy:SetEnabled(q ~= nil)
    P.acts:Layout()
    if q and panel:IsVisible() then
        if not ticker then
            ticker = NS.Ticker(0.5, function()
                if not panel:IsVisible() then return StopTicker() end
                local had = seenQuote
                DrawBuy()
                if had and not seenQuote then AHTab.Refresh() end
            end)
        end
    else
        StopTicker()
    end
end

local function PriceLine(row, q)
    local parts = {}
    if q then
        parts[1] = NS.T("Mais barato agora: %s", Kit.Money(q.price))
        parts[2] = NS.T("lucro %s (est.)", Kit.Signed(q.profit))
        if q.loss then parts[3] = NS.T("risco %s", NS.UI.Tooltip.Percent(q.loss)) end
    elseif row.price then
        parts[1] = NS.T(row.src == "mercador" and not row.checked and "No Mercador: %s" or "Visto por %s", Kit.Money(row.price))
        if row.profit then parts[2] = NS.T("lucro %s (est.)", Kit.Signed(row.profit)) end
    else
        local why = row.reason and NS.Scan.ReasonText(row.reason) or ""
        parts[1] = why ~= "" and why or NS.T("sem preço")
    end
    local source = NS.UI.Tooltip.ValueSource(row.expected)
    parts[#parts + 1] = source and NS.T("preço dos materiais: %s", source) or NS.T("sem preço dos materiais")
    return concat(parts, " · ")
end

local function DrawBoughtDetail()
    local t = Table(NS.Scan.Totals())
    P.name:SetText(NS.T("%d compras: %s", t.count or 0, NS.Money(t.cost or 0)))
    P.gives:SetText(NS.T("Ainda por desencantar: %d, que custaram %s", t.pending or 0, NS.Money(t.pendingCost or 0)))
    local any = (Num(t.profit) or 0) ~= 0
    P.price:SetShown(any)
    P.price:SetText(any and NS.T("Lucro de tudo o que você já desencantou: %s (est.)", Kit.Signed(t.profit)) or "")
    P.icon:SetItem(nil)
end

local function DrawDetail(view)
    local q = NS.Scan.Quote()
    local state = NS.Scan.State()
    if q then selected = q.row end
    local row = selected
    local bought = view == "comprados"
    -- com letra grande a lista precisa mais do espaco (o que vira esta na dica)
    P.gives:SetShown(bought or (row ~= nil and FontScale() <= 1.3))
    P.price:SetShown(bought or row ~= nil)
    P.acts:SetShown(not bought)
    P.icon:SetShown(not bought and row ~= nil)
    P.right:SetPoint("TOPLEFT", (not bought and row) and 46 or 0, 0)
    if bought then
        DrawBoughtDetail()
    elseif row then
        P.icon:SetItem(row.link or row.id)
        P.name:SetText(NameText(row))
        P.gives:SetText(row.expected and NS.T("Vira: %s", NS.UI.Tooltip.YieldText(row.expected)) or NS.T("sem dados do item"))
        P.price:SetText(PriceLine(row, q))
    else
        P.name:SetText("Clique numa linha para conferir o preço ao vivo. Comprar é outro clique.")
    end
    if not bought then
        NS.UI.DE.Label(P.check, state.next and "Conferir o próximo" or "Conferir")
        P.check:SetEnabled((row ~= nil or state.next ~= nil) and state.mode ~= "conferindo" and state.mode ~= "comprando")
        P.watch:SetShown(row ~= nil and type(_G.MercadorNS) == "table")
        P.upTo:SetShown(row ~= nil and row.maxPay ~= nil)
        P.upTo:Set(row and row.maxPay and NS.T("compre até %s (est.)", NS.Money(row.maxPay)) or "")
        DrawBuy()
    else
        StopTicker()
    end
    P.col:Layout()
end

-------------------------------------------------------------------------------
-- Estado vazio
-------------------------------------------------------------------------------
local HIDDEN = {
    { "sem_preco", "%d sem preço de material" }, { "preco_velho", "%d com preço de material velho" },
    { "preco_fraco", "%d com preço de material de poucos leilões" }, { "prejuizo", "%d sem o lucro mínimo" }, { "caro", "%d acima do preço máximo" },
    { "risco", "%d arriscados demais" }, { "carregando", "%d ainda carregando" },
}

local function HiddenText(hidden)
    local parts, total, known = {}, 0, 0
    for _, n in pairs(type(hidden) == "table" and hidden or {}) do total = total + (Num(n) or 0) end
    for _, def in ipairs(HIDDEN) do
        local n = type(hidden) == "table" and Num(hidden[def[1]]) or 0
        if n > 0 then
            known = known + n
            parts[#parts + 1] = NS.T(def[2], n)
        end
    end
    if total > known then parts[#parts + 1] = NS.T("%d por outros motivos", total - known) end
    return concat(parts, ", "), total
end

local function StartFull() Report(NS.Scan.Start("completa")) end
local function ReadMats() Report(NS.Scan.ReadMats()) end

-- -> texto, rotulo do botao, acao
local function EmptyFor(view, hidden, state)
    if view == "comprados" then
        return "Nada comprado por aqui ainda.", "Ver achados", function() SetView("achados") end
    elseif view == "lista" then
        return "Sua lista está vazia. Em Achados, o botão + lista guarda um item para a busca rápida.", "Ver achados",
            function() SetView("achados") end
    end
    if NS.Scan.IsRunning() then return state.text, "Parar", function() NS.Scan.Stop() AHTab.Refresh() end end
    if NS.DE.BestCase({ 2, 3, 4 }) <= 0 then
        return "Ainda não sei o preço de nenhum material. Sem isso não dá para dizer o que vale a pena.",
            "Ler preços dos materiais", ReadMats
    end
    if NS.DE.BestCase({ 2, 3, 4 }, true) <= 0 then
        return "Os preços de material que tenho são velhos ou de poucos leilões. Leia de novo antes de comprar.",
            "Ler preços dos materiais", ReadMats
    end
    if view == "candidatos" then
        local _, pending, why = NS.Scan.Candidates()
        if why then return NS.T("%s: os candidatos vêm dos dados dele.", why), "Procurar tudo", StartFull end
        if (Num(pending) or 0) > 0 then return NS.T("lendo dados do Mercador: faltam %d itens", pending) end
        return "Pelos dados do Mercador, nada dá lucro agora.", "Procurar tudo", StartFull
    end
    local text, total = HiddenText(hidden)
    if total > 0 then
        return NS.T("Nada com lucro agora. Escondidos: %s.", text), "Mexer nos filtros", function()
            filtering = true
            AHTab.Refresh()
        end
    end
    return "Clique em Procurar tudo: vejo armas e armaduras da AH, do mais barato ao mais caro, e mostro só o que dá lucro desencantando.",
        "Procurar tudo", StartFull
end

-------------------------------------------------------------------------------
-- Montagem do painel
-------------------------------------------------------------------------------
local TOGGLES = {
    { "q2", "Verdes", "Procurar itens verdes (incomuns)." },
    { "q3", "Azuis", "Procurar itens azuis (raros)." },
    { "q4", "Épicos", "Procurar itens épicos." },
    { "weapon", "Armas", "Procurar armas." },
    { "armor", "Armaduras", "Procurar armaduras, joias e escudos." },
}
local TABS = {
    { "achados", "Achados", "O que a última busca achou com lucro." },
    { "lista", "Minha lista", "Os itens que você guardou para vigiar." },
    { "candidatos", "Candidatos", "Pelos dados do Mercador, o que deve dar lucro. Funciona com a AH fechada." },
    { "comprados", "Comprados", "O que você comprou aqui para desencantar." },
}

local function BuildPanel()
    Kit = NS.Kit
    local ah = AHFrame()
    panel = Kit.Panel(ah)
    panel:Hide()
    AHTab.frame = panel
    -- abaixo do retrato do leiloeiro; por cima do conteudo, abaixo da moldura
    panel:SetPoint("TOPLEFT", ah, "TOPLEFT", 4, -58)
    panel:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -4, 4)
    panel:SetFrameLevel((Num(ah:GetFrameLevel()) or 1) + 200)
    local body = panel.body

    local search = Kit.Flow(body, 700, 6)
    search:SetPoint("TOPLEFT")
    search:SetPoint("TOPRIGHT")
    P.search = search
    P.full = search:Add(Kit.Button(search, "Procurar tudo", nil, 24, StartFull,
        { "Lê armas e armaduras da AH, do mais barato ao mais caro.", "Não compra nada." }))
    P.quick = search:Add(Kit.Button(search, "Busca rápida", nil, 24, function() Report(NS.Scan.Start("rapida")) end,
        { "Confere só a sua lista e os candidatos do Mercador.", "Leva poucos segundos." }))
    P.mats = search:Add(Kit.Button(search, "Ler preços", nil, 24, ReadMats,
        { "Lê na AH o preço de todos os materiais de encantamento.", "É dele que sai a conta do lucro." }))
    P.stop = search:Add(Kit.Button(search, "Parar", nil, 24, function()
        NS.Scan.Stop()
        AHTab.Refresh()
    end, "Para a leitura. O que já foi achado fica."))
    P.drawToggles = NS.UI.DE.Toggles(search, "ah", TOGGLES)

    local views = Kit.Flow(body, 700, 6)
    views:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -7)
    views:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 0, -7)
    P.views, P.viewButtons = views, {}
    for i, def in ipairs(TABS) do
        P.viewButtons[i] = views:Add(Kit.Button(views, def[2], nil, 24, function() SetView(def[1]) end, def[3], "quiet"))
    end
    P.filterButton = views:Add(Kit.Button(views, "Filtros", nil, 24, function()
        filtering = not filtering
        AHTab.Refresh()
    end, "Lucro mínimo, preço máximo, risco, gasto por sessão."))
    P.filterButton:SetIcon("filter")

    P.status = Kit.Text(body, 12, "text"):Fit(600)
    P.status:SetPoint("TOPLEFT", views, "BOTTOMLEFT", 2, -7)

    BuildDetail(body)
    P.main = CreateFrame("Frame", nil, body)
    P.main:SetPoint("TOPLEFT", P.status, "BOTTOMLEFT", -2, -6)
    P.main:SetPoint("BOTTOMRIGHT", P.detail, "TOPRIGHT", 0, 8)
    P.empty = Kit.Empty(P.main, "", "Procurar tudo", StartFull)
    P.wide = CreateFrame("Frame", nil, body)
    P.wide:SetPoint("TOPLEFT", P.status, "BOTTOMLEFT", -2, -8)
    P.wide:SetPoint("BOTTOMRIGHT")
    BuildFilters(P.wide)

    -- rodape: gasto a esquerda, o que falta desencantar a direita
    P.ready = Kit.Button(panel, "", nil, 21, function()
        local _, by = NS.Queue.Count()
        if type(by) == "table" and (by.bought or 0) > 0 then
            local w = NS.UI.QueueWindow
            if w and w.Open then w.Open(false) end
        else
            Say("As peças compradas chegam pelo correio: pegue-as primeiro.", "warn")
        end
    end, "Abre a janela de desencantar com o que você comprou.", "quiet")
    P.ready:SetPoint("BOTTOMRIGHT", -24, 11)
    panel.footer:ClearAllPoints()
    panel.footer:SetPoint("BOTTOMLEFT", 26, 17)
    panel.footer:SetPoint("BOTTOMRIGHT", P.ready, "BOTTOMLEFT", -12, 6)

    panel:OnShowRefresh(AHTab.Refresh)
    panel:HookScript("OnHide", NS.Wrap(function()
        StopTicker()
        Kit.CloseMenus()
    end))
    panel:HookScript("OnSizeChanged", NS.Wrap(function() Kit.Queue(AHTab) end))
end

-------------------------------------------------------------------------------
-- Desenho
-------------------------------------------------------------------------------
-- quantos candidatos: a conta passa por todo o Mercador, entao vale 5 s
local candidateCount, candidateAt = 0, nil

local function Counts(view, rows, state)
    local now = NS.Clock()
    if view == "candidatos" then
        candidateCount, candidateAt = #rows, now
    elseif not candidateAt or now - candidateAt > 5 then
        candidateCount, candidateAt = #Table((NS.Scan.Rows("candidatos"))), now
    end
    return {
        achados = view == "achados" and #rows or Num(state.found) or 0,
        lista = view == "lista" and #rows or #Table((NS.Scan.Rows("lista"))),
        candidatos = candidateCount,
        comprados = Num(Table(NS.Scan.Totals()).count) or 0,
    }
end

local function DrawFooter()
    local spent, budget = Num(NS.Scan.Spent()) or 0, Num(Opt().budget) or 0
    local text = NS.T("Gastou nesta sessão: %s", NS.Money(spent))
    if budget > 0 then text = text .. " " .. NS.T("de %s", NS.Money(budget)) end
    panel.footer:SetText(text)
    local _, by = NS.Queue.Count()
    local ready = type(by) == "table" and Num(by.bought) or 0
    local coming = max(0, #Table(NS.Scan.Pending()) - ready)
    local parts = {}
    if ready > 0 then parts[1] = NS.T("Prontos para desencantar: %d", ready) end
    if coming > 0 then parts[#parts + 1] = NS.T("no correio: %d", coming) end
    NS.UI.DE.Label(P.ready, concat(parts, " · "))
    P.ready:SetShown(#parts > 0)
end

local function DrawRows(view, state)
    local rows, hidden = NS.Scan.Rows(view)
    rows = Table(rows)
    -- a linha escolhida pode ter sido refeita por uma busca nova
    if selected and view ~= "comprados" then
        local same
        for _, row in ipairs(rows) do
            if row == selected then same = row break end
            if row.key == selected.key then same = same or row end
        end
        local q = NS.Scan.Quote()
        if same then selected = same elseif not (q and q.row == selected) and state.next ~= selected then
            -- saiu da lista (nao vale mais): segue no rodape com o motivo
            if not selected.checked then selected = nil end
        end
    end
    local list = ListFor(view)
    list:SetItems(rows)
    list:SetShown(#rows > 0)
    P.empty:SetShown(#rows == 0)
    if #rows == 0 then
        local text, label, run = EmptyFor(view, hidden, state)
        P.empty:SetText(text)
        P.empty.button:SetShown(label ~= nil)
        if label then
            NS.UI.DE.Label(P.empty.button, label)
            P.empty.button:SetOnClick(run)
        end
    end
    return rows
end

function AHTab.Refresh()
    if not panel or P.broken or not panel:IsVisible() then return end
    local state = NS.Scan.State()
    local running = NS.Scan.IsRunning()
    local view = View()
    P.full:SetEnabled(not running)
    P.quick:SetEnabled(not running)
    P.mats:SetEnabled(not running)
    P.stop:SetEnabled(running or state.mode == "conferindo")
    P.drawToggles()
    P.search:Layout()
    P.status:Fit(max(100, (panel.body:GetWidth() or 0) - 6))
    P.status:SetText(state.text ~= "" and (state.text:gsub("^%l", string.upper)) or "Clique em Procurar tudo para ler a AH.")

    P.main:SetShown(not filtering)
    P.detail:SetShown(not filtering)
    P.wide:SetShown(filtering)
    P.filterButton:SetOn(filtering)
    local rows = {}
    if filtering then
        DrawFilters()
        StopTicker()
    else
        rows = DrawRows(view, state)
        DrawDetail(view)
        ListFor(view):SetShown(#rows > 0)
    end
    local counts = Counts(filtering and "" or view, rows, state)
    for i, def in ipairs(TABS) do
        NS.UI.DE.Label(P.viewButtons[i], NS.T(def[2]) .. "  " .. counts[def[1]])
        P.viewButtons[i]:SetOn(not filtering and view == def[1])
    end
    P.views:Layout()
    DrawFooter()
end

-------------------------------------------------------------------------------
-- A aba embaixo da janela
-------------------------------------------------------------------------------
local function Library()
    local stub = _G.LibStub
    if stub == nil then return nil end
    local ok, found = pcall(stub, "LibAHTab-1-0", true)
    if ok and type(found) == "table" and found.CreateTab and found.DoesIDExist and found.SetSelected then return found end
end

local function HasTab(l)
    local ok, yes = pcall(l.DoesIDExist, l, TAB_ID)
    return ok and yes and true or false
end

-- O botao de aba mais a direita na linha das abas do jogo (inclui o de outros
-- addons que nao usam a biblioteca): o nosso vem depois dele.
local function LastTab(ah)
    local best = type(ah.Tabs) == "table" and ah.Tabs[#ah.Tabs] or nil
    if not best then return nil end
    local top, right = Num(best:GetTop()), Num(best:GetRight())
    if not top or not right then return best end
    local function Look(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if child ~= ownTab and child ~= panel and type(child) == "table" and child:IsShown() then
                local t, r = Num(child:GetTop()), Num(child:GetRight())
                if child:GetObjectType() == "Button" and t and r and r > right and math.abs(t - top) < 6 then
                    best, right = child, r
                end
                if depth < 2 then Look(child, depth + 1) end
            end
        end
    end
    pcall(Look, ah, 1)
    return best
end

local function PlaceOwnTab()
    local ah = AHFrame()
    if not (ownTab and ah) then return end
    ownTab:SetShown(Opt().tab ~= false)
    local last = LastTab(ah)
    ownTab:ClearAllPoints()
    if last then
        ownTab:SetPoint("TOPLEFT", last, "TOPRIGHT", 3, 0)
    else
        ownTab:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 12, 0)
    end
end

local function Template(name, ...)
    local fn = _G[name]
    if type(fn) == "function" then pcall(fn, ...) end
end

local covered               -- aba do jogo que estava escolhida quando a nossa abriu

local function HideOwn()
    if panel and panel:IsShown() then panel:Hide() end
    if ownTab then Template("PanelTemplates_DeselectTab", ownTab) end
    local ah = AHFrame()
    -- o jogo so repinta as abas quando o modo muda; no mesmo modo, a aba dele
    -- ficaria apagada
    if covered and ah and covered.mode == ah.displayMode then Template("PanelTemplates_SelectTab", covered.tab) end
    covered = nil
end

local function ShowOwn()
    local ah = AHFrame()
    if not ah or not panel then return end
    if not covered then
        for _, tab in ipairs(type(ah.Tabs) == "table" and ah.Tabs or {}) do
            -- a aba escolhida do jogo fica desligada
            if tab:IsEnabled() == false then covered = { tab = tab, mode = ah.displayMode } end
            Template("PanelTemplates_DeselectTab", tab)
        end
    end
    Template("PanelTemplates_SelectTab", ownTab)
    panel:Show()
end

local function CreateOwnTab(ah)
    local ok, tab = pcall(CreateFrame, "Button", "EncantadorAHTabButton", ah, "AuctionHouseFrameDisplayModeTabTemplate")
    if ok and tab then
        ownTab = tab
        tab:SetText(NS.T("Desencantar"))
        Template("PanelTemplates_TabResize", tab, 20, nil, 70)
        Template("PanelTemplates_DeselectTab", tab)
        tab:SetScript("OnClick", NS.Wrap(ShowOwn))
    else
        ownTab = Kit.Button(ah, "Desencantar", nil, 26, ShowOwn)
    end
    Kit.Tooltip(ownTab, "Encantador: desencantar", "Itens baratos da AH que rendem mais em material.")
    if type(ah.SetDisplayMode) == "function" and hooksecurefunc then
        hooksecurefunc(ah, "SetDisplayMode", NS.Wrap(function(_, mode)
            if type(mode) == "table" and #mode > 0 then HideOwn() end
        end))
    end
    ah:HookScript("OnHide", NS.Wrap(HideOwn))
end

local function Create()
    local ah = AHFrame()
    BuildPanel()
    local l = Library()
    if l then
        if not HasTab(l) then
            pcall(l.CreateTab, l, TAB_ID, panel, NS.T("Desencantar"), NS.T("Encantador: desencantar"))
        end
        if HasTab(l) then
            lib = l
            return
        end
    end
    CreateOwnTab(ah)
end

-- true = a aba existe
local function Ensure()
    if made then return not P.broken end
    if Opt().tab == false or not AHFrame() then return false end
    made = true
    if not NS.Safe(Create) then
        P.broken = true
        if panel then panel:Hide() end
        NS.Print("esta tela deu erro, veja /enc erros")
    end
    return not P.broken
end

-- A janela da AH e um addon do jogo carregado na hora: pode chegar um instante
-- depois do aviso. O quadro seguinte tambem deixa os outros criarem as deles.
local function Prepare(tries)
    if not AHFrame() then
        if tries > 0 then NS.After(0.1, function() Prepare(tries - 1) end) end
        return
    end
    if Ensure() then PlaceOwnTab() end
end

NS.On("AUCTION_HOUSE_SHOW", function() NS.After(0, function() Prepare(20) end) end)

function AHTab.IsShown() return panel ~= nil and panel:IsVisible() == true end

function AHTab.Open()
    local ah = AHFrame()
    if not ah or not ah:IsShown() then
        NS.Kit.Toast("Abra a casa de leilões primeiro.", "warn")
        return false
    end
    if Opt().tab == false then
        NS.Kit.Toast("A aba Desencantar está desligada nas opções.", "warn")
        return false
    end
    if not Ensure() then return false end
    if lib then
        if not pcall(lib.SetSelected, lib, TAB_ID) then return false end
    else
        PlaceOwnTab()
        ShowOwn()
    end
    return AHTab.IsShown()
end

local function Soon() if panel and not P.broken then NS.Kit.Queue(AHTab) end end
for _, signal in ipairs({ "SCAN", "AH", "PRECOS", "COMPRAS_DE", "FILA", "TEMA" }) do NS.Listen(signal, Soon) end
local function LibButton()
    if not (lib and lib.GetButton) then return nil end
    local ok, b = pcall(lib.GetButton, lib, TAB_ID)
    return ok and type(b) == "table" and b or nil
end
NS.Listen("IDIOMA", function()
    local tab = LibButton() or ownTab
    if tab and not tab._kitButton then
        pcall(tab.SetText, tab, NS.T("Desencantar"))
        Template("PanelTemplates_TabResize", tab, 20, nil, 70)
    end
    Soon()
end)
NS.Listen("OPCAO", function(_, section, key)
    if section == "ah" and key == "tab" then
        -- ligada com a AH aberta: cria ja. Desligada: esconde o botao.
        local ah = AHFrame()
        if Opt().tab ~= false then
            if ah and ah:IsShown() then Prepare(0) end
        elseif panel and panel:IsShown() and not lib then
            HideOwn()
        end
        if ownTab then ownTab:SetShown(Opt().tab ~= false) end
        local b = LibButton()
        if b then b:SetShown(Opt().tab ~= false) end
    end
    if section == "ah" or section == "ui" or section == "de" or section == "prices" then
        candidateAt = nil
        Soon()
    end
end)

NS.Slash("ah", function() AHTab.Open() end, "abre a aba Desencantar da casa de leilões")

NS.Locale.Add({
    ["preço velho"] = "old price",
    ["Preço velho: o preço dos materiais tem mais de %d h. Leia os preços de novo."] = "Old price: the material prices are over %d h old. Read the prices again.",
    ["tabela sem fonte"] = "table without source",
    ["Tabela sem fonte: não há dado confirmado do que sai neste nível de item."] = "Table without source: there is no confirmed data for what this item level gives.",
    ["poucos leilões"] = "few auctions",
    ["Poucos leilões: um dos materiais quase não estava à venda, e o preço dele não conta para comprar."] =
        "Few auctions: one of the materials was barely for sale, and its price does not count for buying.",
    ["%d com preço de material velho"] = "%d with an old material price",
    ["%d com preço de material de poucos leilões"] = "%d with a material price from few auctions",
    ["Os preços de material que tenho são velhos ou de poucos leilões. Leia de novo antes de comprar."] =
        "The material prices I have are old or from few auctions. Read them again before buying.",
    ["Poucos leilões: só %d de %s à venda, o preço pode ser falso."] = "Few auctions: only %d of %s for sale, the price may be fake.",
    ["compre até (est.)"] = "buy up to (est.)",
    ["chance de perder dinheiro (est.)"] = "chance of losing money (est.)",
    ["Preço do Mercador, há %d h: confira na AH."] = "Mercador's price, %d h ago: check it on the AH.",
    ["O Mercador guarda um preço por item: não separa sufixo nem nível."] = "Mercador keeps one price per item: it does not tell suffixes or levels apart.",
    ["Agora: %s"] = "Now: %s",
    ["Clique: conferir o preço ao vivo. Não compra."] = "Click: check the live price. Does not buy.",
    ["Preço"] = "Price", ["O leilão mais barato visto."] = "The cheapest auction seen.",
    ["Vira"] = "Gives",
    ["Estimativa: média dos materiais que saem, já sem a taxa da AH. Fonte e idade na dica da linha."] = "Estimate: average of the materials that come out, after the AH cut. Source and age in the row's tooltip.",
    ["Lucro"] = "Profit",
    ["Estimativa: o que vira menos o preço do leilão."] = "Estimate: what it gives minus the auction's price.",
    ["Retorno"] = "Return", ["Estimativa: lucro sobre o preço pago."] = "Estimate: profit over the price paid.",
    ["Risco"] = "Risk", ["Estimativa: chance de um desencante render menos que o preço."] = "Estimate: chance of a disenchant giving less than the price.",
    ["Qtd."] = "Qty", ["Quantos leilões deste item estão à venda."] = "How many auctions of this item are up.",
    ["+ lista"] = "+ list", ["na lista"] = "on list",
    ["Já está na sua lista."] = "Already on your list.",
    ["Guarda o item na sua lista: a busca rápida procura só ele e os candidatos."] = "Saves the item on your list: the quick search looks only for the list and the candidates.",
    ["Compre até"] = "Buy up to", ["O mais que você quer pagar. Vazio: a conta do addon."] = "The most you want to pay. Empty: the add-on's figure.",
    ["Agora"] = "Now", ["Tirar da lista"] = "Remove from the list", ["vale a pena"] = "worth it",
    ["desencantado"] = "disenchanted", ["ficou com você"] = "you kept it", ["no correio"] = "in the mail",
    ["Pagou"] = "Paid", ["Situação"] = "Status",
    ["Estimativa na hora da compra, já sem a taxa da AH."] = "Estimate when you bought it, after the AH cut.",
    ["Ficar com ela"] = "Keep it",
    ["Ficar com %s? Ela deixa de contar como comprada para desencantar."] = "Keep %s? It will no longer count as bought to disenchant.",
    ["Você decidiu usar ou vender a peça: ela sai da conta de desencantar. Pergunta antes."] = "You decided to use or sell the piece: it leaves the disenchant count. Asks first.",
    ["comprado por"] = "bought for", ["personagem"] = "character",
    ["Lucro mínimo (est.)"] = "Minimum profit (est.)",
    ["Só mostra o que deve render pelo menos isto por item."] = "Shows only what should earn at least this per item.",
    ["Retorno mínimo (%)"] = "Minimum return (%)",
    ["Lucro estimado sobre o preço. 20 = pagar 1g e ganhar 20s."] = "Estimated profit over the price. 20 = pay 1g and earn 20s.",
    ["Preço máximo"] = "Maximum price",
    ["O mais que você paga por um item. Vazio: sem limite."] = "The most you pay for one item. Empty: no limit.",
    ["Risco máximo (%)"] = "Maximum risk (%)",
    ["Maior chance aceita de um desencante render menos que o preço. 100 = qualquer uma."] = "Largest accepted chance of a disenchant giving less than the price. 100 = any.",
    ["Vendas por dia"] = "Sales per day",
    ["O material principal precisa vender pelo menos isto por dia no Mercador. Vazio: tanto faz."] = "The main material must sell at least this many per day in Mercador. Empty: any.",
    ["Dias para vender"] = "Days to sell",
    ["O material mais lento pode levar até tantos dias para vender. Vazio: tanto faz."] = "The slowest material may take this many days to sell. Empty: any.",
    ["Gasto por sessão"] = "Spend per session",
    ["Para de comprar ao chegar neste total. Vazio: sem limite."] = "Stops buying at this total. Empty: no limit.",
    ["Páginas da AH"] = "AH pages",
    ["Até onde a busca completa lê, de 1 a 100."] = "How far the full search reads, 1 to 100.",
    ["Valem para a busca, os candidatos e a sua lista. Tudo aqui é estimativa: a média dos materiais pelos preços de agora."] = "They apply to the search, the candidates and your list. Everything here is an estimate: the average of the materials at current prices.",
    ["sem limite"] = "no limit", ["tanto faz"] = "any",
    ["Voltar para a lista"] = "Back to the list",
    ["Os filtros já estão valendo."] = "The filters already apply.",
    ["Conferir"] = "Check", ["Conferir o próximo"] = "Check the next one",
    ["Procura este item na AH agora e mostra o preço de verdade."] = "Looks for this item on the AH now and shows the real price.",
    ["Não compra nada."] = "Buys nothing.",
    ["Comprar"] = "Buy", ["Comprando..."] = "Buying...",
    ["Compra um leilão."] = "Buys one auction.", ["Primeiro clique em Conferir."] = "Click Check first.",
    ["Compra este leilão, pelo preço do botão. Um clique, um leilão."] = "Buys this auction, at the price on the button. One click, one auction.",
    ["O item chega pelo correio."] = "The item arrives in the mail.",
    ["Vigiar no Mercador"] = "Watch in Mercador",
    ["O snipe do Mercador agora procura este item."] = "Mercador's snipe now looks for this item.",
    ["Entrega o item ao snipe do Mercador, até o preço de compre até."] = "Hands the item to Mercador's snipe, up to the buy-up-to price.",
    ["Comprar por %s (%d s)"] = "Buy for %s (%d s)",
    ["Mais barato agora: %s"] = "Cheapest now: %s",
    ["No Mercador: %s"] = "In Mercador: %s", ["Visto por %s"] = "Seen for %s",
    ["preço dos materiais: %s"] = "material prices: %s",
    ["%d compras: %s"] = "%d purchases: %s",
    ["Ainda por desencantar: %d, que custaram %s"] = "Still to disenchant: %d, which cost %s",
    ["Lucro de tudo o que você já desencantou: %s (est.)"] = "Profit of everything you have disenchanted: %s (est.)",
    ["Vira: %s"] = "Gives: %s", ["sem dados do item"] = "no item data",
    ["Clique numa linha para conferir o preço ao vivo. Comprar é outro clique."] = "Click a row to check the live price. Buying is another click.",
    ["compre até %s (est.)"] = "buy up to %s (est.)",
    ["%d sem preço de material"] = "%d without a material price", ["%d sem o lucro mínimo"] = "%d under the minimum profit",
    ["%d acima do preço máximo"] = "%d over the maximum price", ["%d arriscados demais"] = "%d too risky",
    ["%d ainda carregando"] = "%d still loading", ["%d por outros motivos"] = "%d for other reasons",
    ["Nada comprado por aqui ainda."] = "Nothing bought here yet.", ["Ver achados"] = "See finds",
    ["Sua lista está vazia. Em Achados, o botão + lista guarda um item para a busca rápida."] = "Your list is empty. In Finds, the + list button saves an item for the quick search.",
    ["Parar"] = "Stop",
    ["Ainda não sei o preço de nenhum material. Sem isso não dá para dizer o que vale a pena."] = "I don't know the price of any material yet. Without it I can't tell what is worth it.",
    ["Ler preços dos materiais"] = "Read material prices",
    ["%s: os candidatos vêm dos dados dele."] = "%s: the candidates come from its data.",
    ["Pelos dados do Mercador, nada dá lucro agora."] = "By Mercador's data, nothing is profitable now.",
    ["Nada com lucro agora. Escondidos: %s."] = "Nothing profitable now. Hidden: %s.",
    ["Mexer nos filtros"] = "Change the filters",
    ["Clique em Procurar tudo: vejo armas e armaduras da AH, do mais barato ao mais caro, e mostro só o que dá lucro desencantando."] = "Click Search all: I read the AH's weapons and armor, cheapest first, and show only what is profitable to disenchant.",
    ["Procurar itens verdes (incomuns)."] = "Search green (uncommon) items.",
    ["Procurar itens azuis (raros)."] = "Search blue (rare) items.",
    ["Procurar itens épicos."] = "Search epic items.",
    ["Armas"] = "Weapons", ["Procurar armas."] = "Search weapons.",
    ["Armaduras"] = "Armor", ["Procurar armaduras, joias e escudos."] = "Search armor, jewelry and shields.",
    ["Achados"] = "Finds", ["O que a última busca achou com lucro."] = "What the last search found profitable.",
    ["Minha lista"] = "My list", ["Os itens que você guardou para vigiar."] = "The items you saved to watch.",
    ["Candidatos"] = "Candidates",
    ["Pelos dados do Mercador, o que deve dar lucro. Funciona com a AH fechada."] = "What should be profitable by Mercador's data. Works with the AH closed.",
    ["Comprados"] = "Bought", ["O que você comprou aqui para desencantar."] = "What you bought here to disenchant.",
    ["Procurar tudo"] = "Search all",
    ["Lê armas e armaduras da AH, do mais barato ao mais caro."] = "Reads the AH's weapons and armor, cheapest first.",
    ["Busca rápida"] = "Quick search",
    ["Confere só a sua lista e os candidatos do Mercador."] = "Checks only your list and Mercador's candidates.",
    ["Leva poucos segundos."] = "Takes a few seconds.",
    ["Ler preços"] = "Read prices",
    ["Lê na AH o preço de todos os materiais de encantamento."] = "Reads the price of every enchanting material on the AH.",
    ["É dele que sai a conta do lucro."] = "The profit is worked out from it.",
    ["Para a leitura. O que já foi achado fica."] = "Stops reading. What was found stays.",
    ["Filtros"] = "Filters",
    ["Lucro mínimo, preço máximo, risco, gasto por sessão."] = "Minimum profit, maximum price, risk, spend per session.",
    ["As peças compradas chegam pelo correio: pegue-as primeiro."] = "Bought pieces arrive in the mail: collect them first.",
    ["Abre a janela de desencantar com o que você comprou."] = "Opens the disenchant window with what you bought.",
    ["Gastou nesta sessão: %s"] = "Spent this session: %s", ["de %s"] = "of %s",
    ["Prontos para desencantar: %d"] = "Ready to disenchant: %d", ["no correio: %d"] = "in the mail: %d",
    ["Clique em Procurar tudo para ler a AH."] = "Click Search all to read the AH.",
    ["Encantador: desencantar"] = "Encantador: disenchant",
    ["Itens baratos da AH que rendem mais em material."] = "Cheap AH items worth more as materials.",
    ["A aba Desencantar está desligada nas opções."] = "The Disenchant tab is switched off in the options.",
    ["abre a aba Desencantar da casa de leilões"] = "opens the auction house's Disenchant tab",
})
