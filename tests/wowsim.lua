-- A small simulation of the WoW 3.3.5a client for testing without the game.
-- It models bags, bank, cursor, slot locks, server delay, vendor with buyback,
-- sending mail, equipment and sets, item tooltips, combat, events,
-- the guild bank, spells that use up an item, recipes and creating auctions.
-- Not simulated yet: receiving mail, trade.
local Sim = { now = 0, latency = 0.1, merchantOpen = false, bankOpen = false, money = 0 }
local items, bags, queue, frames, labels, cursor = {}, {}, {}, {}, {}, nil
local sold, attached, originals = {}, {}, {}
Sim.stats = { requests = 0, rejected = 0, busy = 0 }

-- setup ---------------------------------------------------------------------
-- def: name, quality, level, type, subtype, stack, texture, price, family, equip,
-- bind (a tooltip text such as ITEM_SOULBOUND), quest, red (cannot be used),
-- uncached (the client has no data yet). For a bag, family is what it can hold.
function Sim.defineItem(id, def) items[id] = def end
function Sim.itemName(id) return items[id].name end
-- bag -1 is the bank, 5-11 are bank bags; family ~= 0 makes it special-purpose
function Sim.setBag(bag, size, family) bags[bag] = { size = size, family = family or 0 } end
-- extra replaces the enchant, gem, ... part of the link. bind: only this one is bound, like an
-- item that the character has worn.
function Sim.put(bag, slot, id, count, extra, bind) bags[bag][slot] = id and { id = id, count = count or 1, extra = extra, bind = bind } or nil end
local function bindOf(i) return i.bind or items[i.id].bind end
function Sim.get(bag, slot) local i = bags[bag][slot]; if i then return i.id, i.count end end
function Sim.reset()
	for name, original in pairs(originals) do _G[name] = original end
	bags, queue, frames, cursor, sold, attached, originals = {}, {}, {}, nil, {}, {}, {}
	labels = {}
	UISpecialFrames, Sim.menu = {}, {}
	Sim.countMoves, Sim.faction, Sim.player, Sim.realm = nil
	Sim.mailError, Sim.failTimes = nil
	ERR_MAIL_TARGET_NOT_FOUND, ERR_MAIL_DATABASE_ERROR = "Cannot find mail recipient.", "Internal mail database error."
	Sim.messages, Sim.equipped, Sim.sets, Sim.actions, Sim.sentMail = {}, {}, {}, {}, {}
	Sim.guildOpen, Sim.guildTabs, Sim.guildTab, Sim.guildQueries = false, {}, 1, 0
	Sim.popup, Sim.purse, Sim.mailMoney = nil, 100000, 0
	Sim.recipes, Sim.castFails, Sim.auctionFails = {}, false, false; Sim.casting = nil
	Sim.inCombat, Sim.targeting, Sim.mailFails = false, false, false
	Sim.updateDelay = nil -- seconds between the updates of the two slots of a move
	Sim.onRequest = nil -- called with every request, returns true to have the server ignore it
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
function Sim.moving() -- only moves, not answers about a guild bank tab
	local n = 0
	for _, r in ipairs(queue) do if r.to then n = n + 1 end end
	return n
end

-- events and time -----------------------------------------------------------
function Sim.fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end
-- The tabs of the guild bank are kept as bags 101, 102, ...
local GUILD = 100
local function locks(...)
	for _, p in ipairs({ ... }) do
		if p[1] > GUILD then Sim.fire("GUILDBANK_ITEM_LOCK_CHANGED") else Sim.fire("ITEM_LOCK_CHANGED", p[1], p[2]) end
	end
end
local function updated(bag) if bag > GUILD then Sim.fire("GUILDBANKBAGSLOTS_CHANGED") else Sim.fire("BAG_UPDATE", bag) end end
local function reachable(bag) return bags[bag] and (bag >= 0 and bag <= 4 or Sim.bankOpen) end
local function fits(item, bag)
	local family = bags[bag].family
	if not item or family == 0 then return true end
	local d = items[item.id]
	return d.equip ~= "INVTYPE_BAG" and d.equip ~= "INVTYPE_QUIVER" and bit.band(d.family or 0, family) ~= 0
end
local function send(request) request.at = Sim.now + Sim.latency; Sim.stats.requests = Sim.stats.requests + 1; queue[#queue + 1] = request end
local function answerMove(r)
	local a, b = r.from, r.to
	local x, y = bags[a[1]][a[2]], bags[b[1]][b[2]]
	local yCount = y and y.count
	if x and (Sim.onRequest and Sim.onRequest(x.id, a, b) or Sim.guildRefuses(r, x, y)) then
		Sim.stats.rejected = Sim.stats.rejected + 1
		x.locked = nil
	elseif x then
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
	if Sim.updateDelay then -- the target slot is updated later than the source slot
		local new = bags[b[1]][b[2]]
		local late = { at = Sim.now + Sim.updateDelay, answer = function() bags[b[1]][b[2]] = new; updated(b[1]) end }
		local i = 1
		while queue[i] and queue[i].at <= late.at do i = i + 1 end
		table.insert(queue, i, late)
		bags[b[1]][b[2]] = y and { id = y.id, count = yCount, extra = y.extra }
	end
	locks(a, b); updated(a[1]); if a[1] ~= b[1] then updated(b[1]) end
end
-- The guild bank allows a move only if the permissions of the tab do, the item is
-- not bound, and it fits completely. Every withdrawal counts against the limit.
function Sim.guildRefuses(r, x, y)
	local into, out = r.to[1] > GUILD, r.from[1] > GUILD
	if not into and not out then return false end
	-- Within one tab nothing is withdrawn, and items can change places. Only a split
	-- stack has to fit completely. Sim.countMoves: a server that counts these moves.
	if into and out and r.to[1] == r.from[1] then
		local own = Sim.guildTabs[r.from[1] - GUILD]
		if Sim.countMoves and own.remaining > 0 then own.remaining = own.remaining - 1 end
		return (r.count and y and (y.id ~= x.id or y.count + r.count > (items[x.id].stack or 1))) and true or false
	end
	local tab = Sim.guildTabs[(into and r.to[1] or r.from[1]) - GUILD]
	local count = r.count or x.count
	if y and (y.id ~= x.id or y.count + count > (items[x.id].stack or 1)) then return true end
	if into and not out then return not tab.canDeposit or bindOf(x) == ITEM_SOULBOUND end
	if out and not into then
		if tab.remaining == 0 then return true end
		if tab.remaining > 0 then tab.remaining = tab.remaining - 1 end
	end
	return false
end
local function answerRemove(r)
	local i = bags[r.from[1]][r.from[2]]
	if i and Sim.onRequest and Sim.onRequest(i.id, r.from) then
		Sim.stats.rejected = Sim.stats.rejected + 1
		i.locked = nil
		return locks(r.from)
	end
	if i and r.sell then
		Sim.money = Sim.money + (items[i.id].price or 0) * i.count
		i.locked = nil
		table.insert(sold, i)
		if #sold > 12 then table.remove(sold, 1) end
	end
	bags[r.from[1]][r.from[2]] = nil
	Sim.fire("BAG_UPDATE", r.from[1])
end
function Sim.step(dt)
	dt = dt or 0.02
	Sim.now = Sim.now + dt
	while queue[1] and queue[1].at <= Sim.now do
		local r = table.remove(queue, 1)
		if r.answer then r.answer() elseif r.to then answerMove(r) else answerRemove(r) end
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
-- missing: file name -> true for files that the game does not find, as after /reload if
-- they are new.
function Sim.load(folder, name, missing)
	local private = {}
	for line in assert(io.open(folder .. "/" .. name .. ".toc")):lines() do
		line = line:gsub("^\239\187\191", ""):gsub("[\r%s]+$", ""):gsub("\\", "/")
		if line:match("%.lua$") and not line:match("^#") and not (missing and missing[line]) then assert(loadfile(folder .. "/" .. line))(name, private) end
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
function InCombatLockdown() return Sim.inCombat and 1 or nil end
function Sim.setCombat(on) Sim.inCombat = on; Sim.fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end
function SpellIsTargeting() return Sim.targeting and 1 or nil end
function IsShiftKeyDown() return nil end
Sim.date = 1700000000
function time() return math.floor(Sim.date + Sim.now) end
function UnitName() return Sim.player or "Tester" end -- Sim.player: to play another character
function GetRealmName() return Sim.realm or "Realm" end
function UnitLevel() return 80 end
function UnitFactionGroup() return Sim.faction or "Horde" end
function UnitClass() return "Mage", "MAGE" end
NUM_BAG_SLOTS, NUM_BANKBAGSLOTS, BANK_CONTAINER, ATTACHMENTS_MAX_SEND = 4, 7, -1, 12
ITEM_SOULBOUND, ITEM_ACCOUNTBOUND, ITEM_BIND_TO_ACCOUNT = "Soulbound", "Account Bound", "Binds to account"
ITEM_BIND_QUEST, ITEM_BIND_ON_PICKUP = "Quest Item", "Binds when picked up"
ITEM_BIND_ON_EQUIP, ITEM_BIND_ON_USE = "Binds when equipped", "Binds when used"
function GetCoinTextureString(copper) return copper .. "c" end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove, format = table.insert, table.remove, string.format
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) Sim.lastMessage = text; table.insert(Sim.messages, text) end }
function hooksecurefunc(name, hook)
	local original = assert(_G[name], "hooksecurefunc: no function " .. name)
	originals[name] = originals[name] or original
	_G[name] = function(...) local r = { original(...) }; hook(...); return unpack(r) end
end
local function texts(frameName, side, i)
	local line = { frame = frameName, side = side, i = i }
	function line:GetText() return self.text end
	function line:GetTextColor() if self.red then return 1, 0.125, 0.125 end return 1, 1, 1 end
	function line:IsShown() return self.text and 1 or nil end
	_G[frameName .. "Text" .. side .. i] = line
	return line
end
local function tooltip(f, name)
	local lines = {}
	for i = 1, 8 do lines[i] = { texts(name, "Left", i), texts(name, "Right", i) } end
	local owner, used = nil, 0
	local function line(text, red, right) used = used + 1; lines[used][1].text, lines[used][1].red, lines[used][2].text = text, red, right end
	function f:SetOwner(o) owner = assert(o) end
	function f:ClearLines() used = 0; for _, l in ipairs(lines) do l[1].text, l[2].text = nil, nil end end
	function f:NumLines() return used end
	local function show(id, bind)
		assert(owner, "tooltip without owner stays empty")
		local d = items[id]
		line(d.name)
		bind = bind or d.bind
		if bind or d.quest then line(d.quest and ITEM_BIND_QUEST or bind) end
		if d.red then line("Requires Level 99", true) end
	end
	function f:SetBagItem(bag, slot) local i = bag ~= -1 and bags[bag][slot]; if i then show(i.id, i.bind) end end
	function f:SetInventoryItem(_, slot) local i = slot > 39 and bags[-1][slot - 39]; if i then show(i.id, i.bind) end end
	function f:SetHyperlink(link) show(tonumber(link:match("item:(%d+)"))) end
end
function BankButtonIDToInvSlotID(slot) return slot + 39 end
UIParent, WorldFrame = {}, {}
-- what a widget can do besides events and showing; text and check marks are kept
local function widget(f)
	f.Show = f.Show or function(self) self.shown = true end
	f.Hide = f.Hide or function(self) self.shown = false end
	for _, method in ipairs({ "SetWidth", "SetHeight", "SetMovable", "SetClampedToScreen", "RegisterForDrag",
		"RegisterForClicks", "StartMoving", "StopMovingOrSizing", "ClearAllPoints", "SetPoint", "SetAllPoints",
		"SetFrameStrata", "SetToplevel", "SetBackdrop", "EnableMouse", "SetAutoFocus", "SetNumeric", "SetJustifyH",
		"SetTexture", "SetBackdropColor", "SetFrameLevel", "SetHighlightTexture", "LockHighlight", "UnlockHighlight", "SetValue" }) do f[method] = function() end end
	function f:SetText(text)
		self.text = tostring(text or "")
		if self.scripts and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
	end
	function f:GetText() return self.text or "" end
	function f:SetChecked(on) self.checked = on and true or false end
	function f:GetChecked() return self.checked and 1 or nil end
	return f
end
function Sim.frames() return frames end
-- Whether the player can read this somewhere, also in a window that is not open.
function Sim.shows(wanted)
	for _, text in ipairs(labels) do if type(text.text) == "string" and text.text:find(wanted, 1, true) then return true end end
	return false
end
Minimap = { GetCenter = function() return 100, 100 end, GetEffectiveScale = function() return 1 end }
function GetCursorPosition() return Sim.mouseX or 0, Sim.mouseY or 0 end
-- clicks a widget the way the player would
function Sim.click(f, ...) f.scripts.OnClick(f, ...) end
function GetItemIcon(id) return "icon" .. id end
function GetAuctionItemClasses() return "Armor", "Trade Goods" end
function GetAuctionItemSubClasses(i) if i == 2 then return "Cloth", "Metal & Stone" end return "Cloth" end
function UIDropDownMenu_SetWidth() end
function UIDropDownMenu_SetText(menu, text) menu.text = text end
function UIDropDownMenu_Initialize(menu, init) menu.init = init end
function UIDropDownMenu_CreateInfo() return {} end
function UIDropDownMenu_AddButton(info) table.insert(Sim.menu, info) end
function FauxScrollFrame_Update() end
function FauxScrollFrame_GetOffset(f) return f.offset or 0 end
function FauxScrollFrame_SetOffset(f, offset) f.offset = offset end
function FauxScrollFrame_OnVerticalScroll(f, value, height, update) f.offset = math.floor(value / height + 0.5); update() end
function CreateFrame(kind, name, parent, template)
	local f = { events = {}, scripts = {}, shown = true, kind = kind, template = template }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:UnregisterEvent(e) self.events[e] = nil end
	function f:SetScript(s, fn) self.scripts[s] = fn end
	function f:HookScript(s, fn)
		local old = self.scripts[s]
		self.scripts[s] = old and function(...) old(...); fn(...) end or fn
	end
	function f:GetName() return name end
	function f:SetFocus() if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end end
	function f:ClearFocus() if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end end
	function f:GetScript(s) return self.scripts[s] end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:IsShown() return self.shown and 1 or nil end
	widget(f)
	f.parent = parent
	f.CreateTexture = function() return widget({}) end
	f.CreateFontString = function() local text = widget({}); labels[#labels + 1] = text; return text end
	function f:GetPoint() return "TOPLEFT", nil, "TOPLEFT", 5, -5 end
	if kind == "GameTooltip" then tooltip(f, name) end
	if name then _G[name] = f end
	if template == "FauxScrollFrameTemplate" then _G[name .. "ScrollBar"] = widget({}) end
	frames[#frames + 1] = f
	return f
end

local function idOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
local function linkOf(id, extra)
	return "|cffffffff|Hitem:" .. id .. ":" .. (extra or "0:0:0:0:0:0:0") .. ":80|h[" .. items[id].name .. "]|h|r"
end
function GetItemInfo(item) -- a link, an ID or a name
	local id = idOf(item)
	if not id then for i, d in pairs(items) do if d.name == item then id = i end end end
	local d = id and items[id]
	if not d or d.uncached then return end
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
	return d.texture or "", i.count, i.locked and 1 or nil, d.quality or 1, nil, nil, linkOf(i.id, i.extra)
end
function GetContainerItemLink(bag, slot) local i = reachable(bag) and bags[bag][slot]; if i then return linkOf(i.id, i.extra) end end
function GetContainerItemID(bag, slot) local i = reachable(bag) and bags[bag][slot]; if i then return i.id end end

function GetContainerItemQuestInfo(bag, slot)
	local i = reachable(bag) and bags[bag][slot]
	if i then return items[i.id].quest and 1 or nil, nil, nil end
end
function GetItemCount(id)
	local n = 0
	for bag = 0, 4 do
		for slot = 1, bags[bag] and bags[bag].size or 0 do local i = bags[bag][slot]; if i and i.id == id then n = n + i.count end end
	end
	return n
end
function GetInventoryItemID(_, slot) return Sim.equipped[slot] end
-- Sim.sets: list of { name = name, items = { slot = id } }
function GetNumEquipmentSets() return #Sim.sets end
function GetEquipmentSetInfo(i) return Sim.sets[i] and Sim.sets[i].name end
function GetEquipmentSetItemIDs(name) for _, set in ipairs(Sim.sets) do if set.name == name then return set.items end end end
function PickupInventoryItem() end
-- Sim.actions: action slot -> item ID
function GetActionInfo(slot) if Sim.actions[slot] then return "item", Sim.actions[slot] end end
function UseAction() end

-- the client does not count what is picked up in the guild bank; GetCursorInfo does
function CursorHasItem() return cursor and cursor[1] <= GUILD and 1 or nil end
function GetCursorInfo()
	if cursor then local i = bags[cursor[1]][cursor[2]]; return "item", i.id, linkOf(i.id, i.extra) end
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
	if bags[bag][slot] and Sim.castOn(bags[bag][slot].id) then return end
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
-- The mouse over an item button; tooltipId: the item in the tooltip, if it is another one
local focus, shown
function Sim.hover(bag, slot, name, tooltipId)
	local parent = { GetID = function() return name and 0 or bag end }
	focus = bag and { GetID = function() return slot end, GetName = function() return name end, GetParent = function() return parent end }
	shown = tooltipId or bag and Sim.get(bag, slot)
end
WorldFrame.GetParent = function() end
function GetMouseFocus() return focus or WorldFrame end
GameTooltip = { Hide = function() end, Show = function() end, SetOwner = function() end, SetHyperlink = function() end,
	SetText = function(self, text) self.lines = { text } end, AddLine = function(self, text) table.insert(self.lines, text) end, IsShown = function() return shown and 1 or nil end, GetItem = function() if shown then return items[shown].name, linkOf(shown) end end }
function DeleteCursorItem()
	if cursor then local c = cursor; cursor = nil; send({ from = { c[1], c[2] } }) end
end
-- the vendor: dropping the cursor item on the window sells it
function PickupMerchantItem()
	if not cursor then return end
	local c = cursor
	if (items[bags[c[1]][c[2]].id].price or 0) == 0 then return ClearCursor() end
	cursor = nil; send({ from = { c[1], c[2] }, sell = true })
end
function GetNumBuybackItems() return #sold end
function GetBuybackItemLink(i) return sold[i] and linkOf(sold[i].id, sold[i].extra) end
function GetBuybackItemInfo(i)
	local s = sold[i]
	if s then return items[s.id].name, "", items[s.id].price * s.count, s.count, -1, 1 end
end
function BuybackItem(i)
	local s = sold[i]
	if not s then return end
	send({ answer = function()
		table.remove(sold, i)
		for slot = 1, bags[0].size do
			if not bags[0][slot] then bags[0][slot] = s; Sim.money = Sim.money - items[s.id].price * s.count; break end
		end
		Sim.fire("BAG_UPDATE", 0)
	end })
end

-- mail: the attachments leave the bags once the mail has been accepted
function ClickSendMailItemButton(i)
	if not cursor or attached[i] then return end
	local held = bags[cursor[1]][cursor[2]]
	if bindOf(held) == ITEM_SOULBOUND or items[held.id].conjured then return end -- stays on the cursor
	attached[i] = cursor; cursor = nil
	Sim.fire("MAIL_SEND_INFO_UPDATE")
end
function ClearSendMail()
	for _, a in pairs(attached) do bags[a[1]][a[2]].locked = nil end
	attached = {}
end
function GetSendMailMoney() return Sim.mailMoney end
function GetSendMailCOD() return 0 end
function GetMoney() return Sim.purse end
StaticPopupDialogs = {}
function StaticPopup_Show(which, text)
	if Sim.popup and Sim.popup.which == which then StaticPopupDialogs[which].OnCancel() end -- counts as an answer
	Sim.popup = { which = which, text = StaticPopupDialogs[which].text:format(text) }
end
function StaticPopup_Hide(which) if Sim.popup and Sim.popup.which == which then Sim.popup = nil end end
function Sim.answer(yes)
	local dialog = StaticPopupDialogs[assert(Sim.popup, "no popup").which]
	Sim.popup = nil
	if yes then dialog.OnAccept() elseif dialog.OnCancel then dialog.OnCancel() end
end
local function attachment(i) local a = attached[i]; return a and bags[a[1]][a[2]] end
function GetSendMailItemLink(i) local a = attachment(i); return a and linkOf(a.id, a.extra) end
function GetSendMailItem(i) local a = attachment(i); if a then return items[a.id].name, "", a.count, items[a.id].quality or 1 end end
function SendMail(to, subject)
	local fails = Sim.mailFails
	send({ answer = function()
		if fails then
			Sim.fire("MAIL_FAILED")
			local text = Sim.mailError or ERR_MAIL_TARGET_NOT_FOUND
			if Sim.failTimes then
				Sim.failTimes = Sim.failTimes - 1
				if Sim.failTimes == 0 then Sim.mailFails = nil end
			end
			return Sim.fire("UI_ERROR_MESSAGE", text)
		end
		local n = 0
		for _, a in pairs(attached) do bags[a[1]][a[2]] = nil; n = n + 1 end
		attached = {}
		table.insert(Sim.sentMail, { to = to, subject = subject, count = n })
		Sim.purse = Sim.purse - 30 * n
		Sim.fire("MAIL_SEND_SUCCESS"); Sim.fire("BAG_UPDATE", 0)
	end })
end

-- guild bank
-- tab: canDeposit, remaining (withdrawals today, -1 = no limit), hidden,
-- silent (the server does not answer queries). The contents of a tab are unknown
-- to the client until it has asked for them; until then it looks empty.
function Sim.setGuildTab(tab, def) Sim.guildTabs[tab] = def; bags[GUILD + tab] = { size = 98, family = 0 } end
function Sim.openGuildBank() Sim.guildOpen = true; Sim.fire("GUILDBANKFRAME_OPENED") end
function Sim.closeGuildBank() Sim.guildOpen = false; for _, t in ipairs(Sim.guildTabs) do t.loaded = nil end; Sim.fire("GUILDBANKFRAME_CLOSED") end
function GetNumGuildBankTabs() return #Sim.guildTabs end
function GetCurrentGuildBankTab() return Sim.guildTab end
function SetCurrentGuildBankTab(tab) Sim.guildTab = tab end
function QueryGuildBankTab(tab)
	Sim.guildQueries = Sim.guildQueries + 1
	local t = Sim.guildTabs[tab]
	if t.silent then return end
	local answer = { at = Sim.now + Sim.latency, answer = function() if Sim.guildOpen then t.loaded = true; Sim.fire("GUILDBANKBAGSLOTS_CHANGED") end end }
	local i = 1
	while queue[i] and queue[i].at <= answer.at do i = i + 1 end
	table.insert(queue, i, answer)
end
function GetGuildBankTabInfo(tab)
	local t = Sim.guildTabs[tab]
	if t then return "Tab", "", not t.hidden and 1 or nil, t.canDeposit and 1 or nil, t.remaining, t.remaining end
end
local function guildItem(tab, slot) return Sim.guildOpen and Sim.guildTabs[tab].loaded and bags[GUILD + tab][slot] end
function GetGuildBankItemLink(tab, slot) local i = guildItem(tab, slot); if i then return linkOf(i.id, i.extra) end end
function GetGuildBankItemInfo(tab, slot)
	local i = guildItem(tab, slot)
	if i then return "", i.count, i.locked and 1 or nil end
	return nil, 0, nil
end
local function drop(bag, slot)
	local i = bags[bag][slot]
	if i and i.locked then Sim.stats.busy = Sim.stats.busy + 1 return end
	if i then i.locked = true end
	local c = cursor; cursor = nil
	send({ from = { c[1], c[2] }, to = { bag, slot }, count = c[3] }); locks({ bag, slot })
end
function PickupGuildBankItem(tab, slot)
	if not Sim.guildOpen then return end
	if cursor then drop(GUILD + tab, slot) else pick(GUILD + tab, slot) end
end
function SplitGuildBankItem(tab, slot, count) if not cursor and Sim.guildOpen then pick(GUILD + tab, slot, count) end end

function Sim.openBank() Sim.bankOpen = true; Sim.fire("BANKFRAME_OPENED") end
function Sim.closeBank() Sim.bankOpen = false; Sim.fire("BANKFRAME_CLOSED") end
function Sim.openMail() Sim.fire("MAIL_SHOW") end
function Sim.closeMail() ClearSendMail(); Sim.fire("MAIL_CLOSED") end
function Sim.openMerchant() Sim.merchantOpen = true; Sim.fire("MERCHANT_SHOW") end
function Sim.closeMerchant() Sim.merchantOpen = false; Sim.fire("MERCHANT_CLOSED") end

-- professions: Sim.targeting can be the ID of a spell that waits for an item. Clicking one
-- casts it. Sim.recipes: index -> { spell = ID, reagents = { { item ID, count }, ... } }
local SPELLS = { [51005] = "Milling", [31252] = "Prospecting", [13262] = "Disenchant", [100] = "Bandage", [101] = "Enchant" }
local USES = { [51005] = 5, [31252] = 5, [13262] = 1 }
function GetSpellInfo(id) return SPELLS[id] end
function CastSpell() end
function UnitCastingInfo() return Sim.casting end -- the name of the spell, set by the test
function CastSpellByName(name) for id, spell in pairs(SPELLS) do if spell == name then Sim.targeting = id end end end
local function consume(id, n)
	for bag = 0, 4 do
		for slot = 1, bags[bag] and bags[bag].size or 0 do
			local i = bags[bag][slot]
			if i and i.id == id and n > 0 then
				local part = math.min(n, i.count)
				i.count, n = i.count - part, n - part
				if i.count == 0 then bags[bag][slot] = nil end
			end
		end
	end
	Sim.fire("BAG_UPDATE", 0)
end
local function castOn(id)
	local spell = Sim.targeting
	if type(spell) ~= "number" then return false end
	Sim.targeting = false
	if Sim.castFails then return true end
	send({ answer = function() Sim.fire("UNIT_SPELLCAST_SUCCEEDED", "player", SPELLS[spell], "", 1); if USES[spell] then consume(id, USES[spell]) end end })
	return true
end
Sim.castOn = castOn
function SpellTargetItem(item) castOn(idOf(item)) end
function UseItemByName(name) for id, d in pairs(items) do if d.name == name then castOn(id) end end end
function GetTradeSkillRecipeLink(index) return "|cffffd000|Henchant:" .. Sim.recipes[index].spell .. "|h[x]|h|r" end
function GetTradeSkillInfo() return "x" end
function GetTradeSkillNumReagents(index) return #Sim.recipes[index].reagents end
function GetTradeSkillReagentItemLink(index, i) return linkOf(Sim.recipes[index].reagents[i][1]) end
function GetTradeSkillReagentInfo(index, i) local r = Sim.recipes[index].reagents[i]; return "", "", r[2], GetItemCount(r[1]) end
function DoTradeSkill(index, times)
	for _ = 1, times or 1 do
		send({ answer = function()
			Sim.fire("UNIT_SPELLCAST_SUCCEEDED", "player", SPELLS[Sim.recipes[index].spell], "", 1)
			for _, r in ipairs(Sim.recipes[index].reagents) do consume(r[1], r[2]) end
		end })
	end
end

-- auction house: the item in the slot stays in the bags until the auction has been created
ERR_AUCTION_STARTED = "Auction created."
local offer
function Sim.openAuctions() Sim.fire("AUCTION_HOUSE_SHOW") end
function Sim.closeAuctions() offer = nil; Sim.fire("AUCTION_HOUSE_CLOSED") end
function ClickAuctionSellItemButton() offer = cursor and bags[cursor[1]][cursor[2]].id; ClearCursor(); Sim.fire("NEW_AUCTION_UPDATE") end
function GetAuctionSellItemInfo() if offer then return items[offer].name, "", 1, 1 end end
function StartAuction(_, _, _, size, stacks)
	local id = offer
	for _ = 1, stacks do
		send({ answer = function()
			if Sim.auctionFails then return Sim.fire("UI_ERROR_MESSAGE", "no") end
			offer = nil; consume(id, size); Sim.fire("NEW_AUCTION_UPDATE"); Sim.fire("CHAT_MSG_SYSTEM", ERR_AUCTION_STARTED)
		end })
	end
end

-- simplified: at a vendor it sells; moving to and from the bank is up to the test
function UseContainerItem(bag, slot)
	local i = reachable(bag) and bags[bag][slot]
	if i and castOn(i.id) then return end
	if not i or not Sim.merchantOpen or (items[i.id].price or 0) == 0 then return end
	if i.locked then Sim.stats.busy = Sim.stats.busy + 1 return end
	i.locked = true; send({ from = { bag, slot }, sell = true }); locks({ bag, slot })
end

return Sim
