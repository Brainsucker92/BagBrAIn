-- Request.lua: the same request gives the same rule or the same refusal, from a command and
-- from the window.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link = Test.check, Test.said, Test.link
local ns, Request
local function setup()
	Sim.reset(); BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 1 }); Sim.defineItem(2, { name = "Sword", price = 9 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.put(0, 1, 1, 5)
	ns = Test.load(); Request = ns.Request
	BagBrAInDB.chars["Sellbert-" .. GetRealmName()] = {}; BagBrAInDB.chars["Selma-" .. GetRealmName()] = {}
	Sim.messages = {}
end
local function text(saved) return saved and ns.Rules.text(saved.rule):gsub(" ?item=.*|r", "") or nil end

-- what becomes of it
local function gives(want, fields) setup(); fields.id = fields.id or 1; check(want, text(Request.save(fields)), want); check(want .. " saved", #ns.char.rules, 1) end
gives("bank once", { what = "bank deposit" }); gives("bank 5 once", { what = "bank deposit", amount = 5 }); gives("bank keep 3", { what = "bank deposit", keep = 3, always = true })
gives("take 5 once", { what = "bank withdraw", amount = 5 }); gives("stock 5", { what = "bank withdraw", amount = 5, always = true }); gives("take 1 once", { what = "bank withdraw", id = 2 })
gives("stock 5", { what = "bank stock", amount = 5 }); gives("reserve 5", { what = "bank reserve", amount = 5 }); gives("guild tab 1 once", { what = "guild deposit" })
gives("fetch 5 once", { what = "guild withdraw", amount = 5 }); gives("fetch 5 tab 2", { what = "guild withdraw", amount = 5, tab = 2, always = true })
gives("sell once", { what = "vendor sell" }); gives("mail Sellbert once", { what = "mail", to = "sellb" }); gives("mail Bob once", { what = "mail", to = "Bob" }); gives("never", { what = "never" })

-- what is refused: nothing is saved, nothing printed
local function refuses(want, fields)
	setup(); if fields.id == nil then fields.id = 1 end
	local saved, problem = Request.save(fields)
	check(want .. " refused", saved, nil); check(want, tostring(problem):find(want, 1, true) ~= nil, true); check(want .. " not saved", #ns.char.rules, 0); check(want .. " silent", #Sim.messages, 0)
end
refuses("Choose an item", { what = "bank deposit", id = false }); refuses("Enter the number", { what = "bank withdraw" }); refuses("Enter the number", { what = "bank stock", id = 2 })
refuses("at least 1", { what = "bank deposit", amount = 0 }); refuses("one time only", { what = "vendor sell", amount = 2, always = true }); refuses("either", { what = "mail", to = "Bob", amount = 2, keep = 2 })
refuses("'keep' cannot", { what = "bank stock", amount = 2, keep = 2 }); refuses("only be used for the guild bank", { what = "bank deposit", tab = 2 }); refuses("no tab 0", { what = "guild deposit", tab = 0 })
refuses("Enter the name", { what = "mail" }); refuses("Sellbert, Selma", { what = "mail", to = "Sel" })

-- the window does not say "saved" if nothing was, and keeps what was entered
local function window() ns.UI.show("rules"); PickupContainerItem(0, 1); BagBrAInSlot.scripts.OnReceiveDrag(BagBrAInSlot) end
local shows = Sim.shows -- also the line at the bottom of the window
setup(); window(); ns.RuleUI.select("mail"); BagBrAInTo:SetText("Sel"); Sim.messages = {}; ns.RuleUI.add()
check("not saved", #ns.char.rules, 0); check("the window says why", shows("Sellbert, Selma"), true); check("does not say saved", shows("Rule saved."), false); check("entry kept", BagBrAInTo:GetText(), "Sel")
BagBrAInTo:SetText("Selm"); ns.RuleUI.add(); check("item kept, now saved", ns.char.rules[1].to, "Selma"); check("says saved", shows("Rule saved."), true)

-- a friend whose name begins like that of an own character: known once something was mailed there by hand
setup(); BagBrAInDB.chars["Bobby-" .. GetRealmName()] = { history = { { id = 1, label = "mail", to = "Bob", count = 1, time = 1 }, { id = 1, label = "sell", count = 1, time = 1 } } }
check("the friend", Request.rule({ what = "mail", id = 1, to = "bob" }).to, "Bob"); check("the own character", Request.rule({ what = "mail", id = 1, to = "bobb" }).to, "Bobby"); check("in full", Request.rule({ what = "mail", id = 1, to = "bobby" }).to, "Bobby")

-- every rule that is replaced is named, in the order they had
setup(); for _, name in ipairs({ "Ann", "Bob", "Cid" }) do SlashCmdList.BAGBRAIN("mail " .. name .. " " .. link(1) .. " 2") end
Sim.messages = {}; SlashCmdList.BAGBRAIN("vendor sell " .. link(1)); check("replaces all", #ns.char.rules, 1)
for i, name in ipairs({ "Ann", "Bob", "Cid" }) do check("names " .. name, (Sim.messages[i] or ""):find("Replaced: mail " .. name, 1, true) ~= nil, true) end
Sim.messages = {}; SlashCmdList.BAGBRAIN("bank deposit " .. link(2)); check("nothing replaced", said("Replaced"), false)

-- the name is completed for groups as well, and "never" goes first
setup(); SlashCmdList.BAGBRAIN("rule add mail sellb quality=white"); check("completed", ns.char.rules[1].to, "Sellbert")
SlashCmdList.BAGBRAIN("rule add mail sel quality=grey"); check("unclear", #ns.char.rules, 1); check("asks", said("Which one do you mean: Sellbert, Selma?"), true)
local never = ns.Reader.group("never quality=white"); never.first = true; Request.save(never); check("first", ns.char.rules[1].action, "never")

-- groups: the text, the fields of the tab and the form for one item are refused with the same words
local ANY = { { "quality", "=", 1 } }
local function group(want, words, fields)
	setup(); fields.conditions = fields.conditions or ANY; local rule, problem = Request.rule(fields); check("fields: " .. want, rule and ns.Rules.text(rule) or problem, want); check("only looks", #ns.char.rules, 0)
	local request, unread = ns.Reader.group(words); rule, problem = nil, unread; if request then rule, problem = Request.rule(request) end; check("text: " .. want, rule and ns.Rules.text(rule) or problem, want)
end
group("bank keep 3 quality=white", "bank keep 3 quality=white", { action = "bank", keep = 3 }); group("guild tab 1 quality=white", "guild quality=white", { action = "guild" }); group("stock 5 quality=white", "stock 5 quality=white", { action = "stock", amount = 5 })
group("mail Sellbert keep 2 quality=white", "mail sellb keep 2 quality=white", { action = "mail", to = "sellb", keep = 2 }); group("fetch 5 tab 2 quality=white", "fetch 5 tab 2 quality=white", { action = "fetch", amount = 5, tab = 2 }); group("keep quality=white", "keep quality=white", { action = "keep" })
group("Enter the name of the recipient.", "mail quality=white", { action = "mail" }); group("Which one do you mean: Sellbert, Selma?", "mail sel quality=white", { action = "mail", to = "sel" }); group("Enter the number.", "stock quality=white", { action = "stock" })
group("The number must be at least 1.", "reserve 0 quality=white", { action = "reserve", amount = 0 }); group("There is no tab 0.", "guild tab 0 quality=white", { action = "guild", tab = 0 }); group("Choose at least one condition.", "bank", { action = "bank", conditions = {} })
group("Choose at least one condition.", "mail Bob", { action = "mail", to = "Bob", conditions = {} }); group("Only single items can be sold, use /bb vendor sell <item link>.", "sell quality=white", { action = "sell" })
refuses("Enter the name of the recipient.", { what = "mail" }); refuses("There is no tab 0.", { what = "guild deposit", tab = 0 }); refuses("Enter the number.", { what = "bank reserve" })
setup(); check("cannot be read", select(2, ns.Reader.group("bank colour=red")), "Cannot read 'colour=red'."); check("cannot be compared", select(2, ns.Reader.group("bank type<Armor")), "type cannot be used with <."); check("no such value", select(2, ns.Reader.group("bank quality=shiny")), "Cannot read the value of quality.")
SlashCmdList.BAGBRAIN("rule add mail quality=white"); check("told", said("Rule not added: Enter the name of the recipient."), true)
setup(); Request.save({ action = "bank", conditions = ANY, account = true }); check("for the account", #ns.db.rules, 1)

-- without a tab: the open one for an item, always the first one for a group
setup(); Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = -1 }); Sim.guildTab = 2; Sim.openGuildBank()
check("item: open tab", Request.rule({ what = "guild deposit", id = 1 }).tab, 2); check("group: first tab", Request.rule({ action = "guild", conditions = ANY }).tab, 1); Sim.closeGuildBank()

-- every kind knows where its item is: withdrawing looks there first, everything else in the bags
Sim.defineItem(3, { name = "Fel Cloth", stack = 20 }); Sim.defineItem(4, { name = "Fel Bar", stack = 20 })
for words, want in pairs({ ["bank stock fel 5"] = 3, ["bank reserve fel 5"] = 3, ["bank deposit fel"] = 3, ["bank withdraw fel 5"] = 4 }) do
	setup(); Sim.defineItem(3, { name = "Fel Cloth", stack = 20 }); Sim.defineItem(4, { name = "Fel Bar", stack = 20 })
	Sim.put(0, 2, 3); Sim.put(-1, 1, 4); Sim.openBank(); Test.wait(3); Sim.closeBank()
	SlashCmdList.BAGBRAIN(words); check(words, ns.char.rules[1].conditions[1][3], want)
end

-- commands say why
for words, why in pairs({ ["bank withdraw " .. link(1)] = "Enter the number", ["bank deposit " .. link(1) .. " tab 2"] = "only be used for the guild bank", ["guild deposit " .. link(1) .. " tab 0"] = "no tab 0",
	["mail " .. link(1)] = "Enter the name of the recipient", ["mail 5 " .. link(1)] = "Enter the name of the recipient", ["mail Bob2 " .. link(1)] = "Enter the name of the recipient" }) do
	setup(); SlashCmdList.BAGBRAIN(words); check(words, Sim.messages[#Sim.messages]:find(why, 1, true) ~= nil, true); check("not saved", #ns.char.rules, 0)
end

Test.done()
