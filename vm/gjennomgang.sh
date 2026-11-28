#!/usr/bin/env bash
# gjennomgang — kjører en full kodegjennomgang på den delte VM-en og sender
# rapporten på e-post til den som startet den.
#
# Bruk:  gjennomgang [--modus mottak|egen|drift] [--dybde standard|grundig]
#                    [--modell <modell>] [--vent] [--behold] [--folg]
#                    <mappe-eller-zip>
#        gjennomgang [valg] --fra-stdin <navn> --storrelse <byte> < <zip>
#
#   --modus mottak   Kode fra andre, vurderes for drift (standard).
#   --modus egen     Eget prosjekt, prioritert utbedringsliste.
#   --modus drift    Løsning som allerede er i drift, prioritert utbedringsliste.
#   --dybde standard Hovedagenten leser og fordeler selv (standard). Rimeligst.
#   --dybde grundig  Fast fordeling på tre subagenter og en egen kontroll av
#                    funn og påstander. Gir flest funn, men bruker omtrent
#                    dobbelt så mye av Claude-kvoten. Se BAKGRUNN.md.
#   --modell <navn>  Modellen Claude Code skal bruke: opus, sonnet, haiku,
#                    fable, best, opus[1m], sonnet[1m], eller en full
#                    modell-id (f.eks. claude-opus-5-5). Standard: CLAUDE_MODELL
#                    i vfk-analyse.conf, og er den tom, Claude Codes standard.
#   --vent           Kjør i forgrunnen i stedet for i bakgrunnen.
#   --behold         Behold koden etter jobben, for oppfølgingsspørsmål med
#                    claude. Slettes ellers sammen med jobben etter BEHOLD_DAGER.
#   --folg           Vis jobbloggen til jobben er ferdig. Ctrl+C stopper bare
#                    visningen, ikke jobben.
#   --fra-stdin <navn> --storrelse <byte>
#                    Les zip-fila fra standard input og lagre den som
#                    ~/inn/<navn>.zip før jobben starter. Brukes av
#                    Start-Gjennomgang.ps1 og start-gjennomgang.sh, så alt går
#                    i én SSH-tilkobling. Stemmer ikke storrelsen, stopper den.
#
# Koden flyttes (ikke kopieres) inn i en egen jobbmappe under
# /srv/jobber/<bruker>/, og slettes når rapporten er sendt. Rapport og
# skanneresultater blir liggende i BEHOLD_DAGER dager.
#
# Hver jobb får sin egen mappe i stedet for et checkpoint: på en delt VM kan
# man ikke rulle tilbake hele maskinen uten å ødelegge andres jobber.

set -euo pipefail

OPT=/opt/vfk-analyse
CONF=/etc/vfk-analyse/vfk-analyse.conf
# shellcheck source=/dev/null
. "$CONF"

feil() { echo "FEIL: $*" >&2; exit 2; }

epost_for() {
    awk -v b="$1" '$1 == b { print $2 }' /etc/vfk-analyse/brukere
}

# Set from --modell or CLAUDE_MODELL once the arguments are read. Empty means
# Claude Code's own default model.
MODELL=""
MODELL_ARGS=()
sett_modell() {
    MODELL="$1"
    MODELL_ARGS=()
    [ -z "$MODELL" ] || MODELL_ARGS=(--model "$MODELL")
}

# Plain-language cause of the most common Claude Code failures, so the user
# understands the message without reading the log. Patterns are matched
# loosely, since the exact wording from Claude Code changes between versions.
# Prints nothing when no known cause is found.
claude_aarsak() {
    local SVAR="$1"
    [ -f "$SVAR" ] || return 0

    if grep -qiE 'usage limit|hit your .*limit|limit reached|credit balance|out of credits|extra usage' "$SVAR"; then
        echo "Claude-kontoen din har brukt opp kvoten eller kredittene sine."
        echo "Vent til kvoten fornyes (tidspunktet står ofte i meldingen fra Claude"
        echo "Code), eller kontakt den som administrerer Claude-kontoene."
        return 0
    fi

    if grep -qiE 'not logged in|please run /login|invalid api key|token has expired|authentication_error' "$SVAR"; then
        echo "Du er ikke logget inn i Claude Code, eller innloggingen har gått ut."
        echo "Logg inn på VM-en med «claude», og avslutt med /exit."
        return 0
    fi

    # Claude Code does not reject an unknown model at start; the first request
    # fails with this text (code.claude.com/docs/en/model-config).
    if grep -qiE "issue with the selected model|isn't recognized" "$SVAR"; then
        echo "Modellen finnes ikke, eller kontoen din har ikke tilgang til den."
        echo "Gyldige kortnavn: opus, sonnet, haiku, fable, best, opus[1m], sonnet[1m],"
        echo "eller en full modell-id som claude-opus-5-5."
        return 0
    fi

    if grep -qiE 'overloaded|rate limit' "$SVAR"; then
        echo "Claude-tjenesten var overbelastet eller begrenset antall forespørsler."
        echo "Prøv igjen om litt."
    fi
}

# Checks login and quota before anything is moved or scanned. The scan takes
# about ten minutes, and a missing login used to show up only after that.
# One trivial request costs almost nothing. It cannot tell how much quota is
# left, so a long review can still run out halfway.
sjekk_claude() {
    local SJEKK STATUS=0 AARSAK
    SJEKK="$(mktemp)"
    ( cd "$HOME" && timeout 2m claude -p "Svar bare med ordet OK." "${MODELL_ARGS[@]}" ) \
        > "$SJEKK" 2>&1 || STATUS=$?
    AARSAK="$(claude_aarsak "$SJEKK")"

    if [ "$STATUS" -eq 0 ] && [ -z "$AARSAK" ]; then
        rm -f "$SJEKK"
        return 0
    fi

    {
        echo "FEIL: gjennomgangen er ikke startet. Claude Code svarte ikke som forventet."
        echo
        if [ -n "$AARSAK" ]; then
            echo "$AARSAK"
            echo
        fi
        [ "$STATUS" -ne 124 ] || echo "Claude Code svarte ikke innen 2 minutter."
        echo "Svaret fra Claude Code:"
        sed 's/^/  /' "$SJEKK"
        echo
        echo "Koden er ikke flyttet. Start gjennomgangen på nytt når feilen er rettet."
    } >&2
    rm -f "$SJEKK"
    exit 3
}

# ------------------------------------------------- rens før Claude Code ----
# Claude Code kjører på selve VM-en, med brukerens innlogging, inne i den
# innsendte koden. Det som kan kjøre kommandoer, lese filer utenfor jobben
# eller vise hemmeligheter, fjernes eller flyttes ut her:
#  - .git flyttes ut av koden. Historikken har hemmelighetene i klartekst
#    (sensureringen gjelder bare filene), og .git/config kan ha fsmonitor,
#    textconv eller filtre som kjører kommandoer (testet). Betterleaks har
#    allerede skannet historikken, og commit-info står i sammendraget.
#  - Symlenker. unzip gjenoppretter dem, og Read følger dem, f.eks. til
#    ~/.claude/.credentials.json.
#  - Innstillinger for Claude Code i roten av koden (.claude/, .mcp.json,
#    CLAUDE.md), som ellers blir lest som om de var våre egne.
# Alt som gjøres, skrives i innsending-merknader.txt. Skillen tar det med som
# funn der det er et funn.
FARLIGE_GIT='^(core\.(fsmonitor|hookspath|pager|editor|sshcommand|askpass|gitproxy)|(diff|merge|filter)\..*\.(command|textconv|clean|smudge|process|driver)|diff\.external|include\.|includeif\.|alias\.)'
rens_for_claude() {
    local JOBB="$1" KODE="$2" M="$3" L K V F
    : > "$M"

    while IFS= read -r -d '' L; do
        printf 'Symlenke fjernet: %s -> %s\n' "${L#"$KODE"/}" "$(readlink "$L")" >> "$M"
        rm -f "$L"
    done < <(find "$KODE" -type l -print0)

    if [ -f "$KODE/.git" ]; then
        printf '.git var en fil som peker til en annen mappe, og er fjernet: %s\n' \
            "$(head -c 200 "$KODE/.git" | tr -d '\n')" >> "$M"
        rm -f "$KODE/.git"
    fi
    if [ -d "$KODE/.git" ]; then
        # --file does not follow include.path, so reading the file runs nothing.
        if [ -f "$KODE/.git/config" ]; then
            F="$(git config --file "$KODE/.git/config" --name-only --list 2>/dev/null \
                | grep -iE "$FARLIGE_GIT" | sort -u | tr '\n' ' ' || true)"
            if [ -n "$F" ]; then
                printf 'Innsendt .git/config hadde innstillinger som kan kjøre kommandoer: %s\n' "$F" >> "$M"
            fi
        fi
        mv "$KODE/.git" "$JOBB/innsendt-git"
        printf '.git er flyttet ut av koden før gjennomgangen (historikken er skannet av betterleaks).\n' >> "$M"
    fi

    for L in .claude .mcp.json CLAUDE.md CLAUDE.local.md; do
        if [ -e "$KODE/$L" ]; then
            mkdir -p "$JOBB/claude-oppsett-fra-innsending"
            mv "$KODE/$L" "$JOBB/claude-oppsett-fra-innsending/"
            printf 'Flyttet ut av koden før gjennomgangen: %s\n' "$L" >> "$M"
        fi
    done
}

# ------------------------------------------------------- selve jobben ------
# Kjores i bakgrunnen (eller forgrunnen med --vent) etter at jobbmappa er
# klargjort.
kjor_jobb() {
    local JOBB_ID="$1" NAVN="$2" MODUS="$3" BEHOLD="$4" DYBDE="$5"
    sett_modell "${6:-}"
    local MODELL_TEKST="${MODELL:-standardmodell}"
    local OMSTART_MODELL=""
    [ -z "$MODELL" ] || OMSTART_MODELL=" --modell '$MODELL'"
    local OMSTART_BEHOLD=""
    [ "$BEHOLD" != 1 ] || OMSTART_BEHOLD=" --behold"
    local JOBB="/srv/jobber/$USER/$JOBB_ID"
    local TIL; TIL="$(epost_for "$USER")"
    local SKANNMODUS=egen OPPGAVE
    case "$MODUS" in
        mottak)
            SKANNMODUS=mottak
            OPPGAVE="Vurder om denne appen kan settes i drift." ;;
        egen)
            OPPGAVE="Gå gjennom denne appen og gi meg en prioritert liste over hva som bør rettes." ;;
        drift)
            OPPGAVE="Gå gjennom denne løsningen som allerede er i drift, og gi meg en prioritert liste over hva som bør rettes." ;;
    esac

    send_feil() {
        local AARSAK=""
        [ -z "${UT:-}" ] || AARSAK="$(claude_aarsak "$UT/claude-svar.txt")"
        # The job log is what the user follows with tail -f. Without this line
        # it just stopped at the last step, and only the e-mail said why.
        echo "== $(date '+%F %T') FEILET: $1"
        if [ -n "$AARSAK" ]; then
            echo "$AARSAK" | sed 's/^/   /'
        fi
        echo "   E-post med detaljer sendes til $TIL. Jobben er avsluttet."
        { echo "Gjennomgangen av $NAVN feilet: $1"; echo
          if [ -n "$AARSAK" ]; then
              echo "Sannsynlig årsak:"; echo "$AARSAK"; echo
          fi
          # Once the censoring has run, the code in the job may already be
          # changed (it censors the code itself), and after the cleanup it has
          # no .git. A new review of that copy could miss secrets and history,
          # so a restart from the job folder is only offered before censoring.
          if [ -n "${UT:-}" ] && { [ -f "$UT/sensur-logg.txt" ] || [ -f "$UT/innsending-merknader.txt" ]; }; then
              echo "Koden i jobbmappa kan allerede være endret av sensureringen, og git-historikken"
              echo "kan være flyttet ut. En ny gjennomgang av den kunne gått glipp av hemmeligheter"
              echo "eller historikk. Send inn koden på nytt fra PC-en i stedet."; echo
          else
              echo "Koden ligger fortsatt i jobbmappa. Start jobben på nytt med:"
              echo "  gjennomgang --modus $MODUS --dybde $DYBDE$OMSTART_MODELL$OMSTART_BEHOLD $JOBB/$NAVN"; echo
          fi
          echo "Jobbmappe: $JOBB"; echo; echo "Siste linjer i loggen:"; echo
          tail -40 "$JOBB/jobb-logg.txt" 2>/dev/null
          # Claude Code skriver til claude-svar.txt, ikke til jobbloggen. Uten
          # dette sier e-posten ingenting om hvorfor Claude-steget feilet.
          if [ -n "${UT:-}" ] && [ -f "$UT/claude-svar.txt" ]; then
              echo; echo "Siste linjer fra Claude Code ($UT/claude-svar.txt):"; echo
              tail -40 "$UT/claude-svar.txt"
          fi; } > "$JOBB/epost.txt"
        "$OPT/vm/send-rapport.py" --til "$TIL" --emne "Kodegjennomgang FEILET: $NAVN" \
            --tekst "$JOBB/epost.txt" || true
        # Koden blir liggende, så jobben kan startes på nytt uten ny kopiering.
        # Rydde-timeren sletter den sammen med resten av jobben.
        exit 1
    }

    echo "== $(date '+%F %T') skanning starter"
    local UT
    UT="$(sudo "$OPT/vm/skann-jobb.sh" "$JOBB_ID" "$NAVN" "$SKANNMODUS" | tail -1)" \
        || send_feil "skanningen feilet."
    [ -f "$UT/skann-sammendrag.txt" ] || send_feil "skanningen leverte ikke sammendrag."
    # Without a successful censoring the code and the result files can still
    # hold the secrets in clear text, and Claude Code must not read them.
    if [ -f "$UT/sensur-feilet.txt" ] || [ ! -f "$UT/sensurert.txt" ]; then
        send_feil "sensureringen av hemmeligheter feilet, og Claude Code er ikke startet. Se $UT/sensur-logg.txt."
    fi

    # After the scan, so the scanners still see the original .git/config and
    # any secrets in .claude/. Before Claude Code, which runs here on the VM.
    rens_for_claude "$JOBB" "$JOBB/$NAVN" "$UT/innsending-merknader.txt"
    if [ -s "$UT/innsending-merknader.txt" ]; then
        echo "== $(date '+%F %T') innsendingen er renset før Claude Code:"
        sed 's/^/   /' "$UT/innsending-merknader.txt"
    fi

    echo "== $(date '+%F %T') Claude Code starter ($MODELL_TEKST)"
    # The script names the report, not the model. Left to the model, the name
    # varied between runs (Sonnet and Opus chose different names).
    local RAPPORT="$UT/vurdering-$NAVN-$(date +%F).md"
    local PROMPT="$OPPGAVE

Dybde: $DYBDE (se «Dybde» i SKILL.md).

Skanningen er allerede kjørt med vfk-analyse, og resultatene ligger i $UT.
Ikke kjør skanningen på nytt. Skriv rapporten til nøyaktig denne fila:
$RAPPORT
Hemmeligheter i koden og i resultatfilene er erstattet med [SENSURERT:<id>]
før du får dem. sensurert.txt i samme mappe sier hva som ble funnet og hvor."

    # Bare lesing og skriving av rapportfila er tillatt. Alt annet avvises
    # automatisk i -p-modus, og managed-settings.json sperrer i tillegg bygg,
    # nett og docker for alle brukere.
    # Tidsgrensen hindrer at en jobb som henger blir liggende for alltid.
    # --add-dir: Bash rules such as jq only apply inside the working
    # directories, and the scan results live next to the code, not in it.
    # --setting-sources user: -p shows no trust dialog, and Claude Code would
    # otherwise use hooks, env and .mcp.json from the submitted project
    # (documented under "What runs before you trust a folder"). Managed
    # settings still apply.
    local CLAUDE_STATUS=0
    # --output-format json: the result line carries token usage and cost for
    # the whole job, subagents included, so runs can be compared.
    ( cd "$JOBB/$NAVN" && timeout "${CLAUDE_TIMEOUT_MIN:-60}m" claude -p "$PROMPT" "${MODELL_ARGS[@]}" \
        --output-format json \
        --setting-sources user \
        --add-dir "$UT" \
        --allowedTools Read Glob Grep Write Skill \
            "Bash(jq:*)" "Bash(wc:*)" "Bash(ls:*)" \
    ) > "$UT/claude-svar.txt" 2>&1 || CLAUDE_STATUS=$?
    [ "$CLAUDE_STATUS" -ne 124 ] \
        || send_feil "Claude Code brukte mer enn ${CLAUDE_TIMEOUT_MIN:-60} minutter og ble stoppet."
    [ "$CLAUDE_STATUS" -eq 0 ] || send_feil "Claude Code avsluttet med feil (kode $CLAUDE_STATUS)."

    # stderr goes to the same file, so only lines that parse as JSON are read.
    local FORBRUK=""
    # modelUsage has one entry per model, so subagents on another model show.
    FORBRUK="$(jq -rR 'fromjson? | select(.type? == "result")
        | (.modelUsage // {}) as $mu | ($mu | [.[]]) as $m
        | "modeller: \($mu | keys | join(", ")); tokens: \($m | map(.inputTokens // 0) | add // 0) inn, \($m | map(.outputTokens // 0) | add // 0) ut, \($m | map(.cacheReadInputTokens // 0) | add // 0) lest fra cache, \($m | map(.cacheCreationInputTokens // 0) | add // 0) skrevet til cache; beregnet kostnad \(.total_cost_usd // "?") USD; \(.num_turns // "?") runder; \(((.duration_ms // 0) / 60000) | floor) min"' \
        "$UT/claude-svar.txt" 2>/dev/null | tail -1 || true)"
    if [ -n "$FORBRUK" ]; then
        echo "$FORBRUK" > "$UT/forbruk.txt"
        echo "== $(date '+%F %T') forbruk: $FORBRUK"
    fi

    # Fallback: if the model still chose another name, use the newest .md and
    # say so in the log, so the deviation is visible.
    if [ ! -f "$RAPPORT" ]; then
        local ANNEN
        ANNEN="$(ls -t "$UT"/*.md 2>/dev/null | head -1 || true)"
        [ -n "$ANNEN" ] || send_feil "Claude Code skrev ingen rapportfil. Se $UT/claude-svar.txt."
        echo "== $(date '+%F %T') rapporten fikk et annet navn enn oppdraget sa: $(basename "$ANNEN")"
        RAPPORT="$ANNEN"
    fi

    local VEDLEGG=(--vedlegg "$RAPPORT" --vedlegg "$UT/skann-sammendrag.txt")
    if command -v pandoc >/dev/null; then
        local MAL=()
        [ -f "$OPT/vm/rapportmal.docx" ] && MAL=(--reference-doc "$OPT/vm/rapportmal.docx")
        pandoc "$RAPPORT" "${MAL[@]}" -o "${RAPPORT%.md}.docx" \
            && VEDLEGG+=(--vedlegg "${RAPPORT%.md}.docx")
    fi

    { echo "Kodegjennomgang av $NAVN ($MODUS, $DYBDE, $MODELL_TEKST) er ferdig. Rapporten ligger vedlagt."
      echo
      echo "Rapporten kan inneholde hemmeligheter fra koden. Ikke videresend den"
      echo "før den er lest gjennom."
      echo
      if [ -n "$FORBRUK" ]; then
          echo "Forbruk ($DYBDE): $FORBRUK"
          echo "Kostnaden er beregnet etter API-priser. Med abonnement trekkes den fra kvoten, ikke fra et kort."
          echo
      fi
      echo "Resultatmappe på VM-en: $UT"; } > "$JOBB/epost.txt"

    "$OPT/vm/send-rapport.py" --til "$TIL" --emne "Kodegjennomgang: $NAVN ($MODUS, $DYBDE, $MODELL_TEKST)" \
        --tekst "$JOBB/epost.txt" "${VEDLEGG[@]}"

    # Koden skal ikke bli liggende, med mindre brukeren ba om det. Rapporten og
    # skanneresultatene beholdes.
    # innsendt-git holds the history with the secrets in clear text, and goes
    # with the code. With --behold it stays, for follow-up questions.
    [ "$BEHOLD" = 1 ] || rm -rf "${JOBB:?}/$NAVN" "${JOBB:?}/innsendt-git" "${JOBB:?}/claude-oppsett-fra-innsending"
    echo "== $(date '+%F %T') ferdig, rapporten er sendt til $TIL. Jobben er avsluttet."
}

if [ "${1:-}" = "--_kjor" ]; then
    shift
    kjor_jobb "$@"
    exit
fi

# ------------------------------------------------------- klargjøring -------
MODUS=mottak
DYBDE=standard
MODELL_VALG="${CLAUDE_MODELL:-}"
VENT=0
BEHOLD=0
FOLG=0
FRA_STDIN=""
STORRELSE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --modus) MODUS="${2:-}"; shift 2 ;;
        --modus=*) MODUS="${1#--modus=}"; shift ;;
        --dybde) DYBDE="${2:-}"; shift 2 ;;
        --dybde=*) DYBDE="${1#--dybde=}"; shift ;;
        --modell) MODELL_VALG="${2:-}"; shift 2 ;;
        --modell=*) MODELL_VALG="${1#--modell=}"; shift ;;
        --vent) VENT=1; shift ;;
        --behold) BEHOLD=1; shift ;;
        --folg) FOLG=1; shift ;;
        --fra-stdin) FRA_STDIN="${2:-}"; shift 2 ;;
        --storrelse) STORRELSE="${2:-}"; shift 2 ;;
        -h|--help) sed -n '2,37p' "$0"; exit 0 ;;
        --*) feil "ukjent flagg '$1'." ;;
        *) break ;;
    esac
done
case "$MODUS" in mottak|egen|drift) ;; *) feil "--modus må være mottak, egen eller drift." ;; esac
case "$DYBDE" in standard|grundig) ;; *) feil "--dybde må være standard eller grundig." ;; esac
# Only characters that occur in model names and aliases (e.g. opus,
# claude-opus-5-5, sonnet[1m]). The value ends up in the job command line.
MODELL_TEGN='^[][A-Za-z0-9._:-]+$'
[[ -z "$MODELL_VALG" || "$MODELL_VALG" =~ $MODELL_TEGN ]] \
    || feil "--modell kan bare inneholde bokstaver, tall og . _ : - [ ]."
sett_modell "$MODELL_VALG"

# Receive the zip over the same SSH connection, so the client asks for the
# key passphrase once. Read first: later steps (claude -p) must not see it.
if [ -n "$FRA_STDIN" ]; then
    [ $# -eq 0 ] || feil "--fra-stdin tar ikke en mappe eller zip-fil i tillegg."
    [[ "$FRA_STDIN" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] \
        || feil "--fra-stdin kan bare inneholde bokstaver, tall og . _ -."
    [[ "$STORRELSE" =~ ^[0-9]+$ ]] || feil "--fra-stdin krever --storrelse <byte>."
    mkdir -p "$HOME/inn"
    Z="$HOME/inn/$FRA_STDIN.zip"
    cat > "$Z.del"
    if [ "$(stat -c %s "$Z.del")" != "$STORRELSE" ]; then
        rm -f "$Z.del"
        feil "zip-fila kom ikke fram i sin helhet. Send den på nytt."
    fi
    mv "$Z.del" "$Z"
    set -- "$Z"
fi

[ $# -eq 1 ] || feil "oppgi én mappe eller zip-fil. Se gjennomgang --help."

INN="${1%/}"
[ -n "$(epost_for "$USER")" ] || feil "$USER mangler e-postadresse i /etc/vfk-analyse/brukere."
command -v claude >/dev/null || feil "fant ikke claude."
[ -f "$HOME/.claude/skills/vfk-kodegjennomgang/SKILL.md" ] \
    || feil "skillen mangler i ~/.claude/skills. Uten den skrives ingen rapport."

case "$INN" in
    *.zip) [ -f "$INN" ] || feil "fant ikke '$INN'."; NAVN="$(basename "$INN" .zip)" ;;
    *)     [ -d "$INN" ] || feil "fant ikke mappa '$INN'."; NAVN="$(basename "$INN")" ;;
esac

echo "Sjekker innlogging og kvote i Claude Code ..."
sjekk_claude
# Samme regel som skann-jobb.sh, så feilen kommer nå og ikke i bakgrunnen.
NAVN="$(printf '%s' "$NAVN" | tr -c 'A-Za-z0-9._-' '_')"
NAVN="${NAVN#[._-]}"

JOBB_ID="$(date +%Y%m%d-%H%M%S)-$NAVN"
JOBB="/srv/jobber/$USER/$JOBB_ID"
mkdir -p "$JOBB"

case "$INN" in
    *.zip) unzip -q "$INN" -d "$JOBB/$NAVN" && rm -f "$INN" ;;
    *)     mv "$INN" "$JOBB/$NAVN" ;;
esac
# En zip med én toppmappe (f.eks. lastet ned fra GitHub) skal ikke gi
# MinApp/MinApp/. Toppmappa flyttes opp ett nivå.
shopt -s nullglob dotglob
INNHOLD=("$JOBB/$NAVN"/*)
shopt -u nullglob dotglob
if [ ${#INNHOLD[@]} -eq 1 ] && [ -d "${INNHOLD[0]}" ]; then
    mv "${INNHOLD[0]}" "$JOBB/.utpakket" && rmdir "$JOBB/$NAVN" && mv "$JOBB/.utpakket" "$JOBB/$NAVN"
fi

# Skillen finner skanneskriptet som en søskenmappe av prosjektet.
ln -s "$OPT" "$JOBB/vfk-analyse"

if [ $VENT -eq 1 ]; then
    kjor_jobb "$JOBB_ID" "$NAVN" "$MODUS" "$BEHOLD" "$DYBDE" "$MODELL" 2>&1 | tee "$JOBB/jobb-logg.txt"
else
    setsid nohup "$0" --_kjor "$JOBB_ID" "$NAVN" "$MODUS" "$BEHOLD" "$DYBDE" "$MODELL" \
        > "$JOBB/jobb-logg.txt" 2>&1 < /dev/null &
    # --pid: tail stops by itself when the job is done (setsid and nohup exec,
    # so $! is the job). Ctrl+C only stops the view, never the job.
    echo "Gjennomgangen av $NAVN er startet ($MODUS, $DYBDE, ${MODELL:-standardmodell})."
    echo "Du får rapporten på $(epost_for "$USER") når den er ferdig, vanligvis 10-30 minutter."
    echo "Følg med:  tail -f --pid=$! $JOBB/jobb-logg.txt"
    echo "Visningen stopper av seg selv når jobben er ferdig. Ctrl+C stopper bare visningen, ikke jobben."
    if [ $FOLG -eq 1 ]; then
        echo
        tail -n +1 -f --pid=$! "$JOBB/jobb-logg.txt" || true
        echo; echo "Jobben er avsluttet."
    fi
fi
