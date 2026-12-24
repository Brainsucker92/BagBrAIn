-- The window (/bb): the rules, a form for new ones and the recommendations. It does
-- everything through the same commands as typed ones, so both behave alike.
local _, ns = ...
local UI = {}
ns.UI = UI
local Rules = ns.Rules

local ROWS, ROW, WIDTH = 10, 22, 560
local COLUMNS = 2 -- of the list of items

local function command(...) SlashCmdList.BAGBRAIN(table.concat({ ... }, " ")) end

-- value, label, the command, the fields it uses and the one it needs
local ACTIONS = {
	{ "deposit", "Put into the bank", "bank deposit", amount = true, keep = true, always = true },
	{ "withdraw", "Take out of the bank", "bank withdraw", amount = true, always = true },
	{ "stock", "Stock in bags", "bank stock", amount = true, needs = "amount" },
	{ "reserve", "Reserve in bank", "bank reserve", amount = true, needs = "amount" },
	{ "gdeposit", "Put into guild bank", "guild deposit", amount = true, keep = true, tab = true, always = true },
	{ "gwithdraw", "Take from guild bank", "guild withdraw", amount = true, tab = true, always = true },
	{ "sell", "Sell to vendor", "vendor sell", amount = true, keep = true, always = true },
	{ "mail", "Mail to", "mail", amount = true, keep = true, always = true, to = true, needs = "to" },
	{ "never", "Never touch" }, -- a rule added with "rule add", not a command of its own
}
local function actionOf(value)
	for _, action in ipairs(ACTIONS) do if action[1] == value then return action end end
end

local window, form, status, suggestPane
local panes, tabs = {}, {} -- name -> frame; name, title and build function of each tab
local rows, suggestRows, fields = {}, {}, {}
local item          -- { id, link } in the form
local selected = "deposit"
local suggestions = {}
local listArea, pickArea, pickButton -- below the form: the rules, or the items to choose from
local picks = {}

local function say(text) status:SetText(text or "") end
UI.say = say

-- widgets --------------------------------------------------------------------
local function label(parent, text, x, y, template)
	local s = parent:CreateFontString(nil, "ARTWORK", template or "GameFontNormalSmall")
	s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	s:SetText(text)
	return s
end

local function button(parent, text, width, x, y, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetWidth(width)
	b:SetHeight(22)
	b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function box(name, parent, title, width, x, y, numeric)
	local e = CreateFrame("EditBox", "BagBrAIn" .. name, parent, "InputBoxTemplate")
	e:SetWidth(width)
	e:SetHeight(20)
	e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	e:SetAutoFocus(false)
	if numeric then e:SetNumeric(true) end
	e.title = label(parent, title, x - 4, y + 12)
	return e
end

-- Below the box your other characters are offered, narrowed down by what is typed.
-- Tab takes the first one. Call this after the scripts of the box have been set.
local function suggestAlts(edit)
	local list = CreateFrame("Frame", edit:GetName() .. "Alts", edit)
	list:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -8, 0)
	list:SetWidth(150)
	list:SetFrameStrata("TOOLTIP")
	list:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	list:SetBackdropColor(0, 0, 0, 1)
	list:EnableMouse(true)
	list:Hide()
	list.rows = {}
	local found = {}

	local function take(name)
		edit:SetText(name)
		list:Hide()
		edit:ClearFocus()
	end
	local function row(i)
		local b = CreateFrame("Button", nil, list)
		b:SetWidth(138)
		b:SetHeight(16)
		b:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -6 - (i - 1) * 16)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
		b:SetScript("OnClick", function() take(b.name) end)
		list.rows[i] = b
		return b
	end
	local function update()
		local text = edit:GetText()
		found = ns.Names.matching(text)
		if #found == 1 and found[1] == text then found = {} end -- already complete
		for i, name in ipairs(found) do
			local b = list.rows[i] or row(i)
			b.name = name
			b.text:SetText(name)
			b:Show()
		end
		for i = #found + 1, #list.rows do list.rows[i]:Hide() end
		list:SetHeight(#found * 16 + 12)
		if #found > 0 then list:Show() else list:Hide() end
	end
	local focused
	edit:HookScript("OnEditFocusGained", function() focused = true; update() end)
	edit:HookScript("OnTextChanged", function() if focused then update() end end)
	edit:HookScript("OnEditFocusLost", function() focused = false; list:Hide() end)
	edit:HookScript("OnHide", function() list:Hide() end)
	edit:SetScript("OnTabPressed", function() if list:IsShown() and found[1] then take(found[1]) end end)
	edit:SetScript("OnEnterPressed", function() edit:ClearFocus() end)
end

local function check(name, parent, text, x, y)
	local c = CreateFrame("CheckButton", "BagBrAIn" .. name, parent, "UICheckButtonTemplate")
	c:SetWidth(24)
	c:SetHeight(24)
	c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	c.title = label(parent, text, x + 24, y - 7)
	return c
end

-- options() returns a list of { value, label }. The chosen value is menu.value.
local function dropdown(name, parent, title, width, x, y, options, value, onSelect)
	local menu = CreateFrame("Frame", name, parent, "UIDropDownMenuTemplate")
	menu:SetPoint("TOPLEFT", parent, "TOPLEFT", x - 12, y)
	if title ~= "" then label(parent, title, x + 8, y + 12) end
	UIDropDownMenu_SetWidth(menu, width)
	function menu.set(new)
		menu.value = new
		for _, option in ipairs(options()) do
			if option[1] == new then UIDropDownMenu_SetText(menu, option[2]) end
		end
	end
	UIDropDownMenu_Initialize(menu, function()
		for _, option in ipairs(options()) do
			local info = UIDropDownMenu_CreateInfo()
			info.text = option[2]
			info.checked = option[1] == menu.value
			info.func = function()
				menu.set(option[1])
				onSelect(option[1])
			end
			UIDropDownMenu_AddButton(info)
		end
	end)
	menu.set(value)
	return menu
end

local function itemTooltip(frame)
	frame:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(self.link)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- the form -------------------------------------------------------------------
local function setShown(widget, shown)
	for _, w in ipairs({ widget, widget.title }) do
		if shown then w:Show() else w:Hide() end
	end
end

local function showFields()
	local action = actionOf(selected)
	for name, widget in pairs(fields) do setShown(widget, name == "account" or action[name]) end
end

local function setItem(id, link)
	item = id and { id = id, link = link }
	form.slot.link = link
	form.slot.icon:SetTexture(id and GetItemIcon(id) or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
	form.name:SetText(link or "Drag or choose an item")
end

-- the items to choose from ---------------------------------------------------
local SOURCES = { { "bags", "In my bags" }, { "bank", "In the bank" }, { "guild", "In the guild bank" } }
local SOURCE_OF = { withdraw = "bank", gwithdraw = "guild" } -- action -> where its items are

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
		UI.refresh()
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

-- Adds a rule with "rule add". A "never" rule only helps before all others that match,
-- so it is moved to the front of its group.
function UI.addRule(words, account, first)
	command("rule add", account and "account" or "", words)
	if first then
		local own, all = #ns.char.rules, #Rules.all()
		if account and all > own + 1 then command("rule move", all, own + 1)
		elseif not account and own > 1 then command("rule move", own, 1) end
	end
end

function UI.add()
	local action = actionOf(selected)
	if not item then return say("Drag an item onto the slot or choose one first.") end
	local function value(name) return action[name] and fields[name]:GetText():match("^%s*(.-)%s*$") or "" end
	local amount, keep, tab, to = value("amount"), value("keep"), value("tab"), value("to")
	if action.needs == "amount" and amount == "" then return say("Enter the number.") end
	if action.needs == "to" and (to == "" or to:find("[%s%d|=<>~]")) then return say("Enter the name of the recipient.") end
	if amount ~= "" and keep ~= "" then return say("Fill in either the number or the number to keep.") end
	local always = action.always and fields.always:GetChecked()
	if amount ~= "" and always and (selected == "deposit" or selected == "gdeposit" or selected == "sell" or selected == "mail") then
		return say("A number is for one time only. Use 'keep' together with 'always'.")
	end
	if selected == "withdraw" or selected == "gwithdraw" then
		if amount == "" and ns.Names.stack(item.id) ~= 1 then return say("Enter the number.") end
	end
	if selected == "never" then
		UI.addRule("never item=" .. item.link, fields.account:GetChecked(), true)
		say("Rule saved.")
		setItem()
		fields.account:SetChecked(false)
		return UI.refresh()
	end
	local words = { action[3] }
	if to ~= "" then table.insert(words, to) end
	table.insert(words, item.link)
	if amount ~= "" then table.insert(words, amount) end
	if keep ~= "" then table.insert(words, "keep " .. keep) end
	if tab ~= "" then table.insert(words, "tab " .. tab) end
	if always then table.insert(words, "always") end
	if fields.account:GetChecked() then table.insert(words, "account") end
	command(unpack(words))
	say("Rule saved.")
	setItem()
	for _, name in ipairs({ "amount", "keep", "tab" }) do fields[name]:SetText("") end
	fields.always:SetChecked(false) -- must be chosen anew, "at every visit" is easy to overlook
	fields.account:SetChecked(false)
	UI.refresh()
end

local function select_(value)
	if value ~= selected then setSource(SOURCE_OF[value] or "bags") end
	selected = value
	if form.menu.value ~= value then form.menu.set(value) end
	showFields()
	say()
end
UI.select = select_

local function buildForm(parent)
	form = parent
	local slot = CreateFrame("Button", "BagBrAInSlot", parent)
	slot:SetWidth(36)
	slot:SetHeight(36)
	slot:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -4)
	slot.icon = slot:CreateTexture(nil, "ARTWORK")
	slot.icon:SetAllPoints(slot)
	itemTooltip(slot)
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
	suggestAlts(fields.to)
	fields.always = check("Always", parent, "at every visit", 4, -78)
	fields.account = check("Account", parent, "for all characters", 130, -78)
	button(parent, "Add rule", 90, 434, -80, function() UI.add() end)
	pickButton = button(parent, "Choose item", 100, 424, -10, function() showPicker(not pickArea:IsShown()) end)
end


-- the list of rules ----------------------------------------------------------
local shown = {} -- { number, entry } that pass the search, in order

local function itemOf(rule)
	for _, condition in ipairs(rule.conditions) do if condition[1] == "item" then return condition[3] end end
end

local function collect()
	local find = BagBrAInFind:GetText():lower()
	wipe(shown)
	for number, entry in ipairs(Rules.all()) do
		local text = Rules.text(entry.rule) .. (entry.list == ns.db.rules and " (account)" or "")
		if find == "" or text:lower():find(find, 1, true) then
			table.insert(shown, { number = number, entry = entry, text = number .. ". " .. text })
		end
	end
end

local function updateRules()
	collect()
	FauxScrollFrame_Update(BagBrAInScroll, #shown, ROWS, ROW)
	local offset = FauxScrollFrame_GetOffset(BagBrAInScroll)
	for i, row in ipairs(rows) do
		local found = shown[i + offset]
		if found then
			local id = itemOf(found.entry.rule)
			row.number = found.number
			row.account = found.entry.list == ns.db.rules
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

local function buildRow(parent, i, y)
	local row = CreateFrame("Button", nil, parent)
	row:SetWidth(WIDTH - 60)
	row:SetHeight(ROW)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, y - (i - 1) * ROW)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetWidth(18)
	row.icon:SetHeight(18)
	row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.text:SetPoint("LEFT", row, "LEFT", 24, 0)
	row.text:SetWidth(WIDTH - 220)
	row.text:SetHeight(ROW)
	row.text:SetJustifyH("LEFT")
	itemTooltip(row)
	return row
end

-- What the rule matches right now.
local function ruleTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Rule " .. self.number)
	local found = Rules.preview()[self.number]
	if not found then GameTooltip:AddLine("Matches nothing in your bags", 1, 1, 1) end
	for i, match in ipairs(found or {}) do
		if i > 15 then GameTooltip:AddLine(("and %d more"):format(#found - 15), 1, 1, 1) break end
		GameTooltip:AddLine(match.info.link .. " x" .. match.count .. (match.protected and " - protected" or ""), 1, 1, 1)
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
		local row = buildRow(parent, math.ceil(i / COLUMNS), -148)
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
		local row = buildRow(parent, i, -148)
		row:SetScript("OnEnter", ruleTooltip)
		row.scope = button(row, "", 36, WIDTH - 178, 0, function()
			command(row.account and "rule character" or "rule account", row.number)
			UI.refresh()
		end)
		row.scope:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(row.account and "For all characters" or "For this character")
			GameTooltip:AddLine("Click to change", 1, 1, 1)
			GameTooltip:Show()
		end)
		row.scope:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.up = button(row, "^", 22, WIDTH - 140, 0, function() command("rule move", row.number, row.number - 1) UI.refresh() end)
		row.down = button(row, "v", 22, WIDTH - 118, 0, function() command("rule move", row.number, row.number + 1) UI.refresh() end)
		row.remove = button(row, "X", 22, WIDTH - 90, 0, function() command("rule remove", row.number) UI.refresh() end)
		rows[i] = row
	end
end

-- recommendations ------------------------------------------------------------
local ACTION_FOR = { bank = "deposit", sell = "sell", mail = "mail" }

local function updateSuggestions()
	for i, row in ipairs(suggestRows) do
		local s = suggestions[i]
		if s then
			row.link = s.link
			row.suggestion = s
			row.icon:SetTexture(GetItemIcon(s.id))
			row.text:SetText(s.line)
			if ACTION_FOR[s.label] then row.use:Show() else row.use:Hide() end
			row:Show()
		else
			row:Hide()
		end
	end
end

-- Only fills in the form; the player decides.
local function use(s)
	UI.show("rules")
	showPicker(false)
	setItem(s.id, s.link)
	select_(ACTION_FOR[s.label])
	fields.to:SetText(s.to or "")
	say("Check the rule and press Add rule.")
end

function UI.check()
	say("Thinking...")
	ns.Recommend.start(suggestPane.guess:GetChecked() and true or false, function(found)
		suggestions = found
		if #found == 0 then say("No recommendations for what is in your bags.")
		elseif #found > #suggestRows then say(("Showing %d of %d."):format(#suggestRows, #found))
		else say() end
		updateSuggestions()
	end)
end

local function buildSuggestions(parent)
	suggestPane = parent
	button(parent, "Check my bags", 120, 4, -4, function() UI.check() end)
	parent.guess = check("Guess", parent, "also guess for new items (often wrong)", 140, -3)
	for i = 1, 12 do
		local row = buildRow(parent, i, -36)
		row.use = button(row, "Use", 50, WIDTH - 118, 0, function() use(row.suggestion) end)
		row:Hide()
		suggestRows[i] = row
	end
end

UI.suggestAlts = suggestAlts
UI.label, UI.button, UI.box, UI.checkbox, UI.dropdown, UI.row, UI.setShown = label, button, box, check, dropdown, buildRow, setShown

-- the window -----------------------------------------------------------------
-- build(pane) is called once, when the window is first opened.
function UI.addTab(name, title, build)
	table.insert(tabs, { name, title, build })
end
UI.addTab("rules", "Rules", function(pane)
	local function area()
		local frame = CreateFrame("Frame", nil, pane)
		frame:SetAllPoints(pane)
		return frame
	end
	listArea, pickArea = area(), area()
	wipe(picks)
	pickArea:Hide()
	buildForm(pane)
	buildList(listArea)
	buildPicker(pickArea)
end)
UI.buildSuggestions = buildSuggestions

function UI.refresh()
	if not (window and window:IsShown() and panes.rules:IsShown()) then return end
	if pickArea:IsShown() then updatePicker() else updateRules() end
end

local function build()
	window = CreateFrame("Frame", "BagBrAInWindow", UIParent)
	window:SetWidth(WIDTH)
	window:SetHeight(520)
	local point, relative, x, y = unpack(ns.db.window or { "CENTER", "CENTER", 0, 0 })
	window:SetPoint(point, UIParent, relative, x, y)
	window:SetFrameStrata("HIGH")
	window:SetToplevel(true)
	window:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 } })
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relative, x, y = self:GetPoint()
		ns.db.window = { point, relative, x, y }
	end)
	table.insert(UISpecialFrames, "BagBrAInWindow") -- Escape closes it
	window:Hide()

	label(window, "BagBr|cff33ccffAI|rn", 20, -18, "GameFontNormalLarge")
	local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -6)

	local function pane()
		local p = CreateFrame("Frame", nil, window)
		p:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -72)
		p:SetWidth(WIDTH - 32)
		p:SetHeight(376)
		return p
	end
	window.tabs = {}
	for i, tab in ipairs(tabs) do
		panes[tab[1]] = pane()
		window.tabs[tab[1]] = button(window, tab[2], 100, 18 + (i - 1) * 102, -44, function() UI.show(tab[1]) end)
	end
	status = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	status:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 20, 18)

	for _, tab in ipairs(tabs) do
		panes[tab[1]]:Hide() -- so that showing it later counts as being shown
		tab[3](panes[tab[1]])
	end
	setItem()
	showFields()

	-- Rules also change by commands and when a one-time rule has been carried out.
	local since = 0
	window:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since >= 0.5 then since = 0; UI.refresh() end
	end)
end

function UI.show(tab)
	if not window then build() end
	tab = tab or "rules"
	for name, b in pairs(window.tabs) do
		if name == tab then b:LockHighlight() else b:UnlockHighlight() end
	end
	for name, pane in pairs(panes) do if name == tab then pane:Show() else pane:Hide() end end
	say()
	window:Show()
	UI.refresh()
end

function UI.toggle()
	if window and window:IsShown() then window:Hide() else UI.show() end
end
