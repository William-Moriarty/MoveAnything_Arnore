-- Experience bar text: the % of the level done, the XP still to go and / or your rested XP, shown on
-- the bar all the time. Boxes on the Experience Bar's row of the main list; saved in
-- MADB.xpText = { pct, left, rested }.
-- (the bar's own text showing - mouseover, or the game's show-XP-text option: ours goes after it,
-- in the same line)

local MovAny = _G.MovAny
local BAR = "MainStatusTrackingBarContainer"

local function Secret(v)
	return issecretvalue and issecretvalue(v)
end

local function Cfg()
	if type(MADB) ~= "table" then
		return {}
	end
	MADB.xpText = MADB.xpText or {}
	return MADB.xpText
end

local function Number(n)
	if BreakUpLargeNumbers then
		return BreakUpLargeNumbers(n)
	end
	return tostring(n)
end

--------------------------------------------------------------------------------
-- The text on the bar
--------------------------------------------------------------------------------
local holder, text
local ours = ""      -- our part of the text
local base = {}      -- [the game's XP bar] = the game's own text on it
local hooked = {}

local function MaxLevel()
	if IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel() then
		return true
	end
	if IsXPUserDisabled and IsXPUserDisabled() then
		return true
	end
	return false
end

-- The game's XP bar(s) in the container: the ones with its text and its level data.
local function ExpBars(bar)
	local list = {}
	for _, child in ipairs({ bar:GetChildren() }) do
		if child.OverlayFrame and child.OverlayFrame.Text and child.GetLevelData and child.SetBarText then
			list[#list + 1] = child
		end
	end
	return list
end

-- Ours after the game's own text, in the bar's own text line.
local function Compose(child)
	local t = child.OverlayFrame.Text
	local b = base[child]
	if b == nil or Secret(b) then
		return
	end
	if ours ~= "" then
		t:SetText(b ~= "" and (b .. "  |  " .. ours) or ours)
	else
		t:SetText(b)
	end
end

local function Hook(child)
	if hooked[child] then
		return
	end
	hooked[child] = true
	local ok, now = pcall(child.OverlayFrame.Text.GetText, child.OverlayFrame.Text)
	base[child] = (ok and not Secret(now) and now) or ""
	-- (the game writes its text anew on mouseover and as XP changes: ours added back each time)
	hooksecurefunc(child, "SetBarText", function(self, barText)
		base[self] = barText or ""
		Compose(self)
	end)
end

-- Whether the game's own text shows on the bar now (mouseover, or its "show XP text" option).
local function GameTextShown(bar)
	for _, child in ipairs(ExpBars(bar)) do
		local t = child.OverlayFrame.Text
		if child:IsShown() and t:IsShown() then
			return true
		end
	end
	return false
end

local function Update()
	local cfg = Cfg()
	local bar = _G[BAR]
	if not bar then
		return
	end
	local bars = ExpBars(bar)
	for _, child in ipairs(bars) do
		Hook(child)
	end
	ours = ""
	local cur, max = UnitXP("player"), UnitXPMax("player")
	if (cfg.pct or cfg.left or cfg.rested) and not MaxLevel() and not Secret(cur) and not Secret(max)
		and type(cur) == "number" and type(max) == "number" and max > 0 then
		local parts = {}
		if cfg.pct then
			parts[#parts + 1] = string.format("%.1f%%", cur / max * 100)
		end
		if cfg.left then
			parts[#parts + 1] = Number(max - cur) .. " XP to go"
		end
		if cfg.rested then
			local rested = GetXPExhaustion and GetXPExhaustion()
			if type(rested) == "number" and not Secret(rested) and rested > 0 then
				parts[#parts + 1] = string.format("%s rested (%.0f%%)", Number(rested), rested / max * 100)
			else
				parts[#parts + 1] = "not rested"
			end
		end
		ours = table.concat(parts, "  -  ")
	end
	for _, child in ipairs(bars) do
		Compose(child)
	end
	if ours == "" then
		if holder then holder:Hide() end
		return
	end
	-- (the game's text hidden - no mouseover, its option off: ours alone, in the same place)
	if not holder then
		holder = CreateFrame("Frame", "MAXPText", bar)
		holder:SetAllPoints(bar)
		text = holder:CreateFontString(nil, "OVERLAY", _G.TextStatusBarText and "TextStatusBarText" or "GameFontHighlightSmall")
		text:SetPoint("CENTER", holder, "CENTER", 0, 1)
		local since = 1
		holder:SetScript("OnUpdate", function(self, elapsed)
			since = since + elapsed
			if since < 0.1 then
				return
			end
			since = 0
			text:SetShown(not GameTextShown(bar))
		end)
	end
	if holder:GetParent() ~= bar then
		holder:SetParent(bar)
		holder:SetAllPoints(bar)
	end
	holder:SetFrameLevel(bar:GetFrameLevel() + 20)
	text:SetText(ours)
	text:SetShown(not GameTextShown(bar))
	holder:Show()
end
MovAny.UpdateXPText = Update

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "ENABLE_XP_GAIN", "DISABLE_XP_GAIN" }) do
	pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function()
	Update()
end)

--------------------------------------------------------------------------------
-- The boxes on the Experience Bar's row of the main list
--------------------------------------------------------------------------------
local function Box(row, key, label, tip)
	local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	cb:SetSize(18, 18)
	local t = cb.Text or cb.text
	if t then
		t:SetFontObject("GameFontHighlightSmall")
		t:SetText(label)
		t:ClearAllPoints()
		t:SetPoint("LEFT", cb, "RIGHT", 0, 1)
	end

	cb:SetScript("OnClick", function(self)
		Cfg()[key] = self:GetChecked() and true or nil
		Update()
	end)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label, 1, 0.82, 0)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return cb
end

local function Rows()
	local cfg = Cfg()
	local i = 1
	while true do
		local row = _G["MAMove" .. i]
		if not row then
			break
		end
		local mine = row:IsShown() and row.name == BAR
		if mine and not row.maXP then
			row.maXP = {
				Box(row, "pct", "% lvl", "Show how much of the level is done, in %, on the experience bar, all the time."),
				Box(row, "left", "XP left", "Show the XP still to go to the next level on the experience bar, all the time."),
				Box(row, "rested", "Rested", "Show your rested XP on the experience bar, all the time - and what % of the level it covers."),
			}
		end
		if mine then
			-- (left to right after the row's name, each one after the last one's label - spaced by the
			-- labels' own widths, so nothing overlaps)
			local name = _G["MAMove" .. i .. "FrameNameText"]
			local prev, prevLabel
			for _, cb in ipairs(row.maXP) do
				local label = cb.Text or cb.text
				local w = label and math.ceil(label:GetStringWidth()) or 30
				cb:SetHitRectInsets(0, -(w + 2), 0, 0)
				cb:ClearAllPoints()
				if prev then
					cb:SetPoint("LEFT", prevLabel or prev, "RIGHT", 10, -1)
				elseif name then
					cb:SetPoint("LEFT", name, "RIGHT", 12, -1)
				else
					cb:SetPoint("LEFT", row, "LEFT", 110, 0)
				end
				prev, prevLabel = cb, label
			end
		end
		if row.maXP then
			for _, cb in ipairs(row.maXP) do
				cb:SetShown(mine)
				cb:SetFrameLevel(row:GetFrameLevel() + 5)
			end
			if mine then
				row.maXP[1]:SetChecked(cfg.pct and true or false)
				row.maXP[2]:SetChecked(cfg.left and true or false)
				row.maXP[3]:SetChecked(cfg.rested and true or false)
			end
		end
		i = i + 1
	end
end

hooksecurefunc(MovAny, "UpdateGUI", Rows)
