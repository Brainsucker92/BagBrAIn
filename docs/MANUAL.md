# BagBrAIn manual

- [How it works](#how-it-works)
- [The window](#the-window)
- [Command overview](#command-overview)
- [Sorting](#sorting)
- [Splitting a stack](#splitting-a-stack)
- [Merging stacks](#merging-stacks)
- [Bank](#bank)
- [Guild bank](#guild-bank)
- [Vendor](#vendor)
- [Mail](#mail)
- [Rules](#rules)
- [What is protected](#what-is-protected)
- [Recording](#recording)
- [Recommendations](#recommendations)
- [Problems and solutions](#problems-and-solutions)

## How it works

You say what should happen to an item, in [the window](#the-window) or with a command,
anywhere in the world. BagBrAIn saves this as
a rule and carries it out half a second after you open the bank, guild bank, vendor
or mailbox. If the window is already open, it starts at once.

`[item]` in this manual is an item link. To insert one, shift-click the item while
you are typing.

**Instead of a link you can write `mo` or `mouseover`.** It means the item under the
mouse. Move the mouse over an item in your bags, the bank, the guild bank or a vendor
window, type `/bb bank deposit mo` and press Enter. This also works with numbers and
options, for example `/bb mail Name mo keep 5`.

This is most useful in macros: with `/bb b d mo` on your action bar, move the mouse over
an item and press the key. The chat always says which item was meant.

**You can also write the name**, for example if the item is in your bank and you are
somewhere else:

```plain
/bb bank withdraw hula girl doll 1
/bb bank withdraw runecloth 5
```

- Names with spaces need no quotation marks. Only if the name itself starts with a
  number, or ends in a number or a word such as "always", put it in quotation marks:
  `/bb bank withdraw "elixir 5" 2`.
- A part of the name is enough if only one item matches. Otherwise the chat lists the
  matching items: shift-click one, or write more of the name.
- To sell something, you have to write its full name.
- BagBrAIn remembers what it has seen in your bank and guild bank. Open the bank, and
  each tab of the guild bank, once with every character.

**Once or always.** A command is carried out once, then its rule is removed and the
chat says "Done, rule removed". If something is left to do, for example because the
bank was full or you do not have the item yet, the rule waits for the next visit.
If the server does not answer, the chat says so. A rule with a number then counts as
carried out, so that never too many items are moved. A rule without one stays until
nothing is left.
With `always` at the end it is carried out at every visit.

**Numbers are exact.**

| You add | Meaning |
|---|---|
| nothing | all of them |
| `5` | exactly 5, one time |
| `keep 5` | all but 5 |

A plain number cannot be combined with `keep`, and with `always` only when
withdrawing. `keep 5` is still right at the end if you use some of them or get more while
the items are being moved.

**For this character or for all.** A command applies to the character you are playing.
With `account` at the end it applies to all your characters:
`/bb bank stock [item] 20 account`.

`/bb stop` interrupts whatever BagBrAIn is doing.

## The window

Click the BagBrAIn button at the minimap, or type `/bb`. Escape closes the window.
Drag it to move it; it stays where you put it. Point at a field, a menu or a button to read what
it is for and what happens if you leave it empty.

| Minimap button | What happens |
|---|---|
| left click | opens or closes the window |
| right click | sorts the bags, or the open bank or guild bank tab |
| Shift and right click | only [merges the stacks](#merging-stacks) there |
| drag | moves the button around the minimap |

`/bb button` hides the button or shows it again.

### Rules

1. Drag an item from your bags onto the slot, or press **Choose item** (or click the
   empty slot) and click one in the list. A click on a filled slot empties it.
   - The list shows your bags, the bank or the guild bank, with the number of each item.
     For the two "Take out" actions it shows the bank or guild bank by itself; you can
     also switch above the list. "Search" filters it.
   - Bank and guild bank appear as last seen. Open the bank, and each tab of the guild
     bank, once with every character. Numbers appear after the next such visit.
   - Below the item you see what you usually do with it, as in
     [Suggestions](#suggestions), or why there is no suggestion. **Use** fills the form with
     it. If you ignore it, nothing changes. It works only for items in your bags, and it
     never guesses.
2. Choose what should happen: bank, guild bank, stock, reserve, sell, mail or never
   touch. "Never touch" goes in front of the other rules of its kind (this character or
   all characters), so that none of them applies.
3. Fill in the fields that appear. They work like in the commands: "Number" is an exact
   number, "Keep" means all but this number, "Tab" is the guild bank tab.
4. "at every visit" and "for all characters" work like `always` and `account`. Both
   are unchecked again after each rule.
5. Press **Add rule**.

The list below shows all rules in their order, with the numbers of `/bb rule list`.
"^" and "v" move a rule up or down, "X" removes it at once. The button "me" or "all"
shows whom the rule applies to; a click changes it. Point at a rule to see what it
matches in your bags. "Search" filters the list. Scroll with the mouse wheel or the
scroll bar.

### Group rule

For [rules for groups of items](#rules-for-groups-of-items), such as all cloth:

1. Choose the action, and fill in its fields.
2. Choose at least one condition: type, subtype, quality (exactly, or lower, or
   higher), binding, part of the name, item level, vendor price or how many you carry.
3. Below, the window shows what the rule would match in your bags right now, or in the
   bank for "Take out of the bank" (as last seen, if it is closed). "rule 3 goes first"
   means that an earlier rule already covers this item.
4. Press **Add rule**. It goes to the end of the list, "Never touch" to the front.

Type and subtype are chosen from the lists of the auction house.

### Suggestions

The tab does what [`/bb recommend`](#recommendations) does; tick "also guess" for `guess`.
It looks at your bags again by itself when something in them has changed. Moving and
sorting items is no change. "Check my bags" looks again in any case. The line at the bottom
says [why the other items are not listed](#recommendations).

**Use** copies a suggestion to sell, mail or deposit into the form. Nothing is saved until
you press **Add rule**. There is no rule for destroying.

**Reject** removes a suggestion you do not want. It comes back only if you do the same by
hand much more often afterwards: about four times as often as before. Other suggestions
for the item are still possible. **Undo** takes it back, as long as the tab has not looked
at the bags again.

### Stacking

**Stack now** does the same as [`/bb stack`](#merging-stacks). Tick a profession below it to have
the stacks in your bags [merged automatically](#stacking-automatically) after using it.

## Command overview

Instead of `/bb` you can type `/bagbrain`. Every subcommand can be shortened to its
first letters.

| Command | Short | What it does |
|---|---|---|
| `/bb` | | opens or closes the window |
| `/bb help` | | lists the commands |
| `/bb sort` | `/bb s` | sorts the bags, or the open bank or guild bank tab |
| `/bb split 5` | `/bb sp 5` | splits 5 off the stack under the mouse, without a number 1 |
| `/bb stack` | `/bb sta` | merges the stacks there without sorting |
| `/bb stack auto on` | `/bb sta a on` | does that by itself after using a profession |
| `/bb stop` | `/bb st` | stops sorting, stacking or moving items |
| `/bb bank deposit [item]` | `/bb b d` | puts the item in the bank |
| `/bb bank withdraw [item] 5` | `/bb b w` | takes 5 out of the bank |
| `/bb bank stock [item] 20` | `/bb b s` | always keeps 20 in your bags |
| `/bb bank reserve [item] 100` | `/bb b r` | always keeps 100 in the bank |
| `/bb guild deposit [item]` | `/bb g d` | puts the item in the guild bank |
| `/bb guild withdraw [item] 5` | `/bb g w` | takes 5 out of the guild bank |
| `/bb vendor sell [item]` | `/bb v s` | sells the item |
| `/bb mail Name [item]` | `/bb m Name` | mails the item to Name |
| `/bb rule list` | `/bb r l` | shows all rules |
| `/bb rule preview` | `/bb r p` | shows what each rule matches in your bags now |
| `/bb rule remove 2` | `/bb r r 2` | removes rule 2 |
| `/bb rule move 3 1` | `/bb r m 3 1` | makes rule 3 the first one |
| `/bb rule add ...` | `/bb r a ...` | adds a rule for a group of items |
| `/bb rule character 2` | `/bb r c 2` | rule 2 applies to this character only |
| `/bb rule account 2` | `/bb r ac 2` | rule 2 applies to all your characters |
| `/bb recommend` | `/bb rec` | suggests what to do with items that no rule covers |
| `/bb recommend guess` | `/bb rec g` | the same, with guesses for new items |
| `/bb history` | `/bb h` | shows how much has been recorded |
| `/bb button` | `/bb bu` | shows or hides the minimap button |

The options can be shortened as well: `k` for `keep`, `t` for `tab`, `a` for
`always`, `ac` for `account`. Example: `/bb g d [item] t 2 k 5`.

`/bb help` shows a short help in the game, `/bb bank` the help for the bank, and so on.

## Sorting

`/bb sort` or a right click on the minimap button sorts your bags. While the bank is open, it sorts
the bank instead, and while the guild bank is open, [the open tab](#sorting-a-guild-bank-tab).

- Partial stacks are merged.
- Items that fit a special bag, for example herbs in a herb bag, go there first.
- The order is: quality, type, subtype, item level, name.
- During combat sorting pauses and continues afterwards.
- Rules and mails go first. If you open the bank while your bags are being sorted, the
  rules are carried out at once and the rest is sorted afterwards. If that takes longer,
  the chat says what sorting is waiting for, for example your answer to the question
  about the mails.
- If an item cannot be moved, sorting stops after ten seconds and names it.

### Sorting a guild bank tab

Open the tab and type `/bb sort`. Because the tab is shared with your guild, BagBrAIn
asks first; sorting cannot be undone.

- Only the open tab is sorted. Items never move between tabs.
- You need the permission to deposit in the tab and to withdraw from it.
- It moves one stack at a time, so a full tab takes a while. `/bb stop` ends it, and so does
  opening another tab yourself. If a rule needs another tab meanwhile, BagBrAIn goes back
  afterwards and finishes sorting.
- Moving within a tab should not use up your daily withdrawals. If your server counts
  it anyway, BagBrAIn stops after the first move and says so.

## Splitting a stack

Move the mouse over a stack in your bags or bank, type `/bb split 5` and press Enter.
5 pieces go into a free slot, if possible in the same bag. Without a number, `/bb split`
splits off 1.

It is most useful as a macro: create one with the text `/bb split` or `/bb split 5`, put
it on your action bar, and press its key while the mouse is over a stack.

[Stacking](#merging-stacks) or sorting merges the stacks again. While items are being moved or the question about the
mails is open, nothing is split and the chat says why.

## Merging stacks

`/bb stack` is the opposite: it merges all partial stacks in your bags, so that at most one of
each item is left. Unlike [sorting](#sorting) it leaves everything else where it is.

While the bank is open, it does this in the bank instead, and while the guild bank is open, in
the open tab, after asking. For everything else, such as combat and rules, it is like sorting.

### Stacking automatically

BagBrAIn can merge the stacks in your bags by itself after you have used a profession. This is
off until you switch it on, in the tab "Stacking" of the window or with a command, and then
applies to all your characters:

- `/bb stack auto on`: after crafting, milling, prospecting and disenchanting
- `/bb stack auto milling on`: only after milling. The others are `craft`, which stands for all
  recipes, `prospecting` and `disenchanting`. You can name several.
- `/bb stack auto milling off`, `/bb stack auto off`: switch one of them or all off
- `/bb stack auto`: shows what is switched on

It begins about two seconds after the last piece has been made and the loot has been taken. During
combat, or while you hold an item or have one in a mail or a trade, it waits. It says nothing
unless something goes wrong.

## Bank

| Command | What happens |
|---|---|
| `/bb bank deposit [item]` | deposits all |
| `/bb bank deposit [item] 5` | deposits exactly 5 |
| `/bb bank deposit [item] keep 5` | deposits all but 5 |
| `/bb bank deposit [item] always` | deposits all at every visit |
| `/bb bank withdraw [item] 5` | takes 5 out, no matter how many you carry |
| `/bb bank stock [item] 20` | keeps 20 **in your bags** |
| `/bb bank reserve [item] 100` | keeps 100 **in the bank** |

- `stock` fetches what is missing and puts away what is more. `reserve` does the same
  the other way round. Both are permanent without `always`.
- For items that do not stack you can leave out the number when withdrawing. That
  takes out one.
- If there are fewer than you asked for, you get those, and the command is done.
- Withdrawing always leaves one slot of a normal bag free, because splitting a stack
  needs one. The rest follows at the next visit.

## Guild bank

| Command | What happens |
|---|---|
| `/bb guild deposit [item] tab 2` | deposits all in tab 2 |
| `/bb guild deposit [item] 5` | deposits exactly 5 |
| `/bb guild deposit [item] keep 5` | deposits all but 5 |
| `/bb guild withdraw [item] 5 tab 2` | takes 5 out of tab 2 |
| `/bb guild withdraw [item] 20 always` | fetches what is missing to 20 at every visit |

- `deposit` without `tab` uses the open tab. If the guild bank is closed, it is the first.
- `withdraw` without `tab` searches all tabs you can see, the open one first. If the item
  is in none of them, BagBrAIn says so and tries again at the next visit.
- `withdraw ... always` only fetches. It never puts anything back.
- BagBrAIn respects the permissions of the tab and your daily limit.
- It moves one stack at a time, so this takes longer than at the bank. If you open
  another tab meanwhile, it stops.

## Vendor

| Command | What happens |
|---|---|
| `/bb vendor sell [item]` | sells all |
| `/bb vendor sell [item] 5` | sells exactly 5 |
| `/bb vendor sell [item] keep 5` | sells all but 5 |
| `/bb vendor sell [item] always` | sells all at every vendor |

- Only items you have named are sold. There is no command for all grey items.
- A rule applies to every copy of the item, also to enchanted ones.
- At most 12 stacks are sold per visit, because the vendor buys back only the last 12.
  Open the vendor again to sell more.
- To sell a part of a stack, it is split first. This needs a free bag slot.

## Mail

| Command | What happens |
|---|---|
| `/bb mail Name [item]` | mails all |
| `/bb mail Name [item] 5` | mails exactly 5 |
| `/bb mail Name [item] keep 5` | mails all but 5 |
| `/bb mail Name [item] always` | offers to mail all at every mailbox |

- When you open a mailbox, the chat lists what is to be sent, and a window asks once
  for all mails. Nothing is sent without your click on **Send**, because sent mail
  cannot be called back.
- Check the name of the recipient in that window. For rules for all your characters see
  also [other realms](#rules-for-all-your-characters).
- If you change your mind, remove the rule. What has not been sent yet stays, also after
  "Send" and while BagBrAIn waits to try again. The same applies at the other places.
- Your other characters on this realm are offered as recipients: click into
  "Recipient" in the window and pick one, or press Tab for the first. The beginning of
  the name is enough, in the window and in commands (`/bb mail wip mo 1`). If it fits
  several, BagBrAIn asks which one you mean and saves nothing. A character appears once
  it has logged in with BagBrAIn.
- If the server does not answer, BagBrAIn stops and does not send that mail again, so
  that nothing is sent twice. The chat tells you to check whether it has arrived.
- Exact numbers for different recipients add up: `/bb mail Ann [item] 1` followed by
  `/bb mail Bob [item] 3` sends 1 to Ann and 3 to Bob. They are served in this order.
  A new command without a number, or for the same recipient, replaces.
- Up to 12 stacks go into one mail. The postage is 30 copper per stack.
- Some servers take only so many mails in a while ("Internal mail database error").
  BagBrAIn then waits and sends the same mail again, after 10, 30, 60 and 120
  seconds. Leave the mailbox open. `/bb stop` ends it; what was not sent keeps its rule.
- If you are writing a mail yourself, BagBrAIn leaves it alone.
- Nothing is mailed to the character you are playing. To send something there from all your
  other characters, add `account` to the command.
- To mail a part of a stack, it is split first. This needs a free bag slot.
- With `keep 5` you still have 5 afterwards, also if you use some while the question is open:
  then fewer are sent, and the chat says so.

## Rules

Every command above creates a rule for one item. `/bb rule list` shows them.

**The first matching rule wins**, the others are ignored for this item. New rules for
a single item are put first. They replace the previous rule for the same item, with
one exception: a one-time rule goes in front of a permanent one, which applies again
when the one-time rule is done.

### Rules for all your characters

The list shows the rules of this character first, then those for the whole account,
marked "(account)". Because the first match wins, a character can have its own rule for
an item that overrides the one of the account. A new rule replaces only rules of its
own kind.

`/bb rule character 2` and `/bb rule account 2` move a rule from one kind to the other.
With `all` instead of the number they move all rules. Rules that mail to the character
you are playing stay with the account, because nobody can mail to themselves.

A rule that mails to somebody on another realm, or of the other faction, does not apply to
the character you are playing: there the name could belong to a stranger. The list then says
"(account, Bankalt is not here)", and the next rule that matches applies. If you have a
Bankalt on both realms, the rule applies on both.

A one-time rule for the account stays until every character who has begun with it has nothing
left to do. For example, if your bank was full and half of the items are still in your bags, the
rule waits for you, even if another character has finished meanwhile. The chat then says who is
missing. If you do not play that character any more, remove the rule yourself. A number such as
`5` counts for all characters together.

Rules from versions that had no rules for characters apply to the account. Log in with
the character they are meant for and type `/bb rule character all`.

### Rules for groups of items

```
/bb rule add <action> <conditions>
```

These rules are permanent and go to the end of the list. For all your characters, write
`/bb rule add account <action> <conditions>`. All conditions must match.
Write everything after `add` in full, without abbreviations.

| Action | What happens |
|---|---|
| `never` | nothing, not even by a later rule |
| `keep` | the item stays in your bags |
| `stock 20` | always 20 of each in your bags |
| `reserve 100` | always 100 of each in the bank |
| `bank` | deposit in the bank |
| `take` | take everything that matches out of the bank |
| `guild tab 2` | deposit in tab 2 of the guild bank |
| `fetch 20 tab 2` | fetch from tab 2 of the guild bank what is missing to 20; without `tab` from any tab |
| `mail Name` | mail to Name |

`bank`, `guild` and `mail` can be followed by `keep 5`. Numbers, `keep 5` and `tab 2` can
be in any order, but before the conditions. Groups of items cannot be sold.

| Condition | Example | Values |
|---|---|---|
| `item` | `item=[item]` | a link or an item ID |
| `quality` | `quality<=green` | `grey`, `white`, `green`, `blue`, `epic`, `legendary`, `artifact`, `heirloom` |
| `type` | `type="Trade Goods"` | as the game names it, in the language of your client |
| `subtype` | `subtype=Cloth` | as above |
| `level` | `level<100` | item level |
| `name` | `name=potion` | a part of the name |
| `bind` | `bind=equip` | `none`, `soulbound`, `account`, `quest`, `pickup`, `equip`, `use` |
| `price` | `price>=1g50s` | what a vendor pays for one |
| `count` | `count<5` | how many of the item you carry, all stacks together |

`quality`, `level`, `price` and `count` can be compared with `=`, `<`, `>`, `<=` and `>=`, the
others only with `=`. Upper and lower case make no difference. Put quotation marks
around values with spaces.

`count` is taken when the rules begin at a place, and holds until they are done: with
`count>=5` all of your 23 herbs are moved, not only the first 20.

### Examples

```
/bb rule add bank type="Trade Goods"
/bb rule add bank keep 20 subtype=Cloth
/bb rule add mail Bankalt quality>=blue bind=equip
/bb rule add never name=potion
/bb rule add take type=Glyph
/bb rule add bank subtype=Herb count<5
```

`take` empties the bank of all glyphs at every visit until you remove the rule. If your bags are
full, the rest follows at the next visit. The last example puts only rests of herbs into the bank that are too small for milling.

After adding a rule, BagBrAIn shows what it matches in your bags. `/bb rule preview`
shows this for all rules, without moving anything.

## What is protected

These items are never sold, mailed or deposited in the bank or guild bank by a rule:

- the hearthstone
- quest items
- items you are wearing, including further copies of them in your bags
- items in an equipment set

Items that are bound to you are not mailed or put in the guild bank either. If a rule
matches a protected item, the list of matches says why it stays. So it does if a rule for
all your characters mails an item to the one you are playing: the item has arrived and
stays in the bags. A rule for this character alone goes before that one.

## Recording

BagBrAIn records what you do with items **by hand**: selling, destroying, mailing,
depositing and using them, putting them up for auction, using them up in a profession
(recipes, milling, prospecting, disenchanting), or carrying them for a week. [Recommendations](#recommendations)
are made from these records.

- What the rules do is not recorded. Buying an item back removes its entry.
  That includes rules you have made from a suggestion with "Use".
- Up to 2000 entries are kept for each character.
- Everything stays on your computer, in the saved variables of the addon.
- `/bb history off` stops recording, `/bb history on` starts it again.
- `/bb history delete` deletes the entries and the rejected suggestions of this character,
  after a confirmation.

Separately from this, BagBrAIn remembers the names of the items in your bank and guild
bank, so that you can write them in commands. Switching recording off does not change
that.

## Recommendations

`/bb recommend` looks at what is in your bags and no rule covers, and says what you
usually did with each item, for example:

```
[Runecloth] -> mail to Bankalt (100%): you did this 3 of 3 times
1 recommendation for 40 items. The others: 2 with a rule, 21 kept, 9 unclear, 7 new.
```

- An item is mentioned if you have handled it on this character before (or your
  characters together twice), and nearly always the same way. Several stacks at one visit
  count as one time.
- If you put an item up for auction or use it in a profession, the bank was only its store:
  earlier deposits no longer count.
- For herbs the number in your bags matters, because they are milled five at a time. If you put
  rests of fewer than five into the bank, the bank is suggested only for such rests.
- The last line says why the other items are not mentioned:
  - **with a rule**: a rule already covers it.
  - **kept**: you usually keep it, or it was mailed to this character.
  - **for auction**, **for a profession**: you usually put it up for auction or use it up in
    a profession. BagBrAIn cannot do that for you.
  - **protected**: a quest item, worn or bound, see [What is protected](#what-is-protected).
  - **recipient not here**: you usually mail it to somebody on another realm or of the other
    faction.
  - **rejected**: you have rejected the suggestion in [the window](#suggestions).
  - **unclear**: handled differently each time, only once by another character, or a herb of
    which you have only put rests into the bank so far.
  - **new**: never handled by any of your characters.
- Mailing counts for each recipient separately. What you usually mail to the character
  you are playing has arrived and is not listed.
- `/bb recommend guess` also guesses for new items, marked "guess:". So far only about a
  quarter of these guesses are right. With many records the first time takes some seconds.
- It never moves, sells or destroys anything. To act on a suggestion, do it by hand
  or create a rule, for example with "Use" in [the window](#suggestions).
- What you have recorded with all your characters counts, so new characters benefit.

## Problems and solutions

| Problem | Solution |
|---|---|
| There is no button at the minimap | It may be hidden: `/bb button`. It may also lie under another button: hide that addon's button for a moment and drag this one away. |
| `/bb recommend` says nothing | The last line says why. Items have to be handled by hand first, nearly always the same way. |
| "Please exit the game completely and start it again" | An update has brought new files, and `/reload` does not find them. Until you have restarted, BagBrAIn does nothing. Your rules are safe. |
| A command only shows its help text | Something in it was not understood. Check the spelling, and that it names one item: with a link, its name or `mo`. |
| Nothing happens at the bank | `/bb rule preview` shows whether the rule matches something, and whether the item is protected. |
| Something happens on the wrong character | The rule applies to the whole account. Log in with the right character and type `/bb rule character` and its number. |
| An item is deposited again and again | There is a permanent rule for it. Find it with `/bb rule list` and remove it with `/bb rule remove` and its number. |
| A rule for a group does not apply to an item | An earlier rule matches the item. Change the order with `/bb rule move`. |
| "No item found" | Check the spelling. If the item is in the bank or guild bank, open that once, so that BagBrAIn can remember it. |
| "your bags are full (one slot is kept free)" | Make room and open the bank again. |
| "move the mouse over a stack" although it is there | Your bag addon may label its slots differently. Try it with the normal bags. |
| The game stutters while sorting | Other addons react to every change in the bags. Try it with fewer addons enabled. |
