-- When a mailbox is opened: prepares the mails the rules ask for and sends them
-- after the player has agreed once. Sent mail cannot be recalled.
local _, ns = ...
local Mail = {}
ns.Mail = Mail
local Items, Quota, Moves, Visit = ns.Items, ns.Quota, ns.Moves, ns.Visit

local POSTAGE = 30 -- copper for each attachment
local PAUSE = 0.3  -- between attaching and sending, and between two mails
local TIMEOUT = 10
-- The server takes only so many mails in a while and then refuses them. We do not
-- know its limit, so the same mail is tried again after these seconds.
local RETRY = { 10, 30, 60, 120 }
local SLOWER = 3     -- pause between the mails after a refusal
local ERROR_WAIT = 0.5 -- the error message may come after MAIL_FAILED
local POPUP = "BAGBRAIN_MAIL"

local prepared -- mails waiting for the player's answer: list of { to, stacks }
local sending  -- { mails, state = "attach", "attached", "sent" or "refused", at = time }
local lastError -- the game's last error message while sending

function Mail.busy() return sending ~= nil end

local function stop(reason)
	local state = sending.state
	sending = nil
	if state == "attached" or state == "refused" then ClearSendMail() end -- only our own attachments
	if reason then ns.print("Mail stopped: %s", reason) end
	Visit.settle("mail")
end

-- Something the player is just writing must not be sent along.
local function ownMail()
	for i = 1, ATTACHMENTS_MAX_SEND do if GetSendMailItemLink(i) then return true end end
	return GetSendMailMoney() > 0 or GetSendMailCOD() > 0
end

local function plan()
	local mails, current = {}, {}
	for _, stack in ipairs(Quota.stacks(function(rule) return ns.Actions.gives(rule, "mail") end)) do
		local to = stack.rule.to
		local key = ns.Recipients.key(to)
		local mail = current[key]
		if not mail or #mail.stacks == ATTACHMENTS_MAX_SEND then
			mail = { to = to, stacks = {} }
			current[key] = mail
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

-- A mail leaves or stays as a whole, and the game says itself which of them.
local function send(mail, subject)
	mail.moves = {}
	for i, stack in ipairs(mail.attached) do
		mail.moves[i] = Moves.start({ rule = stack.rule, info = stack.info, n = stack.count, place = "mail", out = true,
			from = { bag = stack.bag, slot = stack.slot } })
	end
	ns.act(function() SendMail(mail.to, subject, "") end)
end
local function conclude(mail, outcome)
	for _, move in ipairs(mail.moves) do Moves.conclude(move, outcome) end
end

-- Attaches what may still go and is where it was when the player agreed. The rest is not
-- tried again.
local function attach(mail)
	mail.attached = {}
	for _, stack in ipairs(mail.stacks) do
		local problem = Quota.stale(stack)
		if not problem then
			local left
			ns.act(function()
				PickupContainerItem(stack.bag, stack.slot)
				if CursorHasItem() then ClickSendMailItemButton(#mail.attached + 1) end
				left = CursorHasItem()
				if left then ClearCursor() end
			end)
			if left then
				ns.print("Cannot be mailed: %s", stack.info.link)
			else
				table.insert(mail.attached, stack)
			end
		else
			ns.print("Not mailed, %s: %s", problem, stack.info.link)
		end
	end
	mail.stacks = mail.attached
end

-- Whether everything attached may still go.
local function valid(mail)
	for _, stack in ipairs(mail.attached) do if Quota.stale(stack, true) then return false end end
	return true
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
		if ns.Slots.cursorBusy() then return end
		if ownMail() then -- or the previous mail is not cleared yet
			sending.deadline = sending.deadline or now + 2
			if now > sending.deadline then stop("you are writing a mail yourself") end
			return
		end
		if ns.Split.prepare(mail.stacks, "mailed") then return end
		attach(mail)
		if #mail.attached == 0 then table.remove(sending.mails, 1) return end
		sending.state, sending.at, sending.deadline = "attached", now + PAUSE, now + TIMEOUT
	elseif sending.state == "attached" then
		if not valid(mail) then -- without what has to stay
			ClearSendMail()
			sending.state, sending.at, sending.deadline = "attach", now + PAUSE, nil
		elseif complete(mail) then
			local subject = mail.attached[1].info.name
			if #mail.attached > 1 then subject = ("%s +%d"):format(subject, #mail.attached - 1) end
			sending.state, sending.deadline = "sent", now + TIMEOUT
			lastError = nil
			send(mail, subject)
		elseif now > sending.deadline then
			stop("the items could not be attached")
		end
	elseif sending.state == "refused" then
		-- Errors that another try cannot change.
		for _, text in pairs({ ERR_MAIL_TARGET_NOT_FOUND, ERR_MAIL_TO_SELF, ERR_MAIL_REACHED_CAP, ERR_NOT_ENOUGH_MONEY,
			ERR_PLAYER_WRONG_FACTION, ERR_MAIL_BOUND_ITEM, ERR_ITEM_MAX_COUNT }) do
			if lastError == text then return stop("the server refused the mail to " .. mail.to) end
		end
		local tries = (sending.tries or 0) + 1
		if not RETRY[tries] then return stop("the server still refuses the mail to " .. mail.to .. ". Try again later") end
		ClearSendMail() -- attached again after the wait, from wherever it still is
		sending.tries, sending.state, sending.at, sending.deadline = tries, "attach", now + RETRY[tries], nil
		ns.print("The server refused the mail to %s. Trying again in %d seconds, leave the mailbox open.", mail.to, RETRY[tries])
	elseif now > sending.deadline then
		conclude(mail, "unseen")
		stop("no answer from the server about the mail to " .. mail.to .. ". Check whether it has arrived")
	end
end

ns.on("MAIL_SEND_SUCCESS", function()
	if not sending or sending.state ~= "sent" then return end
	local mail = table.remove(sending.mails, 1)
	conclude(mail, "confirmed")
	for _, stack in ipairs(mail.attached) do
		ns.print("Mailed to %s: %s x%d", mail.to, stack.info.link, stack.count)
	end
	sending.tries, sending.slow = nil, sending.slow or sending.tries and SLOWER
	sending.state, sending.at, sending.deadline = "attach", GetTime() + (sending.slow or PAUSE), nil
end)
-- The mail has not left. The items are still attached.
local function refused()
	if not sending or sending.state ~= "sent" then return end
	conclude(sending.mails[1], "refused")
	sending.state, sending.at = "refused", GetTime() + ERROR_WAIT
end
ns.on("MAIL_FAILED", refused)
ns.on("UI_ERROR_MESSAGE", function(text)
	if not sending then return end
	lastError = text
	if text == ERR_MAIL_DATABASE_ERROR then refused() end
end)

Visit.register("mail", function() return { propose } end)

local function left(kind, reason)
	if kind ~= "mail" then return end
	prepared = nil
	StaticPopup_Hide(POPUP)
	if sending then
		if sending.state == "sent" and sending.mails[1] then conclude(sending.mails[1], "unseen") end
		sending.state = "closed" -- the game takes off the attachments itself
		stop(#sending.mails > 0 and reason or nil)
	end
end

CreateFrame("Frame"):SetScript("OnUpdate", function() if sending then step() end end)

-- Returns false if there was nothing to stop. A mail on its way is not affected.
local function interrupt()
	if not sending or sending.state == "sent" and #sending.mails == 1 then return false end
	if sending.state == "sent" then
		while #sending.mails > 1 do table.remove(sending.mails) end
	else
		stop("as you asked")
	end
	return true
end

-- The question to the player is already part of the job: the mails are planned with the
-- places where the items are now.
ns.Turn.join({
	active = function() return sending ~= nil or prepared ~= nil end,
	holds = Mail.busy, stop = interrupt, left = left,
	over = function() return sending and "the mails are sent" or "you have answered the question about the mails" end,
})
