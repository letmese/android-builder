# Glassdoor APK — OAuth deep-link battery (Bugcrowd glassdoor-ogbb research)

Purpose: test the exported deep-link surface of the Glassdoor Android APK (13.17.0) on a
CI emulator. Static analysis (2026-12-21) found `MainActivity` exported with VIEW intent
filters for:
- host `glassdoor.onelink.me` (OneLink)
- schemes `glassdoor` + `indeed`
- path `/code`
- paths `/signout/completed` and case-variants of `/Auth/Login/Oauth2/Code/Indeed`

Open question the battery answers: what does the app DO with a fabricated OAuth code
delivered via these links (token-exchange attempt? crash? ignored?), which path/case
variants are actually routed, and what `signout/completed` does to an app state.

## Run
1. GitHub → android-builder repo → Actions → "Glassdoor APK Deeplink Test (BC)" → Run workflow.
2. ~15-25 min. Artifacts: `deeplink-results` (screenshots per link, am-start outputs,
   full + filtered logcat, dumpsys package/intent-filter dump).

## Interpret
- `am_start_NN.txt`: `Status: ok` + resolved `Activity:` line = link accepted and routed.
  `Status: .../Activity not found` = variant not routed.
- `logcat_filtered.txt`: look for Indeed/OAuth token-endpoint URLs, error strings
  ("invalid_grant", "code", "state"), crashes (AndroidRuntime).
- `NN_launch.png` / `link_NN.png`: app screen after each link (manual eyeball).
- `dumpsys_package.txt`: installed-build intent filters (cross-check vs manifest analysis).

## Notes / hygiene
- APK is fetched at RUNTIME (apkpure/apkcombo) — nothing is committed to this repo.
- No app login is performed in v1 (logged-out behavior of the exported surface is the test).
- Workflow is `workflow_dispatch` only — never runs automatically, never part of the
  keyboard build.
- After the Glassdoor research closes: delete this folder + the workflow file.
