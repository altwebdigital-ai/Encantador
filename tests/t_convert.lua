-- Juntar e separar essencias: botao seguro, conferencia nas bolsas, pedido.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local casting, instance = false, false
function UnitCastingInfo() if casting then return T.SECRET end end
function IsInInstance() return instance, instance and "party" or "none" end

local LESSER, GREATER, DUST = 16202, 16203, 16204
T.item(LESSER, { name = "Lesser Eternal Essence", classID = 7, stack = 10 })
T.item(GREATER, { name = "Greater Eternal Essence", classID = 7, stack = 10 })
T.item(DUST, { name = "Illusion Dust", classID = 7, stack = 20 })
EncantadorDB = { convert = { on = "sim" } }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Prices.lua", "Bags.lua", "Enchant/Convert.lua" })
local C = NS.Convert
eq(NS.DB().convert.on, true, "opcao estragada volta ao padrao")

local state, order, notes, missing = { open = false }, nil, {}, nil
NS.Trade = { State = function() return state end, Missing = function() return missing or {} end }
NS.Orders = {
    Get = function(k) return order and order.key == k and order or nil end,
    Selected = function() return order end,
    Mats = function() return order.mats end,
    Note = function(k, e) notes[#notes + 1] = { k, e } end,
}
local converted = {}
NS.Listen("CONVERTEU", function(_, id, n) converted[#converted + 1] = { id, n } end)

local function bag(lesser, greater)
    T.bags[0] = nil
    if lesser > 0 then T.put(0, 1, LESSER, { count = lesser }) end
    if greater > 0 then T.put(0, 2, GREATER, { count = greater }) end
    T.fire("BAG_UPDATE_DELAYED") T.advance(0.15)
end
-- como o jogo: PreClick, acao (se o tipo seguir armado), PostClick; apertar e soltar
local uses = 0
local function press(b, act)
    b._scripts.PreClick(b, "LeftButton", true)
    if b._attrs.type then uses = uses + 1 if act then act() end end
    b._scripts.PostClick(b, "LeftButton", true)
end
local function find(list, id) for _, e in ipairs(list) do if e.id == id then return e end end end

-------------------------------------------------------------------------------
-- Lista
-------------------------------------------------------------------------------
bag(2, 1)
local list = C.List("tudo")
eq(#list, 2, "duas essencias") local e = find(list, LESSER)
eq(e.to, GREATER, "vira a maior") eq(e.take, 3, "gasta 3") eq(e.give, 1, "da 1") eq(e.times, 0, "duas menores: nenhuma vez") eq(e.reason, "precisa de 3", "motivo")
e = find(list, GREATER) eq(e.times, 1, "maior separa") eq(e.give, 3, "em 3") eq(e.reason, nil, "pode")
bag(7, 0) eq(find(C.List("tudo"), LESSER).times, 2, "7 menores: 2 vezes") eq(#C.List("tudo"), 1, "so o que ha na bolsa")
ok(find(C.List("tudo"), LESSER).hint:find("sem preço"), "sem preco diz") eq(find(C.List("tudo"), LESSER).better, nil, "sem lado melhor")
NS.Prices.SetManual(LESSER, 7000) NS.Prices.SetManual(GREATER, 24000) e = find(C.List("tudo"), LESSER)
eq(e.hint, "3 menores = 2g 10s · 1 maior = 2g 40s", "dica de valor") eq(e.better, "para", "melhor juntar")
bag(0, 1) eq(C.List("tudo")[1].better, "de", "melhor deixar inteira") eq(C.List("tudo")[1].hint, "1 maior = 2g 40s · 3 menores = 2g 10s", "ao contrario")
casting = true bag(3, 0) ok(C.List("tudo")[1].reason:find("feitiço"), "lancando") casting = false
T.bagSize = 1 T.bags = { [0] = {}, {}, {}, {}, {} } T.put(0, 1, LESSER, { count = 5 }) for i = 1, 4 do T.put(i, 1, DUST, {}) end T.fire("BAG_UPDATE_DELAYED") T.advance(0.2)
eq(C.List("tudo")[1].reason, "bolsa cheia", "sem espaco") T.put(1, 1, GREATER, { count = 4 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) eq(find(C.List("tudo"), LESSER).reason, nil, "cabe na pilha")
T.bagSize = 16 T.bags = {}

-------------------------------------------------------------------------------
-- Botao seguro
-------------------------------------------------------------------------------
eq(C.Button(0), nil, "fora da faixa") eq(C.Button(14), nil, "fora da faixa") eq(C.Button("x"), nil, "lixo")
T.combat = true eq(C.Button(1), nil, "nao cria em combate") T.combat = false
local b = C.Button(1)
eq(b, EncantadorConvert1, "nome fixo") eq(b._template, "SecureActionButtonTemplate", "seguro") eq(b:GetParent(), EncantadorConvertHolder, "no suporte solto") eq(EncantadorConvertHolder:GetParent(), UIParent, "suporte preso so a tela") eq(C.Button(1), b, "um so")
eq(C.Assign(1, LESSER), true, "arma") eq(b._attrs.type, "item", "tipo") eq(b._attrs.item, "item:16202", "item")
eq(C.Assign(1, DUST), true, "po nao converte") eq(b._attrs.type, nil, "desarmado") C.Assign(1, T.SECRET) eq(b._attrs.item, nil, "segredo nao entra")
C.Assign(1, LESSER)
-- combate: nenhum atributo muda (o mock da erro se mudar)
T.combat = true eq(C.Assign(1, GREATER), false, "em combate so anota") eq(b._attrs.item, "item:16202", "igual") press(b) eq(C.Place(b), false, "nem move o suporte") T.noErrors("clique em combate nao mexe em atributo")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(b._attrs.item, "item:16203", "vale depois") C.Assign(1, LESSER) T.advance(3)

-- duas menores: o clique nao usa nada
bag(2, 0) uses, T.printed = 0, {} press(b) eq(uses, 0, "duas menores: desligado") ok(T.printed[1]:find("precisa de 3"), "diz por que") eq(b._attrs.type, "item", "rearma pro proximo")
-- converte: apertar e soltar, um registro so
bag(7, 0) uses, T.printed = 0, {}
press(b, function() T.put(0, 1, LESSER, { count = 4 }) T.put(0, 2, GREATER, { count = 1 }) end) T.advance(0.1) b._scripts.PreClick(b) b._scripts.PostClick(b)
T.fire("BAG_UPDATE_DELAYED") T.advance(2) eq(#converted, 1, "uma conversao") eq(converted[1][1], LESSER, "qual") eq(converted[1][2], 1, "uma vez") eq(#notes, 0, "sem troca: nenhum pedido muda")
-- a ultima vez: soltar o botao depois de converter nao reclama
bag(3, 0) press(b, function() T.put(0, 1, nil) T.put(0, 2, GREATER, { count = 1 }) end) T.fire("BAG_UPDATE_DELAYED") T.advance(0.15) press(b) eq(#T.printed, 0, "sem aviso falso") eq(#converted, 2, "segunda") T.advance(3)
-- nada mudou em 1,5 s: nada contado, e uma mudanca posterior tambem nao
bag(6, 0) press(b) T.advance(1.7) bag(3, 1) eq(#converted, 2, "sem mudanca no prazo: nada")
-- caiu, mas a outra nao subiu
bag(6, 0) press(b) bag(3, 0) T.advance(2) eq(#converted, 2, "so vendeu: nao e conversao")

-------------------------------------------------------------------------------
-- Pedido do cliente
-------------------------------------------------------------------------------
order = { key = "ana", got = { [LESSER] = 9 }, used = {}, out = {}, mats = { list = { { id = GREATER, need = 2, got = 0, missing = 2 }, { id = DUST, need = 5, got = 0, missing = 5 } } } }
state = { open = true, key = "ana" } missing = { { id = GREATER, missing = 2 } }
bag(9, 0) list = C.List("troca")
eq(#list, 1, "so o que ajuda") eq(list[1].id, LESSER, "menores dela") eq(list[1].want, 2, "duas conversoes") eq(list[1].times, 3, "da pra tres")
press(b, function() T.put(0, 1, LESSER, { count = 6 }) T.put(0, 2, GREATER, { count = 1 }) end) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2)
eq(#notes, 1, "o pedido acompanha") eq(notes[1][1], "ana", "de quem") eq(notes[1][2].k, "material", "tipo") eq(notes[1][2].items[LESSER], -3, "sai") eq(notes[1][2].items[GREATER], 1, "entra")
T.advance(2)
missing = {} eq(#C.List("troca"), 0, "ele pos a maior na janela: nao precisa") missing = { { id = GREATER, missing = 2 } }
order.mats.list[3] = { id = LESSER, need = 8, got = 9, missing = 0 } eq(#C.List("troca"), 0, "as menores tem dono no pedido") order.mats.list[3] = nil
order.got = { [LESSER] = 2 } eq(#C.List("troca"), 0, "duas nao bastam")
bag(9, 0) press(b, function() T.put(0, 1, LESSER, { count = 6 }) T.put(0, 2, GREATER, { count = 1 }) end) T.fire("BAG_UPDATE_DELAYED") T.advance(2) eq(#notes, 1, "essencia minha: o pedido nao muda")
order.got = { [LESSER] = 9 } instance = true eq(#C.List("troca"), 0, "em instancia, nao na barra") ok(#C.List("tudo") > 0, "mas na pagina sim") instance = false
state = { open = false } eq(#C.List("troca"), 1, "sem troca: cliente escolhido")
order = { key = "ana", got = "x", mats = {} } eq(#C.List("troca"), 0, "pedido estragado") order = nil eq(#C.List("troca"), 0, "sem cliente")

-------------------------------------------------------------------------------
-- Suporte
-------------------------------------------------------------------------------
local panel = CreateFrame("Frame", nil, UIParent) local h = C.Holder()
eq(C.Place(panel), true, "mostra") ok(h:IsShown(), "na tela")
T.fire("PLAYER_REGEN_DISABLED") eq(h:IsShown(), false, "some quando o combate comeca")
T.fire("PLAYER_REGEN_ENABLED") eq(h:IsShown(), false, "sem troca aberta nao volta sozinho")
state = { open = true, key = "ana" } C.Place(panel) T.fire("PLAYER_REGEN_DISABLED") T.fire("PLAYER_REGEN_ENABLED") eq(h:IsShown(), true, "com a troca aberta volta depois da luta") state = { open = false }
C.Place(panel) NS.Emit("TROCA", { open = false }) eq(h:IsShown(), false, "some com a troca")
NS.DB().convert.on = false eq(C.Place(panel), false, "opcao desligada") NS.DB().convert.on = true instance = true eq(C.Place(panel), false, "instancia") instance = false eq(C.Place(nil), false, "sem quadro")

T.done("t_convert")
