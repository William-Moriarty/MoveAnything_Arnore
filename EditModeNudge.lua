-- Edit Mode fine-tuning: while Edit Mode is open, selecting one of its frames (action bars, unit
-- frames, the minimap...) brings up a small nudger beside it - finer steps than Edit Mode's own
-- arrow keys, centring, and the alignment guides (the ruler lines from Guides.lua).
--
-- Edit Mode's own frames are NOT moved from here: an addon calling Edit Mode's move (BreakFrameSnap,
-- OnSystemSettingChange, BreakFromFrameManager...) writes the new place into Edit Mode's layout as
-- addon code, and from then on everything Edit Mode updates from that layout (buffs, party frames,
-- action bars) runs tainted and fails on the game's secret values. For those frames the panel shows
-- the place, the guides and a reminder to use Edit Mode's own arrow keys; the nudge and centre
-- buttons are only for other addons' frames (MoveAnything_OpenNudger), which save their own place.
-- Whichever moved a frame last wins: a frame moved here (or by Edit Mode itself) that MoveAnything had
-- moved before is Edit Mode's from then on - MoveAnything lets go of its saved place for it.
-- Moving it with MoveAnything again makes it MoveAnything's again.
--
-- Option: MADB.editModeNudger (on unless set to false); /maeditnudge turns it on or off.

local _G = _G
local MovAny = _G.MovAny

local panel, current
-- (another addon's frame, opened with MoveAnything_OpenNudger: its own move and save, not Edit Mode's)
local external

local function Enabled()
	return not (MADB and MADB.editModeNudger == false)
end

-- (the frame Edit Mode has selected, if it can be moved now)
local function Movable(frame)
	if external and frame == external.frame then return true end
	return frame and frame.CanBeMoved and frame:CanBeMoved() and not InCombatLockdown()
end

-- Moves the selected frame by dx, dy (Edit Mode's units, as its arrow keys) the way its arrow keys do.
-- (another addon's frame: dx, dy in UIParent's units, handed to its own move)
local function Nudge(dx, dy)
	local f = current
	if not Movable(f) then return end
	-- (only another addon's frame: Edit Mode's own would be tainted by it - see the top)
	if not (external and f == external.frame) then return end
	pcall(external.move, dx, dy)
	panel:Sync()
end

-- The step a click makes: Shift 10, Alt 0.1, right-click 50 (shift-right-click 250).
local function Step(button)
	if button == "RightButton" then return IsShiftKeyDown() and 250 or 50 end
	if IsShiftKeyDown() then return 10 end
	if IsAltKeyDown() then return 0.1 end
	return 1
end

-- Centres the frame across (horizontal) or up and down the screen.
local function Centre(horizontal)
	local f = current
	if not Movable(f) then return end
	local fx, fy = f:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if not (fx and ux) then return end
	if external and f == external.frame then
		-- (in UIParent's units)
		local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
		if horizontal then Nudge(ux - fx * s, 0) else Nudge(0, uy - fy * s) end
		return
	end
	local k = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
	if horizontal then
		Nudge(ux * k - fx, 0)
	else
		Nudge(0, uy * k - fy)
	end
end

local function Button(label, w, onClick, tip)
	local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(label)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(tip, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local ARROW_TIP = "\n\nClick: 1. Shift: 10. Alt: 0.1.\nRight-click: 50. Shift-right-click: 250.\n\n"
	.. "(The frame's own addon saves the place.)"

local function GuideToggle(vertical)
	local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetSize(22, 22)
	b.line = b:CreateTexture(nil, "OVERLAY")
	b.line:SetColorTexture(0.1, 1, 0.1, 0.85)
	if vertical then b.line:SetSize(2, 12) else b.line:SetSize(12, 2) end
	b.line:SetPoint("CENTER")
	b:SetScript("OnClick", function()
		local v, h = MovAny:GuidesShown(true), MovAny:GuidesShown(false)
		if vertical then v = not v else h = not h end
		MovAny:SetGuides(v, h)
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(vertical and "Vertical guide" or "Horizontal guide", 1, 1, 1)
		GameTooltip:AddLine("The green " .. (vertical and "up-and-down" or "side-to-side") .. " line across the screen, "
			.. "for lining frames up. Drag the line to move it; right-click it to put it back in the middle.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function Build()
	if panel then return panel end
	panel = CreateFrame("Frame", "MAEditModeNudger", UIParent, "BackdropTemplate")
	panel:SetSize(186, 136)
	panel:SetFrameStrata("DIALOG")
	panel:SetFrameLevel(500)
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self.moved = true
	end)
	panel:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	panel:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
	panel:SetBackdropBorderColor(0.3, 0.65, 1, 1)
	panel:Hide()

	panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.title:SetPoint("TOP", 0, -8)
	panel.title:SetPoint("LEFT", 8, 0)
	panel.title:SetPoint("RIGHT", -8, 0)
	panel.title:SetWordWrap(false)

	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetSize(20, 20)
	close:SetPoint("TOPRIGHT", 1, 1)
	close:SetScript("OnClick", function() panel:Hide() end)

	local up = Button("^", 26, function(_, b) Nudge(0, Step(b)) end, "Nudge up" .. ARROW_TIP)
	up:SetPoint("TOP", panel, "TOP", 0, -26)
	local down = Button("v", 26, function(_, b) Nudge(0, -Step(b)) end, "Nudge down" .. ARROW_TIP)
	down:SetPoint("TOP", up, "BOTTOM", 0, -24)
	local left = Button("<", 26, function(_, b) Nudge(-Step(b), 0) end, "Nudge left" .. ARROW_TIP)
	left:SetPoint("RIGHT", up, "BOTTOMLEFT", -2, -12)
	local right = Button(">", 26, function(_, b) Nudge(Step(b), 0) end, "Nudge right" .. ARROW_TIP)
	right:SetPoint("LEFT", up, "BOTTOMRIGHT", 2, -12)

	local ch = Button("CH", 30, function() Centre(true) end, "Centre horizontally: left to right on the screen")
	ch:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -26)
	local cv = Button("CV", 30, function() Centre(false) end, "Centre vertically: top to bottom on the screen")
	cv:SetPoint("TOP", ch, "BOTTOM", 0, -2)
	-- (moving buttons: other addons' frames only)
	panel.moveButtons = { up, down, left, right, ch, cv }
	-- (Edit Mode's own frames: how to move them instead)
	panel.keysHint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.keysHint:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -30)
	panel.keysHint:SetPoint("RIGHT", panel, "RIGHT", -38, 0)
	panel.keysHint:SetJustifyH("LEFT")
	panel.keysHint:SetSpacing(2)
	panel.keysHint:SetText("Move it with Edit Mode's arrow keys\n(Shift: 10 at a time) or drag it.")

	panel.guideV = GuideToggle(true)
	panel.guideV:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -26)
	panel.guideH = GuideToggle(false)
	panel.guideH:SetPoint("TOP", panel.guideV, "BOTTOM", 0, -2)

	panel.pos = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.pos:SetPoint("TOP", down, "BOTTOM", 0, -8)
	panel.pos:SetPoint("LEFT", panel, "LEFT", 8, 0)
	panel.pos:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
	panel.hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.hint:SetPoint("BOTTOM", 0, 8)
	panel.hint:SetText("Saved with Edit Mode's layout")

	-- (a frame placed by secure or secret anchors gives secret numbers: not to be done sums on)
	local function Plain(v)
		if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
		return v
	end
	panel.Plain = Plain
	function panel:Sync()
		local f = current
		if not f then return end
		local name
		local own = external and f == external.frame
		if own then
			name = external.name or f:GetName() or "Frame"
			self.hint:SetText(external.hint or "Saved by its own addon")
		else
			name = f.GetSystemName and f:GetSystemName() or f:GetName() or "Frame"
			self.hint:SetText("Click Save in Edit Mode to keep it")
		end
		for _, b in ipairs(self.moveButtons) do b:SetShown(own and true or false) end
		self.keysHint:SetShown(not own)
		self.title:SetText(name)
		local l, t = Plain(f:GetLeft()), Plain(f:GetTop())
		local es = Plain(f:GetEffectiveScale())
		if l and t and es then
			local k = es / UIParent:GetEffectiveScale()
			self.pos:SetFormattedText("Left %.1f   Top %.1f", l * k, t * k - UIParent:GetHeight())
		else
			self.pos:SetText("")
		end
		local on = MovAny.GuidesShown and MADB and MADB.showGuides
		for _, b in ipairs({ { self.guideV, true }, { self.guideH, false } }) do
			local shown = on and MovAny:GuidesShown(b[2])
			b[1].line:SetAlpha(shown and 1 or 0.25)
			if shown then b[1]:LockHighlight() else b[1]:UnlockHighlight() end
		end
	end
	-- (the position follows a drag with the mouse too)
	local since = 0
	panel:SetScript("OnUpdate", function(self, elapsed)
		since = since + elapsed
		if since < 0.15 then return end
		since = 0
		if external and current == external.frame then
			local ok, on = pcall(external.active)
			if not (ok and on) then
				external, current = nil, nil
				self:Hide()
				return
			end
		elseif not (current and current.isSelected and EditModeManagerFrame:IsShown()) then
			self:Hide()
			return
		end
		self:Sync()
	end)
	return panel
end

local function Place()
	if panel.moved then return end
	panel:ClearAllPoints()
	local dialog = EditModeSystemSettingsDialog
	if external and current == external.frame then
		-- (under the frame; above it if it's low on the screen)
		local f = current
		local b, es = panel.Plain(f:GetBottom()), panel.Plain(f:GetEffectiveScale())
		if b and es and b * es / UIParent:GetEffectiveScale() < 160 then
			panel:SetPoint("BOTTOM", f, "TOP", 0, 24)
		else
			panel:SetPoint("TOP", f, "BOTTOM", 0, -8)
		end
	elseif dialog and dialog:IsShown() then
		panel:SetPoint("TOPLEFT", dialog, "BOTTOMLEFT", 0, -4)
	else
		panel:SetPoint("TOP", UIParent, "TOP", 0, -120)
	end
end

local function OnSelect(frame)
	if not Enabled() or not (frame and frame.isSelected) then return end
	external = nil
	current = frame
	Build()
	Place()
	panel:Show()
	panel:Sync()
end

local function OnClear()
	-- (Edit Mode's selection going leaves another addon's frame open; Edit Mode closing doesn't)
	if external and current == external.frame and EditModeManagerFrame:IsShown() then return end
	external = nil
	current = nil
	if panel then panel:Hide() end
end

-- For other addons: this nudger for a frame of their own, whose place they keep themselves (not
-- MoveAnything's, not Edit Mode's). Returns true if it opened (false while the nudger is off).
--   opts.move(dx, dy)  move the frame by dx, dy (UIParent's units) and save it - required
--   opts.name          the title (else the frame's name)
--   opts.hint          the line at the foot (else "Saved by its own addon")
--   opts.active()      still to show? (else: while the frame is shown)
function MoveAnything_OpenNudger(frame, opts)
	if not (Enabled() and frame and type(opts) == "table" and type(opts.move) == "function") then return false end
	local active = opts.active
	if type(active) ~= "function" then active = function() return frame:IsShown() end end
	external = { frame = frame, move = opts.move, name = opts.name, hint = opts.hint, active = active }
	current = frame
	Build()
	Place()
	panel:Show()
	panel:Sync()
	return true
end

local function Hook()
	if not EditModeManagerFrame or MovAny.editModeNudgeHooked then return end
	MovAny.editModeNudgeHooked = true
	hooksecurefunc(EditModeManagerFrame, "SelectSystem", function(_, frame)
		-- (a frame left unmovable - by an older MoveAnything reset - can't be dragged by Edit Mode:
		-- movable again as it's picked, before the drag starts)
		if frame and frame.SetMovable and not InCombatLockdown() and not MA_Q(frame, "IsMovable", true) then
			pcall(frame.SetMovable, frame, true)
		end
		OnSelect(frame)
	end)
	hooksecurefunc(EditModeManagerFrame, "ClearSelectedSystem", OnClear)
	-- (dragged or moved with Edit Mode's arrow keys - no SetPoint of its own needed: MoveAnything lets
	-- go of it too, so a later SetPoint doesn't snap it back)
	if EditModeManagerFrame.OnSystemPositionChange then
		hooksecurefunc(EditModeManagerFrame, "OnSystemPositionChange", function(_, frame)
			if MovAny:EditModeMoving(frame) then MovAny:ReleaseToEditMode(frame) end
		end)
	end
	EditModeManagerFrame:HookScript("OnHide", OnClear)
end

-- (the guides' own toggles change: ours follow)
if MovAny.UpdateGuides then
	hooksecurefunc(MovAny, "UpdateGuides", function() if panel and panel:IsShown() then panel:Sync() end end)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", Hook)

SLASH_MAEDITNUDGE1 = "/maeditnudge"
SlashCmdList.MAEDITNUDGE = function()
	MADB.editModeNudger = (MADB.editModeNudger == false) and nil or false
	if not Enabled() then OnClear() end
	print("|cff33ff99MoveAnything|r: Edit Mode nudger " .. (Enabled() and "on" or "off") .. ".")
end
