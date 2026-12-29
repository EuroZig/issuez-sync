# A `git issue sync --json` result, as $out says: "changed" (true when the
# mirrors brought or sent something; not the git remote's merge, which in
# CI's fresh clone creates every issue each run), "problems"
# (one line each, for ::error::) or "summary" (the job summary's Markdown;
# also takes $code, the exit status, $dry and $issue).

def why: if .problem then ": \(.problem | ltrimstr(" "))" else "" end;
def num: if .number then " #\(.number)" else "" end;
def problems:
  (.failures[]? | "\(.target)\(num): \(.error)\(why)"),
  (.pushed[]? | .repository as $r | .failures[]? | "\($r) \(.id // "")\(num): \(.error)\(why)"),
  (.pushed[]? | select(.stopped) | "\(.repository): stopped: \(.stopped)\(why)"),
  (.held[]? | "\(.target) #\(.number): \(.what), held by mirrors.maxDeletes (--confirm lets it through)"),
  (select(.stopped) | "stopped: \(.stopped)\(why)");
def row(cells): "| " + (cells | map(tostring | gsub("\\|"; "\\|")) | join(" | ")) + " |";

if $out == "changed" then
  [(.pulled[]? | .imported, .applied, .kept_here, .linked, .transferred),
   (.pushed[]? | .writes)]
  | add // 0 | . > 0
elif $out == "problems" then
  problems
else
  "### issuez-sync\(if $dry == "true" then " (dry run: nothing written)" else "" end)",
  "",
  (if $issue != "" then "Only \($issue), the event's issue.", "" else empty end),
  (if (.current // 0) > 0 then "The mirror had seen it as the event shows it: nothing read.", ""
   else empty end),
  (if $code == "0" then "Done."
   elif $code == "75" then "Stopped early; the next run goes on."
   elif $code == "3" then "Done, but a forge refused some items; the next run sends them again."
   else "Exit \($code)." end),
  "",
  "| Came in from | Imported | Changes | Older here, sent back | Linked | Transferred | Waiting for `mirror link` |",
  "|---|--:|--:|--:|--:|--:|--:|",
  (.pulled[]? | row([.target, .imported, .applied, .kept_here, .linked, .transferred, .proposed])),
  "",
  "| \(if $dry == "true" then "Would send to" else "Sent to" end) | Created | Updated | Deleted | Failed |",
  "|---|--:|--:|--:|--:|",
  (.pushed[]? | row([.repository, .created, .updated, .deleted, (.failures | length)])),
  ([problems] | if length > 0 then "", "Problems:", "", (.[] | "- " + .) else empty end)
end
