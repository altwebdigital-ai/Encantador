-- Encantador - numeros sobre o historico e o caixa. Nao guarda nada no banco.
-- Contrato em docs/arq/40-atendimento.md, secao 13.
--
-- range: "hoje", "7dias", "30dias" (ou 1, 7, 30); qualquer outro = tudo.
-- Cada pedido vira um resumo uma vez so. Os resumos sao feitos em segundo
-- plano, 200 por quadro; quem pergunta antes da hora completa o que falta, e a
-- resposta e sempre inteira.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Stats = {}
NS.Stats = Stats

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local floor, max, min, sort = math.floor, math.max, math.min, table.sort

local SLICE = 200

local digests = setmetatable({}, { __mode = "k" })      -- [pedido fechado] = resumo
local answers = {}                                      -- respostas prontas, ate algo mudar

local function Rows()
    local h = NS.DB().historico
    return type(h) == "table" and type(h.orders) == "table" and h.orders or {}
end

local function Since(range)
    if NS.Orders and NS.Orders._Since then return NS.Orders._Since(range) end
    return 0
end

local function DayKey(t)
    local d = date and date("%Y-%m-%d", t)
    return type(d) == "string" and d or tostring(floor(t / 86400))
end

-- { done = { [spell] = n }, kinds, times, days = { [dia] = n } }
local function Digest(h)
    local d = digests[h]
    if d then return d end
    d = { done = {}, kinds = 0, times = 0, days = {} }
    for id, line in pairs(h.items) do
        if line.done > 0 then
            d.done[id] = line.done
            d.kinds, d.times = d.kinds + 1, d.times + line.done
        end
    end
    -- extra feito tambem foi pago: o ouro nao e so do encantamento
    for _, c in ipairs(h.custom) do if c.done then d.kinds = d.kinds + 1 end end
    -- o dia de cada um vem do diario; o que o diario nao tem mais cai no fechamento
    local left = d.times
    for _, e in ipairs(h.log) do
        if e.k == "encanto" and left > 0 then
            local n = min(left, max(0, e.n or 1))
            local day = DayKey(e.t)
            d.days[day] = (d.days[day] or 0) + n
            left = left - n
        end
    end
    if left > 0 then
        local day = DayKey(h.closed)
        d.days[day] = (d.days[day] or 0) + left
    end
    digests[h] = d
    return d
end

local function Label(id)
    local p = NS.Prof
    if p and p.Label then
        local ok, s = NS.Safe(p.Label, id)
        if ok and type(s) == "string" and s ~= "" then return s end
    end
    return "#" .. string.format("%d", id)
end

-- Guarda a resposta ate PEDIDOS / PAGAMENTO / RECEITAS (e ate virar o dia: "since" muda).
local function Cached(key, build)
    local hit = answers[key]
    if not hit then
        hit = { build() }
        answers[key] = hit
    end
    return hit[1], hit[2]
end

-- -> { { id, name, times, gold, each, orders, mixed }, ... }, { orders, times, gold, credited }
-- gold e each so vem dos pedidos com um tipo de encantamento. mixed = todos os
-- pedidos deste eram misturados (linha cinza, sem ouro).
function Stats.Enchants(range)
    local since = Since(range)
    return Cached("e" .. since, function()
        local byID, totals = {}, { orders = 0, times = 0, gold = 0, credited = 0 }
        for _, h in ipairs(Rows()) do
            if h.closed >= since then
                local d = Digest(h)
                totals.gold = totals.gold + h.paid
                if d.times > 0 then
                    totals.orders, totals.times = totals.orders + 1, totals.times + d.times
                end
                for id, n in pairs(d.done) do
                    local r = byID[id]
                    if not r then
                        r = { id = id, times = 0, gold = 0, orders = 0, single = 0 }
                        byID[id] = r
                    end
                    r.times, r.orders = r.times + n, r.orders + 1
                    if d.kinds == 1 then
                        r.gold, r.single = r.gold + h.paid, r.single + n
                        totals.credited = totals.credited + h.paid
                    end
                end
            end
        end
        local rows = {}
        for id, r in pairs(byID) do
            r.name = Label(id)
            r.mixed = r.single == 0
            r.each = r.single > 0 and floor(r.gold / r.single) or 0
            r.single = nil
            rows[#rows + 1] = r
        end
        sort(rows, function(a, b)
            if a.times ~= b.times then return a.times > b.times end
            if a.name ~= b.name then return a.name < b.name end
            return a.id < b.id
        end)
        return rows, totals
    end)
end

-- Pedidos em que este encantamento foi feito: { n, key, name, closed, times, gold,
-- each, mixed, paid }. Primeiro os de um tipo so, os que renderam mais por vez.
function Stats.Orders(id, range)
    local since = Since(range)
    return (Cached("o" .. tostring(id) .. ":" .. since, function()
        local rows = {}
        for _, h in ipairs(Rows()) do
            local times = h.closed >= since and Digest(h).done[id]
            if times then
                local mixed = Digest(h).kinds > 1
                local gold = mixed and 0 or h.paid
                rows[#rows + 1] = { n = h.n, key = h.key, name = h.name, closed = h.closed, times = times,
                    gold = gold, each = floor(gold / times), mixed = mixed, paid = h.paid }
            end
        end
        sort(rows, function(a, b)
            if a.mixed ~= b.mixed then return b.mixed end
            if a.each ~= b.each then return a.each > b.each end
            if a.closed ~= b.closed then return a.closed > b.closed end
            return a.n > b.n
        end)
        return rows
    end))
end

-- { key, name, gold, payments, orders, times, last }: ouro do caixa, pedidos
-- do historico. Quem deixou mais primeiro.
function Stats.Customers(range)
    local since = Since(range)
    return (Cached("c" .. since, function()
        local who, rows = {}, {}
        local function Row(key, name, t)
            local r = who[key]
            if not r then
                r = { key = key, name = name or key, gold = 0, payments = 0, orders = 0, times = 0, last = 0 }
                who[key] = r
                rows[#rows + 1] = r
            end
            if t > r.last then r.last, r.name = t, name or r.name end
            return r
        end
        if NS.Ledger and NS.Ledger._Customers then
            for key, w in pairs(NS.Ledger._Customers(since)) do
                local r = Row(key, w.name, w.last)
                r.gold, r.payments = w.copper, w.count
            end
        end
        for _, h in ipairs(Rows()) do
            if h.closed >= since then
                local r = Row(h.key, h.name, h.closed)
                r.orders, r.times = r.orders + 1, r.times + Digest(h).times
            end
        end
        sort(rows, function(a, b)
            if a.gold ~= b.gold then return a.gold > b.gold end
            if a.orders ~= b.orders then return a.orders > b.orders end
            return a.key < b.key
        end)
        return rows
    end))
end

-- Os ultimos n dias, hoje primeiro: { { day = "2026-12-25", t, gold, casts }, ... }
function Stats.Days(n)
    if type(n) ~= "number" or n ~= n then n = 7 end
    n = max(1, min(366, floor(n)))
    local start = Since("hoje")
    return (Cached("d" .. n .. ":" .. start, function()
        local gold = NS.Ledger and NS.Ledger._Days and NS.Ledger._Days() or {}
        local casts = {}
        for _, h in ipairs(Rows()) do
            for day, c in pairs(Digest(h).days) do casts[day] = (casts[day] or 0) + c end
        end
        local rows = {}
        for i = 0, n - 1 do
            local t = start + 43200 - i * 86400     -- meio-dia: horario de verao nao pula dia
            local day = DayKey(t)
            rows[#rows + 1] = { day = day, t = t, gold = gold[day] or 0, casts = casts[day] or 0 }
        end
        return rows
    end))
end

-------------------------------------------------------------------------------
-- Resumos em segundo plano
-------------------------------------------------------------------------------
local working = false

local function Slice()
    local made = 0
    for _, h in ipairs(Rows()) do
        if not digests[h] then
            Digest(h)
            made = made + 1
            if made >= SLICE then
                NS.After(0, Slice)
                return
            end
        end
    end
    working = false
end

local function Prepare()
    if working then return end
    working = true
    NS.After(5, function()
        local ok = NS.Safe(Slice)
        if not ok then working = false end
    end)
end

local function Forget() answers = {} end

NS.Listen("PEDIDOS", Forget)
NS.Listen("PAGAMENTO", Forget)
NS.Listen("RECEITAS", Forget)
NS.OnLogin(Prepare)
