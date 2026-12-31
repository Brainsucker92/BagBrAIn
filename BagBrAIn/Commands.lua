-- /bagbrain and /bb
local _, ns = ...
local Rules, Request, Reader, History = ns.Rules, ns.Request, ns.Reader, ns.History
local complete = Reader.complete

-- Every subcommand can be abbreviated. The first name that starts with the word counts, so
-- the order decides what "s" or "b" means.
local COMMANDS = { "sort", "split", "stop", "stack", "bank", "button", "guild", "vendor", "mail", "rule", "recommend", "history" }
local RULE_COMMANDS = { "list", "add", "remove", "move", "preview", "character", "account" }

-- The text of a rule for a list: "3. bank item=[Cloth] (account)"
local function numbered(number, entry) return ("%d. %s"):format(number, Rules.entryText(entry)) end

local function showMatches(number, entry, matched)
	ns.print("%s", numbered(number, entry))
	for _, item in ipairs(matched or {}) do
		ns.print("    %s x%d%s", item.info.link, item.count, item.protected and " - protected: " .. item.protected or "")
	end
	if not matched then ns.print("    matches nothing in your bags") end
end

-- Says what has become of a request, also for the window.
local function report(saved)
	for _, rule in ipairs(saved.replaced) do ns.print("Replaced: %s", Rules.text(rule)) end
	local number, entry = Rules.number(saved.rule)
	if ns.Actions.of(saved.rule).out then
		showMatches(number, entry, Rules.preview()[saved.rule])
	else
		ns.print("%s", numbered(number, entry)) -- what is in the bags does not matter here
	end
end

-- The player knows a rule by its number. Everything after this uses the rule itself.
local function ruleNumber(text)
	local number = tonumber(text)
	local entry = number and Rules.all()[number]
	if entry then return entry.rule end
	ns.print("There is no rule %s.", text == "" and "without a number" or text)
end

-- What can be done with a rule, also for the window. Between drawing a row there and the
-- click the rule can have been carried out and removed.
local function remove(rule)
	if not Rules.remove(rule) then return ns.print("This rule is not there any more: %s", Rules.text(rule)) end
	ns.print("Removed: %s", Rules.text(rule))
end

-- target: the number it should get
local function move(rule, target)
	local other = ruleNumber(target)
	if not other then return end
	if not Rules.move(rule, other) then
		return ns.print("Not moved: the rules of this character always come before those of the account.")
	end
	ns.print("Now number %d: %s", Rules.number(rule), Rules.text(rule))
end

-- One place up (-1) or down (1).
local function shift(rule, by)
	local number = Rules.number(rule)
	if not number then return ns.print("This rule is not there any more: %s", Rules.text(rule)) end
	local target = number + by
	if not Rules.all()[target] then return ns.print("Not moved: this is the %s rule already.", by < 0 and "first" or "last") end
	move(rule, tostring(target))
end

-- rule: nil for all
local function transfer(rule, toAccount)
	if rule then
		local number, entry = Rules.number(rule)
		if not number then return ns.print("This rule is not there any more: %s", Rules.text(rule)) end
		if entry.account == toAccount then
			return ns.print("Rule %d already applies to %s.", number, toAccount and "the whole account" or "this character only")
		end
	end
	local moved, left = Rules.transfer(rule, toAccount)
	if not rule or #moved > 0 then ns.print("Moved %d, now for %s.", #moved, toAccount and "the whole account" or "this character only") end
	for _, other in ipairs(left) do
		ns.print("Left for the account, because %s: %s", ns.Actions.absent(other) or "it mails to this character", Rules.text(other))
	end
end
ns.Commands = { report = report, remove = remove, shift = shift, transfer = transfer }

-- /bb rule character <number or all>, /bb rule account <number or all>
local function transferCommand(text, toAccount)
	local all = text:lower() == "all"
	local rule = not all and ruleNumber(text) or nil
	if all or rule then transfer(rule, toAccount) end
end

local ruleCommands = {
	list = function()
		local all = Rules.all()
		for i, entry in ipairs(all) do ns.print("%s", numbered(i, entry)) end
		if #all == 0 then ns.print("There are no rules.") end
	end,
	add = function(text)
		local wanted, problem = Reader.group(text)
		local saved
		if wanted then saved, problem = Request.save(wanted) end
		if not saved then return ns.print("Rule not added: %s", problem) end
		report(saved)
	end,
	remove = function(text)
		local rule = ruleNumber(text)
		if rule then remove(rule) end
	end,
	move = function(text)
		local from, to = text:match("^(%S+)%s+(%S+)$")
		local rule = ruleNumber(from or text)
		if rule then move(rule, to or "") end
	end,
	preview = function()
		local all, result = Rules.all(), Rules.preview()
		for i, entry in ipairs(all) do showMatches(i, entry, result[entry.rule]) end
		if #all == 0 then ns.print("There are no rules.") end
	end,
	character = function(text) transferCommand(text, false) end,
	account = function(text) transferCommand(text, true) end,
}

local function ruleHelp()
	ns.print("/bb rule list - show the rules; the first match wins")
	ns.print("/bb rule preview - show what each rule matches now")
	ns.print("/bb rule add <action> <conditions>, remove <number>, move <from> <to>")
	ns.print("/bb rule character <number or all>, account <number or all> - who the rule applies to")
	ns.print("/bb rule add account ... - for all your characters instead of this one")
	ns.print("Actions: never, keep, stock <number>, reserve <number>, bank, take, guild tab <number>, fetch <number> tab <number>, mail <name>")
	ns.print("take: everything that matches comes out of the bank into your bags")
	ns.print("bank, guild and mail can be followed by keep <number>: all but this number")
	ns.print("Conditions: %s", ns.Conditions.names())
	ns.print("count is how many you carry: /bb rule add bank subtype=Herb count<5")
	ns.print('Example: /bb rule add bank quality<=white type=Armor level<100 name="old"')
end

-- what to do at a place ------------------------------------------------------
-- These commands can be used anywhere. They only save a rule, which is carried out
-- at the next visit, or right now if the player is already there. Then it is
-- removed, unless the command says "always".

local USAGE = {
	vendor = {
		"/bb vendor sell <item link> <number> - sell only this number, one time",
		"/bb vendor sell <item link> [keep <number>] [always] - sell this item at the next vendor, all but this number",
	},
	bank = {
		"/bb bank deposit <item link> [keep <number>] [always] - put this item in the bank, all but this number",
		"/bb bank deposit <item link> <number> - put only this number in the bank, one time",
		"/bb bank withdraw <item link> <number> - take this number out, one time",
		"/bb bank stock <item link> <number> - always have this number in your bags: fetch what is missing, put away what is more",
		"/bb bank reserve <item link> <number> - always have this number in the bank: deposit what is missing, take out what is more",
	},
	guild = {
		"/bb guild deposit <item link> [tab <number>] [keep <number>] [always] - put this item in the guild bank",
		"/bb guild deposit <item link> <number> [tab <number>] - put only this number in the guild bank, one time",
		"/bb guild withdraw <item link> <number> [tab <number>] - take this number out, one time",
		"/bb guild withdraw <item link> <number> [tab <number>] always - always carry this number: fetch what is missing",
		"Without a tab: deposit uses the open one, or the first; withdraw searches all",
	},
	mail = {
		"/bb mail <name> <item link> <number> - mail only this number, one time",
		"/bb mail <name> <item link> [keep <number>] [always] - mail this item at the next mailbox, after asking",
	},
}

-- Saves what the player has asked for. If that is not possible, shows why, and how the
-- commands of this place are written.
local function placeCommand(place)
	return function(text)
		local wanted, lines = Reader.item(place, text)
		if lines then
			for _, line in ipairs(lines) do ns.print("%s", line) end
			return
		end
		local saved, problem
		if wanted then saved, problem = Request.save(wanted) end
		if saved then return report(saved) end
		ns.print("Instead of <item link> you can write the name, or mo for the item under the mouse")
		for _, line in ipairs(USAGE[place]) do ns.print("%s", line) end
		if problem then ns.print("Not saved: %s", problem) end -- last, so that it is not overlooked
	end
end

local commands = {
	sort = function() ns.Sort.start() end,
	stack = function(text)
		local word, rest = text:match("^(%S*)%s*(.-)$")
		if word == "" then return ns.Sort.start(true) end
		-- anything else shows how it is written
		ns.AutoStack.command(complete({ "auto" }, word) and rest or text)
	end,
	stop = function()
		local waited = ns.AutoStack.cancel()
		if not ns.Turn.stop() then ns.print(waited and "Stacking stopped." or "Not sorting.") end
	end,
	recommend = function(text) ns.Recommend.start(complete({ "guess" }, text) == "guess") end,
	split = function(text) ns.Split.command(text) end,
	bank = placeCommand("bank"), guild = placeCommand("guild"), vendor = placeCommand("vendor"), mail = placeCommand("mail"),
	button = function() ns.toggleButton() end,
	rule = function(text)
		local name, rest = text:match("^(%S*)%s*(.-)%s*$")
		local command = ruleCommands[complete(RULE_COMMANDS, name) or ""]
		if command then command(rest) else ruleHelp() end
	end,
	history = function(text)
		text = text:lower()
		if text == "on" or text == "off" then
			History.setRecording(text == "on")
		elseif text == "delete" then
			return ns.print("This deletes all %d entries of this character. To confirm: /bb history delete yes", (select(2, History.recording())))
		elseif text == "delete yes" then
			History.clear()
			return ns.print("History deleted.")
		end
		local on, entries = History.recording()
		ns.print("Recording is %s, %d entries. /bb history on, off, delete", on and "on" or "off", entries)
	end,
}

SLASH_BAGBRAIN1, SLASH_BAGBRAIN2 = "/bagbrain", "/bb"
SlashCmdList.BAGBRAIN = function(text)
	local name, rest = text:match("^%s*(%S*)%s*(.-)%s*$")
	local command = commands[complete(COMMANDS, name) or ""]
	if command then return command(rest) end
	if name == "" then return ns.UI.toggle() end
	ns.print("/bb - open or close the window")
	ns.print("/bb sort - sort the bags, or the open bank or guild bank tab")
	ns.print("/bb stack - only merge the stacks there, everything else stays where it is")
	ns.print("/bb stack auto - do that by itself after crafting, milling, prospecting or disenchanting")
	ns.print("/bb split [<number>] - split this number off the stack under the mouse, without a number 1")
	ns.print("/bb stop - stop sorting or moving items")
	ns.print("/bb bank, /bb guild, /bb vendor, /bb mail - what happens with an item when you get there")
	ns.print("    one time only; with always at the end: at every visit; with account: for all your characters")
	ns.print("/bb rule - show, remove and reorder these rules, add some for groups of items")
	ns.print("/bb recommend (rec) [guess] - what to do with items that no rule covers, learned from you")
	ns.print("/bb history - what BagBrAIn has recorded")
	ns.print("/bb button - show or hide the button")
	ns.print("All of these can be abbreviated, e.g. /bb b w = /bb bank withdraw; sp = split, st = stop, sta = stack, bu = button")
end
