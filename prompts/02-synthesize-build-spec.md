# Step 2: Synthesize a Clean Build Spec

**When to use:** Right after [Step 1](01-extract-user-specs.md).

**Where to run it:** In a **brand new session** (new chat, or `/clear` in Claude Code). Paste this prompt, then paste the Step 1 output directly under it.

**What you get:** A `REVISION_SPEC.md` you can save in your project and point every future session at. In Claude Code, ask it to write the file to your project root.

---

```text
STEP 2: SYNTHESIZE CLEAN BUILD SPEC

Below is a raw extraction of my requirements, pulled from an earlier session that degraded. Turn it into a clean, structured spec named REVISION_SPEC.md.

Rules:
- Use ONLY what is in the extraction. Do not add requirements, features, or "nice to haves."
- Everything under CRITICAL OVERRIDES beats anything earlier that conflicts with it. Apply the overrides; don't list the superseded versions as live requirements.
- Where something is unclear or contradictory, do NOT guess. Put it under "Ambiguities to Clarify."
- Do not start building or writing code. Produce the spec only.

REVISION_SPEC.md must contain exactly these sections:

# REVISION_SPEC

## 1. Objective
One or two sentences: what we're building or fixing, and what "done" looks like.

## 2. Target Files & Scope
Files and folders to create or change (exact paths), and anything explicitly OUT of scope.

## 3. Hard Constraints & Overrides
Every must / must-not, with my overrides applied. Mark items that came from an override with (override).

## 4. Step-by-Step Implementation Plan
Numbered steps, small enough that each one can be checked before moving on.

## 5. Verification Criteria
How we'll know each part works: specific checks, commands, or observable results.

## 6. Ambiguities to Clarify
Numbered questions for me. If there are none, write "None."

After the spec, ask me the Ambiguities questions (if any) and wait for my answers before doing anything else.

RAW EXTRACTION:
[paste Step 1 output here]
```
