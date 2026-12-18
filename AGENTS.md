# AI Agent Workspace Instructions (Token-Saving & Mandatory Handoff Rule)

Applies to all AI coding agents operating in `ai_video_translat` (Flutter Android/Mobile port of `AI-Video-Translator`).

## 1. Read Status Map First (Save Tokens)
- Before scanning directories or searching files broadly, **first read `.agents/PROJECT_STATUS.md`** (architecture map, entrypoint, services, build/run commands for `CPH2127`, and latest work log).
- Activate `.agents/skills/project-handoff/SKILL.md` for feature/fix tasks, or `.agents/skills/flutter-android-build/SKILL.md` for Android build/device testing.

## 2. Architecture Non-Negotiables
- **App Name / Entrypoint**: `ai_video_translat` | `lib/main.dart` (Flutter + Provider).
- **Target Device**: Android (`CPH2127`, `android-arm64`), `minSdk >= 24` (required by `ffmpeg_kit_flutter_new`).
- **Core Pipeline Parity with Windows (`tools-ai-translat`)**:
  1. **Audio Extraction**: `FfmpegService` extracts 16kHz mono MP3/WAV from video.
  2. **STT**: `GroqService` (`whisper-large-v3-turbo` / `whisper-large-v3` with `verbose_json` + segment/word timestamps), with Gemini multimodal fallback.
  3. **Translation**: `GeminiService` batch-translates timestamped segments with model router/failover, gender (`M`/`F`) tagging, and slot-duration char budgets.
  4. **TTS**: `TtsService` uses real Edge-TTS WebSocket (`Sec-MS-GEC` v2 DRM) for `km-KH-SreymomNeural`, `km-KH-PisethNeural`, etc., with gender-aware voice routing.
  5. **Mix & Anti-Copyright Export**: `FfmpegService` applies acoustic vocal suppression/ducking, slot-aligned dubbed audio track, optional subtitles, and 7 Anti-Copyright 2026 visual/audio shields (`-map_metadata -1 -map_chapters -1`).
  6. **Licensing**: `LicensingService` matches `KeyGenerator/licensing_core.py` (`ACT-*` HMAC-SHA256 + Neon PostgreSQL HTTP API 1-device lock).
- **Zero Hardcoded User State**: Store API keys, license data, and settings in `SharedPreferences` / app documents directory.

## 3. Mandatory Progress Update Rule (Always Active)
- At the end of every development task (**even if the user did not explicitly ask you to update docs, UNLESS the user explicitly forbids it**):
  1. Update **`.agents/PROJECT_STATUS.md`**: add a concise row in `Work Log` stating date, summary of changes, touched files, verification status, and what comes next.
  2. Update relevant skills in **`.agents/skills/`** if build commands, tests, or architecture conventions changed.
