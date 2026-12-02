-- luacheck: read globals scenario
-- Under the gamepad interface a press on the map's Legacy button opens the menu and a press on a row toggles its
-- switch. The menu is ForeverCore's, drawn in frames of ours, so nothing Blizzard builds takes the gamepad focus under
-- the addon's taint: the run fails on any blocked call, and the map's gamepad navigation and close stay secure (#700).
-- The Legacy panel entry stays greyed: a panel addon code opens takes the gamepad focus under its taint.
scenario("a gamepad press opens the Legacy map menu and toggles a switch", function(sim)
	dofile("tests/sim/forever_core.lua").install(sim)
	sim:login()
	-- The panel is unlocked, so only the gamepad interface keeps its entry from opening it.
	sim.impl["C_MajorFactions.GetCurrentRenownLevel"] = function()
		return 3
	end
	sim:setGamepad(true)
	local G = sim.G
	sim:openWorldMap()

	local button
	for _, frame in ipairs(sim.widgets.all) do
		local state = sim.widgets.state[frame]
		-- Made by ForeverCore's canvas, so its creator is the core; the shield is the only 32 by 44 button.
		if state and state.kind == "Button" and frame:GetWidth() == 32 and frame:GetHeight() == 44 then
			button = frame
		end
	end
	assert(button and button:IsVisible(), "the Legacy button is on the map")

	local function Row(text)
		local menu = G.ForeverCoreContextMenu
		for _, row in ipairs(menu and menu.rows or {}) do
			if row:IsShown() and row.label:GetText() == text then
				return row
			end
		end
	end
	local label = "Show undiscovered areas"

	sim:click(button, "LeftButton")
	assert(G.ForeverCoreContextMenu and G.ForeverCoreContextMenu:IsShown(), "a press opens the menu")
	local row = Row(label)
	assert(row, "the menu lists the areas switch")
	local before = row.tick:IsShown()
	sim:click(row, "LeftButton")
	assert(not G.ForeverCoreContextMenu:IsShown(), "a press on the row closes the menu")
	sim:click(button, "LeftButton")
	assert(Row(label).tick:IsShown() == not before, "and the switch reads the other way when it opens again")
	sim:click(Row(label), "LeftButton")
	sim:click(button, "LeftButton")
	assert(Row(label).tick:IsShown() == before, "a second press toggles it back")
	local panel = Row("Open the Legacy panel")
	assert(panel, "the menu lists the panel entry")
	sim:click(panel, "LeftButton")
	assert(
		not (G.LegacySystemFrame and G.LegacySystemFrame:IsShown()),
		"the entry leaves the panel to the game's button"
	)
	sim:pressEscape()

	sim:gamepadNavigate()
	sim:bindingSetChange()
	sim:closeWorldMap()
	sim:gamepadNavigate()
	sim:expectNoErrors()
end)
