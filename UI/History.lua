-- Encantador - pagina "Histórico": pagamentos, clientes, pedidos, encantos,
-- conversas e desencantes. Contrato em docs/arq/60-ui.md secao 16. A tela so le
-- Ledger, Orders, Stats, Log, Queue e Learn; o que apaga pergunta antes, aqui.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local floor, max = math.floor, math.max
local concat, sort = table.concat, table.sort

local Page = {}
NS.UI.History = Page

local P = NS.UI.PageKit         -- UI/Enchant.lua, que carrega antes
local Do, List, Num, Str = P.Do, P.List, P.Num, P.Str

local function Refresh() NS.Kit.Queue(Page) end

local function Main(...)
    local m = NS.UI.Main
    if m and m.Open then NS.Safe(m.Open, ...) end
end

-------------------------------------------------------------------------------
-- Pecas das seis abas
-------------------------------------------------------------------------------
local RANGES = { { value = "tudo", label = "Desde o começo" }, { value = "30dias", label = "Últimos 30 dias" },
    { value = "7dias", label = "Últimos 7 dias" }, { value = "hoje", label = "Hoje" } }
local range = "tudo"            -- vale para todas as abas

local function RangeDrop(bar)
    return bar:Add(NS.Kit.Dropdown(bar, 150, RANGES, function() return range end, function(v)
        range = v
        Refresh()
    end, "Período"))
end
local function Range() return range ~= "tudo" and range or nil end

local function SearchBox(bar, hint)
    return bar:Add(NS.Kit.EditBox(bar, 170, 24, { placeholder = hint or "Procurar nome", onChange = function(_, mine)
        if mine then Refresh() end
    end }))
end

-- "4x Illusion Dust, 2x Large Brilliant Shard"
local function Items(map)
    local ids, out = {}, {}
    for id, n in pairs(List(map)) do if Num(id) and Num(n) then ids[#ids + 1] = id end end
    sort(ids, function(a, b)
        local x, y = Num(Do("Mats", "Order", a)) or 0, Num(Do("Mats", "Order", b)) or 0
        if x ~= y then return x < y end
        return a < b
    end)
    for _, id in ipairs(ids) do out[#out + 1] = NS.T("%dx %s", map[id], tostring(Do("Mats", "Name", id) or "?")) end
    return concat(out, ", ")
end

local function Enchant(id) return tostring(Do("Prof", "Label", id) or "?") end

-- "Crusader, +9 Stam x2"
local function Done(o)
    local out = {}
    for _, id in ipairs(List(o.seq)) do
        local line = List(List(o.items)[id])
        local n = Num(line.done) or 0
        if n > 0 then out[#out + 1] = tostring(Do("Prof", "Short", id) or "?") .. (n > 1 and " x" .. n or "") end
    end
    for _, c in ipairs(List(o.custom)) do if type(c) == "table" and c.done then out[#out + 1] = Str(c.text) end end
    return concat(out, ", ")
end

local WHY = { manual = "finalizado por você", todos = "finalizado com todos", ignorar = "finalizado e ignorado" }

local function Whisper(name)
    P.Tell(Do("People", "Whisper", name), "não consegui abrir a caixa de chat")
end

-- Linhas do diario de um pedido, em texto.
local LOG = {
    pedido = function(e) return Str(e.text) and NS.T("Pediu: %s", P.Plain(e.text)) or NS.T("Pedido criado") end,
    convite = function() return NS.T("Convite enviado") end,
    entrou = function() return NS.T("Entrou no grupo") end,
    saiu = function() return NS.T("Saiu do grupo") end,
    material = function(e) return NS.T("Material recebido: %s", Items(e.items)) end,
    saida = function(e) return NS.T("Levou da troca: %s", Items(e.items)) end,
    ouro = function(e) return NS.T("Pagou %s", NS.Kit.Money(Num(e.copper))) end,
    despesa = function(e) return NS.T("Despesa de %s", NS.Kit.Money(Num(e.copper))) end,
    encanto = function(e)
        local n, mine = Num(e.n) or 1, Items(e.mine)
        return NS.T("Encantado: %s", Enchant(e.id)) .. (n > 1 and " x" .. n or "")
            .. (mine ~= "" and "  " .. NS.Kit.Hex("dim") .. NS.T("(material meu: %s)", mine) .. "|r" or "")
    end,
    meuitem = function(e) return NS.T("Encantei um item meu: %s", Enchant(e.id)) end,
    extra = function(e) return NS.T("Pedido extra: %s", Str(e.text) or "") end,
    fim = function(e) return NS.T("Fechado: %s", NS.T(WHY[e.why or ""] or Str(e.why) or "finalizado por você")) end,
    nota = function(e)
        if e.what == "reaberto" then return NS.T("Reaberto") end
        if e.what == "inicio" then return NS.T("Atendimento começou") end
        return NS.T(Str(e.text) or Str(e.what) or "nota")
    end,
}
local LOG_COLOR = { ouro = "green", despesa = "red", encanto = "accent", fim = "dim" }
local function LogText(e)
    local fn = LOG[e.k]
    local good, text = NS.Safe(fn or LOG.nota, e)
    return good and text or "?"
end

-- Lista de linhas com hora e texto quebrado; aceita { header = "..." }.
local function Story(parent, onClick)
    local Kit = NS.Kit
    local list
    list = Kit.List(parent, {
        width = 400,
        columns = {
            { key = "t", width = 74, color = "dim", size = 11, top = 6 },
            { key = "text", flex = true, wrap = true, top = 5, minWidth = 100 },
        },
        rowHeight = function(item)
            if item.header then return Kit.TextHeight("A", 12, 100) + 12 end
            return max(Kit.TextHeight("A", 12, 100), Kit.TextHeight(item.text, 12, list and list:ColumnWidth("text") or 200)) + 10
        end,
        empty = "Nada anotado.",
        makeRow = function(row)
            row.head = Kit.Text(row, 12, "gold")
            row.head:SetPoint("LEFT", 8, 0)
        end,
        onClick = onClick,
        onEnter = function() end,
        draw = function(row, item)
            row.head:SetText(item.header or "")
            row.cells.t:SetText(item.header and "" or P.When(item.t))
            row.cells.text:SetText(item.header and "" or item.text)
            row.cells.text:SetColor(item.color or "text")
        end,
    })
    list:ClearAllPoints()
    return list
end

-- Coluna da direita: titulo, botoes e lista de linhas.
local function Detail(pane, title, hint, onClick)
    local Kit = NS.Kit
    local sec = Kit.Section(pane, title, 300, 200)
    sec.foot = P.Dock(sec.body, "BOTTOM")
    sec.act = sec.foot:Flow(6)
    sec.list = P.Between(Story(sec.body, onClick), sec.body, nil, sec.foot)
    sec.hint = Kit.Empty(sec.body, hint)
    function sec:Fill(name, items, note)
        local on = name ~= nil
        self:SetTitle(name or title)
        self.note:SetText(note or "")
        self.hint:SetShown(not on)
        self.list:SetShown(on)
        self.foot:SetShown(on)
        if on then self.list:SetItems(items) end
        self.act:Layout()
    end
    return sec
end

-------------------------------------------------------------------------------
-- Pagamentos
-------------------------------------------------------------------------------
local KIND = { pagamento = "Pagamento", extra = "Receita", despesa = "Despesa", outro = "Não contado", saldo = "Saldo anterior" }
local KIND_COLOR = { pagamento = "green", extra = "green", despesa = "red", outro = "dim", saldo = "dim" }
local kindFilter = ""

local pays = { key = "pagamentos", label = "Pagamentos", tip = "Tudo que entrou e saiu" }

local function EditPay(pane, e)
    pane.money:Open(NS.T("Valor de %s", Str(e.name) or NS.T("sem nome")), Num(e.orig) or Num(e.copper), function(copper)
        P.Tell(Do("Ledger", "Edit", e.id, copper))
    end)
end

local function ToggleNet(e)
    if e.net then return P.Tell(Do("Ledger", "UndoNet", e.id)) end
    return P.Tell(Do("Ledger", "Net", e.id))
end

local function PayMenu(pane, e, owner)
    local fixed = e.kind == "saldo"
    local rows = { { label = Str(e.name) or "Sem nome", title = true },
        { label = "Mudar o valor", disabled = fixed, onClick = function() EditPay(pane, e) end },
        { label = e.net and "Voltar ao valor pago" or "Descontar o meu material", disabled = fixed or not (e.net or e.mine),
            tip = "Tira do pagamento o custo do material que você forneceu", onClick = function() ToggleNet(e) end } }
    for _, k in ipairs({ "pagamento", "extra", "despesa", "outro" }) do
        rows[#rows + 1] = { label = NS.T("Marcar como: %s", NS.T(KIND[k])), checked = e.kind == k, disabled = fixed, onClick = function()
            P.Tell(Do("Ledger", "SetKind", e.id, k))
        end }
    end
    rows[#rows + 1] = Str(e.name) and { label = "Sussurrar", onClick = function() Whisper(e.name) end } or false
    NS.Kit.Menu(owner, rows)
end

local function BuildEntry(pane, foot)
    local Kit = NS.Kit
    local bar = foot:Flow(6)
    pane.entry = bar
    local kind = "extra"
    bar.kind = P.Cell(bar, function(c)
        return Kit.Segmented(c, { { value = "extra", label = "Receita" }, { value = "despesa", label = "Despesa" } },
            function() return kind end, function(v) kind = v end)
    end)
    bar.name = bar:Add(Kit.EditBox(bar, 160, 24, { placeholder = "De quem ou do quê", maxLetters = 48 }))
    local function Save()
        local copper = Num(bar.copper:GetValue())
        if not copper or copper <= 0 then return P.Tell(false, "escreva um valor, por exemplo 1g 50s") end
        local name = P.Trim(bar.name:GetText())
        local id = Do("Ledger", "Add", { kind = kind, name = name ~= "" and name or nil, copper = copper })
        if P.Tell(id ~= nil, nil, "Anotado") then
            bar.name:SetValue(nil)
            bar.copper:SetValue(nil)
            foot:Show1(bar, false)
        end
    end
    bar.copper = bar:Add(Kit.EditBox(bar, 110, 24, { money = true, placeholder = "1g 50s", onEnter = Save }))
    bar.save = bar:Add(Kit.Button(bar, "Gravar", nil, 24, Save, "Entra na conta de hoje"))
    P.Cell(bar, function(c) return Kit.IconButton(c, "close", 20, "Cancelar", function() foot:Show1(bar, false) end) end)
    bar:Hide()
end

local function OpenEntry(pane)
    pane.money.Close()
    pane.foot:Show1(pane.entry, true)
    pane.entry.name:SetFocus()
end

function pays.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(8)
    pane.search = SearchBox(bar)
    pane.range = RangeDrop(bar)
    pane.kind = bar:Add(Kit.Dropdown(bar, 150, function()
        local out = { { value = "", label = "Todos os tipos" } }
        for _, k in ipairs({ "pagamento", "extra", "despesa", "outro", "saldo" }) do out[#out + 1] = { value = k, label = NS.T(KIND[k]) } end
        return out
    end, function() return kindFilter end, function(v)
        kindFilter = v
        Refresh()
    end, "Tipo"))

    local foot = P.Dock(pane, "BOTTOM", 7)
    pane.foot = foot
    pane.money = P.MoneyBar(foot)
    BuildEntry(pane, foot)
    pane.total = foot:Note(13, "text")
    local act = foot:Flow(8)
    pane.new = act:Add(Kit.Button(act, "Nova receita ou despesa", nil, 26, function() OpenEntry(pane) end,
        "Anota à mão ouro que entrou ou saiu fora da troca", "primary"))
    pane.wipe = act:Add(Kit.Button(act, "Apagar tudo", nil, 26, function()
        NS.Confirm(NS.T("Apagar todos os pagamentos, de todos os personagens? Não tem volta."), function() Do("Ledger", "Wipe") end)
    end, "Zera o caixa e a sessão. Pergunta antes.", "danger"))

    pane.list = P.Between(Kit.List(pane, {
        width = 900,
        columns = {
            { key = "t", label = "Quando", width = 88, color = "dim", sortable = true, descFirst = true },
            { key = "name", label = "Cliente", flex = true, minWidth = 120, sortable = true },
            { key = "kind", label = "Tipo", width = 104, sortable = true },
            { key = "paid", label = "Valor", width = 92, align = "RIGHT", sortable = true, descFirst = true, sortValue = function(e) return e.orig or e.copper end },
            { key = "signed", label = "Líquido", width = 96, align = "RIGHT", sortable = true, descFirst = true,
                tip = "O que ficou para você. Com material seu na conta, dá para descontar o custo dele." },
            { key = "act", label = "", width = 70 },
        },
        rowHeight = 24, empty = "", sortKey = "t", sortDesc = true,
        makeRow = function(row)
            row.net = Kit.IconButton(row, "scale", 20, function()
                local e = row.item
                if not e then return nil end
                if e.net then return "Clique: voltar ao valor pago" end
                if not e.mine then return "Nenhum material seu neste pagamento" end
                return { "Descontar o material que você forneceu", NS.T("Custo estimado agora: %s", (e.cost and NS.Money(e.cost) or "?")
                    .. ((Num(e.costUnpriced) or 0) > 0 and " +?" or "")) }
            end, function() if row.item then ToggleNet(row.item) end end)
            row:Place(row.net, "act")
            row.more = Kit.IconButton(row, "gear", 20, "Mudar valor, tipo...", function(self) if row.item then PayMenu(pane, row.item, self) end end)
            row:Place(row.more, "act", "LEFT", 24)
            row.del = Kit.IconButton(row, "trash", 20, "Remover: clique duas vezes, com calma", function(self)
                local e = row.item
                if not e then return end
                Kit.Ask(self, NS.T("Remover %s de %s? Clique de novo.", NS.Money(Num(e.copper) or 0), Str(e.name) or NS.T("sem nome")), 4, function()
                    P.Tell(Do("Ledger", "Remove", e.id))
                end)
            end)
            row:Place(row.del, "act", "LEFT", 48)
        end,
        onClick = function(e, button, row) if button == "RightButton" then PayMenu(pane, e, row) end end,
        draw = function(row, e)
            local c = row.cells
            c.t:SetText(P.When(e.t))
            c.name:SetText(Str(e.name) or NS.T("sem nome"))
            c.kind:SetColor(KIND_COLOR[e.kind] or "text")
            c.kind:SetText(KIND[e.kind] or tostring(e.kind))
            c.paid:SetText(Kit.Money(Num(e.orig) or Num(e.copper)))
            c.signed:SetText(e.kind == "outro" and "-" or Kit.Signed(e.signed) .. (e.net and (Num(e.unpriced) or 0) > 0 and " +?" or ""))
            row.net:SetOn(e.net == true)
            row.net:SetEnabled(e.net == true or e.mine ~= nil)
            row.more:SetEnabled(true)
        end,
    }), pane, top, foot)
    pane.blank = P.Blank(pane.list.view)
end

function pays.refresh(pane)
    pane.range:Refresh() pane.kind:Refresh()
    local text = P.Trim(pane.search:GetText())
    local rows, total, sum = Do("Ledger", "List", { text = text ~= "" and text or nil, range = Range(), kind = kindFilter ~= "" and kindFilter or nil })
    rows = List(rows)
    pane.list:SetItems(rows)
    local filtered = text ~= "" or range ~= "tudo" or kindFilter ~= ""
    if #rows > 0 then pane.blank:Set(nil)
    elseif filtered then
        pane.blank:Set("Nada com estes filtros.", "Limpar filtros", function()
            range, kindFilter = "tudo", ""
            pane.search:SetValue(nil)
            Refresh()
        end)
    else
        pane.blank:Set("Nenhum pagamento ainda. As gorjetas das trocas entram aqui sozinhas.", "Anotar à mão", function() OpenEntry(pane) end)
    end
    local function Sum(scope) return NS.Kit.Signed(Num(Do("Ledger", "Total", scope)) or 0) end
    pane.foot:Put(pane.total, (#rows > 0 and NS.T("Nesta lista: %s em %d", NS.Kit.Signed(Num(sum) or 0), Num(total) or #rows) .. "   ·   " or "")
        .. NS.T("Sessão %s   ·   Hoje %s   ·   Personagem %s   ·   Conta %s", Sum("sessao"), Sum("hoje"), Sum("personagem"), Sum("conta")))
    pane.wipe:SetEnabled(#rows > 0 or filtered)
end
function pays.arg(pane, text)
    pane.search:SetValue(Str(text))
end

-------------------------------------------------------------------------------
-- Pedidos (fechados e abertos)
-------------------------------------------------------------------------------
local orders = { key = "pedidos", label = "Pedidos", tip = "Pedidos fechados e os que ainda estão abertos" }
local picked                    -- numero do pedido escolhido

local function OrderRow(o, open)
    local done, total = 0, 0
    for _, line in pairs(List(o.items)) do
        if type(line) == "table" then done, total = done + (Num(line.done) or 0), total + (Num(line.want) or 0) end
    end
    return { n = o.n, key = o.key, name = Str(o.name) or tostring(o.key or "?"), t = Num(open and o.at or o.closed) or 0, open = open,
        paid = Num(o.paid) or 0, done = done, total = total, what = Done(o), order = o, why = o.why }
end

-- Abertos primeiro, depois os fechados, mais novos em cima.
local function AllOrders(text, key)
    local out, since = {}, 0
    if Range() then since = Num(Do("Orders", "_Since", Range())) or 0 end
    local low = text and P.Lower(text)
    for _, o in ipairs(List(Do("Orders", "List"))) do
        if type(o) == "table" and (Num(o.at) or 0) >= since and (not key or o.key == key)
            and (not low or P.Lower(o.name):find(low, 1, true)) then out[#out + 1] = OrderRow(o, true) end
    end
    for _, o in ipairs(List(Do("Orders", "History", { text = text, key = key, range = Range() }))) do
        if type(o) == "table" then out[#out + 1] = OrderRow(o, false) end
    end
    return out
end

local function LogRows(o)
    local rows = {}
    for _, e in ipairs(List(o.log)) do
        if type(e) == "table" then rows[#rows + 1] = { t = e.t, text = LogText(e), color = LOG_COLOR[e.k] } end
    end
    return rows
end

function orders.build(pane)
    local Kit = NS.Kit
    pane.left = CreateFrame("Frame", nil, pane)
    pane.detail = Detail(pane, "Pedido", "Clique num pedido para ver o que aconteceu, passo a passo.")
    P.Split(pane, pane.left, pane.detail, 0.56)
    local top = P.Dock(pane.left, "TOP")
    local bar = top:Flow(8)
    pane.search = SearchBox(bar)
    pane.range = RangeDrop(bar)
    pane.list = P.Between(Kit.List(pane.left, {
        width = 520,
        columns = {
            { key = "t", label = "Quando", width = 82, color = "dim", sortable = true, descFirst = true },
            { key = "name", label = "Cliente", width = 104, sortable = true },
            { key = "what", label = "Feito", flex = true, minWidth = 90, sortable = true },
            { key = "paid", label = "Pago", width = 76, align = "RIGHT", sortable = true, descFirst = true },
        },
        rowHeight = 24, empty = "",
        isSelected = function(r) return r.n == picked end,
        onClick = function(r)
            picked = r.n
            Page.Refresh()
        end,
        draw = function(row, r)
            local c = row.cells
            c.t:SetText(r.open and "aberto" or P.When(r.t))
            if r.open then c.t:SetColor("green") end
            c.name:SetText(r.name)
            c.what:SetColor(r.what ~= "" and "text" or "dim")
            c.what:SetText(r.what ~= "" and r.what or NS.T("%d de %d feitos", r.done, r.total))
            c.paid:SetText(r.paid > 0 and Kit.Money(r.paid) or "-")
        end,
    }), pane.left, top)
    pane.blank = P.Blank(pane.list.view)
    local act = pane.detail.act
    pane.go = act:Add(Kit.Button(act, "Abrir em Pedidos", nil, 24, function() Main("pedidos", nil, pane.key) end, "Vai para o atendimento deste cliente"))
    pane.reopen = act:Add(Kit.Button(act, "Reabrir", nil, 24, function()
        local o, why = Do("Orders", "Reopen", picked)
        if P.Tell(o ~= nil, why, "Pedido reaberto") then Page.Refresh() end
    end, "Volta para a lista de atendimento, como estava"))
    pane.talk = act:Add(Kit.Button(act, "Conversa", nil, 24, function() Page.Go("conversas", pane.key) end, "O que vocês falaram"))
    pane.del = act:Add(Kit.Button(act, "Apagar", nil, 24, function()
        local n = picked
        NS.Confirm(NS.T("Apagar o pedido de %s? O pagamento continua no caixa.", pane.name or "?"), function() Do("Orders", "DeleteHistory", n) end)
    end, "Tira este pedido do histórico. Pergunta antes.", "danger"))
end

function orders.refresh(pane)
    pane.range:Refresh()
    local text = P.Trim(pane.search:GetText())
    local rows = AllOrders(text ~= "" and text or nil)
    pane.list:SetItems(rows)
    if #rows > 0 then pane.blank:Set(nil)
    elseif text ~= "" or range ~= "tudo" then
        pane.blank:Set("Nada com estes filtros.", "Limpar filtros", function()
            range = "tudo"
            pane.search:SetValue(nil)
            Refresh()
        end)
    else
        pane.blank:Set("Nenhum pedido no histórico. Os pedidos finalizados ficam guardados aqui.", "Ir para Pedidos", function() Main("pedidos") end)
    end
    local now
    for _, r in ipairs(rows) do if r.n == picked then now = r end end
    if not now then
        pane.detail:Fill(nil)
        return
    end
    pane.key, pane.name = now.key, now.name
    pane.go:SetShown(now.open)
    pane.reopen:SetShown(not now.open)
    pane.del:SetShown(not now.open)
    pane.detail:Fill(now.name, LogRows(now.order), now.paid > 0 and NS.T("pagou %s", NS.Money(now.paid)) or "")
end
-- numero do pedido, ou chave do cliente
function orders.arg(pane, value)
    if Num(value) then picked = Num(value) return end
    local rows = AllOrders(nil, Str(value))
    if rows[1] then
        picked = rows[1].n
        pane.search:SetValue(rows[1].name)
    end
end

-------------------------------------------------------------------------------
-- Clientes
-------------------------------------------------------------------------------
local customers = { key = "clientes", label = "Clientes", tip = "Quem mais deixou ouro e quando voltou" }
local chosen                    -- chave do cliente

local TALK_MAX = 30
local function CustomerStory(key)
    local rows = {}
    local list = AllOrders(nil, key)
    if #list > 0 then rows[1] = { header = NS.T("Pedidos") } end
    for _, r in ipairs(list) do
        rows[#rows + 1] = { t = r.t, n = r.n, color = r.open and "green" or "text",
            text = (r.what ~= "" and r.what or NS.T("%d de %d feitos", r.done, r.total)) .. (r.paid > 0 and "  ·  " .. NS.Kit.Money(r.paid) or "") }
    end
    local talk = List(Do("Log", "List", key, TALK_MAX))
    if #talk > 0 then rows[#rows + 1] = { header = NS.T("Conversa") } end
    for i = #talk, 1, -1 do
        local l = talk[i]
        rows[#rows + 1] = { t = l.t, color = l.mine and "dim" or "text", text = (l.mine and NS.T("eu") .. ": " or "") .. P.Ink(l.text) }
    end
    return rows
end

function customers.build(pane)
    local Kit = NS.Kit
    pane.left = CreateFrame("Frame", nil, pane)
    pane.detail = Detail(pane, "Cliente", "Clique num cliente para ver os pedidos e a conversa.", function(item)
        if item.n then Page.Go("pedidos", item.n) end
    end)
    P.Split(pane, pane.left, pane.detail, 0.58)
    local top = P.Dock(pane.left, "TOP")
    local bar = top:Flow(8)
    pane.search = SearchBox(bar)
    pane.range = RangeDrop(bar)
    pane.list = P.Between(Kit.List(pane.left, {
        width = 530,
        columns = {
            { key = "name", label = "Cliente", flex = true, minWidth = 110, sortable = true },
            { key = "gold", label = "Ouro", width = 82, align = "RIGHT", sortable = true, descFirst = true },
            { key = "orders", label = "Pedidos", width = 62, align = "RIGHT", sortable = true, descFirst = true },
            { key = "times", label = "Encantos", width = 68, align = "RIGHT", sortable = true, descFirst = true },
            { key = "last", label = "Última vez", width = 92, align = "RIGHT", color = "dim", sortable = true, descFirst = true },
        },
        rowHeight = 24, empty = "", sortKey = "gold", sortDesc = true,
        isSelected = function(r) return r.key == chosen end,
        onClick = function(r)
            chosen = r.key
            Page.Refresh()
        end,
        draw = function(row, r)
            local c = row.cells
            c.name:SetText(Str(r.name) or tostring(r.key))
            c.gold:SetText((Num(r.gold) or 0) > 0 and Kit.Money(r.gold) or "-")
            c.orders:SetText(tostring(Num(r.orders) or 0))
            c.times:SetText(tostring(Num(r.times) or 0))
            c.last:SetText(P.When(r.last))
        end,
    }), pane.left, top)
    pane.blank = P.Blank(pane.list.view)
    local act = pane.detail.act
    pane.whisper = act:Add(Kit.Button(act, "Sussurrar", nil, 24, function() Whisper(pane.name) end, "Abre a caixa de chat para esta pessoa"))
    pane.talk = act:Add(Kit.Button(act, "Conversa inteira", nil, 24, function() Page.Go("conversas", chosen) end, "Tudo que ficou guardado"))
    pane.pays = act:Add(Kit.Button(act, "Pagamentos", nil, 24, function() Page.Go("pagamentos", pane.name) end, "Só os desta pessoa"))
end

function customers.refresh(pane)
    pane.range:Refresh()
    local text, rows = P.Lower(P.Trim(pane.search:GetText())), {}
    local now
    for _, r in ipairs(List(Do("Stats", "Customers", Range()))) do
        if text == "" or P.Lower(Str(r.name) or ""):find(text, 1, true) then rows[#rows + 1] = r end
        if r.key == chosen then now = r end
    end
    pane.list:SetItems(rows)
    if #rows > 0 then pane.blank:Set(nil)
    elseif text ~= "" or range ~= "tudo" then
        pane.blank:Set("Nada com estes filtros.", "Limpar filtros", function()
            range = "tudo"
            pane.search:SetValue(nil)
            Refresh()
        end)
    else
        pane.blank:Set("Nenhum cliente ainda. Quem pagar ou tiver um pedido finalizado aparece aqui.", "Ir para Pedidos", function() Main("pedidos") end)
    end
    pane.name = now and (Str(now.name) or tostring(now.key))
    pane.detail:Fill(pane.name, now and CustomerStory(now.key), now and (Num(now.gold) or 0) > 0 and NS.Money(now.gold) or "")
end
function customers.arg(_, key) chosen = Str(key) end

-------------------------------------------------------------------------------
-- Encantos
-------------------------------------------------------------------------------
local enchants = { key = "encantos", label = "Encantos", tip = "O que você mais faz e quanto rende" }
local spell

function enchants.build(pane)
    local Kit = NS.Kit
    pane.left = CreateFrame("Frame", nil, pane)
    pane.detail = Detail(pane, "Pedidos deste encantamento", "Clique num encantamento para ver em quais pedidos ele foi feito.", function(item)
        if item.n then Page.Go("pedidos", item.n) end
    end)
    P.Split(pane, pane.left, pane.detail, 0.6)
    local top = P.Dock(pane.left, "TOP")
    pane.range = RangeDrop(top:Flow(8))
    local foot = P.Dock(pane.left, "BOTTOM")
    pane.foot = foot
    pane.total = foot:Note(12, "dim")
    pane.list = P.Between(Kit.List(pane.left, {
        width = 550,
        columns = {
            { key = "rank", label = "#", width = 26, align = "RIGHT", color = "dim" },
            { key = "name", label = "Encantamento", flex = true, minWidth = 130, sortable = true },
            { key = "times", label = "Vezes", width = 52, align = "RIGHT", sortable = true, descFirst = true },
            { key = "gold", label = "Ouro", width = 82, align = "RIGHT", sortable = true, descFirst = true,
                tip = "Só conta pedidos com um tipo de encantamento: nos outros não dá para saber quanto foi de cada um" },
            { key = "each", label = "Cada", width = 78, align = "RIGHT", sortable = true, descFirst = true, tip = "Média por vez" },
        },
        rowHeight = 24, empty = "", sortKey = "times", sortDesc = true,
        isSelected = function(r) return r.id == spell end,
        onClick = function(r)
            spell = r.id
            Page.Refresh()
        end,
        draw = function(row, r)
            local c = row.cells
            c.rank:SetText(tostring(r.rank or ""))
            c.name:SetColor(r.mixed and "dim" or "text")
            c.name:SetText(Str(r.name) or "?")
            c.times:SetText(tostring(Num(r.times) or 0))
            c.gold:SetColor("dim")
            c.gold:SetText(r.mixed and "misturado" or Kit.Money(Num(r.gold) or 0))
            c.each:SetText(r.mixed and "-" or Kit.Money(Num(r.each) or 0))
        end,
    }), pane.left, top, foot)
    pane.blank = P.Blank(pane.list.view)
end

function enchants.refresh(pane)
    pane.range:Refresh()
    local stats, totals = Do("Stats", "Enchants", Range())
    local rows, now = {}, nil
    for i, r in ipairs(List(stats)) do
        rows[i] = {}
        for k, v in pairs(r) do rows[i][k] = v end
        rows[i].rank, rows[i].name = i, Enchant(r.id)       -- Stats guarda o nome; aqui vale o idioma de agora
        if r.id == spell then now = r end
    end
    pane.list:SetItems(rows)
    totals = List(totals)
    pane.foot:Put(pane.total, #rows > 0 and NS.T("%d encantamentos em %d pedidos · %s recebidos", Num(totals.times) or 0, Num(totals.orders) or 0,
        NS.Money(Num(totals.gold) or 0)) or "")
    if #rows > 0 then pane.blank:Set(nil)
    elseif range ~= "tudo" then
        pane.blank:Set("Nada neste período.", "Ver desde o começo", function()
            range = "tudo"
            Refresh()
        end)
    else
        pane.blank:Set("Nenhum encantamento contado ainda. Eles entram quando você finaliza um pedido.", "Ir para Pedidos", function() Main("pedidos") end)
    end
    local lines = {}
    for i, o in ipairs(now and List(Do("Stats", "Orders", spell, Range())) or {}) do
        lines[i] = { t = o.closed, n = o.n, color = o.mixed and "dim" or "text", text = (Str(o.name) or "?")
            .. ((Num(o.times) or 1) > 1 and " x" .. o.times or "") .. "  ·  "
            .. (o.mixed and NS.T("%s, com outros encantamentos", NS.Money(Num(o.paid) or 0)) or NS.Kit.Money(Num(o.gold) or 0)) }
    end
    pane.detail:Fill(now and Enchant(now.id), lines, now and NS.T("%d vezes", Num(now.times) or 0) or "")
end
function enchants.arg(_, id) spell = Num(id) end

-------------------------------------------------------------------------------
-- Conversas
-------------------------------------------------------------------------------
local talks = { key = "conversas", label = "Conversas", tip = "Sussurros e falas de grupo dos clientes" }
local talkKey = ""              -- "" = todos
local WHERE = { sussurro = "sussurro", grupo = "grupo", raide = "raide", dizer = "dizer", gritar = "gritar", canal = "canal" }

local function TalkNames()
    local out, seen = { { value = "", label = "Todos" } }, {}
    local function Add(key, name)
        if Str(key) and not seen[key] then
            seen[key] = true
            out[#out + 1] = { value = key, label = Str(name) or key }
        end
    end
    for _, o in ipairs(List(Do("Orders", "List"))) do Add(o.key, o.name) end
    local rest = {}
    for _, l in ipairs(List(Do("Log", "List"))) do if l.key and not seen[l.key] then rest[#rest + 1] = l end end
    sort(rest, function(a, b) return a.key < b.key end)
    for _, l in ipairs(rest) do Add(l.key, l.name) end
    if talkKey ~= "" then Add(talkKey, Do("People", "Display", talkKey)) end
    return out
end

local function TalkMenu(line, owner)
    local name = Str(line.name)
    if not name or not line.key then return end
    NS.Kit.Menu(owner, {
        { label = name, title = true },
        { label = "Sussurrar", onClick = function() Whisper(name) end },
        { label = "Convidar", onClick = function() P.Tell(Do("Group", "Invite", name, "botao")) end },
        { label = "Mandar a mensagem de convite", onClick = function() P.Tell(Do("Msg", "Send", "invite", { name = name }, {}, { route = "sussurro" })) end },
        { label = "Criar pedido", onClick = function()
            local o = Do("Orders", "Ensure", name, "manual")
            if P.Tell(o ~= nil, "nome inválido") then Main("pedidos", nil, o.key) end
        end },
        { label = "Ver só esta pessoa", onClick = function() Page.Go("conversas", line.key) end },
        { label = "Ignorar", onClick = function()
            local good, why = Do("People", "Ignore", name)
            P.Tell(good, why, NS.T("%s está ignorado", name))
        end },
    })
end

function talks.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(8)
    pane.who = bar:Add(Kit.Dropdown(bar, 200, TalkNames, function() return talkKey end, function(v)
        talkKey = v
        Refresh()
    end, "De quem"))
    pane.idle = bar:Add(Kit.Button(bar, "Limpar sem pedido aberto", nil, 24, function(self)
        Kit.Ask(self, "Limpar mesmo?", 3, function()
            NS.Kit.Toast(NS.T("%d linhas apagadas", Num(Do("Log", "CleanIdle")) or 0), "ok")
        end)
    end, "Fica só a conversa de quem ainda tem pedido"))
    pane.wipe = bar:Add(Kit.Button(bar, "Limpar tudo", nil, 24, function()
        NS.Confirm(NS.T("Apagar todas as conversas guardadas deste personagem?"), function() Do("Log", "Clear") end)
    end, "Apaga todas as conversas. Pergunta antes.", "danger"))

    local list
    list = Kit.List(pane, {
        width = 900,
        columns = {
            { key = "t", label = "Quando", width = 84, color = "dim", size = 11, top = 7 },
            { key = "who", label = "Quem", width = 150, color = "accent", top = 6 },
            { key = "where", label = "Onde", width = 62, color = "dim", size = 11, top = 7 },
            { key = "text", label = "Mensagem", flex = true, wrap = true, top = 6 },
        },
        rowHeight = function(l)
            return max(Kit.TextHeight("A", 12, 100), Kit.TextHeight(Str(l.text) or "", 12, list and list:ColumnWidth("text") or 400)) + 12
        end,
        empty = "",
        makeRow = function(row)
            row.link = CreateFrame("Button", nil, row)
            row.link:SetScript("OnClick", NS.Wrap(function() if row.item then Whisper(row.item.name) end end))
            Kit.Tooltip(row.link, nil, "Clique: sussurrar para esta pessoa")
            row:Place(row.link, "who", "LEFT", 0, 3)
        end,
        onEnter = function() end,
        onClick = function(l, button, row) if button == "RightButton" then TalkMenu(l, row) end end,
        draw = function(row, l)
            local c = row.cells
            c.t:SetText(P.When(l.t))
            local solo = l.mine and not l.key       -- fala minha no grupo
            c.who:SetColor(l.mine and "dim" or "accent")
            c.who:SetText(solo and "eu" or l.mine and NS.T("eu para %s", Str(l.name) or "?") or Str(l.name) or "?")
            c.where:SetText(WHERE[l.k] or "")
            c.text:SetColor(l.mine and "dim" or "text")
            c.text:SetText(P.Ink(l.text))
            row.link:SetSize(max(10, list:ColumnWidth("who")), Kit.TextHeight("A", 12, 100) + 6)
            row.link:SetShown(not solo)
        end,
    })
    pane.list = P.Between(list, pane, top)
    pane.blank = P.Blank(pane.list.view)
end

function talks.refresh(pane)
    pane.who:Refresh()
    local rows = List(Do("Log", "List", talkKey ~= "" and talkKey or nil))
    pane.list:SetItems(rows)
    pane.idle:SetEnabled(#rows > 0)
    pane.wipe:SetEnabled(#rows > 0)
    if #rows > 0 then pane.blank:Set(nil)
    elseif P.Opt("log.on") == false then
        pane.blank:Set("O registro de conversas está desligado.", "Ligar", function()
            P.SetOpt("log.on", true)
            Refresh()
        end)
    elseif talkKey ~= "" then
        pane.blank:Set("Nenhuma conversa guardada com esta pessoa.", "Ver todas", function()
            talkKey = ""
            Refresh()
        end)
    else
        pane.blank:Set("Nenhuma conversa ainda. Os sussurros e as falas dos clientes no grupo ficam guardados aqui.", "Ir para Pedidos", function() Main("pedidos") end)
    end
end
function talks.arg(_, key) talkKey = Str(key) or "" end

-------------------------------------------------------------------------------
-- Desencantes
-------------------------------------------------------------------------------
local FEW = 30                  -- abaixo disto a chance medida ainda engana
local gone = { key = "desencantes", label = "Desencantes", tip = "O que cada item virou e as chances medidas" }
local goneView = "diario"
local goneRange = "tudo"

local function Diary(pane)
    local Kit = NS.Kit
    return Kit.List(pane, {
        width = 900,
        columns = {
            { key = "t", label = "Quando", width = 88, color = "dim", sortable = true, descFirst = true },
            { key = "item", label = "Item", width = 220, pad = 26 },
            { key = "mats", label = "Virou", flex = true, minWidth = 140 },
            { key = "cost", label = "Custou", width = 78, align = "RIGHT", sortable = true, descFirst = true },
            { key = "worth", label = "Vale (est.)", width = 84, align = "RIGHT", sortable = true, descFirst = true, tip = "Preço dos materiais na hora do desencante, já sem a taxa da AH" },
            { key = "profit", label = "Lucro (est.)", width = 88, align = "RIGHT", sortable = true, descFirst = true },
        },
        rowHeight = 24, empty = "",
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "item")
        end,
        draw = function(row, r)
            local c = row.cells
            local info = NS.ItemInfo(r.link or r.id)
            c.t:SetText(P.When(r.t))
            row.icon:SetItem(r.link or r.id)
            c.item:SetText(Kit.QualityHex(info and info.quality or 1) .. (info and info.name or P.Plain(r.link) ~= "" and P.Plain(r.link) or "?") .. "|r")
            c.mats:SetText(r.unread and "não consegui ler o resultado" or Items(r.mats))
            c.cost:SetText(r.cost and Kit.Money(r.cost) or "-")
            c.worth:SetText(r.unread and "?" or Kit.Money(r.worth) .. ((Num(r.unpriced) or 0) > 0 and " +?" or ""))
            c.profit:SetText(r.unread and "?" or Kit.Signed(r.profit))
        end,
    })
end

local function Pct(v)
    v = floor((Num(v) or 0) * 1000 + 0.5) / 10
    local text = v == floor(v) and NS.T("%d%%", v) or string.format("%.1f%%", v)
    return NS.Lang() == "en" and text or (text:gsub("%.", ","))
end

local function Chances(pane)
    local Kit = NS.Kit
    return Kit.List(pane, {
        width = 900,
        columns = {
            { key = "label", label = "Itens", flex = true, minWidth = 160, sortable = true },
            { key = "mat", label = "Material", width = 200, pad = 26, sortable = true, sortValue = function(r) return Do("Mats", "Name", r.matID) end },
            { key = "n", label = "Desencantes", width = 90, align = "RIGHT", sortable = true, descFirst = true },
            { key = "table", label = "Tabela", width = 70, align = "RIGHT", sortable = true, descFirst = true, tip = "A chance conhecida do jogo clássico" },
            { key = "real", label = "Medido", width = 74, align = "RIGHT", sortable = true, descFirst = true, tip = "O que saiu de verdade para você" },
            { key = "note", label = "", width = 96, color = "dim", size = 11 },
        },
        rowHeight = 24, empty = "",
        makeRow = function(row)
            row.icon = Kit.ItemIcon(row, 20)
            row:Place(row.icon, "mat")
        end,
        draw = function(row, r)
            local c, n = row.cells, Num(r.n) or 0
            local few = n < FEW
            c.label:SetText(Str(r.label) or "?")
            row.icon:SetItem(r.matID)
            c.mat:SetText(tostring(Do("Mats", "Name", r.matID) or "?"))
            c.n:SetText(tostring(n))
            c.table:SetText(Pct(r.table))
            c.real:SetColor(few and "dim" or "text")
            c.real:SetText(Pct(r.real))
            c.note:SetText(few and "poucos dados" or "")
        end,
    })
end

function gone.build(pane)
    local Kit = NS.Kit
    local top = P.Dock(pane, "TOP")
    local bar = top:Flow(8)
    pane.bar = bar
    pane.view = bar:Add(Kit.Segmented(bar, { { value = "diario", label = "Diário", tip = "Cada item desencantado" },
        { value = "chances", label = "Chances medidas", tip = "A tabela do jogo contra o que saiu para você" } },
        function() return goneView end, function(v)
            goneView = v
            Refresh()
        end))
    pane.range = bar:Add(Kit.Dropdown(bar, 150, { { value = "tudo", label = "Desde o começo" }, { value = "7dias", label = "Últimos 7 dias" },
        { value = "hoje", label = "Hoje" }, { value = "sessao", label = "Esta sessão" } }, function() return goneRange end, function(v)
            goneRange = v
            Refresh()
        end, "Período dos totais"))
    pane.purge = bar:Add(Kit.Button(bar, "Apagar aprendizado", nil, 24, function()
        NS.Confirm(NS.T("Apagar tudo que aprendi com os seus desencantes? As estimativas voltam para a tabela do jogo clássico."), function() Do("Learn", "Purge") end)
    end, "Esquece as chances medidas. Pergunta antes.", "danger"))
    pane.top = top
    pane.note = top:Note(12, "text")
    pane.diary = P.Between(Diary(pane), pane, top)
    pane.chances = P.Between(Chances(pane), pane, top)
    pane.blank = P.Blank(pane.diary)
    pane.blank2 = P.Blank(pane.chances)
end

function gone.refresh(pane)
    local diary = goneView == "diario"
    pane.view:Refresh() pane.range:Refresh()
    pane.diary:SetShown(diary)
    pane.chances:SetShown(not diary)
    pane.range:SetShown(diary)
    pane.purge:SetShown(not diary)
    pane.bar:Layout()
    local function OpenQueue() Main("desencantar") end
    if diary then
        local rows = List(Do("Queue", "Log"))
        pane.diary:SetItems(rows)
        local t = List(Do("Queue", "Totals", goneRange))
        local n = Num(t.n) or 0
        pane.top:Put(pane.note, #rows > 0 and NS.T("%d itens · custaram %s · viraram %s · lucro %s (est.)", n, NS.Money(Num(t.cost) or 0),
            NS.Money(Num(t.worth) or 0), NS.Kit.Signed(Num(t.profit) or 0)) or "")
        pane.blank:Set(#rows == 0 and "Nenhum desencante anotado ainda. Cada item que você desencantar entra aqui com o que virou." or nil, "Abrir a fila", OpenQueue)
        return
    end
    local rows, s = List(Do("Learn", "Compare")), List(Do("Learn", "Stats"))
    pane.chances:SetItems(rows)
    local n = Num(s.disenchants) or 0
    pane.purge:SetEnabled(n > 0)
    pane.top:Put(pane.note, n > 0 and NS.T("Aprendi com %d desencantes de %d itens diferentes. Quanto mais você desencanta, mais a estimativa segue o que sai de verdade.", n, Num(s.items) or 0) or "")
    pane.blank2:Set(#rows == 0 and (n > 0 and "Ainda são poucos: preciso de 10 desencantes da mesma faixa de nível para comparar."
        or "Ainda não aprendi nada. Desencante com a fila e eu meço as chances de verdade.") or nil, "Abrir a fila", OpenQueue)
end
function gone.arg(_, which) if which == "chances" or which == "diario" then goneView = which end end

-------------------------------------------------------------------------------
P.Pages(Page, "historico", { pays, customers, orders, enchants, talks, gone })
P.Follow(Page, { "PAGAMENTO", "PEDIDOS", "REGISTRO", "FILA", "APRENDIZADO", "RECEITAS", "IDIOMA", "TEMA" })

function Page.Card()
    return { title = NS.T("Histórico"), lines = {
        NS.T("As gorjetas das trocas com clientes entram sozinhas em Pagamentos."),
        NS.T("Clique num cliente ou num pedido para ver a história dele."),
        NS.T("Um pedido finalizado por engano pode ser reaberto em Pedidos."),
    } }
end

NS.Locale.Add({
    ["Histórico"] = "History",
    ["Desde o começo"] = "All time", ["Últimos 30 dias"] = "Last 30 days", ["Últimos 7 dias"] = "Last 7 days", ["Hoje"] = "Today",
    ["Esta sessão"] = "This session", ["Período"] = "Period", ["Período dos totais"] = "Period for the totals", ["Procurar nome"] = "Search name",
    ["%dx %s"] = "%dx %s", ["não consegui abrir a caixa de chat"] = "could not open the chat box",
    ["finalizado por você"] = "finished by you", ["finalizado com todos"] = "finished with all the others", ["finalizado e ignorado"] = "finished and ignored",
    ["sessão encerrada"] = "session ended",
    ["Pediu: %s"] = "Asked for: %s", ["Pedido criado"] = "Order created", ["Convite enviado"] = "Invite sent", ["Entrou no grupo"] = "Joined the group",
    ["Saiu do grupo"] = "Left the group", ["Material recebido: %s"] = "Materials received: %s", ["Levou da troca: %s"] = "Took from the trade: %s",
    ["Pagou %s"] = "Paid %s", ["Despesa de %s"] = "Expense of %s", ["Encantado: %s"] = "Enchanted: %s", ["(material meu: %s)"] = "(my materials: %s)",
    ["Encantei um item meu: %s"] = "Enchanted an item of mine: %s", ["Pedido extra: %s"] = "Extra request: %s", ["Fechado: %s"] = "Closed: %s",
    ["Reaberto"] = "Reopened", ["Atendimento começou"] = "Service started", ["nota"] = "note", ["Nada anotado."] = "Nothing noted.",
    ["Pagamento"] = "Payment", ["Receita"] = "Income", ["Despesa"] = "Expense", ["Não contado"] = "Not counted", ["Saldo anterior"] = "Previous balance",
    ["Pagamentos"] = "Payments", ["Tudo que entrou e saiu"] = "Everything that came in and went out",
    ["Valor de %s"] = "Amount from %s", ["sem nome"] = "no name", ["Sem nome"] = "No name", ["Mudar o valor"] = "Change the amount",
    ["Voltar ao valor pago"] = "Back to the amount paid", ["Descontar o meu material"] = "Subtract my materials",
    ["Tira do pagamento o custo do material que você forneceu"] = "Takes the cost of the materials you supplied out of the payment",
    ["Marcar como: %s"] = "Mark as: %s", ["Sussurrar"] = "Whisper",
    ["De quem ou do quê"] = "From whom or for what", ["escreva um valor, por exemplo 1g 50s"] = "type an amount, for example 1g 50s", ["Anotado"] = "Noted",
    ["Gravar"] = "Save", ["Entra na conta de hoje"] = "Counts for today", ["Cancelar"] = "Cancel", ["Todos os tipos"] = "Every kind", ["Tipo"] = "Kind",
    ["Nova receita ou despesa"] = "New income or expense", ["Anota à mão ouro que entrou ou saiu fora da troca"] = "Notes by hand gold that came in or went out outside a trade",
    ["Apagar tudo"] = "Delete everything", ["Zera o caixa e a sessão. Pergunta antes."] = "Clears the ledger and the session. Asks first.",
    ["Apagar todos os pagamentos, de todos os personagens? Não tem volta."] = "Delete every payment, of every character? This cannot be undone.",
    ["Quando"] = "When", ["Cliente"] = "Customer", ["Valor"] = "Amount", ["Líquido"] = "Net",
    ["O que ficou para você. Com material seu na conta, dá para descontar o custo dele."] = "What you kept. When your own materials were used, their cost can be subtracted.",
    ["Clique: voltar ao valor pago"] = "Click: back to the amount paid", ["Nenhum material seu neste pagamento"] = "None of your materials in this payment",
    ["Descontar o material que você forneceu"] = "Subtract the materials you supplied", ["Custo estimado agora: %s"] = "Estimated cost right now: %s",
    ["Mudar valor, tipo..."] = "Change amount, kind...", ["Remover: clique duas vezes, com calma"] = "Remove: click twice, slowly",
    ["Remover %s de %s? Clique de novo."] = "Remove %s from %s? Click again.",
    ["Nada com estes filtros."] = "Nothing matches these filters.", ["Limpar filtros"] = "Clear filters",
    ["Nenhum pagamento ainda. As gorjetas das trocas entram aqui sozinhas."] = "No payments yet. Tips from trades show up here by themselves.",
    ["Anotar à mão"] = "Add by hand", ["Nesta lista: %s em %d"] = "In this list: %s in %d",
    ["Sessão %s   ·   Hoje %s   ·   Personagem %s   ·   Conta %s"] = "Session %s   ·   Today %s   ·   Character %s   ·   Account %s",
    ["Pedidos"] = "Orders", ["Pedidos fechados e os que ainda estão abertos"] = "Closed orders and the ones still open", ["Pedido"] = "Order",
    ["Clique num pedido para ver o que aconteceu, passo a passo."] = "Click an order to see what happened, step by step.",
    ["Feito"] = "Done", ["Pago"] = "Paid", ["aberto"] = "open", ["%d de %d feitos"] = "%d of %d done",
    ["Abrir em Pedidos"] = "Open in Orders", ["Vai para o atendimento deste cliente"] = "Goes to this customer's order",
    ["Reabrir"] = "Reopen", ["Pedido reaberto"] = "Order reopened", ["Volta para a lista de atendimento, como estava"] = "Goes back to the working list, as it was",
    ["Conversa"] = "Conversation", ["O que vocês falaram"] = "What you two said", ["Apagar"] = "Delete",
    ["Apagar o pedido de %s? O pagamento continua no caixa."] = "Delete %s's order? The payment stays in the ledger.",
    ["Tira este pedido do histórico. Pergunta antes."] = "Removes this order from the history. Asks first.",
    ["Nenhum pedido no histórico. Os pedidos finalizados ficam guardados aqui."] = "No orders in the history. Finished orders are kept here.",
    ["Ir para Pedidos"] = "Go to Orders", ["pagou %s"] = "paid %s",
    ["Clientes"] = "Customers", ["Quem mais deixou ouro e quando voltou"] = "Who left the most gold and when they came back", ["eu"] = "me",
    ["Clique num cliente para ver os pedidos e a conversa."] = "Click a customer to see their orders and conversation.",
    ["Ouro"] = "Gold", ["Encantos"] = "Enchants", ["Última vez"] = "Last time", ["Abre a caixa de chat para esta pessoa"] = "Opens the chat box to this person",
    ["Conversa inteira"] = "Full conversation", ["Tudo que ficou guardado"] = "Everything that was kept", ["Só os desta pessoa"] = "Only this person's",
    ["Nenhum cliente ainda. Quem pagar ou tiver um pedido finalizado aparece aqui."] = "No customers yet. Whoever pays or has a finished order shows up here.",
    ["O que você mais faz e quanto rende"] = "What you do most and what it brings in", ["Pedidos deste encantamento"] = "Orders with this enchant",
    ["Clique num encantamento para ver em quais pedidos ele foi feito."] = "Click an enchant to see the orders it was done in.",
    ["Encantamento"] = "Enchant", ["Vezes"] = "Times", ["Cada"] = "Each", ["Média por vez"] = "Average each time",
    ["Só conta pedidos com um tipo de encantamento: nos outros não dá para saber quanto foi de cada um"] = "Only counts orders with a single kind of enchant: in the others there is no telling how much each one brought",
    ["misturado"] = "mixed", ["%d encantamentos em %d pedidos · %s recebidos"] = "%d enchants in %d orders · %s received",
    ["Nada neste período."] = "Nothing in this period.", ["Ver desde o começo"] = "Show all time",
    ["Nenhum encantamento contado ainda. Eles entram quando você finaliza um pedido."] = "No enchants counted yet. They come in when you finish an order.",
    ["%s, com outros encantamentos"] = "%s, with other enchants", ["%d vezes"] = "%d times",
    ["Conversas"] = "Conversations", ["Sussurros e falas de grupo dos clientes"] = "Customers' whispers and group lines", ["Todos"] = "Everyone",
    ["sussurro"] = "whisper", ["grupo"] = "party", ["raide"] = "raid", ["dizer"] = "say", ["gritar"] = "yell", ["canal"] = "channel",
    ["Convidar"] = "Invite", ["Mandar a mensagem de convite"] = "Send the invite message", ["Criar pedido"] = "Create order", ["nome inválido"] = "invalid name",
    ["Ver só esta pessoa"] = "Show only this person", ["Ignorar"] = "Ignore", ["%s está ignorado"] = "%s is ignored", ["De quem"] = "From whom",
    ["Limpar sem pedido aberto"] = "Clear those without an open order", ["Limpar mesmo?"] = "Really clear?", ["%d linhas apagadas"] = "%d lines deleted",
    ["Fica só a conversa de quem ainda tem pedido"] = "Keeps only the conversations of people with an open order", ["Limpar tudo"] = "Clear all",
    ["Apagar todas as conversas guardadas deste personagem?"] = "Delete every conversation kept for this character?",
    ["Apaga todas as conversas. Pergunta antes."] = "Deletes every conversation. Asks first.",
    ["Quem"] = "Who", ["Onde"] = "Where", ["Mensagem"] = "Message", ["Clique: sussurrar para esta pessoa"] = "Click: whisper this person", ["eu para %s"] = "me to %s",
    ["O registro de conversas está desligado."] = "The conversation log is off.", ["Ligar"] = "Turn on",
    ["Nenhuma conversa guardada com esta pessoa."] = "No conversation kept with this person.", ["Ver todas"] = "Show all",
    ["Nenhuma conversa ainda. Os sussurros e as falas dos clientes no grupo ficam guardados aqui."] = "No conversations yet. Whispers and what customers say in your group are kept here.",
    ["Desencantes"] = "Disenchants", ["O que cada item virou e as chances medidas"] = "What each item turned into and the measured chances",
    ["Item"] = "Item", ["Virou"] = "Gave", ["Custou"] = "Cost", ["Vale (est.)"] = "Worth (est.)", ["Lucro (est.)"] = "Profit (est.)",
    ["Preço dos materiais na hora do desencante, já sem a taxa da AH"] = "Price of the materials at the time, AH cut already out",
    ["não consegui ler o resultado"] = "couldn't read the result", ["Itens"] = "Items", ["Material"] = "Material",
    ["Tabela"] = "Table", ["A chance conhecida do jogo clássico"] = "The known chance from the classic game", ["Medido"] = "Measured",
    ["O que saiu de verdade para você"] = "What you really got", ["poucos dados"] = "little data", ["%d%%"] = "%d%%",
    ["Diário"] = "Journal", ["Cada item desencantado"] = "Every item disenchanted", ["Chances medidas"] = "Measured chances",
    ["A tabela do jogo contra o que saiu para você"] = "The game's table against what you got",
    ["Apagar aprendizado"] = "Erase what it learned", ["Esquece as chances medidas. Pergunta antes."] = "Forgets the measured chances. Asks first.",
    ["Apagar tudo que aprendi com os seus desencantes? As estimativas voltam para a tabela do jogo clássico."] = "Delete everything I learned from your disenchants? Estimates go back to the classic game's table.",
    ["%d itens · custaram %s · viraram %s · lucro %s (est.)"] = "%d items · cost %s · turned into %s · profit %s (est.)",
    ["Nenhum desencante anotado ainda. Cada item que você desencantar entra aqui com o que virou."] = "No disenchants noted yet. Every item you disenchant shows up here with what it turned into.",
    ["Abrir a fila"] = "Open the queue",
    ["Aprendi com %d desencantes de %d itens diferentes. Quanto mais você desencanta, mais a estimativa segue o que sai de verdade."] = "Learned from %d disenchants of %d different items. The more you disenchant, the closer the estimate follows what you really get.",
    ["Ainda são poucos: preciso de 10 desencantes da mesma faixa de nível para comparar."] = "Too few so far: I need 10 disenchants of the same level range to compare.",
    ["Ainda não aprendi nada. Desencante com a fila e eu meço as chances de verdade."] = "I haven't learned anything yet. Disenchant with the queue and I'll measure the real chances.",
    ["As gorjetas das trocas com clientes entram sozinhas em Pagamentos."] = "Tips from trades with customers go into Payments by themselves.",
    ["Clique num cliente ou num pedido para ver a história dele."] = "Click a customer or an order to see its story.",
    ["Um pedido finalizado por engano pode ser reaberto em Pedidos."] = "An order finished by mistake can be reopened in Orders.",
})
