-- The nudger's extras:
--   x10 nudge buttons, one beside each arrow, further out the same way: 10 a click (Shift: 100).
--   An Opacity slider under the others: the frame's opacity, saved with it like the mouse-wheel
--   opacity on its mover (Modules\Alpha.lua). The x puts it back to normal.
-- Everything that sat against an arrow on the outside now sits against its x10 button instead.

local _G = _G
local MovAny = _G.MovAny

local BIG = 10

-- A frame's points against `from`, moved to `to` (same offsets).
local function Repoint(obj, from, to)
	if not (obj and obj.GetNumPoints) or obj == to then
		return
	end
	local points = {}
	local moved = false
	for i = 1, obj:GetNumPoints() do
		local point, rel, relPoint, x, y = obj:GetPoint(i)
		if rel == from then
			rel = to
			moved = true
		end
		points[i] = { point, rel, relPoint, x, y }
	end
	if not moved then
		return
	end
	obj:ClearAllPoints()
	for _, p in ipairs(points) do
		obj:SetPoint(p[1], p[2], p[3], p[4], p[5])
	end
end

local function NewBigNudge(arrow, dir, text, point, relPoint, label)
	local b = CreateFrame("Button", arrow:GetName() .. "10", MANudger, "UIPanelButtonTemplate")
	b:SetSize(24, 24)
	b:SetText(text)
	b:RegisterForClicks("LeftButtonUp")
	b:SetPoint(point, arrow, relPoint, 0, 0)
	b.tooltipText = "Nudge " .. label .. " by " .. BIG .. "\n\nShift: by " .. (BIG * 10) .. "."
	b:SetScript("OnEnter", MovAny_TooltipShow)
	b:SetScript("OnLeave", MovAny_TooltipHide)
	b:SetScript("OnClick", function()
		if MovAny.currentMover then
			MovAny:Nudge(dir, nil, IsShiftKeyDown() and BIG * 10 or BIG)
		end
	end)
	return b
end

local function CreateBigNudges()
	if MANudger_NudgeUp10 or not MANudger_NudgeUp then
		return
	end
	local arrows = {
		{ MANudger_NudgeUp, 1, "^^", "BOTTOM", "TOP", "up" },
		{ MANudger_NudgeDown, 2, "vv", "TOP", "BOTTOM", "down" },
		{ MANudger_NudgeLeft, 3, "<<", "RIGHT", "LEFT", "left" },
		{ MANudger_NudgeRight, 4, ">>", "LEFT", "RIGHT", "right" },
	}
	local made = {}
	for _, a in ipairs(arrows) do
		made[a[1]] = NewBigNudge(a[1], a[2], a[3], a[4], a[5], a[6])
	end
	-- (what hung off an arrow's far side hangs off its x10 button now)
	local mine = {}
	for _, b in pairs(made) do mine[b] = true end
	local inner = { [MANudger_CenterMe] = true, [MANudger_NudgeUp] = true, [MANudger_NudgeDown] = true,
		[MANudger_NudgeLeft] = true, [MANudger_NudgeRight] = true }
	local function Each(fn)
		for _, child in ipairs({ MANudger:GetChildren() }) do fn(child) end
		for _, region in ipairs({ MANudger:GetRegions() }) do fn(region) end
	end
	Each(function(obj)
		if mine[obj] or inner[obj] then
			return
		end
		for arrow, big in pairs(made) do
			Repoint(obj, arrow, big)
		end
	end)
	-- (room for the extra row and the opacity slider - added at the bottom: the arrows, placed from
	-- the middle, kept where they were from the top)
	local extra = 24 + 30
	MANudger:SetHeight(MANudger:GetHeight() + extra)
	local point, rel, relPoint, x, y = MANudger_NudgeUp:GetPoint(1)
	if point then
		MANudger_NudgeUp:ClearAllPoints()
		MANudger_NudgeUp:SetPoint(point, rel, relPoint, x, (y or 0) + extra / 2)
	end
end

-- Opacity
local function AlphaFrame()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and not mover.MAE.noAlpha and f.SetAlpha then
		return mover, f
	end
end

local function CreateOpacity()
	if MANudger_Opacity or not MANudger_HeaderScale then
		return
	end
	local slider = CreateFrame("Slider", "MANudger_Opacity", MANudger, "OptionsSliderTemplate")
	slider:SetWidth(110)
	slider:SetPoint("TOP", MANudger_HeaderScale, "BOTTOM", 0, -12)
	slider:SetMinMaxValues(0, 100)
	slider:SetValueStep(5)
	slider:SetObeyStepOnDrag(true)
	slider.Low:Hide()
	slider.High:Hide()
	slider.Text:ClearAllPoints()
	slider.Text:SetPoint("RIGHT", slider, "LEFT", -6, 0)
	slider.Text:SetFontObject("GameFontNormalSmall")
	slider.Text:SetText("Opacity")
	slider.value = slider:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	slider.value:SetPoint("LEFT", slider, "RIGHT", 6, 0)
	slider.tooltipText = "Opacity of the frame being moved\n\nSaved with it (as the mouse wheel over its mover does)."
		.. " Frames in its groups follow, unless you hold Shift. The x puts it back to normal."
		.. "\n\nFade (the panel to the right) works on top of this."
	slider:SetScript("OnEnter", MovAny_TooltipShow)
	slider:SetScript("OnLeave", MovAny_TooltipHide)
	slider:SetScript("OnValueChanged", function(self, value, userInput)
		self.value:SetText(string.format("%d%%", value + 0.5))
		if not userInput then
			return
		end
		local mover, f = AlphaFrame()
		if not mover then
			return
		end
		local e = mover.MAE
		local opt = e.userData or MovAny:GetUserData(f:GetName(), nil, true)
		if not opt then
			return
		end
		local alpha = math.floor(value + 0.5) / 100
		local old = opt.alpha or MA_Q(f, "GetAlpha", 1)
		if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
			MovAny:GroupAlpha(e, opt.groups, alpha - old, alpha)
		end
		if alpha >= 1 then
			if opt.alpha then
				MovAny.Alpha:Reset(e, f, false, opt)
			end
			opt.alpha, opt.orgAlpha = nil, nil
		else
			opt.alpha = alpha
			MovAny.Alpha:Apply(e, f, opt)
		end
		MovAny:UpdateGUIIfShown(true)
	end)
	MovAny:AddSliderReset(slider, 100, "opacity")
	MovAny:AddSliderSteppers(slider, 1, "1%")
end

local function RefreshOpacity()
	local slider = MANudger_Opacity
	if not slider then
		return
	end
	local mover, f = AlphaFrame()
	if not mover then
		slider:Hide()
		return
	end
	local opt = mover.MAE.userData
	local alpha = (opt and opt.alpha) or MA_Q(f, "GetAlpha", 1)
	if type(alpha) ~= "number" or (issecretvalue and issecretvalue(alpha)) then
		alpha = 1
	end
	slider:SetValue(alpha * 100)
	slider.value:SetText(string.format("%d%%", alpha * 100 + 0.5))
	slider:Show()
end

-- (the nudger's last piece is made once its sliders are: then these)
hooksecurefunc(MovAny, "CreateNudgerInfo", function()
	CreateBigNudges()
	CreateOpacity()
	RefreshOpacity()
end)
hooksecurefunc(MovAny, "NudgerFrameRefresh", RefreshOpacity)

--------------------------------------------------------------------------------
-- Undo (the U button, beside T): the frame in the nudger back to how it was before its last change -
-- a nudge, a drag, a slider, an opacity or fade change, a texture edit, a reset. Each frame keeps its
-- own history (30 steps) while you're working on it; a change is counted once the mouse is let go,
-- so a whole drag is one step. Click again for the step before.
--------------------------------------------------------------------------------
local UNDO_MAX = 30
local undo = {}            -- [frame name] = { snapshot, ... } (oldest first)
local watch = {}           -- { fn =, sig =, copy = }: the frame's settings as last seen

local function Copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = Copy(x) end
	return out
end

-- The settings as text, keys in order: the same settings always give the same text.
local function Sig(v)
	if type(v) ~= "table" then return tostring(v) end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. Sig(v[k]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function CurrentFrame()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	local fn = f and f.GetName and f:GetName()
	return fn, f, mover
end

local function Settings(fn)
	local e = MovAny.API and MovAny.API.GetElement and MovAny.API:GetElement(fn)
	return (e and e.userData) or MovAny:GetUserData(fn), e
end

local function UndoButtonRefresh()
	local b = _G.MANudger_Undo
	if not b then return end
	local fn = CurrentFrame()
	local n = fn and undo[fn] and #undo[fn] or 0
	b:SetEnabled(n > 0)
	b.steps = n
end

-- (looked at a few times a second while the nudger's open: a change made since is a step back)
local undoTicker = CreateFrame("Frame")
undoTicker.t = 0
undoTicker:SetScript("OnUpdate", function(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.25 then return end
	self.t = 0
	if not (MANudger and MANudger:IsShown()) then return end
	local fn = CurrentFrame()
	if not fn then return end
	-- (not while a button's held: a drag in progress isn't finished yet)
	if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then return end
	local opt = Settings(fn)
	local sig = Sig(opt)
	if watch.fn ~= fn then
		watch.fn, watch.sig, watch.copy = fn, sig, Copy(opt)
		UndoButtonRefresh()
		return
	end
	if sig ~= watch.sig then
		local list = undo[fn] or {}
		undo[fn] = list
		list[#list + 1] = watch.copy
		while #list > UNDO_MAX do table.remove(list, 1) end
		watch.sig, watch.copy = sig, Copy(opt)
		UndoButtonRefresh()
	end
end)

function MovAny:NudgerUndo()
	local fn, f, mover = CurrentFrame()
	if not fn then return end
	local list = undo[fn]
	if not (list and #list > 0) then
		maPrint("Nothing to undo for " .. fn .. ".")
		return
	end
	if MovAny:ErrorNotInCombat(f) then return end
	local snap = table.remove(list)
	local opt, e = Settings(fn)
	-- (what's on it now taken off, the earlier settings put in its place and applied)
	if e and f and f.MAHooked and opt then pcall(e.Reset, e, f, true, opt) end
	if snap == nil or next(snap) == nil then
		MovAny:ResetFrame(fn, true)
	else
		local target = opt or MovAny:GetUserData(fn, nil, true)
		for k in pairs(target) do target[k] = nil end
		for k, v in pairs(Copy(snap)) do target[k] = v end
		if e then
			if e.SetUserData then pcall(e.SetUserData, e, target) end
			pcall(e.Sync, e, f)
		end
	end
	-- (the mover over the frame where it is now)
	if mover and f and MovAny.AttachMoverToFrame then pcall(MovAny.AttachMoverToFrame, MovAny, mover, f) end
	local now = Settings(fn)
	watch.fn, watch.sig, watch.copy = fn, Sig(now), Copy(now)
	UndoButtonRefresh()
	if MovAny.NudgerFrameRefresh then MovAny:NudgerFrameRefresh() end
	MovAny:UpdateGUIIfShown(true)
end

local function CreateUndo()
	if _G.MANudger_Undo or not _G.MANudger_Info then return end
	local b = CreateFrame("Button", "MANudger_Undo", MANudger, "UIPanelButtonTemplate")
	b:SetSize(24, 24)
	b:SetText("U")
	b:SetPoint("LEFT", _G.MANudger_Textures or MANudger_Info, "RIGHT", 4, 0)
	b:SetScript("OnClick", function() MovAny:NudgerUndo() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Undo", 1, 1, 1)
		GameTooltip:AddLine("This frame back to how it was before its last change - a nudge, a drag, a slider, a texture edit,"
			.. " a reset. Click again for the step before. (" .. tostring(self.steps or 0) .. " to go back)", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	UndoButtonRefresh()
end

-- (made after the nudger's other buttons - the T is made in the same moment, by the texture editor)
hooksecurefunc(MovAny, "CreateNudgerInfo", function() C_Timer.After(0, CreateUndo) end)
hooksecurefunc(MovAny, "NudgerFrameRefresh", function()
	local b = _G.MANudger_Undo
	if b and MANudger_Info then b:SetShown(MANudger_Info:IsShown()) end
	UndoButtonRefresh()
end)

-- Resized by dragging its mover's corners or edges: the nudger's scale and size sliders, and the
-- position boxes, follow (once a frame, however fast the drag).
local resizeQueued = false
hooksecurefunc(MovAny, "MoverOnSizeChanged", function(self, mover)
	if mover ~= self.currentMover or resizeQueued then
		return
	end
	resizeQueued = true
	C_Timer.After(0, function()
		resizeQueued = false
		if MovAny.NudgerScaleRefresh then MovAny:NudgerScaleRefresh() end
		if MovAny.NudgerSizeRefresh then MovAny:NudgerSizeRefresh() end
		if MovAny.NudgerTextRefresh then MovAny:NudgerTextRefresh() end
		if MovAny.NudgerPositionRefresh then MovAny:NudgerPositionRefresh(true) end
		if MovAny.TextureEditor then MovAny.TextureEditor:Refresh() end
	end)
end)

--------------------------------------------------------------------------------
-- For other addons (PlateFrame's UI modes): one frame's MoveAnything settings - a copy of them, or
-- nil when MoveAnything has none - and putting such a copy on (nil: MoveAnything lets go of the
-- frame, back to where the game or Edit Mode has it). Out of combat, as MoveAnything moves frames.
--------------------------------------------------------------------------------
function MoveAnything_GetFrameSettings(fn)
	local opt = fn and Settings(fn)
	if type(opt) ~= "table" or next(opt) == nil then return nil end
	return Copy(opt)
end

function MoveAnything_SetFrameSettings(fn, snap)
	if not fn or InCombatLockdown() then return false end
	local f = _G[fn]
	local opt, e = Settings(fn)
	-- (what's on it now taken off first, as the nudger's Undo does)
	if e and f and f.MAHooked and opt then pcall(e.Reset, e, f, true, opt) end
	if snap == nil or next(snap) == nil then
		MovAny:ResetFrame(fn, true)
	else
		local target = opt or MovAny:GetUserData(fn, nil, true)
		if type(target) ~= "table" then return false end
		for k in pairs(target) do target[k] = nil end
		for k, v in pairs(Copy(snap)) do target[k] = v end
		if e then
			if e.SetUserData then pcall(e.SetUserData, e, target) end
			if f then pcall(e.Sync, e, f) end
		elseif f and MovAny.HookFrame then
			pcall(MovAny.SyncFrames, MovAny, true)
		end
	end
	MovAny:UpdateGUIIfShown(true)
	return true
end
--------------------------------------------------------------------------------
-- While the nudger is open: the cursor's X / Y just under it - the same numbers as the nudger's
-- position boxes (from the bottom-left of the screen), so you can read off where to put a frame.
--------------------------------------------------------------------------------
do
	local tip = CreateFrame("Frame", "MANudger_CursorXY", UIParent)
	tip:SetFrameStrata("TOOLTIP")
	tip:SetSize(80, 16)
	tip:EnableMouse(false)
	tip:Hide()
	local bg = tip:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.6)
	local text = tip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("CENTER")
	bg:SetPoint("TOPLEFT", text, "TOPLEFT", -3, 2)
	bg:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 3, -2)
	local lastX, lastY
	tip:SetScript("OnUpdate", function(self)
		if not (MANudger and MANudger:IsShown()) then
			self:Hide()
			return
		end
		local cx, cy = GetCursorPosition()
		local scale = UIParent:GetEffectiveScale()
		local x, y = math.floor(cx / scale + 0.5), math.floor(cy / scale + 0.5)
		if x ~= lastX or y ~= lastY then
			lastX, lastY = x, y
			text:SetFormattedText("%d, %d", x, y)
		end
		-- (just under the cursor's tip)
		local s = self:GetEffectiveScale()
		self:ClearAllPoints()
		self:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx / s, cy / s - 22)
	end)
	local function Watch()
		if not MANudger or MANudger.MACursorXY then return end
		MANudger.MACursorXY = true
		MANudger:HookScript("OnShow", function() tip:Show() end)
		MANudger:HookScript("OnHide", function() tip:Hide() end)
		if MANudger:IsShown() then tip:Show() end
	end
	-- (the nudger is made by the XML, after this file)
	hooksecurefunc(MovAny, "CreateNudgerInfo", Watch)
	Watch()
end
