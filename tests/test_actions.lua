-- Actions.lua: every action has to fit what the other files make of it.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check = Test.check
Sim.reset(); BagBrAInDB = nil
Sim.defineItem(1, { name = "Cloth", stack = 20, price = 5 }); Sim.setBag(0, 4)
local ns = Test.load()
local Actions, Rules, Request = ns.Actions, ns.Rules, ns.Request
local function parse(text) -- the rule, or nil and why not
	local request, problem = ns.Reader.group(text)
	if not request then return nil, problem end
	return Request.rule(request)
end

local places = { bank = true, guild = true, vendor = true, mail = true }
for _, action in ipairs(Actions.list) do
	local name = action.name
	check(name .. " is found", Actions.get(name), action); check(name .. " has a label", type(action.label), "string")
	check(name .. " has a place if it does something", (action.out or action.into) and true or false, action.place ~= nil)
	check(name .. " knows its place", not action.place or places[action.place], true)
	local words = { name, action.to and "Bob" or "", action.number == "needed" and "7" or "", action.tab and "tab 2" or "", action.allBut and "keep 3" or "", "item=1" }
	local rule, problem = parse((table.concat(words, " "):gsub("%s+", " ")))
	check(name .. " can be written", problem, nil); check(name .. " is itself again", Actions.of(rule), action)
	check(name .. " reads the same", Rules.text(parse((Rules.text(rule):gsub("item=.*$", "item=1")))), Rules.text(rule))
	if action.number == "needed" then check(name .. " needs its number", parse(name .. " item=1"), nil) end
	if action.to then check(name .. " needs its recipient", parse(name .. " item=1"), nil) end
	if action.single then check(name .. " not for groups", select(2, parse(name .. " quality=grey")), action.single) end
end
check("to oneself", select(2, parse("mail Tester item=1")), "You cannot mail to yourself."); check("to oneself: no", Actions.impossible(parse("mail Bob item=1")), nil); check("only mail", Actions.impossible(parse("bank item=1")), nil)
check("keep with a number is stock", Actions.of(parse("keep 5 item=1")).name, "stock"); check("saved as before", parse("stock 5 item=1").action, "keep")
check("all of them are named", select(2, parse("xyz item=1")), "The action must be never, keep, stock, reserve, bank, take, guild, fetch, sell or mail.")
check("take is for all of them", select(2, parse("take 5 quality=grey")), "A number cannot be used here.")

Test.done()
