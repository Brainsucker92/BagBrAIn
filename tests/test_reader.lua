-- Reader.lua: from the text of a command to a request, see "Request" in GLOSSARY.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, link = Test.check, Test.link
local ns = Test.places(); Sim.hover()
Sim.defineItem(7, { name = "Schematic: Tab 3" }); Sim.defineItem(8, { name = "Mo Potion" }); Sim.defineItem(9, { name = "A Steamy Novel" })
for slot, id in ipairs({ 1, 2, 3, 4, 7, 8, 9 }) do Sim.put(0, slot, id) end
local L = link(1)

-- the fields of a request in a fixed order, as "bank deposit 1 amount=5 always"
local function text(request, lines)
	if not request then return lines and "says: " .. lines[1] or "help" end
	local parts = { request.what, request.id }
	for _, field in ipairs({ "amount", "keep", "tab", "to", "always", "account" }) do
		local value = request[field]; if value ~= nil then parts[#parts + 1] = value == true and field or field .. "=" .. value end
		request[field] = nil
	end
	request.what, request.id = nil, nil; check("nothing else in it", next(request), nil)
	return table.concat(parts, " ")
end
local function item(place, words, want) check(place .. " " .. words, text(ns.Reader.item(place, words)), want) end

-- options in any order, on both sides, abbreviated; the same with a link, a name and quotation marks
for _, name in ipairs({ L, "cloth", '"cloth"', "CLOTH" }) do
	item("bank", "deposit " .. name, "bank deposit 1"); item("bank", "d " .. name .. " 5", "bank deposit 1 amount=5"); item("bank", "w 5 " .. name, "bank withdraw 1 amount=5")
	item("guild", "d " .. name .. " keep 5 tab 2 always", "guild deposit 1 keep=5 tab=2 always"); item("guild", "d t 2 " .. name .. " a k 5", "guild deposit 1 keep=5 tab=2 always"); item("guild", "w k 5 t 2 " .. name .. " 7 ac o", "guild withdraw 1 amount=7 keep=5 tab=2 account")
	item("vendor", "s " .. name .. " once", "vendor sell 1"); item("mail", "Bob " .. name .. " 3 account", "mail 1 amount=3 to=Bob account"); item("mail", "Mo " .. name, "mail 1 to=Mo")
	-- given twice, contradicting or not understood: the help
	for _, options in ipairs({ " 5 6", " keep 5 keep 5", " tab 1 tab 2", " always once", " a a", " ac ac" }) do item("bank", "d " .. name .. options, "help") end
end
item("bank", "d " .. L .. " xyz", "help"); item("bank", "d " .. L .. L, "help"); item("bank", "d keep " .. L .. " 5", "bank deposit 1 keep=5"); item("mail", "Bob" .. L, "mail 1 to=Bob"); item("mail", L, "mail 1 to=")
for _, words in ipairs({ "", "d", "x cloth", "cloth", "d 5", "d keep 5", "d a", "d |cffffffff|Hquest:1|h[Q]|h|r" }) do item("bank", words, "help") end
item("mail", "", "help"); item("mail", "Bob", "help"); item("vendor", "d cloth", "help"); item("guild", "stock cloth 5", "help")

-- a name that looks like options needs quotation marks
item("guild", "d schematic: tab 3", "guild deposit 7 tab=3"); item("guild", 'd "schematic: tab 3" 2', "guild deposit 7 amount=2")

item("bank", "d a steamy novel 2", "bank deposit 9 amount=2"); item("bank", "d 2 a steamy novel a", "bank deposit 9 amount=2 always") -- "a" in front belongs to the name

-- the item under the mouse; the recipient may be called Mo
item("bank", "d mo", "says: There is no item under the mouse."); Sim.hover(0, 4); item("bank", "d mo 5", "bank deposit 4 amount=5"); item("mail", "mo mouseover", "mail 4 to=mo"); item("bank", "d mo potion", "bank deposit 8"); Sim.hover()
item("bank", "d xyz", 'says: No item found for "xyz". To find what is in the bank or guild bank, BagBrAIn has to see it once: open it.'); check("nothing printed", #Sim.messages, 0)

-- groups: written in full, options in any order before the conditions
local function group(words, want)
	local request, problem = ns.Reader.group(words); local parts = { request and request.action or problem }
	for _, field in ipairs({ "amount", "keep", "tab", "to", "account" }) do if request and request[field] ~= nil then parts[#parts + 1] = field .. "=" .. tostring(request[field]) end end
	for _, c in ipairs(request and request.conditions or {}) do parts[#parts + 1] = c[1] .. c[2] .. c[3] end
	check(words, table.concat(parts, " "), want)
end
for _, options in ipairs({ "keep 5 tab 2", "tab 2 keep 5", "KEEP 5  tab 2" }) do group("guild " .. options .. " type=Trade", "guild keep=5 tab=2 type=trade") end
group("fetch tab 2 20 item=" .. L, "fetch amount=20 tab=2 item=1"); group("keep 20 item=1", "stock amount=20 item=1"); group("keep item=1", "keep item=1"); group("account mail Bob keep 3 name=\"old cloth\" level<100", "mail keep=3 to=Bob account=true name=old cloth level<100")
group("mail level < 5", "mail level<5"); group("Account bank type=Trade", "bank account=true type=trade"); group("account", "The action must be never, keep, stock, reserve, bank, take, guild, fetch, sell or mail.")
for _, words in ipairs({ "k 5 type=Trade", "t 2 type=Trade", "always type=Trade", "keep type=Trade x", "keep 5 keep 6 type=Trade" }) do check(words, (ns.Reader.group("guild " .. words)), nil) end
group("guild a type=Trade", "Cannot read 'a type=Trade'.")

Test.done()
