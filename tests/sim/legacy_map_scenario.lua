-- luacheck: read globals scenario
-- Core flows: the Legacy button on the world map opens the menu, a switch in it holds across a reload, and ticking
-- "In the objective tracker" puts the zone's completion section in the tracker. Each runs with the gamepad interface
-- off and on.
local ZONE, CONTINENT = 1439, 1414

local function Setup(sim, gamepad)
	sim:loadBlizzard("Blizzard_FrameXML/Mainline/AlertFrames.lua")
	sim:loadBlizzard("Blizzard_FrameXML/Mainline/AlertFrames.xml")
	sim.G.GetCategoryList = function()
		return {}
	end
	sim.gaps["Legacy fixture GetCategoryList"] = true
	sim.world.player.map = ZONE
	sim.world.maps[ZONE] = { name = "Darkshore", parent = CONTINENT, mapType = 3 }
	sim.world.maps[CONTINENT] = { name = "Kalimdor", parent = 947, mapType = 2 }
	dofile("tests/sim/forever_core.lua").install(sim)
	-- The sim sizes a font string with two anchor points from its rect, which can come out negative; the client
	-- answers the text's own height, which is what the tracker's layout arithmetic needs.
	sim.widgets.metas.FontString.__index.GetHeight = function(self)
		return self:GetStringHeight()
	end
	sim.impl["C_MajorFactions.GetCurrentRenownLevel"] = function()
		return 3
	end
	sim:login()
	sim:setGamepad(gamepad)
end

local function MapButton(sim)
	for _, frame in ipairs(sim.widgets.all) do
		local state = sim.widgets.state[frame]
		-- Made by ForeverCore's canvas; the shield is the only 32 by 44 button.
		if state and state.kind == "Button" and frame:GetWidth() == 32 and frame:GetHeight() == 44 then
			return frame
		end
	end
end

local function Row(sim, text)
	local menu = sim.G.ForeverCoreContextMenu
	for _, row in ipairs(menu and menu.rows or {}) do
		if row:IsShown() and row.label:GetText() == text then
			return row
		end
	end
end

-- Opens the menu from the map's button and presses the row; returns its tick as the menu then shows it.
local function Press(sim, text)
	sim:click(assert(MapButton(sim), "the Legacy button is on the map"), "LeftButton")
	sim:click(assert(Row(sim, text), "the menu lists " .. text), "LeftButton")
end

local function Ticked(sim, text)
	sim:click(MapButton(sim), "LeftButton")
	local ticked = assert(Row(sim, text), "the menu lists " .. text).tick:IsShown()
	sim:pressEscape()
	return ticked
end

for _, gamepad in ipairs({ false, true }) do
	local label = gamepad and "gamepad interface on" or "gamepad interface off"

	scenario("a Legacy menu switch holds across a reload (" .. label .. ")", function(sim)
		Setup(sim, gamepad)
		sim:openWorldMap(ZONE)
		assert(MapButton(sim):IsVisible(), "the Legacy button is on the zone map")
		local text = "Show undiscovered areas"
		local before = Ticked(sim, text)
		Press(sim, text)
		assert(Ticked(sim, text) == not before, "the switch flips")
		sim:reload()
		sim:setGamepad(gamepad)
		sim:openWorldMap(ZONE)
		assert(Ticked(sim, text) == not before, "the switch is as the player left it after a reload")
		sim:closeWorldMap()
		sim:expectNoErrors()
	end)

	scenario("ticking In the objective tracker shows the zone section (" .. label .. ")", function(sim)
		Setup(sim, gamepad)
		local G = sim.G
		local tracker = G.ObjectiveTrackerFrame
		tracker:Show()
		tracker:SetPoint("TOPRIGHT", G.UIParent, "TOPRIGHT", 0, 0)
		tracker:SetHeight(300)
		sim:openWorldMap(ZONE)
		local text = "In the objective tracker"
		if Ticked(sim, text) then
			Press(sim, text)
		end
		sim:advance(2)
		assert(not (G.LegacyForeverZoneTracker and G.LegacyForeverZoneTracker:IsShown()), "off: no zone section")
		Press(sim, text)
		sim:advance(2)
		local zone = G.LegacyForeverZoneTracker
		assert(zone and zone:IsShown(), "the zone completion section shows in the tracker")
		assert(zone.Header.Text:GetText() == "Darkshore", "the section header names the zone")
		sim:closeWorldMap()
		sim:expectNoErrors()
	end)
end
