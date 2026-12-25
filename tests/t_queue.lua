-- DE/Queue.lua: a fila, o botao seguro, o lancamento, o resultado e o diario.
-- "G" imita o jogo: age no botao em uma das duas fases, trava a peca, lanca,
-- abre o saque. G.casts guarda o que foi mesmo desencantado.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

-------------------------------------------------------------------------------
-- APIs que o mock nao tem
-------------------------------------------------------------------------------
local guidOn = true
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) return { bag = bag, slot = slot } end
C_Item.GetItemGUID = function(loc)
    local s = T.bags[loc.bag] and T.bags[loc.bag][loc.slot]
    return guidOn and s and s.guid or nil
end
local knows = true
function IsPlayerSpell(id) return id == 13262 and knows end
local bestLink = T.item(900, { name = "Best", quality = 4, classID = 4, ilvl = 99, equipLoc = "INVTYPE_CHEST" })
function GetInventoryItemLink() return bestLink end
local inSet = {}
C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
    local s = T.bags[bag] and T.bags[bag][slot]
    return s ~= nil and inSet[s.tag or s.guid] == true
end
SOUNDKIT = { TELL_MESSAGE = 3081 }
SPELL_FAILED_CANT_BE_DISENCHANTED = "Item cannot be disenchanted"
SPELL_FAILED_CANT_BE_DISENCHANTED_SKILL = "Your skill is not high enough"
SPELL_FAILED_LOW_CASTLEVEL = "Skill not high enough"
local instance = false
function IsInInstance() return instance end

local G = { acts = "up", casts = {}, n = 0, loot = {}, press = 0, speed = 0 }
function UnitCastingInfo(unit) if unit == "player" and G.casting then return "Disenchant" end end
function UnitChannelInfo() return G.channel end
function GetUnitSpeed() return G.speed end
function GetCursorInfo() return G.cursor end
function SpellIsTargeting() return G.targeting or false end
LootFrame = T.mock("LootFrame") LootFrame._shown = false
function GetNumLootItems() return #G.loot end
function GetLootSlotLink(i) if G.loot[i].fail then error("saque") end return G.loot[i].link end
function GetLootSlotInfo(i) return 1, "x", G.loot[i].qty, nil, 1 end

local MATS = { 16204, 16203, 14344, 10940, 10938 }
T.item(16204, { name = "Illusion Dust", quality = 1, classID = 7, stack = 20 }) T.item(16203, { name = "Greater Eternal Essence", quality = 2, classID = 7, stack = 10 })
T.item(14344, { name = "Large Brilliant Shard", quality = 3, classID = 7, stack = 20 })
T.item(10940, { name = "Strange Dust", quality = 1, classID = 7, stack = 20 }) T.item(10938, { name = "Lesser Magic Essence", quality = 2, classID = 7, stack = 10 })
T.item(4000, { name = "Linen", quality = 1, classID = 7 })

local FILES = { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Sound.lua", "Prices.lua", "Bags.lua", "Prof.lua",
    "DE/Value.lua", "DE/Learn.lua", "DE/Guard.lua", "DE/Queue.lua" }
EncantadorDB = { fila = { on = 3, order = {}, snooze = "x" } }
EncantadorCharDB = { filaChar = { paused = "x", log = 5, total = { n = "x", mats = 3 }, skip = "y" } }
local NS, Q, Guard, btn, holder, bought, consumed, signals

local function start(initial)
    NS = T.load(base, FILES)
    Q, Guard, btn = NS.Queue, NS.Guard, _G.EncantadorDEButton
    bought, consumed, signals = {}, {}, 0
    NS.Scan = { Bought = function(e) return bought[e.guid or e.link] end, Consumed = function(p) consumed[#consumed + 1] = p end }
    NS.Listen("FILA", function() signals = signals + 1 end)
    T.fire("PLAYER_ENTERING_WORLD", initial and true or false, not initial)
    for id, price in pairs({ [16204] = 2400, [16203] = 30000, [14344] = 19000, [10940] = 100, [10938] = 100 }) do NS.Prices.SetManual(id, price) end
    holder = CreateFrame("Frame")
    ok(Q.Button(holder) == btn, "um botao so")
    T.advance(1)
end
start(true)
eq(NS.DB().fila.on, true, "opcao torta: padrao") eq(NS.DB().fila.order, "seguro", "ordem padrao") eq(Q.IsPaused(), false, "pausa torta") eq(#Q.Log(), 0, "diario torto")
eq(btn:GetAttribute("type"), nil, "nasce desarmado") eq(btn._template, "SecureActionButtonTemplate", "botao seguro")

-------------------------------------------------------------------------------
-- O jogo de mentira
-------------------------------------------------------------------------------
local nextID = 1000
local function kind(def)
    nextID = nextID + 1
    def = def or {}
    def.quality, def.classID, def.ilvl = def.quality or 2, def.classID or 4, def.ilvl or 60
    def.equipLoc, def.subclassID, def.bind = def.equipLoc or "INVTYPE_CHEST", 1, 2
    T.item(nextID, def)
    return nextID
end
local guidN = 0
local function put(bag, slot, id, opt)
    opt = opt or {}
    if opt.bound == nil then opt.bound = true end
    T.put(bag, slot, id, opt)
    guidN = guidN + 1
    T.bags[bag][slot].guid = opt.guid or ("Item-" .. guidN)
    T.bags[bag][slot].tag = opt.tag
    return T.bags[bag][slot].guid
end
local function bagsChanged() T.fire("BAG_UPDATE", 0) T.fire("BAG_UPDATE_DELAYED") end
local function settle(sec) bagsChanged() T.advance(sec or 1) end
local function where(guid)
    for bag, slots in pairs(T.bags) do for slot, s in pairs(slots) do if s.guid == guid then return bag, slot end end end
end
local function unarmed(name)
    for _, a in ipairs({ "type", "spell", "unit", "target-bag", "target-slot", "macrotext" }) do eq(btn:GetAttribute(a), nil, name .. ": " .. a) end
end

-- o jogo usa os atributos do botao
function G.Act()
    if btn:GetAttribute("type") ~= "spell" or btn:GetAttribute("spell") ~= 13262 or G.dead then return end
    local bag, slot = btn:GetAttribute("target-bag"), btn:GetAttribute("target-slot")
    local item = T.bags[bag] and T.bags[bag][slot]
    G.n = G.n + 1
    local id = "Cast-" .. G.n
    if G.casting or not item or item.isLocked then T.fire("UNIT_SPELLCAST_FAILED", "player", id, 13262) return end
    if G.refuse then
        T.fire("UI_ERROR_MESSAGE", 50, G.refuse)
        T.fire("UNIT_SPELLCAST_FAILED", "player", id, 13262)
        return
    end
    G.casts[#G.casts + 1] = { guid = item.guid, press = G.press, id = item.itemID }
    G.casting = { id = id, bag = bag, slot = slot, item = item }
    item.isLocked = true
    if G.silent then return end
    T.fire("UNIT_SPELLCAST_SENT", "player", "", G.secret and T.SECRET or id, G.secret and T.SECRET or 13262)
    T.fire("UNIT_SPELLCAST_START", "player", G.secret and T.SECRET or id, G.secret and T.SECRET or 13262)
end
local function phase(down, mouse)
    if down then G.press = G.press + 1 end
    btn._scripts.PreClick(btn, mouse or "LeftButton", down)
    G.armed = btn:GetAttribute("type") ~= nil
    G.target = { btn:GetAttribute("target-bag"), btn:GetAttribute("target-slot") }
    if (G.acts == "down") == down then G.Act() end
    btn._scripts.PostClick(btn, mouse or "LeftButton", down)
    if not T.combat then eq(btn:GetAttribute("type"), nil, "(l) PostClick sempre desarma") end
    return G.armed
end
local function click(hold)
    phase(true)
    if hold then T.advance(hold) end
    return phase(false)
end
local function lootLink(id) return "|Hitem:" .. id .. "::::::::60|h[x]|h" end
local function addMat(id, qty)
    for _, s in pairs(T.bags[4] or {}) do if s.itemID == id then s.stackCount = s.stackCount + qty return end end
    for slot = 1, 16 do if not (T.bags[4] and T.bags[4][slot]) then T.put(4, slot, id, { count = qty }) return end end
end
local function destroy()
    local c = G.done
    for bag, slots in pairs(T.bags) do for slot, s in pairs(slots) do if s == c.item then T.bags[bag][slot] = nil end end end
end
-- termina o lancamento; saque = lista de { id, qtd } (nil: nao abre janela)
local function succeed()
    G.done, G.casting = G.casting, nil
    T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", G.secret and T.SECRET or G.done.id, G.secret and T.SECRET or 13262)
end
local function openLoot(slots)
    G.loot = {}
    for i, s in ipairs(slots) do G.loot[i] = { link = s[1] and lootLink(s[1]), qty = s[2], fail = s.fail } end
    LootFrame._shown = true
    T.fire("LOOT_READY") T.fire("LOOT_OPENED")
end
local function closeLoot() LootFrame._shown = false G.loot = {} T.fire("LOOT_CLOSED") end
local function finish(id, qty)
    T.advance(3)
    succeed()
    openLoot({ { id or 16204, qty or 1 } })
    destroy() addMat(id or 16204, qty or 1) closeLoot() bagsChanged()
    T.advance(1)
end
local function clean()
    if G.casting then T.fire("UNIT_SPELLCAST_FAILED", "player", G.casting.id, 13262) end
    G.casting, G.speed, G.cursor, G.targeting, G.channel, G.refuse, G.acts, G.silent, G.secret, G.dead = nil, 0, nil, false, nil, nil, "up", nil, nil, nil
    G.loot, G.casts, LootFrame._shown = {}, {}, false
    T.bags, inSet, bought, consumed, guidOn, knows, T.combat, btn._shown = {}, {}, {}, {}, true, true, false, true
    NS.DB().fila, NS.DB().guard = nil, nil
    NS.Defaults("fila", { on = true, auto = false, snooze = 5, order = "seguro", chat = true })
    NS.Defaults("guard", {})
    NS.Guard.Clear("skip")
    Q.Resume()
    settle(8)
end
local function text() return (select(2, Q.State())) end
local function state() return (Q.State()) end

-------------------------------------------------------------------------------
-- A lista
-------------------------------------------------------------------------------
clean()
eq(state(), "vazia", "bolsa vazia") eq(Q.Current(), nil, "sem proposta") eq(#Q.List(), 0, "lista vazia")
local green, green2, blue, epic, cheap = kind({ name = "Verde" }), kind({ name = "Verde2" }), kind({ name = "Azul", quality = 3 }), kind({ name = "Epico", quality = 4, ilvl = 52 }), kind({ name = "Barato", ilvl = 10 })
local gGreen, gBlue, gCheap = put(0, 1, green), put(0, 2, blue), put(0, 3, cheap)
put(0, 4, 4000) put(0, 5, kind({ name = "Branco", quality = 1 })) local gEpic = put(0, 6, epic)
signals = 0 settle()
eq(#Q.List(), 3, "tres na fila") eq(state(), "pronta", "pronta") ok(signals >= 1 and signals <= 2, "sinal FILA")
eq(Q.List()[1].entry.guid, gCheap, "seguro: verde barato primeiro") eq(Q.List()[2].entry.guid, gGreen, "depois o outro verde") eq(Q.List()[3].entry.guid, gBlue, "azul por ultimo")
eq(Q.Current().entry.guid, gCheap, "propoe o primeiro")
eq(#Q.Out(), 1, "so o epico fora (branco e linho nem aparecem)") eq(Q.Out()[1].entry.guid, gEpic, "epico") eq(Q.Out()[1].reason, "qualidade_desligada", "motivo") ok(#Q.Out()[1].text > 5, "texto")
signals = 0 settle() eq(signals, 0, "nada mudou: sem sinal")
local item = Q.List()[2]
eq(item.confirm, false, "sem confirmacao") eq(item.expected.net, 12017, "valor") eq(item.verdict.best, "de", "melhor uso") eq(item.uncertain, false, "certeza") eq(item.bought, nil, "nao comprado") eq(item.info.bound, true, "copia com bound")
eq(NS.ItemInfo(T.items[green].link).bound, nil, "a tabela do Core continua limpa")
local net, unpriced = Q.Value() ok(net > 12017, "soma") eq(unpriced, 0, "tudo com preco")
bought[gBlue] = 500 NS.Emit("COMPRAS_DE") T.advance(0.5) eq(select(2, Q.Count()).bought, 0, "vinculada nunca e a comprada")
T.bags[0][2].isBound = false settle()
eq(Q.List()[1].entry.guid, gBlue, "comprado primeiro") local n, by = Q.Count() eq(n, 3, "3") eq(by.bought, 1, "1 comprado") eq(Q.Current().entry.guid, gCheap, "a proposta nao pula")
bought = {} T.bags[0][2].isBound = true settle()
NS.DB().fila.order = "bolsa" NS.Emit("OPCAO", "fila", "order") T.advance(0.5) eq(Q.List()[1].entry.guid, gGreen, "ordem da bolsa") eq(Q.List()[3].entry.guid, gCheap, "bolsa 3")
NS.DB().fila.order = "valor" NS.Emit("OPCAO", "fila", "order") T.advance(0.5) eq(Q.List()[1].entry.guid, gBlue, "maior valor") eq(Q.List()[3].entry.guid, gCheap, "menor valor")
NS.DB().guard.q4 = true NS.Emit("OPCAO", "guard", "q4") eq(Q.List()[4].entry.guid, gEpic, "o que confirma vai por ultimo, em qualquer ordem") eq(Q.List()[4].confirm, true, "confirm")
NS.DB().fila.order = "seguro"
eq(Q.Select(gBlue), true, "escolher") eq(Q.Current().entry.guid, gBlue, "escolhido") settle() eq(Q.Current().entry.guid, gBlue, "escolha fica") eq(Q.Select("zzz"), false, "guid que nao esta")
-- item ainda carregando
local late = kind({ name = "Tarde", unloaded = true }) put(0, 7, late) settle()
eq(#Q.List(), 4, "o que carrega nao entra") eq(Q.Out()[1].reason, "carregando", "mas aparece fora, com motivo")
T.bags = {} put(0, 7, late) settle() eq(state(), "vazia", "so um carregando") ok(text():find("carregando 1", 1, true), "conta os que carregam")
T.items[late].unloaded = nil T.fire("GET_ITEM_INFO_RECEIVED", late, true) T.advance(0.5) eq(#Q.List(), 1, "carregou: entrou") eq(state(), "pronta", "pronta")
-- bolsa de reagentes nunca entra
local slotsOf = C_Container.GetContainerNumSlots
C_Container.GetContainerNumSlots = function(bag) if bag == 5 then return 10 end return slotsOf(bag) end
T.bags = {} put(5, 1, green) settle() eq(#Q.List() + #Q.Out(), 0, "bolsa de reagentes fica de fora") C_Container.GetContainerNumSlots = slotsOf
-- sem a magia
T.bags = {} put(0, 1, green) knows = false settle() eq(state(), "sem_magia", "sem magia") eq(#Q.List(), 0, "lista vazia") click() eq(#G.casts, 0, "nada") knows = true
-- Guard com erro nunca vira ok
local keepCheck = Guard.Check
Guard.Check = function() error("quebrou") end settle() eq(#Q.List(), 0, "erro no Guard: fora") eq(Q.Out()[1].reason, "erro", "motivo erro")
Guard.Check = function() return "sei la" end settle() eq(#Q.List(), 0, "veredito estranho: fora") Guard.Check = keepCheck T.errors = {}

-------------------------------------------------------------------------------
-- Um desencante inteiro
-------------------------------------------------------------------------------
for _, acts in ipairs({ "up", "down" }) do
    clean() G.acts = acts
    local a, b = put(0, 1, green, { bound = false }), put(0, 2, green2) settle()
    bought[a] = 3000 NS.Emit("COMPRAS_DE") T.advance(1)
    T.printed = {} local sounds = T.sounds
    local first = Q.Current().entry.guid eq(first, a, "proposta")
    phase(true) eq(G.armed, true, "desce: arma") eq(G.target[1], 0, "bolsa") eq(G.target[2], 1, "espaco")
    eq(phase(false), acts == "up", "(c) sobe: arma so se nada foi lancado (" .. acts .. ")")
    eq(#G.casts, 1, "um lancamento") eq(G.casts[1].guid, a, "a peca certa") eq(state(), "lancando", "lancando")
    T.advance(1) eq(click(), false, "lancando: ignora") eq(#G.casts, 1, "nada mais")
    local samples = NS.Learn.Samples(2, 4, 60)
    finish(16204, 2)
    eq(NS.Learn.Samples(2, 4, 60), samples + 1, "aprendeu") local row = Q.Log(1)[1]
    eq(row.mats[16204], 2, "diario: material") eq(row.id, green, "diario: item") eq(row.worth, 4560, "2 x 24s menos 5%") eq(row.cost, 3000, "custo") eq(row.profit, 1560, "lucro")
    eq(#consumed, 1, "avisa a compra") eq(consumed[1].guid, a, "da peca certa")
    ok(T.printed[#T.printed]:find("2x Illusion Dust", 1, true), "linha no chat") eq(T.sounds, sounds, "ainda tem peca: sem som")
    eq(Q.Current().entry.guid, b, "propoe a outra") eq(state(), "pronta", "pronta")
    click() finish() eq(#G.casts, 2, "a segunda") eq(state(), "vazia", "acabou") eq(T.sounds, sounds + 1, "som quando esvazia")
end
eq(Q.Totals("tudo").n, 4, "total") eq(Q.Totals("sessao").n, 4, "sessao") eq(Q.Totals("7dias").cost, 6000, "7 dias") eq(Q.Totals("tudo").profit, Q.Totals("tudo").worth - 6000, "lucro total") eq(Q.Totals("tudo").mats[16204], 6, "materiais")

-------------------------------------------------------------------------------
-- (a) a peca mudou de lugar, sumiu, foi trocada
-------------------------------------------------------------------------------
clean() local a = put(0, 1, green) settle()
T.bags[2] = { [9] = T.bags[0][1] } T.bags[0][1] = nil                       -- sem nenhum aviso do jogo
eq(phase(true), true, "(a) mudou de lugar: arma") eq(G.target[1], 2, "(a) bolsa nova") eq(G.target[2], 9, "(a) espaco novo") phase(false) eq(G.casts[1].guid, a, "(a) a peca certa") finish()
clean() put(0, 1, green) settle()
put(0, 1, green)                                                            -- outra peca, mesmo item, mesmo espaco
eq(click(), false, "(a) outra copia no lugar: nada") ok(text():find("as bolsas mudaram", 1, true), "(a) avisa") eq(#G.casts, 0, "(a) nada lancado")
eq(click(), false, "(a) peca nova acabou de aparecer") T.advance(1) click() eq(#G.casts, 1, "(a) vista por tempo bastante") finish()
clean() put(0, 1, green) settle() T.bags[0][1] = nil                         -- vendida / trocada
eq(click(), false, "vendida: nada") eq(#G.casts, 0, "vendida") eq(state(), "vazia", "vendida: sai da fila")
-- bolsas arrumadas entre a proposta e o aperto: tudo de lugar trocado
clean() local gs = {} for i = 1, 6 do gs[i] = put(0, i, green) end settle() local want = Q.Current().entry.guid
local old = T.bags[0] T.bags[0] = {} for i = 1, 6 do T.bags[0][i] = old[7 - i] end
click() eq(#G.casts, 1, "arrumou as bolsas") eq(G.casts[1].guid, want, "ainda a peca mostrada") finish()
-- mudou entre descer e subir
clean() put(0, 1, green) settle() phase(true) put(0, 1, blue) eq(phase(false), false, "trocada no meio do aperto") eq(#G.casts, 0, "nada")
-- mesma peca com link novo (foi encantada)
clean() put(0, 1, green) settle() T.bags[0][1].hyperlink = "|Hitem:" .. green .. ":1900:::::::60|h[Verde]|h" eq(click(), false, "link mudou") eq(#G.casts, 0, "encantada no meio: nada")
eq(Q.Out()[1].reason, "ja_encantado", "agora fora")
clean() NS.DB().guard.enchanted = false put(0, 1, green) settle() T.bags[0][1].hyperlink = "|Hitem:" .. green .. ":1900:::::::60|h[Verde]|h" eq(click(), false, "link mudou, mesmo com o Guard deixando") eq(#G.casts, 0, "nao e o que ele viu")
clean() guidOn = false put(0, 1, green) settle() guidOn = true eq(click(), false, "a guid apareceu depois: confere de novo") eq(#G.casts, 0, "nada")
-- entrou num conjunto / na lista Nunca / foi guardada depois de proposta, sem aviso
clean() a = put(0, 1, green) settle() inSet[a] = true eq(click(), false, "conjunto novo") eq(#G.casts, 0, "conjunto") ok(text():find("nada", 1, true) or text():find("conjunto", 1, true), "texto")
clean() a = put(0, 1, green) settle() NS.DB().guard.keep[a] = true eq(click(), false, "guardada") eq(#G.casts, 0, "guardada")
clean() put(0, 1, green) settle() NS.DB().guard.never[green] = true eq(click(), false, "nunca") eq(#G.casts, 0, "nunca") NS.DB().guard.never[green] = nil
clean() put(0, 1, green) settle() T.bags[0][1].isLocked = true eq(click(), false, "travada (no leilao, na troca)") eq(#G.casts, 0, "travada")
-- erro no Guard na hora do aperto
clean() put(0, 1, green) settle() Guard.Check = function() error("quebrou") end eq(click(), false, "erro no aperto") eq(#G.casts, 0, "erro: nada") Guard.Check = keepCheck T.errors = {}
-- erro no meio de armar: desarma
clean() put(0, 1, green) settle() local snap = NS.Bags.Snapshot NS.Bags.Snapshot = function() error("x") end
eq(click(), false, "erro armando") unarmed("erro armando") eq(#G.casts, 0, "nada") NS.Bags.Snapshot = snap T.errors = {}

-------------------------------------------------------------------------------
-- Duas pecas iguais, so uma comprada
-------------------------------------------------------------------------------
clean() NS.DB().guard.q2 = false local mine, theirs = put(0, 1, green), put(0, 2, green, { bound = false }) bought[theirs] = 700 settle()
eq(#Q.List(), 1, "so a comprada entra") eq(Q.Current().entry.guid, theirs, "a comprada")
T.bags[0][1], T.bags[0][2] = T.bags[0][2], T.bags[0][1]
click() eq(G.casts[1].guid, theirs, "trocaram de lugar: ainda a comprada") finish() eq(where(mine) ~= nil, true, "a minha ficou") eq(#G.casts, 1, "uma so")
-- cliente sem guid
clean() guidOn = false put(0, 1, green) settle() ok(Q.Current().entry.guid == nil, "sem guid") click() eq(#G.casts, 1, "sem guid tambem funciona") finish() eq(Q.Log(1)[1].mats[16204], 1, "sem guid: aprende pelo espaco")
clean() guidOn = false put(0, 1, green) settle() T.bags[1] = { [4] = T.bags[0][1] } T.bags[0][1] = nil eq(phase(true), true, "sem guid, link unico: acha") eq(G.target[1], 1, "espaco novo") phase(false) finish()
clean() guidOn = false put(0, 1, green) settle() T.bags[1] = { [4] = T.bags[0][1] } T.bags[0][1] = nil put(2, 2, green) eq(click(), false, "sem guid e duas iguais: nao arrisca") eq(#G.casts, 0, "nada")
-- sem guid, iguais: a do conjunto foi parar no espaco proposto
clean() guidOn = false put(0, 1, green, { tag = "tanque" }) put(0, 2, green, { tag = "livre" }) inSet.tanque = true settle()
eq(Q.Current().entry.slot, 2, "propoe a livre") T.bags[0][1], T.bags[0][2] = T.bags[0][2], T.bags[0][1]
eq(click(), false, "a do conjunto entrou no lugar") eq(#G.casts, 0, "conjunto salvo sem guid")
clean() guidOn = false put(0, 1, green) settle() T.bags[0][1].isBound = false eq(click(), false, "sem guid: uma vinculada, outra nao") eq(Q.KeepPiece(), false, "guardar pede guid") ok(text():find("use Nunca", 1, true), "diz o que fazer")

-------------------------------------------------------------------------------
-- (b) combate
-------------------------------------------------------------------------------
clean() put(0, 1, green) settle()
T.fire("PLAYER_REGEN_DISABLED") eq(state(), "combate", "(b) estado") T.combat = true
phase(true) phase(false) T.noErrors("(b) nenhum SetAttribute em combate") eq(#G.casts, 0, "(b) nada")
put(0, 2, green2) settle() eq(#Q.List(), 1, "(b) em combate a lista fica") eq(state(), "combate", "(b) combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(#Q.List(), 2, "(b) refaz na saida") eq(click(), false, "(b) saiu agora: espera ver") T.advance(1) eq(phase(true), true, "(b) volta a armar") phase(false) finish()
clean() put(0, 1, green) settle() T.combat = true phase(true) T.combat = false eq(phase(false), false, "(b) desceu em combate: o aperto morreu") eq(#G.casts, 0, "(b) nada")
clean() put(0, 1, green) settle() T.combat = true eq(Q.Button(CreateFrame("Frame")), btn, "(b) pedir o botao em combate nao mexe nele") T.noErrors("reparent") T.combat = false T.fire("PLAYER_REGEN_ENABLED") Q.Button(holder)
-- lutando enquanto o lancamento termina: aprende, sem tocar no botao
clean() put(0, 1, green) put(0, 2, green2) settle() click() T.fire("PLAYER_REGEN_DISABLED") T.combat = true local logs = #Q.Log() finish() eq(#Q.Log(), logs + 1, "resultado em combate") eq(#Q.List(), 1, "a destruida saiu") eq(Q.Current(), nil, "sem proposta em combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") ok(Q.Current() ~= nil, "proposta volta") T.noErrors("combate no meio")

-------------------------------------------------------------------------------
-- (c) apertos seguidos
-------------------------------------------------------------------------------
clean() G.dead = true put(0, 1, green) settle()                             -- o jogo nao lanca nada
eq(phase(true), true, "(c) desce arma") eq(phase(false), true, "(c) sobe arma: nada foi lancado")
T.advance(0.1) eq(phase(true), false, "(c) outro aperto 0,1 s depois: nao") eq(phase(false), false, "(c) nem ao subir")
T.advance(0.35) eq(phase(true), true, "(c) 0,45 s depois do ultimo armado: sim") phase(false)
T.advance(2) ok(text():find("não lançou", 1, true), "o jogo nao lancou: avisa") eq(state(), "pronta", "volta a pronta")
T.advance(1) click() T.advance(0.5) T.fire("UI_ERROR_MESSAGE", 1, "Out of range") T.advance(1.2) ok(text():find("Out of range", 1, true), "junta a mensagem do jogo")
-- segurar 2 s: sem aviso falso, e soltar ainda vale
T.advance(8) phase(true) T.advance(2) ok(not text():find("lançou", 1, true), "segurando: sem aviso") G.dead = nil eq(phase(false), true, "soltou: arma") eq(#G.casts, 1, "lancou uma vez") finish()
-- segurar mais de 5 s
clean() put(0, 1, green) settle() phase(true) T.advance(5.5) eq(phase(false), false, "segurou demais: nada") eq(#G.casts, 0, "nada")
-- segurar a tecla enquanto a primeira peca e destruida e a outra aparece
clean() G.acts = "down" put(0, 1, green) put(0, 2, green2) settle() phase(true) eq(#G.casts, 1, "desceu: lancou") finish() eq(phase(false), false, "soltou com a proxima na tela: nada") eq(#G.casts, 1, "um aperto, uma peca")
-- subir sem descer e um aperto proprio
clean() put(0, 1, green) settle() eq(phase(false), true, "so a subida") finish() eq(#G.casts, 1, "uma")
-- botao direito
clean() put(0, 1, green) settle() eq(phase(true, "RightButton"), false, "botao direito nao") eq(phase(false, "RightButton"), false, "nem ao soltar") eq(#G.casts, 0, "nada")
-- 20 apertos por segundo, 40 s, nos dois tipos de cliente
for _, acts in ipairs({ "up", "down" }) do
    clean() G.acts = acts for i = 1, 5 do put(0, i, green) end settle()
    for i = 1, 800 do
        phase(true) T.advance(0.025) phase(false) T.advance(0.025)
        if G.casting and i % 60 == 0 then succeed() openLoot({ { 16204, 1 } }) destroy() addMat(16204, 1) closeLoot() bagsChanged() end
    end
    local seen, presses = {}, {}
    for _, c in ipairs(G.casts) do ok(not seen[c.guid], "martelando: cada peca uma vez") ok(not presses[c.press], "martelando: um aperto, uma peca") seen[c.guid], presses[c.press] = true, true end
    eq(#G.casts, 5, "martelando: as cinco (" .. acts .. ")") T.advance(10)
end

-------------------------------------------------------------------------------
-- (d) epico: dois apertos
-------------------------------------------------------------------------------
local function epicReady() clean() NS.DB().guard.q4 = true put(0, 1, epic) settle() end
epicReady() eq(Q.Current().confirm, true, "(d) pede confirmacao")
eq(click(0.8), false, "(c)(d) aperto demorado nao se confirma sozinho") eq(state(), "confirmar", "(d) confirmar") ok(text():find("aperte de novo", 1, true), "(d) texto")
T.advance(1) phase(true) eq(G.armed, true, "(d) segundo aperto") eq(phase(false), true, "(d) sobe") eq(#G.casts, 1, "(d) lancou") finish(14344)
epicReady() click() T.advance(0.3) eq(click(), false, "(d) 0,3 s: cedo") T.advance(0.6) eq(click(), true, "(d) 0,6 s depois do ultimo") finish(14344)
epicReady() click() T.advance(4.5) eq(state(), "pronta", "(d) passou o tempo") eq(click(), false, "(d) tarde: comeca de novo") eq(#G.casts, 0, "(d) nada") T.advance(1) eq(click(), true, "(d) agora sim") finish(14344)
epicReady() click() T.advance(3.8) phase(true) T.advance(0.5) eq(phase(false), true, "(d) comecou a tempo e soltou depois") finish(14344)
epicReady() for _ = 1, 200 do click() T.advance(0.05) end eq(#G.casts, 0, "(d) martelar nao confirma epico")
epicReady() put(0, 2, epic) settle() click() T.advance(1) Q.Select(T.bags[0][2].guid) T.advance(0.5) eq(click(), false, "(d) a confirmacao e daquela peca") eq(#G.casts, 0, "(d) nada")
epicReady() G.dead = true click() T.advance(1) eq(click(), true, "(d) armou") T.advance(2) eq(click(), false, "(d) nao lancou: confirma de novo") 
clean() put(0, 1, green) settle() NS.DB().guard.confirmValue = 1000 eq(click(), false, "virou valiosa no aperto: pede confirmacao") eq(state(), "confirmar", "confirmar")

-------------------------------------------------------------------------------
-- (e)(f) falhas
-------------------------------------------------------------------------------
clean() put(0, 1, green) settle() click()
T.fire("UNIT_SPELLCAST_INTERRUPTED", "target", G.casting.id, 13262) eq(state(), "lancando", "(e) de outro alvo")
T.fire("UNIT_SPELLCAST_INTERRUPTED", T.SECRET, G.casting.id, 13262) T.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-outro", 13262) T.fire("UNIT_SPELLCAST_FAILED", "player", G.casting.id, 999)
eq(state(), "lancando", "(e) unidade secreta, outra guid, outra magia")
T.fire("UNIT_SPELLCAST_INTERRUPTED", "player", G.casting.id, 13262) G.casting.item.isLocked = false G.casting = nil
eq(state(), "pronta", "(f) interrompido") T.fire("UI_ERROR_MESSAGE", 1, "Interrupted") T.advance(0.5) ok(text():find("Interrupted", 1, true), "(f) mostra o motivo que veio depois")
eq(next(NS.DB().guard.cant), nil, "(f) nenhuma lista") eq(next(NS.Char().filaChar.skip), nil, "(f) nem pulada") eq(#Q.List(), 1, "(f) a peca fica")
T.advance(1) G.refuse = "Can't do that while moving" click() T.advance(1) eq(next(NS.DB().guard.cant), nil, "(f) andando: listas iguais") eq(#Q.List(), 1, "(f) fica") ok(text():find("moving", 1, true), "(f) motivo")
G.refuse = SPELL_FAILED_CANT_BE_DISENCHANTED click() T.advance(1) ok(NS.DB().guard.cant[green], "(f) o jogo recusou: anota") eq(#Q.List(), 0, "(f) sai da fila") eq(Q.Out()[1].reason, "jogo_recusa", "(f) motivo") NS.Guard.Clear("cant")
clean() a = put(0, 1, green) settle() G.refuse = SPELL_FAILED_CANT_BE_DISENCHANTED_SKILL click() T.advance(1) eq(next(NS.DB().guard.cant), nil, "(f) pericia: nao e o item") eq(Guard.IsSkipped({ guid = a }), true, "(f) pulada nesta sessao")
-- falhou ao descer: soltar a mesma tecla nao tenta de novo
clean() put(0, 1, green) settle() G.acts, G.refuse = "down", "Can't do that while moving" eq(phase(true), true, "desceu") eq(phase(false), false, "este aperto ja teve a vez dele")
-- recusa que chega depois da falha
clean() put(0, 1, green) settle() click() T.fire("UNIT_SPELLCAST_FAILED", "player", G.casting.id, 13262) G.casting = nil T.advance(0.2) T.fire("UI_ERROR_MESSAGE", 1, SPELL_FAILED_CANT_BE_DISENCHANTED) T.advance(0.2) ok(NS.DB().guard.cant[green], "recusa 0,2 s depois") NS.Guard.Clear("cant")
-- recusa velha (de outra coisa) nao conta
clean() put(0, 1, green) settle() T.fire("UI_ERROR_MESSAGE", 1, SPELL_FAILED_CANT_BE_DISENCHANTED) T.advance(1) click() T.fire("UNIT_SPELLCAST_FAILED", "player", G.casting.id, 13262) G.casting = nil T.advance(1) eq(next(NS.DB().guard.cant), nil, "recusa velha nao marca")
T.fire("UI_ERROR_MESSAGE", 1, T.SECRET) T.fire("UI_ERROR_MESSAGE", T.SECRET) T.fire("UI_ERROR_MESSAGE") T.noErrors("mensagem secreta")

-------------------------------------------------------------------------------
-- (g)(h)(i) resultado
-------------------------------------------------------------------------------
local function begin() clean() local g = put(0, 1, green) put(0, 2, green2) settle() click() T.advance(3) succeed() eq(state(), "saque", "(k) saque") return g, NS.Learn.Stats().disenchants end
local g, before = begin()
eq(click(), false, "(k) esperando o saque: ignora") eq(#G.casts, 1, "(k) nada")
G.done.item.isLocked = false eq(click(), false, "(k) mesmo com a peca destravada") eq(#G.casts, 1, "(k) nada de novo")
openLoot({ { nil, 0 }, { 16204, 2 }, { 4000, 1 }, { 16203, 1, fail = true } }) eq(state(), "saque", "peca ainda na bolsa") destroy() bagsChanged() T.advance(0.3)
eq(state(), "saque", "janela aberta: espera") ok(text():find("feche o saque", 1, true), "pede pra fechar") T.advance(1) eq(click(), false, "(k) janela aberta: nada")
closeLoot() T.advance(0.3) eq(NS.Learn.Stats().disenchants, before + 1, "(g) um desencante") local log = Q.Log(1)[1] eq(log.mats[16204], 2, "(g) so o po") eq(log.mats[4000], nil, "(g) linho nao") eq(log.mats[16203], nil, "(g) linha ilegivel nao")
ok(Q.Current().entry.guid ~= g, "propoe a outra") T.advance(1) eq(phase(true), true, "e o botao volta") phase(false)
-- (h) sem janela de saque
g, before = begin() destroy() addMat(16204, 1) addMat(16203, 1) bagsChanged() T.advance(0.3) eq(NS.Learn.Stats().disenchants, before + 1, "(h) pela diferenca das bolsas") eq(Q.Log(1)[1].mats[16203], 1, "(h) os dois materiais") eq(state(), "pronta", "(h) proxima na hora") eq(click(), false, "(h) mas so depois de ver")
-- material chega antes de a peca sumir
g, before = begin() addMat(16204, 1) bagsChanged() T.advance(0.3) eq(state(), "saque", "peca ainda la: espera") destroy() bagsChanged() T.advance(0.3) eq(NS.Learn.Stats().disenchants, before + 1, "agora sim")
-- (i) troca aberta
g, before = begin() T.fire("TRADE_SHOW") destroy() addMat(16204, 5) bagsChanged() T.advance(1) T.fire("TRADE_CLOSED") bagsChanged() T.advance(8) eq(NS.Learn.Stats().disenchants, before, "(i) com troca: nao aprende") eq(Q.Log(1)[1].unread, true, "(i) anota sem ler") eq(state(), "pronta", "(i) segue") eq(#consumed, 1, "(i) a peca foi usada")
for _, w in ipairs({ { "MAIL_SHOW", "MAIL_CLOSED" }, { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" } }) do
    g, before = begin() T.fire(w[1]) destroy() addMat(16204, 5) bagsChanged() T.advance(9) eq(NS.Learn.Stats().disenchants, before, "(i) " .. w[1]) T.fire(w[2])
end
-- 6 s sem nada, peca continua
g, before = begin() logs = #Q.Log() T.advance(7) eq(state(), "pronta", "nada em 6 s: volta") eq(#Q.Log(), logs, "sem linha") ok(where(g), "peca esta la") eq(NS.Learn.Stats().disenchants, before, "nada aprendido")
-- outra janela de saque (cadaver) depois
g, before = begin() openLoot({ { 16204, 1 } }) closeLoot() openLoot({ { 16203, 9 } }) closeLoot() destroy() bagsChanged() T.advance(0.3) eq(Q.Log(1)[1].mats[16203], nil, "segunda janela nao conta") eq(Q.Log(1)[1].mats[16204], 1, "a primeira sim")
-- o jogador demora com a janela aberta
g, before = begin() openLoot({ { 16204, 1 } }) T.advance(20) eq(state(), "saque", "espera o jogador pegar") destroy() closeLoot() bagsChanged() T.advance(1) eq(NS.Learn.Stats().disenchants, before + 1, "aprendeu no fim")
-- aviso de fechar perdido
g, before = begin() openLoot({ { 16204, 1 } }) destroy() bagsChanged() LootFrame._shown = false G.loot = {} T.advance(1) eq(state(), "pronta", "LOOT_CLOSED perdido nao trava")
-- SUCCEEDED repetido, falha depois do sucesso
g, before = begin() T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", G.done.id, 13262) T.fire("UNIT_SPELLCAST_FAILED", "player", G.done.id, 13262) eq(state(), "saque", "continua") openLoot({ { 16204, 1 } }) destroy() closeLoot() bagsChanged() T.advance(9) eq(NS.Learn.Stats().disenchants, before + 1, "conta uma vez")
-- nenhum aviso de fim
clean() put(0, 1, green) settle() click() G.casting.item.isLocked = false G.casting = nil T.advance(11) eq(state(), "pronta", "lancamento perdido nao trava o botao")
-- quem ouve o fim da compra mexe nas bolsas na mesma hora: nao anota duas vezes
g = begin() logs = #Q.Log() NS.Scan.Consumed = function() NS.Emit("BOLSAS") error("Scan quebrou") end openLoot({ { 16204, 1 } }) destroy() bagsChanged() closeLoot() T.advance(1) eq(#Q.Log(), logs + 1, "uma linha so") eq(state(), "pronta", "erro la nao trava aqui") NS.Scan.Consumed = function(p) consumed[#consumed + 1] = p end T.errors = {}

-------------------------------------------------------------------------------
-- Valores secretos nos eventos
-------------------------------------------------------------------------------
clean() G.secret = true put(0, 1, green) put(0, 2, green2) settle() before = NS.Learn.Stats().disenchants G.acts = "down"
phase(true) eq(state(), "lancando", "magia secreta logo depois de armar: e a nossa") eq(phase(false), false, "nao arma de novo") finish() eq(NS.Learn.Stats().disenchants, before + 1, "aprende com eventos secretos") eq(#G.casts, 1, "uma")
T.fire("UNIT_SPELLCAST_SENT", "player", "", T.SECRET, T.SECRET) eq(state(), "pronta", "secreta sem armar: nada")
T.fire("UNIT_SPELLCAST_SENT", T.SECRET, "", T.SECRET, 13262) T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", T.SECRET, T.SECRET) T.fire("UNIT_SPELLCAST_START", "player", T.SECRET, T.SECRET) T.noErrors("eventos secretos")
-- o jogo lanca mas nao manda evento nenhum
clean() G.silent = true put(0, 1, green) put(0, 2, green2) settle() click() T.advance(2) eq(click(), false, "rule 6: UnitCastingInfo segura") eq(#G.casts, 1, "uma so")

-------------------------------------------------------------------------------
-- As outras travas do PreClick
-------------------------------------------------------------------------------
clean() put(0, 1, green) settle()
local function blocked(set, undo, want) set() T.advance(0.6) eq(click(), false, want) ok(text():find(want, 1, true), "texto: " .. want .. " / " .. text()) undo() eq(#G.casts, 0, want) end
blocked(function() G.casting = {} end, function() G.casting = nil end, "espere o lançamento atual") blocked(function() G.channel = "x" end, function() G.channel = nil end, "espere o lançamento atual")
blocked(function() G.speed = 7 end, function() G.speed = 0 end, "pare de andar") blocked(function() LootFrame._shown = true end, function() LootFrame._shown = false end, "feche o saque")
blocked(function() G.cursor = "item" end, function() G.cursor = nil end, "solte o que está no cursor") blocked(function() G.targeting = true end, function() G.targeting = false end, "solte o que está no cursor")
G.speed = T.SECRET T.advance(0.6) eq(phase(true), true, "velocidade secreta: o jogo decide") G.speed = 0 phase(false) finish()
-- parou de andar no meio do aperto: o aperto ja foi recusado
clean() put(0, 1, green) settle() G.speed = 7 phase(true) G.speed = 0 eq(phase(false), false, "aperto recusado morre inteiro") T.advance(0.1) eq(click(), true, "o proximo vale") finish()
-- bolsa cheia
clean() for bag = 0, 4 do for slot = 1, 16 do put(bag, slot, 4000) end end put(0, 1, green) settle() eq(state(), "bolsa_cheia", "bolsa cheia") eq(click(), false, "bolsa cheia") eq(#G.casts, 0, "nada")
T.put(4, 1, 16204, { count = 20 }) settle() eq(state(), "bolsa_cheia", "pilha cheia nao ajuda") T.put(4, 1, 14344, { count = 1 }) settle() eq(state(), "bolsa_cheia", "vaga so pro material raro") T.put(4, 1, 16204, { count = 19 }) settle() eq(state(), "pronta", "pilha com vaga") eq(click(), true, "pode") finish()
-- janela fechada: a tecla so abre a janela
clean() put(0, 1, green) settle() local opened, auto = 0, nil
NS.UI = { QueueWindow = { Open = function(a) opened, auto = opened + 1, a btn:Show() end, Close = function() btn:Hide() end } }
btn:Hide() phase(true) eq(opened, 1, "janela fechada: abre") eq(auto, false, "aberta pela mao") eq(phase(false), false, "e soltar nao destroi nada") eq(#G.casts, 0, "nada") eq(click(), false, "acabou de abrir") T.advance(1) eq(click(), true, "vista: vale") finish()
btn:Hide() NS.UI = nil T.printed = {} eq(click(), false, "sem janela pronta") eq(#T.printed, 1, "explica uma vez")
-- pausa
clean() put(0, 1, green) settle() Q.Pause() eq(state(), "parada", "parada") eq(click(), false, "pausada") NS.Emit("OPCAO", "ui", "page") NS.Emit("OPCAO", "fila", "order") settle() eq(Q.IsPaused(), true, "(m) opcoes nao mudam a pausa")
Q.Resume() eq(click(), false, "retomou agora: espera ver") T.advance(1) eq(click(), true, "retomada") finish() NS.RunSlash("pausar") eq(Q.IsPaused(), true, "/enc pausar") NS.RunSlash("pausar") eq(Q.IsPaused(), false, "/enc pausar de novo")
NS.DB().fila.on = false NS.Emit("OPCAO", "fila", "on") put(0, 1, green) settle() eq(state(), "parada", "desligada") eq(#Q.List(), 0, "desligada: vazia") eq(click(), false, "desligada")
-- (j) qualidade desligada
clean() put(0, 1, green) settle() NS.DB().guard.q2 = false NS.Emit("OPCAO", "guard", "q2") eq(Q.Current(), nil, "(j) sai na hora")
clean() put(0, 1, green) settle() NS.DB().guard.q2 = false eq(click(), false, "(j) mesmo sem aviso, o aperto confere") eq(#G.casts, 0, "(j) nada")
-- agora nao, nunca, guardar, mesmo assim
clean() a = put(0, 1, green) local b = put(0, 2, green2) settle() eq(Q.Skip(), true, "agora nao") eq(Q.Current().entry.guid, b, "vai pra outra") eq(click(), false, "a outra acabou de aparecer") eq(Q.Allow(a), true, "mesmo assim") eq(Q.Current().entry.guid, a, "liberada e proposta")
eq(Q.KeepPiece(), true, "guardar") eq(Guard.IsKept(a), true, "guardada") eq(Q.Allow(a), false, "liberar nao passa a guardada") eq(Q.Never(), true, "nunca") eq(Guard.IsNever(green2), true, "o item todo") eq(Q.Current(), nil, "acabou") eq(Q.Skip() or Q.Never() or Q.KeepPiece(), false, "sem peca") eq(#Q.Out(), 2, "as duas aparecem fora") Guard.Clear("never") Guard.Clear("keep")
clean() put(0, 1, green) settle() click() eq(Q.Skip() or Q.Never() or Q.KeepPiece() or Q.Select(T.bags[0][1].guid), false, "lancando: nao mexe na peca") finish()
-- plano B (macro)
clean() put(0, 3, green) settle() Q.CAST_MODE = "macro" btn._scripts.PreClick(btn, "LeftButton", false) eq(btn:GetAttribute("type"), "macro", "plano B") eq(btn:GetAttribute("macrotext"), "/cast Disenchant\n/use 0 3", "macro") btn._scripts.PostClick(btn, "LeftButton", false) unarmed("plano B") Q.CAST_MODE = "spell" T.advance(2)
btn._scripts.PreClick(btn, "LeftButton", false) eq(btn:GetAttribute("unit"), "none", "unit") eq(btn:GetAttribute("useOnKeyDown"), false, "age ao soltar") btn._scripts.PostClick(btn, "LeftButton", false) unarmed("depois do clique") T.advance(2)
-- Scan antigo: Bought() devolve uma lista, nao um custo
clean() NS.DB().guard.q2 = false put(0, 1, green, { bound = false }) local keepBought = NS.Scan.Bought NS.Scan.Bought = function() return {} end settle() eq(#Q.List(), 0, "resposta que nao e custo = nao comprada") NS.Scan.Bought = function() error("x") end settle() eq(#Q.List(), 0, "Scan com erro = nao comprada") NS.Scan.Bought = keepBought

-------------------------------------------------------------------------------
-- Desencante feito a mao: so aprende
-------------------------------------------------------------------------------
local function byHand(locks)
    clean() for i, id in ipairs({ green, green2, 4000 }) do put(0, i, id) end settle() before = NS.Learn.Stats().disenchants
    T.fire("UNIT_SPELLCAST_SENT", "player", "", "Mao", 13262)
    for _, slot in ipairs(locks) do T.bags[0][slot].isLocked = true end
    T.fire("UNIT_SPELLCAST_START", "player", "Mao", 13262)
    G.casting = { id = "Mao", item = T.bags[0][1] }
end
byHand({ 1, 3 }) eq(state(), "lancando", "a mao: a unica travada que desencanta") eq(click(), false, "botao espera") finish() eq(NS.Learn.Stats().disenchants, before + 1, "a mao: aprende") eq(Q.Log(1)[1].id, green, "o item certo")
byHand({ 1, 2 }) eq(state(), "pronta", "duas travadas: nao sabe qual") finish() eq(NS.Learn.Stats().disenchants, before, "nao aprende")
byHand({}) T.bags[0][1].isLocked = true T.advance(0.4) eq(state(), "lancando", "a trava chegou depois") finish()
byHand({}) T.advance(0.5) finish() eq(NS.Learn.Stats().disenchants, before, "nenhuma travada: nao aprende")

-------------------------------------------------------------------------------
-- Janela sozinha e em combate
-------------------------------------------------------------------------------
clean() opened = 0 local shown = false
NS.UI = { QueueWindow = { Open = function() opened, shown = opened + 1, true end, Close = function() shown = false end, IsShown = function() return shown end } }
put(0, 1, green) settle() eq(opened, 0, "de fabrica nao abre sozinha")
NS.DB().fila.auto = true settle() eq(opened, 1, "abre sozinha") settle() eq(opened, 1, "ja aberta")
shown = false Q.Snooze() settle() eq(opened, 1, "fechou no X: adiada") put(0, 2, green2) settle() eq(opened, 2, "peca nova: abre") shown = false Q.Snooze() T.advance(299) eq(opened, 2, "ainda adiada") T.advance(3) eq(opened, 3, "5 minutos depois")
for _, w in ipairs({ { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" }, { "MERCHANT_SHOW", "MERCHANT_CLOSED" } }) do
    shown = false T.fire(w[1]) put(0, 3 + opened, green) local nOpen = opened settle() eq(opened, nOpen, "nao abre com " .. w[1]) T.fire(w[2]) T.advance(1) eq(opened, nOpen + 1, "abre depois de " .. w[2])
end
shown, instance = false, true put(0, 15, green) local nOpen = opened settle() eq(opened, nOpen, "nao em masmorra") instance = false Q.Pause() settle() eq(opened, nOpen, "nem pausada") Q.Resume() eq(opened, nOpen + 1, "retomou")
T.fire("PLAYER_REGEN_DISABLED") eq(shown, false, "some em combate") T.combat = true T.advance(5) T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(shown, true, "volta depois")
shown = false NS.DB().fila.auto = false T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.advance(1) T.combat = false T.fire("PLAYER_REGEN_ENABLED") eq(shown, false, "so volta se o combate escondeu")
shown = true NS.DB().ui.hideCombat = false T.fire("PLAYER_REGEN_DISABLED") eq(shown, true, "opcao de nao esconder") T.fire("PLAYER_REGEN_ENABLED") NS.DB().ui.hideCombat = nil NS.UI = nil

-------------------------------------------------------------------------------
-- Diario
-------------------------------------------------------------------------------
clean() local s = NS.Char().filaChar local now = NS.Now()
s.total = { n = 600, worth = 1000, cost = 400, mats = {} } s.log = { "x", { t = "y" }, { t = now, id = green, mats = 5, worth = "z" }, { t = now - 8 * 86400, worth = 50, cost = 20, mats = { [16204] = 1, x = 2 } } }
eq(#Q.Log(), 2, "linhas tortas fora") eq(Q.Totals("7dias").n, 1, "7 dias") eq(Q.Totals("hoje").n, 1, "hoje") eq(Q.Totals("sessao").n, 1, "sessao") eq(Q.Totals("tudo").n, 600, "tudo vem do total") eq(Q.Totals("tudo").profit, 600, "lucro")
s.log = {} for i = 1, 500 do s.log[i] = { t = now, id = 1, mats = {}, worth = 1 } end
put(0, 1, green) settle() click() finish() eq(#s.log, 500, "diario tem teto") eq(s.log[1].id, green, "novo primeiro") eq(s.total.n, 601, "o total continua") eq(#Q.Log(3), 3, "limite")
s.log = 3 s.total = "x" eq(#Q.Log(), 0, "torto no meio da sessao") eq(Q.Totals("tudo").n, 0, "total torto") NS.DB().fila = 4 NS.Char().filaChar = 5 settle() eq(Q.IsPaused(), false, "secoes tortas") T.noErrors("banco torto")

-------------------------------------------------------------------------------
-- /reload no meio do lancamento
-------------------------------------------------------------------------------
clean() put(0, 1, green) put(0, 2, green2) settle() Q.Skip() local skipped = next(NS.Char().filaChar.skip) T.advance(1) click() eq(state(), "lancando", "lancando")
wipe(T.frames) T.timers = {} local casting, count = G.casting, #G.casts
start(false) settle()
ok(NS.Char().filaChar.skip[skipped], "/reload guarda o agora nao") eq(click(), false, "/reload no meio: espera") eq(#G.casts, count, "nada")
T.fire("UNIT_SPELLCAST_SUCCEEDED", "player", casting.id, 13262) G.done, G.casting = casting, nil destroy() addMat(16204, 1) settle(2) eq(#Q.List(), 0, "a peca se foi") eq(#G.casts, count, "uma so") T.noErrors("/reload")

-------------------------------------------------------------------------------
-- Baderna: milhares de acontecimentos ao acaso. O juiz abaixo nao usa o codigo
-- do addon: so o que estava na tela (pelo sinal FILA) e o que o jogo destruiu.
-------------------------------------------------------------------------------
local seed = 12345
local function rnd(k) seed = (seed * 1103515245 + 12345) % 2147483648 return math.floor(seed / 65536) % k + 1 end
local function cell() return rnd(3) - 1, rnd(16) end
local total, seenAt, seenKey = 0, 0, nil
local function look()
    local c = Q.Current()
    local k = c and (c.entry.guid or c.entry.link)
    if k ~= seenKey then seenKey, seenAt = k, T.now end
end
NS.Listen("FILA", look)
for round = 1, 24 do
    clean() G.acts = round % 2 == 0 and "up" or "down" guidOn = round % 6 ~= 0 G.secret = round % 5 == 0
    NS.DB().guard.q4 = round % 3 == 0
    local prot, downKey, firstPress, held = {}, nil, nil, false
    -- com guid, cada peca protegida e ela mesma; sem guid, usa itens diferentes
    local function add()
        local bag, slot = cell()
        if T.bags[bag] and T.bags[bag][slot] then return end
        local id = ({ green, green2, blue, epic, 4000 })[rnd(5)]
        local gu = put(bag, slot, id)
        if guidOn and rnd(4) == 1 then prot[gu] = true if rnd(2) == 1 then inSet[gu] = true else NS.DB().guard.keep[gu] = true end end
    end
    for _ = 1, 12 do add() end settle()
    for _ = 1, 700 do
        look()
        local what, casts = rnd(22), #G.casts
        if what <= 9 then
            local down = not held
            local shownKey, since = seenKey, seenAt
            if down then downKey, firstPress = seenKey, T.now end
            phase(down) held = down
            if #G.casts > casts then
                local c = G.casts[#G.casts]
                total = total + 1
                ok(not T.combat, "baderna: nunca em combate")
                if guidOn then eq(c.guid, shownKey, "baderna: destruiu o que estava na tela") else eq(T.items[c.id].link, shownKey, "baderna sem guid: o item da tela") end
                eq(shownKey, downKey, "baderna: a mesma peca do comeco do aperto") ok(firstPress - since >= 0.3, "baderna: deu tempo de ver")
                ok(not prot[c.guid], "baderna: protegida nunca") ok(c.id ~= 4000, "baderna: so equipamento")
                if c.id == epic then ok(NS.DB().guard.q4, "baderna: epico so com a opcao") end
                eq(G.casts[#G.casts - 1] and G.casts[#G.casts - 1].press == c.press or false, false, "baderna: um aperto, uma peca")
            end
        elseif what <= 12 then T.advance(rnd(12) / 10)
        elseif what == 13 then                  -- troca dois espacos, as vezes sem avisar
            local b1, s1 = cell() local b2, s2 = cell()
            T.bags[b1], T.bags[b2] = T.bags[b1] or {}, T.bags[b2] or {}
            T.bags[b1][s1], T.bags[b2][s2] = T.bags[b2][s2], T.bags[b1][s1]
            if rnd(2) == 1 then bagsChanged() end
        elseif what == 14 then add() bagsChanged()
        elseif what == 15 then local b1, s1 = cell() if not (G.casting and T.bags[b1] and T.bags[b1][s1] == G.casting.item) and T.bags[b1] then T.bags[b1][s1] = nil end
        elseif what == 16 then
            if T.combat then T.combat = false T.fire("PLAYER_REGEN_ENABLED") else T.fire("PLAYER_REGEN_DISABLED") T.combat = true end
        elseif what == 17 and G.casting then
            local c = G.casting c.item.isLocked = false G.casting = nil
            T.fire("UNIT_SPELLCAST_INTERRUPTED", "player", G.secret and T.SECRET or c.id, G.secret and T.SECRET or 13262)
        elseif what >= 18 and what <= 20 and G.casting then
            succeed() if rnd(2) == 1 then openLoot({ { 16204, 1 } }) T.advance(rnd(5) / 10) destroy() closeLoot() else destroy() addMat(16204, 1) end bagsChanged()
        elseif what == 21 then ({ Q.Skip, Q.Pause, Q.Resume, Q.Resume })[rnd(4)]() if rnd(3) == 1 then Guard.ClearSkips() end
        elseif what == 22 then G.speed = rnd(3) == 1 and 7 or 0 end
    end
    if T.combat then T.combat = false T.fire("PLAYER_REGEN_ENABLED") end
    T.noErrors("baderna " .. round) T.advance(20)
end
ok(total > 100, "baderna: houve desencante de sobra (" .. total .. ")")
T.done("queue")
