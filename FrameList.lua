-- The default frame list: the categories and frames shown in the main window.
--
-- Rebuilt for WoW Forever. Every name here is a frame the Forever client really has (checked against
-- its interface source); anything else can still be added by name with /move <FrameName>.
-- Frames of load-on-demand windows (auction house, talents...) are picked up when they're first made.

local _G = _G
local ipairs = ipairs

local MovAny = _G.MovAny

-- { category, { frame name, display name [, extra element fields] }... } in list order.
local list = {
	{"Achievements & Quests", {
		{"AchievementFrame", "Achievements"},
		{"ObjectiveTrackerFrame", "Objectives Tracker"},
		{"QuestFrame", "Quest Offer / Return"},
		{"QuestLogPopupDetailFrame", "Quest Details"},
		{"TalkingHeadFrame", "Talking Head"},
		{"QuestTimerFrame", "Quest Timers"},
	}},
	{"Blizzard Action Bars", {
		{"MainActionBar", "Action Bar 1"},
		{"MultiBarBottomLeft", "Action Bar 2"},
		{"MultiBarBottomRight", "Action Bar 3"},
		{"MultiBarRight", "Action Bar 4"},
		{"MultiBarLeft", "Action Bar 5"},
		{"MultiBar5", "Action Bar 6"},
		{"MultiBar6", "Action Bar 7"},
		{"MultiBar7", "Action Bar 8"},
		{"StanceBar", "Stance / Shapeshift Bar"},
		{"PetActionBar", "Pet Action Bar"},
		{"PossessActionBar", "Possess Bar"},
		{"MultiCastActionBarFrame", "Totem Bar"},
		{"ExtraAbilityContainer", "Extra Action Button"},
		{"MainMenuBarVehicleLeaveButton", "Leave Vehicle Button"},
	}},
	{"Blizzard Bags", {
		{"ContainerFrameCombinedBags", "Combined Bags"},
		{"ContainerFrame1", "Bag 1 (Backpack)"},
		{"ContainerFrame2", "Bag 2"},
		{"ContainerFrame3", "Bag 3"},
		{"ContainerFrame4", "Bag 4"},
		{"ContainerFrame5", "Bag 5"},
		{"ContainerFrame6", "Bag 6"},
	}},
	{"Blizzard Bank", {
		{"BankFrame", "Bank"},
		{"GuildBankFrame", "Guild Bank"},
	}},
	{"Blizzard Bottom Bar", {
		{"MicroMenuContainer", "Micro Menu"},
		{"BagsBar", "Bag Buttons"},
		{"MainStatusTrackingBarContainer", "Experience Bar"},
		{"SecondaryStatusTrackingBarContainer", "Reputation Bar"},
	}},
	{"Battlegrounds & PvP", {
		{"PVPReadyDialog", "PVP Ready Dialog"},
		{"PVPReadyPopup", "PVP Ready Popup"},
		{"PVPMatchScoreboard", "PVP Scoreboard"},
		{"PVPMatchResults", "PVP Match Results"},
		{"ArenaEnemyFramesContainer", "Arena Enemy Frames"},
		{"UIWidgetTopCenterContainerFrame", "Top Center Status Display"},
		{"UIWidgetBelowMinimapContainerFrame", "Capture Bar (below Minimap)"},
	}},
	{"Dungeons & Raids", {
		{"LFGParentFrame", "Looking For Group"},
		{"QueueStatusButton", "Queue Status Button"},
		{"QueueStatusFrame", "Queue Status Tooltip"},
		{"CompactRaidFrameManager", "Raid Manager"},
		{"ReadyCheckListenerFrame", "Ready Check"},
		{"CompactRaidFrameContainer", "Raid Frames"},
		{"BossTargetFrameContainer", "Boss Frames"},
		{"Boss1TargetFrame", "Boss 1"},
		{"Boss2TargetFrame", "Boss 2"},
		{"Boss3TargetFrame", "Boss 3"},
		{"Boss4TargetFrame", "Boss 4"},
		{"Boss5TargetFrame", "Boss 5"},
		{"BossBanner", "Boss Banner"},
		{"EncounterBar", "Encounter Bar"},
		{"PlayerPowerBarAlt", "Alternate Power Bar"},
		{"UIWidgetPowerBarContainerFrame", "Power Bar Widgets"},
		{"RaidWarningFrame", "Raid Warnings"},
		{"ReadyCheckFrame", "Ready Check"},
		{"RolePollPopup", "Role Poll"},
	}},
	{"Game Menu", {
		{"GameMenuFrame", "Game Menu"},
		{"SettingsPanel", "Options"},
		{"AddonList", "AddOn List"},
		{"MacroFrame", "Macros"},
		{"HelpFrame", "Customer Support"},
	}},
	{"Guild & Social", {
		{"FriendsFrame", "Friends / Who / Raid"},
		{"CommunitiesFrame", "Guild & Communities"},
		{"GuildControlUI", "Guild Control"},
		{"GuildInviteFrame", "Guild Invite"},
		{"GuildRegistrarFrame", "Guild Registrar"},
		{"BNToastFrame", "Battle.net Popup Message"},
		{"QuickJoinToastButton", "Social Button"},
	}},
	{"Info Panels", {
		{"CharacterFrame", "Character / Reputation / Currency"},
		{"PlayerSpellsFrame", "Spellbook & Talents"},
		{"ProfessionsFrame", "Professions"},
		{"CollectionsJournal", "Collections"},
		{"DressUpFrame", "Dressing Room"},
		{"SideDressUpFrame", "Dressing Room (side)"},
		{"InspectFrame", "Inspect"},
		{"MailFrame", "Mailbox"},
		{"OpenMailFrame", "Mail (open letter)"},
		{"MerchantFrame", "Merchant"},
		{"GossipFrame", "Gossip"},
		{"ClassTrainerFrame", "Trainer"},
		{"TaxiFrame", "Flight Paths"},
		{"FlightMapFrame", "Flight Map"},
		{"TradeFrame", "Trade"},
		{"AuctionHouseFrame", "Auction House"},
		{"TabardFrame", "Tabard Design"},
		{"PetStableFrame", "Pet Stable"},
		{"BarberShopFrame", "Barber Shop"},
		{"ItemSocketingFrame", "Gem Socketing"},
		{"ItemUpgradeFrame", "Item Upgrade"},
		{"ItemTextFrame", "Reading Materials"},
		{"CalendarFrame", "Calendar"},
		{"TimeManagerFrame", "Stopwatch / Alarm Clock"},
	}},
	{"Loot", {
		{"LootFrame", "Loot"},
		{"GroupLootContainer", "Loot Rolls"},
		{"GroupLootFrame1", "Loot Roll 1"},
		{"GroupLootFrame2", "Loot Roll 2"},
		{"GroupLootFrame3", "Loot Roll 3"},
		{"GroupLootFrame4", "Loot Roll 4"},
		{"AlertFrame", "Alerts & Toasts (new recipes, loot...)"},
	}},
	{"Map", {
		{"WorldMapFrame", "World Map"},
		{"BattlefieldMapFrame", "Zone Map"},
	}},
	{"Minimap", {
		{"MinimapCluster", "Minimap"},
		{"MinimapBackdrop", "Minimap Border"},
		{"GameTimeFrame", "Calendar Button"},
		{"TimeManagerClockButton", "Clock"},
		{"AddonCompartmentFrame", "AddOn Compartment Button"},
	}},
	{"Miscellaneous", {
		{"ChatFrame1EditBox", "Chat Edit Box"},
		{"ChatConfigFrame", "Chat Settings"},
		{"ColorPickerFrame", "Color Picker"},
		{"DurabilityFrame", "Durability Figure"},
		{"UIErrorsFrame", "Errors & Warning Display"},
		{"ActionStatus", "Action Status Text"},
		{"TimerTracker", "Countdown Timers"},
		{"EventToastManagerFrame", "Event Toasts (level up...)"},
		{"FramerateFrame", "Framerate"},
		{"GhostFrame", "Return to Graveyard Button"},
		{"ItemRefTooltip", "Chat Popup Tooltip"},
		{"LossOfControlFrame", "Loss Of Control"},
		{"MirrorTimerContainer", "Breath / Fatigue Bars"},
		{"SpellActivationOverlayFrame", "Class Ability Proc"},
		{"StaticPopup1", "Static Popup 1"},
		{"StaticPopup2", "Static Popup 2"},
		{"StaticPopup3", "Static Popup 3"},
		{"StaticPopup4", "Static Popup 4"},
		{"StreamingIcon", "Streaming Download Icon"},
		{"TicketStatusFrame", "Ticket Status"},
		{"TooltipMover", "Tooltip"},
		{"BagItemTooltipMover", "Tooltip - Bag Item"},
		{"GuildBankItemTooltipMover", "Tooltip - Guild Bank Item"},
		{"VehicleSeatIndicator", "Vehicle Seat Indicator"},
		{"OverrideActionBar", "Vehicle Bar"},
		{"ZoneTextFrame", "Zoning Zone Text"},
		{"SubZoneTextFrame", "Zoning Subzone Text"},
		{"EssentialCooldownViewer", "Cooldown Manager: Essential"},
		{"UtilityCooldownViewer", "Cooldown Manager: Utility"},
		{"BuffIconCooldownViewer", "Cooldown Manager: Buff Icons"},
		{"BuffBarCooldownViewer", "Cooldown Manager: Buff Bars"},
	}},
	{"MoveAnything", {
		{"MAOptions", "MoveAnything Window", {hideList = {{"MAOptions", "ARTWORK", "BORDER"}}}},
		{"MANudger", "MoveAnything Nudger"},
	}},
	{"Unit: Focus", {
		{"FocusFrame", "Focus"},
		{"FocusFrameSpellBar", "Focus Casting Bar", {noAlpha = 1}},
		{"FocusFrameToT", "Focus Target"},
	}},
	{"Unit: Party", {
		{"PartyFrame", "Party Frames"},
		{"CompactPartyFrame", "Party Frames (raid style)"},
	}},
	{"Unit: Pet", {
		{"PetFrame", "Pet"},
		{"PetFrameHappiness", "Pet Happiness"},
		{"PetCastingBarFrame", "Pet Casting Bar", {noAlpha = 1}},
	}},
	{"Unit: Player", {
		{"PlayerFrame", "Player"},
		{"PlayerLevelText", "Player Level"},
		{"PlayerLevelBackgroundStandIn", "Player Level Background"},
		{"PlayerName", "Player Name"},
		{"PlayerPortraitStandIn", "Player Portrait"},
		{"PlayerPortraitRingStandIn", "Player Portrait Ring", {noMove = 1, noScale = 1, noAlpha = 1}},
		{"PlayerPortraitCornerStandIn", "Player Portrait Corner"},
		{"PlayerCombatIconStandIn", "Player Combat Icon"},
		{"PlayerRestIconStandIn", "Player Resting Icon"},
		{"PlayerCastingBarFrame", "Casting Bar", {noAlpha = 1}},
		{"PersonalResourceDisplayFrame", "Personal Resource Display"},
		{"PlateFramePRDBars", "PlateFrame: vertical resource bars"},
		{"BuffFrame", "Player Buffs"},
		{"DebuffFrame", "Player Debuffs"},
		{"TotemFrame", "Totems"},
	}},
	{"Unit: Target", {
		{"TargetFrame", "Target"},
		{"TargetPortraitStandIn", "Target Portrait"},
		{"TargetPortraitRingStandIn", "Target Portrait Ring", {noMove = 1, noScale = 1, noAlpha = 1}},
		{"TargetFrameSpellBar", "Target Casting Bar", {noAlpha = 1}},
		{"TargetFrameToT", "Target of Target"},
		{"ComboFrame", "Combo Points"},
	}},
}

local m = {
	Enable = function(self)
		self:LoadList()
		MovAny:DeleteModule(self)
	end,
	LoadList = function(self)
		local API = MovAny.API
		API.default = true
		for _, entry in ipairs(list) do
			local c = API:AddCategory({name = entry[1]})
			for _, item in ipairs(entry[2]) do
				local e = item[3] or { }
				e.name = item[1]
				e.displayName = item[2]
				API:AddElement(e, c)
			end
		end
		list = nil
		-- (never offered: its tabs are the windows to move)
		local c = API:AddCategory({name = "MA Internal Elements"})
		API:AddElement({name = "PaperDollFrame", hidden = 1, unsupported = 1}, c)
		API.default = nil
		API.customCat = API:AddCategory({name = "Custom Frames"})
	end
}

MovAny:AddCore("FrameList", m)
