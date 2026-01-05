# Hostage Commander (PAYDAY 2 / SuperBLT)

Tactical hostage command system: squads, formations, roles, trade policies, and optional automation.

## Status
⚠️ **Work in progress / TEST BUILD** (not a finished release).

## Requirements
- PAYDAY 2
- SuperBLT (BLT v2)

## Install
1. Download the mod.
2. Put the `HostageCommander` folder into `PAYDAY 2/mods/` so you have:
   - `PAYDAY 2/mods/HostageCommander/mod.txt`

## Default keybinds
- **H** — Open Hostage Commander menu
- **K** — Cycle Role (current interaction target)
- **L** — Cycle Squad (current interaction target)
- **P** — Cycle Trade Policy (current interaction target)

You can change these in SuperBLT keybind settings.

## Main features
### Commands
- **Follow / Stay / Release**
- **Formations**
  - Column (follow)
  - Deploy Line
  - Deploy Circle
  - Deploy Perimeter (multi-ring)
  - Deploy Column (static)
- **Safe Spot**
  - Set Safe Spot
  - Move to Safe Spot (circle/perimeter)
- **Scout / Distract**

### Squads
Assign hostages to **Squad 1 / Squad 2** and issue commands to the **active squad** (or All).

### Roles (civilian hostages)
- **Medic**: heals you when nearby.
- **Lookout**: periodically marks nearby enemies.
- **Hacker**: marks nearby cameras; in stealth tries to start tape loop when available.
- **Shield**: reduces incoming damage when shield hostages are near you.
- **Distractor**: creates distraction (stronger effect in loud via aggression alert).

### Trade policies (any hostage)
Cycle per hostage:
- **Normal**
- **Protected**
- **Priority**

This influences which hostage is chosen first when a trade happens.

## Visuals / UX
- **Role contours**: optional colored contours per role.
- **Target highlight**: optional contour highlight on current interaction target (won’t override trade highlight).
- **Target HUD**: optional small label near crosshair (Squad / Role / Trade policy).

## Host / Multiplayer notes
- Command logic is **host-only** for safety and consistency.

## Debugging / Diagnostics
If something feels wrong and you can’t describe it:
1. Open menu (**H**) → **Settings**
2. Enable **Toggle debug**
3. Reproduce the issue (try a couple commands)
4. Use **Dump diagnostics (to saves)**

It writes: `PAYDAY 2/mods/saves/hostage_commander_debug.txt`

## Disclaimer
Not affiliated with OVERKILL / Starbreeze.


