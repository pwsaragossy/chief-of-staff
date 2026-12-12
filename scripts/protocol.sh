#!/bin/sh
# Protocol gates. One script for four hook events, so the rules live in one place:
#   UserPromptSubmit  starts a new turn record and restates the protocol (every turn, survives compaction)
#   PostToolUse       records what the turn did: specialists (Agent), library lookups, web research, saves; after
#                     web research, one reminder per turn to search and save to the library (never a block)
#   PreToolUse        on Agent: blocked unless the brief names an existing role card (specialists/<role>.md)
#   SubagentStop      a specialist cannot finish without its never-skip checklist
#   Stop              blocks the end of a substantive turn (a deliverable or a long answer) that skipped specialists
#                     or the reviewer, or left the project's TRACK.md with a gate problem
#                     (track.sh check). One push per turn (stop_hook_active), then it lets go and logs a violation.
# Silent outside a workspace, unless the owner listed the folder in <plugin data>/everywhere (one absolute path per
# line, / for all): there the specialists gate runs with the plugin's own role cards (templates/specialists), and
# nothing of a workspace (library, board, track) is read or written. Every turn is logged to
# <workspace>/.protocol.log, or <plugin data>/protocol.log outside one (the adherence metric).
. "$(dirname "$0")/lib.sh"

in=$(cat)
in=$(printf '%s' "$in" | cos_alias_tools)
# Cursor names the file "path". The gates read file_path. Copy it only when that key is absent.
case $in in *'"file_path"'*) ;;
  *'"tool_name":"Write"'*|*'"tool_name": "Write"'*|*'"tool_name":"Edit"'*|*'"tool_name": "Edit"'*|*'"tool_name":"MultiEdit"'*|*'"tool_name": "MultiEdit"'*)
    in=$(printf '%s' "$in" | sed 's/"path" *: *"/"file_path":"/') ;; esac
DATA=${CLAUDE_PLUGIN_DATA:-$HOME/.cache/chief-of-staff}
# everywhere DIR -> the plugin's templates folder (it holds specialists/) when DIR is under a folder the owner listed
everywhere() { [ -f "$DATA/everywhere" ] || return 1
  while IFS= read -r _e; do _e=${_e%/}; case $_e in /*|'') case "$1/" in "$_e/"*) (cd "$(dirname "$0")/../templates" && pwd -P); return ;; esac ;; esac
  done < "$DATA/everywhere"; return 1; }
lite=
root=$(cos_root "${CLAUDE_PROJECT_DIR:-$PWD}") || { root=$(everywhere "${CLAUDE_PROJECT_DIR:-$PWD}") && lite=1; } || exit 0
# outside a workspace only the turn's specialists, research and files count: a Read, Grep or Glob names no library
[ -n "$lite" ] && case $in in *'"hook_event_name":"PostToolUse"'*) case $in in *'"tool_name":"Agent"'*|*'"tool_name":"Web'*|*'"tool_name":"Write"'*|*'"tool_name":"Edit"'*|*'"tool_name":"MultiEdit"'*) ;; *) exit 0 ;; esac ;; esac
# fast path, no fork: a Read, Grep or Glob only counts when it names a library (the turn searched it), so
# one that names none of the library folders written in the marker, nor library.sh, ends here
case $in in *'"hook_event_name":"PostToolUse"'*)
  case $in in *'"tool_name":"Read"'*|*'"tool_name":"Grep"'*|*'"tool_name":"Glob"'*)
    # the project's own knowledge/, or the owner's one library in <plugin data>/library
    case $in in *library.sh*|*"$root/knowledge"*) ;; *)
      hit=; _p=$(head -n 1 "$DATA/library" 2>/dev/null) && case $_p in /?*) case $in in *"$_p"*) hit=1 ;; esac ;; esac
      [ -n "$hit" ] || exit 0 ;; esac ;; esac ;; esac
rel=${CLAUDE_PROJECT_DIR:-$PWD}; rel=${rel#"$root"}; rel=${rel#/}
# wk: the folder whose files git tracks for this session: the project folder, or its copy in the git worktree the session
# works in (ROOT/.claude/worktrees/x, lib.sh cos_workdir). TRACK.md and its evidence, design/ and the screens are read
# there; the marker, the owner's OKs, the board and the protocol log stay in the project folder ($root)
wk=$root; [ -z "$lite" ] && { cos_workdir "$root" "${CLAUDE_PROJECT_DIR:-$PWD}"; wk=$wd; }
# the session's library and its state; lst != 0: offline or misconfigured (library.sh where)
if [ -n "$lite" ]; then lname=; lib=/nonexistent-library; lst=1
else lname=$(cos_libname "$root" "${CLAUDE_PROJECT_DIR:-$PWD}"); lib=$(cos_libpath "$root" "$lname"); lst=$?; fi
L="$(dirname "$0")/library.sh"; TAB=$(printf '\t'); TS="$(dirname "$0")/track.sh"
# screens: the design gate before screen code, the review gate before the owner sees a screen (screens.sh)
SC="$(dirname "$0")/screens.sh"
REVIEW_HOW="Run the independent reviewer as a subagent ('Role card: reviewer'). It opens the screen and the 1-2 reference apps the designer named, saves a screenshot of each, compares them side by side (layout, hierarchy, type, spacing, states) and writes design/reviews/<YYYY-MM-DD HHMM> <screen>.md with 'Verdict: pass' or 'Verdict: fail', a 'References:' section (the apps, with links), a 'Screens:' section (one line per file or folder of the project it judged: this screen alone) and a 'Side by side:' section (the paths of the saved screenshots, this screen and the reference). A screen that fails is fixed and reviewed again; it never reaches the owner. Where things stand: sh \"$SC\" state <project folder>."
SYSTEM_HOW="Nothing on a screen or in a video is built before the owner picked its design system, piece by piece, in design/SYSTEM.md (template: $(cd "$(dirname "$0")/../templates/design" && pwd -P)/SYSTEM.md): typography, colours, components, motion for screens; tone, rhythm and script, with typography, colours and motion, for video. For each open piece: (1) its specialist as a subagent (Role card: designer for the visual pieces; tone, rhythm or script for the video ones) first runs a fresh web search of what the top of the market shipped in the last months (the library and memory never replace it) and writes design/options/<piece>.md: Piece:, Researched: <today>, Searches: (each search run this turn, exactly as typed, or the link fetched), then 2-3 sections '## Option <letter>: <name>' (what the project already uses may be one: '## Option A (current)' with From: its file and What we take:), each with Link: (the exact page: the component on its gallery, the screen of a real app, the video at its timestamp), Date: (when that work was published or last updated) and What we take:; (2) the independent reviewer as a subagent (Role card: reviewer) opens every link and writes design/reviews/options/<YYYY-MM-DD HHMM> <piece>.md with Options:, Verdict: and Links checked: (per link: status <HTTP code>, the date on the page, keep or reject and why); it rejects an old, weak or broken reference; (3) the coordinator shows the owner the reviewed options only, the owner picks, the coordinator writes Status: chosen, Options: and Pick: (the picked link) in the piece and records the owner's OK: sh \"$(dirname "$0")/track.sh\" ok <project folder> design:<piece> <the owner's words>. Nobody else picks between the references. After that, screens and videos follow the system without asking again; something the system does not cover becomes a new open piece. Where things stand: sh \"$SC\" system <project folder> screens|video."
# a path with .., symlinks and letter case resolved (macOS ignores case); "" when a part that does not exist yet holds ..
real() { realp "$1" | tr 'A-Z' 'a-z'; }
realp() { d=$1 r=; k=0
  while [ -L "$d" ] && [ $k -lt 20 ]; do t=$(readlink "$d"); case $t in /*) d=$t ;; *) d=${d%/*}/$t ;; esac; k=$((k+1)); done   # a symlinked file
  while [ ! -d "$d" ]; do r="/${d##*/}$r"; d=${d%/*}; [ -n "$d" ] || d=/; done
  case $r in */..|*/../*|*/.|*/./*) return 0 ;; esac; printf '%s%s' "$(cd "$d" && pwd -P)" "$r"; }
# inroot FILE: FILE resolved (.., symlinks, letter case, accents as the disk spells them) under the project folder;
# fails when it is not inside it. The screen gates compare by this path, never by how the tool spelled it
inroot() { case $1 in /*) ;; *) return 1 ;; esac; _p=$(realp "$1"); [ -n "$_p" ] || return 1
  _rr=$(cd "$root" && pwd -P) || return 1; case $_p in "$_rr"/*) printf '%s' "$_p" ;; *) return 1 ;; esac; }
# the project this session works in: the project folder itself (none in a folder listed in everywhere)
project=; pdir=; [ -z "$lite" ] && { project=${root##*/}; pdir=$root; }
# the role cards: the workspace's own, or the plugin's (a project folder without specialists/, or a folder listed in everywhere)
TPLS=$(cd "$(dirname "$0")/../templates/specialists" && pwd -P)
SPEC=$root/specialists; [ -d "$SPEC" ] || SPEC=$TPLS
# card ROLE: the role card a brief names, the project's own first, else the plugin's (a card the plugin added later,
# such as tone, rhythm or script, reaches a project that keeps its own specialists/ folder)
card() { [ -f "$SPEC/$1.md" ] && { printf '%s' "$SPEC/$1.md"; return 0; }; [ -f "$TPLS/$1.md" ] && printf '%s' "$TPLS/$1.md"; }
# who records the owner's OK: the coordinator, the owner's session at the root of the registered project folder
isowner() { cos_owner "$root" "${CLAUDE_PROJECT_DIR:-$PWD}"; }
# the reviewers every session of this project ran: "<epoch> <session> start|end". A review one session's reviewer writes
# is new to every other session whose turn is open, so each turn's end reads the runs of them all. Appended only: a
# rewrite could drop the line another session is adding
runs=$(cos_cache reviewers "$(cd "$root" && pwd -P)")
ran() { mkdir -p "${runs%/*}"; echo "$(date +%s) $sid $1" >> "$runs"; }
# othersran FILE: a reviewer of another session was running when FILE was last written (one sent to the background has
# no end here: it counts for 3 hours, as in its own session). Each run counts alone, never the time between two
othersran() { [ -f "$runs" ] && awk -v me="$sid" -v now="$(date +%s)" -v m="$(date -r "$1" +%s 2>/dev/null || echo 0)" '
  $2 == me || now - $1 >= 10800 { next }
  $3 == "start" { if (!on[$2]++) s[$2] = $1; next }
  { if (!on[$2]) s[$2] = $1; else on[$2]--
    if (!on[$2] && m >= s[$2] && m <= $1 + 5) ok = 1 }
  END { for (i in on) if (on[i] && m >= s[i]) ok = 1; exit !ok }' "$runs"; }
# shownstate: the review state of what this event shows the owner: each page, picture or video it names by a plain path
# that exists (a published or sent file; a shell "open" of absolute paths and nothing else; a path in the answer).
# Anything it cannot read for sure (an address, a JSON escape, a root: folder, a path not found) asks for every screen
SHOWN='\.(html?|png|jpe?g|webp|gif|avif|svg|pdf|mp4|mov|webm|m4v|mkv)'
shownstate() {
  _l=; _cwd=$(jget cwd); _wr=$(cd "$wk" && pwd -P); set --
  case $in in *'\u'*|*'\/'*) ;; *) case $(jget hook_event_name) in
    Stop) _m=$(printf '%s' "$in" | sed -nE 's/.*"last_assistant_message" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 | sed -E 's/\\[nrt"]/ /g; s/\[[^][]*\]\(/ (/g')
      printf '%s' "$_m" | grep -Eqi 'localhost|(^|[^0-9.])(127|10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]|0\.0\.0\.0|\[::1?\]|[a-z0-9]\.local([^a-z0-9]|$)|screenshot' ||
        _l=$(printf '%s' "$_m" | grep -oiE "[^][ ()\`\"'<>|,;*]+$SHOWN([^A-Za-z0-9]|\$)" | sed -E 's/[^A-Za-z0-9]$//') ;;
    *) if [ "$(jget tool_name)" = Bash ]; then
        _l=$(printf '%s' "$in" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 |
          grep -E '^ *(open|xdg-open)( +(/[A-Za-z0-9._/@+-]+|\\"/[^"\\$`]+\\"))+ *$' | sed -E 's/^ *(open|xdg-open) +//; s/\\"/"/g' | grep -oE '"[^"]+"|[^ "]+' | tr -d '"')
      else case $in in *'"root"'*) ;; *)
_j=$(printf '%s' "$in" | grep -oE '"([^"\\]|\\.)*"' | sed 's/^"//; s/"$//')
        _l=$(printf '%s\n' "$_j" | grep -iE "$SHOWN\$")
        # anything else of the project in the same call (a folder, a component, a zip) may hold any screen
        printf '%s\n' "$_j" | grep -viE "$SHOWN\$" | { while IFS= read -r _s; do
          case $_s in /*) ;; */*|*.*) [ -d "$_cwd" ] || { case $_s in */*) exit 0 ;; esac; continue; }; _s=$_cwd/$_s ;; *) continue ;; esac
          [ "$_s" != "$_cwd" ] && [ -e "$_s" ] && case $(realp "$_s") in "$_wr"/*) exit 0 ;; esac; done; exit 1; } && _l= ;; esac; fi ;; esac ;; esac
  while IFS= read -r _s; do [ -n "$_s" ] || continue
    case $_s in *\\*) set --; break ;; /*) ;; *) [ -d "$_cwd" ] || { set --; break; }; _s=$_cwd/$_s ;; esac
    _s=$(realp "$_s"); case $_s in "$_wr"/*) [ -f "$_s" ] && { set -- "$@" "$_s"; continue; } ;; esac
    set --; break
  done <<EOF
$_l
EOF
  # a hook killed at its own time limit blocks nothing, so a check that runs out of time here says no
  # ponytail: about 80 screens reviewed one by one fit; a project with more names the file it shows
  cos_limit 2 sh "$SC" state "$wk" "$@"; _x=$?
  [ $_x != 124 ] || echo "the check of every screen of the project did not finish in time; show the screen by its own file, so only its review is checked"
  return $_x; }
# frozen: what the owner approved and froze, from the decisions in force that start with "Frozen:" and name
# "freeze: <path>, <path>" (relative to the project, or absolute inside it), each resolved like a written path. The
# project's own control files and the project folder itself never freeze: a session must still record and hand off
frozen() { [ -n "$project" ] && [ -f "$pdir/DECISIONS.md" ] || return 0; _fr=$(realp "$pdir"); _fl=$(printf '%s' "$_fr" | tr 'A-Z' 'a-z')
  _dd=$(realp "$DATA" 2>/dev/null | tr 'A-Z' 'a-z')
  cos_decisions "$pdir/DECISIONS.md" | cut -f2 | grep -i '^ *frozen:' | cos_freezepaths |
  while IFS= read -r _f; do case $_f in /*) ;; *) _f="$pdir/$_f" ;; esac
    _z=$(realp "$_f"); [ -n "$_z" ] || continue; _zl=$(printf '%s' "$_z" | tr 'A-Z' 'a-z')
    case $_zl in "$_fl"/decisions.md|"$_fl"/state.md|"$_fl"/track.md|"$_fl"/claude.md|"$_fl"/delivery.md|"$_fl"/.protocol.log|"$_fl"/board|"$_fl"/board/*|"$_fl"/specialists|"$_fl"/specialists/*|*/.chief-of-staff|*/.chief-of-staff/*|*/.owner-ok|*/.owner-items|*/.git|*/.git/*) continue ;; esac
    [ -n "$_dd" ] && case $_dd in "$_zl"|"$_zl"/*) continue ;; esac   # a folder that holds the plugin's own data
    case $_z in "$_fr"/*) printf '%s\n' "$_z" ;; esac
  done; }
# fsum PATH: what a frozen file or folder holds now (a folder: its files and their content), "missing" when gone
# Content is read for files under 20 MB, the first 500 of them; a bigger file, or one past 500, counts by its size and
# date (ls -ln), and every name counts, so an added or deleted file is seen in any folder (the hook has about 5 s)
fsum() { if [ -d "$1" ]; then (cd "$1" && find . -type f | LC_ALL=C sort | awk '{ print (NR <= 500 ? "c " : "l ") $0 }' | while read -r _k _f; do
      if [ "$_k" = c ] && [ -n "$(find "$_f" -prune -size -20480k)" ]; then printf '%s ' "$_f"; cksum < "$_f"; else ls -ln "$_f"; fi; done) | cksum
  elif [ -f "$1" ]; then if [ -n "$(find "$1" -prune -size -20480k)" ]; then cksum < "$1"; else ls -ln "$1"; fi; else echo missing; fi; }
# dropped: how many decisions in force say the owner dropped something
dropped() { [ -f "$pdir/DECISIONS.md" ] || { echo 0; return 0; }; cos_decisions "$pdir/DECISIONS.md" | cut -f2 | grep -ci '^ *dropped:'; return 0; }

# Flat JSON field (hook input is compact JSON); good enough for ids, names and booleans.
# wnorm: a search or link as compared (lower case, quotes and outer spaces dropped, spaces collapsed)
wnorm() { tr 'A-Z' 'a-z' | sed "s/[\`\"']//g; s/^[[:space:]]*//; s/[[:space:]]*\$//; s/[[:space:]][[:space:]]*/ /g"; }
jget() { printf '%s' "$in" | sed -n "s/.*\"$1\" *: *\"\{0,1\}\([^\",}]*\).*/\1/p" | head -n 1; }
# promptof MAX: the message as typed (JSON escapes undone), cut at MAX characters (0: all of it)
promptof() { printf '%s' "$in" | LC_ALL=C awk -v m="$1" '{ s = s $0 " " } END {
  i = index(s, "\"prompt\":"); if (!i) exit; s = substr(s, i + 9); sub(/^ *"/, "", s); o = ""
  for (j = 1; j <= length(s) && (m == 0 || length(o) < m); j++) { c = substr(s, j, 1)
    if (c == "\\") { j++; c = substr(s, j, 1); o = o ((c == "n" || c == "t" || c == "r") ? " " : c); continue }
    if (c == "\"") break; o = o c }
  print o }'; }
# owords: what the owner's message decides by its own words, one "drop<TAB>words" or "approve<TAB>words" line each.
# Text inside quotes is someone else's (a rule, a brief, a report) and a negated word decides nothing ("não esquece
# de", "esqueci", "not approved", "quase perfeito"). Accented letters are written as byte alternations (LC_ALL=C)
# ponytail: a word list, not a language model; a miss costs a reminder, never a block
owords() { promptof 4000 | tr 'A-Z' 'a-z' | LC_ALL=C awk '{ s = s $0 " " } END {
    while ((i = index(s, "\"")) > 0) { r = substr(s, i + 1); j = index(r, "\""); if (!j) { s = substr(s, 1, i - 1); break } s = substr(s, 1, i - 1) " " substr(r, j + 1) }
    lq = "\342\200\234"; rq = "\342\200\235"
    while ((i = index(s, lq)) > 0) { r = substr(s, i + 3); j = index(r, rq); if (!j) { s = substr(s, 1, i - 1); break } s = substr(s, 1, i - 1) " " substr(r, j + 3) }
    gsub(/(n(\303\243|\303\203|a)o|sem|nunca|nem|nada|quase|not|never|almost|isn.?t|wasn.?t) +([^ ]+ +)?(de +)?(esque|perfe|aprov|approv|deixa|desist|forget|drop)/, " x", s)
    s = " " s " "
    if (match(s, /[^a-z](esquece|esque(\303\247|\303\207|c)a|pode esquecer|deixa (pra|para) l(\303\241|\303\201|a)|n(\303\243|\303\203|a)o (quero|precisa|precisamos) mais|desiste|desista|forget (it|about|that|this|the)|never ?mind|drop (it|that|this)|scrap (it|that|this|the))[^a-z]/))
      print "drop\t" substr(s, (RSTART > 40 ? RSTART - 40 : 1), RLENGTH + 80)
    if (match(s, /[^a-z](perfeit(o|a|os|as)|aprovad(o|a|os|as)|aprovo|aprovei|approved|i approve|perfect|(ficou|est(\303\241|\303\201|a)|t(\303\241|\303\201|a)) ((\303\263|\303\223|o)tim(o|a)|lind(o|a))|love it)[^a-z]/))
      print "approve\t" substr(s, (RSTART > 40 ? RSTART - 40 : 1), RLENGTH + 80) }' | tr -d '"\\`\000-\010\013-\037'; }
# the role a brief names: "Role card: <role>", or the card's path "Role card: <root>/specialists/<role>.md", which
# the subagent reads itself (pasting 8-12 KB cards into every brief crowded out the task). A path elsewhere names no card
# A path may hold spaces (a folder in "My Drive"): it runs up to /specialists/<role>.md
roleof() { _r=$(printf '%s' "$in" | grep -o 'Role card: */[^"\\]*/specialists/[a-z-]*\.md' | head -n 1 | sed 's/^Role card: *//')
  if [ -n "$_r" ]; then case $_r in "$SPEC/"*) _r=${_r#"$SPEC/"}; _r=${_r%.md} ;; "$TPLS/"*) _r=${_r#"$TPLS/"}; _r=${_r%.md} ;; *) _r= ;; esac
  else _r=$(printf '%s' "$in" | grep -o 'Role card: *[^ "\\]*' | head -n 1 | sed 's/^Role card: *//'); case $_r in */*) _r= ;; esac; fi
  printf '%s' "$_r" | sed 's/[^a-z-].*//'; }

# codemd FILE: the file sits in a git repository whose top holds a build or test manifest (no fork: a walk up the path)
codemd() { _d=${1%/*}
  while [ -n "$_d" ]; do
    if [ -e "$_d/.git" ]; then
      for _m in package.json Cargo.toml pyproject.toml go.mod Package.swift project.yml Makefile tests test __tests__ spec .claude-plugin; do
        [ -e "$_d/$_m" ] && return 0; done
      return 1; fi
    _d=${_d%/*}; done
  return 1; }

sid=$(jget session_id | tr -cd 'A-Za-z0-9_-')
[ -n "$sid" ] || exit 0
# The owner's switch for one conversation: a message that starts with /chief-of-staff:off silences every gate and
# reminder of this conversation until one that starts with /chief-of-staff:on (simple work the gates only slow down).
# Only the owner's prompt switches it, never a tool call: an agent cannot turn its own gates off. Other conversations,
# and this one after /chief-of-staff:on, keep every gate
if [ "$(jget hook_event_name)" = UserPromptSubmit ] && cos_switch "$in"; then
  case $sw in off) mkdir -p "$DATA/turns"; : > "$DATA/turns/$sid.off"
      echo "chief-of-staff: OFF for this conversation. No gate, check or reminder of the plugin runs here until the owner types /chief-of-staff:on; other conversations keep them."; exit 0 ;;
    on) rm -f "$DATA/turns/$sid.off"; echo "chief-of-staff: ON again for this conversation; its gates count from this message." ;; esac
fi
# a session an agent starts (claude -p, a subagent brief) gets a prompt the agent wrote: no tool call of an agent carries
# the switch, so an agent cannot start a session with the gates off. Any tool (every alias and future name), matched
# with quotes and backslashes dropped ("o""ff" in a shell). Best effort: text built at run time ($x) still passes
if [ "$(jget hook_event_name)" = PreToolUse ]; then
  case $(printf '%s' "$in" | tr -d '"\\'"'"'`') in *chief-of-staff:off*) echo "Blocked by chief-of-staff: /chief-of-staff:off is the owner's switch for a conversation they type in. A command or a brief that carries it would start a session with the gates off. Leave it out." >&2; exit 2 ;; esac; fi
[ -f "$DATA/turns/$sid.off" ] && exit 0
st="$DATA/turns/$sid"   # per user, never shared /tmp
mkdir -p "$st"
mark() { : > "$st/$1"; echo x >> "$st/$1.count"; }
count() { [ -f "$st/$1.count" ] && wc -l < "$st/$1.count" | tr -d ' ' || echo 0; }

case $(jget hook_event_name) in
  UserPromptSubmit)
    rm -f "$st"/*
    : > "$st/start"   # notes modified after this are the turn's notes (whatever tool or path wrote them)
    # the commit the turn starts from: a screen file put back to it is no change (screens.sh changed); a commit id,
    # never a commit time, which anyone can set
    [ -z "$lite" ] && git -C "$wk" rev-parse -q --verify HEAD > "$st/head" 2>/dev/null
    # A subagent run in the background reports back as a new prompt, so the turn that applies its report would
    # count no specialist. Such a turn is credited with the background specialists started in the last 3 hours,
    # even when the owner wrote in between; the owner's own prompt gets no credit. A notice from another plugin
    # (a security review, a finished shell command) is not a subagent's report.
    # ponytail: the hand-back is known by its text and the window by age; an owner who types the marker gets the credit
    case $in in *'[Subagent hand-back]'*|*'<task-notification>'*[Aa]gent*)
      if [ -f "$st.bg" ]; then
        awk -v now="$(date +%s)" 'now - $1 < 10800' "$st.bg" > "$st.bg.new"; mv "$st.bg.new" "$st.bg"
        while read -r _t m; do mark "$m"; done < "$st.bg"
      fi ;; esac
    # The full text once per session: at its first prompt and after a compaction or a new start (the briefing
    # leaves $st.full); every other prompt gets one line. The text stays in context, and repeating 1-2 KB on
    # every prompt crowded out the work itself
    # The text goes out first, before any slow step, and is marked as seen only once it is out
    if [ -f "$st.full" ] || [ ! -f "$st.seen" ]; then
      pt=$( echo "Chief-of-staff protocol for this request (checked by hooks at the end of the turn):"
      echo "- A deliverable for other people or a decision that crosses areas goes through the specialists skill: at least one specialist and the independent reviewer, as subagents, each briefed with the line 'Role card: <role>' naming its card in $root/specialists/ (the subagent reads the card itself),$([ -z "$lite" ] && printf " a 'Library:' line,") and an 'Owner said:' line with the owner's constraints and corrections word for word. A new task from the owner (something to build or deliver) goes through the ambition skill first: it offers the bigger version to the owner as an option and never builds past the request. A question is answered at once, without ambition, specialists or a library note; when going deeper would help, the answer ends by offering it."
      echo "- Before you build, list the decisions the work depends on. The ones that shape what the owner will see or use (what gets built, reuse or rebuild, its look and format, its scope, what a sample is) are the owner's: ask, and build nothing on them before the answer. A decision is recorded only with the owner's own words in quotes and the time they said them. Engineering is the exception: how it is built under the hood (architecture, code, tests, security, performance, tooling, data model) is not the owner's area, and they do not want to be asked about it. Take it to what a top engineer would ship, decide it yourself, prove it with an outside judge, and tell the owner the result in one line."
      echo "- The owner's words hold from the moment they are said. What the owner approves or calls perfect stays intact in every later edit: a change becomes a new version in a new file, and 'add X' changes only X. A 'forget X' (esquece, deixa pra lá, never mind) is a decision at once, and no session proposes or works on X again unless the owner asks.$([ -n "$project" ] && printf " The coordinator records both with track.sh decide ('Frozen: <what> (owner: <their words>; freeze: <path>)' and 'Dropped: <what> (owner: <their words>)'); a thread sends them to the coordinator.") In a large task, count the request's real deliverables before producing the first (2 lanes = 2 submissions = 2 videos = 2 scripts) and show the list to the owner once to confirm."
      cos_fast "$root" && echo "- Hackathon pace (pace: fast): internal work (plans, code, cards) needs one specialist subagent, no reviewer. The independent reviewer runs only on what goes outside: the submission, the video, the README, messages to judges, partners or users. Independent work goes to parallel sessions, not one long turn."
      [ -z "$lite" ] && echo "- Research starts in the library: sh \"$L\" search <terms> (workspace: $root). Web search only for what the library lacks; design work (a design-system piece, a screen, a video) starts with fresh web research of what the top of the market shipped in the last months, which the library and memory never replace. Every new finding, decision, how-to or option becomes a note: sh \"$L\" new <finding|decision|howto|option|topic> <origin> <title>, then fill it. Hooks check every note."
      echo "- Facts that change (what runs in production, balances, public links, deploy state) are measured again before they are repeated, never copied from STATE.md or a card." )
      # one write: a reader that stops at the first line (grep -q) cannot cut the text before it is marked seen
      printf '%s\n' "$pt" && { rm -f "$st.full"; : > "$st.seen"; }
    fi
    # The owner's words that decide by themselves: a drop is recorded this turn (the coordinator's Stop holds until a
    # new Dropped: line), an approval is frozen. A report handed back or a notice is not the owner speaking
    # A brief ('Role card:') is the coordinator speaking, also when a thread shares the project's folder
    case $in in *'[Subagent hand-back]'*|*'<task-notification>'*|*'<side-sessions-event>'*|*'<ci-monitor-event>'*|*'Role card:'*) ow= ;; *) ow=$(owords) ;; esac
    if [ -n "$ow" ]; then own=; [ -n "$project" ] && isowner && own=1
      dw=$(printf '%s\n' "$ow" | sed -n 's/^drop\t//p' | head -n 1 | cut -c1-160)
      aw=$(printf '%s\n' "$ow" | sed -n 's/^approve\t//p' | head -n 1 | cut -c1-160)
      if [ -n "$dw" ]; then
        if [ -n "$own" ]; then printf '%s\n%s\n' "$(dropped)" "$dw" > "$st/drop"
          echo "chief-of-staff: the owner's message drops something (...$dw...). That is a decision now: record it this turn, before anything else, with sh \"$TS\" decide \"$pdir\" \"Dropped: <what> (owner: <their words>)\" owner. From now on no session proposes it or works on it unless the owner asks again."
        elif [ -n "$project" ]; then echo "chief-of-staff: this message drops something (...$dw...). Do not work on it; send it to the project's coordinator, which records it in DECISIONS.md."
        else echo "chief-of-staff: the owner's message drops something (...$dw...). That is a decision for the rest of this work: do not propose it or work on it unless the owner asks again."; fi
      fi
      if [ -n "$aw" ]; then
        if [ -n "$own" ]; then echo "chief-of-staff: the owner approved something in this message (...$aw...). It stays intact from now on: record it with sh \"$TS\" decide \"$pdir\" \"Frozen: <what> (owner: <their words>; freeze: <file or folder, relative to the project>)\" owner. Later edits leave it as it is: a change is a new version in a new file, and a request to add X changes only X."
        elif [ -n "$project" ]; then echo "chief-of-staff: this message approves something (...$aw...). It stays intact in every later edit (a change is a new version in a new file); send the approval to the project's coordinator, which freezes it in DECISIONS.md."
        else echo "chief-of-staff: the owner approved something in this message (...$aw...). It stays intact in every later edit: a change is a new version in a new file, and a request to add X changes only X."; fi
      fi
    fi
    # what is frozen as the turn starts, so a shell command that changes it is seen at the turn's end
    [ -n "$project" ] && frozen | while IFS= read -r z; do printf '%s\t%s\n' "$z" "$(fsum "$z")"; done > "$st/frozen"
    # Every other prompt gets nothing: a one-line reminder on all of them (485 prompts, 82% with no specialist due)
    # pushed specialists onto trivial questions. The full text stays in context and the Stop gate still checks
    [ -n "$lite" ] && exit 0
    # first use: trust the settings as they are
    [ -f "$(cos_cfgrec "$root")" ] || cos_cfgsave "$root"
    [ $lst = 0 ] || { sh "$L" where | sed -n 2p; exit 0; }
    # the turn-end gate reads only the turn's notes while its index is fresh: refresh it now, in the background
    ( sh "$L" index </dev/null >/dev/null 2>&1 & )
    # what the company already knows about this request; skipped for an external or very large library (hook time budget)
    case $lib in "$root"/*) ;; *) exit 0 ;; esac
    [ "$(cos_ids "$lib" | wc -l)" -le 3000 ] || exit 0
    # a library whose automatic lookup did not finish inside its budget (a slow disk) is skipped until a note is added
    slow=$(cos_cache slow "$lib")
    [ "$slow" -nt "$lib/notes" ] && { echo "Library lookup skipped (too slow on this disk): run sh \"$L\" search <terms>."; exit 0; }
    q=$(promptof 300)
    [ -n "$q" ] || exit 0
    # The hook dies at 5 s and a killed hook loses everything it printed: the marker is written before the lookup
    # and removed only when the lookup ends inside its 2.5 s budget, so a lookup cut short is not tried again
    mkdir -p "${slow%/*}"; : > "$slow"
    cos_limit 2.5 sh "$L" search --auto "$q" && rm -f "$slow"
    ;;
  PostToolUse)
    tool=$(jget tool_name)
    case $tool in
      Agent)
        role=$(roleof)
        case $role in ''|utility) ;; reviewer) mark reviewer ;; *) mark specialist ;; esac
        # a background launch: Claude Code's result object says status async_launched (the hook never sees the
        # "Async agent launched" text the model reads), so its report, handed back later, carries the credit
        case $role in ''|utility) ;; *) case $in in *'"status":"async_launched"'*|*'"status": "async_launched"'*|*'"run_in_background":true'*|*'"run_in_background": true'*)
          [ "$role" = reviewer ] && m=reviewer || m=specialist; echo "$(date +%s) $m" >> "$st.bg" ;; *) [ "$role" = reviewer ] && [ -n "$project" ] && ran end ;; esac ;; esac
        mark agent ;;
      WebSearch|WebFetch) mark web
        # what was searched or fetched, so a proposal's Searches: can be matched to a search this turn really ran
        printf '%s\n' "$in" | sed -nE 's/.*"(query|url)" *: *"(([^"\\]|\\.)*)".*/\2/p' | head -n 1 | wnorm >> "$st/webq" 2>/dev/null
        # research is never held back: once per turn, a project with a library is reminded to search it and to
        # keep what the research found (a block here made research cost more than a short answer that skipped it)
        if [ -z "$lite" ] && [ $lst = 0 ] && [ ! -f "$st/webnote" ]; then : > "$st/webnote"
          _q=$(printf '%s' "$L" | tr -d '"\\\000-\037'); _s=
          [ -f "$st/library" ] || _s="Search the library for what the company already knows: sh '$_q' search <terms>. "
          printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"chief-of-staff: this turn researched the web. %sSave each new finding as a note: sh %s new <finding|decision|howto|option|topic> <origin> <title>."}}\n' "$_s" "'$_q'"
        fi ;;
      Write|Edit|MultiEdit)
        # jget stops at a comma: read the whole string, and trust it only if the raw input closes it right after
        fp=$(printf '%s' "$in" | sed -n 's/.*"file_path" *: *"\([^"]*\)".*/\1/p' | head -n 1); ok=
        case $in in *"\"file_path\":\"$fp\""*|*"\"file_path\": \"$fp\""*) ok=1 ;; esac
        fp0=$fp
        nope() { echo x >> "$st/rejected.count"; echo "Library note rejected: $1" >&2; exit 2; }
        # the library that holds the file, whichever it is (the session's, or the other one)
        wl=/nonexistent-library; wn=
        if [ "$ok" = 1 ] && [ -z "$lite" ]; then
          o=$(cos_libs "$root" | while IFS="$TAB" read -r n q; do case $fp in ("$q"/*) printf '%s\t%s\n' "$n" "$q"; break ;; esac; done)
          [ -n "$o" ] && { wn=${o%%"$TAB"*}; wl=${o#*"$TAB"}; }
        fi
        pers=; [ -n "$lite" ] || pers=$(cos_lib "$root")
        case "$ok:$fp" in
          1:"$wl/notes/"*/./*|1:"$wl/notes/"*/../*|1:"$wl/notes/"*//*|1:"$wl/notes/"./*|1:"$wl/notes/"../*)
            nope "write it by its plain path, $wl/notes/<id>.md (no ./, ../ or //)" ;;
          1:"$wl/notes/"*/*) nope "notes live directly in $wl/notes/, not in subfolders (link related notes with [[id]] instead): move $fp there" ;;
          1:"$wl/notes/"*.md)   # a note: checked now, while the agent still has it in context
            if p=$(sh "$L" --lib "$wn" check "$fp"); then mark saved; [ -n "$p" ] && echo "$p"
            else nope "fix it now, in $fp:
$p"; fi ;;
          1:"$wl/notes/"*) nope "a note is a .md file named <id>.md: rename $fp" ;;
          1:"$wl/"*) ;;   # inbox and templates: not a note, not a deliverable
          1:"$root/knowledge/"*) [ "$pers" = "$root/knowledge" ] || nope "the library moved to $pers; $root/knowledge is not read. Write the note in $pers/notes/ and delete $fp" ;;
          *) case $in in
          *.md\"*|*.html\"*|*.pptx\"*|*.docx\"*|*.pdf\"*) case $in in *STATE.md\"*|*"/board/"*) ;; *) ctl=; fp=$(jget file_path)
              # jget stops at , } or a quote: trust fp only if the raw input closes the string right after it. The
              # project's own TRACK.md / DELIVERY.md, its settings and Claude's memory (an owner preference) are not deliverables
              case $in in *"\"file_path\":\"$fp\""*|*"\"file_path\": \"$fp\""*)
                case $fp in "$wk/TRACK.md"|"$wk/DELIVERY.md"|*/CLAUDE.md|*/.claude/*|"$wk/specialists/"*|"$wk/ROUTING.md"|"$wk/design/reviews/"*|"$wk/design/SYSTEM.md"|"$wk/design/options/"*) ctl=1 ;;
                  # a .md inside a code repository (git, plus a build or test manifest at its top) is code or its docs,
                  # covered by its own tests: a skill, a template, docs/. Its README goes public and DECISIONS.md holds
                  # guarded decisions, so both still count; a letter or a deck outside a code repository always counts
                  */[Rr][Ee][Aa][Dd][Mm][Ee].md|*/DECISIONS.md) ;;
                  *.md) codemd "$fp" && ctl=1 ;; esac ;; esac
              # An Edit of a file this session already put through specialists and the reviewer is a revision the
              # owner asked for ("Sim, ajusta"), not a new deliverable: half the turn-end pushes in real use were such
              # follow-ups. A Write (a new file or a full rewrite) and DECISIONS.md (guarded decisions) always count
              [ -n "$ctl" ] || { printf '%s\n' "$fp" >> "$st/files"
                case "$tool:$fp" in Edit:*/DECISIONS.md|MultiEdit:*/DECISIONS.md|Write:*/DECISIONS.md) mark deliverable ;;
                  Write:*) mark deliverable; dl=1 ;;
                  *) grep -qxF -- "$fp" "$st.reviewed" 2>/dev/null || { mark deliverable; dl=1; } ;; esac; } ;; esac ;;
        esac ;; esac ;;
    esac
    case $in in *library.sh*search*|*"$lib/"*|*"$root/knowledge"*) [ "$tool" = Write ] || [ "$tool" = Edit ] || mark library ;; esac
    # a file written beside one with nearly its name and the same extension (THREE-MACHINE.md next to
    # THREE-MACHINES.md): two copies drift apart and each reader picks one. Same name once letter case, separators
    # and a final s are dropped; index.js beside index.html is a different file. A notice, never a block
    if [ "$tool" = Write ] && [ "$ok" = 1 ]; then case $fp0 in "$wl/"*) ;; "$root"/*)
      nd=$(ls -A "${fp0%/*}" 2>/dev/null | B="${fp0##*/}" LC_ALL=C awk 'function e(s) { s = tolower(s); return match(s, /\.[a-z0-9]+$/) ? substr(s, RSTART) : "" }
        function k(s) { s = tolower(s); sub(/\.[a-z0-9]+$/, "", s); gsub(/[^a-z0-9]/, "", s); sub(/s$/, "", s); return s }
        BEGIN { t = k(ENVIRON["B"]); x = e(ENVIRON["B"]) } $0 != ENVIRON["B"] && length(t) > 2 && e($0) == x && k($0) == t { print; exit }' | tr -d '"\\\000-\037')
      [ -n "$nd" ] && printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"chief-of-staff: %s has nearly the same name as %s in the same folder: check whether one duplicates the other."}}\n' "$(printf '%s' "${fp0##*/}" | tr -d '"\\\000-\037')" "$nd" ;; esac; fi
    # screens: a review is checked as it is written (an incomplete one is rejected now, while the reviewer has it in
    # context); a change of screen code is recorded for the review gate, and once per turn the session is told what
    # a screen needs before the owner sees it (one JSON per hook: not on a write that already got the notice above)
    if [ -z "$lite" ] && [ "${ok:-}" = 1 ] && sfp=$(inroot "$fp0"); then rr=$(cd "$wk" && pwd -P); case $sfp in
      "$rr"/design/reviews/options/*.md)   # a reference review: every link of the proposal, opened, with its verdict
        p=$(sh "$SC" optreview "$sfp") || { echo x >> "$st/rejected.count"; echo "Reference review rejected: fix ${sfp#"$rr/"} now. It needs:
$p" >&2; exit 2; } ;;
      "$rr"/design/options/*.md)   # a proposal: fresh web research this turn, 2-3 references with link, date, what we take
        p=$(sh "$SC" options "$sfp"); pr=$?
        if [ ! -f "$st/web" ]; then p="${p:+$p
}- fresh web research: this turn ran no web search before writing it (the library and memory never replace it): search the web for what the top of the market shipped in the last months, then write the proposal again"; pr=1
        elif [ -z "$(sh "$SC" searches "$sfp" | wnorm | while IFS= read -r q; do [ -n "$q" ] && grep -qxF -e "$q" -- "$st/webq" 2>/dev/null && { echo 1; break; }; done)" ]; then p="${p:+$p
}- Searches: at least one search this turn ran for this piece, written exactly as it ran (the query, or the link fetched)"; pr=1; fi
        rd=$(sed -n 's/\r$//; s/^[*_ -]*[Rr]esearched[*_ ]*: *\([0-9-]*\).*/\1/p' "$sfp" | head -n 1)
        [ "$rd" = "$(date +%F)" ] || { p="${p:+$p
}- Researched: today's date, $(date +%F): the research behind it runs now"; pr=1; }
        [ $pr = 0 ] || { echo x >> "$st/rejected.count"; echo "Proposal rejected: fix ${sfp#"$rr/"} now. It needs:
$p" >&2; exit 2; } ;;
      "$rr"/design/reviews/*.md)
        p=$(sh "$SC" review "$sfp") && p=; pn=$(sh "$SC" names "$wk" "$sfp") || p="${p:+$p
}$pn"
        [ -z "$p" ] || { echo x >> "$st/rejected.count"; echo "Screen review rejected: fix ${sfp#"$rr/"} now. It needs:
$p" >&2; exit 2; } ;;
      *) if sk=$(printf '%s' "$in" | sh "$SC" kind "$sfp"); then sh "$SC" touch "$wk" "$sfp"
          if [ ! -f "$st/screens" ] && [ -z "${nd:-}" ]; then : > "$st/screens"
            ns=; sh "$SC" system "$wk" "$sk" >/dev/null 2>&1; [ $? = 4 ] && ns=" This project keeps no design system yet: propose it to the owner now, before the next new screen or video (which waits for it). Copy the template to design/SYSTEM.md; for each piece, what the project already uses is one option ('## Option A (current)' with From: its file) beside 1-2 fresh references from web research; the reviewer opens every link; the owner picks."
            [ "$sk" = video ] && what="video (a composition or a render)" || what="screen code"
            said=1; printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"chief-of-staff: this turn changes %s (%s). It follows the project design system (design/SYSTEM.md) and reaches the owner only after the independent reviewer (Role card: reviewer) compared it side by side with the references the owner picked (saved screenshots or stills of both) and wrote design/reviews/<YYYY-MM-DD HHMM> <name>.md with Verdict: pass, References: and Side by side:. Showing it before a passing review (an Artifact, a file sent, a link or a localhost address in the answer) is blocked.%s"}}\n' "$what" "$(printf '%s' "${sfp#"$rr/"}" | tr -d '"\\\000-\037')" "$ns"
          fi
        fi ;; esac; fi
    # In a large task the request's real deliverables are counted, and the list goes to the owner once, before the
    # first one is made: the first deliverable a session writes says so (one JSON per call: not when a notice above
    # already holds this one; the next deliverable carries it then)
    if [ -n "${dl:-}" ] && [ -z "${nd:-}" ] && [ -z "${said:-}" ] && [ ! -f "$st.dlist" ]; then : > "$st.dlist"
      printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"chief-of-staff: this is the first deliverable this session writes. In a large task the real deliverables of the request are counted before the first one is made (2 lanes = 2 submissions = 2 videos = 2 scripts), and the list goes to the owner once to confirm%s. If that list was not shown yet, show it now, before producing more."}}\n' "$([ -n "$project" ] && ! isowner && printf ' (a thread sends it to its coordinator)')"
    fi
    ;;
  PreToolUse)
    case $(jget tool_name) in
      Agent)
        role=$(roleof)
        [ "$role" = utility ] && exit 0
        # a built-in read-only helper (search, a web page, Claude Code docs) is a utility by its type: its launch was
        # blocked for a missing role card, a wasted round each time. It earns no specialist credit either way
        [ -z "$role" ] && case $(jget subagent_type) in Explore|web-fetch|claude-code-guide) exit 0 ;; esac
        if [ -n "$role" ] && [ -n "$(card "$role")" ]; then
          [ -n "$lite" ] || case $in in *"Library:"*) ;; *)
            echo "Blocked by chief-of-staff: the brief must carry what the library already knows. Add a line 'Library: [[id]] [[id]] ...' with the notes from library.sh search, or 'Library: none found for <terms>'." >&2
            exit 2 ;; esac
          [ "$role" = reviewer ] && [ -n "$project" ] && ran start
          # no 'Ambition | judge' line is required: a goal and a judge the brief had to invent made a specialist
          # build past the request (19/11: a panel sample turned into two renders to satisfy its judge)
          exit 0
        fi
        cards=$(ls "$SPEC" "$TPLS" 2>/dev/null | sed -n 's/\.md$//p' | sort -u | tr '\n' ' ')
        echo "Blocked by chief-of-staff: every subagent brief names its role card. Add the line 'Role card: <role>' (the role name is enough, for example 'Role card: researcher'), and tell the subagent to read $SPEC/<role>.md itself; do not paste the card. Cards: ${cards:-none found}. For a search or file-reading helper, write 'Role card: utility'." >&2
        exit 2 ;;
      Artifact|SendUserFile)   # a page, a picture or a video put in front of the owner: only after its review passed
        [ -n "$project" ] || exit 0
        case $(jget action) in ''|publish) ;; *) exit 0 ;; esac
        # a page or file that carries references the reviewer has not cleared does not reach the owner either
        ul=$(sh "$SC" unreviewed "$wk" 2>/dev/null)
        if [ -n "$ul" ]; then
          case $in in *'\u'*|*'\/'*) echo "Blocked by chief-of-staff: references in design/options/ are not cleared by the independent reviewer yet, and this call names its file with JSON escapes the check cannot read. Write the path plainly, or run the reviewer first. $SYSTEM_HOW" >&2; exit 2 ;; esac
          printf '%s' "$in" | grep -Eo '"[^"]+\.[A-Za-z0-9]{1,5}"' | tr -d '"' | while IFS= read -r f; do
            case $f in /*) ;; *) f="$wk/$f" ;; esac; [ -f "$f" ] || continue
            for u in $ul; do grep -qF "$u" "$f" 2>/dev/null || continue
              echo "Blocked by chief-of-staff: ${f#"$root/"} shows the owner a reference the independent reviewer has not cleared ($u): the owner sees only references whose reviewer opened every link and passed them (design/reviews/options/, newer than the proposal). Run the reviewer first. $SYSTEM_HOW" >&2; exit 2; done
          done || exit 2
        fi
        case $(printf '%s' "$in" | tr 'A-Z' 'a-z') in *.html\"*|*.htm\"*|*.png\"*|*.jpg\"*|*.jpeg\"*|*.webp\"*|*.gif\"*|*.avif\"*|*.svg\"*|*.pdf\"*|*.mp4\"*|*.mov\"*|*.webm\"*|*.m4v\"*|*.mkv\"*) ;; *) exit 0 ;; esac
        why=$(shownstate) && exit 0
        echo "Blocked by chief-of-staff: the project's screens are not cleared to reach the owner: $why
$REVIEW_HOW" >&2
        exit 2 ;;
      Write|Edit|MultiEdit|NotebookEdit|Bash)   # the marker says where the library lives: only the owner edits it
        [ -n "$lite" ] && exit 0
        # macOS file names ignore case: .CHIEF-OF-STAFF is the marker, and so is .owner-oK with a Kelvin sign (cos_fold)
        lc=$(printf '%s' "$in" | tr 'A-Z' 'a-z' | cos_fold)
        case $(jget tool_name) in
          Bash)
            # DECISIONS.md is the coordinator's: a thread records a decision only through track.sh decide, which appends a
            # line that replaces nothing (and refuses a freeze or a drop), and reads the file with the Read or Grep tool.
            # Any shell command of a thread that names it is blocked (no shell parser can tell every read from a write),
            # except a plain git add, commit or status, so the handoff commits the files it touched by name: plain words
            # and paths, at most one -m "message" of plain words; a JSON escape (\n), $, a chain or a redirect refuses it
            if [ -n "$project" ] && ! isowner && printf '%s' "$lc" | grep -q 'decisions\.md' &&
              ! printf '%s' "$lc" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 |
                grep -Eq '^ *git +(add|commit|status)( +([-a-z0-9._/]+|-m +\\"[a-z0-9 ._,:-]*\\"))* *$'; then
              echo "Blocked by chief-of-staff: DECISIONS.md is written by the project's coordinator. Read it with the Read or Grep tool; record a decision with sh \"$TS\" decide <project> \"<decision>\" <who>; what the owner froze, dropped or lifted goes to the coordinator." >&2; exit 2
            fi
            # opening a page or a local server in the owner's browser (open, xdg-open, start) is showing the screen
            # ponytail: a word list, not a shell parser; the Artifact and SendUserFile blocks are the hard part
            rl=$(cd "$wk" && pwd -P | tr 'A-Z' 'a-z')
            if [ -n "$project" ] && printf '%s' "$lc" | grep -Eq '(^|[^a-z0-9_.-])(open|xdg-open|gio +open|start|sensible-browser|x-www-browser|firefox|chromium|google-chrome|webbrowser|open +location|osascript)([^a-z0-9_.-]|$)' &&
              printf '%s' "$lc" | grep -Eq "localhost|127\\.[0-9]|0\\.0\\.0\\.0|\\[::1?\\]|https?://(10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|[^/\"]*\\.local([:/\"]|$))|\\.html?([^a-z]|$)|\\.(png|jpe?g|webp|gif|avif|svg|pdf|mp4|mov|webm|m4v|mkv)([^a-z0-9]|$)|$(printf '%s' "$rl" | sed 's/[][\\.*^$+?(){}|]/\\\\&/g')"; then
              why=$(shownstate) || { echo "Blocked by chief-of-staff: this opens a screen for the owner, and the project's screens are not cleared to reach the owner: $why
$REVIEW_HOW" >&2; exit 2; }
            fi
            # ponytail: a word list, not a shell parser; the files are also read-only on disk.
            # A command that names them and could write them is blocked
            blk=
            # the command alone, JSON escapes undone enough for matching (\t, \n, \" become plain)
            cq=$(printf '%s' "$lc" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | sed 's/\\[tn]/ /g; s/\\"/"/g' | head -n 1)
            uq=$(printf '%s' "$cq" | tr -d "\"'\\\\")
            # the names, or a glob or brace that could spell them (.[c]hief, .l*, ?library, {.,x}library)
            # ponytail: a name built in a variable (a=.chi; ...${a}ef) is not seen; the files are read-only on disk
            LIT='\.chief|\.library|cos-cfg|owner-ok|owner-items|plugins/data'   # not "chief-of-staff": the plugin's own folder has that name; plugins/data holds the project list and the library setting
            # a glob at the start of a path or right after a redirect (a regex .* inside a word, foo.*bar or (.*?), is
            # not one), a glob after a piece of a name (.ch*, .l?brary, .own?r-ok), or a glob before one (?library, *-ok)
            GLOB='(^|[ /=]|(^|[^a-z_:-])[0-9]*>+ *)\.[][?*]|(^|[^a-z0-9_.-])\.(c(h(i(e(f)?)?)?)?|l(i(b(r(a(r(y)?)?)?)?)?)?|o(w(n(e(r(-(o(k)?|i(t(e(m(s)?)?)?)?)?)?)?)?)?)?)[][?*]|[][?*](l?ibrary|c?hief)|[][?*][a-z]*-(ok|items)([^a-z0-9_-]|$)'
            # the command as the shell reads it: JSON undone, quote characters dropped. In a grep command a quoted or
            # escaped * ? [ ] { } , is part of a pattern, so it is made inert there (^?? .*\.owner is no glob); in
            # any other command it stays, since python glob(), find -name or sh -c can still expand it. There an
            # opening quote, or a quote character inside quotes (python -c "glob(\".*\")"), starts a path (glob(".*")
            # reads as /.*) and a quoted space is part of a name, not a gap
            # between words (re.sub(r"by: .*") is no glob)
            GV='function dec(s,   o, i, c, d) { o = ""
                for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
                  if (c == "\\") { i++; d = substr(s, i, 1); c = d == "n" ? "\n" : (d == "t" || d == "r") ? " " : d == "u" ? "_" : d; if (d == "u") i += 4 }
                  o = o c }
                return o }
              function fix(t,   w) { gsub(M "[\"\047]", M "/", t); w = t; sub(/^[ \t(!{]*([a-z_][a-z0-9_]*=[^ ]* +)*/, "", w)
                if (w ~ /^([^ ]*\/)?[ef]?grep( |$)/) gsub(M "[][?*{},]", "_", t); else gsub(M " ", "_", t)
                gsub(M, "", t); return t }
              BEGIN { M = sprintf("%c", 1) }
              { s = dec($0); n = length(s); out = ""; seg = ""; q = 0
                for (i = 1; i <= n; i++) { c = substr(s, i, 1)
                  if (q == 0) {
                    if (c == ";" || c == "&" || c == "|" || c == "\n") { out = out fix(seg) c; seg = ""; continue }
                    if (c == "\\") { i++; seg = seg M substr(s, i, 1); continue }
                    if (c == "\047") { q = 1; seg = seg M "/"; continue }
                    if (c == "\"") { q = 2; seg = seg M "/"; continue }
                    seg = seg c; continue }
                  if ((q == 1 && c == "\047") || (q == 2 && c == "\"")) { q = 0; continue }
                  if (q == 2 && c == "\\") { i++; c = substr(s, i, 1) }
                  seg = seg M c }
                printf "%s\n", out fix(seg) }'
            gv=$(printf '%s' "$lc" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 | LC_ALL=C awk "$GV")
            # grep -q exits 2 on a broken pattern: count that as a match, never as a pass
            hit() { grep -Eq "$LIT|$GLOB"; [ $? != 1 ]; }
            # the names also as the shell joins them (.owner-"ok" is .owner-ok): gv marks that quote as a path start
            sus=; printf '%s\n' "$gv" | hit && sus=1
            printf '%s\n' "$uq" | grep -Eq "$LIT"; [ $? != 1 ] && sus=1
            # $'\056library': only a numeric, \x or \u escape can spell a dot or a letter ($'a\nb' cannot)
            printf '%s' "$cq" | grep -Eq "\\\$'[^']*\\\\[0-7xu]" && sus=1
            # a brace builds names: expand every one, nested and ranges too, and test what it makes. A range over
            # punctuation ({-../}) can make a dot, and too many expansions fail closed
            BX='function emit(s,   p, b, q, k, a, j, lo, hi, c) {
                if (++N > 300) { print ".chief"; return }
                if (match(s, /\{[^{} ]*,[^{} ]*\}/)) {
                  p = substr(s, 1, RSTART - 1); b = substr(s, RSTART + 1, RLENGTH - 2); q = substr(s, RSTART + RLENGTH)
                  k = split(b, a, ","); for (j = 1; j <= k; j++) emit(p a[j] q); return }
                if (match(s, /\{[^{} ]\.\.[^{} ](\.\.[0-9]+)?\}/)) {
                  p = substr(s, 1, RSTART - 1); q = substr(s, RSTART + RLENGTH)
                  lo = index(CH, substr(s, RSTART + 1, 1)); hi = index(CH, substr(s, RSTART + 4, 1))
                  if (!lo || !hi) { print ".chief"; return }
                  if (lo > hi) { c = lo; lo = hi; hi = c }
                  for (j = lo; j <= hi; j++) emit(p substr(CH, j, 1) q); return }
                print s }
              BEGIN { CH = "0123456789abcdefghijklmnopqrstuvwxyz" }
              { N = 0; emit($0) }'
            [ -z "$sus" ] && printf '%s\n' "$gv" | LC_ALL=C awk "$BX" | hit && sus=1
            # 2>&1 and >/dev/null write nothing. Whole words only: a folder named "firmware" is not rm.
            # Reading them is fine: sed without -i or a w/e command, awk without system() or a pipe into sh, and a
            # plain git log/show/status/blame/ls-files/cat-file/rev-parse/diff/branch (no option before the
            # subcommand, no GIT_* variable, pager, textconv, external diff or --output, which can run a command)
            if [ -n "$sus" ]; then
              case $(printf '%s' "$uq" | sed 's|[0-9]*>&[0-9]||g; s|[0-9]*>> */dev/null||g; s|[0-9]*> */dev/null||g') in *">"*) blk=1 ;; esac
              printf ' %s \n' "$uq" | grep -Eq '[^a-z0-9_.-]sed( .*)?( -[a-z]*i|--in-place|[[:space:];{}/0-9$!][we]([^a-z0-9_-]|$))|system|--output|-delete|\| *(ba|da|z)?sh([^a-z0-9_.-]|$)' && blk=1
              gr='s/(^|[^a-z0-9_.-])git +(log|show|status|blame|ls-files|cat-file|rev-parse|diff|branch)([^a-z0-9_.-]|$)/\1 \3/g'
              case $uq in *git_*|*pager*|*textconv*|*ext-diff*|*external*|*exec-path*|*config-env*|*alias.*) gr= ;; esac
              printf ' %s \n' "$uq" | sed -E "${gr:-s/^//}" |
                grep -Eq '[^a-z0-9_.-](tee|mv|cp|rm|perl[0-9.]*|python[0-9.]*|ln|dd|install|rsync|touch|truncate|chmod|chflags|chown|chgrp|xattr|unlink|shred|tar|unzip|gunzip|patch|ditto|sponge|node|deno|bun|ruby|php|lua|swift|osascript|git|ed|ex)([^a-z0-9_.-]|$)' && blk=1
            fi
            if [ -z "$blk" ]; then
              # the plugin's own read-only commands, the ones the hooks already run by themselves, skip the permission
              # prompt (not the user's decision): one call of library.sh or track.sh at this plugin's own path, a
              # read-only subcommand, no shell syntax, and paths only inside the workspace. Anything else goes on to
              # the checks below and keeps the normal prompt; Claude Code's deny and ask rules still apply over this
              ro=; [ "$(printf '%s' "$in" | grep -o '"command" *:' | wc -l | tr -d ' ')" = 1 ] &&
                ro=$(printf '%s' "$in" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1)
              case $ro in *\\[!\"]*|*\\) ro= ;; esac   # a JSON escape other than \" (\n, \t, \\, \u): no
              ro=$(printf '%s' "$ro" | sed 's/\\"/"/g'); H=$(cd "$(dirname "$0")" && pwd); r=
              case $H in *[\"\'\$\`\\]*) ro= ;; esac
              for s in library track; do for q in '"' "'" ''; do
                [ -z "$q" ] && case $H in *[!A-Za-z0-9_./-]*) continue ;; esac
                case $ro in "sh $q$H/$s.sh$q "*) r="$s ${ro#"sh $q$H/$s.sh$q "}" ;; esac; done; done
              if [ -n "$r" ] && ! printf '%s' "$r" | LC_ALL=C grep -q '[][$`\;&|<>(){}*?!#~^[:cntrl:]]' &&
                printf '%s\n' "$r" | grep -Eqx 'library (search|similar|check|gate|doctor|backlinks|brief|where|libs)( .*)?|track (check|brief|status|items) .+'; then
                # each argument as the shell reads it (quotes join words); an unbalanced quote: no
                out=1; ws=$(printf '%s\n' "$r" | awk '{ q = ""; w = ""; for (i = 1; i <= length($0); i++) { c = substr($0, i, 1)
                    if (q == "" && (c == "\"" || c == "\047")) { q = c; continue } if (c == q) { q = ""; continue }
                    if (q == "" && c == " ") { if (w != "") print w; w = ""; continue } w = w c }
                  if (q != "") exit 1; if (w != "") print w }') || out=
                # a path is absolute and, symlinks resolved, inside the workspace (a relative one is read from a folder
                # the hook does not know); track.sh, library.sh check and gate take only paths, the rest only words
                rr=$(cd "$root" && pwd -P); k=0; pa=   # compared as written: on Linux Ws and ws are two folders
                while IFS= read -r w; do k=$((k + 1)); [ $k -le 2 ] && { [ $k = 2 ] && case $r in track*|"library check"*|"library gate"*) pa=1 ;; esac; continue; }
                  case $w in */*|.*) [ -n "$pa" ] || out= ;; *) [ -z "$pa" ] || out= ;; esac
                  [ -n "$pa" ] && case $w in /*) case $(realp "$w") in "$rr"|"$rr"/*) ;; *) out= ;; esac ;; *) out= ;; esac; done <<WS
$ws
WS
                [ -n "$out" ] && { echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"chief-of-staff: its own read-only command"}}'; exit 0; }
              fi
              # ponytail: a word match, not a shell parser. Quotes, backslashes and tabs are dropped first, so u''se or
              # "join" count, and a script name anywhere in a word counts (a renamed copy, my-library.sh, too)
              nq=$(printf '%s' "$cq" | tr -d "\"'\\\\")
              # a variable that holds a script (L=.../library.sh) is that script wherever it is used, and the
              # assignment alone runs nothing: rewrite "$L" as library.sh and drop the assignment, then match as usual
              for _s in library track project; do
                for _v in $(printf '%s\n' "$nq" | grep -oE "(^|[^a-z0-9_])[a-z_][a-z0-9_]*=[^ ;&|]*$_s\\.sh" | sed -E 's/^[^a-z_]*//; s/=.*//' | sort -u); do
                  nq=$(printf '%s\n' "$nq" | sed -E "s/(^|[^a-z0-9_])$_v=[^ ;&|]*$_s\\.sh/\\1$_v=/g; s/\\\$\\{?$_v\\}?([^a-z0-9_]|\$)/$_s.sh\\1/g")
                done
              done
              # A script reads its subcommand from its first argument (library.sh: after --lib <name>), so it is the
              # word right after the script name. That word is ok/use/join/... , or it is not literal: a variable,
              # $(...), a brace or a glob ($ ` { ? * [). A script fed from stdin (xargs, find -exec, source, its text
              # piped into a shell) has no visible subcommand and counts too.
              DYN='[^ ;&|]*[][$`{?*]'
              FEED='[^;&]*\| *([^ ]*/)?(xargs|sh|bash|zsh|dash|ksh|source|eval)([^a-z0-9_.-]|$)'
              # the dot command sits where a command starts, or right after an opening backtick: the dot ending a
              # sentence ("(freeze f78). Owner", "`portal`. Then") is none
              FROM='((^|[^a-z0-9_.-])(xargs|parallel|-exec|-execdir|source)|(^|[ ;&|({!]|(^|[ =(])`)\.)( [^;&|]*)? [^ ;&|]*'
              # the owner's OK on a project step, and any script run with ok first (a renamed copy of track.sh)
              if printf '%s\n' "$nq" | grep -Eq "track\\.sh +($DYN|ok([^a-z0-9_.-]|\$))|[^ ]\\.sh +ok([^a-z0-9_.-]|\$)|track\\.sh$FEED|<+ *[^ ;&|]*track\\.sh|${FROM}track\\.sh *([)\`;&|]|\$)"; then
                # the session's own folder comes from Claude Code, not from the shell: a cd cannot fake the coordinator
                isowner || { echo "Blocked by chief-of-staff: only the project's coordinator (the owner's conversation at the root of the project folder) records the owner's OK. Write the request on the project's card; the coordinator asks the owner. (To read track.sh, use the Read or Grep tool.)" >&2; exit 2; }
                echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"chief-of-staff: this records YOUR OK on a project step (scope freeze, submission, your pick of a design-system piece, or the target and check, which approves and later runs the check command shown in its output). Only approve if you gave that OK.'"$(dp=$(printf '%s\n' "$nq" | sed -nE 's/.*track\.sh +ok +[^ ;&|]+ +design:([a-z0-9-]+)([ ;&|]|$).*/\1/p' | head -n 1)
                  printf '%s\n' "$nq" | grep -Eq '^ *(sh +|bash +)?[^ ;&|$`()<>{}]*track\.sh +ok +[^ ;&|$`()<>{}]+ +design:[a-z0-9-]+( [^;&|$`()<>{}]*)?$' &&
                    ! printf '%s' "$lc" | sed -nE 's/.*"command" *: *"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 | grep -q '\\[nrt]' &&
                    [ "$(printf '%s\n' "$nq" | grep -oE 'design:' | wc -l | tr -d ' ')" = 1 ] || dp=
                  [ -z "$dp" ] && case $nq in (*design:*) printf ' This command names a design-system piece in a way the plugin cannot read for sure (more than one piece, or more than one command): do not approve it; ask for one plain track.sh ok <project> design:<piece> <your words>.' ;; esac
                  [ -n "$dp" ] && printf ' You are approving piece %s. The pick written in design/SYSTEM.md: %s. The words recorded as yours: %s. Approve only if that is the option you chose and what you said.' "$dp" \
                    "$(awk -v p="$dp" '/^## / { s = tolower(substr($0, 4)); gsub(/[^a-z0-9]+/, "-", s); gsub(/^-+|-+$/, "", s); on = (s == p) } on && tolower($0) ~ /^pick[*_ ]*:/ { sub(/^[^:]*: */, ""); print; exit }' "$root/design/SYSTEM.md" 2>/dev/null | tr -d '"\\\000-\037' | cut -c1-300)" \
                    "$(printf '%s\n' "$nq" | sed -nE "s/.*track\\.sh +ok +[^ ]+ +design:$dp *//p" | head -n 1 | tr -d '"\\\000-\037' | cut -c1-300)")$(case $nq in (*untrack*) printf ' If it is an untrack: it takes your OK files out of git (they came through git, so they are not trusted), keeps them out and rebuilds the list of steps that need your OK, recording no OK.' ;; esac)"'"}}'; exit 0
              fi
              # a script called with a list of words (subprocess.run([sh,track.sh,ok]), spawn(sh,[library.sh,use])):
              # no space after its name, so its subcommand may be any later word. A plain grep runs nothing (not with a
              # filter, ugrep --filter runs a command, nor with $(...), backticks or <(...) inside). With a space after the name the word right after it is the
              # subcommand, handled above (track.sh dispatches on $1 only, so sh track.sh x y ok records nothing)
              segs=$(printf '%s\n' "$nq" | tr ';&|' '\n\n\n')
              case $nq in *--filter*|*--pre*) ;; *) segs=$(printf '%s\n' "$segs" | grep -Ev '^[ (]*([^ ]*/)?[ef]?grep [^$`(){}<>]*$') ;; esac
              if printf '%s\n' "$segs" | grep -Eq 'track\.sh[^ a-z0-9_.-](.*[^a-z0-9_.-])?ok([^a-z0-9_.-]|$)'; then
                isowner || { echo "Blocked by chief-of-staff: only the project's coordinator (the owner's conversation at the root of the project folder) records the owner's OK. Write the request on the project's card; the coordinator asks the owner. (To read track.sh, use the Read or Grep tool.)" >&2; exit 2; }
                echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"chief-of-staff: this may record YOUR OK on a project step. Only approve if you gave that OK."}}'; exit 0
              fi
              # a script called with a list of words (spawn(sh,[project.sh,init])): any later word may be the subcommand
              printf '%s\n' "$segs" | grep -Eq 'project\.sh[^ a-z0-9_.-](.*[^a-z0-9_-])?(init|library|trust)([^a-z0-9_-]|$)' && nq="$nq ; project.sh init"
              # registering a project folder makes its root session a coordinator, setting the library chooses where every
              # note goes, and trust records the project's settings as the owner checked them: the owner approves
              # each run (new-project registers through project.sh, which the owner approves)
              if printf '%s\n' "$nq" | grep -Eq "project\\.sh +((init|library|trust)([^a-z0-9_-]|\$)|$DYN)|project\\.sh$FEED|<+ *[^ ;&|]*project\\.sh|${FROM}project\\.sh *([)\`;&|]|\$)"; then
                echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"chief-of-staff: this registers a project folder (its root conversation becomes the coordinator that asks you), sets your library, or records the settings of a project as you checked them. Only approve if you asked for it."}}'
              # a push whose commits change a term that a decision in force guards ("guard: <term>" in the project's
              # DECISIONS.md) asks first: a teammate's later change must not undo a decision without anyone seeing it
              elif [ -n "$project" ] && [ -f "$pdir/DECISIONS.md" ] && printf '%s\n' "$nq" | grep -Eq '(^|[^a-z0-9_.-])git .*push([^a-z0-9_-]|$)'; then
                gt=$(cos_decisions "$pdir/DECISIONS.md" | cut -f2 | sed -n 's/.*guard: *\([^;|)]*\).*/\1/p' | sed 's/ *$//' | grep .)
                if [ -n "$gt" ]; then
                  # what the push sends: past the branch's upstream, else past the same branch on origin, else past
                  # origin's default branch (a new branch, push -u). With none of them it cannot be told: ask (fail closed)
                  gb=$(git -C "$PWD" rev-parse --abbrev-ref HEAD 2>/dev/null); base=
                  for r in '@{u}' "origin/$gb" origin/HEAD origin/main origin/master; do
                    git -C "$PWD" rev-parse -q --verify "$r^{commit}" >/dev/null 2>&1 && { base=$r; break; }; done
                  if [ -z "$base" ]; then
                    echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"chief-of-staff: this project has guarded decisions in DECISIONS.md and this push has no remote branch to compare with, so what it changes cannot be checked. Approve only if it does not undo a decision."}}'; exit 0
                  fi
                  dv=$(git -C "$PWD" diff "$base...HEAD" 2>/dev/null | grep '^[-+]' | grep -v '^[-+][-+][-+] ')
                  hitg=$(printf '%s\n' "$gt" | while IFS= read -r t; do printf '%s\n' "$dv" | grep -qiF -- "$t" && printf '%s, ' "$t"; done | tr -d '"\\\000-\037')
                  [ -n "$hitg" ] && echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"chief-of-staff: this push changes '"${hitg%, }"', guarded by a decision in DECISIONS.md. Approve only if that decision still holds or was replaced by a new line."}}'
                fi
              fi
              exit 0
            fi ;;
          *) # the library's git data and the plugin's own files. The path is resolved (.., symlinks, letter case) before it is compared
             fp=$(printf '%s' "$in" | sed -n 's/.*"file_path" *: *"\([^"]*\)".*/\1/p' | head -n 1)
             [ -n "$fp" ] || fp=$(printf '%s' "$in" | sed -n 's/.*"notebook_path" *: *"\([^"]*\)".*/\1/p' | head -n 1)
             # a relative path is read from the session's folder
             afp=$fp; case $fp in /*|'') ;; *) afp="${CLAUDE_PROJECT_DIR:-$PWD}/$fp" ;; esac
             # DECISIONS.md is the coordinator's, by any spelling of its path (.., a symlink, letter case, a hard link)
             if [ -n "$project" ] && ! isowner && [ -n "$afp" ]; then
               dpath=$(real "$pdir/DECISIONS.md"); dhit=; [ "$(real "$afp")" = "$dpath" ] && dhit=1
               [ -z "$dhit" ] && [ -f "$afp" ] && [ -f "$pdir/DECISIONS.md" ] && [ "$(ls -diL "$afp" | awk '{ print $1 }')" = "$(ls -diL "$pdir/DECISIONS.md" | awk '{ print $1 }')" ] && dhit=1
               [ -n "$dhit" ] && { echo "Blocked by chief-of-staff: DECISIONS.md is written by the project's coordinator. A thread records a decision with sh \"$TS\" decide <project> \"<decision>\" <who>; what the owner froze, dropped or lifted goes to the coordinator." >&2; exit 2; }
             fi
             # what the owner approved stays as it is (a decision in force froze it): a change is a new version beside it
             if [ -n "$project" ] && [ -n "$afp" ] && fr=$(frozen) && [ -n "$fr" ]; then
               rpf=$(real "$afp")
               hz=$([ -n "$rpf" ] && printf '%s\n' "$fr" | while IFS= read -r z; do z=$(printf '%s' "$z" | tr 'A-Z' 'a-z'); case $rpf in ("$z"|"$z"/*) printf '%s' "$z"; break ;; esac; done)
               # a hard link is the same file under another name
               if [ -z "$hz" ] && [ -f "$afp" ] && [ "$(ls -ld "$afp" | awk '{ print $2 }')" -gt 1 ] 2>/dev/null; then ino=$(ls -di "$afp" | awk '{ print $1 }')
                 hz=$(printf '%s\n' "$fr" | while IFS= read -r z; do [ -f "$z" ] && [ "$(ls -di "$z" | awk '{ print $1 }')" = "$ino" ] && { printf '%s' "$z"; break; }; done); fi
               [ -n "$hz" ] && { echo "Blocked by chief-of-staff: ${afp##*/} holds work the owner approved, frozen by a decision in force (DECISIONS.md, Frozen:). It stays as it is in every later edit. Write the change as a new version in a new file beside it, changing only what was asked; the approved one stays intact. If the owner asked to change this very file, the coordinator first records that with a new line in DECISIONS.md that revokes the freeze (- <now> | revoked: <why, with the owner's words> | owner | replaces: <its date and time>)." >&2; exit 2; }
             fi
             # no screen is built before its design: screen code waits while a design item of TRACK.md is not done
             # (a block, not a reminder: screens can be built over several turns, and a turn-end push lets go on the
             # second stop). Mockups under design/ are the designer's. A path with .. parts is blocked further below
             if sfp=$(inroot "$fp") && sk=$(printf '%s' "$in" | sh "$SC" kind "$sfp"); then
               why=$(sh "$SC" gate "$wk" "$sfp" "$sk") || [ $? != 1 ] || {
                 [ "$sk" = video ] && what="video code (a composition or a render)" || what="screen code"
                 tr=; case $why in *"in TRACK.md"*) tr="
The design item of TRACK.md: run the designer as a subagent ('Role card: designer'): fresh web research first, then 1-2 real apps the screens follow (name, link, a saved screenshot of each), and the design: flows, every state (empty, loading, error, first use), tokens, and mockups under design/. Close the item with that file as evidence: it holds a 'References:' section (the apps, with links) and a 'Library:' line. If this file is not a screen of the product (a deck, a report), write the product's screen paths on the item: '| screens: <path pattern>, <path pattern>'." ;; esac
                 echo "Blocked by chief-of-staff: ${sfp#"$(cd "$root" && pwd -P)/"} is $what, and its design is not done: $why
$SYSTEM_HOW
Mockups under design/ are free; screen and video code continue once the pieces hold the owner's OK.$tr" >&2
                 exit 2; }
             fi
             case $afp in /*) rp=$(real "$afp")
               [ -n "$rp" ] || { echo "Blocked by chief-of-staff: write $fp by its plain path, without . or .. parts." >&2; exit 2; } ;; *) rp= ;; esac
             o=$(cos_libs "$root" | while IFS="$TAB" read -r n q; do [ -d "$q" ] || continue
               case $rp in ("$(cd "$q" && pwd -P | tr 'A-Z' 'a-z')"/*) echo "$n"; break ;; esac; done)
             case $rp in */.git/*|*/.git) [ -n "$o" ] && { echo "Blocked by chief-of-staff: $fp is inside the git data of the library; only git writes there." >&2; exit 2; } ;; esac
             # the project list, the library setting and the board list of the global panel (project.sh writes them)
             case $rp in "$(real "$DATA")"/*|*/plugins/data/*/projects|*/plugins/data/*/library|*/plugins/data/*/boards) rp=blocked ;; esac
             [ "$rp" = blocked ] || case $(printf '%s' "$lc" | sed -n 's/.*"file_path" *: *"\([^"]*\)".*/\1/p' | head -n 1) in */.chief-of-staff|*/.library-id|*/.library|*/.chief-of-staff/*|*/.owner-ok|*/.owner-items) ;; *) exit 0 ;; esac ;;
        esac
        echo "Blocked by chief-of-staff: .chief-of-staff (the project's marker and settings), .library-id, .owner-ok (the owner's OKs), .owner-items, and the plugin's data folder (the project list, the library setting, the board list) are changed only through track.sh ok and project.sh, which the owner confirms.$([ "$(jget tool_name)" = Bash ] && printf ' If the command only mentions one of these names (a commit message, an echo), rephrase it without the name.')" >&2
        exit 2 ;;
    esac
    ;;
  SubagentStop)
    [ "$(jget stop_hook_active)" = true ] && exit 0
    case $in in *"Role: utility"*) exit 0 ;; *"Role: "*) ;; *) exit 0 ;; esac
    case $in in *"Never-skip checklist"*) ;; *)
      echo "Your role card requires a '## Never-skip checklist' section: mark each item of your card's 'Never skip' list as done or not applicable (why). Add it, then finish." >&2
      exit 2 ;; esac
    # a design follows real references: the designer names the 1-2 apps (or brands) it follows, found by fresh web research
    case $in in *"Role: designer"*|*"Role: tone"*|*"Role: rhythm"*|*"Role: script"*)
      case $in in *[Rr]eferences:*) ;; *)
      echo "Design work names its references: add a 'References:' section with the real works it follows or proposes (each with its exact link and its date), found by fresh web research. Add it, then finish." >&2
      exit 2 ;; esac
      [ -f "$st/web" ] || { echo "Design work starts with fresh web research of what the top of the market shipped in the last months; the library and memory never replace it, and this turn ran no web search. Search the web now, check your references against what you find, then finish." >&2; exit 2; } ;; esac
    exit 0
    ;;
  Stop)
    # Grok also fires Stop when the session ends. That fire cannot continue the turn, and it must not stamp
    # cards or log a violation. Claude does not send these reasons.
    case $in in *'"reason":"channel_closed"'*|*'"reason": "channel_closed"'*|*'"reason":"shutdown"'*|*'"reason": "shutdown"'*) exit 0 ;; esac
    # a question to the owner is timed from when it was asked (asked:), not from a file date that git resets
    # an open question (a line under "For the owner to decide") that a project session wrote this turn makes its
    # card wait on the owner, even when the agent forgot the status: the coordinator moves answered lines to "## Decided"
    # Each new question line is stamped with its own time too, so a later rewrite of asked: or a newer question
    # never resets the age of an older one. One pass over the board (cos_board).
    fresh=; [ -n "$project" ] && [ -f "$st/start" ] && fresh=$(find "$root/board" -name '*.md' -type f -cnewer "$st/start" 2>/dev/null)
    now=$(date '+%F %H:%M %z'); US=$(printf '\037')
    [ -n "$lite" ] && : > "$st/board" || cos_board "$root" > "$st/board"
    while IFS=$US read -r c cm cp cs a _d nq nu sp _r; do
      [ -n "$project" ] && [ "$nq" -gt 0 ] && printf '%s\n' "$fresh" | grep -qxF "$c" &&
        case $cs in ''|in-progress) true ;; *) false ;; esac && { fm_set "$c" status waiting-owner; cs=waiting-owner; }
      if [ "$cs" = waiting-owner ]; then [ -n "$a" ] || fm_set "$c" asked "$now"
        # a card from v0.4 (asked: set, no line stamped yet): its questions keep that time, not the migration's
        w=$now; [ -z "$sp" ] && case $a in [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]" "[0-2][0-9]:[0-5][0-9]|[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]" "[0-2][0-9]:[0-5][0-9]" "[+-][0-2][0-9][0-5][0-9]) w=$a ;; esac
        [ "$nu" -gt 0 ] && cos_stamp "$c" "$w"
      elif [ -n "$a" ]; then fm_set "$c" asked ""; fi
    done < "$st/board"
    # ponytail: "substantive" is a heuristic (deliverable file or a long answer; research alone is not);
    # replace with a model-graded check if it misfires in real use.
    # The answer itself is measured (last_assistant_message), not the whole hook JSON: paths and ids add ~400 B,
    # and a 2-3 KB status report forced specialists on every turn. Over 6000 characters (about 1000 words) the
    # answer is a deliverable written in the chat; files are caught by their own mark
    size=$(printf '%s' "$in" | LC_ALL=C awk '{ s = s $0 "\n" } END { i = index(s, "\"last_assistant_message\":"); if (!i) { print 0; exit }
      s = substr(s, i + 25); sub(/^ *"/, "", s); n = 0
      for (j = 1; j <= length(s); j++) { c = substr(s, j, 1); if (c == "\\") { j++; n++; continue } if (c == "\"") break; n++ }
      print n }')
    substantive=0
    { [ -f "$st/deliverable" ] || [ "${size:-0}" -gt 6000 ]; } && substantive=1
    agents=$(count agent); specialists=$(count specialist); reviewers=$(count reviewer)
    reason=
    if cos_fast "$root"; then
      [ $((specialists + reviewers)) -ge 1 ] && [ -f "$st/files" ] && cat "$st/files" >> "$st.reviewed"
      [ "$substantive" = 1 ] && [ $((specialists + reviewers)) -lt 1 ] && reason="This turn produced a deliverable or a long answer with no specialist. Before finishing, run one senior specialist as a subagent, briefed with its role card from $root/specialists/ (and the independent reviewer too if this goes outside: submission, video, README, a message to judges or partners), then revise the answer with what it found."
    else
      [ "$specialists" -ge 1 ] && [ "$reviewers" -ge 1 ] && [ -f "$st/files" ] && cat "$st/files" >> "$st.reviewed"
      [ "$substantive" = 1 ] && { [ "$specialists" -lt 1 ] || [ "$reviewers" -lt 1 ]; } && reason="This turn produced a deliverable or a long answer with $specialists specialist(s) and $reviewers reviewer(s). Before finishing, run the specialists skill: at least one senior specialist and the independent reviewer as subagents, each briefed with its role card from $root/specialists/, then revise the answer with what they found."
    fi
    lgaps=; push=; lslow=
    gap() { lgaps="${lgaps:+$lgaps
}$1"; }
    # a step cut by its time budget (slow disk) is not the agent's fault: it blocks once, never counts as a violation,
    # and fails closed
    slow() { lslow="${lslow:+$lslow
}$1"; }
    if [ -z "$lite" ]; then   # the library and the settings record: a project folder's only
    if [ -f "$st/start" ]; then
      while IFS="$TAB" read -r n q; do
        [ -n "$n" ] && [ "$n" = "$lname" ] || continue   # a session gates only its own library (it writes no other)
        cos_libpath "$root" "$n" >/dev/null || continue   # offline or broken: nothing to gate there
        # ctime, not mtime: mv, cp -p or touch -t keep or set an old mtime, never an old ctime
        ch=$(find "$q/notes" -name '*.md' -type f -cnewer "$st/start" 2>/dev/null | while IFS= read -r f; do printf '%s\n' "${f#"$q/"}"; done)
        [ -n "$ch" ] || continue
        set --
        while IFS= read -r f; do
          case $f in notes/*/*|*' '*|*'"'*) ;; notes/*.md) set -- "$@" "$q/$f" ;; esac
        done <<CH
$ch
CH
        [ $# -gt 0 ] || continue
        if [ $# -gt 20 ]; then gap "More than 20 notes changed in '$n'; only 20 can be checked in one turn: run library.sh doctor, and save fewer notes per turn."; set --; fi
        [ $# -gt 0 ] || continue
        # each slow step has its own budget inside the hook's 5 s; one that runs out fails closed, saying what to run
        g=$(cos_limit 1.5 env COS_SINCE="$st/start" sh "$L" gate "$@") || [ $? != 124 ] || { g=; slow "The library check of this turn's notes did not finish in time (slow disk): run sh \"$L\" doctor and fix what it lists."; }
        g=$(printf '%s\n' "$g" | grep -v ': warning: ' | head -n 20)
        [ -n "$g" ] && gap "$g"
      done <<LIBS
$(cos_libs "$root")
LIBS
    fi
    r=$(cos_cfgrec "$root")
    [ -f "$r" ] && [ "$(cat "$r")" != "$(cos_cfg "$root")" ] && gap "The project's settings (.chief-of-staff) changed without the owner. Put the marker back as it was (git -C \"$root\" checkout -- .chief-of-staff, if git has it), or ask the owner to confirm it: sh \"$(dirname "$0")/project.sh\" trust \"$root\"."
    fi
    [ -n "$lgaps" ] && reason="${reason:+$reason }Library notes written this turn have problems:
$lgaps
Fix each note (format: $lib/templates/note.md). When a new note is better than an old one, or merges several, retire the old: sh \"$L\" retire <old-id> <new-id> \"<why it lost>\". Valid alternatives stay: write [[id]] coexists (reason)."
    gaps=
    if [ -n "$project" ]; then
      gaps=$(cos_limit 1.5 sh "$(dirname "$0")/track.sh" check "$wk") || [ $? != 124 ] ||
        { gaps=; slow "track.sh check did not finish in time (slow disk): run sh \"$(dirname "$0")/track.sh\" check \"$wk\" and close what it lists."; }
      gaps=$(printf '%s\n' "$gaps" | head -n 20 | grep .)
    fi
    [ -n "$gaps" ] && reason="${reason:+$reason }Track gate ($wk/TRACK.md) not met:
$gaps
Close each item with its proof file (evidence: path relative to the project folder), mark it [-] with why: when it does not apply, or move stage: back. A stage passes only when every item is closed."
    sgaps=
    if [ -n "$project" ]; then
      # screen code a shell command changed this turn (a heredoc, sed -i, a script): recorded like an Edit, and held
      # to the design gate the Edit tool meets before it writes
      if [ -f "$st/start" ]; then
        chg=$(cos_limit 1 sh "$SC" changed "$wk" "$st/start" "$st/head") || chg=
        held=$(printf '%s\n' "$chg" | while IFS= read -r f; do [ -n "$f" ] || continue
          w=$(sh "$SC" gate "$wk" "$f") || [ $? != 1 ] || printf '%s (%s) ' "${f#"$wk/"}" "$w"; done)
        [ -n "$held" ] && sgaps="This turn changed screen or video code by a shell command while its design is not done: $held. Undo those changes (git checkout -- <file>) or keep them only under design/ as mockups. $SYSTEM_HOW A design item of TRACK.md closes with the designer's file as evidence (a 'References:' section and a 'Library:' line)."
        # a proposal written in a turn that ran no web research is void: it came from the library or memory
        if [ ! -f "$st/web" ]; then op=$(find "$wk/design/options" -name '*.md' -type f -cnewer "$st/start" 2>/dev/null)
          [ -n "$op" ] && { printf '%s\n' "$op" | while IFS= read -r f; do grep -qi '^void:' "$f" || printf '\nVoid: written without fresh web research in its turn (%s)\n' "$(date '+%F %H:%M')" >> "$f"; done
            sgaps="${sgaps:+$sgaps }A proposal in design/options/ was written this turn without a web search, so it is void. $SYSTEM_HOW"; }
        fi
        # a screen review is the independent reviewer's: one written this turn with no reviewer subagent run (here or
        # in the background in the last 3 hours) is made void, so it never clears a screen
        rv=$(find "$wk/design/reviews" -name '*.md' -type f -cnewer "$st/start" 2>/dev/null)
        # another session's reviewer counts too: its review is new to this turn, not written by it
        [ -n "$rv" ] && rv=$(printf '%s\n' "$rv" | while IFS= read -r f; do othersran "$f" || printf '%s\n' "$f"; done)
        if [ -n "$rv" ] && [ "$reviewers" -lt 1 ] && ! awk -v now="$(date +%s)" '$2 == "reviewer" && now - $1 < 10800 { f = 1 } END { exit !f }' "$st.bg" 2>/dev/null; then
          printf '%s\n' "$rv" | while IFS= read -r f; do grep -qi '^void:' "$f" || printf '\nVoid: written without the independent reviewer subagent (%s)\n' "$(date '+%F %H:%M')" >> "$f"; done
          sgaps="${sgaps:+$sgaps }A screen review in design/reviews/ was written this turn without the independent reviewer subagent, so it is void. $REVIEW_HOW"
        fi
      fi
      # references shown to the owner before the reviewer opened every one of them
      ul=$(sh "$SC" unreviewed "$wk" 2>/dev/null | while IFS= read -r u; do [ -n "$u" ] && case $in in (*"$u"*) printf '%s ' "$u" ;; esac; done)
      [ -n "$ul" ] && sgaps="${sgaps:+$sgaps }This answer shows the owner references the independent reviewer has not cleared ($ul): the owner sees only references whose reviewer opened every link and passed them (design/reviews/options/, newer than the proposal). Run the reviewer, then show the options again."
      # a screen or a video pointed at the owner (a localhost address, a page, a screenshot, a video) before its review passed
      if printf '%s' "$in" | grep -Eqi 'localhost:[0-9]|127\.0\.0\.1|0\.0\.0\.0:[0-9]|\.html?([^a-z]|$)|\.(png|jpe?g|webp|gif|avif|svg|pdf|mp4|mov|webm|m4v|mkv)([^a-z0-9]|$)|screenshot'; then
        w=$(shownstate) || sgaps="${sgaps:+$sgaps }This answer points at a screen, and the project's screens are not cleared to reach the owner: $w
$REVIEW_HOW Then rewrite the answer: a screen that failed is not shown."
      fi
      [ -n "$sgaps" ] && reason="${reason:+$reason }$sgaps"
    fi
    # what the owner froze, changed this turn by a shell command (a Write or an Edit of it is blocked before it runs);
    # put back as it was, it is no change. Only what is still frozen now counts: a freeze the owner lifted is lifted
    if [ -n "$project" ] && [ -s "$st/frozen" ]; then fnow=$(frozen)
      fch=$(while IFS="$TAB" read -r z s; do printf '%s\n' "$fnow" | grep -qxF -- "$z" || continue
        [ "$(fsum "$z")" = "$s" ] || printf '%s ' "${z#"$(cd "$root" && pwd -P)/"}"; done < "$st/frozen")
      [ -n "$fch" ] && reason="${reason:+$reason }This turn changed what the owner approved and froze (DECISIONS.md, Frozen:): $fch. Put it back as it was (git checkout -- <file>, or undo the change) and write the change as a new version in a new file, changing only what was asked."
    fi
    pushed=$(jget stop_hook_active)
    violation=0; [ "$pushed" = true ] && [ -n "$reason" ] && violation=1
    # a drop the owner said this turn and nobody recorded: pushed once, never a violation (the words may have dropped
    # nothing, and the turn can say so)
    if [ -n "$project" ] && [ -f "$st/drop" ] && [ "$(dropped)" -le "$(head -n 1 "$st/drop")" ]; then
      reason="${reason:+$reason }The owner dropped something in this message (...$(sed -n 2p "$st/drop")...): that is a decision now. Record it before you finish: sh \"$TS\" decide \"$pdir\" \"Dropped: <what> (owner: <their words>)\" owner. From now on no session proposes it or works on it unless the owner asks again. If those words dropped nothing, say so in one line."
    fi
    [ -n "$lslow" ] && reason="${reason:+$reason }Not checked this turn (slow disk):
$lslow"
    printf '%s t=%s turn=%s project=%s substantive=%s agents=%s specialists=%s reviewers=%s library=%s web=%s saved=%s track=%s pushed=%s violation=%s notes=%s offline=%s rejected=%s slow=%s\n' \
      "$(date '+%F %T')" "$(date +%s)" "$sid" "${project:--}" "$substantive" "$agents" "$specialists" "$reviewers" \
      "$([ -f "$st/library" ] && echo 1 || echo 0)" "$([ -f "$st/web" ] && echo 1 || echo 0)" "$([ -f "$st/saved" ] && echo 1 || echo 0)" \
      "$(printf '%s' "$gaps" | grep -c .)" "${pushed:-false}" "$violation" "$(printf '%s' "$lgaps" | grep -c .)" "$([ $lst = 0 ] && echo 0 || echo 1)" "$(count rejected)" "$(printf '%s' "$lslow" | grep -c .)" >> "$([ -n "$lite" ] && echo "$DATA/protocol.log" || echo "$root/.protocol.log")"
    # a screen that is not cleared still holds the second stop, twice more at most (a block that never lets go could
    # trap a session that cannot run the reviewer); every other reason lets go on the second stop
    if [ "$pushed" = true ]; then
      [ -n "$sgaps" ] && [ "$(count screenpush)" -lt 2 ] && { mark screenpush; echo "Still not cleared: $sgaps" >&2; exit 2; }
      exit 0; fi
    [ -n "$reason" ] || exit 0
    echo "$reason" >&2
    exit 2
    ;;
esac
exit 0
