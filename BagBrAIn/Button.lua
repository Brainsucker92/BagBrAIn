-- The button at the minimap: left click opens the window, right click sorts,
-- with Shift it only merges stacks.
-- It can be dragged around the edge of the minimap.
local addonName, ns = ...

local RADIUS = 80 -- from the middle of the minimap
local START = 200 -- degrees, counterclockwise from the right: lower left

local button = CreateFrame("Button", "BagBrAInButton", Minimap)
ns.Button = button
button:SetWidth(31)
button:SetHeight(31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForDrag("LeftButton")
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local icon = button:CreateTexture(nil, "BACKGROUND")
icon:SetTexture("Interface\\AddOns\\" .. addonName .. "\\Icon") -- Icon.tga, made from docs/logo.png
icon:SetWidth(20)
icon:SetHeight(20)
icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -6)
local border = button:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetWidth(53)
border:SetHeight(53)
border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

local function place()
	local angle = math.rad(ns.db.button.angle or START)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", RADIUS * math.cos(angle), RADIUS * math.sin(angle))
end

-- Moves the button to the side of the minimap where the mouse is.
local function follow()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local middleX, middleY = Minimap:GetCenter()
	ns.db.button.angle = math.deg(math.atan2(y / scale - middleY, x / scale - middleX))
	place()
end

button:SetScript("OnClick", function(_, mouse)
	if mouse == "RightButton" then ns.Sort.start(IsShiftKeyDown() and true or nil) else ns.UI.toggle() end
end)
button:SetScript("OnDragStart", function(self)
	GameTooltip:Hide()
	self:SetScript("OnUpdate", follow)
end)
button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
button:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("BagBrAIn")
	GameTooltip:AddLine("Click: open the window", 1, 1, 1)
	GameTooltip:AddLine("Right-click: sort the bags, or the open bank or guild bank tab", 1, 1, 1)
	GameTooltip:AddLine("Shift-right-click: only merge the stacks there", 1, 1, 1)
	GameTooltip:AddLine("Drag: move this button", 1, 1, 1)
	GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function update()
	if ns.db.button.hidden then button:Hide() else button:Show() end
end

ns.on("PLAYER_LOGIN", function()
	ns.db.button = ns.db.button or {}
	ns.db.button.position = nil -- of the former button on the screen
	place()
	update()
end)

function ns.toggleButton()
	ns.db.button.hidden = not ns.db.button.hidden
	update()
end
