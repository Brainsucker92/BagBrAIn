-- Shared basics: chat output, events, saved variables, lists of bags.
local addonName, ns = ...

-- True while BagBrAIn itself moves something, so that the history
-- hooks do not mistake it for something the player did.
ns.acting = false
function ns.act(action)
	ns.acting = true
	local ok, problem = pcall(action)
	ns.acting = false -- also after an error, otherwise nothing would be recorded any more
	if not ok then error(problem, 0) end
end

function ns.print(text, ...)
	if select("#", ...) > 0 then text = text:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffBagBrAIn|r: " .. text)
end

-- missing files --------------------------------------------------------------
-- After an update, /reload loads the changed files, but the game finds new ones only
-- after a restart. Without them BagBrAIn does nothing but say so.
-- Every file puts something with its own name into ns, that is how we know it is there.
local FILES = { "Turn", "Items", "Slots", "Tabs", "Contents", "Names", "Recipients", "Layout", "Sort", "Actions", "Conditions", "Rules", "Quota", "History", "Moves",
	"Split", "Stacks", "Brain", "Recommend", "Visit", "Vendor", "Transfer", "Bank", "Guild", "GuildSort", "Mail", "Request", "Reader", "AutoStack", "Button",
	"Widgets", "Help", "UI", "RuleUI", "GroupUI", "SuggestUI", "StackUI", "Commands" }

-- While loading, this takes the place of a missing file. It can be indexed and called,
-- so that the files after it do not cause errors.
local standIn = setmetatable({}, { __index = function(self) return self end, __call = function(self) return self end })
local asked, isFile = {}, {}
for _, name in ipairs(FILES) do isFile[name] = true end
setmetatable(ns, { __index = function(_, name)
	if isFile[name] then asked[name] = true return standIn end
end })

-- Returns the missing files as text, or false. A file that was asked for before it was
-- loaded counts as well: then the order in the .toc is wrong.
local function findMissing()
	local missing = {}
	for _, name in ipairs(FILES) do
		if asked[name] or rawget(ns, name) == nil then table.insert(missing, name .. ".lua") end
	end
	if #missing > 0 then return table.concat(missing, ", ") end
	setmetatable(ns, nil)
	return false
end

local function giveUp(missing)
	local function say()
		ns.print("Please exit the game completely and start it again, /reload is not enough. Until then BagBrAIn does nothing. Missing: %s", missing)
	end
	SlashCmdList.BAGBRAIN = say
	if BagBrAInButton then BagBrAInButton:Hide() end
	say()
end

-- events --------------------------------------------------------------------
-- Everything BagBrAIn does begins with an event or a command.
local frame = CreateFrame("Frame")
local handlers = {}
local missing -- nil until the first event: by then all files have been loaded

function ns.on(event, handler)
	if not handlers[event] then
		handlers[event] = {}
		frame:RegisterEvent(event)
	end
	table.insert(handlers[event], handler)
end

frame:SetScript("OnEvent", function(_, event, ...)
	if missing == nil then missing = findMissing() end
	if missing then
		if event == "PLAYER_LOGIN" then giveUp(missing) end
		return
	end
	for _, handler in ipairs(handlers[event]) do handler(...) end
end)

-- saved variables -----------------------------------------------------------
-- ns.db is shared by the account, ns.char belongs to this character, who is ns.charKey. They exist
-- from PLAYER_LOGIN on; Core.lua is loaded first, so its handler runs first.
ns.on("PLAYER_LOGIN", function()
	BagBrAInDB = BagBrAInDB or {}
	ns.db = BagBrAInDB
	ns.db.version = ns.db.version or 1
	ns.db.chars = ns.db.chars or {}
	local key = UnitName("player") .. "-" .. GetRealmName()
	ns.db.chars[key] = ns.db.chars[key] or {}
	ns.char, ns.charKey = ns.db.chars[key], key
end)

-- state of the game ---------------------------------------------------------
-- Which window is open is known in Visit.lua.
ns.inCombat = false
ns.on("PLAYER_REGEN_DISABLED", function() ns.inCombat = true end)
ns.on("PLAYER_REGEN_ENABLED", function() ns.inCombat = false end)
ns.on("PLAYER_LOGIN", function() ns.inCombat = InCombatLockdown() and true or false end)

-- bags ----------------------------------------------------------------------
ns.BAGS, ns.BANK = {}, { BANK_CONTAINER }
for bag = 0, NUM_BAG_SLOTS do table.insert(ns.BAGS, bag) end
for bag = NUM_BAG_SLOTS + 1, NUM_BAG_SLOTS + NUM_BANKBAGSLOTS do table.insert(ns.BANK, bag) end
