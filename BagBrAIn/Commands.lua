-- /bagbrain and /bb
local _, ns = ...
local Rules, History = ns.Rules, ns.History

-- Every subcommand can be abbreviated. Returns the first name that starts with the
-- word, or nil. So the order of the names decides what "s" or "b" means.
local COMMANDS = { "sort", "split", "stop", "bank", "button", "guild", "vendor", "mail", "rule", "recommend", "history" }
local BANK_VERBS, GUILD_VERBS = { "deposit", "withdraw", "stock", "reserve" }, { "deposit", "withdraw" }
local RULE_COMMANDS = { "list", "add", "remove", "move", "preview", "character", "account" }
local function complete(names, word)
	word = word:lower()
	if word == "" then return end
	for _, name in ipairs(names) do if name:sub(1, #word) == word then return name end end
end

-- The text of a rule for a list: "3. bank item=[Cloth] (account)"
local function numbered(number, entry)
	return ("%d. %s%s"):format(number, Rules.text(entry.rule), entry.list == ns.db.rules and " (account)" or "")
end

local function showMatches(number, entry, matched)
	ns.print("%s", numbered(number, entry))
	for _, item in ipairs(matched or {}) do
		ns.print("    %s x%d%s", item.info.link, item.count, item.protected and " - protected: " .. item.protected or "")
	end
	if not matched then ns.print("    matches nothing in your bags") end
end

-- Returns the number of this rule and its entry from Rules.all.
local function locate(rule)
	for number, entry in ipairs(Rules.all()) do if entry.rule == rule then return number, entry end end
end

local function ruleNumber(text)
	local number = tonumber(text)
	local entry = number and Rules.all()[number]
	if entry then return number, entry end
	ns.print("There is no rule %s.", text == "" and "without a number" or text)
end

-- /bb rule character <number or all>, /bb rule account <number or all>
local function transfer(text, toAccount)
	local number, entry
	if text:lower() ~= "all" then
		number, entry = ruleNumber(text)
		if not number then return end
		if (entry.list == ns.db.rules) == toAccount then
			return ns.print("Rule %d already applies to %s.", number, toAccount and "the whole account" or "this character only")
		end
	end
	local moved, left = Rules.transfer(number, toAccount)
	ns.print("Moved %d, now for %s.", #moved, toAccount and "the whole account" or "this character only")
	for _, rule in ipairs(left) do ns.print("Left for the account, because it mails to this character: %s", Rules.text(rule)) end
end

local ruleCommands = {
	list = function()
		local all = Rules.all()
		for i, entry in ipairs(all) do ns.print("%s", numbered(i, entry)) end
		if #all == 0 then ns.print("There are no rules.") end
	end,
	add = function(text)
		local account = text:match("^%a+") and text:match("^%a+"):lower() == "account"
		local rule, problem = Rules.parse(account and text:match("^%a+%s*(.*)$") or text)
		if not rule then return ns.print("Rule not added: %s.", problem) end
		table.insert(account and ns.db.rules or ns.char.rules, rule)
		local number, entry = locate(rule)
		showMatches(number, entry, Rules.preview()[number])
	end,
	remove = function(text)
		local number, entry = ruleNumber(text)
		if number then ns.print("Removed: %s", Rules.text(table.remove(entry.list, entry.index))) end
	end,
	move = function(text)
		local from, to = text:match("^(%S+)%s+(%S+)$")
		local number, entry = ruleNumber(from or text)
		if not number then return end
		local target, other = ruleNumber(to or "")
		if not target then return end
		if entry.list ~= other.list then
			return ns.print("Not moved: the rules of this character always come before those of the account.")
		end
		table.insert(entry.list, other.index, table.remove(entry.list, entry.index))
		ns.print("Now number %d: %s", target, Rules.text(entry.rule))
	end,
	preview = function()
		local all, result = Rules.all(), Rules.preview()
		for i, entry in ipairs(all) do showMatches(i, entry, result[i]) end
		if #all == 0 then ns.print("There are no rules.") end
	end,
	character = function(text) transfer(text, false) end,
	account = function(text) transfer(text, true) end,
}

local function ruleHelp()
	ns.print("/bb rule list - show the rules; the first match wins")
	ns.print("/bb rule preview - show what each rule matches now")
	ns.print("/bb rule add <action> <conditions>, remove <number>, move <from> <to>")
	ns.print("/bb rule character <number or all>, account <number or all> - who the rule applies to")
	ns.print("/bb rule add account ... - for all your characters instead of this one")
	ns.print("Actions: never, keep, stock <number>, reserve <number>, bank, guild tab <number>, fetch <number> tab <number>, mail <name>")
	ns.print("bank, guild and mail can be followed by keep <number>: all but this number")
	ns.print("Conditions: item, quality, type, subtype, level, name, bind, price")
	ns.print('Example: /bb rule add bank quality<=white type=Armor level<100 name="old"')
end

-- what to do at a place ------------------------------------------------------
-- These commands can be used anywhere. They only save a rule, which is carried out
-- at the next visit, or right now if the player is already there. Then it is
-- removed, unless the command says "always".

-- The link of the item under the mouse, wherever it is: the game shows its tooltip.
local function hoveredLink()
	local focus = GetMouseFocus()
	if not focus or focus == WorldFrame or not GameTooltip:IsShown() then return end
	return (select(2, GameTooltip:GetItem()))
end

-- Finds the name in "5 carrot on a stick keep 3 always": what is left after taking
-- numbers and options off both ends. Returns the name and the rest, or nil.
local OPTIONS = { "keep", "tab", "always", "account", "once" }
local function takeName(text)
	local before, name, after = text:match('^(.-)"([^"]+)"(.*)$')
	if name then return name, before .. " " .. after end
	local words = {}
	for word in text:gmatch("%S+") do table.insert(words, word) end
	local first, last, rest = 1, #words, {}
	local function isNumber(i) return words[i] and words[i]:match("^%d+$") end
	local function isOption(i, ...)
		local option = words[i] and complete(OPTIONS, words[i])
		for k = 1, select("#", ...) do if option == select(k, ...) then return true end end
	end
	local function take(from, to) for i = from, to do table.insert(rest, words[i]) end end
	while first <= last do
		if isNumber(last) then
			local from = last > first and isOption(last - 1, "keep", "tab") and last - 1 or last
			take(from, last)
			last = from - 1
		elseif isOption(last, "always", "once", "account") then
			take(last, last)
			last = last - 1
		elseif isNumber(first) then
			take(first, first)
			first = first + 1
		elseif isOption(first, "keep", "tab") and isNumber(first + 1) then
			take(first, first + 1)
			first = first + 2
		else
			return table.concat(words, " ", first, last), table.concat(rest, " ")
		end
	end
end

-- Lets a command accept the name of an item or "mo" (mouseover) instead of a link.
-- The first word is never meant: it is one of the verbs or, without verbs, the
-- recipient, who may be called Mo. places: verb -> where to look first.
local function withNames(command, verbs, places, exact)
	return function(text)
		local first, rest = text:match("^(%S*)(.*)$")
		local verb = verbs and complete(verbs, first)
		if text:find("|H", 1, true) or verbs and not verb then return command(text) end
		local name, options = takeName(rest)
		if not name then return command(text) end
		local link
		if name:lower() == "mo" or name:lower() == "mouseover" then
			link = hoveredLink()
			if not link then return ns.print("There is no item under the mouse.") end
		else
			link = ns.Names.find(name, places and places[verb] or "bags", exact)
		end
		if link then command(first .. " " .. link .. " " .. options) end
	end
end

local function hint() ns.print("Instead of <item link> you can write the name, or mo for the item under the mouse") end

-- Splits "<item link> 20 tab 2 keep 5 always" into its parts, in any order. Returns nil
-- if there is not exactly one link or something is left over.
local function read(text)
	local rest, links = text:gsub("|c%x+|Hitem:.-|h.-|h|r", " ")
	if links ~= 1 then return end
	local parts = { id = tonumber(text:match("|Hitem:(%d+)")) }
	rest = " " .. rest:lower() .. " "
	rest = rest:gsub("%a+", function(word) return complete(OPTIONS, word) end)
	for _, name in ipairs({ "keep", "tab" }) do
		rest = rest:gsub(" " .. name .. "%s+(%d+) ", function(number) parts[name] = tonumber(number) return " " end, 1)
	end
	rest = rest:gsub(" account ", function() parts.account = true return " " end, 1)
	parts.once = true
	rest = rest:gsub(" always ", function() parts.once = nil return " " end, 1)
	if parts.once then rest = rest:gsub(" once ", " ", 1) end -- allowed, but not needed
	rest = rest:gsub(" (%d+) ", function(number) parts.number = tonumber(number) return " " end, 1)
	if rest:find("%S") or parts.tab == 0 then return end
	return parts
end

-- Whether the parts make sense for giving something away: a number is for one time only.
local function isGiving(parts) return not parts.number or parts.number > 0 and parts.once and not parts.keep end

local function save(kind, rule, parts)
	rule.once = parts.once
	local removed = Rules.setForItem(rule, parts.id, parts.account)
	if removed then ns.print("Replaced: %s", Rules.text(removed)) end
	local number, entry = locate(rule)
	if rule.action == "take" or rule.action == "fetch" then
		ns.print("%s", numbered(number, entry)) -- what is in the bags does not matter here
	else
		showMatches(number, entry, Rules.preview()[number])
	end
	ns.Visit.again(kind)
end

-- How many to withdraw, or nil. Without a number one piece, if the item does not stack.
local function withdrawNumber(parts)
	if parts.keep then return end
	if parts.number then return parts.number > 0 and parts.number or nil end
	return ns.Names.stack(parts.id) == 1 and 1 or nil
end

local function vendorCommand(text)
	local verb, rest = text:match("^(%S*)%s*(.*)$")
	local parts = read(rest)
	if complete({ "sell" }, verb) ~= "sell" or not parts or parts.tab or not isGiving(parts) then
		hint()
		ns.print("/bb vendor sell <item link> <number> - sell only this number, one time")
		return ns.print("/bb vendor sell <item link> [keep <number>] [always] - sell this item at the next vendor, all but this number")
	end
	save("vendor", { action = "sell", keep = parts.keep, count = parts.number }, parts)
end

local function bankCommand(text)
	local verb, rest = text:match("^(%S*)%s*(.*)$")
	local parts = read(rest)
	verb = complete(BANK_VERBS, verb)
	if parts and not parts.tab and verb == "deposit" and isGiving(parts) then
		save("bank", { action = "bank", keep = parts.keep, count = parts.number }, parts)
	elseif parts and not parts.tab and verb == "withdraw" and withdrawNumber(parts) then
		local n = withdrawNumber(parts)
		save("bank", parts.once and { action = "take", count = n } or { action = "keep", keep = n }, parts)
	elseif parts and not parts.tab and (verb == "stock" or verb == "reserve") and not parts.keep and (parts.number or 0) > 0 then
		parts.once = nil -- a constant number makes sense only at every visit
		save("bank", { action = verb == "stock" and "keep" or "reserve", keep = parts.number }, parts)
	else
		hint()
		ns.print("/bb bank deposit <item link> [keep <number>] [always] - put this item in the bank, all but this number")
		ns.print("/bb bank deposit <item link> <number> - put only this number in the bank, one time")
		ns.print("/bb bank withdraw <item link> <number> - take this number out, one time")
		ns.print("/bb bank stock <item link> <number> - always have this number in your bags: fetch what is missing, put away what is more")
		ns.print("/bb bank reserve <item link> <number> - always have this number in the bank: deposit what is missing, take out what is more")
	end
end

local function guildCommand(text)
	local verb, rest = text:match("^(%S*)%s*(.*)$")
	local parts = read(rest)
	verb = complete(GUILD_VERBS, verb)
	-- where to deposit; a withdrawal without a tab searches all of them
	local tab = parts and parts.tab or ns.guildOpen and GetCurrentGuildBankTab() or 1
	if parts and verb == "deposit" and isGiving(parts) then
		save("guild", { action = "guild", tab = tab, keep = parts.keep, count = parts.number }, parts)
	elseif parts and verb == "withdraw" and withdrawNumber(parts) then
		local n = withdrawNumber(parts)
		save("guild", { action = "fetch", tab = parts.tab, count = parts.once and n or nil, keep = not parts.once and n or nil }, parts)
	else
		hint()
		ns.print("/bb guild deposit <item link> [tab <number>] [keep <number>] [always] - put this item in the guild bank")
		ns.print("/bb guild deposit <item link> <number> [tab <number>] - put only this number in the guild bank, one time")
		ns.print("/bb guild withdraw <item link> <number> [tab <number>] - take this number out, one time")
		ns.print("/bb guild withdraw <item link> <number> [tab <number>] always - always carry this number: fetch what is missing")
		ns.print("Without a tab: deposit uses the open one, or the first; withdraw searches all")
	end
end

local function mailCommand(text)
	local to, rest = text:match("^([^%s%d|=<>~]+)%s*(.*)$")
	local parts = to and read(rest)
	if not parts or parts.tab or not isGiving(parts) then
		hint()
		ns.print("/bb mail <name> <item link> <number> - mail only this number, one time")
		return ns.print("/bb mail <name> <item link> [keep <number>] [always] - mail this item at the next mailbox, after asking")
	end
	-- The beginning of the name of one of your characters is enough.
	local alts = ns.Names.matching(to)
	if #alts > 1 then return ns.print("Which one do you mean: %s?", table.concat(alts, ", ")) end
	save("mail", { action = "mail", to = alts[1] or to, keep = parts.keep, count = parts.number }, parts)
end

local function stop()
	local visit, transfer, mail = ns.Visit.stop(), ns.Transfer.stop(), ns.Mail.stop()
	local guild = ns.GuildSort.active()
	ns.GuildSort.stop()
	if ns.Sort.active() or not (visit or transfer or mail or guild) then ns.Sort.stop() end
end

local commands = {
	sort = function() ns.Sort.start() end,
	stop = stop,
	recommend = function(text) ns.Recommend.start(complete({ "guess" }, text) == "guess") end,
	split = function(text) ns.Split.command(text) end,
	bank = withNames(bankCommand, BANK_VERBS, { withdraw = "bank", stock = "bank", reserve = "bank" }),
	guild = withNames(guildCommand, GUILD_VERBS, { withdraw = "guild" }),
	vendor = withNames(vendorCommand, { "sell" }, nil, true), -- selling needs the full name
	mail = withNames(mailCommand),
	button = function() ns.toggleButton() end,
	rule = function(text)
		local name, rest = text:match("^(%S*)%s*(.-)%s*$")
		local command = ruleCommands[complete(RULE_COMMANDS, name) or ""]
		if command then command(rest) else ruleHelp() end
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
	local command = commands[complete(COMMANDS, name) or ""]
	if command then return command(rest) end
	if name == "" then return ns.UI.toggle() end
	ns.print("/bb - open or close the window")
	ns.print("/bb sort - sort the bags, or the open bank or guild bank tab")
	ns.print("/bb split [<number>] - split this number off the stack under the mouse, without a number 1")
	ns.print("/bb stop - stop sorting or moving items")
	ns.print("/bb bank, /bb guild, /bb vendor, /bb mail - what happens with an item when you get there")
	ns.print("    one time only; with always at the end: at every visit; with account: for all your characters")
	ns.print("/bb rule - show, remove and reorder these rules, add some for groups of items")
	ns.print("/bb recommend (rec) [guess] - what to do with items that no rule covers, learned from you")
	ns.print("/bb history - what BagBrAIn has recorded")
	ns.print("/bb button - show or hide the button")
	ns.print("All of these can be abbreviated, e.g. /bb b w = /bb bank withdraw; sp = split, st = stop, bu = button")
end
