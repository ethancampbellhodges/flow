# PRD: Flow North Star

> A living document. It sets the direction for the whole project, not one feature. Revise it as we learn. Last updated 2026-12-20. Horizon: about 3 months.

## Introduction/Overview

Reading long Claude-generated text all day is slow and tiring. Flow fixes this by giving Claude a way to **show and tell** instead of write. When the user wants to understand something, Claude prepares a short presentation. Flow plays it as engaging visuals with narrated audio and subtitles, so the user can understand a codebase, a change or a concept as fast as possible.

Flow is a **companion to Claude's ability to explain things**. It is not a planning tool, a review tool or a document editor. Planning and revision exist in the app today, but they are not the point.

The project has drifted. Features were added around plan mode (drafting, revision loops, quizzes) that do not serve the core goal. This document sets the goal so we can steer back to it and judge every future feature against it.

## North Star

> **The user can say "I don't get this, explain it to me", and within seconds Claude opens Flow with a presentation that is engaging, accurate and pitched at the right level. The user understands it faster than they could read it.**

### Primary user

Just the author. Flow is a personal tool, so we do not design for teams, onboarding or other users.

## Goals

- Claude can open Flow from Claude Code with a prepared presentation, with no copy-paste and no manual setup per presentation.
- A presentation teaches one thing well: visuals and audio together tell a story, instead of repeating text on screen.
- The user understands a topic noticeably faster than by reading the same content as text.
- Audio is pleasant at 1x and usable at 2x, with subtitles that stay in sync.
- Every claim about code links back to the real code.
- Within 3 months, the user prefers asking Flow for an explanation over reading Claude's text answers for non-trivial questions.

## User Stories

### US-001: Open a presentation from Claude Code
**Description:** As the user, I want Claude to open Flow with a prepared presentation when I ask for an explanation, so that I never have to read a wall of text.

**Acceptance Criteria:**
- [ ] Claude can publish a presentation to Flow with one tool call from Claude Code
- [ ] Flow opens (or comes to the front) and starts at slide 1 without further input
- [ ] Publishing works without any copy-paste or manual import
- [ ] Presentations are kept in a local library the user can reopen
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

### US-002: A code map diagram
**Description:** As the user, I want a diagram of the key functions, files and names in a piece of code, so that I can see how it fits together at a glance.

**Acceptance Criteria:**
- [ ] A slide can show a diagram of key files, functions and types, with names taken from the real code
- [ ] The diagram is laid out cleanly, with no overlapping labels
- [ ] Diagram parts can appear step by step, in time with the narration
- [ ] A diagram that fails to render shows a clear error, not a blank slide
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

### US-003: Narrated audio with subtitles
**Description:** As the user, I want each slide read aloud with subtitles, so that I can listen and read along at the same time.

**Acceptance Criteria:**
- [ ] Narration plays automatically for each slide, using the local voice
- [ ] Subtitles show the spoken words, and the current word or phrase is highlighted
- [ ] Subtitles stay in sync with audio at every speed
- [ ] Playback can pause, resume, skip to the next or previous slide, and replay a slide
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

### US-004: Speed control up to 2x
**Description:** As the user, I want to speed audio up to 2x, so that I can get through a presentation quickly.

**Acceptance Criteria:**
- [ ] Speed can be set from 1x to 2x or more, and the setting persists
- [ ] Audio stays clear and words are not dropped at 2x
- [ ] Slide timing and subtitles follow the chosen speed
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

### US-005: Click through to code
**Description:** As the user, I want to click a file or function name on a slide and go to the real code, so that I can verify or explore what I was just told.

**Acceptance Criteria:**
- [ ] File and function names on slides are links with a file path and line
- [ ] Clicking a link opens that location in the user's editor
- [ ] A link to a file that no longer exists shows a clear message
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

### US-006: Pitch the explanation at the right level
**Description:** As the user, I want to say what level I need (for example "I'm new to this", "just the key idea" or "deep dive"), so that the presentation is neither too shallow nor too dense.

**Acceptance Criteria:**
- [ ] The Claude skill tells Claude how to choose depth and length for a presentation
- [ ] The user can ask for a re-explanation at a different level
- [ ] A presentation has a stated length and runs in a few minutes at 1x, unless the user asks for more
- [ ] Typecheck/lint passes

### US-007: Annotate while watching
**Description:** As the user, I want to leave a quick note on a slide, so that I can mark what I did not understand and ask Claude about it later.

**Acceptance Criteria:**
- [ ] I can attach a note to a slide or a diagram node
- [ ] Claude can read my notes and answer them with a follow-up presentation
- [ ] Notes are stored with the presentation, on disk
- [ ] Typecheck/lint passes
- [ ] Verify in the running app

## Functional Requirements

- FR-1: Claude Code can publish a presentation to Flow through a single MCP tool call, and Flow shows it immediately.
- FR-2: A presentation is a sequence of slides, and each slide has narration text, visuals and, where useful, a diagram.
- FR-3: Flow draws diagrams from text (Mermaid today) and can reveal them in steps.
- FR-4: Flow narrates each slide with a local, on-device voice, and nothing leaves the user's machine except Claude Code's own API calls.
- FR-5: Flow shows subtitles in sync with the narration.
- FR-6: Playback speed is adjustable to at least 2x without dropping words.
- FR-7: File, function and type names on slides can link to the real code location.
- FR-8: Presentations are saved locally, one folder each, in a plain and portable format.
- FR-9: The user can add notes to slides, and Claude can read them.
- FR-10: The Claude skill teaches Claude how to write presentations: one idea per slide, short narration, names from the real code, and the right depth for the user.

## Non-Goals (Out of Scope)

- Not a planning tool. Flow does not need to author, manage or approve plans for features.
- Not a replacement for plan mode. Presenting a plan is allowed, but plan-specific machinery is not a goal.
- No team features: sharing, accounts, sync or multi-user review.
- No cloud services. Everything runs locally.
- No code editing or code review inside Flow.
- No support for platforms other than macOS for now.

## Design Considerations

- The experience should feel calm and pleasant. Diagram parts "float" and appear in time with the narration, not all at once.
- Visuals carry the story. Slides must not repeat the narration word for word.
- Subtitles are always readable and never cover the visuals.
- Keyboard-first controls: play and pause, next and previous, speed.
- Later: interactive diagrams, where the user can click a node to zoom in or ask a question.

## Technical Considerations

- Current stack: SwiftUI app, a stdio MCP server (`flow-mcp`), a shared `FlowCore` model and a Claude Code skill. Keep the app and server on one shared on-disk format.
- On-device speech (Supertonic-3 and Kokoro-82M on the Neural Engine) already exists. Speed must be applied at playback so no words are lost.
- Requires macOS 15+ and Apple Silicon.
- Opening code links needs a clear rule for which editor to use.

## Current Features as a Guide

The existing features have good ideas, but we should treat them as reference, not as commitments. This table is a **first guess for the user to confirm**.

| Feature today | Fit with North Star | Suggested stance |
| --- | --- | --- |
| Slides with narration and local voice | Core | Keep and polish |
| Mermaid diagrams, stepped diagrams | Core | Keep and polish |
| Explanations (`explain_in_flow`) | Core | Make this the main path |
| Speech speed control | Core | Keep, test at 2x |
| Pinned comments on text and nodes | Supports (US-007) | Keep, simplify |
| Speed reader | Supports fast intake | Review |
| Simplified Technical English for plans | Supports clarity | Review |
| Plan authoring (`present_plan`), version history, Revise loop | Drift | Reduce or park |
| Drafting, quiz, attachments | Drift | Review, likely park |
| Model library for picking voices | Peripheral | Keep only if it stays simple |

## Success Metrics

- Within 3 months, the user opens Flow for most non-trivial "explain this" requests instead of reading text.
- The user can understand a typical code explanation in less time than reading the same content (self-reported at first).
- A presentation is ready and playing within seconds of the request.
- Narration at 2x is still judged "clear" by the user.
- Every new feature can be linked to a line in this document before it is built.

## Open Questions

- What is the best way for the user to absorb information fast? Candidates include visuals, audio at 2x, short slides, quizzes and interactivity. We need to try them and keep what works.
- How much interactivity should diagrams have in the first 3 months, versus polish on the basics?
- Which editor should code links open, and how should they work when the code has changed?
- How does the user ask for a level or length ("quick", "deep dive") without extra effort?
- Should the speed reader, quiz and drafting features be removed, or moved out of the core app?
- Does a presentation need to be a saved document, or can some be throwaway?
- How do we measure "understood faster than reading" without a lot of ceremony?
