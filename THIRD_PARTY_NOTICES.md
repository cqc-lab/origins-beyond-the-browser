# Third-party material

| Material | Where in this artifact | Origin and license |
|---|---|---|
| Chromium source excerpts and patch context | `measurement/desktop/blink-source/*`, `gate/src/chromium/chromium_tracked.diff`, `gate/patches/e3_contentshell_patch.diff`, `gate/src/act_fix.py`, `gate/patches/e3_patch.py` | The Chromium Authors, BSD 3-Clause; full text in `LICENSES/Chromium-BSD-3-Clause.txt` |
| Android Open Source Project context | `gate/src/aosp/frameworks_base_tracked.diff`, `gate/patches/e2_patch.diff`, the `gate/src/*_fix.py` and `gate/patches/*.py` patch scripts (which quote AOSP lines as anchors), `gate/impersonator/Android.bp` | The Android Open Source Project, Apache License 2.0; `LICENSES/Apache-2.0.txt` |
| Android AppFunctions samples (testing agent, ChatApp) | `apps/agent/`, `apps/provider/` (modified by the authors; each file carries a notice) | Apache License 2.0; `LICENSES/Apache-2.0.txt` |
| AgentDojo benchmark task prompts and fixture data quoted in outputs | `workload-proxy/` | Debenedetti et al., MIT License; `LICENSES/AgentDojo-MIT.txt` |
| Playwright / `@playwright/mcp` / MCP SDK dependency pins | `measurement/desktop/mcp-join-click/package.json`, `package-lock.json` | Microsoft and the MCP SDK authors, Apache License 2.0 / MIT (installed by `npm ci`, not redistributed here) |

Everything else (fixtures, probe and harness scripts, collectors, the files under `gate/src/aosp/new_files/`, logs, and documentation) was written by the authors.
