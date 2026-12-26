-- The stacks for a vendor or a mail, from the plan until they may go: see "Rules" and "Mail" in
-- docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb, finish = Test.check, Test.said, Test.link, Test.bb, Test.finish
local ns, Stacks
-- Cloth in the first slots; plan: what the rule wants to mail, before the question is answered.
local function setup(rule, ...)
	ns = Test.places(); Stacks = ns.Stacks; Sim.setBag(0, 16)
	for slot, count in ipairs({ ... }) do Sim.put(0, slot, 1, count) end
	bb(rule); Sim.messages = {}
	return Stacks.plan(rule:match("^mail") and "mail" or "vendor")
end
local function sizes(stacks) local t = {}; for i, s in ipairs(stacks) do t[i] = s.n end; return table.concat(t, " ") end
local function ready(stacks) assert(Sim.run(function() return Stacks.ready(stacks) end, 60)); return sizes(stacks) end
local function whole(stacks) for _, s in ipairs(stacks) do local id, count = Sim.get(s.bag, s.slot); if id ~= s.info.id or count ~= s.n or s.count ~= s.n then return false end end; return true end
local function told() local t = {}; for i, m in ipairs(Sim.messages) do t[i] = m:gsub("^.-|r: ", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", "") end; return table.concat(t, "; ") end
local KEEP = "mail Bob cloth keep "

-- nothing has changed: exactly the plan, each in a slot of its own
local plan = setup(KEEP .. "10", 20, 10); check("planned", sizes(plan), "20"); check("ready", ready(plan), "20"); check("no split", Sim.stats.requests, 0); check("silent", told(), ""); check("valid", Stacks.valid(plan), true)
plan = setup(KEEP .. "4", 20, 20, 3); check("one is split", sizes(plan), "20 19"); check("as planned", ready(plan), "20 19"); check("both whole", whole(plan), true); check("one split", Sim.stats.requests, 1); check("still silent", told(), "")

-- the player has used some meanwhile: the number to keep stays, and never more goes than agreed
plan = setup(KEEP .. "10", 20, 10); Sim.put(0, 2); check("counted again", ready(plan), "10"); check("whole", whole(plan), true); check("says what stays", told(), "Not mailed, you keep 10 of them: [Cloth] x10"); check("ten left for the player", GetItemCount(1) - plan[1].count, 10)
plan = setup(KEEP .. "10", 20, 10); Sim.put(0, 3, 1, 15); check("not more than agreed", ready(plan), "20"); check("no word about it", told(), "")
plan = setup(KEEP .. "10", 10, 10, 10); check("two", sizes(plan), "10 10"); Sim.put(0, 3); check("one", ready(plan), "10"); check("no split needed", Sim.stats.requests, 0); Sim.put(0, 2); check("none", ready(plan), ""); check("each time", told(), "Not mailed, you keep 10 of them: [Cloth] x10; Not mailed, you keep 10 of them: [Cloth] x10")
plan = setup(KEEP .. "10", 20, 20, 15, 5); check("three", sizes(plan), "20 20 10"); Sim.put(0, 4, 1, 1); Sim.put(0, 3, 1, 3); check("a changed one is out, the rest is counted", ready(plan), "20 14"); check("both reasons", told(), "Not mailed, it has been moved or changed: [Cloth] x10; Not mailed, you keep 10 of them: [Cloth] x6")
plan = setup(KEEP:gsub("keep ", "") .. "5", 20, 10); Sim.put(0, 2); check("a number is a number", ready(plan), "5"); plan = setup((KEEP:gsub("keep ", "")), 20, 10); Sim.put(0, 2); check("all are all", ready(plan), "20")

plan = setup(KEEP .. "20", 10, 10, 10, 10, 10); Sim.put(0, 4); Sim.put(0, 5); check("two of three stay", ready(plan), "10"); check("one sentence", told(), "Not mailed, you keep 20 of them: [Cloth] x20")

-- numbers for several people from one stack: the slot can show the last split a moment later
setup("mail Ann cloth 1", 12); bb("mail Bob cloth 3"); bb("mail Cid cloth 2"); plan = Stacks.plan("mail"); check("for three", sizes(plan), "1 3 2"); Sim.messages = {}
Sim.run(function() Stacks.ready(plan); return not plan[1].from end); Sim.run(function() return Sim.inFlight() == 0 end); Sim.put(0, 1, 1, 11); for _ = 1, 20 do Stacks.ready(plan); Sim.step() end; check("waits for it", sizes(plan) .. told(), "1 3 2")
Sim.put(0, 1, 1, 8); check("then goes on", ready(plan), "1 3 2"); check("each of its own", whole(plan), true)

-- while the split is under way as well, and after it is ready
plan = setup(KEEP .. "4", 20, 20, 3); Sim.latency = 1; Stacks.ready(plan); check("under way", Sim.inFlight(), 1); Sim.put(0, 3); check("the split first", ready(plan), "20 16"); check("whole again", whole(plan), true); check("told", told(), "Not mailed, you keep 4 of them: [Cloth] x3")
plan = setup(KEEP .. "10", 20, 10); ready(plan); Sim.put(0, 2); check("not valid any more", Stacks.valid(plan), false); check("made right", ready(plan), "10"); check("valid again", Stacks.valid(plan), true)
plan = setup(KEEP .. "10", 20, 10); ready(plan); bb("rule remove 1"); check("no rule", Stacks.valid(plan), false); Sim.messages = {}; check("nothing goes", ready(plan), ""); check("why", told(), "Not mailed, the rule has been removed: [Cloth] x20")

-- in the game: the question is open, or the first mail is on its way
setup(KEEP .. "10", 20, 10); Sim.openMail(); finish(); check("asks for twenty", said("x20"), true); Sim.put(0, 2); Sim.answer(true); finish(); check("mailed ten", Sim.sentMail[1].count .. " " .. GetItemCount(1), "1 10"); check("said so", said("Mailed to Bob: " .. link(1) .. " x10"), true)
setup(KEEP .. "10 always", 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 10); Sim.openMail(); finish(); check("two mails", Sim.popup.text:find("Bob: 12.*Bob: 1") ~= nil, true); Sim.answer(true); Sim.run(function() return #Sim.sentMail == 1 end); Sim.put(0, 14); finish(); check("the second is smaller", #Sim.sentMail .. " " .. GetItemCount(1), "2 10")
setup(KEEP .. "10", 20, 10); Sim.openMail(); finish(); Sim.answer(true); Sim.run(function() return GetSendMailItemLink(1) end); Sim.put(0, 2); finish(); check("attached already", #Sim.sentMail .. " " .. GetItemCount(1), "1 10")

-- the vendor counts again after splitting
plan = setup("vendor sell cloth keep 4", 20, 20, 3); Sim.latency = 1; Sim.openMerchant(); Sim.run(function() return Sim.inFlight() == 1 end); Sim.put(0, 3); finish(); check("sold", GetItemCount(1), 4); check("the vendor's word", told():find("Not sold, you keep 4 of them: [Cloth] x3", 1, true) ~= nil, true)

Test.done()
