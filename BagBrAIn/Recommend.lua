-- /bb recommend: what to do with the items in the bags that no rule covers, judged
-- from what the player has done before with the same item. With "guess" the model
-- also judges items never handled before; only about a quarter of that is right so far.
-- It only says so and never moves anything.
local _, ns = ...
local Recommend = {}
ns.Recommend = Recommend
local Items, Contents, Actions, Rules, History, Brain = ns.Items, ns.Contents, ns.Actions, ns.Rules, ns.History, ns.Brain

-- The limits were measured, see "Acceptance" in docs/SPEC.md.
local OWN = 1       -- so often this character has to have done it with an item
local OTHERS = 2    -- or all characters together
local SHARE = 0.8   -- and so large a part of the times
local SURE = 0.7    -- how sure the model has to be
local EXAMPLES = 50 -- entries it needs to say anything
local PER_FRAME = 100 -- examples learned in one frame
local RELEARN = 0.02 -- learn again once so large a part of the examples has changed

local job     -- { guess, report, bags, choices, model, everyone, lines, items, counts, note } while making a list
local last    -- { lines, summary, bags, choices }: the last list and what it was made from
local waiting -- { guess, report }: asked for while another list was being made
local frame = CreateFrame("Frame")
frame:Hide()

-- What is usually done with so many of an item: the action, its share and the reason. If there is
-- nothing like that, nil and whether it is only missing because it was rejected.
local function usual(record, id, carried, needed, who)
	local actions, total = record.done(id, carried)
	if total < needed then return nil, false end
	for _, action in ipairs(actions) do
		if action.n / total >= SHARE then
			local rejected = record.rejected(id, action, carried)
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
local function byHistory(own, everyone, id, carried)
	local action, share, reason = usual(own, id, carried, OWN, "you")
	if action then return action, share, reason end
	local rejected = share
	action, share, reason = usual(everyone, id, carried, OTHERS, "your characters")
	if action then return action, share, reason end
	if rejected or share then return nil, "rejected" end
	return nil, select(2, everyone.done(id)) > 0 and "unclear" or "new"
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
			local same = e.label == label and sameProfession(e.family, info.family)
			for _, field in ipairs(fields) do same = same and e.f[field] == info[field] end
			if same then table.insert(found, e) end
		end
		if #found > 0 then return found, info[fields[#fields]] end
	end
end

local TEXT = { bank = "put into the bank", sell = "sell", trash = "destroy" }
-- The player does these anyway and BagBrAIn cannot help with them, so a line for each item
-- would only hide the useful ones. They are counted in the summary.
local ONLY_COUNTED = { keep = "kept", auction = "auction", craft = "craft" }

-- Returns { line, text, reason, id, link, label, to, action, carried } for this item, or nil and why
-- there is nothing to do. The label can differ from that of the action.
local function advise(item, action, sure, reason)
	local info, label, to = item.info, action.label, action.to
	if label == "trash" and info.price > 0 then label = "sell" end
	if ONLY_COUNTED[label] then return nil, ONLY_COUNTED[label] end
	local rule = { action = label == "trash" and "bank" or label, to = to } -- as protected as for the bank
	if label == "mail" and (not to or Actions.impossible(rule)) then return nil, "kept" end -- it has arrived
	if Actions.absent(rule) then return nil, "absent" end
	if item.protected(rule) then return nil, "protected" end
	local text = label == "mail" and "mail to " .. to or TEXT[label]
	local line = ("%s -> %s (%d%%): %s"):format(info.link, text, math.floor(sure * 100), reason)
	return { line = line, text = text, reason = reason, id = info.id, link = info.link, label = label, to = to, action = action, carried = item.carried }
end

-- Turns the label from the model into an action, and gives the reason. The model does not
-- know whom to mail to: that is who got most of the similar items, of those who are here.
local function byModel(everyone, info, label)
	local found, kind = similar(everyone, info, label)
	if not found then return { label = label }, "judged from quality, level and price" end
	if label ~= "mail" then return { label = label }, ("you did this %d times with %s"):format(#found, kind) end
	local counts, best = {}, nil -- counts: false for those who are not here
	for _, e in ipairs(found) do
		if e.to and counts[e.to] == nil then counts[e.to] = not Actions.absent({ action = "mail", to = e.to }) and 0 end
		if e.to and counts[e.to] then
			counts[e.to] = counts[e.to] + 1
			if not best or counts[e.to] > counts[best] then best = e.to end
		end
	end
	return { label = label, to = best }, best and ("%s was mailed to %s %d times"):format(kind, best, counts[best])
end

-- Why there is no recommendation for an item, in the order of the summary.
local REASONS = { { "rule", "with a rule" }, { "kept", "kept" },
	{ "auction", "for auction" }, { "craft", "for a profession" }, { "protected", "protected" },
	{ "absent", "recipient not here" }, { "rejected", "rejected" }, { "unclear", "unclear" }, { "new", "new" } }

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
-- What is in the bags is told by Rules.bags. This is everything else: whether to guess, what is
-- recorded and rejected, and the rules.
local function choices(guess)
	return table.concat({ guess and "guess" or "", History.state(), Rules.state() }, "\n")
end

local look
local function finish()
	local done = job
	job = nil
	frame:Hide()
	if Rules.bags() ~= done.bags or choices(done.guess) ~= done.choices then return look(done.guess, done.report) end
	for _, item in ipairs(done.items) do
		local found
		if done.model and item.reason == "new" then
			local label, sure = done.model.predict(item.features, item.info.family)
			if sure >= SURE then
				local action, reason = byModel(done.everyone, item.info, label)
				if done.everyone.rejected(item.info.id, action, item.carried) then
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

-- An item in this slot, as advise needs it.
local function describe(info, bag, slot, worn, carried)
	return { info = info, carried = carried[info.id].count, protected = Rules.protection(info, bag, slot, worn) }
end

-- What is usually done with this one item in the bags, at once and without the model. Returns the
-- same as advise, also if a rule covers the item: the player is asking about it. The reason can
-- also be one of byHistory, or "away" if it is not in the bags.
function Recommend.item(id)
	local item
	local worn, carried = Rules.worn(), Contents.of("bags")
	Items.each(ns.BAGS, function(bag, slot, info)
		if info.id == id and not item then item = describe(info, bag, slot, worn, carried) end
	end)
	if not item then return nil, "away" end
	local action, share, reason = byHistory(History.record(), History.record(true), id, item.carried)
	if not action then return nil, share end
	return advise(item, action, share, reason)
end

-- Reads everything that depends on the slots at once. The model needs many frames, and until
-- then the items can be somewhere else.
function look(guess, report)
	local bags, chosen = Rules.bags(), choices(guess)
	local everyone, own = History.record(true), History.record()
	local all = everyone.examples
	local lines, items, counts, judged, ruled = {}, {}, {}, {}, {}
	local anyNew = false
	local worn, carried = Rules.worn(), Contents.of("bags")
	Items.each(ns.BAGS, function(bag, slot, info)
		if judged[info.id] then return end
		if Rules.find(info, bag, slot, worn) then ruled[info.id] = true return end
		judged[info.id] = true
		local item = describe(info, bag, slot, worn, carried)
		local action, share, reason = byHistory(own, everyone, info.id, item.carried)
		if action then
			local found, why = advise(item, action, share, reason)
			if found then table.insert(lines, found) else add(counts, why) end
		else
			item.reason = share
			if guess and item.reason == "new" then
				anyNew = true
				item.features = History.describe(info, bag, slot)
			end
			table.insert(items, item)
		end
	end)
	for id in pairs(ruled) do if not judged[id] then add(counts, "rule") end end
	job = { guess = guess, report = report, bags = bags, choices = chosen, everyone = everyone, lines = lines, items = items, counts = counts }
	if guess and #all < EXAMPLES then job.note = ("Too little recorded for guesses: %d of %d entries."):format(#all, EXAMPLES) end
	if anyNew and #all >= EXAMPLES then job.model = modelFrom(all) end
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
	if not job and last and last.bags == Rules.bags() and last.choices == choices(guess) then
		return report(last.lines, last.summary)
	end
	Recommend.start(guess, report)
end

-- Whether the bags contain something else than in the last list. Cheap enough to ask all
-- the time: it only looks if something can have changed.
local seen = 0 -- Rules.bagEvents then
function Recommend.bagsChanged()
	if job or not last or seen == Rules.bagEvents then return false end
	seen = Rules.bagEvents
	return Rules.bags() ~= last.bags
end

-- The player does not want a recommendation. This counts as often against it as the
-- action was done so far, so it is gone at once, however clear the history is. It comes
-- back when the player has done it by hand much more often.
function Recommend.reject(found)
	local label, to, weight = found.action.label, found.action.to, 1 -- 1 for a guess
	for _, record in ipairs({ History.record(), History.record(true) }) do
		for _, action in ipairs((record.done(found.id, found.carried))) do
			if action.label == label and action.to == to then weight = math.max(weight, action.n) end
		end
	end
	found.rejection = History.reject(found.id, label, to, weight, found.carried)
end

function Recommend.unreject(found)
	History.unreject(found.rejection)
	found.rejection = nil
end
