-- Run from the repository root: luajit tests/live_spec.lua
-- Core/Live.lua over a stubbed client: what it reads, what it keeps between reads, and which game
-- events make it read again.
local checks = 0
local function check(condition, label)
	checks = checks + 1
	assert(condition, label)
end

-- Challenges 100 and 101 carry rewards; 50 is a helper achievement the game lists beside them.
-- Achievement 60 is a single step the data places as criterion 77; 61 is one it never placed.
local ns = {
	Data = {
		rewards = { [100] = true, [101] = true },
		zones = { [2] = { { achievement = 60, criteria = 77, kind = "kill" } } },
		completion = { [2] = { taxis = { { node = 10 } } } },
	},
}
local accountQuests = false
local savedChanged
ns.Saved = {
	Get = function()
		return accountQuests
	end,
	OnChange = function(callback)
		savedChanged = callback
	end,
}
local records = {}
function ns.SavedTable(key)
	assert(key == "flightPaths")
	return records
end

local guid
UnitGUID = function()
	return guid
end
UnitFactionGroup = function()
	return "Alliance"
end
Enum = { UIMapType = { Continent = 2 }, FlightPathState = { Unreachable = 0 } }
local mapInfoReads = 0
C_Map = {
	GetMapInfo = function(id)
		mapInfoReads = mapInfoReads + 1
		return id == 2 and { mapID = 2, mapType = 3, parentMapID = 1 } or { mapID = 1, mapType = 2 }
	end,
	GetBestMapForUnit = function()
		return 2
	end,
}
C_MapExplorationInfo = {
	GetExploredMapTextures = function()
		return nil
	end,
}
local taxiNodes = { { nodeID = 10, state = 1 } }
local serverTime = 1700000000
GetServerTime = function()
	return serverTime
end
C_TaxiMap = {
	GetAllTaxiNodes = function()
		return taxiNodes
	end,
}
local questLogReads = 0
C_QuestLog = {
	GetAllCompletedQuestIDs = function()
		questLogReads = questLogReads + 1
		return { 1, 2 }
	end,
}
C_Reputation = {
	GetFactionDataByID = function(factionID)
		return factionID == 21 and { reaction = 4 } or nil
	end,
}
local timers = {}
C_Timer = {
	After = function(_, callback)
		timers[#timers + 1] = callback
	end,
}
tContains = function(list, value)
	for _, item in ipairs(list) do
		if item == value then
			return true
		end
	end
	return false
end

-- The game's achievements. A criterion is { text, type, completed, quantity, required, asset, id }.
local achievements = {
	[100] = {
		name = "Explorer",
		criteria = { { "Reach level 20", 5, false, 12, 20, 0, 31 }, { "Explore Felwood", 8, true, 1, 1, 50, 30 } },
	},
	[101] = { name = "Earned", completed = true, criteria = {} },
	[50] = { name = "Explore Felwood", criteria = {} },
	[60] = { name = "Conqueror of the Lair", description = "Defeat Onyxia", criteria = {} },
	[61] = { name = "Unplaced", description = "", completed = true, criteria = {} },
}
local listed = { 100, 101, 50 }
-- Counts criteria reads, to tell a kept answer from a fresh one.
local criteriaReads = 0
GetCategoryList = function()
	return { 1 }
end
GetCategoryNumAchievements = function()
	return #listed
end
GetAchievementInfo = function(id, index)
	id = index and listed[index] or id
	local achievement = achievements[id]
	if achievement then
		return id, achievement.name, 0, achievement.completed == true, nil, nil, nil, achievement.description
	end
end
GetAchievementNumCriteria = function(id)
	criteriaReads = criteriaReads + 1
	return achievements[id] and #achievements[id].criteria
end
GetAchievementCriteriaInfo = function(id, index)
	local text, criteriaType, completed, quantity, required, asset, criteriaID =
		unpack(achievements[id].criteria[index])
	return text, criteriaType, completed, quantity, required, nil, nil, asset, nil, criteriaID
end

local onEvent
local registered = {}
CreateFrame = function()
	return {
		RegisterEvent = function(_, event)
			registered[event] = true
		end,
		SetScript = function(_, script, callback)
			assert(script == "OnEvent")
			onEvent = callback
		end,
	}
end
-- ForeverCore's journal installs its one error handler and event frame; the stand-in client counts the events Live
-- registers afterwards, so those are cleared once core has loaded.
-- The client defines the error handler and strtrim ForeverCore reads; these stand-ins keep every error reachable, as
-- BugSack's or the default error frame's would be.
geterrorhandler = function()
	return error
end
seterrorhandler = function() end
strtrim = function(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end
assert(loadfile("Locales/enUS.lua"))("LegacyForever", ns)
SlashCmdList = {}
_G.ObjectiveTrackerFrame = {
	IsCollapsed = function()
		return false
	end,
}
_G.EventUtil = { ContinueAfterAllEvents = function() end }
local core = dofile("tests/forever_core.lua").load({
	"Core/SafeCall.lua",
	"Core/Log.lua",
	"UI/ContextMenu.lua",
	"UI/TrackerHost.lua",
	"UI/Report.lua",
	"UI/Credits.lua",
	"UI/MapCanvas.lua",
	"Expose.lua",
}, { copy = {} }, _G)
local ForeverCore = core.ForeverCore
_G.ForeverCore = ForeverCore
local register = ForeverCore.Register
local opener
ForeverCore.Register = function(addon, spec)
	assert(addon == "LegacyForever")
	opener = spec.open
	return register(addon, spec)
end
assert(loadfile("Core/Core.lua"))("LegacyForever", ns)
ForeverCore.Register = register

for event in pairs(registered) do
	registered[event] = nil
end
assert(loadfile("Core/Live.lua"))("LegacyForever", ns)
local Live = ns.Live

local renown, combat = 0, false
local chat, errors = {}, {}
local shown, selectedPage, selectedAchievement
_G.Constants = { LegacyConsts = { LEGACY_REWARD_TRACK_FACTION_ID = 1 } }
_G.C_MajorFactions = {
	GetCurrentRenownLevel = function(id)
		assert(id == 1)
		return renown
	end,
}
_G.LEGACY_MICRO_BUTTON_LOCKED_TOOLTIP = "Panel locked"
_G.InCombatLockdown = function()
	return combat
end
_G.DEFAULT_CHAT_FRAME = {
	AddMessage = function(_, message)
		chat[#chat + 1] = message
	end,
}
_G.UIErrorsFrame = {
	AddMessage = function(_, message)
		errors[#errors + 1] = message
	end,
}
_G.ToggleLegacySystemUI = function()
	shown = true
end
_G.EventRegistry = {
	TriggerEvent = function(_, event, page)
		assert(event == "Legacy.SelectPage")
		selectedPage = page
	end,
}
_G.AchievementFrame_SelectAchievement = function(id, force)
	assert(force)
	selectedAchievement = id
end
check(type(opener) == "function", "Core registers the Legacy panel opener")
local accepted, reason = opener(100)
check(accepted == false and reason == LEGACY_MICRO_BUTTON_LOCKED_TOOLTIP, "the locked opener returns the game tooltip")
check(#chat == 0 and #errors == 0 and not shown, "the locked opener leaves the panel closed and reports nothing")
accepted, reason = ForeverCore.Open("LegacyForever", 100)
check(
	accepted == false and #chat == 1 and chat[1] == reason and #errors == 0,
	"ForeverCore reports the locked refusal once in chat"
)
renown, combat = 1, true
accepted = ForeverCore.Open("LegacyForever", 100)
check(accepted == false and #chat == 2 and not shown, "ForeverCore refuses to open in combat")
combat = false
accepted = ForeverCore.Open("LegacyForever", 100)
check(
	accepted == true and shown and selectedPage == 2 and selectedAchievement == 100,
	"the opener selects the challenge"
)
check(#chat == 2 and #errors == 0, "a successful open reports nothing")
selectedAchievement = nil
check(
	ForeverCore.Open("LegacyForever") == true and selectedAchievement == nil,
	"opening the section selects no challenge"
)

-- Flight paths are recorded per character, from a flight master's own list.
local snapshot = Live.ZoneSnapshot(2)
check(next(records) == nil, "no GUID must not create a flight record")
check(snapshot.taxis[10] == nil, "flight paths remain unknown without a GUID")
onEvent(nil, "TAXIMAP_OPENED")
check(next(records) == nil, "an early flight-master event must not persist an anonymous record")
guid = "Player-test"
Live.Invalidate()
snapshot = Live.ZoneSnapshot(2)
check(records[guid] and snapshot.taxis[10] == nil, "a new character has no known continents")
onEvent(nil, "TAXIMAP_OPENED")
snapshot = Live.ZoneSnapshot(2)
check(snapshot.taxis[10] == true, "a later flight-master visit records this character's known nodes")
local total, observed = Live.FlightPathTotal()
check(total == 1 and observed == serverTime, "a real flight-master visit records a cumulative observation")
serverTime = serverTime + 10
onEvent(nil, "TAXIMAP_OPENED")
total, observed = Live.FlightPathTotal()
check(total == 1 and observed == serverTime - 10, "reopening does not count or timestamp the same node again")
taxiNodes = { { nodeID = 10, state = 0 }, { nodeID = 11, state = 1 } }
onEvent(nil, "TAXI_NODE_STATUS_CHANGED")
check(Live.FlightPathTotal() == 1, "a status event without an opened flight map cannot add permanent observations")
onEvent(nil, "TAXIMAP_OPENED")
total, observed = Live.FlightPathTotal()
check(total == 2 and observed == serverTime, "another distinct path adds to the total")
snapshot = Live.ZoneSnapshot(2)
check(snapshot.taxis[10] == false, "an unreachable node still updates the current map state")
check(records[guid].seen[10] ~= nil, "an unreachable node does not erase cumulative history")
taxiNodes = { { nodeID = 10, state = 1 } }
onEvent(nil, "TAXIMAP_OPENED")
guid = "Player-old"
records[guid] = { known = { [21] = true, [22] = false }, continents = {}, observedAt = serverTime - 20 }
total, observed = Live.FlightPathTotal()
check(total == 1 and observed == serverTime - 20, "an upgrade retains previously observed known nodes")
records[guid].seen[0] = serverTime
records[guid].seen[1.5] = serverTime
records[guid].seen[23] = false
records[guid].seen[24] = serverTime + 301
total = Live.FlightPathTotal()
check(total == 1, "invalid saved IDs and timestamps do not create observations")
records[guid].seen[10] = "invalid"
onEvent(nil, "TAXIMAP_OPENED")
total, observed = Live.FlightPathTotal()
check(total == 2 and observed == serverTime, "a real observation repairs an invalid saved timestamp")
guid = "Player-new"
check(Live.FlightPathTotal() == 0, "another character does not inherit observed paths")
guid = "Player-test"
check(snapshot.completed[2] and not snapshot.completed[3], "turned-in quests come from the quest log")
onEvent(nil, "QUEST_TURNED_IN", 3)
snapshot = Live.ZoneSnapshot(2)
check(snapshot.completed[3], "a quest turned in since is counted without rereading the log")

-- What the game lists: unfinished reward-bearing challenges only.
local visible = Live.Visible()
check(visible[100] and not visible[101] and not visible[50], "finished challenges and helper achievements are left out")

-- Criteria are keyed by ID, with the game's order kept as `index`.
local steps = assert(Live.Criteria(100))
check(steps[31].index == 1 and steps[30].index == 2, "criteria are filed by ID, in game order")
check(steps[31].quantity == 12 and steps[31].required == 20 and not steps[31].completed, "a counted step's progress")
check(steps[30].type == 8 and steps[30].asset == 50 and steps[30].completed, "an earn-achievement step names it")
-- A single-step achievement reports no criteria: it is its own step.
local single = assert(Live.Criteria(60))
check(single[77].text == "Defeat Onyxia" and single[77].completed == false, "filed under the placed criterion")
check(single[77].index == 1 and single[0] == nil, "and nowhere else")
local unplaced = assert(Live.Criteria(61))
check(unplaced[0].text == "Unplaced" and unplaced[0].completed, "an unplaced one under 0, named when undescribed")
check(Live.Criteria(999) == nil, "an achievement the game doesn't know has no criteria")
check(Live.Name(100) == "Explorer", "names come from the game")
check(snapshot.criteria == Live.Criteria, "a zone snapshot reads steps through the same criteria")
check(snapshot.reaction(21) == 4 and snapshot.reaction(22) == 0, "a faction not met yet is not Friendly")

-- The map hierarchy never changes, so a map's continent is walked once and then kept.
local readsBefore = mapInfoReads
check(Live.ContinentOf(3) == 1, "a map on continent 1 reports it")
local afterWalk = mapInfoReads
check(afterWalk > readsBefore, "the first walk reads the map")
Live.ContinentOf(3)
check(mapInfoReads == afterWalk, "a map's continent is kept after the first walk")

-- Listeners run once per burst of events, half a second after the first, and hear whether the burst held progress.
local notified, heardProgress = 0, nil
Live.OnChange(function(progress)
	notified = notified + 1
	heardProgress = progress
end)
check(#timers == 1 and notified == 0, "the events so far asked for one deferred notice")
timers[1]()
check(notified == 1, "which runs the listeners once")

-- Fires a registered event twice, as a burst, and reports what Live then reads again.
---@param event string
---@param ... any
---@return { visible: boolean, criteria: boolean, snapshot: boolean, questLog: boolean, progress: boolean } reread
local function Burst(event, ...)
	assert(registered[event], event .. " is not registered")
	timers, notified, heardProgress = {}, 0, nil
	onEvent(nil, event, ...)
	onEvent(nil, event, ...)
	check(#timers == 1 and notified == 0, event .. ": one deferred notice for the burst")
	timers[1]()
	check(notified == 1, event .. ": listeners run once")
	local criteriaBefore, questLogBefore = criteriaReads, questLogReads
	Live.Criteria(100)
	local reread = {
		visible = Live.Visible() ~= visible,
		snapshot = Live.ZoneSnapshot(2) ~= snapshot,
		progress = heardProgress,
	}
	reread.criteria, reread.questLog = criteriaReads ~= criteriaBefore, questLogReads ~= questLogBefore
	visible, snapshot = Live.Visible(), Live.ZoneSnapshot(2)
	return reread
end

for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
	local reread = Burst(event)
	check(
		not (reread.visible or reread.criteria or reread.snapshot or reread.questLog),
		event .. ": moving between zones changes nobody's progress"
	)
	check(reread.progress == false, event .. ": a zone change is not progress")
end
for _, event in ipairs({ "TAXI_NODE_STATUS_CHANGED", "TAXIMAP_OPENED", "UPDATE_FACTION" }) do
	local reread = Burst(event)
	check(reread.snapshot, event .. ": zone snapshots are rebuilt")
	check(not (reread.visible or reread.criteria or reread.questLog), event .. ": achievements and quests are kept")
	check(reread.progress == true, event .. ": a snapshot change is progress")
end
local turnedIn = Burst("QUEST_TURNED_IN", 4)
check(turnedIn.snapshot and snapshot.completed[4], "QUEST_TURNED_IN: zone snapshots are rebuilt with the quest")
check(not (turnedIn.visible or turnedIn.criteria or turnedIn.questLog), "QUEST_TURNED_IN: nothing else is reread")
check(turnedIn.progress == true, "QUEST_TURNED_IN: a turned-in quest is progress")
for _, event in ipairs({ "ACHIEVEMENT_EARNED", "RECEIVED_ACHIEVEMENT_LIST" }) do
	local reread = Burst(event)
	check(
		reread.visible and reread.criteria and reread.snapshot and reread.questLog,
		event .. ": everything is read from the game again"
	)
	check(reread.progress == true, event .. ": an achievement change is progress")
end
-- A later loading screen is a zone change; only the first entering reads everything again.
local entering = Burst("PLAYER_ENTERING_WORLD", false, false)
check(
	not (entering.visible or entering.criteria or entering.snapshot or entering.questLog),
	"PLAYER_ENTERING_WORLD(false, false): a later loading screen rereads nothing"
)
check(entering.progress == false, "PLAYER_ENTERING_WORLD(false, false): a later loading screen is not progress")
for _, args in ipairs({ { true, false }, { false, true } }) do
	local reread = Burst("PLAYER_ENTERING_WORLD", args[1], args[2])
	check(
		reread.visible and reread.criteria and reread.snapshot and reread.questLog,
		("PLAYER_ENTERING_WORLD(%s, %s): everything is read from the game again"):format(
			tostring(args[1]),
			tostring(args[2])
		)
	)
	check(reread.progress == true, "the first entering or a reload is progress")
end
-- Progress moves without changing which challenges the game lists, so the list is kept.
for _, event in ipairs({ "CRITERIA_UPDATE", "MAP_EXPLORATION_UPDATED" }) do
	local reread = Burst(event)
	check(reread.criteria, event .. ": criteria are read again")
	check(not reread.visible and not reread.questLog, event .. ": the list and the quest log are kept")
	check(reread.progress == true, event .. ": progress events are progress")
end
-- A burst holding a zone change and progress is progress.
timers, notified, heardProgress = {}, 0, nil
onEvent(nil, "ZONE_CHANGED_NEW_AREA")
onEvent(nil, "CRITERIA_UPDATE")
check(#timers == 1 and notified == 0, "a mixed burst still asks for one deferred notice")
timers[1]()
check(notified == 1 and heardProgress == true, "a mixed burst reports progress")
-- A discovered area also moves the explored overlays a snapshot holds.
check(Burst("MAP_EXPLORATION_UPDATED").snapshot, "MAP_EXPLORATION_UPDATED: zone snapshots are rebuilt")
check(not Burst("CRITERIA_UPDATE").snapshot, "CRITERIA_UPDATE: zone snapshots are kept")
local count = 0
for _ in pairs(registered) do
	count = count + 1
end
check(count == 12, "no event is registered without a check above")

-- Between events an answer is kept, known or not.
local before = criteriaReads
Live.Criteria(100)
Live.Criteria(999)
Live.Criteria(999)
check(criteriaReads == before + 1, "criteria are read once, even when the game has none")
-- Account completion comes only from the native query, never another character's saved observations.
local accountCalls = {}
C_QuestLog.IsQuestFlaggedCompletedOnAccount = function(id)
	accountCalls[#accountCalls + 1] = id
	return id == 77
end
check(Live.ZoneSnapshot(2).accountCompleted == nil, "account query is off by default")
accountQuests = true
if savedChanged then
	savedChanged("accountQuests")
end
local accountSnapshot = Live.ZoneSnapshot(2)
check(
	accountSnapshot.accountCompleted and accountSnapshot.accountCompleted(77),
	"native account completion reaches the snapshot"
)
check(not accountSnapshot.accountCompleted(78) and accountCalls[2] == 78, "native false is retained")
accountQuests = false
savedChanged("accountQuests")
check(Live.ZoneSnapshot(2).accountCompleted == nil, "turning off discards the account snapshot")
accountQuests = true
C_QuestLog.IsQuestFlaggedCompletedOnAccount = nil
savedChanged("accountQuests")
check(not Live.AccountQuestsUsable(), "missing native account API is unsupported")
check(Live.ZoneSnapshot(2).accountCompleted == nil, "missing API uses character completion only")
accountQuests = false
savedChanged("accountQuests")

-- Exercise the real tracker dispatch and menu description without starting the column or drawing menu frames.
local section = {
	SetHeader = function() end,
	GetContextMenuParent = function()
		return _G.ObjectiveTrackerFrame
	end,
}
CreateFrame = function()
	return section
end
_G.Mixin = function(target, source)
	for key, value in pairs(source) do
		target[key] = value
	end
end
_G.ObjectiveTrackerManager = {}
ns.AfterEvents = function() end
ns.Saved.LegacyTrackerSettings = function() end
ns.Saved.ClearLegacyTrackerSettings = function() end
assert(loadfile("UI/Tracker.lua"))("LegacyForever", ns)

local root
core.ContextMenu = function(owner, generate)
	root = core.NewMenuDescription("root")
	generate(owner, root)
end
local block = { id = 100 }
section:OnBlockHeaderClick(block, "RightButton")
local openEntry
for _, entry in ipairs(root.entries) do
	if entry.text == ns.L["Open in the Legacy panel"] then
		openEntry = entry
		break
	end
end
check(openEntry and type(openEntry.onClick) == "function", "the tracker menu has an Open action")

for _, action in ipairs({
	{
		label = "tracker click",
		run = function()
			section:OnBlockHeaderClick(block, "LeftButton")
		end,
	},
	{ label = "tracker menu Open", run = openEntry.onClick },
}) do
	local chatBefore = #chat
	renown, combat, shown = 0, false, false
	action.run()
	check(
		#chat == chatBefore + 1 and chat[chatBefore + 1] == LEGACY_MICRO_BUTTON_LOCKED_TOOLTIP and not shown,
		action.label .. " reports the locked panel exactly once"
	)
	renown, combat = 1, true
	action.run()
	check(
		#chat == chatBefore + 2 and chat[chatBefore + 2] == core.L["Unavailable in combat"] and not shown,
		action.label .. " reports combat exactly once"
	)
	combat, selectedPage, selectedAchievement = false, nil, nil
	action.run()
	check(
		#chat == chatBefore + 2 and shown and selectedPage == 2 and selectedAchievement == block.id,
		action.label .. " opens the selected challenge silently"
	)
end

print(("live_spec: %d checks passed"):format(checks))
