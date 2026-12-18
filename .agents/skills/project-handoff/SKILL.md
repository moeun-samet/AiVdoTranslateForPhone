---
name: project-handoff
description: Use this skill at the start and end of EVERY coding, debugging, or feature task in ai_video_translat (Flutter mobile app). Ensures minimal token usage by reading .agents/PROJECT_STATUS.md first and automatically updating progress/skills at completion.
---

# Project Handoff & Token-Saver Skill

## Step 1: Start of Task (Fast Orientation)
1. **Read `.agents/PROJECT_STATUS.md`** immediately before doing any directory listing or broad file searches.
2. Use the **Fast Codebase Map** in `.agents/PROJECT_STATUS.md` to jump directly to the relevant `lib/` files.
3. Reference projects (read-only if workflow parity is needed):
   - Windows desktop workflow: `D:\project_pos\tools\tools-ai-translat`
   - Licensing/KeyGen workflow: `D:\project_pos\tools\KeyGenerator`

## Step 2: During Task
- Follow `AGENTS.md` architecture rules:
  - Keep `TranslationProvider` state clean and non-blocking.
  - Keep `FfmpegService`, `GroqService`, `GeminiService`, `TtsService`, and `LicensingService` modular and testable.
  - Verify with `flutter analyze` and `flutter test`.

## Step 3: End of Task (Mandatory Progress Update)
Before giving your final reply (unless the user explicitly forbids updating docs):
1. Update `.agents/PROJECT_STATUS.md`:
   - Update `Current Project Milestone State` checkboxes if a milestone changed.
   - Prepend a new row at the top of `Work Log (Newest First)` with: `Date | Summary of Work Completed | Key Files Changed | Verification | Next Suggested Step`.
2. Update `.agents/skills/` if any new commands, dependencies, or architecture conventions were introduced.
