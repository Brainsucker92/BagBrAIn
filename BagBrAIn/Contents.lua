-- What is in the bags, the bank and the guild bank, see "Contents" in GLOSSARY.md. Bank and
-- guild bank can be read only while they are open. So this file looks at them whenever
-- something changes there, and saves what it has seen for the time they are closed.
local _, ns = ...
local Contents = {}
ns.Contents = Contents
local Items, Slots = ns.Items, ns.Slots

local AGAIN = 0.5 -- when to look again if the client has not loaded all items yet

-- Saved in ns.char.names: bank and guild[tab], both item ID -> { name, stack size, number
-- there }. There is no number in what a test version has saved.
ns.on("PLAYER_LOGIN", function() ns.char.names = ns.char.names or { bank = {}, guild = {} } end)

-- reading ---------------------------------------------------------------------
-- Everything returns item ID -> { info, name, stack, count }.
local function add(found, info, count)
	local item = found[info.id] or { info = info, name = info.name, stack = info.stack, count = 0 }
	item.count = item.count + count
	found[info.id] = item
end

-- Also returns whether the client knows all the items.
local function inBags(bags)
	local found = {}
	return found, Items.each(bags, function(_, _, info, count) add(found, info, count) end)
end

local function inTab(tab)
	local found, all = {}, true
	for _, slot in ipairs(Slots.tab(tab)) do
		local info, count = Slots.read(slot)
		if info then add(found, info, count) end
		if info == false then all = false end
	end
	return found, all
end

-- A bank or tab that looks empty may not have arrived from the server: that erases nothing.
local function save(list, key, found)
	if not next(found) then return end
	list[key] = {}
	for id, item in pairs(found) do list[key][id] = { item.name, item.stack, item.count } end
end

-- keeping up ------------------------------------------------------------------
local before, now -- { bags, bank } when the bank was opened, and as last seen
local bankDue     -- when to look at the bank again, or nil
local tabsDue = {} -- the same for each tab

local function later(all) return not all and GetTime() + AGAIN or nil end

local function lookAtBank()
	local bags, allBags = inBags(ns.BAGS)
	local bank, allBank = inBags(ns.BANK)
	now, bankDue = { bags = bags, bank = bank }, later(allBags and allBank)
	save(ns.char.names, "bank", bank)
end

local function lookAtTab(tab)
	local found, all = inTab(tab)
	tabsDue[tab] = later(all)
	save(ns.char.names.guild, tab, found)
end

ns.on("BANKFRAME_OPENED", function() lookAtBank(); before = now end)
for _, event in ipairs({ "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED" }) do ns.on(event, function() if ns.bankOpen then bankDue = 0 end end) end
-- The tab has to be noted now: the next one may be open by the time we look.
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() tabsDue[GetCurrentGuildBankTab()] = 0 end)

-- Changes come in groups, so not at every event, but always before the next frame: the
-- player can close the window at any moment.
CreateFrame("Frame"):SetScript("OnUpdate", function()
	if bankDue and ns.bankOpen and GetTime() >= bankDue then lookAtBank() end
	if not ns.guildOpen or not next(tabsDue) then return end
	for tab = 1, GetNumGuildBankTabs() do
		if tabsDue[tab] and GetTime() >= tabsDue[tab] then lookAtTab(tab) end
	end
end)
ns.on("BANKFRAME_CLOSED", function() bankDue = nil end)
ns.on("GUILDBANKFRAME_CLOSED", function() wipe(tabsDue) end)

-- asking ----------------------------------------------------------------------
-- What is in "bags", "bank" or "guild", all tabs together: item ID -> { name, stack, count }.
-- Bank and guild bank are as last seen, and count is nil if it was not saved. What is in the
-- bags also has its info.
function Contents.of(place)
	if place == "bags" then return (inBags(ns.BAGS)) end
	local found = {}
	for _, list in pairs(place == "bank" and { ns.char.names.bank } or ns.char.names.guild) do
		for id, saved in pairs(list) do
			local item = found[id] or { name = saved[1], stack = saved[2] }
			if saved[3] then item.count = (item.count or 0) + saved[3] end
			found[id] = item
		end
	end
	return found
end

-- How many of each item the bank has got from the bags since it was opened: item ID ->
-- { info, count }, for all items that are there. What was taken out again does not count, and
-- count is negative if more was taken out. If something else has come into the bags
-- meanwhile it is too small, never too large. Also right after the bank was closed.
function Contents.deposited()
	local found = {}
	local function count(items, id) return items[id] and items[id].count or 0 end
	for id, item in pairs(now and now.bank or {}) do
		found[id] = { info = item.info, count = math.min(item.count - count(before.bank, id), count(before.bags, id) - count(now.bags, id)) }
	end
	return found
end
