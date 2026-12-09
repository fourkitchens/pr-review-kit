# Usage

## Running a review

1. Link the PR to its Productive task (see below).
2. Add the `claude review` label.
3. After a few minutes, read the summary comment and the inline comments,
   starting with "Blocker".
4. After pushing fixes, add the label again. The bot reviews only what changed,
   says which earlier findings are fixed, and posts a new summary that replaces
   the last one.

## Reading the result

* **Summary comment:** one per PR. Each review posts a new one at the bottom of
  the PR and deletes the last one. Its first line says which commit was
  reviewed.
* **Status:** "Claude review" on the reviewed commit, red when there are
  Blockers and green when there are none. A new push clears it until the next
  review.
* **Preview site:** when the project checks its preview site ([Setup](SETUP.md) step 5),
  the summary lists what's new on each page the bot opened, and links the
  screenshots and full report.
* **Label:** `claude: blocking` or `claude: clean`, from the latest review.
  While a review runs, the label stays and the status says "Review in
  progress". The label changes only when the result changes.

The bot supports the reviewer; a person still reviews and approves the PR.

## Rating the comments

React on each inline comment from the bot: 👍 when it helped, 👎 when it was
wrong. They show which rules need work ([Metrics](METRICS.md)).

## Linking the Productive task

The bot looks first for a task link in the PR description, long
(`https://app.productive.io/59815-four-kitchens/projects/<project id>/tasks/task/<task id>`)
or short (`https://app.productive.io/59815-four-kitchens/tasks/<task id>`).
Without one, it reads the branch name. Start any part of it with:

* the task ID, the long number at the end of the task's URL:
  `feature/21323404-login-fix`
* or the task code shown in Productive, in any case: `feature/PROJ-123-login-fix`

This is the same branch name
[productive-sync](https://github.com/fourkitchens/productive-sync) uses, so one
name works for both.

Some task codes belong to more than one task. When that happens the bot doesn't
guess: link the task in the PR description. The run's summary in Actions shows
which task the bot used.

## Keeping the rules current

When a review catches the same problem twice, add one line to
`docs/agents/review-pitfalls.md` with the PR number (create the file if needed).
The rules in `docs/agents/pr-review/` belong to the project; change them as the
project changes. The `pr-review-rules` skill from ai-cookbook can update them
from the project's current code, tooling and PR comments.

A rule that every project needs goes in this repo's
[`rules/shared.md`](../rules/shared.md) instead.

## What the bot does

1. Reads the Productive task, or the PR description if there is no task.
2. Reads the diff, the shared rules, the project's rules and `AGENTS.md`.
3. Checks each acceptance criterion and flags changes the ticket didn't ask for.
4. Checks the preview site, if the project turned it on (see below).
5. Posts inline comments and one summary, sets the status and label, and
   removes the `claude review` label.

A later review covers only what changed since the last one, unless the branch
was force-pushed.

## The preview site check

* The bot waits up to 15 minutes for the multidev to have the PR's latest
  commit, then opens the pages the PR changes and compares them with the base
  site: errors, failed requests, accessibility issues and screenshots. It
  reports only what the base site doesn't have.
* With Terminus access, it logs in with `drush user:login` as `login-uid` to
  check pages like edit forms, and ends that session at the end.
  The token and SSH key are removed before the review runs.
* It follows the PR's testing steps in a browser and marks each one passed,
  failed or not run. Write the steps so someone new could follow them: the
  page, what to do, and what you should see.
* It only works on multidevs. Its browser opens only the preview and
  `preview-asset-origins`.

## Cost and privacy

* About $0.30–2.50 per review with an API key; included in the plan with a
  Claude subscription.
* The diff and the files the bot reads are sent to Anthropic. With a company
  API key, they aren't used for training.
* The bot can only read the repo, comment on the PR, set its status and labels.
  With `test-steps`, it can also create and change content on the multidev.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `composer require` adds no files | The package isn't allowed ([Setup](SETUP.md) step 1). Add it, then run `composer drupal:scaffold`. |
| No run in Actions | The label isn't exactly `claude review`, or Actions is off. |
| The review step fails | A missing or expired secret ([Setup](SETUP.md) step 3). |
| The review says "A.C. not found" | The run's summary in Actions says why: no task link or task in the branch name (see above), a task code that matches more than one task, or no Productive token. |
| The summary says the preview wasn't checked | It says why: usually the deploy wasn't green after 15 minutes. Add the label again once it is. |
| The summary says pages that need a login weren't checked | It says why: no `login-uid`, no `TERMINUS_TOKEN` or `PANTHEON_SSH_KEY` secret, the SSH key isn't on the Pantheon account, or Drush couldn't reach the environment. The run's "Log in to the preview" step has the details. |
| No "Claude review" status on the PR | The project's workflow doesn't grant `statuses: write`. Add it as in [the template](../templates/workflow/claude-review.yml). |

## Updates

Changes to the review and the shared rules reach every project on its next run. The files in
`docs/agents/pr-review/` belong to the project, and `composer update` never
overwrites them.
