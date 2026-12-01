# Next features: plan

Three features after 0.7.0. Sync work (friends tests, section 9 of `sync-plan.md`) stays open in parallel.

| # | Feature | Doable | Size | Target |
|---|---|---|---|---|
| 1 | Sync popup UI update | Done | Small | 0.7.1 |
| 2 | Sound when a marked player comes near | Yes, with limits (2.3) | Medium | 0.8.0 |
| 3 | "Nearby" list of marked players, click to target | Yes, with limits (3.3) | Medium | 0.9.0 |

Features 2 and 3 share one detection module (`Nearby.lua`, section 0), so 2 is built first and 3 reuses it.

## 0. Shared base: `Nearby.lua`

One module answers "which marked players are around me right now". Sound alerts and the list window only consume it, so neither knows about nameplates and new consumers (chat alert, screen flash) can be added later without touching detection.

- **Sources are pluggable** (`Nearby.RegisterSource`, same idea as `Sync.RegisterChannel`): each source reports "saw player X (unit or name)" and optionally "X is gone". First source: `NAME_PLATE_UNIT_ADDED` / `NAME_PLATE_UNIT_REMOVED` (already handled in `Nameplates.lua`, same pattern). Later sources (section 5): target, mouseover, combat log. Each seen player: `ns.KeyForUnit(unit)` (or `ns.KeyFromFullName`) then `ns.GetDisplayMark(key)`.
- Sources without a "gone" signal (mouseover, combat log) expire after a timeout (Spy uses about a minute).
- **State:** `nearby[key] = { unit, kind, isShared, since }`, plus a reverse map unit -> key for removal.
- **Events (internal bus):** `NEARBY_ADDED(key, kind, isShared)`, `NEARBY_REMOVED(key)`, `NEARBY_CHANGED` (any change, for redraws).
- **Re-evaluate** on `MARKS_CHANGED`, `PEERS_CHANGED`, `SETTINGS_CHANGED` (a player marked while visible joins the list) and `PLAYER_REGEN_ENABLED` (names that were secret in combat become readable).
- **API:** `ns.Nearby.Each(fn)` sorted worst kind first, then name; `ns.Nearby.Count()`.

## 1. Sync popup UI update

**Done in 0.7.1.** Current layout (`SyncPrompt.lua`, widgets in `Widgets.lua`):

- Only the question is visible. The explanation and where to change the answer are in the tooltip of a "?" button next to the X (`W.SquareButton` with `panel`: a small red panel button, bold label, no click or hover effects).
- X close button: keeps an earlier answer; with no answer yet it counts as "No one". The X is moved 3px left (`CLOSE_X`) so the title bar's border end doesn't show between the two buttons.
- One big "All" button (subtext "Both guild and friends"): the standard red panel button, only bigger (`W.BigButton`), with the Alliance and Horde crests (game textures) on its face. Its hover tint is an even overlay, because the template's glow smears at that size.
- Guild / Friends / No one in one row below it, each with a tooltip.
- The current choice has a gold check left of its label (`W.AddSelectedCheck`). Frame height comes from its content.

**Known limits:**

- The "?" has the panel button's thin dark inner line; the X's art (`RedButton-*` atlases) has no blank variant to match it exactly (Condense, Expand and MiniCondense all carry big symbols). An exact match would need our own `.tga`.
- Changing the layout does **not** need a new `PROMPT_VERSION`. Raising it would ask every player again, so do that only if the choices themselves change. Existing players only see the new layout through `/gn syncprompt`.

## 2. Sound when a marked player comes near

### 2.1 Behavior

- When `NEARBY_ADDED` fires, play the sound for that kind.
- "Near" = the player's nameplate appeared (nameplate range, set by the game's nameplate distance, roughly 40 to 60 yards). Real spell-range checks would need polling every frame or tick and add little, so not planned.
- **Throttle:** the same player at most once per 5 minutes (setting), and at most one sound every 3 s overall (a group of marked players arriving plays once).
- **Not on login / loading screens:** ignore plates added in the first 5 s after `PLAYER_ENTERING_WORLD`, otherwise every zone-in beeps.

### 2.2 Settings (Options, new "Alerts" section)

| Setting | Default |
|---|---|
| Sound alerts on / off | on |
| Per kind: Toxic, Aggressive, Friendly | on, on, off |
| Also for shared marks | on |
| Repeat for the same player after (minutes) | 5 |
| Sound per kind (choice from a short list of game sounds, with a "Test" button) | Toxic: alarm-like, Aggressive: softer warning |

Sounds: `PlaySound(SOUNDKIT.<id>, "Master")` from built-in game sounds first (no files to ship). Custom `.ogg` files in `Media/` via `PlaySoundFile` are possible later. The sound list lives in one table (kind -> sound key), like `ns.STYLES`, so adding a sound is one line.

### 2.3 Limits

- **Combat and instances:** names on nameplates are secret there (`ns.KeyForUnit` returns nil), so no detection and no sound. Confirmed from the existing nameplate code, not something an addon can work around. A player who was already near when combat started is picked up when combat ends, but by then the sound is usually late; skip the sound for players first seen right after combat (setting decides, default skip).
- **Nameplates must be on.** With enemy (or friendly) nameplates hidden, those players are never detected. Say so in the option's tooltip.
- **To test in game:** that `SOUNDKIT` ids exist in WoW Forever (16001), and the real nameplate distance there.

### 2.4 Files

- New `Nearby.lua` (section 0), new `Alerts.lua` (throttle, sound table, `PlaySound`).
- `Core.lua`: defaults for the new settings.
- `Options.lua`: "Alerts" section. `Help.lua`: one paragraph.
- `GrudgeNote.toc`: both files after `Nameplates.lua`.

## 3. "Nearby" list of marked players

**Assumption (to confirm):** "a list of targets with people who you have on mark" means a small window listing the marked players near you right now, so you can see and target them. If the meaning is different (for example the full list window with a target button), this section changes.

### 3.1 Behavior

- Small movable frame, hidden by default. Opened by `/gn nearby`, a minimap button right-click entry, or automatically when someone marked comes near (setting, default off).
- One row per `ns.Nearby` entry: mark icon, name in the kind's color (own vs shared style via `ns.GetStyle`), time since seen. Worst kind first.
- **Click a row: target that player.** Right-click: the normal mark menu.
- Empty state: "No marked players nearby". Option: hide the frame when empty.
- Position and open/closed saved in `GrudgeNoteDB.settings`.

### 3.2 Targeting

Targeting from an addon button needs a secure button (`SecureActionButtonTemplate`, `type = "macro"`, `macrotext = "/targetexact First Second"`). Secure attributes can't be changed in combat, so:

- A fixed pool of rows (for example 10) is created once.
- Rows are rebuilt only out of combat. In combat the list freezes (still clickable for the players it showed when combat started), and redraws after `PLAYER_REGEN_ENABLED`.

### 3.3 Limits

- Same detection limits as 2.3 (combat, instances, nameplates off).
- In combat the list can't add or remove rows (Blizzard rule for secure buttons).
- **To test in game:** `/targetexact` with "First Second" names (space in the name) in WoW Forever. Fallback: `type = "target"` with the nameplate unit token, which then also only updates out of combat.

### 3.4 Files

- New `NearbyWindow.lua` (frame, row pool, secure buttons). Reuses `Widgets.lua` and the row style of `ListWindow.lua`.
- `Slash.lua`: `/gn nearby`. `MinimapButton.lua`: menu entry. `Options.lua`: show/auto-open/hide-when-empty.

## 5. Spy-style features (candidates, not decided)

The "Spy" addon is the reference for section 3. Its feature set, from memory (not checked against its code), and how each would fit here:

| Spy feature | Fit for Grudge Note | Notes |
|---|---|---|
| Nearby list of enemy players, click to target | Section 3 | Spy targets with secure `/targetexact` buttons too, which confirms 3.2. |
| Detection from the combat log, not just nameplates | New `Nearby` source | Finds players without nameplates and at longer range. **Must check first:** whether `COMBAT_LOG_EVENT_UNFILTERED` is available to addons in WoW Forever (16001); newer clients restrict it. Add to `/gn apicheck`. |
| Alerts (sound + on-screen warning) for listed / kill-on-sight players | Section 2 | Kill on sight = our Toxic. An on-screen warning is one more `NEARBY_ADDED` consumer. |
| List **all** nearby enemies, not just marked | Scope choice | Turns the window into a general enemy tracker with marked players highlighted. Bigger change of what the addon is. |
| "Last hour" list | Small | Keep `nearby` entries after they leave, sorted by last seen. |
| Ignore list | Already have | Friendly mark can mean "never alert". |
| Win / loss stats per player | Medium | Needs kill/death detection (combat log again). |
| Last known location on the map | Medium | Store zone + coordinates when seen. Map pins are extra UI work. |
| Share sightings with guild / party | Large | New message type on the existing sync channels. Live and noisy, unlike list sync: needs its own throttle. |

Proposal: build sections 2 and 3 first, then decide which rows here to add, starting with the combat log check since several rows depend on it.

## 4. Order of work

1. Popup update (after the open question in section 1 is answered).
2. `Nearby.lua` with a hidden `/gn nearby debug` print, test detection in game (open world, then combat).
3. Alerts + options. Release 0.8.0.
4. Nearby window, test targeting with names that have a space. Release 0.9.0.
