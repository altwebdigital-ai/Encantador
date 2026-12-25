-- Encantador - anuncios: monta o texto pelos favoritos (ou usa o que o jogador
-- escreveu) e publica UM canal por clique ou tecla.
--
-- Ads.Post e Ads.Next: CHAMAR SO DE CLIQUE, TECLA OU MACRO. O jogo recusa SAY,
-- YELL e canal vindos de relogio ou evento; nada aqui se agenda sozinho.
--
-- Canais (key): trade, yell, say, general, lfg, defense, world, services; em
-- Ads.Post tambem guild, party, raid, "caixa" ou o numero do canal.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Ads = {}
NS.Ads = Ads

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, min, max = math.floor, math.min, math.max

local LIMIT = 255
local PIN_GUESS = 105           -- o ponto no mapa so e lido na hora de publicar
local SOON = 15                 -- s: publicar de novo pelo menu avisa
local MACRO_NAME, MACRO_LINE = "Enc Anúncio", "/enc anuncio proximo"
local MACRO_MAX = 255
local PIPE = " || "             -- no chat, "||" aparece como uma barra so

-- list = lista congelada quando ads.auto esta desligado
NS.Defaults("ads", { fromFav = true, lfw = false, auto = true, channels = {}, cooldown = 90, last = {}, list = "" }, true)

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
local function Opt() return NS.Char().ads end

local function Ask(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b = NS.Safe(f, ...)
    if ok then return a, b end
    return nil
end

local function Str(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Num(v)
    if v == nil or NS.IsSecret(v) then return nil end
    v = tonumber(v)
    return v and v == v and v < math.huge and v > -math.huge and v or nil
end

local function List(v)
    return type(v) == "table" and not NS.IsSecret(v) and v or {}
end

local function Template(key)
    return strtrim(Str(Ask("Msg", "Get", key)) or "")
end

local function Fill(text, vars)
    local out, missing = Ask("Msg", "Fill", text, vars)
    return Str(out) or "", List(missing)
end

-------------------------------------------------------------------------------
-- Lista pelos favoritos
-------------------------------------------------------------------------------
-- anuncio vai pra outros jogadores: nomes em ingles, nunca pelo NS.T
local SLOT_ORDER = { "chest", "cloak", "bracer", "gloves", "boots", "shield", "weapon", "2h", "neck", "offhand", "ring",
    "shoulder", "legs", "head", "other" }
local SLOT_EN = { chest = "Chest", cloak = "Cloak", bracer = "Bracer", gloves = "Gloves", boots = "Boots", shield = "Shield",
    weapon = "Weapon", ["2h"] = "2H Weapon", neck = "Neck", offhand = "Off-hand", ring = "Ring", shoulder = "Shoulder",
    legs = "Legs", head = "Head", other = "Other" }

-- Entradas de um lugar: nome dos que disparam primeiro, depois do maior numero
-- pro menor; "+5 Str" e "+5 Agi" viram "+5 Str/Agi".
local function Entries(ids)
    local out, byAmount, seen = {}, {}, {}
    for _, id in ipairs(ids) do
        local short = Str(Ask("Prof", "Short", id))
        short = short and strtrim((short:gsub("|", ""):gsub("%c+", " ")))
        if short and short ~= "" and not seen[short:lower()] then
            seen[short:lower()] = true
            local amount, stat = short:match("^([%+%-]%d[%d%.]*%%?) (%S+)$")
            local value = tonumber(short:match("%d[%d%.]*"))
            local e = amount and byAmount[amount]
            if e then
                e.text = e.text .. "/" .. stat
            else
                e = { text = short, value = value or math.huge, pos = #out + 1 }
                out[#out + 1] = e
                if amount then byAmount[amount] = e end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.pos < b.pos
    end)
    return out
end

-- -> { { slot, entries = { texto } }, ... }, quantas entradas
local function Groups()
    local bySlot, seen, total = {}, {}, 0
    for _, id in ipairs(List(Ask("Prof", "Favs"))) do
        if not seen[id] and (Ask("Prof", "Available", id)) == true then
            seen[id] = true
            local r = Ask("Prof", "Get", id)
            if type(r) == "table" then
                local slot = SLOT_EN[r.slot] and r.slot or "other"
                bySlot[slot] = bySlot[slot] or {}
                table.insert(bySlot[slot], id)
            end
        end
    end
    local order = NS.Vocab and List(NS.Vocab.SLOTS) or SLOT_ORDER
    if #order == 0 then order = SLOT_ORDER end
    local out = {}
    for _, slot in ipairs(order) do
        local entries = bySlot[slot] and Entries(bySlot[slot]) or {}
        if #entries > 0 and SLOT_EN[slot] then
            out[#out + 1] = { slot = slot, entries = entries }
            total = total + #entries
        end
    end
    return out, total
end

-- Texto com as "keep" primeiras entradas
local function GroupsText(groups, keep)
    local parts = {}
    for _, g in ipairs(groups) do
        local texts = {}
        for _, e in ipairs(g.entries) do
            if keep > 0 then
                texts[#texts + 1] = e.text
                keep = keep - 1
            end
        end
        if #texts > 0 then parts[#parts + 1] = SLOT_EN[g.slot] .. ": " .. table.concat(texts, ", ") end
    end
    return table.concat(parts, PIPE)
end

-- build(lista) -> texto completo. Tira entradas do fim ate caber em "room" bytes.
local function Fit(groups, total, room, build)
    local more = Template("adMore")
    for keep = total, 0, -1 do
        local list = GroupsText(groups, keep)
        if keep < total and more ~= "" then list = list .. (list ~= "" and " " or "") .. more end
        local text = build(list)
        if #text <= room or keep == 0 then return text, keep < total, total - keep end
    end
end

-------------------------------------------------------------------------------
-- O texto
-------------------------------------------------------------------------------
local function Has(raw, tag, old)
    return raw:lower():find(tag, 1, true) ~= nil or (old ~= nil and raw:find("%f[%w_]" .. old .. "%f[^%w_]") ~= nil)
end

-- O ponto no mapa muda o marcador do jogador: fora da hora de publicar so conta
-- o tamanho dele. -> bytes a mais
local function Pin(raw, vars, live)
    if not Has(raw, "{pin}", "MAPPIN") then return 0 end
    vars.pin = live and (Str(Ask("City", "Pin")) or Str(Ask("City", "Location"))) or ""
    return live and 0 or PIN_GUESS
end

-- Preenche e tira o que ficou sem valor: etiqueta crua nunca vai pro canal.
local function FillAll(raw, vars)
    local out, missing = Fill(raw, vars)
    for _, tag in ipairs(missing) do out = out:gsub("%s?{" .. tag .. "}", "") end
    return strtrim(out)
end

-- live = vai publicar agora: le o ponto do mapa de verdade.
local function Build(live)
    local o = Opt()
    local groups, total = Groups()
    local info = { generated = false, cut = false, dropped = 0, noBook = false }
    local lfw = o.lfw and "LFW " or ""
    local book = Str(Ask("Prof", "Book", 1))
    local text, extra = nil, 0

    if o.fromFav and total > 0 then
        info.generated = true
        info.noBook = not book
        local raw = Template("adTail")
        local vars = {}
        extra = Pin(raw, vars, live)
        local tail = FillAll(raw, vars)
        local linked = Has(raw, "{book}", "PROFLINK")
        local head = lfw .. ((book and not linked) and book .. " " or "")
        text, info.cut, info.dropped = Fit(groups, total, LIMIT - extra, function(list)
            if list ~= "" and tail ~= "" then return head .. list .. " - " .. tail end
            return head .. list .. tail
        end)
    else
        local raw = Template("adText")
        if raw == "" then
            info.length, info.left = 0, LIMIT
            return "", info
        end
        info.noBook = not book and Has(raw, "{book}", "PROFLINK")
        local vars = {}
        extra = Pin(raw, vars, live)
        local function Whole(list)
            vars.lista = list
            return lfw .. FillAll(raw, vars)
        end
        if Has(raw, "{lista}") then
            if o.auto then
                text, info.cut, info.dropped = Fit(groups, total, LIMIT - extra, Whole)
            else
                -- congelada: a lista de quando o texto foi salvo
                if not Str(o.list) then o.list = GroupsText(groups, total) end
                text = Whole(o.list)
            end
        else
            text = Whole("")
        end
    end
    info.length = #text + extra
    info.left = LIMIT - info.length
    return text, info
end

-- -> texto, { generated, cut, length, left, dropped, noBook }. left negativo =
-- passou do limite. Nao publica nem mexe no mapa.
function Ads.Text()
    return Build(false)
end

-- Texto escrito pelo jogador (nil = volta ao padrao).
function Ads.SetText(text)
    text = text ~= nil and not NS.IsSecret(text) and tostring(text) or nil
    Opt().list = ""
    if text then Ask("Msg", "Set", "adText", text) else Ask("Msg", "Reset", "adText") end
end

-------------------------------------------------------------------------------
-- Canais
-------------------------------------------------------------------------------
local CHANNELS = {
    { key = "trade", label = "Comércio", zone = 2, names = { "trade" } },
    { key = "yell", label = "Gritar", say = "YELL" },
    { key = "say", label = "Dizer", say = "SAY" },
    { key = "general", label = "Geral", zone = 1, names = { "general" } },
    { key = "lfg", label = "Procurando grupo", zone = 26, names = { "lookingforgroup", "looking for group" } },
    { key = "defense", label = "Defesa local", zone = 22, names = { "localdefense", "local defense" } },
    { key = "world", label = "Mundo", names = { "world" } },
    { key = "services", label = "Serviços", zone = 42, names = { "services", "trade (services)" } },
}
local BY_KEY = {}
for _, c in ipairs(CHANNELS) do BY_KEY[c.key] = c end
BY_KEY.localdefense = BY_KEY.defense
BY_KEY.guild = { key = "guild", say = "GUILD" }
BY_KEY.party = { key = "party", say = "PARTY" }
BY_KEY.raid = { key = "raid", say = "RAID" }

-- Canais em que o jogador esta: { { id, name, zone }, ... }
local function Joined()
    local out = {}
    if type(GetChannelList) ~= "function" then return out end
    local list = { pcall(GetChannelList) }
    if not list[1] then return out end
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    for i = 2, 200, 3 do
        local id, name, off = Num(list[i]), Str(list[i + 1]), list[i + 2]
        if not id then break end
        if name and (NS.IsSecret(off) or not off) then
            local zone
            if info then
                for _, which in ipairs({ name, tostring(id) }) do
                    local ok, data = pcall(info, which)
                    zone = zone or (ok and type(data) == "table" and not NS.IsSecret(data) and Num(data.zoneChannelID)) or nil
                end
            end
            out[#out + 1] = { id = id, name = name:lower():gsub("^%d+%.%s*", ""), zone = zone }
        end
    end
    return out
end

-- Numero do canal: pela zona do jogo (qualquer idioma), senao pelo comeco do nome.
local function NumberOf(c, joined)
    if c.zone then
        for _, ch in ipairs(joined) do if ch.zone == c.zone then return ch.id end end
    end
    for _, name in ipairs(c.names or {}) do
        for _, ch in ipairs(joined) do
            -- palavra inteira: "world" nao e "worlddefense", "trade" nao e "traders"
            local rest = ch.name:sub(#name + 1)
            if ch.name:sub(1, #name) == name and not rest:find("^[%w_\128-\255]")
                and (c.key ~= "trade" or not rest:find("services", 1, true)) then
                return ch.id
            end
        end
    end
    return nil
end

-- onde -> chave da espera, destino pro Msg.Post | nil, motivo
local function Resolve(where)
    if where == nil or NS.IsSecret(where) then return nil, "canal desconhecido" end
    if where == "caixa" then return "caixa", "caixa" end
    local joined = Joined()
    local n = Num(where)
    if n then
        for _, c in ipairs(CHANNELS) do
            if c.names and NumberOf(c, joined) == n then return c.key, n end
        end
        for _, ch in ipairs(joined) do if ch.id == n then return ch.name, n end end
        return nil, "canal não disponível"
    end
    local c = BY_KEY[tostring(where):lower()]
    if not c then return nil, "canal desconhecido" end
    if c.say then return c.key, c.say end
    local id = NumberOf(c, joined)
    if not id then return nil, "canal não disponível" end
    return c.key, id
end

local function Cooldown()
    return max(10, min(3600, Num(Opt().cooldown) or 90))
end

-- Segundos desde o ultimo anuncio neste canal, ou nil. Relogio que voltou no
-- tempo (outro servidor) nao prende o canal.
local function Since(key)
    local t = Num(Opt().last[key])
    local ago = t and NS.Now() - t
    return ago and ago >= 0 and ago or nil
end

local function ReadyIn(key)
    local ago = Since(key)
    return ago and max(0, floor(Cooldown() - ago + 0.5)) or 0
end

local function Ticked(key)
    local ticks = Opt().channels
    if next(ticks) == nil then return key == "trade" end
    return ticks[key] == true
end

function Ads.Channels()
    local joined, out = Joined(), {}
    for i, c in ipairs(CHANNELS) do
        out[i] = { key = c.key, label = NS.T(c.label), ticked = Ticked(c.key), readyIn = ReadyIn(c.key),
            available = c.say ~= nil or NumberOf(c, joined) ~= nil }
    end
    return out
end

-------------------------------------------------------------------------------
-- Publicar (clique ou tecla)
-------------------------------------------------------------------------------
local bookWarned = false

local function Send(key, dest)
    -- recusa pelo tamanho antes de mexer no ponto do mapa
    local text, info = Build(false)
    if text == "" then return false, "anúncio vazio" end
    if info.left < 0 then return false, NS.T("o anúncio passou %d caracteres do limite", -info.left) end
    text, info = Build(true)
    if text == "" then return false, "anúncio vazio" end
    if info.left < 0 then return false, NS.T("o anúncio passou %d caracteres do limite", -info.left) end
    if info.noBook and not bookWarned then
        bookWarned = true
        NS.Print("O anúncio vai sem o link do livro: abra a janela de Encantamento uma vez.")
    end
    if not (NS.Msg and NS.Msg.Post) then return false, "o chat recusou a mensagem" end
    local ok, why = Ask("Msg", "Post", text, dest)
    if not ok then return false, why or "o chat recusou a mensagem" end
    if key ~= "caixa" then Opt().last[key] = NS.Now() end
    return true
end

-- Menu: nao espera o intervalo, so avisa quando foi ha menos de 15 s.
function Ads.Post(where)
    local key, dest = Resolve(where)
    if not key then return false, dest end
    local ago = Since(key)
    local ok, why = Send(key, dest)
    if ok and ago and ago < SOON then NS.Print("Você já anunciou aqui há %d s.", ago) end
    return ok, why
end

-- Proximo canal marcado que ja pode. -> true, canal | false, canal ou nil, motivo
function Ads.Next()
    local any, open, wait
    for _, c in ipairs(Ads.Channels()) do
        if c.ticked then
            any = true
            if c.available then
                open = true
                if c.readyIn <= 0 then
                    local _, dest = Resolve(c.key)
                    local ok, why = Send(c.key, dest)
                    return ok, c.key, why
                end
                wait = min(wait or c.readyIn, c.readyIn)
            end
        end
    end
    if not any then return false, nil, "nenhum canal marcado" end
    if not open then return false, nil, "nenhum canal marcado está disponível aqui" end
    return false, nil, NS.T("espere %d s", wait)
end

-------------------------------------------------------------------------------
-- Macro: um botao na barra que publica o proximo canal
-------------------------------------------------------------------------------
function Ads.Macro()
    if NS.InCombat() then return false, "saia do combate primeiro" end
    if not (GetMacroIndexByName and CreateMacro) then return false, "este cliente não deixa criar macro" end
    local ok, index = pcall(GetMacroIndexByName, MACRO_NAME)
    index = ok and Num(index) or 0
    if index > 0 then
        local got, body = false, nil
        if GetMacroBody then got, body = pcall(GetMacroBody, index) end
        body = got and Str(body) or ""
        for line in (body .. "\n"):gmatch("([^\n]*)\n") do
            if strtrim(line):lower() == MACRO_LINE then return true end
        end
        -- as outras linhas sao do jogador: ficam
        local new = body == "" and MACRO_LINE or (body:gsub("%s+$", "") .. "\n" .. MACRO_LINE)
        if #new > MACRO_MAX then return false, "a macro já está cheia" end
        if not EditMacro or not pcall(EditMacro, index, nil, nil, new) then return false, "não consegui mudar a macro" end
        return true
    end
    local account, char = 0, 0
    if GetNumMacros then
        local fine, a, c = pcall(GetNumMacros)
        if fine then account, char = Num(a) or 0, Num(c) or 0 end
    end
    local perChar = account >= (Num(MAX_ACCOUNT_MACROS) or 120)
    if perChar and char >= (Num(MAX_CHARACTER_MACROS) or 18) then return false, "não há espaço para outra macro" end
    local made, id = pcall(CreateMacro, MACRO_NAME, "INV_Misc_QuestionMark", MACRO_LINE, perChar or nil)
    if not made or not Num(id) then return false, "não consegui criar a macro" end
    return true
end

-------------------------------------------------------------------------------
-- Comando (Enter no chat ou macro = tecla do jogador)
-------------------------------------------------------------------------------
NS.Slash("anuncio", function(arg)
    arg = strtrim(tostring(arg or "")):lower()
    if arg == "" then
        local text, info = Ads.Text()
        if text == "" then
            NS.Print("Anúncio vazio: marque favoritos ou escreva um texto.")
            return
        end
        NS.Print("Anúncio (%d de 255):", info.length)
        NS.Write("  " .. text)
        return
    end
    local ok, why
    if arg == "macro" then
        ok, why = Ads.Macro()
        if ok then
            NS.Print("Macro \"%s\" pronta: arraste para a barra.", MACRO_NAME)
            return
        end
    elseif arg == "proximo" or arg == "próximo" then
        local _
        ok, _, why = Ads.Next()
    else
        ok, why = Ads.Post(arg)
    end
    if not ok then NS.Print("Não anunciei: %s.", NS.T(why or "o chat recusou a mensagem")) end
end, "anuncia: proximo, macro, trade, yell, say, guild, party, raid ou número do canal")

NS.Locale.Add({
    ["Comércio"] = "Trade", ["Gritar"] = "Yell", ["Dizer"] = "Say", ["Geral"] = "General",
    ["Procurando grupo"] = "Looking for group", ["Defesa local"] = "Local defense", ["Mundo"] = "World", ["Serviços"] = "Services",
    ["canal desconhecido"] = "unknown channel", ["canal não disponível"] = "channel not available",
    ["o chat recusou a mensagem"] = "the chat refused the message",
    ["anúncio vazio"] = "empty advertisement",
    ["o anúncio passou %d caracteres do limite"] = "the advertisement is %d characters over the limit",
    ["nenhum canal marcado"] = "no channel ticked",
    ["nenhum canal marcado está disponível aqui"] = "no ticked channel is available here",
    ["espere %d s"] = "wait %d s",
    ["saia do combate primeiro"] = "leave combat first",
    ["este cliente não deixa criar macro"] = "this client does not allow creating macros",
    ["a macro já está cheia"] = "the macro is already full", ["não consegui mudar a macro"] = "could not change the macro",
    ["não há espaço para outra macro"] = "no room for another macro", ["não consegui criar a macro"] = "could not create the macro",
    ["O anúncio vai sem o link do livro: abra a janela de Encantamento uma vez."] = "The advertisement goes without the book link: open the Enchanting window once.",
    ["Você já anunciou aqui há %d s."] = "You advertised here %d s ago.",
    ["Anúncio vazio: marque favoritos ou escreva um texto."] = "Empty advertisement: tick favourites or type a text.",
    ["Anúncio (%d de 255):"] = "Advertisement (%d of 255):",
    ["Macro \"%s\" pronta: arraste para a barra."] = "Macro \"%s\" ready: drag it to your bar.",
    ["Não anunciei: %s."] = "Not advertised: %s.",
    ["anuncia: proximo, macro, trade, yell, say, guild, party, raid ou número do canal"] = "advertises: proximo, macro, trade, yell, say, guild, party, raid or channel number",
})
