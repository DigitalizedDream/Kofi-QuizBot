# Kofi QuizBot website

Static public website for Kofi QuizBot.

## Features
- Public quiz discovery catalog
- Worldwide leaderboard
- Public aggregate analytics
- Supabase Auth sign-up and login
- Quiz builder with add/remove questions, four answer choices, one correct-answer selector, per-question points and time limits
- Creator quiz library with saved draft reopening/editing
- Draft saving, review submission, and trusted creator/admin publishing through the server-verified API
- Question and answer editing before submission; database row-level security restricts creator writes to their own unpublished quizzes
- Per-question points multiplier presets: 1×, 2×, 3× and 5×; existing custom multiplier values are preserved when reopening older drafts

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
