-- Merges the stacks in the bags by itself after using a profession, if the player has switched
-- that on. How stacks are merged is in Sort.lua, what a profession has done in History.lua.
local _, ns = ...
local AutoStack = {}
ns.AutoStack = AutoStack
local Slots, Turn, Reader = ns.Slots, ns.Turn, ns.Reader

local QUIET = 2 -- begin after nothing has happened for this time; the next piece may follow at once
local TICK = 0.2

local KINDS = { "craft", "milling", "prospecting", "disenchanting" } -- as in History.onProfession
AutoStack.KINDS = KINDS

local waiting       -- time of the last thing that happened, nil if there is nothing to stack
local looting = false
local frame = CreateFrame("Frame")
frame:Hide()

ns.on("PLAYER_LOGIN", function() ns.db.autoStack = ns.db.autoStack or {} end) -- kind -> true

ns.History.onProfession(function(kind)
	if not AutoStack.isOn(kind) then return end
	waiting = GetTime()
	frame:Show()
end)

-- What comes from milling and the like is in a loot window first.
local function loot(open)
	looting = open
	if waiting then waiting = GetTime() end
end
ns.on("LOOT_OPENED", function() loot(true) end)
ns.on("LOOT_CLOSED", function() loot(false) end)

-- Whether a move now could disturb the player or another job. A locked item may be in a mail,
-- a trade or an auction.
local function disturbs()
	if Turn.busy() or ns.inCombat or InCombatLockdown() or Slots.cursorBusy() then return true end
	local content, locked = Slots.content(Slots.bags(ns.BAGS))
	return not content or next(locked) ~= nil
end

-- Forgets what it was waiting for. Returns whether there was something.
function AutoStack.cancel()
	local was = waiting ~= nil
	waiting = nil
	frame:Hide()
	return was
end

local since = 0
frame:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if since < TICK then return end
	since = 0
	if looting or UnitCastingInfo("player") then waiting = GetTime() end
	if GetTime() - waiting < QUIET or disturbs() then return end
	AutoStack.cancel()
	ns.Sort.stackQuietly()
end)

-- Whether stacks are merged after this kind of work, and switching it. Also for the window.
function AutoStack.isOn(kind) return ns.db.autoStack[kind] == true end
function AutoStack.set(kind, on)
	ns.db.autoStack[kind] = on or nil
	if not next(ns.db.autoStack) then AutoStack.cancel() end
end

-- /bb stack auto [<kinds>] [on or off] ----------------------------------------
local function show()
	local on = {}
	for _, kind in ipairs(KINDS) do if AutoStack.isOn(kind) then table.insert(on, kind) end end
	ns.print("Stacks are merged automatically after: %s.", #on > 0 and table.concat(on, ", ") or "nothing")
end

local function usage()
	ns.print("/bb stack auto [<what>] on, off - merge the stacks in your bags after these, without <what> after all of them")
	ns.print("What: %s", table.concat(KINDS, ", "))
end

function AutoStack.command(text)
	local kinds, switch = {}, nil
	for word in text:lower():gmatch("%S+") do
		local kind = Reader.complete(KINDS, word)
		if switch == nil and (word == "on" or word == "off") then switch = word
		elseif kind then table.insert(kinds, kind)
		else return usage() end
	end
	if not switch then
		if #kinds > 0 then return usage() end
		show()
		return usage()
	end
	for _, kind in ipairs(#kinds > 0 and kinds or KINDS) do AutoStack.set(kind, switch == "on") end
	show()
end
