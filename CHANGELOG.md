# Changelog

Paste the section for a release into the CurseForge changelog field when uploading.

## Unreleased (0.6.0-beta3 was not uploaded, its fixes ship with phase 4)

- Player tooltips show the mark: "Toxic", or "Shared Aggressive (Niko +2)" for marks from other players. Options > Sharing: Kind + who, Kind only, Full breakdown or Off.
- Options have a new Sharing section: sync with guild, show shared marks, tooltip style.
- Shared marks get their own colors: magenta Toxic, coral Aggressive, teal Friendly. Shown in the list window's Shared view (nameplates follow).
- Toxic marks glow pure red instead of purple, and Aggressive glows more orange, so the two are easy to tell apart (nameplates, target and focus frames).
- Fixed: shared lists were sometimes gone after logging in and had to be fetched again. They now stay saved, and only the changes made while you were offline are fetched.
- While testing, chat says when a shared list is removed and why (left the guild, sync turned off).

## 0.6.0-beta2 (beta, for testers)

Second test version: guild sync. Off by default, turn it on with /gn sync on. Your own lists are never changed by sync: other players' marks are kept separately.

- Guild sync: everyone with sync on shares their own list with the guild. Changes go out right away, and players who were offline catch up at login.
- List window: "Shared lists" button shows marks from guildmates' lists. Hover a player to see who marked them. When people disagree, the votes are weighted (Toxic 4, Aggressive 2, Friendly 1).
- /gn sync shows the sync status, /gn sync on | off turns it on or off, /gn sync now asks the guild for updates.
- Player names can be typed with a space ("First Second") as well as a dash.

## 0.6.0-beta1 (beta, for testers)

Test version for the coming list sync with guild and friends. Your own lists are not sent, shared or changed by this version.

- Groundwork for sync: saved marks now carry revision numbers. Nothing changes in game.
- Import with Replace no longer resets the date of players whose mark stays the same.
- Test commands (both players need this version): /gn apicheck shows what the game supports, /gn commtest guild | whisper <Name> | bnet <BattleTag> sends a test message, /gn commtest burst ... tests how many messages get through at once.

## 0.5.0

- Renamed from PlayerMarks to Grudge Note. The slash command is now /gn (or /grudge).
- Your PlayerMarks lists and settings come over automatically: the download includes a small "PlayerMarks" helper addon, and on your first login Grudge Note imports your marks and says so in chat. After that you can delete the PlayerMarks folder.
- Old PlayerMarks share strings can still be imported with /gn import.
- New mark: Toxic, one step worse than Aggressive (crimson name, purple glow, skull icon). /gn t marks your target.
- New colors: Aggressive is now orange-red with a cross icon, Friendly a pale green.
- Lists, menus and exports are ordered Toxic, Aggressive, Friendly.
- New icon: a black notebook with a red "G", shown in the addon list, the addon compartment and on the minimap button.

## 0.4.0 - first release

- Mark players as Aggressive or Friendly from the right-click menu (players only, not NPCs).
- Marked players stand out on nameplates: colored, enlarged name with a glow and a mark icon.
- Target and focus frame: tinted name bar, colored name with glow, mark icon on the portrait.
- List window from the minimap button: add players by name, remove with one click.
- Settings panel (Options > AddOns > PlayerMarks): glow intensity, size, pulse, name size, and per-feature toggles.
- Share your lists: export as text and import with Merge or Replace.
- Slash commands: /pm, /pm a, /pm f, /pm remove, /pm list, /pm config, /pm export, /pm import.
