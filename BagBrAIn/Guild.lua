-- Moves one kind of item between the bags and the open tab of the guild bank,
-- and only when the player asks for it: /bb guild deposit or withdraw.
--
-- The guild bank is shared and withdrawals are limited per day. So there is only
-- one move at a time, each moves as much as possible, and nothing is ever dropped
-- on a slot where it does not fit completely: that could swap two items.
local _, ns = ...
local Guild = {}
ns.Guild = Guild
local Items, Rules = ns.Items, ns.Rules

local SLOTS = 98   -- per tab
local ASK = 2      -- ask the server for the tab again if there is no answer after this time
local TIMEOUT = 6  -- then give up

-- { verb, tab, key, link, refuse, want = number or math.huge, moved = number, move = { ... } }
local job

function Guild.busy() return job ~= nil end

-- slots -----------------------------------------------------------------------
-- A place is { bag, slot } or { tab, slot }. Both kinds can be read and picked up.
local function read(place)
	if place.bag then return Items.read(place.bag, place.slot) end
	local link = GetGuildBankItemLink(place.tab, place.slot)
	if not link then return end
	local _, count, locked = GetGuildBankItemInfo(place.tab, place.slot)
	return Items.info(link) or false, count, locked and true or false, link
end

local function isLocked(place)
	if place.bag then return (select(3, GetContainerItemInfo(place.bag, place.slot))) end
	return (select(3, GetGuildBankItemInfo(place.tab, place.slot)))
end

local function pickup(place, count)
	if place.bag then
		if count then SplitContainerItem(place.bag, place.slot, count) else PickupContainerItem(place.bag, place.slot) end
	else
		if count then SplitGuildBankItem(place.tab, place.slot, count) else PickupGuildBankItem(place.tab, place.slot) end
	end
end

-- All slots in the bags, special-purpose bags first.
local function bagPlaces()
	local special, normal = {}, {}
	for _, bag in ipairs(ns.BAGS) do
		local _, family = GetContainerNumFreeSlots(bag)
		family = family or 0
		for slot = 1, GetContainerNumSlots(bag) or 0 do
			table.insert(family ~= 0 and special or normal, { bag = bag, slot = slot, family = family })
		end
	end
	for _, place in ipairs(normal) do table.insert(special, place) end
	return special
end

local function tabPlaces(tab)
	local places = {}
	for slot = 1, SLOTS do places[slot] = { tab = tab, slot = slot, family = 0 } end
	return places
end

-- planning -------------------------------------------------------------------
-- The stack to take next: one of exactly the wanted size, otherwise the largest.
-- Also returns why there is none.
local function findSource(places)
	local best, bestCount, reason
	for _, place in ipairs(places) do
		local info, count, locked = read(place)
		if info and info.key == job.key then
			local no = locked and "it is locked" or job.refuse and job.refuse(info, place)
			if no then
				reason = no
			elseif not best or bestCount ~= job.want and (count == job.want or count > bestCount) then
				best, bestCount = place, count
			end
		end
	end
	return best, bestCount, reason
end

-- Where count items go, and how many of them fit: preferably all onto an existing
-- stack, then into an empty slot, then as many as possible onto a stack.
local function findTarget(places, info, count)
	local empty, partial, room
	for _, place in ipairs(places) do
		local other, otherCount, locked = read(place)
		if other == nil then
			if not empty and (place.family == 0 or bit.band(info.family, place.family) ~= 0) then empty = place end
		elseif other and other.key == info.key and not locked and otherCount < info.stack then
			local free = info.stack - otherCount
			if free >= count then return place, count end
			if not room or free > room then partial, room = place, free end
		end
	end
	if empty then return empty, count end
	return partial, room
end

-- carrying out ---------------------------------------------------------------
local function finish(reason)
	local done = job
	job = nil
	if done.moved > 0 then ns.print("%s %s x%d", done.verb == "deposit" and "Deposited" or "Withdrew", done.link, done.moved) end
	if reason then ns.print("%s: %s", done.moved > 0 and "Stopped" or "Nothing moved", reason) end
end

-- Returns why this tab does not allow it, or nil.
local function forbidden(verb, tab)
	local _, _, viewable, canDeposit, limit, remaining = GetGuildBankTabInfo(tab)
	if not viewable then return "you cannot see this tab" end
	if verb == "deposit" then
		return not canDeposit and "you may not deposit in this tab" or nil
	end
	-- remaining is negative if there is no limit
	if limit == 0 or remaining == 0 then return "you may not withdraw anything more from this tab today" end
end

local function nextMove()
	if job.want <= 0 then return finish() end
	if job.stop then return finish("as you asked") end
	if GetCurrentGuildBankTab() ~= job.tab then return finish("another tab was opened") end
	local no = forbidden(job.verb, job.tab)
	if no then return finish(no) end
	if CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then return finish("there is something on the cursor") end

	local bags, tab = bagPlaces(), tabPlaces(job.tab)
	local deposit = job.verb == "deposit"
	local from, count, reason = findSource(deposit and bags or tab)
	if not from then
		if job.moved > 0 and not reason then
			return finish(job.want < math.huge and ("there were only %d"):format(job.moved) or nil)
		end
		return finish(reason or deposit and "this item is not in your bags" or "this item is not in the open tab")
	end
	local info = read(from)
	local to, n = findTarget(deposit and tab or bags, info, math.min(count, job.want))
	if not to then return finish(deposit and "the open tab is full" or "your bags are full") end

	local _, toCount = read(to)
	ns.acting = true
	pickup(from, n < count and n or nil)
	local started = CursorHasItem()
	if started then
		pickup(to)
		if CursorHasItem() then
			ClearCursor()
			started = false
		end
	end
	ns.acting = false
	if not started then return finish("the item cannot be moved") end
	job.move = { from = from, to = to, n = n, fromCount = count, toCount = toCount or 0, time = GetTime() }
end

-- In the bags only we change something, so there the result has to be exact. In
-- the guild bank somebody else can be faster; any change is enough.
local function answered(place, before, after)
	local info, count = read(place)
	if info == false or isLocked(place) then return false end
	count = info and info.key == job.key and count or 0
	if place.bag then return count == after end
	return count ~= before
end

local function check()
	local move = job.move
	if answered(move.from, move.fromCount, move.fromCount - move.n) and answered(move.to, move.toCount, move.toCount + move.n) then
		job.moved, job.want, job.move = job.moved + move.n, job.want - move.n, nil
		return nextMove()
	end
	local waited = GetTime() - move.time
	if waited > TIMEOUT then
		finish("the guild bank did not confirm the last move")
	elseif waited > ASK and not move.asked then
		move.asked = true
		QueryGuildBankTab(job.tab)
	end
end

CreateFrame("Frame"):SetScript("OnUpdate", function() if job then check() end end)
ns.on("GUILDBANKFRAME_CLOSED", function() if job then finish("the guild bank was closed") end end)

-- commands -------------------------------------------------------------------
local BOUND = { soulbound = true, account = true, quest = true }

local function start(verb, link, want, refuse)
	if not ns.guildOpen then return ns.print("Open the guild bank first.") end
	if job then return ns.print("Still moving items.") end
	if ns.Sort.active() then return ns.print("Still sorting, try again when it is done.") end
	local info = Items.info(link)
	if not info then return ns.print("The game has no data for this item yet, try again.") end
	local tab = GetCurrentGuildBankTab()
	if tab < 1 or tab > GetNumGuildBankTabs() then return ns.print("Open a tab of the guild bank first.") end
	job = { verb = verb, tab = tab, key = info.key, link = info.link, want = want, moved = 0, refuse = refuse }
	nextMove()
end

-- text: an item link and how many, in any order. Returns link and number, or nil.
local function parse(text, default)
	local rest, links = text:gsub("|c%x+|Hitem:.-|h.-|h|r", "")
	if links ~= 1 then return end
	local link = text:match("|c%x+|Hitem:.-|h.-|h|r")
	rest = rest:match("^%s*(.-)%s*$"):lower()
	if rest == "" then return link, default end
	if rest == "all" then return link, math.huge end
	local number = rest:match("^%d+$") and tonumber(rest)
	if number and number > 0 then return link, number end
end

local function usage()
	ns.print("/bb guild deposit <item link> [number] - from your bags to the open tab; without a number everything")
	ns.print("/bb guild withdraw <item link> [number or all] - from the open tab to your bags; without a number one stack")
end

function Guild.command(text)
	local verb, rest = text:match("^(%S*)%s*(.*)$")
	verb = verb:lower()
	if verb == "deposit" then
		local link, number = parse(rest, math.huge)
		if not link then return usage() end
		local worn = Rules.worn()
		return start(verb, link, number, function(info, place)
			if BOUND[Items.tooltip(place.bag, place.slot) or ""] then return "it is bound to you" end
			return Rules.refusal(info, place.bag, place.slot, worn)
		end)
	elseif verb == "withdraw" then
		local link, number = parse(rest, 0)
		if not link then return usage() end
		if number == 0 then
			local info = Items.info(link)
			number = info and info.stack or 1
		end
		return start(verb, link, number)
	end
	usage()
end

-- Stops after the move that is under way. Returns false if there is none.
function Guild.stop()
	if job then job.stop = true end
	return job ~= nil
end
