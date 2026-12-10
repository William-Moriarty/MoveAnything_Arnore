-- /maquesttrace: a temporary trace for quests failing on Accept ("You do not meet the requirements for
-- this quest"). The game cancels the quest conversation (CloseQuest) whenever the quest window hides;
-- Accept after that is refused. This prints, as it happens, the quest events, the window showing and
-- hiding, CloseQuest / AcceptQuest, and which addon code called each - so the one hiding it shows.

local active = false
local t0 = 0

local function Now()
	return string.format("%.2f", GetTime() - t0)
end

-- The addon code in the call stack (file:line, nearest first), skipping this file.
local function Callers()
	local stack = debugstack(3, 14, 0)
	if type(stack) ~= "string" or (issecretvalue and issecretvalue(stack)) then
		return "?"
	end
	local out, seen = {}, {}
	for line in stack:gmatch("[^\n]+") do
		local path, ln = line:match("AddOns[/\\]([^:\"]-%.lua)[\"%]]*:(%d+)")
		if path and not path:find("QuestTrace%.lua") then
			local short = path:gsub("^Blizzard_", "B_")
			local entry = short .. ":" .. ln
			if not seen[entry] then
				seen[entry] = true
				out[#out + 1] = entry
				if #out >= 5 then break end
			end
		end
	end
	return #out > 0 and table.concat(out, " < ") or "(the game)"
end

local function Log(what, withCallers)
	if not active then return end
	local line = "|cff88ccff[quest " .. Now() .. "]|r " .. what
	if InCombatLockdown() then line = line .. " |cffff6060(combat)|r" end
	if withCallers then line = line .. "  |cff999999" .. Callers() .. "|r" end
	print(line)
end

local function Shown(f)
	return f and f:IsShown() and "shown" or "hidden"
end

local hooked = false
local function Hook()
	if hooked then return end
	hooked = true
	local qf = _G.QuestFrame
	if qf then
		qf:HookScript("OnShow", function() Log("QuestFrame OnShow", true) end)
		qf:HookScript("OnHide", function() Log("|cffffd000QuestFrame OnHide|r", true) end)
		hooksecurefunc(qf, "Hide", function() Log("QuestFrame:Hide() called", true) end)
		hooksecurefunc(qf, "Show", function() Log("QuestFrame:Show() called", true) end)
		hooksecurefunc(qf, "SetShown", function(_, v) Log("QuestFrame:SetShown(" .. tostring(v) .. ")", true) end)
		hooksecurefunc(qf, "SetParent", function() Log("QuestFrame:SetParent()", true) end)
	end
	local dp = _G.QuestFrameDetailPanel
	if dp then
		dp:HookScript("OnShow", function() Log("detail page shown") end)
		dp:HookScript("OnHide", function() Log("detail page hidden") end)
	end
	for _, fn in ipairs({ "CloseQuest", "AcceptQuest", "DeclineQuest", "CompleteQuest", "GetQuestReward", "HideUIPanel" }) do
		if type(_G[fn]) == "function" then
			hooksecurefunc(fn, function(arg)
				if fn == "HideUIPanel" then
					if arg ~= _G.QuestFrame and arg ~= _G.GossipFrame then return end
					Log("HideUIPanel(" .. (arg:GetName() or "?") .. ")", true)
					return
				end
				local color = (fn == "CloseQuest") and "|cffff4040" or "|cff40ff40"
				Log(color .. fn .. "()|r  window " .. Shown(qf), true)
			end)
		end
	end
	if _G.C_GossipInfo and C_GossipInfo.CloseGossip then
		hooksecurefunc(C_GossipInfo, "CloseGossip", function() Log("CloseGossip()", true) end)
	end
end

local ev = CreateFrame("Frame")
local EVENTS = { "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_ITEM_UPDATE",
	"QUEST_ACCEPTED", "QUEST_GREETING", "GOSSIP_SHOW", "GOSSIP_CLOSED", "CHAT_MSG_SYSTEM", "UI_ERROR_MESSAGE" }
ev:SetScript("OnEvent", function(_, event, a, b)
	if event == "CHAT_MSG_SYSTEM" then
		if type(a) == "string" and not (issecretvalue and issecretvalue(a)) and a:lower():find("quest") then
			Log("|cffff4040system: " .. a .. "|r")
		end
	elseif event == "UI_ERROR_MESSAGE" then
		if type(b) == "string" and not (issecretvalue and issecretvalue(b)) and b:lower():find("quest") then
			Log("|cffff4040error: " .. b .. "|r")
		end
	elseif event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" or event == "QUEST_PROGRESS" then
		local title = GetTitleText and GetTitleText() or "?"
		Log("|cffffffff" .. event .. "|r " .. tostring(title) .. " (id " .. tostring(GetQuestID and GetQuestID()) .. ")  window " .. Shown(_G.QuestFrame))
	else
		Log(event .. ((event == "QUEST_ITEM_UPDATE" or event == "QUEST_FINISHED") and ("  window " .. Shown(_G.QuestFrame)) or ""))
	end
end)

local function SetActive(on)
	active = on and true or false
	if active then
		Hook()
		t0 = GetTime()
		for _, e in ipairs(EVENTS) do ev:RegisterEvent(e) end
	else
		ev:UnregisterAllEvents()
	end
	if MADB then MADB.questTrace = active or nil end
end

SLASH_MAQUESTTRACE1 = "/maquesttrace"
SlashCmdList.MAQUESTTRACE = function()
	SetActive(not active)
	print("|cff88ccffMoveAnything quest trace|r " .. (active and "on - talk to quest givers until a quest fails, then copy the [quest] lines from chat" or "off"))
end

-- (kept on across reloads until turned off)
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	if MADB and MADB.questTrace then SetActive(true) end
end)
