-- The tab for rules for groups of items. It shows what the rule would match while it
-- is being put together.
local _, ns = ...
ns.GroupUI = true -- nobody uses it, but Core.lua checks that this file is there
local UI, Widgets, Rules, Conditions, Request, Actions = ns.UI, ns.Widgets, ns.Rules, ns.Conditions, ns.Request, ns.Actions

local ROWS = 7

local ACTIONS = {} -- value and label for the menu
for _, kind in ipairs(Request.groupKinds) do table.insert(ACTIONS, { kind.action, kind.label }) end
local COMPARE = { { "=", "exactly" }, { "<=", "or lower" }, { ">=", "or higher" } }

local account, header
local menus, boxes = {}, {}
local rows = {}
local changed = true -- something was entered, so the preview has to be made again
local rules, bags, atBank -- as they were for the last one: Rules.state, Rules.bagEvents and Visit.at

-- The values of a condition for its menu.
local function choices(name)
	local list = { { "", "any" } }
	for _, choice in ipairs(Conditions.choices(name)) do table.insert(list, choice) end
	return function() return list end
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
		{ "count", ">=", text("minCount") }, { "count", "<=", text("maxCount") },
	}) do
		if condition[3] ~= "" then
			local made, problem = Conditions.make(unpack(condition))
			if not made then return nil, problem end
			table.insert(request.conditions, made)
		end
	end
	return request
end

-- The same as Rules.matching for the closed bank, as last seen there.
local function lastSeen(rule)
	local found, worn = {}, Rules.worn()
	for id, item in pairs(ns.Contents.of("bank")) do
		local link = ns.Names.link(id)
		local info = link and ns.Items.info(link)
		if info and Conditions.match(rule.conditions, info) then
			table.insert(found, { info = info, count = item.count or "?", rule = (Rules.find(info, nil, nil, worn)) })
		end
	end
	table.sort(found, function(a, b)
		if a.info.name ~= b.info.name then return a.info.name < b.info.name end
		return a.info.id < b.info.id
	end)
	return found
end

-- What the rule would match, and where that is. A rule that only takes out of the bank does not
-- care about the bags.
local function matching(rule)
	if not Actions.brings(rule, "bank") or Actions.gives(rule, "bank") then return Rules.matching(rule), "your bags" end
	if atBank then return Rules.matching(rule, ns.BANK), "the bank" end
	return lastSeen(rule), "the bank as last seen"
end

local function preview()
	changed, rules, bags, atBank = false, Rules.state(), Rules.bagEvents, ns.Visit.at("bank")
	local request, problem = entered()
	local rule
	if request then rule, problem = Request.rule(request) end
	local found, where = {}, nil
	if rule then found, where = matching(rule) end
	if not rule then header:SetText(problem)
	elseif #found > ROWS then header:SetText(("Matches in %s: %d, showing %d"):format(where, #found, ROWS))
	else header:SetText(("Matches in %s: %d"):format(where, #found)) end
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
	box("minCount", "MinCount", "Carried from", 40, 410, -62, true)
	box("maxCount", "MaxCount", "to", 40, 486, -62, true)
	menu("quality", "Quality", "Quality", 120, 0, -104, choices("quality"), "")
	menu("compare", "Compare", "", 80, 160, -104, function() return COMPARE end, "=")
	menu("bind", "Bind", "Binding", 110, 290, -104, choices("bind"), "")

	box("name", "Name", "Name contains", 130, 10, -150)
	box("minLevel", "MinLevel", "Level from", 40, 168, -150, true)
	box("maxLevel", "MaxLevel", "to", 40, 228, -150, true)
	box("minPrice", "MinPrice", "Price from (1g20s)", 80, 300, -150)
	box("maxPrice", "MaxPrice", "to", 80, 400, -150)

	account = Widgets.checkbox("GroupAccount", parent, "for all characters", 4, -178)
	account:SetScript("OnClick", function() changed = true end)
	local addButton = Widgets.button(parent, "Add rule", 90, 434, -180, add)

	local help = Widgets.help
	ns.Help.rule({ menu = menus.action, amount = boxes.amount, keep = boxes.keep, tab = boxes.tab, to = boxes.to, account = account },
		function() return menus.action.value end, true)
	local ALL = "\nAll conditions have to match. The list below shows what the rule matches now."
	help(menus.type, "Type", "Only items of this type, as in the auction house. Changing it sets the subtype back to \"any\"." .. ALL)
	help(menus.subtype, "Subtype", "Only items of this subtype. Choose a type first, the subtypes depend on it." .. ALL)
	help(menus.quality, "Quality", "Only items of this quality. The menu next to it says whether lower or higher ones match as well." .. ALL)
	help(menus.compare, "Compare quality", "Whether the quality has to be exactly the chosen one, or can also be lower or higher. Without a quality this has no effect.")
	help(menus.bind, "Binding", "Only items that are bound in this way, or will be when you pick up, equip or use them." .. ALL)
	help(boxes.name, "Name contains", "A part of the name, for example potion. Upper and lower case make no difference. Empty: any name." .. ALL)
	help(boxes.minLevel, "Item level from", "The lowest item level that matches. This is not the level a character needs. Empty: no limit." .. ALL)
	help(boxes.maxLevel, "Item level to", "The highest item level that matches. This is not the level a character needs. Empty: no limit." .. ALL)
	local PRICE = " a vendor pays for one piece, for example 1g20s or 50c. A number alone is copper. Empty: no limit."
	help(boxes.minPrice, "Price from", "The lowest price" .. PRICE .. ALL)
	help(boxes.maxPrice, "Price to", "The highest price" .. PRICE .. ALL)
	local COUNT = " number you carry of an item that matches, all stacks together. Empty: no limit.\nExample: herbs from 0 to 4 are a rest too small for milling."
	help(boxes.minCount, "Carried from", "The lowest" .. COUNT .. ALL)
	help(boxes.maxCount, "Carried to", "The highest" .. COUNT .. ALL)
	help(addButton, "Add rule", "Saves the rule. It is carried out at every visit until you remove it. It goes behind the other rules, \"Never touch\" before them.")
	header = Widgets.label(parent, "", 4, -214, "GameFontNormal")
	for i = 1, ROWS do
		rows[i] = Widgets.row(parent, i, -232)
		rows[i]:Hide()
	end
	showFields()
end

UI.addTab({ name = "group", title = "Group rule", build = build,
	shown = function() changed = true end,
	-- not at every letter and bag event
	refresh = function() if changed or bags ~= Rules.bagEvents or atBank ~= ns.Visit.at("bank") or rules ~= Rules.state() then preview() end end,
})
