# Setup

Adds the review bot to a Drupal project. Most of the time goes into writing the
project's rules (step 2).

You need admin access to the project's GitHub repo and the
[GitHub CLI](https://cli.github.com/) logged in.

## 1. Install

From your project's root, run:

```bash
composer config --json --merge extra.drupal-scaffold.allowed-packages '["fourkitchens/pr-review-kit"]'
composer require --dev fourkitchens/pr-review-kit:^1
```

This adds `.github/workflows/claude-review.yml`, the rule files in
`docs/agents/pr-review/`, and the `project-review-rules` skill in
`.claude/skills/`. Workflow and rule files that already exist are never
overwritten. The skill belongs to the kit, so `composer update` keeps it
current.

## 2. Write the project's rules

The review uses two sets of rules:

* **Shared rules**, in this repo's [`rules/shared.md`](../rules/shared.md):
  evidence, severity, and checks for every project (secrets, debug code,
  escaping, lock files). They reach every project on its next review. Change
  them here, not in a project.
* **Project rules**, in the project's `docs/agents/pr-review/`. The project
  owns them. Where they disagree with the shared rules, they win.

The review is only as good as the project rules. Good rules are:

* **Short.** 6–10 items per file. Long lists get skimmed, by people and by the bot.
* **Specific to the project.** "Write clean code" adds nothing. "Logic goes in the
  `<project>_*` module that owns the topic" does.
* **Yes or no.** Each item is a question you can answer by looking at the diff.
* **A bold name and one line.** `- **Cache metadata.** Entities loaded in preprocess add their cache tags.`
* **Linked, not copied.** If the project already has a longer doc, link to it.

The bot also reads the project's `AGENTS.md` and its workflow facts. If the
project doesn't have them yet, run the `drupal-setup-agents` skill from
[ai-cookbook](https://github.com/fourkitchens/ai-cookbook) first.

**a. Draft them with the skill.** Open Claude Code in your project's root and
run `/project-review-rules`. It reads the project's stack, linters, CI,
`CLAUDE.md`, README and docs, and, if the project has enough merged PRs, the
comments reviewers repeat. Then it fills in `docs/agents/pr-review/` and, when
it finds repeat comments, `docs/agents/review-pitfalls.md`. Run it again later
to update the rules when the project changes.

Not using Composer? Copy [`skills/project-review-rules/`](../skills/project-review-rules/)
to the project's `.claude/skills/`.

**b. Review the drafts.** Claude drafts, a person decides. In each file, delete
anything generic or wrong, keep an item only if it has happened in this project,
and check that the `<!-- Template ... -->` comment at the top is gone.

## 3. Add the secrets

From your project's root, run these. Each one asks for the value.

```bash
gh secret set ANTHROPIC_API_KEY      # Claude Console → Settings → API keys
gh secret set PRODUCTIVE_API_TOKEN   # Productive → Settings → API integrations (optional)
```

Skip any secret the GitHub organization already has. Without the Productive
token, the bot reviews against the PR description instead of the task.

To test with a personal Claude Pro or Max plan instead of an API key, run
`claude setup-token` and save the token with `gh secret set CLAUDE_CODE_OAUTH_TOKEN`.

## 4. Create the label and test

```bash
gh label create "claude review" --color 6f42c1 --description "Runs a Claude review of the PR" --force
```

Commit, push and open a PR, then add the `claude review` label. After about
3–6 minutes the PR gets a "Claude review" comment, a "Claude review" status and
a `claude: blocking` or `claude: clean` label, and the `claude review` label is
removed.
Merge the PR, and the label works on any PR.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `composer require` adds no files | The package isn't allowed (step 1). Add it, then run `composer drupal:scaffold`. |
| No run in Actions | The label isn't exactly `claude review`, or Actions is off. |
| The review step fails | A missing or expired secret (step 3). |
| The review says "A.C. not found" | The run's summary in Actions says why: no task link or task in the branch name (see [Usage](USAGE.md)), a task code that matches more than one task, or no Productive token. |
| No "Claude review" status on the PR | The project's workflow doesn't grant `statuses: write`. Add it as in [the template](../templates/workflow/claude-review.yml). |

## Updates

Changes to the review and the shared rules reach every project on its next run.
The files in `docs/agents/pr-review/` belong to the project, and
`composer update` never overwrites them.

Projects set up before the shared rules existed need no change. If their
workflow doesn't grant `actions: read`, the review runs with the project's
rules only and the run shows a warning.
