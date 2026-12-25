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
local RELEARN = 0.02 -- learn again once so large a part of the examples has changed

local job     -- { guess, report, bags, choices, model, everyone, lines, items, counts, note } while making a list
local last    -- { lines, summary, bags, choices }: the last list and what it was made from
local waiting -- { guess, report }: asked for while another list was being made
local frame = CreateFrame("Frame")
frame:Hide()

-- An item and what was done with it. Mailing it to someone else is something else.
local function keyOf(id, action) return id .. " " .. action.label .. " " .. (action.to or "") end

-- What one or more characters did: the times something was done, and the rejections,
-- key -> { count, weight }.
local function newRecord() return { times = {}, rejected = {} } end

-- Adds one character to a record. Entries that belong together are only one time.
local function collect(record, entries, rejections)
	local last = {}
	for _, e in ipairs(entries) do
		local key = keyOf(e.id, e)
		if not last[key] or e.time - last[key] >= TOGETHER then table.insert(record.times, e) end
		last[key] = e.time
	end
	for _, r in ipairs(rejections or {}) do
		local key = keyOf(r.id, r)
		local sum = record.rejected[key] or { count = 0, weight = 0 }
		sum.count, sum.weight = sum.count + 1, sum.weight + r.weight
		record.rejected[key] = sum
	end
	return record
end

local function ownRecord() return collect(newRecord(), ns.char.history, ns.char.rejected) end

-- The profession bags an item fits into, as a bit mask: 0 for none, nil if the client does
-- not know the item. Not part of the recorded features, so older entries have it as well.
local function familyOf(e)
	if e.f.equip == "INVTYPE_BAG" or e.f.equip == "INVTYPE_QUIVER" then return 0 end -- it would say what they hold
	return GetItemFamily(e.id)
end

-- The record of the account, from the entries with the current features, and all of these
-- entries as examples for the model.
local function accountRecord()
	local all, record = {}, newRecord()
	for _, char in pairs(ns.db.chars) do
		local entries = {}
		for _, e in ipairs(char.history or {}) do
			if e.f and e.f.v == History.FEATURES then
				table.insert(entries, e)
				table.insert(all, { label = e.label, f = e.f, family = familyOf(e) })
			end
		end
		collect(record, entries, char.rejected)
	end
	return record, all
end

-- What was done with an item: key -> { label, to, n }, and the total.
local function tally(record, id)
	local actions, total = {}, 0
	for _, e in ipairs(record.times) do
		if e.id == id then
			local key = keyOf(id, e)
			actions[key] = actions[key] or { label = e.label, to = e.to, n = 0 }
			actions[key].n = actions[key].n + 1
			total = total + 1
		end
	end
	return actions, total
end

-- What is usually done with an item: the action, its share and the reason. If there is
-- nothing like that, nil and whether it is only missing because it was rejected.
local function usual(record, id, needed, who)
	local actions, total = tally(record, id)
	if total < needed then return nil, false end
	for key, action in pairs(actions) do
		if action.n / total >= SHARE then
			local rejected = record.rejected[key]
			local share = action.n / (total + (rejected and rejected.weight or 0))
			if share < SHARE then return nil, true end
			local did = action.label == "trash" and "destroyed it" or "did this" -- the advice may be to sell it
			local reason = ("%s %s %d of %d times"):format(who, did, action.n, total)
			if rejected then
				reason = reason .. ", rejected " .. (rejected.count == 1 and "once" or rejected.count .. " times")
			end
			return action, share, reason
		end
	end
	return nil, false
end

-- The same from the history of this character, else of all. Returns nil and why there
-- is nothing.
local function byHistory(own, everyone, id)
	local action, share, reason = usual(own, id, OWN, "you")
	if action then return action, share, reason end
	local rejected = share
	action, share, reason = usual(everyone, id, OTHERS, "your characters")
	if action then return action, share, reason end
	if rejected or share then return nil, "rejected" end
	return nil, select(2, tally(everyone, id)) > 0 and "unclear" or "new"
end

-- The type alone is too coarse: ink and engineering parts are both "Parts". Items for
-- different professions are never similar.
local function sameProfession(a, b)
	return not a or not b or a == 0 or b == 0 or bit.band(a, b) ~= 0
end

local function similar(everyone, info, label)
	for _, fields in ipairs({ { "type", "subtype" }, { "type" } }) do
		local found = {}
		for _, e in ipairs(everyone.times) do
			local same = e.label == label and sameProfession(familyOf(e), info.family)
			for _, field in ipairs(fields) do same = same and e.f[field] == info[field] end
			if same then table.insert(found, e) end
		end
		if #found > 0 then return found, info[fields[#fields]] end
	end
end

local TEXT = { bank = "put into the bank", sell = "sell", trash = "destroy" }

-- Returns { line, id, link, label, to, action } for this item, or nil and why there is
-- nothing to do. The label can differ from that of the action.
local function advise(item, action, sure, reason)
	local info, label, to = item.info, action.label, action.to
	if label == "trash" and info.price > 0 then label = "sell" end
	if label == "keep" then return nil, "kept" end
	if label == "mail" and (not to or to:lower() == UnitName("player"):lower()) then return nil, "kept" end -- it has arrived
	local rule = label == "trash" and "bank" or label -- destroying: as protected as the bank
	if Rules.protected(rule, info, item.bag, item.slot, item.worn) then return nil, "protected" end
	local text = label == "mail" and "mail to " .. to or TEXT[label]
	local line = ("%s -> %s (%d%%): %s"):format(info.link, text, math.floor(sure * 100), reason)
	return { line = line, id = info.id, link = info.link, label = label, to = to, action = action }
end

-- Turns the label from the model into an action, and gives the reason. The model does not
-- know whom to mail to: that is who got most of the similar items.
local function byModel(everyone, info, label)
	local found, kind = similar(everyone, info, label)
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
local REASONS = { { "rule", "with a rule" }, { "kept", "kept" }, { "protected", "protected" },
	{ "rejected", "rejected" }, { "unclear", "unclear" }, { "new", "new" } }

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

-- What the list is made from -------------------------------------------------
-- Whatever else is read for it one day has to be added here, then nobody shows an old list.
-- What is in the bags, no matter where: sorting them changes nothing.
local function contents()
	local counts, parts = {}, {}
	Items.each(ns.BAGS, function(_, _, info, count) counts[info.id] = (counts[info.id] or 0) + count end)
	for id, count in pairs(counts) do table.insert(parts, id .. "x" .. count) end
	table.sort(parts)
	return table.concat(parts, " ")
end

-- Everything else: whether to guess, what is recorded and rejected, and the rules.
local function choices(guess)
	local parts = { guess and "guess" or "", History.state() }
	for _, entry in ipairs(Rules.all()) do table.insert(parts, Rules.text(entry.rule)) end
	return table.concat(parts, "\n")
end

local look
local function finish()
	local done = job
	job = nil
	frame:Hide()
	if contents() ~= done.bags or choices(done.guess) ~= done.choices then return look(done.guess, done.report) end
	for _, item in ipairs(done.items) do
		local found
		if done.model and item.reason == "new" then
			local label, sure = done.model.predict(History.describe(item.info, item.bag, item.slot), item.info.family)
			if sure >= SURE then
				local action, reason = byModel(done.everyone, item.info, label)
				if done.everyone.rejected[keyOf(item.info.id, action)] then
					item.reason = "rejected"
				else
					found = advise(item, action, sure, reason)
				end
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
	if done.note then text = text .. " " .. done.note end
	last = { lines = done.lines, summary = text, bags = done.bags, choices = done.choices }
	local after = waiting
	waiting = nil
	if not done.report then
		for _, found in ipairs(done.lines) do ns.print("%s", found.line) end
		ns.print("%s", text)
		if #done.lines > 0 then ns.print("These are only suggestions, nothing was moved.") end
	elseif not after then
		done.report(done.lines, text)
	end
	if after then Recommend.get(after.guess, after.report) end
end

-- Learning takes many seconds, and a few more examples hardly change the model. So the last
-- one is used again as long as possible.
local learned -- { model, changes }: History.changes when it was made
local function modelFrom(all)
	if not learned or History.changes - learned.changes > RELEARN * #all then
		learned = { model = Brain.new(all), changes = History.changes }
	end
	return learned.model
end

frame:SetScript("OnUpdate", function()
	if job and (not job.model or job.model.step(PER_FRAME)) then finish() end
end)

function Recommend.active() return job ~= nil end

function look(guess, report)
	local bags, chosen = contents(), choices(guess)
	local everyone, all = accountRecord()
	local own = ownRecord()
	local lines, items, counts, judged, ruled = {}, {}, {}, {}, {}
	local anyNew = false
	local worn = Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info)
		if judged[info.id] then return end
		if Rules.find(info, bag, slot, worn) then ruled[info.id] = true return end
		judged[info.id] = true
		local item = { info = info, bag = bag, slot = slot, worn = worn }
		local action, share, reason = byHistory(own, everyone, info.id)
		if action then
			local found, why = advise(item, action, share, reason)
			if found then table.insert(lines, found) else add(counts, why) end
		else
			item.reason = share
			anyNew = anyNew or item.reason == "new"
			table.insert(items, item)
		end
	end)
	for id in pairs(ruled) do if not judged[id] then add(counts, "rule") end end
	job = { guess = guess, report = report, bags = bags, choices = chosen, everyone = everyone, lines = lines, items = items, counts = counts }
	if guess and #all < EXAMPLES then job.note = ("Too little recorded for guesses: %d of %d entries."):format(#all, EXAMPLES) end
	if guess and anyNew and #all >= EXAMPLES then job.model = modelFrom(all) end
	frame:Show()
end

-- Looks at the bags and makes a new list, also if nothing has changed. Calls report(list,
-- summary) when it is done, or prints them without report. If something changes meanwhile,
-- it looks again before it answers. Whoever asks while another list is being made gets the
-- answer after that; only the last one who has asked with report gets one.
function Recommend.start(guess, report)
	if not job then return look(guess, report) end
	if not report then return ns.print("Still thinking.") end
	waiting = { guess = guess, report = report }
end

-- The same, but answers at once with the last list if that is still right.
function Recommend.get(guess, report)
	if not job and last and last.bags == contents() and last.choices == choices(guess) then
		return report(last.lines, last.summary)
	end
	Recommend.start(guess, report)
end

-- Whether the bags contain something else than in the last list. Cheap enough to ask all
-- the time: it only looks after a bag event.
local bagEvent = false
ns.on("BAG_UPDATE", function() bagEvent = true end)
function Recommend.bagsChanged()
	if job or not last or not bagEvent then return false end
	bagEvent = false
	return contents() ~= last.bags
end

-- The player does not want a recommendation. This counts as often against it as the
-- action was done so far, so it is gone at once, however clear the history is. It comes
-- back when the player has done it by hand much more often.
function Recommend.reject(found)
	local key, weight = keyOf(found.id, found.action), 1 -- 1 for a guess
	for _, record in ipairs({ ownRecord(), (accountRecord()) }) do
		local action = tally(record, found.id)[key]
		if action then weight = math.max(weight, action.n) end
	end
	found.rejection = History.reject(found.id, found.action.label, found.action.to, weight)
end

function Recommend.unreject(found)
	History.unreject(found.rejection)
	found.rejection = nil
end
