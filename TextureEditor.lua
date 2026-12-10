--[[
	The nudger's texture editor (the T button beside i): a frame's textures - its own and its child
	frames', as a tree - to pick one and change it: size, position (the nudger's arrows move it while
	"Nudger edits this texture" is on - the nudger's sliders and buttons then work on it too, and it
	can be dragged), stretched to the moved frame's width or height, draw layer and sub-level,
	opacity, hidden - each as it's typed. A search box filters the tree; the panel drags anywhere
	(right-click: back beside the nudger). Saved with the frame's other
	MoveAnything settings (opt.textures), put back on whenever the game resets them, and undone by the
	texture's own reset, "Reset all textures", or the frame's R.

	A texture is found again (after a /reload) by its address from the frame: its global name, else the
	keys from the frame down to it ("Inset.Bg"), else its place among its owner's textures ("#3") - that
	last one checked against the layer it was in, so a setting never lands on another texture.
]]

local _G = _G
local MovAny = _G.MovAny

local TE = {}
MovAny.TextureEditor = TE

local LAYERS = { "BACKGROUND", "BORDER", "ARTWORK", "OVERLAY" }
local MAX_DEPTH, MAX_NODES = 6, 500
local ROW_H, ROWS = 18, 14

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Num(v) return type(v) == "number" and not Secret(v) and v or nil end

--------------------------------------------------------------------------------
-- Addresses
--------------------------------------------------------------------------------
local function Textures(owner)
	local out = {}
	if not (owner and owner.GetRegions) then return out end
	for _, r in ipairs({ owner:GetRegions() }) do
		if r:IsObjectType("Texture") then out[#out + 1] = r end
	end
	return out
end

-- The key an object is held by in its owner (the shortest), or nil.
local function KeyIn(owner, obj)
	if type(owner) ~= "table" then return nil end
	local best
	for k, v in pairs(owner) do
		if v == obj and type(k) == "string" and k:match("^[%a_][%w_]*$") and (not best or #k < #best) then best = k end
	end
	return best
end

-- One step from `owner` to `obj` (a child frame, or a texture).
local function Step(owner, obj, isTex)
	local name = obj:GetName()
	if name and _G[name] == obj then return "@" .. name, true end
	local key = KeyIn(owner, obj)
	if key then return key end
	if isTex then
		for i, t in ipairs(Textures(owner)) do if t == obj then return "#" .. i end end
	else
		for i, c in ipairs({ owner:GetChildren() }) do if c == obj then return "#c" .. i end end
	end
end

local function Join(base, step, absolute)
	if absolute or base == "" then return step end
	return base .. "." .. step
end

local function Resolve(root, path)
	local cur = root
	for step in path:gmatch("[^%.]+") do
		if not cur then return nil end
		local first = step:sub(1, 1)
		if first == "@" then
			cur = _G[step:sub(2)]
		elseif step == "^" then
			-- (the frame around this one: textures of the window a page sits in)
			cur = type(cur) == "table" and cur.GetParent and cur:GetParent() or nil
		elseif step:match("^#c%d+$") then
			cur = cur.GetChildren and select(tonumber(step:sub(3)), cur:GetChildren()) or nil
		elseif step:match("^#%d+$") then
			cur = Textures(cur)[tonumber(step:sub(2))]
		else
			cur = type(cur) == "table" and cur[step] or nil
		end
	end
	if type(cur) == "table" and cur.IsObjectType and cur:IsObjectType("Texture") then return cur end
end

--------------------------------------------------------------------------------
-- Applying, putting back
--------------------------------------------------------------------------------
local origs = setmetatable({}, { __mode = "k" })     -- [texture] = what it was before we changed it
local owners = setmetatable({}, { __mode = "k" })    -- [texture] = { fn, path }
local barOf = setmetatable({}, { __mode = "k" })     -- [texture] = the hidden scroll bar it's widened over
local busy = false

local function Points(tex)
	local pts = {}
	for i = 1, tex:GetNumPoints() do pts[i] = { tex:GetPoint(i) } end
	return pts
end

local function Shift(tex, dx, dy)
	if dx == 0 and dy == 0 then return end
	local pts = Points(tex)
	if #pts == 0 then return end
	tex:ClearAllPoints()
	for _, p in ipairs(pts) do tex:SetPoint(p[1], p[2], p[3], (Num(p[4]) or 0) + dx, (Num(p[5]) or 0) + dy) end
end

local function SetPoints(tex, pts)
	tex:ClearAllPoints()
	for _, p in ipairs(pts) do tex:SetPoint(p[1], p[2], p[3], Num(p[4]) or 0, Num(p[5]) or 0) end
end

local function EffScale(r)
	if r.GetEffectiveScale then
		local ok, v = pcall(r.GetEffectiveScale, r)
		if ok and Num(v) then return v end
	end
	local p = r.GetParent and r:GetParent()
	return p and Num(p:GetEffectiveScale()) or 1
end

-- The window a texture is in: its outermost frame below the screen (the quest window, not its reward
-- page - a page can stay its stock size when the window's made bigger). Stretching fits it to this.
local function WindowOf(tex, fallback)
	local p = tex.GetParent and tex:GetParent()
	for _ = 1, 20 do
		local up = p and p.GetParent and p:GetParent()
		if not up or up == UIParent then break end
		p = up
	end
	return p or fallback
end

local function Across(s) return s.stretch == "w" or s.stretch == "wh" end
local function Down(s) return s.stretch == "h" or s.stretch == "wh" end

-- Stretched to the moved frame: its own top-left kept, its right edge (across), bottom edge (down) or
-- both held to the frame's, `inset` in from them - so it follows the frame as that's resized.
local function Stretch(tex, s, f)
	local l, t = Num(tex:GetLeft()), Num(tex:GetTop())
	local fl, ft = Num(f:GetLeft()), Num(f:GetTop())
	if not (l and t and fl and ft) then return end
	local ts, fs = EffScale(tex), EffScale(f)
	local x, y = (l * ts - fl * fs) / ts, (t * ts - ft * fs) / ts
	-- (how far in from the frame's right / bottom: the Inset box for both, or a width / height typed
	-- for a stretched texture, which sets its own)
	local insetR, insetB = s.insetR or s.inset or 0, s.insetB or s.inset or 0
	tex:ClearAllPoints()
	tex:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
	if s.stretch == "w" then
		tex:SetPoint("TOPRIGHT", f, "TOPRIGHT", -insetR, y)
	elseif s.stretch == "h" then
		tex:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, insetB)
	else
		tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -insetR, insetB)
	end
end

-- A width or height typed for a texture stretched that way: kept stretched (it still follows the
-- frame), with its edge that far in from the frame's to make it that size now. The field to set
-- and its value, or nil when it isn't stretched that way.
local function StretchedSize(tex, s, f, field, value)
	if not (f and value) then return nil end
	local ts, fs = EffScale(tex), EffScale(f)
	if field == "w" and Across(s) then
		local l, fr = Num(tex:GetLeft()), Num(f:GetRight())
		if l and fr then return "insetR", math.floor(((fr * fs) / ts - (l + value)) * 10 + 0.5) / 10 end
	elseif field == "h" and Down(s) then
		local t, fb = Num(tex:GetTop()), Num(f:GetBottom())
		if t and fb then return "insetB", math.floor(((t - value) - (fb * fs) / ts) * 10 + 0.5) / 10 end
	end
	return nil
end

local Reapply
local hooked = setmetatable({}, { __mode = "k" })
local pending, pendingQueued = {}, false
local function QueueReapply(tex)
	pending[tex] = true
	if pendingQueued then return end
	pendingQueued = true
	C_Timer.After(0, function()
		pendingQueued = false
		local list = pending
		pending = {}
		for t in pairs(list) do
			-- (the game anchored it anew: those are its own anchors now, what a reset goes back to)
			local o = origs[t]
			if o and o.ptsStale then
				o.pts, o.ptsStale = Points(t), nil
			end
			Reapply(t)
		end
		-- (the panel shows what it is now)
		if TE.panel and TE.panel:IsShown() then TE:Refresh() end
	end)
end

-- (the game setting it again - its size from the atlas, its anchors on show: ours after)
local POINT_METHODS = { SetPoint = true, ClearAllPoints = true, SetAllPoints = true }

-- What the game sets from now on is what a reset goes back to (not what it was when first seen: the
-- game sizes some art again on every show).

-- Textures as the game made them, taken as this addon loads - before MoveAnything or a saved setting
-- has touched them: what a reset goes back to (size, anchors, layer, opacity, shown).
local defaults = setmetatable({}, { __mode = "k" })    -- [texture] = { w, h }
local function Snapshot(tex)
	if defaults[tex] or not (tex and tex.GetSize) then return end
	local ok, w, h = pcall(tex.GetSize, tex)
	if ok and Num(w) and Num(h) and w > 0 and h > 0 then
		local pts = {}
		for i = 1, tex:GetNumPoints() do pts[i] = { tex:GetPoint(i) } end
		local layer, sub = tex:GetDrawLayer()
		defaults[tex] = { w, h, pts = pts, layer = layer, sub = sub or 0, alpha = Num(tex:GetAlpha()) or 1, shown = tex:IsShown() }
	end
end
local function SnapshotFrame(f, depth)
	if not (f and f.GetRegions) or (f.IsForbidden and f:IsForbidden()) then return end
	for _, r in ipairs({ f:GetRegions() }) do
		if r:IsObjectType("Texture") then Snapshot(r) end
	end
	if (depth or 0) < MAX_DEPTH and f.GetChildren then
		for _, c in ipairs({ f:GetChildren() }) do SnapshotFrame(c, (depth or 0) + 1) end
	end
end
local function Track(tex, m, a1, a2)
	local o = origs[tex]
	if not o then return end
	if POINT_METHODS[m] then
		o.ptsStale = true
	elseif m == "SetSize" then
		o.w, o.h, o.sized = Num(a1) or o.w, Num(a2) or o.h, true
	elseif m == "SetWidth" then
		o.w, o.sized = Num(a1) or o.w, true
	elseif m == "SetHeight" then
		o.h, o.sized = Num(a1) or o.h, true
	elseif m == "SetAtlas" and a2 then
		-- (the game sized it to new art - a quest's own parchment: that art's size from now on)
		local info = type(a1) == "string" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a1)
		if info and Num(info.width) and Num(info.height) then
			o.w, o.h, o.sized, o.atlasSized = info.width, info.height, nil, true
		end
	elseif m == "SetDrawLayer" then
		o.layer, o.sub = a1 or o.layer, a2 or 0
	elseif m == "SetAlpha" then
		o.alpha = Num(a1) or o.alpha
	elseif m == "Show" then
		o.shown = true
	elseif m == "Hide" then
		o.shown = false
	elseif m == "SetShown" then
		o.shown = a1 and true or false
	end
end

local function HookTex(tex)
	if hooked[tex] then return end
	hooked[tex] = true
	for _, m in ipairs({ "SetSize", "SetWidth", "SetHeight", "SetPoint", "ClearAllPoints", "SetAllPoints",
		"SetDrawLayer", "SetAlpha", "Show", "Hide", "SetShown", "SetAtlas" }) do
		if type(tex[m]) == "function" then
			hooksecurefunc(tex, m, function(_, a1, a2)
				if busy then return end
				Track(tex, m, a1, a2)
				if POINT_METHODS[m] then tex.maShift, tex.maPoints = nil, nil end
				-- (widened over a hidden scroll bar, and the game sized it: widened again from its new size)
				if barOf[tex] and (m == "SetSize" or m == "SetWidth" or m == "SetAtlas") then TE.BarTexChanged(tex) end
				if m ~= "Hide" then QueueReapply(tex) end
			end)
		end
	end
end

local function Capture(tex)
	local o = origs[tex]
	if o then return o end
	local layer, sub = tex:GetDrawLayer()
	local w, h = tex:GetSize()
	-- (as the game has it now - nothing here has changed it yet: its anchors, layer, opacity, shown -
	-- what a reset puts back, kept up as the game changes them)
	o = { w = Num(w), h = Num(h), layer = layer, sub = sub or 0, alpha = Num(tex:GetAlpha()) or 1, shown = tex:IsShown(),
		pts = Points(tex) }
	origs[tex] = o
	HookTex(tex)
	return o
end


local function ApplyTex(tex, s, f)
	local o = Capture(tex)
	busy = true
	pcall(function()
		if s.w and not Across(s) then tex:SetWidth(s.w) end
		if s.h and not Down(s) then tex:SetHeight(s.h) end
		local have = tex.maShift or { 0, 0 }
		-- (stretched: from the game's own anchors each time, kept the first time - our shift off them)
		if s.stretch and f then
			if tex.maPoints then
				SetPoints(tex, tex.maPoints)
			else
				Shift(tex, -have[1], -have[2])
				tex.maPoints = Points(tex)
			end
			Stretch(tex, s, WindowOf(tex, f))
			have = { 0, 0 }
		elseif tex.maPoints then
			SetPoints(tex, tex.maPoints)
			tex.maPoints = nil
			have = { 0, 0 }
		end
		local want = { s.dx or 0, s.dy or 0 }
		Shift(tex, want[1] - have[1], want[2] - have[2])
		tex.maShift = (want[1] ~= 0 or want[2] ~= 0) and want or nil
		if s.layer or s.sub then tex:SetDrawLayer(s.layer or o.layer, s.sub or o.sub or 0) end
		if s.alpha then tex:SetAlpha(s.alpha) end
		if s.hidden then tex:Hide() end
	end)
	busy = false
end

-- The game's own size for it, best first: a size the game itself set since it loaded; its new art's,
-- when the game changed the art at that art's size; the size it had as this addon loaded; its art's;
-- what it was when first seen here.
local function AtlasSize(tex)
	local atlas = tex.GetAtlas and tex:GetAtlas()
	if atlas and atlas ~= "" and C_Texture and C_Texture.GetAtlasInfo then
		local info = C_Texture.GetAtlasInfo(atlas)
		if info and Num(info.width) and Num(info.height) and info.width > 0 and info.height > 0 then
			return info.width, info.height
		end
	end
end
local function GameSize(tex)
	local o = origs[tex] or {}
	if o.sized then return o.w, o.h, "set by the game since it loaded" end
	if o.atlasSized then
		local w, h = AtlasSize(tex)
		if w then return w, h, "its art's, as the game set it" end
	end
	local d = defaults[tex]
	if d then return d[1], d[2], "taken as the addon loaded" end
	-- (not its art's own size: the game often draws art at another - the quest parchment's art is 649
	-- tall, drawn at 407)
	return o.w, o.h, "as first seen"
end
TE.GameSize = GameSize

-- Back to how it was, for what `s` had changed. full (a reset): all of it - the game's own size,
-- anchors, draw layer, opacity and shown - whatever was changed, by this or anything else.
local function RestoreTex(tex, s, full)
	local o = origs[tex]
	if not o or not s then return end
	local gw, gh = GameSize(tex)
	busy = true
	pcall(function()
		if full then
			-- (the game's own anchors: as it last set them, else as it had them at load)
			local pts = o.pts or (defaults[tex] and defaults[tex].pts)
			if pts and #pts > 0 then
				SetPoints(tex, pts)
			elseif tex.maPoints then
				SetPoints(tex, tex.maPoints)
			elseif tex.maShift then
				Shift(tex, -tex.maShift[1], -tex.maShift[2])
			end
			tex.maPoints, tex.maShift = nil, nil
			if gw and gh then tex:SetSize(gw, gh) end
			tex:SetDrawLayer(o.layer, o.sub or 0)
			tex:SetAlpha(o.alpha or 1)
			if o.shown then tex:Show() else tex:Hide() end
			return
		end
		if tex.maPoints then
			SetPoints(tex, tex.maPoints)
			tex.maPoints, tex.maShift = nil, nil
		elseif tex.maShift then
			Shift(tex, -tex.maShift[1], -tex.maShift[2])
			tex.maShift = nil
		end
		if s.w and gw then tex:SetWidth(gw) end
		if s.h and gh then tex:SetHeight(gh) end
		if s.layer or s.sub then tex:SetDrawLayer(o.layer, o.sub) end
		if s.alpha then tex:SetAlpha(o.alpha) end
		if s.hidden and o.shown then tex:Show() end
	end)
	busy = false
	-- (widened over a hidden scroll bar: widened again from the size it's back at)
	if full and barOf[tex] then TE.BarTexChanged(tex) end
end

local function Opt(fn, create) return fn and MovAny:GetUserData(fn, nil, create) end

local function Setting(fn, path)
	local opt = Opt(fn)
	return opt and opt.textures and opt.textures[path]
end

Reapply = function(tex)
	local own = owners[tex]
	local s = own and Setting(own.fn, own.path)
	if s then ApplyTex(tex, s, own.fn and _G[own.fn]) end
end

-- (a frame showing or resized: its textures' settings again, after the game's own)
local framesHooked = setmetatable({}, { __mode = "k" })
local function HookFrame(f)
	if framesHooked[f] or not f.HookScript then return end
	framesHooked[f] = true
	local function Again()
		local fn = f:GetName()
		local opt = Opt(fn)
		if not (opt and opt.textures) then return end
		for path in pairs(opt.textures) do
			local tex = Resolve(f, path)
			if tex then QueueReapply(tex) end
		end
	end
	f:HookScript("OnShow", Again)
	f:HookScript("OnSizeChanged", Again)
end

-- The texture at a path, if it's the one the setting was made on.
local function Find(f, path, s)
	local tex = Resolve(f, path)
	if not tex then return nil end
	if s and s.fp and path:match("#%d+") then
		local o = origs[tex]
		local layer = o and o.layer or tex:GetDrawLayer()
		if layer ~= s.fp then return nil end
	end
	return tex
end

--------------------------------------------------------------------------------
-- Scroll bars (opt.hideIdleBars, per frame: the panel's "Hide unneeded scroll bars"). Each scroll bar in
-- the frame shows only while there's more than fits - a window made taller, a short quest's text - and
-- comes back as soon as there is. While one's hidden, the background art beside it (a quest page's
-- parchment) is widened over where it was, to the bar's right edge; back to its own width as the bar
-- shows. Off: the bars as the game has them, the art its own width.
--------------------------------------------------------------------------------
local BAR_DEPTH = 6
local QuestText = {}   -- (the quest window's text, widened to its text area: further down)
local BAR_EDGE = 9  -- past the bar's right edge: where its border would reach
local barState = setmetatable({}, { __mode = "k" })   -- [bar] = { on, orig, widened = { [tex] = own width } }

local function EachBar(f, fn, depth)
	depth = depth or 0
	if not (f and f.GetChildren) or (f.IsForbidden and f:IsForbidden()) or depth > BAR_DEPTH then return end
	for _, c in ipairs({ f:GetChildren() }) do
		if not (c.IsForbidden and c:IsForbidden()) then
			if type(c.SetHideIfUnscrollable) == "function" and type(c.Update) == "function" then
				fn(c)
			else
				EachBar(c, fn, depth + 1)
			end
		end
	end
end

-- Background art that ends where the bar begins: on the page the bar's scroll area sits on (or in the
-- scroll area itself), drawn behind, wide, held by one anchor, its right edge between the scroll area's
-- right and the bar's, alongside the bar. Each with how far it is to the bar's right edge.
local function ArtBeside(bar)
	local out = {}
	local scroll = bar:GetParent()
	local bs = EffScale(bar)
	if not scroll then return out end
	local bl, br, bt, bb = Num(bar:GetLeft()), Num(bar:GetRight()), Num(bar:GetTop()), Num(bar:GetBottom())
	if not (bl and br and bt and bb) then
		-- (a hidden bar with no place worked out: where the game puts it, beside its scroll area)
		local sr0, st0, sb0, bw = Num(scroll:GetRight()), Num(scroll:GetTop()), Num(scroll:GetBottom()), Num(bar:GetWidth())
		if not (sr0 and st0 and sb0 and bw) then return out end
		bl = sr0 + (Num(scroll.scrollBarX) or 9)
		br, bt, bb = bl + bw, st0, sb0
		bs = EffScale(scroll)
	end
	bl, br, bt, bb = bl * bs, br * bs, bt * bs, bb * bs
	local sr = Num(scroll:GetRight())
	sr = sr and sr * EffScale(scroll) or bl
	for _, holder in ipairs({ scroll:GetParent(), scroll }) do
		for _, tex in ipairs(Textures(holder)) do
			local layer = tex:GetDrawLayer()
			local own = owners[tex]
			local s = own and Setting(own.fn, own.path)
			-- (one sized or stretched in the editor: left to that)
			if not (s and (s.w or s.stretch)) and (layer == "BACKGROUND" or layer == "BORDER") and tex:IsShown()
				and tex:GetNumPoints() == 1 then
				local ts = EffScale(tex)
				local w, r, t, b = Num(tex:GetWidth()), Num(tex:GetRight()), Num(tex:GetTop()), Num(tex:GetBottom())
				if w and r and t and b and w >= 100 then
					r, t, b = r * ts, t * ts, b * ts
					if r >= math.min(sr, bl) - 30 and r < br - 1 and t > bb and b < bt then
						out[#out + 1] = { tex = tex, gap = (br - r) / ts + BAR_EDGE }
					end
				end
			end
		end
	end
	return out
end

local function Unwiden(bar)
	local st = barState[bar]
	if not st then return end
	for tex, w in pairs(st.widened) do
		busy = true
		pcall(tex.SetWidth, tex, w)
		busy = false
		barOf[tex] = nil
	end
	st.widened = {}
	-- (a quest page's text area, widened over where the bar was)
	local scroll = bar:GetParent()
	if st.scrollBase and scroll then
		MovAny.noRestretch = true
		pcall(scroll.SetWidth, scroll, st.scrollBase)
		MovAny.noRestretch = nil
		st.scrollBase, st.scrollW = nil, nil
	end
end

local function Widen(bar)
	local st = barState[bar]
	if not st then return end
	Unwiden(bar)
	if not st.on or bar:IsShown() then return end
	for _, a in ipairs(ArtBeside(bar)) do
		local tex = a.tex
		local w = Num(tex:GetWidth())
		if w and a.gap > 0.5 then
			Capture(tex)
			busy = true
			pcall(tex.SetWidth, tex, w + a.gap)
			busy = false
			st.widened[tex] = w
			barOf[tex] = bar
		end
	end
	-- (a quest page with its text widened: its text area over where the bar was, to the bar's right edge)
	local scroll = bar:GetParent()
	if QuestText.On() and QuestText.scrolls[scroll] then
		local sw, sr, br = Num(scroll:GetWidth()), Num(scroll:GetRight()), Num(bar:GetRight())
		if not br and sr then
			local bw = Num(bar:GetWidth())
			br = bw and (sr + (Num(scroll.scrollBarX) or 9) + bw)
		end
		if sw and sr and br and br > sr then
			local w = sw + (br * EffScale(bar) - sr * EffScale(scroll)) / EffScale(scroll)
			MovAny.noRestretch = true
			pcall(scroll.SetWidth, scroll, w)
			MovAny.noRestretch = nil
			st.scrollBase, st.scrollW = sw, w
		end
	end
	QuestText.Soon()
end

-- (once things have settled: a bar hides or shows inside the game's own scroll update)
local barQueue, barQueued = {}, false
local function QueueBar(bar)
	barQueue[bar] = true
	if barQueued then return end
	barQueued = true
	C_Timer.After(0, function()
		barQueued = false
		local list = barQueue
		barQueue = {}
		for b in pairs(list) do pcall(Widen, b) end
	end)
end

function TE.BarTexChanged(tex)
	local bar = barOf[tex]
	local st = bar and barState[bar]
	-- (the size the game set is its own now: not put back over it)
	if st then st.widened[tex] = nil end
	barOf[tex] = nil
	if bar then QueueBar(bar) end
end

local barFrameHooked = setmetatable({}, { __mode = "k" })
local function EnableBars(f)
	EachBar(f, function(bar)
		local st = barState[bar]
		if not st then
			st = { orig = bar.hideIfUnscrollable and true or false, widened = {} }
			barState[bar] = st
			bar:HookScript("OnShow", function(b) if barState[b] and barState[b].on then QueueBar(b) end end)
			bar:HookScript("OnHide", function(b) if barState[b] and barState[b].on then QueueBar(b) end end)
			-- (its page opening - the bar may already be hidden, no hide to hear, and art on a closed page
			-- has no place to measure - or its scroll area / page resized: looked at again)
			local scroll = bar:GetParent()
			local function Again(fr, w)
				if not st.on then return end
				-- (the text area at the width set over the bar: that was this, nothing to do)
				if fr == scroll and st.scrollW and Num(w) and math.abs(w - st.scrollW) < 0.5 then return end
				QueueBar(bar)
			end
			for _, fr in ipairs({ scroll, scroll and scroll:GetParent() }) do
				if fr and fr.HookScript and not (fr.IsForbidden and fr:IsForbidden()) then
					fr:HookScript("OnShow", Again)
					fr:HookScript("OnSizeChanged", Again)
				end
			end
		end
		st.on = true
		if not bar.hideIfUnscrollable then pcall(bar.SetHideIfUnscrollable, bar, true) end
		QueueBar(bar)
	end)
	-- (the frame resized: the bar's place moves, the art follows)
	if not barFrameHooked[f] and f.HookScript then
		barFrameHooked[f] = true
		f:HookScript("OnSizeChanged", function(fr)
			EachBar(fr, function(bar) if barState[bar] and barState[bar].on then QueueBar(bar) end end)
		end)
	end
end

local function DisableBars(f)
	EachBar(f, function(bar)
		local st = barState[bar]
		if not (st and st.on) then return end
		st.on = false
		Unwiden(bar)
		if (bar.hideIfUnscrollable and true or false) ~= st.orig then pcall(bar.SetHideIfUnscrollable, bar, st.orig) end
		-- (one the game always shows: shown again)
		if not st.orig then bar:Show() end
	end)
end

-- /mabars [frame]: each scroll bar in the frame (the nudger's, else the one named, else the quest
-- window) - shown or not, the setting on or not, the art found beside it and what's widened.
SLASH_MABARS1 = "/mabars"
SlashCmdList.MABARS = function(msg)
	local name = (msg or ""):match("^%s*(%S+)")
	local mover = MovAny.currentMover
	local f = (name and _G[name]) or (mover and mover.tagged) or _G.QuestFrame
	if type(f) ~= "table" or not f.GetChildren then maPrint("/mabars [frame name]") return end
	maPrint("scroll bars in " .. tostring(f:GetName()) .. ":")
	local n = 0
	EachBar(f, function(bar)
		n = n + 1
		local st = barState[bar]
		local scroll = bar:GetParent()
		local found = {}
		local ok, list = pcall(ArtBeside, bar)
		for _, a in ipairs(ok and list or {}) do
			found[#found + 1] = (a.tex:GetDebugName() or "?"):gsub("^.*%.", "") .. string.format(" +%.0f", a.gap)
		end
		local wid = {}
		for tex, w in pairs(st and st.widened or {}) do
			wid[#wid + 1] = (tex:GetDebugName() or "?"):gsub("^.*%.", "") .. string.format(" from %.0f", w)
		end
		maPrint(string.format("  %s: bar %s, page %s, %s; beside it: %s; widened: %s",
			tostring(scroll and scroll.GetDebugName and scroll:GetDebugName() or "?"),
			bar:IsShown() and "shown" or "hidden", (scroll and scroll:IsVisible()) and "open" or "closed",
			st and st.on and "on" or "off", #found > 0 and table.concat(found, ", ") or (ok and "none" or ("error " .. tostring(list))),
			#wid > 0 and table.concat(wid, ", ") or "none"))
	end)
	if n == 0 then maPrint("  none") end
end

--------------------------------------------------------------------------------
-- Quest text (opt.questText on QuestFrame: the panel's "Widen quest text"). The game draws the NPC quest
-- window's text at a set width (275-285) whatever the window's size - made wider, or its scroll bar
-- hidden and the text area widened over it, the text stays narrow. With this on, each page's text and
-- its scrolling area are as wide as the text area is: the game's width plus however much wider the
-- text area is than the game's. Back to the game's width when off, and wherever the same text is
-- shown outside the quest window (the quest log).
--------------------------------------------------------------------------------
QuestText.scrolls = {}      -- [scroll area] = its stock width
QuestText.set = setmetatable({}, { __mode = "k" })   -- [font string or frame] = { base = game's width, w = ours }
local QT_PAGES = { "QuestDetailScrollFrame", "QuestRewardScrollFrame", "QuestProgressScrollFrame", "QuestGreetingScrollFrame" }
for _, n in ipairs(QT_PAGES) do
	local sf = _G[n]
	local w = sf and Num(sf:GetWidth())
	if w and w > 0 then QuestText.scrolls[sf] = w end
end

function QuestText.On()
	local opt = MovAny.GetUserData and MovAny:GetUserData("QuestFrame")
	return opt and opt.questText and true or false
end

local function QTWidth(obj, extra)
	local rec = QuestText.set[obj]
	local cur = Num(obj:GetWidth())
	if not cur then return end
	-- (the game set it again since: that's its width now)
	if not rec or math.abs(cur - rec.w) > 0.5 then
		rec = { base = cur }
		QuestText.set[obj] = rec
	end
	local want = rec.base + extra
	rec.w = want
	if math.abs(cur - want) > 0.5 then pcall(obj.SetWidth, obj, want) end
end

-- Everything put back to the game's width.
function QuestText.Restore()
	for obj, rec in pairs(QuestText.set) do
		local cur = Num(obj:GetWidth())
		if cur and math.abs(cur - rec.w) < 0.5 and math.abs(cur - rec.base) > 0.5 then pcall(obj.SetWidth, obj, rec.base) end
	end
	QuestText.set = setmetatable({}, { __mode = "k" })
end

-- Text as wide as the stock text, plus however much wider the page's text area is.
local function QTWalk(fr, extra, depth)
	if depth > 6 or not fr or (fr.IsForbidden and fr:IsForbidden()) then return end
	if fr.GetRegions then
		for _, r in ipairs({ fr:GetRegions() }) do
			if r:IsObjectType("FontString") then
				local w = Num(r:GetWidth())
				local rec = QuestText.set[r]
				-- (the page's text: wide lines, not labels and counts)
				if (rec and rec.base >= 200) or (w and w >= 200 and w <= 320) then QTWidth(r, extra) end
			end
		end
	end
	if fr.GetChildren then
		for _, c in ipairs({ fr:GetChildren() }) do
			if not c:IsObjectType("Button") then QTWalk(c, extra, depth + 1) end
		end
	end
end

function QuestText.Apply()
	if not QuestText.On() then
		if next(QuestText.set) then QuestText.Restore() end
		return
	end
	for sf, stock in pairs(QuestText.scrolls) do
		local w = sf:IsVisible() and Num(sf:GetWidth())
		local child = w and sf.GetScrollChild and sf:GetScrollChild()
		if child then
			local extra = math.max(0, w - stock)
			QTWidth(child, extra)
			QTWalk(child, extra, 0)
		end
	end
end

local qtQueued = false
function QuestText.Soon()
	if qtQueued then return end
	qtQueued = true
	C_Timer.After(0, function()
		qtQueued = false
		pcall(QuestText.Apply)
	end)
end

-- (the game lays a page's text out again each time it shows one: widened after; the same text shown in
-- the quest log: back to the game's width there)
if QuestInfo_Display then
	hooksecurefunc("QuestInfo_Display", function()
		local p = QuestInfoFrame and QuestInfoFrame:GetParent()
		for _ = 1, 8 do
			if not p or p == _G.QuestFrame then break end
			p = p.GetParent and p:GetParent()
		end
		if p ~= _G.QuestFrame then
			if next(QuestText.set) then pcall(QuestText.Restore) end
			return
		end
		pcall(QuestText.Apply)
		QuestText.Soon()
	end)
end
for sf in pairs(QuestText.scrolls) do
	sf:HookScript("OnShow", QuestText.Soon)
	sf:HookScript("OnSizeChanged", QuestText.Soon)
end
if _G.QuestFrame then _G.QuestFrame:HookScript("OnShow", QuestText.Soon) end

function TE:SetQuestText(on)
	if self.frame ~= _G.QuestFrame then return end
	local opt = Opt("QuestFrame", true)
	opt.questText = on and true or nil
	-- (the text areas over hidden bars too, or back)
	EachBar(_G.QuestFrame, function(bar) if barState[bar] and barState[bar].on then QueueBar(bar) end end)
	if on then QuestText.Soon() else
		EachBar(_G.QuestFrame, function(bar) local st = barState[bar] if st and not st.on then Unwiden(bar) end end)
		QuestText.Restore()
	end
	if MovAny.UpdateGUIIfShown then MovAny:UpdateGUIIfShown(true) end
	self:Refresh()
end

-- The panel's check box: on or off for the frame in the nudger.
function TE:SetIdleBars(on)
	local f = self.frame
	if not f then return end
	local fn = f:GetName()
	if MovAny:IsProtected(f) and InCombatLockdown() then
		maPrint("Not in combat: " .. fn .. " is protected.")
		return
	end
	local opt = Opt(fn, true)
	opt.hideIdleBars = on and true or nil
	if on then EnableBars(f) else DisableBars(f) end
	if MovAny.UpdateGUIIfShown then MovAny:UpdateGUIIfShown(true) end
	self:Refresh()
end

--------------------------------------------------------------------------------
-- The module: applied with the frame's other settings, reset with them
--------------------------------------------------------------------------------
MovAny:AddModule("Textures", {
	vars = { "textures", "hideIdleBars", "questText" },
	IsValidObject = function(self, o) return o.GetRegions ~= nil end,
	Apply = function(self, e, f, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if opt and opt.hideIdleBars and f and f.GetChildren then pcall(EnableBars, f) end
		if opt and opt.questText and f == _G.QuestFrame then QuestText.Soon() end
		if not (opt and opt.textures and f and f.GetRegions) then return end
		local fn = f:GetName()
		for path, s in pairs(opt.textures) do
			local tex = Find(f, path, s)
			if tex then
				owners[tex] = { fn = fn, path = path }
				ApplyTex(tex, s, f)
			end
		end
		HookFrame(f)
	end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData
		if opt and opt.hideIdleBars and f then
			pcall(DisableBars, f)
			if not readOnly then opt.hideIdleBars = nil end
		end
		if opt and opt.questText and f == _G.QuestFrame and not readOnly then
			opt.questText = nil
			pcall(QuestText.Restore)
		end
		if not (opt and opt.textures and f and f.GetRegions) then return end
		for path, s in pairs(opt.textures) do
			local tex = Find(f, path, s)
			if tex then RestoreTex(tex, s, true) end
		end
		if not readOnly then
			opt.textures = nil
			if TE.panel and TE.panel:IsShown() then TE:Refresh() end
		end
	end,
})

--------------------------------------------------------------------------------
-- Changing one (from the panel)
--------------------------------------------------------------------------------
local function Empty(s)
	for k in pairs(s) do if k ~= "fp" then return false end end
	return true
end

-- Sets (or clears, with nil) one thing on a texture of the frame in the nudger.
function TE:Set(node, field, value)
	local f, tex = self.frame, node and node.obj
	if not (f and tex) then return end
	local fn = f:GetName()
	if MovAny:IsProtected(f) and InCombatLockdown() then
		maPrint("Not in combat: " .. fn .. " is protected.")
		return
	end
	local opt = Opt(fn, true)
	opt.textures = opt.textures or {}
	local s = opt.textures[node.path]
	if not s then
		local o = Capture(tex)
		s = { fp = node.path:match("#%d+") and o.layer or nil }
		opt.textures[node.path] = s
	end
	owners[tex] = { fn = fn, path = node.path }
	-- (a width / height for a texture stretched that way: it stays stretched, its edge moved in to
	-- make it that size; empty: back to the frame's edge)
	if (field == "w" and Across(s)) or (field == "h" and Down(s)) then
		local key = field == "w" and "insetR" or "insetB"
		if value == nil then
			s[key] = nil
		else
			local k, v = StretchedSize(tex, s, WindowOf(tex, f), field, value)
			if k then s[k] = v end
		end
		field, value = key, s[key]
	end
	if field == "inset" then s.insetR, s.insetB = nil, nil end
	if value == nil then
		local old = { [field] = true }
		RestoreTex(tex, old)
		s[field] = nil
	else
		s[field] = value
	end
	ApplyTex(tex, s, f)
	-- (a size the game doesn't take - held by two anchors, its size comes from them: say so, once it's
	-- entered rather than at each key typed)
	if (field == "w" or field == "h") and value and not self.quiet and not (field == "w" and Across(s) or field == "h" and Down(s)) then
		local got = field == "w" and tex:GetWidth() or tex:GetHeight()
		if Num(got) and math.abs(got - value) > 0.5 then
			maPrint(node.path .. ": its " .. (field == "w" and "width" or "height") .. " stays " .. math.floor(got + 0.5)
				.. " - it's held by " .. tex:GetNumPoints() .. " anchors, which set its size. Tick Stretch across/down to hold it to the frame instead.")
		end
	end
	-- (stretch ticked or unticked: what it did - its size, anchors, and its edges against the frame's)
	if field == "stretch" and not self.quiet then
		C_Timer.After(0, function()
			local w, h = tex:GetSize()
			local win = WindowOf(tex, f)
			local r, b, fr, fb = tex:GetRight(), tex:GetBottom(), win:GetRight(), win:GetBottom()
			local ts, fs = EffScale(tex), EffScale(win)
			local function N(v) return Num(v) and string.format("%.0f", v) or "?" end
			local pts = {}
			for i = 1, tex:GetNumPoints() do
				local p, rel, rp, x, y = tex:GetPoint(i)
				pts[#pts + 1] = tostring(p) .. ">" .. tostring(rel and rel.GetName and rel:GetName() or rel) .. ":" .. tostring(rp)
					.. " " .. N(x) .. "," .. N(y)
			end
			maPrint(node.path .. ": stretch " .. tostring(s.stretch or "off") .. " - now " .. N(w) .. "x" .. N(h)
				.. "; its right / bottom " .. N(Num(r) and r * ts) .. " / " .. N(Num(b) and b * ts)
				.. ", " .. (win:GetName() or "window") .. "'s " .. N(Num(fr) and fr * fs) .. " / " .. N(Num(fb) and fb * fs)
				.. (win:IsShown() and "" or " (window hidden: stretched when it shows)")
				.. "; anchors: " .. table.concat(pts, "; "))
		end)
	end
	if Empty(s) then opt.textures[node.path] = nil end
	if not next(opt.textures) then opt.textures = nil end
	HookFrame(f)
	if MovAny.UpdateGUIIfShown then MovAny:UpdateGUIIfShown(true) end
	self:Refresh()
end

function TE:ResetNode(node)
	local f, tex = self.frame, node and node.obj
	if not (f and tex) then return end
	local opt = Opt(f:GetName())
	local s = opt and opt.textures and opt.textures[node.path]
	-- (nothing saved on it, it's still put back to the game's size: it can be left at any size)
	Capture(tex)
	RestoreTex(tex, s or {}, true)
	if s then
		opt.textures[node.path] = nil
		if not next(opt.textures) then opt.textures = nil end
	end
	self:Refresh()
end

function TE:ResetAll()
	local f = self.frame
	if not f then return end
	local opt = Opt(f:GetName())
	local done = {}
	for path, s in pairs((opt and opt.textures) or {}) do
		local tex = Find(f, path, s)
		if tex then
			RestoreTex(tex, s, true)
			done[tex] = true
		end
	end
	if opt then opt.textures = nil end
	-- (and every other texture on it and its child frames, back to the game's size)
	local function Walk(fr, depth)
		if not (fr and fr.GetRegions) or (fr.IsForbidden and fr:IsForbidden()) then return end
		for _, tex in ipairs(Textures(fr)) do
			if not done[tex] then
				Capture(tex)
				RestoreTex(tex, {}, true)
			end
		end
		if depth < MAX_DEPTH and fr.GetChildren then
			for _, c in ipairs({ fr:GetChildren() }) do Walk(c, depth + 1) end
		end
	end
	Walk(f, 0)
	self:Refresh(true)
end

--------------------------------------------------------------------------------
-- The tree
--------------------------------------------------------------------------------
local expanded = setmetatable({}, { __mode = "k" })

local function ShortFile(tex)
	local atlas = tex.GetAtlas and tex:GetAtlas()
	if atlas and atlas ~= "" then return atlas end
	local file = tex:GetTexture()
	if type(file) == "string" then return file:match("([^\\/]+)$") or file end
	if type(file) == "number" then return "file " .. file end
	return "colour"
end

-- Every row: frames (that have textures somewhere under them) and textures, in order, as shown now.
function TE:Build()
	local rows, count = {}, 0
	local root = self.frame
	local function HasTextures(fr, depth)
		if #Textures(fr) > 0 then return true end
		if depth >= MAX_DEPTH or not fr.GetChildren then return false end
		for _, c in ipairs({ fr:GetChildren() }) do
			if not (c.IsForbidden and c:IsForbidden()) and HasTextures(c, depth + 1) then return true end
		end
		return false
	end
	-- (searching: every texture whose name, address or file has the text, under the frames that hold
	-- it - open or closed)
	local filter = self.filter and self.filter ~= "" and self.filter:lower() or nil
	local function Match(node)
		local hay = node.step .. " " .. node.path .. (node.kind == "tex" and (" " .. ShortFile(node.obj)) or "")
		return hay:lower():find(filter, 1, true) ~= nil
	end
	local function Walk(fr, path, depth, out)
		for _, tex in ipairs(Textures(fr)) do
			if count >= MAX_NODES then return end
			local step, abs = Step(fr, tex, true)
			if step then
				count = count + 1
				local node = { kind = "tex", obj = tex, depth = depth, path = Join(path, step, abs), step = step }
				if not filter or Match(node) then out[#out + 1] = node end
			end
		end
		if depth >= MAX_DEPTH or not fr.GetChildren then return end
		for _, c in ipairs({ fr:GetChildren() }) do
			if count >= MAX_NODES then return end
			if not (c.IsForbidden and c:IsForbidden()) and HasTextures(c, depth + 1) then
				local step, abs = Step(fr, c, false)
				if step then
					count = count + 1
					local p = Join(path, step, abs)
					local node = { kind = "frame", obj = c, depth = depth, path = p, step = step }
					if filter then
						local under = {}
						Walk(c, p, depth + 1, under)
						if #under > 0 or Match(node) then
							node.open = true
							out[#out + 1] = node
							for _, n in ipairs(under) do out[#out + 1] = n end
						end
					else
						out[#out + 1] = node
						if expanded[c] then Walk(c, p, depth + 1, out) end
					end
				end
			end
		end
	end
	if root then Walk(root, "", 0, rows) end
	-- (the frames around it, up to its window - their own textures: a page's parchment is often the
	-- window's, as the gossip window's Background is GossipFrame's, not its page's)
	local up, path, level = root and root:GetParent(), "", 0
	while up and up ~= UIParent and level < 4 and count < MAX_NODES do
		level = level + 1
		path = path == "" and "^" or (path .. ".^")
		local texs = Textures(up)
		if #texs > 0 then
			local node = { kind = "frame", obj = up, depth = 0, path = path, open = true,
				step = "|cff80c0ff(around it)|r " .. (up:GetName() or up:GetDebugName() or "frame") }
			local under = {}
			for _, tex in ipairs(texs) do
				if count >= MAX_NODES then break end
				local step, abs = Step(up, tex, true)
				if step then
					count = count + 1
					local n = { kind = "tex", obj = tex, depth = 1, path = Join(path, step, abs), step = step }
					if not filter or Match(n) then under[#under + 1] = n end
				end
			end
			if #under > 0 then
				rows[#rows + 1] = node
				for _, n in ipairs(under) do rows[#rows + 1] = n end
			end
		end
		up = up:GetParent()
	end
	self.rows = rows
	return rows
end

--------------------------------------------------------------------------------
-- The outline over a texture
--------------------------------------------------------------------------------
local function Outline(r, g, b)
	local o = CreateFrame("Frame", nil, UIParent)
	o:SetFrameStrata("TOOLTIP")
	o:Hide()
	local fill = o:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(r, g, b, 0.12)
	for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
		{ "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil } }) do
		local t = o:CreateTexture(nil, "OVERLAY")
		t:SetColorTexture(r, g, b, 0.9)
		t:SetPoint(side[1])
		t:SetPoint(side[2])
		if side[3] then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
	end
	return o
end

local function ShowOutline(o, tex)
	if not tex then o:Hide() return end
	o:ClearAllPoints()
	local ok = pcall(function()
		o:SetPoint("TOPLEFT", tex, "TOPLEFT")
		o:SetPoint("BOTTOMRIGHT", tex, "BOTTOMRIGHT")
	end)
	o:SetShown(ok)
end

--------------------------------------------------------------------------------
-- The panel
--------------------------------------------------------------------------------
local function Tip(widget, text)
	widget.tooltipText = text
	widget:SetScript("OnEnter", MovAny_TooltipShow)
	widget:SetScript("OnLeave", MovAny_TooltipHide)
end

-- A number box: Enter sets it, the mouse wheel steps it (Shift: 10 times as much), empty clears it.
local function NumBox(parent, label, width, step, onSet)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 18)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlightSmall")
	box:SetJustifyH("CENTER")
	box.label = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	box.label:SetPoint("RIGHT", box, "LEFT", -6, 0)
	box.label:SetText(label)
	box:SetScript("OnEnterPressed", function(self)
		local text = self:GetText():match("^%s*(.-)%s*$")
		onSet(text == "" and nil or tonumber(text))
		self:ClearFocus()
	end)
	-- (as it's typed: each whole number, live - empty waits for Enter)
	box:SetScript("OnTextChanged", function(self, userInput)
		if not userInput then return end
		local v = tonumber((self:GetText():match("^%s*(.-)%s*$")))
		if not v then return end
		TE.quiet = true
		local ok, err = pcall(onSet, v)
		TE.quiet = nil
		if not ok then geterrorhandler()(err) end
	end)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() TE:Refresh() end)
	box:EnableMouseWheel(true)
	box:SetScript("OnMouseWheel", function(self, delta)
		local v = tonumber(self:GetText()) or 0
		onSet(v + delta * step * (IsShiftKeyDown() and 10 or 1))
	end)
	return box
end

function TE:Create()
	if self.panel then return end
	local p = CreateFrame("Frame", "MATexturePanel", MANudger, "BackdropTemplate")
	p:SetSize(520, 566)
	p:SetPoint("TOPLEFT", MANudger, "TOPRIGHT", 6, 0)
	p:SetFrameStrata("DIALOG")
	p:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
	p:EnableMouse(true)
	p:Hide()
	self.panel = p
	-- (dragged anywhere by its background; right-click it to put it back beside the nudger)
	p:SetMovable(true)
	p:SetClampedToScreen(true)
	p:RegisterForDrag("LeftButton")
	p:SetScript("OnDragStart", function(self) self:StartMoving() end)
	p:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false)
		TE.moved = true
	end)
	p:SetScript("OnMouseUp", function(_, mouse)
		if mouse == "RightButton" and TE.moved then
			TE.moved = nil
			TE:Place()
		end
	end)
	-- (solid behind the dialog background, which lets what's under it show through)
	local solid = p:CreateTexture(nil, "BACKGROUND", nil, -8)
	solid:SetPoint("TOPLEFT", 11, -12)
	solid:SetPoint("BOTTOMRIGHT", -12, 11)
	solid:SetColorTexture(0.04, 0.04, 0.05, 0.96)
	-- (over the Fade panel, should they ever meet)
	p:SetFrameLevel(MANudger:GetFrameLevel() + 20)

	p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.title:SetPoint("TOP", 0, -16)
	local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- the search
	local search = CreateFrame("EditBox", "MATexturePanelSearch", p, "SearchBoxTemplate")
	search:SetSize(200, 20)
	search:SetPoint("TOPLEFT", 22, -36)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function(self)
		local text = self:GetText()
		TE.filter = text ~= "" and text or nil
		TE:Refresh(true)
	end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	self.search = search

	-- the tree
	local list = CreateFrame("ScrollFrame", "MATexturePanelList", p, "FauxScrollFrameTemplate")
	list:SetPoint("TOPLEFT", 16, -62)
	list:SetSize(320, ROW_H * ROWS)
	list:SetScript("OnVerticalScroll", function(sf, offset)
		FauxScrollFrame_OnVerticalScroll(sf, offset, ROW_H, function() TE:DrawRows() end)
	end)
	self.list = list
	self.rowFrames = {}

	-- the preview, right of the tree: the texture under the mouse (else the selected one), drawn as
	-- the game draws it - its art, the part of it shown, its colour - fitted in the box, its shape kept
	local PREV_W, PREV_H = 124, 124
	local box = CreateFrame("Frame", nil, p, "BackdropTemplate")
	box:SetPoint("TOPLEFT", list, "TOPRIGHT", 30, 0)
	box:SetSize(PREV_W + 8, PREV_H + 8)
	box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	box:SetBackdropColor(0.12, 0.12, 0.14, 1)
	box:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)
	box.tex = box:CreateTexture(nil, "ARTWORK")
	box.tex:SetPoint("CENTER")
	box.label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	box.label:SetPoint("TOP", box, "BOTTOM", 0, -6)
	box.label:SetWidth(PREV_W + 8)
	box.label:SetJustifyH("CENTER")
	box.label:SetWordWrap(true)
	box.label:SetHeight(110)
	box.label:SetJustifyV("TOP")
	self.preview = box
	function TE:ShowPreview(tex)
		tex = tex or (self:SelectedNode() and self:SelectedNode().obj)
		local t = box.tex
		if not tex then
			t:Hide()
			box.label:SetText("|cff999999Hover or pick a texture to see it here.|r")
			return
		end
		local atlas = tex.GetAtlas and tex:GetAtlas()
		local ok = true
		if atlas and atlas ~= "" then
			t:SetTexCoord(0, 1, 0, 1)
			ok = pcall(t.SetAtlas, t, atlas)
		else
			local file = tex:GetTexture()
			if file then
				t:SetTexture(file)
				pcall(function() t:SetTexCoord(tex:GetTexCoord()) end)
			else
				-- (a plain colour)
				t:SetColorTexture(1, 1, 1, 1)
			end
		end
		pcall(function() t:SetVertexColor(tex:GetVertexColor()) end)
		pcall(function() t:SetDesaturated(tex:IsDesaturated()) end)
		local w, h = tex:GetSize()
		w, h = Num(w) or 0, Num(h) or 0
		local k = (w > 0 and h > 0) and math.min(PREV_W / w, PREV_H / h) or 1
		t:SetSize(math.max(4, w > 0 and w * k or PREV_W), math.max(4, h > 0 and h * k or PREV_H))
		t:SetShown(ok)
		local layer, sub = tex:GetDrawLayer()
		box.label:SetText(string.format("%dx%d", w + 0.5, h + 0.5) .. "\n" .. ShortFile(tex)
			.. "\n|cff999999" .. (layer or "?"):sub(1, 1) .. (layer or "?"):sub(2):lower() .. " " .. tostring(sub or 0)
			.. (tex:IsShown() and "" or ", hidden") .. "|r")
	end
	for i = 1, ROWS do
		local r = CreateFrame("Button", nil, p)
		r:SetSize(320, ROW_H)
		r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * ROW_H)
		r:RegisterForClicks("LeftButtonUp", "MiddleButtonUp")
		r.hl = r:CreateTexture(nil, "HIGHLIGHT")
		r.hl:SetAllPoints()
		r.hl:SetColorTexture(1, 1, 1, 0.08)
		r.sel = r:CreateTexture(nil, "BACKGROUND")
		r.sel:SetAllPoints()
		r.sel:SetColorTexture(1, 0.82, 0, 0.15)
		r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.text:SetPoint("LEFT", 4, 0)
		r.text:SetPoint("RIGHT", -4, 0)
		r.text:SetJustifyH("LEFT")
		r.text:SetWordWrap(false)
		r:SetScript("OnClick", function(self, mouse)
			local node = self.node
			if not node then return end
			-- middle click: its name to the clipboard (its global name, else its address)
			if mouse == "MiddleButton" then
				local name = node.obj.GetName and node.obj:GetName()
				local text = (name and _G[name] == node.obj) and name or node.path
				local ok = CopyToClipboard and pcall(CopyToClipboard, text)
				maPrint((ok and "Copied: " or "Couldn't copy - here it is: ") .. text)
				return
			end
			if node.kind == "frame" then
				if TE.filter or node.open then return end -- (searching, or a frame around it: always open)
				expanded[node.obj] = not expanded[node.obj]
				TE:Refresh(true)
			else
				TE.selected = node.obj
				TE:Refresh()
			end
		end)
		r:SetScript("OnEnter", function(self)
			local node = self.node
			TE.listHover = true
			if node and node.kind == "tex" then
				ShowOutline(TE.hover, node.obj)
				TE:ShowPreview(node.obj)
			end
			if node then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(node.path, 1, 1, 1)
				if node.kind == "tex" then
					local layer, sub = node.obj:GetDrawLayer()
					GameTooltip:AddLine((layer or "?") .. " " .. tostring(sub or 0) .. ", " .. node.obj:GetNumPoints() .. " anchor(s)", 1, 0.82, 0)
					GameTooltip:AddLine(ShortFile(node.obj), 0.8, 0.8, 0.8)
					GameTooltip:AddLine("Click to select it.", 0.6, 0.6, 0.6)
				else
					GameTooltip:AddLine("Click to open or close.", 0.6, 0.6, 0.6)
				end
				GameTooltip:AddLine("Middle-click: copy its name.", 0.6, 0.6, 0.6)
				GameTooltip:Show()
			end
		end)
		r:SetScript("OnLeave", function()
			TE.listHover = nil
			TE.hover:Hide()
			TE:ShowPreview()
			GameTooltip:Hide()
		end)
		self.rowFrames[i] = r
	end

	-- the editor
	local top = -62 - ROW_H * ROWS - 14
	p.selLabel = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	p.selLabel:SetPoint("TOPLEFT", 18, top)
	p.selLabel:SetPoint("RIGHT", -18, 0)
	p.selLabel:SetJustifyH("LEFT")
	p.selLabel:SetWordWrap(false)

	local function Sel() return TE:SelectedNode() end
	local y = top - 26
	self.wBox = NumBox(p, "Width", 56, 1, function(v) TE:Set(Sel(), "w", v and math.max(0, v) or nil) end)
	self.wBox:SetPoint("TOPLEFT", 60, y)
	self.hBox = NumBox(p, "Height", 56, 1, function(v) TE:Set(Sel(), "h", v and math.max(0, v) or nil) end)
	self.hBox:SetPoint("LEFT", self.wBox, "RIGHT", 56, 0)
	Tip(self.wBox, "Width\n\nEnter: set it. Mouse wheel: 1 (Shift: 10). Empty + Enter: back to the game's (the \"game\" size above)."
		.. "\n\nA texture held by two corners takes its size from them: move one of its edges instead.")
	Tip(self.hBox, self.wBox.tooltipText:gsub("Width", "Height", 1))

	y = y - 26
	self.xBox = NumBox(p, "X", 56, 1, function(v) TE:Set(Sel(), "dx", v ~= 0 and v or nil) end)
	self.xBox:SetPoint("TOPLEFT", 60, y)
	self.yBox = NumBox(p, "Y", 56, 1, function(v) TE:Set(Sel(), "dy", v ~= 0 and v or nil) end)
	self.yBox:SetPoint("LEFT", self.xBox, "RIGHT", 56, 0)
	Tip(self.xBox, "Moved across, from where the game puts it\n\nEnter: set it. Mouse wheel: 1 (Shift: 10).")
	Tip(self.yBox, "Moved up or down, from where the game puts it\n\nEnter: set it. Mouse wheel: 1 (Shift: 10).")
	local arrows = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
	arrows:SetSize(22, 22)
	arrows:SetPoint("LEFT", self.yBox, "RIGHT", 8, 0)
	arrows.text = arrows.text or arrows.Text
	if arrows.text then arrows.text:SetText("Nudger edits this texture") arrows.text:SetFontObject("GameFontHighlightSmall") end
	arrows:SetScript("OnClick", function(self)
		TE.arrows = self:GetChecked()
		TE:Refresh()
	end)
	Tip(arrows, "Nudger edits this texture\n\nWhile on, the nudger works on the selected texture instead of the frame: its arrows and"
		.. " x10 buttons move it, Scale / Width / Height size it, Opacity fades it, R resets it, the position reset puts it"
		.. " back where the game had it, and the eye hides it. Drag the texture itself (its gold outline) to move it."
		.. "\n\nThe nudger's slider labels turn green while it's editing a texture.")
	self.arrowsCheck = arrows

	y = y - 28
	local layer = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	layer:SetSize(100, 20)
	layer:SetPoint("TOPLEFT", 60, y)
	layer:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	layer:SetScript("OnClick", function(_, mouse)
		local node = Sel()
		if not node then return end
		local cur = node.obj:GetDrawLayer()
		local i = 1
		for n, l in ipairs(LAYERS) do if l == cur then i = n end end
		i = ((i - 1 + (mouse == "RightButton" and -1 or 1)) % #LAYERS) + 1
		local o = Capture(node.obj)
		TE:Set(node, "layer", LAYERS[i] ~= o.layer and LAYERS[i] or nil)
	end)
	local layerLabel = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	layerLabel:SetPoint("RIGHT", layer, "LEFT", -6, 0)
	layerLabel:SetText("Layer")
	Tip(layer, "Draw layer\n\nClick: the next one up. Right-click: down.\nBackground, Border, Artwork, Overlay - within this frame only (its child frames draw above all of them).")
	self.layerButton = layer
	self.subBox = NumBox(p, "Sub", 40, 1, function(v)
		local node = Sel()
		if not node then return end
		if v then v = math.max(-8, math.min(7, math.floor(v + 0.5))) end
		local o = Capture(node.obj)
		TE:Set(node, "sub", (v ~= nil and v ~= o.sub) and v or nil)
	end)
	self.subBox:SetPoint("LEFT", layer, "RIGHT", 40, 0)
	Tip(self.subBox, "Sub-level, -8 to 7\n\nWhich comes first inside a layer: higher draws on top. Mouse wheel steps it.")

	y = y - 28
	self.aBox = NumBox(p, "Opacity", 56, 5, function(v)
		if v then v = math.max(0, math.min(100, v)) end
		TE:Set(Sel(), "alpha", (v and v < 100) and v / 100 or nil)
	end)
	self.aBox:SetPoint("TOPLEFT", 60, y)
	Tip(self.aBox, "Opacity, 0 to 100\n\nMouse wheel: 5 (Shift: 50). 100 or empty: back to its own.")
	local hide = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
	hide:SetSize(22, 22)
	hide:SetPoint("LEFT", self.aBox, "RIGHT", 16, 0)
	hide.text = hide.text or hide.Text
	if hide.text then hide.text:SetText("Hidden") hide.text:SetFontObject("GameFontHighlightSmall") end
	hide:SetScript("OnClick", function(self) TE:Set(Sel(), "hidden", self:GetChecked() and true or nil) end)
	self.hideCheck = hide

	-- stretched to the moved frame's width / height
	y = y - 28
	local function SetStretch()
		local a, d = TE.acrossCheck:GetChecked(), TE.downCheck:GetChecked()
		TE:Set(Sel(), "stretch", (a and d) and "wh" or a and "w" or d and "h" or nil)
	end
	local function Check(label, tip, x)
		local c = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
		c:SetSize(22, 22)
		c:SetPoint("TOPLEFT", x, y + 2)
		c.text = c.text or c.Text
		if c.text then c.text:SetText(label) c.text:SetFontObject("GameFontHighlightSmall") end
		c:SetScript("OnClick", SetStretch)
		Tip(c, tip)
		return c
	end
	self.acrossCheck = Check("Stretch across", "Stretch across\n\nIts right edge held to its window's right edge (less the inset) -"
		.. " the whole window, not just the page it's on: it keeps its left side and grows or shrinks with the window's width,"
		.. " whatever anchors the game gave it.", 16)
	self.downCheck = Check("Stretch down", "Stretch down\n\nIts bottom edge held to its window's bottom edge (less the inset): it keeps"
		.. " its top and grows or shrinks with the window's height.", 130)
	self.insetBox = NumBox(p, "Inset", 40, 1, function(v) TE:Set(Sel(), "inset", v ~= 0 and v or nil) end)
	self.insetBox:SetPoint("TOPLEFT", 300, y)
	Tip(self.insetBox, "Inset\n\nHow far in from the frame's edge a stretched texture stops. Mouse wheel: 1 (Shift: 10).")

	y = y - 32
	local reset = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	reset:SetSize(120, 22)
	reset:SetPoint("TOPLEFT", 18, y)
	reset:SetText("Reset texture")
	reset:SetScript("OnClick", function() TE:ResetNode(Sel()) end)
	Tip(reset, "Reset texture\n\nEverything changed on the selected texture, back to how the game has it.")
	local resetAll = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	resetAll:SetSize(140, 22)
	resetAll:SetPoint("LEFT", reset, "RIGHT", 8, 0)
	resetAll:SetText("Reset all textures")
	resetAll:SetScript("OnClick", function() TE:ResetAll() end)
	Tip(resetAll, "Reset all textures\n\nEvery texture changed on this frame, back to how the game has it. (The frame's R does this too, with everything else.)")
	-- (the frame's, not the selected texture's: works with nothing picked)
	local bars = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
	bars:SetSize(22, 22)
	bars:SetPoint("LEFT", resetAll, "RIGHT", 10, 0)
	bars.text = bars.text or bars.Text
	if bars.text then bars.text:SetText("Hide unneeded scroll bars") bars.text:SetFontObject("GameFontHighlightSmall") end
	bars:SetScript("OnClick", function(self) TE:SetIdleBars(self:GetChecked()) end)
	Tip(bars, "Hide unneeded scroll bars\n\nFor this frame: each scroll bar in it shows only while there's more than fits, and comes back"
		.. " as soon as there is. While one's hidden, the background beside it (a quest page's parchment) is widened over where"
		.. " the bar was. Off: the bars as the game has them.")
	self.barsCheck = bars
	-- (the quest window only)
	local qtext = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
	qtext:SetSize(22, 22)
	qtext:SetPoint("TOPLEFT", bars, "BOTTOMLEFT", 0, 2)
	qtext.text = qtext.text or qtext.Text
	if qtext.text then qtext.text:SetText("Widen quest text") qtext.text:SetFontObject("GameFontHighlightSmall") end
	qtext:SetScript("OnClick", function(self) TE:SetQuestText(self:GetChecked()) end)
	Tip(qtext, "Widen quest text\n\nQuest window only. The game draws a quest's text at a set width whatever the window's size:"
		.. " with this on, it fills the page's text area - a wider window, and (with Hide unneeded scroll bars) the space"
		.. " where a hidden bar was. The quest log keeps the game's width.")
	self.questTextCheck = qtext
	self.editWidgets = { self.wBox, self.hBox, self.xBox, self.yBox, layer, self.subBox, self.aBox, hide, reset,
		self.acrossCheck, self.downCheck, self.insetBox }

	self.hover = Outline(0.3, 0.8, 1)
	self.selOutline = Outline(1, 0.82, 0)
	-- Dragged (while the nudger edits it): the texture follows the mouse, saved as its X / Y.
	local so = self.selOutline
	so:SetScript("OnMouseDown", function(o, mouse)
		if mouse ~= "LeftButton" then return end
		local node = TE:Active()
		if not node then return end
		local s = Setting(TE.frame:GetName(), node.path) or {}
		local x, y = GetCursorPosition()
		o.drag = { node = node, x = x, y = y, dx = s.dx or 0, dy = s.dy or 0, scale = EffScale(node.obj) }
	end)
	so:SetScript("OnMouseUp", function(o) o.drag = nil TE:Refresh() end)
	so:SetScript("OnUpdate", function(o)
		local d = o.drag
		if not d then return end
		if not IsMouseButtonDown("LeftButton") then o.drag = nil return end
		local x, y = GetCursorPosition()
		local nx = d.dx + math.floor((x - d.x) / d.scale + 0.5)
		local ny = d.dy + math.floor((y - d.y) / d.scale + 0.5)
		if nx ~= d.lastX or ny ~= d.lastY then
			d.lastX, d.lastY = nx, ny
			TE.quiet = true
			TE:Set(d.node, "dx", nx ~= 0 and nx or nil)
			TE:Set(d.node, "dy", ny ~= 0 and ny or nil)
			TE.quiet = nil
		end
	end)
	so:SetScript("OnEnter", function(o)
		if not TE:Active() then return end
		GameTooltip:SetOwner(o, "ANCHOR_CURSOR")
		GameTooltip:AddLine("Drag to move this texture", 1, 1, 1)
		GameTooltip:AddLine("(Nudger edits this texture is on)", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	so:SetScript("OnLeave", GameTooltip_Hide)
	p:SetScript("OnHide", function()
		TE.hover:Hide()
		TE.selOutline:Hide()
		TE.selOutline:EnableMouse(false)
		-- (the nudger's sliders back to the frame's)
		TE:SyncNudger()
	end)
	p:SetScript("OnShow", function() TE:Refresh(true) end)
end

function TE:SelectedNode()
	for _, node in ipairs(self.rows or {}) do
		if node.obj == self.selected then return node end
	end
end

function TE:DrawRows()
	local rows = self.rows or {}
	FauxScrollFrame_Update(self.list, #rows, ROWS, ROW_H)
	local offset = FauxScrollFrame_GetOffset(self.list)
	local opt = self.frame and Opt(self.frame:GetName())
	local changed = opt and opt.textures or {}
	for i = 1, ROWS do
		local r = self.rowFrames[i]
		local node = rows[i + offset]
		r.node = node
		if node then
			local indent = string.rep("    ", node.depth)
			local text
			if node.kind == "frame" then
				local count = #Textures(node.obj)
				text = indent .. ((node.open or expanded[node.obj]) and "|cffffd100[-]|r " or "|cffffd100[+]|r ") .. node.step
					.. (count > 0 and ("  |cff999999(" .. count .. ")|r") or "")
			else
				local layer, sub = node.obj:GetDrawLayer()
				local w, h = node.obj:GetSize()
				local mark = changed[node.path] and "|cff40ff40*|r " or ""
				local name = node.obj:IsShown() and node.step or ("|cff888888" .. node.step .. "|r")
				text = indent .. mark .. name .. "  |cff999999" .. (layer or "?"):sub(1, 3):lower() .. " " .. tostring(sub or 0)
					.. "  " .. string.format("%dx%d", Num(w) or 0, Num(h) or 0) .. "  " .. ShortFile(node.obj) .. "|r"
			end
			r.text:SetText(text)
			r.sel:SetShown(node.obj == self.selected)
			r:Show()
		else
			r:Hide()
		end
	end
end

-- rebuild: the tree again (a frame opened or closed, another frame in the nudger).
function TE:Refresh(rebuild)
	if not (self.panel and self.panel:IsShown()) then return end
	local mover = MovAny.currentMover
	local f = mover and mover.tagged
	if f ~= self.frame then
		self.frame = f
		self.selected = nil
		rebuild = true
		if f then expanded[f] = true end
	end
	if rebuild or not self.rows then self:Build() end
	local p = self.panel
	p.title:SetText(f and ("Textures: " .. (f:GetName() or "?")) or "Textures: no frame in the nudger")
	local fopt = f and Opt(f:GetName())
	self.barsCheck:SetChecked(fopt and fopt.hideIdleBars and true or false)
	self.barsCheck:SetEnabled(f ~= nil)
	self.questTextCheck:SetShown(f ~= nil and f == _G.QuestFrame)
	self.questTextCheck:SetChecked(fopt and fopt.questText and true or false)
	self:DrawRows()
	local node = self:SelectedNode()
	if not node then self.selected = nil end
	for _, w in ipairs(self.editWidgets) do if w.SetEnabled then w:SetEnabled(node ~= nil) end end
	ShowOutline(self.selOutline, node and node.obj)
	-- (the preview: the selected one, unless a row's under the mouse)
	if self.ShowPreview and not self.hover:IsShown() then self:ShowPreview() end
	-- (editing it from the nudger: its outline can be dragged to move it)
	self.selOutline:EnableMouse(self.arrows and node ~= nil or false)
	if not node then
		self:SyncNudger()
		p.selLabel:SetText("|cff999999Pick a texture above.|r")
		for _, b in ipairs({ self.wBox, self.hBox, self.xBox, self.yBox, self.subBox, self.aBox, self.insetBox }) do b:SetText("") end
		self.hideCheck:SetChecked(false)
		self.acrossCheck:SetChecked(false)
		self.downCheck:SetChecked(false)
		self.layerButton:SetText("-")
		return
	end
	local tex = node.obj
	local s = Setting(f:GetName(), node.path) or {}
	local anchors = tex:GetNumPoints()
	Capture(tex)
	local gw, gh = GameSize(tex)
	local game = (Num(gw) and Num(gh)) and string.format("  game %dx%d", gw + 0.5, gh + 0.5) or ""
	p.selLabel:SetText(node.path .. "  |cff999999" .. anchors .. (anchors == 1 and " anchor" or " anchors")
		.. (anchors > 1 and ": size set by them" or "") .. game .. "|r" .. (next(s) and "  |cff40ff40(changed)|r" or ""))
	local function Fill(box, v)
		if not box:HasFocus() then box:SetText(v ~= nil and tostring(v) or "") end
	end
	local w, h = tex:GetSize()
	Fill(self.wBox, Num(w) and math.floor(w * 10 + 0.5) / 10)
	Fill(self.hBox, Num(h) and math.floor(h * 10 + 0.5) / 10)
	Fill(self.xBox, s.dx or 0)
	Fill(self.yBox, s.dy or 0)
	local layer, sub = tex:GetDrawLayer()
	self.layerButton:SetText((layer or "?"):sub(1, 1) .. (layer or "?"):sub(2):lower())
	Fill(self.subBox, sub or 0)
	Fill(self.aBox, math.floor((s.alpha or Num(tex:GetAlpha()) or 1) * 100 + 0.5))
	self.hideCheck:SetChecked(s.hidden == true)
	self.acrossCheck:SetChecked(Across(s))
	self.downCheck:SetChecked(Down(s))
	Fill(self.insetBox, s.inset or 0)
	-- (stretched: Width / Height still set - its edge moves in from the frame's to make it that size)
	self.insetBox:SetEnabled(s.stretch ~= nil)
	if self.SyncNudger then self:SyncNudger() end
end

--------------------------------------------------------------------------------
-- What's under the mouse: while the panel's open and the mouse is over the window being edited, a
-- small list beside the cursor - each frame under it from the window down, with the textures under
-- the mouse at each, every level a step further in. The last one (drawn on top) is outlined.
--------------------------------------------------------------------------------
local LADDER_MAX_LINES, LADDER_DEPTH = 24, 7

-- Whether the mouse is over a frame or texture (by its edges: textures can't always say).
local function Under(r, cx, cy)
	if not (r and r.IsShown and r:IsShown()) then return false end
	local ok, l, rt, b, t = pcall(function() return r:GetLeft(), r:GetRight(), r:GetBottom(), r:GetTop() end)
	if not ok or not (Num(l) and Num(rt) and Num(b) and Num(t)) then return false end
	local s = EffScale(r)
	return cx >= l * s and cx <= rt * s and cy >= b * s and cy <= t * s
end

local function LadderName(owner, obj, isTex)
	local name = obj.GetName and obj:GetName()
	if name and _G[name] == obj then return name end
	return (owner and Step(owner, obj, isTex)) or (obj.GetDebugName and obj:GetDebugName()) or "?"
end

local ladder
local function Ladder()
	if ladder then return ladder end
	local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	f:SetFrameStrata("TOOLTIP")
	f:SetFrameLevel(200)
	f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	f:SetBackdropColor(0.04, 0.04, 0.05, 0.92)
	f:SetBackdropBorderColor(0.65, 0.52, 0.22, 0.9)
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.text:SetPoint("TOPLEFT", 6, -5)
	f.text:SetJustifyH("LEFT")
	f.text:SetSpacing(1)
	f:Hide()
	f.last = 0
	ladder = f
	return f
end

-- The lines for a frame and what's under the mouse inside it; returns the topmost texture found.
local function LadderLines(fr, owner, depth, lines, cx, cy, top)
	if #lines >= LADDER_MAX_LINES or depth > LADDER_DEPTH then return top end
	if not Under(fr, cx, cy) or (fr.IsForbidden and fr:IsForbidden()) then return top end
	local pad = string.rep("   ", depth)
	local step = depth > 0 and "|cff806020\\_|r " or ""
	lines[#lines + 1] = pad .. step .. "|cffffd100" .. LadderName(owner, fr, false) .. "|r"
	for _, tex in ipairs(Textures(fr)) do
		if #lines >= LADDER_MAX_LINES then break end
		if Under(tex, cx, cy) and (Num(tex:GetAlpha()) or 1) > 0 then
			local layer = tex:GetDrawLayer()
			lines[#lines + 1] = pad .. "   |cff806020\\_|r " .. LadderName(fr, tex, true)
				.. "  |cff999999" .. (layer or "?"):sub(1, 3):lower() .. "  " .. ShortFile(tex) .. "|r"
			-- (each texture listed, and its line: middle-click picks from these)
			lines.texs[#lines.texs + 1] = { tex = tex, line = #lines }
			top = tex
		end
	end
	if fr.GetChildren then
		for _, c in ipairs({ fr:GetChildren() }) do
			top = LadderLines(c, fr, depth + 1, lines, cx, cy, top)
		end
	end
	return top
end

-- Selects a texture in the panel: its frames opened in the tree, the search cleared if it hid it,
-- scrolled to, its settings loaded. False if it isn't part of the frame being edited.
function TE:SelectTexture(tex)
	if not (tex and self.frame) then return false end
	-- (every frame from the one being edited down to it: opened)
	local p = tex:GetParent()
	for _ = 1, 20 do
		if not p or p == self.frame then break end
		expanded[p] = true
		p = p:GetParent()
	end
	if self.filter then
		self.filter = nil
		if self.search then self.search:SetText("") end
	end
	local rows = self:Build()
	local index
	for i, node in ipairs(rows) do
		if node.obj == tex then index = i break end
	end
	if not index then return false end
	self.selected = tex
	-- (scrolled so its row is in view)
	local offset = math.max(0, math.min(index - math.floor(ROWS / 2), #rows - ROWS))
	if self.list.ScrollBar then self.list.ScrollBar:SetValue(offset * ROW_H) end
	self:Refresh()
	return true
end

function TE:UpdateLadder()
	local f = Ladder()
	local root = self.frame
	if not (self.panel and self.panel:IsShown() and root and root.GetChildren) then
		f:Hide()
		return
	end
	-- (the whole window the frame's in)
	for _ = 1, 20 do
		local up = root:GetParent()
		if not up or up == UIParent then break end
		root = up
	end
	local cx, cy = GetCursorPosition()
	-- (not over the window - or over the panel or the nudger, which sit on top: nothing)
	if not Under(root, cx, cy) or self.panel:IsMouseOver() or (MANudger and MANudger:IsMouseOver()) then
		if f:IsShown() then
			f:Hide()
			if not self.listHover then self.hover:Hide() end
		end
		return
	end
	local lines = { texs = {} }
	local top = LadderLines(root, nil, 0, lines, cx, cy, nil)
	if #lines == 0 then f:Hide() return end
	if #lines >= LADDER_MAX_LINES then lines[#lines + 1] = "|cff999999...|r" end
	-- (the one a middle-click selects: the top of the pile, unless a middle-click here already moved
	-- it down - marked with an arrow)
	local texs = lines.texs
	local pick
	for i, e in ipairs(texs) do
		if e.tex == self.ladderPick then pick = i end
	end
	if not pick then
		pick = #texs
		self.ladderPick = texs[pick] and texs[pick].tex or nil
	end
	self.ladderTexs = texs
	if texs[pick] then
		local ln = texs[pick].line
		lines[ln] = lines[ln] .. "  |cff40ff40<|r"
		top = texs[pick].tex
		lines[#lines + 1] = "|cff999999Middle-click: select the marked one" .. (#texs > 1 and " (again: the one under it)" or "") .. "|r"
	end
	f.text:SetText(table.concat(lines, "\n"))
	f:SetSize(math.min(520, f.text:GetStringWidth() + 14), f.text:GetStringHeight() + 12)
	local s = UIParent:GetEffectiveScale()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cx / s + 18, cy / s - 18)
	f:Show()
	-- (the one on top of the pile outlined, as hovering its row does)
	if top then ShowOutline(self.hover, top) else self.hover:Hide() end
end

-- Middle-click while the list shows: the marked texture selected in the panel; the mark then moves to
-- the one under it, so clicking again on the same spot works down the pile.
local function LadderClick(_, _, button)
	if button ~= "MiddleButton" or not (ladder and ladder:IsShown()) then return end
	local texs = TE.ladderTexs or {}
	local pick
	for i, e in ipairs(texs) do
		if e.tex == TE.ladderPick then pick = i end
	end
	if not pick then return end
	local tex = texs[pick].tex
	if not TE:SelectTexture(tex) then
		maPrint((tex:GetName() or ShortFile(tex)) .. " isn't part of " .. (TE.frame and TE.frame:GetName() or "the frame")
			.. " - put the window it's on in the nudger to edit it.")
	end
	local nextPick = texs[pick - 1] or texs[#texs]
	TE.ladderPick = nextPick and nextPick.tex or nil
	TE:UpdateLadder()
end
local ladderClicks = CreateFrame("Frame")
if pcall(ladderClicks.RegisterEvent, ladderClicks, "GLOBAL_MOUSE_DOWN") then
	ladderClicks:SetScript("OnEvent", LadderClick)
end

-- (updated a few times a second while the panel's open)
local ladderTicker = CreateFrame("Frame")
ladderTicker:SetScript("OnUpdate", function(self, elapsed)
	self.t = (self.t or 0) + elapsed
	if self.t < 0.08 then return end
	self.t = 0
	if TE.panel and TE.panel:IsShown() then
		TE:UpdateLadder()
	elseif ladder and ladder:IsShown() then
		ladder:Hide()
	end
end)

function TE:Toggle()
	self:Create()
	self.panel:SetShown(not self.panel:IsShown())
end

--------------------------------------------------------------------------------
-- "Nudger edits this texture": the nudger's controls work on the selected texture
--------------------------------------------------------------------------------
-- The texture the nudger is working on, or nil (the frame, as usual).
function TE:Active()
	return self.arrows and self.panel and self.panel:IsShown() and self.frame and self:SelectedNode() or nil
end

local function Pct(v) return math.floor(v + 0.5) end

-- The sliders show the texture's values (as a share of the game's own size), labels in green; or,
-- not editing one, the frame's again.
local GREEN, GOLD = { 0.4, 1, 0.4 }, { 1, 0.82, 0 }
function TE:SyncNudger()
	local node = self:Active()
	local sliders = { _G.MANudger_Scale, _G.MANudger_Width, _G.MANudger_Height, _G.MANudger_Opacity }
	local colour = node and GREEN or GOLD
	for _, sl in ipairs(sliders) do
		if sl and sl.Text then sl.Text:SetTextColor(colour[1], colour[2], colour[3]) end
	end
	if not node then
		if self.wasSyncing then
			self.wasSyncing = nil
			if MovAny.NudgerScaleRefresh then MovAny:NudgerScaleRefresh() end
			if MovAny.NudgerSizeRefresh then MovAny:NudgerSizeRefresh() end
			if MovAny.NudgerFrameRefresh then MovAny:NudgerFrameRefresh() end
		end
		return
	end
	self.wasSyncing = true
	local tex = node.obj
	local w, h = tex:GetSize()
	local gw, gh = GameSize(tex)
	w, h, gw, gh = Num(w), Num(h), Num(gw), Num(gh)
	local function Show(sl, value, text)
		if not sl then return end
		local lo, hi = sl:GetMinMaxValues()
		sl:SetValue(math.max(lo, math.min(hi, value)))
		if sl.value then sl.value:SetText(text) end
		sl:Show()
	end
	if w and gw and gw > 0 then
		Show(_G.MANudger_Scale, w / gw, string.format("%.2f", w / gw))
		Show(_G.MANudger_Width, w / gw * 100, Pct(w / gw * 100) .. "%")
	end
	if h and gh and gh > 0 then Show(_G.MANudger_Height, h / gh * 100, Pct(h / gh * 100) .. "%") end
	local a = Num(tex:GetAlpha()) or 1
	Show(_G.MANudger_Opacity, a * 100, Pct(a * 100) .. "%")
end

-- A nudger slider moved while it's editing a texture.
function TE:FromNudger(slider, value)
	local node = self:Active()
	if not node then return end
	local gw, gh = GameSize(node.obj)
	self.quiet = true
	if slider == _G.MANudger_Scale and gw and gh then
		local k = math.floor(value * 100 + 0.5) / 100
		self:Set(node, "w", k ~= 1 and math.floor(gw * k * 10 + 0.5) / 10 or nil)
		self:Set(node, "h", k ~= 1 and math.floor(gh * k * 10 + 0.5) / 10 or nil)
	elseif slider == _G.MANudger_Width and gw then
		self:Set(node, "w", Pct(value) ~= 100 and math.floor(gw * value / 100 * 10 + 0.5) / 10 or nil)
	elseif slider == _G.MANudger_Height and gh then
		self:Set(node, "h", Pct(value) ~= 100 and math.floor(gh * value / 100 * 10 + 0.5) / 10 or nil)
	elseif slider == _G.MANudger_Opacity then
		self:Set(node, "alpha", Pct(value) < 100 and Pct(value) / 100 or nil)
	end
	self.quiet = nil
end

-- (wrapped once the nudger's made: each control does the texture's thing while editing one)
local function TakeOver()
	if TE.tookOver or not _G.MANudger_Scale then return end
	TE.tookOver = true
	for _, sl in ipairs({ _G.MANudger_Scale, _G.MANudger_Width, _G.MANudger_Height, _G.MANudger_Opacity }) do
		local orig = sl:GetScript("OnValueChanged")
		sl:SetScript("OnValueChanged", function(self, value, userInput)
			if userInput and TE:Active() then
				TE:FromNudger(self, value)
				return
			end
			if orig then orig(self, value, userInput) end
		end)
	end
	local function Wrap(button, fn)
		if not button then return end
		local orig = button:GetScript("OnClick")
		button:SetScript("OnClick", function(self, ...)
			local node = TE:Active()
			if node then fn(node) return end
			if orig then orig(self, ...) end
		end)
	end
	-- R: the texture reset; the position reset: back where the game had it; the eye: hidden or not
	Wrap(_G.MANudger_ResetAll, function(node) TE:ResetNode(node) end)
	Wrap(_G.MANudger_ResetPosition, function(node)
		TE:Set(node, "dx", nil)
		TE:Set(node, "dy", nil)
	end)
	Wrap(_G.MANudger_Hide, function(node)
		local s = Setting(TE.frame:GetName(), node.path) or {}
		TE:Set(node, "hidden", not s.hidden or nil)
	end)
	-- (centring is the frame's: not done to a texture by mistake)
	for _, b in ipairs({ _G.MANudger_CenterMe, _G.MANudger_CenterH, _G.MANudger_CenterV }) do
		Wrap(b, function() maPrint("Centring is for the frame: untick \"Nudger edits this texture\" first.") end)
	end
	-- (the frame's values drawn by the nudger: the texture's put back over them while editing one)
	for _, m in ipairs({ "NudgerScaleRefresh", "NudgerSizeRefresh", "NudgerFrameRefresh" }) do
		if MovAny[m] then hooksecurefunc(MovAny, m, function() if TE:Active() then TE:SyncNudger() end end) end
	end
end
hooksecurefunc(MovAny, "CreateNudgerInfo", function() C_Timer.After(0, TakeOver) end)

-- The arrows (and x10 buttons) move the selected texture while editing one.
local origNudge = MovAny.Nudge
function MovAny:Nudge(dir, button, amount)
	local node = TE:Active()
	if not node then return origNudge(self, dir, button, amount) end
	local step = amount
	if not step then
		if button == "RightButton" then step = IsShiftKeyDown() and 250 or 50
		elseif IsShiftKeyDown() then step = 10
		elseif IsAltKeyDown() then step = 0.1
		else step = 1 end
	end
	local s = Setting(TE.frame:GetName(), node.path) or {}
	local dx, dy = s.dx or 0, s.dy or 0
	if dir == 1 then dy = dy + step elseif dir == 2 then dy = dy - step
	elseif dir == 3 then dx = dx - step elseif dir == 4 then dx = dx + step end
	TE:Set(node, "dx", dx ~= 0 and dx or nil)
	TE:Set(node, "dy", dy ~= 0 and dy or nil)
end

--------------------------------------------------------------------------------
-- The T button, beside i
--------------------------------------------------------------------------------
local function CreateButton()
	if MANudger_Textures or not MANudger_Info then return end
	local b = CreateFrame("Button", "MANudger_Textures", MANudger, "UIPanelButtonTemplate")
	b:SetSize(24, 24)
	b:SetPoint("LEFT", MANudger_Info, "RIGHT", 4, 0)
	b:SetText("T")
	Tip(b, "Textures\n\nThis frame's textures, and its child frames', as a tree: pick one to resize it, move it, change its layer or opacity, hide it - or reset it.")
	b:SetScript("OnClick", function() TE:Toggle() end)
end

-- The nudger made wide enough for the T (its button row ran past the right edge, under the Fade
-- panel there), and the texture panel beside the Fade panel when that's showing, else the nudger.
local function FitNudger()
	-- (the row's last button: the undo button beside T, when it's there)
	local b = (_G.MANudger_Undo and _G.MANudger_Undo:IsShown()) and _G.MANudger_Undo or MANudger_Textures
	if not (b and b:IsShown() and MANudger:IsShown()) then return end
	local right, edge = b:GetRight(), MANudger:GetRight()
	if right and edge and not Secret(right) and not Secret(edge) and right + 10 > edge then
		-- (at most 400 wide: never grown on and on, whatever its row is held by)
		MANudger:SetWidth(math.min(400, MANudger:GetWidth() + (right + 10 - edge) * 2))
	end
end

local function PlacePanel()
	local p = TE.panel
	if not p or TE.moved then return end
	local fade = _G.MANudger_Fade
	p:ClearAllPoints()
	if fade and fade:IsShown() then
		p:SetPoint("TOPLEFT", fade, "TOPRIGHT", 4, 0)
	else
		p:SetPoint("TOPLEFT", MANudger, "TOPRIGHT", 6, 0)
	end
end

TE.Place = PlacePanel

local fitQueued = false
local function FitSoon()
	if fitQueued then return end
	fitQueued = true
	C_Timer.After(0, function()
		fitQueued = false
		FitNudger()
		PlacePanel()
	end)
end

hooksecurefunc(MovAny, "CreateNudgerInfo", CreateButton)
hooksecurefunc(MovAny, "NudgerFrameRefresh", function()
	if MANudger_Textures and MANudger_Info then MANudger_Textures:SetShown(MANudger_Info:IsShown()) end
	FitSoon()
	TE:Refresh()
end)
-- (the nudger is made by the XML, after this file: hooked once its buttons are)
local nudgerHooked
hooksecurefunc(MovAny, "CreateNudgerInfo", function()
	if nudgerHooked or not _G.MANudger then return end
	nudgerHooked = true
	MANudger:HookScript("OnShow", FitSoon)
end)
hooksecurefunc(TE, "Toggle", PlacePanel)
if MovAny.NudgerFadeRefresh then hooksecurefunc(MovAny, "NudgerFadeRefresh", FitSoon) end
-- (the Fade panel shown or hidden: the texture panel moves beside it, or back)
local fadeHooked
local function HookFade()
	local fade = _G.MANudger_Fade
	if fadeHooked or not fade then return end
	fadeHooked = true
	fade:HookScript("OnShow", PlacePanel)
	fade:HookScript("OnHide", PlacePanel)
end
if MovAny.CreateNudgerFade then hooksecurefunc(MovAny, "CreateNudgerFade", HookFade) end
HookFade()
hooksecurefunc(TE, "Create", HookFade)

--------------------------------------------------------------------------------
-- The game's sizes, taken as early as can be: now (the quest window, made before any addon), and
-- once the saved settings are in, every frame that has texture settings - before they're applied.
--------------------------------------------------------------------------------
local function SnapshotAll()
	SnapshotFrame(_G.QuestFrame)
	local profiles = type(_G.MADB) == "table" and _G.MADB.profiles
	for _, p in pairs(type(profiles) == "table" and profiles or {}) do
		for fn, opt in pairs(type(p) == "table" and type(p.frames) == "table" and p.frames or {}) do
			if type(fn) == "string" and type(opt) == "table" and opt.textures then SnapshotFrame(_G[fn]) end
		end
	end
end
SnapshotAll()
local snap = CreateFrame("Frame")
snap:RegisterEvent("ADDON_LOADED")
snap:SetScript("OnEvent", function(self, _, name)
	if name == "MoveAnything_Arnore" then
		SnapshotAll()
		self:UnregisterEvent("ADDON_LOADED")
	end
end)

--------------------------------------------------------------------------------
-- /matrace <texture's global name> [seconds]: every size, anchor or art change made to it for a
-- while (20 seconds), with what made it - to find who sizes a texture.
--------------------------------------------------------------------------------
local traced = setmetatable({}, { __mode = "k" })
local traceUntil = setmetatable({}, { __mode = "k" })
local function Caller()
	local stack = debugstack and debugstack(4, 6, 0) or ""
	-- (the first line that isn't this file or a hook)
	for line in stack:gmatch("[^\n]+") do
		if not line:find("TextureEditor") and not line:find("%[C%]") then
			return (line:gsub("^%s*", ""):gsub("Interface/AddOns/", ""):gsub("Interface\\AddOns\\", ""))
		end
	end
	return "?"
end
SLASH_MATRACE1 = "/matrace"
SlashCmdList.MATRACE = function(msg)
	local name, secs = (msg or ""):match("^%s*@?(%S+)%s*(%d*)")
	local tex = name and _G[name]
	if not (type(tex) == "table" and tex.IsObjectType and tex:IsObjectType("Texture")) then
		maPrint("/matrace <texture's global name> [seconds] - e.g. /matrace QuestFrameRewardPanelBg")
		return
	end
	traceUntil[tex] = GetTime() + (tonumber(secs) or 20)
	local w, h = tex:GetSize()
	maPrint("tracing " .. name .. " for " .. (tonumber(secs) or 20) .. "s - now " .. string.format("%.1fx%.1f", Num(w) or 0, Num(h) or 0)
		.. ", " .. tex:GetNumPoints() .. " anchor(s), " .. tostring(tex.GetAtlas and tex:GetAtlas() or tex:GetTexture()))
	if traced[tex] then return end
	traced[tex] = true
	for _, m in ipairs({ "SetSize", "SetWidth", "SetHeight", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetAtlas", "SetTexture", "SetScale" }) do
		if type(tex[m]) == "function" then
			hooksecurefunc(tex, m, function(self, ...)
				if not (traceUntil[self] and GetTime() < traceUntil[self]) then return end
				local okT, errT = pcall(function(...)
				local args = {}
				for i = 1, select("#", ...) do
					local v = select(i, ...)
					args[i] = type(v) == "number" and string.format("%.1f", v)
						or (type(v) == "table" and v.GetName and (v:GetName() or "frame")) or tostring(v)
				end
				local w2, h2 = self:GetSize()
				maPrint("|cffffd100" .. m .. "|r(" .. table.concat(args, ", ") .. ") -> "
					.. string.format("%.1fx%.1f", Num(w2) or 0, Num(h2) or 0) .. (busy and " |cff999999[texture editor]|r" or "")
					.. "  from " .. Caller())
				end, ...)
				if not okT then maPrint("trace " .. m .. ": " .. tostring(errT)) end
			end)
		end
	end
end
