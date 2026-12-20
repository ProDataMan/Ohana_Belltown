# 2026-12-20 · Adopt the shared handoff layout · complete (not merged)

- Branch `feature/handoff-standard` from `development/autonomous-maintenance` 9dd01c8; Claude (Opus 5.5), cloud session started from the phone.
- Owner asked for one handoff layout across AI-Director, SwiftVendingManagementServer, CAREN-Act and Ohana_Belltown. For Ohana the owner asked for a PR only, no merges.
- AGENTS.md rewritten around the shared workflow with the existing guardrails; new STATE.md; `HANDOFF.md` and `docs/development-handoff.md` moved verbatim into `devlog/`; `SKILLS.md` moved to `skills/ohana-dev/SKILL.md`; CLAUDE, CHATGPT, GEMINI and GROK pointers; `scripts/resume.sh`; README links updated. SPEC.md unchanged.
- No files under `server/` changed. Checks: `bash -n scripts/resume.sh`. PR CI runs when this branch is proposed.
- Next: merge this branch into `development/autonomous-maintenance` when the session working there checkpoints; then see STATE.md.
