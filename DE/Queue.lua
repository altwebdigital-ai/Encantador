-- Encantador - fila de desencantar, botao seguro, resultado e diario.
-- O codigo mais perigoso do addon: um engano destroi a peca errada, sem volta.
--
-- PRINCIPIO: o botao esta SEMPRE desarmado. So e armado dentro do PreClick,
-- depois de reler a peca nas bolsas e passar de novo pelo Guard, e e desarmado
-- no PostClick. Em combate nada toca o botao (ele ja esta vazio).
--
-- Um aperto fisico tem duas fases (desce e sobe) e o jogo age em uma so,
-- conforme o cliente. Por isso as duas armam, mas sempre como UM aperto:
--   * aperto recusado em qualquer fase morre inteiro (a outra fase nao arma);
--   * aperto que ja lancou nunca arma de novo;
--   * aperto preso a uma peca nunca arma outra.
--
-- Vida de um desencante (pending.phase):
--   "armado"   PreClick armou; espera o jogo dizer que lancou (1,5 s)
--   "lancando" UNIT_SPELLCAST_SENT chegou
--   "saque"    UNIT_SPELLCAST_SUCCEEDED; espera material e a peca sumir
--   "fechando" resultado anotado, janela de saque ainda aberta
--
-- Salvo (personagem): filaChar = { paused, skip (do Guard), log (novo primeiro,
-- ate 500), total = { n, worth, cost, mats }, since, session }.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Queue = {}
NS.Queue = Queue

NS.Defaults("fila", { on = true, auto = false, snooze = 5, order = "seguro", chat = true })
NS.Defaults("filaChar", {
    paused = false, skip = {}, log = {},
    total = { n = 0, worth = 0, cost = 0, mats = {} },
    since = 0, session = 0,
}, true)

local type, pairs, ipairs, tonumber, tostring, pcall = type, pairs, ipairs, tonumber, tostring, pcall
local floor, max, min, huge = math.floor, math.max, math.min, math.huge

local DISENCHANT = 13262
-- Como o botao pede o desencante. "macro" e o plano B se um dia o jogo deixar
-- de aceitar target-bag/target-slot (00-visao.md, secao 7, item 1).
Queue.CAST_MODE = "spell"

local EPS = 1e-6
local PAIR = 5                  -- desce e sobe ate 5 s = mesmo aperto
local AFTER_ARM = 0.4           -- aperto novo logo depois de armar: ignora
local AFTER_SHOW = 0.35         -- o jogador precisa VER a peca antes
local CONFIRM_MIN, CONFIRM_MAX = 0.5, 4
local SENT_WAIT = 1.5
local CAST_WAIT = 10            -- nenhum aviso de fim: o lancamento se perdeu
local RESULT_WAIT = 6
local ERROR_NEAR = 0.3
local MESSAGE_TIME = 6
local LIKELY = 0.15             -- material provavel: pelo menos 15%
local LOG_MAX = 500
local LOAD_TRIES = 3

local list, out = {}, {}
local loading = 0
local current                   -- item proposto
local shownAt = -huge           -- quando ele apareceu
local pending                   -- desencante em andamento
local manual                    -- desencante lancado a mao, ainda sem peca
local press                     -- aperto atual
local pressCount = 0
local lastArm                   -- { press, at }
local confirm                   -- { pin, at, press, reason, extra }
local message                   -- { text, at }
local fighting                  -- hora do PLAYER_REGEN_DISABLED
local lootOpen, lootAt, lootClosedAt = false, -huge, -huge
local windows = {}              -- janelas abertas que mexem nas bolsas
local justDone = false
local button
local buttonParent, buttonOwner     -- quem pediu por ultimo, quem esta com ele
local Rebuild, Changed, AutoOpen

-------------------------------------------------------------------------------
-- Leitura segura
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function Text(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Opt()
    local db = NS.DB()
    if type(db.fila) ~= "table" then db.fila = {} end
    return db.fila
end

local function Saved()
    local char = NS.Char()
    if type(char.filaChar) ~= "table" then char.filaChar = {} end
    local s = char.filaChar
    if type(s.log) ~= "table" then s.log = {} end
    if type(s.total) ~= "table" then s.total = {} end
    if type(s.total.mats) ~= "table" then s.total.mats = {} end
    return s
end

local function IsOn() return Opt().on ~= false end

-- o jogo respondeu alguma coisa (secreto conta: existe, so nao da pra ler)
local function Answers(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    if not ok then return false end
    return NS.IsSecret(v) or (v ~= nil and v ~= false)
end

local function Shown(name)
    local frame = _G[name]
    return type(frame) == "table" and type(frame.IsShown) == "function" and Answers(frame.IsShown, frame)
end

-- O PLAYER_REGEN_DISABLED chega um instante antes da trava do jogo.
local function InFight()
    if NS.InCombat() then return true end
    if fighting and NS.Clock() - fighting > 2 then fighting = nil end
    return fighting ~= nil
end

local function Knows()
    return not (NS.Prof and NS.Prof.KnowsDisenchant) or NS.Prof.KnowsDisenchant() == true
end

-- lancando ou esperando o resultado
local function Busy()
    return pending ~= nil and pending.phase ~= "armado"
end

local function KeyOf(entry)
    return entry.guid or (tostring(entry.link) .. "@" .. entry.bag .. ":" .. entry.slot)
end

-- a qual peca um aperto fica preso (sem guid, o melhor que da e o link)
local function PinOf(entry) return entry.guid or entry.link end

-- Recado que a tela mostra por alguns segundos.
local function Say(text)
    local mine = { text = text, at = NS.Clock() }
    message = mine
    NS.After(MESSAGE_TIME, function()
        if message == mine then
            message = nil
            Changed()
        end
    end)
    Changed()
end

-------------------------------------------------------------------------------
-- Julgar uma peca
-------------------------------------------------------------------------------
-- Quanto custou, se foi comprada pra desencantar.
local function Cost(entry)
    -- o que vem da AH nunca chega vinculado: peca vinculada e a que o jogador ja
    -- usou (uma copia vestida na hora da compra, por exemplo), nao a comprada
    if entry.bound then return nil end
    local bought = NS.Scan and NS.Scan.Bought
    if type(bought) ~= "function" then return nil end
    local ok, cost = pcall(bought, entry)
    return ok and Num(cost) or nil
end

-- -> info, custo, veredito, motivo, extra. Erro no Guard nunca vira "ok".
local function Judge(entry)
    local info = entry.link and NS.ItemInfo(entry.link) or nil
    if info and entry.bound then
        info = NS.Copy(info)
        info.bound = true
    end
    local cost = Cost(entry)
    local ok, verdict, reason, extra = NS.Safe(NS.Guard.Check, entry, info, cost)
    if not ok or (verdict ~= "ok" and verdict ~= "confirmar" and verdict ~= "fora" and verdict ~= "nunca") then
        verdict, reason, extra = "fora", "erro", nil
    end
    return info, cost, verdict, reason, extra
end

local function MakeItem(entry, info, cost, guard, reason, extra)
    local expected = NS.DE.Expected(info)
    local note
    if type(extra) == "table" and extra.skill then
        note = "pericia"
    elseif not expected or expected.priced == 0 then
        note = "sem_preco"
    end
    return {
        key = KeyOf(entry), entry = entry, info = info, expected = expected,
        verdict = NS.DE.Verdict(info, cost), bought = cost, confirm = guard == "confirmar",
        guard = guard, reason = reason, extra = extra, note = note,
        uncertain = expected ~= nil and expected.uncertain == true,
    }
end

local function ClassOf(id)
    local get = C_Item and C_Item.GetItemInfoInstant
    if type(get) ~= "function" then return nil end
    local ok, _, _, _, _, _, classID = pcall(get, id)
    return ok and Num(classID) or nil
end

local function LastBag() return tonumber(NUM_BAG_SLOTS) or 4 end

-- Armas e armaduras das bolsas comuns, relidas do jogo agora (o indice pode
-- estar atrasado; a bolsa de reagentes nao tem equipamento).
local function EachGear(fn)
    NS.Bags.Each(function(old)
        if old.bag > LastBag() then return end
        local classID = ClassOf(old.id)
        if classID and classID ~= 2 and classID ~= 4 then return end
        local entry = NS.Bags.Slot(old.bag, old.slot)
        if entry and entry.id == old.id then fn(entry) end
    end)
end

-- Pede o item ao jogo; quando chegar, a fila se refaz.
local asked = {}
local function Load(link)
    if not link then return end         -- sem link quem insiste e o Bags
    local a = asked[link] or { n = 0 }
    asked[link] = a
    if a.waiting or a.n >= LOAD_TRIES then return end
    a.n, a.waiting = a.n + 1, true
    NS.WhenItem(link, function(info)
        a.waiting = false
        if info then a.n = 0 end
        Queue.Refresh("item")
    end)
end

-------------------------------------------------------------------------------
-- Montar a fila
-------------------------------------------------------------------------------
-- Dos "nunca", so estes aparecem em "Fora da fila" (os outros nem sao assunto).
local SHOW_NEVER = { lista_nunca = true, peca_guardada = true, conjunto = true, jogo_recusa = true }

local function BestValue(item)
    local v = item.verdict
    return v.best and v[v.best] or huge         -- sem preco nenhum: nao e "barato", vai pro fim
end

local function BagOrder(a, b)
    if a.entry.bag ~= b.entry.bag then return a.entry.bag < b.entry.bag end
    return a.entry.slot < b.entry.slot
end

local function Sort(items)
    local order = Opt().order
    table.sort(items, function(a, b)
        if a.confirm ~= b.confirm then return b.confirm end
        if order == "valor" then
            local x, y = a.expected and a.expected.net or 0, b.expected and b.expected.net or 0
            if x ~= y then return x > y end
        elseif order ~= "bolsa" then
            local x, y = a.bought ~= nil, b.bought ~= nil
            if x ~= y then return x end
            if a.info.quality ~= b.info.quality then return a.info.quality < b.info.quality end
            x, y = BestValue(a), BestValue(b)
            if x ~= y then return x < y end
        end
        return BagOrder(a, b)
    end)
end

local function SetCurrent(item)
    if not item then
        current, confirm = nil, nil
        return
    end
    if not current or current.key ~= item.key then
        shownAt, confirm = NS.Clock(), nil
    end
    current = item
end

function Rebuild()
    -- em combate ou com um desencante no ar a lista antiga fica; refaz depois
    if InFight() or Busy() then return Changed() end
    local newList, newOut, waiting = {}, {}, 0
    if IsOn() and Knows() then
        EachGear(function(entry)
            local info, cost, verdict, reason, extra = Judge(entry)
            if verdict == "ok" or verdict == "confirmar" then
                newList[#newList + 1] = MakeItem(entry, info, cost, verdict, reason, extra)
            elseif verdict == "fora" or SHOW_NEVER[reason] then
                newOut[#newOut + 1] = { entry = entry, info = info, reason = reason, extra = extra,
                    text = NS.Guard.Reason(reason, extra) }
                if reason == "carregando" then
                    waiting = waiting + 1
                    Load(extra or entry.link)
                end
            end
        end)
    end
    Sort(newList)
    table.sort(newOut, BagOrder)
    list, out, loading = newList, newOut, waiting

    local keep
    for _, item in ipairs(list) do
        if current and item.key == current.key and item.guard == current.guard and item.reason == current.reason then
            keep = item
        end
    end
    SetCurrent(keep or list[1])
    if justDone then
        justDone = false
        if #list == 0 and loading == 0 then NS.Sound.Play("pronto") end
    end
    Changed()
    AutoOpen()
end

-- Refaz a fila daqui a pouco (junta varias chamadas). "agora" = ja.
function Queue.Refresh(why)
    if why == "agora" then
        NS.Safe(Rebuild)
    else
        NS.Debounce("queue.refresh", 0.2, Rebuild)
    end
end

-- Sem espaco livre e sem pilha com vaga pro material mais provavel.
local function BagsFull(item)
    if NS.Bags.Free() > 0 then return false end
    local likely = {}
    for _, y in ipairs(item and item.expected and item.expected.yields or {}) do
        if y.chance >= LIKELY then likely[y.id] = true end
    end
    local room = false
    NS.Bags.Each(function(e)
        if likely[e.id] then
            local info = NS.ItemInfo(e.id)
            if e.count < (info and info.stack or 10) then room = true end
        end
    end)
    return not room
end

-------------------------------------------------------------------------------
-- Estado
-------------------------------------------------------------------------------
function Queue.State()
    if InFight() then return "combate", NS.T("em combate: a fila espera") end
    if Busy() then
        if pending.phase == "lancando" then return "lancando", NS.T("desencantando...") end
        if pending.phase == "fechando" then return "saque", NS.T("feche o saque") end
        return "saque", NS.T("lendo o resultado")
    end
    if not Knows() then return "sem_magia", NS.T("este personagem não sabe desencantar") end
    if not IsOn() then return "parada", NS.T("a fila está desligada nas opções") end
    if Queue.IsPaused() then return "parada", NS.T("a fila está pausada") end
    local said = message and message.text
    if not current then
        if loading > 0 then return "vazia", NS.T("carregando %d itens", loading) end
        return "vazia", said or NS.T("nada para desencantar")
    end
    if confirm then return "confirmar", NS.Guard.Reason(confirm.reason, confirm.extra) end
    if BagsFull(current) then return "bolsa_cheia", NS.T("bolsa cheia") end
    return "pronta", said or NS.T("pronto para desencantar")
end

local lastSign
function Changed()
    local state, text = Queue.State()
    local parts = { state, text, current and current.key or "-", loading }
    for _, item in ipairs(list) do
        parts[#parts + 1] = item.key .. ":" .. item.entry.bag .. ":" .. item.entry.slot .. ":" .. item.guard .. ":"
            .. tostring(item.expected and item.expected.net) .. ":" .. tostring(item.verdict.best) .. ":" .. tostring(item.bought)
    end
    for _, row in ipairs(out) do parts[#parts + 1] = KeyOf(row.entry) .. ":" .. row.text end
    local sign = table.concat(parts, "\n")
    if sign == lastSign then return end
    lastSign = sign
    NS.Emit("FILA")
end

function Queue.List() return list end
function Queue.Out() return out end
function Queue.Current() return current end

function Queue.Count()
    local bought = 0
    for _, item in ipairs(list) do if item.bought then bought = bought + 1 end end
    return #list, { bought = bought }
end

-- soma liquida estimada; quantas pecas ficaram sem preco completo
function Queue.Value()
    local net, unpriced = 0, 0
    for _, item in ipairs(list) do
        net = net + (item.expected and item.expected.net or 0)
        if not (item.expected and item.expected.complete) then unpriced = unpriced + 1 end
    end
    return net, unpriced
end

function Queue.IsPaused() return Saved().paused == true end

function Queue.Pause()
    Saved().paused = true
    confirm = nil
    Changed()
end

function Queue.Resume()
    if Queue.IsPaused() then shownAt = NS.Clock() end   -- a peca volta a valer agora
    Saved().paused = false
    Queue.Refresh("agora")
end

-- Propoe a peca escolhida (guid; sem guid, a chave item.key).
function Queue.Select(guid)
    if Busy() or type(guid) ~= "string" then return false end
    for _, item in ipairs(list) do
        if item.entry.guid == guid or item.key == guid then
            SetCurrent(item)
            Changed()
            return true
        end
    end
    return false
end

-- "Desencantar mesmo assim": libera a peca nesta sessao e a propoe.
function Queue.Allow(guid)
    if not NS.Guard.Allow(guid) then return false end
    Queue.Refresh("agora")
    return Queue.Select(guid)
end

function Queue.Skip()
    if not current or Busy() then return false end
    return NS.Guard.Skip(current.entry)
end

function Queue.Never()
    if not current or Busy() then return false end
    return NS.Guard.Never(current.info.id, true)
end

function Queue.KeepPiece()
    if not current or Busy() then return false end
    if NS.Guard.Keep(current.entry.guid, true) then return true end
    Say(NS.T("este cliente não identifica a peça: use Nunca"))
    return false
end

-------------------------------------------------------------------------------
-- Diario
-------------------------------------------------------------------------------
-- liquido aos precos de agora, quantos materiais ficaram sem preco
local function Worth(mats)
    local sum, unpriced = 0, 0
    for id, qty in pairs(mats) do
        local price = NS.Prices.Get(id) or NS.Prices.Converted(id)
        if price then sum = sum + price * qty else unpriced = unpriced + 1 end
    end
    local de = NS.DB().de
    if type(de) == "table" and de.keepMats == true then return floor(sum), unpriced end
    return NS.Prices.Net(sum), unpriced
end

-- loot nil = resultado nao lido: conta o desencante, sem valor nem custo (nao
-- da pra dizer se deu lucro).
local function AddLog(p, loot)
    local s = Saved()
    local row = { t = NS.Now(), id = p.id, link = p.link, mats = loot or {}, worth = 0, profit = 0, cost = p.bought }
    if loot then
        row.worth, row.unpriced = Worth(loot)
        row.profit = row.worth - (p.bought or 0)
    else
        row.unread = true
    end
    table.insert(s.log, 1, row)
    for i = #s.log, LOG_MAX + 1, -1 do s.log[i] = nil end
    local total = s.total
    total.n = (Num(total.n) or 0) + 1
    if loot then
        total.worth = (Num(total.worth) or 0) + row.worth
        total.cost = (Num(total.cost) or 0) + (p.bought or 0)
        for id, qty in pairs(loot) do total.mats[id] = (Num(total.mats[id]) or 0) + qty end
    end
    if (Num(s.since) or 0) <= 0 then s.since = row.t end
    return row
end

local function CleanMats(mats)
    local copy = {}
    for id, qty in pairs(type(mats) == "table" and mats or {}) do
        if Num(id) and Num(qty) then copy[id] = qty end
    end
    return copy
end

-- Novo primeiro. Devolve copias; linha estragada fica de fora.
function Queue.Log(limit)
    limit = Num(limit) or LOG_MAX
    local rows = {}
    for _, r in ipairs(Saved().log) do
        if #rows >= limit then break end
        if type(r) == "table" and Num(r.t) then
            rows[#rows + 1] = { t = r.t, id = Num(r.id), link = Text(r.link), mats = CleanMats(r.mats),
                worth = Num(r.worth) or 0, cost = Num(r.cost), profit = Num(r.profit) or 0,
                unpriced = Num(r.unpriced) or 0, unread = r.unread == true or nil }
        end
    end
    return rows
end

local function RangeStart(range)
    local now = NS.Now()
    if range == "sessao" then return Num(Saved().session) or 0 end
    if range == "7dias" then return now - 7 * 86400 end
    if range == "hoje" then
        local d = date("*t", now)
        return now - (d.hour * 3600 + d.min * 60 + d.sec)
    end
    return nil
end

-- range = "sessao" | "hoje" | "7dias" | "tudo". "tudo" vem do total salvo, que
-- continua contando quando o diario passa de 500 linhas.
function Queue.Totals(range)
    local from = RangeStart(range)
    if not from then
        local t = Saved().total
        local worth, cost = Num(t.worth) or 0, Num(t.cost) or 0
        return { n = Num(t.n) or 0, worth = worth, cost = cost, profit = worth - cost, mats = CleanMats(t.mats) }
    end
    local sum = { n = 0, worth = 0, cost = 0, profit = 0, mats = {} }
    for _, r in ipairs(Queue.Log()) do
        if r.t >= from then
            sum.n = sum.n + 1
            if not r.unread then
                sum.worth, sum.cost = sum.worth + r.worth, sum.cost + (r.cost or 0)
                for id, qty in pairs(r.mats) do sum.mats[id] = (sum.mats[id] or 0) + qty end
            end
        end
    end
    sum.profit = sum.worth - sum.cost
    return sum
end

-------------------------------------------------------------------------------
-- Botao: armar e desarmar
-------------------------------------------------------------------------------
local ATTRIBUTES = { "type", "spell", "macrotext", "unit", "target-bag", "target-slot", "useOnKeyDown" }

-- So fora de combate (quem chama confere).
local function Disarm()
    for _, name in ipairs(ATTRIBUTES) do button:SetAttribute(name, nil) end
end

local function SafeDisarm()
    if button and not NS.InCombat() then NS.Safe(Disarm) end
end

local function SpellName()
    local get = C_Spell and C_Spell.GetSpellName
    local ok, name
    if type(get) == "function" then ok, name = pcall(get, DISENCHANT) end
    return ok and Text(name) or "Disenchant"
end

-- "type" por ultimo: enquanto ele falta, o botao nao faz nada.
local function Arm(entry)
    button:SetAttribute("useOnKeyDown", false)
    if Queue.CAST_MODE == "macro" then
        button:SetAttribute("macrotext", "/cast " .. SpellName() .. "\n/use " .. entry.bag .. " " .. entry.slot)
        button:SetAttribute("type", "macro")
        return
    end
    button:SetAttribute("spell", DISENCHANT)
    button:SetAttribute("unit", "none")
    button:SetAttribute("target-bag", entry.bag)
    button:SetAttribute("target-slot", entry.slot)
    button:SetAttribute("type", "spell")
end

-- janelas que poem ou tiram material das bolsas sem ser o desencante
local function BagWindowOpen()
    if windows.trade or windows.mail or windows.bank or windows.guildbank or windows.merchant then return true end
    return Shown("TradeFrame") or Shown("MailFrame") or Shown("BankFrame") or Shown("GuildBankFrame") or Shown("MerchantFrame")
end

local function LootOpen()
    if Shown("LootFrame") then return true end
    if lootOpen and GetNumLootItems then
        local ok, n = pcall(GetNumLootItems)
        if ok and Num(n) == 0 then lootOpen = false end     -- o aviso de fechar se perdeu
    end
    return lootOpen
end

-------------------------------------------------------------------------------
-- Falhas do lancamento
-------------------------------------------------------------------------------
local errors = {}       -- ultimas mensagens vermelhas do jogo: { text, at }

local function KindOf(text)
    if text == Text(SPELL_FAILED_CANT_BE_DISENCHANTED) then return "nao_da" end
    if text == Text(SPELL_FAILED_CANT_BE_DISENCHANTED_SKILL) or text == Text(SPELL_FAILED_LOW_CASTLEVEL) then return "pericia" end
end

-- ultima mensagem do intervalo, e se alguma diz algo sobre a peca
local function ErrorBetween(from, to)
    local text, kind
    for _, e in ipairs(errors) do
        if e.at >= from - EPS and e.at <= to + EPS then
            text, kind = e.text, KindOf(e.text) or kind
        end
    end
    return text, kind
end

-- So uma recusa clara do jogo mexe nas listas. -> true se foi o caso
local function ApplyRefusal(p, kind)
    if kind == "nao_da" then
        NS.Guard.Cant(p.id, true)
        Say(NS.T("o jogo não deixa desencantar este item"))
        return true
    elseif kind == "pericia" then
        NS.Guard.Skip(p.entry)
        Say(NS.T("falta perícia de Encantamento"))
        return true
    end
    return false
end

local function CastFailed(p)
    local at = NS.Clock()
    pending, confirm = nil, nil
    -- sem pressa: a trava da peca sai um instante depois, e refazer ja tiraria
    -- da frente a peca que so falhou (o aperto confere tudo de novo)
    Changed()
    Queue.Refresh("falha")
    local text, kind = ErrorBetween(at - ERROR_NEAR, at)
    if ApplyRefusal(p, kind) then return end
    if text then Say(text) end
    -- a mensagem do jogo pode vir logo depois
    NS.After(ERROR_NEAR, function()
        local later, laterKind = ErrorBetween(at - ERROR_NEAR, at + ERROR_NEAR)
        if ApplyRefusal(p, laterKind) then return end
        if not pending then Say(later or NS.T("o lançamento falhou")) end
    end)
end

-- 1,5 s armado e o jogo nao lancou nada.
local function NotSent(p)
    if pending ~= p or p.phase ~= "armado" then return end
    pending = nil
    -- tecla ainda apertada: talvez o jogo so aja ao soltar
    if p.press.down and not p.press.released then return Changed() end
    local text, kind = ErrorBetween(p.armedAt, NS.Clock())
    if ApplyRefusal(p, kind) then return end
    local said = NS.T("o jogo não lançou: tente de novo")
    Say(text and (said .. " (" .. text .. ")") or said)
end

-------------------------------------------------------------------------------
-- O aperto
-------------------------------------------------------------------------------
-- Qual aperto e este? Descer comeca um; subir pertence ao que desceu.
local function PressOf(down)
    local now = NS.Clock()
    if not down and press and press.down and not press.released then
        press.released = true
        -- segurou demais: o que esta na tela pode nao ser mais o que ele viu
        if now - press.at > PAIR + EPS then press.dead = true end
        return press
    end
    pressCount = pressCount + 1
    press = { id = pressCount, at = now, down = down and true or false, released = not down }
    return press
end

local function OpenWindow()
    local w = NS.UI and NS.UI.QueueWindow
    if w and type(w.Open) == "function" then
        NS.Safe(w.Open, false)
    else
        NS.Print("Abra a janela da fila para ver a peça antes de desencantar.")
    end
end

-- Todas as conferencias, na ordem da spec. true = armou.
local function TryArm(p)
    local now = NS.Clock()
    if not button:IsVisible() then OpenWindow() return false end                        -- 3
    if Busy() then return false end                                                     -- 4
    if not Knows() then Say(NS.T("este personagem não sabe desencantar")) return false end
    if not IsOn() then Say(NS.T("a fila está desligada nas opções")) return false end
    if Queue.IsPaused() then Say(NS.T("a fila está pausada")) return false end
    if not current then Say(NS.T("nada para desencantar")) return false end
    if lastArm and lastArm.press ~= p.id and p.at - lastArm.at < AFTER_ARM - EPS then return false end      -- 5
    if p.at - shownAt < AFTER_SHOW - EPS then return false end
    if p.pin and p.pin ~= PinOf(current.entry) then return false end
    p.pin = PinOf(current.entry)
    if Answers(UnitCastingInfo, "player") or Answers(UnitChannelInfo, "player") then    -- 6
        Say(NS.T("espere o lançamento atual"))
        return false
    end
    if GetUnitSpeed then                                                                -- 7
        local ok, speed = pcall(GetUnitSpeed, "player")
        if ok and (Num(speed) or 0) > 0 then Say(NS.T("pare de andar")) return false end
    end
    if LootOpen() then Say(NS.T("feche o saque")) return false end                      -- 8
    if Answers(GetCursorInfo) or Answers(SpellIsTargeting) then                         -- 9
        Say(NS.T("solte o que está no cursor"))
        return false
    end
    if BagsFull(current) then Say(NS.T("bolsa cheia")) return false end                 -- 10

    -- 11: a mesma peca, relida agora
    local old = current.entry
    local entry
    if NS.Bags.Same(old) then
        entry = NS.Bags.Slot(old.bag, old.slot)
    else
        entry = NS.Bags.Find(old.guid, old.link)
    end
    if not entry or entry.bag > LastBag() or entry.link ~= old.link or entry.guid ~= old.guid
        or entry.id ~= old.id or entry.bound ~= old.bound then
        Rebuild()
        Say(NS.T("as bolsas mudaram: confira o item"))
        return false
    end

    -- 12: o Guard de novo, com o que acabou de ser lido
    local info, cost, verdict, reason, extra = Judge(entry)
    if verdict ~= "ok" and verdict ~= "confirmar" then
        Rebuild()
        Say(NS.Guard.Reason(reason, extra))
        return false
    end
    current = MakeItem(entry, info, cost, verdict, reason, extra)
    for i, item in ipairs(list) do
        if PinOf(item.entry) == p.pin and item.entry.bag == old.bag and item.entry.slot == old.slot then list[i] = current end
    end

    -- 13: segundo aperto. Aperto cedo demais recomeca a contagem, pra quem
    -- martela a tecla nunca confirmar sem querer.
    if verdict == "confirmar" and p.confirmed ~= p.pin then
        local since = confirm and confirm.pin == p.pin and confirm.press ~= p.id and p.at - confirm.at or nil
        if not since or since < CONFIRM_MIN - EPS or since > CONFIRM_MAX + EPS then
            local mine = { pin = p.pin, press = p.id, at = p.at, reason = reason, extra = extra }
            confirm = mine
            NS.After(CONFIRM_MAX, function()
                if confirm == mine then
                    confirm = nil
                    Changed()
                end
            end)
            return false
        end
        p.confirmed = p.pin
    end

    -- 14
    local mine = {
        phase = "armado", press = p, key = current.key, entry = entry, guid = entry.guid, link = entry.link,
        id = info.id, info = info, bag = entry.bag, slot = entry.slot, bought = cost,
        mats = NS.Bags.Snapshot(NS.Mats.All()), armedAt = now, tainted = BagWindowOpen(),
    }
    Arm(entry)
    pending, confirm, message = mine, nil, nil
    lastArm = { press = p.id, at = now }
    NS.After(SENT_WAIT, function() NotSent(mine) end)
    return true
end

local function PreClick(_, mouse, down)
    -- outro botao do mouse nao desencanta; o botao ja esta vazio
    if mouse ~= nil and mouse ~= "LeftButton" then return SafeDisarm() end
    local p = PressOf(down)
    if InFight() then                                                                   -- 1
        p.dead = true
        return
    end
    Disarm()                                                                            -- 2
    if p.dead or p.sent then return end
    local ok, armed = NS.Safe(TryArm, p)
    if ok and armed then return Changed() end
    -- recusado (ou erro no meio): nada armado, e a outra fase nao tenta de novo
    p.dead = true
    Disarm()
    if not ok then Say(NS.Guard.Reason("erro")) end
    Changed()
end

local function PostClick()
    if NS.InCombat() then
        NS.AfterCombat(SafeDisarm)      -- nao acontece: combate nao comeca no meio de um clique
        return
    end
    Disarm()
end

local function CreateButton()
    -- mora num quadro escondido ate uma janela pedir: assim a tecla existe
    -- desde o login, e com a janela fechada so abre a janela
    local home = CreateFrame("Frame", nil, UIParent)
    home:Hide()
    button = CreateFrame("Button", "EncantadorDEButton", home, "SecureActionButtonTemplate")
    button:Hide()
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetScript("PreClick", NS.Wrap(PreClick))
    button:SetScript("PostClick", NS.Wrap(PostClick))
    -- a peca acabou de aparecer: conta o tempo de o jogador ver
    button:HookScript("OnShow", function() shownAt = NS.Clock() end)
end

-- O botao unico. parent = quadro que passa a mostra-lo (so fora de combate; em
-- combate troca quando a luta acabar). nil em combate se ainda nao existe.
function Queue.Button(parent)
    if parent then buttonParent = parent end
    if not button then
        if NS.InCombat() then
            NS.AfterCombat(function() Queue.Button() end)
            return nil
        end
        CreateButton()
    end
    if buttonParent then
        NS.AfterCombat(function()
            if buttonOwner == buttonParent then return end
            buttonOwner = buttonParent
            button:SetParent(buttonOwner)
            button:Show()
            shownAt = NS.Clock()
        end)
    end
    return button
end

-------------------------------------------------------------------------------
-- Resultado
-------------------------------------------------------------------------------
-- A peca saiu das bolsas?
local function Gone(p)
    if p.guid then return NS.Bags.Find(p.guid, p.link) == nil end
    local now = NS.Bags.Slot(p.bag, p.slot)
    return not now or now.link ~= p.link
end

-- Le a janela de saque: so material; dinheiro e o resto passam batido.
local function ReadLoot(p)
    if p.lootClosed or not GetNumLootItems then return end
    local ok, n = pcall(GetNumLootItems)
    local found = {}
    for i = 1, min(100, ok and Num(n) or 0) do
        local okLink, link = pcall(GetLootSlotLink, i)
        local id = okLink and NS.ItemIDFrom(Text(link)) or nil
        if id and NS.Mats.Is(id) then
            local okInfo, _, _, qty = pcall(GetLootSlotInfo, i)
            qty = okInfo and Num(qty) or 0
            if qty >= 1 then found[id] = (found[id] or 0) + qty end
        end
    end
    -- READY e OPENED leem a mesma janela (a segunda vez ja pode faltar coisa)
    for id, qty in pairs(found) do
        p.loot = p.loot or {}
        p.loot[id] = max(p.loot[id] or 0, qty)
    end
end

local function Gained(p)
    if p.tainted or BagWindowOpen() then return nil end
    local gain
    for id, change in pairs(NS.Bags.Delta(p.mats)) do
        if change > 0 then
            gain = gain or {}
            gain[id] = change
        end
    end
    return gain
end

-- Acabou: esquece a peca destruida e propoe a proxima.
local function CastDone(p)
    pending, current, confirm = nil, nil, nil
    for i = #list, 1, -1 do
        if list[i].key == p.key then table.remove(list, i) end
    end
    justDone = true
    Rebuild()
end

local function WaitLootClose(p)
    if pending ~= p then return end
    if not LootOpen() then return CastDone(p) end
    NS.After(0.2, function() WaitLootClose(p) end)
end

local function Announce(p, row)
    if Opt().chat == false then return end
    local parts = {}
    for id, qty in pairs(row.mats) do parts[#parts + 1] = { id = id, text = qty .. "x " .. NS.Mats.Name(id) } end
    table.sort(parts, function(a, b) return NS.Mats.Order(a.id) < NS.Mats.Order(b.id) end)
    for i, part in ipairs(parts) do parts[i] = part.text end
    local worth = row.worth > 0 and NS.Money(row.worth) or NS.T("sem preço")
    NS.Print("Desencantado: %s -> %s (%s)", p.link, table.concat(parts, ", "), worth)
end

local function Record(p, loot)
    p.phase = "fechando"            -- antes de avisar os outros: nunca anota duas vezes
    if loot then NS.Safe(NS.Learn.Record, p.info, loot) end
    local ok, row = NS.Safe(AddLog, p, loot)
    if NS.Scan and type(NS.Scan.Consumed) == "function" then NS.Safe(NS.Scan.Consumed, p) end
    if ok and loot then NS.Safe(Announce, p, row) end
    WaitLootClose(p)
    Changed()
end

local function TryResult()
    local p = pending
    if not p or p.phase ~= "saque" or not Gone(p) then return end
    local loot = p.loot or Gained(p)
    if loot then Record(p, loot) end
end

local function ResultTimeout(p)
    if pending ~= p or p.phase ~= "saque" then return end
    -- janela de saque aberta (ou recem-fechada): o jogador ainda nao pegou
    if LootOpen() or NS.Clock() - lootClosedAt < 1.5 then
        NS.After(1, function() ResultTimeout(p) end)
        return
    end
    TryResult()
    if pending ~= p or p.phase ~= "saque" then return end
    if Gone(p) then
        Say(NS.T("desencantado, mas não consegui ler o resultado"))
        Record(p, nil)
    else
        pending = nil
        Rebuild()
        Say(NS.T("o item continua na bolsa: nada foi registrado"))
    end
end

-------------------------------------------------------------------------------
-- Eventos do lancamento
-------------------------------------------------------------------------------
-- true / false / nil (secreto)
local function IsDisenchant(spellID)
    if NS.IsSecret(spellID) then return nil end
    return tonumber(spellID) == DISENCHANT
end

local function IsPlayer(unit) return not NS.IsSecret(unit) and unit == "player" end

local function IsOurs(p, castGUID, spellID)
    local is = IsDisenchant(spellID)
    if is == false then return false end
    local guid = Text(castGUID)
    if p.castGUID and guid then return p.castGUID == guid end
    return is == true or p.blind == true
end

local function CastLost(p)
    if pending ~= p or p.phase ~= "lancando" then return end
    if Answers(UnitCastingInfo, "player") then
        NS.After(2, function() CastLost(p) end)
        return
    end
    pending = nil
    Rebuild()
    Say(NS.T("o lançamento falhou"))
end

local function StartCast(p, castGUID)
    p.phase, p.castGUID = "lancando", Text(castGUID)
    if p.press then p.press.sent = true end
    NS.After(CAST_WAIT, function() CastLost(p) end)
    Changed()
end

NS.On("UNIT_SPELLCAST_SENT", function(_, unit, _, castGUID, spellID)
    if not IsPlayer(unit) then return end
    local is = IsDisenchant(spellID)
    if is == false then return end
    if pending then
        -- magia secreta logo depois de armar: e a nossa (na duvida, trava o botao)
        if pending.phase == "armado" and (is or NS.Clock() - pending.armedAt <= 1) then
            pending.blind = is == nil
            StartCast(pending, castGUID)
        end
    elseif is then
        manual = { castGUID = Text(castGUID), mats = NS.Bags.Snapshot(NS.Mats.All()), tainted = BagWindowOpen() }
    end
end)

-- Desencante feito a mao: a peca e a unica travada que desencanta. So aprende.
local function FindManual(m, again)
    if manual ~= m or pending then return end
    local found, many
    EachGear(function(entry)
        local info = entry.locked and entry.link and NS.ItemInfo(entry.link)
        if info and NS.DE.CanDisenchant(info) then
            many = found ~= nil
            found = { entry = entry, info = info }
        end
    end)
    if not found and not again then
        NS.After(0.3, function() FindManual(m, true) end)       -- a trava pode chegar depois
        return
    end
    manual = nil
    if not found or many then return end
    local e = found.entry
    pending = { manual = true, key = KeyOf(e), entry = e, guid = e.guid, link = e.link, id = found.info.id, info = found.info,
        bag = e.bag, slot = e.slot, bought = Cost(e), mats = m.mats, tainted = m.tainted, armedAt = NS.Clock() }
    StartCast(pending, m.castGUID)
end

NS.On("UNIT_SPELLCAST_START", function(_, unit, castGUID, spellID)
    if IsPlayer(unit) and manual and IsOurs(manual, castGUID, spellID) then FindManual(manual) end
end)

NS.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, castGUID, spellID)
    if not IsPlayer(unit) then return end
    if manual and IsOurs(manual, castGUID, spellID) then manual = nil end
    local p = pending
    if not p or (p.phase ~= "armado" and p.phase ~= "lancando") or not IsOurs(p, castGUID, spellID) then return end
    p.phase = "saque"
    if p.press then p.press.sent = true end
    if lootOpen and NS.Clock() - lootAt <= 0.5 then ReadLoot(p) end
    NS.After(RESULT_WAIT, function() ResultTimeout(p) end)
    Changed()
    TryResult()
end)

local function OnFailed(_, unit, castGUID, spellID)
    if not IsPlayer(unit) then return end
    if manual and IsOurs(manual, castGUID, spellID) then manual = nil end
    local p = pending
    if not p or (p.phase ~= "armado" and p.phase ~= "lancando") or not IsOurs(p, castGUID, spellID) then return end
    if p.press then p.press.sent = true end         -- este aperto ja teve a vez dele
    CastFailed(p)
end
NS.On("UNIT_SPELLCAST_FAILED", OnFailed)
NS.On("UNIT_SPELLCAST_FAILED_QUIET", OnFailed)
NS.On("UNIT_SPELLCAST_INTERRUPTED", OnFailed)

NS.On("UI_ERROR_MESSAGE", function(_, kind, text)
    text = Text(text) or Text(kind)
    if not text then return end
    errors[#errors + 1] = { text = text, at = NS.Clock() }
    if #errors > 8 then table.remove(errors, 1) end
end)

-------------------------------------------------------------------------------
-- Eventos do saque e das janelas
-------------------------------------------------------------------------------
local function OnLoot()
    lootOpen, lootAt = true, NS.Clock()
    if pending and pending.phase == "saque" then
        ReadLoot(pending)
        TryResult()
    end
end
NS.On("LOOT_READY", OnLoot)
NS.On("LOOT_OPENED", OnLoot)
NS.On("LOOT_CLOSED", function()
    lootOpen, lootClosedAt = false, NS.Clock()
    local p = pending
    if not p then return end
    if p.phase == "saque" then
        p.lootClosed = p.loot ~= nil        -- outra janela depois desta nao e do desencante
        TryResult()
    elseif p.phase == "fechando" then
        WaitLootClose(p)
    end
end)

local WINDOWS = {
    trade = { "TRADE_SHOW", "TRADE_CLOSED" }, mail = { "MAIL_SHOW", "MAIL_CLOSED" },
    bank = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }, guildbank = { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" },
    merchant = { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, ah = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" },
}
for name, events in pairs(WINDOWS) do
    NS.On(events[1], function()
        windows[name] = true
        if name == "ah" then return end
        if pending then pending.tainted = true end
        if manual then manual.tainted = true end
    end)
    NS.On(events[2], function()
        windows[name] = nil
        NS.Debounce("queue.auto", 0.5, AutoOpen)
    end)
end

NS.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
    lootOpen = false
    wipe(windows)
    local s = Saved()
    if (not NS.IsSecret(isInitialLogin) and isInitialLogin == true) or (Num(s.session) or 0) <= 0 then
        s.session = NS.Now()
    end
    Queue.Refresh("mundo")
end)

-------------------------------------------------------------------------------
-- Janela pequena: abrir sozinha e sumir em combate
-------------------------------------------------------------------------------
local function Window()
    local w = NS.UI and NS.UI.QueueWindow
    return type(w) == "table" and w or nil
end

local function WindowShown()
    local w = Window()
    if w and type(w.IsShown) == "function" then return Answers(w.IsShown) end
    return button ~= nil and Answers(button.IsVisible, button)
end

local snoozeUntil = 0
local snoozed = {}          -- { [guid ou link] = quantas } do que ja estava na fila

local function Contents()
    local set = {}
    for _, item in ipairs(list) do
        local k = PinOf(item.entry)
        set[k] = (set[k] or 0) + 1
    end
    return set
end

-- O jogador fechou a janela no X: nao abre sozinha por fila.snooze minutos, ou
-- ate chegar uma peca nova. (Chamado por UI/QueueWindow.lua.)
function Queue.Snooze()
    local wait = 60 * min(30, max(1, Num(Opt().snooze) or 5))
    snoozeUntil, snoozed = NS.Clock() + wait, Contents()
    NS.After(wait, function() AutoOpen() end)
end

function AutoOpen()
    if Opt().auto ~= true or not IsOn() or Queue.IsPaused() or #list == 0 then return end
    if InFight() or Busy() or BagWindowOpen() or windows.ah or Shown("AuctionHouseFrame") then return end
    if Answers(IsInInstance) then return end
    local w = Window()
    if not w or type(w.Open) ~= "function" or WindowShown() then return end
    if NS.Clock() < snoozeUntil - EPS then
        local new = false
        for k, n in pairs(Contents()) do if n > (snoozed[k] or 0) then new = true end end
        if not new then return end
    end
    -- conta como adiada desde ja: se o jogador fechar, nao reabre no segundo seguinte
    Queue.Snooze()
    NS.Safe(w.Open, true)
end

local hidByCombat = false
NS.On("PLAYER_REGEN_DISABLED", function()
    fighting = NS.Clock()
    confirm = nil
    SafeDisarm()                -- neste evento o jogo ainda deixa
    local ui, w = NS.DB().ui, Window()
    if ui.hideCombat ~= false and w and type(w.Close) == "function" and not NS.InCombat() and WindowShown() then
        NS.Safe(w.Close, "combate")
        hidByCombat = not WindowShown()
    end
    Changed()
end)
NS.On("PLAYER_REGEN_ENABLED", function()
    fighting = nil
    shownAt = NS.Clock()
    SafeDisarm()
    Queue.Refresh("agora")
    local w = Window()
    if hidByCombat and w and type(w.Open) == "function" then NS.Safe(w.Open, true) end
    hidByCombat = false
end)

-------------------------------------------------------------------------------
-- Gatilhos
-------------------------------------------------------------------------------
NS.Listen("BOLSAS", function()
    TryResult()
    Queue.Refresh("bolsas")
end)
for _, signal in ipairs({ "PRECOS", "APRENDIZADO", "COMPRAS_DE", "RECEITAS" }) do
    NS.Listen(signal, function() Queue.Refresh(signal) end)
end
NS.On("SPELLS_CHANGED", function() Queue.Refresh("magias") end)

-- Lista ou qualidade mudou: tira a proposta na hora, sem esperar.
local AT_ONCE = { q2 = true, q3 = true, q4 = true, never = true, keep = true, cant = true, skip = true, allow = true, on = true }
NS.Listen("OPCAO", function(_, section, key)
    if section ~= "guard" and section ~= "fila" and section ~= "de" then return end
    Queue.Refresh(AT_ONCE[key] and "agora" or "opcao")
end)

NS.OnLogin(function()
    NS.AfterCombat(function() Queue.Button() end)
    Queue.Refresh("login")
end)

NS.Slash("pausar", function()
    if Queue.IsPaused() then Queue.Resume() else Queue.Pause() end
    NS.Print(Queue.IsPaused() and "Fila de desencantar pausada." or "Fila de desencantar andando.")
end, "pausa ou retoma a fila de desencantar")

NS.Locale.Add({
    ["em combate: a fila espera"] = "in combat: the queue waits",
    ["desencantando..."] = "disenchanting...",
    ["feche o saque"] = "close the loot window",
    ["lendo o resultado"] = "reading the result",
    ["este personagem não sabe desencantar"] = "this character cannot disenchant",
    ["a fila está desligada nas opções"] = "the queue is switched off in the options",
    ["a fila está pausada"] = "the queue is paused",
    ["carregando %d itens"] = "loading %d items",
    ["nada para desencantar"] = "nothing to disenchant",
    ["bolsa cheia"] = "bags are full",
    ["pronto para desencantar"] = "ready to disenchant",
    ["este cliente não identifica a peça: use Nunca"] = "this client cannot tell pieces apart: use Never",
    ["o jogo não deixa desencantar este item"] = "the game does not allow disenchanting this item",
    ["falta perícia de Encantamento"] = "your Enchanting skill is too low",
    ["o lançamento falhou"] = "the cast failed",
    ["o jogo não lançou: tente de novo"] = "the game did not cast: try again",
    ["Abra a janela da fila para ver a peça antes de desencantar."] = "Open the queue window to see the piece before disenchanting it.",
    ["espere o lançamento atual"] = "wait for the current cast",
    ["pare de andar"] = "stop moving",
    ["solte o que está no cursor"] = "drop what is on the cursor",
    ["as bolsas mudaram: confira o item"] = "the bags changed: check the item",
    ["sem preço"] = "no price",
    ["Desencantado: %s -> %s (%s)"] = "Disenchanted: %s -> %s (%s)",
    ["desencantado, mas não consegui ler o resultado"] = "disenchanted, but I could not read the result",
    ["o item continua na bolsa: nada foi registrado"] = "the item is still in the bag: nothing was recorded",
    ["Fila de desencantar pausada."] = "Disenchant queue paused.",
    ["Fila de desencantar andando."] = "Disenchant queue running.",
    ["pausa ou retoma a fila de desencantar"] = "pauses or resumes the disenchant queue",
})
