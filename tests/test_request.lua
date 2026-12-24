-- Request.lua: the same request gives the same rule or the same refusal, from a command and
-- from the window.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns, Request
local function setup()
	Sim.reset(); BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 1 }); Sim.defineItem(2, { name = "Sword", price = 9 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.put(0, 1, 1, 5)
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Request = ns.Request
	BagBrAInDB.chars["Sellbert-" .. GetRealmName()] = {}; BagBrAInDB.chars["Selma-" .. GetRealmName()] = {}
	Sim.messages = {}
end
local function link(id) return (select(2, GetItemInfo(id))) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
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
setup(); window(); ns.UI.select("mail"); BagBrAInTo:SetText("Sel"); Sim.messages = {}; ns.UI.add()
check("not saved", #ns.char.rules, 0); check("the window says why", shows("Sellbert, Selma"), true); check("does not say saved", shows("Rule saved."), false); check("entry kept", BagBrAInTo:GetText(), "Sel")
BagBrAInTo:SetText("Selm"); ns.UI.add(); check("item kept, now saved", ns.char.rules[1].to, "Selma"); check("says saved", shows("Rule saved."), true)

-- the name is completed for groups as well, and "never" goes first
setup(); SlashCmdList.BAGBRAIN("rule add mail sellb quality=white"); check("completed", ns.char.rules[1].to, "Sellbert")
SlashCmdList.BAGBRAIN("rule add mail sel quality=grey"); check("unclear", #ns.char.rules, 1); check("asks", said("Which one do you mean: Sellbert, Selma?"), true)
Request.add((ns.Rules.parse("never quality=white")), nil, true); check("first", ns.char.rules[1].action, "never")

-- commands say why
for words, why in pairs({ ["bank withdraw " .. link(1)] = "Enter the number", ["bank deposit " .. link(1) .. " tab 2"] = "only be used for the guild bank", ["guild deposit " .. link(1) .. " tab 0"] = "no tab 0" }) do
	setup(); SlashCmdList.BAGBRAIN(words); check(words, Sim.messages[#Sim.messages]:find(why, 1, true) ~= nil, true); check("not saved", #ns.char.rules, 0)
end

print(passed .. " checks passed")
