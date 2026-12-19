-- /bb recommend: what to do with the items in the bags that no rule covers, judged
-- from what the player has done before with the same item. With "guess" the model
-- also judges items never handled before; only about half of that is right so far.
-- It only says so and never moves anything.
local _, ns = ...
local Recommend = {}
ns.Recommend = Recommend
local Items, Rules, History, Brain = ns.Items, ns.Rules, ns.History, ns.Brain

local OWN = 2       -- so often this character has to have done it with an item
local OTHERS = 3    -- or all characters together
local SHARE = 0.8   -- and so large a part of the times
local SURE = 0.7    -- how sure the model has to be
local EXAMPLES = 50 -- entries it needs to say anything
local PER_FRAME = 100 -- examples learned in one frame

local job -- { model, examples, items } while the model is learning
local frame = CreateFrame("Frame")
frame:Hide()

-- All entries of the account with the current features.
local function history()
	local all = {}
	for _, char in pairs(ns.db.chars) do
		for _, e in ipairs(char.history or {}) do
			if e.f and e.f.v == History.FEATURES then table.insert(all, e) end
		end
	end
	return all
end

-- How often each label was given to an item: label -> n, and the total.
local function tally(list, id)
	local counts, total = {}, 0
	for _, e in ipairs(list) do
		if e.id == id then
			counts[e.label] = (counts[e.label] or 0) + 1
			total = total + 1
		end
	end
	return counts, total
end

local function clear(counts, total, needed)
	if total < needed then return end
	for label, n in pairs(counts) do
		if n / total >= SHARE then return label, n end
	end
end

-- Returns label, share and the reason if the history of this item is clear.
local function byHistory(all, id)
	local counts, total = tally(ns.char.history, id)
	local label, n = clear(counts, total, OWN)
	local who = "you"
	if not label then
		counts, total = tally(all, id)
		label, n = clear(counts, total, OTHERS)
		who = "your characters"
	end
	if label then return label, n / total, ("%s did this %d of %d times"):format(who, n, total) end
end

local function similar(all, info, label)
	for _, fields in ipairs({ { "type", "subtype" }, { "type" } }) do
		local found = {}
		for _, e in ipairs(all) do
			local same = e.label == label
			for _, field in ipairs(fields) do same = same and e.f[field] == info[field] end
			if same then table.insert(found, e) end
		end
		if #found > 0 then return found, info[fields[#fields]] end
	end
end

-- Whom items like this one were mailed to most, never the current character.
local function recipient(all, info)
	local mine, me = {}, UnitName("player"):lower()
	for _, e in ipairs(all) do if e.id == info.id and e.label == "mail" then table.insert(mine, e) end end
	for _, list in ipairs({ mine, similar(all, info, "mail") or {} }) do
		local counts, best = {}, nil
		for _, e in ipairs(list) do
			local to = e.to
			if to and to:lower() ~= me then
				counts[to] = (counts[to] or 0) + 1
				if not best or counts[to] > counts[best] then best = to end
			end
		end
		if best then return best end
	end
end

local TEXT = { bank = "put into the bank", sell = "sell", trash = "destroy" }

-- Returns { line, id, link, label, to } for this item, or nil if there is nothing to do.
local function advise(all, item, label, sure, reason)
	local info = item.info
	if label == "trash" and info.price > 0 then label = "sell" end
	if label == "keep" then return end
	local action = label == "trash" and "bank" or label -- destroying: as protected as the bank
	if Rules.protected(action, info, item.bag, item.slot, item.worn) then return end
	local text, to = TEXT[label], nil
	if label == "mail" then
		to = recipient(all, info)
		if not to then return end
		text = "mail to " .. to
	end
	local line = ("%s -> %s (%d%%): %s"):format(info.link, text, math.floor(sure * 100), reason)
	return { line = line, id = info.id, link = info.link, label = label, to = to }
end

local function modelReason(all, info, label)
	local found, kind = similar(all, info, label)
	if not found then return "judged from quality, level and price" end
	return ("you did this %d times with %s"):format(#found, kind)
end

local function finish()
	local done = job
	job = nil
	frame:Hide()
	for _, item in ipairs(done.items) do
		if done.model then
			local f = History.describe(item.info, item.bag, item.slot)
			local label, sure = done.model.predict(f)
			if sure >= SURE then
				local found = advise(done.all, item, label, sure, modelReason(done.all, item.info, label))
				if found then
					found.line = "guess: " .. found.line
					table.insert(done.lines, found)
				end
			end
		end
	end
	if done.report then return done.report(done.lines) end
	for _, found in ipairs(done.lines) do ns.print("%s", found.line) end
	if #done.lines == 0 then
		ns.print("No recommendations for what is in your bags.")
	else
		ns.print("These are only suggestions, nothing was moved.")
	end
end

frame:SetScript("OnUpdate", function()
	if job and (not job.model or job.model.step(PER_FRAME)) then finish() end
end)

function Recommend.active() return job ~= nil end

-- Prints what it finds, or hands the list to report.
function Recommend.start(guess, report)
	if job then return ns.print("Still thinking.") end
	local all, lines, unknown, known = history(), {}, {}, {}
	local worn = Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info)
		if known[info.id] or Rules.find(info, bag, slot, worn) then return end
		known[info.id] = true
		local item = { info = info, bag = bag, slot = slot, worn = worn }
		local label, sure, reason = byHistory(all, info.id)
		if label then
			lines[#lines + 1] = advise(all, item, label, sure, reason)
		elseif select(2, tally(all, info.id)) == 0 then
			if guess then table.insert(unknown, item) end
		end
	end)
	job = { all = all, lines = lines, items = unknown, report = report }
	if guess and #all < EXAMPLES then ns.print("Too little recorded for guesses: %d of %d entries.", #all, EXAMPLES) end
	if #unknown > 0 and #all >= EXAMPLES then job.model = Brain.new(all) end
	frame:Show()
end
