# contrib

A skill for Claude Code (and other agents that read `SKILL.md`) that handles a contribution to someone else's GitHub repository from start to finish. You give it a link, it does the rest: fork, clone, read the project's rules, pick or implement a change, and open the pull request under your own identity.

```
/contrib https://github.com/owner/project
```

```
contribua nesse repo: https://github.com/owner/project — só correção de bug, e não abre o PR sem me mostrar antes
```

## What it does

1. **Sets up a tidy workspace.** Every project is cloned to `C:/Projects/Contrib/<owner>/<repo>`, with `origin` pointing at your fork and `upstream` at the project (fetch-only). Running it again later reuses the same clone. Projects that are archived or closed to outside pull requests are caught here, before anything is forked.
2. **Reads the rules first.** CONTRIBUTING, code of conduct, PR and issue templates, agent instruction files, CI workflows and the recent history, so the change follows the project's conventions rather than the agent's habits.
3. **Chooses the contribution**, if you didn't name one: an unclaimed issue, a reproducible bug, a missing test, documentation that contradicts the code. One focused change per run, and nothing that reads as spam.
4. **Does the work**, runs what CI runs, and commits in the project's own message format.
5. **Opens the PR** with a short description written for the maintainers, following the project's template.
6. **Reports back** with the link, what it followed, what it ran, and anything that needs you (a CLA, a maintainer's question).

It also picks up existing contributions: review feedback, failing CI, syncing the fork.

## Attribution

Contributions go out under your git and `gh` identity with no mention of AI or of any tool: no `Co-Authored-By` trailers, no "Generated with" footers, no tool-flavoured branch names. A bundled scanner checks the branch, commits, added lines and PR text before anything is pushed.

Two limits are built in:

- **If a project asks contributors to disclose AI assistance, the skill discloses**, in the form the project asks for and no more than that.
- **If a project does not accept AI-assisted contributions, the skill stops** and tells you instead of contributing.

It also won't answer for you if a maintainer asks directly whether AI was used. That question comes back to you.

## Install

With the [skills CLI](https://skills.sh):

```bash
npx skills add marquezinii/contrib-skill -g
```

Or by hand:

```bash
git clone https://github.com/marquezinii/contrib-skill ~/.claude/skills/contrib
```

## Requirements

- `git`
- [GitHub CLI](https://cli.github.com) logged in (`gh auth login`)
- `bash` (Git Bash on Windows is fine)

## Configuration

The workspace root defaults to `C:/Projects/Contrib` on Windows and `~/Projects/Contrib` elsewhere. Set `CONTRIB_HOME` to use another folder:

```bash
export CONTRIB_HOME="$HOME/code/contrib"
```

## Scripts

Both work on their own, outside the skill.

| Script | Purpose |
| --- | --- |
| `scripts/setup-repo.sh <url\|owner/repo> [--dry-run]` | Fork if needed, clone into the workspace layout, wire up the remotes. Idempotent. Exit 3 when the project takes no pull requests from outsiders. |
| `scripts/scan-traces.sh [--base <ref>] [--text <file>]...` | Scan the current branch, its commits, added lines and given text files for tool attribution. Exit 0 when clean. |

## License

MIT
