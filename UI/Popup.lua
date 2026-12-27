-- Encantador - avisos na tela: pedido novo, pedido extra, despesa/receita, criar
-- pedido para quem entrou, contar ouro como gorjeta. Uma fila so.
-- Contrato em docs/arq/60-ui.md, secao 11.
--
--   Popup.Push(tipo, dados) -> lugar na fila, ou nil se nao entrou
--     "pedido"  { key, name }                 "criar"   { key, name }
--     "extra"   { key, name }                 "contar"  { id, key, name, copper }
--     "despesa" { key, name }  (sem key: despesa avulsa)
--   Popup.Clear()   Popup.Toggle() -> mostrando?   Popup.Count()
--
-- Nenhum botao seguro dentro: os cartoes entram e saem quando quiserem.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Popup = {}
NS.UI.Popup = Popup

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, max, min = math.floor, math.max, math.min

NS.Defaults("svc", { popup = true, popupOpen = false, popupSeconds = 20, popupNewest = true, popupWhisper = false })

local WIDTH, GAP, VISIBLE, MAX_QUEUE = 340, 6, 3, 50
local INPUT = { extra = true, despesa = true }      -- esperam o jogador: nao somem sozinhos
local ACTIVE_KIND = { pedido = true, extra = true }     -- so existem enquanto o pedido existir

local queue = {}                -- { kind, key, name, id, copper, left = s que faltam, at }
local first = 0                 -- quantos pular (botoes < >)
local hidden = false            -- escondido por Popup.Toggle
local float, cards = nil, {}
local clock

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
local function Str(v) return type(v) == "string" and not NS.IsSecret(v) and v ~= "" and v or nil end
local function Svc() return NS.DB().svc end

local function Seconds()
    return max(5, min(120, tonumber(Svc().popupSeconds) or 20))
end

local function MainOpen()
    local main = NS.UI.Main
    if type(main) ~= "table" or type(main.IsShown) ~= "function" then return false end
    local ok, on = NS.Safe(main.IsShown)
    return ok and on == true
end

local function Say(ok, why, good)
    NS.Kit.Toast(NS.T(tostring(ok and good or why or "não deu certo")), ok and "ok" or "warn")
    return ok
end

local function Instance()
    if type(IsInInstance) ~= "function" then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and not NS.IsSecret(inside) and inside == true and not Svc().inInstance
end

local function Name(id)
    local r = Table(Do("Prof", "Get", id))
    local short = tostring(Do("Prof", "Short", id) or "#" .. tostring(id))
    if not r.slot or r.slot == "other" then return short end
    return tostring(Do("Vocab", "SlotLabel", r.slot) or "") .. " " .. short
end

local function Names(ids, most)
    local out = {}
    for i, id in ipairs(Table(ids)) do
        if i > most then
            out[#out] = out[#out] .. " +" .. (#ids - most)
            break
        end
        out[#out + 1] = Name(id)
    end
    return table.concat(out, ", ")
end

-------------------------------------------------------------------------------
-- Texto do pedido
-------------------------------------------------------------------------------
local function SlotNames(set)
    local out = {}
    for _, slot in ipairs(Table(NS.Vocab and NS.Vocab.SLOTS)) do
        if Table(set)[slot] then out[#out + 1] = tostring(Do("Vocab", "SlotLabel", slot) or slot) end
    end
    return table.concat(out, ", ")
end

-- -> o que quer, aviso em vermelho
local function Wants(o)
    if #Table(o.ids) > 0 then return Names(o.ids, 3) end
    if #Table(o.maybe) > 0 then return NS.T("talvez %s", Names(o.maybe, 3)) end
    if o.service == "portal" then
        return o.dest and NS.T("portal para %s", Do("City", "Name", o.dest) or o.dest) or NS.T("um portal")
    end
    if o.service == "comida" then return NS.T("comida ou água") end
    local lacking = Do("Group", "Lacking", o) == true      -- a mesma regra do botao; nunca sem a lista de receitas lida
    if #Table(o.unlearned) > 0 then
        return Names(o.unlearned, 3), lacking and NS.T("você não aprendeu este encantamento") or nil
    end
    local slots = SlotNames(o.slots)
    if slots ~= "" then
        return NS.T("algo para %s", slots), lacking and NS.T("não tenho encantamento para isso") or nil
    end
    return NS.T("um encantador")
end

-- "tem a receita", so quando a leitura tem certeza do encantamento
local function HasText(o)
    local n = #Table(o.ids)
    if n == 0 or o.service then return "" end
    return NS.T(n > 1 and "Você tem as receitas" or "Você tem a receita")
end

local function RequestText(o)
    local wants, red = Wants(o)
    local warn = {}
    if red then warn[1] = red end
    if #Table(o.ids) > 0 and #Table(o.unlearned) > 0 then
        warn[#warn + 1] = NS.T("Você não tem a receita: %s", Names(o.unlearned, 3))
    end
    local town = Do("City", "Elsewhere", o)
    if town then warn[#warn + 1] = NS.T("está em outra cidade: %s", Do("City", "Name", town) or town) end
    if Str(o.notice) and o.notice ~= warn[1] then
        local dup = town and o.notice:find(tostring(Do("City", "Name", town) or town), 1, true)
        if not dup then warn[#warn + 1] = NS.T(o.notice) end
    end
    local where = {}
    if Str(o.zone) then where[1] = NS.T("em %s", o.zone) end
    if tonumber(o.level) then where[#where + 1] = NS.T("nível %d", o.level) end
    local from = o.channel and Do("Chat", "SourceLabel", o.channel)
    if Str(from) then where[#where + 1] = from end
    local said = Str(o.display) or Str(o.text)
    return wants, said and "\"" .. said .. "\"" or "", table.concat(warn, "\n"), table.concat(where, " · ")
end

-------------------------------------------------------------------------------
-- Fila
-------------------------------------------------------------------------------
local function Find(kind, data)
    for i, it in ipairs(queue) do
        if it.kind == kind then
            if kind == "contar" then
                if it.id ~= nil and it.id == data.id then return i end
            elseif it.key == data.key then
                return i
            end
        end
    end
end

local function Remove(it)
    for i, x in ipairs(queue) do
        if x == it then
            table.remove(queue, i)
            first = max(0, min(first, #queue - VISIBLE))
            Popup.Refresh()
            return true
        end
    end
    return false
end

local function Touch(it) it.left = Seconds() end

function Popup.Count() return #queue end

function Popup.Push(kind, data)
    data = Table(data)
    local name = Str(data.name)
    if kind ~= "pedido" and kind ~= "extra" and kind ~= "despesa" and kind ~= "criar" and kind ~= "contar" then return nil end
    local key = Str(data.key) or (name and Do("People", "Key", name)) or nil
    if kind ~= "despesa" and kind ~= "contar" and not key then return nil end
    if kind == "contar" and data.id == nil then return nil end
    if not INPUT[kind] and Instance() then return nil end
    if ACTIVE_KIND[kind] and not Do("Orders", "Get", key) then return nil end
    local it = { kind = kind, key = key, name = name or key or "", id = data.id, copper = tonumber(data.copper) or 0, left = Seconds() }
    local at = Find(kind, it)
    if at then
        queue[at] = it
    elseif Svc().popupNewest ~= false or INPUT[kind] then
        at = 1
        table.insert(queue, 1, it)
        first = 0
    else
        at = #queue + 1
        queue[at] = it
    end
    -- fila cheia: sai o mais velho que nao espera resposta
    while #queue > MAX_QUEUE do
        local out = Svc().popupNewest ~= false and #queue or 1
        for i = 0, #queue - 1 do
            local j = Svc().popupNewest ~= false and #queue - i or 1 + i
            if not INPUT[queue[j].kind] and queue[j] ~= it then out = j break end
        end
        table.remove(queue, out)
    end
    if INPUT[kind] then hidden = false end
    Popup.Refresh()
    for i, x in ipairs(queue) do if x == it then return i end end
    return at
end

function Popup.Clear()
    for i = #queue, 1, -1 do queue[i] = nil end
    first = 0
    Popup.Refresh()
end

local function DropKind(test)
    local any = false
    for i = #queue, 1, -1 do
        if test(queue[i]) then
            table.remove(queue, i)
            any = true
        end
    end
    if any then
        first = max(0, min(first, #queue - VISIBLE))
        Popup.Refresh()
    end
    return any
end

-- Atalho de tecla: esconde; de novo, mostra. Fila vazia: traz os pedidos que esperam.
function Popup.Toggle()
    if #queue == 0 then
        hidden = false
        local list = Table(Do("Orders", "List", "pedido"))
        for i = min(#list, 10), 1, -1 do Popup.Push("pedido", { key = list[i].key, name = list[i].name }) end
        if #queue == 0 then NS.Kit.Toast(NS.T("Nenhum pedido esperando."), "ok") end
    else
        hidden = not hidden
        Popup.Refresh()
    end
    return Popup.IsShown()
end

function Popup.IsShown() return float ~= nil and float:IsShown() end

-------------------------------------------------------------------------------
-- Acoes
-------------------------------------------------------------------------------
local function OpenOrder(it)
    Do("Orders", "Select", it.key)
    local main = NS.UI.Main
    if type(main) == "table" and type(main.Open) == "function" then NS.Safe(main.Open, "pedidos", nil, it.key) end
end

local function Invite(it)
    Touch(it)
    if Svc().popupWhisper then
        local ok, why = Do("Msg", "Send", "invite", { name = it.name }, {}, { route = "sussurro" })
        if Say(ok, why, "Mensagem enviada") then Remove(it) end
        return
    end
    local result, why = Do("Group", "Push", it.key)
    if result == "convidado" then
        Say(true, nil, "Convite enviado")
        Remove(it)
    elseif result == "verificando" then
        Say(true, nil, "Verificando onde ele está...")
    else
        Say(false, why or "não deu para convidar")
        Popup.Refresh()
    end
end

local function Locate(it)
    Touch(it)
    local ok, why = Do("Who", "Ask", it.key, function(found)
        if not found then return Say(false, "não encontrei este jogador") end
        local o = Do("Orders", "Get", it.key)
        if o then
            o.zone, o.level = Str(found.zone) or o.zone, tonumber(found.level) or o.level
        end
        Popup.Refresh()
    end)
    if not ok then Say(false, why) end
end

local function Money(it, card, kind)
    local copper = card.money:GetValue()
    if not copper or copper <= 0 then
        card.money:SetBox("input", 0.96, "red", 1)
        return Say(false, "escreva o valor, por exemplo 1g 50s")
    end
    local id, why = Do("Ledger", "Add", { kind = kind, key = it.key, name = it.key and it.name or nil, copper = copper })
    if Say(id ~= nil, why, kind == "despesa" and "Despesa anotada" or "Receita anotada") then Remove(it) end
end

local function Extra(it, card)
    local text = strtrim(card.input:GetText() or "")
    if text == "" then return Say(false, "escreva o que ele pediu") end
    if Do("Orders", "AddCustom", it.key, text) then Remove(it) else Say(false, "não deu certo") end
end

local function CreateOrder(it)
    local o = Do("Orders", "Ensure", it.name, "grupo")
    if o then
        Do("Orders", "Start", o.key, Do("Group", "Has", it.name) and "grupo" or "manual")
        Remove(it)
    else
        Say(false, "não deu certo")
    end
end

local function CountTip(it)
    local ok, why = Do("Ledger", "SetKind", it.id, "pagamento")
    if Say(ok == true, why, "Contado como gorjeta") then Remove(it) end
end

-------------------------------------------------------------------------------
-- Cartao: um molde so, cada tipo mostra as pecas dele
-------------------------------------------------------------------------------
local BUTTONS = {
    -- nome, texto, dica, explicacao, tipo de botao, tipos de cartao, acao
    { "invite", "Convidar", "Convida para o grupo", "Fica na tela se houver um aviso.", "primary", { pedido = true }, Invite },
    { "message", "Mensagem", "Manda a saudação, ou o pedido se já houver itens", nil, nil, { pedido = true }, function(it)
        Touch(it)
        local ok, why = Do("Orders", "Send", it.key, "recado")
        Say(ok, why, "Mensagem enviada")
    end },
    { "where", "Onde?", "Procura com /who a zona e o nível dele", nil, nil, { pedido = true }, Locate },
    { "ignore", "Ignorar", "Não mostra mais pedidos deste jogador", "Pergunta antes.", "danger", { pedido = true }, function(it, _, self)
        Touch(it)
        NS.Kit.Ask(self, "Ignorar mesmo?", 3, function()
            Do("People", "Ignore", it.name)
            Remove(it)
        end)
    end },
    { "save", "Anotar", "Guarda o pedido extra", "Enter também guarda.", "primary", { extra = true }, Extra },
    { "expense", "Despesa", "Tira do caixa", "O que você gastou com este cliente.", "primary", { despesa = true }, function(it, card) Money(it, card, "despesa") end },
    { "income", "Receita", "Soma no caixa", "Ouro que não veio por uma troca.", nil, { despesa = true }, function(it, card) Money(it, card, "extra") end },
    { "yes", "Criar pedido", "Abre um pedido para ele", nil, "primary", { criar = true }, CreateOrder },
    { "tip", "Contar como gorjeta", "Soma no ouro da sessão e no histórico", nil, "primary", { contar = true }, CountTip },
    { "no", "Não", "Fecha sem fazer nada", nil, nil, { criar = true, contar = true }, function(it) Remove(it) end },
}

local function NewCard(i)
    local Kit = NS.Kit
    local c = Kit.Panel(float.body, WIDTH, 100, { small = true })
    c._path = "Popup" .. i
    float:AddHandle(c)
    -- clique no corpo abre a janela nele; arrastar nao conta como clique
    c:HookScript("OnDragStart", NS.Wrap(function() c.dragged = true end))
    c:HookScript("OnMouseDown", NS.Wrap(function() c.dragged = false end))
    c:HookScript("OnMouseUp", NS.Wrap(function(_, button)
        if c.dragged or button == "RightButton" or not c.item or not ACTIVE_KIND[c.item.kind] then return end
        OpenOrder(c.item)
    end))
    local stack = Kit.Stack(c.body, 4)
    c.stack = stack
    local inner = WIDTH - 24

    local head = CreateFrame("Frame", nil, c.body)
    head:SetSize(inner, 20)
    c.who = Kit.Link(head, "", function()
        if c.item and c.item.name ~= "" then
            Touch(c.item)
            Do("People", "Whisper", c.item.name)
        end
    end, "Sussurrar para ele")
    c.who.label:SetFontSize(14)
    c.who:SetPoint("LEFT")
    c.x = Kit.IconButton(head, "close", 18, nil, function() if c.item then Remove(c.item) end end)
    c.x:SetTip("Fechar este aviso", "O pedido continua na lista.")
    c.x:SetPoint("RIGHT")
    c.kind = Kit.Text(head, 12, "dim")
    c.kind:SetPoint("LEFT", c.who, "RIGHT", 7, 0)
    c.head = stack:Add(head)
    c.wants = stack:Add(Kit.Text(c.body, 13, "text"):Wrap(inner))
    c.has = stack:Add(Kit.Text(c.body, 12, "green"):Wrap(inner))
    c.said = stack:Add(Kit.Text(c.body, 12, "dim"):Wrap(inner))
    c.warn = stack:Add(Kit.Text(c.body, 12, "red"):Wrap(inner))

    local nav = Kit.Flow(c.body, inner, 6)
    c.where = nav:Add(CreateFrame("Frame", nil, nav))
    c.where:SetSize(200, 18)
    c.where.text = Kit.Text(c.where, 11, "dim")
    c.where.text:SetPoint("LEFT")
    c.count = nav:Add(CreateFrame("Frame", nil, nav))
    c.count:SetSize(60, 18)
    c.count.text = Kit.Text(c.count, 11, "gold", "RIGHT")
    c.count.text:SetPoint("RIGHT")
    c.prev = nav:Add(Kit.IconButton(nav, "prev", 18, "Avisos anteriores", function() Popup.Browse(-1) end))
    c.next = nav:Add(Kit.IconButton(nav, "next", 18, "Próximos avisos", function() Popup.Browse(1) end))
    c.nav = stack:Add(nav)

    c.input = stack:Add(Kit.EditBox(c.body, inner, 24, { maxLetters = 200, placeholder = "O que ele pediu",
        onEnter = function() if c.item then Extra(c.item, c) end end }), 6)
    c.money = stack:Add(Kit.EditBox(c.body, 130, 24, { money = true, placeholder = "1g 50s" }), 6)
    local flow = Kit.Flow(c.body, inner, 6)
    c.buttons = {}
    for _, d in ipairs(BUTTONS) do
        local act = d[7]
        local b = flow:Add(Kit.Button(flow, d[2], nil, 24, function(self) if c.item then act(c.item, c, self) end end, nil, d[5]))
        b:SetTip(d[3], d[4])
        c.buttons[d[1]] = b
    end
    c.flow = stack:Add(flow, 7)
    local function Key() return c.item and c.item.kind == "pedido" and c.item.key or nil end
    if NS.Who and NS.Who.Cover then
        NS.Who.Cover(c.buttons.invite, function() return not Svc().popupWhisper and Key() or nil end)
        NS.Who.Cover(c.buttons.where, function()
            local key = Key()
            if key then return key, true end
        end)
    end
    return c
end

local KIND_TEXT = { extra = "pedido extra", despesa = "despesa ou receita", criar = "entrou no seu grupo", contar = "deu ouro numa troca" }

local function Fill(c, it, from)
    local Kit = NS.Kit
    local fresh = c.item ~= it
    local o = it.key and Do("Orders", "Get", it.key) or nil
    c.item = it
    local wants, said, warn, where = "", "", "", ""
    local has = it.kind == "pedido" and HasText(o or {}) or ""
    local kind = NS.T(KIND_TEXT[it.kind] or "")
    if it.kind == "pedido" then
        wants, said, warn, where = RequestText(o or {})
        kind = NS.T(#Table(Table(o).ids) + #Table(Table(o).maybe) > 0 and "quer" or "procura")
    elseif it.kind == "criar" then
        wants = NS.T("Criar um pedido para ele?")
    elseif it.kind == "contar" then
        wants = NS.T("Recebeu %s: contar como gorjeta?", Kit.Money(it.copper))
    elseif it.kind == "despesa" and not it.key then
        kind = ""
    end
    local size = Kit.TextHeight("Ag", 14, 400)
    c.who:SetLabel(it.name ~= "" and tostring(Do("People", "Display", it.name) or it.name) or "Despesa ou receita")
    c.who:SetEnabled(it.name ~= "")
    c.who:SetHeight(max(18, size + 3))
    c.kind:SetText(kind)
    c.kind:Fit(max(10, WIDTH - 24 - c.who:GetWidth() - 7 - 24))
    c.head:SetHeight(max(20, size + 4))
    for _, p in ipairs({ { c.wants, wants }, { c.has, has }, { c.said, said }, { c.warn, warn } }) do
        p[1]:SetText(p[2])
        p[1]:SetShown(p[2] ~= "")
    end

    -- contador so no primeiro cartao, e so quando sobra gente na fila
    local count = from == first + 1 and #queue > VISIBLE
    c.where:SetShown(where ~= "")
    c.count:SetShown(count)
    c.prev:SetShown(count)
    c.next:SetShown(count)
    if count then
        c.count.text:SetText(NS.T("%d a %d de %d", first + 1, min(#queue, first + VISIBLE), #queue))
        c.count:SetSize(math.ceil(Kit.TextWidth(c.count.text)) + 2, max(18, Kit.TextHeight("Ag", 11, 400)))
        c.prev:SetEnabled(first > 0)
        c.next:SetEnabled(first + VISIBLE < #queue)
    end
    if where ~= "" then
        c.where.text:SetText(where)
        c.where.text:Fit(WIDTH - 24 - (count and c.count:GetWidth() + 56 or 0))
        c.where:SetSize(max(1, count and WIDTH - 24 - c.count:GetWidth() - 54 or c.where.text:GetWidth()), max(18, Kit.TextHeight("Ag", 11, 400)))
    end
    c.nav:SetShown(count or where ~= "")
    c.nav:Layout()
    c.input:SetShown(it.kind == "extra")
    c.money:SetShown(it.kind == "despesa")
    if fresh then
        c.input:SetValue(nil)
        c.money:SetValue(nil)
    end
    for _, d in ipairs(BUTTONS) do c.buttons[d[1]]:SetShown(d[6][it.kind] == true) end
    if it.kind == "pedido" then
        c.buttons.invite:SetLabel(Svc().popupWhisper and "Mandar convite" or "Convidar")
        c.buttons.where:SetShown(not (o and Str(o.zone)))
    end
    c.flow:Layout()
    c:SetHeight(c.stack:Layout() + 24)
    c:Show()
    if fresh and INPUT[it.kind] and not it.focused then
        it.focused = true
        if it.kind == "extra" then c.input:SetFocus() else c.money:SetFocus() end
    end
end

-------------------------------------------------------------------------------
-- Tela
-------------------------------------------------------------------------------
local function Tick()
    if not Popup.IsShown() then return end
    local gone = {}
    for _, c in ipairs(cards) do
        local it = c:IsShown() and c.item or nil
        if it and not INPUT[it.kind] and not c:IsMouseOver() then
            it.left = it.left - 0.5
            if it.left <= 0 then gone[#gone + 1] = it end
        end
    end
    for _, it in ipairs(gone) do Remove(it) end
end

local function Start()
    if clock then return end
    clock = NS.Ticker(0.5, Tick)
end
local function Stop()
    if clock then clock:Cancel() end
    clock = nil
end

function Popup.Browse(step)
    first = max(0, min(#queue - VISIBLE, first + step))
    for i = first + 1, min(#queue, first + VISIBLE) do Touch(queue[i]) end
    Popup.Refresh()
end

function Popup.Refresh()
    local show = #queue > 0 and not hidden
    -- em combate nada novo abre; o que ja estava na tela continua
    if show and NS.InCombat() and not Popup.IsShown() then
        NS.AfterCombat(Popup.Refresh)
        return
    end
    if not show then
        if float then float:Hide() end
        for _, c in ipairs(cards) do
            c:Hide()
            c.item = nil
        end
        Stop()
        return
    end
    if not float then
        float = NS.Kit.Float("Popup", WIDTH, 200, { bare = true, point = { "TOP", 0, -120 }, strata = "HIGH" })
    end
    local y, n = 0, 0
    for i = first + 1, min(#queue, first + VISIBLE) do
        local waits = NS.InCombat() and not queue[i].seen
        if not waits then
            n = n + 1
            cards[n] = cards[n] or NewCard(n)
            local c = cards[n]
            queue[i].seen = true
            Fill(c, queue[i], i)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", float.body, "TOPLEFT", 0, -y)
            y = y + c:GetHeight() + GAP
        end
    end
    for i = n + 1, #cards do
        cards[i]:Hide()
        cards[i].item = nil
    end
    if NS.InCombat() then NS.AfterCombat(Popup.Refresh) end
    float:SetHeight(max(48, y - GAP))
    float:Show()
    Start()
end

function Popup.Cards() return cards, float end

-------------------------------------------------------------------------------
-- Sinais
-------------------------------------------------------------------------------
NS.Listen("PEDIDO_NOVO", function(_, key, isRepeat)
    if isRepeat or not Svc().popup then return end
    if not Do("Chat", "Working") or (MainOpen() and not Svc().popupOpen) then return end
    local o = Do("Orders", "Get", key)
    if not o or o.state == "ativo" then return end
    hidden = false
    Popup.Push("pedido", { key = o.key, name = o.name })
end)

NS.Listen("PEDIDOS", function(_, key)
    if #queue == 0 then return end
    -- pedido que sumiu, ou que virou atendimento, leva o aviso junto
    DropKind(function(it)
        if not ACTIVE_KIND[it.kind] or (key and it.key ~= key) then return it.kind == "criar" and Do("Orders", "Get", it.key) ~= nil end
        local o = Do("Orders", "Get", it.key)
        return o == nil or (it.kind == "pedido" and o.state == "ativo")
    end)
    if Popup.IsShown() then NS.Kit.Queue(Popup.Refresh) end
end)

NS.Listen("PAGAMENTO", function(_, id)
    -- ja contado (ou apagado) por outra tela
    DropKind(function(it)
        if it.kind ~= "contar" or it.id ~= id then return false end
        for _, e in ipairs(Table(Table(NS.DB().ledger).log)) do
            if type(e) == "table" and e.id == id then return e.kind ~= "outro" end
        end
        return true
    end)
end)

NS.Listen("TRABALHO", function()
    if Table(NS.Char().estado).mode == "desligado" then DropKind(function(it) return it.kind == "pedido" end) end
end)

for _, signal in ipairs({ "TEMA", "IDIOMA", "RECEITAS" }) do
    NS.Listen(signal, function() if Popup.IsShown() then NS.Kit.Queue(Popup.Refresh) end end)
end
NS.Listen("OPCAO", function(_, section)
    if (section == "ui" or section == "svc") and Popup.IsShown() then NS.Kit.Queue(Popup.Refresh) end
end)
NS.On("PLAYER_ENTERING_WORLD", function()
    if #queue > 0 and Instance() then DropKind(function(it) return not INPUT[it.kind] end) end
end)

NS.Slash("avisos", function() Popup.Toggle() end, "mostra ou esconde os avisos de pedido")

NS.Locale.Add({
    ["não deu certo"] = "that did not work", ["talvez %s"] = "maybe %s", ["portal para %s"] = "portal to %s", ["um portal"] = "a portal",
    ["comida ou água"] = "food or water", ["você não aprendeu este encantamento"] = "you have not learned this enchant",
    ["Você tem a receita"] = "You have the recipe", ["Você tem as receitas"] = "You have the recipes",
    ["Você não tem a receita: %s"] = "You do not have the recipe: %s",
    ["algo para %s"] = "something for %s", ["não tenho encantamento para isso"] = "I have no enchant for that", ["um encantador"] = "an enchanter",
    ["está em outra cidade: %s"] = "is in another city: %s", ["em %s"] = "in %s", ["nível %d"] = "level %d",
    ["Nenhum pedido esperando."] = "No requests waiting.", ["Mensagem enviada"] = "Message sent", ["Convite enviado"] = "Invite sent",
    ["Verificando onde ele está..."] = "Checking where they are...", ["não deu para convidar"] = "could not invite",
    ["não encontrei este jogador"] = "could not find this player", ["escreva o valor, por exemplo 1g 50s"] = "type the amount, for example 1g 50s",
    ["Despesa anotada"] = "Expense recorded", ["Receita anotada"] = "Income recorded", ["escreva o que ele pediu"] = "type what they asked for",
    ["Contado como gorjeta"] = "Counted as a tip", ["Convidar"] = "Invite", ["Convida para o grupo"] = "Invites to the group",
    ["Fica na tela se houver um aviso."] = "Stays on screen if there is a warning.", ["Mensagem"] = "Message",
    ["Manda a saudação, ou o pedido se já houver itens"] = "Sends the greeting, or the order if it already has items",
    ["Onde?"] = "Where?", ["Procura com /who a zona e o nível dele"] = "Looks up their zone and level with /who",
    ["Ignorar"] = "Ignore", ["Não mostra mais pedidos deste jogador"] = "No longer shows this player's requests", ["Pergunta antes."] = "Asks first.",
    ["Ignorar mesmo?"] = "Really ignore?", ["Anotar"] = "Save", ["Guarda o pedido extra"] = "Saves the extra request", ["Enter também guarda."] = "Enter saves too.",
    ["Despesa"] = "Expense", ["Tira do caixa"] = "Takes it from the balance", ["O que você gastou com este cliente."] = "What you spent on this customer.",
    ["Receita"] = "Income", ["Soma no caixa"] = "Adds it to the balance", ["Ouro que não veio por uma troca."] = "Gold that did not come through a trade.",
    ["Criar pedido"] = "Create order", ["Abre um pedido para ele"] = "Opens an order for them", ["Contar como gorjeta"] = "Count as a tip",
    ["Soma no ouro da sessão e no histórico"] = "Adds it to the session gold and the history", ["Não"] = "No", ["Fecha sem fazer nada"] = "Closes without doing anything",
    ["Sussurrar para ele"] = "Whisper to them", ["Fechar este aviso"] = "Close this notice", ["O pedido continua na lista."] = "The request stays in the list.",
    ["Avisos anteriores"] = "Previous notices", ["Próximos avisos"] = "Next notices", ["O que ele pediu"] = "What they asked for",
    ["pedido extra"] = "extra request", ["despesa ou receita"] = "expense or income", ["entrou no seu grupo"] = "joined your group",
    ["deu ouro numa troca"] = "gave gold in a trade", ["quer"] = "wants", ["procura"] = "is looking for", ["Criar um pedido para ele?"] = "Create an order for them?",
    ["Recebeu %s: contar como gorjeta?"] = "You received %s: count it as a tip?", ["Despesa ou receita"] = "Expense or income",
    ["%d a %d de %d"] = "%d to %d of %d", ["Mandar convite"] = "Send invite text", ["mostra ou esconde os avisos de pedido"] = "shows or hides the request notices",
})
