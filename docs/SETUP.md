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

This adds `.github/workflows/claude-review.yml` and the rule files in
`docs/agents/pr-review/`. Files that already exist are never overwritten.

## 2. Write the project's rules

The bot reads two sets of rules: [`rules/shared.md`](../rules/shared.md) in
this repo, for every project, and the project's own in `docs/agents/pr-review/`.
The project's rules win when they disagree.

If the project has no `AGENTS.md` yet, run the `drupal-setup-agents` skill from
[ai-cookbook](https://github.com/fourkitchens/ai-cookbook) first. Then install
the `pr-review-rules` skill with [Crew](https://crew.logic.inc/) and ask your
agent to write the PR review rules:

```bash
crew tap add git@github.com:fourkitchens/ai-cookbook.git fourkitchens
crew install pr-review-rules
```

It fills in `docs/agents/pr-review/` from the project's code, tooling and past
review comments. Read the drafts before you commit them and remove anything
generic or wrong.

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
