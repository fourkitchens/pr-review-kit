# Setup

Adds the review bot to a Drupal project. Most of the time goes into writing the
project's rules (step 2).

You need admin access to the project's GitHub repo and the
[GitHub CLI](https://cli.github.com/) logged in.

## 1. Install

From your project's root, run:

```bash
composer config repositories.pr-review-kit vcs https://github.com/fourkitchens/pr-review-kit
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

## 3. Check the secrets

The bot needs one Claude secret. Pick one:

* `ANTHROPIC_API_KEY`: an API key from Claude Console. Usage is billed to
  that Console account.
* `CLAUDE_CODE_OAUTH_TOKEN`: a token from a Claude Pro or Max plan. Run
  `claude setup-token` with the plan's account and save the token. Reviews
  use that plan's usage limits. Use a shared team account, not a personal
  one, so the bot keeps working if someone leaves.

Set only one of them. The Claude secret and `PRODUCTIVE_API_TOKEN` are set once
on the GitHub organization. Check that this repo can use them:

```bash
gh api 'repos/{owner}/{repo}/actions/organization-secrets' --jq '.secrets[].name'
```

A repo secret with the same name works too (`gh secret list`). If one is
missing, ask a GitHub org owner to give this repo access (organization →
Settings → Secrets and variables → Actions). Without the Productive token, the
bot reviews against the PR description.

## 4. Create the label and test

```bash
gh label create "claude review" --color 6f42c1 --description "Runs a Claude review of the PR" --force
```

Commit, push and open a PR, then add the `claude review` label. After about
3–6 minutes the PR gets a "Claude review" comment, a "Claude review" status and
a `claude: blocking` or `claude: clean` label, and the `claude review` label is
removed.
Merge the PR, and the label works on any PR.

## 5. Check the preview site (optional)

For projects where each PR gets a Pantheon multidev. In
`.github/workflows/claude-review.yml`, uncomment the `with:` block and fill it in:

* `preview-url`: the PR's multidev, with `{pr}` for the PR number.
* `base-url`: the site to compare with, usually live.
* `preview-ready-status`: the commit status or check that turns green when the
  multidev has the PR's latest commit.
* `test-steps: true`: to have the bot follow the PR's testing steps in a
  browser. The browser opens only the preview; add the sites its pages load
  scripts or fonts from in `preview-asset-origins`.

To also check pages that need a login:

* `pantheon-env`: the multidev's Pantheon site and environment, like
  `<site>.pr-{pr}`.
* `login-uid`: the Drupal user the bot logs in as. Use a test account without
  admin rights.
* Two secrets from one shared team account in Pantheon. Create the SSH key
  once, add `claude-review.pub` to that account (Personal Settings → SSH
  Keys), then save both:

  ```bash
  ssh-keygen -t ed25519 -N '' -C claude-review -f claude-review
  gh secret set TERMINUS_TOKEN                      # Personal Settings → Machine Tokens
  gh secret set PANTHEON_SSH_KEY < claude-review    # the private key
  rm claude-review claude-review.pub
  ```

If the project's workflow was copied before this step existed, also add the
`TERMINUS_TOKEN` and `PANTHEON_SSH_KEY` lines to its `secrets:` block, as in
[the template](../templates/workflow/claude-review.yml).

Commit, then add the `claude review` label to a PR again to test it.
