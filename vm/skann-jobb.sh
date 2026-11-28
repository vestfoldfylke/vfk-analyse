#!/usr/bin/env bash
# skann-jobb.sh — kjører vfk-analyse mot én jobb i /srv/jobber, på vegne av
# brukeren som eier jobben. Startes av gjennomgang.sh via sudo.
#
# Bruk:  sudo /opt/vfk-analyse/vm/skann-jobb.sh <jobb-id> <kodemappe> <mottak|egen>
#
# Hvorfor sudo og ikke docker-gruppa: medlemskap i docker-gruppa er i praksis
# root på verten, og Claude Code kjører som brukeren. Dette skriptet er det
# eneste brukerne får kjøre som root, og det godtar bare stier under brukerens
# egen jobbmappe. Containeren kjører med brukerens uid, så den kan aldri lese
# eller skrive mer enn brukeren selv kan.
#
# Skriver stien til utmappa som siste linje på stdout.

set -euo pipefail

feil() { echo "FEIL: $*" >&2; exit 2; }

BRUKER="${SUDO_USER:-}"
[ -n "$BRUKER" ] && [ "$BRUKER" != root ] || feil "skal startes med sudo av en vanlig bruker."
[ $# -eq 3 ] || feil "bruk: skann-jobb.sh <jobb-id> <kodemappe> <mottak|egen>"

JOBB_ID="$1"
NAVN="$2"
MODUS="$3"

# Bare enkle navn. Ingen skråstreker, ingen .. — da kan ikke stien peke ut av
# jobbmappa.
[[ "$JOBB_ID" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || feil "ugyldig jobb-id '$JOBB_ID'."
[[ "$NAVN" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || feil "ugyldig mappenavn '$NAVN'."
case "$MODUS" in mottak|egen) ;; *) feil "modus må være mottak eller egen." ;; esac

ROT="/srv/jobber/$BRUKER"
JOBB="$ROT/$JOBB_ID"
KODE="$JOBB/$NAVN"

# Brukeren styrer innholdet i jobbmappa. En symlenke her ville fått root til
# å montere en vilkårlig mappe, så begge må være ekte mapper som ligger
# der de sier de ligger.
for d in "$JOBB" "$KODE"; do
    [ -d "$d" ] && [ ! -L "$d" ] || feil "'$d' finnes ikke eller er en symlenke."
done
[ "$(realpath "$KODE")" = "$KODE" ] || feil "'$KODE' peker et annet sted."
[ "$(stat -c %U "$JOBB")" = "$BRUKER" ] || feil "jobben eies ikke av $BRUKER."

# Utmappa lages av brukeren selv, ikke av root, så en plantet symlenke ikke
# gir root-skrivetilgang noe sted.
TS="$(date +%Y-%m-%d-%H%M)"
UT="$JOBB/analyse-ut/$NAVN-$MODUS-$TS"
sudo -u "$BRUKER" mkdir -p "$UT"
[ "$(realpath "$UT")" = "$UT" ] || feil "'$UT' peker et annet sted."

# Én skanning om gangen. Hver tar 2 CPU og 4 GB; flere samtidig gir bare
# lengre kjøretid for alle. Claude-delen av jobbene går fortsatt parallelt.
export VFK_ANALYSE_USER="$(id -u "$BRUKER"):$(id -g "$BRUKER")"
exec flock /run/lock/vfk-skann.lock \
    /opt/vfk-analyse/kjor-analyse.sh --modus "$MODUS" --sensur-kode "$KODE" "$UT"
