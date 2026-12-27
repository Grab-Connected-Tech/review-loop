---
name: review-loop
description: Implement a task, then loop with another AI reviewer until LGTM. Use when the user runs /review-loop or $review-loop.
---
Task: the text the user wrote after /review-loop (or $review-loop).

The task may start with options, in any order: `rounds=N`, `reviewer=NAME[:MODEL][,NAME[:MODEL]...]`, `model=NAME`. Strip them from the task.
- `rounds=N`: put `AI_REVIEW_MAX_ROUNDS=N ` right before `nohup` in the command below.
- `model=NAME`: put `AI_REVIEW_MODEL=NAME ` right before `nohup` in the command below (a fallback model for every reviewer without its own `:MODEL`; leave it out to use each CLI's default).
- `reviewer=NAME[:MODEL][,NAME[:MODEL]...]`: use the comma-separated list (no spaces) as the first ai-review argument instead of `default`. `:MODEL` sets that reviewer's model; only the first colon separates name from model, so `pi:sonnet:high` is reviewer pi with model sonnet:high. Repeated `reviewer=` options combine into one comma-separated list.
  `reviewer=self` means the CLI you are running in: use `claude`, `agy`, `codex`, `opencode` or `pi` as NAME (also inside a list and with a model, e.g. `reviewer=self:sonnet,claude:opus`).

Before changing anything, run: ai-review start
If it reports uncommitted changes, stop and tell the user to commit or stash them first.

Implement the task and commit it. Every commit message says what changed and why, in plain words (e.g. "Keep the close button visible when the request panel scrolls"), never "round N" or "review fixes".
Then run a review loop. Before round 1, tell the user once that they can watch the reviewer live with: `tail -f <repo root>/.git/ai-review.log`
1. Start the review in the background (no time limit; it can take a while):
   g="$(git rev-parse --git-dir)"; : > "$g/ai-review.out"; nohup ai-review default '<the task, exactly as given above, minus the options>' '<previous findings + your decisions, empty on round 1>' > "$g/ai-review.out" 2>&1 & echo $! > "$g/ai-review.pid"
   Keep the task and notes in single quotes, writing any ' inside them as '\'', so the shell doesn't run backticks or $ in them.
   Then, about every 2 minutes (sleep 120, or your tool's own way to wait), until ai-review.out ends with `[ai-review finished]` (if it doesn't and `kill -0 "$(cat "$(git rev-parse --git-dir)/ai-review.pid")"` fails, ai-review died: end the loop and report the round as unreviewed): read the last 15 lines of ai-review.log and tell the user in one short line what the reviewer is doing right now (e.g. "Reviewer is reading ActivityViews.swift around the close button"). Don't stop or restart the reviewer while it runs.
   When it has finished, the review is in ai-review.out. (Both files are in the git dir, normally .git/.)
2. If the reply is LGTM, or starts with STOP, end the loop. If the reply starts with `Reviewer returned no review`, end the loop and report that round as unreviewed. If one reviewer failed while another returned findings, judge the findings normally; that round is reviewed.
3. Judge each finding (when several reviewers ran, they are grouped under `Reviewer NAME:`). Fix the ones you agree with and commit the fixes, with messages as above. Reject the rest with a one-line reason. If you rejected every finding, end the loop.
4. Repeat.

Finish with a table: finding | fixed / rejected / unresolved | reason.
