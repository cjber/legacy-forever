-- Run from the repository root: luajit tests/gamepad_menus_spec.lua
-- Under the gamepad interface a Blizzard menu opened from Legacy's own code takes the gamepad focus under Legacy's
-- taint (#339). Legacy opens none: its menus are ForeverCore's. These are the tracker menus' contracts and the source
-- guard that keeps a Blizzard menu from coming back.
local checks = 0
local function check(condition, label)
	checks = checks + 1
	assert(condition, label)
end
local function noop() end

local function Read(path)
	local file = assert(io.open(path, "rb"), path)
	local text = file:read("*a")
	file:close()
	return text
end

local TOC = dofile("tests/toc_fields.lua").read("LegacyForever.toc")
_G.C_AddOns = {
	GetAddOnMetadata = function(name, field)
		return name == "LegacyForever" and TOC[field] or nil
	end,
}

--[[ Core/Core.lua: no gamepad check of its own is left ]]

_G.SlashCmdList = {}
CreateFrame = function()
	return { SetScript = noop, RegisterEvent = noop }
end
ForeverCore = dofile("tests/forever_core.lua").install(_G, {
	"Core/SafeCall.lua",
	"Core/Log.lua",
	"UI/Report.lua",
	"UI/ContextMenu.lua",
	"UI/Credits.lua",
	"UI/MapCanvas.lua",
	"Expose.lua",
})
ForeverCore.TrackerHost = {
	Attach = function(module, show, contract)
		module.show = show
		module.contract = contract
	end,
	IsAttached = function()
		return true
	end,
}
ForeverCore.TrackerLine = {
	SetHeaderTooltip = function(module)
		module.OnBlockHeaderEnter = noop
	end,
}
ForeverCore.OpenMap = function()
	return true
end
local ns = {}
assert(loadfile("Locales/enUS.lua"))("LegacyForever", ns)
assert(loadfile("Core/Core.lua"))("LegacyForever", ns)
check(ns.GamepadUI == nil, "Legacy keeps no gamepad check: no menu of its own needs one")
check(ns.ContextMenu == nil, "Legacy defines no context menu of its own")

--[[ The Legacy tracker and the zone tracker: their block header right-clicks ]]

local function BaseNamespace()
	return {
		OnFilesLoaded = function() end,
		L = ns.L,
		core = {
			SafeCall = function(_, fn, ...)
				return true, fn(...)
			end,
		},
	}
end

local function Frame(kind, name)
	local frame = { kind = kind, name = name }
	frame.SetHeader = noop
	frame.MarkDirty = noop
	frame.GetContextMenuParent = function(self)
		return self
	end
	return frame
end

local trackerModules = {}
local trackerEnv = setmetatable({
	ObjectiveTrackerFrame = {
		IsCollapsed = function()
			return false
		end,
	},
	ObjectiveTrackerManager = {},
	CreateFrame = function(kind, name)
		local frame = Frame(kind, name)
		if name then
			trackerModules[#trackerModules + 1] = frame
		end
		return frame
	end,
	Mixin = function(target, mixin)
		for key, value in pairs(mixin) do
			target[key] = value
		end
	end,
	C_Timer = { After = noop },
	hooksecurefunc = noop,
}, { __index = _G })
trackerEnv._G = trackerEnv

local trackerNs = BaseNamespace()
trackerNs.AfterEvents = noop
trackerNs.Saved = {
	OnChange = noop,
	LegacyTrackerSettings = function()
		return nil
	end,
	ClearLegacyTrackerSettings = noop,
}
trackerNs.SavedTable = function()
	return {}
end
trackerNs.Model = {
	TrackedChallenge = function()
		return 10
	end,
	TrackedBlocks = function()
		return {}
	end,
}
trackerNs.Live = {
	OnChange = noop,
	Name = function()
		return "Challenge"
	end,
	ShowInLegacyPanel = noop,
	LockPanelEntry = noop,
	Visible = function()
		return {}
	end,
}
setfenv(assert(loadfile("UI/Tracker.lua")), trackerEnv)("LegacyForever", trackerNs)
local legacyTracker = trackerModules[1]
check(legacyTracker ~= nil, "the Legacy tracker section is made")

local function CheckContract(module, title, open, ending, id)
	local slots, callbacks = {}, {}
	local builder = {}
	for _, slot in ipairs({ "Title", "Open", "End" }) do
		builder[slot] = function(_, label, callback)
			slots[#slots + 1] = slot .. ":" .. label
			callbacks[slot] = callback
		end
	end
	module.contract.menu({ kind = "block", id = id, module = module }, builder)
	check(
		table.concat(slots, "|") == "Title:" .. title .. "|Open:" .. open .. (ending and "|End:" .. ending or ""),
		"block menu declares ordered actions"
	)
	if callbacks.End then
		callbacks.End()
	end
	slots = {}
	module.contract.menu({ kind = "section", module = module }, builder)
	check(slots[1]:match("^Title:"), "section menu has a title")
	check(
		type(module.contract.click) == "function" and type(module.contract.clickHint) == "function",
		"click contract is complete"
	)
	check(type(module.show.where) == "string", "hide explains where to restore the section")
end
CheckContract(legacyTracker, "Challenge", "Open in the Legacy panel", "Stop tracking", 10)

local completionModule
local zoneShown = true
local completionEnv = setmetatable({
	C_Map = {
		GetMapInfo = function()
			return { name = "Test map" }
		end,
	},
	DUNGEONS = "Dungeons",
	RAIDS = "Raids",
	QUESTS_LABEL = "Quests",
	CreateFrame = function(kind, name, parent, template)
		local frame = { kind = kind, name = name, parent = parent }
		frame.SetHeight = noop
		frame.SetPoint = noop
		frame.Show = noop
		frame.SetShown = noop
		if template == "ObjectiveTrackerProgressBarTemplate" then
			frame.Bar = { ClearAllPoints = noop, SetPoint = noop }
		end
		return frame
	end,
	EventUtil = { ContinueOnAddOnLoaded = noop },
	AlertFrame = {
		AddQueuedAlertFrameSubSystem = function()
			return { AddAlert = noop }
		end,
	},
}, { __index = _G })
completionEnv._G = completionEnv

local completionNs = BaseNamespace()
completionNs.POINTS_ICON = ns.POINTS_ICON
completionNs.Data = {}
completionNs.Art = {
	Markup = function()
		return ""
	end,
}
completionNs.Model = {
	COMPLETION_CATEGORIES = { "areas" },
	ZoneObjectives = function()
		return {}
	end,
}
completionNs.ZoneCompletion = {
	IsShown = function()
		return true
	end,
	IsCounted = function()
		return true
	end,
	Of = function()
		return {}
	end,
	Corner = function()
		return { point = "TOPLEFT", x = 0, y = 0 }
	end,
	OnChange = noop,
	OnComplete = noop,
}
completionNs.Saved = {
	Get = function()
		return zoneShown
	end,
	Set = function(key, value)
		assert(key == "tracker")
		zoneShown = value
	end,
}
completionNs.Live = {
	Visible = function()
		return {}
	end,
	Criteria = noop,
	CurrentZone = noop,
	ContinentOf = noop,
}
completionNs.Quests = {
	Status = function()
		return "ready"
	end,
}
completionNs.Tracker = {
	AddModule = function(name, mixin, uiOrder, show, contract)
		local module = { name = name, uiOrder = uiOrder, Header = {}, show = show, contract = contract }
		for key, value in pairs(mixin) do
			module[key] = value
		end
		module.GetContextMenuParent = function(self)
			return self
		end
		module.MarkDirty = noop
		module.SetCollapsed = noop
		completionModule = module
		return module
	end,
}
setfenv(assert(loadfile("UI/Completion.lua")), completionEnv)("LegacyForever", completionNs)
check(completionModule ~= nil, "the zone tracker section is made")

CheckContract(completionModule, "Test map", "Open the map", nil, 10)
completionModule.show.set(false)
completionModule.show.set(false)
check(not zoneShown, "hiding twice does not show the zone section")
local accepted, reason = completionModule.contract.click({ kind = "section" }, "LeftButton")
check(
	accepted == false and reason == "The current zone is not known yet.",
	"an unknown zone explains a refused map open"
)

--[[ The source guard: no addon file opens a Blizzard menu directly ]]

local function AddonFiles()
	local files = {}
	for entry in Read("LegacyForever.toc"):gmatch("[^\r\n]+") do
		local path = entry:gsub("\\", "/"):match("^([^#].-%.lua)%s*$")
		if path then
			files[#files + 1] = path
		end
	end
	return files
end

-- A comment is not a call.
local function Code(text)
	return text:gsub("%-%-%[%[.-%]%]", ""):gsub("%-%-[^\n]*", "")
end

local menusOutsideCore = {}
for _, path in ipairs(AddonFiles()) do
	if Code(Read(path)):find("MenuUtil.CreateContextMenu", 1, true) then
		menusOutsideCore[#menusOutsideCore + 1] = path
	end
end
check(#menusOutsideCore == 0, "no addon file opens a context menu directly: " .. table.concat(menusOutsideCore, ", "))
print(("gamepad_menus_spec: %d checks passed"):format(checks))
