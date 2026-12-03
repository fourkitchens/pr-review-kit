# Metrics

Each review records what it cost, how long it took and what it found. Your
reactions on the bot's comments show which comments help.

## Rate the bot's comments

React on each inline comment from the bot:

* 👍 when the comment helped: it found a real problem or saved you time.
* 👎 when it was wrong or not useful.

Reply when you have more to say, and resolve the thread when it is done.
Comments with 👎 show which rules in `docs/agents/pr-review/` need work.

## Each run

At the end of each review, the run records:

* repo, PR, reviewed commit, review mode (full or incremental)
* model, cost in USD, time, turns and tokens
* Blockers, Should fix and inline comments
* result: `clean`, `blocking`, `failed` or `cancelled`

Find it in two places:

* **The run's summary** in Actions: a "Review metrics" table.
* **An artifact** named `claude-review-metrics-pr<PR>-<run id>-<attempt>`,
  with one `metrics.json`. GitHub keeps it for 90 days.

With a Claude subscription token, the cost is what the same run would cost
with an API key; the plan doesn't charge it.

If a value is missing, it is `null`. Metrics never fail the review.

## Report

`scripts/metrics/review-report.sh` adds up the runs and the comment signals for
one repo and date range. It needs [GitHub CLI](https://cli.github.com/), logged
in with read access to the repo, and `jq`. It only reads.

From a clone of this repo:

```bash
scripts/metrics/review-report.sh --repo OWNER/REPO --since 2026-11-01 --until 2026-11-30
```

Without `--since`, it covers the last 30 days. Add `--json DIR` to save the raw
data as `runs.json` and `comments.json`. Run it with `--help` for all options.

The report has three parts:

* **Runs:** number of runs and PRs, results, total and average cost, average
  time, and findings. Then one line per PR.
* **Inline comments:** how many got 👍, 👎, a reply, a resolved thread, or a
  later change to the commented line. "Helped" means 👍, resolved or line
  changed, and no 👎. Then a list of the comments with 👎.
* **Summary comments:** 👍 and 👎 on the latest summary of each PR. Each new
  review deletes the last summary, so reactions on older ones are lost.

"Line changed later" means the line is no longer in the PR diff. Most of the
time the comment was fixed, but the line can also change for another reason.
