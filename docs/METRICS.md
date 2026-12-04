# Metrics

Each review saves its cost, time, turns, tokens, findings and result. You find
them in the run's summary in Actions ("Review metrics") and in a
`claude-review-metrics-…` artifact, kept for 90 days.

## Report

```bash
scripts/metrics/review-report.sh --repo OWNER/REPO --since 2026-11-01
```

It needs `gh` (with read access to the repo's Actions), `jq` and `unzip`, and
only reads. It shows:

* **Runs:** cost, time and findings, in total and per PR.
* **Comments:** how many of the bot's inline comments got 👍, 👎, a reply, a
  resolved thread or a change to the commented line, and lists the ones with 👎.
* **Summary comments:** 👍 and 👎 on the latest summary of each PR.

Run it with `--help` for all options.
