-- Run from the repository root: luajit tests/api_spec.lua
-- LegacyForever.API over the real Model, Quests, ZoneCompletion, Completion and Navigate, with the game's
-- progress faked.
local checks = 0
local function check(condition, label)
	checks = checks + 1
	assert(condition, label)
end

-- Map 100 has two areas, a dungeon wing and five located criteria; 200 has nothing to count.
local data = {
	build = "test",
	rewards = { [10] = true, [20] = true, [30] = true },
	feeds = {},
	zones = {
		[100] = {
			{ achievement = 10, criteria = 1, kind = "explore", x = 0.1, y = 0.2 },
			{ achievement = 10, criteria = 2, kind = "explore", x = 0.3, y = 0.4 },
			{ achievement = 20, criteria = 5, kind = "kill" },
			{ achievement = 10, criteria = 3, kind = "explore", x = 0.5, y = 0.5 },
			{ achievement = 30, criteria = 7, kind = "quest", x = 0.6, y = 0.6 },
		},
	},
	completion = {
		[100] = {
			areas = { { name = "North", key = "0:0:1:1" }, { name = "South", key = "0:1:1:1" } },
			taxis = {},
			dungeons = { { name = "Wing", refs = { { 900, 1 } } } },
			raids = {},
			legacy = {},
			reputations = {},
		},
		[200] = { areas = {}, taxis = {}, dungeons = {}, raids = {}, legacy = {}, reputations = {} },
	},
}

-- Live progress: achievement 30 is finished, so not visible; criterion 3 is unknown to the game, and so is
-- the wing's step (achievement 900) until a check below reports it.
local visible = { [10] = true, [20] = true }
local criteria = {
	[10] = {
		[1] = { text = "Explore North", completed = false, index = 1 },
		[2] = { text = "Explore South", completed = true, index = 2 },
	},
	[20] = { [5] = { text = "Slay ogres", completed = false, quantity = 3, required = 10, index = 1 } },
}
-- The achievement names and Legacy points the client reports; achievement 20 has no points.
local achievementNames = { [10] = "Exploration", [20] = "Slaying" }
local achievementPoints = { [10] = 5 }
local settings = {}
local timers, errors, printed, waypoints, journeys = {}, {}, {}, {}, {}

local ns = { Data = data }
local TOC = dofile("tests/toc_fields.lua").read("LegacyForever.toc")
C_AddOns = {
	GetAddOnMetadata = function(name, field)
		return name == "LegacyForever" and TOC[field] or nil
	end,
}
SlashCmdList = {}
-- The GlobalStrings UI/Completion.lua labels its categories with.
DUNGEONS, RAIDS, QUESTS_LABEL = "Dungeons", "Raids", "Quests"
assert(loadfile("Locales/enUS.lua"))("LegacyForever", ns)
-- The client defines the error handler and strtrim ForeverCore reads; these stand-ins keep every error reachable,
-- as BugSack's or the default error frame's would be.
geterrorhandler = function()
	return error
end
seterrorhandler = function() end
strtrim = function(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end
-- ForeverCore's files make a few frames while they load; the map kit below replaces this stub once the map exists.
CreateFrame = function()
	return {
		SetScript = function() end,
		RegisterEvent = function() end,
		SetPoint = function() end,
		CreateTexture = function()
			return { SetAllPoints = function() end }
		end,
	}
end
ForeverCore = dofile("tests/forever_core.lua").install(_G, {
	"Core/SafeCall.lua",
	"Core/APIKit.lua",
	"Core/OpenMap.lua",
	"Core/Log.lua",
	"UI/Report.lua",
	"UI/ContextMenu.lua",
	"UI/Credits.lua",
	"UI/MapCanvas.lua",
	"UI/TrackerSection.lua",
	"Expose.lua",
})
-- A core from before the kit's minor 2: APIKit has no Publish, so the API's guard leaves it unpublished rather than
-- failing at load. Its own namespace and environment, so nothing here reaches the run below.
local kit = ForeverCore.APIKit
local published, kitMinor, kitPublish = {}, kit.minor, kit.Publish
kit.minor = 1
kit.Publish = function(name)
	published[#published + 1] = name
end
local oldCore = {
	Data = {},
	Model = {},
	Live = {},
	Quests = {},
	ZoneCompletion = { OnChange = function() end },
	Tracker = { OnChange = function() end },
}
-- The client's own globals stay readable; what the file assigns lands here instead of the run below.
local oldEnv = setmetatable({ ForeverCore = ForeverCore }, { __index = _G })
local oldChunk = assert(loadfile("Core/API.lua"))
setfenv(oldChunk, oldEnv)
local oldLoaded, oldError = pcall(oldChunk, "LegacyForever", oldCore)
check(oldLoaded, "an older core without Publish still loads the API: " .. tostring(oldError))
check(#published == 0, "a minor 1 kit publishes nothing")
kit.minor, kit.Publish = kitMinor, kitPublish

assert(loadfile("Core/Core.lua"))("LegacyForever", ns)
assert(loadfile("Core/Art.lua"))("LegacyForever", ns)
assert(loadfile("Core/Saved.lua"))("LegacyForever", ns)
-- The save file: the specs below edit what counts in it directly, as a hand-edited file would.
LegacyForeverDB = { zoneCompletion = settings }
-- The zone the player stands in; a test below moves it, as walking to another zone does.
local currentZone = 100
local live = {}
ns.Live = {
	Visible = function()
		return visible
	end,
	Criteria = function(achievementID)
		return criteria[achievementID]
	end,
	Name = function(achievementID)
		return achievementNames[achievementID]
	end,
	Points = function(achievementID)
		return achievementPoints[achievementID]
	end,
	ZoneSnapshot = function(uiMapID)
		return {
			explored = { ["0:0:1:1"] = true },
			taxis = {},
			faction = "Alliance",
			criteria = function(achievementID)
				return criteria[achievementID]
			end,
			reaction = function()
				return 0
			end,
			quests = function()
				return ns.Quests.Zone(uiMapID)
			end,
			completed = { [501] = true },
		}
	end,
	CurrentZone = function()
		return currentZone
	end,
	ContinentOf = function(uiMapID)
		return uiMapID == 100 and 1 or nil
	end,
	OnChange = function(callback)
		live[#live + 1] = callback
	end,
	-- The real one debounces; the listeners run straight away here.
	Invalidate = function()
		for _, callback in ipairs(live) do
			callback()
		end
	end,
}
function ns.Print(msg)
	printed[#printed + 1] = msg
end
local zoneTracker
ns.Tracker = {
	AddModule = function(_, mixin, _, _, contract)
		mixin.OnBlockHeaderClick = function(_, block, button)
			contract.click({ kind = "block", id = block.id }, button)
		end
		zoneTracker = mixin
		return nil
	end,
}

-- The client.
-- The map canvas hears the map close through the panel manager's callbacks.
EventRegistry = { RegisterCallback = function() end }
C_Timer = {
	After = function(_, callback)
		timers[#timers + 1] = callback
	end,
}
-- A build is sliced by debugprofilestop; a clock that never advances builds it in one step.
debugprofilestop = function()
	return 0
end
-- GetTime is cached per rendered frame, so each frame the specs step advances it; every shown frame then runs its
-- OnUpdate, as the client does (ForeverCore's APIKit delivers a burst from one such frame per subscriber).
local frameTime = 0
local frames = {}
-- The frames a Queue has shown, waiting for a later frame to deliver (one per subscriber).
local function PendingDispatches()
	local count = 0
	for _, frame in ipairs(frames) do
		if frame:IsShown() and frame:GetScript("OnUpdate") then
			count = count + 1
		end
	end
	return count
end
local function RunTimers()
	frameTime = frameTime + 1
	local due = timers
	timers = {}
	for _, callback in ipairs(due) do
		callback()
	end
	for _, frame in ipairs(frames) do
		local update = frame:GetScript("OnUpdate")
		if frame:IsShown() and update then
			update(frame, 1)
		end
	end
end
local faction = "Alliance"
UnitFactionGroup = function()
	return faction
end
UnitGUID = function(unit)
	return unit == "player" and "Player-1"
end
time = function()
	return 123
end
UnitRace = function()
	return "Human", "Human", 1
end
UnitClass = function()
	return "Paladin", "PALADIN", 2
end
local inCombat = false
InCombatLockdown = function()
	return inCombat
end
geterrorhandler = function()
	return function(message)
		errors[#errors + 1] = message
	end
end
GetTime = function()
	return frameTime
end
-- The escape stores height first (Blizzard's CreateAtlasMarkup); sizes from UiTextureAtlasMember, 1.60.1.70009.
CreateAtlasMarkup = function(atlas, width, height)
	return ("|A:%s:%d:%d|a"):format(atlas, height, width)
end
local atlases = {
	["UI-Legacy-Points-icon-c60"] = { width = 50, height = 73 },
	["islands-queue-prop-compass"] = { width = 300, height = 297 },
	["Dungeon"] = { width = 32, height = 32 },
	taxinode_neutral = { width = 21, height = 21 },
	QuestNormal = { width = 32, height = 32 },
	Raid = { width = 32, height = 32 },
}
C_Texture = {
	GetAtlasInfo = function(atlas)
		return atlases[atlas]
	end,
}
-- The world map, which fails on any write (tests/strict_map.lua); the corner overlay attaches once it loads.
local Kit = dofile("tests/legacy_map_kit.lua")
Kit.mapID = 100
Enum = Enum or {}
WorldMapFrame, Mixin, CreateFromMixins = Kit.map, nil, nil
CreateFrame = function(...)
	local frame = Kit.CreateFrame(...)
	frames[#frames + 1] = frame
	return frame
end
do
	local env = {}
	Kit.Install(env)
	Mixin, CreateFromMixins, Saturate, Lerp = env.Mixin, env.CreateFromMixins, env.Saturate, env.Lerp
end
local onMapLoaded = {}
EventUtil = {
	ContinueOnAddOnLoaded = function(addon, callback)
		assert(addon == "Blizzard_WorldMap")
		onMapLoaded[#onMapLoaded + 1] = callback
	end,
}
AlertFrame = {
	AddQueuedAlertFrameSubSystem = function()
		return { AddAlert = function() end }
	end,
}
local canSet = true
local openedMap
-- C_Map.OpenWorldMap is a restricted client function: asked from addon code, the client refuses it and blames the
-- addon (cjber/adventure-guide-forever#411, cjber/forever-core#333). This stub does the same, so a call site that
-- went back to it fails here; the client's securecallfunction is how the game lets addon code ask.
local addonTaint = true
local function RawOpenWorldMap(uiMapID)
	assert(not addonTaint, "C_Map.OpenWorldMap called straight from addon code")
	openedMap = uiMapID
end
securecallfunction = function(fn, ...)
	local outer = addonTaint
	addonTaint = false
	local ok, err = pcall(fn, ...)
	addonTaint = outer
	if not ok then
		error(err, 0)
	end
end
C_Map = {
	OpenWorldMap = RawOpenWorldMap,
	GetMapInfo = function(uiMapID)
		return uiMapID == 100 and { name = "Elwynn Forest" } or nil
	end,
	CanSetUserWaypointOnMap = function()
		return canSet
	end,
	SetUserWaypoint = function(point)
		waypoints[#waypoints + 1] = point
	end,
}
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
UiMapPoint = {
	CreateFromCoordinates = function(map, x, y)
		return { uiMapID = map, x = x, y = y }
	end,
}

-- QuestieDB, installed later: quest 501 (turned in) and 502 start in area 12, which is map 100.
local scans = 0
local function InstallQuestieDB()
	local quests = {
		[501] = { name = "Wolves", zoneOrSort = 12, startedBy = { { 5 } } },
		[502] = { name = "Bears", zoneOrSort = 12, startedBy = { { 5 } } },
	}
	local lib = {
		Quest = {
			Get = function(questID, key)
				return quests[questID] and quests[questID][key]
			end,
			GetAllIds = function()
				scans = scans + 1
				return { 501, 502 }
			end,
		},
		Support = {
			Get = function()
				return {
					private = {
						areaIdToUiMapId = { [12] = 100 },
						subZoneToParentZone = {},
						dungeons = {},
					},
				}
			end,
		},
	}
	GetLibQuestieDB = function(contract)
		return contract == 6 and lib or nil
	end
	-- QuestieDB is read once, as the file loads.
	assert(loadfile("Integrations/Quests.lua"))("LegacyForever", ns)
end

for _, file in ipairs({
	"Core/Model.lua",
	"Integrations/Quests.lua",
	"Integrations/Navigate.lua",
	"Core/ZoneCompletion.lua",
	"UI/Completion.lua",
	-- The real tracker, list and revision, without its frames: UI/Completion.lua has taken the AddModule stub
	-- above, and this file replaces ns.Tracker with the one the API reads and writes.
	"UI/Tracker.lua",
	"Core/API.lua",
}) do
	assert(loadfile(file))("LegacyForever", ns)
end
-- With no objective tracker in this harness, UI/Tracker.lua prints that its section cannot attach. That line is
-- not this spec's subject, so the record starts empty for the checks below.
printed = {}
-- The zone's corner on the world map: a frame of ours, never one of the map's overlay frames or data providers.
check(#onMapLoaded == 1, "the corner overlay waits for the world map to load")
onMapLoaded[1]()
local overlay = Kit.Made("LegacyForeverZoneOverlayTemplate")[1]
check(overlay and overlay:GetParent() == Kit.map, "the corner overlay is a frame of ours on the map")
local color = {
	GetRGB = function()
		return 1, 1, 1
	end,
	WrapTextInColorCode = function(_, text)
		return text
	end,
}
NORMAL_FONT_COLOR, GREEN_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GRAY_FONT_COLOR = color, color, color, color
overlay:Hide()
local errorsBefore = #errors
Kit.Tick()
check(overlay.shown and overlay.Title.text:find("Elwynn Forest", 1, true), "opening the map fills in its corner")
Kit.mapID = 200
Kit.Tick()
check(not overlay.shown, "turning to a map with nothing to count hides the corner")
Kit.mapID = 100
Kit.Tick()
check(overlay.shown, "turning back shows it again")
check(#errors == errorsBefore, "the corner draws without an error")

zoneTracker:OnBlockHeaderClick({ id = 100 }, "LeftButton")
check(openedMap == 100, "a click on the zone's tracker header asks the game to open its map")
local API = LegacyForever.API
check(API.version == 2 and API.minor == 1, "version 2 drops the leaderboard, and minor 1 adds the map pin holds")
local held = {}
ns.HoldMapPins = function(owner, hold)
	held[owner] = hold
end
check(API.SuspendMapPins("one") == true and held.one == true, "a hold is passed to the map")
check(API.ResumeMapPins("one") == true and held.one == false, "and so is its release")
for _, owner in ipairs({ "", 7 }) do
	local ok, reason = API.SuspendMapPins(owner)
	check(ok == false and reason == "invalid", "an owner that is not a non-empty string is refused")
end
check(type(ForeverCore.APIKit.Hub) == "function", "the API is built on the shared API kit")
local listed
for _, entry in ipairs(ForeverCore.APIKit.Addons()) do
	if entry.name == "LegacyForever" then
		listed = entry
	end
end
check(listed ~= nil and listed.api == API, "Addons() lists this addon and hands back its own table")
check(listed and listed.version == API.version and listed.minor == API.minor, "with the API's own version and minor")
check(API.Leaderboard == nil, "the leaderboard member is gone")
local guid = UnitGUID("player")
ns.SavedTable("flightPaths")[guid] = { known = { [10] = true, [11] = false }, continents = {}, observedAt = time() }
local activity = API.Stats()
check(#activity == 1 and activity[1].metric == "flight_path_known", "one known node row")
check(activity[1].subject == "10" and activity[1].value == 1, "node is the metric subject")
check(activity[1].eventUnix == 123 and activity[1].addon == "LegacyForever", "row metadata")
activity[1].value = 90
check(API.Stats()[1].value == 1, "stats return a fresh table")

local function Category(summary, key)
	for _, category in ipairs(summary.categories) do
		if category.key == key then
			return category
		end
	end
end

-- The zone summary: one area of two, the wing's state unknown, so pending and outside the total.
local summary = assert(API.ZoneSummary(100))
check(summary.map == 100 and summary.name == "Elwynn Forest", "the summary names its map")
check(summary.done == 1 and summary.total == 2 and summary.pending == 1, "a pending wing stays outside the total")
check(not summary.complete and summary.questsStatus == "disabled", "incomplete, quests not counted by default")
local areas, dungeons = Category(summary, "areas"), Category(summary, "dungeons")
check(areas.scope == "character" and areas.done == 1 and areas.total == 2, "areas are this character's")
check(dungeons.scope == "account" and dungeons.total == 0 and dungeons.pending == 1, "a wing is account-wide")
check(not dungeons.complete, "an all-pending category never claims complete")
check(not Category(summary, "taxis") and not Category(summary, "quests"), "empty and uncounted categories are left out")

-- Fresh copies: changing a result changes nothing the next call returns.
summary.categories[1].done, summary.done, summary.categories = 99, 99, nil
local again = assert(API.ZoneSummary(100))
check(again.done == 1 and Category(again, "areas").done == 1, "a summary is a detached copy")

-- Errors: bad input, no data, the player not known yet.
check(select(2, API.ZoneSummary("100")) == "invalid", "a string map is invalid")
check(select(2, API.ZoneSummary(100.5)) == "invalid", "a fractional map is invalid")
check(select(2, API.ZoneSummary(0 / 0)) == "invalid", "NaN is invalid")
check(select(2, API.ZoneSummary(999)) == "none", "a map without data answers none")
faction = nil
check(select(2, API.ZoneSummary(100)) == "loading", "no faction yet is loading")
check(select(2, API.ZoneSummary(nil)) == "loading", "the current zone is loading too")
local noTargets, noTargetsReason = API.Targets(100, 5)
check(noTargets == nil and noTargetsReason == "loading", "targets are loading before the player exists")
faction = "Alliance"

-- No map: the zone the player is in, or nothing to answer on a continent.
local here = assert(API.ZoneSummary(nil))
check(here.map == 100 and here.name == "Elwynn Forest", "a summary with no map reads the player's zone")
check(#assert(API.Targets(nil)) == 2, "and its targets, with the limit left out as well")
check(select(2, API.Targets(nil, "5")) == "invalid", "an explicit bad limit is still invalid")
currentZone = nil
local noZone, noZoneReason = API.ZoneSummary(nil)
check(noZone == nil and noZoneReason == "none", "a continent has no summary to answer")
local noZoneTargets, noZoneTargetsReason = API.Targets(nil)
check(noZoneTargets == nil and noZoneTargetsReason == "none", "and no targets either")
currentZone = 100

-- What counts: areas off leaves them out; with nothing counted, nothing is complete.
settings.count_areas = false
summary = assert(API.ZoneSummary(100))
check(not Category(summary, "areas") and summary.total == 0, "an uncounted category is left out")
criteria[900] = { { completed = true } }
summary = assert(API.ZoneSummary(100))
check(summary.complete and Category(summary, "dungeons").complete, "the counted wing done is complete")
settings.count_dungeons = false
summary = assert(API.ZoneSummary(100))
check(#summary.categories == 0 and not summary.complete, "an all-disabled summary is never complete")
local empty = assert(API.ZoneSummary(200))
check(#empty.categories == 0 and empty.total == 0 and not empty.complete, "an empty zone is never complete")
settings.count_areas, settings.count_dungeons, criteria[900] = nil, nil, nil

-- Quests: counted without QuestieDB is missing; a cold QuestieDB reads as loading without scanning.
settings.count_quests = true
summary = assert(API.ZoneSummary(100))
check(summary.questsStatus == "missing" and not Category(summary, "quests"), "no QuestieDB, no quests")
check(
	ns.Completion.QuestsStatusText():find("QuestieDB", 1, true) ~= nil,
	"the missing line names QuestieDB, where the quests come from"
)
GetLibQuestieDB = function()
	return {}
end
assert(loadfile("Integrations/Quests.lua"))("LegacyForever", ns)
check(assert(API.ZoneSummary(100)).questsStatus == "unsupported", "an unfit QuestieDB is unsupported")
check(
	ns.Completion.QuestsStatusText():find("QuestieDB", 1, true) ~= nil,
	"and the unsupported line names QuestieDB too"
)
InstallQuestieDB()
local fired = 0
local unsubscribe = API.Subscribe(function()
	fired = fired + 1
end)
summary = assert(API.ZoneSummary(100))
local quests = Category(summary, "quests")
check(summary.questsStatus == "loading" and scans == 0, "a cold QuestieDB is loading, with no scan in the read")
check(quests and quests.total == 0 and quests.pending == 1 and not quests.complete, "loading quests are pending")
API.ZoneSummary(100)
check(#timers == 1, "one build is scheduled however often the API reads")
RunTimers()
check(scans == 1 and fired == 0, "the build runs on the next frame; the callback waits one more")
RunTimers()
check(scans == 1 and fired == 1, "the next frame sends the change to subscribers")
summary = assert(API.ZoneSummary(100))
quests = Category(summary, "quests")
check(summary.questsStatus == "ready", "quests are ready once built")
check(quests.scope == "character" and quests.done == 1 and quests.total == 2, "quests count this character's")
-- A synchronous reader (the typed audit) building the index first still queues a dispatch; the kit only calls back
-- when what the API answers changed, and this rebuild answers exactly as the one before it.
local scansBefore = scans
assert(loadfile("Integrations/Quests.lua"))("LegacyForever", ns)
check(assert(API.ZoneSummary(100)).questsStatus == "loading" and #timers == 1, "a fresh index is cold again")
ns.Quests.Zone(100)
check(scans == scansBefore + 1 and assert(API.ZoneSummary(100)).questsStatus == "ready", "another reader built it")
RunTimers()
check(fired == 1 and scans == scansBefore + 1, "the waiter hears nothing when the rebuilt answer is the same")
settings.count_quests = nil

-- Subscribe: a settings change notifies; an erroring subscriber doesn't stop the rest; unsubscribe stops it.
local toggles = {}
local root = {}
function root.CreateTitle() end
function root.CreateButton()
	return root
end
function root.SetTooltip() end
function root.CreateRadio() end
function root.CreateCheckbox(_, label, _, toggle)
	toggles[label] = toggle
	return { SetEnabled = function() end, SetTooltip = function() end }
end
ns.Completion.AddMenu(root)
check(
	type(toggles["Count account quests"]) == "function" and not ns.Saved.Get("accountQuests"),
	"a checkbox with no callback data is captured and account quests stay off by default"
)
local unsubscribeFailing = API.Subscribe(function()
	error("subscriber bug")
end)
toggles[ns.Completion.Icon("areas", 14) .. " " .. ns.L["Areas explored"]]()
check(settings.count_areas == false and fired == 1, "a settings change queues a dispatch, not a call in the event")
RunTimers()
check(fired == 2 and #errors == 1, "every subscriber hears it, and an error does not stop the rest")
unsubscribe()
unsubscribe()
unsubscribeFailing()
ns.Live.Invalidate()
toggles[ns.Completion.Icon("areas", 14) .. " " .. ns.L["Areas explored"]]()
RunTimers()
check(fired == 2 and #errors == 1, "unsubscribing, even twice, stops the callbacks")
local subscribed, subscribeError = pcall(API.Subscribe, "nope")
check(
	not subscribed and subscribeError == "LegacyForever.API.Subscribe: callback must be a function",
	"the kit's own message"
)

-- Subscribe through ForeverCore.APIKit: what changed is named on the next frame, once per burst, and only the
-- subscribers there when the dispatch began hear it.
local bursts, lateCalls, late = {}, 0, nil
local first = API.Subscribe(function(changes)
	bursts[#bursts + 1] = changes
	if not late then
		late = API.Subscribe(function(nextChanges)
			lateCalls = lateCalls + 1
			bursts[#bursts + 1] = nextChanges
		end)
	end
end)
RunTimers()
check(#bursts == 0, "the first subscriber starts from what the API answers now, so it hears nothing yet")
criteria[10][1].completed = true
local idle = PendingDispatches()
ns.Live.Invalidate()
ns.Live.Invalidate()
check(
	PendingDispatches() == idle + 1 and #bursts == 0,
	"two changes in one frame queue one dispatch and send nothing yet"
)
RunTimers()
check(#bursts == 1 and bursts[1].targets == true, "the frame after the burst sends one call, naming the targets")
check(bursts[1].progress == true, "every notice names progress")
check(bursts[1].summary == nil and bursts[1].zone == nil, "and not the channels that did not change")
check(lateCalls == 0, "a subscriber added by the callback waits for the next burst")
toggles[ns.Completion.Icon("areas", 14) .. " " .. ns.L["Areas explored"]]()
RunTimers()
check(bursts[#bursts].summary == true and bursts[#bursts].zone == nil, "the next burst names the summary")
check(lateCalls == 1, "and reaches the subscriber added during the last one")
-- A notice that changes nothing in the player's zone (progress elsewhere) still reaches callers, as progress alone.
ns.Live.Invalidate()
RunTimers()
check(lateCalls == 2 and bursts[#bursts].progress == true, "a change outside the player's zone still notifies")
check(bursts[#bursts].summary == nil and bursts[#bursts].targets == nil, "naming progress alone")
currentZone = 200
ns.Live.Invalidate()
RunTimers()
check(lateCalls == 3 and bursts[#bursts].zone == true, "walking to another zone names every channel it moved")
check(bursts[#bursts].summary == true and bursts[#bursts].targets == true, "the summary and targets of the new zone")
first()
first()
late()
currentZone, criteria[10][1].completed, settings.count_areas = 100, false, nil
ns.Live.Invalidate()
RunTimers()
check(#bursts == 7, "an unsubscribed callback takes no part in the next burst")

-- Tracked: a target's key reaches the tracker's own key, and a change of that list names tracked on the next frame.
local tracking = assert(API.Targets(100, 5))
check(API.IsTracked(tracking[1].key) == false, "no target is tracked at first")
check(API.SetTracked("999:999", true) == false, "an unknown key is refused")
check(API.SetTracked(tracking[1].key, "yes") == false, "a non-boolean tracked is refused")
check(API.SetTracked(tracking[1].key, true) == true, "a target's key starts tracking its challenge")
check(LegacyForeverDB.tracked[1] == "10:100", "the API converts its key to the tracker's zone share")
check(API.IsTracked(tracking[1].key) == true, "IsTracked answers the same key")
check(API.IsTracked(tracking[2].key) == false, "another challenge is its own entry")
check(API.SetTracked(tracking[1].key, true) == false, "asking for the state the list holds changes nothing")
check(API.SetTracked(tracking[1].key, false) == true, "untracking changes the list")
check(API.IsTracked(tracking[1].key) == false, "and IsTracked follows")
local unknownTracked, unknownReason = API.IsTracked("nonsense")
check(unknownTracked == nil and unknownReason == "invalid", "a key no target has is invalid")
faction = nil
local loadingTracked, loadingReason = API.IsTracked(tracking[1].key)
check(loadingTracked == nil and loadingReason == "loading", "tracked reads wait for the player")
local loadingSet, loadingSetReason = API.SetTracked(tracking[1].key, true)
check(loadingSet == nil and loadingSetReason == "loading", "and so do writes")
faction = "Alliance"

-- A tracking change from the API and from the player's own map menu both reach subscribers, once, on the next frame.
local trackingBursts = {}
local stopHearing = API.Subscribe(function(changes)
	trackingBursts[#trackingBursts + 1] = changes
end)
RunTimers()
check(#trackingBursts == 0, "the tracking subscriber starts from what the list answers now")
check(API.SetTracked(tracking[1].key, true) == true, "the API tracks a target")
check(#trackingBursts == 0, "the change waits for the next frame")
RunTimers()
check(#trackingBursts == 1 and trackingBursts[1].tracked == true, "the next frame names tracked once")
check(trackingBursts[1].progress == nil and trackingBursts[1].targets == nil, "and only what changed")
ns.Tracker.Toggle("20:100")
RunTimers()
check(#trackingBursts == 2 and trackingBursts[2].tracked == true, "the player's own toggle is named too")
stopHearing()
check(API.SetTracked(tracking[1].key, false) == true, "the list keeps changing after the subscriber leaves")
RunTimers()
check(#trackingBursts == 2, "and an unsubscribed callback hears nothing")
ns.Tracker.Toggle("20:100")

-- Targets: unfinished, known to the game and visible only; done, unknown and finished challenges are left out.
local targets = assert(API.Targets(100, 5))
check(#targets == 2, "two unfinished objectives")
check(targets[1].text == "Explore North" and targets[1].kind == "explore", "in the data's order")
check(targets[1].achievementID == 10 and targets[1].criteriaID == 1, "a target names its criterion")
check(targets[1].achievementName == "Exploration", "a target names its achievement")
check(targets[1].points == 5, "and carries the points it awards")
check(targets[2].achievementName == "Slaying" and targets[2].points == nil, "points the game has none of are left out")
check(targets[1].place.map == 100 and targets[1].place.x == 0.1 and targets[1].place.y == 0.2, "a located place")
check(targets[1].quantity == nil, "a one-step criterion has no quantity")
check(targets[2].place == nil, "no place without coordinates")
check(targets[2].quantity == 3 and targets[2].required == 10, "counted progress")
check(assert(API.Targets(100, 5))[1].key == targets[1].key, "keys are stable across calls")
targets[1].place.x, targets[1].text = 9, "changed"
check(assert(API.Targets(100, 5))[1].place.x == 0.1 and data.zones[100][1].x == 0.1, "targets are detached copies")
check(#assert(API.Targets(100, 0)) == 1 and #assert(API.Targets(100, 1.7)) == 1, "the limit is clamped up to 1")
check(#assert(API.Targets(100, 99)) == 2, "the limit is clamped to 5")
check(#assert(API.Targets(200, 5)) == 0, "a zone with nothing unfinished known is empty")
check(select(2, API.Targets(999, 5)) == "none", "a map without data answers none")
check(select(2, API.Targets(100, "5")) == "invalid", "a string limit is invalid")

-- Navigate: re-validated, and only a journey or waypoint is success.
check(API.Navigate(100, targets[1].key) == true, "a current key navigates")
check(#waypoints == 1 and waypoints[1].x == 0.1 and waypoints[1].y == 0.2, "through the native waypoint")
local ok, reason = API.Navigate(100, targets[2].key)
check(not ok and reason == "unlocated" and #waypoints == 1, "no coordinates, no waypoint")
ok, reason = API.Navigate(100, "nonsense")
check(not ok and reason == "invalid", "a malformed key is invalid")
ok, reason = API.Navigate(999, targets[1].key)
check(not ok and reason == "invalid", "a map without data is invalid")
canSet = false
ok, reason = API.Navigate(100, targets[1].key)
check(not ok and reason == "unavailable", "a map without waypoints is unavailable")
ShortestPathForever = {
	API = {
		version = 1,
		Navigate = function(...)
			journeys[#journeys + 1] = { ... }
			return false
		end,
	},
}
inCombat = true
ok, reason = API.Navigate(100, targets[1].key)
check(not ok and reason == "combat" and #journeys == 1, "Shortest Path declining in combat is combat")
check(#printed == 0, "chat is never the result")
ShortestPathForever, canSet, inCombat = nil, true, false
criteria[10][1].completed = true
ok, reason = API.Navigate(100, targets[1].key)
check(not ok and reason == "stale" and #waypoints == 1, "a finished objective's key is stale")

-- Art is never stretched: inline icons keep the atlas's shape within 2% in whole pixels.
local function Shape(markup)
	local height, width = markup:match(":(%d+):(%d+)|a$")
	return tonumber(width), tonumber(height)
end
for _, size in ipairs({ 12, 14 }) do
	local width, height = Shape(ns.Completion.Icon("legacy", size))
	check(height <= size and height >= size - 2, "the Legacy shield stays about " .. size .. " tall")
	check(math.abs(width / height / (50 / 73) - 1) <= 0.025, "the Legacy shield keeps its 50 by 73 shape")
end
check(ns.Completion.Icon("areas", 14) == "|A:islands-queue-prop-compass:14:14|a", "a near-square compass")
check(ns.Completion.Icon("taxis", 12) == "|A:taxinode_neutral:12:12|a", "a square atlas fills the square")
check(ns.Completion.Icon("dungeons", 12) == "|A:Dungeon:12:12|a", "the map's dungeon entrance pin is square")

-- Every draw path on a cold index: the tracker's section, a badge's tooltip (which reads its continent), the map's
-- corner and badges. None builds the index during the draw; quests draw as pending, and one build is scheduled for
-- the next frame.
local drawn = {}
-- A frame, font string, block or tooltip that takes any call and keeps the text it is given.
local function Stub()
	return setmetatable({}, {
		__index = function(stub, method)
			local fn = function(_, ...)
				for index = 1, select("#", ...) do
					local value = (select(index, ...))
					if type(value) == "string" then
						drawn[#drawn + 1] = value
					end
				end
				return Stub()
			end
			rawset(stub, method, fn)
			return fn
		end,
	})
end
local function Color()
	return {
		r = 1,
		g = 1,
		b = 1,
		GetRGB = function()
			return 1, 1, 1
		end,
		WrapTextInColorCode = function(_, text)
			return text
		end,
	}
end
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GREEN_FONT_COLOR, GRAY_FONT_COLOR = Color(), Color(), Color(), Color()
local function Line(_, text)
	drawn[#drawn + 1] = text
end
GameTooltip_AddBlankLineToTooltip, GameTooltip_AddHighlightLine, GameTooltip_AddNormalLine = Line, Line, Line
settings.tracker, settings.count_quests = true, true
assert(loadfile("Integrations/Quests.lua"))("LegacyForever", ns)
local scansCold = scans
check(ns.Quests.Cold(), "a fresh index is cold")
local module = Stub()
module.Header = {
	Progress = {
		SetPercent = function() end,
		Bar = { SetValue = function() end, Label = { SetText = function() end } },
	},
}
zoneTracker.LayoutContents(module)
ns.Completion.AddSummary(Stub(), 100)
local corner = assert(ns.ZoneCompletion.Of(100))
local badges = assert(ns.ZoneCompletion.Continent(1))
check(scans == scansCold and #timers == 1, "no draw builds a cold index; one build is scheduled")
check(corner.quests.total == 0 and corner.quests.pending == 1, "the tracker and badge draw quests as pending")
check(badges.zones == 1 and badges.complete == 0, "the continent counts the zone, not complete while its quests load")
local text = table.concat(drawn, "\n")
check(text:find("Elwynn Forest", 1, true) and text:find("?", 1, true), "the tracker and tooltip draw quests as ?")
RunTimers()
check(scans == scansCold + 1 and not ns.Quests.Cold(), "the next frame builds the index once")
check(assert(ns.ZoneCompletion.Of(100)).quests.total == 2, "and the next draw counts the zone's quests")
settings.tracker, settings.count_quests = nil, nil

-- The zone completion tooltip counts what is left in the zone and suggests no other addon.
local agf = "missing"
C_AddOns = {
	IsAddOnLoaded = function(folder)
		return folder == "AdventureGuideForever" and agf == "on"
	end,
	DoesAddOnExist = function(folder)
		return folder ~= "AdventureGuideForever" or agf ~= "missing"
	end,
}
WHITE_FONT_COLOR = Color()
GameTooltip_SetTitle, GameTooltip_AddColoredLine, GameTooltip_AddInstructionLine = Line, Line, Line
GameTooltip_AddDisabledLine = Line
GameTooltip = {
	SetOwner = function() end,
	AddDoubleLine = Line,
	Show = function() end,
}
local AGF_LINE = "Adventure Guide Forever routes the quests left in this zone."
local function ZoneTooltip(source)
	drawn = {}
	if source == "corner" then
		LegacyForeverZoneOverlayMixin.OnEnter(overlay)
	else
		zoneTracker:OnBlockHeaderEnter({ id = 100 })
	end
	local found = 0
	for _, line in ipairs(drawn) do
		if line == AGF_LINE then
			found = found + 1
		end
	end
	return found
end
check(ZoneTooltip("corner") == 0, "the map corner never suggests another Forever addon, even with it missing")
check(ZoneTooltip() == 0, "the tracker never suggests another Forever addon, even with it missing")

print(("api_spec: %d checks passed"):format(checks))
