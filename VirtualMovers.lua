-- Virtual movers: placeholders for things that aren't a single frame of their own.
--
-- This fork keeps only the three tooltip anchors. The old file had about a hundred more (action
-- buttons, buffs, bags, micro buttons, pet battles, loot alerts...), all written for the pre-10.0
-- interface. On Forever those are single frames now (MainActionBar, BuffFrame, BagsBar, MicroMenu...)
-- and are in the frame list as ordinary entries.

local _G = _G

local MovAny = _G.MovAny

-- A tooltip anchor: the game's tooltip is put where this is (MovAny:HookTooltip).
local function TooltipAnchor()
	return {
		frameStrata = "TOOLTIP",
		w = 150,
		h = 80,
		point = {"TOP", "UIParent", "TOP", 0, 0},
		OnLoad = function(self)
			self:SetFrameLevel(_G.GameTooltip:GetFrameLevel() + 1)
		end,
		OnMAPreReset = function(self)
			local f = _G.GameTooltip
			if self.MAE then
				self.MAE:Reset(f, true)
			end
			f.MAHidden = nil
		end
	}
end

MovAny.lVirtualMovers = {
	TooltipMover = TooltipAnchor(),
	BagItemTooltipMover = TooltipAnchor(),
	GuildBankItemTooltipMover = TooltipAnchor(),
}
