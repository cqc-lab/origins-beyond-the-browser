# Origins Beyond the Browser — Artifact

Fixtures, probe scripts, patches, and logs for the paper
*"Origins Beyond the Browser: Measuring and Binding Web Document Origin at LLM-Agent Execution Boundaries."*

All results are functional checks: one logged run per condition, no success rates or prevalence estimates.

## Where the results are

| Paper | Files |
|---|---|
| §3 Android accessibility (A1–A3) | `measurement/android/` |
| §3 Desktop snapshots and metadata (D1–D5), Table 2 | `measurement/desktop/` |
| §4.1 One policy, three origin sources (Table 3) | `measurement/desktop/p2-policy-consequence/p2_desktop.txt` |
| §5 Gate patches (Chromium, AOSP) | `gate/src/`, `gate/patches/` |
| §6 Gate evaluation (one build) | `gate/final-build/logs/` |
| §6 Impersonating app | `gate/impersonator/` |

The agent experiments of §4.2 (Experiments A and B) and the measurements of chrome-devtools-mcp, browser-use, and WebDriver BiDi (D6–D8) will be added.

## Re-running

- **Desktop probes:** `python3 <script> <chromium-153-binary>` in each `measurement/desktop/*` folder (Playwright-Python 1.63). Each script starts its own local servers.
- **Stock Android (A3):** `measurement/android/extended-fixture/f3e1.sh` on a stock `google_apis` Android 16 emulator.
- **Gate:** needs the AOSP and Chromium trees at the revisions in `gate/src/REVISIONS.txt`; logs and sources can be inspected without rebuilding.

## Other files

- `NOTES_ON_LOGS.md` — how to read individual logs
- `MANIFEST.txt` — SHA-256 of every file
- `ENVIRONMENT_EVIDENCE.txt` — exact software versions
- `THIRD_PARTY_NOTICES.md`, `LICENSES/` — third-party material
