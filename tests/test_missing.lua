-- After an update, /reload does not find new files. Then BagBrAIn says so and does nothing.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local files = {}
for line in io.lines("BagBrAIn/BagBrAIn.toc") do local file = line:match("^(%w+%.lua)"); if file then files[#files + 1] = file end end
local function said(text) local n = 0; for _, m in ipairs(Sim.messages) do if m:find(text, 1, true) then n = n + 1 end end return n end
local function wait(seconds) local stop = Sim.now + seconds; Sim.run(function() return Sim.now >= stop end) end
local cloth = { action = "bank", conditions = { { "item", "=", 1 } } }
local function load(missing)
	Sim.reset(); Sim.messages = {}; SlashCmdList.BAGBRAIN = nil
	BagBrAInDB = { version = 1, rules = { cloth }, chars = {} }
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 1 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.setGuildTab(1, { canDeposit = true, remaining = -1 })
	Sim.put(0, 3, 1, 5); Sim.put(0, 5, 1, 5)
	return Sim.load("BagBrAIn", "BagBrAIn", missing)
end
-- the player goes on playing
local function play()
	Sim.openBank(); wait(2); Sim.closeBank(); Sim.openMail(); wait(1); Sim.closeMail(); Sim.openGuildBank(); wait(1); Sim.closeGuildBank()
	PickupContainerItem(0, 3); PickupContainerItem(0, 8); wait(1); Sim.setCombat(true); Sim.setCombat(false); wait(6)
end

-- every file by itself, except Core.lua, which has this check
for _, file in ipairs(files) do
	if file ~= "Core.lua" then
		local ns = load({ [file] = true })
		check(file .. " named once", said("Missing: " .. file), 1); check(file .. " nothing else", #Sim.messages, 1)
		play()
		check(file .. " silent afterwards", #Sim.messages, 1); check(file .. " one move, by the player", Sim.stats.requests, 1)
		check(file .. " nothing saved", next(BagBrAInDB.chars), nil); check(file .. " rules untouched", BagBrAInDB.rules[1], cloth)
		SlashCmdList.BAGBRAIN("sort"); wait(2); check(file .. " says it again", said("start it again"), 2); check(file .. " does not sort", Sim.stats.requests, 1)
		if file ~= "Button.lua" then check(file .. " no button", BagBrAInButton:IsShown() and true or false, false) end
	end
end

-- several at once, as on the day the check was made for
load({ ["Slots.lua"] = true, ["Actions.lua"] = true, ["Quota.lua"] = true, ["Request.lua"] = true })
check("all are named", said("Missing: Slots.lua, Actions.lua, Quota.lua, Request.lua"), 1); play(); check("once", #Sim.messages, 1)

-- nothing missing: works as always
load(); check("silent", #Sim.messages, 0); Sim.openBank(); wait(3); check("deposits", said("Deposited"), 1)

print(passed .. " checks passed")
