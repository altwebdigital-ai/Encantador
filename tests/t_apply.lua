-- Aplicar encantamento: item proprio, peca do cliente, pergunta de substituir.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- Cliente de mentira
-------------------------------------------------------------------------------
ERR_TRADE_COMPLETE, ERR_TRADE_CANCELLED = "Trade complete.", "Trade cancelled."
local guidOn, worn, info = true, {}, {}
ItemLocation = {}
local valid = true
local function location(t) t.IsValid = function() return valid end return t end
function ItemLocation:CreateFromBagAndSlot(bag, slot) return location({ bag = bag, slot = slot }) end
function ItemLocation:CreateFromEquipmentSlot(slot) return location({ equip = slot }) end
C_Item.GetItemGUID = function(loc)
    if not guidOn then return nil end
    if loc.equip then return worn[loc.equip] and worn[loc.equip].guid end
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    return s and s.guid
end
function GetInventoryItemLink(_, slot) return worn[slot] and worn[slot].link end
local wornLock = {}
function IsInventoryItemLocked(slot) return wornLock[slot] == true end

local G = { crafts = {}, opens = {}, closes = 0, line = 333, fail = nil, targeting = false, picks = {}, clicks = 0, speed = 0 }
C_TradeSkillUI = {
    CraftEnchant = function(...)
        G.crafts[#G.crafts + 1] = { ... }
        if G.fail and G.fail(...) then error("recusado") end
        if G.onCraft then G.onCraft(...) end
    end,
    OpenTradeSkill = function(line) G.opens[#G.opens + 1] = line end,
    CloseTradeSkill = function() G.closes = G.closes + 1 end,
    GetBaseProfessionInfo = function() return { professionID = G.line } end,
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
    GetRecipeInfo = function(id) return info[id] end,
}
function SpellIsTargeting() return G.targeting end
function CursorHasItem() return G.cursor == true end
function GetUnitSpeed() return G.speed end
function UnitCastingInfo() if G.casting then return "x", "x", 1, 1000, 3000 end end
C_Container.PickupContainerItem = function(b, s) G.picks[#G.picks + 1] = { b, s } if not G.stuck then G.targeting = false end end
function PickupInventoryItem(s) G.picks[#G.picks + 1] = { s } if not G.stuck then G.targeting = false end end
local W = {}
function GetTradeTargetItemLink(i) return W[i] and W[i].link end
function GetTradeTargetItemInfo(i) if W[i] then return W[i].name, 1, W[i].count or 1, 2, true, W[i].enchant end end
function GetTradePlayerItemLink() end
function GetTradePlayerItemInfo() end
function GetPlayerTradeMoney() return 0 end
function GetTargetTradeMoney() return 0 end
TradeRecipientItem7ItemButton = { Click = function() G.clicks = G.clicks + 1 if not G.stuck then G.targeting = false end end }

-- caixa de pergunta do jogo
local P = { yes = 0, api = 0 }
function StaticPopup_Visible(which) if P.which == which then return "StaticPopup1", P.frame end end
P.frame = { button1 = { Click = function() P.yes = P.yes + 1 P.which = nil end } }
function StaticPopup_Hide(which) if P.which == which then P.which = nil end end
local function answer(name) return function()
    if P.refuse or not P.inEvent then P.bad = (P.bad or 0) + 1 T.fire("ADDON_ACTION_BLOCKED", "Encantador", name .. "()") return end
    P.api = P.api + 1
end end
C_Item.ReplaceEnchant, C_Item.ReplaceTradeEnchant, C_Item.ReplaceTradeskillEnchant = answer("ReplaceEnchant"), answer("ReplaceTradeEnchant"), answer("ReplaceTradeskillEnchant")
local rawShow = StaticPopup_Show
function StaticPopup_Show(which, a, b) if which:find("REPLACE") then P.which = which else return rawShow(which, a, b) end end
-- como no jogo: nosso aviso chega antes e a caixa aparece logo depois
local function ask(which, old)
    P.inEvent = true
    T.fire(which, old or "Crusader", "Fiery")
    StaticPopup_Show(which, old or "Crusader", "Fiery")
    P.inEvent = false
end

local DUST, SHARD = 16204, 14344
T.item(DUST, { name = "Illusion Dust", classID = 7 }) T.item(SHARD, { name = "Large Brilliant Shard", classID = 7 })
T.item(501, { name = "Axe", classID = 2, equipLoc = "INVTYPE_WEAPON", quality = 2, ilvl = 40 })
T.item(505, { name = "Great Axe", classID = 2, equipLoc = "INVTYPE_2HWEAPON", quality = 3, ilvl = 50 })
T.item(506, { name = "Orb", classID = 4, equipLoc = "INVTYPE_HOLDABLE", quality = 3 })
T.item(502, { name = "Robe", classID = 4, equipLoc = "INVTYPE_ROBE", quality = 2 })
T.item(507, { name = "White Sword", classID = 2, equipLoc = "INVTYPE_WEAPON", quality = 1 })
T.item(508, { name = "Slow Mace", classID = 2, equipLoc = "INVTYPE_WEAPON", quality = 2, unloaded = true })
T.item(38682, { name = "Enchanting Vellum", classID = 0, quality = 1 })
local function gear(id, ench) return "|cff1eff00|Hitem:" .. id .. ":" .. (ench or "") .. "::::::60:::::|h[" .. T.items[id].name .. "]|h|r" end
for _, id in ipairs({ 501, 502, 505, 506, 507, 508 }) do
    for _, e in ipairs({ 0, 1900, 803 }) do T.items[gear(id, e > 0 and e or nil)] = T.items[id] end
end

local CRUSADER, FIERY, CHEST = 20034, 13898, 20025
EncantadorCharDB = { prof = { recipes = {
    [CRUSADER] = { name = "Enchant Weapon - Crusader", reagents = { { id = SHARD, count = 4 } } },
    [FIERY] = { name = "Enchant Weapon - Fiery Weapon", reagents = { { id = DUST, count = 1 } } },
    [CHEST] = { name = "Enchant Chest - Greater Stats", reagents = { { id = DUST, count = 15 } } },
} }, apply = { diff = { [FIERY] = "verde", [CHEST] = 9, x = 1 } } }
EncantadorDB = { apply = { q1 = "sim", confirmReplace = 3, source = 5, autoConfirm = {} } }

local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/Vocab.lua", "Prices.lua", "Bags.lua", "Prof.lua", "Svc/Trade.lua", "Enchant/Apply.lua" })
local A, Trade = NS.Apply, NS.Trade
local db = NS.DB().apply
eq(db.confirmReplace, true, "opcao estragada volta ao padrao") eq(db.source, "ambos", "fonte")

local shop, noted, done, applied, announced, pages = { [CRUSADER] = 2 }, {}, {}, {}, {}, {}
NS.Shop = { Get = function(id) return shop[id] or 0 end, Add = function(id, n) shop[id] = (shop[id] or 0) + n end }
local order = { key = "ana maria", name = "Ana Maria", state = "ativo", items = {}, got = { [SHARD] = 40, [DUST] = 40 }, used = {}, out = {} }
NS.Orders = {
    Get = function() return order end, Find = function() return order end, Ensure = function() return order end,
    Note = function(_, e) noted[#noted + 1] = e end, Done = function(_, id) done[#done + 1] = id end,
    Consume = function() return {} end, Held = function() return 0 end, Start = function() end,
}
NS.People = { Key = function(n) return n and n:lower() end, UnitFull = function() return "Ana Maria" end }
NS.Msg = { Send = function(key) announced[#announced + 1] = key return true end, Mats = function() return "4x Shard" end }
NS.UI = { Main = { Open = function(p) pages[#pages + 1] = p end } }
NS.Listen("ENCANTOU", function(_, id, kind) applied[#applied + 1] = kind .. id end)

local function put(bag, slot, id, opt)
    opt = opt or {}
    T.put(bag, slot, id, { count = opt.count, link = opt.link or (id and T.items[id].classID < 5 and T.items[id].classID > 0 and gear(id)) or nil, locked = opt.locked })
    if id then T.bags[bag][slot].guid = opt.guid or ("G" .. bag .. "-" .. slot) end
end
local function bags() T.fire("BAG_UPDATE_DELAYED") T.advance(0.15) end
local cg = 0
local function start(id) cg = cg + 1 T.fire("UNIT_SPELLCAST_START", "player", "C" .. cg, id) return "C" .. cg end
local function success(id, g) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, id) end
local function state() return (A.Status()) end
local function text(pt) local _, t = A.Status() return t:find(pt, 1, true) ~= nil end
local function reset()
    T.combat = false G.targeting, G.stuck, G.fail, G.casting, G.cursor, G.speed, G.onCraft = false, false, nil, nil, nil, 0, nil
    T.advance(40)
    G.crafts, G.picks, G.opens, G.clicks = {}, {}, {}, 0
    applied, noted, done, announced, T.printed = {}, {}, {}, {}, {}
    P.which, P.yes, P.api = nil, 0, 0
    valid, worn, T.bags, wornLock = true, {}, {}, {}
    put(0, 1, DUST, { count = 100 }) put(0, 2, SHARD, { count = 100 }) put(0, 3, 501, { guid = "axe" })
    shop[CRUSADER] = 2
    A.PlanClear() A.SetRepeat(1) bags()
    A.SelectRecipe(nil) A.SelectTarget(nil)
end
local function pick(id, where)
    ok(A.SelectRecipe(id), "escolhe receita")
    for _, t in ipairs(A.Targets(id, "ambos")) do
        if t.guid == where or t.equip == where or (t.slot == where and t.bag == 0) then ok(A.SelectTarget(t), "escolhe item") return t end
    end
    error("alvo nao achado: " .. tostring(where), 2)
end
local function printed(pt) for _, l in ipairs(T.printed) do if l:find(pt, 1, true) then return true end end return false end

-------------------------------------------------------------------------------
-- Botao, tecla com a pagina fechada
-------------------------------------------------------------------------------
eq(A.Press(), false, "sem botao nao lanca") eq(pages[1], "encantar", "a tecla so abre a pagina")
local page = CreateFrame("Frame", nil, UIParent)
local b = A.Button(page)
eq(b, EncantadorApplyButton, "nome fixo pra tecla") eq(A.Button(page), b, "um so") eq(rawget(b, "_secure"), nil, "nao e quadro seguro")
b:Hide() reset() pick(CRUSADER, "axe") eq(A.Press(), false, "pagina fechada") eq(#G.crafts, 0, "nada lancado") eq(#pages, 2, "abre a pagina") b:Show()

-------------------------------------------------------------------------------
-- Alvos
-------------------------------------------------------------------------------
reset()
worn[16] = { link = gear(505), guid = "two" } worn[17] = { link = gear(506), guid = "orb" } worn[4] = { link = gear(502), guid = "shirt" }
put(0, 4, 502, { guid = "robe" }) put(0, 5, 507, { guid = "white" }) put(0, 6, 508, { guid = "slow" }) put(0, 7, 38682, { guid = "vel", count = 5 }) put(1, 1, 501, { guid = "lock", locked = true }) bags()
local list, by = A.Targets(CRUSADER, "ambos"), {}
for _, t in ipairs(list) do by[t.guid] = t end
eq(list[1].where, "corpo", "vestidos primeiro") ok(by.two, "arma de 2 maos aceita receita de arma") eq(by.orb, nil, "item de mao secundaria nao") eq(by.robe, nil, "tunica nao")
eq(by.white, nil, "branco desligado") eq(by.slow.ok, false, "carregando nao se escolhe") eq(by.slow.reason, "carregando", "motivo")
eq(by.lock.ok, false, "travado nao se escolhe") eq(by.vel.vellum, true, "pergaminho serve pra toda receita") ok(by.axe.ok, "machado")
eq(A.SelectTarget(by.slow), false, "recusa o que nao pode") eq(#A.Targets(CRUSADER, "vestidos"), 1, "so vestidos") eq(#A.Targets(nil), 0, "sem receita")
db.q1 = true eq(#A.Targets(CRUSADER, "bolsas"), 5, "branco ligado") db.q1 = false
for _, t in ipairs(A.Targets(CHEST, "ambos")) do ok(t.equip ~= 4, "camisa nunca") end
eq(A.SelectTarget({ where = "lua", link = "x" }), false, "alvo invalido") eq(A.SelectRecipe(999), false, "receita desconhecida")

-------------------------------------------------------------------------------
-- Lancar em item proprio
-------------------------------------------------------------------------------
reset() eq(state(), "escolha_receita", "sem receita") A.SelectRecipe(CRUSADER) eq(state(), "escolha_item", "sem item")
pick(CRUSADER, "axe") eq(state(), "pronta", "pronta")
eq(A.Press(), true, "lanca") eq(#G.crafts, 1, "uma vez") eq(G.crafts[1][1], CRUSADER, "receita") eq(G.crafts[1][4].slot, 3, "no espaco certo")
eq(state(), "lancando", "lancando") eq(A.Press(), false, "clique repetido nao lanca") eq(#G.crafts, 1, "segue um")
local g = start(CRUSADER) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "outro", CRUSADER) T.advance(1.2) eq(#applied, 0, "outro castGUID nao conta")
success(CRUSADER, g) T.bags[0][3].hyperlink = gear(501, 1900) bags()
eq(applied[1], "proprio" .. CRUSADER, "sinal") eq(shop[CRUSADER], 1, "lista de compras desce um") eq(A.Left(), 0, "nada mais a fazer")
success(CRUSADER, g) T.advance(2) eq(shop[CRUSADER], 1, "uma vez so") eq(#applied, 1, "um sinal") eq(NS.Prof.Limit(CRUSADER), nil, "limite e so de cliente")
local _, sel = A.Selection() eq(sel.link, gear(501, 1900), "a escolha segue a mesma peca")

-- peca mudou de lugar
reset() pick(CRUSADER, "axe") T.bags[0][9] = T.bags[0][3] T.bags[0][3] = nil
A.Press() eq(G.crafts[1][4].slot, 9, "usa o espaco novo")
-- outra peca igual no lugar
reset() pick(CRUSADER, "axe") put(0, 3, 501, { guid = "impostor" })
eq(A.Press(), false, "outra peca no lugar: para") eq(#G.crafts, 0, "nada lancado") ok(text("saiu das bolsas"), "explica") _, sel = A.Selection() eq(sel, nil, "desmarca")
-- vestida
reset() worn[16] = { link = gear(505), guid = "two" } pick(CRUSADER, 16) A.Press() eq(G.crafts[1][4].equip, 16, "peca vestida")
reset() worn[16] = { link = gear(505), guid = "two" } pick(CRUSADER, 16) wornLock[16] = true A.Press() eq(#G.crafts, 0, "travada") ok(text("travado"), "diz por que")
reset() worn[16] = { link = gear(505), guid = "two" } pick(CRUSADER, 16) worn[16] = { link = gear(501), guid = "swap" } A.Press() eq(#G.crafts, 0, "trocou a arma: para")
-- sem GUID
guidOn = false reset() pick(CRUSADER, 3) T.bags[0][3] = nil put(0, 8, 502) A.Press() eq(#G.crafts, 0, "sem guid: sumiu, para")
reset() pick(CRUSADER, 3) put(0, 9, 501) A.Press() g = start(CRUSADER) success(CRUSADER, g) T.bags[0][3].hyperlink = gear(501, 1900) bags()
_, sel = A.Selection() eq(sel.slot, 3, "sem guid: nao confunde com a gemea") guidOn = true
-- saiu das bolsas entre uma coisa e outra
reset() pick(CRUSADER, "axe") put(0, 3, nil) bags() eq(state(), "escolha_item", "desmarcou") ok(text("saiu das bolsas"), "avisa")

-- recusas
local function refuse(what, pt) eq(A.Press(), false, what) eq(#G.crafts, 0, what .. ": nada lancado") if pt then ok(text(pt), what .. ": texto") end end
reset() pick(CRUSADER, "axe") T.combat = true refuse("combate", "combate") eq(state(), "combate", "estado combate") T.combat = false
reset() pick(CRUSADER, "axe") G.casting = true refuse("lancando outro", "feitiço atual")
reset() pick(CRUSADER, "axe") G.speed = 7 refuse("andando", "andar")
reset() pick(CRUSADER, "axe") G.cursor = true refuse("cursor ocupado", "cursor")
reset() pick(CRUSADER, "axe") G.targeting = true refuse("feitico na mao", "cursor") eq(#G.picks, 0, "nao clica em nada")
reset() pick(CRUSADER, "axe") put(0, 2, nil) bags() eq(state(), "sem_material", "sem material") refuse("sem material", "Large Brilliant Shard")
reset() pick(CRUSADER, "axe") valid = false refuse("lugar invalido", "saiu")
reset() pick(CRUSADER, "axe") local craft = C_TradeSkillUI.CraftEnchant C_TradeSkillUI.CraftEnchant = nil eq(state(), "sem_api", "sem api") refuse("sem api") C_TradeSkillUI.CraftEnchant = craft

-- falhou, interrompido, nem comecou
reset() pick(CRUSADER, "axe") A.Press() g = start(CRUSADER) T.fire("UI_ERROR_MESSAGE", 1, "Interrupted") T.fire("UNIT_SPELLCAST_INTERRUPTED", "player", g, CRUSADER)
eq(state(), "pronta", "volta a pronta") ok(text("Interrupted"), "motivo do jogo") eq(#applied, 0, "nada contado") eq(shop[CRUSADER], 2, "lista intacta")
reset() pick(CRUSADER, "axe") A.Press() T.fire("UNIT_SPELLCAST_FAILED", "player", "f", CRUSADER) T.fire("UI_ERROR_MESSAGE", 1, "Not now") T.advance(0.4) ok(text("Not now"), "motivo que chega depois")
eq(A.Press(), true, "pode tentar de novo: nada entra em lista de ignorados")
reset() pick(CRUSADER, "axe") A.Press() T.advance(2.1) eq(state(), "pronta", "2 s sem comecar") ok(text("não lançou"), "avisa")
g = start(CRUSADER) success(CRUSADER, g) T.advance(2) eq(#applied, 0, "feitico posterior nao conta") eq(shop[CRUSADER], 2, "lista intacta")
reset() pick(CRUSADER, "axe") A.Press() start(CRUSADER) T.advance(20) eq(state(), "pronta", "sem evento de fim: solta o botao")
T.fire("UNIT_SPELLCAST_START", T.SECRET, "x", T.SECRET) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", T.SECRET, T.SECRET)

-- segunda maneira
reset() pick(CRUSADER, "axe") G.fail = function(_, _, _, loc) return loc ~= nil end G.onCraft = function() G.targeting = true end
eq(A.Press(), true, "segunda maneira") eq(#G.crafts, 2, "uma vez cada") eq(#G.picks, 1, "clica na peca") eq(G.picks[1][2], 3, "certa") eq(state(), "lancando", "segue")
reset() pick(CRUSADER, "axe") G.fail = function(_, _, _, loc) return loc ~= nil end G.onCraft = function() G.targeting = true end G.stuck = true
eq(A.Press(), false, "cursor preso") ok(text("aperte Esc"), "ensina a sair") eq(state(), "pronta", "nada pendente")
reset() pick(CRUSADER, "axe") G.fail = function() return true end eq(A.Press(), false, "recusa as duas") eq(#G.crafts, 2, "nao insiste") eq(#G.picks, 0, "nao pega o item")

-- varias vezes, plano
reset() put(0, 4, 501, { guid = "axe2" }) bags() pick(FIERY, "axe") A.SetRepeat(3) eq(A.Left(), 3, "vezes") eq(A.SetRepeat(500), 99, "teto") eq(A.SetRepeat("x"), 1, "lixo") A.SetRepeat(3)
A.Press() g = start(FIERY) success(FIERY, g) T.advance(1.1) eq(A.Left(), 2, "faltam 2") eq(#G.crafts, 1, "um clique, um lancamento") ok(text("ainda não apareceu"), "bolsa nao mostrou mudanca")
A.Press() eq(#G.crafts, 2, "mesmo item de novo")
reset() put(0, 4, 501, { guid = "axe2" }) bags() local two = A.Targets(FIERY, "bolsas")
ok(A.PlanAdd(FIERY, two[1]), "plano 1") ok(A.PlanAdd(CRUSADER, two[2]), "plano 2") eq(A.PlanAdd(CHEST, two[1]), false, "nao serve") eq(A.PlanAdd(nil, two[1]), false, "lixo")
A.Press() g = start(FIERY) success(FIERY, g) T.advance(1.1) eq(A.Plan()[1].done, true, "passo feito")
A.Press() eq(G.crafts[2][1], CRUSADER, "passo 2") eq(G.crafts[2][4].slot, 4, "outro item") g = start(CRUSADER) success(CRUSADER, g) T.advance(1.1) eq(A.Plan()[2].done, true, "fim") A.PlanClear() eq(#A.Plan(), 0, "limpa")
reset() put(0, 4, 501, { guid = "axe2" }) bags() two = A.Targets(FIERY, "bolsas") A.PlanAdd(FIERY, two[1]) A.PlanAdd(FIERY, two[2]) put(0, 3, nil)
A.Press() eq(#G.crafts, 0, "item do plano sumiu: para") A.Press() eq(G.crafts[1][4].slot, 4, "o seguinte vai no outro clique")

-------------------------------------------------------------------------------
-- Substituir encantamento em item meu
-------------------------------------------------------------------------------
local function enchanted() reset() T.bags[0][3].hyperlink = gear(501, 1900) bags() pick(FIERY, "axe") end
enchanted() eq(A.Press(), false, "primeiro clique so pergunta") eq(state(), "substituir", "estado") ok(text("Substituir encantamento atual?"), "texto") eq(#G.crafts, 0, "nada lancado")
T.advance(0.2) A.Press() eq(#G.crafts, 0, "clique duplo nao confirma") T.advance(0.5) eq(A.Press(), true, "segundo clique lanca") eq(#G.crafts, 1, "um")
ask("REPLACE_ENCHANT", "Crusader") T.advance(0.1) eq(P.api, 1, "responde sim uma vez") eq(P.which, nil, "a caixa some") eq(P.bad, nil, "nunca fora do aviso")
ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.api, 1, "nao responde duas vezes")
T.advance(10) enchanted() A.Press() ok(text("Substituir Crusader?"), "aprendeu o nome") T.advance(5.2) eq(state(), "pronta", "passou do prazo") A.Press() eq(#G.crafts, 0, "volta a perguntar")
-- mudou a peca entre os dois cliques
enchanted() A.Press() T.advance(1) T.bags[0][3].hyperlink = gear(501, 803) A.Press() eq(#G.crafts, 0, "outro encanto na peca: pergunta de novo")
-- opcao desligada
enchanted() db.confirmReplace = false eq(A.Press(), true, "sem pergunta") ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.api, 1, "responde") db.confirmReplace = true
-- autoConfirm desligado, tipo errado, velho, encanto que nao conheciamos, manual
enchanted() A.Press() T.advance(1) A.Press() db.autoConfirm = false ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "opcao desligada") db.autoConfirm = true
enchanted() A.Press() T.advance(1) A.Press() ask("TRADE_REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "pergunta da troca nao e nossa")
enchanted() A.Press() T.advance(1) A.Press() start(FIERY) G.casting = nil T.advance(8.5) ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "velho demais")
reset() pick(CRUSADER, "axe") A.Press() ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "nao sabiamos do encanto: decide o jogador")
T.advance(10) eq(state(), "lancando", "espera a resposta dele") P.which = nil T.advance(1) g = start(CRUSADER) success(CRUSADER, g) T.advance(1.1) eq(#applied, 1, "respondeu e contou")
reset() ask("REPLACE_ENCHANT") ask("TRADE_REPLACE_ENCHANT") ask("REPLACE_TRADESKILL_ENCHANT") T.advance(1) eq(P.yes + P.api, 0, "encanto manual: nunca")
enchanted() A.Press() T.advance(1) A.Press() T.bags[0][3] = nil put(0, 3, 501, { guid = "outro", link = gear(501, 1900) }) ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "a peca do lugar e outra")
-- a pergunta da janela de Encantamento (a que o jogo usa ao reencantar)
enchanted() A.Press() T.advance(1) A.Press() ask("REPLACE_TRADESKILL_ENCHANT") T.advance(0.1) eq(P.api, 1, "responde no aviso") eq(P.which, nil, "sem caixa na tela")
-- dali em diante, a mesma receita na mesma peca: um clique por lancamento
g = start(FIERY) success(FIERY, g) T.bags[0][3].hyperlink = gear(501, 803) bags() T.advance(1.1) eq(#applied, 1, "encantou")
for i = 1, 3 do
    local n = #G.crafts eq(A.Press(), true, "um clique so") eq(#G.crafts, n + 1, "lancou") ask("REPLACE_TRADESKILL_ENCHANT", "Fiery") T.advance(0.1)
    eq(P.api, i + 1, "respondeu") g = start(FIERY) success(FIERY, g) T.advance(1.1) eq(#applied, i + 1, "contou")
end
eq(P.bad, nil, "nada bloqueado")
-- outra peca com o encanto que esta receita faz: tambem nao pergunta; encanto diferente pergunta
reset() T.bags[0][3].hyperlink = gear(501, 803) bags() pick(FIERY, "axe") eq(A.Press(), true, "mesmo encanto: direto")
reset() T.bags[0][3].hyperlink = gear(501, 803) bags() pick(CRUSADER, "axe") eq(A.Press(), false, "perderia outro encanto: pergunta")
-- mesma peca ja com o encanto e id ainda nao aprendido: pergunta so na primeira vez
NS.Char().apply.made = {} reset() put(0, 3, 501, { guid = "novo", link = gear(501, 803) }) bags() pick(FIERY, "novo") eq(A.Press(), false, "primeira vez") T.advance(1) A.Press() g = start(FIERY) success(FIERY, g) T.advance(1.1) eq(A.Press(), true, "depois, direto")
-- o jogo recusa a resposta: a caixa fica, a tela explica, e nunca mais tentamos nem perguntamos em dobro
enchanted() P.bad, P.refuse = nil, true A.Press() T.advance(1) A.Press() ask("REPLACE_TRADESKILL_ENCHANT") T.advance(0.1)
eq(P.bad, 1, "tentou uma vez") eq(P.which, "REPLACE_TRADESKILL_ENCHANT", "a caixa fica") eq(state(), "lancando", "espera") ok(text("confirme a pergunta do jogo"), "explica")
T.advance(5) eq(state(), "lancando", "segue esperando o jogador") P.which = nil g = start(FIERY) success(FIERY, g) T.advance(1.1) eq(#applied, 1, "respondeu e contou")
NS.Char().apply.made = {} enchanted() eq(A.Press(), true, "o jogo ja pergunta: nos nao") ask("REPLACE_TRADESKILL_ENCHANT") T.advance(0.1) eq(P.bad, 1, "nao tenta de novo") eq(P.which, "REPLACE_TRADESKILL_ENCHANT", "do jogador")
P.refuse, P.bad, db.askBlocked = nil, nil, "" NS.Char().apply.made = {}
T.fire("REPLACE_ENCHANT", T.SECRET, T.SECRET)

-------------------------------------------------------------------------------
-- Peca do cliente
-------------------------------------------------------------------------------
local function trade(link, extra)
    reset() W = {} T.fire("TRADE_SHOW")
    if link then
        W[7] = { link = link, name = "Axe", enchant = extra } T.fire("TRADE_TARGET_ITEM_CHANGED", 7) T.advance(0.6)
    end
end
local function shut() W = {} T.fire("TRADE_CLOSED") T.advance(4) end
order.items[CRUSADER] = { want = 1, done = 0 }
eq(A.OnTrade(CRUSADER), false, "sem troca")
trade() eq(A.OnTrade(CRUSADER), false, "quadro vazio") ok(printed("quadro de baixo"), "pede o item") shut()
trade(gear(501)) eq(A.OnTrade(CRUSADER), true, "lanca") eq(#G.crafts, 1, "uma vez") eq(G.crafts[1][4], nil, "sem lugar: vai no quadro 7") eq(A.OnTrade(CRUSADER), false, "clique repetido") eq(#G.crafts, 1, "segue um")
g = start(CRUSADER) success(CRUSADER, g) eq(Trade.State().casts[CRUSADER], 1, "contado uma vez (Trade e Apply ouvem o mesmo evento)") eq(applied[1], "troca" .. CRUSADER, "sinal") eq(#done, 0, "so vale ao concluir")
T.fire("TRADE_ACCEPT_UPDATE", 1, 1) W = {} T.fire("TRADE_CLOSED") T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_CANCELLED) T.advance(4) eq(#done, 0, "cancelou: pedido nao feito")
trade(gear(501)) A.OnTrade(CRUSADER) g = start(CRUSADER) success(CRUSADER, g) T.fire("TRADE_ACCEPT_UPDATE", 1, 1) T.fire("TRADE_CLOSED") T.advance(0.5) T.fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE) eq(#done, 1, "concluiu: feito uma vez")
-- clique no quadro quando o feitico fica na mao
trade(gear(501)) G.onCraft = function() G.targeting = true end eq(A.OnTrade(CRUSADER), true, "com alvo") eq(G.clicks, 1, "clica o quadro 7") shut()
trade(gear(501)) G.onCraft = function() G.targeting = true end G.stuck = true eq(A.OnTrade(CRUSADER), false, "nao deu") ok(printed("clique você mesmo"), "ensina") eq(state() ~= "lancando", true, "nada pendente") shut()
local slotButton = TradeRecipientItem7ItemButton TradeRecipientItem7ItemButton = nil
trade(gear(501)) G.onCraft = function() G.targeting = true end eq(A.OnTrade(CRUSADER), false, "sem o botao do jogo") ok(printed("clique você mesmo"), "ensina tambem") shut()
function ClickTargetTradeButton(i) G.api7 = i G.targeting = false end
trade(gear(501)) G.onCraft = function() G.targeting = true end eq(A.OnTrade(CRUSADER), true, "pela funcao do jogo") eq(G.api7, 7, "quadro 7") shut()
TradeRecipientItem7ItemButton = slotButton
-- peca trocada entre a barra e o clique
trade(gear(501)) W[7] = { link = gear(505), name = "Great Axe" } eq(A.OnTrade(CRUSADER), false, "trocou sem evento: a leitura na hora ve") eq(#G.crafts, 0, "nada lancado") ok(printed("acabou de mudar"), "avisa")
eq(A.OnTrade(CRUSADER), false, "logo depois ainda nao") T.advance(0.6) eq(A.OnTrade(CRUSADER), true, "conferiu e clicou") shut()
trade(gear(501)) A.OnTrade(CRUSADER) g = start(CRUSADER) W[7] = { link = gear(505), name = "Great Axe" } T.fire("TRADE_TARGET_ITEM_CHANGED", 7) success(CRUSADER, g) eq(next(Trade.State().casts), nil, "trocou durante o lancamento: nao conta") eq(#applied, 0, "sem sinal") shut()
-- recusas
trade(gear(501)) T.combat = true eq(A.OnTrade(CRUSADER), false, "combate") eq(#G.crafts, 0, "nada em combate") T.combat = false shut()
trade(gear(502)) eq(A.OnTrade(CRUSADER), false, "nao serve") ok(printed("não serve"), "diz") shut()
trade(gear(501)) NS.Prof.SetLimit(CRUSADER, 0) eq(A.OnTrade(CRUSADER), false, "desligado") ok(printed("desligado para clientes"), "diz") NS.Prof.SetLimit(CRUSADER, nil) shut()
trade(gear(501)) order.got = {} local r, why = A.OnTrade(CRUSADER) eq(r, false, "falta dele") eq(why, "falta_cliente", "motivo") eq(announced[1], "barMissing", "avisa o cliente") eq(#G.crafts, 0, "nada lancado") order.got = { [SHARD] = 40, [DUST] = 40 }
put(0, 2, nil) bags() r, why = A.OnTrade(CRUSADER) eq(why, "falta_bolsa", "falta minha") ok(printed("Falta na sua bolsa"), "lista local") eq(#announced, 1, "o cliente nao recebe nada") shut()
trade(gear(501)) G.speed = 7 eq(A.OnTrade(CRUSADER), false, "andando") shut()
trade() W[7] = { link = T.SECRET, name = T.SECRET } T.fire("TRADE_TARGET_ITEM_CHANGED", 7) T.advance(6) eq(A.OnTrade(CRUSADER), false, "peca ilegivel: nao arrisca") eq(#G.crafts, 0, "nada") shut()
trade() W[7] = { name = "Axe" } T.fire("TRADE_TARGET_ITEM_CHANGED", 7) T.advance(0.7) eq(A.OnTrade(CRUSADER), false, "lendo") T.advance(5) eq(A.OnTrade(CRUSADER), true, "so com o nome: deixa") shut()
-- CraftEnchant da erro: proximo clique abre a janela antes
trade(gear(501)) G.fail = function() return true end eq(A.OnTrade(CRUSADER), false, "erro") ok(printed("abra a janela de Encantamento"), "ensina") eq(#G.opens, 0, "ainda nao abriu") G.fail = nil
eq(A.OnTrade(CRUSADER), true, "segundo clique") eq(G.opens[1], 333, "abriu antes") shut()
-- substituir na troca
trade(gear(501, 1900)) eq(A.OnTrade(FIERY), false, "primeiro clique pergunta") eq(A.Armed().kind, "troca", "armado") ok(A.Armed().text:find("Substituir"), "texto") eq(#G.crafts, 0, "nada")
T.advance(0.7) eq(A.OnTrade(CRUSADER), false, "outro encanto: pergunta de novo") T.advance(0.7) eq(A.OnTrade(CRUSADER), true, "confirmado")
ask("REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "pergunta de item proprio nao vale aqui") P.which = nil
ask("TRADE_REPLACE_ENCHANT") T.advance(0.1) eq(P.api, 1, "responde a da troca") shut()
trade(gear(501, 1900)) A.OnTrade(FIERY) T.advance(0.7) A.OnTrade(FIERY) W[7] = { link = gear(505, 1900), name = "Great Axe" } ask("TRADE_REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "o cliente trocou a peca: nao confirma") shut()
trade(gear(501)) A.OnTrade(FIERY) ask("TRADE_REPLACE_ENCHANT") T.advance(0.1) eq(P.yes + P.api, 0, "encanto que nao vimos: decide o jogador") shut()
db.confirmTrade = false trade(gear(501, 1900)) eq(A.OnTrade(FIERY), true, "sem pergunta") ask("TRADE_REPLACE_ENCHANT") T.advance(0.1) eq(P.api, 1, "responde") db.confirmTrade = true shut()
-- encanto manual na peca do cliente
trade(gear(501, 1900)) ask("TRADE_REPLACE_ENCHANT") T.advance(1) eq(P.yes + P.api, 0, "manual na troca: nunca") shut()
-- item meu com a troca aberta
trade(gear(501)) pick(CRUSADER, "axe") A.Press() eq(#G.crafts, 0, "poderia cair na peca do cliente") ok(text("feche a troca"), "diz") W[7] = nil T.fire("TRADE_TARGET_ITEM_CHANGED", 7) A.Press() eq(#G.crafts, 1, "sem peca no quadro 7 pode")
g = start(CRUSADER) success(CRUSADER, g) T.advance(1.1) eq(noted[#noted].k, "meuitem", "anota no pedido") eq(next(Trade.State().casts), nil, "nao e do cliente") shut()
-- fecha antes de comecar
trade(gear(501)) A.OnTrade(CRUSADER) shut() eq(state() ~= "lancando", true, "troca fechada solta o botao")
Trade.Fake("INVTYPE_WEAPON") eq(A.OnTrade(CRUSADER), false, "troca de teste nao lanca") Trade.Fake(nil)

-------------------------------------------------------------------------------
-- Receitas, dica, janela do jogo
-------------------------------------------------------------------------------
reset() info[FIERY] = { relativeDifficulty = 3, canSkillUp = false } info[CRUSADER] = { relativeDifficulty = 0, canSkillUp = true } T.fire("TRADE_SKILL_SHOW")
local function recipe(f, id) for _, x in ipairs(A.Recipes(f)) do if x.id == id then return x end end end
eq(recipe(nil, FIERY).diff, 4, "cinza") eq(recipe(nil, CRUSADER).diff, 1, "laranja") eq(recipe(nil, CRUSADER).skillUp, true, "sobe") eq(recipe(nil, CRUSADER).craftable, 25, "da pra 25")
eq(recipe({ diff = { true, true, true, false } }, FIERY), nil, "filtro de cor") put(0, 2, nil) bags() eq(recipe({ onlyMats = true }, CRUSADER), nil, "so com material")
info[FIERY] = nil eq(recipe(nil, FIERY).diff, 4, "vale a ultima lida") eq(recipe(nil, FIERY).diffOld, true, "marcada como velha") eq(recipe(nil, CHEST).diff, nil, "salvo estragado")
pick(FIERY, "axe") ok(text("não sobe mais a perícia"), "avisa cinza")
C_TooltipInfo = { GetBagItem = function() return { lines = { { type = 0, leftText = "Axe" }, { type = 15, leftText = "Enchanted: Icy Chill" } } } end, GetHyperlink = function() return T.SECRET end }
Enum.TooltipDataLineType = { ItemEnchantmentPermanent = 15 }
eq(A.CurrentEnchant(gear(501, 803), { where = "bolsa", bag = 0, slot = 3 }), "Icy Chill", "nome pela dica") eq(A.CurrentEnchant(gear(501, 803)), "Icy Chill", "e guarda o nome")
eq(A.CurrentEnchant(gear(501)), nil, "sem encanto") eq(A.CurrentEnchant(T.SECRET), nil, "segredo") eq(A.CurrentEnchant(nil), nil, "nil") C_TooltipInfo = nil
T.fire("TRADE_SKILL_CLOSE") G.line = nil G.opens = {} eq(A.OpenGame(), true, "abre a janela do jogo") eq(G.opens[1], 333, "333") G.line = 333 T.fire("TRADE_SKILL_SHOW")
T.combat = true eq(A.CloseGame(), false, "em combate nao fecha") eq((A.OpenGame()), false, "nem abre") T.combat = false eq(A.CloseGame(), true, "fecha a que abrimos") eq(G.closes, 1, "uma vez") eq(A.CloseGame(), false, "a do jogador fica")
pages = {} db.openWith = true NS.Emit("PROFISSAO", true) eq(pages[1], "encantar", "abre junto") db.openWith = false NS.Emit("PROFISSAO", true) eq(#pages, 1, "opcao desligada")
NS.DB().ui.lang = "en" NS.Emit("IDIOMA", "en") eq(b:GetText(), "Enchant", "ingles") NS.DB().ui.lang = "pt"

T.done("t_apply")
