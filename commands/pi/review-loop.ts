import { spawn, type ChildProcess } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@mariozechner/pi-coding-agent";

const ALLOWED_REVIEWERS = new Set(["default", "agy", "claude", "pi", "codex", "opencode"]);
const STATUS_KEY = "review-loop";
const LOG_POLL_MS = 5000;
const MAX_UNCOMMITTED_NUDGES = 2;
const MAX_AUTHOR_NOTE_CHARS = 4000;
const MAX_FINDINGS_NOTE_CHARS = 8000;

type Phase = "implementing" | "fixing" | "summarizing";

interface LoopState {
  active: boolean;
  phase: Phase;
  reviewer: string;
  model?: string;
  rounds?: string;
  task: string;
  repoRoot: string;
  gitDir: string;
  baseHead: string;
  lastReviewedHead: string;
  round: number;
  lastFindings: string;
  notes: string[];
  uncommittedNudges: number;
  shownLogHint: boolean;
}

interface ParsedArgs {
  reviewer: string;
  model?: string;
  rounds?: string;
  task: string;
  error?: string;
}

interface ExecResult {
  code: number;
  stdout: string;
  stderr: string;
}

function emptyState(): LoopState {
  return {
    active: false,
    phase: "implementing",
    reviewer: "default",
    task: "",
    repoRoot: "",
    gitDir: "",
    baseHead: "",
    lastReviewedHead: "",
    round: 0,
    lastFindings: "",
    notes: [],
    uncommittedNudges: 0,
    shownLogHint: false,
  };
}

function parseCommandArgs(raw: string): ParsedArgs {
  let rest = raw.trim();
  const reviewerSpecs: { name: string; model?: string }[] = [];
  let model: string | undefined;
  let rounds: string | undefined;
  const currentReviewer = () =>
    reviewerSpecs.length > 0
      ? reviewerSpecs.map((r) => (r.model ? `${r.name}:${r.model}` : r.name)).join(",")
      : "default";

  while (rest.length > 0) {
    const match = rest.match(/^(rounds|reviewer|model)=(\S*)(?:\s+([\s\S]*))?$/);
    if (!match) break;
    const [, key, value, tail] = match;
    if (!value) {
      return { reviewer: currentReviewer(), task: "", error: `Option ${key}= cannot be empty.` };
    }
    if (key === "rounds") {
      if (!/^[1-9][0-9]*$/.test(value)) {
        return {
          reviewer: currentReviewer(),
          task: "",
          error: `rounds must be a positive integer, got: ${value}`,
        };
      }
      rounds = value;
    } else if (key === "reviewer") {
      for (const part of value.split(",")) {
        if (!part) {
          return {
            reviewer: currentReviewer(),
            task: "",
            error: "Option reviewer= has an empty reviewer name.",
          };
        }
        const colon = part.indexOf(":");
        const rawName = colon >= 0 ? part.slice(0, colon) : part;
        const reviewerModel = colon >= 0 ? part.slice(colon + 1) : undefined;
        if (!rawName) {
          return {
            reviewer: currentReviewer(),
            task: "",
            error: "Option reviewer= has an empty reviewer name.",
          };
        }
        if (reviewerModel === "") {
          return {
            reviewer: currentReviewer(),
            task: "",
            error: `Model for reviewer '${rawName}' cannot be empty.`,
          };
        }
        const name = rawName === "self" ? "pi" : rawName;
        if (!ALLOWED_REVIEWERS.has(name)) {
          return {
            reviewer: currentReviewer(),
            task: "",
            error: `Unknown reviewer: ${rawName} (use default, self, agy, claude, pi, codex, or opencode, optionally NAME:MODEL; separate several reviewers with commas).`,
          };
        }
        const existing = reviewerSpecs.find((r) => r.name === name);
        if (existing) {
          if (reviewerModel && !existing.model) existing.model = reviewerModel;
        } else {
          reviewerSpecs.push({ name, model: reviewerModel });
        }
      }
    } else if (key === "model") {
      model = value;
    }
    rest = (tail ?? "").trimStart();
  }

  const reviewer = currentReviewer();
  if (!rest) {
    return {
      reviewer,
      model,
      rounds,
      task: "",
      error: "Missing task. Usage: /review-loop [reviewer=NAME[:MODEL][,NAME[:MODEL]...]] [model=NAME] [rounds=N] <task>",
    };
  }

  return { reviewer, model, rounds, task: rest };
}

function buildEnv(extra?: Record<string, string | undefined>): NodeJS.ProcessEnv {
  const localBin = join(homedir(), ".local", "bin");
  const currentPath = process.env.PATH ?? "";
  const pathParts = currentPath.split(":").filter(Boolean);
  const pathVal = pathParts.includes(localBin) ? currentPath : `${currentPath ? `${currentPath}:` : ""}${localBin}`;
  const env: NodeJS.ProcessEnv = { ...process.env, PATH: pathVal };
  if (extra) {
    for (const [k, v] of Object.entries(extra)) {
      if (v !== undefined) env[k] = v;
    }
  }
  return env;
}

function runCommand(
  cmd: string,
  args: string[],
  cwd: string,
  extraEnv?: Record<string, string | undefined>,
  onSpawn?: (child: ChildProcess) => void,
): Promise<ExecResult> {
  return new Promise((resolvePromise) => {
    let stdout = "";
    let stderr = "";
    let settled = false;
    const finish = (res: ExecResult) => {
      if (settled) return;
      settled = true;
      resolvePromise(res);
    };

    const child = spawn(cmd, args, {
      cwd,
      env: buildEnv(extraEnv),
      stdio: ["ignore", "pipe", "pipe"],
      detached: process.platform !== "win32",
    });

    onSpawn?.(child);

    child.stdout?.on("data", (chunk: Buffer | string) => {
      stdout += chunk.toString();
    });
    child.stderr?.on("data", (chunk: Buffer | string) => {
      stderr += chunk.toString();
    });
    child.on("error", (err: Error) => {
      finish({ code: 127, stdout, stderr: stderr ? `${stderr}\n${err.message}` : err.message });
    });
    child.on("close", (code: number | null) => {
      finish({ code: code ?? 1, stdout, stderr });
    });
  });
}

function killProcessTree(child: ChildProcess | undefined): void {
  if (!child || child.pid === undefined) return;
  try {
    if (process.platform !== "win32") {
      process.kill(-child.pid, "SIGTERM");
    } else {
      child.kill("SIGTERM");
    }
  } catch {
    try {
      child.kill("SIGTERM");
    } catch {}
  }
}

function stripFinishedMarker(output: string): string {
  return output.replace(/\r?\n?\[ai-review finished\]\s*$/, "").trim();
}

function splitReviewOutput(raw: string): { header: string; body: string } {
  const cleaned = stripFinishedMarker(raw);
  const match = cleaned.match(/^(\[review round \d+\/\d+\])(?:\r?\n([\s\S]*))?$/);
  if (match) {
    return { header: match[1], body: (match[2] ?? "").trim() };
  }
  return { header: "", body: cleaned };
}

function isLgtm(text: string): boolean {
  const normalized = text
    .trim()
    .replace(/^[*_`]+|[*_`]+$/g, "")
    .replace(/[.!]+$/, "")
    .trim()
    .toUpperCase();
  return normalized === "LGTM";
}

function extractLastAssistant(messages: unknown[] | undefined): { stopReason?: string; text: string } | undefined {
  if (!Array.isArray(messages)) return undefined;
  for (let i = messages.length - 1; i >= 0; i--) {
    const msg = messages[i] as { role?: string; stopReason?: string; content?: unknown } | undefined;
    if (!msg || msg.role !== "assistant") continue;
    let text = "";
    if (typeof msg.content === "string") {
      text = msg.content;
    } else if (Array.isArray(msg.content)) {
      const parts: string[] = [];
      for (const part of msg.content) {
        if (part && typeof part === "object") {
          const record = part as { type?: unknown; text?: unknown };
          if (record.type === "text" && typeof record.text === "string") {
            parts.push(record.text);
          }
        }
      }
      text = parts.join("");
    }
    return { stopReason: msg.stopReason, text: text.trim() };
  }
  return undefined;
}

function readLatestActivity(logPath: string): string | undefined {
  try {
    const content = readFileSync(logPath, "utf8");
    const lines = content
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);
    for (let i = lines.length - 1; i >= Math.max(0, lines.length - 20); i--) {
      if (lines[i].startsWith("→ ")) {
        const summary = lines[i].slice(2).trim();
        return summary.length > 72 ? `${summary.slice(0, 69)}...` : summary;
      }
    }
  } catch {}
  return undefined;
}

function trimNote(text: string, maxChars = MAX_AUTHOR_NOTE_CHARS): string {
  const trimmed = text.trim();
  if (trimmed.length <= maxChars) return trimmed;
  return `${trimmed.slice(0, maxChars)}... [truncated]`;
}

// Combined multi-reviewer findings are grouped by "Reviewer NAME:" sections. Cap each section
// separately so one long review can't push later reviewers' findings out of the next round's notes.
function trimFindings(text: string): string {
  const sections = text.split(/\n{2,}(?=Reviewer [^\n:]+:\n)/);
  if (sections.length <= 1) return trimNote(text, MAX_FINDINGS_NOTE_CHARS);
  return sections.map((section) => trimNote(section, MAX_FINDINGS_NOTE_CHARS)).join("\n\n");
}

export default function (pi: ExtensionAPI) {
  let state: LoopState = emptyState();
  let runningReview = false;
  let activeChild: ChildProcess | undefined;
  let logTimer: ReturnType<typeof setInterval> | undefined;

  const clearTimer = () => {
    if (logTimer) {
      clearInterval(logTimer);
      logTimer = undefined;
    }
  };

  const setStatus = (ctx: ExtensionContext, text: string | undefined) => {
    if (ctx.hasUI) ctx.ui.setStatus(STATUS_KEY, text);
  };

  const notify = (ctx: ExtensionContext, text: string, level: "info" | "warning" | "error" = "info") => {
    if (ctx.hasUI) ctx.ui.notify(text, level);
  };

  const sendFollowUp = (ctx: ExtensionContext, content: string) => {
    if (ctx.isIdle()) {
      pi.sendUserMessage(content);
    } else {
      pi.sendUserMessage(content, { deliverAs: "followUp" });
    }
  };

  const resetLoop = (ctx?: ExtensionContext) => {
    clearTimer();
    killProcessTree(activeChild);
    activeChild = undefined;
    runningReview = false;
    state = emptyState();
    if (ctx) setStatus(ctx, undefined);
  };

  pi.on("session_shutdown", async () => {
    resetLoop();
  });

  pi.registerCommand("review-loop-stop", {
    description: "Stop the active /review-loop session",
    handler: async (_args, ctx) => {
      if (!state.active && !runningReview) {
        notify(ctx, "No active review loop.", "info");
        return;
      }
      resetLoop(ctx);
      notify(ctx, "Review loop stopped.", "info");
    },
  });

  pi.registerCommand("review-loop", {
    description: "Implement a task, then loop with another AI reviewer until LGTM",
    handler: async (rawArgs, ctx) => {
      if (state.active || runningReview) {
        notify(ctx, "A review loop is already active. Run /review-loop-stop to cancel it first.", "warning");
        return;
      }
      if (!ctx.isIdle()) {
        notify(ctx, "Wait for the current turn to finish before starting /review-loop.", "warning");
        return;
      }

      const parsed = parseCommandArgs(rawArgs);
      if (parsed.error) {
        notify(ctx, parsed.error, "error");
        return;
      }

      const top = await runCommand("git", ["rev-parse", "--show-toplevel"], ctx.cwd);
      if (top.code !== 0 || !top.stdout.trim()) {
        notify(ctx, "Not inside a git repository. /review-loop requires git.", "error");
        return;
      }
      const repoRoot = top.stdout.trim();

      const gd = await runCommand("git", ["rev-parse", "--git-dir"], repoRoot);
      const gitDir = resolve(repoRoot, gd.stdout.trim() || ".git");

      const startRes = await runCommand("ai-review", ["start"], repoRoot);
      const startOut = stripFinishedMarker(startRes.stdout) || startRes.stderr.trim();
      if (startRes.code !== 0) {
        notify(
          ctx,
          startOut || "Failed to run `ai-review start`. Make sure `ai-review` is installed and on your PATH.",
          "error",
        );
        return;
      }

      const headRes = await runCommand("git", ["rev-parse", "HEAD"], repoRoot);
      const baseHead = headRes.stdout.trim();

      state = {
        active: true,
        phase: "implementing",
        reviewer: parsed.reviewer,
        model: parsed.model,
        rounds: parsed.rounds,
        task: parsed.task,
        repoRoot,
        gitDir,
        baseHead,
        lastReviewedHead: baseHead,
        round: 0,
        lastFindings: "",
        notes: [],
        uncommittedNudges: 0,
        shownLogHint: false,
      };

      const label = parsed.model ? `${parsed.reviewer} (${parsed.model})` : parsed.reviewer;
      setStatus(ctx, `review-loop: implementing · reviewer=${label}`);
      notify(ctx, `${startOut} (reviewer: ${label})`, "info");

      pi.sendUserMessage(
        [
          `Implement the task below and commit your changes when done.`,
          `Every commit message must say what changed and why in plain words (e.g. "Keep the close button visible when the request panel scrolls"), never "round N" or "review fixes".`,
          `Do not run \`ai-review\` yourself — once your changes are committed, the review loop runs automatically.`,
          ``,
          `Task:`,
          parsed.task,
        ].join("\n"),
      );
    },
  });

  pi.on("agent_end", async (event, ctx) => {
    if (!state.active || runningReview) return;

    if (state.phase === "summarizing") {
      resetLoop(ctx);
      return;
    }

    if (ctx.hasPendingMessages()) return;

    const lastAssistant = extractLastAssistant(event.messages);
    if (!lastAssistant) return;
    if (lastAssistant.stopReason === "aborted") {
      notify(ctx, "Turn aborted — review loop paused. Send a message to continue or run /review-loop-stop.", "warning");
      return;
    }
    if (lastAssistant.stopReason === "error" || lastAssistant.stopReason === "toolUse") {
      return;
    }

    // Check working tree state before invoking ai-review.
    const statusRes = await runCommand("git", ["status", "--porcelain"], state.repoRoot);
    if (statusRes.code !== 0) {
      notify(ctx, "Failed to check git status; stopping review loop.", "error");
      resetLoop(ctx);
      return;
    }

    if (statusRes.stdout.trim()) {
      state.uncommittedNudges += 1;
      if (state.uncommittedNudges > MAX_UNCOMMITTED_NUDGES) {
        notify(ctx, "Uncommitted changes remain after nudging; stopping review loop.", "warning");
        resetLoop(ctx);
        return;
      }
      sendFollowUp(
        ctx,
        "You still have uncommitted changes. Commit them with a clear commit message explaining what changed and why (no round numbers) so the review can run.",
      );
      return;
    }
    state.uncommittedNudges = 0;

    const headRes = await runCommand("git", ["rev-parse", "HEAD"], state.repoRoot);
    const currentHead = headRes.stdout.trim();

    if (state.phase === "implementing" && currentHead === state.baseHead) {
      notify(ctx, "No committed changes to review; ending review loop.", "info");
      resetLoop(ctx);
      return;
    }

    if (state.phase === "fixing" && currentHead === state.lastReviewedHead) {
      // Worker made no new commits after seeing findings => all findings rejected.
      const alreadyHasTable = /\|\s*finding\s*\|/i.test(lastAssistant.text);
      if (alreadyHasTable) {
        notify(ctx, "Review loop complete (remaining findings rejected).", "info");
        resetLoop(ctx);
        return;
      }
      state.phase = "summarizing";
      setStatus(ctx, "review-loop: summarizing");
      sendFollowUp(
        ctx,
        "No new commits were made, so the review loop has ended. Finish with a markdown table: finding | fixed / rejected / unresolved | reason.",
      );
      return;
    }

    // Record the worker's decisions from the previous review round before starting the next round.
    if (state.phase === "fixing" && state.lastFindings) {
      const entry = [
        `Round ${state.round} findings:`,
        trimFindings(state.lastFindings),
        ``,
        `Author's response:`,
        trimNote(lastAssistant.text || "(committed fixes)", MAX_AUTHOR_NOTE_CHARS),
      ].join("\n");
      state.notes.push(entry);
    }

    const logPath = join(state.gitDir, "ai-review.log");
    if (!state.shownLogHint) {
      state.shownLogHint = true;
      notify(ctx, `Watch reviewer live: tail -f ${logPath}`, "info");
    }

    const nextRound = state.round + 1;
    const reviewerLabel = state.model ? `${state.reviewer} (${state.model})` : state.reviewer;
    setStatus(ctx, `review-loop: round ${nextRound} (${reviewerLabel})...`);

    runningReview = true;
    clearTimer();
    logTimer = setInterval(() => {
      if (!state.active) return;
      const activity = readLatestActivity(logPath);
      if (activity) {
        setStatus(ctx, `review-loop: round ${nextRound} · ${activity}`);
      }
    }, LOG_POLL_MS);

    let reviewRes: ExecResult;
    try {
      reviewRes = await runCommand(
        "ai-review",
        [state.reviewer, state.task, state.notes.join("\n\n")],
        state.repoRoot,
        {
          AI_REVIEW_MODEL: state.model,
          AI_REVIEW_MAX_ROUNDS: state.rounds,
        },
        (child) => {
          activeChild = child;
        },
      );
    } finally {
      clearTimer();
      activeChild = undefined;
      runningReview = false;
    }

    // Loop may have been cancelled via /review-loop-stop while ai-review was running.
    if (!state.active) return;

    const rawOut = stripFinishedMarker(reviewRes.stdout) || reviewRes.stderr.trim();
    const { header, body } = splitReviewOutput(rawOut);

    if (reviewRes.code !== 0) {
      notify(ctx, body || `ai-review exited with status ${reviewRes.code}.`, "error");
      resetLoop(ctx);
      return;
    }

    if (!body || /^No changes to review\.?$/i.test(body)) {
      notify(ctx, body || "No changes to review.", "info");
      resetLoop(ctx);
      return;
    }

    if (/^STOP:/i.test(body)) {
      notify(ctx, body, "warning");
      state.phase = "summarizing";
      setStatus(ctx, "review-loop: summarizing");
      sendFollowUp(
        ctx,
        `${body}\n\nFinish with a markdown table: finding | fixed / rejected / unresolved | reason.`,
      );
      return;
    }

    if (/^Reviewer returned no review\b/.test(body.trimStart())) {
      notify(ctx, `${header ? `${header} ` : ""}Reviewer returned no review. Log: ${logPath}`, "warning");
      state.phase = "summarizing";
      setStatus(ctx, "review-loop: summarizing");
      sendFollowUp(
        ctx,
        `${header ? `${header}\n` : ""}${body}\n\nReport this round as unreviewed and finish with a markdown table of any earlier findings: finding | fixed / rejected / unresolved | reason.`,
      );
      return;
    }

    state.round = nextRound;
    state.lastReviewedHead = currentHead;

    if (isLgtm(body)) {
      notify(ctx, `${header || `[review round ${state.round}]`} LGTM!`, "info");
      if (state.round === 1 && state.notes.length === 0) {
        pi.sendMessage(
          {
            customType: STATUS_KEY,
            content: `${header || "[review round 1]"} **LGTM** — reviewer found no merge-blocking issues.`,
            display: true,
          },
          { triggerTurn: false },
        );
        resetLoop(ctx);
        return;
      }
      state.phase = "summarizing";
      setStatus(ctx, "review-loop: summarizing");
      sendFollowUp(
        ctx,
        `${header || `[review round ${state.round}]`}\nLGTM\n\nFinish with a markdown table of every finding across the loop: finding | fixed / rejected / unresolved | reason.`,
      );
      return;
    }

    // Reviewer returned actionable findings: hand them back to the worker.
    state.lastFindings = body;
    state.phase = "fixing";
    setStatus(ctx, `review-loop: fixing ${header || `round ${state.round}`}`);
    notify(ctx, `${header || `[review round ${state.round}]`} findings returned — sending to worker.`, "info");

    sendFollowUp(
      ctx,
      [
        header || `[review round ${state.round}]`,
        ``,
        body,
        ``,
        `Judge each finding:`,
        `- Fix the ones you agree with and commit the fixes with clear messages (say what changed and why, never "round N" or "review fixes").`,
        `- Reject the rest with a one-line reason.`,
        `- If you reject every finding, do not make any commits.`,
        `- Do not run \`ai-review\` yourself — the next round (or final summary) runs automatically when you finish.`,
      ].join("\n"),
    );
  });
}
