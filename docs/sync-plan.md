# Synced lists: implementation plan

Status: **planned, not started**. Import/export (v0.4.0) is done and laid the data groundwork.

## 1. Goal

Share mark lists between players running PlayerMarks, kept up to date automatically, without anyone pasting strings.

- A **guild list** that guild members see and selected ranks can edit.
- Later: **friend groups** synced with Battle.net friends (works across realms and factions).

Non-goals: syncing settings, syncing someone's *personal* list, any server or website outside the game.

## 2. Open decisions

These need an answer before phase 2. Recommended defaults in **bold**.

| # | Question | Options |
|---|---|---|
| D1 | Who can edit the guild list? | whole guild / **ranks chosen in settings (default: officers and up)** / one owner |
| D2 | Do shared marks look different from personal ones? | same look / **same look + "Shared by X" in tooltip and list window** / dimmer glow |
| D3 | Which groups? | **guild first, Battle.net friend groups second** / guild only / friends only |

## 3. What already exists

- Each mark is an entry `{ kind, at, by }`: `at` is server time (`GetServerTime`), `by` is who marked it.
- Removals are stored as **tombstones** (`kind = nil`) for 180 days, so a removal can't be undone by an older copy arriving later.
- `ns.MergeEntries` merges a list of entries with **last-write-wins** per player.
- `Share.lua` has a text encoding for entries (`code,key,at,by`).

Sync reuses all of this.

## 4. Architecture

New and changed modules, one job each:

| Module | Responsibility |
|---|---|
| `MarkStore.lua` (new) | A list of entries with get / set / merge / fingerprint. Core's current mark logic moves here, so the personal list and every shared list are the same kind of object. |
| `Core.lua` (changed) | Owns the stores: `personal` + one per shared list. `ns.GetMark(key)` checks personal first, then shared lists in priority order. |
| `Comm.lua` (new) | Transport only: prefix registration, sending (guild / party / raid / whisper / Battle.net), splitting into 255-byte chunks, rate-limited send queue, reassembly, receive dispatch. Knows nothing about marks. |
| `Sync.lua` (new) | The protocol: announcing, comparing, requesting and applying entries. Uses `Comm` and `MarkStore`. |
| `Permissions.lua` (new) | Who may write to which list (guild ranks from the roster, trusted friends). |
| UI modules (changed) | Source view in the list window, tooltips, a "Sharing" settings section. |

Saved data:

```lua
PlayerMarksDB = {
  marks  = { ... },                  -- personal list (unchanged format)
  shared = {
    ["guild:<GuildName>-<Realm>"] = { marks = { ... }, lastSync = 0 },
    ["group:<name>"]             = { marks = { ... }, members = { ... } },
  },
  sharing = { guildEnabled = true, writerRank = 1, ... },
}
```

The guild list key includes the guild name, so a character changing guilds doesn't mix lists.

## 5. Transport (`Comm.lua`)

WoW API used (names from retail; **verify on WoW Forever**, see section 11):

- `C_ChatInfo.RegisterAddonMessagePrefix("PlayerMarks")` (prefix: max 16 characters)
- `C_ChatInfo.SendAddonMessage(prefix, text, "GUILD" | "PARTY" | "RAID" | "WHISPER", target)`
- `BNSendGameData(gameAccountID, prefix, text)` for Battle.net friends
- Events `CHAT_MSG_ADDON` and `BN_CHAT_MSG_ADDON`

Rules:

- **255 bytes per message.** Longer payloads are split: `<msgId>~<part>/<total>~<data>`, reassembled on receipt, dropped if incomplete after 30 s.
- **Rate limit:** a queue sends at most about 1 message/second sustained with a small burst. The exact server limits are unknown, so this stays conservative and configurable.
- **Blocked periods:** recent clients block addon messages in some instanced content. Sends that fail or are disallowed stay queued and retry later.
- **Field separator:** `~`. It can't appear in player names, realm names or numbers, and avoids `|`, the WoW chat escape character.
- **Our own messages** come back on guild channels and are ignored.

## 6. Protocol (`Sync.lua`)

All messages start with a protocol version: `1~<type>~...`. Clients ignore versions they don't understand.

| Type | Payload | Meaning |
|---|---|---|
| `H` hello | `listId~count~fingerprint` | "I have this list in this state." Sent on login, on joining the guild channel, and every 5 minutes. |
| `D` digest | `listId~h0,h1,...,h15` | Fingerprints of 16 buckets of the list. |
| `R` request | `listId~3,7,12` | "Send me the entries of these buckets." |
| `E` entries | `listId~entry;entry;...` | Entries (chunked by `Comm`). Entry = `code,key,at,by`, code `x` = tombstone. |
| `U` update | `listId~entry` | A single live change, sent immediately when someone marks or removes. |

**Fingerprints.** Each entry hashes `key:at:kind` to a 32-bit number, and a list fingerprint is the XOR of all entry hashes. XOR doesn't depend on order and updates cheaply when one entry changes. Buckets: `hash(key) % 16`, each with its own XOR fingerprint.

**Catching up (A comes online, B is online):**

1. A sends `H` to the guild.
2. B sees a different fingerprint and replies `D` with its 16 bucket fingerprints.
3. A compares them with its own buckets and sends `R` for the buckets that differ.
4. B sends `E` with those buckets. A merges them (last-write-wins).
5. A sends `E` back for its own newer entries in those buckets, so both end up identical.

Only the differing buckets travel, so a 500-entry list with one change costs a few messages, not the whole list.

**Avoiding answer storms.** When many guild members see the same `H`, each waits a random 1 to 5 s before answering. If someone else's `D` for the same list arrives first, it doesn't send its own.

## 7. Permissions and trust (`Permissions.lua`)

- **Guild list:** an entry is accepted only if its `by` is a guild member whose rank is allowed to write (D1), checked against the guild roster (`GetGuildRosterInfo`, rank index 0 = guild master). The sender must be a guild member too.
- **Relaying** is allowed: a member can pass on entries written by others, as long as each entry's `by` is an allowed writer. This is what lets offline players catch up from anyone.
- **Friend groups:** each member keeps the group's member list. Entries are accepted only from senders and `by` values on that list.
- **Known limitation:** `by` can't be cryptographically verified. A member allowed to send could fake it. The trust model is "trust the people you let write". This is acceptable for a guild tool, and the settings text should say so.
- When a writer loses their rank or leaves, their existing entries stay. Only new changes from them are rejected.

## 8. Conflicts and edge cases

- **Same player in personal and shared list:** personal wins for display. Both are kept.
- **Clock differences:** timestamps use server time, so players' PC clocks don't matter.
- **Tombstone expiry (180 days):** a client offline longer than that could bring back a removed mark. Accepted and documented.
- **Rename / realm transfer:** treated as a different player. No special handling.
- **Leaving the guild:** that guild's list stops syncing but is kept read-only, with a button to delete it.
- **Secret values in combat:** sync doesn't need unit info, so it isn't affected. Display follows the existing rules.

## 9. UI

- **List window:** a source selector (Mine / Guild / each friend group). Shared rows show "by X". Editing controls appear only if you may write to that list.
- **Right-click menu:** for writers, "Mark for guild as Aggressive / Friendly" next to the personal entries.
- **Tooltips / target frame:** follow D2.
- **Settings, new "Sharing" section:** guild sync on/off, writer rank (dropdown from guild ranks), friend groups (create, add/remove members), "show shared marks" toggle, and a sync status line ("Guild list: 142 players, in sync, last update 2 min ago").
- **Slash:** `/pm sync` prints sync status. `/pm sync now` forces a hello.

## 10. Phases

Each phase ends in a release that works on its own.

| Phase | Content | Done when |
|---|---|---|
| 1 | `MarkStore` refactor: Core uses stores, no behavior change | Everything works as in 0.4.0, saved data unchanged |
| 2 | `Comm.lua` + `/pm commtest` (sends a large test payload to guild or a whisper target) | Two clients exchange a 2 KB payload intact while throttling |
| 3 | Guild sync: H/D/R/E/U, guild list storage, rank permissions, `/pm sync` | Two guild members' lists converge after offline changes on both sides |
| 4 | UI: source selector, "by X", Sharing settings | A guild officer manages the guild list without slash commands |
| 5 | Friend groups over Battle.net | Two Battle.net friends on different realms share a group list |

Changelog and version bump with each phase, as in the release workflow.

## 11. To verify on WoW Forever first

These are retail assumptions. Phase 2 starts with a quick in-game check of each:

- `C_ChatInfo.SendAddonMessage` / `RegisterAddonMessagePrefix` exist and work on GUILD and WHISPER.
- `BNSendGameData` and `BN_CHAT_MSG_ADDON` exist.
- Actual rate limits (how many messages before the server drops them).
- Whether addon messages are blocked in instances, battlegrounds or combat.
- `GetGuildRosterInfo` returns rank index, and roster requests (`C_GuildInfo.GuildRoster`) are available.

## 12. Testing

- **In game:** two characters in the same guild (second account or a guildmate). Scenarios: both online, one offline while the other edits, conflicting edits, removal vs. stale re-add, a non-writer trying to edit, a large list (500+).
- **Outside the game:** encoding, hashing, bucket diff and merge are plain Lua and could be tested with a Lua 5.1 interpreter (not installed yet) and a small `tests/` folder. `release.ps1` would never ship it.
