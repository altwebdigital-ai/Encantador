-- Encantador - juntar e separar essencias (3 menores = 1 maior) com botao seguro.
-- Contrato em docs/arq/50-encantar.md, secao 2.
--
-- Os botoes sao seguros: atributo so muda fora de combate, e a janela que os
-- contem nao pode aparecer nem sumir em combate. Por isso, na troca, eles vivem
-- num suporte proprio (Convert.Holder), solto da barra e posto por coordenada.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Convert = {}
NS.Convert = Convert

local type, pairs, ipairs, tonumber, pcall = type, pairs, ipairs, tonumber, pcall
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local BUTTONS = 13          -- 1 a 10: tela Converter; 11 a 13: ao lado da troca. Nunca o mesmo nos dois lugares
local WATCH = 1.5           -- quanto esperar as bolsas mostrarem a conversao

NS.Defaults("convert", { on = true })

local buttons = {}          -- [i] = quadro
local wanted = {}           -- [i] = itemID pedido (vale quando o combate acabar)
local watch                 -- { id, to, take, give, before = { [id] = n }, at }
local holder
local place                 -- { quadro, dx, dy } da ultima vez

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
    local ok, a = NS.Safe(m[fn], ...)
    if ok then return a end
end

local function Count(id)
    return tonumber(Do("Bags", "Count", id)) or 0
end

local function Casting()
    for _, fn in ipairs({ UnitCastingInfo or false, UnitChannelInfo or false }) do
        if fn then
            local ok, name = pcall(fn, "player")
            if ok and (NS.IsSecret(name) or name ~= nil) then return true end
        end
    end
    return false
end

-- Cabe o resultado? Espaco livre, pilha com folga, ou a propria pilha que acaba.
local function HasRoom(rule, id)
    if (Do("Bags", "Free") or 0) > 0 then return true end
    local info = NS.ItemInfo(rule.to)
    local stack, room = info and info.stack or 1, false
    Do("Bags", "Each", function(e)
        if e.id == rule.to and e.count + rule.give <= stack then room = true end
        if e.id == id and e.count == rule.take then room = true end
    end)
    return room
end

-- nil = pode converter agora; senao, o motivo
local function Problem(id, rule)
    if Count(id) < rule.take then return NS.T("precisa de %d", rule.take) end
    if not HasRoom(rule, id) then return NS.T("bolsa cheia") end
    if Casting() then return NS.T("espere o feitiço atual terminar") end
    return nil
end

local function Partner()
    local s = Do("Trade", "State")
    if type(s) == "table" and s.open and type(s.key) == "string" then return s.key end
    return nil
end

local function Held(order, id)
    local function N(map) return type(map) == "table" and tonumber(NS.Plain(map[id])) or 0 end
    return max(0, N(order.got) - N(order.used) - N(order.out))
end

-------------------------------------------------------------------------------
-- Lista
-------------------------------------------------------------------------------
local function Label(rule, n, lesser)
    return NS.T(lesser and (n == 1 and "%d menor" or "%d menores") or (n == 1 and "%d maior" or "%d maiores"), n)
end

-- "3 menores = 2g 10s · 1 maior = 2g 40s"; better = "de" ou "para"
local function Value(e, rule)
    local a, b = tonumber((Do("Prices", "Get", e.id))), tonumber((Do("Prices", "Get", e.to)))
    local lesser = rule.take > rule.give
    e.valueFrom, e.valueTo = a and a * e.take or nil, b and b * e.give or nil
    local function Side(n, small, value)
        return Label(rule, n, small) .. " = " .. (value and NS.Money(value) or NS.T("sem preço"))
    end
    e.hint = Side(e.take, lesser, e.valueFrom) .. " · " .. Side(e.give, not lesser, e.valueTo)
    if a and b and e.valueFrom ~= e.valueTo then e.better = e.valueTo > e.valueFrom and "para" or "de" end
end

local function Row(id, rule)
    local have = Count(id)
    local e = { id = id, to = rule.to, take = rule.take, give = rule.give, have = have,
        times = floor(have / rule.take), want = 0, reason = Problem(id, rule) }
    Value(e, rule)
    return e
end

local function ForOrder()
    local out, key = {}, Partner()
    local order
    if key then
        -- na barra da troca, so fora de instancia
        if Ask(IsInInstance) == true then return out end
        order = Do("Orders", "Get", key)
    else
        order = Do("Orders", "Selected")
        key = type(order) == "table" and order.key or nil
    end
    local mats = key and Do("Orders", "Mats", key)
    if type(order) ~= "table" or type(mats) ~= "table" or type(mats.list) ~= "table" then return out end
    local need, missing = {}, {}
    for _, m in ipairs(mats.list) do need[m.id], missing[m.id] = m.need, m.missing end
    -- numa troca aberta, o que ele ja pos na janela tambem conta
    if Partner() and NS.Trade.Missing then
        missing = {}
        for _, m in ipairs(Do("Trade", "Missing", key) or {}) do missing[m.id] = m.missing end
    end
    for _, m in ipairs(mats.list) do
        local lack = missing[m.id] or 0
        local back = lack > 0 and Do("Mats", "Convert", m.id)
        local rule = back and Do("Mats", "Convert", back.to)
        if rule then
            -- so a sobra: o que o pedido ainda usa do outro tamanho fica quieto
            local spare = max(0, Held(order, back.to) - (need[back.to] or 0))
            local times = floor(min(spare, Count(back.to)) / rule.take)
            if times >= 1 then
                local e = Row(back.to, rule)
                e.times, e.want = times, ceil(lack / rule.give)
                out[#out + 1] = e
            end
        end
    end
    return out
end

function Convert.List(scope)
    if scope == "troca" then return ForOrder() end
    local out = {}
    for _, id in ipairs(Do("Mats", "All") or {}) do
        local rule = Do("Mats", "Convert", id)
        if rule and Count(id) > 0 then out[#out + 1] = Row(id, rule) end
    end
    return out
end

-------------------------------------------------------------------------------
-- Depois do clique
-------------------------------------------------------------------------------
-- O pedido do cliente acompanha a conversao: sai de um tamanho, entra no outro.
local function MoveHeld(w, times)
    local key = Partner()
    local order = key and Do("Orders", "Get", key)
    if type(order) ~= "table" then return end
    local n = min(times, floor(Held(order, w.id) / w.take))
    if n < 1 then return end            -- era material meu: o pedido nao muda
    Do("Orders", "Note", key, {
        t = NS.Now(), k = "material", items = { [w.id] = -n * w.take, [w.to] = n * w.give },
    })
end

local function Check(w)
    if watch ~= w then return end
    local fell, rose = w.before[w.id] - Count(w.id), Count(w.to) - w.before[w.to]
    if fell < w.take or fell % w.take ~= 0 or rose <= 0 then return end
    watch = nil
    local times = floor(fell / w.take)
    MoveHeld(w, times)
    NS.Emit("CONVERTEU", w.id, times)
end

NS.Listen("BOLSAS", function() if watch then Check(watch) end end)

local function Watch(id, rule)
    -- apertar e soltar chegam os dois aqui: vale a contagem de antes do primeiro
    if watch and watch.id == id and NS.Clock() - watch.at < 0.3 then return end
    if watch then Check(watch) end
    local w = { id = id, to = rule.to, take = rule.take, give = rule.give, at = NS.Clock(),
        before = { [id] = Count(id), [rule.to] = Count(rule.to) } }
    watch = w
    NS.After(WATCH, function()
        Check(w)
        if watch == w then watch = nil end      -- nada mudou: nada e contado
    end)
end

-------------------------------------------------------------------------------
-- Botoes
-------------------------------------------------------------------------------
-- Escreve os atributos de acordo com o que foi pedido. So fora de combate.
local function Arm(i)
    local b = buttons[i]
    if not b or NS.InCombat() then return false end
    local id = wanted[i]
    b.itemID = id
    b:SetAttribute("type", id and "item" or nil)
    b:SetAttribute("item", id and ("item:" .. id) or nil)
    if id then b:Show() else b:Hide() end
    return true
end

local function PreClick(self)
    if NS.InCombat() then return end                -- nada muda em combate
    local id = self.itemID
    local rule = id and Do("Mats", "Convert", id)
    local why = rule and Problem(id, rule) or nil
    if not rule or why then
        self:SetAttribute("type", nil)              -- este clique nao faz nada
        -- soltar logo depois de um aperto que ja converteu nao e um clique novo
        if why and NS.Clock() - (self.usedAt or -WATCH) >= WATCH then NS.Print("%s", why) end
        return
    end
    self.usedAt = NS.Clock()
    self:SetAttribute("type", "item")
    Watch(id, rule)
end

-- volta a armar pro proximo clique
local function PostClick(self)
    if not NS.InCombat() then self:SetAttribute("type", self.itemID and "item" or nil) end
end

function Convert.Button(i, parent)
    i = tonumber(i)
    if not i or i < 1 or i > BUTTONS or i ~= floor(i) then return nil end
    local b = buttons[i]
    if NS.InCombat() then return b end
    parent = parent or Convert.Holder()
    if not b then
        b = CreateFrame("Button", "EncantadorConvert" .. i, parent, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyDown", "AnyUp")
        b:SetSize(150, 22)
        b:SetScript("PreClick", NS.Wrap(PreClick))
        b:SetScript("PostClick", NS.Wrap(PostClick))
        buttons[i] = b
        Arm(i)
    elseif b:GetParent() ~= parent then
        b:SetParent(parent)
        b:ClearAllPoints()
    end
    return b
end

-- true = ja vale; false = em combate, vale quando ele acabar.
function Convert.Assign(i, itemID)
    i = tonumber(i)
    if not i or i < 1 or i > BUTTONS then return false end
    itemID = not NS.IsSecret(itemID) and tonumber(itemID) or nil
    if itemID and not Do("Mats", "Convert", itemID) then itemID = nil end
    wanted[i] = itemID
    if NS.InCombat() then
        NS.AfterCombat(function() Arm(i) end)
        return false
    end
    return Arm(i)
end

-------------------------------------------------------------------------------
-- Suporte solto, pra ficar ao lado da janela de troca
-------------------------------------------------------------------------------
function Convert.Holder()
    if not holder and not NS.InCombat() then
        holder = CreateFrame("Frame", "EncantadorConvertHolder", UIParent)
        holder:SetSize(160, 60)
        holder:Hide()
    end
    return holder
end

-- Poe o suporte logo abaixo de "frame" e mostra. nil = esconde. Nunca em combate
-- (em combate so anota o lugar, e vale quando ele acabar).
function Convert.Place(frame, dx, dy)
    place = frame and { frame, dx, dy } or nil
    if NS.InCombat() then return false end
    local h = Convert.Holder()
    local x = frame and tonumber((Ask(frame.GetLeft, frame)))
    local y = frame and tonumber((Ask(frame.GetBottom, frame)))
    if not x or not y or not NS.DB().convert.on or Ask(IsInInstance) == true then
        h:Hide()
        return false
    end
    local scale = (Ask(frame.GetEffectiveScale, frame) or 1) / (Ask(UIParent.GetEffectiveScale, UIParent) or 1)
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x * scale + (dx or 0), y * scale + (dy or 0))
    h:Show()
    return true
end

-- Este aviso chega um instante antes de o combate travar os quadros.
NS.On("PLAYER_REGEN_DISABLED", function()
    if holder and not NS.InCombat() then holder:Hide() end
end)
NS.On("PLAYER_REGEN_ENABLED", function()
    if place and Partner() then Convert.Place(place[1], place[2], place[3]) end
end)
NS.Listen("TROCA", function(_, state)
    if holder and type(state) == "table" and not state.open and not state.fake then
        place = nil
        NS.AfterCombat(function() if not Partner() then holder:Hide() end end)
    end
end)

NS.Locale.Add({
    ["precisa de %d"] = "needs %d",
    ["bolsa cheia"] = "bags are full",
    ["espere o feitiço atual terminar"] = "wait for the current spell to finish",
    ["%d menor"] = "%d lesser",
    ["%d menores"] = "%d lesser",
    ["%d maior"] = "%d greater",
    ["%d maiores"] = "%d greater",
    ["sem preço"] = "no price",
})
