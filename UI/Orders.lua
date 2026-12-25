-- Encantador - pagina "Pedidos": clientes a esquerda, o cliente escolhido no
-- meio, receitas a direita. Contrato em docs/arq/60-ui.md, secao 3, e
-- docs/arq/TELAS-CONTRATO.md.
--
-- Combate: o botao Mirar (EncantadorTargetButton) e seguro, entao a coluna do meio,
-- a pagina e a janela ficam protegidas. Aqui, em combate, ninguem mexe em ponto,
-- tamanho ou visibilidade da raiz, das tres colunas nem do botao: Layout e Target
-- esperam a luta acabar. O resto (linhas, textos, botoes comuns) atualiza normal.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Page = {}
NS.UI.Orders = Page

local type, pairs, ipairs, tostring, tonumber, next = type, pairs, ipairs, tostring, tonumber, next
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local GAP = 14                  -- entre colunas (a barra de arrastar fica no meio)
local LEFT_MIN, LEFT_MAX, MID_MIN, MID_MAX, RIGHT_MIN = 210, 420, 290, 640, 300
local LEFT_FLOOR, MID_FLOOR = 180, 230      -- janela no tamanho minimo
local SEEN_AFTER, AGE_EVERY = 1, 5

local SOURCE = { chat = "chat", sussurro = "sussurro", grupo = "entrou no grupo", troca = "troca", manual = "posto à mão",
    mago = "mago", relay = "outra camada", pergunta = "pergunta", menu = "menu" }

local root                      -- a pagina; nil antes do Build
local ui = {}                   -- pecas da tela

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
end

local function Table(v) return type(v) == "table" and v or {} end
local function Num(v) return type(v) == "number" and v == v and v or nil end
local function Svc() return Table(NS.DB().svc) end
local function Estado() return Table(NS.Char().estado) end
local function UI() return NS.DB().ui end
local function Color(key, text) return NS.Kit.Hex(key) .. text .. "|r" end
local function Selected() return Do("Orders", "Selected") end
local function LineH(size) return NS.Kit.TextHeight("Ag", size, 400) end

local function Say(ok, why, good)
    if ok then
        if good then NS.Kit.Toast(NS.T(good), "ok") end
        return true
    end
    NS.Kit.Toast(NS.T(tostring(why or "não deu certo")), "warn")
    return false
end

local function Main(fn, ...)
    local main = NS.UI.Main
    if type(main) == "table" and type(main[fn]) == "function" then return NS.Safe(main[fn], ...) end
end

-- "40 s", "3 min", "2 h", "4 d"
local function Age(at)
    local s = max(0, NS.Now() - (Num(at) or NS.Now()))
    if s < 60 then return NS.T("%d s", s) end
    if s < 3600 then return NS.T("%d min", floor(s / 60)) end
    if s < 86400 then return NS.T("%d h", floor(s / 3600)) end
    return NS.T("%d d", floor(s / 86400))
end

-- "Braçadeira +9 Stam"
local function Name(id)
    local r = Table(Do("Prof", "Get", id))
    local short = tostring(Do("Prof", "Short", id) or "#" .. tostring(id))
    if not r.slot or r.slot == "other" then return short end
    return tostring(Do("Vocab", "SlotLabel", r.slot) or "") .. " " .. short
end

local function Names(ids, most)
    local out = {}
    for i, id in ipairs(Table(ids)) do
        if most and i > most then
            out[#out] = out[#out] .. " +" .. (#ids - most)
            break
        end
        out[#out + 1] = Name(id)
    end
    return table.concat(out, ", ")
end

local function SlotNames(set)
    local out = {}
    for _, slot in ipairs(Table(NS.Vocab and NS.Vocab.SLOTS)) do
        if Table(set)[slot] then out[#out + 1] = tostring(Do("Vocab", "SlotLabel", slot) or slot) end
    end
    return table.concat(out, ", ")
end

-- O que ele quer, numa linha.
local function Wants(o)
    if #Table(o.seq) > 0 then return Names(o.seq, 3) end
    if #Table(o.ids) > 0 then return Names(o.ids, 2) end
    if #Table(o.maybe) > 0 then return NS.T("talvez %s", Names(o.maybe, 2)) end
    if o.service == "portal" then return o.dest and NS.T("portal para %s", Do("City", "Name", o.dest) or o.dest) or NS.T("portal") end
    if o.service == "comida" then return NS.T("comida ou água") end
    if #Table(o.unlearned) > 0 then return NS.T("não tenho: %s", Names(o.unlearned, 2)) end
    local slots = SlotNames(o.slots)
    if slots ~= "" then return NS.T("algo para %s", slots) end
    return NS.T("pedido geral")
end

local function Quote(o)
    local text = type(o.display) == "string" and o.display ~= "" and o.display or o.text
    return type(text) == "string" and text ~= "" and "\"" .. text .. "\"" or ""
end

-- pedido que ele fez e ainda nao esta na lista
local function NotYet(o)
    local out, seen = {}, {}
    for _, list in ipairs({ Table(o.ids), Table(o.asked) }) do
        for _, id in ipairs(list) do
            if not seen[id] and not Table(o.items)[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    return out
end

local function InGroup(o) return o.joined == true or Do("Group", "Has", o.name) == true end

-------------------------------------------------------------------------------
-- Acoes (cada uma chama UMA funcao de modulo)
-------------------------------------------------------------------------------
local function Invite(key)
    local result, why = Do("Group", "Push", key)
    if result == "convidado" then Say(true, nil, "Convite enviado")
    elseif result == "verificando" then Say(true, nil, "Verificando onde ele está...")
    else Say(false, why or "não deu para convidar") end
end

local function Send(key, what, good)
    local ok, why = Do("Orders", "Send", key, what)
    Say(ok, why, good)
end

-- o x: pedido sem trabalho some; com trabalho, fecha e vai pro historico
local function Drop(key)
    if not Do("Orders", "Remove", key) then Do("Orders", "Close", key, "manual") end
end

local function Finish(button, o)
    local done, total = Do("Orders", "Progress", o)
    local key = o.key
    if (total or 0) > 0 and (done or 0) >= total then return Do("Orders", "Close", key, "manual") end
    NS.Kit.Ask(button, NS.T("Finalizar %s mesmo?", o.name), 3, function() Do("Orders", "Close", key, "manual") end)
end

local function Fold(orders, on)
    for _, o in ipairs(orders) do o.folded = on end
    NS.Emit("PEDIDOS", #orders == 1 and orders[1].key or nil)
end

local function CopyShopping(o)
    local mats = Do("Shop", "ForOrder", o.key)
    local text = Do("Shop", "Text", mats, "texto")
    if type(text) ~= "string" or text == "" then return Say(false, "não falta material para este pedido") end
    NS.Kit.CopyBox(NS.T("Lista de compras: %s", o.name), text)
end

local function SaveShopping(o)
    local ok, why = Do("Shop", "SaveList", o.name, Do("Shop", "ForOrder", o.key), o.key)
    Say(ok, why, "Lista salva no Auctionator")
end

local function SearchAH(o)
    local ok, report = Do("Shop", "Search", (Do("Shop", "ForOrder", o.key)))
    Say(ok, Table(report).text, Table(report).text)
end

local function Popup(kind, o)
    local popup = NS.UI.Popup
    if popup and popup.Push then NS.Safe(popup.Push, kind, { key = o.key, name = o.name }) end
end

local function Create(name)
    name = strtrim(tostring(name or ""))
    local order
    if name == "" then
        if not Svc().useTarget then return Say(false, "escreva o nome do cliente") end
        local target = Page.TargetName()
        if not target then return Say(false, "escreva o nome ou mire num jogador") end
        name = target
    end
    order = Do("Orders", "Ensure", name, "manual")
    if not order then return Say(false, "nome inválido") end
    Do("Orders", "Select", order.key)
    return true
end

-- Nome completo do alvo, se for outro jogador.
function Page.TargetName()
    if not UnitIsPlayer then return nil end
    local ok, is = pcall(UnitIsPlayer, "target")
    if not ok or NS.IsSecret(is) or not is then return nil end
    local name = Do("People", "UnitFull", "target")
    if type(name) ~= "string" or Do("People", "Key", name) == Do("People", "Me") then return nil end
    return name
end

-------------------------------------------------------------------------------
-- Menus
-------------------------------------------------------------------------------
local function CustomerMenu(owner, o)
    local key, active = o.key, o.state == "ativo"
    local rows = {
        { label = o.name, title = true },
        { label = "Sussurrar", onClick = function() Do("People", "Whisper", o.name) end },
        { label = "Escolher para mirar", tip = "Abre o cartão dele: o botão Mirar fica no alto.", onClick = function() Do("Orders", "Select", key) end },
        { label = "Convidar", disabled = InGroup(o), onClick = function() Invite(key) end },
        { label = "Ver conversa", onClick = function() Main("Open", "historico", "conversas", key) end },
        { label = "Lista curta do pedido", onClick = function() Send(key, "encantos", "Mensagem enviada") end },
        { label = "Avisar o que chegou", disabled = next(Table(o.got)) == nil, onClick = function() Send(key, "recebido", "Mensagem enviada") end },
        { label = "Copiar lista de compras", onClick = function() CopyShopping(o) end },
        { label = "Salvar lista no Auctionator", onClick = function() SaveShopping(o) end },
        { label = "Pedido extra...", onClick = function() Popup("extra", o) end },
        { label = "Despesa ou receita...", onClick = function() Popup("despesa", o) end },
    }
    if active then
        rows[#rows + 1] = { label = o.folded and "Abrir cartão" or "Minimizar cartão", onClick = function() Fold({ o }, not o.folded) end }
    else
        rows[#rows + 1] = { label = "Começar atendimento", onClick = function() Do("Orders", "Start", key, "manual") end }
    end
    rows[#rows + 1] = { label = active and "Finalizar" or "Tirar da lista", onClick = function()
        if not active then return Drop(key) end
        NS.Confirm(NS.T("Finalizar o pedido de %s?", o.name), function() Do("Orders", "Close", key, "manual") end)
    end }
    rows[#rows + 1] = { label = "Fechar e ignorar", onClick = function()
        NS.Confirm(NS.T("Fechar o pedido e ignorar %s?", o.name), function() Do("Orders", "Close", key, "ignorar") end)
    end }
    NS.Kit.Menu(owner, rows)
end

local SORTS = { { "novos", "Ordem: mais novos" }, { "nome", "Ordem: nome" }, { "ultima_troca", "Ordem: última troca" } }

local function ListMenu(owner)
    local active = Table(Do("Orders", "List", "ativo"))
    local ready = {}
    for _, o in ipairs(active) do
        local done, total = Do("Orders", "Progress", o)
        if (total or 0) > 0 and (done or 0) >= total then ready[#ready + 1] = o end
    end
    local rows = {
        { label = "Clientes", title = true },
        { label = "Minimizar todos", disabled = #active == 0, onClick = function() Fold(active, true) end },
        { label = "Minimizar os prontos", disabled = #ready == 0, onClick = function() Fold(ready, true) end },
        { label = "Abrir todos", disabled = #active == 0, onClick = function() Fold(active, false) end },
        -- Orders.CloseAll pergunta sozinho, com o numero
        { label = "Finalizar todos...", disabled = #active == 0, onClick = function() Do("Orders", "CloseAll") end },
    }
    for _, s in ipairs(SORTS) do
        rows[#rows + 1] = { label = s[2], checked = Svc().sort == s[1], onClick = function()
            Svc().sort = s[1]
            NS.Emit("OPCAO", "svc", "sort")
        end }
    end
    NS.Kit.Menu(owner, rows)
end

-------------------------------------------------------------------------------
-- Coluna da esquerda: cartoes
-------------------------------------------------------------------------------
local PADX, PADY = 9, 7

local function Tags(o)
    local out = {}
    local function Put(text, color) out[#out + 1] = Color(color, NS.T(text)) end
    if o.invitedAt then Put("convidado", "green") end
    if o.messaged then Put("mensagem enviada", "green") end
    local town = Do("City", "Elsewhere", o)
    if town then Put(NS.T("em %s", Do("City", "Name", town) or town), "red") end
    if o.service or o.source == "mago" then Put("mago", "blue") end
    local times = 0
    for _, e in ipairs(Table(o.log)) do if e.k == "pedido" then times = times + 1 end end
    if times > 1 then Put("pediu de novo", "accent") end
    if o.test then Put("teste", "amber") end
    if o.notice and o.notice ~= "" then Put(o.notice, "red") end
    return table.concat(out, " · ")
end

-- Medidas do cartao de pedido: serve pra altura e pro desenho.
local function RequestLayout(o, w)
    local Kit = NS.Kit
    local inner = w - 2 * PADX
    local L = { tags = Tags(o), wants = Wants(o), msg = Quote(o) }
    local y = PADY + max(LineH(13), 18) + 3
    L.yWants = y
    y = y + Kit.TextHeight(L.wants, 12, inner) + 2
    L.yMsg = y
    if L.msg ~= "" then y = y + Kit.TextHeight(L.msg, 11, inner) + 2 end
    L.yTags = y
    if L.tags ~= "" then y = y + Kit.TextHeight(L.tags, 11, inner) + 2 end
    L.yBtn = y + 3
    ui.ruler:SetWidth(inner)
    ui.ruler:Layout()
    L.h = L.yBtn + ui.ruler:GetHeight() + PADY + 1
    return L
end

local function CardHeight(item, w)
    if item.header then return LineH(11) + 11 end
    local o = item.order
    if o.state ~= "ativo" then return RequestLayout(o, w).h end
    local h = PADY + max(LineH(13), 16) + PADY
    if not o.folded then h = h + 2 + max(LineH(11), 18) end
    return h
end

local function CardTip(o)
    local lines = {}
    local where = o.channel and Do("Chat", "SourceLabel", o.channel) or NS.T(SOURCE[o.source or ""] or "chat")
    lines[#lines + 1] = NS.T("%s, há %s", where, Age(o.at))
    if o.zone and o.zone ~= "" then lines[#lines + 1] = NS.T("em %s", o.zone) .. (o.level and " · " .. NS.T("nível %d", o.level) or "") end
    if o.inviteReason and o.inviteReason ~= "" and o.state ~= "ativo" then
        lines[#lines + 1] = NS.T("Não convidei sozinho: %s", NS.T(tostring(o.inviteReason)))
    end
    lines[#lines + 1] = "Clique: abre o cartão dele. De novo: solta."
    lines[#lines + 1] = "Direito: tudo que dá para fazer."
    return lines
end

local function MakeCard(row)
    local Kit = NS.Kit
    row.tint = Kit.Fill(row, "green", 0.13, "BACKGROUND", 3)
    row.tint:SetAllPoints()
    row.gold = Kit.Edges(row, "metal", 1, 2, "ARTWORK")
    row.dot = Kit.Fill(row, "green", 1, "ARTWORK")
    row.dot:SetSize(9, 9)
    row.hole = Kit.Fill(row, "card", 1, "ARTWORK", 1)
    row.hole:SetPoint("TOPLEFT", row.dot, "TOPLEFT", 2, -2)
    row.hole:SetPoint("BOTTOMRIGHT", row.dot, "BOTTOMRIGHT", -2, 2)
    row.wants = Kit.Text(row, 12, "text"):Wrap()
    row.msg = Kit.Text(row, 11, "dim"):Wrap()
    row.tags = Kit.Text(row, 11, "dim"):Wrap()
    row.items = Kit.Text(row, 11, "dim")

    local function Key() return row.item and row.item.order and row.item.order.key end
    row.flow = Kit.Flow(row, 200, 5)
    row.message = row.flow:Add(Kit.Button(row.flow, "Mensagem", nil, 24, function() Send(Key(), "recado", "Mensagem enviada") end))
    row.message:SetTip("Manda uma mensagem para ele", "Com itens no pedido: o resumo e os materiais. Sem itens: a saudação.")
    row.invite = row.flow:Add(Kit.Button(row.flow, "Convidar", nil, 24, function() Invite(Key()) end, nil, "primary"))
    row.invite:SetTip("Convida para o grupo", function()
        local o = row.item and row.item.order
        return o and o.notice ~= "" and o.notice or "Com a conferência de cidade ligada, vê antes onde ele está."
    end)
    if NS.Who and NS.Who.Cover then NS.Who.Cover(row.invite, Key) end
    row.ignore = row.flow:Add(Kit.IconButton(row.flow, "eye", 22, nil, function(self)
        local o = row.item and row.item.order
        if o then Kit.Ask(self, NS.T("Ignorar %s? Clique de novo.", o.name), 3, function() Do("People", "Ignore", o.name) end) end
    end))
    row.ignore:SetTip("Ignorar este jogador", "Os pedidos dele não aparecem mais. Pergunta antes.")

    row.x = Kit.IconButton(row, "close", 18, nil, function(self)
        local o = row.item and row.item.order
        if o then Kit.Ask(self, NS.T("Tirar o pedido de %s? Clique de novo.", o.name), 3, function() Drop(o.key) end) end
    end)
    row.x:SetTip("Tirar da lista", "Se algo já foi entregue ou feito, o pedido vai para o histórico. Pergunta antes.")
    row.more = Kit.IconButton(row, "list", 18, nil, function(self) if row.item and row.item.order then CustomerMenu(self, row.item.order) end end)
    row.more:SetTip("Mais ações")
    row.finish = Kit.IconButton(row, "check", 18, nil, function(self) if row.item and row.item.order then Finish(self, row.item.order) end end)
    row.finish:SetTip("Finalizar", "Fecha o pedido e guarda no histórico. Se falta algo, pergunta antes.")
end

local function DrawHeader(row, item)
    local cells = row.cells
    cells.who:SetText(item.header .. "  " .. item.count)
    cells.who:SetColor("gold")
    cells.info:SetText("")
    cells.who:SetWidth(max(30, row:GetWidth() - 2 * PADX))
end

local function ShowHover(row)
    local o = row.item and row.item.order
    local on = o ~= nil and o.state == "ativo" and row.hot == true
    row.finish:SetShown(on)
    row.more:SetShown(on)
end

local function DrawActive(row, o)
    local cells, w = row.cells, row:GetWidth()
    local done, total = Do("Orders", "Progress", o)
    done, total = done or 0, total or 0
    local info = total == 0 and Color("dim", NS.T("vazio")) or done >= total and Color("green", NS.T("pronto"))
        or Color("text", done .. "/" .. total)
    if (Num(o.paid) or 0) > 0 then info = info .. "  " .. NS.Kit.Money(o.paid) end
    cells.info:SetText(info)
    local grouped = InGroup(o)
    local left = not grouped and o.source ~= "troca" and o.startedAt ~= nil
    row.dot:Show()
    row.dot:SetFill(left and "grey" or "green", 1)
    row.hole:SetShown(not grouped)
    row.dot:ClearAllPoints()
    row.dot:SetPoint("TOPLEFT", PADX, -(PADY + floor(max(LineH(13), 16) / 2 - 4)))

    local y = PADY + max(LineH(13), 16) + 2
    row.items:SetShown(not o.folded)
    row.items:ClearAllPoints()
    row.items:SetPoint("TOPLEFT", PADX + 15, -(y + 2))
    row.items:SetText(o.notice ~= nil and o.notice ~= "" and Color("red", NS.T(o.notice)) or Wants(o))
    row.items:Fit(max(20, w - 2 * PADX - 15 - 46))
    local at = o.folded and -(PADY - 1) or -y
    row.more:ClearAllPoints()
    row.more:SetPoint("TOPRIGHT", -PADX + 2, at)
    row.finish:ClearAllPoints()
    row.finish:SetPoint("TOPRIGHT", -PADX - 19, at)
end

local function DrawRequest(row, o)
    local L = RequestLayout(o, row:GetWidth())
    local inner = row:GetWidth() - 2 * PADX
    row.cells.info:SetText(Color("dim", Age(o.at)))
    for _, part in ipairs({ { row.wants, L.wants, L.yWants }, { row.msg, L.msg, L.yMsg }, { row.tags, L.tags, L.yTags } }) do
        local fs = part[1]
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", PADX, -part[3])
        fs:SetWidth(inner)
        fs:SetText(part[2])
        fs:SetShown(part[2] ~= "")
    end
    row.flow:ClearAllPoints()
    row.flow:SetPoint("TOPLEFT", PADX, -L.yBtn)
    row.flow:SetWidth(inner)
    row.flow:Layout()
    row.invite:SetEnabled(not InGroup(o))
    row.x:ClearAllPoints()
    row.x:SetPoint("TOPRIGHT", -PADX + 3, -(PADY - 1))
end

local function DrawCard(row, item)
    local o = item.order
    local active = o ~= nil and o.state == "ativo"
    local request = o ~= nil and not active
    for _, w in ipairs({ row.wants, row.msg, row.tags, row.flow, row.x }) do w:SetShown(request) end
    row.items:SetShown(active)
    row.dot:SetShown(active)
    row.hole:SetShown(false)
    row.tint:SetShown(request and o.invitedAt ~= nil)
    row.gold:SetShown(request and not o.seen)
    row.finish:Hide()
    row.more:Hide()
    row.cells.who:ClearAllPoints()
    row.cells.who:SetPoint("TOPLEFT", active and PADX + 15 or PADX, -(item.header and 7 or PADY))
    row.cells.info:ClearAllPoints()
    row.cells.info:SetPoint("TOPRIGHT", request and -(PADX + 22) or -PADX, -PADY)
    if item.header then return DrawHeader(row, item) end
    row.cells.who:SetText(tostring(Do("People", "Display", o.name) or o.name))
    row.cells.who:SetColor("gold")
    if active then DrawActive(row, o) else DrawRequest(row, o) end
    -- o nome fica com o que sobra do lado do estado
    local free = row:GetWidth() - 2 * PADX - (active and 15 or 22) - ceil(NS.Kit.TextWidth(row.cells.info)) - 8
    row.cells.who:SetWidth(max(30, free))
    row.cells.info:SetWidth(ceil(NS.Kit.TextWidth(row.cells.info)) + 1)
    if active then ShowHover(row) end
end

local function LeftItems()
    local active, requests, out = Table(Do("Orders", "List", "ativo")), Table(Do("Orders", "List", "pedido")), {}
    for _, group in ipairs({ { "CLIENTES", active }, { "PEDIDOS", requests } }) do
        if #group[2] > 0 then
            out[#out + 1] = { header = NS.T(group[1]), count = #group[2] }
            for _, o in ipairs(group[2]) do out[#out + 1] = { order = o } end
        end
    end
    return out, #active + #requests
end

local function Listening()
    local names = {}
    for _, s in ipairs(Table(Do("Chat", "Sources"))) do if s.on then names[#names + 1] = s.label end end
    if #names == 0 then return NS.T("Nenhum canal ligado: não estou ouvindo ninguém.") end
    local more = #names > 4 and " +" .. (#names - 4) or ""
    return NS.T("Nenhum pedido ainda. Estou ouvindo: %s.", table.concat(names, ", ", 1, min(4, #names)) .. more)
end

local function BuildLeft(f)
    local Kit = NS.Kit
    -- mede a fila de botoes de um cartao, sem linha nenhuma na tela
    ui.ruler = Kit.Flow(f, 200, 5)
    ui.ruler:SetPoint("TOPLEFT")
    ui.ruler:SetAlpha(0)
    ui.ruler:Add(Kit.Button(ui.ruler, "Mensagem", nil, 22))
    ui.ruler:Add(Kit.Button(ui.ruler, "Convidar", nil, 22))
    ui.ruler:Add(Kit.IconButton(ui.ruler, "eye", 22))
    ui.ruler:Hide()

    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT")
    foot:SetPoint("BOTTOMRIGHT")
    foot:SetHeight(60)
    local stack = Kit.Stack(foot, 6)
    ui.footStack = stack
    local function Wide()
        local flow = Kit.Flow(foot, 200, 6)
        flow:HookScript("OnSizeChanged", NS.Wrap(function() stack:Layout() end))
        stack:Add(flow, nil, 0, true)
        return flow
    end
    local bar = Wide()
    ui.add = bar:Add(Kit.Button(bar, "Cliente", nil, 24, function()
        ui.addBar:SetShown(not ui.addBar:IsShown())
        stack:Layout()
        if ui.addBar:IsShown() then ui.name:SetFocus() end
    end))
    ui.add:SetIcon("plus")
    ui.add:SetTip("Criar um pedido à mão", "Escreva o nome. Vazio: usa o jogador que você está mirando.")
    ui.forTarget = bar:Add(Kit.Button(bar, "", nil, 24, function()
        local name = Page.TargetName()
        if name then Create(name) end
    end))
    ui.forTarget:SetTip(function() return NS.T("Criar pedido para %s", Page.TargetName() or "?") end, "É o jogador que você está mirando.")
    ui.menu = bar:Add(Kit.IconButton(bar, "list", 24, nil, function(self) ListMenu(self) end))
    ui.menu:SetTip("Ordem, minimizar e finalizar todos")

    ui.addBar = Wide()
    ui.name = ui.addBar:Add(Kit.EditBox(ui.addBar, 130, 24, { placeholder = "Nome Sobrenome", maxLetters = 48,
        onEnter = function(text) ui.Submit(text) end }))
    ui.create = ui.addBar:Add(Kit.Button(ui.addBar, "Criar", nil, 24, function() ui.Submit(ui.name:GetText()) end, "Cria o pedido"))
    ui.addBar:Hide()
    function ui.Submit(text)
        if not Create(text) then return end
        ui.name:SetValue(nil)
        ui.name:ClearFocus()
        ui.addBar:Hide()
        stack:Layout()
    end

    local checks = Wide()
    ui.auto = checks:Add(Kit.Check(checks, "Auto", function() return Estado().autoInvite end, function(v) Do("Group", "SetAuto", v) end))
    ui.auto:SetTip("Convite automático", "Convida sozinho quem pedir um encantamento que você faz. Desliga a conferência de cidade.")
    ui.city = checks:Add(Kit.Check(checks, "Cidade", function() return Svc().cityCheck end, function(v)
        Do("Group", "SetCityCheck", v)
        if v and not Do("City", "Mine") then Main("OpenSetting", "svc.town") end
    end))
    ui.city:SetTip("Conferir a cidade antes de convidar", function()
        local mine = Do("City", "Mine")
        if not mine then return "Escolha a cidade em Opções > Convites: sem ela não há o que conferir." end
        return NS.T("Confere se ele está em %s. Desliga o convite automático.", Do("City", "Name", mine) or mine)
    end)
    ui.level = checks:Add(Kit.Check(checks, "Nível", function() return Svc().minLevelOn end, function(v)
        Svc().minLevelOn = v
        NS.Emit("OPCAO", "svc", "minLevelOn")
    end))
    ui.level:SetTip("Nível mínimo para convidar", "Só vale junto com a conferência de cidade. O número fica em Opções > Convites.")

    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT")
    body:SetPoint("BOTTOMRIGHT", 0, 70)
    ui.leftBody = body
    ui.list = Kit.List(body, {
        columns = { { key = "who", flex = true, top = PADY, size = 13, color = "gold", minWidth = 60 }, { key = "info", width = 70, align = "RIGHT", top = PADY } },
        empty = "",
        rowHeight = CardHeight, makeRow = MakeCard, draw = DrawCard,
        isSelected = function(item)
            local o = Selected()
            return o ~= nil and item.order ~= nil and item.order.key == o.key
        end,
        onClick = function(item, button, row)
            if not item.order then return button == "RightButton" and ListMenu(row) or nil end
            if button == "RightButton" then return CustomerMenu(row, item.order) end
            local now = Selected()
            Do("Orders", "Select", not (now and now.key == item.order.key) and item.order.key or nil)
        end,
        onEnter = function(item, row)
            Do("Orders", "Hover", item.order and item.order.key or nil)
            if not item.order then return end
            ShowHover(row)
            ui.hotCard = item
            -- no quadro seguinte: o Kit fecha a dica da linha ao conferir texto cortado
            NS.After(0, function()
                if ui.hotCard ~= item or not row:IsVisible() then return end
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                GameTooltip:SetText(tostring(item.order.name), 1, 0.82, 0, 1, true)
                for _, line in ipairs(CardTip(item.order)) do GameTooltip:AddLine(NS.T(line), 1, 1, 1, true) end
                GameTooltip:Show()
            end)
        end,
        onLeave = function(_, row)
            ui.hotCard = nil
            Do("Orders", "Hover", nil)
            ShowHover(row)
        end,
    })
    ui.list:SetAllPoints()
    ui.leftEmpty = Kit.Empty(body, "", "Escolher canais", function() Main("OpenSetting", "svc.chTrade") end)
    ui.leftEmpty:Hide()
    stack.onHeight = function(h)
        foot:SetHeight(max(1, h))
        body:SetPoint("BOTTOMRIGHT", 0, h + 8)
    end
    stack:Layout()
end

local seenTimer = false
local function SeenSoon()
    if seenTimer then return end
    local shown = {}
    for _, row in ipairs(ui.list.rows) do
        local o = row:IsVisible() and row.item and row.item.order
        if o and o.state ~= "ativo" and not o.seen then shown[#shown + 1] = o.key end
    end
    if #shown == 0 then return end
    seenTimer = true
    NS.After(SEEN_AFTER, function()
        seenTimer = false
        if not root or not root:IsVisible() then return end
        for _, key in ipairs(shown) do Do("Orders", "Seen", key) end
    end)
end

local function RefreshLeft()
    local items, n = LeftItems()
    local target = Page.TargetName()
    ui.forTarget:SetShown(target ~= nil)
    if target then ui.forTarget:SetLabel(NS.T("Para %s", Do("People", "First", target) or target)) end
    ui.add:GetParent():Layout()
    ui.level:SetLabel(NS.T("Nv. %d+", Num(Svc().minLevel) or 60))
    ui.level:SetEnabled(Svc().cityCheck == true)
    for _, c in ipairs({ ui.auto, ui.city, ui.level }) do c:Refresh() end
    ui.city:SetLabel(Svc().cityCheck and not Do("City", "Mine") and "Escolha a cidade" or "Cidade")
    ui.auto:GetParent():Layout()
    ui.footStack:Layout()
    ui.list:SetItems(items)
    ui.leftEmpty:SetShown(n == 0)
    if n == 0 then ui.leftEmpty:SetText(Listening()) end
    SeenSoon()
end

-------------------------------------------------------------------------------
-- Coluna do meio: linhas do pedido, materiais, historico
-------------------------------------------------------------------------------
local function OrderItems(o)
    local out = {}
    for _, id in ipairs(Table(o.seq)) do
        local line = Table(o.items)[id]
        if line then out[#out + 1] = { id = id, want = Num(line.want) or 1, done = Num(line.done) or 0 } end
    end
    for i, c in ipairs(Table(o.custom)) do out[#out + 1] = { custom = i, text = tostring(c.text), ready = c.done == true } end
    return out
end

local function MakeLine(row)
    local Kit = NS.Kit
    local function With(fn)
        return function()
            local o, item = Selected(), row.item
            if o and item then fn(o.key, item) end
        end
    end
    row.check = Kit.IconButton(row, "check", 18, nil, With(function(key, item)
        if item.custom then Do("Orders", "DoneCustom", key, item.custom) else Do("Orders", "ToggleDone", key, item.id) end
    end))
    row.check:SetTip("Marcar como feito", "Clique de novo para desmarcar. Conta os materiais como num encantamento de verdade.")
    row:Place(row.check, "done", "CENTER")
    row.minus = Kit.IconButton(row, "minus", 18, "Um a menos", With(function(key, item) Do("Orders", "Add", key, item.id, -1) end))
    row:Place(row.minus, "qty", "LEFT")
    row.plus = Kit.IconButton(row, "plus", 18, "Um a mais", With(function(key, item) Do("Orders", "Add", key, item.id, 1) end))
    row:Place(row.plus, "qty", "RIGHT")
    row.x = Kit.IconButton(row, "close", 18, nil, function(self)
        local o, item = Selected(), row.item
        if not o or not item then return end
        local label = item.custom and item.text or Name(item.id)
        Kit.Ask(self, NS.T("Tirar \"%s\"? Clique de novo.", label), 3, function()
            if item.custom then Do("Orders", "RemoveCustom", o.key, item.custom) else Do("Orders", "Set", o.key, item.id, 0) end
        end)
    end)
    row.x:SetTip("Tirar do pedido", "Pergunta antes.")
    row:Place(row.x, "x", "CENTER")
end

local function DrawLine(row, item)
    local cells = row.cells
    local ready
    if item.custom then
        ready = item.ready
        cells.name:SetText("\"" .. item.text .. "\"")
        cells.qty:SetText("")
    else
        ready = item.done >= item.want
        cells.name:SetText(Name(item.id))
        cells.qty:SetText(item.want > 1 and item.done > 0 and item.done .. "/" .. item.want or tostring(item.want))
    end
    cells.name:SetColor(ready and "green" or "text")
    row.minus:SetShown(not item.custom)
    row.plus:SetShown(not item.custom)
    row.check:SetOn(ready)
    row.check:SetAlpha(ready and 1 or 0.55)
end

local function MatItems(mats, pair)
    local flat, out = {}, {}
    for _, m in ipairs(Table(mats.list)) do
        flat[#flat + 1] = { id = m.id, text = min(m.got, m.need) .. "/" .. m.need, missing = m.missing, over = 0 }
    end
    local at = {}
    for _, f in ipairs(flat) do at[f.id] = f end
    for _, e in ipairs(Table(mats.extras)) do
        if at[e.id] then at[e.id].over = e.count else flat[#flat + 1] = { id = e.id, text = "", missing = 0, over = e.count } end
    end
    if not pair then
        for i, f in ipairs(flat) do out[i] = { f } end
        return out
    end
    for i = 1, #flat, 2 do out[#out + 1] = { flat[i], flat[i + 1] } end
    return out
end

local function MakeMat(row)
    row.half = {}
    for i = 1, 2 do
        local h = { icon = NS.Kit.ItemIcon(row, 18), count = NS.Kit.Text(row, 12, "text", "RIGHT"), name = NS.Kit.Text(row, 12, "text") }
        row.half[i] = h
    end
end

local function DrawMat(row, item)
    local w = row:GetWidth()
    local paired = ui.matPair
    local each = paired and w / 2 or w
    local countW = ceil(40 * max(1, NS.Kit.FontScale()))
    for i, h in ipairs(row.half) do
        local m = item[i]
        h.icon:SetShown(m ~= nil)
        h.count:SetShown(m ~= nil)
        h.name:SetShown(m ~= nil)
        if m then
            local x = (i - 1) * each + 4
            h.icon:ClearAllPoints()
            h.icon:SetPoint("LEFT", x, 0)
            h.icon:SetItem(m.id)
            h.count:ClearAllPoints()
            h.count:SetPoint("LEFT", x + 22, 0)
            h.count:SetWidth(countW)
            h.count:SetText(m.text)
            h.count:SetColor(m.missing > 0 and "red" or "green")
            h.name:ClearAllPoints()
            h.name:SetPoint("LEFT", x + 22 + countW + 7, 0)
            h.name:SetText(tostring(Do("Mats", "Name", m.id) or "?")
                .. (m.over > 0 and "  " .. Color("amber", NS.T("sobra %d", m.over)) or ""))
            h.name:Fit(max(20, each - 22 - countW - 15))
        end
    end
end

local ESSENTIAL = { material = true, saida = true, ouro = true, encanto = true, extra = true, despesa = true, meuitem = true, fim = true }

local function ItemsText(items)
    local ids, out = {}, {}
    for id in pairs(Table(items)) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do out[#out + 1] = items[id] .. "x " .. tostring(Do("Mats", "Name", id) or id) end
    return table.concat(out, ", ")
end

-- Uma linha do diario -> texto, cor
local function LogText(e)
    local k = e.k
    if k == "pedido" then return e.text and "\"" .. e.text .. "\"" or NS.T("pedido criado (%s)", NS.T(SOURCE[e.source or ""] or "chat")), "dim" end
    if k == "convite" then return NS.T("convite enviado"), "dim" end
    if k == "entrou" then return NS.T("entrou no grupo"), "green" end
    if k == "saiu" then return NS.T("saiu do grupo"), "amber" end
    if k == "material" then return NS.T("entregou %s", ItemsText(e.items)), "text" end
    if k == "saida" then return NS.T("recebeu de mim %s", ItemsText(e.items)), "amber" end
    if k == "ouro" then return NS.T("pagou %s", NS.Kit.Money(e.copper)), "green" end
    if k == "despesa" then return NS.T("despesa de %s", NS.Kit.Money(e.copper)), "red" end
    if k == "encanto" then
        local mine = next(Table(e.mine)) and " · " .. NS.T("material meu: %s", ItemsText(e.mine)) or ""
        return NS.T("feito: %s", (e.n or 1) > 1 and e.n .. "x " .. Name(e.id) or Name(e.id)) .. mine, "text"
    end
    if k == "meuitem" then return NS.T("encantei item meu: %s", Name(e.id)), "dim" end
    if k == "extra" then return NS.T("pedido extra: \"%s\"", tostring(e.text or "")), "text" end
    if k == "fim" then return NS.T("pedido fechado"), "dim" end
    if e.what == "inicio" then return NS.T("atendimento começou"), "dim" end
    if e.what == "reaberto" then return NS.T("pedido reaberto"), "dim" end
    return tostring(e.text or e.what or "nota"), "dim"
end

local function LogItems(o)
    local out, log = {}, Table(o.log)
    for i = #log, 1, -1 do
        local e = log[i]
        if type(e) == "table" and (not Page.essential or ESSENTIAL[e.k]) then out[#out + 1] = e end
    end
    return out
end

local function LogHeight(e, w)
    local timeW = ceil(46 * max(1, NS.Kit.FontScale()))
    return NS.Kit.TextHeight((LogText(e)), 11, w - timeW - 18) + 8
end

local function DrawLog(row, e)
    local timeW = ceil(46 * max(1, NS.Kit.FontScale()))
    row.cells.time:SetText(Age(e.t))
    row.cells.time:SetWidth(timeW)
    local text, color = LogText(e)
    row.body:ClearAllPoints()
    row.body:SetPoint("TOPLEFT", timeW + 12, -4)
    row.body:SetWidth(row:GetWidth() - timeW - 18)
    row.body:SetText(text)
    row.body:SetColor(color)
end

local function ClickLog(e)
    local o = Selected()
    if not o or e.k ~= "encanto" or not e.id then return end
    if IsShiftKeyDown and IsShiftKeyDown() then
        local mats = Table(Table(Do("Prof", "Get", e.id)).reagents)
        local ok, why = Do("Msg", "Send", "recipe", { name = o.name }, { enchant = e.id, mats = mats }, { route = "auto" })
        Say(ok, why, "Materiais enviados")
    elseif IsControlKeyDown and IsControlKeyDown() then
        Do("Orders", "Set", o.key, e.id, 0)
    end
end

-------------------------------------------------------------------------------
-- Botao Mirar: seguro. Muda so fora de combate; o ultimo nome pedido vale depois.
-------------------------------------------------------------------------------
local wantTarget, waitTarget = nil, false

local function ApplyTarget()
    waitTarget = false
    if not ui.target then return end
    local name = wantTarget
    ui.target:SetShown(name ~= nil)
    ui.targetSkin:SetShown(name ~= nil)
    if not name then return end
    local mine = Do("People", "Key", name) == Do("People", "Me")
    ui.target:SetAttribute("macrotext", mine and "/ping" or "/cleartarget\n/targetexact " .. name)
end

local function Target(name)
    -- so letra, espaco e apostrofo: o nome vai dentro de uma macro
    if type(name) == "string" and name:find("[\r\n/;%[%]|]") then name = nil end
    if name and Do("People", "Key", name) then name = name:gsub("%-.*$", "") end
    if name == wantTarget and not waitTarget then return end
    wantTarget = name
    if waitTarget then return end
    waitTarget = NS.InCombat()
    NS.AfterCombat(ApplyTarget)
end

local function BuildTarget(mid)
    local Kit = NS.Kit
    local skin = Kit.Button(mid, "Mirar", 92, 24)
    skin:SetPoint("TOPRIGHT")
    skin:EnableMouse(false)
    local b = CreateFrame("Button", "EncantadorTargetButton", mid, "SecureActionButtonTemplate")
    b:SetSize(66, 24)
    b:SetPoint("TOPRIGHT")
    b:SetFrameLevel(skin:GetFrameLevel() + 2)
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("type", "macro")
    b:SetAttribute("useOnKeyDown", false)
    Kit.Tooltip(b, "Mirar este cliente", "Precisa estar perto para o jogo achar.")
    b:HookScript("OnEnter", function() skin.hot = true skin:Skin() end)
    b:HookScript("OnLeave", function() skin.hot = false skin:Skin() end)
    b:Hide()
    skin:Hide()
    ui.target, ui.targetSkin = b, skin
end

-------------------------------------------------------------------------------
-- Coluna do meio: montagem
-------------------------------------------------------------------------------
-- Linha de titulo: texto a esquerda, botoes a direita
local function Band(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("LEFT")
    f:SetPoint("RIGHT")
    f:SetHeight(24)
    f.text = NS.Kit.Text(f, 13, "gold")
    f.text:SetPoint("LEFT", 2, 0)
    f.rule = NS.Kit.Rule(f)
    f.rule:SetPoint("BOTTOMLEFT")
    f.rule:SetPoint("BOTTOMRIGHT")
    return f
end

local function BuildCard(box)
    local Kit = NS.Kit
    local card = CreateFrame("Frame", nil, box)
    card:SetPoint("TOPLEFT")
    card:SetPoint("TOPRIGHT")
    card:SetHeight(60)
    ui.card, ui.cardStack = card, Kit.Stack(card, 4)

    -- nome: um botao com letra de titulo
    local name = CreateFrame("Button", nil, card)
    name._kitButton = true
    name:SetSize(200, 24)
    name.label = Kit.Text(name, 17, "gold", "LEFT", Kit.TITLE_FONT)
    name.label:SetPoint("LEFT")
    name:SetScript("OnClick", NS.Wrap(function()
        local o = Selected()
        if o then Do("People", "Whisper", o.name) end
    end))
    name:SetScript("OnEnter", NS.Wrap(function() name.label:SetColor("accent") end))
    name:SetScript("OnLeave", NS.Wrap(function() name.label:SetColor("gold") end))
    Kit.Tooltip(name, "Sussurrar", "Abre a caixa de chat já com o nome dele.")
    ui.who = ui.cardStack:Add(name)
    ui.status = ui.cardStack:Add(Kit.Text(card, 11, "dim"):Wrap(), 0)
    ui.notice = ui.cardStack:Add(Kit.Text(card, 12, "red"):Wrap())
    ui.message = ui.cardStack:Add(Kit.Text(card, 12, "text"):Wrap())
    ui.asked = ui.cardStack:Add(Kit.Text(card, 12, "accent"):Wrap())
end

local function BuildLists(box)
    local Kit = NS.Kit
    ui.orderBand = Band(box)
    ui.addAll = Kit.Button(ui.orderBand, "Pôr tudo", nil, 20, function()
        local o = Selected()
        if o then Do("Orders", "AddRequested", o.key) end
    end)
    ui.addAll:SetTip("Põe no pedido tudo que ele pediu", function()
        local o = Selected()
        return o and Names(NotYet(o)) or nil
    end)
    ui.logLink = Kit.Link(ui.orderBand, "", function()
        Page.showLog = not Page.showLog
        Page.Refresh()
    end, "O que aconteceu com este cliente")
    ui.logLink:SetPoint("RIGHT", -2, 0)
    ui.addAll:SetPoint("RIGHT", ui.logLink, "LEFT", -10, 0)

    ui.lines = Kit.List(box, {
        columns = { { key = "done", width = 20 }, { key = "name", flex = true, minWidth = 190, size = 13 },
            { key = "qty", width = 66, align = "CENTER" }, { key = "x", width = 18 } },
        rowHeight = 26, makeRow = MakeLine, draw = DrawLine, empty = "Nada no pedido ainda. Use o + das receitas ao lado.",
    })
    ui.matBand = Band(box)
    ui.matBand.text:SetText("Entregue / precisa")
    ui.arrived = Kit.Button(ui.matBand, "Avisar", nil, 20, function()
        local o = Selected()
        if o then Send(o.key, "recebido", "Mensagem enviada") end
    end)
    ui.arrived:SetPoint("RIGHT", -2, 0)
    ui.arrived:SetTip("Avisar o que chegou", "Manda para ele a lista do que já entregou.")
    ui.mats = Kit.List(box, { columns = { { key = "void", flex = true } }, rowHeight = 21, makeRow = MakeMat, draw = DrawMat,
        empty = "", onEnter = function() end })
    ui.cost = Kit.Text(box, 11, "dim"):Wrap()

    ui.log = Kit.List(box, {
        columns = { { key = "time", width = 46, align = "RIGHT", top = 4, size = 11, color = "dim" }, { key = "void", flex = true } },
        rowHeight = LogHeight, draw = DrawLog, empty = "Nada aconteceu ainda.",
        makeRow = function(row) row.body = Kit.Text(row, 11, "text"):Wrap() end,
        onClick = ClickLog,
        onEnter = function(e, row)
            if e.k ~= "encanto" then return end
            GameTooltip:SetOwner(row, "ANCHOR_TOP")
            GameTooltip:SetText(NS.T("Shift+clique: manda os materiais. Ctrl+clique: tira do pedido."), 1, 1, 1, 1, true)
            GameTooltip:Show()
        end,
    })
    ui.essential = Kit.Check(box, "só o essencial", function() return Page.essential end, function(v)
        Page.essential = v
        Page.Refresh()
    end)
    ui.essential:SetTip("Esconde convites, entradas e saídas")
end

local function BuildActions(box)
    local Kit = NS.Kit
    local flow = Kit.Flow(box, 300, 6)
    flow:SetPoint("BOTTOMLEFT")
    flow:SetPoint("BOTTOMRIGHT")
    ui.actions = flow
    local function Act(label, tip, lines, fn, kind)
        local b = flow:Add(Kit.Button(flow, label, nil, 24, function(self)
            local o = Selected()
            if o then fn(o, self) end
        end, nil, kind))
        b:SetTip(tip, lines)
        return b
    end
    ui.sendOrder = Act("Mandar pedido", "Manda o resumo do pedido", "Lista, materiais e o que fazer na troca.",
        function(o) Send(o.key, "pedido", "Pedido enviado") end, "primary")
    ui.askMats = Act("Pedir materiais", "Manda a lista de materiais", "Depois da primeira entrega, só o que ainda falta.",
        function(o) Send(o.key, "materiais", "Materiais enviados") end)
    ui.short = Act("Lista curta", "Manda só os encantamentos do pedido", "Sem os materiais.",
        function(o) Send(o.key, "encantos", "Mensagem enviada") end)
    ui.search = Act("Procurar na AH", "Procura na casa de leilões o que falta", "Desconta o que ele entregou e o que está nas suas bolsas.", SearchAH)
    ui.clear = Act("Limpar", "Tira todos os encantamentos do pedido", "Pergunta antes. O dinheiro e os materiais continuam.",
        function(o, self) Kit.Ask(self, "Limpar mesmo?", 3, function() Do("Orders", "ClearItems", o.key) end) end, "danger")
    ui.more = Act("Mais...", "Conversa, compras, pedido extra, despesa e fechar", nil, function(o, self) CustomerMenu(self, o) end)
end

local function BuildMiddle(mid)
    local Kit = NS.Kit
    BuildTarget(mid)
    local box = CreateFrame("Frame", nil, mid)
    box:SetAllPoints()
    ui.box = box
    BuildCard(box)
    BuildLists(box)
    BuildActions(box)
    ui.midEmpty = Kit.Empty(mid, "Clique num cliente ou pedido à esquerda para ver o que ele quer, os materiais e o que já foi feito.",
        "Criar pedido à mão", function()
            ui.addBar:Show()
            ui.footStack:Layout()
            ui.name:SetFocus()
        end)
    ui.midEmpty:Hide()
    box:HookScript("OnSizeChanged", NS.Wrap(function() if Page._PlaceMiddle then Page._PlaceMiddle() end end))
    ui.actions:HookScript("OnSizeChanged", NS.Wrap(function() if Page._PlaceMiddle then Page._PlaceMiddle() end end))
end

-------------------------------------------------------------------------------
-- Coluna do meio: altura. Falta espaco: primeiro a mensagem dobra numa linha,
-- depois saem os botoes secundarios (estao em "Mais..."), o titulo dos materiais,
-- o "Pediu" (esta na dica do Pôr tudo) e o custo; por fim os materiais rolam.
-- Sempre 3 linhas do pedido a vista; na janela minima com letra maxima, 1.
-------------------------------------------------------------------------------
-- level: 0 = tudo, 1 = mensagem numa linha, 2 = estado numa linha e sem "Pediu"
local function CardTexts(level)
    local w = ui.box:GetWidth()
    ui.notice:SetWidth(w)
    ui.asked:SetWidth(w)
    ui.asked:SetShown(level < 2 and ui.hasAsked == true)
    if level >= 1 then ui.message:Fit(w) else ui.message:Wrap(w) end
    if level >= 2 then ui.status:Fit(w) else ui.status:Wrap(w) end
    return ui.cardStack:Layout()
end

local function PutActions(few)
    ui.short:SetShown(not few)
    ui.search:SetShown(not few)
    ui.clear:SetShown(not few and ui.lineCount > 0)
    ui.actions:Layout()
    return ui.actions:GetHeight()
end

local function Put(widget, y, h)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", ui.box, "TOPLEFT", 0, -y)
    widget:SetPoint("TOPRIGHT", ui.box, "TOPRIGHT", 0, -y)
    widget:SetHeight(h)
    return y + h
end

function Page._PlaceMiddle()
    if not ui.box or not ui.box:IsShown() or not ui.lineCount then return end
    local H, W = ui.box:GetHeight() or 0, ui.box:GetWidth() or 0
    if H < 50 or W < 50 then return end
    local scale = max(1, NS.Kit.FontScale())
    local rowO, rowM = floor(26 * scale + 0.5), floor(21 * scale + 0.5)
    local band, lines = max(24, LineH(13) + 6), ui.lineCount
    local wantO = lines > 0 and lines * rowO or ceil(40 * scale)
    local leastO = lines > 0 and min(3, lines) * rowO or wantO
    local mats = ui.matCount > 0 and not Page.showLog
    local wantM = mats and ui.matCount * rowM or 0
    ui.cost:SetWidth(W)
    local costH = mats and NS.Kit.TextHeight(ui.cost:GetText() or "", 11, W) + 6 or 0

    local card, foot, matBand = CardTexts(0), PutActions(false), mats
    local function Tight()
        return card + 6 + band + leastO + (matBand and band + 6 or 0) + wantM + costH + 10 + foot > H
    end
    if Tight() then card = CardTexts(1) end
    if Tight() then foot = PutActions(true) end
    if Tight() then matBand = false end
    -- daqui pra baixo os materiais ja rolam: so aperta se nem duas linhas couberem
    wantM = min(wantM, 2 * rowM)
    if Tight() then card = CardTexts(2) end
    if Tight() then costH = 0 end
    wantM = mats and ui.matCount * rowM or 0

    ui.card:SetHeight(max(1, card))
    local y = Put(ui.orderBand, card + 6, band)
    local room = max(1, H - y - foot - 10)
    if Page.showLog then
        ui.essential:ClearAllPoints()
        ui.essential:SetPoint("TOPLEFT", ui.box, "TOPLEFT", 2, -(y + 5))
        Put(ui.log, y + 30, max(20, room - 30))
        return
    end
    room = room - costH - (matBand and band + 6 or 0)
    local h = min(wantM, max(room - leastO, min(wantM, 2 * rowM)))
    if room - h < rowO then h = room - rowO end
    if h < rowM then h = 0 end
    y = Put(ui.lines, y, max(20, min(wantO, room - h)))
    ui.matBand:SetShown(matBand)
    if matBand then y = Put(ui.matBand, y + 6, band) end
    ui.mats:SetShown(h > 0)
    if h > 0 then y = Put(ui.mats, y, h) end
    ui.cost:SetShown(costH > 0)
    ui.cost:ClearAllPoints()
    ui.cost:SetPoint("TOPLEFT", ui.box, "TOPLEFT", 2, -(y + 4))
end

local function StatusText(o)
    local out = {}
    if o.state == "ativo" then
        out[1] = InGroup(o) and Color("green", NS.T("no grupo")) or o.source == "troca" and NS.T("só troca") or Color("amber", NS.T("fora do grupo"))
        out[2] = NS.T("atendendo há %s", Age(o.startedAt or o.at))
    else
        out[1] = NS.T("pedido há %s", Age(o.at))
        local where = o.channel and Do("Chat", "SourceLabel", o.channel)
        out[2] = where and where ~= "" and where or NS.T(SOURCE[o.source or ""] or "chat")
    end
    if o.zone and o.zone ~= "" then out[#out + 1] = o.zone end
    if o.level then out[#out + 1] = NS.T("nível %d", o.level) end
    if (Num(o.paid) or 0) > 0 then out[#out + 1] = NS.T("pagou %s", NS.Kit.Money(o.paid)) end
    if (Num(o.spent) or 0) > 0 then out[#out + 1] = NS.T("gastei %s", NS.Kit.Money(o.spent)) end
    return table.concat(out, " · ")
end

local function CostText(mats)
    local need, missing = {}, {}
    for _, m in ipairs(Table(mats.list)) do
        need[#need + 1] = { id = m.id, count = m.need }
        if m.missing > 0 then missing[#missing + 1] = { id = m.id, count = m.missing } end
    end
    if #need == 0 then return "" end
    local text = NS.T("Custo %s (est.)", tostring(Do("Prices", "CostText", need) or "?"))
    if #missing == 0 then return text .. " · " .. Color("green", NS.T("tudo entregue")) end
    if #missing < #need or missing[1].count ~= need[1].count then
        text = text .. " · " .. NS.T("falta %s", tostring(Do("Prices", "CostText", missing) or "?"))
    end
    return text
end

-- Titulo, "Pôr tudo" e o link na mesma linha: faltou lugar, o texto encurta.
local function FitBand(o, all)
    local w, n = ui.box:GetWidth() - 16, #Table(o.log)
    local tries = Page.showLog and { "Voltar ao pedido", "Voltar" } or { NS.T("Histórico (%d)", n), "Histórico" }
    local done, total = Do("Orders", "Progress", o)
    local count = (total or 0) > 0 and (done or 0) .. "/" .. total or ""
    local function Fits()
        return NS.Kit.TextWidth(ui.orderBand.text) + ui.logLink:GetWidth() + (all and ui.addAll:GetWidth() + 10 or 0) + 14 <= w
    end
    ui.addAll:SetShown(all)
    ui.orderBand.text:SetText(NS.T("Pedido") .. (count ~= "" and " " .. count or ""))
    for _, label in ipairs(tries) do
        ui.logLink:SetLabel(label)
        if Fits() then break end
    end
    if not Fits() then ui.orderBand.text:SetText(count) end
    if not Fits() then ui.orderBand.text:SetText("") end
    ui.logLink:SetHeight(max(18, LineH(12) + 3))
end

local function RefreshMiddle()
    local o = Selected()
    ui.box:SetShown(o ~= nil)
    ui.midEmpty:SetShown(o == nil)
    Target(o and o.name or nil)
    if not o then
        ui.lineCount = nil
        return
    end
    ui.who.label:SetText(tostring(Do("People", "Display", o.name) or o.name))
    ui.who.label:Fit(max(40, ui.box:GetWidth() - 76))
    ui.who:SetSize(max(20, ui.who.label:GetWidth()), max(24, LineH(17) + 2))
    ui.status:SetText(StatusText(o))
    ui.notice:SetText(o.notice or "")
    ui.notice:SetShown((o.notice or "") ~= "")
    ui.message:SetText(Quote(o))
    ui.message:SetShown(Quote(o) ~= "")
    local asked, later = NotYet(o), {}
    for _, id in ipairs(asked) do later[#later + 1] = Name(id) end
    if #later == 0 and #Table(o.maybe) > 0 and #Table(o.seq) == 0 then
        ui.asked:SetText(NS.T("Talvez: %s", Names(o.maybe, 4)))
        ui.hasAsked = true
    else
        ui.asked:SetText(#later > 0 and NS.T("Pediu: %s", table.concat(later, ", ")) or "")
        ui.hasAsked = #later > 0
    end

    local items = OrderItems(o)
    FitBand(o, #asked > 0 and not Page.showLog)
    local mats = Do("Orders", "Mats", o.key)
    mats = Table(mats)
    ui.matPair = #Table(mats.list) > 6 and ui.box:GetWidth() >= 420 * max(1, NS.Kit.FontScale())
    local matItems = MatItems(mats, ui.matPair)
    ui.lineCount, ui.matCount, ui.hasGot = #items, #matItems, next(Table(o.got)) ~= nil
    ui.arrived:SetShown(ui.hasGot)
    ui.cost:SetText(CostText(mats))

    local unread = #Table(mats.unknown) > 0
    local complete = mats.complete == true and #items > 0
    ui.askMats:SetLabel(complete and "Tudo recebido" or "Pedir materiais")
    ui.askMats:SetEnabled(#items > 0 and not complete and not unread)
    ui.sendOrder:SetEnabled(#Table(o.seq) > 0)
    ui.short:SetEnabled(#Table(o.seq) > 0)
    ui.search:SetEnabled(#Table(mats.list) > 0 and not complete)

    local log = Page.showLog == true
    for _, w in ipairs({ ui.mats, ui.matBand, ui.cost }) do w:Hide() end       -- _PlaceMiddle mostra o que couber
    ui.lines:SetShown(not log)
    ui.log:SetShown(log)
    ui.essential:SetShown(log)
    Page._PlaceMiddle()
    if log then
        ui.log:SetItems(LogItems(o))
    else
        ui.lines:SetItems(items)
        ui.mats:SetItems(matItems)
    end
end

-------------------------------------------------------------------------------
-- Colunas
-------------------------------------------------------------------------------
-- larguras que cabem: aperta o meio, depois a esquerda
local function Widths()
    local W = root:GetWidth() or 920
    local left = max(LEFT_MIN, min(LEFT_MAX, Num(UI().colLeft) or 230))
    local mid = max(MID_MIN, min(MID_MAX, Num(UI().colMid) or 330))
    local over = left + mid + RIGHT_MIN + 2 * GAP - W
    if over > 0 then
        local take = min(over, mid - MID_FLOOR)
        mid, over = mid - take, over - take
        left = max(LEFT_FLOOR, left - over)
    end
    return floor(left), floor(mid), W
end

local waitLayout = false
local function Layout()
    if not root then return end
    if NS.InCombat() then
        if waitLayout then return end
        waitLayout = true
        NS.AfterCombat(function() waitLayout = false Layout() end)
        return
    end
    local left, mid, W = Widths()
    if W < 100 then return end
    local x2, x3 = left + GAP, left + mid + 2 * GAP
    local function Column(f, x, w)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", x, 0)
        f:SetPoint("BOTTOMLEFT", x, 0)
        f:SetWidth(max(1, w))
    end
    Column(ui.left, 0, left)
    Column(ui.mid, x2, mid)
    Column(ui.right, x3, W - x3)
    Column(ui.split1, left + 3, 8)
    Column(ui.split2, x3 - GAP + 3, 8)
end

local function BuildSplitters()
    local Kit = NS.Kit
    local function Save(key)
        return function(v)
            UI()[key] = v
            Layout()
            Page.Refresh()
        end
    end
    local function Move(key)
        return function(v)
            UI()[key] = v
            Layout()
        end
    end
    ui.split1 = Kit.Splitter(root, function()
        local left, mid, W = Widths()
        return left, LEFT_MIN, min(LEFT_MAX, W - mid - RIGHT_MIN - 2 * GAP)
    end, Save("colLeft"), Move("colLeft"))
    ui.split2 = Kit.Splitter(root, function()
        local left, mid, W = Widths()
        return mid, MID_MIN, min(MID_MAX, W - left - RIGHT_MIN - 2 * GAP)
    end, Save("colMid"), Move("colMid"))
end

-------------------------------------------------------------------------------
-- Pagina
-------------------------------------------------------------------------------
function Page.Build(parent)
    if root then return root end
    root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints(parent)
    Page.frame = root
    ui.left = CreateFrame("Frame", nil, root)
    ui.mid = CreateFrame("Frame", nil, root)
    ui.right = CreateFrame("Frame", nil, root)
    BuildSplitters()
    Layout()
    BuildLeft(ui.left)
    BuildMiddle(ui.mid)
    local recipes = NS.UI.Recipes
    if recipes and recipes.Build then
        local ok, col = NS.Safe(recipes.Build, ui.right, { mode = "pedido" })
        ui.recipes = ok and col or nil
    end
    root:HookScript("OnSizeChanged", NS.Wrap(function() Layout() NS.Kit.Queue(Page) end))
    NS.Ticker(AGE_EVERY, function()
        if not root:IsVisible() then return end
        ui.list:DrawRows()
        SeenSoon()
        local o = Selected()
        if o and ui.box:IsShown() then ui.status:SetText(StatusText(o)) end
    end)
    return root
end

function Page.Refresh()
    if not root then return end
    NS.Safe(RefreshLeft)
    NS.Safe(RefreshMiddle)
    if ui.recipes then NS.Safe(ui.recipes.Refresh, ui.recipes) end
end

function Page.Show(_, arg)
    if type(arg) == "string" and arg ~= "" and Do("Orders", "Get", arg) then Do("Orders", "Select", arg) end
    Page.Refresh()
end

function Page.Hide()
    Do("Orders", "Hover", nil)
    if NS.Kit.CloseMenus then NS.Kit.CloseMenus() end
end

function Page.OnSize()
    Layout()
    Page.Refresh()
end

-- pedidos esperando atendimento
function Page.Badge()
    local requests = Do("Orders", "Count")
    return Num(requests) and requests > 0 and requests or nil
end

function Page.Card()
    return { title = "Pedidos", lines = {
        "Quem pede encantamento no chat aparece à esquerda. Clique para abrir o cartão dele.",
        "À direita, o + de uma receita põe no pedido. Os materiais somam sozinhos.",
        "Na troca, o que ele entrega e o que você encanta é anotado sem você fazer nada.",
    } }
end

Page.ui = ui        -- pecas da tela (testes e /enc layout)

for _, signal in ipairs({ "PEDIDOS", "SELECAO", "GRUPO", "RECEITAS", "BOLSAS", "PRECOS", "TRABALHO", "TROCA", "OPCAO", "IDIOMA", "TEMA" }) do
    NS.Listen(signal, function() if root then NS.Kit.Queue(Page) end end)
end
NS.On("PLAYER_TARGET_CHANGED", function() if root then NS.Kit.Queue(Page) end end)

NS.Locale.Add({
    ["chat"] = "chat", ["sussurro"] = "whisper", ["troca"] = "trade", ["posto à mão"] = "added by hand", ["mago"] = "mage",
    ["outra camada"] = "another layer", ["pergunta"] = "question", ["menu"] = "menu", ["entrou no grupo"] = "joined the group",
    ["não deu certo"] = "that did not work", ["%d s"] = "%d s", ["%d min"] = "%d min", ["%d h"] = "%d h", ["%d d"] = "%d d",
    ["talvez %s"] = "maybe %s", ["portal para %s"] = "portal to %s", ["portal"] = "portal", ["comida ou água"] = "food or water",
    ["não tenho: %s"] = "I don't have: %s", ["algo para %s"] = "something for %s", ["pedido geral"] = "general request",
    ["Convite enviado"] = "Invite sent", ["Verificando onde ele está..."] = "Checking where they are...",
    ["não deu para convidar"] = "could not invite", ["Finalizar %s mesmo?"] = "Really finish %s?",
    ["não falta material para este pedido"] = "no materials are missing for this order", ["Lista de compras: %s"] = "Shopping list: %s",
    ["Lista salva no Auctionator"] = "List saved in Auctionator", ["escreva o nome do cliente"] = "type the customer's name",
    ["escreva o nome ou mire num jogador"] = "type the name or target a player", ["nome inválido"] = "invalid name",
    ["Sussurrar"] = "Whisper", ["Escolher para mirar"] = "Select to target",
    ["Abre o cartão dele: o botão Mirar fica no alto."] = "Opens their card: the Target button is at the top.",
    ["Convidar"] = "Invite", ["Ver conversa"] = "Show conversation",
    ["Lista curta do pedido"] = "Short order list", ["Avisar o que chegou"] = "Say what arrived", ["Mensagem enviada"] = "Message sent",
    ["Copiar lista de compras"] = "Copy shopping list", ["Salvar lista no Auctionator"] = "Save list in Auctionator",
    ["Pedido extra..."] = "Extra request...", ["Despesa ou receita..."] = "Expense or income...", ["Abrir cartão"] = "Expand card",
    ["Minimizar cartão"] = "Collapse card", ["Começar atendimento"] = "Start service", ["Finalizar"] = "Finish", ["Tirar da lista"] = "Remove from the list",
    ["Finalizar o pedido de %s?"] = "Finish %s's order?", ["Fechar e ignorar"] = "Close and ignore",
    ["Fechar o pedido e ignorar %s?"] = "Close the order and ignore %s?",
    ["Ordem: mais novos"] = "Order: newest", ["Ordem: nome"] = "Order: name", ["Ordem: última troca"] = "Order: last trade",
    ["Clientes"] = "Customers", ["Minimizar todos"] = "Collapse all", ["Minimizar os prontos"] = "Collapse finished ones",
    ["Abrir todos"] = "Expand all", ["Finalizar todos..."] = "Finish all...",
    ["convidado"] = "invited", ["mensagem enviada"] = "message sent", ["em %s"] = "in %s", ["pediu de novo"] = "asked again", ["teste"] = "test",
    ["%s, há %s"] = "%s, %s ago", ["nível %d"] = "level %d", ["Não convidei sozinho: %s"] = "Not invited automatically: %s",
    ["Clique: abre o cartão dele. De novo: solta."] = "Click: opens their card. Again: deselects.",
    ["Direito: tudo que dá para fazer."] = "Right-click: everything you can do.",
    ["Mensagem"] = "Message", ["Manda uma mensagem para ele"] = "Sends them a message",
    ["Com itens no pedido: o resumo e os materiais. Sem itens: a saudação."] = "With items in the order: the summary and materials. Without: the greeting.",
    ["Convida para o grupo"] = "Invites to the group",
    ["Com a conferência de cidade ligada, vê antes onde ele está."] = "With the city check on, first looks up where they are.",
    ["Ignorar %s? Clique de novo."] = "Ignore %s? Click again.", ["Ignorar este jogador"] = "Ignore this player",
    ["Os pedidos dele não aparecem mais. Pergunta antes."] = "Their requests no longer show. Asks first.",
    ["Tirar o pedido de %s? Clique de novo."] = "Remove %s's request? Click again.",
    ["Se algo já foi entregue ou feito, o pedido vai para o histórico. Pergunta antes."] = "If anything was delivered or done, the order goes to the history. Asks first.",
    ["Mais ações"] = "More actions", ["Fecha o pedido e guarda no histórico. Se falta algo, pergunta antes."] = "Closes the order and keeps it in the history. Asks first if something is missing.",
    ["vazio"] = "empty", ["pronto"] = "done", ["CLIENTES"] = "CUSTOMERS", ["PEDIDOS"] = "REQUESTS",
    ["Nenhum canal ligado: não estou ouvindo ninguém."] = "No channel is on: I am not listening to anyone.",
    ["Nenhum pedido ainda. Estou ouvindo: %s."] = "No requests yet. Listening to: %s.", ["Escolher canais"] = "Choose channels",
    ["Cliente"] = "Customer", ["Criar um pedido à mão"] = "Create an order by hand",
    ["Escreva o nome. Vazio: usa o jogador que você está mirando."] = "Type the name. Empty: uses the player you are targeting.",
    ["Criar pedido para %s"] = "Create an order for %s", ["É o jogador que você está mirando."] = "That is the player you are targeting.",
    ["Ordem, minimizar e finalizar todos"] = "Order, collapse and finish all", ["Nome Sobrenome"] = "First Last", ["Criar"] = "Create", ["Cria o pedido"] = "Creates the order",
    ["Auto"] = "Auto", ["Convite automático"] = "Auto invite",
    ["Convida sozinho quem pedir um encantamento que você faz. Desliga a conferência de cidade."] = "Invites anyone who asks for an enchant you can do. Turns the city check off.",
    ["Cidade"] = "City", ["Escolha a cidade"] = "Choose the city", ["Conferir a cidade antes de convidar"] = "Check the city before inviting",
    ["Escolha a cidade em Opções > Convites: sem ela não há o que conferir."] = "Choose the city in Options > Invites: without it there is nothing to check.",
    ["Confere se ele está em %s. Desliga o convite automático."] = "Checks that they are in %s. Turns automatic invites off.",
    ["Nível"] = "Level", ["Nv. %d+"] = "Lv. %d+", ["Nível mínimo para convidar"] = "Minimum level to invite",
    ["Só vale junto com a conferência de cidade. O número fica em Opções > Convites."] = "Only applies together with the city check. The number is in Options > Invites.",
    ["Para %s"] = "For %s", ["Marcar como feito"] = "Mark as done",
    ["Clique de novo para desmarcar. Conta os materiais como num encantamento de verdade."] = "Click again to undo. Counts the materials like a real enchant.",
    ["Um a menos"] = "One less", ["Um a mais"] = "One more", ["Tirar \"%s\"? Clique de novo."] = "Remove \"%s\"? Click again.",
    ["Tirar do pedido"] = "Remove from the order", ["Pergunta antes."] = "Asks first.", ["sobra %d"] = "%d extra",
    ["pedido criado (%s)"] = "order created (%s)", ["convite enviado"] = "invite sent", ["saiu do grupo"] = "left the group", ["entregou %s"] = "gave %s",
    ["recebeu de mim %s"] = "got from me %s", ["pagou %s"] = "paid %s", ["despesa de %s"] = "expense of %s", ["material meu: %s"] = "my materials: %s",
    ["feito: %s"] = "done: %s", ["encantei item meu: %s"] = "enchanted my own item: %s", ["pedido extra: \"%s\""] = "extra request: \"%s\"",
    ["pedido fechado"] = "order closed", ["atendimento começou"] = "service started", ["pedido reaberto"] = "order reopened",
    ["Materiais enviados"] = "Materials sent", ["Mirar"] = "Target", ["Mirar este cliente"] = "Target this customer",
    ["Precisa estar perto para o jogo achar."] = "They must be nearby for the game to find them.",
    ["Abre a caixa de chat já com o nome dele."] = "Opens the chat box with their name filled in.",
    ["Pôr tudo"] = "Add all", ["Põe no pedido tudo que ele pediu"] = "Adds everything they asked for", ["O que aconteceu com este cliente"] = "What happened with this customer",
    ["Nada no pedido ainda. Use o + das receitas ao lado."] = "Nothing in the order yet. Use the + of the recipes on the right.",
    ["Nada aconteceu ainda."] = "Nothing happened yet.",
    ["Shift+clique: manda os materiais. Ctrl+clique: tira do pedido."] = "Shift+click: sends the materials. Ctrl+click: removes it from the order.",
    ["só o essencial"] = "essentials only", ["Esconde convites, entradas e saídas"] = "Hides invites, joins and leaves",
    ["Mandar pedido"] = "Send order", ["Manda o resumo do pedido"] = "Sends the order summary", ["Lista, materiais e o que fazer na troca."] = "List, materials and what to do in the trade.",
    ["Pedido enviado"] = "Order sent", ["Pedir materiais"] = "Ask for materials", ["Tudo recebido"] = "All received", ["Manda a lista de materiais"] = "Sends the material list",
    ["Depois da primeira entrega, só o que ainda falta."] = "After the first delivery, only what is still missing.",
    ["Lista curta"] = "Short list", ["Manda só os encantamentos do pedido"] = "Sends only the enchants in the order", ["Sem os materiais."] = "Without the materials.",
    ["Avisar"] = "Notify", ["Manda para ele a lista do que já entregou."] = "Sends them the list of what they already delivered.", ["Procurar na AH"] = "Search the AH",
    ["Procura na casa de leilões o que falta"] = "Searches the auction house for what is missing",
    ["Desconta o que ele entregou e o que está nas suas bolsas."] = "Subtracts what they delivered and what is in your bags.",
    ["Limpar"] = "Clear", ["Limpar mesmo?"] = "Really clear?", ["Tira todos os encantamentos do pedido"] = "Removes every enchant from the order",
    ["Pergunta antes. O dinheiro e os materiais continuam."] = "Asks first. The gold and materials stay.",
    ["Mais..."] = "More...", ["Conversa, compras, pedido extra, despesa e fechar"] = "Conversation, shopping, extra request, expense and close",
    ["Clique num cliente ou pedido à esquerda para ver o que ele quer, os materiais e o que já foi feito."] =
        "Click a customer or request on the left to see what they want, the materials and what is done.",
    ["Criar pedido à mão"] = "Create an order by hand", ["no grupo"] = "in the group", ["só troca"] = "trade only", ["fora do grupo"] = "not in the group",
    ["atendendo há %s"] = "serving for %s", ["pedido há %s"] = "asked %s ago", ["gastei %s"] = "spent %s", ["Custo %s (est.)"] = "Cost %s (est.)",
    ["tudo entregue"] = "all delivered", ["falta %s"] = "missing %s", ["Talvez: %s"] = "Maybe: %s", ["Pediu: %s"] = "Asked for: %s", ["Pedido"] = "Order",
    ["Voltar ao pedido"] = "Back to the order", ["Voltar"] = "Back", ["Histórico"] = "History", ["Histórico (%d)"] = "History (%d)", ["Entregue / precisa"] = "Delivered / needed", ["Pedidos"] = "Orders",
    ["Quem pede encantamento no chat aparece à esquerda. Clique para abrir o cartão dele."] = "Whoever asks for an enchant in chat shows up on the left. Click to open their card.",
    ["À direita, o + de uma receita põe no pedido. Os materiais somam sozinhos."] = "On the right, a recipe's + adds it to the order. Materials add up by themselves.",
    ["Na troca, o que ele entrega e o que você encanta é anotado sem você fazer nada."] = "In the trade, what they hand over and what you enchant is noted without you doing anything.",
})
