-- Encantador - pagina "Compras": materiais que faltam e itens pra desencantar.
-- Contrato em docs/arq/60-ui.md secao 8. A tela so le e chama Shop e Scan; quem
-- compra na casa de leiloes e o jogador (aba propria ou janela do jogo).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local floor, max = math.floor, math.max

local Page = {}
NS.UI.Shop = Page

local P = NS.UI.PageKit         -- UI/Enchant.lua, que carrega antes
local Do, List, Num, Str = P.Do, P.List, P.Num, P.Str

local function Refresh() NS.Kit.Queue(Page) end

local function Main(...)
    local m = NS.UI.Main
    if m and m.Open then NS.Safe(m.Open, ...) end
end

local function MatName(m) return Str(m.name) or tostring(Do("Mats", "Name", m.id) or "?") end

local function Selected()
    local order = Do("Orders", "Selected")
    return type(order) == "table" and Str(order.key) and order or nil
end

-------------------------------------------------------------------------------
-- Materiais: botoes
-------------------------------------------------------------------------------
local function Search()
    local good, report = Do("Shop", "Search", List(Do("Shop", "Mine")))
    P.Tell(good, type(report) == "table" and report.text or nil, type(report) == "table" and report.text or nil)
end

local function ReadPrices()
    local good, why = Do("Scan", "ReadMats")
    P.Tell(good, why, "Lendo os preços dos materiais...")
end

local function Save(name, materials, owner)
    local good, text = Do("Shop", "SaveList", name, materials, owner)
    P.Tell(good, text, text)
    return good
end

local function SaveMenu(owner)
    local order = Selected()
    NS.Kit.Menu(owner, {
        { label = "Salvar no Auctionator", title = true },
        { label = "Minha lista", onClick = function() Save(NS.T("Minha lista"), List(Do("Shop", "Mine"))) end },
        { label = order and NS.T("Pedido de %s", Str(order.name) or order.key) or "Pedido do cliente selecionado", disabled = not order,
            onClick = function() Save(Str(order.name) or order.key, List(Do("Shop", "ForOrder", order.key)), order.key) end },
        { label = "Uma lista para cada favorita", onClick = function()
            local favs = List(Do("Shop", "ForFavs", "cada"))
            if #favs == 0 then return P.Tell(false, "nenhuma favorita ainda: clique na estrela de uma receita") end
            for _, f in ipairs(favs) do
                if not Save(P.Plain(f.name), List(f.materials)) then return end
            end
        end },
        { label = "Favoritas juntas", onClick = function() Save(NS.T("Favoritas"), List(Do("Shop", "ForFavs", "junto"))) end },
        { label = "Tudo que eu sei fazer", onClick = function() Save(NS.T("Tudo"), List(Do("Shop", "ForAll"))) end },
    })
end

local function CopyMenu(owner)
    local function Copy(format) return function()
        local text = Str(Do("Shop", "Text", List(Do("Shop", "Mine")), format))
        if not text then return P.Tell(false, "você já tem tudo") end
        NS.Kit.CopyBox(NS.T("Lista de compras"), text)
    end end
    NS.Kit.Menu(owner, {
        { label = "Como texto", tip = "Uma linha por material, para colar onde quiser", onClick = Copy("texto") },
        { label = "Para o TSM", tip = "Cole na busca do TradeSkillMaster", onClick = Copy("tsm") },
    })
end

local function EditPrice(pane, m)
    local id = m.id
    pane.money:Open(NS.T("Preço de %s", MatName(m)), Num(m.price), function(copper)
        Do("Prices", "SetManual", id, copper)
    end, Do("Prices", "Manual", id) and function() Do("Prices", "SetManual", id, nil) end or nil)
end

local function ClickMaterial(pane, m, button, row)
    if button == "RightButton" then
        NS.Kit.Menu(row, {
            { label = MatName(m), title = true },
            { label = "Pôr o preço à mão", onClick = function() EditPrice(pane, m) end },
            { label = "Procurar este na casa de leilões", disabled = m.vendor or m.bop, onClick = function() P.Tell(Do("Shop", "Open", m.id)) end },
        })
    elseif m.vendor then
        P.Tell(false, "este se compra num vendedor")
    else
        P.Tell(Do("Shop", "Open", m.id))
    end
end

local function MaterialTip(m, row)
    local lines = {
        { "Precisa", tostring(Num(m.need) or 0) }, { "Tem nas bolsas", tostring(Num(m.have) or 0) }, { "Falta", tostring(Num(m.missing) or 0) },
        NS.T("Preço estimado: %s", P.PriceLine(m.price, m.source, m.age)),
    }
    if m.vendor then lines[#lines + 1] = "Vendedor tem: não procuro na casa de leilões." end
    if m.bop then lines[#lines + 1] = "Preso ao pegar: não se compra." end
    lines[#lines + 1] = "Clique: procurar na casa de leilões. Botão direito: pôr o preço à mão."
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(MatName(m), 1, 0.82, 0)
    for _, l in ipairs(lines) do
        if type(l) == "table" then GameTooltip:AddDoubleLine(NS.T(l[1]), l[2], 1, 1, 1, 1, 0.92, 0.74)
        else GameTooltip:AddLine(NS.T(l), 1, 1, 1, true) end
    end
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Materiais: montagem
-------------------------------------------------------------------------------
local function BuildColumn(host)
    local R = NS.UI.Recipes
    if type(R) == "table" and type(R.Build) == "function" then
        local good, column = NS.Safe(R.Build, host, { mode = "compras" })
        if good and type(column) == "table" and type(column.Refresh) == "function" then return column end
        for _, child in ipairs({ host:GetChildren() }) do child:Hide() end
    end
    -- sem a coluna: uma lista simples de receitas, clique poe na lista
    local list = NS.Kit.List(host, {
        columns = { { key = "name", label = "Encantamento", flex = true } }, empty = "Nenhuma receita lida ainda.",
        draw = function(row, r) row.cells.name:SetText(tostring(Do("Prof", "Label", r.id) or r.name)) end,
        onClick = function(r) Do("Shop", "Add", r.id, 1) end,
    })
    list:ClearAllPoints()
    list:SetAllPoints(host)
    return { list = list, Refresh = function() list:SetItems(List(Do("Prof", "All", { learned = true }))) end }
end

local function BuildEnchants(pane, sec)
    local Kit = NS.Kit
    pane.enchants = Kit.List(sec.dock, {
        columns = {
            { key = "name", flex = true, minWidth = 110 },
            { key = "qty", width = 86 },
            { key = "go", width = 80 },
            { key = "x", width = 20 },
        },
        rowHeight = 26, empty = "",
        makeRow = function(row)
            row.qty = P.Stepper(row, function() return row.item and row.item.qty or 1 end, function(n)
                if row.item then Do("Shop", "Set", row.item.id, max(1, n)) end
            end, "Quantas vezes", true)
            row:Place(row.qty, "qty")
            row.go = Kit.Button(row, "Encantar", 78, 20, function()
                if not row.item then return end
                Do("Apply", "SelectRecipe", row.item.id)
                Main("encantar", "itens")
            end, function()
                return row.item and (Num(row.item.craftable) or 0) > 0 and "Abre a página Encantar com este encantamento escolhido"
                    or "Ainda faltam materiais para este"
            end, "quiet")
            row:Place(row.go, "go")
            row.x = Kit.IconButton(row, "close", 18, "Tirar da lista", function()
                if row.item then Do("Shop", "Set", row.item.id, 0) end
            end)
            row:Place(row.x, "x")
        end,
        draw = function(row, e)
            row.cells.name:SetText(tostring(Do("Prof", "Short", e.id) or e.name) .. "  "
                .. Kit.Hex("dim") .. tostring(Do("Prof", "Label", e.id) or "") .. "|r")
            row.qty:Refresh()
            row.go:SetEnabled((Num(e.craftable) or 0) > 0)
        end,
    })
    P.FullList(sec.dock:Add(pane.enchants, true), pane.area)
end

local function BuildMaterials(pane, sec)
    local Kit = NS.Kit
    pane.mats = Kit.List(sec.dock, {
        width = 500,
        columns = {
            { key = "have", label = "Tem/precisa", width = 80, align = "RIGHT", sortable = true, sortValue = function(m) return m.missing end,
                descFirst = true, tip = "O que já está nas bolsas e o total da lista" },
            { key = "name", label = "Material", flex = true, minWidth = 130, pad = 26, sortable = true, sortValue = MatName },
            { key = "price", label = "Cada (est.)", width = 78, align = "RIGHT", sortable = true, descFirst = true, tip = "Preço de compra estimado. Passe o mouse na linha para ver a fonte." },
            { key = "cost", label = "Custo (est.)", width = 80, align = "RIGHT", sortable = true, descFirst = true, tip = "Só do que falta comprar" },
        },
        rowHeight = 24, empty = "",
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row.icon.onClick = function(_, button) row:Click(button) end
            row:Place(row.icon, "name")
        end,
        onClick = function(m, button, row) ClickMaterial(pane, m, button, row) end,
        onEnter = MaterialTip,
        draw = function(row, m)
            local c, lack = row.cells, Num(m.missing) or 0
            c.have:SetColor(lack == 0 and "green" or "red")
            c.have:SetText((Num(m.have) or 0) .. "/" .. (Num(m.need) or 0))
            row.icon:SetItem(m.id)
            c.name:SetText(MatName(m) .. (m.vendor and Kit.Hex("dim") .. "  " .. NS.T("vendedor") .. "|r"
                or m.bop and Kit.Hex("red") .. "  " .. NS.T("preso ao pegar") .. "|r" or ""))
            c.price:SetText(m.price and Kit.Money(m.price) or "?")
            c.cost:SetText(lack == 0 and "-" or m.cost and Kit.Money(m.cost) or "?")
        end,
    })
    P.FullList(sec.dock:Add(pane.mats, true), pane.area)
end

local mats = { key = "materiais", label = "Materiais", tip = "O que falta comprar para o que você quer encantar" }
function mats.build(pane)
    local Kit = NS.Kit
    pane.left = CreateFrame("Frame", nil, pane)
    pane.right = CreateFrame("Frame", nil, pane)
    P.Split(pane, pane.left, pane.right, 0.42)
    pane.column = BuildColumn(pane.left)

    local foot = P.Dock(pane.right, "BOTTOM", 7)
    pane.foot = foot
    pane.money = P.MoneyBar(foot)
    pane.cost = foot:Note(14, "gold")
    local opt = foot:Flow(8)
    pane.useBags = P.CheckCell(opt, "Descontar o que está nas bolsas", "char:compras.useBags",
        "Desligado: mostra o total, como se as bolsas estivessem vazias", function() NS.Emit("COMPRAS") end)
    local act = foot:Flow(6)
    pane.search = act:Add(Kit.Button(act, "Procurar na AH", nil, 26, Search,
        { "Manda procurar tudo que falta.", "A casa de leilões precisa estar aberta." }, "primary"))
    pane.read = act:Add(Kit.Button(act, "Ler preços", nil, 26, ReadPrices, "Lê na casa de leilões o preço de todos os materiais de encantamento"))
    pane.save = act:Add(Kit.Button(act, "Salvar lista", nil, 26, SaveMenu, "Cria uma lista de compras no Auctionator"))
    pane.copy = act:Add(Kit.Button(act, "Copiar", nil, 26, CopyMenu, "Abre a lista em texto, para copiar"))
    pane.clear = act:Add(Kit.Button(act, "Limpar", nil, 26, function(self)
        Kit.Ask(self, "Limpar mesmo?", 3, function() Do("Shop", "Clear") end)
    end, "Tira todos os encantamentos da lista", "danger"))

    pane.area = P.Between(P.Column(pane.right), pane.right, nil, foot)
    pane.upper = pane.area:Group("Vou encantar")
    BuildEnchants(pane, pane.upper)
    pane.lower = pane.area:Group("Materiais")
    BuildMaterials(pane, pane.lower)
    pane.blank = P.Blank(pane.right)
end

local function AddFavourites()
    local favs = List(Do("Prof", "Favs"))
    if #favs == 0 then return P.Tell(false, "nenhuma favorita ainda: clique na estrela de uma receita") end
    for _, id in ipairs(favs) do Do("Shop", "Add", id, 1) end
end

function mats.refresh(pane)
    NS.Safe(pane.column.Refresh, pane.column)
    local list = List(Do("Shop", "List"))
    local some = #list > 0
    pane.area:SetShown(some)
    pane.foot:SetShown(some)
    pane.blank:Set(not some and "A lista está vazia. Clique em + Lista ao lado de um encantamento e eu mostro o que falta comprar e quanto custa." or nil,
        "Pôr as favoritas", AddFavourites)
    if not some then return end
    pane.enchants:SetAll(list, 26)
    pane.upper.note:SetText(NS.T(#list == 1 and "%d encantamento" or "%d encantamentos", #list))
    local need = List(Do("Shop", "Mine"))
    local lack = 0
    for _, m in ipairs(need) do if (Num(m.missing) or 0) > 0 then lack = lack + 1 end end
    pane.mats:SetAll(need, 24, true)
    pane.lower.note:SetText(lack == 0 and "você já tem tudo" or NS.T(lack == 1 and "falta %d" or "faltam %d", lack))
    local cost = Do("Shop", "Cost", need)
    pane.foot:Put(pane.cost, type(cost) == "table" and Str(cost.text) and cost.text .. "  (" .. NS.T("est.") .. ")" or "")
    pane.useBags.widget:Refresh()
    pane.search:SetEnabled(lack > 0)
end

-------------------------------------------------------------------------------
-- Para desencantar
-------------------------------------------------------------------------------
local VIEW = { candidatos = true, lista = true }
local view = "candidatos"

local function Pct(v) return Num(v) and NS.T("%d%%", floor(v + 0.5)) or "" end

local function RowTip(r, row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(Str(r.name) or "?", 1, 0.82, 0)
    local function Line(text) GameTooltip:AddLine(text, 1, 1, 1, true) end
    local e = type(r.expected) == "table" and r.expected or {}
    if #List(e.yields) > 0 then Line(NS.T("Vira (estimado, já sem a taxa da AH):")) end
    for _, y in ipairs(List(e.yields)) do
        local _, source, age = Do("Prices", "Get", y.id)
        Line("  " .. tostring(Do("DE", "YieldText", y) or "?") .. "  ·  " .. P.PriceLine(y.price, y.source or source, y.age or age))
    end
    if r.marketAge then Line(NS.T("Preço do item: %s", tostring(Do("Prices", "SourceText", "mercador", r.marketAge) or "Mercador"))) end
    local why = r.reason and Str(Do("Scan", "ReasonText", r.reason))
    if why then GameTooltip:AddLine(why, 1, 0.5, 0.35, true) end
    Line(NS.T("Botão direito: mais opções."))
    GameTooltip:Show()
end

local function ToList(r)
    local key, why = Do("Scan", "ListAdd", r)
    P.Tell(key, why, NS.T("%s está na sua lista", Str(r.name) or "?"))
end

local function EditMax(pane, r)
    local key = r.listKey or r.key
    pane.money:Open(NS.T("Pagar no máximo por %s", Str(r.name) or "?"), (Num(r.max) or 0) > 0 and r.max or Num(r.maxPay), function(copper)
        Do("Scan", "ListSetMax", key, copper)
    end, (Num(r.max) or 0) > 0 and function() Do("Scan", "ListSetMax", key, 0) end or nil)
end

local function OpenAH()
    local tab = NS.UI.AHTab
    if tab and tab.Open then NS.Safe(tab.Open) end
end

local function AHOpen()
    local s = Do("Scan", "State")
    return type(s) == "table" and s.open == true
end

local function RowMenu(pane, r, row)
    local listed = r.listed or view == "lista"
    NS.Kit.Menu(row, {
        { label = Str(r.name) or "?", title = true },
        not listed and { label = "Pôr na lista", onClick = function() ToList(r) end },
        listed and { label = "Pagar no máximo...", onClick = function() EditMax(pane, r) end },
        listed and { label = "Tirar da lista", onClick = function() Do("Scan", "ListRemove", r.listKey or r.key) end },
        { label = "Vigiar no Mercador", tip = "O snipe do Mercador passa a procurar este item até o preço máximo", onClick = function()
            P.Tell(Do("Scan", "WatchInMercador", r))
        end },
        { label = "Abrir na casa de leilões", disabled = not AHOpen(), onClick = OpenAH },
    })
end

local gear = { key = "desencantar", label = "Para desencantar", tip = "Itens que podem render mais desencantados do que custam" }
function gear.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    pane.top = top
    local bar = top:Flow(8)
    pane.bar = bar
    pane.view = bar:Add(Kit.Segmented(bar, {
        { value = "candidatos", label = "Candidatos", tip = "Pelos preços do Mercador, mesmo longe da casa de leilões" },
        { value = "lista", label = "Minha lista", tip = "O que você mandou procurar" },
    }, function() return view end, function(v)
        view = VIEW[v] and v or "candidatos"
        Refresh()
    end))
    pane.reload = bar:Add(Kit.Button(bar, "Atualizar", nil, 24, function()
        Do("Scan", "Candidates", true)
        Refresh()
    end, "Lê de novo os preços do Mercador"))
    pane.ah = bar:Add(Kit.Button(bar, "Abrir na casa de leilões", nil, 24, OpenAH, "Procurar e comprar, com o preço conferido na hora", "primary"))
    pane.clear = bar:Add(Kit.Button(bar, "Limpar lista", nil, 24, function()
        NS.Confirm(NS.T("Tirar os %d itens da sua lista de compra?", #List(Do("Scan", "Rows", "lista"))), function() Do("Scan", "ListClear") end)
    end, "Esvazia a sua lista", "danger"))
    pane.note = top:Note(12, "dim")
    local foot = P.Dock(pane, "BOTTOM")
    pane.money = P.MoneyBar(foot)

    pane.list = P.Between(Kit.List(pane, {
        width = 900,
        columns = {
            { key = "name", label = "Item", flex = true, minWidth = 150, pad = 26, sortable = true },
            { key = "ilvl", label = "Nv", width = 30, align = "RIGHT", sortable = true, descFirst = true, tip = "Nível do item" },
            { key = "price", label = "Preço", width = 68, align = "RIGHT", sortable = true },
            { key = "net", label = "Vira (est.)", width = 78, align = "RIGHT", sortable = true, descFirst = true, tip = "Valor médio dos materiais, já sem a taxa da AH" },
            { key = "profit", label = "Lucro (est.)", width = 86, align = "RIGHT", sortable = true, descFirst = true, tip = "O que vira menos o preço" },
            { key = "roi", label = "Retorno", width = 58, align = "RIGHT", sortable = true, descFirst = true, tip = "Lucro em relação ao preço pago" },
            { key = "loss", label = "Risco", width = 46, align = "RIGHT", sortable = true, tip = "Chance de um item sozinho dar prejuízo" },
            { key = "maxPay", label = "Até", width = 68, align = "RIGHT", sortable = true, descFirst = true, tip = "Compre até este preço para manter o seu lucro mínimo" },
            { key = "act", label = "", width = 64 },
        },
        rowHeight = 24, empty = "",
        sortKey = Str(P.Opt("ah.sortKey")), sortDesc = P.Opt("ah.sortDesc") ~= false,
        onSort = function(key, desc)
            P.SetOpt("ah.sortKey", key)
            P.SetOpt("ah.sortDesc", desc and true or false)
            Refresh()
        end,
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row.icon.onClick = function(_, button) row:Click(button) end
            row:Place(row.icon, "name")
            row.add = Kit.Button(row, "+ Lista", 62, 20, function() if row.item then ToList(row.item) end end, "Pôr na sua lista de compra", "quiet")
            row:Place(row.add, "act")
            row.x = Kit.IconButton(row, "close", 18, "Tirar da lista", function()
                if row.item then Do("Scan", "ListRemove", row.item.listKey or row.item.key) end
            end)
            row:Place(row.x, "act", "RIGHT")
        end,
        onClick = function(r, button, row) if button == "RightButton" then RowMenu(pane, r, row) end end,
        onEnter = RowTip,
        draw = function(row, r)
            local c, mine = row.cells, view == "lista"
            row.icon:SetItem(r.link or r.id)
            c.name:SetText(Kit.QualityHex(Num(r.quality) or 1) .. (Str(r.name) or "?") .. "|r")
            c.ilvl:SetText((Num(r.ilvl) or 0) > 0 and tostring(floor(r.ilvl)) or "")
            c.price:SetText(r.price and Kit.Money(r.price) or "-")
            c.net:SetText(r.net and Kit.Money(r.net) or "?")
            c.profit:SetText(r.profit and Kit.Signed(r.profit) or "-")
            c.roi:SetColor((Num(r.roi) or 0) > 0 and "green" or "dim")
            c.roi:SetText(Pct(r.roi))
            c.loss:SetColor("dim")
            c.loss:SetText(Num(r.loss) and Pct(r.loss * 100) or "")
            c.maxPay:SetColor((Num(r.max) or 0) > 0 and "accent" or "dim")
            c.maxPay:SetText(r.maxPay and NS.Money(r.maxPay) or "-")
            row.add:SetShown(not mine and not r.listed)
            row.x:SetShown(mine or r.listed == true)
        end,
    }), pane, top, foot)
    pane.blank = P.Blank(pane.list.view)
end

function gear.refresh(pane)
    pane.view:Refresh()
    local open = AHOpen()
    local rows, note, why, pending
    if view == "lista" then
        rows = List(Do("Scan", "Rows", "lista"))
        note = #rows > 0 and "Preços da última leitura da casa de leilões. Botão direito: pagar no máximo, vigiar no Mercador." or ""
    else
        rows, pending, why = Do("Scan", "Candidates")
        rows, pending = List(rows), Num(pending) or 0
        note = ""
        if #rows > 0 then
            note = NS.T("Preço do %s: confira na casa de leilões antes de comprar.", tostring(Do("Prices", "SourceText", "mercador", rows[1].marketAge) or "Mercador"))
        end
        if pending > 0 then note = note .. (note ~= "" and "  " or "") .. NS.T("Carregando %d itens...", pending) end
    end
    pane.reload:SetShown(view == "candidatos")
    pane.ah:SetShown(open)
    pane.clear:SetShown(view == "lista" and #rows > 0)
    pane.bar:Layout()
    pane.top:Put(pane.note, note)
    pane.list:SetItems(rows)
    if #rows > 0 then
        pane.blank:Set(nil)
    elseif view == "lista" then
        pane.blank:Set("Sua lista está vazia. Nos candidatos, clique em + Lista no que quiser procurar.", "Ver candidatos", function()
            view = "candidatos"
            Refresh()
        end)
    elseif Str(why) then
        pane.blank:Set(NS.T("Os candidatos saem dos preços do Mercador. %s.", NS.T(why)), "Tentar de novo", function() pane.reload:Click() end)
    elseif pending > 0 then
        pane.blank:Set("Carregando os itens...")
    else
        pane.blank:Set("Nenhum item dá lucro pelas suas regras agora. Dá para mudar o lucro mínimo em Opções.", "Abrir opções", function()
            local m = NS.UI.Main
            if m and m.OpenSetting then NS.Safe(m.OpenSetting, "ah.minProfit") end
        end)
    end
end

-------------------------------------------------------------------------------
P.Pages(Page, "compras", { mats, gear })
P.Follow(Page, { "COMPRAS", "PRECOS", "BOLSAS", "RECEITAS", "SCAN", "AH", "COMPRAS_DE", "PEDIDOS", "SELECAO", "OPCAO", "IDIOMA", "TEMA" })

-- Materiais que ainda faltam na minha lista.
function Page.Badge()
    local n = 0
    for _, m in ipairs(List(Do("Shop", "Mine"))) do
        if (Num(m.missing) or 0) > 0 then n = n + 1 end
    end
    return n > 0 and n or nil
end

function Page.Card()
    return { title = NS.T("Compras"), lines = {
        NS.T("Clique em + Lista ao lado de um encantamento: eu somo os materiais e desconto o que já está nas bolsas."),
        NS.T("Com a casa de leilões aberta, Procurar na AH busca tudo que falta de uma vez."),
        NS.T("Em Para desencantar ficam os itens que podem render mais do que custam."),
    } }
end

NS.Locale.Add({
    ["Compras"] = "Shopping", ["Materiais"] = "Materials", ["Para desencantar"] = "To disenchant",
    ["O que falta comprar para o que você quer encantar"] = "What is left to buy for the enchants you want",
    ["Itens que podem render mais desencantados do que custam"] = "Items that may be worth more disenchanted than they cost",
    ["Lendo os preços dos materiais..."] = "Reading material prices...",
    ["Salvar no Auctionator"] = "Save to Auctionator", ["Minha lista"] = "My list", ["Pedido de %s"] = "%s's order",
    ["Pedido do cliente selecionado"] = "Selected customer's order", ["Uma lista para cada favorita"] = "One list per favourite",
    ["nenhuma favorita ainda: clique na estrela de uma receita"] = "no favourites yet: click the star of a recipe",
    ["Favoritas juntas"] = "Favourites together", ["Favoritas"] = "Favourites", ["Tudo que eu sei fazer"] = "Everything I can make", ["Tudo"] = "All",
    ["você já tem tudo"] = "you already have everything", ["Lista de compras"] = "Shopping list",
    ["Como texto"] = "As text", ["Uma linha por material, para colar onde quiser"] = "One line per material, to paste anywhere",
    ["Para o TSM"] = "For TSM", ["Cole na busca do TradeSkillMaster"] = "Paste it in the TradeSkillMaster search",
    ["Preço de %s"] = "Price of %s", ["Pôr o preço à mão"] = "Set the price by hand",
    ["Procurar este na casa de leilões"] = "Search this one at the auction house",
    ["este se compra num vendedor"] = "this one is sold by a vendor",
    ["Precisa"] = "Need", ["Tem nas bolsas"] = "In your bags", ["Falta"] = "Missing", ["Preço estimado: %s"] = "Estimated price: %s",
    ["Vendedor tem: não procuro na casa de leilões."] = "Sold by a vendor: I don't search for it at the auction house.",
    ["Preso ao pegar: não se compra."] = "Bind on pickup: it can't be bought.",
    ["Clique: procurar na casa de leilões. Botão direito: pôr o preço à mão."] = "Click: search at the auction house. Right click: set the price by hand.",
    ["Encantamento"] = "Enchant", ["Nenhuma receita lida ainda."] = "No recipe read yet.",
    ["Encantar"] = "Enchant", ["Quantas vezes"] = "How many times",
    ["Abre a página Encantar com este encantamento escolhido"] = "Opens the Enchant page with this enchant chosen",
    ["Ainda faltam materiais para este"] = "Materials are still missing for this one", ["Tirar da lista"] = "Remove from the list",
    ["Tem/precisa"] = "Have/need", ["O que já está nas bolsas e o total da lista"] = "What is in your bags and the list total",
    ["Material"] = "Material", ["Cada (est.)"] = "Each (est.)", ["Custo (est.)"] = "Cost (est.)",
    ["Preço de compra estimado. Passe o mouse na linha para ver a fonte."] = "Estimated buying price. Hover the row to see the source.",
    ["Só do que falta comprar"] = "Only for what is left to buy", ["vendedor"] = "vendor", ["preso ao pegar"] = "bind on pickup",
    ["Descontar o que está nas bolsas"] = "Subtract what is in my bags",
    ["Desligado: mostra o total, como se as bolsas estivessem vazias"] = "Off: shows the total, as if your bags were empty",
    ["Procurar na AH"] = "Search the AH", ["Manda procurar tudo que falta."] = "Searches for everything that is missing.",
    ["A casa de leilões precisa estar aberta."] = "The auction house must be open.",
    ["Ler preços"] = "Read prices", ["Lê na casa de leilões o preço de todos os materiais de encantamento"] = "Reads the price of every enchanting material at the auction house",
    ["Salvar lista"] = "Save list", ["Cria uma lista de compras no Auctionator"] = "Creates a shopping list in Auctionator",
    ["Copiar"] = "Copy", ["Abre a lista em texto, para copiar"] = "Opens the list as text, ready to copy",
    ["Limpar"] = "Clear", ["Limpar mesmo?"] = "Really clear?", ["Tira todos os encantamentos da lista"] = "Removes every enchant from the list",
    ["Vou encantar"] = "I will enchant", ["%d encantamento"] = "%d enchant", ["%d encantamentos"] = "%d enchants",
    ["falta %d"] = "%d missing", ["faltam %d"] = "%d missing",
    ["A lista está vazia. Clique em + Lista ao lado de um encantamento e eu mostro o que falta comprar e quanto custa."] = "The list is empty. Click + List next to an enchant and I'll show what is left to buy and what it costs.",
    ["Pôr as favoritas"] = "Add my favourites", ["%d%%"] = "%d%%",
    ["Vira (estimado, já sem a taxa da AH):"] = "Turns into (estimated, AH cut already out):",
    ["Preço do item: %s"] = "Item price: %s", ["Botão direito: mais opções."] = "Right click: more options.",
    ["%s está na sua lista"] = "%s is on your list", ["Pagar no máximo por %s"] = "Pay at most for %s",
    ["Pôr na lista"] = "Add to the list", ["Pagar no máximo..."] = "Pay at most...", ["Vigiar no Mercador"] = "Watch in Mercador",
    ["O snipe do Mercador passa a procurar este item até o preço máximo"] = "Mercador's sniper will look for this item up to the maximum price",
    ["Abrir na casa de leilões"] = "Open at the auction house",
    ["Candidatos"] = "Candidates", ["Pelos preços do Mercador, mesmo longe da casa de leilões"] = "From Mercador's prices, even away from the auction house",
    ["O que você mandou procurar"] = "What you asked me to look for", ["Atualizar"] = "Update",
    ["Lê de novo os preços do Mercador"] = "Reads Mercador's prices again",
    ["Procurar e comprar, com o preço conferido na hora"] = "Search and buy, with the price checked on the spot",
    ["Limpar lista"] = "Clear list", ["Tirar os %d itens da sua lista de compra?"] = "Remove the %d items from your buy list?", ["Esvazia a sua lista"] = "Empties your list",
    ["Item"] = "Item", ["Nv"] = "Lv", ["Nível do item"] = "Item level", ["Preço"] = "Price", ["Vira (est.)"] = "Gives (est.)",
    ["Valor médio dos materiais, já sem a taxa da AH"] = "Average value of the materials, AH cut already out",
    ["Lucro (est.)"] = "Profit (est.)", ["O que vira menos o preço"] = "What it turns into minus the price",
    ["Retorno"] = "Return", ["Lucro em relação ao preço pago"] = "Profit relative to the price paid",
    ["Risco"] = "Risk", ["Chance de um item sozinho dar prejuízo"] = "Chance that a single item loses money",
    ["Até"] = "Up to", ["Compre até este preço para manter o seu lucro mínimo"] = "Buy up to this price to keep your minimum profit",
    ["+ Lista"] = "+ List", ["Pôr na sua lista de compra"] = "Add to your buy list",
    ["Preços da última leitura da casa de leilões. Botão direito: pagar no máximo, vigiar no Mercador."] = "Prices from the last auction house reading. Right click: pay at most, watch in Mercador.",
    ["Preço do %s: confira na casa de leilões antes de comprar."] = "Price from %s: check it at the auction house before buying.",
    ["Carregando %d itens..."] = "Loading %d items...", ["Carregando os itens..."] = "Loading the items...",
    ["Sua lista está vazia. Nos candidatos, clique em + Lista no que quiser procurar."] = "Your list is empty. In the candidates, click + List on what you want to look for.",
    ["Ver candidatos"] = "See candidates", ["Os candidatos saem dos preços do Mercador. %s."] = "Candidates come from Mercador's prices. %s.",
    ["Tentar de novo"] = "Try again",
    ["Nenhum item dá lucro pelas suas regras agora. Dá para mudar o lucro mínimo em Opções."] = "No item is profitable under your rules right now. You can change the minimum profit in Options.",
    ["Abrir opções"] = "Open options",
    ["Clique em + Lista ao lado de um encantamento: eu somo os materiais e desconto o que já está nas bolsas."] = "Click + List next to an enchant: I add up the materials and subtract what is in your bags.",
    ["Com a casa de leilões aberta, Procurar na AH busca tudo que falta de uma vez."] = "With the auction house open, Search the AH looks for everything missing at once.",
    ["Em Para desencantar ficam os itens que podem render mais do que custam."] = "To disenchant holds the items that may be worth more than they cost.",
})
