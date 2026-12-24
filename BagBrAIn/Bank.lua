-- When the bank is opened: deposits what the rules say, then fetches what is
-- missing for rules such as "keep 20".
local _, ns = ...
local Items, Rules, Quota, Transfer, Visit = ns.Items, ns.Rules, ns.Quota, ns.Transfer, ns.Visit

local LIMIT = 4 -- moves at the same time; see Sort.lua for why not more

local function bags() return ns.Slots.bags(ns.BAGS) end
local function bank() return ns.Slots.bags(ns.BANK) end

local function start(verb, tasks)
	if #tasks == 0 then return end
	local deposit = verb == "deposit"
	Transfer.start({
		verb = verb, kind = "bank", where = "the bank", limit = LIMIT, fill = true, tasks = tasks,
		from = deposit and bags or bank, to = deposit and bank or bags,
		-- What the rules do must not look like the player's own choice.
		moved = function(info, n) ns.History.bankedByRule(info.id, deposit and n or -n) end,
	})
end

local function deposit()
	start("deposit", Quota.surplus(function(rule) return rule.action == "bank" or rule.action == "reserve" or rule.action == "keep" and rule.keep end))
end

local function withdraw()
	local stacks, worn = {}, Rules.worn()
	Items.each(ns.BANK, function(bag, slot, info, count)
		local _, rule = Rules.find(info, bag, slot, worn)
		table.insert(stacks, { info = info, count = count, rule = rule })
	end)
	start("withdraw", Quota.missing(stacks, function(rule) return rule.action == "take" or rule.action == "reserve" or rule.action == "keep" and rule.keep end))
end

Visit.register("bank", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", function() return { deposit, withdraw } end,
	function() Transfer.cancel("bank", "the bank was closed") end)
