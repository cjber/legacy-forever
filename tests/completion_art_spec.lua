-- Run from the repository root: luajit tests/completion_art_spec.lua
-- UI/Completion.lua draws the zone's completion in the objective tracker with the tracker's own progress bar
-- (ObjectiveTrackerProgressBarTemplate's caps, fill, blue and centred percent) and one family of world map icons.
-- The world map corner draws its progress with the client's stat-bar art, and the continent badges keep their tooltip.
local checks = 0
local function check(condition, label)
	checks = checks + 1
	assert(condition, label)
end

-- Every frame, texture and font string this spec makes records what the addon sets on it.
local function Texture()
	local texture = { points = {} }
	function texture:SetAtlas(atlas, native)
		self.atlas, self.native = atlas, native
	end
	function texture:SetPoint(...)
		self.points[#self.points + 1] = { ... }
	end
	function texture:SetAllPoints()
		self.allPoints = true
	end
	function texture:SetColorTexture(...)
		self.color = { ... }
	end
	return texture
end

local function FontString(height)
	local fontString = { points = {}, height = height, width = 100 }
	function fontString:SetPoint(...)
		self.points[#self.points + 1] = { ... }
	end
	function fontString:ClearAllPoints()
		self.points = {}
	end
	function fontString:SetText(text)
		self.text = text
	end
	function fontString:GetStringHeight()
		return self.height
	end
	function fontString:GetStringWidth()
		return self.width
	end
	function fontString:SetShown(shown)
		self.shown = shown
	end
	return fontString
end

local function Frame(kind, name, parent)
	local frame = { kind = kind, name = name, parent = parent, textures = {}, points = {} }
	function frame:CreateTexture(_, layer)
		local texture = Texture()
		texture.layer = layer
		self.textures[#self.textures + 1] = texture
		return texture
	end
	function frame:CreateFontString()
		return FontString(12)
	end
	function frame:SetHeight(height)
		self.height = height
	end
	function frame:SetPoint(...)
		self.points[#self.points + 1] = { ... }
	end
	function frame:ClearAllPoints()
		self.points = {}
	end
	function frame:SetSize(width, height)
		self.width, self.height = width, height
	end
	function frame:GetParent()
		return self.parent
	end
	function frame:SetShown(shown)
		self.shown = shown
	end
	function frame:Show()
		self.shown = true
	end
	function frame:Hide()
		self.shown = false
	end
	function frame:SetStatusBarTexture(texture)
		self.statusBarTexture = texture
	end
	function frame:SetMinMaxValues(low, high)
		self.low, self.high = low, high
	end
	function frame:SetValue(value)
		self.value = value
	end
	function frame:SetStatusBarColor(...)
		self.color = { ... }
	end
	return frame
end

-- The client's ObjectiveTrackerProgressBarTemplate: a frame with the StatusBar and its centred Label, plus the
-- mixin's SetPercent.
local function ProgressBarTemplate()
	local frame = Frame("Frame")
	frame.Bar = Frame("StatusBar", nil, frame)
	frame.Bar.Label = FontString(12)
	function frame.Bar:SetValue(value)
		self.value = value
	end
	function frame:SetPercent(percent)
		self.percent = percent
		self.Bar:SetValue(percent)
		self.Bar.Label:SetText(("%d%%"):format(percent))
	end
	return frame
end

local createdTemplates = {}
CreateFrame = function(kind, name, parent, template)
	if template then
		createdTemplates[#createdTemplates + 1] = template
		local frame = ProgressBarTemplate()
		frame.kind, frame.name, frame.parent = kind, name, parent
		return frame
	end
	return Frame(kind, name, parent)
end

-- The client pieces the file reads while it loads.
DUNGEONS, QUESTS_LABEL = "Dungeons", "Quests"
local function Color(r, g, b)
	return {
		GetRGB = function()
			return r, g, b
		end,
		WrapTextInColorCode = function(_, text)
			return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text)
		end,
	}
end
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR = Color(1, 0.82, 0), Color(1, 1, 1)
GREEN_FONT_COLOR, GRAY_FONT_COLOR = Color(0, 1, 0), Color(0.5, 0.5, 0.5)
C_Map = {
	GetMapInfo = function()
		return { name = "Ashenvale" }
	end,
}
local addonLoaded
EventUtil = {
	ContinueOnAddOnLoaded = function(_, callback)
		-- The collapse restore waits for its event; the bar is drawn before it runs.
		assert(type(callback) == "function")
		addonLoaded = addonLoaded or callback
	end,
}

local zones = { isShown = true, result = {} }
zones.result = {
	percent = 47,
	complete = false,
	total = 4,
	areas = { done = 3, total = 4, complete = false, pending = 0, left = {} },
}

-- The map's canvas and the container it is shown in, as the client sizes them: a 1000 by 700 texture drawn into
-- a 700 by 465 container, so the map opens fitted and centred.
local canvas, container = { width = 1000, height = 700 }, { width = 700, height = 465 }
function canvas:GetWidth()
	return self.width
end
function canvas:GetHeight()
	return self.height
end
function container:GetWidth()
	return self.width
end
function container:GetHeight()
	return self.height
end
local map = { mapID = 5 }
function map:GetMapID()
	return self.mapID
end
function map:GetCanvas()
	return canvas
end
function map:GetCanvasContainer()
	return container
end

-- The zone's own completion data: the area rectangles UI/Map.lua shades, keyed "x:y:width:height" in texture units.
local completion = {
	[5] = { areas = {} },
}
-- A pin per zone, as Model.ZoneObjectives gives them for a placed objective.
local pins = {}
local saved = {}

local trackerModule
local ns = {
	OnFilesLoaded = function(callback)
		addonLoaded = addonLoaded or callback
	end,
	L = setmetatable({}, {
		__index = function(_, key)
			return key
		end,
	}),
	POINTS_ICON = "UI-Legacy-Points-icon-c60",
	Data = { completion = completion },
	Art = {
		Markup = function(atlas, size)
			return ("|A:%s:%d:%d|t"):format(atlas, size, size)
		end,
	},
	Model = {
		COMPLETION_CATEGORIES = { "areas" },
		ZoneObjectives = function(_, uiMapID)
			local groups = {}
			for _, pin in ipairs(pins[uiMapID] or {}) do
				groups[#groups + 1] = {
					objectives = { { entry = { kind = "kill", x = pin.x, y = pin.y } } },
				}
			end
			return groups
		end,
	},
	ZoneCompletion = {
		IsShown = function()
			return zones.isShown
		end,
		IsCounted = function()
			return true
		end,
		Of = function()
			return zones.result
		end,
		Corner = function()
			return { point = "TOPLEFT", x = 44, y = -18 }
		end,
		OnChange = function() end,
		OnComplete = function() end,
	},
	Saved = {
		Get = function(key)
			return saved[key] == true
		end,
		Set = function(key, value)
			saved[key] = value
		end,
	},
	Tracker = {
		AddModule = function(name, mixin, uiOrder)
			trackerModule = Frame("Frame", name)
			for key, value in pairs(mixin) do
				trackerModule[key] = value
			end
			trackerModule.uiOrder = uiOrder
			trackerModule.Header = Frame("Frame", name .. "Header")
			trackerModule.Header.MinimizeButton = {}
			function trackerModule:SetHeader() end
			function trackerModule:SetCollapsed(collapsed)
				self.collapsed = collapsed
			end
			function trackerModule:IsCollapsed()
				return self.collapsed
			end
			function trackerModule:MarkDirty() end
			return trackerModule
		end,
	},
}
ForeverCore = {
	TrackerLine = {
		SetHeaderTooltip = function(module)
			module.OnBlockHeaderEnter = function() end
		end,
	},
	OpenMap = function() end,
	ContextMenu = function() end,
}
ns.core = { MapCanvas = {} }
ns.Live = { Visible = function() end, Criteria = function() end }
local alerts = {
	AddAlert = function() end,
}
AlertFrame = {
	AddQueuedAlertFrameSubSystem = function()
		return alerts
	end,
}
-- The tooltip the corner's hover shows.
local tooltip = {}
GameTooltip = {
	SetOwner = function(_, owner)
		tooltip.owner = owner
	end,
	GetOwner = function()
		return tooltip.owner
	end,
	AddDoubleLine = function() end,
	Show = function()
		tooltip.shown = true
	end,
	Hide = function()
		tooltip.shown, tooltip.owner = false, nil
	end,
}
GameTooltip_SetTitle, GameTooltip_AddInstructionLine, GameTooltip_AddDisabledLine =
	function() end, function() end, function() end
GameTooltip_AddColoredLine = function() end
WHITE_FONT_COLOR = Color(1, 1, 1)

hooksecurefunc = function(object, method, callback) -- luacheck: ignore 121
	local original = object[method]
	object[method] = function(self, ...)
		original(self, ...)
		callback(self, ...)
	end
end

assert(loadfile("UI/Completion.lua"))("LegacyForever", ns)

--[[ The tracker section's bar: the objective tracker's own, under the header band ]]

check(trackerModule ~= nil, "the zone section is built")
check(
	trackerModule.uiOrder == -5,
	"the section takes the next free family slot, ahead of Adventure Guide's -4, so a full tracker cannot starve it"
)
local progress = trackerModule.Header.Progress
check(progress ~= nil, "the section header holds a progress bar")
do
	local collapsed = arg[1] ~= "expanded"
	saved.trackerCollapsed = collapsed
	addonLoaded()
	check(trackerModule:IsCollapsed() == collapsed, "saved section collapse state is restored")
	check(progress.shown == not collapsed, "saved collapse controls the header progress bar")
	trackerModule:SetCollapsed(not collapsed)
	check(progress.shown == collapsed, "toggling collapse updates the header progress bar")
	check(saved.trackerCollapsed == not collapsed, "toggling collapse saves the new state")
	trackerModule:SetCollapsed(collapsed)
	check(progress.shown == not collapsed, "repeated collapse toggles restore bar visibility")
end
check(createdTemplates[1] == "ObjectiveTrackerProgressBarTemplate", "the bar inherits the tracker's own template")
check(progress.height == 15, "the bar keeps the tracker's 15-unit fill")
check(progress.Bar.points[1][1] == "TOPLEFT" and progress.Bar.points[1][4] == 3, "the fill starts inside the caps")
check(progress.Bar.points[2][1] == "BOTTOMRIGHT" and progress.Bar.points[2][4] == -3, "the fill ends inside the caps")
check(
	progress.points[1][1] == "TOPLEFT" and progress.points[1][2] == trackerModule.Header and progress.points[1][5] == -7,
	"the bar sits 7 under the header band"
)
check(progress.points[2][1] == "TOPRIGHT" and progress.points[2][4] == 0, "the caps span the section's width")
check(trackerModule.fromHeaderOffsetY == -(7 + 15 + 3.5 + 6), "the section starts its first line below bar and counts")

-- Drawing fills the bar and puts the percent in the tracker bar's own centred Label.
trackerModule.GetBlock = function()
	return {
		SetHeader = function() end,
		AddObjective = function() end,
	}
end
trackerModule.LayoutBlock = function()
	return true
end
ns.Live.CurrentZone = function()
	return 5
end
trackerModule:LayoutContents()
check(progress.percent == 47 and progress.Bar.value == 47, "the bar fills to the zone's percent")
check(progress.Bar.Label.text == "47%", "the percent reads centred in the bar")
zones.result.percent = nil
trackerModule:LayoutContents()
check(progress.Bar.value == 0 and progress.Bar.Label.text:find("?", 1, true), "no percent yet reads as a question mark")

-- The hide-at-100% switch drops the finished zone's section; a zone with work left keeps it either way.
local layouts = 0
trackerModule.GetBlock = function()
	return {
		SetHeader = function() end,
		AddObjective = function() end,
	}
end
trackerModule.LayoutBlock = function()
	layouts = layouts + 1
	return true
end
local beforeHide = zones.result
zones.result = {
	percent = 100,
	complete = true,
	total = 1,
	areas = { done = 1, total = 1, complete = true, pending = 0, left = {} },
}
saved.trackerHideComplete = false
trackerModule:LayoutContents()
check(layouts == 1, "a complete zone still lays out its section with the switch off")
saved.trackerHideComplete = true
trackerModule:LayoutContents()
check(layouts == 1, "a complete zone lays out no section with the switch on")
zones.result.complete = false
trackerModule:LayoutContents()
check(layouts == 2, "a zone with something left lays out its section with the switch on")
zones.result = beforeHide

--[[ One family of world map icons, at native aspect ]]

local function Atlas(key, size)
	local markup = ns.Completion.Icon(key, size)
	return markup:match("|A:([^:]+):")
end
check(Atlas("dungeons", 14) == "Dungeon", "dungeons wear the map's dungeon entrance pin")
check(Atlas("taxis", 14) == "taxinode_neutral", "flight paths wear the map's neutral flight node")
check(Atlas("quests", 14) == "QuestNormal", "quests wear the map's quest giver")
check(Atlas("raids", 14) == "Raid", "raids wear the map's raid entrance pin")
check(Atlas("legacy", 14) == ns.POINTS_ICON, "Legacy objectives keep the shield, which no pin replaces")
check(Atlas("areas", 14) == "islands-queue-prop-compass", "areas keep the compass, which no pin replaces")
local reputation = ns.Completion.Icon("reputations", 14)
check(reputation:find("Achievement_Reputation_01", 1, true), "reputations keep the handshake icon")

--[[ The map corner: the zone's completion in its original look, at the corner the map gives it ]]

local overlay = Frame("Button", "LegacyForeverZoneOverlayTemplate")
overlay.Title, overlay.Counts = FontString(17), FontString(12)
overlay.GetParent = function()
	return map
end
for key, value in pairs(LegacyForeverZoneOverlayMixin) do
	overlay[key] = value
end

LegacyForeverZoneOverlayMixin.OnLoad(overlay)
local cornerBar = overlay.Progress
check(cornerBar.kind == "StatusBar", "the corner holds a progress bar")
check(cornerBar.height == 4, "the bar is the stat bar's 4-unit height")
check(cornerBar.statusBarTexture == "common-stat-bar-white", "the bar fills with the client's stat-bar art")
check(cornerBar.low == 0 and cornerBar.high == 100, "the line counts percent")
local trough = cornerBar.textures[1]
check(trough.atlas == "common-stat-bar-BG", "the client's stat-bar trough sits behind the fill")
check(trough.layer == "BACKGROUND", "the trough draws under the fill")
check(
	trough.points[1][1] == "TOPLEFT"
		and trough.points[1][2] == -2
		and trough.points[1][3] == 1
		and trough.points[2][1] == "BOTTOMRIGHT"
		and trough.points[2][2] == 2
		and trough.points[2][3] == -1,
	"the trough rims the bar by 2 at the sides and 1 above and below, as the gallery mock draws it"
)
check(
	cornerBar.points[1][1] == "TOPLEFT" and cornerBar.points[1][2] == overlay.Title and cornerBar.points[1][5] == -4,
	"the line sits 4 under the title"
)
check(cornerBar.points[2][1] == "RIGHT", "the line spans the corner's width")

zones.result.percent, zones.result.complete = 47, false
LegacyForeverZoneOverlayMixin.Refresh(overlay)
check(overlay.Title.text == "Ashenvale  47%", "the title names the zone and its percent")
check(cornerBar.value == 47, "the line fills to the percent")
check(cornerBar.color[1] == 1 and cornerBar.color[2] == 0.82, "an unfinished zone keeps the gold")
check(overlay.Counts.text:find("3/4", 1, true), "the counts row reads under the line")
check(overlay.width == 140 and overlay.height == 17 + 4 + 4 + 6 + 12, "the corner sizes to its text")
check(
	overlay.points[1][1] == "TOPLEFT"
		and overlay.points[1][2] == container
		and overlay.points[1][3] == "TOPLEFT"
		and overlay.points[1][4] == 44
		and overlay.points[1][5] == -18,
	"the box sits at the corner the placement gives it"
)
check(overlay.shown, "the corner shows with a zone to draw")

LegacyForeverZoneOverlayMixin.OnClick(overlay)
check(saved.mapCollapsed == true and overlay.Counts.shown == false, "a click collapses it and keeps the counts hidden")
check(overlay.height == 17 + 4 + 4, "collapsed, the corner is its title and line")
check(cornerBar.value == 47, "the line stays filled when collapsed")
check(tooltip.owner == overlay and tooltip.shown, "its hover shows the tooltip")
LegacyForeverZoneOverlayMixin.OnClick(overlay)
check(saved.mapCollapsed == false and overlay.Counts.shown ~= false, "a second click expands it again")

zones.result.complete = true
LegacyForeverZoneOverlayMixin.Refresh(overlay)
check(cornerBar.color[1] == 0 and cornerBar.color[2] == 1, "a finished zone fills green")
zones.result.complete = false

-- Closing the map hides the overlay without an OnLeave.
LegacyForeverZoneOverlayMixin.OnEnter(overlay)
LegacyForeverZoneOverlayMixin.OnHide(overlay)
check(tooltip.owner == nil and not tooltip.shown, "closing the map hides the corner's tooltip")

--[[ The look's own pieces: the shade and the corner's template ]]

local function Read(path)
	local file = assert(io.open(path, "rb"), path)
	local text = file:read("*a")
	file:close()
	return text
end

local source = Read("UI/Completion.lua")
check(source:find("LegacyForeverZoneOverlayMixin", 1, true) ~= nil, "the corner overlay is back")
check(source:find("mapCollapsed", 1, true) ~= nil, "its collapse state is back")
check(source:find("common-stat-bar-white", 1, true) ~= nil, "the corner bar is the client stat-bar art")
local xml = Read("UI/Completion.xml")
check(xml:find("media\\Shade", 1, true) ~= nil, "the corner's XML paints the shade")
check(xml:find('alpha="0.6"', 1, true) ~= nil, "the shade keeps its 0.6 alpha")
check(xml:find('inherits="GameFontNormalLarge"', 1, true) ~= nil, "the title keeps GameFontNormalLarge")
check(xml:find('inherits="GameFontHighlight"', 1, true) ~= nil, "the counts keep GameFontHighlight")
local shade = assert(io.open("media/Shade.tga", "rb"))
shade:close()

-- The account switch sits directly after Quests, uses the saved setting, and explains missing support.
ns.Model.COMPLETION_CATEGORIES = { "quests" }
ns.Quests = {
	Status = function()
		return "ready"
	end,
}
local accountAPI = true
ns.Live.AccountQuestsUsable = function()
	return accountAPI
end
local menuRows = {}
local function Description(text, selected, toggle)
	local row = { text = text, selected = selected, toggle = toggle }
	function row:SetEnabled(predicate)
		self.enabled = predicate
	end
	function row:SetTooltip(callback)
		self.tooltip = callback
	end
	function row:CreateCheckbox(label, get, set)
		local child = Description(label, get, set)
		menuRows[#menuRows + 1] = child
		return child
	end
	function row:CreateButton(label)
		return Description(label)
	end
	function row:CreateRadio() end
	function row:CreateTitle() end
	return row
end
ns.Completion.AddMenu(Description("root"))
local account = menuRows[#menuRows]
check(
	menuRows[#menuRows - 1].text:find("quests", 1, true) ~= nil
		or menuRows[#menuRows - 1].text:find("Quests", 1, true) ~= nil,
	"account switch follows Quests"
)
check(account.text == "Count account quests" and not account.selected(), "account switch starts off")
account.toggle()
check(saved.accountQuests and account.selected(), "menu toggles the same saved setting")
check(account.enabled(), "native account API enables the menu switch")
accountAPI = false
check(not account.enabled(), "missing native API disables the menu switch")
check(
	ns.Completion.AccountQuestsStatusText():find("unavailable", 1, true) ~= nil,
	"missing account API explains character-only fallback"
)

print(("completion_art_spec: %d checks passed"):format(checks))
