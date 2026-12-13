-- When a mailbox is opened: prepares the mails the rules ask for and sends them
-- after the player has agreed once. Sent mail cannot be recalled.
local _, ns = ...
local Mail = {}
ns.Mail = Mail
local Items, Visit = ns.Items, ns.Visit

local POSTAGE = 30 -- copper for each attachment
local PAUSE = 0.3  -- between attaching and sending, and between two mails
local TIMEOUT = 10
local POPUP = "BAGBRAIN_MAIL"

local prepared -- mails waiting for the player's answer: list of { to, stacks }
local sending  -- { mails, state = "attach", "attached" or "sent", at = time }

function Mail.busy() return sending ~= nil end

local function stop(reason)
	local state = sending.state
	sending = nil
	if state == "attached" then ClearSendMail() end -- only our own attachments
	if reason then ns.print("Mail stopped: %s", reason) end
	Visit.settle("mail")
end

-- Something the player is just writing must not be sent along.
local function ownMail()
	for i = 1, ATTACHMENTS_MAX_SEND do if GetSendMailItemLink(i) then return true end end
	return GetSendMailMoney() > 0 or GetSendMailCOD() > 0
end

local function plan()
	local mails, current, me = {}, {}, UnitName("player"):lower()
	for _, stack in ipairs(Visit.stacks(function(rule) return rule.action == "mail" and rule.to:lower() ~= me end, true)) do
		local to = stack.rule.to
		local mail = current[to:lower()]
		if not mail or #mail.stacks == ATTACHMENTS_MAX_SEND then
			mail = { to = to, stacks = {} }
			current[to:lower()] = mail
			table.insert(mails, mail)
		end
		table.insert(mail.stacks, stack)
	end
	return mails
end

local function propose()
	local mails = plan()
	if #mails == 0 then return end
	if ownMail() then return ns.print("There are items to mail. Finish your own mail first, then open the mailbox again.") end
	local lines, attachments = {}, 0
	for _, mail in ipairs(mails) do
		attachments = attachments + #mail.stacks
		table.insert(lines, ("%s: %d"):format(mail.to, #mail.stacks))
		for _, stack in ipairs(mail.stacks) do ns.print("For %s: %s x%d", mail.to, stack.info.link, stack.n) end
	end
	local postage = attachments * POSTAGE
	if GetMoney() < postage then return ns.print("Nothing mailed: the postage is %s.", GetCoinTextureString(postage)) end
	StaticPopup_Hide(POPUP) -- showing it twice would count as "Not now"
	prepared = mails
	StaticPopup_Show(POPUP, ("Send these stacks? The list is in the chat.\n\n%s\n\nPostage: %s"):format(
		table.concat(lines, "\n"), GetCoinTextureString(postage)))
end

StaticPopupDialogs[POPUP] = {
	text = "%s", button1 = "Send", button2 = "Not now", timeout = 0, hideOnEscape = 1, whileDead = 1,
	OnAccept = function()
		if prepared then sending = { mails = prepared, state = "attach", at = 0 } end
		prepared = nil
	end,
	OnCancel = function() prepared = nil end,
}

-- If only a part of a stack is to be sent, it is first split off into a free slot.
-- Returns true while that is going on.
local function splitting(mail)
	for i, stack in ipairs(mail.stacks) do
		local problem
		if stack.target then
			local info, count, locked = Items.read(stack.target.bag, stack.target.slot)
			if info and info.key == stack.info.key and count == stack.n and not locked then
				stack.bag, stack.slot, stack.count, stack.target = stack.target.bag, stack.target.slot, stack.n, nil
			elseif GetTime() < stack.deadline then
				return true
			else
				problem = "the stack could not be split"
			end
		elseif stack.n < stack.count then
			local info, count, locked = Items.read(stack.bag, stack.slot)
			if info and info.key == stack.info.key and count == stack.count and not locked then
				stack.target, stack.deadline = ns.Split.off(info, stack.bag, stack.slot, stack.n, ns.BAGS), GetTime() + TIMEOUT
				if stack.target then return true end
				problem = "there is no free slot for splitting the stack"
			else
				problem = "it has been moved or changed"
			end
		end
		if problem then
			ns.print("Not mailed, %s: %s x%d", problem, stack.info.link, stack.n)
			table.remove(mail.stacks, i)
			return true
		end
	end
end

-- The mail has been sent. A rule with a number is for so many items only.
local function sent(mail)
	for _, stack in ipairs(mail.attached) do
		local rule = stack.rule
		rule.started = true
		if rule.count then rule.count = rule.count - stack.count end
	end
end

-- Attaches what is still where it was when the player agreed.
local function attach(mail)
	mail.attached = {}
	ns.acting = true
	for _, stack in ipairs(mail.stacks) do
		local info, count, locked = Items.read(stack.bag, stack.slot)
		if info and info.key == stack.info.key and count == stack.count and not locked then
			PickupContainerItem(stack.bag, stack.slot)
			if CursorHasItem() then ClickSendMailItemButton(#mail.attached + 1) end
			if CursorHasItem() then
				ClearCursor()
				ns.print("Cannot be mailed: %s", stack.info.link)
			else
				table.insert(mail.attached, stack)
			end
		else
			ns.print("Not mailed, it has been moved or changed: %s", stack.info.link)
		end
	end
	ns.acting = false
end

local function complete(mail)
	for i = 1, ATTACHMENTS_MAX_SEND do
		local link, stack = GetSendMailItemLink(i), mail.attached[i]
		if (link ~= nil) ~= (stack ~= nil) then return false end
		if stack then
			local info, _, _, count = Items.info(link), GetSendMailItem(i)
			if not info or info.key ~= stack.info.key or count ~= stack.count then return false end
		end
	end
	return true
end

local function step()
	local now = GetTime()
	if now < sending.at then return end
	local mail = sending.mails[1]
	if not mail then return stop() end
	if sending.state == "attach" then
		if CursorHasItem() or GetCursorInfo() or SpellIsTargeting() or ns.Sort.active() then return end
		if ownMail() then -- or the previous mail is not cleared yet
			sending.deadline = sending.deadline or now + 2
			if now > sending.deadline then stop("you are writing a mail yourself") end
			return
		end
		if splitting(mail) then return end
		attach(mail)
		if #mail.attached == 0 then table.remove(sending.mails, 1) return end
		sending.state, sending.at, sending.deadline = "attached", now + PAUSE, now + TIMEOUT
	elseif sending.state == "attached" then
		if complete(mail) then
			local subject = mail.attached[1].info.name
			if #mail.attached > 1 then subject = ("%s +%d"):format(subject, #mail.attached - 1) end
			sending.state, sending.deadline = "sent", now + TIMEOUT
			ns.acting = true
			SendMail(mail.to, subject, "")
			ns.acting = false
		elseif now > sending.deadline then
			stop("the items could not be attached")
		end
	elseif now > sending.deadline then
		stop("no answer from the server about the mail to " .. mail.to .. ". Check whether it has arrived")
	end
end

ns.on("MAIL_SEND_SUCCESS", function()
	if not sending or sending.state ~= "sent" then return end
	local mail = table.remove(sending.mails, 1)
	sent(mail)
	for _, stack in ipairs(mail.attached) do
		ns.print("Mailed to %s: %s x%d", mail.to, stack.info.link, stack.count)
	end
	sending.state, sending.at, sending.deadline = "attach", GetTime() + PAUSE, nil
end)
ns.on("MAIL_FAILED", function()
	if not sending or sending.state ~= "sent" then return end
	local to = sending.mails[1].to
	sending.state = "attached" -- the items are still attached, stop() takes them off
	stop("the server refused the mail to " .. to)
end)

Visit.register("mail", "MAIL_SHOW", "MAIL_CLOSED", function() return { propose } end, function()
	prepared = nil
	StaticPopup_Hide(POPUP)
	if sending then
		-- Without an answer: better send too few the next time than too many.
		if sending.state == "sent" and sending.mails[1] then sent(sending.mails[1]) end
		sending.state = "closed" -- the game takes off the attachments itself
		stop(#sending.mails > 0 and "the mailbox was closed" or nil)
	end
end)

CreateFrame("Frame"):SetScript("OnUpdate", function() if sending then step() end end)

-- Returns false if there was nothing to stop. A mail on its way is not affected.
function Mail.stop()
	if not sending or sending.state == "sent" and #sending.mails == 1 then return false end
	if sending.state == "sent" then
		while #sending.mails > 1 do table.remove(sending.mails) end
	else
		stop("as you asked")
	end
	return true
end
