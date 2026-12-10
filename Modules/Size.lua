-- Size: a frame's own width and height (not its scale), e.g. a taller AddOn list that needs no
-- scroll bar. Set from the nudger's Width / Height sliders.
-- Saved as opt.sizeW / opt.sizeH, with the frame's own size in opt.orgSizeW / opt.orgSizeH.
-- (Frames MoveAnything already sizes by width and height - "scaleWH" ones - keep that instead.)
--
-- What's inside follows. Anything pinned at both ends already does; what's held by a single anchor
-- to the frame doesn't, so (child frames only - textures are left exactly as the game draws them;
-- the texture editor changes those):
--   - a large piece (a scroll area, an inset - at least a quarter of the frame's width
--     or height in that direction) is stretched by the same factor as the frame, in that direction;
--   - its offset from the frame's left / top (or middle) grows by that factor too, so pieces still
--     meet and things placed partway across (a scroll bar by the right of a list) move along with it -
--     but offsets from the right / bottom edge, and small insets near an edge, are kept, as those
--     already move with the edge;
--   - pieces anchored to a neighbouring piece (the next tile of a tiled background) are treated the
--     same, so the tiles still meet;
--   - inside each child frame - stretched here, or pinned at both ends so it stretches by itself (an
--     inset, a border) - the same again, by however much that child grew; and a scroll area's content
--     is widened with it.
-- (Stretched rather than scaled: a scale keeps the art's shape, so a frame made only taller would
-- still have a gap.)

local _G = _G

local MovAny = _G.MovAny

-- While a frame's size is set here, the game resizing it is undone (as with positions).
local function Reapply(f)
	local opt = f.MASize
	if not opt or f.MASizing then
		return
	end
	if InCombatLockdown() and MovAny:IsProtected(f) then
		return
	end
	f.MASizing = true
	if opt.sizeW then
		f:SetWidth(opt.sizeW)
	end
	if opt.sizeH then
		f:SetHeight(opt.sizeH)
	end
	f.MASizing = nil
end

local ART_SHARE = 0.25      -- "large": at least this share of the frame's width or height
local EDGE_INSET = 32       -- offsets this small from an edge are insets, kept as they are
local DEPTH = 3             -- the frame's own pieces, its children's, and theirs
local ICON_MAX = 128        -- a roughly square piece up to this size is an icon or portrait: never stretched

-- Controls keep their own inner layout (a tab's left / middle / right art, a check box, a bar's
-- fill): never looked inside. Buttons, tabs, check boxes and input boxes also keep their size; a
-- scroll bar (a slider) can still grow in length.
local CLOSED = { Button = true, CheckButton = true, EditBox = true, Slider = true, StatusBar = true,
	Cooldown = true, Model = true, PlayerModel = true, ModelScene = true, DressUpModel = true }
local FIXED = { Button = true, CheckButton = true, EditBox = true }

-- A portrait or icon (by name, or a small square): kept its own size and shape.
local function IsIcon(o, w, h)
	local name = o.GetDebugName and o:GetDebugName() or ""
	if name:find("Portrait") or name:find("Icon") then
		return true
	end
	return w > 0 and h > 0 and w <= ICON_MAX and h <= ICON_MAX and w / h > 0.75 and w / h < 1.33
end

local function Readable(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v))
end

-- Whether r is the window or something inside it.
local function IsWithin(r, root)
	for _ = 1, 10 do
		if not r then
			return false
		end
		if r == root then
			return true
		end
		r = r.GetParent and r:GetParent()
	end
	return false
end

-- One piece anchored to its holder, a neighbour inside it, or anywhere else inside the window (an
-- inner panel's background anchored to the window itself, say): its own size and every anchor, or
-- nil if it's anchored to anything outside.
local function Piece(o, holder, ow, oh, root, rw, rh)
	if o.IsForbidden and o:IsForbidden() then
		return nil
	end
	local n = o:GetNumPoints()
	if n < 1 then
		return nil
	end
	local points = {}
	for i = 1, n do
		local point, rel, relPoint, x, y = o:GetPoint(i)
		rel = rel or o:GetParent()
		-- (the holder, or a neighbour inside it - the next tile of a tiled background, a list's scroll area)
		local relParent = rel ~= holder and rel.GetParent and rel:GetParent()
		if rel ~= holder and relParent ~= holder and not IsWithin(rel, root) then
			return nil
		end
		if not (Readable(x or 0) and Readable(y or 0)) then
			return nil
		end
		-- (anchored to the window itself from further in: measured by the window's size and factor)
		local toRoot = rel == root and holder ~= root
		points[i] = { point = point, rel = rel, relPoint = relPoint or point, x = x or 0, y = y or 0, toRoot = toRoot,
			spanW = toRoot and rw or ow, spanH = toRoot and rh or oh }
	end
	local w, h = o:GetWidth(), o:GetHeight()
	if not (Readable(w) and Readable(h)) then
		return nil
	end
	local allRoot = true
	for _, a in ipairs(points) do allRoot = allRoot and a.toRoot end
	if allRoot then
		ow, oh = rw, rh
	end
	local p = { obj = o, w = w, h = h, points = points, multi = n > 1, holderW = ow, holderH = oh, allRoot = allRoot }
	-- (a direction the anchors don't pin - no left and right, or no top and bottom - is the piece's
	-- own width or height: stretched if it's large)
	local hasL, hasR, hasT, hasB
	for _, a in ipairs(points) do
		local pt = a.point
		hasL = hasL or pt:find("LEFT") ~= nil
		hasR = hasR or pt:find("RIGHT") ~= nil
		hasT = hasT or pt:find("TOP") ~= nil
		hasB = hasB or pt:find("BOTTOM") ~= nil
	end
	p.pinnedW, p.pinnedH = hasL and hasR, hasT and hasB
	p.icon = IsIcon(o, w, h) or FIXED[o:GetObjectType()] == true
	-- (background art - a texture on the bottom two layers - is scaled with the window as a whole:
	-- any size, by the window's own factor, its offsets too, so it fills the window as before)
	local layer = o:GetObjectType() == "Texture" and o:GetDrawLayer()
	p.bg = not p.icon and (layer == "BACKGROUND" or layer == "BORDER")
	p.stretchW = not p.icon and not p.pinnedW and w > 0 and (p.bg or w >= ow * ART_SHARE)
	p.stretchH = not p.icon and not p.pinnedH and h > 0 and (p.bg or h >= oh * ART_SHARE)
	return p
end

-- A holder's pieces (its textures and child frames anchored to it), and what's inside the child
-- frames in turn.
local function FindPieces(holder, ow, oh, depth, list, root, rw, rh)
	-- (child frames only: textures stay as the game draws them)
	local objects = {}
	if holder.GetChildren then
		for _, c in ipairs({ holder:GetChildren() }) do objects[#objects + 1] = c end
	end
	for _, o in ipairs(objects) do
	do
		local ok, p = pcall(Piece, o, holder, ow, oh, root, rw, rh)
		local isFrame = o.GetChildren and o:GetObjectType() ~= "Texture" and not (o.IsForbidden and o:IsForbidden())
			and not CLOSED[o:GetObjectType()]
		if not (ok and p) and isFrame and depth < DEPTH then
			-- (anchored elsewhere: left as it is, but what's inside follows however much it grows)
			local w, h = o:GetWidth(), o:GetHeight()
			if Readable(w) and Readable(h) and w > 0 and h > 0 then
				p = { obj = o, follow = true, w = w, h = h }
				ok = true
			else
				p = nil
			end
		end
		if ok and p then
			p.holder = holder
			list[#list + 1] = p
			if isFrame and depth < DEPTH and p.w > 0 and p.h > 0 and not p.icon then
				p.kids = {}
				pcall(FindPieces, o, p.w, p.h, depth + 1, p.kids, root, rw, rh)
				-- (a scroll area's content, widened with it)
				if o.GetScrollChild then
					local child = o:GetScrollChild()
					local cw = child and child:GetWidth()
					if child and Readable(cw) and cw > 0 then
						p.scrollChild, p.scrollChildW = child, cw
					end
				end
			end
		end
	end
	end
	return list
end

-- The frame's pieces, found once, with the frame at its own size.
local function Pieces(f, ow, oh)
	if not f.MAPieces then
		f.MAPieces = {}
		-- (a control sized itself - an input box, a button - keeps its own left / middle / right art)
		if not (f.IsForbidden and f:IsForbidden()) and not CLOSED[f:GetObjectType()] then
			pcall(FindPieces, f, ow, oh, 1, f.MAPieces, f, ow, oh)
		end
	end
	return f.MAPieces
end

-- Whether an offset is "well across" its holder (a quarter of its width / height or more): only
-- those grow with it. Nearer an edge (a button along the top, an inset) the distance is kept.
local function Across(v, span)
	return math.abs(v) >= math.max(EDGE_INSET, (span or 0) * ART_SHARE)
end

-- A single anchor's offset along one direction for factor k: from the near edge (left / top) or the
-- middle, well across, it grows with the frame (the next tile down, a scroll bar by a list's right);
-- from the far edge, or near an edge, it's kept.
local function Offset(v, k, fromFar, span, always)
	if k == 1 or fromFar or not (always or Across(v, span)) then
		return v
	end
	return v * k
end

-- One of several anchors: only a far side (the piece's right / bottom, or its middle) measured from
-- the holder's near side (left / top, or middle) grows - a list area pinned at its left and at a
-- fixed distance from the left then widens, and its margins and left edge stay where they were.
local function MultiOffset(pt, relPt, v, k, horizontal, span, always)
	if k == 1 or not (always or Across(v, span)) then
		return v
	end
	local near, far = "LEFT", "RIGHT"
	if not horizontal then
		near, far = "TOP", "BOTTOM"
	end
	if relPt:find(far) or pt:find(near) then
		return v
	end
	return v * k
end

-- When the game sizes a stretched piece itself (the Professions window sets its recipe panel's width
-- on every refresh), its new size becomes the piece's own, and the stretch goes back on top of it.
local function HookSize(p)
	local o = p.obj
	if p.hooked or not (o.SetWidth and o.SetHeight) then
		return
	end
	p.hooked = true
	local function Width(self, w)
		if p.busy or MovAny.noRestretch or not Readable(w) then return end
		p.w = w
		if p.stretchW and (p.kx or 1) ~= 1 then
			p.busy = true
			pcall(self.SetWidth, self, w * p.kx)
			p.busy = nil
		end
	end
	local function Height(self, h)
		if p.busy or MovAny.noRestretch or not Readable(h) then return end
		p.h = h
		if p.stretchH and (p.ky or 1) ~= 1 then
			p.busy = true
			pcall(self.SetHeight, self, h * p.ky)
			p.busy = nil
		end
	end
	hooksecurefunc(o, "SetWidth", Width)
	hooksecurefunc(o, "SetHeight", Height)
	hooksecurefunc(o, "SetSize", function(self, w, h)
		Width(self, w)
		Height(self, h or w)
	end)
end

local function Grown(o, p)
	local w, h = o:GetWidth(), o:GetHeight()
	if Readable(w) and Readable(h) and p.w > 0 and p.h > 0 then
		return w / p.w, h / p.h
	end
	return 1, 1
end

-- fx, fy: how much the holder grew; rfx, rfy: how much the window did.
local function Restretch(list, fx, fy, rfx, rfy)
	for _, p in ipairs(list) do
		local o = p.obj
		local sx, sy = fx, fy
		if p.allRoot or p.bg then
			sx, sy = rfx, rfy
		end
		-- (a protected frame can't be changed in combat)
		if p.follow or not (InCombatLockdown() and o.IsProtected and o:IsProtected()) then
			local kx, ky
			if p.follow then
				kx, ky = Grown(o, p)
			elseif p.multi then
				-- (its own size where the anchors don't pin it - a list area pinned left and right,
				-- with a height of its own, gets taller)
				p.kx, p.ky = p.stretchW and sx or 1, p.stretchH and sy or 1
				if p.stretchW or p.stretchH then HookSize(p) end
				p.busy = true
				if not p.pinnedW then o:SetWidth(p.w * p.kx) end
				if not p.pinnedH then o:SetHeight(p.h * p.ky) end
				p.busy = nil
				o:ClearAllPoints()
				for _, a in ipairs(p.points) do
					local ax, ay = fx, fy
					if a.toRoot or p.bg then ax, ay = rfx, rfy end
					o:SetPoint(a.point, a.rel, a.relPoint,
						MultiOffset(a.point, a.relPoint, a.x, ax, true, a.spanW, p.bg),
						MultiOffset(a.point, a.relPoint, a.y, ay, false, a.spanH, p.bg))
				end
				kx, ky = Grown(o, p)
			else
				local a = p.points[1]
				kx = p.stretchW and sx or 1
				ky = p.stretchH and sy or 1
				p.kx, p.ky = kx, ky
				if p.stretchW or p.stretchH then HookSize(p) end
				p.busy = true
				if not p.icon then o:SetSize(p.w * kx, p.h * ky) end
				p.busy = nil
				o:ClearAllPoints()
				o:SetPoint(a.point, a.rel, a.relPoint,
					Offset(a.x, sx, a.relPoint:find("RIGHT") ~= nil, a.spanW, p.bg),
					Offset(a.y, sy, a.relPoint:find("BOTTOM") ~= nil, a.spanH, p.bg))
			end
			if p.scrollChild and not (InCombatLockdown() and p.scrollChild:IsProtected()) then
				p.scrollChild:SetWidth(p.scrollChildW * kx)
			end
			if p.kids then
				Restretch(p.kids, kx, ky, rfx, rfy)
			end
		end
	end
end

-- Stretches what's inside to the frame's new size (factors 1, 1: back to their own).
local function StretchArt(f, fx, fy, ow, oh)
	if not (ow and oh and ow > 0 and oh > 0) then
		return
	end
	local list = Pieces(f, ow, oh)
	local ok, err = pcall(Restretch, list, fx, fy, fx, fy)
	if not ok and MovAny.quickDebug then
		DEFAULT_CHAT_FRAME:AddMessage("|cffff8000MoveAnything size:|r " .. tostring(err))
	end
end

--------------------------------------------------------------------------------
-- Fixed-row lists: windows with a set number of rows and pages (the mailbox shows 7 mails a page)
-- don't show more when made taller - so for these, rows are added to fill the extra height and the
-- page size goes up with them. Back to the window's own height: back to its own rows.
--------------------------------------------------------------------------------
local ROW_LISTS = {
	MailFrame = {
		row = "MailItem",                   -- rows MailItem1..n (the game finds them by name)
		template = "MailItemTemplate",
		countVar = "INBOXITEMS_TO_DISPLAY", -- how many the game fills a page with
		refresh = function()
			if InboxFrame and InboxFrame:IsVisible() and InboxFrame.Update then
				InboxFrame.pageNum = 1
				InboxFrame:Update()
			end
		end,
	},
}

local function AdjustRows(f, opt)
	local list = ROW_LISTS[f:GetName() or ""]
	if not list then
		return
	end
	local first = _G[list.row .. "1"]
	if not first then
		return
	end
	list.base = list.base or _G[list.countVar]
	if not list.base then
		return
	end
	local rowH = first:GetHeight()
	if not (Readable(rowH) and rowH > 0) then
		return
	end
	-- (as many more as the extra height holds)
	local extraH = (opt.sizeH and opt.orgSizeH) and (opt.sizeH - opt.orgSizeH) or 0
	local count = list.base + math.max(0, math.floor(extraH / rowH))
	for i = list.base + 1, count do
		if not _G[list.row .. i] then
			local row = CreateFrame("Frame", list.row .. i, first:GetParent(), list.template)
			row:SetPoint("TOPLEFT", _G[list.row .. (i - 1)], "BOTTOMLEFT", 0, 0)
		end
	end
	-- (as wide as the window's own rows, if it was widened too)
	local w = first:GetWidth()
	if Readable(w) then
		for n = list.base + 1, count do _G[list.row .. n]:SetWidth(w) end
	end
	-- (rows past the count are left hidden; the game only fills up to it)
	local i = count + 1
	while _G[list.row .. i] do
		_G[list.row .. i]:Hide()
		i = i + 1
	end
	for n = list.base + 1, count do
		_G[list.row .. n]:Show()
	end
	if _G[list.countVar] ~= count then
		_G[list.countVar] = count
		pcall(list.refresh)
	end
end

local function Factors(opt)
	local ow, oh = opt.orgSizeW, opt.orgSizeH
	local fx = (opt.sizeW and ow and ow > 0) and opt.sizeW / ow or 1
	local fy = (opt.sizeH and oh and oh > 0) and opt.sizeH / oh or 1
	return fx, fy, ow, oh
end

local function Lock(f, opt)
	if not f.MASizeHook then
		hooksecurefunc(f, "SetWidth", Reapply)
		hooksecurefunc(f, "SetHeight", Reapply)
		hooksecurefunc(f, "SetSize", Reapply)
		f.MASizeHook = true
	end
	f.MASize = opt
end

local m = {
	vars = {"sizeW", "sizeH"},
	IsValidObject = function(self, o)
		return o.SetWidth
	end,
	-- (the frame's own size, remembered the first time it's changed here)
	StoreOriginal = function(self, f, opt)
		if opt.orgSizeW == nil then
			opt.orgSizeW = MA_Q(f, "GetWidth", nil)
		end
		if opt.orgSizeH == nil then
			opt.orgSizeH = MA_Q(f, "GetHeight", nil)
		end
	end,
	Apply = function(self, e, f, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.scaleWH or not (opt.sizeW or opt.sizeH) or not f.SetWidth then
			return
		end
		self:StoreOriginal(f, opt)
		-- (what's inside is measured before the frame is resized, while it's at its own size)
		if opt.orgSizeW and opt.orgSizeH then
			Pieces(f, opt.orgSizeW, opt.orgSizeH)
		end
		f.MASize = nil
		if opt.sizeW then
			f:SetWidth(opt.sizeW)
		end
		if opt.sizeH then
			f:SetHeight(opt.sizeH)
		end
		StretchArt(f, Factors(opt))
		pcall(AdjustRows, f, opt)
		Lock(f, opt)
	end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or e.scaleWH then
			return
		end
		f.MASize = nil
		if opt.sizeW and opt.orgSizeW then
			f:SetWidth(opt.orgSizeW)
		end
		if opt.sizeH and opt.orgSizeH then
			f:SetHeight(opt.orgSizeH)
		end
		StretchArt(f, 1, 1, opt.orgSizeW, opt.orgSizeH)
		pcall(AdjustRows, f, {})
		if not readOnly then
			opt.sizeW = nil
			opt.sizeH = nil
			opt.orgSizeW = nil
			opt.orgSizeH = nil
		end
	end,
}

MovAny:AddModule("Size", m)
