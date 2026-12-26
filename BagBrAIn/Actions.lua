-- What the actions of the rules mean. All other files ask here, none of them has a list
-- of its own. A new action needs an entry here and, if it can be given for a single item
-- with a command, one in Request.lua.
local _, ns = ...
local Actions = {}
ns.Actions = Actions
local Recipients = ns.Recipients

-- For actions that can be followed by "keep n": all but n.
local function allBut(rule, carried) return rule.keep and carried - rule.keep or math.huge end

local BOUND = { soulbound = true, account = true, quest = true }
local function bound(_, bind) if BOUND[bind] then return "bound to you" end end

-- name      as the player writes it
-- saved     the action in the saved rule if it is a different one
-- label     for the window
-- place     where it is carried out; without one it never is
-- number    "needed" or "optional": a number follows, saved as rule.keep
-- allBut    "keep n" can follow, saved as rule.keep as well
-- to        needs a recipient
-- tab       can name a tab of the guild bank; defaultTab: the one if none is named
-- single    only for single items: what to say if it is used for a group
-- internal  comes only from commands, cannot be written as a rule
-- byStack   moves whole stacks, which are split before; otherwise Transfer.lua does it
-- fills     the number is how many the bags should have
-- out       out(rule, carried, banked()): how many should leave the bags, from the numbers in
--           the bags and in the bank. Without it the action never takes anything from them.
-- into      into(rule, carried, there): how many should come into the bags, from the
--           numbers in the bags and at the place
-- refuses   refuses(info, bind): why it must not be done with this item, or nil
-- impossible  impossible(rule): why the character the player is on can never do it, or nil
-- absent    absent(rule): why the rule does not apply to this character at all, or nil
Actions.list = {
	{ name = "never", label = "Never touch" },
	{ name = "keep", label = "Keep in bags", number = "optional" }, -- with a number it is stock
	{ name = "stock", saved = "keep", label = "Stock in bags", place = "bank", number = "needed", fills = true,
		out = function(rule, carried) return carried - rule.keep end,
		into = function(rule, carried) return rule.keep - carried end },
	{ name = "reserve", label = "Reserve in bank", place = "bank", number = "needed",
		out = function(rule, _, banked) return rule.keep - banked() end,
		into = function(rule, _, there) return there - rule.keep end },
	{ name = "bank", label = "Put into the bank", place = "bank", allBut = true, out = allBut },
	{ name = "take", label = "Take out of the bank", place = "bank", internal = true,
		into = function(_, _, there) return there end },
	{ name = "guild", label = "Put into guild bank", place = "guild", tab = true, defaultTab = 1, allBut = true, out = allBut, refuses = bound },
	{ name = "fetch", label = "Take from guild bank", place = "guild", tab = true, number = "needed", fills = true,
		into = function(rule, carried) return rule.keep - carried end },
	{ name = "sell", label = "Sell to vendor", place = "vendor", allBut = true, byStack = true, out = allBut,
		single = "Only single items can be sold, use /bb vendor sell <item link>.", -- never all grey items or the like
		refuses = function(info) if info.price <= 0 then return "vendors do not buy it" end end },
	{ name = "mail", label = "Mail to", place = "mail", to = true, allBut = true, byStack = true, out = allBut, refuses = bound,
		impossible = function(rule) if Recipients.reach(rule.to, rule.where) == "me" then return "you are the recipient" end end,
		absent = function(rule) if Recipients.reach(rule.to, rule.where) == "elsewhere" then return rule.to .. " is not here" end end },
}

local byName = {}
for _, action in ipairs(Actions.list) do byName[action.name] = action end

function Actions.get(name) return byName[name] end

-- The action of a saved rule.
function Actions.of(rule)
	if rule.action == "keep" and rule.keep then return byName.stock end
	return byName[rule.action]
end

-- Returns why this character can never carry out the rule, or nil. Such a rule can still
-- make sense for the account: what it is about has arrived here, so it stays in the bags.
function Actions.impossible(rule)
	local action = Actions.of(rule)
	return action.impossible and action.impossible(rule)
end

-- Returns why the rule does not apply to this character, or nil: the later rules come next, as if it
-- were not there. It can be meant for the player's characters on another realm.
function Actions.absent(rule)
	local action = Actions.of(rule)
	return action.absent and action.absent(rule)
end

-- Whether the rule takes items out of the bags at this place, or brings some there.
function Actions.gives(rule, place)
	local action = Actions.of(rule)
	return action.place == place and action.out ~= nil
end
function Actions.brings(rule, place)
	local action = Actions.of(rule)
	return action.place == place and action.into ~= nil
end
