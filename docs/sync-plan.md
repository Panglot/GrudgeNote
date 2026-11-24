# Synced lists: implementation plan

Status: phases 1 and 2 **done and tested** with a second player (0.6.0-beta1). **Phase 3 tested** in 0.6.0-beta2: live marks and removals arrive immediately between two guildmates. Copies were lost at login (fixed in 0.6.0-beta3: leaving the guild must be confirmed, roster pruning only on a complete roster). Import/export (v0.4.0) is done.

## 1. Goal

See the marks of your guildmates and friends who run Grudge Note, kept up to date automatically.

- Everyone publishes **only their own personal list**. Nobody edits anyone else's list, and there is no shared list that several people write to.
- You choose which channels to sync with: **guild** and/or **friends**.
- Marks you receive show up as **shared** Toxic / Aggressive / Friendly, colored a little differently from your own.
- "Friends" means all your friends who run the addon. No groups, no invites.

Non-goals: syncing settings, editing other people's lists, any server or website outside the game.

## 2. Decisions (made 2026-11-23)

| # | Question | Decision |
|---|---|---|
| 1 | Several people marked the same player differently | **Weighted votes**: Toxic 4, Aggressive 2, Friendly 1. Highest total wins, a tie goes to the better kind. See section 7. |
| 2 | Your mark vs shared marks | **Your mark always wins** for display. |
| 3 | Relaying other people's lists | **Not at first.** Planned as a later phase (section 11). |
| 4 | Someone leaves the guild or isn't your friend anymore | Their copy is **deleted**. |
| 5 | Settings | One switch per channel ("Sync with guild", "Sync with friends") that both sends and receives, plus **"Show shared marks"** to hide received marks without turning sync off. |
| 6 | Friends | In-game friends over whispers. Battle.net friends if the API exists on WoW Forever (section 12). |
| 7 | Sync on or off by default | **Off while testing** (`/gn sync on`). **On by default** for the release, with switches in the options to turn it off. |
| 8 | When can testers see shared marks | A read-only **Shared view in the list window** comes with phase 3, so guild sync can be checked without chat output. |

## 3. Core idea: one copy per owner

Each addon stores your personal list plus a **separate copy of every peer's list**:

```
Your personal list            (only you edit it)
Copies of peers' lists:
  owner 7f3a91c2 (Thrall)  rev 42
  owner 0b44de10 (Jaina)   rev 17
```

- Every list has **one owner**, so copies never conflict and nothing needs merging.
- A **removal** is just a change to the owner's list. It reaches the copies like any other change.
- The shared marks you see are **worked out at display time** from all copies (section 7). They are never stored as a combined list.

### Owner ID, not character name

Marks are saved per account, so every character on the account publishes the same list. To avoid alts counting as several votes, and your own alts receiving your marks back:

- On first load the addon creates a random **owner ID** (8 hex characters) and keeps it in the saved data.
- Copies are keyed by owner ID. The character name is only shown in tooltips ("Thrall").
- Messages carrying your own owner ID are ignored.

The owner ID can't be verified, so someone could pretend to be someone else. The trust model is "you sync with your guild and your friends", which is fine for this addon.

## 4. Revisions (done in phase 1)

Called "revision" (`rev`) because `GrudgeNoteDB.version` is already the saved-data format number (now 3).

- Your list has a **revision number**, raised by 1 on every change (mark, change, removal, import).
- Every entry records the revision of its last change: `{ kind, at, by, rev }`. Removals stay as tombstones (`kind = nil`) with their `rev`, so "changes since rev 38" includes deletions.
- Only one local function in `Core.lua` (`Store`) writes the personal list, and it bumps the revision. `SetMark`, `MergeEntries` and `ReplaceEntries` all go through it.
- Tombstones still expire after 180 days. When one is pruned, `prunedUpTo` remembers the highest pruned `rev`.
- `ns.ChangesSince(since)` returns the changes after `since`, or the **full list** (`full = true`) when the peer has nothing yet, asks from before `prunedUpTo`, or is ahead of us (saved data was reset).
- Marks saved before revisions existed all got the same first revision (one-time migration, nothing visible).
- `ReplaceEntries` (import with Replace) no longer touches players whose mark stays the same, so they don't get a new revision.

## 5. Saved data

```lua
GrudgeNoteDB = {
  version = 3,                   -- saved-data format
  marks = { ... },               -- personal list, entries have `rev`
  sync  = {                      -- phase 1
    owner      = "7f3a91c2",     -- this install's owner ID
    rev        = 42,             -- personal list revision
    prunedUpTo = 0,
  },
  peers = {                      -- phase 3
    ["0b44de10"] = {
      name    = "Jaina-Realm",   -- last character seen, for display
      rev     = 17,
      via     = { guild = true, friend = false }, -- why we keep this copy
      seen    = <server time>,
      marks   = { ["Bob-Realm"] = "toxic", ... }, -- current marks only
    },
  },
  settings = { ..., syncGuild = false, syncFriends = true, showShared = true }, -- syncGuild: true for the release
}
```

Copies only need current marks (no tombstones, no times). A removal deletes the key from the copy. Copy keys are matched case-insensitively, like the personal list, so an owner re-marking "bob-Realm" replaces "Bob-Realm".

## 6. Protocol

### Transport (`Comm.lua`)

Transport only, knows nothing about marks:

- Prefix `GrudgeNote`, registered with `C_ChatInfo.RegisterAddonMessagePrefix`.
- `C_ChatInfo.SendAddonMessage` on `GUILD` and `WHISPER`. `BNSendGameData` for Battle.net friends if available.
- 255 bytes per message. Longer payloads are split as `<msgId>~<part>/<total>~<data>` and rebuilt on receipt, dropped if incomplete after 30 s.
- A send queue limits the rate (about 1 message per second, small bursts). Failed sends retry later.
- Field separator `~` (can't appear in names or numbers, and avoids `|`, the chat escape character).

### Messages (`Sync.lua`)

Every message starts with a protocol version: `1~<type>~...`. Unknown versions are ignored.

| Type | Payload | Meaning |
|---|---|---|
| `H` hello | `owner~rev` | "My list is at this revision." |
| `Q` query | `owner~since` | "Send me changes to your list since this revision." Whispered to the owner. |
| `C` changes | `owner~rev~entry;entry;...` | Changes since the asked revision. Entry = `code,key`, code `x` = removed. |
| `F` full | `owner~rev~entry;entry;...` | The whole list. The receiver replaces its copy. |
| `U` update | `owner~rev~entry` | One live change, sent as soon as it happens. |

An entry is about 20 bytes, so a 200-mark list is about 20 messages.

### Flows

**Logging in (guild):**

1. You send `H` to the guild.
2. Each online guildmate with sync on answers with their own `H` after a random 1 to 10 s delay, so they don't all answer at once.
3. For every `H` (yours to them, theirs to you): if the receiver's copy is older, it whispers `Q`.
4. The owner collects queries for about 3 s and answers. Several guildmates behind on the same list get one `C` on the guild channel from the oldest asked revision, instead of one whisper each.

**Logging in (friends):** the same, but `H` is whispered to each online friend (or sent over Battle.net), and answers are whispers.

**A live change:** the owner sends `U` to the guild and to online friends. A receiver whose copy is exactly one revision behind applies it. Any other gap triggers a `Q`.

**Missed messages** are caught by the next `H`. A short `H` also goes out every 15 minutes.

### Who counts as a peer

- **Guild:** the sender is in your guild roster. **Friends:** the sender is on *your* friends list (in-game or Battle.net). Messages from anyone else are ignored, so a stranger can't push marks to you.
- When a peer is no longer a guildmate or friend, its `via` flag is cleared. With no flags left, the copy is deleted.
- The guild roster and friends list load late after login. Copies are only pruned **after** the roster or list has actually loaded, so nothing is deleted by mistake.
- Turning a channel off stops sending and receiving on it, and deletes copies that only came through that channel.

## 7. What gets displayed

For a given player:

1. If **you** marked them, show your mark. Done.
2. If "Show shared marks" is off, show nothing.
3. Otherwise count votes from all peer copies (one vote per owner). Each vote counts its kind's **weight**: Toxic 4, Aggressive 2, Friendly 1. The kind with the **highest total** wins. On a **tie the better kind wins** (2 Friendly override 1 Aggressive).

| Votes | Totals (T / A / F) | Shown |
|---|---|---|
| Aggressive 1 | 0 / 2 / 0 | Shared Aggressive |
| Friendly 1, Aggressive 1 | 0 / 2 / 1 | Shared Aggressive |
| Friendly 2, Aggressive 1 | 0 / 2 / 2 | Shared Friendly (tie, better wins) |
| Friendly 3, Aggressive 2 | 0 / 4 / 3 | Shared Aggressive |
| Aggressive 2, Toxic 1 | 4 / 4 / 0 | Shared Aggressive (tie, better wins) |
| Friendly 4, Toxic 1 | 4 / 0 / 4 | Shared Friendly (tie, better wins) |
| Friendly 3, Toxic 1 | 4 / 0 / 3 | Shared Toxic |
| Toxic 1, Aggressive 1, Friendly 2 | 4 / 2 / 2 | Shared Toxic |
| Toxic 1, Aggressive 2, Friendly 3 | 4 / 4 / 3 | Shared Aggressive |

The weight is a field on each kind in `ns.STYLES` (`voteWeight`), so a new kind only needs its own weight.

The result is cached per player and refreshed when a copy changes, not worked out on every nameplate update.

## 8. Architecture

| Module | Responsibility |
|---|---|
| `Core.lua` (changed) | Personal list has revisions and one change path (phase 1). `ns.GetMark(key)` stays "your mark". A new `ns.GetDisplayMark(key)` returns `kind, isShared`. |
| `Peers.lua` (new) | Peer copies: store, apply changes, replace, prune, vote and cache results. |
| `Comm.lua` (new) | Transport (section 6). |
| `Sync.lua` (new) | The protocol and flows. Uses `Comm`, `Core` and `Peers`. |
| Display modules (changed) | `Nameplates`, `UnitFrames`, `Visuals` call `ns.GetDisplayMark` and use the shared style when `isShared`. |
| UI (changed) | Tooltip, list window, settings (section 9). |

## 9. UI

- **Shared style:** each kind gets a shared variant in `ns.STYLES` with a different color (exact colors to pick in game), likely without the pulse.
- **Tooltip:** "Shared: Toxic (Thrall, Jaina), Friendly (Sylvanas)".
- **List window:** a "Shared" tab listing players with a shared mark, its kind and the vote count.
- **Settings, new "Sharing" section:** Sync with guild, Sync with friends, Show shared marks, and a status line ("12 peers, last update 2 min ago").
- **Slash:** `/gn sync` prints status and peers. `/gn sync now` sends a hello.

## 10. Phases

Each phase ends in a release that works on its own.

| Phase | Content | Done when |
|---|---|---|
| 1 (done) | Revisions, owner ID, one change path, migration. No visible change. | Everything works as before, saved data has revisions |
| 2 | `Comm.lua`, `/gn apicheck`, `/gn commtest` | Two clients exchange a 2 KB payload intact while throttling, and the API questions in section 12 are answered |
| 3 | Guild sync: `Peers`, `Sync`, pruning, `/gn sync on/off/now`, read-only Shared view in the list window (with voting and a who-marked tooltip) | Two guildmates' copies match after changes made while one was offline, removals included |
| 4 | Display: shared styles on nameplates and frames, tooltip, settings, sync on by default | Shared marks show correctly and can be hidden |
| 5 | Friends: in-game, then Battle.net if available | Two friends see each other's marks |
| 6 | Relaying (section 11) | A player gets an offline peer's changes from someone else |

Changelog and version bump with each phase, as in the release workflow.

## 11. Later: relaying

Without relaying you only get a peer's changes while you are both online. Relaying lets anyone pass on their stored copy:

- `H` can announce other owners' revisions too, and `Q` can be answered by whoever has the highest revision of that owner's list.
- Because only the owner changes a list, the highest revision is always correct. No merging is needed.
- Copies then need to keep tombstones and per-entry revisions too, so they can answer "changes since".
- Risk: someone could relay a faked copy. Same trust model as section 3.

## 12. To verify on WoW Forever

Checked in game on 2026-11-23 with `/run print(...)`:

- **Exist:** `BNSendGameData`, `C_ChatInfo.SendAddonMessage`, `C_BattleNet.GetFriendAccountInfo`.
- **Missing:** `BNGetFriendInfo` (the old API, not needed since `C_BattleNet` exists).

So Battle.net friends are possible on paper.

`/gn apicheck` and solo `/gn commtest` on 2026-11-23:

- **Every API in the list below exists**, including the `BN_CHAT_MSG_ADDON` event. The prefix registers with result 0 (success).
- `WOW_PROJECT_ID` is 18, and all 6 Battle.net friends in WoW report project 18 too.
- Battle.net friend info gives the character name but `realmName` is nil. Not a problem for sending (it uses the game account id), but friend checks must not rely on the realm from there.
- 2 KB whisper to yourself: 9 chunks, arrived intact (with 2-byte characters) after 5.2 s.
- Burst of 30 unthrottled whispers to yourself: all 30 accepted, none refused, all arrived. The real limit for messages to other players is still unknown, so the rate stays at 5 burst + 1/s.
- **Still to test with a second person:** guild, whisper to someone else, Battle.net.

Phase 2 adds `/gn apicheck`, which prints whether each of these exists:

- `C_ChatInfo.RegisterAddonMessagePrefix`, `C_ChatInfo.SendAddonMessage` (guild, whisper)
- `BNSendGameData`, the `BN_CHAT_MSG_ADDON` event, and the Battle.net friend info functions (`C_BattleNet.GetFriendAccountInfo` or the older `BNGetFriendInfo`)
- `GetGuildRosterInfo`, `C_GuildInfo.GuildRoster`, `C_FriendList`

A function that exists can still be blocked, so `/gn commtest` then sends a real test payload to a guildmate, a whisper target and a Battle.net friend. It needs a second person (or a second account) running the addon.

Also measured with `commtest`: real rate limits, and whether messages are blocked in instances, battlegrounds or combat.

## 13. Testing

- **In game:** two players in the same guild and on each other's friends lists. Scenarios: both online, one offline while the other edits, removals, voting cases from section 7, leaving the guild, unfriending, alts on the same account, a large list (500+).
- **Outside the game:** encoding, revisions and voting are plain Lua and could be tested with a Lua 5.1 interpreter (not installed yet) and a small `tests/` folder that `release.ps1` never ships.
