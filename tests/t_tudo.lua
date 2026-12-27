-- O addon inteiro, na ordem do .toc, no cliente de mentira: carrega, entra, abre
-- cada tela, passa por eventos, combate, idioma, tema e /reload sem erro.
local base = (arg and arg[1]) or "./"
local T = dofile(base .. "tests/mock.lua")
local eq, ok = T.eq, T.ok

local files = {}
for raw in io.lines(base .. "Encantador.toc") do
    local l = raw:gsub("\r", ""):gsub("\\", "/")
    if l ~= "" and l:sub(1, 1) ~= "#" then files[#files + 1] = l end
end
do  -- os dois .toc iguais, e nenhum arquivo .lua esquecido
    local a, b = assert(io.open(base .. "Encantador.toc", "rb")), assert(io.open(base .. "Encantador_Camelot.toc", "rb"))
    eq(a:read("a"), b:read("a"), "os dois .toc") a:close() b:close()
    local v
    for raw in io.lines(base .. "Encantador.toc") do v = v or raw:match("^## Version: ([%d%.]+)") end
    T.version = v
end
if not IsInInstance then function IsInInstance() return false, "none" end end
if not IsInGroup then function IsInGroup() return false end end
if not IsInRaid then function IsInRaid() return false end end
if not IsInGuild then function IsInGuild() return false end end

-- todo filtro de chat que o addon instala, por evento
local chatFilters = {}
function ChatFrame_AddMessageEventFilter(event, fn) chatFilters[event] = chatFilters[event] or {} table.insert(chatFilters[event], fn) end
if ChatFrameUtil then ChatFrameUtil.AddMessageEventFilter = ChatFrame_AddMessageEventFilter end

local PAGES = { "pedidos", "desencantar", "encantar", "compras", "historico", "mensagens", "opcoes" }
local function Session(tag)
    -- fecha a sessao anterior: os quadros velhos nao ouvem mais
    for _, f in ipairs(T.frames) do rawset(f, "_events", {}) end
    T.timers = T.timers and {} or T.timers
    local NS = T.load(base, files)
    T.fire("PLAYER_ENTERING_WORLD", true, false) T.advance(3)
    T.noErrors(tag .. ": entrar")
    eq(NS.VERSION, T.version, "versao do .toc = Core")
    local Main = NS.UI.Main
    for _, lang in ipairs({ "pt", "en" }) do
        NS.DB().ui.lang = lang NS.Emit("IDIOMA") T.advance(0.2)
        for _, p in ipairs(PAGES) do
            Main.Open(p) T.advance(0.3)
            T.noErrors(tag .. " " .. lang .. ": tela " .. p)
            ok(Main.IsShown(), tag .. ": janela aberta em " .. p)
            eq(Main.Page(), p, tag .. ": pagina")
        end
    end
    NS.DB().ui.lang = "pt" NS.Emit("IDIOMA")
    ok(not T.findText("esta tela ainda não existe"), "todas as telas existem")
    return NS, Main
end

local NS, Main = Session("primeira vez")
-- eventos comuns com e sem dados
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE",
    "GROUP_ROSTER_UPDATE", "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA", "MAIL_SHOW", "MAIL_CLOSED", "WHO_LIST_UPDATE",
    "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "LOOT_READY", "LOOT_CLOSED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS", "PLAYER_LEAVING_WORLD" }) do
    T.fire(e) T.advance(0.5) T.noErrors("evento " .. e)
end
for _, s in ipairs({ T.SECRET, "wtb crusader pst", "|cffffffff|Hitem:1:|h[x]|h|r wtb", "", "lf enchanter +15 agi 2h" }) do
    T.fire("CHAT_MSG_CHANNEL", s, "Fulano Teste", "", "2. Trade", "", "", 2, 2, "Trade", 0, 1, "Player-1-0009") T.advance(1)
    T.fire("CHAT_MSG_WHISPER", s, "Fulano Teste", "", "", "", "", 0, 0, "", 0, 2, "Player-1-0009") T.advance(1)
end
T.noErrors("chat")
-- o addon nunca esconde nem altera conversa: sussurro, guilda, grupo passam inteiros; no chat publico nada some
do
    for _, event in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY", "CHAT_MSG_RAID" }) do
        eq(chatFilters[event], nil, "nenhum filtro em " .. event)
    end
    ok(chatFilters.CHAT_MSG_CHANNEL, "o destaque esta instalado")
    for event, list in pairs(chatFilters) do
        for _, fn in ipairs(list) do
            for _, text in ipairs({ "oi, tudo bem?", "wtb crusader pst", "lf enchanter +15 agi 2h", "", T.SECRET }) do
                ok(fn(DEFAULT_CHAT_FRAME, event, text, "Fulano Teste", "", "2. Trade", "", "", 2, 2, "Trade", 0, 7, "Player-1-0009") ~= true, "nada some em " .. event)
            end
        end
    end
    T.noErrors("filtros de chat")
end
-- combate: nada protegido pode ser tocado
Main.Open("desencantar") T.advance(0.3)
T.fire("PLAYER_REGEN_DISABLED") T.combat = true T.advance(1)
T.fire("BAG_UPDATE_DELAYED") T.advance(1) for _, p in ipairs(PAGES) do Main.Open(p) T.advance(0.2) end Main.Close() NS.UI.QueueWindow.Toggle()
T.noErrors("em combate")
T.combat = false T.fire("PLAYER_REGEN_ENABLED") T.advance(2) T.noErrors("depois do combate")
-- faixa na janela de Encantamento do jogo
do
    local picked = 13898
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame", UIParent)
    ProfessionsFrame.CraftingPage = { SchematicForm = { GetRecipeInfo = function() return picked and { recipeID = picked } end } }
    local isOpen, get = NS.Prof.IsOpen, NS.Prof.Get
    NS.Prof.IsOpen = function() return true end
    NS.Prof.Get = function(id) return id and { id = id, slot = id == 1 and "other" or "weapon", effect = "Fiery Weapon", reagents = { { id = 11177, count = 4 } } } or nil end
    T.fire("TRADE_SKILL_SHOW") T.advance(1) T.noErrors("faixa")
    local bar = NS.UI.ProfWindow.Frame() ok(bar and bar:IsShown(), "a faixa aparece com a janela")
    bar.price.edit:SetText("4g") bar.price.edit._scripts.OnEditFocusLost(bar.price.edit) eq(NS.Answers.Price(13898), "4g", "preco pela faixa")
    bar.shop:Click() T.noErrors("lista de compras pela faixa") eq(NS.Shop.Get(13898), 1, "materiais na lista") bar.order:Click() T.noErrors("sem cliente: so avisa") bar.fav:Click() eq(NS.Prof.IsFav(13898), true, "favorita")
    -- as duas janelas com a mesma receita
    do
        local A, api, asked, filters = NS.Apply, C_TradeSkillUI, {}, 0
        local learned = NS.Prof.Learned NS.Prof.Learned = function() return true end
        C_TradeSkillUI = setmetatable({ OpenRecipe = function(id) asked[#asked + 1] = id end, SetRecipeItemNameFilter = function(t) eq(t, "gloves", "mesma busca") filters = filters + 1 picked = asked[#asked] end }, { __index = api })
        ProfessionsFrame.CraftingPage.RecipeList = { SearchBox = { GetText = function() return "gloves" end } }
        picked = 20034 T.advance(0.5) eq((A.Selection()), 20034, "clicou na janela do jogo: a pagina segue")
        A.SelectRecipe(13898) eq(NS.UI.ProfWindow.Choose(13898), true, "clicou na nossa: pede ao jogo") eq(asked[1], 13898, "a certa") eq(filters, 1, "refaz a lista") T.advance(2) eq((A.Selection()), 13898, "fica a nossa")
        eq(NS.UI.ProfWindow.Choose(13898), false, "ja e a mesma: nao pede")
        local old = A.Busy A.Busy = function() return true end picked = 20034 T.advance(1) eq((A.Selection()), 13898, "no meio do encanto nao troca") A.Busy = old T.advance(0.5) eq((A.Selection()), 20034, "troca depois")
        picked = 1 T.advance(0.5) eq((A.Selection()), 20034, "vara nao entra na pagina de itens")
        T.combat = true eq(NS.UI.ProfWindow.Choose(13898), false, "em combate nao") T.combat = false
        ProfessionsFrame:Hide() T.advance(0.5) picked = 13898 ProfessionsFrame:Show() T.advance(0.5) eq((A.Selection()), 20034, "so abrir a janela nao troca a escolha")
        C_TradeSkillUI.OpenRecipe = function(id) asked[#asked + 1] = id T.fire("ADDON_ACTION_BLOCKED", "Encantador", "OpenRecipe()") end
        local n = #asked eq(NS.UI.ProfWindow.Choose(20034), false, "bloqueado") NS.UI.ProfWindow.Choose(20034) eq(#asked, n + 1, "nao insiste")
        T.noErrors("escolha nas duas janelas") A.SelectRecipe(nil) C_TradeSkillUI, NS.Prof.Learned = api, learned picked = 13898 T.advance(2)
    end
    picked = 1 T.advance(0.5) eq(bar.apply:IsEnabled(), false, "vara nao se aplica em item") eq(NS.Answers.Price(1), nil, "preco fica no de antes")
    picked = T.SECRET T.advance(0.5) picked = nil T.advance(0.5) T.noErrors("nada escolhido")
    NS.DB().apply.profBar = false NS.Emit("OPCAO", "apply", "profBar") ok(not bar:IsShown(), "opcao desliga") NS.DB().apply.profBar = true NS.Emit("OPCAO", "apply", "profBar")
    ProfessionsFrame:Hide() NS.UI.ProfWindow.Refresh() ok(not bar:IsShown(), "some com a janela") NS.Prof.IsOpen, NS.Prof.Get = isOpen, get NS.Shop.Clear() NS.Answers.SetPrice(13898, "", true)
end
-- tooltip: preco em qualquer item, pilha, e a segunda porta (SetBagItem)
do
    T.item(2589, { name = "Linen Cloth", quality = 1, classID = 7, vendor = 13 }) T.put(0, 9, 2589, { count = 20 }) T.fire("BAG_UPDATE_DELAYED") T.advance(1)
    NS.Prices.SetManual(2589, 500)
    local all = {} for _, l in ipairs(NS.UI.Tooltip.Lines(T.items[2589].link, { bag = 0, slot = 9 })) do all[#all + 1] = l[1] .. "=" .. (l[2] or "") end
    local text = table.concat(all, "\n") ok(text:find("Preço na AH", 1, true) and text:find("20 por", 1, true) and text:find("Vendedor paga", 1, true), "preco no item comum: " .. text)
    NS.RunSlash("tooltip") T.noErrors("/enc tooltip")
end
-- destaque da troca: aparece com o item, toca uma vez, clique chama o Apply, X fecha ate o item mudar
do
    local Spot, played, cast = NS.UI.TradeSpot, 0, {}
    local play, on = NS.Sound.Play, NS.Apply.OnTrade
    NS.Sound.Play = function(cue) if cue == "item" then played = played + 1 end end
    NS.Apply.OnTrade = function(id) cast[#cast + 1] = id return true end
    local all, get, enchants = NS.Prof.All, NS.Prof.Get, NS.Trade.Enchants
    local R = { id = 13898, slot = "weapon", effect = "Fiery Weapon", learned = true, reagents = { { id = 11177, count = 4 } }, stats = {} }
    NS.Prof.All = function() return { R } end NS.Prof.Get = function(id) return id == 13898 and R or nil end
    NS.Trade.Fake("INVTYPE_WEAPON") T.advance(0.5) T.noErrors("destaque")
    local f = Spot.Frame() ok(f and f:IsShown(), "aparece com o item") eq(played, 1, "toca uma vez")
    NS.Emit("BOLSAS") T.advance(0.5) eq(played, 1, "nao toca de novo ao atualizar")
    -- um lugar so: com o destaque na tela a barra ao lado da troca nao repete; "Outros" traz e leva
    local Bar = NS.UI.TradeBar
    ok(not Bar.IsShown(), "barra da troca nao repete o destaque") ok(f.mine and f.more and f.tell, "rodape com as acoes da troca")
    f.more:Click() T.advance(0.3) ok(Bar.IsShown(), "Outros traz a barra") f.more:Click() T.advance(0.3) ok(not Bar.IsShown(), "Outros leva de volta")
    f.mine:Click() eq(NS.DB().trade.useMine, true, "usar meus materiais pelo destaque") f.mine:Click() T.noErrors("rodape do destaque")
    for _, p in ipairs(NS.Kit.CheckLayout(f)) do error("destaque: " .. p) end
    -- escolher na lista de Encantos poe o encantamento no destaque (nao encanta sozinho)
    local function shown(id) for _, fr in ipairs(T.frames) do if rawget(fr, "entry") and fr._shown and rawget(fr, "icon") and fr.entry.id == id then return fr end end end
    f.more:Click() T.advance(0.3) eq(Spot.Pick(13898), true, "escolher manda para o destaque") T.advance(0.3)
    eq(#cast, 0, "escolher nao encanta") eq(Spot.Picked(), 13898, "guarda a escolha") ok(not Bar.IsShown(), "a barra sai depois da escolha")
    ok(shown(13898) and shown(13898).entry.chosen, "o escolhido aparece no meio") eq(Spot.Pick(999999), false, "o que nao serve nao entra")
    local row for _, fr in ipairs(T.frames) do if rawget(fr, "entry") and fr._shown and rawget(fr, "icon") and fr.entry.id == 13898 then row = fr end end
    ok(row, "tem o encantamento") row:Click() eq(cast[1], 13898, "clique encanta")
    f.close:Click() ok(not f:IsShown(), "X fecha") T.advance(0.3) ok(Bar.IsShown(), "fechou o destaque: a barra volta") NS.Emit("TROCA") T.advance(0.2) ok(not f:IsShown(), "fica fechado no mesmo item")
    T.combat = true NS.Trade.Fake("INVTYPE_CHEST") T.advance(0.3) NS.Trade.Fake("INVTYPE_WEAPON") T.advance(0.5) T.combat = false T.noErrors("destaque em combate")
    NS.DB().trade.spot = false NS.Emit("OPCAO", "trade", "spot") ok(not f:IsShown(), "opcao desliga") NS.DB().trade.spot = true
    NS.DB().trade.spotOnlyAsked = true NS.Emit("OPCAO", "trade", "spotOnlyAsked") ok(not f:IsShown(), "so com pedido") NS.DB().trade.spotOnlyAsked = false
    NS.Trade.Fake(nil) T.advance(0.5) ok(not f:IsShown(), "some sem item")
    NS.Sound.Play, NS.Apply.OnTrade, NS.Prof.All, NS.Prof.Get = play, on, all, get
end
-- comandos
for _, c in ipairs({ "", "ajuda", "fila", "ah", "avisos", "erros", "layout", "nao-existe" }) do
    NS.RunSlash(c) T.advance(0.3) T.noErrors("/enc " .. c)
end
-- a ajuda nao pode anunciar comando que nao existe
do
    local src = assert(io.open(base .. "UI/Options.lua", "rb")) local text = src:read("a") src:close()
    local n = 0
    for cmd in text:match("local COMMANDS = (%b{})"):gmatch('"/enc (%w+)') do
        n = n + 1
        local unknown = #T.printed
        NS.RunSlash(cmd) T.advance(0.3) T.noErrors("ajuda: /enc " .. cmd)
        for i = unknown + 1, #T.printed do ok(not tostring(T.printed[i]):find("Comandos:", 1, true), "comando anunciado existe: " .. cmd) end
        while #T.popups > 0 do T.answer(false) end
    end
    ok(n >= 20, "leu a lista de comandos")
    local db = NS.DB()
    NS.RunSlash("cidade org") eq(db.svc.town, "org", "cidade pela chave") NS.RunSlash("cidade Undercity") eq(db.svc.town, "uc", "cidade pelo nome")
    NS.RunSlash("cidade xyz") eq(db.svc.town, "uc", "cidade desconhecida nao muda") NS.RunSlash("cidade off") eq(db.svc.town, "off", "cidade off")
    NS.RunSlash("ignorar Fulano Chato") ok(NS.People.Ignored("Fulano Chato"), "ignorou") NS.RunSlash("ignorar fulano chato") ok(not NS.People.Ignored("Fulano Chato"), "voltou a ouvir")
    NS.RunSlash("limparignorados") NS.RunSlash("precos") NS.RunSlash("som teste") T.advance(10)
    local on = db.sound.on NS.RunSlash("som") eq(db.sound.on, not on, "som") NS.RunSlash("som") eq(db.sound.on, on, "som volta")
    NS.RunSlash("afk 40") eq(db.sound.afkVolume, 40, "volume afk") if NS.Sound.AfkOn() then NS.RunSlash("afk") end
    T.noErrors("comandos novos")
end
Encantador_CompartmentClick(nil, "LeftButton") Encantador_CompartmentEnter(nil, UIParent) Encantador_CompartmentLeave() T.noErrors("compartimento")
-- hora passando com tudo aberto
T.advance(120) T.noErrors("dois minutos parado")

-- /reload com os dados desta sessao
Session("reload")
-- dados salvos estragados
for _, bad in ipairs({ "texto", 5, true }) do
    local db = {}
    for k in pairs(EncantadorDB) do db[k] = bad end
    EncantadorDB = db
    local c = {}
    for k in pairs(EncantadorCharDB) do c[k] = bad end
    EncantadorCharDB = c
    Session("dados estragados (" .. tostring(bad) .. ")")
end
T.done("addon inteiro")
