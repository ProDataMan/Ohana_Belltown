# Ohana Belltown · start here

Model-independent entry point for every contributor and client. No earlier conversation is needed: the repository holds everything.

**Note:** until PR #2 merges, `STATE.md` lives on `development/autonomous-maintenance` instead of main; edit it there.

**Read first:** [STATE.md](STATE.md) (current state, next action, claims) · [SPEC.md](SPEC.md) · [development skill](skills/ohana-dev/SKILL.md) · [README.md](README.md) · [feature roadmap](docs/feature-roadmap.md). History is in [devlog/](devlog/). Repository state overrides anything remembered from a chat.

## Project guardrails

- **Stack.** Swift 6/Vapor, the existing JSON persistence and browser JS/CSS, unless the owner approves a justified migration.
- **Security and privacy.** Keep staff, admin and provider authorization server-side. Preserve QR routing, Yoshi, customer privacy, analytics exclusion and safe ordering. Never commit secrets, personal data or production credentials.
- **Activation.** Don't turn on payments, reservations, external integrations or production deployment without explicit owner approval. Don't submit or change Facebook/Meta scopes without the owner.
- **Production.** A push to main that touches `server/` builds and deploys to Azure. Don't merge just to checkpoint; merge only when tests pass and the owner approves. Keep implemented, tested, deployed and activated separate.
- **Tests.** `cd server && swift test`. CI runs `test-server.yml` and `preview-tests.yml` on pull requests; phone sessions rely on them. Website update requests come from the owner (Yosh); confirm details such as party sizes or prices before publishing.

## Shared workflow · same in every ProDataMan repo

GitHub is the only source of truth. Model memory, chat history and uncommitted local files are not. Every contributor follows these steps, whatever the client (phone, laptop, web) or model (Claude, ChatGPT, Gemini, Grok, Copilot or a person).

### Files

| File | What it holds | How it changes |
|---|---|---|
| `AGENTS.md` | Rules and guardrails (this file) | Rarely |
| `CLAUDE.md`, `GEMINI.md`, `GROK.md` | One-line pointers to this file | Never |
| `STATE.md` | Current state, next action and claims. At most one screen | **Replaced** at every checkpoint, **on main only** |
| `devlog/` | History: one file per session, `YYYY-MM-DD-<slug>.md` | New file per session; never edit old ones |
| `skills/<name>/SKILL.md` | Reusable procedures (how to test, deploy, debug) | When a procedure changes |
| Spec, API and README files named below | Requirements, interfaces and setup | When behaviour changes |

### Start of every session

1. Get the latest: `git fetch --all --prune`, check out the branch you'll work on and `git pull --ff-only`. On a laptop, `bash scripts/resume.sh` does the fetch and prints branch status, STATE.md, open PRs and recent CI. A client that can't run scripts reads `STATE.md` on main and the open pull requests on GitHub.
2. Read `STATE.md` and the skills it names. Read `devlog/` only when you need history.
3. Claim the task before you edit anything (next section).

### Claims · stop two sessions doing the same work

`STATE.md` on main has a **Claims** table: task, branch, who (client and model), claimed and expires (UTC). Default expiry is 4 hours after claiming.

- **To claim:** pull main, add your row, commit only `STATE.md` with message `claim: <task>`, push to main. If the push is rejected, someone else changed STATE.md first: pull, re-read and choose again. Never force-push.
- **Live claim:** don't start that task. Pick another, or ask the owner.
- **Expired claim:** you may take it over; say so in your devlog entry.
- **Release:** remove your row when you checkpoint.

### Checkpoint · when you finish, pause, hit a blocker, switch model or device, or context runs low

1. On your branch, add `devlog/YYYY-MM-DD-<slug>.md` from the template below.
2. Update the spec, API, README or `skills/` if behaviour, interfaces, setup or a reusable procedure changed.
3. Commit code and docs together in **one** commit and push. API and phone clients use a single multi-file commit too (for example the GitHub tool's push_files), never one commit per file.
4. On main, replace `STATE.md`: active branch and PR, what is verified, the next action with its starting file and success condition, blockers, and claims with yours removed. Push.
5. Confirm both pushes reached GitHub. Report the branch, commit, checks run with results, what is still unverified, and the next action. Never claim a save you haven't seen on the remote.

### Branches and merging

- Work on a branch with a draft PR. The list of open PRs is the list of active work.
- Never edit `STATE.md` on a branch. It lives on main so every client reads the same copy and merges never conflict on it.
- `main` holds the latest merged, tested work. Merge when CI passes and the guardrails below allow it.

### Verification

- Report exactly what ran and what it returned. "Written, not run" is an honest status; "should pass" is not a result.
- A client that can't build or test (phone, web chat) pushes to a branch and lets CI run the checks. The next session reads the CI result before building on that work.
- Keep these separate: implemented, tested, deployed, activated.
- Keep secrets, personal data, private media and chat transcripts out of Git. Check the diff before every push.

### Devlog template

```markdown
# YYYY-MM-DD · <task> · complete | partial | blocked

- Branch, base commit, last verified commit; client and model
- Goal, acceptance criterion and owner decisions
- Changes (paths) and why
- Checks run with results; checks not run
- Unfinished work and blockers
- Next action, starting file, success condition
```
