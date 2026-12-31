-- Records what the player does with items, as examples for the recommendations
-- of version 0.4. Only an action that the server has carried out is recorded.
-- How the records are saved is known only here. The others ask what has been done, see
-- History.record.
local _, ns = ...
local History = {}
ns.History = History
local Items, Contents = ns.Items, ns.Contents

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

-- The same, but what is done with many stacks in a row, such as auctions, is one entry with
-- the sum. Otherwise it would fill the history.
local function addUp(id, label, count, features)
	for i = #ns.char.history, 1, -1 do
		local e = ns.char.history[i]
		if time() - e.time >= TOGETHER then break end
		if e.id == id and e.label == label then
			if ns.char.recording then e.count = e.count + count end
			return
		end
	end
	add(id, label, count, features)
end

local function remove(list, entry)
	for i = #list, 1, -1 do
		if list[i] == entry then table.remove(list, i) return end
	end
end

-- Remembers that the player does not want this action (label, to) with the item while
-- carrying so many. It counts as often against it as weight says. The player asks for it, so
-- also with recording off.
function History.reject(id, label, to, weight, carried)
	local rejection = { id = id, label = label, to = to, weight = weight, carried = carried, time = time() }
	table.insert(ns.char.rejected, rejection)
	return rejection
end
function History.unreject(rejection) remove(ns.char.rejected, rejection) end

-- The same text again means that nothing has been recorded or removed since, and that the same
-- is rejected.
function History.state()
	local parts = { History.changes }
	for _, r in ipairs(ns.char.rejected) do table.insert(parts, table.concat({ r.id, r.label, r.to or "", r.weight }, " ")) end
	return table.concat(parts, "\n")
end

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

-- Herbs are milled five at a time, so fewer are a rest that cannot be used yet.
local HERBS, LOT = 32, 5 -- the bit of herb bags
local function isRest(family, carried) return family and bit.band(family, HERBS) ~= 0 and carried < LOT end

-- How many the character had when it was done. After a deposit only the others were counted.
local function carriedAt(e)
	local owned = math.max(e.f and e.f.owned or 0, 0)
	return e.label == "bank" and owned + e.count or math.max(owned, e.count)
end

-- Whether what was done says something about so many of the item: putting a rest into the bank
-- says nothing about enough to mill, and milling nothing about a rest.
local function applies(e, carried)
	if not carried then return true end
	if isRest(e.family, carried) then return e.label ~= "craft" end
	return not (e.label == "bank" and isRest(e.family, e.carried))
end

-- For items that are put up for auction or used in a profession the bank is only a store on
-- the way. So what was put there before the last time does not count: item ID -> position of
-- the last time.
local FINAL = { auction = true, craft = true }
local function lastFinal(history)
	local last = {}
	for i, e in ipairs(history) do if FINAL[e.label] then last[e.id] = i end end
	return last
end

-- What this character has done, or all characters together with everyone. Returns
--   times     the times something was done, a list of { id, label, to, f, family, carried }:
--             label is the kind of action, f the features as from History.describe, carried
--             how many there were. The same action again right after is not another time.
--   examples  the same with every repetition, for the model
-- Neither has what was only stored in the bank, see lastFinal. But times has the rests of herbs
-- that were put there.
--   done(id, carried)  what was done with this item: a list of { label, to, n }, and the
--             total. With carried only what says something about so many, see applies.
--   rejected(id, action, carried)  how often the player did not want this (label, to)
--             recommended, { count, weight }, or nil
-- With everyone, only entries with the current features count, so f is always there.
function History.record(everyone)
	local times, examples, rejections = {}, {}, {}
	for _, char in pairs(everyone and ns.db.chars or { ns.char }) do
		local lastTime, final = {}, lastFinal(char.history or {})
		for i, e in ipairs(char.history or {}) do
			local stored = e.label == "bank" and final[e.id] and i < final[e.id]
			local family, carried = e.f and familyOf(e), carriedAt(e)
			if (not stored or isRest(family, carried)) and (not everyone or e.f and e.f.v == FEATURES) then
				local entry = { id = e.id, label = e.label, to = e.to, f = e.f, family = family, carried = carried }
				if not stored then table.insert(examples, entry) end
				local key = keyOf(e.id, e)
				if not lastTime[key] or e.time - lastTime[key] >= TOGETHER then table.insert(times, entry) end
				lastTime[key] = e.time
			end
		end
		for _, r in ipairs(char.rejected or {}) do
			local key = keyOf(r.id, r)
			rejections[key] = rejections[key] or {}
			table.insert(rejections[key], r)
		end
	end

	local record = { times = times, examples = examples }
	function record.done(id, carried)
		local actions, byKey, total = {}, {}, 0
		for _, e in ipairs(times) do
			if e.id == id and applies(e, carried) then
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
	function record.rejected(id, action, carried)
		local family, sum = GetItemFamily(id), nil
		for _, r in ipairs(rejections[keyOf(id, action)] or {}) do
			-- Up to 0.4 the number was not saved, and rests were not told apart.
			if not carried or isRest(family, carried) == isRest(family, r.carried or LOT) then
				sum = sum or { count = 0, weight = 0 }
				sum.count, sum.weight = sum.count + 1, sum.weight + r.weight
			end
		end
		return sum
	end
	return record
end

-- The names of those this character (from ns.db.chars) has mailed to by hand, some more than once.
function History.mailedTo(char)
	local names = {}
	for _, e in ipairs(char.history or {}) do if e.to then table.insert(names, e.to) end end
	return names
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

local function hook(name, handler)
	hooksecurefunc(name, function(...) if not ns.acting and ns.char then handler(...) end end)
end

-- professions ---------------------------------------------------------------
-- Milling, prospecting and disenchanting: a spell that waits for an item to be clicked. The
-- hooks run after the click, when it no longer waits, so this is how it was before.
local targeting = false
local function checkTargeting() targeting = SpellIsTargeting() and true or false end
for _, name in ipairs({ "CastSpell", "CastSpellByName", "UseAction" }) do hook(name, checkTargeting) end -- a macro does both at once

-- spell ID -> how many items it uses up, and its name for History.onProfession
local DESTROYS = { [51005] = { count = 5, kind = "milling" }, [31252] = { count = 5, kind = "prospecting" }, [13262] = { count = 1, kind = "disenchanting" } }
local target   -- { info, features }: the item clicked last with a spell
local making   -- { spell, reagents }: the recipe used last; reagents: list of { info, count, features }

-- Returns whether a spell was waiting. Then the item has not been used or picked up.
local function targeted(info, bag, slot)
	if not targeting then return false end
	checkTargeting()
	target = info and { info = info, features = describe(info, bag, slot) }
	return true
end

hook("DoTradeSkill", function(index)
	local link = GetTradeSkillRecipeLink(index)
	local spell = link and tonumber(link:match("enchant:(%d+)"))
	making = { spell = spell and GetSpellInfo(spell) or GetTradeSkillInfo(index), reagents = {} }
	for i = 1, GetTradeSkillNumReagents(index) do
		local reagent = GetTradeSkillReagentItemLink(index, i)
		local info = reagent and Items.info(reagent)
		local _, _, count = GetTradeSkillReagentInfo(index, i)
		if info then table.insert(making.reagents, { info = info, count = count, features = describe(info) }) end
	end
end)

local listeners = {}
-- Calls listener(kind) whenever the server has confirmed one of them: "craft" for a piece made
-- by a recipe, "milling", "prospecting" or "disenchanting". Also if recording is off.
function History.onProfession(listener) table.insert(listeners, listener) end
local function tell(kind) for _, listener in ipairs(listeners) do listener(kind) end end

-- Comes once for each piece that is made.
ns.on("UNIT_SPELLCAST_SUCCEEDED", function(unit, spell)
	if unit ~= "player" then return end
	if making and making.spell == spell then
		for _, r in ipairs(making.reagents) do addUp(r.info.id, "craft", r.count, r.features) end
		return tell("craft")
	end
	for id, use in pairs(DESTROYS) do
		if GetSpellInfo(id) == spell then
			if target then addUp(target.info.id, "craft", use.count, target.features) end
			target = nil
			return tell(use.kind)
		end
	end
end)

-- cursor --------------------------------------------------------------------
local held -- the item the player has taken from a bag

local function pickedUp(bag, slot, count)
	if targeted(Items.read(bag, slot), bag, slot) then held = nil return end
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
-- With one of these windows open, or on a visit, a right click does not use the item.
local windows = {}
for _, pair in ipairs({ { "TRADE_SHOW", "TRADE_CLOSED" }, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" } }) do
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
	if targeted(Items.read(bag, slot), bag, slot) then return end
	if ns.Visit.at("vendor") then
		local item = look(bag, slot)
		if item and item.info.price > 0 then watch(item, soldByHand) end
	elseif not ns.Visit.at() and not next(windows) then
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

-- A macro for milling can name the item instead of its slot. A button of another addon, such
-- as the one of Enchantrix, does it with SpellTargetItem.
for _, name in ipairs({ "UseItemByName", "SpellTargetItem" }) do
	if _G[name] then
		hook(name, function(item)
			local _, link = GetItemInfo(item)
			targeted(link and Items.info(link))
		end)
	end
end

-- auction house -------------------------------------------------------------
-- The item is known only by its name, and only until the auction has been created.
local offered -- { info, features }: what was last put into the slot for a new auction
local posting -- { info, features, count }: the auctions started last, count in each of them
ns.on("NEW_AUCTION_UPDATE", function()
	local name = GetAuctionSellItemInfo()
	if not name then return end
	offered = nil
	Items.each(ns.BAGS, function(bag, slot, info)
		if not offered and info.name == name then offered = { info = info, features = describe(info, bag, slot) } end
	end)
end)
hook("StartAuction", function(_, _, _, count)
	posting = offered and { info = offered.info, features = offered.features, count = count or 1 }
end)
-- The game says this for every single auction that the server has created.
ns.on("CHAT_MSG_SYSTEM", function(text)
	if posting and text == ERR_AUCTION_STARTED then addUp(posting.info.id, "auction", posting.count, posting.features) end
end)
ns.on("AUCTION_HOUSE_CLOSED", function() offered, posting = nil, nil end)

-- mail ----------------------------------------------------------------------
local mail
hook("SendMail", function(to)
	mail = {}
	to = ns.Recipients.spell(to)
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
-- Only what is in the bank at the end counts, so an item that is taken out again is not
-- recorded.
local byRule = {} -- item ID -> how many BagBrAIn has deposited by rule, less those withdrawn
function History.bankedByRule(id, n) byRule[id] = (byRule[id] or 0) + n end
-- Only for Visit.lua. When the bank is closed, all moves must have their outcome.
function History.opened(kind) if kind == "bank" then wipe(byRule) end end
function History.closed(kind)
	if kind ~= "bank" then return end
	for id, item in pairs(Contents.deposited()) do
		local n = item.count - (byRule[id] or 0)
		if n > 0 then add(id, "bank", n, describe(item.info)) end
	end
end

-- carrying ------------------------------------------------------------------
local function checkCarried()
	local carried, present = ns.char.carried, Contents.of("bags")
	if not next(present) then return end -- bags not loaded yet
	for id in pairs(carried) do if not present[id] then carried[id] = nil end end
	for id, item in pairs(present) do
		if not carried[id] then
			carried[id] = time()
		elseif carried[id] ~= true and time() - carried[id] >= LONG then
			carried[id] = true
			add(id, "keep", item.count, describe(item.info))
		end
	end
end

local elapsedSum = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, elapsed)
	checkTargeting()
	elapsedSum = elapsedSum + elapsed
	if elapsedSum >= SCAN then
		elapsedSum = 0
		if ns.char and ns.char.recording then checkCarried() end
	end
end)
