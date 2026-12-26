#!/bin/zsh
# Teaches in the browser engine, hands the skill to the Mac tool, runs it on real files, and compares every name.
set -e; cd "${0:A:h}/.."; I="$(swift build --show-bin-path)/instinct"; X=$(mktemp -d); trap 'command rm -rf "$X"' EXIT; export INSTINCT_HOME=$X/home NO_COLOR=1
node web/roundtrip.mjs "$X"
"$I" import $X/files.instinct > /dev/null; "$I" import $X/table.instinct > /dev/null
"$I" allow "From the browser" $X/in > /dev/null; "$I" run "From the browser" --yes < /dev/null > /dev/null
node -e 'const fs=require("fs"),x=process.argv[1],w=JSON.parse(fs.readFileSync(x+"/want.json"));let ok=0;for(const[n,o]of Object.entries(w)){if(fs.existsSync(x+"/in/"+(o??n)))ok++;else console.log("  ✗",n,o)}console.log(`  ${ok===Object.keys(w).length?"✓":"✗"} ${ok} of ${Object.keys(w).length} real files ended up exactly where the browser said`);process.exit(ok===Object.keys(w).length?0:1)' $X
