-- Mover shortcut (once "Quick drag"): drag any movable frame with a mouse combination to move it (Shift-Alt-middle button by
-- default; changeable in the options, saved as MADB.quickMoveBind), or with Shift-right button (up /
-- down) to scale it - no need to open /move. Option: "Mover shortcut" (on by default; MADB.noQuickMove
-- turns it off). "/madrag" reports what each drag picked.
--
-- It borrows MoveAnything's own mover: one is attached for the drag (unless the frame already has
-- one), the mover follows the cursor (or is resized, for scaling), and letting go saves the result as
-- if the mover had been used. The mover then stays on, with the nudger open for that frame, for fine
-- tuning; close it from the nudger (or the mover) as usual. The mover is moved by hand each frame rather than with StartMoving,
-- which only follows the cursor when the mouse was pressed on the mover itself.

local _G = _G

local MovAny = _G.MovAny

local SCALE_PIXELS = 150    -- cursor travel (UI pixels) that doubles or halves the scale
local DEFAULT_MOVE = "SHIFT-ALT-MiddleButton"
local SCALE_BIND = "SHIFT-RightButton"

-- The combination being pressed now, e.g. "SHIFT-ALT-MiddleButton".
local function Combo(button)
	local mods = ""
	if IsShiftKeyDown() then mods = mods .. "SHIFT-" end
	if IsControlKeyDown() then mods = mods .. "CTRL-" end
	if IsAltKeyDown() then mods = mods .. "ALT-" end
	return mods .. button
end

local BUTTON_TEXT = { LeftButton = "Left", RightButton = "Right", MiddleButton = "Middle",
	Button4 = "Button 4", Button5 = "Button 5" }

-- "SHIFT-ALT-MiddleButton" -> "Shift-Alt-Middle".
local function ComboText(combo)
	local parts = {}
	for mod in combo:gmatch("(%u+)%-") do
		parts[#parts + 1] = ({ SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" })[mod] or mod
	end
	local button = combo:match("([^%-]+)$") or combo
	parts[#parts + 1] = BUTTON_TEXT[button] or button
	return table.concat(parts, "-")
end

function MovAny:QuickMoveBind()
	return MADB and MADB.quickMoveBind or DEFAULT_MOVE
end
local MIN_FACTOR, MAX_FACTOR = 0.2, 5

local drag                  -- the drag in progress
local pending               -- the combination pressed, waiting for the mouse to move before it's a drag
local DRAG_START = 6        -- cursor travel (UI pixels) that turns a press into a drag; less is a plain
                            -- click, left to the game (Shift-right on a vendor item, a bag slot...)
local Start
local watcher = CreateFrame("Frame")
watcher:Hide()

local function Debug(msg)
	if MovAny.quickDebug then
		DEFAULT_CHAT_FRAME:AddMessage("|cffff8000MoveAnything mover shortcut:|r " .. msg)
	end
end

-- The cursor in the mover's coordinates.
local function Cursor(mover)
	local x, y = GetCursorPosition()
	local scale = mover:GetEffectiveScale()
	return x / scale, y / scale
end

watcher:SetScript("OnUpdate", function()
	if pending and not drag then
		local x, y = GetCursorPosition()
		local scale = UIParent:GetEffectiveScale()
		if math.abs(x - pending.rx) / scale >= DRAG_START or math.abs(y - pending.ry) / scale >= DRAG_START then
			local p = pending
			pending = nil
			Start(p.button, p.kind, p.rx, p.ry)
		end
		if not drag then
			if not pending then watcher:Hide() end
			return
		end
	end
	if not drag then
		watcher:Hide()
		return
	end
	local mover = drag.mover
	if not mover.tagged then
		drag = nil
		watcher:Hide()
		return
	end
	local x, y = Cursor(mover)
	if drag.kind == "move" then
		mover:ClearAllPoints()
		mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", drag.left + x - drag.x, drag.bottom + y - drag.y)
	else
		local factor = 2 ^ ((y - drag.y) / SCALE_PIXELS)
		factor = math.max(MIN_FACTOR, math.min(MAX_FACTOR, factor))
		mover:SetSize(drag.w * factor, drag.h * factor)
	end
end)

-- Model views (a character, a mount, a dressing room): Shift-drag there belongs to the model (other
-- addons use it to move or zoom the model), so the window isn't dragged.
local MODEL_TYPES = { ModelScene = true, PlayerModel = true, DressUpModel = true, CinematicModel = true,
	TabardModel = true, Model = true }

-- (rx, ry: the cursor where the button went down, in screen pixels - the drag counts from there)
function Start(button, kind, rx, ry)
	-- (on one of MoveAnything's own frames - a mover, the main window - their own clicks apply)
	local foci = GetMouseFoci and GetMouseFoci()
	local focus = foci and foci[1]
	if focus and not (focus.IsForbidden and focus:IsForbidden()) and MovAny:IsMAFrame(focus:GetName()) then
		return
	end
	if focus and not (focus.IsForbidden and focus:IsForbidden()) and MODEL_TYPES[focus:GetObjectType()] then
		Debug("a model view: its own Shift-drag applies")
		return
	end
	local name = MovAny:GetFrameNameAtCursor()
	if not name then
		Debug("no movable frame under the mouse")
		return
	end
	local mover = MovAny:GetMoverByFrame(name)
	local attached = mover ~= nil
	if not mover then
		MovAny:AttachMover(name)
		mover = MovAny:GetMoverByFrame(name)
	end
	if not mover or not mover.tagged or not mover.MAE then
		Debug(name .. ": couldn't attach a mover")
		return
	end
	if kind == "move" and mover.MAE.noMove then
		Debug(name .. " can't be moved")
		return
	end
	if kind == "scale" and not MovAny.Scale:CanBeScaled(mover.tagged) then
		Debug(name .. " can't be scaled")
		return
	end
	local left, bottom = mover:GetLeft(), mover:GetBottom()
	if not left or not bottom then
		Debug(name .. ": its mover has no position")
		return
	end
	local x, y = Cursor(mover)
	if rx and ry then
		local scale = mover:GetEffectiveScale()
		x, y = rx / scale, ry / scale
	end
	drag = {
		name = name, mover = mover, button = button, kind = kind, attached = attached,
		x = x, y = y, left = left, bottom = bottom, w = mover:GetWidth(), h = mover:GetHeight(),
	}
	if kind == "scale" then
		mover.userSizing = true
	end
	Debug((kind == "move" and "moving " or "scaling ") .. name)
	watcher:Show()
end

local function Stop(button)
	if not drag or drag.button ~= button then
		return
	end
	local d = drag
	drag = nil
	watcher:Hide()
	local mover = d.mover
	C_Timer.After(0, function() mover.userSizing = nil end)
	if mover.tagged and mover.MAE and not mover.MAE.noMove then
		MovAny:MoverUpdatePosition(mover)
	end
	-- (the mover stays, and the nudger with it, now working on this frame)
	if mover.tagged then
		MovAny.currentMover = mover
		MANudger:Show()
		MovAny:NudgerFrameRefresh()
	end
	MovAny:UpdateGUIIfShown(true)
end

watcher:RegisterEvent("GLOBAL_MOUSE_DOWN")
watcher:RegisterEvent("GLOBAL_MOUSE_UP")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:SetScript("OnEvent", function(_, event, button)
	if event == "GLOBAL_MOUSE_DOWN" then
		if drag or pending then
			return
		end
		local combo = Combo(button)
		local kind = combo == MovAny:QuickMoveBind() and "move" or combo == SCALE_BIND and "scale" or nil
		if not kind then
			-- (/madrag: any press with a modifier, to see what the game sent)
			if combo:find("%-") then Debug("pressed " .. combo .. " - not the shortcut (" .. MovAny:QuickMoveBind() .. ")") end
			return
		end
		Debug("pressed " .. combo .. ": drag to " .. kind)
		if MADB.noQuickMove then
			Debug("off in the options")
		elseif InCombatLockdown() then
			Debug("not in combat")
		elseif not MovAny.inited then
			Debug("MoveAnything isn't set up yet")
		elseif kind == "move" then
			-- (the move combination acts on the press: a click puts the mover and the nudger on the
			-- frame, a drag moves it as well)
			Start(button, kind)
		else
			-- Scaling (Shift-Right) waits for the mouse to move: a plain Shift-right click stays the
			-- game's (on a vendor's item, a bag slot ...) instead of putting a mover on the window.
			local rx, ry = GetCursorPosition()
			pending = { button = button, kind = kind, rx = rx, ry = ry }
			watcher:Show()
		end
	elseif event == "GLOBAL_MOUSE_UP" then
		if pending and pending.button == button then
			pending = nil
		end
		Stop(button)
	elseif drag or pending then
		pending = nil
		-- (combat starting: let go, so nothing protected is left half-moved)
		if drag then Stop(drag.button) end
	end
end)

--------------------------------------------------------------------------------
-- Options: "Change" beside the Mover shortcut checkbox. Click it, then click it again holding the
-- combination you want (at least one of Shift / Ctrl / Alt, so plain clicks stay plain).
--------------------------------------------------------------------------------
function MovAny:QuickMoveLabel()
	local check = _G.MAOptQuickMove
	if not check then
		return
	end
	_G[check:GetName() .. "Text"]:SetText("Mover shortcut: |cffffffff" .. ComboText(self:QuickMoveBind()) .. "|r")
	check.tooltipText = "Mover shortcut\n\nDrag any frame with " .. ComboText(self:QuickMoveBind())
		.. " to move it, or with Shift-Right (up / down) to scale it. Works on anything MoveAnything can move, without opening /move. Not in combat."
		.. "\n\n\"Change\" sets the move combination."
	if check.MAChange then
		check.MAChange:ClearAllPoints()
		check.MAChange:SetPoint("LEFT", _G[check:GetName() .. "Text"], "RIGHT", 8, 0)
	end
end

local function CreateBindButton()
	local check = _G.MAOptQuickMove
	if not check or check.MAChange then
		return
	end
	local b = CreateFrame("Button", "MAOptQuickMoveChange", check:GetParent(), "UIPanelButtonTemplate")
	b:SetSize(64, 20)
	b:SetText("Change")
	b:RegisterForClicks("AnyUp")
	check.MAChange = b
	local function Stop()
		b.capturing = nil
		b:SetText("Change")
		b:SetWidth(64)
	end
	b:SetScript("OnClick", function(self, button)
		if not self.capturing then
			self.capturing = GetTime()
			self:SetText("Click with it...")
			self:SetWidth(110)
			local started = self.capturing
			C_Timer.After(6, function()
				if self.capturing == started then Stop() end
			end)
			return
		end
		local combo = Combo(button)
		if combo == "RightButton" then
			-- (a plain right-click while waiting: back to the default)
			combo = DEFAULT_MOVE
		end
		if not combo:find("%-") then
			DEFAULT_CHAT_FRAME:AddMessage("MoveAnything: hold Shift, Ctrl or Alt with the click, so ordinary clicks stay ordinary.")
			return
		end
		if combo == SCALE_BIND then
			DEFAULT_CHAT_FRAME:AddMessage("MoveAnything: " .. ComboText(combo) .. " already scales - pick another.")
			return
		end
		MADB.quickMoveBind = combo ~= DEFAULT_MOVE and combo or nil
		Stop()
		MovAny:QuickMoveLabel()
		DEFAULT_CHAT_FRAME:AddMessage("MoveAnything: quick drag now moves with " .. ComboText(combo) .. ".")
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Change the move combination", 1, 1, 1)
		GameTooltip:AddLine("Click, then click this button again while holding the combination - e.g. Shift-Alt with the middle button. Right-click while it's waiting: back to Shift-Alt-Middle.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	b:SetScript("OnHide", Stop)
	MovAny:QuickMoveLabel()
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
	CreateBindButton()
end)

SLASH_MAQUICKDEBUG1 = "/madrag"
SlashCmdList.MAQUICKDEBUG = function()
	MovAny.quickDebug = not MovAny.quickDebug
	DEFAULT_CHAT_FRAME:AddMessage("MoveAnything mover shortcut messages " .. (MovAny.quickDebug and "on." or "off."))
end
