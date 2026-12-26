-- Whom this character can mail to, see "Mail" in docs/SPEC.md. The same name on another realm
-- is somebody else.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb, wait = Test.check, Test.said, Test.link, Test.bb, Test.wait
local ns, Recipients
local function sent(...) -- a history: mailed by hand to these, cloth and twice each
	local history = {}
	for i, to in ipairs({ ... }) do
		for n = 1, 2 do table.insert(history, { id = 1, label = "mail", to = to, count = 1, time = i * 100000 + n * 5000, f = { v = 1, quality = 1, type = "Trade", subtype = "", equip = "", bind = "none", level = 1, required = 0, charLevel = 80, price = 1, stack = 20, owned = 1, usable = true } }) end
	end
	return history
end
-- Logs in there; the saved data stays unless there is new one.
local function play(name, realm, faction, db)
	local saved = db or BagBrAInDB
	Sim.reset(); Sim.latency = 0.1; Sim.player, Sim.realm, Sim.faction = name, realm, faction; BagBrAInDB = saved
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade", price = 1 }); Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon", price = 9 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28)
	ns = Test.load(); Recipients = ns.Recipients; Sim.hover(); Sim.messages = {}
end
local function rules()
	local t = {}
	for i, entry in ipairs(ns.Rules.all()) do t[i] = entry.rule.action .. ":" .. (entry.rule.to or "-") .. (entry.account and "*" or "") end
	return table.concat(t, " ")
end
local function popup() return Sim.popup and Sim.popup.text or "" end
local function visit() Sim.openMail(); wait(2); local text = popup(); Sim.closeMail(); return text end

-- Kate and Bankalt are on Alpha, Kate has mailed to Bob there. Bobby is on Beta, Hordo on Alpha is of the other faction.
local function world()
	return { chars = {
		["Kate-Alpha"] = { faction = "Horde", history = sent("Bob", "Bankalt") }, ["Bankalt-Alpha"] = { faction = "Horde" }, ["Old-Alpha"] = {},
		["Allya-Alpha"] = { faction = "Alliance", history = sent("Aldo") }, ["Bobby-Beta"] = { faction = "Horde" }, ["Mia-Beta"] = { faction = "Horde" },
	} }
end

-- who is meant
play("Kate", "Alpha", "Horde", world())
for text, want in pairs({ bank = "Bankalt", BANKALT = "Bankalt", bob = "Bob", bobb = "bobb", old = "Old", ally = "ally", aldo = "aldo", Friend = "Friend", mia = "mia" }) do check(text, Recipients.resolve(text), want) end
for _, text in ipairs({ "", "a b", "Bob2", "a|b", "level=1" }) do check("no name: " .. text, select(2, Recipients.resolve(text)), "Enter the name of the recipient.") end; check("nothing", (Recipients.resolve(nil)), nil)
check("offered", table.concat(Recipients.offer(""), " "), "Bankalt Old"); check("narrowed", table.concat(Recipients.offer("b"), " "), "Bankalt"); check("not oneself", #Recipients.offer("kate"), 0)
ns.db.chars["Bankbert-Alpha"] = {}; check("several", select(2, Recipients.resolve("bank")), "Which one do you mean: Bankalt, Bankbert?"); check("in full", Recipients.resolve("bankalt"), "Bankalt")
play("Mia", "Beta", "Horde", world()); check("a friend of another realm is a stranger here", Recipients.resolve("bob"), "Bobby"); check("nor own ones from there", Recipients.resolve("bankalt"), "bankalt")
play("Allya", "Alpha", "Alliance", world()); check("friend of the other faction", Recipients.resolve("bob"), "bob"); check("her own", Recipients.resolve("aldo"), "Aldo")

-- whether they are here
local function reach(names) local t = {}; for i, name in ipairs(names) do t[i] = tostring(Recipients.reach(name)) end; return table.concat(t, " ") end
local names = { "kate", "Bankalt", "bob", "Aldo", "Bobby", "Mia", "Old", "Nobody" }
play("Kate", "Alpha", "Horde", world()); check("on Alpha", reach(names), "me here here elsewhere elsewhere elsewhere here nil")
play("Mia", "Beta", "Horde", world()); check("on Beta", reach(names), "elsewhere elsewhere elsewhere elsewhere here me elsewhere nil")
play("Allya", "Alpha", "Alliance", world()); check("the other faction", reach(names), "elsewhere elsewhere elsewhere here elsewhere elsewhere here nil")
table.insert(ns.char.history, sent("Cid")[1]); check("just mailed to", Recipients.reach("cid"), "here"); check("said to be here", Recipients.reach("Bob", Recipients.place()), "here"); check("said to be somewhere else", Recipients.reach("Nobody", "somewhere"), "elsewhere")

-- the same person, also with umlauts: the game itself does not change their case
check("capitals", Recipients.key("BOB") == Recipients.key("bob"), true); check("umlaut", Recipients.key("Änne") == Recipients.key("änne"), true); check("others", Recipients.key("Änne") == Recipients.key("Anne"), false)
check("as the game writes it", Recipients.spell("bOB") .. Recipients.spell("äNNE") .. Recipients.spell("JÖRG"), "BobÄnneJörg")

-- a rule for all characters does not apply where its recipient is not
play("Kate", "Alpha", "Horde", world()); bb("r a account mail Bankalt type=Trade"); bb("r a account mail Bob name=sword"); bb("r a account bank type=Trade")
Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); check("at home", visit():find("Bankalt: 1.*Bob: 1") ~= nil, true)
play("Mia", "Beta", "Horde"); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); check("not asked", visit(), ""); check("nothing said", #Sim.messages, 0)
bb("r l"); check("the list says so", said("1. mail Bankalt type=trade (account, Bankalt is not here)") and said("2. mail Bob name=sword (account, Bob is not here)") and said("3. bank type=trade (account)"), true)
bb("r p"); check("the next one applies", said("3. bank type=trade (account)\nBagBrAIn: ") or said(link(1) .. " x5"), true); check("the bank gets it", (function() Sim.openBank(); wait(3); Sim.closeBank(); return GetItemCount(1) end)(), 0)
ns.UI.show("rules"); check("the window as well", Sim.shows("1. mail Bankalt type=trade (account, Bankalt is not here)"), true); ns.UI.toggle()
play("Allya", "Alpha", "Alliance"); Sim.put(0, 1, 1, 5); check("nor for the other faction", visit(), "")
play("Bankalt", "Alpha", "Horde"); Sim.put(0, 1, 1, 5); check("has arrived", visit(), ""); bb("r p"); check("stays there", said("protected: you are the recipient"), true)

-- unless there is somebody of this name here as well
play("Mia", "Beta", "Horde"); ns.db.chars["Bankalt-Beta"] = { faction = "Horde" }; Sim.put(0, 1, 1, 5); check("own character here, too", visit():find("Bankalt: 1") ~= nil, true)
play("Mia", "Beta", "Horde", world()); bb("r a account mail Bankalt type=Trade"); Sim.put(0, 1, 1, 5); check("named here by the player", visit():find("Bankalt: 1") ~= nil, true); bb("mail Bob " .. link(1)); check("own rule", visit():find("Bobby: 1") ~= nil, true)

-- differently typed names of one person: one mail; by hand it is recorded as the game writes it
play("Kate", "Alpha", "Horde", { chars = {} }); bb("r a mail Zoe type=Trade"); bb("r a mail zOE type=Weapon"); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); check("one mail", visit():find("Zoe: 2") ~= nil, true)
play("Kate", "Alpha", "Horde", { chars = {} }); Sim.put(0, 1, 1, 5); Sim.openMail(); PickupContainerItem(0, 1); ClickSendMailItemButton(1); SendMail("zOE", "x", ""); wait(2); check("recorded", ns.char.history[1].to, "Zoe"); Sim.closeMail(); check("known now", Recipients.resolve("ZOE"), "Zoe")

-- it is left alone there: neither replaced, nor done, nor given to a character
play("Kate", "Alpha", "Horde", world()); Sim.put(0, 1, 1, 20); bb("mail Bankalt " .. link(1) .. " 5 account"); Sim.openMail(); wait(2); Sim.answer(true); wait(3); Sim.closeMail(); check("carried out", rules(), "")
bb("mail Bankalt " .. link(1) .. " 9 account"); ns.Quota.moved({ rule = ns.db.rules[1], n = 9 }, 0)
play("Mia", "Beta", "Horde"); visit(); check("not done", rules(), "mail:Bankalt*"); bb("r character 1"); check("not given", rules(), "mail:Bankalt*"); check("says why", said("Left for the account, because Bankalt is not here: mail Bankalt 9"), true)
bb("r character all"); check("nor with all", rules(), "mail:Bankalt*"); bb("mail Bobby " .. link(1) .. " account"); check("not replaced", rules(), "mail:Bobby* mail:Bankalt*"); check("nothing said about it", said("Replaced"), false)
bb("mail Mina " .. link(1) .. " account"); check("one that applies is", rules(), "mail:Mina* mail:Bankalt*"); check("and named", said("Replaced: mail Bobby"), true)
play("Kate", "Alpha", "Horde"); Sim.put(0, 1, 1, 20); check("back home it applies", visit():find("Bankalt: 1") ~= nil, true)
bb("r a account mail Rob quality=white"); play("Mia", "Beta", "Horde"); bb("r a account mail Rob quality=white"); check("the same words, another Rob", rules(), "mail:Mina* mail:Bankalt* mail:Rob* mail:Rob*"); bb("r a account mail Rob quality=white"); check("but not twice here", #ns.db.rules, 4); check("which one", said("it is number 4."), true)

-- rules from before: for an own character as above; for somebody unknown nobody can tell, so it still asks
local function old(to) return { action = "mail", to = to, conditions = { { "type", "=", "trade" } } } end
local saved = world(); saved.rules = { old("Bankalt"), old("Nobody") }; play("Mia", "Beta", "Horde", saved); Sim.put(0, 1, 1, 5); check("old rules", visit():find("Nobody: 1") ~= nil, true); check("only that", visit():find("Bankalt"), nil)
saved = world(); saved.chars["Mia-Beta"].rules = { old("Bankalt") }; play("Mia", "Beta", "Horde", saved); Sim.put(0, 1, 1, 5); check("an old one of this character is for here", visit():find("Bankalt: 1") ~= nil, true)
bb("r account 1"); play("Kate", "Alpha", "Horde"); check("there it is somebody else", ns.db.rules[1].where ~= Recipients.place(), true)

-- recommendations name only those who are here
local function recommend() bb("rec"); assert(Sim.run(function() return not ns.Recommend.active() end, 30)) end
play("Mia", "Beta", "Horde", { chars = { ["Kate-Alpha"] = { faction = "Horde", history = sent("Bankalt") }, ["Bankalt-Alpha"] = { faction = "Horde" } } }); Sim.put(0, 1, 1); recommend()
check("not somebody of another realm", said("mail to"), false); check("says why", said("No recommendations for 1 item: 1 recipient not here."), true)
local many = {}; for _ = 1, 30 do for _, e in ipairs(sent("Bankalt")) do table.insert(many, e) end end; for i, e in ipairs(sent("Bobby", "Bobby")) do table.insert(many, e) end
play("Mia", "Beta", "Horde", { chars = { ["Kate-Alpha"] = { faction = "Horde", history = many }, ["Bankalt-Alpha"] = { faction = "Horde" }, ["Bobby-Beta"] = {} } }); Sim.defineItem(7, { name = "Silk", stack = 20, type = "Trade", price = 1 }); Sim.put(0, 1, 7)
bb("rec guess"); assert(Sim.run(function() return not ns.Recommend.active() end, 60)); check("a guess neither", said("Trade was mailed to Bobby 4 times"), true)
play("Kate", "Alpha", "Horde", { chars = { ["Kate-Alpha"] = { faction = "Horde", history = sent("Bankalt") }, ["Bankalt-Alpha"] = { faction = "Horde" } } })
play("Olga", "Alpha", "Horde"); Sim.put(0, 1, 1); recommend(); check("on the right one", said("mail to Bankalt (100%): your characters did this 2 of 2 times"), true)

Test.done()
