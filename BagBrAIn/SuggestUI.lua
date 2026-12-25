-- The tab "Suggestions": what Recommend.lua finds, line by line.
local _, ns = ...
local SuggestUI = {}
ns.SuggestUI = SuggestUI
local UI, Widgets, Request, Recommend = ns.UI, ns.Widgets, ns.Request, ns.Recommend
local say, WIDTH = UI.say, Widgets.WIDTH

local pane, guess -- the frame of the tab, and its checkbox
local rows = {}
local suggestions = {}

local function updateSuggestions()
	for i, row in ipairs(rows) do
		local s = suggestions[i]
		if s then
			row.link = s.link
			row.suggestion = s
			row.icon:SetTexture(GetItemIcon(s.id))
			row.text:SetText((s.rejection and "Rejected: " or "") .. s.line)
			Widgets.setShown(row.use, Request.kindFor(s.label) and not s.rejection)
			row.reject:SetText(s.rejection and "Undo" or "Reject")
			row:Show()
		else
			row:Hide()
		end
	end
end

-- The row stays where it is until the next check. If the others moved up, a double click
-- would reject the next one as well.
local function reject(s)
	if s.rejection then
		Recommend.unreject(s)
		say()
	else
		Recommend.reject(s)
		say("It will not be suggested again unless you do it by hand much more often.")
	end
	updateSuggestions()
end

local function rejectTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Reject")
	GameTooltip:AddLine("No longer suggest this for the item,", 1, 1, 1)
	GameTooltip:AddLine("unless you do it by hand much more often.", 1, 1, 1)
	GameTooltip:Show()
end

local function showList(found, summary)
	if #found > #rows then summary = ("Showing %d. "):format(#rows) .. summary end
	suggestions = found
	updateSuggestions()
	if pane:IsShown() then say(summary) end -- the status line belongs to all tabs
end

-- Looks at the bags, also if nothing has changed.
local function ask(how)
	say("Thinking...")
	how(guess:GetChecked() and true or false, showList)
end
function SuggestUI.check() ask(Recommend.start) end

local function build(parent)
	pane = parent
	Widgets.button(parent, "Check my bags", 120, 4, -4, function() SuggestUI.check() end)
	guess = Widgets.checkbox("Guess", parent, "also guess for new items (often wrong)", 140, -3)
	guess:SetScript("OnClick", function() SuggestUI.check() end)
	for i = 1, 12 do
		local row = Widgets.row(parent, i, -36)
		row.use = Widgets.button(row, "Use", 50, WIDTH - 180, 0, function()
			local s = row.suggestion
			ns.RuleUI.fill(Request.kindFor(s.label).what, s.id, s.link, s.to)
		end)
		row.reject = Widgets.button(row, "Reject", 62, WIDTH - 126, 0, function() reject(row.suggestion) end)
		row.reject:SetScript("OnEnter", rejectTooltip)
		row.reject:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:Hide()
		rows[i] = row
	end
end

UI.addTab({ name = "suggestions", title = "Suggestions", build = build,
	shown = function() ask(Recommend.get) end,
	-- While the tab is shown only the bags count. A rejected row stays, so that it can be undone.
	refresh = function() if Recommend.bagsChanged() then SuggestUI.check() end end,
})
