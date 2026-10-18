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

Call `present_plan`. It creates the plan and opens it on screen. Write slides
for a person who watches and listens, not for a document reader. Start from
the template at the end of this section.

### Name the real code

A plan that only describes intent is hard to argue with. Read the project
first, then write the plan against what is there:

- **Name the files, the types and the functions** the change touches.
- **Name those paths in the bullets** of the slides that change them. Say which
  paths are new files.
- **Put a context slide second**, right after the title: a `prose` or `bullets`
  slide.
- **Add two `diagram` slides**: the flow today, then the flow after the change.
  Keep the same Mermaid node ids in both. Flow compares the two and marks what
  the second one adds.
- **Add a `code` slide** with one sample of the change, 20 lines at most.
- **End with a slide titled `Risks`**, then the quiz.

`present_plan` checks these and reports what is missing. It never refuses a
plan; you decide what the plan needs.

### The author rules

The MCP tools and Flow's own Claude session hand you these same words. A test
keeps this copy in step with them.

Tell a change plan as a story. Give every slide but a quiz slide a beat, in
this order: situation, complication, resolution, risk. A situation slide says
how the code works today. A complication slide says what is wrong with that. A
resolution slide says what the change does. A risk slide says what could go
wrong.

Frame every slide as a question and its answer. Put the question the slide
answers in question. Ask the high-level question on the title slide. Each later
slide asks about one part, or about why that part matters. Flow shows the
question above the title and speaks it first. A quiz slide needs no question,
because it already asks one.

Match the narration to the slide. A bullet is a short phrase of 8 words at
most. It names the point and stops. Write one stepNotes line for every bullet,
in the same order. Open each line with that bullet's own words, then add one
sentence the bullet does not say. Flow speaks line i as it reveals bullet i, so
the reader hears what they read. Walk a diagram the same way with diagramSteps.
Keep notes for the title, prose and code slides, which reveal at once.

Signpost every slide. The first spoken line says what the slide covers, in
words the title does not already hold. The last spoken line names what the next
slide covers, so the listener never drifts.

End a change plan with three to five quiz slides, after the risks slide. Each
one asks about an important point, never a detail. Put four choices in bullets,
the zero-based index of the right choice in answer, why it is right in reason,
and the title of the slide that teaches it in source. Write two stepNotes
lines: the first asks the question, the second explains the answer.

Two more points the checks cannot see:

- **No Markdown, no code and no file paths in a spoken line.** The voice reads
  a path one character at a time.
- **A line that wanders off its bullet** is the worst thing you can do to a
  slide.

The presenter shows the beat of each slide as its chapter. The listener can
turn the quiz off, and a wrong answer offers a jump back to the `source` slide.

### Write in Simplified Technical English

Plans are read aloud and read on a screen, so the words have to be plain.
Follow ASD-STE100:

- **Short sentences.** 20 words at most for an instruction, 25 for a
  description. `present_plan` counts them and tells you which ones ran long.
- **One idea per sentence.** If it needs "and", it is two sentences.
- **Active voice only.** "The app writes the file", never "the file is written".
- **Simple present tense** wherever it works.
- **One meaning per word, one word per meaning.** If a thing is a "plan", it is
  never later a "document" or a "deck".
- **Three nouns together at most.** Not "plan revision comment anchor logic".
- **Keep the articles.** "The store writes the file", not "Store writes file".
- **Start an instruction with its verb.** "Write the store first."
- **No slang, no idioms, no metaphors.**
- **Avoid `-ing` where a simple verb works.** "It writes", not "it is writing".

This applies to titles, bullets, body text and spoken lines. It does not apply
to code, Mermaid source or file paths.

### Slides

- **One idea per slide.** If a slide needs "and", it is two slides.
- **Three to five bullets on a bullets slide, never more.**
- **`body` takes real Markdown.** A `prose` slide scrolls, but a slide that
  needs five paragraphs is still two slides.
- Pass `project` as the absolute working directory. Flow uses it to group plans
  and to run revisions in the right place.

### Mermaid

- **Prefer a `sequenceDiagram`.** Most of what a plan explains is an order of
  calls. Use a flowchart only for a structure that has no order, and then
  prefer `graph LR`.
- **Give every node a short, meaningful id**: `store`, `mcp`, `app`. A comment
  pinned to a node stays anchored by that id.
- **Never rename ids between revisions,** or between the today and after
  diagrams. Change labels freely.
- **Give every diagram slide 3 to 5 `diagramSteps`.** Each step names the ids
  it lights, from your own source, and carries its spoken line. Flow dims the
  rest.
- Do not wrap the source in a ``` fence.

### The template

Copy this shape. The beats run in order, and every slide passes the checks.

```json
{
  "title": "Add the review loop",
  "summary": "Let the user comment on slides and have Claude revise the plan.",
  "project": "/Users/me/code/flow",
  "slides": [
    {
      "kind": "title",
      "beat": "situation",
      "question": "How can the user answer a plan?",
      "title": "Add the review loop",
      "body": "Comments in, revisions out.",
      "notes": "This plan lets the user comment on a plan and get a revision back. First, how plans work today."
    },
    {
      "kind": "prose",
      "beat": "situation",
      "question": "What happens to a plan today?",
      "title": "How plans work today",
      "body": "Claude writes a plan, and Flow shows it as slides. The user reads the plan, but cannot answer it.",
      "notes": "Today a plan travels one way only. Claude writes it, and the user only watches. Next, a picture of that flow."
    },
    {
      "kind": "diagram",
      "beat": "situation",
      "question": "Where does a plan travel today?",
      "title": "The flow today",
      "mermaid": "sequenceDiagram\n  participant claude as Claude\n  participant mcp as flow-mcp\n  participant app as Flow app\n  claude->>mcp: present_plan\n  mcp->>app: the plan on disk",
      "diagramSteps": [
        { "nodes": ["claude", "mcp"], "notes": "This picture shows how a plan travels today. Claude sends the slides to the MCP server." },
        { "nodes": ["app"], "notes": "The app shows the plan. Nothing travels back to Claude. Next, why that is a problem." }
      ]
    },
    {
      "kind": "bullets",
      "beat": "complication",
      "question": "Why is that a problem?",
      "title": "Why one way is not enough",
      "bullets": [
        "The user cannot answer a slide",
        "A terminal note loses its slide",
        "Claude cannot see what the user wants"
      ],
      "stepNotes": [
        "The user cannot answer a slide. The app has no place to write an answer.",
        "A terminal note loses its slide. The user must say again which point they mean.",
        "Claude cannot see what the user wants. So the next version repeats the same gaps. Next, the change that fixes this."
      ]
    },
    {
      "kind": "bullets",
      "beat": "resolution",
      "question": "What does the change do?",
      "title": "Three steps",
      "bullets": [
        "Pin a comment to a bullet",
        "Store it in Sources/FlowCore/CommentStore.swift",
        "Revise the slides it points at"
      ],
      "stepNotes": [
        "Pin a comment to a bullet. The user can also pin one to a diagram node.",
        "Store it in a new file, CommentStore. The comment quotes the text it points at.",
        "Revise the slides it points at. Every other slide keeps its id. Next, the same picture after the change."
      ]
    },
    {
      "kind": "diagram",
      "beat": "resolution",
      "question": "Where does a comment travel after the change?",
      "title": "The flow after the change",
      "mermaid": "sequenceDiagram\n  participant claude as Claude\n  participant mcp as flow-mcp\n  participant app as Flow app\n  participant comments as the comments file\n  claude->>mcp: present_plan\n  mcp->>app: the plan on disk\n  app->>comments: pin a comment\n  claude->>comments: get_comments",
      "diagramSteps": [
        { "nodes": ["claude", "mcp", "app"], "notes": "This picture keeps the same parts and adds one. Claude still sends the plan through the MCP server." },
        { "nodes": ["comments"], "notes": "The comments file is new. The app writes each comment there, and Claude reads it. Next, the new type in code." }
      ]
    },
    {
      "kind": "code",
      "beat": "resolution",
      "question": "What does a comment hold?",
      "title": "One new type",
      "code": {
        "language": "swift",
        "text": "public struct Comment: Codable {\n    public var anchor: Anchor\n    public var text: String\n    public var status: CommentStatus\n}"
      },
      "notes": "This sample is the core of the change. A comment carries its anchor, its text and its status. Next, what could go wrong."
    },
    {
      "kind": "bullets",
      "beat": "risk",
      "question": "What could go wrong?",
      "title": "Risks",
      "bullets": [
        "A revision can remove quoted text",
        "Old plans have no comments file",
        "Two writers can race on one file"
      ],
      "stepNotes": [
        "A revision can remove quoted text. The comment then becomes orphaned, and Claude must answer it.",
        "Old plans have no comments file. The store reads a missing file as no comments.",
        "Two writers can race on one file. The store writes the whole file at once. Next, three questions on the main points."
      ]
    },
    {
      "kind": "quiz",
      "title": "Where comments live",
      "bullets": ["In plan.json", "In their own file", "In the app only", "In git"],
      "answer": 1,
      "reason": "Comments live in their own file, so a revision of the plan keeps them.",
      "source": "Three steps",
      "stepNotes": [
        "Where do the comments live? Pick one of the four choices.",
        "Comments live in their own file. A revision rewrites the plan, but it never touches the comments."
      ]
    },
    {
      "kind": "quiz",
      "title": "What the new diagram adds",
      "bullets": ["A comments file", "A second server", "A database", "A web page"],
      "answer": 0,
      "reason": "The after diagram adds the comments file. Every other part stays the same.",
      "source": "The flow after the change",
      "stepNotes": [
        "What part does the after diagram add? Pick one of the four choices.",
        "It adds the comments file. Every other part stays the same."
      ]
    },
    {
      "kind": "quiz",
      "title": "What a revision can break",
      "bullets": ["The plan id", "The quoted text of a comment", "The project path", "The slide count"],
      "answer": 1,
      "reason": "A revision can remove the text a comment quotes. That comment becomes orphaned.",
      "source": "Risks",
      "stepNotes": [
        "What can a revision break? Pick one of the four choices.",
        "A revision can remove the text a comment quotes. Claude must then answer the orphaned comment."
      ]
    }
  ]
}
```

## Explaining code

Call `explain_in_flow` when the user asks how something works. It takes the
same arguments as `present_plan` and writes the same kind of slides, but an
explanation describes code that exists. It never proposes a change. So:

- **Open with a `title` slide that names the question**, then a context slide.
- **Leave out the story beats, the risks slide and the quiz.** Those belong to
  a change.
- **Draw the parts and the calls between them** on a `diagram` slide.
- **Show the real function or type** on a `code` slide, 20 lines at most.
- **Name the files that hold the concept** in the bullets that describe them.

The user pins a question to a bullet or a diagram node and presses **Answer My
Questions**. The question reaches you through `get_comments`, and you answer it
with `revise_plan`, exactly as for a change plan.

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
2. Work through them in order. The paths in the slides say where the plan
   expects to change code; treat them as a starting point, not a limit.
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
