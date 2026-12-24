-- What the player asks for, before it is a rule, see "Request" in GLOSSARY.md. The
-- commands and the window only fill in a request. It is checked, saved and, if the player
-- is already there, carried out here. Nothing is printed: the caller gets the result or why
-- there is none.
local _, ns = ...
local Request = {}
ns.Request = Request
local Actions, Rules = ns.Actions, ns.Rules

-- what      the words of the command
-- action    the action of the rule, see Actions.lua
-- constant  for actions that make sense only at every visit
-- always    the action instead if it is for every visit
Request.kinds = {
	{ what = "bank deposit", action = "bank" },
	{ what = "bank withdraw", action = "take", always = "stock" },
	{ what = "bank stock", action = "stock", constant = true },
	{ what = "bank reserve", action = "reserve", constant = true },
	{ what = "guild deposit", action = "guild" },
	{ what = "guild withdraw", action = "fetch", always = "fetch" },
	{ what = "vendor sell", action = "sell" },
	{ what = "mail", action = "mail" },
	{ what = "never", action = "never", constant = true },
}
-- Adds label and fields: which of amount, keep, tab, to and always can be given.
local byWhat = {}
for _, kind in ipairs(Request.kinds) do
	local action = Actions.get(kind.action)
	kind.label = action.label
	kind.fields = { amount = action.place ~= nil, keep = action.allBut, tab = action.tab, to = action.to, always = not kind.constant }
	byWhat[kind.what] = kind
end
function Request.kind(what) return byWhat[what] end

-- Returns the full name, or nil and why not. The beginning of the name of one of the
-- player's characters is enough.
local function recipient(text)
	if not text or text == "" or text:find("[%s%d|=<>~]") then return nil, "Enter the name of the recipient." end
	local alts = ns.Names.matching(text)
	if #alts > 1 then return nil, ("Which one do you mean: %s?"):format(table.concat(alts, ", ")) end
	return alts[1] or text
end

-- Returns the rule, or nil and why it cannot be made.
local function build(request, kind)
	local amount, keep, tab, always = request.amount, request.keep, request.tab, request.always or kind.constant
	if not request.id then return nil, "Choose an item first." end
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
	end
	if action.tab then rule.tab = tab or action.defaultTab and (ns.guildOpen and GetCurrentGuildBankTab() or action.defaultTab) end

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
	return rule
end

-- request: what, id of the item, amount, keep, tab, to, always, account (for all
-- characters). Returns { rule, replaced }, or nil and the reason.
function Request.save(request)
	local kind = byWhat[request.what]
	local rule, problem = build(request, kind)
	if not rule then return nil, problem end
	local place = Actions.of(rule).place
	if not place then
		-- "never" only helps before all others, and they apply again once it is removed.
		rule.conditions = { { "item", "=", request.id } }
		return Request.add(rule, request.account, true)
	end
	local replaced = Rules.setForItem(rule, request.id, request.account)
	ns.Visit.again(place)
	return { rule = rule, replaced = replaced }
end

-- For a rule from Rules.parse, mostly for a group of items. It goes behind the others,
-- or before them with first. Returns the same as Request.save.
function Request.add(rule, account, first)
	if rule.to then
		local to, problem = recipient(rule.to)
		if not to then return nil, problem end
		rule.to = to
	end
	Rules.add(rule, account, first)
	return { rule = rule }
end
