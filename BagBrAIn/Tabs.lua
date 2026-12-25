-- The open tab of the guild bank, see "Open Tab" in GLOSSARY.md. The game shows only one, and
-- the player, the rules and sorting all want it. So nobody else opens a tab, and everybody
-- can ask here whether the player has opened another one.
local _, ns = ...
local Tabs = {}
ns.Tabs = Tabs
local Slots = ns.Slots

local SETTLE = 0.3 -- after a tab has arrived
local TIMEOUT = 5  -- for a tab to arrive

-- The tab the player sees now, or nil if the guild bank is closed.
function Tabs.current() return ns.Visit.at("guild") and GetCurrentGuildBankTab() or nil end

-- the player's choice --------------------------------------------------------
local expected     -- the tab that was open the last time we looked, or that we have opened
local switches = 0 -- how often it was another one
local function look()
	local tab = GetCurrentGuildBankTab()
	if tab ~= expected then expected, switches = tab, switches + 1 end
end

-- Returns a function that tells whether the player has opened another tab since now. What
-- was opened with Tabs.open does not count.
function Tabs.watch()
	look()
	local before = switches
	return function()
		look()
		return switches ~= before
	end
end

-- opening --------------------------------------------------------------------
-- A tab looks empty until the server has sent it, and an item put into such an "empty" slot
-- could push another one out. So this opens it, asks for it and returns a function: nil while
-- waiting, true once the tab can be read, false if it did not come.
local arrived = false
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() arrived = true end)
function Tabs.open(tab)
	look()
	if GetCurrentGuildBankTab() ~= tab then SetCurrentGuildBankTab(tab) end
	expected = tab
	local asked, tries = 0, 0
	local function ask()
		arrived, asked, tries = false, GetTime(), tries + 1
		QueryGuildBankTab(tab)
	end
	ask()
	return function()
		if arrived and GetTime() - asked >= SETTLE then
			if tries > 1 then return true end
			for _, slot in ipairs(Slots.tab(tab)) do if Slots.read(slot) ~= nil then return true end end
			ask() -- it looks empty: better ask twice
		elseif GetTime() - asked > TIMEOUT then
			return false
		end
	end
end

-- permissions ----------------------------------------------------------------
-- Returns why the player may not "see" a tab, "deposit" or "withdraw" there, or "sort" it, or
-- nil. A withdrawal is refused as well if none is left for today.
function Tabs.forbids(what, tab)
	local _, _, viewable, canDeposit, limit, remaining = GetGuildBankTabInfo(tab)
	if not viewable then return "you cannot see tab " .. tab end
	if what == "deposit" and not canDeposit then return "you may not deposit in tab " .. tab end
	-- remaining is negative if there is no limit
	if what == "withdraw" and (limit == 0 or remaining == 0) then return "you may not withdraw anything more from tab " .. tab .. " today" end
	if what == "sort" and (not canDeposit or limit == 0) then return "you may not both deposit and withdraw in tab " .. tab end
end

-- How many withdrawals are left for today, negative if there is no limit.
function Tabs.remaining(tab) return select(6, GetGuildBankTabInfo(tab)) end
