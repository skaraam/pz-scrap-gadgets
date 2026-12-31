# Scrap Gadgets

![Scrap Gadgets](42/poster.png)

A mod for Project Zomboid Build 42 that adds eight improvised machines: haulers, scouts, turrets, a scooter and a rolling bomb.

This page is for developers. For players: [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3865025172), [Description](DESCRIPTION.md) and [Changelog](CHANGELOG.md).

## Run it from source

You need Project Zomboid 42.23.0 or newer.

1. Open a terminal in the folder `Zomboid/mods` in your user folder and clone the repository there:

   ```
   git clone https://github.com/skaraam/pz-scrap-gadgets.git ScrapGadgets
   ```

2. Turn the mod on in the game's mod list
3. Start a new game for testing, so that your real saves stay safe

If you also have the mod from the Steam Workshop, the game uses that copy. Unsubscribe while you work on this one.

## Where things are

| What | Where |
|---|---|
| Machines: movement, control, weapons, hauling | `42/media/lua/client/ScrapGadgets` |
| What each machine is, and the blueprints | `42/media/lua/shared/ScrapGadgets` |
| Magazines in the world | `42/media/lua/server/ScrapGadgets` |
| Items, recipes and bodies | `42/media/scripts` |
| Sandbox settings | `42/media/sandbox-options.txt` |
| Texts | `42/media/lua/shared/Translate` |
| Models and textures | `42/media/models_X`, `42/media/textures` |
| Poses and their animations | `42/media/AnimSets`, `42/media/anims_X` |

`mod.info` and the pictures for the mod list are in `42`.

## How it works

A machine is one item on the ground. While it is switched on, that item is hidden and the mod draws the machine itself, so it can move and turn smoothly.

| File | In short |
|---|---|
| `Machines.lua` | The table `SG.MACHINES`: speed, tank, modes, storage and size of each machine. Start here |
| `Main.lua` | Runs all machines, once per frame |
| `Brain.lua` | What a machine does by itself: Follow, Stay, Auto, Offense and coming back |
| `Control.lua`, `Body.lua` | Steering and riding, and the body that stays behind |
| `Motion.lua`, `Path.lua` | Smooth movement, finding a way, and opening doors |
| `Weapons.lua`, `Aim.lua` | Shooting, ammo and aiming by hand |
| `Storage.lua`, `Fetch.lua`, `Service.lua` | Cargo, hauling, and what you do by hand |
| `World.lua`, `Draw.lua` | Machines in the world, and how they are drawn |

- The game works out sight, light and the loaded map from the player's own character. So while you control a machine, your character moves along unseen and a copy of the body stays behind
- A machine's battery, gas and condition are saved in its item

## Debugging

The mod writes to `Zomboid/console.txt` in your user folder. Each line looks like this:

```
[ScrapGadgets] level=INFO event=blueprints source=magazines
```

- **Log level:** Options, Mods, Scrap Gadgets. The levels are TRACE, DEBUG, INFO, WARN and ERROR
- **Test menu:** in the same place, off by default. Right-click the ground to place machines, give things and damage machines. Right-click a machine for infinite battery, gas, ammo and condition
- In code that runs in every frame, ask `ScrapGadgets.logs("DEBUG")` before you build a message

## Use it in your mod

`ScrapGadgets.bodyPlace(player)` returns `x, y, z, away`: where the player's body is, and whether the mind is in a machine right now. Use it when your mod needs to know where the player really is.

```lua
local x, y, z, away = player:getX(), player:getY(), player:getZ(), false
if ScrapGadgets and ScrapGadgets.bodyPlace then x, y, z, away = ScrapGadgets.bodyPlace(player) end
```

## Translations

Copy the folder `42/media/lua/shared/Translate/EN`, name it after your language as the game does, and translate the texts on the right side. Keep `%1`, `%2` and `<br>` as they are. A percent sign in `IG_UI.json` is written `%%`.

## Contributing

- **Bugs:** [open an issue](https://github.com/skaraam/pz-scrap-gadgets/issues) with what you did, what happened, the game's version, your other mods, and the lines with `[ScrapGadgets]` from `console.txt`
- **Changes:** open a pull request. Keep it to one topic and say how you tried it in the game
- **Code:** everything is in the global table `ScrapGadgets`. Hook into the game's functions and don't replace whole files of the game
- **Your own work only:** no code or art copied from the game or from other mods
- Contributions are under the same license as the mod

## License

Copyright (C) 2026 skaraam

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the [GNU General Public License](LICENSE) for more details.
