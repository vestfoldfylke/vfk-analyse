#!/usr/bin/env bash
# Kjører alle skanninger mot /src og skriver resultater til /out.
#
# /src  monteres skrivebeskyttet — koden som vurderes
# /out  monteres skrivbar       — der rapportene havner
#
# Viktigste prinsipp: et verktøy som ikke kjørte skal ALDRI rapporteres som
# «0 treff». Fravær av resultat og fravær av funn er to helt ulike ting, og
# forveksles de, blir rapporten farlig.

set -uo pipefail

# SKANN_SRC/SKANN_OUT brukes bare av selvtesten i bygget (se Dockerfile).
SRC="${SKANN_SRC:-/src}"
OUT="${SKANN_OUT:-/out}"
# Norsk tid i sammendraget. Containeren går ellers i UTC, og da så en jobb
# startet 10:01 ut som om den ble skannet 09:01.
export TZ="${TZ:-Europe/Oslo}"
TS="$(date +%Y-%m-%d_%H%M%S)"
LOG="$OUT/skann-logg.txt"

# Kataloger som ikke er en del av applikasjonen: IDE-artefakter, byggeutdata og
# nedlastede avhengigheter. Disse utelates fra opengrep og betterleaks. To grunner:
# de gir stoy (kopier av konfigurasjon i bin/, IDE-caches i .vs/), og filer der
# kan vaere uleselige gjennom bind-mounten og ta ned hele skanningen.
EXCLUDE_DIRS=".vs .vscode .idea bin obj node_modules .venv venv dist build target packages vendor __pycache__ analyse-ut"

# Tidligere analyseresultater utelates ogsaa. De inneholder utdrag av koden og
# monstre som ligner hemmeligheter, og ville blitt rapportert om igjen.
EXCLUDE_FILES="gitleaks.json gitleaks-report.json betterleaks.json opengrep.json semgrep.json trivy.json osv.json skann-logg.txt skann-sammendrag.txt"

# Trivy og osv-scanner har en SNEVRERE liste, og det er viktig: de leter etter
# avhengigheter, og de ligger nettopp i katalogene over. .NET legger
# project.assets.json i obj/, Node har package-lock.json ved siden av
# node_modules. Ekskluderer man dem her, finner verktøyene ingenting og
# rapporterer "0 saarbarheter" - et falskt negativt. Kun IDE-cacher utelates.
TRIVY_EXCLUDE_DIRS=".vs .vscode .idea __pycache__"

if [ ! -d "$SRC" ]; then
    echo "FEIL: /src er ikke montert. Se README for riktig docker run-kommando." >&2
    exit 2
fi
if [ ! -w "$OUT" ]; then
    echo "FEIL: /out er ikke montert eller ikke skrivbar. Se README." >&2
    exit 2
fi

: > "$LOG"
log() { echo "$*" | tee -a "$LOG"; }

log "=== Kodeskanning startet $TS ==="
log "Kilde: $SRC"

# Deterministisk hash av innholdet som faktisk skannes. Git-commit er den
# primaere sporbarheten, men den finnes ikke for en zip eller en loes mappe.
# Denne hashen identifiserer innsendingen uansett, og lar en senere kontrollere
# at det som driftsettes er det samme som ble vurdert.
# LC_ALL=C gir stabil sortering uavhengig av locale. .git utelates fordi
# git-metadata endrer seg uten at innholdet gjoer det.
CONTENT_HASH=$(cd "$SRC" && find . -type f -not -path './.git/*' -print0 \
    | LC_ALL=C sort -z \
    | xargs -0 sha256sum 2>/dev/null \
    | LC_ALL=C sort \
    | sha256sum | cut -d' ' -f1)
FILE_COUNT=$(cd "$SRC" && find . -type f -not -path './.git/*' | wc -l)
log "Innholdshash (SHA-256): $CONTENT_HASH"
log "Antall filer: $FILE_COUNT"
log ""

# Status per verktøy: OK <n> | FEILET <årsak> | HOPPET_OVER <årsak>
BETTERLEAKS_STATUS="IKKE_KJØRT"
OPENGREP_STATUS="IKKE_KJØRT"
TRIVY_STATUS="IKKE_KJØRT"
OSV_STATUS="IKKE_KJØRT"
GIT_MODE="ingen"
GIT_GREN=""
GIT_SISTE=""
GIT_ARBEIDSKOPI=""
GIT_MERKNAD=""

# ------------------------------------------------------ renset git-katalog --
# .git/config kommer fra den som sendte inn koden. core.fsmonitor, textconv og
# clean-filtre der kjører kommandoer så snart git sammenligner filer, også her
# i containeren (testet: git diff, git ls-files og git log -p). Derfor kjøres
# alle git-kommandoer under mot en git-katalog i /tmp med vår egen
# konfigurasjon og lenker til objektene og refs i originalen.
GIT_RENSET=/tmp/renset-git
lag_renset_gitdir() {
    local E N K V
    rm -rf "$GIT_RENSET"
    mkdir -p "$GIT_RENSET/info"
    for E in "$SRC/.git"/*; do
        N="$(basename "$E")"
        case "$N" in
            config|config.worktree|hooks|info) ;;
            # git reads a symlinked HEAD as an old-style symref, so copy it.
            HEAD) cp "$E" "$GIT_RENSET/HEAD" ;;
            *) ln -s "$E" "$GIT_RENSET/$N" ;;
        esac
    done
    if [ -f "$SRC/.git/info/exclude" ]; then
        ln -s "$SRC/.git/info/exclude" "$GIT_RENSET/info/exclude"
    fi

    # --file does not follow include.path, so reading the file runs nothing.
    printf '[core]\n\trepositoryformatversion = %s\n\tbare = false\n' \
        "$(git config --file "$SRC/.git/config" --get core.repositoryformatversion 2>/dev/null || echo 0)" \
        > "$GIT_RENSET/config"
    # extensions (objectformat=sha256, refstorage) are needed to read the repo.
    git config --file "$SRC/.git/config" --get-regexp '^extensions\.' 2>/dev/null \
        | while read -r K V; do git config --file "$GIT_RENSET/config" "$K" "$V"; done
}
g() {
    GIT_DIR="$GIT_RENSET" GIT_WORK_TREE="$SRC" git -c core.fsmonitor=false "$@"
}

# Innstillinger i den innsendte konfigurasjonen som kan kjøre kommandoer. De
# er ikke brukt her, men de er et funn: noen har lagt dem i et repo som
# sendes til vurdering, eller de kjører på utviklerens maskin.
if [ -f "$SRC/.git/config" ]; then
    FARLIG="$(git config --file "$SRC/.git/config" --name-only --list 2>/dev/null \
        | grep -iE '^(core\.(fsmonitor|hookspath|pager|editor|sshcommand|askpass|gitproxy)|(diff|merge|filter)\..*\.(command|textconv|clean|smudge|process|driver)|diff\.external|include\.|includeif\.|alias\.)' \
        | sort -u | tr '\n' ' ')"
    if [ -n "$FARLIG" ]; then
        GIT_MERKNAD="Innsendt .git/config har innstillinger som kan kjøre kommandoer: $FARLIG(ikke brukt i skanningen)"
    fi
fi
if [ -f "$SRC/.git" ]; then
    GIT_MERKNAD=".git er en fil som peker til en annen mappe (worktree eller submodul). Historikken følger ikke med og skannes ikke."
fi

# ------------------------------------------------------------- betterleaks --
log "--- betterleaks: hemmeligheter ---"

# Avgjør om git-historikk faktisk KAN skannes. At .git finnes er ikke nok:
# mappa kan være ufullstendig, og da skanner verktøyet null bytes og melder
# «no leaks found» — et falskt negativt som ser ut som et godkjentstempel.
GIT_USABLE=0
if [ -d "$SRC/.git" ]; then
    lag_renset_gitdir
    GIT_ERR="$(g rev-parse --git-dir 2>&1 >/dev/null)" && GIT_OK=1 || GIT_OK=0
    if [ "$GIT_OK" -eq 1 ]; then
        GIT_USABLE=1
        GIT_MODE="historikk"
        COMMITS="$(g rev-list --count --all 2>/dev/null || echo "?")"
        log "(gyldig git-repo, $COMMITS commits - skanner historikken og arbeidskopien)"
        # Siste commit hentes her, fordi Claude Code på den delte VM-en ikke kan
        # kjøre git mot koden. Rapporten skal ha commit, dato og forfatter.
        GIT_GREN="$(g symbolic-ref --short -q HEAD 2>/dev/null || echo "(løs HEAD)")"
        GIT_SISTE="$(g log -1 --date=format-local:'%Y-%m-%d %H:%M' \
            --format='  Commit:    %H%n  Dato:      %cd%n  Forfatter: %an%n  Melding:   %s' 2>/dev/null)"
        # Code cloned on Windows has CRLF on disk and LF in git (core.autocrlf).
        # Without that setting here, every text file looks modified. The second
        # count normalizes line endings, so the report can tell the two apart.
        # git diff compares content; git status trusts a size change alone.
        # fileMode=false: unzipping can change the executable bit.
        # --no-optional-locks: /src is read-only. stderr hides CRLF warnings.
        ENDRET_RAA=$(g -c core.fileMode=false --no-optional-locks \
            diff HEAD --name-only --no-ext-diff --no-textconv 2>/dev/null | wc -l)
        ENDRET_INNHOLD=$(g -c core.autocrlf=true -c core.fileMode=false \
            --no-optional-locks diff HEAD --name-only --no-ext-diff --no-textconv 2>/dev/null | wc -l)
        USPORET=$(g --no-optional-locks ls-files --others --exclude-standard \
            2>/dev/null | wc -l)
        if [ "$ENDRET_RAA" -eq 0 ]; then
            GIT_ARBEIDSKOPI="lik siste commit"
        elif [ "$ENDRET_INNHOLD" -eq 0 ]; then
            GIT_ARBEIDSKOPI="lik siste commit (bare linjeskift skiller i $ENDRET_RAA filer: CRLF på disk, LF i git)"
        else
            GIT_ARBEIDSKOPI="$ENDRET_INNHOLD filer har endret innhold mot siste commit"
        fi
        [ "$USPORET" -gt 0 ] && GIT_ARBEIDSKOPI="$GIT_ARBEIDSKOPI; $USPORET filer er ikke i git"
        log "Arbeidskopi: $GIT_ARBEIDSKOPI"
    else
        case "$GIT_ERR" in
            *"dubious ownership"*|*"safe.directory"*)
                GIT_MODE="git blokkert av eierskapssjekk"
                log "FEIL: git nektet aa lese repoet (dubious ownership)."
                log "      Dette er et problem i ANALYSEMILJOET, ikke i koden."
                log "      Imaget skal ha safe.directory satt - bygg det paa nytt"
                log "      hvis dette er et gammelt image."
                ;;
            *)
                GIT_MODE="ufullstendig .git"
                log "ADVARSEL: .git finnes, men git kan ikke lese den som et repo."
                log "          Git sa: $GIT_ERR"
                ;;
        esac
        log "          Historikken skannes IKKE. Hemmeligheter som er fjernet i en"
        log "          senere commit vil ikke bli oppdaget. Skal med i rapporten."
    fi
else
    GIT_MODE="ingen .git"
    log "(ingen .git - skanner kun filer paa disk)"
fi
if [ -n "$GIT_MERKNAD" ]; then
    log "MERK: $GIT_MERKNAD"
fi

# To runder: historikken (git log, også filer som er slettet senere) og
# arbeidskopien (alle filer på disk, også de som ikke er committet, som .env og
# appsettings.Development.json). Git-runden alene ser ikke filer utenfor git.
# Betterleaks leser ikke git-konfigurasjonen i repoet, og validerer ikke treff
# mot nettet uten --validation.
BL_FLAGG=(--config /opt/betterleaks.toml --report-format json --exit-code 0
          --no-banner --no-color --log-level warn)
BL_OK=1
echo '[]' > /tmp/bl-historikk.json
if [ "$GIT_USABLE" -eq 1 ]; then
    betterleaks git "$SRC" "${BL_FLAGG[@]}" --report-path /tmp/bl-historikk.json 2>&1 \
        | tee -a "$LOG" || true
    jq -e 'type == "array"' /tmp/bl-historikk.json >/dev/null 2>&1 || BL_OK=0
fi
( cd "$SRC" && betterleaks dir . "${BL_FLAGG[@]}" --report-path /tmp/bl-arbeidskopi.json ) 2>&1 \
    | tee -a "$LOG" || true
jq -e 'type == "array"' /tmp/bl-arbeidskopi.json >/dev/null 2>&1 || BL_OK=0

if [ "$BL_OK" -eq 1 ]; then
    # A secret that is still in a committed file is found in both rounds. Keep
    # the history hit (it has commit, date and author) and drop the copy.
    jq -s '
        (.[0] | map(. + {Kilde: "historikk"})) as $h
        | ($h | map([.File, .RuleID, .Secret])) as $kjent
        | $h + (.[1]
            | map(.File |= sub("^(\\./)+"; ""))
            | map(select([.File, .RuleID, .Secret] as $k | any($kjent[]; . == $k) | not))
            | map(. + {Kilde: "arbeidskopi"}))
    ' /tmp/bl-historikk.json /tmp/bl-arbeidskopi.json > "$OUT/betterleaks.json"
    N=$(jq 'length' "$OUT/betterleaks.json")
    NH=$(jq '[.[] | select(.Kilde == "historikk")] | length' "$OUT/betterleaks.json")
    NA=$(jq '[.[] | select(.Kilde == "arbeidskopi")] | length' "$OUT/betterleaks.json")
    if [ "$GIT_USABLE" -eq 1 ]; then
        BETTERLEAKS_STATUS="OK $N ($NH i historikken, $NA bare i arbeidskopien)"
    else
        BETTERLEAKS_STATUS="OK $N (bare filene på disk)"
    fi
    log "Treff: $N (historikk: $NH, bare i arbeidskopien: $NA)"
else
    BETTERLEAKS_STATUS="FEILET (ingen gyldig rapportfil)"
    log "FEIL: betterleaks produserte ingen gyldig JSON-rapport."
fi
rm -f /tmp/bl-historikk.json /tmp/bl-arbeidskopi.json
log ""

# ---------------------------------------------------------------- opengrep --
log "--- opengrep: statisk analyse ---"
# kodeskann kjører to runder (kildetreet, og @code i .razor/.cshtml) og slår
# dem sammen. Full utskrift fra opengrep går til en egen fil; loggen får slutten.
export EXCLUDE_DIRS EXCLUDE_FILES
kodeskann "$SRC" "$OUT/opengrep.json" /tmp/opengrep.log
tail -20 /tmp/opengrep.log | tee -a "$LOG"

if [ -f "$OUT/opengrep.json" ] && jq -e .results "$OUT/opengrep.json" >/dev/null 2>&1; then
    N=$(jq '.results | length' "$OUT/opengrep.json")
    SCANNED=$(jq '.paths.scanned | length' "$OUT/opengrep.json")
    ERRS=$(jq '.errors | length' "$OUT/opengrep.json")
    ERRFILES=$(jq '[.errors[].path // empty] | unique | length' "$OUT/opengrep.json")
    RAZOR=$(jq '.paths.razor_code | length' "$OUT/opengrep.json")
    RAZOR_STATUS=$(jq -r '.razor_status' "$OUT/opengrep.json")
    EGNE=$(jq '[.results[] | select(.check_id | split(".") | last | startswith("vfk-"))] | length' "$OUT/opengrep.json")
    if [ "$SCANNED" = "0" ]; then
        OPENGREP_STATUS="FEILET (0 filer skannet)"
        log "FEIL: opengrep skannet 0 filer. Resultatet kan ikke tolkes som «ingen funn»."
    else
        OPENGREP_STATUS="OK $N ($SCANNED filer, $ERRS feil i $ERRFILES filer; @code fra $RAZOR razor-filer: $RAZOR_STATUS)"
        log "Treff: $N, av dem $EGNE fra egne regler (filer skannet: $SCANNED, feil: $ERRS i $ERRFILES filer)"
        log "@code fra .razor/.cshtml: $RAZOR filer ($RAZOR_STATUS)"
    fi
else
    OPENGREP_STATUS="FEILET (ingen gyldig rapportfil)"
    log "FEIL: opengrep produserte ingen gyldig JSON-rapport. Se loggen over."
fi
log ""

# ------------------------------------------------------ .NET-analysatorer --
# Roslyn-analysatorene i .NET SDK forstår både C# og Razor, men krever at koden
# bygges, og det gjøres aldri her. Vi kan likevel se om prosjektet har slått på
# sikkerhetsreglene, slik at utvikleren får dem i sitt eget bygg. Mangler det i
# et web-prosjekt, er det et funn skillen tar med.
DOTNET_LINJER=""
ANALYSATOR='<(AnalysisModeSecurity|AnalysisMode)>[[:space:]]*All[[:space:]]*<|<(AnalysisLevelSecurity|AnalysisLevel)>[^<]*-all[[:space:]]*<'
PRUNE=(-name .git)
for d in $EXCLUDE_DIRS; do PRUNE+=(-o -name "$d"); done
while IFS= read -r -d '' P; do
    REL="${P#"$SRC"/}"
    TYPE="bibliotek"
    if grep -qiE 'Sdk="Microsoft\.NET\.Sdk\.(Web|Razor|BlazorWebAssembly)"' "$P"; then
        TYPE="web"
    fi
    if grep -qiE '<IsTestProject>[[:space:]]*true|Microsoft\.NET\.Test\.Sdk' "$P"; then
        TYPE="test"
    fi

    STATUS="MANGLER"
    if grep -qE "$ANALYSATOR" "$P"; then
        STATUS="satt i prosjektfila"
    else
        # Directory.Build.props i samme mappe eller en mappe over gjelder også.
        D="$(dirname "$P")"
        while :; do
            if [ -f "$D/Directory.Build.props" ] && grep -qE "$ANALYSATOR" "$D/Directory.Build.props"; then
                STATUS="satt i ${D#"$SRC"}/Directory.Build.props"
                break
            fi
            if [ "$D" = "$SRC" ] || [ "$D" = "/" ]; then
                break
            fi

            D="$(dirname "$D")"
        done
    fi
    DOTNET_LINJER="${DOTNET_LINJER}  $(printf '%-50s %-9s %s' "$REL" "$TYPE" "$STATUS")
"
done < <(find "$SRC" \( "${PRUNE[@]}" \) -prune -o -name '*.csproj' -print0 2>/dev/null | sort -z)

if [ -n "$DOTNET_LINJER" ]; then
    log "--- .NET: sikkerhetsanalysatorer (AnalysisModeSecurity) ---"
    log "$DOTNET_LINJER"
fi

# ------------------------------------------------------------------- trivy --
log "--- trivy: avhengigheter, konfigurasjon, hemmeligheter, lisenser ---"
# --include-dev-deps: en pakke kan staa som devDependency og likevel kjore i
# produksjon (typisk et JS-bibliotek som kopieres til vendor/ ved bygg).
# Uten flagget hopper trivy over den og rapporterer 0 saarbarheter - et
# falskt negativt. Bedre med noen ekstra treff fra byggeverktoy enn aa
# overse et bibliotek som faktisk kjorer hos brukerne.
TRIVY_SKIP=""
for d in $TRIVY_EXCLUDE_DIRS; do TRIVY_SKIP="$TRIVY_SKIP --skip-dirs=**/$d"; done

# shellcheck disable=SC2086
trivy fs \
    --cache-dir "$TRIVY_CACHE_DIR" \
    $TRIVY_SKIP \
    --skip-db-update --skip-java-db-update --skip-check-update \
    --include-dev-deps \
    --scanners vuln,misconfig,secret,license \
    --format json --output "$OUT/trivy.json" \
    "$SRC" 2>&1 | tail -20 | tee -a "$LOG"

if [ -f "$OUT/trivy.json" ] && jq -e . "$OUT/trivy.json" >/dev/null 2>&1; then
    VULN=$(jq '[.Results[]?.Vulnerabilities // [] | length] | add // 0' "$OUT/trivy.json")
    SEC=$(jq '[.Results[]?.Secrets // [] | length] | add // 0' "$OUT/trivy.json")
    MISCONF=$(jq '[.Results[]?.Misconfigurations // [] | length] | add // 0' "$OUT/trivy.json")
    TARGETS=$(jq '.Results | length' "$OUT/trivy.json" 2>/dev/null || echo 0)
    TRIVY_STATUS="OK $VULN sårbarheter, $MISCONF konfigurasjonsfunn, $SEC hemmeligheter ($TARGETS mål)"
    log "Sårbarheter: $VULN   Konfigurasjon: $MISCONF   Hemmeligheter: $SEC   Analyserte mål: $TARGETS"
    if [ "$TARGETS" = "0" ]; then
        log "MERK: trivy fant ingen kjente manifestfiler å analysere. Det betyr ikke at"
        log "      appen er uten avhengigheter — sjekk om teknologien støttes."
    fi
else
    TRIVY_STATUS="FEILET (ingen gyldig rapportfil)"
    log "FEIL: trivy produserte ingen gyldig JSON-rapport."
fi
log ""

# ------------------------------------------------------------- osv-scanner --
log "--- osv-scanner: avhengigheter, også .csproj uten lockfil ---"
# Trivy ser bare NuGet-pakker i packages.lock.json eller obj/ etter et bygg.
# De fleste .NET-prosjekter har ingen av delene i en innsending, og da melder
# trivy 0 sårbarheter. osv-scanner leser PackageReference i .csproj (bare
# direkte avhengigheter; de transitive krever et bygg eller nett).
#   --offline          bare databasene i imaget, ingen oppslag
#   --no-resolve       ingen oppslag mot deps.dev for transitive avhengigheter
#   --no-call-analysis kallanalyse for Rust kjører byggeskript fra koden
OSV_SKIP=()
for d in $TRIVY_EXCLUDE_DIRS .git; do OSV_SKIP+=(--x-exclude "$d"); done
OSV_RC=0
osv-scanner scan source -r --offline --no-resolve --no-call-analysis=all \
    "${OSV_SKIP[@]}" --format json --output "$OUT/osv.json" "$SRC" \
    > /tmp/osv.log 2>&1 || OSV_RC=$?
tail -5 /tmp/osv.log | tee -a "$LOG"

# 0 = ingen sårbarheter, 1 = sårbarheter funnet, 128 = ingen pakkefiler.
OSV_BARE=""
if [ "$OSV_RC" -eq 128 ] && grep -q 'No package sources found' /tmp/osv.log; then
    echo '{"results":[]}' > "$OUT/osv.json"
    OSV_STATUS="OK 0 sårbarheter (ingen pakkefiler funnet)"
    log "Ingen pakkefiler funnet."
elif [ "$OSV_RC" -le 1 ] && jq -e '.results' "$OUT/osv.json" >/dev/null 2>&1; then
    # groups slår sammen samme sårbarhet med flere id-er (GHSA og CVE).
    OVULN=$(jq '[.results[]?.packages[]? | (.groups // []) | length] | add // 0' "$OUT/osv.json")
    OPKG=$(jq '[.results[]?.packages[]? | select((.vulnerabilities // []) | length > 0)] | length' "$OUT/osv.json")
    # The JSON lists only files with vulnerabilities. The log has every file
    # read, so a clean .csproj can be told apart from one that was not read.
    OKILDER=$(grep -cE '^Scanned .* and found [0-9]+ package' /tmp/osv.log || true)
    OLEST=$(grep -oE 'and found [0-9]+ package' /tmp/osv.log | awk '{s += $3} END {print s + 0}')
    OSV_STATUS="OK $OVULN sårbarheter i $OPKG pakker ($OLEST pakker lest fra $OKILDER pakkefiler)"
    log "Sårbarheter: $OVULN   Pakker med sårbarheter: $OPKG   Pakker lest: $OLEST fra $OKILDER pakkefiler"

    # The point of running both: list the packages only osv-scanner flagged, so
    # the review does not have to compare two large files itself.
    if [ -f "$OUT/trivy.json" ]; then
        OSV_BARE="$(jq -rn --arg src "$SRC/" --slurpfile t "$OUT/trivy.json" --slurpfile o "$OUT/osv.json" '
            ([$t[0].Results[]?.Vulnerabilities[]? | (.PkgName + "@" + .InstalledVersion) | ascii_downcase] | unique) as $tp
            | [$o[0].results[]? | .source.path as $f | .packages[]?
                | select((.vulnerabilities // []) | length > 0)
                | {k: ((.package.name + "@" + .package.version) | ascii_downcase),
                   v: "\(.package.ecosystem) \(.package.name) \(.package.version) (\((.groups // []) | length) sårbarheter) i \($f | ltrimstr($src))"}
                | select(.k as $k | $tp | index($k) | not) | .v]
            | unique | .[]')"
    fi
    log "Pakker med sårbarheter bare funnet av osv-scanner: $(printf '%s' "$OSV_BARE" | grep -c . || true)"
    if [ -n "$OSV_BARE" ]; then
        printf '%s\n' "$OSV_BARE" | head -30 | sed 's/^/  /' | tee -a "$LOG"
    fi
else
    OSV_STATUS="FEILET (kode $OSV_RC, se skann-logg.txt)"
    log "FEIL: osv-scanner avsluttet med kode $OSV_RC."
    tail -20 /tmp/osv.log >> "$LOG"
fi
rm -f /tmp/osv.log
log ""

# -------------------------------------------------------------- sammendrag --
OSV_BARE_TEKST="  (ingen)"
if [ -n "$OSV_BARE" ]; then
    OSV_BARE_TEKST="$(printf '%s\n' "$OSV_BARE" | sed 's/^/  /')"
fi

cat > "$OUT/skann-sammendrag.txt" <<EOF
Kodeskanning $TS

Innsending
  Innholdshash (SHA-256): $CONTENT_HASH
  Antall filer:           $FILE_COUNT
  (Hash over alle filer unntatt .git. Identifiserer innsendingen ogsaa naar
   det ikke finnes git-historikk. Skal med i rapporten.)

Verktøy og versjoner
  betterleaks $(betterleaks version 2>&1 | head -1)
  opengrep    $(opengrep --version 2>&1 | head -1)
  trivy       $(trivy --version 2>&1 | head -1 | awk '{print $2}')
  osv-scanner $(osv-scanner --version 2>&1 | head -1 | awk '{print $3}')
  regelsett   semgrep-rules @ ${SEMGREP_RULES_COMMIT:-ukjent}
              egne regler for ASP.NET Core og Blazor: $(grep -c '^  - id: vfk-' "$VFK_DIR"/regler/*.yaml | awk -F: '{s+=$2} END {print s}')

Status per verktøy
  betterleaks $BETTERLEAKS_STATUS
  opengrep    $OPENGREP_STATUS
  trivy       $TRIVY_STATUS
  osv-scanner $OSV_STATUS

Sårbare pakker bare funnet av osv-scanner (ikke i trivy.json)
$OSV_BARE_TEKST

  Trivy leser ikke .csproj, så NuGet-pakker i et prosjekt uten
  packages.lock.json står bare her. Detaljer per pakke ligger i osv.json.

Utelatt fra skanning
  opengrep:    $EXCLUDE_DIRS
  betterleaks: samme liste, men UTEN vendor/ - selvhostede tredjepartsbibliotek
               skannes for hemmeligheter. Se /opt/betterleaks.toml for full liste.
  trivy:       $TRIVY_EXCLUDE_DIRS
  osv-scanner: samme som trivy, og .git

  Listene er ulike med hensikt. Trivy og osv-scanner trenger obj/, bin/ og
  node_modules for aa finne avhengigheter. Betterleaks dekker vendor/ fordi
  minifiserte bibliotek som serveres til brukerne ogsaa kan inneholde
  hemmeligheter.
  Opengrep utelater vendor/ og minifiserte filer fordi moensterleting i
  minifisert kode gir mest stoy.

  MERK: innholdet i minifiserte tredjepartsbibliotek blir ikke lest av noe
  verktoey. Identifiser bibliotek og versjon, og sjekk kjente saarbarheter.

  MERK OM .NET: opengrep leser C# til og med versjon 14. .razor og .cshtml
  leses ikke direkte. @code- og @functions-blokkene trekkes derfor ut og
  skannes som C# (treff merket fra_razor i opengrep.json, med linjenummer i
  .razor-fila). Markup utenfor blokkene dekkes bare av de egne tekstreglene
  (MarkupString, AllowAnonymous) og av kodelesingen. Reglene finner moenstre,
  ikke dataflyt gjennom flere filer. Roslyn-analysatorene krever bygg og
  kjoeres ikke her; se .NET-linjene under.

.NET-prosjekter og sikkerhetsanalysatorer (AnalysisModeSecurity=All)
${DOTNET_LINJER:-  (ingen .csproj i innsendingen)
}
  MANGLER i et web-prosjekt: sikkerhetsreglene i .NET SDK er ikke slått på,
  og utvikleren får ingen advarsler om dem i sitt eget bygg. Anbefal
  <AnalysisModeSecurity>All</AnalysisModeSecurity> i prosjektfila eller i
  Directory.Build.props.

Git
  Modus:     $GIT_MODE
$( [ -n "$GIT_GREN" ] && echo "  Gren:      $GIT_GREN" )
$( [ -n "$GIT_SISTE" ] && echo "$GIT_SISTE" )
$( [ -n "$GIT_ARBEIDSKOPI" ] && echo "  Arbeidskopi: $GIT_ARBEIDSKOPI" )
$( [ -n "$GIT_MERKNAD" ] && echo "  MERK: $GIT_MERKNAD" )
$( [ "$GIT_MODE" = "ufullstendig .git" ] && echo "  ADVARSEL: historikken ble IKKE skannet. Hemmeligheter som er fjernet i en
  senere commit vil ikke bli oppdaget. Må med i vurderingsrapporten." )

Filer
  betterleaks.json treff på hemmeligheter; Kilde er «historikk» (med commit)
                   eller «arbeidskopi» (bare på disk, f.eks. ikke i git)
  opengrep.json    treff fra statisk analyse (begge rundene)
  trivy.json       sårbarheter, hemmeligheter, lisenser
  osv.json         sårbare pakker, også fra .csproj uten lockfil
  skann-logg.txt   full kjørelogg med eventuelle feilmeldinger

VIKTIG
  «FEILET» betyr at verktøyet ikke leverte resultat — det er IKKE det samme som
  null funn, og skal aldri tolkes slik i rapporten.

  Treff er ikke det samme som funn. Skannerne gir rådata med falske positiver.
  Vurderingen gjøres av vfk-kodegjennomgang-skillen, som leser disse filene.

  Regelsettet dekker kjente usikre mønstre — ikke logikkfeil, manglende
  tilgangskontroll eller arkitekturproblemer. En stille skanner betyr ikke
  at appen er ren.
EOF

log "=== Ferdig ==="
cat "$OUT/skann-sammendrag.txt"

exit 0
