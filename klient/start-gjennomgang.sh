#!/bin/sh
# start-gjennomgang.sh — sends code from a Mac or Linux PC to the analysis VM
# and starts gjennomgang. Same as Start-Gjennomgang.ps1 on Windows.
#
# Runs on the user's PC, not on the VM. Clones a GitHub repo (or takes a
# folder), packs it as a zip without node_modules, bin, obj and .venv, and sends it
# as input to one ssh connection, where gjennomgang --fra-stdin saves it and
# starts the job. One connection, so the key passphrase is asked for once.
#
# Bruk:
#   start-gjennomgang.sh --vm <vert> --eier <github-eier> --prosjekt <repo> [valg]
#   start-gjennomgang.sh --vm <vert> --prosjekt <navn> --mappe <sti> [valg]
#
# Valg:
#   --vm <vert>        Analyse-VM-en. Standard: $VFK_ANALYSE_HOST.
#   --bruker <navn>    Brukernavnet på VM-en. Standard: $USER.
#   --eier <eier>      GitHub-bruker eller -organisasjon (kloning).
#   --gren <gren>      Gren som klones. Standard: main.
#   --prosjekt <navn>  Navn på jobben. Med --eier: repoet på GitHub.
#   --mappe <sti>      Mappe med kode på PC-en, i stedet for kloning.
#   --modus <modus>    mottak, egen eller drift. Standard: egen ved kloning,
#                      mottak med --mappe.
#   --dybde <dybde>    standard eller grundig. Standard: standard.
#   --modell <modell>  opus, sonnet, haiku, fable, best, opus[1m], sonnet[1m],
#                      eller en full modell-id. Standard: VM-ens standard.
#   --folg             Vis jobbloggen til jobben er ferdig.
#
# Krever ssh, zip og (ved kloning) git. zip finnes på Mac. På Linux:
# sudo apt install zip.

set -eu

feil() { echo "FEIL: $*" >&2; exit 2; }

VM="${VFK_ANALYSE_HOST:-}"
BRUKER="${USER:-}"
EIER=""
GREN=main
PROSJEKT=""
MAPPE=""
MODUS=""
DYBDE=standard
MODELL=""
FOLG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --vm) VM="${2:-}"; shift 2 ;;
        --bruker) BRUKER="${2:-}"; shift 2 ;;
        --eier) EIER="${2:-}"; shift 2 ;;
        --gren) GREN="${2:-}"; shift 2 ;;
        --prosjekt) PROSJEKT="${2:-}"; shift 2 ;;
        --mappe) MAPPE="${2:-}"; shift 2 ;;
        --modus) MODUS="${2:-}"; shift 2 ;;
        --dybde) DYBDE="${2:-}"; shift 2 ;;
        --modell) MODELL="${2:-}"; shift 2 ;;
        --folg) FOLG=" --folg"; shift ;;
        -h|--help) sed -n '10,29p' "$0"; exit 0 ;;
        *) feil "ukjent valg '$1'. Se --help." ;;
    esac
done

# The values end up in the command line on the VM, so only safe characters.
trygg() {
    case "$2" in
        ''|*[!A-Za-z0-9._-]*) feil "$1 kan bare inneholde bokstaver, tall og . _ -." ;;
    esac
}

[ -n "$VM" ] || feil "oppgi analyse-VM-en med --vm, eller sett VFK_ANALYSE_HOST."
trygg --bruker "$BRUKER"
trygg --prosjekt "$PROSJEKT"
case "$DYBDE" in standard|grundig) ;; *) feil "--dybde må være standard eller grundig." ;; esac
case "$MODELL" in *[!][A-Za-z0-9._:-]*) feil "--modell kan bare inneholde bokstaver, tall og . _ : - [ ]." ;; esac

if [ -z "$MAPPE" ]; then
    [ -n "$EIER" ] || feil "oppgi enten --eier (kloning fra GitHub) eller --mappe."
    trygg --eier "$EIER"
    case "$GREN" in ''|*[!A-Za-z0-9._/-]*) feil "--gren har ugyldige tegn." ;; esac
fi

if [ -z "$MODUS" ]; then
    MODUS=egen
    [ -z "$MAPPE" ] || MODUS=mottak
fi

case "$MODUS" in mottak|egen|drift) ;; *) feil "--modus må være mottak, egen eller drift." ;; esac

ARBEID="$(mktemp -d)"
trap 'rm -rf "$ARBEID"' EXIT
ZIP="$ARBEID/$PROSJEKT.zip"

if [ -z "$MAPPE" ]; then
    MAPPE="$ARBEID/$PROSJEKT"
    echo "== Kloner $EIER/$PROSJEKT ($GREN)"
    git clone --config core.autocrlf=false --branch "$GREN" "https://github.com/$EIER/$PROSJEKT.git" "$MAPPE"
    git -C "$MAPPE" --no-pager log --oneline -1
fi

[ -d "$MAPPE" ] || feil "fant ikke mappa: $MAPPE"

echo "== Pakker $MAPPE"
( cd "$MAPPE" && zip -qr -y "$ZIP" . \
    -x 'node_modules/*' '*/node_modules/*' 'bin/*' '*/bin/*' 'obj/*' '*/obj/*' '.venv/*' '*/.venv/*' )
STORRELSE="$(wc -c < "$ZIP" | tr -d ' ')"
awk -v b="$STORRELSE" 'BEGIN { printf "%.1f MB\n", b / 1048576 }'

KOMMANDO="gjennomgang --modus $MODUS --dybde $DYBDE"
# Quoted, so a value like opus[1m] is not read as a file pattern on the VM.
[ -z "$MODELL" ] || KOMMANDO="$KOMMANDO --modell '$MODELL'"
KOMMANDO="$KOMMANDO$FOLG --fra-stdin $PROSJEKT --storrelse $STORRELSE"

echo "== Sender zip-fila til $BRUKER@$VM: $KOMMANDO"
ssh "$BRUKER@$VM" "$KOMMANDO" < "$ZIP"
