#!/usr/bin/env bash
# installer.sh — gjør en ny Ubuntu 26.04-VM om til den delte analyse-VM-en.
# Kan kjøres på nytt: det oppdaterer filer, skill og image uten å røre
# brukerne eller jobbene deres.
#
# Bruk (som root, fra kopien av repoet):
#   sudo bash vm/installer.sh [sti-til-skill]
#
# Uten argument brukes skill/vfk-kodegjennomgang i repoet. Argumentet kan
# være en annen skill-mappe eller en pakket .skill-fil (zip).
#
# Forutsetter nett ut under installasjon og bygg. Adressene står i
# INSTALL.md, steg 1 (Nettverk).

set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Kjør med sudo." >&2; exit 1; }

KILDE="$(cd "$(dirname "$0")/.." && pwd -P)"
OPT=/opt/vfk-analyse
SKILL="${1:-$KILDE/skill/vfk-kodegjennomgang}"

echo "== Pakker"
apt-get update -q
apt-get install -y -q ca-certificates curl unzip jq git pandoc python3 util-linux

if ! command -v docker >/dev/null; then
    echo "== Docker"
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
        > /etc/apt/sources.list.d/docker.list
    apt-get update -q
    apt-get install -y -q docker-ce docker-ce-cli containerd.io
fi

echo "== Claude Code"
# Installeres én gang for alle, i /usr/local/bin. Autooppdatering er slått av
# i managed-settings.json; oppdater ved å kjøre installer.sh på nytt.
# Installasjonsskriptet nekter å kjøre under sudo, fordi det ellers havner i
# roots hjemmemappe i stedet for brukerens. Her er det nettopp det vi vil: det
# lastes ned som root og kopieres til /usr/local/bin. HOME settes eksplisitt så
# binaeren havner i /root/.local/bin uansett hvordan sudo er satt opp.
curl -fsSL https://claude.ai/install.sh | HOME=/root CLAUDE_INSTALL_ALLOW_SUDO=1 bash
install -m 0755 "$(readlink -f /root/.local/bin/claude)" /usr/local/bin/claude
install -d /etc/claude-code
install -m 0644 "$KILDE/vm/managed-settings.json" /etc/claude-code/managed-settings.json

echo "== vfk-analyse til $OPT"
install -d "$OPT" "$OPT/vm"
IMG="$KILDE/analyse-image"
install -m 0755 "$IMG"/kjor-analyse.sh "$IMG"/skann.sh "$IMG"/kodeskann.sh "$IMG"/hent-osv-db.sh "$OPT"/
install -m 0644 "$IMG"/Dockerfile "$IMG"/betterleaks.toml "$IMG"/README.md "$IMG"/*.py "$OPT"/
# gitleaks.toml ble erstattet av betterleaks.toml 2026-11-27.
rm -f "$OPT"/gitleaks.toml
# Egne regler med testfiler. Hele mappa byttes, så regler som er tatt ut av
# repoet ikke blir liggende igjen og kommer med i neste bygg.
rm -rf "$OPT/regler"
cp -r "$IMG/regler" "$OPT/regler"
chmod -R u=rwX,go=rX "$OPT/regler"
# rydd.sh hørte til et lokalt oppsett som er fjernet (2026-11-27).
rm -f "$OPT/rydd.sh"
install -m 0755 "$KILDE"/vm/*.sh "$KILDE"/vm/send-rapport.py "$OPT/vm/"
# Unntakene er lokal konfigurasjon fra 2026-11-27, se toppen av fila.
rm -f "$OPT/vm/trivyignore.yaml"
[ -f "$KILDE/vm/rapportmal.docx" ] && install -m 0644 "$KILDE/vm/rapportmal.docx" "$OPT/vm/"
ln -sf "$OPT/vm/gjennomgang.sh" /usr/local/bin/gjennomgang

echo "== Skill"
# Én felles kopi, symlenket inn hos hver bruker av ny-bruker.sh. Gamle filer
# fjernes først: unzip fjerner ikke filer som er tatt ut av ny versjon.
if [ -d "$SKILL" ]; then
    rm -rf "$OPT/skill"
    install -d "$OPT/skill"
    cp -r "$SKILL" "$OPT/skill/vfk-kodegjennomgang"
    chmod -R a+rX "$OPT/skill"
elif [ -f "$SKILL" ]; then
    rm -rf "$OPT/skill"
    install -d "$OPT/skill"
    unzip -q "$SKILL" -d "$OPT/skill"
    chmod -R a+rX "$OPT/skill"
else
    echo "ADVARSEL: fant ikke $SKILL — skillen er ikke oppdatert." >&2
fi
[ -f "$OPT/skill/vfk-kodegjennomgang/SKILL.md" ] \
    || { echo "FEIL: skillen mangler i $OPT/skill." >&2; exit 1; }

echo "== Konfigurasjon"
install -d /etc/vfk-analyse
# Eksisterende konfigurasjon og brukerliste overskrives ikke.
[ -f /etc/vfk-analyse/vfk-analyse.conf ] \
    || install -m 0644 "$KILDE/vm/vfk-analyse.conf" /etc/vfk-analyse/vfk-analyse.conf
[ -f /etc/vfk-analyse/brukere ] || printf '# brukernavn  e-postadresse\n' > /etc/vfk-analyse/brukere
[ -f /etc/vfk-analyse/trivyignore.yaml ] \
    || install -m 0644 "$KILDE/vm/trivyignore.yaml" /etc/vfk-analyse/trivyignore.yaml

groupadd -f vfkanalyse
install -d -m 0755 /srv/jobber /srv/inn

# Sudo-regelen er det eneste brukerne får kjøre som root, uten å oppgi
# passord. Skriptet godtar bare stier i brukerens egen jobbmappe.
#
# Regelen legges inn for hånd (se INSTALL.md, steg 6) og skrives aldri av
# dette skriptet. En ugyldig fil i /etc/sudoers.d kan stenge sudo helt, og
# Ubuntu 26.04 bruker sudo-rs, som ikke godtar alle tilvalg klassisk sudo
# godtar. Her sjekkes bare at regelen finnes og er gyldig.
SUDOERS=/etc/sudoers.d/vfk-analyse
if [ ! -f "$SUDOERS" ] || ! grep -q "$OPT/vm/skann-jobb.sh" "$SUDOERS"; then
    echo "FEIL: sudo-regelen mangler i $SUDOERS." >&2
    echo "      Legg den inn med 'sudo visudo -f $SUDOERS' (se INSTALL.md, steg 6)" >&2
    echo "      og kjør installer.sh på nytt." >&2
    exit 1
fi
visudo -cf "$SUDOERS" >/dev/null || { echo "FEIL: $SUDOERS er ugyldig." >&2; exit 1; }
chmod 0440 "$SUDOERS"
echo "sudo-regel OK"

echo "== Timere"
cat > /etc/systemd/system/vfk-analyse-bygg.service <<EOF
[Unit]
Description=Bygg vfk-analyse på nytt (fersk trivy-database)
[Service]
Type=oneshot
WorkingDirectory=$OPT
# --no-cache: ellers gjenbrukes laget med trivy-databasen når grunnimaget er
# uendret, og databasen blir aldri fornyet.
ExecStart=/usr/bin/docker build --pull --no-cache -t vfk-analyse:1.0 .
ExecStartPost=/usr/bin/docker image prune -f
# Byggcachen fra forrige maaned blir liggende etter et --no-cache-bygg.
ExecStartPost=/usr/bin/docker builder prune -f
EOF
cat > /etc/systemd/system/vfk-analyse-bygg.timer <<EOF
[Unit]
Description=Maanedlig bygg av vfk-analyse
[Timer]
OnCalendar=monthly
Persistent=true
[Install]
WantedBy=timers.target
EOF
cat > /etc/systemd/system/vfk-analyse-rydd.service <<'EOF'
[Unit]
Description=Slett gamle jobber i /srv/jobber og glemt kode i /srv/inn
[Service]
Type=oneshot
ExecStart=/bin/sh -c '. /etc/vfk-analyse/vfk-analyse.conf; find /srv/jobber /srv/inn -mindepth 2 -maxdepth 2 -mtime +"$${BEHOLD_DAGER:-30}" -exec rm -rf {} +'
EOF
cat > /etc/systemd/system/vfk-analyse-rydd.timer <<'EOF'
[Unit]
Description=Daglig opprydding av gamle jobber
[Timer]
OnCalendar=daily
Persistent=true
[Install]
WantedBy=timers.target
EOF
cat > /etc/systemd/system/vfk-analyse-status.service <<EOF
[Unit]
Description=Daglig helsesjekk av vfk-analyse, e-post ved avvik
[Service]
Type=oneshot
ExecStart=$OPT/vm/status-rapport.sh
EOF
# Klokka 07, etter at nattens rydding og et eventuelt maanedsbygg er ferdig.
cat > /etc/systemd/system/vfk-analyse-status.timer <<'EOF'
[Unit]
Description=Daglig helsesjekk av vfk-analyse
[Timer]
OnCalendar=*-*-* 07:00
Persistent=true
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now vfk-analyse-bygg.timer vfk-analyse-rydd.timer vfk-analyse-status.timer
grep -q '^STATUS_TIL=.' /etc/vfk-analyse/vfk-analyse.conf \
    || echo "ADVARSEL: STATUS_TIL er tom i /etc/vfk-analyse/vfk-analyse.conf. Helsesjekken sender ingenting." >&2

echo "== Bygger imaget (tar noen minutter)"
# Same build as the monthly timer. With cache, the apt-get upgrade layer is
# reused, and the health check reports vulnerabilities that are already fixed.
( cd "$OPT" && docker build --pull --no-cache -t vfk-analyse:1.0 . )
docker image prune -f >/dev/null
docker builder prune -f >/dev/null

echo
echo "Ferdig. Neste steg:"
echo "  1. Sjekk SMTP og STATUS_TIL i /etc/vfk-analyse/vfk-analyse.conf"
echo "  2. Legg til brukere:  sudo $OPT/vm/ny-bruker.sh <brukernavn> <e-post> <ssh-nøkkelfil>"
