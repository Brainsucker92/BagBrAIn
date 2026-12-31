# BagBrAIn specification

An inventory addon for WoW 3.3.5a. It sorts bags, handles items by rule at the
bank, vendor and mailbox, and learns from the player to recommend what to do
with items no rule covers.

## Principles

1. **The player decides.** The player specifies what happens at the bank, guild
   bank, vendor and mailbox. Visiting one of them carries it out. The AI only
   recommends.
2. **Nothing irreversible without a confirmation.** BagBrAIn never destroys items.
3. **Honest status.** "Done" is reported only after the server has confirmed. If the
   server does not answer and nobody can see what has happened, the items count as moved,
   because moving too few the next time is better than too many. The chat then says that
   the server has not confirmed it. A move that was visibly refused does not count.
   This is the same at every place.
4. **Local data.** Everything stays in the addon's saved variables.

## Versions

| Version | Content |
|---|---|
| 0.1 | Sorting, splitting, rules, vendor, bank, guild bank, mail, recording the player's choices |
| 0.4 | Recommendations (`/bb recommend`) |

## Sorting (0.1)

- One click or slash command sorts the bags, or the bank while it is open.
- Result: partial stacks merged, items in a fixed order without gaps, items that
  fit a special-purpose bag are put there first.
- Default order: quality (high first), type, subtype, item level (high first),
  name, item ID, stack size. Ties must be resolved, so that sorting sorted bags
  does nothing.
- Plan the complete layout in memory. In game, do only the merges and then the
  swaps that bring an item directly to its final slot.
- If a slot already holds the right item, leave it alone.
- Run up to four merges or swaps that do not share a slot at the same time. More
  would be faster, but the answers arrive together and cause hundreds of bag events
  in one frame. All other addons react to them, which can freeze the game. Continue
  when the game reports changed locks or bags, not on a fixed timer. Keep a slow
  timer only as a fallback.
- If the bags change while sorting (loot, trade), plan again.
- Pause in combat and continue afterwards.
- If nothing moves for 10 seconds, stop and name the item that is stuck.
- Rules go before sorting, see "Turns".
- A second click right after a finished sort reports that nothing is left to do.

### Client behaviour to rely on

- Placing the cursor item on an occupied slot swaps both items. The cursor is
  empty afterwards; it does not hold the other item.
- Placing it on a stack of the same item merges. A remainder stays in the source.
- Both slots are locked until the server answers. A locked item cannot be moved.
- An empty target slot shows no lock while an item is on its way to it.
- The server rejects items that do not fit into a special-purpose bag.
- `GetContainerItemInfo` returns texture, count, locked, quality, ... in that
  order. Different items can share a texture; compare item links instead.

## Guild bank sorting

- With the guild bank open, `/bb sort` sorts the open tab, in the same order as the bags.
- The tab is shared, so it asks before moving anything.
- Only moves within the tab. They are expected not to count against the daily withdrawal
  limit. If the server counts one, sorting stops.
- Needs the permission to deposit in the tab and to withdraw from it.
- One move at a time, the next one only after the slots show the result. A stack that
  does not fit completely is split first.
- Plans again if others change the tab. Stops if a move is refused, the player opens
  another tab or the guild bank is closed. Pauses in combat and says so, as for the bags.
- If a rule opens another tab meanwhile, also while the question is shown, sorting opens its
  tab again when the rules are done, and goes on.

## Turns

The words are those of [GLOSSARY.md](../GLOSSARY.md).

- Only one job moves items at a time. The others wait.
- Rule jobs go before sorting, also when sorting began first. Sorting finishes only the
  moves that are under way, waits and then plans again. So in the end everything is
  sorted, including what the rules have moved.
- The question about the mails is already part of the job: sorting waits until it is
  answered and the mails are sent, because the mails are planned with the places of the
  items. That includes the waits after a refused mail.
- If sorting waits for more than a second, it says once what for.
- `/bb stop` stops everything, also what is waiting. The question about the mails stays.
- If the player opens another tab of the guild bank, the rules stop, and sorting that waits
  for them as well. A tab that BagBrAIn has opened itself stops nobody.
- `/bb split` never waits, because it needs the mouse where it is now. It says what is
  going on instead.

## Splitting (0.1)

- `/bb split [<number>]`: splits this number, or 1, off the stack under the mouse, in
  the bags or the bank, and puts it in a free slot there, if possible in the same bag.
- Works with every bag addon whose buttons carry bag and slot as IDs like those of
  the game. The tooltip must show the same item, otherwise nothing is moved.
- Says why if nothing was split. Stacking and sorting merge the stacks again.

## Stacking

- `/bb stack` (`sta`) is the opposite of splitting: it merges the partial stacks of the bags, or
  of the bank or the guild bank tab while it is open. Everything else stays where it is.
- The smallest stack goes into the largest, until at most one partial stack of each item is left.
- Otherwise it is like sorting: moves at the same time, turns, combat, `/bb stop`, and for a
  guild bank tab the question and the permissions. Only one of the two runs at a place.
- `/bb stack auto [<what>] on` or `off`: do this by itself after crafting (every recipe),
  milling, prospecting or disenchanting. Without `<what>` it is for all of them. Off at first,
  saved for the account. Without `on` or `off` it shows what is switched on.
  - Only the bags, also while the bank is open.
  - Begins when nothing has been made or looted for 2 seconds. Waits, without a message, while
    the player casts, loots, fights or holds something, while another job is going on, and while
    a slot in the bags is locked, for example by a mail or a trade.
  - Reports only what goes wrong.
  - `/bb stop` also ends the waiting. If the player sorts or stacks the bags meanwhile, the job
    becomes that.

## Rules (0.1)

- One ordered list, first match wins.
- A rule applies to the character that made it, or with `account` to all characters.
  The rules of the character come before those of the account. A new rule replaces and
  `move` moves only within one of these groups.
- `/bb rule character` and `/bb rule account`, with a number or `all`, move rules between
  the groups. Rules that mail to the current character, or to somebody who is not here (see
  "Mail"), stay with the account.
- Rules saved before version 0.1 was finished have no character. They stay with the
  account until the player moves them.
- Conditions: item, quality, type/subtype, item level, name contains, bind type,
  vendor price, number carried. All conditions of a rule must match.
- The number carried is that of all stacks in the bags together, and stays the same during one
  round through the rules, until the last mail of it has been sent. Otherwise a rule for
  five or more would leave the last few behind, once the others are gone.
- Actions:
  - never touch
  - keep: stays in the bags.
  - stock n: the bags always have this number. The bank takes what is more and gives
    what is missing.
  - reserve n: the bank always has this number.
  - sell, bank, guild bank (tab), mail to X. With "keep n" all but this number.
  - take: everything that matches comes out of the bank. In a rule for a group without a number,
    and what is in the bags is not put back by later rules.
  - fetch n (tab): the guild bank gives what is missing to carry this number.
- "Sell" is possible only for single items that the player has named, never for a
  group such as all grey items.
- Commands for a single item (`/bb bank`, `guild`, `vendor`, `mail`) work anywhere.
  They put the rule first and replace the previous one for this item. Every rule that is
  replaced is named. If the player is already at the place, it is carried out at once, or
  right after the rules that are just being carried out there. These are always finished.
- Such a command is carried out once: the rule is removed when nothing is left to
  do. If something is left (bank full, window closed), or the player does not have
  the item yet, it stays for the next visit. Without a number it also stays if the server
  has not answered, until nothing is left: there is no number it could exceed.
  It also stays while another rule goes first for what is left.
- With `account` it is done when every character who has begun has nothing left to do. Who does
  not have the item changes nothing. If one has finished and another has not, the chat names who
  is missing. A number is for all characters together and done when it is used up.
- What a one-time rule takes out of the bank or the guild bank is only what is there: if there
  are fewer than wanted, that is all, also if the server has not confirmed the last move. Not if
  a tab could not be read. If nothing is found the rule waits, and the chat says at every
  visit whether nothing is there or another rule goes first.
- With `always` at the end the rule is permanent. A one-time rule goes in front of a
  permanent one for the same item, which applies again afterwards.
- Instead of the item link the player can write:
  - `mo` or `mouseover`: the item under the mouse, wherever its tooltip is shown.
  - the name, with or without quotation marks. Numbers and options are taken off both
    ends, the rest is the name. The full name wins; a part is enough if only one item
    matches. Several matches are listed and nothing is saved. `vendor sell` needs the
    full name.
- The target always has to be given, so that a forgotten link never moves or sells
  something.
- The names of what is in the bank and the guild bank are saved for each character at
  every visit, so that they can be used while it is closed. That includes every tab a rule
  goes through, and the last change before closing. A tab that looks empty erases nothing.
  Withdrawing looks there first, everything else first in the bags.
- Rules added with `/bb rule add` are permanent. The same rule cannot be added twice for the
  same character or the account, because the second one would never be reached.
- Subcommands and the words keep, tab, always and account can be abbreviated to their first
  letters (`/bb b w` = `/bb bank withdraw`). `s` is sort, `sp` split, `st` stop, `sta` stack,
  `b` bank, `bu` button. `/bb` alone opens the window, `/bb help` the help. What follows
  `/bb rule add` is written in full, and so are `on`, `off`, `delete` and `yes` for the
  history. Numbers and options can be in any order everywhere.
- The rules are carried out half a second after the window has opened. `/bb stop`
  ends it. If there is nothing to do, nothing is printed, except for a one-time withdrawal that
  has found nothing.
- Right before every move the rule is looked at again, at every place and also after the
  player has agreed to the mails. An item stays if its rule has been removed meanwhile, if
  another rule goes first now, or if it has become protected. The chat says why. Taking
  something out of a bank is not affected by the protection.
- Right before every move it is counted again as well. If the player uses some meanwhile or gets
  more, the number to keep or to carry is still right at the end. Only what is already on its
  way cannot be taken back.
- "Keep n" counts enchanted copies of an item separately, so none of them is given away in place
  of another. For a number the bags should have, all copies count together: if the player
  carries an enchanted sword, "always one" is fulfilled.
- Preview: list the items each rule matches right now, without acting.
- Built in, always first: quest items, equipped items, items in equipment sets
  and the hearthstone are never sold, mailed or put in a bank. Bound items are not
  mailed or put in the guild bank.

## Vendor (0.1)

- `/bb vendor sell <item link> [keep <number>]`: all, or all but this number
- `/bb vendor sell <item link> <number>`: only this number, one time
- The numbers are exact. If necessary one stack is split, which needs a free slot.
- At most 12 stacks per visit, so everything can still be bought back.
- Prints what was sold and the money earned. Never sells items without a price.
- "Not sold" is said only if the server has refused: the item is free again and still there.
  Without an answer the chat says that the sale is not confirmed.

## Bank (0.1)

- `/bb bank deposit <item link> [keep <number>]`
- `/bb bank deposit <item link> <number>`: only this number, one time
- `/bb bank withdraw <item link> <number>`: take this number out, one time. If there
  are fewer, take those. Without a number one piece, if the item does not stack.
- `/bb bank stock <item link> <number>`: always have this number in the bags. What is
  missing comes from the bank, what is more goes there. Always permanent. The same
  as `withdraw <number> always`.
- `/bb bank reserve <item link> <number>`: always have this number in the bank. What is
  missing comes from the bags, what is more goes there. Always permanent.
- Withdrawing, also from the guild bank, always leaves one slot of a normal bag
  free, because splitting a stack needs one. Existing stacks are still filled, and
  special-purpose bags may become full. The rest stays for the next visit.
- Deposits first, then withdraws. In a rule for a group, numbers count for each kind of item.
- Fills existing stacks first. Reports items that did not fit.
- Different items move at the same time, the stacks of one item one after the other.

## Guild bank (0.1)

- `/bb guild deposit <item link> [tab <number>] [keep <number>]`
- `/bb guild deposit <item link> <number> [tab <number>]`: only this number, one time
- `/bb guild withdraw <item link> <number> [tab <number>]`: as for the bank
- `/bb guild withdraw <item link> <number> [tab <number>] always`: always carry this
  number, what is more stays in the bags
- Deposit without a tab: the one that is open, otherwise the first.
- Withdraw without a tab: searches all tabs the player can see, the open one first,
  until the number is reached.
- Opens only the tabs that are needed. Moves nothing before the server has sent the
  tab: until then it looks empty, and a dropped item could push another one out.
- Respects the permissions of the tab and the daily limit. Uses as few moves as
  possible, because every withdrawal counts against the limit.
- One move at a time, the next one only after the server has confirmed.
- Never drops an item where it does not fit completely.

## Mail (0.1)

- `/bb mail <name> <item link> [keep <number>]`: all, or all but this number
- `/bb mail <name> <item link> <number>`: only this number, one time
- Exact numbers of one item for different recipients do not replace each other. They
  are all carried out at the same visit, in the order given; a stack is split as often
  as needed. Otherwise the newest rule for an item replaces the previous one.
- The other characters of the player on this realm and faction are offered as
  recipients in the window. The beginning of their names is completed everywhere, also
  in `/bb rule add mail`. If it fits several, nothing is saved. The name of somebody the
  player has mailed to by hand, on this realm and faction, is never taken for such a beginning.
- The same name on another realm is somebody else. So a rule for the account does not apply
  to a character that cannot mail to its recipient, as if it were not there: later rules
  apply instead, and new ones do not replace it. The lists of rules say who is not here.
  The recipient is here if the player has named them on this realm and faction, or if one of
  their own characters or somebody they have mailed to by hand there has this name. For rules
  saved before 2026-12-25 it is not known where they were made: they also apply if nothing
  is known of the name.
- Names that differ only in capitals are the same person, also with umlauts.
- Groups items by recipient, up to 12 attachments per mail.
- The numbers are exact. If necessary one stack is split, after the player has
  agreed. This needs a free slot; without one the rest stays for the next visit.
- Shows recipients, items and postage, and asks once per visit before sending. Sent
  mail cannot be recalled.
- Sends only what is still in the same slot as when the player agreed, and still has its
  rule. The number to keep is counted again right before each mail: if the player has used
  some meanwhile, fewer are sent, and the chat says how many stay. It never sends more than
  the player has agreed to.
- Does not touch a mail the player is writing.
- Skips soulbound and conjured items. Sends the next mail only after the server
  has confirmed the previous one. Never mails to the current character: a rule for this
  character alone is refused. A rule for the account means there that the item has arrived.
  It stays in the bags, later rules do not apply, and the preview says why.
- A refused mail has not left. Unless the reason cannot change (unknown recipient,
  full mailbox, no money, ...), it is sent again after 10, 30, 60 and 120 seconds, and
  the following mails go more slowly. The server's limit is not known.
- After a missing answer it stops and does not send again, see principle 3.

## Learning (recording from 0.1, recommendations in 0.4)

### Recording

| Player does | Label |
|---|---|
| destroys an item | trash |
| sells it to a vendor by hand | sell |
| mails it by hand | mail + recipient |
| deposits it and leaves it in the bank | bank |
| puts it up for auction | auction |
| mills, prospects or disenchants it, or uses it up in a recipe | craft |
| carries it for a long time, or uses it | keep |
| rejects a recommendation | not a label, see "Rejecting" |
| accepts a recommendation (not built yet) | that action, stronger weight |

- Each entry stores the item ID, the features at that time, the label and the time.
- Actions carried out by BagBrAIn's rules are **not** recorded, also if the server answers
  late. If it is not known what has happened, rather too little is recorded.
- Buying an item back removes the matching "sell" entry.
- Auctions and professions count only once the server has confirmed them. The same item again
  within 10 minutes adds to the entry, so that a hundred auctions do not fill the history.
- The item for milling can be clicked, named by a macro, or chosen by the button of another
  addon (`SpellTargetItem`, as Enchantrix does).
- An item that a spell is cast on is not "used". Enchanting it is not recorded at all.
- Not recorded: what is put into the guild bank by hand, traded or sent back by the auction house.
- Limit the history (e.g. 2000 entries per character, oldest first out).
- Recording can be switched off and deleted.

### Recommending

`/bb recommend` lists the items in the bags that no rule covers and for which there
is something to do. It never moves anything.

1. The history of this item: this character did the same at least once, or all
   characters together at least 2 times, in at least 80% of the cases. The same action
   again within 10 minutes is one time: several stacks in a mail say no more than one.
   For an item that is put up for auction or used in a profession the bank is only a store on
   the way: what a character put there before the last time it did so does not count, neither
   here nor for the model. Without this the bank would always win.
   For herbs the number in the bags counts, all stacks together: they are milled five at a
   time, so fewer than five are a rest. A rest that was put into the bank says nothing about
   five or more, and milling says nothing about a rest. Depositing a rest is not storing it
   on the way, so it still counts for the next rest. Everything else, such as mail, counts
   for any number. A rejection counts only for the same side of five; older ones without a
   number count for five or more.
   Only for herbs: on 2026-12-31, judging every item by fewer or more than five made the
   history worse (1162 right and 301 wrong before, 1103 and 312 with it).
2. `/bb recommend guess` also asks the model about items never handled by anyone, if
   there are at least 50 entries and it is at least 70% sure. Such lines start with
   "guess:".
3. Otherwise there is no line for the item. "Keep" is never reported, there is nothing
   to do. Neither are auctions and professions: the player does that anyway, there are no
   rules for it, and dozens of glyphs or inks would hide the suggestions that help. They are
   still recorded and learned, so that the bank is not suggested instead.
4. A summary says how many items there are and why the others have no line: with a rule,
   kept, for auction, for a profession, protected, recipient not here, rejected, unclear
   (handled differently, or too rarely), new (never handled).

- Output: action, confidence and a reason from the history, e.g. "Linen Cloth ->
  mail to Bankalt (91%): you did this 10 of 11 times".
- Mailing an item to different characters counts as different actions, so the numbers
  are those of the named recipient.
- If the model says "mail", the recipient is who got most of the items of the same
  subtype, else type, of those who are here (see "Mail"). Items for different professions do
  not count as similar: ink and engineering parts are both "Parts", but fit into different
  profession bags (`GetItemFamily`). An item for no profession, or unknown to the client, is
  compared as if there were no professions.
- If the recipient is the current character, the item has arrived: say nothing, and do
  not look for someone else.
- Somebody on another realm or of the other faction is never recommended.
- If "trash" is predicted for an item with a vendor price, recommend selling. The reason
  still says that it was destroyed.
- Protected items (see Rules) never get a recommendation. If an item becomes protected
  while a list is shown, the list is made again.

### Rejecting

- Every suggestion in the window has a button "Reject". It counts against this action with
  this item (and this recipient) as often as the action was done so far, at least once:
  share = times done / (all times + rejections). So any suggestion is gone at once, and
  comes back after about four times as many times by hand. Each rejection adds to this.
- Other actions with the item are not affected.
- It counts for the recommendations of this character, and for those that come from all
  characters together. What another character does itself is still recommended there.
- A rejected guess does not come back. As soon as the item has been handled, its history
  decides.
- The model does not learn from rejections.
- "Undo" takes it back until the next check. The row keeps its place until then, so that
  a double click does not reject the next one.
- Rejections are saved for each character, also while recording is off, and deleted
  together with the history.

### Model

- A linear model (a network without a hidden layer): item type, item type together with
  the profession bags it fits into, bind type, quality,
  item level and required level relative to the character, price, stack size,
  number owned, usable, equippable. Softmax output: keep, bank, mail, sell, trash,
  auction, craft.
- Trained when asked for, from the history of all characters, a few examples per
  frame. Nothing is saved. Until the next login or `/reload` the trained model is used
  again, unless more than 2% of the entries have been added or removed since.
- Labels are not balanced: in tests with the first 424 entries balancing made every
  result worse.

### Acceptance

Train on the older part of the recorded history and test on the newer part.
Compare with (a) the most frequent action per item type and (b) a linear model.
Ship a network with a hidden layer only if it beats both.

Result on 2026-12-19 (424 entries), items not seen in training: most frequent
action per subtype 43%, linear 64%, 12 hidden units 66%. Too close, so the linear
model is used. Its suggestions other than "keep" were right only about half the
time, so it speaks only with `guess`. Measure again with more data.

Result on 2026-12-25 (1807 entries of one account). Each day was predicted from the days
before it only, and a recommendation counts as right only if the recipient is right too:

| Variant | Right |
|---|---|
| history, 2 entries (3 of all characters), as before | 5 of 11 |
| history, 1 time (2 of all characters), as now | 14 of 26 |
| history, 1 time, also of others | 18 of 45 |
| model, items never handled | 12 of 33 |
| the same, without what was carried for a week | 14 of 82 |

The finished code in the simulator, the model with four random seeds:

| Recommendation | Right |
|---|---|
| history | 13 of 22 |
| guess, items never handled | 43 of 156 |
| guess, items with an unclear history | 4 of 34 |

With the profession bags (1847 entries, four random seeds, items never handled, bag types
from a list instead of the client; not comparable with the numbers above):

| Variant | Right |
|---|---|
| without profession bags | 58 of 169 |
| only for the similar items | 58 of 166 |
| for the similar items and the model, as now | 63 of 185 |

So the share of right guesses stays about a third. The gain is that ink is no longer
recommended to the character who gets engineering parts.

- What is carried for a week therefore stays an example for "keep", and the model is not
  asked about items with an unclear history.
- Testing on random items instead gives over 90%, because many items of a kind are moved
  on the same day. Do not test like that.
- The numbers are small. Measure again with more data.

## Window

`/bb` without anything, or a left click on the minimap button (right click: sort;
Shift and right click: stack; drag: move it around the minimap). Tabs:

- "Rules": form with an item drop slot and a list to choose the item from (bags, bank
  or guild bank as last seen, with counts; withdrawing shows where the item is); the list of rules with search, move, remove,
  a switch between character and account, and a tooltip with what a rule matches. A row acts
  only on the rule it shows. If that one has just been done and removed, nothing happens.
  - An item put into the form shows at once what is usually done with it, or why nothing is
    suggested: also if a rule covers it already, and also what the list only counts. It uses only
    the history, as the model takes many seconds. "Use" fills the form, nothing else changes it.
- "Group rule": conditions from dropdowns and fields, with a preview of the matching
  items before the rule is added. It is made again when the bags or the rules change. For
  "Take out of the bank" it shows what matches in the bank, as last seen if that is closed.
- "Suggestions": the list, and the summary below it. A suggestion only fills the form, and
  clears what was in it.
  - It looks at the bags again only if their contents have changed: which items, how many of
    each, and what of them is protected or bound. Moving and sorting is no change. While the
    tab is shown this happens by itself, otherwise when it is opened.
  - When it is opened, a changed rule, a rejection and a changed history count as well. While
    it is shown they do not, so that a rejection can be undone.
  - "Check my bags" and "also guess" always look.
  - If something changes while the model is learning, it looks again right after. The same
    goes for `/bb recommend`.
- "Stacking": a button that does the same as `/bb stack`, and a checkbox for each kind of work
  after which it happens by itself. It is the same setting as `/bb stack auto`.

Every field, menu, checkbox and button explains itself in a tooltip: what to enter, what it
causes and what happens if it is empty. For the fields of a rule that depends on the action.

The window and the slash commands make rules in the same way, for single items and for
groups: what one of them refuses, the other refuses as well, with the same reason. The
window says "Rule saved." only if there is a new rule. Otherwise it says why there is none
and keeps what was entered. A "never" rule made in the window goes to the front of its
group. The window keeps its position.

## Updates

After an update, `/reload` finds changed files, but not new ones. If a file is missing,
BagBrAIn says once after loading that the game has to be restarted, and does nothing:
no rules, no sorting, no recording, no button, and the saved variables stay as they are.
Every `/bb` command repeats the message.

## Publishing

- Asking for donations is allowed on the download page only, never in the game.
  The addon is free.
- Use a public name and a no-reply address for commits from the first one on.
- All rights reserved, see `LICENSE`. Choose the same on the download page.
- Check the name on CurseForge and GitHub before publishing.

## Checked in the game

- Sorting with four moves at a time does not freeze the game, many at a time did.
- Bank: deposits and withdrawals work without a pause between items.
- Mail: items can be attached while the inbox is shown, also a stack split before.
- Splitting finds the slot under the mouse, also with another bag addon.
- Guild bank: `GetCursorInfo` reports an item held from the guild bank.
- Stacking by itself: two seconds are enough, it does not interrupt milling or crafting.
- Window: the four tabs fit next to the logo. Tooltips also appear over the arrow of a menu, and
  long lines are wrapped.

## Still to be checked in the game

- Window: whether the auction house type names are those of
  the items, the dropdown menus, dragging an item onto the slot (also from the
  guild bank), scrolling and Escape. Whether the suggestion below the item fits in its line.
- Minimap button: position and dragging.
- Recommendations: whether they match what the player would do.
- Auctions: whether NEW_AUCTION_UPDATE and the message ERR_AUCTION_STARTED come as expected,
  also with an auction addon and for several stacks at once.
- Professions: whether milling, prospecting, disenchanting and recipes are recorded, also with
  a macro or another addon.
- Which hook still sees the item when it is destroyed, sold or mailed.
- Whether selling needs a pause between items.
- Whether an item stays locked while it is being sold. "Refused" and "no answer" are told
  apart by that (`BagBrAIn/Moves.lua`).
- Names: whether items in the bank are found while it is closed, also after a restart.
- Whether the slots of a cursor item and of mail attachments can still be read in
  the hooks (`BagBrAIn/History.lua` relies on it).
- Whether the tooltip shows how an item is bound and what the class cannot use
  (red text) in the client's language.
- Guild bank sorting: whether moves within a tab swap and merge as expected, and do
  not count against the withdrawal limit.
- Guild bank: whether the open tab is updated by itself after each move, and
  whether GUILDBANKBAGSLOTS_CHANGED comes after every query, also for empty tabs.
- Guild bank: whether `GetCursorInfo` reports a picked up item at once, in the same
  script that picked it up.
