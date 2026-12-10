-- Your own right-click menu (the one on the player frame) without the player frame:
--
--   * Shift + right-click the Personal Resource Display opens it. The display sits in the middle of
--     the screen, so it only takes the mouse while Shift is held - right-dragging the camera over it
--     still works. (An addon opens this one, so the game may refuse a protected entry in it, such as
--     Set Focus.)
--   * /click MAPlayerMenuButton RightButton (in a macro, or bound to a key) opens it from anywhere,
--     the same way the player frame does - everything in it works. LeftButton targets yourself.
--
-- Option: MADB.prdMenu (on unless false); /maprdmenu switches the Shift + right-click on or off.

local _G = _G

-- The secure button macros click (as the player frame's own click: unit "player").
local menuButton = CreateFrame("Button", "MAPlayerMenuButton", UIParent, "SecureActionButtonTemplate")
menuButton:SetSize(1, 1)
menuButton:SetPoint("CENTER")
menuButton:EnableMouse(false)
menuButton:SetAttribute("unit", "player")
menuButton:SetAttribute("type1", "target")
menuButton:SetAttribute("type2", "togglemenu")
-- (the secure template acts once a click, on the press or the release as the game is set to)
menuButton:RegisterForClicks("AnyUp", "AnyDown")

local function Enabled()
	return not (MADB and MADB.prdMenu == false)
end

local overlay

local function Sync()
	if overlay then
		overlay:EnableMouse(Enabled() and IsShiftKeyDown() and true or false)
	end
end

local function OpenMenu(owner)
	if not UnitPopup_OpenMenu then
		return
	end
	pcall(UnitPopup_OpenMenu, "SELF", { ownerFrame = owner, unit = "player" })
end

local function Make()
	local prd = _G.PersonalResourceDisplayFrame
	if overlay or not prd then
		return
	end
	-- (a plain button on the display - not a secure one, which would make Blizzard's frame protected)
	overlay = CreateFrame("Button", "MAPersonalResourceMenu", prd)
	overlay:SetAllPoints(prd)
	overlay:SetFrameLevel(prd:GetFrameLevel() + 20)
	overlay:RegisterForClicks("RightButtonUp")
	overlay:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			OpenMenu(self)
		end
	end)
	overlay:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Your menu", 1, 0.82, 0)
		GameTooltip:AddLine("Shift + right-click: your right-click menu, as on the player frame.", 1, 1, 1, true)
		GameTooltip:AddLine("Everything in it, from anywhere: a macro with /click MAPlayerMenuButton RightButton", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	overlay:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Sync()
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ADDON_LOADED", "MODIFIER_STATE_CHANGED" }) do
	events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event)
	if event ~= "MODIFIER_STATE_CHANGED" then
		Make()
	end
	Sync()
end)

SLASH_MAPRDMENU1 = "/maprdmenu"
SlashCmdList["MAPRDMENU"] = function()
	MADB = MADB or {}
	MADB.prdMenu = not Enabled()
	Sync()
	print("|cff50c0ffMoveAnything|r: Shift + right-click on the Personal Resource Display for your menu is "
		.. (MADB.prdMenu and "on" or "off") .. ".")
end
