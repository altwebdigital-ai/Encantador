-- Todos os botoes de todas as telas: icone + texto no meio, sem encostar no
-- enfeite das pontas, nos dois idiomas e em tres tamanhos de letra.
local base = (arg and arg[1]) or "./"
local h = assert(io.open(base .. "tests/t_ui_shell.lua", "rb")) local src = h:read("*a") h:close()
src = src:gsub("\r\n", "\n")
local geo = src:sub(1, src:find("--[[/GEO]]", 1, true) - 1)
assert((loadstring or load)(geo .. "\n_G.GEO, _G.T = GEO, T\n", "geo"))()
local T, GEO = T, GEO
local files = {}
for raw in io.lines(base .. "Encantador.toc") do
    local l = raw:gsub("\r", ""):gsub("\\", "/")
    if l:match("%.lua$") then files[#files + 1] = l end
end
local function recipe(name, m) return { en = name, name = name, locale = "enUS", reagents = m } end
local R = { [13898] = recipe("Enchant Weapon - Fiery Weapon", { { id = 11177, count = 4 } }), [20034] = recipe("Enchant Weapon - Crusader", { { id = 14344, count = 4 } }),
    [20012] = recipe("Enchant Gloves - Greater Agility", { { id = 16204, count = 3 } }) }
local D = { [13898] = "Permanently enchant a melee weapon to often strike for 40 additional fire damage.", [20034] = "Permanently enchant a melee weapon to often heal for 75 to 125.",
    [20012] = "Permanently enchant gloves to increase Agility by 7." }
C_Spell = { GetSpellDescription = function(id) return D[id] end, GetSpellName = function(id) return R[id] and R[id].name end }
EncantadorDB = { catalogo = { recipes = R } } EncantadorCharDB = { prof = { recipes = R, skill = 300, max = 300 } }
local NS = T.load(base, files)
T.advance(1)
local Kit, Main = NS.Kit, NS.UI.Main
local ui = NS.DB().ui
for _, p in ipairs(Main.PAGES) do ui.closed[p.key] = true end
local bad, seen, checked = {}, {}, 0
local function Look(where)
    for _, b in ipairs(GEO.all) do
        if rawget(b, "_plaque") and b.label and not b.isDropdown and b:IsVisible() then
            local l, r = GEO.Solve(b)
            local s = l and b:GetEffectiveScale() or 1
            if l and r - l > 8 then
                local text = b.label:GetText() or ""
                local icon = b.icon and b.icon:IsShown() and b.icon
                local tl, tr
                if text ~= "" then
                    local a, z = GEO.Solve(b.label)
                    local n = math.min(Kit.TextWidth(b.label) * s, z - a)
                    local mid = (a + z) / 2
                    if b.label:GetJustifyH() == "CENTER" then tl, tr = mid - n / 2, mid + n / 2 else tl, tr = a, a + n end
                end
                if icon then
                    local a, z = GEO.Solve(icon)
                    tl, tr = math.min(tl or a, a), math.max(tr or z, z)
                end
                if tl then
                    checked = checked + 1
                    local left, right = (tl - l) / s, (r - tr) / s
                    local ends = b.kind == "quiet" and 3 or math.min(((r - l) / s) * 0.22, b:GetHeight() * 0.9) * 0.8
                    local why = math.abs(left - right) > 3 and "fora do meio" or (left < ends - 0.6 or right < ends - 0.6) and "encosta na ponta" or nil
                    if why then
                        local key = text .. why .. where:gsub(" .*", "")
                        if not seen[key] then seen[key] = true bad[#bad + 1] = string.format("%s: '%s' %s (%.0f | %.0f)", where, text, why, left, right) end
                    end
                end
            end
        end
    end
end
local SUBS = { desencantar = { "fila", "ignorados", "aprendido", "diario" }, encantar = { "itens", "converter", "oficio" }, compras = { "materiais", "desencantar" },
    historico = { "pagamentos", "clientes", "pedidos", "encantos", "conversas", "desencantes" }, mensagens = { "textos", "anuncio", "comandos", "perguntas", "palavras", "testar" } }
local plain = GEO.measure
local wideBy = 1
GEO.measure = function(text, px) return plain(text, px) * wideBy end      -- a letra dele no jogo e mais larga
for _, run in ipairs({ { "pt", 1.1, 1.2 }, { "pt", 1.1 }, { "en", 1 }, { "pt", 1.5 } }) do
    wideBy = run[3] or 1
    ui.lang = run[1] NS.Emit("IDIOMA", run[1]) Kit.SetFontScale(run[2] == 1.1 and 1.05 or 1.1) Kit.SetFontScale(run[2]) T.advance(0.2)
    for _, p in ipairs(Main.PAGES) do
        for _, sub in ipairs(SUBS[p.key] or { false }) do
            Main.Open(p.key, sub or nil) T.advance(0.3) GEO.settle()
            Look(p.key .. (sub and "/" .. sub or "") .. " " .. run[1] .. " " .. run[2])
        end
    end
end
T.ok(checked > 300, "olhou os botoes: " .. checked)
if #bad > 0 then error(#bad .. " botoes tortos de " .. checked .. ":\n" .. table.concat(bad, "\n", 1, math.min(#bad, 60)), 0) end
T.done("botoes")
