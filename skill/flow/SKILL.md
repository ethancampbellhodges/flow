---
name: flow
description: Present a plan visually in the Flow app as narrated slides with Mermaid diagrams, and revise a plan from the comments the user pinned to it. Use when the user approves a plan, asks to see, present, show, or hear a plan, or says they left comments or notes on a plan and want it revised.
---

# Flow — visual plans

Flow is a macOS app that shows a plan as slides, reads it aloud, and lets the
user pin comments to any bullet or diagram node. You publish plans to it and
revise them from those comments.

## When to use it

- The user approved a plan and would rather see it than read terminal output.
- The user says "show me", "present that", "read me the plan", "slides".
- The user says they left comments, notes, or feedback on a plan.
- The user asks about an earlier plan. Call `list_plans`, then `get_plan`.
- The user asks you to build a plan they made in Flow. See "Implementing a plan".

## Publishing a plan

Call `present_plan`. It creates the plan and opens it on screen.

Write slides for a person watching and listening, not for a document reader.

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
- **3 to 6 bullets, never more.** They appear one at a time as the user
  advances, so each bullet must stand on its own.
- **Use a `diagram` slide** for architecture, data flow, or a sequence. A
  picture of how the pieces connect is the main thing Flow adds over the
  terminal.
- **Use a `files` slide** to list the paths you will change.
- **`body` takes real Markdown.** Separate paragraphs with a blank line; lists,
  numbered steps, block quotes and fenced code all render as their own blocks. A
  `prose` slide scrolls, so it can carry a few paragraphs when the idea needs
  them — but a slide that needs five is still two slides.
- **Keep `code` slides under 20 lines.** Show the shape, not the whole file.
- **Write `notes` as spoken prose.** They are read aloud. Do not repeat the
  bullets; say the thing a person would say while pointing at the slide. Two or
  three sentences. No Markdown, no code, no file paths read character by
  character.
- Pass `project` as the absolute working directory. Flow uses it to group plans
  and to run revisions in the right place.

### Mermaid: keep node ids stable

The user can pin a comment to a diagram node, and the comment stays anchored by
that node's id. So:

- Give every node a short, meaningful id: `store`, `mcp`, `presenter`.
- Never renumber or rename ids between revisions. Change labels freely.
- Do not wrap the source in a ``` fence.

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
        "Pin a comment to a bullet or a diagram node",
        "Store it next to the plan, anchored by quoted text",
        "Read the comments and rewrite the affected slides"
      ],
      "notes": "There are three steps. The user pins a comment, Flow stores it beside the plan, and I rewrite only the slides that need it."
    },
    {
      "kind": "diagram",
      "title": "How it fits together",
      "mermaid": "graph LR\n  app[Flow app] --> comments[(comments)]\n  comments --> mcp[flow-mcp]\n  mcp --> plans[(plans)]",
      "notes": "The app writes comments to disk. The MCP server reads them and writes a new version of the plan."
    }
  ]
}
```

## Revising a plan from comments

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
| `present_plan` | Publish a new plan and open it on screen. |
| `revise_plan` | Replace a plan's slides. Archives the old version. |
| `get_comments` | Read the user's comments. Defaults to open ones. |
| `resolve_comments` | Reply to comments and mark them addressed. |
| `list_plans` | Recent plans, with open comment counts. |
| `get_plan` | One plan in full, or an archived version. |
| `delete_plan` | Remove a plan. Ask the user first. |
