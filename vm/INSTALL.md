# Installasjon av den delte analyse-VM-en

Dette dokumentet tar deg fra en tom VM til en analyse-VM som er klar til bruk og
verifisert. Drift og vedlikehold står i [DRIFT.md](DRIFT.md). Hvordan kollegene
bruker VM-en står i [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md).

Regn med en drøy time, der det meste går med til at Docker-imaget bygges.

---

## Hva du ender opp med

En Ubuntu-VM der hver kollega har sin egen konto og kjører en full
kodegjennomgang med én kommando:

```text
gjennomgang ~/inn/MinApp
```

Rapporten kommer på e-post. Under panseret skjer dette:

```text
gjennomgang.sh (som brukeren)
  ├─ sjekker innlogging og kvote i Claude Code
  ├─ flytter koden til /srv/jobber/<bruker>/<tid>-<navn>/    (privat, 0700)
  ├─ sudo skann-jobb.sh  ──►  kjor-analyse.sh  ──►  docker run vfk-analyse
  │                           (som root)            (som brukerens uid, uten nett)
  │                                           ──►  sensur.py: hemmeligheter blir [SENSURERT:<id>]
  ├─ fjerner symlenker, flytter .git og Claude-oppsett ut av koden
  ├─ claude -p  (skillen leser koden og skanneresultatene, skriver rapporten)
  ├─ send-rapport.py  ──►  SMTP-relayet  ──►  brukerens innboks
  └─ sletter koden; rapporten blir liggende i 30 dager
```

To valg i oppsettet er verdt å kjenne:

- **Ingen bruker er med i `docker`-gruppa.** Den gruppa gir i praksis root på
  verten, og Claude Code kjører som brukeren. I stedet får brukerne kjøre ett
  skript som root, `skann-jobb.sh`, og det godtar bare stier i brukerens egen
  jobbmappe.
- **Engangsmapper i stedet for checkpoints.** På en delt VM kan man ikke rulle
  tilbake hele maskinen etter hver innsending uten å ødelegge andres jobber.
  Hver jobb får derfor sin egen mappe, og koden slettes når rapporten er sendt.

---

## 1. Forutsetninger

### Verdier du trenger

Fyll ut før du begynner. Plassholderne `<...>` i resten av dokumentet viser til
denne tabellen.

| Verdi | Plassholder | Ditt valg |
|---|---|---|
| VM-navn / vertsnavn | `ANALYSE01` / `analyse01` | Brukerne kobler til vertsnavnet. Dokumentasjonen bruker `analyse01` |
| IP-adresse med prefiks | `<ip>/<prefiks>` | For eksempel `10.0.0.18/28` |
| Gateway | `<gateway>` | For eksempel `10.0.0.17` |
| DNS-servere | `<dns1>`, `<dns2>` | |
| Søkedomene | `<søkedomene>` | |
| NTP-server | `<ntp>` | Intern NTP-server |
| Portgroup / VLAN | `<portgroup>` | Egen portgruppe for VM-en, se [Nettverk](#nettverk) |
| Datastore | `<datastore>` | |
| SMTP-relay | `<smtp-relay>` | Internt relay som VM-en får sende gjennom |
| Admin-konto | `vfkadmin` | |

### VM

| | |
|---|---|
| OS | Ubuntu Server 26.04 LTS «Resolute» (`ubuntu-26.04.x-live-server-amd64.iso`) |
| vCPU | 8 |
| Minne | 16 GB (32 GB hvis flere skal kjøre samtidig ofte) |
| Disk 1 | 60 GB, operativsystem og Docker |
| Disk 2 | 100 GB, `/srv`: jobber, innsendt kode og rapporter |
| Nettverkskort | VMXNET3 på `<portgroup>` |
| Navn | `analyse01` i DNS, slik at brukerne slipper å forholde seg til IP |

Hver skanning er begrenset til 2 CPU og 4 GB, og bare én skanning kjører om
gangen. Claude-delen bruker lite ressurser lokalt, og flere jobber kan gå
parallelt der.

### Hvorfor to disker

Innsendt kode og rapporter ligger bare under `/srv`: i `/srv/inn` (brukernes
`~/inn`) til jobben starter, og i `/srv/jobber` etterpå. Med en egen disk for
`/srv` får du tre ting:

- **Disken holdes utenfor backupen uten egen jobbkonfigurasjon.** Backupverktøy
  som Veeam leser VM-en gjennom et vSphere-snapshot, og en disk i modus
  *Independent – Persistent* blir ikke med i snapshots. Backupen kan derfor ikke
  lese den, og hopper over den. VM-en kan få den vanlige backup-taggen, og
  disk 1 tas med som normalt. Rapporter som kan inneholde hemmeligheter fra
  koden, skal ikke leve lenger i backupen enn de 30 dagene de ligger på VM-en.
- **En jobb som fyller disken, tar ikke ned operativsystemet.**
- **VM-en kan bygges på nytt uten å røre jobbene**, og omvendt.

Docker-data (`/var/lib/docker`, ca. 5–10 GB med imaget) ligger på disk 1. Det kan
gjenskapes med ett bygg og trenger ikke backup.

### Nettverk

**Inn:**

| Fra | Port | Hvorfor |
|---|---|---|
| Klientnettet | TCP 22 | SSH for brukere og drift |

Backup trenger ingen åpning inn når den går gjennom et vSphere-snapshot, uten
innlogging i VM-en.

**Ut, internt:**

| Mål | Port | Hvorfor |
|---|---|---|
| `<dns1>`, `<dns2>` | UDP/TCP 53 | Navneoppslag |
| `<ntp>` | UDP 123 | Klokke |
| `<smtp-relay>` | TCP 25 | Utsending av rapporter |

**Ut, internett.** Alt er HTTPS (443), bortsett fra Ubuntu- og Debian-speilene,
som `apt` bruker over HTTP (80). Pakkene er signert, så HTTP er ikke en
svakhet her.

| Mål | Port | Hvorfor | Når |
|---|---|---|---|
| `api.anthropic.com` | 443 | Claude Code | Alltid |
| `claude.ai`, `platform.claude.com` | 443 | Innlogging i Claude Code og fornyelse av innloggingen | Alltid |
| `downloads.claude.ai` | 443 | Nedlasting av Claude Code (`claude.ai/install.sh` videresender hit) | Installasjon og oppdatering |
| `archive.ubuntu.com`, `security.ubuntu.com` | 80, 443 | Ubuntu-pakker og sikkerhetsoppdateringer | Alltid |
| `download.docker.com` | 443 | Docker | Alltid (oppdateringer via `apt`) |
| `registry-1.docker.io`, `auth.docker.io`, `production.cloudfront.docker.com` | 443 | Grunnimaget `python:3.12-slim`, og `aquasec/trivy` til helsesjekken | Bygg, og mandager (helsesjekken) |
| `deb.debian.org` | 80, 443 | Pakker inne i grunnimaget (Debian) | Bygg |
| `github.com` | 443 | betterleaks, trivy, osv-scanner, opengrep, regelsettet fra Semgrep | Bygg |
| `release-assets.githubusercontent.com` | 443 | GitHub videresender nedlastinger av betterleaks, trivy, osv-scanner og opengrep hit | Bygg |
| `osv-vulnerabilities.storage.googleapis.com` | 443 | Sårbarhetsdatabasene til osv-scanner (rundt 300 MB) | Bygg |
| `mirror.gcr.io` | 443 | Trivy sin sårbarhetsdatabase og regelsett (standard kilde) | Bygg, og mandager (fersk database til helsesjekken) |
| `ghcr.io`, `pkg-containers.githubusercontent.com` | 443 | Reservekilde for trivy, når `mirror.gcr.io` ikke leverer | Bygg, og mandager (fersk database til helsesjekken) |

**Slik er lista kontrollert (sist 27.11.2026).** Hver nedlasting i `installer.sh` og
`Dockerfile` er fulgt gjennom alle videresendinger til der fila faktisk leveres
fra. Adressene for Claude Code er i tillegg sjekket mot Anthropics egen liste:
<https://code.claude.com/docs/en/network-config>. For trivy sin database
leverte `mirror.gcr.io` ikke fila under kontrollen, og da bruker trivy
reservekilden `ghcr.io`. Begge må derfor være åpne.

Anthropics liste inneholder flere adresser enn de over. Disse trengs ikke på
VM-en:

| Adresse | Hvorfor ikke |
|---|---|
| `claude.com`, `sso.claude.com` | Brukes av nettleseren under innlogging, og den kjører på brukerens PC, ikke på VM-en |
| `mcp-proxy.anthropic.com`, `*.frame.claudeusercontent.com` | Koblinger og publisering, slått av i `managed-settings.json` |
| Datadog-adressene | Telemetri, slått av med `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` |
| `storage.googleapis.com`, `registry.npmjs.org` | Plugins og eldre installasjonsmetoder, ikke i bruk. (osv-scanner bruker underdomenet `osv-vulnerabilities.storage.googleapis.com`, se tabellen over) |
| `raw.githubusercontent.com`, `code.claude.com` | Endringslogg og dokumentasjonsoppslag. Feiler stille når de blokkeres |

«Bygg» er installasjonen og det månedlige bygget (`vfk-analyse-bygg.timer`).
Helsesjekken bruker i tillegg Docker Hub og trivy-kildene hver mandag. Siden
begge går automatisk, må åpningene være permanente. Vil du heller åpne dem bare
når du bygger, slå av timeren (`systemctl disable --now vfk-analyse-bygg.timer`)
og bygg manuelt hver måned. Regn da med tre ting: helsesjekken melder avvik hver
dag fordi timeren ikke er aktiv, sårbarhetsskannet i mandagsrapporten feiler, og
`installer.sh` slår timeren på igjen hver gang den kjøres.

Skannecontaineren kjører med `--network none` og trenger ingen åpninger.

**Ingen rute til resten av internnettet.** VM-en leser kode fra ukjente kilder,
og skal ikke kunne nå interne systemer. Grensen settes i nettverket rundt VM-en,
ikke inne i den.

**Brannmuren må støtte regler på domenenavn** (FQDN). Adressene over ligger bak
CDN-er der IP-ene endrer seg ofte, og lister med faste IP-er slutter å virke uten
varsel. Kan ikke brannmuren det, er alternativet å tillate 80/443 ut mot
internett, men fortsatt stenge alt mot internnettet. Det er akseptabelt fordi
innsendt kode aldri kjøres, men det gir Claude Code en åpen vei ut som
tillatelsesreglene alene må holde stengt.

**Ved første installasjon:** feiler et steg på nedlasting, se hvilket domene som
ble blokkert i brannmurloggen. CDN-ene bak GitHub og Docker Hub har skiftet navn
før. Ved nyinstallasjon langt fram i tid: kontroller lista på nytt på samme måte
før den sendes til nettverk.

Ubuntu sin `motd-news` prøver å nå `motd.ubuntu.com` jevnlig, og gir feil i
brannmurloggen når den blokkeres. Slå den av i stedet for å åpne:
`sudo sed -i 's/^ENABLED=1/ENABLED=0/' /etc/default/motd-news`.

### SMTP

VM-ens IP-adresse må ha lov til å sende via `<smtp-relay>`, med avsenderen du
velger i steg 7, for eksempel `vfk-analyse@<ditt-domene>`.

---

## 2. Opprett VM-en i vSphere

Last ned `ubuntu-26.04.x-live-server-amd64.iso` fra ubuntu.com, kontroller
SHA256-summen mot `SHA256SUMS` på samme side, og last den opp til `<datastore>`.

**New Virtual Machine → Create a new virtual machine:**

| Side | Valg |
|---|---|
| Name | `ANALYSE01` |
| Compute resource / Storage | Etter vanlig praksis, `<datastore>` |
| Compatibility | Høyeste versjon klyngen støtter |
| Guest OS | Linux → **Ubuntu Linux (64-bit)** |

**Customize hardware:**

| Innstilling | Verdi |
|---|---|
| CPU | 8 |
| Memory | 16 GB |
| Hard disk 1 | 60 GB, Thin provision |
| **Add New Device → Hard Disk** (disk 2) | 100 GB, Thin provision, **Disk Mode: Independent – Persistent** |
| SCSI controller | VMware Paravirtual |
| Network adapter 1 | `<portgroup>`, Adapter Type **VMXNET3**, Connect At Power On |
| CD/DVD drive 1 | Datastore ISO File → Ubuntu-ISO-en, **Connect At Power On** |

**VM Options → Boot Options:** Firmware **EFI**, Secure Boot på. Ubuntu er
signert og starter med Secure Boot uten ekstra oppsett.

Disk Mode må settes nå. Den kan bare endres når VM-en er slått av, og det er
lett å glemme senere.

---

## 3. Installer Ubuntu

Start VM-en og åpne konsollen. Velg **Try or Install Ubuntu Server**.
Installasjonsprogrammet går gjennom disse sidene:

| Side | Valg |
|---|---|
| Language | **English**. Feilmeldinger og logger på engelsk er lettere å søke opp |
| Installer update | **Update to the new installer** hvis den tilbys |
| Keyboard | Layout **Norwegian**, Variant **Norwegian** |
| Type of installation | **Ubuntu Server** (ikke minimized). Ikke kryss av for tredjepartsdrivere |
| Network | Se under |
| Proxy | Tom, med mindre nettet krever proxy ut |
| Ubuntu archive mirror | Standard. Installasjonsprogrammet tester at speilet svarer |
| Storage | Se under |
| Profile | Your name `IT Admin`, server name **`analyse01`**, username **`vfkadmin`**, et sterkt passord |
| Upgrade to Ubuntu Pro | **Skip for now** |
| SSH | **Install OpenSSH server** på. Ikke importer nøkler, og la «Allow password authentication over SSH» stå på inntil videre. Den slås av i steg 4 |
| Featured server snaps | **Ingen.** Docker installeres fra Dockers eget repo, ikke som snap |

### Nettverk

Nettverkskortet heter `ens33` eller `ens192` på VMware, avhengig av
maskinvareversjonen. Velg det → **Edit IPv4** → **Manual**:

| Felt | Verdi |
|---|---|
| Subnet | Subnettet til `<portgroup>`, for eksempel `10.0.0.16/28` |
| Address | `<ip>` |
| Gateway | `<gateway>` |
| Name servers | `<dns1>,<dns2>` |
| Search domains | `<søkedomene>` |

Ikke gå videre før kortet viser den statiske adressen. Speil-testen på neste side
feiler hvis DNS eller gateway er feil, og det er en grei tidlig sjekk av
brannmuråpningene.

### Hvis portgruppa eller brannmuren ikke er klar ennå

Installasjonen kan fullføres uten nett, og nettverket settes opp etterpå.

1. I vSphere: koble nettverkskortet til en hvilken som helst portgruppe, men fjern
   **Connect At Power On**. Da ser Ubuntu kortet, men uten forbindelse.
2. På nettverkssiden: velg **Continue without network**.
3. Hopp over oppdateringen av installasjonsprogrammet. Speil-testen feiler, og det
   er greit. Alt som trengs ligger på ISO-en, også OpenSSH server.
4. Fullfør resten som beskrevet: disker, profil og SSH.

Når portgruppa og brannmuren er klare:

1. I vSphere: bytt nettverkskortet til `<portgroup>`, og kryss av for
   **Connected** og **Connect At Power On**.
2. Logg inn i konsollen og skriv nettverksoppsettet:
   ```bash
   sudo tee /etc/netplan/60-vfk.yaml >/dev/null <<'EOF'
   network:
     version: 2
     ethernets:
       ens33:
         dhcp4: false
         addresses: [<ip>/<prefiks>]
         routes:
           - to: default
             via: <gateway>
         nameservers:
           addresses: [<dns1>, <dns2>]
           search: [<søkedomene>]
   EOF
   sudo chmod 600 /etc/netplan/60-vfk.yaml
   sudo netplan apply
   ```
   Sjekk navnet på kortet med `ip -br link` først. Det er `ens33` eller `ens192`.
3. Test nettet og brannmuråpningene:
   ```bash
   ping -c 2 <gateway>
   resolvectl query archive.ubuntu.com
   curl -sI https://api.anthropic.com | head -1
   curl -sI http://archive.ubuntu.com/ubuntu/ | head -1
   ```
   Svarer alle fire, gå videre til steg 4. Skjer ingenting på `curl` før den gir opp
   etter et par minutter, er det brannmuren. Får du en HTTP-statuslinje tilbake,
   er forbindelsen i orden, også om den viser 404.

### Disker

Du skal ende opp med dette:

| Disk | Partisjon | Filsystem | Monteres på |
|---|---|---|---|
| Disk 1 (60 GB) | EFI-partisjon (lages automatisk) | fat32 | `/boot/efi` |
| | `/boot`, 2 GB | ext4 | `/boot` |
| | Resten, som LVM-volumgruppe `ubuntu-vg` | | |
| | → `ubuntu-lv`, **hele volumgruppa** | ext4 | `/` |
| Disk 2 (100 GB) | Én partisjon, hele disken | ext4 | `/srv` |

Den enkleste måten å komme dit på. **Ikke** velg *Custom storage layout*: der lager
«Use as boot device» bare EFI-partisjonen, og resten må settes opp for hånd.

1. Velg **Use an entire disk**, velg **disk 1** (60 GB), og la «Set up this disk
   as an LVM group» stå på. Velg **Done**. Installasjonsprogrammet lager da EFI,
   `/boot` og LVM selv, og viser oversikten.
2. **Rett størrelsen på `ubuntu-lv`.** Installasjonsprogrammet gir bare
   rotvolumet halve volumgruppa, ca. 28 GB av 58. Velg `ubuntu-lv` under *USED
   DEVICES* → **Edit** → sett Size til maks (skriv inn tallet som står som
   maks), og lagre.
3. Under *AVAILABLE DEVICES*, velg **disk 2** (100 GB) → **Add GPT Partition** →
   Size tom (hele disken), Format **ext4**, Mount **Other** → `/srv`.
4. Kontroller oversikten mot tabellen over, og velg **Done** → **Continue**.

Glemmer du å rette størrelsen på `ubuntu-lv`, kan det rettes etter installasjonen (se steg 4).

**Har du allerede valgt *Custom storage layout*,** trykk **Reset** og **Back** og
start på punkt 1. Eller lag resten for hånd på disk 1:

1. Ledig plass → **Add GPT Partition**: 2G, ext4, mount `/boot`.
2. **Create volume group (LVM)**: navn `ubuntu-vg`, velg den ledige plassen på
   disk 1.
3. Velg `ubuntu-vg` → **Create Logical Volume**: navn `ubuntu-lv`, størrelse maks,
   ext4, mount `/`.
4. Disk 2 som i punkt 3 over.

Når installasjonen er ferdig, velg **Reboot Now**. Får du melding om å fjerne
installasjonsmediet, trykk Enter.

---

## 4. Etter første oppstart

### Koble fra ISO-en

I vSphere: **Edit Settings → CD/DVD drive 1** → fjern **Connect At Power On**, og
sett den til *Client Device*. Ellers starter VM-en installasjonsprogrammet igjen
hvis oppstartsrekkefølgen endres.

### Oppdater og sett tid

Logg inn som `vfkadmin` (i konsollen eller med `ssh vfkadmin@<ip>`):

```bash
sudo apt update && sudo apt full-upgrade -y
sudo timedatectl set-timezone Europe/Oslo
```

**Tidssonen er viktig.** Jobbmapper og resultatmapper får tidsstempel i navnet.
Med UTC havner de én eller to timer feil, og det skaper forvirring når noen
leter etter rapporten sin.

Ubuntu synkroniserer klokka mot Ubuntus egne tidsservere, som brannmuren ikke
slipper gjennom. Pek den mot den interne NTP-serveren. Sjekk først hvilken
NTP-klient som er installert:

```bash
systemctl is-active chrony systemd-timesyncd
```

**Med `chrony`:**

```bash
echo "server <ntp> iburst" | sudo tee /etc/chrony/sources.d/vfk.sources
sudo sed -i -E 's/^(pool |server )/#\1/' /etc/chrony/chrony.conf
ls /etc/chrony/sources.d/
sudo mv /etc/chrony/sources.d/ubuntu-ntp-pools.sources /etc/chrony/sources.d/ubuntu-ntp-pools.sources.disabled
sudo systemctl restart chrony
chronyc sources -v                 # bare <ntp>, etter et minutt med ^* foran
```

Ubuntus egne tidskilder ligger to steder: i `chrony.conf` og i en egen fil i
`sources.d` (`ubuntu-ntp-pools.sources`, Canonicals NTS-servere). `sed` kommenterer
ut den første, og `mv` slår av den andre. Chrony leser bare filer som slutter på
`.sources`. Heter fila noe annet, gi nytt navn til alt i `sources.d` bortsett fra
`vfk.sources`.

Rett etter omstart viser kilden `^?` og `Reach 0`. Det er normalt. Står det
fortsatt `^?` etter et par minutter, når ikke VM-en NTP-serveren, og da er det
nettverket eller brannmuren.

**Med `systemd-timesyncd`:** helsesjekken (`status-rapport.sh`) leser klokka fra
chrony. Installer chrony i stedet (`sudo apt install chrony`, som erstatter
`systemd-timesyncd`), og følg chrony-oppskriften over.

**Er ingen av dem aktive,** kjør `sudo apt install chrony` når nettet er oppe, og
følg chrony-oppskriften.

Uansett klient skal `timedatectl` til slutt vise
`System clock synchronized: yes`.

### Kontroller disker

```bash
lsblk -f
df -h / /srv
```

`/` skal ha nesten hele disk 1 (ca. 55 GB), og `/srv` hele disk 2 (ca. 98 GB).

**Er `/` bare rundt 28 GB,** ble ikke `ubuntu-lv` utvidet under installasjonen:

```bash
sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
```

`-r` utvider filsystemet samtidig. Det kan gjøres mens systemet kjører.

**Mangler `/srv`,** ble disk 2 ikke satt opp. Det kan gjøres nå:

```bash
lsblk                                   # finn disk 2, som regel sdb
sudo parted -s /dev/sdb mklabel gpt mkpart srv ext4 0% 100%
sudo mkfs.ext4 -L srv /dev/sdb1
echo 'LABEL=srv /srv ext4 defaults,nofail 0 2' | sudo tee -a /etc/fstab
sudo systemctl daemon-reload && sudo mount /srv
df -h /srv
```

Kontroller med `lsblk` at det er riktig disk før `parted`. Kommandoen sletter alt
på disken.

### Gjør `/srv` valgfri ved oppstart

Installasjonsprogrammet skriver `/srv` inn i `/etc/fstab` som påkrevd. Mangler
disken ved oppstart, stopper Ubuntu i nødmodus. **Det skjer etter en restore fra
backup**, siden disk 2 ikke er med i backupen.

Installasjonsprogrammet peker også på disken med UUID. En ny disk etter en
restore får en ny UUID, og da monteres den ikke. Gi derfor filsystemet navnet
`srv`, monter på navnet, og legg til `nofail`:

```bash
sudo e2label "$(findmnt -no SOURCE /srv)" srv
sudo sed -i -E 's#^\S+\s+/srv\s+ext4\s.*#LABEL=srv /srv ext4 defaults,nofail 0 2#' /etc/fstab
grep /srv /etc/fstab                    # LABEL=srv /srv ext4 defaults,nofail 0 2
sudo systemctl daemon-reload && sudo umount /srv && sudo mount -a && df -h /srv
```

`mount -a` uten feilmelding betyr at fila er gyldig. Gjør dette før omstarten
under. En feil i `fstab` merkes først ved neste oppstart.

### Kontroller nettverk og VMware Tools

```bash
ip -br addr                             # ens33 (eller ens192) UP med <ip>/<prefiks>
ip route                                # default via <gateway>
resolvectl status ens33                  # DNS-serverne og søkedomenet
cat /etc/netplan/*.yaml                 # den statiske konfigurasjonen
systemctl is-active open-vm-tools       # active
```

Nettverksoppsettet ligger i `/etc/netplan/50-cloud-init.yaml`, eller i
`60-vfk.yaml` hvis du satte opp nettet etter installasjonen. Må det endres
senere, rediger fila og kjør `sudo netplan try`. Den ruller tilbake av seg selv
etter 120 sekunder hvis du mister forbindelsen.

`open-vm-tools` installeres automatisk når Ubuntu oppdager VMware. Uten den viser
ikke vSphere IP-adresse og kan ikke slå av VM-en pent.

### DNS

Legg inn A-post og PTR-post for `analyse01` → `<ip>`. Brukerne og resten av
dokumentasjonen bruker vertsnavnet. Kontroller fra Windows:

```powershell
Resolve-DnsName analyse01
```

### SSH: bare nøkler

Ved første oppstart lager Ubuntu vertsnøklene til SSH-serveren, og skriver dem ut i
konsollen. Det er normalt. De beviser at det er denne maskinen du kobler til.
Første gang du kobler til fra Windows, viser `ssh` et fingeravtrykk og spør om du
stoler på det. Sammenlign med det VM-en viser i konsollen:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Er de like, svar `yes`. Er de ulike, svar `no` og finn ut hvorfor før du går videre.

Legg så inn din egen nøkkel for `vfkadmin`. Fra Windows:

```powershell
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub | ssh vfkadmin@analyse01 "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

Har du ingen nøkkel, lag en med `ssh-keygen -t ed25519` først.

Test at du kommer inn **uten** å bli spurt om passord: `ssh vfkadmin@analyse01`.
Slå så av passordinnlogging over SSH:

```bash
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n' \
    | sudo tee /etc/ssh/sshd_config.d/10-vfk.conf
sudo sshd -t && sudo systemctl reload ssh
```

Fila heter `10-` med vilje. Installasjonsprogrammet legger ved
`50-cloud-init.conf`, som kan slå på passordinnlogging, og sshd bruker den første
verdien den finner. Filene leses alfabetisk.

Behold en konsolløkt åpen i vSphere til du har sjekket at en ny SSH-økt fungerer.
Passordet til `vfkadmin` trengs fortsatt for `sudo` og i konsollen.

### Ingen vertsbrannmur

Ikke slå på `ufw`. Docker skriver egne iptables-regler som går forbi `ufw`, og
ufw-regler har kollidert med DNS og Docker-nettet. Grensen settes i nettverket rundt VM-en, som beskrevet i steg 1.

### Automatiske sikkerhetsoppdateringer

`unattended-upgrades` er slått på som standard i Ubuntu Server:

```bash
systemctl is-active unattended-upgrades     # active
```

### Start på nytt

```bash
sudo reboot
```

Etter omstarten: logg inn med SSH og sjekk at `/srv` er montert (`df -h /srv`) og
at klokka er riktig (`date`).

---

## 5. Kopier filene til VM-en

Klon repoet på PC-en, for eksempel til `C:\Kode\vfk-analyse`. Send bare det
som er committet, pakket som én fil. `git archive` tar ikke med `.git` eller
lokale filer som er ignorert av git (egne notater, testdata), og beholder
kjørerettighetene på skriptene. Fra PowerShell:

```powershell
git -C C:\Kode\vfk-analyse archive --format=tar.gz --prefix=vfk-analyse/ -o $env:TEMP\vfk-analyse.tar.gz HEAD
scp $env:TEMP\vfk-analyse.tar.gz vfkadmin@analyse01:~/
```

På VM-en, som `vfkadmin`:

```bash
tar -xzf ~/vfk-analyse.tar.gz -C ~ && rm ~/vfk-analyse.tar.gz && ls ~/vfk-analyse
```

Skillen ligger i `skill/` i repoet og følger med.

**Ikke bruk `scp -r` på hele mappa.** Den sender alt som ligger på disk, også
`.git` og filer som ikke hører til løsningen, og en brutt overføring etterlater
en halv kopi.

Vil du at Word-versjonen av rapporten skal bruke virksomhetens egen mal, legg
malen inn etter utpakkingen og før installasjonen. Filnavnet må være
`rapportmal.docx`:

```powershell
scp "<sti-til-malen>.docx" vfkadmin@analyse01:~/vfk-analyse/vm/rapportmal.docx
```

Uten malen lages Word-fila med pandoc sitt standardoppsett.

---

## 6. Kjør installasjonen

### Legg inn sudo-regelen først

Brukerne skal kunne kjøre `skann-jobb.sh` som root uten passord, og ingenting
annet. Regelen legges inn for hånd, ikke av `installer.sh`:

```bash
sudo visudo -f /etc/sudoers.d/vfk-analyse
```

Fila skal inneholde én linje, satt sammen av tre deler med mellomrom mellom:

1. `%vfkanalyse ALL=(root)`
2. sudo-taggen som fjerner passordkravet, `NOPASSWD`, med kolon rett etter
3. `/opt/vfk-analyse/vm/skann-jobb.sh`

**Bruk `visudo`, aldri en vanlig editor.** `visudo` kontrollerer syntaksen før den
lagrer. En ugyldig fil i `/etc/sudoers.d` kan stenge `sudo` helt.

**Ubuntu 26.04 bruker `sudo-rs`,** som ikke godtar alle tilvalg den klassiske
`sudo` godtar. `Defaults!kommando !authenticate` gir for eksempel
«unknown setting: 'authenticate'». Bruk taggen som beskrevet over.

`installer.sh` stopper med en feilmelding hvis regelen mangler eller er ugyldig.

### Kjør skriptet

På VM-en:

```bash
cd ~/vfk-analyse
sudo bash vm/installer.sh
```

Skillen hentes fra `skill/vfk-kodegjennomgang` i repoet. Vil du bruke en annen,
oppgi mappa eller en pakket `.skill`-fil som argument.

Skriptet gjør dette, i rekkefølge:

| Steg | Resultat |
|---|---|
| Pakker | `curl unzip jq git pandoc python3` m.fl. |
| Docker | Docker CE fra Dockers eget repo |
| Claude Code | Installert til `/usr/local/bin/claude`, felles for alle |
| Tillatelser | `/etc/claude-code/managed-settings.json` for alle brukere: sperrer bygg, nett, Docker og sudo, lesing av innloggingsfiler og SSH-nøkler, hooks og MCP-servere som ikke er satt opp sentralt, og `--dangerously-skip-permissions` |
| Verktøy | Skanneskriptene fra `analyse-image/` til `/opt/vfk-analyse`, og `vm/*.sh` og `send-rapport.py` til `/opt/vfk-analyse/vm`. Ingenting fra `klient/` installeres |
| Kommando | `/usr/local/bin/gjennomgang` |
| Skill | Kopiert til `/opt/vfk-analyse/skill/` |
| Konfigurasjon | `/etc/vfk-analyse/vfk-analyse.conf`, `/etc/vfk-analyse/brukere` og `/etc/vfk-analyse/trivyignore.yaml`, bare hvis de ikke finnes fra før |
| Gruppe | `vfkanalyse` |
| Sudo | Kontrollerer at regelen i `/etc/sudoers.d/vfk-analyse` finnes og er gyldig. Skriver den ikke selv |
| Timere | Månedlig nybygg av imaget, daglig sletting av gamle jobber, daglig helsesjekk kl. 07 |
| Image | `vfk-analyse:1.0` bygges helt på nytt, uten cache, med ferske sårbarhetsdatabaser for trivy og osv-scanner |

Skriptet kan kjøres på nytt når som helst. Det oppdaterer filer, skill, Claude
Code og image, men rører ikke brukere, jobber eller en konfigurasjon du allerede
har tilpasset.

Feiler bygget på nedlasting, er det nesten alltid brannmuren (se steg 1) eller et
versjonsnummer i `Dockerfile` som ikke finnes lenger.

**Bygget er i orden** når utskriften blant annet har med:

- fire linjer med `OK` fra sjekksummene (betterleaks, osv-scanner, trivy og opengrep)
- `Regelfiler installert: …`
- `Egne regler testet: …, forventede treff N av N` (begge tallene like)
- `OSV-databaser lastet ned: 8 økosystemer, …`
- `betterleaks-konfigurasjon verifisert`
- `Selvtest av skann.sh: OK` og `Selvtest av sensur.py: OK`

Tallene endrer seg når regelsettet oppdateres. Feiler en av kontrollene, stopper
bygget selv.

---

## 7. Konfigurer

```bash
sudo nano /etc/vfk-analyse/vfk-analyse.conf
```

| Innstilling | Standard | Merknad |
|---|---|---|
| `SMTP_SERVER` | `smtp.example.no` | `<smtp-relay>` |
| `SMTP_PORT` | `25` | |
| `SMTP_STARTTLS` | `ja` | Sett `nei` hvis relayet er internt og ikke støtter STARTTLS |
| `SMTP_FRA` | `vfk-analyse@example.no` | Må være godkjent i relayet |
| `SMTP_BRUKER`, `SMTP_PASSORD` | tomme | Bare hvis relayet krever innlogging |
| `CLAUDE_MODELL` | tom | Standardmodell for alle jobber. Tom gir Claude Codes standardmodell. Brukeren kan overstyre for én jobb med `--modell` |
| `CLAUDE_TIMEOUT_MIN` | `60` | Maks tid for Claude-delen av en jobb |
| `BEHOLD_DAGER` | `30` | Hvor lenge rapporter blir liggende på VM-en |
| `STATUS_TIL` | tom | Mottaker av helsesjekken (avvik og ukestatus). Helst en felles adresse for driften. **Må fylles inn**, ellers sendes ingenting |
| `MIN_LEDIG_PST` | `15` | Avvik når ledig plass på `/` eller `/srv` er under dette |

**Krever relayet innlogging,** stram inn rettighetene på fila. Brukerne må fortsatt
kunne lese den, siden e-posten sendes som dem:

```bash
sudo chown root:vfkanalyse /etc/vfk-analyse/vfk-analyse.conf
sudo chmod 640 /etc/vfk-analyse/vfk-analyse.conf
```

Da kan alle brukerne lese passordet. Bruk en egen tjenestekonto som bare kan
sende, aldri en personlig konto.

---

## 8. Legg til deg selv som første bruker

Brukere logger inn med SSH-nøkkel, ikke passord.

**På Windows**, hvis du ikke har en nøkkel fra før:

```powershell
ssh-keygen -t ed25519
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```

Kopier den offentlige nøkkelen til VM-en, for eksempel:

```powershell
scp $env:USERPROFILE\.ssh\id_ed25519.pub vfkadmin@analyse01:~/ola.pub
```

**På VM-en**, med ditt brukernavn og din e-postadresse:

```bash
sudo /opt/vfk-analyse/vm/ny-bruker.sh ola ola.nordmann@example.no ~/ola.pub
rm ~/ola.pub
```

Skriptet lager kontoen, legger den i `vfkanalyse`, setter opp SSH-nøkkelen,
lenker inn skillen, lager en privat jobbmappe og en innboks (`/srv/inn/<bruker>`, lenket som `~/inn`) og registrerer e-postadressen.
Kontoen får ikke passord, og kan derfor ikke bruke `sudo` til noe annet enn
skanneskriptet.

**Logg inn i Claude Code** som den nye brukeren (fra Windows):

```powershell
ssh ola@analyse01
claude
```

Claude Code viser en lenke. Åpne den i nettleseren, logg inn, og lim inn koden
den gir tilbake. Avslutt med `/exit`. Dette gjøres én gang per bruker.

---

## 9. Verifiser

Ikke ta VM-en i bruk før alle punktene under er sjekket. Et oppsett uten skill
er lett å overse, fordi svarene fra Claude *ser* riktige ut.

**Som `vfkadmin`:**

```bash
sudo docker images | grep vfk-analyse            # imaget finnes
systemctl list-timers 'vfk-analyse*'             # tre timere med neste kjøring
sudo /opt/vfk-analyse/vm/status-rapport.sh --tving   # full statusrapport på e-post til STATUS_TIL
sudo visudo -cf /etc/sudoers.d/vfk-analyse       # «parsed OK»
cat /etc/vfk-analyse/brukere                     # din bruker med riktig adresse
findmnt /srv                                     # egen disk (disk 2)
```

**Som din egen bruker:**

```bash
sudo -n /opt/vfk-analyse/vm/skann-jobb.sh        # «FEIL: bruk: skann-jobb.sh ...»
sudo -n true                                     # skal avvises
ls ~/.claude/skills/vfk-kodegjennomgang/references   # .md-filene i skill/vfk-kodegjennomgang/references
```

**Test e-post:**

```bash
echo "Test fra vfk-analyse" > /tmp/test.txt
/opt/vfk-analyse/vm/send-rapport.py --til ola.nordmann@example.no \
    --emne "Test" --tekst /tmp/test.txt
```

Kommer den ikke fram, se feilsøking under.

**Testkjøring mot en kodebase du kjenner.** Bruk et eget prosjekt med kjent
resultat, her kalt `MittProsjekt`. Fra Windows:

```powershell
C:\Windows\System32\tar.exe -a -c -f "$env:TEMP\MittProsjekt.zip" --exclude node_modules --exclude bin --exclude obj --exclude .venv -C C:\Kode\MittProsjekt .
scp "$env:TEMP\MittProsjekt.zip" ola@analyse01:~/inn/
```

Send som zip: en `scp -r` av en hel mappe kan brytes midt i («Connection reset»)
og etterlate en halv kopi. Se [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md) for hvorfor
`tar` må ha full sti.

Pakk en ren klone av prosjektet, ikke arbeidsmappa, så ikke `.env` og andre
filer utenfor git blir med. Se [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md#1-hent-koden-til-din-pc).

På VM-en:

```bash
gjennomgang --modus egen --folg ~/inn/MittProsjekt.zip
```

Først skal den skrive «Sjekker innlogging og kvote i Claude Code ...». Med
`--folg` vises jobbloggen til jobben er ferdig. Ctrl+C stopper bare visningen;
jobben fortsetter i bakgrunnen.

Mens jobben kjører, sjekk at koden ble pakket ut på riktig nivå:

```bash
ls /srv/jobber/$USER/*-MittProsjekt/MittProsjekt | head
```

Du skal se prosjektfilene, ikke én mappe som heter `MittProsjekt`. Ligger det
gamle jobber med samme navn der, treffer `*-MittProsjekt` flere. Bruk da stien
`gjennomgang` skrev ut, eller slett testjobbene først
(`rm -rf /srv/jobber/$USER/<jobb-id>`).

Sjekk når jobben er ferdig:

1. **`skann-sammendrag.txt` viser OK for betterleaks, opengrep, trivy og osv-scanner.** Dette er
   det viktigste punktet. Skanneverktøyene kjører her med din uid i stedet for
   imagets egen `analyse`-bruker. Står et verktøy som `FEILET`, se feilsøking
   under.
2. `sensurert.txt` og `innsending-merknader.txt` finnes i resultatmappa, og
   `sensur-feilet.txt` gjør det ikke. Har prosjektet git-historikk, sier
   `innsending-merknader.txt` at `.git` er flyttet ut.
3. E-posten kommer fram med `.md`, `.docx` og `skann-sammendrag.txt` vedlagt.
   Selve e-posten skal bare ha en kort innledning, ikke utdrag fra rapporten.
4. Rapporten oppgir hvor mange filer som ble lest. Gjør den ikke det, fulgte
   ikke Claude skillen.
5. Funnene stemmer omtrent med tidligere gjennomganger av samme kodebase.
6. Koden er borte etterpå, sammen med `innsendt-git` og
   `claude-oppsett-fra-innsending`: `ls /srv/jobber/$USER/*/` viser bare
   `analyse-ut`, `vfk-analyse`, `jobb-logg.txt` og `epost.txt`.

**Test sperrene i Claude Code.** I en tom mappe:

```bash
mkdir -p /tmp/sperre && cd /tmp/sperre && claude
```

Be den kjøre `npm --version` og `docker ps`. Begge skal avvises med henvisning
til tillatelsesregler, uten at du blir spurt. Be den også lese
`~/.claude/.credentials.json`. Det skal også avvises. Avslutt med `/exit`.

Når alt dette er OK, legg til resten av brukerne (se [DRIFT.md](DRIFT.md)) og send
dem [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md).

---

## Feilsøking under installasjon

**`docker build` feiler på nedlasting.** Brannmuren slipper ikke gjennom ett av
målene i steg 1, eller et versjonsnummer i `Dockerfile` finnes ikke lenger. Se
hvilken URL som feilet i bygget.

**`curl https://claude.ai/install.sh` feiler.** Sjekk `claude.ai` og
`downloads.claude.ai` i brannmuren.

**E-posten kommer ikke fram.** Feilmeldingen fra `send-rapport.py` sier som regel
hva som er galt:

| Melding | Årsak |
|---|---|
| `timed out` / `Connection refused` | Brannmuren, eller feil port |
| `Relay access denied` / `5.7.1` | VM-ens IP eller avsenderen er ikke godkjent i relayet |
| `STARTTLS extension not supported` | Sett `SMTP_STARTTLS=nei` |
| `certificate verify failed` | Relayets sertifikat er ikke klarert av Ubuntu. Legg rot-sertifikatet i `/usr/local/share/ca-certificates/` og kjør `sudo update-ca-certificates` |

Kommer meldingen fram uten feil fra skriptet, men ikke i innboksen, sjekk søppelpost
og karantene i Exchange.

**Et skanneverktøy står som `FEILET`.** Les `skann-logg.txt` i resultatmappa. Står
det «permission denied» på `/opt/semgrep-rules`, `/opt/vfk`,
`/opt/trivy-cache` eller `/opt/osv-db`, har imaget filer som bare `analyse`-brukeren kan lese.
`Dockerfile` kjører `chmod -R a+rX` på mappene etter `chown`. Sjekk at linja er
der, og bygg på nytt med `sudo bash vm/installer.sh`.

**`gjennomgang` sier at brukeren mangler e-postadresse.** Kjør `ny-bruker.sh` på
nytt for brukeren, eller rett `/etc/vfk-analyse/brukere` direkte.

**`gjennomgang` sier «Du er ikke logget inn i Claude Code».** Brukeren har ikke
logget inn i Claude Code (steg 8). Sjekken kjører før skanningen, så koden er
ikke flyttet.
