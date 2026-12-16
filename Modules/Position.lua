local _G, type, pairs, ipairs, unpack, table = _G, type, pairs, ipairs, unpack, table

local MovAny = _G.MovAny

local m = {
	var = "pos",
	orgVar = "orgPos",
	IsValidObject = function(self, o)
		return (o.SetPoint)
	end,
	Enable = function(self)
		if self.lSafeRelatives then
			table.wipe(self.lSafeRelatives)
		else
			self.lSafeRelatives = {}
		end
	end,
	Disable = function()
	end,
	Apply = function(self, e, f, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.noMove then
			return
		end
		-- (a "position" that's just the first of the frame's own anchors - saved by attaching a mover,
		-- not by moving - isn't applied to a frame pinned at more than one point: it would hold it by that
		-- corner alone and lose the size its anchors give it, like the chat tab bar's width)
		if opt.pos and type(opt.orgPos) == "table" and type(opt.orgPos[1]) == "table" and #opt.orgPos > 1 then
			local a, b = opt.pos, opt.orgPos[1]
			local function Same(x, y)
				if type(x) == "number" and type(y) == "number" then
					return math.abs(x - y) < 0.5
				end
				return tostring(x) == tostring(y)
			end
			if Same(a[1], b[1]) and Same(a[2], b[2]) and Same(a[3], b[3]) and Same(a[4], b[4]) and Same(a[5], b[5]) then
				-- (still hanging off its mover, as the mover comes off: back on its own anchors)
				local _, rel = f:GetPoint(1)
				local relName = rel and rel.GetName and rel:GetName()
				if relName and relName:find("^MAMover") then
					MovAny:UnlockPoint(f)
					self:RestoreOrgPoints(f, opt, true)
				end
				return
			end
		end
		-- (Edit Mode first: a frame Edit Mode places is left to it)
		if opt.pos and MovAny:EditModeOwns(f) then
			MovAny:UnlockPoint(f)
			return
		end
		if opt.pos then
			local relTo = opt.pos[2]
			if not relTo then
				return true
			else
				if not self.lSafeRelatives[relTo] then
					if type(relTo) == "table" and relTo.GetName then
						relTo = relTo:GetName()
					end
					-- (a name, or a path to an unnamed part: "ChatFrame1.ScrollBar")
					if MovAny:ResolveRelative(relTo) then
						self.lSafeRelatives[relTo] = true
					else
						return true
					end
				end
			end
			MovAny:UnlockPoint(f)
			local point = opt.pos
			if type(point[2]) == "string" and point[2]:find(".", 1, true) then
				point = { MovAny:UnpackPoint(point) }
			end
			if opt.posHolder then
				local holder = MovAny:GetHolder(f)
				holder:ClearAllPoints()
				holder:SetPoint(unpack(opt.pos))
				point = {"BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0}
			end
			local keepSize = MovAny:KeepAnchoredSize(f)
			MovAny:RawClearAllPoints(f)
			if f.MASetPoint then
				f:MASetPoint(unpack(point))
			else
				MovAny:RawSetPoint(f, unpack(point))
			end
			keepSize()
			MovAny:LockPoint(f, opt, point)
			MovAny:NoteSlotOffset(f, opt)
			if f.OnMAPosition then
				f.OnMAPosition(f)
			end
			if e.onPosition then
				e.onPosition(f)
			end
		end
	end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.noMove then
			return
		end
		MovAny:UnlockPoint(f)
		if self:RestoreGamePoints(f) then
			if not readOnly then
				opt.orgPos = nil
			end
		elseif opt.orgPos then
			self:RestoreOrgPoints(f, opt, readOnly)
		else
			return
		end
		if e.positionReset then
			e:positionReset(f, opt, readOnly)
		end
		if f.OnMAPositionReset then
			f.OnMAPositionReset(f, opt, readOnly)
		end
		if not readOnly then
			opt.pos = nil
			opt.posHolder = nil
			opt.slotOffset = nil
		end
		f.MAOrgParent = nil
	end,
	StoreOrgPoints = function(self, f, opt)
		local np = MA_Q(f, "GetNumPoints", 0)
		if np == 1 then
			opt.orgPos = MovAny:GetSerializedPoint(f)
		elseif np > 1 then
			opt.orgPos = {}
			for i = 1, np, 1 do
				opt.orgPos[i] = MovAny:GetSerializedPoint(f, i)
			end
		end
		if not opt.orgPos then
			-- (no anchor to go back to: top centre)
			opt.orgPos = {"TOP", "UIParent", "TOP", 0, -135}
		end
	end,
	-- Where the game itself puts a frame right now. Used on reset instead of the position saved when
	-- the frame was first moved, which may be from before Edit Mode laid the screen out.
	-- Returns true if it placed the frame. (Only reads the game's data and calls SetPoint on the
	-- frame; never runs the game's own layout code, which would then run as addon code.)
	RestoreGamePoints = function(self, f)
		if InCombatLockdown() and MovAny:IsProtected(f) then
			return
		end
		-- the player cast bar, while it sits under the player frame (PlayerFrame.lua's own maths)
		if f == PlayerCastingBarFrame and f.attachedToPlayerFrame and PlayerFrame then
			local playerScale = MA_Q(PlayerFrame, "GetScale", 1)
			local barScale = MA_Q(f, "GetScale", 1)
			local x = -24 / barScale
			local y = 12 * playerScale
			local container = GetPlayerBottomManagedFrameContainer and GetPlayerBottomManagedFrameContainer()
			if container and MA_Q(container, "IsShown", false) then
				y = y - container:GetHeight() * playerScale
			end
			MovAny:RawClearAllPoints(f)
			MovAny:RawSetPoint(f, "TOPRIGHT", PlayerFrame, "BOTTOMRIGHT", x, y / barScale / playerScale)
			return true
		end
		-- the target and focus cast bars: under their unit frame, where the game puts them with no
		-- buffs showing (TargetSpellBarMixin:AdjustPosition). The game moves them again itself the next
		-- time they show. (Calling that function from here would run the game's code as addon code.)
		if f == _G.TargetFrameSpellBar or f == _G.FocusFrameSpellBar then
			local parent = f == _G.TargetFrameSpellBar and _G.TargetFrame or _G.FocusFrame
			if parent then
				local small = parent.smallSize
				MovAny:RawClearAllPoints(f)
				MovAny:RawSetPoint(f, "TOPLEFT", parent, "BOTTOMLEFT", small and 38 or 43, small and 3 or 5)
				return true
			end
		end
		-- a chat window's input box: under its window, as wide as it with its scroll bar (the
		-- game's own anchors, FloatingChatFrame.xml)
		local fname = f.GetName and f:GetName()
		local chatName = fname and fname:match("^(ChatFrame%d+)EditBox$")
		local chat = chatName and _G[chatName]
		if chat and chat.editBox == f then
			-- (Prat's Editbox module places them itself - above or below the window, or free: given back
			-- to it, rather than to the game's spot it would only move it from again)
			local prat = _G.Prat
			local ok, mod = pcall(function() return prat and prat.GetModule and prat:GetModule("Editbox", true) end)
			if ok and mod and mod.SetAttach and (not mod.IsEnabled or mod:IsEnabled()) then
				if pcall(mod.SetAttach, mod) then
					return true
				end
			end
			MovAny:RawClearAllPoints(f)
			MovAny:RawSetPoint(f, "TOPLEFT", chat, "BOTTOMLEFT", -5, -2)
			if chat.ScrollBar then
				MovAny:RawSetPoint(f, "RIGHT", chat.ScrollBar, "RIGHT", 8, 0)
			else
				MovAny:RawSetPoint(f, "TOPRIGHT", chat, "BOTTOMRIGHT", 5, -2)
			end
			return true
		end
		-- a chat window other than the main one: where the game keeps it (its saved chat-window spot -
		-- FCF_RestorePositionAndDimensions's maths; the main window is Edit Mode's, below)
		local id = f.GetID and f:GetID()
		if id and id > 0 and _G["ChatFrame" .. id] == f and f ~= DEFAULT_CHAT_FRAME and GetChatWindowSavedPosition then
			local point, xOffset, yOffset = GetChatWindowSavedPosition(id)
			if point and xOffset and yOffset then
				MovAny:RawClearAllPoints(f)
				MovAny:RawSetPoint(f, point, UIParent, point, xOffset * GetScreenWidth(), yOffset * GetScreenHeight())
				return true
			end
		end
		-- a frame Edit Mode places, away from its default managed slot: its Edit Mode anchor
		local info = f.systemInfo
		local anchor = info and info.anchorInfo
		if anchor and f.IsInDefaultPosition and not (f.isManagedFrame and f:IsInDefaultPosition()) then
			local scale = MA_Q(f, "GetScale", 1)
			MovAny:RawClearAllPoints(f)
			for _, a in ipairs({ anchor, info.anchorInfo2 }) do
				local relativeTo = a.relativeTo
				if type(relativeTo) == "string" then
					relativeTo = _G[relativeTo]
				end
				MovAny:RawSetPoint(f, a.point, relativeTo or UIParent, a.relativePoint, a.offsetX / scale, a.offsetY / scale)
			end
			return true
		end
	end,
	RestoreOrgPoints = function(self, f, opt, readOnly)
		MovAny:RawClearAllPoints(f)
		if opt then -- and not opt.UIPanelWindows
			if type(opt.orgPos) == "table" then
				if type(opt.orgPos[1]) == "table" then
					for i, v in pairs(opt.orgPos) do
						if f.MASetPoint then
							f:MASetPoint(MovAny:UnpackPoint(v))
						else
							MovAny:RawSetPoint(f, MovAny:UnpackPoint(v))
						end
					end
				else
					MovAny:RawClearAllPoints(f)
					if f.MASetPoint then
						f:MASetPoint(MovAny:UnpackPoint(opt.orgPos))
					else
						MovAny:RawSetPoint(f, MovAny:UnpackPoint(opt.orgPos))
					end
				end
			end
			if not readOnly then
				opt.orgPos = nil
			end
		end
	end,
	GetFirstOrgPoint = function(self, opt)
		if opt then -- and not opt.UIPanelWindows
			if type(opt.orgPos) == "table" then
				if type(opt.orgPos[1]) == "table" then
					return opt.orgPos[1]
				else
					return opt.orgPos
				end
			end
		end
	end
}

MovAny:AddModule("Position", m)
