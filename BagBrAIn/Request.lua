-- What the player asks for, before it is a rule, see "Request" in GLOSSARY.md. The
-- commands and the window only fill in a request, for one item or for a group of items. It
-- is checked, saved and, if the player is already there, carried out here. Nothing is
-- printed: the caller gets the result or why there is none, as a sentence.
--
-- A request has these fields, all others only if they are given:
--   what        for one item: one of Request.kinds; id: the item
--   action      for a group of items: one of Request.groupKinds; conditions: a list from
--               Rules.condition; first: before the other rules instead of behind them
--   amount, keep, tab, to
--   always      at every visit; a rule for a group always is
--   account     for all characters
local _, ns = ...
local Request = {}
ns.Request = Request
local Actions, Rules = ns.Actions, ns.Rules

-- what      the words of the command
-- action    the action of the rule, see Actions.lua
-- constant  for actions that make sense only at every visit
-- always    the action instead if it is for every visit
-- from      where the item is looked for first: "bank", "guild" or, without it, "bags"
-- exact     its full name is needed
Request.kinds = {
	{ what = "bank deposit", action = "bank" },
	{ what = "bank withdraw", action = "take", always = "stock", from = "bank" },
	{ what = "bank stock", action = "stock", constant = true },
	{ what = "bank reserve", action = "reserve", constant = true },
	{ what = "guild deposit", action = "guild" },
	{ what = "guild withdraw", action = "fetch", always = "fetch", from = "guild" },
	{ what = "vendor sell", action = "sell", exact = true },
	{ what = "mail", action = "mail" },
	{ what = "never", action = "never", constant = true },
}
-- Adds label, from and fields: which of amount, keep, tab, to and always can be given.
local byWhat = {}
for _, kind in ipairs(Request.kinds) do
	local action = Actions.get(kind.action)
	kind.label, kind.from = action.label, kind.from or "bags"
	kind.fields = { amount = action.place ~= nil, keep = action.allBut, tab = action.tab, to = action.to, always = not kind.constant }
	byWhat[kind.what] = kind
end
function Request.kind(what) return byWhat[what] end

-- The kind that makes a rule with this action, or nil.
function Request.kindFor(action)
	for _, kind in ipairs(Request.kinds) do if kind.action == action then return kind end end
end

-- The same for groups of items: action, label and fields.
Request.groupKinds = {}
local byAction = {}
for _, action in ipairs(Actions.list) do
	if not action.internal then
		local kind = { action = action.name, label = action.label, constant = true,
			fields = { amount = action.number == "needed", keep = action.allBut, tab = action.tab, to = action.to } }
		byAction[kind.action] = kind
		if not action.single then table.insert(Request.groupKinds, kind) end
	end
end
function Request.groupKind(action) return byAction[action] end

-- Returns the full name, or nil and why not. The beginning of the name of one of the
-- player's characters is enough, unless it is the name of somebody else they know.
local function recipient(text)
	if not text or text == "" or text:find("[%s%d|=<>~]") then return nil, "Enter the name of the recipient." end
	local known = ns.History.recipient(text)
	if known then return known end
	local alts = ns.Names.matching(text)
	if #alts > 1 then return nil, ("Which one do you mean: %s?"):format(table.concat(alts, ", ")) end
	return alts[1] or text
end

-- Returns the rule without saving it, or nil and why it cannot be made.
function Request.rule(request)
	local group = request.action ~= nil
	local kind = group and byAction[request.action] or byWhat[request.what]
	local amount, keep, tab, always = request.amount, request.keep, request.tab, request.always or kind.constant
	if not group and not request.id then return nil, "Choose an item first." end
	if amount and not kind.fields.amount then return nil, "A number cannot be used here." end
	if keep and not kind.fields.keep then return nil, "'keep' cannot be used here." end
	if tab and not kind.fields.tab then return nil, "A tab can only be used for the guild bank." end
	if amount and amount < 1 then return nil, "The number must be at least 1." end
	if tab and tab < 1 then return nil, "There is no tab 0." end

	local action = Actions.get(always and kind.always or kind.action)
	local rule = { action = action.saved or action.name, once = not always and true or nil }
	if action.to then
		local problem
		rule.to, problem = recipient(request.to)
		if not rule.to then return nil, problem end
		if not request.account and Actions.impossible(rule) then return nil, "You cannot mail to yourself." end
	end
	if action.tab then
		local open = not group and ns.Visit.at("guild") and GetCurrentGuildBankTab()
		rule.tab = tab or action.defaultTab and (open or action.defaultTab)
	end

	if action.allBut then
		if amount and keep then return nil, "Give either the number or the number to keep." end
		if amount and always then return nil, "A number is for one time only. Use 'keep' together with 'always'." end
		rule.count, rule.keep = amount, keep
	elseif action.place then
		-- One piece, if nothing is said and the item does not stack.
		if not amount and not kind.constant and ns.Names.stack(request.id) == 1 then amount = 1 end
		if not amount then return nil, "Enter the number." end
		if always then rule.keep = amount else rule.count = amount end
	end

	rule.conditions = group and request.conditions or { { "item", "=", request.id } }
	if #rule.conditions == 0 then return nil, "Choose at least one condition." end
	if action.single and not (#rule.conditions == 1 and rule.conditions[1][1] == "item") then return nil, action.single end
	return rule
end

-- Returns { rule, replaced }, or nil and the reason. replaced is a list of rules.
function Request.save(request)
	local rule, problem = Request.rule(request)
	if not rule then return nil, problem end
	if request.action then
		Rules.add(rule, request.account, request.first)
		return { rule = rule, replaced = {} }
	end
	local place = Actions.of(rule).place
	if not place then
		-- "never" only helps before all others, and they apply again once it is removed.
		Rules.add(rule, request.account, true)
		return { rule = rule, replaced = {} }
	end
	local replaced = Rules.setForItem(rule, request.account)
	ns.Visit.again(place)
	return { rule = rule, replaced = replaced }
end

-- text to request ------------------------------------------------------------
-- Takes one value off the front of the text: an item link, "quoted" or a word.
local function takeValue(text)
	for _, pattern in ipairs({ "^(|c%x+|H.-|h.-|h|r)%s*(.*)$", "^(|H.-|h.-|h)%s*(.*)$", '^"([^"]*)"%s*(.*)$', "^(%S+)%s*(.*)$" }) do
		local value, rest = text:match(pattern)
		if value then return value, rest end
	end
end

local function actionNames()
	local names = {}
	for _, action in ipairs(Actions.list) do if not action.internal then table.insert(names, action.name) end end
	return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names]
end

-- Reads a request for a group of items, such as
--   keep 20 item=[Link]   bank quality<=green type=Armor level<100
-- Returns it, or nil and what cannot be read. Whether it makes sense is not checked here.
function Request.read(text)
	local name, rest = (text .. " "):match("^%s*(%a+)%s*(.*)$")
	local action = name and Actions.get(name:lower())
	if not action or action.internal then return nil, "The action must be " .. actionNames() .. "." end
	local request = { action = action.name, conditions = {} }
	local function take(pattern)
		local number, after = rest:match(pattern)
		if number then rest = after end
		return tonumber(number)
	end
	if action.to then
		local word, after = rest:match("^(%S+)%s*(.*)$")
		if word and not word:find("[=<>~]") then request.to, rest = word, after end -- otherwise it is a condition
	end
	if action.number then
		request.amount = take("^(%d+)%s+(.*)$")
		if request.amount then request.action = Actions.of({ action = action.name, keep = request.amount }).name end -- "keep 20" is stock
	end
	if action.tab then request.tab = take("^tab%s+(%d+)%s+(.*)$") end
	if action.allBut then request.keep = take("^keep%s+(%d+)%s+(.*)$") end
	while rest ~= "" do
		local field, op, after = rest:match("^(%a+)%s*([<>=~]+)%s*(.*)$")
		field = field and field:lower()
		if not field or not Rules.isField(field) then return nil, "Cannot read '" .. rest:match("^(.-)%s*$") .. "'." end
		local value, remaining = takeValue(after)
		local condition, problem = Rules.condition(field, op, value or "")
		if not condition then return nil, problem end
		table.insert(request.conditions, condition)
		rest = remaining
	end
	return request
end
