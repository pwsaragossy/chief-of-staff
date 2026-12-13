# Does this Bash call put a screen in front of the owner? Reads the hook's JSON, prints "open" when a command it runs
# launches a page, a picture, a video or a local address in a browser or viewer; prints nothing when it does not.
# ENVIRON["ROOT"]: the project folder. The command is split the way the shell splits it, so only a word that is run
# counts: the text of a file being written, a search, a commit message or Python's open() is not a launch, and neither
# is a browser with no window (headless).
# ponytail: one pass over words, quotes, $( ) and heredocs, not a shell; a launch hidden in a script on disk or in a
# built name (a=op; ${a}en) is not seen. The Artifact and SendUserFile checks are the hard part
BEGIN { SCREEN = "localhost|127\\.[0-9]|0\\.0\\.0\\.0|\\[::1?\\]|https?://(10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|[^/\"' ]*\\.local([:/\"' ]|$))|\\.html?([^a-z]|$)|\\.(png|jpe?g|webp|gif|avif|svg|pdf|mp4|mov|webm|m4v|mkv)([^a-z0-9]|$)"
  ROOT = tolower(ENVIRON["ROOT"])
  # code that launches: Python's webbrowser, or a child process whose program is the launcher
  CHILD = "(import|from|-m) +webbrowser|webbrowser\\.open|(system|popen|run|call|check_call|check_output|exec[a-z]*|spawn[a-z]*)\\( *[[(]? *[\"'`](/usr/bin/)?(open|xdg-open|osascript)[\"' ]" }
{ raw = raw $0 "\n" }
END {
  if (!match(raw, /"command" *: *"/)) exit
  W = unjson(substr(raw, RSTART + RLENGTH)); scan(W, 0)
  if (found) print "open" }
function unjson(s,  c, n, i, o, b, h) { n = split(s, c, ""); o = b = ""
  for (i = 1; i <= n && c[i] != "\""; i++) { if (length(b) > 200) { o = o b; b = "" }
    if (c[i] != "\\") { b = b c[i]; continue }
    i++
    if (c[i] == "n") b = b "\n"; else if (c[i] == "t") b = b "\t"; else if (c[i] == "r") b = b (c[i+1] c[i+2] == "\\n" ? "" : " ")
    else if (c[i] == "u") { h = tolower(c[i+1] c[i+2] c[i+3] c[i+4]); i += 4; b = b (h ~ /^00[2-7]/ ? sprintf("%c", 16 * (index("0123456789abcdef", substr(h, 3, 1)) - 1) + index("0123456789abcdef", substr(h, 4, 1)) - 1) : "?") }
    else b = b c[i] }
  return o b }
function base(s,  a, n) { n = split(s, a, "/"); return n ? a[n] : s }
function screen(t) { t = tolower(t); return t ~ SCREEN || (ROOT != "" && index(t, ROOT)) }
# scan TEXT: split it in commands, run judge() on each. w: the words; v[k]: word k holds a variable
function scan(s, d,  c, n, i, ch, w, v, k, b, t, has, dq, j, e, sub_, p, q, hd, hn, nm, red, rf, line, body, nl, var) {
  if (d > 6) found = 1   # nested past what anyone writes: not read, so held
  if (found) return
  n = split(s, c, ""); k = hn = has = dq = red = var = 0; b = t = rf = ""
  for (i = 1; i <= n + 1; i++) {
    ch = i > n ? "\n" : c[i]
    if (length(b) > 200) { t = t b; b = "" }
    if (ch == "\\" && i < n) { i++; if (c[i] != "\n") { b = b (dq && c[i] !~ /["\\$`]/ ? "\\" : "") c[i]; has = 1 }; continue }
    if (ch == "\"" && i <= n) { dq = !dq; has = 1; continue }
    if ((ch == "$" && c[i+1] == "(") || ch == "`") {   # $( ) and ` `: its commands run too, quoted or not
      e = ch == "`" ? "`" : ")"; p = 1; q = ""; sub_ = ""
      for (j = i + (e == ")" ? 2 : 1); j <= n; j++) { if (c[j] == "\\") { q = q c[j] c[j+1]; j++; continue }
        if (e == ")" && c[j] == "(") p++; else if (c[j] == e && --p == 0) break
        q = q c[j]; if (length(q) > 200) { sub_ = sub_ q; q = "" } }
      scan(sub_ q, d + 1); b = b "$"; has = var = 1; i = j; continue }
    if (ch == "$" && c[i+1] == "'" && !dq) { has = 1; for (i += 2; i <= n && c[i] != "'"; i++) { if (c[i] == "\\") i++; b = b c[i] }; continue }
    if (dq && i <= n) { if (ch == "$") var = 1; b = b ch; continue }
    if (ch == "'") { has = 1; for (i++; i <= n && c[i] != "'"; i++) { b = b c[i]; if (length(b) > 200) { t = t b; b = "" } }; continue }
    if (ch == "#" && !has) { while (i < n && c[i+1] != "\n") i++; continue }
    if (ch == "<" && c[i+1] == "<" && c[i+2] != "<") { i++; if (c[i+1] == "-") i++; red = 3; has = 0; b = t = ""; continue }
    if (ch !~ /[ \t\n;&|()<>]/) { if (ch == "$") var = 1; b = b ch; has = 1; continue }
    if (has) { t = t b
      if (red == 3) hd[++hn] = t; else if (red == 1) rf = t; else if (!((ch == ">" || ch == "<") && t ~ /^[0-9]$/)) { w[++k] = t; v[k] = var }
      red = 0 }
    b = t = ""; has = var = 0
    if (ch == " " || ch == "\t") continue
    if (ch == ">" || ch == "<") { red = ch == ">" ? 1 : 2; while (c[i+1] == ">" || c[i+1] == "<" || c[i+1] == "&" || c[i+1] == "|") i++; continue }
    if (ch == "&" && c[i+1] == ">") continue
    # the rest of the line still belongs to a command that reads a heredoc: its body comes after the newline
    body = ""
    if (hn && ch != "\n") { line = ""; for (j = i; j <= n && c[j] != "\n"; j++) line = line c[j]; nl = j } else nl = i
    if (hn) { for (p = 1; p <= hn; p++) while (nl < n) { line = ""; for (j = nl + 1; j <= n && c[j] != "\n"; j++) line = line c[j]
          nl = j; q = line; sub(/^\t+/, "", q); if (q == hd[p]) break
          body = body line "\n" }
      if (ch == "\n") i = nl; else { for (j = i; j <= n && c[j] != "\n"; j++) ; for (; j < nl; j++) c[j] = "" ; if (nl <= n) c[nl] = "\n" }
      hn = 0 }
    if (body != "" && rf != "") { nm = base(rf); files[nm] = files[nm] body }
    if (k) judge(w, v, k, body, d)
    if (found) return
    k = 0; rf = ""; red = 0 } }
# judge: one command. f: the place of its program, after assignments, shell keywords and wrappers
function judge(w, v, k, body, d,  f, p, a, i, x, code, nm, hid) {
  for (f = 1; f <= k; f++) { p = w[f]
    if (p ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || p ~ /^(if|then|elif|else|while|until|do|!|\{|time)$/) continue
    if (base(p) ~ /^(sudo|nohup|command|exec|env|builtin|caffeinate|nice|setsid|g?timeout|xargs|stdbuf|npx|bunx)$/) {
      if (p ~ /xargs$/) x = 1
      while (f < k && w[f+1] ~ /^(-.*|[0-9.]+[smh]?|\{\})$/) f++
      continue }
    break }
  if (f > k) return
  p = tolower(base(w[f])); a = ""; hid = 0
  for (i = f + 1; i <= k; i++) { a = a " " w[i]; if (v[i]) x = 1
    if (w[i] ~ /^--?headless/) hid = 1
    if (w[i] ~ /^-(exec|execdir|ok)$/) { code = ""; for (i++; i <= k; i++) code = code " " w[i]; scan(code " $F", d + 1); return } }
  if (p == "eval") { scan(a, d + 1); return }
  if (p ~ /^(ba|z|da|k)?sh$/) { for (i = f + 1; i < k; i++) if (w[i] ~ /^-[a-z]*c$/) { scan(w[i+1], d + 1); return }
    if (body != "") scan(body, d + 1)
    for (i = f + 1; i <= k; i++) { nm = base(w[i]); if (nm in files) scan(files[nm], d + 1) }
    return }
  if (p == "gio" && w[f+1] != "open") return
  if (p == "osascript") {   # a notice or a spoken line that names a file shows no screen
    code = tolower(a " " body)
    if (code ~ /open|url|activate|quick ?look/ && (screen(code) || (x && screen(W)))) found = 1
    return }
  if (p == "qlmanage" && a !~ / -p/) return
  if (p ~ /^(ffplay|mpv|vlc|qlmanage)$/) { if (a !~ / (-nodisp|--no-video|--vo=null)/ && (screen(a) || x)) found = 1; return }
  if (p ~ /^(open|open-cli|xdg-open|gio|start|sensible-browser|x-www-browser)$/) {
    if (hid) return
    # a relative name with no extension, or an app: the folder it is in is elsewhere in the command
    for (i = f + 1; i <= k; i++) { if (w[i] ~ /^-[ab]$/) { i++; continue }
      if (p == "open" && w[i] !~ /^[-\/]|:\/\// && w[i] ~ /(^|\/)[^.\/]+\/?$|\.app\/?$/) x = 1 }
    if (screen(a) || (x && screen(W))) found = 1
    return }
  if (p ~ /^(firefox|chromium|chromium-browser|google-chrome.*|google chrome.*|safari|brave browser|microsoft edge)$/) {
    if (!hid && (screen(a) || (x && screen(W)))) found = 1
    return }
  if (p ~ /^(python[0-9.]*|node|npm|pnpm|yarn|bun|deno|uv|uvx|ruby|perl|pytest|playwright|cypress|vite|vitest|next|astro|webpack|serve)$/) {
    code = a "\n" body
    for (i = f + 1; i <= k; i++) { nm = base(w[i]); if (nm in files) code = code files[nm] }
    code = tolower(code)
    # a test browser with a window, or a tool told to open its page, is on the owner's screen
    if (code ~ /headless["']? *[:=] *(false|0)|devtools["']? *[:=] *true|(^| )--(headed|open|ui)( |\n|$)/) found = 1
    else if ((p " " code) ~ /playwright +(show-report|show-trace|codegen|open)|cypress +open/) found = 1
    else if (code ~ /webdriver\.(chrome|firefox|safari|edge)\(/ && code !~ /headless/) found = 1
    else if (code ~ CHILD && screen(W)) found = 1 } }
