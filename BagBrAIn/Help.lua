-- The tooltips of the fields that both tabs for rules have. They depend on the chosen action:
-- what a number means is different for each. The other tooltips are where their widget is made.
local _, ns = ...
local Help = {}
ns.Help = Help
local help = ns.Widgets.help

-- By the names in Actions.lua. does: what happens. number: what to enter as the number, and
-- what if it is empty.
local ACTIONS = {
	never = { does = "The item stays where it is. No other rule after this one moves, sells or mails it." },
	keep = { does = "The item stays in your bags. No later rule takes it out." },
	stock = { does = "Your bags always have the same number of the item. At the bank, what is missing is taken out and what is more is put in.",
		number = "How many you always want to carry. Needed." },
	reserve = { does = "The bank always has the same number of the item. At the bank, what is missing is put in from your bags and what is more is taken out.",
		number = "How many should always be in the bank. Needed." },
	bank = { does = "At the bank, the item is taken from your bags and put in.",
		number = "Put in exactly this many, one time. Empty: all of them, or all but the number in \"Keep\"." },
	take = { does = "At the bank, the item is taken out and put into your bags.",
		number = "Take out this many. With \"at every visit\": always carry this many, and what is more goes back into the bank. Empty: one, if the item does not stack; otherwise a number is needed." },
	guild = { does = "At the guild bank, the item is taken from your bags and put in. Bound items stay.",
		number = "Put in exactly this many, one time. Empty: all of them, or all but the number in \"Keep\"." },
	fetch = { does = "At the guild bank, the item is taken out and put into your bags. This counts against your daily limit.",
		number = "Take out this many. With \"at every visit\": always carry this many, only what is missing is taken out. Empty: one, if the item does not stack; otherwise a number is needed." },
	sell = { does = "At the next vendor, the item is sold. Items without a price stay.",
		number = "Sell exactly this many, one time. Empty: all of them, or all but the number in \"Keep\"." },
	mail = { does = "At the mailbox, the item is sent to the recipient. You are asked before anything is sent. Bound items stay.",
		number = "Send exactly this many, one time. Empty: all of them, or all but the number in \"Keep\"." },
}
Help.ACTIONS = ACTIONS

-- In a rule for a group fetch is always for every visit.
local GROUP_FETCH = "How many you always want to carry. Only what is missing is taken out. Needed."

-- widgets: menu, amount, keep, tab, to, account. action() returns the name of the chosen one.
-- group: whether the rule is for a group of items
function Help.rule(widgets, action, group)
	local each = group and "\nIt counts for each kind of item by itself." or ""
	help(widgets.menu, "Action", function()
		return "What should happen with the item" .. (group and "s that match" or "") .. ". Now chosen:\n" .. ACTIONS[action()].does
	end)
	help(widgets.amount, "Number", function()
		return (group and action() == "fetch" and GROUP_FETCH or ACTIONS[action()].number or "") .. each
	end)
	help(widgets.keep, "Keep", "How many stay in your bags. Everything above this number is moved. Empty: nothing is kept back."
		.. (group and "" or "\nCannot be used together with \"Number\".") .. each)
	help(widgets.tab, "Tab", function()
		return "The number of the guild bank tab, counted from the top.\n" .. (action() == "fetch" and "Empty: all tabs you can see are searched."
			or group and "Empty: the first tab." or "Empty: the tab that is open now, otherwise the first.")
	end)
	help(widgets.to, "Recipient", "The name of the character who gets the mail. For your own characters the beginning is enough, the Tab key completes it.\nMail that has been sent cannot be recalled, so check the name.")
	help(widgets.account, "For all characters", "Ticked: the rule applies to all your characters.\nNot ticked: only to the one you are playing. Rules of a character go before those for all.")
end
