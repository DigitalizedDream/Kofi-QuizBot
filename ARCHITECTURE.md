# Kofi QuizBot platform architecture

## Current deployment
- Website source: `website/index.html`
- Reported hosting: Cloudflare Worker `kofi-quizbot`
- Reported public URL: `https://kofi-quizbot.astrakofi.workers.dev/`
- Account Workers hostname: `astrakofi.workers.dev`
- GitHub-to-Cloudflare automatic deployment is not yet confirmed.
- Supabase project: `shkpktwqfcrsbwltszqn` (EU Central)
- Public API: `https://shkpktwqfcrsbwltszqn.supabase.co/functions/v1/kofi-api/v1`

## Public API v1
- `GET /health` — API health response
- `GET /analytics` — aggregate public counts only
- `GET /leaderboard?limit=20` — public leaderboard
- `GET /quizzes?limit=20&search=...` — approved public quiz catalog
- `GET /quizzes/bulk?limit=100` — all approved public quiz snapshots in one response; strips private correct-answer flags
- `GET /quizzes/:id` — approved quiz questions and answer options; correct-answer flags are not included
- `GET /check-answer?quiz_id=...&question_id=...&answer_id=...&version=...` — checks one submitted option against the private published snapshot and returns only a boolean
- `GET /analytics/questions` — hardest/easiest questions, based on wrong-answer rate and average response time (minimum five responses)
- `POST /attempts` — validates submitted answer IDs against the private published snapshot, calculates results server-side and updates player statistics
- `POST /quizzes/:id/publish` — trusted creator or admin publishes their quiz
- `POST /admin/quizzes/:id/review` — administrator approves or rejects a quiz
- `POST /admin/creators/:id/trust` — administrator grants/revokes trusted creator status

The deployed function currently rate-limits requests per hashed client IP: 120 GET requests or 30 POST requests per 60 seconds. Raw IP addresses are not stored. The function has `verify_jwt=false` because its public read routes are intentionally callable by Roblox clients and the website; protected creator/admin routes perform their own user-JWT checks. The Edge Function uses a server-side Supabase secret. Never put a service-role/secret key in website or Roblox code.

The `/check-answer` route exists so the Roblox script can preserve its live chat gameplay without downloading correct-answer flags. It checks a single chosen answer ID and returns only whether that choice is correct. It is still an answer-checking oracle: a determined caller could test multiple options, subject to API rate limits. Do not treat the private answer key as cryptographically inaccessible from a fully user-controlled executor client.

## Roblox script quiz migration
- Script version: `2.7.7`
- Built-in quiz definitions were removed from `quizbot.luau`.
- At startup, the script requests `GET /quizzes/bulk?limit=100`, which returns approved public quiz snapshots in one HTTP response. The Edge Function makes the database queries server-side and strips private correct-answer flags.
- Question text, points, answer text and answer IDs are mapped into the existing category/question objects. Answer IDs are shuffled alongside answer text.
- The script stores the downloaded quiz payload in `quizbot_quiz_cache.json`. Cache writes run in a separate task; if the API cannot be reached, it uses this local cache. The first run still requires network access.
- Quiz/category construction yields periodically between batches of quizzes/questions to avoid monopolizing client frames.
- The script uses `GET /check-answer` for answer correctness; the bulk route never returns `is_correct`.
- The bulk API route is deployed in Edge Function version 13 (ACTIVE). The script performance change has been committed but still needs in-game profiling to confirm the startup hitch is resolved.
- The script does not yet submit completed player attempts to `POST /attempts`; global player statistics and question analytics will remain empty until that integration is added.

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
Roblox executor code is client-controlled. A client can alter or forge submitted scores and answer events. Do not treat the leaderboard as cheat-proof. The API computes correctness and points from the private answer key, not client-supplied correctness flags. However, an executor client can still fabricate answer selections, identities or response times. Treat these rankings as community statistics, not cheat-proof competitive scores. Strong score verification requires trusted server-side game logic or an independently verifiable game session.

## Website hosting setup
The user has supplied the Cloudflare Worker hostname and URL above. Do not assume this is a Pages project or that it is connected to GitHub. Verify the Cloudflare dashboard's Worker deployment source before documenting automatic deployments.
