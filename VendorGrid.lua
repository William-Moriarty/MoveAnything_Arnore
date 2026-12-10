-- Vendor grid: the vendor window (MerchantFrame) shows columns x rows items a page instead of the
-- game's 2 x 5, and grows to fit them. The buyback page uses the same grid. The buyback slot at the
-- bottom (the last item you sold) stays where it is - at the window's bottom - with the repair, sell
-- junk and money boxes.
-- Set on the Merchant row of the main list (Cols / Rows; empty: the game's own), or
-- /mavendor <cols> <rows>, /mavendor off. Saved in MADB.vendorGrid = { cols, rows }.

local MovAny = _G.MovAny

local GAME_COLS, GAME_ROWS = 2, 5
local GAME_W, GAME_H = 336, 444
local ITEM_W, ITEM_H = 153, 44
local GAP_X, GAP_Y = 12, 8
local LEFT, TOP = 11, 69
local BOTTOM_AREA = 123   -- below the last row: page text, buyback slot, buttons, money
local BUYBACK_MAX = 12    -- the server keeps 12 sold items
-- (the buyback slot's top-left, and the next-page button's centre, from the window's bottom-RIGHT
-- corner - where the game has them in its own width - so they stay at the right in a wider window)
local BUYBACK_SLOT_X, BUYBACK_SLOT_Y = GAME_W - 206, 70
local NEXT_X, NEXT_Y = GAME_W - 310, 96

local function Cfg()
	if type(MADB) ~= "table" then
		return nil
	end
	local c = MADB.vendorGrid
	if type(c) ~= "table" then
		return nil
	end
	return c
end

-- columns, rows - nil: the game's own grid
local function Grid()
	local c = Cfg()
	local cols, rows = c and tonumber(c.cols), c and tonumber(c.rows)
	if not cols and not rows then
		return nil
	end
	cols = math.max(1, math.min(8, math.floor(cols or GAME_COLS)))
	rows = math.max(1, math.min(12, math.floor(rows or GAME_ROWS)))
	if cols == GAME_COLS and rows == GAME_ROWS then
		return nil
	end
	return cols, rows
end

local function Slot(i)
	local s = _G["MerchantItem" .. i]
	if not s and MerchantFrame then
		s = CreateFrame("Frame", "MerchantItem" .. i, MerchantFrame, "MerchantItemTemplate")
	end
	return s
end

local made = 12   -- slots that exist (the game makes 12)
local custom = false

-- (the game fills slots 1 to MERCHANT_ITEMS_PER_PAGE by name: they must all exist before it does)
local function EnsureSlots()
	local cols, rows = Grid()
	local n = cols and math.max(cols * rows, BUYBACK_MAX) or BUYBACK_MAX
	for i = made + 1, n do
		if Slot(i) then
			made = i
			_G["MerchantItem" .. i]:Hide()
		end
	end
end

-- The game's own layout back (as its XML has it).
local function Restore()
	if not custom or not MerchantFrame then
		return
	end
	custom = false
	MERCHANT_ITEMS_PER_PAGE = GAME_COLS * GAME_ROWS
	MerchantFrame:SetSize(GAME_W, GAME_H)
	for i = 1, made do
		local s = _G["MerchantItem" .. i]
		if s then
			s:ClearAllPoints()
			if i == 1 then
				s:SetPoint("TOPLEFT", MerchantFrame, "TOPLEFT", LEFT, -TOP)
			elseif i % 2 == 0 then
				s:SetPoint("TOPLEFT", _G["MerchantItem" .. (i - 1)], "TOPRIGHT", GAP_X, 0)
			else
				s:SetPoint("TOPLEFT", _G["MerchantItem" .. (i - 2)], "BOTTOMLEFT", 0, i == 11 and -15 or -GAP_Y)
			end
			if i > 12 then
				s:Hide()
			end
		end
	end
	if MerchantBuyBackItem then
		MerchantBuyBackItem:ClearAllPoints()
		MerchantBuyBackItem:SetPoint("TOPLEFT", MerchantItem10, "BOTTOMLEFT", 30, -53)
	end
	if MerchantNextPageButton then
		MerchantNextPageButton:ClearAllPoints()
		MerchantNextPageButton:SetPoint("CENTER", MerchantFrame, "BOTTOMLEFT", 310, 96)
	end
	if MerchantFrameBottomLeftBorder then
		MerchantFrameBottomLeftBorder:ClearAllPoints()
		MerchantFrameBottomLeftBorder:SetSize(334, 61)
		MerchantFrameBottomLeftBorder:SetPoint("BOTTOMLEFT", MerchantFrame, "BOTTOMLEFT", 1, 26)
	end
end

-- Our grid, for the page shown (1: the vendor's items, 2: buyback).
local function Layout(tab)
	if not MerchantFrame then
		return
	end
	local cols, rows = Grid()
	if not cols then
		Restore()
		return
	end
	custom = true
	local perPage = cols * rows
	MERCHANT_ITEMS_PER_PAGE = perPage
	local buyRows = math.ceil(BUYBACK_MAX / cols)
	local w = math.max(GAME_W, GAME_W + (cols - GAME_COLS) * (ITEM_W + GAP_X))
	local itemsH = rows * ITEM_H + (rows - 1) * GAP_Y
	local buyH = buyRows * ITEM_H + (buyRows - 1) * GAP_Y
	local h = math.max(GAME_H, TOP + itemsH + BOTTOM_AREA, TOP + buyH + 34)
	MerchantFrame:SetSize(w, h)

	local count = math.max(perPage, BUYBACK_MAX)
	for i = 1, math.max(count, made) do
		local s = (i <= count) and Slot(i) or _G["MerchantItem" .. i]
		if s then
			if i > made then made = i end
			local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
			s:ClearAllPoints()
			s:SetPoint("TOPLEFT", MerchantFrame, "TOPLEFT", LEFT + col * (ITEM_W + GAP_X), -(TOP + row * (ITEM_H + GAP_Y)))
			local shown = (tab == 2) and (i <= BUYBACK_MAX) or (tab ~= 2 and i <= perPage)
			s:SetShown(shown)
		end
	end

	-- (the buyback slot and the next-page button: at the window's bottom right, as in the game's own
	-- width; the bottom art stretched across)
	if MerchantBuyBackItem then
		MerchantBuyBackItem:ClearAllPoints()
		MerchantBuyBackItem:SetPoint("TOPLEFT", MerchantFrame, "BOTTOMRIGHT", -BUYBACK_SLOT_X, BUYBACK_SLOT_Y)
	end
	if MerchantNextPageButton then
		MerchantNextPageButton:ClearAllPoints()
		MerchantNextPageButton:SetPoint("CENTER", MerchantFrame, "BOTTOMRIGHT", -NEXT_X, NEXT_Y)
	end
	if MerchantFrameBottomLeftBorder then
		MerchantFrameBottomLeftBorder:ClearAllPoints()
		MerchantFrameBottomLeftBorder:SetPoint("BOTTOMLEFT", MerchantFrame, "BOTTOMLEFT", 1, 26)
		MerchantFrameBottomLeftBorder:SetPoint("BOTTOMRIGHT", MerchantFrame, "BOTTOMRIGHT", -1, 26)
		MerchantFrameBottomLeftBorder:SetHeight(61)
	end
end

-- Settings changed: the open window laid out again, back on page 1.
function MovAny:ApplyVendorGrid()
	local cols, rows = Grid()
	EnsureSlots()
	MERCHANT_ITEMS_PER_PAGE = cols and cols * rows or GAME_COLS * GAME_ROWS
	if not cols then
		Restore()
	end
	if MerchantFrame and MerchantFrame:IsShown() then
		MerchantFrame.page = 1
		if MerchantFrame_Update then
			MerchantFrame_Update()
		end
	end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	if MerchantFrame_UpdateMerchantInfo then
		hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function() Layout(1) end)
	end
	if MerchantFrame_UpdateBuybackInfo then
		hooksecurefunc("MerchantFrame_UpdateBuybackInfo", function() Layout(2) end)
	end
	local cols, rows = Grid()
	if cols then
		EnsureSlots()
		MERCHANT_ITEMS_PER_PAGE = cols * rows
	end
end)

local function SetGrid(cols, rows)
	if not cols and not rows then
		MADB.vendorGrid = nil
	else
		MADB.vendorGrid = { cols = cols, rows = rows }
	end
	MovAny:ApplyVendorGrid()
	MovAny:UpdateGUIIfShown()
end

SLASH_MAVENDOR1 = "/mavendor"
SlashCmdList.MAVENDOR = function(msg)
	msg = (msg or ""):lower()
	if msg:find("off") or msg:find("reset") then
		SetGrid(nil, nil)
		print("|cffffd100MoveAnything|r: vendor window back to the game's 2 x 5.")
		return
	end
	local c, r = msg:match("(%d+)%D+(%d+)")
	if c then
		SetGrid(tonumber(c), tonumber(r))
		local cols, rows = Grid()
		print(string.format("|cffffd100MoveAnything|r: vendor window %d x %d.", cols or GAME_COLS, rows or GAME_ROWS))
	else
		print("|cffffd100MoveAnything|r: /mavendor <columns> <rows> (e.g. /mavendor 3 6), or /mavendor off")
	end
end

--------------------------------------------------------------------------------
-- Cols / Rows on the Merchant row of the main list
--------------------------------------------------------------------------------
local function Box(row, key, label, tip)
	local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetText(label)
	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(22, 14)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(2)
	box:SetFontObject("GameFontHighlightSmall")
	box:SetJustifyH("CENTER")
	box:SetPoint("LEFT", fs, "RIGHT", 6, 0)
	local function Commit(self)
		if self.escaped then
			self.escaped = nil
		else
			local c = Cfg()
			local cols, rows = c and c.cols, c and c.rows
			local v = tonumber(self:GetText())
			if key == "cols" then cols = v else rows = v end
			SetGrid(cols, rows)
		end
		local cols, rows = Grid()
		self:SetText(tostring((key == "cols" and (cols or GAME_COLS)) or (rows or GAME_ROWS)))
	end
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEditFocusLost", Commit)
	box:SetScript("OnEscapePressed", function(self)
		self.escaped = true
		self:ClearFocus()
	end)
	box:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label, 1, 0.82, 0)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	box:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return fs, box
end

local TIP = "\n\nThe vendor window grows to fit, and the buyback page uses the same grid. The buyback slot, repair and money stay at the bottom.\n\n2 x 5 is the game's own. /mavendor off: back to it."

local function Rows()
	local i = 1
	while true do
		local row = _G["MAMove" .. i]
		if not row then
			break
		end
		local mine = row:IsShown() and row.name == "MerchantFrame"
		if mine and not row.maVendor then
			local cl, cb = Box(row, "cols", "Cols", "Items side by side on each vendor page." .. TIP)
			local rl, rb = Box(row, "rows", "Rows", "Rows of items on each vendor page." .. TIP)
			row.maVendor = { cl, cb, rl, rb }
		end
		if row.maVendor then
			local cl, cb, rl, rb = unpack(row.maVendor)
			for _, w in ipairs(row.maVendor) do
				w:SetShown(mine)
			end
			if mine then
				local name = _G["MAMove" .. i .. "FrameNameText"]
				cl:ClearAllPoints()
				if name then
					cl:SetPoint("LEFT", name, "RIGHT", 14, 0)
				else
					cl:SetPoint("LEFT", row, "LEFT", 90, 0)
				end
				rl:ClearAllPoints()
				rl:SetPoint("LEFT", cb, "RIGHT", 12, 0)
				cb:SetFrameLevel(row:GetFrameLevel() + 5)
				rb:SetFrameLevel(row:GetFrameLevel() + 5)
				local cols, rows = Grid()
				if not cb:HasFocus() then cb:SetText(tostring(cols or GAME_COLS)) end
				if not rb:HasFocus() then rb:SetText(tostring(rows or GAME_ROWS)) end
			end
		end
		i = i + 1
	end
end

hooksecurefunc(MovAny, "UpdateGUI", Rows)
