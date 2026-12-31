# Development

BagBrAIn is written in Lua 5.1 for the WoW 3.3.5a client (interface 30300). It needs
no libraries. Read the [specification](SPEC.md) before changing behavior: it says how
everything is supposed to work. The [glossary](../GLOSSARY.md) has the words for it.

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
| `Core.lua` | chat output, events, saved variables, lists of bags, notices missing files |
| `Turn.lua` | decides which job may move items now, stops them all |
| `Items.lua` | properties of an item, reading slots and tooltips |
| `Slots.lua` | reads and moves the slots of bags, bank and guild bank in the same way |
| `Tabs.lua` | opens guild bank tabs, knows their permissions and whether the player has opened another one |
| `Contents.lua` | what is in the bags, the bank and the guild bank, also while these are closed |
| `Names.lua` | finds items by name |
| `Recipients.lua` | whom items can be mailed to: who is meant by a name, and whether they are here |
| `Layout.lua` | plans the sorted bags, without touching the game |
| `Sort.lua` | carries out that plan, or only its merges for `/bb stack`, for bags, bank and guild bank tabs |
| `Actions.lua` | what each action of a rule means |
| `Conditions.lua` | what each condition of a rule means |
| `Rules.lua` | the list of rules, which one matches an item, built-in protection |
| `Quota.lua` | what the rules still have to move, and when a rule is done |
| `History.lua` | records what the player does by hand, and tells what has been done with an item |
| `Moves.lua` | what has become of a move: confirmed, refused or unseen |
| `Brain.lua` | the model that learns from those records, without touching the game |
| `Recommend.lua` | `/bb recommend` |
| `Request.lua` | makes a rule out of what the player asks for, or says why not |
| `Reader.lua` | reads the text of a command: names, numbers, options and conditions |
| `Widgets.lua` | what the window is built from: buttons, boxes, menus, rows |
| `Help.lua` | the tooltips of the fields for a rule, which depend on the action |
| `UI.lua` | the window: frame, tabs, the line at the bottom |
| `RuleUI.lua` | its tab for the rules, with the form for single items |
| `GroupUI.lua` | its tab for rules for groups, with the preview |
| `SuggestUI.lua` | its tab for the recommendations |
| `StackUI.lua` | its tab for stacking |
| `Visit.lua` | knows where the player is, starts the rules there, tells the others when it is over, removes finished rules |
| `Vendor.lua` | selling |
| `Transfer.lua` | moves items between bags and bank or guild bank |
| `Bank.lua`, `Guild.lua` | what is to be moved there |
| `GuildSort.lua` | what is special about sorting a guild bank tab: the question, the open tab, the daily limit |
| `Mail.lua` | preparing, confirming and sending mail |
| `Split.lua` | `/bb split`, and splitting a stack for `Stacks.lua` |
| `Stacks.lua` | the stacks for a vendor or a mail: plans, splits and checks them until they may go |
| `AutoStack.lua` | `/bb stack auto`: when to merge stacks after using a profession |
| `Button.lua` | the minimap button |
| `Commands.lua` | `/bb` |

The files share one private table, `ns`, the second value the game passes to each
file. The only globals are `BagBrAInDB`, the slash commands, the named frames and the
mail popup.

### From a command to a move

1. `Reader.lua` makes a request out of `/bb bank deposit [item] 5`, and `Commands.lua` hands
   it to `Request.save`, which checks it and saves the rule.
2. When the bank opens, `Visit.lua` runs the phases that `Bank.lua` has registered.
3. `Quota.surplus` and, for what is taken out, `Quota.search` turn the rules into tasks: which
   item, and how many at most. Right before every move, `Quota.still` tells how many are left to
   move by then.
4. `Transfer.lua` carries out the tasks and asks `Moves.lua` what has become of each move.
   That tells `Quota.lua` and `History.lua`.
5. `Visit.settle` asks `Quota.settle` about every one-time rule and removes those that are done.

The window uses `Request.lua` as well, for single items and for groups, so there is one way
into the rules: checks belong there, not into `Commands.lua`, `RuleUI.lua` or `GroupUI.lua`.
`Request.lua` prints nothing and returns the rule or the reason why there is none.
`Request.rule` makes the rule without saving it, for the preview. `Reader.lua` only reads
and does not check whether it makes sense: `Reader.item` for one item, `Reader.group` for
what follows `/bb rule add`. A single condition is made and checked by `Conditions.make`.

### Adding an action

1. An entry in `Actions.lua`: where it happens, what can be given, how many items go in
   or out, what it refuses. The rules, the numbers and the tab for groups follow from it.
2. An entry in `Request.kinds`, if there is a command for a single item. The form in the
   window and the word of the command follow from it, and where the item is looked for
   first. Only its help is written in `Commands.lua`.
3. Only for a new place: a file that registers its phases with `Visit.lua`.

`tests/test_actions.lua` checks every entry by itself.

### Adding a condition

1. An entry in `Conditions.lua`: what it looks at, how its value is read and written, whether
   it can be compared with `<` and `>`, and the choices for a menu. The command, the help and
   the text of the rules follow from it.
2. A row in `GroupUI.lua`, if it is to be in the window.
3. The table in `docs/MANUAL.md`.

Whether a rule is for one item, and for which, tells `Conditions.item`.
`tests/test_conditions.lua` checks every entry by itself.

### Saved data

Everything is in `BagBrAInDB`:

| Field | Content |
|---|---|
| `rules` | the rules for the whole account |
| `chars["Name-Realm"].rules` | the rules of this character |
| `button` | angle of the minimap button and whether it is hidden |
| `window` | where the window is |
| `autoStack` | after which professions stacks are merged by themselves |
| `chars["Name-Realm"].faction` | its faction at the last login |
| `chars["Name-Realm"].history` | what the player did by hand |
| `chars["Name-Realm"].rejected` | recommendations the player did not want |
| `chars["Name-Realm"].carried` | since when items have been carried |
| `chars["Name-Realm"].recording` | whether recording is on |
| `chars["Name-Realm"].names` | names of the items in the bank and guild bank |

### Things to know

- **A new file** goes into `BagBrAIn.toc` and into `FILES` in `Core.lua`, and puts
  something with its own name into `ns`. That is how `Core.lua` notices that it is
  missing, or that it was used before it was loaded. `tests/test_missing.lua` checks it.
- **`Rules.all()`** gives the rules of the character and the account in one list. Its
  positions are the numbers the player sees. Only `Rules.lua` reads and changes the two
  lists themselves.
- **`Icon.tga`** is the logo for the minimap button, **`Logo.tga`** the one for the window. The
  client needs an uncompressed TGA with sides that are powers of two, saved from the bottom to
  the top. A new one is found only after a restart of the game. After changing the logo:
  ```
  convert docs/logo.png -background '#0a1420' -flatten -crop 144x144+3+5 +repage \
    \( -size 144x144 xc:black -fill white -draw 'circle 71.5,71.5 71.5,0' \) \
    -alpha off -compose CopyOpacity -composite -resize 32x32 -type TrueColorAlpha \
    -flip -orient BottomLeft -compress none BagBrAIn/Icon.tga
  convert docs/logo.png -resize 128x128 -type TrueColorAlpha \
    -flip -orient BottomLeft -compress none BagBrAIn/Logo.tga
  ```
- **Everything the player can enter or press** gets a tooltip with `Widgets.help`.
  `tests/test_ui.lua` fails if one is missing.
- **A new tab** is a file that calls `UI.addTab`. `UI.lua` does not know which tabs there
  are; their order is that of the `.toc`. It tells a tab when it is opened, and twice a
  second as long as it is shown.
- **Keep the rule, not its number.** A one-time rule can be done and removed at any moment,
  and all numbers after it change. `Rules.remove`, `move` and `transfer` take the rule and
  say whether it was still there; `Rules.number` tells its number now. Only `Commands.lua`
  turns a number the player has typed into a rule.
- **Sorting is written once**, in `Sort.lua`. What differs between the bags and a guild bank
  tab, such as the waiting times, is in the table that each of them gives to `Sort.join`.
- **Four moves at once.** Each move causes several bag events, and all other addons
  react to them. More moves at the same time froze the game.
- **What is in the bank or guild bank** is looked at only by `Contents.lua`, which keeps up
  with every change while they are open. Whoever needs it later asks `Contents.of` or
  `Contents.deposited`.
- **The recorded entries** are read only in `History.lua`. `History.record` tells how often
  something was done, by one character or all, and hides which entries are too old and
  which belong together.
- **What the protection looks at** is read at one place in `Rules.lua` (`circumstances`). So
  `Rules.bags` can tell whether the rules still see the same in the bags, and
  `Rules.bagEvents` whether it is worth asking. Do not register the bag events for that again.
- **What the recommendations are made from** beside the bags is listed at one place in
  `Recommend.lua` (`choices`). If they read something new, add it there. Otherwise an old
  list is taken for the current one.
- **Opening and closing** a bank, guild bank, vendor or mailbox is noticed only by
  `Visit.lua`. Ask `Visit.at`, do not register the events again. When the player leaves, the
  order matters: first the moves get their outcome, then `History.lua` looks at what is
  left, then finished rules are removed. A job that has to end gives `Turn.join` a function
  `left`.
- **One round after the other.** The phases of a place are one round through the rules. If a rule
  comes while they run, `Visit.lua` begins another round after the last phase. So a phase
  can keep what it knows in local variables until the end of its round.
- **`Turn.lua`** is the only place that knows which jobs there are. A file that moves
  items joins with `Turn.join` and asks `Turn.mine` before it starts something, never
  while it already has its turn. Otherwise two jobs could wait for each other forever.
- **`ns.act`** has to be around everything that moves items for BagBrAIn. Without it, the
  hooks in `History.lua` would record it as a choice of the player. `Slots.move` does it.
- **The guild bank looks empty** until the server has sent the tab. Moving something
  before that could swap items. `Tabs.open` waits for it. Only `Tabs.lua` opens a tab: so it
  can tell the player's choice from ours, see `Tabs.watch`.
- **A stack for a vendor or a mail** comes from `Stacks.plan` and may go when `Stacks.ready` has
  returned true. It is split, checked and counted there, and what must not go is taken off the
  list with a word in the chat. Do not look into it before.
- **`CursorHasItem` is nil** for items picked up in the guild bank. Use
  `Slots.cursorBusy`.
- **The number left of a rule** (`rule.count`) is changed only in `Quota.lua`, and only there is
  calculated what "keep 5" or "always 20" mean for what is in the bags now. A plan is old as soon
  as it is made, so ask `Quota.still` and `Quota.refusal` right before every move.
- **When a one-time rule is done** is decided only in `Quota.lua` as well. The places report what
  they have seen (`Quota.search`), not what it means. `rule.started` lists the characters who
  have begun, because a rule for the account can be carried out by several.
- **A name is not a person.** Do not compare names of characters: `Recipients.key` is the same for
  the same one, `Recipients.reach` says whether somebody is here. A rule remembers in
  `rule.where` where its recipient was named.
- **Every move of a rule job** goes through `Moves.lua`: `Moves.start` right before it is
  sent, then `Moves.check` until there is an outcome, or `Moves.conclude` if it is known
  otherwise. Do not call `Quota.moved`, `Quota.unseen`, `History.sold` or
  `History.bankedByRule` anywhere else, or a place will treat a missing answer differently
  again.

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

`tests/helper.lua` has what the tests share: `check`, a fresh game for the tests of the
places, commands, messages, and `finish`, which waits until a visit is over. Every test
file ends with `Test.done()`.

Widgets are only stubs in the simulator: `tests/test_ui.lua` checks what the window does,
not how it looks. A widget method that the addon starts to use has to be added to the
stubs.

Passing tests do not replace trying it in the game. The end of the
[specification](SPEC.md) lists what still has to be checked there.

## Trying it in the game

Link the addon folder into the game once, instead of copying it:

```
ln -s "$PWD/BagBrAIn" "/path/to/game/Interface/AddOns/BagBrAIn"
```

After that, changed files are loaded with `/reload`, also unfinished ones. After adding a
file or changing the `.toc`, restart the game completely.

## Releases

Every feature or fix that players notice gets a release on GitHub soon after it is on
`main`; several finished together share one. Changes to documents and tests alone do not.

1. Raise `## Version` in `BagBrAIn.toc`: the second number for features, a third one for
   fixes only (`0.2.1-beta`). With `-beta` it becomes a pre-release.
2. Describe the changes for players in `CHANGELOG.md` under `## <version>`. This becomes
   the text of the release.
3. Commit as `chore: release <version>` and push.
4. `./release.sh` runs all tests and builds the package in `dist/`. `./release.sh publish`
   also makes the tag and the release. It needs `zip` and the GitHub CLI `gh`.

A published version is never changed: a mistake gets a new version.

## Commits

Messages follow [Conventional Commits](https://www.conventionalcommits.org), for
example `fix: limit sorting to four moves at the same time`. Update the specification
and the manual together with the behavior.
