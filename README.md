# Store Options for Farming Simulator 25

By Surfin Cowboy Modding.

**This is a beta.** Some parts have had little testing. Back up your savegame first.

## [⬇ Download here (FS25_SCG_StoreOptions.zip)](https://github.com/SurfinCowboy/FS25_StoreOptions/releases/latest/download/FS25_SCG_StoreOptions.zip)

**Use only that link.** The green "Code" button and the "Source code" files on the release page do not work as a mod.

## What it does

Store Options adds extra rows to the shop's configuration screen, for base game and mod vehicles alike. Pick them when you buy a machine, or change them later in the workshop. Which rows you see depends on the machine.

- **Engine power**: Stock up to +1500%, with the real horsepower shown for each step (8,000 hp at most).
- **Top speed**: follows the engine power by itself, or set it yourself.
- **Chassis**: Stock, Sport or Race, for more grip and steadier driving. Sport and Race come with traction control (left Alt + T).
- **Mole**: turns a tractor into a Fendt Mole, the FS22 or the FS25 one, using the values of Beretta_HD's Fendt Mole mods.
- **Custom capacity**: type the tank size you want, in liters (40000) or as a multiplier (x2.5). For trailers, tanks, combines, buckets, seeders, pallets and big bags.
- **Crop tank**: gives a tank to harvesters that don't have one.
- **Unloading speed**: follows the capacity by itself, or pick one. Tipping trailers also get an instant tip side.
- **Working speed**: type a faster or slower working speed, up to 30 mph (48 km/h).
- **Working width**: up to 100 m, and the AI helper and the game's GPS follow it.
- **Usage**: how much seed, fertilizer, lime, slurry or herbicide a machine uses, from x0.1 to x5.
- **Tool type**: turns a plow, cultivator or weeder into one of the others.
- **Ballast and weights**: tuned tractors get heavier by themselves so the power reaches the ground. You can also type the weight yourself.

**With our Flexible Contracts mod** (1.10.0.0 or newer) you can also set up the machines you borrow for a contract: capacity, crop tank, working width, working speed and usage.

The options can be **free**, or cost a realistic price. The mod asks once in each savegame, and you can change it later.

The full description of every row is in the game, on the mod's own page.

## How to install

1. Back up your savegame.
2. Download `FS25_SCG_StoreOptions.zip` with the link at the top.
3. Put the zip in your mods folder. Do not unzip it. The folder is normally `Documents\My Games\FarmingSimulator2025\mods`.
4. Start the game and tick Store Options in the mod list of your savegame.

**Had a test version?** Its file was `FS25_StoreOptions.zip` (or `FS25_DriveTune.zip`). Delete it, and tick Store Options in the mod list **before** you load your save: the game does not do that by itself after a name change. Then your vehicles and settings stay as they were. Playing and saving without it can lose them.

**To update:** replace the old zip with the new one, with the game closed.

## Settings

Press ESC, then **Settings**, **General**, and look for the Store Options rows. If you use the ModSettingsHub mod, look under its ModHub tab instead. You can switch each part of the mod on or off, choose how heavy the cargo in enlarged tanks is, and choose Free or Paid. The settings are saved with each savegame.

## Multiplayer

- Every player and the server need **the exact same zip**. Download it from the same release.
- Only the host or an admin can change the settings. Everyone gets them when they join.
- It has been played on a dedicated server with several players.

## Good to know

- Machines keep their stock look. A header set to 25 m still looks its normal size.
- **Known problem:** a tractor with the FS22 Mole can roll over in a hard turn at speed. Slow down for turns, or pick the FS25 Mole.
- Switching "Capacity & unloading" on or off reloads the vehicles you changed. The game pauses for a few seconds. Switching it off loses any cargo above a tank's stock size (the mod asks you first).
- Don't switch capacity in the middle of a Courseplay job. The reload can lose the course assigned to the vehicle.
- A very heavy load on a small, fast truck can still tip it over in a turn. Slow down, or leave its top speed at Stock.
- With a liquid lime mod installed, the amount of lime used may not match the Usage row.
- Three older mods do the same job as one of the rows: Adjustable Fill Level Advanced, Adjustable Unloading Speed and Adjust Working Speed. Store Options steps aside for them, so nothing is changed twice.
- Coming from Adjustable Fill Level Advanced or Adjustable Unloading Speed? Your vehicles keep their settings. Load your save once with Store Options added, save, then remove the old mod.
- Coming from Adjust Working Speed? Remove it from the savegame's mods. Your implements keep their settings.

## Found a problem?

Open the [Issues page](https://github.com/SurfinCowboy/FS25_StoreOptions/issues), click "New issue", and write:

1. What you did, with the vehicle and the shop row.
2. What happened, and what you expected.
3. The mod version, and whether you were in single player or multiplayer.

Please add your `log.txt` from `Documents\My Games\FarmingSimulator2025`. Copy it **before you start the game again**, because the game replaces it every time it starts. The log can show your Windows user name and your list of mods, so look through it first if that matters to you.

## Credits

- Power and gearing maths from the "FS19 torqueScale, HP and Speed calculator" by Jens Ejvinsson.
- Peak-power formula by Stegei (GIANTS).
- Idea inspired by Powertrain Upgrade by FastFarm Dad.
- Mole values from the Fendt Mole mods by Beretta_HD, used with his OK.

Store Options is a fan-made mod. It is not made or supported by GIANTS Software.

## Licence

All rights reserved. You may play the mod, put the unchanged zip on your server and show it in videos and streams. Please don't upload it anywhere else, change and re-release it, or sell it: share a link to this page instead. The details are in [LICENSE](LICENSE).

What changed in each version: [CHANGELOG.md](CHANGELOG.md)
