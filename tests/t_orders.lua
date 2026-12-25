-- Clientes e pedidos (Svc/Orders.lua), numeros (Svc/Stats.lua) e conversa
-- (Svc/Log.lua). Os outros modulos sao de mentira, com a forma da spec.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local FILES = { "Core.lua", "Data/Mats.lua", "Svc/Orders.lua", "Svc/Ledger.lua", "Svc/Stats.lua", "Svc/Log.lua" }
local DUST, ESS, SHARD = 16204, 16203, 14344
local CRUS, STAM, AGI, NOVO, VAZIO = 20034, 20026, 20023, 777, 888

T.item(DUST, { name = "Illusion Dust" })
T.item(ESS, { name = "Greater Eternal Essence" })
T.item(SHARD, { name = "Large Brilliant Shard" })
T.item(5000, { name = "Arcane Thing" })

local RECIPES = {
    [CRUS] = { id = CRUS, name = "Enchant Weapon - Crusader", slot = "weapon", reagents = { { id = SHARD, count = 4 }, { id = ESS, count = 2 } } },
    [STAM] = { id = STAM, name = "Enchant Chest - Stamina", slot = "chest", reagents = { { id = DUST, count = 15 } } },
    [AGI] = { id = AGI, name = "Enchant Boots - Agility", slot = "boots", reagents = { { id = DUST, count = 5 }, { id = ESS, count = 1 } } },
    [VAZIO] = { id = VAZIO, name = "Enchant Cloak - Unread", slot = "cloak", reagents = {} },
}

local W         -- o mundo de mentira, um por carga
local NS, Orders

local function Fakes(ns)
    ns.People = {
        Key = function(name)
            if type(name) ~= "string" or name == "" then return nil end
            return strtrim((name:gsub("%-.*$", ""):gsub("%s+", " "))):lower()
        end,
        Me = function() return "azr teste" end,
        Display = function(name) return name end,
        UnitFull = function(unit) return unit == "target" and W.target or nil end,
        Ignore = function(name, permanent) W.ignored = { name, permanent } end,
    }
    ns.People.Same = function(a, b)
        a, b = ns.People.Key(a), ns.People.Key(b)
        if not a or not b then return false end
        return a == b or a == b:match("^(%S+) ") or b == a:match("^(%S+) ")
    end
    ns.Prof = {
        Get = function(id) return RECIPES[id] end,
        Label = function(id) return RECIPES[id] and RECIPES[id].name or "#" .. id end,
        Short = function(id) return "+" .. (id % 10) end,
        Learned = function(id) return W.learned[id] == true end,
        Reagents = function() return { [DUST] = true, [ESS] = true, [SHARD] = true } end,
        Book = function() return W.book end,
    }
    ns.Match = { Read = function(text)
        local read = { ids = {}, sure = {} }
        for word, id in pairs({ crusader = CRUS, stamina = STAM, agility = AGI }) do
            if text:lower():find(word, 1, true) then
                read.ids[#read.ids + 1] = id
                if not text:find("?", 1, true) then read.sure[id] = true end
            end
        end
        return read
    end }
    ns.Msg = {
        Get = function(key) return W.templates[key] or "x" end,
        Send = function(key, target, vars, opts)
            if W.templates[key] == "" then return false, "desligada" end
            W.sent[#W.sent + 1] = { key = key, name = target.name, vars = vars, opts = opts }
            return true
        end,
    }
    ns.Group = { Has = function(name) return W.group[ns.People.Key(name)] == true end }
    ns.Chat = { Working = function() return W.working end }
    ns.Trade = { State = function() return W.trade end }
    ns.Shop = { RemoveLists = function(name) W.lists[#W.lists + 1] = name end }
end

local function Copy(v)
    if type(v) == "function" then error("funcao no banco salvo") end
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

-- /reload de verdade: o banco vira texto e volta; nada do codigo antigo sobra.
-- before(db, char): estraga o que esta salvo.
local function Load(before)
    if NS then NS.eventFrame:UnregisterAllEvents() end
    T.timers, StaticPopupDialogs, T.popups = {}, {}, {}
    EncantadorDB, EncantadorCharDB = Copy(EncantadorDB), Copy(EncantadorCharDB)
    if before then
        EncantadorDB, EncantadorCharDB = EncantadorDB or {}, EncantadorCharDB or {}
        before(EncantadorDB, EncantadorCharDB)
    end
    local old = W
    W = { sent = {}, templates = {}, group = old and old.group or {}, learned = {}, lists = {}, working = true,
        trade = nil, signals = {} }
    T.NS = {}
    for _, f in ipairs(FILES) do assert(loadfile(base .. f))("Encantador", T.NS) end
    NS = T.NS
    Fakes(NS)
    for _, s in ipairs({ "PEDIDOS", "SELECAO", "PEDIDO_NOVO", "PAGAMENTO", "REGISTRO" }) do
        W.signals[s] = {}
        NS.Listen(s, function(_, ...) table.insert(W.signals[s], { ... }) end)
    end
    T.fire("ADDON_LOADED", "Encantador")
    T.fire("PLAYER_LOGIN")
    T.fire("PLAYER_ENTERING_WORLD", false, true)
    Orders = NS.Orders
end

local function Fresh(before)
    EncantadorDB, EncantadorCharDB, W = nil, nil, nil
    Load(before)
    T.advance(11)       -- passa o silencio do login
end

local function set(...) local s = {} for _, v in ipairs({ ... }) do s[v] = true end return s end
local function ask(name, text, ids, sure, more)
    local info = { name = name, text = text, source = "chat", channel = "Trade", read = { ids = ids or {}, sure = sure or {} } }
    for k, v in pairs(more or {}) do info[k] = v end
    return Orders.Request(info)
end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function kinds(o) local s = {} for _, e in ipairs(o.log) do s[#s + 1] = e.k end return table.concat(s, " ") end

-------------------------------------------------------------------------------
-- Pedido novo, repetido e juntado
-------------------------------------------------------------------------------
Fresh()
local o, new, rep = ask("Ana Silva", "LF |cff71d5ff|Hspell:20034|h[Crusader]|h|r pls", { CRUS }, set(CRUS),
    { slots = set("weapon"), openSlots = set("boots"), town = "org" })
ok(new, "pedido novo")
eq(rep, false, "nao e repetido")
eq(o.key, "ana silva", "chave")
eq(o.name, "Ana Silva", "nome pra sussurrar")
eq(o.state, "pedido", "estado")
eq(o.display, "LF [Crusader] pls", "texto sem codigo")
eq(o.town, "org", "cidade")
eq(o.seen, false, "nao visto")
eq(count(o.items), 0, "sem autoFill nada entra")
eq(W.signals.PEDIDO_NOVO[1][1], "ana silva", "sinal com a chave")
eq(W.signals.PEDIDO_NOVO[1][2], false, "sinal: nao repetido")
eq(select(3, Orders.Count()), 1, "um nao visto")

-- o defeito antigo: repetir apagava o pedido montado a mao
Orders.Add("ana silva", STAM, 2)
o.invitedAt, o.invitedBy, o.messaged, o.notice = NS.Now(), "addon", true, "recusou"
T.advance(20)
local o2, new2, rep2 = ask("ana silva", "lf [crusader]   PLS!!", { CRUS }, set(CRUS))
ok(o2 == o and not new2 and rep2, "mesmo texto em 60 s: repetido, no mesmo registro")
eq(o.items[STAM].want, 2, "o que foi posto a mao fica")
ok(o.invitedAt and o.messaged and o.invitedBy == "addon", "convite e recado ficam")
eq(o.notice, "recusou", "aviso fica")
eq(o.at, NS.Now(), "so a hora muda")
eq(W.signals.PEDIDO_NOVO[2][2], true, "sinal diz que e repetido")
eq(o.display, "LF [Crusader] pls", "texto nao muda na repeticao")
local o3, _, rep3 = ask("Ana Silva", "and agility boots too", { AGI, CRUS }, set(AGI))
eq(rep3, false, "texto diferente: nao e repetido")
eq(table.concat(o3.ids, ","), AGI .. "," .. CRUS, "ids juntados, os novos na frente")
ok(o3.sure[AGI] and o3.sure[CRUS], "certezas juntadas")
eq(o3.items[STAM].want, 2, "item a mao continua")
T.advance(61)
eq(select(3, ask("Ana Silva", "and agility boots too", { AGI })), false, "depois de 60 s avisa de novo")
NS.DB().svc.dedupe = 0
eq(select(3, ask("Ana Silva", "and agility boots too", { AGI })), false, "dedupe 0: nunca repetido")
NS.DB().svc.dedupe = 60

-- nomes: so muda maiuscula, ou so o segundo nome
local s = ask("Ana Souza", "stamina chest", { STAM })
ok(s ~= o and s.key == "ana souza", "Ana Souza e outra pessoa")
ok(ask("ANA SOUZA", "x", {}) == s, "maiuscula nao cria outro")
eq(Orders.Find("Ana"), nil, "duas Anas: nao adivinha")
ok(Orders.Find("Ana Souza") == s and Orders.Find("ana silva") == o, "nome inteiro acha")
local beto = ask("Beto Lima", "x", {})
eq(Orders.Find("Beto"), nil, "um Beto so: ainda pode ser outra pessoa, nao liga sozinho")
ok(Orders.Maybe("Beto") == beto and Orders.Maybe("Ana") == nil and Orders.Maybe("Beto Lima") == beto, "Maybe: palpite pra perguntar")
local solo = Orders.Ensure("Beto", "troca")
ok(solo ~= beto and solo.key == "beto", "troca de um Beto: registro separado")
Orders.Remove("beto")
eq(Orders.Request({ name = "Azr Teste", text = "lf ench" }), nil, "eu mesmo nao viro cliente")
eq(Orders.Request({ name = T.SECRET, text = "a" }), nil, "nome secreto")
eq(Orders.Request("x"), nil, "lixo")
local sec = Orders.Request({ name = "Zeca Sec", text = T.SECRET, channel = T.SECRET, read = { ids = { T.SECRET, CRUS, "x", -1 } } })
eq(sec.text, "", "texto secreto fica de fora")
eq(#sec.ids, 1, "so o id bom entra")
T.noErrors("nada disso deu erro")

-- autoFill
Fresh()
NS.DB().svc.autoFill = true
o = ask("Caio Um", "stamina e agility", { STAM, AGI }, set(STAM))
ok(o.items[STAM].auto and not o.items[AGI], "so o certo entra sozinho")
o = ask("Davi Dois", "agility?", { AGI })
ok(o.items[AGI].auto, "o unico entra mesmo sem certeza")
Orders.Set("davi dois", AGI, 0)
T.advance(100)
ask("Davi Dois", "agility boots pls", { AGI }, set(AGI))
eq(count(o.items), 0, "tirei a mao: nao volta sozinho")
o = Orders.Get("caio um")
Orders.Add("caio um", CRUS)
ok(not o.items[STAM].auto, "mexeu a mao: nada mais e palpite")

-------------------------------------------------------------------------------
-- Quantidades
-------------------------------------------------------------------------------
Fresh()
o = Orders.Ensure("Ana Silva", "manual")
ok(o.manual and o.seen, "criado a mao")
ok(Orders.Ensure("ana  silva-Forever", "troca") == o, "Ensure devolve o mesmo")
eq(Orders.Ensure("  ", "manual"), nil, "nome vazio")
eq(Orders.Ensure("Azr Teste", "grupo"), nil, "nem eu mesmo")
eq(Orders.Add("ana silva", STAM), 1, "+1")
eq(Orders.Add("ana silva", STAM, 200), 99, "teto 99")
eq(Orders.Set("ana silva", STAM, 2), 2, "Set")
eq(Orders.Add("ninguem", STAM), nil, "cliente que nao existe")
eq(Orders.Add("ana silva", "x"), nil, "id ruim")
eq(Orders.Add("ana silva", STAM, 0 / 0), nil, "NaN")
T.printed = {}
eq(Orders.Done("ana silva", STAM), 1, "um pronto")
ok(T.printed[1]:find("pronto (1/2)", 1, true), "linha com 1/2")
eq(#T.printed, 1, "ainda nao completo")
eq((Orders.Done("ana silva", STAM, 5)), 2, "done nao passa de want")
ok(T.printed[#T.printed]:find("pedido completo", 1, true), "avisa completo")
eq(Orders.Set("ana silva", STAM, 1), 1, "baixa want")
eq(o.items[STAM].done, 1, "done acompanha")
local d, w = Orders.Done("ana silva", CRUS)
ok(d == 1 and w == 1, "encanto fora do pedido entra pronto")
Orders.Set("ana silva", CRUS, 0)
eq(o.items[CRUS], nil, "want 0 tira a linha")
eq(#o.seq, 1, "e da ordem tambem")
eq(Orders.AddCustom("ana silva", "  capa azul "), 1, "pedido extra")
eq(o.custom[1].text, "capa azul", "sem espaco nas pontas")
eq(Orders.AddCustom("ana silva", " "), nil, "extra vazio")
Orders.AddCustom("ana silva", ("a"):rep(199) .. "ção")
eq(o.custom[2].text, ("a"):rep(199), "corte nao deixa meia letra")
Orders.RemoveCustom("ana silva", 2)
local done, total = Orders.Progress(o)
ok(done == 1 and total == 2, "extra conta no progresso")
eq(Orders.DoneCustom("ana silva", 1), true, "extra feito")
eq(select(2, Orders.Progress(o)) - (Orders.Progress(o)), 0, "tudo feito")
Orders.ClearItems("ana silva")
eq(count(o.items) + #o.seq, 0, "limpar")
o.ids, o.asked = { STAM, CRUS }, { CRUS, AGI }
eq(Orders.AddRequested("ana silva"), 3, "por tudo que pediu")
eq(Orders.AddRequested("ana silva"), 0, "de novo: nada")

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
Fresh()
o = Orders.Ensure("Ana Silva", "manual")
Orders.Set("ana silva", STAM, 2)
Orders.Set("ana silva", AGI, 1)
local m = Orders.Mats("ana silva")
eq(#m.list, 2, "dois materiais")
local by = {}
for _, r in ipairs(m.list) do by[r.id] = r end
ok(by[DUST].need == 35 and by[DUST].got == 0 and by[DUST].missing == 35, "2x15 + 5 de po")
ok(not m.complete, "falta material")
ok(Orders.Receive("ana silva", { [DUST] = 20, [5000] = 1 }), "entregou")
eq(Orders.Receive("ana silva", {}), false, "nada")
m = Orders.Mats("ana silva")
for _, r in ipairs(m.list) do by[r.id] = r end
ok(by[DUST].got == 20 and by[DUST].missing == 15, "falta 15")
ok(#m.extras == 1 and m.extras[1].id == 5000, "o que nao precisa e sobra")
Orders.Done("ana silva", STAM)
eq(next(Orders.Consume("ana silva", STAM)), nil, "gastou so material dele")
Orders.Done("ana silva", STAM)
local mine = Orders.Consume("ana silva", STAM)
eq(mine[DUST], 10, "faltou: 10 foram meus")
eq(o.used[DUST], 20, "nunca gasta mais do que ele deu")
eq(o.log[#o.log].mine[DUST], 10, "e ficou anotado")
Orders.Receive("ana silva", { [DUST] = 5 })
m = Orders.Mats("ana silva")
for _, r in ipairs(m.list) do by[r.id] = r end
eq(by[DUST].missing, 0, "o que entrega depois vale inteiro: sem divida antiga")
-- devolvi material dele / dei material meu
Orders.Note("ana silva", { k = "saida", items = { [5000] = 3 } })
eq(o.out[5000], 1, "so sai o que ele tinha comigo")
-- conversao: 3 menores viram 1 maior
Orders.Receive("ana silva", { [16202] = 3 })
Orders.Note("ana silva", { k = "material", items = { [16202] = -3, [ESS] = 1 } })
ok(not o.got[16202] and o.got[ESS] == 1, "conversao troca um pelo outro")
Orders.Note("ana silva", { k = "material", items = { [ESS] = 9 } })
eq(o.got[ESS], 1, "nota positiva e so nota")
ok(Orders.Mats("ana silva").complete, "tudo aqui")
Orders.Set("ana silva", VAZIO, 1)
m = Orders.Mats("ana silva")
ok(not m.complete and m.unknown[1] == VAZIO, "receita sem materiais lidos: nunca 'completo'")
eq(Orders.Mats("ninguem").complete, true, "cliente que nao existe nao da erro")

-- marcar a mao e desmarcar devolve o material
Fresh()
o = Orders.Ensure("Ana Silva", "manual")
Orders.Set("ana silva", STAM, 1)
Orders.Receive("ana silva", { [DUST] = 10 })
Orders.ToggleDone("ana silva", STAM)
ok(o.items[STAM].done == 1 and o.used[DUST] == 10, "marcou: gastou os 10")
Orders.ToggleDone("ana silva", STAM)
ok(o.items[STAM].done == 0 and not o.used[DUST], "desmarcou: voltou")
ok(not kinds(o):find("encanto"), "e a linha saiu do diario")
eq(Orders.ToggleDone("ana silva", 12345), nil, "linha que nao existe")

-- material reservado de outros clientes
local b = Orders.Ensure("Beto Lima", "manual")
Orders.Set("beto lima", AGI, 2)
Orders.Receive("beto lima", { [DUST] = 30 })
eq(Orders.Held(DUST), 0, "so pedido ativo reserva")
Orders.Start("ana silva", "manual")
Orders.Start("beto lima", "manual")
eq(Orders.Held(DUST, "ana silva"), 10, "Beto so precisa de 10 dos 30")
eq(Orders.Held(DUST, "beto lima"), 10, "Ana deu 10 e precisa de 15")
eq(Orders.Held(DUST), 20, "os dois")
eq(Orders.Held(T.SECRET), 0, "id secreto")

-------------------------------------------------------------------------------
-- Vida do pedido: comecar, grupo, fechar, historico
-------------------------------------------------------------------------------
Fresh()
o = ask("Ana Silva", "crusader", { CRUS }, set(CRUS))
W.group["ana silva"] = true
NS.Emit("GRUPO")
ok(o.state == "ativo" and o.joined and o.seen, "entrou no grupo: ativo")
Orders.Start("ana silva", "grupo")
Orders.Note("ana silva", { k = "entrou" })
eq(select(2, kinds(o):gsub("entrou", "")), 1, "entrou aparece uma vez so")
local _, nw, rp = ask("Ana Silva", "agility boots too", { AGI }, set(AGI))
ok(nw == false and rp == true, "cliente ativo: nada a avisar")
eq(o.asked[1], AGI, "vai pra 'pediu tambem'")
eq(#W.signals.PEDIDO_NOVO, 1, "sem popup pra cliente ativo")
eq(o.text, "crusader", "o texto do pedido fica")
eq(Orders.Remove("ana silva"), false, "ativo nao se joga fora")
W.group["ana silva"] = nil
NS.Emit("GRUPO")
ok(o.joined, "a lista piscou? espera 1 s")
T.advance(1.2)
ok(o.state == "ativo" and not o.joined, "saiu do grupo: continua ativo")

ask("Beto Lima", "nada", {})
eq(select(1, Orders.Close("beto lima")), true, "fecha pedido vazio")
eq(#Orders.History(), 0, "pedido puro nao vai pro historico")
Orders.Select("ana silva")
Orders.Set("ana silva", CRUS, 1)
Orders.Done("ana silva", CRUS)
NS.Log.Add("whisper", "Ana Silva", "oi")
local closed, row = Orders.Close("ana silva", "pronto")
ok(closed and row.why == "pronto", "fechou")
eq(Orders.Get("ana silva"), nil, "saiu dos abertos")
eq(Orders.Selected(), nil, "e da selecao")
eq(W.signals.SELECAO[#W.signals.SELECAO][1], nil, "sinal de selecao vazia")
eq(W.lists[#W.lists], "Ana Silva", "lista de compras dele apagada")
eq(#NS.Log.List("ana silva"), 0, "conversa dele apagada")
ok(kinds(row):find("fim$"), "termina com 'fim'")
eq(row.char, "azr teste", "nome inteiro do personagem")
local again = Orders.Reopen(row.n)
ok(again and again.state == "ativo" and again.items[CRUS].done == 1, "reabre")
eq(#Orders.History(), 0, "saiu do historico")
Orders.Close("ana silva", "ignorar")
eq(W.ignored[1], "Ana Silva", "fechar e ignorar")
Orders.Ensure("Ana Silva")
eq(Orders.Reopen(row.n), nil, "ja tem aberto: nao reabre por cima")
eq(#Orders.History("ana"), 1, "filtro por nome")
eq(#Orders.History({ id = STAM }), 0, "filtro por encantamento")
ok(Orders.DeleteHistory(row.n) and #Orders.History() == 0, "apaga do historico")
eq(Orders.DeleteHistory(999), false, "numero que nao existe")

-- fechar todos pergunta
Fresh()
for _, n in ipairs({ "Um A", "Dois B", "Tres C" }) do Orders.Ensure(n) Orders.Set(n:lower(), CRUS, 1) end
Orders.Start("um a") Orders.Start("dois b")
eq(Orders.CloseAll(), 2, "so os ativos")
ok(T.popups[1].text:find("2"), "pergunta com o numero")
T.answer(false)
eq(select(2, Orders.Count()), 2, "nao: nada muda")
Orders.CloseAll()
T.answer(true)
eq(select(2, Orders.Count()), 0, "sim: fechou")
eq((Orders.Count()), 1, "o pedido fica")

-- prazo dos pedidos
Fresh()
ask("Velho Um", "x", {})
ask("Com Item", "x", {}) Orders.Set("com item", CRUS, 1)
ask("Escolhido Ja", "x", {}) Orders.Select("escolhido ja")
ask("Mouse Em", "x", {}) Orders.Hover("mouse em")
ask("Na Troca", "x", {}) W.trade = { open = true, key = "na troca" }
T.advance(500)
Orders.Get("com item").at = NS.Now()
ask("Convidado Agora", "x", {}).at = NS.Now() - 550
Orders.Get("convidado agora").invitedAt = NS.Now()
T.advance(140)
eq(Orders.Get("velho um"), nil, "passou de 10 min: some")
ok(Orders.Get("com item") and Orders.Get("escolhido ja") and Orders.Get("mouse em") and Orders.Get("na troca")
    and Orders.Get("convidado agora"), "com item, escolhido, embaixo do mouse, na troca e recem convidado ficam")
eq(Orders.List()[1].key, "na troca", "quem esta na troca fica no alto")
Orders.Hover(nil) W.trade = nil
NS.DB().svc.lifetime = 0
T.advance(5000)
ok(Orders.Get("mouse em"), "prazo 0: nunca some")

-- limite de 100
Fresh()
NS.DB().svc.lifetime = 0
for i = 1, 105 do
    ask("Cliente N" .. i, "x", {}, nil, { at = NS.Now() - 200 + i })
    if i == 1 then Orders.Set("cliente n1", CRUS, 1) end
end
eq((Orders.Count()), 100, "no maximo 100 pedidos")
ok(Orders.Get("cliente n1") and not Orders.Get("cliente n2") and Orders.Get("cliente n105"), "sai o mais velho sem item")

-- ordem
Fresh()
ask("Zeca A", "x", {}, nil, { at = NS.Now() - 5 })
ask("Ana B", "x", {}, nil, { at = NS.Now() - 9 })
Orders.Ensure("Meio C") Orders.Start("meio c")
eq(Orders.List()[1].key, "meio c", "ativo primeiro")
eq(Orders.List("pedido")[1].key, "zeca a", "mais novo primeiro")
NS.DB().svc.sort = "nome"
eq(Orders.List("pedido")[1].key, "ana b", "por nome")
NS.DB().svc.sort = "ultima_troca"
Orders.Receive("ana b", { [DUST] = 1 })
eq(Orders.List("pedido")[1].key, "ana b", "por ultima troca")
eq(#Orders.List({ text = "zec" }), 1, "filtro de texto")

-- alvo
Fresh()
eq(Orders.EnsureTarget(), nil, "cliente sem UnitIsPlayer: nada")
UnitIsPlayer = function() return W.isPlayer end
W.isPlayer = T.SECRET
eq(Orders.EnsureTarget(), nil, "alvo secreto")
W.isPlayer, W.target = true, "Alvo Bom"
eq(Orders.EnsureTarget().key, "alvo bom", "cria do alvo")
eq(Orders.Selected().key, "alvo bom", "e escolhe")
NS.RunSlash("pedido Nova Pessoa")
eq(Orders.Selected().key, "nova pessoa", "/enc pedido")

-- o grupo (ou a troca) so mostra "Ana": com duas Anas nenhuma e escolhida
Fresh()
local a1, a2 = Orders.Ensure("Ana Silva", "chat"), Orders.Ensure("Ana Souza", "chat")
W.group = { ["ana silva"] = true, ["ana souza"] = true }     -- Has compara pelo primeiro nome
NS.Group.Members = function() return { ana = "Ana" } end
NS.Emit("GRUPO")
ok(not a1.joined and not a2.joined, "ambiguo: ninguem entrou")
NS.Group.Members = function() return { ["ana souza"] = "Ana Souza" } end
W.group = { ["ana souza"] = true }
NS.Emit("GRUPO")
ok(a2.joined and not a1.joined, "nome inteiro decide")
NS.Group.Members, W.group = nil, {}
Fresh()
o = Orders.Ensure("Ana Silva", "manual") Orders.Start(o.key, "manual")
NS.Ledger.Add({ kind = "pagamento", src = "troca:1-1", key = "ana", name = "Ana", copper = 50000 })
eq(o.paid, 0, "ouro de uma Ana sem sobrenome nao vai pra Ana Silva")
NS.Ledger.Add({ kind = "pagamento", src = "troca:1-2", key = "ana silva", name = "Ana Silva", copper = 300 })
eq(o.paid, 300, "com o nome inteiro vai")

-- so o primeiro nome, depois o nome inteiro: pode ser outra Ana, nao junta
Fresh()
o = Orders.Ensure("Ana", "troca")
local silva = Orders.Ensure("Ana Silva", "grupo")
ok(silva ~= o and o.name == "Ana" and silva.name == "Ana Silva", "registros separados")
ok(Orders.Get("ana silva") == silva and Orders.Get("ana") == o, "cada um pela sua chave")
ok(Orders.Ensure("Ana Souza", "grupo") ~= o, "outra Ana nao cai no pedido dela")

-------------------------------------------------------------------------------
-- O que ele fala depois
-------------------------------------------------------------------------------
Fresh()
o = ask("Ana Silva", "stamina chest", { STAM }, set(STAM))
eq(Orders.Mention("Ana Silva", "stamina please", "sussurro"), false, "o que ja pediu nao e novidade")
T.printed = {}
Orders.Mention("Ana Silva", "and crusader", "sussurro")
eq(o.asked[1], CRUS, "citou outro")
eq(#T.printed, 1, "uma linha")
eq(count(o.items), 0, "sem autoAsked nada entra")
NS.DB().svc.autoAsked = true
for _, t in ipairs({ "how much for agility", "agility price", "not agility", "no agility pls", "I don't want agility",
    "I don\226\128\153t want agility", "cancel agility", "what does agility cost" }) do
    Orders.Mention("Ana Silva", t, "party")
    eq(count(o.items), 0, "nao entra: " .. t)
end
Orders.Mention("Ana Silva", "agility?", "party")
eq(count(o.items), 0, "sem certeza nao entra")
Orders.Mention("Ana Silva", "agility now, notebook", "party")
ok(o.items[AGI] and o.items[AGI].auto, "certo e afirmativo entra")
eq(Orders.Mention("Estranho Qualquer", "crusader", "say"), false, "quem nao esta na lista")
eq(Orders.Mention("Ana Silva", T.SECRET, "say"), false, "texto secreto")
W.learned[NOVO] = true
o.unlearned = { NOVO, 9999 }
NS.Emit("RECEITAS")
ok(o.ids[#o.ids] == NOVO and #o.unlearned == 1, "aprendi: passa a valer")

-------------------------------------------------------------------------------
-- Mensagens
-------------------------------------------------------------------------------
Fresh()
local function sent() local t = {} for _, x in ipairs(W.sent) do t[#t + 1] = x.key end W.sent, W.last = {}, W.sent return table.concat(t, " ") end
o = ask("Ana Silva", "boots and chest", { AGI }, set(AGI), { openSlots = set("boots", "chest", "2h") })
ok(Orders.Send("ana silva"), "recado")
eq(sent(), "greet", "sem livro salvo: so a saudacao")
eq(W.last[1].vars.ask, false, "ele ja disse o que quer")
ok(o.messaged, "marca que mandou")
NS.DB().msg = { greetBook = true }
W.book = "[Enchanting]"
Orders.Send("ana silva", "recado")
eq(sent(), "greet book", "com o livro")
eq(Orders.Send("ana silva", "pedido"), false, "pedido vazio")
Orders.Set("ana silva", AGI, 2)
Orders.Send("ana silva", "recado")
eq(sent(), "order mats partial closing", "pedido montado: manda o pedido")
eq(W.last[1].vars.order[1].count, 2, "quantidade")
eq(W.last[3].vars.missing, "chest, two-handed weapon", "o que nao cubro, em ingles, sem a bota")
W.templates.closing, W.templates.partial = "", ""
ok(Orders.Send("ana silva", "pedido"), "linha desligada nao atrapalha")
eq(sent(), "order mats", "so as ligadas")
Orders.Send("ana silva", "materiais")
eq(sent(), "mats", "nada chegou: lista inteira")
eq(Orders.Send("ana silva", "recebido"), false, "nada chegou ainda")
Orders.Receive("ana silva", { [DUST] = 4, [SHARD] = 1, [ESS] = 1 })
Orders.Send("ana silva", "materiais")
eq(sent(), "missing", "ja chegou algo: so o que falta")
local miss = {}
for _, r in ipairs(W.last[1].vars.missing) do miss[r.id] = r.count end
ok(miss[DUST] == 6 and miss[ESS] == 1, "faltam 6 e 1")
W.templates.missing = ""
Orders.Send("ana silva", "materiais")
eq(sent(), "mats", "mensagem de falta apagada: lista inteira")
W.templates.missing = nil
Orders.Send("ana silva", "recebido")
local text = W.sent[1].vars.received
ok(text:find("Greater") < text:find("Illusion") and text:find("Illusion") < text:find("Large"), "ordem alfabetica")
sent()
Orders.Receive("ana silva", { [DUST] = 6, [ESS] = 1 })
T.printed = {}
eq(Orders.Send("ana silva", "faltando"), false, "completo: nao manda")
eq(sent(), "", "nada saiu")
ok(T.printed[1]:find("Já está tudo aqui", 1, true), "e diz por que")
Orders.Receive("ana silva", { [99999] = 1 })
eq(Orders.Send("ana silva", "recebido"), false, "nome que nao carregou: nunca meia lista")
Orders.Send("ana silva", "encantos") Orders.Send("ana silva", "livro")
eq(sent(), "order book", "lista curta e livro")
eq(Orders.Send("ana silva", "xx"), false, "o que nao existe")
eq(Orders.Send("ninguem", "pedido"), false, "quem nao existe")
NS.Msg = nil
eq(Orders.Send("ana silva", "livro"), false, "sem o modulo de mensagens")

-------------------------------------------------------------------------------
-- /reload no meio do pedido, sumico longo, banco estragado
-------------------------------------------------------------------------------
Fresh()
o = ask("Ana Silva", "crusader", { CRUS }, set(CRUS))
Orders.Set("ana silva", CRUS, 2)
Orders.Receive("ana silva", { [SHARD] = 6 })
Orders.Done("ana silva", CRUS) Orders.Consume("ana silva", CRUS)
Orders.Start("ana silva", "manual")
Orders.AddCustom("ana silva", "capa")
Orders.Select("ana silva")
o.invitedAt = NS.Now()
W.group["ana silva"] = true
local number, lines = o.n, #o.log
Load()
o = Orders.Selected()
ok(o and o.key == "ana silva" and o.state == "ativo" and o.n == number, "reload: o pedido volta igual")
ok(o.items[CRUS].want == 2 and o.items[CRUS].done == 1 and o.seq[1] == CRUS, "quantidades")
ok(o.got[SHARD] == 6 and o.used[SHARD] == 4, "materiais")
ok(o.invitedAt and o.custom[1].text == "capa" and #o.log == lines, "convite, extra e diario")
ok(o.joined, "grupo lido na entrada")
NS.Emit("GRUPO")
eq(#o.log, lines, "e nao anota 'entrou' de novo")
eq(Orders.Ensure("Outro Cara").n, number + 1, "numero continua")
W.group = {}

T.advance(3600)
ask("Fulano Novo", "x", {})
T.server = T.server + 11 * 3600
Load()
ok(Orders.Get("ana silva"), "11 h: continua")
eq(Orders.Get("fulano novo"), nil, "pedido velho some na entrada")
T.server = T.server + 14 * 3600
Load()
eq(Orders.Get("ana silva"), nil, "mais de 12 h parado: arquivado")
eq(Orders.History()[1].why, "sessão encerrada", "com o motivo")
eq(#W.sent, 0, "sem obrigado pra quem foi embora ha horas")

-- cada campo com cada tipo errado
local JUNK = { "x", 5, -3, true, false, 0 / 0, 1 / 0, { 1, "a", { {} } }, { x = { want = "a" } } }
Fresh()
o = ask("Ana Silva", "crusader", { CRUS }, set(CRUS))
Orders.Set("ana silva", CRUS, 1)
Orders.Receive("ana silva", { [SHARD] = 1 })
Orders.Done("ana silva", CRUS)
Orders.Ensure("Beto Lima") Orders.Set("beto lima", CRUS, 1) Orders.Done("beto lima", CRUS) Orders.Close("beto lima")
local goodDB, goodChar = Copy(EncantadorDB), Copy(EncantadorCharDB)
local function Use()
    for _, x in ipairs(Orders.List()) do
        Orders.Progress(x) Orders.Mats(x.key) Orders.Add(x.key, STAM) Orders.Receive(x.key, { [DUST] = 1 })
        Orders.Consume(x.key, STAM) Orders.ToggleDone(x.key, CRUS) Orders.Send(x.key, "pedido") Orders.AddRequested(x.key)
        Orders.AddCustom(x.key, "y") Orders.Note(x.key, { k = "nota", text = "z" })
    end
    Orders.Count() Orders.Selected() Orders.Held(DUST) Orders.Find("Ana")
    ask("Ana Silva", "outra coisa", { AGI })
    NS.Emit("GRUPO") NS.Emit("RECEITAS")
    for _, h in ipairs(Orders.History("")) do Orders.Progress(h) end
    NS.Stats.Enchants("tudo") NS.Stats.Customers(7) NS.Stats.Days(3) NS.Stats.Orders(CRUS)
    NS.Log.Add("party", "Ana Silva", "oi") NS.Log.List("ana silva") NS.Log.CleanIdle()
    NS.Ledger.Add({ key = "ana silva", copper = 5 })
    for _, x in ipairs(Orders.List()) do Orders.Close(x.key) end
    T.advance(31)
end
local fields = 0
for field in pairs(goodChar.pedidos.open["ana silva"]) do
    for _, junk in ipairs(JUNK) do
        EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
        Load(function(_, char) char.pedidos.open["ana silva"][field] = Copy(junk) end)
        assert(Orders.Get("ana silva"), "sumiu com " .. field)
        Use()
        fields = fields + 1
    end
end
ok(fields > 200, "todo campo do pedido aguenta tipo errado")
T.noErrors("pedido com campo estragado")
for field in pairs(goodDB.historico.orders[1]) do
    for _, junk in ipairs(JUNK) do
        EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
        Load(function(db) db.historico.orders[1][field] = Copy(junk) end)
        Use()
    end
end
T.noErrors("historico com campo estragado")
for _, junk in ipairs(JUNK) do
    for _, path in ipairs({ "pedidos", "conversas", "sessao" }) do
        EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
        Load(function(_, char) char[path] = Copy(junk) end)
        Use()
        for key in pairs(goodChar[path]) do
            EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
            Load(function(_, char) char[path][key] = Copy(junk) end)
            Use()
        end
    end
    for _, path in ipairs({ "historico", "svc", "log", "ledger", "msgPag" }) do
        EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
        Load(function(db) db[path] = Copy(junk) end)
        Use()
        for key in pairs(goodDB[path]) do
            EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
            Load(function(db) db[path][key] = Copy(junk) end)
            Use()
        end
    end
end
T.noErrors("secoes estragadas")
EncantadorDB, EncantadorCharDB = Copy(goodDB), Copy(goodChar)
Load(function(db, char)
    char.pedidos.open[7], char.pedidos.open["lixo"] = { name = "sete" }, "texto"
    char.pedidos.open["ana silva"].n = 0
    db.historico.orders = { [1] = db.historico.orders[1], [5] = Copy(db.historico.orders[1]), x = {}, [3] = "nada" }
    db.historico.n = 0
    db.ledger.log = { { kind = "pagamento", copper = 5, id = 1, t = 1, order = 40, key = "zz" } }
end)
eq(#Orders.List(), 1, "so o registro bom fica")
eq(#Orders.History(), 2, "lista com buraco vira lista")
ok(Orders.History()[1].n ~= Orders.History()[2].n, "numero repetido e trocado")
ok(Orders.Get("ana silva").n > 40, "numero novo nunca herda pagamento antigo")

-- limites do diario e do historico
Fresh()
Orders.Ensure("Ana Silva")
for i = 1, 260 do Orders.Note("ana silva", { k = "nota", text = "n" .. i }) end
o = Orders.Get("ana silva")
ok(#o.log == 200 and o.log[200].text == "n260", "diario: 200 mais novos")
eq(Orders.Note("ana silva", { k = "invento", text = "?" }).k, "nota", "tipo desconhecido vira nota")
eq(Orders.Note("ana silva", "x"), nil, "nota que nao e tabela")
Load(function(db)
    for i = 1, 2005 do
        db.historico.orders[i] = { n = i, key = "c" .. i % 50, name = "C" .. i % 50, char = "azr teste", closed = T.server - 3000 + i,
            at = T.server - 3000, paid = 100, items = { [CRUS] = { want = 1, done = 1 } } }
    end
    db.historico.n = 2005
end)
eq(#Orders.History(), 2000, "historico: 2000")
eq(Orders.History()[1].n, 2005, "ficam os novos")
Orders.Set("ana silva", CRUS, 1) Orders.Done("ana silva", CRUS) Orders.Close("ana silva")
ok(#Orders.History() == 2000 and Orders.History()[1].key == "ana silva", "entra um, sai o mais velho")

-------------------------------------------------------------------------------
-- Numeros
-------------------------------------------------------------------------------
local Stats = NS.Stats
eq(Stats.Enchants("tudo")[1].times, 2000, "completa sozinho o que o segundo plano nao fez")
T.advance(10)
Fresh()
Stats = NS.Stats
local function job(name, items, gold)
    Orders.Ensure(name) Orders.Start(name:lower())
    for id, n in pairs(items) do
        Orders.Set(name:lower(), id, n) Orders.Done(name:lower(), id, n) Orders.Consume(name:lower(), id, n)
    end
    if gold then NS.Ledger.Add({ kind = "pagamento", key = name:lower(), name = name, copper = gold, src = "troca" }) end
    return select(2, Orders.Close(name:lower()))
end
job("Ana Silva", { [CRUS] = 2 }, 1000)
local mixed = job("Beto Lima", { [CRUS] = 1, [STAM] = 5 }, 9000)
job("Caio Reis", { [AGI] = 1 })
local rows, totals = Stats.Enchants("hoje")
eq(rows[1].id, STAM, "mais vezes primeiro")
ok(rows[1].mixed and rows[1].gold == 0, "so em pedido misturado: sem ouro")
eq(rows[2].id, CRUS, "depois o cruzado")
ok(rows[2].times == 3 and rows[2].gold == 1000 and rows[2].each == 500 and rows[2].orders == 2, "ouro so do pedido de um tipo")
ok(totals.orders == 3 and totals.times == 9 and totals.gold == 10000 and totals.credited == 1000, "totais")
local list = Stats.Orders(CRUS)
ok(list[1].name == "Ana Silva" and list[2].mixed and list[2].gold == 0, "pedidos do encanto: misturado no fim")
local who = Stats.Customers("tudo")
ok(who[1].key == "beto lima" and who[1].gold == 9000 and who[1].orders == 1 and who[1].times == 6, "clientes por ouro")
local days = Stats.Days(3)
ok(#days == 3 and days[1].gold == 10000 and days[1].casts == 9 and days[2].casts == 0, "dias")
local before = NS.Ledger.Total("conta")
Orders.DeleteHistory(mixed.n)
eq(NS.Ledger.Total("conta"), before, "apagar pedido nao mexe no caixa")
eq(#Stats.Enchants("hoje"), 2, "mas sai dos numeros")
eq(Stats.Customers("tudo")[1].gold, 9000, "e o cliente continua com o que pagou")
T.server = T.server + 40 * 86400
eq(#Stats.Enchants("30dias"), 0, "fora do periodo")
eq(#Stats.Enchants("tudo"), 2, "tudo")
eq(#Stats.Days("x"), 7, "argumento ruim")

-------------------------------------------------------------------------------
-- Conversa
-------------------------------------------------------------------------------
Fresh()
local Log = NS.Log
ok(Log.Add("whisper", "Estranho Um", "hi |Hitem:1|h[X]|h"), "sussurro de qualquer um")
ok(Log.Add("whisper", "Azr", "answer", "Estranho Um"), "o meu, mesmo com so o primeiro nome do autor")
ok(Log.List("estranho um")[1].mine and #Log.List("Estranho Um") == 2, "dos dois lados, mais novo primeiro")
eq(Log.List()[2].text, "hi |Hitem:1|h[X]|h", "link guardado")
eq(Log.Add("say", "Estranho Um", "lf ench"), false, "fala publica de quem nao tem pedido")
ask("Ana Silva", "x", {}) ask("Beto Lima", "x", {})
ok(Log.Add("channel", "Ana Silva", "lf ench"), "de cliente fica")
eq(Log.Add("say", "Azr Teste", "enchants here"), false, "meu anuncio nao")
W.group = { ["ana silva"] = true, ["beto lima"] = true }
local n = #Log.List()
ok(Log.Add("party", "Azr Teste", "open trade"), "minha fala no grupo")
eq(#Log.List(), n + 1, "uma vez em Todos")
eq(Log.List("ana silva")[1].text, "open trade", "e na conversa da Ana")
eq(Log.List("beto lima")[1].text, "open trade", "e na do Beto")
Log.Clear("ana silva")
eq(#Log.List("ana silva"), 0, "limpou a Ana")
eq(#Log.List("beto lima"), 1, "a do Beto fica")
eq(Log.CleanIdle(), 2, "sai a conversa de quem nao tem pedido")
eq(#Log.List(), 1, "fica a de quem tem")
Orders.Close("beto lima")
eq(#Log.List(), 0, "ultima pessoa saiu: a linha sai")
for i = 1, 100 do Log.Add("whisper", "Ana Silva", "m" .. i) end
ok(#Log.List("ana silva") == 80 and Log.List("ana silva")[80].text == "m21", "80 por jogador")
NS.DB().log.max = 100
for i = 1, 60 do Log.Add("whisper", "Pessoa " .. i, "x") end
eq(#Log.List(), 100, "limite total")
eq(Log.Add("whisper", T.SECRET, "x"), false, "autor secreto")
eq(Log.Add("whisper", "Ana", T.SECRET), false, "texto secreto")
eq(Log.Add("nada", "Ana", "x"), false, "tipo desconhecido")
NS.DB().log.on = false
eq(Log.Add("whisper", "Ana Silva", "x"), false, "desligado")
NS.DB().log.on = true
Load()
eq(#NS.Log.List(), 100, "/reload guarda")
T.fire("PLAYER_ENTERING_WORLD", true, false)
eq(#NS.Log.List(), 0, "entrada nova limpa")
NS.DB().log.keep = true
NS.Log.Add("whisper", "Ana Silva", "fica")
T.fire("PLAYER_ENTERING_WORLD", true, false)
eq(#NS.Log.List(), 1, "com 'guardar', fica")
Load(function(_, char) char.conversas.lines = { { text = "ok", key = "a", with = 5 }, 7, { key = "b" }, { text = 5, key = "c" }, [9] = { text = "z", mine = true, with = { "d", 4 }, t = "x" } } end)
eq(#NS.Log.List(), 2, "linhas estragadas saem, o resto fica")
eq(#NS.Log.List("d"), 1, "a do grupo continua ligada")

T.done("orders")
