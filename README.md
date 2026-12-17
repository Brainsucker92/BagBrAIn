# BagBrAIn

A bag addon for World of Warcraft 3.3.5a (Wrath of the Lich King). It sorts your
bags, and you tell it what should happen to an item at the bank, guild bank,
vendor or mailbox. When you get there, it does it for you.

```
/bb bank stock [Runecloth] 20       always carry 20, the rest goes into the bank
/bb mail Bankalt [Saronite Ore]     mail all of it at the next mailbox
/bb vendor sell [Broken Fang]       sell it at the next vendor
/bb bank withdraw hula girl doll 1  names work as well, even if the bank is closed
/bb split                           split one off the stack under the mouse
```

BagBrAIn works alongside the normal bags and other bag addons. It does not replace
your bag windows.

## Features

- **Sorting** for bags and bank: merges stacks, fills special bags such as herb
  bags first, and pauses during combat.
- **Bank and guild bank:** deposit and withdraw exact numbers, or keep a constant
  number in your bags or in the bank.
- **Vendor:** sells only items you have named, never all grey items.
- **Mail:** groups items by recipient and asks before sending.
- **Splitting:** splits the stack under the mouse with one command.
- **Three ways to name an item:** its link, its name, or `mo` for the item under the
  mouse, which is handy in macros.
- **Rules for groups of items**, for example all trade goods.
- **For one character or all:** each character has its own rules, and there can be
  rules for the whole account.
- **Protection:** your hearthstone, quest items, equipped items and equipment sets
  are never sold, mailed or deposited by a rule for the bank or guild bank.

BagBrAIn never destroys items.

## Installation

1. Copy the folder `BagBrAIn` (the one that contains `BagBrAIn.toc`) to
   `Interface/AddOns` in your game folder.
2. Start the game. If it was running, exit it completely first: `/reload` does not
   find new files.
3. Make sure that BagBrAIn is enabled under "AddOns" on the character screen.

After an update, restart the game as well.

## First steps

1. Click the **Sort** button at the lower right of the screen or type `/bb sort`.
   Shift-drag moves the button, `/bb button` hides it.
2. Type `/bb bank deposit ` and shift-click an item in your bags to insert its link.
   Press Enter.
   Instead of the link you can write its name, or `mo` for the item under the mouse.
3. Open your bank. The item is deposited, and the chat says so.

A command is carried out **once**. Add `always` to have it done at every visit.
All subcommands can be shortened: `/bb b d` is `/bb bank deposit`.

The [manual](docs/MANUAL.md) explains all commands.

## Status

Version 0.1 is in development. Sorting, the bank, mail and splitting have been
tried in the game. The vendor and the guild bank have so far been tested mainly in
a simulator, so try them with something cheap first.

**About the "AI":** BagBrAIn does not give recommendations yet. It records what you
do with items by hand, and a small neural network is planned that learns from this
and suggests what to do with new items. It will only suggest, never act by itself.
The records stay on your computer, and you can switch recording off or delete them.

## Documentation

| Document | For |
|---|---|
| [Manual](docs/MANUAL.md) | Players: all commands, rules, problems and solutions |
| [Development](docs/DEVELOPMENT.md) | Developers: structure, tests, deployment |
| [Specification](docs/SPEC.md) | Developers: how everything is supposed to behave, and plans |

## License

No license has been chosen yet.
