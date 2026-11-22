#!/usr/bin/env bash
# Look for tool/AI attribution in everything a contribution is about to publish.
#
#   scan-traces.sh [--base <ref>] [--text <file>]...
#
# Run it inside the contribution clone, on the contribution branch. It checks:
#   - the branch name
#   - author, committer and message of every commit not yet in the project
#   - lines added by the contribution (committed or not) and files it adds
#   - any --text files (PR description, issue text, review replies)
#
# Exit 0 = clean. Exit 1 = hits printed for review. Hits are leads, not
# verdicts: a project about speech codecs can say "opus" all day. Read each
# one in context and fix the ones that are attribution.

set -uo pipefail
export LC_ALL=C

base=""
texts=()
while [ $# -gt 0 ]; do
  case "$1" in
    --base) base="${2:-}"; shift 2 ;;
    --text) texts+=("${2:-}"); shift 2 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; exit 2 ;;
  esac
done

git rev-parse --git-dir >/dev/null 2>&1 || { echo "error: not inside a git repository" >&2; exit 2; }

if [ -z "$base" ]; then
  for candidate in upstream/HEAD upstream/main upstream/master origin/HEAD origin/main origin/master; do
    if git rev-parse --verify --quiet "$candidate" >/dev/null; then base="$candidate"; break; fi
  done
fi
[ -n "$base" ] || { echo "error: no base ref found; pass --base <ref>" >&2; exit 2; }
mb="$(git merge-base "$base" HEAD 2>/dev/null)" || { echo "error: no common history with $base" >&2; exit 2; }

B='(^|[^[:alnum:]_])'   # portable word boundaries
E='($|[^[:alnum:]_])'

# Prose (commit metadata, PR text): broad on purpose.
prose="claude|anthropic|chatgpt|openai|copilot|codex|gemini|aider|devin|cursor ?(ai|agent)|🤖"
prose="$prose|co-authored-by:|generated (with|by)|(written|created|authored|made|built) (with|by) (an? )?(ai|llm)"
prose="$prose|ai[- ](generated|assisted|written|authored|powered)|as an ai|language model|${B}llm${E}"
prose="$prose|${B}(opus|sonnet|haiku|fable|mythos|gpt-?[0-9o])${E}"

# Code (added lines): narrower, since code legitimately contains many of the words above.
code="claude|anthropic|chatgpt|copilot|🤖|generated (with|by) (an? )?(ai|llm|claude|chatgpt|copilot)"
code="$code|ai[- ](generated|assisted|written|authored)|as an ai|${B}(opus|sonnet|haiku|fable|mythos)[ -]?[0-9]"

files="(^|/)(\.claude/|\.cursor/|\.aider|\.codex/|CLAUDE\.md$|AGENTS\.md$|GEMINI\.md$|\.cursorrules$|copilot-instructions\.md$)"

hits=0
report() { hits=$((hits + 1)); printf '%s\n' "$1"; }

branch="$(git rev-parse --abbrev-ref HEAD)"
if printf '%s\n' "$branch" | grep -qiE "claude|codex|copilot|chatgpt|aider|devin|${B}(ai|llm|bot)${E}"; then
  report "[branch] $branch"
fi

while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  meta="$(git show -s --format='author: %an <%ae>%ncommitter: %cn <%ce>%n%B' "$sha")"
  found="$(printf '%s\n' "$meta" | grep -inE "$prose")"
  if [ -n "$found" ]; then
    while IFS= read -r line; do report "[commit ${sha:0:9}] $line"; done <<EOF
$found
EOF
  fi
done <<EOF
$(git rev-list "$mb..HEAD")
EOF

while IFS= read -r path; do
  [ -n "$path" ] || continue
  found="$(git diff -U0 "$mb" -- "$path" | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -iE "$code")"
  if [ -n "$found" ]; then
    while IFS= read -r line; do report "[diff $path] ${line:0:200}"; done <<EOF
$found
EOF
  fi
done <<EOF
$(git diff --name-only "$mb")
EOF

while IFS= read -r path; do
  [ -n "$path" ] || continue
  if printf '%s\n' "$path" | grep -qiE "$files"; then report "[file] $path (added by this contribution)"; fi
done <<EOF
$( { git diff --name-only --diff-filter=A "$mb"; git ls-files --others --exclude-standard; } | sort -u )
EOF

for text in ${texts[@]+"${texts[@]}"}; do
  if [ ! -f "$text" ]; then echo "error: no such file: $text" >&2; exit 2; fi
  found="$(grep -inE "$prose" "$text")"
  if [ -n "$found" ]; then
    while IFS= read -r line; do report "[text $text] ${line:0:200}"; done <<EOF
$found
EOF
  fi
done

untracked="$(git ls-files --others --exclude-standard)"
if [ -n "$untracked" ]; then
  echo "note: untracked files in the clone (build leftovers? they ship only if you add them):"
  printf '%s\n' "$untracked" | head -20 | sed 's/^/  /'
fi

if [ "$hits" -eq 0 ]; then
  echo "clean: nothing found in branch name, commits ($(git rev-list --count "$mb..HEAD")), added lines or text files (base: $base)"
  exit 0
fi
echo "---"
echo "$hits hit(s) to review (base: $base)"
exit 1
