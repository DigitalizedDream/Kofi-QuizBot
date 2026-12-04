# Kofi QuizBot website

Static public website for Kofi QuizBot.

## Features
- Public quiz discovery catalog
- Worldwide leaderboard
- Public aggregate analytics
- Supabase Auth sign-up and login
- Quiz builder with question and four-answer editing
- Draft saving and review submission
- Trusted creator publish action (server permission check)

## Deploy with Cloudflare Pages
Connect `DigitalizedDream/Kofi-QuizBot` using Git integration.

| Setting | Value |
|---|---|
| Production branch | `master` |
| Root directory | `website` |
| Framework preset | None |
| Build command | Leave blank |
| Build output directory | `.` |

No build step is required. The site uses the Supabase publishable key, which is safe for browser use when RLS is enabled. Never add a service-role key here.

See [../ARCHITECTURE.md](../ARCHITECTURE.md) for API routes, database access rules and security notes.
