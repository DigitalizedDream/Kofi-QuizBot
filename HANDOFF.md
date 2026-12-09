## Rayfield official loader and UI diagnostics — 2026-12-04

- Updated `quizbot.luau` from version 2.8.2 to **2.8.3**.
- Replaced the third-party Rayfield source URL with the official Sirius loader: `https://sirius.menu/rayfield`.
- Followed the documented load pattern but split it into explicit stages: download source, compile source, run loader, and create QuizBot window. This preserves the existing legacy Rayfield API and `CreateWindow` configuration; it does not migrate the UI to Gen2.
- Added checks for an empty HTTP response, failed compilation and an invalid loader return value. The error notification and warning now identify the exact UI initialization stage.
- Version file updated to 2.8.3.
- Documentation consulted: `https://docs.sirius.menu/llms.txt`, the Rayfield overview and Getting Started / Load Rayfield page. The official docs specify `local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()` and recommend loading only from that official URL.
- Commits: script ce605ac4e639401fed03941ab3023b8f2cc3eb0f; version d7d61b8a42f2839764d4c3c4cb12b5099b9333c5.
- Validation: source-level check only. No Luau compiler or live Roblox runtime is available, so the original coroutine error is not yet confirmed fixed. If it persists, the new warning identifies whether it occurs during download, compilation, loader execution, or window creation.

# Kofi QuizBot — Project handoff

Last updated: 2026-12-04

This file is the handoff note for the next ChatGPT session. Read it before making further changes.

## Repository

- GitHub: `DigitalizedDream/Kofi-QuizBot`
- Working branch: `master`
- Do not create a branch unless the user asks.
- Existing Roblox Luau script is an executor-based script. Preserve existing gameplay features and make incremental changes.

## Project goal and confirmed architecture

Kofi QuizBot is becoming a global quiz platform.

- Public website: quiz discovery, quiz builder, analytics and leaderboards.
- Roblox script: gameplay, quiz download/cache and result submission.
- Kofi API: authentication, permissions, validation and rate limits.
- Private Supabase database: creator accounts, drafts, answer keys, player records, versions and raw analytics.
- Public data only: approved public quiz catalog, public leaderboards and aggregate statistics.
- Future Discord bot: use a separate authenticated API client; never receive direct database access.

Publishing policy:
- Regular users can create and edit their own drafts and submit them for approval.
- Trusted creators can publish their own quizzes.
- Administrators can approve/reject submissions and grant/revoke trusted status.
- Enforce permissions server-side, not only in website UI.

Important security caveat: Roblox executor clients are user-controlled. API-side answer validation can calculate correctness from the private answer key, but clients can still fabricate selected answers, identities and response times. Do not describe the leaderboard as cheat-proof.

## Website deployment and account

The user reports that the website is deployed on Cloudflare Workers and clarified the new account-level Workers hostname:

- Cloudflare account Workers subdomain: `astrakofi.workers.dev`
- Worker name: `kofi-quizbot`
- Expected full Worker URL: `https://kofi-quizbot.astrakofi.workers.dev/`
- The account-level hostname is `astrakofi.workers.dev`; do not mistake it for the complete app URL.
- Hosting type indicated by the hostname: Cloudflare Worker on a `workers.dev` domain. This is not a confirmed Cloudflare Pages deployment.
- Website account username: `astra`.
- Supabase profile for Astra was verified on 2026-12-04:
  - `role = 'admin'`
  - `is_trusted = false`
  - Profile UUID: `584188b2-1dd1-498d-afce-827e2ddc56c9`
- The user explicitly approved promoting Astra. The update was executed in Supabase and queried again to verify the admin role.
- Astra is an administrator. The separate trusted-creator flag remains false; admin permission already permits publishing through the current API and the role can grant/revoke trusted status for other creators.
- Website users may need to sign out and sign back in / refresh their session before UI reflects the new admin role, depending on how the website loads the profile.

The previous account subdomain was `giannisbalomenos14.workers.dev`. The user changed it to `astrakofi.workers.dev` to avoid exposing the old identifier in the public hostname. Do not revert to or recommend the old hostname.

Next website tasks:
1. Open `https://kofi-quizbot.astrakofi.workers.dev/` and verify the site actually loads.
2. Test the live site's Supabase API configuration and core pages.
3. Check whether the Cloudflare Worker deployment is connected to the current GitHub repository and automatically updates from `master`; do not assume it does.
4. Test Astra's admin UI and admin API permissions using the user's own signed-in session; do not ask for passwords or tokens.
5. Keep deployment type and URL accurately documented.

## Supabase project

- Project ref: `shkpktwqfcrsbwltszqn`
- Project URL: `https://shkpktwqfcrsbwltszqn.supabase.co`
- Region: `eu-central-1` (EU Central)
- Status last checked 2026-12-04: ACTIVE_HEALTHY
- PostgreSQL version last checked: 17.12.0.002
- Never put a service-role/secret key in website or Roblox code. Keep server secrets in Supabase Edge Function secrets.
- All inspected public tables had RLS enabled on 2026-12-04.
- The database contains one profile (Astra). The original built-in quiz bank has now been migrated (see the migration section below); player stats, quiz attempts and answer events were still empty immediately after migration.
- The database has the existing platform tables plus:
  - `api_rate_limits`: hashed client-IP rate-limit buckets; raw IPs are not stored.
  - `quiz_versions`: immutable published quiz snapshots containing private answer keys.

### Built-in quiz migration — completed 2026-12-04

- Source: the `--- Questions ---` built-in definitions in `quizbot.luau` version `2.7.5` on `master`.
- Imported **53 separate quiz sets**, **265 questions**, and **1,042 answer options**.
- Preserved category, difficulty, question order, answer-option order, and question point values.
- In the legacy script, `question.New` initializes `rightAnswerIndex = 1`; the optional third `Add` argument is the point value, not the correct-answer index. Migration therefore correctly marks the first listed answer as correct for every question.
- Legacy default question timeout is 10 seconds; migrated questions use `time_limit_seconds = 10`.
- Each quiz has an immutable version-1 snapshot in `quiz_versions`; these snapshots retain the correct-answer flags for server-side scoring.
- All 53 imported quizzes are set to `visibility = 'public'`, `approval_status = 'approved'`, `version = 1`, `published_version = 1`, authored by Astra's admin profile. These are the platform's original built-in/official quizzes, published by the administrator rather than treated as community submissions.
- Idempotency marker in quiz slugs: `builtin-v275-`.
- Post-import verification on 2026-12-04 confirmed 53 quizzes, 265 questions, 1,042 answers, 53 published versions, 53 public+approved quizzes, zero questions with invalid answer counts, zero questions with other than exactly one correct answer, and zero snapshot/question-count mismatches.
- No player stats, quiz attempts or answer events were created by this import.
- Rate-limit RPC: `consume_api_rate_limit`, restricted to service_role.
- Question analytics RPC: `get_public_question_analytics`, restricted to service_role.
- Player-stat update RPC: `increment_player_stats`, restricted to service_role.
- First-admin bootstrap is complete: Astra's profile role was explicitly promoted to admin and verified. Do not repeat bootstrap or promote another account without user instruction.

Do not assume the previous audit is permanently current. Re-check database schema, RLS, function secrets and Supabase advisories before extending or exposing functionality.

## Deployed API

Supabase Edge Function:
- Name/slug: `kofi-api`
- Last observed status: ACTIVE
- Last observed deployed version: 21
- JWT gateway verification is disabled; the function handles public routes and checks bearer tokens itself for protected routes.
- Base URL: `https://shkpktwqfcrsbwltszqn.supabase.co/functions/v1/kofi-api/v1`

Implemented routes in the deployed function:
- `GET /health`
- `GET /analytics`
- `GET /analytics/questions`
- `GET /leaderboard?limit=20`
- `GET /quizzes?limit=20&search=...`
- `GET /quizzes/:id`
- `POST /attempts`
- `POST /quizzes/:id/publish`
- `POST /admin/quizzes/:id/review`
- `POST /admin/creators/:id/trust`

The API rate-limits GET and POST requests per hashed client IP. Quiz reads return answer option text but never return correct-answer flags. Published snapshots preserve the answer key server-side. Attempt submissions must identify the published quiz version; the API checks submitted answer IDs against the private snapshot and computes correctness and points itself.

Potential follow-up review items:
- Inspect the actual deployed source and exercise each route with safe test data.
- Review whether publishing and version snapshot creation should be made fully transactional (currently snapshot insert and quiz update are separate operations).
- Review attempt insertion/event insertion/stat increment atomicity and idempotency; avoid duplicate stats if a request is retried.
- Review analytics endpoint exposure and ensure only intended aggregate data is public.
- Ensure all protected creator operations enforce ownership and role checks.
- Review CORS/rate-limit strategy for production.
- Verify required Supabase Edge Function secrets are configured. The function code reads `SUPABASE_SECRET_KEYS` (JSON, using `default`) with a fallback to `SUPABASE_SERVICE_ROLE_KEY`; do not ask the user to paste secrets into chat.

## Website source in repository

- Main file: `website/index.html`
- Deployment instructions: `website/README.md`
- Architecture notes: `ARCHITECTURE.md`
- The website is a static HTML/JavaScript site, no build step.
- Existing UI includes landing page, quiz catalog/search, leaderboard, aggregate analytics, question insights, Supabase Auth sign-up/login and quiz builder/draft/review/trusted-publish controls.
- Last checked JavaScript syntax was valid.
- Latest known website change defaults quiz visibility to public-after-approval.
- The quiz builder includes a complete question editor, creator quiz library/draft editing, per-question scoring multipliers and time limits, and draft/review/trusted-publish actions. See the detailed builder sections below.

The Worker URL has been supplied by the user but has not yet been independently verified in this handoff update. Do not claim that authentication, data loading or publishing workflows have been tested end-to-end.

## GitHub changes made during initial platform foundation

Known latest website commit before the latest handoff update:
- `e6bdfb009a623f60cc455c6f8ca1f415399c7939`
- Message: `[BUILDER] Default quiz submissions to public visibility`

Other files added/updated:
- `ARCHITECTURE.md`
- `website/README.md`
- `website/index.html`

The Roblox script is currently version 2.8.1; see the migration and performance notes below.

## Next development priorities

1. Verify the live Worker URL and test website-to-Supabase connectivity.
2. Confirm Worker deployment source/repository and automatic deployment behavior.
3. Test Astra's admin UI and admin API permissions.
4. Add creator-side draft management (list, reopen and edit saved drafts) and improve multi-step save transaction handling.
5. Test signup/login, quiz draft creation, review submission, trusted publishing, public catalog, leaderboard and analytics.
6. Inspect current Supabase schema and deployed Edge Function source; verify secrets are configured without exposing them.
7. Harden API transactionality/idempotency and authorization before production use.
8. Add completed-attempt submission to the API while preserving current gameplay (quiz download/cache migration is complete).
9. Add a transactional draft-save API if direct RLS-protected multi-request writes prove unreliable; current website builder saves via authenticated Supabase writes.
10. Build the in-script quiz editor.
11. Add Discord API client integration later.


## Roblox quiz database migration — committed 2026-12-04

Latest script changes:
- `quizbot.luau` version is now `2.7.6`; `version_number.luau` returns `2.7.6`.
- Commit `5c8b98fed84bf9e5ef6998c639e103f168b0e123`: `[MIGRATION] Load published quizzes from Kofi API`.
- Commit `e97e3365fa670af8aa7c69fc2df42c4988714ade`: `[VERSION] Bump version number to 2.7.6`.
- All 53 embedded quiz definitions were removed from the Luau script.
- The script downloads the public quiz catalog from `GET /v1/quizzes?limit=100`, then retrieves each quiz's published snapshot from `GET /v1/quizzes/:id`.
- It maps quiz category/difficulty and each question's text, points, answer text and answer IDs into the existing `categoryManager` / `question` data structures.
- Answer IDs are shuffled in parallel with answer text so each displayed option still maps to the correct database answer ID.
- The downloaded payload is stored in `quizbot_quiz_cache.json`. When the API is unavailable, the script falls back to this file. First launch requires network access; if one quiz detail request fails during a fresh download, the script falls back to the existing cache rather than loading an incomplete catalog.
- Quiz-detail API responses continue to omit `is_correct`. A new `GET /v1/check-answer` endpoint validates one selected answer against the private published snapshot and returns only a boolean. The script uses it for Quiz and Kahoot correctness and to resolve the correct answer at timeout.
- The answer-check route is a limited oracle rather than cryptographic protection: the function rate-limits all GET requests to 120 per minute per hashed IP, but a caller could test answer IDs over repeated requests. The executor client remains user-controlled.
- Supabase Edge Function `kofi-api` is deployed ACTIVE at version 12. The route source was re-read after deployment to verify the new endpoint is present.
- The database still has the migrated bank: 53 quizzes, 265 questions, 1,042 answers and 53 published snapshots.

Validation limits:
- GitHub source was re-fetched after the commit. The embedded bank is absent, the new API loader/cache and answer-ID-preserving shuffle are present, and the script header reads 2.7.6.
- Supabase reports `kofi-api` ACTIVE version 12. The API endpoint was not directly HTTP-tested in this environment, and the Roblox script has not been run in an executor or live Roblox game. Do not claim in-game success.
- No Luau interpreter/analyzer was available in the environment, so no Luau compile check was performed.
- The script currently retrieves quizzes and checks answers, but does NOT yet submit completed player attempts to `POST /v1/attempts`. Global leaderboard and question analytics remain unpopulated until that is implemented and tested.

Next steps:
1. Test first-run download, 53-quiz load, cache creation and offline fallback inside Roblox with an executor that supports `game:HttpGet`, `isfile`, `readfile` and `writefile`.
2. Verify question shuffling, answer correctness, timeout reveal, Quiz mode and Kahoot mode in a live game.
3. Add completed-attempt submission to `POST /v1/attempts`, with careful handling of per-player answer histories, duplicate submissions and the API's 30 POST/minute limit.
4. Only then verify that player stats and question analytics populate correctly.

## Roblox first-run loading performance improvement — 2026-12-04

- User reported first-run client lag after database migration; the prior script issued 1 catalog request plus 53 sequential quiz-detail requests.
- Added `GET /v1/quizzes/bulk?limit=100` to `kofi-api`. It fetches approved public quiz metadata and published snapshots server-side, returns all quiz details in one response, and removes `is_correct` from every answer.
- Deployed `kofi-api` ACTIVE version 13.
- Updated `quizbot.luau` to use the bulk endpoint, eliminating the 53 per-quiz HTTP calls.
- Quiz cache writing now runs in `task.spawn`, separate from the main startup sequence.
- Quiz/category construction yields with `task.wait()` every five quiz entries and every 20 questions, giving the Roblox client opportunities to render between batches.
- Script version is now `2.7.7`; `version_number.luau` returns `2.7.7`.
- Script commit: `926b76cf4e5dc39754e70583f7abfe2f939ba373` — `[PERFORMANCE] Fetch quiz bank in one bulk request`.
- Version commit: `6be183c4c1c983cbb1dabeb76ab396525dbb1dc9` — `[VERSION] Bump version number to 2.7.7`.
- The old sequential download pattern is absent in the re-fetched script source. The bulk endpoint is present in the re-fetched deployed Edge Function source; API status ACTIVE, version 13.
- The API response and live client frame-time improvement have not been independently measured in this environment. User should test version 2.7.7 in Roblox and report whether first-run lag is resolved.
- Expected behavior: one bulk HTTP request, then incremental local construction. Cache write happens in a background task. On subsequent runs, existing cache fallback remains available if API access fails.

## Working rules

- Make real changes and commits when the user asks for implementation; do not claim unperformed tests.
- Preserve existing features and avoid unnecessary rewrites.
- Never commit secrets, service-role keys, passwords, access tokens or user credentials.
- Do not expose private player records, raw answer histories or correct-answer flags through public endpoints.
- Clearly distinguish completed, deployed, tested and still-pending work.


## Website quiz builder completion — 2026-12-04

- Completed the question editor UI in `website/index.html`; the previous placeholder notice was removed.
- Added an Add question action and per-question Remove action. The editor keeps at least one question and caps quizzes at 50 questions.
- Each question now has an editable prompt (maximum 500 characters), four editable answer choices (maximum 250 characters each), and a single correct-answer selector.
- Added per-question points (1–100) and time limits (5–180 seconds), saved into the existing `quiz_questions.points` and `time_limit_seconds` columns.
- Added separate actions to Save draft, Submit for review, and (for trusted creators/admins only) Publish now.
- Drafts are inserted with `approval_status='draft'`; review submissions use `pending`; trusted publishing first saves an unpublished draft and then calls the server-side `POST /v1/quizzes/:id/publish` endpoint. The API independently checks the user's trusted/admin profile and quiz ownership before publishing.
- Verified current RLS policies: authenticated creators can create their own draft/pending quizzes and write questions/answers only for their own unpublished quizzes. The profile query is limited to the signed-in user's own profile.
- Supabase schema already supports points and time limits; no database migration or secret-key exposure was needed.
- Commits:
  - `afe25c7bf074c83ae05cfcc4a17c7b5fcaae837f` — `[WEBSITE] Complete quiz question editor and publishing actions`
  - `25fa3d9016e756105ea81a7d81df512de10d0e6c` — `[WEBSITE] Add quiz builder validation limits`
  - `3aa37b4f794af9be9e1df07cddfa1a15fa06c685` — `[WEBSITE] Add per-question scoring and time limits`
- The website README was updated to reflect the builder.
- Validation: source and schema/RLS were inspected, and the code paths/DOM element IDs were checked against the builder implementation. A live browser sign-up/save/review/publish test was not run, and Cloudflare deployment was not triggered or confirmed.
- Remaining builder improvement: make multi-step quiz/question/answer creation transactional (current save uses several authenticated Data API requests, so a failed mid-save can leave an incomplete draft; edits replace the question set and can similarly be interrupted).

- Follow-up commit `45e9de49825709c86af1fd68b3894a434119c403` — `[WEBSITE] Add creator quiz library and draft editing`. The builder now lists the signed-in creator's quizzes and allows reopening/editing unpublished drafts, pending submissions and rejected quizzes. Published quizzes are read-only in this builder.

- Final source validation after the draft-editing follow-up: the website module body parses as JavaScript; all static `$('id')` references resolve to existing DOM IDs; no duplicate HTML IDs were found. This is a source-level check, not a live browser/Cloudflare test.


## Question points multiplier presets — 2026-12-04

- Replaced the numeric question points input in the website builder with a dropdown labeled `POINTS MULTIPLIER`.
- Quick choices: `1× — Normal points`, `2× — Double points`, `3× — Triple points`, and `5× — Five times points`.
- The selected numeric multiplier is still saved in the existing `quiz_questions.points` column; no database migration was needed.
- When reopening an older draft with a non-preset integer multiplier, the editor adds a temporary custom option so its saved value is not silently changed.
- The Roblox script already loads `questionInfo.points` as the question value, announces `N× points for question` whenever the value is above 1, and applies the multiplier to correct-answer points.
- Commit: `3c345602cee18f8738e1e73355fff0745fe7c523` — `[WEBSITE] Add quick question point multiplier choices`.
- Validation: website module JavaScript parses; no duplicate HTML IDs or missing static DOM references; dropdown presets and numeric serialization were confirmed in source.


## Pre-made quiz additions — 2026-12-04

Completed every item previously listed in `to-be-made` and imported the quizzes into the Kofi QuizBot Supabase database as official public quizzes authored by Astra (admin):

- `History of Food — Easy` (category: History of Food, difficulty: easy)
- `History of Food — Medium` (category: History of Food, difficulty: medium)
- `History of Food — Medium 2` (category: History of Food, difficulty: medium)
- `History of Food — Hard` (category: History of Food, difficulty: hard)
- `Guess the Cute Animals! — Easy` (category: Cute Animals, difficulty: easy)

Quiz style follows the existing pre-made bank: five concise multiple-choice questions per quiz, four answer choices per question, one correct answer, 10-second timer, 1 point for the first four questions and 2 points for the fifth. Correct answers are stored in the private database and immutable version-1 published snapshots; public quiz payloads continue to omit correctness flags.

Database verification after insertion:
- 5 new quizzes, 25 questions and 100 answer options.
- All five quizzes are `visibility='public'`, `approval_status='approved'`, `version=1`, `published_version=1`.
- Every question has exactly four answers and exactly one correct answer.
- Each quiz has one version-1 snapshot with five questions; snapshot question text matches the live question rows.
- No schema changes were required.
- The completed entries were removed from `to-be-made`; the file remains as an empty future-work list.

The database changes were executed and verified. Live website/Cloudflare refresh and in-game Roblox loading were not tested in this session; the quizzes should be available through the existing public quiz API after the website/client refreshes its catalog.


## Sticky Add question toolbar — 2026-12-04

- Updated `website/index.html` so the Questions toolbar (including `＋ Add question`) uses sticky positioning while scrolling through the quiz form.
- The toolbar sticks 88px below the viewport top, beneath the 78px sticky site navigation, with an opaque panel background, divider and stacking order so question content does not show through it.
- This is a CSS/markup-only change; question creation, validation, the 50-question limit and save behavior are unchanged.
- Commit: `90359242e7ab15be7a815534b7890ccd5f0c1692` — `[WEBSITE] Keep Add question toolbar visible while scrolling`.
- Source inspection confirms the sticky class is on the Questions toolbar and the existing Add question handler is unchanged. A live browser/mobile scroll test and Cloudflare Worker deployment were not performed; deployment behavior remains unverified.


## Script quiz list matches website titles — 2026-12-04

- Changed the published quiz loader in `quizbot.luau` to create each script quiz entry using `quizInfo.title` instead of grouping entries by `quizInfo.category` and `quizInfo.difficulty`.
- The script's quiz selection list now uses the same individual quiz titles shown in the website catalog (for example, `Pastriez Basics`) rather than showing only broad category labels such as `Roblox`.
- The quiz's category and difficulty remain stored in the published database record and website; this change affects the script's selection label/grouping only.
- Existing API loading, answer verification, point multipliers, cache behavior and question contents are unchanged.
- Commit: `21a4c6f412ed2c7a9ba798a111a0c6a50101c21e` — `[QUIZZES] List published quizzes by website title`.
- Source inspection confirms the loader now prefers the published title with category fallback. No Luau compiler or Roblox runtime test was available; user in-game verification is still needed.

## Automatic GitHub self-update — 2026-12-04

- Replaced the startup-only outdated-version clipboard prompt with an automatic GitHub update handoff.
- On launch, the script executes the GitHub `version_number.luau` file and compares its returned version with the embedded `VERSION`.
- When versions differ, it downloads the latest `quizbot.luau` from the repository's `master` branch, compiles it with the executor's `loadstring`, releases the single-instance guard, and starts the replacement script. The old startup copy then returns.
- The update check occurs before quiz gameplay tasks/connections are created, avoiding the problem of leaving old gameplay loops running during a handoff.
- If the version check, download, or compilation fails, the current script continues and reports the failure. It does not intentionally terminate the working copy before the replacement source has downloaded and compiled.
- This is a startup check, not a background poll while a quiz is running. It requires the executor to support `game:HttpGet` and `loadstring`, which the existing version check already relied on.
- The update executes repository code from `master`; only update from the trusted project repository. No cryptographic signature verification is implemented.
- Source-level verification only; no Luau compiler or live Roblox executor was available to test the handoff.

## Global leaderboard and analytics attempt submission — 2026-12-04

- Root cause of empty global stats: the Supabase API already implemented `POST /v1/attempts`, but `quizbot.luau` never called it. The live database had 0 quiz attempts, 0 answer events, and 0 player-stat rows at investigation time.
- Script now records each participating player's latest selected answer per published quiz question, including incorrect answers. In Quiz mode, a retry replaces that player's earlier answer for the same question; in Kahoot mode the existing one-answer lock remains authoritative.
- Each recorded answer includes the immutable quiz question ID, selected answer ID, and elapsed response time. At normal quiz completion, the script submits one attempt per participating player to the existing API. The API validates the quiz version and answer IDs against the private published snapshot, writes `quiz_attempts` and `answer_events`, then updates `player_stats` through `increment_player_stats`.
- Local/non-database quizzes are ignored. Players who did not submit any answer are not counted as having played the quiz. Attempts are only published after a quiz reaches its normal completion; manually stopping the quiz early does not publish partial attempts.
- Upload failures are logged in the executor console and surfaced with a notification; successful uploads are logged with the number of player attempts submitted.
- Version bumped to 2.7.8 so the startup GitHub updater can fetch this change.
- Existing API calculates stored points from correct answers and the published question point values. Its global points may not exactly mirror all in-game bonuses or Kahoot time-decay scoring; client-side game scoring remains separate.
- Database/API schema did not need changes. Source and database counts were checked; live Roblox POST execution, analytics refresh, and leaderboard display still require an in-game test.


## Startup version display — 2026-12-04

- Added a console message immediately after the automatic-update handoff check: `[Kofi QuizBot] Running version 2.7.8` (the version is read from the script's embedded `VERSION` constant).
- Because this runs after the self-update check, an outdated copy that successfully updates will return without printing its old version; the replacement prints its own version.
- This is a console print only; it does not change gameplay, update behavior or the version number.
- Commit: f3d2a27828cc83bea011602a8d40326af6b4a1e1 — `[VERSION] Print running script version at startup`.
- Source-level change; no live executor/Roblox runtime test was performed.


## Editing published quizzes from the website — 2026-12-04

- Extended the Creator Studio's **Your quizzes** list so trusted creators and admins can open their own published quizzes for editing; regular creators can continue editing drafts, pending submissions and rejected quizzes.
- Published quiz editing loads the active immutable published snapshot through an authenticated management endpoint, including private correct-answer flags for the owner/trusted creator/admin only. Public quiz endpoints continue to omit correctness flags.
- Saving a published edit calls the authenticated `POST /v1/quizzes/:id/update` endpoint. It validates metadata, question text, four answers, one correct choice, point multipliers and time limits; writes a new set of question/answer rows; creates the next immutable `quiz_versions` snapshot; and advances `published_version` while keeping the quiz approved. The old published snapshot remains intact for version-aware historical records.
- Existing question rows are retained for historical answer-event references. New rows use positions after the previous maximum to satisfy the database's per-quiz position uniqueness constraint; the new published snapshot uses normal 1-based question positions.
- The editor shows a dedicated **Save & publish update** action for published quizzes and hides draft/review actions while editing a published version. Cancel/reset returns the builder to normal create/edit mode.
- No database schema migration was required. Supabase Edge Function `kofi-api` deployed ACTIVE at version **15** with authenticated `GET /v1/quizzes/:id/manage` and `POST /v1/quizzes/:id/update` routes.
- Website source commit: `7ce7888f9c304006406e1f9a3c8182c54f0dae1a` — `[WEBSITE] Allow editing published quizzes`.
- Source-level verification confirms the published edit button, authenticated management read, update request, save confirmation and cancel reset are present. No authenticated browser save was executed, so a real edit should be tested from the website before relying on it in production. The multi-step API write is not a single SQL transaction; if an unexpected database error occurs after question insertion, some unused question rows may remain, but the active published snapshot is not switched until the new snapshot is inserted.


## Admin-only website script loader — 2026-12-04

- Added a **Loader** navigation item and page that is shown only when the signed-in profile has `role='admin'`. Non-admin sessions never see the navigation entry, and route access redirects to Home.
- The loader fetches the latest `quizbot.luau` directly from the repository's `master` raw URL and displays the embedded script version.
- Added two modes: **Raw script** (the complete plain Luau source) and **Loadstring** (`loadstring(game:HttpGet("https://raw.githubusercontent.com/DigitalizedDream/Kofi-QuizBot/master/quizbot.luau"))()`). Both modes have a copy button and a refresh action.
- This is an admin-only website interface, not a private distribution channel: the repository and raw GitHub source URL remain public, so anyone with that URL can still retrieve the script outside the website.
- Website source commit: `f75aeab480602a53e29dd0bf899b9d09ef836389` — `[WEBSITE] Add admin-only raw script loader`.
- Source inspection only; no authenticated browser session or Cloudflare Worker deployment was executed. The website host must pick up the GitHub commit before the page is live.

## Public player profiles and User ID-based statistics — 2026-12-04

- Added a public **Profiles** navigation page beside Analytics. Visitors can search public player records by Roblox username/display name or exact numeric Roblox User ID, then open a profile showing total points, games played, correct answers, wrong answers, accuracy and last-updated date. Profiles link to the corresponding Roblox profile.
- Added public API routes to kofi-api:
  - GET /v1/profiles?search=<username-or-user-id> returns up to 25 matching public player summaries. Searches shorter than 2 or longer than 32 characters are rejected. Numeric searches match the exact Roblox User ID; text searches match display names.
  - GET /v1/profiles/:roblox_user_id returns one public profile. Private/nonexistent profiles return 404.
- Privacy: both routes explicitly filter player_stats.is_public = true. They expose aggregate player statistics only; no quiz-by-quiz answer history, raw answer events, private records or answer keys are returned.
- Player identity/logging: numeric roblox_user_id is the canonical identity and primary key for player_stats; quiz_attempts and answer_events also record the Roblox User ID. The attempt ingestion code uses player.UserId as roblox_user_id, while player.DisplayName is retained as display_name for human-readable presentation. The stats upsert conflicts on roblox_user_id and refreshes the display name, so username/display-name changes do not create a second player record.
- Existing leaderboard results already include roblox_user_id alongside display_name; the website continues to show the display name visually.
- Updated `quizbot.luau` to send `player.UserId` as the canonical roblox_user_id and `player.Name` as the human-readable username in display_name (rather than the mutable DisplayName). This keeps records keyed by User ID while showing the Roblox username in profiles/leaderboards. Script version is now **2.7.9**; version_number.luau returns 2.7.9.
- Script commit: `fd1ed0b48d577a22003bfa6dd11a004c1dac51b8` — `[STATS] Display Roblox usernames while logging by User ID`.
- Follow-up version commit: `c1620a64f82be25863e8cfeb2082ed7e8fc476e3` — `[VERSION] Set embedded script version to 2.7.9`.
- Version commit: `27cefe69a1e97d6b314f43c7d47b54a28bd9eb43` — `[VERSION] Release version 2.7.9`.
- No database schema migration was needed. Existing is_public privacy setting is respected.
- Supabase Edge Function kofi-api deployed ACTIVE version 16 with the two profile routes.
- Website commit: 81619fcd812ea47be12be86a32b66c47668dae8c — [WEBSITE] Add searchable public player profiles.
- Source verification confirms the Profiles navigation, search form, result cards, individual profile view and public API routes. Live browser interaction and Cloudflare Worker deployment were not performed. Profiles will appear as players submit attempts and their stats rows are created.

## Role-based in-game chat administration — 2026-12-04

Implemented the first release of the website-managed in-game administration system.

### Website Admin Panel
- Added an **Admin Panel** navigation entry, visible only to signed-in profiles with `role='admin'`.
- Admins can create and edit custom in-game roles, including the list of commands each role may execute.
- Admins can create and edit organisations.
- Admins can add/update/remove in-game administrators using their numeric Roblox User ID, Roblox username, announcement nickname, assigned role, organisation and active status.
- Admins can edit each command's description and usage text, enable/disable commands, and edit its supported behaviour settings as JSON.
- The API independently checks the website user's current profile role; hiding the panel is not treated as authorization.
- Website commit: `ad1a73842362607755539f5e92a39c032ac76c8a` — `[WEBSITE] Add role-based in-game admin panel`.
- Website module JavaScript passed a syntax check; duplicate HTML IDs and missing static `$('id')` references were not found. No live browser session or Cloudflare Worker deployment was performed.

### Database migration
- Applied Supabase migration `20261204194658_add_game_admin_and_command_system`.
- Added tables:
  - `game_admin_roles`: custom role names/descriptions and `allowed_commands`.
  - `game_organisations`: organisation names and descriptions.
  - `game_admins`: Roblox User ID, exact username, announcement nickname, role, organisation and active flag.
  - `game_command_catalog`: editable command descriptions, usage, enabled state and JSON behaviour settings.
  - `game_blacklist`: persistent blacklist keyed by Roblox User ID.
- RLS is enabled on all five tables. Direct `anon` and `authenticated` table privileges are revoked; the Edge Function's server-side secret accesses them.
- Seeded 29 commands in the catalogue. No roles, organisations or in-game admins were pre-created because no Roblox User ID for Astra was supplied. The website Admin Panel is used to create those entries.
- Database RLS verification returned `rowsecurity=true` for all five new tables.

### API
- Supabase Edge Function `kofi-api` is ACTIVE at version **21**.
- New public game configuration route: `GET /v1/game/config`. Returns active admin display details, command catalogue and blacklisted Roblox User IDs for the client script.
- New admin-only routes:
  - `GET /v1/admin/game/config`
  - `POST /v1/admin/game/manage` (save role, organisation, in-game admin, remove admin, save command settings)
- New chat command authorization/execution route: `POST /v1/game/command`.
  - Matches sender's numeric Roblox User ID and Roblox username against the saved active administrator record.
  - Checks the assigned role's `allowed_commands` and the command catalogue's enabled flag.
  - Returns `ignored=true` for unknown, inactive, mismatched or unauthorized senders/commands.
  - Performs persistent blacklist/unblacklist and saved-stat lookups/clears server-side.
  - Returns local client actions for quiz controls.
- Private admin/command responses use `Cache-Control: no-store`.
- Server-side API checks are best-effort identity checks only: the Roblox executor client submits the User ID and username, and a modified client can forge those fields. This is not a secure server-authoritative Roblox permission system.

### Roblox script 2.8.1
- Added dot-prefix chat command parsing in the existing `TextChatService.MessageReceived` listener. Messages beginning with `.` are reserved for commands and do not enter quiz answer matching.
- Command authorization is requested from the API; unauthorized or mismatched messages are silently ignored.
- Implemented 29 commands:
  `help`, `admins`, `start`, `forcestart`, `stop`, `pause`, `resume`, `skip`, `next`, `restart`, `quiz`, `mode`, `blacklist`, `unblacklist`, `blacklists`, `checkplayer`, `clearplayer`, `resetplayer`, `clear`, `clearanswers`, `clearleaderboard`, `stats`, `playerstats`, `leaderboard`, `announce`, `role`, `reload`, `version`, `status`.
- Targeted commands require an online username or numeric Roblox User ID. Numeric IDs can target offline players for persistent blacklist and saved-stat operations; local session reset requires the player to be in the current server.
- `.blacklist` / `.unblacklist` persist by User ID. The script refreshes blacklist configuration at startup, every 60 seconds and immediately after a blacklist change; blacklisted users are ignored by quiz answer processing.
- `.clearplayer` deletes the target's saved answer events, attempts and player_stats record by default. Behaviour JSON can preserve stats or attempt history if the website admin changes those settings. Supported behaviour keys are documented in the Admin Panel: `.clear` uses `clear_points`/`clear_answers`; `.clearplayer` uses `clear_stats`/`clear_attempt_history`; `.blacklist` uses `require_reason`; `.announce` uses `prefix`. Other commands currently use their default behaviour.
- `.clear` supports `clear_points` and `clear_answers` behaviour flags. `.announce` supports a configurable `prefix`.
- `.forcestart` bypasses the post-quiz cooldown but still requires the current quiz to be stopped.
- Added pause-aware question timers, skip/next handling, local leaderboard/session resets, stats lookup, role/admin listing and configuration refresh.
- In-game admin join/leave announcements use the saved nickname, Roblox username, role and organisation. They are sent through the normal Roblox TextChatService channel. Roblox filtering remains enabled; no filter bypass or retry workaround was added for admin announcements.
- Script commits:
  - `5f2b3205eabe346f0bd75d45df5739e274247712` — initial chat commands and player management.
  - `6758dd307a78b72aabb4deead6cccd26cbc04d0f` — pause/skip handling and filtered announcements.
  - `107975a070315ef85fb3a94d68631d981431138e` — force-start guard and help message length.
  - `94e942a9b320f65892394dc54ce438fdbd7f1e51` — script version 2.8.1.
  - `a23846cf8a8b1e592b4c7b84443d5a74f66a72f4` — version file 2.8.1.
- The script has not been run in Roblox and no Luau compiler was available. In-game command execution, TextChatService behavior, role/organisation announcement display, and target resolution require user testing.
- If multiple players run independent QuizBot executor instances in one server, each instance may process the same command or announcement. This client-based architecture does not provide a single server-side command coordinator.
- The persistent blacklist affects QuizBot clients that refresh and respect the list; it does not kick, mute or restrict Roblox players at the game-server level.

### Next setup steps
1. Sign in to the website with the Astra admin account and open **Admin Panel**.
2. Create at least one organisation and one role; select the desired command permissions.
3. Add each in-game administrator with their correct numeric Roblox User ID and exact Roblox username.
4. Update/deploy the Cloudflare Worker website if it is not automatically connected to GitHub.
5. Test commands in a live Roblox server using script version 2.8.1 and check the executor console if a command is ignored.


## Website Loader removal and role announcement preferences — 2026-12-04

- Removed the Loader navigation item, page, script-fetch logic, copy controls and loader-only CSS from `website/index.html`. The website no longer offers the raw-script/loadstring loader. The public GitHub repository and existing Roblox script remain unchanged in distribution.
- Added independent **Announce on join** and **Announce on leave** switches to each custom in-game role in the website Admin Panel. Existing roles default to both enabled, preserving the previous announcement behavior.
- Added `game_admin_roles.announce_join` and `announce_leave` boolean columns (both NOT NULL, default TRUE). The migration source is `supabase/migrations/20261204210000_add_role_announcement_preferences.sql`.
- Admin API now reads and saves the two role settings; public game config returns them inside each assigned admin's role object.
- Roblox script version **2.8.2** now skips the corresponding announcement when the assigned role's switch is disabled. Join and leave switches operate independently. Normal TextChatService filtering remains unchanged.
- API redeployed with the updated role config/save behavior. Existing role settings remain enabled by default.
- Commits: migration 26b611fed91eba1e7aeddd46bb010a76331df49a; website d6dfa22f3d8b5bf6dc9bcd1692f2acad9763ef6b; script 30a37ef6dfbf8d7f6e9ee8c322e3590ace3cca27; version 32ca9ab2c3ec20bd1c2ade899cfa9e8d24ea47ad.
- Validation: database columns were queried after alteration and confirmed BOOLEAN NOT NULL DEFAULT TRUE. Website source no longer contains Loader page/navigation/functions/events. The JavaScript and Luau were updated at source level; no live browser, Cloudflare Worker deployment, Luau compiler or Roblox runtime test was performed.


## Follow-up verification — Loader cleanup and role announcement switches
- Re-inspected the current `website/index.html`: Loader navigation/page and Loader copy/fetch controls are absent. Removed the final unused `SCRIPT_RAW_URL` constant so no Loader-only source URL remains in the website JavaScript.
- Confirmed the Admin Panel reads and saves `announce_join` and `announce_leave` independently for each role; new roles default to both enabled.
- Confirmed the currently deployed `kofi-api` is ACTIVE at version 21. Its public game config selects both role flags, and its admin save route persists both booleans.
- Confirmed `quizbot.luau` version 2.8.2 checks the role's matching flag and returns before sending the disabled join/leave announcement.
- The prior website/script/migration commits for the feature remain: `d6dfa22f3d8b5bf6dc9bcd1692f2acad9763ef6b`, `30a37ef6dfbf8d7f6e9ee8c322e3590ace3cca27`, migration `26b611fed91eba1e7aeddd46bb010a76331df49a`, version `32ca9ab2c3ec20bd1c2ade899cfa9e8d24ea47ad`. This follow-up only removes the unused website constant and updates current architecture/handoff details.
- Cloudflare Worker deployment and live Roblox behavior are still not independently tested.


## Private script distribution handoff — Starry's Loader — 2026-12-09

- The readable QuizBot source of truth remains in this repository (`DigitalizedDream/Kofi-QuizBot`, branch `master`).
- Distributable copies are hosted separately in the private repository `DigitalizedDream/Starry-s-Loader`, branch `main`, under `scripts/<filename>.luau`.
- Intended release flow: update readable source here; generate an obfuscated copy with RealObfuscator; test the generated output in the intended Roblox environment; then publish that tested output to Starry-s-Loader. Do not replace the readable source in this repository with obfuscated output.
- The user reported generating an obfuscated file and planned to replace the distribution file. At the time of this handoff update, that replacement has not been independently confirmed in Starry-s-Loader. Inspect the current distribution file before saying it is obfuscated or ready for public release.
- Starry's Cloudflare Worker is named `starry-script-gateway`; expected URL: `https://starry-script-gateway.astrakofi.workers.dev`. Its source and deployment notes are in the Starry-s-Loader repository's `worker/index.js`, `wrangler.toml`, README and `HANDOFF.md`.
- The Worker reads the private repository using the Cloudflare Worker Secret `GITHUB_TOKEN`. The fine-grained GitHub PAT should be scoped to Starry-s-Loader with Contents: Read-only. Never put the token in source, loaders, URLs or chat.
- The Starry homepage dynamically lists `.luau` files from `scripts/`. Each card's **Copy loadstring** button copies a short command such as:
  `loadstring(game:HttpGet("https://starry-script-gateway.astrakofi.workers.dev/script/quizbot.luau", true))()`
  It does not copy the full script. The separate View script link and public script endpoint still expose the returned script content to anyone who can access the URL.
- The loader requires a compatible Roblox environment supporting `game:HttpGet` and `loadstring`. Obfuscation raises reverse-engineering effort but cannot prevent capture of code delivered to a public client.
- After publishing a new distribution file, check the Cloudflare build outcome, then verify `/health`, `/scripts`, `/script/quizbot.luau`, homepage listing and copied loader URL. Do not treat a GitHub commit or queued build as proof of deployment. In-game testing is separate and must be reported honestly.
- The Starry-s-Loader repository now has its own `HANDOFF.md` with the full gateway architecture and maintenance workflow.


## QuizBot per-user command list — 2026-12-09

- Added `.cmds` to the readable `quizbot.luau` source (version **2.8.4**).
- `.cmds` asks the existing `/game/command` API to resolve the `help` command for the actual chat sender. The API response's `allowed_commands` is filtered against the enabled command catalogue, so the list is specific to the invoking user's registered role and current permissions rather than a global list.
- The output identifies the sender by Roblox username and UserId before listing their available commands. If no commands are available, it reports that explicitly.
- `.help` keeps its previous behavior. `.cmds` uses the existing `help` permission check, so no new Admin Panel command catalogue entry or role permission needs to be configured.
- Updated `version_number.luau` to **2.8.4**.
- Source changes are committed in this repository only. The obfuscated distribution file in `DigitalizedDream/Starry-s-Loader` has not been regenerated or replaced, and no Roblox runtime test has been performed. Generate and test the updated distributable before publishing it.


## QuizBot website command permissions and role persistence — 2026-12-09

- Added `.cmds` to `game_command_catalog` through migration `20261209182008_add_cmds_command_and_role_permissions.sql`. Existing roles were granted the safe, read-only `.cmds` command so it appears in their effective permissions; newly created roles can select it independently.
- QuizBot source version **2.8.5** now submits the actual `cmds` command key to the API instead of aliasing it to `help`. The API's existing role permission and enabled-command checks therefore use the website's `.cmds` catalogue entry.
- Website role editor now preserves the selected role after a refresh/save and reloads its saved permission checkboxes. Saving a role reopens that same role rather than returning the selector to the blank new-role option.
- Administrator assignment now previews the selected role's saved command permissions and explains that administrators inherit them automatically; permissions are configured once on the role, not reselected for every administrator.
- Existing `.help` behavior and permissions are unchanged.
- The migration was applied to the live Supabase project and verified separately. The updated website source and QuizBot source are committed to GitHub. The updated Edge Function was inspected; no API code change was required because it already authorizes any enabled catalogue command key. No Edge Function redeployment was needed.
- Roblox runtime behavior still needs an in-game test. The distribution copy in `DigitalizedDream/Starry-s-Loader` has not been regenerated in this change.


## Compact in-game .cmds output — 2026-12-09

- Updated QuizBot to version **2.8.6**.
- The in-game `.cmds` list now uses a short first-sentence description, capped at 28 characters, beside each permitted command.
- `.cmds` packs more entries into each chat message with a 175-character content limit. Longer lists still split safely, with a short wait between messages.
- `.help` output and its existing formatting limit are unchanged.
- Updated `version_number.luau` to **2.8.6**.
- Source-only validation: checked the output formatting and chunking logic. No Luau compiler or live Roblox runtime test was available. The distribution copy in `DigitalizedDream/Starry-s-Loader` has not been regenerated or tested.
