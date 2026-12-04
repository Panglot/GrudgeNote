# Developer notes

Reference for working on Grudge Note: how it's built, hidden commands, facts tested on WoW Forever, and what is still open.

## Modules

| File | Job |
|---|---|
| `Core.lua` | Personal list (`Store` is the only writer, revisions, `ns.ChangesSince`), owner ID, settings and defaults, event bus, `ns.STYLES` (each kind with a `shared` palette), `ns.GetStyle`, `ns.GetDisplayMark`, name keys (`ns.KeyForUnit`, `ns.KeyFromFullName`, `ns.ParseInputName`, `ns.DisplayName`). |
| `Comm.lua` | Transport: prefix `GrudgeNote`, GUILD / WHISPER / BNET, 255-byte chunks (never splitting a UTF-8 character), token bucket (10 burst, 2/s), retries, reassembly. |
| `Peers.lua` | Other players' list copies: apply, prune by channel, voting. Fires `PEERS_CHANGED`. |
| `Sync.lua`, `SyncGuild.lua`, `SyncFriends.lua` | Sync protocol and its two channels. |
| `SyncPrompt.lua` | One-time "who to sync with" popup (`PROMPT_VERSION` 2). |
| `Nameplates.lua`, `UnitFrames.lua`, `Tooltip.lua` | Draw marks on nameplates, target / focus frames, tooltips. |
| `Nearby.lua` | Which players are near (no UI). Fires `NEARBY_*` events. |
| `NearbyWindow.lua` | The nearby lists (one window class, two lists). |
| `Sounds.lua`, `Alerts.lua` | Sound catalog; when to play an alert. |
| `ListWindow.lua`, `Contributors.lua`, `Options.lua`, `Help.lua`, `Widgets.lua`, `Visuals.lua` | UI. `Contributors.lua`: who shares a list with you, checkboxes to exclude owners. `Options.lua` is data driven (`SECTIONS`). |
| `Debug.lua`, `CommTest.lua` | Hidden test commands. |

## Hidden commands

Not in the in-game help for players. `/gn dev` prints this list in game.

| Command | Purpose |
|---|---|
| `/gn dev` | This list |
| `/gn debug` | Unit, name key, own and displayed mark, nameplate parts (for your target) |
| `/gn apicheck` | API availability, name formats, Battle.net friends in WoW |
| `/gn commtest guild \| whisper <name> \| bnet <BattleTag or character>` | 2 KB test message. Receivers answer silently. |
| `/gn commtest burst ...`, `/gn commtest stats` | Rate-limit test, queue counters |
| `/gn syncprompt` | Show the sync popup |
| `/gn previewshared` | Draw your own marks with the shared colors (color tuning) |
| `/gn nearby debug` | Print nearby events (entered, returned, left, removed) in chat |
| `/gn nearby dump` | Print who is in the nearby lists now |
| `/gn nearby testenemies` | Same-faction players count as enemies, to test the enemy list in a city (until /reload) |
| `/gn sounds find <text> [n]` | Play every game sound whose SOUNDKIT name contains <text>, from number n |
| `/gn sounds names <text>` | List those names without playing |
| `/gn sounds <NAME or id>` | Play one game sound |

`/gn sync` (status), `/gn sounds` (the alert catalog) and `/gn nearby [allies]` are in the player help.

## Sync (0.6.0 guild, 0.7.0 friends, 0.10.0 relaying)

### Model and rules

- Every player publishes **only their own list**. Received lists are kept as **separate copies, one per owner**, never merged into the personal list or each other.
- **Owner = install:** a random 8-hex ID per account (`sync.owner`), so alts count once and never get their own list back.
- **Exclusion:** the player can untick an owner in the Contributors window (`excluded[owner] = true`). Their copy keeps syncing and is still passed on (exclusion is the player's own view, not a sharing rule); it just doesn't vote. Keyed by owner, so it covers all their characters and survives the copy being deleted.
- **Display:** your own mark wins, otherwise the **weighted vote** of all non-excluded copies: Toxic 4, Aggressive 2, Friendly 1 (`voteWeight`), highest total wins, a tie goes to the friendlier kind.
- **Trust:** owner IDs and names can't be verified; the boundary is "your guild and your mutual friends". Faked lists (also relayed ones) are an accepted risk for a friend-circle addon: the only safeguard is that the owner's own list replaces any copy as soon as they are online. Revisit if the addon spreads beyond that.
- **Nothing is sent or accepted** before the sync popup is answered.
- **Copies are deleted** when their owner leaves your guild, is no longer your friend (character or BattleTag), or that channel's sync is turned off, with one chat line giving the reason. Safety: "you left the guild" must still hold after 10 s (`IsInGuild()` flickers on loading); members are only judged gone on a complete roster / friend list.
- **Friends:** mutual only, same faction only (unknown faction is skipped), online only. No duplicates: a guildmate heard on the guild in the last 31 min gets the guild channel only, a friend on both lists gets Battle.net only.

### Protocol (`Sync.lua`, Comm tag `S1` guild, `F1` friends)

| Message | Payload | Meaning |
|---|---|---|
| `H` | `owner~rev~ask~taghash` | Hello: my list is at `rev`. `ask = 1`: answer with your hello. `taghash` (friends only): hash of my BattleTag. |
| `Q` | `owner~since` | Query, whispered to the owner: your changes since `since`. |
| `C` | `owner~rev~since~full~entries` | Changes since `since` (`full = 1`: whole list, replace the copy). |
| `U` | `owner~rev~entry` | One live change, applied only if the copy is at `rev - 1`. |
| `L` | `me~ask~offers` | Offer: copies I can pass on, `owner,rev,name,taghash;...`. `ask = 1`: answer with your offer. |
| `P` | `owner` | Pull, sent to a holder: send me your copy of `owner`. |
| `R` | `owner~rev~entries` | Relayed copy: the holder's whole copy at `rev`. Only taken if we pulled it on that channel. |

Entries: `code,key;code,key`, code from `ns.STYLES`, `x` = removed. Versions before 0.10.0 ignore `L`, `P`, `R` and the hello's `taghash`.

- **Channels** (`Sync.RegisterChannel`, interface in the `Sync.lua` header) each have their own Comm tag and decide who is accepted.
- **Login:** hello with `ask = 1` after 8 s on the guild, 23 s on friends. Members answer after a random 1 to 10 s. The guild hello also waits for the guild roster (whispered answers are only accepted from guildmates on it), at most 30 s after login. A guild whisper rejected before the roster loaded sends one more hello with `ask = 1` once it has.
- **Different revision in a hello:** whisper `Q` (at most every 15 s per owner). The owner collects queries for 3 s, then answers from the oldest revision asked. `ns.ChangesSince` sends the full list when changes can't be trusted (nothing yet, pruned tombstones, asker ahead).
- **Mark change:** `U` on every channel at once; bulk changes (import) send a hello. **Every 15 min:** a quiet hello.
- **Relaying:** lists reach players who are never online with their owner. Every hello with `ask = 1` also sends an offer `L` with `ask = 1`; members answer with their offer (random 1 to 10 s). For each list where an offer is newer than our copy, the best offer (newest; on a tie the guild's) is pulled with `P` from that holder 15 s later, unless our copy caught up meanwhile (the owner is online and sent it). `R` is a full copy, so removals pass on without tombstones in copies. Relayed copies keep the owner's name and get `relayed = true` (shown by `/gn sync`); the owner's own `C` / `U` clear it.
- **Relay rules** (decided 2026-12-04): a copy is passed on only through the channel it came through, to members who could have had it from the owner. Guild: copies with `via.guild`, taken only for owners on our roster. Friends: copies with `via.friends`, never to the guild; a guildmate heard on the guild gets only copies without `via.guild` (guild wins). The receiver decides: it takes a copy only if the owner is on its own friends list, by name for character friends or by BattleTag hash for Battle.net friends (offline friends have no character to match). Owners send their own tag hash in friends hellos and holders keep it (`copy.tagHash`), so the hash travels however the holder knows the owner. Known gap: someone who removed us but whom we still list still gets our list through mutual friends. The hash hides the tag from non-friends but is not cryptographic.
- **Friends transport:** character friends by addon whisper, Battle.net friends in WoW by `BNSendGameData`. Battle.net IDs change per session, so copies store the BattleTag (`copy.btag`, `"?"` when the friend has none: never pruned for removal). "No player named ..." is hidden for names whispered in the last 15 s. 30 s after login the character friend list counts as loaded even without `FRIENDLIST_UPDATE`.

### Saved data

```lua
GrudgeNoteDB = {
  version = 3,
  marks = { ["First-Second"] = { kind, at, by, rev } },  -- kind nil = tombstone (kept 180 days)
  sync  = { owner = "02a6e762", rev = 42, prunedUpTo = 0 },
  peers = { [owner] = { name, rev, via = { guild = true, friends = true }, seen, btag, relayed, tagHash,
                        marks = { [lower key] = { key, kind } } } },
  excluded = { [owner] = true }, -- owners whose copies don't count in shared marks
  syncPrompt = 2,           -- popup version answered, 0 = not asked
  settings = { ... },       -- only values the player changed; see Settings below
  settingsVersion = 1,      -- how many SETTINGS_MIGRATIONS (Core.lua) have run
  minimap = { angle },
  nearbyWindows = { [id] = { point, x, y, w, h } },
}
```

### Settings

- **Changed values only:** `settings` stores what differs from the defaults (Core.lua `ns.DEFAULTS.settings`, plus the alert slots added in Alerts.lua). Reads fall through to the defaults via a metatable, so changing a default reaches everyone who never touched it. Values equal to a default are dropped on load, on `ns.SetSetting` and at logout. Don't `pairs()` over `ns.db.settings`.
- **Migrations:** when a default changes and old saved files may hold the old default as if chosen (0.8.0 and earlier stored all defaults), add a step to the end of `SETTINGS_MIGRATIONS`. Steps run once each, in order; never edit or remove a released one.
- **Options layout** (Options.lua `SECTIONS`): controls are grouped by type in `CONTROL_ORDER`; a section can set its own `order`, or `flow = true` to place items in listed order, two per row.

## Nearby lists and alerts (0.8.0)

- **Sources:** nameplates + target, rescanned every second, pluggable with `Nearby.RegisterSource`. Mouseover, combat log and stealth alerts were left out on purpose.
- **Fading:** players out of sight stay listed, dimmed, for `nearbyFadeTime` (60 s). An alert plays only for a player new to the list, so camera turns don't re-alert. Alerts: 2 s minimum gap (arrivals in between fold into the worst kind's sound), 5 s quiet after loading screens, optional Toxic repeat.
- **Lists:** both identical, filtered by side and show ticks (`nearby_<list>_<kind>`). Visibility: `Open` + `Hide when empty`, 10 s grace after opening, never hides under the mouse.
- **Combat freeze:** rows are secure buttons (`/targetexact`), which can't change target, show, hide or move in combat. In combat rows keep their players and only repaint; the rest waits for `PLAYER_REGEN_ENABLED`.
- **Sounds:** catalog by SOUNDKIT name (missing names skipped). "More game sounds" is a live, filtered list of the client's SOUNDKIT table; `Sounds.MORE.exclude` drops loops, garrison menu sounds and sounds that play nothing.

## WoW Forever facts (tested in game)

- **Client:** Interface 16001, `WOW_PROJECT_ID` 18. Modern client on the vanilla world.
- **Names:** no realms. Characters are "First Second"; keys are "First-Second". `UnitFullName` returns both parts separately; addon senders, guild roster and Battle.net `characterName` give "First Second" (`realmName` nil). `GetNormalizedRealmName()` is empty.
- **Secret values:** in combat and instances unit names are secret (`issecretvalue`); `ns.KeyForUnit` returns nil then.
- **Combat log:** closed to addons (no payload).
- **Nameplates:** `nameplateMaxDistance` is 45. Turning the camera away removes a player's nameplate, turning back adds it again.
- **Sound:** `C_Sound.PlaySound(id, channel, false, false, nil, volume)` works, `volume` 0 to 1. Silent kits: `UI_71_SOCIAL_QUEUEING_TOAST`, the behavioral notification warning.
- **APIs present:** `C_ChatInfo` addon messages, `BNSendGameData` / `BN_CHAT_MSG_ADDON`, `C_BattleNet`, `C_FriendList`, `MenuUtil.CreateContextMenu` (checkboxes, radios, submenus, `MenuResponse.Refresh`).
- **Rate:** 30 unthrottled whispers to another player all arrived. Our limit: 10 burst + 2/s.

## Open

**Tests:**

- **Friends sync** (with a friend outside your guild): Battle.net-only and character-only friends each sync a mark within seconds; one-sided friendship syncs nothing; offline catch-up after about 10 s; removing the friend deletes the copy with a chat line; no "No player named" after a friend logs out.
- **Voting** with several players marking the same people.
- **Relaying** (0.10.0, tested only in a multi-client simulation): A marks and logs out, B (online with A) stays, C logs in: C gets A's list, `/gn sync` shows it as relayed with A's name; when A logs in again the copy is no longer relayed. Same with friends, including a Battle.net friend of A who is offline-only for B.
- **Large guilds:** only tested with 2 players. Watch for queue backlogs and missing lists (`/gn sync`).
- **Nearby, combat:** rows clickable during a fight, players arriving mid-combat added after it ("paused in combat" seen).
- **Nearby, target range:** how far a targeted player counts as near (`UnitIsVisible`).

**Ideas:**

- **Names with a space** ("First Second") in the list window and chat, like the nearby lists already do.

**Release goal:** 1.0 once sync has run for a few weeks with more players without data problems.
