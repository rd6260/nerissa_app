# Nerissa: an operating system for Indian solo advocates (prototype)

"Jarvis for advocates." One Flutter app for desktop and Android, with five agents that use the **Claude Code CLI** as their LLM.

| Agent | What it does | Claude Code tools |
|---|---|---|
| **Nerissa** (Today screen) | Chief of staff. Knows every case, hearing and deadline. Answers questions, writes the daily brief, and **acts**: adds reminders, completes tasks, updates hearing dates. | Read/Glob/Grep over the Nerissa folder |
| **AI Clerk** | Takes a CNR / diary no., fetches the case from the court portal, downloads documents into a folder for the case, sets hearing, prep and deadline reminders, and writes a cited case brief. | Read/Glob/Grep in the case folder |
| **Document analysis** | Q&A over a case's documents in any Indian language, answered in the language you choose, with a file citation on every fact. | Read/Glob/Grep in the case folder |
| **Drafting** | Notices, applications, pleadings and client emails, in the advocate's own style (learned from a "My style library" of past drafts). Export to Word (.doc), email, copy. | Read/Glob/Grep (case + style library) |
| **Research** | Cited answers from primary sources. The app checks each source: it is marked "opened" only if the agent actually fetched that URL; anything else is flagged "verify before relying". | WebSearch, WebFetch |

## Architecture

```
 Desktop (Linux/macOS/Windows)                       Android phone
┌───────────────────────────────────────┐          ┌──────────────────┐
│ Flutter UI ──► LocalEngine            │   LAN    │ Flutter UI       │
│                 ├─ ~/Nerissa/db.json  │◄────────►│  └─ RemoteEngine │
│                 ├─ ~/Nerissa/cases/…  │ pairing  └──────────────────┘
│                 └─ `claude -p` agents │  code
│ HubServer (opt-in, :7420) ────────────┘
└───────────────────────────────────────┘
```

- `lib/core/claude_cli.dart`: runs `claude -p --output-format stream-json` with a Nerissa system prompt, an allow-listed tool set, `--strict-mcp-config` (none of your MCP servers) and `--no-session-persistence` (no transcripts in Claude Code). It streams text and tool use to the UI.
- `lib/core/engine.dart`: the local-first store, plus the agents. The UI only uses `call(method)` and `stream(method)`, so the desktop (`LocalEngine`) and the phone (`RemoteEngine`) share every screen.
- `lib/core/hub.dart`: the phone can't run Claude Code, so it pairs with the desktop over Wi-Fi. This is opt-in, and every request needs the pairing code.
- `lib/core/ecourts.dart`: **demo court connector** (see below).
- `lib/core/prompts.dart`: system prompts, including the anti-hallucination rules and BNS/BNSS/BSA awareness.

## Learning, memory and routines (after Hermes Agent)

| Feature | Where | How it works |
|---|---|---|
| Nerissa's tools over MCP | `lib/core/mcp_server.dart`, `engine_tools.dart` | A loopback HTTP MCP server. Each agent run gets a one-time bearer token that decides which tools it sees. Routines cannot schedule routines; research cannot edit cases. |
| Bounded memory | `lib/core/memory.dart` | `~/Nerissa/memory/ADVOCATE.md` (1,500 chars) and `PRACTICE.md` (2,500 chars). A frozen snapshot goes into every prompt. Writes are threat-scanned and refused when they overflow the limit. |
| Skills (procedural memory) | `lib/core/skills.dart`, `bundled_skills.dart` | `~/Nerissa/skills/<name>/SKILL.md`. Only the index goes into prompts; agents load a skill with `skill_view`. `skill_manage` refuses to patch a skill that was not viewed in the same run. Six legal skills ship with the app. |
| Learning loop | `lib/core/engine_learning.dart` | Runs queue up. A background reviewer (memory and skill tools only) runs after N tasks, or at once when the advocate edits a draft (a line diff of AI vs final) or corrects Nerissa. |
| Ledger and undo | `lib/core/ledger.dart` | Every memory or skill change is logged as JSONL with before and after. The Learning → Activity tab undoes any entry. |
| Curator | `SkillStore.curate` | Learned skills unused for 30 days are archived, never deleted. Bundled and advocate-written skills are exempt. |
| Recall | `lib/core/recall.dart` | Every run is stored in SQLite FTS5 (`learning/recall.db`), searched by `session_search` and by the Recall tab. Routine runs are ranked lower. |
| Routines | `lib/core/routines.dart` | Daily, weekday, weekly or one-off. Each runs as a fresh agent or a no-LLM portal sync, reports to the inbox and sends a desktop notification. Missed runs within 12 h are caught up. |
| Persona | `~/Nerissa/SOUL.md` | Opens every prompt; editable in Learning → Persona. |
| Deep research | Research screen toggle | Adds Claude Code's `Task` tool so sub-researchers work in parallel. |

## Run

Prerequisites: Flutter, and the Claude Code CLI installed and logged in (`claude` works in a terminal).

```bash
flutter run -d linux                      # desktop
flutter build linux --release             # → build/linux/x64/release/bundle/nerissa_app
flutter build apk --release               # → build/app/outputs/flutter-apk/app-release.apk
```

Phone: on the desktop, open **Settings → Phone access** and switch it on. Install the APK and enter the address and pairing code shown.

Environment overrides: `NERISSA_DATA` (data folder, default `~/Nerissa`) and `NERISSA_CLAUDE_BIN` (path to `claude`).

Try the Clerk with the demo CNRs `SCIN010184522025` (SC bail SLP), `DLHC010234562025` (GST writ) and `DLST020045672024` (maintenance, Hindi documents).

## Prototype limits / next steps

- **Court data is fictional.** eCourts/SCI pages are behind CAPTCHAs. The real path is the eCourts API on API Setu (registration needed). A live connector only has to return `PortalCase` from `fetchCase()`.
- Research uses the open web until a licensed corpus or data API is connected.
- Reminders are desktop notifications (`notify-send`) plus in-app lists. There are no push notifications on Android yet.
- Phone pairing is typed by hand. A QR code and HTTPS on the LAN are next.
- `.doc` export is Word-compatible HTML. Style samples are .txt/.md/.pdf (no .docx parsing yet).
