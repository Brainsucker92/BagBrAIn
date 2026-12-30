-- The window (/bb): its frame, the tabs and the line at the bottom. What the tabs do is in
-- their own files, this one knows none of them.
local addonName, ns = ...
local UI = {}
ns.UI = UI
local Widgets = ns.Widgets
local WIDTH = Widgets.WIDTH

local window, status
local tabs = {} -- in the order of the .toc
local current   -- the tab that is shown

-- Shows a text at the bottom, or clears it. All tabs share this line.
function UI.say(text) status:SetText(text or "") end

-- tab:
--   name, title
--   build    build(pane): fills its frame, once, when the window is first opened
--   shown    optional, called whenever the tab is opened
--   refresh  optional, called after that and then twice a second as long as it is shown
function UI.addTab(tab) table.insert(tabs, tab) end

function UI.refresh()
	if window and window:IsShown() and current.refresh then current.refresh() end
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

	Widgets.label(window, "BagBr|cff33ccffAI|rn", 20, -18, "GameFontNormalLarge")
	local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -6)

	local logo = window:CreateTexture(nil, "ARTWORK")
	logo:SetTexture("Interface\\AddOns\\" .. addonName .. "\\Logo")
	logo:SetWidth(52) -- ends above the tabs' own frames
	logo:SetHeight(52)
	logo:SetPoint("TOPRIGHT", window, "TOPRIGHT", -40, -15)

	local function pane()
		local p = CreateFrame("Frame", nil, window)
		p:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -72)
		p:SetWidth(WIDTH - 32)
		p:SetHeight(376)
		return p
	end
	window.tabs = {}
	for i, tab in ipairs(tabs) do
		tab.pane = pane()
		window.tabs[tab.name] = Widgets.button(window, tab.title, 100, 18 + (i - 1) * 102, -44, function() UI.show(tab.name) end)
	end
	status = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	status:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 20, 18)
	status:SetWidth(WIDTH - 40)
	status:SetJustifyH("LEFT")

	for _, tab in ipairs(tabs) do
		tab.pane:Hide()
		tab.build(tab.pane)
	end

	local since = 0
	window:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since >= 0.5 then since = 0; UI.refresh() end
	end)
end

-- Opens the window with this tab, without a name with the first one.
function UI.show(name)
	if not window then build() end
	name = name or tabs[1].name
	for _, tab in ipairs(tabs) do
		if tab.name == name then
			current = tab
			window.tabs[tab.name]:LockHighlight()
			tab.pane:Show()
		else
			window.tabs[tab.name]:UnlockHighlight()
			tab.pane:Hide()
		end
	end
	UI.say()
	window:Show()
	if current.shown then current.shown() end
	UI.refresh()
end

function UI.toggle()
	if window and window:IsShown() then window:Hide() else UI.show() end
end
