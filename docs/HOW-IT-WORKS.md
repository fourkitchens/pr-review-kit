# How It Works

## What it is

The bot is Claude running inside GitHub Actions. You add the `claude review` label to a PR, and it reviews the code against the task, the project rules and the preview site. It posts one summary comment and marks the PR as blocking or clean. It does not approve or merge anything.

## The flow

```mermaid
flowchart TD
    A["1. Label added<br/>A person adds the claude review label to the PR."]
    B["2. GitHub Actions starts<br/>claude-review.yml in the project calls review.yml@v1 in the kit."]
    C["3. Context gathered<br/>The PR diff, the Productive task, the shared rules from the kit<br/>and the project rules from docs/agents/pr-review/."]
    D["4. Preview check (optional)<br/>Waits for the multidev and logs in with Terminus,<br/>then Playwright and axe check the pages and the test steps."]
    E["5. Claude reviews<br/>Compares the diff with the task and the rules.<br/>Keeps only findings it can back with evidence."]
    F["6. Results posted<br/>One summary comment, a Claude review status, a blocking or clean<br/>label, and a metrics artifact."]
    A --> B --> C --> D --> E --> F
    F -. "fix, label again" .-> A
    classDef optional stroke-dasharray: 5 4
    class D optional
```

A second label after fixes reviews only the new commits. The dashed step runs only when the project sets a preview site.

## Architecture

```mermaid
flowchart TB
    subgraph project["Project repo"]
        PW["claude-review.yml<br/>Calls the kit's review.yml@v1."]
        PR["docs/agents/pr-review/<br/>Project rules, from the cookbook skill."]
        PF["AGENTS.md + review-pitfalls.md<br/>Project facts and repeat mistakes."]
    end
    subgraph kit["pr-review-kit repo"]
        KW["review.yml<br/>The real workflow: every review step."]
        KR["rules/shared.md<br/>Rules for every project."]
        KS["scripts/<br/>Preview check, drush login, metrics."]
        KT["templates/<br/>Copied into projects by Composer."]
    end
    PW -- "calls @v1" --> KW
    KT -- "Composer copies" --> project
    project -- "rules read" --> R
    kit -- "runs" --> R
    R["GitHub Actions runner<br/>Runs review.yml with the PR, the org secrets and both rule sets."]
    R --> S1["Claude<br/>Writes the findings"]
    R --> S2["Productive<br/>Gives the task"]
    R --> S3["Pantheon<br/>Preview site + login"]
    R --> S4["GitHub PR<br/>Gets the results"]
```

A fix in the kit reaches every project at once, when the `v1` tag moves. Projects only own their rules.

## What each platform does

| Platform | What it does |
| --- | --- |
| GitHub | Holds the code. The label starts the run. Actions runs the review. The bot writes the comment, status and label here. |
| Claude (Anthropic) | Reads the diff and the rules, and writes the findings. |
| Productive | Gives the task: title, description and acceptance criteria. Optional. |
| Pantheon | Hosts the multidev preview. Terminus logs the bot in as one set user. Optional. |
| Playwright + axe | Opens the preview, checks pages for errors and accessibility, and follows test steps. Optional. |
| Composer | Installs the kit's templates into the project from the GitHub repo. |
| Crew + ai-cookbook | Installs the `pr-review-rules` skill, which writes the project's rules. |

## Keys and secrets

Set them once as GitHub organization secrets, shared with each project repo. Never put them in code.

| Secret | Comes from | Needed? | Used for |
| --- | --- | --- | --- |
| `ANTHROPIC_API_KEY` | Anthropic console | Yes (or the next one) | Runs Claude |
| `CLAUDE_CODE_OAUTH_TOKEN` | A Claude Pro or Max plan of a shared team account (`claude setup-token`) | Instead of the API key | Runs Claude |
| `PRODUCTIVE_API_TOKEN` | Productive settings | No | Reads the task |
| `TERMINUS_TOKEN` | Pantheon dashboard | No | Logs in to the multidev |
| `PANTHEON_SSH_KEY` | A key added to Pantheon | No | Runs drush on the multidev |

Set only one of the two Claude secrets. A repo secret with the same name as an org secret works too, and the repo one wins. Check which org secrets a project gets with `gh api 'repos/{owner}/{repo}/actions/organization-secrets' --jq '.secrets[].name'`.

## Processes

**Set up a project (once)**

1. `composer config repositories.pr-review-kit vcs https://github.com/fourkitchens/pr-review-kit`, then `composer require --dev fourkitchens/pr-review-kit:^1`. This copies the workflow and rule templates.
2. `crew install pr-review-rules`, then ask Claude to write the rules. Review them and commit `docs/agents/pr-review/`.
3. Check the org secrets reach the repo.
4. Optional: set `preview-url`, `pantheon-env`, `login-uid` and `test-steps` in `.github/workflows/claude-review.yml`.

**Run a review**

1. Put the Productive task link in the PR body, or the task ID or code at the start of the branch name.
2. Add the `claude review` label.
3. Wait 3 to 6 minutes, plus the preview wait. Read the summary comment.
4. After fixes, add the label again. It reviews only what changed.

**Update rules**

- Shared rules: edit `rules/shared.md` in the kit and release.
- Project rules: edit `docs/agents/pr-review/` in the project, or run the skill again.

**Release a new version**

1. Merge to `main`.
2. `gh release create v1.x.y`.
3. Move the `v1` tag to it. Projects pick it up on the next run.

**See metrics**

Each run saves cost, time and findings as an artifact for 90 days. Run `scripts/metrics/review-report.sh` to sum them.

## Safety limits

- The bot can comment and label. It cannot approve, merge or push.
- Drush runs only on a multidev. It refuses `live`, `test` and `dev`.
- It logs in only as the `login-uid` you set. No default user.
- The browser can open only the preview site and the origins in `preview-asset-origins`.
- The login session is deleted when the run ends.
- Each run stops after 40 minutes. A review costs about $0.30 to $2.50.

## When something fails

| You see | Do this |
| --- | --- |
| No run after adding the label | Check the label name and that the workflow file is on the base branch. |
| Run fails at the start | A secret is missing. Check the org secrets. |
| "No Productive task" | Add the task link to the PR body. If the task code matches more than one task, use the link. |
| Preview skipped | The preview was not ready in 15 minutes, or `login-uid` is empty. |
| Shared rules not loaded | The workflow needs the `actions: read` permission. |
| Wrong or noisy findings | Fix the project rules in `docs/agents/pr-review/`. |
