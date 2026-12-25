-- Nomes, ignorados, sussurro (People) e cidades (City).
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local W = { map = nil, zone = "Durotar", sub = "", areas = {}, units = {} }
C_Map = {
    GetBestMapForUnit = function() return W.map end,
    GetAreaInfo = function(id) return W.areas[id] end,
}
function GetRealZoneText() return W.zone end
function GetZoneText() return W.zone end
function GetSubZoneText() return W.sub end

EncantadorDB = { people = { ignored = "x", temp = { ["ze torto"] = true, [5] = 7, ["bia sol"] = { name = {}, t = "z" } }, permanent = "sim" }, svc = { town = 7 } }
EncantadorCharDB = { estado = { city = {} } }
local NS = T.load(base, { "Core.lua", "Data/Vocab.lua", "Svc/People.lua", "Svc/City.lua", "Svc/Match.lua" })
local P, City = NS.People, NS.City
local function set(t) local o = {} for k in pairs(t or {}) do o[#o + 1] = tostring(k) end table.sort(o) return table.concat(o, ",") end

-------------------------------------------------------------------------------
-- Nomes
-------------------------------------------------------------------------------
eq(P.Key("Ana Maria-Forever"), "ana maria", "sem reino") eq(P.Key("ana  maria"), "ana maria", "espacos") eq(P.Key(" Ana Maria - Azjol-Nerub "), "ana maria", "reino com hifen")
eq(P.Key("ÁLVARO Çelik"), "álvaro çelik", "acentos") eq(P.Key("|cffff0000Ana Maria|r"), "ana maria", "cor") eq(P.Key("Ana\194\160Maria"), "ana maria", "espaco duro")
for _, v in ipairs({ "", "   ", "-Reino", T.SECRET, 5, {} }) do eq(P.Key(v), nil, "nome invalido") end eq(P.Key(nil), nil, "nil")
eq(P.Display("ana maria-Forever"), "Ana Maria", "mostrar") eq(P.Display("ÉLIA àlba"), "Élia Àlba", "acentos") eq(P.Display(nil), "?", "nil")
eq(P.First("ana maria"), "Ana", "primeiro") eq(P.First(nil), "?", "nil")
eq(P.Same("Ana", "Ana Maria"), true, "so o primeiro nome") eq(P.Same("Ana Maria-X", "ana"), true, "ao contrario") eq(P.Same("Ana Lu", "Ana Maria"), false, "sobrenomes diferentes")
eq(P.Same("Maria", "Ana Maria"), false, "sobrenome sozinho") eq(P.Same("An", "Ana Maria"), false, "pedaco") eq(P.Same(nil, nil), false, "nil") eq(P.Same(T.SECRET, "a"), false, "secreto")
eq(P.Me(), "azr teste", "eu, sem GetUnitName")
function GetUnitName(unit, realm) return W.units[unit] end
W.units = { player = "Azr Teste", target = "Ana Maria - Outro Reino", secret = T.SECRET, npc = "Unknown" }
UNKNOWNOBJECT = "Unknown"
eq(P.UnitFull("target"), "Ana Maria-Outro Reino", "separador do reino") eq(P.UnitFull("secret"), nil, "secreto") eq(P.UnitFull("npc"), nil, "ainda carregando")
eq(P.UnitFull(nil), nil, "nil") eq(P.UnitFull("party1"), nil, "ninguem") eq(P.Me(), "azr teste", "eu")
GetUnitName = function() error("x") end eq(P.UnitFull("target"), nil, "erro do jogo") GetUnitName = nil

-------------------------------------------------------------------------------
-- Ignorados
-------------------------------------------------------------------------------
eq(select(2, P.Ignored("Ze Torto")), "temporario", "entrada torta ainda vale") eq(#P.IgnoredList(), 2, "chave torta fora da lista")
eq(P.IgnoredList()[1].name, "Bia Sol", "nome refeito pela chave")
P.ClearTemp() eq(#P.IgnoredList(), 0, "limpa")
eq(P.Ignore("Ana Maria-Forever"), true, "ignora") eq(select(2, P.Ignored("ana maria")), "temporario", "temporario por padrao") eq(P.Ignored("Ana"), false, "so o nome inteiro")
eq(P.Ignored(nil), false, "nil") eq(P.Ignored(T.SECRET), false, "secreto") eq((P.Ignore(nil)), false, "ninguem") eq((P.Ignore("AZR teste")), false, "eu nao") eq((P.Ignore("Azr")), false, "nem pelo primeiro nome")
T.fire("PLAYER_ENTERING_WORLD", false, true) eq(P.Ignored("Ana Maria"), true, "fica no /reload")
T.fire("PLAYER_ENTERING_WORLD", false, false) eq(P.Ignored("Ana Maria"), true, "fica ao trocar de zona")
NS.DB().people.permanent = true P.Ignore("Bob Silva") eq(select(2, P.Ignored("bob silva")), "lista", "opcao permanente")
P.Ignore("Cid Leal", false) eq(select(2, P.Ignored("cid leal")), "temporario", "pedido explicito vence a opcao") P.Ignore("Bob Silva", false) eq(select(2, P.Ignored("bob silva")), "lista", "permanente nao vira temporario")
T.fire("PLAYER_ENTERING_WORLD", true, false) eq(P.Ignored("Ana Maria"), false, "some no login") eq(P.Ignored("Bob Silva"), true, "permanente fica")
eq(P.Unignore("BOB silva"), true, "tira") eq(P.Ignored("Bob Silva"), false, "tirado") eq(P.Unignore("Bob Silva"), false, "ja nao estava") eq(P.Unignore(nil), false, "nil")
eq(P.SetIgnoredText("Ana Maria, bob  silva;ANA maria\n , Azr Teste,Élia-Reino"), 3, "caixa de texto") eq(P.IgnoredText(), "Ana Maria, Bob Silva, Élia", "de volta em texto")
do
    local t = NS.DB().people.ignored["ana maria"].t T.advance(5)
    P.SetIgnoredText(P.IgnoredText() .. ", " .. string.rep("á", 60)) eq(NS.DB().people.ignored["ana maria"].t, t, "mantem a data")
    for _, r in ipairs(P.IgnoredList()) do ok(#r.name <= 48, "nome cortado em 48") end
    -- caixa vazia ou em branco esvazia a lista permanente; o que nao e texto nao mexe nela
    for _, blank in ipairs({ "", "   ", "\n \r\n", " , ; " }) do
        P.SetIgnoredText("Ana Maria, Bob Silva") P.Ignore("Cid Leal", false)
        for _, bad in ipairs({ T.SECRET, 5, {}, false }) do eq(P.SetIgnoredText(bad), 2, "diz quantos continuam") end eq(P.SetIgnoredText(nil), 2, "nil tambem")
        eq(P.IgnoredText(), "Ana Maria, Bob Silva", "nil, secreto ou outro tipo: lista intacta")
        eq(P.SetIgnoredText(blank), 0, "esvazia") eq(P.IgnoredText(), "", "caixa vazia") eq(next(NS.DB().people.ignored), nil, "nada salvo")
        eq(P.Ignored("Ana Maria"), false, "ninguem continua ignorado") eq(select(2, P.Ignored("Cid Leal")), "temporario", "o de hoje sai em Perdoar os de hoje")
    end
    P.ClearTemp() eq(#P.IgnoredList(), 0, "vazia")
end
-- pedido sem trabalho some; ativo fica
do
    local orders, removed = { ["ana maria"] = { state = "pedido", items = { [5] = { want = 1, done = 0 } } }, ["bob silva"] = { state = "ativo" }, ["cid leal"] = { state = "pedido", got = { [1] = 2 } } }, {}
    NS.Orders = { Get = function(k) return orders[k] end, Remove = function(k) removed[#removed + 1] = k end }
    P.Ignore("Ana Maria") P.Ignore("Bob Silva") P.Ignore("Cid Leal") P.Ignore("Duda Reis")
    eq(table.concat(removed, ","), "ana maria", "so o pedido sem trabalho") NS.Orders = nil P.ClearTemp()
end
-- Global Ignore List
eq(P.GlobalInfo().installed, false, "nao instalada")
GlobalIgnoreDB = { ignoreList = { "Troll Chato-Forever", "Npc Fulano", "Reino X", 7, "eva luz" }, typeList = { "player", "npc", "server" } }
eq(P.GlobalInfo().installed, false, "le de novo so depois de 60 s") T.advance(61)
do local g = P.GlobalInfo() eq(g.installed, true, "instalada") eq(g.count, 2, "so jogadores") eq(table.concat(g.names, ","), "Eva Luz,Troll Chato", "nomes") end
eq(P.Ignored("Troll Chato"), false, "opcao desligada") NS.DB().people.useGlobal = true eq(select(2, P.Ignored("troll chato")), "global", "opcao ligada")
GlobalIgnoreDB = { ignoreList = 5 } T.advance(61) eq(P.GlobalInfo().count, 0, "lista torta") GlobalIgnoreDB = nil

-- sussurro
do
    local log = {}
    ChatFrame_OpenChat = function(t) log[#log + 1] = "abre " .. t end eq(P.Whisper("Ana Maria"), true, "abre") eq(log[1], "abre /w Ana Maria ", "so com /w")
    ChatFrame_SendTell = function(n) log[#log + 1] = "tell " .. n end P.Whisper("Ana Maria") eq(log[2], "tell Ana Maria", "funcao antiga")
    ChatFrameUtil = { SendTell = function(n) log[#log + 1] = "util " .. n end } P.Whisper(" Ana Maria-X ") eq(log[3], "util Ana Maria-X", "funcao nova, com reino")
    ChatFrameUtil.SendTell = function() error("x") end P.Whisper("Ana") eq(log[4], "tell Ana", "erro: tenta a proxima")
    eq(P.Whisper(""), false, "vazio") eq(P.Whisper(T.SECRET), false, "secreto")
    ChatFrameUtil, ChatFrame_SendTell, ChatFrame_OpenChat = nil, nil, nil eq(P.Whisper("Ana"), false, "sem nada")
end
T.noErrors("pessoas")

-------------------------------------------------------------------------------
-- Cidades
-------------------------------------------------------------------------------
local svc = NS.DB().svc
eq(svc.town, "off", "opcao torta volta ao padrao") eq(City.Last(), nil, "cidade torta")
eq(set(City.InText("lf enchanter if you can")), "", "if comum") eq(set(City.InText("ench in if")), "if", "in if") eq(set(City.InText("in if you can")), "", "in if you")
eq(set(City.InText("LF ench at IF!")), "if", "at if") eq(set(City.InText("darn it")), "", "darn comum") eq(set(City.InText("ench in darn")), "darn", "in darn")
eq(set(City.InText("org or uc, thunder bluff")), "org,tb,uc", "varias") eq(set(City.InText("organize tbc")), "", "pedaco de palavra") eq(set(City.InText("in Orgrimmar")), "org", "nome")
eq(set(City.InText(nil)), "", "nil") eq(set(City.InText(T.SECRET)), "", "secreto")
eq(City.Name("org"), "Orgrimmar", "sem o jogo: ingles") W.areas[1637] = "Orgrimmarr" eq(City.Name("org"), "Orgrimmarr", "nome do cliente") eq(City.Name("x"), "", "desconhecida")
eq(City.Here(), nil, "fora de capital") W.map = 1454 eq(City.Here(), "org", "pelo mapa") W.map = nil W.zone = "Orgrimmarr" eq(City.Here(), "org", "pelo nome")
W.zone = T.SECRET eq(City.Here(), nil, "zona secreta") W.map = T.SECRET eq(City.Here(), nil, "mapa secreto") W.map = nil W.zone = "Undercity"
-- automatica guarda a ultima capital
eq(City.Mine(), nil, "desligada") svc.town = "auto" eq(City.Mine(), "uc", "onde estou")
T.fire("ZONE_CHANGED_NEW_AREA") eq(City.Last(), nil, "espera 1 s") T.advance(1.2) eq(City.Last(), "uc", "guardou")
W.zone = "Tirisfal Glades" T.fire("ZONE_CHANGED") T.advance(1.2) eq(City.Here(), nil, "saiu") eq(City.Mine(), "uc", "continua sendo a minha")
svc.town = "tb" eq(City.Mine(), "tb", "fixa") svc.town = "nada" eq(City.Mine(), nil, "chave invalida")
-- em outra cidade?
svc.town = "org"
eq(City.Elsewhere({ towns = { uc = true } }), "uc", "cita outra") eq(City.Elsewhere({ towns = { uc = true, org = true } }), nil, "cita a minha tambem") eq(City.Elsewhere({ towns = {} }), nil, "nao cita")
eq(City.Elsewhere({ towns = {}, zone = "Undercity" }), "uc", "zona do /who") eq(City.Elsewhere({ zone = "Durotar" }), nil, "zona que nao e capital") eq(City.Elsewhere({ zone = "Orgrimmarr" }), nil, "na minha")
eq(City.Elsewhere({ text = "lf ench in uc" }), "uc", "pedido salvo so com texto") eq(City.Elsewhere({ town = "tb" }), "tb", "pedido com cidade")
eq(City.Elsewhere({ towns = { sw = true } }), nil, "sw na Horda nao e Stormwind") eq(City.Elsewhere(nil), nil, "nil") eq(City.Elsewhere({ zone = T.SECRET, towns = 5, text = T.SECRET }), nil, "torto")
svc.town = "off" eq(City.Elsewhere({ towns = { uc = true } }), nil, "sem cidade escolhida e fora de capital") W.zone = "Orgrimmarr" eq(City.Elsewhere({ towns = { uc = true } }), "uc", "sem escolha: onde estou")
UnitFactionGroup = nil eq(City.Elsewhere({ towns = { sw = true } }), "sw", "faccao desconhecida aceita")
UnitFactionGroup = function() return "Alliance" end eq(City.SameFaction("sw"), true, "minha faccao") eq(City.SameFaction("org"), false, "outra") eq(City.SameFaction("x"), false, "nada")

-- filtro do jogador que esconde a propria cidade: avisa uma vez
NS.DB().words.filter = { "uc", "orgr", "[", 5 }
local function warnings() local n = 0 for _, l in ipairs(T.printed) do if l:find("esconde pedidos", 1, true) then n = n + 1 end end return n end
T.fire("ZONE_CHANGED") T.advance(1.2) eq(warnings(), 1, "avisou") ok(T.printed[#T.printed]:find("orgr", 1, true), "diz a palavra")
W.zone = "Durotar" T.fire("ZONE_CHANGED") T.advance(1.2) W.zone = "Orgrimmarr" T.fire("ZONE_CHANGED") T.advance(1.2) eq(warnings(), 1, "so uma vez")

-- lugar e alfinete
W.sub = "Valley of Strength" eq(City.Location(), "Valley of Strength, Orgrimmarr", "bairro e cidade") W.sub = "Orgrimmarr" eq(City.Location(), "Orgrimmarr", "igual nao repete")
W.sub = T.SECRET eq(City.Location(), "Orgrimmarr", "secreto") W.sub = "" eq(City.Pin(), "Orgrimmarr", "sem API: texto")
local way = { now = "antigo", can = true, set = 0 }
W.map = 1454
C_Map.CanSetUserWaypointOnMap = function() return way.can end C_Map.GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end
C_Map.GetUserWaypoint = function() return way.now end C_Map.SetUserWaypoint = function(p) if way.fail then error("x") end way.now = p way.set = way.set + 1 end
C_Map.ClearUserWaypoint = function() way.now = nil end C_Map.GetUserWaypointHyperlink = function() return way.link end
UiMapPoint = { CreateFromVector2D = function(m, v) return { m = m, v = v } end }
way.link = "|Hworldmap:1|h[pin]|h"
eq(City.Pin(), way.link, "link do alfinete") ok(type(way.now) == "table", "meu alfinete posto") eq(City.Pin(), way.link, "de novo no mesmo segundo")
T.advance(1.1) eq(way.now, "antigo", "devolve o do jogador, nao o meu")
way.now = nil City.Pin() T.advance(1.1) eq(way.now, nil, "nao tinha: limpa")
way.link = nil eq(City.Pin(), "Orgrimmarr", "sem link: texto") T.advance(1.1) way.can = false eq(City.Pin(), "Orgrimmarr", "mapa nao deixa") way.can = true
way.fail = true eq(City.Pin(), "Orgrimmarr", "erro do jogo: texto") way.fail = false W.map = nil eq(City.Pin(), "Orgrimmarr", "sem mapa")

-- sou eu, mesmo quando um dos lados so tem o primeiro nome
function GetUnitName(unit) return W.units[unit] end
W.units = { player = "Azr Teste" }
ok(P.IsMe("azr teste-Forever") and P.IsMe("Azr"), "nome inteiro ou so o primeiro") ok(not P.IsMe("Azr Silva") and not P.IsMe("Ana") and not P.IsMe(nil) and not P.IsMe(T.SECRET), "outros nao")
W.units = { player = "Azr", NPC = "Ana" } ok(P.IsMe("Azr Teste"), "o jogo so da o meu primeiro nome")
-- nome inteiro aprendido pelo chat, por GUID
local guids = { player = "G-ME", NPC = "G-ANA" } UnitGUID = function(u) return guids[u] end
eq(P.UnitFull("NPC"), "Ana", "ainda nao sei") P.Learn("G-ANA", "Ana Maria-Forever") eq(P.UnitFull("NPC"), "Ana Maria-Forever", "aprendido no chat")
guids.NPC = "G-OUTRA" eq(P.UnitFull("NPC"), "Ana", "outra Ana nao vira ela") guids.NPC = T.SECRET eq(P.UnitFull("NPC"), "Ana", "GUID secreto")
P.Learn("G-ME", "Azr Teste") eq(P.Me(), "azr", "a chave salva nao muda no meio da sessao") ok(P.IsMe("Azr Teste") and P.IsMe("Azr") and not P.IsMe("Azr Silva"), "com o nome aprendido separa outro Azr")
P.Learn(nil, "A B") P.Learn("G-X", "Solo") P.Learn(T.SECRET, T.SECRET) for i = 1, 3100 do P.Learn("G" .. i, "Nome Numero") end
T.done("people e city")
