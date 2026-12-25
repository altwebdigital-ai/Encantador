-- Encantador - nomes de jogador e lista de ignorados.
-- Nome no Forever tem espaco ("Nome Sobrenome") e pode vir com o reino. Tudo que
-- e salvo usa People.Key; o nome como veio serve pra mostrar e sussurrar.
-- Contrato: docs/arq/40-atendimento.md, secao 1.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local People = {}
NS.People = People

local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall

local function Trim(s) return NS.Vocab.Trim(s) end

People.MAX_NAME = 48                                    -- limite das caixas de nome

NS.Defaults("people", { permanent = false, useGlobal = false, ignored = {}, temp = {} })

-------------------------------------------------------------------------------
-- Nomes
-------------------------------------------------------------------------------
local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

-- corta em n bytes sem partir uma letra acentuada
local function Cut(text, n)
    if #text <= n then return text end
    while n > 0 and (text:byte(n + 1) or 0) >= 128 and (text:byte(n + 1) or 0) < 192 do n = n - 1 end
    return text:sub(1, n)
end

-- "|cff..Ana  Maria|r-Forever" -> "Ana Maria"; nil se nao sobrar nada
local function Bare(name)
    name = Text(name)
    if not name then return nil end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\194\160", " ")
    name = Trim((name:gsub("[ \t\r\n]*%-.*$", ""):gsub("[ \t\r\n]+", " ")))
    if name == "" then return nil end
    return name
end

function People.Key(name)
    name = Bare(name)
    return name and NS.Vocab.Lower(name) or nil
end

function People.Display(name)
    name = Bare(name)
    if not name then return "?" end
    return (name:gsub("[^ ]+", NS.Vocab.Capital))
end

function People.First(name)
    return People.Display(name):match("^[^ ]+") or "?"
end

-- O chat traz o nome inteiro e o GUID; a unidade pode trazer so o primeiro nome.
-- Quem ja falou por perto e reconhecido pelo GUID, sem adivinhar.
local learned, learnedCount = {}, 0
function People.Learn(guid, name)
    guid, name = Text(guid), Text(name)
    if not guid or guid == "" or not name or not (Bare(name) or ""):find(" ", 1, true) then return end
    if not learned[guid] then
        if learnedCount >= 3000 then learned, learnedCount = {}, 0 end
        learnedCount = learnedCount + 1
    end
    learned[guid] = name
end

local function LearnedName(unit)
    if type(UnitGUID) ~= "function" then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    guid = ok and Text(guid) or nil
    return guid and learned[guid] or nil
end

local function ReadUnit(unit)
    if type(unit) ~= "string" then return nil end
    local name
    if type(GetUnitName) == "function" then
        local ok, v = pcall(GetUnitName, unit, true)
        name = ok and Text(v) or nil
    end
    if not name and type(UnitName) == "function" then
        local ok, first, realm = pcall(UnitName, unit)
        name = ok and Text(first) or nil
        realm = ok and Text(realm) or nil
        if name and realm and realm ~= "" then name = name .. "-" .. realm end
    end
    name = name and Trim((name:gsub("[ \t\r\n]*%-[ \t\r\n]*", "-", 1)))
    if not name or name == "" or name == UNKNOWNOBJECT or name == UNKNOWN then return nil end
    return name
end

-- Nome completo da unidade ("Ana Maria-Reino" quando e de outro reino).
function People.UnitFull(unit)
    local name = ReadUnit(unit)
    if name and not (Bare(name) or ""):find(" ", 1, true) then return LearnedName(unit) or name end
    return name
end

-- Iguais, ou um deles so tem o primeiro nome (UnitName nao traz o sobrenome).
function People.Same(a, b)
    a, b = People.Key(a), People.Key(b)
    if not a or not b then return false end
    if a == b then return true end
    local oneA, oneB = not a:find(" ", 1, true), not b:find(" ", 1, true)
    return (oneA and b:match("^[^ ]+") == a) or (oneB and a:match("^[^ ]+") == b) or false
end

-- A chave vai pros dados salvos: e sempre a que o jogo da, nunca a aprendida.
function People.Me()
    return People.Key(ReadUnit("player") or NS.Player())
end

-- Sou eu? Se um dos lados so tem o primeiro nome, ele basta.
function People.IsMe(name)
    local key = People.Key(name)
    if not key then return false end
    if key == People.Me() then return true end
    return People.Same(key, LearnedName("player") or People.Me())
end

-------------------------------------------------------------------------------
-- Ignorados: permanentes (people.ignored), ate o proximo login (people.temp) e a
-- lista do Global Ignore List, se o jogador ligar.
-------------------------------------------------------------------------------
local function DB() return NS.DB().people end

local global, globalAt                                  -- { installed, count, names }, conjunto em .set

local function ReadGlobal()
    local out = { installed = false, count = 0, names = {}, set = {} }
    pcall(function()
        local db = _G.GlobalIgnoreDB
        if type(db) ~= "table" then return end
        out.installed = true
        if type(db.ignoreList) ~= "table" then return end
        local kinds = type(db.typeList) == "table" and db.typeList or {}
        for i, name in pairs(db.ignoreList) do
            local kind = kinds[i]
            -- a lista tambem guarda NPC e reino inteiro
            if kind == nil or NS.IsSecret(kind) or type(kind) ~= "string" or kind:lower() == "player" then
                local key = People.Key(name)
                if key and not out.set[key] then
                    out.set[key] = true
                    out.names[#out.names + 1] = People.Display(name)
                end
            end
        end
    end)
    table.sort(out.names)
    out.count = #out.names
    return out
end

local function Global()
    if not global or NS.Clock() - globalAt >= 60 or NS.Clock() < globalAt then
        global, globalAt = ReadGlobal(), NS.Clock()
    end
    return global
end

function People.GlobalInfo()
    local g = Global()
    return { installed = g.installed, count = g.count, names = NS.Copy(g.names) }
end

function People.Ignored(name)
    local key = People.Key(name)
    if not key then return false end
    local db = DB()
    if db.ignored[key] then return true, "lista" end
    if db.temp[key] then return true, "temporario" end
    if db.useGlobal and Global().set[key] then return true, "global" end
    return false
end

-- Pedido sem trabalho comecado some junto; cliente ativo fica.
local function DropRequest(key)
    local Orders = NS.Orders
    if not (Orders and Orders.Get and Orders.Remove) then return end
    local ok, order = NS.Safe(Orders.Get, key)
    if not ok or type(order) ~= "table" or order.state == "ativo" then return end
    if (tonumber(order.paid) or 0) > 0 or (type(order.got) == "table" and next(order.got) ~= nil) then return end
    for _, item in pairs(type(order.items) == "table" and order.items or {}) do
        if type(item) == "table" and (tonumber(item.done) or 0) > 0 then return end
    end
    NS.Safe(Orders.Remove, key)
end

local function Changed() NS.Emit("OPCAO", "people", "ignored") end

-- permanent = nil: vale a opcao people.permanent. -> bool, motivo
function People.Ignore(name, permanent)
    local key = People.Key(name)
    if not key then return false, NS.T("nome inválido") end
    if People.Same(key, People.Me()) then return false, NS.T("você não pode ignorar a si mesmo") end
    key = Cut(key, People.MAX_NAME)
    local db = DB()
    if permanent == nil then permanent = db.permanent end
    local entry = { name = Cut(People.Display(name), People.MAX_NAME), t = NS.Now() }
    if permanent then
        db.ignored[key], db.temp[key] = entry, nil
    elseif not db.ignored[key] then
        db.temp[key] = entry
    end
    DropRequest(key)
    Changed()
    return true
end

function People.Unignore(name)
    local key, db = People.Key(name), DB()
    if not key or not (db.ignored[key] or db.temp[key]) then return false end
    db.ignored[key], db.temp[key] = nil, nil
    Changed()
    return true
end

-- { { key, name, t, source = "lista" | "temporario" }, ... } por nome
function People.IgnoredList()
    local db, rows = DB(), {}
    for _, from in ipairs({ { db.ignored, "lista" }, { db.temp, "temporario" } }) do
        for key, v in pairs(from[1]) do
            if type(key) == "string" then
                rows[#rows + 1] = { key = key, source = from[2], t = type(v) == "table" and tonumber(v.t) or 0,
                    name = type(v) == "table" and Text(v.name) or People.Display(key) }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.key ~= b.key then return a.key < b.key end
        return a.source < b.source
    end)
    return rows
end

-- A lista permanente como texto, pra caixa de edicao.
function People.IgnoredText()
    local names = {}
    for _, row in ipairs(People.IgnoredList()) do
        if row.source == "lista" then names[#names + 1] = row.name end
    end
    return table.concat(names, ", ")
end

-- Troca a lista permanente inteira pelo que esta na caixa (virgula, ; ou linha).
-- Vazia ou em branco esvazia; o que nao e texto nao mexe. -> quantos ficaram
function People.SetIgnoredText(text)
    text = Text(text)
    local db, new, n, me = DB(), {}, 0, People.Me()
    if not text then
        for _ in pairs(db.ignored) do n = n + 1 end
        return n
    end
    for piece in text:gmatch("[^,;\r\n]+") do
        local key = People.Key(Cut(Trim(piece), People.MAX_NAME))
        if key and not new[key] and not People.Same(key, me) then
            local old = db.ignored[key]
            new[key] = type(old) == "table" and old or { name = People.Display(key), t = NS.Now() }
            db.temp[key] = nil
            n = n + 1
        end
    end
    db.ignored = new
    Changed()
    return n
end

function People.ClearTemp()
    DB().temp = {}
    Changed()
end

-- login de verdade limpa a lista temporaria; /reload e troca de zona nao
NS.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
    if not NS.IsSecret(isInitialLogin) and isInitialLogin == true then DB().temp = {} end
end)

-------------------------------------------------------------------------------
-- Abre a caixa de chat pronta pra sussurrar. As funcoes do jogo vem primeiro:
-- digitar "/w Ana Maria oi" mandaria "Maria oi" pra Ana.
-------------------------------------------------------------------------------
function People.Whisper(name)
    name = Text(name)
    if not name or Trim(name) == "" then return false end
    name = Trim(name)
    local U = type(ChatFrameUtil) == "table" and ChatFrameUtil or {}
    for _, send in ipairs({ U.SendTell or false, ChatFrame_SendTell or false }) do
        if type(send) == "function" and pcall(send, name) then return true end
    end
    for _, open in ipairs({ U.OpenChat or false, ChatFrame_OpenChat or false }) do
        if type(open) == "function" and pcall(open, "/w " .. name .. " ") then return true end
    end
    return false
end

NS.Locale.Add({
    ["nome inválido"] = "invalid name",
    ["você não pode ignorar a si mesmo"] = "you cannot ignore yourself",
})
