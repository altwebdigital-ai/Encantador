-- Janela de troca: quem, itens, ouro, encanto no quadro 7, e o que so vale
-- quando o jogo diz que a troca terminou.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- Janela de troca de mentira
-------------------------------------------------------------------------------
ERR_TRADE_COMPLETE, ERR_TRADE_CANCELLED = "Trade complete.", "Trade cancelled."
ERR_TRADE_BAG_FULL = "Trade failed, your bags are full."
local W = { mine = {}, theirs = {}, myGold = 0, hisGold = 0 }
function GetTradePlayerItemLink(i) return W.mine[i] and W.mine[i].link end
function GetTradeTargetItemLink(i) return W.theirs[i] and W.theirs[i].link end
function GetTradePlayerItemInfo(i)
    local s = W.mine[i]
    if s then return s.name, 1, s.count or 1, 2, s.enchant end
end
function GetTradeTargetItemInfo(i)
    local s = W.theirs[i]
    if s then return s.name, 1, s.count or 1, 2, true, s.enchant end
end
function GetPlayerTradeMoney() return W.myGold end
function GetTargetTradeMoney() return W.hisGold end
local inGroup = false
function IsInGroup() return inGroup end
local worn = {}
function GetInventoryItemLink(_, slot) return worn[slot] end

local DUST, ESS, SHARD, ORB, BREAD = 16204, 16203, 14344, 12811, 4540
T.item(DUST, { name = "Illusion Dust", classID = 7, bind = 0 }) T.item(ESS, { name = "Greater Eternal Essence", classID = 7 })
T.item(SHARD, { name = "Large Brilliant Shard", classID = 7 }) T.item(ORB, { name = "Bound Orb", classID = 7, bind = 1 })
T.item(BREAD, { name = "Bread", classID = 0 })
T.item(501, { name = "Axe", classID = 2, equipLoc = "INVTYPE_WEAPON" })
T.item(502, { name = "Robe", classID = 4, equipLoc = "INVTYPE_ROBE" })
T.item(503, { name = "Trinket", classID = 4, equipLoc = "INVTYPE_TRINKET" })
T.item(504, { name = "Shield", classID = 4, equipLoc = "INVTYPE_SHIELD" })
local function gear(id, ench)
    return "|cff1eff00|Hitem:" .. id .. ":" .. (ench or "") .. "::::::60:::::|h[" .. T.items[id].name .. "]|h|r"
end

local CRUSADER, FIERY, CHEST, BOP = 20034, 13898, 20025, 20099
EncantadorCharDB = { prof = { recipes = {
    [CRUSADER] = { name = "Enchant Weapon - Crusader", reagents = { { id = SHARD, count = 4 }, { id = DUST, count = 2 } } },
    [FIERY] = { name = "Enchant Weapon - Fiery Weapon", reagents = { { id = DUST, count = 1 } } },
    [CHEST] = { name = "Enchant Chest - Greater Stats", reagents = { { id = DUST, count = 15 } } },
    [BOP] = { name = "Enchant Weapon - Bound Power", reagents = { { id = ORB, count = 1 } } },
} } }
-- opcoes estragadas: voltam ao padrao sem erro
EncantadorDB = { trade = { count = "oito", useMine = 3, expense = {}, bar = "x" }, svc = 5 }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Vocab.lua", "Prices.lua", "Bags.lua", "Prof.lua", "Svc/Trade.lua" })
local Trade = NS.Trade

-------------------------------------------------------------------------------
-- Vizinhos de mentira, com as formas da spec
-------------------------------------------------------------------------------
local partner = "Ana Maria"
NS.People = {
    Key = function(n) return n and n:lower() end,
    UnitFull = function() return partner end,
    Ignored = function() return false end,
}
local O = { open = {}, started = {}, done = {}, consumed = {}, notes = {}, ensured = 0 }
local function held(o, id) return math.max(0, (o.got[id] or 0) - (o.used[id] or 0) - (o.out[id] or 0)) end
local function newOrder(name, state)
    local o = { key = name:lower(), name = name, n = 7, state = state or "pedido", items = {}, got = {}, used = {}, out = {} }
    O.open[o.key] = o
    return o
end
NS.Orders = {
    Get = function(k) return O.open[k] end,
    Find = function(n) return O.open[n:lower()] end,
    Ensure = function(n) O.ensured = O.ensured + 1 return O.open[n:lower()] or newOrder(n) end,
    Start = function(k) O.started[#O.started + 1] = k O.open[k].state = "ativo" end,
    Add = function(k, id, d) local it = O.open[k].items[id] or { want = 0, done = 0 } it.want = it.want + d O.open[k].items[id] = it end,
    Set = function(k, id, w) if w <= 0 then O.open[k].items[id] = nil else O.open[k].items[id].want = w end end,
    Done = function(k, id, n)
        O.done[#O.done + 1] = { k, id, n }
        local it = O.open[k].items[id] or { want = n, done = 0 }
        it.done = math.min(it.want, it.done + n) O.open[k].items[id] = it
    end,
    Consume = function(k, id, n)
        O.consumed[#O.consumed + 1] = { k, id, n }
        local o, mine = O.open[k], {}
        for _, r in ipairs(NS.Prof.Get(id).reagents) do
            local use = math.min(held(o, r.id), r.count * n)
            o.used[r.id] = (o.used[r.id] or 0) + use
            if r.count * n > use then mine[r.id] = r.count * n - use end
        end
        return mine
    end,
    Receive = function(k, items) local o = O.open[k] for id, n in pairs(items) do o.got[id] = (o.got[id] or 0) + n end end,
    Note = function(k, e)
        O.notes[#O.notes + 1] = e
        if e.k == "saida" then
            local o = O.open[k]
            for id, n in pairs(e.items) do o.out[id] = (o.out[id] or 0) + math.min(n, held(o, id)) end
        end
    end,
    Held = function(id, except)
        local n = 0
        for k, o in pairs(O.open) do if k ~= except and o.state == "ativo" then n = n + held(o, id) end end
        return n
    end,
    Mats = function(k)
        local need, list, o = {}, {}, O.open[k]
        for id, it in pairs(o.items) do
            for _, r in ipairs(NS.Prof.Get(id).reagents) do need[r.id] = (need[r.id] or 0) + (it.want - it.done) * r.count end
        end
        for id, n in pairs(need) do list[#list + 1] = { id = id, need = n, got = held(o, id), missing = math.max(0, n - held(o, id)) } end
        table.sort(list, function(a, b) return a.id < b.id end)
        return { list = list, extras = {}, complete = #list == 0 }
    end,
}
local paid, served = {}, 0
NS.Ledger = { Add = function(p) paid[#paid + 1] = p return #paid end, Served = function() served = served + 1 end }
local sent, sendOk = {}, true
NS.Msg = {
    Send = function(key, target, vars, opts) sent[#sent + 1] = { key, target, vars, opts } return sendOk, not sendOk and "chat bloqueado" or nil end,
    Mats = function(list) local p = {} for i, m in ipairs(list) do p[i] = m.count .. "x" .. m.id end return table.concat(p, ",") end,
}
local working = true
NS.Chat = { Working = function() return working end }
local cues = {}
NS.Sound = { Play = function(c) cues[#cues + 1] = c end }
local signals, lastState = 0, nil
NS.Listen("TROCA", function(_, s) signals = signals + 1 lastState = s end)

-------------------------------------------------------------------------------
-- Gestos
-------------------------------------------------------------------------------
local function show() W.mine, W.theirs, W.myGold, W.hisGold = {}, {}, 0, 0 T.fire("TRADE_SHOW") end
local function his(i, id, n, opt)
    W.theirs[i] = id and { link = opt and opt.link or T.items[id].link, name = T.items[id].name, count = n, enchant = opt and opt.enchant } or nil
    T.fire("TRADE_TARGET_ITEM_CHANGED", i)
end
local function my(i, id, n)
    W.mine[i] = id and { link = T.items[id].link, name = T.items[id].name, count = n } or nil
    T.fire("TRADE_PLAYER_ITEM_CHANGED", i)
end
local function gold(hisG, myG) W.hisGold, W.myGold = hisG or 0, myG or 0 T.fire("TRADE_MONEY_CHANGED") end
local function accept(a, b) T.fire("TRADE_ACCEPT_UPDATE", a, b) end
local function empty()
    for i = 1, 7 do
        if W.theirs[i] then his(i, nil) end
        if W.mine[i] then my(i, nil) end
    end
    gold(0, 0)
end
local function closed() T.fire("TRADE_CLOSED") end
local function complete() T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE) end
local function cancelled() T.fire("UI_INFO_MESSAGE", 2, ERR_TRADE_CANCELLED) end
local guid = 0
local function cast(id, opt)
    guid = guid + 1
    local g = opt and opt.guid or ("Cast-" .. guid)
    if not (opt and opt.instant) then T.fire("UNIT_SPELLCAST_START", "player", g, id) end
    if opt and opt.during then opt.during() end
    T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, id)
    return g
end
local function reset()
    T.advance(10)
    O.open, O.started, O.done, O.consumed, O.notes, O.ensured = {}, {}, {}, {}, {}, 0
    paid, served, sent, cues = {}, 0, {}, {}
    T.bags, T.printed = {}, {}
    T.fire("BAG_UPDATE_DELAYED") T.advance(0.2)
end
local function entry(list, id) for i, e in ipairs(list) do if e.id == id then return e, i end end end
local function printed(pt) for _, l in ipairs(T.printed) do if l:find(pt, 1, true) then return true end end return false end
local function put(slot, id, n) T.put(0, slot, id, { count = n }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) end

-------------------------------------------------------------------------------
-- Opcoes, estado vazio
-------------------------------------------------------------------------------
eq(NS.DB().trade.count, 8, "opcao estragada volta ao padrao")
eq(NS.DB().trade.useMine, false, "useMine padrao")
local s = Trade.State()
eq(s.open, false, "fechada") eq(s.slot7.state, "vazio", "sem peca") eq(#Trade.Enchants(), 0, "sem barra")
-- mensagem de conclusao sem troca nossa: ignorada
complete()
eq(#paid, 0, "conclusao sem troca nossa") eq(#O.done, 0, "nada feito")
T.fire("TRADE_ACCEPT_UPDATE", 1, 1) T.fire("TRADE_CLOSED") T.fire("TRADE_MONEY_CHANGED")
eq(Trade.State().open, false, "eventos soltos nao abrem troca")

-------------------------------------------------------------------------------
-- Aceite, fecha, quadros esvaziam, conclui: registro inteiro
-------------------------------------------------------------------------------
reset() show()
s = Trade.State()
eq(s.open, true, "aberta") eq(s.name, "Ana Maria", "nome inteiro") eq(s.key, "ana maria", "chave")
eq(O.ensured, 1, "pedido criado") eq(O.open["ana maria"].state, "pedido", "ainda nao ativo") eq(cues[1], "troca", "som")
his(1, DUST, 5) his(2, DUST, 3) his(3, SHARD, 4) my(1, BREAD, 2) gold(50000)
s = Trade.State()
eq(#s.theirs.items, 3, "itens dele") eq(s.theirs.copper, 50000, "ouro dele") eq(s.mine.items[1].count, 2, "meu pao")
accept(1, 0) eq(Trade.State().accepted.mine, true, "so eu aceitei") eq(Trade.State().locked, false, "sem trava")
accept(1, 1) eq(Trade.State().locked, true, "os dois: trava")
eq(#paid, 0, "aceite nao e pagamento")
closed() empty()
eq(#paid, 0, "fechar nao e pagamento")
complete()
eq(#paid, 1, "um pagamento") eq(paid[1].copper, 50000, "valor") eq(paid[1].kind, "pagamento", "tipo")
eq(paid[1].theirs[DUST], 8, "pilhas somadas") eq(paid[1].key, "ana maria", "de quem") ok(paid[1].src:find("^troca:"), "src unico")
local o = O.open["ana maria"]
eq(o.got[DUST], 8, "po recebido") eq(o.got[SHARD], 4, "estilhaco recebido")
eq(#O.started, 1, "deu material: pedido ativo")
eq(O.notes[1].k, "saida", "o que eu dei") eq(O.notes[1].items[BREAD], 2, "pao") eq(o.out[BREAD], 0, "pao nunca foi dele")
complete() complete()
eq(#paid, 1, "mensagem repetida nao paga de novo") eq(o.got[DUST], 8, "nem soma material")
T.advance(5) eq(#paid, 1, "nem a conferencia pelas bolsas")

-- fecha esvaziando ANTES de TRADE_CLOSED, com o aceite ja desfeito
reset() show() his(1, DUST, 5) gold(10000) accept(1, 1)
accept(0, 0) empty() closed() T.advance(0.5) complete()
eq(#paid, 1, "conclui 0,5 s depois de fechar: conta uma vez") eq(paid[1].copper, 10000, "ouro do acordo")
eq(O.open["ana maria"].got[DUST], 5, "itens do acordo")

-- cliente lento: esvazia bem antes de TRADE_CLOSED, e o acordo ainda vale
reset() show() his(1, DUST, 5) gold(10000) accept(1, 1) empty() T.advance(0.7) closed() complete()
eq(paid[1] and paid[1].copper, 10000, "acordo vale mesmo esvaziando antes") eq(O.open["ana maria"].got[DUST], 5, "com os itens")

-- so o meu aceite foi avisado (ele aceitou por ultimo)
reset() show() gold(20000) accept(1, 0) closed() empty() complete()
eq(paid[1] and paid[1].copper, 20000, "vale o ultimo aceite visto")

-- nenhum aceite avisado: vale o ultimo cheio
reset() show() his(1, DUST, 2) gold(700) empty() closed() complete()
eq(paid[1] and paid[1].copper, 700, "sem aceite: ultimo cheio") eq(O.open["ana maria"].got[DUST], 2, "itens do ultimo cheio")

-- mensagem ANTES de TRADE_CLOSED
reset() show() gold(300) accept(1, 1) complete()
eq(#paid, 1, "antes de fechar") eq(Trade.State().open, false, "ja acabou")
empty() closed() complete() T.advance(4)
eq(#paid, 1, "e so uma vez")

-------------------------------------------------------------------------------
-- O cliente muda o ouro no meio
-------------------------------------------------------------------------------
reset() show() gold(50000) accept(0, 1) accept(0, 0) gold(10000) accept(1, 1) closed() empty() complete()
eq(#paid, 1, "um pagamento") eq(paid[1].copper, 10000, "vale o ouro do ultimo aceite, nao o maior")
-- baixou sem o jogo avisar que o aceite caiu, e a janela seguiu aberta
reset() show() gold(50000) accept(0, 1) gold(10000) T.advance(1.2) closed() complete()
eq(paid[1].copper, 10000, "mudanca sem aviso tambem vale")
-- subiu com o aceite de pe
reset() show() gold(100) accept(0, 1) gold(900) closed() complete()
eq(paid[1].copper, 900, "aumento entra no acordo")
-- aceitou, desistiu, trocou tudo, aceitou de novo
reset() show() his(1, DUST, 5) accept(1, 1) accept(0, 0) his(1, SHARD, 1) accept(1, 1) closed() empty() complete()
o = O.open["ana maria"]
eq(o.got[DUST], nil, "o que saiu nao conta") eq(o.got[SHARD], 1, "o que ficou conta")

-------------------------------------------------------------------------------
-- Cancelada, bolsa cheia
-------------------------------------------------------------------------------
reset() show() his(1, DUST, 5) gold(50000) accept(1, 1) closed() empty() cancelled() T.advance(4) complete()
eq(#paid, 0, "cancelada nao paga") eq(O.open["ana maria"].got[DUST], nil, "cancelada nao da material") eq(#O.started, 0, "nem comeca pedido")
reset() T.money = 5000000 show() gold(50000) accept(1, 1) closed() T.advance(4)
eq(#paid, 0, "sem mensagem e sem mudanca: descarta")
reset() show() his(7, 501, 1) cast(CRUSADER) gold(50000) accept(1, 1)
T.fire("UI_ERROR_MESSAGE", 3, ERR_TRADE_BAG_FULL)
eq(#paid, 0, "bolsa cheia: nada") eq(#O.done, 0, "nem encanto")
accept(1, 1) closed() complete()
eq(#paid, 1, "arrumou a bolsa e concluiu") eq(#O.done, 1, "encanto que seguia no quadro conta uma vez")

-------------------------------------------------------------------------------
-- A mensagem nao veio: as bolsas confirmam
-------------------------------------------------------------------------------
reset() put(1, DUST, 10) T.money = 1000000
show() his(1, DUST, 5) gold(50000) accept(1, 1) closed() empty()
T.money = 1050000 put(1, DUST, 15) T.advance(4)
eq(#paid, 1, "confirmado pelas bolsas") eq(O.notes[#O.notes].text, "confirmado pelas bolsas", "marca no diario")
complete() eq(#paid, 1, "mensagem atrasada demais nao repete")
reset() put(1, DUST, 10) T.money = 1000000
show() his(1, DUST, 5) gold(50000) accept(1, 1) closed()
T.money = 1050000 T.advance(4)
eq(#paid, 0, "so o ouro bateu: descarta")
-- so encanto: o material gasto e a prova
reset() put(1, DUST, 10) T.money = 1000000
show() his(7, 501, 1) cast(FIERY) accept(1, 1) closed() T.advance(4)
eq(#O.done, 0, "encanto sem prova: descarta")
show() his(7, 501, 1) cast(FIERY) accept(1, 1) closed() put(1, DUST, 9) T.advance(4)
eq(#O.done, 1, "o po gasto prova o encanto")

-------------------------------------------------------------------------------
-- Encanto no quadro 7
-------------------------------------------------------------------------------
reset() show()
newOrder("Ana Maria", "ativo").items[CRUSADER] = { want = 2, done = 0 }
O.open["ana maria"].got = { [SHARD] = 4 }
NS.Prof.SetLimit(CRUSADER, 3)
his(7, 501, 1, { link = gear(501) })
local g = cast(CRUSADER)
eq(Trade.State().casts[CRUSADER], 1, "lancamento visto") eq(#O.done, 0, "ainda nao vale")
T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, CRUSADER)
eq(Trade.Cast(CRUSADER, g), false, "o mesmo castGUID conta uma vez") eq(Trade.State().casts[CRUSADER], 1, "segue um")
his(7, 501, 1, { link = gear(501, 1900), enchant = "Crusader" })
eq(Trade.State().casts[CRUSADER], 1, "a peca com o encanto novo e a mesma") eq(Trade.State().slot7.enchanted, "Crusader", "texto do encanto")
gold(30000) accept(1, 1) closed() empty() complete()
eq(#O.done, 1, "feito uma vez") eq(O.done[1][2], CRUSADER, "qual") eq(O.done[1][3], 1, "quantos")
eq(O.open["ana maria"].items[CRUSADER].done, 1, "1 de 2") eq(#O.consumed, 1, "material gasto")
eq(NS.Prof.Limit(CRUSADER), 2, "limite desce") eq(served, 1, "atendido")
eq(paid[1].casts[CRUSADER], 1, "encanto no pagamento") eq(paid[1].mine[DUST], 2, "o po foi meu") eq(paid[1].mine[SHARD], nil, "o estilhaco foi dele")
-- o jogo solta o feitico de novo ao concluir: nao conta em dobro
cast(CRUSADER, { instant = true }) eq(#O.done, 1, "eco do fim da troca nao repete")
NS.Prof.SetLimit(CRUSADER, nil)

-- encantou e cancelou
reset() show() newOrder("Ana Maria", "ativo").items[CRUSADER] = { want = 1, done = 0 }
his(7, 501, 1) cast(CRUSADER) accept(1, 1) closed() cancelled() T.advance(4)
eq(#O.done, 0, "cancelou: nao foi feito") eq(#O.consumed, 0, "nem gastou")
-- a peca saiu do quadro depois do encanto
reset() show() his(7, 501, 1) cast(CRUSADER) his(7, nil) T.advance(0.2) his(7, 501, 1) accept(1, 1) closed() complete()
eq(#O.done, 0, "tirou a peca: o jogo esqueceu o encanto")
-- outro encanto na mesma peca toma o lugar
reset() show() his(7, 501, 1) cast(FIERY) cast(CRUSADER) accept(1, 1) closed() complete()
eq(#O.done, 1, "um encanto por peca") eq(O.done[1][2], CRUSADER, "o ultimo")
-- peca trocada durante o lancamento
reset() show() his(7, 501, 1) cast(CRUSADER, { during = function() his(7, nil) his(7, 502, 1) end })
eq(next(Trade.State().casts), nil, "lancado em outra peca: nao conta")
-- receita que nao serve, feitico que nao e receita, outra unidade, segredos
his(7, 502, 1) cast(CRUSADER) cast(12345) T.fire("UNIT_SPELLCAST_SUCCEEDED", "target", "x", CHEST)
T.fire("UNIT_SPELLCAST_SUCCEEDED", T.SECRET, "x", CHEST) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", T.SECRET)
eq(next(Trade.State().casts), nil, "nada disso conta")
-- encanto em item MEU com a troca aberta
reset() worn[16] = gear(501) show() his(7, 501, 1)
cast(CRUSADER) worn[16] = gear(501, 1900) T.advance(1)
eq(next(Trade.State().casts), nil, "caiu na minha arma: nao e do cliente")
cast(CRUSADER) worn[16] = gear(501, 803) accept(1, 1) closed() complete()
eq(#O.done, 0, "nem concluindo na mesma hora") worn = {}
-- o Apply diz de quem e
reset() show() his(7, 501, 1)
NS.Apply = { KindOf = function() return "proprio" end }
cast(CRUSADER) eq(next(Trade.State().casts), nil, "item proprio pelo Apply")
NS.Apply = { KindOf = function() return "troca" end }
cast(CRUSADER) eq(next(Trade.State().casts), nil, "do Apply: quem conta e ele")
ok(Trade.Cast(CRUSADER, "apply-1", Trade.State().slot7.stamp), "e conta aqui") eq(Trade.State().casts[CRUSADER], 1, "contado")
eq(Trade.Cast(CRUSADER, "apply-2", 1), false, "peca antiga: recusa")
NS.Apply = nil
-- sucesso que chega depois da mensagem (ate 3 s), uma vez
reset() show() his(7, 501, 1) local stamp = Trade.State().slot7.stamp
T.fire("UNIT_SPELLCAST_START", "player", "late", CRUSADER) accept(1, 1) complete() closed()
eq(#O.done, 0, "ainda nao")
T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "late", CRUSADER) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "late", CRUSADER)
eq(#O.done, 1, "encanto atrasado entra uma vez") eq(Trade.Cast(CRUSADER, "late2", stamp), false, "e so uma")
reset() show() his(7, 501, 1) accept(1, 1) complete() closed() cast(CRUSADER)
eq(#O.done, 0, "feitico comecado depois da troca nao e dela")
reset() show() his(7, 501, 1) accept(1, 1) complete() closed() T.advance(3.5) cast(CRUSADER, { instant = true })
eq(#O.done, 0, "tarde demais")

-------------------------------------------------------------------------------
-- Barra: o que da pra fazer
-------------------------------------------------------------------------------
reset() show() his(7, 501, 1)
eq(Trade.State().slot7.state, "ok", "peca que serve")
local list = Trade.Enchants()
eq(entry(list, CHEST), nil, "peito nao entra numa arma")
eq(entry(list, CRUSADER).state, "falta_cliente", "nada em lugar nenhum: ele deve")
his(1, DUST, 2) his(2, SHARD, 4)
local e = entry(Trade.Enchants(), CRUSADER)
eq(e.state, "falta_bolsa", "so na janela: ainda nao e meu") eq(e.tip, "aceite a troca dos materiais primeiro", "dica") eq(e.missing[1].from, "bolsa", "de quem falta")
put(1, DUST, 20) put(2, SHARD, 20)
eq(entry(Trade.Enchants(), CRUSADER).state, "pronto", "oferta + minhas bolsas") eq(entry(Trade.Enchants(), CRUSADER).group, "pronto", "grupo")
his(1, nil) his(2, nil)
eq(entry(Trade.Enchants(), CRUSADER).state, "falta_cliente", "material meu nao paga o dele")
NS.DB().trade.useMine = true
eq(entry(Trade.Enchants(), CRUSADER).state, "pronto", "usar meus materiais")
-- po reservado de outro cliente
local bia = newOrder("Bia Souza", "ativo") bia.got[SHARD] = 18
eq(entry(Trade.Enchants(), CRUSADER).state, "falta_cliente", "o estilhaco da Bia nao e pra Ana") eq(entry(Trade.Enchants(), CRUSADER).missing[1].have, 2, "sobram 2")
NS.DB().trade.useMine = false O.open["bia souza"] = nil
O.open["ana maria"].got = { [SHARD] = 4, [DUST] = 2 }
eq(entry(Trade.Enchants(), CRUSADER).state, "pronto", "material que ela ja deu")
eq(entry(Trade.Enchants(), BOP).state, "falta_bolsa", "material preso a alma e sempre meu")
put(3, ORB, 1) eq(entry(Trade.Enchants(), BOP).state, "pronto", "com o orbe na bolsa")
-- ordem, limite, oculta
O.open["ana maria"].items[FIERY] = { want = 1, done = 0 }
eq(Trade.Enchants()[1].id, FIERY, "pedido primeiro") eq(Trade.Enchants()[1].group, "pedido", "grupo pedido")
O.open["ana maria"].items[FIERY].done = 1
eq(entry(Trade.Enchants(), FIERY), nil, "linha completa sai da lista")
O.open["ana maria"].items = {}
NS.Prof.SetLimit(FIERY, 0) eq(entry(Trade.Enchants(), FIERY), nil, "limite 0 sai")
O.open["ana maria"].items[FIERY] = { want = 1, done = 0 } eq(entry(Trade.Enchants(), FIERY).state, "desligado", "pedido desligado aparece como tal")
NS.Prof.SetLimit(FIERY, nil) O.open["ana maria"].items = {}
NS.Prof.SetHidden(FIERY, true) eq(entry(Trade.Enchants(), FIERY), nil, "oculta sai") NS.Prof.SetHidden(FIERY, false)
NS.DB().trade.count = 1 eq(#Trade.Enchants(), 2, "no minimo 2 botoes") eq(#Trade.Enchants("weapon"), 3, "a busca mostra tudo")
NS.DB().trade.count = 8
-- quadro 7: outras pecas
his(7, 503, 1) eq(Trade.State().slot7.state, "nao_encantavel", "berloque")
his(7, 504, 1) eq(Trade.State().slot7.state, "sem_receita", "escudo sem receita")
his(7, nil) eq(Trade.State().slot7.state, "vazio", "sem peca") ok(#Trade.Enchants() >= 3, "sem peca: mostra todas")
-- pendente: a linha marca
his(7, 501, 1) cast(CRUSADER) eq(entry(Trade.Enchants(), CRUSADER).cast, true, "ja lancado nesta peca")

-------------------------------------------------------------------------------
-- Falta, aviso, anotar no pedido
-------------------------------------------------------------------------------
reset() show() newOrder("Ana Maria", "ativo").items[CRUSADER] = { want = 1, done = 0 } his(1, SHARD, 3)
local m = Trade.Missing("ana maria")
eq(#m, 2, "faltam dois") eq(m[1].id, SHARD, "estilhaco") eq(m[1].missing, 1, "descontando a oferta") eq(m[2].missing, 2, "po")
ok(Trade.Announce(), "avisa o pedido") eq(sent[1][1], "missing", "modelo") eq(sent[1][3].missing, "1x14344,2x16204", "lista") eq(sent[1][2].name, "Ana Maria", "pra quem")
ok(Trade.Announce(FIERY), "avisa um encanto") eq(sent[2][1], "barMissing", "modelo da barra") eq(sent[2][3].missing, "1x16204", "so dele")
sendOk = false local good, why = Trade.Announce() eq(good, false, "chat recusou") eq(why, "chat bloqueado", "motivo") ok(printed("chat bloqueado"), "e diz na tela") sendOk = true
his(1, SHARD, 4) his(2, DUST, 2) eq(Trade.Announce(), false, "completo: nada a mandar") eq(#sent, 3, "nada saiu")
ok(Trade.Toggle(FIERY), "anota") eq(O.open["ana maria"].items[FIERY].want, 1, "no pedido") ok(Trade.Toggle(FIERY), "tira") eq(O.open["ana maria"].items[FIERY], nil, "saiu")
eq(Trade.Toggle(T.SECRET), false, "segredo nao entra") closed() T.advance(4)
eq(Trade.Toggle(FIERY), false, "fechada nao anota") eq(Trade.Announce(), false, "fechada nao avisa")

-------------------------------------------------------------------------------
-- Ouro nos dois sentidos, despesa digitada
-------------------------------------------------------------------------------
eq(Trade.Expense("5g 20s"), 52000, "5g 20s") eq(Trade.Expense("3"), 30000, "3 = ouro") eq(Trade.Expense("1,5g"), 15000, "virgula")
for _, bad in ipairs({ "", "abc", "5x", "g5", "-3", "0", "5g abc" }) do eq(Trade.Expense(bad), nil, "invalido: " .. bad) end
eq(Trade.Expense(nil), nil, "nil") eq(Trade.Expense(T.SECRET), nil, "segredo") eq(Trade.SetExpense(5), false, "sem troca")
reset() show() his(1, DUST, 1) gold(9000, 400) Trade.SetExpense(1234) accept(1, 1) closed() complete()
eq(#paid, 2, "opcao de despesa desligada: so os ouros") eq(paid[2].kind, "despesa", "o que eu dei") eq(paid[2].copper, 400, "quanto")
NS.DB().trade.expense = true
reset() show() Trade.SetExpense(1234) accept(1, 1) closed() cancelled() T.advance(4) eq(#paid, 0, "cancelada nao tem despesa")
show() Trade.SetExpense(1234) accept(1, 1) closed() complete()
eq(#paid, 1, "despesa digitada") eq(paid[1].copper, 1234, "valor") ok(paid[1].src:find("^manual:"), "fora da regra de cliente")
NS.DB().trade.expense = false

-------------------------------------------------------------------------------
-- Quem e: atrasado, desconhecido, segredo, ignorado, modo desligado
-------------------------------------------------------------------------------
reset() partner = nil show() eq(Trade.State().name, nil, "ainda sem nome") T.advance(0.25) partner = "Ana Maria" T.advance(0.2)
eq(Trade.State().name, "Ana Maria", "achou na segunda") closed() T.advance(4)
reset() partner = nil show() his(7, 501, 1) his(1, DUST, 1) gold(500) T.advance(1.5) ok(printed("desconhecido"), "avisa")
cast(CRUSADER) accept(1, 1) closed() complete()
eq(#paid, 1, "desconhecido tambem paga") eq(paid[1].key, nil, "sem dono") eq(paid[1].name, "desconhecido", "nome") eq(#O.done, 0, "sem pedido")
eq(paid[1].mine[SHARD], 4, "sem dono: o material foi meu")
TradeFrameRecipientNameText = T.mock() TradeFrameRecipientNameText:SetText("Caio Lima")
reset() show() eq(Trade.State().name, "Caio Lima", "nome pelo quadro") closed() TradeFrameRecipientNameText = nil
partner = "Ana Maria"
reset() NS.DB().trade.whenOff = false working = false show() eq(O.ensured, 0, "modo desligado: sem pedido") closed() T.advance(4)
NS.DB().trade.whenOff = true NS.DB().trade.autoOrder = false reset() show() eq(O.ensured, 0, "opcao desligada")
his(1, DUST, 1) accept(1, 1) closed() complete() eq(O.ensured, 1, "deu material: cria ao concluir") eq(#O.started, 1, "e comeca")
NS.DB().svc = { jobFromTrade = false } reset() show() his(1, DUST, 1) accept(1, 1) closed() complete() eq(O.ensured, 0, "jobFromTrade desligado")
NS.DB().svc = nil NS.DB().trade.autoOrder = true
NS.People.Ignored = function() return true end reset() show() eq(O.ensured, 0, "ignorado nao ganha pedido") closed() NS.People.Ignored = function() return false end
-- amigo com ouro, sem pedido nem material
reset() show() gold(500) accept(1, 1) closed() complete() eq(#O.started, 0, "troca de amigo nao comeca pedido")
-- aviso no grupo
NS.DB().trade.announce = true inGroup = true reset() show() eq(#sent, 0, "modo desligado nao avisa") closed() T.advance(4)
working = true show() eq(sent[1][1], "trade", "avisa o grupo") eq(sent[1][2], "GRUPO", "no grupo") closed() NS.DB().trade.announce = false inGroup = false

-------------------------------------------------------------------------------
-- Valores secretos e itens que demoram
-------------------------------------------------------------------------------
reset() show()
W.theirs[1] = { link = T.SECRET, name = T.SECRET, count = 1 } W.theirs[7] = { link = T.SECRET, name = T.SECRET, enchant = T.SECRET }
W.hisGold = T.SECRET T.fire("TRADE_TARGET_ITEM_CHANGED", 1)
eq(#Trade.State().theirs.items, 0, "segredo nao vira item") eq(Trade.State().theirs.copper, 0, "nem ouro") eq(Trade.State().slot7.state, "lendo", "lendo")
T.advance(5) eq(Trade.State().slot7.state, "ok", "desiste de ler sem laco") eq(Trade.State().slot7.link, nil, "sem link")
T.fire("TRADE_ACCEPT_UPDATE", T.SECRET, T.SECRET) accept(1, 1) closed() complete()
eq(#paid, 0, "ouro secreto nao e inventado") ok(printed("não pôde ser lida"), "avisa pra conferir")
T.fire("UI_INFO_MESSAGE", 1, T.SECRET)
reset() show() W.theirs[1] = { link = T.items[DUST].link, name = "Illusion Dust", count = T.SECRET } T.fire("TRADE_TARGET_ITEM_CHANGED", 1)
eq(#Trade.State().theirs.items, 0, "quantidade secreta: nao chuta") closed() T.advance(4)
-- so o nome primeiro, o link depois: e a mesma peca
reset() show() W.theirs[7] = { name = "Axe" } T.fire("TRADE_TARGET_ITEM_CHANGED", 7)
eq(Trade.State().reading, true, "lendo") stamp = Trade.State().slot7.stamp
W.theirs[7].link = gear(501) T.advance(0.5)
eq(Trade.State().slot7.state, "ok", "carregou sozinho") eq(Trade.State().slot7.stamp, stamp, "mesma peca")
eq(Trade.State().slot7.enchanted, nil, "sem encanto")
W.theirs[7].link = gear(501, 1900) local _, swapped = Trade.Reread()
eq(swapped, false, "encantada, mas a mesma") eq(Trade.State().slot7.enchanted, "encantamento atual", "tem encanto")
W.theirs[7] = { name = "Shield", link = gear(504) } _, swapped = Trade.Reread() eq(swapped, true, "leitura na hora ve a troca de peca")
closed() T.advance(4)

-------------------------------------------------------------------------------
-- Trocas em seguida, combate, banco do pedido estragado, teste e diagnostico
-------------------------------------------------------------------------------
reset() show() gold(100) accept(1, 1) closed() T.advance(0.5) partner = "Bia Souza" show() complete()
eq(#paid, 1, "a mensagem e da troca anterior") eq(paid[1].key, "ana maria", "da Ana") eq(Trade.State().open, true, "a da Bia segue aberta")
gold(200) accept(1, 1) closed() complete() eq(#paid, 2, "e a da Bia") eq(paid[2].key, "bia souza", "Bia")
ok(paid[1].src ~= paid[2].src, "src diferente por troca") partner = "Ana Maria"
reset() T.combat = true show() his(1, DUST, 1) gold(100) accept(1, 1) closed() complete() T.combat = false
eq(#paid, 1, "em combate tambem registra")
reset() O.open["ana maria"] = { key = "ana maria", name = "Ana Maria", items = 5, got = "x", state = 3 }
show() his(7, 501, 1) ok(Trade.Enchants(), "pedido estragado nao quebra a barra") closed() T.advance(4)
reset() eq(Trade.Fake("INVTYPE_ROBE"), true, "troca de teste")
eq(Trade.State().open, false, "mentira nao e troca aberta") eq(Trade.State().fake, true, "marcada") eq(Trade.Enchants()[1].id, CHEST, "so peito")
NS.RunSlash("troca") eq(Trade.State().fake, nil, "comando tira")
NS.RunSlash("troca INVTYPE_WEAPON") eq(Trade.State().fake, true, "comando poe") show() eq(Trade.State().fake, nil, "troca de verdade manda") closed() T.advance(4)
NS.RunSlash("troca") eq(NS.DB().trade.debug, true, "diagnostico") T.printed = {} show() ok(printed("TRADE_SHOW"), "imprime eventos") closed()
NS.RunSlash("troca") eq(NS.DB().trade.debug, false, "desliga")
ok(signals > 50, "sinal TROCA") ok(type(lastState) == "table", "com o estado")

T.done("t_trade")

-------------------------------------------------------------------------------
-- De ponta a ponta com os modulos reais, num cliente novo
-------------------------------------------------------------------------------
EncantadorDB, EncantadorCharDB, EncantadorNS = nil, nil, nil
local say = T.say           -- o print de verdade: o mock novo so ve o trocado
T = dofile(base .. "tests/mock.lua")
T.say = say
eq, ok = T.eq, T.ok
ERR_TRADE_COMPLETE = "Trade complete."
local W, gold = {}, 0
function GetTradeTargetItemLink(i) return W[i] and T.items[W[i][1]].link end
function GetTradeTargetItemInfo(i) if W[i] then return T.items[W[i][1]].name, 1, W[i][2], 2, true end end
function GetTradePlayerItemLink() end function GetTradePlayerItemInfo() end
function GetPlayerTradeMoney() return 0 end function GetTargetTradeMoney() return gold end
function GetUnitName(u) return u == "NPC" and "Ana Maria" or T.player end
function DoEmote() end
C_TradeSkillUI = { CraftEnchant = function() end }
T.item(14344, { name = "Large Brilliant Shard", classID = 7 }) T.item(16204, { name = "Illusion Dust", classID = 7 })
T.item(16202, { name = "Lesser", classID = 7 }) T.item(16203, { name = "Greater", classID = 7 })
T.item(501, { name = "Axe", classID = 2, equipLoc = "INVTYPE_WEAPON" })
EncantadorCharDB = { prof = { recipes = { [20034] = { name = "Enchant Weapon - Crusader", reagents = { { id = 14344, count = 4 }, { id = 16203, count = 2 } } } } } }
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Vocab.lua", "Prices.lua", "Bags.lua", "Prof.lua", "UI/Kit.lua", "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua", "Svc/Msg.lua", "Svc/Orders.lua", "Svc/Group.lua", "Svc/Chat.lua", "Svc/Ledger.lua", "Svc/Trade.lua", "Enchant/Apply.lua", "Enchant/Convert.lua", "Enchant/Craft.lua" })
T.noErrors("carga")
T.put(0, 1, 14344, { count = 20 }) T.put(0, 2, 16203, { count = 20 }) T.put(0, 3, 16202, { count = 9 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2)
local b = NS.Apply.Button(UIParent) ok(b:IsVisible(), "botao com Kit") 
T.fire("TRADE_SHOW")
local key = NS.Trade.State().key ok(NS.Orders.Get(key), "pedido real")
W[1], W[2], W[7], gold = { 14344, 4 }, { 16202, 6 }, { 501, 1 }, 50000
T.fire("TRADE_TARGET_ITEM_CHANGED", 1) T.fire("TRADE_MONEY_CHANGED") T.advance(1)
ok(NS.Trade.Toggle(20034), "anota") eq(NS.Trade.Enchants()[1].state, "falta_cliente", "falta a maior")
ok(NS.Trade.Announce(20034), "avisa") T.advance(3) eq(T.sent[1].target, "Ana Maria", "sussurro de verdade")
T.fire("TRADE_ACCEPT_UPDATE", 1, 1) T.fire("TRADE_CLOSED") T.advance(0.5) T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE) T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE) T.advance(4)
local o = NS.Orders.Get(key)
eq(o.state, "ativo", "ativo") eq(o.got[14344], 4, "recebeu") eq(o.paid, 50000, "pago uma vez") eq(NS.Ledger.Total("sessao"), 50000, "sessao")
eq(NS.Convert.List("troca")[1], nil, "sem selecao") NS.Orders.Select(key) eq(NS.Convert.List("troca")[1].want, 2, "converter ajuda")
-- segunda troca: encanta
W, gold = { [7] = { 501, 1 } }, 0 T.fire("TRADE_SHOW") T.advance(1)
local c = NS.Convert.Button(1) NS.Convert.Assign(1, 16202) c._scripts.PreClick(c) c._scripts.PostClick(c)
T.put(0, 3, 16202, { count = 3 }) T.put(0, 2, 16203, { count = 22 }) T.fire("BAG_UPDATE_DELAYED") T.advance(2)
eq(o.got[16203], 2, "conversao no pedido real") eq(o.got[16202], nil, "menores sairam")
eq(NS.Trade.Enchants()[1].state, "pronto", "pronto")
ok(NS.Apply.OnTrade(20034), "lanca") T.fire("UNIT_SPELLCAST_START", "player", "g", 20034) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 20034)
eq(o.items[20034].done, 0, "ainda nao") T.fire("TRADE_ACCEPT_UPDATE", 1, 1) T.fire("TRADE_CLOSED") T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE) T.advance(4)
eq(o.items[20034].done, 1, "feito") eq(o.used[14344], 4, "gasto") eq(o.used[16203], 2, "gasto") eq(o.paid, 50000, "sem ouro novo")
T.done("t_trade (modulos reais)")
