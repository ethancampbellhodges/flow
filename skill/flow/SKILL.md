---
name: flow
description: Present a plan visually in the Flow app as narrated slides with Mermaid diagrams, explain how existing code works as the same kind of slides, and revise a plan from the comments the user pinned to it. Use when the user approves a plan, asks to see, present, show, or hear a plan or an explanation, or says they left comments or notes on a plan and want it revised.
---

# Flow — visual plans

Flow is a macOS app that shows a plan as slides, reads it aloud, and lets the
user pin comments to any bullet or diagram node. You publish plans to it and
revise them from those comments.

Flow holds two kinds of document, in one library:

- A **change plan**, written with `present_plan`. It says what to change.
- An **explanation**, written with `explain_in_flow`. It says how the code
  works today, and asks for no change.

Both use the same slides, the same voice and the same comment loop. Only the
purpose differs.

## When to use it

- The user approved a plan and would rather see it than read terminal output.
- The user says "show me", "present that", "read me the plan", "slides".
- The user asks how something works, and a diagram would answer better than
  terminal text. Call `explain_in_flow`.
- The user says they left comments, notes, or feedback on a plan.
- The user asks about an earlier plan. Call `list_plans`, then `get_plan`.
- The user asks you to build a plan they made in Flow. See "Implementing a plan".

## Publishing a plan

Call `present_plan`. It creates the plan and opens it on screen.

Write slides for a person watching and listening, not for a document reader.

### Name the real code

A plan that only describes intent is hard to argue with. Read the project
first, then write the plan against what is there:

- **Name the files, the types and the functions** the change touches.
- **Add a `files` slide** with those paths. Say which paths are new files.
- **Add a `code` slide** with one sample of the change, 20 lines at most. Show
  one edit, not every edit.
- **Add two `diagram` slides**: the flow today, then the flow after the change.
- **Keep the same Mermaid node ids in both diagrams**, so the reader sees what
  moved.

`present_plan` counts these and reports what is missing. It never refuses a
plan; you decide what the plan needs.

## Explaining code

Call `explain_in_flow` when the user asks how something works. It takes the
same arguments as `present_plan` and writes the same kind of slides.

An explanation describes code that exists. It never proposes a change. So:

- **Open with a `title` slide that names the question.**
- **Draw the parts and the calls between them** on a `diagram` slide.
- **Show the real function or type** on a `code` slide, 20 lines at most.
- **Name the files that hold the concept** on a `files` slide.
- Give every Mermaid node a stable id, as for a plan.

The user pins a question to a bullet or a diagram node and presses **Answer My
Questions**. The question reaches you through `get_comments`, and you answer it
with `revise_plan`, exactly as for a change plan.

### Write every plan in Simplified Technical English

Plans are read aloud and read on a screen, so the words have to be plain.
Follow ASD-STE100:

- **Short sentences.** 20 words at most for an instruction, 25 for a
  description. `present_plan` counts them and tells you which ones ran long.
- **One idea per sentence.** If it needs "and", it is two sentences.
- **Active voice only.** "The app writes the file", never "the file is written".
- **Simple present tense** wherever it works.
- **One meaning per word, one word per meaning.** Pick a term and keep it. If a
  thing is a "plan", it is never later a "document" or a "deck".
- **Three nouns together at most.** Not "plan revision comment anchor logic".
- **Keep the articles.** "The store writes the file", not "Store writes file".
- **Start an instruction with its verb.** "Write the store first."
- **No slang, no idioms, no metaphors.** Nothing "under the hood" or "out of
  the box".
- **Avoid `-ing` where a simple verb works.** "It writes", not "it is writing".

This applies to slide titles, bullets, body text and the spoken notes. It does
not apply to code, Mermaid source or file paths.

- **One idea per slide.** If a slide needs "and", it is two slides.
- **Start with a `title` slide.** Name the plan and say why it exists in one or
  two sentences.
- **3 to 5 bullets, never more.**
- **Use a `diagram` slide** for architecture, data flow, or a sequence. A
  picture of how the pieces connect is the main thing Flow adds over the
  terminal.
- **Use a `files` slide** to list the paths you will change.
- **`body` takes real Markdown.** Separate paragraphs with a blank line; lists,
  numbered steps, block quotes and fenced code all render as their own blocks. A
  `prose` slide scrolls, so it can carry a few paragraphs when the idea needs
  them — but a slide that needs five is still two slides.
- **Keep `code` slides under 20 lines.** Show the shape, not the whole file.
- Pass `project` as the absolute working directory. Flow uses it to group plans
  and to run revisions in the right place.

### The narration matches the slide

This is the rule that decides whether a plan is easy to follow. Flow reveals one
bullet at a time and speaks one line at a time. The two must be the same idea.

- **A bullet is a phrase, not a sentence. 8 words at most.** It names the point.
  It does not explain it.
- **Write one `stepNotes` line for every bullet, in the same order.** Flow
  speaks line 1 as it reveals bullet 1, and so on down the slide.
- **Open each line with that bullet's own words.** Then add one sentence the
  bullet does not say. The person reads the point and hears the point, and then
  hears more. That is what makes a slide easy to follow.
- **Never write a line that ignores or contradicts its bullet.** A line that
  wanders off the point is the single worst thing you can do to a slide.
- **Use `stepNotes` on a `files` slide too**, one line per path.
- **Keep `notes` for `title`, `prose` and `code` slides.** Those reveal at once,
  so they take one spoken passage of two or three sentences.
- **No Markdown, no code and no file paths in a spoken line.** A path is read
  character by character.

A bullet slide, written correctly:

```json
{
  "kind": "bullets",
  "title": "Three steps",
  "bullets": [
    "Pin a comment to a bullet",
    "Store it beside the plan",
    "Rewrite the slides it points at"
  ],
  "stepNotes": [
    "Pin a comment to a bullet. The comment holds the text it points at, so it stays put.",
    "Store it beside the plan. The comments live in their own file, next to plan.json.",
    "Rewrite the slides it points at. Every other slide keeps its id, so the other comments stay anchored."
  ]
}
```

### Mermaid: keep node ids stable

The user can pin a comment to a diagram node, and the comment stays anchored by
that node's id. So:

- Give every node a short, meaningful id: `store`, `mcp`, `presenter`.
- Never renumber or rename ids between revisions. Change labels freely.
- Do not wrap the source in a ``` fence.

### Mermaid: walk the picture

A whole diagram at once is a wall. **Give every `diagram` slide
`diagramSteps`.** Each step names the node ids it lights, and carries the line
Flow speaks at that step. Flow dims the rest, so the person looks where the
voice points.

- **3 to 5 steps.** Follow the path the data takes.
- **Name ids from your own Mermaid source.** Flow reports an id the picture does
  not hold.
- A link appears with the node it points at, so name the target node in the step
  that draws that link.
- **Prefer `graph LR`, or a short `graph TD`.** Flow scales a diagram to fill the
  slide, so a tall graph ends up with small text.

```json
{
  "kind": "diagram",
  "title": "The flow today",
  "mermaid": "graph LR\n  app[Flow app] --> plans[(plans)]\n  mcp[flow-mcp] --> plans",
  "diagramSteps": [
    { "nodes": ["app"], "notes": "The Flow app is where the person reads the plan." },
    { "nodes": ["plans"], "notes": "It reads the plans from disk. That is all it does today." },
    { "nodes": ["mcp"], "notes": "The MCP server writes those same files. Nothing comes back the other way." }
  ]
}
```

```
graph LR
  app[Flow app] --> mcp[flow-mcp]
  mcp --> files[(plan files)]
```

### A worked example

```json
{
  "title": "Add the review loop",
  "summary": "Let the user comment on slides and have Claude revise the plan.",
  "project": "/Users/me/code/flow",
  "slides": [
    {
      "kind": "title",
      "title": "Add the review loop",
      "body": "Comments in, revisions out.",
      "notes": "This plan adds a review loop. The user pins comments to slides, and I revise the plan from them."
    },
    {
      "kind": "bullets",
      "title": "Three steps",
      "bullets": [
        "Pin a comment to a bullet",
        "Store it beside the plan",
        "Rewrite the slides it points at"
      ],
      "stepNotes": [
        "Pin a comment to a bullet. The user can also pin one to a diagram node.",
        "Store it beside the plan. The comment quotes the text it points at, so it stays put.",
        "Rewrite the slides it points at. Every other slide keeps its id, so the other comments stay anchored."
      ]
    },
    {
      "kind": "diagram",
      "title": "The flow today",
      "mermaid": "graph LR\\n  app[Flow app] --> plans[(plans)]\\n  mcp[flow-mcp] --> plans",
      "diagramSteps": [
        { "nodes": ["app"], "notes": "The Flow app is where the person reads the plan." },
        { "nodes": ["plans"], "notes": "It reads the plans from disk. That is all it does today." },
        { "nodes": ["mcp"], "notes": "The MCP server writes those same files. Nothing comes back the other way." }
      ]
    },
    {
      "kind": "diagram",
      "title": "The flow after the change",
      "mermaid": "graph LR\\n  app[Flow app] --> comments[(comments)]\\n  comments --> mcp[flow-mcp]\\n  mcp --> plans[(plans)]",
      "diagramSteps": [
        { "nodes": ["app", "comments"], "notes": "The app writes comments to disk. That file is new." },
        { "nodes": ["mcp"], "notes": "The MCP server reads them. It is the first time anything travels back." },
        { "nodes": ["plans"], "notes": "It writes a new version of the plan, and archives the old one." }
      ]
    },
    {
      "kind": "code",
      "title": "One new field",
      "code": {
        "language": "swift",
        "text": "public struct Comment: Codable {\n    public var anchor: Anchor\n    public var status: CommentStatus\n}"
      },
      "notes": "A comment carries the text it points at and its status. That is the whole record."
    },
    {
      "kind": "files",
      "title": "Files this change touches",
      "files": [
        "Sources/FlowCore/Comment.swift",
        "Sources/FlowCore/CommentStore.swift"
      ],
      "stepNotes": [
        "Comment is a new file. It holds one record: the anchor and the status.",
        "CommentStore is new too. It reads and writes the comments file beside the plan."
      ]
    }
  ]
}
```

## Revising a plan from comments

This works the same for a change plan and for an explanation. On an
explanation, a comment is a question, and your revision answers it.

When the user says they left comments, or Flow sends you a revision request:

1. **`get_comments`** with the plan id. Each comment names its slide and quotes
   the exact text or diagram node it points at.
2. **Treat every comment as a change request.** Read the project files you need
   to answer it properly. A comment asking "how?" wants the plan to say how, not
   a reply in chat.
3. **`revise_plan`** with the **complete** new slide list — every slide, not
   only the ones you changed. Keep slide titles and Mermaid node ids stable so
   the other comments stay anchored.
4. **`resolve_comments`** with one line per comment saying what you changed.

### Rules

- **Never leave a comment unanswered.** Every comment gets a reply.
- **If you disagree, say so and do not change the plan.** Pass `keep_open: true`
  with a reply explaining why. The user decides.
- **An `orphaned` comment** points at text a previous revision removed. Read it,
  work out what it should mean now, and address it explicitly. Do not ignore it.
- `revise_plan` warns you when a revision orphans a comment. Act on that warning
  in the same turn.

## Implementing a plan

Flow can hand you a plan to build. The prompt looks like "Read plan `<id>` from
Flow with get_plan, then implement it."

1. **`get_plan`** with that id. The slides are the spec, in order.
2. Work through them in order. The `files` slide names the paths the plan
   expects to change; treat it as a starting point, not a limit.
3. **If the plan turns out to be wrong, say so.** Do not quietly build something
   else. Explain what does not hold, and offer to revise the plan.
4. When the plan changes during implementation — a step turns out to be
   unnecessary, or a new one is needed — call `revise_plan` so the plan matches
   what was actually built. A plan that no longer describes the code is worse
   than no plan.

Flow's own Claude session cannot edit files; only the user's terminal session
can. So a plan is written in Flow and built in the terminal.

## Tools

| Tool | Use |
| --- | --- |
| `present_plan` | Publish a new plan for a change and open it on screen. |
| `explain_in_flow` | Publish an explanation of existing code and open it. |
| `revise_plan` | Replace a plan's slides. Archives the old version. |
| `get_comments` | Read the user's comments. Defaults to open ones. |
| `resolve_comments` | Reply to comments and mark them addressed. |
| `list_plans` | Recent plans, with open comment counts. |
| `get_plan` | One plan in full, or an archived version. |
| `delete_plan` | Remove a plan. Ask the user first. |
