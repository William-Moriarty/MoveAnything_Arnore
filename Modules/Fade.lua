-- Fade: a moved frame fades out, and comes back when you want it - on mouseover, in combat, with a
-- target, while casting - then fades again after a delay. Set per frame from the small panel on the
-- right of the nudger; saved with the frame (opt.fade).
--
-- opt.fade = { on, opacity (faded, 0-1), fadeIn, fadeOut (seconds), combatDelay, hideDelay (seconds
-- it stays after combat / after the reveal ends), hover, combat, target, casting, hostile, friendly
-- (a target you can attack / a friendly one), instance (inside a dungeon, raid, battleground, arena
-- or scenario), healthOn, health, manaOn, mana (0-1), dead }
--
-- Dead (or a ghost): low health / mana never brings a frame back, and with "Hide when dead" it's
-- hidden altogether, whatever else would show it (a frame being moved still shows).
--
-- Health / mana: shown while health is below its %, and shown while mana is below its % - two
-- reveals of their own, like the rest. In combat the game can hide your health and mana; then it
-- works the opacity out itself from a curve (as FadeAnything does), for one of them: health if both
-- are on and both hidden (your health is hidden from addons all the time on this client).
--
-- The frame's own opacity (the game's, or MoveAnything's Alpha) is kept as the baseline: faded is
-- that times the faded opacity. A frame you're moving (a mover on it) shows fully.

local MovAny = _G.MovAny

local DEFAULTS = {
	opacity = 0, fadeIn = 0.15, fadeOut = 0.4, combatDelay = 3, hideDelay = 0.5,
	hover = true, combat = true, target = true, casting = true, hostile = false, friendly = false,
	instance = true,
	healthOn = false, health = 0.8, manaOn = false, mana = 0.8, manaFirst = false,
	dead = true,
}
local LIMITS = {
	opacity = { 0, 1 }, fadeIn = { 0, 5 }, fadeOut = { 0, 5 }, combatDelay = { 0, 60 }, hideDelay = { 0, 30 },
	health = { 0, 1 }, mana = { 0, 1 },
}
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0

local function Secret(v)
	return issecretvalue and issecretvalue(v)
end
local function Readable(v)
	return not Secret(v) and type(v) == "number" and v == v
end

local function Setting(cfg, key)
	local v = cfg and cfg[key]
	if v == nil then
		return DEFAULTS[key]
	end
	return v
end

--------------------------------------------------------------------------------
-- The fading
--------------------------------------------------------------------------------
local handles = {}   -- [frame] = handle
local active = {}    -- [handle] = true while fading is on
local driver = CreateFrame("Frame")
local sinceLook = 0

local function Write(h, value)
	h.writing = true
	local ok = pcall(h.f.SetAlpha, h.f, value)
	local kids = h.f.attachedChildren
	if ok and kids and not h.f.MADontAlphaChildren then
		for _, v in pairs(kids) do
			pcall(v.SetAlpha, v, value)
		end
	end
	h.writing = false
	return ok
end

-- Hidden health / mana: the game turns it into the opacity - shown (the baseline) below the %,
-- faded (lo) at or above it.
-- (1: the game's percentages run 0-1; 100: 0-100; nil: not known yet - learned for health and mana
-- each, while they can be read: one needn't run like the other)
local pctScales = {}
local pctScale -- (health's: shown by /mafade)
local function PercentScale(kind)
	kind = kind or "health"
	if pctScales[kind] then
		return pctScales[kind]
	end
	local ok, v
	if kind == "mana" then
		if UnitPowerPercent then ok, v = pcall(UnitPowerPercent, "player", MANA, false) end
	elseif UnitHealthPercent then
		ok, v = pcall(UnitHealthPercent, "player", false)
	end
	if ok and Readable(v) and v > 0 then
		pctScales[kind] = v > 1.0001 and 100 or 1
		if kind == "health" then pctScale = pctScales[kind] end
		return pctScales[kind]
	end
	return nil
end

-- One hidden value through its curve: hi below the %, lo at or above it. (lo may itself be hidden -
-- the other value's curve - then the curve is built anew each time)
local function ResourceValue(cache, rc, hi, lo)
	local scale = PercentScale(rc.kind)
	local key = Readable(lo) and (rc.kind .. ":" .. rc.t .. ":" .. hi .. ":" .. lo .. ":" .. tostring(scale)) or nil
	if not cache.curve or not key or cache.key ~= key then
		local ok, curve = pcall(function()
			local c = cache.curve or C_CurveUtil.CreateCurve()
			c:ClearPoints()
			local eps = 0.000001
			local last
			local function Add(x, y)
				if last == nil or x > last then
					c:AddPoint(x, y)
					last = x
				end
			end
			-- (shown - the baseline - below the %, faded at or above it; with the game's scale not
			-- known yet, right for both: 0-1, then 1-100 - a step at the % in each)
			local function Steps(s, from)
				if rc.t > 0 then
					Add(from, hi)
					Add(rc.t * s - eps * s, hi)
				end
				Add(rc.t * s, lo)
				Add(s, lo)
			end
			-- (always both: the scale the game reports a percentage in needn't be the one it feeds
			-- the curve - a curve built for 0-1 and fed 0-100 ran off its end, onto faded, at any
			-- health. Only 1% health or less in a 0-100 feed reads on the 0-1 steps)
			Steps(1, 0)
			Steps(100, 1 + eps)
			return c
		end)
		if not ok or not curve then
			cache.curve, cache.key = nil, nil
			return nil
		end
		cache.curve, cache.key = curve, key
	end
	local ok, value
	if rc.kind == "health" then
		ok, value = pcall(UnitHealthPercent, "player", false, cache.curve)
	else
		ok, value = pcall(UnitPowerPercent, "player", MANA, false, cache.curve)
	end
	if ok then
		return value
	end
end

local function ResourceAlpha(h, rc, hi, lo)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then
		return nil
	end
	h.curves = h.curves or { {}, {} }
	-- (both hidden: either one below its % shows it - the second one's opacity is what the first
	-- curve fades to, so the frame fades only with both at or above their %)
	if rc.also and not h.noChain then
		local inner = ResourceValue(h.curves[2], rc.also, hi, lo)
		if inner ~= nil then
			local v = ResourceValue(h.curves[1], rc, hi, inner)
			if v ~= nil then
				return v
			end
		end
		-- (the game won't take a hidden value in a curve: the first one alone, as before)
		h.noChain = true
	end
	return ResourceValue(h.curves[1], rc, hi, lo)
end

local function Show(h)
	local value = h.baseline * h.factor
	if h.resCurve and h.factor < 1 then
		local v = ResourceAlpha(h, h.resCurve, h.baseline, value)
		if v ~= nil then
			if Write(h, v) then
				return
			end
		end
		-- (the game's curve unusable: shown rather than faded - low health or mana may be why it's
		-- shown, and fading it could hide the bars you need)
		value = h.baseline
	end
	if not Write(h, value) then
		-- (the game won't let us: left as it is)
		active[h] = nil
	end
end

local function Driver()
	driver:SetScript("OnUpdate", next(active) and driver.OnUpdate or nil)
end

local function Acquire(f, cfg)
	local h = handles[f]
	if not h then
		local ok, alpha = pcall(f.GetAlpha, f)
		if not ok or not Readable(alpha) then
			return
		end
		-- (already at 0: a frame the game fades in itself - the experience bar starts at 0 and fades in
		-- with an animation, which never calls SetAlpha - so fully shown is the baseline, not 0, or the
		-- fade could never bring it back)
		if alpha <= 0.01 then
			alpha = 1
		end
		h = { f = f, baseline = alpha, factor = 1, target = 1, memory = {} }
		handles[f] = h
		-- (the game or another addon setting the opacity: that's the new baseline, faded on top)
		pcall(hooksecurefunc, f, "SetAlpha", function(_, value)
			if h.writing or not Readable(value) then
				return
			end
			h.baseline = value
			if active[h] then
				Show(h)
			end
		end)
	end
	h.cfg = cfg
	if not active[h] then
		h.factor, h.target, h.memory = 1, 1, {}
		active[h] = true
	end
	Driver()
	return h
end

local function Release(f)
	local h = handles[f]
	if not h or not active[h] then
		return
	end
	active[h] = nil
	h.moving = nil
	h.factor, h.target = 1, 1
	Write(h, h.baseline)
	Driver()
end

-- Health / mana as last seen while readable (0-1).
local lastSeen = {}

-- What the player is doing (read once per look).
local function State()
	local s = {}
	s.combat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
	if Secret(s.combat) then s.combat = true end
	local target = UnitExists and UnitExists("target")
	s.target = Secret(target) or (target and true) or false
	if s.target then
		local attack = UnitCanAttack and UnitCanAttack("player", "target")
		local friend = UnitIsFriend and UnitIsFriend("player", "target")
		s.hostile = Secret(attack) or (attack and true) or false
		s.friendly = Secret(friend) or (friend and true) or false
	end
	local cast = UnitCastingInfo and UnitCastingInfo("player")
	local channel = UnitChannelInfo and UnitChannelInfo("player")
	s.casting = Secret(cast) or Secret(channel) or cast ~= nil or channel ~= nil
	local inInstance, kind = false, nil
	if IsInInstance then inInstance, kind = IsInInstance() end
	s.instance = (not Secret(inInstance) and inInstance and kind ~= "none") and true or false
	-- (health / mana as 0-1, or hidden; nil: doesn't apply - no mana)
	local function Pct(cur, max)
		if Readable(max) and max <= 0 then
			return nil, false
		end
		if Readable(cur) and Readable(max) then
			return cur / max, false
		end
		return nil, true
	end
	s.health, s.healthHidden = Pct(UnitHealth and UnitHealth("player"), UnitHealthMax and UnitHealthMax("player"))
	s.mana, s.manaHidden = Pct(UnitPower and UnitPower("player", MANA), UnitPowerMax and UnitPowerMax("player", MANA))
	-- (the last readable values: which one to follow once the game hides both)
	if s.health ~= nil then lastSeen.health = s.health end
	if s.mana ~= nil then lastSeen.mana = s.mana end
	local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
	-- (a true / false - not a number: Readable is for numbers)
	s.dead = (not Secret(dead) and dead) and true or false
	s.now = GetTime()
	return s
end

-- Health / mana: shown while either one that's ticked is below its % (true), and the game's curve
-- for a hidden one (or nil).
local function ResourceReveal(cfg, s)
	-- (dead: your health and mana say nothing - no reveal)
	if s.dead then
		return false, nil
	end
	local curve
	-- (both ticked and both hidden in combat: a frame can follow only one of the game's curves - the
	-- hidden values can't be compared or combined - so the one last seen furthest below its % (or
	-- nearest to it): the one that was showing the frame. Not both seen - and this client never lets
	-- an addon read your health - health: low health is the one you can't miss, and a mana class's
	-- full mana took the frame away at low health)
	-- (this client hides both from addons all the time - and the game takes one curve at a time, not
	-- both: "Follow mana" picks which one the frame follows then)
	local manaFirst = Setting(cfg, "manaFirst") and true or false
	local lh, lm = lastSeen.health, lastSeen.mana
	if not manaFirst and lh and lm and Setting(cfg, "healthOn") and Setting(cfg, "manaOn") then
		manaFirst = (lm - Setting(cfg, "mana")) < (lh - Setting(cfg, "health"))
	end
	for _, kind in ipairs(manaFirst and { "mana", "health" } or { "health", "mana" }) do
		if Setting(cfg, kind .. "On") then
			local t = Setting(cfg, kind)
			if s[kind] ~= nil then
				if s[kind] < t then
					return true, nil
				end
			elseif s[kind .. "Hidden"] then
				if not curve then
					curve = { kind = kind, t = t }
				else
					curve.also = { kind = kind, t = t }
				end
			end
		end
	end
	return false, curve
end

local function Hovered(f)
	local ok, over = pcall(f.IsMouseOver, f)
	if ok and not Secret(over) and over then
		return true
	end
	return false
end

-- The opacity factor it should be at (1: fully shown), as FadeAnything's rules.
local function Wanted(h, s)
	local cfg, mem = h.cfg, h.memory
	local fn = h.f.GetName and h.f:GetName()
	-- (being moved: shown, so you can see what you're doing)
	if fn and MovAny.GetMoverByFrameName and MovAny:GetMoverByFrameName(fn) then
		mem.combat, mem.reveal, mem.combatUntil, mem.revealUntil = nil, nil, nil, nil
		h.resCurve = nil
		return 1
	end
	-- (dead, with "Hide when dead": gone, whatever would show it)
	if s.dead and Setting(cfg, "dead") then
		mem.combat, mem.reveal, mem.combatUntil, mem.revealUntil = nil, nil, nil, nil
		h.resCurve = nil
		return 0
	end
	local combat = Setting(cfg, "combat") and s.combat
	if mem.combat and not combat then
		mem.combatUntil = s.now + Setting(cfg, "combatDelay")
	end
	mem.combat = combat
	local resReveal, resCurve = ResourceReveal(cfg, s)
	h.resCurve = resCurve
	local reveal = (Setting(cfg, "hover") and Hovered(h.f)) or (Setting(cfg, "target") and s.target)
		or (Setting(cfg, "casting") and s.casting)
		or (Setting(cfg, "hostile") and s.hostile) or (Setting(cfg, "friendly") and s.friendly)
		or (Setting(cfg, "instance") and s.instance)
		or resReveal
	if mem.reveal and not reveal then
		mem.revealUntil = s.now + Setting(cfg, "hideDelay")
	end
	mem.reveal = reveal
	if combat or reveal or (mem.combatUntil and s.now < mem.combatUntil) or (mem.revealUntil and s.now < mem.revealUntil) then
		return 1
	end
	return Setting(cfg, "opacity")
end

function driver.OnUpdate(_, elapsed)
	sinceLook = sinceLook + elapsed
	if sinceLook >= 0.05 then
		sinceLook = 0
		local s
		for h in pairs(active) do
			if h.f:IsVisible() then
				s = s or State()
				local want = Wanted(h, s)
				if want ~= h.target then
					h.target = want
					local duration = want > h.factor and Setting(h.cfg, "fadeIn") or Setting(h.cfg, "fadeOut")
					if duration <= 0 then
						h.factor, h.moving = want, nil
						Show(h)
					else
						h.from, h.elapsed, h.duration, h.moving = h.factor, 0, duration, true
					end
				elseif h.resCurve and not h.moving then
					-- (hidden health / mana: the game's curve, again as it changes)
					Show(h)
				end
			end
		end
	end
	for h in pairs(active) do
		if h.moving then
			h.elapsed = h.elapsed + elapsed
			local t = math.min(1, h.elapsed / h.duration)
			h.factor = h.from + (h.target - h.from) * (t * t * (3 - 2 * t))
			if t >= 1 then
				h.moving = nil
			end
			Show(h)
		end
	end
end

--------------------------------------------------------------------------------
-- The module: opt.fade
--------------------------------------------------------------------------------
local m = {
	var = "fade",
	IsValidObject = function(self, o)
		return o.SetAlpha and o.GetAlpha
	end,
	Apply = function(self, e, f, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.noAlpha then
			return
		end
		-- (once: health / mana off again. Typing a % used to tick them by itself - and clicking in
		-- and out of the box did that too - so frames have them on that were never meant to)
		if type(opt.fade) == "table" and not opt.fade.resReset then
			opt.fade.healthOn, opt.fade.manaOn = nil, nil
			opt.fade.resReset = true
		end
		-- (every fade off in the options: none applied - each frame's own settings kept)
		if type(opt.fade) == "table" and opt.fade.on and not MADB.fadesOff then
			Acquire(f, opt.fade)
		else
			Release(f)
		end
	end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.noAlpha then
			return
		end
		Release(f)
		if not readOnly then
			opt.fade = nil
		end
	end,
}
MovAny:AddModule("Fade", m)

-- The options' "Fades" switched: every faded frame shown fully (off), or faded again as each one's
-- own settings say (on). Nothing in the frames' settings changes.
function MovAny:ApplyFadesEnabled()
	if MADB.fadesOff then
		for f in pairs(handles) do
			Release(f)
		end
	else
		local API = self.API
		for fn, opt in pairs(self.userData or {}) do
			local f = _G[fn]
			if type(opt) == "table" and type(opt.fade) == "table" and opt.fade.on and type(f) == "table"
				and f.SetAlpha and f.GetAlpha then
				local e = API and API.GetElement and API:GetElement(fn)
				if not (e and e.noAlpha) then
					Acquire(f, opt.fade)
				end
			end
		end
	end
	if self.NudgerFadeRefresh then
		self:NudgerFadeRefresh()
	end
	if MAOptionsToggleFades then
		MAOptionsToggleFades:SetChecked(not MADB.fadesOff)
	end
end

-- The FA box in the main window (after GR): every fade on or off.
local function CreateFadesToggle()
	if MAOptionsToggleFades or not MAOptions then
		return
	end
	local b = CreateFrame("CheckButton", "MAOptionsToggleFades", MAOptions, "MACheckButtonTemplate")
	b:SetSize(20, 20)
	local anchor = MAOptionsToggleGrid or MAOptionsToggleFrameStack or MAOptionsToggleGuides
	b:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 15, 0)
	local text = b.Text or _G[b:GetName() .. "Text"]
	if text then text:SetText("FA") end
	b.alwaysShowTooltip = true
	b.tooltipText = "Fades\n\nTicked: frames with Fade ticked (the nudger's Fade panel) fade as set.\n\n"
		.. "Unticked: every fade is off and the frames show fully. Each frame's fade settings are kept - tick this again and they're all back as they were."
	b:SetScript("OnShow", function(self) self:SetChecked(not MADB.fadesOff) end)
	b:SetScript("OnClick", function(self)
		MADB.fadesOff = not self:GetChecked() or nil
		MovAny:ApplyFadesEnabled()
		if GameTooltip:IsOwned(self) and MovAny_TooltipShow then MovAny_TooltipShow(self) end
	end)
	b:SetChecked(not MADB.fadesOff)
end

do
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_LOGIN")
	-- (after the GR box, made at login too: the next frame)
	f:SetScript("OnEvent", function() C_Timer.After(0, CreateFadesToggle) end)
end

--------------------------------------------------------------------------------
-- The panel on the right of the nudger
--------------------------------------------------------------------------------
local panel

local function Target()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and not mover.MAE.noAlpha and f.SetAlpha and f.GetName and f:GetName() then
		return mover, f
	end
end

local function Opt(create)
	local mover, f = Target()
	if not mover then
		return
	end
	local opt = mover.MAE.userData or MovAny:GetUserData(f:GetName(), nil, create)
	return opt, mover, f
end

-- After a change: applied to the frame (or taken off), and the list updated.
local function Changed()
	local opt, mover, f = Opt(true)
	if not opt then
		return
	end
	if type(opt.fade) == "table" and opt.fade.on then
		m:Apply(mover.MAE, f, opt)
	else
		Release(f)
	end
	MovAny:UpdateGUIIfShown(true)
	MovAny:NudgerFadeRefresh()
end

local function Cfg(create)
	local opt = Opt(create)
	if not opt then
		return
	end
	if create and type(opt.fade) ~= "table" then
		opt.fade = { on = false }
	end
	return opt.fade
end

local ROW = 17

local function Number(parent, key, label, y, percent, tip, title)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", 8, y - 2)
	fs:SetText(label)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(34, 14)
	box:SetPoint("TOPRIGHT", -8, y)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlightSmall")
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(5)
	local function Commit(self)
		if self.escaped then
			self.escaped = nil
			return MovAny:NudgerFadeRefresh()
		end
		local v = tonumber(self:GetText())
		local cfg = Cfg(true)
		if v and cfg then
			if percent then
				v = v / 100
			end
			local lim = LIMITS[key]
			v = math.max(lim[1], math.min(lim[2], v))
			-- (a health / mana % only sets the %: its box beside it is what turns it on)
			cfg[key] = v
			Changed()
		else
			MovAny:NudgerFadeRefresh()
		end
	end
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEditFocusLost", Commit)
	box:SetScript("OnEscapePressed", function(self)
		self.escaped = true
		self:ClearFocus()
	end)
	box:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(title or label, 1, 0.82, 0)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	box:SetScript("OnLeave", function() GameTooltip:Hide() end)
	box.Sync = function(self)
		if self:HasFocus() then
			return
		end
		local v = Setting(Cfg(false), key)
		if percent then
			self:SetText(tostring(math.floor(v * 100 + 0.5)))
		else
			self:SetText((string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")))
		end
	end
	return box
end

local function Check(parent, key, label, x, y, tip)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(18, 18)
	cb:SetPoint("TOPLEFT", x, y)
	local text = cb.Text or cb.text
	if text then
		text:SetFontObject("GameFontHighlightSmall")
		text:SetText(label)
		text:ClearAllPoints()
		text:SetPoint("LEFT", cb, "RIGHT", 0, 1)
	end
	cb:SetHitRectInsets(0, -50, 0, 0)
	cb:SetScript("OnClick", function(self)
		local cfg = Cfg(true)
		if not cfg then
			return
		end
		if key == "on" then
			cfg.on = self:GetChecked() and true or false
		else
			cfg[key] = self:GetChecked() and true or false
		end
		Changed()
	end)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label, 1, 0.82, 0)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	cb.Sync = function(self)
		local cfg = Cfg(false)
		if key == "on" then
			self:SetChecked(cfg and cfg.on and true or false)
		else
			self:SetChecked(Setting(cfg, key) and true or false)
		end
	end
	return cb
end

function MovAny:CreateNudgerFade()
	if panel or not MANudger then
		return
	end
	panel = CreateFrame("Frame", "MANudger_Fade", MANudger, "BackdropTemplate")
	panel:SetSize(146, 310)
	panel:SetPoint("TOPLEFT", MANudger, "TOPRIGHT", 2, 0)
	panel:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 8, edgeSize = 4,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})
	panel:SetBackdropColor(0, 0, 0, 0.85)
	panel:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	panel:EnableMouse(true)
	panel:Hide()

	local controls = {}
	local function add(c)
		controls[#controls + 1] = c
		return c
	end
	local on = add(Check(panel, "on", "Fade", 5, -4,
		"Fade this frame out, and bring it back when the boxes below say. Saved with the frame.\n\nA faded frame can still be clicked."))
	if on.Text or on.text then
		(on.Text or on.text):SetFontObject("GameFontNormal")
	end
	local y = -26
	add(Number(panel, "opacity", "Faded (%)", y, true, "How visible it is when faded: 0 is gone, 100 is no fade."))
	y = y - ROW
	add(Number(panel, "fadeIn", "Fade in (s)", y, false, "Seconds it takes to come back."))
	y = y - ROW
	add(Number(panel, "fadeOut", "Fade out (s)", y, false, "Seconds it takes to fade."))
	y = y - ROW
	add(Number(panel, "combatDelay", "After combat (s)", y, false, "Seconds it stays shown after combat ends."))
	y = y - ROW
	add(Number(panel, "hideDelay", "After reveal (s)", y, false,
		"Seconds it stays shown after the rest ends: the mouse moves off, the target is cleared, the cast ends."))
	y = y - ROW - 3
	local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("TOPLEFT", 8, y)
	label:SetText("Show when")
	y = y - 13
	add(Check(panel, "hover", "Mouseover", 5, y, "Shown while the mouse is over it."))
	add(Check(panel, "combat", "Combat", 76, y, "Shown in combat (and for the delay after)."))
	y = y - 18
	add(Check(panel, "target", "Target", 5, y, "Shown while you have any target (Hostile and Friendly: only that kind)."))
	add(Check(panel, "casting", "Casting", 76, y, "Shown while you cast or channel."))
	y = y - 18
	add(Check(panel, "hostile", "Hostile", 5, y, "Shown while your target is one you can attack."))
	add(Check(panel, "friendly", "Friendly", 76, y, "Shown while your target is friendly."))
	y = y - 18
	add(Check(panel, "instance", "Instance", 5, y,
		"Shown while you're inside a dungeon, raid, battleground, arena or scenario."))

	-- Health / mana: each its own reveal - shown while it's below its %
	local function ResRow(kind, label, y)
		add(Check(panel, kind .. "On", label, 5, y,
			"Shown while your " .. kind .. " is below the % (and for the reveal delay after it's back over)."))
		local box = add(Number(panel, kind, "", y, true, "Shown while your " .. kind .. " is below this.", label .. " (%)"))
		box:SetSize(28, 14)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", 76, y - 2)
		local pct = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		pct:SetPoint("LEFT", box, "RIGHT", 2, 0)
		pct:SetText("%")
	end
	y = y - 18
	ResRow("health", "Health <", y)
	y = y - 18
	ResRow("mana", "Mana <", y)
	y = y - 18
	add(Check(panel, "manaFirst", "Both on: follow mana", 5, y,
		"With Health and Mana both ticked: the game hides your health and mana from addons, and a frame can follow only one of them - health, or with this ticked, mana.\n\nTick it if low mana is the one you want to see it for."))
	y = y - 18
	add(Check(panel, "dead", "Hide when dead", 5, y,
		"While you're dead (or a ghost) it's hidden, whatever else would show it. (Dead or not, low health or mana never shows it while you're dead.)"))

	-- (every fade off in the options: said here, the settings still editable)
	panel.offNote = panel:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
	panel.offNote:SetPoint("BOTTOMLEFT", 8, 6)
	panel.offNote:SetPoint("BOTTOMRIGHT", -8, 6)
	panel.offNote:SetJustifyH("LEFT")
	panel.offNote:SetText("All fades are off (FA, main window)")

	panel.controls = controls
	panel.on = on
end

function MovAny:NudgerFadeRefresh()
	if not panel then
		return
	end
	local mover = Target()
	if not mover or #(self.movers or {}) == 0 then
		panel:Hide()
		return
	end
	panel:Show()
	local cfg = Cfg(false)
	local enabled = cfg and cfg.on
	panel.offNote:SetShown(MADB.fadesOff and true or false)
	for _, c in ipairs(panel.controls) do
		c:Sync()
		if c ~= panel.on then
			c:SetAlpha(enabled and 1 or 0.5)
		end
	end
end

-- /mafade: what the fade on the frame you're moving sees right now (or every faded frame).
SLASH_MAFADE1 = "/mafade"
SlashCmdList["MAFADE"] = function()
	local s = State()
	local function V(v, hidden)
		if hidden then return "hidden" end
		if v == nil then return "n/a" end
		return string.format("%d%%", math.floor(v * 100 + 0.5))
	end
	PercentScale("health")
	PercentScale("mana")
	print(string.format("|cff50c0ffMoveAnything fade|r: health %s, mana %s, combat %s, instance %s, game's %% scale: health %s, mana %s",
		V(s.health, s.healthHidden), V(s.mana, s.manaHidden), tostring(s.combat), tostring(s.instance),
		tostring(pctScales.health or "not known"), tostring(pctScales.mana or "not known")))
	local _, chosen = Target()
	local any = false
	for h in pairs(active) do
		if not chosen or h.f == chosen then
			any = true
			local cfg = h.cfg
			local reveal, curve = ResourceReveal(cfg, s)
			print(string.format("  %s: health %s <%s%%, mana %s <%s%%; health/mana showing it: %s%s; shown %.2f (target %.2f)",
				tostring(h.f:GetName()),
				Setting(cfg, "healthOn") and "on" or "off", math.floor(Setting(cfg, "health") * 100 + 0.5),
				Setting(cfg, "manaOn") and "on" or "off", math.floor(Setting(cfg, "mana") * 100 + 0.5),
				tostring(reveal),
				curve and (" (hidden: the game's curve on " .. curve.kind
					.. (curve.also and (" and " .. curve.also.kind .. (h.noChain and " - can't chain, " .. curve.kind .. " only" or "")) or "")
					.. ")") or "",
				h.factor or 1, h.target or 1))
			local ok, a = pcall(h.f.GetAlpha, h.f)
			print(string.format("    baseline %s, frame's opacity now %s, visible %s",
				tostring(h.baseline), (ok and Readable(a)) and string.format("%.2f", a) or "hidden",
				tostring(h.f:IsVisible())))
			if curve then
				-- (the game's curve, step by step: where it breaks)
				local test = {}
				local lo = (h.baseline or 1) * Setting(cfg, "opacity")
				local v = ResourceValue(test, curve, h.baseline or 1, lo)
				local pts = {}
				if test.curve then
					for _, x in ipairs({ 0.5, 0.95, 50, 95 }) do
						local eok, y = pcall(test.curve.Evaluate, test.curve, x)
						pts[#pts + 1] = string.format("%s->%s", x, (eok and Readable(y)) and string.format("%.2f", y) or (eok and "hidden" or "error"))
					end
				end
				local wok, werr = true, nil
				if v ~= nil then
					-- (as the fade's own write: not taken as a new baseline)
					h.writing = true
					wok, werr = pcall(h.f.SetAlpha, h.f, v)
					h.writing = false
				end
				print(string.format("    curve on %s: built %s (%s); game's answer %s; opacity set %s",
					curve.kind, tostring(test.curve ~= nil), table.concat(pts, " "),
					v == nil and "none" or (Readable(v) and string.format("%.2f", v) or "hidden"),
					wok and "ok" or ("refused: " .. tostring(werr))))
			end
		end
	end
	if not any then
		print("  no faded frame" .. (chosen and " selected (tick Fade on its panel)" or "s"))
	end
end
