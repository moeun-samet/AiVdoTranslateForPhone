# Gemini / Antigravity Workspace Rule

This workspace shares unified AI agent rules and handoff tracking in `AGENTS.md` and `.agents/`.

1. **Token-Efficient Startup**: Read `.agents/PROJECT_STATUS.md` first instead of doing broad codebase scans.
2. **Skills**:
   - `.agents/skills/project-handoff/SKILL.md`
   - `.agents/skills/flutter-android-build/SKILL.md`
3. **Automatic State & Skill Maintenance**: Whenever completing any implementation, bugfix, or build task (even unprompted, unless explicitly forbidden by the user), update `.agents/PROJECT_STATUS.md` with where the project currently stands and update affected skills under `.agents/skills/`.
4. **Verification Gate**: Run `flutter analyze` and `flutter test` after code changes; run `flutter run -d CPH2127` (or `flutter build apk`) when verifying on Android hardware.
