# Step 1: Extract Only User Words

**When to use:** A long session has gone sideways. Claude is looping, forgetting your instructions, or "fixing" things you didn't ask it to touch.

**Where to run it:** In the **old, degraded session**, as your last message there. It still holds your original instructions; this prompt pulls them out without dragging along the model's mistakes.

**What's next:** Copy the output and take it to [Step 2](02-synthesize-build-spec.md) in a fresh session.

---

```text
STEP 1: EXTRACT ONLY USER WORDS

This session has degraded. Your earlier responses may contain errors, drift, or invented details, so do not trust them.

Task: Go back through this ENTIRE conversation, from my first message to my last, and extract ONLY what I (the user) wrote.

Rules:
- Ignore everything you (the assistant) wrote. The only exception: if I explicitly approved something you proposed, include it and quote my approval.
- Quote my words verbatim wherever possible. Do not paraphrase in a way that changes meaning.
- Do not add suggestions, fixes, opinions, or anything I didn't say.
- Keep everything in chronological order within each section.
- If you aren't sure whether something came from me or from you, leave it out of the main sections and list it under UNCERTAIN.

Output exactly these sections in one markdown block:

## 1. Requirements & Goals
What I asked for, and what "done" means to me.

## 2. File Paths & Locations
Every file, folder, URL, or location I mentioned, verbatim.

## 3. Technical Specs
Versions, commands, settings, names, numbers, formats, tools, and limits I gave.

## 4. CRITICAL OVERRIDES
Every time I corrected you, reversed an earlier instruction, or said "no," "don't," "stop," "instead," or "actually." Format each one as:
- [my message number] Earlier: "..." -> Now: "..."
When two of my instructions conflict, the LATER one wins. Say so next to it.

## 5. Unresolved Questions
Questions I asked that were never clearly answered.

## UNCERTAIN
Anything you couldn't attribute with confidence.

Output only the block. No intro, no closing summary.
```
