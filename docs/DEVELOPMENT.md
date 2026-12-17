# Development

BagBrAIn is written in Lua 5.1 for the WoW 3.3.5a client (interface 30300). It needs
no libraries. Read the [specification](SPEC.md) before changing behavior: it says how
everything is supposed to work.

## Ground rules

- **Own code only.** Do not open, copy or adapt the source of other bag addons.
- Use only API that exists in 3.3.5a.
- Nothing irreversible without a confirmation by the player.
- Report "done" only after the server has confirmed.

## Files

`BagBrAIn/` is the addon and the only folder the game needs. The order in
`BagBrAIn.toc` matters: a file can use the ones before it while loading.

| File | Purpose |
|---|---|
| `Core.lua` | chat output, events, saved variables, lists of bags |
| `Items.lua` | properties of an item, reading slots and tooltips |
| `Names.lua` | finds items by name, remembers what is in the bank and guild bank |
| `Layout.lua` | plans the sorted bags, without touching the game |
| `Sort.lua` | carries out that plan |
| `Rules.lua` | reads, writes and matches rules, built-in protection |
| `History.lua` | records what the player does by hand |
| `Visit.lua` | starts the rules when a window opens, works out numbers, removes finished rules |
| `Vendor.lua` | selling |
| `Transfer.lua` | moves items between bags and bank or guild bank |
| `Bank.lua`, `Guild.lua` | what is to be moved there |
| `Mail.lua` | preparing, confirming and sending mail |
| `Split.lua` | splitting stacks, also for `Vendor.lua` and `Mail.lua` |
| `Button.lua` | the Sort button |
| `Commands.lua` | `/bb` |

The files share one private table, `ns`, the second value the game passes to each
file. The only globals are `BagBrAInDB`, the slash commands, the named frames and the
mail popup.

### From a command to a move

1. `Commands.lua` turns `/bb bank deposit [item] 5` into a rule and saves it.
2. When the bank opens, `Visit.lua` runs the phases that `Bank.lua` has registered.
3. `Visit.surplus` and `Visit.missing` turn the rules into tasks: which item, how many.
4. `Transfer.lua` carries out the tasks and waits for the server after each move.
5. `Visit.settle` removes one-time rules that are done.

### Saved data

Everything is in `BagBrAInDB`:

| Field | Content |
|---|---|
| `rules` | the rules for the whole account |
| `chars["Name-Realm"].rules` | the rules of this character |
| `button` | position of the Sort button and whether it is hidden |
| `chars["Name-Realm"].history` | what the player did by hand |
| `chars["Name-Realm"].carried` | since when items have been carried |
| `chars["Name-Realm"].recording` | whether recording is on |
| `chars["Name-Realm"].names` | names of the items in the bank and guild bank |

### Things to know

- **`Rules.all()`** gives the rules of the character and the account in one list. Its
  positions are the numbers the player sees. Do not read the two lists directly.
- **Four moves at once.** Each move causes several bag events, and all other addons
  react to them. More moves at the same time froze the game.
- **`ns.acting`** is true while BagBrAIn itself moves something. Without it, the hooks
  in `History.lua` would record it as a choice of the player.
- **The guild bank looks empty** until the server has sent the tab. Moving something
  before that could swap items.
- **`CursorHasItem` is nil** for items picked up in the guild bank. Check
  `GetCursorInfo` where such an item can be on the cursor.

## Tests

The tests need only `lua5.1`. Run them from the root of the repository:

```
lua5.1 tests/test_bank.lua
for t in tests/test_*.lua; do lua5.1 "$t" || break; done
```

`tests/wowsim.lua` simulates the client: bags, bank, guild bank, vendor, mail, cursor,
locks and the delay of the server. It models our understanding of the client. If the
game behaves differently, correct the simulator first, so that a test fails, and then
the addon.

Passing tests do not replace trying it in the game. The end of the
[specification](SPEC.md) lists what still has to be checked there.

## Deployment

In VS Code, set the path of your game once in `.vscode/settings.json`. The file is not
committed.

```json
{ "bagbrain.addonsPath": "/path/to/game/Interface/AddOns" }
```

**Ctrl+Shift+B** then runs the tests and copies the addon to the game if they pass. It
makes the `BagBrAIn` folder there identical to the one here, so files that exist only
there are deleted. This needs `rsync`.

In the game, `/reload` is enough for changed files. After adding a file, restart the
game completely.

## Commits

Messages follow [Conventional Commits](https://www.conventionalcommits.org), for
example `fix: limit sorting to four moves at the same time`. Update the specification
and the manual together with the behavior.
