#!/bin/sh
# Track gates. A project's TRACK.md lists the minimum deliverables per stage (templates/tracks/).
#   check  <project_dir>  one problem per line, exit 1 if any (the Stop hook blocks on these)
#   brief  <project_dir>  one line for the session briefing: stage, what is open now, what waits
#   status <project_dir>  "stage<US>stages<US>closed<US>total<US>delivery<US>delivered<US>baseline<US>baseline_delivery" for health.sh
#   items  <project_dir>  the map for the panel: S<US>n<US>name and I<US>stage<US>state<US>id<US>card<US>needs<US>deliverable
#   baseline <project_dir>  records the item count when the project opens (new-project runs it once)
#   decide <project_dir> <decision> <who>  appends one new decision line to DECISIONS.md (nothing else)
# delivery: N in the front matter is the stage that delivers the original request (default: the last stage).
# Item line: - [ ] id | deliverable | card: role | needs: a, b | evidence: path   ([x] done, [-] n/a + why:)
# target: and check: (front matter) are the hard number and the command that measures it (exit 0 = met, last
#   output line = the value, or "none (why)"). The owner approves both once (track.sh ok <p> check), which
#   freezes them; the owner's delivery OK (track.sh ok <p> delivery, or an owner item in the delivery stage)
#   runs the frozen check. verify <project_dir> runs it any time and keeps the result in .check-runs.
# "| owner: ok" marks an item that closes only with the owner's OK, recorded in <project>/.owner-ok by
#   track.sh ok <project_dir> <id> <the owner's words>   (the coordinator only; the hook asks the owner to approve it)
#   track.sh ok <project_dir> design:<piece> <words>: the owner's pick of a piece of design/SYSTEM.md (screens.sh piece
#   checks it is ready); the OK freezes the piece and its proposal. owned <project_dir>: design:<piece> TAB that sum
#   track.sh ok <project_dir> untrack <words>: the owner files came through git; takes them out of the index, keeps them
#   out (.gitignore) and rebuilds a missing .owner-items from the owner: ok items. It records no OK
# No TRACK.md: silent, exit 0 (old projects keep working).
. "$(dirname "$0")/lib.sh"

cmd=$1; dir=$2; [ -d "$dir" ] && dir=$(cd "$dir" && pwd)   # absolute: the guards find the project from it
t="$dir/TRACK.md"
# what is this computer's only (the owner's OKs and items, the check runs) lives in the project folder itself, also when
# dir is its copy in a git worktree (lib.sh cos_home); TRACK.md, STATE.md and the evidence are the worktree's
home=$(cos_home "$dir")
# decide <project_dir> <decision> <who>: append one new decision to DECISIONS.md (the handoff's way to record one).
# It only appends a fresh line that replaces nothing: a revocation or a replacement is a hand edit of DECISIONS.md,
# which the turn-end gate treats as a deliverable (specialists and reviewer). One line, at most 300 characters
if [ "$cmd" = decide ]; then
  f="$dir/DECISIONS.md"; x=${3:-}; who=${4:-}
  [ -f "$f" ] || { echo "decide: $f does not exist (copy templates/project/DECISIONS.md first)" >&2; exit 1; }
  nl='
'; cr=$(printf '\r')
  case "$x$who" in *'|'*|*"$nl"*|*"$cr"*) echo "decide: one line, without |" >&2; exit 1 ;; esac
  case $x in ''|revoked:*) echo "decide: write the decision itself; to revoke or replace one, edit DECISIONS.md (the turn then goes through the specialists)" >&2; exit 1 ;; esac
  [ ${#x} -le 300 ] && [ -n "$who" ] && [ ${#who} -le 60 ] || { echo "decide: the decision is at most 300 characters and who decided at most 60" >&2; exit 1; }
  # what the owner froze or dropped is recorded by the coordinator, the owner's session at the project's root
  case $(printf '%s' "$x" | tr 'A-Z' 'a-z') in *frozen:*|*dropped:*)
    _s=${CLAUDE_PROJECT_DIR:-$PWD}; cos_owner "$dir" "$_s" && [ "$(cd "$_s" 2>/dev/null && pwd -P)" = "$(cd "$dir" && pwd -P)" ] ||
      { echo "decide: only the project's coordinator records what the owner froze or dropped; send it to the coordinator" >&2; exit 1; } ;; esac
  case $x in [Ff][Rr][Oo][Zz][Ee][Nn]:*)
    _fp=$(printf '%s\n' "$x" | cos_freezepaths); [ -n "$_fp" ] || { echo "decide: a Frozen: decision names what it freezes: (owner: <their words>; freeze: <file or folder>, <file or folder>)" >&2; exit 1; }
    printf '%s\n' "$_fp" | while IFS= read -r _f; do case $_f in /*) ;; *) _f="$dir/$_f" ;; esac
      [ -e "$_f" ] || echo "decide: warning: $_f does not exist yet, so nothing there is frozen until it does" >&2; done ;; esac
  _now=$(date '+%F %H:%M')
  grep -q "^- $_now |" "$f" && echo "decide: note: $_now already holds a decision; a later revoke of $_now lifts both lines, so revoke one of them by writing the other again in a new line" >&2
  printf -- '- %s | %s | %s | replaces: -\n' "$_now" "$x" "$who" | tee -a "$f"; exit 0
fi
if [ ! -f "$t" ]; then # a project made from the template names TRACK.md in its CLAUDE.md: deleting the file must not open the gate
  [ "$cmd" = check ] && grep -qs 'TRACK.md' "$dir/CLAUDE.md" 2>/dev/null && { echo "TRACK.md is missing, but this project's CLAUDE.md requires it: restore it (git) instead of deleting it"; exit 1; }
  # the owner's pick of a design-system piece needs no track
  case "$cmd:${3:-}" in owned:*|ok:design:*) t=/dev/null ;; *) exit 0 ;; esac
fi
US=$(printf '\037')
rawstage=$(fm_get "$t" stage); cur=$rawstage; case $cur in ''|*[!0-9]*) cur=1 ;; esac
state=$(fm_get "$dir/STATE.md" status | tr 'A-Z' 'a-z')

# S<US>stage<US>name  and  I<US>stage<US>mark<US>id<US>card<US>needs<US>evidence<US>why<US>owner
rows=$(awk '
  { sub(/\r$/, "") }
  /^## Stage [0-9]+:/ { s = $3; sub(/:$/, "", s); n = $0; sub(/^## Stage [0-9]+: */, "", n); print "S\037" s "\037" n; next }
  /^- \[.\] / {
    m = substr($0, 4, 1); k = split(substr($0, 7), f, / \| /)
    id = f[1]; gsub(/^ +| +$/, "", id); card = needs = ev = why = own = ""
    for (j = 2; j <= k; j++) { v = f[j]; gsub(/^ +| +$|`/, "", v)
      if (v ~ /^card:/) { card = v; sub(/^card: */, "", card) }
      else if (v ~ /^needs:/) { needs = v; sub(/^needs: */, "", needs) }
      else if (v ~ /^evidence:/) { ev = v; sub(/^evidence: */, "", ev) }
      else if (v ~ /^why:/) { why = v; sub(/^why: */, "", why) }
      else if (v ~ /^owner:/) { own = v; sub(/^owner: */, "", own) } }
    print "I\037" (s == "" ? 0 : s) "\037" m "\037" id "\037" card "\037" needs "\037" ev "\037" why "\037" own
  }' "$t")

mark_of() { printf '%s\n' "$rows" | awk -F "$US" -v i="$1" '$1 == "I" && $4 == i { print ($3 == " " ? "o" : $3); exit }'; }
open_needs() { # ids in $1 (comma list) that are not closed
  for n in $(printf '%s' "$1" | tr ',' ' '); do
    [ "$n" = - ] && continue
    case $(mark_of "$n") in x|-) ;; *) printf '%s, ' "$n" ;; esac
  done
}
stages=$(printf '%s\n' "$rows" | grep -c "^S$US")
sname=$(printf '%s\n' "$rows" | awk -F "$US" -v c="$cur" '$1 == "S" && $2 == c { print $3; exit }')
rawdel=$(fm_get "$t" delivery); del=$rawdel; case $del in ''|*[!0-9]*) del=$stages ;; esac
# items of stages 1..delivery still open; empty = the original request is delivered
undelivered=$(printf '%s\n' "$rows" | awk -F "$US" -v d="$del" '$1 == "I" && $2 <= d && $3 != "x" && $3 != "-" { print $4 }')

# target and check: only in a TRACK.md that has the target: key (tracks from before v0.3 are left as they were).
# Once the project opened with the key (a mark in .owner-items) or the owner approved a check, deleting the key
# does not switch the gate off.
TB=$(printf '\t')
# an owner file that git tracks, in any letter case, came through git (a clone, a pull, a teammate's commit), not
# from this computer's owner: the owner's OKs are local to this computer. It is moved aside at once, so untracking it
# later does not make its content trusted.
OKF="$home/.owner-ok"; OIF="$home/.owner-items"; forged=
# git reads the repository that holds the project, named outright: the nearest .git at the project root or above it
# (a project can be a subfolder of a bigger repository), never a folder inside the project laid out like a repository
# (a teammate can commit one). If git cannot answer, nothing of the owner's is trusted
wroot=$(cos_root "$dir"); while [ -n "$wroot" ] && [ ! -e "$wroot/.git" ]; do wroot=${wroot%/*}; done
wg() { git --git-dir="$wroot/.git" --work-tree="$wroot" -C "$dir" "$@"; }
if [ -n "$wroot" ]; then
  _l=$(wg ls-files -- ':(icase).owner-ok' ':(icase).owner-items' 2>/dev/null) || { OKF=/nonexistent/.owner-ok; OIF=/nonexistent/.owner-items; }
  for _f in $_l; do
    forged="$forged $_f"; [ -e "$dir/$_f" ] && { [ -L "$dir/$_f" ] || chmod u+w "$dir/$_f"; mv -f "$dir/$_f" "$dir/$_f.from-git"; } 2>/dev/null
  done
  case $(printf '%s' "$forged" | tr 'A-Z' 'a-z') in *.owner-ok*) OKF=/nonexistent/.owner-ok ;; esac
  case $(printf '%s' "$forged" | tr 'A-Z' 'a-z') in *.owner-items*) OIF=/nonexistent/.owner-items ;; esac
  [ "$cmd" = check ] && cos_ignore_owner "$home"   # projects opened before 0.12.7 get the lines on their next gate run
fi
# in a worktree the owner's files are read from the project folder: the repository that holds that folder must not track
# them either (its index can differ from the worktree's branch)
if [ "$home" != "$dir" ]; then _hr=$home; while [ -n "$_hr" ] && [ ! -e "$_hr/.git" ]; do _hr=${_hr%/*}; done
  if [ -n "$_hr" ]; then _l=$(git -C "$home" ls-files -- ':(icase).owner-ok' ':(icase).owner-items' 2>/dev/null) || _l=.owner-ok.owner-items
    case $(printf '%s' "$_l" | tr 'A-Z' 'a-z') in *.owner-ok*) OKF=/nonexistent/.owner-ok ;; esac
    case $(printf '%s' "$_l" | tr 'A-Z' 'a-z') in *.owner-items*) OIF=/nonexistent/.owner-items ;; esac; fi
fi
# a file the disk only reads as an owner file (macOS: .owner-oK with a Kelvin sign, .owner-itemſ with a long s) is not
# the owner's: git and the guards never see it under that name. Moved aside the same way, in any project
# (find compares bytes, and a name with a line break cannot pose as the real one); one that stays is not read
folded=; for _b in .owner-ok .owner-items; do [ -e "$home/$_b" ] && [ -z "$(find -H "$home" -mindepth 1 -maxdepth 1 -name "$_b" 2>/dev/null)" ] || continue
  for _x in "$home"/.[!.]*; do [ "$_x" -ef "$home/$_b" ] && { [ -L "$_x" ] || chmod u+w "$_x"; mv -f "$_x" "$_x.from-disk"; folded="$folded ${_x##*/}"; }; done 2>/dev/null
  [ -e "$home/$_b" ] && case $_b in .owner-ok) OKF=/nonexistent/.owner-ok ;; *) OIF=/nonexistent/.owner-items ;; esac
done
has_tc=; awk 'NR == 1 && /^---/ { f = 1; next } f && /^---/ { exit } f && /^target:/ { h = 1 } END { exit !h }' "$t" && has_tc=1
grep -qx 'target:' "$OIF" 2>/dev/null && has_tc=1
grep -q '^check	' "$OKF" 2>/dev/null && has_tc=1
tgt=$(fm_get "$t" target | tr -d '\000-\037'); chk=$(fm_get "$t" check | tr -d '\000-\037')
case $chk in ''|none|none[!A-Za-z0-9_.-]*) runnable= ;; *) runnable=1 ;; esac
# tcfiles: the project files the check names, and the files those name in turn (a helper script)
# ponytail: what the check reaches without naming it (a test suite run by npm or pytest, data) is not frozen
tcfiles() { set -f; _seen=; _q=$chk
  while [ -n "$_q" ]; do _n=
    for _w in $(printf '%s\n' "$_q" | tr -c 'A-Za-z0-9._/-' '\n' | sort -u); do _w=${_w#./}
      case $_w in /*|*..*|.owner-ok|.owner-items|.check-runs|TRACK.md|STATE.md) continue ;; esac
      [ -f "$dir/$_w" ] || continue
      case " $_seen " in *" $_w "*) continue ;; esac
      _seen="$_seen $_w"; _n="$_n $(cat "$dir/$_w" 2>/dev/null)"
    done; _q=$_n
  done; set +f; printf '%s' "${_seen# }"; }
hsum() { if command -v shasum > /dev/null 2>&1; then shasum -a 256 | cut -c1-64
  elif command -v sha256sum > /dev/null 2>&1; then sha256sum | cut -c1-64; else cksum | tr -d ' \t'; fi; }
# the frozen sum covers the target, the command and the files above
tcsum() { { printf '%s\n%s\n' "$tgt" "$chk"; set -f; for _f in $(tcfiles); do printf '%s\n' "$_f"; cat "$dir/$_f"; done; set +f; } 2>/dev/null | hsum; }
frozen() { awk -F '\t' '$1 == "check" { for (i = 4; i <= NF; i++) if ($i ~ /^freeze=/) { f = substr($i, 8); d = $2 } } END { if (f != "") print f "\t" d }' "$OKF" 2>/dev/null; }
# runcheck: rc (0 met, 1 not met, 124 timed out, other could not run) and val (the last output line)
runcheck() {
  _o=$(mktemp); _lim=${COS_CHECK_TIMEOUT:-120}; case $_lim in ''|*[!0-9]*) _lim=120 ;; esac
  # the check runs in its own process group, so the timeout stops what it started too (a pipe, a server).
  # setsid where it exists (Linux: dash refuses set -m without a tty, from a hook), set -m otherwise (macOS)
  if command -v setsid > /dev/null 2>&1; then ( cos_gitenv_off; cd "$dir" && exec setsid sh -c "$chk" ) > "$_o" 2>&1 < /dev/null & _p=$!
  else set -m; ( cos_gitenv_off; cd "$dir" && exec sh -c "$chk" ) > "$_o" 2>&1 < /dev/null & _p=$!; set +m; fi
  ( trap 'kill $_s 2>/dev/null; exit 0' TERM; sleep "$_lim" & _s=$!; wait $_s; { kill -TERM -"$_p" || kill "$_p"; } 2>/dev/null && : > "$_o.to" ) > /dev/null 2>&1 & _k=$!
  { wait "$_p"; rc=$?; kill "$_k"; wait "$_k"; } 2>/dev/null   # waiting on the stopped timer keeps the shell's "Terminated" notice quiet
  _to=; [ -f "$_o.to" ] && _to=1
  val=$(tr -cd '[:print:]\n' < "$_o" | grep . | tail -n 1 | cut -c1-80); rm -f "$_o" "$_o.to"
  if [ -n "$_to" ]; then rc=124; res="timed out after $_lim s"
  else case $rc in 0) res="pass $val" ;; 1) res="fail $val" ;; *) res="could not run (exit $rc): $val" ;; esac; [ "$rc" = 124 ] && rc=125; fi
}
# the delivery waits on the owner's OK with the check result too (a measured target is part of "delivered")
# a pass counts only for the target and check the owner approved last, and only while they are unchanged;
# 'none (why)' needs no run, only the owner's approval of it
tcpending=
if [ -n "$has_tc" ]; then fzs=$(frozen); fzs=${fzs%%"$TB"*}
  if [ -z "$fzs" ] || [ "$fzs" != "$(tcsum)" ]; then tcpending=1
  elif [ -n "$runnable" ] && ! awk -F '\t' -v s="freeze=$fzs" '$1 != "check" { c = 0; z = 0; for (i = 4; i <= NF; i++) { if ($i ~ /^check=(pass|waived)/) c = 1; if ($i == s) z = 1 } if (c && z) f = 1 } END { exit !f }' "$OKF" 2>/dev/null; then tcpending=1; fi
fi
# cites FILE [PREFIX]: each [[id]] in FILE must be a note of the project's library that is not retired.
cites() {
  _r=$(cos_root "$dir") || return 0
  _ln=$(cos_libname "$_r" "$dir"); _l=$(cos_libpath "$_r" "$_ln") || {
    [ "$_ln" = personal ] && return 0   # offline personal library: the briefing says so; nothing to compare against
    echo "${2:-}$(basename "$1"): its sources cannot be checked, the project's library (knowledge/) is not reachable (library.sh where)"; return 0; }
  grep -o '\[\[[^]|#]*' "$1" 2>/dev/null | sed 's/^\[\[//' | sort -u | while IFS= read -r _i; do
    _n="$_l/notes/$_i.md"; _o=
    if [ ! -f "$_n" ]; then echo "${2:-}$(basename "$1") cites [[$_i]], which is not a note in the library ($_l/notes)"
    elif [ "$(fm_get "$_n" status)" = retired ]; then _s=$(fm_get "$_n" superseded_by)
      echo "${2:-}$(basename "$1") cites [[$_i]], which is retired${_s:+: cite [[$_s]] instead}"
    fi
  done
}

check() {
  case $rawstage in ''|*[!0-9]*|0) echo "stage: in the TRACK.md front matter must be a whole number from 1 to $stages (found '$rawstage')" ;; esac
  [ "$cur" -gt "$stages" ] && echo "stage: $cur in TRACK.md, but the track has $stages stages"
  # lines that look like an item, a stage or a comment but would not be parsed: they would silently drop out of the gate
  awk '{ sub(/\r$/, "") }
    /<!--|-->/ { print "line " NR ": HTML comments hide items from the gate; delete the item with a [-] and why: instead"; next }
    /^[ \t]*[-*+][ \t]*\[.?\]/ && !/^- \[.\] / { print "line " NR ": not a valid item (write exactly: - [ ] id | deliverable | card: role | needs: ids | evidence:)" }
    /^#+[ \t]*[Ss]tage/ && !/^## Stage [0-9]+:/ { print "line " NR ": not a valid stage header (write exactly: ## Stage N: Name)" }' "$t"
  # structure: sequential stages, unique ids, a role on every item, needs that exist, point back and have no loop, one proof file per item
  printf '%s\n' "$rows" | awk -F "$US" '
    $1 == "S" { ns++; if ($2 != ns) print "stage headers must be numbered 1, 2, 3 in order: found Stage " $2 " where Stage " ns " was expected" }
    $1 == "I" { n++; id[n] = $4; nd[n] = $6
      if ($2 == 0) print "item " $4 " is before the first stage header"
      if ($4 !~ /^[A-Za-z0-9_-]+$/) print "item id \"" $4 "\" must use only letters, digits, - and _"
      else if ($4 in at) print "item id " $4 " appears twice"
      else { at[$4] = n; st[$4] = $2 }
      if ($5 == "") print $4 " has no card: (the role that makes it)"
      if ($3 == "x" && $7 != "") { if ($7 in ev) print $4 " and " ev[$7] " share the proof file " $7 ": each item needs its own"; else ev[$7] = $4 } }
    END { for (i = 1; i <= n; i++) { k = split(nd[i], a, /, */)
        for (j = 1; j <= k; j++) { m = a[j]; if (m == "" || m == "-") continue
          if (m == id[i]) print id[i] " needs itself"
          else if (!(m in at)) print id[i] " needs " m ", which is not an item of the track"
          else if (st[m] > st[id[i]]) print id[i] " (stage " st[id[i]] ") needs " m " from the later stage " st[m] ": needs must point back" } }
      do { ch = 0; for (i = 1; i <= n; i++) if (!dn[i]) { ok = 1; k = split(nd[i], a, /, */)
          for (j = 1; j <= k; j++) if ((a[j] in at) && !dn[at[a[j]]]) ok = 0
          if (ok) { dn[i] = 1; ch = 1 } } } while (ch)
      for (i = 1; i <= n; i++) if (!dn[i]) l = l (l ? ", " : "") id[i]
      if (l != "") print "these items wait on each other in a loop, so none can close: " l }'
  # an item that needed the owner's OK at opening still needs it: removing the mark does not skip the owner
  # (.owner-items, read-only and written once by baseline: TRACK.md itself is the agent's to edit)
  # a project opened with a baseline always has the list: without it the owner gate would be off (fail closed)
  for _f in $folded; do echo "$_f is not named exactly like the owner's file, though this disk reads it as one, so this computer does not trust it; it was moved aside to $_f.from-disk: have the owner give their OKs again"; done
  for _f in $forged; do echo "$_f is tracked by git, so it came through git and not from this computer's owner; it was moved aside to $_f.from-git: put on the project card that the owner approves taking it out of git; the coordinator runs track.sh ok \"$dir\" untrack <the owner's words>, then records the owner's OKs again"; done
  [ -n "$(fm_get "$t" baseline)" ] && [ ! -r "$OIF" ] && [ -z "$forged" ] &&
    echo "the list of owner items is missing (.owner-items, written when the project opened): put it on the project card; with the owner's OK the coordinator rebuilds it from the items marked owner: ok with track.sh ok \"$dir\" untrack <the owner's words>"
  for b in $(cat "$OIF" 2>/dev/null); do [ "$b" = target: ] && continue
    printf '%s\n' "$rows" | awk -F "$US" -v i="$b" '$1 == "I" && $4 == i && $9 == "ok" { f = 1 } END { exit !f }' ||
      echo "$b needed the owner's OK when the project opened (.owner-items): put back its line with | owner: ok"
  done
  # the delivery line: the planned end of the original request
  case $rawdel in ''|[1-9]|[1-9][0-9]) [ "$del" -le "$stages" ] || echo "delivery: $del in TRACK.md, but the track has $stages stages" ;;
    *) echo "delivery: in the TRACK.md front matter must be a stage number from 1 to $stages (found '$rawdel')" ;; esac
  if [ -z "$undelivered" ] && [ "$stages" -gt 0 ]; then
    case $state in
      delivered|done) [ -s "$dir/DELIVERY.md" ] || echo "STATE.md status is $state, but DELIVERY.md is missing or empty: write what the owner asked, what was delivered and the proof files" ;;
      *) echo "stage $del is the delivery line and every item up to it is closed: write DELIVERY.md (what the owner asked, what was delivered, the proof files) and set STATE.md status: delivered. More work goes on the project card as a proposal for the owner." ;;
    esac
  elif [ "$state" = delivered ]; then
    echo "STATE.md status is delivered, but these items up to the delivery line (stage $del) are open: $(printf '%s' "$undelivered" | tr '\n' ' ')"
  fi
  # what the delivery rests on: a Sources section, and every [[note]] it or a proof file cites must be a live library note
  if [ -s "$dir/DELIVERY.md" ]; then
    grep -Eq '^(## Sources|Sources:)' "$dir/DELIVERY.md" || echo "DELIVERY.md needs a '## Sources' section: the library notes ([[id]]) and files it rests on, or 'Sources: none (searched: <terms>)'"
    cites "$dir/DELIVERY.md"
  fi
  printf '%s\n' "$rows" | while IFS=$US read -r kind s m id card needs ev why own; do
    [ "$kind" = I ] && [ "$m" = x ] && [ -n "$ev" ] && [ -f "$dir/$ev" ] && cites "$dir/$ev" "$id: "
  done
  if [ -n "$has_tc" ] && [ "$cur" -ge 2 ]; then
    if [ -z "$tgt" ]; then echo "stage 1 is behind, but target: is empty in TRACK.md: write the number the work must reach, taken from the criteria, the metric or the raw material"
    elif [ -z "$chk" ]; then echo "check: is empty in TRACK.md: write the command that measures the target (exit 0 when met, the value on its last line), or 'none (why)'"
    else fz=$(frozen)
      if [ -z "$fz" ]; then echo "target and check are not approved by the owner yet: put them on the project card in plain words (what is measured, the number, the command); the coordinator records the answer with track.sh ok <project> check"
      elif [ "${fz%%"$TB"*}" != "$(tcsum)" ]; then echo "target or check changed since the owner approved them (${fz#*"$TB"}), or a file the check runs did: put the new ones on the project card for the owner"; fi
    fi
  fi
  if [ -n "$tcpending" ] && [ -z "$undelivered" ] && [ "$stages" -gt 0 ]; then
    echo "the delivery is closed, but the owner's delivery OK with the check result is missing: put it on the project card; the coordinator records it with track.sh ok <project> delivery, which runs the check"
  fi
  # every stage needs a reviewer item, so no stage passes on the word of the agent that did the work
  printf '%s\n' "$rows" | awk -F "$US" '$1 == "S" { s[$2] = 1 } $1 == "I" && $5 == "reviewer" { r[$2] = 1 }
    END { for (k in s) if (!(k in r)) print "stage " k " has no item with card: reviewer" }'
  printf '%s\n' "$rows" | while IFS=$US read -r kind s m id card needs ev why own; do
    [ "$kind" = I ] || continue
    case $m in
      ' ') [ "$s" -lt "$cur" ] && echo "stage $s is behind the current stage $cur, but $id is open"
           [ "$state" = done ] && echo "STATE.md status is done, but $id is open" ;;
      x)   if [ -z "$ev" ]; then echo "$id is marked done without evidence: (the path of its proof file)"
           else case $ev in
             /*|*..*|TRACK.md|STATE.md|CLAUDE.md|./TRACK.md|./STATE.md|./CLAUDE.md) echo "$id: evidence $ev must be a proof file inside the project folder, not a control file or a path outside" ;;
             *) if [ ! -e "$dir/$ev" ] && [ -e "$dir/${ev%% *}" ]; then echo "$id: evidence must be the file path alone (found \"$ev\"); write evidence: ${ev%% *} and put any note in that file"
                elif [ ! -e "$dir/$ev" ]; then echo "$id is marked done, but its evidence $ev does not exist"
                elif [ -L "$dir/$ev" ] || [ ! -f "$dir/$ev" ]; then echo "$id: evidence $ev must be a regular file, not a folder or a link"
                elif [ ! -s "$dir/$ev" ]; then echo "$id: evidence $ev is empty"; fi ;;
           esac; fi
           [ "$own" = ok ] && ! grep -q "^$id$(printf '\t')" "$OKF" 2>/dev/null &&
             echo "$id closes only with the owner's OK: put the question on the project card; the coordinator records the answer with track.sh ok, which the owner approves"
           for n in $(printf '%s' "$needs" | tr ',' ' '); do
             [ "$n" = - ] && continue
             case $(mark_of "$n") in
               x|-) ;;
               '') ;;
               *) echo "$id is marked done, but it needs $n, which is open" ;;
             esac
           done ;;
      -)   [ -n "$why" ] || echo "$id is marked not applicable without why: (the reason)"
           [ "$card" = reviewer ] && echo "$id is a reviewer item and cannot be marked not applicable: the independent reviewer closes it with a verdict file that judges every [-] of the stage"
           [ "$own" = ok ] && echo "$id waits on the owner's OK and cannot be marked not applicable: only the owner drops it, through the coordinator" ;;
      *)   echo "$id has the mark [$m]: use [ ] open, [x] done or [-] not applicable" ;;
    esac
  done
}

case $cmd in
  owned)   # the owner's OKs on design-system pieces: design:<piece> TAB the sum that OK froze (the latest OK of each)
    awk -F '\t' '$1 ~ /^design:[a-z0-9-]+$/ { s = ""; for (i = 4; i <= NF; i++) if ($i ~ /^sum=/) s = substr($i, 5); if (s != "") o[$1] = s }
      END { for (k in o) print k "\t" o[k] }' "$OKF" 2>/dev/null ;;
  check)
    p=$(check); [ -z "$p" ] && exit 0
    printf '%s\n' "$p"; exit 1 ;;
  status)
    printf '%s\n' "$rows" | awk -F "$US" -v c="$cur" -v n="$stages" -v dl="$del" -v ok="$([ -z "$undelivered" ] && [ "$stages" -gt 0 ] && [ -z "$tcpending" ] && echo 1 || echo 0)" -v b="$(fm_get "$t" baseline | tr -cd 0-9)" -v b0="$(fm_get "$t" baseline_delivery | tr -cd 0-9)" '
      $1 == "I" { t++; if ($3 == "x" || $3 == "-") d++ } END { printf "%s\037%s\037%d\037%d\037%s\037%s\037%s\037%s\n", c, n, d, t, dl, ok, b, b0 }' ;;
  items)
    # deliverable text comes straight from the item line (the rows above leave it out)
    printf '%s\n' "$rows" | awk -F "$US" 'NR != FNR { if (/^- \[.\] /) { sub(/\r$/, ""); k = split(substr($0, 7), f, / \| /); i = f[1]; gsub(/^ +| +$/, "", i); t = f[2]; gsub(/^ +| +$/, "", t); desc[i] = t }; next }
      $1 == "I" { m[$4] = $3 } { r[++nr] = $0 } END {
      for (i = 1; i <= nr; i++) { split(r[i], f, FS); if (f[1] == "S") { print r[i]; continue }
        if (f[1] != "I") continue
        st = f[3] == "x" ? "done" : f[3] == "-" ? "na" : "ready"
        if (st == "ready") { k = split(f[6], a, /, */); for (j = 1; j <= k; j++) if (a[j] != "-" && a[j] != "" && m[a[j]] != "x" && m[a[j]] != "-") st = "blocked" }
        print "I\037" f[2] "\037" st "\037" f[4] "\037" f[5] "\037" f[6] "\037" desc[f[4]] } }' - "$t"
    ;;
  ok)
    # the owner's OK on an item: only the coordinator records it (the session at the registered root of this very
    # project folder), and the PreToolUse hook makes the owner approve it
    _s=${CLAUDE_PROJECT_DIR:-$PWD}; _sr=$(cos_root "$_s"); _dr=$(cos_root "$dir")
    [ -n "$_sr" ] && cos_owner "$_sr" "$_s" && [ "$(cd "$_sr" && pwd -P)" = "$(cd "$_dr" 2>/dev/null && pwd -P)" ] ||
      { echo "track.sh ok: only the coordinator of this project (the owner's conversation at its folder's root) records the owner's OK" >&2; exit 1; }
    id=${3:-}; shift 3 2>/dev/null || { echo "usage: track.sh ok <project_dir> <item|check|delivery|untrack> <the owner's words>" >&2; exit 2; }
    # untrack: the owner's files came through git (a move, a clone). The agent cannot run git on these names and the
    # owner runs no commands, so this run, which the owner approves, takes them out of the index (the files and the
    # history stay), keeps them out (.gitignore) and rebuilds a missing owner list from the items marked owner: ok.
    # It records no OK: the old ones stay aside (.from-git) and the owner gives each again with track.sh ok
    if [ "$id" = untrack ]; then
      [ -n "$(printf '%s' "$*" | tr -d ' \t')" ] || { echo "track.sh ok untrack: write the owner's words" >&2; exit 1; }
      [ -n "$wroot" ] && [ -n "$forged" ] && { set -f; wg rm -q --cached -- $forged || { echo "track.sh ok untrack: git could not untrack:$forged" >&2; exit 1; }; set +f
        echo "taken out of git (index only; the files and the history stay):$forged"; }
      cos_ignore_owner "$dir"
      if [ ! -e "$home/.owner-items" ] && [ -n "$(fm_get "$t" baseline)" ]; then
        # never shorter than before: the list that came through git is joined in, so dropping an owner: ok mark from
        # TRACK.md before an untrack does not drop the owner (its id then asks for its line back)
        # ponytail: a list deleted with no copy aside is rebuilt from TRACK.md alone; the file is read-only and guarded
        { printf '%s\n' "$rows" | awk -F "$US" '$1 == "I" && $9 == "ok" { print $4 }'; [ -n "$has_tc" ] && echo target:
          for _f in $forged .owner-items; do case $(printf '%s' "$_f" | tr 'A-Z' 'a-z') in .owner-items) grep -Ex '[A-Za-z0-9_-]+|target:' "$dir/$_f.from-git" 2>/dev/null ;; esac; done; } | awk '!s[$0]++' > "$home/.owner-items"; chmod 444 "$home/.owner-items"
        echo "rebuilt the list of owner items from TRACK.md: $(tr '\n' ' ' < "$home/.owner-items")"
      fi
      echo "no OK is recorded: the owner gives each again (track.sh ok <project> <item|check> <words>)"; exit 0
    fi
    _ds=
    case $id in
      # the owner's pick of a design-system piece: screens.sh checks the proposal, its reference review and the Pick:
      # line, and the OK freezes the piece's text and its proposal (any later change needs a new OK)
      design:*) _dp=${id#design:}
        case $_dp in ''|*[!a-z0-9-]*) echo "track.sh ok: name the piece as design:<piece>, its heading in design/SYSTEM.md in lower case with - for spaces" >&2; exit 1 ;; esac
        _ds=$(sh "$(dirname "$0")/screens.sh" piece "$dir" "$_dp") || { printf 'track.sh ok: design:%s is not ready for the owner.s pick:\n%s\n' "$_dp" "$_ds" >&2; exit 1; } ;;
      check) [ -n "$has_tc" ] && [ -n "$tgt" ] && [ -n "$chk" ] || { echo "track.sh ok: write target: and check: in TRACK.md first" >&2; exit 1; } ;;
      delivery) [ -n "$runnable" ] || { echo "track.sh ok: the delivery OK runs the check, and TRACK.md has none to run" >&2; exit 1; } ;;
      *) printf '%s\n' "$rows" | awk -F "$US" -v i="$id" '$1 == "I" && $4 == i && $9 == "ok" { f = 1 } END { exit !f }' ||
           { echo "track.sh ok: $id is not an item of this track marked owner: ok" >&2; exit 1; } ;;
    esac
    case $(printf '%s' "$forged" | tr 'A-Z' 'a-z') in *.owner-ok*) echo "track.sh ok: .owner-ok is tracked by git, so it is not this computer's owner's: take it out of git first with track.sh ok <project> untrack <the owner's words>" >&2; exit 1 ;; esac
    w=$(printf '%s' "$*" | tr -d '\000-\037' | cut -c1-300); x=
    if [ -n "$_ds" ]; then x="${TB}sum=$_ds"; echo "the owner picks design:$_dp as design/SYSTEM.md writes it"
    elif [ "$id" = check ]; then x="${TB}freeze=$(tcsum)"; _fl=$(tcfiles)
      echo "the owner approves the target '$tgt' and the command '$chk'${_fl:+, frozen with its files: $_fl}"
    elif [ -n "$runnable" ] && { [ "$id" = delivery ] || [ "$(printf '%s\n' "$rows" | awk -F "$US" -v i="$id" '$1 == "I" && $4 == i { print $2 }')" -ge "$del" ]; }; then
      # the delivery OK: the frozen check runs now, in front of the owner; a failing one needs the owner's waiver
      fz=$(frozen)
      [ -n "$fz" ] || { echo "track.sh ok: the owner never approved target and check: record track.sh ok <project> check first" >&2; exit 1; }
      [ "${fz%%"$TB"*}" = "$(tcsum)" ] || { echo "track.sh ok: target or check changed since the owner approved them: approve the new ones first (track.sh ok <project> check)" >&2; exit 1; }
      runcheck; printf '%s\t%s\t%s\n' "$(date '+%F %H:%M')" "$rc" "$val" >> "$home/.check-runs"
      if [ "$rc" = 0 ]; then x="${TB}check=$res${TB}freeze=${fz%%"$TB"*}"
      else case $(printf '%s' "$w" | tr 'A-Z' 'a-z') in
        'waive:'*|'waive '*) x="${TB}check=waived $res${TB}freeze=${fz%%"$TB"*}"; echo "WAIVED: the check fails ($res) and the owner accepted it" ;;
        *) echo "track.sh ok: the check fails: $([ "$rc" = 1 ] && echo "$val" || echo "$res") (target: $tgt). The owner can still accept it: record 'waive: <the reason>'." >&2; exit 1 ;; esac
      fi
    fi
    o="$home/.owner-ok"; [ -f "$o" ] && chmod u+w "$o"
    printf '%s\t%s\t%s%s%s\n' "$id" "$(date '+%F %H:%M')" "" "$w" "$x" >> "$o"; chmod 444 "$o"
    echo "recorded the owner's OK on $id${x:+ (${x#"$TB"})}" ;;
  verify)
    [ -n "$runnable" ] || { echo "check: nothing to run (TRACK.md check: ${chk:-empty})"; exit 0; }
    # only a command the owner approved on this computer runs: .owner-ok never syncs, TRACK.md and STATE.md do
    fz=$(frozen); [ -n "$fz" ] && [ "${fz%%"$TB"*}" = "$(tcsum)" ] ||
      { echo "verify: the owner has not approved this check on this computer, or it changed since: nothing runs until the coordinator records it with track.sh ok <project> check" >&2; exit 1; }
    runcheck; printf '%s\t%s\t%s\n' "$(date '+%F %H:%M')" "$rc" "$val" >> "$home/.check-runs"
    echo "check: $res$([ "$rc" = 1 ] && echo " (target: $tgt)")"; [ "$rc" = 0 ] ;;
  baseline)
    # once: a second run would reset the yardstick that shows items removed or the delivery line moved
    [ -n "$(fm_get "$t" baseline)" ] && { echo "baseline is already recorded in TRACK.md; it is not rewritten" >&2; exit 1; }
    [ -e "$home/.owner-items" ] && { echo ".owner-items is already recorded; it is not rewritten" >&2; exit 1; }
    fm_set "$t" baseline "$(printf '%s\n' "$rows" | grep -c "^I$US")"
    fm_set "$t" baseline_delivery "$del"
    { printf '%s\n' "$rows" | awk -F "$US" '$1 == "I" && $9 == "ok" { print $4 }'; [ -n "$has_tc" ] && echo target:; } > "$home/.owner-items"; chmod 444 "$home/.owner-items" ;;
  brief)
    if [ -n "$has_tc" ] && [ -n "$tgt" ]; then
      l=$(tail -n 1 "$home/.check-runs" 2>/dev/null | cut -f2,3 | tr '\t' ' ' | sed 's/^0 /pass /; s/^1 /fail /' | tr -d '\000-\037')
      echo "Target: $tgt. Check: ${chk:-none}.${l:+ Last run: $l.} Run it with track.sh verify; the owner's delivery OK runs it too."
    fi
    now=; wait=
    while IFS=$US read -r kind s m id card needs ev why own; do
      [ "$kind" = I ] && [ "$s" = "$cur" ] && [ "$m" = ' ' ] || continue
      o=$(open_needs "$needs")
      if [ -z "$o" ]; then now="$now${now:+, }$id ($card${own:+, closes with the owner OK through the card})"; else wait="$wait${wait:+; }$id needs ${o%, }"; fi
    done <<EOF
$rows
EOF
    if [ -z "$undelivered" ]; then
      case $state in
        delivered|done) if [ -n "$tcpending" ]; then echo "Not delivered yet: the delivery waits on the owner. Put the delivery OK on the project card; the coordinator runs the check (track.sh ok <project> delivery)."
          else echo "Delivered: the original request is done (DELIVERY.md, delivery line at stage $del). New work is a proposal on the project card unless the owner approved it."; fi ;;
        *) echo "Delivery line reached (stage $del): before anything else, write DELIVERY.md and set STATE.md status: delivered.${tcpending:+ Then put the delivery OK of the owner on the project card: the coordinator runs the check (track.sh ok <project> delivery).}" ;;
      esac
      [ "$cur" -le "$del" ] && exit 0
    fi
    if [ -z "$now" ]; then now="none, the stage can pass its gate"; [ -n "$wait" ] && now="nothing until the prerequisites below are closed"; fi
    printf 'Track %s, stage %s of %s (%s), delivery line at stage %s. Open now: %s.%s\n' "$(fm_get "$t" track)" "$cur" "$stages" "$sname" "$del" \
      "$now" "${wait:+ Waiting on prerequisites: $wait.}" ;;
  *) echo "usage: track.sh check|brief|status|items|baseline|verify <project_dir> | track.sh ok <project_dir> <item|check|delivery|untrack> <words>" >&2; exit 2 ;;
esac
