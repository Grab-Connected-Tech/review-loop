<div align="center">

<img src="assets/banner.svg" alt="review-loop: One AI writes the code. Another reviews it. Until LGTM." width="576">

**Hand off a task. Get it back built, reviewed and fixed.**<br>
One command, the AI subscriptions you already pay for, no API keys.

![shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![works with](https://img.shields.io/badge/works%20with-Claude%20Code%20%C2%B7%20Antigravity%20%C2%B7%20Codex%20%C2%B7%20opencode%20%C2%B7%20pi-8A2BE2)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)
[![CI](https://github.com/Grab-Connected-Tech/review-loop/actions/workflows/ci.yml/badge.svg)](https://github.com/Grab-Connected-Tech/review-loop/actions/workflows/ci.yml)

</div>

---

## 🤔 Why

AI coding assistants are fast and confident, and that's the problem. They ship the happy path and miss the empty list that crashes, the requirement that slipped halfway through, the edge case QA finds in five minutes. They rarely catch their own mistakes, because they're re-reading code they already believe is right.

Teams fix this with code review, and you can do the same with AI: have a second AI review the first one's work. Doing it by hand is tedious:

```
AI does the task ─▶ copy diff ─▶ paste into another AI ─▶ copy review ─▶ paste back
        ▲                                                                    │
        └──────────── first AI fixes what it agrees with ◀───────────────────┘
                         ...repeat until clean, by hand
```

**review-loop does the copy-paste for you.** You type one command. It comes back when the reviewer has nothing left to flag, with a table of every finding and what happened to it.

## 🎯 What to expect

Here's what happens after you type `/review-loop <task>` in your AI assistant:

1. **🧑‍💻 Your AI does the task.** As usual, but it commits the work with clear messages that say what changed and why.
2. **🔍 A reviewer checks it.** A separate AI session reads the full change and the original task. It's read-only, so it can point at problems but can't touch your code.
3. **⚖️ Your AI weighs each finding.** It fixes what it agrees with and turns down the rest with a one-line reason. Reviewers can be wrong too, and nothing gets changed just because one said so.
4. **🔁 Repeat.** The reviewer checks the fixes and looks again, without repeating points that were already settled. This goes on until it says **LGTM** or the round limit (default 5) is hit.
5. **📋 You get a summary.** Every finding, whether it was fixed or rejected, and why.

**While it runs:** each round takes a few minutes, and reviews have no time limit. About every 2 minutes your AI tells you in one line what the reviewer is doing, like *"Reviewer is reading webhook.py around the retry loop"*. You can also follow along live in a terminal.

**When it's done:** your branch has normal, readable commits, the kind you'd make yourself. No "round 3 fixes", nothing to squash, nothing extra in your repo.

## 🎬 What a run looks like

```
You:      /review-loop make avg() return the average of a list of numbers

Claude:   [implements: return sum(xs) / len(xs), commits]

  Reviewer is reading m.py and the diff…

[review round 1/5]  ← Antigravity
  1. m.py:2: avg([]) raises ZeroDivisionError. Guard empty input.
  2. m.py:2: consider using statistics.mean instead.

Claude:   1 agreed → raises ValueError on an empty list, commits
          2 rejected → statistics.mean is slower and the task didn't ask for it

[review round 2/5]  ← Antigravity
  LGTM

| Finding                 | Result   | Reason                                |
|-------------------------|----------|---------------------------------------|
| ZeroDivisionError on [] | fixed    |                                       |
| Use statistics.mean     | rejected | slower, and not asked for in the task |
```

## ✨ Why it works

- **📋 Reviews against the task, not just the diff.** The reviewer sees what you asked for, so it catches what's *missing* as well as what's broken.
- **🧠 The AI that did the work makes the call.** It knows why the code is the way it is, so it fixes real problems and pushes back on noise.
- **👀 A fresh pair of eyes, even from the same AI.** The reviewer starts from nothing: no memory of how the code was written, no attachment to it. For a truly different view, review with a model from another vendor.
- **🛑 It always stops.** The round limit is enforced by a script, not by asking the model nicely, so it can't loop forever.
- **🗒️ It remembers.** Earlier findings and decisions go back to the reviewer each round, so settled points stay settled.
- **🧾 Nothing gets lost.** Every step is a commit, so good work from earlier rounds is always there and `git log` tells the whole story.
- **💳 Uses the subscriptions you already have.** Each CLI signs in with your own plan. No API keys, no per-token bills.
- **🔌 Works with the AI you use.** Claude Code, Antigravity, Codex, opencode and pi can each do the work, review it, or both. Adding another CLI takes a few lines.

## 💡 Good to know

**Do I need two AIs?** No. One is enough: it does the work and, in a separate read-only session, the review. Having more lets a different model review, which catches more.

**Can the reviewer change my code?** No. Reviewers run read-only and only reply with findings. Your AI decides what to change.

**What if they disagree?** Your AI has the final say. Every rejected finding is listed with its reason, so you can step in when you disagree with the call.

**Does it replace human review or tests?** No. It catches the obvious and not-so-obvious misses *before* a person sees the code, so human review can focus on what matters. Keep your tests.

**What does it cost?** Nothing beyond your subscriptions. Each round uses some of your worker's and reviewer's usage.

**What makes a good task?** One focused change per run, like a feature, a bug fix or a refactor. Huge tasks make huge diffs, and reviews of those get shallower.

## 🚀 Quick start

### 1. Install a CLI

Any one is enough: it does the work and, in a separate read-only session, the review. Install more to have a different model review.

| CLI | Install | Sign in |
|---|---|---|
| **Claude Code** | `curl -fsSL https://claude.ai/install.sh \| bash` | run `claude` once |
| **Antigravity** | see [antigravity.google](https://antigravity.google) | run `agy` once |
| **pi** | see [pi.dev](https://pi.dev) | run `pi`, then `/login` |
| **Codex** | `npm i -g @openai/codex` | run `codex`, then sign in with ChatGPT |
| **opencode** | `curl -fsSL https://opencode.ai/install \| bash` | `opencode auth login` |

> The Claude Code **VS Code extension** can be the worker without the `claude` CLI, but the review needs a CLI: install `claude` too, or any other one above.

### 2. Install review-loop

```bash
curl -fsSL https://raw.githubusercontent.com/Grab-Connected-Tech/review-loop/main/install.sh | bash
```

This clones the repo to `~/.local/share/review-loop` (set `REVIEW_LOOP_DIR` to change it) and runs its installer. Running it again pulls the latest version. To work on review-loop itself, clone it anywhere and run `./install.sh` from there.

The installer finds the AI CLIs on your machine, lets you pick which ones get `/review-loop`, which one or more review by default (press **space** to tick several), and sets the round limit. It *symlinks* files into `~/.local/bin` and each CLI's command or skill folder (see [Components](#components)), so any edit in this repo takes effect immediately, and offers to add `~/.local/bin` to your `PATH`. Run it again any time to change your choices.

- `./install.sh --yes`: no questions. Sets up every installed CLI and keeps your current defaults.
- `./install.sh --uninstall`: removes everything it added.

### 3. Use it

Start from a clean working tree: the loop refuses to start if there are uncommitted changes, so the review covers only this task. Then, in Claude Code (terminal or VS Code), Antigravity, pi or opencode:

```
/review-loop add retry with exponential backoff to the payment webhook handler
```

In Codex, skills start with `$`: `$review-loop add retry ...`

The first time Claude runs `ai-review`, choose **always allow** so later rounds don't stop to ask for permission.

### 4. Watch the reviewer live (optional)

In a terminal at the project root:

```bash
tail -f .git/ai-review.log
```

You'll see each file the reviewer opens and its review as it's written:

```
===== round 1/5 · agy · 20:58:39 =====
→ read_file {"Path":".../.git/ai-review.diff"}
→ read_file {"Path":".../m.py"}
Findings:
1. m.py:2: Unhandled empty list (ZeroDivisionError) ...
```

## 🎛️ Options

Put options before the task, in any order:

```
/review-loop rounds=3 fix the date parsing bug
/review-loop reviewer=claude fix the date parsing bug
/review-loop reviewer=self fix the date parsing bug
/review-loop reviewer=agy,claude fix the date parsing bug
/review-loop reviewer=pi:openai/gpt-5.1,claude:opus fix the date parsing bug
/review-loop reviewer=pi:openai/gpt-5.1,claude fix the date parsing bug
/review-loop reviewer=claude rounds=8 refactor the invoice exporter
/review-loop reviewer=pi model=openai/gpt-5.1 fix the date parsing bug
```

| Option | Default | What it does |
|---|---|---|
| `reviewer=NAME[:MODEL][,NAME[:MODEL]...]` | picked at install (`agy`) | Which CLI(s) review: `agy`, `claude`, `pi`, `codex` or `opencode`, or `self` for the CLI doing the task. Comma-separate several (`agy,claude`) and every one reviews each round; a round is clean only when all say `LGTM`. Add `:MODEL` to set that reviewer's model, e.g. `pi:openai/gpt-5.1,claude:opus`; omit it for that CLI's default |
| `model=NAME` | the CLI's own default | Fallback reviewer model, passed as `--model` to selected reviewers that don't have their own `:MODEL` (e.g. `sonnet`, `openai/gpt-5.1`, `sonnet:high` for pi). Leave it out so each CLI uses its own default |
| `rounds=N` | picked at install (`5`) | Maximum review rounds before the loop stops |

### Using multiple reviewers

List them with commas (no spaces), or repeat `reviewer=`:

```
/review-loop reviewer=agy,claude add retry to the webhook handler
/review-loop reviewer=pi:openai/gpt-5.1,claude:opus add retry to the webhook handler
/review-loop reviewer=pi:openai/gpt-5.1,claude add retry to the webhook handler
/review-loop reviewer=claude reviewer=self add retry to the webhook handler
/review-loop reviewer=self,codex rounds=3 fix the invoice totals
```

To specify models, append `:MODEL` to a reviewer. The first colon separates the name from the model, so model names that contain colons still work (`pi:sonnet:high`). For pi, use `provider/model` as configured in pi, including any custom provider, with an optional thinking level after another colon (`pi:openai/gpt-5.1:high` or `pi:<provider>/<model>`). A reviewer without `:MODEL` uses `model=NAME` if given, otherwise its CLI's default:

```
/review-loop reviewer=pi:openai/gpt-5.1,claude:opus fix the date parsing bug
/review-loop reviewer=pi:opencode-go/deepseek-v4.1-flash-fast,claude:sonnet fix the date parsing bug
/review-loop reviewer=pi:<provider>/<model>,claude fix the date parsing bug
/review-loop reviewer=pi:openai/gpt-5.1,claude fix the date parsing bug
/review-loop reviewer=pi,claude model=sonnet fix the date parsing bug
```

Each reviewer CLI appears at most once per round, so you can't run two different models of the same CLI (such as two pi providers) side by side; pair one pi model with another CLI for a second reviewer.

To make several reviewers the default for every task, pick them in `./install.sh` or set the environment variable/config (models can be included too):

```bash
AI_REVIEWER=agy,claude
AI_REVIEWER=pi:openai/gpt-5.1,claude:opus
```

Each reviewer gets its own section in `.git/ai-review.log` and its findings are grouped under `Reviewer NAME:` in the reply. All selected reviewers see the same diff and delta each round, and a round is only clean when every reviewer says `LGTM`. Every reviewer still runs if one fails: findings from the ones that succeeded count as a reviewed round. The round is reported as unreviewed and not used up only when all reviewers fail, or when failures leave no findings because the others said `LGTM`.

**Machine defaults** live in `~/.config/review-loop/config`, written by the installer. **Per-project defaults** go in environment variables, for example in Claude Code settings (`.claude/settings.local.json`); they override the config file. Per-task options override both.

```json
{ "env": { "AI_REVIEWER": "claude", "AI_REVIEW_MODEL": "opus", "AI_REVIEW_MAX_ROUNDS": "3" } }
```

### pi as worker and reviewer

pi can do both sides. For pi as a worker, the installer sets up a native extension (`~/.pi/agent/extensions/review-loop.ts`) that runs `ai-review start` before coding, automatically runs `ai-review` once the worker commits, shows live reviewer activity in the footer, and feeds findings back until `LGTM` — so the loop triggers reliably with any model (use `/review-loop-stop` to cancel mid-loop). Run `pi` (pick the worker model with `pi --model ...` or Ctrl+P), then:

```
/review-loop reviewer=pi model=openai/gpt-5.1 add retry to the webhook handler
```

The reviewer runs as a separate, session-less `pi -p` with read-only tools (`read`, `grep`, `find`, `ls`), so it can't edit the code. Pick a reviewer model from a different vendor than the worker's to get a real second opinion. To make pi the default reviewer, pick it in `./install.sh`.

Reviews have no time limit. Prompt-based workers run each review in the background and, about every 2 minutes, tell you in one line what the reviewer is doing, read from `.git/ai-review.log` (the pi extension polls `.git/ai-review.log` directly into the footer). If a review fails or is stopped, the loop ends and reports that round as unreviewed rather than continuing without a review.

## 🏗️ How it works

```mermaid
flowchart TD
    U([You]) -- "/review-loop task" --> W["🧑‍💻 Worker: Claude Code<br/>implements the task"]
    W -. "ai-review start, before any change<br/>(records the base commit)" .-> S
    W -- "commits, then<br/>ai-review agy 'task' 'notes'" --> S["⚙️ bin/ai-review<br/>• refuses uncommitted work<br/>• writes .git/ai-review.diff (base..HEAD)<br/>• and .git/ai-review.delta.diff (since last review)<br/>• builds prompt: commits + task + notes<br/>• enforces round cap"]
    S -- "agy -p / claude -p" --> R["🔍 Reviewer (headless)<br/>reads diff + repo"]
    R -- "findings or LGTM" --> W
    W -- "fix and commit what it agrees with,<br/>reject the rest with reasons" --> S
    S -- "STOP at round cap" --> W
    W -- "summary table" --> U
```

### Components

| File | Installed to | Role |
|---|---|---|
| [`bin/ai-review`](bin/ai-review) | `~/.local/bin/ai-review` | Reviewer gateway: collects the committed changes, builds the prompt, enforces the round cap and calls the reviewer CLI(s). **The only file that knows about specific providers.** |
| [`commands/claude/review-loop.md`](commands/claude/review-loop.md) | `~/.claude/commands/`, `~/.config/opencode/commands/` | `/review-loop` for Claude Code or opencode as worker |
| [`commands/pi/review-loop.ts`](commands/pi/review-loop.ts) | `~/.pi/agent/extensions/` | Native pi extension driving `/review-loop` (and `/review-loop-stop`) deterministically via `agent_end` |
| [`commands/skills/review-loop/`](commands/skills/review-loop/SKILL.md) | `~/.gemini/config/skills/`, `~/.agents/skills/` | The same loop as a skill, for Antigravity or Codex as worker |
| [`commands/gemini/review-loop.toml`](commands/gemini/review-loop.toml) | `~/.gemini/commands/` | Same loop for Gemini CLI as worker. *Inactive*: Gemini CLI no longer accepts AI Pro/Ultra logins (see [History](#-history)). |
| [`install.sh`](install.sh) | | Interactive setup: links the chosen workers and writes `~/.config/review-loop/config` |
| [`test/check.sh`](test/check.sh) | | Self-check with a stand-in reviewer (uses no quota) |

### The reviewer prompt

The reviewer receives this every round:

```
You are a strict, high-bar senior engineer reviewing a change before it ships. The author was given the task below and committed this work (oldest first):
  a1b2c3d Keep the close button visible when the request panel scrolls
  e4f5a6b Add horizontal scroll to the requests table when a panel is open

Read the whole change from .git/ai-review.diff (N lines; if it is long, read it in parts until you have seen all of it).
The commits made since your last review, with their messages and diffs, are in .git/ai-review.delta.diff (M lines).
Read them too, and check that the fixes the author describes really resolve those findings without introducing new problems.   ← round 2 onwards
Don't review the diff in isolation: open the files it touches, follow callers, callees, sibling paths, tests, and relevant docs, and trace real inputs through the code.

Judge the change holistically — not just whether it works, but whether it is complete, sound, clean, and ready to maintain:
- Completeness & scope: every requirement is met fully (not partial or misread); no unrelated edits, drive-by refactors, or leftover debug code.
- Correctness & resilience: logic, off-by-one, empty/null/zero/huge/malformed/unicode input, first vs. repeat run, partial failure halfway through; errors surfaced (not swallowed), state/resources left clean; concurrency, ordering, and environment/platform differences (OS, shell, versions); root-cause fixes in shared code over band-aids in callers.
- Breakage & regressions: callers, APIs, configs, file formats, CLI flags, existing behavior users rely on, and sibling code paths with the same bug.
- Safety & security: untrusted input, injection, unsafe quoting, path traversal, leaked secrets, overly broad permissions.
- Performance & resources: algorithmic blowups, redundant I/O or queries, unbounded memory, leaks, sane timeouts and retries.
- Readability, design & less code: clear, idiomatic, easy to follow; fits the codebase; no unnecessary complexity, unasked-for abstractions or dependencies, reinvented helpers/stdlib, or code that could be deleted instead of added.
- Tests & docs: meaningful tests for non-trivial new behavior or tricky paths (where the repo has tests or the logic warrants them); affected docs and contracts stay accurate.
These are starting points, not limits — flag anything else that materially hurts quality.

Only report what you would block a merge on, most severe first — readability, performance, and test gaps count only when they materially hurt running or maintaining the code. Skip style preferences and speculative nitpicks, and verify every claim against the actual code before reporting. For each finding give file:line, what goes wrong and why it matters (with the triggering input/scenario when applicable), and a brief fix direction if non-obvious. If nothing is worth blocking a merge on, reply with exactly: LGTM

TASK:            <your task>
Already discussed in earlier rounds:  <previous findings + decisions>
```

`.git/ai-review.diff` is the whole task (`base..HEAD`); `.git/ai-review.delta.diff` is what changed since the last review. Both are written to files rather than placed in the prompt, so its size has no limit and the reviewer reads it with its own file tools. It lives inside `.git`, so it's never committed.

To change what reviewers focus on (security, performance, house style), edit this prompt in [`bin/ai-review`](bin/ai-review).

### Design decisions

- **CLIs, not MCP or desktop apps.** Every vendor ships a headless CLI that signs in with your subscription and can read the repo, so a shell script is enough. MCP would only help reach desktop chat apps, which can't see your code anyway.
- **The worker commits; the script enforces it.** `ai-review` refuses to review uncommitted changes and tells the worker to commit with a message that says what changed and why. The worker, not the script, writes the messages, because it knows what it did.
- **The cap is enforced by the script, not the model.** `ai-review start` writes the base commit to `.git/ai-review-state`, and each round appends the commit it reviewed. The round number comes from that file, not a timer, so a long fix between rounds never resets it. Only the next `ai-review start` does. It lives inside `.git`, so it's never committed.
- **No time limit; progress updates instead.** A big review can legitimately take a long time, so it's never cut off. The worker starts `ai-review` in the background with its output in `.git/ai-review.out`, checks `.git/ai-review.log` about every 2 minutes and tells you what the reviewer is doing. `ai-review` always ends its output with `[ai-review finished]`, so the worker knows when the review is complete. An empty or failed review is reported as such, never passed off as a clean one.
- **Live progress without noise.** `agy` streams events (`--output-format stream-json`). `ai-review` turns them into readable lines in `.git/ai-review.log` and hands the worker only the final review. `pi`, `codex` and `opencode` stream the same way (`--mode json`, `--json`, `--format json`). Reviewers are read-only: `claude` and `pi` get only read tools, `codex exec` runs in its read-only sandbox and `opencode` uses its `plan` agent. `agy` has no read-only mode that still answers in print mode (`--mode plan` stops at a plan), so it relies on the prompt. Reviewer errors also go to the log, and a review that fails doesn't use up a round. With `claude` as the reviewer, the log fills in at the end of the round instead of live.
- **Multiple reviewers, one verdict.** `reviewer=agy,claude` (or repeated `reviewer=` options) runs each reviewer on the same diff and delta within a round, and each reviewer can have its own `:MODEL` (`reviewer=pi:openai/gpt-5.1,claude:opus`). They run one after another, so progress lines never interleave and `.git/ai-review.log` stays readable with a heading per reviewer; watchers still tail that single file. Each reviewer's findings are grouped under `Reviewer NAME:` in the combined reply, and the round is only clean when every reviewer says `LGTM`. All reviewers still run if one fails, and findings from successful reviewers are handed back even when another failed. Only a round where every reviewer failed, or where failures leave no findings because the rest said `LGTM`, is reported unreviewed and left out of the round state so it can be retried.
- **Always runs from the repo root.** Wherever the worker calls it from, `ai-review` switches to the git root first, so the reviewer sees the whole project and no new file is missed.

## 🔌 Adding another AI

1. **As a reviewer:** add a branch to the `case` in `run_reviewer` in [`bin/ai-review`](bin/ai-review) that runs the CLI headless and read-only and prints only its final reply (`claude)` is the one-line example), and add the name to the list of allowed reviewers. Then use `/review-loop reviewer=NAME ...` (or include it in a comma-separated list).
2. **As a worker (optional):** add a row to the arrays at the top of `install.sh`, pointing at `commands/claude/review-loop.md` (a `$ARGUMENTS` command) or `commands/skills/review-loop` (a skill).

## 🧪 Testing

```bash
./test/check.sh
```

This runs `ai-review` against a throwaway repo with a stand-in reviewer. It covers refusing a dirty start and uncommitted work, the full and since-last-review diffs, passing the task and notes, rejecting bad input, the round cap, the reset on `ai-review start`, failed reviews (not passed off as reviews, and retryable), amended commits, read-only reviewer flags, multiple reviewers in one round (grouped findings, per-reviewer and fallback models, all-LGTM, deduplication, failure handling), and the installed defaults.

## ⚠️ Known limits

- A very large diff (tens of thousands of lines) may exceed what the reviewer model can hold in context at once, so its review of that task gets shallower. Split huge tasks.
- Every round uses quota from the worker's and each reviewer's subscriptions.

## 📜 History

- **2026-11-26:** Gemini CLI stopped accepting Google AI Pro/Ultra sign-ins (consumer tiers were retired on 2026-06-18; users are sent to Antigravity). The reviewer moved from `gemini -p` to `agy -p`.
- **2026-11-28:** `/review-loop` is installed as an Antigravity skill, so `agy` can be the *worker* too (reviewer defaults to `claude`).
- **2026-11-28:** Added Codex and opencode as reviewers and workers.

## 📄 License

[MIT](LICENSE) © 2026 Abhilash Reddy
