# usAIge

usAIge has native clients for macOS, iPhone, iPad, and Apple Watch. The Mac is
the trusted limit collector: it reads the local Codex app-server, Claude
desktop usage data, Cursor and Grok Build sign-ins already on the Mac, the AI
quota JetBrains IDEs and Windsurf save locally, the usage that nine more AI
tools report through their own CLIs, sign-in files, or local server, and paired
remote tools, then relays only normalized percentages and reset times to paired
iPhones.

## Roadmap

Product development follows three stages: establish the macOS MVP, extend the
experience to iPhone and Apple Watch, and then expand support for additional AI
tools. See [`docs/roadmap.md`](docs/roadmap.md) for the scope and boundaries of
each stage.

## Built with Codex and GPT-5.6

Codex powered by GPT-5.6 was the primary engineering collaborator used to turn
usAIge from a product idea into a working multi-platform system. The human
owner set the product direction, privacy boundaries, and final UX decisions;
Codex and GPT-5.6 helped execute and verify the implementation across the
Swift, SwiftUI, AppKit, WidgetKit, WatchConnectivity, and relay-server codebases.

In practice, Codex and GPT-5.6 were used to:

- Explore the repository, translate product requirements into implementation
  plans, and make coordinated changes across macOS, iOS, iPadOS, watchOS,
  widgets, and the web relay.
- Build the local Codex app-server JSON-RPC integration, including account and
  rate-limit reads, live `account/rateLimits/updated` events, multi-window quota
  normalization, reconnect behavior, and privacy-safe error handling.
- Design and implement the account-free Mac-to-iPhone pairing flow, revocable
  device credentials, normalized snapshot relay, session-status notifications,
  widgets, WatchConnectivity sync, and Apple Watch complications.
- Iterate on native Apple UX from feedback: the floating macOS usage rail,
  Settings flows, quota severity states, connection guidance, iPhone activity
  views, widgets, and Watch layouts.
- Generate and expand automated tests, diagnose build and concurrency failures,
  review diffs for regressions, package releases, and verify behavior with
  command-line builds and simulator/device-oriented checks.

This was not a one-shot code generation exercise. Development used an iterative
agentic loop: inspect the existing architecture, implement a focused change,
run the relevant tests and builds, review the result, fix failures, and repeat.
The commit and pull-request history preserves that progression.

## iOS app and widget

Open `usAIge-iOS.xcodeproj` in Xcode 26. The project contains:

- A native tab-based iPhone and iPad app with Usage, Activities, Connection,
  and Settings sections.
- Account-free pairing with an 8-digit, one-use code shown by the Mac.
- A device-scoped relay token stored in the iOS Keychain.
- An App Group JSON cache containing quota values only, never tokens.
- Small and medium home-screen widgets backed by the shared cache.
- Immediate foreground and pull-to-refresh updates plus APNs-assisted,
  best-effort background refresh scheduling.
- Finished-session, error, and permission-request alerts are enabled by default
  and controlled through iPhone notification permissions. A locally cached
  Activities inbox remains available, and selecting an alert focuses the
  matching event.
- Credential-free WatchConnectivity sync to the Watch app and watch-face
  complications.

Open **Settings → iPhone & Apple Watch Sync** on the Mac, create a code, and enter it in the
iPhone Connection tab. One Mac can issue separate revocable codes for multiple
iPhones. iOS controls the exact time granted to background tasks and widget
timelines, so the app shows saved data and its update age instead of promising
minute-exact background delivery.

Build the iOS app for Simulator with:

```bash
xcodebuild \
  -project usAIge-iOS.xcodeproj \
  -scheme usAIge-iOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest' \
  build
```

For device builds, select the same Apple development team for the app and
widget targets, register `group.com.richardq.usaige` as an App Group, and enable
Push Notifications plus the Remote notifications background mode.

### iOS privacy

- The channel and device identifiers are stored in the app sandbox. The
  device-scoped read token is stored separately in the iOS Keychain.
- The App Group cache shared with the widget contains normalized quota values,
  reset times, and refresh metadata, but never bearer tokens.
- The relay retains only the latest normalized snapshot until the Mac owner
  disconnects the channel. It receives no provider credentials, browser
  cookies, prompts, or account content.
- For session notification delivery, the relay retains at most the latest
  100 status events per Mac, and none older than seven days: event type, session title, workspace name, and
  timestamp. Disconnecting the Mac deletes that history with the channel.

## Apple Watch app and complications

The Apple Watch version shows every synced remote AI limit and provides
circular, rectangular, inline, and native quarter-curve corner complications.
Users configure sources on the Mac; only normalized quota snapshots are
relayed to iPhone and transferred to the Watch.

Open the combined project at `Apple/usAIgeApple.xcodeproj` to build the iOS app,
iOS widget, Watch app, and Watch widget together. Setup, supported watch-face
families, sync behavior, and device signing are documented in
[`Apple/README.md`](Apple/README.md).

## macOS app

usAIge is a native macOS floating AI usage rail. It shows real usage limits from the local Codex app-server, from local Claude desktop usage data and the Cursor and Grok Build sign-ins already on this Mac, and from remote AI tools you explicitly configure. When a limit has two windows, the inner ring shows its primary window and the outer ring shows its secondary window.

In the Modern interface, **Usage** lists installed AI tools with quota readings first. Installed tools that still need a sign-in or access to their limits appear under **Not connected**. Each tool’s summary shows upcoming resets and current work. Click its header for the full reset schedule, credits, and active sessions. Each card remembers its own choice.

Claude usage updates automatically from reports on this Mac. Between reports, the Usage card shows when Claude last reported each still-open window. For a disconnected Cursor card, open Cursor and complete sign-in. usAIge rechecks when you return.

Open **Devices → iPhone & Watch**. The pairing card under **How it works** lets you enable sync, then shows a one-time code you can copy to pair an iPhone. Each dock below has an iPhone slot and an Apple Watch slot, visible even before the first pairing. If an older connection has no recorded phone, **Choose iPhone…** groups the devices on this Mac.

macOS can notify you whenever a primary or secondary usage window crosses a new 5% used boundary. Selecting the notification brings the live limits rail forward.

The panel stays above ordinary windows, starts at the bottom-right, and remembers its position per display. Hover over any row to reveal its usage name, remaining percentage, localized reset date, and plan details. Clicking a tool logo opens its installed app or web experience.

While idle, the panel surface is fully transparent and every visible control is shown at half its configured opacity. Hovering anywhere over the rail restores the surface and full configured opacity.

### Unreleased macOS release notes

After updating, Antigravity and Oh My Pi switch off, including for existing users.
Their limits disappear from the rail until you turn each reader on in **AI Tools**.
Oh My Pi's Google accounts stay hidden when its reader is on.

## macOS requirements

- macOS 11 or later on an Apple-silicon Mac.
- Swift 6.2 and Xcode 26 for source builds.
- For local Codex limits: the ChatGPT or Codex macOS app, or a `codex` executable on `PATH`, with an existing Codex-managed ChatGPT sign-in.
- For Claude limits: the Claude desktop app with its existing sign-in, installed before or after usAIge. usAIge reads its recorded usage in the background without setup, an extension, or a Claude Code session. The optional usage extension can fetch fresh readings every five minutes while its Claude Code subscription session's engine remains active, and holds a background task so Claude Desktop keeps one such engine running. usAIge never opens Claude's Usage page, brings Claude forward, offers sign-in, or reads Claude's passwords, keys, tokens, or cookies to refresh usage. The Usage card dates older readings and removes each window when it resets.
- For Cursor limits: the Cursor app installed and signed in on this Mac.
- For Grok Build limits: the Grok Build CLI signed in with `grok login`.
- For JetBrains AI credits: a JetBrains IDE (or Android Studio) signed in to JetBrains AI that has used AI Assistant at least once.
- For Windsurf limits: Devin Desktop (Windsurf's new name) or Windsurf, signed in and opened at least once.
- To see Antigravity limits, turn on Antigravity in **AI Tools** and keep the signed-in app or `agy` running.
- For GitHub Copilot limits: the GitHub CLI signed in with `gh auth login`, and Copilot turned on in **AI Tools**.
- To see Kiro, Amp, or Muse Code limits, install the corresponding CLI (`kiro-cli`, `amp`, or `muse`) and sign in.
- To see Oh My Pi limits, sign in with `omp` and turn on Oh My Pi in **AI Tools**.
- For Command Code, Cline, or OpenCode Go limits: that tool's CLI login (`cmd login`, `cline auth`, or `opencode auth login` with OpenCode Zen).
- For remote limits: a compatible adapter that can claim a one-time usAIge pairing code and upload normalized limits.

Each tool's ring also breathes while that tool has an agent session running, turns green when a session finishes, amber when one is waiting on you (for Claude Code, a question or a plan awaiting approval; permission prompts leave no record on disk), and pink on an error; clicking the ring opens the tool and settles the light. The signals are read locally: Codex through its app-server, Claude Code from the record types at the end of its session transcripts in `~/.claude` (never the text), Cursor from the conversation status fields in its own state database, and Grok Build from its unified log. Paired iPhones and the Watch show the same per-tool session status.

usAIge uses the bundled Codex executable from the ChatGPT/Codex application when available. It does not implement a second account login.

## Build and run macOS

```bash
swift test
swift run usAIge
```

The development executable runs as a regular macOS app. Stop it from the launching terminal with Control-C.

### Keyboard shortcuts

When usAIge is the active app:

| Shortcut | Action |
| --- | --- |
| ⌘N or ⌘0 | Open or restore the main window |
| ⌘1 | Overview |
| ⌘2 | Usage |
| ⌘3 | CPU |
| ⌘4 | Memory |
| ⌘5 | Storage |
| ⌘6 | Clean |
| ⌘7 | Branches |
| ⌘8 | Worktrees |
| ⌘9 | iPhone & Watch |
| ⌘R | Refresh usage, session status, and the visible workspace |
| ⌘, | Settings |
| ⌘W | Close the current window |
| ⌘M | Minimize the current window |
| ⌘H | Hide usAIge |
| ⌘Q | Quit usAIge |

The number shortcuts follow the Modern sidebar on macOS 14 or later.
In Classic, they open the corresponding sections, including the shared
Overview and Branches & Worktrees sections. Find the shortcuts in the View menu.
The floating rail stays available when the main window closes, and the usAIge
menu-bar icon also offers Refresh.

## Package the application

```bash
scripts/package-app.sh
open 'dist/usAIge.app'
```

The script creates an ad-hoc signed application at `dist/usAIge.app`. Ad-hoc signing is suitable for local development but is not a substitute for Developer ID signing and notarization for public distribution.

The packaged application includes the custom usAIge icon in Finder, the Dock, Spotlight, and other macOS surfaces.

## Install the public alpha

Download `usAIge-0.2.39-alpha.dmg` and its checksum from the website. Open the disk image, then drag `usAIge.app` onto the Applications shortcut.

The floating Mac panel is narrower, leaving more room for your work while keeping quota labels and reset times in view. Choose **Check for Updates** from the menu bar to open usAIge Settings and start a check immediately. The **Software updates** row scrolls into view and shows the result. Use **⌘1–⌘9** to switch pages.

This alpha is ad-hoc signed and is not notarized because the project does not yet have a Developer ID Application certificate. On first launch:

1. Open the Applications folder.
2. Control-click `usAIge` and choose **Open**.
3. Click **Open** in the confirmation dialog.

macOS remembers that choice for later launches. A future Developer ID-signed and notarized release will remove this one-time step.

To build and verify the installer locally:

```bash
scripts/package-dmg.sh
(cd dist && shasum -a 256 -c usAIge-0.2.39-alpha.dmg.sha256)
```

For headless packaging, reuse the layout from a trusted previous installer:

```bash
scripts/package-dmg.sh --headless --template /absolute/path/to/trusted-previous.dmg
```

The packager preserves executable permissions and checks the app inside the compressed DMG. Before publication, copy that app into a temporary Applications folder and verify that it launches; matching checksums and a valid code signature alone do not establish that it can launch.

## Usage data

### Local Codex

usAIge starts `codex app-server` locally and uses its documented JSON-RPC methods:

- `initialize`, followed by the `initialized` notification.
- `account/read` to detect the existing account.
- `account/rateLimits/read` for all available rate-limit buckets.
- `account/rateLimits/updated` for live changes.

The app prefers `rateLimitsByLimitId` and falls back to the legacy single `rateLimits` bucket. It reads both the primary and secondary windows for each bucket and never estimates a missing limit.

### Local Claude, Cursor, and Grok Build

Claude usage comes from the local usage extension report, desktop history,
or validated HTTP-cache responses. usAIge reads those files automatically;
it never reads a Claude password key, Keychain item, OAuth token, or cookie
store, and makes no authenticated Claude usage request.

The included [Claude usage extension](Integrations/ClaudeUsageBridge/README.md)
runs inside a Claude Code subscription session. Claude supplies an opaque
authorization handle and performs its own first-party usage requests. The
extension refreshes at session start and every five minutes while idle,
independently of Desktop's tray polling. Only filtered usage figures, reset
timestamps, organization identity, and collector status are written to
`~/Library/Application Support/usAIge/claude-usage/`. Failed requests retain
their previous observation time, and account switches invalidate old reports.
The host session's engine must remain running; its timer stops if Claude
ends that engine. Claude Desktop does not idle-pause or memory-evict a
session that runs a background task, so after its first report one collecting
session on the Mac holds a silent keep-alive task, coordinated through a
lease in the same folder. That session stays in memory until it is stopped,
archived, or Claude quits; other sessions pause normally. The task goes
through Claude's normal permission check. usAIge expires old reports rather
than treating them as fresh after the collector stops.

usAIge checks Claude's local usage files every five seconds, whichever app was
installed first, including while other providers wait on a network retry.
These checks run without opening Settings or the Usage page, switching Claude
pages, reopening Code sessions, or bringing Claude to the front. A new native
reading or extension report appears on the next automatic tick. Before Claude
records its first reading, usAIge waits for one.

Background file checks cannot make Claude produce a new reading. If Desktop
pauses its own usage poller, the extension's held engine continues fetching
usage. If that engine is also stopped, usAIge waits for
Claude to produce fresh data through normal use. After 30 minutes, the local Usage card labels the last confirmed percentages
with their observation time. Each window disappears at its recorded reset.
The rail, notifications and paired devices use fresh observations only.

Cursor and Grok Build reuse the sign-ins their own clients already store on
this Mac. usAIge holds those credentials in memory only for usage requests;
it never writes, logs, relays, refreshes, or rotates them.

| Tool | Sign-in read | Usage source | Buckets |
| --- | --- | --- | --- |
| Claude app (local) | None | Usage-extension report, `~/Library/Application Support/Claude/plan-usage-history.json`, and validated native usage-cache responses | **All models** (5-hour inner ring, 7-day outer ring), with exact reported reset times and any reported model-scoped limits |
| Cursor | `cursorAuth/accessToken` in Cursor's own state store | `api2.cursor.sh` `DashboardService/GetCurrentPeriodUsage`, the request the editor makes for Plan & Usage | **Cursor models** and **Other models** for the current billing cycle, or the blended included-usage percentage when the split is not reported |
| Grok Build | `~/.grok/auth.json` (or `$GROK_HOME/auth.json`) | `grok.com` credits configuration and task usage, the requests Grok Build makes for its own usage view | Included credits for the current cycle, plus task limits when the account reports them |

Cursor's plan label comes from its live `auth/full_stripe_profile` account
endpoint on each usage refresh, because the editor's locally cached membership
can remain unchanged after cancellation. If that lookup is unavailable, usAIge
omits the plan label while still showing the current usage.

Cursor and Grok Build poll their account endpoints every two minutes,
with automatic back-off after any failure and a longer pause after an HTTP
429. A manual refresh may run sooner but never faster than a per-tool floor. A
source that is waiting on something, such as a slow network request, never
holds up the others; the rail keeps showing the
last known values and picks up the answer on the next cycle.
The endpoints are the ones each vendor's own client uses; they are not
publicly documented contracts, so a provider change can pause a tool until
usAIge is updated. When that happens the rail keeps the last accepted values
and marks them stale rather than inventing numbers.

usAIge checks Desktop's local HTTP cache for a validated usage response
for the most recently recorded organization. A live reading must be at most
30 minutes old. Its server percentages and reset timestamps can advance an
older history observation for that same organization; stale history numbers
are never substituted for a current response. Future, conflicting,
unsupported, expired, or incomplete responses are ignored. Without an accepted
cache response, recent desktop history supplies percentages without reset times.

**AI Tools** says **Connected · Claude app cache on this Mac** when that
validated cache supplies limits. History-only readings have no reset times:
their recording time is not a quota reset time. usAIge never estimates a
reset from usage drops or fixed window lengths. When no accepted source
reports a reset, the countdown shows **—** and the status says **Reset times
unavailable**. Keep Claude open so it can refresh its own usage data.
No sign-in or **Detect** action is required. usAIge picks up new local readings
on its next automatic tick and retries when no current data is available.
When a current extension report supplies limits, **AI Tools** identifies the
Claude usage bridge. Its timer continues when Desktop pauses its normal usage
poller, as long as the host engine remains active. Without an active extension
engine, usAIge continues checking local files for fresh native readings.
usAIge itself never sends a usage request. Missing or expired data remains
unavailable.

If Claude Code uses an API key helper, the desktop app still supplies the
Claude plan readings; usAIge does not access that helper or its credentials.

Grok Build's sign-in is a six-hour token that only its CLI renews. When it has
expired, usAIge runs `grok models` without a terminal so the CLI refreshes its
own auth file, at most once every ten minutes, and never touches the refresh
token itself.

### JetBrains AI and Windsurf

JetBrains AI and Windsurf need no sign-in from usAIge and no network request:
usAIge reads the quota each tool's own app already saved on this Mac, on every
automatic tick, and writes nothing.

| Tool | File read | Buckets |
| --- | --- | --- |
| JetBrains AI | `options/AIAssistantQuotaManager2.xml` under `~/Library/Application Support/JetBrains/<IDE>` or `Google/<Android Studio>`, from the IDE that saved it last | **AI credits** used of the period's allowance, with the refill time and period length the IDE saved |
| Windsurf | The saved-plan rows of `~/Library/Application Support/Devin/User/globalStorage/state.vscdb` (Devin Desktop) or `Windsurf/…` (Windsurf), opened read-only, whichever changed last | **Plan quota** (daily inner ring, weekly outer ring), a free plan's **Messages** pool, or older plans' **Messages** and **Flow actions** allowances |

The IDE saves its quota when it asks JetBrains for it, and Devin Desktop saves
its plan when it launches, so these readings can be hours old. A reading whose
refill or reset time has passed belongs to a window that no longer exists, so
usAIge leaves it out and **AI Tools** asks you to open the tool to update it,
instead of showing old numbers as current. Where these files live and what their
fields mean was learned from the documentation of
[ClaudeBar](https://github.com/tddworks/ClaudeBar) (Apache-2.0); usAIge's
readers are its own code. [More AI tools](docs/more-ai-tools.md) lists the other
tools ClaudeBar reads and why they aren't built in.

### Tools read through their own CLI, sign-in file, or local server

| Tool | What usAIge reads | Buckets |
| --- | --- | --- |
| Antigravity | Off until turned on in **AI Tools**. Its private local language server is outside Google's supported ACP interface. | **Gemini** and **Claude & others** (5-hour inner ring, weekly outer ring), **Gemini Argon** weekly, or per-model quotas on older builds |
| GitHub Copilot | Off until turned on. `gh auth token`, sent only to GitHub's `copilot_internal/user` endpoint | **AI credits** for the month, plus any other limited Copilot quota, with GitHub's reset date |
| Kiro | `kiro-cli acp`'s `_kiro/account/getUsage` | **Plan credits** with the billing-cycle reset, and each bonus-credit grant |
| Amp | `amp usage --no-color` | Each capped credit line (**Free**, …). They refill gradually, so they have no reset time |
| Muse Code | `muse usage --json` | **Muse Code** session (inner ring; Muse doesn't state its length) and weekly (outer ring), with Muse's tier |
| Oh My Pi | Off until turned on in **AI Tools**. Then usAIge runs `omp usage --json`, which can query Google's internal API for Google accounts. | Limits for non-Google accounts (**Claude**, **Codex**, …), named by provider and order |
| Command Code | The API key `cmd login` saved in `~/.commandcode/auth.json`, sent only to `api.commandcode.ai` | **Plan limits** (5-hour, weekly) and **Credits** when the plan states an allowance |
| Cline | The login `cline auth` saved in `~/.cline/data/settings/providers.json`, sent only to `api.cline.bot` | **Plan limits** (5-hour, weekly) and **Monthly** |
| OpenCode Go | The OpenCode Zen key in opencode's `auth.json`, sent only to `opencode.ai` | **Plan limits** (5-hour, weekly) and **Monthly** |

Antigravity, Oh My Pi, and GitHub Copilot are off by default. Google supports
only the Agent Client Protocol (ACP) for external Antigravity clients and told
T3 Code that using its internal APIs can flag an account. Antigravity's reader
connects to the running app on `127.0.0.1`, where it accepts the local server's
self-signed certificate and disables redirects and proxies. The Oh My Pi reader
hides Google limits after `omp` runs, so enabling it still allows `omp` to make
its Google requests. Turning on Copilot lets usAIge ask `gh` for a sign-in that
also covers your repositories. [T3 Code's account of Google's guidance](https://github.com/pingdotgg/t3code/pull/43026)

CLIs are found in `PATH` and in the
usual install folders (`~/.local/bin`, `~/.bun/bin`, `/opt/homebrew/bin`,
`/usr/local/bin`), since an app opened from the Finder doesn't see your shell's
`PATH`. Tools that start a process are polled every three to five minutes.
**AI Tools** always lists the three opt-in readers so you can turn them on.
Most other readers appear when their tools are found on this Mac.

Claude reports several weekly buckets. The rail shows **All models** by
default and keeps the others available under **AI Tools**, mirroring
how the Codex buckets are handled. A weekly limit scoped to one model (Claude
lists it as, for example, **Fable**) is often the one that actually gates a
heavy session, so turn that bucket on if you want the rail to warn about it.

### Remote AI tools

Connect a remote source from **Settings**:

1. Open **AI Tools → Connect AI Tool**.
2. Click **Create Connection** to generate an 8-digit, one-use code.
3. Copy the connection instructions into Codex, Claude Code, or another compatible adapter. The tool claims the code and stores its revocable upload credential locally.
4. When the first normalized limit snapshot arrives, usAIge shows the paired tool automatically. Revoke it from the same screen at any time.

This is the same pairing model used by iPhone Sync: short-lived codes, separately revocable devices/tools, and no account password inside usAIge. The old connection-link, endpoint editor, and pasted bearer-token flow have been removed.

The adapter must use an official provider API or documented local command. Consumer plans that do not expose machine-readable current remaining limits cannot be connected safely; usAIge does not scrape provider websites or reuse browser sessions.

#### Upload contract

After claiming the code, the relay returns an `uploadURL` and `writeToken`. Upload with `Authorization: Bearer <writeToken>` and this body:

```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-07-19T12:00:00Z",
  "limits": [
    {
      "id": "requests",
      "name": "Requests",
      "planType": "Pro",
      "primary": {
        "remainingPercent": 58,
        "windowDurationMinutes": 300,
        "resetAt": "2030-01-01T00:00:00Z"
      },
      "secondary": {
        "remainingPercent": 67,
        "windowDurationMinutes": 10080,
        "resetAt": "2030-01-07T00:00:00Z"
      }
    }
  ]
}
```

Contract details:

- `id` and `name` are required stable strings. `planType` is optional.
- `primary` is required for a displayed limit. `secondary` is optional; include it when the provider has another quota window.
- Each window must provide `remainingPercent` as a JSON number in `0...100`.
- `windowDurationMinutes` is an optional integer. Common values include `300` for five hours and `10080` for seven days.
- `resetAt` is an optional ISO-8601 timestamp.
- Unknown fields and provider credentials are rejected. A malformed upload cannot replace the last accepted snapshot.

#### Remote limits and safety

- Pairing codes expire after 10 minutes and can be claimed only once.
- Each paired tool receives its own write-only credential and can be revoked independently.
- The relay receives only normalized display metadata and quota windows. Provider credentials remain with the adapter.
- The Mac polls paired snapshots on the normal remote refresh cadence and relays the combined visible view to paired iPhones.

## Settings

Open **Settings** at the bottom of the main window’s sidebar, use Command-comma, or use the gear button on the rail. Settings opens as a page on macOS 14 and later and as a native Settings window on older systems. Available preferences include:

- Active AI tool visibility, and the rail order of tools by dragging them, or with **Move Up** and **Move Down** in a row's Control-click menu, in **AI Tools**.
- Quota visibility and vertical ordering within a tool.
- Connecting remote AI tools with one-time pairing codes and per-tool revocation.
- Floating panel text size, opacity (0–100%), and scale (0.5×–1.5×). The panel fits its width to the text.
- The app language under **Display → Language**. Choose **System Default**, **English**, or **简体中文**.
- Beside **More**, choose **Something I like** for the Classic interface or **Something new** to return to Modern.
- Independent menu bar and Dock icon switches. Click the menu bar gauge for **Open usAIge**, **Show Floating Panel**, **Refresh**, **Settings…**, and **Quit usAIge**.
- Optional automatic launch when you log in to your Mac.
- Automatic update checks, local new-version notifications, and one-click in-app updates.
- A native, account-free feedback form that records the message and basic app/system context on the usAIge server.
- Local usage-limit notifications at each new 5% used boundary.
- Always-visible behavior while usAIge is running, including after sleep and wake.

Drag the panel by its background. Its safe position is stored separately for each display. If a display disappears, the panel is clamped onto an available screen the next time it is positioned.

The built-in Codex, Cursor, Grok Build, Copilot, Command Code, Cline, and OpenCode Go sources reuse existing sign-ins; Kiro, Amp, Muse Code, and Oh My Pi report through their own CLIs; Antigravity answers on this Mac while it runs; and Claude, JetBrains AI, and Windsurf read only local usage data; **AI Tools** shows each one's connection state. Other tools appear only after a paired adapter uploads valid normalized usage data; usAIge does not scrape provider websites or invent missing values.

## Branches and worktrees

The rail shows what your AI tools are working on, without opening anything:

- **CPU** shows the percentage of time all cores spent running work, sampled every two seconds. Hover over the floating CPU ring for the last ten minutes and the current user, system, and idle shares. The same chart and segmented bar appear on **Overview** and **Running → CPU**.
- **Memory** shows used physical RAM and swap as a share of installed RAM plus allocated swap. Hover to see RAM and swap separately, along with the AI sessions and processes usAIge can measure.
- **Storage** shows disk fullness and free space. Hover to see the breakdown last measured in Branches and when it was measured.
- The Memory and Storage cards in **Overview** and the corresponding detail pages chart ten minutes of memory in use (RAM plus swap) and free disk space. Disk space is sampled once a minute.
- Each part of a trend uses the status recorded at that time. Green, amber, and red represent normal, warning, and critical. CPU changes at 70% and 90% busy, storage at 90% and 95% full, and memory follows macOS memory pressure. Gray indicates an unknown status.
- Hovering a tool's row adds the same work list for that tool to its limits card, with that tool's memory.
- A card stays open while the pointer is on it, so a long list can be scrolled.
- Clicking Memory or Storage opens its resource details.

The AI process breakdown counts each tool's app and helpers plus processes running in its session folders. Each process is counted once. The rail reads the process list and each session's `.git/HEAD` every 10 seconds. In a folder macOS protects, it uses the branch the session's own log last recorded. Cursor and Grok Build do not record one.

Overview shows system readings and totals from projects already scanned. To include a protected project folder, open **Clean** or **Storage** and click **Scan Project** under **Project Folders**. macOS asks for access if needed. usAIge scans the selected project for the rest of that launch. Use **Add Folder…** to choose a project that isn’t listed. Storage scans skip the Pictures folder and photo libraries.

On macOS 14 and later, launching usAIge opens its main **Overview** window. Clicking its Dock icon restores that window. Login and background launches keep the rail available without opening the main window. **AI tools usage** appears first as a compact adaptive grid with equal-size cards and grouped quota windows. **Local workspace usage** contains the complete memory and storage ocean, **Scan for Cleanup…**, and Recently Deleted recovery for Git work. Weather controls sit beside the ship selector. Cleanup progress and results open in a popup and remain available after hiding the popup or closing and reopening the main window. **Branches and Worktrees** has status tabs with **All** selected initially and a visible **Rescan** button. The sidebar jumps to Overview, Resources, and Branches and Worktrees, and opens **Settings** as a page in the main window. When a newer compatible build is available, an **Update** button appears above Settings. Click it to see download and installation progress in that same spot. Command-comma also opens Settings, which contains **Read Everything Again** and **Add Folder…**. Search and project filtering remain in the overview toolbar. Legacy Cleanup commands focus local storage.

The **Local workspace usage** section in Overview shows Memory or Storage as an interactive sailing ocean. The **Memory…** and **Storage…** menu commands and resource rail clicks also open this integrated Overview. Its colored usage layers are the actual moving water beneath the ship, with names and byte counts directly on the waves. Click a water layer, its legend, or the layer menu to inspect its existing details. The ship drifts gently around the center while staying fully inside the view. Memory and Storage remember their own ship choices, also shown in the rail’s miniatures. Branch search, project filters, expanded rows, and resource selections share the same Overview state. The Branches and Worktrees section uses All, Running, Needs a look, and Safe to clear tabs with counts; selecting a tab shows that category and keeps the selection during refreshes.

In the resource window, **Automatic** weather follows the selected resource’s observed condition. Memory uses macOS system memory pressure, independently of the AI-process footprints: normal is Sunny, warning is Rain, critical is Storm, and an unavailable reading is Cloudy. Storage uses actual free space: more than 20% is Sunny, at most 20% is Cloudy, at most 10% is Rain, and at most 5% is Storm. The status appears beside the weather control. Clearing previews change estimated layer amounts without forecasting healthier weather.

The narrow rail retains its decorative random **Automatic** cycle. Each shuffled cycle includes Sunny, Cloudy, Rain, Thunder, Storm, Typhoon, Snow, and Night, with no immediate repeat. Each condition lasts a random 90–180 seconds, followed by a six-second sky and water blend. A manual condition pins that weather until **Automatic** is selected again, using the window’s weather control or the rail’s **Sailing weather** context menu. Neither view uses location forecasts.

**Thunder** adds sparse, distant lightning as a visual effect without sound. **Typhoon** adds rotating cloud and rain bands, spray and foam, and the strongest seas. **Pause** and Reduce Motion hold the scene’s weather mixture; Reduce Motion also disables lightning. Hidden or covered scenes stop their clock. Weather uses the existing scene clocks and resource monitor without an additional polling timer. The rail uses a slower animation clock and cached ship images.

The selected layer’s existing detail cards remain below the ocean. The resource view reads this Mac only: it never fetches, never calls GitHub, and sends nothing to the relay, your iPhone, or your Watch. Its repository scan runs only while the window is open, and closing it stops that scan.

The cruising ship has the same unsinkable behavior as the liquid toy: the visible wave supports its hull, it rights itself after tilting, and its keel stays in the water without the ship sinking or capsizing. Drag the water, press **Shake**, or move the window to stir it. The rail has **Shake the sea** in its context menu and responds when dragged. All eight weather scenes have their own shared water and buoyancy profile: Typhoon is the roughest, while Snow and Night have calmer seas.

Sailing and usage share one view. Switching between Memory and Storage changes the ocean’s layers and ship without replacing the window or losing its search and review state. **Shake** moves the water without changing the readings.

The **Ship** menu groups 47 stylized One Piece miniatures by crew and region, alongside the 12 classic ships. The fleet includes Going Merry, Thousand Sunny, Oro Jackson, Moby Dick, Red Force, Polar Tang, Victoria Punk, Queen Mama Chanter, Thriller Bark, Baratie, and the Straw Hat Grand Fleet. Each model has its own hull, figurehead, and deck details and is fitted to stay inside the view while rolling. See the [fleet catalog](docs/one-piece-fleet.md) for the full selection.

The classic ships have sculpted, tapered hulls, curved sails and rigging, shaped decks and cabins, and more detailed windows, railings and fittings. They share the fleet's moving-part animation and the sailing scene's exact waterline.

All 59 ships have animated parts: fluttering sails and flags, turning propellers and paddle wheels, rowing oars, drifting steam, and moving figureheads or creature details. Ships loop while the Branches scene is visible. Rail miniatures animate on hover using cached frames. Closing, hiding, or covering the view stops its clock; **Reduce Motion** restores still poses.

- **Memory** separates swap from physical RAM. Its physical-memory categories show AI tools, repository processes, and the estimated share used by other apps and macOS. Selecting a tool lists its work. Recently active sessions remain listed even when there is no process to measure.
- **Storage** separates **Worktrees**, **Build cache**, **Tool storage**, **macOS and apps**, and **Free space**. Select a layer to see its relevant folders or explanation.
- **Storage → Clean** opens the same **Clean** page as the sidebar. The sidebar shows the estimated space you can reclaim. Clean lists the measured generated folders and finished worktrees with their paths and sizes. A folder inside a removable worktree counts once in the sidebar total.
- In Classic, **Scan for Cleanup…** looks for generated files in main checkouts, linked worktrees and added project folders. It also checks known tool locations for Xcode build intermediates and indexes, npm downloads, and the Claude code cache. **Largest Folders** shows measured paths by size. To clean a generated folder, select it, choose **Review Deletion…**, then confirm **Delete Permanently**. usAIge checks each folder again before removing it and reports available space before and after.
- The **Worktrees** layer groups cards under **Needs a look** and **Safe to clear**. Needs a look includes work that exists only on this Mac, work that isn't on main yet, and finished folders with ignored contents usAIge could not verify as generated, such as a nested `.env`. Opening a card lists the commits and uncommitted files that would be lost. A copy of a project that another copy has replaced and nobody has used for a week shows as one card. Safe to clear contains verified merged or empty branches and worktrees nothing runs in, biggest first.
- **Preview worktree removal** shows the estimated effect of the default Git cleanup selection. **Clear…** beside Safe to clear reviews the worktrees and branches shown under the current search and project filter.

Each card is named by what the work was: the session's title, else its own newest commit, else its folder, with the repository and branch underneath. Search finds a card by any of these, and the project buttons show one project, counting clones of one remote as one project. **Show in Finder** and **Open in Terminal** open a card's folder.

The review groups what can go: merged or empty folders, merged branches with no folder, leftover records whose folder is gone, and merged folders used in the last 3 days, which start unticked. Each group opens to its rows, each with its own checkbox and **Show in Finder**. Starting cleanup opens a popup with progress and the current item. **Hide** returns to the overview, where **Show Progress…** reopens it. **Stop After Current Item** finishes the current item and leaves the rest alone. Stop and restore are direct controls. **Recently Deleted** expands inline to show individual Restore buttons. Closing the window lets an authorized cleanup finish; reopening it restores the same operation or its result. Background scans cannot replace cleanup progress, and the result stays visible until dismissed or another operation begins.

Each card's status says whether it's safe to delete:

| Status | Meaning | Delete |
| --- | --- | --- |
| **In use** | A process is running in the folder, or a session wrote to its log in the last 5 minutes | No |
| **Not saved** | Uncommitted files, a stash, or commits that exist only on this Mac | No |
| **Pushed** | Its commits are on a remote or another branch, but not on main as far as this Mac knows | Yes, unticked in the review |
| **Empty** | No commits of its own and no changes | Yes |
| **Finished** | Its work is on main and nothing is running | Yes |
| **Folder gone** | Only Git's record of the folder is left | The record only, unless it's locked |
| **Main copy** | The repository's main checkout or main branch | No |
| **Not checked** | In a folder macOS protects, or managed by iCloud | No |

Opening a card shows where it lives, what's running there with ports, memory, and start times, its related sessions, and the size of its build folders. APFS can share blocks between folders, so available storage can increase by less than the ocean’s preview. The **Tool storage** layer lists tool data including simulator runtimes, session history, and caches.

Merges are detected by content, so squash and rebase merges count without asking GitHub: a branch is finished when a commit that reached your local copy of main after the branch began has exactly the same patch, compared with `git patch-id --verbatim`. If you haven't fetched lately, a merged branch shows as **Pushed**, which is the safe direction. A squash merge with extra edits can also show as **Pushed** or **Not saved**, and so can every merged branch with a Git older than 2.39, which can't make that comparison.

**Delete** removes the folder with `git worktree remove` and deletes the local branch after a review. It rechecks ignored contents, Git state and activity before acting. **Undo** recreates the local branch and checkout from Git. **Recently Deleted** offers the same for two weeks, subject to Git retaining the commits. Rows with ignored contents that cannot be verified as generated start unticked, and ignored files are permanently lost if you confirm their removal. Stashes live in the shared repository and survive the delete.

Sessions are found from the logs of Claude Code, Codex, Cursor, and Grok Build, reading only each log's working folder, branch, and title fields, plus the session names Codex and Cursor keep for each thread. Tools without a log reader still show as **In use** while they have a process in the folder, but an editor with the folder open usually doesn't, because its process runs elsewhere. **No sessions found** doesn't prove a worktree is unused. Sizes come from `du`, so deleting files APFS shares with another folder can free less than shown. Projects in Documents, Desktop, Downloads, and iCloud Drive are skipped until you choose one to scan. For projects managed by iCloud, usAIge lists branches without reading working files, which can trigger downloads.

## Updates

The packaged app checks the public usAIge website at launch and every 30 minutes. When a newer build is published, macOS shows a local notification and Settings marks the update button with a red dot. Clicking the notification opens the release notes. Clicking **Update** downloads the DMG, verifies its SHA-256 checksum, validates the app bundle and code signature, replaces the installed copy, and relaunches usAIge. If the replacement fails, the previous copy is put back and relaunched. When the installed app carries a Developer ID team, the replacement must be signed by the same team. The manifest carries an Ed25519 signature from the release key: `scripts/generate-update-signing-key.swift` created the key once on the release Mac (keep `~/.config/usaige/update-signing-key` backed up; losing it breaks in-app updates), `scripts/package-dmg.sh` signs `update.json` with it on every release, and the public key pinned in `UpdateSigning.pinnedPublicKeyBase64` makes the app refuse unsigned or tampered manifests, so a compromised download host cannot push a different build. A manual **Check for Updates** action reports **You’re up to date!** after a successful check when no newer build exists.

## Magnet

Drop the rail within about 32 points of the left or right edge of a display and it snaps flush to that edge and stays docked there, per display, across relaunches. A docked rail slides off screen a moment after your pointer leaves it, leaving a two-point sliver, and slides back when the pointer pushes against that edge, the way the Dock does. In Modern, drag the rail sideways to switch edges. In Classic, drag the floating rail away from the edge to undock it.

## Usage-limit notifications

After the first successful usage read, usAIge asks for macOS notification permission. The first value for each limit establishes a quiet baseline; it does not generate catch-up alerts. Later live updates notify at newly crossed 5% used boundaries for primary and secondary windows independently. If one update skips several boundaries, usAIge sends one notification for the newest boundary instead of a burst.

When a quota resets, the new window starts its own notification cycle. Selecting a usage notification or its **View Limits** action reveals the floating limits rail. Denying notification permission does not affect live values in the rail.

## macOS privacy

- No browser cookies, cookie stores, or web pages are read. For Claude, usAIge reads filtered extension reports, `plan-usage-history.json`, and validated local usage-cache responses, never its sign-in, OAuth tokens, or Keychain item. Claude itself performs the extension's first-party usage requests with a host-owned opaque handle. Usage collection does not open Claude's Usage page, reopen Code sessions, or bring Claude to the front.
- No provider credentials are copied or stored by usAIge. The Cursor and Grok Build sign-ins already on this Mac are read into memory only to request each provider's current limits, and are never written to disk, logged, refreshed, or relayed.
- For JetBrains AI and Windsurf, usAIge reads only the quota each app saves (`AIAssistantQuotaManager2.xml`, and the saved-plan rows of `state.vscdb`, opened read-only). It reads no sign-in for them and sends no request.
- The Command Code, Cline, and OpenCode Go keys and the GitHub CLI token are held in memory only for that tool's own usage request. The GitHub CLI token is read only after you turn Copilot on. Kiro, Amp, Muse Code, and Oh My Pi are asked for usage through their own CLIs, whose output is parsed for limits and otherwise discarded; error messages never repeat it.
- The Mac relay credential is stored in an owner-only local application-support file. Each remote tool keeps its own write credential outside usAIge.
- No screen pixels are captured or inspected.
- The rail's work tile and the Branches window read Git repositories, AI session logs' working-folder, branch, and title fields, and process lists on this Mac only, and send none of it anywhere. It never reads transcript text or the contents of ignored files; opening a card reads commit subjects and the names of changed files, never what's in them. It changes a repository only when you press **Delete** or **Undo**.
- Preferences contain visual settings, bucket identifiers, and display positions; they do not contain remote-tool bearer tokens.
- Feedback is sent only when you press **Send Feedback** and contains the message plus the disclosed app/system context. The server keeps it for 180 days.
- Unsupported or malformed quota buckets are omitted rather than guessed.

## Visibility

The floating panel remains visible while usAIge is running, including across Spaces, full-screen apps, and sleep/wake. Use **Quit usAIge** in Settings to remove it.

## Troubleshooting

### “Open Codex to connect”

Start the ChatGPT or Codex app, confirm that it is signed in, then press the refresh button. The app searches these locations, in `/Applications` and then `~/Applications`, before checking `PATH`:

- `ChatGPT.app/Contents/Resources/codex-cli` (the entry point its `codex-package.json` names, normally `bin/codex`)
- `ChatGPT.app/Contents/Resources/codex` (older app builds)
- the same two paths inside `Codex.app`
- `/opt/homebrew/bin/codex`
- `/usr/local/bin/codex`

### A local AI tool is missing from the rail

Open **Settings → AI Tools**. The **Local AI Tools** list shows
each tool's state. Claude usage is checked automatically without a sign-in or
**Detect** action. Cursor may need its own sign-in refreshed; Grok Build uses
`grok login`. JetBrains AI appears once a JetBrains IDE has used AI Assistant,
and Windsurf once Devin Desktop or Windsurf has been opened signed in; reopen
either app when **AI Tools** says its saved numbers have reset. Antigravity
shows limits only while it runs. Copilot needs its switch in **AI Tools**
turned on. A CLI-based tool appears once its CLI is installed where usAIge
looks; **Detect** checks again at once. A provider
failure keeps the last accepted values while usAIge retries.

### Stale values

When the local app-server or network disconnects, usAIge dims the last successful values and retries with bounded backoff. Press refresh after connectivity returns for an immediate attempt.

### No usage limits available

The signed-in account did not return any supported rate-limit buckets. usAIge does not manufacture a percentage or reset time when the service omits it.

## Verification

```bash
swift package clean
swift test
scripts/package-app.sh
scripts/package-dmg.sh
codesign --verify --deep --strict 'dist/usAIge.app'
```

The automated suite covers quota normalization, JSON-RPC framing, account/rate-limit parsing, Claude Code, Cursor, Grok Build, JetBrains AI, Windsurf, Antigravity, Copilot, Kiro, Amp, Muse Code, Oh My Pi, Command Code, Cline, and OpenCode Go decoding and throttling, one-time remote pairing payloads, state recovery, countdowns, notification thresholds and routing, settings persistence, panel geometry, and severity thresholds.

The live smoke suite exercises this Mac's local usage sources and prints only
normalized limits. Running it opts into Antigravity's private local reader and
`omp usage` for the test, even when their **AI Tools** switches are off. If
those tools have Google accounts, the same account-flagging risk applies.

```bash
USAIGE_LIVE_LOCAL_TOOLS=1 swift test --filter LiveLocalTools
```

Add `USAIGE_LIVE_CLAUDE=1` to include Claude's local usage files, and
`USAIGE_LIVE_COPILOT=1` to read GitHub Copilot with the GitHub CLI's sign-in
whether or not it is turned on in **AI Tools**. A separate
cache smoke test verifies real reset timestamps with credential and network
dependencies explicitly blocked:

```bash
USAIGE_LIVE_CLAUDE_CACHE=1 swift test --filter ClaudeLocalCacheLive
```

Another reads the real repositories on this Mac, changes nothing, and prints only counts:

```bash
USAIGE_LIVE_BRANCHES=1 swift test --filter BranchesLive
```

## TODO

- Add the usAIge website link to Settings.
- Tune the main HUD glass-board opacity while the HUD is hovered.

## Contributing

Bug reports and pull requests are welcome on
[GitHub](https://github.com/RichardZhengQuan/usAIge).
[`CONTRIBUTING.md`](CONTRIBUTING.md) covers how to build, test, and send a
change, and [`SECURITY.md`](SECURITY.md) explains how to report a
vulnerability privately.

## License

usAIge is open source under the [MIT License](LICENSE). Codex, ChatGPT,
Claude, Cursor, Grok, JetBrains, Windsurf, Devin, Antigravity, GitHub Copilot, Kiro, Amp,
Muse, Oh My Pi, Command Code, Cline, and OpenCode are trademarks of their respective owners; their names
and marks in this repository identify the tools usAIge reads and are not
covered by that license.
