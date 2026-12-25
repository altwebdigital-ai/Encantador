-- Anuncios: lista pelos favoritos, corte, texto escrito, canais, espera, macro.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local channels = { { 1, "General - Orgrimmar" }, { 2, "Trade - City" }, { 3, "LocalDefense - Orgrimmar" }, { 4, "LookingForGroup" },
    { 5, "WorldDefense" }, { 6, "World" }, { 7, "Services - City" } }
local zones = {}
function GetChannelList() local out = {} for _, c in ipairs(channels) do out[#out + 1] = c[1] out[#out + 1] = c[2] out[#out + 1] = c[3] or false end return unpack(out) end
function GetChannelName(n) for _, c in ipairs(channels) do if c[1] == n then return n, c[2], 0 end end return 0 end
C_ChatInfo.GetChannelInfoFromIdentifier = function(id) return zones[id] and { zoneChannelID = zones[id] } or nil end
local guild = false
function IsInGuild() return guild end
function IsInGroup() return false end
function IsInRaid() return false end

local macros, slots = {}, { 0, 0 }
function GetMacroIndexByName(n) for i, m in ipairs(macros) do if m.name == n then return i end end return 0 end
function GetMacroBody(i) return macros[i].body end
function GetNumMacros() return slots[1], slots[2] end
function CreateMacro(name, _, body, char) macros[#macros + 1] = { name = name, body = body, char = char } return #macros end
function EditMacro(i, _, _, body) macros[i].body = body end
MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS = 120, 18

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Svc/Msg.lua", "Svc/Ads.lua" })
local A, M = NS.Ads, NS.Msg
local function o() return NS.Char().ads end

local R, favs, off, pins = {}, {}, {}, 0
local BOOK = "|cffffd000|Htrade:Player-1-0001:7411:333|h[Enchanting]|h|r"
local book
NS.Prof = {
    Favs = function() return favs end, Get = function(id) return R[id] end,
    Available = function(id) if off[id] then return false, "desligada" end return R[id] ~= nil end,
    Short = function(id) return R[id] and R[id].short end, Book = function(n) return n == 1 and book or nil end,
    Link = function(id) return "x" .. id end,
}
NS.City = { Pin = function() pins = pins + 1 return "|cffffff00|Hworldmap:1454:5000:5000|h[Map Pin]|h|r" end, Location = function() return "Orgrimmar" end }
local function recipe(id, slot, short) R[id] = { id = id, slot = slot, short = short, name = short } favs[#favs + 1] = id end
local function last() return T.sent[#T.sent] or {} end
local function said(part) for _, l in ipairs(T.printed) do if l:find(part, 1, true) then return true end end return false end

-- texto pelos favoritos ------------------------------------------------------
local text, info = A.Text()
eq(info.generated, false, "sem favorito: texto escrito") eq(text, "LFW Enchanter! Your mats, tips welcome. Whisper me the enchant you need.", "sem livro sai sem ele") eq(info.noBook, true, "e avisa")
recipe(1, "weapon", "Crusader") recipe(2, "boots", "+5 Agi") recipe(3, "chest", "+4 Stats") recipe(4, "chest", "+100 HP")
recipe(5, "bracer", "+5 Str") recipe(6, "bracer", "+7 Sta") recipe(7, "bracer", "+5 Agi") recipe(8, "weapon", "+30 Spell Power") recipe(9, "bracer", "+5 Str") recipe(10, "cloak", "+3 Res") off[10] = true
text, info = A.Text()
eq(text, "Chest: +100 HP, +4 Stats || Bracer: +7 Sta, +5 Str/Agi || Boots: +5 Agi || Weapon: Crusader, +30 Spell Power - whisper me!", "lugares em ordem, juntos, maior primeiro, sem repetido, so disponivel")
eq(info.generated, true, "montado") eq(info.cut, false, "inteiro") eq(info.length, #text, "tamanho") eq(info.left, 255 - #text, "resto")
NS.DB().ui.lang = "en" eq((A.Text()), text, "o idioma da tela nao muda o anuncio") NS.DB().ui.lang = "pt"
o().lfw = true eq(A.Text():sub(1, 10), "LFW Chest:", "LFW") book = BOOK eq(A.Text():sub(1, #BOOK + 5), "LFW " .. BOOK .. " ", "livro depois do LFW")
M.Set("adTail", "see {book} now") text = A.Text() eq(text:sub(1, 10), "LFW Chest:", "livro no fim: nao repete") ok(text:find("see " .. BOOK .. " now", 1, true), "no lugar") M.Reset() o().lfw = false
M.Set("adTail", "") eq(A.Text():sub(-15), "+30 Spell Power", "sem fim, sem traco") M.Set("adTail", "go {foo} {star}") eq(A.Text():sub(-9), "go {star}", "etiqueta desconhecida nao vai") M.Reset()
-- corte
for i = 20, 60 do recipe(i, ({ "gloves", "shield", "2h", "neck" })[i % 4 + 1], "+" .. i .. " Long Words Here") end
text, info = A.Text()
ok(#text <= 255, "cabe") eq(info.cut, true, "cortado") ok(info.dropped > 20, "quantos ficaram fora") ok(text:find(" and more %- whisper me!$"), "com adMore") ok(info.length > 215, "aproveita o espaco")
M.Set("adMore", "") ok(A.Text():find("[^ ] %- whisper me!$"), "sem adMore") M.Reset()
M.Set("adTail", ("x"):rep(300)) text, info = A.Text() ok(info.left < 0, "fim gigante passa") eq((A.Post("say")), false, "e nao publica") M.Reset()

-- texto escrito --------------------------------------------------------------
o().fromFav = false favs = { 3, 1 }
A.SetText("Best enchants: {lista}. {book}") text, info = A.Text()
eq(text, "Best enchants: Chest: +4 Stats || Weapon: Crusader. " .. BOOK, "lista dentro do texto") eq(info.generated, false, "escrito")
favs = { 3 } eq(A.Text(), "Best enchants: Chest: +4 Stats. " .. BOOK, "acompanha os favoritos")
o().auto = false eq(A.Text(), "Best enchants: Chest: +4 Stats. " .. BOOK, "congela") favs = { 1 } ok(A.Text():find("Stats", 1, true), "favorito novo nao muda") A.SetText("X {lista}") eq((A.Text()), "X Weapon: Crusader", "salvar o texto refaz a lista") o().auto = true
A.SetText("a | b") eq((A.Text()), "a || b", "barra dobrada conta no tamanho") eq(select(2, A.Text()).length, 6, "6 bytes")
A.SetText("at {pin}") local before = pins text, info = A.Text() eq(pins, before, "ler nao mexe no mapa") eq(info.length, 2 + 105, "pin estimado")
A.SetText(("a"):rep(260)) eq(select(2, A.Text()).left, -5, "5 a mais") local sent, why = A.Post("say") eq(sent, false, "recusa") ok(why:find("5", 1, true), "diz quantos") eq(#T.sent, 0, "nada mandado")
A.SetText("") sent, why = A.Post("say") eq(why, "anúncio vazio", "vazio") A.SetText(nil) eq(M.Get("adText"):sub(1, 13), "LFW Enchanter", "volta ao padrao") A.SetText(T.SECRET) ok((A.Text()) ~= "", "secreto")

-- publicar --------------------------------------------------------------------
A.SetText("hello") T.sent = {}
ok(A.Post("trade"), "comercio") eq(last().target, 2, "canal 2") eq(last().kind, "CHANNEL", "tipo") T.advance(5) ok(A.Post("trade"), "menu nao espera") ok(said("há 5 s"), "mas avisa")
T.advance(1) ok(A.Post("yell"), "grita") eq(last().kind, "YELL", "tipo") T.advance(1) ok(A.Post("6"), "numero em texto") eq(last().target, 6, "canal 6") ok(o().last.world, "o numero conta na espera do canal")
T.advance(1) ok(A.Post(5), "WorldDefense so pelo numero") ok(o().last.worlddefense, "chave propria") eq(select(2, A.Post("banana")), "canal desconhecido", "errado") eq(select(2, A.Post(99)), "canal não disponível", "nao existe") eq((A.Post(nil)), false, "nil") eq((A.Post(T.SECRET)), false, "secreto")
eq((A.Post("guild")), false, "sem guilda") guild = true T.advance(1) ok(A.Post("guild"), "guilda") guild = false
ok(A.Post("yell") == true, "depois") eq(select(2, A.Post("say")), "um envio por clique", "um canal por clique")
book = nil T.printed = {} A.SetText("x {book}") T.advance(4) ok(A.Post("say"), "sem livro publica") ok(said("sem o link"), "avisa") book = BOOK
A.SetText("at {pin}") before = pins T.advance(4) ok(A.Post("say"), "com pin") eq(pins, before + 1, "um ponto") ok(last().text:find("worldmap", 1, true), "link do mapa")

-- proximo ---------------------------------------------------------------------
A.SetText("hello") o().last = {} o().channels = {}
local list = A.Channels() eq(#list, 8, "oito canais") eq(list[1].ticked, true, "comercio marcado de fabrica") eq(list[2].ticked, false, "os outros nao")
T.advance(400) local where ok(A.Next(), "proximo") sent, where, why = A.Next() eq(sent, false, "ja foi") ok(why:find("90", 1, true), "diz quanto falta")
for _, c in ipairs(list) do o().channels[c.key] = true end o().last = {} T.sent = {}
local order = {}
for _ = 1, 8 do T.advance(4) sent, where = A.Next() ok(sent, "publicou " .. tostring(where)) order[#order + 1] = where end
eq(table.concat(order, " "), "trade yell say general lfg defense world services", "ordem") eq(T.sent[7].target, 6, "World e nao WorldDefense") eq(T.sent[8].target, 7, "Services")
eq((A.Next()), false, "todos esperando") T.advance(63) sent, where = A.Next() eq(where, "trade", "o primeiro volta")
eq(A.Channels()[1].readyIn, 90, "segundos que faltam") o().cooldown = 1 eq(A.Channels()[1].readyIn, 10, "minimo 10 s") o().cooldown = 90
o().last.trade = NS.Now() + 9999 eq(A.Channels()[1].readyIn, 0, "relogio no futuro nao prende")
o().channels = { trade = false } eq(select(3, A.Next()), "nenhum canal marcado", "nenhum") channels = {} o().channels = { trade = true } eq(select(3, A.Next()), "nenhum canal marcado está disponível aqui", "fora da cidade") eq(A.Channels()[1].available, false, "indisponivel")
-- outro idioma: pelo numero da zona
channels = { { 1, "Allgemein" }, { 3, "Handel - Stadt" }, { 4, "Traders of Azeroth" } } zones["Handel - Stadt"] = 2 o().last = {} T.advance(4) ok(A.Next(), "canal alemao") eq(last().target, 3, "pela zona") zones = {} eq(A.Channels()[1].available, false, "Traders nao e Trade")
channels = { { 2, "Trade - City", true } } eq(A.Channels()[1].available, false, "canal desligado") channels = { { 2, "Trade - City" } }

-- macro -------------------------------------------------------------------------
T.combat = true eq(select(2, A.Macro()), "saia do combate primeiro", "combate") T.combat = false
ok(A.Macro(), "cria") eq(macros[1].body, "/enc anuncio proximo", "linha") eq(macros[1].char, nil, "da conta") ok(A.Macro(), "de novo") eq(#macros, 1, "nao repete")
macros[1].body = "/dance\n/say oi" ok(A.Macro(), "completa") eq(macros[1].body, "/dance\n/say oi\n/enc anuncio proximo", "linhas do jogador ficam") macros[1].body = ("x"):rep(250) eq((A.Macro()), false, "cheia")
macros = {} slots = { 120, 3 } ok(A.Macro(), "sem lugar na conta") eq(macros[1].char, true, "vai no personagem") macros = {} slots = { 120, 18 } eq(select(2, A.Macro()), "não há espaço para outra macro", "sem lugar")
CreateMacro = nil eq((A.Macro()), false, "cliente sem macro")

-- comando
o().last = {} T.sent = {} T.printed = {} T.advance(4) NS.RunSlash("anuncio proximo") eq(#T.sent, 1, "pela macro") NS.RunSlash("anuncio") ok(said("de 255"), "mostra o texto") NS.RunSlash("anuncio banana") ok(said("Não anunciei"), "explica")
local n = #T.sent T.advance(600) eq(#T.sent, n, "nada se publica sozinho")

-- banco estragado -----------------------------------------------------------------
EncantadorCharDB.ads = { channels = 5, last = "x", cooldown = {}, fromFav = "sim", list = 9 } NS.charTable = nil
ok(#A.Channels() == 8, "canais voltam") favs = { 3, 1 } ok((A.Text()):find("Chest", 1, true), "texto volta") o().last.trade = "ontem" o().channels.trade = "sim" eq(A.Channels()[1].readyIn, 0, "hora estragada") eq(A.Channels()[1].ticked, false, "marca estragada")
NS.Prof, NS.City = nil, nil ok((A.Text()) ~= "", "sem Prof usa o texto escrito") NS.Msg = nil eq((A.Text()), "", "sem Msg nao quebra") eq((A.Post("say")), false, "nem publica")
T.done("ads")
