-- Encantador - "Ofício": criar itens simples de qualquer profissao pela nossa
-- janela. Contrato em docs/arq/50-encantar.md, secao 3.
--
-- As receitas sao lidas do jogo quando o jogador abre a janela DELE daquela
-- profissao; nenhuma lista vem com o addon. Craft.Make roda dentro do clique.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Craft = {}
NS.Craft = Craft

local type, pairs, ipairs, tonumber, pcall, select = type, pairs, ipairs, tonumber, pcall, select
local floor, min, max = math.floor, math.min, math.max

local ENCHANTING = 333
local LINES = { 333, 185, 129, 356, 171, 164, 202, 182, 165, 186, 393, 197 }
local IS_LINE = {}
for _, line in ipairs(LINES) do IS_LINE[line] = true end
local READ_WAIT, READ_TRIES = 0.5, 3

NS.Defaults("oficio", { lines = {}, fav = {}, line = ENCHANTING, showAll = false }, true)

local selected, qty = nil, 1
local shown = false             -- ha janela de profissao aberta
local openedByUs                -- { line, prev } quando fomos nos que abrimos
local diffs = {}                -- dificuldade lida nesta sessao
local tries = 0
local shrunk = {}               -- [linha] = tamanho da leitura curta a confirmar

-------------------------------------------------------------------------------
-- Ajudantes
-------------------------------------------------------------------------------
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or NS.IsSecret(v) then return nil end
    return v
end

local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b = NS.Safe(m[fn], ...)
    if ok then return a, b end
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    return tonumber(v)
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function DB()
    return NS.Char().oficio
end

local function API()
    return C_TradeSkillUI or {}
end

local function Lower(text)
    return Text((Do("Vocab", "Lower", text))) or text:lower()
end

-- a linha aberta agora; visit = janela de outra pessoa ou da guilda
local function Current()
    local api = API()
    if not shown then return nil, false end
    local visit = Ask(api.IsTradeSkillLinked) == true or Ask(api.IsTradeSkillGuild) == true
        or Ask(api.IsTradeSkillGuildMember) == true or Ask(api.IsNPCCrafting) == true
    local base = Ask(api.GetBaseProfessionInfo)
    local line = type(base) == "table" and Num(base.professionID) or nil
    return line and line > 0 and line or nil, visit
end

local function Saved(line)
    local s = DB().lines[line]
    if type(s) ~= "table" or type(s.recipes) ~= "table" then return nil end
    return s
end

-- receita salva, ja conferida (o banco pode vir estragado). nil = nao serve
local function Recipe(line, id)
    local s = Saved(line)
    local r = s and s.recipes[id]
    if type(id) ~= "number" or type(r) ~= "table" or not Text(r.name) then return nil end
    local reagents = {}
    for _, m in ipairs(type(r.reagents) == "table" and r.reagents or {}) do
        local item, count = type(m) == "table" and Num(m.id), type(m) == "table" and Num(m.count)
        if item and count and count >= 1 then reagents[#reagents + 1] = { id = item, count = floor(count) } end
    end
    return { id = id, name = r.name, icon = Num(r.icon) or Text(r.icon), reagents = reagents, enchant = r.enchant == true }
end

local function Amount(reagents)
    local best
    for _, m in ipairs(reagents) do
        local n = floor((Num((Do("Bags", "Count", m.id))) or 0) / m.count)
        best = best and min(best, n) or n
    end
    return best or 0
end

-------------------------------------------------------------------------------
-- Leitura (janela do proprio jogador aberta)
-------------------------------------------------------------------------------
local function ReadRecipe(id)
    local api = API()
    local info = Ask(api.GetRecipeInfo, id)
    if type(info) ~= "table" or NS.IsSecret(info.learned) or info.learned ~= true then return nil end
    local name = Text(info.name)
    if not name then return nil end
    local sheet = Ask(api.GetRecipeSchematic, id, false)
    sheet = type(sheet) == "table" and sheet or {}
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local reagents = {}
    for _, slot in ipairs(type(sheet.reagentSlotSchematics) == "table" and sheet.reagentSlotSchematics or {}) do
        local kind = slot.reagentType
        if slot.required ~= false and (kind == nil or basic == nil or kind == basic) then
            local first = type(slot.reagents) == "table" and slot.reagents[1]
            local item = type(first) == "table" and Num(first.itemID)
            if item then reagents[#reagents + 1] = { id = item, count = max(1, Num(slot.quantityRequired) or 1) } end
        end
    end
    local kinds = Enum and Enum.TradeskillRecipeType
    local enchant = (not NS.IsSecret(info.isEnchantingRecipe) and info.isEnchantingRecipe == true)
        or (kinds ~= nil and kinds.Enchant ~= nil and Num(sheet.recipeType) == kinds.Enchant)
    local rel = Num(info.relativeDifficulty)
    diffs[id] = rel and rel >= 0 and rel <= 3 and floor(rel) + 1 or diffs[id]
    return { name = name, reagents = reagents, icon = Num(info.icon) or Text(info.icon), enchant = enchant or nil }
end

local Read

local function Again()
    if tries >= READ_TRIES then return end
    tries = tries + 1
    NS.Debounce("craft.read", READ_WAIT, Read)
end

function Read()
    local line, visit = Current()
    if not line or visit or not IS_LINE[line] then return end
    local ids = Ask(API().GetAllRecipeIDs)
    local recipes, n = {}, 0
    for _, raw in ipairs(type(ids) == "table" and ids or {}) do
        local id = Num(raw)
        local r = id and ReadRecipe(id)
        if r then
            recipes[id] = r
            n = n + 1
        end
    end
    if n == 0 then return Again() end           -- lista ainda nao carregou
    -- leitura bem menor que a salva: so vale se repetir igual
    local old = 0
    for _ in pairs(Saved(line) and Saved(line).recipes or {}) do old = old + 1 end
    if n < old * 0.8 and shrunk[line] ~= n then
        shrunk[line] = n
        NS.Debounce("craft.read", 1, Read)
        return
    end
    shrunk[line] = nil
    DB().lines[line] = { recipes = recipes, at = NS.Now() }
    NS.Emit("OFICIO", line)
end

local function OnShow()
    shown = true
    tries = 0
    NS.Debounce("craft.read", READ_WAIT, Read)
end
NS.On("TRADE_SKILL_SHOW", OnShow)
NS.On("TRADE_SKILL_LIST_UPDATE", function() if shown then OnShow() end end)
NS.On("NEW_RECIPE_LEARNED", function() if shown then OnShow() end end)
NS.On("TRADE_SKILL_CLOSE", function() shown, openedByUs = false, nil end)

-------------------------------------------------------------------------------
-- Profissoes
-------------------------------------------------------------------------------
function Craft.Lines()
    local known, out = {}, {}
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local list = { pcall(GetProfessions) }
        for i = 2, 12 do
            local index = list[1] and Num(list[i])
            if index then
                local ok, name, icon, _, _, _, _, line = pcall(GetProfessionInfo, index)
                line = ok and Num(line)
                if line then known[line] = { name = Text(name), icon = Num(icon) or Text(icon) } end
            end
        end
    end
    for _, line in ipairs(LINES) do
        local k, s = known[line], Saved(line)
        if k or s then
            out[#out + 1] = {
                line = line, name = (k and k.name) or Text(Ask(API().GetTradeSkillDisplayName, line)) or ("#" .. line),
                icon = k and k.icon, known = k ~= nil, read = s ~= nil,
            }
        end
    end
    return out
end

function Craft.Line()
    local line = Num(DB().line)
    return line and IS_LINE[line] and line or ENCHANTING
end

function Craft.SetLine(line)
    line = Num(line)
    if not line or not IS_LINE[line] then return false end
    if line ~= Craft.Line() then
        DB().line = line
        selected, qty = nil, 1
        NS.Emit("OFICIO", line)
    end
    return true
end

-- Botao "Abrir <profissao>", dentro do clique.
function Craft.Open()
    if NS.InCombat() then return false, NS.T("não dá para abrir em combate") end
    if not pcall(API().OpenTradeSkill, Craft.Line()) then return false, NS.T("abra a janela da profissão") end
    return true
end

-------------------------------------------------------------------------------
-- Lista e escolha
-------------------------------------------------------------------------------
local function IsFav(id) return DB().fav[id] == true end

function Craft.List(filter)
    filter = type(filter) == "table" and filter or {}
    local all = filter.showAll
    if all == nil then all = DB().showAll end
    local text = Text(filter.text)
    text = text and Lower(strtrim(text))
    if text == "" then text = nil end
    local line, out, sorted = Craft.Line(), {}, {}
    local s = Saved(line)
    for id in pairs(s and s.recipes or {}) do
        local r = Recipe(line, id)
        local amount = r and Amount(r.reagents) or 0
        if r and (all or amount >= 1) and (not text or Lower(r.name):find(text, 1, true)) then
            sorted[r.id] = Lower(r.name)
            out[#out + 1] = { id = r.id, name = r.name, icon = r.icon, amount = amount, fav = IsFav(r.id),
                link = Text(Ask(API().GetRecipeLink, r.id)), diff = diffs[r.id], enchant = r.enchant }
        end
    end
    table.sort(out, function(a, b)
        if a.fav ~= b.fav then return a.fav end
        if sorted[a.id] ~= sorted[b.id] then return sorted[a.id] < sorted[b.id] end
        return a.id < b.id
    end)
    return out
end

function Craft.Select(id)
    id = Num(id)
    if id and not Recipe(Craft.Line(), id) then return false end
    if id ~= selected then qty = 1 end
    selected = id
    NS.Emit("OFICIO", Craft.Line())
    return id ~= nil
end

function Craft.Selected()
    return selected
end

local function SelectedAmount()
    local r = selected and Recipe(Craft.Line(), selected)
    return r and Amount(r.reagents) or 0
end

function Craft.SetQty(n)
    qty = max(1, min(999, floor(Num(n) or 1)))
    return Craft.Qty()
end

-- Nunca mais do que da pra fazer (quando da pra fazer algum).
function Craft.Qty()
    local amount = SelectedAmount()
    return amount > 0 and min(qty, amount) or qty
end

function Craft.ToggleFav(id)
    id = Num(id)
    if not id then return false end
    DB().fav[id] = not IsFav(id) or nil
    NS.Emit("OFICIO", Craft.Line())
    return IsFav(id)
end

-------------------------------------------------------------------------------
-- Criar
-------------------------------------------------------------------------------
local function Casting()
    for _, fn in ipairs({ UnitCastingInfo or false, UnitChannelInfo or false }) do
        if fn then
            local ok, name = pcall(fn, "player")
            if ok and (NS.IsSecret(name) or name ~= nil) then return true end
        end
    end
    return false
end

-- os dados desta linha ja chegaram?
local function Ready(line, id)
    local api = API()
    local base = Ask(api.GetBaseProfessionInfo)
    if type(base) ~= "table" or Num(base.professionID) ~= line then return false end
    if Ask(api.IsTradeSkillReady) == false or Ask(api.IsDataSourceChanging) == true then return false end
    local info = Ask(api.GetRecipeInfo, id)
    return type(info) == "table" and not NS.IsSecret(info.learned) and info.learned == true
end

function Craft.Make()
    local api, line, id = API(), Craft.Line(), selected
    local r = id and Recipe(line, id)
    if not r then return false, NS.T("escolha o que criar") end
    if line == ENCHANTING and r.enchant then
        Do("Apply", "SelectRecipe", id)
        return false, NS.T("encantamento de item: use a página Encantar")
    end
    if Amount(r.reagents) < 1 then return false, NS.T("faltam materiais") end
    if NS.InCombat() then return false, NS.T("não dá para criar em combate") end
    if Casting() then return false, NS.T("espere o feitiço atual terminar") end
    if type(api.CraftRecipe) ~= "function" then return false, NS.T("este cliente não deixa o addon criar itens") end

    local n = Craft.Qty()
    local open, visit = Current()
    if visit then return false, NS.T("feche antes a profissão de outra pessoa") end
    if open ~= line then
        -- "prev" sobrevive a um segundo clique (janela aberta, dados atrasados)
        local prev = open
        if not pcall(api.OpenTradeSkill, line) then return false, NS.T("abra a janela da profissão") end
        openedByUs = { line = line, prev = prev }
    end
    if not Ready(line, id) then return false, NS.T("janela aberta: clique de novo") end
    if not pcall(api.CraftRecipe, id, n) then return false, NS.T("o jogo recusou: tente pela janela da profissão") end

    local mine = openedByUs
    if mine and mine.line == line then
        openedByUs = nil
        if mine.prev then
            pcall(api.OpenTradeSkill, mine.prev)
        elseif n < 2 then
            pcall(api.CloseTradeSkill)          -- com lote, fechar pararia a criacao
        end
    end
    return true
end

-------------------------------------------------------------------------------
-- Mensagem pro cliente escolhido
-------------------------------------------------------------------------------
function Craft.Send(id, n, what)
    id = Num(id)
    local r = id and Recipe(Craft.Line(), id)
    if not r then return false, NS.T("escolha o que criar") end
    local order = Do("Orders", "Selected")
    local name = type(order) == "table" and Text(order.name)
    if not name then return false, NS.T("escolha um cliente") end
    local link = Text(Ask(API().GetRecipeLink, id)) or r.name
    local lines
    if what == "link" then
        lines = { link }
    else
        n = max(1, min(999, floor(Num(n) or 1)))
        if #r.reagents == 0 then return false, NS.T("materiais ainda não lidos") end
        local items = {}
        for i, m in ipairs(r.reagents) do items[i] = { id = m.id, count = m.count * n } end
        -- texto pro cliente: ingles
        local title = "Materials for " .. (n > 1 and (n .. "x ") or "") .. link
        lines = Do("Msg", "List", title, items, { kind = "mats" })
    end
    if type(lines) ~= "table" or #lines == 0 then return false, NS.T("não deu para mandar a mensagem") end
    local sent, why = Do("Msg", "Say", { name = name }, lines, { route = "auto" })
    if sent then return true end
    return false, why or NS.T("não deu para mandar a mensagem")
end

NS.Locale.Add({
    ["não dá para abrir em combate"] = "cannot be opened in combat",
    ["abra a janela da profissão"] = "open the profession window",
    ["escolha o que criar"] = "choose what to make",
    ["encantamento de item: use a página Encantar"] = "item enchant: use the Enchant page",
    ["faltam materiais"] = "materials are missing",
    ["não dá para criar em combate"] = "you cannot craft in combat",
    ["espere o feitiço atual terminar"] = "wait for the current spell to finish",
    ["este cliente não deixa o addon criar itens"] = "this client does not let the add-on craft",
    ["feche antes a profissão de outra pessoa"] = "close the other person's profession first",
    ["janela aberta: clique de novo"] = "window open: click again",
    ["o jogo recusou: tente pela janela da profissão"] = "the game refused: try from the profession window",
    ["escolha um cliente"] = "choose a customer",
    ["materiais ainda não lidos"] = "materials not read yet",
    ["não deu para mandar a mensagem"] = "could not send the message",
})
