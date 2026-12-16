-- Named holders for parts of the game's frames that have no name of their own (MoveAnything finds
-- everything by name). The part itself (with its round mask, for portraits) is moved into a small
-- frame of that name, laid exactly where the part was; MoveAnything then moves, scales, fades or
-- hides that frame like any other, and the part goes with it.
--
--   PlayerPortraitStandIn       - the player frame's portrait
--   PlayerPortraitCornerStandIn - the gold decoration at the portrait's bottom right
--   PlayerCombatIconStandIn     - the crossed swords shown in combat
--   PlayerRestIconStandIn       - the "zzz" shown while resting
--   PlayerLevelBackgroundStandIn - the small circle behind the level number
--   TargetPortraitStandIn       - the target frame's portrait
--
-- And the rings round the portraits, which are part of the frame's one piece of artwork (the ring,
-- the name area and the bars' edges together): hiding these crops that artwork to start just after
-- the ring, so the rest of the frame keeps its art - with its edge closed off by the art's other end,
-- mirrored - and puts away the glows round the frame (combat, status), which would still draw the
-- ring's shape. They can only be hidden, not moved.
--
--   PlayerPortraitRingStandIn   - the ring round the player's portrait
--   TargetPortraitRingStandIn   - the ring round the target's portrait

local _G = _G

-- place (optional): { x, y, w, h } from its parent's top left, for a part whose own anchors fill its parent.
local function Holder(name, unitFrame, region, mask, level, place)
	if not (unitFrame and region) or _G[name] then return end
	local h
	if place then
		h = CreateFrame("Frame", name, unitFrame)
		h:SetSize(place[3], place[4])
		h:SetPoint("TOPLEFT", region:GetParent(), "TOPLEFT", place[1], place[2])
	else
		local point, rel, relPoint, x, y = region:GetPoint(1)
		if not point then return end
		h = CreateFrame("Frame", name, unitFrame)
		h:SetSize(region:GetWidth() > 0 and region:GetWidth() or 20, region:GetHeight() > 0 and region:GetHeight() or 20)
		h:SetPoint(point, rel or region:GetParent(), relPoint or point, x or 0, y or 0)
	end
	h:SetFrameLevel(level or unitFrame:GetFrameLevel())
	region:SetParent(h)
	region:ClearAllPoints()
	region:SetAllPoints(h)
	if mask then
		-- (the mask goes with it; one placed by its own numbers is laid over the holder)
		local mPoint, mRel = mask:GetPoint(1)
		mask:SetParent(h)
		if mPoint and mRel ~= region then
			mask:ClearAllPoints()
			mask:SetAllPoints(h)
		end
	end
	return h
end

-- A ring: hiding the stand-in crops the frame art (art) so it starts after the ring. side: which
-- side the ring is on; ringEdge: the ring's inner edge, in the art's container, from that side.
-- (where the glows go while their ring is hidden: a frame that's never shown)
local parked = CreateFrame("Frame")
parked:Hide()

-- glows: the textures that outline the whole frame, ring included (combat flash, status glow) -
-- put away while the ring is hidden, as they'd still draw the ring's shape.
local function Ring(name, unitFrame, container, art, side, ringEdge, glows)
	if not (unitFrame and container and art) or _G[name] then return end
	-- (the border on the cropped side: the art's other end, mirrored, laid over the new edge)
	local cap = art:GetParent():CreateTexture(nil, "BACKGROUND", nil, 3)
	cap:Hide()
	local CAP_W = 14
	local r = CreateFrame("Frame", name, unitFrame)
	r:SetSize(72, 72)
	if side == "LEFT" then
		r:SetPoint("TOPLEFT", container, "TOPLEFT", ringEdge - 72, -13)
	else
		r:SetPoint("TOPRIGHT", container, "TOPRIGHT", -(ringEdge - 72), -13)
	end
	local cropped, busy = false, false
	local function Crop()
		local atlas = art:GetAtlas()
		local info = atlas and C_Texture.GetAtlasInfo(atlas)
		if not info then return end
		local w = info.width
		local artEdge = (container:GetWidth() - w) / 2        -- (the art is centred in its container)
		local cut = math.max(0, math.min(w - 10, ringEdge - artEdge))
		local function U(px) return info.leftTexCoord + (info.rightTexCoord - info.leftTexCoord) * px / w end
		busy = true
		art:ClearAllPoints()
		if side == "LEFT" then
			art:SetTexCoord(U(cut), info.rightTexCoord, info.topTexCoord, info.bottomTexCoord)
			art:SetSize(w - cut, info.height)
			art:SetPoint("RIGHT", container, "CENTER", w / 2, 0)
		else
			art:SetTexCoord(info.leftTexCoord, U(w - cut), info.topTexCoord, info.bottomTexCoord)
			art:SetSize(w - cut, info.height)
			art:SetPoint("LEFT", container, "CENTER", -w / 2, 0)
		end
		-- the closing edge
		cap:SetTexture(info.file or info.filename)
		cap:SetSize(CAP_W, info.height)
		cap:ClearAllPoints()
		if side == "LEFT" then
			cap:SetTexCoord(U(w), U(w - CAP_W), info.topTexCoord, info.bottomTexCoord)
			cap:SetPoint("LEFT", art, "LEFT", 0, 0)
		else
			cap:SetTexCoord(U(CAP_W), U(0), info.topTexCoord, info.bottomTexCoord)
			cap:SetPoint("RIGHT", art, "RIGHT", 0, 0)
		end
		cap:SetShown(art:IsShown())
		-- the glows: away
		for _, g in ipairs(glows or {}) do
			if g and g:GetParent() ~= parked then
				g.maHomeParent = g:GetParent()
				g:SetParent(parked)
			end
		end
		busy = false
		cropped = true
	end
	local function Uncrop()
		if not cropped then return end
		cropped = false
		local atlas = art:GetAtlas()
		busy = true
		if atlas then art:SetAtlas(atlas, true) end
		art:ClearAllPoints()
		art:SetPoint("CENTER")
		cap:Hide()
		for _, g in ipairs(glows or {}) do
			if g and g:GetParent() == parked and g.maHomeParent then
				g:SetParent(g.maHomeParent)
			end
		end
		busy = false
	end
	r:SetScript("OnHide", function()
		-- (only MoveAnything's hide crops: the unit frame, or the whole UI, hiding takes this with it
		-- but leaves its own shown flag on)
		if not r:IsShown() then Crop() end
	end)
	r:SetScript("OnShow", Uncrop)
	hooksecurefunc(art, "Show", function() if cropped then cap:Show() end end)
	hooksecurefunc(art, "Hide", function() cap:Hide() end)
	-- (the game swapping the art: cropped again while the ring's hidden)
	hooksecurefunc(art, "SetAtlas", function()
		if not busy and cropped then Crop() end
	end)
	-- (the unit frame shown again with the ring still hidden: still cropped)
	unitFrame:HookScript("OnShow", function()
		if not r:IsShown() then Crop() end
	end)
end

local player = PlayerFrame and PlayerFrame.PlayerFrameContainer
if player then
	Holder("PlayerPortraitStandIn", PlayerFrame, player.PlayerPortrait, player.PlayerPortraitMask)
	-- (the portrait's ring: its inner edge, from the container's left - portrait at 24, 60 across)
	local main = PlayerFrame.PlayerFrameContent and PlayerFrame.PlayerFrameContent.PlayerFrameContentMain
	Ring("PlayerPortraitRingStandIn", PlayerFrame, player, player.FrameTexture, "LEFT", 24 + 60 + 5,
		{ player.FrameFlash, main and main.StatusTexture })
	if main and main.LevelBackgroundCircle then
		Holder("PlayerLevelBackgroundStandIn", PlayerFrame, main.LevelBackgroundCircle, nil, main:GetFrameLevel())
	end
end
local contextual = PlayerFrame and PlayerFrame.PlayerFrameContent and PlayerFrame.PlayerFrameContent.PlayerFrameContentContextual
if contextual then
	local level = contextual:GetFrameLevel()
	Holder("PlayerPortraitCornerStandIn", PlayerFrame, contextual.PlayerPortraitCornerIcon, nil, level)
	Holder("PlayerCombatIconStandIn", PlayerFrame, contextual.AttackIcon, nil, level)
	Holder("PlayerRestIconStandIn", PlayerFrame, contextual.PlayerRestLoop, nil, level, { 64, -6, 20, 20 })
end
local target = TargetFrame and TargetFrame.TargetFrameContainer
if target then
	Holder("TargetPortraitStandIn", TargetFrame, target.Portrait, target.PortraitMask)
	-- (its ring: inner edge from the container's right - portrait 26 in, 58 across)
	Ring("TargetPortraitRingStandIn", TargetFrame, target, target.FrameTexture, "RIGHT", 26 + 58 + 5, { target.Flash })
	-- The red threat glow is only checked every half second while the frame is shown, so it carried
	-- over from the last target (or the last time the frame was up). Cleared as the target changes or
	-- goes; the game shows it again within half a second if this target has you on its threat list.
	local flash = target.Flash
	if flash then
		local function ClearFlash() flash:Hide() end
		TargetFrame:HookScript("OnHide", ClearFlash)
		local ev = CreateFrame("Frame")
		ev:RegisterEvent("PLAYER_TARGET_CHANGED")
		ev:RegisterEvent("PLAYER_REGEN_ENABLED")
		ev:SetScript("OnEvent", ClearFlash)
	end
end
