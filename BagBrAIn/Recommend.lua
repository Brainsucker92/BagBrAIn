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

-- What was done with an item: a list of { label, to, n }, and the total. Mailing it to
-- someone else is something else.
local function tally(list, id)
	local actions, total = {}, 0
	for _, e in ipairs(list) do
		if e.id == id then
			local key = e.label .. " " .. (e.to or "")
			actions[key] = actions[key] or { label = e.label, to = e.to, n = 0 }
			actions[key].n = actions[key].n + 1
			total = total + 1
		end
	end
	return actions, total
end

local function clear(actions, total, needed)
	if total < needed then return end
	for _, action in pairs(actions) do
		if action.n / total >= SHARE then return action end
	end
end

-- Returns the action, its share and the reason if the history of this item is clear.
local function byHistory(all, id)
	local actions, total = tally(ns.char.history, id)
	local action = clear(actions, total, OWN)
	local who = "you"
	if not action then
		actions, total = tally(all, id)
		action = clear(actions, total, OTHERS)
		who = "your characters"
	end
	if action then return action, action.n / total, ("%s did this %d of %d times"):format(who, action.n, total) end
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

local TEXT = { bank = "put into the bank", sell = "sell", trash = "destroy" }

-- Returns { line, id, link, label, to } for this item, or nil if there is nothing to do.
local function advise(item, action, sure, reason)
	local info, label, to = item.info, action.label, action.to
	if label == "trash" and info.price > 0 then label = "sell" end
	if label == "keep" then return end
	if label == "mail" and (not to or to:lower() == UnitName("player"):lower()) then return end -- it has arrived
	local rule = label == "trash" and "bank" or label -- destroying: as protected as the bank
	if Rules.protected(rule, info, item.bag, item.slot, item.worn) then return end
	local text = label == "mail" and "mail to " .. to or TEXT[label]
	local line = ("%s -> %s (%d%%): %s"):format(info.link, text, math.floor(sure * 100), reason)
	return { line = line, id = info.id, link = info.link, label = label, to = to }
end

-- Turns the label from the model into an action, and gives the reason. The model does not
-- know whom to mail to: that is who got most of the similar items.
local function byModel(all, info, label)
	local found, kind = similar(all, info, label)
	if not found then return { label = label }, "judged from quality, level and price" end
	if label ~= "mail" then return { label = label }, ("you did this %d times with %s"):format(#found, kind) end
	local counts, best = {}, nil
	for _, e in ipairs(found) do
		if e.to then
			counts[e.to] = (counts[e.to] or 0) + 1
			if not best or counts[e.to] > counts[best] then best = e.to end
		end
	end
	return { label = label, to = best }, best and ("%s was mailed to %s %d times"):format(kind, best, counts[best])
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
				local action, reason = byModel(done.all, item.info, label)
				local found = advise(item, action, sure, reason)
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
		local action, sure, reason = byHistory(all, info.id)
		if action then
			lines[#lines + 1] = advise(item, action, sure, reason)
		elseif select(2, tally(all, info.id)) == 0 then
			if guess then table.insert(unknown, item) end
		end
	end)
	job = { all = all, lines = lines, items = unknown, report = report }
	if guess and #all < EXAMPLES then ns.print("Too little recorded for guesses: %d of %d entries.", #all, EXAMPLES) end
	if #unknown > 0 and #all >= EXAMPLES then job.model = Brain.new(all) end
	frame:Show()
end
