# Fahim Afandi — فهيم افندي

> Internal package and storage identifiers remain `rofin` / `com.rofin.app` for upgrade continuity.

A private, offline-first money tracker for personal and small-business finances.
Arabic-first with full English support, built with Flutter.

Fahim Afandi keeps every record on the device. There is no account, no server,
and no cloud sync.

Development status and the AI completion plan are tracked in
`docs/ref/project-overview.ref` and `docs/ref/ai-completion-plan.ref`.

## Features

- **Personal and business spaces** — separate ledgers with a combined "All"
  view. Moving money between spaces is a transfer (an owner draw), never income.
- **Accounts** — cash, bank, wallet, savings, and credit-style accounts with
  opening balances, archiving, and per-account balances.
- **Transactions** — income, expense, and transfers with bilingual categories,
  notes, dates, and a searchable / filterable history.
- **Local AI assistant** — type or speak Arabic / English commands to add,
  delete, query, and report on your finances, with a confirmation and undo step
  before anything changes. Built-in deterministic NLU by default, with optional
  on-device GGUF / ONNX models. Runs entirely on-device. Flexible date ranges,
  arbitrary period comparisons, report filters, and previous-period deltas are
  supported.
- **Floating Android assistant** — optional draggable mic bubble over other
  apps (like AssistiveTouch). Tap it to open a compact quick-assistant panel,
  speak a command, and confirm writes without opening or unlocking the full app.
  It is restored natively after reboot while enabled. Toggled in
  **Settings → Local AI & voice**; requires an installed voice model and the
  system "Display over other apps" permission.
- **Budgets** — monthly limits per space and category with live progress.
- **Recurring rules** — automatic due posting on launch plus manual "post now".
- **Reports** — six-month trend, category breakdown, and month-over-month
  comparison.
- **Dashboard** — total balance, monthly income/expenses/net, recent activity,
  budget health, and quick actions.
- **Data portability** — encrypted `.rofin` backups (PBKDF2 + AES-GCM),
  restore with rollback, and UTF-8 CSV export with a BOM for Excel.
- **Privacy** — app lock through the device biometric / PIN / pattern; amounts
  can be hidden from the dashboard.
- **Bilingual UI** — Arabic (default) and English, light / dark / system themes,
  Western digits, and IBM Plex Sans Arabic typography.

## Security and storage

| Concern | Approach |
| --- | --- |
| Database | Hive CE boxes, encrypted with AES-256 |
| Key storage | `flutter_secure_storage` (Android Keystore / libsecret) |
| App lock | `local_auth` using the device credential |
| Backups | PBKDF2-HMAC-SHA256 (210k iterations) + AES-GCM, password never stored |
| Android backup | Disabled (`allowBackup=false`) |
| Assistant | Built-in deterministic NLU + query executor; optional on-device GGUF/ONNX models; no `INTERNET` permission. Model links open in the browser and downloaded files are imported locally |

Data lives in the app documents directory (`~/Documents/rofin_*.hive` on Linux
desktop). Losing the device without a backup means losing the data; create
backups from **Settings → Backup & restore**.

## Local AI assistant

The assistant tab (also reachable from the mic icon on Dashboard, Transactions,
and Reports) turns natural Arabic or English into concrete actions:

- Add an expense, income, or transfer — for example
  `Spent 120 on lunch from cash personal`.
- Delete the latest transaction or a matching set, with undo.
- Aggregate spending or income by amount, count, average, highest, lowest, or
  net, grouped by category, space, account, month, or day.
- Compare periods or personal vs business, list matching transactions, and
  generate a shareable summary report.
- Query flexible periods: explicit dates or months, years, quarters, days,
  weeks, last N periods, since/until, and comparisons between two arbitrary
  periods. Common phrasings such as "last week", "past week", "weekly",
  "monthly", "quarterly" and "annual" are understood, and "last week" means the
  previous calendar week while "last 7 days" is rolling. Reports accept
  category/account/type filters, note/amount filters, and can group by
  day/week/month/quarter/year with zero-filled period breakdowns. Cards show
  exact start/end dates and the resolved period breakdown; the previous-period
  comparison and budgets can be toggled on/off.
- Show help and examples when a command is not understood.

Writes are never applied silently. The assistant shows a preview card and waits
for **Confirm & save**; deletions require selecting and confirming the matching
transactions and can be undone. **Edit in form** opens the normal transaction
editor prefilled with the parsed draft.

Everything is processed on-device by a deterministic bilingual NLU engine and a
query executor that only reads local records — there are no API keys, network
calls, or arithmetic left to a model. The optional hybrid mode accepts a local
GGUF model and validates its structured JSON output; invalid output falls back
to the built-in NLU. The llama.cpp runtime is enabled by default when a GGUF
model is attached and Hybrid mode is selected. It can be disabled at build time
with:

```bash
fvm flutter run -d <device> \
  --dart-define=ROFIN_ENABLE_LLM_RUNTIME=false
```

Attach a `.gguf` file from **Settings → Local AI & voice** to use it. No model
is bundled. In hybrid mode the settings sheet lists curated download pages:
tapping **Download page** opens the page in the device browser, and the app
itself has no `INTERNET` permission. After downloading, return to Fahim Afandi
and attach the `.gguf` file.

### Voice commands

Voice input is optional and runs in a background isolate using 16 kHz PCM from
`record`. There are two offline engine families:

- **TinyASR** — native Rust INT4 Zipformer models (~30 MB gzipped per language,
  low RAM). Arabic and English packs are listed in the settings download box.
  The app ships the small Silero VAD helper; importing the `.tzf.gz` file
  decompresses it into app-private storage automatically. TinyASR recognizes
  one language per model, so choose the Arabic or English model and language
  explicitly.
- **sherpa-onnx** — Whisper, SenseVoice, and Paraformer. Whisper supports both
  Arabic and English in one model; Whisper Small is the higher-accuracy but
  heavier option.

Setup:

1. Open **Settings → Local AI & voice** (or the setup button in the assistant).
2. In **Download models**, tap **Download page** for a model and download it in
   the browser. Fahim Afandi opens the page externally and never accesses the
   network itself.
3. Back in Fahim Afandi, tap **Pick downloaded speech model files** and select
   the downloaded model — TinyASR `.tzf.gz`, or Whisper `encoder`, `decoder`,
   and `tokens.txt`, or a single-file ONNX model (SenseVoice / Paraformer) plus
   `tokens.txt`.
4. Choose the voice language explicitly (Arabic or English) for better accuracy
   instead of Auto.

Voice recording uses Android's `voiceRecognition` audio source with raw PCM
(no AGC/NS/AEC processing), normalizes quiet audio, and transcribes in a worker
isolate. Settings also shows whether the local LLM runtime is ready and the
last run's tokens, speed, and memory metrics.

Recognition is non-streaming, so the UI shows a waveform/timer and then the
final transcript rather than a live transcript. Audio and transcripts stay in
memory and are never written to Hive or disk. Imported models are copied into
`rofin_models/` in the app documents directory and never leave the device.
Android requests `RECORD_AUDIO` only when voice input is used.

### Floating assistant button (Android)

Fahim Afandi can show a small draggable mic bubble above other apps, similar to
AssistiveTouch:

1. Configure a speech model first (see **Voice commands** above).
2. Open **Settings → Local AI & voice** and turn on **Floating assistant
   button**.
3. Grant **Display over other apps** when Android opens the special-access
   screen. The foreground notification keeps the bubble alive; permission can
   be revoked at any time in Android settings.

Tap the bubble to open a translucent quick-assistant panel over the current
app. It starts listening immediately, shows the result or transaction preview,
and still requires **Confirm & save** before writing. Close it (or press back)
to return to the previous app. The floating assistant skips the separate app
lock prompt (the device itself must already be unlocked); opening the full
Fahim Afandi app still requires device authentication. Turning the switch off
stops the service and removes the bubble. The enabled state is remembered
natively so the bubble is restored after a reboot (and app update) when overlay
permission is still granted.

The app adds `SYSTEM_ALERT_WINDOW`, `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_SPECIAL_USE`, and `RECEIVE_BOOT_COMPLETED` for this
feature and still has **no `INTERNET` permission**. The panel is a transparent
activity over the current app because Android requires a visible foreground
surface for microphone capture; Fahim Afandi's assistant logic, database, and
voice model all stay in the single existing Flutter engine.

## Build and run

Flutter is pinned with [FVM](https://fvm.app) (Flutter 3.50.1). Use `fvm` for
every command.

```bash
fvm install
fvm flutter pub get

# Android
fvm flutter run -d <device>

# Personal sideload: one APK per ABI (arm64 is ~70 MB; fat is ~186 MB)
fvm flutter build apk --release --split-per-abi
# Output: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

# Linux desktop (preview; biometrics are bypassed in debug)
fvm flutter run -d linux --debug

# Local LLM runtime is enabled by default; disable explicitly if needed
fvm flutter run -d <device> \
  --dart-define=ROFIN_ENABLE_LLM_RUNTIME=false
```

On Linux, `flutter_secure_storage` needs `libsecret-1`. If the development
headers are missing, point `PKG_CONFIG_PATH` at a local copy before building.

### Android signing

Release builds use the debug key until a keystore is configured. To ship:

```bash
keytool -genkey -v -keystore ~/rofin-upload.jks -keyalg RSA \
  -keysize 2048 -validity 10000 -alias upload
```

Then add `android/key.properties` (never commit it):

```properties
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/to/rofin-upload.jks
```

and wire a `signingConfig` in `android/app/build.gradle.kts`.

## Quality checks

```bash
fvm flutter gen-l10n
fvm flutter analyze
fvm flutter test
```

The test suite covers money/date/currency helpers, balance and budget math,
backup encryption round-trips, Arabic/English assistant NLU parsing, the
assistant query executor (adds, deletes, aggregates, reports), an assistant
widget flow with a fake voice backend, LLM schema validation, local-LLM
lifecycle/capability/resource-sampler tests, and a smoke test of the app shell.

Latest local checks (2026-12-30): `fvm flutter analyze` is clean and the test
suite reports 136 passed, 2 skipped (the opt-in LLM and native TinyASR smoke
tests need model files). The runtime smoke tests are opt-in because they need
local model files:

```bash
# Desktop/VM smoke test
LD_LIBRARY_PATH=build/native_assets/linux \
fvm flutter test test/llm_runtime_smoke_test.dart \
  --dart-define=ROFIN_LLM_MODEL_PATH=/path/to/model.gguf

# On-device spike
fvm flutter test integration_test/llm_runtime_spike_test.dart \
  -d <device-id> \
  --dart-define=ROFIN_LLM_MODEL_PATH=/absolute/path/to/model.gguf
```

## Project layout

```
lib/
  app.dart                 app root, themes, locale, lock gate
  router/                  go_router graph and onboarding redirect
  core/
    ai/                    offline NLU, query executor, local models, voice STT
    ai/llm/                gated fllama runtime, schema, manager, capability gate
    database/              Hive CE setup, repositories, seed data
    models/                immutable models and enums
    providers/             Riverpod repositories, settings, derived data
    services/              finance, recurring, backup, CSV, references, external links
    theme/                 palette, typography, Material 3 themes
    utils/                 money, dates, currency, localization helpers
    widgets/               shared UI building blocks
  features/                onboarding, dashboard, transactions, accounts,
                           categories, budgets, spaces, reports, recurring,
                           assistant, settings, backup, lock
  l10n/                    ARB sources and generated localizations
```

## Notes and limitations

- Spaces and accounts can be archived; deletion is guarded and offers
  archiving when records still reference the item.
- Built-in spaces and categories cannot be deleted, only renamed or archived.
- Recurring rules post when the app opens; there is no background scheduler.
- Voice commands need an externally provided speech model; none is bundled
  except the small Silero VAD helper required by TinyASR. The assistant
  settings sheet embeds download-page links for Whisper, SenseVoice, TinyASR
  (Arabic/English), LFM2.5, and Qwen3 models. Links open in the system browser;
  downloaded files are imported through the system picker into app-private
  storage. Without a model, typing in the assistant works as usual.
- TinyASR is compiled from pinned upstream commit `c2e03f2` (Apache-2.0) into
  stripped `libtinyasr.so` binaries for armeabi-v7a, arm64-v8a, and x86_64 under
  `android/app/src/main/jniLibs/`. See `third_party/tinyasr/` and
  `tool/build_tinyasr_android.sh`.
- The local LLM runtime is compiled in and enabled by default when a `.gguf`
  model is attached and Hybrid mode is selected. Build with
  `ROFIN_ENABLE_LLM_RUNTIME=false` to disable it. A single per-process
  `LocalLlmManager` owns the runtime, serializes requests, and disposes/recreates
  it when the model path changes. Import validates the GGUF header and minimum
  size, and a capability gate checks RAM headroom, ABI support, and free
  storage before hybrid escalation; an unavailable model shows a visible
  fallback banner and replies come from the built-in NLU. Settings shows the
  truthful runtime status (`ready`, no model, missing/invalid file, unsupported,
  low memory, insufficient storage, disabled by build) plus the persisted last
  run metrics, and every assistant reply shows whether it came from the Local
  LLM or Built-in NLU. Hybrid mode escalates queries and reports to the model
  only after deterministic parsing, keeps deterministic dates, filters, and
  intent authoritative, resolves canonical period codes, salvages common
  malformed JSON, and falls back to NLU if the output is unusable. Missing
  periods are no longer silently replaced with a month in the prompt or JSON
  parser; the executor marks an assumed current month explicitly.
- The assistant screen and compact quick panel show a live device-usage strip
  (process CPU %, process RSS, GPU offload status; llama.cpp runs CPU-only so
  the GPU chip shows `CPU only` unless GPU layers are enabled). It polls only
  while listening/transcribing/processing or while expanded; expanding shows
  peak RSS, available/total system memory, and the last LLM token speed/RSS.
- The STT worker is released immediately after transcription or cancellation so
  STT and LLM models do not stay resident together on low-memory phones.
- Release builds are debug-signed. The arm64 sideload APK is ~74 MB; the fat
  APK is larger because it carries three ABIs. Native ONNX, TinyASR, and
  llama/ggml libraries dominate the size.
- The 2026-12-30 release check confirmed no `INTERNET` permission, only
  `USE_BIOMETRIC` / `RECORD_AUDIO` / `USE_FINGERPRINT` plus
  `SYSTEM_ALERT_WINDOW` / `FOREGROUND_SERVICE` /
  `FOREGROUND_SERVICE_SPECIAL_USE` / `RECEIVE_BOOT_COMPLETED` for the optional
  floating assistant, 16 KB ZIP alignment, and 16 KB ELF `LOAD` alignment in
  the arm64 and TinyASR native libraries. Split release APKs: arm64-v8a
  74.6 MB, armeabi-v7a 53.7 MB, x86_64 75.0 MB. Model download links use an
  external-browser intent and add no network permission.
- The floating bubble, translucent quick panel, microphone capture, and offline
  voice pipeline were validated in debug on a Redmi 9C (Android 10,
  armeabi-v7a) with overlay permission granted. The latest auth-free quick
  panel, raw voice-recognition capture, boot restore, and on-device LLM runtime
  changes have not yet been re-validated on a physical device because none was
  attached during the 2026-12-27 build. `AudioRecord` stops when the app goes to
  the background; the bubble is restored on reboot through a boot receiver
  when still enabled/granted.
- Voice accuracy with Whisper Small/TinyASR and local-LLM accuracy, memory,
  and latency still need a golden-set / physical-device pass on a low-memory
  phone. TinyASR was verified with a host-side native smoke test (load model,
  language resolution, silence and non-empty transcript), but not yet on the
  Redmi 9C. The app is still debug-signed for sideloading.
- iOS and macOS runners are not included in this repository yet.
- Biometric unlock is unavailable on Linux; debug builds bypass the lock there.

## License

Application code is provided as-is for the Fahim Afandi project. Bundled IBM Plex
fonts are licensed under the SIL Open Font License; see
`assets/fonts/OFL-*.txt`.
