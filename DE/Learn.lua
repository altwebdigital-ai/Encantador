-- Encantador - aprende com os desencantes de verdade.
-- A tabela (Data/DETable.lua) e o ponto de partida; cada desencante do jogador
-- puxa a conta pro que o jogo realmente da. A tabela pesa como W desencantes
-- imaginarios (learn.weight, padrao 30): com 30 reais os dois pesam igual, com
-- 300 os reais pesam 10 pra 1.
--   chance = (W * chance da tabela + vezes) / (W + desencantes)
--   media  = (W * chance da tabela * media da tabela + quantidade)
--            / (W * chance da tabela + vezes)          (media QUANDO sai)
--
-- Salvo (conta):
--   learn.rows[faixa]    = { n, mats = { [matID] = { times, qty, dist = { [q] = vezes } } } }
--   learn.items[itemID]  = { name, link, quality, ilvl, classID, n, last, mats = (igual) }
--   learn.imported[itemID] = desencantes trazidos de outro addon (importar de
--                          novo nao soma outra vez)
--   learn.since          = hora do primeiro registro
-- faixa = DETable.Row(...).key; acima do nivel 65 e "qualidade:grupo:66", que
-- nunca se mistura com a ultima faixa da tabela.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Learn = {}
NS.Learn = Learn

NS.Defaults("learn", {
    on = true,
    weight = 30,
    rows = {},
    items = {},
    imported = {},
    since = 0,
})

local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local MAX_ITEMS, DROP_ITEMS = 3000, 300
local MIN_CHANCE = 0.001
local COMPARE_MIN = 10

-------------------------------------------------------------------------------
-- Leitura segura do que esta salvo
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

-- inteiro >= 0 (torto vira 0)
local function Count(v)
    v = Num(v)
    return v and v > 0 and floor(v) or 0
end

local function ID(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v < 1 or v >= huge or v ~= floor(v) then return nil end
    return v
end

local function Text(v)
    v = NS.Plain(v)
    return type(v) == "string" and v or nil
end

local function Tab(v)
    return type(v) == "table" and not NS.IsSecret(v) and v or nil
end

local function Opt()
    local db = NS.DB()
    if type(db.learn) ~= "table" then db.learn = {} end
    return db.learn
end

local function Map(name)
    local opt = Opt()
    if type(opt[name]) ~= "table" then opt[name] = {} end
    return opt[name]
end

local function IsOn() return Opt().on ~= false end

local function Weight()
    return min(200, max(5, Num(Opt().weight) or 30))
end

-- Um material salvo, conferido: vezes, quantidade, distribuicao limpa.
local function Tally(m)
    m = Tab(m)
    if not m then return 0, 0, {} end
    local times, qty, dist = Count(m.times), Count(m.qty), {}
    for q, t in pairs(Tab(m.dist) or {}) do
        local amount, seen = Count(q), Count(t)
        if amount > 0 and seen > 0 then dist[amount] = (dist[amount] or 0) + seen end
    end
    return times, qty, dist
end

-- { [matID] = material } so com material conhecido e visto ao menos uma vez
local function Tallies(record)
    local out = {}
    for rawID, m in pairs(Tab(record.mats) or {}) do
        local id = ID(rawID)
        local times, qty, dist = Tally(m)
        if id and times > 0 and NS.Mats.Is(id) then
            out[id] = { times = times, qty = max(qty, times), dist = dist }
        end
    end
    return out
end

-- Soma "add" (times, qty, dist) num registro salvo, consertando o que estiver torto.
local function AddTo(record, matID, times, qty, dist)
    if type(record.mats) ~= "table" then record.mats = {} end
    local t, q, d = Tally(record.mats[matID])
    for amount, seen in pairs(dist) do d[amount] = (d[amount] or 0) + seen end
    record.mats[matID] = { times = t + times, qty = q + qty, dist = d }
end

-------------------------------------------------------------------------------
-- Faixa
-------------------------------------------------------------------------------
local function BucketKey(quality, classID, ilvl)
    local row = NS.DETable.Row(quality, classID, ilvl)
    if not row then return nil end
    if tonumber(ilvl) >= NS.DETable.MaxLevel() + 1 then
        return (row.key:gsub("%d+$", tostring(NS.DETable.MaxLevel() + 1))), row
    end
    return row.key, row
end

local function RowRecord(key)
    local rows = Map("rows")
    if type(rows[key]) ~= "table" then rows[key] = { n = 0, mats = {} } end
    return rows[key]
end

-- Registro do item (criado se faltar) com os dados dele atualizados.
local function ItemRecord(id, info)
    local items = Map("items")
    local it, isNew = items[id], false
    if type(it) ~= "table" then
        it, isNew = { n = 0, last = 0, mats = {} }, true
        items[id] = it
    end
    it.name, it.link = Text(info.name) or it.name, Text(info.link) or it.link
    it.quality, it.ilvl, it.classID = Num(info.quality), Num(info.ilvl), Num(info.classID)
    return it, isNew
end

-- Mais de 3000 itens: saem os 300 vistos ha mais tempo. As faixas ficam.
local function TrimItems()
    local items, list = Map("items"), {}
    for id, it in pairs(items) do
        list[#list + 1] = { id = id, last = type(it) == "table" and Num(it.last) or 0 }
    end
    if #list <= MAX_ITEMS then return end
    table.sort(list, function(a, b) return a.last < b.last end)
    for i = 1, max(DROP_ITEMS, #list - MAX_ITEMS) do items[list[i].id] = nil end
end

local function Started()
    local opt = Opt()
    if Count(opt.since) == 0 then opt.since = NS.Now() end
end

-------------------------------------------------------------------------------
-- Gravar
-------------------------------------------------------------------------------
-- Copia conferida do saque, ou nil: vazio, quantidade torta ou qualquer coisa
-- que nao seja material de encantamento (ai nao era um desencante).
local function Clean(loot)
    loot = Tab(loot)
    if not loot then return nil end
    local out, any = {}, false
    for rawID, rawQty in pairs(loot) do
        local id, qty = ID(rawID), Count(rawQty)
        if not id or qty < 1 or not NS.Mats.Is(id) then return nil end
        out[id] = (out[id] or 0) + qty
        any = true
    end
    return any and out or nil
end

-- Grava um desencante. info = NS.ItemInfo do item; loot = { [matID] = qtd }.
function Learn.Record(info, loot)
    info = Tab(info)
    if not info or not IsOn() then return false end
    local mats = Clean(loot)
    local key = mats and BucketKey(info.quality, info.classID, info.ilvl)
    if not key then return false end

    local row = RowRecord(key)
    row.n = Count(row.n) + 1
    for id, qty in pairs(mats) do AddTo(row, id, 1, qty, { [qty] = 1 }) end

    local itemID = ID(info.id)
    if itemID then
        local it, isNew = ItemRecord(itemID, info)
        it.n, it.last = Count(it.n) + 1, NS.Now()
        for id, qty in pairs(mats) do AddTo(it, id, 1, qty, { [qty] = 1 }) end
        if isNew then TrimItems() end
    end

    Started()
    NS.Emit("APRENDIZADO")
    return true
end

-------------------------------------------------------------------------------
-- Consultar a faixa
-------------------------------------------------------------------------------
local EMPTY = {}

-- Chance de cada quantidade QUANDO o material sai (soma 1): a da tabela
-- (quantidades igualmente provaveis) puxada pelo que foi visto.
local function Distribution(base, W, seen)
    local out, total = {}, 0
    local function Put(amount, weight)
        if weight <= 0 then return end
        out[amount] = (out[amount] or 0) + weight
        total = total + weight
    end
    if base then
        local each = W * base.chance / (base.max - base.min + 1)
        for amount = base.min, base.max do Put(amount, each) end
    end
    if seen then
        local times, qty = seen.times, seen.qty
        for amount, t in pairs(seen.dist) do
            Put(amount, t)
            times, qty = times - t, qty - amount * t
        end
        -- vistos sem quantidade anotada (dado importado): divide em volta da media
        if times > 0 and qty >= times then
            local avg = qty / times
            local low = floor(avg)
            Put(low, times * (1 - (avg - low)))
            Put(low + 1, times * (avg - low))
        end
    end
    if total > 0 then
        for amount, weight in pairs(out) do out[amount] = weight / total end
    end
    return out
end

-- O que se espera de um desencante: { { id, chance, min, max, avg, seen, dist }, ... }
-- ou nil. seen = vezes que o material saiu; avg = quantidade media quando sai;
-- dist = { [quantidade] = chance, soma 1 } (usado por DE.Risk).
function Learn.Yields(quality, classID, ilvl)
    local key, row = BucketKey(quality, classID, ilvl)
    if not key then return nil end
    local bucket = IsOn() and Tab(Map("rows")[key]) or EMPTY
    local n = Count(bucket.n)
    local seenMats = n > 0 and Tallies(bucket) or EMPTY
    local W, yields, inTable = Weight(), {}, {}

    local function Add(id, base, seen)
        local tableChance = base and base.chance or 0
        local tableAvg = base and (base.min + base.max) / 2 or 0
        local y = { id = id, seen = 0, dist = Distribution(base, W, seen) }
        if not seen then
            y.chance, y.avg = tableChance, tableAvg
            if n > 0 then y.chance = W * tableChance / (W + n) end
            y.min, y.max = base.min, base.max
        else
            local times, prior = min(seen.times, n), W * tableChance
            y.seen = times
            y.chance = (prior + times) / (W + n)
            y.avg = (prior * tableAvg + seen.qty) / (prior + seen.times)
            y.min, y.max = base and base.min or huge, base and base.max or 0
            for amount in pairs(y.dist) do
                y.min, y.max = min(y.min, amount), max(y.max, amount)
            end
        end
        if y.chance >= MIN_CHANCE and y.max > 0 then yields[#yields + 1] = y end
    end

    for _, base in ipairs(row.yields) do
        inTable[base.id] = true
        Add(base.id, base, seenMats[base.id])
    end
    for id, seen in pairs(seenMats) do
        if not inTable[id] then Add(id, nil, seen) end
    end
    table.sort(yields, function(a, b) return NS.Mats.Order(a.id) < NS.Mats.Order(b.id) end)
    return yields
end

-- Quantos desencantes reais entram na conta desta faixa (0 com o aprendizado
-- desligado).
function Learn.Samples(quality, classID, ilvl)
    local key = BucketKey(quality, classID, ilvl)
    local bucket = key and IsOn() and Tab(Map("rows")[key])
    return bucket and Count(bucket.n) or 0
end

-------------------------------------------------------------------------------
-- Historico por item (so mostra: a estimativa usa a faixa)
-------------------------------------------------------------------------------
-- { n, last, mats = { { id, times, qty, dist }, ... } } ou nil; mais frequente primeiro
function Learn.Item(itemID)
    local id = ID(itemID)
    local it = id and Tab(Map("items")[id])
    if not it or Count(it.n) == 0 then return nil end
    local mats = {}
    for matID, m in pairs(Tallies(it)) do
        mats[#mats + 1] = { id = matID, times = m.times, qty = m.qty, dist = m.dist }
    end
    table.sort(mats, function(a, b)
        if a.times ~= b.times then return a.times > b.times end
        return NS.Mats.Order(a.id) < NS.Mats.Order(b.id)
    end)
    return { n = Count(it.n), last = Count(it.last), mats = mats }
end

-- De que itens este material veio: { { id, name, link, times, share }, ... }
-- (mais frequente primeiro), quantos ficaram de fora do limite e a parte deles.
function Learn.Sources(matID, limit)
    local mat = ID(matID)
    local list, total = {}, 0
    if not mat then return list, 0, 0 end
    for rawID, record in pairs(Map("items")) do
        local id, it = ID(rawID), Tab(record)
        local times = it and Tally((Tab(it.mats) or EMPTY)[mat]) or 0
        if id and times > 0 then
            list[#list + 1] = { id = id, name = Text(it.name) or ("item " .. string.format("%d", id)),
                link = Text(it.link), times = times }
            total = total + times
        end
    end
    table.sort(list, function(a, b)
        if a.times ~= b.times then return a.times > b.times end
        return a.id < b.id
    end)
    for _, s in ipairs(list) do s.share = s.times / total end
    limit = Num(limit)
    local hidden, hiddenTimes = 0, 0
    if limit then
        for i = #list, max(0, floor(limit)) + 1, -1 do
            hidden, hiddenTimes = hidden + 1, hiddenTimes + list[i].times
            list[i] = nil
        end
    end
    return list, hidden, total > 0 and hiddenTimes / total or 0
end

-------------------------------------------------------------------------------
-- Importar de addon antigo
-------------------------------------------------------------------------------
local function InstantClass(id)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, id)
    return ok and Num(classID) or nil
end

-- { times, qty, dist } de fora, com nome ou por posicao -> conferido ou nil
local function ReadImported(raw)
    raw = Tab(raw)
    if not raw then return nil end
    local times, qty, dist = Tally({ times = raw.times or raw[1], qty = raw.qty or raw[2], dist = raw.dist or raw[3] })
    local distTimes, distQty = 0, 0
    for amount, seen in pairs(dist) do distTimes, distQty = distTimes + seen, distQty + amount * seen end
    if times == 0 then times = distTimes end
    if qty == 0 then qty = distQty end
    if times == 0 or qty < times then return nil end
    -- distribuicao que nao cabe no total nao e confiavel
    if distTimes > times or distQty > qty then dist = {} end
    return { times = times, qty = qty, dist = dist }
end

-- list = { { id, name, quality, classID?, ilvl, n, mats = { [matID] = { times, qty, dist } } }, ... }
-- -> itens importados, desencantes importados. Item ja importado antes e pulado.
function Learn.Import(list)
    local items, total = 0, 0
    local imported, now = Map("imported"), NS.Now()
    for _, rawRow in ipairs(Tab(list) or EMPTY) do
        local src = Tab(rawRow) or EMPTY
        local id = ID(src.id)
        if id and not imported[id] then
            local loaded = NS.ItemInfo(id) or EMPTY
            local info = {
                name = Text(src.name) or loaded.name, link = Text(src.link) or loaded.link,
                quality = Num(src.quality) or loaded.quality, ilvl = Num(src.ilvl) or loaded.ilvl,
                classID = Num(src.classID) or loaded.classID or InstantClass(id),
            }
            local key = BucketKey(info.quality, info.classID, info.ilvl)
            local mats, n, most, sum = {}, Count(src.n), 0, 0
            for rawID, rawMat in pairs(Tab(src.mats) or EMPTY) do
                local matID = ID(rawID)
                local m = matID and NS.Mats.Is(matID) and ReadImported(rawMat)
                if m then
                    mats[matID] = m
                    most, sum = max(most, m.times), sum + m.times
                end
            end
            n = n > 0 and max(n, most) or sum
            if key and sum > 0 then
                local row, it = RowRecord(key), ItemRecord(id, info)
                row.n, it.n = Count(row.n) + n, Count(it.n) + n
                it.last = max(Count(it.last), min(now, Count(src.last)))
                for matID, m in pairs(mats) do
                    AddTo(row, matID, m.times, m.qty, m.dist)
                    AddTo(it, matID, m.times, m.qty, m.dist)
                end
                imported[id] = n
                items, total = items + 1, total + n
            end
        end
    end
    if items > 0 then
        TrimItems()
        Started()
        NS.Emit("APRENDIZADO")
    end
    return items, total
end

-------------------------------------------------------------------------------
-- Numeros
-------------------------------------------------------------------------------
-- { disenchants, items, rows, mats = { [matID] = qtd }, since }
function Learn.Stats()
    local out = { disenchants = 0, items = 0, rows = 0, mats = {}, since = Count(Opt().since) }
    for _, record in pairs(Map("rows")) do
        local n = Tab(record) and Count(record.n) or 0
        if n > 0 then
            out.rows, out.disenchants = out.rows + 1, out.disenchants + n
            for id, m in pairs(Tallies(record)) do out.mats[id] = (out.mats[id] or 0) + m.qty end
        end
    end
    for _, it in pairs(Map("items")) do
        if Tab(it) and Count(it.n) > 0 then out.items = out.items + 1 end
    end
    return out
end

local QUALITY_NAME = { [2] = "Incomum", [3] = "Raro", [4] = "Épico" }
local GROUP_NAME = { a = "armadura", w = "arma" }

local function Label(quality, group, row, above)
    local level = above and NS.T("nível %d+", row.hi + 1) or NS.T("nível %d a %d", row.lo, row.hi)
    local parts = { NS.T(QUALITY_NAME[quality]) }
    if GROUP_NAME[group] then parts[#parts + 1] = NS.T(GROUP_NAME[group]) end
    parts[#parts + 1] = level
    return table.concat(parts, ", ")
end

-- Tabela x medido, um registro por material de cada faixa com 10 desencantes
-- ou mais: { { key, label, n, matID, table, real }, ... } (chances 0..1)
function Learn.Compare()
    local out = {}
    for key, record in pairs(Map("rows")) do
        local n = Tab(record) and Count(record.n) or 0
        local q, group, lo
        if type(key) == "string" then q, group, lo = key:match("^([234]):([awx]):(%d+)$") end
        if n >= COMPARE_MIN and q then
            local quality, level = tonumber(q), tonumber(lo)
            local realKey, row = BucketKey(quality, group == "w" and 2 or 4, level)
            if realKey == key then
                local seen, chance = Tallies(record), {}
                for _, y in ipairs(row.yields) do chance[y.id] = y.chance end
                for id in pairs(seen) do chance[id] = chance[id] or 0 end
                local label = Label(quality, group, row, level > NS.DETable.MaxLevel())
                for id, tableChance in pairs(chance) do
                    out[#out + 1] = { key = key, label = label, n = n, matID = id, table = tableChance,
                        real = seen[id] and min(1, seen[id].times / n) or 0,
                        order = quality * 1e6 + (group == "w" and 5e5 or 0) + level * 1000 + NS.Mats.Order(id) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    for _, line in ipairs(out) do line.order = nil end
    return out
end

-- Apaga tudo que foi aprendido (quem chama pede a confirmacao).
function Learn.Purge()
    local opt = Opt()
    opt.rows, opt.items, opt.imported, opt.since = {}, {}, {}, 0
    NS.Emit("APRENDIZADO")
end

NS.Locale.Add({
    ["Incomum"] = "Uncommon",
    ["Raro"] = "Rare",
    ["Épico"] = "Epic",
    ["armadura"] = "armor",
    ["arma"] = "weapon",
    ["nível %d+"] = "level %d+",
    ["nível %d a %d"] = "level %d to %d",
})
