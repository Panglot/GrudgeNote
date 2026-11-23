# Changelog

Paste the section for a release into the CurseForge changelog field when uploading.

## Unreleased

- Groundwork for syncing lists with guild and friends (coming in a later version). Saved marks now carry revision numbers. Nothing changes in game.
- Import with Replace no longer resets the date of players whose mark stays the same.
- Test commands for the coming sync: /gn apicheck and /gn commtest (both players need Grudge Note).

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
