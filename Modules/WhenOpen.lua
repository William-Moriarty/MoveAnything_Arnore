-- When open: while a chosen window is open (the auction house, the bank, the mailbox ...), the frame
-- sits somewhere else - an X / Y of its own - and goes back to where it was when the window closes.
-- Set per frame from the small panel under the nudger's Fade panel; saved with the frame:
--
-- opt.whenOpen = { on, window (a WINDOWS key, or any frame's name), x, y }
--
-- X / Y as the nudger's position boxes: the frame's bottom-left corner, from the bottom-left of the
-- screen. While a mover is on the frame it's left where you move it; in combat a protected frame waits.

local MovAny = _G.MovAny

-- The windows to pick from: [key] = { label, the frame names it goes by (the first that exists) }
local WINDOWS = {
	{ "auction", "Auction House", { "AuctionHouseFrame", "AuctionFrame" } },
	{ "bank", "Bank", { "BankFrame" } },
	{ "guildbank", "Guild Bank", { "GuildBankFrame" } },
	{ "mail", "Mailbox", { "MailFrame" } },
	{ "merchant", "Vendor", { "MerchantFrame" } },
	{ "trade", "Trade", { "TradeFrame" } },
	{ "gossip", "Gossip / quest giver", { "GossipFrame", "QuestFrame" } },
	{ "trainer", "Trainer", { "ClassTrainerFrame" } },
	{ "professions", "Professions", { "ProfessionsFrame", "TradeSkillFrame" } },
	{ "character", "Character", { "CharacterFrame" } },
	{ "spellbook", "Spellbook / talents", { "PlayerSpellsFrame", "SpellBookFrame", "PlayerTalentFrame" } },
	{ "map", "World map / quest log", { "WorldMapFrame" } },
	{ "bags", "Bags", { "ContainerFrameCombinedBags", "ContainerFrame1" } },
	{ "loot", "Loot", { "LootFrame" } },
	{ "collections", "Collections", { "CollectionsJournal" } },
	{ "groupfinder", "Group finder", { "PVEFrame", "LFGParentFrame" } },
	{ "friends", "Social", { "FriendsFrame" } },
	{ "achievements", "Achievements", { "AchievementFrame" } },
	{ "settings", "Game options", { "SettingsPanel" } },
}
local BY_KEY = {}
for _, w in ipairs(WINDOWS) do
	BY_KEY[w[1]] = w
end

local function Secret(v)
	return issecretvalue and issecretvalue(v)
end

local function WindowLabel(key)
	if not key then
		return "Pick a window"
	end
	local w = BY_KEY[key]
	return w and w[2] or key
end

local function WindowOpen(key)
	local w = BY_KEY[key]
	local names = w and w[3] or { key }
	for _, name in ipairs(names) do
		local f = _G[name]
		if type(f) == "table" and f.IsVisible then
			local ok, shown = pcall(f.IsVisible, f)
			if ok and not Secret(shown) and shown then
				return true
			end
		end
	end
	return false
end

-- UIParent units <-> the frame's own (its scale).
local function Ratio(f)
	local ok, s = pcall(f.GetEffectiveScale, f)
	local u = UIParent:GetEffectiveScale()
	if not ok or Secret(s) or not s or s <= 0 or not u or u <= 0 then
		return 1
	end
	return u / s
end

-- Where the frame is now, as X / Y (or nil).
local function Where(f)
	local ok, l, b = pcall(function() return f:GetLeft(), f:GetBottom() end)
	if not ok or Secret(l) or Secret(b) or not l or not b then
		return
	end
	local r = Ratio(f)
	return l / r, b / r
end

--------------------------------------------------------------------------------
-- Moving it, and back
--------------------------------------------------------------------------------
local placed = {} -- [frame] = { points = its own anchors before (when MoveAnything doesn't place it) }

local function Blocked(f)
	return InCombatLockdown() and MovAny:IsProtected(f)
end

local function Place(f, opt, w)
	if Blocked(f) then
		return
	end
	local st = placed[f]
	if not st then
		st = {}
		-- (its own anchors, for the way back when MoveAnything has no position for it)
		local points = {}
		local ok, n = pcall(f.GetNumPoints, f)
		for i = 1, (ok and not Secret(n) and n or 0) do
			local p = { f:GetPoint(i) }
			if Secret(p[1]) or Secret(p[2]) or Secret(p[3]) or Secret(p[4]) or Secret(p[5]) then
				points = nil
				break
			end
			points[i] = p
		end
		st.points = points
		placed[f] = st
	end
	local r = Ratio(f)
	local point = { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", w.x * r, w.y * r }
	MovAny:UnlockPoint(f)
	f:ClearAllPoints()
	if f.MASetPoint then
		f:MASetPoint(unpack(point))
	else
		f:SetPoint(unpack(point))
	end
	MovAny:LockPoint(f, opt, point)
end

local function Unplace(f, fn, opt)
	local st = placed[f]
	if not st or Blocked(f) then
		return
	end
	placed[f] = nil
	MovAny:UnlockPoint(f)
	local e = MovAny.API and MovAny.API:GetElement(fn)
	if opt and opt.pos and e and MovAny.Position then
		-- (MoveAnything's own position for it)
		MovAny.Position:Apply(e, f, opt)
	elseif st.points and #st.points > 0 then
		f:ClearAllPoints()
		for _, p in ipairs(st.points) do
			if f.MASetPoint then
				f:MASetPoint(unpack(p))
			else
				f:SetPoint(unpack(p))
			end
		end
	end
end

local function Rule(opt)
	local w = type(opt) == "table" and opt.whenOpen
	if type(w) == "table" and w.on and w.window and tonumber(w.x) and tonumber(w.y) then
		return w
	end
end

local function Look()
	local data = MovAny.userData
	local seen = {}
	if type(data) == "table" then
		for fn, opt in pairs(data) do
			local w = Rule(opt)
			local f = w and _G[fn]
			if type(f) == "table" and f.SetPoint and f.GetLeft then
				seen[f] = true
				local moving = MovAny.GetMoverByFrameName and MovAny:GetMoverByFrameName(fn)
				if WindowOpen(w.window) and not moving then
					-- (placed, or put back if something moved it since)
					local x, y = Where(f)
					if not placed[f] or (x and (math.abs(x - w.x) > 1 or math.abs(y - w.y) > 1)) then
						Place(f, opt, w)
					end
				elseif placed[f] then
					Unplace(f, fn, opt)
				end
			end
		end
	end
	-- (a rule turned off, or gone with a profile change: back)
	for f in pairs(placed) do
		if not seen[f] then
			local fn = f.GetName and f:GetName()
			Unplace(f, fn, fn and type(data) == "table" and data[fn] or nil)
		end
	end
end

local watcher = CreateFrame("Frame")
local since = 0
watcher:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if since >= 0.2 then
		since = 0
		Look()
	end
end)

-- (a reset takes the rule off with the rest)
MovAny:AddModule("WhenOpen", {
	var = "whenOpen",
	IsValidObject = function(self, o)
		return o.SetPoint
	end,
	Apply = function() end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if readOnly or not opt then
			return
		end
		if f then
			placed[f] = nil
		end
		opt.whenOpen = nil
	end,
})

--------------------------------------------------------------------------------
-- The panel under the nudger's Fade panel
--------------------------------------------------------------------------------
local panel

local function Target()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and not mover.MAE.noMove and f.SetPoint and f.GetName and f:GetName() then
		return mover, f
	end
end

local function Cfg(create)
	local mover, f = Target()
	if not mover then
		return
	end
	local opt = mover.MAE.userData or MovAny:GetUserData(f:GetName(), nil, create)
	if not opt then
		return
	end
	if create and type(opt.whenOpen) ~= "table" then
		local x, y = Where(f)
		opt.whenOpen = { on = false, x = x and math.floor(x + 0.5) or 0, y = y and math.floor(y + 0.5) or 0 }
	end
	return opt.whenOpen, f
end

local function Changed()
	MovAny:UpdateGUIIfShown(true)
	MovAny:NudgerWhenOpenRefresh()
	Look()
end

local function Tip(frame, title, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(title, 1, 0.82, 0)
		GameTooltip:AddLine(text, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Place_Panel()
	if not panel then
		return
	end
	local fade = _G.MANudger_Fade
	panel:ClearAllPoints()
	if fade and fade:IsShown() then
		panel:SetPoint("TOPLEFT", fade, "BOTTOMLEFT", 0, -2)
	else
		panel:SetPoint("TOPLEFT", MANudger, "TOPRIGHT", 2, 0)
	end
end

StaticPopupDialogs["MOVEANYTHING_WHENOPEN_FRAME"] = {
	text = "The name of the window (frame) to watch - /fstack shows a frame's name:",
	button1 = OKAY,
	button2 = CANCEL,
	hasEditBox = true,
	OnAccept = function(self)
		local box = self.editBox or self.EditBox
		local name = box and box:GetText() and box:GetText():gsub("^%s+", ""):gsub("%s+$", "")
		local cfg = Cfg(true)
		if cfg and name and name ~= "" then
			cfg.window = name
			cfg.on = true
			Changed()
		end
	end,
	EditBoxOnEnterPressed = function(self)
		local parent = self:GetParent()
		StaticPopupDialogs["MOVEANYTHING_WHENOPEN_FRAME"].OnAccept(parent)
		parent:Hide()
	end,
	EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

function MovAny:CreateNudgerWhenOpen()
	if panel or not MANudger then
		return
	end
	panel = CreateFrame("Frame", "MANudger_WhenOpen", MANudger, "BackdropTemplate")
	panel:SetSize(146, 84)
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

	-- the switch
	local on = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	on:SetSize(18, 18)
	on:SetPoint("TOPLEFT", 5, -4)
	local text = on.Text or on.text
	if text then
		text:SetFontObject("GameFontNormal")
		text:SetText("When open")
		text:ClearAllPoints()
		text:SetPoint("LEFT", on, "RIGHT", 0, 1)
	end
	on:SetHitRectInsets(0, -70, 0, 0)
	on:SetScript("OnClick", function(self)
		local cfg = Cfg(true)
		if cfg then
			cfg.on = self:GetChecked() and true or false
			Changed()
		end
	end)
	Tip(on, "When open", "While the window picked below is open, this frame moves to the X / Y below - and back when it closes. Saved with the frame.\n\nWhile you're moving the frame (a mover on it) it's left where you put it.")
	panel.on = on

	-- the window
	local dd = MSA_DropDownMenu_Create("MANudger_WhenOpenWindow", panel)
	dd:SetPoint("TOPLEFT", -10, -22)
	MSA_DropDownMenu_SetWidth(dd, 120)
	MSA_DropDownMenu_JustifyText(dd, "LEFT")
	MSA_DropDownMenu_Initialize(dd, function()
		local cfg = Cfg(false)
		local current = cfg and cfg.window
		local function Pick(btn)
			local c = Cfg(true)
			if c then
				c.window = btn.value
				c.on = true
				Changed()
			end
		end
		for _, w in ipairs(WINDOWS) do
			local info = MSA_DropDownMenu_CreateInfo()
			info.text = w[2]
			info.value = w[1]
			info.func = Pick
			info.checked = (current == w[1])
			MSA_DropDownMenu_AddButton(info)
		end
		local info = MSA_DropDownMenu_CreateInfo()
		info.text = (current and not BY_KEY[current]) and ("Other: " .. current) or "Other window..."
		info.checked = (current ~= nil and not BY_KEY[current])
		info.func = function()
			MSA_CloseDropDownMenus()
			local popup = StaticPopup_Show("MOVEANYTHING_WHENOPEN_FRAME")
			local box = popup and (popup.editBox or popup.EditBox)
			if box and current and not BY_KEY[current] then
				box:SetText(current)
			end
		end
		MSA_DropDownMenu_AddButton(info)
	end)
	panel.dd = dd

	-- X / Y
	local function Box(label, key, anchor, dx)
		local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("LEFT", anchor, "RIGHT", dx, 0)
		fs:SetText(label)
		local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
		box:SetSize(38, 14)
		box:SetPoint("LEFT", fs, "RIGHT", 5, 0)
		box:SetAutoFocus(false)
		box:SetFontObject("GameFontHighlightSmall")
		box:SetJustifyH("CENTER")
		box:SetMaxLetters(6)
		local function Commit(self)
			if self.escaped then
				self.escaped = nil
				return MovAny:NudgerWhenOpenRefresh()
			end
			local v = tonumber(self:GetText())
			local cfg = Cfg(true)
			if v and cfg then
				cfg[key] = v
				Changed()
			else
				MovAny:NudgerWhenOpenRefresh()
			end
		end
		box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		box:SetScript("OnEditFocusLost", Commit)
		box:SetScript("OnEscapePressed", function(self)
			self.escaped = true
			self:ClearFocus()
		end)
		box:SetScript("OnTabPressed", function(self)
			local other = self == panel.x and panel.y or panel.x
			other:SetFocus()
		end)
		Tip(box, label .. " while the window is open",
			"Where the frame goes while the window is open: its bottom-left corner, from the bottom-left of the screen (as the nudger's own X / Y).")
		return box
	end
	local anchor = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	anchor:SetPoint("TOPLEFT", 4, -62)
	anchor:SetText("")
	anchor:SetWidth(1)
	panel.x = Box("X", "x", anchor, 4)
	panel.y = Box("Y", "y", panel.x, 6)

	-- "Here": the frame's spot right now
	local here = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	here:SetSize(26, 18)
	here:SetPoint("LEFT", panel.y, "RIGHT", 4, 0)
	here:SetText("<")
	here:SetScript("OnClick", function()
		local cfg, f = Cfg(true)
		-- (both of Where's values: "f and Where(f)" would keep only the first)
		local x, y
		if f then x, y = Where(f) end
		if cfg and x and y then
			cfg.x, cfg.y = math.floor(x + 0.5), math.floor(y + 0.5)
			Changed()
		end
	end)
	Tip(here, "Where it is now", "X / Y set to where the frame is right now.\n\nTo pick a spot: move the frame there, click this, then put it back (the nudger's undo or reset) - or type the numbers.")

	panel.controls = { panel.x, panel.y, here, dd }
	Place_Panel()
end

function MovAny:NudgerWhenOpenRefresh()
	if not panel then
		return
	end
	Place_Panel()
	local mover = Target()
	if not mover or #(self.movers or {}) == 0 then
		panel:Hide()
		return
	end
	panel:Show()
	local cfg = Cfg(false)
	panel.on:SetChecked(cfg and cfg.on and true or false)
	MSA_DropDownMenu_SetText(panel.dd, WindowLabel(cfg and cfg.window))
	for _, box in ipairs({ panel.x, panel.y }) do
		if not box:HasFocus() then
			local v = cfg and cfg[box == panel.x and "x" or "y"]
			box:SetText(v and tostring(v) or "")
		end
	end
	local enabled = cfg and cfg.on
	for _, c in ipairs(panel.controls) do
		c:SetAlpha(enabled and 1 or 0.5)
	end
end

-- (made with the Fade panel, refreshed with the nudger)
if MovAny.CreateNudgerFade then
	hooksecurefunc(MovAny, "CreateNudgerFade", function() MovAny:CreateNudgerWhenOpen() end)
end
hooksecurefunc(MovAny, "NudgerFrameRefresh", function() MovAny:NudgerWhenOpenRefresh() end)
if MovAny.NudgerFadeRefresh then
	hooksecurefunc(MovAny, "NudgerFadeRefresh", Place_Panel)
end
