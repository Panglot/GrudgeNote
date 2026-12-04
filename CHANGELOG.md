# Changelog

Paste the section for a release into the CurseForge changelog field when uploading.

## 0.11.0

- **Exclude a player's list.** The shared lists have a new "Contributors" button: it shows everyone whose list is in your shared marks, with how many Toxic, Aggressive and Friendly marks each has (most marks first). Untick a player and their marks no longer count in your shared lists, nameplates, tooltips and alerts. Their list keeps syncing, so ticking them again brings their marks straight back. Exclusions are per player (all their characters), only affect you, and stay if that player leaves and comes back.

## 0.10.2

- Mark lists show the most recently marked players first, instead of alphabetically. Changing a player's mark moves them to the top of their new list. Shared marks sort by when you received them; shared marks from before this version sit at the bottom until their owner's list is sent again.

## 0.10.1

- Nearby lists show the most recently seen players first, instead of alphabetically. Marked players still come first (toxic, aggressive, friendly), and players in sight still come before ones fading out.

## 0.10.0

- **Relaying:** shared lists now reach you even when their owner is never online at the same time as you. Players pass on the lists they have: guild lists only within the guild, friends' lists only to people who are friends with that list's owner. As soon as the owner is online, their own list replaces any passed-on copy. Needs 0.10.0 on both sides; older versions keep syncing as before.
- **Clearer import.** Before you click, the import window shows what Merge will do ("3 new, 9 already on your list"). After Merge or Replace the result stays in the window, not only in chat, and the buttons wait for new text, so the same string isn't imported twice by accident.
- If part of an import string can't be read, the window says the text was probably cut off. WoW chat cuts long messages: share export strings on Discord or similar.
- The export text is selected again whenever you click it, so Ctrl+C always copies all of it.
- No size limit on pasted import strings.
- Guild sync waits for the guild roster before asking guildmates for their lists. Before, answers arriving while the roster was still loading were ignored, and shared lists could stay empty until the next check 15 minutes later.
- An empty "Shared lists" view explains when lists arrive (when guildmates or friends with Grudge Note are online with you, up to a minute after login), or says that sync is off.

## 0.9.0

- **List styles** for the nearby lists: Transparent (new default: title bar and rows only, no background behind the rows), Minimalist (the old look) and WoW (gold border like the game's windows). Pick one in Options > Nearby lists or from Style in the list's right-click menu.
- Sound alerts for Friendly players (enemies and allies) are now off by default, also for existing installs. Turn them back on in Options > Sound alerts.
- The glow pulses slower by default (0.25 per second instead of 0.75), also for existing installs that kept the old default.
- **Tidier options.** General settings moved to the top, choices are dropdowns instead of rows of radio buttons, and related checkboxes are grouped under small headings (Enemies list / Allies list / Display, and General / Sounds in Sound alerts). Wider sound buttons fit long sound names.
- **Defaults button** at the top right of the options, like the game's own: resets all settings after a confirm. Marks and lists are not affected. It replaces the "Reset to defaults" button at the bottom. The "How to use" guide is now the "?" button next to it.
- "Lock position and size" for the nearby lists is now only in a list's right-click menu. The "Open lists" button left the options (use /gn, the minimap button or the addon compartment).
- Settings you never changed now follow the addon's defaults, so improved defaults in future versions reach you automatically. Settings you changed are kept.

## 0.8.0

- **Nearby lists.** Two small lists show the enemies and allies around you. Marked players have their icon and glow and come first. Each row shows level, class color and guild (each can be turned off).
- **Click a name to target** that player, right-click to mark them. Scroll over a list to see more, drag its corner to resize, drag the title bar to move it.
- **Choose who each list shows:** right-click its title bar for Show unmarked, Show marked as Toxic / Aggressive / Friendly, Hide when empty, Lock, and Reset size and position.
- **Hide when empty:** an open list hides while nobody is in it and comes back by itself. Turn the lists on or off in the options, with Shift-click (enemies) / Ctrl-click (allies) on the minimap button, or /gn nearby and /gn nearby allies.
- **Sound alerts** when a marked player comes near: one sound per mark for enemies and one for allies, all on by default. Pick each sound in Options > Sound alerts (with a Test button), set the volume, and optionally repeat the alert while a Toxic player stays near.
- Players out of sight stay in the lists, dimmed, for 60 seconds (adjustable). Turning the camera away also hides players from the game, so this keeps the lists calm and stops repeated alerts.
- Players are found through their nameplates and your target, so keep enemy and friendly nameplates on (V, Shift+V). In combat and in instances the game hides names from addons: players who come near then are added after combat. In combat the lists pause (a game rule for buttons that target) and update when it ends.
- /gn sounds plays every alert sound with its name in chat.

## 0.7.1

- **New look for the sync popup.** One big "All" button (guild and friends) with the Alliance and Horde crests, and Guild / Friends / No one in a row below it, each with a tooltip.
- The explanation moved into a "?" button next to the close button: hover it to read what syncing does and where to change it.
- The popup can now be closed with X. If you already chose, your choice stays; if not, closing means "No one".
- When shown again (/gn syncprompt), your current choice has a check mark.

## 0.7.0

- **Friends sync.** Share your marks with in-game and Battle.net friends who use Grudge Note, the same way as with your guild. Only friends who have you on their list too, and only on your faction. A friend who is also in your guild is synced once, through the guild.
- **Who to sync with** is asked once more, now that friends sync works. Sync pauses until you answer.
- Options > Sharing has a new "Sync with friends" switch. /gn sync friends on | off.
- A friend's shared list is removed when they are no longer on your friends list.

## 0.6.0

- **Guild sync.** Share your marks with guildmates who use Grudge Note and see theirs. Changes arrive within seconds, and if you were offline you catch up a few seconds after logging in. Your own lists are never changed by others.
- **Who to sync with.** After installing or updating, a popup asks: Guild, Friends, Guild + friends or No one. Nothing is shared before you answer, and you can change it any time in Options > Sharing. Friends sync comes in a later version: if you pick it now, it starts working then.
- **Shared marks** have their own colors (magenta Toxic, coral Aggressive, teal Friendly) and show on nameplates, the target and focus frames, tooltips, and in the list window under "Shared lists". Hover a name there to see who marked it. Your own mark always wins over shared ones.
- **Weighted votes.** When several players mark the same person differently, Toxic counts 4, Aggressive 2 and Friendly 1. The highest total wins, and a tie goes to the friendlier mark.
- **Tooltips** show the mark, for example "Toxic" or "Shared Aggressive (Niko +2)". Options > Sharing: Kind + who, Kind only, Full breakdown or Off.
- **New options:** a Sharing section (sync with guild, show shared marks, tooltip style) and a switch for the chat message when you mark someone.
- **How to use:** the explanation moved from the options into its own window (button next to the title in the options).
- Toxic now glows pure red and Aggressive more orange, so the two are easy to tell apart.
- Player names can be typed with a space ("First Second") as well as with a dash.
- /gn sync shows the sync status. /gn sync on | off | now.
- Import with Replace no longer resets the date of players whose mark stays the same.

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
