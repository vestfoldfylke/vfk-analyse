#!/usr/bin/env bash
# status-rapport.sh — daglig helsesjekk av den delte analyse-VM-en.
# Sender e-post til STATUS_TIL ved avvik, og en full ukestatus hver mandag, så
# det synes at sjekken selv lever. Kjores av vfk-analyse-status.timer.
#
# Bruk:  sudo /opt/vfk-analyse/vm/status-rapport.sh [--tving]
#
#   --tving   Send full rapport nå, selv om alt er OK og det ikke er mandag.
#
# Avvik gir exit 0: ellers staar tjenesten som feilet til neste dag, og blir
# selv et avvik i neste rapport. Bare en e-post som ikke går ut gir exit 2.

set -uo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Kjør med sudo." >&2; exit 1; }

OPT=/opt/vfk-analyse
CONF=/etc/vfk-analyse/vfk-analyse.conf
IMAGE=vfk-analyse:1.0
# shellcheck source=/dev/null
. "$CONF"
[ -n "${STATUS_TIL:-}" ] || { echo "FEIL: STATUS_TIL mangler i $CONF." >&2; exit 2; }
MIN_LEDIG=${MIN_LEDIG_PST:-15}
VERT=$(hostname -s | tr '[:lower:]' '[:upper:]')
NAA=$(date +%s)

linjer=()   # alle sjekker, vises i rapporten
info=()     # bare i mandagsrapporten (og med --tving)
avvik=()    # noe her gjør at e-posten går ut i dag
sjekk() {
    linjer+=("$(printf '%-7s%s' "$1" "$2")")
    [ "$1" = OK ] || avvik+=("$2")
}
alder_min() {   # minutter siden et tidspunkt date forstaar, tom ved feil
    local t; t=$(date -d "$1" +%s 2>/dev/null) || return 0
    echo $(( (NAA - t) / 60 ))
}

# ------------------------------------------------------------- disk -------
# Med nofail i fstab starter VM-en også uten disk 2. Da havner innsendt kode
# på rotdisken, som er med i Veeam-backupen, uten at noe annet sier fra.
if mountpoint -q /srv; then
    sjekk OK "Disk 2 er montert på /srv"
else
    sjekk AVVIK "Disk 2 er IKKE montert på /srv: innsendt kode havner på rotdisken og i backupen"
fi

for m in / /srv; do
    brukt=$(df --output=pcent "$m" | tail -1 | tr -dc 0-9)
    ledig=$(df -h --output=avail "$m" | tail -1 | tr -d ' ')
    [ $((100 - brukt)) -ge "$MIN_LEDIG" ] && s=OK || s=AVVIK
    sjekk $s "Disk $m: $ledig ledig ($((100 - brukt)) %)"
done

# ------------------------------------------------------------ tjenester ---
if systemctl is-active -q docker; then
    sjekk OK "Docker kjører"
else
    sjekk AVVIK "Docker kjører ikke ($(systemctl is-active docker))"
fi

for t in bygg rydd; do
    e=vfk-analyse-$t
    aktiv=$(systemctl is-active "$e.timer")
    resultat=$(systemctl show "$e.service" -p Result --value)
    sist=$(systemctl show "$e.timer" -p LastTriggerUSec --value)
    [ "$aktiv" = active ] && [ "$resultat" = success ] && s=OK || s=AVVIK
    sjekk $s "Timer $e: $aktiv, sist kjørt ${sist:-aldri} ($resultat)"
done

feilede=$(systemctl list-units --failed --no-legend --plain | awk '{print $1}' | paste -sd' ')
if [ -z "$feilede" ]; then
    sjekk OK "Ingen feilede systemd-enheter"
else
    sjekk AVVIK "Feilede systemd-enheter: $feilede"
fi

# Klokka styres av chrony mot en intern kilde, satt opp for hånd.
leap=$(chronyc -n tracking 2>/dev/null | awk -F' *: *' '/^Leap status/ {print $2}')
kilde=$(chronyc -n tracking 2>/dev/null | awk -F' *: *' '/^Reference ID/ {print $2}')
[ "$leap" = Normal ] && s=OK || s=AVVIK
sjekk $s "Klokka: ${leap:-chronyc svarer ikke}${kilde:+, kilde $kilde}"

# ---------------------------------------------------------------- jobber ---
# Hver jobb har flere prosesser med samme kommandolinje (subshells), derfor
# sort -u på jobb-id. Jobb-id er feltet rett etter --_kjor, så nye
# argumenter bakerst ikke flytter den.
grense=$(( ${CLAUDE_TIMEOUT_MIN:-60} + 120 ))
heng=$(ps -eo etimes=,args= \
    | awk -v g=$((grense * 60)) '/ --_kjor / && $1 > g {for (i = 2; i < NF; i++) if ($i == "--_kjor") {print $(i+1); break}}' \
    | sort -u | paste -sd' ')
if [ -z "$heng" ]; then
    sjekk OK "Ingen jobber har kjørt over $grense min"
else
    sjekk AVVIK "Jobber som har kjørt over $grense min: $heng"
fi

# kjor-analyse.sh stopper skanningen etter 30 minutter og sensureringen
# etter 10, med docker kill. En container som likevel lever, holder
# skannelåsen og blokkerer alle nye jobber, så det sjekkes her.
lange=()
for id in $(docker ps -q --filter ancestor="$IMAGE" 2>/dev/null); do
    min=$(alder_min "$(docker inspect -f '{{.State.StartedAt}}' "$id")")
    [ -n "$min" ] && [ "$min" -gt 45 ] && lange+=("$id ($min min)")
done
if [ ${#lange[@]} -eq 0 ]; then
    sjekk OK "Ingen skannecontainere har kjørt over 45 min"
else
    sjekk AVVIK "Skannecontainere som har kjørt over 45 min: ${lange[*]}"
fi

# --------------------------------------------------------------- imaget ---
# Analysen kjører uten nett, så sårbarhetsdatabasen er like gammel som
# imaget. Bygget den 1. i maaneden skal holde den under 35 dager.
if meta=$(docker run --rm --network none --entrypoint cat "$IMAGE" \
        /opt/trivy-cache/db/metadata.json 2>&1); then
    min=$(alder_min "$(jq -r '.UpdatedAt // empty' <<<"$meta" 2>/dev/null)")
    if [ -z "$min" ]; then
        sjekk AVVIK "Saarbarhetsdatabasen: fant ikke UpdatedAt i metadata.json"
    else
        dager=$((min / 1440))
        [ "$dager" -le 35 ] && s=OK || s=AVVIK
        sjekk $s "Saarbarhetsdatabasen: $dager dager gammel"
    fi
else
    sjekk AVVIK "Saarbarhetsdatabasen: kunne ikke leses fra $IMAGE: $(tail -1 <<<"$meta")"
fi

# ---------------------------------------------------- skill og brukere ----
SKILLDIR=$OPT/skill/vfk-kodegjennomgang
if [ -f "$SKILLDIR/SKILL.md" ]; then
    n=$(find "$SKILLDIR/references" -name '*.md' 2>/dev/null | wc -l)
    [ "$n" -gt 0 ] && s=OK || s=AVVIK
    sjekk $s "Skillen: SKILL.md og $n referansefiler"
else
    sjekk AVVIK "Skillen mangler i $SKILLDIR"
fi

# Det som må være på plass for at en bruker skal få en rapport. Etter en
# restore fra Veeam mangler typisk mappene på disk 2.
antall=0
mangler=()
while read -r b _; do
    case "$b" in ''|'#'*) continue ;; esac
    antall=$((antall + 1))
    h=$(getent passwd "$b" | cut -d: -f6)
    if [ -z "$h" ]; then mangler+=("$b: kontoen finnes ikke"); continue; fi
    [ -f "$h/.claude/skills/vfk-kodegjennomgang/SKILL.md" ] || mangler+=("$b: skill-lenken")
    [ -d "/srv/jobber/$b" ] && [ -d "/srv/inn/$b" ] || mangler+=("$b: jobbmappe eller innboks")
done < /etc/vfk-analyse/brukere
if [ ${#mangler[@]} -eq 0 ]; then
    sjekk OK "Brukere: $antall, alle har skill, jobbmappe og innboks"
else
    sjekk AVVIK "Brukere: $(printf '%s; ' "${mangler[@]}" | sed 's/; $//')"
fi

# ------------------------------------------------------ oppdateringer ---
# Automatiske sikkerhetsoppdateringer. Et blokkert apt-speil gjør at apt update
# feiler uten å si fra, og da har unattended-upgrades ingenting nytt å installere.
alder_t() { [ -e "$1" ] && echo $(( (NAA - $(stat -c %Y "$1")) / 3600 )); }
UU=0; eval "$(apt-config shell UU APT::Periodic::Unattended-Upgrade)"
upd=$(alder_t /var/lib/apt/periodic/update-success-stamp)
uul=$(alder_t /var/log/unattended-upgrades/unattended-upgrades.log)
if [ "$UU" != 1 ]; then
    sjekk AVVIK "Automatiske oppdateringer: slått av (APT::Periodic::Unattended-Upgrade er ikke 1)"
else
    [ -n "$upd" ] && [ "$upd" -le 72 ] && [ -n "$uul" ] && [ "$uul" -le 72 ] && s=OK || s=AVVIK
    sjekk $s "Automatiske oppdateringer: apt update OK for ${upd:-?} t siden, unattended-upgrades kjørt for ${uul:-?} t siden"
fi

# ------------------------------------------------------------------ info ---
if [ -f /var/run/reboot-required ]; then
    info+=("Venter på omstart etter oppdatering: $(sort -u /var/run/reboot-required.pkgs 2>/dev/null | paste -sd' ')")
else
    info+=("Venter ikke på omstart")
fi

# ------------------------------------------- mandag: saarbarhetsskann ---
# Fast linjeformat, likt for alle Ubuntu-VM-ene som rapporterer på denne måten,
# så rapportene kan sammenlignes. Skanner imaget med en fersk database
# utenfra: databasen inne i imaget er like gammel som bygget.
TRIVY_IMAGE=aquasec/trivy:0.76.2   # samme versjon som TRIVY_VERSION i Dockerfile
TRIVY_CACHE=/srv/trivy-cache
TPL=$'{{- range . }}{{- $t := .Target }}{{- range .Vulnerabilities }}{{ .Severity }}  {{ .VulnerabilityID }}  {{ .PkgName }} {{ .InstalledVersion }} -> {{ .FixedVersion }}  ({{ $t }})\n{{ end }}{{ end }}'
if [ "$(date +%u)" = 1 ] || [ "${1:-}" = --tving ]; then
    info+=("Pakker som venter på oppdatering: $(apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null | grep -c '^Inst ')")

    install -d "$TRIVY_CACHE"
    docker pull -q "$TRIVY_IMAGE" >/dev/null 2>&1   # holder nedlastingslinjer ute av rapporten
    skann=(); funn=0; feil=""
    skann+=("" "== $IMAGE")
    # Vurderte unntak med utlopsdato, se toppen av trivyignore.yaml. Lokal
    # konfigurasjon, som vfk-analyse.conf; installer.sh overskriver den ikke.
    unntak=(); UNNTAK=/etc/vfk-analyse/trivyignore.yaml
    if [ -f "$UNNTAK" ]; then
        unntak=(-v "$UNNTAK":/unntak.yaml:ro)
        info+=("Unntak i skannet: $(grep -c '^  - id:' "$UNNTAK") vurderte funn i $UNNTAK, utloper $(grep -m1 -oE '^ +expired_at: [0-9-]+' "$UNNTAK" | awk '{print $2}')")
    fi
    err=$(mktemp)
    if ut=$(docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$TRIVY_CACHE":/root/.cache "${unntak[@]}" \
            "$TRIVY_IMAGE" image --quiet --severity HIGH,CRITICAL --ignore-unfixed \
            ${unntak[0]:+--ignorefile /unntak.yaml} \
            --format template --template "$TPL" "$IMAGE" 2>"$err"); then
        if [ -n "$ut" ]; then
            skann+=("$ut"); funn=$(grep -c . <<<"$ut")
        else
            skann+=("Ingen HIGH/CRITICAL med fiks.")
        fi
    else
        feil=$(tail -n 5 "$err"); skann+=("(skann feilet)" "$feil")
    fi
    rm -f "$err"
    if [ -n "$feil" ]; then
        sjekk AVVIK "Saarbarhetsskann av $IMAGE feilet: $(tail -1 <<<"$feil")"
    elif [ "$funn" -gt 0 ]; then
        sjekk AVVIK "Saarbarheter: $funn HIGH/CRITICAL med fiks i $IMAGE"
    else
        sjekk OK "Saarbarheter: ingen HIGH/CRITICAL med fiks i $IMAGE"
    fi
    info+=("" "Saarbarheter (HIGH og CRITICAL som har en fiks):"
           "ALVORLIGHET  ID  pakke installert -> fikset i  (hvor i imaget)" "${skann[@]}")
fi
info+=("Claude Code: $(/usr/local/bin/claude --version 2>/dev/null | head -1)")
info+=("Imaget bygget: $(docker image inspect -f '{{.Created}}' "$IMAGE" 2>/dev/null | cut -c1-10)")

# Jobb-id begynner med tidspunktet, så en tekstsammenligning holder.
fra=$(date -d '7 days ago' +%Y%m%d-%H%M%S)
jobber=0
feilet=()
uten_epost=()
for j in /srv/jobber/*/*/; do
    [ -d "$j" ] || continue
    id=$(basename "$j")
    [[ "$id" > "$fra" ]] || continue
    jobber=$((jobber + 1))
    b=$(basename "$(dirname "$j")")
    if [ ! -f "$j/epost.txt" ]; then
        uten_epost+=("$b/$id")
    elif head -1 "$j/epost.txt" | grep -q ' feilet: '; then
        feilet+=("$b/$id")
    fi
done
info+=("Jobber siste 7 dager: $jobber, herav ${#feilet[@]} feilet og ${#uten_epost[@]} uten e-post (kjører eller avbrutt)")
for j in "${feilet[@]}"; do info+=("  feilet: $j"); done
for j in "${uten_epost[@]}"; do info+=("  uten e-post: $j"); done

info+=("" "Plass brukt av Docker:")
while read -r l; do info+=("  $l"); done < <(docker system df --format '{{.Type}}: {{.Size}}, kan frigjores: {{.Reclaimable}}' 2>/dev/null)
info+=("Plass per bruker i /srv/jobber:")
while read -r l; do info+=("  $l"); done < <(du -sh /srv/jobber/* 2>/dev/null | sort -h)

# ---------------------------------------------------------------- e-post ---
echo "${#linjer[@]} sjekker, ${#avvik[@]} avvik"
if [ ${#avvik[@]} -eq 0 ] && [ "$(date +%u)" != 1 ] && [ "${1:-}" != --tving ]; then
    exit 0
fi

if [ ${#avvik[@]} -gt 0 ]; then
    EMNE="[$VERT] AVVIK: ${avvik[0]}"
    [ ${#avvik[@]} -gt 1 ] && EMNE="$EMNE (+$(( ${#avvik[@]} - 1 )) til)"
else
    EMNE="[$VERT] Ukestatus: alt OK"
fi

TEKST=$(mktemp)
trap 'rm -f "$TEKST"' EXIT
printf '%s\n' "${linjer[@]}" "" "${info[@]}" "" "Sendt fra $VERT av $0" > "$TEKST"

if "$OPT/vm/send-rapport.py" --til "$STATUS_TIL" --emne "$EMNE" --tekst "$TEKST"; then
    echo "Sendt: $EMNE"
else
    echo "FEIL: e-post ble ikke sendt" >&2
    exit 2
fi
