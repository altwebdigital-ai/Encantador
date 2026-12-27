-- Encantador - vigia do chat: confere se o sussurro e a mensagem de guilda que
-- chegaram ao jogo apareceram mesmo em alguma janela de chat. So le: nao filtra,
-- nao engancha e nao guarda nada em disco. /enc chat mostra a conta.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local type, pcall, tostring, ipairs = type, pcall, tostring, ipairs

local Watch = {}
NS.ChatWatch = Watch

local WAIT = 0.5                -- s para o jogo e os outros add-ons escreverem a linha
local WINDOWS, LINES, KEEP = 20, 40, 10

local KINDS = { CHAT_MSG_WHISPER = "sussurro", CHAT_MSG_GUILD = "guilda" }
local count = { sussurro = { came = 0, shown = 0, locked = 0 }, guilda = { came = 0, shown = 0, locked = 0 } }
local hidden = {}               -- { kind, who, at } das que nao apareceram

local function Str(v) return type(v) == "string" and not NS.IsSecret(v) and v or nil end

-- so letras e numeros visiveis: cor, icone, link e pontuacao mudam de um chat para outro
local function Bare(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^|:]*:", ""):gsub("|r", "")
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("{.-}", "")
    return (text:lower():gsub("[%s%p%c]+", ""))
end

-- true apareceu; false nao; nil = havia linha protegida, nao da para afirmar
local function Shown(want)
    local unsure = false
    for i = 1, WINDOWS do
        local chat = _G["ChatFrame" .. i]
        if type(chat) == "table" and chat.GetNumMessages and chat.GetMessageInfo then
            local ok, n = pcall(chat.GetNumMessages, chat)
            n = ok and not NS.IsSecret(n) and tonumber(n) or 0
            for at = n, math.max(1, n - LINES + 1), -1 do
                local good, line = pcall(chat.GetMessageInfo, chat, at)
                if good and NS.IsSecret(line) then
                    unsure = true
                elseif good and type(line) == "string" and Bare(line):find(want, 1, true) then
                    return true
                end
            end
        end
    end
    if unsure then return nil end
    return false
end

local function OnLine(event, text, author)
    local c = count[KINDS[event]]
    c.came = c.came + 1
    local who = Str(author)
    text = Str(text)
    local want = text and Bare(text):sub(1, 40) or ""
    if not who or want == "" then
        c.locked = c.locked + 1
        return
    end
    NS.After(WAIT, function()
        local seen = Shown(want)
        if seen then
            c.shown = c.shown + 1
        elseif seen == nil then
            c.locked = c.locked + 1
        else
            table.insert(hidden, 1, { kind = KINDS[event], who = who, at = date and date("%H:%M") or "" })
            hidden[KEEP + 1] = nil
        end
    end)
end
for event in pairs(KINDS) do NS.On(event, OnLine) end

function Watch.Count(kind)
    local c = count[kind]
    return c.came, c.shown, c.locked
end
function Watch.Hidden() return hidden end

NS.Slash("chat", function()
    for _, k in ipairs({ { "sussurro", "Sussurros" }, { "guilda", "Guilda" } }) do
        local c = count[k[1]]
        NS.Print("%s: %d chegaram, %d apareceram no chat, %d não deu para conferir.", NS.T(k[2]), c.came, c.shown, c.locked)
    end
    if #hidden == 0 then return NS.Print("Nenhuma mensagem escondida desde que você entrou.") end
    for _, h in ipairs(hidden) do NS.Print("Não apareceu no chat: %s de %s às %s.", NS.T(h.kind), h.who, h.at) end
    if type(_G.WIM) == "table" then
        NS.Print("O WIM está ligado: ele pode mostrar o sussurro só na janela dele.")
    end
end, "confere se os sussurros e a guilda estão aparecendo no chat")

NS.Locale.Add({
    ["Sussurros"] = "Whispers", ["Guilda"] = "Guild", ["sussurro"] = "whisper", ["guilda"] = "guild",
    ["%s: %d chegaram, %d apareceram no chat, %d não deu para conferir."] = "%s: %d arrived, %d appeared in chat, %d could not be checked.",
    ["Nenhuma mensagem escondida desde que você entrou."] = "No hidden message since you logged in.",
    ["Não apareceu no chat: %s de %s às %s."] = "Did not appear in chat: %s from %s at %s.",
    ["O WIM está ligado: ele pode mostrar o sussurro só na janela dele."] = "WIM is on: it may show the whisper only in its own window.",
    ["confere se os sussurros e a guilda estão aparecendo no chat"] = "checks whether whispers and guild chat are appearing",
})
