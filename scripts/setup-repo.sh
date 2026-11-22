#!/usr/bin/env bash
# Prepare a tidy local workspace for contributing to a GitHub repository.
#
#   setup-repo.sh <github-url | owner/repo> [--dry-run]
#
# Layout:  $CONTRIB_HOME/<owner>/<repo>      (default C:/Projetos/Contrib)
# Remotes: origin   -> where you push (your fork, or the project itself if you
#                      already have write access)
#          upstream -> the project; fetch only, pushing is disabled
#
# Safe to run again: an existing workspace is refreshed, never re-cloned.
# Exit 3 means the project does not take pull requests from outsiders.

set -euo pipefail

die() { echo "error: $1" >&2; exit "${2:-1}"; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Everything runs inside main so bash parses the whole file before executing it.
main() {
  local input="" dry_run=0 arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run) dry_run=1 ;;
      -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
      -*) die "unknown option: $arg" ;;
      *) [ -z "$input" ] || die "expected a single repository"; input="$arg" ;;
    esac
  done
  [ -n "$input" ] || die "usage: setup-repo.sh <github-url | owner/repo> [--dry-run]"

  command -v git >/dev/null 2>&1 || die "git is not installed"
  command -v gh  >/dev/null 2>&1 || die "GitHub CLI (gh) is not installed"
  gh auth status >/dev/null 2>&1 || die "gh is not logged in; the user needs to run: gh auth login"

  # Accept full URLs (including /issues/12, /pull/3, /tree/x), ssh remotes, or owner/repo.
  local slug="$input" owner rest repo
  slug="${slug#git@github.com:}"
  slug="${slug#ssh://git@github.com/}"
  slug="${slug#https://}"
  slug="${slug#http://}"
  slug="${slug#www.}"
  slug="${slug#github.com/}"
  slug="${slug%%[?#]*}"
  owner="${slug%%/*}"
  rest="${slug#*/}"
  repo="${rest%%/*}"
  repo="${repo%.git}"
  [ -n "$owner" ] && [ -n "$repo" ] && [ "$owner" != "$slug" ] \
    || die "could not read owner/repo from '$input'"

  # Canonical casing and basic facts, straight from GitHub.
  local info full archived can_push default_branch is_fork parent pr_creation has_prs last_push
  info="$(gh api "repos/$owner/$repo" --jq '[
      .full_name,
      (.archived | tostring),
      ((.permissions.push // false) | tostring),
      (.default_branch // ""),
      (.fork | tostring),
      (.parent.full_name // ""),
      (.pull_request_creation_policy // "all"),
      ((.has_pull_requests // true) | tostring),
      ((.pushed_at // "") | .[0:10])
    ] | join("|")' 2>/dev/null)" \
    || die "cannot access $owner/$repo (wrong name, private, or no access)"

  IFS='|' read -r full archived can_push default_branch is_fork parent pr_creation has_prs last_push <<EOF
$info
EOF
  owner="${full%%/*}"
  repo="${full#*/}"

  [ "$archived" = "true" ] && die "$full is archived (read-only); it does not accept contributions"
  [ -n "$default_branch" ] || die "$full has no default branch (empty repository?)"
  if [ "$is_fork" = "true" ] && [ -n "$parent" ]; then
    echo "note: $full is itself a fork of $parent; contributions usually belong in $parent" >&2
  fi

  local default_home base dest on_windows=0
  case "$(uname -s 2>/dev/null || echo unknown)" in
    MINGW*|MSYS*|CYGWIN*) on_windows=1; default_home="C:/Projetos/Contrib" ;;
    *) default_home="$HOME/Projetos/Contrib" ;;
  esac
  base="${CONTRIB_HOME:-$default_home}"
  dest="$base/$owner/$repo"

  local me mode="fork"
  me="$(gh api user --jq .login)"
  if [ "$(lower "$me")" = "$(lower "$owner")" ] || [ "$can_push" = "true" ]; then
    mode="direct"
  fi

  if [ "$mode" = "fork" ]; then
    [ "$has_prs" = "true" ] || die "$full has pull requests turned off; issues are the only way in" 3
    [ "$pr_creation" = "all" ] || die "$full only accepts pull requests from collaborators (policy: $pr_creation) and $me is not one; issues are the only way in" 3
  fi

  local project_url="https://github.com/$full.git"

  summary() {
    echo "path=$dest"
    echo "project=$full"
    echo "origin=$1"
    echo "default_branch=$default_branch"
    echo "pr_creation=$pr_creation"
    echo "last_push=$last_push"
    echo "status=$2"
  }

  # Forks can be renamed, so match on the parent rather than on the name.
  find_fork() {
    local list candidate candidate_parent
    list="$(gh repo list "$me" --fork --limit 1000 --json nameWithOwner,parent \
      --jq '.[] | select(.parent != null) | [.nameWithOwner, (.parent.owner.login + "/" + .parent.name)] | join("|")')" || return 0
    while IFS='|' read -r candidate candidate_parent; do
      if [ -n "$candidate" ] && [ "$(lower "$candidate_parent")" = "$(lower "$full")" ]; then
        echo "$candidate"
        return 0
      fi
    done <<EOF
$list
EOF
  }

  finish_remotes() {
    if git -C "$dest" remote get-url upstream >/dev/null 2>&1; then
      git -C "$dest" remote set-url upstream "$project_url"
    else
      git -C "$dest" remote add upstream "$project_url"
    fi
    # The project is fetch-only: pushes always go through origin.
    git -C "$dest" remote set-url --push upstream DISABLED
    git -C "$dest" fetch --quiet --prune upstream
    git -C "$dest" remote set-head upstream "$default_branch" >/dev/null 2>&1 || true
    (cd "$dest" && gh repo set-default "$full" >/dev/null 2>&1) || true
  }

  describe_origin() {
    local url name
    url="$(git -C "$dest" remote get-url origin)"
    name="${url#https://github.com/}"
    name="${name#git@github.com:}"
    name="${name%.git}"
    if [ "$(lower "$name")" = "$(lower "$full")" ]; then echo "$name (direct access)"; else echo "$name (fork)"; fi
  }

  if [ -d "$dest/.git" ]; then
    if [ "$dry_run" -eq 1 ]; then
      summary "$(describe_origin)" "dry-run: would refresh the existing workspace"
      exit 0
    fi
    finish_remotes
    git -C "$dest" fetch --quiet --prune origin || true
    summary "$(describe_origin)" "existing (refreshed)"
    echo "branch=$(git -C "$dest" rev-parse --abbrev-ref HEAD)"
    [ -z "$(git -C "$dest" status --porcelain)" ] || echo "worktree=dirty (uncommitted changes present)"
    exit 0
  fi

  [ -e "$dest" ] && die "$dest exists but is not a git repository; move it out of the way first"

  # git on Windows cannot create a repository whose .git path nears 260
  # characters, and no setting fixes that after the fact.
  if [ "$on_windows" -eq 1 ] && [ "${#dest}" -gt 180 ]; then
    die "workspace path is ${#dest} characters, too deep for git on Windows (keep it under 180): $dest"
  fi

  local fork=""
  [ "$mode" = "fork" ] && fork="$(find_fork)"

  if [ "$dry_run" -eq 1 ]; then
    if [ "$mode" = "direct" ]; then
      summary "$full (direct access)" "dry-run: would clone"
    elif [ -n "$fork" ]; then
      summary "$fork (fork)" "dry-run: would clone the existing fork"
    else
      summary "$me/$repo (fork)" "dry-run: would create a fork and clone it"
    fi
    exit 0
  fi

  mkdir -p "$base/$owner"
  local clone_flags=()
  [ "$on_windows" -eq 1 ] && clone_flags=(-- -c core.longpaths=true)

  if [ "$mode" = "direct" ]; then
    gh repo clone "$full" "$dest" ${clone_flags[@]+"${clone_flags[@]}"} >&2 || die "could not clone $full"
    finish_remotes
    summary "$full (direct access)" "cloned"
    exit 0
  fi

  local attempts=1 i
  if [ -z "$fork" ]; then
    gh repo fork "$full" --clone=false >&2
    for i in 1 2 3 4 5 6 7 8 9 10; do
      fork="$(find_fork)"
      [ -n "$fork" ] && break
      sleep 3
    done
    [ -n "$fork" ] || die "the fork of $full did not show up under $me; check GitHub and retry"
    attempts=5   # a brand-new fork can take a moment before it is cloneable
  fi

  local cloned=0
  for i in $(seq 1 "$attempts"); do
    if gh repo clone "$fork" "$dest" ${clone_flags[@]+"${clone_flags[@]}"} >&2; then cloned=1; break; fi
    rm -rf "$dest"
    [ "$i" -lt "$attempts" ] && sleep 4
  done
  [ "$cloned" -eq 1 ] || die "could not clone $fork"

  finish_remotes
  summary "$fork (fork)" "cloned"
}

main "$@"
