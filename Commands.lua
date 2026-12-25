-- Encantador - comandos digitados que juntam mais de um modulo: compras,
-- cidade, ignorar, limparignorados, precos, importar e som. O registro
-- (NS.Slash) e do Core; os outros comandos moram no arquivo de cada modulo.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local ipairs, tostring, type = ipairs, tostring, type

local function Lower(text)
    text = tostring(text or "")
    if NS.Vocab and NS.Vocab.Lower then return NS.Vocab.Lower(text) end
    return text:lower()
end

NS.Slash("compras", function()
    if NS.UI and NS.UI.Main then NS.UI.Main.Open("compras") end
end, "abre a lista de compras")

-- atalhos que o jogador digitaria -> chave da cidade (Data/Vocab.lua)
local OFF = { off = true, nenhuma = true, none = true, desligado = true }
NS.Slash("cidade", function(arg)
    arg = Lower(arg):match("^%s*(.-)%s*$")
    local svc, towns = NS.DB().svc, NS.Vocab.TOWNS
    local pick
    if OFF[arg] then
        pick = "off"
    elseif arg == "auto" then
        pick = "auto"
    elseif arg ~= "" then
        for _, t in ipairs(towns) do
            if arg == Lower(t.key) or arg == Lower(t.name) or arg == Lower(NS.City.Name(t.key)) then pick = t.key end
        end
        for _, t in ipairs(towns) do        -- comeco do nome: "thunder", "storm"
            if not pick and #arg >= 3 and (Lower(t.name):find(arg, 1, true) == 1 or Lower(NS.City.Name(t.key)):find(arg, 1, true) == 1) then
                pick = t.key
            end
        end
        if not pick then
            local keys = {}
            for _, t in ipairs(towns) do keys[#keys + 1] = t.key end
            NS.Print("Não conheço essa cidade. Use: off, auto, %s", table.concat(keys, ", "))
            return
        end
    end
    if pick then
        svc.town = pick
        NS.Emit("OPCAO", "svc", "town")
    end
    if svc.town == "off" then
        NS.Print("Minha cidade: nenhuma.")
    elseif svc.town == "auto" then
        NS.Print("Minha cidade: a cidade onde eu estiver.")
    else
        NS.Print("Minha cidade: %s.", NS.City.Name(svc.town))
    end
end, "mostra ou escolhe a minha cidade (off, auto ou o nome)")

NS.Slash("ignorar", function(name)
    name = NS.Vocab.Trim(tostring(name or ""))
    if name == "" then
        local names = {}
        for _, row in ipairs(NS.People.IgnoredList()) do names[#names + 1] = row.name end
        if #names == 0 then NS.Print("Ninguém ignorado. Use /enc ignorar Nome.") return end
        NS.Print("Ignorados: %s", table.concat(names, ", "))
        return
    end
    local ignored, where = NS.People.Ignored(name)
    if ignored and where == "global" then
        NS.Print("%s está na lista do Global Ignore List: tire por lá.", NS.People.Display(name))
    elseif ignored then
        NS.People.Unignore(name)
        NS.Print("%s não é mais ignorado.", NS.People.Display(name))
    else
        local ok, why = NS.People.Ignore(name)
        if ok then NS.Print("%s ignorado.", NS.People.Display(name)) else NS.Print("Não ignorei: %s.", tostring(why)) end
    end
end, "ignora ou volta a ouvir um jogador; sem nome, mostra a lista")

NS.Slash("limparignorados", function()
    NS.People.ClearTemp()
    NS.Print("Ignorados só por hoje: lista limpa.")
end, "perdoa os ignorados só até sair do jogo")

NS.Slash("precos", function()
    NS.Print("Fontes de preço:")
    for _, line in ipairs(NS.Prices.Status()) do
        NS.Write("  " .. (line.ok and "|cff60c060" or "|cffd09040") .. tostring(line.text) .. "|r")
    end
end, "mostra a situação das fontes de preço")

NS.Slash("importar", function()
    local list = NS.Import.Available()
    if #list == 0 then
        NS.Print("Não achei dados dos add-ons antigos. Eles precisam estar ligados na lista de add-ons do jogo.")
        return
    end
    for _, source in ipairs(list) do
        NS.Print("%s", tostring(source.title))
        local report = NS.Import.Run(source.key)
        for _, line in ipairs(type(report) == "table" and report or {}) do NS.Write("  " .. tostring(line)) end
    end
end, "traz os seus dados dos add-ons antigos")

NS.OnLogin(function()
    local old = NS.OldAddon(true)
    if not old then return end
    NS.After(8, function()
        NS.Print("O %s ainda está ligado. Traga os seus dados com /enc importar e depois desligue-o na lista de add-ons.", old)
        if NS.OldAddon() then NS.Print("Até lá, não mando mensagem nem convite automático, para o cliente não receber em dobro.") end
    end)
end)

local CUES = { "pedido", "entrou", "troca", "achado", "pronto", "clique" }
NS.Slash("som", function(arg)
    local s = NS.DB().sound
    if Lower(arg):find("teste", 1, true) then
        if not s.on then NS.Print("O som do Encantador está desligado. /enc som liga.") return end
        for i, cue in ipairs(CUES) do NS.After((i - 1) * 1.5, function() NS.Sound.Test(cue) end) end
        NS.Print("Tocando os %d avisos.", #CUES)
        return
    end
    s.on = not s.on
    NS.Emit("OPCAO", "sound", "on")
    NS.Print(s.on and "Som do Encantador ligado." or "Som do Encantador desligado.")
end, "liga ou desliga os sons; som teste toca todos")

NS.Locale.Add({
    ["O %s ainda está ligado. Traga os seus dados com /enc importar e depois desligue-o na lista de add-ons."] = "%s is still enabled. Bring your data with /enc importar, then disable it in the add-on list.",
    ["Até lá, não mando mensagem nem convite automático, para o cliente não receber em dobro."] = "Until then I send no automatic message or invite, so customers don't get them twice.",
    ["abre a lista de compras"] = "opens the shopping list",
    ["Não conheço essa cidade. Use: off, auto, %s"] = "I don't know that city. Use: off, auto, %s",
    ["Minha cidade: nenhuma."] = "My city: none.",
    ["Minha cidade: a cidade onde eu estiver."] = "My city: the city I am in.",
    ["Minha cidade: %s."] = "My city: %s.",
    ["mostra ou escolhe a minha cidade (off, auto ou o nome)"] = "shows or picks my city (off, auto or the name)",
    ["Ninguém ignorado. Use /enc ignorar Nome."] = "Nobody ignored. Use /enc ignorar Name.",
    ["Ignorados: %s"] = "Ignored: %s",
    ["%s está na lista do Global Ignore List: tire por lá."] = "%s is on the Global Ignore List: remove them there.",
    ["%s não é mais ignorado."] = "%s is no longer ignored.",
    ["%s ignorado."] = "%s ignored.",
    ["Não ignorei: %s."] = "Not ignored: %s.",
    ["ignora ou volta a ouvir um jogador; sem nome, mostra a lista"] = "ignores or hears a player again; without a name, shows the list",
    ["Ignorados só por hoje: lista limpa."] = "Ignored for today only: list cleared.",
    ["perdoa os ignorados só até sair do jogo"] = "forgives the ones ignored until logout",
    ["Fontes de preço:"] = "Price sources:",
    ["mostra a situação das fontes de preço"] = "shows the state of the price sources",
    ["Não achei dados dos add-ons antigos. Eles precisam estar ligados na lista de add-ons do jogo."] = "No data from the old add-ons found. They must be enabled in the game's add-on list.",
    ["traz os seus dados dos add-ons antigos"] = "brings your data from the old add-ons",
    ["O som do Encantador está desligado. /enc som liga."] = "Encantador's sound is off. /enc som turns it on.",
    ["Tocando os %d avisos."] = "Playing the %d alerts.",
    ["Som do Encantador ligado."] = "Encantador's sound is on.",
    ["Som do Encantador desligado."] = "Encantador's sound is off.",
    ["liga ou desliga os sons; som teste toca todos"] = "turns sounds on or off; som teste plays them all",
})
