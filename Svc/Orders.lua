-- Encantador - clientes e pedidos: um registro por cliente, do pedido no chat
-- ate o historico. Contrato em docs/arq/40-atendimento.md, secao 5.
--
-- O registro vive em NS.Char().pedidos.open[chave]; fechado, vai pra
-- NS.DB().historico.orders. Tudo que e salvo passa por FixOrder ao carregar:
-- um campo estragado volta ao padrao, o resto do pedido fica.
--
-- Linhas de order.log ({ t, k = tipo, ... }):
--   pedido   { text, source }          convite { by }        entrou / saiu {}
--   material { items = { [id] = n } }  (n negativo: saiu do que ele deu, ex.: conversao)
--   saida    { items = { [id] = n } }  o que eu entreguei na troca
--   ouro     { copper, id }            despesa { copper, id }   (id do pagamento)
--   encanto  { id, n, mine = { [id] = n }, hand }   mine = material meu
--   meuitem  { id }    extra { text }    nota { text }    fim { why, n, total }

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Orders = {}
NS.Orders = Orders

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, max, min, sort = math.floor, math.max, math.min, table.sort

local MAX_REQUESTS = 100
local MAX_HISTORY = 2000
local MAX_LOG = 200
local MAX_WANT = 99
local MAX_CUSTOM = 30
local MAX_TEXT = 200
local EXPIRE_EVERY = 30
local QUIET = 10            -- segundos depois de entrar em que o grupo ainda esta carregando

NS.Defaults("svc", {
    autoFill = false, autoAsked = false, jobFromTrade = true, lifetime = 10, dedupe = 60,
    keepHours = 12, useTarget = true, tradeTop = true, sort = "novos",
})
NS.Defaults("historico", { orders = {}, n = 0 })
NS.Defaults("pedidos", { open = {}, selected = "", last = 0 }, true)

local SOURCES = { chat = true, sussurro = true, grupo = true, troca = true, manual = true, mago = true,
    relay = true, pergunta = true, menu = true }
local KINDS = { pedido = true, convite = true, entrou = true, saiu = true, material = true, saida = true,
    ouro = true, encanto = true, meuitem = true, extra = true, despesa = true, nota = true, fim = true }
local TRADE_KIND = { material = true, saida = true, ouro = true, encanto = true }
-- nome das pecas pro cliente (sempre em ingles)
local SLOT_EN = { chest = "chest", cloak = "cloak", bracer = "bracer", gloves = "gloves", boots = "boots",
    shield = "shield", weapon = "weapon", ["2h"] = "two-handed weapon", neck = "neck", offhand = "off-hand",
    ring = "ring", shoulder = "shoulder", legs = "legs", head = "head" }
local SLOT_ORDER = { "chest", "cloak", "bracer", "gloves", "boots", "shield", "weapon", "2h", "neck",
    "offhand", "ring", "shoulder", "legs", "head" }

local hovered = nil         -- cartao embaixo do mouse: nao some
local quietUntil = 0

-------------------------------------------------------------------------------
-- Valores
-------------------------------------------------------------------------------
-- Inteiro de verdade, ou nil (texto, secreto, NaN e infinito caem fora).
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

-- Chama NS.Modulo.Funcao se existir; erro do outro modulo nao para este.
local function Call(module, fn, ...)
    local m = NS[module]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
    return nil
end

-- Tabelas (ou valores) de uma lista salva, mesmo com buraco ou chave errada, na ordem.
local function Rows(t, kind)
    local keys, out = {}, {}
    if type(t) ~= "table" or NS.IsSecret(t) then return out end
    kind = kind or "table"
    for k, v in pairs(t) do
        if type(k) == "number" and type(v) == kind then keys[#keys + 1] = k end
    end
    sort(keys)
    for i, k in ipairs(keys) do out[i] = t[k] end
    return out
end

-- Lista de ids, sem repetir.
local function IdList(v)
    local out, seen = {}, {}
    for _, x in ipairs(Rows(v, "number")) do
        local id = Pos(x)
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    return out
end

-- { [chave] = true }. Numeros viram id, textos ficam.
local function Set(v)
    local out = {}
    if type(v) ~= "table" or NS.IsSecret(v) then return out end
    for k, on in pairs(v) do
        if on == true then
            if type(k) == "string" then out[k] = true elseif Pos(k) then out[Pos(k)] = true end
        end
    end
    return out
end

-- { [itemID] = n } ou { { id, count }, ... } -> { [itemID] = n }.
-- signed: aceita n negativo (conversao de essencia).
local function ItemMap(v, signed)
    local out = {}
    if type(v) ~= "table" or NS.IsSecret(v) then return out end
    for k, x in pairs(v) do
        local id, n
        if type(x) == "table" and not NS.IsSecret(x) then
            id, n = Pos(x.id) or Pos(x[1]), Int(x.count) or Int(x[2])
        else
            id, n = Pos(k), Int(x)
        end
        if id and n and (n > 0 or (signed and n < 0)) then out[id] = (out[id] or 0) + n end
    end
    return out
end

local function Lower(s)
    local v = NS.Vocab
    if type(v) == "table" and type(v.Lower) == "function" then
        local ok, out = pcall(v.Lower, s)
        if ok and type(out) == "string" then return out end
    end
    return s:lower()
end

local function Key(name)
    name = Str(name)
    if not name then return nil end
    if NS.People and NS.People.Key then return Str(Call("People", "Key", name)) end
    -- sem o modulo de nomes: mesma regra, simples
    return Str(strtrim((Lower(name):gsub("%-.*$", ""):gsub("%s+", " "))))
end

local function Same(a, b)
    if NS.People and NS.People.Same then return Call("People", "Same", a, b) == true end
    a, b = Key(a), Key(b)
    if not a or not b then return false end
    return a == b or a == b:match("^(%S+) ") or b == a:match("^(%S+) ")
end

local function MyKey()
    return Str(Call("People", "Me")) or Key(NS.Player()) or "?"
end

-- O jogo escreve cor, link e icone dentro do texto: aqui sai so o que se le.
local function Strip(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
        :gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

local function Normal(text)
    return strtrim((Lower(Strip(text)):gsub("[%p%s%c]+", " ")))
end

-------------------------------------------------------------------------------
-- Banco
-------------------------------------------------------------------------------
local function Saved() return NS.Char().pedidos end
local function Open() return Saved().open end
local function Hist() return NS.DB().historico end
local function Svc() return NS.DB().svc end

local function Limit(key, low, high)
    return max(low, min(high, Int(Svc()[key]) or low))
end

local function NextNumber()
    local h, c = Hist(), Saved()
    local n = max(Int(h.n) or 0, Int(c.last) or 0) + 1
    h.n, c.last = n, n
    return n
end

-- Hora salva: nunca no futuro.
local function FixTime(v, now)
    v = Pos(v)
    if not v then return nil end
    return v > now and now or v
end

local ENTRY_TYPE = { text = "string", why = "string", source = "string", what = "string", by = "string",
    id = "number", n = "number", total = "number", copper = "number", items = "table", mine = "table" }

local function FixEntry(e, now)
    if type(e) ~= "table" or NS.IsSecret(e) then return nil end
    local out = {}
    for k, v in pairs(e) do
        local want = ENTRY_TYPE[k]
        if type(k) == "string" and not NS.IsSecret(v) and (not want or want == type(v)) then
            if type(v) == "string" or type(v) == "boolean" then out[k] = v
            elseif type(v) == "number" then out[k] = Int(v)
            elseif type(v) == "table" then out[k] = ItemMap(v, true) end
        end
    end
    out.t = FixTime(out.t, now) or now
    if not KINDS[out.k] then out.k = "nota" end
    return out
end

local function FixItems(o)
    local items, seq, seen = {}, {}, {}
    if type(o.items) == "table" then
        for k, line in pairs(o.items) do
            local id = Pos(k)
            local want = id and type(line) == "table" and Pos(line.want)
            if want then
                want = min(MAX_WANT, want)
                items[id] = { want = want, done = max(0, min(want, Int(line.done) or 0)), auto = line.auto == true }
            end
        end
    end
    for _, id in ipairs(IdList(o.seq)) do
        if items[id] then seq[#seq + 1], seen[id] = id, true end
    end
    local rest = {}
    for id in pairs(items) do if not seen[id] then rest[#rest + 1] = id end end
    sort(rest)
    for _, id in ipairs(rest) do seq[#seq + 1] = id end
    o.items, o.seq = items, seq
end

-- Partes iguais no pedido aberto e no fechado.
local function FixCommon(o, now)
    FixItems(o)
    local custom = {}
    for _, c in ipairs(Rows(o.custom)) do
        if Str(c.text) and #custom < MAX_CUSTOM then
            custom[#custom + 1] = { text = c.text, t = FixTime(c.t, now) or now, done = c.done == true }
        end
    end
    o.custom = custom
    o.got, o.used, o.out = ItemMap(o.got), ItemMap(o.used), ItemMap(o.out)
    o.paid, o.spent = max(0, Int(o.paid) or 0), max(0, Int(o.spent) or 0)
    local log, rows = {}, Rows(o.log)
    for i = max(1, #rows - MAX_LOG + 1), #rows do log[#log + 1] = FixEntry(rows[i], now) end
    o.log = log
end

local BOOLS = { "seen", "manual", "joined", "messaged", "welcomed", "thanked", "warned", "levelOk",
    "checkFailed", "folded", "edited" }
local TIMES = { "invitedAt", "checkedAt", "tradeAt", "touchedAt", "startedAt" }
local TEXTS = { "town", "zone", "dest" }

-- Devolve o registro pronto pra usar. Campo de outro modulo que nao conheco fica.
local function FixOrder(key, o, now)
    o.key = key
    o.name = Str(o.name) or key
    o.n = Pos(o.n) or NextNumber()
    o.state = o.state == "ativo" and "ativo" or "pedido"
    o.source = Str(o.source) and SOURCES[o.source] and o.source or "manual"
    o.text = Str(o.text) or ""
    o.display = Str(o.display) or Strip(o.text)
    if type(o.channel) ~= "string" and type(o.channel) ~= "number" then o.channel = nil end
    o.at = FixTime(o.at, now) or now
    for _, f in ipairs(BOOLS) do o[f] = o[f] == true end
    for _, f in ipairs(TIMES) do o[f] = FixTime(o[f], now) end
    for _, f in ipairs(TEXTS) do o[f] = Str(o[f]) end
    o.level, o.specific = Pos(o.level), Pos(o.specific)
    o.notice = Str(o.notice) or ""
    if o.invitedBy ~= "addon" and o.invitedBy ~= "manual" then o.invitedBy = nil end
    if o.service ~= "portal" and o.service ~= "comida" then o.service = nil end
    if type(o.dishes) ~= "table" then o.dishes = {} end
    o.ids, o.maybe, o.asked, o.unlearned = IdList(o.ids), IdList(o.maybe), IdList(o.asked), IdList(o.unlearned)
    o.pays, o.owe = IdList(o.pays), IdList(o.owe)       -- owe = pagamentos ainda sem obrigado (Ledger)
    o.sure, o.slots, o.openSlots = Set(o.sure), Set(o.slots), Set(o.openSlots)
    FixCommon(o, now)
    return o
end

local function FixClosed(h, now)
    h.key = Str(h.key) or Key(h.name)
    if not h.key then return nil end
    h.name = Str(h.name) or h.key
    h.char = Str(h.char) or "?"
    h.closed = FixTime(h.closed, now) or now
    h.at = min(FixTime(h.at, now) or h.closed, h.closed)
    h.why = Str(h.why) or ""
    h.n = Pos(h.n)
    FixCommon(h, now)
    return h
end

local function Repair()
    local now = NS.Now()
    local h, saved = Hist(), Saved()
    h.n, saved.last = max(0, Int(h.n) or 0), max(0, Int(saved.last) or 0)

    -- o maior numero ja usado, esteja onde estiver: um pedido novo nunca pode
    -- herdar os pagamentos de outro
    local top = max(h.n, saved.last)
    local closed = {}
    for _, row in ipairs(Rows(h.orders)) do
        local good = FixClosed(row, now)
        if good then
            closed[#closed + 1] = good
            top = max(top, good.n or 0)
        end
    end
    while #closed > MAX_HISTORY do table.remove(closed, 1) end
    for _, o in pairs(saved.open) do
        if type(o) == "table" then top = max(top, Pos(o.n) or 0) end
    end
    local ledger = NS.DB().ledger
    for _, e in ipairs(Rows(type(ledger) == "table" and ledger.log or nil)) do top = max(top, Pos(e.order) or 0) end
    h.n = top

    local used = {}
    for _, row in ipairs(closed) do
        if not row.n or used[row.n] then row.n = NextNumber() end
        used[row.n] = true
    end
    h.orders = closed

    local open = {}
    for key, o in pairs(saved.open) do
        if Str(key) and type(o) == "table" then
            if Pos(o.n) and used[Pos(o.n)] then o.n = nil end
            open[key] = FixOrder(key, o, now)
            used[o.n] = true
        end
    end
    saved.open = open
    if not open[saved.selected] then saved.selected = "" end
end

-------------------------------------------------------------------------------
-- Achar
-------------------------------------------------------------------------------
local function ByKey(key)
    key = Str(key)
    if not key then return nil end
    local open = Open()
    if open[key] then return open[key] end
    local k = Key(key)
    if not k then return nil end
    if open[k] then return open[k] end
    -- registro criado so com o primeiro nome que depois ganhou o nome inteiro
    for _, o in pairs(open) do
        if Key(o.name) == k then return o end
    end
    return nil
end

function Orders.Get(key) return ByKey(key) end

-- Quem so tem o primeiro nome igual pode ser outra pessoa: nunca liga sozinho.
function Orders.Find(name) return ByKey(name) end

-- Palpite pra quem vai PERGUNTAR ao jogador: o unico pedido com este primeiro nome.
function Orders.Maybe(name)
    local o = ByKey(name)
    if o or not Str(name) then return o end
    local hit
    for _, x in pairs(Open()) do
        if Same(name, x.name) then
            if hit then return nil end      -- dois possiveis: nao adivinha
            hit = x
        end
    end
    return hit
end

local function Matches(o, filter)
    if filter == nil then return true end
    if type(filter) == "string" then return o.state == filter end
    if type(filter) ~= "table" then return true end
    if filter.state and o.state ~= filter.state then return false end
    if filter.source and o.source ~= filter.source then return false end
    if filter.unseen and (o.seen or o.state ~= "pedido") then return false end
    if filter.joined ~= nil and o.joined ~= filter.joined then return false end
    if Str(filter.text) then
        local t = Lower(filter.text)
        if not Lower(o.name):find(t, 1, true) and not Lower(o.display):find(t, 1, true) then return false end
    end
    return true
end

local function TradePartner()
    local s = Call("Trade", "State")
    if type(s) ~= "table" or not s.open or not Str(s.key) then return nil end
    local o = ByKey(s.key)
    return o and o.key
end

-- filter: nil, "pedido", "ativo" ou { state, source, unseen, joined, text }.
function Orders.List(filter)
    local out = {}
    for _, o in pairs(Open()) do
        if Matches(o, filter) then out[#out + 1] = o end
    end
    local svc = Svc()
    local how = svc.sort
    local partner = svc.tradeTop and TradePartner() or nil
    local names = {}
    for _, o in ipairs(out) do names[o] = Lower(o.name) end
    sort(out, function(a, b)
        if (a.key == partner) ~= (b.key == partner) then return a.key == partner end
        if a.state ~= b.state then return a.state == "ativo" end
        if how == "nome" and names[a] ~= names[b] then return names[a] < names[b] end
        if how == "ultima_troca" and (a.tradeAt or 0) ~= (b.tradeAt or 0) then
            return (a.tradeAt or 0) > (b.tradeAt or 0)
        end
        if a.at ~= b.at then return a.at > b.at end
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return out
end

function Orders.Count()
    local requests, active, unseen = 0, 0, 0
    for _, o in pairs(Open()) do
        if o.state == "ativo" then
            active = active + 1
        else
            requests = requests + 1
            if not o.seen then unseen = unseen + 1 end
        end
    end
    return requests, active, unseen
end

-------------------------------------------------------------------------------
-- Diario do pedido
-------------------------------------------------------------------------------
local function AddLog(o, entry)
    local e = FixEntry(entry, NS.Now())
    if not e then return nil end
    o.log[#o.log + 1] = e
    while #o.log > MAX_LOG do table.remove(o.log, 1) end
    if TRADE_KIND[e.k] then o.tradeAt = e.t end
    return e
end

local function Changed(o) NS.Emit("PEDIDOS", o and o.key or nil) end

local function HeldOf(o, id)
    return max(0, (o.got[id] or 0) - (o.used[id] or 0) - (o.out[id] or 0))
end

-- Quanto da pra guardar em "used"/"out": nunca mais do que ele deu, senao o
-- proximo material dele sumiria pagando uma divida que nao existe.
local function Take(o, field, id, n)
    local take = min(n, HeldOf(o, id))
    if take > 0 then o[field][id] = (o[field][id] or 0) + take end
    return take
end

local SAME_NOTE = 5         -- s

local function Twin(o, entry)
    local k, now = entry.k, NS.Now()
    local money, group = k == "ouro" or k == "despesa", k == "entrou" or k == "saiu"
    if not money and not group then return nil end
    for i = #o.log, 1, -1 do
        local e = o.log[i]
        if now - e.t > SAME_NOTE then return nil end
        if group and (e.k == "entrou" or e.k == "saiu") then return e.k == k and e or nil end
        -- com id e a linha do caixa; a sem id e a copia de quem recebeu a troca
        if money and e.k == k and e.id and not entry.id and not e.told and e.copper == entry.copper then
            e.told = true
            return e
        end
    end
    return nil
end

-- Anota e, em alguns tipos, mexe nas contas:
--   material com n negativo = conversao (3 menores viram 1 maior): ajusta "got".
--             So com n positivo e so anotacao: quem soma e Orders.Receive.
--   saida   = entreguei isso a ele: desconta do material dele que esta comigo.
--   saiu    = saiu do grupo: hora do obrigado que faltou.
-- Linha que outro modulo acabou de escrever (ouro do caixa, entrou/saiu do
-- grupo) nao entra duas vezes.
function Orders.Note(key, entry)
    local o = ByKey(key)
    if not o or type(entry) ~= "table" then return nil end
    if entry.k == "saiu" then
        o.joined = false
        Call("Ledger", "Thank", o.key)
    end
    local e = Twin(o, entry)
    if e then return e end
    e = AddLog(o, entry)
    if not e then return nil end
    if e.k == "material" and e.items then
        local moved = false
        for _, n in pairs(e.items) do if n < 0 then moved = true end end
        if moved then
            for id, n in pairs(e.items) do
                local delta = n < 0 and -min(-n, HeldOf(o, id)) or n
                local left = (o.got[id] or 0) + delta
                o.got[id] = left > 0 and left or nil
            end
        end
    elseif e.k == "saida" and e.items then
        for id, n in pairs(e.items) do if n > 0 then Take(o, "out", id, n) end end
    end
    Changed(o)
    return e
end

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
-- { { id, count }, ... } ou nil (receita sem materiais lidos)
local function Reagents(spellID)
    local r = Call("Prof", "Get", spellID)
    if type(r) ~= "table" or type(r.reagents) ~= "table" then return nil end
    local out = {}
    for _, x in ipairs(r.reagents) do
        local id = type(x) == "table" and Pos(x.id)
        if id then out[#out + 1] = { id = id, count = Pos(x.count) or 1 } end
    end
    return #out > 0 and out or nil
end

-- Material do que falta fazer: { [id] = n }, ordem de aparicao, receitas sem dado
local function Need(o)
    local need, order, unknown = {}, {}, {}
    for _, spell in ipairs(o.seq) do
        local line = o.items[spell]
        local left = line and line.want - line.done or 0
        if left > 0 then
            local list = Reagents(spell)
            if list then
                for _, r in ipairs(list) do
                    if not need[r.id] then
                        need[r.id] = 0
                        order[#order + 1] = r.id
                    end
                    need[r.id] = need[r.id] + r.count * left
                end
            else
                unknown[#unknown + 1] = spell
            end
        end
    end
    return need, order, unknown
end

local function SortMats(ids)
    local at, rank = {}, {}
    for i, id in ipairs(ids) do
        at[id] = i
        rank[id] = Int(Call("Mats", "Order", id)) or 999
    end
    sort(ids, function(a, b)
        if rank[a] ~= rank[b] then return rank[a] < rank[b] end
        return at[a] < at[b]
    end)
    return ids
end

-- got = o que ele deu e ainda esta comigo. unknown = encantamentos cujos
-- materiais ainda nao foram lidos (com algum, complete e false).
function Orders.Mats(key)
    local o = ByKey(key)
    if not o then return { list = {}, extras = {}, complete = true, unknown = {} } end
    local need, order, unknown = Need(o)
    local list, extras, complete = {}, {}, #unknown == 0
    for _, id in ipairs(SortMats(order)) do
        local held = HeldOf(o, id)
        local missing = max(0, need[id] - held)
        if missing > 0 then complete = false end
        list[#list + 1] = { id = id, need = need[id], got = held, missing = missing }
    end
    local rest = {}
    for id in pairs(o.got) do
        if HeldOf(o, id) > (need[id] or 0) then rest[#rest + 1] = id end
    end
    sort(rest)
    for _, id in ipairs(SortMats(rest)) do
        extras[#extras + 1] = { id = id, count = HeldOf(o, id) - (need[id] or 0) }
    end
    return { list = list, extras = extras, complete = complete, unknown = unknown }
end

function Orders.Receive(key, items)
    local o = ByKey(key)
    local add = ItemMap(items)
    if not o or next(add) == nil then return false end
    for id, n in pairs(add) do o.got[id] = (o.got[id] or 0) + n end
    AddLog(o, { k = "material", items = add })
    Changed(o)
    return true
end

local function Consume(o, id, n, hand)
    local mine = {}
    for _, r in ipairs(Reagents(id) or {}) do
        local need = r.count * n
        local rest = need - Take(o, "used", r.id, need)
        if rest > 0 then mine[r.id] = (mine[r.id] or 0) + rest end
    end
    AddLog(o, { k = "encanto", id = id, n = n, mine = mine, hand = hand })
    return mine
end

-- Encantamento feito n vezes: gasta primeiro o material dele. Devolve o que
-- saiu do meu bolso ({ [itemID] = n }).
function Orders.Consume(key, id, n)
    local o = ByKey(key)
    id = Pos(id)
    if n == nil then n = 1 else n = Pos(n) end
    if not o or not id or not n then return {} end
    local mine = Consume(o, id, n)
    Changed(o)
    return mine
end

-- Material de OUTROS clientes ativos que ainda vai ser usado neles.
function Orders.Held(itemID, exceptKey)
    local id = Pos(itemID)
    if not id then return 0 end
    local except = exceptKey and ByKey(exceptKey)
    local total = 0
    for _, o in pairs(Open()) do
        if o.state == "ativo" and o ~= except then
            local held = HeldOf(o, id)
            if held > 0 then
                local need = Need(o)
                total = total + min(held, need[id] or 0)
            end
        end
    end
    return total
end

-------------------------------------------------------------------------------
-- Itens do pedido
-------------------------------------------------------------------------------
local function SetLine(o, id, want, auto)
    local line = o.items[id]
    if want <= 0 then
        o.items[id] = nil
        for i = #o.seq, 1, -1 do if o.seq[i] == id then table.remove(o.seq, i) end end
        return 0
    end
    want = min(MAX_WANT, want)
    if line then
        line.want, line.done = want, min(line.done, want)
    else
        o.items[id] = { want = want, done = 0, auto = auto == true }
        o.seq[#o.seq + 1] = id
    end
    return want
end

-- O jogador mexeu: dali em diante o addon nao adivinha mais nada neste pedido.
local function ByHand(o)
    o.edited = true
    for _, line in pairs(o.items) do line.auto = false end
end

function Orders.Set(key, id, want)
    local o = ByKey(key)
    id, want = Pos(id), Int(want)
    if not o or not id or not want then return nil end
    want = SetLine(o, id, want)
    ByHand(o)
    Changed(o)
    return want
end

function Orders.Add(key, id, delta)
    local o = ByKey(key)
    id = Pos(id)
    if delta == nil then delta = 1 else delta = Int(delta) end
    if not o or not id or not delta then return nil end
    return Orders.Set(o.key, id, (o.items[id] and o.items[id].want or 0) + delta)
end

-- Poe no pedido tudo que ele pediu e ainda nao esta la. Devolve quantos.
function Orders.AddRequested(key)
    local o = ByKey(key)
    if not o then return 0 end
    local n = 0
    for _, list in ipairs({ o.ids, o.asked }) do
        for _, id in ipairs(list) do
            if not o.items[id] then
                SetLine(o, id, 1)
                n = n + 1
            end
        end
    end
    if n > 0 then
        ByHand(o)
        Changed(o)
    end
    return n
end

function Orders.ClearItems(key)
    local o = ByKey(key)
    if not o then return false end
    o.items, o.seq = {}, {}
    ByHand(o)
    Changed(o)
    return true
end

-- feitos, total (encantamentos por quantidade + pedidos extras)
function Orders.Progress(order)
    local o = type(order) == "table" and order or ByKey(order)
    local done, total = 0, 0
    if not o then return 0, 0 end
    for _, line in pairs(o.items or {}) do
        done, total = done + line.done, total + line.want
    end
    for _, c in ipairs(o.custom or {}) do
        done, total = done + (c.done and 1 or 0), total + 1
    end
    return done, total
end

local function Label(id)
    return Str(Call("Prof", "Label", id)) or ("#" .. string.format("%d", id))
end

local function SayDone(o, id)
    local line = o.items[id]
    NS.Print("%s: %s pronto (%d/%d)", o.name, Label(id), line.done, line.want)
    local done, total = Orders.Progress(o)
    if done >= total then NS.Print("%s: pedido completo", o.name) end
end

-- Feito mais n vezes. O que nao estava no pedido entra ja pronto. O material
-- e contado por Orders.Consume.
function Orders.Done(key, id, n)
    local o = ByKey(key)
    id = Pos(id)
    if n == nil then n = 1 else n = Pos(n) end
    if not o or not id or not n then return nil end
    if not o.items[id] then SetLine(o, id, n) end
    local line = o.items[id]
    local before = line.done
    line.done = min(line.want, line.done + n)
    if line.done ~= before then SayDone(o, id) end
    Changed(o)
    return line.done, line.want
end

-- Marca na mao: tudo pronto <-> nada pronto. Marcar gasta o material como um
-- encantamento normal; desmarcar devolve o que a marcacao gastou.
function Orders.ToggleDone(key, id)
    local o = ByKey(key)
    id = Pos(id)
    local line = o and id and o.items[id]
    if not line then return nil end
    if line.done < line.want then
        local n = line.want - line.done
        line.done = line.want
        Consume(o, id, n, true)
        SayDone(o, id)
    else
        line.done = 0
        for i = #o.log, 1, -1 do
            local e = o.log[i]
            if e.k == "encanto" and e.hand and e.id == id then
                for _, r in ipairs(Reagents(id) or {}) do
                    local back = r.count * (e.n or 1) - (e.mine and e.mine[r.id] or 0)
                    local left = (o.used[r.id] or 0) - max(0, back)
                    o.used[r.id] = left > 0 and left or nil
                end
                table.remove(o.log, i)
            end
        end
    end
    Changed(o)
    return line.done, line.want
end

function Orders.AddCustom(key, text)
    local o = ByKey(key)
    text = Str(text) and strtrim(text) or ""
    if not o or text == "" then return nil end
    if #o.custom >= MAX_CUSTOM then
        NS.Print("%s já tem %d pedidos extras", o.name, MAX_CUSTOM)
        return nil
    end
    if #text > MAX_TEXT then
        -- corta sem deixar meia letra com acento
        local cut = MAX_TEXT
        while cut > 0 and (text:byte(cut + 1) or 0) >= 128 and text:byte(cut + 1) < 192 do cut = cut - 1 end
        text = text:sub(1, cut)
    end
    o.custom[#o.custom + 1] = { text = text, t = NS.Now(), done = false }
    AddLog(o, { k = "extra", text = text })
    Changed(o)
    return #o.custom
end

function Orders.RemoveCustom(key, i)
    local o = ByKey(key)
    i = Pos(i)
    if not o or not i or not o.custom[i] then return false end
    table.remove(o.custom, i)
    Changed(o)
    return true
end

-- Marca / desmarca um pedido extra como feito.
function Orders.DoneCustom(key, i)
    local o = ByKey(key)
    i = Pos(i)
    local c = o and i and o.custom[i]
    if not c then return nil end
    c.done = not c.done
    Changed(o)
    return c.done
end

-------------------------------------------------------------------------------
-- Selecao
-------------------------------------------------------------------------------
local function MarkSeen(o)
    if o.seen then return false end
    o.seen = true
    return true
end

function Orders.Select(key)
    local o = key ~= nil and ByKey(key) or nil
    local new = o and o.key or ""
    local saved = Saved()
    if saved.selected == new then return o end
    saved.selected = new
    local fresh = o and MarkSeen(o)
    NS.Emit("SELECAO", o and o.key or nil)
    if fresh then Changed(o) end
    return o
end

function Orders.Selected()
    return Open()[Saved().selected]
end

-- Sem chave: todos.
function Orders.Seen(key)
    local any = false
    if key ~= nil then
        local o = ByKey(key)
        any = o ~= nil and MarkSeen(o)
    else
        for _, o in pairs(Open()) do if MarkSeen(o) then any = true end end
    end
    if any then NS.Emit("PEDIDOS", key) end
    return any
end

-- A tela avisa qual cartao esta embaixo do mouse (nil = nenhum): ele nao some.
function Orders.Hover(key) hovered = Str(key) end

-------------------------------------------------------------------------------
-- Criar
-------------------------------------------------------------------------------
local function HasHandItems(o)
    if #o.custom > 0 then return true end
    for _, line in pairs(o.items) do if not line.auto then return true end end
    return false
end

-- Ja aconteceu algo que nao se joga fora?
local function HasWork(o)
    if o.paid > 0 or o.spent > 0 or next(o.got) or next(o.used) or next(o.out) then return true end
    return (Orders.Progress(o)) > 0
end

local function Forget(o)
    local saved = Saved()
    saved.open[o.key] = nil
    if hovered == o.key then hovered = nil end
    if saved.selected == o.key then
        saved.selected = ""
        NS.Emit("SELECAO", nil)
    end
end

local function DropOldest(newest)
    local list = {}
    for _, o in pairs(Open()) do
        if o.state == "pedido" then list[#list + 1] = o end
    end
    local over = #list - MAX_REQUESTS
    if over <= 0 then return end
    sort(list, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.n < b.n
    end)
    local selected = Saved().selected
    for _, o in ipairs(list) do
        if over <= 0 then return end
        if o ~= newest and o.key ~= selected and not HasHandItems(o) and not HasWork(o) then
            Forget(o)
            NS.Emit("PEDIDOS", o.key)
            over = over - 1
        end
    end
end

local function New(key, name, source)
    local o = FixOrder(key, { name = name, source = source, state = "pedido" }, NS.Now())
    Open()[key] = o
    return o
end

-- Ids novos na frente, sem repetir.
local function Union(new, old, skip)
    local out, seen = {}, {}
    for _, list in ipairs({ new, old }) do
        for _, id in ipairs(list) do
            if not seen[id] and not (skip and skip[id]) then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    return out
end

local function Has(list, id)
    for _, x in ipairs(list) do if x == id then return true end end
    return false
end

-- "Pediu tambem": guarda e avisa numa linha so.
local function AddAsked(o, ids)
    local names = {}
    for _, id in ipairs(ids) do
        if not o.items[id] and not Has(o.asked, id) and not (o.state == "pedido" and Has(o.ids, id)) then
            o.asked[#o.asked + 1] = id
            names[#names + 1] = Label(id)
        end
    end
    if #names > 0 then NS.Print("%s também pediu: %s", o.name, table.concat(names, ", ")) end
    return #names > 0
end

local function AutoFill(o)
    if not Svc().autoFill or o.edited or HasHandItems(o) then return end
    for _, id in ipairs(o.ids) do
        if (o.sure[id] or #o.ids == 1) and not o.items[id] then SetLine(o, id, 1, true) end
    end
end

-- info = { name (ou author), text, display, channel, source, at, read = Match.Read,
--   ids, sure, maybe, unlearned, slots, openSlots, service, dest, dishes, specific,
--   town, zone, level }. Os campos da leitura podem vir soltos ou em info.read.
-- -> pedido, novo, repetido. repetido = nada a avisar (sem som, linha ou popup):
-- mesma fala de ha pouco, ou cliente ja ativo (o que ele pede vai pra "asked").
function Orders.Request(info)
    if type(info) ~= "table" then return nil end
    local name = Str(info.name) or Str(info.author)
    local key = Key(name)
    if not key or key == MyKey() then return nil end
    local read = type(info.read) == "table" and info.read or {}
    local function Field(f)
        if info[f] ~= nil then return info[f] end
        return read[f]
    end
    local now = NS.Now()
    local text = Str(info.text) or ""
    local source = Str(info.source) and SOURCES[info.source] and info.source or nil
    local ids = IdList(Field("ids"))
    local o = ByKey(key)
    local isNew = not o
    local isRepeat = false

    if o then
        local dedupe = Limit("dedupe", 0, 600)
        isRepeat = text ~= "" and now - o.at < dedupe and Normal(text) == Normal(o.text)
        if o.state == "ativo" then
            if AddAsked(o, ids) then Changed(o) end
            return o, false, true
        end
    else
        o = New(key, name, source or "chat")
    end

    o.at = FixTime(info.at, now) or now
    if isRepeat then
        Changed(o)
        NS.Emit("PEDIDO_NOVO", o.key, true)
        return o, false, true
    end

    if text ~= "" then
        o.text = text
        o.display = Str(info.display) or Strip(text)
    end
    if Str(info.channel) or Int(info.channel) then o.channel = info.channel end
    o.source = source or o.source
    o.seen = false
    o.ids = Union(ids, o.ids)
    for id in pairs(Set(Field("sure"))) do o.sure[id] = true end
    local known = {}
    for _, id in ipairs(o.ids) do known[id] = true end
    o.maybe = Union(IdList(Field("maybe")), o.maybe, known)
    o.unlearned = Union(IdList(Field("unlearned")), o.unlearned, known)
    for slot in pairs(Set(Field("slots"))) do o.slots[slot] = true end
    for slot in pairs(Set(Field("openSlots"))) do o.openSlots[slot] = true end
    if info.service == "portal" or info.service == "comida" then
        o.service, o.dest = info.service, Str(info.dest)
        o.dishes = type(info.dishes) == "table" and NS.Copy(info.dishes) or {}
    end
    o.specific = Pos(info.specific) or o.specific
    o.town, o.zone, o.level = Str(info.town) or o.town, Str(info.zone) or o.zone, Pos(info.level) or o.level
    o.checkedAt = FixTime(info.checkedAt, now) or o.checkedAt
    o.test = info.test == true or nil           -- pedido de mentira (/enc simular)
    AutoFill(o)
    AddLog(o, { k = "pedido", text = o.display, source = o.source })
    if isNew then DropOldest(o) end
    Changed(o)
    NS.Emit("PEDIDO_NOVO", o.key, false)
    return o, isNew, false
end

-- O pedido desta pessoa, criado se nao existir (a mao, troca, grupo, menu).
function Orders.Ensure(name, source)
    name = Str(name) and strtrim(name) or nil
    local key = Key(name)
    if not key or key == MyKey() then return nil end
    local o = Orders.Find(name)
    if o then
        o.touchedAt = NS.Now()
        return o
    end
    source = Str(source) and SOURCES[source] and source or "manual"
    o = New(key, name, source)
    o.manual = source == "manual" or source == "menu"
    o.seen = true
    AddLog(o, { k = "pedido", source = source })
    DropOldest(o)
    Changed(o)
    return o
end

function Orders.EnsureTarget()
    local o = Orders.Selected()
    if o then return o end
    if not UnitIsPlayer then return nil end
    local ok, is = pcall(UnitIsPlayer, "target")
    if not ok or NS.IsSecret(is) or not is then return nil end
    o = Orders.Ensure(Call("People", "UnitFull", "target"), "manual")
    if o then Orders.Select(o.key) end
    return o
end

-------------------------------------------------------------------------------
-- Vida do pedido
-------------------------------------------------------------------------------
-- why: "grupo" (entrou no meu grupo), "troca", "manual"...
function Orders.Start(key, why)
    local o = ByKey(key)
    if not o then return nil end
    why = Str(why) or "manual"
    local joins = why == "grupo" and not o.joined
    if o.state == "ativo" and not joins then return o end
    if o.state ~= "ativo" then
        o.state, o.startedAt = "ativo", NS.Now()
        o.seen, o.notice = true, ""
        if not joins then AddLog(o, { k = "nota", what = "inicio", why = why }) end
    end
    if joins then
        o.joined = true
        if not Twin(o, { k = "entrou" }) then AddLog(o, { k = "entrou" }) end
    end
    Changed(o)
    return o
end

local function Archive(o, why)
    local h = Hist()
    h.orders[#h.orders + 1] = {
        n = o.n, char = MyKey(), key = o.key, name = o.name,
        at = o.at, closed = NS.Now(), why = why, items = o.items, seq = o.seq, custom = o.custom,
        paid = o.paid, spent = o.spent, got = o.got, used = o.used, out = o.out, log = o.log,
    }
    while #h.orders > MAX_HISTORY do table.remove(h.orders, 1) end
    return h.orders[#h.orders]
end

local function CloseOrder(o, why, quiet)
    -- pagou e ainda nao ouviu obrigado: agora, enquanto o pedido existe
    if not quiet then Call("Ledger", "Thank", o.key) end
    local worked = HasWork(o) or HasHandItems(o) or (o.state == "ativo" and next(o.items) ~= nil)
    local done, total = Orders.Progress(o)
    AddLog(o, { k = "fim", why = why, n = done, total = total })
    Forget(o)
    local row = worked and Archive(o, why) or nil
    Call("Shop", "RemoveLists", o.name)
    local log = NS.DB().log
    if type(log) == "table" and log.clearOnClose then Call("Log", "Clear", o.key) end
    NS.Emit("PEDIDOS", o.key)
    return row
end

-- why "ignorar" = fechar e ignorar. -> fechou, registro do historico (se houve algo)
function Orders.Close(key, why)
    local o = ByKey(key)
    if not o then return false end
    why = Str(why) or "manual"
    local row = CloseOrder(o, why)
    if why == "ignorar" then
        local people = NS.DB().people
        Call("People", "Ignore", o.name, type(people) == "table" and people.permanent == true)
    end
    return true, row
end

-- Tira um pedido em que nada comecou. Com trabalho feito, o caminho e Close.
function Orders.Remove(key)
    local o = ByKey(key)
    if not o then return false, "sem pedido" end
    if o.state == "ativo" then return false, "ativo" end
    if HasWork(o) then return false, "trabalho" end
    Forget(o)
    NS.Emit("PEDIDOS", o.key)
    return true
end

-- Pergunta antes. filter como em Orders.List (padrao: os ativos).
function Orders.CloseAll(filter)
    local keys = {}
    for _, o in ipairs(Orders.List(filter == nil and "ativo" or filter)) do keys[#keys + 1] = o.key end
    if #keys == 0 then return 0 end
    NS.Confirm(NS.T("Finalizar %d pedidos?", #keys), function()
        for _, key in ipairs(keys) do
            if Open()[key] then Orders.Close(key, "todos") end
        end
    end)
    return #keys
end

local function Expire(atLogin)
    local minutes = Limit("lifetime", 0, 60)
    if minutes == 0 then return end
    local now = NS.Now()
    local saved, partner = Saved(), TradePartner()
    local gone = {}
    for key, o in pairs(saved.open) do
        local last = max(o.at, o.invitedAt or 0, o.touchedAt or 0)
        local held = not atLogin and (key == saved.selected or key == hovered or key == partner)
        if o.state == "pedido" and now - last > minutes * 60 and not held
            and not HasHandItems(o) and not HasWork(o) then
            gone[#gone + 1] = o
        end
    end
    for _, o in ipairs(gone) do
        Forget(o)
        NS.Emit("PEDIDOS", o.key)
    end
end

-------------------------------------------------------------------------------
-- Grupo
-------------------------------------------------------------------------------
-- Se o grupo so mostra o primeiro nome, ele vale quando um pedido so combina.
local function InGroup(o)
    if Call("Group", "Has", o.name) ~= true then return false end
    local members = Call("Group", "Members")
    if type(members) ~= "table" or members[Key(o.name)] then return true end
    for _, x in pairs(Open()) do
        if x ~= o then
            local first = (Key(x.name) or ""):match("^[^ ]+")
            if first and first == (Key(o.name) or ""):match("^[^ ]+") and not members[Key(x.name)] then return false end
        end
    end
    return true
end

local leaveCheck = false
local function ReadGroup(confirmed)
    if not (NS.Group and NS.Group.Has) then return end
    local quiet = NS.Clock() < quietUntil
    local list = {}
    for _, o in pairs(Open()) do list[#list + 1] = o end
    for _, o in ipairs(list) do
        if InGroup(o) then
            if quiet and o.state == "ativo" then
                o.joined = true
            elseif not o.joined or o.state == "pedido" then
                Orders.Start(o.key, "grupo")
            end
        elseif o.joined then
            if quiet then
                o.joined = false
            elseif confirmed then
                Orders.Note(o.key, { k = "saiu" })
            elseif not leaveCheck then
                -- a lista do grupo pisca quando alguem entra: confere de novo em 1 s
                leaveCheck = true
                NS.After(1, function()
                    leaveCheck = false
                    ReadGroup(true)
                end)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- O que ele fala depois
-------------------------------------------------------------------------------
local NO_WORDS = { ["no"] = true, ["not"] = true, ["dont"] = true, ["price"] = true, ["prices"] = true,
    ["cost"] = true, ["costs"] = true, ["cancel"] = true }

-- Pergunta de preco ou recusa: nao vira item do pedido.
local function Refusal(text)
    text = Lower(Strip(text)):gsub("\226\128\153", "'")
    if text:find("n't", 1, true) or text:find("how%s+much") then return true end
    for word in text:gmatch("%a+") do if NO_WORDS[word] then return true end end
    return false
end

function Orders.Mention(author, text, source)
    if not Str(text) then return false end
    local o = Orders.Find(author)
    if not o or Key(author) == MyKey() then return false end
    local read = Call("Match", "Read", text, { assumeEnchant = true })
    if type(read) ~= "table" then return false end
    local ids, sure = IdList(read.ids), Set(read.sure)
    local changed = AddAsked(o, ids)
    if Svc().autoAsked and not Refusal(text) then
        for _, id in ipairs(ids) do
            local requested = o.state == "pedido" and Has(o.ids, id)
            if sure[id] and not o.items[id] and not requested then
                SetLine(o, id, 1, true)
                changed = true
            end
        end
    end
    if changed then Changed(o) end
    return changed
end

-------------------------------------------------------------------------------
-- Mensagens
-------------------------------------------------------------------------------
local function MsgOpt(name)
    local msg = NS.DB().msg
    return type(msg) == "table" and msg[name] == true
end

-- Encantamentos do pedido, { { id, count }, ... }; all = tambem os ja feitos.
-- Os textos (link, efeito, nome) e a espera por nome que nao carregou sao do Msg.
local function EnchantList(o, all)
    local out = {}
    for _, id in ipairs(o.seq) do
        local line = o.items[id]
        local n = all and line.want or line.want - line.done
        if n > 0 then out[#out + 1] = { id = id, count = n } end
    end
    return out
end

-- O que ele entregou, em ordem alfabetica; nil se algum nome nao carregou.
local function ReceivedText(o)
    local rows, waiting = {}, false
    for id, n in pairs(o.got) do
        local info = NS.ItemInfo(id)
        local name = info and info.name or (Call("Mats", "Get", id) and Str(Call("Mats", "Name", id)))
        if name then
            local text = info and not MsgOpt("plainMats") and info.link or (MsgOpt("lower") and Lower(name)) or name
            rows[#rows + 1] = { id = id, name = name, text = string.format("%dx ", n) .. text }
        else
            waiting = true
            NS.WhenItem(id, function() end)     -- ja pede, pra proxima tentativa
        end
    end
    if waiting then return nil end
    sort(rows, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    for i, r in ipairs(rows) do rows[i] = r.text end
    return table.concat(rows, ", ")
end

-- Pecas que ele citou e que nada no pedido (nem na leitura) cobre.
local function OpenSlotText(o)
    local covered = {}
    for _, list in ipairs({ o.seq, o.ids }) do
        for _, id in ipairs(list) do
            local r = Call("Prof", "Get", id)
            if type(r) == "table" and Str(r.slot) then
                covered[r.slot] = true
                if r.slot == "2h" then covered.weapon = true end
            end
        end
    end
    local out = {}
    for _, slot in ipairs(SLOT_ORDER) do
        if o.openSlots[slot] and not covered[slot] then out[#out + 1] = SLOT_EN[slot] end
    end
    return table.concat(out, ", ")
end

local function Tell(o, template, vars, route)
    vars.name = Str(Call("People", "Display", o.name)) or o.name
    local ok, why = Call("Msg", "Send", template, { name = o.name }, vars, { auto = false, route = route })
    return ok == true, why
end

local function Refuse(reason, ...)
    NS.Print(reason, ...)
    return false, NS.T(reason, ...)
end

local LOADING = "Ainda carregando os nomes dos materiais, tente de novo"
local EMPTY = "O pedido de %s está vazio"
local COMPLETE = "Já está tudo aqui: %s não deve material"

local function CountList(rows, field)
    local out = {}
    for _, r in ipairs(rows) do
        if r[field] > 0 then out[#out + 1] = { id = r.id, count = r[field] } end
    end
    return out
end

local function SendEnchants(o)
    if #o.seq == 0 then return Refuse(EMPTY, o.name) end
    local left = EnchantList(o)
    return Tell(o, "order", { order = #left > 0 and left or EnchantList(o, true) }, "auto")
end

local function SendOrder(o)
    if #o.seq == 0 then return Refuse(EMPTY, o.name) end
    local need = CountList(Orders.Mats(o.key).list, "need")
    local open = OpenSlotText(o)
    local ok, why = SendEnchants(o)
    -- cada linha pode estar desligada (mensagem vazia): basta uma sair
    if #need > 0 then ok = Tell(o, "mats", { mats = need }, "auto") or ok end
    if open ~= "" then ok = Tell(o, "partial", { missing = open }, "auto") or ok end
    if #EnchantList(o) > 0 then ok = Tell(o, "closing", {}, "auto") or ok end
    return ok, not ok and why or nil
end

local function SendGreeting(o)
    local named = #o.ids > 0 or #o.maybe > 0 or #o.unlearned > 0 or #o.asked > 0 or #o.seq > 0 or o.service ~= nil
    local ok, why = Tell(o, "greet", { ask = not named }, "sussurro")
    if MsgOpt("greetBook") and Str(Call("Prof", "Book", 1)) then
        ok = Tell(o, "book", {}, "sussurro") or ok
    end
    return ok, not ok and why or nil
end

local function SendMats(o, onlyMissing)
    if #o.seq == 0 then return Refuse(EMPTY, o.name) end
    local mats = Orders.Mats(o.key)
    if mats.complete then return Refuse(COMPLETE, o.name) end
    if #mats.unknown > 0 then       -- nunca meia lista
        return Refuse("Materiais ainda não lidos: abra a janela de Encantamento uma vez")
    end
    local full = not onlyMissing and next(o.got) == nil
    -- mensagem de "falta" apagada pelo jogador: a lista completa serve
    if not full and not onlyMissing and Call("Msg", "Get", "missing") == "" then full = true end
    if full then return Tell(o, "mats", { mats = CountList(mats.list, "need") }, "auto") end
    return Tell(o, "missing", { missing = CountList(mats.list, "missing") }, "auto")
end

local function SendReceived(o)
    if next(o.got) == nil then return Refuse("%s ainda não entregou nada", o.name) end
    local text = ReceivedText(o)
    if not text then return Refuse(LOADING) end
    return Tell(o, "received", { received = text }, "auto")
end

local SEND = {
    recado = function(o)
        for _, line in pairs(o.items) do
            if not line.auto then return SendOrder(o) end
        end
        return SendGreeting(o)
    end,
    pedido = SendOrder,
    materiais = function(o) return SendMats(o, false) end,
    faltando = function(o) return SendMats(o, true) end,
    recebido = SendReceived,
    encantos = SendEnchants,
    livro = function(o) return Tell(o, "book", {}, "auto") end,
}

function Orders.Send(key, what)
    local o = ByKey(key)
    local fn = SEND[what or "recado"]
    if not o or not fn then return false, "sem pedido" end
    local ok, why = fn(o)
    if ok and not o.messaged then
        o.messaged = true
        Changed(o)
    end
    return ok, why
end

-------------------------------------------------------------------------------
-- Historico
-------------------------------------------------------------------------------
local RANGE = { hoje = 1, ["7dias"] = 7, ["30dias"] = 30 }

-- "hoje", "7dias", "30dias" (ou 1, 7, 30) -> inicio do periodo; resto = 0 (tudo)
function Orders._Since(range)
    local days = RANGE[range or ""] or Pos(tonumber(range))
    if not days then return 0 end
    local now = NS.Now()
    local d = date and date("*t", now)
    if type(d) ~= "table" then return now - days * 86400 end
    return now - (d.hour * 3600 + d.min * 60 + d.sec) - (days - 1) * 86400
end

-- filter: nil, texto, ou { text, key, char, range, id = spellID }. Mais novo primeiro.
function Orders.History(filter)
    if type(filter) == "string" then filter = { text = filter } end
    if type(filter) ~= "table" then filter = {} end
    local since = Orders._Since(filter.range)
    local text = Str(filter.text) and Lower(filter.text)
    local out, rows = {}, Hist().orders
    for i = #rows, 1, -1 do
        local h = rows[i]
        if h.closed >= since and (not filter.key or h.key == filter.key) and (not filter.char or h.char == filter.char)
            and (not filter.id or h.items[filter.id])
            and (not text or Lower(h.name):find(text, 1, true) or h.key:find(text, 1, true)) then
            out[#out + 1] = h
        end
    end
    return out
end

local function HistoryIndex(n)
    local rows = Hist().orders
    for i = #rows, 1, -1 do if rows[i].n == n then return i end end
end

-- Apaga so o pedido: o dinheiro continua no caixa. Quem pergunta antes e a tela.
function Orders.DeleteHistory(n)
    local i = HistoryIndex(n)
    if not i then return false end
    local row = table.remove(Hist().orders, i)
    NS.Emit("PEDIDOS", row.key)
    return true
end

function Orders.Reopen(n)
    local i = HistoryIndex(n)
    if not i then return nil, "não achei esse pedido" end
    local row = Hist().orders[i]
    if ByKey(row.key) then return nil, (select(2, Refuse("%s já tem um pedido aberto", row.name))) end
    table.remove(Hist().orders, i)
    row.closed, row.why, row.char = nil, nil, nil
    row.state, row.seen, row.source = "ativo", true, "manual"
    row.edited, row.thanked = true, row.paid > 0
    row.startedAt = NS.Now()
    local o = FixOrder(row.key, row, NS.Now())
    Open()[o.key] = o
    AddLog(o, { k = "nota", what = "reaberto" })
    o.joined = InGroup(o)
    Changed(o)
    return o
end

-- Pro caixa: o pedido (aberto ou fechado) com este numero E esta chave.
function Orders._ByNumber(n, key)
    if not n then return nil end
    for _, o in pairs(Open()) do
        if o.n == n then return (o.key == key or Key(o.name) == key) and o or nil end
    end
    local i = HistoryIndex(n)
    local row = i and Hist().orders[i]
    return row and (row.key == key or Key(row.name) == key) and row or nil
end

-------------------------------------------------------------------------------
-- Ligacao
-------------------------------------------------------------------------------
NS.OnLoad(Repair)

NS.OnLogin(function()
    quietUntil = NS.Clock() + QUIET
    local now = NS.Now()
    local keep = Limit("keepHours", 1, 72) * 3600
    local idle = {}
    for _, o in pairs(Open()) do
        o.joined = InGroup(o)
        if o.state == "ativo" then
            local last = max(o.at, o.startedAt or 0, o.touchedAt or 0, o.tradeAt or 0)
            local e = o.log[#o.log]
            if e then last = max(last, e.t) end
            if now - last > keep then idle[#idle + 1] = o end
        end
    end
    -- sem obrigado: ele foi embora ha horas
    for _, o in ipairs(idle) do CloseOrder(o, "sessão encerrada", true) end
    Expire(true)
    NS.Ticker(EXPIRE_EVERY, function() Expire(false) end)
end)

NS.Listen("GRUPO", function() ReadGroup(false) end)

-- Aprendi algo que ja tinham me pedido? Passa a valer.
NS.Listen("RECEITAS", function()
    local any = false
    for _, o in pairs(Open()) do
        any = true
        local left = {}
        for _, id in ipairs(o.unlearned) do
            if Call("Prof", "Learned", id) == true then
                if not Has(o.ids, id) then o.ids[#o.ids + 1] = id end
            else
                left[#left + 1] = id
            end
        end
        o.unlearned = left
    end
    if any then NS.Emit("PEDIDOS", nil) end
end)

NS.Slash("pedido", function(arg)
    arg = strtrim(tostring(arg or ""))
    local o
    if arg == "" then o = Orders.EnsureTarget() else o = Orders.Ensure(arg, "manual") end
    if not o then
        NS.Print("Use /enc pedido Nome (ou mire em um jogador)")
        return
    end
    Orders.Select(o.key)
    local main = NS.UI and NS.UI.Main
    if type(main) == "table" and main.Open then
        NS.Safe(main.Open, "pedidos")
    else
        NS.Print("Pedido de %s aberto", o.name)
    end
end, "cria e abre o pedido de um cliente")

NS.Locale.Add({
    ["%s já tem %d pedidos extras"] = "%s already has %d extra requests",
    ["%s: %s pronto (%d/%d)"] = "%s: %s done (%d/%d)",
    ["%s: pedido completo"] = "%s: order complete",
    ["%s também pediu: %s"] = "%s also asked for: %s",
    ["Finalizar %d pedidos?"] = "Finish %d orders?",
    ["O pedido de %s está vazio"] = "%s's order is empty",
    ["Já está tudo aqui: %s não deve material"] = "Everything is here: %s owes no materials",
    ["Materiais ainda não lidos: abra a janela de Encantamento uma vez"] =
        "Materials not read yet: open the Enchanting window once",
    ["Ainda carregando os nomes dos materiais, tente de novo"] = "Still loading the material names, try again",
    ["%s ainda não entregou nada"] = "%s hasn't handed over anything yet",
    ["%s já tem um pedido aberto"] = "%s already has an open order",
    ["Use /enc pedido Nome (ou mire em um jogador)"] = "Use /enc pedido Name (or target a player)",
    ["Pedido de %s aberto"] = "Order for %s opened",
    ["cria e abre o pedido de um cliente"] = "creates and opens a customer's order",
})
