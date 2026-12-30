# Pickpocket

**Walk up behind someone and take their cash.**

A single-player mod for GTA VI on PC.

![Pickpocket](media/prompt.jpg)

![The cash](media/cash.jpg)

Get within arm's reach behind someone and hold the **PICKPOCKET** prompt. Your hand really goes for the pocket. From the front or the side, there is no prompt.

## Features

- It works about seven times out of ten. If it fails, they turn around, then run or fight.
- People who see you react, even if you succeed. An officer who sees you means a star.
- A victim may notice later that the money is gone.
- Each person can only be robbed once.

## New in 1.2.0

- A version made of scripts only, for Windows.
- The script no longer adds cash directly when the native module does not answer.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE). Developed with a lightly modified 0.9.5, and not tested yet with the standard version.
- Linux with **PengVIn**. For Windows, see below.

## Install

### Linux (PengVIn)

1. Download `pickpocket-1.2.0-pengvin.zip` from the **Releases** page.
2. Extract the `pickpocket` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Pickpocket in PengVIn, then restart the game.

### Windows

**Experimental: not tested yet.** Without the Linux module, the stolen cash drops at your feet as the game's own banknotes, and you pick it up.

1. Download `pickpocket-1.2.0-vise-scripts.zip` from the **Releases** page.
2. Extract it into the folder that already holds VISE's `scripts` folder, and let the folders merge.

If you try it, please open an issue to say how it went.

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
