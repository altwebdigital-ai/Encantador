-- Oficio: ler receitas, quantidade, criar no clique, voltar a profissao de antes.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local G = { line = nil, linked = false, guild = false, recipes = {}, crafts = {}, opens = {}, closes = 0, ready = true, sync = true }
Enum.CraftingReagentType = { Modifying = 0, Basic = 1 }
Enum.TradeskillRecipeType = { Item = 1, Enchant = 3 }
C_TradeSkillUI = {
    IsTradeSkillLinked = function() return G.linked end, IsTradeSkillGuild = function() return G.guild end,
    IsTradeSkillReady = function() return G.ready end,
    GetBaseProfessionInfo = function() return { professionID = G.line or 0 } end,
    GetAllRecipeIDs = function() local o = {} for id, r in pairs(G.recipes) do if r.line == G.line then o[#o + 1] = id end end o[#o + 1] = T.SECRET return o end,
    GetRecipeInfo = function(id) return G.recipes[id] end,
    GetRecipeSchematic = function(id)
        local s = {}
        for i, r in ipairs(G.recipes[id].reagents) do s[i] = { reagentType = r[3] or 1, required = r[4], quantityRequired = r[2], reagents = { { itemID = r[1] } } } end
        return { recipeType = G.recipes[id].enchant and 3 or 1, reagentSlotSchematics = s }
    end,
    GetRecipeLink = function(id) return "[" .. G.recipes[id].name .. "]" end,
    OpenTradeSkill = function(line) G.opens[#G.opens + 1] = line if G.openFail then error("x") end if G.sync then G.line = line T.fire("TRADE_SKILL_SHOW") end end,
    CloseTradeSkill = function() G.closes = G.closes + 1 G.line = nil T.fire("TRADE_SKILL_CLOSE") end,
    CraftRecipe = function(id, n) if G.refuse then error("x") end G.crafts[#G.crafts + 1] = { id, n, G.line } end,
}
function GetProfessions() return 1, 2, nil, nil, 3 end
function GetProfessionInfo(i)
    if i == 1 then return "Enchanting", 1, 300, 300, 1, 0, 333 end
    if i == 2 then return "Tailoring", 2, 300, 300, 1, 0, 197 end
    return "Cooking", 3, 1, 75, 1, 0, 185
end
local casting = false
function UnitCastingInfo() if casting then return "x" end end
local function recipe(line, id, name, reagents, opt) opt = opt or {} G.recipes[id] = { line = line, name = name, learned = opt.learned ~= false, reagents = reagents, enchant = opt.enchant, relativeDifficulty = opt.diff or 0 } end
local CLOTH, THREAD, DUST = 14047, 14341, 16204
T.item(CLOTH, { name = "Runecloth", classID = 7 }) T.item(THREAD, { name = "Rune Thread", classID = 7 }) T.item(DUST, { name = "Illusion Dust", classID = 7 })
recipe(197, 1, "Runecloth Bag", { { CLOTH, 5 }, { THREAD, 1 }, { 99, 1, 0 }, { 98, 1, 1, false } }) recipe(197, 2, "Bolt of Runecloth", { { CLOTH, 4 } }, { diff = 3 }) recipe(197, 3, "Not Learned", { { CLOTH, 1 } }, { learned = false })
recipe(333, 10, "Runed Rod", { { DUST, 2 } }) recipe(333, 11, "Enchant Chest - Stats", { { DUST, 1 } }, { enchant = true })
EncantadorCharDB = { oficio = { lines = { [185] = "x", [197] = { recipes = { [7] = 5, y = {}, [8] = { name = "Old", reagents = "z" } } } }, fav = 3, line = "abc", showAll = {} } }

local NS = T.load(base, { "Core.lua", "Bags.lua", "Enchant/Craft.lua" })
local C = NS.Craft
local function open(line) G.line = line T.fire("TRADE_SKILL_SHOW") T.advance(0.6) end
local function close() G.line = nil T.fire("TRADE_SKILL_CLOSE") end
local function find(list, id) for i, e in ipairs(list) do if e.id == id then return e, i end end end
local function stock(cloth, thread) T.bags = {} T.put(0, 1, CLOTH, { count = cloth }) if thread then T.put(0, 2, THREAD, { count = thread }) end T.put(0, 3, DUST, { count = 10 }) T.fire("BAG_UPDATE_DELAYED") T.advance(0.2) end
local function clean() G.crafts, G.opens, G.closes = {}, {}, 0 end

-- banco estragado, profissoes
eq(C.Line(), 333, "linha estragada volta") C.SetLine(197) eq(#C.List({ showAll = true }), 1, "receita estragada nao entra") eq(C.List({ showAll = true })[1].amount, 0, "sem material lido: zero")
C.SetLine(333) eq(C.SetLine(1), false, "linha desconhecida") eq(C.SetLine(nil), false, "nil")
local lines = C.Lines() eq(#lines, 3, "tres profissoes") eq(lines[1].name, "Enchanting", "nome") eq(lines[1].read, false, "ainda nao lida") eq(lines[1].known, true, "conhecida")
eq((C.Make()), false, "nada escolhido")

-- leitura: so a janela do proprio jogador
G.linked = true open(197) T.advance(3) eq(NS.Char().oficio.lines[197].recipes[1], nil, "janela de outro: nao le") G.linked, G.guild = false, true open(197) T.advance(3) eq(NS.Char().oficio.lines[197].recipes[1], nil, "guilda: nao le") G.guild = false
open(197) T.advance(2) open(333) close()
local saved = NS.Char().oficio.lines[197].recipes
eq(saved[1].name, "Runecloth Bag", "lida") eq(#saved[1].reagents, 2, "opcional e nao basico ficam fora") eq(saved[1].reagents[1].count, 5, "quantos") eq(saved[3], nil, "nao aprendida fica fora")

-- quantidade
C.SetLine(197) stock(23, 3)
eq(find(C.List(), 1).amount, 3, "min(23/5, 3)") eq(find(C.List(), 2).amount, 5, "23/4") eq(find(C.List(), 2).diff, 4, "cinza") eq(C.List()[1].id, 2, "ordem por nome")
ok(C.ToggleFav(1), "favorita") eq(C.List()[1].id, 1, "favorita primeiro") eq(#C.List({ text = "BOLT" }), 1, "busca") eq(C.ToggleFav(1), false, "tira")
stock(4) eq(#C.List(), 1, "sem linha: a bolsa some") eq(#C.List({ showAll = true }), 2, "mostrar tudo") stock(23, 3)
ok(C.Select(1), "escolhe") eq(C.Qty(), 1, "comeca em 1") eq(C.SetQty(50), 3, "limita ao que da") eq(C.SetQty(0), 1, "minimo") eq(C.SetQty("x"), 1, "lixo") eq(C.SetQty(T.SECRET), 1, "segredo")
stock(1) eq(C.SetQty(5000), 999, "sem material: so o teto") eq((C.Make()), false, "sem material nao cria") stock(23, 3) eq(C.Select(77), false, "desconhecida")

-- criar: nenhuma janela aberta
C.Select(1) C.SetQty(1) clean() eq(C.Make(), true, "cria") eq(G.crafts[1][1], 1, "receita") eq(G.crafts[1][2], 1, "uma") eq(G.crafts[1][3], 197, "na profissao certa") eq(G.opens[1], 197, "abriu") eq(G.closes, 1, "e fechou")
C.SetQty(3) clean() eq(C.Make(), true, "lote") eq(G.crafts[1][2], 3, "tres") eq(G.closes, 0, "lote: a janela fica aberta") eq(G.line, 197, "na alfaiataria")
clean() eq(C.Make(), true, "ja aberta") eq(#G.opens, 0, "nao abre de novo") eq(G.closes, 0, "nem fecha a do jogador") close()
-- outra profissao aberta: volta pra ela
open(333) C.SetQty(1) clean() eq(C.Make(), true, "com outra aberta") eq(G.opens[1], 197, "vai") eq(G.opens[2], 333, "e volta") eq(G.closes, 0, "sem fechar") close()
-- janela de outra pessoa
open(333) G.linked = true clean() local r, why = C.Make() eq(r, false, "janela de outro: recusa") ok(why:find("outra pessoa"), "motivo") eq(#G.opens + #G.crafts, 0, "nada tocado") G.linked = false
G.guild = true clean() eq((C.Make()), false, "guilda: recusa") eq(#G.opens, 0, "nao troca") G.guild = false close()
-- dados atrasados
G.sync = false clean() r, why = C.Make() eq(r, false, "dados atrasados") eq(why, "janela aberta: clique de novo", "motivo") eq(#G.crafts, 0, "nada") G.line = 197 T.fire("TRADE_SKILL_SHOW") eq(C.Make(), true, "segundo clique") eq(#G.crafts, 1, "criou uma vez") eq(G.closes, 1, "fecha a que abriu") G.sync = true
G.ready = false clean() eq((C.Make()), false, "lista carregando") G.ready = true close()
-- recusas
clean() T.combat = true eq((C.Make()), false, "combate") eq((C.Open()), false, "nem abre") T.combat = false casting = true eq((C.Make()), false, "lancando") casting = false eq(#G.crafts + #G.opens, 0, "nada tocado")
G.openFail = true eq((C.Make()), false, "nao abriu") G.openFail = nil G.refuse = true eq((C.Make()), false, "jogo recusou") G.refuse = nil close()
-- encantamento de item vai pra outra pagina; vara se cria aqui
local picked NS.Apply = { SelectRecipe = function(id) picked = id end }
C.SetLine(333) C.Select(11) clean() eq((C.Make()), false, "encantamento de item") eq(picked, 11, "ja escolhido na outra pagina") eq(#G.crafts, 0, "nada criado") C.Select(10) eq(C.Make(), true, "vara") eq(G.crafts[1][1], 10, "aqui") close()

-- leitura pela metade nao apaga
for i = 20, 29 do recipe(197, i, "Shirt " .. i, { { CLOTH, 1 } }) end open(197) T.advance(1) eq(NS.Char().oficio.lines[197].recipes[25] ~= nil, true, "doze")
local all = G.recipes G.recipes = { [1] = all[1], [2] = all[2] } T.fire("TRADE_SKILL_LIST_UPDATE") T.advance(0.6) ok(NS.Char().oficio.lines[197].recipes[25], "leitura curta espera confirmar") T.advance(1.2) eq(NS.Char().oficio.lines[197].recipes[25], nil, "repetiu igual: aceita") G.recipes = all close()

-- mensagem pro cliente
C.SetLine(197) eq((C.Send(1, 2, "materiais")), false, "sem cliente") local said
NS.Orders = { Selected = function() return { name = "Ana Maria" } end }
NS.Msg = { List = function(title, items) return { title .. "|" .. items[1].id .. "x" .. items[1].count } end, Say = function(target, l, o) said = { target.name, l[1], o.route } return true end }
eq(C.Send(1, 2, "materiais"), true, "materiais") eq(said[1], "Ana Maria", "pra quem") eq(said[2], "Materials for 2x [Runecloth Bag]|14047x10", "vezes a quantidade") eq(said[3], "auto", "rota")
eq(C.Send(1, 1, "link"), true, "link") eq(said[2], "[Runecloth Bag]", "so o link") eq((C.Send(999, 1, "link")), false, "receita desconhecida") NS.Msg.Say = function() return false, "bloqueado" end r, why = C.Send(1, 1, "link") eq(why, "bloqueado", "motivo")

T.done("t_craft")
