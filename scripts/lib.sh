# Shared helpers. Sourced by the other scripts; POSIX sh, no GNU- or macOS-only flags.

# Every git the scripts run reads only real repositories: a folder a teammate committed that looks like a bare
# repository (HEAD, config, objects/, refs/) is never discovered as one (its config could run code), and no
# repository's core.fsmonitor runs. Passed as command-line config (GIT_CONFIG_COUNT, git 2.31+), added after any
# the caller set
_n=${GIT_CONFIG_COUNT:-0}; case $_n in [0-9]|[1-9][0-9]) ;; *) _n=0 ;; esac   # a count git would refuse anyway: ours alone
eval "GIT_CONFIG_KEY_$_n=safe.bareRepository GIT_CONFIG_VALUE_$_n=explicit GIT_CONFIG_KEY_$((_n + 1))=core.fsmonitor GIT_CONFIG_VALUE_$((_n + 1))="
eval "export GIT_CONFIG_KEY_$_n GIT_CONFIG_VALUE_$_n GIT_CONFIG_KEY_$((_n + 1)) GIT_CONFIG_VALUE_$((_n + 1))"
GIT_CONFIG_COUNT=$((_n + 2)); export GIT_CONFIG_COUNT
# cos_gitenv_off -> drop those two settings again (the caller's own stay) before running something for the user: the
# owner's check command, a dispatched session. They guard the plugin's own git calls, not the user's work
cos_gitenv_off() { eval "unset GIT_CONFIG_KEY_$_n GIT_CONFIG_VALUE_$_n GIT_CONFIG_KEY_$((_n + 1)) GIT_CONFIG_VALUE_$((_n + 1))"
  if [ "$_n" = 0 ]; then unset GIT_CONFIG_COUNT; else GIT_CONFIG_COUNT=$_n; fi; }

# Print the project root (the nearest folder holding a .chief-of-staff marker) or fail. A marker of the old
# workspace layout (no "kind: project" line; removed in 0.12.0) is no root: the hooks stay silent there
cos_root() {
  d=${1:-$PWD}
  case $d in /*) ;; *) return 1 ;; esac   # a relative path never reaches "/"
  while [ -n "$d" ] && [ "$d" != "/" ]; do
    # exactly that name, inside the folder (find compares bytes; a name with a line break cannot pose as it): macOS
    # also opens .chief-of-ſtaff or .chief-of-staﬀ as the marker, names git, join and pull do not read as one (cos_fold)
    [ -f "$d/.chief-of-staff" ] && [ -n "$(find -H "$d" -mindepth 1 -maxdepth 1 -name .chief-of-staff 2>/dev/null)" ] && { cos_isproj "$d" || return 1; printf '%s\n' "$d"; return 0; }
    d=${d%/*}   # no dirname: this runs in every hook call, and a fork per level is slow on WSL drives
  done
  return 1
}
# cos_workdir ROOT DIR -> sets wd: the git worktree of ROOT's repository that holds DIR (a session working in
# ROOT/.claude/worktrees/x, where the untracked marker is not, so cos_root finds ROOT), else ROOT. What git tracks
# (STATE.md, TRACK.md and its evidence, DECISIONS.md, design/, the screens) is the worktree's copy there; what is this
# computer's only (the marker, the owner's OKs, the protocol log) stays at ROOT (cos_home). The link is read from both
# sides, as git keeps it: DIR's .git file names ROOT/.git/worktrees/<name>, whose gitdir file names that .git file back
# (a .git file an agent writes in a subfolder alone does not make it a worktree). No fork: runs in every hook call
cos_workdir() { wd=$2
  while [ -n "$wd" ] && [ "$wd" != "$1" ]; do
    if [ -f "$wd/.git" ] && [ ! -L "$wd/.git" ]; then _g=; IFS= read -r _g < "$wd/.git"
      case $_g in "gitdir: $1/.git/worktrees/"*/*|"gitdir: $1/.git/worktrees/") ;; "gitdir: $1/.git/worktrees/"*)
        _b=; IFS= read -r _b < "${_g#gitdir: }/gitdir" 2>/dev/null; [ "$_b" = "$wd/.git" ] && return 0 ;; esac; fi
    wd=${wd%/*}; done
  wd=$1; }
# cos_home DIR -> the folder that holds the project's own files of this computer for DIR, a project folder or its copy in
# a worktree: the project root when DIR is the worktree copy of it (cos_workdir), or, when git tracks the marker (the
# worktree has its own), the same folder in the main checkout if that one is a project; else DIR
cos_home() { _h=$(cos_root "$1") && [ "$_h" != "$1" ] && cos_workdir "$_h" "$1" && [ "$wd" = "$1" ] && { printf '%s\n' "$_h"; return; }
  _w=$1; while [ -n "$_w" ] && [ ! -e "$_w/.git" ]; do _w=${_w%/*}; done
  if [ -n "$_w" ] && [ -f "$_w/.git" ] && [ ! -L "$_w/.git" ]; then _g=; IFS= read -r _g < "$_w/.git"; _g=${_g#gitdir: }
    case $_g in /*/.git/worktrees/*/*) ;; /*/.git/worktrees/?*) _m=${_g%/.git/worktrees/*}; _b=; IFS= read -r _b < "$_g/gitdir" 2>/dev/null
      [ "$_b" = "$_w/.git" ] && cos_isproj "$_m${1#"$_w"}" && cos_registered "$_m${1#"$_w"}" && { printf '%s\n' "$_m${1#"$_w"}"; return; } ;; esac; fi
  printf '%s\n' "$1"; }
# cos_switch HOOK_INPUT -> sets sw to off or on when the prompt starts with /chief-of-staff:off or /chief-of-staff:on
# (alone, or followed by a space or a new line); fails otherwise. A mention later in a message switches nothing
cos_switch() { sw=; for _s in off on; do case $1 in *'"prompt":"/chief-of-staff:'$_s'"'*|*'"prompt":"/chief-of-staff:'$_s' '*|*'"prompt":"/chief-of-staff:'$_s'\n'*|\
    *'"prompt": "/chief-of-staff:'$_s'"'*|*'"prompt": "/chief-of-staff:'$_s' '*|*'"prompt": "/chief-of-staff:'$_s'\n'*) sw=$_s; return 0 ;; esac; done; return 1; }
# cos_off HOOK_INPUT -> true when the owner switched this conversation off (protocol.sh, /chief-of-staff:off)
cos_off() { _i=$(printf '%s' "$1" | sed -n 's/.*"session_id" *: *"\([A-Za-z0-9_-]*\)".*/\1/p' | head -n 1)
  [ -n "$_i" ] && [ -f "$(cos_data)/turns/$_i.off" ]; }
# cos_data -> the plugin's data folder: CLAUDE_PLUGIN_DATA in a hook; in a shell the model runs (where it is not set),
# derived from where the plugin is installed (<claude>/plugins/cache/<marketplace>/<plugin>/<version>/scripts ->
# <claude>/plugins/data/<plugin>-<marketplace>); else ~/.cache/chief-of-staff (a copy run from a checkout)
cos_data() {
  [ -n "${CLAUDE_PLUGIN_DATA:-}" ] && { printf '%s\n' "$CLAUDE_PLUGIN_DATA"; return; }
  [ -n "${GROK_PLUGIN_DATA:-}" ] && { printf '%s\n' "$GROK_PLUGIN_DATA"; return; }
  _h=$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)
  case $_h in */plugins/cache/?*/?*/?*/scripts) _v=${_h%/scripts}; _p=${_v%/*}; _m=${_p%/*}
    printf '%s/data/%s-%s\n' "${_m%/cache/*}" "${_p##*/}" "${_m##*/}" ;;
    *) printf '%s\n' "$HOME/.cache/chief-of-staff" ;; esac
}
# cos_alias_tools: a Grok or Cursor hook names its own tools. Rewrite tool_name and toolName to the Claude
# names the gates already match. Nothing else in the payload changes.
cos_alias_tools() {
  sed -E \
    -e 's/("tool_name"|"toolName")( *: *)"run_terminal_command"/\1\2"Bash"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"run_terminal_cmd"/\1\2"Bash"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"Shell"/\1\2"Bash"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"hashline_read"/\1\2"Read"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"read_file"/\1\2"Read"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"hashline_grep"/\1\2"Grep"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"grep"/\1\2"Grep"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"list_dir"/\1\2"Glob"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"web_search"/\1\2"WebSearch"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"open_page_with_find"/\1\2"WebFetch"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"open_page"/\1\2"WebFetch"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"web_fetch"/\1\2"WebFetch"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"spawn_subagent"/\1\2"Agent"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"task"/\1\2"Agent"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"hashline_edit"/\1\2"Edit"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"search_replace"/\1\2"Edit"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"StrReplace"/\1\2"Edit"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"write"/\1\2"Write"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"ask_user_question"/\1\2"AskUserQuestion"/g' \
    -e 's/("tool_name"|"toolName")( *: *)"AskQuestion"/\1\2"AskUserQuestion"/g'
}
# A project folder: the folder the owner creates, its own root, marker line "kind: project" (project.sh init)
cos_isproj() { grep -qx 'kind: project' "$1/.chief-of-staff" 2>/dev/null; }
# cos_old DIR -> true when the nearest marker above DIR is one of the old workspace layout (the briefing says so)
cos_old() { d=$1; while [ -n "$d" ] && [ "$d" != "/" ]; do [ -f "$d/.chief-of-staff" ] && { cos_isproj "$d" && return 1; return 0; }; d=${d%/*}; done; return 1; }
# cos_registered DIR -> true when DIR (its real path) is in <plugin data>/projects, the list project.sh init keeps
cos_registered() { _d=$(cd "$1" 2>/dev/null && pwd -P) && grep -Fxq "$_d" "$(cos_data)/projects" 2>/dev/null; }
# cos_owner ROOT DIR -> true when a session in DIR is a project's coordinator, the one that asks the owner and records
# the owner's OK: DIR is the root of a project folder, and that folder is registered. A subfolder, a worktree that
# carries its own marker, or a marker planted anywhere else is not. (Threads in the same folder: hooks/projects.tsx)
cos_owner() { [ "$1" = "$2" ] && cos_isproj "$1" && cos_registered "$1"; }
# cos_ignore_owner DIR -> the owner's files (and their moved-aside copies) never enter git: DIR/.gitignore gets the two
# lines once, when DIR is inside a repository (the nearest .git at DIR or above). An agent cannot write these names itself
cos_ignore_owner() { _r=$1; while [ -n "$_r" ] && [ ! -e "$_r/.git" ]; do _r=${_r%/*}; done; [ -n "$_r" ] || return 0
  _g="$1/.gitignore"; [ -L "$_g" ] && return 0; for _p in '/.owner-ok*' '/.owner-items*'; do grep -qxF "$_p" "$_g" 2>/dev/null && continue
    [ -s "$_g" ] && [ -n "$(tail -c 1 "$_g")" ] && echo >> "$_g"; printf '%s\n' "$_p" >> "$_g"; done 2>/dev/null; }

# cos_fold -> stdin with each character macOS folds into plain letters in a file name written as those letters: APFS
# compares names with full Unicode case folding, so .owner-oK (Kelvin sign), .mcp.jſon (long s) and .chief-of-staﬀ
# (a ligature) open the protected files. These nine are every character whose folding is plain ASCII; raw or as a
# JSON \u escape in lower case
cos_fold() { LC_ALL=C sed "$(printf 's/\342\204\252/k/g; s/\305\277/s/g; s/\357\254\200/ff/g; s/\357\254\201/fi/g; s/\357\254\202/fl/g; s/\357\254\203/ffi/g; s/\357\254\204/ffl/g; s/\357\254[\205\206]/st/g; s/\\\\u212a/k/g; s/\\\\u017f/s/g; s/\\\\ufb00/ff/g; s/\\\\ufb01/fi/g; s/\\\\ufb02/fl/g; s/\\\\ufb03/ffi/g; s/\\\\ufb04/ffl/g; s/\\\\ufb0[56]/st/g')"; }

# fm_get FILE KEY -> value of KEY in the YAML front matter (first --- block), empty if absent.
# Tolerates CRLF line endings.
fm_get() {
  K=$2 awk '
    { sub(/\r$/, "") }
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 && index($0, ENVIRON["K"] ":") == 1 { v = substr($0, length(ENVIRON["K"]) + 2); sub(/^ +/, "", v); print v; exit }
  ' "$1" 2>/dev/null
}

# fm_set FILE KEY VALUE -> replace KEY in the front matter (adds it if missing).
# Values go through the environment so awk does not interpret backslashes.
fm_set() {
  tmp="$1.tmp.$$"
  K=$2 V=$3 awk '
    { sub(/\r$/, "") }
    NR == 1 { print; infm = ($0 == "---"); next }
    infm && $0 == "---" { if (!done) print ENVIRON["K"] ": " ENVIRON["V"]; infm = 0; print; next }
    infm && index($0, ENVIRON["K"] ":") == 1 { print ENVIRON["K"] ": " ENVIRON["V"]; done = 1; next }
    { print }
  ' "$1" > "$tmp" && mv "$tmp" "$1"
}

# cos_lib ROOT -> prints the owner's personal library folder, the path in <plugin data>/library (project.sh library).
# Returns 1 when none is set or its disk is unplugged (offline: a missing or empty mount point under /Volumes, /mnt
# or /media), 2 when it is missing anywhere else, or exists without .library-id and notes/ (an empty mount point,
# or a wrong path), 3 when the path is not one absolute path.
cos_lib() {
  # the owner's one library, <plugin data>/library (project.sh library); none set: offline
  _l=$(head -n 1 "$(cos_data)/library" 2>/dev/null); [ -n "$_l" ] || { printf '%s\n' "$1/knowledge"; return 1; }
  printf '%s\n' "$_l"
  case $_l in /*) ;; *) return 3 ;; esac
  case $_l in */../*|*/..|*/./*) return 3 ;; esac
  # offline only when the disk that holds it is unplugged; a library missing anywhere else was moved or
  # deleted (an agent cannot make it "offline" to skip the gates): broken
  if [ ! -d "$_l" ]; then
    # a mount point: /Volumes/<disk> (macOS), /media/<user>/<disk> or /mnt/<disk> (Linux); any other path is broken
    case $_l in
      /Volumes/?*/*|/mnt/?*/*) _m=$(printf '%s' "$_l" | cut -d/ -f1-3) ;;
      /media/?*/?*/*) _m=$(printf '%s' "$_l" | cut -d/ -f1-4) ;;
      *) return 2 ;;
    esac
    [ -d "$_m" ] && [ -n "$(ls -A "$_m" 2>/dev/null)" ] && return 2   # a mounted disk without the library: moved or deleted
    return 1
  fi
  [ -f "$_l/.library-id" ] && [ -d "$_l/notes" ] || return 2
}

# One library: "personal" (cos_lib, the owner's). The name-and-path form stays, so a second library needs no rewrite.
# cos_libs ROOT -> "name<TAB>path" for every library
cos_libs() { printf 'personal\t%s\n' "$(cos_lib "$1")"; }
# cos_libname ROOT DIR -> the library a session uses
cos_libname() { echo personal; }
# cos_libpath ROOT NAME -> the folder of library NAME; returns as cos_lib, and 4 when no library has that name
cos_libpath() {
  [ "$2" = personal ] && { cos_lib "$1"; return; }
  _l=$(cos_libs "$1" | awk -F '\t' -v n="$2" '$1 == n { print $2; exit }')
  [ -n "$_l" ] || { printf '%s\n' "$1/knowledge"; return 4; }
  printf '%s\n' "$_l"
  [ -f "$_l/.library-id" ] && [ -d "$_l/notes" ] || return 2
}
# cos_cfg ROOT -> one checksum of the project's settings (the marker: pace:); recorded at the first
# turn and by project.sh init/trust, so a change made any other way shows at the turn end
cos_cfg() { cat "$1/.chief-of-staff" 2>/dev/null | cksum | tr -d ' \t'; }
cos_cfgrec() { printf '%s/cos-cfg-%s' "${CLAUDE_PLUGIN_DATA:-$HOME/.cache/chief-of-staff}" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)"; }
cos_cfgsave() { _c=$(cos_cfgrec "$1"); mkdir -p "$(dirname "$_c")" && { [ -f "$_c" ] && chmod u+w "$_c"; cos_cfg "$1" > "$_c"; chmod 444 "$_c"; }; }
# cos_limit SECONDS CMD... -> CMD with its output, stopped after SECONDS (status 124, nothing printed then). A hook
# that hits Claude Code's own limit is killed and loses all it printed, so slow steps run inside a smaller budget.
# timeout(1) where it exists (it stops the whole process group); else the command runs in the background into a
# file, so a grandchild left running cannot hold the hook's output open
cos_limit() {
  _s=$1; shift
  command -v timeout >/dev/null 2>&1 && { timeout "$_s" "$@"; return; }
  _o=$(mktemp "${TMPDIR:-/tmp}/cos-limit.XXXXXX") || { "$@"; return; }
  "$@" > "$_o" 2>/dev/null & _p=$!; _n=0; _m=$(( ${_s%.*} * 5 + 2 ))
  while kill -0 "$_p" 2>/dev/null; do
    [ $_n -ge $_m ] && { kill "$_p" 2>/dev/null; rm -f "$_o"; return 124; }
    if sleep 0.2 2>/dev/null; then _n=$((_n + 1)); else sleep 1; _n=$((_n + 5)); fi
  done
  wait "$_p"; _r=$?; cat "$_o"; rm -f "$_o"; return $_r
}
# cos_cache NAME KEY -> a file for this computer's cache (never in a library or the workspace), one per KEY
# cos_hsum -> a sha256 of stdin (cksum where neither shasum nor sha256sum exists)
cos_hsum() { if command -v shasum > /dev/null 2>&1; then shasum -a 256 | cut -c1-64
  elif command -v sha256sum > /dev/null 2>&1; then sha256sum | cut -c1-64; else cksum | tr -d ' \t'; fi; }
cos_cache() { printf '%s/%s-%s' "${CLAUDE_PLUGIN_DATA:-$HOME/.cache/chief-of-staff}" "$1" "$(printf '%s' "$2" | cksum | cut -d' ' -f1)"; }
# cos_ids LIB -> the note ids of LIB, one per line, from a cache that stays valid until notes/ changes (adding,
# removing or renaming a note changes the folder's mtime; ids are file names, so an edit inside a note cannot
# change them). Saves a stat per note per hook on slow disks (WSL drives, cloud folders)
cos_ids() {
  [ -d "$1/notes" ] || return 0
  _k=$(cos_cache ids "$1")
  [ "$_k" -nt "$1/notes" ] || { mkdir -p "${_k%/*}"; ls "$1/notes" 2>/dev/null | sed -n 's/\.md$//p' > "$_k.$$" && mv -f "$_k.$$" "$_k"; }
  cat "$_k" 2>/dev/null
}
# cos_libof ROOT FILE -> "name<TAB>path" of the library whose notes/ holds FILE (empty when none)
cos_libof() {
  cos_libs "$1" | while IFS="$(printf '\t')" read -r _n _p; do
    case $2 in "$_p/notes/"*) printf '%s\t%s\n' "$_n" "$_p"; break ;; esac
  done
}
# cos_epoch "YYYY-MM-DD HH:MM" (or a T between, or a date alone = the end of that day) -> seconds since 1970;
# empty for anything else. Local time, unless an offset follows ("2026-10-25 18:00 -0300", or -03:00): teammates
# in other time zones read the same instant only with the offset written
cos_epoch() {
  _v=$(printf '%s' "$1" | tr T ' ' | sed 's/ *\([+-][0-2][0-9]\):\{0,1\}\([0-5][0-9]\)$/ \1\2/'); _z=
  case $_v in
    [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]) _v="$_v 23:59" ;;
    [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]' '[0-2][0-9]:[0-5][0-9]) ;;
    [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]' '[0-2][0-9]:[0-5][0-9]' '[+-][0-2][0-9][0-5][0-9]) _z=${_v##* }; _v=${_v% *} ;;
    *) return 0 ;;
  esac
  if [ -n "$_z" ]; then date -j -f '%Y-%m-%d %H:%M:%S %z' "$_v:00 $_z" +%s 2>/dev/null || date -d "$_v $_z" +%s 2>/dev/null
  else date -j -f '%Y-%m-%d %H:%M:%S' "$_v:00" +%s 2>/dev/null || date -d "$_v" +%s 2>/dev/null; fi
}
# cos_ago MINUTES -> "12 min", "3 h 5 min", "2 d"
cos_ago() { if [ "$1" -lt 60 ]; then echo "$1 min"; elif [ "$1" -lt 1440 ]; then echo "$(($1 / 60)) h $(($1 % 60)) min"; else echo "$(($1 / 1440)) d"; fi; }
# A question line under "## For the owner to decide" carries the time it was asked: "- (asked 2026-10-25 18:00 -0300) ...".
# The Stop hook stamps each new top-level line, so the oldest open question keeps its age when asked: is rewritten
# or a later question is added (asked: alone, the old format, still counts)
COS_ASKED='/^\(asked [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9] [0-2][0-9]:[0-5][0-9]( [+-][0-2][0-9][0-5][0-9])?\) */'
# cos_board ROOT -> one line per board card in one pass (hooks run it every turn), fields split by \037:
#   file member project status asked due questions unstamped stamps lines bytes long text qstamps
# questions: open question lines; unstamped: top-level ones without (asked ...); stamps: their times, split by \036;
# lines, bytes, long: the card's size and its lines over 300 characters; text: the question lines without the template's placeholder or their (asked ...) stamp;
# qstamps: the (asked ...) time of each question in text, in the same order, empty when unstamped, split by \036
cos_board() {
  for _c in "$1"/board/*.md; do [ -f "$_c" ] || continue
    LC_ALL=C awk '
      function cl(s) { gsub(/[\001-\037\177]/, "", s); return s }
      function out() { if (fn != "") printf "%s\037%s\037%s\037%s\037%s\037%s\037%d\037%d\037%s\037%d\037%d\037%d\037%s\037%s\n", fn, V["member"], V["project"], V["status"], V["asked"], V["due"], nq, nu, sp, nl, nb, lg, qt, qs }
      FNR == 1 { out(); fn = FILENAME; split("", V); fm = 0; on = 0; nq = nu = nl = nb = lg = 0; sp = qt = qs = "" }
      { nb += length($0) + 1; nl++; if (length($0) > 300) lg++; sub(/\r$/, "") }
      FNR == 1 && $0 == "---" { fm = 1; next }
      fm { if ($0 == "---") fm = 0
           else if (match($0, /^[a-z_]+:/)) { k = substr($0, 1, RLENGTH - 1); if (!(k in V)) { v = substr($0, RLENGTH + 1); sub(/^ +/, "", v); V[k] = substr(cl(v), 1, 200) } }
           next }
      /^## / { on = ($0 ~ /^## For the owner to decide/); next }
      on { l = $0; top = (l ~ /^[-*] +/); sub(/^[-*] +/, "", l); t = ""
           if (match(l, '"$COS_ASKED"')) { t = substr(l, 8, RLENGTH - 7); sub(/\) *$/, "", t); l = substr(l, RLENGTH + 1) }
           if (l == "" || l ~ /^\(/) next
           nq++; if (top && t == "") nu++; if (t != "") sp = sp (sp == "" ? "" : "\036") t
           if (nq <= 10) { qt = qt (qt == "" ? "" : "\036") substr(cl(l), 1, 300); qs = qs (nq == 1 ? "" : "\036") t } }
      END { out() }' "$1"/board/*.md 2>/dev/null
    return 0; done
}
# cos_stamp CARD WHEN -> stamp every unstamped top-level question line of CARD with (asked WHEN)
cos_stamp() {
  W=$2 awk '{ r = $0; sub(/\r$/, "") }
    /^## / { on = ($0 ~ /^## For the owner to decide/); print r; next }
    on && match($0, /^[-*] +/) { p = substr($0, 1, RLENGTH); l = substr($0, RLENGTH + 1)
      if (l != "" && l !~ /^\(/) { print p "(asked " ENVIRON["W"] ") " l; next } }
    { print r }' "$1" > "$1.tmp.$$" && mv "$1.tmp.$$" "$1"
}
# cos_decisions FILE -> the decisions in force in a project's DECISIONS.md, "when<TAB>decision<TAB>who", oldest first.
# Line format: "- YYYY-MM-DD HH:MM | decision | who | replaces: <when of an earlier line, or ->"; a later line
# replaces an earlier one, and "revoked: <why>" as the decision withdraws it. Lines are never edited
cos_decisions() {
  LC_ALL=C awk -F ' [|] ' '{ sub(/\r$/, "") } /^- [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9] [0-2][0-9]:[0-5][0-9] [|] / {
      id = substr($1, 3); r = $4; sub(/^ *replaces: */, "", r); sub(/ *$/, "", r); if (r != "" && r != "-") R[r] = 1
      n++; I[n] = id; D[n] = $2; Wh[n] = $3 }
    END { for (i = 1; i <= n; i++) if (!(I[i] in R) && D[i] !~ /^revoked:/) { d = D[i]; w = Wh[i]; gsub(/[\001-\037]/, "", d); gsub(/[\001-\037]/, "", w); print I[i] "\t" d "\t" w } }' "$1" 2>/dev/null
}
# cos_freezepaths: the paths "Frozen:" decisions on stdin name after "freeze:", one per line. The list runs to the next
# "; <key>:" or to the ")" that closes the decision, so a name may hold ")" or ";" ("final (1).mp4"); paths are split
# at a comma followed by a space
cos_freezepaths() { LC_ALL=C sed -n 's/.*[Ff][Rr][Ee][Ee][Zz][Ee]: *//p' | LC_ALL=C sed -E 's/; *[A-Za-z]+:.*//; s/\) *$//' |
  LC_ALL=C awk '{ n = split($0, a, /, +/); for (i = 1; i <= n; i++) { p = a[i]; gsub(/^[ `]+|[ `]+$/, "", p); sub(/\/+$/, "", p); if (p != "") print p } }'; }
# a key or token in a file that would go to the team or in a team message (the panel's import check list, plus
# Stellar secret seeds)
COS_SECRETS='sk_live_[0-9A-Za-z]{20}|rk_live_[0-9A-Za-z]{20}|_authToken=[^ ]{20}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40}|sk-[A-Za-z0-9_-]{32}|xox[baprs]-[A-Za-z0-9-]{10}|AIza[0-9A-Za-z_-]{35}|eyJ[A-Za-z0-9_-]{10}[.]eyJ[A-Za-z0-9_-]{10}[.]|(^|[^A-Z0-9])S[A-Z2-7]{55}([^A-Z0-9]|$)'
# cos_fast ROOT -> true in hackathon pace (pace: fast in the marker, which only the owner can write):
# internal work needs one specialist or the reviewer; the reviewer is for what goes outside
cos_fast() { grep -qx 'pace: fast' "$(cos_home "$1")/.chief-of-staff" 2>/dev/null; }
# cos_broken ROOT PROJECT -> the time (seconds) of the latest turn of PROJECT in the last 24 h that ended without the
# specialists, the reviewer or the track gate, and that nothing fixed since; empty when none. Fixed: a later turn of
# the same session complied, or a later turn of any session ran a specialist and the reviewer without a violation
cos_broken() {
  [ -f "$1/.protocol.log" ] || return 0
  awk -v p="project=$2" -v c=$(($(date +%s) - 86400)) 'index($0, " " p " ") {
      t = 0; id = ""; for (i = 1; i <= NF; i++) { if ($i ~ /^t=/) t = substr($i, 3) + 0; if ($i ~ /^turn=/) id = $i }
      if (/violation=1/) { if (t >= c) bad[id] = t; next }
      if (/specialists=0 reviewers=0/) next
      delete bad[id]
      if (/substantive=1/ && !/specialists=0/ && !/reviewers=0/) for (k in bad) delete bad[k] }
    END { for (k in bad) if (bad[k] > m) m = bad[k]; if (m) print m }' "$1/.protocol.log"
}
