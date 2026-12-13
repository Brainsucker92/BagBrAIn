-- /bagbrain and /bb
local _, ns = ...
local Rules, History = ns.Rules, ns.History

local function showMatches(number, matched)
	ns.print("%d. %s", number, Rules.text(ns.db.rules[number]))
	for _, item in ipairs(matched or {}) do
		ns.print("    %s x%d%s", item.info.link, item.count, item.protected and " - protected: " .. item.protected or "")
	end
	if not matched then ns.print("    matches nothing in your bags") end
end

local function ruleNumber(text)
	local number = tonumber(text)
	if number and ns.db.rules[number] then return number end
	ns.print("There is no rule %s.", text == "" and "without a number" or text)
end

local ruleCommands = {
	list = function()
		for i, rule in ipairs(ns.db.rules) do ns.print("%d. %s", i, Rules.text(rule)) end
		if #ns.db.rules == 0 then ns.print("There are no rules.") end
	end,
	add = function(text)
		local rule, problem = Rules.parse(text)
		if not rule then return ns.print("Rule not added: %s.", problem) end
		table.insert(ns.db.rules, rule)
		showMatches(#ns.db.rules, Rules.preview()[#ns.db.rules])
		if rule.action == "bank" or rule.action == "mail" then
			ns.print("This version cannot carry out %s rules yet.", rule.action)
		end
	end,
	remove = function(text)
		local number = ruleNumber(text)
		if number then ns.print("Removed: %s", Rules.text(table.remove(ns.db.rules, number))) end
	end,
	move = function(text)
		local from, to = text:match("^(%S+)%s+(%S+)$")
		from = ruleNumber(from or text)
		to = from and ruleNumber(to or "")
		if not to then return end
		table.insert(ns.db.rules, to, table.remove(ns.db.rules, from))
		ns.print("Now number %d: %s", to, Rules.text(ns.db.rules[to]))
	end,
	preview = function()
		local result = Rules.preview()
		for i = 1, #ns.db.rules do showMatches(i, result[i]) end
		if #ns.db.rules == 0 then ns.print("There are no rules.") end
	end,
}

local function ruleHelp()
	ns.print("/bb rule list - show the rules; the first match wins")
	ns.print("/bb rule preview - show what each rule matches now")
	ns.print("/bb rule add <action> <conditions>, remove <number>, move <from> <to>")
	ns.print("Actions: never, keep <number>, bank, mail <name>")
	ns.print("Conditions: item, quality, type, subtype, level, name, bind, price")
	ns.print('Example: /bb rule add bank quality<=white type=Armor level<100 name="old"')
end

local commands = {
	sort = function() ns.Sort.start() end,
	stop = function() if not ns.Guild.stop() then ns.Sort.stop() end end,
	guild = function(text) ns.Guild.command(text) end,
	button = function() ns.toggleButton() end,
	rule = function(text)
		local name, rest = text:match("^(%S*)%s*(.-)%s*$")
		local command = ruleCommands[name:lower()]
		if command then command(rest) else ruleHelp() end
	end,
	vendor = function(text)
		local name, rest = text:match("^(%S*)%s*(.*)$")
		if name:lower() == "sell" then return ns.Vendor.sell(rest) end
		ns.print("/bb vendor sell <item link> - sell all stacks of this item to the open vendor")
	end,
	history = function(text)
		text = text:lower()
		if text == "on" or text == "off" then
			ns.char.recording = text == "on"
			if not ns.char.recording then wipe(ns.char.carried) end -- nobody keeps this up to date now
		elseif text == "delete" then
			return ns.print("This deletes all %d entries of this character. To confirm: /bb history delete yes", #ns.char.history)
		elseif text == "delete yes" then
			History.clear()
			return ns.print("History deleted.")
		end
		ns.print("Recording is %s, %d entries. /bb history on, off, delete", ns.char.recording and "on" or "off", #ns.char.history)
	end,
}

SLASH_BAGBRAIN1, SLASH_BAGBRAIN2 = "/bagbrain", "/bb"
SlashCmdList.BAGBRAIN = function(text)
	local name, rest = text:match("^%s*(%S*)%s*(.-)%s*$")
	local command = commands[name:lower()]
	if command then return command(rest) end
	ns.print("/bb sort - sort the bags, or the bank while it is open")
	ns.print("/bb stop - stop sorting or moving items")
	ns.print("/bb rule - what to do with which items")
	ns.print("/bb vendor sell <item link> - sell this item to the open vendor")
	ns.print("/bb guild - deposit in or withdraw from the guild bank")
	ns.print("/bb history - what BagBrAIn has recorded")
	ns.print("/bb button - show or hide the button")
end
