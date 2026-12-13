-- A small simulation of the WoW 3.3.5a client for testing without the game.
-- It models bags, bank, cursor, slot locks, server delay, vendor and events.
-- Not simulated yet: mail, guild bank, equipment, tooltips.
local Sim = { now = 0, latency = 0.1, merchantOpen = false, bankOpen = false, money = 0 }
local items, bags, queue, frames, cursor = {}, {}, {}, {}, nil
Sim.stats = { requests = 0, rejected = 0, busy = 0 }

-- setup ---------------------------------------------------------------------
-- def: name, quality, level, type, subtype, stack, texture, price, family
function Sim.defineItem(id, def) items[id] = def end
-- bag -1 is the bank, 5-11 are bank bags; family ~= 0 makes it special-purpose
function Sim.setBag(bag, size, family) bags[bag] = { size = size, family = family or 0 } end
function Sim.put(bag, slot, id, count) bags[bag][slot] = id and { id = id, count = count or 1 } or nil end
function Sim.get(bag, slot) local i = bags[bag][slot]; if i then return i.id, i.count end end
function Sim.reset()
	bags, queue, frames, cursor = {}, {}, {}, nil
	Sim.now, Sim.money, Sim.merchantOpen, Sim.bankOpen = 0, 0, false, false
	Sim.stats = { requests = 0, rejected = 0, busy = 0 }
end
function Sim.totals()
	local t = {}
	for _, bag in pairs(bags) do
		for slot = 1, bag.size do local i = bag[slot]; if i then t[i.id] = (t[i.id] or 0) + i.count end end
	end
	return t
end
function Sim.inFlight() return #queue end

-- events and time -----------------------------------------------------------
function Sim.fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end
local function locks(...) for _, p in ipairs({ ... }) do Sim.fire("ITEM_LOCK_CHANGED", p[1], p[2]) end end
local function reachable(bag) return bags[bag] and (bag >= 0 and bag <= 4 or Sim.bankOpen) end
local function fits(item, bag)
	local family = bags[bag].family
	return not item or family == 0 or bit.band(items[item.id].family or 0, family) ~= 0
end
local function send(request) request.at = Sim.now + Sim.latency; Sim.stats.requests = Sim.stats.requests + 1; queue[#queue + 1] = request end
local function answerMove(r)
	local a, b = r.from, r.to
	local x, y = bags[a[1]][a[2]], bags[b[1]][b[2]]
	if x then
		local max = items[x.id].stack or 1
		if y and y.id == x.id and y.count < max then
			local n = math.min(r.count or x.count, max - y.count)
			x.count, y.count = x.count - n, y.count + n
			if x.count == 0 then bags[a[1]][a[2]] = nil end
		elseif r.count and r.count < x.count then
			if y or not fits(x, b[1]) then Sim.stats.rejected = Sim.stats.rejected + 1
			else x.count = x.count - r.count; bags[b[1]][b[2]] = { id = x.id, count = r.count } end
		elseif fits(x, b[1]) and fits(y, a[1]) then
			bags[a[1]][a[2]], bags[b[1]][b[2]] = y, x
		else Sim.stats.rejected = Sim.stats.rejected + 1 end
		x.locked = nil
	end
	if y then y.locked = nil end
	locks(a, b); Sim.fire("BAG_UPDATE", a[1]); if a[1] ~= b[1] then Sim.fire("BAG_UPDATE", b[1]) end
end
local function answerRemove(r)
	local i = bags[r.from[1]][r.from[2]]
	if i and r.sell then Sim.money = Sim.money + (items[i.id].price or 0) * i.count end
	bags[r.from[1]][r.from[2]] = nil
	Sim.fire("BAG_UPDATE", r.from[1])
end
function Sim.step(dt)
	dt = dt or 0.02
	Sim.now = Sim.now + dt
	while queue[1] and queue[1].at <= Sim.now do
		local r = table.remove(queue, 1)
		if r.to then answerMove(r) else answerRemove(r) end
	end
	for _, f in ipairs(frames) do if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, dt) end end
end
-- runs until done() is true; returns false on timeout
function Sim.run(done, timeout)
	local stop = Sim.now + (timeout or 60)
	while not done() do if Sim.now > stop then return false end Sim.step() end
	return true
end

-- addon loading -------------------------------------------------------------
function Sim.load(folder, name)
	local private = {}
	for line in assert(io.open(folder .. "/" .. name .. ".toc")):lines() do
		line = line:gsub("^\239\187\191", ""):gsub("[\r%s]+$", ""):gsub("\\", "/")
		if line:match("%.lua$") and not line:match("^#") then assert(loadfile(folder .. "/" .. line))(name, private) end
	end
	Sim.fire("ADDON_LOADED", name); Sim.fire("PLAYER_LOGIN")
	return private
end

-- client API ----------------------------------------------------------------
bit = bit or { band = function(a, b)
	local r, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then r = r + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return r
end }
function GetTime() return Sim.now end
function InCombatLockdown() return nil end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove, format = table.insert, table.remove, string.format
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) Sim.lastMessage = text end }
function hooksecurefunc(name, hook)
	local original = _G[name]
	_G[name] = function(...) local r = { original(...) }; hook(...); return unpack(r) end
end
function CreateFrame()
	local f = { events = {}, scripts = {}, shown = true }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:UnregisterEvent(e) self.events[e] = nil end
	function f:SetScript(s, fn) self.scripts[s] = fn end
	function f:GetScript(s) return self.scripts[s] end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:IsShown() return self.shown and 1 or nil end
	frames[#frames + 1] = f
	return f
end

local function idOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
local function linkOf(id) return "|cffffffff|Hitem:" .. id .. ":0:0:0:0:0:0:0:80|h[" .. items[id].name .. "]|h|r" end
function GetItemInfo(item)
	local id = idOf(item); local d = id and items[id]
	if not d then return end
	return d.name, linkOf(id), d.quality or 1, d.level or 1, d.required or 0, d.type or "Miscellaneous",
		d.subtype or "Junk", d.stack or 1, d.equip or "", d.texture or "", d.price or 0
end
function GetItemFamily(item) local d = items[idOf(item)]; return d and (d.family or 0) end
function GetContainerNumSlots(bag) return reachable(bag) and bags[bag].size or 0 end
function GetContainerNumFreeSlots(bag)
	if not reachable(bag) then return 0, 0 end
	local free = 0
	for slot = 1, bags[bag].size do if not bags[bag][slot] then free = free + 1 end end
	return free, bags[bag].family
end
function GetContainerItemInfo(bag, slot)
	local i = reachable(bag) and bags[bag][slot]
	if not i then return end
	local d = items[i.id]
	return d.texture or "", i.count, i.locked and 1 or nil, d.quality or 1, nil, nil, linkOf(i.id)
end
function GetContainerItemLink(bag, slot) local i = reachable(bag) and bags[bag][slot]; if i then return linkOf(i.id) end end
function GetContainerItemID(bag, slot) local i = reachable(bag) and bags[bag][slot]; if i then return i.id end end

function CursorHasItem() return cursor and 1 or nil end
function GetCursorInfo()
	if cursor then local id = bags[cursor[1]][cursor[2]].id; return "item", id, linkOf(id) end
end
function ClearCursor()
	if not cursor then return end
	local c = cursor; cursor = nil
	local i = bags[c[1]][c[2]]; if i then i.locked = nil end
	locks(c)
end
local function pick(bag, slot, count)
	local i = bags[bag][slot]
	if not i then return end
	if i.locked then Sim.stats.busy = Sim.stats.busy + 1 return end
	i.locked = true; cursor = { bag, slot, count }; locks(cursor)
end
function PickupContainerItem(bag, slot)
	if not reachable(bag) then return end
	if not cursor then return pick(bag, slot) end
	if cursor[1] == bag and cursor[2] == slot then return ClearCursor() end
	local i = bags[bag][slot]
	if i and i.locked then Sim.stats.busy = Sim.stats.busy + 1 return end
	if i then i.locked = true end
	local c = cursor; cursor = nil
	send({ from = { c[1], c[2] }, to = { bag, slot }, count = c[3] })
	locks({ bag, slot })
end
function SplitContainerItem(bag, slot, count) if not cursor and reachable(bag) then pick(bag, slot, count) end end
function DeleteCursorItem()
	if cursor then local c = cursor; cursor = nil; send({ from = { c[1], c[2] } }) end
end
-- simplified: at a vendor it sells; moving to and from the bank is up to the test
function UseContainerItem(bag, slot)
	local i = reachable(bag) and bags[bag][slot]
	if not i or not Sim.merchantOpen or (items[i.id].price or 0) == 0 then return end
	if i.locked then Sim.stats.busy = Sim.stats.busy + 1 return end
	i.locked = true; send({ from = { bag, slot }, sell = true }); locks({ bag, slot })
end

return Sim
