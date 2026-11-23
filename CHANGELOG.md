# Changelog

Paste the section for a release into the CurseForge changelog field when uploading.

## Unreleased

- Renamed from PlayerMarks to Death Note. The slash command is now /dn (or /deathnote).
- Moving your lists from PlayerMarks: before updating, type /pm export in the old addon and copy the text. Then install Death Note, delete the old PlayerMarks folder, type /dn import and paste. Old PlayerMarks strings import fine.
- New mark: Toxic, one step worse than Aggressive (crimson name, purple glow, skull icon). /dn t marks your target.
- New colors: Aggressive is now orange-red with a cross icon, Friendly a pale green.
- Lists, menus and exports are ordered Toxic, Aggressive, Friendly.

## 0.4.0 - first release

- Mark players as Aggressive or Friendly from the right-click menu (players only, not NPCs).
- Marked players stand out on nameplates: colored, enlarged name with a glow and a mark icon.
- Target and focus frame: tinted name bar, colored name with glow, mark icon on the portrait.
- List window from the minimap button: add players by name, remove with one click.
- Settings panel (Options > AddOns > PlayerMarks): glow intensity, size, pulse, name size, and per-feature toggles.
- Share your lists: export as text and import with Merge or Replace.
- Slash commands: /pm, /pm a, /pm f, /pm remove, /pm list, /pm config, /pm export, /pm import.
