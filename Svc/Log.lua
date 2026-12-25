-- Encantador - conversa com os clientes. Contrato em docs/arq/40-atendimento.md,
-- secao 14.
--
-- Linha (NS.Char().conversas.lines, da mais velha pra mais nova):
--   { t, k, key, name, text, mine, with }
--   k: "sussurro", "grupo", "raide", "dizer", "gritar" ou "canal"
--   key / name: com quem foi a conversa. mine = fui eu que falei.
--   with = { chave, ... }: fala minha no grupo, vale pra cada cliente presente
--   (nela key e nil).

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Log = {}
NS.Log = Log

local type, pairs, ipairs = type, pairs, ipairs
local floor, max, min, sort = math.floor, math.max, math.min, table.sort

local PER_PLAYER = 80
local MAX_BYTES = 1000

NS.Defaults("log", { on = true, max = 600, keep = false, clearOnClose = true })
NS.Defaults("conversas", { lines = {} }, true)

local KIND = {
    sussurro = "sussurro", whisper = "sussurro", whisper_inform = "sussurro",
    grupo = "grupo", party = "grupo", party_leader = "grupo", instance_chat = "grupo", instance_chat_leader = "grupo",
    raide = "raide", raid = "raide", raid_leader = "raide",
    dizer = "dizer", say = "dizer", gritar = "gritar", yell = "gritar",
    canal = "canal", channel = "canal", chat = "canal", relay = "canal",
}
local PUBLIC = { dizer = true, gritar = true, canal = true }

local function Str(v)
    if type(v) ~= "string" or NS.IsSecret(v) or v == "" then return nil end
    return v
end

local function Call(module, fn, ...)
    local m = NS[module]
    if type(m) ~= "table" or type(m[fn]) ~= "function" then return nil end
    local ok, a, b = NS.Safe(m[fn], ...)
    if ok then return a, b end
    return nil
end

local function Key(name)
    name = Str(name)
    if not name then return nil end
    if NS.People and NS.People.Key then return Str(Call("People", "Key", name)) end
    return Str(strtrim((name:lower():gsub("%-.*$", ""):gsub("%s+", " "))))
end

local function Me() return Str(Call("People", "Me")) or Key(NS.Player()) end

local function Lines() return NS.Char().conversas.lines end

local function Has(list, key)
    for _, k in ipairs(list or {}) do if k == key then return true end end
    return false
end

local function Belongs(line, key) return line.key == key or Has(line.with, key) end

-- Tira a linha da conversa deste jogador. true = a linha nao serve mais a ninguem.
local function Detach(line, key)
    if line.with then
        for i = #line.with, 1, -1 do if line.with[i] == key then table.remove(line.with, i) end end
        return #line.with == 0
    end
    return line.key == key
end

local function CapPlayer(lines, key)
    local n = 0
    for i = #lines, 1, -1 do
        if Belongs(lines[i], key) then
            n = n + 1
            if n > PER_PLAYER and Detach(lines[i], key) then table.remove(lines, i) end
        end
    end
end

local function CapAll(lines)
    local cap = NS.DB().log.max
    if cap ~= cap then cap = 600 end
    cap = max(100, min(2000, floor(cap)))
    while #lines > cap do table.remove(lines, 1) end
end

local function Put(line)
    local lines = Lines()
    lines[#lines + 1] = line
    if line.key then CapPlayer(lines, line.key) end
    for _, key in ipairs(line.with or {}) do CapPlayer(lines, key) end
    CapAll(lines)
    NS.Emit("REGISTRO", line.key)
    return true
end

local function Present()
    local out = {}
    for _, o in ipairs(Call("Orders", "List") or {}) do
        if o.joined or Call("Group", "Has", o.name) == true then out[#out + 1] = o.key end
    end
    sort(out)
    return out
end

-- kind: um dos meus ("sussurro", "grupo"...) ou o nome do evento sem CHAT_MSG_
-- ("WHISPER", "PARTY_LEADER"...). toName: pra quem foi o meu sussurro.
-- -> true se guardou.
function Log.Add(kind, author, text, toName)
    if not NS.DB().log.on then return false end
    author, text = Str(author), Str(text)
    kind = Str(kind) and kind:lower()
    local k = kind and KIND[kind]
    if not author or not text or not k then return false end
    if #text > MAX_BYTES then return false end      -- cortar no meio estragaria um link

    local key, me = Key(author), Me()
    if not key then return false end
    local line = { t = NS.Now(), k = k, text = text }
    if k == "sussurro" then
        local target = Str(toName)
        if kind == "whisper_inform" then target = target or author end
        if target then
            line.mine, line.name, line.key = true, target, Key(target)
            if not line.key then return false end
        else
            line.name, line.key = author, key
        end
        return Put(line)
    end
    if key == me or key == Key(NS.Player()) then        -- as vezes so vem o primeiro nome
        if PUBLIC[k] then return false end
        local with = Present()
        line.mine, line.name = true, author
        if #with > 0 then line.with = with end
        return Put(line)
    end
    line.name, line.key = author, key
    -- fala publica: so de quem tem pedido. O Chat chama depois de decidir, entao a
    -- fala que acabou de virar pedido entra.
    if PUBLIC[k] and not Call("Orders", "Get", key) then return false end
    return Put(line)
end

-- key nil = "Todos". Mais nova primeiro. As linhas sao as do banco: so leitura.
function Log.List(key, limit)
    if key ~= nil then key = Key(key) or key end
    limit = type(limit) == "number" and limit or 2000
    local out, lines = {}, Lines()
    for i = #lines, 1, -1 do
        if #out >= limit then break end
        if key == nil or Belongs(lines[i], key) then out[#out + 1] = lines[i] end
    end
    return out
end

-- key nil = tudo.
function Log.Clear(key)
    if key == nil then
        NS.Char().conversas.lines = {}
    else
        key = Key(key) or key
        local lines = Lines()
        for i = #lines, 1, -1 do
            if Belongs(lines[i], key) and Detach(lines[i], key) then table.remove(lines, i) end
        end
    end
    NS.Emit("REGISTRO", key)
end

-- Fica so a conversa de quem tem pedido aberto. Devolve quantas linhas sairam.
function Log.CleanIdle()
    local open = {}
    for _, o in ipairs(Call("Orders", "List") or {}) do
        open[o.key] = true
        if Key(o.name) then open[Key(o.name)] = true end
    end
    local lines, gone = Lines(), 0
    for i = #lines, 1, -1 do
        local line, keep = lines[i], false
        if line.with then
            for j = #line.with, 1, -1 do if not open[line.with[j]] then table.remove(line.with, j) end end
            keep = #line.with > 0
        elseif line.key then
            keep = open[line.key] == true
        end
        if not keep then
            table.remove(lines, i)
            gone = gone + 1
        end
    end
    if gone > 0 then NS.Emit("REGISTRO", nil) end
    return gone
end

-------------------------------------------------------------------------------
-- Ligacao
-------------------------------------------------------------------------------
NS.OnLoad(function()
    local now, saved, keys, good = NS.Now(), NS.Char().conversas, {}, {}
    for i, line in pairs(saved.lines) do
        if type(i) == "number" and type(line) == "table" then keys[#keys + 1] = i end
    end
    sort(keys)
    for _, i in ipairs(keys) do
        local line = saved.lines[i]
        local with
        if type(line.with) == "table" then
            with = {}
            for _, k in ipairs(line.with) do if Str(k) then with[#with + 1] = k end end
            if #with == 0 then with = nil end
        end
        local t = line.t
        if type(t) ~= "number" or t ~= t or t < 0 or t > now then t = now end
        local key, mine = Str(line.key), line.mine == true
        if Str(line.text) and (key or mine) then
            good[#good + 1] = { t = t, k = Str(line.k) and KIND[line.k] or "canal", key = key,
                name = Str(line.name) or key or "?", text = line.text, mine = mine or nil, with = not key and with or nil }
        end
    end
    CapAll(good)
    saved.lines = good
end)

NS.On("PLAYER_ENTERING_WORLD", function(_, isLogin)
    if NS.Plain(isLogin) == true and not NS.DB().log.keep then Log.Clear(nil) end
end)

NS.Slash("conversas", function(arg)
    if strtrim(tostring(arg or "")):lower() == "limpar" then
        NS.Print("%d linhas de quem não tem pedido aberto apagadas", Log.CleanIdle())
        return
    end
    local main = NS.UI and NS.UI.Main
    if type(main) == "table" and main.Open then
        NS.Safe(main.Open, "historico", "conversas")
        return
    end
    local rows = Log.List(nil, 15)
    if #rows == 0 then NS.Print("Nenhuma conversa guardada") end
    for i = #rows, 1, -1 do
        local r = rows[i]
        NS.Write("  " .. (r.mine and r.key and "-> " or "") .. r.name .. ": " .. r.text)
    end
end, "conversas com clientes (limpar)")

NS.Locale.Add({
    ["%d linhas de quem não tem pedido aberto apagadas"] = "%d lines from players without an open order erased",
    ["Nenhuma conversa guardada"] = "No conversations saved",
    ["conversas com clientes (limpar)"] = "conversations with customers (limpar)",
})
