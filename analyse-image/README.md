# Analyse-imaget

Container-image med skanneverktøyene. Formålet er at skanningen skal kjøre likt
hver gang, uavhengig av hvem som kjører den og hva som er installert på maskinen.

Imaget bygges og brukes på [analyse-VM-en](../vm/README.md). Denne fila
beskriver selve imaget.

| Verktøy | Finner |
|---|---|
| **betterleaks** | Hemmeligheter i git-historikken og i alle filer på disk, også de som ikke er committet. Etterfølgeren til gitleaks, fra samme utvikler |
| **opengrep** | Kjente usikre kodemønstre, med det offentlige regelsettet fra Semgrep (ca. 2 100 regelfiler) og egne regler for ASP.NET Core og Blazor. Leser C# til og med versjon 14, og `@code` i `.razor` |
| **trivy** | Sårbare avhengigheter, hemmeligheter, lisenser og feilkonfigurasjon |
| **osv-scanner** | Sårbare avhengigheter, i tillegg til trivy. Leser `PackageReference` i `.csproj`, som trivy ikke ser uten `packages.lock.json` |

Regelsett, sårbarhetsdatabaser og misconfig-sjekker lastes ned **når imaget
bygges**, slik at selve skanningen kan kjøre uten nettverk.

## Filene

| Fil | Rolle | Krever nytt bygg ved endring |
|---|---|---|
| `Dockerfile` | Bygger imaget. Låste verktøyversjoner, forhåndslastede regelsett | Ja |
| `skann.sh` | Kjøres inne i containeren. Kjører de fire skannerne og skriver JSON og sammendrag | Ja |
| `kodeskann.sh` | Kjører opengrep i to runder: kildetreet, og `@code` trukket ut av `.razor` og `.cshtml`. Slår dem sammen til `opengrep.json` | Ja |
| `razor-til-cs.py` | Trekker `@code`- og `@functions`-blokkene ut som C# med samme linjenumre | Ja |
| `regler/` | Egne regler (`vfk-*.yaml`) og testfilene deres (`regler/test/`). Testfilene brukes også av selvtesten av `skann.sh` og `sensur.py` | Ja |
| `sjekk-regler.py` | Sjekker at de egne reglene gir nøyaktig treffene som er merket i testfilene. Kjøres i bygget | Ja |
| `forbered-regler.py` | Fjerner YAML som ikke er regler fra det offentlige regelsettet, og gir like id-er nye navn | Ja |
| `betterleaks.toml` | Hva betterleaks skal hoppe over: byggeutdata, IDE-filer, gamle rapporter. Samme format som gitleaks brukte | Ja |
| `sensur.py` | Erstatter hemmelighetene betterleaks fant med `[SENSURERT:S<n>]` i resultatfilene. Når `kjor-analyse.sh` får `--sensur-kode`, sensureres også koden: de samme verdiene, verdiene trivy fant, private nøkler, og verdier med nøkkelnavn som password, secret og token (`[SENSURERT:K<n>]`). Skriver `sensurert.txt` | Ja |
| `hent-osv-db.sh` | Laster ned OSV-databasene for åtte økosystemer under bygget | Ja |
| `kjor-analyse.sh` | Kjøres på verten. Sjekker at Docker svarer, lager utmappa, kjører skanningen og deretter sensureringen i hver sin herdede container, og stopper containeren ved tidsavbrudd | Nei, leses ved hver kjøring |

## Bygg

```bash
docker build -t vfk-analyse:1.0 .
```

Bygget laster ned verktøy, regelsett og sårbarhetsdatabaser (OSV-databasene
alene er rundt 300 MB), så det trenger nett til blant annet GitHub,
`osv-vulnerabilities.storage.googleapis.com` og `mirror.gcr.io`. Hele lista står
i [vm/INSTALL.md](../vm/INSTALL.md#nettverk). Det tar noen minutter. Se etter disse linjene som bekreftelse:

```text
/tmp/betterleaks.tar.gz: OK
/usr/local/bin/osv-scanner: OK
/tmp/trivy.tar.gz: OK
/usr/local/bin/opengrep: OK
Regelfiler installert: 2079 (fjernet 102 som ikke er regler, ga 4 like id-er nye navn)
Verifisering: filer skannet = 5, razor-filer = 1
Egne regler testet: 12, forventede treff 22 av 22, falske 0, uventede 0
OSV-databaser lastet ned: 8 økosystemer, 294M
OK: 466 rules (229 with validation, 237 without validation)
Selvtest av skann.sh: OK
Selvtest av sensur.py: OK
```

`OK` etter filnavnet betyr at SHA-256 stemmer med den låste verdien i
`Dockerfile`. Selvtesten kjører hele `skann.sh` på testfilene, som et git-repo
med ett web-prosjekt. Den stopper bygget hvis skriptet skriver noe til stderr,
hvis et verktøy ikke står som OK, hvis sammendraget mangler commit,
.NET-linja eller tallet for egne regler, hvis betterleaks ikke finner en
hemmelighet både i historikken og i en fil utenfor git, hvis osv-scanner ikke
finner den sårbare pakken i `Web.csproj`, eller hvis git kjører en kommando
fra den ondsinnede `.git/config` testen legger inn. Deretter kjøres `sensur.py`
på resultatet, og bygget stopper hvis en av testhemmelighetene finnes igjen i
koden eller resultatfilene, eller hvis `sensurert.txt` mangler de forventede
linjene. Antallet regelfiler kan avvike litt. Kommer linjene ikke, har
bygget stoppet. Det er meningen: et image med ubrukelige regler er verre enn
ingen image.

## Kjør

```bash
./kjor-analyse.sh --modus mottak ~/MinApp
./kjor-analyse.sh --modus egen ~/MittProsjekt
```

`--modus` skiller kode fra andre (`mottak`) fra egne prosjekter (`egen`), og
havner i navnet på utmappa: `MinApp-mottak-2026-11-21-1342`. Uten flagget står
det `ukjent`.

Resultatene havner i `<foreldermappe>/analyse-ut/<navn>-<modus>-<dato-tid>/`. Vil
du ha dem et annet sted, gi stien som andre argument. Skriptet nekter å legge dem
inne i koden som analyseres. Da ville neste kjøring lest dem som en del av
kodebasen.

`--sensur-kode` sensurerer hemmelighetene også i selve koden, ikke bare i
resultatfilene. **Det endrer filene i mappa som analyseres, så bruk det bare på
en kopi.**

Vanligvis starter du ikke skriptet selv. På VM-en kjører `gjennomgang` det for
hver jobb, med `--sensur-kode` på jobbkopien, før Claude Code startes.

| Miljøvariabel | Standard | Virkning |
|---|---|---|
| `VFK_ANALYSE_IMAGE` | `vfk-analyse:1.0` | Imaget som brukes |
| `VFK_ANALYSE_TIMEOUT_MIN` | `30` | Tidsgrense for skanningen |
| `VFK_ANALYSE_USER` | tom | Kjør containeren som `uid:gid`. VM-en bruker det for å kjøre containeren som brukeren som bestilte jobben |

### Slik startes containeren

| Flagg | Hvorfor |
|---|---|
| `--network none` | Ingen trafikk ut. Alt som trengs, ligger i imaget |
| `--read-only` | Containerens eget filsystem kan ikke endres |
| `--tmpfs /tmp` og `HOME=/tmp` | opengrep, trivy og git skriver til hjemmemappa ved oppstart. Skriveplassen ligger i minnet og forsvinner etterpå |
| `--cap-drop ALL` | Ingen Linux-capabilities |
| `--security-opt no-new-privileges` | Hindrer rettighetseskalering via setuid |
| `-v "$SRC:/src:ro"` | Koden monteres skrivebeskyttet |
| `--memory 4g --cpus 2 --pids-limit 512` | En innsending med en uendelig løkke skal ikke ta ned verten |
| `--init` og `--name` | Ved tidsavbrudd stoppes containeren med `docker kill`. Før ble bare docker-klienten stoppet, og containeren fortsatte |

Docker-socketen monteres bevisst ikke inn: tilgang til den er tilgang til
verten. Containeren kjører som en vanlig bruker, ikke root.

**Hvorfor uten nettverk:** containeren leser kode som kan være ukjent eller
ondsinnet. Uten nett kan den ikke sende noe ut, uansett hva som ligger i koden.
Konsekvensen er at sårbarhetsdatabasene er like ferske som imaget. Bygg det på
nytt jevnlig, for eksempel månedlig. VM-en gjør det automatisk.

## Resultater

| Fil | Innhold |
|---|---|
| `skann-sammendrag.txt` | Les denne først: kontrollsum og filantall, status per verktøy, versjoner, hva som ble utelatt, om .NET-prosjektene har slått på sikkerhetsanalysatorene (`AnalysisModeSecurity`), og gren, commit, dato og forfatter. Tidene er i norsk tid |
| `betterleaks.json` | Treff på hemmeligheter, med fil og linje. `Kilde` er `historikk` (med commit, dato og forfatter) eller `arbeidskopi` (bare på disk) |
| `opengrep.json` | Treff fra statisk analyse. Treff fra `@code` i `.razor` er merket `extra.fra_razor` og peker på linjen i `.razor`-fila |
| `trivy.json` | Sårbare pakker, hemmeligheter og lisenser |
| `osv.json` | Sårbare pakker. Pakkene som bare osv-scanner fant, står også i sammendraget |
| `skann-logg.txt` | Full kjørelogg |
| `sensurert.txt` | Hva som er sensurert: id, regel eller nøkkelnavn, fil, linje og lengde. Aldri verdien |
| `sensur-logg.txt` | Utskriften fra sensureringen. Se her hvis `sensur-feilet.txt` finnes |
| `sensur-feilet.txt` | Finnes bare hvis sensureringen feilet. Da kan resultatfilene ha hemmeligheter i klartekst, og Claude Code skal ikke lese dem |

**Sensurering.** Etter skanningen kjører `kjor-analyse.sh` `sensur.py` i en egen
container med samme herding. Verdiene betterleaks fant, erstattes med
`[SENSURERT:S<n>]` i alle resultatfilene, slik at Claude Code ikke ser dem.
Med `--sensur-kode` sensureres også koden: verdiene trivy fant, verdier for
nøkler som `ClientSecret` og `DB_PASSWORD` i konfigurasjonsfiler, passord i
tilkoblingsstrenger og URL-er (`[SENSURERT:K<n>]`), private nøkler og binære
nøkkelfiler. **`--sensur-kode` endrer filene: bruk det bare på en kopi.** VM-en
gjør det på jobbkopien. Til slutt sjekkes det at ingen av verdiene finnes igjen;
ellers skrives `sensur-feilet.txt`. Et sammendrag av sensureringen legges til
nederst i `skann-sammendrag.txt`.

**Les statuslinjene.** `FEILET` betyr at verktøyet ikke leverte resultat. Det er
ikke det samme som null treff.

**Treff er ikke det samme som funn.** Skannerne gir rådata med falske positiver.
Vurderingen, altså hva som faktisk kan utnyttes og hvor alvorlig det er, gjøres
av skillen.

**Sporbarhet.** `skann.sh` beregner en SHA-256 over alle filer unntatt `.git`.
Den identifiserer innsendingen også når det ikke finnes git-historikk, og lar
noen senere kontrollere at det som settes i drift, er det samme som ble vurdert.

## Versjoner

Versjonene er låst som `ARG` øverst i `Dockerfile`. Gjeldende versjon finner du
her:

- betterleaks: <https://github.com/betterleaks/betterleaks/releases> (bruk 1.x;
  versjon 2 har nytt kommandolinjegrensesnitt, og `skann.sh` er skrevet for 1.x)
- osv-scanner: <https://github.com/google/osv-scanner/releases>
- trivy: <https://github.com/aquasecurity/trivy/releases>
- opengrep: <https://github.com/opengrep/opengrep/releases>
- regelsettet: <https://github.com/semgrep/semgrep-rules> (commit i
  `SEMGREP_RULES_COMMIT`)

Hver binærfil er også låst med SHA-256 (`*_SHA256_AMD64` og `*_SHA256_ARM64`).
For betterleaks står verdiene i `checksums.txt`, for trivy i `*_checksums.txt` og
for osv-scanner i `osv-scanner_SHA256SUMS` på utgivelsessiden. For opengrep
viser GitHub `sha256:` ved hver fil på utgivelsessiden. Endres en
versjon, må sjekksummene endres samtidig, ellers stopper bygget.

**Lås versjonene bevisst, og oppdater dem planlagt.** En rapport fra i dag og en
fra om et år skal være sammenlignbare. Da kan ikke verktøyene endre seg uten at
noen har bestemt det.

Feiler bygget på nedlasting, er det nesten alltid et versjonsnummer eller et
filnavnmønster som har endret seg. Rett `ARG`-verdien og bygg på nytt.

## Egne regler

`regler/vfk-csharp.yaml` har regler i språket `csharp`. De kjøres både på
kildetreet og på `@code`-blokkene fra `.razor`. `regler/vfk-tekst.yaml` har
tekstregler (`regex`) for innstillinger i `.cs`, `.razor` og `appsettings*.json`.
Reglene dekker blant annet `MarkupString`, `eval` via JS-interop, slått av
antiforgery og token-validering, CORS for alle, rå SQL i EF Core og
`AllowAnonymous`.

Ny regel:

1. Legg den i riktig fil, med id som starter på `vfk-`.
2. Legg testtilfeller i `regler/test/`: en kommentar med `ruleid: <id>` på
   linja over kode som skal gi treff, og `ok: <id>` over kode som ikke skal det.
   Markøren virker i alle filtyper (`//`, `@* *@`, en JSON-verdi).
3. Bygg. Bygget stopper hvis en regel mangler treff, gir falske treff eller
   treffer der det ikke er merket.

Syntaksen er den samme som for Semgrep-regler:
<https://semgrep.dev/docs/writing-rules/rule-syntax>.

## Lisenser

- opengrep er LGPL-2.1, betterleaks MIT, trivy og osv-scanner Apache-2.0.
- **Regelsettet fra Semgrep (`semgrep-rules`) har en lisens som bare tillater
  intern bruk.** Derfor ligger det ikke i repoet, men hentes når imaget
  bygges. Hver virksomhet bygger sitt eget image. Et ferdig bygget image skal
  ikke deles med andre.
- De egne reglene i `regler/` har samme lisens som repoet (MIT).

## Hva imaget ikke gjør

- **Bygger eller kjører ikke appen.** Det ville kjørt vilkårlig kode fra
  prosjektet.
- **Vurderer ikke treffene.** Det er skillens jobb.
- **Dekker ikke alt.** Regelsettene fanger kjente usikre mønstre, ikke
  logikkfeil, manglende tilgangskontroll eller arkitekturproblemer. At skannerne
  er stille, betyr ikke at appen er ren.

## Fallgruver vi har truffet

- **Git nekter å lese bind-monterte repoer** («dubious ownership»), fordi filene
  eies av verten og containeren kjører som en annen bruker. Da ble
  git-historikken aldri skannet, uten at det syntes. Imaget setter
  `safe.directory '*'` på systemnivå.
- **trivy hopper over devDependencies som standard.** Et bibliotek kan stå som
  devDependency og likevel kjøre i produksjon. `skann.sh` bruker
  `--include-dev-deps`.
- **Semgrep kunne ikke lese moderne C#.** Semgrep Community Edition støtter C#
  bare til versjon 13, og ga parsefeil i 21–24 % av C#-filene i to
  Blazor-apper (primærkonstruktører, collection expressions). Filene ble telt
  som skannet. Byttet til opengrep ga 0–1 filer med parsefeil, og
  skanningen tok 10 sekunder i stedet for 2,5 minutter.
- **Like regel-id-er blir hoppet over.** Opengrep lager id-en av mappestien og
  id-feltet og bruker bare én regel per id. Fire C#-regler for SSRF hadde samme
  id. `forbered-regler.py` gir dem nye navn, og bygget stopper hvis opengrep
  melder `Duplicated rule id`.
- **Gamle rapporter i prosjektmappa ga treff på sine egne funn.** Derfor skal
  utmappa ligge utenfor koden, og skanneresultatene er utelatt i `betterleaks.toml` og
  `skann.sh`.
- **Git Bash på Windows skriver om stier** som `/src` til Windows-stier, og
  monteringen feiler. `kjor-analyse.sh` setter `MSYS_NO_PATHCONV=1`.
- **Hemmelighetsskanneren finner ikke alt.** En API-nøkkel som ser ut som en
  GUID, gir ingen treff. Det er skillens kodelesing som fanger slikt.
- **Git kjører kommandoer fra repoets egen konfigurasjon.** `core.fsmonitor`,
  `textconv` og `clean`-filtre i `.git/config` kjøres av `git diff`,
  `git ls-files` og `git log -p`, og av gitleaks, som ble brukt før betterleaks.
  En innsendt zip kan ha slike.
  `skann.sh` kjører derfor git mot en renset git-katalog i `/tmp`, og melder
  innstillingene i sammendraget. Selvtesten i bygget kontrollerer dette.
- **Gitleaks skannet bare historikken når `.git` fantes.** Filer som ikke var
  committet, som `.env` og `appsettings.Development.json`, ble aldri skannet
  for hemmeligheter. Betterleaks kjøres nå både mot historikken og mot
  arbeidskopien, og treffene slås sammen.
- **Trivy ser ikke NuGet-pakker uten `packages.lock.json`.** De fleste
  .NET-prosjekter ga dermed «0 sårbarheter». osv-scanner leser `.csproj`.
- **En skanning som hang, blokkerte alle jobber.** `timeout` stoppet bare
  docker-klienten. `kjor-analyse.sh` stopper nå containeren.
