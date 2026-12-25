-- The tab "Rules": a form for new rules, and the list of all. New rules go through
-- Request.lua like those from commands, so both allow the same. The buttons in the list do
-- the same as the commands, but with the rule of their row instead of its number.
local _, ns = ...
local RuleUI = {}
ns.RuleUI = RuleUI
local UI, Widgets, Rules, Request = ns.UI, ns.Widgets, ns.Rules, ns.Request
local label, button, box, checkbox, dropdown, setShown = Widgets.label, Widgets.button, Widgets.box, Widgets.checkbox, Widgets.dropdown, Widgets.setShown
local say = UI.say

local NAME = "rules"
local ROWS, ROW, WIDTH = 10, Widgets.ROW, Widgets.WIDTH
local COLUMNS = 2 -- of the list of items

local ACTIONS = {} -- value and label for the menu
for _, kind in ipairs(Request.kinds) do table.insert(ACTIONS, { kind.what, kind.label }) end

local form
local fields = {}
local item          -- { id, link } in the form
local selected = "bank deposit"
local listArea, pickArea, pickButton -- below the form: the rules, or the items to choose from
local rows, picks = {}, {}

-- the form -------------------------------------------------------------------
local function showFields()
	local used = Request.kind(selected).fields
	for name, widget in pairs(fields) do setShown(widget, name == "account" or used[name]) end
end

local function setItem(id, link)
	item = id and { id = id, link = link }
	form.slot.link = link
	form.slot.icon:SetTexture(id and GetItemIcon(id) or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
	form.name:SetText(link or "Drag or choose an item")
end

-- the items to choose from ---------------------------------------------------
local SOURCES = { { "bags", "In my bags" }, { "bank", "In the bank" }, { "guild", "In the guild bank" } }

local updateRules
local function updatePicker()
	local place, find = pickArea.source.value, BagBrAInPickFind:GetText():lower()
	local found = {}
	for _, entry in ipairs(ns.Names.list(place)) do
		if find == "" or entry.name:lower():find(find, 1, true) then table.insert(found, entry) end
	end
	FauxScrollFrame_Update(BagBrAInPickScroll, math.ceil(#found / COLUMNS), ROWS, ROW)
	local offset = FauxScrollFrame_GetOffset(BagBrAInPickScroll) * COLUMNS
	for i, row in ipairs(picks) do
		local entry = found[i + offset]
		if entry then
			row.entry, row.link = entry, entry.link
			row.icon:SetTexture(GetItemIcon(entry.id))
			row.text:SetText(entry.link .. (entry.count and " x" .. entry.count or ""))
			row:Show()
		else
			row:Hide()
		end
	end
	if #found > 0 then pickArea.hint:SetText("")
	elseif find ~= "" then pickArea.hint:SetText("Nothing matches the search.")
	elseif place == "bags" then pickArea.hint:SetText("Your bags are empty.")
	else pickArea.hint:SetText("Nothing seen yet. Open " .. (place == "bank" and "the bank" or "each tab of the guild bank") .. " once.") end
end

local function scrollToTop(name)
	FauxScrollFrame_SetOffset(_G[name], 0)
	_G[name .. "ScrollBar"]:SetValue(0)
end

local function showPicker(shown)
	if shown then
		listArea:Hide()
		pickArea:Show()
		updatePicker()
	else
		pickArea:Hide()
		listArea:Show()
		updateRules()
	end
	pickButton:SetText(shown and "Show rules" or "Choose item")
end

local function setSource(place)
	pickArea.source.set(place)
	scrollToTop("BagBrAInPickScroll")
	if pickArea:IsShown() then updatePicker() end
end

-- Takes the item the player is holding and puts it back where it was.
local function receive()
	local kind, id, link = GetCursorInfo()
	if kind ~= "item" then return end
	ClearCursor()
	setItem(id, link)
	showPicker(false)
	say()
end

-- Also "at every visit" and "for all characters": they must be chosen anew, because they are
-- easy to overlook.
local function clear()
	for _, name in ipairs({ "amount", "keep", "tab" }) do fields[name]:SetText("") end
	fields.always:SetChecked(false)
	fields.account:SetChecked(false)
end

function RuleUI.add()
	local used = Request.kind(selected).fields
	local function text(name) return used[name] and fields[name]:GetText():match("^%s*(.-)%s*$") or nil end
	local saved, problem = Request.save({
		what = selected, id = item and item.id, to = text("to"),
		amount = tonumber(text("amount") or ""), keep = tonumber(text("keep") or ""), tab = tonumber(text("tab") or ""),
		always = used.always and fields.always:GetChecked() and true or false,
		account = fields.account:GetChecked() and true or false,
	})
	if not saved then return say(problem) end -- what was entered stays
	ns.Commands.report(saved)
	say("Rule saved.")
	setItem()
	clear()
	UI.refresh()
end

local function select_(value)
	if value ~= selected then setSource(Request.kind(value).from) end
	selected = value
	if form.menu.value ~= value then form.menu.set(value) end
	showFields()
	say()
end
RuleUI.select = select_

-- Opens the tab with the form filled in, without what was in it before. Only the player
-- adds the rule.
function RuleUI.fill(what, id, link, to)
	UI.show(NAME)
	showPicker(false)
	setItem(id, link)
	select_(what)
	clear()
	fields.to:SetText(to or "")
	say("Check the rule and press Add rule.")
end

local function buildForm(parent)
	form = parent
	local slot = CreateFrame("Button", "BagBrAInSlot", parent)
	slot:SetWidth(36)
	slot:SetHeight(36)
	slot:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -4)
	slot.icon = slot:CreateTexture(nil, "ARTWORK")
	slot.icon:SetAllPoints(slot)
	Widgets.itemTooltip(slot)
	slot:SetScript("OnReceiveDrag", receive)
	slot:SetScript("OnClick", function()
		if CursorHasItem() or GetCursorInfo() == "item" then receive()
		elseif item then setItem()
		else showPicker(true) end
	end)
	parent.slot = slot
	parent.name = label(parent, "", 48, -16, "GameFontHighlight")

	parent.menu = dropdown("BagBrAInAction", parent, "", 150, 0, -46, function() return ACTIONS end, selected, select_)

	fields.amount = box("Amount", parent, "Number", 50, 200, -50, true)
	fields.keep = box("Keep", parent, "Keep", 50, 266, -50, true)
	fields.tab = box("Tab", parent, "Tab", 30, 332, -50, true)
	fields.to = box("To", parent, "Recipient", 140, 378, -50)
	Widgets.suggestAlts(fields.to)
	fields.always = checkbox("Always", parent, "at every visit", 4, -78)
	fields.account = checkbox("Account", parent, "for all characters", 130, -78)
	button(parent, "Add rule", 90, 434, -80, function() RuleUI.add() end)
	pickButton = button(parent, "Choose item", 100, 424, -10, function() showPicker(not pickArea:IsShown()) end)
end

-- the list of rules ----------------------------------------------------------
local shown = {} -- { entry, text } that pass the search, in order

local function itemOf(rule)
	for _, condition in ipairs(rule.conditions) do if condition[1] == "item" then return condition[3] end end
end

local function collect()
	local find = BagBrAInFind:GetText():lower()
	wipe(shown)
	for number, entry in ipairs(Rules.all()) do
		local text = Rules.text(entry.rule) .. (entry.account and " (account)" or "")
		if find == "" or text:lower():find(find, 1, true) then
			table.insert(shown, { entry = entry, text = number .. ". " .. text })
		end
	end
end

function updateRules()
	collect()
	FauxScrollFrame_Update(BagBrAInScroll, #shown, ROWS, ROW)
	local offset = FauxScrollFrame_GetOffset(BagBrAInScroll)
	for i, row in ipairs(rows) do
		local found = shown[i + offset]
		if found then
			local id = itemOf(found.entry.rule)
			row.rule = found.entry.rule
			row.account = found.entry.account
			row.scope:SetText(row.account and "all" or "me")
			row.link = id and (select(2, GetItemInfo(id)) or ns.Names.link(id))
			row.icon:SetTexture(id and GetItemIcon(id) or nil)
			row.text:SetText(found.text)
			row:Show()
		else
			row:Hide()
		end
	end
end

-- What the rule matches right now.
local function ruleTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	local number = Rules.number(self.rule)
	GameTooltip:SetText(number and "Rule " .. number or "This rule is not there any more")
	local found = Rules.preview()[self.rule]
	if number and not found then GameTooltip:AddLine("Matches nothing in your bags", 1, 1, 1) end
	for i, match in ipairs(found or {}) do
		if i > 15 then GameTooltip:AddLine(("and %d more"):format(#found - 15), 1, 1, 1) break end
		GameTooltip:AddLine(match.info.link .. " x" .. match.count .. (match.protected and " - protected: " .. match.protected or ""), 1, 1, 1)
	end
	GameTooltip:Show()
end

local function buildPicker(parent)
	local source = dropdown("BagBrAInSource", parent, "", 130, 200, -120, function() return SOURCES end, "bags", setSource)
	parent.source = source
	local find = box("PickFind", parent, "Search", 180, 10, -124)
	find:SetScript("OnTextChanged", function()
		scrollToTop("BagBrAInPickScroll")
		updatePicker()
	end)
	parent.hint = label(parent, "", 8, -156)
	local scroll = CreateFrame("ScrollFrame", "BagBrAInPickScroll", parent, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -148)
	scroll:SetWidth(WIDTH - 60)
	scroll:SetHeight(ROWS * ROW)
	scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW, updatePicker)
	end)
	local width = (WIDTH - 60) / COLUMNS
	for i = 1, ROWS * COLUMNS do
		local row = Widgets.row(parent, math.ceil(i / COLUMNS), -148)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", parent, "TOPLEFT", 4 + (i - 1) % COLUMNS * width, -148 - (math.ceil(i / COLUMNS) - 1) * ROW)
		row:SetWidth(width - 4)
		row.text:SetWidth(width - 32)
		row:SetScript("OnClick", function(self)
			setItem(self.entry.id, self.entry.link)
			say()
			showPicker(false)
		end)
		row:Hide()
		picks[i] = row
	end
end

local function buildList(parent)
	local find = box("Find", parent, "Search", 180, 10, -124)
	find:SetScript("OnTextChanged", function()
		FauxScrollFrame_SetOffset(BagBrAInScroll, 0)
		BagBrAInScrollScrollBar:SetValue(0)
		updateRules()
	end)
	local scroll = CreateFrame("ScrollFrame", "BagBrAInScroll", parent, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -148)
	scroll:SetWidth(WIDTH - 60)
	scroll:SetHeight(ROWS * ROW)
	scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW, updateRules)
	end)
	for i = 1, ROWS do
		local row = Widgets.row(parent, i, -148)
		row:SetScript("OnEnter", ruleTooltip)
		row.scope = button(row, "", 36, WIDTH - 178, 0, function()
			ns.Commands.transfer(row.rule, not row.account)
			UI.refresh()
		end)
		row.scope:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(row.account and "For all characters" or "For this character")
			GameTooltip:AddLine("Click to change", 1, 1, 1)
			GameTooltip:Show()
		end)
		row.scope:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.up = button(row, "^", 22, WIDTH - 140, 0, function() ns.Commands.shift(row.rule, -1) UI.refresh() end)
		row.down = button(row, "v", 22, WIDTH - 118, 0, function() ns.Commands.shift(row.rule, 1) UI.refresh() end)
		row.remove = button(row, "X", 22, WIDTH - 90, 0, function() ns.Commands.remove(row.rule) UI.refresh() end)
		rows[i] = row
	end
end

UI.addTab({ name = NAME, title = "Rules",
	build = function(pane)
		local function area()
			local frame = CreateFrame("Frame", nil, pane)
			frame:SetAllPoints(pane)
			return frame
		end
		listArea, pickArea = area(), area()
		pickArea:Hide()
		buildForm(pane)
		buildList(listArea)
		buildPicker(pickArea)
		setItem()
		showFields()
	end,
	-- Rules also change by commands and when a one-time rule has been carried out.
	refresh = function() if pickArea:IsShown() then updatePicker() else updateRules() end end,
})
