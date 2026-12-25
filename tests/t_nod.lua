-- Confirmar sozinho: grupos, Shift, botao desligado, caixa reaproveitada, Apply na frente, tecla.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok
local shift, clicks, shown, loaded = false, {}, nil, {}
function IsShiftKeyDown() return shift end
C_AddOns = { IsAddOnLoaded = function(n) return loaded[n] == true end }
local button = T.mock("StaticPopup1Button1", "Button")
local frame = T.mock("StaticPopup1", "Frame") rawset(frame, "button1", button)
function StaticPopup_Show(which) shown = which rawset(frame, "which", which) return frame end
function StaticPopup_Visible(which) if shown == which then return "StaticPopup1", frame end end
function StaticPopup_OnClick(f, i) clicks[#clicks + 1] = f.which .. i shown = nil end
local binds, cleared = {}, 0
function SetOverrideBindingClick(owner, prio, key, name, btn) binds[#binds + 1] = key .. ">" .. name end
function ClearOverrideBindings() cleared = cleared + 1 end
function hooksecurefunc(name, fn) local old = _G[name] _G[name] = function(...) local r = old(...) fn(...) return r end end

local NS = T.load(base, { "Core.lua", "Nod.lua" })
local N, o = NS.Nod, NS.DB().nod
local function pop(which) clicks = {} StaticPopup_Show(which) T.advance(0.1) return clicks[1] end

eq(pop("REPLACE_ENCHANT"), "REPLACE_ENCHANT1", "substituir: confirma") eq(pop("TRADE_REPLACE_ENCHANT"), "TRADE_REPLACE_ENCHANT1", "na troca")
eq(pop("BIND_ENCHANT"), "BIND_ENCHANT1", "prender ao encantar") ok(#T.printed > 0, "avisa no chat")
for _, w in ipairs({ "EQUIP_BIND", "LOOT_BIND", "USE_BIND", "CONFIRM_LOOT_ROLL" }) do eq(pop(w), nil, "desligado de fabrica: " .. w) end
o.loot = true eq(pop("LOOT_BIND"), "LOOT_BIND1", "ligado: confirma") o.loot = false
for _, w in ipairs({ "DELETE_ITEM", "DELETE_GOOD_ITEM", "CONFIRM_PURCHASE", "ABANDON_QUEST", "ENCANTADOR_CONFIRM", "TRADE_POTENTIAL_BIND_ENCHANT_X" }) do eq(pop(w), nil, "nunca: " .. w) end
shift = true eq(pop("REPLACE_ENCHANT"), nil, "Shift segura") shift = false
button:Disable() eq(pop("REPLACE_ENCHANT"), nil, "botao desligado") button:Enable() button:Hide() eq(pop("REPLACE_ENCHANT"), nil, "botao escondido") button:Show()
o.replace = false eq(pop("REPLACE_ENCHANT"), nil, "grupo desligado") o.replace = true o.on = false eq(pop("REPLACE_ENCHANT"), nil, "tudo desligado") o.on = true
-- opcao desligada entre a caixa aparecer e o clique
clicks = {} StaticPopup_Show("REPLACE_ENCHANT") o.on = false T.advance(0.1) eq(#clicks, 0, "confere de novo depois da espera") o.on = true
-- a caixa virou outra pergunta no meio
clicks = {} StaticPopup_Show("REPLACE_ENCHANT") rawset(frame, "which", "DELETE_ITEM") T.advance(0.1) eq(#clicks, 0, "caixa reaproveitada: nao clica")
-- caixa que sumiu
clicks = {} StaticPopup_Show("REPLACE_ENCHANT") shown = nil T.advance(0.1) eq(#clicks, 0, "sumiu: nada")
-- encanto lancado pelo Encantador: o Apply decide
NS.Apply = { Asking = function() return true end } eq(pop("REPLACE_ENCHANT"), nil, "do Apply: nao mexe") NS.Apply = nil
-- AutoNod de verdade ligado
loaded.AutoNod = true eq(pop("REPLACE_ENCHANT"), nil, "com o AutoNod ligado fica quieto") loaded.AutoNod = nil
eq(pop(T.SECRET), nil, "secreto") eq(pop(5), nil, "numero")
-- pergunta protegida: so a tecla
eq(pop("REPLACE_TRADESKILL_ENCHANT"), nil, "protegida: nunca clica") eq(binds[1], "SPACE>EncantadorNodButton", "liga a tecla") eq(EncantadorNodButton:GetAttribute("clickbutton"), button, "no botao da caixa") ok(N.Bound(), "ligada")
frame:Hide() eq(cleared, 1, "solta ao fechar") ok(not N.Bound(), "solta") frame:Show()
T.combat = true binds = {} pop("REPLACE_TRADESKILL_ENCHANT") eq(#binds, 0, "em combate nao liga") T.combat = false
pop("REPLACE_TRADESKILL_ENCHANT") ok(N.Bound(), "liga de novo") T.fire("PLAYER_REGEN_DISABLED") ok(not N.Bound(), "solta ao entrar em combate")
o.key = false binds = {} pop("REPLACE_TRADESKILL_ENCHANT") eq(#binds, 0, "tecla desligada") o.key = true
T.done("confirmar sozinho")
