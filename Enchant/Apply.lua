-- Encantador - aplicar encantamento: em item meu, na peca do cliente (quadro 7
-- da troca) ou varias vezes seguidas. Um clique = um lancamento.
-- Contrato em docs/arq/50-encantar.md, secao 1.
--
-- Regras que nao se quebram aqui:
--   * so Apply.Press e Apply.OnTrade lancam, e os dois rodam dentro do clique;
--   * antes de lancar, o espaco da bolsa/corpo ou o quadro 7 e lido DE NOVO e
--     tem de ser a mesma peca que estava na tela;
--   * a pergunta "substituir o encantamento?" so e respondida por nos quando o
--     jogador ja disse sim no nosso botao, pra aquela peca e aquele lancamento;
--   * lancamento que falha ou nao comeca e esquecido: nada e contado, e nem
--     receita nem cliente entram em lista nenhuma.

local ADDON, NS = ...
NS = NS or _G.EncantadorNS or {}
_G.EncantadorNS = NS

local Apply = {}
NS.Apply = Apply

local type, pairs, ipairs, tonumber, tostring, pcall = type, pairs, ipairs, tonumber, tostring, pcall
local floor, min, max = math.floor, math.min, math.max

local LINE = 333
local VELLUM = 38682
local ARM_MIN, ARM_MAX = 0.5, 5     -- segundo clique da substituicao
local START_WAIT = 2                -- sem comeco ate aqui: o jogo nao lancou
local ASK_MAX = 30                  -- pergunta do jogo aberta: espera o jogador
local AUTO_MAX = 8                  -- so responde pergunta de lancamento recente
local SETTLE = 1                    -- espera as bolsas mostrarem o resultado
local NOTICE = 6                    -- quanto tempo um aviso fica no texto
local FRESH = 0.5                   -- peca do quadro 7 que acabou de mudar

NS.Defaults("apply", {
    source = "ambos", q1 = false, q2 = true, q3 = true, q4 = true, onlyMats = false,
    d1 = true, d2 = true, d3 = true, d4 = true, confirmReplace = true, confirmTrade = true,
    autoConfirm = true, askBlocked = "", warnGrey = true, openWith = false, closeGame = true, profBar = true,
})
-- ultima dificuldade lida por receita (o jogo so conta com a janela carregada)
NS.Defaults("apply", { diff = {}, made = {} }, true)   -- made: [receita] = id do encanto na peca

local selID, selTarget              -- escolha da pagina
local left = 1                      -- quantos lancamentos ainda faltam
local plan = {}                     -- { { id, target, done, gone } }
local pending                       -- lancamento em andamento (um so)
local armed                         -- esperando o segundo clique
local notice                        -- { text, at }
local lastError                     -- { text, at } de UI_ERROR_MESSAGE
local recent = {}                   -- castGUIDs nossos: { guid, kind }
local names = {}                    -- [id do encantamento na peca] = nome
local button, face
local needOpen = false              -- CraftEnchant recusou: abrir a janela no proximo clique
local openedByUs = false
local series                        -- ultimo item meu encantado: { id, target, enchant }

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
    local ok, a, b = NS.Safe(m[fn], ...)
    if ok then return a, b end
end

local function Num(v)
    if NS.IsSecret(v) then return nil end
    return tonumber(v)
end

local function Text(v)
    if NS.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function DB()
    return NS.DB().apply
end

local function Craft()
    return C_TradeSkillUI and C_TradeSkillUI.CraftEnchant
end

local function Paint()
    if button and button.Repaint then button:Repaint() end
end

-- a pagina e a barra da troca se redesenham com estes sinais
local function Changed(kind)
    Paint()
    NS.Emit("APLICAR")
    if kind == "troca" then NS.Emit("TROCA", Do("Trade", "State")) end
end

local function Tell(text)
    notice = text and { text = text, at = NS.Clock() } or nil
end

local function RecipeName(id)
    return Text((Do("Prof", "Label", id))) or ("#" .. tostring(id))
end

local function MatsList(list)
    local parts = {}
    for i, m in ipairs(list) do
        parts[i] = (m.missing or m.count or 0) .. "x " .. (Text((Do("Mats", "Name", m.id))) or ("#" .. m.id))
    end
    return table.concat(parts, ", ")
end

-- Pode usar as maos agora? nil = sim; senao, o motivo.
local function Busy()
    local fn = UnitCastingInfo
    if type(fn) == "function" then
        local ok, name = pcall(fn, "player")
        if ok and (NS.IsSecret(name) or name ~= nil) then return NS.T("espere o feitiço atual terminar") end
    end
    fn = UnitChannelInfo
    if type(fn) == "function" then
        local ok, name = pcall(fn, "player")
        if ok and (NS.IsSecret(name) or name ~= nil) then return NS.T("espere o feitiço atual terminar") end
    end
    if (Num(Ask(GetUnitSpeed, "player")) or 0) > 0 then return NS.T("pare de andar para encantar") end
    if Ask(SpellIsTargeting) == true or Ask(CursorHasItem) == true or Ask(CursorHasSpell) == true then
        return NS.T("solte o que está no cursor (Esc)")
    end
    return nil
end

local function Gamepad()
    return Ask(GetCVarBool, "GamePadEnable") == true
end

-------------------------------------------------------------------------------
-- Encantamento que a peca ja tem
-------------------------------------------------------------------------------
local function EnchantID(link)
    link = Text(link)
    local id = link and tonumber(link:match("item:%d+:(%d+)"))
    return id and id > 0 and id or nil
end

-- context = alvo { where = "bolsa"|"corpo"|"troca", bag, slot, equip }
local function TooltipEnchant(link, context)
    local tip = C_TooltipInfo
    local kind = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent
    if type(tip) ~= "table" or not kind then return nil end
    local data
    if context and context.where == "bolsa" then data = Ask(tip.GetBagItem, context.bag, context.slot)
    elseif context and context.where == "corpo" then data = Ask(tip.GetInventoryItem, "player", context.equip)
    elseif context and context.where == "troca" then data = Ask(tip.GetTradeTargetItem, 7) end
    if type(data) ~= "table" and link then data = Ask(tip.GetHyperlink, link) end
    if type(data) ~= "table" or NS.IsSecret(data.lines) or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
        if type(line) == "table" and not NS.IsSecret(line.type) and line.type == kind then
            local text = Text(line.leftText)
            local before = (Text(ENCHANTED_TOOLTIP_LINE) or "Enchanted: %s"):match("^(.-)%%s")
            if text and before and before ~= "" and text:sub(1, #before) == before then text = text:sub(#before + 1) end
            return Text(text)
        end
    end
    return nil
end

function Apply.CurrentEnchant(link, context)
    link = Text(link)
    context = type(context) == "table" and context or nil
    local id = EnchantID(link)
    local text = (link or context) and TooltipEnchant(link, context) or nil
    if id and text then names[id] = text end
    return text or (id and (names[id] or NS.T("encantamento atual"))) or nil
end

-------------------------------------------------------------------------------
-- Pecas do jogador
-------------------------------------------------------------------------------
local function Location(t)
    local new = ItemLocation
    if type(new) ~= "table" then return nil end
    if t.where == "bolsa" then return Ask(new.CreateFromBagAndSlot, new, t.bag, t.slot) end
    return Ask(new.CreateFromEquipmentSlot, new, t.equip)
end

-- le AGORA a peca vestida; nil = nada ali
local function ReadEquip(slot)
    local link = Text(Ask(GetInventoryItemLink, "player", slot))
    if not link then return nil end
    local t = { where = "corpo", equip = slot, link = link, id = NS.ItemIDFrom(link) }
    local loc = Location(t)
    t.guid = loc and Text(Ask(C_Item and C_Item.GetItemGUID, loc)) or nil
    t.locked = Ask(IsInventoryItemLocked, slot) == true
    return t
end

local function FromBag(e)
    if not e or not e.link then return nil end
    return { where = "bolsa", bag = e.bag, slot = e.slot, link = e.link, id = e.id, guid = e.guid,
        quality = e.quality, locked = e.locked, vellum = e.id == VELLUM or nil }
end

local function FindVellum()
    local found
    Do("Bags", "Each", function(e)
        if e.id == VELLUM and not found then found = e end
    end)
    return found and FromBag(Do("Bags", "Slot", found.bag, found.slot)) or nil
end

local function AtPlace(t)
    if t.where == "bolsa" then return FromBag(Do("Bags", "Slot", t.bag, t.slot)) end
    return ReadEquip(t.equip)
end

local function SamePiece(target, now)
    if not now then return false end
    if target.guid then return now.guid == target.guid end
    return target.link ~= nil and now.link == target.link
end

-- Onde esta agora a peca escolhida (lida do jogo, nao do indice). nil = sumiu.
local function Locate(target)
    local now = AtPlace(target)
    if target.vellum then return now and now.vellum and now or FindVellum() end
    if SamePiece(target, now) then return now end
    now = FromBag(Do("Bags", "Find", target.guid, target.link))
    if now then return now end
    if target.guid then
        for slot = 1, 18 do
            now = ReadEquip(slot)
            if SamePiece(target, now) then return now end
        end
    end
    return nil
end

local function Describe(t)
    local info = NS.ItemInfo(t.link)
    if info then
        t.name, t.quality, t.ilvl = info.name, info.quality, info.ilvl
    else
        t.name = t.link:match("%[(.-)%]") or NS.T("carregando")
        t.ilvl = 0
        if C_Item and C_Item.RequestLoadItemDataByID and t.id then pcall(C_Item.RequestLoadItemDataByID, t.id) end
    end
    return info
end

-- arma ou armadura, sem depender dos dados completos
local function IsGear(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(get) ~= "function" then return false end
    local ok, _, _, _, _, _, class = pcall(get, link)
    class = ok and Num(class)
    return class == 2 or class == 4
end

local function QualityOn(quality)
    local db = DB()
    quality = quality or 0
    if quality < 1 then return false end
    return db["q" .. min(4, quality)] == true
end

function Apply.Targets(spellID, source)
    local out = {}
    spellID = Num(spellID)
    if not spellID then return out end
    if source ~= "bolsas" and source ~= "vestidos" and source ~= "ambos" then source = DB().source end
    local function Add(t)
        if not t or not t.link then return end
        if not t.vellum then
            if not IsGear(t.link) or not Do("Prof", "Fits", spellID, t.link) then return end
        end
        local info = Describe(t)
        if info and not t.vellum and not QualityOn(t.quality) then return end
        t.current = EnchantID(t.link) and Apply.CurrentEnchant(t.link, t) or nil
        t.ok = info ~= nil and not t.locked
        if not info then t.reason = NS.T("carregando")
        elseif t.locked then t.reason = NS.T("o item está travado") end
        out[#out + 1] = t
    end
    if source ~= "bolsas" then
        for slot = 1, 18 do if slot ~= 4 then Add(ReadEquip(slot)) end end
    end
    if source ~= "vestidos" then
        local vellum = false
        Do("Bags", "Each", function(e)
            if e.bag > (tonumber(NUM_BAG_SLOTS) or 4) and e.id ~= VELLUM then return end    -- reagentes
            if e.id == VELLUM then
                if vellum or Ask(C_Item and C_Item.DoesItemExistByID, VELLUM) == false then return end
                vellum = true
            end
            Add(FromBag(e))
        end)
    end
    return out
end

-------------------------------------------------------------------------------
-- Receitas da pagina
-------------------------------------------------------------------------------
-- 1 laranja, 2 amarela, 3 verde, 4 cinza; sobe pericia?; leitura velha?
local function Difficulty(id)
    local saved = NS.Char().apply.diff
    local info = Do("Prof", "IsOpen") and Ask(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, id)
    if type(info) == "table" then
        local rel = Num(info.relativeDifficulty)
        local up = not NS.IsSecret(info.canSkillUp) and info.canSkillUp
        if rel and rel >= 0 and rel <= 3 then
            saved[id] = floor(rel) + 1
            if type(up) ~= "boolean" then up = nil end
            return saved[id], up, false
        end
    end
    local old = Num(saved[id])
    if not old or old < 1 or old > 4 then return nil, nil, true end
    if old == 4 then return old, false, true end
    return old, nil, true
end

function Apply.Recipes(filter)
    filter = type(filter) == "table" and filter or {}
    local list = Do("Prof", "All", { learned = true, slot = filter.slot, text = filter.text, fav = filter.fav })
    local out = {}
    for _, r in ipairs(type(list) == "table" and list or {}) do
        local row = {}
        for k, v in pairs(r) do row[k] = v end
        row.craftable = Num((Do("Prof", "Craftable", r.id))) or 0
        row.diff, row.skillUp, row.diffOld = Difficulty(r.id)
        row.cost = Do("Prices", "Cost", r.reagents)
        local chip = type(filter.diff) ~= "table" or row.diff == nil or filter.diff[row.diff] ~= false
        if chip and (not filter.onlyMats or row.craftable >= 1) then out[#out + 1] = row end
    end
    return out
end

-------------------------------------------------------------------------------
-- Escolha, quantidade e plano
-------------------------------------------------------------------------------
local function CopyTarget(t)
    if type(t) ~= "table" or not Text(t.link) then return nil end
    if t.where ~= "bolsa" and t.where ~= "corpo" then return nil end
    return NS.Copy(t)
end

function Apply.SelectRecipe(id)
    id = Num(id)
    if id and not Do("Prof", "Learned", id) then return false end
    if id == selID then return id ~= nil end
    selID, armed, notice = id, nil, nil
    if selTarget and id and not selTarget.vellum and not Do("Prof", "Fits", id, selTarget.link) then selTarget = nil end
    Changed()
    return id ~= nil
end

function Apply.SelectTarget(target)
    local copy = CopyTarget(target)
    if copy and copy.ok == false then return false end
    selTarget, armed, notice = copy, nil, nil
    Changed()
    return copy ~= nil
end

function Apply.Selection()
    return selID, selTarget
end

function Apply.SetRepeat(n)
    left = max(1, min(99, floor(Num(n) or 1)))
    Changed()
    return left
end

function Apply.Busy()
    return pending ~= nil
end

function Apply.Left()
    return left
end

function Apply.Plan()
    return plan
end

function Apply.PlanAdd(id, target)
    id = Num(id)
    local copy = CopyTarget(target)
    if not id or not copy or copy.ok == false or not Do("Prof", "Learned", id) then return false end
    if not copy.vellum and not Do("Prof", "Fits", id, copy.link) then return false end
    plan[#plan + 1] = { id = id, target = copy, done = false }
    Changed()
    return true
end

function Apply.PlanClear()
    plan, armed = {}, nil
    Changed()
end

-- o proximo passo do plano; sem plano, a escolha da pagina
local function Next()
    for _, step in ipairs(plan) do
        if not step.done and not step.gone then return step.id, step.target, step end
    end
    return selID, selTarget, nil
end

-------------------------------------------------------------------------------
-- Estado e botao
-------------------------------------------------------------------------------
local function ArmedFor(kind, id, piece)
    if not armed or armed.kind ~= kind or armed.id ~= id or armed.piece ~= piece then return nil end
    local age = NS.Clock() - armed.at
    if age > ARM_MAX then return nil end
    return age
end

-- Pede o segundo clique. true = pode lancar agora.
local function Confirmed(kind, id, piece, current)
    local age = ArmedFor(kind, id, piece)
    if age and age >= ARM_MIN then
        armed = nil
        return true
    end
    if age then return false end        -- cedo demais: e o mesmo clique repetido
    local mark = { kind = kind, id = id, piece = piece, at = NS.Clock(), text = current }
    armed = mark
    NS.After(ARM_MAX + 0.05, function()
        if armed ~= mark then return end
        armed = nil
        Changed(kind)
    end)
    Changed(kind)
    return false
end

local function ArmText()
    return NS.T("Substituir %s?", armed.text)
end

-- O jogo tem uma pergunta propria. Se ele ja recusou a nossa resposta uma vez
-- (nesta versao do jogo), a pergunta fica com o jogador e nao tentamos de novo.
local function Build()
    local ok, version, build = pcall(GetBuildInfo)
    return ok and not NS.IsSecret(build) and tostring(build or version) or "?"
end

local function Blocked(which)
    return DB().askBlocked:find(Build() .. ":" .. which .. ";", 1, true) ~= nil
end

local function SetBlocked(which)
    if Blocked(which) then return end
    local old = DB().askBlocked
    local tag = Build() .. ":"
    DB().askBlocked = (old:sub(1, #tag) == tag and old or "") .. tag .. which .. ";"
end

-- Item meu: precisa do nosso "Substituir?"? So quando se perde um encanto diferente
-- e o jogo nao vai perguntar por conta dele.
local function MustAsk(id, now)
    if not DB().confirmReplace then return false end
    local enchant = EnchantID(now.link)
    if enchant and NS.Char().apply.made[id] == enchant then return false end        -- o mesmo de novo
    if series and series.id == id and series.enchant == enchant and SamePiece(series.target, now) then return false end
    return DB().autoConfirm and not Blocked("REPLACE_TRADESKILL_ENCHANT") and not Blocked("REPLACE_ENCHANT")
end

-- { kind = "proprio"|"troca", id, text } enquanto espera o segundo clique
function Apply.Armed()
    if not armed or NS.Clock() - armed.at > ARM_MAX then return nil end
    return { kind = armed.kind, id = armed.id, text = ArmText() }
end

local function MissingText(id)
    local list = Do("Prof", "Missing", id, 1)
    if type(list) ~= "table" or #list == 0 then return NS.T("materiais ainda não lidos") end
    return NS.T("Falta: %s", MatsList(list))
end

function Apply.Status()
    local state, text, can
    local id, target = Next()
    local told = notice and NS.Clock() - notice.at <= NOTICE and notice.text or nil
    if NS.InCombat() then
        state, text, can = "combate", NS.T("não dá para encantar em combate"), false
        told = nil
    elseif pending then
        state, text, can = "lancando", NS.T("encantando..."), false
        if pending.question and not pending.answered and not pending.started then
            local key = Do("Nod", "Bound")
            text = key and NS.T("confirme a pergunta do jogo (tecla Espaço)") or NS.T("confirme a pergunta do jogo")
        end
        told = nil
    elseif not Craft() then
        state, text, can = "sem_api", NS.T("este cliente não deixa o addon encantar: use a janela de Encantamento"), false
        told = nil
    elseif not id then
        state, text, can = "escolha_receita", NS.T("escolha um encantamento"), false
    elseif (Num((Do("Prof", "Craftable", id))) or 0) < 1 then
        state, text, can = "sem_material", MissingText(id), false
    elseif not target then
        state, text, can = "escolha_item", NS.T("escolha um item"), false
    elseif armed and armed.kind == "proprio" and NS.Clock() - armed.at <= ARM_MAX then
        state, text, can = "substituir", ArmText(), true
        told = nil
    else
        state, text, can = "pronta", NS.T("pronto para encantar"), true
        if DB().warnGrey then
            local diff, up = Difficulty(id)
            if diff == 4 or up == false then text = text .. " · " .. NS.T("não sobe mais a perícia") end
        end
    end
    return state, told or text, can
end

function Apply.Button(parent)
    if button then
        if parent and button:GetParent() ~= parent then
            button:SetParent(parent)
            button:ClearAllPoints()
        end
        return button
    end
    -- nome fixo: a tecla usa CLICK EncantadorApplyButton:LeftButton. Nao e seguro
    -- (CraftEnchant roda no clique), entao pode viver dentro de qualquer janela.
    local plain = not (NS.Kit and NS.Kit.Button)
    button = CreateFrame("Button", "EncantadorApplyButton", parent, plain and "UIPanelButtonTemplate" or nil)
    button:SetSize(150, 26)
    button:RegisterForClicks("LeftButtonUp")
    local function Click() Apply.Press() end
    button:SetScript("OnClick", NS.Wrap(Click))
    if not plain then
        face = Do("Kit", "Button", button, NS.T("Encantar"), nil, 26, Click, nil, "primary")
        if face then face:SetAllPoints(button) end
    end
    function button:Repaint()
        local state, text = Apply.Status()
        local label = state == "substituir" and text or (state == "lancando" and NS.T("Encantando...")) or NS.T("Encantar")
        if face then
            if face.SetLabel then face:SetLabel(label) end
            face:SetEnabled(state ~= "lancando")
        else
            self:SetText(label)
        end
        self:SetEnabled(state ~= "lancando")
    end
    button:SetScript("OnShow", NS.Wrap(function(self) self:Repaint() end))
    button:Repaint()
    return button
end

-------------------------------------------------------------------------------
-- Lancamento em andamento
-------------------------------------------------------------------------------
local QUESTION = {
    REPLACE_ENCHANT = "proprio", REPLACE_TRADESKILL_ENCHANT = "proprio", TRADE_REPLACE_ENCHANT = "troca",
}

-- quadro da pergunta do jogo, se estiver na tela
local function Popup(which)
    if type(StaticPopup_Visible) ~= "function" then return nil end
    local ok, name, frame = pcall(StaticPopup_Visible, which)
    if not ok or NS.IsSecret(name) or not name then return nil end
    if type(frame) ~= "table" then frame = type(name) == "string" and _G[name] or name end
    return type(frame) == "table" and frame or nil
end

local function Drop(p, text)
    if pending ~= p then return end
    pending = nil
    Tell(text)
    if text and p.kind == "troca" then NS.Print(text) end
    Changed(p.kind)
end

-- Sem comeco em 2 s, o lancamento e esquecido: um feitico posterior nunca conta.
-- Com a pergunta do jogo na tela, espera o jogador responder.
local function WatchStart(p)
    NS.After(START_WAIT, function()
        if pending ~= p or p.started or p.settling then return end
        if p.question and NS.Clock() - p.at < ASK_MAX and (Popup(p.question) or p.answeredAt
            and NS.Clock() - p.answeredAt < START_WAIT) then
            WatchStart(p)
            return
        end
        if p.question and not p.answeredAt then
            p.answeredAt = NS.Clock()       -- acabou de sumir da tela: da mais um prazo
            WatchStart(p)
            return
        end
        local prof = NS.UI and NS.UI.ProfWindow
        local there = prof and prof.Current and Ask(prof.Current)
        Drop(p, there and there ~= p.id and NS.T("não lançou: na janela do jogo está %s, escolha a mesma lá", RecipeName(there))
            or NS.T("o jogo não lançou o encantamento"))
    end)
end

local function Begin(p)
    p.at = NS.Clock()
    pending, armed, notice = p, nil, nil
    lastError = nil
end

local function Ours(p, spellID)
    if spellID == p.id then return true end
    -- ha clientes em que o feitico tem outro numero, mas o mesmo nome
    local get = C_Spell and C_Spell.GetSpellName
    local a, b = Text(Ask(get, spellID)), Text(Ask(get, p.id))
    return a ~= nil and a == b
end

local function Remember(guid, kind)
    if not guid then return end
    recent[#recent + 1] = { guid = guid, kind = kind }
    while #recent > 8 do table.remove(recent, 1) end
end

-- "proprio", "troca" ou nil: este feitico foi lancado por nos? (usado pelo Trade)
function Apply.KindOf(castGUID, spellID)
    castGUID, spellID = Text(castGUID), Num(spellID)
    if castGUID then
        for _, r in ipairs(recent) do if r.guid == castGUID then return r.kind end end
    end
    if pending and spellID and not pending.settling and Ours(pending, spellID)
        and (pending.castGUID == nil or pending.castGUID == castGUID) then
        return pending.kind
    end
    return nil
end

-- inicio e duracao do lancamento atual, pra barra; nil = nada
function Apply.Casting()
    if not pending or not pending.started then return nil end
    return pending.started, pending.duration
end

-- A peca escolhida depois do encantamento: o link mudou, o lugar nao.
local function Follow(target)
    if target.vellum then return FindVellum() end
    if target.guid then return Locate(target) end
    -- sem identidade: so vale o mesmo lugar (procurar pelo link acharia uma gemea)
    local now = AtPlace(target)
    return now and now.id == target.id and now or nil
end

-- "t" aponta pra peca que acabou de ser encantada (que tinha o link "old")?
local function PointsTo(t, target, old)
    if t == target then return true end
    if t.guid or target.guid then return t.guid == target.guid end
    return t.link == old and t.where == target.where and t.bag == target.bag and t.slot == target.slot
        and t.equip == target.equip
end

local function Keep(target, now)
    for _, k in ipairs({ "where", "bag", "slot", "equip", "guid", "link", "locked" }) do target[k] = now[k] end
    target.current = Apply.CurrentEnchant(now.link, now)
end

local function Settle(p)
    if pending ~= p or not p.settling then return end
    pending = nil
    local now = Follow(p.target)
    local seen = p.target.vellum or (now ~= nil and EnchantID(now.link) ~= EnchantID(p.link))
    if p.step then
        p.step.done = true
    else
        left = max(0, left - 1)
    end
    if (Num((Do("Shop", "Get", p.id))) or 0) > 0 then Do("Shop", "Add", p.id, -1) end
    local trade = Do("Trade", "State")
    if type(trade) == "table" and trade.open and trade.key then
        Do("Orders", "Note", trade.key, { t = NS.Now(), k = "meuitem", id = p.id })
    end
    if now and not now.vellum then
        local fresh = EnchantID(now.link)
        series = { id = p.id, target = NS.Copy(now), enchant = fresh }
        if fresh and fresh ~= EnchantID(p.link) then NS.Char().apply.made[p.id] = fresh end
    end
    -- a mesma peca em outro lugar do plano ou da escolha tambem mudou de link
    if now then
        local place = NS.Copy(p.target)
        if selTarget and PointsTo(selTarget, place, p.link) then Keep(selTarget, now) end
        for _, step in ipairs(plan) do
            if not step.done and PointsTo(step.target, place, p.link) then Keep(step.target, now) end
        end
    end
    if selTarget and p.target.vellum and selTarget.vellum and not now then selTarget = nil end
    Tell(seen and NS.T("encantado") or NS.T("encantado (confira o item: a mudança ainda não apareceu)"))
    Changed()
    NS.Emit("ENCANTOU", p.id, "proprio")
end

local function Fail(p)
    if pending ~= p then return end
    pending = nil
    local function Reason()
        return lastError and math.abs(NS.Clock() - lastError.at) <= 0.35 and lastError.text or nil
    end
    local why = Reason()
    if why then
        Tell(why)
        if p.kind == "troca" then NS.Print("Não encantou: %s", why) end
        Changed(p.kind)
        return
    end
    Tell(NS.T("o encantamento não foi lançado"))
    local mark = notice
    Changed(p.kind)
    -- a mensagem de erro do jogo pode vir logo depois
    NS.After(0.3, function()
        local late = Reason()
        if late and notice == mark then
            Tell(late)
            Changed(p.kind)
        end
        if p.kind == "troca" then NS.Print("Não encantou: %s", late or NS.T("o encantamento não foi lançado")) end
    end)
end

local function Event(unit, castGUID, spellID)
    if not pending or NS.IsSecret(unit) or unit ~= "player" then return nil end
    spellID = Num(spellID)
    if not spellID or not Ours(pending, spellID) then return nil end
    return pending, Text(castGUID)
end

NS.On("UNIT_SPELLCAST_START", function(_, unit, guid, spell)
    local p, castGUID = Event(unit, guid, spell)
    if not p or p.started or p.settling then return end
    p.castGUID, p.started = castGUID, NS.Clock()
    Remember(castGUID, p.kind)
    if type(UnitCastingInfo) == "function" then
        local ok, _, _, _, from, to = pcall(UnitCastingInfo, "player")
        from, to = ok and Num(from), ok and Num(to)
        if from and to and to > from then p.duration = (to - from) / 1000 end
    end
    -- nenhum evento de fim chegou: solta o botao
    NS.After((p.duration or 10) + 3, function()
        if pending == p and not p.settling then Drop(p, NS.T("o encantamento não foi lançado")) end
    end)
    Changed(p.kind)
end)

NS.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, guid, spell)
    local p, castGUID = Event(unit, guid, spell)
    if not p or p.settling or (p.started and p.castGUID ~= castGUID) then return end
    if not p.started then Remember(castGUID, p.kind) end
    if p.kind == "troca" then
        pending = nil
        -- so conta se a peca em que foi lancado continua no quadro 7
        local counted = Do("Trade", "Cast", p.id, castGUID, p.stamp)
        Changed("troca")
        if counted then NS.Emit("ENCANTOU", p.id, "troca") end
        return
    end
    p.settling = true
    NS.After(SETTLE, function() Settle(p) end)
end)

local function OnStop(_, unit, guid, spell)
    local p, castGUID = Event(unit, guid, spell)
    if not p or p.settling or (p.started and p.castGUID ~= castGUID) then return end
    Fail(p)
end
NS.On("UNIT_SPELLCAST_FAILED", OnStop)
NS.On("UNIT_SPELLCAST_FAILED_QUIET", OnStop)
NS.On("UNIT_SPELLCAST_INTERRUPTED", OnStop)

NS.On("UI_ERROR_MESSAGE", function(_, a, b)
    local text = Text(b) or Text(a)
    if text then lastError = { text = text, at = NS.Clock() } end
end)

-------------------------------------------------------------------------------
-- Escolha acompanha as bolsas
-------------------------------------------------------------------------------
local function OnItems()
    if pending then
        if pending.settling then Settle(pending) end
        return
    end
    if selTarget then
        local now = Locate(selTarget)
        if now then
            Keep(selTarget, now)
        else
            selTarget, armed = nil, nil
            Tell(NS.T("o item saiu das bolsas"))
        end
    end
    Changed()
end
NS.Listen("BOLSAS", OnItems)
NS.On("PLAYER_EQUIPMENT_CHANGED", OnItems)
NS.On("PLAYER_REGEN_DISABLED", function()
    local kind = armed and armed.kind
    armed = nil
    Changed(kind)
end)
NS.On("PLAYER_REGEN_ENABLED", function() Changed() end)
NS.Listen("IDIOMA", Paint)
NS.Listen("RECEITAS", function()
    if selID and not Do("Prof", "Learned", selID) then selID, armed = nil, nil end
    Changed()
end)

-------------------------------------------------------------------------------
-- Item proprio
-------------------------------------------------------------------------------
local function Refuse(text)
    Tell(text)
    Changed()
    return false, text
end

-- Segunda maneira: feitico na mao e clique na peca, no mesmo gesto.
local function ByCursor(p, now)
    if Ask(SpellIsTargeting) ~= true then
        if not pcall(Craft(), p.id, 1) then return false end
    end
    if Ask(SpellIsTargeting) == true then
        if now.where == "bolsa" then
            pcall(C_Container and C_Container.PickupContainerItem, now.bag, now.slot)
        else
            pcall(PickupInventoryItem, now.equip)
        end
        if Ask(SpellIsTargeting) == true then return false, true end
    end
    return true
end

function Apply.Press()
    -- 0. tecla com a pagina fechada so abre a pagina
    if not button or not button:IsVisible() then
        local main = NS.UI and NS.UI.Main
        if main and main.Open then NS.Safe(main.Open, "encantar") end
        return false, "fechada"
    end
    if NS.InCombat() then return Refuse(NS.T("não dá para encantar em combate")) end
    if pending then return false, "lancando" end
    if not Craft() then
        return Refuse(NS.T("este cliente não deixa o addon encantar: use a janela de Encantamento"))
    end
    local id, target, step = Next()
    if not id then return Refuse(NS.T("escolha um encantamento")) end
    if not Do("Prof", "Learned", id) then return Refuse(NS.T("você ainda não aprendeu este encantamento")) end
    if (Num((Do("Prof", "Craftable", id))) or 0) < 1 then return Refuse(MissingText(id)) end
    if not target then return Refuse(NS.T("escolha um item")) end

    -- a peca de agora, nao a de quando foi escolhida
    local now = Locate(target)
    if not now then
        armed = nil
        if step then step.gone = true else selTarget = nil end
        return Refuse(NS.T("o item saiu das bolsas"))
    end
    if now.locked then return Refuse(NS.T("o item está travado")) end
    if not now.vellum and not Do("Prof", "Fits", id, now.link) then
        return Refuse(NS.T("este encantamento não serve neste item"))
    end
    local busy = Busy()
    if busy then return Refuse(busy) end

    local current = not now.vellum and Apply.CurrentEnchant(now.link, now) or nil
    if current and MustAsk(id, now)
        and not Confirmed("proprio", id, (now.guid or "") .. now.link, current) then
        return false, "substituir"
    end
    -- com uma peca no quadro 7, o feitico poderia cair nela
    local trade = Do("Trade", "State")
    if type(trade) == "table" and trade.open and trade.slot7 and trade.slot7.state ~= "vazio" then
        return Refuse(NS.T("feche a troca ou use a barra da troca"))
    end

    Keep(target, now)
    local p = { id = id, kind = "proprio", target = target, link = now.link, step = step, current = current,
        replace = current ~= nil }
    local loc = Location(now)
    if loc and type(loc.IsValid) == "function" and Ask(loc.IsValid, loc) == false then
        return Refuse(NS.T("o item saiu das bolsas"))
    end
    Begin(p)
    if left < 1 and not step then left = 1 end
    local ok, stuck = loc ~= nil and pcall(Craft(), id, 1, nil, loc), nil
    if pending ~= p then return true end        -- o proprio clique ja trouxe o resultado
    -- recusou o 4o argumento, ou ficou com o feitico na mao: clica na peca
    if not ok or Ask(SpellIsTargeting) == true then ok, stuck = ByCursor(p, now) end
    if not ok and pending == p then
        pending = nil
        return Refuse(stuck and NS.T("aperte Esc e tente pela janela de Encantamento")
            or NS.T("o jogo recusou: abra a janela de Encantamento e tente de novo"))
    end
    if pending == p then WatchStart(p) end
    Changed()
    return true
end

-------------------------------------------------------------------------------
-- Peca do cliente, no quadro 7 da troca
-------------------------------------------------------------------------------
local function No(text)
    NS.Print("%s", text)
    return false, text
end

local function ClickSeven()
    local slot = _G.TradeRecipientItem7ItemButton
    if type(slot) == "table" and type(slot.Click) == "function" then pcall(slot.Click, slot) end
    if Ask(SpellIsTargeting) == true and type(ClickTargetTradeButton) == "function" then
        pcall(ClickTargetTradeButton, 7)
    end
    return Ask(SpellIsTargeting) ~= true
end

function Apply.OnTrade(id)
    id = Num(id)
    if not id or not (NS.Trade and NS.Trade.Reread) then return false end
    if pending then return false, "lancando" end
    -- le os quadros agora: a peca tem de ser a que o jogador viu na barra
    local s, swapped = Do("Trade", "Reread")
    if type(s) ~= "table" or not s.open then
        return No(s and s.fake and NS.T("troca de teste: nada é lançado") or NS.T("a troca não está aberta"))
    end
    local seven = s.slot7
    if swapped or (seven.since and NS.Clock() - seven.since < FRESH and seven.state ~= "vazio") then
        armed = nil
        return No(NS.T("o item da troca acabou de mudar: confira e clique de novo"))
    end
    if seven.state == "vazio" then return No(NS.T("peça o item no quadro de baixo")) end
    if s.reading then return No(NS.T("lendo o item da troca, um instante")) end
    if not seven.link and not seven.name then return No(NS.T("não consegui ler o item da troca")) end
    if NS.InCombat() then return No(NS.T("não dá para encantar em combate")) end
    if not Craft() then
        return No(NS.T("este cliente não deixa o addon encantar: use a janela de Encantamento"))
    end
    if not Do("Prof", "Learned", id) then return No(NS.T("você ainda não aprendeu este encantamento")) end
    if seven.link and not Do("Prof", "Fits", id, seven.link) then
        return No(NS.T("este encantamento não serve neste item"))
    end
    if Do("Prof", "Limit", id) == 0 then return No(NS.T("desligado para clientes")) end
    local entry = Do("Trade", "Entry", id)
    local state = type(entry) == "table" and entry.state
    if state == "falta_cliente" then
        Do("Trade", "Announce", id)
        return false, "falta_cliente"
    elseif state ~= "pronto" then
        local text = Do("Trade", "MissingText", id, "bolsa")
        local tip = type(entry) == "table" and entry.tip
        No(text and NS.T("Falta na sua bolsa: %s", text) or tip or NS.T("materiais ainda não lidos"))
        if text and tip then NS.Print("%s", tip) end
        return false, "falta_bolsa"
    end
    local busy = Busy()
    if busy then return No(busy) end
    if seven.enchanted and DB().confirmTrade
        and not Confirmed("troca", id, seven.stamp, seven.enchanted) then
        return false, "substituir"
    end

    if needOpen then
        needOpen = false
        Ask(C_TradeSkillUI.OpenTradeSkill, LINE)
    end
    local p = { id = id, kind = "troca", link = seven.link, stamp = seven.stamp, current = seven.enchanted,
        replace = seven.enchanted ~= nil }
    Begin(p)
    if not pcall(Craft(), id, 1) then
        if pending == p then pending = nil end
        needOpen = true
        Changed("troca")
        return No(NS.T("abra a janela de Encantamento e clique de novo"))
    end
    -- clica sempre: SpellIsTargeting pode demorar a dizer que a magia esta na mao
    if pending == p and not ClickSeven() then
        -- o feitico ficou na mao: se o jogador clicar na peca, o Trade conta pelo evento
        if pending == p then pending = nil end
        Changed("troca")
        return No(NS.T("clique você mesmo no item do quadro de baixo (ou Esc para desistir)"))
    end
    if pending == p then WatchStart(p) end
    Changed("troca")
    return true
end

NS.On("TRADE_CLOSED", function()
    if armed and armed.kind == "troca" then armed = nil end
    if pending and pending.kind == "troca" and not pending.started then Drop(pending, nil) end
end)

-------------------------------------------------------------------------------
-- "Substituir o encantamento?"
-------------------------------------------------------------------------------
-- A peca do lancamento continua a mesma, com o mesmo encantamento de antes?
local function StillSame(p)
    if p.kind == "troca" then
        local s, swapped = Do("Trade", "Reread")
        return type(s) == "table" and s.open and not swapped and s.slot7.stamp == p.stamp and s.slot7.link == p.link
            and p.link ~= nil
    end
    local now = AtPlace(p.target)
    return now ~= nil and SamePiece(p.target, now) and now.link == p.link
end

-- O jogo so aceita a resposta de um add-on DENTRO do aviso da pergunta (que chega
-- no clique do jogador). Um quadro depois ele acusa acao bloqueada: por isso aqui
-- nao ha segunda tentativa com espera.
local function MayAnswer(p, which)
    return DB().autoConfirm and p ~= nil and not p.settling and not p.answered and not Blocked(which)
        and NS.Clock() - p.at < AUTO_MAX and QUESTION[which] == p.kind
        and p.current ~= nil and p.replace == true and StillSame(p)
end

local function PressYes(frame)
    if type(StaticPopup_OnClick) == "function" and pcall(StaticPopup_OnClick, frame, 1) then return true end
    local yes = frame.button1 or (type(frame.GetButton1) == "function" and Ask(frame.GetButton1, frame))
        or (Text(Ask(frame.GetName, frame)) and _G[frame:GetName() .. "Button1"])
    return type(yes) == "table" and type(yes.Click) == "function" and pcall(yes.Click, yes)
end

local ANSWER = {
    REPLACE_ENCHANT = "ReplaceEnchant", TRADE_REPLACE_ENCHANT = "ReplaceTradeEnchant",
    REPLACE_TRADESKILL_ENCHANT = "ReplaceTradeskillEnchant",
}
local answering                     -- { p, which, at } da ultima resposta nossa

local function Refused(_, addon, func)
    if NS.IsSecret(addon) or addon ~= "Encantador" or not answering then return end
    func = Text(func)
    if not func or not func:find("Replace", 1, true) or NS.Clock() - answering.at > 1 then return end
    answering.refused = true
    SetBlocked(answering.which)
    answering.p.answered, answering.p.answeredAt = nil, nil
end
NS.On("ADDON_ACTION_BLOCKED", Refused)
NS.On("ADDON_ACTION_FORBIDDEN", Refused)

local function HidePopup(which)
    if type(StaticPopup_Hide) == "function" then pcall(StaticPopup_Hide, which) end
end

local function OnQuestion(which, current)
    local p = pending
    if not p or p.settling or QUESTION[which] ~= p.kind then return end     -- pergunta de outro: do jogador
    -- respondemos no aviso e a caixa so apareceu agora: ja nao serve
    if p.answered == which then return HidePopup(which) end
    p.question = which
    -- aprende o nome do encantamento antigo pro texto do botao
    local old, name = EnchantID(p.link), Text(current)
    if old and name then names[old] = name end
    if MayAnswer(p, which) then
        local try = { p = p, which = which, at = NS.Clock() }
        answering = try
        p.answered, p.answeredAt = which, try.at
        local fn = (C_Item and C_Item[ANSWER[which]]) or _G[ANSWER[which]]
        local done
        if type(fn) == "function" then
            done = pcall(fn)
            if done and not try.refused then HidePopup(which) end
        else
            local frame = Popup(which)
            done = frame and PressYes(frame)
        end
        if not done or try.refused then p.answered, p.answeredAt = nil, nil end
    end
    -- a pergunta ficou com o jogador: a tela diz o que falta
    if not p.answered then NS.After(0.05, function() if pending == p then Changed(p.kind) end end) end
end

-- O Encantador lancou o encanto desta pergunta? Entao quem responde e este arquivo.
function Apply.Asking(which)
    return pending ~= nil and not pending.settling and QUESTION[which] == pending.kind
end

NS.On("REPLACE_ENCHANT", OnQuestion)
NS.On("TRADE_REPLACE_ENCHANT", OnQuestion)
NS.On("REPLACE_TRADESKILL_ENCHANT", OnQuestion)

NS.OnLoad(function()
    if type(hooksecurefunc) ~= "function" or type(StaticPopup_Show) ~= "function" then return end
    pcall(hooksecurefunc, "StaticPopup_Show", function(which, current)
        if NS.IsSecret(which) or type(which) ~= "string" or not QUESTION[which] then return end
        NS.Safe(OnQuestion, which, current)
    end)
end)

-------------------------------------------------------------------------------
-- Janela de Encantamento do jogo
-------------------------------------------------------------------------------
-- Dentro do clique em "Abrir Encantamento".
function Apply.OpenGame()
    if NS.InCombat() then return false, NS.T("não dá para abrir em combate") end
    if Gamepad() then return false, NS.T("com controle, abra Encantamento pela janela do jogo") end
    if Do("Prof", "IsOpen") then return true end
    local open = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill
    if type(open) ~= "function" or not pcall(open, LINE) then
        return false, NS.T("abra a janela de Encantamento")
    end
    openedByUs = true
    return true
end

-- A pagina fechou: fecha a janela do jogo se fomos nos que abrimos.
function Apply.CloseGame()
    if not openedByUs or not DB().closeGame then return false end
    if NS.InCombat() or Gamepad() then return false end
    openedByUs = false
    local close = C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill
    return Do("Prof", "IsOpen") == true and type(close) == "function" and pcall(close)
end

NS.On("TRADE_SKILL_CLOSE", function() openedByUs = false end)
NS.Listen("PROFISSAO", function(_, open)
    if not open then return end
    needOpen = false
    if not DB().openWith or openedByUs or NS.InCombat() or Gamepad() then return end
    local main = NS.UI and NS.UI.Main
    if main and main.Open then NS.Safe(main.Open, "encantar") end
end)

NS.Locale.Add({
    ["espere o feitiço atual terminar"] = "wait for the current spell to finish",
    ["pare de andar para encantar"] = "stand still to enchant",
    ["solte o que está no cursor (Esc)"] = "drop what is on the cursor (Esc)",
    ["encantamento atual"] = "current enchant",
    ["carregando"] = "loading",
    ["o item está travado"] = "the item is locked",
    ["Substituir %s?"] = "Replace %s?",
    ["materiais ainda não lidos"] = "materials not read yet",
    ["Falta: %s"] = "Missing: %s",
    ["não dá para encantar em combate"] = "you cannot enchant in combat",
    ["encantando..."] = "enchanting...",
    ["Encantando..."] = "Enchanting...",
    ["confirme a pergunta do jogo (tecla Espaço)"] = "confirm the game's question (Space key)",
    ["confirme a pergunta do jogo"] = "confirm the game's question",
    ["Encantar"] = "Enchant",
    ["este cliente não deixa o addon encantar: use a janela de Encantamento"] =
        "this client does not let the add-on enchant: use the Enchanting window",
    ["escolha um encantamento"] = "choose an enchant",
    ["escolha um item"] = "choose an item",
    ["pronto para encantar"] = "ready to enchant",
    ["não sobe mais a perícia"] = "no more skill-ups",
    ["o jogo não lançou o encantamento"] = "the game did not cast the enchant",
    ["não lançou: na janela do jogo está %s, escolha a mesma lá"] = "not cast: the game's window has %s, pick the same one there",
    ["encantado"] = "enchanted",
    ["encantado (confira o item: a mudança ainda não apareceu)"] =
        "enchanted (check the item: the change has not shown up yet)",
    ["o encantamento não foi lançado"] = "the enchant was not cast",
    ["Não encantou: %s"] = "Not enchanted: %s",
    ["o item saiu das bolsas"] = "the item left the bags",
    ["você ainda não aprendeu este encantamento"] = "you have not learned this enchant yet",
    ["este encantamento não serve neste item"] = "this enchant does not fit this item",
    ["feche a troca ou use a barra da troca"] = "close the trade or use the trade bar",
    ["aperte Esc e tente pela janela de Encantamento"] = "press Esc and try from the Enchanting window",
    ["o jogo recusou: abra a janela de Encantamento e tente de novo"] =
        "the game refused: open the Enchanting window and try again",
    ["troca de teste: nada é lançado"] = "test trade: nothing is cast",
    ["a troca não está aberta"] = "the trade is not open",
    ["o item da troca acabou de mudar: confira e clique de novo"] =
        "the item in the trade has just changed: check it and click again",
    ["peça o item no quadro de baixo"] = "ask for the item in the bottom slot",
    ["lendo o item da troca, um instante"] = "reading the traded item, one moment",
    ["não consegui ler o item da troca"] = "could not read the traded item",
    ["desligado para clientes"] = "turned off for customers",
    ["Falta na sua bolsa: %s"] = "Missing in your bags: %s",
    ["abra a janela de Encantamento e clique de novo"] = "open the Enchanting window and click again",
    ["clique você mesmo no item do quadro de baixo (ou Esc para desistir)"] =
        "click the item in the bottom slot yourself (or Esc to give up)",
    ["não dá para abrir em combate"] = "cannot be opened in combat",
    ["com controle, abra Encantamento pela janela do jogo"] = "with a gamepad, open Enchanting from the game",
    ["abra a janela de Encantamento"] = "open the Enchanting window",
})
