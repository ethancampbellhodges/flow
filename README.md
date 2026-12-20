# Flow

A visual companion to Claude Code's plan mode. Claude publishes a plan to Flow;
Flow shows it as slides, one idea at a time, reads it aloud with a local voice,
draws the Mermaid diagrams, and lets you pin comments to any bullet or diagram
node. Press **Revise** and Claude reads those comments and rewrites the plan.

Nothing leaves your machine except Claude Code's own API calls.

## The loop

```
Claude (your terminal) ──present_plan──▶ Flow shows the slides
                                              │
                              you pin comments to text and diagram nodes
                                              │
                                         press Revise
                                              ▼
                          Flow runs its own Claude session, which reads the
                          comments, rewrites the slides, and replies to each one
                                              │
                                              ▼
                            version 2 appears, changed slides badged
```

No copy-paste anywhere. Flow hosts its own Claude Code session over
`--input-format stream-json`, because Claude Code has no way to push a message
into a session you are already running.

## What is in the repo

| Path | What it is |
| --- | --- |
| `Sources/FlowCore` | The plan and comment model, shared by the app and the server, so the on-disk format cannot drift. |
| `Sources/FlowMCP` | `flow-mcp`, the stdio MCP server Claude talks to. |
| `App/` | The SwiftUI app. `project.yml` is the source of truth; the `.xcodeproj` is generated. |
| `skill/flow/` | The Claude Code skill that teaches Claude how to author slides and how to replan. |
| Speech | Supertonic-3 and Kokoro-82M, both on the Neural Engine, from [speech-swift](https://github.com/soniqo/speech-swift) (Apache-2.0). |

## Everything stays on your machine

One folder per plan, under `~/Library/Application Support/Flow/plans/`. A plan
is self-contained: copy the folder, back it up, zip it, move it.

```
2026-09-09-081258-add-the-review-loop-e99cef82/
  plan.json         the current version
  plan.md           the same thing, readable in Finder or with grep
  comments.json     what you pinned, and Claude's replies
  session.json      which Claude session revises this plan
  history.jsonl     append-only: everything that ever happened
  versions/
    v1.json         every version is kept, not just the last
    v2.json
    v3.json
```

`history.jsonl` is one JSON object per line, never rewritten:

```
12:12:58  v1  created           Created “Add the review loop” with 3 slides
12:12:58  v2  revised           Revised to version 2 — 3 slides
12:12:58  v2  slideChanged      Changed slide “Steps”
12:12:58  v1  commentAnswered   Claude answered a comment on “Steps”
12:12:58  v3  commentOrphaned   A revision removed the text a comment pointed at
```

So `tail -f`, `grep`, and `jq` all work on it, and the plan detail view in the
app shows the same record with a **Show in Finder** button.

## Setup

Needs macOS 15+, Apple Silicon, Xcode 26, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
./scripts/install.sh          # builds flow-mcp, installs the skill
claude mcp add flow --scope user -- "$PWD/.build/release/flow-mcp"
./scripts/install-app.sh      # builds and installs /Applications/Flow.app
```

## Two builds, on purpose

Flow is used to plan and build changes to Flow, so the copy you rely on must not
be the copy you are busy rebuilding.

| | Flow | Flow Dev |
| --- | --- | --- |
| Built as | Release | Debug |
| Lives in | `/Applications/Flow.app` | DerivedData |
| Bundle id | `com.flow.Flow` | `com.flow.Flow.dev` |
| Plans in | `~/Library/Application Support/Flow` | `…/Flow-dev` |

They run side by side and cannot see each other's plans: the library is chosen
from the bundle id, and the app passes `FLOW_HOME` to the MCP server it spawns
so the server writes where its own app reads. Rebuilding the dev app cannot
disturb a presentation running in the stable one.

Use the stable app to plan and build. Test the result in Flow Dev
(`open App/Flow.xcodeproj`, then Run). When you are happy with it,
`./scripts/install-app.sh` promotes it — it quits the running stable app first.

The first build compiles MLX's Metal shaders. If Xcode says the Metal toolchain
is missing:

```bash
xcodebuild -downloadComponent MetalToolchain    # about 690 MB, once
```

## Using it

Ask Claude Code to present a plan. It appears in Flow on its own.

| Key | Does |
| --- | --- |
| `→` / `Space` | Next point, then next slide |
| `←` | Back |
| `↑` `↓` | Whole slides |
| `1`–`9` | Jump to a slide |
| `S` | Speech on or off |
| `A` | Advance automatically when the narration ends |
| `⌘⇧M` | Comment on this slide |
| `⌘⇧C` | Show the comments sidebar |
| `Esc` | Close the presenter |

Click any bullet's speech-bubble button, or any node in a diagram, to comment on
just that thing.

Slide bodies take real Markdown: paragraphs separated by blank lines, bulleted
and numbered lists, block quotes and fenced code each render as their own block,
and a long prose slide scrolls.

## Speech

Settings → Speech → **Model Library** lists every voice model, what it costs in
disk, and how it actually performs. Install one, switch between them, delete the
ones you are not using. The app says which engine is really speaking, so the
system-voice fallback is never mistaken for the real thing.

Ratings in the library are measured on this machine, not taken from the model
cards — the published figures did not reproduce here.

| Engine | Default? | Voices | Measured on an M-series Mac |
| --- | --- | --- | --- |
| **Supertonic-3** (99M) | yes | 10 (F1–F5, M1–M5), 44.1 kHz | 0.9 s to first word; ~6x real time |
| **Kokoro-82M** | no | 54, 24 kHz | 1.5 s to first word; ~4x real time. Warmer voice. |
| System voice | fallback | macOS voices | Instant, and robotic |

Supertonic is about 1.7x quicker to the first word and 1.4–2.4x quicker
overall. Its published figure of 167x real time did not reproduce here.
Note it is the larger download of the two: about 760 MB against Kokoro's 310 MB.

Models download into `~/Library/Application Support/Flow/models`, one directory
each. Until one is ready — and on any synthesis failure — the system voice
speaks, so the app is never silent. The library also spots files left behind by
a model Flow no longer ships and offers to reclaim the space.

### Staying ahead of playback

Synthesis costs a fixed amount per call plus a rate per second of speech, so how
the work is divided matters more than raw throughput:

- Narration splits into the **first sentence** and **everything else**. Splitting
  further would pay the per-call cost again for no gain.
- The **next slide is only synthesised once the current one is done**. Running
  both at once makes them share the Neural Engine, and the slide actually being
  spoken falls behind its own playback.
- Audio is **cached on disk** in the plan's folder, keyed by a hash of the text,
  voice and speed. Re-presenting a plan costs nothing — measured at 239 ms for
  19.5 s of narration — and after a revision only the slides whose words changed
  are synthesised again.
- Synthesis runs at `userInitiated`, and Flow holds a `beginActivity` assertion
  while speaking so App Nap does not throttle it in the background.

## What Flow's Claude session may do

Two access levels, and the narrow one is the default.

**Planning** — writing a new plan, and revising one from your comments:

```
--allowedTools "mcp__flow__*,Read,Grep,Glob"
```

It reads your code so the plan fits reality, and writes only into Flow's plan
store. It cannot touch your files.

**Building** — only when you press **Build** on a plan:

```
--allowedTools "mcp__flow__*,Read,Grep,Glob,Edit,Write,NotebookEdit,Bash,TodoWrite"
```

It edits the project, runs builds and tests, and updates the plan to match what
it actually built. It is told not to commit, so the work stays in your working
tree where you can read it.

Before building, Flow checks git and says what state the tree is in — clean, or
how many files are already uncommitted — because that is the difference between
being able to undo the changes and not. The same dialog offers **Copy Prompt
Instead**, which hands the plan to your own terminal session by id.

Both levels run with `--permission-mode acceptEdits --permission-prompts none`,
so nothing ever blocks waiting for approval; anything outside the allowlist is
denied instead. Set a spend ceiling per run in Settings.

The app is not sandboxed, because it launches the `claude` binary.

## Plans are written in Simplified Technical English

Plans are read aloud and read on a screen, so the words have to be plain. Claude
is told to follow ASD-STE100 — short sentences, active voice, simple present
tense, one idea per sentence, and the same word for the same thing throughout.

Most of that standard needs judgement, and a bad automatic check is worse than
none. Sentence length does not: the standard sets hard limits, and a machine can
count words exactly. So `present_plan` and `revise_plan` count them and hand the
findings back:

```
2 sentence(s) are longer than Simplified Technical English allows.
  - Length check · notes: 29 words, limit 25 — "This narration runs on and on…"
  - Steps · bullet 1: 26 words, limit 20 — "Write the store and then watch…"
```

Instructions get 20 words, descriptions 25. Code, Mermaid source and file paths
are not prose and are never checked.

## Comments survive rewrites

A comment stores the text it points at, never a character offset. After a
revision, the quote either still matches — and the comment stays put, even if
the line was reworded — or the comment is marked **orphaned** and shown in its
own group. A comment is never silently dropped, and `revise_plan` tells Claude
when it orphaned one.

## Development

```bash
swift test                    # FlowCore: plan store, comment re-anchoring
swift build -c release        # flow-mcp
./scripts/generate.sh         # regenerate the Xcode project after editing project.yml
```

### Building and testing on Linux (cloud sessions, CI)

The SwiftUI app needs macOS and Xcode. `FlowCore` and `flow-mcp` only use
Foundation and the MCP SDK, so they build and test on Linux. That covers the
plan model, stores, comment re-anchoring, markdown and plan-shape logic, and the
MCP server.

```bash
./scripts/linux-toolchain.sh              # one-time: installs Swift to /opt/swift-root
export PATH=$PATH:/opt/swift-root/usr/bin   # append, so its bundled grep does not shadow the system one
swift build                               # FlowCore + flow-mcp
swift test                                # FlowCoreTests
```

- Dependencies (swift-sdk, swift-nio, and others) need Swift 6.2 or newer. The
  script defaults to the `6.2-jammy` image. Pass another tag to change it.
- The script unpacks the official `swift` image from Docker Hub with `curl` and
  `tar`. It needs no Docker daemon and no access to `download.swift.org`. If
  `download.swift.org` is reachable, the installer from swift.org works as well.
- Two spots differ by platform. `PlanWatcher` uses FSEvents on macOS and polls
  file times elsewhere. `FlowJSON.write` uses `replaceItemAt` on macOS and POSIX
  `rename` elsewhere, because the Linux Foundation's `replaceItemAt` fails.
- Do not put the toolchain first in `PATH`: the image bundles its own `grep` and
  other tools that need libraries this container lacks.
- Not testable on Linux: `App/` (SwiftUI, speech, Neural Engine). Build it on a
  Mac, or on a `macos-14` CI runner with `./scripts/generate.sh` and `xcodebuild`.
- If a file under `Sources/FlowCore` imports an Apple-only framework, Linux
  builds break. Keep FlowCore to Foundation, or guard with `#if canImport(...)`.
