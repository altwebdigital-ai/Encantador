-- Encantador - pagina Opcoes: todos os ajustes de todos os modulos.
--
-- Cada opcao e declarada UMA vez, em Options.DEF (montada pelas funcoes P, S e O
-- logo abaixo, com o ingles do lado). A tela sai da tabela: o Kit desenha a peca
-- do tipo, a peca le e grava a chave salva e emite OPCAO(secao, chave).
--
-- Campos de DEF: page, section, label, desc, type, key ("secao.chave" ou
-- "char:secao.chave", com mais um nivel se preciso), min, max, step, fmt, list,
-- dep (chave que precisa estar ligada), zero (texto de quando vale 0), also
-- (chaves que a mesma peca controla), id (nome pra pular ate ela), full.
-- Tipos: check, slider, choice, money, number, text, cue, key, action e os
-- blocos de BLOCKS (lista de precos, receitas, cores, importar...).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local Options = {}
NS.UI.Options = Options
Options.DEF = {}
Options.PAGES = {}

local DEF, PAGES = Options.DEF, Options.PAGES
local BLOCKS = {}                       -- tipo -> fn(pai, def) -> quadro com SetWide(w) e Refresh()
local ACTION = {}                       -- id -> fn (botoes)

-------------------------------------------------------------------------------
-- Ler e gravar
-------------------------------------------------------------------------------
local function Results(ok, ...)
    if ok then return ... end
end
local function Call(mod, fn, ...)
    local m = NS[mod]
    local f = type(m) == "table" and m[fn]
    if type(f) ~= "function" then return nil end
    return Results(NS.Safe(f, ...))
end
local function Has(mod, fn) return type(NS[mod]) == "table" and type(NS[mod][fn]) == "function" end
local function Table(v) return type(v) == "table" and v or {} end
local function Up(v) return floor((tonumber(v) or 0) + 0.99) end

-- "char:a.b.c" -> tabela raiz, { "a", "b", "c" }
local function Path(key)
    local char = key:sub(1, 5) == "char:"
    local parts = {}
    for piece in (char and key:sub(6) or key):gmatch("[^%.]+") do parts[#parts + 1] = piece end
    return char and NS.Char() or NS.DB(), parts
end

function Options.Get(key)
    local at, parts = Path(key)
    for i = 1, #parts do
        if type(at) ~= "table" then return nil end
        at = at[parts[i]]
    end
    return at
end

-- grava e avisa quem usa. Modulo que nao carregou: a secao nasce aqui.
function Options.Set(key, v)
    local at, parts = Path(key)
    for i = 1, #parts - 1 do
        if type(at[parts[i]]) ~= "table" then at[parts[i]] = {} end
        at = at[parts[i]]
    end
    at[parts[#parts]] = v
    NS.Emit("OPCAO", parts[1], parts[2])
end
local Get, Set = Options.Get, Options.Set

-- Chaves que tem dono com funcao propria: ele grava, liga o que precisa e avisa.
local SETTER = {
    ["ui.lang"] = function(v)
        NS.DB().ui.lang = v == "en" and "en" or "pt"
        NS.Emit("IDIOMA", NS.DB().ui.lang)
    end,
    ["ui.theme"] = function(v) NS.Kit.SetTheme(v) end,
    ["ui.scale"] = function(v) NS.Kit.SetScale(v) end,
    ["ui.fontScale"] = function(v) NS.Kit.SetFontScale(v) end,
    ["ui.font"] = function(v) NS.Kit.SetFace(v) end,
    ["ui.clickSound"] = function(v)
        Set("sound.clique", v)
        Set("ui.clickSound", v)
    end,
    ["char:estado.mode"] = function(v)
        if Has("Chat", "SetMode") then Call("Chat", "SetMode", v) else Set("char:estado.mode", v) end
    end,
    ["char:estado.pause"] = function(v)
        if Has("Chat", "SetPause") then Call("Chat", "SetPause", v) else Set("char:estado.pause", v) end
    end,
    ["sound.afk"] = function(v)
        if Has("Sound", "Afk") then Call("Sound", "Afk", v) end     -- mexe no som do jogo: so o dono grava
    end,
}

local function Bool(v) return v == true end
local function Num(def)
    local v = Get(def.key)
    if type(v) ~= "number" or v ~= v then v = def.min or 0 end
    return v
end
local function Write(def, v)
    local own = SETTER[def.key]
    if own then own(v) else Set(def.key, v) end
end

-------------------------------------------------------------------------------
-- Montagem da tabela
-------------------------------------------------------------------------------
local page, section
local function En(pt, en) if pt and en then NS.Locale.Add(pt, en) end end

local function P(key, icon, label, en, desc, enDesc)
    page = { key = key, icon = icon, label = label, desc = desc }
    PAGES[#PAGES + 1] = page
    En(label, en)
    En(desc, enDesc)
end
local function S(label, en)
    section = label
    En(label, en)
end
local function O(kind, key, label, en, desc, enDesc, extra)
    local d = { page = page.key, section = section, type = kind, key = key, label = label, desc = desc }
    for k, v in pairs(extra or {}) do d[k] = v end
    En(label, en)
    En(desc, enDesc)
    DEF[#DEF + 1] = d
    return d
end
-- lista de escolha: { valor, portugues, ingles }
local function L(rows)
    local out = {}
    for i, r in ipairs(rows) do
        out[i] = { value = r[1], label = r[2] }
        En(r[2], r[3])
    end
    return out
end
local PCT = "%d%%"
local function Percent(v) return floor(v * 100 + 0.5) .. "%" end
local function Minutes(zero) return function(v) return v == 0 and NS.T(zero) or NS.T("%d min", v) end end
local function Seconds(zero) return function(v) return v == 0 and zero and NS.T(zero) or NS.T("%d s", v) end end
En("%d min", "%d min") En("%d s", "%d s") En("%d h", "%d h") En("%d dias", "%d days") En("%d px", "%d px")

do  -- Geral -----------------------------------------------------------------
    P("geral", "gear", "Geral", "General", "Idioma, atendimento e avisos", "Language, service and notices")
    S("Básico", "Basics")
    O("choice", "ui.lang", "Idioma", "Language", "Idioma das telas e dos avisos. As mensagens para clientes têm texto próprio.",
        "Language of the screens and notices. Messages to customers have their own text.", { list = L({ { "pt", "Português", "Português" }, { "en", "English", "English" } }) })
    O("choice", "char:estado.mode", "Quando atender", "When to serve", "Sempre: lê o chat o tempo todo. Com a janela: só com ela aberta. Desligado: não lê, não convida, não responde.",
        "Always: reads chat all the time. With the window: only while it is open. Off: does not read, invite or answer.",
        { list = L({ { "sempre", "Sempre", "Always" }, { "janela", "Só com a janela aberta", "Only with the window open" }, { "desligado", "Desligado", "Off" } }) })
    O("check", "char:estado.pause", "Pausar convites", "Pause invites", "Nenhum convite sai pelo add-on. Os pedidos continuam entrando na lista.",
        "The add-on sends no invite. Requests keep coming into the list.")
    S("Dicas e avisos", "Tips and notices")
    O("check", "char:estado.useChatTab", "Aba própria no chat", "Own chat tab", "Os avisos do add-on vão para uma aba Encantador, fora do chat principal.",
        "The add-on's messages go to an Encantador tab, out of the main chat.")
    O("check", "news.auto", "Novidades depois de atualizar", "What's new after an update", "Abre a lista de novidades uma vez, no primeiro login da versão nova.",
        "Opens the list of changes once, on the first login with the new version.")
    O("check", "news.version", "Avisar versão nova", "Tell me about new versions", "Compara a versão com quem usa o add-on na guilda e no grupo. Só o número da versão é trocado.",
        "Compares versions with add-on users in your guild and group. Only the version number is exchanged.")
    S("Descanso", "Take a break")
    O("alloff", nil, "Desligar tudo", "Turn everything off", "Desliga o atendimento, a fila, o tooltip, a aba da casa de leilões e a barra de troca. O mesmo botão liga de novo o que estava ligado.",
        "Turns off the service, the queue, the tooltip, the auction house tab and the trade bar. The same button turns back on what was on.", { full = true, id = "desligar", also = { "ui.saved" } })
end

do  -- Janela ----------------------------------------------------------------
    P("janela", "eye", "Janela", "Window", "Cores, tamanho e comportamento", "Colours, size and behaviour")
    S("Aparência", "Look")
    O("choice", "ui.theme", "Tema", "Theme", "Cores de todas as janelas. Em Cores próprias você muda cada uma.", "Colours of every window. In My own colours you change each one.",
        { list = function() return NS.Kit.Themes() end })
    O("choice", "ui.font", "Tipo de letra", "Typeface", "A do jogo combina com a janela. A limpa é mais fina e reta, boa para números e telas pequenas.", "The game's matches the window. The clean one is thinner and straighter, good for numbers and small screens.",
        { list = L({ { "jogo", "A do jogo", "The game's" }, { "limpa", "Limpa", "Clean" } }) })
    O("slider", "ui.fontScale", "Tamanho da letra", "Font size", "Vale para todas as janelas. Também: Shift + roda do mouse no título.", "For every window. Also: Shift + mouse wheel on the title.",
        { min = 0.7, max = 1.6, step = 0.05, fmt = Percent, onRelease = true })
    O("colors", nil, "Cores próprias", "My own colours", "Troque cada cor. Letra que não daria para ler é corrigida sozinha.", "Change each colour. Text that would be unreadable is corrected for you.",
        { full = true, id = "cores", also = { "ui.customTheme" } })
    S("Tamanho e transparência", "Size and transparency")
    O("slider", "ui.scale", "Tamanho das janelas", "Window size", "Vale para todas as janelas. Também: Ctrl + roda do mouse no título.", "For every window. Also: Ctrl + mouse wheel on the title.",
        { min = 0.6, max = 1.6, step = 0.05, fmt = Percent, onRelease = true })
    O("check", "ui.scaleAuto", "Tamanho automático", "Automatic size", "Se a interface do jogo estiver pequena, aumenta as janelas para compensar.", "If the game interface is small, enlarges the windows to compensate.")
    O("slider", "ui.opacity", "Opacidade da página", "Page opacity", "Só o fundo fica transparente; letra e moldura não.", "Only the background becomes transparent, not the text or the frame.",
        { min = 0.5, max = 1, step = 0.05, fmt = Percent })
    O("check", "ui.awayOn", "Esmaecer com o mouse longe", "Fade when the mouse is away", "A janela principal fica mais transparente quando o mouse sai dela.", "The main window becomes more transparent when the mouse leaves it.")
    O("slider", "ui.away", "Opacidade com o mouse longe", "Opacity when away", "Quanto da janela continua à vista com o mouse longe.", "How visible the window stays while the mouse is away.",
        { min = 0.1, max = 1, step = 0.05, fmt = Percent, dep = "ui.awayOn" })
    S("Comportamento", "Behaviour")
    O("choice", "ui.esc", "Tecla Esc", "Esc key", "O que o Esc faz com a janela principal.", "What Esc does with the main window.",
        { list = L({ { "fecha", "Fecha a janela", "Closes the window" }, { "minimiza", "Deixa só o cabeçalho", "Leaves only the header" }, { "nada", "Não faz nada", "Does nothing" } }) })
    O("check", "ui.locked", "Travar as janelas", "Lock the windows", "Ninguém arrasta nem muda o tamanho sem querer.", "No accidental dragging or resizing.")
    O("check", "ui.hideCombat", "Esconder em combate", "Hide in combat", "Fecha a janela quando a luta começa e abre de novo no fim.", "Closes the window when combat starts and reopens it afterwards.")
    O("check", "ui.clickSound", "Som de clique", "Click sound", "Um clique baixinho nos botões das janelas.", "A soft click on the window buttons.", { also = { "sound.clique" } })
    O("check", "minimap.hide", "Botão no minimapa", "Minimap button", "Clique abre a janela; botão do meio abre o desencantar. /enc minimapa também liga e desliga.",
        "Click opens the window, middle-click opens disenchanting. /enc minimapa also toggles it.", { invert = true })
    O("check", "gph.on", "Janelinha de ouro por hora", "Small gold per hour window", "Fica na tela com o ouro da sessão, a última gorjeta e o ritmo.", "Stays on screen with the session gold, the last tip and the pace.")
    O("action", nil, "Restaurar janelas", "Restore windows", "Põe todas as janelas no lugar e no tamanho de fábrica, inclusive as que saíram da tela.",
        "Puts every window back to its original place and size, including the ones off screen.", { full = true, id = "restaurar" })
end

do  -- Pedidos ---------------------------------------------------------------
    P("pedidos", "bell", "Pedidos", "Orders", "Onde eu escuto e o que conta como pedido", "Where I listen and what counts as a request")
    S("Onde escutar", "Where to listen")
    for _, c in ipairs({ { "chSay", "Dizer", "Say" }, { "chYell", "Gritar", "Yell" }, { "chWhisper", "Sussurros", "Whispers" },
        { "chTrade", "Canal Comércio", "Trade channel" }, { "chGeneral", "Canal Geral", "General channel" },
        { "chLFG", "Procurando grupo", "Looking for group" }, { "chDefense", "Defesa local", "Local defense" },
        { "chServices", "Canal Serviços", "Services channel" }, { "chWorld", "Canal World", "World channel" }, { "chOther", "Outros canais", "Other channels" } }) do
        O("check", "svc." .. c[1], c[2], c[3], "Procura pedidos de encantamento neste canal.", "Looks for enchant requests in this channel.")
    end
    O("check", "svc.inInstance", "Também dentro de masmorras", "Also inside dungeons", "Desligado: o add-on fica quieto em masmorra, raide e campo de batalha.", "Off: the add-on stays quiet in dungeons, raids and battlegrounds.")
    O("check", "relay.on", "Ler pelo LayerCake", "Read through LayerCake", "Se você usa o LayerCake, aproveita os pedidos que ele traz de outras camadas.", "If you use LayerCake, uses the requests it brings from other layers.")
    S("O que conta como pedido", "What counts as a request")
    O("choice", "svc.strict", "Modo de leitura", "Reading mode", "Normal: precisa de uma palavra de pedido, como LF ou WTB. Amplo: basta falar em encantamento; traz mais engano.",
        "Normal: needs a request word such as LF or WTB. Wide: any mention of enchanting; more false alarms.", { list = L({ { "normal", "Normal", "Normal" }, { "amplo", "Amplo", "Wide" } }) })
    O("check", "svc.general", "Pedidos sem dizer qual", "Requests that don't say which", "Aceita quem só procura um encantador, sem dizer o encantamento.", "Accepts people who only look for an enchanter, without naming the enchant.")
    O("check", "svc.hideCities", "Ignorar quem está em outra cidade", "Ignore other cities", "Se a mensagem fala de outra cidade, o pedido não entra. Precisa da sua cidade em Convites.", "If the message names another city, the request is not listed. Needs your city in Invites.")
    O("check", "words.genLearned", "Aceitar só o encantamento", "Accept the enchant alone", "Uma mensagem só com o encantamento, como +7 stam chest, já conta como pedido, mesmo sem LF.", "A message with just the enchant, such as +7 stam chest, counts as a request even without LF.")
    O("check", "words.genFav", "Favoritas como gatilho", "Favourites as triggers", "Cria um gatilho para cada receita favorita.", "Creates a trigger for each favourite recipe.")
    O("check", "words.genUnlearned", "Recusar o que não aprendi", "Refuse what I haven't learned", "Pedido só de receitas que você não tem fica de fora.", "A request only for recipes you don't have is left out.")
    O("check", "words.genCity", "Filtrar nomes de outras cidades", "Filter other city names", "Usa os nomes das outras cidades como palavras de filtro.", "Uses the names of the other cities as filter words.")
    O("check", "words.genLinks", "Recusar link de profissão", "Refuse profession links", "Mensagem com link de profissão costuma ser de outro encantador.", "A message with a profession link is usually another enchanter.")
    O("action", nil, "Palavras e filtros", "Words and filters", "Gatilhos, filtros, apelidos e jogadores ignorados ficam na página Mensagens.", "Triggers, filters, nicknames and ignored players are in the Messages page.",
        { full = true, id = "palavras", quiet = true })
    S("A lista", "The list")
    O("check", "svc.alert", "Avisar cada pedido no chat", "Announce each request in chat", "Escreve uma linha só para você com o nome e o que ele quer.", "Writes a line only you see, with the name and what they want.")
    O("check", "svc.tellMissing", "Avisar pedido sem receita", "Announce requests without the recipe", "Mostra no chat, só para você, quando pedem um encantamento que você não tem.", "Shows in chat, only to you, when someone asks for an enchant you do not have.")
    O("choice", "svc.sort", "Ordem dos clientes", "Customer order", "Como a lista da esquerda se organiza.", "How the list on the left is sorted.",
        { list = L({ { "novos", "Mais novos primeiro", "Newest first" }, { "nome", "Por nome", "By name" }, { "ultima_troca", "Última troca primeiro", "Latest trade first" } }) })
    O("slider", "svc.lifetime", "Tempo de um pedido na lista", "How long a request stays", "Pedido que você não atendeu some depois disto.", "A request you did not take disappears after this.", { min = 0, max = 60, step = 1, fmt = Minutes("não some") })
    O("slider", "svc.dedupe", "Juntar pedidos repetidos", "Merge repeated requests", "A mesma mensagem dentro deste tempo não avisa de novo.", "The same message within this time does not alert again.", { min = 0, max = 600, step = 10, fmt = Seconds("nunca") })
    O("slider", "svc.keepHours", "Guardar cliente ativo por", "Keep an active customer for", "Cliente parado há mais tempo que isto vai para o histórico no próximo login.", "A customer idle for longer than this goes to the history at the next login.",
        { min = 1, max = 72, step = 1, fmt = function(v) return NS.T("%d h", v) end })
    O("check", "svc.tradeTop", "Quem está na troca primeiro", "Trade partner on top", "O cliente com a troca aberta sobe para o alto da lista.", "The customer with an open trade moves to the top of the list.")
    O("check", "svc.useTarget", "Criar pedido para o alvo", "Create order for my target", "Criar com o nome vazio usa o jogador que você tem como alvo.", "Create with an empty name uses the player you are targeting.")
    S("Montar o pedido", "Building the order")
    O("check", "svc.autoFill", "Preencher sozinho", "Fill in automatically", "O que ele pediu no chat já entra no pedido.", "What they asked for in chat goes straight into the order.")
    O("check", "svc.autoAsked", "Juntar o que ele pedir depois", "Add what they ask later", "Encantamento citado depois, no sussurro ou no grupo, entra no pedido.", "An enchant named later, by whisper or in the group, goes into the order.")
    O("check", "svc.jobFromTrade", "Começar pelos materiais", "Start from the materials", "Quem entrega materiais de encantamento numa troca vira cliente ativo.", "Whoever hands you enchanting materials in a trade becomes an active customer.")
    S("Avisos na tela", "On-screen alerts")
    O("check", "svc.popup", "Cartão para cada pedido", "Card for each request", "Mostra um cartão com Convidar, Mensagem e Ignorar quando a janela está fechada.", "Shows a card with Invite, Message and Ignore while the window is closed.")
    O("check", "svc.popupOpen", "Também com a janela aberta", "Also with the window open", "Mostra os cartões mesmo com a janela principal na tela.", "Shows the cards even with the main window on screen.", { dep = "svc.popup" })
    O("slider", "svc.popupSeconds", "Tempo do cartão na tela", "Card time on screen", "Com o mouse em cima ele não some.", "It stays while the mouse is over it.", { min = 5, max = 120, step = 5, fmt = Seconds(), dep = "svc.popup" })
    O("check", "svc.popupNewest", "Mais novo em cima", "Newest on top", "Desligado: atende por ordem de chegada.", "Off: first come, first served.", { dep = "svc.popup" })
    O("check", "svc.popupWhisper", "Convidar só manda mensagem", "Invite only sends a message", "O botão Convidar do cartão manda o texto, sem convidar para o grupo.", "The card's Invite button sends the text without inviting to the group.", { dep = "svc.popup" })
    S("Destaque no chat", "Chat highlight")
    O("hlsample", nil, "Exemplo do destaque", "Highlight sample", "Como uma linha destacada aparece no seu chat.", "How a highlighted line looks in your chat.", { full = true, id = "exemplo" })
    O("check", "hl.on", "Destacar pedidos no chat", "Highlight requests in chat", "Pinta a linha de quem pede algo que você faz.", "Colours the line of whoever asks for something you can do.")
    O("check", "hl.all", "Destacar todos os pedidos", "Highlight every request", "Desligado: só os que seriam convidados sozinhos.", "Off: only the ones that would be invited automatically.", { dep = "hl.on" })
    O("choice", "hl.color", "Cor do destaque", "Highlight colour", "Cor da barra e do quadradinho.", "Colour of the bar and the block.", { dep = "hl.on", list = function()
        local out = {}
        for i, c in ipairs(Table(Call("Highlight", "Colors"))) do out[i] = { value = c.index, label = c.name } end
        return out
    end })
    O("choice", "hl.text", "Cor da letra", "Text colour", "Cor da letra na linha destacada.", "Text colour of the highlighted line.", { dep = "hl.on", list = function()
        local out = {}
        for i, c in ipairs(Table(Call("Highlight", "TextColors"))) do out[i] = { value = c.index, label = c.name } end
        return out
    end })
    O("check", "hl.bar", "Barra atrás da linha", "Bar behind the line", "Uma faixa de cor na largura toda do chat.", "A coloured band across the whole chat width.", { dep = "hl.on" })
    O("slider", "hl.alpha", "Força da barra", "Bar strength", "Mais alto, mais forte.", "The higher, the stronger.", { min = 0.1, max = 0.8, step = 0.05, fmt = Percent, dep = "hl.bar" })
    O("slider", "hl.block", "Quadradinho de cor", "Colour block", "Tamanho do quadrado no começo da linha. Zero tira.", "Size of the square at the start of the line. Zero removes it.", { min = 0, max = 30, step = 1, fmt = "%d px", dep = "hl.on" })
    O("slider", "hl.icon", "Estrela", "Star", "Tamanho da estrela no começo da linha. Zero tira.", "Size of the star at the start of the line. Zero removes it.", { min = 0, max = 30, step = 1, fmt = "%d px", dep = "hl.on" })
    S("Jogadores", "Players")
    O("check", "menu.on", "Menu do botão direito", "Right-click menu", "Põe Criar pedido, Convidar e Ignorar no menu de cada jogador. Para tirar, desligue e dê /reload.", "Adds Create order, Invite and Ignore to every player's menu. To remove it, turn it off and /reload.")
    O("check", "people.permanent", "Ignorar para sempre", "Ignore forever", "Desligado: quem você ignora volta a ser ouvido no próximo login.", "Off: whoever you ignore is heard again at the next login.")
    O("check", "people.useGlobal", "Usar a Global Ignore List", "Use the Global Ignore List", "Também ignora quem está na lista desse add-on, se você o usa.", "Also ignores the players in that add-on's list, if you use it.")
end

do  -- Convites --------------------------------------------------------------
    P("convites", "group", "Convites", "Invites", "Quem entra no grupo e o que acontece", "Who joins the group and what happens")
    S("Quem convidar", "Who to invite")
    O("invite", "char:estado.autoInvite", "Convite de quem pede", "Inviting whoever asks", "Automático convida na hora. Conferir cidade pergunta ao jogo onde ele está antes. No clique: só quando você mandar.",
        "Automatic invites at once. Check city asks the game where they are first. On click: only when you say so.", { full = true, also = { "svc.cityCheck" }, id = "convite" })
    O("choice", "svc.town", "Minha cidade", "My city", "Onde você encanta. Serve para conferir a cidade e para as mensagens.", "Where you enchant. Used to check the city and in the messages.", { list = function()
        local out = { { value = "off", label = "Nenhuma" }, { value = "auto", label = "A cidade onde eu estiver" } }
        for _, t in ipairs(Table(NS.Vocab and NS.Vocab.TOWNS)) do
            if not Has("City", "SameFaction") or Call("City", "SameFaction", t.key) or Get("svc.town") == t.key then
                out[#out + 1] = { value = t.key, label = Call("City", "Name", t.key) or t.name }
            end
        end
        return out
    end })
    En("Nenhuma", "None") En("A cidade onde eu estiver", "The city I am in")
    O("check", "svc.favOnly", "Só receitas favoritas", "Only favourite recipes", "O convite automático só vale para as suas favoritas.", "Auto invite only for your favourites.", { dep = "char:estado.autoInvite" })
    O("check", "svc.autoGeneral", "Também pedidos sem dizer qual", "Also requests that don't say which", "Convida quem só procura um encantador.", "Invites people who only look for an enchanter.", { dep = "char:estado.autoInvite" })
    O("check", "svc.skipCities", "Não convidar de outra cidade", "Don't invite from other cities", "Se a mensagem fala de outra cidade, espera o seu clique.", "If the message names another city, waits for your click.", { dep = "char:estado.autoInvite" })
    O("check", "svc.warnNoMatch", "Avisar se não tenho a receita", "Warn if I lack the recipe", "O primeiro clique em Convidar avisa; o segundo convida mesmo assim.", "The first click on Invite warns, the second invites anyway.")
    O("check", "svc.minLevelOn", "Exigir nível mínimo", "Require a minimum level", "Vale quando a cidade é conferida, porque o nível vem na mesma resposta.", "Applies when the city is checked, because the level comes in the same answer.", { dep = "svc.cityCheck" })
    O("slider", "svc.minLevel", "Nível mínimo", "Minimum level", "Abaixo disto, o convite pede um segundo clique.", "Below this, the invite needs a second click.", { min = 1, max = 60, step = 1, dep = "svc.minLevelOn" })
    S("Convite por sussurro", "Invite by whisper")
    O("check", "svc.invWord", "Aceitar palavra de convite", "Accept an invite word", "Quem sussurra inv é convidado. As palavras ficam em Mensagens > Palavras.", "Whoever whispers inv is invited. The words are in Messages > Words.")
    O("check", "svc.bypassMax", "Passar do limite do grupo", "Go over the group limit", "A palavra de convite vale mesmo com o limite abaixo atingido.", "The invite word works even when the limit below is reached.", { dep = "svc.invWord" })
    S("Grupo", "Party")
    O("slider", "svc.maxParty", "Limite do grupo", "Group limit", "Para de convidar quando chega aqui, contando você e os convites sem resposta.", "Stops inviting at this size, counting you and unanswered invites.", { min = 2, max = 40, step = 1 })
    O("check", "svc.toRaid", "Virar raide se passar de 5", "Turn into a raid above 5", "Em raide, missões não contam. Desligado: o grupo nunca passa de 5.", "In a raid, quests do not count. Off: the group never goes above 5.")
    O("slider", "svc.inviteDelay", "Esperar antes de convidar", "Wait before inviting", "Só para o convite automático.", "Only for the automatic invite.", { min = 0, max = 10, step = 1, fmt = Seconds("na hora") })
    O("choice", "svc.reinvite", "Convidar a mesma pessoa de novo", "Invite the same person again", "Tempo mínimo entre dois convites automáticos para a mesma pessoa.", "Minimum time between two automatic invites to the same person.",
        { list = L({ { 0, "Depois de 1 min", "After 1 min" }, { 2, "Depois de 2 min", "After 2 min" }, { 3, "Depois de 3 min", "After 3 min" }, { 5, "Depois de 5 min", "After 5 min" },
            { 10, "Depois de 10 min", "After 10 min" }, { 15, "Depois de 15 min", "After 15 min" }, { 30, "Depois de 30 min", "After 30 min" } }) })
    O("check", "svc.trimRealm", "Tirar o reino do nome", "Drop the realm from the name", "Ligue só se o jogo recusar convites para nomes com reino.", "Turn on only if the game refuses invites to names with a realm.")
    O("check", "svc.accept", "Aceitar convites sozinho", "Accept invites automatically", "Entra no grupo de quem convidar você.", "Joins the group of whoever invites you.")
    O("check", "svc.acceptOnly", "Só de quem pediu", "Only from people who asked", "Aceita apenas de quem está na lista de pedidos.", "Accepts only from people in the request list.", { dep = "svc.accept" })
    S("Mensagens do convite", "Invite messages")
    O("check", "svc.inviteWhisper", "Mandar texto com o convite", "Send a text with the invite", "Sussurra o texto Convite enviado depois do convite.", "Whispers the Invite sent text after the invite.")
    O("slider", "svc.msgDelay", "Esperar antes do texto", "Wait before the text", "Tempo entre o convite e o sussurro.", "Time between the invite and the whisper.", { min = 0, max = 10, step = 1, fmt = Seconds("na hora"), dep = "svc.inviteWhisper" })
    S("Quando ele entra no grupo", "When they join the group")
    O("check", "svc.welcome", "Dar boas-vindas", "Send a welcome", "Manda o texto Boas-vindas quando o cliente entra.", "Sends the Welcome text when the customer joins.")
    O("check", "svc.welcomeManual", "Também se convidei na mão", "Also if I invited by hand", "Vale para quem você convidou pelo jogo, sem o add-on.", "For people you invited through the game, without the add-on.", { dep = "svc.welcome" })
    O("check", "svc.welcomeWhisper", "Por sussurro, não no grupo", "By whisper, not in the group", "Só ele lê as boas-vindas.", "Only they read the welcome.", { dep = "svc.welcome" })
    O("check", "svc.welcomeHelp", "Explicar os comandos !", "Explain the ! commands", "Manda junto a lista de comandos, se eles estiverem ligados.", "Also sends the list of commands, if they are on.", { dep = "svc.welcome" })
    O("check", "svc.orderOnJoin", "Criar pedido ao entrar", "Create an order on joining", "Quem entra no grupo vira cliente na lista.", "Whoever joins the group becomes a customer in the list.")
    O("check", "svc.delayOrder", "Perguntar antes de criar", "Ask before creating", "Para quem você convidou na mão, mostra um cartão perguntando.", "For people you invited by hand, shows a card asking first.", { dep = "svc.orderOnJoin" })
    S("Marca de raide", "Raid icon")
    O("choice", "mark.icon", "Ícone em cima de mim", "Icon over me", "Ajuda o cliente a achar você. O clique é seu: use Marcar-me no cabeçalho.", "Helps the customer find you. The click is yours: use Mark me in the header.",
        { list = L({ { 0, "Sem ícone", "No icon" }, { 1, "Estrela", "Star" }, { 2, "Círculo", "Circle" }, { 3, "Diamante", "Diamond" }, { 4, "Triângulo", "Triangle" }, { 5, "Lua", "Moon" },
            { 6, "Quadrado", "Square" }, { 7, "Cruz", "Cross" }, { 8, "Caveira", "Skull" } }) })
    O("check", "mark.customers", "Marcar os clientes também", "Mark the customers too", "Cada um do grupo ganha um ícone diferente do seu.", "Each group member gets an icon different from yours.", { dep = "mark.icon" })
    O("check", "mark.float", "Lembrar de marcar", "Remind me to mark", "Quando alguém entra, mostra um botão no meio da tela até você marcar.", "When someone joins, shows a button mid-screen until you mark.", { dep = "mark.icon" })
end

do  -- Troca -----------------------------------------------------------------
    P("troca", "trade", "Troca", "Trade", "Barra da troca e jeito de encantar", "Trade bar and how to enchant")
    S("Janela de troca", "Trade window")
    O("check", "trade.bar", "Barra de encantamentos", "Enchant bar", "Ao lado da troca, os encantamentos que servem no item do cliente.", "Next to the trade, the enchants that fit the customer's item.")
    O("slider", "trade.count", "Quantos botões na barra", "Buttons on the bar", "Os do pedido vêm primeiro. A busca da barra mostra todos.", "The ones in the order come first. The bar's search shows them all.", { min = 2, max = 12, step = 1, dep = "trade.bar" })
    O("check", "trade.spot", "Destaque no meio da tela", "Spotlight in the middle of the screen", "Quando o cliente põe o item na troca, aparece um quadro aceso com o encantamento pedido: um clique encanta. Arraste para mudar de lugar.",
        "When the customer puts the item in the trade, a glowing frame shows the enchant asked for: one click enchants. Drag it to move.")
    O("slider", "trade.spotScale", "Tamanho do destaque", "Spotlight size", "Maior ou menor que as outras janelas.", "Bigger or smaller than the other windows.", { min = 0.6, max = 1.8, step = 0.05, fmt = Percent, dep = "trade.spot" })
    O("slider", "trade.spotCount", "Encantamentos no destaque", "Enchants in the spotlight", "Quantos botões aparecem. Se ele pediu algo, só os pedidos.", "How many buttons show. If they asked for something, only those.", { min = 1, max = 6, step = 1, dep = "trade.spot" })
    O("check", "trade.spotGlow", "Brilho neon no destaque", "Neon glow on the spotlight", "O contorno pulsa na cor do encantamento.", "The outline pulses in the enchant's colour.", { dep = "trade.spot" })
    O("check", "trade.spotOnlyAsked", "Destaque só com pedido", "Spotlight only with a request", "Não aparece se o cliente não pediu nada antes.", "Does not show if the customer asked for nothing before.", { dep = "trade.spot" })
    O("check", "trade.panel", "Painel de materiais", "Materials panel", "Embaixo da troca: o que ele já deu e o que falta.", "Under the trade: what they gave and what is missing.", { dep = "trade.bar" })
    O("check", "trade.whenOff", "Mesmo com atendimento desligado", "Even with the service off", "A barra aparece em qualquer troca.", "The bar shows up in every trade.", { dep = "trade.bar" })
    O("check", "trade.autoOrder", "Pôr na lista quem abre troca", "List whoever opens a trade", "Quem abre troca com você entra na lista de pedidos.", "Whoever opens a trade with you goes into the request list.")
    O("check", "trade.useMine", "Usar meus materiais", "Use my materials", "O botão fica pronto com os seus materiais. O custo é descontado do pagamento.", "The button is ready with your own materials. The cost is taken from the payment.")
    O("check", "trade.expense", "Anotar despesa na troca", "Note an expense in the trade", "Mostra uma caixa para descontar um gasto do pagamento.", "Shows a box to take a cost off the payment.")
    O("check", "trade.announce", "Avisar o grupo da troca", "Tell the group about the trade", "Manda o texto Troca aberta no grupo, para os outros esperarem.", "Sends the Trade open text to the group, so the others wait.")
    O("check", "convert.on", "Botões de converter essência", "Essence conversion buttons", "Três menores viram uma maior, e o contrário, sem abrir a bolsa.", "Three lesser become one greater, and back, without opening the bags.")
    S("Ao encantar", "When enchanting")
    O("check", "apply.confirmTrade", "Perguntar antes de substituir na troca", "Ask before replacing in a trade", "Se o item do cliente já tem encantamento, o botão pede um segundo clique.", "If the customer's item is already enchanted, the button needs a second click.")
    O("check", "apply.confirmReplace", "Perguntar antes de substituir no meu", "Ask before replacing on mine", "Só quando você perderia um encantamento diferente. Repetir o mesmo não pergunta.", "Only when you would lose a different enchant. Repeating the same one does not ask.")
    O("check", "apply.autoConfirm", "Responder a caixa do jogo", "Answer the game's box", "Confirma sozinho a pergunta do jogo ao substituir. Nunca responde a um encanto feito fora daqui.", "Confirms the game's replace question for you. Never answers for an enchant made elsewhere.")
    O("check", "apply.warnGrey", "Avisar quando não sobe perícia", "Warn when there is no skill-up", "Mostra quando a receita já ficou cinza.", "Shows when the recipe is already grey.")
    O("check", "apply.profBar", "Faixa na janela de Encantamento", "Strip on the Enchanting window", "Embaixo da janela do jogo: custo da receita, o seu preço e os atalhos do Encantador.", "Under the game's window: recipe cost, your price and Encantador's shortcuts.")
    O("check", "apply.openWith", "Abrir junto com a profissão", "Open with the profession", "Ao abrir Encantamento, mostra a página Encantar.", "Opening Enchanting shows the Enchant page.")
    O("check", "apply.closeGame", "Fechar a janela do jogo depois", "Close the game's window afterwards", "Se o add-on abriu a janela de Encantamento, fecha quando você sair da página.", "If the add-on opened the Enchanting window, closes it when you leave the page.")
    S("Confirmar sozinho", "Confirm for me")
    O("check", "nod.on", "Confirmar perguntas do jogo", "Confirm the game's questions", "Clica em Sim por você nas perguntas marcadas abaixo. Shift apertado não confirma.", "Clicks Yes for you on the questions ticked below. Holding Shift does not confirm.")
    O("check", "nod.replace", "Substituir encantamento", "Replace enchant", "No seu item e na troca. Encanto lançado pelo Encantador segue as regras de cima.", "On your item and in a trade. Enchants cast by Encantador follow the rules above.", { dep = "nod.on" })
    O("check", "nod.bind", "Encantar prende o item", "Enchanting binds the item", "Quando o jogo avisa que o item vai ficar preso a você.", "When the game warns the item will become bound to you.", { dep = "nod.on" })
    O("check", "nod.key", "Espaço na janela de Encantamento", "Space in the Enchanting window", "Ali o jogo só aceita tecla: aperte Espaço para substituir. Não vale em combate.", "There the game only accepts a key: press Space to replace. Not in combat.", { dep = "nod.on" })
    O("check", "nod.chat", "Avisar no chat", "Tell me in chat", "Uma linha a cada confirmação.", "One line per confirmation.", { dep = "nod.on" })
    S("Página Encantar", "Enchant page")
    O("choice", "apply.source", "Itens que aparecem", "Items shown", "De onde vêm os itens para encantar.", "Where the items to enchant come from.",
        { list = L({ { "ambos", "Vestidos e das bolsas", "Worn and in the bags" }, { "vestidos", "Só os vestidos", "Only worn" }, { "bolsas", "Só os das bolsas", "Only in the bags" } }) })
    O("check", "apply.onlyMats", "Só com material na bolsa", "Only with materials in the bags", "Esconde receitas que não dá para fazer agora.", "Hides recipes you can't make now.")
    O("check", "apply.q1", "Itens comuns", "Common items", "Mostra itens brancos.", "Shows white items.")
    O("check", "apply.q2", "Itens incomuns", "Uncommon items", "Mostra itens verdes.", "Shows green items.")
    O("check", "apply.q3", "Itens raros", "Rare items", "Mostra itens azuis.", "Shows blue items.")
    O("check", "apply.q4", "Itens épicos", "Epic items", "Mostra itens roxos.", "Shows purple items.")
    O("check", "apply.d1", "Receitas laranja", "Orange recipes", "Sobem perícia sempre.", "Always give a skill-up.")
    O("check", "apply.d2", "Receitas amarelas", "Yellow recipes", "Sobem perícia quase sempre.", "Give a skill-up most of the time.")
    O("check", "apply.d3", "Receitas verdes", "Green recipes", "Sobem perícia de vez em quando.", "Give a skill-up now and then.")
    O("check", "apply.d4", "Receitas cinza", "Grey recipes", "Não sobem mais a perícia.", "Give no skill-up any more.")
end

do  -- Desencantar -----------------------------------------------------------
    P("desencantar", "wand", "Desencantar", "Disenchant", "O que entra na fila e o que fica protegido", "What goes into the queue and what stays protected")
    S("Fila", "Queue")
    O("check", "fila.on", "Fila ligada", "Queue on", "Procura nas bolsas o que vale a pena desencantar.", "Looks in the bags for what is worth disenchanting.")
    O("choice", "fila.order", "Ordem da fila", "Queue order", "Seguro: comprados e baratos primeiro. O que pede confirmação fica sempre no fim.", "Safe: bought and cheap ones first. What needs confirmation always comes last.",
        { dep = "fila.on", list = L({ { "seguro", "Mais seguros primeiro", "Safest first" }, { "valor", "Mais valiosos primeiro", "Most valuable first" }, { "bolsa", "Ordem das bolsas", "Bag order" } }) })
    O("check", "fila.auto", "Abrir a janelinha sozinha", "Open the small window by itself", "Abre quando há item para desencantar, fora de combate, troca, correio e casa de leilões.", "Opens when there is something to disenchant, outside combat, trades, mail and the auction house.", { dep = "fila.on" })
    O("slider", "fila.snooze", "Se eu fechar, esperar", "If I close it, wait", "Tempo até ela poder abrir de novo. Item novo abre antes.", "Time until it may open again. A new item opens it sooner.", { min = 1, max = 30, step = 1, fmt = Minutes("não some"), dep = "fila.auto" })
    O("check", "fila.chat", "Resultado no chat", "Result in chat", "Escreve o que saiu de cada item e quanto vale.", "Writes what came out of each item and its worth.", { dep = "fila.on" })
    S("Qualidades", "Qualities")
    O("check", "guard.q2", "Desencantar incomuns", "Disenchant uncommon", "Itens verdes entram na fila.", "Green items go into the queue.")
    O("check", "guard.q3", "Desencantar raros", "Disenchant rare", "Itens azuis entram na fila.", "Blue items go into the queue.")
    O("check", "guard.q4", "Desencantar épicos", "Disenchant epic", "Itens roxos entram na fila.", "Purple items go into the queue.")
    O("number", "guard.maxIlvl", "Nível de item máximo", "Highest item level", "Peça acima disto fica de fora. O que você comprou para desencantar passa.", "A piece above this stays out. What you bought to disenchant passes.", { min = 0, max = 300, zero = "sem limite" })
    S("Proteções", "Protections")
    O("check", "guard.sets", "Proteger conjuntos", "Protect equipment sets", "Peça de um conjunto salvo no jogo nunca entra.", "A piece of a set saved in the game never goes in.")
    O("check", "guard.upgrade", "Proteger o que é melhor que o meu", "Protect upgrades", "Peça que você usa ou vai usar logo, com nível maior que a vestida, fica de fora.", "A piece you can wear now or soon, above what you wear, stays out.")
    O("check", "guard.enchanted", "Proteger peça encantada", "Protect enchanted pieces", "Peça que já tem encantamento fica de fora.", "A piece that is already enchanted stays out.")
    O("check", "guard.onlyBound", "Só peças vinculadas", "Only soulbound pieces", "O que ainda dá para vender fica de fora.", "What can still be sold stays out.")
    O("choice", "guard.boe", "Peça que ainda dá para vender", "Pieces that can still be sold", "Vale: só entra quando desencantar rende mais que vender.", "Worth it: only when disenchanting gives more than selling.",
        { list = L({ { "vale", "Só se valer mais desencantar", "Only if disenchanting pays more" }, { "sempre", "Sempre entra na fila", "Always goes in" }, { "nunca", "Nunca entra na fila", "Never goes in" } }) })
    O("check", "guard.betterAH", "Comparar com a venda", "Compare with selling", "Deixa de fora o que rende mais na casa de leilões ou no vendedor.", "Leaves out what gives more at the auction house or the vendor.")
    O("slider", "guard.margin", "Diferença mínima na comparação", "Minimum difference to compare", "Só fica de fora se vender render tudo isto a mais.", "It only stays out if selling gives at least this much more.", { min = 0, max = 100, step = 5, fmt = PCT, dep = "guard.betterAH" })
    O("check", "guard.confirmEpic", "Confirmar épicos", "Confirm epics", "Item roxo pede um segundo clique.", "A purple item needs a second click.")
    O("money", "guard.confirmValue", "Confirmar acima de", "Confirm above", "Item que vale isto ou mais pede um segundo clique.", "An item worth this much or more needs a second click.", { zero = "nunca" })
    S("Conta do desencante", "Disenchant estimate")
    O("check", "learn.on", "Aprender com os meus resultados", "Learn from my results", "Guarda o que sai de cada item e corrige a tabela.", "Keeps what comes out of each item and corrects the table.")
    O("slider", "learn.weight", "Peso da tabela", "Weight of the table", "Quantos desencantes seus valem o mesmo que a tabela. Menor: aprende mais rápido.", "How many of your disenchants equal the table. Lower: learns faster.", { min = 5, max = 200, step = 5, dep = "learn.on" })
    O("check", "de.keepMats", "Uso os materiais, não vendo", "I use the materials, I don't sell", "Tira da conta os 5% da casa de leilões.", "Leaves the 5% auction house cut out of the estimate.")
    S("Tooltip dos itens", "Item tooltip")
    O("check", "de.tip", "Mostrar no tooltip", "Show in the tooltip", "Ao passar o mouse num item, mostra o que sai dele e quanto vale.", "Hovering an item shows what comes out of it and its worth.")
    O("choice", "de.tipKey", "Só com a tecla", "Only while holding", "Mostra as linhas só enquanto a tecla estiver apertada.", "Shows the lines only while the key is held.", { dep = "de.tip",
        list = L({ { "nenhuma", "Sempre, sem tecla", "Always, no key" }, { "alt", "Alt", "Alt" }, { "shift", "Shift", "Shift" }, { "ctrl", "Ctrl", "Ctrl" }, { "altshift", "Alt + Shift", "Alt + Shift" },
            { "altctrl", "Alt + Ctrl", "Alt + Ctrl" }, { "ctrlshift", "Ctrl + Shift", "Ctrl + Shift" }, { "todas", "Alt + Ctrl + Shift", "Alt + Ctrl + Shift" } }) })
    for _, t in ipairs({
        { "tipAll", "Também em links e comparações", "Also in links and comparisons", "Vale para a janela de link do chat e para a comparação de itens.", "For the chat link window and the item comparison." },
        { "tipTitle", "Linha de título", "Title line", "A linha Desencantar no começo.", "The Disenchant line at the start." },
        { "tipIlvl", "Nível do item", "Item level", "O nível decide os materiais que saem.", "The level decides which materials come out." },
        { "tipID", "Número do item", "Item number", "O número interno do item, para quem precisa.", "The internal item number, for those who need it." },
        { "tipExpected", "O que pode sair", "What can come out", "Cada material com a chance e a quantidade.", "Each material with its chance and amount." },
        { "tipPrices", "Preço de cada material", "Price of each material", "Ao lado de cada material.", "Next to each material." },
        { "tipRange", "Do menor ao maior valor", "From lowest to highest worth", "Troca o preço pela faixa da menor à maior quantidade.", "Replaces the price with the range from lowest to highest amount." },
        { "tipValue", "Valor esperado", "Expected value", "Quanto o item rende em média, com a fonte do preço.", "What the item gives on average, with the price source." },
        { "tipVerdict", "Melhor uso", "Best use", "Compara desencantar, casa de leilões e vendedor.", "Compares disenchanting, auction house and vendor." },
        { "tipReal", "Meus resultados", "My results", "O que saiu de verdade quando você desencantou este item.", "What really came out when you disenchanted this item." },
        { "tipDist", "Quantidade de cada vez", "Amount each time", "Detalha os seus resultados por quantidade.", "Breaks your results down by amount." },
        { "tipAh", "Preço na casa de leilões", "Auction house price", "Em qualquer item, com a fonte e a idade.", "On any item, with source and age." },
        { "tipStack", "Preço da pilha inteira", "Whole stack price", "Soma quando há mais de um no mesmo espaço.", "Adds up when there is more than one in the slot." },
        { "tipVendor", "Quanto o vendedor paga", "What the vendor pays", "O preço de venda para um mercador do jogo.", "The price a game merchant pays." },
        { "tipSources", "De onde vem o material", "Where the material comes from", "Num material, os itens que mais o deram a você.", "On a material, the items that gave it to you most." },
        { "tipZero", "Linhas sem dado", "Lines without data", "Mostra também quando ainda não há preço ou resultado.", "Also shows them when there is no price or result yet." },
    }) do
        O("check", "de." .. t[1], t[2], t[3], t[4], t[5], { dep = "de.tip" })
    end
    O("slider", "de.tipMax", "Quantos itens de origem", "How many source items", "Limite da lista de onde vem o material.", "Limit of the list of where the material comes from.", { min = 1, max = 20, step = 1, dep = "de.tipSources" })
end

do  -- Leilao ----------------------------------------------------------------
    P("leilao", "gavel", "Leilão", "Auction", "Comprar barato para desencantar", "Buying cheap to disenchant")
    S("Aba na casa de leilões", "Auction house tab")
    O("check", "ah.tab", "Mostrar a aba Desencantar", "Show the Disenchant tab", "Vale na próxima vez que você abrir a casa de leilões.", "Applies the next time you open the auction house.")
    O("check", "ah.sound", "Som quando achar", "Sound on a find", "Toca o aviso de achado no fim da busca.", "Plays the bargain alert when the search ends.")
    O("check", "ah.q2", "Procurar incomuns", "Search uncommon", "Itens verdes na busca.", "Green items in the search.")
    O("check", "ah.q3", "Procurar raros", "Search rare", "Itens azuis na busca.", "Blue items in the search.")
    O("check", "ah.q4", "Procurar épicos", "Search epic", "Itens roxos na busca.", "Purple items in the search.")
    O("check", "ah.weapon", "Procurar armas", "Search weapons", "Armas costumam dar mais essência.", "Weapons tend to give more essence.")
    O("check", "ah.armor", "Procurar armaduras", "Search armor", "Armaduras costumam dar mais pó.", "Armor tends to give more dust.")
    S("O que vale a pena", "What is worth it")
    O("money", "ah.minProfit", "Lucro mínimo por item", "Minimum profit per item", "Já com a taxa de 5% descontada.", "With the 5% cut already taken.", { zero = "qualquer lucro" })
    O("slider", "ah.minROI", "Retorno mínimo", "Minimum return", "Lucro em relação ao que você paga.", "Profit relative to what you pay.", { min = 0, max = 500, step = 5, fmt = PCT })
    O("money", "ah.maxPrice", "Preço máximo por item", "Highest price per item", "Não mostra nada mais caro que isto.", "Shows nothing more expensive than this.", { zero = "sem limite" })
    O("slider", "ah.maxLoss", "Risco máximo", "Highest risk", "Chance de sair material que vale menos do que você pagou.", "Chance of getting materials worth less than you paid.", { min = 0, max = 100, step = 5, fmt = PCT })
    O("number", "ah.minSales", "Vendas mínimas por dia", "Minimum sales per day", "O material principal precisa vender isto por dia. Dado do Mercador.", "The main material must sell this many per day. Data from Mercador.", { min = 0, max = 100000, zero = "tanto faz" })
    O("number", "ah.maxStockDays", "Dias máximos para vender", "Most days to sell", "Tira o que demora mais que isto para vender. Dado do Mercador.", "Removes what takes longer than this to sell. Data from Mercador.", { min = 0, max = 365, zero = "tanto faz" })
    O("money", "ah.budget", "Orçamento por sessão", "Budget per session", "Quando o gasto chega aqui, o botão Comprar para.", "When spending reaches this, the Buy button stops.", { zero = "sem limite" })
    S("Busca", "Search")
    O("slider", "ah.pages", "Páginas por busca", "Pages per search", "Mais páginas veem mais itens e demoram mais.", "More pages see more items and take longer.", { min = 1, max = 100, step = 1 })
    O("slider", "ah.perMinute", "Buscas por minuto", "Searches per minute", "Se o jogo reclamar de muitas buscas, diminua.", "If the game complains about too many searches, lower it.", { min = 20, max = 90, step = 5 })
    O("slider", "ah.quoteSeconds", "Validade da conferência", "How long a check is valid", "Tempo para comprar depois de Conferir. Depois, confira de novo.", "Time to buy after Check. After that, check again.", { min = 5, max = 15, step = 1, fmt = Seconds() })
    S("Compra de materiais", "Buying materials")
    O("choice", "shop.provider", "Quem procura os materiais", "Who searches for the materials", "Automático usa o Auctionator, se ele estiver instalado.", "Automatic uses Auctionator if it is installed.",
        { list = L({ { "auto", "Automático", "Automatic" }, { "auctionator", "Auctionator", "Auctionator" }, { "tsm", "TradeSkillMaster", "TradeSkillMaster" }, { "nativo", "Busca do jogo", "The game's search" } }) })
    O("check", "char:compras.useBags", "Descontar o que já tenho", "Subtract what I have", "A lista de compras mostra só o que falta nas bolsas.", "The shopping list shows only what is missing from your bags.")
    O("status", nil, "Fontes de preço agora", "Price sources now", "De onde vêm os preços e a idade de cada fonte.", "Where the prices come from and how old each source is.", { full = true, id = "fontes_leilao" })
end

do  -- Precos ----------------------------------------------------------------
    P("precos", "coin", "Preços", "Prices", "Fontes e preços digitados por você", "Sources and prices you typed")
    S("Fontes", "Sources")
    O("status", nil, "Situação das fontes", "State of the sources", "De onde vêm os preços e a idade de cada fonte.", "Where the prices come from and how old each source is.", { full = true, id = "fontes" })
    O("check", "prices.useMercador", "Usar o Mercador", "Use Mercador", "Preço e vendas por dia do seu add-on Mercador.", "Price and sales per day from your Mercador add-on.")
    O("check", "prices.useAuctionator", "Usar o Auctionator", "Use Auctionator", "Último preço que o Auctionator viu.", "Latest price Auctionator saw.")
    O("check", "prices.useAux", "Usar o auxForever", "Use auxForever", "Só para quem tem esse add-on.", "Only for those who have that add-on.")
    O("check", "prices.useVendor", "Limitar pelo vendedor", "Cap at the vendor price", "Material de vendedor nunca vale mais do que ele cobra.", "Vendor materials are never worth more than the vendor charges.")
    O("slider", "prices.baitPct", "Ignorar preço isca", "Ignore bait prices", "Preço abaixo desta parte do normal é tratado como engano. Zero aceita tudo.", "A price below this share of the usual one is treated as a mistake. Zero accepts all.", { min = 0, max = 90, step = 5, fmt = PCT })
    S("Meus preços", "My prices")
    O("prices", nil, "Preços digitados", "Typed prices", "A caixa apagada mostra o preço automático (auto). Digite o seu para valer no lugar dele; o x tira o seu e volta ao automático.", "A dimmed box shows the automatic price (auto). Type yours to use it instead; the x removes yours and goes back to automatic.", { full = true, id = "manual", also = { "prices.manual" } })
end

do  -- Mensagens -------------------------------------------------------------
    P("mensagens", "chat", "Mensagens", "Messages", "Formato, respostas e agradecimento", "Format, answers and thank-you")
    S("Editar os textos", "Edit the texts")
    O("shortcuts", nil, "Textos e palavras", "Texts and words", "Abre a página Mensagens no lugar certo.", "Opens the Messages page at the right place.", { full = true, id = "textos" })
    S("Formato", "Format")
    O("check", "msg.plainMats", "Materiais sem link", "Materials without links", "Manda só o nome do material.", "Sends only the material name.")
    O("check", "msg.plainEnchants", "Encantamentos sem link", "Enchants without links", "Manda só o nome do encantamento.", "Sends only the enchant name.")
    O("check", "msg.lower", "Nomes em minúsculas", "Lower-case names", "Só para nomes sem link.", "Only for names without links.")
    O("check", "msg.onePerLine", "Um item por linha", "One item per line", "Listas saem em várias linhas, uma por item.", "Lists go out in several lines, one per item.")
    O("check", "msg.shortMoney", "Dinheiro abreviado", "Short money", "Ligado: 12g 50s. Desligado: por extenso.", "On: 12g 50s. Off: in full words.")
    O("check", "msg.greetBook", "Link do livro na saudação", "Book link in the greeting", "A saudação leva o link das suas receitas.", "The greeting carries the link to your recipes.")
    O("check", "msg.whisperMats", "Materiais sempre por sussurro", "Materials always by whisper", "Desligado: com ele no grupo, a lista vai no chat do grupo.", "Off: if they are in the group, the list goes to group chat.")
    S("Cuidado com spam", "Avoiding spam")
    O("choice", "msg.gap", "Pausa entre mensagens automáticas", "Pause between automatic messages", "Para a mesma pessoa. Resposta a uma pergunta não espera.", "To the same person. An answer to a question does not wait.",
        { list = L({ { 0, "Só 5 segundos", "Only 5 seconds" }, { 1, "1 minuto", "1 minute" }, { 2, "2 minutos", "2 minutes" }, { 3, "3 minutos", "3 minutes" }, { 5, "5 minutos", "5 minutes" }, { 10, "10 minutos", "10 minutes" },
            { 15, "15 minutos", "15 minutes" }, { 30, "30 minutos", "30 minutes" } }) })
    O("check", "msg.spamWarn", "Avisar se mandar demais", "Warn if I send too many", "Um aviso quando muitos sussurros saem em pouco tempo.", "A warning when many whispers go out in a short time.")
    S("Agradecer o pagamento", "Thanking for the payment")
    O("check", "msgPag.thanks", "Mandar obrigado", "Send a thank-you", "Manda o texto Obrigado com o valor recebido.", "Sends the Thank you text with the amount received.")
    O("choice", "msgPag.route", "Por onde agradecer", "Where to thank", "No grupo, só se ele ainda estiver nele.", "In the group, only if they are still in it.", { dep = "msgPag.thanks", list = L({ { "sussurro", "Por sussurro", "By whisper" }, { "grupo", "No chat do grupo", "In group chat" } }) })
    O("choice", "msgPag.emote", "Gesto", "Emote", "O seu personagem faz o gesto quando recebe.", "Your character does the emote when paid.",
        { list = L({ { "", "Nenhum gesto", "No emote" }, { "THANK", "Agradecer", "Thank" }, { "BOW", "Reverência", "Bow" }, { "CHEER", "Comemorar", "Cheer" }, { "SALUTE", "Saudar", "Salute" }, { "WAVE", "Acenar", "Wave" }, { "SMILE", "Sorrir", "Smile" } }) })
    O("slider", "msgPag.debounce", "Juntar pagamentos por", "Merge payments for", "Pagamentos seguidos viram um obrigado só, com a soma.", "Payments in a row become a single thank-you, with the total.", { min = 0, max = 300, step = 1, fmt = Seconds("não junta") })
    S("Comandos com !", "! commands")
    O("check", "answers.cmds", "Responder comandos", "Answer commands", "O cliente sussurra !mats ou !price e recebe a resposta.", "The customer whispers !mats or !price and gets the answer.")
    O("check", "answers.cmdsGroup", "Também no grupo e na guilda", "Also in group and guild", "Palavra que não é comando fica sem resposta.", "A word that is not a command gets no answer.", { dep = "answers.cmds" })
    O("check", "answers.cmdsOwn", "Nos meus sussurros também", "In my own whispers too", "Você escreve !mats para o cliente e a resposta completa vai junto.", "You write !mats to the customer and the full answer goes along.")
    S("Perguntas em conversa", "Questions in conversation")
    O("check", "answers.on", "Responder perguntas", "Answer questions", "Entende perguntas de preço, materiais e se você faz.", "Understands questions about price, materials and whether you can do it.")
    O("check", "answers.common.preco", "Perguntas de preço", "Price questions", "Usa as palavras prontas, como how much.", "Uses the built-in words, such as how much.", { dep = "answers.on" })
    O("check", "answers.common.mats", "Perguntas de materiais", "Material questions", "Usa as palavras prontas, como what mats.", "Uses the built-in words, such as what mats.", { dep = "answers.on" })
    O("check", "answers.common.pode", "Perguntas se você faz", "Questions whether you can", "Usa as palavras prontas, como can you do.", "Uses the built-in words, such as can you do.", { dep = "answers.on" })
    O("check", "answers.whisper", "Ler sussurros", "Read whispers", "Perguntas que chegam por sussurro.", "Questions that arrive by whisper.", { dep = "answers.on" })
    O("check", "answers.party", "Ler o grupo", "Read the group", "Perguntas no chat do grupo.", "Questions in group chat.", { dep = "answers.on" })
    O("check", "answers.guild", "Ler a guilda", "Read the guild", "Perguntas no chat da guilda.", "Questions in guild chat.", { dep = "answers.on" })
    O("check", "answers.whisperReply", "Responder por sussurro", "Answer by whisper", "Desligado: responde no mesmo chat da pergunta.", "Off: answers in the same chat as the question.", { dep = "answers.on" })
    O("check", "answers.invite", "Convidar quem pergunta", "Invite whoever asks", "Manda o convite junto com a resposta.", "Sends the invite along with the answer.", { dep = "answers.on" })
    O("check", "answers.addOrder", "Pôr no pedido", "Add to the order", "O encantamento perguntado entra no pedido dele.", "The enchant they asked about goes into their order.", { dep = "answers.on" })
    O("slider", "answers.delay", "Esperar antes de responder", "Wait before answering", "Uma pausa curta parece mais natural.", "A short pause looks more natural.", { min = 0, max = 10, step = 1, fmt = Seconds("na hora"), dep = "answers.on" })
    O("check", "answers.cmdLines", "Comandos: um material por linha", "Commands: one material per line", "Quem sussurra !fiery recebe cada material numa linha, fácil de clicar e comprar, e o seu preço no fim.",
        "Whoever whispers !fiery gets each material on its own line, easy to click and buy, and your price at the end.")
    O("text", "answers.stdPrice", "Preço padrão", "Standard price", "Resposta para encantamento sem preço próprio. Ex.: tips welcome.", "Answer for an enchant without its own price. E.g. tips welcome.", { placeholder = "Ex.: tips welcome", maxLetters = 60 })
    En("Ex.: tips welcome", "E.g. tips welcome")
    S("Anúncio", "Advertisement")
    O("check", "char:ads.fromFav", "Montar com as favoritas", "Build from favourites", "O texto do anúncio sai das receitas favoritas.", "The advertisement text comes from the favourite recipes.")
    O("check", "char:ads.auto", "Atualizar a lista sozinho", "Keep the list updated", "Favorita nova já entra no próximo anúncio.", "A new favourite goes into the next advertisement.")
    O("check", "char:ads.lfw", "Começar com LFW", "Start with LFW", "Põe LFW no começo do anúncio.", "Puts LFW at the start of the advertisement.")
    O("slider", "char:ads.cooldown", "Intervalo no mesmo canal", "Gap in the same channel", "O botão Anunciar pula o canal até passar este tempo.", "The Advertise button skips the channel until this time has passed.", { min = 10, max = 600, step = 10, fmt = Seconds() })
    S("Conversas guardadas", "Saved conversations")
    O("check", "log.on", "Guardar conversas", "Keep conversations", "Sussurros e chat do grupo com clientes, em Histórico > Conversas.", "Whispers and group chat with customers, in History > Conversations.")
    O("slider", "log.max", "Linhas guardadas", "Lines kept", "As mais velhas saem primeiro.", "The oldest go first.", { min = 100, max = 2000, step = 100, dep = "log.on" })
    O("check", "log.keep", "Manter entre logins", "Keep between logins", "Desligado: começa vazio a cada login.", "Off: starts empty at every login.", { dep = "log.on" })
    O("check", "log.clearOnClose", "Apagar ao fechar o pedido", "Clear when the order closes", "A conversa sai junto com o cliente.", "The conversation goes away with the customer.", { dep = "log.on" })
end

do  -- Sons ------------------------------------------------------------------
    P("sons", "sound", "Sons", "Sounds", "Avisos sonoros e modo AFK", "Sound alerts and AFK mode")
    S("Geral", "General")
    O("check", "sound.on", "Sons ligados", "Sounds on", "Desligado: o add-on fica mudo.", "Off: the add-on is silent.")
    O("slider", "sound.volume", "Volume dos avisos", "Alert volume", "Abaixo de 100%, usa o canal de diálogo do jogo por alguns segundos.", "Below 100%, uses the game's dialogue channel for a few seconds.", { min = 0, max = 100, step = 5, fmt = PCT, dep = "sound.on" })
    S("Cada aviso", "Each alert")
    O("cue", "sound.pedido", "Pedido novo", "New request", "Quando alguém pede um encantamento.", "When someone asks for an enchant.", { dep = "sound.on", also = { "sound.choice" } })
    O("cue", "sound.entrou", "Cliente entrou no grupo", "Customer joined the group", "Quando o convidado aceita.", "When the invited player accepts.", { dep = "sound.on" })
    O("cue", "sound.troca", "Troca aberta", "Trade opened", "Quando alguém abre troca com você.", "When someone opens a trade with you.", { dep = "sound.on" })
    O("cue", "sound.item", "Item posto na troca", "Item placed in the trade", "Quando o cliente põe o item para encantar e o destaque aparece.", "When the customer places the item to enchant and the spotlight shows.", { dep = "sound.on" })
    O("cue", "sound.achado", "Achado na casa de leilões", "Bargain at the auction house", "Quando a busca acha algo que vale a pena.", "When the search finds something worth it.", { dep = "sound.on" })
    O("cue", "sound.pronto", "Fila terminou", "Queue finished", "Quando não há mais nada para desencantar.", "When there is nothing left to disenchant.", { dep = "sound.on" })
    S("Longe do teclado", "Away from keyboard")
    O("check", "sound.afk", "Modo AFK", "AFK mode", "Cala a música e os efeitos do jogo e deixa só os avisos, mesmo com o jogo em segundo plano. Ao desligar, o som volta como era.",
        "Mutes the game's music and effects and leaves only the alerts, even in the background. Turning it off restores the sound.")
    O("slider", "sound.afkVolume", "Volume no modo AFK", "Volume in AFK mode", "Volume geral do jogo enquanto o modo AFK está ligado.", "Master volume of the game while AFK mode is on.", { min = 1, max = 100, step = 1, fmt = PCT })
end

do  -- Mago ------------------------------------------------------------------
    P("mago", "sparkle", "Mago", "Mage", "Portais, comida e água", "Portals, food and water")
    S("Pedidos de mago", "Mage requests")
    O("magenote", nil, "Só para magos", "Mages only", "Estas opções valem só para personagens magos.", "These options only apply to mage characters.", { full = true, id = "mago_aviso" })
    O("check", "char:mage.on", "Ouvir pedidos de mago", "Listen for mage requests", "Portal, comida e água entram na lista junto com os encantamentos.", "Portals, food and water go into the list with the enchants.", { mage = true })
    O("check", "char:mage.autoPortal", "Convidar quem pede portal", "Invite for portals", "Precisa do convite automático ligado e de um destino que você faz.", "Needs auto invite on and a destination you can open.", { mage = true, dep = "char:mage.on" })
    O("check", "char:mage.autoFood", "Convidar quem pede comida ou água", "Invite for food or water", "Precisa do convite automático ligado.", "Needs auto invite on.", { mage = true, dep = "char:mage.on" })
    S("O que eu ofereço", "What I offer")
    O("mage", nil, "Portais", "Portals", "Clique para ligar ou desligar cada destino.", "Click to turn each destination on or off.", { full = true, id = "portais", what = "Dests", put = "SetDest", also = { "char:mage.offDest" } })
    O("mage", nil, "Comida e água", "Food and water", "Clique para ligar ou desligar.", "Click to turn on or off.", { full = true, id = "comida", what = "Dishes", put = "SetDish", also = { "char:mage.offDish" } })
end

do  -- Receitas --------------------------------------------------------------
    P("receitas", "book", "Receitas", "Recipes", "O que você oferece e até quanto", "What you offer and up to how many")
    S("Lista de receitas", "Recipe list")
    O("check", "char:estado.autoSync", "Ler as receitas sozinho", "Read the recipes by itself", "Ao aprender algo ou abrir Encantamento, atualiza a lista.", "Learning something or opening Enchanting refreshes the list.")
    O("check", "receitas.favFirst", "Favoritas primeiro", "Favourites first", "Em qualquer ordem, as favoritas ficam no alto.", "In any order, favourites stay on top.")
    S("Alto valor", "High value")
    O("recipes", nil, "Receitas de alto valor", "High value recipes", "Ganham uma moeda na lista e na barra de troca, para você não cobrar pouco.", "They get a coin in the list and the trade bar, so you don't undercharge.", { full = true, id = "altovalor", which = "alto", also = { "altoValor.list" } })
    S("Desligadas e com limite", "Off and limited")
    O("limits", nil, "Limite por receita", "Limit per recipe", "Zero desliga a receita para clientes. Um número conta quantas ainda faz e desliga no fim.", "Zero turns the recipe off for customers. A number counts how many are left, then turns it off.", { full = true, id = "limites", also = { "char:limites.list" } })
    S("Ocultas", "Hidden")
    O("recipes", nil, "Receitas ocultas", "Hidden recipes", "Não aparecem na lista. Vale só para este personagem.", "They don't show in the list. Only for this character.", { full = true, id = "ocultas", which = "oculta", also = { "char:oculto.list" } })
end

do  -- Teclas ----------------------------------------------------------------
    P("teclas", "list", "Teclas", "Keys", "Atalhos do teclado e do mouse", "Keyboard and mouse shortcuts")
    S("Desencantar e encantar", "Disenchant and enchant")
    local function K(binding, ...)
        local d = O("key", nil, ...)
        d.binding, d.id = binding, binding
    end
    K("CLICK EncantadorDEButton:LeftButton", "Desencantar o próximo item", "Disenchant the next item", "Com a janela fechada, o primeiro toque só abre a janela.", "With the window closed, the first press only opens it.")
    K("ENCANTADOR_PULAR", "Pular: agora não", "Skip: not now", "Tira o item da vez até o próximo login.", "Takes the item out until the next login.")
    K("ENCANTADOR_NUNCA", "Nunca desencantar este", "Never disenchant this", "Põe o item na lista de nunca.", "Puts the item on the never list.")
    K("CLICK EncantadorApplyButton:LeftButton", "Encantar o item escolhido", "Enchant the chosen item", "Vale com a página Encantar aberta.", "Works with the Enchant page open.")
    S("Anunciar", "Advertise")
    K("ENCANTADOR_ANUNCIO_PROXIMO", "Anunciar no próximo canal", "Advertise in the next channel", "O próximo canal marcado que já pode.", "The next ticked channel that is ready.")
    K("ENCANTADOR_ANUNCIO_TRADE", "Anunciar no Comércio", "Advertise in Trade", "Manda o anúncio no canal Comércio.", "Sends the advertisement in the Trade channel.")
    K("ENCANTADOR_ANUNCIO_YELL", "Anunciar gritando", "Advertise by yelling", "Manda o anúncio em /gritar.", "Sends the advertisement with /yell.")
    S("Janelas", "Windows")
    K("ENCANTADOR_JANELA", "Abrir o Encantador", "Open Encantador", "Abre e fecha a janela principal.", "Opens and closes the main window.")
    K("ENCANTADOR_FILA", "Abrir a janela de desencantar", "Open the disenchant window", "Abre e fecha a janelinha da fila.", "Opens and closes the small queue window.")
    S("Alcance", "Reach")
    O("check", nil, "Teclas só deste personagem", "Keys only for this character", "Usa um conjunto de teclas separado dos outros personagens. Vale para todas as teclas do jogo.",
        "Uses a key set separate from your other characters. Applies to all the game's keys.", { id = "teclas_personagem" })
end

do  -- Dados -----------------------------------------------------------------
    P("dados", "chart", "Dados", "Data", "Trazer, conferir e apagar", "Bring in, check and delete")
    S("Add-ons antigos", "Old add-ons")
    O("import", nil, "Trazer dados dos add-ons antigos", "Bring data from the old add-ons", "Copia favoritas, pagamentos, listas e resultados. Os add-ons antigos não são mexidos.", "Copies favourites, payments, lists and results. The old add-ons are not touched.", { full = true, id = "importar", also = { "import.done" } })
    S("Números", "Numbers")
    O("stats", nil, "O que está guardado", "What is stored", "Contagem do que o add-on guardou até agora.", "Count of what the add-on has stored so far.", { full = true, id = "numeros" })
    O("action", nil, "Exportar catálogo", "Export catalogue", "Mostra num texto todas as receitas que este cliente já revelou.", "Shows as text every recipe this client has revealed.", { full = true, id = "catalogo" })
    S("Apagar", "Delete")
    O("action", nil, "Apagar pedidos fechados", "Delete closed orders", "Só o histórico de pedidos. Os pagamentos e os clientes ativos ficam.", "Only the order history. Payments and active customers stay.", { full = true, id = "apagar_pedidos", kind = "danger" })
    O("action", nil, "Apagar pagamentos", "Delete payments", "Todo o registro de ouro, de todos os personagens.", "The whole gold log, of every character.", { full = true, id = "apagar_pagamentos", kind = "danger" })
    O("action", nil, "Apagar conversas", "Delete conversations", "As conversas guardadas deste personagem.", "This character's saved conversations.", { full = true, id = "apagar_conversas", kind = "danger" })
    O("action", nil, "Apagar o que aprendi", "Delete what I learned", "Os seus resultados de desencante. A conta volta a ser só a tabela.", "Your disenchant results. The estimate goes back to the table only.", { full = true, id = "apagar_aprendizado", kind = "danger" })
    O("action", nil, "Apagar preços lidos", "Delete read prices", "As suas leituras da casa de leilões. Os preços digitados ficam.", "Your auction house readings. The typed prices stay.", { full = true, id = "apagar_precos", kind = "danger" })
    O("action", nil, "Apagar tudo", "Delete everything", "Volta ao estado de recém-instalado: opções, histórico e listas. A interface recarrega.", "Back to a fresh install: options, history and lists. The interface reloads.", { full = true, id = "apagar_tudo", kind = "danger" })
end

do  -- Sobre -----------------------------------------------------------------
    P("sobre", "help", "Sobre", "About", "Versão, autor e comandos", "Version, author and commands")
    S("Encantador", "Encantador")
    O("about", nil, "Versão e autor", "Version and author", "Quem fez e em que versão você está.", "Who made it and which version you have.", { full = true, id = "versao" })
    S("Comandos", "Commands")
    O("commands", nil, "Comandos do chat", "Chat commands", "Digite no chat. /encantador faz o mesmo que /enc.", "Type them in chat. /encantador does the same as /enc.", { full = true, id = "comandos" })
end

-- chave, id ou nome de pagina -> definicao, pagina
local function Find(name)
    if type(name) ~= "string" or name == "" then return nil end
    for _, d in ipairs(DEF) do
        if d.key == name or d.id == name or d.key == "char:" .. name then return d, d.page end
    end
    for _, d in ipairs(DEF) do
        for _, k in ipairs(d.also or {}) do
            if k == name or k == "char:" .. name then return d, d.page end
        end
    end
    for _, p in ipairs(PAGES) do if p.key == name then return nil, p.key end end
    -- so a secao ("guard"): a primeira opcao dela
    for _, d in ipairs(DEF) do
        local key = d.key and d.key:gsub("^char:", "")
        if key and key:sub(1, #name + 1) == name .. "." then return d, d.page end
    end
    return nil
end
Options.Find = Find

-------------------------------------------------------------------------------
-- Busca: sem acento e sem maiuscula, nos dois idiomas
-------------------------------------------------------------------------------
local PLAIN = {}
for plain, list in pairs({ a = "áàâãäÁÀÂÃÄ", e = "éèêëÉÈÊË", i = "íìîïÍÌÎÏ", o = "óòôõöÓÒÔÕÖ", u = "úùûüÚÙÛÜ", c = "çÇ" }) do
    for ch in list:gmatch("[\194-\244][\128-\191]*") do PLAIN[ch] = plain end
end
local function Fold(text)
    return (tostring(text or ""):gsub("[\194-\244][\128-\191]*", PLAIN)):lower()
end

local index
local function Index()
    if index then return index end
    index = {}
    local pages = {}
    for _, p in ipairs(PAGES) do pages[p.key] = p.label end
    local function Both(t) return t and (t .. " " .. (NS.Locale.en[t] or "")) or "" end
    for i, d in ipairs(DEF) do
        index[i] = { def = d, label = Fold(Both(d.label)), all = Fold(Both(d.label) .. " " .. Both(d.desc) .. " " .. Both(d.section) .. " " .. Both(pages[d.page])) }
    end
    return index
end

-- Todas as palavras precisam bater. Primeiro as que batem no nome.
function Options.Search(text)
    local words = {}
    for w in Fold(text):gmatch("%S+") do words[#words + 1] = w end
    if #strtrim(tostring(text or "")) < 2 or #words == 0 then return {} end
    local first, rest = {}, {}
    for _, e in ipairs(Index()) do
        local inLabel, inAll = true, true
        for _, w in ipairs(words) do
            if not e.label:find(w, 1, true) then inLabel = false end
            if not e.all:find(w, 1, true) then inAll = false end
        end
        if inLabel then first[#first + 1] = e.def elseif inAll then rest[#rest + 1] = e.def end
    end
    for _, d in ipairs(rest) do first[#first + 1] = d end
    return first
end

-------------------------------------------------------------------------------
-- Pecas. Toda peca e um quadro com SetWide(largura) (ajusta a propria altura) e
-- Refresh() (le de novo o que esta salvo).
-------------------------------------------------------------------------------
local root, scroll, nav, results, searchBox
local built = {}                        -- [pagina] = { frame, sections, items = { [def] = quadro } }
local openPage
local Relayout                          -- arruma a pagina aberta (definida adiante)

local function Enabled(def)
    if def.mage then
        local ok, _, class = pcall(UnitClass, "player")
        if not ok or NS.IsSecret(class) or class ~= "MAGE" then return false end
    end
    if not def.dep then return true end
    local v = Get(def.dep)
    return v ~= nil and v ~= false and v ~= 0 and v ~= ""
end

local function Label(parent, size, color) return NS.Kit.Text(parent, size or 12, color or "text"):Wrap(100) end
local function Height(fs) return Up(fs:GetStringHeight()) end
local function Font() return NS.Kit.FontScale() end

local MAKE = {}

function MAKE.check(parent, def)
    local function Read()
        if def.id == "teclas_personagem" then
            local ok, set = pcall(GetCurrentBindingSet or error)
            return ok and set == 2
        end
        local v = Bool(Get(def.key))
        if def.invert then v = not v end
        return v
    end
    local b
    b = NS.Kit.Check(parent, def.label, Read, function(v)
        if def.id == "teclas_personagem" then ACTION.teclas_personagem(v) return end
        if def.invert then v = not v end
        Write(def, v)
    end)
    b:SetTip(def.label, def.desc)
    function b:SetWide(w) self:SetMaxWidth(w) end
    return b
end

function MAKE.slider(parent, def)
    local f = NS.Kit.Slider(parent, def.label, def.min, def.max, def.step, function() return Num(def) end, function(v) Write(def, v) end,
        def.fmt or "%d", { width = 200, onRelease = def.onRelease })
    NS.Kit.Tooltip(f.slider, def.label, def.desc)
    function f:SetWide(w)
        self:SetWidth(w)
        self:SetHeight(max(36, floor(16 * Font()) + 20))
        self.label:Shrink(0.8)
    end
    return f
end

-- nome em cima, peca embaixo
local function NewFrame(parent, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(200, h or 24)
    return f
end
local function Field(f, def, control, width)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT")
    f.label:SetText(def.label)
    f.control = control
    f:EnableMouse(true)
    NS.Kit.Tooltip(f, def.label, def.desc)
    function f:SetWide(w)
        self.label:Wrap(w)
        local top = Height(self.label) + 4
        control:ClearAllPoints()
        control:SetPoint("TOPLEFT", 0, -top)
        if width then control:SetWidth(min(w, floor(width * max(1, Font() * 0.9)))) end
        self:SetWidth(w)
        self:SetHeight(top + (control:GetHeight() or 24))
    end
    function f:Refresh() if control.Refresh then control:Refresh() end end
    return f
end
function MAKE.choice(parent, def)
    local f = NewFrame(parent, 44)
    local d = NS.Kit.Dropdown(f, 230, def.list, function() return Get(def.key) end, function(v) Write(def, v) end)
    d:SetTip(def.label, def.desc)
    Field(f, def, d, 260)
    function f:SetEnabled(on)
        d:SetEnabled(on)
        self:SetAlpha(on and 1 or 0.6)
    end
    return f
end

local function BoxField(parent, def, opts, width, show, store)
    local f = NewFrame(parent, 44)
    opts.placeholder = def.zero or def.placeholder
    opts.onCommit = store
    local box = NS.Kit.EditBox(f, width, 24, opts)
    NS.Kit.Tooltip(box, def.label, def.desc)
    Field(f, def, box, width)
    function f:Refresh()
        if not box.focused then box:SetValue(show()) end    -- nao apaga o que esta sendo escrito
    end
    function f:SetEnabled(on)
        box.edit:SetEnabled(on and true or false)
        self:SetAlpha(on and 1 or 0.5)
    end
    f:Refresh()
    return f
end

function MAKE.money(parent, def)
    return BoxField(parent, def, { money = true }, 150, function()
        local v = Num(def)
        return v > 0 and v or nil
    end, function(v) Write(def, max(0, floor(tonumber(v) or 0))) end)
end

function MAKE.number(parent, def)
    return BoxField(parent, def, { numeric = true, maxLetters = 6 }, 150, function()
        local v = Num(def)
        return v > 0 and v or nil
    end, function(v) Write(def, max(def.min or 0, min(def.max or 1e6, floor(tonumber(v) or 0)))) end)
end

function MAKE.text(parent, def)
    return BoxField(parent, def, { maxLetters = def.maxLetters }, 260, function()
        local v = Get(def.key)
        return type(v) == "string" and v or ""
    end, function(v) Write(def, strtrim(tostring(v or ""))) end)
end

function MAKE.key(parent, def)
    local f = NewFrame(parent, 44)
    local box = NS.Kit.KeyBox(f, def.binding)
    return Field(f, def, box)
end

-- aviso sonoro: liga, escolhe e testa
function MAKE.cue(parent, def)
    local Kit = NS.Kit
    local cue = def.key:match("%.(.+)$")
    local f = NewFrame(parent, 50)
    f.check = Kit.Check(f, def.label, function() return Bool(Get(def.key)) end, function(v) Write(def, v) end)
    f.check:SetTip(def.label, def.desc)
    f.check:SetPoint("TOPLEFT")
    f.drop = Kit.Dropdown(f, 190, function()
        local out = { { value = "", label = "Som de fábrica" } }
        for _, c in ipairs(Table(Call("Sound", "Choices"))) do out[#out + 1] = { value = c.key, label = c.label } end
        return out
    end, function()
        local v = Table(Get("sound.choice"))[cue]
        return type(v) == "string" and v or ""
    end, function(v)
        if v == "" then v = nil end
        if Has("Sound", "Set") then Call("Sound", "Set", cue, v) end
        NS.Emit("OPCAO", "sound", "choice")
        Call("Sound", "Test", cue)
    end)
    f.drop:SetTip("Qual som", "Escolher já toca o som.")
    f.test = Kit.IconButton(f, "play", 22, "Testar o som", function() Call("Sound", "Test", cue) end)
    function f:SetWide(w)
        self:SetWidth(w)
        self.check:SetMaxWidth(w)
        local top = Up(self.check:GetHeight()) + 4
        self.drop:ClearAllPoints()
        self.drop:SetPoint("TOPLEFT", 25, -top)
        self.drop:SetWidth(max(60, min(w - 25 - 30, floor(230 * max(1, Font() * 0.9)))))
        self.test:ClearAllPoints()
        self.test:SetPoint("LEFT", self.drop, "RIGHT", 6, 0)
        self:SetHeight(top + 24)
    end
    function f:Refresh()
        self.check:Refresh()
        self.drop:Refresh()
    end
    function f:SetEnabled(on)
        self.check:SetEnabled(on)
        self.drop:SetEnabled(on)
        self.test:SetEnabled(on)
    end
    return f
end
NS.Locale.Add({ ["Som de fábrica"] = "Default sound", ["Qual som"] = "Which sound", ["Escolher já toca o som."] = "Choosing plays the sound.",
    ["Testar o som"] = "Test the sound" })

-- botao com a explicacao do lado
function MAKE.action(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 26)
    f.button = Kit.Button(f, def.label, 120, 26, function(self) if ACTION[def.id] then ACTION[def.id](self) end end, nil, def.kind)
    f.button:SetPoint("TOPLEFT")
    f.button:SetTip(def.label, def.desc)
    f.note = Label(f, 12, "dim")
    f.note:SetText(def.desc)
    f.ruler = Kit.Text(f, 12, "text")
    f.ruler:Hide()
    function f:SetText(label, note)
        self.button:SetLabel(label)
        self.note:SetText(note)
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.ruler:SetText(self.button:GetLabel())
        local bw = min(w, max(floor(190 * max(1, Font() * 0.9)), Up(Kit.TextWidth(self.ruler)) + 32))
        self.button:SetWidth(bw)
        self.button:SetLabel(self.button:GetLabel())
        self.note:ClearAllPoints()
        if w - bw - 12 >= 200 then
            self.note:Wrap(w - bw - 12)
            local h = Height(self.note)
            self.note:SetPoint("TOPLEFT", bw + 12, -max(0, floor((26 - h) / 2)))
            self:SetHeight(max(26, h))
        else
            self.note:Wrap(w)
            self.note:SetPoint("TOPLEFT", 0, -30)
            self:SetHeight(30 + Height(self.note))
        end
    end
    function f:Refresh() end
    function f:SetEnabled(on) self.button:SetEnabled(on) end
    return f
end

-------------------------------------------------------------------------------
-- Acoes dos botoes
-------------------------------------------------------------------------------
function ACTION.restaurar() if NS.UI.Main then NS.UI.Main.Reset() end end
function ACTION.palavras() if NS.UI.Main then NS.UI.Main.Open("mensagens", "palavras") end end

local function Done(text) NS.Kit.Toast(text, "ok") Options.Refresh() end

function ACTION.catalogo()
    local rows, seen = {}, Table(Get("catalogo.recipes"))
    for id, r in pairs(seen) do
        if type(id) == "number" and type(r) == "table" then
            rows[#rows + 1] = { id = id, name = tostring(r.en or r.name or Call("Prof", "Label", id) or "?") }
        end
    end
    if #rows == 0 then
        NS.Kit.Toast("Nenhuma receita vista ainda: abra Encantamento uma vez.", "warn")
        return
    end
    table.sort(rows, function(a, b) return a.id < b.id end)
    local out = {}
    for i, r in ipairs(rows) do out[i] = r.id .. ";" .. r.name end
    NS.Kit.CopyBox("Catálogo de receitas", table.concat(out, "\n"))
end

function ACTION.apagar_pedidos()
    local rows = Table(Call("Orders", "History"))
    if #rows == 0 then NS.Kit.Toast("Não há pedidos fechados.", "ok") return end
    NS.Confirm(NS.T("Apagar %d pedidos fechados? Não tem volta.", #rows), function()
        local ns = {}
        for i, r in ipairs(Table(Call("Orders", "History"))) do ns[i] = r.n end
        for _, n in ipairs(ns) do Call("Orders", "DeleteHistory", n) end
        Done("Pedidos fechados apagados.")
    end)
end
function ACTION.apagar_pagamentos()
    NS.Confirm(NS.T("Apagar todos os pagamentos, de todos os personagens? Não tem volta."), function()
        Call("Ledger", "Wipe")
        Done("Pagamentos apagados.")
    end)
end
function ACTION.apagar_conversas()
    NS.Confirm(NS.T("Apagar as conversas guardadas deste personagem?"), function()
        Call("Log", "Clear")
        Done("Conversas apagadas.")
    end)
end
function ACTION.apagar_aprendizado()
    NS.Confirm(NS.T("Apagar tudo que o add-on aprendeu com os seus desencantes? Não tem volta."), function()
        Call("Learn", "Purge")
        Done("Resultados apagados.")
    end)
end
function ACTION.apagar_precos()
    NS.Confirm(NS.T("Apagar as suas leituras da casa de leilões? Os preços digitados ficam."), function()
        local prices = NS.DB().prices
        if type(prices) == "table" then prices.seen, prices.vendor = {}, {} end
        NS.Emit("OPCAO", "prices", "seen")          -- os precos guardados na memoria saem junto
        NS.Emit("PRECOS")
        Done("Preços lidos apagados.")
    end)
end
function ACTION.apagar_tudo()
    NS.Confirm(NS.T("Apagar TUDO do Encantador nesta conta e neste personagem? Opções, pagamentos, clientes e listas. Não tem volta."), function()
        -- segunda pergunta: aqui nao sobra nada. No quadro seguinte, porque a caixa
        -- do jogo e a mesma e ainda vai se esconder por causa deste clique.
        NS.After(0, function()
            NS.Confirm(NS.T("Última chance: apagar tudo e recarregar a interface?"), function()
                _G.EncantadorDB, _G.EncantadorCharDB = nil, nil
                NS.DB()
                NS.Char()
                local reload = C_UI and C_UI.Reload or ReloadUI
                if type(reload) == "function" then pcall(reload) end
            end)
        end)
    end)
end

-- Conjunto 1 = conta, 2 = personagem. Ligar copia as teclas de agora.
function ACTION.teclas_personagem(on)
    if NS.InCombat() then
        NS.Kit.Toast("Em combate não dá para mudar teclas.", "warn")
        return
    end
    local save = SaveBindings or AttemptToSaveBindings
    if not save then return end
    if on then
        pcall(save, 2)
        Done("Teclas separadas para este personagem.")
        return
    end
    NS.Confirm(NS.T("Voltar às teclas da conta? As teclas só deste personagem são apagadas."), function()
        if NS.InCombat() then return end
        if LoadBindings then pcall(LoadBindings, 1) end
        pcall(save, 1)
        Done("Teclas da conta de volta.")
    end)
end
NS.Locale.Add({
    ["Nenhuma receita vista ainda: abra Encantamento uma vez."] = "No recipe seen yet: open Enchanting once.",
    ["Catálogo de receitas"] = "Recipe catalogue",
    ["Não há pedidos fechados."] = "There are no closed orders.",
    ["Apagar %d pedidos fechados? Não tem volta."] = "Delete %d closed orders? This cannot be undone.",
    ["Pedidos fechados apagados."] = "Closed orders deleted.",
    ["Apagar todos os pagamentos, de todos os personagens? Não tem volta."] = "Delete every payment, of every character? This cannot be undone.",
    ["Pagamentos apagados."] = "Payments deleted.",
    ["Apagar as conversas guardadas deste personagem?"] = "Delete this character's saved conversations?",
    ["Conversas apagadas."] = "Conversations deleted.",
    ["Apagar tudo que o add-on aprendeu com os seus desencantes? Não tem volta."] = "Delete everything the add-on learned from your disenchants? This cannot be undone.",
    ["Resultados apagados."] = "Results deleted.",
    ["Apagar as suas leituras da casa de leilões? Os preços digitados ficam."] = "Delete your auction house readings? The typed prices stay.",
    ["Preços lidos apagados."] = "Read prices deleted.",
    ["Apagar TUDO do Encantador nesta conta e neste personagem? Opções, pagamentos, clientes e listas. Não tem volta."] =
        "Delete EVERYTHING of Encantador on this account and character? Options, payments, customers and lists. This cannot be undone.",
    ["Última chance: apagar tudo e recarregar a interface?"] = "Last chance: delete everything and reload the interface?",
    ["Teclas separadas para este personagem."] = "This character now has its own keys.",
    ["Voltar às teclas da conta? As teclas só deste personagem são apagadas."] = "Go back to the account keys? This character's own keys are deleted.",
    ["Teclas da conta de volta."] = "Account keys are back.",
    ["não some"] = "never", ["nunca"] = "never", ["na hora"] = "at once", ["não junta"] = "don't merge",
    ["sem limite"] = "no limit", ["qualquer lucro"] = "any profit", ["tanto faz"] = "any",
})

-------------------------------------------------------------------------------
-- Blocos: pecas maiores, uma de cada
-------------------------------------------------------------------------------
-- Desligar tudo / ligar de novo. ui.saved guarda como estava.
local SWITCHES = { "de.tip", "fila.on", "ah.tab", "trade.bar" }
function BLOCKS.alloff(parent, def)
    local f = MAKE.action(parent, def)
    local function Off() return next(Table(Get("ui.saved"))) ~= nil end
    f.button:SetOnClick(function()
        local saved = Table(Get("ui.saved"))
        if Off() then
            NS.DB().ui.saved = {}
            for _, key in ipairs(SWITCHES) do if saved[key] == true then Set(key, true) end end
            local mode = saved.mode
            if mode ~= "sempre" and mode ~= "janela" then mode = "sempre" end
            SETTER["char:estado.mode"](mode)
        else
            local keep = { mode = tostring(Get("char:estado.mode") or "sempre") }
            for _, key in ipairs(SWITCHES) do keep[key] = Get(key) == true end
            NS.DB().ui.saved = keep
            for _, key in ipairs(SWITCHES) do Set(key, false) end
            SETTER["char:estado.mode"]("desligado")
        end
        Options.Refresh()
    end)
    function f:Refresh()
        local off = Off()
        self:SetText(off and "Ligar tudo de novo" or "Desligar tudo", off and "Está tudo desligado. Este botão liga de novo o que estava ligado antes." or def.desc)
        self.button:SetOn(off)
    end
    f:Refresh()
    return f
end

-- Cores proprias: um quadrado por cor da paleta
local COLOR_NAMES = {
    bg = "Página", card = "Cartão", edge = "Contorno", gold = "Título", text = "Letra", dim = "Letra secundária", accent = "Link", line = "Fio",
    primary = "Escolhido", green = "Verde: bom", red = "Vermelho: ruim", amber = "Âmbar: atenção", grey = "Cinza: apagado", blue = "Azul: raro", band = "Faixa de título",
}
function BLOCKS.colors(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 100)
    f.note = Label(f, 12, "dim")
    f.note:SetPoint("TOPLEFT")
    f.boxes = {}
    local fixed
    local function Own()
        local ui = NS.DB().ui
        if type(ui.customTheme) ~= "table" then ui.customTheme = {} end
        return ui.customTheme
    end
    for _, key in ipairs(Kit.PALETTE or {}) do
        f.boxes[#f.boxes + 1] = Kit.Swatch(f, function() return Kit.C[key] end, function(c)
            Own()[key] = c
            local ok, list = Kit.AddTheme("custom", Own())
            fixed = ok and type(list) == "table" and list or nil
            NS.Emit("OPCAO", "ui", "customTheme")
        end, COLOR_NAMES[key] or key)
    end
    f.row = Kit.Flow(f, 300)
    for _, base in ipairs({ { "livro", "Recomeçar do Livro" }, { "noite", "Recomeçar da Noite" } }) do
        f.row:Add(Kit.Button(f.row, base[2], nil, 24, function(self)
            Kit.Ask(self, "Perder as suas cores?", 3, function()
                NS.DB().ui.customTheme = { base = base[1] }
                fixed = nil
                Kit.AddTheme("custom", NS.DB().ui.customTheme)
                NS.Emit("OPCAO", "ui", "customTheme")
            end)
        end))
    end
    function f:Refresh()
        for _, b in ipairs(self.boxes) do b:Refresh() end
        if fixed and #fixed > 0 then
            local names = {}
            for i, k in ipairs(fixed) do names[i] = NS.T(COLOR_NAMES[k] or k) end
            self.note:SetText(NS.T("Ajustei para dar leitura: %s.", table.concat(names, ", ")))
            self.note:SetColor("amber")
        else
            self.note:SetText(def.desc)
            self.note:SetColor("dim")
        end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.note:Wrap(w)
        local y, x, rowH = Height(self.note) + 8, 0, 0
        for _, b in ipairs(self.boxes) do
            local bw = b:GetWidth() or 240
            if x > 0 and x + bw > w then x, y = 0, y + rowH + 6 end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -y)
            x, rowH = x + bw + 16, b:GetHeight() or 24
        end
        y = y + rowH + 10
        self.row:SetWidth(w)
        self.row:Layout()
        self.row:ClearAllPoints()
        self.row:SetPoint("TOPLEFT", 0, -y)
        self:SetHeight(y + (self.row:GetHeight() or 24))
    end
    f.hiddenWhen = function() return Get("ui.theme") ~= "custom" end
    f:Refresh()
    return f
end

-- Linha de exemplo do destaque, num fundo escuro como o do chat
function BLOCKS.hlsample(parent)
    local Kit = NS.Kit
    local f = NewFrame(parent, 30)
    f._piece = true
    Kit.Fill(f, "input", 0.96):SetAllPoints()
    Kit.Edges(f, "metal", 0.7)
    f.bar = Kit.Fill(f, "green", 0.35, "BORDER")
    f.bar:SetPoint("TOPLEFT", 4, -4)
    f.bar:SetPoint("BOTTOMRIGHT", -4, 4)
    f.text = Kit.Text(f, 12, "inputText"):OnDark()
    f.text:SetPoint("LEFT", 10, 0)
    function f:Refresh()
        local hl = Table(NS.DB().hl)
        local on = hl.on == true
        local sample = on and Call("Highlight", "Sample")
        self.text:SetText("[Ana Maria]: " .. (type(sample) == "string" and sample or "LF enchanter, +7 stam to chest pls"))
        local c
        for _, row in ipairs(Table(Call("Highlight", "Colors"))) do if row.index == hl.color then c = { row.r, row.g, row.b } end end
        local can = Call("Highlight", "CanBar") ~= false
        self.bar:SetShown(on and hl.bar == true and can and c ~= nil)
        if c then self.bar:SetFill(c, max(0.1, min(0.8, tonumber(hl.alpha) or 0.35))) end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self:SetHeight(max(30, Up(16 * Font()) + 14))
        self.text:Fit(w - 20)
    end
    f:Refresh()
    return f
end

-- Tres jeitos de convidar, que nao andam juntos
local INVITE = {
    { value = "auto", label = "Automático", text = "Quem pede algo que você faz é convidado na hora." },
    { value = "cidade", label = "Conferir cidade", text = "Seu clique em Convidar pergunta antes ao jogo onde ele está. Se for em outra cidade, avisa. Escolha a sua cidade aqui embaixo." },
    { value = "clique", label = "Só no clique", text = "Nada sai sozinho: o convite vai quando você clicar em Convidar." },
}
function BLOCKS.invite(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 60)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT")
    f.label:SetText(def.label)
    local function Read()
        if Get("char:estado.autoInvite") == true then return "auto" end
        return Get("svc.cityCheck") == true and "cidade" or "clique"
    end
    local function Put(v)
        if Has("Group", "SetAuto") then
            Call("Group", "SetAuto", v == "auto")
        else
            Set("char:estado.autoInvite", v == "auto")
        end
        if Has("Group", "SetCityCheck") then
            Call("Group", "SetCityCheck", v == "cidade")
        else
            Set("svc.cityCheck", v == "cidade")
        end
        Options.Refresh()
    end
    f.group = Kit.Flow(f, 300, 4)
    f.buttons = {}
    for i, o in ipairs(INVITE) do
        f.buttons[i] = f.group:Add(Kit.Button(f.group, o.label, nil, 24, function() Put(o.value) end, o.text, "quiet"))
        f.buttons[i].value = o.value
    end
    f.text = Label(f, 12, "dim")
    function f:Refresh()
        local v = Read()
        for i, b in ipairs(self.buttons) do
            b:SetOn(b.value == v)
            if b.value == v then self.text:SetText(INVITE[i].text) end
        end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.label:Wrap(w)
        local y = Height(self.label) + 5
        self.group:SetWidth(w)
        self.group:Layout()
        self.group:ClearAllPoints()
        self.group:SetPoint("TOPLEFT", 0, -y)
        y = y + (self.group:GetHeight() or 24) + 6
        self.text:ClearAllPoints()
        self.text:SetPoint("TOPLEFT", 0, -y)
        self.text:Wrap(w)
        self:SetHeight(y + Height(self.text))
    end
    f:Refresh()
    return f
end

-- Linhas de texto com bolinha de estado
function BLOCKS.status(parent)
    local Kit = NS.Kit
    local f = NewFrame(parent, 60)
    f.rows = {}
    function f:Refresh()
        local lines = Table(Call("Prices", "Status"))
        if #lines == 0 then lines = { { text = NS.T("Nenhuma fonte de preço carregada."), ok = false } } end
        for i, l in ipairs(lines) do
            local r = self.rows[i]
            if not r then
                r = { dot = Kit.Fill(self, "green", 1, "ARTWORK"), text = Label(self) }
                r.dot:SetSize(7, 7)
                self.rows[i] = r
            end
            r.dot:SetFill(l.ok and "green" or "grey", 1)
            r.text:SetColor(l.ok and "text" or "dim")
            r.text:SetText(tostring(l.text or ""))
        end
        for i, r in ipairs(self.rows) do
            r.dot:SetShown(lines[i] ~= nil)
            r.text:SetShown(lines[i] ~= nil)
        end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        local y = 0
        for _, r in ipairs(self.rows) do
            if r.text:IsShown() then
                r.text:Wrap(w - 16)
                r.text:ClearAllPoints()
                r.text:SetPoint("TOPLEFT", 16, -y)
                r.dot:ClearAllPoints()
                r.dot:SetPoint("CENTER", self, "TOPLEFT", 5, -(y + floor(8 * Font())))
                y = y + Height(r.text) + 5
            end
        end
        self:SetHeight(max(1, y - 5))
    end
    f:Refresh()
    return f
end

-- Preco digitado: uma celula por material
function BLOCKS.prices(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 100)
    f.cells, f.extra = {}, {}
    f.note = Label(f, 12, "dim")
    f.note:SetPoint("TOPLEFT")
    f.note:SetText(def.desc)
    f.add = Kit.EditBox(f, 260, 24, { placeholder = "Outro item: link ou número", onEnter = function(text)
        local id = NS.ItemIDFrom(text)
        f.add:SetValue(nil)
        if not id then
            NS.Kit.Toast("Não entendi: cole o link ou o número do item.", "warn")
            return
        end
        f.extra[id] = true
        Options.Refresh()
    end })
    local function Cell(i)
        local c = f.cells[i]
        if c then return c end
        c = NewFrame(f, 26)
        c.icon = Kit.ItemIcon(c, 22)
        c.icon:SetPoint("LEFT")
        c.box = Kit.EditBox(c, 92, 24, { money = true, onCommit = function(v)
            if not c.id then return end
            if v and v <= 0 then v = nil end
            if v == nil then f.extra[c.id] = true end       -- a linha nao some da mao de quem apagou
            if Has("Prices", "SetManual") then Call("Prices", "SetManual", c.id, v) end
        end })
        c.x = Kit.IconButton(c.box, "close", 18, "Tirar o meu preço: volta ao automático", function()
            if not c.id then return end
            f.extra[c.id] = true
            if Has("Prices", "SetManual") then Call("Prices", "SetManual", c.id, nil) end
            c.box:ClearFocus()
            c.box:SetValue(nil)
            Options.Refresh()
        end)
        c.box:SetPoint("RIGHT")
        c.x:SetPoint("RIGHT", c.box, "RIGHT", -3, 0)      -- dentro da caixa, como em campo de busca
        c.x:SetFrameLevel((c.box:GetFrameLevel() or 1) + 5)
        c.name = Kit.Text(c, 12, "text")
        c.name:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
        f.cells[i] = c
        return c
    end
    function f:Refresh()
        local ids, seen, more = {}, {}, {}
        for _, id in ipairs(Table(Call("Mats", "All"))) do ids[#ids + 1], seen[id] = id, true end
        for id in pairs(Table(Get("prices.manual"))) do
            if type(id) == "number" and not seen[id] then more[#more + 1], seen[id] = id, true end
        end
        for id in pairs(self.extra) do if not seen[id] then more[#more + 1], seen[id] = id, true end end
        table.sort(more)
        for _, id in ipairs(more) do ids[#ids + 1] = id end
        for i, id in ipairs(ids) do
            local c = Cell(i)
            if c.id ~= id then
                c.id = id
                c.icon:SetItem(id)
            end
            c.name:SetText(tostring(Call("Mats", "Name", id) or "?"))
            local ok, price = NS.Safe(NS.Prices and NS.Prices.Get or function() end, id)
            -- o automatico e so para ler; a caixa guarda apenas o preco que o jogador digitou
            local mine = Call("Prices", "Manual", id)
            c.box:SetPlaceholder(ok and tonumber(price) and NS.T("auto %s", NS.Money(price)) or NS.T("sem preço"))
            c.x:SetShown(mine ~= nil)
            if not c.box.focused then c.box:SetValue(mine) end
            c:Show()
        end
        for i = #ids + 1, #self.cells do
            self.cells[i].id = nil
            self.cells[i]:Hide()
        end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.note:Wrap(w)
        local y = Height(self.note) + 8
        local k = max(1, Font())
        local cols = max(1, min(3, floor((w + 20) / (290 * k + 20))))
        local cw, rh = floor((w - 20 * (cols - 1)) / cols), max(28, floor(18 * k) + 10)
        local n = 0
        for _, c in ipairs(self.cells) do
            if c:IsShown() then
                local col, row = n % cols, floor(n / cols)
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", col * (cw + 20), -(y + row * rh))
                c:SetSize(cw, 26)
                local bw = floor(104 * k)
                c.box:SetWidth(bw)
                c.name:Fit(max(30, cw - bw - 22 - 14))
                n = n + 1
            end
        end
        y = y + ceil(n / cols) * rh + 6
        self.add:ClearAllPoints()
        self.add:SetPoint("TOPLEFT", 0, -y)
        self.add:SetWidth(min(w, floor(270 * k)))
        self:SetHeight(y + 24)
    end
    f:Refresh()
    return f
end

-- Atalhos pra pagina Mensagens
local SHORTCUTS = { { "textos", "Textos" }, { "anuncio", "Anúncio" }, { "comandos", "Comandos !" }, { "perguntas", "Perguntas" }, { "palavras", "Palavras" }, { "testar", "Testar" } }
function BLOCKS.shortcuts(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 26)
    f.row = Kit.Flow(f, 300)
    f.row:SetPoint("TOPLEFT")
    f.buttons = {}
    for _, s in ipairs(SHORTCUTS) do
        f.buttons[s[1]] = f.row:Add(Kit.Button(f.row, s[2], nil, 26, function() NS.UI.Main.Open("mensagens", s[1]) end, def.desc))
    end
    function f:Refresh() end
    function f:SetWide(w)
        self:SetWidth(w)
        self.row:SetWidth(w)
        self.row:Layout()
        self:SetHeight(self.row:GetHeight() or 26)
    end
    return f
end

local function Mage()
    local ok, _, class = pcall(UnitClass, "player")
    return ok and not NS.IsSecret(class) and class == "MAGE"
end
function BLOCKS.magenote(parent)
    local f = NewFrame(parent, 20)
    f.text = Label(f)
    f.text:SetPoint("TOPLEFT")
    function f:Refresh()
        self.text:SetColor(Mage() and "dim" or "amber")
        self.text:SetText(Mage() and "Portal, comida e água podem entrar na mesma lista dos encantamentos." or "Este personagem não é mago: estas opções não têm efeito nele.")
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.text:Wrap(w)
        self:SetHeight(Height(self.text))
    end
    f:Refresh()
    return f
end

-- destinos e pratos: botoes que ligam e desligam
function BLOCKS.mage(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 50)
    f.label = Label(f)
    f.label:SetPoint("TOPLEFT")
    f.label:SetText(def.label)
    f.row = Kit.Flow(f, 300)
    f.none = Label(f, 12, "dim")
    f.none:SetText("Aparece aqui quando você entra com um mago.")
    f.buttons = {}
    function f:Refresh()
        local list = Table(Call("Mage", def.what))
        for i, d in ipairs(list) do
            local b = self.buttons[i]
            if not b then
                b = self.row:Add(Kit.Button(self.row, "", nil, 24, function(me)
                    Call("Mage", def.put, me.key, not me.on)
                    Options.Refresh()
                end))
                self.buttons[i] = b
            end
            b.key = d.key
            b:SetLabel(tostring(d.name or d.key))
            b:SetOn(d.on == true)
            b:SetTip(tostring(d.name or d.key), d.known and (d.on and "Ligado: pedidos disto entram na lista." or "Desligado: pedidos disto são ignorados.")
                or "Você ainda não aprendeu esta magia: não é oferecida.")
            b:Show()
        end
        for i = #list + 1, #self.buttons do self.buttons[i]:Hide() end
        self.none:SetShown(#list == 0)
        self.row:SetShown(#list > 0)
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.label:Wrap(w)
        local y = Height(self.label) + 5
        self.row:SetWidth(w)
        self.row:Layout()
        for _, piece in ipairs({ self.row, self.none }) do
            piece:ClearAllPoints()
            piece:SetPoint("TOPLEFT", 0, -y)
        end
        self.none:Wrap(w)
        self:SetHeight(y + (self.row:IsShown() and self.row:GetHeight() or Height(self.none)))
    end
    f:Refresh()
    return f
end

-- Procura receita pelo nome (so as aprendidas)
local function SearchRecipes(text)
    local out = {}
    for _, id in ipairs(Table(Call("Match", "Search", text, 8, true))) do
        out[#out + 1] = { value = id, label = tostring(Call("Prof", "Label", id) or id) }
    end
    return out
end
local function RecipeBox(parent, onPick)
    local box = NS.Kit.EditBox(parent, 260, 24, { placeholder = "Adicionar receita: digite o nome" })
    NS.Kit.Suggest(box, SearchRecipes, function(id)
        box:SetValue(nil)
        if type(id) == "number" then onPick(id) end
        Options.Refresh()
    end)
    return box
end

-- Lista em etiquetas: alto valor e ocultas
function BLOCKS.recipes(parent, def)
    local Kit = NS.Kit
    local high = def.which == "alto"
    local f = NewFrame(parent, 60)
    f.note = Label(f, 12, "dim")
    f.note:SetPoint("TOPLEFT")
    f.note:SetText(def.desc)
    local function Put(id, on) Call("Prof", high and "SetHigh" or "SetHidden", id, on) end
    local function Ids()
        local out = {}
        for id, on in pairs(Table(Get(high and "altoValor.list" or "char:oculto.list"))) do
            if on == true and type(id) == "number" then out[#out + 1] = { key = id, label = tostring(Call("Prof", "Label", id) or id) } end
        end
        table.sort(out, function(a, b) if a.label ~= b.label then return a.label < b.label end return a.key < b.key end)
        return out
    end
    local ready = false
    f.chips = Kit.Chips(f, 300, { items = Ids, onRemove = function(id) Put(id, false) end, onHeight = function() if ready and Relayout then Relayout() end end })
    ready = true
    f.none = Label(f, 12, "dim")
    f.none:SetText("Nenhuma por enquanto.")
    f.box = RecipeBox(f, function(id) Put(id, true) end)
    function f:Refresh()
        self.chips:Refresh()
        local empty = #Ids() == 0
        self.none:SetShown(empty)
        self.chips:SetShown(not empty)
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.note:Wrap(w)
        local y = Height(self.note) + 8
        self.chips:SetWidth(w)
        self.chips:Layout()
        for _, piece in ipairs({ self.chips, self.none }) do
            piece:ClearAllPoints()
            piece:SetPoint("TOPLEFT", 0, -y)
        end
        self.none:Wrap(w)
        y = y + (self.chips:IsShown() and self.chips:GetHeight() or Height(self.none)) + 8
        self.box:ClearAllPoints()
        self.box:SetPoint("TOPLEFT", 0, -y)
        self.box:SetWidth(min(w, floor(270 * max(1, Font()))))
        self:SetHeight(y + 24)
    end
    f:Refresh()
    return f
end

function BLOCKS.limits(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 60)
    f.rows = {}
    f.note = Label(f, 12, "dim")
    f.note:SetPoint("TOPLEFT")
    f.note:SetText(def.desc)
    f.none = Label(f, 12, "dim")
    f.none:SetText("Nenhuma por enquanto.")
    f.box = RecipeBox(f, function(id) Call("Prof", "SetLimit", id, 0) end)
    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = NewFrame(f, 26)
        r.off = Kit.IconButton(r, "close", 18, "Tirar o limite", function() Call("Prof", "SetLimit", r.id, nil) Options.Refresh() end)
        r.off:SetPoint("RIGHT")
        r.box = Kit.EditBox(r, 60, 24, { numeric = true, maxLetters = 4, onCommit = function(v)
            if r.id then Call("Prof", "SetLimit", r.id, v) end
        end })
        r.box:SetPoint("RIGHT", r.off, "LEFT", -8, 0)
        Kit.Tooltip(r.box, "Quantas ainda faço", "0 = desligada para clientes. Vazio = sem limite.")
        r.name = Kit.Text(r, 12, "text")
        r.name:SetPoint("LEFT")
        f.rows[i] = r
        return r
    end
    function f:Refresh()
        local list = {}
        for id in pairs(Table(Get("char:limites.list"))) do
            local n = type(id) == "number" and Call("Prof", "Limit", id)
            if n then list[#list + 1] = { id = id, n = n, label = tostring(Call("Prof", "Label", id) or id) } end
        end
        table.sort(list, function(a, b) if a.label ~= b.label then return a.label < b.label end return a.id < b.id end)
        for i, it in ipairs(list) do
            local r = Row(i)
            r.id = it.id
            r.name:SetText(it.label)
            r.name:SetColor(it.n == 0 and "grey" or "text")
            if not r.box.focused then r.box:SetValue(it.n) end
            r:Show()
        end
        for i = #list + 1, #self.rows do
            self.rows[i].id = nil
            self.rows[i]:Hide()
        end
        self.none:SetShown(#list == 0)
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.note:Wrap(w)
        self.none:Wrap(w)
        local y = Height(self.note) + 8
        self.none:ClearAllPoints()
        self.none:SetPoint("TOPLEFT", 0, -y)
        if self.none:IsShown() then y = y + Height(self.none) + 8 end
        local rw = min(w, floor(420 * max(1, Font())))
        for _, r in ipairs(self.rows) do
            if r:IsShown() then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -y)
                r:SetWidth(rw)
                r.name:Fit(rw - 60 - 18 - 22)
                y = y + 29
            end
        end
        self.box:ClearAllPoints()
        self.box:SetPoint("TOPLEFT", 0, -(y + 2))
        self.box:SetWidth(min(w, floor(270 * max(1, Font()))))
        self:SetHeight(y + 26)
    end
    f:Refresh()
    return f
end

local imported = 0                      -- quantos IMPORTADO ja ouvi
NS.Listen("IMPORTADO", function()
    imported = imported + 1
    NS.Kit.Toast("Dados trazidos. O resumo está no chat.", "ok")
    NS.Kit.Queue(Options)
end)
function BLOCKS.import(parent, def)
    local Kit = NS.Kit
    local f = NewFrame(parent, 60)
    f.rows = {}
    f.note = Label(f, 12, "dim")
    f.note:SetPoint("TOPLEFT")
    local function Run(key)
        -- ja trazido: o proprio Import pergunta antes; o resultado chega em IMPORTADO
        local before = imported
        local ok, report = NS.Safe(NS.Import.Run, key)
        if not ok then
            Kit.Toast("Não consegui trazer os dados. Veja /enc erros.", "error")
        elseif imported ~= before then
            for _, line in ipairs(Table(report)) do NS.Write("  " .. tostring(line)) end
        end
        Options.Refresh()
    end
    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = NewFrame(f, 40)
        r.title = Label(r, 13, "gold")
        r.title:SetPoint("TOPLEFT")
        r.lines = Label(r, 12, "text")
        r.button = Kit.Button(r, "Trazer", nil, 24, function() if r.key then Run(r.key) end end)
        f.rows[i] = r
        return r
    end
    function f:Refresh()
        local list = Table(Call("Import", "Available"))
        for i, a in ipairs(list) do
            local r = Row(i)
            r.key, r.done = a.key, a.done and true or false
            r.title:SetText(tostring(a.title or a.key))
            r.lines:SetText(table.concat(Table(a.lines), "\n"))
            r.button:SetLabel(r.done and "Trazer de novo" or "Trazer")
            r:Show()
        end
        for i = #list + 1, #self.rows do self.rows[i]:Hide() end
        self.note:SetText(#list > 0 and def.desc or "Não achei Enchanting4Ever, ProEnchanters nem DisenchanterPlus. Se quiser trazer os dados deles, ligue os add-ons e dê /reload.")
    end
    function f:SetWide(w)
        self:SetWidth(w)
        self.note:Wrap(w)
        local y = Height(self.note)
        for _, r in ipairs(self.rows) do
            if r:IsShown() then
                y = y + 10
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -y)
                r:SetWidth(w)
                r.title:Wrap(w)
                r.lines:Wrap(w)
                local h = Height(r.title) + 3
                r.lines:ClearAllPoints()
                r.lines:SetPoint("TOPLEFT", 0, -h)
                h = h + Height(r.lines) + 6
                r.button:ClearAllPoints()
                r.button:SetPoint("TOPLEFT", 0, -h)
                r:SetHeight(h + 24)
                y = y + h + 24
            end
        end
        self:SetHeight(max(1, y))
    end
    f:Refresh()
    return f
end

-- Pares nome / valor
local function Pairs(parent, read)
    local f = NewFrame(parent, 60)
    f.rows = {}
    function f:Refresh()
        local list = read()
        for i, it in ipairs(list) do
            local r = self.rows[i]
            if not r then
                r = { left = Label(self, 12, "dim"), right = Label(self, 12, "text") }
                self.rows[i] = r
            end
            r.left:SetText(it[1])
            r.right:SetText(it[2])
            if it.command then r.left:SetColor("accent") end
        end
        for i, r in ipairs(self.rows) do
            r.left:SetShown(list[i] ~= nil)
            r.right:SetShown(list[i] ~= nil)
        end
    end
    function f:SetWide(w)
        self:SetWidth(w)
        local y, lw = 0, min(floor(w * 0.45), floor(190 * max(1, Font())))
        for _, r in ipairs(self.rows) do
            if r.left:IsShown() then
                r.left:Wrap(lw)
                r.right:Wrap(w - lw - 12)
                r.left:ClearAllPoints()
                r.left:SetPoint("TOPLEFT", 0, -y)
                r.right:ClearAllPoints()
                r.right:SetPoint("TOPLEFT", lw + 12, -y)
                y = y + max(Height(r.left), Height(r.right)) + 5
            end
        end
        self:SetHeight(max(1, y - 5))
    end
    f:Refresh()
    return f
end

local function CountOf(t)
    local n = 0
    for _ in pairs(Table(t)) do n = n + 1 end
    return n
end
function BLOCKS.stats(parent)
    return Pairs(parent, function()
        local learned, known = 0, 0
        if Has("Prof", "Count") then
            local ok, a, b = NS.Safe(NS.Prof.Count)
            if ok then learned, known = tonumber(a) or 0, tonumber(b) or 0 end
        end
        local learn = Table(Call("Learn", "Stats"))
        local paid = 0
        if Has("Ledger", "List") then
            local ok, _, total = NS.Safe(NS.Ledger.List, nil, 1, 1)
            if ok then paid = tonumber(total) or 0 end
        end
        local read = 0
        for _, realm in pairs(Table(Get("prices.seen"))) do read = read + CountOf(realm) end
        return {
            { "Receitas deste personagem", tostring(learned) },
            { "Receitas no catálogo", tostring(known) },
            { "Desencantes aprendidos", tostring(tonumber(learn.disenchants) or 0) },
            { "Itens com resultado", tostring(tonumber(learn.items) or 0) },
            { "Pagamentos", tostring(paid) },
            { "Pedidos fechados", tostring(#Table(Call("Orders", "History"))) },
            { "Preços lidos", tostring(read) },
            { "Linhas de conversa", tostring(#Table(Get("char:conversas.lines"))) },
        }
    end)
end

function BLOCKS.about(parent)
    local Kit = NS.Kit
    local f = NewFrame(parent, 80)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(44, 44)
    f.icon:SetPoint("TOPLEFT")
    Kit.SetIcon(f.icon, "Interface\\AddOns\\Encantador\\Art\\Icon")
    f.name = Label(f, 17, "gold")
    f.by = Label(f, 12, "text")
    f.text = Label(f, 12, "dim")
    f.news = Kit.Button(f, "Ver novidades", nil, 24, function() if NS.UI.News then NS.UI.News.Open() end end)
    function f:Refresh()
        self.name:SetText("Encantador " .. NS.VERSION)
        self.by:SetText("Feito por Azr.")
        self.text:SetText("Escrito do zero, com ideias de quem veio antes: Enchanting4Ever, ProEnchanters e DisenchanterPlus. Obrigado aos autores.")
    end
    function f:SetWide(w)
        self:SetWidth(w)
        local y = 0
        for _, t in ipairs({ self.name, self.by, self.text }) do
            t:Wrap(w - 56)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", 56, -y)
            y = y + Height(t) + 4
        end
        self.news:ClearAllPoints()
        self.news:SetPoint("TOPLEFT", 56, -(y + 4))
        self:SetHeight(y + 28)
    end
    f:Refresh()
    return f
end

local COMMANDS = {
    { "/enc", "abre e fecha a janela" }, { "/enc opcoes", "abre esta página" }, { "/enc fila", "janela de desencantar" }, { "/enc pausar", "pausa a fila de desencantar" },
    { "/enc ah", "aba da casa de leilões" }, { "/enc compras", "lista de compras" }, { "/enc receitas", "lê as receitas agora" }, { "/enc lista", "encantamentos que dá para fazer agora" },
    { "/enc atender", "muda o modo de atendimento" }, { "/enc auto", "liga e desliga o convite automático" }, { "/enc pausa", "pausa os convites" }, { "/enc cidade", "escolhe a minha cidade" },
    { "/enc anuncio proximo", "anuncia no próximo canal" }, { "/enc pedido Nome", "cria um pedido para um jogador" }, { "/enc ignorar Nome", "ignora ou volta a ouvir um jogador" },
    { "/enc ouro", "ouro recebido" }, { "/enc ouro hora", "janelinha de ouro por hora" }, { "/enc teste frase", "mostra como uma frase é lida" }, { "/enc simular frase", "cria um pedido de mentira para treinar" },
    { "/enc precos", "situação das fontes de preço" }, { "/enc afk", "liga e desliga o som AFK" }, { "/enc janela reset", "janelas de volta ao lugar" }, { "/enc escala 110", "tamanho das janelas" },
    { "/enc minimapa", "mostra ou esconde o botão do minimapa" }, { "/enc importar", "traz dados dos add-ons antigos" }, { "/enc lang", "troca o idioma" }, { "/enc erros", "mostra os últimos erros" },
}
function BLOCKS.commands(parent)
    return Pairs(parent, function()
        local out = {}
        for i, c in ipairs(COMMANDS) do out[i] = { c[1], c[2], command = true } end
        return out
    end)
end

-------------------------------------------------------------------------------
-- Pagina
-------------------------------------------------------------------------------
local GAP = 20                          -- entre colunas
local ROW = 10                          -- entre linhas
local MARGIN = 42                       -- faixa de titulo e margem de uma secao

-- O ajuste fino: fica guardado atras de "Mais opções" no fim da pagina. A busca e
-- Options.Jump abrem sozinhas quando a opcao procurada esta aqui.
local EXTRA = {}
for name in ([[
ui.away ui.awayOn ui.scaleAuto ui.opacity ui.locked ui.hideCombat ui.clickSound cores news.auto
svc.inInstance relay.on svc.chDefense svc.chServices svc.chWorld svc.chOther svc.general svc.hideCities words.genLearned words.genFav words.genUnlearned words.genCity words.genLinks
svc.alert svc.tellMissing svc.lifetime svc.dedupe svc.keepHours svc.tradeTop svc.useTarget svc.autoAsked svc.jobFromTrade svc.popupNewest svc.popupWhisper hl.all hl.text hl.bar hl.alpha hl.block hl.icon people.useGlobal
svc.autoGeneral svc.skipCities svc.bypassMax svc.toRaid svc.inviteDelay svc.reinvite svc.trimRealm svc.accept svc.acceptOnly svc.msgDelay svc.welcomeManual svc.welcomeWhisper svc.welcomeHelp svc.orderOnJoin svc.delayOrder mark.float
trade.spotOnlyAsked trade.count trade.whenOff trade.autoOrder trade.useMine trade.expense trade.announce apply.autoConfirm apply.closeGame apply.q1 apply.q2 apply.q3 apply.q4 apply.d1 apply.d2 apply.d3 apply.d4
nod.chat fila.snooze fila.chat guard.maxIlvl guard.enchanted guard.onlyBound guard.margin guard.confirmValue learn.weight de.keepMats de.tipKey de.tipMax de.tipID de.tipIlvl de.tipTitle de.tipRange de.tipDist de.tipZero de.tipSources de.tipReal de.tipAll
ah.sound ah.weapon ah.armor ah.minSales ah.maxStockDays ah.pages ah.perMinute ah.quoteSeconds char:compras.useBags prices.useAux prices.baitPct prices.useVendor
msg.plainMats msg.plainEnchants msg.lower msg.shortMoney msg.greetBook msg.whisperMats msg.spamWarn msgPag.route msgPag.emote msgPag.debounce answers.cmdsGroup answers.cmdsOwn answers.common.preco answers.common.mats answers.common.pode answers.guild answers.whisperReply answers.invite answers.addOrder answers.delay answers.stdPrice char:ads.auto char:ads.lfw log.max log.keep log.clearOnClose
]]):gmatch("%S+") do EXTRA[name] = true end
local function IsExtra(def) return EXTRA[def.key or ""] or EXTRA[def.id or ""] or false end
local function MoreOpen(key) return Table(NS.DB().ui.moreOptions)[key] == true end
local function SetMore(key, on)
    local all = NS.DB().ui.moreOptions
    if type(all) ~= "table" then all = {} NS.DB().ui.moreOptions = all end
    all[key] = on or nil
end

local function BuildPage(key)
    local b = built[key]
    if b then return b end
    local Kit = NS.Kit
    b = { sections = {}, items = {}, key = key }
    built[key] = b
    b.frame = NewFrame(scroll.content, 100)
    b.frame:Hide()
    b.frame:SetPoint("TOPLEFT")
    b.frame:SetPoint("TOPRIGHT")
    b.more = Kit.Button(b.frame, "", nil, 24, function()
        SetMore(key, not MoreOpen(key))
        Relayout()
    end, "Ajustes finos. O que está à vista já basta para a maioria.")
    local last
    for _, def in ipairs(DEF) do
        if def.page == key then
            if not last or last.name ~= def.section then
                last = { name = def.section, box = Kit.Section(b.frame, def.section), items = {} }
                b.sections[#b.sections + 1] = last
            end
            local make = BLOCKS[def.type] or MAKE[def.type]
            local ok, item = NS.Safe(make, last.box.body, def)
            -- uma peca que falhou nao leva a pagina junto
            if ok and type(item) == "table" then
                last.items[#last.items + 1] = { frame = item, def = def }
                b.items[def] = item
            end
        end
    end
    return b
end

-- Poe as pecas em 1 a 3 colunas, linha por linha, e mede as secoes.
local function LayoutPage(b)
    local width = scroll.content:GetWidth() or 0
    if width < 120 then return end
    local inner = width - 20
    local least = floor(270 * max(1, Font()))
    local cols = max(1, min(3, floor((inner + GAP) / (least + GAP))))
    local cw = floor((inner - GAP * (cols - 1)) / cols)
    local y, kept = 0, 0
    local open = MoreOpen(b.key)
    for _, s in ipairs(b.sections) do
        local at, line, col, any = 0, 0, 0, false
        for _, it in ipairs(s.items) do
            local f = it.frame
            local hide = f.hiddenWhen and f.hiddenWhen() or false
            if not hide and IsExtra(it.def) then
                kept = kept + 1
                hide = not open
            end
            any = any or not hide
            f:SetShown(not hide)
            if not hide then
                local full = it.def.full
                if col > 0 and (full or col >= cols) then at, line, col = at + line + ROW, 0, 0 end
                f:SetWide(full and inner or cw)
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", col * (cw + GAP), -at)
                it.y = y + 33 + at
                line = max(line, Up(f:GetHeight()))
                col = full and cols or col + 1
            end
        end
        s.box:SetShown(any)
        if any then
            s.box:ClearAllPoints()
            s.box:SetPoint("TOPLEFT", 0, -y)
            s.box:SetPoint("TOPRIGHT", 0, -y)
            s.box:SetHeight(at + line + MARGIN)
            y = y + at + line + MARGIN + 12
        end
    end
    b.more:SetShown(kept > 0)
    if kept > 0 then
        b.more:SetIcon(open and "up" or "down")
        b.more:SetLabel(open and NS.T("Menos opções") or NS.T("Mais opções (%d)", kept))
        b.more:ClearAllPoints()
        b.more:SetPoint("TOPLEFT", 0, -y)
        y = y + 24 + 12
    end
    b.frame:SetHeight(max(1, y - 12))
    scroll:SetContentHeight(max(1, y - 12))
end

local busy = false
Relayout = function()
    if busy or not root or not openPage then return end
    busy = true
    NS.Safe(LayoutPage, built[openPage])
    busy = false
end

local function PageOf(key)
    for _, p in ipairs(PAGES) do if p.key == key then return p end end
end

local function Heading()
    local text = searchBox and strtrim(searchBox:GetText() or "") or ""
    if results:IsShown() then
        root.title:SetText("Busca")
        root.sub:SetText(NS.T("%d opções com \"%s\"", #results:GetItems(), text))
    else
        local p = PageOf(openPage)
        root.title:SetText(p and p.label or "")
        root.sub:SetText(p and p.desc or "")
    end
end

local function RefreshItems()
    local b = openPage and built[openPage]
    if not b then return end
    for def, f in pairs(b.items) do
        if f.Refresh then NS.Safe(f.Refresh, f) end
        if f.SetEnabled then NS.Safe(f.SetEnabled, f, Enabled(def)) end
    end
    Relayout()
end

local function OpenPage(key)
    if not PageOf(key) then key = PAGES[1].key end
    results:Hide()
    scroll:Show()
    local new = openPage ~= key
    if new and openPage and built[openPage] then built[openPage].frame:Hide() end
    openPage = key
    NS.DB().ui.sub.opcoes = key
    BuildPage(key).frame:Show()
    RefreshItems()
    if new then scroll:ScrollTo(0) end
    nav:Refresh()
    Heading()
end

-- Acende a peca por um instante, pra o olho achar.
local function Flash(frame)
    local Kit = NS.Kit
    local g = root.glow
    if not g then
        g = CreateFrame("Frame", nil, scroll.content)
        g:EnableMouse(false)
        g.fill = Kit.Fill(g, "gold", 0.28)
        g.fill:SetAllPoints()
        g.edge = Kit.Edges(g, "gold", 0.9)
        root.glow = g
    end
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", frame, "TOPLEFT", -5, 4)
    g:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 5, -4)
    g:SetFrameLevel(max(1, (frame:GetFrameLevel() or 2) - 1))
    local left = 1.8
    g:SetAlpha(1)
    g:Show()
    g:SetScript("OnUpdate", NS.Wrap(function(self, elapsed)
        left = left - (tonumber(elapsed) or 0)
        if left <= 0 then
            self:SetScript("OnUpdate", nil)
            self:Hide()
            return
        end
        self:SetAlpha(min(1, left))
    end))
end

-- Vai ate uma opcao: chave, id, pagina ou secao. false = nao existe.
function Options.Jump(name)
    if not root then return false end
    local def, key = Find(name)
    if not key then return false end
    if searchBox:GetText() ~= "" then searchBox:SetValue(nil) end
    if def and IsExtra(def) then SetMore(key, true) end
    OpenPage(key)
    if not def then return true end
    for _, s in ipairs(built[key].sections) do
        for _, it in ipairs(s.items) do
            if it.def == def and it.frame:IsShown() then
                scroll:ScrollTo(max(0, (it.y or 0) - 40))
                Flash(it.frame)
                -- na primeira abertura a largura certa chega um quadro depois e a
                -- opcao muda de altura: rola de novo, se o jogador nao rolou
                local at, want = scroll:GetScroll(), it.y
                NS.After(0.15, function()
                    if openPage == key and it.y ~= want and scroll:GetScroll() == at then scroll:ScrollTo(max(0, it.y - 40)) end
                end)
            end
        end
    end
    return true
end

local function JumpDef(def)
    searchBox:SetValue(nil)
    searchBox:ClearFocus()
    Options.Jump(def.key or def.id)
end

local function RunSearch()
    local text = strtrim(searchBox:GetText() or "")
    if #text < 2 then
        if results:IsShown() then OpenPage(openPage) end
        return
    end
    results:SetItems(Options.Search(text))
    results:ScrollTo(1)
    results:Show()
    scroll:Hide()
    nav:Refresh()
    Heading()
end

-- larguras que acompanham a letra
local function PlaceFrames()
    local w = max(168, min(250, floor(158 * Font())))
    searchBox:SetWidth(w)
    nav:SetWidth(w)
    root.rule:ClearAllPoints()
    root.rule:SetPoint("TOPLEFT", w + 10, 0)
    root.rule:SetPoint("BOTTOMLEFT", w + 10, 0)
    root.right:ClearAllPoints()
    root.right:SetPoint("TOPLEFT", w + 22, 0)
    root.right:SetPoint("BOTTOMRIGHT")
    local top = Height(root.title) + Height(root.sub) + 12
    root.line:ClearAllPoints()
    root.line:SetPoint("TOPLEFT", 0, -(top - 4))
    root.line:SetPoint("TOPRIGHT", 0, -(top - 4))
    root.sub:ClearAllPoints()
    root.sub:SetPoint("TOPLEFT", 0, -(Height(root.title) + 2))
    root.sub:SetPoint("RIGHT")
    for _, f in ipairs({ scroll, results }) do
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -(top + 4))
        f:SetPoint("BOTTOMRIGHT")
    end
end

function Options.Build(parent)
    local Kit = NS.Kit
    root, built, openPage = nil, {}, nil
    local r = CreateFrame("Frame", nil, parent)
    r:SetAllPoints(parent)
    root = r
    searchBox = Kit.EditBox(r, 168, 24, { placeholder = "Buscar opção", maxLetters = 40, onChange = function() if root and root.ready then RunSearch() end end,
        onEnter = function(text)
            local first = Options.Search(text)[1]
            if first then JumpDef(first) end
        end })
    searchBox:SetPoint("TOPLEFT")
    Kit.Tooltip(searchBox, "Buscar opção", "Duas letras bastam. Enter abre a primeira.")
    nav = Kit.List(r, {
        width = 168, height = 300, rowHeight = 25, columns = { { key = "label", flex = true, pad = 24, size = 12 } },
        makeRow = function(row)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(15, 15)
            row:Place(row.icon, "label")
        end,
        draw = function(row, p)
            local on = p.key == openPage and not results:IsShown()
            Kit.SetIcon(row.icon, p.icon, on and "gold" or "dim")
            row.cells.label:SetColor(on and "gold" or "text")
            row.cells.label:SetText(p.label)
        end,
        isSelected = function(p) return p.key == openPage and not results:IsShown() end,
        onClick = function(p)
            searchBox:SetValue(nil)
            searchBox:ClearFocus()
            OpenPage(p.key)
        end,
    })
    nav:ClearAllPoints()
    nav:SetPoint("TOPLEFT", 0, -32)
    nav:SetPoint("BOTTOMLEFT", 0, 0)
    r.rule = Kit.Fill(r, "line", 0.35, "ARTWORK")
    r.rule:SetWidth(1)
    r.right = CreateFrame("Frame", nil, r)
    r.right._bounds = true
    r.title = Kit.Text(r.right, 17, "gold")
    r.title:SetPoint("TOPLEFT")
    r.sub = Kit.Text(r.right, 12, "dim")
    r.sub:Shrink(0.8)
    r.line = Kit.Rule(r.right)
    scroll = Kit.Scroll(r.right, 600, 300)
    results = Kit.List(r.right, {
        rowHeight = 26, empty = "Nenhuma opção com essas palavras.",
        columns = { { key = "label", label = "Opção", flex = true }, { key = "where", label = "Onde fica", width = 250, color = "dim", size = 11 } },
        draw = function(row, def)
            row.cells.label:SetText(def.label)
            local p = PageOf(def.page)
            row.cells.where:SetText(NS.T(p and p.label or "") .. " > " .. NS.T(def.section))
        end,
        onEnter = function(def, row)
            GameTooltip:SetOwner(row, "ANCHOR_TOP")
            GameTooltip:SetText(NS.T(def.label), 1, 0.82, 0, 1, true)
            GameTooltip:AddLine(NS.T(def.desc), 1, 1, 1, true)
            GameTooltip:Show()
        end,
        onClick = function(def) JumpDef(def) end,
    })
    results:Hide()
    PlaceFrames()
    nav:SetItems(PAGES)
    scroll.content:HookScript("OnSizeChanged", NS.Wrap(function() Relayout() end))
    r.ready = true
    return r
end

function Options.Refresh()
    if not root then return end
    if not root:IsVisible() then return end         -- escondida: Main chama ao mostrar
    Heading()
    PlaceFrames()
    nav:Refresh()
    if results:IsShown() then results:Refresh() else RefreshItems() end
end
Options.IsShown = function() return root ~= nil and root:IsVisible() == true end

function Options.Show(sub, arg)
    if not root then return end
    local want = PageOf(sub) and sub or nil
    if type(arg) == "string" and Options.Jump(arg) then return end
    local saved = Table(NS.DB().ui.sub).opcoes
    if want or not openPage then
        if searchBox:GetText() ~= "" then searchBox:SetValue(nil) end
        OpenPage(want or saved)
    end
end

function Options.Hide()
    NS.Kit.CloseMenus()
    if searchBox then searchBox:ClearFocus() end
end
function Options.OnSize() if root then Options.Refresh() end end

for _, signal in ipairs({ "OPCAO", "IDIOMA", "TEMA", "TRABALHO", "PRECOS", "RECEITAS", "APRENDIZADO", "PAGAMENTO" }) do
    NS.Listen(signal, function() if root then NS.Kit.Queue(Options) end end)
end
NS.Listen("IDIOMA", function() index = nil end)

-------------------------------------------------------------------------------
-- Nomes das teclas no menu do jogo
-------------------------------------------------------------------------------
local BINDINGS = {
    ["CLICK EncantadorDEButton:LeftButton"] = "Desencantar o próximo item",
    ENCANTADOR_PULAR = "Pular: agora não", ENCANTADOR_NUNCA = "Nunca desencantar este",
    ["CLICK EncantadorApplyButton:LeftButton"] = "Encantar o item escolhido",
    ENCANTADOR_ANUNCIO_TRADE = "Anunciar no Comércio", ENCANTADOR_ANUNCIO_YELL = "Anunciar gritando",
    ENCANTADOR_ANUNCIO_PROXIMO = "Anunciar no próximo canal",
    ENCANTADOR_JANELA = "Abrir o Encantador", ENCANTADOR_FILA = "Abrir a janela de desencantar",
}
local function NameKeys()
    _G.BINDING_HEADER_ENCANTADOR = "Encantador"
    for name, label in pairs(BINDINGS) do _G["BINDING_NAME_" .. name] = NS.T(label) end
end
NS.OnLoad(NameKeys)
NS.Listen("IDIOMA", NameKeys)

-------------------------------------------------------------------------------
-- Entrada nas opcoes do jogo: so um atalho
-------------------------------------------------------------------------------
local function GameSettings()
    if type(Settings) ~= "table" or type(Settings.RegisterCanvasLayoutCategory) ~= "function" then return end
    local Kit = NS.Kit
    local panel = CreateFrame("Frame", "EncantadorSettingsPanel", UIParent)
    panel:Hide()
    local title = Kit.Text(panel, 18, "btnGold"):OnDark()
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Encantador " .. NS.VERSION)
    local text = Kit.Text(panel, 12, "inputText"):OnDark()
    text:SetPoint("TOPLEFT", 16, -46)
    text:Wrap(480)
    text:SetText("As opções ficam na janela do Encantador, página Opções. No chat: /enc opcoes.")
    local open = Kit.Button(panel, "Abrir Encantador", nil, 26, function()
        local pad = Call("Menu", "Gamepad") == true
        -- fechar o painel do jogo com controle ou em combate da erro nele
        if not pad and not NS.InCombat() and SettingsPanel and HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
        if NS.UI.Main then NS.UI.Main.Open("opcoes") end
    end, nil, "primary")
    open:SetPoint("TOPLEFT", 16, -96)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Encantador")
    if ok and category and type(Settings.RegisterAddOnCategory) == "function" then pcall(Settings.RegisterAddOnCategory, category) end
end
NS.OnLogin(GameSettings)

NS.Slash("opcoes", function(arg)
    arg = strtrim(tostring(arg or ""))
    local first = #arg >= 2 and Options.Search(arg)[1] or nil
    if NS.UI.Main then NS.UI.Main.OpenSetting(first and (first.key or first.id) or nil) end
end, "abre as opções (com uma palavra: vai direto na opção)")

NS.Locale.Add({
    ["Tirar o meu preço: volta ao automático"] = "Remove my price: back to automatic", ["auto %s"] = "auto %s",
    ["Mais opções (%d)"] = "More options (%d)", ["Menos opções"] = "Fewer options", ["Ajustes finos. O que está à vista já basta para a maioria."] = "Fine tuning. What is in sight is enough for most people.",
    ["Ligar tudo de novo"] = "Turn everything back on",
    ["Está tudo desligado. Este botão liga de novo o que estava ligado antes."] = "Everything is off. This button turns back on what was on before.",
    ["Página"] = "Page", ["Cartão"] = "Card", ["Contorno"] = "Outline", ["Título"] = "Title", ["Letra"] = "Text", ["Letra secundária"] = "Secondary text",
    ["Link"] = "Link", ["Fio"] = "Thin line", ["Escolhido"] = "Selected", ["Verde: bom"] = "Green: good", ["Vermelho: ruim"] = "Red: bad", ["Âmbar: atenção"] = "Amber: warning",
    ["Cinza: apagado"] = "Grey: inactive", ["Azul: raro"] = "Blue: rare", ["Faixa de título"] = "Title band",
    ["Recomeçar do Livro"] = "Start over from Book", ["Recomeçar da Noite"] = "Start over from Night", ["Perder as suas cores?"] = "Lose your colours?",
    ["Ajustei para dar leitura: %s."] = "Adjusted so it can be read: %s.",
    ["Automático"] = "Automatic", ["Quem pede algo que você faz é convidado na hora."] = "Whoever asks for something you can do is invited at once.",
    ["Conferir cidade"] = "Check city",
    ["Seu clique em Convidar pergunta antes ao jogo onde ele está. Se for em outra cidade, avisa. Escolha a sua cidade aqui embaixo."] =
        "Your click on Invite first asks the game where they are. If it is another city, it warns you. Choose your city below.",
    ["Só no clique"] = "Only on click", ["Nada sai sozinho: o convite vai quando você clicar em Convidar."] = "Nothing goes out by itself: the invite goes when you click Invite.",
    ["Nenhuma fonte de preço carregada."] = "No price source loaded.",
    ["Outro item: link ou número"] = "Another item: link or number", ["Não entendi: cole o link ou o número do item."] = "I didn't get that: paste the item's link or number.",
    ["sem preço"] = "no price",
    ["Textos"] = "Texts", ["Anúncio"] = "Advertisement", ["Comandos !"] = "! commands", ["Perguntas"] = "Questions", ["Palavras"] = "Words", ["Testar"] = "Test",
    ["Portal, comida e água podem entrar na mesma lista dos encantamentos."] = "Portals, food and water can go into the same list as the enchants.",
    ["Este personagem não é mago: estas opções não têm efeito nele."] = "This character is not a mage: these options have no effect here.",
    ["Aparece aqui quando você entra com um mago."] = "Shows up here when you log in with a mage.",
    ["Ligado: pedidos disto entram na lista."] = "On: requests for this go into the list.", ["Desligado: pedidos disto são ignorados."] = "Off: requests for this are ignored.",
    ["Você ainda não aprendeu esta magia: não é oferecida."] = "You haven't learned this spell yet: it is not offered.",
    ["Adicionar receita: digite o nome"] = "Add a recipe: type its name", ["Nenhuma por enquanto."] = "None yet.",
    ["Tirar o limite"] = "Remove the limit", ["Quantas ainda faço"] = "How many I still make", ["0 = desligada para clientes. Vazio = sem limite."] = "0 = off for customers. Empty = no limit.",
    ["Trazer"] = "Bring", ["Trazer de novo"] = "Bring again",     ["Não consegui trazer os dados. Veja /enc erros."] = "Could not bring the data. See /enc erros.", ["Dados trazidos. O resumo está no chat."] = "Data brought in. The summary is in chat.",
    ["Não achei Enchanting4Ever, ProEnchanters nem DisenchanterPlus. Se quiser trazer os dados deles, ligue os add-ons e dê /reload."] =
        "Enchanting4Ever, ProEnchanters and DisenchanterPlus were not found. To bring their data, enable those add-ons and /reload.",
    ["Receitas deste personagem"] = "This character's recipes", ["Receitas no catálogo"] = "Recipes in the catalogue", ["Desencantes aprendidos"] = "Disenchants learned",
    ["Itens com resultado"] = "Items with results", ["Pagamentos"] = "Payments", ["Pedidos fechados"] = "Closed orders", ["Preços lidos"] = "Scanned prices", ["Linhas de conversa"] = "Conversation lines",
    ["Ver novidades"] = "What's new", ["Feito por Azr."] = "Made by Azr.",
    ["Escrito do zero, com ideias de quem veio antes: Enchanting4Ever, ProEnchanters e DisenchanterPlus. Obrigado aos autores."] =
        "Written from scratch, with ideas from those who came before: Enchanting4Ever, ProEnchanters and DisenchanterPlus. Thanks to their authors.",
    ["abre e fecha a janela"] = "opens and closes the window", ["abre esta página"] = "opens this page", ["pausa a fila de desencantar"] = "pauses the disenchant queue",
    ["aba da casa de leilões"] = "auction house tab", ["lista de compras"] = "shopping list", ["lê as receitas agora"] = "reads the recipes now",
    ["encantamentos que dá para fazer agora"] = "enchants you can make now", ["muda o modo de atendimento"] = "changes the service mode", ["liga e desliga o convite automático"] = "turns auto invite on and off",
    ["pausa os convites"] = "pauses the invites", ["escolhe a minha cidade"] = "chooses my city", ["anuncia no próximo canal"] = "advertises in the next channel",
    ["cria um pedido para um jogador"] = "creates an order for a player", ["ignora ou volta a ouvir um jogador"] = "ignores a player, or hears them again", ["ouro recebido"] = "gold received",
    ["janelinha de ouro por hora"] = "small gold per hour window", ["mostra como uma frase é lida"] = "shows how a sentence is read", ["cria um pedido de mentira para treinar"] = "creates a fake request for practice",
    ["situação das fontes de preço"] = "state of the price sources", ["liga e desliga o som AFK"] = "turns AFK sound on and off", ["janelas de volta ao lugar"] = "windows back in place", ["tamanho das janelas"] = "window size",
    ["mostra ou esconde o botão do minimapa"] = "shows or hides the minimap button", ["traz dados dos add-ons antigos"] = "brings data from the old add-ons", ["troca o idioma"] = "switches the language",
    ["mostra os últimos erros"] = "shows the latest errors", ["janela de desencantar"] = "disenchant window",
    ["Busca"] = "Search", ["%d opções com \"%s\""] = "%d options with \"%s\"", ["Buscar opção"] = "Search options", ["Duas letras bastam. Enter abre a primeira."] = "Two letters are enough. Enter opens the first.",
    ["Nenhuma opção com essas palavras."] = "No option with those words.", ["Opção"] = "Option", ["Onde fica"] = "Where it is",
    ["As opções ficam na janela do Encantador, página Opções. No chat: /enc opcoes."] = "The options are in the Encantador window, Options page. In chat: /enc opcoes.",
    ["Abrir Encantador"] = "Open Encantador", ["Em combate não dá para mudar teclas."] = "Keys can't be changed in combat.",
    ["abre as opções (com uma palavra: vai direto na opção)"] = "opens the options (with a word: goes straight to it)",
})
