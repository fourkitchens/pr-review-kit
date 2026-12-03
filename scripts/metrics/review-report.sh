#!/usr/bin/env bash
# Reports on the Claude review bot for one repo and date range:
#   1. Runs: cost, time and findings, added up from the metrics artifacts that
#      each review run uploads.
#   2. Comments: which of the bot's inline comments helped, from reactions,
#      replies, resolved threads and later changes to the commented lines.
#
# Needs: gh (logged in, with read access to the repo) and jq. Read-only.
# Usage: scripts/metrics/review-report.sh --help

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: review-report.sh [--repo OWNER/REPO] [--since YYYY-MM-DD] [--until YYYY-MM-DD]
                        [--bot LOGIN] [--only runs|comments] [--json DIR]

  --repo   Repo to report on. Default: the repo of the current folder.
  --since  First day, in UTC. Default: 30 days ago.
  --until  Last day, in UTC. Default: today.
  --bot    Login the bot comments as. Default: github-actions[bot].
  --only   Report only on runs or only on comments.
  --json   Also save the raw data as runs.json and comments.json in DIR.

Metrics artifacts are kept for 90 days, so runs older than that are gone.
EOF
}

REPO="" SINCE="" UNTIL="" BOT="github-actions[bot]" ONLY="" JSON_DIR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    --since) SINCE="$2"; shift 2 ;;
    --until) UNTIL="$2"; shift 2 ;;
    --bot) BOT="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --json) JSON_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

for cmd in gh jq unzip; do
  command -v "$cmd" > /dev/null || { echo "Needs $cmd." >&2; exit 1; }
done
if [ -z "$REPO" ]; then
  REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
fi
if [ -z "$SINCE" ]; then
  # GNU date, then BSD (macOS) date.
  SINCE=$(date -u -d '30 days ago' +%F 2>/dev/null || date -u -v-30d +%F)
fi
UNTIL=${UNTIL:-$(date -u +%F)}
for d in "$SINCE" "$UNTIL"; do
  [[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "Dates are YYYY-MM-DD: $d" >&2; exit 2; }
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# jq filter: true when .created_at falls in the date range.
IN_RANGE=".created_at[0:10] >= \"$SINCE\" and .created_at[0:10] <= \"$UNTIL\""

echo "# Claude review report: $REPO, $SINCE to $UNTIL"

report_runs() {
  echo
  echo "## Runs"
  echo
  gh api --paginate "repos/$REPO/actions/artifacts?per_page=100" \
    --jq ".artifacts[] | select((.name | startswith(\"claude-review-metrics-\")) and (.expired | not)
      and $IN_RANGE) | .id" > "$TMP/artifacts.txt"
  : > "$TMP/runs.jsonl"
  while read -r id; do
    [ -n "$id" ] || continue
    if gh api "repos/$REPO/actions/artifacts/$id/zip" > "$TMP/$id.zip" 2>/dev/null; then
      unzip -p "$TMP/$id.zip" metrics.json >> "$TMP/runs.jsonl" 2>/dev/null || true
      echo >> "$TMP/runs.jsonl"
    fi
  done < "$TMP/artifacts.txt"
  jq -s 'map(select(type == "object")) | sort_by(.date)' "$TMP/runs.jsonl" > "$TMP/runs.json"
  if [ -n "$JSON_DIR" ]; then cp "$TMP/runs.json" "$JSON_DIR/runs.json"; fi

  jq -r '
    def money: if . == null then "n/a" else "$" + ((. * 100 | round) / 100 | tostring) end;
    def mins: if . == null then "n/a" else "\((. / 6000 | round) / 10) min" end;
    def avg(f): (map(f | select(. != null))) as $v | if ($v | length) == 0 then null else ($v | add / length) end;
    def total(f): map(f // 0) | add;
    if length == 0 then "No metrics found. Runs before metrics were added, or older than 90 days, have none."
    else
      "| | |", "| --- | --- |",
      "| Runs | \(length) |",
      "| PRs reviewed | \(map(.pr) | unique | length) |",
      "| Results | \(group_by(.result) | map("\(.[0].result) \(length)") | join(", ")) |",
      "| Total cost | \(total(.cost_usd) | money) |",
      "| Cost per run (average) | \(avg(.cost_usd) | money) |",
      "| Time per run (average) | \(avg(.duration_ms) | mins) |",
      "| Turns per run (average) | \(avg(.num_turns) | if . == null then "n/a" else round end) |",
      "| Blockers (all runs) | \(total(.findings.blockers)) |",
      "| Should fix (all runs) | \(total(.findings.should_fix)) |",
      "| Inline comments (all runs) | \(total(.findings.inline_comments)) |",
      "| Models | \(map(.model // "unknown") | unique | join(", ")) |",
      "",
      "### Per PR",
      "",
      "| PR | Runs | Cost | Time | Last result | Last blockers / should fix |",
      "| --- | --- | --- | --- | --- | --- |",
      (group_by(.pr)[] | (last) as $l
        | "| #\($l.pr) | \(length) | \(total(.cost_usd) | money) | \(total(.duration_ms) | mins) | \($l.result) | \($l.findings.blockers // "n/a") / \($l.findings.should_fix // "n/a") |")
    end' "$TMP/runs.json"
}

report_comments() {
  echo
  echo "## Inline comments"
  echo
  # All review comments touched since the first day; replies come from people.
  gh api --paginate "repos/$REPO/pulls/comments?since=${SINCE}T00:00:00Z&per_page=100" \
    --jq '.[] | {id, in_reply_to_id, user: .user.login, created_at, path, line, html_url,
      pr: (.pull_request_url | split("/") | last | tonumber),
      up: .reactions["+1"], down: .reactions["-1"], body: (.body | gsub("\\s+"; " ") | .[0:100])}' \
    > "$TMP/all-comments.jsonl"
  jq -s --arg bot "$BOT" "
    (map(select(.in_reply_to_id != null and .user != \$bot)) | group_by(.in_reply_to_id)
      | map({key: (.[0].in_reply_to_id | tostring), value: length}) | from_entries) as \$replies
    | map(select(.user == \$bot and .in_reply_to_id == null and $IN_RANGE)
      | . + {replies: (\$replies[.id | tostring] // 0), line_changed: (.line == null)})
  " "$TMP/all-comments.jsonl" > "$TMP/bot-comments.json"

  # Resolved threads come only from GraphQL, one call per PR.
  echo '{}' > "$TMP/resolved.json"
  for pr in $(jq -r 'map(.pr) | unique | .[]' "$TMP/bot-comments.json"); do
    # shellcheck disable=SC2016 # $owner, $name and $pr are GraphQL variables.
    gh api graphql -f owner="${REPO%%/*}" -f name="${REPO#*/}" -F pr="$pr" -f query='
      query($owner: String!, $name: String!, $pr: Int!) {
        repository(owner: $owner, name: $name) { pullRequest(number: $pr) {
          reviewThreads(first: 100) { nodes { isResolved comments(first: 1) { nodes { databaseId } } } }
        } }
      }' --jq '.data.repository.pullRequest.reviewThreads.nodes
        | map({key: (.comments.nodes[0].databaseId | tostring), value: .isResolved}) | from_entries' \
      > "$TMP/threads.json" 2>/dev/null || echo '{}' > "$TMP/threads.json"
    jq -s 'add' "$TMP/resolved.json" "$TMP/threads.json" > "$TMP/merged.json"
    mv "$TMP/merged.json" "$TMP/resolved.json"
  done
  jq --slurpfile resolved "$TMP/resolved.json" \
    'map(. + {resolved: ($resolved[0][.id | tostring] // false)})' \
    "$TMP/bot-comments.json" > "$TMP/comments.json"
  if [ -n "$JSON_DIR" ]; then cp "$TMP/comments.json" "$JSON_DIR/comments.json"; fi

  jq -r '
    def pct($n): if $n == 0 then "0%" else "\(. * 100 / $n | round)%" end;
    length as $n
    | if $n == 0 then "No inline comments from the bot in this range."
    else
      ([.[] | select(.up > 0 or .resolved or .line_changed) | select(.down == 0)] | length) as $helped
      | ([.[] | select(.down > 0)] | length) as $down
      | ([.[] | select(.up == 0 and .down == 0 and .replies == 0 and (.resolved | not) and (.line_changed | not))] | length) as $none
      | "\($n) comments on \(map(.pr) | unique | length) PRs.",
      "",
      "| Signal | Comments | Share |",
      "| --- | --- | --- |",
      "| 👍 | \([.[] | select(.up > 0)] | length) | \([.[] | select(.up > 0)] | length | pct($n)) |",
      "| 👎 | \($down) | \($down | pct($n)) |",
      "| Reply from a person | \([.[] | select(.replies > 0)] | length) | \([.[] | select(.replies > 0)] | length | pct($n)) |",
      "| Thread resolved | \([.[] | select(.resolved)] | length) | \([.[] | select(.resolved)] | length | pct($n)) |",
      "| Line changed later | \([.[] | select(.line_changed)] | length) | \([.[] | select(.line_changed)] | length | pct($n)) |",
      "| **Helped** (👍, resolved or line changed, and no 👎) | \($helped) | \($helped | pct($n)) |",
      "| No signal | \($none) | \($none | pct($n)) |",
      "",
      "\"Line changed later\" means the line is no longer in the PR diff. It often",
      "means the comment was fixed, but the line may have changed for another reason.",
      (if $down > 0 then
        "", "### Comments with 👎", "",
        "Use these to fix the rules in docs/agents/pr-review/.", "",
        (.[] | select(.down > 0) | "- [#\(.pr) \(.path):\(.line // "outdated")](\(.html_url)): \(.body)")
      else empty end)
    end' "$TMP/comments.json"

  # The summary comment: only the latest per PR is kept, so its reactions are
  # for the latest review only.
  gh api --paginate "repos/$REPO/issues/comments?since=${SINCE}T00:00:00Z&per_page=100" \
    --jq ".[] | select((.body | startswith(\"<!-- claude-review \")) and $IN_RANGE)
      | {up: .reactions[\"+1\"], down: .reactions[\"-1\"]}" > "$TMP/summaries.jsonl"
  jq -rs 'if length == 0 then empty else
    "", "## Summary comments", "",
    "Latest summary comments: \(length). 👍 \(map(.up) | add), 👎 \(map(.down) | add)."
    end' "$TMP/summaries.jsonl"
}

if [ -n "$JSON_DIR" ]; then mkdir -p "$JSON_DIR"; fi
if [ "$ONLY" != comments ]; then report_runs; fi
if [ "$ONLY" != runs ]; then report_comments; fi
