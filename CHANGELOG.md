# Changelog

## 0.7-beta

- New: rules for groups can take everything that matches out of the bank. For example,
  `/bb rule add take type=Glyph` takes out all glyphs at every visit until you remove the rule. In
  the window, choose "Take out of the bank" in the tab "Group rule". The list below then shows what
  matches in the bank, as last seen there if it is closed.

This has so far been tested only in a simulator.

## 0.6-beta

- New: when you put an item from your bags into the form on the tab "Rules", the window shows at
  once what you usually do with it, or why there is no suggestion. "Use" fills the form with the
  suggestion. Nothing is saved until you press "Add rule".

This has so far been tested only in a simulator.

## 0.5-beta

- New: rules for groups can depend on how many of an item you carry, all stacks together. For
  example, `/bb rule add bank subtype=Herb count<5` puts only rests of herbs into the bank that
  are too small for milling. In the window, enter the number in "Carried from" and "to" in the
  tab "Group rule".
- Suggestions for herbs take the number in your bags into account: if you only put rests of fewer
  than five into the bank, the bank is no longer suggested for more.
- Fixed: milling with a button of another addon, such as Enchantrix, was not recorded.

The new features have so far been tested only in a simulator.

## 0.4-beta

- New: `/bb stack` merges all partial stacks in your bags, or in the open bank or guild bank
  tab, and leaves everything else where it is. Shift and right click on the minimap button
  does the same.
- New: stacks can be merged automatically after crafting, milling, prospecting or
  disenchanting. This is off by default. Switch it on in the new tab "Stacking" of the window or
  with `/bb stack auto on`.
- Every field, menu and button in the window has a tooltip that says what to enter and what it
  does.
- Suggestions no longer list items that you usually put up for auction or use in a profession.
  They are only counted in the summary.

This version has new files: exit the game completely and start it again, `/reload` is not
enough.

## 0.3-beta

- The button at the minimap and the window show the BagBrAIn logo.

## 0.2-beta

- Suggestions also learn from what you put up for auction and what you use up in a
  profession: recipes, milling, prospecting and disenchanting. Until now such items were
  almost always suggested for the bank.
- Once you have auctioned or used up an item, its earlier bank deposits no longer count.
- Fixed: milling, prospecting or disenchanting an item was recorded as keeping it.

The new recording has so far been tested only in a simulator.

## 0.1-beta

- First public version.
