-- When the bank is opened: deposits what the rules say, then fetches what is
-- missing for rules such as "keep 20".
local _, ns = ...
local Items, Rules, Transfer, Visit = ns.Items, ns.Rules, ns.Transfer, ns.Visit

local LIMIT = 4 -- moves at the same time; see Sort.lua for why not more

local function bags() return Transfer.bagPlaces(ns.BAGS) end
local function bank() return Transfer.bagPlaces(ns.BANK) end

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
	start("deposit", Visit.surplus(function(rule) return rule.action == "bank" or rule.action == "keep" and rule.keep end))
end

local function withdraw()
	local tasks, known, carried, worn = {}, {}, Visit.carried(), Rules.worn()
	Items.each(ns.BANK, function(bag, slot, info)
		if known[info.key] then return end
		known[info.key] = true
		local _, rule = Rules.find(info, bag, slot, worn)
		local missing = rule and rule.action == "keep" and rule.keep and rule.keep - (carried[info.key] or 0) or 0
		if missing > 0 then table.insert(tasks, { info = info, want = missing, rule = rule }) end
	end)
	start("withdraw", tasks)
end

Visit.register("bank", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", function() return { deposit, withdraw } end,
	function() Transfer.cancel("bank", "the bank was closed") end)
