-- Alignment guides: a green horizontal and a green vertical line across the whole screen, for lining
-- frames up. Drag a line to move it (the vertical one moves sideways, the horizontal one up and down);
-- right-click a line to put it back in the middle. Option: "Show alignment guides" (MADB.showGuides),
-- or /maguides. Positions are kept in MADB.guideX / MADB.guideY (offsets from the screen centre).
-- The nudger has a small toggle for each line (MADB.guideOffV / guideOffH: that one hidden while
-- the guides are on).

local _G = _G

local MovAny = _G.MovAny

local GRAB = 9              -- the strip either side of a line that can be grabbed
local COLOR = { 0.1, 1, 0.1, 0.85 }

local guides = {}

-- Offset of the line from the centre of the screen, in UIParent units.
local function Offset(vertical)
	return (vertical and MADB.guideX or MADB.guideY) or 0
end

local function Place(g)
	g:ClearAllPoints()
	if g.vertical then
		g:SetPoint("TOP", UIParent, "TOP", Offset(true), 0)
		g:SetPoint("BOTTOM", UIParent, "BOTTOM", Offset(true), 0)
	else
		g:SetPoint("LEFT", UIParent, "LEFT", 0, Offset(false))
		g:SetPoint("RIGHT", UIParent, "RIGHT", 0, Offset(false))
	end
	g.label:SetText(string.format("%s %d", g.vertical and "x" or "y", Offset(g.vertical)))
end

-- Cursor offset from the screen centre, along the line's axis.
local function CursorOffset(vertical)
	local x, y = GetCursorPosition()
	local s = UIParent:GetEffectiveScale()
	if vertical then
		return math.floor(x / s - UIParent:GetWidth() / 2 + 0.5)
	end
	return math.floor(y / s - UIParent:GetHeight() / 2 + 0.5)
end

local function OnUpdate(g)
	local v = CursorOffset(g.vertical)
	if g.vertical then
		MADB.guideX = v
	else
		MADB.guideY = v
	end
	Place(g)
end

local function NewGuide(vertical)
	local g = CreateFrame("Frame", vertical and "MAGuideVertical" or "MAGuideHorizontal", UIParent)
	g.vertical = vertical
	g:SetFrameStrata("FULLSCREEN_DIALOG")
	g:EnableMouse(true)
	if vertical then
		g:SetWidth(GRAB)
	else
		g:SetHeight(GRAB)
	end
	local line = g:CreateTexture(nil, "OVERLAY")
	line:SetColorTexture(unpack(COLOR))
	if vertical then
		line:SetPoint("TOP")
		line:SetPoint("BOTTOM")
		line:SetWidth(1)
	else
		line:SetPoint("LEFT")
		line:SetPoint("RIGHT")
		line:SetHeight(1)
	end
	-- (the grab strip lights up a little under the mouse)
	local hover = g:CreateTexture(nil, "BACKGROUND")
	hover:SetAllPoints()
	hover:SetColorTexture(0.1, 1, 0.1, 0.15)
	hover:Hide()
	g:SetScript("OnEnter", function()
		hover:Show()
		GameTooltip:SetOwner(g, "ANCHOR_CURSOR")
		GameTooltip:SetText(vertical and "Vertical guide" or "Horizontal guide")
		GameTooltip:AddLine("Drag to move. Right-click: back to the middle.", 1, 1, 1)
		GameTooltip:Show()
	end)
	g:SetScript("OnLeave", function()
		hover:Hide()
		GameTooltip:Hide()
	end)
	g.label = g:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
	if vertical then
		g.label:SetPoint("TOPLEFT", g, "TOP", 4, -40)
	else
		g.label:SetPoint("BOTTOMLEFT", g, "LEFT", 40, 4)
	end
	g:SetScript("OnMouseDown", function(self, button)
		if button == "LeftButton" then
			self:SetScript("OnUpdate", OnUpdate)
		end
	end)
	g:SetScript("OnMouseUp", function(self, button)
		self:SetScript("OnUpdate", nil)
		if button == "RightButton" then
			if self.vertical then
				MADB.guideX = nil
			else
				MADB.guideY = nil
			end
			Place(self)
		end
	end)
	g:Hide()
	return g
end

local toggles = {}

-- Whether a line is shown.
local function Shown(vertical)
	if not MADB.showGuides then return false end
	if vertical then return not MADB.guideOffV end
	return not MADB.guideOffH
end

-- Whether that line shows (for the Edit Mode nudger's toggles).
function MovAny:GuidesShown(vertical)
	return Shown(vertical) and true or false
end

-- Shows just these lines (both off: the guides option goes off).
function MovAny:SetGuides(vertical, horizontal)
	MADB.showGuides = (vertical or horizontal) or nil
	MADB.guideOffV = (MADB.showGuides and not vertical) or nil
	MADB.guideOffH = (MADB.showGuides and not horizontal) or nil
	self:UpdateGuides()
end

-- The nudger's two toggles: a small button with a green line across it, bright while that line shows.
local function NewToggle(vertical)
	local b = CreateFrame("Button", vertical and "MANudger_GuideV" or "MANudger_GuideH", MANudger, "UIPanelButtonTemplate")
	b:SetSize(18, 18)
	b.line = b:CreateTexture(nil, "OVERLAY")
	b.line:SetColorTexture(unpack(COLOR))
	if vertical then
		b.line:SetSize(2, 10)
	else
		b.line:SetSize(10, 2)
	end
	b.line:SetPoint("CENTER")
	b:SetScript("OnClick", function()
		local v, h = Shown(true), Shown(false)
		if vertical then v = not v else h = not h end
		MovAny:SetGuides(v, h)
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(vertical and "Vertical guide" or "Horizontal guide")
		GameTooltip:AddLine("Show or hide the green " .. (vertical and "up-and-down" or "side-to-side")
			.. " line for lining frames up. Drag the line to move it; right-click it to put it back in the middle.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function UpdateToggles()
	if not MANudger then return end
	if not toggles[1] then
		toggles[1] = NewToggle(true)
		toggles[2] = NewToggle(false)
		toggles[1]:SetPoint("TOPLEFT", MANudger, "TOPLEFT", 7, -25)
		toggles[2]:SetPoint("LEFT", toggles[1], "RIGHT", 2, 0)
	end
	for i, b in ipairs(toggles) do
		local on = Shown(i == 1)
		b.line:SetAlpha(on and 1 or 0.25)
		if on then b:LockHighlight() else b:UnlockHighlight() end
	end
end

function MovAny:UpdateGuides()
	-- (the option going off forgets which single line was hidden: next time both show)
	if not MADB.showGuides then
		MADB.guideOffV, MADB.guideOffH = nil, nil
	end
	local show = MADB.showGuides and true or false
	-- (the MG box in the main window and the options box stay in step)
	if MAOptionsToggleGuides then
		MAOptionsToggleGuides:SetChecked(show)
	end
	if MAOptShowGuides then
		MAOptShowGuides:SetChecked(show)
	end
	-- (the GV / GH boxes in the main window: each line on its own)
	if MAOptionsToggleGuideV then
		MAOptionsToggleGuideV:SetChecked(Shown(true))
		MAOptionsToggleGuideH:SetChecked(Shown(false))
	end
	if show and not guides[1] then
		guides[1] = NewGuide(true)
		guides[2] = NewGuide(false)
	end
	for _, g in ipairs(guides) do
		local on = show and Shown(g.vertical)
		if on then
			Place(g)
		end
		g:SetShown(on)
	end
	UpdateToggles()
end

-- The GV and GH boxes in the main window (after FA): the vertical and the horizontal guide, each on
-- its own - as the nudger's two small toggles.
local function CreateGuideBoxes()
	if MAOptionsToggleGuideV or not MAOptions then
		return
	end
	local prev = MAOptionsToggleFades or MAOptionsToggleGrid or MAOptionsToggleFrameStack or MAOptionsToggleGuides
	for _, vertical in ipairs({ true, false }) do
		local b = CreateFrame("CheckButton", vertical and "MAOptionsToggleGuideV" or "MAOptionsToggleGuideH", MAOptions, "MACheckButtonTemplate")
		b:SetSize(20, 20)
		b:SetPoint("TOPLEFT", prev, "TOPRIGHT", 15, 0)
		local text = b.Text or _G[b:GetName() .. "Text"]
		if text then text:SetText(vertical and "GV" or "GH") end
		b.alwaysShowTooltip = true
		b.tooltipText = (vertical and "Vertical guide" or "Horizontal guide") .. "\n\nShow or hide the green "
			.. (vertical and "up-and-down" or "side-to-side")
			.. " line for lining frames up. Drag the line to move it; right-click it to put it back in the middle."
		b:SetScript("OnShow", function(self) self:SetChecked(Shown(vertical)) end)
		b:SetScript("OnClick", function(self)
			local v, h = Shown(true), Shown(false)
			if vertical then v = self:GetChecked() and true or false else h = self:GetChecked() and true or false end
			MovAny:SetGuides(v, h)
		end)
		prev = b
	end
	MovAny:UpdateGuides()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("UI_SCALE_CHANGED")
loader:RegisterEvent("DISPLAY_SIZE_CHANGED")
loader:SetScript("OnEvent", function(_, event)
	MovAny:UpdateGuides()
	if event == "PLAYER_LOGIN" then
		-- (after the FA box, made a frame after login too)
		C_Timer.After(0, function() C_Timer.After(0, CreateGuideBoxes) end)
	end
end)

SLASH_MAGUIDES1 = "/maguides"
SlashCmdList.MAGUIDES = function()
	MADB.showGuides = not MADB.showGuides or nil
	MovAny:UpdateGuides()
	if MAOptShowGuides then
		MAOptShowGuides:SetChecked(MADB.showGuides)
	end
	if MAOptionsToggleGuides then
		MAOptionsToggleGuides:SetChecked(MADB.showGuides)
	end
end

-- The grid: lines across the whole screen every MADB.gridSize pixels (default 32), out from the
-- middle, the two through the middle brighter. Behind every window, and it takes no clicks.
-- The GR box in the main window shows it (right-click it: the next size); /magrid [size].
local GRID_SIZES = { 16, 24, 32, 48, 64 }
local grid
local gridLines = {}

local function GridSize()
	local s = tonumber(MADB.gridSize) or 32
	return math.max(8, math.min(256, s))
end

local function DrawGrid()
	if not grid then
		grid = CreateFrame("Frame", "MAGrid", UIParent)
		grid:SetAllPoints(UIParent)
		grid:SetFrameStrata("BACKGROUND")
		grid:SetFrameLevel(0)
		grid:EnableMouse(false)
	end
	for _, t in ipairs(gridLines) do t:Hide() end
	local size = GridSize()
	local w, h = UIParent:GetWidth(), UIParent:GetHeight()
	local n = 0
	local function Line(vertical, offset)
		n = n + 1
		local t = gridLines[n]
		if not t then
			t = grid:CreateTexture(nil, "BACKGROUND")
			gridLines[n] = t
		end
		t:ClearAllPoints()
		if offset == 0 then
			t:SetColorTexture(1, 0.2, 0.2, 0.6)
		else
			t:SetColorTexture(0, 0, 0, 0.45)
		end
		if vertical then
			t:SetWidth(1)
			t:SetPoint("TOP", grid, "TOP", offset, 0)
			t:SetPoint("BOTTOM", grid, "BOTTOM", offset, 0)
		else
			t:SetHeight(1)
			t:SetPoint("LEFT", grid, "LEFT", 0, offset)
			t:SetPoint("RIGHT", grid, "RIGHT", 0, offset)
		end
		t:Show()
	end
	for i = 0, math.floor(w / 2 / size) do
		Line(true, i * size)
		if i > 0 then Line(true, -i * size) end
	end
	for i = 0, math.floor(h / 2 / size) do
		Line(false, i * size)
		if i > 0 then Line(false, -i * size) end
	end
end

function MovAny:UpdateGrid()
	local show = MADB.showGrid and true or false
	if MAOptionsToggleGrid then
		MAOptionsToggleGrid:SetChecked(show)
		MAOptionsToggleGrid.tooltipText = "Grid\n\nLines across the screen every " .. GridSize()
			.. " pixels, for lining frames up.\n\nRight-click: the next size (16, 24, 32, 48, 64). /magrid <size> for any other."
	end
	if show then
		DrawGrid()
		grid:Show()
	elseif grid then
		grid:Hide()
	end
end

-- The GR box in the main window, after FS.
local function CreateGridToggle()
	if MAOptionsToggleGrid or not MAOptions then
		return
	end
	local b = CreateFrame("CheckButton", "MAOptionsToggleGrid", MAOptions, "MACheckButtonTemplate")
	b:SetSize(20, 20)
	local anchor = MAOptionsToggleFrameStack or MAOptionsToggleGuides
	b:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 15, 0)
	local text = b.Text or _G[b:GetName() .. "Text"]
	if text then text:SetText("GR") end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnShow", function(self) self:SetChecked(MADB.showGrid) end)
	b:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			local size, nextSize = GridSize(), GRID_SIZES[1]
			for _, s in ipairs(GRID_SIZES) do
				if s > size then nextSize = s break end
			end
			MADB.gridSize = nextSize
			MADB.showGrid = true
			print("|cffffd100MoveAnything|r: grid every " .. nextSize .. " pixels.")
		else
			MADB.showGrid = self:GetChecked() or nil
		end
		MovAny:UpdateGrid()
		if GameTooltip:IsOwned(self) then MovAny_TooltipShow(self) end
	end)
	MovAny:UpdateGrid()
end

local gridLoader = CreateFrame("Frame")
gridLoader:RegisterEvent("PLAYER_LOGIN")
gridLoader:RegisterEvent("UI_SCALE_CHANGED")
gridLoader:RegisterEvent("DISPLAY_SIZE_CHANGED")
gridLoader:SetScript("OnEvent", function()
	CreateGridToggle()
	MovAny:UpdateGrid()
end)

SLASH_MAGRID1 = "/magrid"
SlashCmdList.MAGRID = function(msg)
	local size = tonumber(msg and msg:match("%d+"))
	if size then
		MADB.gridSize = math.max(8, math.min(256, size))
		MADB.showGrid = true
	else
		MADB.showGrid = not MADB.showGrid or nil
	end
	MovAny:UpdateGrid()
end
