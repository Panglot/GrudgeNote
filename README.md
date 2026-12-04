# Grudge Note

A World of Warcraft addon for the **WoW Forever** client: mark players as **Toxic**, **Aggressive** or **Friendly** and spot them at a glance. Marked players stand out on nameplates, the target and focus frames, tooltips and two "nearby" lists, with a sound alert when one comes near. Lists can be synced with your guild and friends.

## Features

- **Marks:** right-click a player (target, party, raid, friends list, chat name) and pick Toxic, Aggressive or Friendly. Or type a name in the list window.
- **Visuals:** marked players get a colored name, a glow and an icon on their nameplate, target and focus frame, and the mark in their tooltip.
- **Nearby lists:** two small windows list the enemies and allies around you, marked players first. Click a name to target that player, right-click to mark them.
- **Sound alerts** when a marked player comes near, one sound per mark, picked in the options.
- **Guild and friends sync:** everyone running Grudge Note in your guild, and mutual friends on your faction (in-game and Battle.net), share their lists. Shared marks show in their own colors and never change your own list. When several players disagree, a weighted vote decides (Toxic 4, Aggressive 2, Friendly 1).
- **Relaying:** shared lists reach you even when their owner is never online at the same time as you.
- **Export / import** lists as a text string to share with anyone.

## Requirements

- The **WoW Forever** client (`_forever_` install folder, `## Interface: 16001`). Other WoW versions (retail, Classic) are not supported.
- For the nearby lists and alerts: enemy and friendly nameplates turned on (V, Shift+V).

## Installation

Install it from [CurseForge](https://www.curseforge.com/wow/addons/grudgenote), or by hand:

1. Download the zip from CurseForge (Files tab).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`, so you get `AddOns\GrudgeNote\GrudgeNote.toc`.
3. Restart the game.

The zip also contains a small `PlayerMarks` helper addon. It only matters for players coming from PlayerMarks (the addon's old name): it lets Grudge Note import the old lists on first login. Everyone else can delete that folder.

## Usage

On first login a popup asks who to sync with (All, Guild, Friends or No one). Nothing is shared before you answer.

| Command | What it does |
| --- | --- |
| `/gn` or `/grudge` | Open the list window |
| `/gn t`, `/gn a`, `/gn f`, `/gn remove` | Mark your target Toxic, Aggressive, Friendly, or remove the mark |
| `/gn list` | Print all marks in chat |
| `/gn config` | Open the options |
| `/gn export`, `/gn import` | Share lists as text |
| `/gn sync` | Sync status. `/gn sync on \| off \| now` for the guild, `/gn sync friends on \| off` |
| `/gn nearby`, `/gn nearby allies` | Open or close the nearby lists |
| `/gn sounds` | Play every alert sound with its name |
| `/gn help` | Command list in chat |

The minimap button opens the lists (Shift-click: enemies list, Ctrl-click: allies list). The options have a "?" button with the full in-game guide.

**Limits set by the game:** in combat and in dungeons, raids and battlegrounds, player names are hidden from addons. Marks and nearby players show up again once names are readable. In combat the nearby lists stay clickable but only update after the fight.

## Development

### Setup

There is no build step. The repository is the addon folder itself, cloned straight into the game:

```text
cd "World of Warcraft\_forever_\Interface\AddOns"
git clone https://github.com/Panglot/GrudgeNote.git
```

Edit the Lua files and `/reload` in game to load the changes. A **new file** must be added to `GrudgeNote.toc` (otherwise it is neither loaded nor shipped) and needs a full game restart, not just `/reload`.

Don't install Grudge Note through the CurseForge app on the same machine: an update from the app would overwrite the working copy.

### Layout

| Path | Contents | Shipped |
| --- | --- | --- |
| `GrudgeNote.toc`, `*.lua` | The addon (the toc lists every file in load order) | yes |
| `Media/` | In-game textures (icon) | yes |
| `bundled/PlayerMarks/` | PlayerMarks migration helper, shipped as its own addon folder | yes |
| `docs/dev-notes.md` | Architecture, sync protocol, saved data, hidden test commands, WoW Forever API facts, open tests | no |
| `CHANGELOG.md` | Player-facing notes, one section per release | no |
| `art/`, `tools/` | CurseForge images and the icon generator (`python tools/make_icon.py`, needs Pillow) | no |
| `release.ps1` | Builds the release zip | no |

Start with [docs/dev-notes.md](docs/dev-notes.md) before changing sync or saved data. `/gn dev` lists the hidden test commands in game.

### Release procedure

1. **Test in game.** There is no Lua test runner: every change is checked in game first.
2. **Bump the version** in `GrudgeNote.toc` (`## Version: x.y.z`).
3. **Add a section** for that version at the top of `CHANGELOG.md`, written for players.
4. **Commit** everything. The release must match a commit.
5. **Build the zip** from this folder in PowerShell:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\release.ps1
   ```

   It writes `GrudgeNote-<version>.zip` to the Desktop and tags the commit `v<version>`. It warns (and skips the tag) if there are uncommitted changes or the tag already exists, which usually means the version wasn't bumped.

   The zip only contains each `.toc`, the files it lists and `Media/`, so nothing else in the folder (git data, docs, art, tools, this README) can end up in a release. Every addon in `bundled/<Name>/<Name>.toc` becomes its own top-level folder in the zip.

6. **Push** the commit and the tag:

   ```text
   git push origin main
   git push origin v<version>
   ```

7. **Upload to CurseForge** on [authors.curseforge.com](https://authors.curseforge.com): the zip, with the version's changelog section pasted into the changelog field.
   - **Release** for normal versions.
   - **Beta** for test builds that need only a few players: testers switch the addon to Beta in the CurseForge app, then back to Release. Beta versions use a suffix such as `0.6.0-beta1`.

## License

[MIT](LICENSE)
