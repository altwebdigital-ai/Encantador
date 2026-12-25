-- Encantador - lista de compras de materiais: dos encantos escolhidos, do
-- pedido de um cliente ou das favoritas. Mostra o que falta, quanto custa, e
-- entrega a busca pro Auctionator, pro TSM (texto) ou pra AH do jogo.
-- Aqui nada e comprado: o jogador compra na janela do jogo ou do Auctionator.
-- Contrato: docs/arq/30-ah.md, secao 2.
--
-- Material (o que Materials, Mine, ForOrder, ForFavs e ForAll devolvem):
--   { id, name, need, have, missing, vendor, bop, price, source, age, cost }
--   lista.unread = quantas receitas ainda nao tem os materiais lidos

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Shop = {}
NS.Shop = Shop

NS.Defaults("shop", {
    provider = "auto",      -- auto | auctionator | tsm | nativo
    lists = {},             -- ["ENC: nome"] = true ou a chave do cliente
})
NS.Defaults("compras", {
    list = {},              -- [spellID] = quantas vezes
    useBags = true,         -- desconta o que esta nas bolsas
}, true)

local floor, max, min, huge = math.floor, math.max, math.min, math.huge
local CALLER = "Encantador"
local PREFIX = "ENC: "              -- so listas com este comeco sao apagadas
local MAX_QTY = 999
local NAME_WAIT = 3                 -- segundos esperando nome de item
local BIND_PICKUP = 1

-------------------------------------------------------------------------------
-- Leitura segura
-------------------------------------------------------------------------------
local function Num(v)
    if v == nil or NS.IsSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == huge or v == -huge then return nil end
    return v
end

local function ID(v)
    v = Num(v)
    return v and v >= 1 and v == floor(v) and v or nil
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Table(v)
    if NS.IsSecret(v) or type(v) ~= "table" then return nil end
    return v
end

local function Saved()
    local char = NS.Char()
    if type(char.compras) ~= "table" then char.compras = {} end
    if type(char.compras.list) ~= "table" then char.compras.list = {} end
    return char.compras
end

local function Settings()
    local db = NS.DB()
    if type(db.shop) ~= "table" then db.shop = {} end
    if type(db.shop.lists) ~= "table" then db.shop.lists = {} end
    return db.shop
end

local function Recipe(spellID)
    if not (NS.Prof and NS.Prof.Get) then return nil end
    local ok, recipe = NS.Safe(NS.Prof.Get, spellID)
    return ok and Table(recipe) or nil
end

local function Changed()
    NS.Debounce("shop.compras", 0.1, function() NS.Emit("COMPRAS") end)
end

-------------------------------------------------------------------------------
-- A lista de encantos
-------------------------------------------------------------------------------
local function Clamp(qty)
    qty = Num(qty)
    if not qty then return nil end
    return min(MAX_QTY, max(0, floor(qty)))
end

function Shop.Get(spellID)
    local id = ID(spellID)
    return id and Clamp(Saved().list[id]) or 0
end

-- -> quantidade que ficou. 0 tira da lista.
function Shop.Set(spellID, qty)
    local id, n = ID(spellID), Clamp(qty)
    if not id or not n then return Shop.Get(spellID) end
    local old = Shop.Get(id)
    Saved().list[id] = n > 0 and n or nil
    if n ~= old then Changed() end
    return n
end

function Shop.Add(spellID, qty)
    if qty == nil then qty = 1 end
    qty = Num(qty)
    if not qty then return Shop.Get(spellID) end
    return Shop.Set(spellID, Shop.Get(spellID) + qty)
end

function Shop.Clear()
    if next(Saved().list) == nil then return end
    Saved().list = {}
    Changed()
end

-- Receita que o addon ainda nao conhece continua salva, mas nao aparece.
function Shop.List()
    local out = {}
    for id in pairs(Saved().list) do
        local qty = Shop.Get(id)
        local recipe = qty > 0 and Recipe(id)
        if recipe then
            local craftable = 0
            if NS.Prof.Craftable then
                local ok, n = NS.Safe(NS.Prof.Craftable, id)
                craftable = ok and Num(n) or 0
            end
            out[#out + 1] = { id = id, qty = qty, craftable = craftable, name = Text(recipe.name) or "?" }
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.name:lower(), b.name:lower()
        if x ~= y then return x < y end
        return a.id < b.id
    end)
    return out
end

function Shop.Count() return #Shop.List() end

-------------------------------------------------------------------------------
-- Materiais
-------------------------------------------------------------------------------
local function BagCount(id)
    if not (NS.Bags and NS.Bags.Count) then return 0 end
    local ok, n = NS.Safe(NS.Bags.Count, id)
    return ok and max(0, Num(n) or 0) or 0
end

-- Soma os reagentes. -> { { id, need }, ... } na ordem em que aparecem
local function Needs(entries)
    local out, byID, unread = {}, {}, 0
    for _, entry in ipairs(Table(entries) or {}) do
        entry = Table(entry)
        local id = entry and ID(entry.id)
        local count = entry and Num(entry.count or entry.qty) or 0
        if id and count > 0 then
            local recipe = Recipe(id)
            local reagents, any = recipe and Table(recipe.reagents) or {}, false
            for _, r in ipairs(reagents) do
                local item, n = ID(r.id), Num(r.count)
                if item and n and n > 0 then
                    any = true
                    if not byID[item] then
                        byID[item] = { id = item, need = 0 }
                        out[#out + 1] = byID[item]
                    end
                    byID[item].need = byID[item].need + n * count
                end
            end
            if not any then unread = unread + 1 end
        end
    end
    out.unread = unread
    return out
end

local asked = {}

-- Completa cada material. have(id) = quanto ja conta como nosso.
local function Complete(list, have)
    for _, m in ipairs(list) do
        local info = NS.ItemInfo(m.id)
        local own, counted = have(m.id)
        m.name = NS.Mats.Name(m.id)
        m.have = own
        m.missing = max(0, m.need - counted)
        m.price, m.source, m.age = NS.Prices.Buy(m.id)
        m.vendor = NS.Mats.IsVendor(m.id) or m.source == "vendedor"
        m.bop = info ~= nil and info.bind == BIND_PICKUP
        m.cost = m.price and m.price * m.missing or nil
        if not info and not asked[m.id] then
            asked[m.id] = true          -- uma vez: item que nunca carrega nao vira laco
            NS.WhenItem(m.id, Changed)
        end
    end
    return list, list.unread
end

local function UseBags(useBags)
    if useBags == nil then return Saved().useBags ~= false end
    return useBags == true
end

-- entries = { { id = spellID, count = n }, ... }; useBags nil = a opcao do jogador
function Shop.Materials(entries, useBags)
    local bags = UseBags(useBags)
    return Complete(Needs(entries), function(id)
        local n = BagCount(id)
        return n, bags and n or 0
    end)
end

function Shop.Mine()
    local entries = {}
    for _, e in ipairs(Shop.List()) do entries[#entries + 1] = { id = e.id, count = e.qty } end
    return Shop.Materials(entries)
end

-- O que falta pro cliente: pedido menos feito, menos o que ele ja entregou e
-- continua guardado. As bolsas tem junto o material dele e dos outros clientes:
-- nada disso pode ser contado como meu.
function Shop.ForOrder(key)
    local orders = NS.Orders
    if not (orders and orders.Get) then return { unread = 0 }, 0 end
    local ok, order = NS.Safe(orders.Get, key)
    order = ok and Table(order) or nil
    local items = order and Table(order.items)
    if not items then return { unread = 0 }, 0 end

    local ids, have = {}, {}
    for _, id in ipairs(Table(order.seq) or {}) do
        if ID(id) and items[id] and not have[id] then ids[#ids + 1], have[id] = id, true end
    end
    local rest = {}
    for id in pairs(items) do
        if ID(id) and not have[id] then rest[#rest + 1] = id end
    end
    table.sort(rest)
    for _, id in ipairs(rest) do ids[#ids + 1] = id end

    local entries = {}
    for _, id in ipairs(ids) do
        local line = Table(items[id])
        local left = line and (Num(line.want) or 0) - (Num(line.done) or 0) or 0
        if left > 0 then entries[#entries + 1] = { id = id, count = left } end
    end
    local function Sum(name, id)
        local map = Table(order[name])
        return map and Num(map[id]) or 0
    end
    local bags = UseBags()
    return Complete(Needs(entries), function(id)
        local his = max(0, Sum("got", id) - Sum("used", id) - Sum("out", id))
        local others = 0
        if orders.Held then
            local okHeld, n = NS.Safe(orders.Held, id, key)
            others = okHeld and max(0, Num(n) or 0) or 0
        end
        local mine = bags and max(0, BagCount(id) - his - others) or 0
        return his + mine, his + mine
    end)
end

-- "junto" = tudo numa lista; "cada" = { { id, name, materials }, ... }
function Shop.ForFavs(mode)
    local favs = {}
    if NS.Prof and NS.Prof.Favs then
        local ok, list = NS.Safe(NS.Prof.Favs)
        favs = ok and Table(list) or {}
    end
    if mode == "cada" then
        local out = {}
        for _, id in ipairs(favs) do
            local recipe = Recipe(id)
            if recipe then
                out[#out + 1] = { id = id, name = Text(recipe.name) or "?", materials = (Shop.Materials({ { id = id, count = 1 } }, false)) }
            end
        end
        return out
    end
    local entries = {}
    for _, id in ipairs(favs) do entries[#entries + 1] = { id = id, count = 1 } end
    return Shop.Materials(entries, false)
end

function Shop.ForAll()
    local entries = {}
    if NS.Prof and NS.Prof.All then
        local ok, list = NS.Safe(NS.Prof.All, { learned = true, hidden = "todas" })
        for _, recipe in ipairs(ok and Table(list) or {}) do entries[#entries + 1] = { id = recipe.id, count = 1 } end
    end
    return Shop.Materials(entries, false)
end

-- { missing, all, unpriced, text }: "Falta comprar 12g +? · Tudo 20g +?"
function Shop.Cost(materials)
    local out = { missing = 0, all = 0, unpriced = 0 }
    local missingUnpriced = 0
    for _, m in ipairs(Table(materials) or {}) do
        local need, missing, price = Num(m.need) or 0, Num(m.missing) or 0, Num(m.price)
        if price then
            out.missing, out.all = out.missing + price * missing, out.all + price * need
        elseif need > 0 then
            out.unpriced = out.unpriced + 1
            if missing > 0 then missingUnpriced = missingUnpriced + 1 end
        end
    end
    out.text = NS.T("Falta comprar %s · Tudo %s", NS.Money(out.missing) .. (missingUnpriced > 0 and " +?" or ""),
        NS.Money(out.all) .. (out.unpriced > 0 and " +?" or ""))
    return out
end

-------------------------------------------------------------------------------
-- Quem faz a busca
-------------------------------------------------------------------------------
local function AuctionatorAPI(name)
    local a = Table(_G.Auctionator)
    local api = a and Table(a.API)
    local v1 = api and Table(api.v1)
    local fn = v1 and v1[name]
    return type(fn) == "function" and fn or nil
end

function Shop.Provider()
    local want = NS.Plain(Settings().provider)
    if want == "nativo" then return "nativo" end
    if want == "tsm" and Table(_G.TSM_API) then return "tsm" end
    if AuctionatorAPI("MultiSearchAdvanced") then return "auctionator" end
    return "nativo"
end

local function AHOpen()
    for _, frame in ipairs({ _G.AuctionHouseFrame or false, _G.AuctionFrame or false }) do
        if type(frame) == "table" and type(frame.IsShown) == "function" then
            local ok, shown = pcall(frame.IsShown, frame)
            if ok and NS.Plain(shown) == true then return true end
        end
    end
    return false
end

local function ClientName(id)
    local info = NS.ItemInfo(id)
    return info and Text(info.name) or nil
end

-- Separa o que vai pra AH do que nao vai.
local function Plan(materials)
    local plan = { terms = {}, vendor = {}, skipped = {}, bop = {}, loading = {}, any = false }
    for _, m in ipairs(Table(materials) or {}) do
        m = Table(m)
        local id, missing = m and ID(m.id), m and Num(m.missing) or 0
        if id and missing > 0 then
            plan.any = true
            local name = ClientName(id)
            local label = name or NS.Mats.Name(id)
            if m.vendor then
                plan.vendor[#plan.vendor + 1] = label
            elseif m.bop then
                plan.bop[#plan.bop + 1] = label
            elseif name and name:find('[;%^"]') then
                plan.skipped[#plan.skipped + 1] = label
            else
                plan.terms[#plan.terms + 1] = { id = id, name = name, quantity = missing }
                if not name then plan.loading[#plan.loading + 1] = label end
            end
        end
    end
    return plan
end

local function Join(first, plan, unread)
    local parts = { first }
    local function Note(list, text)
        if #list > 0 then parts[#parts + 1] = NS.T(text, table.concat(list, ", ")) end
    end
    Note(plan.vendor, "compre num vendedor: %s")
    Note(plan.bop, "não se vende (preso ao pegar): %s")
    Note(plan.skipped, "a busca não aceita este nome: %s")
    Note(plan.loading, "o jogo ainda não mandou o nome: %s")
    if unread > 0 then parts[#parts + 1] = NS.T("materiais ainda não lidos: atualize as receitas") end
    return table.concat(parts, ". ")
end

local function Unread(materials)
    local list = Table(materials)
    return list and Num(list.unread) or 0
end

-- Por que nao ha o que mandar, ou nil.
local function Nothing(plan, unread)
    if #plan.terms > 0 then return nil end
    if plan.any then return Join(NS.T("nada para procurar na AH"), plan, unread) end
    if unread > 0 then return NS.T("materiais ainda não lidos: atualize as receitas") end
    return NS.T("você já tem tudo")
end

local function ErrorText(err)
    err = tostring(err):gsub("^.-:%d+: ", "")
    return NS.T("o Auctionator deu erro: %s", err)
end

local searching = nil       -- a busca esperando nomes; uma nova toma o lugar

local function SendAuctionator(materials)
    local plan, unread = Plan(materials), Unread(materials)
    local report = { provider = "auctionator", sent = 0, vendor = plan.vendor, bop = plan.bop, skipped = plan.skipped, loading = plan.loading }
    local terms = {}
    for _, t in ipairs(plan.terms) do
        if t.name then terms[#terms + 1] = { searchString = t.name, isExact = true, quantity = t.quantity } end
    end
    if not AHOpen() then
        report.text = NS.T("abra a casa de leilões")
        return false, report
    end
    if #terms == 0 then
        report.text = Nothing(plan, unread) or Join(NS.T("nada para procurar na AH"), plan, unread)
        return false, report
    end
    local search = AuctionatorAPI("MultiSearchAdvanced")
    if not search then
        report.text = NS.T("o Auctionator não está pronto")
        return false, report
    end
    local ok, err = pcall(search, CALLER, terms)
    if not ok then
        report.text = ErrorText(err)
        return false, report
    end
    report.sent = #terms
    report.text = Join(NS.T("procurando %d materiais no Auctionator", #terms), plan, unread)
    return true, report
end

-- Espera ate 3 s pelos nomes que faltam e manda.
local function SendWhenNamed(materials, plan)
    local ticket = {}
    searching = ticket
    local left = 0
    local function Go()
        if searching ~= ticket then return end
        searching = nil
        local _, report = SendAuctionator(materials)
        NS.Print(report.text)
        Changed()
    end
    for _, t in ipairs(plan.terms) do
        if not t.name then
            left = left + 1
            NS.WhenItem(t.id, function(info)
                if not info then return end
                left = left - 1
                if left == 0 then Go() end
            end)
        end
    end
    NS.After(NAME_WAIT, Go)
end

-- Manda procurar agora. De um clique. -> bool, { text, provider, sent, waiting,
-- vendor, bop, skipped, loading, copy }
function Shop.Search(materials)
    searching = nil
    local provider, plan, unread = Shop.Provider(), Plan(materials), Unread(materials)
    local report = { provider = provider, sent = 0, vendor = plan.vendor, bop = plan.bop, skipped = plan.skipped, loading = plan.loading }
    local nothing = Nothing(plan, unread)
    if nothing then
        report.text = nothing
        return false, report
    end
    if provider == "tsm" then           -- so texto: nao precisa da AH aberta
        report.copy = Shop.Text(materials, "tsm")
        report.text = Join(NS.T("copie a busca e cole no TSM"), plan, unread)
        if NS.Kit and NS.Kit.CopyBox then NS.Safe(NS.Kit.CopyBox, NS.T("Busca para o TSM"), report.copy) end
        return true, report
    end
    if not AHOpen() then
        report.text = NS.T("abra a casa de leilões")
        return false, report
    end
    if provider == "auctionator" then
        if #plan.loading == 0 then return SendAuctionator(materials) end
        SendWhenNamed(materials, plan)
        report.waiting = true
        report.text = NS.T("esperando o nome de %d materiais", #plan.loading)
        return true, report
    end
    -- AH do jogo: le os precos por id (o nome nao importa); comprar e na janela do jogo
    local ids = {}
    for _, t in ipairs(plan.terms) do ids[#ids + 1] = t.id end
    plan.loading, report.loading = {}, {}
    if not (NS.Scan and NS.Scan.ReadMats) then
        report.text = NS.T("a busca não está disponível")
        return false, report
    end
    local ran, ok, why = NS.Safe(NS.Scan.ReadMats, ids)
    if not (ran and ok) then
        report.text = Text(why) or NS.T("a busca não está disponível")
        return false, report
    end
    report.sent = #ids
    report.text = Join(NS.T("lendo preço de %d materiais: clique num deles para comprar", #ids), plan, unread)
    return true, report
end

-------------------------------------------------------------------------------
-- Listas permanentes no Auctionator
-------------------------------------------------------------------------------
local function ListName(name)
    name = strtrim(((Text(name) or ""):gsub("[%c|]", " ")))
    if name:sub(1, #PREFIX) == PREFIX then name = strtrim(name:sub(#PREFIX + 1)) end
    return name ~= "" and PREFIX .. name or nil
end

-- owner (opcional) = chave do cliente, pra lista sair quando o pedido fechar
function Shop.SaveList(name, materials, owner)
    local full = ListName(name)
    if not full then return false, NS.T("dê um nome para a lista") end
    local convert, create = AuctionatorAPI("ConvertToSearchString"), AuctionatorAPI("CreateShoppingList")
    if not (convert and create) then return false, NS.T("listas salvas precisam do Auctionator") end
    local plan, unread = Plan(materials), Unread(materials)
    local nothing = Nothing(plan, unread)
    if nothing then return false, nothing end
    if #plan.loading > 0 then
        for _, t in ipairs(plan.terms) do
            if not t.name then NS.WhenItem(t.id, Changed) end
        end
        return false, NS.T("os nomes ainda estão carregando: tente de novo em 1 segundo")
    end
    local strings = {}
    for _, t in ipairs(plan.terms) do
        local ok, s = pcall(convert, CALLER, { searchString = t.name, isExact = true, quantity = t.quantity })
        if not ok then return false, ErrorText(s) end
        if Text(s) then strings[#strings + 1] = s end
    end
    if #strings == 0 then return false, NS.T("nada para procurar na AH") end
    local ok, err = pcall(create, CALLER, full, strings)
    if not ok then return false, ErrorText(err) end
    Settings().lists[full] = Text(owner) or true
    return true, Join(NS.T("lista \"%s\" salva no Auctionator", full), plan, unread)
end

-- Aquela lista e de "who"? (nome ou chave do cliente, ou o nome da lista).
-- So igualdade: "Ana" nao pode levar junto a lista de "Ana Maria".
local function Belongs(full, owner, who)
    if owner == who or full == who or full:sub(#PREFIX + 1):lower() == who:lower() then return true end
    if type(owner) ~= "string" or not (NS.People and NS.People.Key) then return false end
    local ok, key = NS.Safe(NS.People.Key, who)
    return ok and key ~= nil and key == owner
end

-- Apaga do Auctionator so o que este addon criou. who = cliente ou nome da
-- lista; nil = todas. -> quantas sairam
function Shop.RemoveLists(who)
    if who ~= nil then
        who = Text(who)
        if not who then return 0 end
    end
    local lists, names = Settings().lists, {}
    for full, owner in pairs(lists) do
        if type(full) ~= "string" or full:sub(1, #PREFIX) ~= PREFIX then
            names[#names + 1] = { key = full }              -- lixo: esquece, nunca apaga
        elseif who == nil or Belongs(full, owner, who) then
            names[#names + 1] = { key = full, delete = true }
        end
    end
    local a = Table(_G.Auctionator)
    local shopping = a and Table(a.Shopping)
    local manager = shopping and Table(shopping.ListManager)
    local removed, byHand = 0, {}
    for _, n in ipairs(names) do
        lists[n.key] = nil
        if n.delete then
            local ok, there = pcall(function()
                if manager:GetIndexForName(n.key) == nil then return false end
                manager:Delete(n.key)
                return true
            end)
            if not ok then byHand[#byHand + 1] = n.key elseif there then removed = removed + 1 end
        end
    end
    if #byHand > 0 then
        table.sort(byHand)
        NS.Print("não consegui apagar do Auctionator, apague à mão: %s", table.concat(byHand, ", "))
    end
    return removed
end

-------------------------------------------------------------------------------
-- Texto pra copiar, abrir um item
-------------------------------------------------------------------------------
-- "texto" = "12x Illusion Dust" por linha; "tsm" = "Nome/exact;Nome/exact"
function Shop.Text(materials, format)
    local out = {}
    for _, m in ipairs(Table(materials) or {}) do
        m = Table(m)
        local id, missing = m and ID(m.id), m and Num(m.missing) or 0
        if id and missing > 0 then
            local name = NS.Mats.Name(id)
            if format ~= "tsm" then
                out[#out + 1] = string.format("%dx %s", missing, name)
            elseif not m.vendor and not m.bop and not name:find("[;/]") then
                out[#out + 1] = name .. "/exact"
            end
        end
    end
    return table.concat(out, format == "tsm" and ";" or "\n")
end

-- Abre a aba Comprar do jogo naquele item. De um clique.
function Shop.Open(itemID)
    local id = ID(itemID)
    if not id then return false, "?" end
    if not AHOpen() then return false, NS.T("abra a casa de leilões") end
    local frame, tab = _G.AuctionHouseFrame, _G.AuctionHouseFrameBuyTab
    local ok = pcall(function()
        tab:Click()
        frame.SearchBar:SetSearchText(NS.Mats.Name(id))
        frame.SearchBar:StartSearch()
    end)
    if not ok then return false, NS.T("não consegui abrir a busca do jogo: procure por %s", NS.Mats.Name(id)) end
    return true
end

-------------------------------------------------------------------------------
-- Bolsa, preco, receita ou pedido mudou: o que falta tambem mudou
-------------------------------------------------------------------------------
local function Outside()
    if next(Saved().list) ~= nil then Changed() end
end
for _, signal in ipairs({ "BOLSAS", "PRECOS", "RECEITAS", "PEDIDOS" }) do NS.Listen(signal, Outside) end

NS.Locale.Add({
    ["Falta comprar %s · Tudo %s"] = "Left to buy %s · Everything %s",
    ["compre num vendedor: %s"] = "buy from a vendor: %s",
    ["não se vende (preso ao pegar): %s"] = "not sold (bind on pickup): %s",
    ["a busca não aceita este nome: %s"] = "the search does not accept this name: %s",
    ["o jogo ainda não mandou o nome: %s"] = "the game has not sent the name yet: %s",
    ["materiais ainda não lidos: atualize as receitas"] = "materials not read yet: update the recipes",
    ["nada para procurar na AH"] = "nothing to search on the auction house",
    ["você já tem tudo"] = "you already have everything",
    ["o Auctionator deu erro: %s"] = "Auctionator reported an error: %s",
    ["o Auctionator não está pronto"] = "Auctionator is not ready",
    ["abra a casa de leilões"] = "open the auction house",
    ["procurando %d materiais no Auctionator"] = "searching %d materials in Auctionator",
    ["copie a busca e cole no TSM"] = "copy the search and paste it in TSM",
    ["Busca para o TSM"] = "Search for TSM",
    ["esperando o nome de %d materiais"] = "waiting for the name of %d materials",
    ["a busca não está disponível"] = "the search is not available",
    ["lendo preço de %d materiais: clique num deles para comprar"] = "reading the price of %d materials: click one to buy it",
    ["dê um nome para a lista"] = "give the list a name",
    ["listas salvas precisam do Auctionator"] = "saved lists need Auctionator",
    ["os nomes ainda estão carregando: tente de novo em 1 segundo"] = "the names are still loading: try again in 1 second",
    ["lista \"%s\" salva no Auctionator"] = "list \"%s\" saved in Auctionator",
    ["não consegui apagar do Auctionator, apague à mão: %s"] = "could not delete from Auctionator, delete by hand: %s",
    ["não consegui abrir a busca do jogo: procure por %s"] = "could not open the game's search: look for %s",
})
