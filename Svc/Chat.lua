-- Encantador - ouvir o chat: cada linha vira (ou nao) um pedido.
-- Um avaliador so (Chat.Evaluate) serve o chat ao vivo, o destaque e a pagina
-- de teste. Contrato em docs/arq/40-atendimento.md, secoes 0 e 8.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next

local Chat = {}
NS.Chat = Chat

NS.Defaults("svc", {
    chSay = true, chYell = true, chWhisper = true, chTrade = true, chGeneral = true,
    chLFG = true, chDefense = true, chServices = true, chWorld = false, chOther = false,
    general = true, strict = "normal", alert = true, tellMissing = true, inInstance = false, hideCities = true,
})
NS.Defaults("words", {
    trigger = {}, invite = {}, filter = {}, specific = {},
    genCity = true, genUnlearned = true, genLinks = false, genLearned = true, genFav = false,
    seeded = 0,
})
NS.Defaults("estado", { mode = "sempre", pause = false }, true)

local SEED = 1
local FACTORY = {
    trigger = { "ench", "chanter" },
    invite = { "inv", "invite" },
    filter = {
        "{rt1}", "{rt2}", "{rt3}", "{rt4}", "{rt5}", "{rt6}", "{rt7}", "{rt8}",
        "{star}", "{circle}", "{coin}", "{diamond}", "{triangle}", "{moon}", "{square}", "{cross}", "{skull}",
        "[wts]", "[selling]", "[sells]", "[lfw]", "[lfm]", "[lfg]", "your mats", "[all] mats",
    },
}
-- palavras que recusam cliente de verdade: a pagina so oferece, nunca liga sozinha
local SUGGESTED = { filter = { "needs", "tips", "free", "recipe", "every", "work", "item" } }
local WORD_KIND = { filter = "filtro", trigger = "gatilho", invite = "convite" }
local MAX_WORDS, MAX_WORD = 300, 60

-- fonte -> meio (como os outros modulos chamam)
local MEDIUM = {
    chSay = "say", chYell = "yell", chWhisper = "whisper", chTrade = "channel", chGeneral = "channel",
    chLFG = "channel", chDefense = "channel", chServices = "channel", chWorld = "channel", chOther = "channel",
    party = "party", raid = "raid", guild = "guild",
}
local SOURCES = {
    { "chSay", "Dizer" }, { "chYell", "Gritar" }, { "chWhisper", "Sussurro" }, { "chTrade", "Comércio" },
    { "chGeneral", "Geral" }, { "chLFG", "Procurando grupo" }, { "chDefense", "Defesa local" },
    { "chServices", "Serviços" }, { "chWorld", "World" }, { "chOther", "Outros canais" },
}
local ZONE_CHANNEL = { [1] = "chGeneral", [2] = "chTrade", [22] = "chDefense", [23] = "chDefense", [26] = "chLFG",
    [42] = "chServices" }
-- nome do canal nos idiomas do cliente (so quando o jogo nao diz o numero)
local CHANNEL_WORDS = {
    chServices = { "services", "servicos", "serviços", "servicios", "dienstleistungen", "servizi" },
    chDefense = { "localdefense", "worlddefense", "defesalocal", "defensalocal", "lokaleverteidigung", "défenselocale",
        "difesalocale" },
    chLFG = { "lookingforgroup", "procurandogrupo", "buscargrupo", "suchenachgruppe", "recherchedegroupe", "cercagruppo" },
    chTrade = { "trade", "comércio", "comercio", "handel", "commerce", "commercio", "торговля" },
    chGeneral = { "general", "geral", "allgemein", "général", "generale", "общий" },
    chWorld = { "world", "mundo" },
}
local CHANNEL_ORDER = { "chServices", "chDefense", "chLFG", "chTrade", "chGeneral", "chWorld" }

local REASON = {
    ignorado = "jogador ignorado",
    fonte_desligada = "canal desligado nas opções",
    link_de_profissao = "a mensagem tem link de profissão",
    oferta = "é oferta, não pedido",
    filtro = "palavra filtrada: %s",
    outra_cidade = "é em outra cidade",
    nao_aprendida = "encantamento que você não aprendeu",
    sem_pedido = "não parece um pedido",
    geral_desligado = "pedido geral desligado nas opções",
}

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Results(ok, ...)
    if ok then return ... end
end

-- chama NS[mod][fn](...) se existir; erro la dentro nao derruba a linha
local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end

local function Str(v)
    if NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    return tonumber(v)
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

local function Table(v)
    return type(v) == "table" and v or {}
end

-- texto como o jogador ve: sem cor, icone nem codigo de link
local function Visible(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    return text
end
Chat.Visible = Visible

-- "wtb [Enchanted Leather]" nao e pedido: nome de item linkado nao vale como
-- gatilho (formula vale). Mesmo tamanho, pra posicao continuar certa.
local function WithoutItems(text)
    return Visible((text:gsub("(|Hitem:[^|]*|h)(.-)(|h)", function(open, label, close)
        local low = label:lower()
        if low:find("enchant ", 1, true) or low:find("formula", 1, true) then return nil end
        return open .. ("_"):rep(#label) .. close
    end)))
end

local function InInstance()
    if not IsInInstance then return false end
    local ok, inside = pcall(IsInInstance)
    if not ok or NS.IsSecret(inside) then return false end
    return inside == true or inside == 1
end

-------------------------------------------------------------------------------
-- Modo de atendimento
-------------------------------------------------------------------------------
local MODES = { "sempre", "janela", "desligado" }
local MODE_LABEL = { sempre = "sempre", janela = "só com a janela aberta", desligado = "desligado" }
local windowOpen = false

local function Mode()
    local mode = NS.Char().estado.mode
    return MODE_LABEL[mode] and mode or "sempre"
end

-- Chat.Working() -> bool, motivo ("desligado" | "instancia" | "janela")
function Chat.Working()
    local mode = Mode()
    if mode == "desligado" then return false, "desligado" end
    if not NS.DB().svc.inInstance and InInstance() then return false, "instancia" end
    if mode == "janela" and not windowOpen then return false, "janela" end
    return true
end

function Chat.SetMode(mode)
    if not MODE_LABEL[mode] then return false end
    local estado = NS.Char().estado
    if estado.mode ~= mode then
        estado.mode = mode
        NS.Emit("TRABALHO")
    end
    return true
end

function Chat.SetPause(on)
    on = on and true or false
    local estado = NS.Char().estado
    if estado.pause ~= on then
        estado.pause = on
        NS.Emit("TRABALHO")
    end
    return on
end

NS.Listen("JANELA", function(_, usable)
    usable = usable and true or false
    if usable == windowOpen then return end
    windowOpen = usable
    if Mode() == "janela" then NS.Emit("TRABALHO") end
end)

local wasInside
NS.On("PLAYER_ENTERING_WORLD", function(_, isLogin)
    local inside = InInstance()
    if wasInside ~= nil and wasInside ~= inside then NS.Emit("TRABALHO") end
    wasInside = inside
    if NS.IsSecret(isLogin) or not isLogin then return end
    local estado = NS.Char().estado
    if Mode() == "sempre" and estado.autoInvite and not estado.pause then
        NS.Print("Convite automático ligado: quem pedir encantamento é convidado sozinho. /enc auto desliga.")
    end
end)

-------------------------------------------------------------------------------
-- Fontes
-------------------------------------------------------------------------------
function Chat.Sources()
    local svc, out = NS.DB().svc, {}
    for i, s in ipairs(SOURCES) do
        out[i] = { key = s[1], label = NS.T(s[2]), on = svc[s[1]] and true or false }
    end
    return out
end

function Chat.SourceLabel(key)
    for _, s in ipairs(SOURCES) do
        if s[1] == key then return NS.T(s[2]) end
    end
    return tostring(key or "")
end

-- o proprio cliente sabe o numero de um canal pelo nome
local function ZoneOf(name)
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    if not info then return nil end
    local ok, data = pcall(info, name)
    if not ok or type(data) ~= "table" then return nil end
    return Num(data.zoneChannelID)
end

-- Chat.SourceOf(nome, zoneChannelID) -> chave da opcao; nil = canal interno
-- de outro addon (LayerCake), que nunca e lido como conversa.
function Chat.SourceOf(channelName, zoneChannelID)
    local name = Str(channelName)
    if name then
        name = Lower(strtrim(name)):gsub("^%d+%.%s*", "")
        if name:find("lcake", 1, true) then return nil end
    end
    local zone = Num(zoneChannelID)
    if zone and ZONE_CHANNEL[zone] then return ZONE_CHANNEL[zone] end
    if not name or name == "" then return "chOther" end
    -- nomes que o cliente traduziu
    if EnumerateServerChannels then
        local list = { pcall(EnumerateServerChannels) }
        if list[1] then
            for i = 2, #list do
                local server = Str(list[i])
                if server and server ~= "" and name:sub(1, #server) == Lower(server) then
                    local id = ZoneOf(server)
                    if id and ZONE_CHANNEL[id] then return ZONE_CHANNEL[id] end
                end
            end
        end
    end
    -- "Trade - City" e "trade" contam; "traders of azeroth" nao
    local head = name:gsub("%s+%-%s.*$", "")
    local tight = head:gsub("%s+", "")
    if head:find("services", 1, true) then return "chServices" end
    for _, key in ipairs(CHANNEL_ORDER) do
        for _, word in ipairs(CHANNEL_WORDS[key]) do
            if tight == word then return key end
        end
    end
    return "chOther"
end

local SOURCE_ALIAS = {
    say = "chSay", yell = "chYell", whisper = "chWhisper", trade = "chTrade", tradelocal = "chTrade",
    general = "chGeneral", lfg = "chLFG", lookingforgroup = "chLFG", localdefense = "chDefense",
    defense = "chDefense", services = "chServices", world = "chWorld", channel = "chOther", other = "chOther",
}
local function Source(source)
    source = Str(source)
    if not source then return nil end
    if MEDIUM[source] then return source end
    local low = source:lower()
    return SOURCE_ALIAS[low] or (MEDIUM[low] and low) or nil
end

-------------------------------------------------------------------------------
-- Palavras do jogador
-------------------------------------------------------------------------------
local function CleanWords(list)
    local out, seen = {}, {}
    for _, w in ipairs(Table(list)) do
        if type(w) == "string" then
            local word = strtrim(w)
            local low = Lower(word)
            if word ~= "" and #word <= MAX_WORD and not seen[low] and #out < MAX_WORDS then
                seen[low] = true
                out[#out + 1] = word
            end
        end
    end
    return out
end

function Chat.Words(list)
    if not WORD_KIND[list] then return {} end
    return CleanWords(NS.DB().words[list])
end

function Chat.Suggested(list)
    return NS.Copy(SUGGESTED[list] or {})
end

-- grava a lista e devolve as palavras com problema: { { word, problem }, ... }
function Chat.SetWords(list, value)
    if not WORD_KIND[list] then return {} end
    local raw, problems = {}, {}
    if type(value) == "table" then
        for _, w in ipairs(value) do raw[#raw + 1] = w end
    else
        for w in tostring(value or ""):gmatch("[^,\r\n]+") do raw[#raw + 1] = w end
    end
    for _, w in ipairs(raw) do
        if type(w) == "string" and #strtrim(w) > MAX_WORD then
            problems[#problems + 1] = { word = strtrim(w), problem = NS.T("palavra longa demais") }
        end
    end
    local words = CleanWords(raw)
    NS.DB().words[list] = words
    if NS.Match and NS.Match.Compile then
        for _, w in ipairs(words) do
            local compiled, problem = Call("Match", "Compile", w, WORD_KIND[list])
            if not compiled then
                problems[#problems + 1] = { word = w, problem = problem or NS.T("não dá para ler esta palavra") }
            end
        end
    end
    NS.Emit("OPCAO", "words", list)
    return problems
end

function Chat.ResetWords(list)
    for name in pairs(FACTORY) do
        if list == nil or list == name then Chat.SetWords(name, NS.Copy(FACTORY[name])) end
    end
end

NS.OnLoad(function()
    local words = NS.DB().words
    if words.seeded >= SEED then return end
    for name, factory in pairs(FACTORY) do
        local merged = {}
        for _, w in ipairs(words[name]) do merged[#merged + 1] = w end
        for _, w in ipairs(factory) do merged[#merged + 1] = w end
        words[name] = CleanWords(merged)
    end
    words.seeded = SEED
end)

-------------------------------------------------------------------------------
-- Gatilhos por encantamento
-------------------------------------------------------------------------------
local function CleanRow(row)
    if type(row) ~= "table" then return nil end
    local id = tonumber(row.id)
    if not id then return nil end
    return { id = id, text = type(row.text) == "string" and row.text or "", words = CleanWords(row.words) }
end

function Chat.Specific()
    local out = {}
    for _, row in ipairs(Table(NS.DB().words.specific)) do
        local clean = CleanRow(row)
        if clean then out[#out + 1] = clean end
    end
    return out
end

-- Chat.SaveSpecific(i ou nil, linha) -> bool, problema. true com texto = aviso.
function Chat.SaveSpecific(i, row)
    local clean = CleanRow(row)
    if not clean then return false, NS.T("escolha um encantamento") end
    if Call("Prof", "Learned", clean.id) ~= true then
        return false, NS.T("você não aprendeu este encantamento")
    end
    if #clean.words == 0 then return false, NS.T("escreva pelo menos uma palavra") end
    local rows = Chat.Specific()
    local at = tonumber(i)
    if not at or not rows[at] then at = #rows + 1 end
    for n, other in ipairs(rows) do
        if n ~= at and other.id == clean.id then
            return false, NS.T("este encantamento já tem uma linha")
        end
    end
    if NS.Match and NS.Match.Compile then
        for _, w in ipairs(clean.words) do
            local compiled, problem = Call("Match", "Compile", w, "gatilho")
            if not compiled then return false, problem or NS.T("não dá para ler esta palavra") end
        end
    end
    rows[at] = clean
    NS.DB().words.specific = rows
    NS.Emit("OPCAO", "words", "specific")
    if clean.text ~= "" then
        local text = Call("Msg", "Fill", clean.text, { name = ("A"):rep(24),
            enchant = Call("Prof", "Link", clean.id) or "" }) or clean.text
        local size = Call("Msg", "Length", text) or #text
        if size > 255 then return true, NS.T("mensagem longa: vai sair em mais de uma linha") end
    end
    return true
end

function Chat.RemoveSpecific(i)
    local rows = Chat.Specific()
    i = tonumber(i)
    if not i or not rows[i] then return false end
    table.remove(rows, i)
    NS.DB().words.specific = rows
    NS.Emit("OPCAO", "words", "specific")
    return true
end

-------------------------------------------------------------------------------
-- Avaliador
-------------------------------------------------------------------------------
local LIST_FIELDS = { "ids", "maybe", "unlearned", "numbers" }
local MAP_FIELDS = { "sure", "how", "slots", "openSlots", "towns" }

-- copia: o avaliador muda a leitura sem mexer na do Match
local function CopyRead(read)
    local out = {}
    for k, v in pairs(Table(read)) do out[k] = v end
    for _, k in ipairs(LIST_FIELDS) do
        local list = {}
        for i, v in ipairs(Table(out[k])) do list[i] = v end
        out[k] = list
    end
    for _, k in ipairs(MAP_FIELDS) do
        local map = {}
        for key, v in pairs(Table(out[k])) do map[key] = v end
        out[k] = map
    end
    return out
end

local function Find(text, word, kind)
    local compiled = Call("Match", "Compile", word, kind)
    if not compiled then return nil end
    local from, to, inside = Call("Match", "Find", text, compiled)
    if not from or inside then return nil end
    return from, to
end

-- "all" nao filtra "all stats" / "all res"
local function FindFilter(text, word)
    local isAll = strtrim((word:gsub("[%[%]%^%$%*]", ""))):lower() == "all"
    for _ = 1, 10 do
        local from, to = Find(text, word, "filtro")
        if not from or not isAll then return from, to end
        local at = text:find("all", from, true)
        local rest = at and (text:sub(at + 3) .. " ")
        if not rest or not (rest:find("^%A*stats?%A") or rest:find("^%A*res%A") or rest:find("^%A*resist")) then
            return from, to
        end
        text = text:sub(1, at - 1) .. "___" .. text:sub(at + 3)
    end
    return nil
end

local function Available(id)
    return Call("Prof", "Available", id) == true
end

-- gatilho por encantamento (depois os gerados dos favoritos): a palavra mais longa
local function SpecificHit(text, low, words, hits)
    local best, normal
    local function Try(id, word, from, to, list, index)
        hits[#hits + 1] = { word = word, list = list, from = from, to = to, id = id }
        if not best or #word > #best.word then best = { id = id, word = word, index = index } end
    end
    local function Whole(word)
        normal = normal or Call("Match", "Normalize", text)
        if type(normal) ~= "string" then return false end
        local w = Call("Match", "Normalize", word)
        w = type(w) == "string" and strtrim(w) or ""
        return w ~= "" and (" " .. normal .. " "):find(" " .. w .. " ", 1, true) ~= nil
    end
    for index, row in ipairs(Chat.Specific()) do
        if Available(row.id) then
            for _, word in ipairs(row.words) do
                local from, to = Find(low, word, "gatilho")
                if from or (not word:find("[%[%]%*#%^%$%%]") and Whole(word)) then
                    Try(row.id, word, from, to, "especifico", index)
                end
            end
        end
    end
    if best or not words.genFav then return best end
    local generated = Table(Call("Match", "Generated"))
    for id, phrases in pairs(Table(generated.fav)) do
        if Available(id) then
            for _, phrase in ipairs(Table(phrases)) do
                if type(phrase) == "string" and Whole(phrase) then
                    local from, to = low:find(phrase, 1, true)
                    Try(id, phrase, from, to, "favorito")
                end
            end
        end
    end
    return best
end

local function SameFaction(townKey)
    local mine = UnitFactionGroup and NS.Plain((UnitFactionGroup("player")))
    if type(mine) ~= "string" then return true end
    for _, town in ipairs(Table(NS.Vocab and NS.Vocab.TOWNS)) do
        if town.key == townKey and type(town.faction) == "string" then
            return town.faction:lower() == mine:lower()
        end
    end
    return true
end

-- cidade da minha faccao, citada no texto, que nao e a minha
local function OtherTown(towns)
    if not next(towns) then return nil end
    local home = Call("City", "Mine") or Call("City", "Here")
    if not home then return nil end                 -- nem escolhi cidade nem estou numa capital
    if towns[home] then return nil end
    local other
    for town in pairs(towns) do
        if SameFaction(town) and (not other or town < other) then other = town end
    end
    return other
end

local function RecipeNames(ids)
    local names = {}
    for _, id in ipairs(ids) do
        local recipe = Table(Call("Prof", "Get", id))
        if type(recipe.name) == "string" then names[#names + 1] = Lower(recipe.name) end
        if type(recipe.en) == "string" and recipe.en ~= recipe.name then names[#names + 1] = Lower(recipe.en) end
    end
    return names
end

local function AllSure(read)
    for _, id in ipairs(read.ids) do
        if not Table(read.sure)[id] then return false end
    end
    return #read.ids > 0
end

-- "ench crusader", "+7 stam chest": so o encantamento, sem palavra de pedido, vale
-- como pedido (words.genLearned). O Match tira a certeza de conversa que so cita um
-- encantamento, mas nao quando ha palavra de encantar ou link: ai le de novo sem eles.
local function Bare(text, read)
    if not AllSure(read) then return false end
    if not read.hasEnchant then return true end
    local enchant = Table(NS.Vocab and NS.Vocab.ENCHANT_WORDS)
    local rest = Lower(Visible(text)):gsub("[%w\128-\255]+", function(w) return enchant[w] and "" or nil end)
    local again = Call("Match", "Read", rest)
    return type(again) == "table" and AllSure(CopyRead(again))
end

-- os passos 1 a 12 da spec; para na primeira recusa, menos com all
local function Judge(verdict, text, author, source, all)
    local svc, words = NS.DB().svc, NS.DB().words
    local whisper = source == "chWhisper"

    local function Refuse(step, reason, detail)
        if not verdict.reason then
            verdict.step, verdict.reason, verdict.detail = step, reason, detail
        end
        return not all
    end

    -- 1
    if author and Call("People", "Ignored", author) and Refuse(1, "ignorado") then return end
    if source and svc[source] == false and Refuse(1, "fonte_desligada", source) then return end

    -- 2
    local read = CopyRead(Call("Match", "Read", text))
    verdict.read = read
    local order = author and Call("Orders", "Get", Key(author)) or nil

    -- 3: so o que eu posso servir; senao a linha segue como encantamento
    local mage = Call("Mage", "Read", text)
    if type(mage) == "table" and mage.offered and not verdict.reason
        and not (type(order) == "table" and order.state == "ativo") then
        verdict.kind, verdict.pass, verdict.step, verdict.mage = "mago", true, 3, mage
        local would, why = Call("Group", "AutoCheck", verdict, order)
        verdict.wouldInvite, verdict.inviteReason = would == true, why
        return
    end

    local low = Lower(Visible(text))

    -- 4
    if words.genLinks and text:find("|Htrade:", 1, true) and Refuse(4, "link_de_profissao") then return end
    -- 5
    -- quem me sussurra o link do meu livro com uma pergunta e cliente
    if whisper and read.offerBy == "link" and read.hasRequest then read.isOffer = false end
    if read.isOffer and Refuse(5, "oferta") then return end

    -- 6
    local names
    for _, word in ipairs(Chat.Words("filter")) do
        local from, to = FindFilter(low, word)
        local where = from and "texto" or nil
        if not where then
            names = names or RecipeNames(read.ids)
            for _, name in ipairs(names) do
                if FindFilter(name, word) then where = "nome" break end
            end
        end
        if where then
            verdict.filters[#verdict.filters + 1] = { word = word, list = "filter", where = where, from = from, to = to }
            if Refuse(6, "filtro", word) then return end
        end
    end

    -- 7
    local spoken = WithoutItems(text)
    local said = Lower(spoken)
    local hit = SpecificHit(spoken, said, words, verdict.triggers)
    if hit then
        local ids = { hit.id }
        for _, id in ipairs(read.ids) do
            if id ~= hit.id then ids[#ids + 1] = id end
        end
        read.ids = ids
        read.sure[hit.id] = true
        read.how[hit.id] = read.how[hit.id] or "gatilho"
        if hit.index then
            verdict.specific, verdict.specificIndex = Chat.Specific()[hit.index], hit.index
        end
    end

    -- 8: so anota o acerto. Quem decide se o gatilho vale como palavra de encantar
    -- e de pedido e o Match.Read (os de fabrica, "ench" e "chanter", nao valem).
    for _, word in ipairs(Chat.Words("trigger")) do
        local from, to = Find(said, word, "gatilho")
        if from then
            verdict.triggers[#verdict.triggers + 1] = { word = word, list = "trigger", from = from, to = to }
            if not all then break end
        end
    end

    -- 9
    if words.genCity and not whisper then
        local town = OtherTown(read.towns)
        if town then
            verdict.town = town
            if Refuse(9, "outra_cidade", town) then return end
        end
    end

    -- 10
    local pass, reason = false, "sem_pedido"
    if hit then
        pass = true
    elseif #read.ids > 0 or #read.maybe > 0 then
        pass = (read.hasRequest or (read.hasEnchant and svc.strict == "amplo")
            or (words.genLearned and Bare(text, read))) and true or false
    elseif #read.unlearned > 0 and words.genUnlearned then
        reason = "nao_aprendida"
    elseif read.hasEnchant and (read.hasRequest or svc.strict == "amplo") then
        pass, reason = svc.general, "geral_desligado"
    end
    if not pass and Refuse(10, reason) then return end

    -- 11
    local who = Table(author and Call("Who", "Result", author))
    local context = {}
    for k, v in pairs(read) do context[k] = v end
    context.key, context.name, context.text = Key(author), author, text
    context.zone = who.zone or Table(order).zone
    local elsewhere = Call("City", "Elsewhere", context)
    verdict.town = verdict.town or elsewhere
    if elsewhere and svc.hideCities and not whisper and Refuse(11, "outra_cidade", elsewhere) then return end

    if verdict.reason then return end
    verdict.pass, verdict.kind, verdict.step = true, "pedido", 10
    -- 12
    local would, why = Call("Group", "AutoCheck", verdict, order)
    verdict.wouldInvite, verdict.inviteReason = would == true, why
end

-- Chat.Evaluate(texto, autor, fonte, opts) -> veredito. Nao muda nada, nao manda nada.
function Chat.Evaluate(text, author, source, opts)
    opts = Table(opts)
    text, author, source = Str(text), Str(author), Source(source)
    local verdict = { kind = "nada", pass = false, filters = {}, triggers = {}, wouldInvite = false,
        read = CopyRead(nil), text = text, author = author, source = source, test = opts.test and true or nil }
    if not text then
        verdict.step, verdict.reason = 1, "sem_pedido"
        return verdict
    end
    Judge(verdict, text, author, source, opts.all == true)
    -- o nome numa linha repassada pode ser forjado: so com o clique do jogador
    if opts.relay and verdict.pass then
        verdict.wouldInvite, verdict.inviteReason = false, NS.T("repassado de outra camada: precisa do seu clique")
    end
    -- palavra de convite no sussurro: convida mesmo que a leitura recuse
    if source == "chWhisper" and author and not verdict.test and Call("Group", "InviteWord", author, text) then
        if not verdict.pass then verdict.kind = "convite" end
        verdict.wouldInvite, verdict.inviteReason = true, nil
    end
    return verdict
end

function Chat.ReasonText(verdict)
    if type(verdict) ~= "table" or not verdict.reason then return "" end
    return NS.T(REASON[verdict.reason] or tostring(verdict.reason), tostring(verdict.detail or ""))
end

-- mesma linha, mesmo veredito: o chat ao vivo e o destaque dividem a resposta
-- por 5 s (senao o convite ja feito mudaria a resposta do segundo a perguntar)
local memo, memoCount = {}, 0
function Chat.EvaluateLine(lineID, text, author, source)
    lineID = Num(lineID)
    if not lineID or lineID <= 0 then return Chat.Evaluate(text, author, source) end
    local now = NS.Clock()
    local hit = memo[lineID]
    if hit and now - hit.at <= 5 and hit.text == text and hit.author == author then return hit.verdict end
    local verdict = Chat.Evaluate(text, author, source)
    if memoCount >= 100 then
        local keep, n = {}, 0
        for id, m in pairs(memo) do
            if now - m.at <= 5 then keep[id] = m n = n + 1 end
        end
        memo, memoCount = keep, n
    end
    if not memo[lineID] then memoCount = memoCount + 1 end
    memo[lineID] = { at = now, text = text, author = author, verdict = verdict }
    return verdict
end

-------------------------------------------------------------------------------
-- Linha ao vivo
-------------------------------------------------------------------------------
-- minha: mesmo GUID, mesmo nome completo, ou (grupo) texto que o Msg mandou
function Chat.IsMine(text, author, source, guid)
    guid = Str(guid)
    if guid and guid ~= "" and UnitGUID then
        local ok, mine = pcall(UnitGUID, "player")
        if ok and Str(mine) and mine == guid then return true end
    end
    local me = Call("People", "Me")
    if me and me == Key(author) then return true end
    if not (guid and guid ~= "") and Call("People", "IsMe", author) == true then return true end
    if source == "party" or source == "raid" then
        return Call("Msg", "SentByMe", text) == true
    end
    return false
end

-- registro que o Orders.Request recebe (mesmos nomes do registro do pedido)
function Chat.Info(text, author, source, verdict)
    verdict = Table(verdict)
    local read = CopyRead(verdict.read)
    local info = {
        key = Key(author), name = author, text = text, display = Visible(text),
        source = source == "chWhisper" and "sussurro" or "chat", channel = source, at = NS.Now(),
        ids = read.ids, sure = read.sure, maybe = read.maybe, unlearned = read.unlearned,
        slots = read.slots, openSlots = read.openSlots, town = verdict.town, specific = verdict.specificIndex,
    }
    local mage = verdict.kind == "mago" and verdict.mage
    if mage then
        info.source, info.service, info.dest, info.dishes = "mago", mage.service, mage.dest, NS.Copy(Table(mage.dishes))
        info.ids, info.sure, info.maybe, info.unlearned, info.slots, info.openSlots = {}, {}, {}, {}, {}, {}
    end
    local who = Call("Who", "Result", author)
    if type(who) == "table" then info.zone, info.level, info.checkedAt = who.zone, who.level, who.t end
    return info
end

local function AlertLine(name, info)
    if info.service == "portal" then return NS.T("%s quer um portal", name) end
    if info.service then return NS.T("%s quer comida ou água", name) end
    local ids = #info.ids > 0 and info.ids or info.maybe
    if #ids == 0 then return NS.T("%s procura um encantador", name) end
    local label = tostring(Call("Prof", "Label", ids[1]) or ids[1])
    if #ids > 1 then label = label .. " (+" .. (#ids - 1) .. ")" end
    -- ids so traz receita aprendida; "maybe" ainda e duvida: nao afirma
    local missing = #info.unlearned
    if #info.ids == 0 then return NS.T("%s quer %s", name, label) end
    if missing > 0 then
        return NS.T("%s quer %s: você tem a receita, mas falta a de %s", name, label,
            tostring(Call("Prof", "Label", info.unlearned[1]) or info.unlearned[1]) .. (missing > 1 and " (+" .. (missing - 1) .. ")" or ""))
    end
    return NS.T(#ids > 1 and "%s quer %s: você tem as receitas" or "%s quer %s: você tem a receita", name, label)
end

-- Pediram algo que eu nao sei fazer: uma linha so para mim, sem criar pedido.
local told = {}                 -- [cliente .. receita] = relogio
local function TellMissing(name, verdict)
    local svc, read = NS.DB().svc, Table(verdict.read)
    local ids = Table(read.unlearned)
    if not (svc.alert and svc.tellMissing and Chat.Working()) or #ids == 0 then return end
    if not (read.hasRequest or read.hasEnchant) then return end
    local now, mark = NS.Clock(), (Key(name) or "") .. "\1" .. tostring(ids[1])
    for k, at in pairs(told) do if now - at > 600 then told[k] = nil end end
    if told[mark] and now - told[mark] < math.max(60, tonumber(svc.dedupe) or 60) then return end
    told[mark] = now
    local label = tostring(Call("Prof", "Label", ids[1]) or ids[1])
    if #ids > 1 then label = label .. " (+" .. (#ids - 1) .. ")" end
    if Call("Prof", "Count") == 0 then
        NS.Print("%s quer %s. Abra a janela de Encantamento uma vez para eu saber quais receitas você tem.", name, label)
    else
        NS.Print("%s quer %s: você não tem a receita", name, label)
    end
end

local function Announce(name, info)
    if not Chat.Working() then return end
    if NS.DB().svc.alert then NS.Print("%s", AlertLine(name, info)) end
    Call("Sound", "Play", "pedido")
end

local function AutoInvite(author, verdict, order)
    local ok, reason = Call("Group", "Invite", author, verdict.kind == "mago" and "mago" or "pedido")
    if not ok and type(order) == "table" then order.inviteReason = reason end
end

local function Request(text, author, source, verdict, extra)
    local info = Chat.Info(text, author, source, verdict)
    if extra.relay then info.source = "relay" end
    local order, _, isRepeat = Call("Orders", "Request", info)
    if type(order) == "table" then
        order.inviteReason = not verdict.wouldInvite and verdict.inviteReason or nil
        if extra.test then order.test = true end
    end
    if not isRepeat then Announce(author, info) end
    if extra.test or not verdict.wouldInvite then return end
    -- pedido repetido de quem ja foi convidado nunca convida de novo
    if isRepeat and type(order) == "table" and order.invitedAt then return end
    AutoInvite(author, verdict, order)
end

-- Chat.Process(texto, autor, fonte, extra) -> veredito ou nil
-- extra = { guid, lineID, relay = bool, test = bool }
-- test: pedido de mentira na tela; nada de convite, sussurro ou registro.
function Chat.Process(text, author, source, extra)
    text, author, source, extra = Str(text), Str(author), Source(source), Table(extra)
    if not text or not author or not source or text == "" or not Key(author) then return nil end
    local medium = MEDIUM[source]
    local group = medium == "party" or medium == "raid"
    local public = medium == "say" or medium == "yell" or medium == "channel"

    if extra.test then
        local verdict = Chat.Evaluate(text, author, source, { test = true })
        if verdict.pass then Request(text, author, source, verdict, extra) end
        return verdict
    end

    -- 1
    if Chat.IsMine(text, author, source, extra.guid) then
        if not extra.relay then
            if medium ~= "guild" then Call("Log", "Add", medium, author, text) end
            if not Call("Msg", "SentByMe", text) then Call("Answers", "Own", nil, text, medium) end
        end
        return nil
    end
    -- 2
    if not NS.DB().svc.inInstance and InInstance() then
        if group then Call("Log", "Add", medium, author, text) end
        return nil
    end
    -- 3: linha publica so vai pro registro depois da decisao (o Log guarda as
    -- que viraram pedido ou sao de cliente)
    if group or medium == "whisper" then Call("Log", "Add", medium, author, text) end
    if public and not extra.relay then Call("Relay", "Seen", author, text) end

    if Call("People", "Ignored", author) then return nil end

    -- 4: "!comando" nunca vira pedido
    local command = not public and text:find("^%s*!%s*%S") ~= nil
    if command and Call("Answers", "Command", author, text, medium) then return nil end

    local verdict, taken
    if not command then
        -- o veredito sai antes do convite por palavra, que mudaria a resposta
        if extra.relay then
            verdict = Chat.Evaluate(text, author, source, { relay = true })
        elseif public or medium == "whisper" then
            verdict = Chat.EvaluateLine(extra.lineID, text, author, source)
        end
        if verdict and verdict.reason == "nao_aprendida" then TellMissing(author, verdict) end
        -- 5: o pedido ja nasce la dentro, com os encantamentos lidos
        if medium == "whisper" and not extra.relay then
            local known = Call("Orders", "Get", Key(author)) ~= nil
            local handled, order = Call("Group", "OnInviteWord", author, text)
            if handled then
                taken = true
                if not known then Announce(author, Chat.Info(text, author, source, { read = order })) end
            end
        end
        -- 6
        local answered = not public and Call("Answers", "Question", author, text, medium) == true
        -- 7
        if verdict and verdict.pass and not answered and not taken then
            taken = true
            Request(text, author, source, verdict, extra)
        end
    end
    if public then Call("Log", "Add", medium, author, text) end
    -- 8
    if not taken and (medium == "whisper" or medium == "say" or group) then
        Call("Orders", "Mention", author, text, medium)
    end
    return verdict
end

-------------------------------------------------------------------------------
-- Eventos do chat
-------------------------------------------------------------------------------
local function GroupSource()
    if IsInRaid and NS.Plain(IsInRaid()) then return "raid" end
    return "party"
end

local EVENT_SOURCE = {
    CHAT_MSG_SAY = "chSay", CHAT_MSG_YELL = "chYell", CHAT_MSG_WHISPER = "chWhisper", CHAT_MSG_GUILD = "guild",
    CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party", CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid",
    CHAT_MSG_INSTANCE_CHAT = GroupSource, CHAT_MSG_INSTANCE_CHAT_LEADER = GroupSource,
}

-- fonte de um evento de chat (o destaque usa a mesma conta); nil = nao ler
function Chat.EventSource(event, channelName, zoneChannelID, baseName)
    if event == "CHAT_MSG_CHANNEL" then
        return Chat.SourceOf(Str(baseName) or channelName, zoneChannelID)
    end
    local source = EVENT_SOURCE[event]
    if type(source) == "function" then return source() end
    return source
end

local function OnLine(event, text, author, _, channelName, _, _, zoneChannelID, _, baseName, _, lineID, guid)
    text, author = Str(text), Str(author)
    if not text or not author then return end
    local source = Chat.EventSource(event, channelName, zoneChannelID, baseName)
    if Str(guid) then Call("People", "Learn", guid, author) end
    if source then Chat.Process(text, author, source, { lineID = Num(lineID), guid = Str(guid) }) end
end
for event in pairs(EVENT_SOURCE) do NS.On(event, OnLine) end
NS.On("CHAT_MSG_CHANNEL", OnLine)

-- sussurro que eu mandei: o "autor" do evento e quem recebeu
NS.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    text, target = Str(text), Str(target)
    if not text or not target then return end
    Call("Log", "Add", "whisper", NS.Player(), text, target)
    if not Call("Msg", "SentByMe", text) then Call("Answers", "Own", target, text, "whisper") end
end)

-------------------------------------------------------------------------------
-- Comandos
-------------------------------------------------------------------------------
NS.Slash("atender", function(arg)
    arg = strtrim(tostring(arg or "")):lower()
    if arg == "" then
        local now = Mode()
        for i, mode in ipairs(MODES) do
            if mode == now then arg = MODES[i % #MODES + 1] break end
        end
    end
    if not Chat.SetMode(arg) then
        NS.Print("Use: /enc atender sempre, janela ou desligado.")
        return
    end
    NS.Print("Atendimento: %s.", NS.T(MODE_LABEL[Mode()]))
end, "modo de atendimento: sempre, janela ou desligado")

NS.Slash("pausa", function()
    local on = Chat.SetPause(not NS.Char().estado.pause)
    NS.Print(on and "Convites pausados: o addon não convida ninguém sozinho." or "Convites liberados.")
end, "pausa ou libera os convites")

local function Names(ids)
    local out = {}
    for i, id in ipairs(ids) do out[i] = tostring(Call("Prof", "Label", id) or id) end
    return table.concat(out, "; ")
end

NS.Slash("teste", function(text)
    text = strtrim(tostring(text or ""))
    if text == "" then
        NS.Print("Escreva a frase depois do comando: /enc teste lf ench crusader")
        return
    end
    local v = Chat.Evaluate(text, "Cliente Teste", "chTrade", { all = true })
    if v.pass then NS.Print("É um pedido.") else NS.Print("Não é pedido: %s", Chat.ReasonText(v)) end
    if #v.read.ids > 0 then NS.Write("  " .. NS.T("Encantamentos: %s", Names(v.read.ids))) end
    if #v.read.maybe > 0 then NS.Write("  " .. NS.T("Talvez: %s", Names(v.read.maybe))) end
    if #v.read.unlearned > 0 then NS.Write("  " .. NS.T("Não aprendidos: %s", Names(v.read.unlearned))) end
    for _, f in ipairs(v.filters) do NS.Write("  " .. NS.T("Filtro: %s", f.word)) end
    for _, t in ipairs(v.triggers) do NS.Write("  " .. NS.T("Gatilho: %s", t.word)) end
    if v.pass then
        NS.Write("  " .. (v.wouldInvite and NS.T("Seria convidado sozinho.")
            or NS.T("Não seria convidado sozinho: %s", tostring(v.inviteReason or "-"))))
    end
end, "mostra como uma frase é lida (não cria nada)")

NS.Slash("simular", function(text)
    text = strtrim(tostring(text or ""))
    if text == "" then
        NS.Print("Escreva a frase depois do comando: /enc simular lf ench crusader")
        return
    end
    local v = Chat.Process(text, "Cliente Teste", "chTrade", { test = true })
    if v and not v.pass then NS.Print("Não é pedido: %s", Chat.ReasonText(v)) end
end, "cria um pedido de mentira com a frase (não convida nem sussurra)")

NS.Locale.Add({
    ["Dizer"] = "Say", ["Gritar"] = "Yell", ["Sussurro"] = "Whisper", ["Comércio"] = "Trade",
    ["Geral"] = "General", ["Procurando grupo"] = "Looking for group", ["Defesa local"] = "Local defense",
    ["Serviços"] = "Services", ["Outros canais"] = "Other channels",
    ["jogador ignorado"] = "ignored player",
    ["canal desligado nas opções"] = "channel turned off in the options",
    ["a mensagem tem link de profissão"] = "the message has a profession link",
    ["é oferta, não pedido"] = "it is an offer, not a request",
    ["palavra filtrada: %s"] = "filtered word: %s",
    ["é em outra cidade"] = "it is in another city",
    ["encantamento que você não aprendeu"] = "an enchant you have not learned",
    ["não parece um pedido"] = "does not look like a request",
    ["pedido geral desligado nas opções"] = "general requests are off in the options",
    ["sempre"] = "always", ["só com a janela aberta"] = "only with the window open", ["desligado"] = "off",
    ["Convite automático ligado: quem pedir encantamento é convidado sozinho. /enc auto desliga."] =
        "Auto invite is on: whoever asks for an enchant is invited by itself. /enc auto turns it off.",
    ["palavra longa demais"] = "word is too long",
    ["não dá para ler esta palavra"] = "this word cannot be read",
    ["escolha um encantamento"] = "choose an enchant",
    ["você não aprendeu este encantamento"] = "you have not learned this enchant",
    ["escreva pelo menos uma palavra"] = "write at least one word",
    ["este encantamento já tem uma linha"] = "this enchant already has a row",
    ["mensagem longa: vai sair em mais de uma linha"] = "long message: it will be sent in more than one line",
    ["%s quer um portal"] = "%s wants a portal",
    ["%s quer comida ou água"] = "%s wants food or water",
    ["%s procura um encantador"] = "%s is looking for an enchanter",
    ["%s quer %s"] = "%s wants %s",
    ["%s quer %s: você tem a receita"] = "%s wants %s: you have the recipe",
    ["%s quer %s: você tem as receitas"] = "%s wants %s: you have the recipes",
    ["%s quer %s: você tem a receita, mas falta a de %s"] = "%s wants %s: you have the recipe, but not the one for %s",
    ["%s quer %s: você não tem a receita"] = "%s wants %s: you do not have the recipe",
    ["%s quer %s. Abra a janela de Encantamento uma vez para eu saber quais receitas você tem."] =
        "%s wants %s. Open the Enchanting window once so I can learn which recipes you have.",
    ["repassado de outra camada: precisa do seu clique"] = "relayed from another layer: needs your click",
    ["Use: /enc atender sempre, janela ou desligado."] = "Use: /enc atender sempre, janela or desligado.",
    ["Atendimento: %s."] = "Service: %s.",
    ["modo de atendimento: sempre, janela ou desligado"] = "service mode: sempre, janela or desligado",
    ["Convites pausados: o addon não convida ninguém sozinho."] = "Invites paused: the add-on invites nobody by itself.",
    ["Convites liberados."] = "Invites allowed.",
    ["pausa ou libera os convites"] = "pauses or allows the invites",
    ["Escreva a frase depois do comando: /enc teste lf ench crusader"] =
        "Write the sentence after the command: /enc teste lf ench crusader",
    ["Escreva a frase depois do comando: /enc simular lf ench crusader"] =
        "Write the sentence after the command: /enc simular lf ench crusader",
    ["É um pedido."] = "It is a request.",
    ["Não é pedido: %s"] = "Not a request: %s",
    ["Encantamentos: %s"] = "Enchants: %s", ["Talvez: %s"] = "Maybe: %s",
    ["Não aprendidos: %s"] = "Not learned: %s", ["Filtro: %s"] = "Filter: %s", ["Gatilho: %s"] = "Trigger: %s",
    ["Seria convidado sozinho."] = "Would be invited by itself.",
    ["Não seria convidado sozinho: %s"] = "Would not be invited by itself: %s",
    ["mostra como uma frase é lida (não cria nada)"] = "shows how a sentence is read (creates nothing)",
    ["cria um pedido de mentira com a frase (não convida nem sussurra)"] =
        "creates a fake request from the sentence (never invites or whispers)",
})
