-- Encantador - grupo: convites, quem entrou, quem saiu, boas-vindas.
-- Nada aqui chama funcao protegida: InviteUnit e AcceptGroup sao liberadas.
-- Contrato em docs/arq/40-atendimento.md, secoes 0 e 6.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next
local floor, max, min = math.floor, math.max, math.min

local Group = {}
NS.Group = Group

NS.Defaults("svc", {
    maxParty = 5, bypassMax = false, toRaid = false, inviteDelay = 0, msgDelay = 0, reinvite = 3,
    trimRealm = false, inviteWhisper = true, favOnly = false, autoGeneral = false, skipCities = false,
    cityCheck = false, minLevelOn = false, minLevel = 60, warnNoMatch = true, invWord = true,
    welcome = true, welcomeManual = true, welcomeWhisper = false, welcomeHelp = false,
    orderOnJoin = true, delayOrder = false, accept = false, acceptOnly = true,
})
NS.Defaults("estado", { autoInvite = false }, true)

local AUTO = { pedido = true, palavra = true, pergunta = true, mago = true }
local GAP = 0.5                 -- entre dois convites
local ANSWER_TIME = 60          -- convite sem resposta ocupa vaga por este tempo
local ECHO_TIME = 1.5           -- espera da linha do jogo antes de sussurrar
local LEADER_TIME = 10
local VERIFIED = 900
local NOTICE_AGAIN = "clique de novo para convidar assim mesmo"

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Results(ok, ...)
    if ok then return ... end
end

local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end

-- API do jogo: existe? deu erro? valor secreto? tudo vira nil
local function Game(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function Str(v)
    if NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function Table(v)
    return type(v) == "table" and v or {}
end

local function Setting(key, low, high)
    local v = tonumber(NS.DB().svc[key]) or low
    return max(low, min(high, v))
end

local function Lower(text)
    return (NS.Vocab and NS.Vocab.Lower and NS.Vocab.Lower(text)) or text:lower()
end

local function Key(name)
    name = Str(name)
    if not name then return nil end
    if NS.People and NS.People.Key then return Call("People", "Key", name) end
    local key = Lower(strtrim((NS.ShortName(name):gsub("%s+", " "))))
    return key ~= "" and key or nil
end

local function Same(a, b)
    if NS.People and NS.People.Same then return Call("People", "Same", a, b) == true end
    return Key(a) ~= nil and Key(a) == Key(b)
end

local function Working()
    if not (NS.Chat and NS.Chat.Working) then return false end
    return Call("Chat", "Working") == true
end

local function OrderOf(name)
    local order = Call("Orders", "Get", Key(name))
    return type(order) == "table" and order or nil
end

local function Changed(order)
    if order and order.key then NS.Emit("PEDIDOS", order.key) end
end

local function Notice(order, text)
    if not order then return end
    order.notice = text
    Changed(order)
end

-------------------------------------------------------------------------------
-- Grupo agora
-------------------------------------------------------------------------------
local function InGroup() return Game(IsInGroup) and true or false end
local function InRaid() return Game(IsInRaid) and true or false end

local function Size()
    return max(1, tonumber(Game(GetNumGroupMembers)) or 0)
end

local function BadName(name)
    return not name or name == "" or name == "Unknown" or name == UNKNOWNOBJECT or name == UNKNOWN
end

local function UnitFull(unit)
    if NS.People and NS.People.UnitFull then return Str(Call("People", "UnitFull", unit)) end
    return Str(Game(GetUnitName, unit, true))
end

-- { chave = nome } dos outros membros, e quantos ainda vieram sem nome
local function ReadRoster()
    local out, unnamed = {}, 0
    if not InGroup() then return out, 0 end
    local raid = InRaid()
    local n = raid and Size() or Size() - 1
    local me = Call("People", "Me")
    for i = 1, n do
        local unit = (raid and "raid" or "party") .. i
        if not Game(UnitIsUnit, unit, "player") then
            local name = UnitFull(unit)
            if BadName(name) and raid then name = Str(Game(GetRaidRosterInfo, i)) end
            local key = not BadName(name) and Key(name) or nil
            if not key then
                unnamed = unnamed + 1
            elseif key ~= me then
                out[key] = name
            end
        end
    end
    return out, unnamed
end

-- os outros membros do grupo (eu nao entro na lista)
function Group.Members()
    return (ReadRoster())
end

function Group.Has(name)
    local key = Key(name)
    if not key then return false end
    local members = ReadRoster()
    if members[key] then return true end
    for _, other in pairs(members) do
        if Same(other, name) then return true end
    end
    return false
end

function Group.IsLeader()
    return InGroup() and Game(UnitIsGroupLeader, "player") == true
end

local function CanInvite()
    return not InGroup() or Group.IsLeader() or Game(UnitIsGroupAssistant, "player") == true
end

local function OtherLeader()
    local raid = InRaid()
    for i = 1, raid and Size() or Size() - 1 do
        local unit = (raid and "raid" or "party") .. i
        if not Game(UnitIsUnit, unit, "player") and Game(UnitIsGroupLeader, unit) == true then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Convites feitos: sent[chave] = { name, why, clock, answered, told, dead }
-------------------------------------------------------------------------------
local sent, lastInvite, toldCity = {}, {}, {}
local cleared = {}              -- entrou no grupo: o convite antigo nao segura mais
local queue = {}                -- { key, name, why, at }
local lastSend = -100
local converting = false

-- depois de 2 min nenhuma resposta do jogo pode ser daquele convite
local function Prune()
    for key, entry in pairs(sent) do
        if NS.Clock() - entry.clock >= 120 then sent[key] = nil end
    end
end

local function Outstanding(exceptKey)
    local n, now = 0, NS.Clock()
    Prune()
    for key, entry in pairs(sent) do
        local age = now - entry.clock
        if key ~= exceptKey and not entry.answered and age < ANSWER_TIME then
            n = n + 1
        end
    end
    return n
end

local function Limit(why)
    local svc = NS.DB().svc
    local limit = floor(Setting("maxParty", 2, 40))
    if why == "palavra" and svc.bypassMax then limit = 40 end
    if limit > 5 and not InRaid() and not svc.toRaid then limit = 5 end
    return limit
end

function Group.Free()
    return max(0, Limit() - Size() - Outstanding())
end

local function LastInvite(key, order)
    local last = lastInvite[key]
    local saved = order and tonumber(order.invitedAt)
    if saved and saved <= NS.Now() and saved > (cleared[key] or 0) and (not last or saved > last) then last = saved end
    return last
end

-- passos 1 a 5 do convite, sem mexer em nada -> bool, motivo, codigo
local function Check(name, why)
    local key = Key(name)
    if not key or key == "" or #name > 80 or name:find("[|%c\"]") then return false, NS.T("nome inválido") end
    if key == Call("People", "Me") or Call("People", "IsMe", name) == true then return false, NS.T("é você mesmo") end
    if Group.Has(name) then return false, NS.T("já está no seu grupo") end
    local auto = AUTO[why]
    if auto then
        -- dois addons convidando a mesma pessoa: com o antigo ligado, so por clique
        local old = NS.OldAddon()
        if old then return false, NS.T("%s também está ligado: só por clique", old) end
        if NS.Char().estado.pause then return false, NS.T("convites pausados") end
        if not Working() then return false, NS.T("atendimento desligado agora") end
        if Call("People", "Ignored", name) then return false, NS.T("jogador ignorado") end
    end
    if not CanInvite() then return false, NS.T("você não é o líder") end
    if Size() + Outstanding(key) >= Limit(why) then return false, NS.T("grupo cheio"), "cheio" end
    local last = LastInvite(key, OrderOf(name))
    if last then
        local wait = auto and max(ANSWER_TIME, Setting("reinvite", 0, 30) * 60) or 3
        local age = NS.Now() - last
        if age < wait then return false, NS.T("convidado há %d s", age) end
    end
    return true
end

local function Whisper(key, name, vars, text, byHand)
    return Call("Msg", "Send", key, { name = name }, vars or {},
        { auto = not byHand, route = "sussurro", text = text })
end

-- grupo cheio: quem so postou num canal nao recebe sussurro por isso
local function Refused(name, why, reason, code)
    if code == "cheio" then
        local told = why ~= "pedido" and Working() and Whisper("full", name)
        if not told then NS.Print("Grupo cheio: %s não foi convidado.", name) end
    end
    local order = OrderOf(name)
    if order then
        order.inviteReason = reason
        if not AUTO[why] then order.notice = reason end
        Changed(order)
    end
end

local EN_SLOT = { ["2h"] = "2h weapon", offhand = "off-hand" }
-- texto pro cliente: em ingles
local function SlotNames(slots)
    local out = {}
    for slot, on in pairs(Table(slots)) do
        if on then out[#out + 1] = EN_SLOT[slot] or tostring(slot) end
    end
    table.sort(out)
    return table.concat(out, ", ")
end

local function EnglishTown(town)
    for _, t in ipairs(Table(NS.Vocab and NS.Vocab.TOWNS)) do
        if t.key == town and type(t.name) == "string" then return t.name end
    end
    return Call("City", "Name", town) or tostring(town)
end

local function InviteText(entry, order)
    if order and order.service == "portal" and order.dest then
        return Whisper("magePortal", entry.name, { dest = EnglishTown(order.dest) })
    elseif order and order.service == "comida" then
        return Whisper("mageFood", entry.name, { item = Call("Mage", "ItemText", order.dishes) or "food and water" })
    end
    local index = order and tonumber(order.specific)
    local row = index and Table(Call("Chat", "Specific"))[index]
    if row then
        local text = strtrim(row.text or "") ~= "" and row.text or nil
        return Whisper("specific", entry.name, { enchant = Call("Prof", "Link", row.id) }, text)
    end
    return Whisper("invite", entry.name)
end

-- o jogo confirmou o convite (ou nao disse nada em 1,5 s)
local function AfterInvite(entry)
    if entry.told or entry.dead then return end
    entry.told = true
    if entry.why == "palavra" or not NS.DB().svc.inviteWhisper then return end
    local function Tell()
        if entry.dead or not Working() then return end
        local order = OrderOf(entry.name)
        -- ja entrou: "convite enviado" nao faz mais sentido
        if not entry.joined and InviteText(entry, order) and order then order.messaged = true end
        local missing = order and order.service == nil and SlotNames(order.openSlots) or ""
        if missing ~= "" then Whisper("partial", entry.name, { missing = missing }) end
        Changed(order)
    end
    local delay = Setting("msgDelay", 0, 10)
    if delay > 0 then NS.After(delay, Tell) else Tell() end
end

local function Send(item)
    local order = OrderOf(item.name)
    local key, now = item.key, NS.Now()
    local before, beforeBy, beforeLast = order and order.invitedAt, order and order.invitedBy, lastInvite[key]
    -- anota ANTES de convidar: um segundo pedido no meio nunca convida de novo
    local entry = { key = key, name = item.name, why = item.why, clock = NS.Clock() }
    lastInvite[key], sent[key], lastSend = now, entry, entry.clock
    if order then order.invitedAt, order.invitedBy, order.inviteReason = now, "addon", nil end

    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    local who = NS.DB().svc.trimRealm and NS.ShortName(item.name) or item.name
    if not fn or not pcall(fn, who) then
        sent[key], lastInvite[key] = nil, beforeLast
        if order then order.invitedAt, order.invitedBy = before, beforeBy end
        Notice(order, NS.T("o jogo não deixou convidar"))
        return false, NS.T("o jogo não deixou convidar")
    end
    if order then
        Call("Orders", "Note", order.key, { k = "convite", by = "addon" })
        order.notice = ""
        Changed(order)
    end
    NS.Print("Convidando %s.", item.name)
    NS.After(ECHO_TIME, function() AfterInvite(entry) end)
    return true
end

-------------------------------------------------------------------------------
-- Fila: atraso pedido, um convite a cada meio segundo, virar raide
-------------------------------------------------------------------------------
local Pump

local function Dispatch(item)
    local ok, reason, code = Check(item.name, item.why)
    if not ok then
        Refused(item.name, item.why, reason, code)
        return false, reason
    end
    if NS.DB().svc.toRaid and not InRaid() and Size() >= 5 then
        local convert = C_PartyInfo and (C_PartyInfo.ConfirmConvertToRaid or C_PartyInfo.ConvertToRaid) or ConvertToRaid
        if not convert or not pcall(convert) then return false, NS.T("não consegui virar raide") end
        converting = true
        local tries = 0
        local function Wait()
            tries = tries + 1
            if InRaid() then
                converting = false
                local again, why2, code2 = Check(item.name, item.why)
                if again then Send(item) else Refused(item.name, item.why, why2, code2) end
                Pump()
            elseif tries >= 8 then
                converting = false
                NS.Print("Não consegui virar raide: %s não foi convidado.", item.name)
                Refused(item.name, item.why, NS.T("não consegui virar raide"))
                Pump()
            else
                NS.After(0.25, Wait)
            end
        end
        NS.After(0.25, Wait)
        return true
    end
    return Send(item)
end

function Pump()
    if converting or #queue == 0 then return end
    local now = NS.Clock()
    local wait = lastSend + GAP - now
    if wait > 0.001 then
        NS.After(wait, Pump)
        return
    end
    for i, item in ipairs(queue) do
        if item.at <= now + 0.001 then
            table.remove(queue, i)
            Dispatch(item)
            if #queue > 0 then NS.After(GAP, Pump) end
            return
        end
    end
end

local function Queued(key)
    for i, item in ipairs(queue) do
        if item.key == key then return i end
    end
end

-- Group.Invite(nome, porque) -> bool, motivo. true tambem quando ficou na fila.
function Group.Invite(name, why)
    name = Str(name)
    if not name then return false, NS.T("nome inválido") end
    name = strtrim(name)
    why = why or "botao"
    local ok, reason, code = Check(name, why)
    if not ok then
        Refused(name, why, reason, code)
        return false, reason
    end
    local key, auto = Key(name), AUTO[why]
    local at = Queued(key)
    if at then
        if auto then return false, NS.T("já está na fila de convites") end
        table.remove(queue, at)         -- o clique do jogador passa na frente
    end
    local delay = auto and Setting("inviteDelay", 0, 10) or 0
    local item = { key = key, name = name, why = why, at = NS.Clock() + delay }
    if delay == 0 and not converting and NS.Clock() - lastSend >= GAP - 0.001 then return Dispatch(item) end
    if auto then queue[#queue + 1] = item else table.insert(queue, 1, item) end
    NS.After(delay, Pump)
    return true, NS.T("na fila de convites")
end

NS.Listen("TRABALHO", function()
    if Working() and not NS.Char().estado.pause then return end
    for i = #queue, 1, -1 do
        if AUTO[queue[i].why] then table.remove(queue, i) end
    end
end)

-------------------------------------------------------------------------------
-- Respostas do jogo (linhas de sistema, em qualquer idioma)
-------------------------------------------------------------------------------
local patterns = {}

-- "%s is ... %2$d |4player:players;" -> padrao do Lua e a ordem dos argumentos
local function Compile(fmt)
    local hit = patterns[fmt]
    if hit then return hit end
    local out, order, i, seq = { "^%s*" }, {}, 1, 0
    while i <= #fmt do
        local _, to, index, kind = fmt:find("^%%(%d*)%$?([sd])", i)
        if to then
            seq = seq + 1
            order[#order + 1] = tonumber(index) or seq
            out[#out + 1] = kind == "d" and "(%d+)" or "(.-)"
            i = to + 1
        elseif fmt:find("^|4[^;]*;", i) then
            out[#out + 1] = ".-"
            i = fmt:find(";", i, true) + 1
        elseif fmt:sub(i, i + 1) == "%%" then
            out[#out + 1] = "%%"
            i = i + 2
        else
            out[#out + 1] = (fmt:sub(i, i):gsub("%p", "%%%0"))
            i = i + 1
        end
    end
    out[#out + 1] = "%s*$"
    hit = { pattern = table.concat(out), order = order }
    patterns[fmt] = hit
    return hit
end

-- Group.MatchFormat(texto, formato do cliente) -> { argumentos } ou nil
function Group.MatchFormat(text, fmt)
    if Str(text) == nil or Str(fmt) == nil then return nil end
    local c = Compile(fmt)
    local found = { text:match(c.pattern) }
    if found[1] == nil then return nil end
    local args = {}
    for i, index in ipairs(c.order) do args[index] = found[i] end
    return args
end

-- nome dentro de linha de sistema: sem link, cor nem colchete
function Group.CleanName(text)
    if not Str(text) then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("[%[%]]", "")
    text = strtrim(text)
    return text ~= "" and text or nil
end

local function FindSent(name)
    Prune()
    local entry = sent[Key(name) or ""]
    if entry then return entry end
    for _, e in pairs(sent) do
        if Same(e.name, name) then
            if entry then return nil end        -- dois convidados com este primeiro nome
            entry = e
        end
    end
    return entry
end

local function OnInvited(name)
    local entry = FindSent(name)
    if entry then
        AfterInvite(entry)
        return
    end
    -- convite feito fora do addon: conta como vaga e como ultimo convite. Se ele
    -- ja entrou, a linha so chegou atrasada.
    local key = Key(name)
    if not key or Group.Has(name) then return end
    lastInvite[key] = NS.Now()
    sent[key] = { key = key, name = name, why = "manual", clock = NS.Clock(), told = true }
    local order = OrderOf(name)
    if order then
        order.invitedAt, order.invitedBy = NS.Now(), "manual"
        Changed(order)
    end
end

local function OnFailed(name, text, tell)
    local entry = FindSent(name)
    if not entry or entry.answered then return end
    entry.answered, entry.dead = true, true
    local order = OrderOf(entry.name)
    if order and tell then order.invitedBy = nil end
    Notice(order, text)
    if tell and entry.why ~= "manual" and NS.DB().svc.inviteWhisper and Working() then
        Whisper("inviteFail", entry.name)
    end
end

local LINES = {
    { "ERR_ALREADY_IN_GROUP_S", function(name) OnFailed(name, NS.T("já está em grupo"), true) end },
    { "ERR_DECLINE_GROUP_S", function(name) OnFailed(name, NS.T("recusou o convite")) end },
    { "ERR_BAD_PLAYER_NAME_S", function(name) OnFailed(name, NS.T("jogador não encontrado")) end },
    { "ERR_INVITE_PLAYER_S", OnInvited },
}
NS.On("CHAT_MSG_SYSTEM", function(_, text)
    if not Str(text) then return end
    for _, line in ipairs(LINES) do
        local args = Group.MatchFormat(text, _G[line[1]])
        local name = args and Group.CleanName(args[1])
        if name then
            line[2](name)
            return
        end
    end
end)

-------------------------------------------------------------------------------
-- Botao Convidar: confere antes, com aviso
-------------------------------------------------------------------------------
local function KnownNearby(order)
    if order.state == "ativo" or order.manual or order.channel == "chSay" or order.channel == "chYell" then return true end
    local mine = Call("City", "Mine")
    local text = Str(order.text)
    if not (mine and text) then return false end
    local normal = Call("Match", "Normalize", text) or Lower(text)
    return Table(Call("City", "InText", normal))[mine] ~= nil
end

local function Verified(order)
    if Call("Who", "Result", order.name) then return true end
    local at = tonumber(order.checkedAt)
    return at ~= nil and NS.Now() - at >= 0 and NS.Now() - at < VERIFIED
end

-- sei algum encantamento para esta peca? Arma de duas maos aceita os de arma
-- comum (menos os so de uma mao); quem diz so "weapon" pode ter uma de duas maos.
local function KnowsSlot(slot)
    local function Any(where, twoHanded)
        for _, r in ipairs(Table(Call("Prof", "All", { learned = true, slot = where }))) do
            if not twoHanded or Call("Prof", "OneHandOnly", r.id) ~= true then return true end
        end
        return false
    end
    return Any(slot) or (slot == "2h" and Any("weapon", true)) or (slot == "weapon" and Any("2h"))
end

-- o pedido e de algo que eu nao sei fazer? So afirma com a lista de receitas lida.
local function Lacking(order)
    if order.service then return false end
    if #Table(order.ids) > 0 or #Table(order.maybe) > 0 or #Table(order.asked) > 0
        or next(Table(order.items)) ~= nil then return false end
    if (tonumber((Call("Prof", "Count"))) or 0) == 0 then return false end
    if #Table(order.unlearned) > 0 then return true end      -- disse qual: nao aprendi
    local named = false
    for slot, on in pairs(Table(order.slots)) do
        if on then
            if KnowsSlot(slot) then return false end
            named = true
        end
    end
    return named
end

Group.Lacking = Lacking      -- a tela de aviso usa a mesma regra do botao

-- o que o proximo clique faria: "semreceita", "nivel", "cidade", "convidar", "verificar"
local function Plan(order)
    local svc = NS.DB().svc
    local mine = order.state == "ativo" or order.manual
    if svc.warnNoMatch and not mine and not order.warned and Lacking(order) then return "semreceita" end
    if not svc.cityCheck then return "convidar" end
    local level = tonumber(order.level) or tonumber(Table(Call("Who", "Result", order.name)).level)
    if svc.minLevelOn and not mine and not order.levelOk and level and level < Setting("minLevel", 1, 100) then
        return "nivel", level
    end
    local needCity = Call("City", "Mine") ~= nil and not KnownNearby(order)
    if needCity then
        local town = Call("City", "Elsewhere", order)
        if town then return "cidade", town end
    end
    local needLevel = svc.minLevelOn and not mine and not order.levelOk
    if not (needCity or needLevel) or Verified(order) or order.checkFailed then return "convidar" end
    return "verificar"
end

-- o clique precisa de um /who antes? (o Who poe o botao seguro por cima)
function Group.NeedsCheck(key)
    local order = Call("Orders", "Get", key)
    if type(order) ~= "table" or Group.Has(order.name) then return false end
    return Plan(order) == "verificar"
end

local function OtherCity(order, town)
    local told = toldCity[order.key]
    local wanted = #Table(order.ids) > 0 or next(Table(order.items)) ~= nil
    if wanted and not (told and NS.Clock() - told < VERIFIED) then
        toldCity[order.key] = NS.Clock()
        Whisper("otherCity", order.name, { city = EnglishTown(town) }, nil, true)
    end
    return NS.T("está em outra cidade: %s", Call("City", "Name", town) or tostring(town))
end

-- Group.Push(chave) -> "convidado"|"aviso"|"verificando"|"recusado", motivo
function Group.Push(key)
    local order = Call("Orders", "Get", key)
    if type(order) ~= "table" then return "recusado", NS.T("pedido não encontrado") end
    if order.test then return "recusado", NS.T("é só um teste") end
    if Group.Has(order.name) then return "recusado", NS.T("já está no seu grupo") end
    local step, detail = Plan(order)
    if step == "semreceita" then
        order.warned = true
        local text = NS.T("não tenho encantamento para isso: clique de novo para convidar assim mesmo")
        Notice(order, text)
        return "aviso", text
    elseif step == "nivel" then
        order.levelOk = true
        local text = NS.T("nível %d, abaixo do mínimo", detail) .. ": " .. NS.T(NOTICE_AGAIN)
        Notice(order, text)
        return "aviso", text
    elseif step == "cidade" then
        local text = OtherCity(order, detail)
        Notice(order, text)
        return "recusado", text
    elseif step == "verificar" then
        local asked = Call("Who", "Ask", key, function(found)
            if not found then return end            -- o Who ja anotou a falha no pedido
            local result, reason = Group.Push(key)
            if result ~= "convidado" and reason then NS.Print("%s: %s", order.name, reason) end
        end)
        if asked then return "verificando" end
        order.checkFailed = true
        local text = NS.T("não dá para verificar agora: clique de novo para convidar")
        Notice(order, text)
        return "aviso", text
    end
    local ok, reason = Group.Invite(order.name, "botao")
    if ok then
        order.checkFailed = false
        Notice(order, "")
        return "convidado", reason
    end
    Notice(order, reason)
    return "recusado", reason
end

-------------------------------------------------------------------------------
-- Convite automatico: seria enviado? (nao muda nada)
-------------------------------------------------------------------------------
function Group.AutoCheck(verdict, order)
    if type(verdict) ~= "table" then return false end
    order = type(order) == "table" and order or nil
    if verdict.test or (order and order.test) then return false, NS.T("é só um teste") end
    local svc, estado = NS.DB().svc, NS.Char().estado
    local mage = verdict.kind == "mago" and Table(verdict.mage) or nil
    local on = estado.autoInvite
    if mage then
        local own = Table(NS.Char().mage)
        on = on or (mage.service == "portal" and own.autoPortal) or (mage.service == "comida" and own.autoFood)
    end
    if not on then return false, NS.T("convite automático desligado") end
    if estado.pause then return false, NS.T("convites pausados") end
    if not Working() then return false, NS.T("atendimento desligado agora") end

    local read = Table(verdict.read)
    if mage then
        if mage.service == "portal" and not mage.dest then return false, NS.T("portal sem destino: use o botão") end
    else
        if read.isOffer then return false, NS.T("é oferta, não pedido") end
        local ids = Table(read.ids)
        if #ids == 0 then
            if #Table(read.maybe) > 0 then return false, NS.T("pedido incerto: use o botão") end
            if not svc.autoGeneral or svc.favOnly then return false, NS.T("pedido geral: use o botão") end
        else
            local sure, fav = false, false
            for _, id in ipairs(ids) do
                if Call("Prof", "Available", id) ~= true then
                    return false, NS.T("um dos encantamentos não está disponível")
                end
                sure = sure or Table(read.sure)[id] == true
                fav = fav or Call("Prof", "IsFav", id) == true
            end
            if not sure then return false, NS.T("pedido incerto: use o botão") end
            if svc.favOnly and not fav then return false, NS.T("nenhum favorito no pedido") end
        end
    end

    local name = Str(order and order.name) or Str(verdict.author)
    if name then
        local ok, reason = Check(name, mage and "mago" or "pedido")
        if not ok then return false, reason end
        if Queued(Key(name)) then return false, NS.T("já está na fila de convites") end
    end
    if svc.skipCities then
        local context = {}
        for k, v in pairs(read) do context[k] = v end
        context.name, context.key, context.text = name, name and Key(name), verdict.text
        context.zone = Table(name and Call("Who", "Result", name)).zone or (order and order.zone)
        if verdict.town or Call("City", "Elsewhere", context) then return false, NS.T("está em outra cidade") end
    end
    return true
end

-------------------------------------------------------------------------------
-- Palavra de convite no sussurro ("inv")
-------------------------------------------------------------------------------
-- So vale quem PEDE convite: "inv", "inv me pls", "can i get inv", "inv crusader".
-- "invite sent!", "ty for the inv" e "ill inv you" falam de convite e nao pedem.
local function WordSet(...)
    local out = {}
    for i = 1, select("#", ...) do
        for w in (select(i, ...)):gmatch("[^ ]+") do out[w] = true end
    end
    return out
end
-- o que pode acompanhar a palavra de convite num pedido
local ASK = WordSet("me pls plz please can could may would will you u i get have need want an a the for to and also",
    "hi hello hey hiya heya yo ok okay k yes yep yeah ya sure ready im now again here asap first next party group grp pt",
    "ench enchant enchants enchanter enchanting chanter",
    "da dá dar dame manda mandar pode poderia puedes por favor pf pfv pfvr quero queria quiero preciso necesito de um uma un una o",
    "ai aí oi ola olá hola opa pra para eu sim agora grupo")
-- recusa mesmo quando a frase cita um encantamento
local REFUSE = WordSet("no not dont stop didnt cant cannot wont couldnt sent ty tyvm thanks thank thx tks wrong guild guildie sorry ill",
    "invited inviting expired declined accept accepted got did done mean who why raid",
    "nao não obrigado obrigada brigado valeu vlw desculpa errado errada enviado enviei mandei mandado guilda te vou")
local SUBJECT = WordSet("i eu")
local MODAL = WordSet("can could will would may might just wanna")
local OBJECT = WordSet("you u ya your ur te vc voce você him her them")

-- low: minusculo e sem apostrofo. -> true se achou a palavra, e a frase e pedido
local function AsksInvite(low, text)
    local found = false
    for _, word in ipairs(Table(Call("Chat", "Words", "invite"))) do
        local compiled = Call("Match", "Compile", word, "convite")
        for _ = 1, compiled and 10 or 0 do
            local from, to = Call("Match", "Find", low, compiled)
            if not from then break end
            found = true
            low = low:sub(1, from - 1) .. " \1 " .. low:sub(to + 1)
        end
    end
    if not found then return false end

    local words, unknown = {}, false
    for w in low:gmatch("[%w\1\128-\255]+") do words[#words + 1] = w end
    local mine = {}
    for w in (Str(Call("People", "Me")) or ""):gmatch("[^ ]+") do mine[w] = true end
    for i, w in ipairs(words) do
        local before, earlier = words[i - 1] or "", words[i - 2] or ""
        if w == "\1" then
            if before == "my" or SUBJECT[before] or (MODAL[before] and SUBJECT[earlier]) or OBJECT[words[i + 1] or ""] then
                return false
            end
        elseif REFUSE[w] or w:find("n't$") or (w == "have" and (before == "you" or before == "u")) then
            return false
        elseif not (ASK[w] or mine[w] or w:find("^%d+$")) then
            unknown = true
        end
    end
    if not unknown then return true end
    -- o resto da frase so pode ser o encantamento pedido
    local read = Table(Call("Match", "Read", text, { assumeEnchant = true }))
    return not read.isOffer and (#Table(read.ids) > 0 or #Table(read.maybe) > 0 or #Table(read.unlearned) > 0
        or next(Table(read.slots)) ~= nil)
end

-- Group.InviteWord(autor, texto) -> bool: este sussurro pede convite? (nao muda nada)
function Group.InviteWord(author, text)
    author, text = Str(author), Str(text)
    if not author or not text or not NS.DB().svc.invWord then return false end
    text = strtrim(text)
    if text:find("^!") then return false end
    local _, letters = text:gsub("[^\128-\191]", "")
    if letters == 0 or letters > 40 then return false end
    if NS.OldAddon() or NS.Char().estado.pause or not Working() then return false end
    if Call("People", "Ignored", author) or Group.Has(author) then return false end
    return AsksInvite((Lower(text):gsub("\226\128\153", ""):gsub("'", "")), text)
end

-- Group.OnInviteWord(autor, texto) -> tratou, pedido. Cria o pedido com o que o
-- mesmo sussurro pede e convida; true mesmo se o convite foi recusado (cheio).
function Group.OnInviteWord(author, text)
    if not Group.InviteWord(author, text) then return false end
    local read = Call("Match", "Read", text, { assumeEnchant = true })
    local info = Call("Chat", "Info", text, author, "chWhisper", { read = read })
        or { key = Key(author), name = author, text = text, source = "sussurro" }
    local order = Call("Orders", "Request", info)
    order = type(order) == "table" and order or nil
    local ok, reason = Group.Invite(author, "palavra")
    if not ok and order then order.inviteReason = reason end
    return true, order
end

-------------------------------------------------------------------------------
-- Quem entrou e quem saiu
-------------------------------------------------------------------------------
local roster, baseline, quietUntil = {}, false, 0
local waiting, looping = {}, false      -- entraram, esperando eu virar lider
local tries = 0

local function StartOrder(name)
    local order = OrderOf(name) or Call("Orders", "Ensure", name, "grupo")
    if type(order) ~= "table" then return nil end
    Call("Orders", "Start", order.key, "grupo")      -- la tambem marca e anota a entrada
    order.joined = true
    return order
end

local function AskOrder(key, name)
    if NS.UI and NS.UI.Popup and NS.UI.Popup.Push then
        NS.Safe(NS.UI.Popup.Push, "criar", { key = key, name = name })
        return
    end
    NS.Confirm(NS.T("Criar pedido para %s?", name), function() Changed(StartOrder(name)) end)
end

local function Joined(key, name)
    local svc = NS.DB().svc
    local entry, working = FindSent(name), Working()
    -- o grupo so diz o primeiro nome: vale o nome inteiro de quem eu convidei
    if entry and not key:find(" ", 1, true) then name = entry.name end
    local order = OrderOf(name)
    local byAddon = (entry ~= nil and entry.why ~= "manual" and not entry.dead)
        or (order ~= nil and order.invitedBy == "addon")
    if entry then
        entry.joined, entry.answered = true, true
        sent[entry.key], lastInvite[entry.key], cleared[entry.key] = nil, nil, NS.Now()
    end
    lastInvite[key], cleared[key] = nil, NS.Now()
    local at = Queued(key)
    if at then table.remove(queue, at) end

    if order or byAddon then
        order = StartOrder(name)
    elseif working and svc.delayOrder then
        AskOrder(key, name)
    elseif working and svc.orderOnJoin then
        order = StartOrder(name)
    end
    if order then
        order.notice, order.welcomed = "", false
    end
    if working or order then
        Call("Sound", "Play", "entrou")
        Call("Mark", "Remind")
    end
    if working and svc.welcome and (byAddon or svc.welcomeManual) then
        local target = svc.welcomeWhisper and { name = name } or "GRUPO"
        Call("Msg", "Send", "welcome", target, { name = name }, { auto = true,
            route = svc.welcomeWhisper and "sussurro" or "grupo" })
        if order then order.welcomed = true end
    end
    if working and svc.welcomeHelp and Table(NS.DB().answers).cmds then Whisper("cmdHelp", name) end
    Changed(order)
end

-- so o lider atende; grupo recem-formado pode demorar ate 10 s pra dizer quem e
local function LeaderLoop()
    looping = false
    if #waiting == 0 then return end
    if Group.IsLeader() then
        local list = waiting
        waiting = {}
        for _, w in ipairs(list) do
            if roster[w.key] then NS.Safe(Joined, w.key, w.name) end
        end
        return
    end
    local other, now = OtherLeader(), NS.Clock()
    for i = #waiting, 1, -1 do
        local w = waiting[i]
        if other or now >= w.untilClock or not roster[w.key] then
            table.remove(waiting, i)
            local order = roster[w.key] and OrderOf(w.name)
            if order then
                order.joined = true
                Changed(order)
            end
        end
    end
    if #waiting > 0 then
        looping = true
        NS.After(0.5, LeaderLoop)
    end
end

-- a saida em si (nota, "obrigado" que faltou) e do Orders, que ouve o sinal GRUPO
local function Left(name)
    local order = OrderOf(name)
    if order then order.welcomed, order.invitedBy = false, nil end
end

local function Update()
    local now, unnamed = ReadRoster()
    local retry = unnamed > 0 and tries < 20
    tries = retry and tries + 1 or 0
    if not baseline or NS.Clock() < quietUntil then
        -- ao entrar no jogo ou dar /reload, quem ja estava no grupo nao "entrou"
        roster = now
        baseline = not retry
    else
        local joined, gone = {}, {}
        for key, name in pairs(now) do
            if not roster[key] then joined[#joined + 1] = { key = key, name = name } end
        end
        -- com nome faltando, quem sumiu pode ser so o nome que nao veio
        if not retry then
            for key, name in pairs(roster) do
                if not now[key] then gone[#gone + 1] = { key = key, name = name } end
            end
        end
        table.sort(joined, function(a, b) return a.key < b.key end)
        table.sort(gone, function(a, b) return a.key < b.key end)
        for _, g in ipairs(gone) do
            roster[g.key] = nil
            NS.Safe(Left, g.name)
        end
        for _, j in ipairs(joined) do
            roster[j.key] = j.name
            j.untilClock = NS.Clock() + LEADER_TIME
            waiting[#waiting + 1] = j
        end
        if #gone > 0 and not InGroup() then
            waiting = {}
            Call("Mark", "Reset")
        end
        if #waiting > 0 and not looping then LeaderLoop() end
    end
    if retry then NS.After(0.5, function() NS.Debounce("group.roster", 0, Update) end) end
    NS.Emit("GRUPO")
end

local function Later()
    NS.Debounce("group.roster", 0.2, Update)
end
NS.On("GROUP_ROSTER_UPDATE", Later)
NS.On("PARTY_LEADER_CHANGED", Later)
NS.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    if NS.Plain(isLogin) or NS.Plain(isReload) or not baseline then quietUntil = NS.Clock() + 3 end
    Later()
end)

-------------------------------------------------------------------------------
-- Aceitar convite de cliente
-------------------------------------------------------------------------------
local function HidePopup()
    if not StaticPopup_Hide then return end
    -- a caixa recusa o convite ao fechar, a menos que se diga que foi aceito
    local dialog = Game(StaticPopup_FindVisible, "PARTY_INVITE")
    if type(dialog) == "table" then pcall(function() dialog.inviteAccepted = 1 end) end
    pcall(StaticPopup_Hide, "PARTY_INVITE")
end

NS.On("PARTY_INVITE_REQUEST", function(_, name)
    name = Str(name)
    local svc = NS.DB().svc
    if not name or not svc.accept or not Working() then return end
    if svc.acceptOnly and not Call("Orders", "Find", name) then return end
    if Call("People", "Ignored", name) then return end
    local fn = (C_PartyInfo and C_PartyInfo.AcceptInvite) or AcceptGroup
    if not fn or not pcall(fn) then return end
    HidePopup()
    NS.After(0.1, HidePopup)            -- a caixa pode abrir depois deste evento
    NS.Print("Convite de %s aceito.", name)
end)

-------------------------------------------------------------------------------
-- Chaves: convite automatico e conferencia de cidade nao andam juntos
-------------------------------------------------------------------------------
function Group.SetAuto(on)
    on = on and true or false
    local estado, svc = NS.Char().estado, NS.DB().svc
    if on and svc.cityCheck then
        svc.cityCheck = false
        NS.Print("Conferência de cidade desligada: o convite automático não passa por ela.")
        NS.Emit("OPCAO", "svc", "cityCheck")
    end
    if estado.autoInvite ~= on then
        estado.autoInvite = on
        NS.Emit("TRABALHO")
    end
    return on
end

function Group.SetCityCheck(on)
    on = on and true or false
    local estado, svc = NS.Char().estado, NS.DB().svc
    if svc.cityCheck ~= on then
        svc.cityCheck = on
        NS.Emit("OPCAO", "svc", "cityCheck")
    end
    if on and estado.autoInvite then
        estado.autoInvite = false
        NS.Print("Convite automático desligado: a conferência de cidade precisa do seu clique.")
        NS.Emit("TRABALHO")
    end
    return on
end

NS.Slash("auto", function()
    local on = Group.SetAuto(not NS.Char().estado.autoInvite)
    NS.Print(on and "Convite automático ligado." or "Convite automático desligado.")
end, "liga ou desliga o convite automático")

NS.Locale.Add({
    ["nome inválido"] = "invalid name",
    ["é você mesmo"] = "that is you",
    ["já está no seu grupo"] = "already in your group",
    ["convites pausados"] = "invites paused",
    ["%s também está ligado: só por clique"] = "%s is also running: click only",
    ["atendimento desligado agora"] = "service is off right now",
    ["jogador ignorado"] = "ignored player",
    ["você não é o líder"] = "you are not the leader",
    ["grupo cheio"] = "group is full",
    ["convidado há %d s"] = "invited %d s ago",
    ["Grupo cheio: %s não foi convidado."] = "Group is full: %s was not invited.",
    ["o jogo não deixou convidar"] = "the game refused the invite",
    ["Convidando %s."] = "Inviting %s.",
    ["não consegui virar raide"] = "could not convert to raid",
    ["Não consegui virar raide: %s não foi convidado."] = "Could not convert to raid: %s was not invited.",
    ["já está na fila de convites"] = "already in the invite queue",
    ["na fila de convites"] = "in the invite queue",
    ["já está em grupo"] = "is already in a group",
    ["recusou o convite"] = "declined the invite",
    ["jogador não encontrado"] = "player not found",
    ["está em outra cidade: %s"] = "is in another city: %s",
    ["está em outra cidade"] = "is in another city",
    ["pedido não encontrado"] = "request not found",
    ["não tenho encantamento para isso: clique de novo para convidar assim mesmo"] =
        "I have no enchant for this: click again to invite anyway",
    ["nível %d, abaixo do mínimo"] = "level %d, below the minimum",
    [NOTICE_AGAIN] = "click again to invite anyway",
    ["não dá para verificar agora: clique de novo para convidar"] = "cannot check right now: click again to invite",
    ["é só um teste"] = "it is only a test",
    ["convite automático desligado"] = "auto invite is off",
    ["portal sem destino: use o botão"] = "portal without destination: use the button",
    ["é oferta, não pedido"] = "it is an offer, not a request",
    ["pedido incerto: use o botão"] = "uncertain request: use the button",
    ["pedido geral: use o botão"] = "general request: use the button",
    ["um dos encantamentos não está disponível"] = "one of the enchants is not available",
    ["nenhum favorito no pedido"] = "no favourite in the request",
    ["Criar pedido para %s?"] = "Create an order for %s?",
    ["Convite de %s aceito."] = "Accepted the invite from %s.",
    ["Conferência de cidade desligada: o convite automático não passa por ela."] =
        "City check turned off: auto invite does not use it.",
    ["Convite automático desligado: a conferência de cidade precisa do seu clique."] =
        "Auto invite turned off: the city check needs your click.",
    ["Convite automático ligado."] = "Auto invite on.",
    ["Convite automático desligado."] = "Auto invite off.",
    ["liga ou desliga o convite automático"] = "turns auto invite on or off",
})
