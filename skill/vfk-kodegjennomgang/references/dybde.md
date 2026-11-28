# Dybde: hvem leser hva, og hvordan kontrolleres rapporten

Oppdraget sier `Dybde: standard` eller `Dybde: grundig`. Står det ikke, bruk
standard. Dybden bestemmer hvor mye arbeid som legges i å finne og kontrollere
funn, ikke hvor strengt de vurderes. Alvorlighetsgrader, rapportmal og
grunnregler er de samme.

| | Standard | Grundig |
|---|---|---|
| Fordeling | Du velger selv | Fast: hovedagenten og subagent A, B og C |
| Feilklasser i `logikk.md` | Ja, alle besvares | Ja, alle besvares |
| Kontroll (SKILL.md steg 7) | Du kontrollerer selv | Egen subagent som ikke har lest koden |
| Driftsdokumentasjon | Lest der den angår funn og drift | Lest i sin helhet |

Skriv dybden i rapportens topptabell. Velg aldri en annen dybde enn oppdraget
sier, selv om kodebasen er liten eller stor; skriv heller i «Usikkerhet» at
grundig ville gitt bedre dekning.

## Fordeling av lesingen (SKILL.md steg 2)

**Standard:** Velg selv om du bruker subagenter, og si i rapporten hva du valgte
og hvorfor. Parallelt er raskere ved mange filer eller flere teknologier.
Sekvensielt gir bedre sammenheng, og mange av de alvorligste funnene ligger
mellom filer. Bruker du subagenter, gi hver av dem feilklassene for sin del,
etter tabellen under.

**Grundig:** Fordelingen er fast, så to gjennomganger av samme kode dekker det
samme. Ved mer enn rundt 40 kildefiler eller 5 000 linjer brukes subagentene i
tabellen; ellers gjør du alt selv i samme rekkefølge.

| Hvem | Leser | Feilklasser (`logikk.md`) |
|---|---|---|
| Hovedagenten | Inngangspunkter, oppstart og konfigurasjon, autentisering og autorisasjon, og minst én dataflyt ende til ende (inndata → lagring → visning eller utsending) | 6, 8, og sikkerhet Del 2 |
| Subagent A — logikk | Tjenester, beregninger, jobber, integrasjoner, datamodell og migrasjoner, tester | 1–7, 11 |
| Subagent B — grensesnitt | Sider, komponenter, skjemaer, CSS og klientkode | 1, 4, 5, UU og visuell profil, tilgang per side |
| Subagent C — drift | Skript, CI, containere, infrastrukturkode, installasjons- og driftsdokumentasjon (i sin helhet ved grundig), README | 3 (dokumentasjon mot kode), 5, 9, 10 |

Finnes ikke en del (et skript uten grensesnitt, en app uten driftsskript), faller
den subagenten bort. Rammene subagentene må få, står i
`mottak-og-prosess.md`. Hovedagenten leser selv det som binder delene sammen,
fordi mange av de alvorligste funnene ligger mellom filer.

## Kontroll før rapporten skrives (SKILL.md steg 7)

**Standard:** Gå selv gjennom alle funn av alvorlighet Middels eller høyere og
alle positive påstander og forkastede skannetreff i utkastet. Sjekk hver av dem
mot koden du allerede har lest, eller les det ene stedet på nytt. Ikke start
nye subagenter for dette.

**Grundig:** Gi en ny subagent, som ikke har lest koden før, denne lista:

1. alle funn av alvorlighet Middels eller høyere, med fil og linje
2. alle positive påstander og forkastede skannetreff, med fil og linje
3. svaret for hver feilklasse i `logikk.md`

Be den sjekke hvert punkt mot kildekoden og svare *bekreftet*, *avkreftet* eller
*uklart*, med fil og linje. Be den i tillegg lese de tre filene med mest
forretningslogikk og selv gå gjennom klasse 1–4 i `logikk.md` for dem. Den får
de samme rammene som de andre subagentene.

**Begge:** Rett rapporten etter kontrollen: avkreftede påstander fjernes eller
skrives om, nye funn tas med etter at du har sett dem i koden, og «uklart» står
under «Usikkerhet». Skriv i «Hva ble faktisk undersøkt» hvor mange punkter som
ble kontrollert, og hvor mange som ble endret.
