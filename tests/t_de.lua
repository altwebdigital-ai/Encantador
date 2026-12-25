-- DE/Value.lua: o que desencanta, valor esperado, risco e veredito.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near

local mercador = {}
MercadorNS = { Market = { Info = function(id) return mercador[id] end } }

EncantadorDB = { de = { keepMats = "x", tipMax = {} }, learn = 3, prices = "x", guard = "lixo" }
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua", "Prices.lua", "DE/Value.lua", "DE/Learn.lua" })
local P, L, DE = NS.Prices, NS.Learn, NS.DE
eq(NS.DB().de.keepMats, false, "opcao torta volta ao padrao") eq(NS.DB().de.tipMax, 5, "tipMax padrao")

local ILLUSION, G_ETERNAL, L_BRILLIANT, NEXUS = 16204, 16203, 14344, 20725
local function piece(t)
    local out = { id = 500, quality = 2, classID = 4, ilvl = 60, equipLoc = "INVTYPE_CHEST", subclassID = 1, bind = 2, vendor = 0, link = "|Hitem:500::::::::60|h[x]|h" }
    for k, v in pairs(t or {}) do out[k] = v end
    return out
end
local function why(t) local can, reason = DE.CanDisenchant(t) return tostring(can) .. " " .. tostring(reason) end

-------------------------------------------------------------------------------
-- O que desencanta
-------------------------------------------------------------------------------
eq(why(piece()), "true nil", "peito verde") eq(why({ quality = 2, classID = 4, ilvl = 60 }), "true nil", "forma curta")
eq(why(nil), "false carregando", "nil") eq(why(T.SECRET), "false carregando", "secreto")
eq(why(piece({ classID = 7 })), "false tipo", "material") eq(why(piece({ classID = T.SECRET })), "false tipo", "classe secreta") eq(why({}), "false tipo", "vazio")
eq(why(piece({ quality = 1 })), "false qualidade_baixa", "branco") eq(why(piece({ quality = 5 })), "false qualidade_alta", "lendario")
eq(why(piece({ quality = T.SECRET })), "false qualidade_baixa", "qualidade secreta")
for _, loc in ipairs({ "", "INVTYPE_BODY", "INVTYPE_TABARD", "INVTYPE_BAG", "INVTYPE_QUIVER", "INVTYPE_AMMO", "INVTYPE_THROWN", "INVTYPE_NON_EQUIP", "INVTYPE_NON_EQUIP_IGNORE" }) do
    eq(why(piece({ equipLoc = loc })), "false nao_equipa", "slot " .. loc)
end
eq(why(piece({ classID = 2, subclassID = 20, equipLoc = "INVTYPE_2HWEAPON" })), "false ferramenta", "vara de pesca")
eq(why(piece({ classID = 2, subclassID = 14, equipLoc = "INVTYPE_WEAPON" })), "false ferramenta", "arma diversa")
eq(why(piece({ subclassID = 20 })), "true nil", "subclasse 20 so vale pra arma")
eq(why(piece({ quality = 1, classID = 7 })), "false tipo", "a primeira falha ganha")
-- lista do Guard (outro modulo): torta, sem a lista, com o item
NS.DB().guard = { cant = "x" } eq(why(piece()), "true nil", "cant torto")
NS.DB().guard = { cant = { [500] = { link = "x" } } } eq(why(piece()), "false jogo_recusa", "o jogo ja recusou") eq(DE.Expected(piece()), nil, "recusado: sem valor")
eq(why({ quality = 2, classID = 4, ilvl = 60 }), "true nil", "forma curta sem id") eq(why(piece({ id = T.SECRET })), "true nil", "id secreto")
NS.DB().guard = nil

local tab = DE.Table(2, 4, 60)
eq(#tab, 3, "Table") tab[1].chance = 9 near(DE.Table(2, 4, 60)[1].chance, 0.75, 1e-9, "Table devolve copia") eq(DE.Table(1, 4, 60), nil, "Table nil")

-------------------------------------------------------------------------------
-- Valor esperado
-------------------------------------------------------------------------------
local e = DE.Expected(piece())
eq(e.value, 0, "sem preco: 0") eq(e.priced, 0, "nenhum preco") eq(e.total, 3, "3 materiais") eq(e.complete, false, "incompleto") eq(e.age, nil, "sem idade")
P.SetManual(ILLUSION, 2400) P.SetManual(G_ETERNAL, 30000) P.SetManual(L_BRILLIANT, 19000)
e = DE.Expected(piece())
eq(e.value, 12650, "0,75*1,5*2400 + 0,20*1,5*30000 + 0,05*19000") eq(e.net, 12017, "menos 5%")
eq(e.priced, 3, "3 com preco") eq(e.complete, true, "completo") eq(e.uncertain, false, "nivel de tabela") eq(e.samples, 0, "sem amostras") eq(e.age, 0, "manual: idade 0")
eq(e.yields[1].id, ILLUSION, "po primeiro") eq(e.yields[1].price, 2400, "preco") eq(e.yields[1].source, "manual", "fonte") eq(e.yields[1].avg, 1.5, "media")
ok(DE.Expected({ quality = 2, classID = 4, ilvl = 60 }) == e, "forma curta usa a mesma memoria")
eq(DE.Expected(piece({ quality = 1 })), nil, "branco") eq(DE.Expected(piece({ ilvl = T.SECRET })), nil, "nivel secreto") eq(DE.Expected(piece({ ilvl = 0 })), nil, "nivel 0") eq(DE.Expected(nil), nil, "nil")
eq(DE.Expected(piece({ ilvl = 70 })).uncertain, true, "70: incerto")

-- a memoria cai com PRECOS, OPCAO e APRENDIZADO
P.SetManual(ILLUSION, 4800)
eq(DE.Expected(piece()).value, 15350, "preco novo") P.SetManual(ILLUSION, 2400)
NS.DB().de.keepMats = true NS.Emit("OPCAO", "de", "keepMats")
e = DE.Expected(piece())
eq(e.net, e.value, "materiais pra uso proprio: sem corte") eq(e.net, 12650, "12650")
eq(select(3, DE.Risk(piece(), 0)), 60000, "risco tambem sem corte")
NS.DB().de.keepMats = false NS.Emit("OPCAO", "de", "keepMats")
eq(DE.Expected(piece()).net, 12017, "de volta")

-- azul 58 sem preco do Nexus: 99,5% basta
e = DE.Expected(piece({ quality = 3, ilvl = 58 }))
eq(e.complete, true, "0,995 e completo") eq(e.priced, 1, "1 de 2") eq(e.total, 2, "2 materiais") eq(e.value, 18905, "0,995 * 19000")
-- arma verde sem preco da essencia: incompleto
P.SetManual(G_ETERNAL, nil)
e = DE.Expected(piece({ classID = 2, equipLoc = "INVTYPE_WEAPON" }))
eq(e.complete, false, "falta a essencia de 75%") eq(e.priced, 2, "2 de 3")
-- essencia sem preco: usa a menor * 3
P.SetManual(16202, 10000)
e = DE.Expected(piece())
eq(e.value, 12650, "convertido da menor") eq(e.yields[2].source, "convertido", "fonte convertida")
P.SetManual(16202, nil) P.SetManual(G_ETERNAL, 30000)

-- idade: so a dos materiais que fazem 80% do valor
P.SetManual(ILLUSION, nil) P.SetManual(G_ETERNAL, nil) P.SetManual(L_BRILLIANT, nil)
mercador = { [ILLUSION] = { reference = 2400, stamp = NS.Now() - 5 * 3600 }, [G_ETERNAL] = { reference = 30000, stamp = NS.Now() - 9 * 3600 },
    [L_BRILLIANT] = { reference = 100, stamp = NS.Now() - 90 * 3600 } }
T.advance(6) DE.ClearCache()
near(DE.Expected(piece()).age, 9, 0.01, "o fragmento barato de 90 h nao conta")
-- o Mercador muda sem avisar: a memoria vence sozinha
mercador[ILLUSION].reference = 4800
T.advance(61)
eq(DE.Expected(piece()).yields[1].price, 4800, "atualiza em 1 min")
mercador = {} T.advance(6)
P.SetManual(ILLUSION, 2400) P.SetManual(G_ETERNAL, 30000) P.SetManual(L_BRILLIANT, 19000)

-------------------------------------------------------------------------------
-- Melhor caso (parada da varredura)
-------------------------------------------------------------------------------
P.SetManual(NEXUS, 100000)
local best = 0
for _, c in ipairs({ 2, 4 }) do for ilvl = 1, 90 do best = math.max(best, DE.Expected({ quality = 2, classID = c, ilvl = ilvl }).net) end end
eq(DE.BestCase({ 2 }), best, "maior de todos os niveis verdes") ok(best > 0, "tem valor")
eq(DE.BestCase({ [4] = true, [2] = false }), P.Net(150000), "epico 61: 1,5 Nexus") eq(DE.BestCase(), P.Net(150000), "todas")
eq(DE.BestCase({}), 0, "nenhuma") eq(DE.BestCase({ T.SECRET, 7, "x" }), 0, "lista ruim")
P.SetManual(NEXUS, nil)

-------------------------------------------------------------------------------
-- Risco
-------------------------------------------------------------------------------
local loss, worst, top = DE.Risk(piece(), 0)
eq(loss, 0, "custo 0: sem risco") eq(worst, 2280, "pior: 1 po") eq(top, 57000, "melhor: 2 essencias")
eq((DE.Risk(piece(), 57001)), 1, "custo acima do melhor: perde sempre") near((DE.Risk(piece(), 57000)), 0.9, 1e-9, "so 2 essencias empatam")
near((DE.Risk(piece(), 3000)), 0.375, 1e-9, "1 po: 75% * metade") near((DE.Risk(piece(), 5000)), 0.75, 1e-9, "qualquer po") eq((DE.Risk(piece(), 2280)), 0, "igual ao custo nao e perda")
near((DE.Risk(piece({ quality = 3, ilvl = 58 }), 100)), 0.005, 1e-9, "sem preco vale 0")
eq(select(2, DE.Risk(piece({ quality = 3, ilvl = 58 }), 100)), 0, "pior 0")
eq((DE.Risk(piece(), nil)), 0, "sem custo") eq((DE.Risk(piece(), T.SECRET)), 0, "custo secreto") eq(DE.Risk(piece({ quality = 1 }), 5), nil, "nao desencanta")
-- com amostras usa a distribuicao medida
for _ = 1, 30 do L.Record(piece(), { [ILLUSION] = 2 }) end
near((DE.Risk(piece(), 3000)), 0.875 * (11.25 / 52.5), 1e-9, "1 po ficou raro")
e = DE.Expected(piece())
eq(e.samples, 30, "30 amostras") ok(e.value < 12650, "valor caiu: nunca saiu essencia")
-- dois materiais por desencante: a soma passa de 1, o risco nao
for _ = 1, 200 do L.Record(piece(), { [ILLUSION] = 2, [L_BRILLIANT] = 1 }) end
loss = DE.Risk(piece(), 50000)
ok(loss > 0 and loss < 1, "risco continua entre 0 e 1") eq((DE.Risk(piece(), 1e9)), 1, "e no maximo 1")
L.Purge()
eq(DE.Expected(piece()).value, 12650, "apagou: volta a tabela")

-------------------------------------------------------------------------------
-- Veredito
-------------------------------------------------------------------------------
local v = DE.Verdict(piece(), 3021)
eq(v.best, "de", "desencantar") eq(v.de, 12017, "valor") eq(v.cost, 3021, "custo") eq(v.profit, 8996, "lucro") eq(v.reason, "materiais_valem_mais", "motivo") eq(v.vendor, nil, "vendedor 0 = nil") eq(v.ah, nil, "sem preco de AH")
eq(v.expected.value, 12650, "leva o esperado")
P.SetManual(500, 20000)
v = DE.Verdict(piece())
eq(v.best, "ah", "AH paga mais") eq(v.ah, 19000, "liquido") eq(v.ahSource, "manual", "fonte") eq(v.ahAge, 0, "idade") eq(v.profit, 19000, "sem custo") eq(v.cost, nil, "custo nil") eq(v.reason, "ah_vale_mais", "motivo")
for _, t in ipairs({ { bind = 1 }, { bind = 4 }, { bound = true }, { bound = T.SECRET } }) do
    v = DE.Verdict(piece(t))
    eq(v.best, "de", "nao pode ir pra AH") eq(v.ah, nil, "sem AH") eq(v.ahSource, nil, "sem fonte")
end
v = DE.Verdict(piece({ link = "|Hitem:500:0:0:0:0:0:1234:0|h[x]|h" }))
eq(v.ahSource, "manual (aprox.)", "sufixo aleatorio: preco aproximado")
v = DE.Verdict(piece({ ilvl = 27, vendor = 30000 }))
eq(v.best, "vendor", "vendedor paga mais") eq(v.vendor, 30000, "vendedor") eq(v.de, nil, "sem preco dos materiais") eq(v.reason, "vendedor_vale_mais", "motivo")
v = DE.Verdict(piece({ vendor = 30000, bind = 1 }))
eq(v.best, "vendor", "vendedor 3g acima do desencante 1g20") eq(v.de, 12017, "de") eq(v.profit, 30000, "3g")
v = DE.Verdict(piece({ vendor = 12017, bind = 1 })) eq(v.best, "de", "empate: desencantar")
v = DE.Verdict(piece({ ilvl = 27, vendor = 19000 })) eq(v.best, "ah", "empate: AH antes do vendedor")
v = DE.Verdict(piece({ ilvl = 27, bind = 1 }), 50)
eq(v.best, nil, "nada tem preco") eq(v.profit, nil, "sem lucro") eq(v.reason, "sem_preco", "motivo") eq(v.expected.priced, 0, "esperado vai junto")
P.SetManual(500, nil)
-- AH que quase nao vende precisa pagar o dobro
mercador[500] = { reference = 20000, salesPerDay = 0.1 } T.advance(6)
v = DE.Verdict(piece()) eq(v.best, "de", "vende pouco: nao basta") eq(v.ah, 19000, "mas o valor aparece") eq(v.profit, 12017, "lucro do que foi escolhido")
mercador[500] = { reference = 26000, salesPerDay = 0.1 } T.advance(6) eq(DE.Verdict(piece()).best, "ah", "o dobro: AH")
mercador[500] = { reference = 20000, salesPerDay = 0.2 } T.advance(6) eq(DE.Verdict(piece()).best, "ah", "0,2 por dia ja conta normal")
mercador[500] = { reference = 20000, salesPerDay = 0.1 } T.advance(6) eq(DE.Verdict(piece({ ilvl = 27 })).best, "ah", "unica opcao: AH")
mercador[500] = nil T.advance(6)
-- preco so de vendedor NPC nao e venda na AH
NS.DB().prices.vendor[500] = 90000 T.advance(6)
eq(DE.Verdict(piece()).ah, nil, "o que o NPC cobra nao e valor de AH")
NS.DB().prices.vendor[500] = nil T.advance(6)

v = DE.Verdict(piece({ equipLoc = "INVTYPE_BODY", vendor = 40 })) eq(v.best, "vendor", "camisa: vendedor") eq(v.de, nil, "nao desencanta") eq(v.expected, nil, "sem esperado")
v = DE.Verdict(nil) eq(v.best, nil, "nil") eq(v.reason, "sem_preco", "nil: motivo") eq(DE.Verdict(T.SECRET).best, nil, "secreto")
v = DE.Verdict(piece({ id = T.SECRET, link = T.SECRET, vendor = T.SECRET, bind = T.SECRET }), T.SECRET) eq(v.best, "de", "campos secretos sao pulados") eq(v.cost, nil, "custo secreto")

-------------------------------------------------------------------------------
-- Sufixo e texto
-------------------------------------------------------------------------------
eq(DE.SuffixOf("|Hitem:8183:0:0:0:0:0:1234:0|h[x]|h"), 1234, "sufixo") eq(DE.SuffixOf("|Hitem:8183:0:0:0:0:0:-12:0|h[x]|h"), -12, "negativo")
eq(DE.SuffixOf("|Hitem:8183:::::::|h[x]|h"), 0, "sem sufixo") eq(DE.SuffixOf("x"), 0, "sem item") eq(DE.SuffixOf(nil), 0, "nil") eq(DE.SuffixOf(T.SECRET), 0, "secreto")
eq(DE.YieldText({ id = 11083, chance = 0.75, min = 1, max = 2 }), "Soul Dust 75% (1-2)", "texto") eq(DE.YieldText({ id = NEXUS, chance = 0.005, min = 1, max = 1 }), "Nexus Crystal 0,5% (1)", "meio por cento")
eq(DE.YieldText({ id = 11083 }), "Soul Dust 0%", "sem numeros") eq(DE.YieldText(nil), "?", "nil")
NS.DB().ui.lang = "en" eq(DE.YieldText({ id = NEXUS, chance = 0.005, min = 1, max = 1 }), "Nexus Crystal 0.5% (1)", "ingles")

-------------------------------------------------------------------------------
-- Conta pra COMPRAR: material de preco duvidoso nao vale nada (mas aparece)
-------------------------------------------------------------------------------
do
    DE.ClearCache() L.Purge() NS.DB().de.keepMats = false
    for id in pairs(NS.DB().prices.manual) do NS.DB().prices.manual[id] = nil end NS.DB().prices.seen = {} mercador = {} NS.Emit("OPCAO", "prices")
    -- arma 60: po 22 %, essencia 75 %, fragmento 3 %
    local gun = piece({ classID = 2, equipLoc = "INVTYPE_WEAPON", subclassID = 7 })
    P.Record(ILLUSION, 2400, 50) P.Record(G_ETERNAL, 30000, 50) P.Record(L_BRILLIANT, 9000000, 1) T.advance(1)
    local g = DE.Expected(gun)
    eq(g.complete, true, "completo pra mostrar") eq(g.safeComplete, true, "o fragmento so pesa 3 %") eq(g.doubt, "pouco", "com duvida") eq(g.safe, P.Net(792 + 33750), "o fragmento de 900g, visto uma vez, nao conta pra comprar") ok(g.net > g.safe * 5, "na tela ele aparece")
    eq(DE.BestCase({ 2 }, true) < DE.BestCase({ 2 }), true, "teto da compra sem ele") ok(select(3, DE.Risk(gun, 100, true)) < select(3, DE.Risk(gun, 100)), "nem no melhor caso do risco")
    P.Record(L_BRILLIANT, 8000000, 9) T.advance(1) eq(DE.Expected(gun).doubt, nil, "visto em 9: serve") eq(DE.Expected(gun).safe, DE.Expected(gun).net, "as duas contas iguais")
    -- a essencia velha: sobra menos de 90 %
    NS.DB().prices.seen["Forever-Horde"][G_ETERNAL][2] = NS.Now() - 80 * 3600 T.advance(61)
    g = DE.Expected(gun) eq(g.complete, true, "aparece") eq(g.safeComplete, false, "nao serve pra comprar") eq(g.doubt, "velho", "motivo") eq(DE.Verdict(gun).de, g.net, "o veredito da peca que ja e sua nao muda")
    near((DE.Risk(gun, 100, true)), 0.75, 0.001, "essencia sem valor provado conta como perda") eq((DE.Risk(gun, 100)), 0, "sem o modo de compra, nao")
    T.noErrors("conta pra comprar")
end

T.done("de")
