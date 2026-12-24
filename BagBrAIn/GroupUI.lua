-- The tab for rules for groups of items. It shows what the rule would match while it
-- is being put together.
local _, ns = ...
ns.GroupUI = true -- nobody uses it, but Core.lua checks that this file is there
local UI, Rules = ns.UI, ns.Rules

local ROWS = 7

-- value, label and what else the action needs, see Actions.lua
local ACTIONS = {}
for _, action in ipairs(ns.Actions.list) do
	if not action.single and not action.internal then
		table.insert(ACTIONS, { action.name, action.label, number = action.number == "needed", keep = action.allBut, tab = action.tab, to = action.to })
	end
end
local QUALITIES = { { "", "any" }, { "grey", "Poor (grey)" }, { "white", "Common (white)" }, { "green", "Uncommon (green)" },
	{ "blue", "Rare (blue)" }, { "epic", "Epic (purple)" }, { "legendary", "Legendary" }, { "heirloom", "Heirloom" } }
local COMPARE = { { "=", "exactly" }, { "<=", "or lower" }, { ">=", "or higher" } }
local BINDS = { { "", "any" }, { "none", "not bound" }, { "soulbound", "soulbound" }, { "account", "account bound" },
	{ "quest", "quest item" }, { "pickup", "on pickup" }, { "equip", "on equip" }, { "use", "on use" } }

local pane, menus, boxes, account, header
local rows = {}
local changed = true -- the preview has to be made again

local function actionOf(value)
	for _, action in ipairs(ACTIONS) do if action[1] == value then return action end end
end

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

local function text(name) return (boxes[name]:GetText():gsub('"', ""):match("^%s*(.-)%s*$")) end

-- Returns the words for Rules.parse, or nil and what is missing.
local function compose()
	local action = actionOf(menus.action.value)
	local words = { action[1] }
	if action.to then
		local to = text("to")
		if to == "" or to:find("[%s%d|=<>~]") then return nil, "Enter the name of the recipient." end
		table.insert(words, to)
	end
	if action.number then
		if text("number") == "" then return nil, "Enter the number." end
		table.insert(words, text("number"))
	end
	if action.tab and text("tab") ~= "" then table.insert(words, "tab " .. text("tab")) end
	if action.keep and text("keep") ~= "" then table.insert(words, "keep " .. text("keep")) end
	local before = #words
	local function add(condition) table.insert(words, condition) end
	if menus.type.value ~= "" then add('type="' .. menus.type.value .. '"') end
	if menus.subtype.value ~= "" then add('subtype="' .. menus.subtype.value .. '"') end
	if menus.quality.value ~= "" then add("quality" .. menus.compare.value .. menus.quality.value) end
	if menus.bind.value ~= "" then add("bind=" .. menus.bind.value) end
	if text("name") ~= "" then add('name="' .. text("name") .. '"') end
	if text("minLevel") ~= "" then add("level>=" .. text("minLevel")) end
	if text("maxLevel") ~= "" then add("level<=" .. text("maxLevel")) end
	for _, price in ipairs({ { "minPrice", ">=" }, { "maxPrice", "<=" } }) do
		local value = text(price[1]):gsub("%s", "")
		if value ~= "" then add("price" .. price[2] .. value) end
	end
	if #words == before then return nil, "Choose at least one condition." end
	return table.concat(words, " ")
end

local function preview()
	changed = false
	local words, problem = compose()
	local rule
	if words then rule, problem = Rules.parse(words) end
	local found = rule and Rules.matching(rule) or {}
	if not rule then header:SetText(problem)
	elseif #found > ROWS then header:SetText(("Matches in your bags now: %d, showing %d"):format(#found, ROWS))
	else header:SetText("Matches in your bags now: " .. #found) end
	-- the new rule goes behind the rules of its group, so in front of the account's
	local last = account:GetChecked() and #Rules.all() or #ns.char.rules
	for i, row in ipairs(rows) do
		local match = found[i]
		if match then
			local note = ""
			if match.protected then note = " - protected: " .. match.protected
			elseif match.rule and match.rule <= last and rule.action ~= "never" then note = " - rule " .. match.rule .. " goes first" end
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
	local action = actionOf(menus.action.value)
	for name, used in pairs({ number = action.number, keep = action.keep, tab = action.tab, to = action.to }) do
		UI.setShown(boxes[name], used)
	end
end

local function add()
	local words, problem = compose()
	local rule, saved
	if words then rule, problem = Rules.parse(words) end
	-- "never" only helps before all others that match
	if rule then saved, problem = ns.Request.add(rule, account:GetChecked(), rule.action == "never") end
	if not saved then return UI.say(problem) end
	ns.Commands.report(saved)
	UI.say("Rule saved. It is in the list on the Rules tab.")
	account:SetChecked(false)
	changed = true
end

local function build(parent)
	pane, menus, boxes = parent, {}, {}
	wipe(rows)
	local function menu(key, name, title, width, x, y, options, value, onSelect)
		menus[key] = UI.dropdown("BagBrAInGroup" .. name, parent, title, width, x, y, options, value, function()
			if onSelect then onSelect() end
			changed = true
			UI.say()
		end)
	end
	local function box(key, name, title, width, x, y, numeric)
		boxes[key] = UI.box("Group" .. name, parent, title, width, x, y, numeric)
		boxes[key]:SetScript("OnTextChanged", function() changed = true end)
	end
	menu("action", "Action", "Action", 120, 0, -16, function() return ACTIONS end, "never", function() showFields() end)
	box("number", "Number", "Number", 50, 190, -18, true)
	box("keep", "Keep", "Keep", 50, 256, -18, true)
	box("tab", "Tab", "Tab", 30, 322, -18, true)
	box("to", "To", "Recipient", 140, 374, -18)
	UI.suggestAlts(boxes.to)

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

	account = UI.checkbox("GroupAccount", parent, "for all characters", 4, -178)
	account:SetScript("OnClick", function() changed = true end)
	UI.button(parent, "Add rule", 90, 434, -180, add)
	header = UI.label(parent, "", 4, -214, "GameFontNormal")
	for i = 1, ROWS do
		rows[i] = UI.row(parent, i, -232)
		rows[i]:Hide()
	end
	showFields()

	parent:RegisterEvent("BAG_UPDATE")
	parent:SetScript("OnEvent", function() changed = true end)
	parent:SetScript("OnShow", function() changed = true end)
	-- at most twice a second, so that typing and many bag events stay cheap
	local since = 1
	parent:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if changed and since >= 0.5 then since = 0; preview() end
	end)
end

UI.addTab("group", "Group rule", build)
UI.addTab("suggestions", "Suggestions", UI.buildSuggestions)
