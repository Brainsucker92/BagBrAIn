-- Reads what the player writes in a command and makes a request out of it, see Request.lua:
-- for one item, or for a group of items. Whether it makes sense is not checked here, and
-- nothing is printed.
local _, ns = ...
local Reader = {}
ns.Reader = Reader
local Actions, Conditions, Request, Names = ns.Actions, ns.Conditions, ns.Request, ns.Names

-- words ------------------------------------------------------------------------
-- Returns the first of the names that starts with the word, or nil.
function Reader.complete(names, word)
	word = word:lower()
	if word == "" then return end
	for _, name in ipairs(names) do if name:sub(1, #word) == word then return name end end
end

local function split(text)
	local words = {}
	for word in text:gmatch("%S+") do table.insert(words, word) end
	return words
end

local function numberOf(word) return word and word:match("^%d+$") and tonumber(word) end

-- The option that begins at words[i]: the field of the request, its value and how many words
-- it has, or nil. For a single item the options can be abbreviated.
local OPTIONS = { "keep", "tab", "always", "account", "once" }
local function abbreviated(word) return Reader.complete(OPTIONS, word) end
local function optionAt(words, i, nameOf)
	local word, number = words[i], numberOf(words[i])
	if not word then return end
	if number then return "amount", number, 1 end
	local name = nameOf(word)
	if name == "keep" or name == "tab" then
		number = numberOf(words[i + 1])
		if number then return name, number, 2 end
	elseif name then
		return name, true, 1
	end
end

-- Returns false if the request has this field already.
local function put(request, field, value)
	if request[field] ~= nil then return false end
	request[field] = value
	return true
end

-- one item ---------------------------------------------------------------------
-- The link of the item under the mouse, wherever it is: the game shows its tooltip.
local function hoveredLink()
	local focus = GetMouseFocus()
	if not focus or focus == WorldFrame or not GameTooltip:IsShown() then return end
	return (select(2, GameTooltip:GetItem()))
end

local function idOf(link) return tonumber(link:match("|Hitem:(%d+)")) end

-- Takes all these words into the request. Returns whether they are options, each only once.
local function readOptions(request, words)
	local i = 1
	while i <= #words do
		local field, value, length = optionAt(words, i, abbreviated)
		if not field or not put(request, field, value) then return false end
		i = i + length
	end
	return true
end

-- The same for "5 carrot on a stick keep 3 always", with options on both ends. Returns what
-- is left between them, the name, or nil.
local function readName(request, words)
	local first, last = 1, #words
	while first <= last do
		local field, value, length = optionAt(words, last - 1, abbreviated)
		if length ~= 2 or last == first then field, value, length = optionAt(words, last, abbreviated) end
		if field then
			last = last - length
		else
			field, value, length = optionAt(words, first, abbreviated)
			if not field or value == true then return table.concat(words, " ", first, last) end -- "a" can begin a name
			first = first + length
		end
		if not put(request, field, value) then return end
	end
end

local VERBS = {} -- place -> what can be done there with an item, in the order of Request.kinds
for _, kind in ipairs(Request.kinds) do
	local place, verb = kind.what:match("^(%a+) (%a+)$")
	if place then
		VERBS[place] = VERBS[place] or {}
		table.insert(VERBS[place], verb)
	end
end

-- Reads what follows /bb bank, guild, vendor or mail. The item is a link, its name with or
-- without quotation marks, or "mo" for the one under the mouse. The first word never belongs
-- to it: it is the verb or the recipient, who may be called Mo.
-- Returns the request. Or nil, and if it was understood but there is no such item, a list of
-- lines that say so.
function Reader.item(place, text)
	local request, rest = { what = place }, nil
	if place == "mail" then
		request.to, rest = text:match("^([^%s|]*)%s*(.*)$") -- a link can follow without a space
	else
		local word
		word, rest = text:match("^(%S*)%s*(.*)$")
		local verb = Reader.complete(VERBS[place], word)
		if not verb then return end
		request.what = place .. " " .. verb
	end

	local link, name
	local others, links = rest:gsub("|c%x+|Hitem:.-|h.-|h|r", function(found) link = found return " " end)
	if links > 1 or others:find("|H", 1, true) then return end
	if link then
		if not readOptions(request, split(others)) then return end
	else
		local before, quoted, after = rest:match('^(.-)"([^"]+)"(.*)$')
		name = quoted
		if quoted then
			if not readOptions(request, split(before .. " " .. after)) then return end
		else
			name = readName(request, split(rest))
			if not name then return end
		end
	end
	if request.always and request.once then return end
	request.once = nil -- allowed, but not needed

	if name and (name:lower() == "mo" or name:lower() == "mouseover") then
		link = hoveredLink()
		if not link then return nil, { "There is no item under the mouse." } end
	elseif name then
		local kind, lines = Request.kind(request.what), nil
		link, lines = Names.find(name, kind.from, kind.exact)
		if not link then return nil, lines end
	end
	request.id = idOf(link)
	return request
end

-- a group of items ---------------------------------------------------------------
-- Takes one value off the front of the text: an item link, "quoted" or a word.
local function takeValue(text)
	for _, pattern in ipairs({ "^(|c%x+|H.-|h.-|h|r)%s*(.*)$", "^(|H.-|h.-|h)%s*(.*)$", '^"([^"]*)"%s*(.*)$', "^(%S+)%s*(.*)$" }) do
		local value, rest = text:match(pattern)
		if value then return value, rest end
	end
end

local function actionNames()
	local names = {}
	for _, action in ipairs(Actions.list) do if not action.internal then table.insert(names, action.name) end end
	return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names]
end

local function inFull(word)
	word = word:lower()
	return (word == "keep" or word == "tab") and word or nil -- these rules are always permanent
end

-- Reads what follows /bb rule add, such as
--   keep 20 item=[Link]   account bank keep 5 quality<=green type=Armor level<100
-- Nothing is abbreviated here. Returns the request, or nil and what cannot be read.
function Reader.group(text)
	local account, other = text:match("^%s*(%a+)%s*(.*)$")
	if account and account:lower() == "account" then text = other else account = nil end
	local name, rest = (text .. " "):match("^%s*(%a+)%s*(.*)$")
	local action = name and Actions.get(name:lower())
	if not action or action.internal then return nil, "The action must be " .. actionNames() .. "." end
	local request = { action = action.name, conditions = {}, account = account and true or nil }
	local function unread() return nil, "Cannot read '" .. rest:match("^(.-)%s*$") .. "'." end
	local function condition() return rest:match("^(%a+)%s*([<>=~]+)%s*(.*)$") end

	if action.to and not condition() then
		request.to = rest:match("^%S+")
		rest = rest:match("^%S*%s*(.*)$")
	end
	while rest ~= "" and not condition() do
		local words = { rest:match("^(%S+)%s*(%S*)") }
		local field, value, length = optionAt(words, 1, inFull)
		if not field or not put(request, field, value) then return unread() end
		for _ = 1, length do rest = rest:match("^%S+%s*(.*)$") end
	end
	if request.amount then request.action = Actions.of({ action = action.name, keep = request.amount }).name end -- "keep 20" is stock
	while rest ~= "" do
		local field, op, after = condition()
		field = field and field:lower()
		if not field or not Conditions.isField(field) then return unread() end
		local value, remaining = takeValue(after)
		local made, problem = Conditions.make(field, op, value or "")
		if not made then return nil, problem end
		table.insert(request.conditions, made)
		rest = remaining
	end
	return request
end
