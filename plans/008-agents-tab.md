# Plan 008: Agents tab

## Status

- **Priority**: P1
- **Effort**: L
- **Risk**: HIGH for privacy, MEDIUM otherwise. This tab reads other
  tools' private files (transcripts, session state, optionally a
  credential). It must read as little as possible, write nothing, and
  never show or store a secret. File formats belong to other vendors and
  change without notice.
- **Depends on**: 001, 005, 006, 007
- **Category**: tab
- **Planned at**: 2026-11-13, from the owner. Amended 2026-12-11, from
  the owner ("i want support for the cliproxyapi as well"): the
  CLIProxyAPI section below.
- **State**: PLANNED

## Problem

Coding agents start dev servers, watchers and test runners, and leave them
running when the session ends. Stat Space's Agents tab lists the sessions
of each agent, what each is running, which one is waiting for the user,
what was left behind, and the usage limits
(https://statspace.app/features/agents, read 2026-11-13). The owner named
the agents: Claude Code, Codex, Cursor, Aider, Gemini CLI and opencode.

On 2026-12-11 the owner added CLIProxyAPI
(https://github.com/router-for-me/CLIProxyAPI, MIT). It is not an agent.
It is a local proxy that agents talk to in place of a vendor's API. It
spreads their requests over several signed-in accounts (Claude, Codex,
Gemini and others), and it cools an account down when that account hits
its quota. A user who routes agents through it wants to know three
things:

- whether the proxy is running, and where it listens;
- which sessions go through it;
- how each account is doing: its quota, any cool-down, sign-in trouble
  and recent failures.

Facts about CLIProxyAPI below were read at commit
`8aaf875c8dddf577d47f57b01206bdffa255ddbb` (2026-12-10) and are cited
as paths in that tree.

## Linux data sources

No root anywhere. Everything is the user's own files and processes.

| Data | Source |
|------|--------|
| Running agent processes | Plan 006's process cache: executable or command name `claude`, `codex`, `cursor-agent`, `gemini`, `opencode`, `aider`. The first five are installed on the development machine; `aider` and the Cursor editor are not **[machine]** |
| Children of a session | The process tree, plus marker variable **names** in `/proc/<pid>/environ`. Claude Code sets `CLAUDECODE`, `CLAUDE_CODE_SESSION_ID`, `CLAUDE_CODE_ENTRYPOINT`, `AI_AGENT` in its children **[machine]**. Other agents' markers **[unverified]** |
| Claude Code session state | `~/.claude/sessions/<pid>.json`: keys `pid`, `procStart`, `sessionId`, `cwd`, `name`, `kind`, `entrypoint`, `status`, `statusUpdatedAt`, `startedAt`, `updatedAt`, `version` **[machine]** (18 files; a sample had `"status":"idle"`, `"kind":"interactive"`). The file also has a socket path field, which this app never reads or uses |
| Claude Code transcripts | `~/.claude/projects/<slug>/<session>.jsonl` **[machine]** |
| Codex sessions | `~/.codex/sessions/**/rollout-*.jsonl`, `~/.codex/session_index.jsonl` **[machine]** |
| Codex rate limits | A `"rate_limits"` object inside rollout lines, with keys `limit_id`, `primary`, `secondary`, `credits`, `plan_type` **[machine]** (all null in the sample read) |
| Gemini CLI | `~/.gemini/` (`projects.json`) **[machine]**; session layout **[unverified]** |
| opencode | `~/.local/share/opencode/opencode.db` (SQLite), `~/.config/opencode/` **[machine]**; schema **[unverified]** |
| Aider | `.aider.chat.history.md` and `.aider.input.history` in the project directory (from Aider's documentation, https://aider.chat/docs/config/options.html) **[unverified]** |
| Cursor | `cursor-agent` processes; the editor's agent state is in its own storage and is not read. Process detection only |
| Claude usage limits (opt-in) | `GET https://api.anthropic.com/api/oauth/usage` with `Authorization: Bearer <token>` and `anthropic-beta: oauth-2025-04-20`; token at `~/.claude/.credentials.json` → `claudeAiOauth.accessToken`; reply has `five_hour` and `seven_day`. Evidence: haseen `share/haseen/omarchy/bin/omarchy-agent-usage-claude` lines 79, 637, 769, 807–808. The endpoint is not a documented public API |
| Idle | A process's CPU time delta over 10 minutes |
| CLIProxyAPI process | Plan 006's process cache. Release archives name the binary `cli-proxy-api` (`.github/workflows/release.yaml:166`). The Docker build names it `CLIProxyAPI` (`Dockerfile:17`), and the image is `eceasy/cli-proxy-api` (`.github/workflows/docker-image.yml:10`) **[unverified]** on the machine |
| Where it listens | Plan 007's listening-socket table, for the proxy's pid. The default port is 8317, and the default host `""` binds every interface (`config.example.yaml`, `server.host`, `server.port`) |
| Sessions routed through it | Three signals, in "CLIProxyAPI as Claude Code's provider" below: Claude Code's settings files, the **name** `ANTHROPIC_BASE_URL` in the session's environment, and established loopback connections to the proxy's port (`/proc/net/tcp` and `tcp6` rows in state `01`, mapped to pids through `/proc/<pid>/fd` exactly as plan 007 maps listeners) |
| Claude Code's provider settings | `env.ANTHROPIC_BASE_URL` in `~/.claude/settings.json`, and in `.claude/settings.json` and `.claude/settings.local.json` under the session's `cwd`. Claude Code takes provider variables from a settings file's `env` object (https://code.claude.com/docs/en/settings **[unverified]**; also reported by vorssaint-utils `docs/PRIVACY.md:86` at `d24527c`, plan 025). The same object usually holds `ANTHROPIC_AUTH_TOKEN`, the proxy client key |
| What a client key can read | Nothing about accounts. The proxy's client routes are `/v1/models`, `/v1/messages`, `/v1/messages/count_tokens`, chat, completions, responses and media (`internal/api/server_routes.go:69-96`). Usage and quota exist only under the management API |
| Accounts, quota, cool-downs (opt-in) | `GET /v0/management/auth-files` on the proxy (`internal/api/server_management.go:180`). It returns `{"observed_at", "files":[…]}` (`internal/api/handlers/management/auth_files.go:178`); see "CLIProxyAPI" under Design for the fields kept. Needs the proxy's management key (below) |
| The management key | `Authorization: Bearer <key>` (`docs/management-api-v8.md`, "Access"). Every management request needs it, from localhost too. An empty `management.secret-key` turns the API off (`config.example.yaml`, `management`). The proxy hashes a plaintext key on start-up (same place), so the key cannot be read back from its config. There is no read-only key. The only other routes in are `MANAGEMENT_PASSWORD` in the proxy's own environment (`internal/api/server.go:167`) and a runtime-only password for apps that embed the proxy (`sdk/api/options.go:33-35`); mirqab can use neither, so the user enters the key in the Providers dialog (owner, 2026-12-11) |

## Not possible on Linux

Nothing is impossible; three things are limited:

| Item | Limit |
|------|-------|
| "Needs you" for every agent | Only where the agent writes its state. Claude Code: the `status` field. Others: inferred from the transcript's last record when the format allows, otherwise absent |
| Usage limits for every agent | Claude (endpoint, opt-in) and Codex (local logs). Others: absent |
| Cursor sessions | Processes only |
| CLIProxyAPI accounts without the key | Not possible. With no key the card shows the process, where it listens and the routed sessions, and nothing about accounts |
| CLIProxyAPI quota between requests | The proxy records quota from upstream response headers (`sdk/cliproxy/auth/quota_signals.go:27-45`). An account nobody used recently has no fresh reading; the card shows each reading's age |

## Design

### Privacy rules (these outrank everything else in this plan)

1. **Read-only.** Nothing under an agent's directory is ever created,
   modified, locked or deleted. SQLite files are opened with
   `mode=ro&immutable=0` and a busy timeout; if that fails, the adapter
   reports "unavailable".
2. **Transcripts are read only while the Agents page is visible**, only
   for sessions on screen, incrementally from the last offset, and only to
   extract: the session title or first user line (truncated to 80
   characters), the last activity time, the model name, token counts when
   present, and whether the last record is a question to the user. Message
   bodies are not kept in memory beyond that, never written to history,
   never sent anywhere and never returned by the CLI or MCP.
3. **Credentials.** Usage limits are built, opt-in and read-only (owner,
   2026-11-13). They are off by default
   (`config.agents.usage = false`). When on, they use the token the agent
   itself stored: it is read into memory for one request, passed to
   `curl` on stdin (`--config -`), and dropped. It is never copied to
   another file, never refreshed, rewritten, logged, stored or shown. If the token
   has expired the app shows "sign in with the agent to see limits" and
   does nothing else. This app never changes how any agent authenticates.
4. **Environments** are scanned for variable names from a fixed list. No
   value is kept except a session id used as a join key, held in memory.
5. Fixtures are synthetic. No file from a real `~/.claude`, `~/.codex` or
   similar is ever committed.

### Adapters

One module per agent behind a trait:

```rust
trait AgentAdapter {
    fn id(&self) -> &'static str;                       // "claude", "codex", …
    fn is_agent_process(&self, p: &Proc) -> bool;
    fn env_markers(&self) -> &'static [&'static str];   // names only
    fn sessions(&mut self, root: &Root, home: &Path, procs: &ProcTable) -> Vec<Session>;
    fn details(&mut self, root: &Root, home: &Path, s: &Session) -> Option<Details>; // transcript-derived
    fn usage(&mut self, …) -> Option<Usage>;            // opt-in
}
```

An adapter whose files are missing or unparseable returns what it can from
processes alone. A parse failure is counted in `status`, never fatal.

### CLIProxyAPI

A module of its own (`agents/proxy/cliproxyapi.rs`), not an adapter: it
has no sessions of its own. It works in two levels.

**Level 1: always on, needs nothing.** When plan 006 sees a
`cli-proxy-api` process, the module reports:

- its pid;
- the ports it listens on, from plan 007's table;
- whether any of those ports is bound to every interface. That is the
  proxy's default, and it puts the proxy on the local network, so the
  card says so.

On each 5 s sweep, sessions are matched to the proxy as described in
"CLIProxyAPI as Claude Code's provider" below.

If no such process exists and no provider is configured (level 2),
nothing is probed: mirqab never knocks on port 8317 to find out.

**Level 2: accounts, once the user adds the proxy as a provider.** The
owner chose the flow on 2026-12-11: pick CPA from a dropdown, then give
its URL and key.

- **Adding it.** The Agents page header has a Providers button. It opens
  a dialog with:
  1. a dropdown of provider kinds. "CLIProxyAPI (CPA)" is its only entry
     for now; the dropdown is there because the owner asked for it, and
     a later kind is a new owner decision;
  2. **URL**, prefilled with `http://127.0.0.1:<port>` when level 1
     found a local proxy, empty otherwise;
  3. **Management key**, a password field, under the line "The
     `management.secret-key` from CLIProxyAPI's config. A client API key
     will not work.";
  4. **Test**, which makes one request with the typed key and saves
     nothing, then shows the number of accounts or the error; and
     **Save**.

  The CPA card's last line, "Add it as a provider to see its accounts",
  opens the same dialog with CLIProxyAPI already chosen. A saved
  provider is listed with its URL, "key saved" (the key is never shown
  again), Replace key, and Remove.
- **Where it is kept.**
  - The URL goes into `config.json` as
    `agents.providers: [{"id":"cpa-1","kind":"cliproxyapi","url":"…"}]`,
    through `config.set`.
  - The key goes into `~/.local/state/mirqab/secrets.json`, keyed by the
    provider id. The file is mode 0600, in the 0700 state directory that
    history already uses (architecture §5.5). It never goes into
    `config.json`, because that file may be a symlink into a dotfiles
    repository (same section).
  - Only the action `agents.provider.set` writes the secrets file, and
    only `agents.provider.remove` deletes an entry. Both go through
    `act.rs`, and both take `dryRun`; remove also takes `confirm`. The
    write is an atomic replace, created 0600 and opened with
    `O_NOFOLLOW`. A symlink in its place, or a file another user owns,
    is refused.
  - The key is write-only. No request returns it: `config.get`,
    `status`, the action's `wouldDo`, its `event` row and every log say
    "key set", never the value.
  - For each request the daemon reads the key, passes it to `curl` on
    stdin (`--config -`), and drops it, as with the agents' tokens
    (privacy rule 3).
- **The request.** Exactly one:
  - `GET <url>/v0/management/auth-files`, with a 3 s timeout and a
    1 MiB cap on the reply.
  - `<url>` must be `https://`, or `http://` to a loopback host
    (127.0.0.0/8, `::1`, `localhost`). Plain HTTP to any other host
    would send the administrator key in clear, so Test and Save refuse
    it. TLS uses the system's trust store, and there is no "accept any
    certificate" switch.
  - A URL the user entered is a request the user turned on
    (architecture §10). So a CPA on another machine or in a container
    works with no local process; its card simply has no pid or ports.
  - The path is a constant in the request builder, which takes no path
    argument. No other endpoint can be called, and nothing is ever
    written to the proxy.
  - When a configured URL is a loopback address on a port the local
    proxy listens on, level 1 and level 2 share one card.
- **Which key.** Accounts need the management key. A client key (from
  `access.api-keys`, the kind Claude Code holds) gets 401 from the
  management API. The dialog then says "The proxy refused this key.
  Accounts need the management key, not a client API key."
- **When.** Once when the Agents page becomes visible, then every 30 s
  while it stays visible, with at most one request in flight. Never
  while the page is hidden: no bar item or badge uses level 2.
- **What is kept from each entry.** The reply is decoded into a struct
  that has only these fields. Unknown fields are skipped by the
  decoder, and the raw reply is dropped after decoding:
  - `provider`, `auth_index`, `disabled`, `unavailable`,
    `requires_sign_in`, `status`;
  - `next_retry_after`;
  - `cooldowns[].{scope, reason, retry_at}`;
  - `success`, `failed` and `recent_requests[].{time, success, failed}`;
  - `quota.observed_at` and `quota.signals`. The signals are reduced
    to the limit windows below and then dropped;
  - `label`, for the page only (see below).

  These are never kept: `email`, `id_token`, `name` and `path` (the file
  name often holds the e-mail address), `account`, `project_id`, `note`.
- **Limits from quota signals.** The proxy keeps the quota headers of
  each account's last upstream reply (`quota_signals.go:197-240`):
  - **Claude:** `anthropic-ratelimit-unified-5h-utilization` (a fraction;
    `internal/runtime/executor/claude_executor_ratelimit_headers_test.go:30`)
    and `anthropic-ratelimit-unified-7d-reset` (Unix seconds;
    `claude_executor_ratelimit_test.go:255`), with their `7d` and `5h`
    counterparts **[unverified]**.
  - **Codex:** `x-codex-primary-*` and `x-codex-secondary-*` with
    `-used-percent`, `-window-minutes`, `-reset-at` and
    `-reset-after-seconds`. Which window is which follows
    `-window-minutes`, as for Codex's own logs.
  - Other providers carry no signals (`quota_signals.go:18-25`), so
    their accounts show only status and requests.
- **State of an account,** first match wins:
  1. `disabled`;
  2. `signIn` (`requires_sign_in`);
  3. `quota` (a limit window at 100 %, or a cool-down whose reason is
     quota);
  4. `cooling` (`unavailable` or any cool-down), with the earliest
     `retry_at`;
  5. `active`.
- **Labels.** An account's `label` often is its e-mail address. It is in
  the stream only with `params.details: true`, which only the page sets.
  So it is shown on screen and never reaches the CLI, MCP, history,
  events or logs. Everywhere else an account is its provider and
  `auth_index`.
- **Status.** The card reports one of:
  - `off` (no provider configured);
  - `ok`;
  - `unauthorized` (401 or 403: "the key was refused");
  - `disabled` (404: the proxy's management API is off);
  - `unreachable`;
  - `insecureUrl` (plain HTTP to a host that is not loopback; only a
    hand-edited config can hold one, since the dialog refuses it);
  - `unknownShape` (the reply did not decode; plan 008's parse-failure
    rule applies).

#### CLIProxyAPI as Claude Code's provider

The owner runs CLIProxyAPI as Claude Code's provider (2026-12-11): Claude
Code sends its requests to the proxy's `/v1/messages` in place of
Anthropic's API, with the proxy's client key as its token. Four things
follow.

**1. Which sessions go through the proxy.** A Claude session is marked
"via CLIProxyAPI" on the first of these signals that holds:

1. **Settings.** The effective `env.ANTHROPIC_BASE_URL` from the session's
   settings files (local project, then shared project, then user, in
   Claude Code's order of precedence **[unverified]**) is a loopback URL
   whose port is one the local proxy listens on, or has the scheme, host
   and port of a configured provider's URL.
   - Each file is decoded into a struct whose only field is that one
     value. `ANTHROPIC_AUTH_TOKEN` and the rest of `env` are skipped by
     the decoder and never held, logged or shown.
   - Files are read when a session appears and again on an inotify
     change, never on a timer.
   - This signal holds while the session is idle waiting for the user,
     when no connection is open.
2. **A connection.** One of the session's processes holds an
   established loopback connection to the proxy's port. An idle
   connection may close between requests, so this mark lasts 10 minutes
   after it was last seen.

A session whose environment has the **name** `ANTHROPIC_BASE_URL` (a
name, read under privacy rule 4) but matches neither rule is marked
"custom provider". It is not attributed to the proxy, because the value
is not read.

**2. Which limits the usage card shows.** Claude Code's own limits
(plan 008's endpoint, or the CLI check of plan 025 A1) describe a
claude.ai sign-in. Sessions that go through the proxy do not spend that
sign-in; they spend the proxy's accounts. So:

- When the user-level settings point Claude Code at the proxy, the
  Claude usage check is **not run**, and the usage card says "Claude
  Code uses CLIProxyAPI; its accounts are on the proxy card". This
  avoids a reading that would mislead, and the cost of a check nobody
  needs.
- When only some sessions go through the proxy (a project-level
  setting), both cards are shown, each saying which sessions it covers.
- The proxy's Claude accounts carry the same 5-hour and weekly windows
  (from `anthropic-ratelimit-unified-*` signals, level 2). For this
  owner, level 2 is where Claude limits come from.

**3. Model names and tokens in transcripts.** Claude Code still writes
its transcripts and session files. Its `message.model` is what the proxy
answered, which may be an alias or a model from another vendor that the
proxy translated into Claude's format. Its `usage` counts are whatever
the proxy reported **[unverified]**. A routed session's card shows the
model as written and labels the counts "as reported by the proxy". No
mapping back to a vendor is attempted.

**4. Claude Code's client key is not used.** It would let mirqab call
the proxy's client routes and nothing more: no client route reports
usage or quota (see "Linux data sources"). Asking for anything there
would cost a model request. The accounts view still needs the
management key (level 2).

### Sessions, leftovers, orphans

- A **session** is a running agent process (and its state file when there
  is one), or a recently ended one (state or transcript modified in the
  last 24 h).
- A session's **processes** are its descendants, plus any process carrying
  its session marker.
- **State**: `working` (CPU in the last 10 s, or the agent says so),
  `needs-you` (the agent's status says it is waiting, or the transcript
  ends on a question or a permission request), `idle`, `ended`.
- **Leftovers**: processes that belonged to a session that has ended, or
  that belong to a live session but have used no CPU for 10 minutes and
  hold a listening port or a file watcher. Shown with the port (plan 007),
  memory and age.
- **Orphans**: developer tools (a fixed list: `node`, `bun`, `deno`,
  `vite`, `esbuild`, `tsc`, `webpack`, `next-server`, `cargo`, `rustc`,
  `rust-analyzer`, `gopls`, `pytest`, `jest`, `vitest`, `playwright`,
  `chromium --headless`, `tsserver`) owned by the user, re-parented to the
  user manager, whose session leader is gone and which carry no agent
  marker. This is a guess, and the page says so: "probably left behind".

### Stream `agents`

Process-level facts every 5 s while subscribed; state files are watched
with inotify (no polling); transcripts are tailed every 5 s only while the
page is visible (`params.details: true`, which only the page sets).

```json
{"sessions":[{"id":"claude:…","agent":"claude","name":"fix login","state":"needs-you",
              "cwd":"~/code/acme-web","project":"acme-web","startedAt":0,"lastActiveAt":0,
              "model":"…","tokens":{"in":0,"out":0},
              "procs":[{"pid":4242,"name":"next dev","rssBytes":0,"cpu":0.0,"port":3000}],
              "rssBytes":0}],
 "leftovers":[{"pid":4300,"name":"vite","session":"claude:…","endedAgoSec":360,"port":5173,"rssBytes":0}],
 "orphans":[{"pid":5100,"name":"tsserver","ageSec":86400,"rssBytes":0}],
 "needsYou":1,
 "usage":{"claude":{"fiveHour":{"percent":42,"resetsAt":0},"sevenDay":{"percent":10,"resetsAt":0},"at":0}},
 "proxies":[{"kind":"cliproxyapi","id":"cpa-1","pid":4400,"ports":[8317],"allInterfaces":true,
             "sessions":["claude:…"],"management":"ok","observedAtUnix":0,
             "accounts":[{"provider":"claude","index":"…","state":"cooling","retryAtUnix":0,
                          "requestsLastHour":{"ok":12,"failed":1},"quotaObservedAtUnix":0,
                          "fiveHour":{"percent":42,"resetsAtUnix":0},
                          "sevenDay":{"percent":10,"resetsAtUnix":0}}]}]}
```

`proxies` is empty when no proxy runs. `accounts` is empty unless
`management` is `ok`. `id` is set when the proxy is a configured
provider; `pid` and `ports` are null for a remote one. A provider's
`url`, and an account's `label`, appear only with `params.details:
true`. A session gains `"via":"cliproxyapi"` or
`"via":"custom"` when it is routed (absent otherwise). When the Claude
usage check is skipped because Claude Code uses the proxy, `usage.claude`
is replaced by `{"skipped":"cliproxyapi"}`.

With no subscriber and a bar item or badge enabled, a light sweep
(processes and state files only) runs every 30 s. With neither, nothing
runs.

### Actions

- `agents.cleanup {session}`: SIGTERM to that session's leftovers.
- `agents.killOrphans {pids?}`: SIGTERM to listed orphans.
- `agents.stop {pid}`: one process.

All need `confirm`, list every pid with its name, port and age, and obey
architecture §5.4. A live agent process itself is never in a cleanup list.
Nor is a CLIProxyAPI process: it is a service the user runs, even when an
agent's shell started it, so it is never a leftover or an orphan.

CLIProxyAPI has no actions. mirqab does not reset a cool-down, refresh a
credential, enable or disable an account, or start a sign-in, although
the management API offers all of these.

### Page

- A summary line: sessions, how many need the user, leftovers' memory.
- One card per session: agent glyph and name, title, project, state pill,
  age, model and tokens when known; a list of its processes; "Clean up"
  when it has leftovers.
- "Left behind" and "Probably orphaned" groups, each with a button that
  opens the confirm dialog.
- A usage card when enabled: one bar per limit window with its reset time,
  refreshed at most every 5 minutes while the page is visible, with the
  time of the last reading.
- Sidebar badge: the `needsYou` count. A notification on a session entering
  `needs-you` is off by default (`config.agents.notify`).
- Pinnable card `agents.sessions`.
- A CLIProxyAPI card, shown only while the proxy runs. It holds:
  - where the proxy listens, with a warning pill when it listens on
    every interface;
  - the routed sessions;
  - with level 2 on, one row per account: provider glyph, the label, a
    state pill (active, cooling until HH:MM, quota until HH:MM, sign in
    needed, disabled), a bar for each limit window with its reset time,
    requests and failures in the last hour, and the age of the quota
    reading.

  With level 2 off, the card ends with one line, "Add it as a provider
  to see its accounts", which opens the Providers dialog. A routed
  session's card carries a small "via CLIProxyAPI" label. Pinnable card
  `agents.proxy`.
- A Providers button in the page header, opening the dialog described
  under "CLIProxyAPI", level 2.

### CLI and MCP

`mirqab agents [--json]`, `mirqab cleanup <session> [-y] [--dry-run]`,
`mirqab orphans [--kill] [-y] [--dry-run]`. MCP: `agent_sessions`,
`orphans` (read), `cleanup_agent_leftovers` (acts, plan 005's flow; the
calling agent's own session and ancestry are excluded). Bar item `agents`.
`mirqab agents` prints a CLIProxyAPI section (listen ports, routed
sessions, accounts by provider and index with state and limits, never a
label). `mirqab agents provider add cliproxyapi --url URL [--dry-run]`
reads the key from stdin, never from argv.
`mirqab agents provider list` shows ids, kinds, URLs and "key set".
`mirqab agents provider remove ID [-y] [--dry-run]` removes one. MCP
`agent_sessions` carries each proxy's status and accounts, without labels
or URLs. No MCP tool adds, reads or removes a provider.

Session events (`agent-start`, `agent-end`, with agent and project name
only) go to the `event` table for Trends.

## Rejected

- **Parsing transcripts in the background.** Private data read while
  nobody is looking, and CPU for nothing.
- **Refreshing an expired token.** That would change the agent's
  credentials on disk.
- **Talking to an agent's own control socket.** Not this app's interface
  to use.
- **Killing leftovers automatically after a timeout.** A long build looks
  like a leftover.
- **One generic "AI process" heuristic instead of adapters.** The formats
  differ too much, and a wrong guess kills the wrong thing.
- **Usage through a vendor's billing API with a pasted key.** A stored
  secret in this app's config. CLIProxyAPI is the owner's exception
  (2026-12-11). It is a service the user runs, and it offers no other
  way to read its accounts. Its key is entered in the Providers dialog
  and kept write-only in a 0600 state file, never in `config.json`.
- **A key file the user names.** This plan's first CLIProxyAPI design
  (2026-12-11), replaced the same day by the owner's dropdown and form.
- **The Secret Service (a keyring over D-Bus) for the key.** It needs a
  new crate (`oo7` or `secret-service`, architecture §13). Not every
  Hyprland setup runs a keyring, and the daemon can start before the
  session's keyring is unlocked, so it would hit a prompt it cannot
  show. Revisit if the owner asks.
- **An MCP tool to add or read a provider.** An agent could then write
  credentials into mirqab, or point it at a server of the agent's
  choosing.
- **Showing a saved key again.** Write-only is simpler to keep safe;
  Replace key covers a typo.
- **Reading CLIProxyAPI's `config.yaml` or its credential folder**
  (`~/.cli-proxy-api` by default; `config.example.yaml`,
  `oauth.auth-dir`). The config holds client keys and upstream API keys,
  and the folder holds every account's OAuth tokens. The management key
  is not in either in a usable form.
- **Reading `MANAGEMENT_PASSWORD` from the proxy's environment.**
  Environment values are never read (privacy rule 4).
- **`/usage-queue` (v8: `/observability/usage/queue`).** It pops records
  (`internal/api/handlers/management/usage.go:23-37`). Reading it would
  take them from the proxy's own management panel or any other consumer.
- **`/observability/usage/api-keys`.** Its reply is keyed by
  `base_url|api_key`
  (`internal/api/handlers/management/api_key_usage.go:57, 93`), so
  it would hand mirqab the upstream secrets.
- **The proxy's logs and request logs.** Request logs hold prompts and
  replies.
- **Finding the proxy by probing port 8317.** That is a network request
  nobody asked for. Detection is by process.
- **Reading `ANTHROPIC_BASE_URL`'s value from a process environment.**
  Privacy rule 4 allows names only. Settings files give the value for the
  usual setup; a value exported only in a shell gives "custom provider".
- **Using Claude Code's proxy client key.** No client route reports usage
  or quota, and the key is a credential mirqab has no use for.

## Tests and fixtures

`tests/fixtures/home-agents/` (a fake home, all synthetic):
`.claude/sessions/<pid>.json` in each state, `.claude/projects/…/*.jsonl`
with five short invented records, `.codex/sessions/…/rollout-*.jsonl` with
a filled `rate_limits`, a tiny `opencode.db` built by a script from SQL in
the repository, a `.gemini/` tree, an `.aider.chat.history.md`. Processes
added to `procs.tsv`: two Claude sessions (one ended, with a surviving
`vite`), a Codex session, orphan `tsserver`, and a long-running `cargo`
that must **not** be classed as a leftover. A stub `curl` returning a
usage reply.

For CLIProxyAPI the fixtures add:
- a `cli-proxy-api` process in `procs.tsv`, listening on 8317 on every
  interface in the fixture `proc/net/tcp6`;
- an established loopback connection to it from one Claude session;
- a stub `curl` that returns a synthetic `auth-files` reply. The reply
  covers a Claude account with quota signals, a Codex account in a quota
  cool-down, a disabled Gemini account and one needing sign-in. Every
  entry also carries `email`, `id_token`, `name` and `path` with made-up
  values, so the tests can show they never get through;
- a configured provider in the fixture `config.json`, and a fixture
  `secrets.json`, with a made-up management key;
- `.claude/settings.json` in the fake home with `env.ANTHROPIC_BASE_URL`
  set to `http://127.0.0.1:8317` and a made-up `ANTHROPIC_AUTH_TOKEN`; a
  project `.claude/settings.local.json` that points one session
  elsewhere; and a session whose environment has the name
  `ANTHROPIC_BASE_URL` and no matching settings.

| Test | Checks |
|------|--------|
| `crates/mirqab-core/tests/agents.rs` | Each adapter's sessions from fixtures; states; a missing or corrupt file degrades to process-only |
| same | Leftover and orphan classification, including the negative cases; a live agent process is never a cleanup target |
| same | **Privacy**: with `details` false no transcript file is opened (the `Root` test double records opens); the serialised stream contains no transcript text beyond the 80-character title; no environ value appears; the `curl` argv has no token (it is on stdin) and the log has none |
| same | Read-only: after a full run the fixture tree's checksums are unchanged |
| same | Usage off by default makes no request; on, at most one per 5 minutes; an expired token makes no second request |
| `crates/mirqab-core/tests/agents_proxy.rs` | Level 1: the proxy, its ports, `allInterfaces`, the routed session and the 10-minute mark; no process means no request and no socket opened to 8317; the proxy is never a leftover or an orphan |
| same | Level 2, **privacy first**: no provider means no request. `agents.provider.set` creates `secrets.json` at 0600, never touches `config.json` beyond the URL, refuses a symlinked or foreign-owned secrets file, and writes nothing with `dryRun`. The key appears in no `config.get`, `status`, `wouldDo`, `event` row, log, stream, CLI output or MCP reply. `provider add` takes the key from stdin and refuses `--key` in argv. Plain HTTP to a host that is not loopback is refused by Test and Save, and a hand-edited one gives `insecureUrl` with no request. The key is absent from `curl`'s argv (it is on stdin). `email`, `id_token`, `name` and `path` values appear nowhere in the stream, the CLI output or the MCP reply. `label` appears only with `details: true`. The request builder only ever produces the one GET |
| same | Provider: a session routed by settings is `via: cliproxyapi` with no connection open; the project file wins over the user file; the env-name-only session is `custom`; the made-up `ANTHROPIC_AUTH_TOKEN` appears nowhere in the stream, CLI, MCP or log; with the user file pointing at the proxy, the Claude usage check runs nothing (the stub `claude` and `curl` record no call) and `usage.claude` is `skipped` |
| same | Level 2: account states in priority order; Claude and Codex limits from signals; requests in the last hour from the buckets; 401, 404, a timeout and an undecodable reply each give their status; no request while the page is hidden; at most one in flight |
| `tests/test-ui-agents.sh` (`mirqab-ui --selftest agents`, plan 001) | Cards, the badge count, the cleanup dialog, the CLIProxyAPI card with level 2 off and on |
| `tests/test-cli.sh` | `agents`, `cleanup --dry-run`, `orphans` |

## Acceptance

1. A running Claude Code session and a Codex session each show with
   project, state and their child processes.
2. Ending a session that started a dev server moves that server to "Left
   behind" within a minute, and Clean up ends it after confirmation.
3. With usage off, `strace -f -e trace=openat` on the daemon (an owner
   check, by hand) shows no open of any credentials file.
4. The privacy and read-only tests pass.
5. With the tab closed and no badge, no agent file is read
   (`mirqab status` shows no `agents` subscriber).
6. With CLIProxyAPI running and an agent routed through it, the card
   shows where it listens and the routed session within 10 s. With a key
   file, it shows each account's state, and a Claude account's 5-hour
   bar matches the proxy's own management panel (an owner check).

## Checklist

1. Resolve every Unverified item by reading each agent's own
   documentation and a **scrubbed description** of its files (keys and
   types only). Write the findings into this plan. Drop an adapter to
   "processes only" where the format cannot be confirmed.
2. `crates/mirqab-core/src/samplers/agents/{mod,adapter,classify}.rs`.
3. `…/agents/adapters/{claude,codex,gemini,opencode,aider,cursor}.rs`.
4. `…/agents/{usage,actions}.rs`; `exec.rs` gains the stdin-config `curl`
   call if plan 017 has not added it yet.
5. `tests/golden/agents.json`; the fixtures and tests, privacy tests first.
6. CLI and MCP; bar item; sidebar badge; tray attention.
7. `crates/mirqab-view/src/tabs/agents.rs` (the view model and the tab's cards); `crates/mirqab-ui/src/tabs/agents/{mod,page,session_card,leftover_list,usage_card,sessions_card}.rs`.
8. Settings: the usage switch with the sentence explaining exactly what it
   reads and sends; the notification switch.
9. Append `agents.sessions` to the Home seed list.
10. CLIProxyAPI, as its own pull request after step 6, privacy tests
    first:
    - `…/agents/proxy/{mod,cliproxyapi}.rs`;
    - the fixtures and `agents_proxy.rs`;
    - the card (`crates/mirqab-ui/src/tabs/agents/proxy_card.rs`) and
      its view model;
    - the Providers dialog
      (`crates/mirqab-ui/src/tabs/agents/providers_dialog.rs`), with the
      sentence that says what the key unlocks and that mirqab only reads
      one list;
    - the actions `agents.provider.set`, `agents.provider.remove` and
      the request `agents.provider.test`; `act::write_secret` and the
      secrets file; the `provider` CLI commands.

    Step 1 covers its Unverified items too.

## Unverified

- Marker variables for Codex, Gemini CLI, opencode, Aider and
  `cursor-agent`: start each, then read the variable **names** of a child
  process. Record names only.
- The values Claude Code writes in `status` besides `idle`, and which one
  means "waiting for the user".
- Codex rollout record types and the `rate_limits` fields when filled
  (`primary.used_percent`, `resets_at` or similar).
- Gemini CLI and opencode session storage; Aider's history file names.
- Whether the Claude usage endpoint and header are still accepted; it is
  undocumented and may change. If it fails, the usage card says so and the
  feature stays off.
- CLIProxyAPI:
  - the executable's name on the development machine, and how the owner
    installed it (release archive, a package, or Docker);
  - whether the installed version serves `/v0/management/auth-files`
    with the fields used. They were read at `8aaf875`, and the project
    renames things across versions (the v8 configuration layout);
  - the values of `status` in an entry;
  - the Claude signal names besides `5h-utilization` and `7d-reset`, and
    the Codex ones, read from a real reply with values redacted;
  - whether a routed agent's connection stays open long enough for a 5 s
    sweep to see it;
  - under Docker: whether plan 007's container mapping finds the
    published port;
  - whether the owner's CPA is on loopback or behind HTTPS, so its URL
    passes the plain-HTTP rule;
  - how the owner points Claude Code at the proxy: `env` in
    `~/.claude/settings.json` (the case the plan reads), a project file,
    a shell export, or `claude --settings`;
  - Claude Code's precedence between user, project and local settings
    for `env`;
  - whether a routed transcript's `usage` counts are present and what
    the proxy put in them, and what `message.model` holds;
  - Codex pointed at the proxy (`model_providers` in
    `~/.codex/config.toml`) is not covered here. If the owner does that
    too, it is the same rule with Codex's file, added by owner decision.
