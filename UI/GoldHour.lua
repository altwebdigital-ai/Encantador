-- Encantador - janelinha de ouro por hora: pequena, arrastavel, atualiza a cada
-- segundo so enquanto esta na tela. Abre pelo cabecalho, por /enc ouro hora ou
-- em Opcoes. Le tudo de NS.Ledger.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS
NS.UI = NS.UI or {}

local type, tonumber = type, tonumber
local floor, max = math.floor, math.max

local GoldHour = {}
NS.UI.GoldHour = GoldHour

local WIDTH = 240
local frame, clock

local function Call(fn, ...)
    local f = NS.Ledger and NS.Ledger[fn]
    if type(f) ~= "function" then return nil end
    local ok, a, b = NS.Safe(f, ...)
    if ok then return a, b end
end

local function Duration(seconds)
    seconds = max(0, floor(tonumber(seconds) or 0))
    if seconds < 60 then return NS.T("%d s", seconds) end
    local m = floor(seconds / 60)
    if m < 60 then return NS.T("%d min", m) end
    return NS.T("%d h %02d min", floor(m / 60), m % 60)
end

local function Paint()
    if not frame then return end
    local Kit = NS.Kit
    local rate, info = Call("PerHour")
    if type(info) ~= "table" then info = {} end
    rate = tonumber(rate)
    if rate then
        frame.rate:SetText(NS.T("%s por hora", Kit.Money(rate)))
    elseif info.state == "calculando" then
        frame.rate:SetText("calculando...")
    else
        frame.rate:SetText("esperando o primeiro cliente")
    end
    frame.rate:SetFontSize(rate and 17 or 13)
    frame.session:SetText(NS.T("Sessão: %s", Kit.Money(tonumber(Call("Total", "sessao")) or 0)))
    local last, at = tonumber(info.last), tonumber(info.lastAt)
    frame.last:SetText(last and NS.T("Última gorjeta: %s, há %s", Kit.Money(last), Duration(NS.Now() - (at or NS.Now())))
        or "Nenhuma gorjeta ainda")
    frame.tips:SetText(NS.T("Gorjeta de %d em %d clientes", tonumber(info.paying) or 0, tonumber(info.served) or 0))
    frame.time:SetShown((tonumber(info.elapsed) or 0) > 0)
    frame.time:SetText(NS.T("Contando há %s", Duration(info.elapsed)))
    frame.stack:Layout()
end

local function Stop()
    if clock then clock:Cancel() end
    clock = nil
end

local function Build()
    local Kit = NS.Kit
    local f = Kit.Float("GoldHour", WIDTH, 150, { title = "Ouro por hora", close = true, point = { "TOPRIGHT", -30, -230 } })
    local stack = Kit.Stack(f.body, 4)
    f.stack = stack
    local function Line(size, color, before)
        local t = Kit.Text(f.body, size, color):Wrap(WIDTH - 24)
        return stack:Add(t, before)
    end
    f.rate = Line(17, "gold")
    f.session = Line(12, "text", 6)
    f.last = Line(12, "text")
    f.tips = Line(12, "dim")
    f.time = Line(12, "dim")
    f.reset = Kit.Button(f.body, "Zerar", nil, 22, function(self)
        Kit.Ask(self, "Zerar mesmo?", 3, function() Call("ResetSession") Paint() end)
    end)
    f.reset:SetTip("Zerar", "Começa uma sessão nova: ouro da sessão, ouro por hora e contagem de clientes. O histórico de pagamentos fica.")
    stack:Add(f.reset, 8)
    -- o quadro cresce com a letra; preso pelo alto, desce
    stack.onHeight = function(h) f:SetHeight(max(48, h + 33 + 11)) end
    f.close:SetTip("Fechar", "Volta pelo botão de ouro no cabeçalho.")
    function f:Close() GoldHour.Set(false) return true end
    f:OnShowRefresh(Paint)
    f:HookScript("OnShow", NS.Wrap(function()
        Stop()
        clock = NS.Ticker(1, Paint)
    end))
    f:HookScript("OnHide", NS.Wrap(Stop))
    frame = f
    stack:Layout()
end

local function Apply()
    local on = NS.DB().gph.on == true
    if on and not frame then
        if not NS.Safe(Build) then return end
    end
    if frame then frame:SetShown(on) end
end

function GoldHour.IsShown() return frame ~= nil and frame:IsShown() end

function GoldHour.Set(on)
    on = on and true or false
    if NS.DB().gph.on ~= on then
        NS.DB().gph.on = on
        NS.Emit("OPCAO", "gph", "on")
    end
    Apply()
    return on
end

function GoldHour.Toggle() return GoldHour.Set(not GoldHour.IsShown()) end

NS.OnLogin(Apply)
NS.Listen("OPCAO", function(_, section) if section == "gph" then Apply() end end)
NS.Listen("PAGAMENTO", function() if GoldHour.IsShown() then Paint() end end)

NS.Locale.Add({
    ["%d s"] = "%d s", ["%d min"] = "%d min", ["%d h %02d min"] = "%d h %02d min",
    ["%s por hora"] = "%s per hour", ["calculando..."] = "calculating...",
    ["esperando o primeiro cliente"] = "waiting for the first customer",
    ["Sessão: %s"] = "Session: %s",
    ["Última gorjeta: %s, há %s"] = "Last tip: %s, %s ago", ["Nenhuma gorjeta ainda"] = "No tip yet",
    ["Gorjeta de %d em %d clientes"] = "Tips from %d of %d customers",
    ["Contando há %s"] = "Counting for %s",
    ["Ouro por hora"] = "Gold per hour", ["Zerar"] = "Reset", ["Zerar mesmo?"] = "Really reset?",
    ["Começa uma sessão nova: ouro da sessão, ouro por hora e contagem de clientes. O histórico de pagamentos fica."] =
        "Starts a new session: session gold, gold per hour and customer count. The payment history stays.",
    ["Volta pelo botão de ouro no cabeçalho."] = "Comes back from the gold button in the header.",
})
