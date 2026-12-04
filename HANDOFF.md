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

## Supabase project

- Project ref: `shkpktwqfcrsbwltszqn`
- Project URL: `https://shkpktwqfcrsbwltszqn.supabase.co`
- Region previously verified as EU Central.
- Never put a service-role/secret key in website or Roblox code. Keep server secrets in Supabase Edge Function secrets.
- RLS is enabled on the public tables. The last Supabase advisory check returned no warnings.
- The database has the existing platform tables plus:
  - `api_rate_limits`: hashed client-IP rate-limit buckets; raw IPs are not stored.
  - `quiz_versions`: immutable published quiz snapshots containing private answer keys.
- Rate-limit RPC: `consume_api_rate_limit`, restricted to service_role.
- Question analytics RPC: `get_public_question_analytics`, restricted to service_role.
- Player-stat update RPC: `increment_player_stats`, restricted to service_role.

Do not assume the previous audit is permanently current. Re-check database schema, RLS, function secrets and Supabase advisories before extending or exposing functionality.

## Deployed API

Supabase Edge Function:
- Name/slug: `kofi-api`
- Last observed status: ACTIVE
- Last observed deployed version: 11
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
- Review admin bootstrap: a secure way to grant the first administrator role is still needed.
- Ensure all protected creator operations enforce ownership and role checks.
- Review CORS/rate-limit strategy for production.
- Verify required Supabase Edge Function secrets are configured. The function code reads `SUPABASE_SECRET_KEYS` (JSON, using `default`) with a fallback to `SUPABASE_SERVICE_ROLE_KEY`; do not ask the user to paste secrets into chat.

## Website in repository

- Main file: `website/index.html`
- Deployment instructions: `website/README.md`
- Architecture notes: `ARCHITECTURE.md`
- The website is a static HTML/JavaScript site, no build step.
- Existing UI includes landing page, quiz catalog/search, leaderboard, aggregate analytics, question insights, Supabase Auth sign-up/login and quiz builder/draft/review/trusted-publish controls.
- Last checked JavaScript syntax was valid.
- Latest known website change defaults quiz visibility to public-after-approval.

Important: do not claim the website is publicly deployed. The last user-facing status was that Cloudflare Pages setup is still waiting for the user.

## Cloudflare Pages — user action still needed

The user previously created a Cloudflare Worker and had a `workers.dev` URL containing their account username. They want to avoid exposing that username in the public site URL.

Recommended Pages Git integration settings:
- Project name: `kofi-quizbot-site` (if available)
- Repository: `DigitalizedDream/Kofi-QuizBot`
- Production branch: `master`
- Framework preset: None
- Root directory: `website`
- Build command: blank
- Build output directory: `.`

Expected Pages hostname if the project name is available: `kofi-quizbot-site.pages.dev`. This is not yet confirmed/created.

Next ask the user for the generated Pages URL once they create the Pages project. Then verify it is live, test the API/site integration and troubleshoot any deployment errors.

## GitHub changes made during initial platform foundation

Known latest commit at the time of this note:
- `e6bdfb009a623f60cc455c6f8ca1f415399c7939`
- Message: `[BUILDER] Default quiz submissions to public visibility`

Other files added/updated:
- `ARCHITECTURE.md`
- `website/README.md`
- `website/index.html`

The repository's earlier Roblox maintenance work brought the script to version 2.7.5. Do not bump or alter it without a deliberate script change.

## Next development priorities

1. Ask for/verify Cloudflare Pages URL and production deployment.
2. Inspect current Supabase schema and deployed Edge Function source; verify secrets are configured without exposing them.
3. Securely bootstrap the first admin account.
4. Test signup/login, quiz draft creation, review submission, trusted publishing, public catalog, leaderboard and analytics.
5. Harden API transactionality/idempotency and authorization before production use.
6. Migrate existing built-in Roblox questions into the database in a controlled format.
7. Update Roblox script to fetch/cache published quizzes and submit attempts to the API while preserving current gameplay.
8. Build the in-script quiz editor.
9. Add Discord API client integration later.

## Working rules

- Make real changes and commits when the user asks for implementation; do not claim unperformed tests.
- Preserve existing features and avoid unnecessary rewrites.
- Never commit secrets, service-role keys, passwords, access tokens or user credentials.
- Do not expose private player records, raw answer histories or correct-answer flags through public endpoints.
- Clearly distinguish completed, deployed, tested and still-pending work.
