# Drift og vedlikehold av den delte analyse-VM-en

For deg som drifter VM-en. Installasjon står i [INSTALL.md](INSTALL.md), og
brukerveiledningen i [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md).

---

## Kortversjon

| Hva | Hvor ofte | Hvordan |
|---|---|---|
| Sikkerhetsoppdateringer av OS | Automatisk, daglig | `unattended-upgrades` |
| Omstart etter kjerneoppdatering | Ved behov | [Omstart](#omstart) |
| Nytt image med fersk sårbarhetsdatabase | Automatisk, månedlig | `vfk-analyse-bygg.timer` |
| Sletting av jobber og glemt kode i innboksene eldre enn 30 dager | Automatisk, daglig | `vfk-analyse-rydd.timer` |
| Helsesjekk med e-post ved avvik, ukestatus mandag | Automatisk, daglig kl. 07 | `vfk-analyse-status.timer`, se [Helsesjekk](#helsesjekk) |
| Sjekk disk-modus i vSphere og Veeam-jobben | Månedlig | [Manuelt hver måned](#manuelt-hver-måned) |
| Ny bruker / bruker slutter | Ved behov | [Brukere](#brukere) |
| Ny versjon av skillen | Ved behov | [Oppdatere skillen](#oppdatere-skillen) |
| Oppdatere Claude Code | Kvartalsvis | [Oppdatere Claude Code](#oppdatere-claude-code) |
| Oppdatere betterleaks, opengrep, trivy og osv-scanner | Halvårlig | [Oppdatere verktøyversjoner](#oppdatere-verktøyversjoner) |
| Vurdere unntakene i `trivyignore.yaml` | Når de går ut (`expired_at` i fila) | [Helsesjekk](#helsesjekk) |

---

## Hvor ting ligger

| Sti | Innhold | Eier |
|---|---|---|
| `/opt/vfk-analyse/` | `Dockerfile`, skanne- og hjelpeskript (`kjor-analyse.sh`, `skann.sh`, `sensur.py` m.fl.), `betterleaks.toml` og egne regler i `regler/` | root, overskrives av `installer.sh` |
| `/opt/vfk-analyse/vm/` | `gjennomgang.sh`, `skann-jobb.sh`, `send-rapport.py`, `ny-bruker.sh`, `status-rapport.sh`, `installer.sh`, og `rapportmal.docx` hvis den er lagt inn | root |
| `/opt/vfk-analyse/skill/vfk-kodegjennomgang/` | Skillen, felles for alle | root, overskrives av `installer.sh` |
| `/etc/vfk-analyse/vfk-analyse.conf` | SMTP, modell, tidsgrenser, oppbevaringstid | root, røres ikke av `installer.sh` |
| `/etc/vfk-analyse/brukere` | Brukernavn og e-postadresse, én per linje | root |
| `/etc/vfk-analyse/trivyignore.yaml` | Vurderte unntak for sårbarhetsskannet i helsesjekken, med utløpsdato | root, røres ikke av `installer.sh` etter første gang |
| `/etc/claude-code/managed-settings.json` | Sperrer i Claude Code for alle brukere | root, overskrives av `installer.sh` |
| `/etc/sudoers.d/vfk-analyse` | Gir gruppa `vfkanalyse` lov til å kjøre `skann-jobb.sh` | root, lagt inn for hånd med `visudo` (INSTALL.md, steg 6). `installer.sh` sjekker den, men skriver den aldri |
| `/usr/local/bin/claude` | Claude Code, felles binær | root |
| `/usr/local/bin/gjennomgang` | Symlenke til `gjennomgang.sh` | root |
| `/srv/jobber/<bruker>/` | Brukerens jobber, privat (0700) | brukeren |
| `/srv/inn/<bruker>/` | Innboks: der brukeren legger kode før en gjennomgang. `~/inn` er en lenke hit | brukeren |
| `/home/<bruker>/.claude/` | Brukerens Claude-innlogging og lenke til skillen | brukeren |

En jobbmappe ser slik ut:

```text
/srv/jobber/ola/20261028-104512-MinApp/
├── MinApp/                     koden (slettes når jobben er ferdig)
├── vfk-analyse -> /opt/vfk-analyse
├── analyse-ut/
│   └── MinApp-mottak-2026-10-28-1045/
│       ├── skann-sammendrag.txt
│       ├── skann-logg.txt
│       ├── betterleaks.json  opengrep.json  trivy.json  osv.json
│       ├── innsending-merknader.txt   hva som ble renset før Claude Code (se under)
│       ├── sensurert.txt   hvilke hemmeligheter som er erstattet med [SENSURERT:<id>]
│       ├── sensur-logg.txt     utskriften fra sensureringen
│       ├── sensur-feilet.txt   bare hvis sensureringen feilet (da startes ikke Claude Code)
│       ├── claude-svar.txt     svaret fra Claude Code (JSON), og eventuelle feilmeldinger
│       ├── forbruk.txt         modeller, tokens, beregnet kostnad, runder og tid for jobben
│       ├── vurdering-<navn>-<dato>.md   rapporten (navnet settes av gjennomgang)
│       └── vurdering-<navn>-<dato>.docx
├── innsendt-git/               .git fra innsendingen, flyttet ut før Claude Code. Ikke sensurert
├── claude-oppsett-fra-innsending/   .claude/, .mcp.json, CLAUDE.md, CLAUDE.local.md fra koden, hvis de fantes
├── jobb-logg.txt               hele jobbens logg
└── epost.txt                   teksten som ble sendt
```

**Sensurering og rensing før Claude Code.** Claude Code kjører på selve VM-en
med brukerens innlogging, inne i den innsendte koden. Etter skanningen
erstattes hemmelighetene med `[SENSURERT:<id>]` i jobbkopien og i
resultatfilene (`sensur.py`, se [analyse-image/README.md](../analyse-image/README.md#resultater)).
Feiler det, stopper jobben før Claude Code. Deretter fjerner `gjennomgang.sh`
symlenker (unzip gjenoppretter dem, og de kan peke til f.eks.
`~/.claude/.credentials.json`), flytter `.git` ut av koden (historikken har
hemmelighetene i klartekst, og `.git/config` kan kjøre kommandoer), og
flytter `.claude/`, `.mcp.json`, `CLAUDE.md` og `CLAUDE.local.md` ut. Når rapporten er sendt,
slettes koden, `innsendt-git/` og `claude-oppsett-fra-innsending/`. Med
`--behold` blir alle tre liggende til jobben slettes: koden er da den
sensurerte kopien uten `.git`, mens `innsendt-git/` har historikken med
hemmelighetene i klartekst.
Claude startes i tillegg med `--setting-sources user`, så prosjektets egne
innstillinger ikke brukes. Det som ble gjort, står i `innsending-merknader.txt`
og i jobbloggen, og skillen tar det med i rapporten.

---

## Sikkerhetsmodellen

Det er nyttig å vite hvem som kan gjøre hva, særlig ved endringer.

| | Kan | Kan ikke |
|---|---|---|
| Bruker | Lese og skrive i egen hjemmemappe og egen jobbmappe. Kjøre `skann-jobb.sh` som root | Bruke `sudo` til noe annet. Bruke Docker. Se andres jobber |
| `skann-jobb.sh` | Starte en skanning av en mappe i brukerens egen jobbmappe | Godta symlenker, `..` eller stier utenfor jobbmappa |
| Skannecontaineren | Lese koden og skrive til resultatmappa, som brukeren | Nå nettverket. Skrive til eget filsystem. Bruke mer enn 2 CPU, 4 GB og 30 minutter |
| Claude Code i en jobb | Lese filer i koden og resultatmappa, skrive rapportfila, kjøre `jq`, `wc` og `ls` | Docker, sudo, nett, git, byggeverktøy (`npm`, `dotnet`, `pip` …). Lese innloggingsfiler og SSH-nøkler. Bruke hooks, MCP-servere eller innstillinger fra innsendingen |

**Sperrene i Claude Code er rekkverk, ikke en sikkerhetsgrense.** Den egentlige
grensen er at brukerne, og dermed Claude, ikke har Docker eller root, og at VM-en
bare når de adressene som står i [INSTALL.md](INSTALL.md).

**Ikke legg noen i `docker`-gruppa,** heller ikke for å «teste raskt». Den gruppa
gir i praksis root på VM-en. Bruk `sudo docker` som `vfkadmin`.

**Svakheten i oppsettet:** VM-en rulles ikke tilbake etter hver innsending.
Claude Code leser innsendt kode som brukeren, på en maskin som brukes om igjen,
og det som ryddes er jobbmappa. Det er akseptabelt fordi innsendt kode bare
leses og aldri bygges eller kjøres, og fordi det som kan kjøre kommandoer
(`.git`, symlenker og Claude-oppsett fra koden) flyttes ut før Claude Code
starter. **Skal VM-en en gang bygge eller kjøre innsendte apper, holder ikke
dette oppsettet.** Da må også Claude Code kjøres i en engangscontainer per jobb.

---

## Brukere

### Legge til

Brukeren sender deg sin offentlige SSH-nøkkel (`id_ed25519.pub`, aldri fila uten
`.pub`). Legg den på VM-en og kjør:

```bash
sudo /opt/vfk-analyse/vm/ny-bruker.sh ola ola.nordmann@example.no ~/ola.pub
rm ~/ola.pub
```

Får du nøkkelen som tekst i stedet for fil, lagre den selv og kontroller den:

```bash
echo 'ssh-ed25519 AAAA... ola@PC' > ~/ola.pub
ssh-keygen -lf ~/ola.pub          # skal vise "256 SHA256:... (ED25519)"
```

Gir det «is not a public key file», se på fila med `cat -A ~/ola.pub`. Vanlige
årsaker:

- Brukeren sendte **fingeravtrykket** (`SHA256:...`) fra utskriften til
  `ssh-keygen`, ikke nøkkelen. Be om innholdet i `.pub`-fila.
- Teams eller Outlook har brutt linja eller lagt inn usynlige tegn (`M-BM-`).
- `^M` på slutten: fjern med `sed -i 's/\r$//' ~/ola.pub`.

Det enkleste er ofte å be om `.pub`-fila som vedlegg og kopiere den inn fra
egen PC: `scp .\id_ed25519.pub vfkadmin@analyse01:~/ola.pub`. Brukernavnet
står gjerne i kommentaren bak nøkkelen (`DOMENE\ola@PC` gir `ola`).

Send så [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md). Brukeren må logge inn i Claude
Code selv, med sin egen konto.

**Kontoer skal ikke deles,** verken Linux-kontoer eller Claude-kontoer. Det
handler både om lisensvilkår og om at rapporten skal kunne spores til den som
bestilte den.

### Bytte SSH-nøkkel eller e-postadresse

Kjør `ny-bruker.sh` på nytt med ny nøkkel og/eller adresse. **Det erstatter
`authorized_keys`**, så har brukeren flere nøkler, må alle ligge i fila du gir
skriptet.

### Fjerne

```bash
sudo pkill -u ola                     # avslutter eventuelle jobber
sudo deluser --remove-home ola
sudo rm -rf /srv/jobber/ola /srv/inn/ola
sudo sed -i '/^ola[[:space:]]/d' /etc/vfk-analyse/brukere
```

Claude-kontoen er knyttet til personen, ikke VM-en, og fjernes i
Anthropic-administrasjonen som en vanlig lisens.

### Se hvem som har tilgang

```bash
getent group vfkanalyse
cat /etc/vfk-analyse/brukere
```

Gå gjennom lista når noen slutter eller bytter rolle.

---

## Oppdateringer

All oppdatering av skript, skill, Claude Code og image går gjennom
`installer.sh`. Det rører ikke brukere, jobber eller konfigurasjonen i
`/etc/vfk-analyse/`.

**Ikke oppdater mens jobber kjører.** Sjekk først:

```bash
pgrep -af -- '--_kjor '
```

Tom utskrift betyr at ingen jobber kjører. (Prosessene heter
`/usr/local/bin/gjennomgang`, ikke `gjennomgang.sh`, fordi brukerne starter dem
via symlenken. Søk derfor på `--_kjor`.) Jobber startet med `--vent` kjører uten
`--_kjor` på kommandolinja, og vises bare med `pgrep -af 'gjennomgang .*--vent'`.
Helsesjekkens kontroll av jobber som henger ser dem heller ikke.

### Oppdatere skillen

Skillen ligger i `skill/vfk-kodegjennomgang` i repoet, og oppdateres sammen med
resten: kopier repoet inn på nytt og kjør `installer.sh`, som beskrevet i
[Oppdatere skriptene](#oppdatere-skriptene). Kontroller etterpå:

```bash
ls /opt/vfk-analyse/skill/vfk-kodegjennomgang/references
```

Den gamle skillen slettes før den nye pakkes ut. Brukerne har en symlenke til
den felles kopien, så alle får ny versjon samtidig.

Bruker noen også skillen på egen PC, må de oppdatere der også. Ellers får samme
kode ulike rapporter avhengig av hvor den ble vurdert.

**Test etter hver endring av skillen.** Kjør `gjennomgang` mot en kodebase
med kjent resultat og sammenlign med forrige rapport. Erfaringen fra
utviklingen av skillen er at små endringer i `SKILL.md` kan gjøre rapportene
merkbart tynnere uten at det er åpenbart. Se
[BAKGRUNN.md](../BAKGRUNN.md#kontrollpunkter-i-stedet-for-instruksjoner).

### Oppdatere skriptene

Send siste commit på nytt, slik som i [INSTALL.md steg 5](INSTALL.md#5-kopier-filene-til-vm-en),
og kjør `installer.sh`. Den gamle kopien slettes først, så ingen gamle filer
blir liggende igjen:

```powershell
git -C C:\Kode\vfk-analyse archive --format=tar.gz --prefix=vfk-analyse/ -o $env:TEMP\vfk-analyse.tar.gz HEAD
ssh vfkadmin@analyse01 "rm -rf ~/vfk-analyse"
scp $env:TEMP\vfk-analyse.tar.gz vfkadmin@analyse01:~/
```

```bash
tar -xzf ~/vfk-analyse.tar.gz -C ~ && rm ~/vfk-analyse.tar.gz && cd ~/vfk-analyse && sudo bash vm/installer.sh
```

Bare det som er committet, kommer med. Er endringene ikke committet, er de
heller ikke med.

Har du lagt inn en egen Word-mal (`vm/rapportmal.docx`), må den kopieres inn
igjen før `installer.sh`. Ellers beholdes den forrige i `/opt/vfk-analyse/vm/`.

**Én fil om gangen.** Er det bare ett skript som er endret, kan du bytte ut det
alene. Kopier til `vfkadmin`, ikke til din egen brukerkonto. Brukerne har bare
sudo for `skann-jobb.sh`, og kan ikke installere noe. Commit endringen først,
så det som installeres, er det samme som ligger i git. Fra Windows:

```powershell
scp C:\Kode\vfk-analyse\vm\gjennomgang.sh vfkadmin@analyse01:~/
```

På VM-en, som `vfkadmin`:

```bash
sudo install -m 0755 ~/gjennomgang.sh /opt/vfk-analyse/vm/gjennomgang.sh && rm ~/gjennomgang.sh
```

Tom utskrift betyr at det gikk bra. Samme mønster gjelder `skann-jobb.sh`,
`send-rapport.py`, `ny-bruker.sh` og `status-rapport.sh`. Kopien i `~/vfk-analyse` på VM-en blir da
eldre enn repoet. Det påvirker ikke drift, men send siste commit på nytt med `git archive` (se over) neste gang du
kjører `installer.sh`.

Endringer i `vfk-analyse.conf` og `trivyignore.yaml` i repoet tas **ikke** med
automatisk, fordi skriptet ikke overskriver eksisterende filer i
`/etc/vfk-analyse/`. Kommer det nye innstillinger eller unntak, legg dem inn for
hånd. Mangler en innstilling, brukes standardverdien.

### Oppdatere Claude Code

Automatisk oppdatering er slått av i `managed-settings.json`, slik at alle
brukerne har samme versjon og en oppdatering ikke skjer midt i en jobb.
`installer.sh` henter siste versjon:

```bash
cd ~/vfk-analyse && sudo bash vm/installer.sh
claude --version
```

Kjør en testgjennomgang etterpå.

### Oppdatere verktøyversjoner

betterleaks, opengrep, trivy, osv-scanner og regelsettet fra Semgrep er låst med `ARG` øverst
i `Dockerfile`, binærfilene også med SHA-256. **De oppdateres bevisst og planlagt, ikke tilfeldig**: en rapport
fra i dag og en fra om et år skal være sammenlignbare.

1. Finn gjeldende versjoner (lenkene står i [analyse-image/README.md](../analyse-image/README.md#versjoner)).
2. Endre `ARG`-verdiene i `analyse-image/Dockerfile` i repoet, også
   sjekksummene (se lenken over for hvor de står). Oppdateres trivy, endre også
   `TRIVY_IMAGE` i `vm/status-rapport.sh`.
3. Kopier inn og kjør `installer.sh` som over. Bygget skjer til slutt, uten
   cache.
4. Kjør en testgjennomgang og sjekk at `skann-sammendrag.txt` viser OK og de nye
   versjonene.
5. Fjern unntak i `/etc/vfk-analyse/trivyignore.yaml` som gjaldt den gamle
   versjonen, og kjør helsesjekken med `--tving` (se [Helsesjekk](#helsesjekk)).

Feiler bygget på nedlasting, er det nesten alltid et versjonsnummer eller et
filnavnmønster som har endret seg.

### Sårbarhetsdatabasen

Analysen kjører uten nett, så sårbarhetsdatabasene til trivy og osv-scanner er
like ferske som imaget. `vfk-analyse-bygg.timer` bygger imaget på nytt den
første i hver måned. Det henter nye databaser og nytt grunnimage, men **verktøyversjonene endres ikke**,
siden de er låst i `Dockerfile`. Bygget bruker `--no-cache`. Uten det gjenbrukes
laget med databasen når grunnimaget er uendret, og databasen fornyes ikke.

Bygge manuelt, for eksempel etter en kjent alvorlig sårbarhet:

```bash
sudo systemctl start vfk-analyse-bygg.service
journalctl -u vfk-analyse-bygg.service -n 50
```

Imaget har alltid taggen `vfk-analyse:1.0`. En jobb som kjører under bygget
fortsetter med det gamle imaget. Neste jobb får det nye.

### Operativsystemet

`unattended-upgrades` installerer sikkerhetsoppdateringer automatisk. Andre
oppdateringer tas manuelt, for eksempel kvartalsvis:

```bash
sudo apt update && sudo apt full-upgrade
```

Docker oppdateres her også. **En oppdatering av Docker restarter tjenesten og
avbryter skanninger som kjører.** Sjekk at ingen jobber kjører først.

### Omstart

```bash
[ -f /var/run/reboot-required ] && cat /var/run/reboot-required.pkgs
pgrep -af -- '--_kjor '                 # skal være tom
sudo reboot
```

Jobber som avbrytes av en omstart sender ingen feil-e-post. Brukeren må starte
jobben på nytt. Koden er allerede flyttet inn i jobbmappa, i
`/srv/jobber/<bruker>/<jobb>/<navn>/`. Ble jobben avbrutt før skanningen var
ferdig, kan brukeren gi den stien direkte til `gjennomgang`. Ble den avbrutt
senere (`innsending-merknader.txt` finnes i resultatmappa), er koden allerede
sensurert og uten `.git`. En ny gjennomgang av den kopien finner verken
hemmeligheter eller historikk, så koden må sendes inn på nytt fra PC-en.

---

## Helsesjekk

`vfk-analyse-status.timer` kjører `status-rapport.sh` hver dag kl. 07. Skriptet
sender e-post til `STATUS_TIL` når noe er galt, med det første avviket i
emnefeltet. Hver mandag kommer en full ukestatus selv om alt er OK. **Kommer det
ingen ukestatus på mandag, er det selve sjekken som har stoppet.**

| Sjekk | Avvik når |
|---|---|
| Disk 2 montert | `/srv` er ikke et eget filsystem. Med `nofail` starter VM-en uten disk 2, og da havner innsendt kode på rotdisken og i Veeam-backupen |
| Diskplass `/` og `/srv` | Under `MIN_LEDIG_PST` ledig |
| Docker | Tjenesten kjører ikke |
| Bygg- og rydde-timeren | Timeren er ikke aktiv, eller siste kjøring feilet |
| Systemd | En enhet står som feilet |
| Klokka | chrony er ikke synkronisert |
| Jobber som henger | En jobb har kjørt lenger enn `CLAUDE_TIMEOUT_MIN` + 120 minutter |
| Skannecontainere | En container fra `vfk-analyse:1.0` har kjørt over 45 minutter. Skal ikke skje: `kjor-analyse.sh` stopper skanningen etter 30 minutter og sensureringen etter 10. Stopp den med `sudo docker kill <id>` |
| Sårbarhetsdatabasen | trivy-databasen i imaget er eldre enn 35 dager |
| Skillen | `SKILL.md` eller referansefilene mangler |
| Brukere | En bruker i `/etc/vfk-analyse/brukere` mangler konto, skill-lenke, jobbmappe eller innboks |
| Automatiske oppdateringer | `unattended-upgrades` er slått av, eller siste vellykkede `apt update` eller kjøring er over 72 timer gammel |
| Sårbarheter (bare mandag) | Trivy med fersk database finner HIGH eller CRITICAL med fiks i `vfk-analyse:1.0`, eller skannet feilet |

Sårbarhetsskannet bruker `aquasec/trivy` i versjonen som står i `TRIVY_IMAGE`
øverst i `status-rapport.sh`, med databasen i `/srv/trivy-cache`. Den skal være
lik `TRIVY_VERSION` i `Dockerfile`, og må endres for hånd når trivy oppdateres.

Vurderte unntak står i `/etc/vfk-analyse/trivyignore.yaml`, med utløpsdato.
Den er lokal konfigurasjon: `installer.sh` legger den inn første gang fra
`vm/trivyignore.yaml` og overskriver den aldri. Går et unntak ut på dato,
vurder det på nytt og endre fila i `/etc`, ikke i repoet:

```bash
sudo nano /etc/vfk-analyse/trivyignore.yaml
sudo /opt/vfk-analyse/vm/status-rapport.sh --tving
```

Linja «Unntak i skannet» i rapporten viser antall unntak og første utløpsdato.
Unntakene som følger med i `vm/trivyignore.yaml`, gjelder bibliotekene betterleaks
er bygget med. Vurderingen og utløpsdatoene står i fila.

Funn i grunnimaget eller verktøyene fikses med et nytt bygg:
`sudo systemctl start vfk-analyse-bygg`.

Mandagsrapporten tar i tillegg med: om VM-en venter på omstart, hvor mange
pakker som venter på oppdatering, funnene fra sårbarhetsskannet, versjonen av
Claude Code, når imaget ble bygget, jobber siste 7 dager (med feilede og
avbrutte), plass brukt av Docker og plass per bruker.

Sende rapporten nå, for eksempel etter en endring:

```bash
sudo /opt/vfk-analyse/vm/status-rapport.sh --tving
journalctl -u vfk-analyse-status.service -n 20    # siste kjøringer
```

Avvik gir ikke feilet tjeneste. Står `vfk-analyse-status.service` som feilet,
gikk ikke e-posten ut, eller `STATUS_TIL` er tom. Se journalen.

### Manuelt hver måned

To ting kan ikke sjekkes fra innsiden av VM-en:

- **Disk-modusen i vSphere.** Disk 2 skal stå som *Independent – Persistent*.
  Se [Backup og gjenoppretting](#backup-og-gjenoppretting).
- **Veeam-jobben.** Siste kjøring OK, og disk 2 hoppet over.

### Når noe er galt

```bash
systemctl list-timers 'vfk-analyse*'                     # siste og neste kjøring
systemctl status vfk-analyse-bygg.service --no-pager     # forrige bygg OK?
journalctl -u vfk-analyse-bygg.service -n 50             # hvorfor bygget feilet
sudo docker ps                                           # skannecontainere som henger
df -h / /srv
```

---

## Feilsøking

Start alltid med jobbens egen logg:

```bash
sudo ls -t /srv/jobber/<bruker>/                      # nyeste jobb øverst
sudo cat /srv/jobber/<bruker>/<jobb>/jobb-logg.txt
```

I resultatmappa ligger `skann-logg.txt` (skanningen), `sensur-logg.txt`
(sensureringen) og `claude-svar.txt` (Claude). Feiler Claude-steget, inneholder «FEILET»-e-posten de siste 40 linjene
fra `claude-svar.txt`.

| Symptom | Sannsynlig årsak | Løsning |
|---|---|---|
| Brukeren får «FEILET»-e-post: «skanningen feilet» | Docker kjører ikke, eller imaget mangler | `systemctl status docker`, `sudo docker images vfk-analyse` |
| «FEILET»: «sensureringen av hemmeligheter feilet» | `sensur.py` fant verdier igjen etter sensureringen, krasjet eller brukte over 10 minutter. Claude Code er ikke startet | Les `sensur-logg.txt` i resultatmappa (viser fil og regel, aldri verdien). Koden og resultatfilene kan ha hemmeligheter i klartekst. Slett jobben når feilen er forstått (`sudo rm -rf /srv/jobber/<bruker>/<jobb>`), og be brukeren sende inn koden på nytt fra PC-en |
| Et verktøy står som `FEILET` i `skann-sammendrag.txt` | Se `skann-logg.txt`. Ofte rettigheter i imaget eller en ødelagt kodebase | Se [INSTALL.md](INSTALL.md), feilsøking |
| `gjennomgang` stopper før start: «Claude Code svarte ikke som forventet» | Sjekken før skanningen fikk feil svar: ikke innlogget, kvoten brukt opp, ukjent modell i `--modell` eller `CLAUDE_MODELL`, eller `api.anthropic.com` er blokkert | Meldingen viser svaret fra Claude Code. Svarer den ikke innen 2 minutter, sjekk brannmuren |
| «Claude Code avsluttet med feil (kode …)» | Kvoten tok slutt midt i jobben, innloggingen gikk ut, eller nettet falt ut | «Sannsynlig årsak» øverst i e-posten, ellers `claude-svar.txt` |
| «... brukte mer enn 60 minutter» | Stor kodebase | Øk `CLAUDE_TIMEOUT_MIN`, eller be brukeren avgrense innsendingen |
| «skrev ingen rapportfil» | Skillen ble ikke brukt | Sjekk at `~/.claude/skills/vfk-kodegjennomgang` er en gyldig lenke. Kjør `ny-bruker.sh` på nytt |
| Ingen e-post i det hele tatt, heller ikke feil-e-post | SMTP | `jobb-logg.txt` har meldingen fra `send-rapport.py`. Se [INSTALL.md](INSTALL.md) |
| Rapporten ser grei ut, men mangler dekningstall og skanneresultater | Skillen er ikke lastet | Som «skrev ingen rapportfil» |
| Jobber står i kø lenge | Én skanning om gangen, en annen kjører | `pgrep -af kjor-analyse` |
| Disken er full | Gamle jobber eller gamle images | Sjekk at `vfk-analyse-rydd.timer` kjører. `sudo docker image prune -f` |

### Avbryte en jobb som henger

```bash
pgrep -af -- '--_kjor '
sudo pkill -f -- '--_kjor <jobb-id>'
sudo pkill -f -- 'kjor-analyse.sh .*<jobb-id>'   # skanningen, hvis den kjører
sudo docker ps --filter name=vfk-                # står en skanning eller sensurering igjen?
sudo docker kill <navn>
pgrep -u <bruker> -af 'claude -p'                # Claude Code for jobben?
sudo pkill -u <bruker> -f 'claude -p'
```

Claude Code startes via `timeout` og har ikke jobb-id-en på kommandolinja. Den
kan derfor kjøre videre og bruke kvote etter at jobbprosessen er stoppet. Den
siste `pkill` stopper alle `claude -p` for brukeren, så sjekk først at brukeren
ikke har andre jobber som kjører.

Skanningen har en egen tidsgrense på 30 minutter og sensureringen på 10, og
containeren stoppes da automatisk. Claude-delen stopper etter
`CLAUDE_TIMEOUT_MIN`. De fleste jobber stopper derfor av seg selv.

### Slette jobber for hånd

Rydde-timeren sletter jobber etter 30 dager. Avbrutte jobber og testjobber kan
slettes før det:

```bash
sudo ls -l /srv/jobber/<bruker>/
sudo rm -rf /srv/jobber/<bruker>/<jobb-id>
```

Brukerne kan slette egne jobber selv uten `sudo`. Sjekk først at jobben ikke
kjører (`pgrep -af '<jobb-id>'`).

---

## Hemmeligheter og nøkler

| Hva | I passordhvelvet? | Merknad |
|---|---|---|
| Passordet til `vfkadmin` | **Ja** | Trengs for `sudo` og vSphere-konsollen. Konsollen er reserveveien inn hvis SSH-nøkkelen går tapt |
| SMTP-passord (hvis relayet krever det) | **Ja** | Ligger også i `/etc/vfk-analyse/vfk-analyse.conf` |
| Passfrase på din private SSH-nøkkel | **Ja** | |
| Din private SSH-nøkkel | Nei | Skal bare finnes på PC-en. Går den tapt: logg inn i konsollen og legg inn en ny |
| VM-ens vertsnøkler | Nei | Med i Veeam-backupen. Bygges VM-en på nytt, får den nye, og den gamle fjernes fra PC-en med `ssh-keygen -R <ip>` |
| Brukernes Claude-innlogging | Nei | Personlig, ligger i hver brukers `~/.claude` |

Passordinnlogging over SSH er slått av (`/etc/ssh/sshd_config.d/10-vfk.conf`).
Alle kommer inn med nøkkel. `vfkadmin` kan i tillegg logge inn med passord i
vSphere-konsollen.

**Mistet SSH-nøkkel for `vfkadmin`:** logg inn i vSphere-konsollen og legg den nye
offentlige nøkkelen i `~/.ssh/authorized_keys`. Fjern den gamle linja samtidig.

---

## Backup og gjenoppretting

VM-en tas med i Veeam som andre Linux-VM-er, med den vanlige taggen for
krasjkonsistent backup. Det er ingen database på VM-en, så krasjkonsistent er
tilstrekkelig.

| Disk | Innhold | I Veeam |
|---|---|---|
| Disk 1 | OS, `/opt/vfk-analyse`, `/etc/vfk-analyse`, hjemmemapper med SSH-nøkler og Claude-innlogging, Docker | **Ja** |
| Disk 2 | `/srv/jobber`, `/srv/inn` og `/srv/trivy-cache`: innsendt kode, innbokser, rapporter og sårbarhetsdatabasen til helsesjekken | **Nei**, *Independent – Persistent* |

**Hvorfor disk 2 holdes utenfor:** der ligger andres kode og rapporter som kan
inneholde hemmeligheter fra koden. De skal slettes etter 30 dager, og en backup
med lengre oppbevaring ville holdt dem mye lenger. Det gjelder også
`innsendt-git/` i jobber som er kjørt med `--behold`: git-historikken er ikke
sensurert, og ligger med hemmelighetene i klartekst til jobben slettes.

Veeam tar backup gjennom et vSphere-snapshot, og en disk i modus *Independent –
Persistent* blir ikke med i snapshots. Veeam kan derfor ikke lese disken og hopper
over den, uten at noe må settes opp i jobben. Det samme gjelder snapshots du tar
manuelt i vSphere: en tilbakerulling av VM-en rører ikke jobbene.

Tre ting å vite:

- **Unntaket er usynlig i Veeam.** Flytting med Storage vMotion beholder
  disk-modusen. Men nye disker får *Dependent* som standard i vSphere. Legges
  disk 2 til på nytt, for eksempel etter en restore, og noen glemmer å sette
  modusen, kommer den med i backupen uten at noen merker det.
  Sjekk disk-modusen ved den [manuelle sjekken hver måned](#manuelt-hver-måned), eller legg
  inn en eksplisitt diskeksklusjon i jobben i tillegg (*Exclusions → Disks →
  vfk-analyse → Selected disks: 0:0*, som betyr at bare systemdisken tas med;
  disk 2 er SCSI 0:1). Da er det synlig for alle som ser på jobben. Velger
  jobben VM-ene etter tag, legges VM-en til under *Exclusions → Disks* på samme
  måte.
- **Sjekk første kjøring.** Jobben kan melde at en uavhengig disk ble hoppet
  over. Det er forventet, og bekrefter at unntaket virker.
- **Innsendt kode havner aldri på disk 1.** `~/inn` er en lenke til
  `/srv/inn/<bruker>` på disk 2. Kode som lastes opp, men aldri sendes til
  `gjennomgang`, slettes av rydde-timeren etter `BEHOLD_DAGER`.

### Gjenoppretting fra Veeam

En restore av VM-en gir tilbake disk 1, men ikke disk 2. Med `nofail` i
`/etc/fstab` (se [INSTALL.md](INSTALL.md), steg 4) starter VM-en likevel, med en
tom `/srv` på rotdisken.

1. Gjenopprett VM-en fra Veeam og slå den av.
2. Legg til en ny disk 2 i vSphere: 100 GB, **Disk Mode: *Independent –
   Persistent***. Nye disker får *Dependent* som standard, og da kommer
   jobbene med i neste backup.
3. Start VM-en, og lag filsystemet etter [INSTALL.md](INSTALL.md), steg 4,
   «Mangler `/srv`», men **hopp over `echo ... >> /etc/fstab`**. Linja
   `LABEL=srv /srv ...` er med i restoren, og den nye disken får samme navn med
   `mkfs.ext4 -L srv`. Kjør `sudo mount -a && df -h /srv`.
4. Lag jobbmappene og innboksene på nytt. Lenkene `~/inn` er med i restoren og
   peker riktig igjen så snart mappene finnes:
   ```bash
   sudo install -d -m 0755 /srv/jobber /srv/inn
   awk '!/^#/ && NF {print $1}' /etc/vfk-analyse/brukere | while read -r b; do
       sudo install -d -m 0700 -o "$b" -g "$b" "/srv/jobber/$b" "/srv/inn/$b"
   done
   ```
5. Verifiser etter [INSTALL.md](INSTALL.md), steg 9. Brukere, nøkler og
   Claude-innlogging er med i restoren, så ingen må logge inn på nytt.

Jobbene som lå på den gamle disk 2, er borte. Det er meningen.

### Ny VM uten Veeam

Er backupen borte eller uønsket, kan VM-en bygges på nytt fra
[INSTALL.md](INSTALL.md), steg 1–9, på en drøy time. Da trengs
`/etc/vfk-analyse/brukere`, `/etc/vfk-analyse/vfk-analyse.conf`,
`/etc/vfk-analyse/trivyignore.yaml` (hvis den er endret) og brukernes
offentlige SSH-nøkler. Sudo-regelen legges inn for hånd før `installer.sh`
(INSTALL.md, steg 6). Kjør `ny-bruker.sh` for hver bruker, og alle må logge inn
i Claude Code på nytt.

---

## Ubuntu 26.04: verdt å vite

VM-en kjører Ubuntu Server 26.04 («resolute»). Den skiller seg fra eldre
versjoner på noen punkter som har kostet tid:

- **`sudo` er `sudo-rs`.** Den godtar ikke alle tilvalg klassisk sudo godtar.
  `Defaults!kommando !authenticate` gir «unknown setting». Bruk den vanlige
  passordfrie taggen i selve regelen, og rediger alltid med `visudo`.
- **Klokka styres av `chrony`,** ikke `systemd-timesyncd`. Ubuntus egne
  tidskilder ligger både i `/etc/chrony/chrony.conf` og i
  `/etc/chrony/sources.d/ubuntu-ntp-pools.sources`. Begge er slått av, og
  `sources.d/vfk.sources` peker på den interne NTP-serveren. Sjekk med
  `chronyc sources`.
- **Nettverkskortet heter `ens33` eller `ens192`,** avhengig av
  maskinvareversjonen. Oppsettet ligger i `/etc/netplan/`.
- **Claude Codes installasjonsskript nekter å kjøre under `sudo`** uten
  `CLAUDE_INSTALL_ALLOW_SUDO=1`. `installer.sh` setter den selv.

---

## Kjente begrensninger

- **Innsendt kode bygges eller kjøres aldri.** Dynamisk testing krever egne
  images per teknologi og strengere isolasjon. Se
  [BAKGRUNN.md](../BAKGRUNN.md#utenfor-løsningen).
- **Én skanning om gangen.** Det er et bevisst valg for å ikke overbelaste VM-en,
  og det holder for dagens volum. Flere samtidige skanninger krever flere låser i
  `skann-jobb.sh` og mer minne.
- **Rapporter sendes bare til den som startet jobben.** De kan inneholde
  hemmeligheter og gjelder apper som ikke er godkjent. Deling skjer manuelt,
  etter gjennomlesing.
- **Hemmelighetsskanneren finner ikke alt.** En API-nøkkel som ser ut som en
  GUID, gir ingen treff, og blir da heller ikke sensurert, med mindre den står
  under et nøkkelnavn som `ClientSecret` i en konfigurasjonsfil. Det er skillens
  kodelesing som fanger slikt, og verdien kan havne i rapporten.
