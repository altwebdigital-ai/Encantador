-- Data/Mats.lua e Data/DETable.lua: ids, conversoes e a tabela do Classic.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok, near = T.eq, T.ok, T.near
local NS = T.load(base, { "Core.lua", "Data/Mats.lua", "Data/DETable.lua" })
local Mats, DET = NS.Mats, NS.DETable

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
local all = Mats.All()
eq(#all, 5 + 10 + 8 + 1, "24 materiais")
eq(table.concat(all, " "), "10940 11083 11137 11176 16204 "
    .. "10938 10939 10998 11082 11134 11135 11174 11175 16202 16203 "
    .. "10978 11084 11138 11139 11177 11178 14343 14344 20725", "ordem de tela")
all[1] = 0
eq(Mats.All()[1], 10940, "All devolve copia")

local kinds, last = {}, 0
for i, id in ipairs(Mats.All()) do
    local m = Mats.Get(id)
    eq(m.id, id, "id") eq(Mats.Is(id), true, "e material") eq(Mats.Order(id), i, "Order = posicao")
    ok(type(m.en) == "string" and m.en ~= "", "nome em ingles")
    ok(m.tier >= 1 and m.tier <= 5, "tier 1..5")
    eq(m.vendor, false, "vendedor comum nao vende material de encantar")
    if kinds[m.kind] then ok(m.tier >= last, "tier sobe dentro da familia") end
    kinds[m.kind] = (kinds[m.kind] or 0) + 1
    last = m.tier
    if m.pair then
        eq(Mats.Get(m.pair).pair, id, "par aponta de volta")
        eq(Mats.Get(m.pair).tier, m.tier, "par no mesmo nivel")
        eq(Mats.Get(m.pair).kind, m.kind, "par da mesma familia")
        ok(Mats.Get(m.pair).size ~= m.size, "par de outro tamanho")
    end
end
eq(kinds.dust, 5, "5 pos") eq(kinds.essence, 10, "10 essencias") eq(kinds.shard, 8, "8 fragmentos") eq(kinds.crystal, 1, "1 cristal")
eq(Mats.Get(16203).pair, 16202, "par da Greater Eternal")
eq(Mats.Get(10998).tier, 1.5, "Astral entre Magic e Mystic")
eq(Mats.Get(10938).size, "lesser", "menor") eq(Mats.Get(14344).size, "large", "grande") eq(Mats.Get(10940).size, nil, "po sem tamanho")
eq(Mats.Get(2589), nil, "pano nao e") eq(Mats.Is(2589), false, "pano nao e") eq(Mats.Order(2589), 999, "fora: 999")
eq(Mats.Get(22445), nil, "material de TBC fica fora")

local c = Mats.Convert(16202)
eq(c.to, 16203, "menor -> maior") eq(c.take, 3, "leva 3") eq(c.give, 1, "da 1")
c = Mats.Convert(11175)
eq(c.to, 11174, "maior -> menor") eq(c.take, 1, "leva 1") eq(c.give, 3, "da 3")
eq(Mats.Convert(10940), nil, "po nao converte")
eq(Mats.Convert(10978), nil, "fragmento nao converte no Classic")
eq(Mats.Convert(2589), nil, "outro item nao converte")

eq(Mats.Name(11083), "Soul Dust", "nome de reserva")
T.item(11083, { name = "Pó da Alma" })
eq(Mats.Name(11083), "Pó da Alma", "nome do cliente")
eq(Mats.Name(2589), "item 2589", "desconhecido nunca e nil")
eq(Mats.Name(nil), "?", "nil nunca e nil")

for _, id in ipairs({ 3371, 3372, 8925, 18256, 4470, 11291 }) do eq(Mats.IsVendor(id), true, "vendedor vende " .. id) end
eq(Mats.IsVendor(10940), false, "sem Prices carregado: false")
NS.Prices = { Vendor = function(id) if id == 159 then return 5 end end }
eq(Mats.IsVendor(159), true, "visto em vendedor") eq(Mats.IsVendor(160), false, "nao visto")
NS.Prices = nil

-- valores ruins
for _, bad in ipairs({ T.SECRET, "abc", {}, true, 0, -1, 1.5, 0 / 0, math.huge }) do
    eq(Mats.Get(bad), nil, "Get ruim") eq(Mats.Is(bad), false, "Is ruim") eq(Mats.Order(bad), 999, "Order ruim")
    eq(Mats.Convert(bad), nil, "Convert ruim") eq(Mats.IsVendor(bad), false, "IsVendor ruim")
    eq(type(Mats.Name(bad)), "string", "Name ruim")
end
eq(Mats.Is(nil), false, "Is nil") eq(Mats.Is("10940"), true, "id em texto serve")

-------------------------------------------------------------------------------
-- Tabela: sem buraco, soma 1, faixa certa
-------------------------------------------------------------------------------
eq(DET.MaxLevel(), 65, "ultimo nivel")
for _, q in ipairs({ 2, 3, 4 }) do
    for _, class in ipairs({ 2, 4 }) do
        for ilvl = 1, 90 do
            local name = "q" .. q .. " c" .. class .. " ilvl" .. ilvl
            local row = DET.Row(q, class, ilvl)
            ok(row, "sem buraco " .. name)
            local sum = 0
            for _, y in ipairs(row.yields) do
                ok(Mats.Is(y.id), "material conhecido")
                ok(y.min >= 1 and y.max >= y.min, "min/max coerentes")
                sum = sum + y.chance
            end
            near(sum, 1, 1e-9, "soma 1 " .. name)
            eq(row.source, "Classic", "fonte")
            local group = q == 2 and (class == 2 and "w" or "a") or "x"
            eq(row.key, q .. ":" .. group .. ":" .. row.lo, "chave " .. name)
            if ilvl >= 5 and ilvl <= 65 then ok(ilvl >= row.lo and ilvl <= row.hi, "faixa contem " .. name) end
            eq(row.uncertain, ilvl < 5 or ilvl > 65 or (q == 4 and ilvl < 40), "incerto " .. name)
        end
    end
end

-- A tabela inteira, contra docs/spec/e4e-interface-receitas.md (secao 45):
-- nivel, po, min, max, % armadura, % arma, essencia, min, max, % a, % w, fragmento, % a, % w
local SPEC = {
    { 5, 15, 10940, 1, 2, 80, 20, 10938, 1, 2, 20, 80 },
    { 16, 20, 10940, 2, 3, 75, 20, 10939, 1, 2, 20, 75, 10978, 5, 5 },
    { 21, 25, 10940, 4, 6, 75, 15, 10998, 1, 2, 15, 75, 10978, 10, 10 },
    { 26, 30, 11083, 1, 2, 75, 20, 11082, 1, 2, 20, 75, 11084, 5, 5 },
    { 31, 35, 11083, 2, 5, 75, 20, 11134, 1, 2, 20, 75, 11138, 5, 5 },
    { 36, 40, 11137, 1, 2, 75, 20, 11135, 1, 2, 20, 75, 11139, 5, 5 },
    { 41, 45, 11137, 2, 5, 75, 20, 11174, 1, 2, 20, 75, 11177, 5, 5 },
    { 46, 50, 11176, 1, 2, 75, 20, 11175, 1, 2, 20, 75, 11178, 5, 5 },
    { 51, 55, 11176, 2, 5, 75, 22, 16202, 1, 2, 20, 75, 14343, 5, 3 },
    { 56, 60, 16204, 1, 2, 75, 22, 16203, 1, 2, 20, 75, 14344, 5, 3 },
    { 61, 65, 16204, 2, 5, 75, 22, 16203, 2, 3, 20, 75, 14344, 5, 3 },
}
local function same(y, id, lo, hi, pct, name)
    eq(y.id, id, name .. " id") eq(y.min, lo, name .. " min") eq(y.max, hi, name .. " max") near(y.chance, pct / 100, 1e-9, name .. " %")
end
for _, s in ipairs(SPEC) do
    for ilvl = s[1], s[2] do
        for side, class in ipairs({ 4, 2 }) do
            local y = DET.Row(2, class, ilvl).yields
            local name = "verde c" .. class .. " " .. ilvl
            eq(#y, s[13] and 3 or 2, name .. " materiais")
            same(y[1], s[3], s[4], s[5], s[5 + side], name .. " po")
            same(y[2], s[8], s[9], s[10], s[10 + side], name .. " essencia")
            if s[13] then same(y[3], s[13], 1, 1, s[13 + side], name .. " fragmento") end
        end
    end
end
local BLUE = { { 1, 25, 10978 }, { 26, 30, 11084 }, { 31, 35, 11138 }, { 36, 40, 11139 }, { 41, 45, 11177 }, { 46, 50, 11178 }, { 51, 55, 14343 } }
for _, s in ipairs(BLUE) do
    for ilvl = s[1], s[2] do
        local y = DET.Row(3, 4, ilvl).yields
        eq(#y, 1, "azul: um material") same(y[1], s[3], 1, 1, 100, "azul " .. ilvl)
        if ilvl < 40 then same(DET.Row(4, 2, ilvl).yields[1], s[3], 1, 1, 100, "epico baixo " .. ilvl) end
    end
end
for ilvl = 56, 65 do
    local y = DET.Row(3, 2, ilvl).yields
    same(y[1], 14344, 1, 1, 99.5, "azul alto") same(y[2], 20725, 1, 1, 0.5, "Nexus 0,5%")
end
for _, s in ipairs({ { 40, 45, 11177, 2, 4 }, { 46, 50, 11178, 2, 4 }, { 51, 55, 14343, 2, 4 }, { 56, 60, 20725, 1, 1 }, { 61, 65, 20725, 1, 2 } }) do
    for ilvl = s[1], s[2] do
        local y = DET.Row(4, 4, ilvl).yields
        eq(#y, 1, "epico: um material") same(y[1], s[3], s[4], s[5], 100, "epico " .. ilvl)
    end
end

eq(DET.Row(2, 4, 70).yields[1].max, 5, "nivel 70: ultima faixa") eq(DET.Row(2, 4, 70).lo, 61, "de 61")
eq(DET.Row(2, 4, 3).lo, 5, "nivel 3: primeira faixa")
eq(DET.Row(4, 2, 35).key, "4:x:31", "epico baixo aprende separado do azul")
eq(DET.Row(2, 4, 15.7).lo, 5, "nivel quebrado nao cai em buraco")
eq(DET.Row(1, 4, 30), nil, "branco nao") eq(DET.Row(5, 4, 30), nil, "lendario nao")
eq(DET.Row(2, 7, 30), nil, "so arma e armadura") eq(DET.Row(2, 4, 0), nil, "nivel 0") eq(DET.Row(2, 4, nil), nil, "sem nivel")
eq(DET.Row(T.SECRET, 4, 30), nil, "secreto") eq(DET.Row(2, 4, T.SECRET), nil, "secreto") eq(DET.Row(2, 4, 0 / 0), nil, "NaN")
eq(DET.Row(2, 4, "abc"), nil, "texto")

-- a linha e constante: mexer numa copia nao muda a proxima
local copy = NS.Copy(DET.Row(2, 4, 27))
copy.yields[1].chance = 9
near(DET.Row(2, 4, 27).yields[1].chance, 0.75, 1e-9, "copia nao vaza")
ok(DET.Row(2, 4, 27) == DET.Row(2, 4, 30), "mesma constante")

-- conselho de pericia
for _, s in ipairs({ { 1, 1 }, { 20, 1 }, { 21, 25 }, { 25, 25 }, { 26, 50 }, { 31, 75 }, { 40, 100 }, { 45, 125 }, { 50, 150 }, { 55, 175 }, { 60, 200 }, { 61, 225 }, { 90, 225 } }) do
    eq(DET.SkillFor(2, s[1]), s[2], "pericia do nivel " .. s[1])
end
eq(DET.SkillFor(3, 15), 25, "azul de nivel 10 a 25 pedia 25") eq(DET.SkillFor(3, 9), 1, "azul 9") eq(DET.SkillFor(3, 26), 50, "azul 26")
eq(DET.SkillFor(1, 30), nil, "branco") eq(DET.SkillFor(2, nil), nil, "sem nivel") eq(DET.SkillFor(2, T.SECRET), nil, "secreto")

T.done("mats")
