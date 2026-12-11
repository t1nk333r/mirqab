# 025 — What to take from vorssaint-utils

## Status

- **Priority**: P2
- **Effort**: S for this survey. The changes it proposes are edits to
  plans 008 and 015; the code behind them is those plans' work.
- **Risk**: LOW for the survey itself. The reference is
  GPL-3.0-or-later, so copying from it would break mirqab's MIT licence.
  It is read, never pasted (see "What may be taken").
- **Depends on**: 008, 015
- **Category**: research
- **Planned at**: 2026-12-11, from the owner ("take form this
  https://github.com/vorssaint/vorssaint-utils")
- **State**: IN REVIEW (2026-12-11). The survey is done. Two owner
  questions are open (below). No other plan changes until they are
  answered.

## Problem

The owner named vorssaint-utils as a source to take from. It is a macOS
menu-bar app, written in Swift and licensed GPL-3.0-or-later. Several of
its areas overlap with mirqab: the system monitor, fan control, the port
manager, keep-awake and alerts. The largest overlap is its tracking of
coding agents: Claude Code, Codex, OpenCode, GitHub Copilot and Cursor.

This plan records what was read, what mirqab should adopt and in which
plan, and what it should not adopt, with the reason for each.

## What may be taken

- **Licence.** The reference is GPL-3.0-or-later (`LICENSE`). A
  trademark notice withholds its name, logo and branding
  (`TRADEMARKS.md`). Architecture §15 and CLAUDE.md say GPL projects are
  reference only and their code is never pasted. That rules out copying
  any of the following:
  - code;
  - strings or documentation text;
  - icons;
  - the name, anywhere in the product.

  It also means no `NOTICE.md` row: that table lists adapted MIT code
  only.
- **What is taken** is facts and behaviour, restated in our own words
  with a citation:
  - where other vendors' tools keep their files, and the keys in those
    files;
  - the protocol messages those tools accept;
  - thresholds and design decisions.

  Facts about Claude Code, Codex or OpenCode belong to those programs.
  The reference observed them; it did not author them.
- **Status of the evidence.** Everything here is **reported**: it was
  read from macOS code at one commit, and nothing was run. Each item a
  plan adopts goes into that plan as **[unverified]**, and is checked on
  the development machine before any code is written (CLAUDE.md, "A
  plan's Unverified items").

## Method

- **Source.** `github.com/vorssaint/vorssaint-utils` at commit
  `d24527c3450916ff1fec456468f1af73344008f2` (2026-12-06, release
  3.4.6), as a shallow read-only clone. Citations are paths in that tree.
  Short prefixes used below:
  - `AU/` is `Sources/Vorssaint/Services/AgentUsage/`;
  - `FC/` is `Sources/Vorssaint/Services/FanControl/`;
  - `FH/` is `Sources/FanControlHelper/`.
- **Surveys.** Two read-only surveys were run:
  - one of agent tracking: file formats, usage limits, how often it
    reads, privacy;
  - one of everything else in scope: the monitor, alerts, fans, ports,
    keep-awake, network, disk, bar readouts and the app's own resource
    cost.

  Every claim this plan relies on was then re-read at the lines cited.
- **Comparison.** Each finding was compared with the mirqab plan that
  owns its area.

## Out of scope

About two thirds of the app is macOS desktop tooling with nothing
matching it in mirqab's scope (architecture §1.1), so it was not
considered:

- window layout, the Dock and the app switcher;
- the notch island;
- clipboard history, snippets and the file shelf;
- screenshots and screen recording;
- mouse and keyboard tweaks;
- Homebrew, app updates and the uninstaller.

## Findings for plan 008 (Agents)

This is where the reference has the most to give. It already reads five
agents' files in a shipped app, and most of plan 008's Unverified items
are questions about those files' formats.

### A1. Usage limits without reading a token (owner question 1)

**Today.** Plan 008 reads Claude Code's access token from
`~/.claude/.credentials.json` and passes it to `curl` to call an
undocumented HTTP endpoint (plan 008, "Claude usage limits").

**The reference.** It never reads a credential (`docs/PRIVACY.md:42`:
it "never uses a sign-in, keychain item or token"). It asks each agent's
own command-line tool instead.

**Claude Code.**
- **The command.** It starts:

  ```sh
  claude --print --input-format stream-json --output-format stream-json \
      --verbose --no-session-persistence --tools "" --strict-mcp-config \
      --mcp-config '{"mcpServers":{}}' --setting-sources "" \
      --settings '{"disableAllHooks":true}'
  ```

  It sends the control request `initialize`, then `get_usage` with
  `skip_behaviors: true` (`AU/AgentClaudeServer.swift:200-219`). This
  sends no prompt, makes no model request, runs no tools or MCP servers
  and writes no session file.
- **The reply.** It carries `rate_limits_available` and, for each of
  `five_hour`, `seven_day`, `seven_day_opus` and `seven_day_sonnet`,
  the fields `utilization` and `resets_at` (`:139-161`).
- **The environment.** The child process gets no `CLAUDE_*` or
  `ANTHROPIC_*` variables, apart from three telemetry opt-outs, and gets
  `DISABLE_AUTOUPDATER=1` (`:32, 111-121`). The timeout is 25 s (`:19`).
- **Stale replies.** When Claude Code cannot reach its server, it
  answers from its cache. The reference rejects any reply whose
  `cachedUsageUtilization.fetchedAtMs` in `~/.claude.json` is more than
  60 s older than the start of the check (`:29, 227-234`;
  `AU/ClaudeAccountProfile.swift:82`). That file also
  holds the account's e-mail address and ids, so mirqab would read that
  one key and nothing else.

**Codex.**
- It runs `codex -c features.plugins=false app-server` and talks
  JSON-RPC over stdio: `initialize`, then `initialized`, then
  `account/read` with `refreshToken: false`, then
  `account/rateLimits/read` (`AU/AgentCodexServer.swift:102-113,
  191-228`; `AU/CodexAccountLimits.swift:149`).
- A signed-in ChatGPT account reports `account.type == "chatgpt"`
  (`AgentCodexServer.swift:138`).

**What A1 would change in plan 008:**

| | Plan 008 now | With A1 |
|---|---|---|
| What mirqab reads | The access token, into memory for one request | No secret at all |
| What it depends on | An undocumented HTTP endpoint and beta header | Claude Code's control protocol, also undocumented; Codex's app-server protocol |
| Token refresh | Never. An expired token shows "sign in with the agent" | Claude Code's own tool may refresh its own sign-in and write its own files (`AgentClaudeServer.swift:6-8`). Codex is asked not to (`refreshToken: false`) |
| Cost | One `curl` | One short-lived agent process. Claude Code is a Node program, so this is to be measured on the machine |
| Privacy test | `curl`'s arguments hold no token | No credential file is ever opened (the `Root` test double, and `strace` by hand) |

**Recommendation.**
- **Claude Code:** adopt A1.
- **Codex:** keep reading `rate_limits` from the session logs, which
  needs no process and no network. Ask the app-server only when the logs
  hold no reading from the last hour.

**When Claude Code uses CLIProxyAPI.** The owner runs CLIProxyAPI as
Claude Code's provider (plan 008, "CLIProxyAPI as Claude Code's
provider", 2026-12-11). While the user-level settings point Claude Code
at the proxy, plan 008 runs no Claude usage check by either mechanism,
because the proxy's accounts are what the sessions spend. A1 then
matters only for Codex, and for Claude sessions that bypass the proxy.

The owner decides because of the "Token refresh" row. CLAUDE.md says
mirqab "never refreshes a token". Under A1, mirqab still never refreshes
a token, but its request can lead Claude Code to refresh its own.

### A2. Formats that answer plan 008's Unverified items (reported, to be checked)

| Agent | Item | Reported | Citation |
|-------|------|----------|----------|
| Codex | `rate_limits` when filled | Keys `limit_id` and `plan_type`, plus `primary` and `secondary` windows. Each window has `used_percent`, `window_minutes`, `resets_at` (Unix seconds or milliseconds) and `resets_in_seconds`. Business plans use `individual_limit.{remaining_percent, resets_at}` instead. Only a `limit_id` of `codex` or empty counts | `AU/AgentLogParser.swift:309-346` |
| Codex | Which window is which | Told apart by `window_minutes`, not by slot: 12 hours or less is the session window, 6 to 8 days is the weekly window | `AgentLogParser.swift:348-353` |
| Codex | Record types | `session_meta` (`id`, `cwd`, subagent and parent thread); `turn_context` (`model`, `cwd`); `event_msg` with `token_count`, `task_started`, `task_complete` or `turn_aborted`; `token_usage_record` | `AU/Harness/CodexReader.swift:23-56, 107-116`; `AgentLogParser.swift:188-190` |
| Codex | Input tokens | `input_tokens` already includes `cached_input_tokens` | `AgentLogParser.swift:209-215` |
| Codex | Archived sessions | `~/.codex/archived_sessions`, beside `sessions` | `AU/AgentUsageStore.swift:642` |
| OpenCode | Schema | Version 1: table `message(id, session_id, time_created, time_updated, data)`, joined with `session(id, directory, parent_id)` and `part(message_id, data)`. Version 2 is recognised by a `session_v2` table and keeps messages in `session_message`. Keys in the `data` JSON: `role`, `modelID`, `tokens.{input, output, reasoning, cache.read, cache.write}`, `cost`, `finish`, `time`, `path.cwd` | `AU/AgentOpenCodeReader.swift:32-36, 84-88`; `AU/Harness/OpenCodeReader.swift:268-273` |
| OpenCode | Detecting changes | The newer of the modification times of the database and its `-wal` file. The database is opened read-only with a 2 s busy timeout | `AgentOpenCodeReader.swift:40-46, 79-82` |
| OpenCode | End of a turn | A `finish` other than `tool-calls` or `unknown`, an error, or `time.completed` | `OpenCodeReader.swift:155-196` |
| Claude Code | Second location | `~/.config/claude/projects`, as well as `~/.claude/projects` | `AU/ClaudeAccountProfile.swift:58-63` |
| Claude Code | Subagent logs | `<session>/subagents/*.jsonl`, counted with their session | `AgentUsageStore.swift:964-969` |
| Claude Code | Records to skip | Lines with `isSidechain`; model names that start with `<`, such as `<synthetic>` | `AU/Harness/ClaudeReader.swift:20, 90` |
| Claude Code | Duplicates | Resumed sessions repeat earlier records. The de-duplication key is `message.id` plus `requestId` | `ClaudeReader.swift:103-104` |
| Claude Code | End of a turn | `stop_reason` of `end_turn`, `stop_sequence`, `max_tokens` or `refusal` | `ClaudeReader.swift:117-123` |
| Cursor | Transcripts | `~/.cursor/projects/<slug>/agent-transcripts/<session>.jsonl`, or `<session>/<session>.jsonl` inside that folder. A turn ends on a `turn_ended` record | `AgentUsageStore.swift:674-712`; `AU/Harness/CursorReader.swift` |
| Gemini CLI, Aider | — | Not supported by the reference, so there is nothing to take | `AU/AgentUsageModels.swift:9` |

**Cursor.** Plan 008 currently tracks Cursor by its processes only. If
`cursor-agent` on Linux writes these transcripts, Cursor can be tracked
from them instead. `cursor-agent` is installed on the development
machine (plan 008, "Linux data sources").

**"Needs you".** The reference does not detect when an agent is waiting
for the user. It calls a turn "waiting" once it has been silent for
10 minutes (`AgentUsageStore.swift:44-50`). Plan 008's rule stays: it
uses Claude Code's `status` field and the transcript's last record.

### A3. Reading logs that are still being written (adopt into plan 008)

Plan 008 says transcripts are read "incrementally from the last offset"
and says nothing more. The reference shows what that takes
(`AgentUsageStore.swift:788, 877-950, 1087-1115`):

1. **Partial lines.** Hold a half-written last line in a buffer, and
   advance the saved offset only at the end of a line.
2. **Replaced or rewritten files.** Read the file again from the start
   when any of these happens:
   - its inode changes;
   - it becomes shorter than the saved offset;
   - a hash of the 4 KiB at its start and the 4 KiB just before the
     saved offset changes, which means it was rewritten in place.
3. **Very long lines.** Skip any single line longer than a cap instead
   of buffering it. The reference uses 32 MiB. Plan 008's step 1 sets
   mirqab's cap from the largest assistant record found on the machine,
   because the title, model and counts never need a long line.

### A4. No stale notifications at start-up (adopt into plan 008)

The reference raises a "finished" notice only when the turn ended in the
last 5 minutes (`AgentUsageStore.swift:38-40`). This stops old news from
notifying when the daemon starts and reads an old log, or when an agent
moves a session to its archive. Plan 008's opt-in `needs-you`
notification should follow the same rule.

### A5. GitHub Copilot CLI (owner question 2)

Copilot is not among the six agents the owner named. The reference reads
`~/.copilot/session-state/<id>/events.jsonl`
(`AgentUsageStore.swift:643, 671-673`; `AU/Harness/CopilotReader.swift:55-66,
118-175`):

- Each record is an envelope `{type, id, timestamp, data}`.
- `session.start` gives the model and the working folder
  (`context.cwd` or `gitRoot`).
- Turns are marked by `assistant.turn_start`, `assistant.turn_end`,
  `abort` and `session.shutdown`.
- Token counts appear only in `session.shutdown.data.modelMetrics`, and
  they are running totals.

An adapter would be about the size of the Codex one.

**Recommendation:** leave it out of plan 008, which is already L with
six adapters. If the owner uses Copilot, it gets a plan of its own after
008.

### A6. One meaning for `tokens.in` across all agents (adopt into plan 008)

Agents count cached input differently. Codex's `input_tokens` includes
cached tokens (A2). Claude Code and OpenCode report cache reads and
writes as separate counts (`ClaudeReader.swift:90-102`;
`OpenCodeReader.swift:268-273`). If each adapter copies the agent's own
field, `tokens.in` means a different thing on each card.

The reference uses one definition: input that was **not** read from or
written to the cache. Where an agent includes cached tokens, the
reference subtracts them (`AgentLogParser.swift:209-215`). Plan 008
should adopt the same definition for every adapter, and add no new field
to the stream or the card.

## Findings for plan 015 (Fans)

Plan 015 already has a deadman timer, a duty floor, a state file and an
over-temperature watch. The reference's helper has four safeguards that
plan 015 lacks.

**F1. Hysteresis only when the fan would slow down.**
- *Plan 015 now:* the daemon sends a new duty only after the temperature
  has moved more than 3 °C (plan 015, "Control in the user daemon"). The
  same band also holds back a rise.
- *The reference:* it applies hysteresis only when the fan level would
  fall. It then evaluates the curve as if the temperature were 2 °C
  higher, and never goes above the previous level. A rise is applied
  straight away (`FC/FanControlSupport.swift:322-338`).
- *Adopt:* a rising temperature is never held back.

**F2. Sensors that can no longer be read.**
- *Plan 015 now:* the helper's watch trips on "any readable temperature
  above 90 °C". If every sensor stops being readable (for example, a
  driver is unloaded), the watch can never trip.
- *The reference:* it restores automatic control after three temperature
  reads in a row fail (`FH/main.swift:440-464`;
  `FC/FanControlSupport.swift:171, 477`).
- *Adopt:* if three watch cycles in a row find no readable temperature
  among the sensors the helper may read, set every channel to automatic.
  The daemon follows the same rule: a curve whose sensor cannot be read
  leaves its fan automatic.

**F3. Writes that do not stick.**
- *Plan 015 now:* nothing checks that a write took effect.
- *The reference:* it reads the setting back after each write. After
  three mismatches it restores and reports that the hardware changed
  (`FH/main.swift:453-487`; `FanControlSupport.swift:170, 476`).
- *Why it matters on Linux:* some firmware and laptop drivers set
  `pwm<N>_enable` back to automatic on their own.
- *Adopt:* the helper reads `pwm<N>_enable` back after each write. After
  three mismatches in a row it stops managing that channel, and the
  stream reports `controllable: false` with the reason.

**F4. Save the state file before the first write.**
- *Plan 015 now:* the helper "saves the original `pwm_enable` on the
  first write", without saying which happens first.
- *The reference:* it writes its marker to disk and syncs it before the
  first hardware write, and makes no hardware write if that fails
  (`FH/main.swift:47-66`).
- *Adopt:* write the state file and rename it into place before the
  first `pwm` write. If that fails, refuse the write.

**Not adopted:** the reference's 1 s heartbeat with a 7 s deadman
(`FC/FanControlService.swift:1070-1077`; `FC/FanControlSupport.swift:169`). A ping every second means one
wake-up per second for as long as a curve runs, which architecture §9.2
does not allow. Plan 015's 30 s deadman and its 5 s temperature watch
cover the same risk.

## Already covered in mirqab

| Reference behaviour | mirqab |
|---------------------|--------|
| **PID reuse:** reads the start time before and after the port scan, and checks it again before each signal (`Sources/Vorssaint/Services/PortManager/PortManagerService.swift:60-78`) | Stronger: opens a pidfd, compares the start time, then signals through the fd (plan 006, decision 1; `crates/mirqab-core/src/act.rs`) |
| **Cleaner:** moves files to the Trash, follows no symlinks, ties each item to the file seen at scan time | Plan 010: the freedesktop Trash, `openat` with `O_NOFOLLOW`, refuses a folder that stopped matching between scan and clean |
| **Network counters:** 64-bit, with a fresh baseline after a gap | Plan 011: a counter wrap or reset never gives a negative rate |
| **Idle cost:** the sampling timer stops when nothing needs it | Architecture §9.2 and the `live` flag. mirqab also has a measured idle budget; the reference states no number in its code or docs |
| **Sustained alerts:** use a clock that stops during sleep | Plan 018: rules run on the minute writer, and gaps are never interpolated |

## Rejected

- **A price list and a dollar "API value"** (`AU/AgentPricing.swift`;
  `AU/AgentPriceSource.swift:11-14`). It would need either a daily
  download the user never started (architecture §10) or a bundled table
  that goes out of date. A dollar figure also means little to someone on
  a subscription.
- **Spending a banked Codex reset**
  (`account/rateLimitResetCredit/consume`,
  `AgentCodexServer.swift:118-176`). This spends something on the user's
  account with another vendor. The Agents tab reads agents' state; it
  does not act on their accounts (CLAUDE.md, "Agents' files are
  read-only").
- **Several accounts per agent**: `~/.codex-*` homes and `~/.claude-*`
  profiles (`CodexAccountLimits.swift:59-69`;
  `ClaudeAccountProfile.swift:97-105`). This would widen plan 008.
  Honouring `CODEX_HOME` and `CLAUDE_CONFIG_DIR` from the daemon's
  environment is cheap, so it is an Unverified item below instead.
- **Claude Desktop's usage history file.** It lives at a macOS path
  (`~/Library/Application Support/Claude/…`,
  `AU/AgentClaudeAppUsage.swift:20-62`).
- **Ending Claude's turn after 20 s offline**
  (`AgentUsageStore.swift:43`). This relies on macOS's reachability
  check. Plan 008 decides state from CPU time and Claude Code's `status`
  field.
- **A speed test that defaults to Cloudflare**
  (`Sources/Vorssaint/Services/Metrics/SpeedTest.swift:7-10`). Owner
  decision 6: no endpoint ships.
- **An update check** (`docs/PRIVACY.md:52`). Architecture §10: mirqab
  has no update check.
- **CPU, memory and network sampled every 1 s while the panel is
  hidden** (`Sources/Vorssaint/Services/Metrics/MonitorSamplingPolicy.swift:89-123`).
  Architecture §9.2 does not allow it.
- **Fifteen bar readouts and dense presets.** These conflict with plan
  004's bar items and with CLAUDE.md's "No visual clutter".
- **New behaviours that no plan covers:**
  - a low-battery warning for peripherals (at 20 %, re-armed at 25 %);
  - keeping the machine awake while an external display is connected;
  - a keep-awake timer that hands over to a rule when it ends.

  Each would need a new plan, and none was asked for.

## Owner questions

1. **Should agent usage limits come from the agent's own command-line
   tool (A1)?** Recommended: yes for Claude Code. For Codex, keep reading
   the logs and fall back to its app-server. The cost: Claude Code may
   refresh its own sign-in during the check, which mirqab does not do
   and cannot prevent.
2. **Should plan 008 get a seventh adapter, for GitHub Copilot CLI
   (A5)?** Recommended: not in plan 008. Write a plan of its own later
   if you use Copilot.

## Checklist

1. The owner answers the two questions.
2. One documentation-only pull request:
   - amends plan 008 with A1 as the owner answered it, the A2 rows,
     A3, A4 and A6. The A2 rows go into plan 008's data-source table
     and its Unverified list, marked "reported by vorssaint-utils,
     d24527c";
   - amends plan 015 with F1 to F4, each with its test:
     - hysteresis applies only on the way down;
     - lost sensors restore automatic control;
     - a write that does not stick is detected;
     - the state file is written before the first `pwm` write.

   Each amendment cites this plan.
3. Plan 008's step 1 checks every A2 row on the development machine
   before any adapter is written. A row that does not hold is removed
   from the plan, not worked around.
4. This plan's State becomes DONE when the pull request in step 2
   merges.

## Unverified

- **The A2 formats.** Every row comes from the reference's macOS code.
  The formats are expected to be the same on Linux, because the agents
  ship the same tools, but this has not been checked.
- **Claude Code's limits check (A1).** Does the installed Claude Code
  accept `get_usage` on its control channel, with the flags shown in A1?
  Does the check change anything under `~/.claude`? To find out, compare
  modification times before and after; file contents are not read.
- **Codex's limits check (A1).** Does the installed Codex have
  `app-server` with `account/rateLimits/read`?
- **Cursor transcripts.** Does `cursor-agent` on Linux write
  `~/.cursor/projects/*/agent-transcripts/`?
- **Relocated agent folders.** Does the daemon's environment (a systemd
  user service) carry `CODEX_HOME` or `CLAUDE_CONFIG_DIR` when the user
  sets them in a shell?
- **Cost.** What does one Claude Code limits check cost on the machine,
  in CPU time and peak memory?
