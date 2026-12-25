-- Encantador - caixa: o que entrou e saiu, a sessao, ouro por hora e o
-- obrigado. Contrato em docs/arq/40-atendimento.md, secao 11.
--
-- Lancamento (NS.DB().ledger.log, do mais velho pro mais novo):
--   { id, t, char, kind, key, name, copper, casts, theirs, mine, order, src,
--     orig, net, unpriced,       valor original e itens sem preco depois do "liquido"
--     live }                     true = entrou nas contas da sessao e do pedido
-- "saldo" com folded = true e a soma do que saiu do registro pelo limite:
--   { copper = entradas, spent = despesas, days = { ["2026-12-25"] = saldo },
--     who = { [chave] = { name, copper, count, last } }, srcs = { [src] = true } }
--
-- src: "troca" ou "troca:<unico>" (vem da janela de troca), "manual", ou o id de
-- um dado importado ("e4e:12"). Src com ":" so entra uma vez.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Ledger = {}
NS.Ledger = Ledger

local type, pairs, ipairs, tostring, pcall = type, pairs, ipairs, tostring, pcall
local floor, max, min, sort = math.floor, math.max, math.min, table.sort

local MAX_LOG = 2000
local HOUR_WARMUP = 60          -- antes disso o ritmo nao diz nada
local HOUR_FLOOR = 15 * 60      -- uma gorjeta em 1 min nao vira 200 g/h
local OFFLINE = 30 * 60         -- fora mais que isso = sessao nova
local SAME_THANKS = 1           -- s: Thank logo depois de Add e a mesma gorjeta
local LATE_THANKS = 120         -- s: "contar como gorjeta" ainda agradece

NS.Defaults("msgPag", { thanks = true, emote = "THANK", route = "sussurro", debounce = 7 })
NS.Defaults("ledger", { log = {}, nextId = 1 })
NS.Defaults("sessao", {
    start = 0, gold = 0, spent = 0, hourStart = 0, hourGold = 0, served = {}, paying = {}, seen = 0,
    fromId = 1, hourFrom = 1,   -- primeiro id que conta na sessao / no ouro por hora
}, true)

local KINDS = { pagamento = true, extra = true, despesa = true, outro = true, saldo = true }

-------------------------------------------------------------------------------
-- Valores
-------------------------------------------------------------------------------
local function Int(v)
    if type(v) ~= "number" or NS.IsSecret(v) then return nil end
    if v ~= v or v >= 2 ^ 53 or v <= -2 ^ 53 then return nil end
    return floor(v)
end

local function Pos(v)
    v = Int(v)
    return v and v > 0 and v or nil
end

local function Str(v)
    if type(v) ~= "string" or NS.IsSecret(v) or v == "" then return nil end
    return v
end

local function Call(module, fn, ...)
    local m = NS[module]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
    return nil
end

local function Counts(v)
    local out = {}
    if type(v) == "table" and not NS.IsSecret(v) then
        for k, n in pairs(v) do
            if Pos(k) and Pos(n) then out[Pos(k)] = Pos(n) end
        end
    end
    return next(out) and out or nil
end

local function Flags(v)
    local out = {}
    if type(v) == "table" then
        for k, on in pairs(v) do if type(k) == "string" and on == true then out[k] = true end end
    end
    return out
end

local function Size(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function Key(name)
    name = Str(name)
    if not name then return nil end
    if NS.People and NS.People.Key then return Str(Call("People", "Key", name)) end
    return Str(strtrim((name:lower():gsub("%-.*$", ""):gsub("%s+", " "))))
end

-- UnitName so da o primeiro nome: dois personagens "Azr ..." nao podem dividir o caixa
local function Me()
    return Str(Call("People", "Me")) or Key(NS.Player()) or "?"
end

local function Book() return NS.DB().ledger end
local function Ses() return NS.Char().sessao end

local function DayKey(t)
    local d = date and date("%Y-%m-%d", t)
    return type(d) == "string" and d or tostring(floor(t / 86400))
end

local function IsTrade(src) return src == "troca" or src:find("^troca:") ~= nil end
local function IsUnique(src) return src ~= nil and src:find(":", 1, true) ~= nil end

-------------------------------------------------------------------------------
-- Registro
-------------------------------------------------------------------------------
local function Signed(e)
    if e.kind == "outro" then return 0 end
    if e.kind == "despesa" then return -e.copper end
    return e.copper - (e.spent or 0)        -- spent so existe no saldo do que saiu
end

-- O que a pessoa entregou de verdade, mesmo que o valor esteja liquido.
local function Gross(e) return e.orig or e.copper end

local function Find(id)
    local log = Book().log
    for i = #log, 1, -1 do if log[i].id == id then return log[i], i end end
end

local function NewId()
    local b = Book()
    local id = Pos(b.nextId) or 1
    b.nextId = id + 1
    return id
end

local function FixWho(v, now)
    local out = {}
    if type(v) == "table" then
        for k, w in pairs(v) do
            if type(k) == "string" and type(w) == "table" and Int(w.copper) then
                out[k] = { name = Str(w.name) or k, copper = Int(w.copper), count = Pos(w.count) or 1,
                    last = min(now, Pos(w.last) or now) }
            end
        end
    end
    return out
end

local function FixRow(e, now)
    if type(e) ~= "table" or not Str(e.kind) or not KINDS[e.kind] then return nil end
    local folded = e.kind == "saldo" and e.folded == true
    local copper = Int(e.copper)
    local net = e.net == true and Pos(e.orig) ~= nil
    if not copper or copper < 0 or (copper == 0 and not net and not folded) then return nil end
    local out = {
        id = Pos(e.id), t = min(now, Pos(e.t) or now), char = Str(e.char) or "?", kind = e.kind,
        key = Str(e.key), name = Str(e.name), copper = copper, casts = Counts(e.casts), theirs = Counts(e.theirs),
        mine = Counts(e.mine), order = Pos(e.order), src = Str(e.src), live = e.live == true or nil,
    }
    if net then out.net, out.orig, out.unpriced = true, Pos(e.orig), Pos(e.unpriced) end
    if folded then
        out.folded, out.spent = true, max(0, Int(e.spent) or 0)
        out.days = {}
        if type(e.days) == "table" then
            for k, n in pairs(e.days) do if type(k) == "string" and Int(n) then out.days[k] = Int(n) end end
        end
        out.who, out.srcs = FixWho(e.who, now), Flags(e.srcs)
    end
    return out
end

local function Repair()
    local now, b, s = NS.Now(), Book(), Ses()
    local keys, log, used, top = {}, {}, {}, 0
    for k, e in pairs(b.log) do
        if type(k) == "number" and type(e) == "table" then keys[#keys + 1] = k end
    end
    sort(keys)
    for _, k in ipairs(keys) do
        local e = FixRow(b.log[k], now)
        if e then
            if e.id and used[e.id] then e.id = nil end
            if e.id then
                used[e.id] = true
                top = max(top, e.id)
            end
            log[#log + 1] = e
        end
    end
    b.nextId = max(Pos(b.nextId) or 1, top + 1)
    for _, e in ipairs(log) do if not e.id then e.id = NewId() end end
    b.log = log

    for _, f in ipairs({ "start", "gold", "spent", "hourStart", "seen" }) do s[f] = max(0, Int(s[f]) or 0) end
    s.hourGold = Int(s.hourGold) or 0
    s.fromId, s.hourFrom = Pos(s.fromId) or 1, Pos(s.hourFrom) or 1
    s.start, s.hourStart, s.seen = min(s.start, now), min(s.hourStart, now), min(s.seen, now)
    s.served, s.paying = Flags(s.served), Flags(s.paying)
end

local function AddWho(who, key, name, copper, count, last)
    local w = who[key]
    if not w then
        w = { name = name or key, copper = 0, count = 0, last = 0 }
        who[key] = w
    end
    w.copper, w.count = w.copper + copper, w.count + count
    if last >= w.last then w.last, w.name = last, name or w.name end
end

-- Junta um lancamento velho no saldo do personagem dele, sem mudar nenhum
-- total: soma, dia, cliente e o src (importar de novo nao pode repetir).
local function Fold(log, i)
    local e = table.remove(log, i)
    local s
    for _, x in ipairs(log) do if x.folded and x.char == e.char then s = x break end end
    if not s then
        s = { id = NewId(), t = e.t, char = e.char, kind = "saldo", folded = true, copper = 0, spent = 0,
            days = {}, who = {}, srcs = {} }
        table.insert(log, 1, s)
    end
    s.t = max(s.t, e.t)
    if IsUnique(e.src) and not IsTrade(e.src) then s.srcs[e.src] = true end
    local value = Signed(e)
    if value == 0 then return end
    if value > 0 then s.copper = s.copper + value else s.spent = s.spent - value end
    if e.kind ~= "saldo" then
        local day = DayKey(e.t)
        s.days[day] = (s.days[day] or 0) + value
    end
    if e.key and value > 0 then AddWho(s.who, e.key, e.name, value, 1, e.t) end
end

local function Trim()
    local log = Book().log
    while #log > MAX_LOG do
        local at
        for i, e in ipairs(log) do if not e.folded then at = i break end end
        if not at then return end
        Fold(log, at)
    end
end

-------------------------------------------------------------------------------
-- Efeitos de um lancamento: sessao, ouro por hora e o pedido do cliente
-------------------------------------------------------------------------------
local function InSession(e, from) return e.live and e.kind ~= "saldo" and e.char == Me() and e.id >= from end

local function StartHour(s)
    if s.hourStart == 0 then s.hourStart = NS.Now() end
end

-- sign = 1 poe, -1 tira (desfaz exatamente o que o 1 fez)
local function Count(e, sign)
    local s = Ses()
    if InSession(e, s.fromId) then
        if e.kind == "despesa" then
            s.spent = max(0, s.spent + sign * e.copper)
        elseif e.kind ~= "outro" then
            s.gold = max(0, s.gold + sign * e.copper)
        end
    end
    if InSession(e, s.hourFrom) then
        s.hourGold = s.hourGold + sign * Signed(e)
        if e.kind == "pagamento" and e.key then
            if sign > 0 then
                s.paying[e.key] = true
                StartHour(s)
            else
                local still = false
                for _, x in ipairs(Book().log) do
                    if x ~= e and x.kind == "pagamento" and x.key == e.key and InSession(x, s.hourFrom) then still = true end
                end
                if not still then s.paying[e.key] = nil end
            end
        elseif e.kind == "pagamento" and sign > 0 then
            StartHour(s)
        end
    end
end

local function OrderOf(e)
    if not e.live or not e.order then return nil end
    return Call("Orders", "_ByNumber", e.order, e.key)
end

local function Drop(list, id)
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
end

local function OnOrder(e, sign)
    local o = OrderOf(e)
    if not o then return end
    if e.kind == "despesa" then
        o.spent = max(0, (Int(o.spent) or 0) + sign * e.copper)
    elseif e.kind == "pagamento" or e.kind == "extra" then
        o.paid = max(0, (Int(o.paid) or 0) + sign * Gross(e))
        if type(o.pays) == "table" then
            Drop(o.pays, e.id)
            if sign > 0 then o.pays[#o.pays + 1] = e.id end
        end
        if sign < 0 then Drop(o.owe, e.id) end
    end
end

local function TellOrder(e)
    local o = OrderOf(e)
    if o then NS.Emit("PEDIDOS", o.key) end
end

local function Changed(id) NS.Emit("PAGAMENTO", id) end

-------------------------------------------------------------------------------
-- Obrigado
-------------------------------------------------------------------------------
local pending = {}          -- [chave] = { name, ids = {}, extra = cobre, token }
local lastAdd = nil         -- o ultimo Add, pra um Thank em seguida nao somar de novo

local function Working()
    return Call("Chat", "Working") == true
end

local function Emote(name)
    local token = Str(NS.DB().msgPag.emote)
    if not token then return end
    local fn = (C_ChatInfo and C_ChatInfo.PerformEmote) or DoEmote
    if fn then pcall(fn, token, name) end
end

local function OpenOrder(key) return key and Call("Orders", "Get", key) or nil end

-- Manda o que esta devendo. Sem poder mandar agora (atendimento desligado),
-- a divida fica no pedido pro fechamento.
local function Flush(key)
    local p, o = pending[key], OpenOrder(key)
    pending[key] = nil
    local ids, seen, sum = {}, {}, p and p.extra or 0
    for _, list in ipairs({ p and p.ids or {}, o and type(o.owe) == "table" and o.owe or {} }) do
        for _, id in ipairs(list) do
            local e = not seen[id] and Find(id)
            seen[id] = true
            if e and e.kind == "pagamento" then
                ids[#ids + 1] = id
                sum = sum + Gross(e)
            end
        end
    end
    if sum <= 0 then return false end
    local opt = NS.DB().msgPag
    if not opt.thanks or not Working() then return false end
    local name = (o and o.name) or (p and p.name) or key
    local route = opt.route == "grupo" and Call("Group", "Has", name) == true and "grupo" or "sussurro"
    -- em cobre: o Msg escreve do jeito escolhido em msg.shortMoney
    local sent = Call("Msg", "Send", "thanks", { name = name },
        { name = Str(Call("People", "Display", name)) or name, money = sum }, { auto = true, route = route })
    if sent ~= true then return false end
    if o then
        o.owe, o.thanked = {}, true
        NS.Emit("PEDIDOS", o.key)
    end
    return true
end

local function Schedule(key, name, id, extra)
    local p = pending[key] or { ids = {}, extra = 0 }
    pending[key] = p
    p.name = name or p.name
    if id then p.ids[#p.ids + 1] = id end
    p.extra = p.extra + (extra or 0)
    local token = {}
    p.token = token
    local wait = max(0, min(300, Int(NS.DB().msgPag.debounce) or 0))
    if wait == 0 then return Flush(key) end
    -- cada gorjeta recomeca a espera: a mensagem sai com a soma
    NS.After(wait, function()
        if pending[key] == p and p.token == token then Flush(key) end
    end)
end

local function ThankFor(e)
    local o = OpenOrder(e.key)
    if o and o.n == e.order then
        o.thanked = false
        if type(o.owe) ~= "table" then o.owe = {} end
        o.owe[#o.owe + 1] = e.id
    end
    local name = o and o.name or e.name or e.key
    Emote(name)
    Schedule(e.key, name, e.id)
end

-- Com valor: agradece este valor (o Add de um pagamento ja faz isso sozinho; a
-- mesma gorjeta em seguida nao soma duas vezes). Sem valor: agora, se ainda
-- deve um obrigado (saiu do grupo, pedido fechado).
function Ledger.Thank(key, copper)
    key = Str(key)
    if not key then return false end
    local o = OpenOrder(key)
    key = o and o.key or Key(key) or key
    if copper == nil then return Flush(key) end
    copper = Pos(copper)
    if not copper then return false end
    if lastAdd and lastAdd.key == key and lastAdd.copper == copper and NS.Clock() - lastAdd.at <= SAME_THANKS then
        lastAdd = nil
        return false
    end
    local name = o and o.name or key
    Emote(name)
    Schedule(key, name, nil, copper)
    return true
end

-------------------------------------------------------------------------------
-- Lancar
-------------------------------------------------------------------------------
local function HasMats(items)
    if not items then return false end
    local known
    for id in pairs(items) do
        if Call("Mats", "Is", id) == true then return true end
        known = known or Call("Prof", "Reagents") or {}
        if known[id] then return true end
    end
    return false
end

-- O mesmo src unico ja foi lancado? (a mensagem de troca concluida pode chegar
-- depois de a janela fechar, e importar pode rodar de novo)
local function Already(src, isExpense)
    if not IsUnique(src) then return nil end
    local log = Book().log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.src == src and (e.kind == "despesa") == isExpense then return e end
        if e.folded and e.srcs[src] then return e end
    end
    return nil
end

-- Lista por hora: o importado entra no lugar certo, nao no fim.
local function Insert(e)
    local log = Book().log
    local at = #log + 1
    while at > 1 and log[at - 1].t > e.t and not log[at - 1].folded do at = at - 1 end
    table.insert(log, at, e)
end

local function AskCount(e)
    local who = e.name or NS.T("desconhecido")
    local popup = NS.UI and NS.UI.Popup
    if type(popup) == "table" and popup.Push then
        NS.Safe(popup.Push, "contar", { id = e.id, key = e.key, name = who, copper = e.copper })
    else
        NS.Print("Recebeu %s de %s: contar como gorjeta? (Histórico > Pagamentos)", NS.Money(e.copper), who)
    end
end

-- -> id, ou nil e o motivo. Dinheiro de troca passa pela regra do que e
-- pagamento; o que eu dou a quem nao e cliente nao entra.
function Ledger.Add(p)
    if type(p) ~= "table" then return nil, "valor" end
    local copper = Pos(p.copper)
    if not copper then return nil, "valor" end
    local kind = p.kind == nil and "pagamento" or Str(p.kind)
    if not kind or not KINDS[kind] then return nil, "tipo" end
    local src = Str(p.src)
    local trade = src ~= nil and IsTrade(src)
    local imported = src ~= nil and not trade and IsUnique(src) and not src:find("^manual:")
    local twin = Already(src, kind == "despesa")
    if twin then return twin.id, "repetido" end

    local now = NS.Now()
    local name = Str(p.name)
    -- parceiro de troca sem nome lido vem sem chave ("desconhecido"): fica sem dono
    local key = Str(p.key) or (not trade and Key(name)) or nil
    local o = not imported and key and (OpenOrder(key) or (name and Call("Orders", "Find", name))) or nil
    if o then key, name = o.key, name or o.name end
    local active = o ~= nil and o.state == "ativo"
    local casts, theirs = Counts(p.casts), Counts(p.theirs)
    if kind == "despesa" and trade and not active then return nil, "ignorado" end
    if kind == "pagamento" and not imported and (trade or src == nil) then
        if not (active or casts or HasMats(theirs)) then kind = "outro" end
    end

    local e = {
        id = NewId(), t = min(now, Pos(p.t) or now), char = Str(p.char) or Me(), kind = kind,
        key = key, name = name or key, copper = copper, casts = casts, theirs = theirs, mine = Counts(p.mine),
        order = Pos(p.order) or (o and o.n) or nil, src = src, live = not imported or nil,
    }
    Insert(e)
    if e.live then
        if casts and key then Ses().served[key] = true end
        if casts then StartHour(Ses()) end
        Count(e, 1)
        OnOrder(e, 1)
        if o and kind == "despesa" then
            Call("Orders", "Note", key, { k = "despesa", copper = copper, id = e.id })
        elseif o and kind ~= "saldo" then
            Call("Orders", "Note", key, { k = "ouro", copper = copper, id = e.id })
        end
        lastAdd = { key = key, copper = copper, at = NS.Clock() }
    end
    Trim()
    Changed(e.id)
    if e.live then
        if kind == "outro" then AskCount(e) end
        if kind == "pagamento" and key then ThankFor(e) end
    end
    return e.id
end

-- Lancamento que da pra mexer (o saldo somado nao).
local function Editable(id)
    local e, i = Find(id)
    if not e then return nil, nil, "não achei" end
    if e.folded then return nil, nil, "saldo" end
    return e, i
end

local function ClearNet(e) e.net, e.orig, e.unpriced = nil, nil, nil end

-- O valor digitado passa a ser o final.
function Ledger.Edit(id, copper)
    copper = Pos(copper)
    if not copper then return false, "valor" end
    local e, _, why = Editable(id)
    if not e then return false, why end
    Count(e, -1)
    OnOrder(e, -1)
    ClearNet(e)
    e.copper = copper
    Count(e, 1)
    OnOrder(e, 1)
    TellOrder(e)
    Changed(id)
    return true
end

function Ledger.Remove(id)
    local e, i = Find(id)
    if not e then return false, "não achei" end
    Count(e, -1)
    OnOrder(e, -1)
    table.remove(Book().log, i)
    TellOrder(e)
    Changed(id)
    return true
end

local function CostOf(e)
    if not e.mine then return nil, 0 end
    local list = {}
    for item, n in pairs(e.mine) do list[#list + 1] = { id = item, count = n } end
    sort(list, function(a, b) return a.id < b.id end)
    local cost, unpriced = Call("Prices", "Cost", list)
    return Pos(cost) or nil, Int(unpriced) or 0
end

-- Desconta o material meu, no preco de agora. O pedido continua mostrando o
-- que a pessoa pagou.
function Ledger.Net(id)
    local e, _, why = Editable(id)
    if not e then return false, why end
    if e.net then return false, "já está líquido" end
    if e.kind ~= "pagamento" and e.kind ~= "extra" then return false, "tipo" end
    if not e.mine then return false, "sem material meu" end
    local cost, unpriced = CostOf(e)
    if not cost then return false, "sem preço" end
    Count(e, -1)
    e.orig, e.net, e.unpriced = e.copper, true, unpriced > 0 and unpriced or nil
    e.copper = max(0, e.copper - cost)
    Count(e, 1)
    Changed(id)
    return true
end

function Ledger.UndoNet(id)
    local e, _, why = Editable(id)
    if not e then return false, why end
    if not e.net then return false, "não está líquido" end
    Count(e, -1)
    e.copper = e.orig
    ClearNet(e)
    Count(e, 1)
    Changed(id)
    return true
end

function Ledger.SetKind(id, kind)
    local e, _, why = Editable(id)
    if not e then return false, why end
    if not Str(kind) or not KINDS[kind] or kind == "saldo" or e.kind == "saldo" then return false, "tipo" end
    if e.kind == kind then return true end
    Count(e, -1)
    OnOrder(e, -1)
    if e.net then
        e.copper = e.orig
        ClearNet(e)
    end
    e.kind = kind
    if e.live and not e.order then
        local o = OpenOrder(e.key)
        e.order = o and o.n or nil
    end
    Count(e, 1)
    OnOrder(e, 1)
    TellOrder(e)
    Changed(id)
    if kind == "pagamento" and e.live and e.key and NS.Now() - e.t <= LATE_THANKS then ThankFor(e) end
    return true
end

-------------------------------------------------------------------------------
-- Ler
-------------------------------------------------------------------------------
local function Match(e, f, since, text)
    if e.t < since then return false end
    if f.kind and e.kind ~= f.kind then return false end
    if f.key and e.key ~= f.key then return false end
    if f.char and e.char ~= f.char then return false end
    if f.order and e.order ~= f.order then return false end
    if text and not (e.name and e.name:lower():find(text, 1, true)) and not (e.key and e.key:find(text, 1, true)) then
        return false
    end
    return true
end

-- Mais novo primeiro, a partir da linha "from" (1), no maximo "count".
-- filter: nil, texto, ou { text, kind, key, char, order, range }.
-- Cada linha e uma copia, com: signed (valor com sinal), cost e costUnpriced
-- (material meu, quando ha). -> linhas, total de linhas, soma
function Ledger.List(filter, from, count)
    if type(filter) == "string" then filter = { text = filter } end
    if type(filter) ~= "table" then filter = {} end
    from, count = Pos(from) or 1, Int(count) or MAX_LOG * 2
    local since = Call("Orders", "_Since", filter.range) or 0
    local text = Str(filter.text)
    if text and NS.Vocab and NS.Vocab.Lower then text = Str(Call("Vocab", "Lower", text)) or text end
    text = text and text:lower()
    local rows, total, sum = {}, 0, 0
    local log = Book().log
    for i = #log, 1, -1 do
        local e = log[i]
        if Match(e, filter, since, text) then
            total, sum = total + 1, sum + Signed(e)
            if total >= from and #rows < count then
                local row = {}
                for k, v in pairs(e) do row[k] = v end
                row.signed = Signed(e)
                if e.mine then row.cost, row.costUnpriced = CostOf(e) end
                rows[#rows + 1] = row
            end
        end
    end
    return rows, total, sum
end

-- Quanto cada cliente deixou desde "since" (0 = sempre, com o que ja saiu do
-- registro): { [chave] = { name, copper, count, last } }.
function Ledger._Customers(since)
    local who = {}
    for _, e in ipairs(Book().log) do
        if e.folded then
            if since <= 0 then
                for key, w in pairs(e.who) do AddWho(who, key, w.name, w.copper, w.count, w.last) end
            end
        elseif e.key and e.t >= since and Signed(e) > 0 then
            AddWho(who, e.key, e.name, Signed(e), 1, e.t)
        end
    end
    return who
end

function Ledger.Top(n)
    local out = {}
    for key, w in pairs(Ledger._Customers(0)) do
        out[#out + 1] = { key = key, name = w.name, copper = w.copper, count = w.count, last = w.last }
    end
    sort(out, function(a, b)
        if a.copper ~= b.copper then return a.copper > b.copper end
        return a.key < b.key
    end)
    n = Int(n) or #out
    while #out > n do out[#out] = nil end
    return out
end

-- { ["2026-12-25"] = ganho do dia (despesa desconta) }, todos os personagens.
-- Saldo importado nao tem dia: fica de fora.
function Ledger._Days()
    local days = {}
    for _, e in ipairs(Book().log) do
        if e.folded then
            for day, v in pairs(e.days) do days[day] = (days[day] or 0) + v end
        elseif e.kind ~= "saldo" then
            local day = DayKey(e.t)
            days[day] = (days[day] or 0) + Signed(e)
        end
    end
    return days
end

-- "sessao" e "personagem": este personagem. "hoje" e "conta": todos.
function Ledger.Total(scope)
    if scope == "sessao" then
        local s = Ses()
        return s.gold - s.spent
    end
    if scope == "hoje" then return Ledger._Days()[DayKey(NS.Now())] or 0 end
    local me = scope == "personagem" and Me() or nil
    local sum = 0
    for _, e in ipairs(Book().log) do
        if not me or e.char == me then sum = sum + Signed(e) end
    end
    return sum
end

-------------------------------------------------------------------------------
-- Sessao e ouro por hora
-------------------------------------------------------------------------------
-- -> cobre por hora ou nil, { elapsed, last, lastAt, tips, paying, served, state }
-- state: "parado" (nada ainda), "calculando" (menos de 1 min), "ok".
function Ledger.PerHour()
    local s, now = Ses(), NS.Now()
    local info = { elapsed = 0, tips = 0, paying = Size(s.paying), served = Size(s.served), state = "parado" }
    local log = Book().log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.kind == "pagamento" and InSession(e, s.hourFrom) then
            info.tips = info.tips + 1
            if not info.last then info.last, info.lastAt = Gross(e), e.t end
        end
    end
    if s.hourStart == 0 then return nil, info end
    info.elapsed = max(0, now - s.hourStart)
    if info.elapsed < HOUR_WARMUP then
        info.state = "calculando"
        return nil, info
    end
    info.state = "ok"
    return floor(s.hourGold * 3600 / max(info.elapsed, HOUR_FLOOR)), info
end

local function NewHour(s)
    s.hourStart, s.hourGold, s.served, s.paying = 0, 0, {}, {}
    s.hourFrom = Pos(Book().nextId) or 1
end

local function NewSession()
    local s = Ses()
    s.start, s.gold, s.spent, s.seen = NS.Now(), 0, 0, NS.Now()
    s.fromId = Pos(Book().nextId) or 1
    NewHour(s)
end

function Ledger.ResetHour()
    NewHour(Ses())
    Changed(nil)
end

function Ledger.ResetSession()
    NewSession()
    Changed(nil)
end

-- Apaga tudo, de todos os personagens. Quem pergunta antes e quem chama.
function Ledger.Wipe()
    Book().log = {}
    pending, lastAdd = {}, nil
    NewSession()
    Changed(nil)
end

-- Encantei o item de um cliente (mesmo sem ele pagar).
function Ledger.Served(key)
    local s = Ses()
    local o = OpenOrder(Str(key))
    key = o and o.key or Key(key)
    if key and s.served[key] and s.hourStart > 0 then return end
    if key then s.served[key] = true end
    StartHour(s)
    Changed(nil)
end

-------------------------------------------------------------------------------
-- Ligacao
-------------------------------------------------------------------------------
NS.OnLoad(function()
    Repair()
    Trim()
end)

local function Alive() Ses().seen = NS.Now() end

NS.OnLogin(function()
    if Ses().start == 0 then NewSession() end
    NS.Ticker(60, Alive)
end)

-- So no login de verdade: /reload e portal nao comecam sessao nova.
NS.On("PLAYER_ENTERING_WORLD", function(_, isLogin)
    local s = Ses()
    if NS.Plain(isLogin) == true and s.seen > 0 and NS.Now() - s.seen > OFFLINE then
        NewSession()
        Changed(nil)
    end
    s.seen = NS.Now()
end)
NS.On("PLAYER_LOGOUT", Alive)

NS.Slash("ouro", function(arg)
    arg = strtrim(tostring(arg or "")):lower()
    if arg == "zerar" then
        Ledger.ResetSession()
        NS.Print("Sessão de ouro zerada.")
    elseif arg == "apagar" then
        NS.Confirm(NS.T("Apagar todo o registro de pagamentos? Não tem volta."), function()
            Ledger.Wipe()
            NS.Print("Registro de pagamentos apagado.")
        end)
    elseif arg == "hora" and NS.UI and type(NS.UI.GoldHour) == "table" and NS.UI.GoldHour.Toggle then
        NS.Safe(NS.UI.GoldHour.Toggle)
    else
        local rate, info = Ledger.PerHour()
        NS.Print("Sessão %s, hoje %s, personagem %s, conta %s", NS.Money(Ledger.Total("sessao")),
            NS.Money(Ledger.Total("hoje")), NS.Money(Ledger.Total("personagem")), NS.Money(Ledger.Total("conta")))
        if rate then
            NS.Print("Por hora: %s (gorjeta de %d em %d clientes)", NS.Money(rate), info.paying, info.served)
        end
        for _, row in ipairs((Ledger.List(nil, 1, 10))) do
            NS.Write(string.format("  %s  %s", row.name or "-", NS.Money(row.signed ~= 0 and row.signed or row.copper)))
        end
    end
end, "ouro recebido (zerar, hora, apagar)")

NS.Locale.Add({
    ["desconhecido"] = "unknown",
    ["Recebeu %s de %s: contar como gorjeta? (Histórico > Pagamentos)"] =
        "Received %s from %s: count it as a tip? (History > Payments)",
    ["Sessão de ouro zerada."] = "Gold session reset.",
    ["Apagar todo o registro de pagamentos? Não tem volta."] = "Erase the whole payment log? This cannot be undone.",
    ["Registro de pagamentos apagado."] = "Payment log erased.",
    ["Sessão %s, hoje %s, personagem %s, conta %s"] = "Session %s, today %s, character %s, account %s",
    ["Por hora: %s (gorjeta de %d em %d clientes)"] = "Per hour: %s (tips from %d of %d customers)",
    ["ouro recebido (zerar, hora, apagar)"] = "gold received (zerar, hora, apagar)",
})
