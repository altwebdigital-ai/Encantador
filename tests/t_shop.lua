-- Lista de compras de materiais: somas, pedido de cliente, busca, listas do Auctionator.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local DUST, ESS, SHARD, ORB, VIAL, SOULBOUND, ODD, SLOW = 16204, 16203, 14344, 12811, 3371, 12938, 700, 701
local CRUS, STAM, AGI, OIL, BLOOD, UNREAD, WEIRD, LATE = 20034, 20026, 20023, 25125, 7100, 7101, 7102, 7103
local function mat(id, name, more)
    local d = { name = name, quality = 1, classID = 7, stack = 20 }
    for k, v in pairs(more or {}) do d[k] = v end
    T.item(id, d)
end
mat(DUST, "Illusion Dust") mat(ESS, "Greater Eternal Essence") mat(SHARD, "Large Brilliant Shard") mat(ORB, "Righteous Orb")
mat(VIAL, "Empty Vial") mat(SOULBOUND, "Blood of Heroes", { bind = 1 }) mat(ODD, 'Odd; "Thing"') mat(SLOW, "Slow Thing", { unloaded = true })

-- AH de mentira: so o que o Scan.ReadMats usa
local keysSent = {}
C_AuctionHouse = {
    SendBrowseQuery = function() end, GetBrowseResults = function() return {} end, HasFullBrowseResults = function() return true end,
    SearchForItemKeys = function(keys) keysSent[#keysSent + 1] = keys end, PlaceBid = function() error("a lista de compras nunca compra") end,
}
AuctionHouseFrame = T.mock("AuctionHouseFrame")
AuctionHouseFrame._shown = false

-- Auctionator de mentira, com as mesmas recusas do de verdade
local AU
local function Auct()
    AU = { terms = nil, lists = {}, deleted = {}, calls = 0 }
    local function check(s) if s:find("[;%^]") or s:find('^".*"$') then error("Auctionator/x.lua:12: Search term contains ; or ^") end end
    Auctionator = {
        API = { v1 = {
            MultiSearchAdvanced = function(caller, terms)
                AU.calls = AU.calls + 1
                if AU.fail then error("Auctionator/x.lua:12: quebrou", 0) end
                eq(caller, "Encantador", "quem chama")
                for _, t in ipairs(terms) do check(t.searchString) end
                AU.terms = terms
            end,
            ConvertToSearchString = function(_, t) check(t.searchString) return '"' .. t.searchString .. '";;' .. t.quantity end,
            CreateShoppingList = function(_, name, strings) if AU.fail then error("quebrou") end AU.lists[name] = strings end,
        } },
        Shopping = { ListManager = {
            GetIndexForName = function(_, name) return AU.lists[name] and 1 or nil end,
            Delete = function(_, name) AU.deleted[#AU.deleted + 1] = name AU.lists[name] = nil end,
        } },
    }
end

local function recipe(name, ...)
    local r = { name = name, reagents = {} }
    for _, x in ipairs({ ... }) do r.reagents[#r.reagents + 1] = { id = x[1], count = x[2] } end
    return r
end
EncantadorCharDB = {
    prof = { recipes = {
        [CRUS] = recipe("Enchant Weapon - Crusader", { SHARD, 4 }, { ORB, 2 }),
        [STAM] = recipe("Enchant Chest - Major Stamina", { DUST, 15 }, { ESS, 2 }),
        [AGI] = recipe("Enchant Boots - Greater Agility", { DUST, 5 }, { VIAL, 1 }),
        [BLOOD] = recipe("Enchant Weapon - Zeal", { SOULBOUND, 2 }, { DUST, 1 }),
        [UNREAD] = recipe("Enchant Cloak - Unread"),
        [WEIRD] = recipe("Enchant Gloves - Weird", { ODD, 1 }, { DUST, 1 }),
        [LATE] = recipe("Enchant Gloves - Late", { SLOW, 3 }, { DUST, 2 }),
    } },
    compras = { list = { [STAM] = "muito", x = 5, [CRUS] = -4, [999999] = 2, [AGI] = 5000 }, useBags = "sim" },
}
EncantadorDB = { shop = { provider = 7, lists = { ["Minha lista"] = true, [5] = true, ["ENC: Velha"] = {} } } }

local FILES = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Data/Enchants.lua", "Data/Vocab.lua", "Sound.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "DE/Learn.lua", "DE/Value.lua", "AH/Scan.lua", "AH/Shop.lua", "Svc/People.lua", "Svc/Orders.lua" }
local present = {}
for _, f in ipairs(FILES) do
    local h = io.open(base .. f)
    if h then h:close() present[#present + 1] = f end
end
local NS = T.load(base, present)
local Shop, P = NS.Shop, NS.Prices
if not NS.Vocab then NS.Vocab = { Lower = string.lower } end
local signals = 0
NS.Listen("COMPRAS", function() signals = signals + 1 end)
local function list() return NS.Char().compras.list end
local function find(mats, id) for _, m in ipairs(mats) do if m.id == id then return m end end end
local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function openAH(on) AuctionHouseFrame._shown = on T.fire(on and "AUCTION_HOUSE_SHOW" or "AUCTION_HOUSE_CLOSED") end
local function printed(part) for i = #T.printed, 1, -1 do if has(T.printed[i], part) then return true end end return false end

-------------------------------------------------------------------------------
-- Lista estragada, quantidades
-------------------------------------------------------------------------------
eq(Shop.Get(STAM), 0, "quantidade torta vale 0") eq(Shop.Get(CRUS), 0, "negativa vale 0") eq(Shop.Get(AGI), 999, "teto 999") eq(Shop.Get(nil), 0, "nada") eq(Shop.Get(T.SECRET), 0, "secreto")
eq(Shop.Count(), 1, "receita desconhecida fica escondida") eq(Shop.Get(999999), 2, "mas continua salva") eq(NS.Char().compras.useBags, true, "opcao torta volta ao padrao")
Shop.Clear() eq(Shop.Count(), 0, "limpa") eq(next(list()), nil, "de verdade")
eq(Shop.Add(CRUS), 1, "soma 1 por padrao") eq(Shop.Add(CRUS, 5), 6, "soma 5") eq(Shop.Add(CRUS, -1), 5, "tira 1") eq(Shop.Set(CRUS, 1000), 999, "no maximo 999")
eq(Shop.Set(CRUS, 0), 0, "0 tira") eq(list()[CRUS], nil, "sai da lista") eq(Shop.Add(CRUS, -1), 0, "tirar do que nao esta") eq(list()[CRUS], nil, "nao cria linha")
eq(Shop.Add("x", 1), 0, "id torto") eq(Shop.Add(CRUS, "muito"), 0, "quantidade torta") eq(Shop.Set(CRUS, 0 / 0), 0, "nem numero") eq(Shop.Add(CRUS, T.SECRET), 0, "secreta")
Shop.Set(STAM, 2) Shop.Set(AGI, 1) Shop.Set(CRUS, 1)
local names = {}
for i, e in ipairs(Shop.List()) do names[i] = e.id end
eq(table.concat(names, ","), table.concat({ AGI, STAM, CRUS }, ","), "em ordem de nome") eq(Shop.Count(), 3, "tres encantos")
T.advance(0.2) signals = 0 Shop.Add(CRUS) Shop.Add(CRUS, -1) T.advance(0.2) eq(signals, 1, "um sinal por rajada") Shop.Set(CRUS, 1) T.advance(0.2) eq(signals, 1, "sem mudanca, sem sinal")

-------------------------------------------------------------------------------
-- Materiais e custo
-------------------------------------------------------------------------------
T.put(0, 1, DUST, { count = 10 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.5)
P.SetManual(DUST, 1000) P.SetManual(ESS, 20000)
local mats, unread = Shop.Materials({ { id = STAM, count = 2 }, { id = AGI, count = 1 } }, true)
eq(unread, 0, "tudo lido") eq(#mats, 3, "o po dos dois encantos numa linha so") eq(mats[1].id, DUST, "ordem em que aparecem") eq(mats[2].id, ESS, "depois a essencia")
eq(mats[1].need, 35, "15 x 2 + 5") eq(mats[1].have, 10, "nas bolsas") eq(mats[1].missing, 25, "faltam 25") eq(mats[1].cost, 25000, "custo do que falta") eq(mats[1].source, "manual", "fonte")
eq(find(mats, VIAL).vendor, true, "frasco: vendedor") eq(find(mats, VIAL).cost, nil, "sem preco")
mats = Shop.Materials({ { id = STAM, count = 2 } }, false) eq(mats[1].missing, 30, "sem descontar as bolsas") eq(mats[1].have, 10, "mas mostra o que ha")
NS.Char().compras.useBags = false eq(find(Shop.Mine(), DUST).missing, 35, "a opcao vale pra minha lista") NS.Char().compras.useBags = true eq(find(Shop.Mine(), DUST).missing, 25, "e volta")
local cost = Shop.Cost(Shop.Materials({ { id = STAM, count = 1 }, { id = CRUS, count = 1 } }, true))
eq(cost.missing, 5 * 1000 + 40000, "falta comprar") eq(cost.all, 15000 + 40000, "tudo") eq(cost.unpriced, 2, "dois sem preco") ok(has(cost.text, "4g 50s +?"), "texto: " .. cost.text)
eq(Shop.Cost(nil).missing, 0, "sem lista")
-- custo usa o preco de COMPRA
MercadorNS = { Market = { Info = function(id) return id == SHARD and { reference = 9000, minBuyout = 7000 } or nil end } } NS.Emit("OPCAO", "prices")
eq(find(Shop.Materials({ { id = CRUS, count = 1 } }), SHARD).price, 7000, "o menor anuncio, nao a referencia") MercadorNS = nil NS.Emit("OPCAO", "prices")
_, unread = Shop.Materials({ { id = UNREAD, count = 1 }, { id = 5, count = 1 }, "x", { id = CRUS, count = -1 }, T.SECRET }) eq(unread, 2, "receitas sem material lido")
eq(#Shop.Materials(nil), 0, "nada") eq(#Shop.Materials("x"), 0, "torto")
eq(find(Shop.Materials({ { id = BLOOD, count = 1 } }), SOULBOUND).bop, true, "preso ao pegar: marcado")
-- favoritas e tudo
NS.Prof.ToggleFav(STAM) NS.Prof.ToggleFav(AGI)
eq(find(Shop.ForFavs("junto"), DUST).need, 20, "favoritas juntas") local each = Shop.ForFavs("cada") eq(#each, 2, "uma lista por favorita") ok(each[1].materials[1].need > 0 and each[1].name ~= "?", "com nome e materiais")
eq(find(Shop.ForAll(), DUST).need, 15 + 5 + 1 + 1 + 2, "todas as aprendidas, uma vez cada")

-------------------------------------------------------------------------------
-- Pedido de cliente
-------------------------------------------------------------------------------
local held = 0
if not (NS.Orders and NS.Orders.Get) then error("Svc/Orders.lua nao carregou") end
eq(#Shop.ForOrder("ninguem"), 0, "cliente desconhecido") eq(#Shop.ForOrder(nil), 0, "sem chave") eq(#Shop.ForOrder(T.SECRET), 0, "chave secreta")
local ana = NS.Orders.Ensure("Ana Maria", "manual")
NS.Orders.Set(ana.key, STAM, 3) NS.Orders.Start(ana.key, "teste") NS.Orders.Done(ana.key, STAM, 1)
NS.Char().compras.useBags = false
eq(find(Shop.ForOrder(ana.key), DUST).need, 30, "so o que resta: 2 de 3") eq(find(Shop.ForOrder(ana.key), DUST).missing, 30, "nada entregue")
NS.Orders.Receive(ana.key, { [DUST] = 8 })
eq(find(Shop.ForOrder(ana.key), DUST).missing, 22, "menos o que ela entregou") eq(find(Shop.ForOrder(ana.key), DUST).have, 8, "conta como dela")
NS.Char().compras.useBags = true
-- bolsas: 10, das quais 8 sao da Ana -> so 2 minhas
eq(find(Shop.ForOrder(ana.key), DUST).missing, 20, "o material dela nas bolsas nao conta duas vezes")
-- outro cliente entregou 5: sobra nada meu
T.put(0, 1, DUST, { count = 13 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.5)
local bia = NS.Orders.Ensure("Bia Lu", "manual") NS.Orders.Set(bia.key, AGI, 1) NS.Orders.Start(bia.key, "teste") NS.Orders.Receive(bia.key, { [DUST] = 5 })
eq(NS.Orders.Held(DUST, ana.key), 5, "da Bia") eq(find(Shop.ForOrder(ana.key), DUST).missing, 22, "o material da Bia nao serve pra Ana (13 nas bolsas: 8 da Ana, 5 da Bia, nada meu)")
eq(find(Shop.ForOrder(bia.key), DUST).missing, 0, "a Bia ja entregou tudo")
T.noErrors("pedidos")

-------------------------------------------------------------------------------
-- Quem busca, e a busca
-------------------------------------------------------------------------------
local db = NS.DB().shop
eq(db.provider, "auto", "opcao torta volta ao padrao") eq(Shop.Provider(), "nativo", "sem Auctionator") db.provider = "tsm" eq(Shop.Provider(), "nativo", "TSM escolhido sem TSM")
Auct() eq(Shop.Provider(), "auctionator", "TSM ausente: Auctionator") TSM_API = {} eq(Shop.Provider(), "tsm", "TSM") db.provider = "auto" eq(Shop.Provider(), "auctionator", "automatico") db.provider = "nativo" eq(Shop.Provider(), "nativo", "nativo a forca")
db.provider = "auctionator" eq(Shop.Provider(), "auctionator", "Auctionator a forca") Auctionator = "x" eq(Shop.Provider(), "nativo", "Auctionator torto") Auct() db.provider = "auto"

local function search(entries) return Shop.Search((Shop.Materials(entries, true))) end
local sent, report = search({ { id = STAM, count = 1 } }) eq(sent, false, "AH fechada") ok(has(report.text, "abra a casa"), "avisa") eq(AU.calls, 0, "nada saiu")
openAH(true)
sent, report = search({ { id = STAM, count = 1 }, { id = AGI, count = 1 }, { id = BLOOD, count = 1 }, { id = WEIRD, count = 1 } })
eq(sent, true, "busca sai") eq(#AU.terms, 2, "po e essencia") eq(AU.terms[1].searchString, "Illusion Dust", "nome") eq(AU.terms[1].isExact, true, "exato") eq(AU.terms[1].quantity, 22 - 13, "so o que falta")
ok(has(report.text, "vendedor: Empty Vial"), "vendedor fora da busca") eq(report.vendor[1], "Empty Vial", "no relatorio") ok(has(report.text, "Blood of Heroes"), "preso ao pegar fora") eq(report.skipped[1], 'Odd; "Thing"', "nome que a busca nao aceita fora") eq(report.sent, 2, "quantos")
T.put(0, 2, ESS, { count = 50 }) T.put(0, 1, DUST, { count = 500 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.5)
sent, report = search({ { id = STAM, count = 1 } }) eq(sent, false, "tem tudo") ok(has(report.text, "já tem tudo"), "avisa")
sent, report = search({ { id = AGI, count = 1 } }) eq(sent, false, "so falta o do vendedor") ok(has(report.text, "Empty Vial"), "diz onde comprar")
sent, report = search({ { id = UNREAD, count = 1 } }) eq(sent, false, "sem material lido") ok(has(report.text, "atualize as receitas"), "avisa")
sent, report = Shop.Search(nil) eq(sent, false, "nada") sent = Shop.Search({ "x", { id = "a" }, T.SECRET, { id = DUST, missing = T.SECRET } }) eq(sent, false, "lista torta")
T.put(0, 1, nil) T.put(0, 2, nil) T.fire("BAG_UPDATE_DELAYED") T.advance(0.5)
AU.fail = true sent, report = search({ { id = STAM, count = 1 } }) eq(sent, false, "erro do Auctionator") ok(has(report.text, "quebrou") and not has(report.text, "x.lua"), "mostra o erro limpo") AU.fail = nil
-- nome que chega depois
AU.calls = 0 sent, report = search({ { id = LATE, count = 1 } }) eq(sent, true, "aceita") eq(report.waiting, true, "esperando o nome") eq(AU.calls, 0, "ainda nao saiu")
T.items[SLOW].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", SLOW, true) eq(AU.calls, 1, "saiu quando chegou") eq(#AU.terms, 2, "com os dois") T.advance(4) eq(AU.calls, 1, "uma vez so")
-- nome que nao chega: 3 s e vai o resto
T.item(702, { name = "Never", unloaded = true, classID = 7 }) NS.Char().prof.recipes[LATE].reagents[1].id = 702 NS.Emit("RECEITAS") NS.Prof.SetHigh(LATE, true) NS.Prof.SetHigh(LATE, false)
local never = { { id = 702, need = 3, missing = 3 }, { id = DUST, need = 2, missing = 2 } }
AU.calls = 0 Shop.Search(never) T.advance(2.5) eq(AU.calls, 0, "2,5 s: espera") T.advance(1) eq(AU.calls, 1, "3 s: manda o resto") eq(#AU.terms, 1, "so o po") ok(printed("não mandou o nome"), "diz qual faltou")
-- AH fechou enquanto esperava; busca nova toma o lugar
AU.calls = 0 Shop.Search(never) openAH(false) T.advance(4) eq(AU.calls, 0, "fechou: nao manda") openAH(true)
Shop.Search(never) Shop.Search({ { id = DUST, need = 1, missing = 1 } }) T.advance(4) eq(AU.calls, 1, "so a ultima busca vale")
-- TSM: texto, mesmo com a AH fechada
db.provider = "tsm" openAH(false) local box NS.Kit = { CopyBox = function(title, text) box = text end }
sent, report = Shop.Search({ { id = DUST, missing = 3 }, { id = ESS, missing = 1 }, { id = VIAL, missing = 1, vendor = true } })
eq(sent, true, "TSM") eq(report.copy, "Illusion Dust/exact;Greater Eternal Essence/exact", "texto do TSM") eq(box, report.copy, "caixa de copiar") NS.Kit = nil
-- nativo: le os precos pelo Scan
db.provider = "nativo" sent, report = search({ { id = STAM, count = 1 } }) eq(sent, false, "AH fechada") openAH(true) T.advance(1)
sent, report = search({ { id = STAM, count = 1 }, { id = AGI, count = 1 } }) eq(sent, true, "nativo") eq(#keysSent, 1, "uma busca por chaves") eq(#keysSent[1], 2, "po e essencia, sem o frasco") eq(keysSent[1][1].itemID, DUST, "id")
sent, report = search({ { id = STAM, count = 1 } }) eq(sent, false, "ja lendo") ok(has(report.text, "já estou lendo"), "motivo do Scan") NS.Scan.Stop()
local realScan = NS.Scan NS.Scan = nil eq(search({ { id = STAM, count = 1 } }), false, "sem o Scan") NS.Scan = realScan db.provider = "auto"

-- abrir na aba do jogo
eq(Shop.Open(DUST), false, "sem a aba do jogo") local clicked, typed, started = 0, nil, 0
AuctionHouseFrameBuyTab = { Click = function() clicked = clicked + 1 end } AuctionHouseFrame.SearchBar = { SetSearchText = function(_, s) typed = s end, StartSearch = function() started = started + 1 end }
eq(Shop.Open(DUST), true, "abre") eq(clicked, 1, "aba Comprar") eq(typed, "Illusion Dust", "nome") eq(started, 1, "procura") eq(Shop.Open("x"), false, "id torto") openAH(false) eq(Shop.Open(DUST), false, "AH fechada")

-- texto
eq(Shop.Text({ { id = DUST, missing = 12 }, { id = VIAL, missing = 1, vendor = true }, { id = ESS, missing = 0 } }, "texto"), "12x Illusion Dust\n1x Empty Vial", "texto simples")
eq(Shop.Text(nil, "tsm"), "", "sem lista")
T.noErrors("busca")

-------------------------------------------------------------------------------
-- Listas do Auctionator
-------------------------------------------------------------------------------
local two = { { id = DUST, missing = 5 }, { id = VIAL, missing = 1, vendor = true } }
eq(Shop.SaveList("", two), false, "sem nome") eq(Shop.SaveList(nil, two), false, "nome nil") eq(Shop.SaveList("x", {}), false, "vazia")
eq(Shop.SaveList("Favoritas", two), true, "salva") eq(AU.lists["ENC: Favoritas"][1], '"Illusion Dust";;5', "busca exata com quantidade") eq(#AU.lists["ENC: Favoritas"], 1, "sem o do vendedor") eq(db.lists["ENC: Favoritas"], true, "anotada")
eq(Shop.SaveList("ENC: Favoritas", two), true, "o comeco nao repete") eq(AU.lists["ENC: ENC: Favoritas"], nil, "nome certo")
AU.fail = true eq(Shop.SaveList("Outra", two), false, "erro ao criar") eq(db.lists["ENC: Outra"], nil, "nao anota") AU.fail = nil
eq(Shop.SaveList("Lenta", never), false, "nome ainda carregando")
-- a do cliente sai quando o pedido fecha (o Orders passa o nome de exibicao)
Shop.SaveList(ana.name, two) Shop.SaveList("Ana", two) Shop.SaveList("materiais dela", two, ana.key)
Shop.SaveList("Enchant Weapon - Crusader", two) Shop.SaveList("Enchant Weapon - Zeal", two)
AU.lists["Lista do jogador"], AU.lists["ENC: do jogador"] = {}, {}
eq(NS.Orders.Close(ana.key, "teste"), true, "fecha o pedido")
eq(AU.lists["ENC: Ana Maria"], nil, "a lista dela saiu") eq(AU.lists["ENC: materiais dela"], nil, "a outra dela tambem") ok(AU.lists["ENC: Ana"], "a de outra Ana fica") ok(AU.lists["ENC: Favoritas"], "as outras ficam") eq(db.lists["ENC: Ana Maria"], nil, "esquecida")
eq(Shop.RemoveLists("ENC: Enchant Weapon - Crusader"), 1, "pelo nome da lista") ok(AU.lists["ENC: Enchant Weapon - Zeal"], "nome parecido fica")
eq(Shop.RemoveLists("ninguem"), 0, "ninguem") eq(Shop.RemoveLists(T.SECRET), 0, "secreto") eq(Shop.RemoveLists(5), 0, "torto")
-- todas: so as nossas
db.lists["Lista do jogador"] = true
Shop.RemoveLists() ok(AU.lists["Lista do jogador"], "lista sem ENC nunca e apagada, nem anotada por engano") ok(AU.lists["ENC: do jogador"], "nem a que este addon nao criou") eq(AU.lists["ENC: Favoritas"], nil, "as nossas sairam") eq(next(db.lists), nil, "nada anotado")
for _, name in ipairs(AU.deleted) do eq(name:sub(1, 5), "ENC: ", "so ENC: e apagada") end
-- sem o gerente de listas (nao e API publica): avisa e esquece
Shop.SaveList("Presa", two) Auctionator.Shopping = nil eq(Shop.RemoveLists("Presa"), 0, "nao deu") ok(printed("apague à mão: ENC: Presa"), "avisa") eq(db.lists["ENC: Presa"], nil, "esquece")
Auctionator = nil eq(Shop.SaveList("x", two), false, "sem Auctionator nao ha lista")

-- sinais de fora
T.advance(1) signals = 0 NS.Emit("PRECOS") NS.Emit("BOLSAS") NS.Emit("PEDIDOS") T.advance(0.3) eq(signals, 1, "preco, bolsa e pedido refazem a lista uma vez")
NS.DB().ui.lang = "en" ok(has(select(2, Shop.Search({})).text, "already have"), "ingles")
T.done("shop")
