#!/bin/bash
# ./install.sh              pick workers and defaults interactively
# ./install.sh --yes        no questions: every installed CLI, keeps or picks a default reviewer
# ./install.sh --uninstall  remove everything this installer added
# curl -fsSL .../install.sh | bash   clones to ~/.local/share/review-loop, then runs from there
# Symlinks (not copies) so edits in this repo take effect immediately.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [ ! -f "$here/bin/ai-review" ]; then
  dir="${REVIEW_LOOP_DIR:-$HOME/.local/share/review-loop}"
  if [ -d "$dir/.git" ]; then git -C "$dir" pull -q --ff-only
  else git clone -q https://github.com/Grab-Connected-Tech/review-loop.git "$dir"; fi
  # Piped from curl, stdin is the script: hand the menus the keyboard when there is one.
  if (exec </dev/tty) 2>/dev/null; then exec "$dir/install.sh" "$@" </dev/tty; fi
  exec "$dir/install.sh" "$@"
fi
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/review-loop/config"
pi_dir="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
pi_ext="$pi_dir/extensions/review-loop.ts"
pi_legacy_prompt="$pi_dir/prompts/review-loop.md"

# One row per CLI. The first five can also review; Gemini CLI is worker-only (and inactive, see README).
ids=(claude agy codex opencode pi gemini)
names=("Claude Code" "Antigravity" "Codex" "opencode" "pi" "Gemini CLI")
hints=("curl -fsSL https://claude.ai/install.sh | bash" "https://antigravity.google" "npm i -g @openai/codex"
       "curl -fsSL https://opencode.ai/install | bash" "https://pi.dev" "inactive: no AI Pro/Ultra sign-in")
srcs=(commands/claude/review-loop.md commands/skills/review-loop commands/skills/review-loop
      commands/claude/review-loop.md commands/pi/review-loop.ts commands/gemini/review-loop.toml)
dests=(~/.claude/commands/review-loop.md ~/.gemini/config/skills/review-loop ~/.agents/skills/review-loop
       ~/.config/opencode/commands/review-loop.md "$pi_ext" ~/.gemini/commands/review-loop.toml)
starts=("/review-loop" "/review-loop" "\$review-loop" "/review-loop" "/review-loop" "/review-loop")

tty=false; [ -t 0 ] && [ -t 1 ] && [ "${1:-}" != --yes ] && tty=true
if [ -t 1 ]; then B=$'\033[1m' D=$'\033[2m' G=$'\033[32m' Y=$'\033[33m' C=$'\033[36m' M=$'\033[35m' N=$'\033[0m'
else B= D= G= Y= C= M= N=; fi
trap '[ -t 1 ] && printf "\033[?25h"' EXIT

t='~'; short() { echo "${1/#$HOME/$t}"; }
ours() { [ -L "$1" ] && [[ "$(readlink "$1")" == "$here"/* ]]; }
step() { printf '\n%s%s◆ %s%s\n' "$C" "$B" "$1" "$N"; }
ok()   { printf '  %s✓%s %s\n' "$G" "$N" "$1"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$1"; }
ask()  { local a=y; $tty && read -rp "  $1 ${D}[Y/n]${N} " a; [[ ! "$a" =~ ^[Nn] ]]; }

# Arrow-key menu. menu 1 ITEM...: checkboxes toggling sel[]. menu 0 ITEM...: one choice, left in $cur.
menu() {
  local multi=$1 n i key mark ptr item; shift; n=$#
  if [ "$multi" = 1 ]; then printf '  %s↑↓%s move   %sspace%s select   %senter%s confirm\n' "$B" "$N" "$B" "$N" "$B" "$N"
  else printf '  %s↑↓%s move   %senter%s choose\n' "$B" "$N" "$B" "$N"; fi
  printf '\033[?25l'
  while :; do
    i=0
    for item in "$@"; do
      if [ "$multi" = 1 ]; then
        if [ "${sel[i]:-0}" = 1 ]; then mark="${G}◉$N"; else mark="${D}○$N"; fi
      elif [ "$i" = "$cur" ]; then mark="${G}●$N"; else mark="${D}○$N"; fi
      if [ "$i" = "$cur" ]; then ptr="${C}❯$N"; else ptr=" "; fi
      printf '\033[2K  %s %s %s\n' "$ptr" "$mark" "$item"
      i=$((i + 1))
    done
    IFS= read -rsn1 key
    case "$key" in
      $'\033') IFS= read -rsn2 key || true
               case "$key" in '[A') cur=$(((cur + n - 1) % n)) ;; '[B') cur=$(((cur + 1) % n)) ;; esac ;;
      k) cur=$(((cur + n - 1) % n)) ;;
      j) cur=$(((cur + 1) % n)) ;;
      ' ') if [ "$multi" = 1 ]; then sel[cur]=$((1 - ${sel[cur]:-0})); fi ;;
      '') break ;;
    esac
    printf '\033[%dA' "$n"
  done
  printf '\033[?25h'
}

if [ "${1:-}" = --uninstall ]; then
  for d in ~/.local/bin/ai-review "${dests[@]}" "$pi_legacy_prompt"; do
    if ours "$d"; then rm "$d"; ok "removed $(short "$d")"; fi
  done
  if [ -f "$cfg" ]; then rm "$cfg"; ok "removed $(short "$cfg")"; fi
  echo "Uninstalled."
  exit 0
fi

cat <<EOF
${M}${B}
  ╦═╗ ╔═╗ ╦  ╦ ╦ ╔═╗ ╦ ╦   ╦   ╔═╗ ╔═╗ ╔═╗
  ╠╦╝ ║╣  ╚╗╔╝ ║ ║╣  ║║║   ║   ║ ║ ║ ║ ╠═╝
  ╩╚═ ╚═╝  ╚╝  ╩ ╚═╝ ╚╩╝   ╩═╝ ╚═╝ ╚═╝ ╩  ${N}
  ${D}One AI writes the code. Another reviews it. Until LGTM.${N}
EOF

step "CLIs on this machine"
found=()
for i in "${!ids[@]}"; do
  if p=$(command -v "${ids[i]}"); then
    v=$("${ids[i]}" --version </dev/null 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
    found[i]=1
    printf '  %s✓%s %-12s %s%s%s\n' "$G" "$N" "${names[i]}" "$D" "${v:+v$v  }$(short "$p")" "$N"
  else
    found[i]=0
    printf '  %s✗ %-12s %s%s\n' "$D" "${names[i]}" "${hints[i]}" "$N"
  fi
done
command -v jq >/dev/null || warn "jq is missing (brew install jq). Every reviewer except claude needs it."

# Workers: preselect installed CLIs. The Claude Code VS Code extension works without the
# claude CLI, so ~/.claude counts too. Gemini CLI only if it's installed and already set up.
sel=()
for i in "${!ids[@]}"; do
  sel[i]=${found[i]}
  if [ "${ids[i]}" = gemini ] && ! ours "${dests[i]}"; then sel[i]=0; fi
done
[ -d ~/.claude ] && sel[0]=1
if $tty; then
  step "Which CLIs should get the review loop?"
  items=()
  for i in "${!ids[@]}"; do
    note="${starts[i]}"; [ "${found[i]}" = 1 ] || note="not installed"
    items+=("$(printf '%-12s %s%s%s' "${names[i]}" "$D" "$note" "$N")")
  done
  cur=0; menu 1 "${items[@]}"
fi
worker_sel=("${sel[@]}")

# Default reviewers: installed reviewer CLIs (all five if none is installed). One or several.
revs=()
for i in 0 1 2 3 4; do if [ "${found[i]}" = 1 ]; then revs+=("$i"); fi; done
[ ${#revs[@]} -gt 0 ] || { warn "No reviewer CLI found. Install one before your first review."; revs=(0 1 2 3 4); }
current=$( [ -f "$cfg" ] && . "$cfg"; echo "${AI_REVIEWER:-}")
rsel=()
for j in "${!revs[@]}"; do rsel[j]=0; done
id_model=()
if [ -n "$current" ]; then
  IFS=',' read -r -a cur_names <<< "$current"
  for entry in "${cur_names[@]}"; do
    name="${entry%%:*}"
    model=""
    if [ "$name" != "$entry" ]; then model="${entry#*:}"; fi
    for j in "${!revs[@]}"; do
      if [ "${ids[${revs[j]}]}" = "$name" ]; then
        rsel[j]=1
        if [ -n "$model" ]; then id_model[${revs[j]}]="$model"; fi
      fi
    done
  done
fi
default_j=0
for j in "${!revs[@]}"; do if [ "${ids[${revs[j]}]}" = agy ]; then default_j=$j; fi; done
any=false
for j in "${!revs[@]}"; do [ "${rsel[j]}" = 1 ] && any=true; done
if ! $any; then rsel[default_j]=1; fi
if $tty; then
  step "Default reviewers"
  items=()
  for i in "${revs[@]}"; do items+=("$(printf '%-12s %s%s%s' "${names[i]}" "$D" "${ids[i]}" "$N")"); done
  sel=()
  for j in "${!revs[@]}"; do sel[j]=${rsel[j]}; done
  cur=0; menu 1 "${items[@]}"
  any=false
  for j in "${!revs[@]}"; do rsel[j]=${sel[j]:-0}; [ "${rsel[j]}" = 1 ] && any=true; done
  if ! $any; then
    warn "No reviewer selected; using ${ids[${revs[default_j]}]}."
    rsel[default_j]=1
  fi
  sel=("${worker_sel[@]}")
fi
reviewer=""
for j in "${!revs[@]}"; do
  if [ "${rsel[j]}" = 1 ]; then
    entry="${ids[${revs[j]}]}"
    model="${id_model[${revs[j]}]:-}"
    if [ -n "$model" ]; then entry="$entry:$model"; fi
    reviewer="${reviewer:+$reviewer,}$entry"
  fi
done

rounds=$( [ -f "$cfg" ] && . "$cfg"; echo "${AI_REVIEW_MAX_ROUNDS:-5}")
if $tty; then
  step "Max review rounds per task"
  while :; do
    read -rp "  Rounds ${D}[$rounds]${N} " r
    [ -z "$r" ] && break
    if [[ "$r" =~ ^[1-9][0-9]*$ ]]; then rounds=$r; break; fi
    warn "Enter a whole number, 1 or more."
  done
fi

step "Summary"
any=false
for i in "${!ids[@]}"; do
  if [ "${sel[i]}" = 1 ]; then any=true; printf '  %s●%s %-12s %s%s%s\n' "$G" "$N" "${names[i]}" "$D" "$(short "${dests[i]}")" "$N"; fi
done
$any || warn "No worker selected. Only ai-review will be installed."
printf '  Reviewer(s) %s%s%s · up to %s%s%s rounds\n' "$B" "$reviewer" "$N" "$B" "$rounds" "$N"
for i in "${!ids[@]}"; do
  if [ "${sel[i]}" = 1 ] && [ "${ids[i]}" = "$reviewer" ] && [ ${#revs[@]} -gt 1 ]; then
    warn "${names[i]} reviews its own work by default. Add reviewer=NAME or reviewer=NAME,NAME2 for more models."
  fi
done
ask "Install?" || { echo "  Nothing changed."; exit 0; }

step "Installing"
mkdir -p ~/.local/bin
ln -sfn "$here/bin/ai-review" ~/.local/bin/ai-review
ok "ai-review → ~/.local/bin"
for i in "${!ids[@]}"; do
  if [ "${sel[i]}" = 1 ]; then
    mkdir -p "$(dirname "${dests[i]}")"
    ln -sfn "$here/${srcs[i]}" "${dests[i]}"
    ok "${names[i]} → $(short "${dests[i]}")"
  elif ours "${dests[i]}"; then
    # Codex and Antigravity share one skill: keep the shared file if the other one still uses it.
    keep=false
    for j in "${!ids[@]}"; do if [ "${sel[j]}" = 1 ] && [ "${dests[j]}" = "${dests[i]}" ]; then keep=true; fi; done
    $keep || { rm "${dests[i]}"; ok "${names[i]} removed"; }
  fi
done
# Remove the legacy pi prompt symlink so it doesn't collide with the /review-loop extension command.
if ours "$pi_legacy_prompt"; then
  rm "$pi_legacy_prompt"
  ok "removed old $(short "$pi_legacy_prompt")"
fi
mkdir -p "$(dirname "$cfg")"
cat > "$cfg" <<EOF
# Written by review-loop's install.sh. Environment variables override these.
AI_REVIEWER=\${AI_REVIEWER:-$reviewer}
AI_REVIEW_MAX_ROUNDS=\${AI_REVIEW_MAX_ROUNDS:-$rounds}
EOF
ok "defaults → $(short "$cfg")"

if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
  rc=~/.bashrc; [[ "${SHELL:-}" == */zsh ]] && rc=~/.zshrc
  if $tty && ask "~/.local/bin isn't on your PATH. Add it to $(short "$rc")?"; then
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$rc"
    ok "PATH updated in $(short "$rc") (open a new terminal)"
  else
    warn "Add ~/.local/bin to your PATH so workers can run ai-review."
  fi
fi

if $any; then
  step "Ready"
  for i in "${!ids[@]}"; do
    if [ "${sel[i]}" = 1 ]; then printf '  %-12s %s%s add retry to the webhook handler%s\n' "${names[i]}" "$B" "${starts[i]}" "$N"; fi
  done
  printf '  %sWatch a review live: tail -f .git/ai-review.log%s\n' "$D" "$N"
fi
