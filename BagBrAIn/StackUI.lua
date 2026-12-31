-- The tab "Stacking": merge the stacks now, and after which professions by itself.
local _, ns = ...
ns.StackUI = true -- nobody uses it, but Core.lua checks that this file is there
local UI, Widgets, AutoStack = ns.UI, ns.Widgets, ns.AutoStack

local TEXT = { craft = "crafting (every recipe)", milling = "milling", prospecting = "prospecting", disenchanting = "disenchanting" }
local boxes = {} -- kind -> checkbox

local function build(parent)
	Widgets.help(Widgets.button(parent, "Stack now", 120, 4, -4, function() ns.Sort.start(true) end), "Stack now",
		"Merges partial stacks until at most one of each item is left. Everything else stays where it is. For a guild bank tab you are asked first.")
	Widgets.label(parent, "Merges the stacks in your bags, or in the open bank or guild bank tab.", 136, -10, "GameFontHighlightSmall")
	Widgets.label(parent, "Merge the stacks in your bags automatically after:", 4, -50)
	for i, kind in ipairs(AutoStack.KINDS) do
		local box = Widgets.checkbox("Stack" .. kind, parent, TEXT[kind], 4, -64 - (i - 1) * 26)
		box:SetScript("OnClick", function() AutoStack.set(kind, box:GetChecked() and true or false) end)
		Widgets.help(box, "After " .. TEXT[kind], "Ticked: the partial stacks in your bags are merged by themselves when you have finished. Bank and guild bank are not touched.\nNot ticked: they stay as they are.")
		boxes[kind] = box
	end
	Widgets.label(parent, "This applies to all your characters. It begins two seconds after the last piece.", 4, -178, "GameFontHighlightSmall")
end

-- The command can change it as well while the tab is shown.
local function refresh()
	for kind, box in pairs(boxes) do box:SetChecked(AutoStack.isOn(kind)) end
end

UI.addTab({ name = "stacking", title = "Stacking", build = build, refresh = refresh })
