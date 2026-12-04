# Kofi QuizBot platform architecture

## Current deployment
- Website source: `website/index.html`
- Website hosting target: Cloudflare Pages, connected to this repository
- Production branch: `master`
- Supabase project: `shkpktwqfcrsbwltszqn` (EU Central)
- Public API: `https://shkpktwqfcrsbwltszqn.supabase.co/functions/v1/kofi-api/v1`

## Public API v1
- `GET /health` — API health response
- `GET /analytics` — aggregate public counts only
- `GET /leaderboard?limit=20` — public leaderboard
- `GET /quizzes?limit=20&search=...` — approved public quiz catalog
- `GET /quizzes/:id` — approved quiz questions and answer options; correct-answer flags are never returned
- `GET /analytics/questions` — hardest/easiest questions, based on wrong-answer rate and average response time (minimum five responses)
- `POST /attempts` — validates submitted answer IDs against the private published snapshot, calculates results server-side and updates player statistics
- `POST /quizzes/:id/publish` — trusted creator or admin publishes their quiz
- `POST /admin/quizzes/:id/review` — administrator approves or rejects a quiz
- `POST /admin/creators/:id/trust` — administrator grants/revokes trusted creator status

API requests are rate-limited per client IP hash: 120 GET requests or 30 POST requests per 60 seconds. Raw IP addresses are not stored. All API requests use the Supabase publishable key as the `apikey` header. The publishable key is designed for public clients; never use a service-role or secret key in website or Roblox code.

## Database tables
- `profiles`: creator profile, admin role, trusted status
- `quizzes`: metadata, owner, visibility, approval status and version
- `quiz_questions`: question text, position, points and time limit
- `quiz_answers`: answer options and private correct-answer flags
- `quiz_versions`: immutable published quiz snapshots, including private answer keys
- `api_rate_limits`: hashed per-IP rate-limit buckets; no raw IP address is stored
- `player_stats`: public leaderboard fields and visibility choice
- `quiz_attempts`: private attempt records
- `answer_events`: private per-question result and response-time history
- `api_clients`: future integration credentials (Discord/API clients)

RLS is enabled on all public tables. Correct-answer flags are not available through public client table access. The API returns answer option text only. Service-role access is restricted to the Edge Function.

## Publishing policy
- Regular creators: create drafts and submit for approval.
- Trusted creators: publish their own quizzes directly.
- Administrators: approve/reject quizzes and grant/revoke trusted status.
- The API checks roles in the database; hiding controls in the UI is not treated as authorization.

## Trust and analytics caveat
Roblox executor code is client-controlled. A client can alter or forge submitted scores and answer events. Do not treat client-submitted analytics as cheat-proof. The API computes correctness and points from the private answer key, not client-supplied correctness flags. However, an executor client can still fabricate answer selections, identities or response times. Treat these rankings as community statistics, not cheat-proof competitive scores. Strong score verification requires trusted server-side game logic or an independently verifiable game session.

## Website hosting setup
Cloudflare Pages Git integration:
- Repository: `DigitalizedDream/Kofi-QuizBot`
- Production branch: `master`
- Root directory: `website`
- Framework preset: `None`
- Build command: leave blank
- Build output directory: `.`

The site is static HTML and needs no build step. After Git integration, pushes to `master` deploy automatically. Cloudflare Pages will assign a project `*.pages.dev` hostname; the exact hostname is assigned by Cloudflare.
