#!/bin/bash
set -euo pipefail
docs=$(cd "$(dirname "$0")" && pwd)
operator=${1:?Pass the path to an Operator checkout with npm ci installed}
out=${2:-"$docs"}
work=$(mktemp -d "${TMPDIR:-/tmp}/bunker-guide.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
ln -s "$docs" "$work/Docs"
for file in guide.json trainer.json beam.gif; do
  ln -s "$docs/$file" "$work/$file"
done
node "$operator/bin/operator.cjs" --project "$work" --out "$work/output" --verify
# Chromium emits one page object per sheet. Catch spilled captions before publishing.
node - "$work/output/BUNKER.pdf" "$docs/guide.json" <<'JS'
const fs = require('node:fs')
const pdf = fs.readFileSync(process.argv[2], 'latin1')
const expected = JSON.parse(fs.readFileSync(process.argv[3])).tags.length + 2
const pages = pdf.match(/\/Type\s*\/Page\b/g)?.length ?? 0
if (pages !== expected) throw Error(`Expected ${expected} pages, got ${pages}`)
JS
mkdir -p "$out"
cp "$work/output/BUNKER."{pdf,html} "$out/"
