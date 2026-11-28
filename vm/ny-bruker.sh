#!/usr/bin/env bash
# ny-bruker.sh — gir en kollega tilgang til den delte analyse-VM-en.
#
# Bruk:  sudo /opt/vfk-analyse/vm/ny-bruker.sh <brukernavn> <e-post> <fil-med-offentlig-ssh-nøkkel>
#
# Hver bruker logger inn i Claude Code med egen konto etterpaa (claude, /login).
# Kontoer skal ikke deles — både av lisenshensyn og for sporbarhet.

set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Kjør med sudo." >&2; exit 1; }
[ $# -eq 3 ] || { echo "Bruk: $(basename "$0") <brukernavn> <e-post> <ssh-nøkkelfil>" >&2; exit 2; }

B="$1"; EPOST="$2"; NOKKEL="$3"
[[ "$B" =~ ^[a-z][a-z0-9_-]*$ ]] || { echo "FEIL: ugyldig brukernavn." >&2; exit 2; }
[ -f "$NOKKEL" ] || { echo "FEIL: fant ikke $NOKKEL." >&2; exit 2; }

id "$B" >/dev/null 2>&1 || adduser --disabled-password --gecos "" "$B"
usermod -aG vfkanalyse "$B"

H="$(getent passwd "$B" | cut -d: -f6)"
install -d -m 0700 -o "$B" -g "$B" "$H/.ssh" "$H/.claude" "$H/.claude/skills"
install -m 0600 -o "$B" -g "$B" "$NOKKEL" "$H/.ssh/authorized_keys"
ln -sfn /opt/vfk-analyse/skill/vfk-kodegjennomgang "$H/.claude/skills/vfk-kodegjennomgang"
chown -h "$B:$B" "$H/.claude/skills/vfk-kodegjennomgang"

# Jobbmappa og innboksen er private: andre brukere skal ikke se kode eller
# rapporter. Begge ligger på /srv (disk 2), som holdes utenfor backup.
install -d -m 0700 -o "$B" -g "$B" "/srv/jobber/$B" "/srv/inn/$B"

# ~/inn er en lenke til innboksen, så brukerne kan skrive scp ... :~/inn/.
# En ekte mappe fra en eldre versjon av skriptet flyttes over først.
if [ -d "$H/inn" ] && [ ! -L "$H/inn" ]; then
    find "$H/inn" -mindepth 1 -maxdepth 1 -exec mv -t "/srv/inn/$B" {} +
    rmdir "$H/inn"
fi
ln -sfn "/srv/inn/$B" "$H/inn"
chown -h "$B:$B" "$H/inn"

sed -i "/^$B[[:space:]]/d" /etc/vfk-analyse/brukere
printf '%s %s\n' "$B" "$EPOST" >> /etc/vfk-analyse/brukere

echo "OK: $B ($EPOST). Be brukeren logge inn med ssh og kjøre 'claude' én gang for å logge inn."
