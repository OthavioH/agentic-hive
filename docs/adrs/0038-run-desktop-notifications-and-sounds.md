---
status: accepted
---

# Desktop notifications and notification sounds for run activity

The app now shows a desktop notification when a run succeeds or fails, when a pause waits for a human answer (human asked), and when a permission request arrives. The app also plays its own notification sound for a run that succeeds, a run that fails, and an `ask_human` pause. The backend already broadcasts `runEvent` and `pauseCreated` to every client, so this is a frontend-only feature. The only backend change is four global settings.

## Decision

- **Frontend only, live events only.** The app reacts only to `runSucceeded`, `runFailed` and `pauseCreated` events it receives live over the WebSocket. Nothing is replayed after app start, a reconnect or a sync, even if a pause is still pending. Nothing fires when the app has quit (ADR 0016), but notifications do fire whatever the window state, focused or hidden to the tray.
- **Which runs notify.** Run succeeded and run failed notify only for top-level runs (no `parentRunId`), so a fan-out (ADR 0029) gives one notification. Pauses notify from any run. Cancelled, interrupted and `cancellationUncertain` runs do not notify.
- **Sounds come from the app, never from the OS.** Every run-activity notification is silent at the OS level, because Windows and most Linux daemons would otherwise play their own default sound on top of ours. The app plays `run_succeeded.mp3`, `run_failed.mp3` and `human_asked.mp3` from `frontend/assets/sounds/`. Approval pauses and permission requests have no sound. Only one notification sound plays at a time: a new sound stops the one playing. The usage-limit notification is unchanged and keeps the OS default sound.
- **Audio engine: `flutter_soloud`.** It uses SoLoud and miniaudio and is bundled with the app, so it decodes MP3 on Windows, Linux and macOS without system libraries. We rejected `audioplayers` because it needs GStreamer at runtime on Linux. The player sits behind one app abstraction (ADR 0012), and tests use a fake.
- **Settings.** There are four global, backend-stored toggles, all on by default, like `usageNotifications`: run succeeded, run failed, human asked (covers both `ask_human` and approval pauses) and permission requested. Each toggle controls both the notification and its sound. Sound has no separate setting. The toggles go in the existing Notifications section of Settings, below usage limits.
- **Click.** Clicking a run-activity notification shows and focuses the window and opens that run's page, so a notification carries a payload. Clicking a usage-limit notification still opens Overview. Notifications are not removed when their pause is resolved.
