#!/usr/bin/env bash
# The job summary for a git issue mirror --json result: what came in from
# each forge, what went out to it, and what failed.
# Usage: summary.sh <result.json> <exit code> <dry run: true or false> [<issue URL>]
set -euo pipefail

jq -r --arg code "$2" --arg dry "$3" --arg issue "${4:-}" '
  def row(cells): "| " + (cells | map(tostring | gsub("\\|"; "\\|")) | join(" | ")) + " |";
  def count(x): if (x | type) == "array" then x | length else x // 0 end;
  def failure: "- \(.target // .id)\(if .number then " #\(.number)" else "" end): \(.error)\(if .problem then ", \(.problem | ltrimstr(" "))" else "" end)";
  "### issuez-sync\(if $dry == "true" then " (dry run: nothing written)" else "" end)",
  "",
  (if $issue != "" then "Only \($issue), the event'"'"'s issue.", "" else empty end),
  (if $code == "0" then "Done."
   elif $code == "75" then "Stopped early; the next run goes on."
   else "Exit \($code)." end),
  "",
  "| Came in from | Imported | Changes | Older here, sent back | Linked | Transferred | Waiting for `mirror link` |",
  "|---|--:|--:|--:|--:|--:|--:|",
  (.pulled[] | row([.target, .imported, .applied, .kept_here, .linked, .transferred, .proposed])),
  "",
  "| \(if $dry == "true" then "Would send to" else "Sent to" end) | Created | Updated | Deleted | Failed | Stopped |",
  "|---|--:|--:|--:|--:|---|",
  (.pushed[] | row([.repository, .created, .updated, .deleted, count(.failures), (.problem // .stopped // "")])),
  (if (.held | length) > 0
   then "", "Held (more than `mirrors.maxDeletes`; `--confirm` lets them through):", "",
        (.held[] | "- \(.target) #\(.number): \(.what)")
   else empty end),
  ([(.failures // [])[]] + [.pushed[] | (.failures | if type == "array" then .[] else empty end)]
   | if length > 0 then "", "Failed:", "", (.[] | failure) else empty end),
  (if .problem then "", "Stopped: \(.problem)" elif .stopped then "", "Stopped: \(.stopped)" else empty end)
' "$1"
