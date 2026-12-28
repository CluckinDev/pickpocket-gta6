# Pickpocket

**Walk up behind someone and take their cash.**

A single-player mod for GTA VI on PC.

<!-- Screenshots go here -->

Get within arm's reach behind someone and hold the **PICKPOCKET** prompt. Your hand really goes for the pocket. From the front or the side, there is no prompt.

## Features

- It works about seven times out of ten. If it fails, they turn around, then run or fight.
- People who see you react, even if you succeed. An officer who sees you means a star.
- A victim may notice later that the money is gone.
- Each person can only be robbed once.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE). Developed with a lightly modified 0.9.5, and not tested yet with the standard version.
- Linux with **PengVIn**.

## Install

### Linux (PengVIn)

1. Download `pickpocket-1.1.3-pengvin.zip` from the **Releases** page.
2. Extract the `pickpocket` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Pickpocket in PengVIn, then restart the game.

### Windows

Not supported for now. Part of this mod is a native Linux module, and it would need a Windows version of that module.

## Settings

Settings are at the top of the scripts. The names and comments in the code are in French.

- `pickpocket/scripts/pickpocket.luau`: `CHANCE` is the success rate, `DOS` how far behind them you must be.

## Build from source

`./build.sh` compiles the small native module with any C compiler and puts the archives in `dist/`.

## Make it yours

Fork it, take it apart, fix what bothers you, or use it as the starting point for your own mod. You do not need to ask. The licence only asks that you keep the credits and share your version's source under the same terms.

## Credits

- [ViceHook](https://github.com/0x000NULL/vicehook) (MIT): how to call the game's cash transaction
- PengVIn (GPL-3.0): `pengvin_mod.h`, the mod interface
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script engine this mod runs on

Vibe-coded with Claude, tested in the game by hand.

## Licence

[GPL-3.0-or-later](LICENSE). Third-party notices are in [`licenses`](licenses).

This is an unofficial fan project, not affiliated with Rockstar Games or Take-Two Interactive. It contains no game files.
