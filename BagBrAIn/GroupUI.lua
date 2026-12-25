-- The tab for rules for groups of items. It shows what the rule would match while it
-- is being put together.
local _, ns = ...
ns.GroupUI = true -- nobody uses it, but Core.lua checks that this file is there
local UI, Widgets, Rules, Request = ns.UI, ns.Widgets, ns.Rules, ns.Request

local ROWS = 7

local ACTIONS = {} -- value and label for the menu
for _, kind in ipairs(Request.groupKinds) do table.insert(ACTIONS, { kind.action, kind.label }) end
local QUALITIES = { { "", "any" }, { "grey", "Poor (grey)" }, { "white", "Common (white)" }, { "green", "Uncommon (green)" },
	{ "blue", "Rare (blue)" }, { "epic", "Epic (purple)" }, { "legendary", "Legendary" }, { "heirloom", "Heirloom" } }
local COMPARE = { { "=", "exactly" }, { "<=", "or lower" }, { ">=", "or higher" } }
local BINDS = { { "", "any" }, { "none", "not bound" }, { "soulbound", "soulbound" }, { "account", "account bound" },
	{ "quest", "quest item" }, { "pickup", "on pickup" }, { "equip", "on equip" }, { "use", "on use" } }

local account, header
local menus, boxes = {}, {}
local rows = {}
local changed = true -- the preview has to be made again
local rules          -- as they were for the last one, see Rules.state

local function types()
	local list = { { "", "any" } }
	for _, name in ipairs({ GetAuctionItemClasses() }) do table.insert(list, { name, name }) end
	return list
end

local function subtypes()
	local list = { { "", "any" } }
	for index, name in ipairs({ GetAuctionItemClasses() }) do
		if name == menus.type.value then
			for _, sub in ipairs({ GetAuctionItemSubClasses(index) }) do table.insert(list, { sub, sub }) end
		end
	end
	return list
end

local function text(name) return boxes[name]:GetText():match("^%s*(.-)%s*$") end

-- Returns what has been entered as a request, or nil and what cannot be read.
local function entered()
	local action = menus.action.value
	local used = Request.groupKind(action).fields
	local function number(name) return used[name] and tonumber(text(name)) or nil end
	local request = { action = action, conditions = {}, amount = number("amount"), keep = number("keep"), tab = number("tab"),
		to = used.to and text("to") or nil, account = account:GetChecked() and true or false,
		first = action == "never" } -- it only helps before all others that match
	for _, condition in ipairs({
		{ "type", "=", menus.type.value }, { "subtype", "=", menus.subtype.value },
		{ "quality", menus.compare.value, menus.quality.value }, { "bind", "=", menus.bind.value },
		{ "name", "=", text("name") }, { "level", ">=", text("minLevel") }, { "level", "<=", text("maxLevel") },
		{ "price", ">=", text("minPrice") }, { "price", "<=", text("maxPrice") },
	}) do
		if condition[3] ~= "" then
			local made, problem = Rules.condition(unpack(condition))
			if not made then return nil, problem end
			table.insert(request.conditions, made)
		end
	end
	return request
end

local function preview()
	changed, rules = false, Rules.state()
	local request, problem = entered()
	local rule
	if request then rule, problem = Request.rule(request) end
	local found = rule and Rules.matching(rule) or {}
	if not rule then header:SetText(problem)
	elseif #found > ROWS then header:SetText(("Matches in your bags now: %d, showing %d"):format(#found, ROWS))
	else header:SetText("Matches in your bags now: " .. #found) end
	local number = rule and Rules.nextNumber(request.account, request.first)
	for i, row in ipairs(rows) do
		local match = found[i]
		if match then
			local note = ""
			if match.protected then note = " - protected: " .. match.protected
			elseif match.rule and match.rule < number then note = " - rule " .. match.rule .. " goes first" end
			row.link = match.info.link
			row.icon:SetTexture(GetItemIcon(match.info.id))
			row.text:SetText(match.info.link .. " x" .. match.count .. note)
			row:Show()
		else
			row:Hide()
		end
	end
end

local function showFields()
	local used = Request.groupKind(menus.action.value).fields
	for _, name in ipairs({ "amount", "keep", "tab", "to" }) do Widgets.setShown(boxes[name], used[name]) end
end

local function add()
	local request, problem = entered()
	local saved
	if request then saved, problem = Request.save(request) end
	if not saved then return UI.say(problem) end
	ns.Commands.report(saved)
	UI.say("Rule saved. It is in the list on the Rules tab.")
	account:SetChecked(false)
	changed = true
end

local function build(parent)
	local function menu(key, name, title, width, x, y, options, value, onSelect)
		menus[key] = Widgets.dropdown("BagBrAInGroup" .. name, parent, title, width, x, y, options, value, function()
			if onSelect then onSelect() end
			changed = true
			UI.say()
		end)
	end
	local function box(key, name, title, width, x, y, numeric)
		boxes[key] = Widgets.box("Group" .. name, parent, title, width, x, y, numeric)
		boxes[key]:SetScript("OnTextChanged", function() changed = true end)
	end
	menu("action", "Action", "Action", 120, 0, -16, function() return ACTIONS end, "never", function() showFields() end)
	box("amount", "Number", "Number", 50, 190, -18, true)
	box("keep", "Keep", "Keep", 50, 256, -18, true)
	box("tab", "Tab", "Tab", 30, 322, -18, true)
	box("to", "To", "Recipient", 140, 374, -18)
	Widgets.suggestAlts(boxes.to)

	menu("type", "Type", "Type", 140, 0, -60, types, "", function() menus.subtype.set("") end)
	menu("subtype", "Subtype", "Subtype", 170, 190, -60, subtypes, "")
	menu("quality", "Quality", "Quality", 120, 0, -104, function() return QUALITIES end, "")
	menu("compare", "Compare", "", 80, 160, -104, function() return COMPARE end, "=")
	menu("bind", "Bind", "Binding", 110, 290, -104, function() return BINDS end, "")

	box("name", "Name", "Name contains", 130, 10, -150)
	box("minLevel", "MinLevel", "Level from", 40, 168, -150, true)
	box("maxLevel", "MaxLevel", "to", 40, 228, -150, true)
	box("minPrice", "MinPrice", "Price from (1g20s)", 80, 300, -150)
	box("maxPrice", "MaxPrice", "to", 80, 400, -150)

	account = Widgets.checkbox("GroupAccount", parent, "for all characters", 4, -178)
	account:SetScript("OnClick", function() changed = true end)
	Widgets.button(parent, "Add rule", 90, 434, -180, add)
	header = Widgets.label(parent, "", 4, -214, "GameFontNormal")
	for i = 1, ROWS do
		rows[i] = Widgets.row(parent, i, -232)
		rows[i]:Hide()
	end
	showFields()

	parent:RegisterEvent("BAG_UPDATE")
	parent:RegisterEvent("EQUIPMENT_SETS_CHANGED") -- what is in one is protected
	parent:SetScript("OnEvent", function() changed = true end)
end

UI.addTab({ name = "group", title = "Group rule", build = build,
	shown = function() changed = true end,
	-- not at every letter and bag event
	refresh = function() if changed or rules ~= Rules.state() then preview() end end,
})
