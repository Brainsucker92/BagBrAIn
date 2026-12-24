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

-- events --------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}

function ns.on(event, handler)
	if not handlers[event] then
		handlers[event] = {}
		frame:RegisterEvent(event)
	end
	table.insert(handlers[event], handler)
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, handler in ipairs(handlers[event]) do handler(...) end
end)

-- saved variables -----------------------------------------------------------
-- ns.db is shared by the account, ns.char belongs to this character. Both exist
-- from PLAYER_LOGIN on; Core.lua is loaded first, so its handler runs first.
ns.on("PLAYER_LOGIN", function()
	BagBrAInDB = BagBrAInDB or {}
	ns.db = BagBrAInDB
	ns.db.version = ns.db.version or 1
	ns.db.chars = ns.db.chars or {}
	local key = UnitName("player") .. "-" .. GetRealmName()
	ns.db.chars[key] = ns.db.chars[key] or {}
	ns.char = ns.db.chars[key]
end)

-- state of the game ---------------------------------------------------------
ns.bankOpen, ns.merchantOpen, ns.guildOpen, ns.inCombat = false, false, false, false
ns.on("BANKFRAME_OPENED", function() ns.bankOpen = true end)
ns.on("BANKFRAME_CLOSED", function() ns.bankOpen = false end)
ns.on("MERCHANT_SHOW", function() ns.merchantOpen = true end)
ns.on("MERCHANT_CLOSED", function() ns.merchantOpen = false end)
ns.on("GUILDBANKFRAME_OPENED", function() ns.guildOpen = true end)
ns.on("GUILDBANKFRAME_CLOSED", function() ns.guildOpen = false end)
ns.on("PLAYER_REGEN_DISABLED", function() ns.inCombat = true end)
ns.on("PLAYER_REGEN_ENABLED", function() ns.inCombat = false end)
ns.on("PLAYER_LOGIN", function() ns.inCombat = InCombatLockdown() and true or false end)

-- bags ----------------------------------------------------------------------
ns.BAGS, ns.BANK = {}, { BANK_CONTAINER }
for bag = 0, NUM_BAG_SLOTS do table.insert(ns.BAGS, bag) end
for bag = NUM_BAG_SLOTS + 1, NUM_BAG_SLOTS + NUM_BANKBAGSLOTS do table.insert(ns.BANK, bag) end
