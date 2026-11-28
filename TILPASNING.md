# Tilpasning til egen virksomhet

Løsningen er skrevet for Vestfold fylkeskommune. Det meste gjelder for enhver
fylkeskommune, men noen steder står det verdier og krav som er Vestfolds egne.
Denne fila lister dem, så dere vet hva som bør endres før dere tar løsningen i
bruk.

Endre minst mulig i første omgang. Kjør noen gjennomganger på egne prosjekter,
se på rapportene, og juster deretter.

## Skillen

Skillen ligger i `skill/vfk-kodegjennomgang/`. `SKILL.md` beskriver
arbeidsflyten, og detaljene ligger i `references/` og `assets/`.

| Fil | Hva som er Vestfold-spesifikt | Hva dere gjør |
|---|---|---|
| `SKILL.md` | Navnet på virksomheten i tittelen og i `description` | Bytt navn. `description` styrer når skillen tas i bruk, så behold resten av teksten |
| `references/personvern-og-uu.md`, del 3 | Vestfolds designmanual: lenke, fonter (Nunito), farger, logo og ikoner | Bytt til deres egen designmanual og egne krav, eller fjern del 3 hvis dere ikke har krav til visuell profil |
| `references/personvern-og-uu.md` | Anbefalingen om «fylkeskommunens standardoppsett med Designsystemet» | Bytt til deres egen standard, eller fjern anbefalingen |
| `references/mottak-og-prosess.md` | Mottaksrutinen i syv steg, og at bare utviklingsteamet har tilgang til fylkeskommunens tenant | Beskriv deres egen rutine. Behold skillet mellom funn i koden og steg som ikke er kommet ennå (se [BAKGRUNN.md](BAKGRUNN.md#mottaksrutinen)) |
| `references/driftbarhet.md` og `references/sikkerhet.md` | Pålogging mot Entra ID (egen brukerhåndtering regnes nesten alltid som et funn) og flytting til virksomhetens GitHub | Bytt hvis dere bruker en annen identitetsløsning eller kodeplattform |
| `assets/rapportmal.md` | Navnet på skillen i rapporthodet, og seksjonen «Visuell profil» (samsvar med designmanualen) | Bytt navnet hvis dere gir skillen nytt navn. Fjerner dere del 3 i `personvern-og-uu.md`, fjern eller endre seksjonen også |
| `analyse-image/Dockerfile` | Navnet på virksomheten i kommentaren øverst | Bare tekst. Bytt hvis dere vil |

**Gi skillen nytt navn bare hvis dere må.** Navnet `vfk-kodegjennomgang` står
også i mappenavnet, i `name:` øverst i `SKILL.md` (må være lik mappenavnet), i `vm/installer.sh`, `vm/ny-bruker.sh`,
`vm/gjennomgang.sh` og `vm/status-rapport.sh`. Endrer dere det, må alle disse
endres samtidig. Navnet står også i rapportmalen, i teksten
`skann.sh` skriver til `skann-sammendrag.txt`, og i dokumentasjonen, men der er det bare tekst.

**Test etter hver endring.** Kjør en gjennomgang av en kodebase med kjent resultat
før og etter, og sammenlign rapportene. Små endringer i `SKILL.md` kan gjøre
rapportene tynnere uten at det er åpenbart. Se [BAKGRUNN.md](BAKGRUNN.md#kontrollpunkter-i-stedet-for-instruksjoner).

## Analyse-imaget

| Hvor | Hva | Hva dere gjør |
|---|---|---|
| Regelsettet fra Semgrep | Lisensen tillater bare intern bruk | Bygg imaget selv. Del ikke et ferdig bygget image med andre. Se [analyse-image/README.md](analyse-image/README.md#lisenser) |
| `analyse-image/regler/` | Egne regler for ASP.NET Core og Blazor, laget fordi Vestfold bruker .NET | Behold dem. Bruker dere andre rammeverk, kan dere legge til egne regler med testfiler på samme måte, se [Egne regler](analyse-image/README.md#egne-regler) |

## VM-en

| Hvor | Hva | Hva dere gjør |
|---|---|---|
| `vm/vfk-analyse.conf` | SMTP-server og avsender (`smtp.example.no`, `vfk-analyse@example.no`) | Fyll inn deres eget relay og en avsender relayet godtar. Se [vm/INSTALL.md](vm/INSTALL.md#7-konfigurer) |
| `vm/INSTALL.md`, steg 1 | Vertsnavn, IP-adresser, NTP og portgruppe | Bruk deres egne verdier. Eksemplene bruker `analyse01` og `10.0.0.x` |
| `vm/INSTALL.md`, steg 1 | Brannmuråpningene | Kontroller lista før dere bestiller åpninger. Når den sist ble kontrollert, står under [Nettverk](vm/INSTALL.md#nettverk) |
| `vm/rapportmal.docx` | Word-malen rapporten konverteres til | Legg inn deres egen mal med dette filnavnet, eller la være. Uten mal brukes standardoppsettet til pandoc |
| `vm/managed-settings.json` | Sperrene i Claude Code | Gjelder alle. Les gjennom, men endre bare hvis dere vet hvorfor |
| `vm/trivyignore.yaml` | Unntak for kjente sårbarheter i analyse-imaget, som helsesjekken ikke skal varsle om. Vurdert av Vestfold, med utløpsdato | Kopieres til `/etc/vfk-analyse/trivyignore.yaml` første gang og overskrives aldri. Vurder unntakene selv, og fjern dem dere ikke er enige i |

Navnene `vfk-analyse` (image, `/opt`, `/etc`, systemd-timere) og gruppa
`vfkanalyse` kan beholdes. De er bare navn.

## Claude-kontoer

Hver bruker logger inn i Claude Code med sin egen konto. Avklar før dere
starter:

- **Hvilken avtale kontoene hører til,** og at den tillater bruken. Del aldri en
  konto mellom flere.
- **Hvilken modell som skal brukes.** Se [BAKGRUNN.md](BAKGRUNN.md#valg-av-modell).
  Standarden settes med `CLAUDE_MODELL` i `vfk-analyse.conf`, og kan
  overstyres per jobb med `gjennomgang --modell`.
- **Hvor mange gjennomganger kontoene tåler.** Én stor gjennomgang kan bruke
  opptil halve bruksgrensen til en konto med standard dybde, og opp mot hele med
  grundig. En liten løsning bruker rundt en tidel med Opus. Se
  [BAKGRUNN.md](BAKGRUNN.md#forbruk-av-claude-kvoten).
- **Om innsendt kode kan sendes til Anthropic.** Claude Code sender koden den
  leser til Anthropics API. Avklar dette med personvernombudet og
  informasjonssikkerhet, særlig hvis koden kan inneholde personopplysninger.
  Hemmeligheter skannerne finner, sensureres i koden og i skanneresultatene
  før Claude Code leser dem. Personopplysninger i koden, for eksempel
  testdata, sensureres ikke.
