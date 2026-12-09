-- Run from the repository root: luajit tests/settings_spec.lua
-- ns.Saved is the one owner of the saved switches: a missing key is its default, a saved value always wins, a
-- write lands where old save files keep it, and every write tells the listeners.
local checks = 0
local function check(condition, label)
	checks = checks + 1
	assert(condition, label)
end

SlashCmdList = {}
local TOC = dofile("tests/toc_fields.lua").read("LegacyForever.toc")
C_AddOns = {
	GetAddOnMetadata = function(name, field)
		return name == "LegacyForever" and TOC[field] or nil
	end,
}
local ns = {}
assert(loadfile("Locales/enUS.lua"))("LegacyForever", ns)
-- The client defines the error handler and strtrim ForeverCore reads; these stand-ins keep every error reachable, as
-- BugSack's or the default error frame's would be.
geterrorhandler = function()
	return error
end
seterrorhandler = function() end
strtrim = function(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end
local coreEnv = setmetatable({
	CreateFrame = function()
		return { RegisterEvent = function() end, SetScript = function() end }
	end,
}, { __index = _G })
-- Core's namespace is kept so the shared attach row reads the same host the spec stubs below.
local coreNs = {}
dofile("tests/forever_core.lua").load({
	"Core/SafeCall.lua",
	"Core/Log.lua",
	"Core/OpenMap.lua",
	"Core/OpenSettings.lua",
	"UI/Report.lua",
	"UI/Credits.lua",
	"UI/MapCanvas.lua",
	"UI/SettingsPage.lua",
	"UI/SettingsSections.lua",
	"Expose.lua",
}, coreNs, coreEnv)
ForeverCore = assert(coreEnv.ForeverCore or _G.ForeverCore, "ForeverCore did not publish its global")
assert(loadfile("Core/Core.lua"))("LegacyForever", ns)
assert(loadfile("Core/Saved.lua"))("LegacyForever", ns)
assert(loadfile("Core/Model.lua"))("LegacyForever", ns)
local Saved = ns.Saved
local ZONE_KEYS = { "map", "tracker", "trackerHideComplete", "mapCollapsed", "trackerCollapsed" }
for _, category in ipairs(ns.Model.COMPLETION_CATEGORIES) do
	ZONE_KEYS[#ZONE_KEYS + 1] = "count_" .. category
end

-- A fresh install: no saved variables at all.
LegacyForeverDB = nil
check(Saved.Get("showAreas") == true, "areas are shaded out of the box")
check(Saved.Get("showEntrances") == true, "entrances are pinned out of the box")
check(Saved.Get("whatsNew") == true, "update line on out of the box")
check(Saved.Get("map") == true and Saved.Get("tracker") == false, "on the map, not in the tracker")
check(Saved.Get("trackerHideComplete") == false, "hiding a complete zone waits to be asked")
check(not Saved.Get("mapCollapsed") and not Saved.Get("trackerCollapsed"), "expanded out of the box")
check(Saved.DefaultMapPosition() == "auto", "the box's default is automatic")
check(Saved.MapPosition() == "auto", "the box sits automatically out of the box")
check(LegacyForeverDB.zoneCompletion.position == nil, "reading the position saves nothing")
for _, category in ipairs({ "areas", "dungeons", "raids", "legacy" }) do
	check(Saved.Get("count_" .. category) == true, category .. " count out of the box")
end
for _, category in ipairs({ "taxis", "reputations", "quests" }) do
	check(Saved.Get("count_" .. category) == false, category .. " wait to be ticked")
end
check(Saved.Get("unknown") == false and Saved.Default("unknown") == false, "an undeclared key reads as off")
check(LegacyForeverDB.showAreas == nil, "reading a default saves nothing")
for _, key in ipairs(ZONE_KEYS) do
	check(Saved.Default(key) == Saved.Get(key), key .. " reads as its default")
	check(LegacyForeverDB.zoneCompletion[key] == nil, key .. " is not written by a read")
end

-- A save file from before the defaults were declared: every saved true or false keeps its meaning.
LegacyForeverDB = {
	showAreas = false,
	zoneCompletion = { map = false, tracker = true, mapCollapsed = true, count_areas = false, count_quests = true },
}
check(Saved.Get("showAreas") == false, "a saved off stays off")
check(Saved.Get("map") == false and Saved.Get("tracker") == true, "saved surfaces win")
check(Saved.Get("mapCollapsed") == true and Saved.Get("trackerCollapsed") == false, "saved collapse wins")
check(Saved.Get("count_areas") == false and Saved.Get("count_quests") == true, "saved categories win")
check(Saved.Get("count_raids") == true, "a key the old file lacks is its default")
check(Saved.Default("showAreas") == true and Saved.Default("map") == true, "a saved value leaves the default alone")
LegacyForeverDB.zoneCompletion.position = "topright"
check(Saved.MapPosition() == "topright", "a saved position wins")
LegacyForeverDB.zoneCompletion.position = "sideways"
check(Saved.MapPosition() == "auto", "an unknown saved position reads as automatic")

-- Saved true for a default-on switch is still on.
LegacyForeverDB = { showAreas = true }
check(Saved.Get("showAreas") == true, "a saved on stays on")

-- The addon suggestions and their switches are gone: whatever they saved is dropped on the next read.
LegacyForeverDB = { companions = false, suggestFamily = false, familyDismissed = { x = true }, showAreas = false }
check(Saved.Get("showAreas") == false, "the other saved switches stay")
check(
	LegacyForeverDB.companions == nil
		and LegacyForeverDB.suggestFamily == nil
		and LegacyForeverDB.familyDismissed == nil,
	"the old suggestion switches and dismissals are dropped"
)

-- Writes keep the shape save files already have: four switches at the top, the rest under zoneCompletion
-- by the same keys, beside the data tables and untouched by them.
local tracked = { "a:1" }
LegacyForeverDB = { tracked = tracked, lastVersion = "0.6.0", zoneCompletion = { count_taxis = true } }
for _, key in ipairs({ "showAreas", "showEntrances", "whatsNew" }) do
	Saved.Set(key, false)
	check(LegacyForeverDB[key] == false and Saved.Get(key) == false, key .. " is saved at the top level")
	check(LegacyForeverDB.zoneCompletion[key] == nil, key .. " stays out of zone completion")
end
for _, key in ipairs(ZONE_KEYS) do
	local value = not Saved.Get(key)
	Saved.Set(key, value)
	check(
		LegacyForeverDB.zoneCompletion[key] == value and Saved.Get(key) == value,
		key .. " is saved in zoneCompletion"
	)
	check(LegacyForeverDB[key] == nil, key .. " stays out of the top level")
end
check(LegacyForeverDB.tracked == tracked and ns.SavedTable("tracked") == tracked, "the tracked list is left alone")
check(LegacyForeverDB.lastVersion == "0.6.0", "the remembered version is left alone")
check(Saved.SeenVersion("0.7.0") == "0.6.0" and LegacyForeverDB.lastVersion == "0.7.0", "a new version is remembered")

-- With no saved variables loaded at all, a write makes the table it needs.
LegacyForeverDB = nil
Saved.Set("tracker", true)
check(LegacyForeverDB.zoneCompletion.tracker == true, "a write on an empty save file lands")
LegacyForeverDB = nil
check(Saved.SeenVersion("0.7.0") == nil and LegacyForeverDB.lastVersion == "0.7.0", "a first install has no version")
check(next(ns.SavedTable("flightPaths")) == nil and LegacyForeverDB.flightPaths, "a data table is made on first use")
check(Saved.LegacyTrackerSettings() == nil, "there is no old tracker table to migrate")
LegacyForeverDB.trackerHost = { attached = false, scale = 1.25 }
local legacyTracker = Saved.LegacyTrackerSettings()
check(legacyTracker.attached == false and legacyTracker.scale == 1.25, "the old tracker table is offered as saved")
Saved.ClearLegacyTrackerSettings()
check(Saved.LegacyTrackerSettings() == nil and LegacyForeverDB.trackerHost == nil, "it is offered only once")

-- The change notice: every write tells every listener the key and its new value, after the value is saved,
-- in the order they registered.
LegacyForeverDB = nil
local heard = {}
Saved.OnChange(function(key, value)
	heard[#heard + 1] = ("first %s=%s saved=%s"):format(key, tostring(value), tostring(Saved.Get(key)))
end)
Saved.OnChange(function(key)
	heard[#heard + 1] = "second " .. key
end)
Saved.Set("count_quests", true)
check(
	table.concat(heard, ", ") == "first count_quests=true saved=true, second count_quests",
	"listeners hear a write in order, with the value already saved"
)
Saved.Set("showAreas", false)
Saved.Set("showAreas", false)
check(#heard == 6 and heard[5] == "first showAreas=false saved=false", "a repeated write is told again")
Saved.Get("showAreas")
check(#heard == 6, "a read tells nobody")
Saved.SetMapPosition("topcenter")
check(
	LegacyForeverDB.zoneCompletion.position == "topcenter" and Saved.MapPosition() == "topcenter",
	"a position saves under zoneCompletion"
)
check(
	heard[#heard - 1] == "first position=topcenter saved=topcenter" and heard[#heard] == "second position",
	"and tells the map's listeners once"
)
LegacyForeverDB = nil

-- A bare /lf opens the map's Legacy menu, where the options live, as the compartment entry does.
function strtrim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end
local calls, printed = {}, {}
WorldMapFrame = {
	IsShown = function()
		return calls.map ~= nil
	end,
}
-- C_Map.OpenWorldMap is restricted: asked from addon code, the client refuses it and blames the addon
-- (cjber/adventure-guide-forever#411, cjber/forever-core#333). This stub does the same, so a /lf that went back to
-- it fails here; the client's securecallfunction is how the game lets addon code ask.
local addonTaint = true
local function RawOpenWorldMap(uiMapID)
	assert(not addonTaint, "C_Map.OpenWorldMap called straight from addon code")
	assert(uiMapID == nil, "the menu opens the map where the player is")
	calls.map = (calls.map or 0) + 1
end
C_Map = { OpenWorldMap = RawOpenWorldMap }
securecallfunction = function(fn, ...)
	local outer = addonTaint
	addonTaint = false
	local ok, err = pcall(fn, ...)
	addonTaint = outer
	if not ok then
		error(err, 0)
	end
end
InCombatLockdown = function()
	return false
end
function ns.OpenMapMenu()
	calls.menu = (calls.menu or 0) + 1
end
function ns.Print(text)
	printed[#printed + 1] = text
end
-- A build without the client's securecallfunction opens nothing, so the menu that lives on the map stays closed too.
local securecall = securecallfunction
securecallfunction = nil
SlashCmdList.LEGACYFOREVER("")
check(calls.map == nil and calls.menu == nil and #printed == 0, "a map that cannot open leaves its menu closed")
securecallfunction = securecall
SlashCmdList.LEGACYFOREVER("")
check(calls.map == 1 and calls.menu == 1 and #printed == 0, "a bare /lf opens the map and its menu")
LegacyForever_OnAddonCompartmentClick()
check(calls.map == 1 and calls.menu == 2, "the compartment entry opens the menu on the open map")
SlashCmdList.LEGACYFOREVER("help")
check(#printed == 5 and calls.menu == 2, "/lf help prints the commands")
check(printed[2] == "/lf report - show a report to copy into a bug report", "the help names /lf report")
check(
	printed[3] == "/lf issue - report a bug or request a feature with a ready-made GitHub issue link",
	"the help names /lf issue"
)

-- The Settings page: the same options as subcategories with an index page, every row through
-- RegisterInitializer (CreateCheckbox and layout:AddInitializer would taint the settings search), and every
-- row a proxy onto ns.Saved, so the page and the map menu's own toggles share one value.
local registered, subcategories, opened = {}, {}, {}
local function Category(name)
	return {
		name = name,
		GetID = function()
			return name
		end,
	}
end
local trackerState = { attached = true, locked = false }
local attachmentChanged
local notified = {}
ForeverCore.TrackerHost = {
	GetSettings = function()
		return trackerState
	end,
	SetAttached = function(value)
		trackerState.attached = value
		attachmentChanged()
	end,
	SetLocked = function(value)
		trackerState.locked = value
	end,
	OnAttachmentChanged = function(callback)
		attachmentChanged = callback
	end,
}
coreNs.TrackerHost = ForeverCore.TrackerHost
Settings = {
	-- As ProxySettingMixin: no value of its own, and a set only when the value differs.
	RegisterProxySetting = function(_, variable, varType, name, default, get, set)
		return {
			variable = variable,
			key = (variable:gsub("^LegacyForever_", "")),
			varType = varType,
			name = name,
			default = default,
			GetValue = get,
			SetValue = function(_, value)
				if get() ~= value then
					set(value)
				end
			end,
		}
	end,
	NotifyUpdate = function(variable)
		notified[#notified + 1] = variable
	end,
	VarType = { Boolean = "boolean", String = "string" },
	RegisterVerticalLayoutCategory = function(name)
		check(name == "Legacy Forever", "the category is named after the addon")
		return Category(name)
	end,
	RegisterVerticalLayoutSubcategory = function(_parent, name)
		subcategories[#subcategories + 1] = { category = Category(name) }
		return subcategories[#subcategories].category
	end,
	RegisterCanvasLayoutSubcategory = function(parent, frame, name)
		check(parent.name == "Legacy Forever" and frame.Refresh, "the Forever addons page is the shared panel")
		subcategories[#subcategories + 1] = { category = Category(name), frame = frame }
		return subcategories[#subcategories].category
	end,
	RegisterAddOnSetting = function()
		error("a row that writes the saved table itself; use a proxy onto ns.Saved")
	end,
	CreateCheckbox = function()
		error("addon code inserted a row; use Settings.RegisterInitializer")
	end,
	CreateCheckboxInitializer = function(setting, options, tooltip)
		check(setting.varType == "boolean" and options == nil, "boolean rows only")
		local initializer = { setting = setting, tooltip = tooltip, modify = {}, shown = {} }
		function initializer.AddModifyPredicate(self, predicate)
			self.modify[#self.modify + 1] = predicate
		end
		-- A shown predicate removes the row, which is not how a client without the data greys a switch out.
		function initializer.AddShownPredicate(self, predicate)
			self.shown[#self.shown + 1] = predicate
		end
		return initializer
	end,
	CreateDropdownInitializer = function(setting, options, tooltip)
		check(setting.varType == "string" and options, "string choices only")
		return { setting = setting, options = options, tooltip = tooltip }
	end,
	CreateControlTextContainer = function()
		local container = { data = {} }
		function container:Add(value, label)
			self.data[#self.data + 1] = { value = value, label = label }
		end
		function container:GetData()
			return self.data
		end
		return container
	end,
	RegisterInitializer = function(category, initializer)
		registered[#registered + 1] = { category = category, initializer = initializer }
	end,
	RegisterAddOnCategory = function(category)
		check(category.name == "Legacy Forever", "the category is registered")
	end,
	-- Blizzard's own opener is Lua around a restricted client call, which the client refuses from addon code
	-- (cjber/forever-core#333): the index buttons go through the shared secure opener instead.
	OpenToCategory = function()
		error("Settings.OpenToCategory called straight from addon code")
	end,
}
-- The client's own settings opener, as the secure delegate runs it: refused from addon code, so C_SettingsUtil is
-- reachable only through ForeverCore.OpenSettingsPanel.
C_SettingsUtil = {
	OpenSettingsPanel = function(categoryID)
		assert(not addonTaint, "C_SettingsUtil.OpenSettingsPanel called straight from addon code")
		opened[#opened + 1] = categoryID
	end,
}
function CreateSettingsButtonInitializer(name, text, click, _tooltip, addSearchTags)
	check(text == "Open" and addSearchTags == false, "index buttons stay out of search")
	return { button = true, name = name, click = click }
end
local accountUsable = true
ns.Live = {
	AccountQuestsUsable = function()
		return accountUsable
	end,
}
local questsUsable = true
ns.Completion = {
	AccountQuestsStatusText = function()
		return "account status"
	end,
	Label = function(key)
		return key
	end,
	Positions = function()
		return {
			{ value = "auto", text = "Automatic" },
			{ value = "topleft", text = "Top left" },
			{ value = "topcenter", text = "Top center" },
			{ value = "topright", text = "Top right" },
			{ value = "bottomleft", text = "Bottom left" },
			{ value = "bottomright", text = "Bottom right" },
		}
	end,
	QuestsUsable = function()
		return questsUsable
	end,
	QuestsStatusText = function()
		return "a quest source"
	end,
}
-- Load the tracker with real saved notifications, so both settings and the host hide use its listener.
local trackerRefreshes, trackerSection = 0, nil
local trackerEnv = setmetatable({
	ObjectiveTrackerManager = {},
	ObjectiveTrackerFrame = {
		IsCollapsed = function()
			return false
		end,
	},
	CreateFrame = function()
		trackerSection = {
			SetHeader = function() end,
			MarkDirty = function()
				trackerRefreshes = trackerRefreshes + 1
			end,
		}
		return trackerSection
	end,
	Mixin = function(target, source)
		for key, value in pairs(source) do
			target[key] = value
		end
	end,
}, { __index = _G })
ForeverCore.TrackerHost.Attach = function() end
ns.Live.OnChange = function() end
ns.AfterEvents = function() end
setfenv(assert(loadfile("UI/Tracker.lua")), trackerEnv)("LegacyForever", ns)
assert(loadfile("UI/Settings.lua"))("LegacyForever", ns)
check(LegacyForeverDB == nil or next(LegacyForeverDB.zoneCompletion or {}) == nil, "building the page saves nothing")

-- Every section is a subpage; the index holds one button per subpage, in order.
check(#subcategories == 3, "three subpages: no Updates page")
local names = { "World map", "Objective tracker", "What counts" }
for index, name in ipairs(names) do
	check(subcategories[index].category.name == name, name .. " is a subcategory")
end
local kinds, expectedKinds =
	{}, {
		"button@Legacy Forever",
		"checkbox@World map",
		"checkbox@World map",
		"checkbox@World map",
		"checkbox@World map",
		"dropdown@World map",
		"button@Legacy Forever",
		"checkbox@Objective tracker",
		"checkbox@Objective tracker",
		"checkbox@Objective tracker",
		"checkbox@Objective tracker",
		"checkbox@Objective tracker",
		"button@Legacy Forever",
	}
for _ = 1, 8 do
	expectedKinds[#expectedKinds + 1] = "checkbox@What counts"
end
-- The update switch sits on the index page itself, under the buttons.
expectedKinds[#expectedKinds + 1] = "checkbox@Legacy Forever"
for index, entry in ipairs(registered) do
	local initializer = entry.initializer
	local kind = initializer.button and "button" or initializer.setting.varType == "string" and "dropdown" or "checkbox"
	kinds[index] = kind .. "@" .. entry.category.name
end
check(table.concat(kinds, " ") == table.concat(expectedKinds, " "), table.concat(kinds, " "))

-- Every setting keeps its key and default, and has a variable of its own.
local byKey = {}
for _, entry in ipairs(registered) do
	local setting = entry.initializer.setting
	if setting then
		byKey[setting.key] = setting
	end
end
byKey.showTracker:SetValue(false)
check(trackerRefreshes == 1, "Settings checkbox refreshes the tracker exactly once")
byKey.showTracker:SetValue(true)
check(trackerRefreshes == 2, "Settings checkbox restores the section with one refresh")
trackerSection.trackerShow.set(false)
check(trackerRefreshes == 3 and not Saved.Get("showTracker"), "menu hide refreshes the section exactly once")
byKey.showTracker:SetValue(true)

local expected = {
	showTracker = true,
	trackerAttached = true,
	trackerLocked = false,
	showAreas = true,
	showOutlines = false,
	showEntrances = true,
	map = true,
	position = "auto",
	tracker = false,
	trackerHideComplete = false,
	count_areas = true,
	count_taxis = false,
	count_dungeons = true,
	count_raids = true,
	count_legacy = true,
	count_reputations = false,
	count_quests = false,
	accountQuests = false,
	whatsNew = true,
}
for key, default in pairs(expected) do
	check(byKey[key], key .. " is on the page")
	check(byKey[key].default == default, key .. " keeps its default")
	check(byKey[key].variable == "LegacyForever_" .. key, key .. " has its own setting variable")
end

-- The index buttons open their subpages, and never land in search.
local buttons = {}
for _, entry in ipairs(registered) do
	if entry.initializer.button then
		buttons[entry.initializer.name] = entry.initializer
	end
end
for _, name in ipairs(names) do
	buttons[name].click()
end
check(table.concat(opened, " ") == "World map Objective tracker What counts", "each button opens its subpage")

-- Quests grey out without Questie, as the map menu's box does, and the name and tooltip are translated.
local quests = byKey.count_quests
check(quests.name == "quests", "a category row is named by its label")
local areasRow
for _, entry in ipairs(registered) do
	if entry.initializer.setting == byKey.count_areas then
		areasRow = entry.initializer
	end
end
check(#areasRow.modify == 0, "a row with nothing to gate carries no predicate")
local questsRow
for _, entry in ipairs(registered) do
	if entry.initializer.setting == quests then
		questsRow = entry.initializer
	end
end
check(#questsRow.modify == 1 and #questsRow.shown == 0, "quests grey out, never disappear")
check(questsRow.modify[1](), "quests are usable while Questie is ready")
questsUsable = false
check(not questsRow.modify[1](), "quests grey out without Questie")
check(questsRow.tooltip() == "a quest source", "the quest row explains its status")

-- The tracker row says which section it switches: the Legacy section of tracked challenges is not its to hide.
local trackerRow
for _, entry in ipairs(registered) do
	if entry.initializer.setting == byKey.tracker then
		trackerRow = entry.initializer
	end
end
check(byKey.tracker.name == "Zone completion in the tracker", "the tracker row names zone completion")
check(trackerRow.tooltip:find("Legacy section", 1, true), "and says tracked challenges stay")
local trackerIndex
for index, entry in ipairs(registered) do
	if entry.initializer.setting == byKey.tracker then
		trackerIndex = index
	end
end
check(
	registered[trackerIndex + 1].initializer.setting == byKey.trackerHideComplete,
	"the hide-at-100% switch sits right under the tracker switch"
)

-- A row saves through ns.Saved, so whoever listens for the switch hears a tick on the page exactly as it hears
-- the map menu; a write from elsewhere has the row read its value again.
local before = #heard
check(byKey.map:GetValue() == true and byKey.tracker:GetValue() == false, "a row shows the default while unset")
byKey.map:SetValue(false)
check(LegacyForeverDB.zoneCompletion.map == false, "a row saves where the map menu does")
check(heard[before + 1] == "first map=false saved=false" and #heard == before + 2, "a row tells the listeners once")
check(notified[#notified] == "LegacyForever_map", "and its own row reads the value again")
byKey.count_areas:SetValue(false)
check(heard[#heard] == "second count_areas" and not Saved.Get("count_areas"), "a counted row saves and tells")
Saved.Set("showAreas", false)
check(byKey.showAreas:GetValue() == false, "a toggle elsewhere shows on the row")
check(notified[#notified] == "LegacyForever_showAreas", "a toggle elsewhere has the row read again")

-- The position row under the map switch is a dropdown: Automatic and the five fixed spots, read and saved
-- through ns.Saved like every other row.
local positionRow
for _, entry in ipairs(registered) do
	if entry.initializer.setting == byKey.position then
		positionRow = entry.initializer
	end
end
check(positionRow ~= nil and positionRow.setting.default == "auto", "the position row starts automatic")
local choices = positionRow.options()
check(
	#choices == 6
		and choices[1].value == "auto"
		and choices[3].value == "topcenter"
		and choices[6].value == "bottomright",
	"the row offers automatic and the five fixed spots in order"
)
byKey.position:SetValue("topcenter")
check(
	LegacyForeverDB.zoneCompletion.position == "topcenter" and Saved.MapPosition() == "topcenter",
	"the position row saves where the map menu does"
)
check(
	heard[#heard - 1] == "first position=topcenter saved=topcenter" and heard[#heard] == "second position",
	"and tells the map's listeners once"
)
check(notified[#notified] == "LegacyForever_position", "its own row reads the value again")

-- The entrances row, under the shading on the World map page, says what the menu keeps.
check(registered[4].initializer.setting == byKey.showEntrances, "entrances follow the shading on the map page")
check(byKey.showEntrances.name == "Show dungeon and raid entrances", "the entrances row is named as in the menu")
check(registered[4].initializer.tooltip:find("menu still lists them", 1, true), "and says the menu keeps them")
byKey.showEntrances:SetValue(false)
check(LegacyForeverDB.showEntrances == false and not Saved.Get("showEntrances"), "the entrances row saves")
check(heard[#heard] == "second showEntrances", "and tells the listeners, which redraw the map")

check(byKey.trackerAttached:GetValue() == true, "shared tracker starts attached")
byKey.trackerAttached:SetValue(false)
check(not byKey.trackerAttached:GetValue(), "toggle detaches shared tracker")
check(notified[#notified] == "LegacyForever_trackerAttached", "change notifies proxy")
trackerState.attached = true
attachmentChanged()
check(byKey.trackerAttached:GetValue(), "other addon updates same shared state")

-- Lock starts off, sits under the attach row, and drives the shared host rather than a copy of its own.
check(byKey.trackerLocked:GetValue() == false, "shared tracker starts unlocked")
byKey.trackerLocked:SetValue(true)
check(trackerState.locked == true and byKey.trackerLocked:GetValue(), "locking writes the shared host state")
byKey.trackerLocked:SetValue(false)
check(trackerState.locked == false and not byKey.trackerLocked:GetValue(), "unlocking writes it back")

-- The suggestion switches are gone, so no row carries them.
check(byKey.suggestFamily == nil and byKey.companions == nil, "no addon suggestion switch is a row")

-- The account switch sits under Quests with a label short enough for the column: the page draws a row's name up
-- to 85 px left of its centre and cuts the rest, so "Count account-completed quests" was cut to "Count
-- account-completed qu" and ran into its tick box. Without the client's account API the row greys out like the
-- Quests row, keeping its box and its tooltip's explanation; a shown predicate would take the row away instead.
local accountRow
for _, entry in ipairs(registered) do
	if entry.initializer.setting == byKey.accountQuests then
		accountRow = entry.initializer
	end
end
check(accountRow ~= nil, "the account switch is on the page")
check(byKey.accountQuests.name == "Count account quests", "the account row is named short for the column")
check(#accountRow.modify == 1 and #accountRow.shown == 0, "the account row greys out, never disappears")
check(accountRow.modify[1](), "account switch is available with native API")
accountUsable = false
check(not accountRow.modify[1](), "account switch is disabled without native API")
check(accountRow.tooltip() == "account status", "account fallback is explained")

print(("settings_spec: %d checks passed"):format(checks))
