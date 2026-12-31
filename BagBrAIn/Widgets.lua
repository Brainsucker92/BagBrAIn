-- What the window and its tabs are built from.
local _, ns = ...
local Widgets = {}
ns.Widgets = Widgets

local ROW, WIDTH = 22, 560 -- the height of a line in a list, the width of the window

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
		found = ns.Recipients.offer(text)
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

local function checkbox(name, parent, text, x, y)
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

-- Shows the item of frame.link while the mouse is over the frame.
local function itemTooltip(frame)
	frame:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(self.link)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Explains a widget while the mouse is over it: what to enter and what it causes. text can be
-- a function that returns it, and each line of it is a paragraph. A menu passes the mouse
-- over its arrow on to these scripts by itself.
local function help(widget, title, text)
	widget:EnableMouse(true) -- a menu does not notice the mouse otherwise
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP") -- lists open below
		GameTooltip:SetText(title)
		for line in (type(text) == "function" and text() or text):gmatch("[^\n]+") do GameTooltip:AddLine(line, 1, 1, 1, 1) end
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Shows or hides a widget and its title.
local function setShown(widget, shown)
	for _, w in ipairs({ widget, widget.title }) do
		if shown then w:Show() else w:Hide() end
	end
end

-- A line of a list: an icon and a text, with the tooltip of row.link.
local function row(parent, i, y)
	local r = CreateFrame("Button", nil, parent)
	r:SetWidth(WIDTH - 60)
	r:SetHeight(ROW)
	r:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, y - (i - 1) * ROW)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetWidth(18)
	r.icon:SetHeight(18)
	r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
	r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	r.text:SetPoint("LEFT", r, "LEFT", 24, 0)
	r.text:SetWidth(WIDTH - 220)
	r.text:SetHeight(ROW)
	r.text:SetJustifyH("LEFT")
	itemTooltip(r)
	return r
end

Widgets.ROW, Widgets.WIDTH = ROW, WIDTH
Widgets.label, Widgets.button, Widgets.box, Widgets.checkbox, Widgets.dropdown = label, button, box, checkbox, dropdown
Widgets.row, Widgets.itemTooltip, Widgets.suggestAlts, Widgets.setShown, Widgets.help = row, itemTooltip, suggestAlts, setShown, help
