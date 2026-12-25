-- Encantador - coluna de receitas, usada por Pedidos, Encantar e Compras.
-- Contrato em docs/arq/60-ui.md, secao 4.
--
--   local col = NS.UI.Recipes.Build(parent, opts)     -- quadro; ocupa o parent inteiro
--   col:Refresh()                                     -- a PAGINA chama, no Refresh dela
--
-- A coluna nao ouve sinal nenhum do addon: quem a usa chama col:Refresh() (barato:
-- so desenha as linhas visiveis). Largura minima util: 300.
--
-- opts (todos opcionais):
--   mode = "pedido" (padrao) | "encantar" | "compras"
--       pedido:   botao "+" poe no pedido do cliente; clique abre os detalhes.
--       encantar: sem botao; o clique escolhe a receita (opts.onClick / isSelected).
--       compras:  botao "+ Lista" (Shift = 5) -> Shop.Add; clique abre os detalhes.
--   getKey() -> chave do cliente em foco. Padrao: o de Orders.Selected().
--   source() -> { receita, ... }  no lugar de Prof.All({ learned = true }): qualquer
--       lista de fichas com .id e .slot (ex.: Apply.Recipes(filtro)). A ordem e
--       refeita pela coluna, a nao ser com keepOrder = true.
--   filter(receita) -> bool: corte a mais, depois da peca, do modo e da busca.
--   onClick(receita, botao, mods) -> true se a tela tratou o clique; qualquer outro
--       retorno deixa o clique padrao agir. mods = { shift=, ctrl=, alt= } (bool).
--       No modo "encantar" o clique esquerdo sem tecla so chama onClick.
--   onHover(receita ou nil): entrou / saiu da linha.
--   isSelected(receita) -> bool: linha acesa.
--   note(receita) -> texto, cor: etiqueta a mais na 2a linha (cor = chave da
--       paleta; ex.: "não sobe mais a perícia", "grey").
--   titleColor(receita) -> chave da paleta para o nome (ex.: dificuldade) ou nil.
--   extra = function(parent) -> widget: uma faixa sua entre os chips e a busca (ex.:
--       chips de dificuldade). Kit.Flow serve: a coluna ajusta largura e altura.
--   title = "Receitas"; emptyText = texto quando opts.filter/source tirou tudo.
--
-- Metodos e campos:
--   col:SetFilter({ mode = "todas"|"favoritas"|"pedidas"|"outras", slot = "chest" ou
--       false (tira), text = "...", sort = "forca"|"nivel"|"slot"|"atributo"|"nome" })
--       So muda o que vier; atualiza. col:GetFilter() -> copia do que vale agora.
--   col:Items() -> fichas na tela, na ordem. col:Expand(id ou nil) abre os detalhes.
--   col.list (Kit.List), col.search (Kit.EditBox), col.empty (Kit.Empty).
-- Atalho: Recipes.Attach(parent, mode) = Build(parent, { mode = mode }).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local Recipes = {}
NS.UI.Recipes = Recipes

local type, pairs, ipairs, tostring, tonumber = type, pairs, ipairs, tostring, tonumber
local floor, max, min = math.floor, math.max, math.min

-- ultima ordem escolhida (vale pras tres telas)
NS.Defaults("receitas", { sort = "forca" })

local SORTS = { { "forca", "Mais fortes" }, { "nivel", "Nível da receita" }, { "slot", "Peça" },
    { "atributo", "Atributo" }, { "nome", "Nome" } }
local MODES = { { "todas", "Todas" }, { "favoritas", "Favoritas" }, { "pedidas", "Pedidas" }, { "outras", "Outras" } }
-- nome curto: cabe no chip; o inteiro vai na dica
local SLOTS = { { "chest", "Peito" }, { "cloak", "Capa" }, { "bracer", "Braço" }, { "gloves", "Luvas" }, { "boots", "Botas" },
    { "weapon", "Arma" }, { "2h", "2 mãos" }, { "shield", "Escudo" }, { "neck", "Colar" }, { "offhand", "Mão sec." },
    { "ring", "Anel", true }, { "head", "Cabeça", true }, { "legs", "Pernas", true }, { "shoulder", "Ombros", true } }

local ICONS = "Interface\\Icons\\"
local SLOT_ICON = {
    chest = "INV_Chest_Cloth_17", cloak = "INV_Misc_Cape_18", bracer = "INV_Bracer_07", gloves = "INV_Gauntlets_17",
    boots = "INV_Boots_05", weapon = "INV_Sword_27", ["2h"] = "INV_Axe_09", shield = "INV_Shield_04",
    neck = "INV_Jewelry_Necklace_07", offhand = "INV_Misc_Orb_01", ring = "INV_Jewelry_Ring_03",
    head = "INV_Helmet_08", legs = "INV_Pants_08", shoulder = "INV_Shoulder_09", other = "INV_Misc_Rune_01",
}
-- aro do icone pela familia do atributo
local STAT_COLOR = {
    strength = { 0.74, 0.26, 0.16 }, agility = { 0.36, 0.60, 0.18 }, stamina = { 0.84, 0.56, 0.14 },
    intellect = { 0.22, 0.44, 0.82 }, spirit = { 0.36, 0.66, 0.70 }, mana = { 0.18, 0.34, 0.72 }, mp5 = { 0.18, 0.34, 0.72 },
    health = { 0.72, 0.14, 0.16 }, ["all stats"] = { 0.90, 0.72, 0.24 }, ["spell power"] = { 0.56, 0.32, 0.76 },
    healing = { 0.90, 0.82, 0.52 }, ["all resistance"] = { 0.52, 0.38, 0.66 },
}
local SCHOOL_COLOR = {
    fire = { 0.86, 0.36, 0.10 }, frost = { 0.38, 0.68, 0.90 }, nature = { 0.30, 0.64, 0.26 },
    shadow = { 0.44, 0.26, 0.60 }, arcane = { 0.70, 0.46, 0.82 }, holy = { 0.90, 0.82, 0.42 },
}
local OTHER_COLOR = { 0.46, 0.43, 0.38 }

-------------------------------------------------------------------------------
-- Ajudas
-------------------------------------------------------------------------------
-- NS[mod][fn](...) se existir; erro de um modulo vira nil, nunca derruba a tela.
local function Do(mod, fn, ...)
    local m = NS[mod]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b, c = NS.Safe(m[fn], ...)
    if ok then return a, b, c end
end

local function Table(v) return type(v) == "table" and v or {} end
local function UI() return NS.DB().ui end

local function Mods()
    return { shift = IsShiftKeyDown and IsShiftKeyDown() or false, ctrl = IsControlKeyDown and IsControlKeyDown() or false,
        alt = IsAltKeyDown and IsAltKeyDown() or false }
end

local function StatColor(r)
    local stat = Table(Table(r.stats)[1])
    local word = type(stat.word) == "string" and stat.word or ""
    return STAT_COLOR[word] or SCHOOL_COLOR[word:match("^%a+") or ""] or OTHER_COLOR
end

local function Warn(text)
    NS.Kit.Toast(NS.T(tostring(text or "não deu certo")), "warn")
    return false
end

local function OrderOf(col)
    if col.opts.getKey then
        local ok, key = NS.Safe(col.opts.getKey)
        return ok and key and Do("Orders", "Get", key) or nil
    end
    return Do("Orders", "Selected")
end

-- parceiro da troca aberta: nome, chave
local function Partner()
    local s = Table(Do("Trade", "State"))
    if s.open and type(s.name) == "string" then return s.name, s.key end
end

local function LineOf(order, id)
    return type(order) == "table" and Table(order.items)[id] or nil
end

-- { [id] = "pediu" | "talvez" }, e quantos
local function AskedBy(order)
    local set, n = {}, 0
    if type(order) ~= "table" then return set, 0 end
    for _, f in ipairs({ "ids", "asked", "maybe" }) do
        for _, id in ipairs(Table(order[f])) do
            if not set[id] and Do("Prof", "Learned", id) then
                set[id] = f == "maybe" and "talvez" or "pediu"
                n = n + 1
            end
        end
    end
    return set, n
end

-------------------------------------------------------------------------------
-- O que cada clique faz
-------------------------------------------------------------------------------
local function AddTo(col, id)
    local order = OrderOf(col)
    if not order and not col.opts.getKey then order = Do("Orders", "EnsureTarget") end
    if not order then return Warn("Escolha um cliente na lista (ou mire num jogador) primeiro.") end
    Do("Orders", "Add", order.key, id, 1)
end

local function RemoveFrom(col, id)
    local order = OrderOf(col)
    if not order then return Warn("Nenhum cliente escolhido.") end
    if not LineOf(order, id) then return Warn("Isto não está no pedido dele.") end
    Do("Orders", "Set", order.key, id, 0)
end

local function AddToPartner(id)
    local name = Partner()
    if not name then return Warn("Nenhuma troca aberta.") end
    local order = Do("Orders", "Ensure", name, "troca")
    if order then Do("Orders", "Add", order.key, id, 1) end
end

local function RemoveFromPartner(id)
    local name, key = Partner()
    if not name then return Warn("Nenhuma troca aberta.") end
    if not LineOf(Do("Orders", "Get", key or name), id) then return Warn("Isto não está no pedido dele.") end
    Do("Orders", "Set", key or name, id, 0)
end

local function MatsVars(id)
    return { enchant = id, mats = Table(Table(Do("Prof", "Get", id)).reagents) }
end

local function SendMats(col, id)
    local order = OrderOf(col)
    if not order then return Warn("Nenhum cliente escolhido.") end
    local ok, why = Do("Msg", "Send", "recipe", { name = order.name }, MatsVars(id), { route = "auto" })
    if not ok then return Warn(why) end
end

-- what = "link" ou "mats"; where = chave de Msg.Places() ou "caixa"
local function PostTo(id, what, where)
    local text = what == "link" and Do("Prof", "Link", id) or Do("Msg", "Fill", Do("Msg", "Get", "recipe"), MatsVars(id))
    local ok, why = Do("Msg", "Post", text, where)
    if not ok then return Warn(why) end
end

-- "Mandar para...": menu dos canais, aberto depois que o primeiro menu fechou
local function PlacesMenu(owner, title, pick, noGuild)
    NS.After(0, function()
        local rows = { { label = title, title = true }, { label = "Caixa de chat", onClick = function() pick("caixa") end } }
        for _, p in ipairs(Table(Do("Msg", "Places"))) do
            local guild = noGuild and p.key == "GUILD"
            rows[#rows + 1] = { label = p.label, disabled = guild or not p.enabled,
                tip = guild and "O link do livro não abre no chat da guilda." or nil,
                onClick = function() pick(p.key) end }
        end
        NS.Kit.Menu(owner, rows)
    end)
end

local function BookMenu(col, owner)
    local order = OrderOf(col)
    local function Pick(where)
        local text = Do("Msg", "Fill", Do("Msg", "Get", "book"))
        local link = Do("Prof", "Book", 1)
        if not link then return Warn("Link do livro ainda não lido: abra Encantamento uma vez.") end
        if type(text) ~= "string" or text == "" then text = link end
        local ok, why = Do("Msg", "Post", text, where)
        if not ok then Warn(why) end
    end
    local rows = {
        { label = "Mandar o link do meu livro", title = true },
        { label = order and NS.T("Sussurrar para %s", order.name) or "Sussurrar para o cliente", disabled = not order,
            onClick = function()
                local ok, why = Do("Orders", "Send", order.key, "livro")
                if not ok then Warn(why) end
            end },
        { label = "Caixa de chat", onClick = function() Pick("caixa") end },
        { label = "Outro lugar...", onClick = function() PlacesMenu(owner, "Mandar o livro para", Pick, true) end },
    }
    NS.Kit.Menu(owner, rows)
end

local function RowMenu(col, id, row)
    local order, partner = OrderOf(col), Partner()
    local line = LineOf(order, id)
    local who = order and order.name
    local shop = NS.Shop and NS.Shop.Add
    local hidden = Do("Prof", "IsHidden", id)
    local rows = {
        { label = Do("Prof", "Label", id) or "?", title = true },
        { label = who and NS.T("Pôr no pedido de %s", who) or "Pôr no pedido", disabled = not who, onClick = function() AddTo(col, id) end },
        line and { label = NS.T("Tirar do pedido de %s", who), onClick = function() RemoveFrom(col, id) end },
        partner and { label = NS.T("Pôr na troca com %s", partner), onClick = function() AddToPartner(id) end },
        partner and { label = NS.T("Tirar da troca com %s", partner), onClick = function() RemoveFromPartner(id) end },
        { label = who and NS.T("Mandar materiais para %s", who) or "Mandar materiais ao cliente", disabled = not who,
            onClick = function() SendMats(col, id) end },
        { label = "Materiais em...", onClick = function()
            PlacesMenu(row, "Mandar os materiais para", function(where) PostTo(id, "mats", where) end)
        end },
        { label = "Link em...", onClick = function()
            PlacesMenu(row, "Mandar o link para", function(where) PostTo(id, "link", where) end)
        end },
        shop and { label = "Pôr na lista de compras", onClick = function() Do("Shop", "Add", id, 1) end },
        { label = "Favorita", checked = Do("Prof", "IsFav", id) == true, onClick = function() Do("Prof", "ToggleFav", id) col:Refresh() end },
        { label = "Alto valor", checked = Do("Prof", "IsHigh", id) == true, tip = "Marca com destaque na lista e na barra da troca.",
            onClick = function() Do("Prof", "SetHigh", id, not Do("Prof", "IsHigh", id)) col:Refresh() end },
        { label = "Limite...", tip = "Quantas vezes ainda faço para clientes.", onClick = function() NS.After(0, function() col:EditLimit(id, row) end) end },
        { label = hidden and "Mostrar de novo" or "Ocultar esta receita", tip = "As ocultas ficam em Opções > Receitas.",
            onClick = function() Do("Prof", "SetHidden", id, not hidden) col:Refresh() end },
    }
    local clean = {}
    for _, r in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 }) do if rows[r] then clean[#clean + 1] = rows[r] end end
    NS.Kit.Menu(row, clean)
end

local function Main(col, id, mods)
    if col.mode == "compras" then
        Do("Shop", "Add", id, mods.shift and 5 or 1)
        col:Refresh()
    else
        AddTo(col, id)
    end
end

local function Click(col, r, button, row)
    local mods, id = Mods(), r.id
    if col.opts.onClick then
        local ok, done = NS.Safe(col.opts.onClick, r, button, mods)
        if ok and done == true then return end
    end
    if button == "RightButton" then
        if not mods.shift then return RowMenu(col, id, row) end
        local link = Do("Prof", "Link", id)
        local insert = ChatEdit_InsertLink or (ChatFrameUtil and ChatFrameUtil.InsertLink)
        local ok, put = false, false
        if link and insert then ok, put = pcall(insert, link) end
        if not (ok and put) then PostTo(id, "link", "caixa") end
        return
    end
    if mods.ctrl and mods.alt then return RemoveFromPartner(id) end
    if mods.alt then return AddToPartner(id) end
    if mods.ctrl then return RemoveFrom(col, id) end
    if mods.shift then return SendMats(col, id) end
    if col.mode ~= "encantar" then col:Expand(col.open ~= id and id or nil) end
end

-------------------------------------------------------------------------------
-- Dica da linha: muda com a tecla apertada
-------------------------------------------------------------------------------
local hot                       -- { col, item, row } da linha embaixo do mouse

local function MatLines(r)
    local out = {}
    for _, m in ipairs(Table(r.reagents)) do
        local have = Do("Bags", "Count", m.id) or 0
        local price = Do("Prices", "Get", m.id)
        out[#out + 1] = { id = m.id, have = have, need = m.count, name = Do("Mats", "Name", m.id) or ("#" .. tostring(m.id)),
            price = price and price * m.count or nil }
    end
    return out
end

local function Hint(col, mods)
    if mods.ctrl and mods.alt then return "Ctrl+Alt+clique: tira do parceiro da troca" end
    if mods.alt then return "Alt+clique: põe no pedido do parceiro da troca" end
    if mods.ctrl then return "Ctrl+clique: tira do pedido do cliente" end
    if mods.shift then return "Shift+clique: manda os materiais ao cliente", "Shift+direito: link no chat" end
    return col.mode == "encantar" and "Clique: escolhe esta receita" or "Clique: abre os detalhes",
        "Direito: tudo que dá para fazer. Segure Shift, Ctrl ou Alt para ver os atalhos."
end

local function ShowTip()
    if not hot or not GameTooltip then return end
    local col, r = hot.col, hot.item
    GameTooltip:SetOwner(hot.row, "ANCHOR_RIGHT")
    GameTooltip:SetText(tostring(Do("Prof", "Label", r.id) or r.name or "?"), 1, 0.82, 0, 1, true)
    local full = Do("Prof", "Full", r.id)
    if type(full) == "string" and full ~= "" then GameTooltip:AddLine(full, 1, 1, 1, true) end
    local mats = MatLines(r)
    if #mats == 0 then GameTooltip:AddLine(NS.T("materiais ainda não lidos"), 0.75, 0.75, 0.75, true) end
    for _, m in ipairs(mats) do
        local good = m.have >= m.need
        GameTooltip:AddDoubleLine(string.format("%d/%d  %s", m.have, m.need, m.name), m.price and NS.Money(m.price) or "?",
            good and 0.5 or 1, good and 0.9 or 0.6, good and 0.55 or 0.5, 1, 0.92, 0.74)
    end
    if #mats > 0 then
        GameTooltip:AddDoubleLine(NS.T("Custo (est.)"), tostring(Do("Prices", "CostText", r.reagents) or "?"), 1, 0.82, 0, 1, 0.92, 0.74)
    end
    if r.skill then GameTooltip:AddDoubleLine(NS.T("Perícia"), tostring(r.skill), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9) end
    if not r.learned then GameTooltip:AddLine(NS.T("ainda não aprendida"), 1, 0.55, 0.48, true) end
    local a, b = Hint(col, Mods())
    GameTooltip:AddLine(NS.T(a), 0.6, 0.85, 0.6, true)
    if b then GameTooltip:AddLine(NS.T(b), 0.6, 0.85, 0.6, true) end
    GameTooltip:Show()
end

NS.On("MODIFIER_STATE_CHANGED", function() if hot and hot.row:IsVisible() then ShowTip() end end)

-------------------------------------------------------------------------------
-- Linhas
-------------------------------------------------------------------------------
local PAD, TEXT_X = 6, 60       -- margem de cima; onde comeca o texto (estrela + icone)

local function LineHeights()
    return NS.Kit.TextHeight("Ag", 13, 400), NS.Kit.TextHeight("Ag", 11, 400)
end

local function Colored(text, color) return NS.Kit.Hex(color) .. NS.T(text) .. "|r" end

-- 2a linha: peca, nome do efeito e as etiquetas
local function SubText(col, r)
    local out = {}
    local order = col.mode ~= "compras" and col.order or nil
    local line = LineOf(order, r.id)
    local asked = col.asked[r.id]
    if line then out[#out + 1] = Colored(NS.T("no pedido %d/%d", line.done, line.want), "green")
    elseif asked then out[#out + 1] = Colored(asked, asked == "pediu" and "green" or "amber") end
    if col.mode == "compras" then
        local n = Do("Shop", "Get", r.id) or 0
        if n > 0 then out[#out + 1] = Colored(NS.T("na lista: %d", n), "green") end
    end
    local limit = Do("Prof", "Limit", r.id)
    if limit == 0 then out[#out + 1] = Colored("desligada", "red")
    elseif limit then out[#out + 1] = Colored(NS.T(limit == 1 and "resta %d" or "restam %d", limit), "amber") end
    if col.opts.note then
        local ok, text, color = NS.Safe(col.opts.note, r)
        if ok and text and text ~= "" then out[#out + 1] = Colored(text, color or "dim") end
    end
    table.insert(out, 1, tostring(Do("Vocab", "SlotLabel", r.slot) or ""))
    if #out > 1 then return table.concat(out, " · ") end
    local short = Do("Prof", "Short", r.id)
    if type(r.effect) == "string" and r.effect ~= "" and r.effect ~= short then out[#out + 1] = r.effect end
    return table.concat(out, " · ")
end

local function DetailText(r)
    local out = {}
    local full = Do("Prof", "Full", r.id)
    if type(full) == "string" and full ~= "" then out[1] = strtrim((full:gsub("[\r\n]+", " "))) end
    for _, m in ipairs(MatLines(r)) do
        out[#out + 1] = NS.Kit.Hex(m.have >= m.need and "green" or "red") .. string.format("%d/%d", m.have, m.need) .. "|r  "
            .. m.name .. (m.price and "  " .. NS.Kit.Hex("dim") .. NS.Money(m.price) .. "|r" or "")
    end
    if #Table(r.reagents) == 0 then out[#out + 1] = NS.T("materiais ainda não lidos") end
    return table.concat(out, "\n")
end

local function RowHeight(col, r, width)
    local a, b = LineHeights()
    local h = PAD + max(a + 2 + b, 28) + PAD
    if col.open == r.id then h = h + NS.Kit.TextHeight(DetailText(r), 11, width - 20) + 8 end
    return h
end

local function MakeRow(col, row)
    local Kit = NS.Kit
    row.star = Kit.IconButton(row, "star", 18, nil, function()
        if row.item then
            Do("Prof", "ToggleFav", row.item.id)
            col:Refresh()
        end
    end)
    row.star:SetTip(function() return row.item and Do("Prof", "IsFav", row.item.id) and "Tirar das favoritas" or "Pôr nas favoritas" end,
        "As favoritas vêm primeiro e entram no anúncio.")
    row.back = Kit.Fill(row, OTHER_COLOR, 1, "ARTWORK")
    row.back:SetSize(28, 28)
    row.back:SetPoint("TOPLEFT", 26, -PAD)
    row.icon = row:CreateTexture(nil, "OVERLAY")
    row.icon:SetPoint("TOPLEFT", row.back, "TOPLEFT", 2, -2)
    row.icon:SetPoint("BOTTOMRIGHT", row.back, "BOTTOMRIGHT", -2, 2)
    row.star:SetPoint("TOPLEFT", 5, -(PAD + 5))
    row.sub = Kit.Text(row, 11, "dim")
    row.uses = Kit.Text(row, 11, "dim", "RIGHT")
    row.coin = row:CreateTexture(nil, "OVERLAY", nil, 2)
    row.coin:SetSize(13, 13)
    row.detail = Kit.Text(row, 11, "text"):Wrap()
    if col.mode ~= "encantar" then
        row.add = Kit.Button(row, "+", col.mode == "compras" and 64 or 36, 24, function()
            if row.item then Main(col, row.item.id, Mods()) end
        end, nil, "primary")
        row.add:SetTip(col.mode == "compras" and "Põe na lista de compras" or "Põe no pedido do cliente",
            col.mode == "compras" and "Shift: põe 5 de uma vez." or "Ctrl+clique na linha tira.")
        row:Place(row.add, "act", "RIGHT", 0, PAD + 2)
    end
end

local function DrawRow(col, row, r)
    local Kit = NS.Kit
    local a, b = LineHeights()
    local id = r.id
    local off = Do("Prof", "Limit", id) == 0
    local cells = row.cells
    local color
    if col.opts.titleColor then
        local ok, key = NS.Safe(col.opts.titleColor, r)
        color = ok and key or nil
    end
    cells.name:SetText(tostring(Do("Prof", "Short", id) or r.name or "?"))
    cells.name:SetColor(off and "grey" or color or "text")
    cells.cost:SetText(#Table(r.reagents) > 0 and Do("Prices", "CostText", r.reagents) or "")
    cells.cost:SetColor("dim")
    -- moeda ao lado do nome: receita de alto valor
    local high = Do("Prof", "IsHigh", id) == true
    row.coin:SetShown(high)
    if high then
        Kit.SetIcon(row.coin, "coin", "amber")
        row.coin:ClearAllPoints()
        row.coin:SetPoint("LEFT", cells.name, "LEFT", min(cells.name:GetWidth() - 13, math.ceil(Kit.TextWidth(cells.name)) + 4), 0)
    end
    row.star:SetOn(Do("Prof", "IsFav", id) == true)
    row.back:SetFill(StatColor(r), 1)
    Kit.SetIcon(row.icon, ICONS .. (SLOT_ICON[r.slot or "other"] or SLOT_ICON.other))
    row.icon:SetDesaturated(off)

    local usesW = col.list:ColumnWidth("cost")
    row.uses:ClearAllPoints()
    row.uses:SetPoint("TOPRIGHT", cells.cost, "TOPRIGHT", 0, -(a + 2))
    local uses = Do("Prof", "BoPLeft", id)
    if uses == nil then uses = Do("Prof", "Craftable", id) or 0 end
    row.uses:SetText(uses > 0 and NS.T(uses == 1 and "%d uso" or "%d usos", uses) or "")
    row.uses:Fit(usesW)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", TEXT_X, -(PAD + a + 2))
    row.sub:SetText(SubText(col, r))
    if uses > 0 then usesW = min(usesW, math.ceil(Kit.TextWidth(row.uses)) + 2) else usesW = 0 end
    row.sub:Fit(max(20, row:GetWidth() - TEXT_X - 8 - usesW - 8 - (row.add and col.list:ColumnWidth("act") + 8 or 0)))

    local open = col.open == id
    row.detail:SetShown(open)
    if open then
        row.detail:ClearAllPoints()
        row.detail:SetPoint("TOPLEFT", 10, -(PAD + max(a + 2 + b, 28) + 6))
        row.detail:SetWidth(row:GetWidth() - 20)
        row.detail:SetText(DetailText(r))
    end
    if row.add then
        row.add:SetLabel(col.mode == "compras" and "+ Lista" or (LineOf(col.order, id) and "+1" or "+"))
    end
end

-------------------------------------------------------------------------------
-- O que entra na lista
-------------------------------------------------------------------------------
-- -> fichas, contagem por peca, total de receitas
local function Collect(col)
    local f, all = col.filter, nil
    if col.opts.source then
        local ok, list = NS.Safe(col.opts.source)
        all = ok and Table(list) or {}
    else
        all = Table(Do("Prof", "All", { learned = true }))
    end
    local rank
    if f.text ~= "" and strtrim(f.text) ~= "" then
        rank = {}
        local found = Do("Match", "Search", f.text, nil, true)
        if type(found) ~= "table" then          -- sem o Match: procura simples
            found = {}
            for _, r in ipairs(Table(Do("Prof", "All", { learned = true, text = f.text }))) do found[#found + 1] = r.id end
        end
        for i, id in ipairs(found) do rank[id] = i end
    end
    local counts, out = {}, {}
    for _, r in ipairs(all) do
        if type(r) == "table" and r.id then
            local slot = r.slot or "other"
            counts[slot] = (counts[slot] or 0) + 1
            local keep = not f.slot or slot == f.slot
            if f.mode == "favoritas" then keep = keep and Do("Prof", "IsFav", r.id) == true
            elseif f.mode == "pedidas" then keep = keep and col.asked[r.id] ~= nil
            elseif f.mode == "outras" then keep = slot == "other" end
            if rank and not rank[r.id] then keep = false end
            if keep and col.opts.filter then
                local ok, v = NS.Safe(col.opts.filter, r)
                keep = ok and v and true or false
            end
            if keep then out[#out + 1] = r end
        end
    end
    if not col.opts.keepOrder and not rank then out = Table(Do("Prof", "Sort", out, NS.DB().receitas.sort)) end
    if rank or col.mode ~= "compras" then
        local slots = Table(Table(col.order).slots)
        local place, at = {}, {}
        for i, r in ipairs(out) do
            at[r] = rank and rank[r.id] or i
            local fav = NS.DB().receitas.favFirst ~= false and Do("Prof", "IsFav", r.id)
            place[r] = (rank or col.opts.keepOrder) and 0 or col.asked[r.id] and 1 or fav and 2 or slots[r.slot or ""] and 3 or 4
        end
        table.sort(out, function(x, y)
            if place[x] ~= place[y] then return place[x] < place[y] end
            return at[x] < at[y]
        end)
    end
    return out, counts, #all
end

-- Texto e botao do estado vazio; nil = ha linhas.
local function EmptyState(col, shown, total)
    if shown > 0 then return nil end
    local f = col.filter
    if total == 0 and not (col.opts.source and (Do("Prof", "Count") or 0) > 0) then
        return "Ainda não li as suas receitas. Abra a janela de Encantamento uma vez: a partir daí elas ficam guardadas.",
            "Abrir Encantamento", function() Do("Prof", "Update", true) end
    end
    if strtrim(f.text) ~= "" then
        return "Nenhuma receita com essas palavras.", "Limpar busca", function() col:SetFilter({ text = "" }) end
    end
    local function All() col:SetFilter({ mode = "todas", slot = false }) end
    if f.mode == "pedidas" then
        return col.order and "Este cliente ainda não disse qual encantamento quer." or "Escolha um cliente para ver o que ele pediu.",
            "Ver todas", All
    end
    if f.mode == "favoritas" then return "Nenhuma favorita aqui. Clique na estrela de uma receita para guardar.", "Ver todas", All end
    if col.opts.emptyText and not f.slot then return col.opts.emptyText end
    return "Nenhuma receita aqui.", "Ver todas", All
end

-------------------------------------------------------------------------------
-- Montagem
-------------------------------------------------------------------------------
-- Fila de ponta a ponta numa pilha: muda de altura e a pilha acompanha.
local function WideFlow(stack, parent, before)
    local flow = NS.Kit.Flow(parent, 200, 4)
    flow:HookScript("OnSizeChanged", NS.Wrap(function() stack:Layout() end))
    stack:Add(flow, before, 0, true)
    return flow
end

-- Texto numa caixa, pra ficar alinhado com botoes numa fila.
local function Caption(flow, size, h)
    local f = CreateFrame("Frame", nil, flow)
    f:SetSize(10, h)
    f.text = NS.Kit.Text(f, size, "gold")
    f.text:SetPoint("LEFT")
    function f:Set(text)
        self.text:SetText(text)
        self:SetSize(math.ceil(NS.Kit.TextWidth(self.text)) + 10, max(h, NS.Kit.TextHeight("Ag", size, 400)))
    end
    return f
end

local function BuildHead(col, head, stack)
    local Kit = NS.Kit
    local flow = WideFlow(stack, head)
    col.caption = flow:Add(Caption(flow, 14, 22))
    col.update = flow:Add(Kit.Button(flow, "Atualizar", nil, 22, function() Do("Prof", "Update", true) end))
    col.update:SetTip("Lê as suas receitas de novo", function()
        if NS.Char().prof.stale then return "Você aprendeu algo que ainda não li: clique para abrir Encantamento." end
        return "Abre a janela de Encantamento por um instante."
    end)
    col.book = flow:Add(Kit.Button(flow, "Livro", nil, 22, function(self) BookMenu(col, self) end))
    col.book:SetTip("Manda o link do meu livro", "Escolha para quem: o cliente, a caixa de chat ou um canal.")
end

local function BuildSlots(col, head, stack)
    local Kit = NS.Kit
    local flow = WideFlow(stack, head, 6)
    col.slotFlow, col.slotChips = flow, {}
    col.fold = flow:Add(Kit.Button(flow, "Peças", nil, 22, function()
        UI().slotsFolded = not UI().slotsFolded
        col:Refresh()
    end, nil, "quiet"))
    col.fold:SetTip("Mostra ou esconde as peças")
    for i, s in ipairs(SLOTS) do
        local key = s[1]
        local b = Kit.Button(flow, s[2], nil, 22, function()
            col:SetFilter({ slot = col.filter.slot ~= key and key or false, mode = col.filter.mode == "outras" and "todas" or nil })
        end, nil, "quiet")
        b:SetTip(function() return Do("Vocab", "SlotLabel", key) or key end, "Só as receitas desta peça. Clique de novo para tirar.")
        flow:Add(b)
        col.slotChips[i] = b
    end
end

local function BuildModes(col, head, stack)
    local Kit = NS.Kit
    local flow = WideFlow(stack, head, 6)
    col.modeChips = {}
    for _, m in ipairs(MODES) do
        local key = m[1]
        local b = Kit.Button(flow, m[2], nil, 22, function()
            col:SetFilter({ mode = key, slot = key == "outras" and false or nil })
        end, nil, "quiet")
        b:SetTip(key == "pedidas" and "O que o cliente escolhido pediu" or key == "outras" and "Bastões, óleos e o que não vai em peça"
            or key == "favoritas" and "As marcadas com a estrela" or "Todas as receitas")
        flow:Add(b)
        col.modeChips[key] = b
    end
end

local function BuildSearch(col, head, stack)
    local Kit = NS.Kit
    local bar = CreateFrame("Frame", nil, head)
    bar:SetHeight(24)
    local list = {}
    for i, s in ipairs(SORTS) do list[i] = { value = s[1], label = s[2] } end
    col.sort = Kit.Dropdown(bar, 124, list, function() return NS.DB().receitas.sort end, function(v) col:SetFilter({ sort = v }) end,
        "Ordem da lista. O que o cliente pediu e as favoritas vêm antes.")
    col.sort:SetPoint("RIGHT")
    col.search = Kit.EditBox(bar, 120, 24, { placeholder = "Procurar", maxLetters = 60, onChange = function(text, user)
        if user and text ~= col.filter.text then
            col.filter.text = text
            NS.Debounce("recipes.search", 0.15, function() col:Refresh() end)
        end
    end })
    col.search:SetPoint("LEFT")
    col.search:SetPoint("RIGHT", col.sort, "LEFT", -6, 0)
    Kit.Tooltip(col.search, "Procurar", "Nome, efeito ou apelido: \"stam bracer\", \"crusader\".")
    stack:Add(bar, 6, 0, true)
end

-- Quadrinho do limite: vazio = sem limite, 0 = desligada, n = faz n
local function BuildLimit(col)
    local Kit = NS.Kit
    local f = Kit.Panel(col, 250, 120, { small = true })
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:Hide()
    local stack = Kit.Stack(f.body, 6)
    f.name = stack:Add(Kit.Text(f.body, 13, "gold"))
    f.help = stack:Add(Kit.Text(f.body, 11, "dim"):Wrap(226))
    f.help:SetText("Quantas vezes ainda faço para clientes. Vazio: sem limite. 0: desligada.")
    local flow = Kit.Flow(f.body, 226, 6)
    f.box = flow:Add(Kit.EditBox(flow, 70, 24, { numeric = true, maxLetters = 4, placeholder = "sem", onEnter = function() f:Save() end }))
    f.save = flow:Add(Kit.Button(flow, "Salvar", nil, 24, function() f:Save() end, "Guarda o limite", "primary"))
    f.cancel = flow:Add(Kit.Button(flow, "Cancelar", nil, 24, function() f:Hide() end, "Fecha sem mudar"))
    stack:Add(flow)
    stack.onHeight = function(h) f:SetHeight(h + 24) end
    function f:Save()
        if self.id then Do("Prof", "SetLimit", self.id, self.box:GetValue()) end
        self:Hide()
        col:Refresh()
    end
    f:HookScript("OnShow", NS.Wrap(function() flow:Layout() stack:Layout() end))
    f.stack = stack
    return f
end

local function AddMethods(col)
    function col:EditLimit(id, row)
        self.limit = self.limit or BuildLimit(self)
        local f = self.limit
        f.id = id
        f.name:SetText(Do("Prof", "Label", id) or "?")
        f.name:Fit(226)
        f.box:SetValue(Do("Prof", "Limit", id))
        f:ClearAllPoints()
        if row and row:IsVisible() then f:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", -10, -2) else f:SetPoint("CENTER") end
        f:Show()
        f.stack:Layout()
        f.box:SetFocus()
    end

    function col:GetFilter()
        return { mode = self.filter.mode, slot = self.filter.slot, text = self.filter.text, sort = NS.DB().receitas.sort }
    end

    function col:SetFilter(new)
        new = Table(new)
        local f = self.filter
        if new.mode ~= nil then f.mode = new.mode end
        if new.slot ~= nil then f.slot = new.slot or nil end
        if new.sort ~= nil then
            NS.DB().receitas.sort = new.sort
            self.sort:Refresh()
        end
        if new.text ~= nil then
            f.text = tostring(new.text)
            self.search:SetValue(f.text)
        end
        self:Refresh()
    end

    function col:Items() return self.list:GetItems() end

    function col:Expand(id)
        self.open = id
        self.list:Refresh()
    end

    function col:Refresh() Recipes._Refresh(self) end
end

function Recipes.Build(parent, opts)
    local Kit = NS.Kit
    local col = CreateFrame("Frame", nil, parent)
    col:SetAllPoints(parent)
    col.opts = Table(opts)
    col.mode = col.opts.mode or "pedido"
    col.filter = { mode = "todas", slot = nil, text = "" }
    col.asked = {}
    AddMethods(col)

    local head = CreateFrame("Frame", nil, col)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(120)
    local stack = Kit.Stack(head, 6)
    col.head, col.stack = head, stack
    BuildHead(col, head, stack)
    BuildSlots(col, head, stack)
    BuildModes(col, head, stack)
    if type(col.opts.extra) == "function" then
        local ok, w = NS.Safe(col.opts.extra, head)
        if ok and type(w) == "table" then
            w:HookScript("OnSizeChanged", NS.Wrap(function() stack:Layout() end))
            stack:Add(w, 6, 0, true)
        end
    end
    BuildSearch(col, head, stack)

    col.hidden = Kit.Link(col, "", function()
        local main = NS.UI.Main
        if main and main.OpenSetting then NS.Safe(main.OpenSetting, "ocultas") end
    end, "Abre Opções > Receitas, onde as ocultas voltam.")
    col.hidden:SetPoint("BOTTOMLEFT", 2, 0)

    local area = CreateFrame("Frame", nil, col)
    area:SetPoint("BOTTOMRIGHT")
    area:SetPoint("TOPLEFT", 0, -126)
    col.area = area
    col.list = Kit.List(area, {
        columns = {
            { key = "name", flex = true, minWidth = 165, pad = TEXT_X - 8, top = PAD, size = 13 },
            { key = "cost", width = 62, align = "RIGHT", top = PAD, size = 12, color = "dim" },
            col.mode ~= "encantar" and { key = "act", width = col.mode == "compras" and 64 or 36 } or nil,
        },
        empty = "",
        rowHeight = function(r, w) return RowHeight(col, r, w) end,
        makeRow = function(row) MakeRow(col, row) end,
        draw = function(row, r) DrawRow(col, row, r) end,
        onClick = function(r, button, row) Click(col, r, button, row) end,
        isSelected = col.opts.isSelected,
        onEnter = function(r, row)
            local mine = { col = col, item = r, row = row }
            hot = mine
            -- no quadro seguinte: o Kit fecha a dica da linha ao conferir texto cortado
            NS.After(0, function() if hot == mine then ShowTip() end end)
            if col.opts.onHover then NS.Safe(col.opts.onHover, r) end
        end,
        onLeave = function()
            hot = nil
            if col.opts.onHover then NS.Safe(col.opts.onHover, nil) end
        end,
    })
    col.list:SetAllPoints()
    col.empty = Kit.Empty(area, "", "Ver todas", function() if col.emptyDo then col.emptyDo() end end)
    col.empty:Hide()
    stack.onHeight = function(h)
        head:SetHeight(max(1, h))
        area:SetPoint("TOPLEFT", 0, -(h + 8))
    end
    stack:Layout()
    return col
end

function Recipes.Attach(parent, mode) return Recipes.Build(parent, { mode = mode }) end

-- Cliente novo na tela: volta pra "Todas" e, se ele citou uma peca so, vai nela.
local function FollowCustomer(col)
    col.order = OrderOf(col)
    local key = col.order and col.order.key or nil
    if key == col.lastKey then return end
    col.lastKey, col.open = key, nil
    if col.mode ~= "pedido" then return end
    local only, n = nil, 0
    for slot, on in pairs(Table(Table(col.order).slots)) do
        if on then only, n = slot, n + 1 end
    end
    col.filter.mode, col.filter.slot, col.wantSlot = "todas", nil, n == 1 and only or nil
end

local function PaintChips(col, counts, total)
    local f, folded = col.filter, UI().slotsFolded == true
    col.fold:SetIcon(folded and "down" or "up")
    for i, s in ipairs(SLOTS) do
        local chip, n = col.slotChips[i], counts[s[1]] or 0
        chip:SetShown((not folded or f.slot == s[1]) and (n > 0 or not s[3]))
        chip:SetLabel(NS.T(s[2]) .. (n > 0 and " " .. n or ""))
        chip:SetEnabled(n > 0)
        chip:SetOn(f.slot == s[1])
    end
    col.slotFlow:SetShown(total > 0)
    col.slotFlow:Layout()
    for key, chip in pairs(col.modeChips) do
        chip:SetOn(f.mode == key)
        if key == "pedidas" then
            chip:SetLabel(NS.T("Pedidas") .. (col.askedCount > 0 and " " .. col.askedCount or ""))
            chip:SetShown(col.mode ~= "compras")
        end
    end
    col.modeChips.todas:GetParent():Layout()
end

function Recipes._Refresh(col)
    FollowCustomer(col)
    col.asked, col.askedCount = AskedBy(col.mode ~= "compras" and col.order or nil)
    if col.wantSlot then
        for _, r in ipairs(Table(Do("Prof", "All", { learned = true, slot = col.wantSlot }))) do
            if r then col.filter.slot = col.wantSlot break end
        end
        col.wantSlot = nil
    end
    local items, counts, total = Collect(col)
    local learned = Do("Prof", "Count") or 0
    col.caption:Set(NS.T(col.opts.title or "Receitas") .. (learned > 0 and " " .. learned or ""))
    local stale = Table(NS.Char().prof).stale == true
    col.update:SetOn(stale)
    col.update:SetLabel(stale and "Atualizar!" or "Atualizar")
    col.caption:GetParent():Layout()
    PaintChips(col, counts, total)
    col.stack:Layout()

    local hidden = #Table(Do("Prof", "All", { hidden = true }))
    col.hidden:SetShown(hidden > 0)
    if hidden > 0 then
        col.hidden:SetLabel(NS.T(hidden == 1 and "%d oculta" or "%d ocultas", hidden))
        col.hidden:SetHeight(max(18, NS.Kit.TextHeight("Ag", 12, 400) + 3))
    end
    col.area:SetPoint("BOTTOMRIGHT", 0, hidden > 0 and col.hidden:GetHeight() + 4 or 0)

    col.list:SetItems(items)
    local text, label, act = EmptyState(col, #items, total)
    col.empty:SetShown(text ~= nil)
    if text then
        col.empty:SetText(text)
        col.empty.button:SetShown(label ~= nil)
        if label then col.empty.button:SetLabel(label) end
        col.emptyDo = act
    end
end

NS.Locale.Add({
    ["Mais fortes"] = "Strongest", ["Nível da receita"] = "Recipe level", ["Peça"] = "Slot", ["Atributo"] = "Stat", ["Nome"] = "Name",
    ["Todas"] = "All", ["Favoritas"] = "Favourites", ["Pedidas"] = "Asked for", ["Outras"] = "Other",
    ["Peito"] = "Chest", ["Braço"] = "Bracer", ["2 mãos"] = "2H", ["Mão sec."] = "Off-hand",
    ["não deu certo"] = "that did not work",
    ["Escolha um cliente na lista (ou mire num jogador) primeiro."] = "Pick a customer in the list (or target a player) first.",
    ["Nenhum cliente escolhido."] = "No customer selected.", ["Isto não está no pedido dele."] = "That is not in their order.",
    ["Nenhuma troca aberta."] = "No trade open.", ["Caixa de chat"] = "Chat box",
    ["O link do livro não abre no chat da guilda."] = "The book link does not open in guild chat.",
    ["Link do livro ainda não lido: abra Encantamento uma vez."] = "Book link not read yet: open Enchanting once.",
    ["Mandar o link do meu livro"] = "Send the link to my book", ["Sussurrar para %s"] = "Whisper to %s",
    ["Sussurrar para o cliente"] = "Whisper to the customer", ["Outro lugar..."] = "Somewhere else...",
    ["Mandar o livro para"] = "Send the book to", ["Pôr no pedido de %s"] = "Add to %s's order", ["Pôr no pedido"] = "Add to the order",
    ["Tirar do pedido de %s"] = "Remove from %s's order", ["Pôr na troca com %s"] = "Add to the trade with %s",
    ["Tirar da troca com %s"] = "Remove from the trade with %s", ["Mandar materiais para %s"] = "Send materials to %s",
    ["Mandar materiais ao cliente"] = "Send materials to the customer", ["Materiais em..."] = "Materials to...", ["Link em..."] = "Link to...",
    ["Mandar os materiais para"] = "Send the materials to", ["Mandar o link para"] = "Send the link to",
    ["Pôr na lista de compras"] = "Add to the shopping list", ["Favorita"] = "Favourite", ["Alto valor"] = "High value",
    ["Marca com destaque na lista e na barra da troca."] = "Highlights it in the list and on the trade bar.",
    ["Limite..."] = "Limit...", ["Quantas vezes ainda faço para clientes."] = "How many more I will do for customers.",
    ["Mostrar de novo"] = "Show again", ["Ocultar esta receita"] = "Hide this recipe",
    ["As ocultas ficam em Opções > Receitas."] = "Hidden ones are under Options > Recipes.",
    ["Ctrl+Alt+clique: tira do parceiro da troca"] = "Ctrl+Alt+click: removes it from the trade partner",
    ["Alt+clique: põe no pedido do parceiro da troca"] = "Alt+click: adds it to the trade partner's order",
    ["Ctrl+clique: tira do pedido do cliente"] = "Ctrl+click: removes it from the customer's order",
    ["Shift+clique: manda os materiais ao cliente"] = "Shift+click: sends the materials to the customer",
    ["Shift+direito: link no chat"] = "Shift+right-click: link in chat",
    ["Clique: escolhe esta receita"] = "Click: selects this recipe", ["Clique: abre os detalhes"] = "Click: opens the details",
    ["Direito: tudo que dá para fazer. Segure Shift, Ctrl ou Alt para ver os atalhos."] =
        "Right-click: everything you can do. Hold Shift, Ctrl or Alt to see the shortcuts.",
    ["materiais ainda não lidos"] = "materials not read yet", ["Custo (est.)"] = "Cost (est.)", ["Perícia"] = "Skill",
    ["ainda não aprendida"] = "not learned yet", ["no pedido %d/%d"] = "in the order %d/%d", ["pediu"] = "asked", ["talvez"] = "maybe",
    ["na lista: %d"] = "on the list: %d", ["desligada"] = "off", ["resta %d"] = "%d left", ["restam %d"] = "%d left",
    ["%d uso"] = "%d use", ["%d usos"] = "%d uses",
    ["Tirar das favoritas"] = "Remove from favourites", ["Pôr nas favoritas"] = "Add to favourites",
    ["As favoritas vêm primeiro e entram no anúncio."] = "Favourites come first and go into the ad.",
    ["Põe na lista de compras"] = "Adds to the shopping list", ["Põe no pedido do cliente"] = "Adds to the customer's order",
    ["Shift: põe 5 de uma vez."] = "Shift: adds 5 at once.", ["Ctrl+clique na linha tira."] = "Ctrl+click on the row removes it.",
    ["+ Lista"] = "+ List",
    ["Ainda não li as suas receitas. Abra a janela de Encantamento uma vez: a partir daí elas ficam guardadas."] =
        "I have not read your recipes yet. Open the Enchanting window once: from then on they are remembered.",
    ["Abrir Encantamento"] = "Open Enchanting", ["Nenhuma receita com essas palavras."] = "No recipe with those words.",
    ["Limpar busca"] = "Clear search", ["Este cliente ainda não disse qual encantamento quer."] = "This customer has not said which enchant they want.",
    ["Escolha um cliente para ver o que ele pediu."] = "Pick a customer to see what they asked for.", ["Ver todas"] = "Show all",
    ["Nenhuma favorita aqui. Clique na estrela de uma receita para guardar."] = "No favourites here. Click a recipe's star to keep it.",
    ["Nenhuma receita aqui."] = "No recipes here.",
    ["Atualizar"] = "Update", ["Atualizar!"] = "Update!", ["Livro"] = "Book", ["Lê as suas receitas de novo"] = "Reads your recipes again",
    ["Você aprendeu algo que ainda não li: clique para abrir Encantamento."] = "You learned something I have not read: click to open Enchanting.",
    ["Abre a janela de Encantamento por um instante."] = "Opens the Enchanting window for a moment.",
    ["Manda o link do meu livro"] = "Sends the link to my book",
    ["Escolha para quem: o cliente, a caixa de chat ou um canal."] = "Choose who gets it: the customer, the chat box or a channel.",
    ["Peças"] = "Slots", ["Mostra ou esconde as peças"] = "Shows or hides the slots",
    ["Só as receitas desta peça. Clique de novo para tirar."] = "Only recipes for this slot. Click again to clear.",
    ["O que o cliente escolhido pediu"] = "What the selected customer asked for", ["Bastões, óleos e o que não vai em peça"] = "Rods, oils and anything that is not for gear",
    ["As marcadas com a estrela"] = "The ones marked with the star", ["Todas as receitas"] = "Every recipe",
    ["Ordem da lista. O que o cliente pediu e as favoritas vêm antes."] = "List order. What the customer asked for and favourites come first.",
    ["Procurar"] = "Search", ["Nome, efeito ou apelido: \"stam bracer\", \"crusader\"."] = "Name, effect or nickname: \"stam bracer\", \"crusader\".",
    ["Quantas vezes ainda faço para clientes. Vazio: sem limite. 0: desligada."] = "How many more I will do for customers. Empty: no limit. 0: off.",
    ["sem"] = "none", ["Salvar"] = "Save", ["Guarda o limite"] = "Saves the limit", ["Cancelar"] = "Cancel", ["Fecha sem mudar"] = "Closes without changes",
    ["Abre Opções > Receitas, onde as ocultas voltam."] = "Opens Options > Recipes, where hidden ones can come back.",
    ["Receitas"] = "Recipes", ["%d oculta"] = "%d hidden", ["%d ocultas"] = "%d hidden",
})
