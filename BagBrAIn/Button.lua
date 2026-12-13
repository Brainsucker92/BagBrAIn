-- A small button that sorts. Shift-drag moves it.
local _, ns = ...

local button = CreateFrame("Button", "BagBrAInButton", UIParent, "UIPanelButtonTemplate")
button:SetWidth(60)
button:SetHeight(22)
button:SetText("Sort")
button:SetMovable(true)
button:SetClampedToScreen(true)
button:RegisterForDrag("LeftButton")
button:SetScript("OnClick", function() ns.Sort.start() end)
button:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
button:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local point, _, relative, x, y = self:GetPoint()
	ns.db.button.position = { point, relative, x, y }
end)
button:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("BagBrAIn")
	GameTooltip:AddLine("Click: sort the bags, or the bank while it is open", 1, 1, 1)
	GameTooltip:AddLine("Shift-drag: move this button", 1, 1, 1)
	GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function update()
	if ns.db.button.hidden then button:Hide() else button:Show() end
end

ns.on("PLAYER_LOGIN", function()
	ns.db.button = ns.db.button or {}
	local point, relative, x, y = unpack(ns.db.button.position or { "BOTTOMRIGHT", "BOTTOMRIGHT", -120, 120 })
	button:ClearAllPoints()
	button:SetPoint(point, UIParent, relative, x, y)
	update()
end)

function ns.toggleButton()
	ns.db.button.hidden = not ns.db.button.hidden
	update()
end
