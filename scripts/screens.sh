#!/bin/sh
# Screens: no screen is built before its design, and the owner is told when one is shown with no passing independent
# review against real reference apps. The hooks (protocol.sh) call it; an agent may run "state" to see where the project stands.
#   isui    <file>                0 when the file renders a screen (stdin: the hook input, for the new text)
#   kind    <file>                prints video (a composition or a rendered video), screen, or nothing (stdin as isui)
#   gate    <project_dir> <file> [<kind>]  0 the design is done (or marked not applicable); 1 it is not (prints why);
#                                 3 neither a design system nor a design item of TRACK.md covers the file (the hooks
#                                 only ask for the designer)
#   system  <project_dir> <kind>  0 every piece of design/SYSTEM.md the kind needs holds the owner's OK on its current
#                                 text; 1 + why not; 3 the owner turned the design system off for this project
#                                 (design-system: off in its settings); 4 + what to do: the project keeps no design
#                                 system yet, so a new screen or video waits for its proposal to the owner
#   piece   <project_dir> <piece> prints the sum the owner's OK freezes (the piece's text and its options file) when
#                                 the piece is ready for the owner's pick; 1 + why not (track.sh ok design:<piece>)
#   options <file>                checks a proposal in design/options/: 2-3 options, each a reference with link, date and
#                                 what we take, or one "(current)" option: what the project already uses, From: its file
#   optreview <file>              checks a reference review in design/reviews/options/: prints its verdict; 1 + problems
#   unreviewed <project_dir>      the links of proposals with no passing reference review newer than them
#   touch   <project_dir> <file>  records a change of a screen file (its mtime), for the review notice
#   changed <project_dir> <since> [<head>]  screen files changed after the file <since> (ctime), outside design/;
#                                 records them. <head> holds the commit id the turn started from
#   review  <file>                checks a review in design/reviews/: prints its verdict (pass or fail); 1 + problems
#   names   <project_dir> <review>  checks the Screens: section of a review (the files or folders it judged); 1 + problems
#   state   <project_dir> [<file>...]  0 the screens named have a passing review, each its own; with
#                                 no file, or one that cannot be tied to a screen, every screen must be; 1 + why not
# A design item is a TRACK.md item with id ui-spec or a "screens:" field (path patterns of the product's screens,
# relative to the project folder; without it the item covers every screen file). It is done when closed [x] with an
# evidence file holding a "References:" section with a link (the 1-2 real apps the screens follow) and a "Library:"
# line, or marked [-] with why: (no screens here). Mockups go under design/, which the design gate never holds.
# An item with a "video:" field (path patterns) is the same for video files.
# The design system (design/SYSTEM.md, from templates/design/SYSTEM.md) is the owner's, piece by piece: "## <Piece>"
# sections with For: (screens, video), Status: (open, chosen, not applicable), Options:, Pick:, Why:. A piece closes
# only with the owner's OK, recorded by the coordinator (track.sh ok <project> design:<piece> <words>, which the owner
# approves), and that OK freezes the piece's text up to its "### Applied" part and its options file: any later change
# needs a new OK. Nobody else picks between the references.
. "$(dirname "$0")/lib.sh"

cmd=$1; dir=${2:-}; [ -d "$dir" ] && dir=$(cd "$dir" && pwd -P)
IMG='png|jpe?g|webp|gif'
SYS=design/SYSTEM.md
TK="$(dirname "$0")/track.sh"
US=$(printf '\037')
# a reference is at most this many months older than the research that found it (the owner's setting, else 6)
# the owner's setting design-system: off keeps a project without a design system (only TRACK.md design items hold it)
dsoff() { grep -qsi '^design-system: *off *$' "$(cos_home "$1")/.chief-of-staff"; }   # the marker: never in a worktree's copy
# isnew FILE: a screen or video that is new: not on disk yet, or not in the last commit of the repo that holds it (git
# add alone does not make it old). The repo is the file's own: one project may keep its areas in their own repos inside
# its folder, and the project folder's repo does not track those files. ponytail: no repo counts files on disk as existing
isnew() { [ -e "$1" ] || return 0
  _d=$(cd "$(dirname "$1")" 2>/dev/null && pwd -P) || return 0
  _g=$(git -C "$_d" rev-parse --show-toplevel 2>/dev/null) || return 1
  _g=$(cd "$_g" && pwd -P)
  _r=${_d#"$_g"}; _r=${_r#/}
  ! git -C "$_g" cat-file -e "HEAD:${_r:+$_r/}${1##*/}" 2>/dev/null; }
months() { _m=$(sed -n 's/^refs-max-months: *\([0-9][0-9]*\) *$/\1/p' "$(cos_home "$1")/.chief-of-staff" 2>/dev/null | head -n 1); echo "${_m:-6}"; }

# isui FILE: by extension; a script or native source counts when it uses a UI framework (new text or file on disk)
isui() {
  case $1 in */node_modules/*|*/.git/*|*/dist/*|*/build/*|*/__tests__/*|*/tests/*|*/test/*|*.test.*|*.spec.*|*.stories.*) return 1 ;; esac
  case $1 in
    *.html|*.htm|*.css|*.scss|*.sass|*.less|*.jsx|*.tsx|*.vue|*.svelte|*.astro) return 0 ;;
    *.swift|*.kt|*.dart|*.js|*.mjs|*.ts) ;;
    *) return 1 ;; esac
  { cat; [ -f "$1" ] && head -c 65536 "$1"; } 2>/dev/null |
    grep -Eq 'import (SwiftUI|UIKit|AppKit)|some View|: View \{|@Composable|package:flutter|extends (StatelessWidget|StatefulWidget)|from .(react|vue|svelte|lit).|ReactDOM|innerHTML|document\.createElement|customElements\.define'
}

# kindof FILE: video (a composition: HyperFrames, Remotion, Motion Canvas; or a rendered video), screen, or nothing
# (stdin: the new text, as isui)
kindof() {
  case $1 in */node_modules/*|*/.git/*|*/__tests__/*|*/tests/*|*/test/*|*.test.*|*.spec.*|*.stories.*) cat >/dev/null; return 1 ;; esac
  case $(printf '%s' "$1" | tr 'A-Z' 'a-z') in *.mp4|*.mov|*.webm|*.m4v|*.mkv) cat >/dev/null; echo video; return 0 ;; esac
  _t=$({ cat; [ -f "$1" ] && head -c 65536 "$1"; } 2>/dev/null)
  case $1 in *.html|*.htm|*.jsx|*.tsx|*.js|*.mjs|*.ts)
    printf '%s' "$_t" | grep -Eq 'data-composition-id|__timelines|from .remotion.|@remotion/|@motion-canvas/|<Composition[ >]' && { echo video; return 0; } ;; esac
  printf '%s' "$_t" | isui "$1" && { echo screen; return 0; }
  return 1; }

# block FILE WORD: the lines of the section WORD (a "Word:" line or a "## Word" heading) up to the next heading or field
# (a known field: an app named "Linear: https://..." inside the section does not end it)
block() { awk -v w="$2" 'BEGIN { w = tolower(w); F = "^[*_]*(verdict|references?|side by side|library|screens|findings|reviewing|reason|answer|options|links checked|piece|researched|searches)[*_ ]*:" }
  { l = tolower($0); sub(/\r$/, "", l) }
  on && (l ~ /^#/ || l ~ F) { on = 0 }
  l ~ "^[#*_ ]*" w "[*_ ]*:?" { t = l; sub("^[#*_ ]*" w "[*_ ]*:?", "", t); if (t == "" || t ~ /^[ *_:]/) { on = 1; print; next } }
  on { print }' "$1"; }

# refs FILE_OR_DIR: the design evidence names a reference app with a link, and the library
# (one regular file inside the project, by a plain relative path: an empty evidence: or a folder proves nothing)
refs() { case $1 in ''|/*|../*|*/../*|*/..|./*|*/./*) echo "its evidence is not a file of the project named by a plain relative path"; return 1 ;; esac
  _f=$dir/$1
  [ -f "$_f" ] || { echo "its evidence file $1 is missing"; return 1; }
  _r=0
  block "$_f" 'references?' | grep -Eq 'https?://' ||
    { echo "its evidence ${_f#"$dir/"} has no 'References:' section with a link (the 1-2 real apps the screens follow)"; _r=1; }
  grep -Eqi '^[#*_ ]*library[*_ ]*:?' "$_f" || { echo "its evidence ${_f#"$dir/"} has no 'Library:' line (what the library holds on these screens, or none found for <terms>)"; _r=1; }
  return $_r; }

# shots REVIEW DIR ROOT: the screenshots its side by side names that exist, as absolute paths (a markdown link or a
# backticked path may hold spaces; a bare path may not)
shots() { _b=$(block "$1" 'side by side')
  { printf '%s\n' "$_b" | grep -oE "\\([^)]+\\.($IMG)\\)" | sed 's/^(//; s/)$//'
    printf '%s\n' "$_b" | grep -oE "\`[^\`]+\\.($IMG)\`" | tr -d '\`'
    printf '%s\n' "$_b" | grep -oE "[^][ ()\`\"<>|]+\\.($IMG)"; } 2>/dev/null |
  while IFS= read -r _i; do for _c in "$_i" "$2/$_i" "$3/$_i"; do
    case $_c in (/*) [ -s "$_c" ] && { printf '%s\n' "$_c"; break; } ;; esac; done; done; }

# The design system. secs FILE: one line per "## " piece: id US for US status US options US pick US why (the fields
# above the piece's "### Applied" part, where the specialists write what they derive from the pick)
pid() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9][^a-z0-9]*/-/g; s/^-*//; s/-*$//'; }
AWKID='function id(s) { s = tolower(s); gsub(/[^a-z0-9]+/, "-", s); gsub(/^-+|-+$/, "", s); return s }'
secs() { awk "$AWKID"'
  function val(l) { sub(/^[^:]*: */, "", l); gsub(/[`*]/, "", l); sub(/ +$/, "", l); return l }
  function out() { if (n != "") print n "\037" f "\037" st "\037" o "\037" p "\037" w }
  { sub(/\r$/, ""); l = $0; sub(/^[*_ -]+/, "", l); ll = tolower(l) }
  /^## / { out(); n = id(substr($0, 4)); f = st = o = p = w = ""; ap = 0; next }
  /^# / { out(); n = ""; next }
  n == "" { next }
  /^### *[Aa]pplied/ { ap = 1; next }
  ap { next }
  ll ~ /^for[*_ ]*:/ { f = tolower(val(l)); next }
  ll ~ /^status[*_ ]*:/ { st = tolower(val(l)); next }
  ll ~ /^options[*_ ]*:/ { o = val(l); next }
  ll ~ /^pick[*_ ]*:/ { p = val(l); next }
  ll ~ /^why[*_ ]*:/ { w = val(l); next }
  END { out() }' "$1"; }
# ptext FILE PIECE: the piece's text the owner's OK freezes (its heading up to "### Applied" or the next piece)
ptext() { awk -v want="$2" "$AWKID"'{ sub(/\r$/, "") } /^## / { on = (id(substr($0, 4)) == want); ap = 0 } /^# / { on = 0 }
  on && /^### *[Aa]pplied/ { ap = 1 } on && !ap { print }' "$1"; }
psum() { { ptext "$dir/$SYS" "$1"; printf '\037options\n'; [ -n "$2" ] && cat "$dir/$2" 2>/dev/null; } | cos_hsum; }
# okpath REL: a proposal named by a plain relative path in design/options/
okpath() { case $1 in design/options/*.md) case $1 in *..*|*/./*|*//*|*' '*|*'	'*) return 1 ;; esac; return 0 ;; esac; return 1; }
# links FILE: the Link: address of each option of a proposal, in order
links() { awk '{ sub(/\r$/, ""); t = $0; sub(/^[*_ -]+/, "", t); l = tolower(t) } tolower($0) ~ /^##+ *option/ { k++ }
  k > 0 && l ~ /^link[*_ ]*:/ && match(t, /https?:\/\/[^] )>|`"]+/) { print substr(t, RSTART, RLENGTH) }' "$1"; }
# froms FILE: the From: path of a proposal's "(current)" option (what the project already uses)
froms() { awk '{ sub(/\r$/, ""); t = $0; sub(/^[*_ -]+/, "", t); l = tolower(t) } tolower($0) ~ /^##+ *option/ { c = (tolower($0) ~ /\(current\)/) }
  c && l ~ /^from[*_ ]*:/ { sub(/^[^:]*: */, "", t); gsub(/[`*]/, "", t); sub(/ +$/, "", t); print t }' "$1"; }
D2N='function d2n(s, a) { if (s !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]$/) return -1; split(s, a, "-"); if (a[2] < 1 || a[2] > 12 || a[3] < 1 || a[3] > 31) return -1; return ((a[1] * 12) + a[2] - 1) * 100 + a[3] }'
# optcheck FILE: a proposal holds 2-3 options from fresh web research, each with its exact link, a date inside the window
# (at most N months before the research), and what this project takes from it
optcheck() { _root=${1%/design/options/*}; awk -v N="$(months "$_root")" -v today="$(date +%F)" -v root="$_root" "$D2N"'
  function val(l) { sub(/^[^:]*: */, "", l); gsub(/[`*_]/, "", l); return l }
  { sub(/\r$/, ""); l = $0; t = l; sub(/^[*_ -]+/, "", t); ll = tolower(t) }
  ll ~ /^void:/ { vd = 1 }
  tolower(l) ~ /^##+ *option/ { k++; sr = 0; if (tolower(l) ~ /\(current\)/) { cur[k] = 1; nc++ } next }
  /^#/ { sr = 0 }
  k > 0 && ll ~ /^from[*_ ]*:/ { f = val(t); sub(/^ */, "", f); sub(/ +$/, "", f); fr[k] = f }
  k == 0 && ll ~ /^piece[*_ ]*:/ { pc = 1 }
  k == 0 && ll ~ /^researched[*_ ]*:/ { r = val(t); sub(/^ */, "", r); sub(/[^0-9-].*/, "", r); rd = r }
  k == 0 && ll ~ /^searches[*_ ]*:/ { sr = 1; if (val(t) ~ /[A-Za-z0-9]/) ns++; next }
  sr && l ~ /^[ ]*([-*+]|[0-9]+[.)]) / && l ~ /[A-Za-z0-9]/ { ns++; next }
  sr && ll ~ /^[a-z ]+:/ { sr = 0 }
  k > 0 && ll ~ /^link[*_ ]*:/ { nl[k]++; if (match(t, /https?:\/\/[^] )>|`"]+/)) ln[k] = substr(t, RSTART, RLENGTH) }
  k > 0 && ll ~ /^date[*_ ]*:/ { d = val(t); sub(/^ */, "", d); sub(/[^0-9-].*/, "", d); dt[k] = d }
  k > 0 && ll ~ /^what we take[*_ ]*:/ { if (val(t) ~ /[A-Za-z]/) tk[k] = 1 }
  END { p = ""; rn = d2n(rd); tn = d2n(today)
    if (vd) p = p "- it is void: research again on the web and write it anew\n"
    if (!pc) p = p "- a Piece: line (the piece of the design system it proposes)\n"
    if (rn < 0) p = p "- a Researched: YYYY-MM-DD line (the day the web research ran)\n"
    else if (rn > tn) p = p "- Researched: " rd " is in the future\n"
    if (ns < 1) p = p "- a Searches: section listing the web searches run for it (fresh research of what the top of the market shipped in the last months; the library and memory never replace it)\n"
    if (k < 2 || k > 3) p = p "- 2 or 3 sections \"## Option <letter>: <name>\" (found " k + 0 ")\n"
    if (nc > 1) p = p "- one \"(current)\" option at most: what the project already uses\n"
    if (k >= 2 && k - nc < 1) p = p "- at least one option from the fresh web research beside what the project already uses\n"
    for (i = 1; i <= k; i++) {
      if (cur[i]) {   # what the project already uses: its file in the project, no date window, no web link needed
        if (fr[i] == "" || fr[i] ~ /^\/|^[a-z]+:|(^|\/)\.\.(\/|$)|[^A-Za-z0-9._\/ -]/) p = p "- option " i ": a From: line with the project file that shows what it already uses (a relative path: the approved composition, a still, a screenshot)\n"
        else if ((getline x < (root "/" fr[i])) < 0) p = p "- option " i ": From: " fr[i] " is not a file in the project\n"
        else close(root "/" fr[i])
        if (!tk[i]) p = p "- option " i ": a What we take: line (what this project takes from it)\n"
        continue }
      if (nl[i] != 1 || ln[i] == "") p = p "- option " i ": one Link: line with the exact address (the component page, the app screen, the video at its timestamp)\n"
      else if (seen[ln[i]]++) p = p "- option " i ": its link repeats another option\n"
      dn = d2n(dt[i])
      if (dn < 0) p = p "- option " i ": a Date: YYYY-MM-DD line (when the work was published or last updated)\n"
      else if (rn >= 0 && dn > rn) p = p "- option " i ": dated " dt[i] ", after the research (" rd ")\n"
      else if (rn >= 0 && dn < rn - N * 100) p = p "- option " i ": dated " dt[i] ", more than " N " months before the research (" rd "): find what the top of the market shipped recently\n"
      if (!tk[i]) p = p "- option " i ": a What we take: line (what this project takes from it)\n" }
    printf "%s", p; exit (p != "") }' "$1"; }
# optof REVIEW: the proposal a reference review names on its Options: line
optof() { sed -n 's/\r$//; s/^[#*_ -]*[Oo]ptions[*_ ]*: *//p' "$1" | head -n 1 | tr -d '`*' | sed 's/ *$//'; }
# newrev REL: the newest reference review of the proposal REL
newrev() { ls -t "$dir/design/reviews/options/"*.md 2>/dev/null | while IFS= read -r _f; do [ "$(optof "$_f")" = "$1" ] && { printf '%s\n' "$_f"; break; }; done; }
# cleared REL: the proposal's newest reference review passed and is newer than the proposal
cleared() { _rv=$(newrev "$1"); [ -n "$_rv" ] && [ "$_rv" -nt "$dir/$1" ] && [ "$(sh "$0" optreview "$_rv" 2>/dev/null)" = pass ]; }
# system KIND: every piece the kind needs (For: names it) holds the owner's OK on its current text
system() { _k=$1; [ "$_k" = screen ] && _k=screens
  # the pieces every system holds for the kind, whatever its For: lines say (deleting one does not drop it)
  if [ "$_k" = video ]; then _req="tone rhythm script typography colors motion"; else _req="typography colors components motion"; fi
  if [ ! -f "$dir/$SYS" ]; then
    # a project that keeps a design system cannot open its gate by deleting the file
    if grep -qs 'design/SYSTEM.md' "$dir/CLAUDE.md" || [ -n "$(sh "$TK" owned "$dir" 2>/dev/null)" ]; then
      echo "design/SYSTEM.md is missing, but this project keeps a design system: restore it (git) instead of deleting it"; return 1; fi
    dsoff "$dir" && return 3
    echo "this project keeps no design system yet, and this is a new $_k file: propose the design system to the owner before it. Copy the plugin's templates/design/SYSTEM.md to design/SYSTEM.md; for each piece $_k needs, write design/options/<piece>.md with what the project already uses as one option ('## Option A (current): <name>' with From: <the project file that shows it, such as the approved composition, a still or a screenshot> and What we take:) beside 1-2 fresh references from web research; the reviewer opens every link; the owner picks each piece. Edits of existing files go on meanwhile"; return 4; fi
  _ok=$(sh "$TK" owned "$dir" 2>/dev/null); _w=; _n=0; _seen=" "
  while IFS=$US read -r _p _f _s _o _pk _y; do
    [ -n "$_p" ] || continue
    case " $_req " in *" $_p "*) _seen="$_seen$_p " ;;
      *) case $_f in *"$_k"*|*all*|*both*) ;; *) continue ;; esac ;; esac
    _n=$((_n + 1))
    case $_s in chosen*|not\ applicable*|n/a*|na) ;; *) _w="$_w$_p is open; "; continue ;; esac
    _g=$(printf '%s\n' "$_ok" | awk -F '\t' -v i="design:$_p" '$1 == i { print $2 }')
    if [ -z "$_g" ]; then _w="$_w$_p has no OK from the owner; "
    elif [ "$_g" != "$(psum "$_p" "$_o")" ]; then _w="$_w$_p changed after the owner's OK; "; fi
  done <<EOF
$(secs "$dir/$SYS")
EOF
  for _r in $_req; do case $_seen in *" $_r "*) ;; *) _w="$_w$_r is missing (put its section back from the plugin's template); " ;; esac; done
  [ $_n -gt 0 ] || _w="${_w}it names no piece For: $_k; "
  [ -z "$_w" ] && return 0
  printf 'the design system (design/SYSTEM.md) is not done for %s: %s\n' "$_k" "${_w%; }"; return 1; }

# SCRAWK: the Screens: section of each review given (newest first), one line per file or folder: order US review US path.
# A review with no such section (written before it existed) prints an empty path
SCRAWK='function add(v, c,  a, k, i) { k = c ? split(v, a, ",") : 1; if (!c) a[1] = v; for (i = 1; i <= k; i++) { v = a[i]; gsub(/`/, "", v)
    sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); sub(/^\.\//, "", v); sub(/\/+$/, "", v)
    if (v != "") { got = 1; print n "\037" f "\037" v } } }
  function out() { if (n && !got) print n "\037" f "\037" }
  FNR == 1 { out(); n++; f = FILENAME; got = on = end = 0 }
  { sub(/\r$/, ""); l = tolower($0) }
  !on && !end && l ~ /^[#*_ ]*screens[*_ ]*:/ { on = 1; sub(/^[^:]*:[*_]*/, ""); add($0, 1); next }
  !on && !end && l ~ /^#+ *screens *$/ { on = 1; next }
  on && /^[ \t]*[-*+] / { sub(/^[ \t]*[-*+] +/, ""); add($0, 0); next }
  on && !/^[ \t]*$/ { on = 0; end = 1 }
  END { out() }'
# JUDGE: which review answers for each screen, and the last change that review has to be newer than. Reads T (a path a
# review names), C (a change) and F (a screen shown) lines. A change counts for every review that names its file, even
# when a newer one names it too. A screen shown also answers for the stylesheets and scripts beside it, whoever reviewed
# them, and for a shared one (in a folder of no page) that no review names. With no F line, one line per review that
# answers for something, and one (no review) for the changes no review names
JUDGE='function in_(e, p) { e = tolower(e); p = tolower(p); return e == p || index(p, e "/") == 1 }
  function own(p,  i) { for (i = 1; i <= t; i++) if (in_(te[i], p)) return tn[i]; return 0 }
  function beside(p, c,  d) { if (tolower(c) !~ /\.(css|scss|sass|less|js|mjs|ts)$/) return 0
    d = p; if (!sub(/\/[^\/]*$/, "", d)) return c !~ /\//; return in_(d, c) }
  function names(o, p,  i) { for (i = 1; i <= t; i++) if (tn[i] == o && in_(te[i], p)) return 1; return 0 }
  $1 == "T" { rv[$2] = $3; if ($4 == "") { if (!un) un = $2; next }
    t++; tn[t] = $2; te[t] = $4; tx[t] = $5; next }
  $1 == "C" { c++; cm[c] = $2; cx[c] = $3; cf[c] = $4; cs[c] = $5; next }
  $1 == "F" { s++; sf[s] = $2; sd[s] = $3; next }
  END { for (i = 1; i <= c; i++) co[i] = own(cf[i])
    if (s) { for (k = 1; k <= s; k++) { o = own(sf[k]); m = 0; w = ""
        for (i = 1; i <= c; i++) if ((o ? names(o, cf[i]) : !co[i]) || (!sd[k] && beside(sf[k], cf[i])) || (cs[i] && !co[i])) if (cm[i] >= m) { m = cm[i]; w = cf[i] }
        print (un && (!o || un < o) ? 1 : 0) "\037" rv[o] "\037" m "\037" w "\037" sf[k] }
      exit }
    for (i = 1; i <= t; i++) if (tx[i]) { o = own(te[i]); if (!(o in gm)) { gm[o] = 0; g[++q] = o } }
    for (i = 1; i <= c; i++) if (cx[i] || !t) { o = co[i]; if (!(o in gm)) { gm[o] = 0; g[++q] = o }
      if (cm[i] >= gm[o]) { gm[o] = cm[i]; gw[o] = cf[i] } }
    for (k = 1; k <= q; k++) if (g[k]) for (i = 1; i <= c; i++) if (cm[i] >= gm[g[k]] && names(g[k], cf[i])) { gm[g[k]] = cm[i]; gw[g[k]] = cf[i] }
    for (i = 1; i <= q; i++) print 0 "\037" rv[g[i]] "\037" gm[g[i]] "\037" gw[g[i]] "\037" }'
# review FILE: prints the verdict of a complete review; 1 + what it lacks
review() {
    f=$1; [ -f "$f" ] || { echo "no such file"; return 1; }; d=${f%/*}; root=${d%/design/reviews*}; p=
    v=$(sed -n 's/\r$//; s/^[#*_ ]*[Vv]erdict[*_ ]*: *[*_]*\([A-Za-z]*\).*/\1/p' "$f" | head -n 1 | tr 'A-Z' 'a-z')
    case $v in pass|fail) ;; *) p="$p- a 'Verdict: pass' or 'Verdict: fail' line
" ;; esac
    grep -qi '^void:' "$f" && p="$p- it is void: $(grep -i '^void:' "$f" | head -n 1 | cut -c7-)
"
    block "$f" 'references?' | grep -Eq 'https?://' || p="$p- a 'References:' section with the link of each reference app the designer named
"
    # the side by side: at least two saved screenshots that exist (this screen and the reference), by path
    # distinct by content: one picture named twice, or two empty files, is no comparison
    n=$(shots "$f" "$d" "$root" | while IFS= read -r i; do cksum < "$i"; done | sort -u | wc -l | tr -d ' ')
    [ "${n:-0}" -ge 2 ] || p="$p- a 'Side by side:' section naming at least two different saved screenshots that exist: this screen and the reference app (found $n)
"
    [ -z "$p" ] && { echo "$v"; return 0; }
    printf '%s' "$p"; return 1; }
# answers REVIEW LAST FILE UNNAMED: 0 when the review passed, is newer than the last change (LAST, of FILE; the same second counts
# as a change after it), and one of its screenshots, this screen's own, was taken after it: a review of an older picture does not
# clear a newer screen. Prints why not
answers() { _r=${1#"$dir/"}; _n=; [ "$4" = 1 ] && _n=" (it has no Screens: section, so it answers for every screen no other review names)"
  _v=$(review "$1") || { printf 'the newest review, %s, is not complete%s:\n%s\n' "$_r" "$_n" "$_v"; return 1; }
  [ "$_v" = fail ] && { echo "the newest review, $_r, failed: fix the screen and review it again$_n"; return 1; }
  [ "$2" -lt "$(mtime "$1")" ] || { echo "$3 changed after the newest passing review, $_r$_n"; return 1; }
  shots "$1" "${1%/*}" "$dir" | { while IFS= read -r _i; do [ "$(mtime "$_i")" -ge "$2" ] && exit 0; done; exit 1; } ||
    { echo "the newest passing review, $_r, has no screenshot taken after the last change of $3$_n"; return 1; }; }

# noones FILE: a stylesheet or a script in a folder that holds no page, nor does any folder above it: no one screen's
noones() { case $1 in /*|design/*) return 1 ;; *.css|*.scss|*.sass|*.less|*.js|*.mjs|*.ts) ;; *) return 1 ;; esac
  _d=$1
  while :; do case $_d in */*) _d=${_d%/*} ;; *) return 0 ;; esac
    for _h in "$dir/$_d"/*.htm*; do [ -e "$_h" ] && return 1; done; done; }
log() { cos_cache screens "$dir"; }
mtime() { date -r "$1" +%s 2>/dev/null || date +%s; }

case $cmd in
  isui) isui "$2" ;;
  gate)
    rel=${3#"$dir/"}
    case $rel in */../*|../*|*/./*|./*) ;; design/*) exit 0 ;; esac   # design/../app.html is not a mockup
    k=${4:-}; [ -n "$k" ] || k=$(kindof "$3" </dev/null) || exit 0
    hit=; why=
    # the design system first: the owner's pick, piece by piece
    sw=$(system "$k"); sr=$?
    if [ $sr = 4 ]; then isnew "$3" && { hit=1; why="$sw. "; }
    else [ $sr = 3 ] || hit=1; [ $sr = 1 ] && why="$sw. "; fi
    items=; [ -f "$dir/TRACK.md" ] && items=$(awk '{ sub(/\r$/, "") } /^- \[.\] / {
        m = substr($0, 4, 1); k = split(substr($0, 7), f, / \| /); id = f[1]; gsub(/^ +| +$/, "", id); ev = sc = vd = ""; s = v = 0
        for (j = 2; j <= k; j++) { x = f[j]; gsub(/^ +| +$|`/, "", x)
          if (x ~ /^evidence:/) { ev = x; sub(/^evidence: */, "", ev) }
          else if (x ~ /^screens:/) { sc = x; sub(/^screens: */, "", sc); s = 1 }
          else if (x ~ /^video:/) { vd = x; sub(/^video: */, "", vd); v = 1 } }
        if (id == "ui-spec" || s || v) print id "\037" m "\037" ev "\037" sc "\037" vd "\037" s "\037" v }' "$dir/TRACK.md")
    while IFS=$US read -r id m ev sc vd s v; do
      [ -n "$id" ] || continue
      # a screen meets ui-spec and the items with screens:; a video meets the items with video:
      if [ "$k" = video ]; then [ "$v" = 1 ] || continue; sc=$vd
      else [ "$s" = 1 ] || [ "$id" = ui-spec ] || continue; fi
      if [ -n "$sc" ]; then in=; set -f
        for p in $(printf '%s' "$sc" | tr ',' ' '); do case $rel in $p) in=1 ;; esac; done; set +f
        [ -n "$in" ] || continue; fi
      hit=1
      case $m in
        -) ;;
        x) w=$(refs "$ev") || why="${why}$id is closed, but $(printf '%s' "$w" | tr '\n' ';' | sed 's/;$//; s/;/; and /g'). "  ;;
        *) why="${why}the design item $id in TRACK.md is open. " ;;
      esac
    done <<EOF
$items
EOF
    [ -n "$hit" ] || exit 3
    [ -z "$why" ] && exit 0
    printf '%s\n' "${why% }"; exit 1 ;;
  kind) kindof "$2" ;;
  system) system "${3:-screens}" ;;
  piece)
    [ -f "$dir/$SYS" ] || { echo "design/SYSTEM.md does not exist: copy the template (templates/design/SYSTEM.md) first"; exit 1; }
    p=$(pid "${3:-}"); line=$(secs "$dir/$SYS" | awk -F "$US" -v p="$p" '$1 == p')
    [ -n "$p" ] && [ -n "$line" ] || { echo "design/SYSTEM.md has no piece '## ${3:-}'"; exit 1; }
    IFS=$US read -r _p f st o pk y <<EOF
$line
EOF
    e=
    case $st in
      chosen*)
        if ! okpath "$o"; then e="$e- an Options: line naming its proposal by a plain path, design/options/<piece>.md
"
        elif [ ! -f "$dir/$o" ]; then e="$e- its proposal $o does not exist
"
        else
          q=$(optcheck "$dir/$o") || e="$e- its proposal $o is not complete:
$q
"
          # the research is at most a month old when the owner picks
          rd=$(sed -n 's/\r$//; s/^[*_ -]*[Rr]esearched[*_ ]*: *\([0-9-]*\).*/\1/p' "$dir/$o" | head -n 1)
          awk -v rd="$rd" -v today="$(date +%F)" "$D2N"' BEGIN { r = d2n(rd); exit !(r >= 0 && r >= d2n(today) - 100) }' ||
            e="$e- its research ($rd) is more than a month old: research again before the owner picks
"
          hp=; for u in $(links "$dir/$o"); do case $pk in *"$u"*) hp=1 ;; esac; done
          while IFS= read -r u; do [ -n "$u" ] && case $pk in *"$u"*) hp=1 ;; esac; done <<EOF2
$(froms "$dir/$o")
EOF2
          [ -n "$hp" ] || e="$e- a Pick: line with the link of the option the owner picked
"
          rv=$(newrev "$o")
          if [ -z "$rv" ]; then e="$e- a reference review of $o by the independent reviewer in design/reviews/options/
"
          elif ! v=$(sh "$0" optreview "$rv"); then e="$e- its reference review ${rv#"$dir/"} is not complete:
$v
"
          elif [ "$v" != pass ]; then e="$e- its reference review ${rv#"$dir/"} failed: replace the rejected references and review again
"
          elif ! [ "$rv" -nt "$dir/$o" ]; then e="$e- $o changed after its reference review: review it again
"; fi
        fi ;;
      not\ applicable*|n/a*|na) [ -n "$y" ] || e="$e- a Why: line (why this piece does not apply)
"; o= ;;
      *) e="$e- it is open (Status: chosen once the owner picks, or not applicable with Why:)
" ;;
    esac
    [ -n "$e" ] && { printf '%s' "$e"; exit 1; }
    psum "$p" "$o" ;;
  options) optcheck "$2" ;;
  optreview)
    f=$2; [ -f "$f" ] || { echo "no such file"; exit 1; }; root=${f%/design/reviews/options/*}; e=
    v=$(sed -n 's/\r$//; s/^[#*_ ]*[Vv]erdict[*_ ]*: *[*_]*\([A-Za-z]*\).*/\1/p' "$f" | head -n 1 | tr 'A-Z' 'a-z')
    case $v in pass|fail) ;; *) e="$e- a 'Verdict: pass' or 'Verdict: fail' line
" ;; esac
    grep -qi '^void:' "$f" && e="$e- it is void: $(grep -i '^void:' "$f" | head -n 1 | cut -c7-)
"
    o=$(optof "$f")
    if ! okpath "$o" || [ ! -f "$root/$o" ]; then e="$e- an Options: line naming the proposal it checked (design/options/<piece>.md)
"
    else
      sec=$(block "$f" 'links checked')
      [ -n "$sec" ] || e="$e- a 'Links checked:' section, one line per link: the link, status <the HTTP code seen>, the date on the page, keep or reject and why
"
      for u in $(links "$root/$o"); do
        l=$(printf '%s\n' "$sec" | awk -v u="$u" '{ i = index($0, u); if (i) { c = substr($0, i + length(u), 1); if (c == "" || c ~ /[] |)>`,;]/) { print; exit } } }')
        [ -n "$l" ] || { e="$e- $u is not in Links checked: open it and give its status
"; continue; }
        lc=$(printf '%s' "$l" | tr 'A-Z' 'a-z'); sc=$(printf '%s' "$lc" | grep -Eo 'status *:? *[0-9]{3}' | grep -Eo '[0-9]{3}' | head -n 1)
        [ -n "$sc" ] || e="$e- $u: its status (the HTTP code seen when it was opened)
"
        case $lc in *reject*) r=reject ;; *keep*) r=keep ;; *) r=; e="$e- $u: keep or reject, and why
" ;; esac
        [ "$v" = pass ] && { [ "$r" = reject ] || case $sc in 2??) false ;; *) true ;; esac; } &&
          e="$e- Verdict: pass, but $u is rejected or did not open (status ${sc:-none}; follow a redirect and give the final page's status): a pass keeps every link
"
      done
    fi
    [ -n "$e" ] && { printf '%s' "$e"; exit 1; }
    echo "$v" ;;
  searches)   # the searches a proposal lists under Searches:, one per line, as written
    awk '{ sub(/\r$/, ""); t = $0; sub(/^[*_ -]+/, "", t); ll = tolower(t) }
      tolower($0) ~ /^##+ *option/ { exit }
      ll ~ /^searches[*_ ]*:/ { on = 1; v = t; sub(/^[^:]*: */, "", v); if (v ~ /[A-Za-z0-9]/) print v; next }
      on && $0 ~ /^[ ]*([-*+]|[0-9]+[.)]) / { v = $0; sub(/^[ ]*([-*+]|[0-9]+[.)]) +/, "", v); print v; next }
      on && (ll ~ /^[a-z ]+:/ || /^#/) { on = 0 }' "$2" ;;
  unreviewed)
    for f in "$dir"/design/options/*.md; do [ -f "$f" ] || continue; r=${f#"$dir/"}
      cleared "$r" || links "$f"; done ;;
  touch)
    [ -n "$dir" ] && [ -n "${3:-}" ] || exit 1
    l=$(log); mkdir -p "${l%/*}"; printf '%s\t%s\n' "$(mtime "$3")" "$3" >> "$l"
    # one line per file, its last change, is what the review notice reads: a busy screen must not push another one out
    [ "$(wc -l < "$l")" -gt 1000 ] && { awk -F '\t' '!($2 in l) || $1 + 0 >= m[$2] { l[$2] = $0; m[$2] = $1 + 0 } { n[$2] = NR } END { for (f in l) print n[f] "\t" l[f] }' "$l" | sort -n | cut -f 2- | tail -n 800 > "$l.$$" && mv -f "$l.$$" "$l"; }
    exit 0 ;;
  changed)
    [ -f "${3:-}" ] || exit 0
    # a file put back as it was when the turn started (git checkout) is no change: only while HEAD is still the commit
    # the turn started from (a commit made this turn can carry the new screen code)
    h0=$(cat "${4:-/nonexistent}" 2>/dev/null); hn=$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)
    find "$dir" \( -name node_modules -o -name .git -o -name dist -o -name build -o -name .venv -o -name venv -o \
      -name __pycache__ -o -name .next -o -name Pods -o -name DerivedData -o -path "$dir/design" -o -name tests -o -name test \) -prune -o \
      -type f -cnewer "$3" \( -name '*.html' -o -name '*.htm' -o -name '*.css' -o -name '*.scss' -o -name '*.sass' -o -name '*.less' \
      -o -name '*.jsx' -o -name '*.tsx' -o -name '*.vue' -o -name '*.svelte' -o -name '*.astro' -o -name '*.swift' -o -name '*.kt' \
      -o -name '*.dart' -o -name '*.js' -o -name '*.mjs' -o -name '*.ts' -o -iname '*.mp4' -o -iname '*.mov' -o -iname '*.webm' \
      -o -iname '*.m4v' -o -iname '*.mkv' \) -print 2>/dev/null | head -n 200 |
    while IFS= read -r f; do kindof "$f" </dev/null >/dev/null || continue
      [ -n "$h0" ] && [ "$h0" = "$hn" ] && git -C "$dir" ls-files --error-unmatch -- "$f" >/dev/null 2>&1 &&
        git -C "$dir" diff --quiet HEAD -- "$f" 2>/dev/null && continue
      printf '%s\n' "$f"; sh "$0" touch "$dir" "$f"; done ;;
  review) review "$2" ;;
  names)
    e=; o=$(awk "$SCRAWK" "$3" | cut -d "$US" -f 3-)
    [ -n "$o" ] || { echo "- a 'Screens:' section, one line per file or folder of the project this review judged ('- <path from the project folder>'): this screen alone, with every file that draws it"; exit 1; }
    while IFS= read -r p; do
      case $p in /*|.|..|../*|*/..|*/../*|*/./*|*//*|design|design/reviews|design/reviews/*) ;; *) [ -e "$dir/$p" ] && continue ;; esac
      e="$e- Screens: names $p, which is not a file or folder of a screen in this project (a plain path from the project folder, nothing else on the line)
"
    done <<EOF
$o
EOF
    [ -z "$e" ] || { printf '%s' "$e"; exit 1; } ;;
  own) shift 2   # state runs it, some reviews each
    while [ $# -ge 3 ]; do w=$(answers "$1" "$2" "$3" "") || { printf '%s\n' "$w"; exit 1; }; shift 3; done ;;
  state)
    shift 2
    NL='
'
    l=$(log); chg=; [ -f "$l" ] && chg=$(awk -F '\t' -v d="$dir/" '{ f = $2; if (index(f, d) == 1) f = substr(f, length(d) + 1)
        if (!(f in t)) o[++n] = f; if ($1 + 0 >= t[f]) t[f] = $1 + 0 } END { for (i = 1; i <= n; i++) print t[o[i]] "\037" o[i] }' "$l" |
      while IFS=$US read -r m f; do x=0; [ -e "$dir/$f" ] && x=1
        c=0; noones "$f" && c=1
        printf 'C\037%s\037%s\037%s\037%s\n' "$m" "$x" "$f" "$c"; done)
    rvs=$(ls -t "$dir/design/reviews/"*.md 2>/dev/null)
    if [ -z "$rvs" ]; then
      [ -n "$chg" ] || exit 0
      printf '%s changed and design/reviews/ holds no review of the screens\n' "$(printf '%s\n' "$chg" | sort -t "$US" -k 2,2n | tail -n 1 | cut -d "$US" -f 4)"; exit 1; fi
    tab=$(IFS=$NL; set -f; awk "$SCRAWK" $rvs | while IFS=$US read -r n r p; do x=0; [ -n "$p" ] && [ -e "$dir/$p" ] && x=1; printf 'T\037%s\037%s\037%s\037%s\n' "$n" "$r" "$p" "$x"; done)
    # what is shown: a page or a video by its path; a picture by the review that compares it, side by side, so by the
    # screens that review names. One thing that cannot be tied to a screen asks for every screen
    shown=; all=; [ $# -gt 0 ] || all=1
    for f in "$@"; do
      f=${f#"$dir/"}; [ -f "$dir/$f" ] || { all=1; break; }
      case $(printf '%s' "$f" | tr 'A-Z' 'a-z') in
        *.png|*.jpg|*.jpeg|*.webp|*.gif|*.avif|*.svg|*.pdf)
          r=$(IFS=$NL; set -f; grep -lF -e "${f##*/}" -- $rvs 2>/dev/null | while IFS= read -r r; do
            shots "$r" "${r%/*}" "$dir" | { while IFS= read -r i; do [ "$i" -ef "$dir/$f" ] && exit 0; done; exit 1; } && { printf '%s\n' "$r"; break; }; done)
          # a picture saved again after its review is not the one the reviewer saw
          { [ -n "$r" ] && ! [ "$dir/$f" -nt "$r" ]; } || { all=1; break; }
          us=$(printf '%s\n' "$tab" | awk -F "$US" -v r="$r" '{ if ($3 == r) e[++n] = $4; p[NR] = $4 } END {
            for (i = 1; i <= NR; i++) { for (k = 1; k <= n; k++) if (e[k] != "" && (p[i] == e[k] || index(p[i], e[k] "/") == 1)) { print p[i]; break } } }' | sort -u)
          [ -n "$us" ] || { all=1; break; } ;;
        *) us=$f ;; esac
      while IFS= read -r u; do x=0; [ -d "$dir/$u" ] && x=1; shown="${shown}F$US$u$US$x$NL"; done <<EOF
$us
EOF
    done
    [ -n "$all" ] && shown=
    all=$(printf '%s\n' "$tab" "$chg" "$shown")
    # macOS takes an accent spelled in one character or in two as the same name: compare one spelling
    n=$(printf '%s\n' "$all" | iconv -f UTF-8-MAC -t UTF-8 2>/dev/null) && [ -n "$n" ] && all=$n
    # a step that fails, or reads nothing from reviews that are there, clears no screen
    verdicts=$(printf '%s\n' "$all" | awk -F "$US" "$JUDGE") && [ -n "$tab" ] && { [ -n "$verdicts" ] || [ -z "$shown" ]; } ||
      { echo "the reviews in design/reviews/ could not be read"; exit 1; }
    old=$(printf '%s\n' "$tab" | awk -F "$US" '$4 == "" { r[++n] = $3; next } { n = 0 } END { for (i = 1; i <= n; i++) print r[i] }')   # older than any review that names its screens
    r0=$(printf '%s\n' "$rvs" | head -n 1); scoped=$(printf '%s\n' "$tab" | awk -F "$US" '$4 != "" { print 1; exit }')
    u0=$(printf '%s\n' "$tab" | awk -F "$US" '$4 == "" { print $3; exit }')
    if [ -z "$shown" ]; then
      n=1; [ "$r0" = "$u0" ] || n=
      why=$(answers "$r0" 0 "" "$n") || { printf '%s\n' "$why"; exit 1; }
      [ -n "$scoped$verdicts" ] || exit 0; fi
    # the screens with a review of their own, several at a time: the hook that asks has a few seconds
    # (with nothing to check GNU xargs runs its command once with no review: own then has nothing to say)
    mine=$(printf '%s\n' "$verdicts" | awk -F "$US" '$2 != "" { print $2; print $3; print ($4 == "" ? "-" : $4) }')
    why=$(printf '%s\n' "$mine" | tr '\n' '\0' | xargs -0 -n 15 -P 8 sh "$0" own "$dir") ||
      { printf '%s\n' "${why:-a review could not be read}"; exit 1; }
    while IFS=$US read -r newer r last lf f; do
      [ -n "$newer" ] || continue
      # a review that names no screen holds every screen while it is newer and did not pass; it clears only what no
      # review names, and only when it is older than the first review that names its screens
      if [ "$newer" = 1 ] && [ "$u0" != "$r" ]; then why=$(answers "$u0" 0 "" 1) || { printf '%s\n' "$why"; exit 1; }; fi
      [ -z "$r" ] || continue
      r=$(printf '%s\n' "$old" | head -n 1)
      # with no screen named, the last one that passed: the screens reviewed since then are named by their own reviews
      [ -z "$shown" ] && [ -n "$scoped" ] && r=$(IFS=$NL; set -f; [ -z "$old" ] || grep -il '^[#*_ ]*verdict[*_ ]*: *[*_]*pass' -- $old | while IFS= read -r o; do [ "$(review "$o")" = pass ] && { printf '%s\n' "$o"; break; }; done)
      [ -n "$r" ] || { echo "${f:-$lf} has no review of its own: no review in design/reviews/ names it in its Screens: section"; exit 1; }
      why=$(answers "$r" "$last" "$lf" 1) || { printf '%s\n' "$why"; [ -z "$scoped" ] || echo "${f:-$lf} has no review of its own: none names it in its Screens: section"; exit 1; }
    done <<EOF
$verdicts
EOF
    exit 0 ;;
  *) echo "usage: screens.sh isui|kind|gate|system|piece|options|optreview|unreviewed|touch|changed|review|names|state ..." >&2; exit 2 ;;
esac
