-- Text size: scales the text of a window without scaling the window - its title (the "header")
-- and the rest of its text separately. Set from the nudger's Text / Header sliders.
-- Saved as opt.textScale / opt.headerScale (1 = normal).
--
-- Text that appears later (list rows made as the window fills, tooltips...) is caught when the
-- window next shows, and again a moment after.

local _G = _G

local MovAny = _G.MovAny

-- (looked for in the window and in a TitleContainer)
local TITLE_KEYS = {"TitleText", "Title", "title", "TitleString", "HeaderText", "Header"}

-- The window's title FontStrings.
local function Titles(f)
	local titles = {}
	local function add(fs)
		if type(fs) == "table" and fs.GetObjectType and fs:GetObjectType() == "FontString" then
			titles[fs] = true
		end
	end
	if f.GetTitleText then
		local ok, fs = pcall(f.GetTitleText, f)
		if ok then
			add(fs)
		end
	end
	for _, holder in ipairs({ f, f.TitleContainer }) do
		if type(holder) == "table" then
			for _, key in ipairs(TITLE_KEYS) do
				add(rawget(holder, key))
			end
		end
	end
	return titles
end

-- Each FontString in the window (and its child frames), with whether it's a title.
local function EachFontString(f, titles, fn, depth)
	depth = depth or 0
	if depth > 12 or (f.IsForbidden and f:IsForbidden()) then
		return
	end
	for _, region in ipairs({ f:GetRegions() }) do
		if region:GetObjectType() == "FontString" and not (region.IsForbidden and region:IsForbidden()) then
			fn(region, titles[region] == true)
		end
	end
	for _, child in ipairs({ f:GetChildren() }) do
		EachFontString(child, titles, fn, depth + 1)
	end
end

local function Set(f, textScale, headerScale)
	EachFontString(f, Titles(f), function(fs, isTitle)
		fs:SetTextScale((isTitle and headerScale or textScale) or 1)
	end)
end

local m = {
	vars = {"textScale", "headerScale"},
	IsValidObject = function(self, o)
		return o.GetRegions
	end,
	Apply = function(self, e, f, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or not (opt.textScale or opt.headerScale) or not f.GetRegions then
			return
		end
		Set(f, opt.textScale, opt.headerScale)
		-- (again whenever the window shows: its list rows may be made or refilled then)
		if not f.MATextHook and f.HookScript then
			f.MATextHook = true
			f:HookScript("OnShow", function(self)
				local o = self.MAE and self.MAE.userData
				if o and (o.textScale or o.headerScale) then
					Set(self, o.textScale, o.headerScale)
					C_Timer.After(0.1, function()
						if self:IsShown() then
							Set(self, o.textScale, o.headerScale)
						end
					end)
				end
			end)
		end
	end,
	Reset = function(self, e, f, readOnly, opt)
		opt = opt or e.userData or MovAny:GetUserData(e.name)
		if not opt or not (opt.textScale or opt.headerScale) or not f.GetRegions then
			return
		end
		Set(f, 1, 1)
		if not readOnly then
			opt.textScale = nil
			opt.headerScale = nil
		end
	end,
}

MovAny:AddModule("Text", m)
