-- When the guild bank is opened: goes through the tabs named in the rules,
-- deposits there and fetches what is missing for rules such as "fetch 20".
--
-- The guild bank is shared and withdrawals are limited per day. So there is only
-- one move at a time, and each moves as much as possible.
local _, ns = ...
ns.Guild = true -- nobody uses it, but Core.lua checks that this file is there
local Slots, Tabs, Actions, Rules, Quota, Transfer, Visit = ns.Slots, ns.Tabs, ns.Actions, ns.Rules, ns.Quota, ns.Transfer, ns.Visit

local TABS = 6 -- at most

local function bags() return Slots.bags(ns.BAGS) end
-- search belongs to the whole round: the rules at its beginning, what was found in all tabs, see
-- conclude, and lost, see Tabs.watch, since the first tab was opened. A rule that comes later has
-- to wait for the next round: the tabs that are already done were not searched for it.
local function isDeposit(search, tab)
	return function(rule) return search.rules[rule] and Actions.gives(rule, "guild") and (rule.tab or 1) == tab end
end
-- A fetch rule without a tab takes from any tab.
local function isFetch(search, tab)
	return function(rule) return search.rules[rule] and Actions.brings(rule, "guild") and (rule.tab == nil or rule.tab == tab) end
end
local function anyTab(rule) return Actions.brings(rule, "guild") and not rule.tab end
local function start(verb, tab, tasks, search)
	if #tasks == 0 then return end
	local function slots() return Slots.tab(tab) end
	local deposit = verb == "deposit"
	Transfer.start({
		verb = verb, kind = "guild", where = "tab " .. tab, limit = 1, fill = false, tasks = tasks,
		from = deposit and bags or slots, to = deposit and slots or bags,
		forbidden = function() return search.lost() and "another tab was opened" or Tabs.forbids(verb, tab) end,
		remind = function() QueryGuildBankTab(tab) end,
	})
end

-- The tasks for fetching, once the tab can be read.
local function missing(tab, search)
	local stacks, worn, wanted = {}, Rules.worn(), isFetch(search, tab)
	for _, slot in ipairs(Slots.tab(tab)) do
		local info, count = Slots.read(slot)
		if info then
			local _, rule = Rules.find(info, nil, nil, worn)
			table.insert(stacks, { info = info, count = count, rule = rule })
		end
	end
	local tasks = Quota.missing(stacks, wanted, anyTab)
	for _, stack in ipairs(stacks) do
		if stack.rule and wanted(stack.rule) then search.found[stack.rule] = true end
	end
	for _, task in ipairs(tasks) do table.insert(search.tasks, task) end
	search.read[tab] = true
	return tasks
end

-- Whether this tab has to be opened at all.
local function needed(tab, search)
	local wanted = isFetch(search, tab)
	for _, entry in ipairs(Rules.all()) do
		if wanted(entry.rule) and Quota.lacking(entry.rule) then return true end
	end
	return #Quota.surplus(isDeposit(search, tab)) > 0
end

-- named: a rule asks for this very tab, otherwise it is only searched.
local function visitTab(tab, named, search)
	local state, load = "new", nil
	return function()
		if search.lost and search.lost() then
			if state == "asked" then ns.print("Stopped: another tab was opened") end
			Visit.stop()
			return
		elseif state == "new" then
			if not needed(tab, search) then return end
			if tab > GetNumGuildBankTabs() then
				if named then ns.print("The guild bank has no tab %d.", tab) end
				return
			end
			if not named and Tabs.forbids("see", tab) then return end
			search.lost = search.lost or Tabs.watch()
			state, load = "asked", Tabs.open(tab)
		elseif state == "asked" then
			local loaded = load()
			if loaded then
				state = "ready"
			elseif loaded == false then
				ns.print("Nothing moved: tab %d of the guild bank cannot be read.", tab)
				search.incomplete = true
				return
			end
		elseif state == "ready" then
			state = "deposited"
			start("deposit", tab, Quota.surplus(isDeposit(search, tab)), search)
		else
			start("withdraw", tab, missing(tab, search), search)
			return
		end
		return true
	end
end

-- After the last tab. One-time withdrawals: what was not there is not waited for,
-- what could not be moved is. Nothing changes if not every tab could be read.
local function conclude(search)
	if search.incomplete then return end
	local left = {}
	for _, task in ipairs(search.tasks) do left[task.rule] = (left[task.rule] or 0) + task.want end
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if search.rules[rule] and Actions.brings(rule, "guild") and rule.count and rule.count > 0 then
			if search.found[rule] then
				Quota.atMost(rule, left[rule] or 0)
			elseif rule.once and (not rule.tab or search.read[rule.tab]) and rule.conditions[1][1] == "item" then
				local id = rule.conditions[1][3]
				ns.print("%s is not in %s", ns.Names.link(id) or id,
					rule.tab and "tab " .. rule.tab .. " of the guild bank" or "the guild bank")
			end
		end
	end
end

local function phases()
	local named, list, searching = {}, {}, false
	local search = { rules = {}, tasks = {}, found = {}, read = {} }
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		search.rules[rule] = true
		if anyTab(rule) then searching = true
		elseif Actions.of(rule).place == "guild" then named[rule.tab or 1] = true end
	end
	local order = {}
	for tab = 1, TABS do if searching or named[tab] then table.insert(order, tab) end end
	for tab in pairs(named) do if tab > TABS then table.insert(order, tab) end end
	local open = Tabs.current() -- searched first
	table.sort(order, function(a, b)
		if searching and (a == open) ~= (b == open) then return a == open end
		return a < b
	end)
	for _, tab in ipairs(order) do table.insert(list, visitTab(tab, named[tab], search)) end
	table.insert(list, function() conclude(search) end)
	return list
end

Visit.register("guild", phases)
