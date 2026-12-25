-- Caixa (Svc/Ledger.lua): pagamentos, sessao, ouro por hora, obrigado, limites.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local FILES = { "Core.lua", "Data/Mats.lua", "Svc/Orders.lua", "Svc/Ledger.lua", "Svc/Stats.lua" }
local DUST, SHARD, CRUS = 16204, 14344, 20034
T.item(DUST, { name = "Illusion Dust" })
T.item(SHARD, { name = "Large Brilliant Shard" })

local W, NS, Ledger, Orders
local emotes = {}
DoEmote = function(token, name) emotes[#emotes + 1] = token .. ":" .. tostring(name) end

local function Fakes(ns)
    local function Key(name)
        if type(name) ~= "string" or name == "" then return nil end
        return strtrim((name:gsub("%s+", " "))):lower()
    end
    ns.People = { Key = Key, Me = function() return W.me end, Display = function(n) return n end,
        Same = function(a, b) return Key(a) ~= nil and Key(a) == Key(b) end }
    ns.Prof = { Get = function(id) return { id = id, name = "Enchant " .. id, slot = "weapon", reagents = { { id = SHARD, count = 4 } } } end,
        Label = function(id) return "E" .. id end, Reagents = function() return { [SHARD] = true, [700] = true } end }
    ns.Prices = { Cost = function(list)
        local total, unpriced = nil, 0
        for _, r in ipairs(list) do
            if W.price[r.id] then total = (total or 0) + W.price[r.id] * r.count else unpriced = unpriced + 1 end
        end
        return total, unpriced
    end }
    ns.Msg = { Get = function() return "x" end, Send = function(key, target, vars, opts)
        if W.refuse then return false, "bloqueado" end
        W.sent[#W.sent + 1] = { key = key, to = target.name, money = vars.money, auto = opts.auto, route = opts.route }
        return true
    end }
    ns.Group = { Has = function(name) return W.group[Key(name)] == true end }
    ns.Chat = { Working = function() return W.working end }
    ns.UI = { Popup = { Push = function(kind, data) W.toast = { kind = kind, data = data } end } }
end

local function Copy(v)
    if type(v) == "function" then error("funcao no banco salvo") end
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

local function Load(before, fresh)
    if NS then NS.eventFrame:UnregisterAllEvents() end
    T.timers, StaticPopupDialogs, T.popups = {}, {}, {}
    EncantadorDB, EncantadorCharDB = Copy(EncantadorDB) or {}, Copy(EncantadorCharDB) or {}
    if before then before(EncantadorDB, EncantadorCharDB) end
    W = { sent = {}, group = W and W.group or {}, working = true, price = { [SHARD] = 1000, [DUST] = 10 }, me = W and W.me or "azr teste", signals = {} }
    emotes = {}
    T.NS = {}
    for _, f in ipairs(FILES) do assert(loadfile(base .. f))("Encantador", T.NS) end
    NS = T.NS
    Fakes(NS)
    NS.Listen("PAGAMENTO", function(_, id) W.signals[#W.signals + 1] = id or "nil" end)
    T.fire("ADDON_LOADED", "Encantador")
    T.fire("PLAYER_LOGIN")
    T.fire("PLAYER_ENTERING_WORLD", fresh == true, fresh ~= true)
    Ledger, Orders = NS.Ledger, NS.Orders
end
local function Fresh()
    EncantadorDB, EncantadorCharDB, W = nil, nil, nil
    Load()
    T.advance(11)
end
local function customer(name)
    local o = Orders.Ensure(name)
    Orders.Set(o.key, CRUS, 1)
    return Orders.Start(o.key, "manual")
end
local function trade(name, copper, more)
    local p = { kind = "pagamento", key = name and name:lower(), name = name, copper = copper, src = "troca" }
    for k, v in pairs(more or {}) do p[k] = v end
    return Ledger.Add(p)
end
local function get(id) for _, r in ipairs((Ledger.List())) do if r.id == id then return r end end end
local function scopes() return Ledger.Total("sessao"), Ledger.Total("hoje"), Ledger.Total("personagem"), Ledger.Total("conta") end
local function all(value, m)
    local a, b, c, d = scopes()
    eq(a, value, m .. " (sessao)") eq(b, value, m .. " (hoje)") eq(c, value, m .. " (personagem)") eq(d, value, m .. " (conta)")
end

-------------------------------------------------------------------------------
-- O que e pagamento
-------------------------------------------------------------------------------
Fresh()
local id = trade("Amigo Velho", 50000)
eq(get(id).kind, "outro", "ouro de um amigo nao e gorjeta")
all(0, "e nao entra em total nenhum")
ok(W.toast.kind == "contar" and W.toast.data.id == id and W.toast.data.copper == 50000, "pergunta se conta")
eq(#emotes, 0, "nem agradece")
ok(Ledger.SetKind(id, "pagamento"), "um clique: conta")
all(50000, "agora entra")
eq(#emotes, 1, "e agradece")
ok(Ledger.SetKind(id, "outro"), "e volta")
all(0, "saiu dos totais")
eq(get(trade("Ana Silva", 100, { casts = { [CRUS] = 1 } })).kind, "pagamento", "com encantamento na troca")
eq(get(trade("Beto Lima", 100, { theirs = { [DUST] = 3 } })).kind, "pagamento", "entregou material")
eq(get(trade("Beto Lima", 100, { theirs = { [700] = 3 } })).kind, "pagamento", "reagente de receita minha")
eq(get(trade("Caio Reis", 100, { theirs = { [1] = 3 } })).kind, "outro", "outra coisa qualquer")
local o = Orders.Ensure("Davi Melo")
eq(get(trade("Davi Melo", 99)).kind, "outro", "pedido que ainda nao comecou")
Orders.Start("davi melo")
eq(get(trade("Davi Melo", 100)).kind, "pagamento", "cliente ativo")
eq(o.paid, 100, "vai pro pedido")
eq(#o.pays, 1, "com o id")
local lines = #o.log
Orders.Note("davi melo", { k = "ouro", copper = 100 })
eq(#o.log, lines, "a troca anota o mesmo ouro: uma linha so")
Orders.Note("davi melo", { k = "ouro", copper = 100 })
eq(#o.log, lines + 1, "um segundo de verdade entra")

for _, bad in ipairs({ 0, -5, "10", T.SECRET, 0 / 0, 1 / 0, true }) do eq(Ledger.Add({ key = "x", copper = bad }), nil, "valor ruim") end
eq(Ledger.Add("x"), nil, "lixo")
eq(Ledger.Add({ copper = 5, kind = "gorjeta" }), nil, "tipo que nao existe")
ok(Ledger.Add({ copper = 5, name = T.SECRET, key = T.SECRET, theirs = T.SECRET, src = "troca" }), "parceiro sem nome ainda e anotado")
eq(W.toast.data.name, "desconhecido", "como desconhecido")
local before = #emotes
Ledger.Add({ copper = 5, name = "desconhecido", casts = { [CRUS] = 1 }, src = "troca" })
T.advance(20)
eq(#emotes, before, "sem chave: nao sussurra pra 'desconhecido'")
for _, m in ipairs(W.sent) do ok(m.to ~= "desconhecido", "nem depois") end

-- o que eu dou
Fresh()
eq(Ledger.Add({ kind = "despesa", key = "amigo", name = "Amigo", copper = 50, src = "troca" }), nil, "dei ouro a quem nao e cliente: ignora")
o = customer("Ana Silva")
trade("Ana Silva", 1000)
Ledger.Add({ kind = "despesa", key = "ana silva", copper = 300, src = "troca" })
Ledger.Add({ kind = "despesa", copper = 100, src = "despesa" })
Ledger.Add({ kind = "extra", copper = 50 })
all(650, "despesa desconta, extra soma")
ok(o.spent == 300 and o.paid == 1000, "no pedido, separado")

-- a mesma troca avisada duas vezes (a mensagem chega depois da janela fechar)
Fresh()
o = customer("Ana Silva")
id = trade("Ana Silva", 700, { src = "troca:77" })
local id2, why = trade("Ana Silva", 700, { src = "troca:77" })
ok(id2 == id and why == "repetido", "mesma troca: mesmo lancamento")
Ledger.Thank("ana silva", 700)      -- a troca tambem pede o obrigado
all(700, "conta uma vez")
eq(o.paid, 700, "no pedido tambem")
T.advance(8)
ok(#W.sent == 1 and W.sent[1].money == 700, "um obrigado, com o valor certo")
ok(trade("Ana Silva", 700, { src = "troca:78" }) ~= id, "outra troca igual conta")
ok(Ledger.Add({ kind = "despesa", key = "ana silva", copper = 5, src = "troca:78" }), "despesa da mesma troca tambem entra")
all(1395, "as duas mais a despesa")

-------------------------------------------------------------------------------
-- Editar, remover, liquido
-------------------------------------------------------------------------------
Fresh()
o = customer("Ana Silva")
id = trade("Ana Silva", 10000, { mine = { [SHARD] = 4, [DUST] = 10, [999] = 1 } })
local other = trade("Ana Silva", 2000)
eq(get(id).cost, 4100, "custo do meu material")
eq(get(id).costUnpriced, 1, "um sem preco")
ok(Ledger.Net(id), "liquido")
ok(get(id).copper == 5900 and get(id).orig == 10000 and get(id).unpriced == 1, "guarda o original e o '+?'")
all(7900, "totais liquidos")
eq(o.paid, 12000, "o pedido mostra o que ela pagou")
eq(Ledger.Net(id), false, "duas vezes nao")
eq(Ledger.Net(other), false, "sem material meu")
ok(Ledger.UndoNet(id), "desfaz")
all(12000, "volta tudo")
Ledger.Net(id)
ok(Ledger.Edit(id, 8000), "editar depois do liquido")
ok(get(id).copper == 8000 and not get(id).net and not get(id).orig, "o digitado e o final")
all(10000, "totais seguem")
eq(o.paid, 10000, "e o pedido")
eq(Ledger.UndoNet(id), false, "nada pra desfazer")
Ledger.Net(id)
ok(Ledger.Remove(id), "remover")
all(2000, "tirou o que estava somado")
ok(o.paid == 2000 and #o.pays == 1, "do pedido sai o valor cheio")
eq(Ledger.Edit(id, 5), false, "ja nao existe")
eq(Ledger.Edit(other, 0), false, "zero nao vale")
eq(Ledger.Edit(other, T.SECRET), false, "secreto nao vale")
W.price = { [SHARD] = 1000000 }
id = trade("Ana Silva", 500, { mine = { [SHARD] = 1 } })
Ledger.Net(id)
eq(get(id).copper, 0, "nunca abaixo de 0")
Load()
ok(get(id) and get(id).copper == 0 and get(id).orig == 500, "liquido zerado sobrevive ao /reload")
W.price = {}
id = trade("Ana Silva", 500, { mine = { [SHARD] = 1 } })
eq(Ledger.Net(id), false, "sem preco nenhum")
eq(get(id).copper, 500, "nao mexe")

-- com o pedido ja fechado
o = Orders.Get("ana silva")
Orders.Set("ana silva", CRUS, 1)
local _, row = Orders.Close("ana silva")
local paid = row.paid
Ledger.Remove(id)
eq(row.paid, paid - 500, "corrige o pedido no historico")
Orders.Ensure("Ana Silva")
Ledger.Remove(other)
eq(Orders.Get("ana silva").paid, 0, "e nunca o pedido novo dela")
eq(row.paid, paid - 2500, "e sim o antigo")
row.paid = 1
Ledger.Remove(get(Ledger.List()[1].id).id)
ok(row.paid >= 0, "nunca negativo")

-------------------------------------------------------------------------------
-- Obrigado
-------------------------------------------------------------------------------
Fresh()
o = customer("Ana Silva")
trade("Ana Silva", 100) T.advance(3)
trade("Ana Silva", 200) T.advance(5)
eq(#W.sent, 0, "cada gorjeta recomeca a espera")
trade("Ana Silva", 300) T.advance(7.2)
ok(#W.sent == 1 and W.sent[1].money == 600, "tres gorjetas, uma mensagem com a soma")
ok(W.sent[1].to == "Ana Silva" and W.sent[1].auto and W.sent[1].route == "sussurro", "sussurro automatico")
eq(#emotes, 3, "emote em cada uma")
eq(emotes[1], "THANK:Ana Silva", "pra ela")
ok(o.thanked, "agradecida")
-- corrigiu o valor antes de a mensagem sair
id = trade("Ana Silva", 5000) Ledger.Edit(id, 50)
local gone = trade("Ana Silva", 9000) Ledger.Remove(gone)
T.advance(8)
eq(W.sent[2].money, 50, "a mensagem usa o valor corrigido")
-- na saida, uma vez so
trade("Ana Silva", 40)
Orders.Note("ana silva", { k = "saiu" })
ok(#W.sent == 3 and W.sent[3].money == 40, "saiu do grupo: agradece ja")
Orders.Close("ana silva")
T.advance(20)
eq(#W.sent, 3, "e so uma vez")
-- atendimento desligado, ligado antes de fechar
o = customer("Beto Lima")
W.working = false
trade("Beto Lima", 70) T.advance(10)
eq(#W.sent, 3, "desligado: nao sussurra")
eq(o.thanked, false, "mas lembra que deve")
W.working = true
Orders.Close("beto lima")
ok(#W.sent == 4 and W.sent[4].money == 70, "ao fechar, agradece")
-- /reload antes de a mensagem sair
customer("Caio Reis")
trade("Caio Reis", 90)
Load()
Orders.Close("caio reis")
ok(#W.sent == 1 and W.sent[1].money == 90, "divida sobrevive ao /reload")
-- opcoes
NS.DB().msgPag.debounce, NS.DB().msgPag.route = 0, "grupo"
W.group["ana silva"] = true
customer("Ana Silva")
trade("Ana Silva", 10)
ok(#W.sent == 2 and W.sent[2].route == "grupo", "sem espera, no grupo")
W.group = {}
trade("Ana Silva", 10)
eq(W.sent[3].route, "sussurro", "fora do grupo: sussurro")
NS.DB().msgPag.emote, NS.DB().msgPag.thanks = "", false
before = #emotes
trade("Ana Silva", 10)
ok(#emotes == before and #W.sent == 3, "tudo desligado")
NS.DB().msgPag.thanks, W.refuse = true, true
trade("Ana Silva", 10)
eq(Orders.Get("ana silva").thanked, false, "mensagem recusada: continua devendo")
W.refuse = nil
DoEmote = function() error("protegido") end
NS.DB().msgPag.emote = "THANK"
trade("Ana Silva", 10)
eq(W.sent[#W.sent].money, 30, "manda o que ficou devendo")
T.noErrors("emote com erro nao atrapalha")
ok(Ledger.Thank("solto qualquer", 25), "Thank direto")
eq(W.sent[#W.sent].money, 25, "manda o valor dado")
eq(Ledger.Thank(nil, 5), false, "sem chave")
eq(Ledger.Thank("ninguem"), false, "nada devido")

-------------------------------------------------------------------------------
-- Ouro por hora e sessao
-------------------------------------------------------------------------------
Fresh()
local rate, info = Ledger.PerHour()
ok(rate == nil and info.state == "parado", "antes de tudo")
Ledger.Served("ana silva")
T.advance(30)
rate, info = Ledger.PerHour()
ok(rate == nil and info.state == "calculando" and info.served == 1, "menos de 1 min")
customer("Ana Silva")
trade("Ana Silva", 10000)
T.advance(270)
rate, info = Ledger.PerHour()
eq(rate, 40000, "5 min contam como 15: 1g vira 4g/h")
ok(info.tips == 1 and info.paying == 1 and info.last == 10000 and NS.Now() - info.lastAt == 270, "ultima gorjeta")
T.advance(1500)
rate, info = Ledger.PerHour()
eq(rate, 20000, "30 min")
Ledger.Add({ kind = "extra", copper = 5000 })
Ledger.Add({ kind = "despesa", copper = 2500 })
eq((Ledger.PerHour()), 25000, "extra e despesa contam")
local start = info.elapsed
Load()
rate, info = Ledger.PerHour()
ok(rate == 25000 and info.elapsed == start and info.paying == 1, "/reload nao zera")
eq(Ledger.Total("sessao"), 12500, "nem a sessao")
id = Ledger.List({ kind = "pagamento" })[1].id
Ledger.ResetHour()
rate, info = Ledger.PerHour()
ok(rate == nil and info.tips == 0 and info.served == 0, "zerou a hora")
eq(Ledger.Total("sessao"), 12500, "sem zerar a sessao")
Ledger.Edit(id, 20000)
eq(NS.Char().sessao.hourGold, 0, "editar o de antes nao mexe na hora")
eq(Ledger.Total("sessao"), 22500, "mas mexe na sessao")
Ledger.ResetSession()
Ledger.Remove(id)
eq(Ledger.Total("sessao"), 0, "remover o de antes nao deixa a sessao nova negativa")
trade("Ana Silva", 100)
eq(Ledger.Total("sessao"), 100, "sessao nova conta do zero")
id = Ledger.List()[1].id
Ledger.SetKind(id, "outro")
eq(select(2, Ledger.PerHour()).paying, 0, "deixou de ser gorjeta")
Ledger.SetKind(id, "pagamento")
-- fora do jogo
T.advance(61)
T.server = T.server + 20 * 60
Load(nil, true)
eq(Ledger.Total("sessao"), 100, "20 min fora: mesma sessao")
T.server = T.server + 31 * 60
Load(nil, false)
eq(Ledger.Total("sessao"), 100, "/reload nunca comeca sessao")
T.server = T.server + 31 * 60
Load(nil, true)
eq(Ledger.Total("sessao"), 0, "31 min fora: sessao nova")
eq(Ledger.Total("personagem"), 5000 - 2500 + 100, "o total fica")

-- dois personagens, mesmo primeiro nome
W.me = "azr outro"
EncantadorCharDB = nil
Load()
customer("Ana Silva")
trade("Ana Silva", 7)
eq(Ledger.Total("personagem"), 7, "cada um com o seu")
eq(Ledger.Total("conta"), 2607, "a conta soma")
id = Ledger.List({ char = "azr teste" })[1].id
Ledger.Remove(id)
eq(Ledger.Total("sessao"), 7, "remover o do outro nao mexe na minha sessao")

-------------------------------------------------------------------------------
-- Limite: nenhum total muda quando o registro e cortado
-------------------------------------------------------------------------------
Fresh()
NS.DB().msgPag.thanks = false
customer("Ana Silva") customer("Beto Lima")
local expect, ana = 0, 0
for i = 1, 1998 do
    local who = i % 3 == 0 and "Ana Silva" or "Beto Lima"
    local k = i % 7 == 0 and "despesa" or i % 11 == 0 and "outro" or "pagamento"
    Ledger.Add({ kind = k, key = who:lower(), name = who, copper = i, src = "manual" })
    if k == "despesa" then expect = expect - i elseif k == "pagamento" then
        expect = expect + i
        if who == "Ana Silva" then ana = ana + i end
    end
end
all(expect, "antes do limite")
local function top() for _, r in ipairs(Ledger.Top()) do if r.key == "ana silva" then return r.copper end end end
eq(top(), ana, "total da Ana")
for _ = 1, 50 do
    Ledger.Add({ kind = "outro", key = "x", copper = 1, src = "manual" })
    if #NS.DB().ledger.log > 2000 then error("passou do limite") end
end
all(expect, "depois de cortar 49")
eq(top(), ana, "o total da Ana tambem fica")
eq(NS.Stats.Days(1)[1].gold, expect, "e o do dia")
eq(#NS.DB().ledger.log, 2000, "2000 linhas com o saldo")
eq(#Ledger.List({ kind = "saldo" }), 1, "um saldo so por personagem")
local saldo = Ledger.List({ kind = "saldo" })[1]
eq(Ledger.Edit(saldo.id, 5), false, "saldo somado nao se edita")
Load()
eq(Ledger.Total("conta"), expect, "e sobrevive ao /reload")
eq(top(), ana, "com os clientes")
Load(function(db) for i = 1, 300 do table.insert(db.ledger.log, 1, { id = 9000 + i, kind = "pagamento", copper = 1, t = 5, char = "velho" }) end end)
ok(#NS.DB().ledger.log <= 2000, "banco grande demais e cortado ao carregar")
eq(Ledger.Total("conta"), expect + 300, "sem perder um cobre")

-- importado: uma vez so, sem mexer na sessao, no pedido nem no chat
Fresh()
customer("Ana Silva")
local now = NS.Now()
id = Ledger.Add({ kind = "pagamento", key = "ana silva", name = "Ana Silva", copper = 500, src = "e4e:12", t = now - 9000, char = "azr teste" })
Ledger.Add({ kind = "saldo", copper = 4000, src = "e4e:total" })
eq(select(2, Ledger.Add({ kind = "pagamento", key = "ana silva", copper = 500, src = "e4e:12", t = now - 9000 })), "repetido", "importar de novo nao repete")
Ledger.Add({ kind = "saldo", copper = 4000, src = "e4e:total" })
eq(Ledger.Total("conta"), 4500, "soma no total")
eq(Ledger.Total("sessao"), 0, "fora da sessao")
eq(Orders.Get("ana silva").paid, 0, "fora do pedido")
T.advance(10)
eq(#W.sent, 0, "sem obrigado")
Ledger.Remove(id)
eq(Ledger.Total("sessao"), 0, "remover tambem nao mexe na sessao")
id = Ledger.Add({ kind = "pagamento", key = "z", copper = 1, src = "e4e:13", t = 100 })
for i = 1, 2000 do Ledger.Add({ kind = "extra", copper = 1, src = "manual" }) end
eq(select(2, Ledger.Add({ kind = "pagamento", key = "z", copper = 1, src = "e4e:13" })), "repetido", "nem depois de ter saido do registro")

-------------------------------------------------------------------------------
-- Ler, apagar, comandos
-------------------------------------------------------------------------------
Fresh()
for i = 1, 5 do Ledger.Add({ kind = "extra", name = i % 2 == 0 and "Ana Silva" or "Beto Lima", copper = i }) end
local rows, total, sum = Ledger.List(nil, 2, 2)
ok(#rows == 2 and total == 5 and sum == 15 and rows[1].copper == 4, "pagina, do mais novo")
rows[1].copper = 999
eq(Ledger.Total("conta"), 15, "a linha e copia")
eq(select(2, Ledger.List("ANA")), 2, "filtro de texto")
eq(select(2, Ledger.List({ range = "hoje", key = "beto lima" })), 3, "filtro de cliente e dia")
eq(#Ledger.Top(1), 1, "top 1")
eq(Ledger.Top()[1].name, "Beto Lima", "quem deixou mais")
eq(Ledger.SetKind(rows[1].id, "saldo"), false, "ninguem vira saldo na mao")
eq(Ledger.SetKind(rows[1].id, T.SECRET), false, "tipo secreto")
NS.RunSlash("ouro")
NS.RunSlash("ouro zerar")
eq(Ledger.Total("sessao"), 0, "/enc ouro zerar")
NS.RunSlash("ouro apagar")
T.answer(false)
eq(Ledger.Total("conta"), 15, "disse nao")
NS.RunSlash("ouro apagar")
local last = NS.DB().ledger.nextId
T.answer(true)
all(0, "apagou")
ok(Ledger.Add({ kind = "extra", copper = 1 }) >= last, "id nunca volta atras")
NS.UI = nil
trade("Amigo Velho", 5)
ok(T.printed[#T.printed]:find("contar como gorjeta", 1, true), "sem popup: linha no chat")

-------------------------------------------------------------------------------
-- Banco estragado
-------------------------------------------------------------------------------
local JUNK = { "x", 5, -3, true, false, 0 / 0, 1 / 0, { 1, "a", { {} } }, { x = { copper = "a" } } }
Fresh()
customer("Ana Silva")
trade("Ana Silva", 500, { mine = { [SHARD] = 1 }, casts = { [CRUS] = 1 } })
Ledger.Net(Ledger.List()[1].id)
NS.DB().ledger.log[2] = { id = 50, kind = "saldo", folded = true, copper = 9, spent = 2, char = "azr teste", t = 5,
    days = { ["2020-01-01"] = 7 }, who = { a = { name = "A", copper = 9, count = 1, last = 5 } }, srcs = { ["e4e:1"] = true } }
local goodDB, goodChar = Copy(EncantadorDB), Copy(EncantadorCharDB)
local function Use()
    for _, scope in ipairs({ "sessao", "hoje", "personagem", "conta" }) do assert(type(Ledger.Total(scope)) == "number") end
    Ledger.PerHour() Ledger.Top(5) NS.Stats.Days(2) NS.Stats.Customers("tudo")
    for _, r in ipairs((Ledger.List({ text = "a" }))) do assert(r.id) end
    for _, r in ipairs((Ledger.List())) do
        Ledger.UndoNet(r.id) Ledger.Net(r.id) Ledger.SetKind(r.id, "outro") Ledger.SetKind(r.id, "pagamento") Ledger.Edit(r.id, 3)
    end
    trade("Ana Silva", 5) Ledger.Served("b") Ledger.Thank("ana silva")
    for _, r in ipairs((Ledger.List())) do assert(Ledger.Remove(r.id)) end
    T.advance(61)
end
local tries = 0
for i = 1, 2 do
    for field in pairs(goodDB.ledger.log[i]) do
        for _, junk in ipairs(JUNK) do
            EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
            Load(function(db) db.ledger.log[i][field] = Copy(junk) end)
            Use()
            tries = tries + 1
        end
    end
end
for _, junk in ipairs(JUNK) do
    for _, path in ipairs({ "ledger", "msgPag" }) do
        for key in pairs(goodDB[path]) do
            EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
            Load(function(db) db[path][key] = Copy(junk) end)
            Use()
            tries = tries + 1
        end
    end
    for key in pairs(goodChar.sessao) do
        EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
        Load(function(_, char) char.sessao[key] = Copy(junk) end)
        Use()
        tries = tries + 1
    end
end
ok(tries > 200, "todo campo aguenta tipo errado")
Load(function(db)
    db.ledger.log = { [2] = { id = 1, kind = "extra", copper = 10, t = 1 }, [9] = { id = 1, kind = "extra", copper = 5, t = 2 }, x = { copper = 3 }, [4] = "lixo",
        [5] = { kind = "extra", copper = -4 }, [6] = { kind = "nada", copper = 4 }, [7] = { kind = "extra", copper = 2, t = 9e12 } }
    db.ledger.nextId = 1
end)
eq(Ledger.Total("conta"), 17, "so sobram os lancamentos bons")
local ids = {}
for _, r in ipairs((Ledger.List())) do
    ok(not ids[r.id], "id unico")
    ids[r.id] = true
    ok(r.t <= NS.Now(), "nada no futuro")
end

T.done("ledger")
