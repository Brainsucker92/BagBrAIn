-- Conditions.lua: every condition has to fit what the rules, the window and the help make of it.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, bb = Test.check, Test.said, Test.bb
Sim.reset(); BagBrAInDB = nil
Sim.defineItem(1, { name = "Old Cloth", quality = 2, type = "Trade Goods", subtype = "Metal & Stone", stack = 20, level = 45, price = 12005 }); Sim.setBag(0, 4); Sim.put(0, 1, 1, 5)
local ns = Test.load(); Sim.hover()
local Conditions, Items = ns.Conditions, ns.Items
local info = Items.read(0, 1)
local function matches(field, op, text) return Conditions.match({ assert(Conditions.make(field, op, text)) }, info, 0, 1) end

-- each by itself: what fits the item, what does not, and what cannot be read
local cases = { item = { "1", "2", "x" }, quality = { "green", "blue", "pink" }, type = { "Trade goods", "Armor" }, subtype = { "METAL & stone", "Metal" }, level = { "45", "46", "x" },
	name = { "OLD", "new" }, bind = { "none", "soulbound", "xyz" }, price = { "1g 20s 5c", "1g", "1x" }, count = { "5", "6", "x" } }
for _, entry in ipairs(Conditions.list) do
	local name, case = entry.name, cases[entry.name]
	check(name .. " is found", Conditions.isField(name), true); check(name .. " fits", matches(name, "=", case[1]), true); check(name .. " does not", matches(name, "=", case[2]), false)
	if case[3] then check(name .. " is not understood", select(2, Conditions.make(name, "=", case[3])), "Cannot read the value of " .. name .. ".") end
	check(name .. " needs a value", select(2, Conditions.make(name, "=", "")), "Cannot read the value of " .. name .. ".")
	check(name .. " with <", (Conditions.make(name, "<", case[1])) ~= nil, entry.numeric or false); check(name .. " with !=", (Conditions.make(name, "!=", case[1])), nil)
	for i, choice in ipairs(entry.choices or {}) do
		local made = Conditions.make(name, "=", choice[1]); check(name .. " " .. choice[1] .. " can be chosen", Conditions.text(made), name .. "=" .. choice[1]); check(name .. " has a label " .. i, type(choice[2]), "string")
	end
	cases[name] = nil
end
check("all of them", next(cases), nil); check("no other", Conditions.isField("colour"), false); check("named for the help", Conditions.names(), "item, quality, type, subtype, level, name, bind, price, count")
bb("rule"); check("the help names them", said("Conditions: " .. Conditions.names()), true)

-- comparing, other words, and as text
for _, case in ipairs({ { "<", "blue", true }, { "<", "green", false }, { "<=", "uncommon", true }, { ">=", "2", true }, { ">", "poor", true }, { ">", "legendary", false }, { "=", "GREEN", true } }) do check("quality" .. case[1] .. case[2], matches("quality", case[1], case[2]), case[3]) end
check("price in full", matches("price", ">=", "12005"), true); check("a bit more", matches("price", ">", "1g20s5c"), false); check("name with ~", Conditions.make("name", "~", "old")[2], "="); check("others not", select(2, Conditions.make("type", "~", "x")), "type cannot be used with ~.")
for _, case in ipairs({ { "quality", "purple", "quality=epic" }, { "quality", "gray", "quality=grey" }, { "quality", "7", "quality=heirloom" }, { "type", "Trade Goods", 'type="trade goods"' }, { "name", "old", "name=old" }, { "item", "1", "item=" .. Test.link(1) }, { "item", "77", "item=77" }, { "price", "1g", "price=" .. GetCoinTextureString(10000) } }) do
	check("text of " .. case[3], Conditions.text((Conditions.make(case[1], "=", case[2]))), case[3])
end

-- the number carried: all stacks in the bags, not those in the bank
Sim.put(0, 2, 1, 2); Sim.setBag(-1, 4); Sim.put(-1, 1, 1, 20); check("both stacks", matches("count", "=", "7"), true); check("fewer than 7", matches("count", "<", "7"), false); check("fewer than 8", matches("count", "<", "8"), true)
Conditions.hold(true); matches("count", "=", "7"); Sim.put(0, 2); check("held", matches("count", "=", "7"), true); Conditions.hold(false); check("counted anew", matches("count", "=", "5"), true)

check("a label is no value", Conditions.make("bind", "=", "not bound"), nil)

-- all have to match, and none matches nothing
local green, old, new = Conditions.make("quality", "=", "green"), Conditions.make("name", "=", "old"), Conditions.make("name", "=", "new")
check("both", Conditions.match({ green, old }, info, 0, 1), true); check("one of two", Conditions.match({ green, new }, info, 0, 1), false); check("no condition", Conditions.match({}, info, 0, 1), false)

-- the item a rule is for, and whether for nothing else
local function item(...) local id, alone = Conditions.item({ ... }); return tostring(id) .. " " .. tostring(alone) end
local one = Conditions.forItem(1)[1]
check("only this item", item(one), "1 true"); check("with more", item(green, one), "1 false"); check("a group", item(green), "nil false"); check("nothing", item(), "nil false")

-- the window offers all that can be chosen
ns.UI.show("group")
for _, menu in ipairs({ { BagBrAInGroupQuality, "quality" }, { BagBrAInGroupBind, "bind" } }) do
	Sim.menu = {}; menu[1].init(); local n = 0
	for _, entry in ipairs(Conditions.list) do if entry.name == menu[2] then n = #entry.choices; for i, choice in ipairs(entry.choices) do check("menu " .. choice[2], Sim.menu[i + 1].text, choice[2]) end end end
	check("and any " .. menu[2], #Sim.menu .. Sim.menu[1].text, n + 1 .. "any")
end

Test.done()
