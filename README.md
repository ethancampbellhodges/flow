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
| `Vendor/kokoro-swift` | Kokoro-82M text to speech, vendored. See its `PROVENANCE.md` for why. |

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

Needs macOS 14+, Apple Silicon, Xcode 26, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
./scripts/install.sh          # builds flow-mcp, installs the skill
claude mcp add flow --scope user -- "$PWD/.build/release/flow-mcp"
./scripts/generate.sh         # generates App/Flow.xcodeproj
open App/Flow.xcodeproj       # then Run
```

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

Kokoro-82M runs locally through MLX on the GPU. The model (about 330 MB)
downloads on first launch into `~/Library/Application Support/Flow/models`.
Until it is ready — and on any synthesis failure — Flow speaks with the macOS
system voice instead, and Settings says which engine is actually talking. The
app is never silent.

Narration is synthesised sentence by sentence and played as it arrives, and the
*next* slide is synthesised once the current one is done, so advancing does not
pause. Measured on an M-series Mac, release build:

| | |
| --- | --- |
| Warm synthesis | ~3x faster than real time (5.3 s of speech in ~1.6 s) |
| First sentence of a session | 4–7 s, mostly Metal kernel compilation |

The pipeline is warmed with a throwaway sentence at launch, and Flow holds a
`beginActivity` assertion while speaking so App Nap does not throttle it in the
background. Two things matter for staying ahead of playback: the current slide
never shares the GPU with the next slide's prefetch, and synthesis runs at
`userInitiated` priority.

The CoreML/Neural Engine backend is not used: `VoiceDownloader` only publishes
MLX weights, and CoreML needs a segmented model you would have to convert
yourself.

## What Flow's Claude session may do

It runs in your project directory with:

```
--allowedTools "mcp__flow__*,Read,Grep,Glob"
--permission-mode acceptEdits --permission-prompts none
--strict-mcp-config
```

It can read your code, so it plans well. It can write only to Flow's plan store.
It cannot edit your repository, and it can never block waiting for you to
approve something. Set a spend ceiling per revision in Settings.

The app is not sandboxed, because it launches the `claude` binary.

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
