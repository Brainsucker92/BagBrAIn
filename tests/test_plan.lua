-- A plan has to hold until the last move: right before every move the rule is looked at
-- again, at every place, see "Rules" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, wait = Test.check, Test.said, Test.link, Test.wait
local ns

local function carried() local n = 0; for slot = 1, 12 do local id, count = Sim.get(0, slot); if id == 1 then n = n + count end end return n end
local function run(what, seconds) assert(Sim.run(what, seconds or 20), "did not happen") end
local function bags(...) for slot, count in ipairs({ ... }) do Sim.put(0, slot, 1, count) end end
local function moving() return Sim.moving() > 0 end
local function times(text) local n = 0; for _, message in ipairs(Sim.messages) do if message:find(text, 1, true) then n = n + 1 end end return n end
local function question() Sim.openMail(); run(function() return Sim.popup end) end
local function agree() question(); Sim.answer(true) end

-- until: goes on until the plan is made and its last move is still to come. after: what the
-- player carries if that move does not follow, done: if it does.
local cases = {
	{ "bank deposit", "bank deposit %s always", until_ = function() bags(20, 20); Sim.openBank(); run(moving) end, after = 20, done = 0, close = Sim.closeBank },
	{ "bank withdraw", "bank stock %s 40", until_ = function() Sim.put(-1, 1, 1, 20); Sim.put(-1, 2, 1, 20); Sim.openBank(); run(moving) end, after = 20, done = 40, into = true, close = Sim.closeBank },
	{ "guild deposit", "guild deposit %s always", until_ = function() bags(20, 20); Sim.openGuildBank(); run(moving) end, after = 20, done = 0, close = Sim.closeGuildBank },
	{ "guild withdraw", "guild withdraw %s 40 always", until_ = function() Sim.put(101, 1, 1, 20); Sim.put(101, 2, 1, 20); Sim.openGuildBank(); run(moving) end, after = 20, done = 40, into = true, close = Sim.closeGuildBank },
	{ "vendor, splitting", "vendor sell %s 5", until_ = function() bags(20); Sim.openMerchant(); run(moving) end, after = 20, done = 15, close = Sim.closeMerchant },
	{ "mail, asking", "mail Bob %s always", until_ = function() bags(20); question() end, after = 20, done = 0, close = Sim.closeMail },
	{ "mail, asking about a part", "mail Bob %s 5", until_ = function() bags(20); question() end, after = 20, done = 15, close = Sim.closeMail, whole = true },
	{ "mail, splitting", "mail Bob %s 5", until_ = function() bags(20); agree(); run(moving) end, after = 20, done = 15, close = Sim.closeMail },
	{ "mail, attached", "mail Bob %s always", until_ = function() bags(20); agree(); run(function() return GetSendMailItemLink(1) end) end, after = 20, done = 0, close = Sim.closeMail },
	{ "mail, refused once", "mail Bob %s always", until_ = function()
		bags(20); Sim.mailFails, Sim.mailError, Sim.failTimes = true, ERR_MAIL_DATABASE_ERROR, 1; agree(); run(function() return said("Trying again") end)
	end, after = 20, done = 0, close = Sim.closeMail },
}

local changes = {
	{ "nothing", function() end },
	{ "rule removed", function() SlashCmdList.BAGBRAIN("rule remove 1") end, why = "the rule has been removed" },
	{ "another rule goes first", function() ns.Request.save({ action = "never", conditions = { { "item", "=", 1 } }, first = true }) end, why = "the rule does not apply any more" },
	{ "equipment set", function() Sim.sets = { { name = "PvP", items = { [16] = 1 } } } end, why = "it is protected (equipment set)", out = true },
}

for _, case in ipairs(cases) do
	for _, change in ipairs(changes) do
		local name = case[1] .. ", " .. change[1] .. ": "
		ns = Test.places(); Sim.latency = 0.5; SlashCmdList.BAGBRAIN(case[2]:format(link(1))); local rule = ns.char.rules[1]; assert(rule, case[2])
		case.until_(); Sim.messages = {}; change[2](); if Sim.popup then Sim.answer(true) end; Sim.messages = {}
		run(function() return not Test.busy() end, 40); wait(2)
		local stays = change.why and not (change.out and case.into)
		check(name .. "carried", carried(), stays and case.after or case.done); if change.why then check(name .. "says why, once", times(change.why), stays and 1 or 0) end
		if stays and case.whole then check(name .. "not split", Sim.stats.requests, 0) end
		if stays and change.why ~= "the rule has been removed" then check(name .. "rule stays", ns.Rules.number(rule) ~= nil, true) end
		check(name .. "nothing attached", GetSendMailItemLink(1), nil); check(name .. "clean", Sim.stats.rejected + Sim.stats.busy, 0)
		case.close(); wait(1); check(name .. "over", ns.Turn.busy(), nil); check(name .. "not by hand", #ns.char.history, 0)
	end
end

-- What was already so when the plan was made is no news: one of two swords is bound.
local function swords() ns = Test.places(); Sim.latency = 0.5; Sim.put(0, 1, 2); Sim.put(0, 2, 2, 1, nil, ITEM_SOULBOUND) end
swords(); SlashCmdList.BAGBRAIN("guild deposit " .. link(2) .. " always"); Sim.messages = {}; Sim.openGuildBank(); Test.finish(); Sim.closeGuildBank()
check("bound stays", Sim.get(0, 2), 2); check("the other goes", Sim.get(0, 1), nil); check("silent", said("topped"), false)
-- Two rules for the same place, one for each of them: both apply.
swords(); SlashCmdList.BAGBRAIN("rule add bank bind=soulbound"); SlashCmdList.BAGBRAIN("rule add bank bind=none"); Sim.openBank(); Test.finish()
check("both go", (Sim.get(0, 1) or 0) + (Sim.get(0, 2) or 0), 0); check("no complaint", said("topped"), false)
-- What stays is named once, however often the rest of the mail is tried again.
ns = Test.places(); SlashCmdList.BAGBRAIN("rule add mail Bob type=Trade"); bags(20, 10); question(); Sim.put(0, 2, 1, 9); Sim.messages = {}
Sim.mailFails, Sim.mailError, Sim.failTimes = true, ERR_MAIL_DATABASE_ERROR, 2; Sim.answer(true); run(function() return #Sim.sentMail == 1 end, 60); check("named once", times("it has been moved or changed"), 1); check("the rest is sent", carried(), 9)
-- A new rule for the same place takes over with its own number.
ns = Test.places(); Sim.latency = 0.5; SlashCmdList.BAGBRAIN("rule add bank type=Trade"); bags(20, 20, 20); Sim.openBank(); run(moving)
SlashCmdList.BAGBRAIN("bank deposit " .. link(1) .. " 5"); Test.finish(); check("one stack and five", carried(), 35); check("done", said("Done, rule removed"), true)

-- The number to keep or to have is right at the end, at whatever moment the player uses some or gets
-- more. Only what is already on its way then cannot be taken back.
local function has(id) local n = 0; for slot = 1, 12 do local other, count = Sim.get(0, slot); if other == id then n = n + count end end return n end
local function change(n) -- to the potions in the bags; false if the game does not let the player use any now
	if n > 0 then for slot = 12, 1, -1 do if not Sim.get(0, slot) then Sim.put(0, slot, 4, n); Sim.fire("BAG_UPDATE", 0); return true end end end
	for slot = 1, 12 do
		local id, count = Sim.get(0, slot); local _, _, locked = GetContainerItemInfo(0, slot)
		if id == 4 and not locked and count > -n then Sim.put(0, slot, 4, count + n); Sim.fire("BAG_UPDATE", 0); return true end
	end
	return false
end
local function stocked(bag) for slot = 1, 10 do Sim.put(bag, slot, 4, 10) end end
local function carrying() for slot = 1, 5 do Sim.put(0, slot, 4, 20) end; Sim.put(0, 6, 4, 10); Sim.put(0, 7, 4, 10) end
local counted = { -- the command, what is there, and how many the player should have at the end
	{ "bank deposit", "bank deposit potion keep 20", carrying, Sim.openBank, 20 }, { "bank stock, too many", "bank stock potion 20", carrying, Sim.openBank, 20 },
	{ "guild deposit", "guild deposit potion keep 20 always", carrying, Sim.openGuildBank, 20 }, { "vendor", "vendor sell potion keep 20", carrying, Sim.openMerchant, 20, sold = true },
	{ "bank stock, too few", "bank stock potion 60", function() stocked(-1) end, Sim.openBank, 60, into = true },
	{ "guild withdraw", "guild withdraw potion 60 always", function() stocked(101) end, Sim.openGuildBank, 60, into = true },
}
for _, case in ipairs(counted) do
	local name, command, fill, open, want = unpack(case)
	for _, n in ipairs({ -6, 20 }) do
		local late, checked = 0, 0
		for moment = 0, 16 do
			ns = Test.places(); Sim.latency = 0.3; if case.into then Sim.put(0, 12, 4, 6) end; fill();
			SlashCmdList.BAGBRAIN((command:gsub("potion", link(4)))); assert(ns.char.rules[1], command); open(); wait(moment * 0.15)
			local start, sent, changed = ns.Moves.start, 0, change(n); ns.Moves.start = function(...) sent = sent + 1; return start(...) end
			Test.finish()
			-- Nothing was sent after that, and it had to be: it was too late.
			local right = has(4) == want or case.sold and n > 0 and has(4) == want + n
			if changed and not right and sent == 0 then late = late + 1 elseif changed then checked = checked + 1; check(name .. ", " .. n .. " after " .. moment * 0.15, right and want or has(4), want) end
		end
		check(name .. ", " .. n .. ": in time", checked >= (case.sold and 3 or 6), true) -- the vendor takes all at once
	end
end

-- Stopped while the last items are on their way: nothing was left out, so there is nothing to say.
ns = Test.places(); Sim.latency = 0.5; bags(20); SlashCmdList.BAGBRAIN("rule add bank keep 5 type=Trade"); Sim.openBank(); run(moving); SlashCmdList.BAGBRAIN("stop"); Sim.messages = {}; Test.finish()
check("moved all the same", carried(), 5); check("not called stopped", said("Stopped"), false)

-- A number that was asked for stays that number, and a kind of item is counted with all its copies.
ns = Test.places(); Sim.latency = 0.5; carrying(); SlashCmdList.BAGBRAIN("bank deposit potion 50"); Sim.openBank(); run(moving); change(-6); Test.finish(); check("fifty", has(4), 120 - 6 - 50)
for _, place in ipairs({ "bank", "guild" }) do
	ns = Test.places(); Sim.put(0, 1, 2, 1, "9:0:0:0:0:0:0"); Sim.put(place == "bank" and -1 or 101, 1, 2); Sim.put(0, 2, 1, 5)
	SlashCmdList.BAGBRAIN((place == "bank" and "bank stock " or "guild withdraw ") .. link(2) .. " 1 always"); SlashCmdList.BAGBRAIN(place .. " deposit " .. link(1))
	if place == "bank" then Sim.openBank() else Sim.openGuildBank() end; Test.finish(); check(place .. ": the enchanted one is enough", has(2), 1); check(place .. ": it was looked at", has(1), 0)
	Sim.put(0, 1); if place == "bank" then Sim.closeBank(); Sim.openBank() else Sim.closeGuildBank(); Sim.openGuildBank() end; Test.finish(); check(place .. ": now it is needed", has(2), 1)
end

Test.done()
