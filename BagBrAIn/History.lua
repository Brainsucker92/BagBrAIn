-- Records what the player does with items, as examples for the recommendations
-- of version 0.4. Only an action that the server has carried out is recorded.
-- How the records are saved is known only here. The others ask what has been done, see
-- History.record.
local _, ns = ...
local History = {}
ns.History = History
local Items = ns.Items

local LIMIT = 2000
local FEATURES = 1            -- increase when the stored features change
local DAY = 24 * 60 * 60
local LONG = 7 * DAY          -- carrying something this long counts as "keep"
local SCAN = 60               -- how often to look at what is being carried
local FORGET = 10             -- give up waiting for the server after this time
local TOGETHER = 600          -- the same again within this time counts as once, such as several stacks

ns.on("PLAYER_LOGIN", function()
	ns.char.history = ns.char.history or {}
	ns.char.carried = ns.char.carried or {} -- item ID -> carried since, or true once recorded
	ns.char.rejected = ns.char.rejected or {} -- recommendations the player did not want
	if ns.char.recording == nil then ns.char.recording = true end
end)

-- entries -------------------------------------------------------------------
-- The features have to be read while the item still exists.
local function describe(info, bag, slot)
	local bind, usable = Items.tooltip(bag, slot, info.link)
	local _, class = UnitClass("player")
	return {
		v = FEATURES, quality = info.quality, type = info.type, subtype = info.subtype, equip = info.equip,
		bind = bind, level = info.level, required = info.required, charLevel = UnitLevel("player"), class = class,
		price = info.price, stack = info.stack, owned = GetItemCount(info.id), usable = usable,
	}
end

History.describe = describe
History.changes = 0 -- how many entries have been added or removed since login

local function add(id, label, count, features, to)
	if not ns.char.recording then return end
	local entry = { id = id, label = label, count = count, to = to, time = time(), f = features }
	table.insert(ns.char.history, entry)
	History.changes = History.changes + 1
	while #ns.char.history > LIMIT do table.remove(ns.char.history, 1) end
	return entry
end

local function remove(list, entry)
	for i = #list, 1, -1 do
		if list[i] == entry then table.remove(list, i) return end
	end
end

-- Remembers that the player does not want this action (label, to) with the item. It counts
-- as often against it as weight says. The player asks for it, so also with recording off.
function History.reject(id, label, to, weight)
	local rejection = { id = id, label = label, to = to, weight = weight, time = time() }
	table.insert(ns.char.rejected, rejection)
	return rejection
end
function History.unreject(rejection) remove(ns.char.rejected, rejection) end

-- The same text again means that nothing has been recorded, removed or rejected since.
function History.state() return History.changes .. " " .. #ns.char.rejected end

function History.clear()
	History.changes = History.changes + #ns.char.history
	wipe(ns.char.history)
	wipe(ns.char.carried)
	wipe(ns.char.rejected)
end

-- Returns whether recording is on, and the number of entries of this character.
function History.recording() return ns.char.recording, #ns.char.history end

function History.setRecording(on)
	ns.char.recording = on
	if not on then wipe(ns.char.carried) end -- nobody keeps this up to date now
end

-- asking --------------------------------------------------------------------
-- An item and what was done with it. Mailing it to someone else is something else.
local function keyOf(id, action) return id .. " " .. action.label .. " " .. (action.to or "") end

-- The profession bags an item fits into, as a bit mask: 0 for none, nil if the client does
-- not know the item. Read when asked and not saved, so older entries have it as well.
local function familyOf(e)
	if e.f.equip == "INVTYPE_BAG" or e.f.equip == "INVTYPE_QUIVER" then return 0 end -- it would say what they hold
	return GetItemFamily(e.id)
end

-- What this character has done, or all characters together with everyone. Returns
--   times     the times something was done, a list of { id, label, to, f, family }: label is
--             the kind of action, f the features as from History.describe. The same action
--             again right after is not another time.
--   examples  the same without leaving anything out, for the model
--   done(id)  what was done with this item: a list of { label, to, n }, and the total
--   rejected(id, action)  how often the player did not want this (label, to) recommended,
--             { count, weight }, or nil
-- With everyone, only entries with the current features count, so f is always there.
function History.record(everyone)
	local times, examples, rejections = {}, {}, {}
	for _, char in pairs(everyone and ns.db.chars or { ns.char }) do
		local lastTime = {}
		for _, e in ipairs(char.history or {}) do
			if not everyone or e.f and e.f.v == FEATURES then
				local entry = { id = e.id, label = e.label, to = e.to, f = e.f, family = e.f and familyOf(e) }
				table.insert(examples, entry)
				local key = keyOf(e.id, e)
				if not lastTime[key] or e.time - lastTime[key] >= TOGETHER then table.insert(times, entry) end
				lastTime[key] = e.time
			end
		end
		for _, r in ipairs(char.rejected or {}) do
			local key = keyOf(r.id, r)
			local sum = rejections[key] or { count = 0, weight = 0 }
			sum.count, sum.weight = sum.count + 1, sum.weight + r.weight
			rejections[key] = sum
		end
	end

	local record = { times = times, examples = examples }
	function record.done(id)
		local actions, byKey, total = {}, {}, 0
		for _, e in ipairs(times) do
			if e.id == id then
				local key = keyOf(id, e)
				if not byKey[key] then
					byKey[key] = { label = e.label, to = e.to, n = 0 }
					table.insert(actions, byKey[key])
				end
				byKey[key].n = byKey[key].n + 1
				total = total + 1
			end
		end
		return actions, total
	end
	function record.rejected(id, action) return rejections[keyOf(id, action)] end
	return record
end

-- The name of somebody one of the player's characters has mailed to by hand, as it is
-- written, or nil. No matter whether the text is in capitals.
function History.recipient(text)
	text = text:lower()
	for _, char in pairs(ns.db.chars) do
		for _, e in ipairs(char.history or {}) do if e.to and e.to:lower() == text then return e.to end end
	end
end

-- Reads the item in a slot, or nil.
local function look(bag, slot)
	local info, count = Items.read(bag, slot)
	if info then return { bag = bag, slot = slot, info = info, count = count, features = describe(info, bag, slot) } end
end

-- waiting for the server ----------------------------------------------------
local watched = {}
-- Calls confirmed(item) once the items have left their slot.
local function watch(item, confirmed)
	local id, count = GetContainerItemID(item.bag, item.slot), select(2, GetContainerItemInfo(item.bag, item.slot))
	if id ~= item.info.id then return end
	table.insert(watched, { item = item, had = count, confirmed = confirmed, untilTime = GetTime() + FORGET })
end

ns.on("BAG_UPDATE", function()
	for i = #watched, 1, -1 do
		local w = watched[i]
		local id = GetContainerItemID(w.item.bag, w.item.slot)
		local _, count = GetContainerItemInfo(w.item.bag, w.item.slot)
		if id ~= w.item.info.id or count < w.had then
			table.remove(watched, i)
			w.confirmed(w.item)
		elseif GetTime() > w.untilTime then
			table.remove(watched, i)
		end
	end
end)

-- cursor --------------------------------------------------------------------
local held -- the item the player has taken from a bag

local function hook(name, handler)
	hooksecurefunc(name, function(...) if not ns.acting and ns.char then handler(...) end end)
end

local function pickedUp(bag, slot, count)
	local kind, id = GetCursorInfo()
	if kind ~= "item" then held = nil return end
	if id ~= GetContainerItemID(bag, slot) then return end
	held = look(bag, slot)
	if held and count then held.count = count end
end
hook("PickupContainerItem", function(bag, slot) pickedUp(bag, slot) end)
hook("SplitContainerItem", pickedUp)
for _, name in ipairs({ "PickupInventoryItem", "PickupGuildBankItem", "SplitGuildBankItem" }) do
	hook(name, function() held = nil end)
end

hook("DeleteCursorItem", function()
	if held then watch(held, function(item) add(item.info.id, "trash", item.count, item.features) end) end
	held = nil
end)

-- vendor --------------------------------------------------------------------
-- Everything sold since login: { id, count, entry }. The entry is missing for
-- sales by rule and if recording was off. Needed to find the right one when it is bought back.
local sales = {}
function History.sold(id, count, entry) table.insert(sales, { id = id, count = count, entry = entry }) end

local function soldByHand(item)
	History.sold(item.info.id, item.count, add(item.info.id, "sell", item.count, item.features))
end
hook("PickupMerchantItem", function()
	if held and not CursorHasItem() then watch(held, soldByHand) end
	held = nil
end)
hook("BuybackItem", function(index)
	local link = GetBuybackItemLink(index)
	local id = link and tonumber(link:match("item:(%d+)"))
	local _, _, _, count = GetBuybackItemInfo(index)
	for i = #sales, 1, -1 do
		if sales[i].id == id and sales[i].count == count then
			if sales[i].entry then
				remove(ns.char.history, sales[i].entry)
				History.changes = History.changes + 1
			end
			table.remove(sales, i)
			return
		end
	end
end)

-- using ---------------------------------------------------------------------
-- With one of these windows open, a right click does not use the item.
local windows = {}
for _, pair in ipairs({ { "MAIL_SHOW", "MAIL_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" },
	{ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" } }) do
	ns.on(pair[1], function() windows[pair[1]] = true end)
	ns.on(pair[2], function() windows[pair[1]] = nil end)
end

local used = {} -- item ID -> time of the last entry; food would fill the history otherwise
local function use(info, bag, slot)
	if used[info.id] and time() - used[info.id] < DAY then return end
	used[info.id] = time()
	add(info.id, "keep", 1, describe(info, bag, slot))
end

hook("UseContainerItem", function(bag, slot)
	if ns.merchantOpen then
		local item = look(bag, slot)
		if item and item.info.price > 0 then watch(item, soldByHand) end
	elseif not ns.bankOpen and not next(windows) then
		local info = Items.read(bag, slot)
		if info then use(info, bag, slot) end
	end
end)
hook("UseAction", function(action)
	local kind, id = GetActionInfo(action)
	if kind ~= "item" or GetItemCount(id) == 0 then return end
	local _, link = GetItemInfo(id)
	local info = link and Items.info(link)
	if info then use(info) end
end)

-- mail ----------------------------------------------------------------------
local mail
hook("SendMail", function(to)
	mail = {}
	to = to:sub(1, 1):upper() .. to:sub(2):lower()
	for i = 1, ATTACHMENTS_MAX_SEND do
		local link = GetSendMailItemLink(i)
		local info = link and Items.info(link)
		if info then
			local _, _, count = GetSendMailItem(i)
			table.insert(mail, { id = info.id, count = count, features = describe(info), to = to })
		end
	end
end)
ns.on("MAIL_SEND_SUCCESS", function()
	for _, item in ipairs(mail or {}) do add(item.id, "mail", item.count, item.features, item.to) end
	mail = nil
end)
ns.on("MAIL_FAILED", function() mail = nil end)

-- bank ----------------------------------------------------------------------
-- Only the difference between opening and closing the bank counts, so an item
-- that is taken out again is not recorded.
local function count(bags)
	local counts, infos = {}, {}
	Items.each(bags, function(_, _, info, n)
		counts[info.id] = (counts[info.id] or 0) + n
		infos[info.id] = info
	end)
	return { counts = counts, infos = infos }
end

local atOpen, latest, stale
local byRule = {} -- item ID -> how many BagBrAIn has deposited by rule, less those withdrawn
function History.bankedByRule(id, n) byRule[id] = (byRule[id] or 0) + n end
local function countBoth() return { bags = count(ns.BAGS), bank = count(ns.BANK) } end
ns.on("BANKFRAME_OPENED", function() atOpen = countBoth(); wipe(byRule); latest, stale = atOpen, false end)
local function bankChanged() stale = true end
ns.on("BAG_UPDATE", bankChanged)
ns.on("PLAYERBANKSLOTS_CHANGED", bankChanged)
ns.on("BANKFRAME_CLOSED", function()
	if not atOpen then return end -- the event can come twice
	for id, now in pairs(latest.bank.counts) do
		local deposited = now - (atOpen.bank.counts[id] or 0)
		local taken = (atOpen.bags.counts[id] or 0) - (latest.bags.counts[id] or 0)
		local n = math.min(deposited, taken) - (byRule[id] or 0)
		if n > 0 then add(id, "bank", n, describe(latest.bank.infos[id])) end
	end
	atOpen, latest = nil, nil
end)

-- carrying ------------------------------------------------------------------
local function checkCarried()
	local carried, present = ns.char.carried, count(ns.BAGS)
	if not next(present.counts) then return end -- bags not loaded yet
	for id in pairs(carried) do if not present.counts[id] then carried[id] = nil end end
	for id, n in pairs(present.counts) do
		if not carried[id] then
			carried[id] = time()
		elseif carried[id] ~= true and time() - carried[id] >= LONG then
			carried[id] = true
			add(id, "keep", n, describe(present.infos[id]))
		end
	end
end

local elapsedSum = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, elapsed)
	-- The bank cannot be read any more once it is closed, so keep up with it.
	if stale and atOpen then latest, stale = countBoth(), false end
	elapsedSum = elapsedSum + elapsed
	if elapsedSum >= SCAN then
		elapsedSum = 0
		if ns.char and ns.char.recording then checkCarried() end
	end
end)
