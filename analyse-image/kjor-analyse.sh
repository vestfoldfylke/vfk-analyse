#!/usr/bin/env bash
# kjor-analyse.sh — kjører vfk-analyse mot en kodebase og legger resultatene
# på en forutsigbar plass.
#
# Bruk:  ./kjor-analyse.sh [--modus mottak|egen] <sti-til-kode> [sti-til-utmappe]
#
# Uten andre argument havner resultatene i:
#   <foreldermappe-til-koden>/analyse-ut/<prosjektnavn>-<modus>-<ÅÅÅÅ-MM-DD-TTMM>/
#
# --modus skiller mottak av innsendt kode fra gjennomgang av egne prosjekter,
# slik at det er synlig i mappenavnet et halvt år senere. Utelates det, brukes
# "ukjent".
#
# Skriver stien til utmappa som siste linje på stdout, slik at den som kaller
# skriptet vet hvor resultatene ligger.

set -euo pipefail

IMAGE="${VFK_ANALYSE_IMAGE:-vfk-analyse:1.0}"

usage() {
    cat >&2 <<EOF
Bruk: $(basename "$0") [--modus mottak|egen] <sti-til-kode> [sti-til-utmappe]

  --modus mottak      Kode fra andre, vurderes for drift.
  --modus egen        Eget prosjekt, gjennomgang for forbedring.
                      Utelates flagget, brukes "ukjent" i mappenavnet.
  --sensur-kode       Sensurer hemmelighetene også i selve koden, ikke bare i
                      resultatfilene. Endrer filene i <sti-til-kode>: bruk
                      bare på en kopi. Den delte VM-en gjør det på jobbkopien.

  <sti-til-kode>      Mappa som skal analyseres.
  [sti-til-utmappe]   Valgfri. Standard er
                      <foreldermappe>/analyse-ut/<navn>-<modus>-<dato-tid>/

Miljøvariabler:
  VFK_ANALYSE_IMAGE   Image som brukes (standard: vfk-analyse:1.0)
EOF
    exit 2
}

MODUS="ukjent"
SENSUR_KODE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --sensur-kode)
            SENSUR_KODE=1
            shift
            ;;
        --modus)
            [ $# -ge 2 ] || usage
            case "$2" in
                mottak|egen) MODUS="$2" ;;
                *) echo "FEIL: --modus maa vaere 'mottak' eller 'egen', ikke '$2'." >&2; exit 2 ;;
            esac
            shift 2
            ;;
        --modus=*)
            case "${1#--modus=}" in
                mottak|egen) MODUS="${1#--modus=}" ;;
                *) echo "FEIL: --modus maa vaere 'mottak' eller 'egen'." >&2; exit 2 ;;
            esac
            shift
            ;;
        -h|--help) usage ;;
        --*) echo "FEIL: ukjent flagg '$1'." >&2; usage ;;
        *) break ;;
    esac
done

[ $# -ge 1 ] || usage

SRC_IN="$1"

if [ ! -d "$SRC_IN" ]; then
    echo "FEIL: '$SRC_IN' er ikke en mappe." >&2
    exit 2
fi

# Absolutt sti uten symlenker — bind-mounts må ha absolutte stier.
SRC="$(cd "$SRC_IN" && pwd -P)"
NAME="$(basename "$SRC")"
PARENT="$(dirname "$SRC")"
TS="$(date +%Y-%m-%d-%H%M)"

if [ $# -ge 2 ]; then
    OUT="$2"
else
    OUT="$PARENT/analyse-ut/$NAME-$MODUS-$TS"
fi

# Utmappa må ligge utenfor koden som analyseres. Ligger den inni, blir denne
# kjøringens resultater lest som en del av kodebasen ved neste kjøring, og
# gamle treff dukker opp igjen som nye funn.
case "$OUT" in
    "$SRC"|"$SRC"/*)
        echo "FEIL: utmappa kan ikke ligge inne i koden som analyseres." >&2
        echo "      Kode:    $SRC" >&2
        echo "      Utmappe: $OUT" >&2
        exit 2
        ;;
esac

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd -P)"

# Sjekk at Docker svarer før vi går videre — en stoppet daemon skal gi en
# forståelig feilmelding, ikke en halvveis kjøring uten skanneresultater.
if ! docker info >/dev/null 2>&1; then
    echo "FEIL: Docker svarer ikke." >&2
    echo "      Start Docker (paa Linux: sudo systemctl start docker)." >&2
    exit 3
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "FEIL: fant ikke imaget '$IMAGE'." >&2
    echo "      Bygg det med:  docker build -t $IMAGE ." >&2
    echo "      i vfk-analyse-mappa." >&2
    exit 3
fi

echo "Kode:    $SRC"
echo "Modus:   $MODUS"
echo "Ut:      $OUT"
echo "Image:   $IMAGE"
echo

# MSYS_NO_PATHCONV hindrer at Git Bash på Windows omskriver /src og /out til
# Windows-stier. Uskadelig på Linux og macOS.
# Herding av analysecontaineren. Hver flagg har en grunn:
#   --network none          ingen utgaaende trafikk; regelsett og databaser
#                           ligger i imaget
#   --read-only             containerens eget filsystem kan ikke endres
#   --tmpfs /tmp            skriveplass i minnet, forsvinner naar containeren
#                           stopper. mode=1777 saa den ikke-root brukeren kan
#                           skrive der.
#   -e HOME=/tmp            opengrep, trivy og git skriver alle innstillinger og
#                           cache til hjemmemappa ved oppstart, og nekter aa
#                           kjore naar den er skrivebeskyttet. En egen tmpfs paa
#                           /home/analyse loser det ikke: den monteres som root,
#                           og containeren kjorer som en vanlig bruker. Aa peke
#                           HOME til /tmp er enklere og krever ingen antakelse
#                           om bruker-ID.
#   --cap-drop ALL          ingen Linux-capabilities
#   --security-opt no-new-privileges  hindrer rettighetseskalering via setuid
#   -v "$SRC:...:ro"        koden monteres skrivebeskyttet - analysen skal
#                           aldri endre det den vurderer
#   --memory/--cpus/--pids  en innsending med uendelig loekke skal ikke ta ned
#                           verten
# Docker-socket monteres bevisst ikke inn: tilgang til den er tilgang til
# verten.
#
#   --init                  et lite init-program som PID 1 sender signaler
#                           videre; bash som PID 1 ignorerer SIGTERM
#   --name                  saa containeren kan stoppes ved tidsavbrudd
#
# Tidsavbrudd paa 30 minutter. Hele skanningen tar normalt under ett minutt
# (trivy og opengrep); henger den lenger, er noe galt. timeout stopper bare
# docker-klienten. Containeren fortsatte tidligere, holdt skannelaasen paa den
# delte VM-en og blokkerte alle jobber etter den. Derfor stoppes den med
# docker kill, ogsaa naar skriptet selv blir avbrutt.
TIMEOUT_MIN="${VFK_ANALYSE_TIMEOUT_MIN:-30}"
CNAME="vfk-analyse-$(date +%Y%m%d%H%M%S)-$$"
stopp_container() {
    docker kill "$CNAME" >/dev/null 2>&1 || true
}
trap stopp_container EXIT

# VFK_ANALYSE_USER (uid:gid) kjorer containeren som en bestemt bruker. Brukes
# paa den delte VM-en, der skanningen startes av root via sudo: containeren
# faar da samme lese- og skrivetilgang som brukeren som bestilte jobben, ikke
# mer. Uten variabelen kjorer den som analyse-brukeren i imaget, som foer.
USER_ARGS=()
[ -n "${VFK_ANALYSE_USER:-}" ] && USER_ARGS=(--user "$VFK_ANALYSE_USER")

set +e
MSYS_NO_PATHCONV=1 timeout "${TIMEOUT_MIN}m" docker run --rm \
    --name "$CNAME" --init \
    "${USER_ARGS[@]}" \
    -v "$SRC:/src:ro" \
    -v "$OUT:/out" \
    --network none \
    --read-only \
    --tmpfs /tmp:rw,exec,nosuid,mode=1777,size=2g \
    -e HOME=/tmp \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --memory 4g --cpus 2 --pids-limit 512 \
    "$IMAGE"

STATUS=$?

if [ $STATUS -eq 124 ]; then
    stopp_container
    echo "FEIL: skanningen ble avbrutt etter ${TIMEOUT_MIN} minutter." >&2
    echo "      Sett VFK_ANALYSE_TIMEOUT_MIN hoyere hvis kodebasen er stor," >&2
    echo "      eller undersok om noe henger. Delvise resultater kan ligge i $OUT." >&2
fi

echo
if [ $STATUS -ne 0 ]; then
    echo "ADVARSEL: skanningen avsluttet med kode $STATUS. Se $OUT/skann-logg.txt" >&2
fi

# Sensurering, i en egen container med samme herding. Hemmelighetene skannerne
# fant, erstattes med [SENSURERT:<id>] i resultatfilene, og med --sensur-kode
# også i koden, før Claude Code leser noe. Feiler den, skrives
# sensur-feilet.txt, og Claude Code skal ikke startes: da kan resultatfilene
# fortsatt inneholde hemmelighetene i klartekst.
if [ -f "$OUT/skann-sammendrag.txt" ]; then
    KODE_ARGS=()
    if [ "$SENSUR_KODE" -eq 1 ]; then
        KODE_ARGS=(-v "$SRC:/kode" )
    fi
    CNAME="vfk-sensur-$(date +%Y%m%d%H%M%S)-$$"
    MSYS_NO_PATHCONV=1 timeout 10m docker run --rm \
        --name "$CNAME" --init \
        "${USER_ARGS[@]}" \
        -v "$OUT:/out" "${KODE_ARGS[@]}" \
        --network none --read-only \
        --tmpfs /tmp:rw,nosuid,mode=1777,size=256m -e HOME=/tmp \
        --cap-drop ALL --security-opt no-new-privileges \
        --memory 2g --cpus 2 --pids-limit 64 \
        --entrypoint python3 "$IMAGE" -I /opt/vfk/sensur.py --ut /out \
        ${KODE_ARGS[0]:+--kode /kode} \
        > "$OUT/sensur-logg.txt" 2>&1
    SENSUR_STATUS=$?
    cat "$OUT/sensur-logg.txt"
    if [ $SENSUR_STATUS -ne 0 ] || [ ! -f "$OUT/sensurert.txt" ]; then
        stopp_container
        echo "Sensureringen feilet (kode $SENSUR_STATUS). Se sensur-logg.txt." > "$OUT/sensur-feilet.txt"
        echo "FEIL: sensureringen feilet. Resultatfilene kan inneholde hemmeligheter i klartekst." >&2
    fi
fi

echo "$OUT"
