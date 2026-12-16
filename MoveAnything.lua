--[[
	MoveAnything by Wagthaa @ Earthen Ring EU
	MoP version: Resike
	FanUpdate by Alea @ Gordynni EU
	Vanilla & TBC versions by: Skrag, Jason, Vincent

	MoveAnything_Arnore: a fork for WoW Forever (Interface 16001).
	  - Frame list rebuilt for Forever's frames; the old virtual movers for action buttons, buffs,
	    bags, micro buttons and so on are gone (those are single frames now, listed directly).
	  - No bag re-layout, no UI panel movers, no replaced Blizzard functions.
	  - Scale and position locks hook the frame itself, never the shared widget metatable.
]]

local ADDON_NAME = ...

local _G = _G
local format = format
local getmetatable = getmetatable
local hooksecurefunc = hooksecurefunc
local ipairs = ipairs
local math = math
local pairs = pairs
local print = print
local select = select
local setmetatable = setmetatable
local string = string
local table = table
local time = time
local tinsert = tinsert
local tonumber = tonumber
local tostring = tostring
local tremove = tremove
local type = type
local unpack = unpack
local xpcall = xpcall

local CreateFrame = CreateFrame
local GetCVar = GetCVar
local GetMouseFoci = GetMouseFoci
local GetRealmName = GetRealmName
local GetScreenHeight = GetScreenHeight
local GetScreenWidth = GetScreenWidth
local InCombatLockdown = InCombatLockdown
local IsAltKeyDown = IsAltKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local PlaySound = PlaySound
local UnitName = UnitName

local UIParent = UIParent

local MOVANY = _G.MOVANY
local MAOptions

local MASK_SQUARE = "Interface\\AddOns\\"..ADDON_NAME.."\\Textures\\MinimapMaskSquare"
local MASK_ROUND = "Textures\\MinimapMask"

-- A frame-state read (o:method()) with the hidden ("secret") values swapped for `fallback`. The game
-- hides parts of some frames' state from addons, e.g. the target cast bar while it's anchored under
-- the target's buffs; testing or doing maths on a hidden value is an error.
local issecretvalue = issecretvalue
function MA_Q(o, method, fallback)
	-- (regions under the mouse, like a chat line's text, lack some frame methods)
	local fn = o[method]
	if type(fn) ~= "function" then
		return fallback
	end
	local v = fn(o)
	if issecretvalue and issecretvalue(v) then
		return fallback
	end
	return v
end

-- A frame's effective scale. When the game hides it (the target cast bar), it's worked out from what
-- isn't hidden: the frame's own scale (as MoveAnything set it, else 1) times its parent's.
local function Hidden(v)
	return issecretvalue and issecretvalue(v)
end
function MA_EffectiveScale(f)
	local s = f:GetEffectiveScale()
	if not Hidden(s) then
		return s
	end
	local own = f:GetScale()
	if Hidden(own) then
		local opt = f.MAE and f.MAE.userData
		own = opt and opt.scale or 1
	end
	local parent = f:GetParent()
	if parent == nil or Hidden(parent) then
		-- (a cast bar belongs to the unit frame it is named after: TargetFrameSpellBar -> TargetFrame)
		local name = f:GetName()
		parent = name and not Hidden(name) and _G[name:gsub("SpellBar$", "")] or nil
		if parent == f then
			parent = nil
		end
	end
	return own * (parent and MA_EffectiveScale(parent) or UIParent:GetEffectiveScale())
end


-- The frame under the mouse (nil for none, or one addons may not touch).
local function MouseFocus()
	local foci = GetMouseFoci and GetMouseFoci()
	local f = foci and foci[1]
	if not f or (f.IsForbidden and f:IsForbidden()) then
		return nil
	end
	return f
end

function MA_tdeepcopy(object)
	local lookup_table = { }
	local function _copy(object)
		if type(object) ~= "table" then
			return object
		elseif lookup_table[object] then
			return lookup_table[object]
		end
		local new_table = { }
		lookup_table[object] = new_table
		for index, value in pairs(object) do
			new_table[_copy(index)] = _copy(value)
		end
		return setmetatable(new_table, getmetatable(object))
	end
	return _copy(object)
end

function MA_tcopy(object)
	if type(object) ~= "table" then
		return object
	end
	local new_table = { }
	for index, value in pairs(object) do
		new_table[index] = value
	end
	return setmetatable(new_table, getmetatable(object))
end

local function tlen(t)
	local i = 0
	if t ~= nil then
		for k in pairs(t) do
			i = i + 1
		end
	end
	return i
end

local API

MADB = {
	tooltips = true,
	characters = { },
	profiles = { },
}

local MovAny = {
	fVoid = function() end,
	guiLines = - 1,
	resetConfirm = "",
	cats = { },
	collapsed = true,
	defFrames = { },
	frames = { },
	framesCount = 0,
	framesIdx = { },
	initRun = nil,
	lastFrameName = nil,
	lSafeRelatives = { },
	lAllowedTypes = {
		["Frame"] = true,
		["FontString"] = true,
		["Texture"] = true,
		["Button"] = true,
		["CheckButton"] = true,
		["StatusBar"] = true,
		["GameTooltip"] = true,
		["MessageFrame"] = true,
		["PlayerModel"] = true,
		["ColorSelect"] = true,
		["EditBox"] = true,
		["ScrollingMessageFrame"] = true,
		["Slider"] = true,
		["Minimap"] = true,
		["DropdownButton"] = true,
		["ScrollFrame"] = true,
		["ContainedAlertFrame"] = true,
		["Cooldown"] = true
	},
	lDisallowedFrames = {
		["UIParent"] = true,
		["WorldFrame"] = true,
		["CinematicFrame"] = true,
		["ExtraActionBarFrame"] = true,
		["ZoneAbilityFrame"] = true
	},
	lForceProtected = {
		["CompactRaidFrameManager"] = true,
	},
	lForceForbidden = {
		["NamePlateTooltip"] = true,
	},
	-- Frames whose SetPoint is replaced outright while locked. Empty by default: on this client that
	-- breaks Edit Mode. A frame can still be force-locked from its frame editor.
	lForcedLock = { },
	lTranslate = {
		minimap = "MinimapCluster",
		tooltip = "TooltipMover",
		player = "PlayerFrame",
		target = "TargetFrame",
		pet = "PetFrame",
		focus = "FocusFrame",
		party = "PartyFrame",
		bags = "BagsBar",
		castbar = "PlayerCastingBarFrame",
		buffs = "BuffFrame",
		debuffs = "DebuffFrame",
		GameTooltip = "TooltipMover",
		Minimap = "MinimapCluster",
	},
	lTranslateSec = { },
	lFrameNameRewrites = { },
	lDeleteFrameNames = { },
	rendered = nil,
	nextFrameIdx = 1,
	pendingActions = { },
	pendingFrames = { },
	pendingMovers = { },
	minimizedMovers = { },
	SCROLL_HEIGHT = 24,
	currentMover = nil,
	moverPrefix = "MAMover",
	moverNextId = 1,
	movers = { },
	frameEditors = { },
	DDMPointList = {
		{"Top Left", "TOPLEFT"},
		{"Top", "TOP"},
		{"Top Right", "TOPRIGHT"},
		{"Left", "LEFT"},
		{"Center", "CENTER"},
		{"Right", "RIGHT"},
		{"Bottom Left", "BOTTOMLEFT"},
		{"Bottom", "BOTTOM"},
		{"Bottom Right", "BOTTOMRIGHT"},
	},
	DDMStrataList = {
		{"Background", "BACKGROUND"},
		{"Low", "LOW"},
		{"Medium", "MEDIUM"},
		{"High", "HIGH"},
		{"Dialog", "DIALOG"},
		{"Fullscreen", "FULLSCREEN"},
		{"Fullscreen Dialog", "FULLSCREEN_DIALOG"},
		{"Tooltip", "TOOLTIP"},
	},
	DetachFromParent = {
		MANudger = "UIParent",
	},
	NoReparent = {
		MinimapCluster = "MinimapCluster",
	},
	NoUnanchoring = {
		BuffFrame = "BuffFrame",
		DebuffFrame = "DebuffFrame",
		TotemFrame = "TotemFrame",
		ComboFrame = "ComboFrame",
		MANudger = "MANudger",
		TimeManagerClockButton = "TimeManagerClockButton",
		MinimapCluster = "MinimapCluster",
	},
	lAllowedMAFrames = {
		MAOptions = "MAOptions",
		MANudger = "MANudger",
		MAPortDialog = "MAPortDialog",
	},
	-- X: hook replacements
	hCreateFrame = function(frameType, name)
		-- (creatingVM: our own placeholder frames are set up by CreateVM itself)
		if name and not MovAny.creatingVM and not MovAny.lForceProtected[name] then
			API:SyncElement(name)
		end
	end,
	--arenaframes15hooked = false,
}

-- The raid manager slides 175px when it opens and closes; a moved one has to be slid by hand.
local function SlideRaidManager(self, offset)
	if InCombatLockdown() or not MovAny:IsModified(self) then
		return
	end
	MovAny:UnlockPoint(self)
	local _, _, _, xOfs, yOfs = self:GetPoint(1)
	if xOfs then
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", xOfs + offset, yOfs)
	end
	MovAny:LockPoint(self)
end

if CompactRaidFrameManager_Expand then
	hooksecurefunc("CompactRaidFrameManager_Expand", function(self)
		SlideRaidManager(self, 175)
	end)
end

if CompactRaidFrameManager_Collapse then
	hooksecurefunc("CompactRaidFrameManager_Collapse", function(self)
		SlideRaidManager(self, -175)
	end)
end

_G.MovAny = MovAny

-- Version from the TOC.
function MovAny:GetVersion()
	local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
	return getMetadata and getMetadata(ADDON_NAME, "Version") or "?"
end

-- Whether the game hides this frame's position from addons (see MA_EffectiveScale).
function MovAny:GeometryHidden(f)
	return Hidden(f:GetLeft())
end

-- An invisible frame that holds a moved frame whose position is hidden. The frame is pinned to the
-- holder's bottom left and the holder is what gets placed, so no conversion through the frame's
-- (hidden) scale is needed. The position saved for such a frame is the holder's (opt.posHolder).
function MovAny:GetHolder(f)
	local name = "MAHolder" .. f:GetName()
	local holder = _G[name]
	if not holder then
		holder = CreateFrame("Frame", name, UIParent)
		holder:SetSize(1, 1)
	end
	return holder
end


BINDING_HEADER_MOVEANYTHING = "MoveAnything"
BINDING_NAME_MOVEANYTHING_TOGGLE = "Toggle MA window"
BINDING_NAME_MOVEANYTHING_NUDGER = "Toggle the nudger"
BINDING_NAME_MOVEANYTHING_MOVE_SAFE = "Move frame - Safe"
BINDING_NAME_MOVEANYTHING_EDIT_SAFE = "Edit frame - Safe"
BINDING_NAME_MOVEANYTHING_HIDE_SAFE = "Hide frame - Safe"
BINDING_NAME_MOVEANYTHING_RESET_SAFE = "Reset frame - Safe"
BINDING_NAME_MOVEANYTHING_MOVE_EXACT = "Move frame - Exact"
BINDING_NAME_MOVEANYTHING_EDIT_EXACT = "Edit frame - Exact"
BINDING_NAME_MOVEANYTHING_HIDE_EXACT = "Hide frame - Exact"
BINDING_NAME_MOVEANYTHING_RESET_EXACT = "Reset frame - Exact"
BINDING_NAME_MOVEANYTHING_SYNC = "Synchronize all elements"
BINDING_NAME_MOVEANYTHING_INFO = "Show frame info"

-- The nudger on its own (the keybind): shown for the mover in use, if any, or hidden.
function MovAny:ToggleNudger()
	if not MANudger then return end
	if MANudger:IsShown() then
		MANudger:Hide()
		return
	end
	if not self.currentMover and self.movers and self.movers[1] then
		self.currentMover = self.movers[1]
	end
	MANudger:Show()
	self:NudgerFrameRefresh()
end

StaticPopupDialogs["MOVEANYTHING_RESET_ALL_CONFIRM"] = {
	preferredIndex = 3,
	text = MOVANY.RESET_ALL_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function()
		MovAny:CompleteReset()
	end,
	timeout = 0,
	exclusive = 0,
	showAlert = 1,
	whileDead = 1,
	hideOnEscape = 1
}

function MovAny:Load()
	if self.inited then
		return
	end
	MAOptions = _G["MAOptions"]
	if not MADB.noMMMW and Minimap:GetScript("OnMouseWheel") == nil then
		Minimap:SetScript("OnMouseWheel", function(self, dir)
			if dir < 0 then
				Minimap_ZoomOut()
			else
				Minimap_ZoomIn()
			end
		end)
		Minimap:EnableMouseWheel(true)
	end
	local MADB_Defaults = {
		frameListRows = 18,
	}
	for i, v in pairs(MADB_Defaults) do
		if MADB[i] == nil then
			MADB[i] = v
		end
	end
	if tlen(MADB.profiles) == 0 then
		MADB.autoShowNext = true
	end
	self:VerifyData()
	if MADB.squareMM then
		Minimap:SetMaskTexture(MASK_SQUARE)
	end
	self:SetNumRows(MADB.frameListRows, false)
	if MADB.closeGUIOnEscape then
		tinsert(UISpecialFrames, "MAOptions")
	end
	-- (Escape closes the nudger, and takes the movers off their frames, keeping where they were put)
	tinsert(UISpecialFrames, "MANudger")
	MANudger:HookScript("OnHide", function() MovAny.nudgerHiddenAt = GetTime() end)
	hooksecurefunc("CloseSpecialWindows", function()
		if MovAny.nudgerHiddenAt == GetTime() then
			MovAny:DetachAllMovers()
		end
	end)
	MAOptionsMoveHeader:SetText(MOVANY.LIST_HEADING_MOVER)
	MAOptionsHideHeader:SetText(MOVANY.LIST_HEADING_HIDE)
	MAOptionsToggleFrameEditors:SetChecked(true)
	self:SetupNudgerTooltips()
	self:CreateNudgerScale()
	self:CreateNudgerSize()
	self:CreateNudgerText()
	if self.CreateNudgerFade then
		self:CreateNudgerFade()
	end
	self:AddSliderReset(MANudger_Scale, 1, "scale")
	self:AddSliderReset(MANudger_Width, 100, "width")
	self:AddSliderReset(MANudger_Height, 100, "height")
	self:AddSliderReset(MANudger_TextScale, 100, "text size")
	self:AddSliderReset(MANudger_HeaderScale, 100, "title size")
	self:AddSliderSteppers(MANudger_Scale, 0.01, "0.01")
	self:AddSliderSteppers(MANudger_Width, 1, "1%")
	self:AddSliderSteppers(MANudger_Height, 1, "1%")
	self:AddSliderSteppers(MANudger_TextScale, 1, "1%")
	self:AddSliderSteppers(MANudger_HeaderScale, 1, "1%")
	self:CreateNudgerPosition()
	self:CreateNudgerResetAll()
	self:CreateNudgerInfo()
	self.userData = MADB.profiles[self:GetProfileName()].frames
	for i, m in pairs(self.core) do
		if m.Init then
			m:Init()
		end
	end
	for i, m in pairs(self.core) do
		if m.Enable then
			m:Enable()
		end
	end
	for i, m in pairs(self.modules) do
		if m.Enable then
			m:Enable()
		end
	end
	API = self.API
	local ar = { }
	local e
	for n, v in pairs(self.userData) do
		e = API:GetElement(n)
		if not e then
			tinsert(ar, n)
		else
			e:SetUserData(v)
		end
	end
	table.sort(ar, function(o1, o2)
		return o1:lower() < o2:lower()
	end)
	for _, fn in ipairs(ar) do
		e = API:AddElement({name = fn})
		e:SetUserData(self.userData[fn])
	end
	if self.lVirtualMovers then
		local vmClosure = function(name)
			return function()
				if not _G[name] then
					MovAny:CreateVM(name)
				end
			end
		end
		local el, vm
		for name, data in pairs(self.lVirtualMovers) do
			vm = _G[name]
			if not vm then
				el = API:GetElement(name)
				if el then
					el.runOnce = vmClosure(name)
				end
			end
			if not data.notMAParent then
				if type(data.count) == "number" then
					for i = 1, data.count, 1 do
						local child = _G[data.prefix..i..(data.postfix or "")]
						if child then
							if not self:IsModified(child:GetName()) then
								child.MAParent = vm or name
							end
						else
							break
						end
					end
				end
				if type(data.children) == "table" then
					for i, v in pairs(data.children) do
						local child = v
						if type(v) == "string" then
							child = _G[v]
						end
						if child then
							if not self:IsModified(child:GetName()) then
								child.MAParent = name
							end
						else
							break
						end
					end
				end
			end
		end
	end
end

function MovAny:Boot()
	if self.inited then
		return
	end
	-- Frames made later (load-on-demand windows...) get their saved settings as they're created.
	if not MADB.dontHookCreateFrame and CreateFrame then
		hooksecurefunc("CreateFrame", self.hCreateFrame)
	end
	if GameTooltip_SetDefaultAnchor then
		hooksecurefunc("GameTooltip_SetDefaultAnchor", self.hGameTooltip_SetDefaultAnchor)
	end
	if GameTooltip and GameTooltip.SetBagItem then
		hooksecurefunc(GameTooltip, "SetBagItem", self.hGameTooltip_SetBagItem)
	end
	if GameTooltip and GameTooltip.SetGuildBankItem then
		hooksecurefunc(GameTooltip, "SetGuildBankItem", self.hGameTooltip_SetGuildBankItem)
	end
	if ContainerFrameItemButton_CalculateItemTooltipAnchors then
		hooksecurefunc("ContainerFrameItemButton_CalculateItemTooltipAnchors", self.hGameTooltip_SetBagItem)
	end
	self.inited = true
end

function MovAny:OnPlayerLogout()
	if not MAOptions then
		return
	end
	if MAOptions:IsShown() then
		MADB.autoShowNext = true
	end
	if type(self.movers) == "table" then
		for i, v in ipairs(MA_tcopy(self.movers)) do
			self:StopMoving(v.tagged:GetName())
		end
	end
end

function MovAny:VerifyData()
	if MoveAnything_CharacterSettings then
		MADB.profiles = { }
		for i, v in pairs(MoveAnything_CharacterSettings) do
			if type(v) == "table" then
				MADB.profiles[i] = {name = i, frames = v}
			end
		end
		MoveAnything_CharacterSettings = nil

		MADB.characters = { }
		if MoveAnything_UseCharacterSettings then
			for i, _ in pairs(MADB.profiles) do
				MADB.characters[i] = {profile = i}
			end
		end
	end
	if type(MADB) ~= "table" then
		MADB = { }
	end
	if type(MADB.profiles) ~= "table" then
		MADB.profiles = { }
	end
	if type(MADB.characters) ~= "table" then
		MADB.characters = { }
	end
	if MADB.profiles["default"] == nil then
		self:AddProfile("default", true, true)
	end
	if MADB.profiles[self:GetProfileName()] == nil then
		local char = MADB.characters[self:GetCharacterIndex()]
		if char then
			char.profile = nil
		end
	end
	local remList = { }
	local addList = { }
	local rewriteName
	for pi, profile in pairs(MADB.profiles) do
		table.wipe(remList)
		table.wipe(addList)
		if type(profile.frames) ~= "table" then
			profile.frames = { }
		end
		for fn, opt in pairs(profile.frames) do
			if type(fn) ~= "string" or type(opt) ~= "table" or self.lDeleteFrameNames[fn] then
				tinsert(remList, fn)
			else
				rewriteName = nil
				if self.lFrameNameRewrites[fn] then
					rewriteName = fn
					fn = self.lFrameNameRewrites[fn]
				end
				opt.cat = nil
				if opt.name ~= fn then
					opt.name = fn
				end
				opt.originalLeft = nil
				opt.originalBottom = nil
				opt.originalWidth = nil
				opt.orgWidth = nil
				opt.originalHeight = nil
				opt.orgHeight = nil
				opt.originalScale = nil
				opt.orgScale = nil
				opt.originalAlpha = nil
				opt.origAlpha = nil
				opt.MANAGED_FRAME = nil
				opt.UIPanelWindows = nil
				if type(opt.scale) == "number" then
					if opt.scale > 0.991 and opt.scale < 1.009 then
						opt.scale = 1
					end
				else
					opt.scale = nil
				end
				if opt.x ~= nil and opt.y ~= nil then
					local f = _G[fn]
					local fRel = self:ForcedDetachFromParent(fn, opt)
					local p
					if not fRel then
						p = f and f.GetParent and MA_Q(f, "GetParent", UIParent) ~= nil and MA_Q(f, "GetParent", UIParent):GetName() or "UIParent"
					end
					opt.pos = {"BOTTOMLEFT", p, "BOTTOMLEFT", opt.x, opt.y}
					opt.x = nil
					opt.y = nil
				else
					opt.x = nil
					opt.y = nil
				end
				if type(opt.pos) == "table" then
					local relTo = opt.pos[2]
					if type(relTo) == "table" and relTo.GetName and relTo:GetName() then
						opt.pos[2] = relTo:GetName()
					end
				end
				if rewriteName then
					if not self:IsModified(fn, nil, opt) then
						tinsert(remList, rewriteName)
					else
						tinsert(remList, rewriteName)
						addList[fn] = opt
					end
				elseif not self:IsModified(fn, nil, opt) then
					tinsert(remList, fn)
				end
			end
		end
		for i, v in ipairs(remList) do
			MADB.profiles[pi].frames[v] = nil
		end
		for i, opt in pairs(addList) do
			MADB.profiles[pi].frames[i] = opt
		end
	end
	self.lFrameNameRewrites = nil
	self.lDeleteFrameNames = nil
end

function MovAny:VerifyFrameData(fn)
	local e = API:GetElement(fn)
	if e.userData and not e:IsModified() then
		e:SetUserData(nil)
		MovAny.userData[fn] = nil
	end
end

function MovAny:ForcedDetachFromParent(fn, opt)
	if self.DetachFromParent[fn] then
		return self.DetachFromParent[fn]
	end
	if UIPanelWindows[fn] then
		return "UIParent"
	end
	opt = opt or self.userData[fn]
	if not opt or opt.UIPanelWindows then
		return "UIParent"
	end
end

function MovAny:ErrorNotInCombat(f, quiet)
	if f and self:IsProtected(f) and InCombatLockdown() then
		if not quiet then
			maPrint(string.format(MOVANY.FRAME_PROTECTED_DURING_COMBAT, f:GetName()))
		end
		return true
	end
end

function MovAny:IsValidObject(f, silent)
	if type(f) == "string" then
		f = _G[f]
	end
	if not f then
		return
	end
	if type(f) ~= "table" then
		if not silent then
			maPrint(string.format(MOVANY.UNSUPPORTED_TYPE, type(f)))
		end
		return
	end
	if self.lDisallowedFrames[f:GetName()] then
		if not silent then
			maPrint(string.format(MOVANY.UNSUPPORTED_FRAME, f:GetName()))
		end
		return
	end
	if not self.lAllowedTypes[f:GetObjectType()] then
		if not silent then
			maPrint(string.format(MOVANY.UNSUPPORTED_TYPE, f:GetObjectType()))
		end
		return
	end
	if MovAny:IsMAFrame(f:GetName()) then
		if MovAny.lAllowedMAFrames[f:GetName()] or string.sub(f:GetName(), 1, 5) == "MA_FE" then
			return true
		end
		return
	end
	return true
end

function MovAny:SyncAllFrames(dontReset)
	if not self.rendered then
		dontReset = true
	end
	table.wipe(self.pendingFrames)
	if type(self.userData) == "table" then
		for i, v in pairs(self.userData) do
			if i ~= "ArenaPrepFrames" or i ~= "ArenaEnemyFrames" then
				self.pendingFrames[i] = API:GetElement(i)
			end
		end
	end
	self:SyncFrames(dontReset)
end

function MovAny:SyncFrames(dontReset)
	if not self.inited or self.syncingFrames then
		return
	end
	local i = 0
	for k in pairs(self.pendingFrames) do
		i = i + 1
		break
	end
	if i == 0 then
		return
	end
	self.syncingFrames = true
	local f, parent, handled
	local skippedFrames = { }
	if dontReset then
		for fn, e in pairs(self.pendingFrames) do
			f = _G[fn]
			if f and not e.noMove then
				self:UnanchorRelatives(e, f, e.userData)
			end
		end
	end
	for fn, e in pairs(self.pendingFrames) do
		if not self:GetMoverByFrame(fn) then
			self.curSync = e
			local _, ret = xpcall(function()
				return e:Sync()
			end, self.SyncErrorHandler, self)
			if not ret or self.syncError then
				skippedFrames[fn] = e
			end

			self.curSync = nil
			self.syncError = nil
		end
	end
	self.pendingFrames = skippedFrames
	local postponed = { }
	for k, f in pairs(self.pendingActions) do
		if f() then
			tinsert(postponed, f)
		end
	end
	self.pendingActions = postponed
	self.rendered = true
	self.syncingFrames = nil
	if MADB.autoShowNext then
		MAOptions:Show()
	end
end

function MovAny.SyncErrorHandler(msg, frame, stack,  ...)
	if MADB.disableErrorMessages then
		return
	end
	local e = MovAny.curSync
	if e then
		MovAny.syncError = 1
		stack = stack or debugstack(2, 20, 20)
		local funcs = ""
		for m in string.gmatch(stack, "function (%b`')") do
			if m ~= "xpcall" then
				if funcs == "" then
					funcs = m
				else
					funcs = funcs..", "..m
				end
			end
		end
		maPrint(string.format(MOVANY.ERROR_FRAME_FAILED, e.name, e.name, MovAny:GetVersion(), msg, funcs))
	end
	local errorHandler = geterrorhandler()
	if type(errorHandler) == "function" and errorHandler ~= _ERRORMESSAGE then
		errorHandler(msg, frame, stack, ...)
	end
end

function MovAny:IsProtected(f)
	if not f then
		return
	end
	local isProtected = MA_Q(f, "IsProtected", true)
	if isProtected or f.MAProtected or MovAny.lForceProtected[f:GetName()] then
		return true
	else
		return nil
	end
end

function MovAny:IsForbidden(f)
	if not f then
		return
	end
	local isForbidden = f:IsForbidden()
	if isForbidden or MovAny.lForceForbidden[f:GetName()] then
		return true
	else
		return nil
	end
end

function MovAny:GetCharacterIndex()
	return GetRealmName().." "..UnitName("player")
end

function MovAny:ClearUserData(fn)
	self.userData[fn] = nil
	API:RemoveCustomElement(fn)
end

function MovAny:GetUserData(fn, noSymLink, create)
	if self.userData == nil then
		return nil
	end
	if not noSymLink and not self.userData[fn] and self.lTranslateSec[fn] then
		fn = self.lTranslateSec[fn]
	end
	if create and self.userData[fn] == nil then
		local ud = {name = fn}
		local e = API:AddElementIfNew(fn)
		MovAny.userData[fn] = ud
		e:SetUserData(ud)
		return ud
	else
		return MovAny.userData[fn]
	end
end

function MovAny.hShow(f, ...)
	if not f then
		return
	end
	if f.MAHidden then
		if MovAny:IsProtected(f) and InCombatLockdown() then
			local e = API:GetElement(f:GetName())
			if e ~= nil and e.userData then
				MovAny.pendingFrames[f:GetName()] = e
			end
		else
			f.MAHidden = nil
			f:Hide()
			f.MAHidden = true
		end
	end
end

--[[local hider = CreateFrame("Frame")
hider:Hide()]]

function MovAny:LockVisibility(f, dontHide)
	if not f then
		return
	end
	if f.MAHidden then
		return
	end
	f.MAHidden = true
	if not f.MAShowHook then
		hooksecurefunc(f, "Show", MovAny.hShow)
		f.MAShowHook = true
	end
	f.MAWasShown = MA_Q(f, "IsShown", false)
	if not dontHide and f.MAWasShown then
		f:Hide()
		--f.my_real_parent = MA_Q(f, "GetParent", UIParent)
		--f:SetParent(hider)
	end
end

function MovAny:UnlockVisibility(f)
	if not f then
		return
	end
	if not f.MAHidden then
		return
	end
	f.MAHidden = nil
	if f.MAWasShown then
		f.MAWasShown = nil
		f:Show()
	end
end

-- The addon that just called SetPoint, from the call stack: its folder name, or nil for the game's
-- own code (Blizzard_*) or this addon.
local function OtherAddonCaller()
	local stack = debugstack(3, 8, 0)
	-- (hidden when the call comes through the game's protected code: that's the game, not an addon)
	if type(stack) ~= "string" or (issecretvalue and issecretvalue(stack)) then
		return nil
	end
	for line in stack:gmatch("[^\n]+") do
		local folder = line:match("AddOns[/\\]([^/\\]+)[/\\]")
		if folder then
			if folder == ADDON_NAME or folder:match("^Blizzard_") then
				return nil
			end
			return folder
		end
	end
end

-- The windows the game lays out side by side (character, spellbook, quest log ...): with the
-- "Game arranges windows" option on, a moved one still gets pushed along when another opens - your
-- move is kept as an offset from wherever the game puts it (opt.slotOffset, in the frame's units).
function MovAny:ArrangesPanel(f)
	if MADB.noArrangePanels or not f then
		return false
	end
	local name = f.GetName and f:GetName()
	if name and UIPanelWindows and UIPanelWindows[name] then
		return true
	end
	return f.GetAttribute and f:GetAttribute("UIPanelLayout-defined") and true or false
end

-- "Edit Mode first" (MADB.editModeFirst): a frame Edit Mode can place (action bars, unit frames, the
-- minimap, the objective tracker ...) is left where Edit Mode puts it - MoveAnything doesn't place or
-- hold it, though it still scales, fades and hides it.
function MovAny:EditModeOwns(f)
	if not (MADB and MADB.editModeFirst) or not f then
		return false
	end
	return (type(f.systemInfo) == "table" or (f.system ~= nil and type(f.ApplySystemAnchor) == "function")) and true or false
end

-- Whichever moved a frame last wins: moved in Edit Mode (the frame selected there - dragged, its
-- arrow keys, the Edit Mode nudger), it's Edit Mode's place from then on, and MoveAnything lets go of
-- the place it had saved for it. Moved with MoveAnything again, MoveAnything's again.
function MovAny:EditModeMoving(f)
	if not (f and f.isSelected and f.systemInfo ~= nil) then
		return false
	end
	local em = EditModeManagerFrame
	if not (em and em.IsEditModeActive and em:IsEditModeActive()) then
		return false
	end
	-- (a MoveAnything mover on it: that's MoveAnything moving it)
	local fn = f.GetName and f:GetName()
	if fn and self.GetMoverByFrameName and self:GetMoverByFrameName(fn) then
		return false
	end
	return true
end

function MovAny:ReleaseToEditMode(f)
	if not f then
		return
	end
	f.MAPoint = nil
	local fn = f.GetName and f:GetName()
	local opt = fn and type(self.userData) == "table" and self.userData[fn]
	if type(opt) == "table" and opt.pos then
		opt.pos = nil
		opt.posHolder = nil
		self:UpdateGUIIfShown(true)
	end
end

-- The option switched: Edit Mode's frames back to Edit Mode's places (on), or to MoveAnything's (off).
function MovAny:ApplyEditModeFirst()
	if InCombatLockdown() then
		return
	end
	if MADB.editModeFirst then
		-- (Edit Mode puts them back itself: calling its ApplySystemAnchor from here would run Edit Mode's
		-- code as ours and taint it - buffs, party frames and action bars then fail on secret values)
		local any = false
		for name in pairs(self.userData or {}) do
			local f = _G[name]
			if type(f) == "table" and self:EditModeOwns(f) then
				self:UnlockPoint(f)
				any = true
			end
		end
		if any then
			print("|cff66bbffMoveAnything:|r /reload to put Edit Mode's frames back in Edit Mode's places.")
		end
	else
		self:SyncAllFrames()
	end
end

local function PanelManagerCaller()
	local stack = debugstack(3, 6, 0)
	return type(stack) == "string" and not (issecretvalue and issecretvalue(stack))
		and stack:find("UIParentPanelManager", 1, true) ~= nil
end

-- Where the game just put the window (its slot), noted; then your offset from it applied.
-- Returns true when it placed the frame.
local function PlaceInSlot(f, point, rel, relPoint, x, y)
	if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then
		return false
	end
	local left, top = f:GetLeft(), f:GetTop()
	if not (left and top) then
		return false
	end
	f.MASlotLT = { left, top }
	local fn = f:GetName()
	local opt = fn and MovAny.userData and MovAny.userData[fn]
	local off = opt and opt.slotOffset
	if not off then
		-- (no offset yet: from where you put it - the locked point - to this slot)
		local p = f.MAPoint
		f.MAPoint = nil
		MovAny:RawClearAllPoints(f)
		MovAny:RawSetPoint(f, unpack(p))
		local l1, t1 = f:GetLeft(), f:GetTop()
		f.MAPoint = p
		if not (l1 and t1) then
			return false
		end
		off = { l1 - left, t1 - top }
		if opt then
			opt.slotOffset = off
		end
	end
	local np = { point, rel or "UIParent", relPoint or point, x + off[1], y + off[2] }
	f.MAPoint = nil
	MovAny:RawClearAllPoints(f)
	MovAny:RawSetPoint(f, unpack(np))
	f.MAPoint = np
	return true
end

-- After a moved window's position is applied (a move, or the profile loading): its offset from the
-- slot it's in, when the game has placed it since it showed.
function MovAny:NoteSlotOffset(f, opt)
	if not (opt and f and f.MASlotLT and self:ArrangesPanel(f) and f:IsShown()) then
		return
	end
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then
		opt.slotOffset = { left - f.MASlotLT[1], top - f.MASlotLT[2] }
	end
end

function MovAny.hSetPoint(f, ...)
	if not f or not f.MAPoint then
		return
	end
	-- (Edit Mode first: its frames are where it puts them)
	if MovAny:EditModeOwns(f) then
		f.MAPoint = nil
		return
	end
	-- (moved in Edit Mode just now: Edit Mode's place - the last move wins)
	if MovAny:EditModeMoving(f) then
		MovAny:ReleaseToEditMode(f)
		return
	end
	-- (a window the game arranges, being placed by the game: pushed along, your offset kept)
	if MovAny:ArrangesPanel(f) and not (InCombatLockdown() and MovAny:IsProtected(f)) and PanelManagerCaller() then
		if PlaceInSlot(f, ...) then
			return
		end
	end
	-- (the game's "loot under mouse" places the loot window at the cursor each time it opens)
	if f == LootFrame and GetCVarBool and GetCVarBool("lootUnderMouse") then
		return
	end
	-- Another addon placing a locked frame wins this time, unless that's switched off in the options.
	-- The game's own repositioning (Edit Mode, window layout) is still undone.
	if not MADB.lockAgainstAddons and OtherAddonCaller() then
		return
	end
	local fn = f:GetName() or tostring(f)
	if InCombatLockdown() and MovAny:IsProtected(f) then
		MovAny.pendingActions[fn..":SetPoint"] = function()
			if MovAny:IsProtected(f) and InCombatLockdown() then
				return true
			end
			local p = f.MAPoint
			if p then
				f.MAPoint = nil
				MovAny:RawClearAllPoints(f)
				MovAny:RawSetPoint(f, unpack(p))
				f.MAPoint = p
			end
		end
	else
		local p = f.MAPoint
		f.MAPoint = nil
		MovAny:RawClearAllPoints(f)
		MovAny:RawSetPoint(f, unpack(p))
		f.MAPoint = p
	end
end

-- Placing a frame ourselves: Edit Mode's frames through their raw C calls. Their SetPoint and
-- ClearAllPoints are Edit Mode wrappers that also record snapping and tell Edit Mode the anchor
-- changed; run from addon code those writes are tainted, and Edit Mode's later layout passes (in
-- combat too) then fail on secret values or get blocked moving protected bars.
function MovAny:RawClearAllPoints(f)
	if f.ClearAllPointsBase then
		f:ClearAllPointsBase()
	else
		f:ClearAllPoints()
	end
end
function MovAny:RawSetPoint(f, ...)
	if f.SetPointBase then
		f:SetPointBase(...)
	elseif f.MASetPoint then
		f:MASetPoint(...)
	else
		f:SetPoint(...)
	end
end

-- point: the anchor to hold the frame to (read back from the frame when not given).
function MovAny:LockPoint(f, opt, point)
	if not f then
		return
	end
	if not f.MAPoint then
		if f:GetName() and (MovAny.lForcedLock[f:GetName()] or (opt and opt.forcedLock))  then
			if not f.MASetPoint then
				f.MASetPoint = f.SetPoint
				f.SetPoint = MovAny.fVoid
			end
		else
			if not f.MALockPointHook then
				hooksecurefunc(f, "SetPoint", MovAny.hSetPoint)
				f.MALockPointHook = true
			end
			if point then
				f.MAPoint = {unpack(point)}
			else
				local p = {f:GetPoint(1)}
				if issecretvalue and (issecretvalue(p[1]) or issecretvalue(p[2]) or issecretvalue(p[4]) or issecretvalue(p[5])) then
					return
				end
				f.MAPoint = p
			end
		end
	end
end

function MovAny:UnlockPoint(f)
	if not f then
		return
	end
	f.MAPoint = nil
end

function MovAny:LockParent(f)
	if not f then
		return
	end
	if not f.MAParented and not f.MAParentHook then
		hooksecurefunc(f, "SetParent", MovAny.hSetParent)
		f.MAParentHook = true
	end
	f.MAParented = MA_Q(f, "GetParent", UIParent)
end

function MovAny:UnlockParent(f)
	if not f then
		return
	end
	f.MAParented = nil
end

function MovAny.hSetParent(f, ...)
	if not f then
		return
	end
	if f.MAParented then
		if InCombatLockdown() and MovAny:IsProtected(f) then
			MovAny.pendingFrames[f:GetName()] = API:GetElement(f:GetName())
		else
			local p = f.MAParented
			MovAny:UnlockParent(f)
			f:SetParent(p)
			MovAny:LockParent(f)
		end
	end
end

function MovAny.hSetScale(f)
	if not f or not f.MAScaled then
		return
	end
	if MovAny:IsProtected(f) and InCombatLockdown() then
		local fn = f:GetName()
		if fn then
			MovAny.pendingFrames[fn] = API:GetElement(fn)
		end
	else
		MovAny:Rescale(f, f.MAScaled)
	end
end

function MovAny:LockScale(f)
	if not f then
		return
	end
	if f.SetScale and not f.MAScaled then
		if not f.MASetScaleHook then
			hooksecurefunc(f, "SetScale", MovAny.hSetScale)
			f.MASetScaleHook = true
		end
		f.MAScaled = MA_Q(f, "GetScale", 1)
	end
end

function MovAny:UnlockScale(f)
	if not f then
		return
	end
	f.MAScaled = nil
end

function MovAny:Rescale(f, scale)
	if not f then
		return
	end
	MovAny:UnlockScale(f)
	f:SetScale(scale)
	MovAny:LockScale(f)
end

function MovAny.hSyncIfScaled(self, f)
	if not f then
		return
	end
	if f.MAScaled and f:GetName() ~= nil then
		API:SyncElement(f:GetName())
	end
end

function MovAny:LockWH(f)
	if not f then
		return
	end
	if f.SetScale and not f.MAScaled then
		if not f.MAScaleHook then
			if f.SetWidth then
				hooksecurefunc(f, "SetWidth", MovAny.hSyncIfScaled)
			end
			if f.SetHeight then
				hooksecurefunc(f, "SetHeight", MovAny.hSyncIfScaled)
			end
			f.MAScaleHook = true
		end
		f.MAScaled = MA_Q(f, "GetScale", 1)
	end
end

function MovAny:HookFrame(e, f, dontUnanchor, runBeforeInteract)
	if not f then
		f = e.f
		if not f then
			return
		end
	end
	if InCombatLockdown() and MovAny:IsProtected(f) then
		return
	end
	if not self:IsValidObject(f) then
		return
	end
	if not runBeforeInteract and e and e.runBeforeInteract and e.runBeforeInteract() then
		return
	end
	local fn = f:GetName()
	local opt = self:GetUserData(fn, nil, true)
	if opt.name == nil then
		opt.name = fn
	end
	if opt.disabled then
		return
	end
	if f.MAOrgScale then
		self:UnlockScale(f)
		f:SetScale(f.MAOrgScale)
		f.MAOrgScale = nil
	end
	if f.MAOrgAlpha then
		f:SetAlpha(f.MAOrgAlpha)
		f.MAOrgAlpha = nil
	end
	if fn == "FocusFrame" then
		f.orgScale = MA_Q(f, "GetScale", 1)
		f.scale = MA_Q(f, "GetScale", 1)
	end
	if f.SetMovable and e and not e.noMove then
		if MA_Q(f, "IsUserPlaced", false) then
			f.MAWasUserPlaced = true
		end
		if MA_Q(f, "IsMovable", false) then
			f.MAWasMovable = true
		end
		if MA_Q(f, "IsResizable", false) then
			f.MAWasResizable = true
		end
		f:SetMovable(true)
	end
	f.MAE = e
	if not opt.orgPos and e and not e.noMove then
		self.Position:StoreOrgPoints(f, opt)
	end
	if not f.MAHooked then
		if f.OnMAHook and f:OnMAHook() ~= nil then
			return
		end
		f.MAHooked = true
	end
	if not dontUnanchor and e and not e.noUnanchorRelatives and not e.noMove then
		self:UnanchorRelatives(e, f, opt)
	end
	if self.DetachFromParent[fn] and not self.NoReparent[fn] and not f.MAOrgParent then
		f.MAOrgParent = MA_Q(f, "GetParent", UIParent)
		f:SetParent(_G[ self.DetachFromParent[fn] ])
		--self:LockParent(f)
	end
	if f.OnMAPostHook and f.OnMAPostHook(f) ~= nil then
		return
	end
	return opt
end

function MovAny:IsModified(fn, var, opt)
	if fn == nil then
		return
	end
	if type(fn) == "table" then
		fn = fn:GetName()
	end
	opt = opt or self:GetUserData(fn)
	if opt then
		if var then
			if opt[var] then
				return true
			end
		elseif opt.pos or opt.hidden or opt.scale ~= nil or opt.alpha ~= nil or opt.frameStrata ~= nil or opt.disableLayerArtwork ~= nil or opt.disableLayerBackground ~= nil or opt.disableLayerBorder ~= nil or opt.disableLayerHighlight ~= nil or opt.disableLayerOverlay ~= nil or opt.unregisterAllEvents ~= nil or opt.groups ~= nil or opt.forcedLock ~= nil or opt.sizeW ~= nil or opt.sizeH ~= nil or opt.textScale ~= nil or opt.headerScale ~= nil or opt.fade ~= nil or opt.whenOpen ~= nil or opt.textures ~= nil then
			return true
		end
	else
		if MovAny:GetMoverByFrameName(fn) then
			return true
		end
	end
	return false
end

function MovAny:AttachMover(fn, displayName)
	local f = _G[fn]
	if self:ErrorNotInCombat(f) then
		return
	end
	local e = API:AddElementIfNew(fn)
	if e.unsupported then
		string.format(MOVANY.UNSUPPORTED_FRAME, fn)
		return
	end
	if e.noMove and e.noScale and e.noAlpha then
		maPrint(string.format(MOVANY.FRAME_VISIBILITY_ONLY, fn))
		return
	end
	if e.onlyOnceCreated and (f == nil or not MA_Q(f, "IsShown", false)) then
		maPrint(string.format(MOVANY.ONLY_ONCE_CREATED, fn))
		return
	end
	if e and e.refuseSync then
		if type(e.refuseSync) == "string" then
			maPrint(string.format(e.refuseSync, fn))
		end
		return
	end
	if f and type(f) ~= "table" then
		maPrint(string.format(MOVANY.ERROR_NOT_A_TABLE, fn))
		return
	end
	if not self:GetMoverByFrame(f) then
		if e then
			if e.runOnce then
				if not e:runOnce() then
					e.runOnce = nil
				else
					return
				end
			end
			if e.runBeforeInteract and e:runBeforeInteract() then
				return
			end
		end
		local created = nil
		local handled = nil
		if e then
			if e.create and _G[fn] == nil then
				f = CreateFrame("Frame", fn, UIParent, e.create)
				created = true
			else
				f = _G[fn]
			end
		end
		if f and fn ~= f:GetName() then
			fn = f:GetName()
			f = _G[fn]
			e = API:GetElement(fn)
		end
		self.lastFrameName = fn
		if self:IsValidObject(f) then
			local mover = self:GetAvailableMover()
			mover.tagged = f
			if f.OnMAAttach then
				f.OnMAAttach(f, mover)
			end
			API:AddElementIfNew(fn, displayName)
			if self:HookFrame(e, f) then
				if self:AttachMoverToFrame(mover, f) then
					handled = true
					mover.createdTagged = created
					if f.OnMAPostAttach then
						f.OnMAPostAttach(f, mover)
					end
					self:UpdateGUIIfShown()
				end
			end
		end
		if e and e.runAfterInteract then
			e:runAfterInteract(handled)
		end
		return true
	end
end

function MovAny:GetAvailableMover()
	local f
	for id = 1, 1000000, 1 do
		f = _G[self.moverPrefix..id]
		if not f then
			f = CreateFrame("Frame", self.moverPrefix..id, UIParent, "MAMoverTemplate")
			f:SetID(id)
			break
		end
		if not f.tagged then
			break
		end
	end
	if f then
		tinsert(self.movers, f)
		return f
	end
end

function MovAny:GetDefaultFrameParent(f)
	local c = f
	while c and c ~= UIParent and c ~= nil do
		if c.GetName and c:GetName() ~= nil and c:GetName() ~= "" then
			local maParent = c.MAParent
			if maParent then
				if type(maParent) == "string" then
					maParent = self:CreateVM(maParent)
				end
				return maParent
			end
			local transName = self:Translate(c:GetName(),true,true)
			if self:IsModified(transName) then
				return _G[ transName ]
			else
				local frame = API:GetElement(transName)
				if frame and not frame.unsupported then
					return _G[frame.name]
				end
			end
		end
		c = MA_Q(c, "GetParent", UIParent)
	end
	return nil
end

function MovAny:GetTopFrameParent(f)
	local c = f
	local l = nil
	local ln
	local n
	while c and c ~= UIParent do
		if MA_Q(c, "IsToplevel", false) then
			n = c:GetName()
			if n ~= nil and n ~= "" then
				return c
			elseif ln ~= nil then
				return ln
			else
				maPrint(MOVANY.NO_NAMED_FRAMES_FOUND)
				return nil
			end
		end
		l = c
		n = c:GetName()
		if n ~= nil and n ~= "" then
			ln = c
		end
		c = MA_Q(c, "GetParent", UIParent)
	end
	if c == UIParent then
		return l
	end
	return nil
end

function MovAny:ToggleMove(fn)
	local ret = nil
	if self:GetMoverByFrame(fn) then
		ret = self:StopMoving(fn)
	else
		ret = self:AttachMover(fn)
	end
	self.lastFrameName = fn
	self:UpdateGUIIfShown(true)
	return ret
end

-- A frame that can only be hidden (no moving, scaling or fading): no mover - it just hides.
function MovAny:IsVisibilityOnly(fn)
	if type(fn) == "table" then fn = fn.GetName and fn:GetName() end
	if not fn then return false end
	local e = API:GetElement(fn)
	return e and e.noMove and e.noScale and e.noAlpha and true or false
end

function MovAny:ToggleHide(fn)
	local ret = nil
	local f = _G[fn]
	if f and type(f) ~= "table" then
		maPrint(string.format(MOVANY.ERROR_NOT_A_TABLE, fn))
		return
	end
	if f and fn ~= f:GetName() then
		fn = f:GetName()
	end
	if not self:IsVisibilityOnly(fn) then
		self:AttachMover(fn)
	end
	local opt = self:GetUserData(fn, nil, true)
	if not f or not opt.hidden then
		ret = self:HideFrame(fn)
	else
		ret = self:ShowFrame(fn)
	end
	self.lastFrameName = fn
	self:UpdateGUIIfShown(true)
	return ret
end

-- X: bindings
-- The name of the movable frame under the mouse (a mover gives its frame; a part of a frame gives
-- the frame it belongs to), or nil.
function MovAny:GetFrameNameAtCursor()
	local obj = MouseFocus()
	while obj and self:IsMAFrame(obj:GetName()) do
		if self:IsMover(obj:GetName()) then
			obj = obj.tagged
		elseif not self:IsValidObject(obj, true) then
			obj = MA_Q(obj, "GetParent", UIParent)
			if obj == UIParent then
				return
			end
		else
			break
		end
	end
	if not obj or obj == WorldFrame or obj == UIParent or not obj.GetName then
		return
	end
	local name = obj:GetName()
	local transName = self:Translate(name, 1)
	if transName ~= name then
		return transName
	end
	local p = MA_Q(obj, "GetParent", UIParent)
	-- (a minimap button moves on its own)
	if (p == MinimapBackdrop or p == Minimap or p == MinimapCluster) and obj ~= Minimap then
		return name
	end
	local found = self:GetDefaultFrameParent(obj) or self:GetTopFrameParent(obj)
	if found then
		return found:GetName()
	end
	return name
end

function MovAny:SafeMoveFrameAtCursor()
	local name = self:GetFrameNameAtCursor()
	if name then
		self:ToggleMove(name)
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:MoveFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	if self:IsMAFrame(obj:GetName()) then
		if self:IsMover(obj:GetName()) and obj.tagged then
			obj = obj.tagged
		elseif not self:IsValidObject(obj) then
			return
		end
	end
	if not self:IsModified(obj:GetName()) and obj.MAParent then
		self:ToggleMove(type(obj.MAParent== "string") and obj.MAParent or obj.MAParent:GetName())
	else
		local transName = self:Translate(obj:GetName(), true, true)
		if transName ~= obj:GetName() then
			self:ToggleMove(transName)
		elseif obj and obj ~= WorldFrame and obj ~= UIParent and obj:GetName() then
			self:ToggleMove(obj:GetName())
		end
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:SafeHideFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	while true do
		if self:IsMAFrame(obj:GetName()) then
			if self:IsMover(obj:GetName()) and obj.tagged then
				obj = obj.tagged
			elseif not self:IsValidObject(obj, true) then
				obj = MA_Q(obj, "GetParent", UIParent)
			end
		end
		local transName = self:Translate(obj:GetName(), 1)
		if transName ~= obj:GetName() then
			self:ToggleHide(transName)
			break
		end
		local objTest = self:GetDefaultFrameParent(obj)
		if objTest then
			self:ToggleHide(objTest:GetName())
			break
		end
		objTest = self:GetTopFrameParent(obj)
		if objTest then
			API:AddElementIfNew(objTest:GetName())
			self:ToggleHide(objTest:GetName())
			break
		end
		if obj and obj ~= WorldFrame and obj ~= UIParent then
			API:AddElementIfNew(obj:GetName())
			self:ToggleHide(obj:GetName())
			break
		end
		break
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:HideFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	if self:IsMAFrame(obj:GetName()) then
		if self:IsMover(obj:GetName()) and obj.tagged then
			obj = obj.tagged
		else
			return
		end
	end
	if not self:IsModified(obj:GetName()) and obj.MAParent then
		self:ToggleHide(type(obj.MAParent== "string") and obj.MAParent or obj.MAParent:GetName())
	else
		local transName = self:Translate(obj:GetName(), true, true)
		if transName ~= obj:GetName() then
			self:ToggleHide(transName)
		elseif obj and obj ~= WorldFrame and obj ~= UIParent and obj:GetName() then
			self:ToggleHide(obj:GetName())
		end
	end

	self:UpdateGUIIfShown(true)
end

function MovAny:SafeResetFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	local fn = obj:GetName()
	while true do
		if fn and self.userData[fn] then
			self:ResetFrameConfirm(fn)
			break
		end
		if self:IsMAFrame(fn) then
			if self:IsMover(fn) and obj.tagged then
				obj = obj.tagged
				self:ResetFrameConfirm(obj:GetName())
				break
			elseif not self:IsValidObject(obj, true) then
				obj = MA_Q(obj, "GetParent", UIParent)
			end
			fn = obj:GetName()
		end
		local transName = self:Translate(fn, 1)
		if transName ~= fn and self.userData[fn] then
			self:ResetFrameConfirm(fn)
			break
		end
		local objTest = self:GetDefaultFrameParent(obj)
		if objTest and self.userData[ objTest:GetName() ] then
			self:ResetFrameConfirm(objTest:GetName())
			break
		end
		objTest = self:GetTopFrameParent(obj)
		if objTest and self.userData[ objTest:GetName() ] then
			self:ResetFrameConfirm(objTest:GetName())
			break
		end
		if obj and obj ~= WorldFrame and obj ~= UIParent and self.userData[fn] then
			self:ResetFrameConfirm(fn)
			break
		end
		break
	end
end

function MovAny:ResetFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	if self:IsMAFrame(obj:GetName()) then
		if self:IsMover(obj:GetName()) and obj.tagged then
			obj = obj.tagged
		else
			return
		end
	end
	if InCombatLockdown() and MovAny:IsProtected(obj) then
		self:ErrorNotInCombat(obj)
		return
	end
	local fn
	if not self:IsModified(obj:GetName()) and obj.MAParent then
		fn = type(obj.MAParent == "string") and obj.MAParent or obj.MAParent:GetName()
	else
		fn = self:Translate(obj:GetName(), true, true)
	end
	if fn and self.userData[fn] then
		self:ResetFrameConfirm(fn)
	end
end

function MovAny:SafeMAFEFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	while true and obj do
		while true and obj do
			if self:IsMAFrame(obj:GetName()) then
				if self:IsMover(obj:GetName()) then
					if obj.tagged then
						obj = obj.tagged
					else
						return
					end
				elseif not self:IsValidObject(obj, true) then
					obj = MA_Q(obj, "GetParent", UIParent)
					if not obj or obj == UIParent then
						return
					end
				else
					break
				end
			else
				break
			end
		end
		local transName = self:Translate(obj:GetName(), 1)
		if transName ~= obj:GetName() then
			self:FrameEditor(transName)
			break
		end
		local p = MA_Q(obj, "GetParent", UIParent)
		-- check for minimap button
		if (p == MinimapBackdrop or p == Minimap or p == MinimapCluster) and obj ~= Minimap then
			self:FrameEditor(obj:GetName())
			break
		end
		local objTest = self:GetDefaultFrameParent(obj)
		if objTest then
			self:FrameEditor(objTest:GetName())
			break
		end
		objTest = self:GetTopFrameParent(obj)
		if objTest then
			self:FrameEditor(objTest:GetName())
			break
		end
		if obj and obj ~= WorldFrame and obj ~= UIParent and obj.GetName then
			self:FrameEditor(obj:GetName())
		end
		break
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:MAFEFrameAtCursor()
	local obj = MouseFocus()
	if not obj then
		return
	end
	if self:IsMAFrame(obj:GetName()) then
		if self:IsMover(obj:GetName()) and obj.tagged then
			obj = obj.tagged
		elseif not self:IsValidObject(obj) then
			return
		end
	end
	if not self:IsModified(obj:GetName()) and obj.MAParent then
		self:FrameEditor(type(obj.MAParent== "string") and obj.MAParent or obj.MAParent:GetName())
	else
		local transName = self:Translate(obj:GetName(), true, true)
		if transName ~= obj:GetName() then
			self:FrameEditor(transName)
		elseif obj and obj ~= WorldFrame and obj ~= UIParent and obj:GetName() then
			self:FrameEditor(obj:GetName())
		end
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:IsMover(fn)
	if fn ~= nil and string.match(fn, "^"..self.moverPrefix.."[0-9]+$") ~= nil then
		return true
	end
end

function MovAny:IsMAFrame(fn)
	if fn ~= nil and (string.match(fn, "^MoveAnything") ~= nil or string.match(fn, "^MA") ~= nil) then
		return true
	end
end

function MovAny:IsContainer(fn)
	if type(fn) == "string" and string.match(fn, "^ContainerFrame[1-9][0-9]*$") then
		return true
	end
end

function MovAny:Translate(f, secondary, nofirst)
	if not nofirst and self.lTranslate[f] then
		return self.lTranslate[f]
	end
	if secondary and self.lTranslateSec[f] then
		return self.lTranslateSec[f]
	end
	if f == "last" then
		return MovAny.lastFrameName
	else
		return f
	end
end

function MovAny:ToggleMovers()
	if _G.MAOptionsToggleMovers:GetChecked() then
		local protected = { }
		for i, v in ipairs(self.minimizedMovers) do
			if InCombatLockdown() and self:IsProtected(v) then
				tinsert(protected, v)
			else
				self:AttachMover(v:GetName())
			end
		end
		table.wipe(self.minimizedMovers)
		self.minimizedMovers = protected
	else
		for i, v in ipairs(MA_tcopy(self.movers)) do
			tinsert(self.minimizedMovers, v.tagged)
			self:StopMoving(v.tagged:GetName())
		end
	end
end

function MovAny:GetMoverByFrame(f)
	if not f then
		return
	end
	if type(f) == "string" then
		f = _G[f]
	end
	for i, m in ipairs(self.movers) do
		if type(m) == "table" and MA_Q(m, "IsShown", false) and m.tagged == f then
			return m
		end
	end
	return nil
end

function MovAny:GetMoverByFrameName(fn)
	if not fn then
		return
	end
	if type(fn) == "table" then
		fn = fn:GetName()
	end
	for i, m in ipairs(self.movers) do
		if type(m) == "table" and MA_Q(m, "IsShown", false) and m.tagged and m.tagged:GetName() == fn then
			return m
		end
	end
	return nil
end

function MovAny:AttachMoverToFrame(mover, f)
	if f.MAHidden == true then
		return
	end
	self:UnlockPoint(f)
	local e = f.MAE
	if not e then
		self:DetachMover(mover)
		return
	end
	mover.MAE = e
	local opt = e.userData or MovAny:GetUserData(e.name, nil, true)
	mover.displayName = e.displayName or f:GetName()
	f.MAMover = mover
	if f.OnMAMoving then
		if not f:OnMAMoving() then
			self:DetachMover(mover)
			return
		end
	end
	local x, y = 0, 0
	mover.attaching = true
	mover.dontUpdate = nil
	if f.IsClampedToScreen then
		mover:SetClampedToScreen(MA_Q(f, "IsClampedToScreen", false))
	end
	opt.disabled = nil
	-- Placed by screen position, never anchored to the frame: anchoring to some frames is refused
	-- (the target cast bar carries hidden state from the target's buffs, which would pass to the mover).
	local ratio = MA_EffectiveScale(f) / mover:GetEffectiveScale()
	local w, h = f:GetWidth(), f:GetHeight()
	if issecretvalue and (issecretvalue(w) or issecretvalue(h)) then
		w, h = 150, 10  -- (the target / focus cast bar size)
	end
	mover:SetWidth(math.max(8, w * ratio))
	mover:SetHeight(math.max(8, h * ratio))
	mover:ClearAllPoints()
	local left, bottom = f:GetLeft(), f:GetBottom()
	if issecretvalue and (issecretvalue(left) or issecretvalue(bottom)) then
		left, bottom = nil, nil
	end
	if opt.posHolder and opt.pos then
		mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", opt.pos[4], opt.pos[5])
	elseif left and bottom then
		mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * ratio, bottom * ratio)
	elseif opt.pos and opt.pos[1] == "BOTTOMLEFT" and opt.pos[2] == "UIParent" and opt.pos[3] == "BOTTOMLEFT" then
		-- (position hidden: open where it was saved)
		mover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", opt.pos[4] * ratio, opt.pos[5] * ratio)
	else
		-- (position hidden and never moved: just under the frame it belongs to)
		local parent = MA_Q(f, "GetParent", UIParent)
		local pl, pb = MovAny.ScreenRect(parent)
		if pl and parent ~= UIParent then
			local s = mover:GetEffectiveScale()
			mover:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pl / s, pb / s)
		else
			mover:SetPoint("CENTER", UIParent, "CENTER")
		end
	end
	if f.GetFrameLevel then
		mover:SetFrameLevel(MA_Q(f, "GetFrameLevel", 1) + 1)
	end
	if not e.noMove then
		if not opt.pos then
			opt.pos = self:GetRelativePoint(self.Position:GetFirstOrgPoint(opt), f)
		end
		local p = self:GetRelativePoint({"BOTTOMLEFT", UIParent, "BOTTOMLEFT"}, mover)
		mover:ClearAllPoints()
		mover:SetPoint(unpack(p))
		mover.MAStartPoint = self:GetRelativePoint({"BOTTOMLEFT", UIParent, "BOTTOMLEFT"}, f)
		if f.GetScale then
			mover.MAStartScale = MA_Q(f, "GetScale", 1)
		end
		local keepSize = self:KeepAnchoredSize(f)
		MovAny:RawClearAllPoints(f)
		if f.MASetPoint then
			f:MASetPoint("BOTTOMLEFT", mover, "BOTTOMLEFT", 0, 0)
		else
			MovAny:RawSetPoint(f, "BOTTOMLEFT", mover, "BOTTOMLEFT", 0, 0)
			self:LockPoint(f, nil, {"BOTTOMLEFT", mover, "BOTTOMLEFT", 0, 0})
		end
		keepSize()
		f.orgX = x
		f.orgY = y
	end
	mover.tagged = f
	local label = _G[ mover:GetName().."BackdropInfoLabel"]
	label:Hide()
	label:ClearAllPoints()
	label:SetPoint("CENTER", label:GetParent(), "CENTER", 0, 0)
	mover:Show()
	mover.attaching = nil
	return true
end

-- Every mover off its frame (each frame keeps where it was put; protected ones stay on in combat).
function MovAny:DetachAllMovers()
	local list = {}
	for _, m in ipairs(self.movers) do
		list[#list + 1] = m
	end
	for _, m in ipairs(list) do
		if m.tagged and not self:ErrorNotInCombat(m.tagged, true) then
			self:DetachMover(m)
		end
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:DetachMover(mover)
	mover.detaching = true
	local f = mover.tagged
	if mover.tagged and not mover.attaching and not f.MAHidden then
		if mover.MAE and not mover.MAE.noMove and not mover.dontUpdate then
			if mover.MAStartPoint then
				self:MoverUpdatePosition(mover)
			end
			self.Position:Apply(mover.MAE, f)
		end
		if mover.createdTagged then
			mover.tagged:Hide()
		end
		if f.OnMADetach then
			f.OnMADetach(f, mover)
		end
	end
	mover:Hide()
	mover.tagged = nil
	mover.attaching = nil
	mover.infoShown = nil
	mover.MAE = nil
	mover.MAStartPoint = nil
	mover.MAStartScale = nil
	mover.dontUpdate = nil
	if f and f.MAMover == mover then
		f.MAMover = nil
	end
	for i, m in ipairs(self.movers) do
		if m == mover then
			tremove(self.movers, i)
		end
	end
	if self.currentMover == mover then
		self:NudgerChangeMover(1)
	else
		self:NudgerFrameRefresh()
	end
	mover.detaching = nil
end

function MovAny:StopMoving(fn)
	local mover = self:GetMoverByFrame(fn)
	if mover and not self:ErrorNotInCombat(_G[fn]) then
		self:DetachMover(mover)
		self:UpdateGUIIfShown()
	end
end

function MovAny:ResetFrameConfirm(fn)
	local f = _G[fn]
	if InCombatLockdown() and self:IsProtected(f) then
		self:ErrorNotInCombat(f)
		return
	end
	if self.resetConfirm == fn and self.resetConfirmTime + 5 >= time() then
		self.resetConfirm = nil
		maPrint(string.format(MOVANY.RESETTING_FRAME, fn))
		self:ResetFrame(fn)
		return true
	else
		self.resetConfirm = fn
		self.resetConfirmTime = time()
		maPrint(string.format(MOVANY.RESET_FRAME_CONFIRM, fn))
	end
end

function MovAny:ResetFrame(f, dontUpdate, readOnly)
	if not f then
		return
	end
	local fn
	if type(f) == "string" then
		fn = f
		f = _G[fn]
	elseif f and f.GetName then
		fn = f:GetName()
	end
	if not fn then
		return
	end
	if self:ErrorNotInCombat(f) or (InCombatLockdown() and f and self:IsProtected(f)) then
		return
	end
	if not readOnly then
		self:ShowFrame(f)
	else
		self:ShowFrame(f, true, true)
	end
	self:StopMoving(fn)
	self.lastFrameName = fn
	if not f then
		if not readOnly then
			self:ClearUserData(fn)
		end
		if not dontUpdate then
			self:UpdateGUIIfShown(true)
		end
		return
	end
	local e = API:GetElement(fn)
	local opt = e.userData or self:GetUserData(fn)
	if opt == nil then
		opt = { }
	end
	if f.MAHooked then
		e:Reset(f, readOnly, opt)
	end
	if not readOnly then
		e:SetUserData(nil)
		self:ClearUserData(fn)
	end
	if f.attachedChildren then
		table.wipe(f.attachedChildren)
	end
	if not dontUpdate then
		if f:GetObjectType() ~= "Texture" and f:GetObjectType() ~= "FontString" then
			-- (movable again afterwards if it was - an Edit Mode frame always: Edit Mode drags it)
			local wasMovable = MA_Q(f, "IsMovable", false) or (f.Selection ~= nil and f.systemInfo ~= nil)
			f:SetMovable(true)
			f:SetUserPlaced(false)
			f:SetMovable(wasMovable and true or false)
		end
		self:UpdateGUIIfShown(true)
	end
end

function MovAny:ToggleGUI()
	if MAOptions:IsShown() then
		MAOptions:Hide()
	else
		MAOptions:Show()
	end
end

function MovAny:OnMoveCheck(button)
	local fn = API:GetItem(button:GetParent().idx).name
	if not self:ToggleMove(fn) then
		local f = _G[fn]
		if self:IsProtected(f) and not InCombatLockdown() then
			button:SetChecked(nil)
		end
	end
end

function MovAny:OnHideCheck(button)
	local fn = API:GetItem(button:GetParent().idx).name
	if not self:ToggleHide(fn) then
		local f = _G[fn]
		if self:IsProtected(f) and not InCombatLockdown() then
			button:SetChecked(nil)
		end
	end
end

function MovAny:OnResetCheck(button)
	local fn = API:GetItem(button:GetParent().idx).name
	local f =  _G[fn]
	if f then
		if fn ~= f:GetName() then
			fn = f:GetName()
			f = _G[fn]
		end
		if MovAny:ErrorNotInCombat(f) then
			return
		end
	end
	MovAny:ResetFrame(f or fn)
end

function MovAny:HideFrame(f, readOnly)
	if not self:IsModified(f) and not self:IsVisibilityOnly(f) then
		return
	end
	local fn
	if type(f) == "string" then
		fn = f
		f = _G[fn]
	end
	if self:ErrorNotInCombat(f) then
		return
	end
	if not f then
		if self.lVirtualMovers[fn] then
			f = self:CreateVM(fn)
		else
			return
		end
	end
	if not fn then
		fn = f:GetName()
	end
	API:AddElementIfNew(fn)
	if fn == "CompactRaidFrameManager" and f and CompactRaidFrameContainer then
		f:UnregisterAllEvents()
		CompactRaidFrameContainer:SetParent(UIParent)
	end
	local e = API:GetElement(fn)
	local mover = self:GetMoverByFrame(f)
	if mover then
		self:DetachMover(mover)
	end
	local opt
	if readOnly then
		opt = { }
	else
		opt = self:GetUserData(fn, nil, true)
		opt.hidden = true
	end
	if not f then
		return true
	end
	if not self:IsValidObject(f) or not self:HookFrame(e, f) or self:ErrorNotInCombat(f) then
		return
	end
	f.MAWasShown = MA_Q(f, "IsShown", false)
	if f.GetAttribute then
		opt.unit = f:GetAttribute("unit")
		if opt.unit then
			f:SetAttribute("unit", nil)
		end
	end
	if e and e.hideList then
		for hIndex, hideEntry in pairs(e.hideList) do
			local val = _G[hideEntry[1]]
			local hideType
			for i = 2, table.getn(hideEntry) do
				hideType = hideEntry[ i ]
				if type(hideType) == "function" then
					hideType(nil)
				elseif hideType == "DISABLEMOUSE" then
					val:EnableMouse(nil)
				elseif hideType == "FRAME" then
					self:LockVisibility(val)
				elseif hideType == "WH" then
					self:StopMoving(fn)
					val:SetWidth(1)
					val:SetHeight(1)
				else
					val:DisableDrawLayer(hideType)
				end
			end
		end
	elseif e and e.hideUsingWH then
		self:StopMoving(fn)
		f:SetWidth(1)
		f:SetHeight(1)
		self:LockVisibility(f)
	else
		self:LockVisibility(f)
	end
	if f.OnMAHide then
		f.OnMAHide(f, true)
	end
	return true
end

function MovAny:ShowFrame(f, readOnly, dontHook)
	local fn
	if type(f) == "string" then
		fn = f
		f = _G[f]
	end
	if self:ErrorNotInCombat(f) then
		return
	end
	if not f then
		if self.lVirtualMovers[fn] then
			f = self:CreateVM(fn)
		else
			return
		end
	end
	if not fn then
		fn = f:GetName()
	end
	API:AddElementIfNew(fn)
	if fn == "CompactRaidFrameManager" and f and CompactRaidFrameContainer then
		f:RegisterEvent("DISPLAY_SIZE_CHANGED")
		f:RegisterEvent("UI_SCALE_CHANGED")
		f:RegisterEvent("GROUP_ROSTER_UPDATE")
		f:RegisterEvent("UNIT_FLAGS")
		f:RegisterEvent("PLAYER_FLAGS_CHANGED")
		f:RegisterEvent("PLAYER_ENTERING_WORLD")
		f:RegisterEvent("PARTY_LEADER_CHANGED")
		f:RegisterEvent("RAID_TARGET_UPDATE")
		f:RegisterEvent("PLAYER_TARGET_CHANGED")
		CompactRaidFrameContainer:ClearAllPoints()
		CompactRaidFrameContainer:SetParent(f)
		MovAny:UnlockPoint(CompactRaidFrameContainer)
		CompactRaidFrameContainer:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, - 7)
	end
	local e = API:GetElement(fn)
	local opt = self:GetUserData(fn, nil, true)
	if not readOnly and opt then
		opt.hidden = nil
		opt.unit = nil
	end
	if not f then
		self:VerifyFrameData(fn)
		return true
	end
	if not self:IsValidObject(f) or (not dontHook and not self:HookFrame(e, f)) or self:ErrorNotInCombat(f) then
		return
	end
	if opt ~= nil and opt.unit and f.SetAttribute then
		f:SetAttribute("unit", opt.unit)
	end
	if e and e.hideList then
		for hIndex, hideEntry in pairs(e.hideList) do
			local val = _G[hideEntry[1]]
			for i = 2, table.getn(hideEntry) do
				local hideType = hideEntry[i]
				if type(hideType) == "function" then
					hideType(true)
				elseif hideType == "DISABLEMOUSE" then
					val:EnableMouse(true)
				elseif hideType == "FRAME" then
					self:UnlockVisibility(val)
				elseif hideType == "WH" then
					if type(opt.orgWidth) == "number" then
						val:SetWidth(opt.orgWidth)
					end
					if type(opt.orgHeight) == "number" then
						val:SetHeight(opt.orgHeight)
					end
				else
					val:EnableDrawLayer(hideType)
				end
			end
		end
		self.Layers:Apply(e, f)
	elseif e and e.hideUsingWH then
		if type(opt.orgWidth) == "number" then
			f:SetWidth(opt.orgWidth)
		end
		if type(opt.orgHeight) == "number" then
			f:SetHeight(opt.orgHeight)
		end
		self:UnlockVisibility(f)
	else
		self:UnlockVisibility(f)
	end
	if f.OnMAHide then
		f.OnMAHide(f, nil)
	end
	self:VerifyFrameData(fn)
	return true
end

function MovAny:OnCheckToggleCategories(button)
	local state = button:GetChecked()
	if state then
		self.collapsed = true
	else
		self.collapsed = nil
	end
	for i, v in pairs(API.cats) do
		v.collapsed = state
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:OnCheckToggleModifiedFramesOnly(button)
	local state = button:GetChecked()
	if state then
		MADB.modifiedFramesOnly = true
	else
		MADB.modifiedFramesOnly = nil
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:GroupMove(sender, groups, x, y)
	local f, e, mover
	for g in pairs(groups) do
		for fn, opt in pairs(self.userData) do
			if fn ~= sender.name and type(opt.groups) == "table" and opt.groups[g] and type(opt.pos) == "table" then
				f = _G[fn]
				if f then
					mover = self:GetMoverByFrame(f)
					if mover then
						mover.attaching = true
						self:DetachMover(mover)
					end
					e = API:GetElement(fn)
					if e and e:IsModified("pos") then
						opt.pos[4] = opt.pos[4] + (x / MA_Q(f, "GetScale", 1))
						opt.pos[5] = opt.pos[5] + (y / MA_Q(f, "GetScale", 1))
						self.Position:Apply(e, f)
					end
					if mover then
						self:AttachMover(fn)
					end
				end
			end
		end
	end
end

function MovAny:GroupScale(sender, groups, scaleMod, scale, dir)
	local f, e, mover
	for g in pairs(groups) do
		for fn, opt in pairs(self.userData) do
			if fn ~= sender.name and type(opt.groups) == "table" and opt.groups[g] then
				f = _G[fn]
				if f then
					mover = self:GetMoverByFrame(f)
					if mover then
						self:DetachMover(mover)
					end
				end
				e = API:GetElement(fn)
				local orgScale = opt.scale or (f and MA_Q(f, "GetScale", 1) or 1)
				if not e.scaleWH then
					if opt.pos then
						opt.pos[4] = opt.pos[4] * orgScale
						opt.pos[5] = opt.pos[5] * orgScale
					end
					opt.scale = orgScale + scaleMod
					if opt.pos then
						opt.pos[4] = opt.pos[4] / opt.scale
						opt.pos[5] = opt.pos[5] / opt.scale
					end
				else
					if f then
						if type(opt.orgWidth) ~= "number" then
							opt.orgWidth = MA_Q(f, "GetWidth", 150)
						end
						if type(opt.orgHeight) ~= "number" then
							opt.orgHeight = MA_Q(f, "GetHeight", 10)
						end
					end
					if dir == 0 then
						if type(opt.width) ~= "number" then
							opt.width = opt.orgWidth
						end
						if type(opt.width) == "number" then
							opt.width = opt.width * (1 + scaleMod)
						end
					elseif dir == 1 then
						if type(opt.height) ~= "number" then
							opt.height = opt.orgHeight
						end
						if type(opt.height) == "number" then
							opt.height = opt.height * (1 + scaleMod)
						end
					end
				end
				if f then
					self.Scale:Apply(e, f)
					if opt.pos then
						self.Position:Apply(e, f)
					end
					if mover then
						self:AttachMover(fn)
					end
				end
			end
		end
	end
end

function MovAny:GroupAlpha(sender, groups, alphaMod, alpha)
	local f, e, fAlpha, mover
	for g in pairs(groups) do
		for fn, opt in pairs(self.userData) do
			if fn ~= sender.name and type(opt.groups) == "table" and opt.groups[g] then
				f = _G[fn]
				if f then
					mover = self:GetMoverByFrame(f)
					if mover then
						self:DetachMover(mover)
					end
				end
				e = API:GetElement(fn)
				if not opt.alpha then
					fAlpha = (f and (f.GetAlpha and MA_Q(f, "GetAlpha", 1) or 1) + alphaMod) or alpha
				else
					fAlpha = opt.alpha + alphaMod
				end
				if fAlpha < 0 then
					fAlpha = 0
				elseif fAlpha > 1 then
					fAlpha = 1
				end
				opt.alpha = fAlpha
				self.Alpha:Apply(e, f)
				if mover then
					self:AttachMover(fn)
				end
			end
		end
	end
end

function MovAny:GroupBackdropAlpha(sender, groups, alphaMod, alpha)
	local f, e, fAlpha, mover
	for g in pairs(groups) do
		for fn, opt in pairs(self.userData) do
			if fn ~= sender.name and type(opt.groups) == "table" and opt.groups[g] then
				f = _G[fn]
				if f then
					mover = self:GetMoverByFrame(f)
					if mover then
						self:DetachMover(mover)
					end
				end
				e = API:GetElement(fn)
				if not opt.backdropAlpha then
					local _
					_, _, _, fAlpha = f:GetBackdropColor()
					fAlpha = fAlpha or alpha
				else
					fAlpha = opt.backdropAlpha + alphaMod
				end
				if fAlpha < 0 then
					fAlpha = 0
				elseif fAlpha > 1 then
					fAlpha = 1
				end
				opt.backdropAlpha = fAlpha
				self.Alpha:Apply(e, f)
				if mover then
					self:AttachMover(fn)
				end
			end
		end
	end
end

function MovAny:GroupLayers(sender, groups, layer, opt)
	local f, e
	for g in pairs(groups) do
		for fn, fOpt in pairs(self.userData) do
			if fn ~= sender.name and fOpt.groups and fOpt.groups[g] then
				f = _G[fn]
				if f then
					e = API:GetElement(fn)
					self.Layers:Reset(e, f, true, fOpt)
				end
				fOpt[layer] = opt[layer]
				if f then
					self.Layers:Apply(e, f, fOpt)
				end
			end
		end
	end
end

function MovAny:MoverUpdatePosition(mover)
	if mover.attaching then
		return
	end
	if mover.tagged then
		if not mover.MAE or mover.MAE.noMove then
			return
		end
		local f = mover.tagged
		local opt = mover.MAE.userData
		local held = opt.posHolder or self:GeometryHidden(f)
		local p = self:GetRelativePoint({"BOTTOMLEFT", "UIParent", "BOTTOMLEFT"}, f)
		if not held and mover.MAStartPoint and (mover.MAStartPoint[1] == p[1] and mover.MAStartPoint[2] == p[2] and mover.MAStartPoint[3] == p[3] and (mover.MAStartPoint[4] * (mover.MAStartScale or 1)) == p[4]  and (mover.MAStartPoint[5] * (mover.MAStartScale or 1)) == p[5]) then
			return
		end
		p = self:GetRelativePoint(opt.pos or self.Position:GetFirstOrgPoint(opt) or {"BOTTOMLEFT", "UIParent", "BOTTOMLEFT"}, f)
		if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
			local _, _, _, x, y = unpack(self:GetRelativePoint(p, f, true))
			x = x - opt.pos[4]
			y = y - opt.pos[5]
			if not mover.MAE.scaleWH then
				x = x * (opt.scale or (f.GetScale and MA_Q(f, "GetScale", 1)) or 1)
				y = y * (opt.scale or (f.GetScale and MA_Q(f, "GetScale", 1)) or 1)
			end
			MovAny:GroupMove(mover.MAE, opt.groups, x, y)
		end
		if held then
			-- (the frame is pinned to the mover's bottom left: the mover's place is the frame's)
			p = {"BOTTOMLEFT", "UIParent", "BOTTOMLEFT", mover:GetLeft(), mover:GetBottom()}
			opt.posHolder = true
		end
		opt.pos = p
		table.wipe(mover.MAStartPoint)
		for i = 1, 5, 1 do
			mover.MAStartPoint[i] = p[i]
		end
		if f.OnMAPosition then
			f:OnMAPosition()
		end
		self:UpdateGUIIfShown()
	end
end

function MovAny:MoverOnSizeChanged(mover)
	-- (only a resize by the user scales the frame: the size change from fitting the mover to its frame
	-- arrives a moment later, and for a frame whose size is hidden it would scale it wrongly)
	if mover.attaching or mover.detaching or not mover.userSizing then
		return
	end
	if mover.tagged then
		local s, w, h, f, opt
		f = mover.tagged
		local opt = mover.MAE.userData
		if mover.MAE.scaleWH then
			if opt.width ~= mover:GetWidth() or opt.height ~= mover:GetHeight() then
				if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
					local dir = mover:GetHeight() ~= opt.height and 1 or 0
					if dir == 0 then
						s = mover:GetWidth() / MA_Q(f, "GetWidth", 150)
						s = s / MAGetScale(MA_Q(f, "GetParent", UIParent), 1 ) * UIParent:GetScale()
					else
						s = mover:GetHeight() / MA_Q(f, "GetHeight", 10)
						s = s / MAGetScale(MA_Q(f, "GetParent", UIParent), 1 ) * UIParent:GetScale()
					end
					self:GroupScale(mover.MAE, opt.groups, s - 1, s, dir)
				end
				opt.width = mover:GetWidth()
				opt.height = mover:GetHeight()
				self.Scale:Apply(mover.MAE, f, opt)
				mover.skipGroups = true
				self:MoverUpdatePosition(mover)
				mover.skipGroups = nil
			end
		else
			if mover.MASizingAnchor == "LEFT" or mover.MASizingAnchor == "RIGHT" then
				w = mover:GetWidth()
				h = w * (MA_Q(f, "GetHeight", 10) / MA_Q(f, "GetWidth", 150))
				if h < 8 then
					h = 8
					w = h * (MA_Q(f, "GetWidth", 150) / MA_Q(f, "GetHeight", 10))
				end
			else
				h = mover:GetHeight()
				w = h * (MA_Q(f, "GetWidth", 150) / MA_Q(f, "GetHeight", 10))
				if w < 8 then
					w = 8
					h = w * (MA_Q(f, "GetHeight", 10) / MA_Q(f, "GetWidth", 150))
				end
			end
			s = mover:GetWidth() / MA_Q(f, "GetWidth", 150)
			s = s / MAGetScale(MA_Q(f, "GetParent", UIParent), 1) * UIParent:GetScale()
			if s > 0.991 and s < 1 then
				s = 1
			end
			if f.GetScale and s ~= MA_Q(f, "GetScale", 1) then
				if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
					self:GroupScale(mover.MAE, opt.groups, s - (opt.scale or MA_Q(f, "GetScale", 1)), s)
				end
				opt.scale = s
				self.Scale:Apply(mover.MAE, f)
				--self:MoverUpdatePosition(mover)
				mover.skipGroups = true
				self:MoverUpdatePosition(mover)
				mover.skipGroups = nil
			end
			mover:SetWidth(w)
			mover:SetHeight(h)
			local label = _G[ mover:GetName().."BackdropInfoLabel"]
			label:SetWidth(w + 100)
			label:SetHeight(h)
		end
		local label = _G[ mover:GetName().."BackdropInfoLabel"]
		label:ClearAllPoints()
		label:SetPoint("TOP", label:GetParent(), "TOP", 0, 0)
		local brief, long
		if MovAny.Scale:CanBeScaled(f) then
			if mover.MAE.scaleWH then
				brief = "W: "..MANumFor(MA_Q(f, "GetWidth", 150)).." H:"..MANumFor(MA_Q(f, "GetHeight", 10))
				long = brief
			else
				brief = MANumFor(MA_Q(f, "GetScale", 1))
				long = "Scale: "..brief
			end
			label:Show()
			label:SetText(brief)
			if mover == self.currentMover then
				_G[ "MANudgerInfoLabel"]:Show()
				_G[ "MANudgerInfoLabel"]:SetText(long)
			end
		end
		label = _G[ mover:GetName().."BackdropMovingFrameName" ]
		label:ClearAllPoints()
		label:SetPoint("TOP", label:GetParent(), "TOP", 0, 20)
		self:UpdateGUIIfShown(true)
	end
end

function MovAny:MoverOnMouseWheel(mover, arg1)
	if not mover.tagged or mover.MAE.noAlpha then
		return
	end
	local alpha
	if IsAltKeyDown() then
		local r, g, b
		r, g, b, alpha = mover.tagged:GetBackdropColor()
		alpha = alpha or 1
	else
		alpha = MA_Q(mover.tagged, "GetAlpha", 1)
	end
	if type(alpha) ~= "number" then
		return
	end
	local alphaMod
	if arg1 > 0 then
		alphaMod = 0.05
	else
		alphaMod = - 0.05
	end
	alpha = alpha + alphaMod
	if alpha < 0 then
		alpha = 0
		mover.tagged.alphaAttempts = nil
	elseif alpha > 0.99 then
		alpha = 1
		mover.tagged.alphaAttempts = nil
	elseif alpha > 0.92 then
		if not mover.tagged.alphaAttempts then
			mover.tagged.alphaAttempts = 1
		elseif mover.tagged.alphaAttempts > 2 then
			alpha = 1
			mover.tagged.alphaAttempts = nil
		else
			mover.tagged.alphaAttempts = mover.tagged.alphaAttempts + 1
		end
	else
		mover.tagged.alphaAttempts = nil
	end
	alpha = tonumber(MANumFor(alpha))
	local opt = mover.MAE.userData
	if IsAltKeyDown() then
		if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
			self:GroupBackdropAlpha(mover.MAE, opt.groups, alphaMod, alpha)
		end
		opt.backdropAlpha = alpha
		if opt.backdropAlpha == opt.orgBackdropAlpha then
			opt.backdropAlpha = nil
			opt.orgBackdropAlpha = nil
		end
	else
		if not mover.skipGroups and opt.groups and not IsShiftKeyDown() then
			self:GroupAlpha(mover.MAE, opt.groups, alphaMod, alpha)
		end
		opt.alpha = alpha
		if opt.alpha == opt.orgAlpha then
			opt.alpha = nil
			opt.orgAlpha = nil
		end
	end
	self.Alpha:Apply(mover.tagged.MAE, mover.tagged)
	local label = _G[ mover:GetName().."BackdropInfoLabel"]
	label:Show()
	label:SetText(MANumFor(alpha * 100).."%")
	if mover == self.currentMover then
		_G["MANudgerInfoLabel"]:Show()
		_G["MANudgerInfoLabel"]:SetText("Alpha:"..MANumFor(alpha * 100).."%")
	end
	self:UpdateGUIIfShown(true)
end

function MovAny:CompleteReset()
	for i, v in pairs(self.userData) do
		self:ResetFrame(v.name, true, true)
	end
	self:ReanchorRelatives()
	if MADB.squareMM then
		Minimap:SetMaskTexture(MASK_ROUND)
	end
	MADB = {
		collapsed = true,
		frameListRows = 18,
		tooltips = true,
	}
	MADB.profiles = { }
	MADB.characters = { }
	self.userData = { }
	MADB.profiles[self:GetProfileName()] = {frames = self.userData}
	MAOptionsToggleCategories:SetChecked(true)
	MovAny:OnCheckToggleCategories(MAOptionsToggleCategories)
	MovAny_OptionsOnShow()
	self:UpdateGUIIfShown(true)
end

function MovAny:OnShow()
	if MADB.playSound then
		PlaySound(850)
	end
	MADB.autoShowNext = true
	MANudger:Show()
	self:NudgerFrameRefresh()
	self:UpdateGUI()
end

function MovAny:OnHide()
	if MADB.playSound then
		PlaySound(851)
	end
	MADB.autoShowNext = nil
	if not self.currentMover then
		MANudger:Hide()
	end
end

function MovAny:RowTitleClicked(title)
	local o = API:GetItem(MAGetParent(title).idx)
	if o.elems then
		if o.collapsed then
			o.collapsed = nil
		else
			o.collapsed = true
		end
		self:UpdateGUI(1)
	else
		if self.FrameEditor then
			self:FrameEditor(o.name)
		end
	end
end

local uiDisplayedFrameNames = { }

function MovAny:CountGUIItems()
	if API.compile then
		API:CompileList()
	end
	local items = 0
	local curCatItems = 0
	local curCat = nil
	if self.searchWord and self.searchWord ~= "" then
		local uiDisplayedFrameNames = { }
		for i, o in pairs(API.all) do
			if not o.elems and not uiDisplayedFrameNames[o.name] then
				if (not MADB.dontSearchFrameNames and string.match(string.lower(tostring(o.name)), self.searchWord)) or (o.displayName and string.match(string.lower(tostring(o.displayName)), self.searchWord)) then
					if MADB.modifiedFramesOnly then
						if MovAny:IsModified(o.name) then
							uiDisplayedFrameNames[o.name] = 1
							items = items + 1
						end
					else
						uiDisplayedFrameNames[o.name] = 1
						items = items + 1
					end
				end
			end
		end
	else
		for i, o in pairs(API.all) do
			if o.elems then
				if curCat then
					curCat.items = curCatItems
					curCatItems = 0
				end
				curCat = o
			elseif not o.hidden then
				if MADB.modifiedFramesOnly then
					if MovAny:IsModified(o.name) then
						curCatItems = curCatItems + 1
					end
				else
					curCatItems = curCatItems + 1
				end
			end
		end
		if curCat then
			curCat.items = curCatItems
		end
		for i, o in pairs(API.all) do
			if o.elems then
				if not MADB.modifiedFramesOnly then
					if o.collapsed then
						items = items + 1
					else
						items = items + o.items + 1
					end
				else
					if o.items > 0 then
						if o.collapsed then
							items = items + 1
						else
							items = items + o.items + 1
						end
					end
				end
			end
		end
	end
	self.guiLines = items
end

function MovAny:UpdateGUI(recount)
	if recount or MovAny.guiLines == - 1 then
		MovAny:CountGUIItems()
	end
	FauxScrollFrame_Update(MAScrollFrame, MovAny.guiLines, MADB.frameListRows, MovAny.SCROLL_HEIGHT)
	local topOffset = FauxScrollFrame_GetOffset(MAScrollFrame)
	local displayList = { }
	local lastCat = nil
	local uiDisplayedFrameNames = { }
	if MovAny.searchWord and MovAny.searchWord ~= "" then
		local results = { }
		local skip = topOffset
		for i, o in pairs(API.all) do
			if not o.elems and not uiDisplayedFrameNames[o.name] then
				if (not MADB.dontSearchFrameNames and string.match(string.lower(o.name), MovAny.searchWord)) or (o.displayName and string.match(string.lower(o.displayName), MovAny.searchWord)) then
					if MADB.modifiedFramesOnly then
						if o:IsModified() then
							uiDisplayedFrameNames[o.name] = 1
							tinsert(results, o)
						end
					else
						uiDisplayedFrameNames[o.name] = 1
						tinsert(results, o)
					end
				end
			end
		end
		table.sort(results, function(o1,o2)
			return o1.displayName:lower() < o2.displayName:lower()
		end)
		for i, o in pairs(results) do
			if skip > 0 then
				skip = skip - 1
			else
				tinsert(displayList, o)
			end
		end
		results = nil
	else
		local startOffset = 0
		local hidden = 0
		local shown = 0
		for i, o in pairs(API.all) do
			if startOffset == 0 and shown >= topOffset then
				startOffset = topOffset + hidden
				break
			end
			if o.elems then
				lastCat = o
				if o.items == 0 then
					hidden = hidden + 1
				else
					shown = shown + 1
				end
			else
				if lastCat and lastCat.collapsed then
				else
					if lastCat.items > 0 then
						shown = shown + 1
					else
						hidden = hidden + 1
					end
				end
			end
		end
		if startOffset ~= 0 then
			-- X: fix off by one
			if startOffset > 0 then
				startOffset = startOffset + 1
			end
		end
		local sepOffset, wtfOffset
		sepOffset = 0
		wtfOffset = 0
		local skip = topOffset
		for i = 1, MADB.frameListRows, 1 do
			local index = i + sepOffset + wtfOffset
			local o
			-- forward to next shown element
			while true do
				if index > API.allCount then
					o = nil
					break
				end
				o = API.all[ index ]
				if o.elems then
					lastCat = o
					if o.items > 0 then
						if skip > 0 then
							index = index + 1
							wtfOffset = wtfOffset + 1
							skip = skip -1
						else
							if o.elems and o.collapsed then
								sepOffset = sepOffset + o.items
							end
							break
						end
					else
						index = index + 1
						wtfOffset = wtfOffset + 1
					end
				else
					local c = lastCat or o:GetCategory()
					if c.collapsed then
						index = index + 1
						wtfOffset = wtfOffset + 1
					else
						if MADB.modifiedFramesOnly then
							if MovAny:IsModified(o.name) then
								if skip > 0 then
									index = index + 1
									wtfOffset = wtfOffset + 1
									skip = skip -1
								else
									break
								end
							else
								index = index + 1
								wtfOffset = wtfOffset + 1
							end
						else
							if skip > 0 then
								index = index + 1
								wtfOffset = wtfOffset + 1
								skip = skip -1
							else
								break
							end
						end
					end
				end
			end
			if o then
				tinsert(displayList, o)
			else
				break
			end
		end
	end
	local prefix, move, backdrop, hide
	prefix = "MAMove"
	move = "Move"
	hide = "Hide"
	local skip = topOffset
	for i = 1, MADB.frameListRows, 1 do
		local o = displayList[i]
		local row = _G[ prefix..i ]
		if not o then
			row:Hide()
		else
			local fn = o.name
			local opts = o.userData
			local moveCheck = _G[ prefix..i..move ]
			local hideCheck = _G[ prefix..i..hide ]
			local text, frameNameLabel
			local idx = o:GetAllIndex()
			frameNameLabel = _G[ prefix..i.."FrameName" ]
			if not frameNameLabel then
				break
			end
			frameNameLabel.idx = idx
			row.idx = idx
			row.name = o.name
			row:Show()
			if o.elems then
				text = _G[ prefix..i.."FrameNameText" ]
				text:Hide()
				text = _G[ prefix..i.."FrameNameHighlight" ]
				text:Show()
				if o.collapsed and o.items > 0 then
					text:SetText("+ "..o.name)
				else
					text:SetText("   "..o.name)
				end
				frameNameLabel.tooltipLines = nil
			else
				text = _G[ prefix..i.."FrameNameHighlight" ]
				text:Hide()
				text = _G[ prefix..i.."FrameNameText" ]
				text:Show()
				text:SetText((opts and opts.disabled and "*" or "")..o.displayName)
			end
			if not o.unsupported and not o.elems and fn then
				_G[ prefix..i.."Backdrop" ]:Show()
				if o.noMove and o.noScale and o.noAlpha then
					moveCheck:Hide()
				else
					moveCheck:SetChecked(MovAny:GetMoverByFrame(fn) and 1 or nil)
					moveCheck:Show()
				end
				if o.noHide then
					hideCheck:Hide()
				else
					hideCheck:SetChecked(opts and opts.hidden or nil)
					hideCheck:Show()
				end
				if MovAny:IsModified(fn) then
					_G[ prefix..i.."Reset" ]:Show()
				else
					_G[ prefix..i.."Reset" ]:Hide()
				end
			else
				_G[ prefix..i.."Backdrop" ]:Hide()
				moveCheck:Hide()
				hideCheck:Hide()
				_G[ prefix..i.."Reset" ]:Hide()
			end
		end
	end
	MAOptionsToggleCategories:SetChecked(MovAny.collapsed)
	MAOptionsToggleModifiedFramesOnly:SetChecked(MADB.modifiedFramesOnly)
	if MovAny.searchWord and MovAny.searchWord ~= "" then
		MAOptionsFrameNameHeader:SetText(string.format(MOVANY.LIST_HEADING_SEARCH_RESULTS, MovAny.guiLines))
	else
		MAOptionsFrameNameHeader:SetText(MOVANY.LIST_HEADING_CATEGORY_AND_FRAMES)
	end
	MovAny:TooltipHide()
end

function MovAny:UpdateGUIIfShown(recount, dontUpdateEditors)
	if recount then
		self.guiLines = - 1
	end
	if MAOptions and MAOptions:IsShown() then
		self:UpdateGUI()
	end
	if not dontUpdateEditors then
		for fn, fe in pairs(self.frameEditors) do
			if fe:IsShown() and not fe.updating then
				fe:UpdateEditor()
			end
		end
	end
	if self.portDlg and MA_Q(self.portDlg, "IsShown", false) then
		self.portDlg:Reload()
	end
end

-- Reset just the position, or just the scale, of the frame in the nudger; the mover stays on it.
function MovAny:NudgerReset(which)
	local mover = self.currentMover
	local f = mover and mover.tagged
	if not f or self:ErrorNotInCombat(f) then
		return
	end
	local name = f:GetName()
	local e = API:GetElement(name)
	local opt = e and e.userData
	self:StopMoving(name)
	if opt then
		if which == "position" then
			self.Position:Reset(e, f, false, opt)
		else
			self.Scale:Reset(e, f, false, opt)
			self.Size:Reset(e, f, false, opt)
			self.Text:Reset(e, f, false, opt)
		end
	end
	self:AttachMover(name)
	self:UpdateGUIIfShown(true)
end

-- Tooltips for the nudger's buttons.
local NUDGER_TIPS = {
	MANudger_NudgeUp = "Nudge up\n\nClick: 1 pixel. Shift: 10. Alt: 0.1.\nRight-click: 50. Shift-right-click: 250.",
	MANudger_NudgeDown = "Nudge down\n\nClick: 1 pixel. Shift: 10. Alt: 0.1.\nRight-click: 50. Shift-right-click: 250.",
	MANudger_NudgeLeft = "Nudge left\n\nClick: 1 pixel. Shift: 10. Alt: 0.1.\nRight-click: 50. Shift-right-click: 250.",
	MANudger_NudgeRight = "Nudge right\n\nClick: 1 pixel. Shift: 10. Alt: 0.1.\nRight-click: 50. Shift-right-click: 250.",
	MANudger_CenterMe = "Centre on the screen",
	MANudger_CenterH = "Centre left to right",
	MANudger_CenterV = "Centre top to bottom",
	MANudger_Detach = "Stop moving this frame (keeps where you put it)\n\nShift-click: show or hide the mover's backdrop.",
	MANudger_Hide = "Hide or show this frame",
	MANudger_MoverPlus = "Next frame being moved",
	MANudger_MoverMinus = "Previous frame being moved",
	MANudger_ResetPosition = "Reset position\n\nBack to where the game puts it. Its size is kept.",
}

-- The nudger's scale slider: the scale of the frame being moved (0.3 - 3).
local SCALE_MIN, SCALE_MAX = 0.3, 3

local function NudgerFrame()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and MovAny.Scale:CanBeScaled(f) and not mover.MAE.scaleWH then
		return mover, f
	end
end

function MovAny:CreateNudgerScale()
	if MANudger_Scale then
		return
	end
	local slider = CreateFrame("Slider", "MANudger_Scale", MANudger, "OptionsSliderTemplate")
	slider:SetWidth(110)
	slider:SetPoint("TOP", MANudger_NudgeDown, "BOTTOM", 4, -40)
	slider:SetMinMaxValues(SCALE_MIN, SCALE_MAX)
	slider:SetValueStep(0.05)
	slider:SetObeyStepOnDrag(true)
	slider.Low:Hide()
	slider.High:Hide()
	slider.Text:ClearAllPoints()
	slider.Text:SetPoint("RIGHT", slider, "LEFT", -6, 0)
	slider.Text:SetFontObject("GameFontNormalSmall")
	slider.Text:SetText("Scale")
	slider.value = slider:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	slider.value:SetPoint("LEFT", slider, "RIGHT", 6, 0)
	slider.tooltipText = "Scale of the frame being moved\n\nDrag to resize it. The x puts it back to normal."
	slider:SetScript("OnEnter", MovAny_TooltipShow)
	slider:SetScript("OnLeave", MovAny_TooltipHide)
	slider:SetScript("OnValueChanged", function(self, value, userInput)
		self.value:SetText(string.format("%.2f", value))
		if not userInput then
			return
		end
		local mover, frame = NudgerFrame()
		if not mover or MovAny:ErrorNotInCombat(frame) then
			return
		end
		local opt = mover.MAE.userData or MovAny:GetUserData(frame:GetName(), nil, true)
		value = math.floor(value * 100 + 0.5) / 100
		if value == 1 then
			-- (Reset puts the frame back only while the scale it's undoing is still saved)
			if opt.scale then
				MovAny.Scale:Reset(mover.MAE, frame, false, opt)
			end
			opt.scale = nil
		else
			opt.scale = value
			MovAny.Scale:Apply(mover.MAE, frame)
		end
		-- (the mover follows the frame's new size; it isn't a user resize, so it doesn't scale again)
		local ratio = MA_EffectiveScale(frame) / mover:GetEffectiveScale()
		mover:SetSize(math.max(8, MA_Q(frame, "GetWidth", 150) * ratio), math.max(8, MA_Q(frame, "GetHeight", 10) * ratio))
		MovAny:UpdateGUIIfShown(true)
	end)
end

-- The nudger's Width and Height sliders: the frame's own size as a percentage of its normal size
-- (Modules\Size.lua). For windows with a needless scroll bar: a taller window shows more rows.
local SIZE_MIN, SIZE_MAX = 50, 300

local function SizeFrame()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and not mover.MAE.scaleWH and not mover.MAE.noScale and f.SetWidth
		and f:GetObjectType() ~= "FontString" and not MovAny:GeometryHidden(f) then
		return mover, f
	end
end

local function NewSizeSlider(name, label, anchor, isWidth)
	local slider = CreateFrame("Slider", name, MANudger, "OptionsSliderTemplate")
	slider:SetWidth(110)
	slider:SetPoint("TOP", anchor, "BOTTOM", 0, -12)
	slider:SetMinMaxValues(SIZE_MIN, SIZE_MAX)
	slider:SetValueStep(5)
	slider:SetObeyStepOnDrag(true)
	slider.Low:Hide()
	slider.High:Hide()
	slider.Text:ClearAllPoints()
	slider.Text:SetPoint("RIGHT", slider, "LEFT", -6, 0)
	slider.Text:SetFontObject("GameFontNormalSmall")
	slider.Text:SetText(label)
	slider.value = slider:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	slider.value:SetPoint("LEFT", slider, "RIGHT", 6, 0)
	slider.tooltipText = label .. " of the frame being moved, as a percentage of its normal size"
		.. "\n\nUnlike scale, this keeps text and buttons the same size: a taller list window shows more"
		.. " rows instead of a scroll bar. The x puts it back to normal."
	slider:SetScript("OnEnter", MovAny_TooltipShow)
	slider:SetScript("OnLeave", MovAny_TooltipHide)
	slider:SetScript("OnValueChanged", function(self, value, userInput)
		self.value:SetText(string.format("%d%%", value))
		if not userInput then
			return
		end
		local mover, frame = SizeFrame()
		if not mover or MovAny:ErrorNotInCombat(frame) then
			return
		end
		local e = mover.MAE
		local opt = e.userData or MovAny:GetUserData(frame:GetName(), nil, true)
		MovAny.Size:StoreOriginal(frame, opt)
		local original = isWidth and opt.orgSizeW or opt.orgSizeH
		if not original then
			return
		end
		local size = value ~= 100 and math.floor(original * value / 100 + 0.5) or nil
		if isWidth then
			opt.sizeW = size
		else
			opt.sizeH = size
		end
		if not size then
			frame.MASize = nil
			if isWidth then
				frame:SetWidth(original)
			else
				frame:SetHeight(original)
			end
		end
		if opt.sizeW or opt.sizeH then
			MovAny.Size:Apply(e, frame, opt)
		else
			MovAny.Size:Reset(e, frame, false, opt)
		end
		-- (the mover follows the frame's new size)
		local ratio = MA_EffectiveScale(frame) / mover:GetEffectiveScale()
		mover:SetSize(math.max(8, frame:GetWidth() * ratio), math.max(8, frame:GetHeight() * ratio))
		MovAny:UpdateGUIIfShown(true)
	end)
	return slider
end

function MovAny:CreateNudgerSize()
	if MANudger_Width then
		return
	end
	local width = NewSizeSlider("MANudger_Width", "Width", MANudger_Scale, true)
	NewSizeSlider("MANudger_Height", "Height", width, false)
end

-- The nudger's Text and Header sliders: the size of the window's text and of its title
-- (Modules\Text.lua), as a percentage.
local TEXT_MIN, TEXT_MAX = 50, 200

local function TextFrame()
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f and mover.MAE and f.GetRegions then
		return mover, f
	end
end

local function NewTextSlider(name, label, anchor, key, tip)
	local slider = CreateFrame("Slider", name, MANudger, "OptionsSliderTemplate")
	slider:SetWidth(110)
	slider:SetPoint("TOP", anchor, "BOTTOM", 0, -12)
	slider:SetMinMaxValues(TEXT_MIN, TEXT_MAX)
	slider:SetValueStep(5)
	slider:SetObeyStepOnDrag(true)
	slider.Low:Hide()
	slider.High:Hide()
	slider.Text:ClearAllPoints()
	slider.Text:SetPoint("RIGHT", slider, "LEFT", -6, 0)
	slider.Text:SetFontObject("GameFontNormalSmall")
	slider.Text:SetText(label)
	slider.value = slider:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	slider.value:SetPoint("LEFT", slider, "RIGHT", 6, 0)
	slider.key = key
	slider.tooltipText = tip
	slider:SetScript("OnEnter", MovAny_TooltipShow)
	slider:SetScript("OnLeave", MovAny_TooltipHide)
	slider:SetScript("OnValueChanged", function(self, value, userInput)
		self.value:SetText(string.format("%d%%", value))
		if not userInput then
			return
		end
		local mover, frame = TextFrame()
		if not mover then
			return
		end
		local e = mover.MAE
		local opt = e.userData or MovAny:GetUserData(frame:GetName(), nil, true)
		local scale = value ~= 100 and value / 100 or nil
		if scale == nil and not (key == "textScale" and opt.headerScale or key == "headerScale" and opt.textScale) then
			MovAny.Text:Reset(e, frame, false, opt)
		else
			opt[key] = scale
			MovAny.Text:Apply(e, frame, opt)
		end
		MovAny:UpdateGUIIfShown(true)
	end)
	return slider
end

function MovAny:CreateNudgerText()
	if MANudger_TextScale then
		return
	end
	local text = NewTextSlider("MANudger_TextScale", "Text", MANudger_Height, "textScale",
		"Text size of the window being moved\n\nAll its text except the title. The window itself keeps its size."
		.. " Text the window makes later (list rows...) follows when the window next opens.")
	NewTextSlider("MANudger_HeaderScale", "Header", text, "headerScale",
		"Title size of the window being moved\n\nJust its title text.")
end

function MovAny:NudgerTextRefresh()
	local mover = TextFrame()
	for _, slider in ipairs({ MANudger_TextScale, MANudger_HeaderScale }) do
		if slider then
			if mover then
				local opt = mover.MAE.userData
				local pct = (opt and opt[slider.key] or 1) * 100
				slider:SetValue(math.max(TEXT_MIN, math.min(TEXT_MAX, pct)))
				slider.value:SetText(string.format("%d%%", pct + 0.5))
				slider:Show()
			else
				slider:Hide()
			end
		end
	end
end

function MovAny:NudgerSizeRefresh()
	local mover, f = SizeFrame()
	for _, slider in ipairs({ MANudger_Width, MANudger_Height }) do
		if slider then
			if mover then
				local opt = mover.MAE.userData
				local isWidth = slider == MANudger_Width
				local set = opt and (isWidth and opt.sizeW or not isWidth and opt.sizeH)
				local original = opt and (isWidth and opt.orgSizeW or not isWidth and opt.orgSizeH)
				local pct = set and original and original > 0 and set / original * 100 or 100
				slider:SetValue(math.max(SIZE_MIN, math.min(SIZE_MAX, pct)))
				slider.value:SetText(string.format("%d%%", pct + 0.5))
				slider:Show()
			else
				slider:Hide()
			end
		end
	end
end

-- The slider shows the scale of the frame now in the nudger (hidden when there's none to scale).
function MovAny:NudgerScaleRefresh()
	local slider = MANudger_Scale
	if not slider then
		return
	end
	local mover, f = NudgerFrame()
	if not mover then
		slider:Hide()
		return
	end
	local opt = mover.MAE.userData
	local scale = opt and opt.scale or MA_Q(f, "GetScale", 1)
	slider:SetValue(math.max(SCALE_MIN, math.min(SCALE_MAX, scale)))
	slider.value:SetText(string.format("%.2f", scale))
	slider:Show()
end

-- An X button after a nudger slider: puts that setting back to normal (the slider's value of
-- `default`, run through the slider's own handler).
function MovAny:AddSliderReset(slider, default, what)
	local button = CreateFrame("Button", slider:GetName().."Reset", slider, "UIPanelButtonTemplate")
	button:SetSize(18, 18)
	button:SetText("x")
	button:SetPoint("LEFT", slider, "RIGHT", 40, 0)
	button.tooltipText = "Reset " .. what .. " to normal"
	button:SetScript("OnEnter", MovAny_TooltipShow)
	button:SetScript("OnLeave", MovAny_TooltipHide)
	button:SetScript("OnClick", function()
		slider:SetValue(default)
		local handler = slider:GetScript("OnValueChanged")
		if handler then
			handler(slider, default, true)
		end
	end)
	return button
end

-- Arrows either side of a nudger slider: one step (the smallest the slider shows: 0.01 of scale,
-- 1% of a size) down or up, for fine tuning. The step goes from the value the slider shows (the
-- slider itself snaps to coarser steps) and through the slider's own handler.
function MovAny:AddSliderSteppers(slider, step, label)
	if not slider or slider.MASteppers then
		return
	end
	slider:SetWidth(90)
	local function NewArrow(dir)
		local b = CreateFrame("Button", nil, slider)
		b:SetSize(18, 18)
		local tex = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
		b:SetNormalTexture(tex .. "-Up")
		b:SetPushedTexture(tex .. "-Down")
		b:SetDisabledTexture(tex .. "-Disabled")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		b.tooltipText = (dir < 0 and "Down " or "Up ") .. label
		b:SetScript("OnEnter", MovAny_TooltipShow)
		b:SetScript("OnLeave", MovAny_TooltipHide)
		b:SetScript("OnClick", function()
			local shown = tonumber((slider.value:GetText() or ""):match("%-?[%d%.]+"))
			local value = (shown or slider:GetValue()) + dir * step
			local low, high = slider:GetMinMaxValues()
			value = math.max(low, math.min(high, math.floor(value / step + 0.5) * step))
			slider:SetValue(value)
			local handler = slider:GetScript("OnValueChanged")
			if handler then
				handler(slider, value, true)
			end
		end)
		return b
	end
	local down, up = NewArrow(-1), NewArrow(1)
	down:SetPoint("RIGHT", slider, "LEFT", -1, 0)
	up:SetPoint("LEFT", slider, "RIGHT", 1, 0)
	-- (the label before the down arrow, the value after the up arrow, the x after that)
	slider.Text:ClearAllPoints()
	slider.Text:SetPoint("RIGHT", down, "LEFT", -3, 0)
	slider.value:ClearAllPoints()
	slider.value:SetPoint("LEFT", up, "RIGHT", 3, 0)
	local reset = _G[slider:GetName() .. "Reset"]
	if reset then
		reset:ClearAllPoints()
		reset:SetPoint("LEFT", up, "RIGHT", 38, 0)
	end
	slider.MASteppers = { down, up }
end

-- The position row, under the nudge arrows: reset (an icon), X and Y boxes for the frame's
-- position (its bottom-left corner on the screen, as the nudge arrows move it), and copy / paste
-- to give another frame the same position.
local function PositionMover()
	local mover = MovAny.currentMover
	if mover and mover.tagged and mover.MAE and not mover.MAE.noMove and mover:IsShown() then
		return mover
	end
end

local function FormatCoord(v)
	v = math.floor(v * 10 + 0.5) / 10
	return v == math.floor(v) and string.format("%d", v) or string.format("%.1f", v)
end

local function SetMoverPosition(mover, x, y)
	if MovAny:ErrorNotInCombat(mover.tagged) then
		return
	end
	mover:ClearAllPoints()
	mover:SetPoint("BOTTOMLEFT", "UIParent", "BOTTOMLEFT", x, y)
	mover.skipGroups = true
	MovAny:MoverUpdatePosition(mover)
	mover.skipGroups = nil
end

local function NewIconButton(row, name, icon, fallback, tip, onClick)
	local b = CreateFrame("Button", name, row, "UIPanelButtonTemplate")
	b:SetSize(22, 22)
	local t = b:CreateTexture(nil, "OVERLAY")
	if not (icon and t:SetAtlas(icon)) then
		t:SetTexture(fallback)
	end
	t:SetSize(14, 14)
	t:SetPoint("CENTER")
	b.tooltipText = tip
	b:SetScript("OnEnter", MovAny_TooltipShow)
	b:SetScript("OnLeave", MovAny_TooltipHide)
	b:SetScript("OnClick", onClick)
	return b
end

function MovAny:CreateNudgerPosition()
	if MANudger_PosX then
		return
	end
	local row = CreateFrame("Frame", "MANudger_PosRow", MANudger)
	row:SetSize(204, 22)
	row:SetPoint("TOP", MANudger_NudgeDown, "BOTTOM", 0, -6)

	-- reset: just an icon now
	local reset = MANudger_ResetPosition
	reset:SetText("")
	reset:SetSize(22, 22)
	reset:ClearAllPoints()
	reset:SetPoint("LEFT", row, "LEFT", 0, 0)
	reset.MAIcon = reset.MAIcon or reset:CreateTexture(nil, "OVERLAY")
	reset.MAIcon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
	reset.MAIcon:SetSize(14, 14)
	reset.MAIcon:SetPoint("CENTER")

	local function NewBox(name, label, anchor)
		local text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		text:SetText(label)
		text:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
		local box = CreateFrame("EditBox", name, row, "InputBoxTemplate")
		box:SetSize(44, 18)
		box:SetPoint("LEFT", text, "RIGHT", 6, 0)
		box:SetAutoFocus(false)
		box:SetMaxLetters(8)
		box:SetJustifyH("CENTER")
		box:SetFontObject("GameFontHighlightSmall")
		box.tooltipText = label .. " position of the frame being moved\n\nIts bottom-left corner, from the bottom-left of the screen. Type a value and press Enter (Tab: the other box)."
		box:SetScript("OnEnter", MovAny_TooltipShow)
		box:SetScript("OnLeave", MovAny_TooltipHide)
		box:SetScript("OnEnterPressed", function(self)
			local mover = PositionMover()
			local x, y = tonumber(MANudger_PosX:GetText()), tonumber(MANudger_PosY:GetText())
			if mover and x and y then
				SetMoverPosition(mover, x, y)
			end
			self:ClearFocus()
			MovAny:NudgerPositionRefresh(true)
		end)
		box:SetScript("OnEscapePressed", function(self)
			self:ClearFocus()
			MovAny:NudgerPositionRefresh(true)
		end)
		box:SetScript("OnTabPressed", function(self)
			local other = self == MANudger_PosX and MANudger_PosY or MANudger_PosX
			other:SetFocus()
		end)
		return box
	end
	local bx = NewBox("MANudger_PosX", "X", reset)
	local by = NewBox("MANudger_PosY", "Y", bx)

	local copy = NewIconButton(row, "MANudger_PosCopy", nil, "Interface\\Buttons\\UI-GuildButton-PublicNote-Up",
		"Copy position\n\nRemembers this frame's position, to paste onto another frame.", function()
			local mover = PositionMover()
			if mover and mover:GetLeft() then
				MovAny.posClipboard = { mover:GetLeft(), mover:GetBottom() }
				MovAny:NudgerPositionRefresh()
			end
		end)
	copy:SetPoint("LEFT", by, "RIGHT", 6, 0)
	local paste = NewIconButton(row, "MANudger_PosPaste", nil, "Interface\\Buttons\\UI-GuildButton-OfficerNote-Up",
		"Paste position\n\nMoves this frame to the copied position.", function()
			local mover = PositionMover()
			local clip = MovAny.posClipboard
			if mover and clip then
				SetMoverPosition(mover, clip[1], clip[2])
				MovAny:NudgerPositionRefresh(true)
			end
		end)
	paste:SetPoint("LEFT", copy, "RIGHT", 2, 0)

	-- (the boxes follow the frame while it's dragged or nudged)
	local elapsed = 0
	row:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed > 0.1 then
			elapsed = 0
			MovAny:NudgerPositionRefresh()
		end
	end)
	self:NudgerPositionRefresh(true)
end

-- The R button (beside H): everything MoveAnything changed on this frame back to the game's default -
-- position, scale, size, text, hidden, alpha... - and its mover taken off, so nothing is saved for it. Two
-- clicks, as it undoes everything: the first arms it (red), a second within 3 seconds resets.
function MovAny:NudgerResetAll()
	local mover = self.currentMover
	local f = mover and mover.tagged
	if not f or self:ErrorNotInCombat(f) then
		return
	end
	local name = f:GetName()
	if not name then
		return
	end
	local function Where()
		local l, b = MA_Q(f, "GetLeft", nil), MA_Q(f, "GetBottom", nil)
		local w, h = MA_Q(f, "GetWidth", nil), MA_Q(f, "GetHeight", nil)
		return l, b, w, h, MA_Q(f, "GetScale", 1)
	end
	local l1, b1, w1, h1, s1 = Where()
	local hadSettings = self:IsModified(name)
	local e0 = API:GetElement(name)
	local before = self:FrameInfoPoints(f)
	local savedBefore = self:InfoSerialize(e0 and e0.userData or self:GetUserData(name))
	self:ResetFrame(name)
	local l2, b2, w2, h2, s2 = Where()
	self.lastReset = {
		name = name, time = date("%H:%M:%S"), hadSettings = hadSettings and true or false,
		before = before, after = self:FrameInfoPoints(f), saved = savedBefore,
		rect = string.format("left/bottom/w/h/scale %s/%s/%s/%s/%s -> %s/%s/%s/%s/%s",
			tostring(l1), tostring(b1), tostring(w1), tostring(h1), tostring(s1),
			tostring(l2), tostring(b2), tostring(w2), tostring(h2), tostring(s2)),
	}
	-- (no mover back on it: attaching one saves a position again, so the frame wouldn't stay reset -
	-- after a /reload it'd come back held where the mover had it)
	self:NudgerFrameRefresh()
	self:UpdateGUIIfShown(true)

	-- (what happened, in chat - so a reset that couldn't do anything says so)
	local function Moved(a, b)
		return a and b and math.abs(a - b) > 0.5
	end
	local changed = {}
	if Moved(l1, l2) or Moved(b1, b2) then changed[#changed + 1] = "position" end
	if Moved(w1, w2) or Moved(h1, h2) then changed[#changed + 1] = "size" end
	if s1 and s2 and math.abs(s1 - s2) > 0.005 then changed[#changed + 1] = "scale" end
	if #changed > 0 then
		maPrint(name .. " reset to default (" .. table.concat(changed, ", ") .. ").")
	elseif hadSettings then
		maPrint(name .. ": its MoveAnything settings are cleared, but it was already where the game puts it"
			.. " (or the game doesn't say where that is: it'll go back there after a /reload).")
	else
		maPrint(name .. " has nothing changed by MoveAnything to reset.")
	end
end

--------------------------------------------------------------------------------
-- The i button (beside X): a report on the frame in the nudger - its anchors, size, layer, parents,
-- the game's Edit Mode data for it, MoveAnything's saved data, the last reset, and what's under the
-- mouse - in a window, selected, to copy (Ctrl+C) and paste.
--------------------------------------------------------------------------------
local function RelName(rel)
	if not rel then return "nil" end
	if type(rel) == "string" then return '"' .. rel .. '"' end
	local name = rel.GetName and rel:GetName()
	if name and name ~= "" then return name end
	local parent = rel.GetParent and rel:GetParent()
	if parent then
		for k, v in pairs(parent) do
			if v == rel and type(k) == "string" then
				return RelName(parent) .. "." .. k
			end
		end
	end
	return "<unnamed " .. (rel.GetObjectType and rel:GetObjectType() or type(rel)) .. ">"
end

local function Num(v)
	if type(v) ~= "number" then return tostring(v) end
	if issecretvalue and issecretvalue(v) then return "<hidden>" end
	return string.format("%.1f", v)
end

function MovAny:FrameInfoPoints(f)
	local lines = {}
	local n = MA_Q(f, "GetNumPoints", 0) or 0
	for i = 1, n do
		local ok, point, rel, relPoint, x, y = pcall(f.GetPoint, f, i)
		if ok then
			lines[#lines + 1] = string.format("  %d: %s -> %s %s (%s, %s)", i, tostring(point), RelName(rel),
				tostring(relPoint), Num(x), Num(y))
		end
	end
	if n == 0 then lines[1] = "  (no anchors)" end
	return table.concat(lines, "\n")
end

-- A table as text (frames by name; a few levels deep).
function MovAny:InfoSerialize(t, depth, seen)
	depth = depth or 0
	seen = seen or {}
	if type(t) ~= "table" then
		return type(t) == "string" and ('"' .. t .. '"') or tostring(t)
	end
	if t.GetObjectType then return RelName(t) end
	if seen[t] then return "<loop>" end
	if depth > 3 then return "{...}" end
	seen[t] = true
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, k in ipairs(keys) do
		parts[#parts + 1] = tostring(k) .. "=" .. self:InfoSerialize(t[k], depth + 1, seen)
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end

function MovAny:FrameInfoText()
	local out = {}
	local function Add(s) out[#out + 1] = s end
	local mover = self.currentMover
	local f = mover and mover.tagged
	Add("MoveAnything frame report - " .. date("%Y-%m-%d %H:%M:%S") .. "  (in combat: " .. tostring(InCombatLockdown()) .. ")")
	if not f then
		Add("No frame in the nudger.")
	else
		local name = f:GetName() or "<unnamed>"
		Add("")
		Add("Frame: " .. name .. "  type " .. tostring(f:GetObjectType()))
		Add("Shown " .. tostring(MA_Q(f, "IsShown", nil)) .. ", visible " .. tostring(MA_Q(f, "IsVisible", nil))
			.. ", protected " .. tostring(self:IsProtected(f)) .. ", forbidden " .. tostring(f.IsForbidden and f:IsForbidden()))
		Add("Size " .. Num(MA_Q(f, "GetWidth", nil)) .. " x " .. Num(MA_Q(f, "GetHeight", nil))
			.. ", scale " .. Num(MA_Q(f, "GetScale", nil)) .. ", effective " .. Num(MA_EffectiveScale(f)))
		Add("Rect left " .. Num(MA_Q(f, "GetLeft", nil)) .. ", bottom " .. Num(MA_Q(f, "GetBottom", nil))
			.. ", right " .. Num(MA_Q(f, "GetRight", nil)) .. ", top " .. Num(MA_Q(f, "GetTop", nil)))
		if f.GetFrameStrata then
			Add("Strata " .. tostring(MA_Q(f, "GetFrameStrata", nil)) .. ", level " .. tostring(MA_Q(f, "GetFrameLevel", nil)))
		end
		Add("Movable " .. tostring(MA_Q(f, "IsMovable", nil)) .. ", user placed " .. tostring(MA_Q(f, "IsUserPlaced", nil))
			.. ", MAHooked " .. tostring(f.MAHooked) .. ", MAOrgParent " .. RelName(f.MAOrgParent))
		Add("Anchors:")
		Add(self:FrameInfoPoints(f))
		local chain, p = {}, MA_Q(f, "GetParent", nil)
		for _ = 1, 8 do
			if not p then break end
			chain[#chain + 1] = RelName(p)
			p = MA_Q(p, "GetParent", nil)
		end
		Add("Parents: " .. table.concat(chain, " < "))
		local info = f.systemInfo
		if info then
			Add("Edit Mode: system " .. tostring(info.system) .. ", managed " .. tostring(f.isManagedFrame)
				.. ", default position " .. tostring(info.isInDefaultPosition))
			Add("  anchorInfo " .. self:InfoSerialize(info.anchorInfo))
			if info.anchorInfo2 then Add("  anchorInfo2 " .. self:InfoSerialize(info.anchorInfo2)) end
		else
			Add("Edit Mode: not an Edit Mode system")
		end
		local e = API:GetElement(name)
		Add("MoveAnything element: " .. (e and ("found" .. (e.noMove and ", noMove" or "") .. (e.scaleWH and ", scaleWH" or "")
			.. (e.noScale and ", noScale" or "")) or "none"))
		Add("Saved data: " .. self:InfoSerialize(e and e.userData or self:GetUserData(name)))
		local r = self.lastReset
		if r then
			Add("")
			Add("Last reset (R): " .. r.name .. " at " .. r.time .. ", had settings " .. tostring(r.hadSettings))
			Add("  " .. r.rect)
			Add("  saved before: " .. r.saved)
			Add("  anchors before:")
			Add(r.before)
			Add("  anchors after:")
			Add(r.after)
		end
	end
	Add("")
	Add("Under the mouse:")
	local foci = GetMouseFoci and GetMouseFoci() or {}
	for i, o in ipairs(foci) do
		local line = "  " .. i .. ": " .. RelName(o)
		local p = MA_Q(o, "GetParent", nil)
		for _ = 1, 4 do
			if not p then break end
			line = line .. " < " .. RelName(p)
			p = MA_Q(p, "GetParent", nil)
		end
		Add(line)
	end
	if #foci == 0 then Add("  (nothing)") end
	return table.concat(out, "\n")
end

function MovAny:ShowFrameInfo()
	local w = MAInfoFrame
	if not w then
		w = CreateFrame("Frame", "MAInfoFrame", UIParent, "BackdropTemplate")
		w:SetSize(560, 420)
		w:SetPoint("CENTER")
		w:SetFrameStrata("FULLSCREEN_DIALOG")
		w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
		w:EnableMouse(true)
		w:SetMovable(true)
		w:RegisterForDrag("LeftButton")
		w:SetScript("OnDragStart", w.StartMoving)
		w:SetScript("OnDragStop", w.StopMovingOrSizing)
		tinsert(UISpecialFrames, "MAInfoFrame")
		local title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOP", 0, -16)
		title:SetText("Frame report - Ctrl+C to copy")
		local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -4, -4)
		local scroll = CreateFrame("ScrollFrame", "MAInfoFrameScroll", w, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 18, -40)
		scroll:SetPoint("BOTTOMRIGHT", -36, 18)
		local box = CreateFrame("EditBox", nil, scroll)
		box:SetMultiLine(true)
		box:SetAutoFocus(false)
		box:SetFontObject("ChatFontSmall")
		box:SetWidth(500)
		box:SetScript("OnEscapePressed", function() w:Hide() end)
		-- (read-only: typing puts the report back)
		box:SetScript("OnTextChanged", function(self, userInput)
			if userInput then
				self:SetText(w.text or "")
				self:HighlightText()
			end
		end)
		scroll:SetScrollChild(box)
		w.box = box
	end
	w.text = self:FrameInfoText()
	w.box:SetText(w.text)
	w:Show()
	w.box:SetFocus()
	w.box:HighlightText()
end

function MovAny:CreateNudgerInfo()
	if MANudger_Info then
		return
	end
	local b = CreateFrame("Button", "MANudger_Info", MANudger, "UIPanelButtonTemplate")
	b:SetSize(24, 24)
	b:SetPoint("LEFT", MANudger_Detach, "RIGHT", 4, 0)
	b:SetText("i")
	b.tooltipText = "Frame report\n\nThis frame's anchors, size, layer, parents, Edit Mode data, MoveAnything's saved data, the last reset and what's under the mouse - in a window, ready to copy (Ctrl+C) and paste."
	b:SetScript("OnEnter", MovAny_TooltipShow)
	b:SetScript("OnLeave", MovAny_TooltipHide)
	b:SetScript("OnClick", function() MovAny:ShowFrameInfo() end)
end

function MovAny:CreateNudgerResetAll()
	if MANudger_ResetAll then
		return
	end
	local b = CreateFrame("Button", "MANudger_ResetAll", MANudger, "UIPanelButtonTemplate")
	b:SetSize(24, 24)
	-- (beside H: under it is the position row)
	b:SetPoint("LEFT", MANudger_Hide, "RIGHT", 4, 0)
	b:SetText("R")
	b.tooltipText = "Reset this frame to default\n\nEverything MoveAnything changed on it - position, scale, size, text, hidden, alpha - back to how the game (or the addon that places it, like Prat) has it, and its mover taken off.\n\nClick twice: the first click arms it (red), a second within 3 seconds resets."
	b:SetScript("OnEnter", MovAny_TooltipShow)
	b:SetScript("OnLeave", MovAny_TooltipHide)
	local function Disarm()
		b.armed = nil
		b:SetText("R")
	end
	b:SetScript("OnClick", function(self)
		if not self.armed then
			self.armed = GetTime()
			self:SetText("|cffff4040R|r")
			local armedAt = self.armed
			C_Timer.After(3, function()
				if self.armed == armedAt then Disarm() end
			end)
			return
		end
		Disarm()
		MovAny:NudgerResetAll()
	end)
	b:SetScript("OnHide", Disarm)
end

-- force: rewrite the boxes even while one is being typed in.
function MovAny:NudgerPositionRefresh(force)
	if not MANudger_PosX then
		return
	end
	local mover = PositionMover()
	local left = mover and mover:GetLeft()
	for _, box in ipairs({ MANudger_PosX, MANudger_PosY }) do
		if force or not box:HasFocus() then
			if left then
				box:SetText(FormatCoord(box == MANudger_PosX and left or mover:GetBottom()))
			else
				box:SetText("")
			end
		end
		box:SetEnabled(left ~= nil)
	end
	MANudger_PosCopy:SetEnabled(left ~= nil)
	MANudger_PosPaste:SetEnabled(left ~= nil and self.posClipboard ~= nil)
end

function MovAny:SetupNudgerTooltips()
	for name, text in pairs(NUDGER_TIPS) do
		local button = _G[name]
		if button then
			button.tooltipText = text
			button:HookScript("OnEnter", MovAny_TooltipShow)
			button:HookScript("OnLeave", MovAny_TooltipHide)
		end
	end
end

function MovAny:NudgerChangeMover(dir)
	local p
	local first, sel
	local cur = self.currentMover
	local matchNext = false
	for i, m in ipairs(self.movers) do
		if not first then
			first = m
		end
		if matchNext then
			self.currentMover = m
			matchNext = nil
			break
		end
		if m == cur then
			if dir < 0 then
				if first == m then
					for i2, m2 in ipairs(self.movers) do
						sel = m2
					end
					self.currentMover = sel
				else
					self.currentMover = p
				end
				break
			else
				matchNext = true
			end
		end
		p = m
	end
	if matchNext then
		self.currentMover = first
	end
	self:NudgerFrameRefresh()
end

function MovAny:GetFirstMover()
	for i, m in ipairs(self.movers) do
		if m and m.IsShown and MA_Q(m, "IsShown", false) then
			return m
		end
	end
	return nil
end

-- The mover box's grey fill, unless switched off in the options (its border always shows).
function MovAny:ApplyMoverFill(mover)
	local backdrop = _G[mover:GetName().."Backdrop"]
	local bg = backdrop and backdrop.background
	if bg and bg.SetBackdropColor then
		bg:SetBackdropColor(1, 1, 1, MADB.noMoverFill and 0 or 1)
	end
end

function MovAny:ApplyMoverFillAll()
	for _, mover in ipairs(self.movers) do
		self:ApplyMoverFill(mover)
	end
end

function MovAny:MoverOnShow(mover)
	local mn = mover:GetName()
	MANudger:Show()
	self.currentMover = mover
	self:NudgerFrameRefresh()
	mover.startAlpha = MA_Q(mover.tagged, "GetAlpha", 1)
	_G[mn.."Backdrop"]:Show()
	self:ApplyMoverFill(mover)
	_G[mn.."BackdropMovingFrameName"]:SetText(mover.displayName)
	if not mover.tagged or not MovAny.Scale:CanBeScaled(mover.tagged) then
		_G[mn.."Resize_TOP"]:Hide()
		_G[mn.."Resize_LEFT"]:Hide()
		_G[mn.."Resize_BOTTOM"]:Hide()
		_G[mn.."Resize_RIGHT"]:Hide()
	else
		_G[mn.."Resize_TOP"]:Show()
		_G[mn.."Resize_LEFT"]:Show()
		_G[mn.."Resize_BOTTOM"]:Show()
		_G[mn.."Resize_RIGHT"]:Show()
	end
	_G[ mn.."BackdropInfoLabel"]:SetText("")
	if mover == self.currentMover then
		_G[ "MANudgerInfoLabel"]:SetText("")
	end
end

function MovAny:MoverOnHide()
	local firstMover = self:GetFirstMover()
	if not MADB.alwaysShowNudger and firstMover == nil then
		MANudger:Hide()
	else
		self.currentMover = firstMover
		self:NudgerFrameRefresh()
	end
end

function MovAny:NudgerOnShow()
	if not MADB.alwaysShowNudger then
		local firstMover = self:GetFirstMover()
		if firstMover == nil then
			MANudger:Hide()
			return
		end
	end
	self:NudgerFrameRefresh()
end

function MovAny:NudgerFrameRefresh()
	local labelText = ""
	if self.currentMover ~= nil then
		local cur = 0
		for i, m in ipairs(self.movers) do
			cur = cur + 1
			if m == self.currentMover then
				break
			end
		end
		local f = self.currentMover.tagged
		if f then
			labelText = cur.." / "..#self.movers
			local fn = f:GetName()
			if fn then
				labelText = labelText.."\n"..fn
				MANudger.idx = API:GetElement(fn).idx
				if self.currentMover.MAE and self.currentMover.MAE.noHide then
					MANudger_Hide:Hide()
				else
					MANudger_Hide:Show()
				end
			end
		end
	end
	local moverCount = #self.movers
	if moverCount > 0 then
		MANudger_CenterH:Show()
		MANudger_CenterV:Show()
		MANudger_NudgeLeft:Show()
		MANudger_NudgeUp:Show()
		MANudger_NudgeDown:Show()
		MANudger_NudgeRight:Show()
		MANudger_CenterMe:Show()
		MANudger_Detach:Show()
		MANudger_ResetPosition:Show()
		if MANudger_PosRow then MANudger_PosRow:Show() end
		if MANudger_ResetAll then MANudger_ResetAll:Show() end
		if MANudger_Info then MANudger_Info:Show() end
		MANudger_Hide:Show()
		MANudgerMouseOver:ClearAllPoints()
		MANudgerMouseOver:SetPoint("TOP", MANudger, "TOP", 0, -54)  -- (above the buttons and sliders)
		MANudgerInfoLabel:Show()
		if #self.movers > 1 then
			MANudger_MoverMinus:Show()
			MANudger_MoverPlus:Show()
		else
			MANudger_MoverMinus:Hide()
			MANudger_MoverPlus:Hide()
		end
	else
		MANudger_CenterH:Hide()
		MANudger_CenterV:Hide()
		MANudger_NudgeLeft:Hide()
		MANudger_NudgeUp:Hide()
		MANudger_NudgeDown:Hide()
		MANudger_NudgeRight:Hide()
		MANudger_CenterMe:Hide()
		MANudger_Detach:Hide()
		MANudger_ResetPosition:Hide()
		if MANudger_PosRow then MANudger_PosRow:Hide() end
		if MANudger_ResetAll then MANudger_ResetAll:Hide() end
		if MANudger_Info then MANudger_Info:Hide() end
		MANudger_Hide:Hide()
		MANudgerMouseOver:ClearAllPoints()
		MANudgerMouseOver:SetPoint("CENTER", MANudger, "CENTER", 0, 0)
		MANudgerInfoLabel:Hide()
		MANudgerInfoLabel:SetText("")
		MANudger_MoverMinus:Hide()
		MANudger_MoverPlus:Hide()
	end
	MANudgerTitle:SetText(labelText)
	self:NudgerScaleRefresh()
	self:NudgerSizeRefresh()
	self:NudgerTextRefresh()
	self:NudgerPositionRefresh(true)
	if self.NudgerFadeRefresh then
		self:NudgerFadeRefresh()
	end
end

function MovAny:NudgerOnUpdate()
	local obj = MouseFocus()
	if not obj then
		return
	end
	local text = ""
	local text2 = ""
	local label = MANudgerMouseOver
	local labelSafe = MANudgerMouseOver
	local name
	if obj and obj ~= WorldFrame and obj:GetName() then
		local objTest = self:GetDefaultFrameParent(obj)
		if objTest then
			name = objTest:GetName()
			if name then
				text = text.."Safe: "..name
			end
		else
			objTest = self:GetTopFrameParent(obj)
			if objTest then
				name = objTest:GetName()
				if name then
					text = text.."Safe: "..objTest:GetName()
				end
			end
		end
	end
	if obj and obj ~= WorldFrame and obj:GetName() then
		name = obj:GetName()
		if name then
			text2 = "Mouseover: "..text2..name
		end
		if MA_Q(obj, "GetParent", UIParent)  and MA_Q(obj, "GetParent", UIParent) ~= WorldFrame and MA_Q(obj, "GetParent", UIParent):GetName() then
			name = MA_Q(obj, "GetParent", UIParent):GetName()
			if name then
				text2 = text2.."\nParent: "..name
			end
			if MA_Q(obj, "GetParent", UIParent):GetParent() and MA_Q(obj, "GetParent", UIParent):GetParent() ~= WorldFrame and MA_Q(obj, "GetParent", UIParent):GetParent():GetName() then
				name = MA_Q(obj, "GetParent", UIParent):GetParent():GetName()
				if name then
					text2 = text2.."\nParent's Parent: "..name
				end
			end
		end
	end
	if not string.find(text2, "MANudger") then
		label:SetText(text2.."\n"..text)
	else
		label:SetText(text)
	end
end

function MovAny:Center(lock)
	local mover = self.currentMover
	local x, y
	if lock == 0 then
		-- Both
		mover:ClearAllPoints()
		mover:SetPoint("CENTER", 0, 0)
		x = mover:GetLeft()
		y = mover:GetBottom()
		mover:SetPoint("BOTTOMLEFT", x, y)
	else
		x = mover:GetLeft()
		y = mover:GetBottom()
		mover:ClearAllPoints()
		if lock == 1 then
			-- Horizontal
			mover:SetPoint("CENTER", 0, 0)
			x = mover:GetLeft()
			mover:SetPoint("BOTTOMLEFT", x, y)
		elseif lock == 2 then
			-- Vertical
			mover:SetPoint("CENTER", 0, 0)
			y = mover:GetBottom()
			mover:SetPoint("BOTTOMLEFT", x, y)
		end
	end
	mover.skipGroups = true
	self:MoverUpdatePosition(mover)
	mover.skipGroups = nil
end

function MovAny:Nudge(dir, button, amount)
	local x, y, offsetX, offsetY, parent, mover, offsetAmount
	mover = self.currentMover
	if not mover:IsShown() then
		return
	end
	x = mover:GetLeft()
	y = mover:GetBottom()
	if amount then
		-- (the nudger's x10 buttons: a set amount)
		offsetAmount = amount
	elseif button == "RightButton" then
		if IsShiftKeyDown() then
			offsetAmount = 250
		else
			offsetAmount = 50
		end
	else
		if IsShiftKeyDown() then
			offsetAmount = 10
		elseif IsAltKeyDown() then
			offsetAmount = 0.1
		else
			offsetAmount = 1
		end
	end
	if dir == 1 then
		offsetX = 0
		offsetY = offsetAmount
	elseif dir == 2 then
		offsetX = 0
		offsetY = - offsetAmount
	elseif dir == 3 then
		offsetX = - offsetAmount
		offsetY = 0
	elseif dir == 4 then
		offsetX = offsetAmount
		offsetY = 0
	end
	mover:ClearAllPoints()
	mover:SetPoint("BOTTOMLEFT", "UIParent", "BOTTOMLEFT", x + offsetX, y + offsetY)
	self:MoverUpdatePosition(mover)
end

function MovAny:SizingAnchor(button)
	local s, e = string.find(button:GetName(), "Resize_")
	local anchorto = string.sub(button:GetName(), e + 1)
	local anchor
	if anchorto == "LEFT"  then
		anchor = "LEFT"
	elseif anchorto == "RIGHT" then
		anchor = "RIGHT"
	elseif anchorto == "TOP"  then
		anchor = "TOP"
	elseif anchorto == "BOTTOM" then
		anchor = "BOTTOM"
	end
	return anchorto, anchor
end

function MovAny:UnanchorRelatives(e, f, opt)
	if f.GetName and f:GetName() ~= nil and e.noUnanchorRelatives then
		return
	end
	if not f.GetParent then
		return
	end
	local p = MA_Q(f, "GetParent", UIParent)
	if not p then
		return
	end
	opt = opt or self:GetUserData(f:GetName())
	local named = { }
	self:_AddNamedChildren(named, f)
	local relatives = MA_tcopy(named)
	relatives[f] = f
	if p.GetRegions then
		local children = {p:GetRegions()}
		if children ~= nil then
			for i, v in ipairs(children) do
				self:_AddDependents(relatives, v)
			end
		end
	end
	--local num = p:GetNumChildren()
	--assert((num < 8000), "Too much childrens stuck in owerflow")
	if p.GetChildren then
		local children = {p:GetChildren()}
		if children ~= nil then
			for i, v in ipairs(children) do
				if not self:IsForbidden(v) and not self:IsProtected(v) and v.GetPoint then
					self:_AddDependents(relatives, v)
				end
			end
		end
	end
	relatives[f] = nil
	relatives[GameTooltip] = nil
	for i, v in pairs(named) do
		relatives[v] = nil
	end
	-- local fRel = self:ForcedDetachFromParent(f:GetName())
	local fRel = (select(2, opt.orgPos))
	if fRel == nil then
		fRel = (select(2, f:GetPoint(1)))
	end
	local size = tlen(relatives)
	if size > 0 then
		local unanchored = { }
		local x, y, i
		for i, v in pairs(relatives) do
			if v:GetName() ~= nil and not self:IsContainer(v:GetName()) and not string.match(v:GetName(), "BagFrame[1-9][0-9]*") and not self.NoUnanchoring[v:GetName()] and not v.MAPoint then
				-- alternatively use not self:GetUserData(v:GetName()) instead of v.MAPoint
				if v:GetRight() ~= nil and v:GetTop() ~= nil then
					local p = {v:GetPoint(1)}
					p[2] = fRel
					p = MovAny:GetRelativePoint(p, v, true)
					if MovAny:IsProtected(v) and InCombatLockdown() then
						MovAny:AddPendingPoint(v, p)
					else
						v.MAOrgPoint = {v:GetPoint(1)}
						MovAny:UnlockPoint(v)
						v:ClearAllPoints()
						v:SetPoint(unpack(p))
						MovAny:LockPoint(v)
					end
					unanchored[ i ] = v
				end
			end
		end
		if i ~= nil then
			f.MAUnanchoredRelatives = unanchored
		end
	end
end

function MovAny:_AddDependents(l, f)
	if (MovAny:IsProtected(f) and InCombatLockdown()) or not f.GetPoint then
		return
	end

	local error = false
	xpcall(function() return f:GetPoint(1) end,
		   function() error = true end)
	if error then
		return
	end

	local _, relativeTo = f:GetPoint(1)
	if relativeTo and l[relativeTo] then
		l[f] = f
	end
end

function MovAny:_AddNamedChildren(l, f)
--	if f.GetChildren then
--		local children = {f:GetChildren()}
--		if children ~= nil then
--			for i, v in ipairs(children) do
--				self:_AddNamedChildren(l, v)
--				if v.GetName then
--					local n = v:GetName()
--					if n then
--						l[v] = v
--					end
--				end
--			end
--		end
--	end
	if f.attachedChildren then
		local children = f.attachedChildren
		if children ~= nil then
			for i, v in ipairs(children) do
				self:_AddNamedChildren(l, v)
				if v.GetName then
					local n = v:GetName()
					if n then
						l[v] = v
					end
				end
			end
		end
	end
end

function MovAny:ReanchorRelatives()
	for i, v in pairs(self.userData) do
		local f = _G[v.name]
		if f and f.MAUnanchoredRelatives then
			for k, r in pairs(f.MAUnanchoredRelatives) do
				if not MovAny:IsModified(r) then
					MovAny:UnlockPoint(r)
					if r.MAOrgPoint then
						r:SetPoint(unpack(r.MAOrgPoint))
						r.MAOrgPoint = nil
					end
				end
			end
			f.MAUnanchoredRelatives = nil
		end
	end
end

function MovAny:AddPendingPoint(f, p)
	local closure = function(f, p)
		return function()
			if MovAny:IsProtected(f) and InCombatLockdown() then
				return true
			end
			if not f.MAOrgPoint then
				f.MAOrgPoint = {f:GetPoint(1)}
			end
			MovAny:UnlockPoint(f)
			MovAny:RawClearAllPoints(f)
			--MovAny:SetPoint(f, p)
			if f.MASetPoint then
				f:MASetPoint(unpack(p))
			else
				MovAny:RawSetPoint(f, unpack(p))
			end
			MovAny:LockPoint(f, nil, p)
		end
	end
	local fn = f:GetName()
	MovAny.pendingActions[fn..":Point"] = closure(f, p)
end

-- An unnamed frame's path from the nearest named one above it ("ChatFrame1.ScrollBar"), or nil.
local function FramePath(rel)
	local keys = {}
	local cur = rel
	for _ = 1, 4 do
		local parent = cur.GetParent and cur:GetParent()
		if not parent then
			return nil
		end
		local key
		for k, v in pairs(parent) do
			if v == cur and type(k) == "string" then
				key = k
				break
			end
		end
		if not key then
			return nil
		end
		table.insert(keys, 1, key)
		local name = parent.GetName and parent:GetName()
		if name and name ~= "" then
			return name .. "." .. table.concat(keys, ".")
		end
		cur = parent
	end
end

-- The frame a saved point's relative stands for: a name, or a path from FramePath.
function MovAny:ResolveRelative(rel)
	if type(rel) ~= "string" then
		return rel
	end
	if not rel:find(".", 1, true) then
		return _G[rel] and rel or nil
	end
	local obj
	for part in rel:gmatch("[^%.]+") do
		if obj == nil then
			obj = _G[part]
		else
			obj = type(obj) == "table" and obj[part] or nil
		end
		if obj == nil then
			return nil
		end
	end
	return obj
end

-- A saved point ready for SetPoint (its relative resolved; UIParent if it's gone).
function MovAny:UnpackPoint(p)
	local rel = self:ResolveRelative(p[2]) or "UIParent"
	return p[1], rel, p[3], p[4], p[5]
end

-- A frame pinned on two sides (the chat input box: its left and right) gets its width - and height -
-- from those anchors. Before it's held by a single point (by its mover, or a saved position), its
-- size is made its own, so it keeps it. Returns a function that does that, after the re-anchoring.
function MovAny:KeepAnchoredSize(f)
	if not (f and f.GetNumPoints and f.SetSize) or MA_Q(f, "GetNumPoints", 0) < 2 then
		return function() end
	end
	local w, h = MA_Q(f, "GetWidth", nil), MA_Q(f, "GetHeight", nil)
	return function()
		if w and h and w > 0 and h > 0 and MA_Q(f, "GetNumPoints", 0) == 1 then
			f:SetSize(w, h)
		end
	end
end

function MovAny:GetSerializedPoint(f, num)
	num = num or 1
	local point, rel, relPoint, x, y = f:GetPoint(num)
	if point then
		if rel and rel.GetName and rel:GetName() and rel:GetName() ~= "" then
			rel = rel:GetName()
		else
			-- (an unnamed part - a chat window's scroll bar, say: kept by its path, not as UIParent)
			rel = rel and FramePath(rel) or "UIParent"
		end
		return {point, rel, relPoint, x, y}
	end
	return nil
end

-- A frame's screen rectangle in screen pixels: left, bottom, right, top (nil if it has none). When the
-- game hides a frame's geometry from addons (the target cast bar under the target's buffs), its
-- mover stands in for it: the frame is pinned to its mover's bottom-left while one is attached.
local function ScreenRect(frame)
	local l, b, r, t = frame:GetLeft(), frame:GetBottom(), frame:GetRight(), frame:GetTop()
	local hidden = issecretvalue and (issecretvalue(l) or issecretvalue(b) or issecretvalue(r) or issecretvalue(t))
	if hidden or not l then
		local mover = frame.MAMover
		if hidden and mover and mover ~= frame then
			return ScreenRect(mover)
		end
		return
	end
	local s = MA_EffectiveScale(frame)
	return l * s, b * s, r * s, t * s
end
MovAny.ScreenRect = ScreenRect

-- One of a rectangle's nine points.
local function RectPoint(point, l, b, r, t)
	local x = (point == "TOPLEFT" or point == "LEFT" or point == "BOTTOMLEFT") and l
		or (point == "TOPRIGHT" or point == "RIGHT" or point == "BOTTOMRIGHT") and r
		or (point == "TOP" or point == "CENTER" or point == "BOTTOM") and (l + r) / 2
	local y = (point == "TOPLEFT" or point == "TOP" or point == "TOPRIGHT") and t
		or (point == "BOTTOMLEFT" or point == "BOTTOM" or point == "BOTTOMRIGHT") and b
		or (point == "LEFT" or point == "CENTER" or point == "RIGHT") and (b + t) / 2
	return x, y
end

-- The anchor {point, relativeTo name, relativePoint, x, y} that keeps f where it is now, relative to
-- o's relativeTo and points (o defaults to UIParent's bottom left).
function MovAny:GetRelativePoint(o, f, lockRel)
	if not o then
		o = {"BOTTOMLEFT", UIParent, "BOTTOMLEFT"}
	end
	local rel = o[2] or UIParent
	if type(rel) == "string" then
		rel = _G[rel]
	end
	local point = o[1]
	local relPoint = o[3]
	-- (a frame anchored to a part without a name - PlayerLevelText to the player frame's inner
	-- container, Edit Mode frames to theirs - or one that's gone: measured from the screen instead,
	-- as positions can only be kept by name)
	if not rel or (rel.GetName and not rel:GetName()) then
		rel = UIParent
		point = "BOTTOMLEFT"
		relPoint = "BOTTOMLEFT"
	end
	if not lockRel then
		local newRel = self:ForcedDetachFromParent(f:GetName())
		if newRel then
			rel = _G[newRel]
			point = "BOTTOMLEFT"
			relPoint = "BOTTOMLEFT"
		end
		if not rel then
			return
		end
	end
	local x, y = 0, 0
	local rl, rb, rr, rt = ScreenRect(rel)
	local fl, fb, fr, ft = ScreenRect(f)
	if rl and fl then
		local rx, ry = RectPoint(relPoint, rl, rb, rr, rt)
		local px, py = RectPoint(point, fl, fb, fr, ft)
		if rx and px then
			local s = MA_EffectiveScale(f)
			x, y = (px - rx) / s, (py - ry) / s
		end
	end
	return {point, rel:GetName(), relPoint, x, y}
end


-- X: slash commands
SLASH_MAMOVE1 = "/move"
SlashCmdList["MAMOVE"] = function(msg)
	if msg == nil or string.len(msg) == 0 then
		MovAny:ToggleGUI()
	else
		MovAny:ToggleMove(MovAny:Translate(msg))
	end
end

SLASH_MAUNMOVE1= "/unmove"
SlashCmdList["MAUNMOVE"] = function(msg)
	if msg then
		if MovAny.userData[ msg ] then
			MovAny:ResetFrame(msg)
		elseif MovAny.userData[ MovAny:Translate(msg) ] then
			MovAny:ResetFrame(MovAny:Translate(msg))
		end
	else
		maPrint(MOVANY.CMD_SYNTAX_UNMOVE)
	end
end

SLASH_MAHIDE1 = "/hide"
SlashCmdList["MAHIDE"] = function(msg)
	if msg == nil or string.len(msg) == 0 then
		maPrint(MOVANY.CMD_SYNTAX_HIDE)
		return
	end
	MovAny:ToggleHide(MovAny:Translate(msg))
end

SLASH_MAIMPORT1 = "/moveimport"
SlashCmdList["MAIMPORT"] = function(msg)
	if msg == nil or string.len(msg) == 0 then
		maPrint(MOVANY.CMD_SYNTAX_IMPORT)
		return
	end
	if InCombatLockdown() then
		maPrint(MOVANY.DISABLED_DURING_COMBAT)
		return
	end

	if MADB.profiles[msg] == nil then
		maPrint(string.format(MOVANY.PROFILE_UNKNOWN, msg))
		return
	end
	MovAny:CopyProfile(msg, MovAny:GetProfileName())
	MovAny:UpdateProfile()
	maPrint(string.format(MOVANY.PROFILE_IMPORTED, msg, MovAny:GetProfileName()))
end

SLASH_MAEXPORT1 = "/moveexport"
SlashCmdList["MAEXPORT"] = function(msg)
	if msg == nil or string.len(msg) == 0 then
		maPrint(MOVANY.CMD_SYNTAX_EXPORT)
		return
	end

	MovAny:CopyProfile(MovAny:GetProfileName(), msg)
	maPrint(string.format(MOVANY.PROFILE_EXPORTED, MovAny:GetProfileName(), msg))
end

SLASH_MALIST1 = "/movelist"
SlashCmdList["MALIST"] = function(msg)
	maPrint(MOVANY.PROFILES..":")
	for i, val in pairs(MADB.profiles) do
		local str = " \""..i.."\""
		if  val == MovAny.userData then
			str = str.." <- "..MOVANY.PROFILE_CURRENT
		end
		maPrint(str)
	end
end

SLASH_MADELETE1 = "/movedelete"
SLASH_MADELETE2 = "/movedel"
SlashCmdList["MADELETE"] = function(msg)
	if msg == nil or string.len(msg) == 0 then
		maPrint(MOVANY.CMD_SYNTAX_DELETE)
		return
	end
	if MADB.profiles[msg] == nil then
		maPrint(string.format(MOVANY.PROFILE_UNKNOWN, msg))
		return
	end
	if msg == MovAny:GetProfileName() and InCombatLockdown() then
		maPrint(MOVANY.PROFILE_CANT_DELETE_CURRENT_IN_COMBAT)
		return
	end
	if MovAny:DeleteProfile(msg) then
		maPrint(string.format(MOVANY.PROFILE_DELETED, msg))
	end
end

SLASH_MAMAFE1 = "/mafe"
SlashCmdList["MAMAFE"] = function(msg)
	if string.len(msg) > 0 then
		MovAny:FrameEditor(MovAny:Translate(msg))
	else
		maPrint(MOVANY.CMD_SYNTAX_MAFE)
	end
end

SLASH_MAINFO1 = "/info"
SlashCmdList["MAINFO"] = function(msg)
	GetParentInfoFromCursor()
end

-- The "x , y" shown on a mover while dragging: the frame's bottom left, or the mover's when the
-- game hides the frame's position (the frame is pinned to its mover's bottom left then).
function MovAny:PositionText(f, mover)
	local x, y = f:GetLeft(), f:GetBottom()
	if x == nil or (issecretvalue and (issecretvalue(x) or issecretvalue(y))) then
		x, y = mover:GetLeft(), mover:GetBottom()
	end
	return MANumFor(x).." , "..MANumFor(y)
end

-- X: global functions
function MANumFor(n, decimals)
	if n == nil then
		return "nil"
	end
	if issecretvalue and issecretvalue(n) then
		return "?"
	end
	n = string.format("%."..(decimals or 2).."f", n)
	if decimals == nil then
		decimals = 2
	end
	while decimals > 0 do
		if string.sub(n, - 1) == "0" then
			n = string.sub(n, 1, - 2)
		end
		decimals = decimals - 1
	end
	if string.sub(n, - 1) == "." then
		n = string.sub(n, 1, - 2)
	end
	return n
end

function MAGetParent(f)
	if not f or not f.GetParent then
		return
	end
	local p = MA_Q(f, "GetParent", UIParent)
	if p == nil then
		return UIParent
	end
	return p
end

function MAGetScale(f, effective)
	if not f or not f.GetScale then
		return 1
	elseif f.MAE and f.MAE.noScale then
		return MA_Q(f, "GetScale", 1)
	else
		if not f.GetScale or MA_Q(f, "GetScale", 1) == nil then
			return 1
		end
		if effective then
			return MA_EffectiveScale(f)
		else
			return MA_Q(f, "GetScale", 1)
		end
	end
end

function maPrint(msgKey, msgHighlight, msgAdditional, r, g, b, frame)
	local msgOutput
	if frame then
		msgOutput = frame
	else
		msgOutput = DEFAULT_CHAT_FRAME
	end
	if msgKey == "" then
		return
	end
	if msgKey == nil then
		msgKey = "<nomsg>"
	end
	if msgHighlight == nil or msgHighlight == "" then
		msgHighlight  = " "
	end
	if msgAdditional == nil or msgAdditional == "" then
		msgAdditional = " "
	end
	if msgOutput then
		msgOutput:AddMessage("|caaff0000MoveAnything|r|caaffff00>|r "..msgKey.." |caaaaddff"..msgHighlight.."|r"..msgAdditional, r, g, b)
	end
end

function MovAny:ToggleEnableFrame(fn, opt)
	local f = _G[fn]
	if f and fn ~= f:GetName() then
		fn = f:GetName()
	end
	local opt = opt or MovAny:GetUserData(fn, nil, true)
	if opt.disabled then
		self:EnableFrame(fn)
	else
		self:DisableFrame(fn)
	end
	MovAny:UpdateGUIIfShown()
end

function MovAny:EnableFrame(fn)
	local f = _G[fn]
	if not fn then
		return
	end
	if not f then
		return
	end
	local opt = self:GetUserData(f:GetName())
	if not opt then
		return
	end
	opt.disabled = nil
	local e = API:GetElement(fn)
	e:Sync(f)
	if f.MAOnEnable then
		f:MAOnEnable()
	end
end

function MovAny:DisableFrame(fn)
	if fn == nil then
		return
	end
	self:StopMoving(fn)
	local opt = self:GetUserData(fn, nil, true)
	if not opt then
		return
	end
	local f = _G[fn]
	if f then
		self:ResetFrame(f, nil, true)
	end
	opt.disabled = true
end

function MovAny:UnhookTooltip()
	local tooltip = _G.GameTooltip
	if tooltip.MAMover then
		local e = tooltip.MAMover.MAE
		local opt = e.userData
		if type(opt) == "table" then
			if opt.hidden then
				tooltip.MAHidden = nil
			end
			MovAny.Alpha:Reset(e, tooltip, true)
			MovAny.Scale:Reset(e, tooltip, true)
			MovAny.Misc:Reset(e, tooltip, true)
		end
		tooltip.MAMover = nil
	end
end

function MovAny:HookTooltip(mover)
	if not mover then
		return
	end
	local l, r, t, b, anchor
	local tooltip = _G.GameTooltip
	self:UnhookTooltip()
	tooltip.MAMover = mover
	l = mover:GetLeft() * mover:GetEffectiveScale()
	r = mover:GetRight() * mover:GetEffectiveScale()
	t = mover:GetTop() * mover:GetEffectiveScale()
	b = mover:GetBottom() * mover:GetEffectiveScale()
	anchor = "CENTER"
	if ((b + t) / 2) < ((UIParent:GetTop() * UIParent:GetScale()) / 2) - 25 then
		anchor = "BOTTOM"
	elseif ((b + t) / 2) > ((UIParent:GetTop() * UIParent:GetScale()) / 2) + 25 then
		anchor = "TOP"
	end
	if anchor ~= "CENTER" then
		if ((l + r) / 2) > ((UIParent:GetRight() * UIParent:GetScale()) / 2) + 25 then
			anchor = anchor.."RIGHT"
		elseif ((l + r) / 2) < ((UIParent:GetRight() * UIParent:GetScale()) / 2) - 25 then
			anchor = anchor.."LEFT"
		end
	end
	--MovAny:UnlockPoint(tooltip)
	tooltip:ClearAllPoints()
	tooltip:SetPoint(anchor, mover, anchor, 0, 0)
	--MovAny:LockPoint(tooltip)
	local opt = MovAny:GetUserData(mover:GetName())
	if opt and opt.hidden then
		self:LockVisibility(tooltip)
	end
	MovAny.Alpha:Apply(mover.MAE, tooltip)
	MovAny.Scale:Apply(mover.MAE, tooltip)
	MovAny.Misc:Apply(mover.MAE, tooltip)
end

function MovAny:hGameTooltip_SetDefaultAnchor(relative)
	local tooltip = _G.GameTooltip
	if tooltip.MASkip then
		return
	end
	if MovAny:IsModified("TooltipMover") then
		MovAny:HookTooltip(_G["TooltipMover"])
	elseif MovAny:IsModified("BagItemTooltipMover") then
		MovAny:UnlockPoint(tooltip)
	end
end

function MovAny:hGameTooltip_SetBagItem(container, slot)
	if MovAny:IsModified("BagItemTooltipMover") then
		MovAny:HookTooltip(_G["BagItemTooltipMover"])
	end
end

function MovAny:hGameTooltip_SetGuildBankItem(container, slot)
	if MovAny:IsModified("GuildBankItemTooltipMover") then
		MovAny:HookTooltip(_G["GuildBankItemTooltipMover"])
	end
end

-- X: MA tooltip funcs
function MovAny:TooltipShow(self)
	if not self.tooltipText then
		return
	end
	if self.alwaysShowTooltip or (MADB.tooltips and not IsShiftKeyDown() and not self.neverShowTooltip) or (not MADB.tooltips and IsShiftKeyDown()) or (self.neverShowTooltip and IsShiftKeyDown()) then
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:ClearLines()
		GameTooltip:AddLine(self.tooltipText)
		GameTooltip:Show()
	end
end

function MovAny:TooltipHide()
	GameTooltip:Hide()
end

function MovAny:TooltipShowMultiline(self)
	local tooltipLines = self.tooltipLines
	if tooltipLines == nil then
		local el = API:GetItem(self.idx)
		if el.elems then
			return
		end
		tooltipLines = MovAny:GetFrameTooltipLines(el.name)
	end
	if tooltipLines == nil then
		return
	end
	local g = 0
	for k in pairs(tooltipLines) do
		g = 1
		break
	end
	if g == 0 then
		return
	end
	if self.alwaysShowTooltip or (self.neverShowTooltip and IsShiftKeyDown()) or (MADB.tooltips and not IsShiftKeyDown() and not self.neverShowTooltip) or (not MADB.tooltips and IsShiftKeyDown()) then
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:ClearLines()
		for i,v in ipairs(tooltipLines) do
			GameTooltip:AddLine(v)
		end
		GameTooltip:Show()
	end
end

function MovAny:GetFrameTooltipLines(fn)
	if not fn then
		return
	end
	local o = API:GetElement(fn)
	if not o then
		return
	end
	local opts = o.userData
	local msgs = { }
	local enough = nil
	local added = nil
	tinsert(msgs, o.displayName or fn)
	if opts then
		if opts.hidden then
			if o.hideList then
				tinsert(msgs, "Specially hidden")
			else
				tinsert(msgs, "Hidden")
			end
			enough = true
		end
	end
	if o and o.displayName and o.displayName ~= fn and fn ~= nil then
		tinsert(msgs, " ")
		tinsert(msgs, "Frame: "..fn)
	end
	if opts then
		if opts.pos then
			if not added then
				tinsert(msgs, " ")
			end
			tinsert(msgs, "Position: "..MANumFor(opts.pos[4])..", "..MANumFor(opts.pos[5]))
			enough = true
			added = true
		end
		if opts.scale then
			if not added then
				tinsert(msgs, " ")
			end
			tinsert(msgs, "Scale: "..MANumFor(opts.scale))
			enough = true
			added = true
		end
		if opts.alpha then
			if not added then
				tinsert(msgs, " ")
			end
			tinsert(msgs, "Alpha: "..MANumFor(opts.alpha))
			enough = true
			added = true
		end
		added = nil
		if opts.scale then
			if not added then
				tinsert(msgs, " ")
			end
			tinsert(msgs, "Original Scale: "..MANumFor(opts.orgScale or 1))
			enough = true
			added = true
		end
		if opts.alpha and opts.orgAlpha and opts.alpha ~= opts.orgAlpha then
			if not added then
				tinsert(msgs, " ")
			end
			tinsert(msgs, "Original Alpha: "..MANumFor(opts.orgAlpha))
			enough = true
			added = true
		end
	end
	-- enable this to only show tooltips if actual modifications have been made to the frame
	return msgs
end

-- X: debugging code
function echo(...)
	local msg = ""
	for k, v in pairs({...}) do
		msg = msg..k.."=["..tostring(v) .."] "
	end
	DEFAULT_CHAT_FRAME:AddMessage(msg)
end

function decho(ar, limit)
	local msg = ""
	for k, v in pairs(ar) do
		if type(v) == "table" then
			msg = msg..k.."=["..dechoSub(v, 1, limit) .."] \n"
		else
			msg = msg..k.."=["..tostring(v) .."] \n"
		end
	end
	DEFAULT_CHAT_FRAME:AddMessage(msg)
end

function dechoSub(t, d, limit)
	local msg = ""
	if d > 10 or (type(limit) == "number" and d <= limit) then
		return msg
	end
	for k, v in pairs(t) do
		if type(v) == "table" then
			msg = msg..k.."=["..dechoSub(v, d + 1) .."] \n"
		else
			msg = msg..k.."=["..tostring(v) .."] \n"
		end
	end
	return msg
end

function necho(...)
	local msg = ""
	for k,v in pairs({...}) do
		if type(v) == "table" then
			for k2,v2 in pairs(v) do
				msg = msg..k2.."=("..type(v2) ..") "
			end
		end
	end
	DEFAULT_CHAT_FRAME:AddMessage(msg)
end

function MovAny:DebugFrameAtCursor()
	local o = MouseFocus()
	if o then
		if self:IsMAFrame(o:GetName()) then
			if self:IsMover(o:GetName()) and o.tagged then
				o = o.tagged
			end
		end
		if o ~= WorldFrame and o ~= UIParent then
			MovAny:Dump(o)
		end
	end
end

function MovAny:Dump(o)
	if type(o) ~= "table" then
		maPrint(string.format(MOVANY.UNSUPPORTED_TYPE, type(o)))
		return
	end
	local s = " Name: "..o:GetName()
	if o.GetObjectType then
		s = s.."  Type: "..o:GetObjectType()
	end
	local p = MA_Q(o, "GetParent", UIParent)
	if p == nil then
		p = UIParent
	end
	if o ~= p then
		s = s.."  Parent: "..(p:GetName() or "unnamed")
	end
	if o.MAParent then
		s = s.." MA Parent: "..((type(o.MAParent) == "table" and o.MAParent:GetName()) or (type(o.MAParent) == "string" and o.MAParent) or "unnamed")
	end
	if s ~= "" then
		maPrint(s)
	end
	if o.IsProtected and o:IsProtected() then
		maPrint(" Protected: true")
	elseif o.MAProtected then
		maPrint(" Virtually protected: true")
	end
	s = ""
	if o.IsShown then
		if MA_Q(o, "IsShown", false) then
			s = s.." Shown: true"
		else
			s = s.." Shown: false"
		end
		if o.IsVisible then
			if MA_Q(o, "IsVisible", false) then
				s = s.." Visible: true"
			else
				s = s.." Visible: false"
			end
		end
	end
	if o.IsTopLevel and MA_Q(o, "IsToplevel", false) then
		s = s.." Top Level: true"
	end
	if o.GetFrameLevel then
		s = s.." Level: "..MA_Q(o, "GetFrameLevel", 1)
	end
	if o.GetFrameStrata then
		s = s.." Strata: "..MA_Q(o, "GetFrameStrata", "MEDIUM")
	end
	if s ~= "" then
		maPrint(s)
	end
	local point = {o:GetPoint()}
	if point and point[1] and point[2] and point[3] and point[4] and point[5] then
		if not point[2] then
			point[2] = UIParent
		end
		maPrint(" Point: "..point[1]..", "..point[2]:GetName()..", "..point[3]..", "..point[4]..", "..point[5])
	end
	s = ""
	if o:GetTop() then
		s = " Top: "..o:GetTop()
	end
	if o:GetRight() then
		s = s.." Right: "..o:GetRight()
	end
	if o:GetBottom() then
		s = s.." Bottom: "..o:GetBottom()
	end
	if o:GetLeft() then
		s = s.." Left: "..o:GetLeft()
	end
	if s ~= "" then
		maPrint(s)
	end
	s = ""
	if o:GetHeight() then
		s = " Height: "..o:GetHeight()
	end
	if o:GetWidth() then
		s = s.." Width: "..o:GetWidth()
	end
	if s ~= "" then
		maPrint(s)
	end
	s = ""
	if o.GetScale then
		s = s.." Scale: "..MA_Q(o, "GetScale", 1)
	end
	if o.GetEffectiveScale then
		s = s.." Effective: "..MA_Q(o, "GetEffectiveScale", 1)
	end
	if s ~= "" then
		maPrint(s)
	end
	s = ""
	if o.GetAlpha then
		s = s.." Alpha: "..MA_Q(o, "GetAlpha", 1)
	end
	if o.GetEffectiveAlpha then
		s = s.." Effective: "..MA_Q(o, "GetEffectiveAlpha", 1)
	end
	if s ~= "" then
		maPrint(s)
	end
	s = ""
	if o.IsUserPlaced then
		if MA_Q(o, "IsUserPlaced", false) then
			s = s.." UserPlaced: true"
		else
			s = s.." UserPlaced: false"
		end
	end
	if o.IsMovable then
		if MA_Q(o, "IsMovable", false) then
			s = s.." Movable: true"
		else
			s = s.." Movable: false"
		end
	end
	if o.IsResizable then
		if MA_Q(o, "IsResizable", false) then
			s = s.." Resizable: true"
		else
			s = s.." Resizable: false"
		end
	end
	if s ~= "" then
		maPrint(s)
	end
	s = ""
	if o.IsKeyboardEnabled then
		if MA_Q(o, "IsKeyboardEnabled", false) then
			s = s.." KeyboardEnabled: true"
		else
			s = s.." KeyboardEnabled: false"
		end
	end
	if o.IsMouseEnabled then
		if MA_Q(o, "IsMouseEnabled", false) then
			s = s.." MouseEnabled: true"
		else
			s = s.." MouseEnabled: false"
		end
	end
	if o.IsMouseWheelEnabled then
		if MA_Q(o, "IsMouseWheelEnabled", false) then
			s = s.." MouseWheelEnabled: true"
		else
			s = s.." MouseWheelEnabled: false"
		end
	end
	if s ~= "" then
		maPrint(s)
	end
	local opts = self:GetUserData(o:GetName())
	if opts ~= nil then
		maPrint(" MA stored variables:")
		for i, v in pairs(opts) do
			if i ~= "cat" and i ~= "name" then
				if v == nil then
					maPrint("   "..i..": nil")
				elseif v == true then
					maPrint("   "..i..": true")
				elseif v == false then
					maPrint("   "..i..": false")
				elseif type(v) == "string" then
					maPrint("   "..i..": "..v)
				elseif type(v) == "number" then
					maPrint("   "..i..": "..MANumFor(v))
				elseif type(v) == "table" then
					s = ""
					for i2, v2 in pairs(v) do
						if type(v2) == "table" then
							s = s.."  "..i2..": "
							for i3, v3 in pairs(v2) do
								s = s.." "..v3
							end
						else
							s = s.."  "..v2
						end
					end
					maPrint("   "..i..":"..s)
				else
					maPrint("   "..i.." is a "..type(v).."")
				end
			end
		end
	end
end

SLASH_MADBG1 = "/madbg"
SlashCmdList["MADBG"] = function(msg)
	if msg == nil or msg == "" then
		return
	end
	local f = _G[msg]
	if f == nil then
		local tr = MovAny:Translate(msg)
		if tr then
			f = _G[tr]
		end
	end
	if f == nil then
		maPrint(string.format(MOVANY.ELEMENT_NOT_FOUND_NAMED, msg))
	else
		MovAny:Dump(f)
	end
end

MovAny.dbg = dbg

-- X: Blizzard Interface Options functions
function MovAny:OptionCheckboxChecked(button, var)
	if var == "squareMM" then
		if button:GetChecked() then
			Minimap:SetMaskTexture(MASK_SQUARE)
		else
			Minimap:SetMaskTexture(MASK_ROUND)
		end
	elseif var =="closeGUIOnEscape" then
		if button:GetChecked() then
			tinsert(UISpecialFrames, "MAOptions")
		else
			for i, v in pairs(UISpecialFrames) do
				if v == "MAOptions" then
					tremove(UISpecialFrames, i)
					break
				end
			end
		end
	end
	MADB[var] = button:GetChecked()
	MovAny:UpdateGUIIfShown()
end

function MovAny:SetOptions()
	MADB.alwaysShowNudger = MAOptAlwaysShowNudger:GetChecked()
	MADB.noMMMW = MAOptNoMMMW:GetChecked()
	MADB.playSound = MAOptPlaySound:GetChecked()
	MADB.tooltips = MAOptShowTooltips:GetChecked()
	if MAOptCloseGUIOnEscape:GetChecked() then
		MADB.closeGUIOnEscape = true
	else
		MADB.closeGUIOnEscape = false
	end
	MADB.squareMM = MAOptSquareMM:GetChecked()
	MADB.dontHookCreateFrame = MAOptDontHookCreateFrame:GetChecked()
	MADB.dontSyncWhenLeavingCombat = MAOptDontSyncWhenLeavingCombat:GetChecked()
	MADB.dontSearchFrameNames = MAOptDontSearchFrameNames:GetChecked()
	MADB.disableErrorMessages = MAOptDisableErrorMessages:GetChecked()
	MADB.lockAgainstAddons = not MAOptAllowOtherAddons:GetChecked() or nil
	MADB.noArrangePanels = not MAOptArrangePanels:GetChecked() or nil
	MADB.editModeFirst = MAOptEditModeFirst:GetChecked() or nil
	MADB.noQuickMove = not MAOptQuickMove:GetChecked() or nil
	MADB.noMoverFill = MAOptNoMoverFill:GetChecked() or nil
	MovAny:ApplyMoverFillAll()
	MADB.showGuides = MAOptShowGuides:GetChecked() or nil
	MovAny:UpdateGuides()
	MADB.frameListRows = MAOptRowsSlider:GetValue()
	if MADB.closeGUIOnEscape then
		tinsert(UISpecialFrames, "MAOptions")
	else
		for i, v in pairs(UISpecialFrames) do
			if v == "MAOptions" then
				tremove(UISpecialFrames, i)
				break
			end
		end
	end
end

function MovAny:SetDefaultOptions()
	if MADB.squareMM then
		Minimap:SetMaskTexture(MASK_ROUND)
	end
	if MADB.closeGUIOnEscape then
		for i, v in pairs(UISpecialFrames) do
			if v == "MAOptions" then
				tremove(UISpecialFrames, i)
				break
			end
		end
	end
	MADB.alwaysShowNudger = nil
	MADB.noMMMW = nil
	MADB.playSound = nil
	MADB.tooltips = true
	MADB.closeGUIOnEscape = nil
	MADB.squareMM = nil
	MADB.dontHookCreateFrame = nil
	MADB.dontSyncWhenLeavingCombat = nil
	MADB.dontSearchFrameNames = nil
	MADB.lockAgainstAddons = nil
	MADB.noArrangePanels = nil
	MADB.editModeFirst = nil
	MADB.noQuickMove = nil
	MADB.quickMoveBind = nil
	if MovAny.QuickMoveLabel then MovAny:QuickMoveLabel() end
	MADB.noMoverFill = nil
	if MADB.fadesOff then
		MADB.fadesOff = nil
		if MovAny.ApplyFadesEnabled then MovAny:ApplyFadesEnabled() end
	end
	MovAny:ApplyMoverFillAll()
	MADB.showGuides = nil
	MovAny:UpdateGuides()
	MADB.frameListRows = 18
	MovAny_OptionsOnShow()
	MovAny:UpdateGUIIfShown()
end

-- The options page lives in the game's Options window (AddOns > MoveAnything).
function MovAny_OptionsOnLoad(f)
	if Settings and Settings.RegisterCanvasLayoutCategory then
		local category = Settings.RegisterCanvasLayoutCategory(f, "MoveAnything")
		Settings.RegisterAddOnCategory(category)
		MovAny.optionsCategory = category
	end
end

function MovAny:ToggleOptions()
	if SettingsPanel and MA_Q(SettingsPanel, "IsShown", false) and MA_Q(MoveAnythingOptions, "IsVisible", false) then
		HideUIPanel(SettingsPanel)
	elseif self.optionsCategory then
		Settings.OpenToCategory(MA_Q(self.optionsCategory, "GetID", 0))
	end
end

function MovAny_OptionsOnShow()
	MAOptVersion:SetText("Version: |cffeeeeee"..MovAny:GetVersion().."|r")
	MAOptAlwaysShowNudger:SetChecked(MADB.alwaysShowNudger)
	MAOptPlaySound:SetChecked(MADB.playSound)
	MAOptShowTooltips:SetChecked(MADB.tooltips)
	MAOptCloseGUIOnEscape:SetChecked(MADB.closeGUIOnEscape)
	MAOptSquareMM:SetChecked(MADB.squareMM)
	MAOptNoMMMW:SetChecked(MADB.noMMMW)
	MAOptDontHookCreateFrame:SetChecked(MADB.dontHookCreateFrame)
	MAOptDontSyncWhenLeavingCombat:SetChecked(MADB.dontSyncWhenLeavingCombat)
	MAOptDontSearchFrameNames:SetChecked(MADB.dontSearchFrameNames)
	MAOptDisableErrorMessages:SetChecked(MADB.disableErrorMessages)
	MAOptAllowOtherAddons:SetChecked(not MADB.lockAgainstAddons)
	MAOptArrangePanels:SetChecked(not MADB.noArrangePanels)
	MAOptEditModeFirst:SetChecked(MADB.editModeFirst and true or false)
	MAOptQuickMove:SetChecked(not MADB.noQuickMove)
	MAOptNoMoverFill:SetChecked(MADB.noMoverFill)
	MAOptShowGuides:SetChecked(MADB.showGuides)
	if MADB.frameListRows then
		MAOptRowsSlider:SetValue(MADB.frameListRows)
	end
	if type(MADB.characters) == "table" then
		local profile = MovAny:GetProfileName()
		if MAOptProfileFrame_DropDown then
			MSA_DropDownMenu_Initialize(MAOptProfileFrame_DropDown, MovAny.ProfileDropDownInit)
			MSA_DropDownMenu_SetSelectedName(MAOptProfileFrame_DropDown, profile)
		end
		if "default" == profile then
			MAOptProfileRename:Disable()
			MAOptProfileDelete:Disable()
		else
			MAOptProfileRename:Enable()
			MAOptProfileDelete:Enable()
		end
	end
end

function MovAny:ProfileRenameClicked(b)
	local dlg = StaticPopup_Show("MOVEANYTHING_PROFILE_RENAME", MovAny:GetProfileName())
	if dlg then
		local editBox = dlg.GetEditBox and dlg:GetEditBox() or dlg.editBox
		if editBox then
			editBox:SetText(MovAny:GetProfileName())
		end
	end
end

function MovAny:ProfileSaveAsClicked(b)
	StaticPopup_Show("MOVEANYTHING_PROFILE_SAVE_AS")
end

function MovAny:ProfileAddClicked(b)
	StaticPopup_Show("MOVEANYTHING_PROFILE_ADD")
end

function MovAny:ProfileDeleteClicked(b)
	StaticPopup_Show("MOVEANYTHING_PROFILE_DELETE", MovAny:GetProfileName())
end

function MovAny:ProfileDropdownOnLoad(frame)
	local dropdown = MSA_DropDownMenu_Create(frame:GetName().."_DropDown", frame)
	dropdown:SetAllPoints(frame)
	MSA_DropDownMenu_Initialize(dropdown, MovAny.ProfileDropDownInit)
	MSA_DropDownMenu_SetWidth(dropdown, 200)
end

function MovAny.ProfileDropDownClicked(b)
	MovAny:ChangeProfile(b.value)
	MovAny_OptionsOnShow()
end

function MovAny.ProfileDropDownInit()
	local sel = MovAny:GetProfileName()
	local info
	info = MSA_DropDownMenu_CreateInfo()
	info.text = "default"
	info.value = "default"
	info.func = MovAny.ProfileDropDownClicked
	if "default" == sel then
		info.checked = true
	end
	MSA_DropDownMenu_AddButton(info)
	local names = { }
	for name, _ in pairs(MADB.profiles) do
		tinsert(names, name)
	end
	table.sort(names, function(o1, o2)
		return o1:lower() < o2:lower()
	end)
	for _, name in pairs(names) do
		if "default" ~= name then
			info = MSA_DropDownMenu_CreateInfo()
			info.text = name
			info.value = name
			info.func = MovAny.ProfileDropDownClicked
			if name == sel then
				info.checked = true
			end
			MSA_DropDownMenu_AddButton(info)
		end
	end
end

function MovAny:SetNumRows(num, dontUpdate)
	if not MAOptions then
		return
	end
	num = tonumber(format("%.0f", tostring(num)))
	MADB.frameListRows = num
	local base = 0
	local h = 24
	MAOptions:SetHeight(base + 81 + (num * h))
	MAScrollFrame:SetHeight(base + 11 + (num * h))
	MAScrollBorder:SetHeight(base - 22 + (num * h))
	for i = 1, 100, 1 do
		local row = _G["MAMove"..i]
		if num >= i then
			if not row then
				row = CreateFrame("Frame", "MAMove"..i, MAOptions, "MAListRowTemplate")
				if i == 1 then
					row:SetPoint("TOPLEFT", "MAOptionsFrameNameHeader", "BOTTOMLEFT", -8, -4)
				else
					row:SetPoint("TOPLEFT", "MAMove"..(i - 1), "BOTTOMLEFT")
				end
				local label = _G[ "MAMove"..i.."FrameName" ]
				label:SetScript("OnEnter", MovAny_TooltipShowMultiline)
				label:SetScript("OnLeave", MovAny_TooltipHide)
			end
		else
			if row then
				row:Hide()
			end
		end
	end
	_G["MAOptRowsSliderText"]:SetText(num)
	_G["MAOptRowsSlider"]:SetValue(num)
	if not dontUpdate then
		self:UpdateGUIIfShown(true)
	end
end

function MovAny_TooltipShow(a, b, c, d, e)
	MovAny:TooltipShow(a,b,c,d,e)
end

function MovAny_TooltipHide(a, b, c, d, e)
	MovAny:TooltipHide(a,b,c,d,e)
end

function MovAny_TooltipShowMultiline(a, b, c, d, e)
	MovAny:TooltipShowMultiline(a,b,c,d,e)
end

function MovAny:Search(searchWord)
	if searchWord ~= MOVANY.SEARCH_TEXT then
		searchWord = string.gsub(string.gsub(string.lower(searchWord), "([%(%)%%%.%[%]%+%-%?])", "%%%1"), "%*", "[%%w %%c]*")
		if self.searchWord ~= searchWord then
			-- searchWord ~= MOVANY.SEARCH_TEXT
			self.searchWord = searchWord
			self:UpdateGUIIfShown(true)
		end
	else
		self.searchWord = nil
		self:UpdateGUIIfShown()
	end
end

function MovAny_OnEvent(self, event, arg1)
	if event == "PLAYER_REGEN_DISABLED" then
		if #MovAny.movers > 0 then
			for i, v in ipairs(MA_tcopy(MovAny.movers)) do
				if MovAny:IsProtected(v.tagged) then
					tinsert(MovAny.pendingMovers, v.tagged)
					MovAny:StopMoving(v.tagged:GetName())
				end
			end
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if #MovAny.pendingMovers > 0 then
			for i, v in ipairs(MovAny.pendingMovers) do
				if _G.MAOptionsToggleMovers:GetChecked() then
					MovAny:AttachMover(v:GetName())
				else
					tinsert(MovAny.minimizedMovers, v)
				end
			end
			table.wipe(MovAny.pendingMovers)
		end
		if not MADB.dontSyncWhenLeavingCombat then
			MovAny:SyncFrames()
		end
	elseif event == "ADDON_LOADED" then
		if arg1 == ADDON_NAME then
			if MovAny.Load ~= nil then
				MovAny:Load()
				MovAny.Load = nil
			end
		end
		MovAny:SyncFrames()
	elseif event == "PLAYER_FOCUS_CHANGED" then
		MovAny.API:SyncElement("FocusFrame")
	elseif event == "PLAYER_LOGOUT" then
		MovAny:OnPlayerLogout()
	elseif event == "PLAYER_ENTERING_WORLD" then
		if MovAny.Boot ~= nil then
			MovAny:Boot()
			MovAny.Boot = nil
		end
		MovAny:SyncAllFrames()
	else
		MovAny:SyncAllFrames()
	end
end

function MAMoverTemplate_OnMouseWheel(self, dir)
	MovAny:MoverOnMouseWheel(self, dir)
end

function MANudgeButton_OnClick(self, event, button)
	MovAny:Nudge(self.dir, button)
end

function MANudger_OnMouseWheel(self, dir)
	MovAny:NudgerChangeMover(dir)
end

function MovAny:CreateVM(name)
	local data = MovAny.lVirtualMovers[name]
	if not data then
		return
	end
	if data.created then
		return _G[name]
	end
	-- (hCreateFrame leaves this one alone: it is set up right here)
	MovAny.creatingVM = true
	local vm = CreateFrame("Frame", name, UIParent, data.inherits)
	MovAny.creatingVM = nil
	vm.MAEVM = API:GetElement(name)
	vm.opt = MovAny:GetUserData(name)
	local opt = vm.opt
	if data.id then
		vm:SetID(data.id)
	end
	vm.data = data
	if data.linkedSize then
		local ref = _G[data.linkedSize]
		if ref then
			vm:SetWidth(ref:GetWidth())
			vm:SetHeight(ref:GetHeight())
		end
	else
		if data.w then
			vm:SetWidth(data.w)
		end
		if data.h then
			vm:SetHeight(data.h)
		end
	end
	if data.s then
		vm:SetScale(data.s)
	end
	if data.dontLock then
		vm.MADontLock = true
	end
	if data.dontHide then
		vm.MADontHide = true
	end
	vm.FoundChild = function(self, index, child)
		if not self.firstChild then
			self.firstChild = child
		end
		child.MAParent = self
		if data.OnMAFoundChild then
			data.OnMAFoundChild(self, index, child)
		end
		if not self.MADontLock then
			MovAny:LockPoint(child)
		end
		if self.MAHidden and not child.MAHidden then
			MovAny:LockVisibility(child)
		end
		self.attachedChildren[index] = child
		self.lastChild = child
		return child
	end
	vm.ReleaseChild = function(self, index)
		local child = self.attachedChildren[index]
		if not child then
			return
		end
		if not self.MADontLock then
			MovAny:UnlockPoint(child)
		end
		if data.OnMAReleaseChild then
			data.OnMAReleaseChild(self, index, child)
		end
		self.lastChild = child
	end
	vm.ReleaseChildByName = function(self, name)
		for i, c in pairs(self.attachedChildren) do
			if c:GetName() == name then
				self:ReleaseChild(i)
				return true
			end
		end
		return false
	end
	local MAScanForChildren = function (self, dontCallNewChild, dontSync)
		if not self.attachedChildren then
			return
		end
		local newChild = false
		if type(data.count) == "number" then
			local name, child
			for i = 1, data.count, 1 do
				name = data.prefix..i..(data.postfix or "")
				if not self.attachedChildren[name] then
					child = _G[name]
					if child then
						if not MovAny:IsModified(name) then
							newChild = self:FoundChild(i, child, 1)
						end
					else
						break
					end
				end
			end
			if data.prefix1 then
				for i = 1, data.count, 1 do
					name = data.prefix1..i..(data.postfix1 or "")
					if not self.attachedChildren[name] then
						child = _G[name]
						if child then
							if not MovAny:IsModified(name) then
								newChild = self:FoundChild(i, child, 2)
							end
						else
							break
						end
					end
				end
			end
			if data.prefix2 then
				for i = 1, data.count, 1 do
					name = data.prefix2..i..(data.postfix2 or "")
					if not self.attachedChildren[name] then
						child = _G[name]
						if child then
							if not MovAny:IsModified(name) then
								newChild = self:FoundChild(i, child, 3)
							end
						else
							break
						end
					end
				end
			end
		end
		if type(data.children) == "table" then
			for i, v in pairs(data.children) do
				local child = type(v) == "string" and _G[v] or v
				if type(child) == "table" and not self.attachedChildren[child:GetName()] then
					if not MovAny:IsModified(child) then
						newChild = self:FoundChild(child:GetName(), child)
					end
				end
			end
		end
		if not dontCallNewChild and newChild and self.OnMANewChild then
			self:OnMANewChild()
		end
		if newChild and not dontSync then
			self.MAEVM:Sync(self)
		end
	end
	vm.MAScanForChildren = function(vm, dontCallNewChild, dontSync)
		xpcall(function()
			MAScanForChildren(vm, dontCallNewChild, dontSync)
		end, MovAny.SyncErrorHandler)
	end
	if not vm.MAPoint then
		if data.point and _G[data.point[2]] then
			vm:SetPoint(unpack(data.point))
			if opt and opt.pos and not opt.orgPos then
				opt.orgPos = data.point
			end
		elseif data.relPoint then
			vm:SetPoint(unpack(data.relPoint))
			vm:SetPoint(unpack(self:GetRelativePoint(nil, vm)))
			if opt and opt.pos and not opt.orgPos then
				opt.orgPos = data.point
			end
		elseif not opt or not opt.pos then
			if data.linkedPoint then
				local ref = _G[data.linkedPoint]
				if ref then
					local p = MovAny:GetRelativePoint(nil, ref)
					if p then
						vm:SetPoint(unpack(p))
					end
				end
			end
		end
	elseif data.point then
		opt.orgPos = data.point
	end
	if opt and opt.pos and data.point and not opt.orgPos then
		opt.orgPos = data.point
	end
	if data.protected then
		vm.MAProtected = true
	end
	if data.dontScale then
		vm.MADontScaleChildren = true
	end
	if data.dontAlpha then
		vm.MADontAlphaChildren = true
	end
	if data.frameStrata and (not opt or not opt.frameStrata) then
		vm:SetFrameStrata(data.frameStrata)
	end
	vm.orgOnMAAttach = vm.OnMAAttach
	vm.OnMAAttach = function(self, mover)
		if data.linkedSize then
			local ref = _G[data.linkedSize]
			if ref then
				self:SetWidth(ref:GetWidth())
				self:SetHeight(ref:GetHeight())
			end
		end
		if not self.MAEVM.userData or not self.MAEVM.userData.pos then
			if data.linkedPoint then
				local ref = _G[data.linkedPoint]
				if ref then
					local p = MovAny:GetRelativePoint(nil, ref)
					if p then
						self:SetPoint(unpack(p))
					end
				end
			end
		end
		if data.OnMAAttach then
			data.OnMAAttach(self, mover)
		end
		if data.OnMAPosition then
			data.OnMAPosition(self)
		end
		if vm.orgOnMAAttach then
			vm.orgOnMAAttach(self, mover)
		end
	end
	if data.OnMAPosition then
		vm.OnMAPosition = data.OnMAPosition
	end
	if data.OnMAAlpha then
		vm.OnMAAlpha = data.OnMAAlpha
	end
	if data.OnMAScale then
		vm.OnMAScale = data.OnMAScale
	end
	if data.OnMAPostAttach then
		vm.OnMAPostAttach = data.OnMAPostAttach
	end

	if data.OnMAPostHook then
		vm.OnMAPostHook = data.OnMAPostHook
	end
	vm.OnMAHide = function(self, hidden)
		if hidden then
			if self.attachedChildren then
				for i, v in pairs(self.attachedChildren) do
					MovAny:LockVisibility(v)
				end
			end
		else
			if self.attachedChildren then
				for i, v in pairs(self.attachedChildren) do
					MovAny:UnlockVisibility(v)
				end
			end
		end
		if data.OnMAHide then
			data.OnMAHide(self, hidden)
		end
	end
	if data.OnMAMoving then
		vm.OnMAMoving = data.OnMAMoving
	end
	if data.OnMADetach then
		vm.OnMADetach = data.OnMADetach
	end
	if data.OnMAPositionReset then
		vm.OnMAPositionReset = data.OnMAPositionReset
	end

	if vm.OnMAHook and not data.OnMAHook then
		data.OnMAHook = vm.OnMAHook
	end
	vm.OnMAHook = function(self)
		self.MAEVM = MovAny.API:GetElement(self:GetName())
		self.opt = MovAny:GetUserData(self:GetName())
		if self.opt and self.opt.disabled then
			return
		end
		if data.excludes and MovAny:IsModified(data.excludes) then
			MovAny:ResetFrame(data.excludes)
			MovAny:UpdateGUIIfShown(true)
		end
		if data.excludes2 and MovAny:IsModified(data.excludes2) then
			MovAny:ResetFrame(data.excludes2)
			MovAny:UpdateGUIIfShown(true)
		end
		if self.attachedChildren then
			table.wipe(self.attachedChildren)
		else
			self.attachedChildren = { }
		end
		self:MAScanForChildren(true, true)
		if data.OnMAHook then
			data.OnMAHook(self)
		end
		self:Show()
	end
	if vm.OnMAPostReset and not data.OnMAPostReset then
		data.OnMAPreReset = vm.OnMAPreReset
	end
	vm.OnMAPreReset = function(self, readOnly)
		if data.OnMAPreReset then
			if data.OnMAPreReset(self, readOnly) then
				return
			end
		end
		if type(self.attachedChildren) == "table" then
			if type(data.count) == "number" then
				local name
				for i = 1, data.count, 1 do
					self:ReleaseChild(i)
				end
			end
			if type(self.data.children) == "table" then
				self.lastChild = nil
				for _, name in pairs(self.data.children) do
					self:ReleaseChild(name)
				end
			end
			table.wipe(self.attachedChildren)
		end
		self.firstChild = nil
		self.lastChild = nil
	end
	if vm.OnMAPostReset and not data.OnMAPostReset then
		data.OnMAPostReset = vm.OnMAPostReset
	end
	vm.OnMAPostReset = function(self, readOnly)
		if data.OnMAPostReset then
			if data.OnMAPostReset(self, readOnly) then
				return
			end
		end
		self:Hide()
	end
	if data.OnMAScanForChildren then
		vm.OnMAScanForChildren = data.OnMAScanForChildren
	end
	vm.OnMANewChild = data.OnMANewChild
	vm.MAOnEnable = function(self)
		self:MAScanForChildren()
	end
	if data.inherits then
		local super = _G[data.inherits]
		if super and super.OnMACreateVM then
			vm.OnMACreateVM = super.OnMACreateVM
			vm:OnMACreateVM()
			vm.OnMACreateVM = nil
		end
	end
	if data.OnLoad then
		vm.MAOnLoad = data.OnLoad
		vm:MAOnLoad()
		vm.MAOnLoad = nil
	end
	if data.OnMACreateVM then
		data.OnMACreateVM(vm)
	end
	if vm.OnMACreateVM then
		vm:OnMACreateVM()
	end
	data.created = true
	return vm
end

function MovAny:UnserializeProfile(str)
	str = string.gsub(str, "^%s+", "")
	str = string.gsub(str, "%s+$", "")
	str = string.gsub(str, "[\r\n]", "")
	local sName
	for i, v in string.gmatch(str, ",name:\"(.-)\"") do
		sName = i
	end
	if not sName then
		maPrint(MOVANY.UNSERIALIZE_PROFILE_NO_NAME)
		return
	end
	local frames = { }
	local opt
	str = str..","
	for i in string.gmatch(str, "frames:{(.+)}") do
		for j in string.gmatch(i, "(%[.-%])") do
			opt = MovAny:UnserializeFrame(j)
			if opt then
				frames[opt.name] = opt
			end
		end
	end
	local tName = sName
	local ct = 1
	while MADB.profiles[tName] do
		tName = sName.." ("..ct..")"
		ct = ct + 1
	end
	MovAny:AddProfile(tName)
	MADB.profiles[tName].frames = frames
	maPrint(string.format(MOVANY.UNSERIALIZE_PROFILE_COMPLETED, tlen(frames), tName))
	return true
end

function MovAny:UnserializeFrame(str, name)
	str = string.gsub(str, "^%s+", "")
	str = string.gsub(str, "%s+$", "")
	str = string.gsub(str, "[\r\n]", "")
	str = string.match(str, "%[(.+)%]")
	--[[s:0.70035458463692, h:1, p:("CENTER", "UIParent", "CENTER", 1028.675318659, 84.760391583122), n:"MAOptions"]]
	if not str then
		maPrint(MOVANY.UNSERIALIZE_FRAME_INVALID_FORMAT)
		return nil
	end
	str = str..","
	local scannedName
	local opt = { }
	for m1, m2, m3 in string.gmatch(str, "(%a+):(.-),") do
		if m1 == "s" then
			opt.scale = tonumber(m2)
		elseif m1 == "hi" then
			opt.hidden = true
		elseif m1 == "a" then
			opt.alpha = tonumber(m2)
		elseif m1 == "w" then
			opt.width = tonumber(m2)
		elseif m1 == "h" then
			opt.height = tonumber(m2)
		elseif m1 == "fs" then
			opt.frameStrata = string.sub(m2, 2, - 2)
		elseif m1 == "cts" then
			opt.clampToScreen = true
		elseif m1 == "em" then
			opt.enableMouse = true
		elseif m1 == "m" then
			opt.movable = true
		elseif m1 == "uae" then
			opt.unregisterAllEvents = true
		elseif m1 == "dla" then
			opt.disableLayerArtwork = true
		elseif m1 == "dlb" then
			opt.disableLayerBackground = true
		elseif m1 == "dlbo" then
			opt.disableLayerBorder = true
		elseif m1 == "dlh" then
			opt.disableLayerHighlight = true
		elseif m1 == "dlo" then
			opt.disableLayerOverlay = true
		elseif m1 == "n" then
			scannedName = string.sub(m2, 2, - 2)
		end
		-- XXX: what to do about groups?
	end
	for m1, m2, m3, m4, m5 in string.gmatch(str, "p:%(\"(.-)\",\"(.-)\",\"(.-)\",(-?%d+%.*%d*),(-?%d+%.*%d*)%)") do
		opt.pos = {m1, m2, m3, tonumber(m4), tonumber(m5)}
	end
	if name and name ~= scannedName then
		maPrint(MOVANY.UNSERIALIZE_FRAME_NAME_DIFFERS)
		return
	end
	opt.name = scannedName or name
	return opt
end

function MovAny:SerializeProfile(pn)
	local p = MADB.profiles[pn]
	local s = ""
	for i, v in pairs(p.frames) do
		s = s..","..self:SerializeFrame(i, v)
	end
	s = "frames:{"..string.sub(s, 2).."},name:\""..string.gsub(string.gsub(pn, "%]", ")"), "%[", "(").."\""
	return s
end

function MovAny:SerializeFrame(fn, opt)
	opt = opt or self:GetUserData(fn)
	local s = "["
	for i, v in pairs(opt) do
		if i == "pos" then
			s = s.."p:(\""..v[1].."\",\""..v[2].."\",\""..v[3].."\","..v[4]..","..v[5].."),"
		elseif i == "hidden" then
			s = s.."hi:1,"
		elseif i == "alpha" then
			s = s.."a:"..v..","
		elseif i == "scale" then
			s = s.."s:"..v..","
		elseif i == "width" then
			s = s.."w:"..v..","
		elseif i == "height" then
			s = s.."h:"..v..","
		elseif i == "frameStrata" then
			s = s.."fs:\""..v.."\","
		elseif i == "clampToScreen" then
			s = s.."cts:1,"
		elseif i == "enableMouse" then
			s = s.."em:1,"
		elseif i == "movable" then
			s = s.."m:1,"
		elseif i == "unregisterAllEvents" then
			s = s.."uae:1,"
		elseif i == "disableLayerArtwork" then
			s = s.."dla:1,"
		elseif i == "disableLayerBackground" then
			s = s.."dlb:1,"
		elseif i == "disableLayerBorder" then
			s = s.."dlbo:1,"
		elseif i == "disableLayerHighlight" then
			s = s.."dlh:1,"
		elseif i == "disableLayerOverlay" then
			s = s.."dlo:1,"
		end
	end
	s = s.."n:\""..fn.."\"".."]"
	return s
end

MovAny.core = { }
function MovAny:AddCore(name, m)
	m.name = name
	tinsert(self.core, m)
	self[name] = m
	return m
end

MovAny.modules = { }
function MovAny:AddModule(name, m)
	m.name = name
	tinsert(self.modules, m)
	self[name] = m
	return m
end

function MovAny:DeleteModule(m)
	for i, v in ipairs(self.modules) do
		if v == m then
			tremove(self.modules, i)
			break
		end
	end
	self[m.name] = nil
end

function GetParentInfo(f)
	local fn = f:GetName()
	print("|cFF50C0FF".."<---------------------------------------------->".."|r")
	print("|cFF50C0FF".."Frame:".."|r", fn)
	local p = MA_Q(f, "GetParent", UIParent)
	print("|cFF50C0FF".."Parent:".."|r", p:GetName())
	for i = 1, MA_Q(f, "GetNumPoints", 0) do
		local point, relativeTo, relativePoint, xOfs, yOfs = f:GetPoint(i)
		if relativeTo then
			print(i..".", "|cFF50C0FF".."p:".."|r", point, "|cFF50C0FF".."rfn:".."|r", relativeTo:GetName(), "|cFF50C0FF".."rp:".."|r", relativePoint, "|cFF50C0FF".."x:".."|r", xOfs, "|cFF50C0FF".."y:".."|r", yOfs)
		end
	end
	print("|cFF50C0FF".."Width:".."|r", f:GetWidth())
	print("|cFF50C0FF".."Height:".."|r", f:GetHeight())
end

function GetParentInfoFromCursor()
	local f = MouseFocus()
	if f and f:GetName() then
		GetParentInfo(f)
	end
end
