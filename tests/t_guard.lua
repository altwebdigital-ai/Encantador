-- DE/Guard.lua: cada linha da tabela de decisao, a ordem, a liberacao e as listas.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- APIs que o mock nao tem
-------------------------------------------------------------------------------
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
C_Item.GetItemGUID = function(loc) return T.bags[loc.bag][loc.slot].guid end
local worn, usable, inSet, tips, tipCalls = {}, true, {}, {}, 0
function GetInventoryItemLink(_, slot) return worn[slot] end
C_Item.IsUsableItem = function(link) if link == T.items[900].link then return true end return usable end
local function SetInfo(bag, slot) return inSet[bag .. ":" .. slot] or false, "Tanque" end
C_Container.GetContainerItemEquipmentSetInfo = SetInfo
ITEM_DISENCHANT_NOT_DISENCHANTABLE = "Cannot be disenchanted"
C_TooltipInfo = { GetBagItem = function(bag, slot)
    tipCalls = tipCalls + 1
    local t = tips[bag .. ":" .. slot]
    if t == "erro" then error("tooltip") end
    return t
end }
local spells = { [13262] = true }
function IsPlayerSpell(id) return spells[id] == true end
local skill = 300
function GetProfessions() return 1 end
function GetProfessionInfo() return "Enchanting", 1, skill, 300, 0, 0, 333 end
local market = {}
MercadorNS = { Market = { Info = function(id) return market[id] and { reference = market[id], stamp = GetServerTime() } end } }

-- banco estragado de proposito
EncantadorDB = { guard = { q2 = "x", margin = {}, never = 7, keep = "a", cant = false, confirmValue = "muito" } }
EncantadorCharDB = { filaChar = { skip = 3 } }
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua" })
local Guard, P = NS.Guard, NS.Prices
local g = NS.DB().guard
eq(g.q2, true, "torto volta ao padrao") eq(g.margin, 20, "margem padrao") eq(type(g.never), "table", "never") eq(g.confirmValue, 50000, "valor")
eq(type(NS.Char().filaChar.skip), "table", "skip")

local DEFAULT = NS.Copy(g)
local function reset()
    for k, v in pairs(DEFAULT) do g[k] = NS.Copy(v) end
    wipe(NS.Char().filaChar.skip)
    worn, usable, inSet, tips, market, skill = {}, true, {}, {}, {}, 300
    for slot = 1, 18 do worn[slot] = T.items[900].link end
    NS.DE.ClearCache()
    T.advance(6)            -- memoria de precos (5 s)
end

-- peca vestida muito boa: por padrao nada e melhoria
T.item(900, { name = "Best", quality = 4, classID = 4, ilvl = 99, equipLoc = "INVTYPE_CHEST" })
T.item(901, { name = "Weak", quality = 2, classID = 4, ilvl = 30, equipLoc = "INVTYPE_FINGER" })
-- precos dos materiais: verde de armadura 60 vale 12017 liquido
P.SetManual(16204, 2400) P.SetManual(16203, 30000) P.SetManual(14344, 19000)
P.SetManual(20725, 200000) P.SetManual(14343, 5000)

local nextID, nextSlot = 1000, 0
-- cria um item, poe na bolsa 0 e devolve entrada e info
local function piece(def, opt)
    nextID, nextSlot = nextID + 1, nextSlot % 16 + 1
    def = def or {}
    def.quality, def.classID, def.ilvl = def.quality or 2, def.classID or 4, def.ilvl or 60
    def.equipLoc, def.subclassID, def.bind = def.equipLoc or "INVTYPE_CHEST", def.subclassID or 1, def.bind or 2
    local link = T.item(nextID, def)
    opt = opt or {}
    if opt.bound == nil then opt.bound = true end
    if opt.enchant then
        link = "|cff1eff00|Hitem:" .. nextID .. ":" .. opt.enchant .. ":::::::60:::::|h[E]|h|r"
        opt.link = link
    end
    T.put(0, nextSlot, nextID, opt)
    T.bags[0][nextSlot].guid = opt.guid or ("G" .. nextID)
    local entry = NS.Bags.Slot(0, nextSlot)
    return entry, NS.ItemInfo(entry.link)
end
local function check(entry, info, cost)
    local v, r, x = Guard.Check(entry, info, cost)
    return v .. " " .. tostring(r), x
end
local function is(def, opt, cost, want, name)
    local e, i = piece(def, opt)
    local got, extra = check(e, i, cost)
    eq(got, want, name)
    return extra, e, i
end
reset()

-------------------------------------------------------------------------------
-- A tabela, linha por linha
-------------------------------------------------------------------------------
is(nil, nil, nil, "ok nil", "19: verde vinculado comum")
-- 1
local e, i = piece()
eq(check(e, nil), "fora carregando", "1: sem dados") eq(check(nil, i), "fora carregando", "1: sem entrada")
eq(select(2, check(e, nil)), e.link, "1: diz o link que falta")
e.link = nil eq(check(e, i), "fora carregando", "1: sem link") e.link = T.SECRET eq(check(e, i), "fora carregando", "1: link secreto")
-- 2
is({ quality = 1 }, nil, nil, "nunca qualidade_baixa", "2: branco") is({ quality = 5 }, nil, 100, "nunca qualidade_alta", "2: lendario, mesmo comprado")
is({ classID = 7 }, nil, nil, "nunca tipo", "2: material") is({ equipLoc = "INVTYPE_TABARD" }, nil, nil, "nunca nao_equipa", "2: tabardo")
is({ classID = 2, subclassID = 20, equipLoc = "INVTYPE_2HWEAPON" }, nil, nil, "nunca ferramenta", "2: vara de pesca")
-- dados de outro item nunca passam
e, i = piece() local _, other = piece()
eq(check(e, other), "fora erro", "info de outro item")
-- 3
e, i = piece()
tips["0:" .. e.slot] = { lines = { { leftText = T.SECRET }, T.SECRET, { leftText = "Robe" }, { leftText = "|cffff0000Cannot be disenchanted|r" } } }
eq(check(e, i, 50), "nunca jogo_recusa", "3: o tooltip diz, mesmo comprado")
local calls = tipCalls check(e, i) eq(tipCalls, calls, "3: guardado por item")
e, i = piece() tips["0:" .. e.slot] = "erro" eq(check(e, i), "ok nil", "3: tooltip com erro nao derruba")
e, i = piece() tips["0:" .. e.slot] = { lines = {} } eq(check(e, i), "ok nil", "3: tooltip vazio")
tips["0:" .. e.slot] = { lines = { { leftText = "Cannot be disenchanted" } } } eq(check(e, i), "nunca jogo_recusa", "3: vazio nao fica guardado")
local keepPhrase, keepTip = ITEM_DISENCHANT_NOT_DISENCHANTABLE, C_TooltipInfo
e, i = piece() tips["0:" .. e.slot] = { lines = { { leftText = "x" } } }
ITEM_DISENCHANT_NOT_DISENCHANTABLE = "" eq(check(e, i), "ok nil", "3: frase vazia nao casa com tudo")
ITEM_DISENCHANT_NOT_DISENCHANTABLE = nil eq(check(e, i), "ok nil", "3: sem a frase") ITEM_DISENCHANT_NOT_DISENCHANTABLE = keepPhrase
C_TooltipInfo = nil is(nil, nil, nil, "ok nil", "3: sem a API") C_TooltipInfo = keepTip
-- cant
e, i = piece() eq(Guard.Cant(i.id, true), true, "Cant") eq(check(e, i), "nunca jogo_recusa", "2: o jogo ja recusou") eq(check(e, i, 10), "nunca jogo_recusa", "comprado tambem")
Guard.Cant(i.id, false) eq(check(e, i), "ok nil", "Cant desfeito")
-- 4
Guard.Never(i.id, true) eq(check(e, i, 10), "nunca lista_nunca", "4: nunca, mesmo comprado") eq(Guard.IsNever(i.id), true, "IsNever")
eq(Guard.IsNever(tostring(i.id)), true, "id em texto") Guard.Never(i.id, false) eq(Guard.IsNever(i.id), false, "tirado")
g.never[i.id] = false eq(check(e, i), "ok nil", "false salvo = fora da lista") g.never[i.id] = 1 eq(check(e, i), "nunca lista_nunca", "registro torto ainda protege") g.never[i.id] = nil
eq(Guard.Never("x"), false, "id ruim") eq(Guard.Never(T.SECRET), false, "id secreto") eq(Guard.IsNever(nil), false, "nil")
-- 5
eq(Guard.Keep(e.guid, true), true, "Keep") eq(check(e, i, 10), "nunca peca_guardada", "5: guardada, mesmo comprada") eq(g.keep[e.guid].link, e.link, "guarda o link")
local twin = NS.Copy(e) twin.guid = "G-outra" eq(check(twin, i), "ok nil", "5: so aquela peca")
Guard.Keep(e.guid, false) eq(Guard.IsKept(e.guid), false, "solta") eq(Guard.Keep(nil), false, "sem guid") eq(Guard.Keep(T.SECRET), false, "guid secreta") eq(Guard.IsKept(nil), false, "nil")
-- 6
is(nil, { locked = true }, 10, "fora travado", "6: travado, mesmo comprado")
-- 7
e, i = piece() inSet["0:" .. e.slot] = true
eq(check(e, i), "nunca conjunto", "7: conjunto") eq(check(e, i, 10), "nunca conjunto", "7: comprada nao passa por cima do conjunto")
g.sets = false eq(check(e, i), "ok nil", "7: protecao desligada") g.sets = "torto" eq(check(e, i), "nunca conjunto", "7: opcao torta protege") g.sets = true
inSet["0:" .. e.slot] = T.SECRET eq(check(e, i), "nunca conjunto", "7: resposta secreta protege") inSet = {}
eq(Guard.SetsReadable(), true, "le os conjuntos")
C_Container.GetContainerItemEquipmentSetInfo = function() error("x") end
eq(check(e, i), "ok nil", "7: API com erro") eq(Guard.SetsReadable(), false, "avisa a tela")
C_Container.GetContainerItemEquipmentSetInfo = nil
eq(check(e, i), "ok nil", "7: sem a API") eq((Guard.SetsReadable()), false, "sem API") ok(select(2, Guard.SetsReadable()):find("Guardar esta peça", 1, true), "texto do aviso")
C_Container.GetContainerItemEquipmentSetInfo = SetInfo check(e, i)
-- 8
twin = NS.Copy(e) twin.guid = "G-outra2"
Guard.Skip(e) eq(check(e, i, 10), "fora pulado", "8: agora nao, mesmo comprado") eq(Guard.IsSkipped(e), true, "IsSkipped") eq(check(twin, i), "ok nil", "8: so aquela")
Guard.ClearSkips() eq(check(e, i), "ok nil", "8: limpo")
local noGuid = NS.Copy(e) noGuid.guid = nil
Guard.Skip(noGuid) eq(Guard.IsSkipped(noGuid), true, "8: sem guid vale o link") eq(Guard.IsSkipped(e), true, "8: a guid voltou: continua pulada")
eq(Guard.Skip(nil), false, "Skip nil") eq(Guard.Skip({}), false, "Skip vazio") eq(Guard.IsSkipped(nil), false, "IsSkipped nil")
T.fire("PLAYER_ENTERING_WORLD", false, true) eq(Guard.IsSkipped(noGuid), true, "8: /reload guarda")
T.fire("PLAYER_ENTERING_WORLD", true, false) eq(Guard.IsSkipped(noGuid), false, "8: login novo limpa")
-- 9
g.q2 = false eq(check(e, i), "fora qualidade_desligada", "9") eq(check(e, i, 10), "ok nil", "9: comprada passa") g.q2 = true
g.q3 = false is({ quality = 3 }, nil, nil, "fora qualidade_desligada", "9: azul") g.q3 = true
is({ quality = 4 }, nil, nil, "fora qualidade_desligada", "9: epico desligado de fabrica")
-- 10
g.maxIlvl = 59 eq(check(e, i), "fora nivel_alto", "10") eq(check(e, i, 10), "ok nil", "10: comprada passa") g.maxIlvl = 60 eq(check(e, i), "ok nil", "10: no limite pode")
g.maxIlvl = 0
-- 11
g.onlyBound = true g.boe = "sempre"
is(nil, { bound = false }, nil, "fora so_vinculado", "11") is(nil, { bound = false }, 10, "ok nil", "11: comprada passa") is(nil, nil, nil, "ok nil", "11: vinculada")
reset()
-- 12
is(nil, { enchant = 1900 }, nil, "fora ja_encantado", "12") is(nil, { enchant = 1900 }, 10, "fora ja_encantado", "12: comprada nao passa")
is(nil, { enchant = 0 }, nil, "ok nil", "12: zero nao e encanto")
g.enchanted = false is(nil, { enchant = 1900 }, nil, "ok nil", "12: desligada") g.enchanted = true
-- 13
worn[5] = T.items[901].link
local x = is(nil, nil, nil, "fora melhor_que_o_seu", "13: 60 contra 30") eq(x, T.items[901].link, "13: diz a peca vestida")
is(nil, nil, 10, "ok nil", "13: comprada passa") is({ ilvl = 30 }, nil, nil, "ok nil", "13: igual nao e melhor")
do      -- cliente em que a pergunta nao serve para equipamento: nem a vestida responde "pode": protege
    local old = C_Item.IsUsableItem C_Item.IsUsableItem = function() return false end
    is(nil, nil, nil, "fora melhor_que_o_seu", "13: resposta sem valor protege") C_Item.IsUsableItem = old
end
usable = false is(nil, nil, nil, "ok nil", "13: nao posso usar") is({ minLevel = 63 }, nil, nil, "fora melhor_que_o_seu", "13: uso em 3 niveis")
is({ minLevel = 66 }, nil, nil, "ok nil", "13: longe demais") usable = T.SECRET is(nil, nil, nil, "fora melhor_que_o_seu", "13: secreto protege") usable = true
worn[5] = nil x = is(nil, nil, nil, "fora melhor_que_o_seu", "13: lugar vazio") eq(x, nil, "13: sem peca vestida")
T.item(902, { name = "Slow", quality = 2, classID = 4, ilvl = 80, unloaded = true }) worn[5] = T.items[902].link
x = is(nil, nil, nil, "fora carregando", "13: a vestida ainda carrega") eq(x, T.items[902].link, "13: pede a vestida")
g.upgrade = false is(nil, nil, nil, "ok nil", "13: desligada") g.upgrade = true
-- dois aneis: vale o pior
worn[11], worn[12] = T.items[900].link, T.items[901].link
x = is({ equipLoc = "INVTYPE_FINGER" }, nil, nil, "fora melhor_que_o_seu", "13: melhor que o pior anel") eq(x, T.items[901].link, "13: compara com o pior")
worn[11], worn[12] = T.items[901].link, T.items[900].link
is({ equipLoc = "INVTYPE_FINGER" }, nil, nil, "fora melhor_que_o_seu", "13: em qualquer ordem")
worn[12] = nil worn[11] = T.items[900].link is({ equipLoc = "INVTYPE_FINGER" }, nil, nil, "fora melhor_que_o_seu", "13: um dedo vazio")
reset()
-- 14
g.boe = "nunca" is(nil, { bound = false }, nil, "fora boe", "14") is(nil, { bound = false }, 10, "ok nil", "14: comprada passa") is(nil, nil, nil, "ok nil", "14: vinculada")
g.boe = "vale"
-- 15: desencantar = 12017 liquido; margem 20% = 14420
e, i = piece(nil, { bound = false })
market[i.id] = 15200 T.advance(6)                                -- 14440 liquido
x = select(2, check(e, i)) eq(check(e, i), "fora vale_mais_na_ah", "15: AH") eq(x.ah, 14440, "15: AH liquido") eq(x.de, 12017, "15: desencantar")
eq(check(e, i, 100), "ok nil", "15: comprada passa")
market[i.id] = 15100 T.advance(6) eq(check(e, i), "ok nil", "15: dentro da margem")
g.margin = 0 eq(check(e, i), "fora vale_mais_na_ah", "15: margem zero") g.margin = 20
market[i.id] = 40000 T.advance(6) 
-- quem compara: betterAH ligado, ou nao vinculada com boe "vale"
for _, c in ipairs({ { true, "vale", "fora vale_mais_na_ah" }, { true, "sempre", "fora vale_mais_na_ah" }, { false, "vale", "fora vale_mais_na_ah" }, { false, "sempre", "ok nil" } }) do
    g.betterAH, g.boe = c[1], c[2]
    eq(check(e, i), c[3], "15: betterAH " .. tostring(c[1]) .. ", boe " .. c[2]) eq(check(e, i, 100), "ok nil", "15: comprada nunca compara")
end
g.betterAH, g.boe = false, "vale"
is({ vendor = 20000 }, { bound = false }, nil, "fora vale_mais_no_vendedor", "15: nao vinculada, vendedor paga mais") is({ vendor = 20000 }, nil, nil, "ok nil", "15: vinculada so com betterAH")
Guard.Allow(e.guid) eq(check(e, i), "ok nil", "15: liberada a mao nao compara") Guard.Allow(e.guid, false)
g.betterAH = true
local bound = NS.Copy(e) bound.bound = true eq(check(bound, i), "ok nil", "15: vinculada nao vende na AH") eq(i.bound, nil, "a tabela do Core nao muda")
x = is({ vendor = 20000 }, nil, nil, "fora vale_mais_no_vendedor", "15: vendedor") eq(x.vendor, 20000, "15: valor do vendedor")
-- sem preco de material
is({ ilvl = 20, vendor = 900 }, nil, nil, "ok nil", "15: sem preco de material o vendedor nao segura")
e, i = piece({ ilvl = 20 }, { bound = false }) market[i.id] = 9000 T.advance(6) eq(check(e, i), "fora vale_mais_na_ah", "15: sem preco de material, a AH segura")
-- 16
is({ quality = 3 }, { bound = false }, nil, "fora boe_sem_preco", "16") is({ quality = 3 }, { bound = false }, 10, "ok nil", "16: comprada passa")
is({ quality = 3 }, nil, nil, "ok nil", "16: vinculada") is(nil, { bound = false }, nil, "ok nil", "16: verde passa")
g.boe = "sempre" is({ quality = 3 }, { bound = false }, nil, "ok nil", "16: sempre") g.boe = "lixo" is({ quality = 3 }, { bound = false }, nil, "fora boe_sem_preco", "16: opcao torta = vale")
g.boe = "vale"
-- 17
g.q4 = true g.confirmValue = 0
is({ quality = 4, ilvl = 52 }, nil, nil, "confirmar epico", "17") is({ quality = 4, ilvl = 52 }, nil, 10, "confirmar epico", "17: comprado tambem confirma")
g.confirmEpic = false is({ quality = 4, ilvl = 52 }, nil, nil, "ok nil", "17: desligado") g.confirmEpic = true
-- 18
g.confirmValue = 12017 x = is(nil, nil, nil, "confirmar valioso", "18: pelo material") eq(x.value, 12017, "18: valor")
g.confirmValue = 12018 is(nil, nil, nil, "ok nil", "18: abaixo") x = is({ vendor = 13000 }, nil, nil, "confirmar valioso", "18: pelo vendedor") eq(x.value, 13000, "18: o maior")
is({ vendor = 13000 }, nil, 10, "confirmar valioso", "18: comprada tambem") g.confirmValue = 0 is({ vendor = 13000 }, nil, nil, "ok nil", "18: zero desliga")
g.confirmValue = T.SECRET is(nil, nil, nil, "ok nil", "18: opcao secreta = padrao")
reset()

-------------------------------------------------------------------------------
-- Ordem e liberacao
-------------------------------------------------------------------------------
g.q4 = true
e, i = piece({ quality = 4 }) Guard.Never(i.id, true) eq(check(e, i), "nunca lista_nunca", "nunca ganha do confirmar") Guard.Never(i.id, false)
eq(check(e, i), "confirmar epico", "epico com q4 ligado") g.q4 = false
Guard.Allow(e.guid) eq(check(e, i), "confirmar epico", "liberada: passa pela 9, continua confirmando")
local function allowedIs(def, opt, prepare, want, name)
    local en, inf = piece(def, opt)
    prepare(en, inf) T.advance(6)
    ok(check(en, inf):find(want, 1, true), name .. ": " .. check(en, inf))
    Guard.Allow(en.guid)
    return check(en, inf)
end
eq(allowedIs(nil, nil, function(en) Guard.Skip(en) end, "fora pulado", "8"), "ok nil", "liberada passa a 8")
eq(allowedIs({ quality = 4 }, nil, function() end, "qualidade_desligada", "9"), "confirmar epico", "liberada passa a 9")
eq(allowedIs(nil, { enchant = 5 }, function() end, "ja_encantado", "12"), "ok nil", "liberada passa a 12")
eq(allowedIs(nil, nil, function() worn[5] = nil end, "melhor_que_o_seu", "13"), "ok nil", "liberada passa a 13")
reset()
eq(allowedIs(nil, { bound = false }, function(_, inf) market[inf.id] = 40000 end, "vale_mais_na_ah", "15"), "ok nil", "liberada passa a 15")
eq(allowedIs({ quality = 3 }, { bound = false }, function() end, "boe_sem_preco", "16"), "ok nil", "liberada passa a 16")
eq(allowedIs(nil, nil, function(en) inSet["0:" .. en.slot] = true end, "conjunto", "7"), "nunca conjunto", "liberada NAO passa o conjunto")
reset()
eq(allowedIs(nil, nil, function(en) Guard.Keep(en.guid) end, "guardada", "5"), "nunca peca_guardada", "liberada NAO passa a guardada")
eq(allowedIs(nil, { locked = true }, function() end, "travado", "6"), "fora travado", "liberada NAO passa a trava")
eq(Guard.Allow(nil), false, "Allow sem guid") eq(Guard.IsAllowed(nil), false, "IsAllowed nil") Guard.Allow("Gx") Guard.Allow("Gx", false) eq(Guard.IsAllowed("Gx"), false, "desfeita")
reset()

-- pericia: so um aviso
skill = 100 x = is(nil, nil, nil, "ok nil", "pericia nao bloqueia") eq(x.skill, 200, "pericia que o Classic pedia")
ok(Guard.Reason("pericia", x):find("200", 1, true), "texto da pericia") skill = 300
eq(is(nil, nil, nil, "ok nil", "com pericia"), nil, "sem aviso")

-------------------------------------------------------------------------------
-- Listas, textos, sinais, banco estragado na sessao
-------------------------------------------------------------------------------
reset()
local signals = {}
NS.Listen("OPCAO", function(_, section, key) signals[#signals + 1] = section .. ":" .. tostring(key) end)
e, i = piece({ name = "Alfa" })
Guard.Never(i.id, true) T.advance(5) Guard.Never(12345, true) Guard.Keep(e.guid, true) Guard.Skip(e) Guard.Cant(i.id, true)
eq(table.concat(signals, " "), "guard:never guard:never guard:keep guard:skip guard:cant", "avisa as telas")
local lists = Guard.Lists()
eq(#lists.never, 2, "2 nunca") eq(lists.never[1].id, 12345, "a mais nova primeiro") eq(lists.never[1].name, "item 12345", "sem nome ainda") eq(lists.never[2].name, "Alfa", "nome do link")
eq(lists.keep[1].guid, e.guid, "guid") eq(lists.keep[1].id, i.id, "id pelo link") eq(lists.skip[1].guid, e.guid, "pulada") eq(lists.cant[1].id, i.id, "recusada")
g.never["torto"] = 5 g.keep[7] = true eq(#Guard.Lists().never, 3, "lista torta nao quebra")
eq(Guard.Clear("never"), true, "Clear") eq(#Guard.Lists().never, 0, "vazia") eq(Guard.Clear("q2"), false, "so listas") eq(g.q2, true, "opcao intacta")
Guard.Clear("skip") Guard.Clear("cant") Guard.Clear("keep") lists = Guard.Lists() eq(#lists.skip + #lists.cant + #lists.keep, 0, "todas vazias")

for _, lang in ipairs({ "pt", "en" }) do
    NS.DB().ui.lang = lang
    for _, reason in ipairs({ "carregando", "tipo", "qualidade_baixa", "qualidade_alta", "nao_equipa", "ferramenta", "jogo_recusa", "lista_nunca",
        "peca_guardada", "travado", "conjunto", "pulado", "qualidade_desligada", "nivel_alto", "so_vinculado", "ja_encantado", "melhor_que_o_seu",
        "boe", "vale_mais_na_ah", "vale_mais_no_vendedor", "boe_sem_preco", "epico", "valioso", "erro", "pericia", "sem_preco" }) do
        local text = Guard.Reason(reason)
        ok(text ~= NS.T("fora da fila") and #text > 5, "texto de " .. reason)
        if lang == "en" then eq(text:find("[\195]"), nil, "ingles de " .. reason) end
    end
end
NS.DB().ui.lang = "pt"
eq(Guard.Reason("zzz"), "fora da fila", "motivo desconhecido") eq(Guard.Reason(T.SECRET, T.SECRET), "fora da fila", "secreto")
eq(Guard.Reason("vale_mais_na_ah", { ah = 15000, de = 12000 }), "vale mais na casa de leilões: 1g 50s x 1g 20s", "os dois valores")
ok(Guard.Reason("melhor_que_o_seu", "[Robe]"):find("[Robe]", 1, true), "peca vestida no texto") ok(Guard.Reason("valioso", { value = 70000 }):find("7g", 1, true), "valor no texto")

-- tirar uma so das puladas: as outras guardam a hora
local e1, e2, e3 = piece(), piece(), piece() e3.guid = nil
Guard.Skip(e1) T.advance(5) Guard.Skip(e2) T.advance(5) Guard.Skip(e3) T.advance(5)
local saved = NS.Char().filaChar.skip local at2, at3 = saved[e2.guid].at, saved[e3.link].at
signals = {}
eq(Guard.Unskip(e1.guid), true, "Unskip") eq(Guard.IsSkipped(e1), false, "saiu") eq(table.concat(signals, " "), "guard:skip", "avisa uma vez")
eq(saved[e2.guid].at, at2, "hora da segunda") eq(saved[e3.link].at, at3, "hora da terceira") eq(#Guard.Lists().skip, 2, "ficam duas")
eq(Guard.Unskip(e1.guid), false, "ja saiu") eq(Guard.Unskip(nil), false, "nil") eq(Guard.Unskip(T.SECRET), false, "secreto") eq(#signals, 1, "nada tirado: sem sinal")
eq(Guard.Unskip(e3.link), true, "sem guid, pelo link") eq(Guard.IsSkipped(e3), false, "saiu pelo link") eq(Guard.IsSkipped(e2), true, "a outra fica") Guard.ClearSkips()

NS.DB().guard = nil e, i = piece() eq(check(e, i), "ok nil", "secao apagada no meio da sessao")
NS.DB().guard = "x" NS.Char().filaChar = 4 eq(check(e, i), "ok nil", "secoes tortas no meio da sessao")

-- erro dentro do Check: NS.Safe pega, nunca vira ok (a fila le como "fora, erro")
local keepVerdict = NS.DE.Verdict
NS.DE.Verdict = function() error("quebrou") end
local before = #T.errors
local safe, verdict = NS.Safe(Guard.Check, e, i)
eq(safe, false, "erro aparece") ok(verdict ~= "ok" and verdict ~= "confirmar", "nunca ok") eq(#T.errors, before + 1, "foi pro BugGrabber")
T.errors[#T.errors] = nil NS.DE.Verdict = keepVerdict
T.done("guard")
