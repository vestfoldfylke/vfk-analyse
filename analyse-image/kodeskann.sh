#!/usr/bin/env bash
# Statisk kodeanalyse med opengrep, i to runder som slås sammen til én JSON:
#
#   1. Hele kildetreet med det offentlige regelsettet og de egne reglene.
#   2. @code-blokkene i .razor og .cshtml, trukket ut som C# av razor-til-cs.py,
#      med C#-reglene. Opengrep leser ikke Razor, så uten denne runden ville
#      koden i Blazor-komponentene ikke blitt skannet.
#
# Treff fra runde 2 får stien til den opprinnelige .razor-fila, med samme
# linjenummer, og er merket med extra.fra_razor = true.
#
# Bruk: kodeskann.sh <kilde> <resultat.json> <logg>
# Miljø: SEMGREP_RULES_DIR, VFK_DIR, og EXCLUDE_DIRS / EXCLUDE_FILES
#        (mellomromsdelte lister, kan være tomme).
#
# Avslutter med 0 når runde 1 ga gyldig JSON. Feiler runde 2, står det i
# resultatet som razor_status, og skann.sh tar det med i sammendraget.

set -uo pipefail

SRC=$1
OUT=$2
LOG=$3
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

EXCL=()
for d in ${EXCLUDE_DIRS:-}; do EXCL+=("--exclude=$d"); done
for f in ${EXCLUDE_FILES:-}; do EXCL+=("--exclude=$f"); done

# --timeout gjelder per regel per fil. Standard er 5 sekunder, som er for lite
# for store filer; da hoppes regelen stille over for den fila.
FLAGG=(--json --no-git-ignore --timeout 120 --exclude-minified-files)

echo "--- runde 1: kildetreet ---" >> "$LOG"
opengrep scan \
    --config "$SEMGREP_RULES_DIR" \
    --config "$VFK_DIR/regler" \
    "${EXCL[@]}" "${FLAGG[@]}" \
    --output "$TMP/kilde.json" \
    "$SRC" >> "$LOG" 2>&1

if ! jq -e .results "$TMP/kilde.json" >/dev/null 2>&1; then
    echo "FEIL: opengrep ga ingen gyldig JSON i runde 1." >> "$LOG"
    exit 1
fi

echo "--- runde 2: @code i .razor og .cshtml ---" >> "$LOG"
RAZOR_STATUS="ingen razor-filer"
# shellcheck disable=SC2086
python3 -I "$VFK_DIR/razor-til-cs.py" "$SRC" "$TMP/razor" ${EXCLUDE_DIRS:-} >> "$LOG" 2>&1
if [ -d "$TMP/razor" ]; then
    opengrep scan \
        --config "$SEMGREP_RULES_DIR/csharp" \
        --config "$VFK_DIR/regler/vfk-csharp.yaml" \
        "${FLAGG[@]}" \
        --output "$TMP/razor.json" \
        "$TMP/razor" >> "$LOG" 2>&1
    if jq -e .results "$TMP/razor.json" >/dev/null 2>&1; then
        RAZOR_STATUS="OK"
    else
        RAZOR_STATUS="FEILET"
        echo "FEIL: opengrep ga ingen gyldig JSON i runde 2." >> "$LOG"
    fi
fi

if [ "$RAZOR_STATUS" != "OK" ]; then
    echo '{"results":[],"errors":[],"paths":{"scanned":[]}}' > "$TMP/razor.json"
fi

# Stiene i runde 2 skrives om fra <tmp>/razor/X.razor.cs til <kilde>/X.razor.
jq -s --arg tmp "$TMP/razor/" --arg src "${SRC%/}/" --arg status "$RAZOR_STATUS" '
  def fix: if type == "string" and startswith($tmp)
           then $src + (ltrimstr($tmp) | sub("\\.cs$"; ""))
           else . end;
  {
    version: .[0].version,
    results: (.[0].results + (.[1].results | map(.path |= fix | .extra.fra_razor = true))),
    errors:  (.[0].errors + (.[1].errors | map(.path |= fix
               | .message |= (if type == "string" then gsub($tmp; $src) else . end)))),
    paths:   {scanned: .[0].paths.scanned, razor_code: (.[1].paths.scanned | map(fix))},
    razor_status: $status
  }' "$TMP/kilde.json" "$TMP/razor.json" > "$OUT"
