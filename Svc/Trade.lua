-- Encantador - janela de troca: quem, o que, quanto ouro, quais encantos dao
-- pra fazer agora, e um registro que sobrevive ao fechamento da janela.
-- Contrato em docs/arq/40-atendimento.md, secao 12.
--
-- Regras que nao se quebram aqui:
--   * nada e gravado antes de o jogo dizer que a troca terminou
--     (ERR_TRADE_COMPLETE, que pode chegar DEPOIS de TRADE_CLOSED);
--   * cada troca e gravada uma vez so (t.done);
--   * o encanto no quadro 7 so vale quando a troca termina, e so o ULTIMO
--     lancado naquela peca: o jogo guarda um feitico por troca e o esquece se a
--     peca sair do quadro.
-- Este arquivo so le e registra: quem lanca feitico e o Enchant/Apply.lua.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Trade = {}
NS.Trade = Trade

local type, pairs, ipairs, tonumber, tostring, pcall, next = type, pairs, ipairs, tonumber, tostring, pcall, next
local floor, min, max = math.floor, math.min, math.max

local GIVEN = 6             -- quadros 1..6 trocam de dono
local ENCHANT_SLOT = 7      -- "nao sera trocado"
local NAME_WAIT, NAME_TRIES = 0.2, 5
local READ_WAIT, READ_TRIES = 0.4, 8
local COMPLETE_WAIT = 3     -- espera da mensagem depois de fechar
local CLOSING = 0.5         -- rajada de quadros esvaziando ao fechar
local OWN_WAIT = 0.6        -- tempo pras bolsas mostrarem um encanto em item meu
local VELLUM = 38682

NS.Defaults("trade", {
    bar = true, count = 8, folded = false, panel = true, whenOff = true, useMine = false,
    expense = false, announce = false, autoOrder = true, debug = false,
    -- destaque no meio da tela quando o cliente poe o item (UI/TradeSpot.lua)
    spot = true, spotOnlyAsked = false, spotGlow = true, spotScale = 1, spotCount = 3,
})

local cur                   -- troca aberta
local waiting = {}          -- fechadas, esperando a mensagem de conclusao
local last                  -- ultima concluida (encanto que chega atrasado)
local fake                  -- /enc troca INVTYPE_X
local stamps = 0            -- muda quando a PECA do quadro 7 muda (nunca repete)

-------------------------------------------------------------------------------
-- Ajudantes
-------------------------------------------------------------------------------
-- pcall que joga fora erro e valor secreto (so o primeiro retorno)
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

-- chama NS[mod][fn](...) se existir; erro de um modulo nao derruba o resto
local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b = NS.Safe(m[fn], ...)
    if ok then return a, b end
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    return tonumber(v)
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function DB()
    return NS.DB().trade
end

local function Debug(...)
    if not DB().debug then return end
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[i] = NS.IsSecret(v) and "<secreto>" or tostring(v)
    end
    NS.Write("|cff888888[troca]|r " .. table.concat(parts, " "))
end

local function Emit()
    NS.Emit("TROCA", Trade.State())
end

-- identidade da peca sem o encantamento: "item:ID:ENC:..." -> "item:ID::..."
local function ItemKey(link)
    local body = link:match("item:[%-%d:]+") or link
    return (body:gsub("^(item:%d+):%d*", "%1:"))
end

local EQUIP = {
    INVTYPE_CHEST = { chest = true }, INVTYPE_ROBE = { chest = true }, INVTYPE_CLOAK = { cloak = true },
    INVTYPE_WRIST = { bracer = true }, INVTYPE_FEET = { boots = true }, INVTYPE_HAND = { gloves = true },
    INVTYPE_SHIELD = { shield = true }, INVTYPE_2HWEAPON = { ["2h"] = true, weapon = true },
    INVTYPE_WEAPON = { weapon = true }, INVTYPE_WEAPONMAINHAND = { weapon = true },
    INVTYPE_WEAPONOFFHAND = { weapon = true }, INVTYPE_HOLDABLE = { offhand = true },
}

local function SlotsOf(equipLoc)
    if not equipLoc then return nil end
    local set = Do("Vocab", "SlotOfEquip", equipLoc)
    if type(set) == "table" then return set end
    return EQUIP[equipLoc]
end

-------------------------------------------------------------------------------
-- Leitura dos quadros
-------------------------------------------------------------------------------
-- nil = quadro vazio. unread = ha algo, mas o jogo nao deixou ler.
local function ReadSlot(theirs, i)
    local getLink = theirs and GetTradeTargetItemLink or GetTradePlayerItemLink
    local getInfo = theirs and GetTradeTargetItemInfo or GetTradePlayerItemInfo
    local link, info = nil, {}
    if type(getLink) == "function" then
        local ok, v = pcall(getLink, i)
        if ok then link = v end
    end
    if type(getInfo) == "function" then
        -- dele: 5o = utilizavel, 6o = encanto; meu: 5o = encanto
        local ok, name, _, count, _, a, b = pcall(getInfo, i)
        if ok then
            info.name, info.count = name, count
            if theirs then info.enchant = b else info.enchant = a end
        end
    end
    local plainLink, name = Text(link), Text(info.name)
    if not (NS.IsSecret(link) or plainLink or NS.IsSecret(info.name) or name) then return nil end
    local id = NS.ItemIDFrom(plainLink)
    return {
        slot = i, link = plainLink, id = id, name = name or (plainLink and plainLink:match("%[(.-)%]")) or nil,
        count = max(1, floor(Num(info.count) or 1)), enchant = Text(info.enchant),
        unread = id == nil or NS.IsSecret(info.count),
    }
end

local function ReadSide(theirs)
    local side = { items = {}, copper = 0, unread = 0 }
    for i = 1, GIVEN do
        local e = ReadSlot(theirs, i)
        if e and not e.unread then
            side.items[#side.items + 1] = e
        elseif e then
            side.unread = side.unread + 1
        end
    end
    local get = theirs and GetTargetTradeMoney or GetPlayerTradeMoney
    if type(get) == "function" then
        local ok, v = pcall(get)
        if ok and NS.IsSecret(v) then
            side.moneyUnread = true
        elseif ok then
            side.copper = max(0, floor(tonumber(v) or 0))
        end
    end
    return side
end

local function ReadSeven()
    local e = ReadSlot(true, ENCHANT_SLOT)
    if not e then return nil end
    local s = { link = e.link, id = e.id, name = e.name, enchant = e.enchant, known = false }
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if e.link and type(get) == "function" then
        local ok, _, _, _, loc = pcall(get, e.link)
        if ok and not NS.IsSecret(loc) and type(loc) == "string" then
            s.known = true                  -- "" = a peca nao se veste
            s.equipLoc = loc ~= "" and loc or nil
        end
    end
    s.slots = SlotsOf(s.equipLoc)
    return s
end

local function EmptySide()
    return { items = {}, copper = 0, unread = 0 }
end

local function Snapshot()
    return { mine = ReadSide(false), theirs = ReadSide(true), slot7 = ReadSeven() }
end

-- itens de um lado somados: { [itemID] = n }
local function Sum(side)
    local out = {}
    for _, e in ipairs(side.items) do out[e.id] = (out[e.id] or 0) + e.count end
    return out
end

-- de "a" para "b": perdeu algo? ganhou algo?
local function Compare(a, b)
    local lost, gained = false, false
    for _, who in ipairs({ "mine", "theirs" }) do
        local x, y = Sum(a[who]), Sum(b[who])
        for id, n in pairs(x) do if (y[id] or 0) < n then lost = true end end
        for id, n in pairs(y) do if (x[id] or 0) < n then gained = true end end
        if b[who].copper < a[who].copper then lost = true end
        if b[who].copper > a[who].copper then gained = true end
    end
    if a.slot7 and not b.slot7 then lost = true end
    if b.slot7 and not a.slot7 then gained = true end
    return lost, gained
end

local function CopyCasts(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = c end
    return out
end

-- Mesma peca no quadro 7? O nome decide quando um dos lados ainda nao tem link.
local function SameSeven(a, b)
    if not a or not b then return a == b end
    if a.link and b.link then return ItemKey(a.link) == ItemKey(b.link) end
    return a.name == b.name
end

-------------------------------------------------------------------------------
-- Acordo: o que valia no ultimo aceite. Uma troca so termina com o conteudo do
-- ultimo aceite, porque qualquer mudanca desfaz os dois. Nem sempre o cliente
-- avisa (1, 1): quando o outro aceita por ultimo, pode vir so o meu aceite.
-------------------------------------------------------------------------------
local function CastReagents(casts)
    local out = {}
    for _, c in ipairs(casts) do
        local r = Do("Prof", "Get", c.id)
        for _, m in ipairs(type(r) == "table" and r.reagents or {}) do out[m.id] = (out[m.id] or 0) + m.count end
    end
    return out
end

-- dinheiro e bolsas antes de concluir (pra conferir se a mensagem nao vier)
local function Baseline(snap, casts)
    local ids = {}
    for id in pairs(Sum(snap.mine)) do ids[id] = true end
    for id in pairs(Sum(snap.theirs)) do ids[id] = true end
    for id in pairs(CastReagents(casts)) do ids[id] = true end
    return { money = Num(Ask(GetMoney)), counts = Do("Bags", "Snapshot", ids) or {} }
end

local function Agree(t, both)
    t.agreed = {
        snap = t.live, casts = CopyCasts(t.casts), both = both, base = Baseline(t.live, t.casts),
    }
end

local function Accepted(t)
    return t.accMine == true or t.accTheirs == true
end

local function Reading(t)
    local seven = t.live.slot7
    return t.live.theirs.unread > 0 or t.live.mine.unread > 0 or (seven ~= nil and not seven.known)
end

local Refresh

local function ReadLater(t)
    t.reading = Reading(t) and t.readTries < READ_TRIES
    if not t.reading or t.readTimer then return end
    t.readTimer = true
    NS.After(READ_WAIT, function()
        t.readTimer = false
        if cur ~= t or t.done then return end
        t.readTries = t.readTries + 1
        Refresh(t)
        Emit()
    end)
end

-- Le tudo de novo. Devolve true se itens, ouro ou a peca do quadro 7 mudaram.
function Refresh(t)
    local old, new = t.live, Snapshot()
    local swapped = not SameSeven(old.slot7, new.slot7)
    local castsBefore = CopyCasts(t.casts)
    if swapped then
        stamps = stamps + 1
        t.stamp, t.stampAt, t.readTries = stamps, NS.Clock(), 0
        -- a peca saiu ou trocou: o jogo esquece o encanto que estava nela
        t.casts = {}
    end
    t.fits = nil
    if new.slot7 then new.slot7.stamp = t.stamp end
    t.live = new

    local lost, gained = Compare(old, new)
    if gained or (swapped and new.slot7) then
        -- janela fechando nunca ganha nada: e mudanca de verdade
        t.full = nil
        if t.agreed then
            if Accepted(t) then Agree(t, t.agreed.both) else t.agreed = nil end
        end
    elseif lost then
        -- pode ser a janela esvaziando ao fechar: guarda o ultimo cheio
        if not t.full or NS.Clock() - t.full.at > CLOSING then
            t.full = { snap = old, casts = castsBefore, at = NS.Clock() }
        end
        -- o acordo continua valendo; se em 1 s a janela seguir aberta, entao
        -- alguem tirou mesmo alguma coisa
        local agreed = t.agreed
        if agreed then
            NS.After(1, function()
                if cur ~= t or t.done or t.agreed ~= agreed then return end
                if Accepted(t) then Agree(t, agreed.both) else t.agreed = nil end
            end)
        end
    end
    ReadLater(t)
    return lost or gained or swapped
end

-------------------------------------------------------------------------------
-- Quem e
-------------------------------------------------------------------------------
local function KeyOf(name)
    local key = Text((Do("People", "Key", name)))
    if key then return key end
    name = NS.ShortName(name)
    return name and strtrim((name:gsub("%s+", " "))):lower() or nil
end

local function PartnerName()
    local name
    if NS.People and NS.People.UnitFull then
        name = Text((Do("People", "UnitFull", "NPC")))
    else
        name = Text(Ask(GetUnitName, "NPC", true)) or Text(Ask(UnitName, "NPC"))
    end
    if not name then
        local label = _G.TradeFrameRecipientNameText
        name = type(label) == "table" and Text(Ask(label.GetText, label)) or nil
    end
    name = name and strtrim(name)
    if not name or name == "" or name == UNKNOWNOBJECT or name == "Unknown" then return nil end
    return name
end

local function OrderOf(t)
    local o = t.key and Do("Orders", "Get", t.key)
    return type(o) == "table" and o or nil
end

local function EnsureOrder(t)
    local order = t.name and Do("Orders", "Ensure", t.name, "troca")
    if type(order) ~= "table" then return nil end
    if Text(order.key) then t.key = order.key end
    return order
end

local function Identify(t)
    local name = PartnerName()
    if not name then
        t.nameTries = t.nameTries + 1
        if t.nameTries <= NAME_TRIES then
            NS.After(NAME_WAIT, function()
                if cur ~= t or t.name or t.done then return end
                Identify(t)
                Emit()
            end)
        else
            NS.Print("Não consegui ler o nome de quem está trocando: a troca será registrada como desconhecido.")
        end
        return
    end
    t.name, t.key = name, KeyOf(name)
    t.guid = t.guid or Text(Ask(UnitGUID, "NPC"))
    local db, working = DB(), Do("Chat", "Working") == true
    local order = Do("Orders", "Find", name)
    if type(order) == "table" then
        if Text(order.key) then t.key = order.key end
    elseif db.autoOrder and (working or db.whenOff) and Do("People", "Ignored", name) ~= true then
        EnsureOrder(t)
    end
    if db.announce and working and Ask(IsInGroup) == true then
        Do("Msg", "Send", "trade", "GRUPO", { name = name }, { auto = true })
    end
end

-------------------------------------------------------------------------------
-- Encantos lancados no quadro 7
-------------------------------------------------------------------------------
-- marca das minhas pecas: diz se um encanto feito a mao caiu em item meu
local function OwnMarks()
    local marks = { places = {}, vellum = Do("Bags", "Count", VELLUM) or 0 }
    local function Put(place, link)
        local id, ench = (Text(link) or ""):match("item:(%d+):(%d*)")
        if id then marks.places[place] = { id = id, ench = ench } end
    end
    for slot = 1, 18 do Put("e" .. slot, Ask(GetInventoryItemLink, "player", slot)) end
    Do("Bags", "Each", function(e) Put(e.bag .. ":" .. e.slot, e.link) end)
    return marks
end

local function LandedOnMine(before)
    local now = OwnMarks()
    for place, a in pairs(before.places) do
        local b = now.places[place]
        if b and b.id == a.id and b.ench ~= a.ench then return true end
    end
    return now.vellum < before.vellum
end

-- tira da lista o encanto feito a mao que, afinal, foi em item meu (olha uma vez)
local function DropOwn(list)
    for i = #list, 1, -1 do
        local c = list[i]
        if c.before then
            c.own = LandedOnMine(c.before)
            c.before = nil
        end
        if c.own then table.remove(list, i) end
    end
end

-- So existe um encanto por peca: o novo toma o lugar do anterior.
local function AddCast(t, cast)
    if cast.castGUID and t.guids[cast.castGUID] then return false end
    if not cast.castGUID and t.casts[1] and t.casts[1].id == cast.id and NS.Clock() - t.casts[1].at < 0.5 then
        return false        -- o mesmo lancamento, contado agora ha pouco pelo evento
    end
    if cast.castGUID then t.guids[cast.castGUID] = true end
    cast.at = NS.Clock()
    t.casts = { cast }
    if t.agreed then
        t.agreed.casts = { cast }
        -- com a janela ja fechada as bolsas podem ter mudado: a base fica a de antes
        if cur == t then t.agreed.base = Baseline(t.agreed.snap, t.agreed.casts) end
    end
    return true
end

-------------------------------------------------------------------------------
-- Conclusao
-------------------------------------------------------------------------------
local function Held(order, id)
    if type(order) ~= "table" then return 0 end
    local function N(map) return type(map) == "table" and Num(map[id]) or 0 end
    return max(0, N(order.got) - N(order.used) - N(order.out))
end

local function LineOf(order, id)
    local line = type(order) == "table" and type(order.items) == "table" and order.items[id]
    return type(line) == "table" and line or nil
end

local function GaveMats(items)
    local known = Do("Prof", "Reagents")
    if type(known) ~= "table" then return false end
    for id in pairs(items) do if known[id] then return true end end
    return false
end

local function JobFromTrade()
    local svc = NS.DB().svc
    return type(svc) ~= "table" or svc.jobFromTrade ~= false
end

local function Note(key, entry)
    if not key then return end
    entry.t = NS.Now()
    Do("Orders", "Note", key, entry)
end

-- Conta os encantos no pedido. Devolve { [spellID] = n } e o material que saiu
-- do MEU estoque { [itemID] = n } (custo da troca).
local function CountCasts(key, casts)
    local byID, mine = {}, {}
    for _, c in ipairs(casts) do byID[c.id] = (byID[c.id] or 0) + 1 end
    for id, n in pairs(byID) do
        local spent
        if key then
            Do("Orders", "Done", key, id, n)            -- cria a linha se faltar
            spent = Do("Orders", "Consume", key, id, n)
            Do("Ledger", "Served", key)
        end
        if type(spent) ~= "table" then spent = key and {} or CastReagents(casts) end
        for item, count in pairs(spent) do mine[item] = (mine[item] or 0) + count end
        Do("Prof", "UseLimit", id, n)
    end
    return byID, mine
end

-- O que foi trocado de verdade: o ultimo aceite; sem aceite visto, o ultimo cheio.
local function Final(t)
    if t.agreed then return t.agreed end
    if t.full and (t.closedAt or NS.Clock()) - t.full.at <= CLOSING then return t.full end
    return { snap = t.live, casts = t.casts }
end

local function Finish(t, byBags)
    if t.done then return end
    t.done, t.doneAt = true, NS.Clock()
    last = t
    local src = Final(t)
    local snap, casts = src.snap, CopyCasts(src.casts)
    DropOwn(casts)
    t.final, t.finalCasts = snap, #casts

    local theirs, mine = Sum(snap.theirs), Sum(snap.mine)
    local order = OrderOf(t)
    local gave = GaveMats(theirs)
    local ordered = order ~= nil and type(order.items) == "table" and next(order.items) ~= nil
    local job = (gave and JobFromTrade()) or #casts > 0 or ordered
    if not order and job then order = EnsureOrder(t) end
    local key = order and t.key or nil

    if key and next(theirs) then Do("Orders", "Receive", key, theirs) end
    -- Note "saida" ja desconta do que ele deixou comigo
    if next(mine) then Note(key, { k = "saida", items = mine }) end
    local byID, supplied = CountCasts(key, casts)
    if key and job then Do("Orders", "Start", key, "troca") end

    -- O Ledger decide o que e pagamento, anota no pedido e agradece. O src unico
    -- por troca e a segunda trava contra contar o mesmo ouro duas vezes.
    order = OrderOf(t)
    local function Pay(kind, copper, from)
        if not copper or copper <= 0 then return end
        Do("Ledger", "Add", {
            kind = kind, key = t.key, name = t.name or NS.T("desconhecido"), copper = copper, casts = byID,
            theirs = theirs, mine = supplied, order = order and order.n or nil, src = from .. ":" .. t.uid,
        })
    end
    local got, paid = snap.theirs.copper, snap.mine.copper
    Pay("pagamento", got, "troca")
    Pay("despesa", paid, "troca")
    if DB().expense then Pay("despesa", t.expense, "manual") end
    if byBags then Note(key, { k = "nota", text = NS.T("confirmado pelas bolsas") }) end
    if snap.theirs.moneyUnread or snap.theirs.unread > 0 then
        NS.Print("Parte da troca com %s não pôde ser lida: confira o ouro e os itens.", t.name or NS.T("desconhecido"))
    end
    Debug("concluida", t.name or "?", got, paid, byBags and "(bolsas)" or "")
    NS.Emit("PEDIDOS", t.key)
end

-- A mensagem nao veio: dinheiro e bolsas mudaram exatamente como combinado?
local function ConfirmedByBags(t)
    local a = t.agreed
    if not a then return false end
    local net, used = Sum(a.snap.theirs), CastReagents(a.casts)
    for id, n in pairs(Sum(a.snap.mine)) do net[id] = (net[id] or 0) - n end
    local delta, money = Do("Bags", "Delta", a.base.counts), Num(Ask(GetMoney))
    if type(delta) ~= "table" or not money or not a.base.money then return false end
    local gold = a.snap.theirs.copper - a.snap.mine.copper
    if money - a.base.money ~= gold then return false end
    local function Match(withCasts)
        local any = gold ~= 0
        for id in pairs(a.base.counts) do
            local want = (net[id] or 0) - (withCasts and used[id] or 0)
            if want ~= 0 then any = true end
            if (delta[id] or 0) ~= want then return false end
        end
        return any
    end
    -- o material do encanto sai ao concluir; se este cliente o gasta ja no
    -- lancamento, sobra so a mudanca dos itens e do ouro
    return Match(true) or Match(false)
end

local function Forget(t)
    for i = #waiting, 1, -1 do
        if waiting[i] == t then
            table.remove(waiting, i)
            return true
        end
    end
    return false
end

-- De quem e a mensagem de conclusao que acabou de chegar?
local function MessageOwner()
    if cur and not cur.done and cur.agreed then return cur end
    for _, t in ipairs(waiting) do if t.agreed then return t end end
    return waiting[1] or (cur and not cur.done and cur) or nil
end

-- Troca que falhou: nada e gravado. Com a janela ainda aberta (bolsa cheia) o
-- encanto continua no quadro 7, mas so conta se ela terminar depois.
local function OnFail(cancelled)
    if cur and not cur.done then
        cur.agreed, cur.full, cur.accMine, cur.accTheirs = nil, nil, false, false
        if cancelled then cur.failed = true end
    elseif waiting[#waiting] then
        Forget(waiting[#waiting])
    end
    Emit()
end

local FAILS = {
    "ERR_TRADE_CANCELLED", "ERR_TRADE_BAG_FULL", "ERR_TRADE_TARGET_BAG_FULL", "ERR_TRADE_MAX_COUNT_EXCEEDED",
    "ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED", "ERR_TRADE_TARGET_DEAD", "ERR_TRADE_TOO_FAR", "ERR_TRADE_WRONG_REALM",
}

local function OnMessage(event, ...)
    if not cur and #waiting == 0 then return end
    for i = 1, select("#", ...) do
        local v = Text((select(i, ...)))
        if v and event == "UI_INFO_MESSAGE" and v == Text(ERR_TRADE_COMPLETE) then
            Debug(event, v)
            local t = MessageOwner()
            if t then
                Forget(t)
                Finish(t, false)
                Emit()
            end
            return
        end
        for _, name in ipairs(FAILS) do
            if v and v == Text(_G[name]) then
                Debug(event, v)
                OnFail(name == "ERR_TRADE_CANCELLED")
                return
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Eventos
-------------------------------------------------------------------------------
local function Close(t)
    if cur == t then cur = nil end
    t.closedAt = NS.Clock()
    if t.done or t.failed then return end
    waiting[#waiting + 1] = t
    NS.After(COMPLETE_WAIT, function()
        if not Forget(t) then return end        -- ja concluida ou cancelada
        if ConfirmedByBags(t) then
            Finish(t, true)
            Emit()
        else
            Debug("descartada", t.name or "?")
        end
    end)
end

NS.On("TRADE_SHOW", function(event)
    fake = nil
    if cur then Close(cur) end
    stamps = stamps + 1
    cur = {
        live = { mine = EmptySide(), theirs = EmptySide() },
        casts = {}, guids = {}, starts = {}, nameTries = 0, readTries = 0,
        stamp = stamps, stampAt = NS.Clock(), guid = Text(Ask(UnitGUID, "NPC")),
        uid = NS.Now() .. "-" .. stamps,
    }
    if type(UnitClass) == "function" then
        local ok, _, class = pcall(UnitClass, "NPC")
        cur.class = ok and Text(class) or nil
    end
    Debug(event)
    Do("Sound", "Play", "troca")
    Identify(cur)
    Refresh(cur)
    Emit()
end)

local function OnChange(event, a)
    if not cur or cur.done then return end
    cur.readTries = 0
    Refresh(cur)
    Debug(event, a, cur.live.mine.copper, cur.live.theirs.copper)
    Emit()
end
NS.On("TRADE_PLAYER_ITEM_CHANGED", OnChange)
NS.On("TRADE_TARGET_ITEM_CHANGED", OnChange)
NS.On("TRADE_MONEY_CHANGED", OnChange)
NS.On("PLAYER_TRADE_MONEY", OnChange)
NS.On("TRADE_UPDATE", OnChange)

NS.On("TRADE_ACCEPT_UPDATE", function(event, mine, theirs)
    local t = cur
    if not t or t.done then return end
    t.accMine, t.accTheirs = Num(mine) == 1, Num(theirs) == 1
    Refresh(t)
    Debug(event, t.accMine, t.accTheirs)
    if Accepted(t) then
        t.failed, t.full = nil, nil
        Agree(t, t.accMine and t.accTheirs)
    end
    Emit()
end)

NS.On("TRADE_CLOSED", function(event)
    if not cur then return end
    Debug(event)
    Close(cur)
    Emit()
end)

NS.On("UI_INFO_MESSAGE", OnMessage)
NS.On("UI_ERROR_MESSAGE", OnMessage)

-- feitico meu que e uma receita aprendida: castGUID, spellID
local function MyRecipe(unit, castGUID, spellID)
    if NS.IsSecret(unit) or unit ~= "player" then return nil end
    spellID = Num(spellID)
    if not spellID or not Do("Prof", "Learned", spellID) then return nil end
    return spellID, Text(castGUID)
end

NS.On("UNIT_SPELLCAST_START", function(_, unit, guid, spell)
    if not cur and not last and #waiting == 0 then return end
    local id, castGUID = MyRecipe(unit, guid, spell)
    if not id or not castGUID then return end
    if cur and not cur.done then
        cur.starts[castGUID] = { stamp = cur.stamp, before = OwnMarks() }
    else
        -- comecou depois de a troca acabar: nunca e dela
        for _, w in ipairs(waiting) do w.guids[castGUID] = true end
        if last then last.guids[castGUID] = true end
    end
end)

-- Encanto lancado pela janela do jogo com a troca aberta. Os do Apply ele mesmo conta.
NS.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, guid, spell)
    if not cur and not last and #waiting == 0 then return end
    local id, castGUID = MyRecipe(unit, guid, spell)
    if not id or Do("Apply", "KindOf", castGUID, id) then return end
    local t = cur
    if t and not t.done then
        local seven, start = t.live.slot7, castGUID and t.starts[castGUID]
        if not seven or (start and start.stamp ~= t.stamp) then return end
        if seven.known and not Do("Prof", "Fits", id, seven.link) then return end
        if not AddCast(t, { id = id, castGUID = castGUID, before = start and start.before or nil }) then return end
        Debug("encanto", id)
        -- caiu em item meu? as bolsas dizem logo em seguida
        NS.After(OWN_WAIT, function()
            if t.done then return end
            DropOwn(t.casts)
            if t.agreed then DropOwn(t.agreed.casts) end
            if cur == t then Emit() end
        end)
        Emit()
        return
    end
    -- Troca ja fechada: so o que comecou durante ela, ou o que o proprio jogo
    -- soltou ao concluir (sem comeco), e se nada tinha contado ainda.
    local function Try(x)
        local start, snap = castGUID and x.starts[castGUID], x.final or (x.agreed and x.agreed.snap)
        local stamp = (start and start.stamp) or (snap and snap.slot7 and snap.slot7.stamp)
        if not stamp or (x.agreed and #x.agreed.casts > 0) then return false end
        return Trade.Cast(id, castGUID, stamp)
    end
    for _, w in ipairs(waiting) do if Try(w) then return end end
    if last then Try(last) end
end)

NS.Listen("RECEITAS", function()
    if not cur or cur.done then return end
    cur.fits = nil
    Emit()
end)

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
-- Encanto que deu certo no quadro 7. castGUID e stamp (a peca em que foi lancado)
-- vem do Apply; sem eles vale a peca que esta la agora.
function Trade.Cast(id, castGUID, stamp)
    id, castGUID = Num(id), Text(castGUID)
    if not id then return false end
    local t = cur
    if t and not t.done and (stamp == nil or stamp == t.stamp) then
        if not t.live.slot7 then return false end
        local ok = AddCast(t, { id = id, castGUID = castGUID })
        if ok then Emit() end
        return ok
    end
    if stamp == nil then return false end
    for _, w in ipairs(waiting) do
        local seven = w.agreed and w.agreed.snap.slot7
        if seven and seven.stamp == stamp then return AddCast(w, { id = id, castGUID = castGUID }) end
    end
    -- chegou depois da mensagem de conclusao: conta uma vez, na troca que acabou
    t = last
    if not t or NS.Clock() - t.doneAt > COMPLETE_WAIT or t.finalCasts > 0 then return false end
    if castGUID and t.guids[castGUID] then return false end
    if not t.final.slot7 or t.final.slot7.stamp ~= stamp then return false end
    t.finalCasts = 1
    if castGUID then t.guids[castGUID] = true end
    local order = OrderOf(t) or EnsureOrder(t)
    local key = order and t.key or nil
    CountCasts(key, { { id = id } })
    if key then Do("Orders", "Start", key, "troca") end
    NS.Emit("PEDIDOS", t.key)
    return true
end

-- Le os quadros agora (antes de agir). Devolve o estado e se a peca do quadro 7
-- deixou de ser a que a tela mostrava.
function Trade.Reread()
    local before = cur and cur.stamp
    if cur and not cur.done and Refresh(cur) then Emit() end
    return Trade.State(), before ~= (cur and cur.stamp)
end

local function AllLearned(text)
    local list = Do("Prof", "All", { learned = true, text = text })
    return type(list) == "table" and list or {}
end

local function FitsSeven(r, seven)
    if not seven then return true end
    if seven.fake then return seven.slots ~= nil and seven.slots[r.slot] == true end
    if not seven.known then return true end     -- so o nome: nao da pra filtrar
    return Do("Prof", "Fits", r.id, seven.link) == true
end

local function SevenState(t)
    local seven = t.live.slot7
    if not seven then return "vazio" end
    if not seven.known then return t.reading and "lendo" or "ok" end
    if t.fits == nil then
        t.fits = false
        for _, r in ipairs(AllLearned()) do
            if FitsSeven(r, seven) then
                t.fits = true
                break
            end
        end
    end
    if t.fits then return "ok" end
    return seven.slots and "sem_receita" or "nao_encantavel"
end

local function CastMap(casts)
    local out = {}
    for _, c in ipairs(casts) do out[c.id] = (out[c.id] or 0) + 1 end
    return out
end

-- accepted = { mine, theirs }; casts = { [spellID] = n }; slot7.stamp muda com a
-- peca e slot7.since diz quando (o Apply recusa clique em peca que acabou de mudar).
function Trade.State()
    local t = cur or fake
    if not t then
        return {
            open = false, mine = EmptySide(), theirs = EmptySide(), slot7 = { state = "vazio" },
            accepted = { mine = false, theirs = false }, locked = false, casts = {}, reading = false,
        }
    end
    local seven = t.live.slot7
    local s7 = { state = SevenState(t), stamp = t.stamp, since = t.stampAt }
    if seven then
        s7.link, s7.id, s7.name, s7.equipLoc, s7.slots = seven.link, seven.id, seven.name, seven.equipLoc, seven.slots
        if seven.shown == nil then      -- uma vez por leitura: a dica do jogo custa caro
            seven.shown = seven.enchant
                or (seven.link and Do("Apply", "CurrentEnchant", seven.link, { where = "troca" }))
                or (seven.link and (tonumber(seven.link:match("item:%d+:(%d+)")) or 0) > 0 and NS.T("encantamento atual"))
                or false
        end
        s7.enchanted = seven.shown or nil
    end
    return {
        open = cur ~= nil and not t.done, fake = t.fake, key = t.key, name = t.name, guid = t.guid, class = t.class,
        order = OrderOf(t), mine = t.live.mine, theirs = t.live.theirs, slot7 = s7,
        accepted = { mine = t.accMine == true, theirs = t.accTheirs == true },
        locked = t.accMine == true and t.accTheirs == true,
        casts = CastMap(t.casts), reading = s7.state == "lendo", expense = t.expense,
    }
end

-- Uma linha da barra: da pra fazer este encanto agora? Senao, falta o que, de quem?
local function Entry(t, r, offer, order)
    local id, useMine = r.id, DB().useMine
    local line = LineOf(order, id)
    local e = {
        id = id, missing = {}, want = line and Num(line.want) or 0, done = line and Num(line.done) or 0,
        fav = Do("Prof", "IsFav", id) == true, high = Do("Prof", "IsHigh", id) == true,
        bopLeft = Do("Prof", "BoPLeft", id), cast = CastMap(t.casts)[id] ~= nil, lack = 0,
        strength = Num((Do("Prof", "Strength", id))) or 0,
    }
    local owes, bagsLack = false, false
    local reagents = type(r.reagents) == "table" and r.reagents or {}
    local function Lack(m, have, from)
        e.missing[#e.missing + 1] = { id = m.id, have = have, need = m.count, from = from }
        e.lack = e.lack + m.count - have
    end
    for _, m in ipairs(reagents) do
        local own = max(0, (Do("Bags", "Count", m.id) or 0) - (Num((Do("Orders", "Held", m.id, t.key))) or 0))
        local given = offer[m.id] or 0
        local his = Held(order, m.id) + given
        local info = NS.ItemInfo(m.id)
        local reach = useMine and max(his, own + given) or his
        if reach < m.count and not (info and info.bind == 1) then
            owes = true
            Lack(m, reach, "cliente")
        elseif own < m.count then
            bagsLack = true
            Lack(m, own, "bolsa")
            if own + given >= m.count then e.tip = NS.T("aceite a troca dos materiais primeiro") end
        end
    end
    if #reagents == 0 then
        bagsLack = true
        e.tip = NS.T("materiais ainda não lidos")
    end
    e.state = (Do("Prof", "Limit", id) == 0 and "desligado") or (owes and "falta_cliente")
        or (bagsLack and "falta_bolsa") or "pronto"
    e.group = (e.done < e.want and "pedido") or (e.state == "pronto" and "pronto") or "falta"
    return e
end

local function Rank(e)
    local ready = e.state == "pronto"
    if e.group == "pedido" then return ready and 1 or 2 end
    if ready then return e.fav and 3 or 4 end
    return e.fav and 5 or 6
end

local function Before(a, b)
    local x, y = Rank(a), Rank(b)
    if x ~= y then return x < y end
    if a.lack ~= b.lack then return a.lack < b.lack end
    if a.strength ~= b.strength then return a.strength > b.strength end
    return a.id < b.id
end

function Trade.Enchants(filterText)
    local t = cur or fake
    if not t then return {} end
    local text = Text(filterText)
    text = text and strtrim(text)
    if text == "" then text = nil end
    local seven, order, offer = t.live.slot7, OrderOf(t), Sum(t.live.theirs)
    local out, complete = {}, {}
    for _, r in ipairs(AllLearned(text)) do
        local line = LineOf(order, r.id)
        local open = line ~= nil and (Num(line.done) or 0) < (Num(line.want) or 0)
        -- limite 0 so aparece se o cliente pediu (como "desligado")
        if FitsSeven(r, seven) and not Do("Prof", "IsHidden", r.id) and (open or Do("Prof", "Limit", r.id) ~= 0) then
            local list = (line and not open) and complete or out
            list[#list + 1] = Entry(t, r, offer, order)
        end
    end
    if #out == 0 then out = complete end
    table.sort(out, Before)
    if not text then
        local cap = max(2, min(12, floor(Num(DB().count) or 8)))
        for i = #out, cap + 1, -1 do out[i] = nil end
    end
    return out
end

-- A linha de um encanto, mesmo que nao caiba na barra. nil = nao aprendido.
function Trade.Entry(id)
    local t, r = cur or fake, Do("Prof", "Get", id)
    if not t or type(r) ~= "table" or not r.learned then return nil end
    return Entry(t, r, Sum(t.live.theirs), OrderOf(t))
end

-- Este encantamento serve na peca que o cliente pos no quadro de baixo?
function Trade.Fits(id)
    local t, r = cur or fake, Do("Prof", "Get", id)
    if not t or type(r) ~= "table" or not r.learned then return false end
    return FitsSeven(r, t.live.slot7) and true or false
end

-- O que ainda falta pro pedido inteiro, ja contando o que ele pos na troca.
function Trade.Missing(key)
    local t = cur or fake
    key = Text(key) or (t and t.key)
    local mats = key and Do("Orders", "Mats", key)
    local out = {}
    if type(mats) ~= "table" or type(mats.list) ~= "table" then return out end
    local offer = t and t.key == key and Sum(t.live.theirs) or {}
    for _, m in ipairs(mats.list) do
        local given = offer[m.id] or 0
        local missing = max(0, (Num(m.missing) or 0) - given)
        if missing > 0 then
            out[#out + 1] = { id = m.id, need = m.need, got = m.got, offer = given, missing = missing, count = missing }
        end
    end
    return out
end

local function MatsText(list)
    local text = Text((Do("Msg", "Mats", list)))
    if text then return text end
    local parts = {}
    for i, m in ipairs(list) do
        parts[i] = m.count .. "x " .. (Do("Mats", "Name", m.id) or ("#" .. m.id))
    end
    return table.concat(parts, ", ")
end

-- Material que falta de um encanto; from = "cliente" ou "bolsa". nil = nada.
function Trade.MissingText(id, from)
    local e, list = Trade.Entry(id), {}
    for _, m in ipairs(e and e.missing or {}) do
        if m.from == from then list[#list + 1] = { id = m.id, count = m.need - m.have } end
    end
    return #list > 0 and MatsText(list) or nil
end

-- Clique do jogador: avisa o cliente do que falta e diz aqui o que aconteceu.
function Trade.Announce(id)
    local t = cur
    local function No(text)
        NS.Print("%s", text)
        return false, text
    end
    if not t or t.done or not t.name then return No(NS.T("sem para quem mandar")) end
    local template, vars = "missing", { name = t.name }
    if id ~= nil then
        template, vars.enchant = "barMissing", Do("Prof", "Link", id) or ""
        vars.missing = Trade.MissingText(id, "cliente")
    else
        local list = Trade.Missing(t.key)
        vars.missing = #list > 0 and MatsText(list) or nil
    end
    if not vars.missing then return No(NS.T("já está tudo aqui")) end
    local sent, why = Do("Msg", "Send", template, { name = t.name }, vars, { route = "auto" })
    if not sent then return No(Text(why) or NS.T("não deu para mandar a mensagem")) end
    NS.Print("Avisei %s do que falta.", t.name)
    return true
end

function Trade.Toggle(id)
    local t = cur
    id = Num(id)
    if not t or t.done or not t.name or not id then return false end
    local order = OrderOf(t) or EnsureOrder(t)
    if not order then return false end
    if LineOf(order, id) then
        Do("Orders", "Set", t.key, id, 0)
    else
        Do("Orders", "Add", t.key, id, 1)
    end
    Emit()
    return true
end

-- "5g 20s" -> cobre; qualquer sobra no texto = nil (a caixa fica vermelha)
function Trade.Expense(text)
    text = Text(text)
    if not text then return nil end
    local rest = text:lower():gsub("%s+", ""):gsub(",", ".")
    if not rest:match("^%d+%.?%d*$") then
        rest = rest:gsub("^%d+%.?%d*g", ""):gsub("^%d+s", ""):gsub("^%d+c", "")
        if rest ~= "" then return nil end
    end
    local copper = NS.ParseMoney(text)
    return copper and copper > 0 and copper or nil
end

function Trade.SetExpense(copper)
    copper = Num(copper)
    if not cur or cur.done then return false end
    cur.expense = copper and copper >= 1 and floor(copper) or nil
    return true
end

-- Barra com uma peca de mentira, pra ver o desenho. nil = tira.
function Trade.Fake(equipLoc)
    if cur then return false end
    equipLoc = Text(equipLoc)
    fake = nil
    if equipLoc then
        stamps = stamps + 1
        fake = {
            fake = true, casts = {}, stamp = stamps, stampAt = NS.Clock(), name = NS.T("Teste"),
            live = {
                mine = EmptySide(), theirs = EmptySide(),
                slot7 = { fake = true, known = true, name = equipLoc, equipLoc = equipLoc, slots = SlotsOf(equipLoc) },
            },
        }
    end
    Emit()
    return fake ~= nil
end

NS.Slash("troca", function(arg)
    arg = strtrim(tostring(arg or "")):upper()
    if arg:match("^INVTYPE_") then
        if Trade.Fake(arg) then
            NS.Print("Troca de teste: nada é lançado. Digite /enc troca para tirar.")
        else
            NS.Print("Feche a troca antes.")
        end
    elseif fake then
        Trade.Fake(nil)
    else
        local db = DB()
        db.debug = not db.debug
        NS.Print(db.debug and "Eventos da troca: ligados." or "Eventos da troca: desligados.")
    end
end, "mostra os eventos da troca (diagnóstico)")

NS.Locale.Add({
    ["Não consegui ler o nome de quem está trocando: a troca será registrada como desconhecido."] =
        "Could not read who you are trading with: the trade will be recorded as unknown.",
    ["desconhecido"] = "unknown",
    ["confirmado pelas bolsas"] = "confirmed by the bags",
    ["Parte da troca com %s não pôde ser lida: confira o ouro e os itens."] =
        "Part of the trade with %s could not be read: check the gold and the items.",
    ["encantamento atual"] = "current enchant",
    ["aceite a troca dos materiais primeiro"] = "complete the trade of the materials first",
    ["materiais ainda não lidos"] = "materials not read yet",
    ["sem para quem mandar"] = "nobody to send to",
    ["já está tudo aqui"] = "everything is here already",
    ["Avisei %s do que falta."] = "Told %s what is missing.",
    ["não deu para mandar a mensagem"] = "could not send the message",
    ["Teste"] = "Test",
    ["Troca de teste: nada é lançado. Digite /enc troca para tirar."] =
        "Test trade: nothing is cast. Type /enc troca to remove it.",
    ["Feche a troca antes."] = "Close the trade first.",
    ["Eventos da troca: ligados."] = "Trade events: on.",
    ["Eventos da troca: desligados."] = "Trade events: off.",
    ["mostra os eventos da troca (diagnóstico)"] = "prints trade events (diagnosis)",
})
