#!/bin/sh
# Screens: the design gate (no screen code before its design) and the review gate (no screen reaches the owner before
# an independent side-by-side review against real reference apps). Hook inputs shaped like the JSON the hooks receive.
# Run alone (sh tests/screens.sh) or from scripts/selftest.sh. Exit 1 when a check fails.
set -u
exec </dev/null
S=$(cd "$(dirname "$0")/../scripts" && pwd)
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
T=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$T"' EXIT
export CLAUDE_PLUGIN_DATA="$T/data"
P=$T/app; Q=$T/plain; mkdir -p "$P" "$Q"
{ sh "$S/project.sh" init "$P" && sh "$S/project.sh" init "$Q"; } >/dev/null || { echo "FAIL fixture: project.sh init"; exit 1; }
# P tests the TRACK.md design items alone: its owner turned the design system off (tests/design-system.sh covers it)
chmod u+w "$P/.chief-of-staff" && printf 'design-system: off\n' >> "$P/.chief-of-staff"
mkdir -p "$P/out" "$P/content" "$P/design/reviews" "$P/shots"
track() { cat > "$P/TRACK.md" <<EOF
---
track: software
stage: 1
---
## Stage 1: Design
- [x] flows | Flows | card: designer | needs: - | evidence: out/flows.md
$1
- [ ] review-1 | Review | card: reviewer | needs: flows, ui-spec | evidence:
EOF
}
echo flows > "$P/out/flows.md"
track '- [ ] ui-spec | Screens | card: designer | needs: flows | evidence:'

# hook input: event, then the rest of the JSON object
ev() { printf '{"session_id":"%s","hook_event_name":"%s"%s}' "${SID:-u1}" "$1" "${2:-}"; }
h() { printf '%s' "$1" | CLAUDE_PROJECT_DIR="$2" sh "$S/protocol.sh"; }
rc() { h "$1" "$2" >/dev/null 2>&1; echo $?; }
w() { ev PreToolUse ",\"tool_name\":\"${3:-Write}\",\"tool_input\":{\"file_path\":\"$1\",\"content\":\"$2\"}"; }
pw() { ev PostToolUse ",\"tool_name\":\"${3:-Write}\",\"tool_input\":{\"file_path\":\"$1\",\"content\":\"$2\"}"; }
art() { ev PreToolUse ",\"tool_name\":\"Artifact\",\"tool_input\":{\"file_path\":\"$1\"${2:-}}"; }
send() { ev PreToolUse ",\"tool_name\":\"SendUserFile\",\"tool_input\":{\"files\":[\"$1\"],\"status\":\"normal\"}"; }
stop() { ev Stop ",\"stop_hook_active\":false,\"last_assistant_message\":\"$1\""; }

# the design gate
check "screen code waits while the design item is open, and the block says how the designer works" 'o=$(h "$(w "$P/content/app.html" "<div>")" "$P" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "the design item ui-spec in TRACK.md is open" && printf "%s" "$o" | grep -q "Role card: designer" && printf "%s" "$o" | grep -q "fresh web research first" && printf "%s" "$o" | grep -q "1-2 real apps" && printf "%s" "$o" | grep -q "References:"'
check "an Edit and a MultiEdit of screen code wait too" '[ "$(rc "$(w "$P/content/app.css" "a{}" Edit)" "$P")" = 2 ] && [ "$(rc "$(w "$P/src/Home.tsx" "x" MultiEdit)" "$P")" = 2 ]'
check "the designer writes mockups under design/" '[ "$(rc "$(w "$P/design/home.html" "<div>")" "$P")" = 0 ]'
check "text, tests and plain scripts are not screen code" '[ "$(rc "$(w "$P/out/notes.md" "x")" "$P")" = 0 ] && [ "$(rc "$(w "$P/src/util.ts" "export const a = 1")" "$P")" = 0 ] && [ "$(rc "$(w "$P/src/Home.test.tsx" "x")" "$P")" = 0 ] && [ "$(rc "$(w "$P/tests/page.html" "x")" "$P")" = 0 ]'
check "native and script files count when they use a UI framework" '[ "$(rc "$(w "$P/App/HomeView.swift" "import SwiftUI")" "$P")" = 2 ] && [ "$(rc "$(w "$P/web/main.js" "document.createElement(1)")" "$P")" = 2 ] && [ "$(rc "$(w "$P/App/Model.swift" "struct A {}")" "$P")" = 0 ]'
check "a path through design/.. is not a mockup, through the hook and to screens.sh itself" '[ "$(rc "$(w "$P/design/../content/app.html" "x")" "$P")" = 2 ] && sh "$S/screens.sh" gate "$P" "$P/design/../content/app.html" >/dev/null; [ $? = 1 ]'
check "a file outside the project folder is not held" '[ "$(rc "$(w "$T/elsewhere/app.html" "x")" "$P")" = 0 ]'
echo 'A spec with no references.' > "$P/out/ui.md"
printf 'References: https://example.com\nLibrary: none\n' > "$P/README.md"
for e in "" "out" "/etc/hosts" "../app/README.md"; do
  track "- [x] ui-spec | Screens | card: designer | needs: flows | evidence: $e"
  check "a design item closed with evidence '$e' (empty, a folder, outside, ..) holds" '[ "$(rc "$(w "$P/content/app.html" "x")" "$P")" = 2 ]'
done; rm -f "$P/README.md"
track '- [x] ui-spec | Screens | card: designer | needs: flows | evidence: out/ui.md'
check "a design item closed with a stub still holds: it must name reference apps with links and the library" 'o=$(h "$(w "$P/content/app.html" "x")" "$P" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "no .References:. section with a link" && printf "%s" "$o" | grep -q "no .Library:. line"'
printf 'References:\n- Linear: https://linear.app (shots/linear.png)\n' > "$P/out/ui.md"
check "references without the library still hold" 'h "$(w "$P/content/app.html" "x")" "$P" 2>&1 | grep -q "no .Library:. line"'
printf '# Screens\n\n## References\n\n- Linear: https://linear.app (shots/linear.png)\n- Things: https://culturedcode.com/things/\n\nLibrary: [[n1]]\n' > "$P/out/ui.md"
check "the design done (references with links and the library) opens screen code" '[ "$(rc "$(w "$P/content/app.html" "x")" "$P")" = 0 ]'
track '- [-] ui-spec | Screens | card: designer | needs: flows | why: a command-line tool, no screens'
check "a design item marked not applicable opens screen code" '[ "$(rc "$(w "$P/content/app.html" "x")" "$P")" = 0 ]'
track '- [ ] ui-spec | Screens | card: designer | needs: flows | screens: content/app.html, src/* | evidence:'
check "screens: limits the gate to the product's screens (a video composition is not one)" '[ "$(rc "$(w "$P/video/scene.html" "x")" "$P")" = 0 ] && [ "$(rc "$(w "$P/content/app.html" "x")" "$P")" = 2 ] && [ "$(rc "$(w "$P/src/a/B.tsx" "x")" "$P")" = 2 ]'
track '- [ ] look | Look | card: designer | needs: flows | screens: * | evidence:'
check "any item with screens: is a design item, whatever its id" 'h "$(w "$P/x.vue" "x")" "$P" 2>&1 | grep -q "the design item look in TRACK.md is open"'
: > "$Q/b.css"; : > "$Q/index.html"; touch -t 202512310000 "$Q/b.css" "$Q/index.html"   # older than the reviews below
check "an existing screen of a project with no design system yet is not held, and the session is told once per turn to propose one" 'h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null; [ "$(rc "$(w "$Q/index.html" "x")" "$Q")" = 0 ] && o=$(h "$(pw "$Q/index.html" "x")" "$Q") && printf "%s" "$o" | grep -q "additionalContext\":\"chief-of-staff: this turn changes screen code (index.html)" && printf "%s" "$o" | grep -q "This project keeps no design system yet" && [ -z "$(h "$(pw "$Q/b.css" "x")" "$Q")" ]'
check "outside a project the gates are silent" '[ "$(rc "$(w "$T/loose/a.html" "x")" "$T/loose")" = 0 ] && [ "$(rc "$(art "$T/loose/a.html")" "$T/loose")" = 0 ]'

# the review gate
SID=u2; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null
mkdir -p "$Q/design/reviews" "$Q/shots"; echo ours > "$Q/shots/ours.png"; echo linear > "$Q/shots/linear.png"
echo '<div>' > "$Q/index.html"; touch -t 202601010000 "$Q/index.html"; h "$(pw "$Q/index.html" "x")" "$Q" >/dev/null
check "a changed screen with no review is not shown: an Artifact, a file sent" 'o=$(h "$(art "$Q/index.html")" "$Q" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "holds no review of the screens" && printf "%s" "$o" | grep -q "Role card: reviewer" && printf "%s" "$o" | grep -q "side by side" && [ "$(rc "$(send "$Q/shots/ours.png")" "$Q")" = 2 ]'
check "a drawing, a pdf or an avif picture of the screen is held too: sent, published, opened or pointed at" '[ "$(rc "$(send "$Q/shots/home.svg")" "$Q")" = 2 ] && [ "$(rc "$(send "$Q/out/home.PDF")" "$Q")" = 2 ] && [ "$(rc "$(art "$Q/home.avif")" "$Q")" = 2 ] && [ "$(rc "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"open shots/home.svg\"}")" "$Q")" = 2 ] && [ "$(rc "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"open out/home.pdf\"}")" "$Q")" = 2 ] && o=$(h "$(stop "Pronto: veja out/home.pdf")" "$Q" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "points at a screen"'
check "what is not a page or a picture, and an Artifact read or list, pass" '[ "$(rc "$(send "$Q/report.md")" "$Q")" = 0 ] && [ "$(rc "$(art "$Q/index.html" ",\"action\":\"list\"")" "$Q")" = 0 ]'
check "an answer that points the owner at the screen cannot end before the review" 'o=$(h "$(stop "Pronto: abre http://localhost:3013")" "$Q" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "This answer points at a screen" && ! h "$(stop "Feito, sem tela.")" "$Q" 2>&1 | grep -q "points at a screen"'
printf 'Verdict: pass\n' > "$Q/design/reviews/2026-01-01 0100 home.md"
check "an incomplete review is rejected as it is written, and does not clear the screen" 'o=$(h "$(pw "$Q/design/reviews/2026-01-01 0100 home.md" "x")" "$Q" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "Screen review rejected" && printf "%s" "$o" | grep -q "References:" && printf "%s" "$o" | grep -q "two different saved screenshots" && [ "$(rc "$(art "$Q/index.html")" "$Q")" = 2 ]'
review() { printf 'Reviewing: home\nVerdict: %s\nReferences:\n- Linear: https://linear.app\nSide by side:\n- [ours](shots/ours.png) | `shots/linear.png`\n' "$1" > "$Q/design/reviews/$2.md"; touch -t "$3" "$Q/design/reviews/$2.md"; }
: > "$Q/shots/empty1.png"; : > "$Q/shots/empty2.png"
printf 'Verdict: pass\nReferences: https://linear.app\nSide by side: shots/empty1.png | shots/empty2.png\n' > "$Q/design/reviews/x1.md"
printf 'Verdict: pass\nReferences: https://linear.app\nSide by side: shots/ours.png | `./shots/ours.png`\n' > "$Q/design/reviews/x2.md"
check "a review of empty pictures, or of one picture named twice, compares nothing and is rejected" '! sh "$S/screens.sh" review "$Q/design/reviews/x1.md" >/dev/null && sh "$S/screens.sh" review "$Q/design/reviews/x2.md" | grep -q "found 1"'
rm -f "$Q/design/reviews/x1.md" "$Q/design/reviews/x2.md"
review fail "2026-01-01 0100 home" 202601010100
check "a failed review keeps the screen from the owner" 'h "$(art "$Q/index.html")" "$Q" 2>&1 | grep -q "failed: fix the screen and review it again"'
review pass "2026-01-01 0200 home" 202601010200
sleep 1; SID=u2b; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null   # a new turn: these reviews stand for the reviewer's
check "a passing review newer than every screen change clears it" '[ "$(rc "$(art "$Q/index.html")" "$Q")" = 0 ] && [ "$(rc "$(send "$Q/shots/ours.png")" "$Q")" = 0 ] && [ "$(rc "$(stop "Abre http://localhost:3013")" "$Q")" = 0 ] && sh "$S/screens.sh" state "$Q"'
touch -t 202601010300 "$Q/index.html"; h "$(pw "$Q/index.html" "x" Edit)" "$Q" >/dev/null
check "an edit after the passing review holds the screen again, and so does opening it in the owner.s browser" 'h "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"open http://localhost:3013\"}")" "$Q" 2>&1 | grep -q "this opens a screen for the owner"'
for c in "open -a Safari http://192.168.0.4:3000" "osascript -e \\\"open location \\\\\\\"http://[::1]:5173\\\\\\\"\\\"" "python3 -m webbrowser http://app.local:3000" "open $Q/index.html"; do
  check "a browser launcher aimed at the screen is held: $c" 'h "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$c\"}")" "$Q" 2>&1 | grep -q "this opens a screen for the owner"'
done
check "a launcher aimed elsewhere, and a server URL in another command, pass" '[ "$(rc "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"open https://example.com\"}")" "$Q")" = 0 ] && [ "$(rc "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"curl -s http://localhost:3013/api\"}")" "$Q")" = 0 ]'
# what a command runs decides, not the words in it: the screen of Q is not cleared here, so each launch is held
json() { awk 'BEGIN { ORS = "" } { gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t"); print (NR > 1 ? "\\n" : "") $0 }'; }
runs_() { cj=$(printf '%s' "$1" | json); cj=",\"cwd\":\"$Q\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$cj\",\"description\":\"Open the start page\"}"
  h "$(ev PreToolUse "$cj")" "$Q" 2>&1 | grep -q "this opens a screen for the owner"; }
shows() { if runs_ "$2"; then echo "ok   a command that shows a screen is held: $1"; else echo "FAIL a command that shows a screen is held: $1"; fail=1; fi; }
quiet() { if runs_ "$2"; then echo "FAIL a command that shows nothing passes: $1"; fail=1; else echo "ok   a command that shows nothing passes: $1"; fi; }
quiet "headless browser tests, silent, on a local file" 'cat > prova.py <<'\''E'\''
from playwright.sync_api import sync_playwright
log=open("prova/log.txt","w"); start=0
with sync_playwright() as p:
    b=p.chromium.launch(args=["--mute-audio"]); pg=b.new_page()
    pg.goto("file:///tmp/walk/index.html"); pg.screenshot(path="prova/01.png")
E
python3 prova.py && ls prova/*.png'
quiet "a headless browser on a local address, with headless written out" 'python3 - <<E
b=p.chromium.launch(headless=True); b.new_page().goto("http://localhost:8742/?mute")
E'
quiet "Python reads a page with open()" 'python3 -c "s=open('\''index.html'\'').read(); print(len(s))"'
quiet "a search for the words" 'grep -n "open\|start" index.html; sed -n 1,9p "index.html" | grep -o "silence_(start|end)"'
quiet "a commit message and a comment" 'git commit -m "fix; open index.html on start" # then open index.html'
quiet "a file written with the word, not run" 'cat > notes.md <<E
open index.html
firefox http://localhost:3000
E
ls shots/*.png'
quiet "a server and a test run" 'npm start & sleep 2; curl -s http://localhost:3000/index.html; npx playwright test home.html'
quiet "Chrome with no window" '"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --screenshot=a.png http://localhost:3000'
quiet "a notice that names a picture" 'osascript -e "display notification \"saved shots/a.png\""'
quiet "Chrome with no window, through open" 'open -n -a "Google Chrome" --args --headless http://localhost:3000'
quiet "a driver with no window" 'python3 -c "o.add_argument(\"--headless\"); webdriver.Chrome(options=o).get(\"http://localhost:3000\")"'
quiet "a video made, not played" 'ffmpeg -i a.mp4 b.mp4 && ffplay -nodisp -autoexit b.mp4'
quiet "an app opened with no page or file named" 'open -a Docker; osascript -e "quit app \"Docker\""; ls index.html'
shows "on a later line" 'cd web
open index.html'
shows "after a chain, a pipe or a test" 'npm run build && open dist/index.html'
shows "in the background, with a wrapper and a variable set" 'sleep 2 && BROWSER=x nohup /usr/bin/open http://localhost:3000 &'
shows "a quoted program name" '"open" index.html'
shows "in an if, a loop or a group" 'for f in a b; do if [ -f $f.html ]; then { open $f.html; }; fi; done'
shows "a variable that holds the page" 'F=index.html; open "$F"'
shows "in a nested shell" 'bash -lc "sleep 1; open index.html"'
shows "in eval, inside quotes" 'echo "$(eval "open index.html")"'
shows "through find and xargs" 'find . -name "*.html" -exec open {} \;'
shows "through xargs" 'ls *.html | xargs -n 1 open'
shows "after a heredoc" 'cat > index.html <<E
<p>it'\''s done
E
open index.html'
shows "on the line that starts a heredoc" 'cat > a.txt <<E && open index.html
x
E'
shows "a script written and run in one command" 'cat > go.sh <<E
open index.html
E
sh go.sh'
shows "a child process of Python" 'python3 -c "import subprocess; subprocess.run([\"open\", \"index.html\"])"'
shows "a child process of node" 'node -e "require(\"child_process\").execSync(\"open http://localhost:3000\")"'
shows "Python webbrowser in a script run at once" 'python3 - <<E
import webbrowser
webbrowser.open("http://localhost:3000")
E'
shows "a test browser with a window" 'python3 - <<E
p.chromium.launch(headless=False).new_page().goto("http://localhost:3000")
E'
shows "a test run with a window" 'npx playwright test --headed'
shows "Chrome with a window" '"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" http://localhost:3000'
shows "a dev server told to open its page" 'npm run dev -- --open'
shows "the open package of npm" 'npx -y open http://localhost:3000'
shows "the Playwright report" 'npx playwright show-report'
shows "a driver with a window" 'python3 -c "webdriver.Chrome().get(\"http://localhost:3000\")"'
shows "a video player" 'ffplay out.mp4'
shows "AppleScript that opens an address" 'osascript -e "tell application \"Safari\" to open location \"http://localhost:3000\""'
shows "after lines that end in CR LF" "$(printf 'cat > a.txt <<E\r\nx\r\nE\r\nopen index.html\r')"
shows "an app of the project" 'cd '"$Q"' && open build/My.app'
mkdir -p "$T/badawk"; printf '#!/bin/sh\ncase "$*" in *opens.awk*) exit 2 ;; esac\nexec /usr/bin/awk "$@"\n' > "$T/badawk/awk"; chmod +x "$T/badawk/awk"
check "a command the check cannot read is held" 'PATH="$T/badawk:$PATH" runs_ "ls; open x"'
check "an edit after the passing review holds the screen again" 'h "$(art "$Q/index.html")" "$Q" 2>&1 | grep -q "index.html changed after the newest passing review"'

# who writes the review: the independent reviewer subagent
SID=u3; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null; sleep 1
review pass "2026-01-01 0400 home" 202601010400; touch "$Q/design/reviews/2026-01-01 0400 home.md"
check "a review written by the session itself is void and does not clear the screen" 'o=$(h "$(stop "ok")" "$Q" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "without the independent reviewer subagent, so it is void" && grep -q "^Void: " "$Q/design/reviews/2026-01-01 0400 home.md" && h "$(art "$Q/index.html")" "$Q" 2>&1 | grep -q "it is void"'
SID=u4; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null; sleep 1
review pass "2026-01-01 0500 home" 202601010500; touch "$Q/design/reviews/2026-01-01 0500 home.md"
h "$(ev PostToolUse ",\"tool_name\":\"Agent\",\"tool_input\":{\"prompt\":\"Role card: reviewer. Library: none found for home\"}")" "$Q" >/dev/null
check "a review the reviewer subagent wrote stands and clears the screen" '[ "$(rc "$(stop "ok")" "$Q")" = 0 ] && ! grep -q "^Void: " "$Q/design/reviews/2026-01-01 0500 home.md" && [ "$(rc "$(art "$Q/index.html")" "$Q")" = 0 ] && [ "$(rc "$(ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"open http://localhost:3013\"}")" "$Q")" = 0 ]'
check "once the screen is cleared, a pdf and a drawing reach the owner" '[ "$(rc "$(send "$Q/out/home.pdf")" "$Q")" = 0 ] && [ "$(rc "$(send "$Q/shots/home.svg")" "$Q")" = 0 ]'
touch -t 202601010600 "$Q/index.html"; h "$(pw "$Q/index.html" "x" Edit)" "$Q" >/dev/null; touch -t 202601010550 "$Q/shots/ours.png" "$Q/shots/linear.png"
review pass "2026-01-01 0700 home" 202601010700
check "a passing review whose screenshots are all older than the last change does not clear it" 'h "$(art "$Q/index.html")" "$Q" 2>&1 | grep -q "has no screenshot taken after the last change of index.html"'
echo ours2 > "$Q/shots/ours.png"; touch -t 202601010650 "$Q/shots/ours.png"
check "a fresh screenshot of the screen in the review clears it" '[ "$(rc "$(art "$Q/index.html")" "$Q")" = 0 ]'
SID=u4b; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$Q" >/dev/null
touch -t 202601010800 "$Q/index.html"; h "$(pw "$Q/index.html" "x" Edit)" "$Q" >/dev/null
check "a screen that is not cleared holds the second stop too, twice at most, then lets go" 'a=$(rc "$(stop "Abre http://localhost:3013")" "$Q"); b=$(rc "$(ev Stop ",\"stop_hook_active\":true,\"last_assistant_message\":\"Abre http://localhost:3013\"")" "$Q"); c=$(rc "$(ev Stop ",\"stop_hook_active\":true,\"last_assistant_message\":\"Abre http://localhost:3013\"")" "$Q"); d=$(rc "$(ev Stop ",\"stop_hook_active\":true,\"last_assistant_message\":\"Abre http://localhost:3013\"")" "$Q"); [ "$a$b$c$d" = 2220 ] || { echo "$a$b$c$d"; false; }'

# two sessions of one project: the reviewer one of them ran counts for the other, whose turn is open when the review is
# written. A fresh project: nothing here ran a reviewer before
N=$T/two; O=$T/other; mkdir -p "$N" "$O"; { sh "$S/project.sh" init "$N" && sh "$S/project.sh" init "$O"; } >/dev/null
mkdir -p "$N/design/reviews/shots" "$O/design/reviews/shots"
for d in "$N" "$O"; do echo a > "$d/design/reviews/shots/a.png"; echo b > "$d/design/reviews/shots/b.png"; done
turn() { SID=$1; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$2" >/dev/null; }
launch() { SID=$1; h "$(ev PreToolUse ",\"tool_name\":\"Agent\",\"tool_input\":{\"prompt\":\"Role card: reviewer. Library: none found for x\"}")" "$2" >/dev/null 2>&1; }
back() { SID=$1; h "$(ev PostToolUse ",\"tool_name\":\"Agent\",\"tool_input\":{\"prompt\":\"Role card: reviewer. Library: none found for x\"},\"tool_response\":{\"status\":\"${3:-completed}\"}")" "$2" >/dev/null; }
rv() { { printf 'Verdict: %s\n' "$3"; [ -z "${4:-}" ] || printf 'Screens:\n%s\n' "$4"; printf 'References: https://linear.app\nSide by side:\n- shots/%s\n- shots/b.png\n' "${5:-a.png}"; } > "$1/design/reviews/$2.md"; }
void() { grep -q '^Void: ' "$1/design/reviews/$2.md"; }
endturn() { SID=$1; h "$(stop "ok")" "$2" >/dev/null 2>&1; }
runs() { printf '%s/reviewers-%s' "$CLAUDE_PLUGIN_DATA" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)"; }
turn b0 "$N"; sleep 1; rv "$N" none pass; endturn b0 "$N"
check "two sessions: a review no session's reviewer wrote is void" 'void "$N" none'
turn b1 "$N"; turn a1 "$N"; launch a1 "$N"; sleep 1; rv "$N" running pass; endturn b1 "$N"
check "two sessions: a review the other session's reviewer is still writing stands" '! void "$N" running'
back a1 "$N"; endturn a1 "$N"
check "two sessions: and it stands at the end of the session that ran the reviewer" '! void "$N" running'
turn b2 "$N"; turn a2 "$N"; launch a2 "$N"; sleep 1; rv "$N" finished pass; back a2 "$N"; endturn b2 "$N"
check "two sessions: a review of a reviewer that finished before the other turn ended stands" '! void "$N" finished'
turn b3 "$N"; sleep 1; rv "$N" later pass; touch -t "$(date -v+9S +%Y%m%d%H%M.%S 2>/dev/null || date -d '+9 seconds' +%Y%m%d%H%M.%S)" "$N/design/reviews/later.md"; endturn b3 "$N"
check "two sessions: a review written after the other session's reviewer ended is void" 'void "$N" later'
turn b4 "$O"; launch a4 "$N"; sleep 1; rv "$O" foreign pass; endturn b4 "$O"
check "two sessions: a reviewer running in another project does not count" 'void "$O" foreign'
rm -f "$(runs "$N")"; turn b5 "$N"; launch a5 "$N"; back a5 "$N" async_launched; sleep 1; rv "$N" bg pass; endturn b5 "$N"
check "two sessions: a reviewer the other session sent to the background counts" '! void "$N" bg'
awk '{ print $1 - 10900, $2, $3 }' "$(runs "$N")" > "$T/r" && cat "$T/r" > "$(runs "$N")"; turn b6 "$N"; sleep 1; rv "$N" old pass; endturn b6 "$N"
check "two sessions: a background reviewer of more than 3 hours ago does not count" 'void "$N" old'

rm -f "$(runs "$N")"; turn b7 "$N"; now=$(date +%s); printf '%s a7 start\n%s a7 end\n%s a7 start\n%s a7 end\n' $((now - 60)) $((now - 50)) $((now + 60)) $((now + 70)) > "$(runs "$N")"
sleep 1; rv "$N" gap pass; endturn b7 "$N"
check "two sessions: a review written between two runs of the other session's reviewer is void" 'void "$N" gap'
printf '%s a8 start\n' $((now + 60)) > "$(runs "$N")"; turn b8 "$N"; sleep 1; rv "$N" early pass; endturn b8 "$N"
check "two sessions: a review written before the other session's reviewer started is void" 'void "$N" early'

# each screen is held by its own review, the newest that names it under Screens:
V=$T/many; mkdir -p "$V"; sh "$S/project.sh" init "$V" >/dev/null; mkdir -p "$V/x" "$V/y" "$V/z" "$V/lib" "$V/design/reviews/shots"
for i in a b c old; do echo "$i" > "$V/design/reviews/shots/$i.png"; touch -t 202601010150 "$V/design/reviews/shots/$i.png"; done
shot() { echo "$1" > "$V/design/reviews/shots/$1.png"; touch -t "$2" "$V/design/reviews/shots/$1.png"; }
chg() { echo "<p>$2" > "$V/$1"; touch -t "$2" "$V/$1"; sh "$S/screens.sh" touch "$V" "$V/$1"; }
at() { rv "$V" "$1" "$3" "$4" "${5:-}"; touch -t "$2" "$V/design/reviews/$1.md"; }
st() { sh "$S/screens.sh" state "$V" "$@"; }
sendall() { ev PreToolUse ",\"tool_name\":\"SendUserFile\",\"tool_input\":{\"files\":[$1],\"status\":\"normal\"}"; }
bash_() { ev PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$1\"}"; }
ans() { ev Stop ",\"cwd\":\"$V\",\"stop_hook_active\":false,\"last_assistant_message\":\"$1\""; }
turn m1 "$V"
for f in x y z; do chg $f/index.html 202601010100; done
at y 202601010200 pass '- y/index.html'; at x 202601010300 fail '- `x/index.html`' c.png
check "own review: a screen with its passing review is shown while another screen's newer review failed" '[ "$(rc "$(art "$V/y/index.html")" "$V")" = 0 ] && [ "$(rc "$(send "$V/y/index.html")" "$V")" = 0 ]'
check "own review: the failed screen stays blocked" 'h "$(art "$V/x/index.html")" "$V" 2>&1 | grep -q "x.md, failed"'
echo s > "$V/z/still.html"
check "own review: a screen no review names stays blocked, and so does one that never changed" 'h "$(art "$V/z/index.html")" "$V" 2>&1 | grep -q "z/index.html has no review of its own" && [ "$(rc "$(art "$V/z/still.html")" "$V")" = 2 ]'
check "own review: one call with a cleared and a failed screen is blocked" '[ "$(rc "$(sendall "\"$V/y/index.html\",\"$V/x/index.html\"")" "$V")" = 2 ]'
check "own review: a call that also names what cannot be read is blocked" '[ "$(rc "$(sendall "\"$V/y/index.html\",\"$V/gone.png\"")" "$V")" = 2 ] && [ "$(rc "$(sendall "\"$V/y/index.html\",\"$T/elsewhere.html\"")" "$V")" = 2 ] && [ "$(rc "$(sendall "\"$V/y/index.html\",\"$V/x/index\\u002ehtml\"")" "$V")" = 2 ] && [ "$(rc "$(sendall "\"$V/y/index.html\",\"x/index.html\"")" "$V")" = 2 ]'
check "own review: a shell open of the cleared file passes; of the failed one, of an address, or with anything else in the command, not" '[ "$(rc "$(bash_ "open $V/y/index.html")" "$V")" = 0 ] && [ "$(rc "$(bash_ "open $V/x/index.html")" "$V")" = 2 ] && [ "$(rc "$(bash_ "open http://localhost:3000")" "$V")" = 2 ] && [ "$(rc "$(bash_ "open $V/y/index.html; open http://localhost:3000")" "$V")" = 2 ]'
sleep 1; turn m2 "$V"   # a new turn: these reviews stand for the reviewer's
check "own review: an answer that links the cleared screen ends; the failed one, or an address, does not" '! h "$(ans "Veja [index.html](y/index.html).")" "$V" 2>&1 | grep -q "points at a screen" && h "$(ans "Veja y/index.html e x/index.html")" "$V" 2>&1 | grep -q "points at a screen" && h "$(ans "y/index.html em localhost:3000")" "$V" 2>&1 | grep -q "points at a screen"'
check "own review: an answer that links the cleared screen and gives a local address does not end" 'r=0; for a in http://192.168.0.4:3000 10.0.0.5:3000 http://127.0.1.1:80 http://app.local:3000 "http://[::1]:5173"; do h "$(ans "y/index.html em $a")" "$V" 2>&1 | grep -q "points at a screen" || { echo "passed: $a"; r=1; }; done; [ $r = 0 ]'
mkdir -p "$V/x/kit"; echo x > "$V/x/Card.jsx"
check "own review: a call that also sends a component, or a folder, waits for every screen; words do not count" '[ "$(rc "$(sendall "\"$V/y/index.html\",\"$V/x/Card.jsx\"")" "$V")" = 2 ] && [ "$(rc "$(sendall "\"$V/y/index.html\",\"$V/x/kit\"")" "$V")" = 2 ] && [ "$(rc "$(sendall "\"$V/y/index.html\",\"x/kit\"")" "$V")" = 2 ] && [ "$(rc "$(ev PreToolUse ",\"cwd\":\"$V/y\",\"tool_name\":\"SendUserFile\",\"tool_input\":{\"files\":[\"$V/y/index.html\"],\"caption\":\"Tela nova. Veja a/b.\"}")" "$V")" = 0 ]'
check "own review: a picture follows the screens of the review that compares it" '[ "$(rc "$(send "$V/design/reviews/shots/a.png")" "$V")" = 0 ] && [ "$(rc "$(send "$V/design/reviews/shots/c.png")" "$V")" = 2 ] && [ "$(rc "$(send "$V/design/reviews/shots/old.png")" "$V")" = 2 ]'
echo new > "$V/design/reviews/shots/a.png"
check "own review: a picture saved again after its review is not the one the reviewer saw" '[ "$(rc "$(send "$V/design/reviews/shots/a.png")" "$V")" = 2 ]'
shot a 202601010150; at y2 202601010400 pass '- y/index.html'
check "own review: with no screen named, one failed screen holds even when a newer review of another passed" 'o=$(st); [ $? = 1 ] && printf "%s" "$o" | grep -q "x.md, failed"'
at x2 202601010500 pass '- x/index.html'
check "own review: with no screen named, a changed screen no review names holds" 'o=$(st); [ $? = 1 ] && printf "%s" "$o" | grep -q "z/index.html has no review of its own"'
at z 202601010510 pass '- z'
check "own review: with every screen passed, a call that names none passes" 'st && [ "$(rc "$(bash_ "open http://localhost:3000")" "$V")" = 0 ]'
chg x/index.html 202601010600
check "own review: a change of one screen after its review holds that screen alone" '[ "$(rc "$(art "$V/y/index.html")" "$V")" = 0 ] && h "$(art "$V/x/index.html")" "$V" 2>&1 | grep -q "x/index.html changed after the newest passing review" && ! st >/dev/null'
chg y/style.css 202601010600
check "own review: a stylesheet beside the screen counts as its change" 'st "$V/y/index.html" | grep -q "y/style.css changed after"'
chg lib/app.css 202601010600; shot d 202601010605
printf 'Verdict: pass\nScreens: y, lib/app.css\nReferences: https://linear.app\nSide by side: shots/d.png shots/b.png\n' > "$V/design/reviews/y3.md"; touch -t 202601010610 "$V/design/reviews/y3.md"
check "own review: a folder and a comma list name the screen too" 'st "$V/y/index.html"'
chg lib/app.css 202601010620
check "own review: a file the review names outside the screen's folder counts as its change" 'st "$V/y/index.html" | grep -q "lib/app.css changed after"'
echo n > "$V/new.html"; at stray 202601010700 pass "" d.png
check "own review: a newer passing review that names no screen clears none once reviews name theirs" '! st "$V/x/index.html" >/dev/null && ! st "$V/new.html" >/dev/null && ! st >/dev/null'
at stray 202601010700 fail "" d.png
check "own review: a newer failed review that names no screen holds them all" 'st "$V/z/index.html" | grep -q "it has no Screens: section"'
rm -f "$V/design/reviews/stray.md"
check "own review: a review saved without its screens, or naming what is not one, is rejected as it is written" 'f="$V/design/reviews/bad.md"; r=0; for s in "" "- gone.html" "- ../many/x" "- ." "- $V/x" "- design/reviews"; do rv "$V" bad pass "$s"; o=$(h "$(pw "$f" x)" "$V" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "Screens:" || { echo "accepted: $s"; r=1; }; done; rv "$V" bad pass "- x/index.html"; [ "$(rc "$(pw "$f" x)" "$V")" = 0 ] || r=1; rm -f "$f"; [ $r = 0 ]'
# files several screens share
V=$T/shared; mkdir -p "$V"; sh "$S/project.sh" init "$V" >/dev/null; mkdir -p "$V/x" "$V/y" "$V/z/css" "$V/lib" "$V/design/reviews/shots"
shot a 202601010150; shot b 202601010150; for f in x y z; do chg $f/index.html 202601010100; done
at y 202601010200 pass "- y/index.html
- lib/app.css"; chg lib/app.css 202601010220; shot c 202601010230; at x 202601010300 pass "- x/index.html
- lib/app.css" c.png
check "own review: a shared file changed after the review of one screen holds it, though a newer review of another names the file too" 'st "$V/x/index.html" && st "$V/y/index.html" | grep -q "lib/app.css changed after"'
at y 202601010310 pass "- y/index.html"; echo s > "$V/z/index.html"; chg z/css/z.css 202601010400
check "own review: a stylesheet of another screen's folder holds no other screen" 'st "$V/y/index.html"'
chg lib/ui.js 202601010400
check "own review: a shared script no review names holds every screen" 'st "$V/y/index.html" | grep -q "lib/ui.js changed after"'
# file names, the change log and the time the check takes
V=$T/names; mkdir -p "$V"; sh "$S/project.sh" init "$V" >/dev/null; mkdir -p "$V/Tela, Um" "$V/b" "$V/s" "$V/design/reviews/shots"
shot a 202601010150; shot b 202601010150; chg "Tela, Um/a b.html" 202601010100; at c 202601010200 pass "- Tela, Um/a b.html"
check "own review: a path with a comma and spaces is named on its own line" 'sh "$S/screens.sh" names "$V" "$V/design/reviews/c.md" && st "$V/Tela, Um/a b.html"'
if printf 'i' | iconv -f UTF-8-MAC -t UTF-8 >/dev/null 2>&1; then
  mkdir -p "$V/Início"; chg "Início/a.html" 202601010100; at i 202601010200 pass "- $(printf 'Início/a.html' | iconv -f UTF-8 -t UTF-8-MAC)"
  check "own review: an accent spelled the other way names the same screen" 'st "$V/Início/a.html"'
fi
chg "Tela, Um/a b.html" 202601010300
l=$CLAUDE_PLUGIN_DATA/screens-$(printf '%s' "$V" | cksum | cut -d' ' -f1); awk -v f="$V/b/b.html" 'BEGIN { for (i = 0; i < 2500; i++) print 1767240000 + i "\t" f }' >> "$l"; chg b/b.html 202601010310
check "own review: many changes of one screen do not push the change of another out of the log" '[ "$(wc -l < "$l")" -lt 100 ] && st "$V/Tela, Um/a b.html" | grep -q "changed after the newest passing review"'
touch -t 202601010100 "$V/Tela, Um/a b.html"; sh "$S/screens.sh" touch "$V" "$V/Tela, Um/a b.html"
awk -v f="$V/b/b.html" 'BEGIN { for (i = 0; i < 1100; i++) print 1767240000 + i "\t" f }' >> "$l"; chg b/b.html 202601010310
check "own review: a file put back with an older date keeps its last change in the log" 'st "$V/Tela, Um/a b.html" | grep -q "changed after the newest passing review"'
mkdir -p "$T/noawk"; printf '#!/bin/sh\ncase "$*" in *"function beside"*) exit 2 ;; esac\nexec /usr/bin/awk "$@"\n' > "$T/noawk/awk"; chmod +x "$T/noawk/awk"; at "Tela" 202601010330 pass "- Tela, Um"; at b 202601010320 pass "- b"
check "own review: reviews that cannot be read clear no screen, named or not" 'PATH="$T/noawk:$PATH" st | grep -q "could not be read" && PATH="$T/noawk:$PATH" st "$V/b/b.html" | grep -q "could not be read"'
V=$T/big; mkdir -p "$V"; sh "$S/project.sh" init "$V" >/dev/null; mkdir -p "$V/s" "$V/design/reviews/shots"; shot a 202601010150; shot b 202601010150
i=0; while [ $i -lt 40 ]; do i=$((i + 1)); chg s/$i.html 202601010100; at r$i 202601010200 pass "- s/$i.html"; done
check "own review: 40 screens reviewed one by one clear a call that names none" 'st'
at r7 202601010200 fail "- s/7.html"
check "own review: and one of the 40 that failed holds the call that names none" 'st | grep -q "r7.md, failed"'
X=$T/slow; mkdir -p "$X"; cp -R "$S" "$X/scripts"; cp -R "$S/../templates" "$X/templates"; printf '#!/bin/sh\n[ "$1" = state ] && sleep 20\nexit 0\n' > "$X/scripts/screens.sh"
check "own review: a check that runs out of time blocks, inside the hook's 5 seconds" 'b=$(date +%s); o=$(printf "%s" "$(art "$V/y/index.html")" | CLAUDE_PROJECT_DIR="$V" sh "$X/scripts/protocol.sh" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "did not finish in time" && [ $(($(date +%s) - b)) -lt 5 ]'
# reviews from before Screens: existed keep answering for what no other review names
L=$T/legacy; V=$L; mkdir -p "$L"; sh "$S/project.sh" init "$L" >/dev/null; mkdir -p "$L/x" "$L/y" "$L/design/reviews/shots"
shot a 202601010150; shot b 202601010150; chg x/index.html 202601010100; chg y/index.html 202601010100
at before 202601010200 pass ""
check "own review: an older review that names no screen still clears what it cleared before" 'st && st "$L/x/index.html"'
mkdir -p "$T/gnu"; printf '#!/bin/sh\nf=$(mktemp); cat > "$f"; [ "$(wc -c < "$f")" -gt 1 ] || { rm -f "$f"; shift 5; exec "$@"; }\n/usr/bin/xargs "$@" < "$f"; r=$?; rm -f "$f"; exit $r\n' > "$T/gnu/xargs"; chmod +x "$T/gnu/xargs"
check "own review: and it does where xargs runs its command once on nothing (GNU)" 'PATH="$T/gnu:$PATH" st'
at before2 202601010300 fail ""; at y 202601010400 pass "- y/index.html"
check "own review: a screen's own review clears it past an older failed review that names none, which still holds the rest" 'st "$L/y/index.html" && st "$L/x/index.html" | grep -q "before2.md, failed"'

# screen code written by a shell command meets the same design gate at the end of the turn
track '- [ ] ui-spec | Screens | card: designer | needs: flows | evidence:'
SID=u5; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$P" >/dev/null; sleep 1
echo '<div>' > "$P/content/shell.html"
check "screen code a shell command wrote while the design is open cannot end the turn quietly" 'o=$(h "$(stop "ok")" "$P" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "changed screen or video code by a shell command while its design is not done: content/shell.html"'
check "and it is recorded for the review gate" 'h "$(art "$P/content/shell.html")" "$P" 2>&1 | grep -q "content/shell.html changed and design/reviews/ holds no review"'
SID=u6; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$P" >/dev/null; sleep 1; echo '<p>' > "$P/design/mock.html"
check "a mockup a shell command wrote under design/ is the designer's" '! h "$(stop "ok")" "$P" 2>&1 | grep -q "by a shell command"'
mkdir -p "$P/src/design"; SID=u7; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$P" >/dev/null; sleep 1; echo 'x' > "$P/src/design/B.tsx"
check "a folder named design deeper in the project is not the designer's" 'h "$(stop "ok")" "$P" 2>&1 | grep -q "src/design/B.tsx"'
rm -f "$P/src/design/B.tsx" "$P/content/shell.html"
if command -v git >/dev/null; then
  git -C "$P" init -q && git -C "$P" -c user.name=t -c user.email=t@t add content && git -C "$P" -c user.name=t -c user.email=t@t commit -qm x content 2>/dev/null
  echo '<div>' > "$P/content/kept.html"; git -C "$P" add content/kept.html; git -C "$P" -c user.name=t -c user.email=t@t commit -qm y
  sleep 1; SID=u8; h "$(ev UserPromptSubmit ",\"prompt\":\"x\"")" "$P" >/dev/null; sleep 1
  echo '<b>' > "$P/content/kept.html"; git -C "$P" checkout -q -- content/kept.html
  check "screen code a shell command changed and put back (git checkout) is no change" '! h "$(stop "ok")" "$P" 2>&1 | grep -q "by a shell command"'
  echo '<b>' > "$P/content/kept.html"; git -C "$P" -c user.name=t -c user.email=t@t commit -qam z
  GIT_COMMITTER_DATE="2001-01-01T00:00:00" git -C "$P" -c user.name=t -c user.email=t@t commit -q --amend --no-edit
  check "screen code a shell command wrote and committed this turn, even with an old commit date, is a change" 'h "$(stop "ok")" "$P" 2>&1 | grep -q "content/kept.html"'
fi

# the designer names its references
h "$(ev PostToolUse ",\"tool_name\":\"WebSearch\",\"tool_input\":{\"query\":\"apps\"}")" "$P" >/dev/null
check "a designer cannot finish without its references" 'o=$(h "$(ev SubagentStop ",\"stop_hook_active\":false,\"last_assistant_message\":\"Role: designer ## Never-skip checklist ok\"")" "$P" 2>&1); [ $? = 2 ] && printf "%s" "$o" | grep -q "References:"'
check "a designer with references finishes" '[ "$(rc "$(ev SubagentStop ",\"stop_hook_active\":false,\"last_assistant_message\":\"Role: designer References: Linear https://linear.app ## Never-skip checklist ok\"")" "$P")" = 0 ]'

# the cards and the templates say the same
D=$S/../templates
check "the designer card searches the library and names 1-2 reference apps before screens" 'grep -q "References:" "$D/specialists/designer.md" && grep -q "1-2 real apps" "$D/specialists/designer.md" && grep -q "design/" "$D/specialists/designer.md"'
check "the reviewer card reviews a screen side by side and writes the verdict file" 'grep -q "design/reviews/" "$D/specialists/reviewer.md" && grep -q "Side by side:" "$D/specialists/reviewer.md" && grep -q "Verdict: pass" "$D/specialists/reviewer.md"'
check "the new tracks: the hackathon look holds screen code until it is done, the software ui-spec asks for references, and both still pass track.sh check" '( d=$(mktemp -d); cp "$D/tracks/hackathon.md" "$d/TRACK.md"; o=$(sh "$S/screens.sh" gate "$d" "$d/web/index.html"); r=$?; sh "$S/track.sh" check "$d" >/dev/null 2>&1; c=$?; cp "$D/tracks/software.md" "$d/TRACK.md"; sh "$S/track.sh" check "$d" >/dev/null 2>&1; c2=$?; rm -rf "$d"; [ $r = 1 ] && printf "%s" "$o" | grep -q "design item look" && [ $c -le 1 ] && [ $c2 -le 1 ] && grep -q "^- \[ \] ui-spec .*References: section with links" "$D/tracks/software.md" )'
[ $fail = 0 ] && echo "screens: all passed" || { echo "screens: FAILED"; exit 1; }
