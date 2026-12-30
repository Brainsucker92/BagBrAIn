# BagBrAIn

WoW 3.3.5a addon (Interface 30300, Lua 5.1). Read `docs/SPEC.md` before writing code.

- **Own code only.** Never open, copy or adapt the source of another bag addon,
  in particular Genie (`~/git/Genie` and the `Genie` folder in the game's
  `AddOns`). Its license forbids publishing changed versions. Work from
  `docs/SPEC.md` and the WoW API only.
- `BagBrAIn/` is the addon folder that goes into `Interface/AddOns`.
  `docs/` and `tests/` stay in the repo.
- Use only API that exists in 3.3.5a.
- Run the tests from the repo root with `lua5.1 tests/<name>.lua`.
- The simulator in `tests/wowsim.lua` models our understanding of the client.
  If the game behaves differently, fix the simulator first, then the addon.
- Make releases regularly: once a feature or fix is pushed to `main`, prepare the next
  release as in "Releases" in `docs/DEVELOPMENT.md` and offer to publish it.
