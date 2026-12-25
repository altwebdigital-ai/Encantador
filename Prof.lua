-- Encantador - profissao: skill, receitas lidas ao vivo, catalogo, efeitos,
-- materiais, favoritas, limites e links. Contrato em docs/arq/10-base.md, secao 7.
--
-- Como as receitas entram: o cliente so entrega a lista com a janela de
-- Encantamento DO JOGADOR aberta. Cada leitura grava o livro do personagem
-- (prof.recipes) e o catalogo da conta (catalogo.recipes, aprendidas ou nao).
-- Uma lista meio carregada nunca apaga o livro (ver Scan).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Prof = {}
NS.Prof = Prof

local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next
local floor, min = math.floor, math.min

local LINE = 333                                    -- Encantamento
local ENCHANTING_RANKS = { 7411, 7412, 7413, 13920 }
local DISENCHANT = 13262
local OTHER_LINES = { 171, 164, 197, 202, 165 }     -- ordem dos links extras
local BOP_KNOWN = { [12938] = true, [12735] = true, [12753] = true, [13180] = true }

NS.Defaults("prof", { recipes = {}, skill = 0, max = 0, stale = false, book = "", alt = {}, readAt = 0 }, true)
NS.Defaults("estado", { autoSync = true }, true)
NS.Defaults("fav", { list = {} }, true)
NS.Defaults("oculto", { list = {} }, true)
NS.Defaults("limites", { list = {} }, true)
NS.Defaults("altoValor", { list = {} })
NS.Defaults("catalogo", { recipes = {} })
NS.Defaults("receitas", { favFirst = true })

-------------------------------------------------------------------------------
-- Ajuda
-------------------------------------------------------------------------------
-- pcall que joga fora erro e valor secreto (so o primeiro retorno)
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    v = tonumber(v)
    if not v or v ~= v or v <= -1e9 or v >= 1e9 then return nil end
    return v
end

local function ID(v)
    v = Num(v)
    return v and v >= 1 and floor(v) or nil
end

local function English()
    local loc = Ask(GetLocale)
    return loc == nil or loc == "enUS" or loc == "enGB"
end

local function Lower(s)
    local v = NS.Vocab
    return (v and Text(Ask(v.Lower, s))) or s:lower()
end

local function BagCount(id)
    return (NS.Bags and NS.Bags.Count and NS.Bags.Count(id)) or 0
end

-- Aceita { id=, count= } e { itemID, qtd }; descarta o que nao serve.
local function CleanReagents(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, r in ipairs(list) do
        if type(r) == "table" then
            local id, count = ID(r.id or r[1]), ID(r.count or r[2] or 1)
            if id and count then out[#out + 1] = { id = id, count = count } end
        end
    end
    return out
end

local function Saved() return NS.Char().prof end
local function Catalogue() return NS.DB().catalogo.recipes end
local function Entry(map, id)
    local e = map[id]
    return type(e) == "table" and e or nil
end
local function Seed(id)
    local all = NS.Enchants and Ask(NS.Enchants.Seed)
    return type(all) == "table" and Entry(all, id) or nil
end

-- Todo id conhecido: livro, catalogo e semente.
local function KnownIDs()
    local set = {}
    local seed = NS.Enchants and Ask(NS.Enchants.Seed)
    for _, map in ipairs({ Saved().recipes, Catalogue(), type(seed) == "table" and seed or {} }) do
        for id, e in pairs(map) do
            if type(id) == "number" and type(e) == "table" then set[id] = true end
        end
    end
    return set
end

-- O livro mudou: joga fora as fichas montadas e avisa.
local cache = {}
local function Changed()
    cache = {}
    NS.Emit("RECEITAS")
end
-- quando alguem de fora avisa (Importar), a ficha velha tambem cai
NS.Listen("RECEITAS", function() cache = {} end)

-- dado que chega aos poucos (item, descricao): junta em um aviso so
local function ChangedSoon()
    NS.Debounce("prof.receitas", 0.5, Changed)
end

-------------------------------------------------------------------------------
-- Profissao e skill
-------------------------------------------------------------------------------
-- Indices das profissoes do personagem; nil se o cliente nao tem a funcao.
local function Professions()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
    local pack = { pcall(GetProfessions) }
    local out = {}
    if not pack[1] then return out end
    for i = 2, 9 do                                 -- pode haver buraco (nil) no meio
        if pack[i] ~= nil and not NS.IsSecret(pack[i]) then out[#out + 1] = pack[i] end
    end
    return out
end

-- achou, nivel, maximo, quantas profissoes o cliente listou
local function LiveSkill()
    local list = Professions()
    if not list then return nil end
    for _, index in ipairs(list) do
        local ok, _, _, level, max, _, _, line = pcall(GetProfessionInfo, index)
        if ok and Num(line) == LINE then return true, Num(level), Num(max), #list end
    end
    return false, nil, nil, #list
end

-- true / false / nil (o cliente nao sabe responder)
local function KnowsSpell(id)
    local answered = false
    local book = C_SpellBook and C_SpellBook.IsSpellKnown
    for _, fn in ipairs({ book or false, IsPlayerSpell or false }) do
        if type(fn) == "function" then
            local v = Ask(fn, id)
            if v == true then return true end
            if v ~= nil then answered = true end
        end
    end
    if answered then return false end
    return nil
end

local UNSURE = "não consegui confirmar"

-- Sem nenhuma API que responda, vale "tem": a tela continua usavel. Nesse caso
-- o segundo retorno traz o aviso pra mostrar.
function Prof.Known()
    local found = LiveSkill()
    if found then return true end
    local answered = found == false
    for _, id in ipairs(ENCHANTING_RANKS) do
        local v = KnowsSpell(id)
        if v then return true end
        if v == false then answered = true end
    end
    if answered then return false end
    return true, NS.T(UNSURE)
end

function Prof.KnowsDisenchant()
    local v = KnowsSpell(DISENCHANT)
    if v ~= nil then return v end
    return true, NS.T(UNSURE)
end

function Prof.Skill()
    local found, level, max, listed = LiveSkill()
    if found and level and level > 0 then return level, max or level end
    if found == false and listed > 0 then return nil end    -- o cliente respondeu: nao tem
    local p = Saved()
    if p.skill > 0 then return p.skill, p.max end
    return nil
end

-- true se o nivel salvo mudou
local function SaveSkill(level, max)
    level, max = Num(level), Num(max)
    if not level or level <= 0 then return false end
    max = max and max > 0 and max or level
    local p = Saved()
    if p.skill == level and p.max == max then return false end
    p.skill, p.max = level, max
    return true
end

-------------------------------------------------------------------------------
-- Janela de profissao
-------------------------------------------------------------------------------
local shown             -- nil = ainda nao sei; true / false pelos eventos

-- Linha da profissao aberta, so se for do proprio jogador.
local function OwnLine()
    local api = C_TradeSkillUI
    if shown == false or not (api and api.GetBaseProfessionInfo) then return nil end
    if Ask(api.IsTradeSkillLinked) or Ask(api.IsTradeSkillGuild) or Ask(api.IsTradeSkillGuildMember) then return nil end
    local info = Ask(api.GetBaseProfessionInfo)
    return type(info) == "table" and Num(info.professionID) or nil
end

function Prof.IsOpen()
    return OwnLine() == LINE
end

local lastOpen = false
local function CheckWindow()
    local open = Prof.IsOpen()
    if open ~= lastOpen then
        lastOpen = open
        NS.Emit("PROFISSAO", open)
    end
    return open
end

local function SaveLink()
    local line = OwnLine()
    if not line then return end
    local link = Text(Ask(C_TradeSkillUI.GetTradeSkillListLink))
    if not link then return end
    if line == LINE then
        Saved().book = link
        return
    end
    for _, other in ipairs(OTHER_LINES) do
        if other == line then Saved().alt[line] = link end
    end
end

function Prof.Book(n)
    n = Num(n) or 1
    local p = Saved()
    if n == 1 then return Text(p.book) end
    local at = 1
    for _, line in ipairs(OTHER_LINES) do
        local link = Text(p.alt[line])
        if link then
            at = at + 1
            if at == n then return link end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Leitura das receitas
-------------------------------------------------------------------------------
local reagentsRead = {}     -- [id] = lista completa ja lida nesta sessao

-- Materiais basicos e obrigatorios da receita ({} = o cliente nao lista
-- nenhum); nil se algo ainda nao carregou.
local function ReadReagents(id)
    if reagentsRead[id] then return reagentsRead[id] end
    local schematic = Ask(C_TradeSkillUI.GetRecipeSchematic, id, false)
    local slots = type(schematic) == "table" and NS.Plain(schematic.reagentSlotSchematics)
    if type(slots) ~= "table" then return nil end
    local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
    local out, at = {}, {}
    for _, slot in ipairs(slots) do
        local kind = Num(slot.reagentType)
        if NS.Plain(slot.required) ~= false and (kind == nil or kind == basic) then
            local first = type(slot.reagents) == "table" and slot.reagents[1]
            local item = type(first) == "table" and ID(first.itemID)
            if not item then return nil end
            local count = ID(slot.quantityRequired) or 1
            if at[item] then
                out[at[item]].count = out[at[item]].count + count
            else
                out[#out + 1] = { id = item, count = count }
                at[item] = #out
            end
        end
    end
    if #out > 0 then reagentsRead[id] = out end
    return out
end

-- Le a janela aberta. -> { list = { { id, name, learned, reagents } },
-- unread = { [id] = true }, partial = bool } ou nil, motivo
local function ReadWindow()
    local api = C_TradeSkillUI
    if not (api and api.GetAllRecipeIDs and api.GetRecipeInfo and api.GetBaseProfessionInfo) then return nil, "sem_api" end
    if Ask(api.IsTradeSkillLinked) or Ask(api.IsTradeSkillGuild) or Ask(api.IsTradeSkillGuildMember) then return nil, "visita" end
    if not Prof.IsOpen() then return nil, "fechada" end
    if Ask(api.IsDataSourceChanging) then return nil, "carregando" end
    local ids = Ask(api.GetAllRecipeIDs)
    if type(ids) ~= "table" or #ids == 0 then return nil, "vazia" end
    local data, learned = { list = {}, unread = {} }, 0
    for _, raw in ipairs(ids) do
        local id = ID(raw)
        local info = id and Ask(api.GetRecipeInfo, id)
        local name = type(info) == "table" and Text(info.name)
        if name then
            local has = NS.Plain(info.learned) == true
            if has then learned = learned + 1 end
            local reagents = ReadReagents(id)
            if has and not reagents then data.partial = true end
            data.list[#data.list + 1] = { id = id, name = name, learned = has, reagents = reagents or {} }
        elseif id then
            data.partial = true
            data.unread[id] = true          -- nome secreto ou ainda carregando: so esta receita fica de fora
        end
    end
    if learned == 0 then return nil, "nenhuma_aprendida" end
    return data
end

local function SameReagents(a, b)
    a, b = CleanReagents(a), CleanReagents(b)
    if #a ~= #b then return false end
    for i, r in ipairs(a) do
        if r.id ~= b[i].id or r.count ~= b[i].count then return false end
    end
    return true
end

-- Tudo que a janela lista vai pro catalogo da conta (nada sai dele).
local function Harvest(list)
    local cat, changed = Catalogue(), false
    local locale = Ask(GetLocale) or "enUS"
    for _, r in ipairs(list) do
        local e = Entry(cat, r.id)
        if not e then
            e = {}
            cat[r.id] = e
            changed = true
        end
        if e.name ~= r.name or e.locale ~= locale then changed = true end
        e.name, e.locale = r.name, locale
        if English() then e.en = r.name end
        if #r.reagents > 0 and not SameReagents(e.reagents, r.reagents) then
            e.reagents = NS.Copy(r.reagents)
            changed = true
        elseif type(e.reagents) ~= "table" then
            e.reagents = {}
        end
    end
    return changed
end

local function Announce(names, removed)
    if #names > 0 then
        table.sort(names)
        local show = {}
        for i = 1, min(6, #names) do show[i] = names[i] end
        local text = table.concat(show, ", ")
        if #names > 6 then text = text .. " (+" .. (#names - 6) .. ")" end
        NS.Print("Receitas novas: %s", text)
    end
    if removed > 0 then NS.Print("Receitas que saíram da lista: %d", removed) end
end

local drop      -- leitura que encolheu o livro: { sig, at } esperando a segunda igual

-- Uma leitura. -> true, livro mudou, faltou carregar algo | false, motivo
local function Scan()
    local data, reason = ReadWindow()
    if not data then return false, reason end
    local changed = Harvest(data.list)
    local p = Saved()
    local old, new = {}, {}
    local oldCount, newCount = 0, 0
    for id, e in pairs(p.recipes) do
        if type(id) == "number" and type(e) == "table" then
            old[id] = e
            oldCount = oldCount + 1
        end
    end
    for _, r in ipairs(data.list) do
        if r.learned then
            local before = old[r.id]
            local e = { name = r.name }
            e.reagents = #r.reagents > 0 and NS.Copy(r.reagents) or CleanReagents(before and before.reagents)
            -- a janela diz que sei e IsPlayerSpell nao ve: a sincronia automatica nao pode tirar esta
            if Ask(IsPlayerSpell, r.id) == false then e.blind = true end
            new[r.id] = e
            newCount = newCount + 1
        end
    end
    for id in pairs(data.unread) do
        if old[id] and not new[id] then
            new[id] = old[id]
            newCount = newCount + 1
        end
    end
    if newCount < 0.8 * oldCount then
        -- pode ser lista meio carregada: so vale com uma segunda leitura igual, 1 s depois
        local ids = {}
        for id in pairs(new) do ids[#ids + 1] = id end
        table.sort(ids)
        local sig = table.concat(ids, ",")
        if not (drop and drop.sig == sig) then
            drop = { sig = sig, at = NS.Clock() }
        end
        if NS.Clock() - drop.at < 0.9 then
            if changed then Changed() end
            return false, "conferindo"
        end
    end
    drop = nil

    local names, removed = {}, 0
    for id, e in pairs(new) do
        local before = old[id]
        if not before then
            names[#names + 1] = e.name
        elseif before.name ~= e.name or not SameReagents(before.reagents, e.reagents) then
            changed = true
        end
    end
    for id in pairs(old) do
        if not new[id] then removed = removed + 1 end
    end
    if #names > 0 or removed > 0 or p.stale then changed = true end
    p.recipes = new
    p.stale = false
    p.readAt = NS.Now()
    SaveLink()
    local found, level, max = LiveSkill()
    if not (found and level) then
        local info = Ask(C_TradeSkillUI.GetBaseProfessionInfo)
        if type(info) == "table" then level, max = info.skillLevel, info.maxSkillLevel end
    end
    if SaveSkill(level, max) then changed = true end
    Announce(names, removed)
    if changed then Changed() end
    return true, #names > 0 or removed > 0, data.partial
end

local REASON = {
    sem_api = "Este cliente não deixa ler as receitas.",
    combate = "Saia do combate e clique de novo.",
    nao_abriu = "Abra a janela de Encantamento e clique de novo.",
}

local byHand = false        -- o jogador pediu e ainda espera resposta
local waitShow              -- pedido de abrir a janela em andamento
local attempt, tries, waits = 0, 0, 0
local RETRY = { carregando = true, vazia = true, nenhuma_aprendida = true }

local function Finish(reason)
    if byHand and reason then
        NS.Print(REASON[reason] or REASON.nao_abriu)
        local known, note = Prof.Known()
        if not known then
            NS.Print("Este personagem não tem Encantamento.")
        elseif note then
            NS.Print("Encantamento: %s.", note)
        end
    end
    byHand = false
end

-- Tenta ler; se a lista ainda nao carregou, tenta de novo sozinho.
local function Attempt()
    attempt = attempt + 1
    local mine = attempt
    local ok, result, partial = Scan()
    if ok then
        if partial and tries < 3 then
            tries = tries + 1
            NS.After(0.5, function() if mine == attempt then Attempt() end end)
        end
        if byHand and not result then
            NS.Print("Receitas em dia (%d).", (Prof.Count()))
        end
        byHand = false
        return true
    end
    local delay
    if result == "conferindo" and waits < 10 then
        waits = waits + 1
        delay = 1
    elseif RETRY[result] and tries < 3 then
        tries = tries + 1
        delay = 0.5
    end
    if delay then
        NS.After(delay, function() if mine == attempt then Attempt() end end)
    else
        Finish(result)
    end
    return false, result
end

local function StartScan()
    tries, waits = 0, 0
    return Attempt()
end

local function ScanSoon()
    NS.Debounce("prof.scan", 0.5, function()
        if Prof.IsOpen() then StartScan() end
    end)
end

-- Ler agora. byHand = veio de um clique ou comando: so nesse caso abre a janela.
-- -> true [, "abrindo"] | false, motivo
function Prof.Update(hand)
    hand = hand and true or false
    if Prof.IsOpen() then
        byHand = byHand or hand
        return StartScan()
    end
    if not hand then return false, C_TradeSkillUI and "fechada" or "sem_api" end
    byHand = true
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then
        Finish("sem_api")
        return false, "sem_api"
    end
    if NS.InCombat() then
        Finish("combate")
        return false, "combate"
    end
    local token = {}
    waitShow = token
    local open = C_TradeSkillUI.OpenTradeSkill
    local ok, opened = false, nil
    if type(open) == "function" then ok, opened = pcall(open, LINE) end
    if Prof.IsOpen() then           -- abriu na mesma hora
        waitShow = nil
        return StartScan()
    end
    if not ok or (not NS.IsSecret(opened) and opened == false) then
        waitShow = nil
        Finish("nao_abriu")
        return false, "nao_abriu"
    end
    NS.After(3, function()
        if waitShow ~= token then return end
        waitShow = nil
        Finish("nao_abriu")
    end)
    return true, "abrindo"
end

-------------------------------------------------------------------------------
-- Sincronia sem abrir a janela: IsPlayerSpell responde sobre o que ja esta no
-- catalogo. Nunca mexe nas ocultas.
-------------------------------------------------------------------------------
local function KnownReagents(id)
    local cat, seed = Entry(Catalogue(), id), Seed(id)
    local list = CleanReagents(cat and cat.reagents)
    if #list == 0 then list = CleanReagents(seed and seed.reagents) end
    return list, (cat and Text(cat.name)) or (seed and Text(seed.en))
end

local function MarkStale()
    local p = Saved()
    if p.stale then return end
    p.stale = true
    Changed()
end

local function AutoSync()
    if not NS.Char().estado.autoSync or Prof.IsOpen() then return end
    if type(IsPlayerSpell) ~= "function" then return end
    local p = Saved()
    local names, gone, total, seen, stale = {}, {}, 0, 0, false
    for id in pairs(KnownIDs()) do
        local mine = Entry(p.recipes, id)
        local v = Ask(IsPlayerSpell, id)
        if mine then
            total = total + 1
            if v == true or mine.blind then
                seen = seen + 1
            elseif v == false and Entry(Catalogue(), id) then
                gone[#gone + 1] = id
            end
        elseif v == true then
            local reagents, name = KnownReagents(id)
            if #reagents > 0 and name then
                p.recipes[id] = { name = name, reagents = reagents }
                names[#names + 1] = name
            else
                stale = true
            end
        end
    end
    -- muitas "sumiram" de uma vez = o cliente ainda nao carregou os feiticos
    if #gone > 0 and (seen == 0 or #gone > 0.2 * total) then gone = {} end
    for _, id in ipairs(gone) do p.recipes[id] = nil end
    if stale then MarkStale() end
    if #names > 0 or #gone > 0 then
        Announce(names, #gone)
        Changed()
    end
end

local function AutoSyncSoon()
    NS.Debounce("prof.auto", 0.5, AutoSync)
end

local SlotOf
-- A receita e de Encantamento? (o aviso do jogo vale pra qualquer profissao)
local function IsEnchanting(id)
    if Entry(Catalogue(), id) or Seed(id) then return true end
    local get = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillLineForRecipe
    if type(get) == "function" then
        local ok, line, _, parent = pcall(get, id)
        line, parent = ok and Num(line), ok and Num(parent)
        if line and line > 0 then return line == LINE or parent == LINE end
    end
    local name = Text(Ask(C_Spell and C_Spell.GetSpellName, id))
    return name ~= nil and SlotOf(name) ~= "other"
end

local function OnLearned(_, id)
    if Prof.IsOpen() then
        ScanSoon()
        return
    end
    id = ID(id)
    if id and not Entry(Saved().recipes, id) and IsEnchanting(id) and #KnownReagents(id) == 0 then MarkStale() end
    AutoSyncSoon()
end

local function OnWindow(event)
    if event == "TRADE_SKILL_SHOW" then shown = true end
    SaveLink()
    if CheckWindow() then
        waitShow = nil
        ScanSoon()
    end
end

NS.On("TRADE_SKILL_SHOW", OnWindow)
NS.On("TRADE_SKILL_LIST_UPDATE", OnWindow)
NS.On("TRADE_SKILL_DATA_SOURCE_CHANGED", OnWindow)
NS.On("TRADE_SKILL_CLOSE", function()
    shown = false
    drop = nil
    attempt = attempt + 1           -- cancela a tentativa marcada
    if not waitShow then byHand = false end
    CheckWindow()
end)
NS.On("NEW_RECIPE_LEARNED", OnLearned)
NS.On("LEARNED_SPELL_IN_SKILL_LINE", OnLearned)
NS.On("SKILL_LINES_CHANGED", function()
    NS.Debounce("prof.skill", 0.5, function()
        if Prof.IsOpen() then
            ScanSoon()
            return
        end
        local found, level, max = LiveSkill()
        if found and SaveSkill(level, max) then Changed() end
    end)
end)
NS.OnLogin(function() NS.After(3, AutoSync) end)
NS.Listen("OPCAO", function(_, section, key)
    if section == "estado" and key == "autoSync" then AutoSyncSoon() end
end)

-------------------------------------------------------------------------------
-- Nome, slot e degrau
-------------------------------------------------------------------------------
local TIER = { inferior = 1, minor = 2, lesser = 3, greater = 5, superior = 6, major = 7 }

-- slot, efeito
function SlotOf(name)
    local v = NS.Vocab
    if v and type(v.SlotOfName) == "function" then
        local ok, slot, effect = pcall(v.SlotOfName, name)
        if ok and Text(slot) then return slot, Text(effect) or name end
    end
    return "other", name
end

local function RankOf(effect)
    local word = Lower(effect):match("^(%S+)")
    if not word then return 4 end
    local v = NS.Vocab
    return (v and Num(Ask(v.Tier, word))) or TIER[word] or 4
end

-- So o que vem depois do traco (serve mesmo sem o vocabulario).
local function EffectPart(name)
    return name:match("%s%-%s+(.+)$") or name
end

-------------------------------------------------------------------------------
-- Descricao do feitico (chega aos poucos)
-------------------------------------------------------------------------------
local descriptions, asked = {}, {}      -- asked[id] = { n = pedidos, waiting = bool }

local function Description(id)
    if descriptions[id] then return descriptions[id] end
    if not C_Spell then return nil end
    local text = Text(Ask(C_Spell.GetSpellDescription, id))
    if text then
        descriptions[id] = text
        return text
    end
    local a = asked[id] or { n = 0 }
    asked[id] = a
    if C_Spell.RequestLoadSpellData and not a.waiting and a.n < 3 then
        a.n, a.waiting = a.n + 1, true
        pcall(C_Spell.RequestLoadSpellData, id)
    end
    return nil
end

NS.On("SPELL_DATA_LOAD_RESULT", function(_, id, ok)
    id = ID(id)
    local a = id and asked[id]
    if not a then return end            -- nao fui eu que pedi
    a.waiting = false
    descriptions[id] = nil
    if not NS.IsSecret(ok) and ok ~= false then ChangedSoon() end
end)

-------------------------------------------------------------------------------
-- Efeito curto ("+5 Int"), sempre em ingles: vai pro cliente
-------------------------------------------------------------------------------
-- Reserva minima. NS.Vocab.STAT ("frase" -> { short, word }) vale por cima.
local STAT = {
    ["ranged attack power"] = { short = "RAP", word = "ranged attack power" },
    ["attack power"] = { short = "AP", word = "attack power" },
    ["spell power"] = { short = "SP", word = "spell power" },
    ["spell damage"] = { short = "SP", word = "spell power" },
    ["damage and healing"] = { short = "SP", word = "spell power" },
    ["healing power"] = { short = "Heal", word = "healing" },
    ["healing"] = { short = "Heal", word = "healing" },
    ["all stats"] = { short = "All Stats", word = "all stats" },
    ["all resistances"] = { short = "All Res", word = "all resistance" },
    ["all resistance"] = { short = "All Res", word = "all resistance" },
    ["resistance to all schools of magic"] = { short = "All Res", word = "all resistance" },
    ["resistance to all schools"] = { short = "All Res", word = "all resistance" },
    ["critical strike"] = { short = "Crit", word = "crit" },
    ["crit"] = { short = "Crit", word = "crit" },
    ["stamina"] = { short = "Stam", word = "stamina" },
    ["intellect"] = { short = "Int", word = "intellect" },
    ["strength"] = { short = "Str", word = "strength" },
    ["agility"] = { short = "Agi", word = "agility" },
    ["spirit"] = { short = "Spi", word = "spirit" },
    ["armor"] = { short = "Armor", word = "armor" },
    ["defense"] = { short = "Def", word = "defense" },
    ["health"] = { short = "HP", word = "health" },
    ["mana"] = { short = "Mana", word = "mana" },
    ["damage"] = { short = "Dam", word = "damage" },
    ["additional points of damage"] = { short = "Dam", word = "damage" },
    ["points of damage"] = { short = "Dam", word = "damage" },
    ["additional damage"] = { short = "Dam", word = "damage" },
    ["hit"] = { short = "Hit", word = "hit" },
    ["dodge"] = { short = "Dodge", word = "dodge" },
    ["parry"] = { short = "Parry", word = "parry" },
    ["block"] = { short = "Block", word = "block" },
    ["haste"] = { short = "Haste", word = "haste" },
    ["attack speed"] = { short = "Haste", word = "haste" },
    ["movement speed"] = { short = "Move", word = "movement speed" },
    ["run speed"] = { short = "Move", word = "movement speed" },
    ["mount speed"] = { short = "Mount Speed", word = "mount speed" },
    ["mounted speed"] = { short = "Mount Speed", word = "mount speed" },
    ["mounted movement speed"] = { short = "Mount Speed", word = "mount speed" },
    ["threat"] = { short = "Threat", word = "threat" },
    ["stealth"] = { short = "Stealth", word = "stealth" },
    ["skinning"] = { short = "Skin", word = "skinning" },
    ["mining"] = { short = "Mine", word = "mining" },
    ["herbalism"] = { short = "Herb", word = "herbalism" },
    ["fishing"] = { short = "Fish", word = "fishing" },
}
for _, school in ipairs({ "Fire", "Frost", "Nature", "Shadow", "Arcane", "Holy" }) do
    local low = school:lower()
    STAT[low .. " resistance"] = { short = school .. " Res", word = low .. " resistance" }
    STAT[low .. " damage"] = { short = school .. " Dam", word = low .. " damage" }
end
for _, unit in ipairs({ "sec", "seconds" }) do
    for _, per in ipairs({ "per", "every", "each" }) do
        local tail = " " .. per .. " 5 " .. unit
        STAT["mana" .. tail] = { short = "MP5", word = "mp5" }
        STAT["health" .. tail] = { short = "HP5", word = "hp5" }
        STAT["health and mana" .. tail] = { short = "HP/MP5", word = "health and mana regeneration" }
    end
end

-- Palavras que so valem no nome da receita: a descricao usa outra.
local NAME_ONLY = {
    { "mana regeneration", "MP5", "mp5" }, { "stats", "All Stats", "all stats" },
    { "resistance", "All Res", "all resistance" }, { "deflection", "Def", "defense" },
    { "deflect", "Def", "defense" }, { "protection", "Armor", "armor" },
    { "absorption", "Absorb", "absorption" }, { "beastslayer", "Beast Dam", "beastslayer" },
    { "beastslaying", "Beast Dam", "beastslayer" }, { "fortitude", "HP", "health" },
    { "riding skill", "Mount Speed", "mount speed" },
}
local SCHOOL_POWER = { holy = "Holy", arcane = "Arcane", nature = "Nature", natural = "Nature", fire = "Fire", frost = "Frost", shadow = "Shadow" }

local MARKERS = { "to grant", "to give", "to increase", "to add", "to make", "to provide", "to improve",
    "so that it", "so it", "so that", "granting", "giving" }
local CONNECT = { " to ", " with ", " that ", " which ", " so " }
local STAT_CHANCE = { dodge = true, hit = true, block = true, parry = true, get = true, score = true, crit = true, critically = true, land = true }
local UNIT = { sec = true, secs = true, second = true, seconds = true, min = true, mins = true, minute = true,
    minutes = true, hour = true, hours = true, yard = true, yards = true, yd = true }
local JOINERS = { ["and"] = true, ["or"] = true, your = true, the = true, both = true }
local FILL = { up = true, to = true, a = true, an = true, additional = true, extra = true }
local SKIP = { points = true, point = true, of = true, to = true, the = true, your = true, ["and"] = true, a = true, an = true,
    additional = true, extra = true, by = true, all = true, on = true, ["in"] = true, wearer = true, s = true, skill = true, ["for"] = true }

-- Minusculas, sem quebra nem pontuacao, com um espaco em cada ponta. Ficam
-- letras, numeros (com decimal), %, e o menos colado num numero.
local function Normalize(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " ")
    s = (" " .. Lower(s) .. " "):gsub("(%d),(%d%d%d)%f[%D]", "%1%2")
    s = s:gsub("(%d)[%.,](%d)", "%1\1%2"):gsub("(%s)%-(%d)", "%1\2%2")
    s = s:gsub("[^%w%%\1\2\128-\255]+", " "):gsub("\1", "."):gsub("\2", "-")
    return s
end

-- frases em ordem de tamanho (a mais longa ganha); refeita se o vocabulario trocar
local phrases, phrasesFrom
local function Phrases()
    local extra = NS.Vocab and NS.Vocab.STAT
    if type(extra) ~= "table" then extra = nil end
    if phrases and phrasesFrom == extra then return phrases end
    local all = {}
    for text, s in pairs(STAT) do all[text] = s end
    if extra then
        for text, s in pairs(extra) do
            if type(text) == "string" and type(s) == "table" and Text(s.short) then
                all[(Normalize(text):gsub("^ ", ""):gsub(" $", ""))] = { short = s.short, word = Text(s.word) or text:lower() }
            end
        end
    end
    phrases, phrasesFrom = {}, extra
    for text, s in pairs(all) do
        if text ~= "" then phrases[#phrases + 1] = { text = " " .. text .. " ", stat = s } end
    end
    table.sort(phrases, function(a, b)
        if #a.text ~= #b.text then return #a.text > #b.text end
        return a.text < b.text
    end)
    return phrases
end

-- Atributos em "s", sem um dentro do outro, na ordem do texto.
-- from/to = primeira e ultima letra.
local function FindStats(s)
    local found = {}
    for _, p in ipairs(Phrases()) do
        local at = 1
        while true do
            local a, b = s:find(p.text, at, true)
            if not a then break end
            local free = true
            for _, f in ipairs(found) do
                if a + 1 <= f.to and b - 1 >= f.from then free = false end
            end
            if free then found[#found + 1] = { from = a + 1, to = b - 1, stat = p.stat } end
            at = b
        end
    end
    table.sort(found, function(a, b) return a.from < b.from end)
    return found
end

local function Inside(list, pos)
    for _, f in ipairs(list) do
        if pos >= f.from and pos <= f.to then return f end
    end
end

-- Numeros que podem ser o valor: fora das frases e sem ser duracao ou distancia.
local function FindNumbers(s, stats)
    local out, words = {}, {}
    for a, w in s:gmatch("()(%S+)") do words[#words + 1] = { from = a, to = a + #w - 1, text = w } end
    for i, w in ipairs(words) do
        local n, pct = w.text:match("^(%-?%d+%.?%d*)(%%?)$")
        n = tonumber(n)
        local after = words[i + 1]
        local before = words[i - 1]
        if n and not Inside(stats, w.from) and not (after and UNIT[after.text]) and not (before and before.text == "level") then
            local value, head = n, s:sub(math.max(1, w.from - 30), w.from)
            -- "reduz ... N" vira negativo; vale o verbo mais perto do numero
            local down, up = 0, 0
            for _, v in ipairs({ " reduc", " decreas", " lower" }) do
                down = math.max(down, head:match(".*()" .. v) or 0)
            end
            for _, v in ipairs({ " increas", " add", " grant", " giv" }) do
                up = math.max(up, head:match(".*()" .. v) or 0)
            end
            if down > up and value > 0 then value = -value end
            out[#out + 1] = { from = w.from, to = w.to, value = value, pct = pct == "%" }
        end
    end
    return out, words
end

local function NumberAfterBy(s, st, stats, numbers)
    local at = st.to + 1
    while true do
        local a, b = s:find(" by ", at, true)
        if not a or a - st.to > 70 then return nil end
        -- entre o atributo e o "by" nao pode haver numero; outro atributo so em lista ("forca e vigor")
        local plain, others = true, false
        for p, w in s:sub(st.to + 1, a):gmatch("()(%S+)") do
            local pos = st.to + p
            if w:find("%d") then return nil end
            if Inside(stats, pos) then
                others = true
            elseif not JOINERS[w] then
                plain = false
            end
        end
        if others and not plain then return nil end
        for _, n in ipairs(numbers) do
            if n.from > b - 1 then
                local gap, ok = s:sub(b, n.from - 1), true
                for w in gap:gmatch("%S+") do if not FILL[w] then ok = false end end
                if ok then return n end
                break
            end
        end
        at = b
    end
end

local function PairNumber(s, st, stats, numbers)
    -- "4 health and speed by 8%": o numero colado antes do atributo e o dele
    for _, c in ipairs(numbers) do
        if not c.used and c.to == st.from - 2 then return c end
    end
    local n = NumberAfterBy(s, st, stats, numbers)
    if n then return n end
    local best
    for _, c in ipairs(numbers) do
        if not c.used and c.to < st.from and st.from - c.to - 1 <= 16 then best = c end
    end
    if best then return best end
    for _, c in ipairs(numbers) do
        if not c.used and c.from > st.to and c.from - st.to - 1 <= 18 then return c end
    end
    return nil
end

local function StatOfName(effect)
    local s = Normalize(effect)
    for school, label in pairs(SCHOOL_POWER) do
        if s:find(" " .. school .. " power ", 1, true) then
            return { short = label .. " Power", word = label:lower() .. " power" }
        end
    end
    -- "mana regeneration" antes de "mana"; "resistance" sozinha depois de "fire resistance"
    if s:find(" mana regeneration ", 1, true) then return { short = "MP5", word = "mp5" } end
    local list = FindStats(s)
    if list[1] then return list[1].stat end
    for _, n in ipairs(NAME_ONLY) do
        if s:find(" " .. n[1] .. " ", 1, true) then return { short = n[2], word = n[3] } end
    end
    return nil
end

local function Amount(n)
    local v = n.value
    local text = (v == floor(v)) and string.format("%d", v) or string.format("%.1f", v)
    return (v >= 0 and "+" or "") .. text .. (n.pct and "%" or "")
end

local function Title(w)
    return w:sub(1, 1):upper() .. w:sub(2)
end

-- So a parte que diz o resultado: "armor" em "enchant a piece of chest armor" nao conta.
local function Result(s)
    local at, stop
    for _, m in ipairs(MARKERS) do
        local a, b = s:find(" " .. m .. " ", 1, true)
        if a and (not at or a < at or (a == at and b > stop)) then at, stop = a, b end
    end
    if at then return s:sub(stop) end
    if s:find("^ permanently enchant") or s:find("^ enchants? ") then
        for _, c in ipairs(CONNECT) do
            local a, b = s:find(c, 1, true)
            if a and (not at or a < at) then at, stop = a, b end
        end
        if at then return s:sub(stop) end
    end
    return s
end

-- "chance de esquivar" e atributo; "tem chance de ..." e efeito que dispara as vezes.
local function IsProc(s)
    if not s:find(" chance ", 1, true) then return false, s end
    local verb = s:match(" chance to (%S+) ")
    if verb and STAT_CHANCE[verb] and not s:find(" a chance ", 1, true) and not s:find(" a [%d%.]+%% chance ")
        and not s:find(" %d+ sec") then
        s = s:gsub(" chance to ", " ")
        if not s:find(" chance ", 1, true) then return false, s end
    end
    return true, s
end

-- description + nome do efeito em ingles -> { short, stats, value }
local function ShortEffect(description, effect, english, guess)
    local out = { short = effect, stats = {} }
    if not description then return out end
    local s = Result(Normalize(description))
    local proc
    proc, s = IsProc(s)
    if proc then
        out.short = "Proc"
        return out
    end
    local stats = FindStats(s)
    local numbers, words = FindNumbers(s, stats)
    if #numbers == 0 then return out end

    local picks = {}
    local named = StatOfName(effect)
    if named then
        local n
        for _, st in ipairs(stats) do
            if st.stat.word == named.word then n = n or PairNumber(s, st, stats, numbers) end
        end
        -- "Restore Mana" no nome, "mana per 5 sec" na descricao: vale o mais exato
        for _, st in ipairs(stats) do
            if not n and (" " .. s:sub(st.from, st.to) .. " "):find(" " .. named.word .. " ", 1, true) then
                n = PairNumber(s, st, stats, numbers)
                if n then named = st.stat end
            end
        end
        for _, c in ipairs(numbers) do
            if not n and s:sub(1, c.from - 1):find(" by [%a ]-$") then
                local gap = s:sub(1, c.from - 1):match(".* by (.-)$")
                local ok = true
                for w in gap:gmatch("%S+") do if not FILL[w] then ok = false end end
                if ok then n = c end
            end
        end
        picks[1] = { stat = named, n = n or numbers[1] }
    else
        for _, st in ipairs(stats) do
            if #picks < 2 then
                local n = PairNumber(s, st, stats, numbers)
                local again = picks[1] and picks[1].stat.short == st.stat.short
                if n and not again then
                    n.used = true
                    picks[#picks + 1] = { stat = st.stat, n = n }
                end
            end
        end
    end
    if #picks > 0 then
        local parts = {}
        for i, p in ipairs(picks) do
            parts[i] = Amount(p.n) .. " " .. p.stat.short
            out.stats[i] = { word = p.stat.word, value = p.n.value, pct = p.n.pct }
        end
        -- "Superior Defense" da 70 de armadura: no chat pedem "70 def" e "70 armor"
        if picks[1].stat.word == "defense" and #picks == 1 and (" " .. s .. " "):find(" armor ", 1, true) then
            out.stats[2] = { word = "armor", value = picks[1].n.value, pct = picks[1].n.pct }
        end
        out.short = table.concat(parts, " ")
        out.value = picks[1].n.value
        return out
    end
    -- numero sem atributo conhecido: ate duas palavras depois dele
    if english and guess then
        local n, text, added = numbers[1], nil, 0
        text = Amount(n)
        for _, w in ipairs(words) do
            if w.from > n.to and added < 2 and not SKIP[w.text] then
                if w.text:find("%d") or #text + 1 + #w.text > 12 then break end
                text = text .. " " .. Title(w.text)
                added = added + 1
            end
        end
        out.value = n.value
        if added > 0 then out.short = text end
    end
    return out
end

-------------------------------------------------------------------------------
-- Materiais: preso ao pegar, falta, quantos da pra fazer
-------------------------------------------------------------------------------
local itemTries = {}
local function LoadItem(id)
    local t = itemTries[id] or { n = 0 }
    itemTries[id] = t
    if t.waiting or t.n >= 3 then return end
    t.waiting, t.n = true, t.n + 1
    NS.WhenItem(id, function(info)
        t.waiting = false
        if info then ChangedSoon() end
    end)
end

-- true / false / nil (ainda carregando)
local function ItemIsBoP(id)
    if BOP_KNOWN[id] then return true end
    local info = NS.ItemInfo(id)
    if info then return info.bind == 1 end
    LoadItem(id)
    return nil
end

-- Materiais ja saneados: livro > catalogo > semente.
local function ReagentsOf(id)
    local mine = Entry(Saved().recipes, id)
    local list = CleanReagents(mine and mine.reagents)
    if #list > 0 then return list end
    return (KnownReagents(id))
end

local function NeedsBoP(reagents)
    if #reagents == 0 then return nil end
    local unknown = false
    for _, r in ipairs(reagents) do
        local bop = ItemIsBoP(r.id)
        if bop then return true end
        if bop == nil then unknown = true end
    end
    if unknown then return nil end
    return false
end

function Prof.NeedsBoP(spellID)
    local id = ID(spellID)
    if not id then return nil end
    return NeedsBoP(ReagentsOf(id))
end

function Prof.BoPLeft(spellID)
    local id = ID(spellID)
    if not id then return nil end
    local left
    for _, r in ipairs(ReagentsOf(id)) do
        if ItemIsBoP(r.id) then
            local n = floor(BagCount(r.id) / r.count)
            left = left and min(left, n) or n
        end
    end
    return left
end

-- extra = { [itemID] = qtd } que conta alem das bolsas
function Prof.Craftable(spellID, extra)
    local id = ID(spellID)
    local best
    for _, r in ipairs(id and ReagentsOf(id) or {}) do
        local more = type(extra) == "table" and Num(extra[r.id]) or 0
        local n = floor((BagCount(r.id) + more) / r.count)
        best = best and min(best, n) or n
    end
    return best and best > 0 and best or 0
end

-- So o que falta pra fazer "count" vezes; {} = tem tudo (ou materiais nao lidos).
function Prof.Missing(spellID, count)
    local id, out = ID(spellID), {}
    count = ID(count) or 1
    for _, r in ipairs(id and ReagentsOf(id) or {}) do
        local have, need = BagCount(r.id), r.count * count
        if have < need then out[#out + 1] = { id = r.id, have = have, need = need, missing = need - have } end
    end
    return out
end

function Prof.Reagents()
    local set = {}
    for id, e in pairs(Saved().recipes) do
        if type(id) == "number" and type(e) == "table" then
            for _, r in ipairs(ReagentsOf(id)) do set[r.id] = true end
        end
    end
    return set
end

-------------------------------------------------------------------------------
-- Forca
-------------------------------------------------------------------------------
-- Material de encantar vale sempre pelo degrau (nunca pelo item carregado):
-- assim a ordem da lista nao pula quando os itens chegam.
local function MatLevel(id)
    local m = NS.Mats and NS.Mats.Get and Ask(NS.Mats.Get, id)
    if type(m) ~= "table" then return nil end
    if m.kind == "crystal" then return 60 end
    local level = 5 + 10 * (Num(m.tier) or 1)
    if m.size == "greater" or m.size == "large" then level = level + 5 end
    return min(60, level)
end

local function StrengthOf(reagents, rank)
    local top = 0
    for _, r in ipairs(reagents) do
        local level = MatLevel(r.id)
        if not level then
            local info = NS.ItemInfo(r.id)
            if info then level = info.ilvl else LoadItem(r.id) end
        end
        if level and level > top then top = level end
    end
    return top * 10 + rank
end

-------------------------------------------------------------------------------
-- Ficha da receita. So leitura: a mesma tabela vale ate o proximo RECEITAS.
-------------------------------------------------------------------------------
function Prof.Get(spellID)
    local id = ID(spellID)
    if not id then return nil end
    if cache[id] then return cache[id] end
    local mine, cat, seed = Entry(Saved().recipes, id), Entry(Catalogue(), id), Seed(id)
    if not (mine or cat or seed) then return nil end

    local locale = Ask(GetLocale) or "enUS"
    local en = (cat and Text(cat.en)) or (seed and Text(seed.en))
    local name = cat and cat.locale == locale and Text(cat.name)
        or Text(Ask(C_Spell and C_Spell.GetSpellName, id))
        or (mine and Text(mine.name)) or (cat and Text(cat.name)) or en
    if not name then return nil end
    if not en and English() then en = name end

    local slot, effect = SlotOf(name)
    local enSlot, enEffect = slot, effect
    if en and en ~= name then
        enSlot, enEffect = SlotOf(en)
        if slot == "other" then slot = enSlot end
    end
    -- palavra depois de numero so faz sentido em encanto de verdade ("Creates 5 ..." nao)
    local guess = slot ~= "other" or name:find("^Enchant ") ~= nil
    local short = ShortEffect(Description(id), EffectPart(enEffect), English(), guess)
    local reagents = ReagentsOf(id)
    local rank = RankOf(EffectPart(enEffect))
    local rec = {
        id = id, name = name, en = en, slot = slot, effect = effect,
        short = short.short, stats = short.stats, value = short.value,
        reagents = reagents, learned = mine ~= nil,
        skill = Num(cat and cat.skill) or Num(seed and seed.skill),
        rank = rank, bop = NeedsBoP(reagents), strength = StrengthOf(reagents, rank),
    }
    -- sem descricao, ou sem nada dela: o nome inteiro do efeito, nunca vazio
    if rec.short == EffectPart(enEffect) then rec.short = enEffect end
    cache[id] = rec
    return rec
end

function Prof.Learned(spellID)
    local id = ID(spellID)
    return id ~= nil and Entry(Saved().recipes, id) ~= nil
end

function Prof.Count()
    local learned, known = 0, 0
    for id, e in pairs(Saved().recipes) do
        if type(id) == "number" and type(e) == "table" then learned = learned + 1 end
    end
    for id, e in pairs(Catalogue()) do
        if type(id) == "number" and type(e) == "table" then known = known + 1 end
    end
    return learned, known
end

local function SlotLabel(slot)
    local v = NS.Vocab
    return (v and Text(Ask(v.SlotLabel, slot))) or Title(slot)
end

function Prof.Label(spellID)
    local r = Prof.Get(spellID)
    if not r then return "#" .. tostring(ID(spellID) or "?") end
    if r.slot == "other" then return r.effect end
    return SlotLabel(r.slot) .. " - " .. r.effect
end

-- O que a tela e o anuncio mostram. Efeito que dispara as vezes aparece pelo
-- nome ("Crusader"); a ficha guarda short = "Proc".
function Prof.Short(spellID)
    local r = Prof.Get(spellID)
    if not r then return "#" .. tostring(ID(spellID) or "?") end
    if r.short ~= "Proc" then return r.short end
    if r.en and r.en ~= r.name then return select(2, SlotOf(r.en)) end
    return r.effect
end

function Prof.Full(spellID)
    local id = ID(spellID)
    return id and Description(id) or ""
end

function Prof.Link(spellID)
    local id = ID(spellID)
    if not id then return "" end
    local r = Prof.Get(id)
    return Text(Ask(C_TradeSkillUI and C_TradeSkillUI.GetRecipeLink, id))
        or Text(Ask(C_Spell and C_Spell.GetSpellLink, id))
        or (r and r.name) or ("#" .. id)
end

-------------------------------------------------------------------------------
-- Cabe na peca?
-------------------------------------------------------------------------------
local EQUIP = {
    INVTYPE_CHEST = { chest = true }, INVTYPE_ROBE = { chest = true }, INVTYPE_CLOAK = { cloak = true },
    INVTYPE_WRIST = { bracer = true }, INVTYPE_FEET = { boots = true }, INVTYPE_HAND = { gloves = true },
    INVTYPE_SHIELD = { shield = true }, INVTYPE_2HWEAPON = { ["2h"] = true, weapon = true },
    INVTYPE_WEAPON = { weapon = true }, INVTYPE_WEAPONMAINHAND = { weapon = true },
    INVTYPE_WEAPONOFFHAND = { weapon = true }, INVTYPE_HOLDABLE = { offhand = true },
    INVTYPE_NECK = { neck = true }, INVTYPE_FINGER = { ring = true }, INVTYPE_SHOULDER = { shoulder = true },
    INVTYPE_LEGS = { legs = true }, INVTYPE_HEAD = { head = true },
}

-- A descricao diz que so serve em arma de uma mao? (sem descricao: false)
function Prof.OneHandOnly(spellID)
    local id = ID(spellID)
    local text = id and Description(id)
    if not text then return false end
    local s = Normalize(text)
    return s:find(" one hand", 1, true) ~= nil and s:find(" two hand", 1, true) == nil
end

function Prof.Fits(spellID, itemLink)
    local r = Prof.Get(spellID)
    if not r or itemLink == nil or NS.IsSecret(itemLink) then return false end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(get) ~= "function" then return false end
    local ok, _, _, _, loc = pcall(get, itemLink)
    loc = ok and Text(loc)
    if not loc then return false end
    local set = NS.Vocab and Ask(NS.Vocab.SlotOfEquip, loc)
    if type(set) ~= "table" then set = EQUIP[loc] end
    if not set or not set[r.slot] then return false end
    if loc == "INVTYPE_2HWEAPON" and r.slot == "weapon" and Prof.OneHandOnly(r.id) then return false end
    return true
end

-------------------------------------------------------------------------------
-- Escolhas do jogador: favoritas, valor alto, ocultas, limites
-------------------------------------------------------------------------------
local function Flag(map, id)
    id = ID(id)
    return id ~= nil and map[id] == true
end
-- favorita, limite, oculta e valor alto mudam o que as telas mostram: RECEITAS
local function SetFlag(map, id, on)
    id = ID(id)
    if not id then return false end
    map[id] = on and true or nil
    Changed()
    return on and true or false
end
local function FavMap() return NS.Char().fav.list end
local function HighMap() return NS.DB().altoValor.list end
local function HiddenMap() return NS.Char().oculto.list end
local function LimitMap() return NS.Char().limites.list end

function Prof.IsFav(id) return Flag(FavMap(), id) end
function Prof.ToggleFav(id) return SetFlag(FavMap(), id, not Prof.IsFav(id)) end
function Prof.IsHigh(id) return Flag(HighMap(), id) end
function Prof.SetHigh(id, on) SetFlag(HighMap(), id, on) end
function Prof.IsHidden(id) return Flag(HiddenMap(), id) end
function Prof.SetHidden(id, on) SetFlag(HiddenMap(), id, on) end

-- Favoritas que o addon conhece, da mais forte pra mais fraca.
function Prof.Favs()
    local list, out = {}, {}
    for id, on in pairs(FavMap()) do
        local r = on == true and type(id) == "number" and Prof.Get(id)
        if r then list[#list + 1] = r end
    end
    for i, r in ipairs(Prof.Sort(list, "forca")) do out[i] = r.id end
    return out
end

-- nil = sem limite, 0 = desligada, n = quantas ainda faz
function Prof.Limit(id)
    id = ID(id)
    local n = id and Num(LimitMap()[id])
    if not n or n < 0 then return nil end
    return floor(n)
end

function Prof.SetLimit(id, n)
    id = ID(id)
    if not id then return end
    n = Num(n)
    LimitMap()[id] = n and n >= 0 and min(9999, floor(n)) or nil
    Changed()
end

-- Desconta o que foi feito; devolve quanto sobrou (nil = sem limite).
function Prof.UseLimit(id, casts)
    local left = Prof.Limit(id)
    casts = casts == nil and 1 or ID(casts)
    if not left or left == 0 or not casts then return left end
    left = left > casts and left - casts or 0
    Prof.SetLimit(id, left)
    if left == 0 then NS.Print("%s: acabou o limite, desliguei.", Prof.Label(id)) end
    return left
end

-- Posso oferecer agora? As contas olham as bolsas na hora (sem cache).
function Prof.Available(spellID)
    if not Prof.Learned(spellID) then return false, "nao_aprendida" end
    if Prof.Limit(spellID) == 0 then return false, "desligada" end
    if Prof.IsHidden(spellID) then return false, "oculta" end
    local left = Prof.BoPLeft(spellID)
    if left and left < 1 then return false, "sem_bop" end
    return true
end

function Prof.Strength(spellID)
    local r = Prof.Get(spellID)
    return r and r.strength or 0
end

-------------------------------------------------------------------------------
-- Listas
-------------------------------------------------------------------------------
local SLOTS = { "chest", "cloak", "bracer", "gloves", "boots", "shield", "weapon", "2h", "neck", "offhand", "ring",
    "shoulder", "legs", "head", "other" }

-- Skill exigida; sem ela, uma estimativa pelos materiais (nivel 60 = 300), pra
-- dar pra comparar qualquer par de receitas.
local function SkillKey(r)
    return Num(r.skill) or min(300, floor((Num(r.strength) or 0) / 10) * 5)
end

-- Ordena a propria lista (fichas ou ids) e a devolve.
-- "forca" (padrao), "nivel" (skill da menor pra maior), "slot", "atributo", "nome".
function Prof.Sort(list, how)
    if type(list) ~= "table" then return {} end
    local order = {}
    local slots = NS.Vocab and type(NS.Vocab.SLOTS) == "table" and NS.Vocab.SLOTS or SLOTS
    for i, key in ipairs(slots) do order[key] = i end
    local favFirst = NS.DB().receitas.favFirst
    local rows = {}
    for i, item in ipairs(list) do
        local r = type(item) == "table" and item or Prof.Get(item) or {}
        local stat = type(r.stats) == "table" and r.stats[1]
        rows[i] = {
            item = item, i = i,
            fav = favFirst and Prof.IsFav(r.id) and 0 or 1,
            skill = SkillKey(r), strength = Num(r.strength) or 0,
            slot = order[r.slot or ""] or 99, name = Lower(tostring(r.name or "")),
            stat = stat and tostring(stat.word) or "\255", value = stat and Num(stat.value) or 0,
        }
    end
    -- cada criterio: campo, sentido (1 = crescente, -1 = decrescente)
    local keys = { { "skill", -1 }, { "strength", -1 }, { "name", 1 } }
    if how == "nivel" then
        keys = { { "skill", 1 }, { "strength", 1 }, { "name", 1 } }
    elseif how == "slot" then
        keys = { { "slot", 1 }, { "skill", -1 }, { "strength", -1 }, { "name", 1 } }
    elseif how == "atributo" then
        keys = { { "stat", 1 }, { "value", -1 }, { "name", 1 } }
    elseif how == "nome" then
        keys = { { "name", 1 } }
    end
    table.sort(rows, function(a, b)
        if a.fav ~= b.fav then return a.fav < b.fav end
        for _, k in ipairs(keys) do
            local x, y = a[k[1]], b[k[1]]
            if x ~= y then
                if k[2] == 1 then return x < y end
                return x > y
            end
        end
        return a.i < b.i
    end)
    for i, row in ipairs(rows) do list[i] = row.item end
    return list
end

-- filter: learned = true/false, slot = "chest", fav = true, text = "agi",
-- available = true, hidden = true (so as ocultas) | nil (sem as ocultas) | "todas".
-- Volta na ordem de forca.
function Prof.All(filter)
    filter = type(filter) == "table" and filter or {}
    local text = Text(filter.text)
    text = text and strtrim(Lower(text))
    if text == "" then text = nil end
    local ids, out = {}, {}
    for id in pairs(KnownIDs()) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local ok = filter.hidden == "todas" or Prof.IsHidden(id) == (filter.hidden == true)
        if ok and filter.learned ~= nil then ok = Prof.Learned(id) == (filter.learned and true or false) end
        if ok and filter.fav then ok = Prof.IsFav(id) end
        if ok and filter.available then ok = (Prof.Available(id)) end
        local r = ok and Prof.Get(id)
        if r and filter.slot and r.slot ~= filter.slot then r = nil end
        if r and text then
            local where = Lower(r.name .. "\n" .. (r.en or "") .. "\n" .. r.short .. "\n" .. Prof.Label(id))
            if not where:find(text, 1, true) then r = nil end
        end
        if r then out[#out + 1] = r end
    end
    return Prof.Sort(out, "forca")
end

-------------------------------------------------------------------------------
-- Comandos
-------------------------------------------------------------------------------
NS.Slash("receitas", function() Prof.Update(true) end, "lê as receitas de Encantamento (abre a janela se precisar)")

NS.Slash("catalogo", function()
    local learned, known = Prof.Count()
    NS.Print("Catálogo: %d receitas vistas neste cliente, %d aprendidas por este personagem.", known, learned)
end, "conta as receitas do catálogo")

-- /enc lista: o que da pra fazer com as bolsas de agora; "tudo" mostra o resto tambem
NS.Slash("lista", function(arg)
    local everything = Lower(strtrim(tostring(arg or ""))) == "tudo"
    local rows = {}
    for i, r in ipairs(Prof.All({ learned = true })) do
        local n = Prof.Craftable(r.id)
        if n > 0 or everything then rows[#rows + 1] = { n = n, i = i, id = r.id } end
    end
    if #rows == 0 then
        NS.Print((Prof.Count()) == 0 and "Nenhuma receita lida: abra Encantamento uma vez."
            or "Nenhum encantamento dá para fazer com os materiais das bolsas.")
        return
    end
    table.sort(rows, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.i < b.i
    end)
    NS.Print("Dá para fazer com as bolsas:")
    for _, row in ipairs(rows) do NS.Write("  " .. row.n .. "x " .. Prof.Label(row.id)) end
end, "encantamentos que dá para fazer agora (tudo: mostra todos)")

-- diagnostico do texto curto
NS.Slash("efeitos", function(arg)
    local list = Prof.All({ text = tostring(arg or ""), hidden = "todas" })
    NS.Print("Efeitos curtos: %d", #list)
    for i = 1, min(40, #list) do
        local r = list[i]
        local full = Prof.Full(r.id):gsub("%s+", " ")
        NS.Write("  " .. Prof.Label(r.id) .. " = " .. r.short .. " | " .. (full ~= "" and full or "..."))
    end
    if #list > 40 then NS.Write("  (+" .. (#list - 40) .. ")") end
end, "mostra os efeitos curtos das receitas (com parte do nome)")

NS.Slash("links", function(arg)
    if Lower(strtrim(tostring(arg or ""))) == "limpar" then
        Saved().alt = {}
        NS.Print("Links das outras profissões apagados.")
        return
    end
    local any = false
    for n = 1, 3 do
        local link = Prof.Book(n)
        if link then
            any = true
            NS.Write("  " .. link)
        end
    end
    if not any then NS.Print("Nenhum link de profissão salvo: abra a janela da profissão uma vez.") end
end, "links das profissões (limpar: apaga os das outras)")

NS.Locale.Add({
    [UNSURE] = "could not confirm",
    ["Receitas novas: %s"] = "New recipes: %s",
    ["Receitas que saíram da lista: %d"] = "Recipes gone from the list: %d",
    ["Receitas em dia (%d)."] = "Recipes up to date (%d).",
    ["Este cliente não deixa ler as receitas."] = "This client does not let me read the recipes.",
    ["Saia do combate e clique de novo."] = "Leave combat and click again.",
    ["Abra a janela de Encantamento e clique de novo."] = "Open the Enchanting window and click again.",
    ["Este personagem não tem Encantamento."] = "This character does not have Enchanting.",
    ["Encantamento: %s."] = "Enchanting: %s.",
    ["%s: acabou o limite, desliguei."] = "%s: limit reached, switched off.",
    ["Catálogo: %d receitas vistas neste cliente, %d aprendidas por este personagem."] = "Catalogue: %d recipes seen on this client, %d learned by this character.",
    ["Links das outras profissões apagados."] = "Links of the other professions cleared.",
    ["Nenhum link de profissão salvo: abra a janela da profissão uma vez."] = "No profession link saved: open the profession window once.",
    ["lê as receitas de Encantamento (abre a janela se precisar)"] = "reads the Enchanting recipes (opens the window if needed)",
    ["Nenhuma receita lida: abra Encantamento uma vez."] = "No recipe read yet: open Enchanting once.",
    ["Nenhum encantamento dá para fazer com os materiais das bolsas."] = "No enchant can be made with the materials in the bags.",
    ["Dá para fazer com as bolsas:"] = "You can make with your bags:",
    ["encantamentos que dá para fazer agora (tudo: mostra todos)"] = "enchants you can make now (tudo: shows all)",
    ["Efeitos curtos: %d"] = "Short effects: %d",
    ["mostra os efeitos curtos das receitas (com parte do nome)"] = "shows the short effects of the recipes (with part of the name)",
    ["conta as receitas do catálogo"] = "counts the recipes in the catalogue",
    ["links das profissões (limpar: apaga os das outras)"] = "profession links (limpar: clears the other ones)",
})
