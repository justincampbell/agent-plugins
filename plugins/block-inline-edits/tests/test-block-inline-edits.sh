#!/usr/bin/env bash
# Tests for block-inline-edits.sh hook

set -uo pipefail

HOOK="$(dirname "$0")/../hooks/block-inline-edits.sh"
PASS=0
FAIL=0

run_hook() {
  echo "{\"tool_input\":{\"command\":$(printf '%s' "$1" | jq -Rs .)}}" | bash "$HOOK"
}

assert_block() {
  local desc="$1" command="$2" output
  output=$(run_hook "$command")
  if echo "$output" | grep -q '"block"'; then
    echo "PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (expected block, got: '$output')"; FAIL=$((FAIL + 1))
  fi
}

assert_allow() {
  local desc="$1" command="$2" output
  output=$(run_hook "$command")
  if [[ -z "$output" ]]; then
    echo "PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (expected allow/empty, got: '$output')"; FAIL=$((FAIL + 1))
  fi
}

echo "=== block-inline-edits.sh tests ==="
echo
echo "--- Python: should block (real patterns seen in past sessions)"

assert_block "heredoc read/replace/write" \
"python3 - <<'EOF'
p='CLAUDE.md'; s=open(p).read()
s=s.replace('old', 'new')
open(p,'w').write(s)
EOF"

assert_block "heredoc chained after sed" \
"cd tools && sed -i '' 's|x|y|' CLAUDE.md && python3 - <<'EOF'
p='CLAUDE.md'; s=open(p).read()
open(p,'w').write(s.replace('a','b'))
EOF"

assert_block "python -c with open write" \
  "python3 -c \"s=open('a.md').read(); open('a.md','w').write(s.replace('x','y'))\""

assert_block "python -c with mode= kwarg" \
  "python3 -c \"open('a.md', mode='w').write('hi')\""

assert_block "python -c append mode" \
  "python3 -c \"open('log.txt','a').write('line')\""

assert_block "python -c r+ mode" \
  "python3 -c \"f=open('a.md','r+'); f.write('x')\""

assert_block "python -c binary write" \
  "python3 -c \"open('a.bin','wb').write(b'x')\""

assert_block "pathlib write_text" \
  "python3 -c \"from pathlib import Path; p=Path('a.md'); p.write_text(p.read_text().replace('x','y'))\""

assert_block "heredoc without dash" \
"python3 <<'PY'
import re
s=open('f.py').read()
s=re.sub(r'foo','bar',s)
open('f.py','w').write(s)
PY"

assert_block "bare python (no version)" \
  "python -c \"open('a','w').write('x')\""

assert_block "python -uc flag combo" \
  "python3 -uc \"open('a','w').write('x')\""

assert_block "os.replace atomic rename" \
  "python3 -c \"import os; open('a.tmp','w').write('x'); os.replace('a.tmp','a')\""

echo
echo "--- Python: should allow"

assert_allow "read-only json parsing" \
  "curl -s https://example.com/api | python3 -c 'import json,sys; [print(e[\"title\"]) for e in json.load(sys.stdin)]'"

assert_allow "read-only heredoc analysis" \
"python3 - <<'EOF'
import re
s=open('3D/Objects/object_4.model').read()
print(len(re.findall(r'<vertex', s)))
EOF"

assert_allow "read-only binary open" \
  "python3 -c \"import re;d=open('x.pdf','rb').read();print(len(d))\""

assert_allow "explicit read mode" \
  "python3 -c \"print(open('a.md','r').read())\""

assert_allow "sys.stdout.write" \
  "python3 -c \"import sys; sys.stdout.write('hi')\""

assert_allow "running a script file" \
  "python3 scripts/migrate.py --write output.txt"

assert_allow "python -m http.server" \
  "./script/build && python3 -m http.server -d dist 8000"

assert_allow "python arithmetic" \
  "python3 -c \"print(f'{120/60:.0f} min')\""

assert_allow "python --version" \
  "python3 --version"

assert_allow "unrelated command" \
  "ls -la"

assert_allow "ipython not matched as python" \
  "ipython -c \"open('a','w').write('x')\""

echo
echo "--- Perl: should block (real patterns seen in past sessions)"

assert_block "perl -0pi -e (most common)" \
  "perl -0pi -e 's/foo\\n  bar/baz/' app/models/user.rb"

assert_block "perl -pi -e" \
  "perl -pi -e 's/old/new/g' config/routes.rb"

assert_block "perl -i -pe" \
  "perl -i -pe 's/old/new/' file.txt"

assert_block "perl -i.bak with extension" \
  "perl -i.bak -pe 's/old/new/' file.txt"

assert_block "perl -ni -e (line deletion)" \
  "perl -ni -e 'print unless /TODO/' notes.md"

assert_block "perl -0777 -pi -e split flags" \
  "perl -0777 -pi -e 's/a/b/s' file.rb"

assert_block "perl -lpi -e" \
  "perl -lpi -e 's/a/b/' file"

assert_block "perl -i after the script" \
  "perl -pe 's/a/b/' -i file.txt"

assert_block "perl -pi chained after cd" \
  "cd ~/Code/foo && perl -pi -e 's/a/b/' lib/x.rb && bundle exec rspec"

assert_block "perl -i where the regex itself mentions -i" \
  "perl -pi -e 's/-i //' Makefile"

assert_block "perl -e with 3-arg write open" \
  "perl -e 'open(my \$fh, \">\", \"out.txt\") or die; print \$fh \"x\"; close \$fh'"

assert_block "perl -e with 2-arg append open" \
  "perl -e 'open(FH, \">>log.txt\"); print FH \"x\"'"

assert_block "perl -e read-write open" \
  "perl -e 'open(my \$fh, \"+<\", \"f\"); print \$fh \"x\"'"

assert_block "perl heredoc with write open" \
"perl - <<'EOF'
open(my \$fh, '>', 'f.txt') or die;
print \$fh \"hi\";
EOF"

assert_block "perl heredoc without dash" \
"perl <<'EOF'
open(my \$fh, '>', 'f.txt') or die;
EOF"

assert_block "Path::Tiny spew" \
  "perl -MPath::Tiny -e 'path(\"f\")->spew(\"x\")'"

assert_block "Path::Tiny edit_lines" \
  "perl -MPath::Tiny -e 'path(\"f\")->edit_lines(sub { s/a/b/ })'"

assert_block "perl rename" \
  "perl -e 'rename(\"a.tmp\",\"a\")'"

assert_block "File::Copy" \
  "perl -MFile::Copy -e 'copy(\"a\",\"b\")'"

echo
echo "--- Perl: should allow"

assert_allow "perl as sleep" \
  "perl -e 'select(undef,undef,undef,0.25)'"

assert_allow "perl -0pe filter to stdout" \
  "perl -0pe 's/^.*?(\\{)/\$1/s' response.json"

assert_allow "perl -ne filter in a pipeline" \
  "cat log.txt | perl -ne 'print if /ERROR/'"

assert_allow "perl -pe filter whose regex mentions -i" \
  "perl -pe 's/-i /-x /' Makefile"

assert_allow "perl -M module with lowercase i in name" \
  "perl -MList::Util=sum -e 'print sum(1,2,3)'"

assert_allow "perl -MTime::HiRes" \
  "perl -MTime::HiRes=time -e 'print time'"

assert_allow "perl -e read-only open" \
  "perl -e 'open(my \$fh, \"<\", \"f\") or die; print while <\$fh>'"

assert_allow "perl -I include path (uppercase)" \
  "perl -Ilib -e 'use Foo; print Foo->VERSION'"

assert_allow "running a perl script file" \
  "perl scripts/report.pl --output out.txt"

assert_allow "perl -v" \
  "perl -v"

assert_allow "perldoc not matched as perl" \
  "perldoc -i perlre"

assert_allow "perl heredoc read-only" \
"perl - <<'EOF'
open(my \$fh, '<', 'f.txt') or die;
print scalar(() = <\$fh>);
EOF"

echo
echo "--- Results: $PASS passed, $FAIL failed ---"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
