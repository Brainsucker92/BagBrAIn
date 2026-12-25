-- /bb recommend: what to do with the items in the bags that no rule covers, judged
-- from what the player has done before with the same item. With "guess" the model
-- also judges items never handled before; only about a quarter of that is right so far.
-- It only says so and never moves anything.
local _, ns = ...
local Recommend = {}
ns.Recommend = Recommend
local Items, Rules, History, Brain = ns.Items, ns.Rules, ns.History, ns.Brain

-- The limits were measured, see "Acceptance" in docs/SPEC.md.
local OWN = 1       -- so often this character has to have done it with an item
local OTHERS = 2    -- or all characters together
local SHARE = 0.8   -- and so large a part of the times
local TOGETHER = 600 -- the same again within this time counts as once, such as several stacks
local SURE = 0.7    -- how sure the model has to be
local EXAMPLES = 50 -- entries it needs to say anything
local PER_FRAME = 100 -- examples learned in one frame

local job -- { model, times, lines, items, counts, report } while the model is learning
local frame = CreateFrame("Frame")
frame:Hide()

-- Mailing an item to someone else is something else.
local function actionOf(e) return e.label .. " " .. (e.to or "") end

-- Adds the entries of one character to times. What belongs together is only one.
local function collect(times, entries)
	local last = {}
	for _, e in ipairs(entries) do
		local key = e.id .. " " .. actionOf(e)
		if not last[key] or e.time - last[key] >= TOGETHER then table.insert(times, e) end
		last[key] = e.time
	end
	return times
end

-- What the account has recorded with the current features: every entry, as examples for
-- the model, and the times something was done.
local function history()
	local all, times = {}, {}
	for _, char in pairs(ns.db.chars) do
		local entries = {}
		for _, e in ipairs(char.history or {}) do
			if e.f and e.f.v == History.FEATURES then
				table.insert(entries, e)
				table.insert(all, e)
			end
		end
		collect(times, entries)
	end
	return all, times
end

-- What was done with an item: a list of { label, to, n }, and the total.
local function tally(list, id)
	local actions, total = {}, 0
	for _, e in ipairs(list) do
		if e.id == id then
			local key = actionOf(e)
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
-- Otherwise nil and whether there is any.
local function byHistory(own, times, id)
	local actions, total = tally(own, id)
	local action = clear(actions, total, OWN)
	local who = "you"
	if not action then
		actions, total = tally(times, id)
		action = clear(actions, total, OTHERS)
		who = "your characters"
	end
	if not action then return nil, total > 0 end
	local did = action.label == "trash" and "destroyed it" or "did this" -- the advice may be to sell it
	return action, action.n / total, ("%s %s %d of %d times"):format(who, did, action.n, total)
end

local function similar(times, info, label)
	for _, fields in ipairs({ { "type", "subtype" }, { "type" } }) do
		local found = {}
		for _, e in ipairs(times) do
			local same = e.label == label
			for _, field in ipairs(fields) do same = same and e.f[field] == info[field] end
			if same then table.insert(found, e) end
		end
		if #found > 0 then return found, info[fields[#fields]] end
	end
end

local TEXT = { bank = "put into the bank", sell = "sell", trash = "destroy" }

-- Returns { line, id, link, label, to } for this item, or nil and why there is nothing to do.
local function advise(item, action, sure, reason)
	local info, label, to = item.info, action.label, action.to
	if label == "trash" and info.price > 0 then label = "sell" end
	if label == "keep" then return nil, "kept" end
	if label == "mail" and (not to or to:lower() == UnitName("player"):lower()) then return nil, "kept" end -- it has arrived
	local rule = label == "trash" and "bank" or label -- destroying: as protected as the bank
	if Rules.protected(rule, info, item.bag, item.slot, item.worn) then return nil, "protected" end
	local text = label == "mail" and "mail to " .. to or TEXT[label]
	local line = ("%s -> %s (%d%%): %s"):format(info.link, text, math.floor(sure * 100), reason)
	return { line = line, id = info.id, link = info.link, label = label, to = to }
end

-- Turns the label from the model into an action, and gives the reason. The model does not
-- know whom to mail to: that is who got most of the similar items.
local function byModel(times, info, label)
	local found, kind = similar(times, info, label)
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

-- Why there is no recommendation for an item, in the order of the summary.
local REASONS = { { "rule", "with a rule" }, { "kept", "kept" }, { "protected", "protected" }, { "unclear", "unclear" }, { "new", "new" } }

-- "3 recommendations for 71 items. The others: 29 kept, 25 unclear, 14 new."
local function summary(lines, counts)
	local parts, others = {}, 0
	for _, reason in ipairs(REASONS) do
		local n = counts[reason[1]]
		if n then
			table.insert(parts, n .. " " .. reason[2])
			others = others + n
		end
	end
	local items = #lines + others
	if items == 0 then return "No recommendations, your bags are empty." end
	local text = ("%s recommendation%s for %d item%s"):format(#lines > 0 and #lines or "No", #lines == 1 and "" or "s", items, items == 1 and "" or "s")
	if others == 0 then return text .. "." end
	return text .. (#lines > 0 and ". The others: " or ": ") .. table.concat(parts, ", ") .. "."
end

local function add(counts, reason) counts[reason] = (counts[reason] or 0) + 1 end

local function finish()
	local done = job
	job = nil
	frame:Hide()
	for _, item in ipairs(done.items) do
		local found
		if done.model and item.reason == "new" then
			local label, sure = done.model.predict(History.describe(item.info, item.bag, item.slot))
			if sure >= SURE then
				local action, reason = byModel(done.times, item.info, label)
				found = advise(item, action, sure, reason)
			end
		end
		if found then
			found.line = "guess: " .. found.line
			table.insert(done.lines, found)
		else
			add(done.counts, item.reason)
		end
	end
	local text = summary(done.lines, done.counts)
	if done.report then return done.report(done.lines, text) end
	for _, found in ipairs(done.lines) do ns.print("%s", found.line) end
	ns.print("%s", text)
	if #done.lines > 0 then ns.print("These are only suggestions, nothing was moved.") end
end

frame:SetScript("OnUpdate", function()
	if job and (not job.model or job.model.step(PER_FRAME)) then finish() end
end)

function Recommend.active() return job ~= nil end

-- Prints what it finds, or calls report(list, summary).
function Recommend.start(guess, report)
	if job then return ns.print("Still thinking.") end
	local all, times = history()
	local own = collect({}, ns.char.history)
	local lines, items, counts, judged, ruled = {}, {}, {}, {}, {}
	local anyNew = false
	local worn = Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info)
		if judged[info.id] then return end
		if Rules.find(info, bag, slot, worn) then ruled[info.id] = true return end
		judged[info.id] = true
		local item = { info = info, bag = bag, slot = slot, worn = worn }
		local action, share, reason = byHistory(own, times, info.id)
		if action then
			local found, why = advise(item, action, share, reason)
			if found then table.insert(lines, found) else add(counts, why) end
		else
			item.reason = share and "unclear" or "new"
			anyNew = anyNew or item.reason == "new"
			table.insert(items, item)
		end
	end)
	for id in pairs(ruled) do if not judged[id] then add(counts, "rule") end end
	job = { times = times, lines = lines, items = items, counts = counts, report = report }
	if guess and #all < EXAMPLES then ns.print("Too little recorded for guesses: %d of %d entries.", #all, EXAMPLES) end
	if guess and anyNew and #all >= EXAMPLES then job.model = Brain.new(all) end
	frame:Show()
end
