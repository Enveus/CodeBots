# CodeBots Station — Progress Tracker

## Setup

### Install Godot 4
1. Download **Godot 4** (standard, not .NET) from https://godotengine.org/download/
2. Extract the executable anywhere (no installer needed)
3. Launch Godot, click **Import**, navigate to this folder, select `project.godot`
4. Click **Edit** to open the project
5. Press **F5** (or the Play button) to run

### Headless validation (before running)
```
"<path-to>/Godot_v4.x_console_win64.exe" --headless --quit --path "C:\Users\TerrenceNichols\OneDrive - Texas Timberjack\Documents\GitHub\CodeBots"
```
Any parse errors will print to console without opening a window.

---

## ✅ Implemented

### Core Engine
- [x] Godot 4 project with GDScript, 1280×720 window, pixel-art nearest-filter rendering
- [x] `GameManager` autoload — bot registry, BotState enum, signals, push_log(), clear_bots()
- [x] `GameData` autoload — projects/workers/settings persisted to `user://codebots.json`
- [x] `HotReload` — polls `scripts/` every 0.75s, auto-reloads scene on any `.gd` save

### Project & Worker System
- [x] **Settings dialog** — configure default base directory for project folders (gear icon in HUD)
- [x] **Add Project dialog** — name, folder path (with Browse), worker assignment
  - Shows existing workers with `[busy]` indicator
  - "New Worker" button opens character select
  - If a worker already has a project, new projects are queued
- [x] **Character Select dialog** — name, 4 bot styles (Standard/Scout/Heavy/Drone), 6 accent colors
  - Animated BotPreview for each style
  - Flow: Add Project → New Worker → Character Select → back to Add Project → confirm

### Station & Rooms
- [x] Dynamic room grid from `GameData.projects` (max 3 columns, auto-rows)
- [x] Rooms self-centre on screen, accounting for 42px HUD bar
- [x] **Break Room** — permanent amber lounge always at slot 0
  - Couch + coffee table (animated steam mug), coffee machine (blinking screen, drip animation)
  - 3 charging pods with fill-bar + LED animations, swaying potted plant
  - Shows idle worker avatars with name tags and bob animation
  - Displays "Everybody's working..." when no one is idle
- [x] Each project room shows: project name, worker name, folder path (truncated), glowing state dot
- [x] Rooms have outer multi-ring glow matching accent color + ambient floor pool
- [x] Animated furniture: terminal desks, storage units with LEDs, power conduits

### Bots
- [x] 4 bot styles (Standard, Scout, Heavy, Drone) with distinct pixel-art shapes
- [x] Per-worker accent color applied to each bot and its room
- [x] Wander AI within room bounds
- [x] After 7 seconds idle, bots drift to the room's bottom exit edge (heading to break room)
- [x] 5 states with distinct visuals: IDLE, WORKING, THINKING, ERROR, OFFLINE
- [x] Click detection — click bot opens side panel
- [x] Selected bot shows highlight ring

### UI & Camera
- [x] HUD top bar: title, `⚙ SETTINGS`, `+ ADD PROJECT`, `F1 DEBUG`, live clock
- [x] **Camera pan** — left-click drag moves the view (5px threshold avoids accidental pans)
- [x] **Camera zoom** — scroll wheel zooms toward mouse cursor (0.25× – 3.5×)
- [x] Bot panel slides in from right on click (fixed to screen, unaffected by camera)
- [x] Debug overlay (F1) — live bot states + log buffer
- [x] Animated starfield (280 twinkling stars + 12 bright clusters), nebula blobs, CRT scanlines

### AI Model Integration (Phase 2 UI)
- [x] **ModelPicker** — OptionButton with 18 curated featured models (★ prefix) shown instantly; fetches full OpenRouter catalogue when API key is set; separator between featured/all; handles separator-click revert
- [x] **Settings dialog** — OpenRouter API key field (secret/masked input), saved to `user://codebots.json`
- [x] **Character Select** — AI Model section with ModelPicker; selected model stored in worker dict
- [x] **GameData** — `model` field on workers, `update_worker_model(name, model)`, `openrouter_api_key` in settings
- [x] **BotPanel** — gear icon (⚙) button emits `settings_requested(bot_name)` signal
- [x] **BotSettingsDialog** — per-bot model change dialog (layer=30); `show_for_bot(name)` pre-selects current model; SAVE updates worker via GameData

---

## 🔧 Known Limitations / Not Yet Implemented

### Gameplay
- [ ] Bots walk through furniture (no pathfinding)
- [ ] Bot state is randomly assigned at startup — no real AI connection yet
- [ ] Progress bar always 0 (no real task tracking)
- [ ] Worker queue visible in AddProjectDialog but not shown in room UI

### Visuals
- [ ] No animated transitions on state changes
- [ ] No corridor/doorway art between rooms
- [ ] No ambient particle effects

### UI
- [ ] Bot panel shows one bot at a time only
- [ ] No notification toasts on state change
- [ ] No fullscreen toggle

### AI Integration (Phase 2)
- [x] **BotPanel chat UI** — replaced static placeholder with scrollable RichTextLabel + LineEdit input + Send button
- [x] **OpenRouter chat completions** — BotPanel POSTs to `/v1/chat/completions`; bot state → WORKING while waiting, IDLE on success, ERROR on failure
- [x] **Conversation history** — per-bot message history maintained; last 20 messages sent as context each turn
- [x] **System prompt** — each bot told its name, project name, and folder path for contextual responses
- [x] **Error handling** — 401/429/network errors shown inline in chat, bot state set to ERROR
- [ ] Streaming responses (currently waits for full response)
- [ ] Task/progress sync from running Claude Code sessions (Phase 3)

---

## 📋 Future Ideas

- Sound effects (ambient hum, click sounds, state-change beeps)
- Animated data packets traveling between rooms along conduits
- Bot "mood" system based on task success/failure rate
- Leaderboard: which bot completed the most tasks today
- Room upgrade system (better terminals = faster bot)
- Screensaver mode: bot sits at desk and "types"
- Export run report as PDF/HTML
- Tray icon with station status
