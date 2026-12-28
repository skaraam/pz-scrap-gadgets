![Scrap Gadgets](42/poster.png)

# Scrap Gadgets

A mod for Project Zomboid Build 42.

Build eight improvised machines from scrap. Let them work by themselves, or take control and see through their eye while your body stays behind.

| Machine | What it is |
|---|---|
| Strider | A standing scooter that you ride |
| Cassie | A slow hauler on wheels for heavy loads |
| Valo | A flying hauler for small loads |
| Envoyager | A fast scout that shows you the zombies it sees |
| Pawn | A rolling bomb. Without a bomb, it is a noisy lure |
| Peashooter | A turret that fires scrap bullets or normal ammo |
| Bastard | A Peashooter on a Cassie |
| Abby | A Peashooter on a Valo |

The blueprints are in four magazines, mostly in electronics stores. With [Project Reverse](https://github.com/skaraam/pz-project-reverse), a Time Traveler knows them from the start. It isn't required.

## Requirements

- Project Zomboid 42.23.0 or newer
- Single-player

## Install

Copy this repository into `Zomboid/mods/ScrapGadgets` in your user folder, so that the `42` folder is directly inside it. Then turn the mod on in the game.

## How to use

- Right-click a machine for its menu
- With a Control Deck, you steer any machine from far away. Backspace brings you back to your body
- Range, battery and gas use, damage and how often magazines are found are sandbox settings

## Where things are

| What | Where |
|---|---|
| Machines: movement, control, weapons, hauling | `42/media/lua/client/ScrapGadgets` |
| Machine data and blueprints | `42/media/lua/shared/ScrapGadgets` |
| Magazines in the world | `42/media/lua/server/ScrapGadgets` |
| Texts | `42/media/lua/shared/Translate` |
| Items and recipes | `42/media/scripts` |
| Models and textures | `42/media/models_X`, `42/media/textures` |
