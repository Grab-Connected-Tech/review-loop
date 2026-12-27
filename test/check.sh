#!/bin/bash
# Runs ai-review against a throwaway repo with stub reviewer CLIs, so no quota is used.
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
script="$repo_root/bin/ai-review"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/stub" "$tmp/repo"
# Stub speaks agy's stream-json: streams and returns the prompt it was given, or $STUB_OUT if set.
# It starts with a non-JSON line, like an update notice, and exits 1 after its output if $STUB_FAIL is set.
cat > "$tmp/stub/agy" <<'EOF'
#!/bin/bash
echo "$*" > "$STUB_AGY_ARGS"
r="${STUB_OUT-${@: -1}}"
echo "A new version of agy is available"
jq -cn --arg r "$r" '{event:"step_update",step_update:{step_type:"agent_response",state:"ACTIVE",text_delta:$r}},
                     {event:"result",result:{response:$r}}'
[ -z "${STUB_FAIL:-}" ]
EOF
cat > "$tmp/stub/claude" <<'EOF5'
#!/bin/bash
echo "$*" > "$STUB_ARGS"; echo "${STUB_OUT-${@: -1}}"
EOF5
# Stub speaks pi's --mode json and records its args, to check read-only tools and --model.
cat > "$tmp/stub/pi" <<'EOF2'
#!/bin/bash
echo "$*" > "$STUB_ARGS"
r="${STUB_OUT-${@: -1}}"
jq -cn --arg r "$r" '{type:"tool_execution_start",toolName:"read",args:{path:"x"}},
  {type:"message_update",assistantMessageEvent:{type:"text_delta",delta:$r}},
  {type:"message_end",message:{role:"assistant",content:[{type:"text",text:$r}]}}'
EOF2
# Stubs speak codex exec --json and opencode run --format json, ending with an earlier message
# that must not be taken as the review.
cat > "$tmp/stub/codex" <<'EOF3'
#!/bin/bash
echo "$*" > "$STUB_ARGS"
jq -cn --arg r "${@: -1}" '{type:"item.completed",item:{type:"agent_message",text:"Reading the diff."}},
  {type:"item.started",item:{type:"command_execution",command:"cat x"}},
  {type:"item.completed",item:{type:"agent_message",text:$r}}'
EOF3
cat > "$tmp/stub/opencode" <<'EOF4'
#!/bin/bash
echo "$*" > "$STUB_ARGS"
jq -cn --arg r "${@: -1}" '{type:"step_start"},{type:"text",part:{text:"Reading the diff."}},
  {type:"tool_use",part:{tool:"read",state:{input:{filePath:"x"}}}},
  {type:"step_start"},{type:"text",part:{text:$r}},{type:"step_finish"}'
EOF4
chmod +x "$tmp/stub/"*
export STUB_ARGS="$tmp/pi-args"
export STUB_AGY_ARGS="$tmp/agy-args"
export PATH="$tmp/stub:$PATH"
# Ignore the user's installed defaults; the config case below writes its own.
export XDG_CONFIG_HOME="$tmp/cfg"
unset AI_REVIEWER AI_REVIEW_MODEL AI_REVIEW_MAX_ROUNDS
fail() { echo "FAIL: $1"; exit 1; }

cd "$tmp/repo"
c() { git -c user.email=t@t -c user.name=t commit -q "$@"; }
git init -q && c --allow-empty -m init

"$script" agy t >/dev/null && fail "review ran without ai-review start"
echo dirty > pre.txt
"$script" start >/dev/null && fail "start accepted a dirty tree"
rm pre.txt
"$script" start >/dev/null || fail "start on a clean tree"
out=$("$script" agy t)
grep -q "^No changes to review.$" <<<"$out" || fail "nothing committed"
[ "$(tail -1 <<<"$out")" = "[ai-review finished]" ] || fail "finished marker not last"

# Called from a subfolder, a committed file at the repo root must still be reviewed.
mkdir sub && echo hello > new_file.txt
out=$(cd sub && "$script" agy t) && fail "uncommitted work not refused"
grep -q "Uncommitted" <<<"$out" || fail "uncommitted message missing"
git add -A && c -m "Add greeting file"
out=$(cd sub && "$script" agy "add a greeting file" "round 1 notes")
grep -q "new_file.txt" .git/ai-review.diff || fail "committed file missing from diff"
grep -q ".git/ai-review.diff" <<<"$out" || fail "prompt doesn't point at the diff file"
grep -q "Add greeting file" <<<"$out" || fail "commit list not in prompt"
grep -q "ai-review.delta.diff" <<<"$out" && fail "round 1 should have no delta file"
grep -q "add a greeting file" .git/ai-review.log || fail "live log not written"
grep -q "round 1 notes" <<<"$out" || fail "notes not passed"
[ "$(tail -1 <<<"$out")" = "[ai-review finished]" ] || fail "finished marker missing after a review"
grep -q "round 1/5" <<<"$out" || fail "default cap should be 5"
"$script" agy >/dev/null 2>&1 && fail "missing task accepted"
"$script" nope t >/dev/null 2>&1 && fail "unknown reviewer accepted"
AI_REVIEW_MAX_ROUNDS=abc "$script" agy t >/dev/null 2>&1 && fail "non-numeric cap accepted"

grep -q "No new commits" <<<"$("$script" agy t)" || fail "re-review without new commits accepted"
echo fix >> new_file.txt && git add -A && c -m "Explain the greeting" -m "Reviewer asked why."
out=$("$script" agy t)
grep -q "round 2/5" <<<"$out" || fail "round 2 not counted"
grep -q "ai-review.delta.diff" <<<"$out" || fail "round 2 prompt lacks delta file"
grep -q "Explain the greeting" .git/ai-review.delta.diff && grep -q "Reviewer asked why" .git/ai-review.delta.diff || fail "delta lacks commit message"
grep -q "Add greeting file" .git/ai-review.delta.diff && fail "delta includes already-reviewed commit"
! git log --format=%s | grep -qi round || fail "round numbers leaked into history"

# Cap: round 3 runs, round 4 is refused and stays refused until the next start.
export AI_REVIEW_MAX_ROUNDS=3
c --allow-empty -m "Tidy" && "$script" agy t >/dev/null
c --allow-empty -m "Tidy more"
grep -q "^STOP" <<<"$("$script" agy t)" || fail "cap not enforced"
grep -q "^STOP" <<<"$("$script" agy t)" || fail "cap reset without start"
"$script" start >/dev/null; c --allow-empty -m "Next task"
grep -q "round 1/3" <<<"$("$script" agy t)" || fail "start didn't reset the loop"

c --allow-empty -m "Empty reply case"
grep -q "returned no review" <<<"$(STUB_OUT="" "$script" agy t)" || fail "empty review not reported"
grep -q "returned no review" <<<"$(STUB_FAIL=1 "$script" agy t)" || fail "failed reviewer passed off as a review"
grep -q "round 2/3" <<<"$("$script" agy t)" || fail "failed round blocked the retry or used up a round"
# An amended commit leaves the last reviewed one off the branch: the delta falls back to the whole task.
c --amend --allow-empty -m "Empty reply case, reworded"
grep -q "round 3/3" <<<"$("$script" agy t)" || fail "amended commit broke the review"
grep -q "Next task" .git/ai-review.delta.diff || fail "delta after amend lacks the task's commits"

# pi reviewer: final text returned, tools read-only, model passed through.
unset AI_REVIEW_MAX_ROUNDS
"$script" start >/dev/null; c --allow-empty -m "pi case"
out=$(AI_REVIEW_MODEL=sonnet:high "$script" pi "pi task")
grep -q "pi task" <<<"$out" || fail "pi review not returned"
grep -q -- "--tools read,grep,find,ls" "$STUB_ARGS" || fail "pi reviewer not read-only"
grep -q -- "--model sonnet:high" "$STUB_ARGS" || fail "model not passed to pi"
grep -q "→ read" .git/ai-review.log || fail "pi tool calls not logged"
c --allow-empty -m "pi case 2"
"$script" pi t >/dev/null; grep -q -- "--model" "$STUB_ARGS" && fail "--model passed without AI_REVIEW_MODEL"

# codex and opencode reviewers: only the final message returned, read-only, tool calls logged.
for r in codex opencode; do
  c --allow-empty -m "$r case"
  out=$(AI_REVIEW_MODEL=m1 "$script" $r "$r task")
  grep -q "$r task" <<<"$out" || fail "$r review not returned"
  grep -q "Reading the diff" <<<"$out" && fail "$r returned an earlier message"
  grep -q -- "--model m1" "$STUB_ARGS" || fail "model not passed to $r"
  grep -qE -- "--sandbox read-only|--agent plan" "$STUB_ARGS" || fail "$r reviewer not read-only"
  grep -q "→ " .git/ai-review.log || fail "$r tool calls not logged"
done

# Several reviewers in one round: each runs on the same change, findings are grouped,
# and all successful reviewers must say LGTM for a clean round.
"$script" start >/dev/null; c --allow-empty -m "multi case"
out=$("$script" agy,claude "multi task" "multi notes")
grep -q "^Reviewer agy:$" <<<"$out" || fail "multi review lacks agy heading"
grep -q "^Reviewer claude:$" <<<"$out" || fail "multi review lacks claude heading"
grep -q "multi task" <<<"$out" && grep -q "multi notes" <<<"$out" || fail "multi task/notes not passed"
grep -q "· agy,claude ·" .git/ai-review.log || fail "multi reviewers missing from log header"
grep -q -- "----- reviewer agy -----" .git/ai-review.log || fail "agy log section missing"
grep -q -- "----- reviewer claude -----" .git/ai-review.log || fail "claude log section missing"

c --allow-empty -m "multi lgtm"
out=$(STUB_OUT=$'\nLGTM\n' "$script" claude,agy t)
grep -qx "LGTM" <<<"$out" || fail "all-LGTM multi review not collapsed to LGTM"
grep -q "^Reviewer " <<<"$out" && fail "all-LGTM multi review added reviewer labels"
grep -q "round 2/5" <<<"$out" || fail "multi round not counted once"

# One failed reviewer doesn't discard another's findings; that round still counts.
c --allow-empty -m "multi partial findings"
out=$(STUB_FAIL=1 "$script" agy,claude t)
grep -q "^Reviewer claude:$" <<<"$out" || fail "successful reviewer findings dropped when another failed"
grep -q "Reviewer agy failed" <<<"$out" || fail "failed multi reviewer not named"
grep -q "round 3/5" <<<"$out" || fail "partial multi findings not in round 3"
grep -q "Reviewer returned no review" <<<"$out" && fail "partial findings reported as unreviewed"

# If a reviewer fails and the rest only say LGTM, the round is incomplete and not recorded.
c --allow-empty -m "multi partial lgtm"
out=$(STUB_FAIL=1 STUB_OUT=LGTM "$script" agy,claude t)
grep -q "^Reviewer returned no review: agy" <<<"$out" || fail "partial LGTM with failure not reported unreviewed"
grep -q "round 4/5" <<<"$(STUB_OUT=LGTM "$script" agy,claude t)" || fail "incomplete multi round consumed a round"

"$script" start >/dev/null; c --allow-empty -m "multi default"
out=$(AI_REVIEWER=claude "$script" default,agy,claude t)
grep -q "· claude,agy ·" .git/ai-review.log || fail "default in a list did not expand and deduplicate"
"$script" agy,bogus t >/dev/null 2>&1 && fail "unknown reviewer in list accepted"
"$script" agy, t >/dev/null 2>&1 && fail "empty reviewer in list accepted"

# Per-reviewer models: a reviewer can have its own model, others fall back to AI_REVIEW_MODEL or their CLI default.
"$script" start >/dev/null; c --allow-empty -m "multi models"
out=$(AI_REVIEW_MODEL=fallback "$script" agy:agy-model,claude t)
grep -q -- "--model agy-model" "$STUB_AGY_ARGS" || fail "per-reviewer model not passed to agy"
grep -q -- "--model fallback" "$STUB_ARGS" || fail "fallback model not passed to reviewer without own model"
grep -q "· agy (agy-model),claude (fallback) ·" .git/ai-review.log || fail "per-reviewer models missing from log header"
c --allow-empty -m "multi models 2"
"$script" agy,claude:claude-model t >/dev/null
grep -q -- "--model" "$STUB_AGY_ARGS" && fail "model passed to reviewer with no model configured"
grep -q -- "--model claude-model" "$STUB_ARGS" || fail "per-reviewer claude model not passed"
grep -q "· agy,claude (claude-model) ·" .git/ai-review.log || fail "single per-reviewer model missing from log header"
"$script" agy: t >/dev/null 2>&1 && fail "empty per-reviewer model accepted"

# `default` reads the installed config; the environment still wins over it.
mkdir -p "$tmp/cfg/review-loop"
printf 'AI_REVIEWER=${AI_REVIEWER:-pi}\nAI_REVIEW_MAX_ROUNDS=${AI_REVIEW_MAX_ROUNDS:-9}\n' > "$tmp/cfg/review-loop/config"
"$script" start >/dev/null; c --allow-empty -m "config case"
out=$("$script" default t)
grep -q "round 1/9" <<<"$out" || fail "config rounds not used"
grep -q "· pi ·" .git/ai-review.log || fail "config reviewer not used"
c --allow-empty -m "config case 2"
AI_REVIEWER=codex "$script" default t >/dev/null
grep -q "· codex ·" .git/ai-review.log || fail "env didn't override config"

c --allow-empty -m "claude case"
grep -q "claude case" <<<"$("$script" claude t)" || fail "claude review not returned"
grep -q -- "--tools Read,Grep,Glob" "$STUB_ARGS" || fail "claude reviewer not read-only"

# Installer: installs pi as an extension, cleans up our legacy prompt symlink, leaves user files alone.
inst_home="$tmp/inst-home"
pi_agent="$tmp/pi-agent"
mkdir -p "$inst_home" "$pi_agent/prompts"
ln -s "$repo_root/commands/claude/review-loop.md" "$pi_agent/prompts/review-loop.md"
HOME="$inst_home" XDG_CONFIG_HOME="$inst_home/.config" PI_CODING_AGENT_DIR="$pi_agent" \
  "$repo_root/install.sh" --yes >/dev/null
[ -L "$pi_agent/extensions/review-loop.ts" ] || fail "pi extension not symlinked"
[ "$(readlink "$pi_agent/extensions/review-loop.ts")" = "$repo_root/commands/pi/review-loop.ts" ] || fail "pi extension symlink target wrong"
[ ! -e "$pi_agent/prompts/review-loop.md" ] && [ ! -L "$pi_agent/prompts/review-loop.md" ] || fail "legacy pi prompt symlink not removed"
echo "custom prompt" > "$pi_agent/prompts/review-loop.md"
HOME="$inst_home" XDG_CONFIG_HOME="$inst_home/.config" PI_CODING_AGENT_DIR="$pi_agent" \
  "$repo_root/install.sh" --uninstall >/dev/null
[ ! -L "$pi_agent/extensions/review-loop.ts" ] || fail "pi extension not removed on uninstall"
[ -f "$pi_agent/prompts/review-loop.md" ] || fail "uninstall removed user-owned pi prompt"

# pi extension runtime check when Node supports stripping TypeScript types (Node >= 22.6).
if command -v node >/dev/null 2>&1 && node --experimental-strip-types -e 'const x: number = 1; process.exit(x - 1)' 2>/dev/null; then
  ext_repo="$tmp/ext-repo"
  mkdir -p "$ext_repo"
  (cd "$ext_repo" && git init -q && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init)
  EXT_PATH="$repo_root/commands/pi/review-loop.ts" \
  EXT_REPO="$ext_repo" \
  EXT_PATH_PREFIX="$repo_root/bin:$tmp/stub" \
  node --experimental-strip-types --input-type=module <<'NODE'
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const extPath = process.env.EXT_PATH;
const repoDir = process.env.EXT_REPO;
process.env.PATH = `${process.env.EXT_PATH_PREFIX}:${process.env.PATH ?? ""}`;

const mod = await import(pathToFileURL(extPath).href);
const commands = new Map();
const handlers = new Map();
const sentUser = [];
const sentMsg = [];
const notes = [];

const pi = {
  registerCommand(name, def) { commands.set(name, def); },
  on(ev, fn) { handlers.set(ev, fn); },
  sendUserMessage(content, opts) { sentUser.push({ content, opts }); },
  sendMessage(msg, opts) { sentMsg.push({ msg, opts }); },
};
mod.default(pi);

assert.ok(commands.has("review-loop"), "review-loop command missing");
assert.ok(commands.has("review-loop-stop"), "review-loop-stop command missing");

let idle = true;
const ctx = {
  cwd: repoDir,
  hasUI: true,
  isIdle: () => idle,
  hasPendingMessages: () => false,
  ui: {
    notify(text, level) { notes.push({ text, level }); },
    setStatus() {},
  },
};

const assistantDone = (text) => ({
  messages: [{ role: "assistant", stopReason: "stop", content: [{ type: "text", text }] }],
});

// Bad options fail fast without sending user messages.
await commands.get("review-loop").handler("rounds=0 fix bug", ctx);
assert.equal(sentUser.length, 0);
await commands.get("review-loop").handler("reviewer=bogus fix bug", ctx);
assert.equal(sentUser.length, 0);
await commands.get("review-loop").handler("reviewer=agy, fix bug", ctx);
assert.equal(sentUser.length, 0);
await commands.get("review-loop").handler("reviewer=agy: fix bug", ctx);
assert.equal(sentUser.length, 0);
await commands.get("review-loop").handler("model= fix bug", ctx);
assert.equal(sentUser.length, 0);

// Valid start runs ai-review start and sends task prompt.
await commands.get("review-loop").handler("rounds=3 reviewer=self model=nemochonk-nano:low add greeting", ctx);
assert.equal(sentUser.length, 1);
assert.match(sentUser[0].content, /add greeting/);

// Uncommitted file triggers a follow-up commit nudge.
writeFileSync(join(repoDir, "a.txt"), "hi\n");
idle = false;
await handlers.get("agent_end")(assistantDone("done"), ctx);
assert.equal(sentUser.length, 2);
assert.match(sentUser[1].content, /uncommitted changes/i);
assert.equal(sentUser[1].opts?.deliverAs, "followUp");

// Commit work: round 1 returns findings and passes --model and read-only tools to pi.
execFileSync("git", ["add", "-A"], { cwd: repoDir });
execFileSync("git", ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "Add greeting"], { cwd: repoDir });
process.env.STUB_OUT = "1. a.txt:1: missing punctuation";
await handlers.get("agent_end")(assistantDone("committed"), ctx);
assert.equal(sentUser.length, 3);
assert.match(sentUser[2].content, /missing punctuation/);
const piArgs = readFileSync(process.env.STUB_ARGS, "utf8");
assert.match(piArgs, /--model nemochonk-nano:low/);
assert.match(piArgs, /--tools read,grep,find,ls/);

// Round 2 returns LGTM and asks for the final summary table.
writeFileSync(join(repoDir, "a.txt"), "hi!\n");
execFileSync("git", ["add", "-A"], { cwd: repoDir });
execFileSync("git", ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "Add punctuation"], { cwd: repoDir });
process.env.STUB_OUT = "LGTM";
await handlers.get("agent_end")(assistantDone("Fixed punctuation."), ctx);
assert.equal(sentUser.length, 4);
assert.match(sentUser[3].content, /LGTM/);
assert.match(sentUser[3].content, /markdown table/i);

// Final summary turn ends the loop cleanly.
await handlers.get("agent_end")(assistantDone("| Finding | Result | Reason |"), ctx);
assert.equal(sentUser.length, 4);

// Round 1 immediate LGTM emits a display message without an extra LLM turn.
idle = true;
await commands.get("review-loop").handler("reviewer=self add second file", ctx);
assert.equal(sentUser.length, 5);
writeFileSync(join(repoDir, "b.txt"), "ok\n");
execFileSync("git", ["add", "-A"], { cwd: repoDir });
execFileSync("git", ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "Add b"], { cwd: repoDir });
idle = false;
process.env.STUB_OUT = "LGTM";
await handlers.get("agent_end")(assistantDone("committed b"), ctx);
assert.equal(sentUser.length, 5);
assert.equal(sentMsg.length, 1);
assert.match(sentMsg[0].msg.content, /LGTM/);

// /review-loop-stop cancels an active loop.
idle = true;
await commands.get("review-loop").handler("reviewer=self third task", ctx);
assert.equal(sentUser.length, 6);
await commands.get("review-loop-stop").handler("", ctx);
idle = false;
await handlers.get("agent_end")(assistantDone("stopped"), ctx);
assert.equal(sentUser.length, 6);

// Repeated reviewer options combine into a list, per-reviewer models pass through,
// and an all-LGTM round ends cleanly.
idle = true;
await commands.get("review-loop").handler("reviewer=claude:opus reviewer=self:sonnet add c", ctx);
assert.equal(sentUser.length, 7);
writeFileSync(join(repoDir, "c.txt"), "ok\n");
execFileSync("git", ["add", "-A"], { cwd: repoDir });
execFileSync("git", ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "Add c"], { cwd: repoDir });
idle = false;
process.env.STUB_OUT = "LGTM";
await handlers.get("agent_end")(assistantDone("committed c"), ctx);
assert.equal(sentUser.length, 7);
assert.equal(sentMsg.length, 2);
assert.match(sentMsg[1].msg.content, /LGTM/);
assert.match(readFileSync(join(repoDir, ".git/ai-review.log"), "utf8"), /· claude \(opus\),pi \(sonnet\) ·/);
assert.match(readFileSync(process.env.STUB_ARGS, "utf8"), /--model sonnet/);

await handlers.get("session_shutdown")({}, ctx);
NODE
fi

echo "OK"
