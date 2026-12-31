# BagBrAIn

<img src="docs/logo.png" alt="BagBrAIn logo: a bag with a brain" width="150" height="150">

A bag addon for World of Warcraft 3.3.5a (Wrath of the Lich King). It sorts your
bags, and you tell it what should happen to an item at the bank, guild bank,
vendor or mailbox. When you get there, it does it for you.

Set it up in a window, opened from the minimap, or with commands:

```
/bb bank stock [Runecloth] 20       always carry 20, the rest goes into the bank
/bb mail Bankalt [Saronite Ore]     mail all of it at the next mailbox
/bb vendor sell [Broken Fang]       sell it at the next vendor
/bb bank withdraw hula girl doll 1  names work as well, even if the bank is closed
/bb split                           split one off the stack under the mouse
/bb stack                           merge all partial stacks in your bags
```

BagBrAIn works alongside the normal bags and other bag addons. It does not replace
your bag windows.

## Features

- **Window:** drag an item onto a slot to make a rule, and see, search, reorder and
  remove your rules. A button at the minimap opens it.
- **Suggestions:** learns from what you do with items by hand and proposes what to do
  with those in your bags. It never acts by itself.
- **Sorting** for bags, bank and guild bank tabs: merges stacks, fills special bags such as herb
  bags first, and pauses during combat.
- **Bank and guild bank:** deposit and withdraw exact numbers, or keep a constant
  number in your bags or in the bank.
- **Vendor:** sells only items you have named, never all grey items.
- **Mail:** groups items by recipient and asks before sending.
- **Splitting:** splits the stack under the mouse with one command.
- **Stacking:** merges all partial stacks and leaves everything else where it is, if you like
  also by itself after crafting, milling, prospecting or disenchanting.
- **Three ways to name an item:** its link, its name, or `mo` for the item under the
  mouse, which is handy in macros.
- **Rules for groups of items**, for example all trade goods.
- **For one character or all:** each character has its own rules, and there can be
  rules for the whole account.
- **Protection:** your hearthstone, quest items, equipped items and equipment sets
  are never sold, mailed or deposited by a rule for the bank or guild bank.

BagBrAIn never destroys items.

## Screenshots

**Your rules**, what should happen to which item (names are blurred):

![The rules tab with three rules to mail glyphs](docs/screenshots/rules.png)

**Mail**, which is never sent without asking:

![The question before sending, and the list of items in the chat](docs/screenshots/mail.png)

**Suggestions**, based on what you do with items by hand:

![The suggestions tab with items to mail or to use for a profession](docs/screenshots/suggestions.png)

**Rules for whole groups of items:**

![The form for a group rule](docs/screenshots/group-rules.png)

**Sorting**, here the bags before and after `/bb sort`, and a sorted bank. The bag and bank
windows belong to another addon:

![Bags before and after sorting](docs/screenshots/bags-before-after.png)

![A sorted bank](docs/screenshots/bank-sorted.png)

## Installation

1. Copy the folder `BagBrAIn` (the one that contains `BagBrAIn.toc`) to
   `Interface/AddOns` in your game folder.
2. Start the game. If it was running, exit it completely first: `/reload` does not
   find new files.
3. Make sure that BagBrAIn is enabled under "AddOns" on the character screen.

After an update, restart the game as well. If that was forgotten, BagBrAIn says so.

## First steps

1. Right-click the BagBrAIn button at the minimap, or type `/bb sort`, to sort your bags.
2. Left-click the button to open the window. Drag an item from your bags onto the slot,
   choose "Put into the bank" and press "Add rule".
3. Open your bank. The item is deposited, and the chat says so.

The same as a command: type `/bb bank deposit `, shift-click an item to insert its link and press Enter. Instead
of the link you can write its name, or `mo` for the item under the mouse.

A command is carried out **once**. Add `always` to have it done at every visit.
All subcommands can be shortened: `/bb b d` is `/bb bank deposit`.

The [manual](docs/MANUAL.md) explains all commands.

## Status

BagBrAIn is a beta. Sorting, stacking, the bank, mail and splitting have been
tried in the game. The vendor and the guild bank have so far been tested mainly in
a simulator, so try them with something cheap first. The window, the minimap button and
the suggestions are new and have been tried in the game only in part.

**About the "AI":** suggestions for items you have handled before come straight from
your history. For items never handled, a small model can guess
(`/bb recommend guess`), but only about a quarter of its guesses are right so far.
The records stay on your computer, and you can switch recording off or delete them.

## Documentation

| Document | For |
|---|---|
| [Manual](docs/MANUAL.md) | Players: all commands, rules, problems and solutions |
| [Development](docs/DEVELOPMENT.md) | Developers: structure, tests, deployment |
| [Specification](docs/SPEC.md) | Developers: how everything is supposed to behave, and plans |

## Support

BagBrAIn is free. If you would like to give me a gift anyway, you can send Bitcoin:

```
bc1qj4jkt7ndnhueumh6ty57g3rwzfnj57p4ncrrnp
```

<img src="docs/bitcoin.png" alt="QR code with the Bitcoin address above" width="180">

Payment link: `bitcoin:bc1qj4jkt7ndnhueumh6ty57g3rwzfnj57p4ncrrnp?label=BagBrAIn`

Gifts are voluntary and unlock nothing.

## License

Copyright (c) 2026 Brainsucker92. All rights reserved.

You may use BagBrAIn free of charge and change your own copy. Publishing it or passing
it on, changed or unchanged, needs permission. See [LICENSE](LICENSE).
