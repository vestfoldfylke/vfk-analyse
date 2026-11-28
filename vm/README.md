# Delt analyse-VM

Én Ubuntu-VM til kodegjennomgang, for én eller flere brukere med samme
installasjon. Hver bruker har sin egen konto, sender inn kode og starter en
gjennomgang med én kommando. Koden skannes i en herdet container uten nett,
hemmelighetene sensureres, og Claude Code skriver rapporten. Den kommer på
e-post til den som startet jobben.

```text
gjennomgang ~/inn/MinApp.zip
```

| Dokument | For hvem |
|---|---|
| [INSTALL.md](INSTALL.md) | Den som setter opp VM-en: fra tom VM til verifisert oppsett |
| [DRIFT.md](DRIFT.md) | Den som drifter VM-en: brukere, oppdateringer, helsesjekk, feilsøking og backup |
| [BRUKERVEILEDNING.md](BRUKERVEILEDNING.md) | Alle som skal kjøre gjennomganger |

Fra PC-en sender brukerne koden enklest med `klient/Start-Gjennomgang.ps1`
(Windows) eller `klient/start-gjennomgang.sh` (Mac og Linux). Se
[BRUKERVEILEDNING.md](BRUKERVEILEDNING.md#skriptene-for-pc-en). Mappa følger
med repoet til VM-en, men installeres ikke der.

## Filene

| Fil | Rolle |
|---|---|
| `installer.sh` | Installerer og oppdaterer alt fra repoet. Kan kjøres på nytt |
| `ny-bruker.sh` | Gir en kollega tilgang |
| `gjennomgang.sh` | Brukerkommandoen `gjennomgang` |
| `skann-jobb.sh` | Kjører skanningen som root, bare for brukerens egen jobbmappe |
| `send-rapport.py` | Sender rapporten via SMTP |
| `status-rapport.sh` | Daglig helsesjekk. E-post til driften ved avvik, og ukestatus hver mandag |
| `trivyignore.yaml` | Utgangspunkt for `/etc/vfk-analyse/trivyignore.yaml`: vurderte unntak for sårbarhetsskannet i helsesjekken, med utløpsdato |
| `vfk-analyse.conf` | Mal for `/etc/vfk-analyse/vfk-analyse.conf` |
| `managed-settings.json` | Sperrer i Claude Code for alle brukere |

`installer.sh` henter også analyse-imaget fra [`../analyse-image/`](../analyse-image/README.md)
og skillen fra [`../skill/`](../skill/vfk-kodegjennomgang/SKILL.md).
