# Sync: how it works and what's next

**Released:** 0.6.0 guild sync, 0.7.0 friends sync (section 9; friends outside the guild, character friends and pruning still to be tested in game). 1.0 once guild and friends sync have run for a few weeks with more players without data problems.

## 1. Model

- Every player publishes **only their own personal list**. Nobody edits anyone else's list.
- Received lists are stored as **separate copies, one per owner**. They never touch the personal list and are never merged with each other.
- **Owner = install, not character:** a random 8-hex owner ID per account (`GrudgeNoteDB.sync.owner`), so alts count once and never receive their own list back.
- What a player sees is worked out at display time: **your own mark wins**, otherwise the **weighted vote** of all copies.
- Trust model: owner IDs and names can't be verified. "You sync with your guild and your mutual friends" is the trust boundary.

## 2. Rules

| Topic | Rule |
|---|---|
| Voting | Each copy votes once. Weights: Toxic 4, Aggressive 2, Friendly 1 (`voteWeight` in `ns.STYLES`). Highest total wins, a tie goes to the better (friendlier) kind. |
| Own vs shared | Your own mark always wins for display. The tooltip's "Full breakdown" mode shows both. |
| Leaving | A copy loses a channel when its owner's character is no longer in your guild (or you left it), when its owner is no longer your friend (character or BattleTag), or when that channel's sync is turned off. A copy with no channel left is deleted. Each deletion prints one chat line with the reason. |
| Safety | "You left the guild" must still be true after 10 s (IsInGuild() flickers during loading and logout). Guildmates are only judged gone on a roster that lists every member, friends only on friend lists that loaded completely (Battle.net connected, every BattleTag known). |
| Relaying | Not done: you only get a list from its owner, while both are online (section 10). |
| Before the popup | Nothing is sent or accepted until the sync popup has been answered. |
| Friends | Mutual only (we accept only people on our own friends list), same faction only (unknown faction = skipped), online only. No duplicates: a guildmate we heard from on the guild in the last 31 min gets the guild channel only, a friend on both lists gets Battle.net only. A guildmate with guild sync off still syncs as a friend. |

## 3. Modules

| File | Job |
|---|---|
| `Core.lua` | Personal list, revisions (`Store` is the only writer, `ns.ChangesSince`), owner ID, settings, `ns.STYLES` with each kind's `shared` palette, `ns.GetStyle(kind, isShared)`, `ns.GetDisplayMark(key)`, name keys (`ns.KeyFromFullName`, `ns.ParseInputName`). |
| `Comm.lua` | Transport only: prefix `GrudgeNote`, GUILD / WHISPER / BNET, 255-byte chunks that never split a UTF-8 character, token-bucket queue (10 burst, 2/s), retries, reassembly. `Comm.Send(dist, target, tag, body)`, `Comm.Register(tag, handler)`. |
| `Peers.lua` | Copies: apply changes or full lists, prune by channel, voting, cached shared index. Fires `PEERS_CHANGED`. |
| `Sync.lua` | Protocol (H/Q/C/U, collected replies, triggers, `/gn sync`) and the channel interface. |
| `SyncGuild.lua` | Guild channel: roster, who is accepted, guild broadcast, prune on leaving. |
| `SyncFriends.lua` | Friends channel: character and Battle.net friend lists, one message per online friend, hides the offline-whisper error, prune by name or BattleTag. |
| `SyncPrompt.lua` | One-time popup: Guild / Friends / Guild + friends / No one. `PROMPT_VERSION` (2: re-asked when friends sync shipped). |
| `Nameplates.lua`, `UnitFrames.lua` | Draw `ns.GetDisplayMark` with `ns.GetStyle`. |
| `Tooltip.lua` | Tooltip line, modes `who` (default), `kind`, `full`, `off`. |
| `ListWindow.lua` | "My lists" / "Shared lists" views. Shared view is read-only with a who-marked tooltip. |
| `Options.lua`, `Help.lua` | Sharing section; "How to use" window holds the long explanation. |
| `CommTest.lua` | Hidden test commands (section 8). |

## 4. Saved data

```lua
GrudgeNoteDB = {
  version = 3,                    -- saved-data format
  marks = { ["First-Second"] = { kind, at, by, rev } },  -- kind nil = tombstone (kept 180 days)
  sync  = { owner = "02a6e762", rev = 42, prunedUpTo = 0 },
  peers = { [owner] = { name, rev, via = { guild = true, friends = true }, seen, btag,
                        marks = { [lower key] = { key, kind } } } },
  syncPrompt = 1,                 -- popup version answered, 0 = not asked yet
  settings = { syncGuild = true, syncFriends = true, showShared = true, tooltipMode = "who",
               announceMarks = true, previewSharedColors = false, ... },
}
```

## 5. Protocol (`Sync.lua`, Comm tag `S1` guild, `F1` friends)

| Message | Payload | Meaning |
|---|---|---|
| `H` | `owner~rev~ask` | Hello: my list is at `rev`. `ask = 1`: please answer with your own hello. |
| `Q` | `owner~since` | Query, whispered to the owner: your changes since `since`. |
| `C` | `owner~rev~since~full~entries` | Changes since `since` (`full = 1`: the whole list, replace the copy). |
| `U` | `owner~rev~entry` | One live change, applied only if the copy is at `rev - 1`. |

Entries: `code,key;code,key`, code from `ns.STYLES`, `x` = removed.

- **Channels** decide who gets what (`Sync.RegisterChannel`, interface in the `Sync.lua` header). Each channel has its own Comm tag, so a message is handled only by the channel it was sent on, and only if that channel accepts the sender. `Sync.Heard(ch, key)`: the sender's last accepted message on a channel was under 31 min ago.
- **Login:** hello with `ask = 1` after 8 s on the guild, 23 s on friends (after the guild answers arrived, so guildmates are known). Members answer with their hello after a random 1 to 10 s: a reply to the one asker, or one broadcast if several asked (guild only).
- **Any hello with a different revision** than our copy: whisper `Q`. Retries for the same owner at most every 15 s.
- **Owner answers queries** per channel after collecting them for 3 s, from the oldest revision asked: a reply for one asker, one broadcast for several on the guild, one reply each on friends. `ns.ChangesSince` returns the full list when needed (nothing yet, pruned tombstones, or the asker is ahead).
- **Mark change:** `U` on every channel immediately. Bulk changes (import) send a hello instead.
- **Every 15 minutes:** a quiet hello to catch anything missed.
- **Guild accepts:** the guild channel, and whispers from roster members only. Messages with our own owner ID are ignored.

## 6. Display

- `ns.GetDisplayMark(key)` returns `kind, isShared`: own mark first, then the shared vote result if "Show shared marks" is on.
- `ns.GetStyle(kind, isShared)`: the kind's `shared` table overrides any field (colors, `glowWeight`). Shared colors: magenta Toxic, coral Aggressive, teal Friendly.
- Glow is additive (the glow texture's black background only vanishes in ADD mode), so color depth comes from saturation, not darkness.

## 7. Settings and popup

- Options > Sharing: tooltip mode, Sync with guild, Sync with friends, Show shared marks. `/gn sync on | off` (guild), `/gn sync friends on | off`. General: chat message when you mark someone.
- The popup appears 5 s after login (never in combat) until answered, once per account. Raise `PROMPT_VERSION` to ask everyone again.

## 8. Hidden commands (never documented for users)

| Command | Purpose |
|---|---|
| `/gn apicheck` | API availability, name formats, Battle.net friends in WoW |
| `/gn commtest guild \| whisper <name> \| bnet <BattleTag or character>` | 2 KB test message. Receivers answer silently, only the sender sees results. |
| `/gn commtest burst ...`, `/gn commtest stats` | Rate-limit test, queue counters |
| `/gn syncprompt` | Show the sync popup |
| `/gn previewshared` | Draw your own marks with the shared colors (color tuning) |
| `/gn debug` | Unit, name key, own and displayed mark, nameplate parts |

## 9. Friends sync (0.7.0)

Same lists with friends outside the guild: in-game friends by addon whisper, Battle.net friends in WoW Forever by `BNSendGameData` (round trip confirmed with `/gn commtest bnet`).

- **Members:** `C_FriendList` (whisper target "First-Second"; faction from the friend's GUID: `C_PlayerInfo.GetRace`, else the race from `GetPlayerInfoByGUID`, mapped through `C_CreatureInfo`) and Battle.net friends with `clientProgram == BNET_CLIENT_WOW`, the same `wowProjectID` and the same `factionName`. Battle.net messages arrive with a game account ID, mapped to the character key through the friend list.
- **Sending:** hellos and live changes go to each online friend individually, minus anyone already covered (guildmates heard on the guild lately, character friends who are also Battle.net friends in game). Replies go back the way the message came.
- **Offline whispers:** the online flag can lag after a logout, so "No player named ... is currently playing" is hidden for names we addon-whispered in the last 15 s.
- **Identity:** Battle.net IDs change every session, so copies store the BattleTag (`copy.btag`). Pruning keeps a friends copy while its BattleTag or its character name is still on a friends list. Some Battle.net friends have no BattleTag at all (seen in game): they still sync, their copy gets `btag = "?"` and is never pruned for friend removal (only when friends sync is turned off).
- **Popup:** `PROMPT_VERSION = 2`, so everyone chooses again. Until they do, guild sync pauses for them too.
- **Faction:** cross-faction is not wanted. Friends whose faction is different or can't be read are skipped (`/gn sync` counts them, `/gn apicheck` shows what the check sees).
- **Loading:** `/gn sync` names why a friend list isn't complete yet (waiting for the friend list, Battle.net not connected, a friend not loaded yet). The game doesn't always send `FRIENDLIST_UPDATE` (seen with no character friends), so 30 s after login the character list counts as loaded. Pruning judges a copy with a BattleTag by the Battle.net list, the rest by the character list, each only once that list is trustworthy (an empty character list without `FRIENDLIST_UPDATE` never is).

**Test plan** (with a friend who is **not** in your guild):
1. Both answer the popup with Friends. `/gn sync` shows "friends sync: on, online: ... lists: complete".
2. Battle.net friend only: mark someone, it shows up on the other side within seconds. `/gn sync` lists the copy via `friends`.
3. Character friend only (remove the Battle.net friendship or test with someone who is only a character friend): same check over whisper.
4. One-sided: only one of you has the other as a friend: nothing syncs.
5. Offline catch-up: one logs out, the other marks a few people, log back in: the copy catches up after about 10 s.
6. Remove the friend: the copy is deleted with "not on your friends list anymore". Turn friends sync off: "friends sync turned off".
7. A friend logging out right after a mark: no "No player named" line in chat.

## 10. Later

- **Relaying:** let anyone pass on a stored copy (highest revision of an owner's list wins). Copies would then need tombstones and per-entry revisions. Risk: someone could relay a faked copy.
- **Names with a space in the UI:** show "First Second" instead of "First-Second" in the list window and chat (typing with a space already works).

## 11. Watch after 0.6.0

- **Voting** is untested in game; it needs several players marking the same people.
- **Large guilds:** only tested with 2 players. Expected cost: one short message per player per login and per 15 minutes, plus catch-up (about 50 s to fetch 100 lists at 2 messages/s). Watch for queue backlogs (`/gn sync` shows waiting messages) and missing lists.
- **When something looks out of sync,** `/gn sync` from both players shows peers, revisions and the roster state (`complete` / `partial`).

## 12. WoW Forever facts

- No realms: characters are "First Second" (one ruleset of 4, layers instead of realms). Keys are "First-Second".
- Name formats: `UnitFullName` returns first and second name separately, addon message senders and guild roster names come as "First Second", Battle.net `characterName` is "First Second" with `realmName` nil. `GetNormalizedRealmName()` is empty. `ns.KeyFromFullName` turns all of them into "First-Second".
- All needed APIs exist: `C_ChatInfo` addon messages, `BNSendGameData` and `BN_CHAT_MSG_ADDON`, `C_BattleNet`, `C_FriendList`, guild roster. `WOW_PROJECT_ID` is 18.
- Rate: 30 unthrottled whispers to another player all arrived. Current limit 10 burst + 2/s.
