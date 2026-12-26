-- What becomes of the moves that rule jobs send, see "Move" and "Outcome" in GLOSSARY.md.
-- The jobs decide what to move, how long to wait and what to say. What an answer of the
-- server means is decided only here, and whoever has to know is told here, once.
-- Sorting does not use this: it plans again after every move and counts nothing.
local _, ns = ...
local Moves = {}
ns.Moves = Moves
local Slots, Quota, History = ns.Slots, ns.Quota, ns.History

-- How many of the item are in this slot. Another item counts as none.
local function countOf(move, slot)
	local info, count, locked = Slots.read(slot)
	return info and info.key == move.info.key and count or 0, locked, info == false
end

-- Call this right before sending the move, while the slots still show how it was. If the
-- game does not even start it, just forget it.
-- move: entry, the task or stack from Quota.lua it belongs to; info of the item, n
--   place     "bank", "guild", "vendor" or "mail"
--   out       whether the items leave the bags
--   from, to  slots, see Slots.lua; without to the items just disappear
-- Adds time, and later outcome.
function Moves.start(move)
	move.time = GetTime()
	move.fromCount = countOf(move, move.from)
	move.toCount = move.to and countOf(move, move.to)
	return move
end

-- In bags and bank only we change something, so there the result has to be exact.
-- In the guild bank somebody else can be faster; any change is enough.
local function answered(move, slot, before, after)
	local count, locked, unknown = countOf(move, slot)
	if unknown or locked then return false end
	if slot.bag then return count == after end
	return count ~= before
end

local function arrived(move)
	return answered(move, move.from, move.fromCount, move.fromCount - move.n)
		and (not move.to or answered(move, move.to, move.toCount, move.toCount + move.n))
end

-- The stack lies there as before and is free again: the server has refused.
local function untouched(move)
	local count, locked, unknown = countOf(move, move.from)
	return count == move.fromCount and not locked and not unknown
end

-- Returns nil while the move is under way, then its outcome. After patience seconds
-- without an answer it is "refused" if that can be seen, otherwise "unseen".
function Moves.check(move, patience)
	if move.outcome then return move.outcome end
	if arrived(move) then return Moves.conclude(move, "confirmed") end
	if GetTime() - move.time <= patience then return end
	return Moves.conclude(move, untouched(move) and "refused" or "unseen")
end

-- For an outcome that is known without looking at the slots: "confirmed" or "refused" if
-- the game says so itself, "unseen" if the window was closed. Returns the outcome.
function Moves.conclude(move, outcome)
	if move.outcome then return move.outcome end
	move.outcome = outcome
	if outcome == "refused" then return outcome end
	local id, n, unseen = move.info.id, move.n, outcome == "unseen"
	if unseen then Quota.unseen(move.entry, n) else Quota.moved(move.entry, n) end
	-- What the rules do must not look like the player's own choice. In doubt History has to
	-- record too little: so a deposit without an answer counts, and a withdrawal does not.
	if move.place == "vendor" then History.sold(id, n)
	elseif move.place == "bank" and move.out then History.bankedByRule(id, n)
	elseif move.place == "bank" and not unseen then History.bankedByRule(id, -n) end
	return outcome
end
