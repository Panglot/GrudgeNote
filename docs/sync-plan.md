# Sync: how it works and what's next

**Released:** 0.6.0, guild sync. **Next:** 0.7.0, friends sync (section 9). 1.0 once guild and friends sync have run for a few weeks with more players without data problems.

## 1. Model

- Every player publishes **only their own personal list**. Nobody edits anyone else's list.
- Received lists are stored as **separate copies, one per owner**. They never touch the personal list and are never merged with each other.
- **Owner = install, not character:** a random 8-hex owner ID per account (`GrudgeNoteDB.sync.owner`), so alts count once and never receive their own list back.
- What a player sees is worked out at display time: **your own mark wins**, otherwise the **weighted vote** of all copies.
- Trust model: owner IDs and names can't be verified. "You sync with your guild" is the trust boundary.

## 2. Rules

| Topic | Rule |
|---|---|
| Voting | Each copy votes once. Weights: Toxic 4, Aggressive 2, Friendly 1 (`voteWeight` in `ns.STYLES`). Highest total wins, a tie goes to the better (friendlier) kind. |
| Own vs shared | Your own mark always wins for display. The tooltip's "Full breakdown" mode shows both. |
| Leaving | A copy is deleted when its owner's character is no longer in your guild, when you leave the guild, or when guild sync is turned off. Each deletion prints one chat line with the reason. |
| Safety | "You left the guild" must still be true after 10 s (IsInGuild() flickers during loading and logout). Guildmates are only judged gone on a roster that lists every member. |
| Relaying | Not done: you only get a list from its owner, while both are online (section 10). |
| Before the popup | Nothing is sent or accepted until the sync popup has been answered. |

## 3. Modules

| File | Job |
|---|---|
| `Core.lua` | Personal list, revisions (`Store` is the only writer, `ns.ChangesSince`), owner ID, settings, `ns.STYLES` with each kind's `shared` palette, `ns.GetStyle(kind, isShared)`, `ns.GetDisplayMark(key)`, name keys (`ns.KeyFromFullName`, `ns.ParseInputName`). |
| `Comm.lua` | Transport only: prefix `GrudgeNote`, GUILD / WHISPER / BNET, 255-byte chunks that never split a UTF-8 character, token-bucket queue (10 burst, 2/s), retries, reassembly. `Comm.Send(dist, target, tag, body)`, `Comm.Register(tag, handler)`. |
| `Peers.lua` | Copies: apply changes or full lists, prune by channel, voting, cached shared index. Fires `PEERS_CHANGED`. |
| `Sync.lua` | Guild protocol, roster, triggers, `/gn sync`. |
| `SyncPrompt.lua` | One-time popup: Guild / Friends / Guild + friends / No one. `PROMPT_VERSION`, `FRIENDS_AVAILABLE`. |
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
  peers = { [owner] = { name, rev, via = { guild = true }, seen,
                        marks = { [lower key] = { key, kind } } } },
  syncPrompt = 1,                 -- popup version answered, 0 = not asked yet
  settings = { syncGuild = true, syncFriends = true, showShared = true, tooltipMode = "who",
               announceMarks = true, previewSharedColors = false, ... },
}
```

## 5. Guild protocol (`Sync.lua`, Comm tag `S1`)

| Message | Payload | Meaning |
|---|---|---|
| `H` | `owner~rev~ask` | Hello: my list is at `rev`. `ask = 1`: please answer with your own hello. |
| `Q` | `owner~since` | Query, whispered to the owner: your changes since `since`. |
| `C` | `owner~rev~since~full~entries` | Changes since `since` (`full = 1`: the whole list, replace the copy). |
| `U` | `owner~rev~entry` | One live change, applied only if the copy is at `rev - 1`. |

Entries: `code,key;code,key`, code from `ns.STYLES`, `x` = removed.

- **Login:** roster request, hello with `ask = 1` after 8 s. Guildmates answer with their hello after a random 1 to 10 s (one answer per burst of hellos).
- **Any hello with a different revision** than our copy: whisper `Q`. Retries for the same owner at most every 15 s.
- **Owner answers queries** after collecting them for 3 s: by whisper for one asker, on the guild channel for several, from the oldest revision asked. `ns.ChangesSince` returns the full list when needed (nothing yet, pruned tombstones, or the asker is ahead).
- **Mark change:** `U` to the guild immediately. Bulk changes (import) send a hello instead.
- **Every 15 minutes:** a quiet hello to catch anything missed.
- **Accepted from:** the guild channel, and whispers from roster members only. Messages with our own owner ID are ignored.

## 6. Display

- `ns.GetDisplayMark(key)` returns `kind, isShared`: own mark first, then the shared vote result if "Show shared marks" is on.
- `ns.GetStyle(kind, isShared)`: the kind's `shared` table overrides any field (colors, `glowWeight`). Shared colors: magenta Toxic, coral Aggressive, teal Friendly.
- Glow is additive (the glow texture's black background only vanishes in ADD mode), so color depth comes from saturation, not darkness.

## 7. Settings and popup

- Options > Sharing: tooltip mode, Sync with guild, Show shared marks. General: chat message when you mark someone.
- The popup appears 5 s after login (never in combat) until answered, once per account. Raise `PROMPT_VERSION` to ask everyone again.
- "Friends" choices are saved in `syncFriends` but do nothing until friends sync ships.

## 8. Hidden commands (never documented for users)

| Command | Purpose |
|---|---|
| `/gn apicheck` | API availability, name formats, Battle.net friends in WoW |
| `/gn commtest guild \| whisper <name> \| bnet <BattleTag or character>` | 2 KB test message. Receivers answer silently, only the sender sees results. |
| `/gn commtest burst ...`, `/gn commtest stats` | Rate-limit test, queue counters |
| `/gn syncprompt` | Show the sync popup |
| `/gn previewshared` | Draw your own marks with the shared colors (color tuning) |
| `/gn debug` | Unit, name key, own and displayed mark, nameplate parts |

## 9. Next: friends sync (0.7.0)

Goal: the same lists with friends outside the guild, over in-game friends (whisper) and Battle.net friends (`BNSendGameData`).

1. **Split `Sync.lua` into the protocol and channels.** The protocol (H/Q/C/U, queries, triggers) stays shared. A channel provides: is it enabled, who are its members, how to send a hello (guild broadcast vs. one message per online friend), how to reply, and how to prune. Guild becomes one channel, friends another. Copies already record `via.guild` / `via.friend`.
2. **Friends channel:**
   - Members: `C_FriendList` (whisper target "First-Second") and Battle.net friends in WoW (`C_BattleNet.GetFriendAccountInfo`, `gameAccountInfo.gameAccountID`, `clientProgram == BNET_CLIENT_WOW`, same `wowProjectID`).
   - Battle.net messages arrive with a game account ID, not a name: map ID to character key through the friend list.
   - Accept only senders on your own friends list. Prune copies whose owner is no longer a friend, with the same "complete list" safety as the guild roster.
   - Hellos go to each online friend individually (watch the rate when someone has many friends online).
3. **Settings:** `FRIENDS_AVAILABLE = true` in `SyncPrompt.lua`, a "Sync with friends" checkbox in Options > Sharing. Decide whether to raise `PROMPT_VERSION` (re-ask everyone) or keep the saved choices.
4. **Test** with a friend who is **not** in your guild, over whisper and Battle.net, including the offline catch-up.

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
