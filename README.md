# RankReminder

Never fight with Rank 3 again. RankReminder outlines action buttons that still hold an old spell rank, shows when a new rank is ready at the trainer, and upranks your bars in one click.

Made for **WoW Forever** (interface `16001`). Works with Blizzard bars, EllesmereUI, Bartender4, ElvUI and Dominos.

## Features

- **Old-rank outline**: buttons holding a lower rank than the highest one in your spellbook get a red outline. It's hidden in combat.
- **Trainable marker**: a yellow **!** on spells that have a higher rank you can train at your level.
- **Uprank in one click**: swaps every old rank on your current spec's bars for the highest rank you know. If you click during combat, it waits until combat ends.
- **Downranking on purpose**: in the RankReminder window, ignore a spell everywhere or a single bar slot. Ignores are kept per spec, and you can copy them from your other spec.
- **Spellbook tab**: a small tab on the spellbook shows a count of old ranks and lists what's out of date. It works with the classic spellbook, EllesmereUI's spellbook, and Blizzard's Talents & Spellbook.
- **Extras**: notes in spell tooltips, and an optional chat message when leveling unlocks new ranks.
- **Minimap button**:
  - **Click:** open the window.
  - **Shift-click:** uprank your bars.
  - **Right-click:** open the settings.

## Install

1. Download the latest release, or this repository as a ZIP.
2. Put the folder in `World of Warcraft\_forever_\Interface\AddOns\`. The folder must be named exactly `RankReminder`.
3. Restart the game, or `/reload` if it was already running.

## Commands

| Command | What it does |
|---|---|
| `/rankreminder` or `/rreminder` | Open the RankReminder window |
| `/rankreminder update` | Uprank your bars |
| `/rankreminder rescan` | Re-read your spellbook and action buttons |
| `/rankreminder minimap` | Show or hide the minimap button |
| `/rankreminder help` | List the commands |

Display options are under *Esc → Options → AddOns → RankReminder*.

## Good to know

- Each spec has its own bars. To uprank your other spec's bars, switch to it and run the update again.
- RankReminder reads the game's action slots, not any one bar addon, which is why it works with all of them. Buttons from an addon it doesn't recognize are found by a sweep at login.
- It only draws on top of your buttons. It never touches the buttons themselves, so it can't break your bars in combat.

## Development

`tools/gen_rankdata.py` regenerates `RankData.lua` from the talentsforever.com data. `tools/test_core.lua` runs the rank logic outside the game.

## Issues

Found a bug or have an idea? Open an [issue](../../issues).

## AI disclosure

Much of this addon's code was written with the help of an AI coding assistant (Claude). It's tested in game and maintained by me, but it hasn't been audited line by line. Any destructive behavior (updating bars, buying things, etc.) is human audited prior to release. Please report anything that misbehaves.

## Credits

- Trainer rank data from [talentsforever.com](https://talentsforever.com), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). It has been reshaped into per-class rank tables. No endorsement by the source author is implied.
- Bundles LibStub, CallbackHandler-1.0, LibDataBroker-1.1 and LibDBIcon-1.0, each under its own license.

World of Warcraft is a trademark of Blizzard Entertainment. This addon is not affiliated with or endorsed by Blizzard or the WoW Forever team.

## License

This addon's own code is released into the public domain under [The Unlicense](LICENSE): use it, copy it, change it, sell it, no attribution needed.

Not covered:
- Everything in `Libs/` keeps its original license (LibStub: public domain; CallbackHandler-1.0: BSD, see its `LICENSE.txt`; LibDataBroker-1.1 and LibDBIcon-1.0: their authors' terms).
- `RankData.lua` contains data from talentsforever.com and stays under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (see Credits).
