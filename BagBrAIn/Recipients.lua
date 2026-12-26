-- Whom items can be mailed to, see "Recipient" in GLOSSARY.md. Everything that is known about
-- the name of a character is here. A name alone does not say who is meant: on another realm it
-- belongs to somebody else, and the other faction cannot be mailed to. What is known comes from
-- the player's characters, and from whom these have mailed to by hand.
local _, ns = ...
local Recipients = {}
ns.Recipients = Recipients

ns.on("PLAYER_LOGIN", function() ns.char.faction = UnitFactionGroup("player") end)

-- names ---------------------------------------------------------------------
-- The game does not change the case of letters like "Ä", which consist of two bytes.
local function lower(text) return (text:lower():gsub("\195([\128-\158])", function(c) return "\195" .. string.char(c:byte() + 32) end)) end
local function upper(text) return (text:upper():gsub("\195([\160-\190])", function(c) return "\195" .. string.char(c:byte() - 32) end)) end

-- The same text for the same person, no matter how the name was typed.
function Recipients.key(name) return lower(name) end

-- As the game writes the name.
function Recipients.spell(name)
	local first, rest = name:match("^([^\128-\255])(.*)$")
	if not first then first, rest = name:match("^([\192-\255][\128-\191]*)(.*)$") end
	if not first then return name end
	return upper(first) .. lower(rest)
end

-- places ---------------------------------------------------------------------
-- Where this character can mail to, as text: the realm and the faction.
function Recipients.place() return GetRealmName() .. " " .. (UnitFactionGroup("player") or "") end

-- Whether mail between this character and that one is possible, and its name. The faction is
-- not known if it has not logged in for long.
local function own(key, char)
	local name, realm = key:match("^([^-]+)%-(.+)$")
	return realm == GetRealmName() and (not char.faction or char.faction == UnitFactionGroup("player")), name
end

-- Those the player's characters have mailed to by hand: key -> name as it is written, for those
-- who are here and those who are somewhere else. Made again only if something was recorded,
-- because the histories are long.
local friends
local function known()
	local state = ns.History.changes .. " " .. #ns.char.history
	if friends and friends.state == state then return friends end
	friends = { state = state, here = {}, elsewhere = {} }
	for key, char in pairs(ns.db.chars) do
		local names = own(key, char) and friends.here or friends.elsewhere
		for _, name in ipairs(ns.History.mailedTo(char)) do names[lower(name)] = name end
	end
	return friends
end

-- asking ---------------------------------------------------------------------
-- The player's other characters here whose name starts with the text, sorted. An exact name
-- is the only result.
function Recipients.offer(text)
	local found = {}
	text = lower(text)
	for key, char in pairs(ns.db.chars) do
		local here, name = own(key, char)
		if here and name ~= UnitName("player") then
			if lower(name) == text then return { name } end
			if lower(name):sub(1, #text) == text then table.insert(found, name) end
		end
	end
	table.sort(found)
	return found
end

-- Returns the full name of whom the player means here, or nil and why not. The beginning of the
-- name of an own character is enough, unless it is the name of somebody else they know here.
function Recipients.resolve(text)
	if not text or text == "" or text:find("[%s%d|=<>~]") then return nil, "Enter the name of the recipient." end
	local friend = known().here[lower(text)]
	if friend then return friend end
	local found = Recipients.offer(text)
	if #found > 1 then return nil, ("Which one do you mean: %s?"):format(table.concat(found, ", ")) end
	return found[1] or text
end

-- Returns "me", "here" for somebody this character can mail to, "elsewhere", or nil if nobody
-- can tell. place: where the player has named them, if that is known, see Recipients.place.
function Recipients.reach(name, place)
	local text, elsewhere = lower(name), place ~= nil
	if text == lower(UnitName("player")) then return "me" end
	if place == Recipients.place() or known().here[text] then return "here" end
	for key, char in pairs(ns.db.chars) do
		local here, other = own(key, char)
		if other and lower(other) == text then
			if here then return "here" end
			elsewhere = true
		end
	end
	return (elsewhere or known().elsewhere[text]) and "elsewhere" or nil
end
