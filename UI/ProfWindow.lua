-- Encantador - faixa presa embaixo da janela de Encantamento do jogo. Segue a
-- receita clicada la: custo, quantas da para fazer, o meu preco e os atalhos.
--
-- E um quadro nosso, filho de UIParent e so ancorado na janela do jogo: nada e
-- escrito nela. Sem botao seguro, pode aparecer e sumir em combate.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local ProfWindow = {}
NS.UI.ProfWindow = ProfWindow

local type, tonumber, tostring, ipairs, pcall = type, tonumber, tostring, ipairs, pcall
local max, floor = math.max, math.floor

local bar, host, recipe, ticker

local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
end

local function Host()
    local f = _G.ProfessionsFrame
    return type(f) == "table" and type(f.IsShown) == "function" and f or nil
end

-- receita clicada na janela do jogo
local function Picked()
    local page = host and host.CraftingPage
    local form = type(page) == "table" and page.SchematicForm
    if type(form) ~= "table" or type(form.GetRecipeInfo) ~= "function" then return nil end
    local ok, info = pcall(form.GetRecipeInfo, form)
    local id = ok and type(info) == "table" and info.recipeID or nil
    if NS.IsSecret(id) then return nil end
    return tonumber(id)
end

local function Say(text, kind) NS.Kit.Toast(text, kind) end

local function Build()
    local Kit = NS.Kit
    bar = Kit.Panel(UIParent, 560, 96, { small = true })
    bar:SetFrameStrata("HIGH")
    bar:Hide()
    local b = bar.body
    bar.name = Kit.Text(b, 14, "gold")
    bar.icon = Kit.EnchantIcon(b, 32)
    bar.icon:SetPoint("TOPLEFT", 6, -2)
    bar.name:SetPoint("TOPLEFT", 52, 0)
    bar.info = Kit.Text(b, 12, "text")
    bar.info:SetPoint("TOPLEFT", bar.name, "BOTTOMLEFT", 0, -3)
    bar.fav = Kit.IconButton(b, "star", 22, "Favorita: entra no anúncio e aparece primeiro", function()
        if recipe then Do("Prof", "ToggleFav", recipe) ProfWindow.Refresh() end
    end)
    bar.fav:SetPoint("TOPRIGHT")
    bar.price = Kit.EditBox(b, 86, 22, { placeholder = "Ex.: 5g", maxLetters = 60, onCommit = function(v)
        if bar.priceOf then Do("Answers", "SetPrice", bar.priceOf, strtrim(tostring(v or "")), true) end
    end })
    bar.price:SetPoint("RIGHT", bar.fav, "LEFT", -8, 0)
    bar.priceLabel = Kit.Text(b, 12, "dim")
    bar.priceLabel:SetPoint("RIGHT", bar.price, "LEFT", -6, 0)

    local row = Kit.Flow(b, 520, 6)
    row:SetPoint("BOTTOMLEFT")
    row:SetPoint("BOTTOMRIGHT")
    bar.row = row
    local function Button(label, tip, fn, kind)
        return row:Add(Kit.Button(row, label, nil, 24, function(self) if recipe then fn(self) end end, tip, kind))
    end
    bar.apply = Button("Encantar item meu", "Abre a página Encantar com esta receita escolhida", function()
        NS.UI.Main.Open("encantar", "itens", recipe)
    end, "primary")
    bar.order = Button("Pôr no pedido", "Põe no pedido do cliente escolhido em Pedidos", function()
        local key = Do("Orders", "Selected")
        if type(key) == "table" then key = key.key end
        if not key then return Say("Escolha um cliente em Pedidos primeiro.", "warn") end
        Do("Orders", "Add", key, recipe, 1)
        Say("Posto no pedido.", "ok")
    end)
    bar.shop = Button("Lista de compras", "Soma os materiais desta receita em Compras", function()
        Do("Shop", "Add", recipe, 1)
        Say("Materiais na lista de Compras.", "ok")
    end)
    bar.send = Button("Mandar materiais", "Manda os materiais com link para um canal ou para a caixa de chat", function(self)
        NS.UI.Recipes.PostMenu(self, recipe)
    end)
    bar.queue = row:Add(Kit.Button(row, "Desencantar", nil, 24, function() NS.UI.QueueWindow.Toggle() end, "Abre a janela da fila de desencantar"))
    bar.open = row:Add(Kit.Button(row, "Abrir Encantador", nil, 24, function() NS.UI.Main.Open("pedidos") end, "Abre a janela principal"))
    row:HookScript("OnSizeChanged", NS.Wrap(function() ProfWindow.Place() end))
    Kit.OnPaint(bar, function() ProfWindow.Refresh() end)
end

-- embaixo da janela, deixando livre o canto direito (outros addons poem botao la)
function ProfWindow.Place()
    if not bar or not host then return end
    local Kit = NS.Kit
    bar:SetScale(Kit.UIScale())
    local mine, theirs = bar:GetEffectiveScale() or 1, host:GetEffectiveScale() or 1
    local w = max(440, floor((host:GetWidth() or 670) * theirs / max(0.01, mine)) - 100)
    bar:SetWidth(w)
    bar.name:Fit(max(80, w - 280))
    bar.info:Fit(max(80, w - 280))
    bar:SetHeight(22 + Kit.TextHeight("Ag", 14, 400) + 3 + Kit.TextHeight("Ag", 12, 400) + 14 + max(24, bar.row:GetHeight() or 24))
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -2)
end

function ProfWindow.Refresh()
    if not bar or not host then return end
    local want = NS.DB().apply.profBar ~= false and host:IsShown() and Do("Prof", "IsOpen") == true
    if not want then
        bar:Hide()
        return
    end
    recipe = Picked()
    local r = recipe and Do("Prof", "Get", recipe)
    if type(r) ~= "table" then r = nil end
    if not r then recipe = nil end
    bar.name:SetText(r and tostring(Do("Prof", "Label", recipe) or r.effect or "") or NS.T("Clique numa receita"))
    local parts = {}
    if r then
        local total, unpriced = Do("Prices", "Cost", r.reagents)
        parts[1] = total and NS.T("Materiais: %s (est.)", NS.Money(total)) or NS.T("Materiais: sem preço")
        if total and (tonumber(unpriced) or 0) > 0 then parts[1] = parts[1] .. " " .. NS.T("+ %d sem preço", unpriced) end
        local can = tonumber((Do("Prof", "Craftable", recipe)))
        if can and can >= 0 and can < 1000 then parts[2] = NS.T("dá para fazer %d", can) end
    end
    bar.icon:SetEnchant(r)
    bar.info:SetText(table.concat(parts, "  ·  "))
    local enchant = r ~= nil and r.slot ~= nil and r.slot ~= "other"
    if bar.priceOf ~= recipe then
        if bar.price.focused then bar.price:ClearFocus() end        -- grava no encantamento de antes
        bar.priceOf = recipe
    end
    bar.price:SetShown(enchant)
    bar.priceLabel:SetShown(enchant)
    bar.priceLabel:SetText("Meu preço")
    if enchant and not bar.price.focused then
        local own = NS.DB().answers.prices[recipe]
        bar.price:SetValue(type(own) == "table" and own.charge ~= false and own.text or nil)
    end
    bar.fav:SetShown(r ~= nil)
    bar.fav:SetOn(r ~= nil and Do("Prof", "IsFav", recipe) == true)
    for _, b in ipairs({ bar.apply, bar.order, bar.send }) do b:SetEnabled(enchant) end
    bar.shop:SetEnabled(r ~= nil)
    local n = tonumber((Do("Queue", "Count"))) or 0
    bar.queue:SetLabel(NS.T("Desencantar") .. (n > 0 and " " .. n or ""))
    bar.row:Layout()
    bar:Show()
    ProfWindow.Place()
end

-- As duas janelas com a mesma receita. Clicou na do jogo: a pagina Encantar segue.
-- Clicou na nossa: pedimos ao jogo que abra a receita (ele mesmo a marca; mexer na
-- lista dele por aqui estragaria as caixas de confirmacao do jogo).
local ASK_WAIT = 1.5
local seen                          -- ultima receita vista na janela do jogo
local wanted                        -- { id, at } pedida por nos
local denied = false                -- o jogo bloqueou o pedido nesta sessao

-- receita marcada na janela do jogo, so com ela aberta em Encantamento
function ProfWindow.Current()
    if not host or not host:IsShown() or Do("Prof", "IsOpen") ~= true then return nil end
    return Picked()
end

local function Sync()
    local now = ProfWindow.Current()
    if not now then seen = nil return end
    if now == seen then return end
    local first = seen == nil
    if Do("Apply", "Busy") then return end      -- no meio de um encanto: segue depois
    seen = now
    if wanted and NS.Clock() - wanted.at < ASK_WAIT then return end
    if first and Do("Apply", "Selection") then return end        -- so abriu a janela: fica a escolha que ja havia
    local r = Do("Prof", "Get", now)
    if type(r) == "table" and r.slot ~= nil and r.slot ~= "other" then Do("Apply", "SelectRecipe", now) end
end

-- Dentro do clique do jogador (a funcao do jogo e protegida fora dele).
function ProfWindow.Choose(id)
    local api = C_TradeSkillUI
    local now = ProfWindow.Current()
    if not now or now == id or denied or NS.InCombat() then return false end
    if type(api) ~= "table" or type(api.OpenRecipe) ~= "function" then return false end
    wanted = { id = id, at = NS.Clock() }
    if not pcall(api.OpenRecipe, id) or denied then return false end
    -- neste cliente o pedido so vale quando a lista se refaz: repete a busca que ja esta la
    if type(api.SetRecipeItemNameFilter) == "function" then
        local list = host.CraftingPage and host.CraftingPage.RecipeList
        local box = type(list) == "table" and list.SearchBox
        local ok, text = false, nil
        if type(box) == "table" and type(box.GetText) == "function" then ok, text = pcall(box.GetText, box) end
        if not ok or NS.IsSecret(text) or type(text) ~= "string" then text = "" end
        pcall(api.SetRecipeItemNameFilter, text)
    end
    return true
end

local function Denied(_, addon, func)
    if NS.IsSecret(addon) or addon ~= "Encantador" or NS.IsSecret(func) or type(func) ~= "string" then return end
    if func:find("OpenRecipe", 1, true) then denied = true end
end
NS.On("ADDON_ACTION_BLOCKED", Denied)
NS.On("ADDON_ACTION_FORBIDDEN", Denied)

local function Follow()
    Sync()
    if bar and bar:IsShown() and Picked() ~= recipe then ProfWindow.Refresh() end
end

-- a janela do jogo nasce na primeira vez que se abre uma profissao
local function Attach()
    if host then return ProfWindow.Refresh() end
    host = Host()
    if not host then return end
    Build()
    pcall(host.HookScript, host, "OnShow", function() NS.After(0, ProfWindow.Refresh) end)
    pcall(host.HookScript, host, "OnHide", function() if bar then bar:Hide() end end)
    ticker = NS.Ticker(0.3, Follow)
    ProfWindow.Refresh()
end
function ProfWindow.Frame() return bar end

NS.On("TRADE_SKILL_SHOW", function() NS.After(0, Attach) end)
NS.Listen("PROFISSAO", function() if host then ProfWindow.Refresh() else NS.After(0, Attach) end end)
for _, signal in ipairs({ "RECEITAS", "BOLSAS", "PRECOS", "FILA", "IDIOMA" }) do
    NS.Listen(signal, function() if bar and bar:IsShown() then NS.Debounce("profwindow", 0.2, ProfWindow.Refresh) end end)
end
NS.Listen("OPCAO", function(_, section) if host and (section == "apply" or section == "ui" or section == "answers") then ProfWindow.Refresh() end end)

NS.Locale.Add({
    ["Favorita: entra no anúncio e aparece primeiro"] = "Favourite: goes in the ad and shows first",
    ["Encantar item meu"] = "Enchant my item", ["Abre a página Encantar com esta receita escolhida"] = "Opens the Enchant page with this recipe picked",
    ["Pôr no pedido"] = "Add to order", ["Põe no pedido do cliente escolhido em Pedidos"] = "Adds it to the order of the customer picked in Orders",
    ["Escolha um cliente em Pedidos primeiro."] = "Pick a customer in Orders first.", ["Posto no pedido."] = "Added to the order.",
    ["Lista de compras"] = "Shopping list", ["Soma os materiais desta receita em Compras"] = "Adds this recipe's materials to Shopping",
    ["Materiais na lista de Compras."] = "Materials added to the shopping list.",
    ["Mandar materiais"] = "Send materials", ["Manda os materiais com link para um canal ou para a caixa de chat"] = "Sends the linked materials to a channel or to the chat box",
    ["Abre a janela da fila de desencantar"] = "Opens the disenchant queue window", ["Abrir Encantador"] = "Open Encantador", ["Abre a janela principal"] = "Opens the main window",
    ["Clique numa receita"] = "Click a recipe", ["Materiais: %s (est.)"] = "Materials: %s (est.)", ["Materiais: sem preço"] = "Materials: no price",
    ["+ %d sem preço"] = "+ %d without a price", ["dá para fazer %d"] = "can make %d",
})
