#!/bin/zsh
# Uses the command line tool end to end in a throwaway folder.
set -e; cd "${0:A:h}/.."
swift build --product instinct 2>&1 | grep -E "error:" && exit 1; I="$(swift build --show-bin-path)/instinct"
W=$(mktemp -d); export INSTINCT_HOME=$W/home NO_COLOR=1; trap 'command rm -rf "$W"' EXIT; mkdir $W/in
ok() { if eval "$2"; then print "  ✓ $1"; else print "  ✗ $1"; exit 1; fi }
for x in "a1:Acme:2026-01-05" "b2:Globex:2026-02-09" "c3:Initech:2025-11-30"; do f=(${(s.:.)x}); print "Invoice\nFrom: $f[2]\nDate: $f[3]" > $W/in/$f[1].txt; done; print "milk, eggs" > $W/in/list.txt
"$I" teach $W/in --by 'a1.txt=Bills/2026-01 Acme.txt' --by 'c3.txt=Bills/2025-11 Initech.txt' --name 'File bills' < /dev/null > $W/o; ok "learns from examples given as text" 'grep -q "Bills/2026-02 Globex.txt" $W/o'
ok "teaching changes nothing" '[[ -f $W/in/b2.txt ]]'
"$I" run 'file bills' --yes < /dev/null > $W/o; ok "runs" '[[ -f "$W/in/Bills/2026-02 Globex.txt" && -f $W/in/list.txt ]]'
"$I" undo > /dev/null; ok "undoes" '[[ -f $W/in/b2.txt && ! -d $W/in/Bills ]]'
"$I" fix 'File bills' 'b2.txt=' > $W/o; "$I" plan 'File bills' > $W/o2; ok "learns to leave one kind alone" 'grep -q "Except when" $W/o && ! grep -q Globex $W/o2 && grep -q Acme $W/o2'; "$I" rollback 'File bills' 1 > /dev/null
"$I" run 'file bills' --yes --skip b2.txt < /dev/null > /dev/null; ok "skips one just this once" '[[ -f $W/in/b2.txt && -f "$W/in/Bills/2026-01 Acme.txt" ]]'; "$I" undo > /dev/null
"$I" fix 'File bills' 'b2.txt=Partners/2026-02 Globex.txt' > /dev/null; "$I" plan 'File bills' > $W/o; ok "remembers a correction" 'grep -q "Partners/2026-02 Globex" $W/o && grep -q "Bills/2026-01 Acme" $W/o'
"$I" history 'File bills' > $W/o; ok "keeps versions" '[[ $(wc -l < $W/o) -eq 4 ]]'
"$I" export 'File bills' > $W/x.instinct; ok "exports without examples" '! grep -qE "Acme|Initech|$W" $W/x.instinct'
print 'Name,Qty,Price\nBolt,4,2.50\nNut,10,0.20\nCog,3,7.00' > $W/t.csv
( sleep 0.6; print 'Name,Qty,Price,Total\nBolt,4,2.50,10.00\nNut,10,0.20,\nCog,3,7.00,' > $W/t.csv; print ) | "$I" teach $W/t.csv --name 'Totals' > $W/o; "$I" run Totals --yes < /dev/null > $W/o2 || true
ok "learns from a table edited elsewhere" '[[ "$(<$W/t.csv)" == $'"'"'Name,Qty,Price,Total\nBolt,4,2.50,10.00\nNut,10,0.20,2.00\nCog,3,7.00,21.00'"'"' ]]'
"$I" run Totals --yes < /dev/null > $W/o; ok "running it again changes nothing" 'grep -q "Nothing to do" $W/o'
set +e; "$I" nonsense 2>/dev/null; ok "wrong usage exits with 2" '[[ '$?' -eq 2 ]]'
