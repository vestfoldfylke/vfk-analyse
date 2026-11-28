# Sikkerhetsgjennomgang

Denne filen beskriver sikkerhetsdelen av gjennomgangen. Eies av sikkerhetsmiljøet — endringer her endrer kriteriene uten at resten av skillen røres.

Arbeidsdelingen er: **verktøy finner det mønstergjenkjenning kan finne, du finner det som krever forståelse av sammenhengen.** Les skanneresultatene først, les koden etterpå, og bruk lesingen til å avgjøre om verktøyfunnene faktisk er utnyttbare.

## Del 0 — Skanneresultatene

Skanningen er alltid kjørt før du starter, på den delte VM-en
(`gjennomgang`), sammen med sensurering av hemmeligheter og rydding av
innsendingen. Oppdraget oppgir resultatmappa.

**Kjør aldri skanningen på nytt**, og ikke enkeltverktøy, docker, git eller
python. Det er sperret, og resultatmappa er dokumentasjonen på hva som faktisk
ble sjekket: fire verktøy med låste versjoner, forhåndslastede regelsett og en
fast ekskluderingsliste, slik at rapporter fra ulike kjøringer er
sammenlignbare.

Oppgir oppdraget ingen resultatmappe, se «Uten skanneresultater» i Del 1.

### Om analysemiljøet

- **Spør aldri i en jobb uten bruker** (`claude -p` fra `gjennomgang`): ingen
  kan svare. Ta valget, og skriv valget og begrunnelsen i «Hva ble faktisk
  undersøkt». I en oppfølgingsøkt med en bruker til stede (`gjennomgang
  --behold`) kan du spørre når signalene motsier hverandre.
- **Fjernede filer og sensurerte verdier er forhold ved analysemiljøet**, ikke
  manglende filer eller ugyldig konfigurasjon i appen. `CLAUDE.md`, `.claude/`
  og `.mcp.json` er flyttet ut før du starter; skriv i rapporten at innholdet
  ikke er vurdert.
- **Filtellingen:** antallet filer opengrep skannet står i opengrep-linja under
  «Status per verktøy», totalen under «Antall filer». Hent lista med jq bare
  hvis du trenger filnavnene. Filer i `innsending-merknader.txt` er med i
  tallene, men ikke i koden du leser.

### Les i denne rekkefølgen

1. `skann-sammendrag.txt` — status per verktøy, versjoner, git, hva som ble
   utelatt, sårbare pakker bare osv-scanner fant, sikkerhetsanalysatorene i
   .NET-prosjektene og antall sensurerte verdier.
2. `sensurert.txt` — hvilke hemmeligheter som er erstattet med
   `[SENSURERT:<id>]`, hvor de sto, og hvor lange de var.
3. `innsending-merknader.txt` — hva som ble fjernet eller flyttet ut av
   innsendingen før du fikk den. Fila finnes alltid, og er tom når ingenting
   ble fjernet.

Les disse før du leser koden. Da vet du hva plassholderne og de manglende
filene betyr.

Resten av mappa:

| Fil | Innhold |
|---|---|
| `betterleaks.json` | Treff på hemmeligheter. `Kilde` er `historikk` (med commit, dato og forfatter) eller `arbeidskopi` (bare på disk, f.eks. en `.env` som ikke er i git) |
| `opengrep.json` | Treff fra statisk analyse, også fra `@code` i `.razor` |
| `trivy.json` | Sårbarheter, hemmeligheter, lisenser, konfigurasjon |
| `osv.json` | Sårbare pakker. Leser også `.csproj` uten lockfil, som trivy ikke ser |
| `skann-logg.txt` | Full kjørelogg med feilmeldinger |

Finnes `sensur-feilet.txt`, er sensureringen ikke fullført, og gjennomgangen
skulle ikke vært startet. Stopp: les ikke `betterleaks.json`, `trivy.json`
eller koden videre, og skriv ingen rapport. Si fra at resultatfilene kan
inneholde hemmeligheter i klartekst, og vis til `sensur-logg.txt`.

**Les statuslinjene i sammendraget før du tolker noe.** Et verktøy merket
`FEILET` leverte ikke resultat — det er ikke det samme som null funn, og skal
aldri fremstilles slik i rapporten. Står det `FEILET`, skal det stå i rapportens
«Hva ble faktisk undersøkt», og konklusjonen må ta høyde for at den delen av
gjennomgangen mangler.

### Sensurerte hemmeligheter

Hemmelighetene er erstattet med `[SENSURERT:<id>]` i koden og i alle
resultatfilene. Du skal ikke se verdiene. `sensurert.txt` har id, regel eller
nøkkelnavn, fil og linje, og lengden:

- **`S<n>`** er funnet av en skanner (betterleaks eller trivy), eller er en
  privat nøkkel. Utgangspunktet er at det er et funn: skriv fil, linje, type og
  id, og at den må rulleres. Står `(historikk, commit …)` bak stedet, ligger den
  i git-historikken. Skannerne gir også falske positiver, særlig
  `generic-password` og `generic-api-key`. Les koden rundt plassholderen: en
  konstant som heter `TemporaryPassword` i en klasse med metrikknavn, med
  lengde 33, er sannsynligvis et navn og ikke et passord. Forkast det da med
  en kort begrunnelse, som for andre treff.
- **`K<n>`** er sensurert bare fordi nøkkelnavnet (`ClientSecret`,
  `DB_PASSWORD`, `ApiKey` o.l.), et passord-ledd i en tilkoblingsstreng eller et
  passord i en URL tilsier det. Vurder ut fra fil, nøkkelnavn og lengde: en
  verdi på 20–90 tegn i `appsettings.json` eller `.env` som sjekkes inn, er
  sannsynligvis en ekte hemmelighet; skriv det som et funn med «verifiser
  manuelt». En verdi på 4–6 tegn er oftest en testverdi.
- Flere id-er på samme fil og linje (typisk en privat nøkkel som både
  betterleaks og PEM-regelen fant) er samme hemmelighet. Skriv det som ett funn.
- Står en plassholder et sted som ikke er listet i `sensurert.txt`, er samme
  verdi brukt flere steder (verdiene byttes ut overalt). Ta stedene med i
  funnet for den id-en. Det er ikke en ny hemmelighet.
- En `.pfx`, `.p12`, `.jks` eller `.keystore` er byttet ut med én tekstlinje
  (`[SENSURERT:S<n>] binær nøkkelfil, … byte`). Funnet er at nøkkelfila er
  sjekket inn, ikke at fila er ødelagt.
- Plassholderen i koden er ikke en feil i appen. Ikke skriv at koden har
  «ugyldig konfigurasjon» fordi det står `[SENSURERT:K1]`.
- Står det `Advarsler:` nederst i `sensurert.txt`, kunne en verdi ikke
  plasseres, og linja i koden kan inneholde hemmeligheten i klartekst. Les
  linja bare for å avgjøre typen, gjengi aldri verdien, og skriv funnet med fil
  og linje. Ta advarselen med i «Hva ble faktisk undersøkt».

Prøv aldri å gjette eller rekonstruere en sensurert verdi, og gjengi aldri en
verdi du likevel ser i klartekst.

### Hva som ble fjernet før gjennomgangen

`innsending-merknader.txt` forteller hva som ble gjort med innsendingen før du
fikk den, fordi det ellers kunne kjørt kommandoer eller lest filer på VM-en:
symlenker fjernet, `.git` flyttet ut (historikken er skannet, men har
hemmelighetene i klartekst), en `.git/config` med innstillinger som kan kjøre
kommandoer meldt, og `.claude/`, `.mcp.json`, `CLAUDE.md` eller
`CLAUDE.local.md` flyttet ut. At `.git` er flyttet ut, er ikke et funn. Ellers
er hver linje et funn:

- En symlenke som peker ut av prosjektet (til `/home`, `/etc`, `~/.ssh` og
  lignende), eller en `.git/config` med `fsmonitor`, `textconv`, filtre eller
  `alias`, er **høy** i modus mottak: det er et forsøk på å angripe den som
  vurderer koden, eller i beste fall et utviklermiljø som kjører kommandoer
  automatisk. Beskriv hva den pekte på eller hvilke innstillinger det var.
- `CLAUDE.md` og `.claude/` er vanlige i AI-kodede prosjekter og er ikke et
  funn i seg selv. Nevn i «Hva ble faktisk undersøkt» at innholdet ikke ble
  lest eller vurdert.

Står det samme i sammendraget under «Git» (MERK om `.git/config`), gjelder
det samme: skanneren brukte ikke innstillingene, men de er et funn.

Filer som er fjernet eller flyttet ut, mangler ikke i appen. De er bare ikke
med i det du leser.

### Git

**Gren, commit, dato, forfatter og arbeidskopi står i sammendraget** under
«Git». Bruk dem i rapporthodet. Kjør aldri git: `.git` er flyttet ut av koden
før du starter.

Om historikken faktisk ble skannet, står under «Git» (Modus), ikke i
`innsending-merknader.txt`. Er `.git` ufullstendig eller fraværende, er
historikken ikke skannet, og hemmeligheter som er fjernet i en senere commit
vil ikke være oppdaget. Skriv det i «Hva ble faktisk undersøkt».

### Sårbare pakker

**Bruk `trivy.json` først.** Sammendraget lister pakkene bare osv-scanner fant
(typisk NuGet-pakker i et `.csproj` uten `packages.lock.json`). Ta dem med; les
`osv.json` bare for detaljer om dem. Det sparer deg for å sammenligne to store
filer. osv-scanner ser bare de direkte avhengighetene i en `.csproj`, ikke de
transitive.

### Les JSON-filene med `jq`

Kjør `jq` som én enkel kommando med full sti til fila. Ikke bruk `cd`, `&&`,
pipe eller `docker` rundt den. Da passer den ikke lenger med tillatelsen, og
blir avvist:

```
jq '<uttrykk>' <resultatmappe>/opengrep.json
```

Bruk uttrykk som plukker ut feltene du trenger. **Les aldri JSON-filene med
Read.** Etter sensureringen ligger hver fil på én linje, og Read eller Grep tar
da med hele fila. Blir jq avvist, bruk Grep med `-o` og et smalt mønster (f.eks.
`"check_id":"[^"]*"`), og skriv i «Hva ble faktisk undersøkt» at JSON-filene
ikke kunne leses fullt.

Nyttige uttrykk:

| Hva | Uttrykk |
|---|---|
| Opengrep-treff kort | `[.results[] \| {regel:(.check_id\|split(".")\|last), fil:.path, linje:.start.line, alvor:.extra.severity, razor:(.extra.fra_razor // false)}]` |
| Treff fra egne regler | `[.results[] \| (.check_id\|split(".")\|last) as $r \| select($r\|startswith("vfk-")) \| {regel:$r, fil:.path, linje:.start.line}]` |
| Filer opengrep ikke kunne lese helt | `[.errors[] \| {fil:.path, type:.type}]` |
| Betterleaks-treff | `[.[] \| {kilde:.Kilde, fil:.File, linje:.StartLine, regel:.RuleID, commit:(.Commit[:8]), dato:.Date, forfatter:.Author}]` |
| Trivy-sårbarheter | `[.Results[]? \| .Target as $f \| .Vulnerabilities[]? \| {fil:$f, pakke:.PkgName, versjon:.InstalledVersion, fikset:.FixedVersion, id:.VulnerabilityID, alvor:.Severity}]` |
| Trivy-hemmeligheter | `[.Results[]? \| .Target as $f \| .Secrets[]? \| {fil:$f, linje:.StartLine, regel:.RuleID, alvor:.Severity}]` |
| Trivy-konfigurasjon | `[.Results[]? \| .Target as $f \| .Misconfigurations[]? \| {fil:$f, id:.ID, alvor:.Severity, tittel:.Title}]` |
| Trivy-lisenser | `[.Results[]? \| .Target as $f \| .Licenses[]? \| {fil:$f, pakke:.PkgName, lisens:.Name, alvor:.Severity}]` |
| OSV, én pakke | `[.results[].packages[] \| select(.package.name == "<navn>") \| {pakke:.package.name, versjon:.package.version, id:[.groups[].ids[0]], alvor:[.groups[].max_severity]}]` |

Ta aldri med feltene `Secret` eller `Match` i et jq-uttrykk, og gjengi aldri
selve hemmelighetsverdien i rapporten — oppgi fil, linje, regeltype og id. Et
treff med `Kilde: historikk` i en fil som ikke lenger finnes, er en hemmelighet
som er «fjernet» men fortsatt ligger i git. Et treff med `Kilde: arbeidskopi` i
en fil som ikke er i git (som `.env`), er ikke i historikken, men ble sendt inn
og kan ha vært delt videre.

### Tolke treffene

**Treff merket `fra_razor`** kommer fra `@code`-blokken i en `.razor`- eller
`.cshtml`-fil. Stien og linjenummeret peker på den opprinnelige fila. Markup
utenfor blokkene er bare dekket av de egne tekstreglene, så les den selv.

**Egne regler (`vfk-*`)** dekker ASP.NET Core og Blazor, som det offentlige
regelsettet nesten ikke har regler for. `vfk-aspnet-allow-anonymous` er INFO og
ikke et funn i seg selv: bruk treffene som liste over hva som er åpent før
innlogging (se «Hva er tilgjengelig før pålogging»).

**.NET-analysatorene.** Sammendraget lister hvert `.csproj` med om
`AnalysisModeSecurity=All` (eller tilsvarende) er satt. Står det `MANGLER` for
et web-prosjekt, skriv et funn med alvorlighet lav under «Funn»: sikkerhetsreglene i .NET SDK forstår både C# og Razor, men er ikke
slått på, så utvikleren får ingen advarsler i sitt eget bygg. Anbefal linja i
prosjektfila eller i `Directory.Build.props`. For testprosjekter er det ikke
et funn.

**Vurder treffene.** Skannerne gir rådata med falske positiver. For hvert
treff, avgjør om det er reelt i denne konteksten, og bruk lesing av koden rundt
til å bedømme utnyttbarhet. Et treff du forkaster, skal begrunnes kort — ikke
bare utelates.

## Del 1 — Det skanningen ikke dekker

Skannerne finner mønstre. Punktene under må du dekke ved å lese.

**Ingen del av gjennomgangen skal sende kode, filnavn, prosjekt-URL eller funn ut av miljøet.** Materialet du analyserer tilhører ikke deg, og kan inneholde persondata eller hemmeligheter. Nettsøk og nettoppslag er sperret på den delte VM-en; trenger du et oppslag, bruk det du vet, og skriv i rapporten at oppslaget ikke ble gjort.

### Filer du ikke får lest

Kommer du ikke til en fil — tillatelser, format, størrelse — skal det bli et eksplisitt funn, ikke noe du kompenserer for. Dette gjelder særlig konfigurasjonsfiler (`.env`, `appsettings.json`, `local.settings.json`, `config.*`), som er nettopp der en hardkodet hemmelighet ville ligget.

Utled aldri innholdet i en uleselig konfigurasjonsfil fra dokumentasjon eller README. Skriv i stedet et funn med alvorlighet middels: hvilken fil, hvorfor den ikke kunne leses, og at innholdet må verifiseres manuelt før produksjonssetting.

En fil med `[SENSURERT:…]` er ikke uleselig, og en fil som står i `innsending-merknader.txt`, mangler ikke i appen.

### Hemmeligheter i koden

Dette er det hyppigste og ofte alvorligste funnet i vibe-kodet kode. AI-verktøy skriver rutinemessig nøkler rett inn i kildekoden.

Skannerne og sensureringen har funnet det de kjenner igjen. Les i tillegg selv etter mønstre som `api_key`, `apikey`, `secret`, `password`, `passwd`, `token`, `connectionstring`, `client_secret`, `Pwd` i tilkoblingsstrenger, `Bearer `, samt filer som `.env`, `appsettings.json`, `local.settings.json`, `config.js`.

Se spesielt etter:

- Nøkler til eksterne tjenester (OpenAI, Azure, betalingsløsninger, e-posttjenester)
- Tilkoblingsstrenger til databaser med brukernavn og passord
- Tjenestekontoer og deres passord
- API-nøkler lagt i frontend-kode — der er de synlige for alle brukere uansett hvor de er lagret

**Git-historikken er skannet av betterleaks** når sammendraget sier «Modus: historikk». Treff med `Kilde: historikk` er hemmeligheter som ligger i historikken, også når de er fjernet fra filene. Det gjelder like fullt for et repo som bare finnes lokalt: pushes det til GitHub senere, følger hele historikken med.

Finnes ingen `.git`, noter det — da er historikk ikke en risiko, men det betyr også at du ikke kan se om hemmeligheter har vært der tidligere.

**Alle funne hemmeligheter behandles som kompromittert og må rulleres**, uavhengig av om appen settes i drift. Skriv dette eksplisitt i rapporten.

Gjengi aldri selve nøkkelverdien i rapporten. Oppgi filnavn, linjenummer, hva slags hemmelighet det er, og id-en fra `sensurert.txt`.

### Sårbare avhengigheter

Trivy og osv-scanner har sjekket kjente sårbarheter (se «Sårbare pakker» i Del 0). Se i tillegg etter:

- Kjente sårbarheter, særlig kritiske og høye
- Pakker som ikke lenger vedlikeholdes
- Manglende låsefil (`package-lock.json`, `poetry.lock`), som betyr at bygget ikke er reproduserbart
- Pakker med navn som ligner på kjente pakker — AI-verktøy hallusinerer av og til pakkenavn, og slike navn blir registrert av angripere («slopsquatting»). Vurder hver uvanlig pakke, og sett den under «Spørsmål til innsender» når du ikke kan avgjøre om den er den den utgir seg for å være.
- Lisenser som er uforenlige med offentlig virksomhet

### Statisk kodeanalyse

Opengrep (åpen fork av Semgrep) er kjørt med det offentlige regelsettet og egne regler for ASP.NET Core og Blazor. Behandle funnene som utgangspunkt for lesing, ikke som fasit — falske positiver er vanlige.

**Kjente grenser for .NET:** reglene finner mønstre i én fil, ikke dataflyt gjennom flere. Markup i `.razor` utenfor `@code` leses bare av tekstreglene. Roslyn-analysatorene krever bygg og kjøres ikke. Skriv dette i «Hva ble faktisk undersøkt» når appen er .NET.

### Uten skanneresultater

Brukes skillen utenfor vfk-analyse, uten resultatmappe, gjør en manuell gjennomgang. Kjør ingen verktøy som sender data ut eller bygger koden: ikke `npm audit`, `pip-audit`, `dotnet list package --vulnerable`, `dotnet restore` eller `npm install` på innsendt kode, og aldri `--config auto` i opengrep eller semgrep. De sender pakkelista eller prosjektinformasjon til et register, og `dotnet` kjører prosjektets byggelogikk.

Skriv det som en egen merknad øverst i «Hva ble faktisk undersøkt», formulert slik at leseren forstår begrensningen — for eksempel: «Ingen skanning ble kjørt. Hemmelighetssøk, avhengigheter og statisk analyse ble gjort ved manuell lesing. Funnene er derfor vurderinger og ikke etterprøvbare skanneresultater.»

Dette er ikke en unnskyldning, men informasjon beslutningstakeren trenger. En gjennomgang uten skannere kan fortsatt være nyttig — den kan bare ikke brukes som dokumentasjon på at appen er skannet.

## Del 2 — Manuell gjennomgang

Dette er der du finner det verktøyene ikke ser. Ta utgangspunkt i app-profilen fra kartleggingen.

### Hva er tilgjengelig før pålogging — obligatorisk sjekkpunkt

**Rapporten skal alltid svare på dette, også når svaret er «ingenting».**

Har appen pålogging, må du finne ut hva en besøkende ser og kan gjøre *før*
påloggingen er fullført. Det krever at du leser to ting sammen:

1. **Oppstartslogikken** — hva skjer når siden lastes? Hvilke grener finnes,
   og hva vises i hver av dem? Se særlig på hva som skjer når stille pålogging
   (`ssoSilent`, tilsvarende) *feiler* — den grenen treffer enhver besøkende uten
   aktiv økt, inkludert en helt utenforstående.
2. **Markupen** — hvilke elementer finnes i utgangspunktet, hvilke er skjult, og
   hva er det som faktisk slår skjulingen av?

Gjør sporingen konkret: finn hver `show()`, `hidden`, `display`, `disabled` eller
tilsvarende som styrer synlighet, og avgjør hvilken tilstand brukeren er i når
den kjører.

Spørsmålene du skal kunne svare på:

- Hvilke skjemaer, knapper og funksjoner er brukbare uten pålogging?
- Fungerer de faktisk, eller er de bare synlige? Test logikken, ikke bare CSS.
- Kan en uinnlogget besøkende produsere noe som ser offisielt ut — dokumenter,
  signaturer, kvitteringer, meldinger med organisasjonens logo eller navn?
- Finnes API-endepunkter som svarer uten gyldig token?
- Er noe av dette tilsiktet, eller en konsekvens av at feilgrenen ikke ble
  tenkt på?

Er funksjonalitet tilgjengelig uten pålogging uten at det er et bevisst valg, er
det et funn. Alvorligheten avhenger av hva som kan produseres eller hentes: kan
en utenforstående lage noe som utgir seg for å komme fra fylkeskommunen, er det
minst middels.

**Og motsatt: hva skjer når brukeren er ferdig?** Finnes det en måte å logge ut
på? Hvor lagres tilgangsbeviset, og blir det liggende? På delte maskiner — skoler,
tannklinikker, resepsjoner, møterom — betyr et token som blir liggende i
nettleseren at neste bruker arver forrige brukers identitet. Det er ikke en
teoretisk risiko i en fylkeskommune.

Skriv svaret under «Tilgjengelig uten pålogging» — aldri ingenting. Mangler
utlogging, eller blir tilgangsbeviset liggende, er det et funn under «Funn», og
seksjonen viser til id-en.

### Autentisering og tilgangskontroll

Manglende eller ødelagt tilgangskontroll er den vanligste alvorlige feilen i AI-generert kode, fordi modellen skriver funksjonalitet uten å modellere hvem som skal ha lov til hva.

- Finnes pålogging i det hele tatt?
- Er den løst mot Entra ID, eller har appen sin egen brukertabell med egne passord? Egen brukerhåndtering er nesten alltid et funn.
- Sjekkes autorisasjon på *hvert* endepunkt, eller bare i grensesnittet? En knapp som skjules i frontend er ikke tilgangskontroll — verifiser at serveren håndhever det.
- Kan en innlogget bruker nå andre brukeres data ved å endre en ID i URL-en?
- Finnes det administrasjonsfunksjoner uten ekstra beskyttelse?
- Er sesjoner håndtert forsvarlig (utløpstid, sikre cookie-flagg)?

### Inputvalidering og injection

- Bygges databasespørringer med strengsammensetning i stedet for parametere?
- Går brukerinput inn i systemkommandoer, filstier eller `eval`-lignende konstruksjoner?
- Skrives brukerinput ut i HTML uten escaping?
- Valideres filopplastinger på type, størrelse og innhold — og lagres de utenfor webroten?
- Valideres input på serversiden, eller bare i nettleseren?

### Dataeksponering

- Logges persondata, passord eller tokens?
- Returnerer feilmeldinger stakktrace eller intern struktur til brukeren?
- Er debug-modus slått på?
- Finnes det testdata, ekte persondata eller eksporter liggende i kodebasen?
- Sendes data til eksterne tjenester som ikke er avklart — analyseverktøy, feilrapportering, AI-API-er, CDN-er?

### Hva serveres ut?

Har appen en webserver, sjekk hva den faktisk eksponerer. Et vanlig mønster i
Node/Express er `express.static(__dirname)` — den serverer **hele prosjektmappa**,
ikke bare en `public`-katalog. Da kan enhver besøkende laste ned `server.js`,
`package.json`, `.env`-filer, README og alt annet som ligger der.

Konsekvensen er dobbel: kildekoden avslører hvordan appen virker og hvor
svakhetene er, og alt av konfigurasjon som ligger i mappa blir offentlig.

Se etter tilsvarende i andre rammeverk: statiske filer servert fra prosjektroten,
mappelisting slått på, eller kataloger som er eksponert uten å være ment for det.

**Dette er et selvstendig funn, ikke en detalj ved et annet.** Selv om det er
nøkkelen i en fil som gjør det synlig i øyeblikket, består problemet etter at
nøkkelen er fjernet.

### Selvhostede tredjepartsbibliotek

Ligger det kopier av tredjepartsbibliotek i repoet — typisk under `vendor/`,
`lib/`, `assets/js/` eller `wwwroot/lib/` — er de en del av det som kjører hos
brukerne, men de dårligst dekkede filene i hele kodebasen. Minifisert kode kan
ikke leses, opengrep utelater den, og trivy og osv-scanner finner den ikke fordi
den ikke er oppført i noe avhengighetsmanifest.

**Det gjør dem ikke trygge — det gjør dem uundersøkte.** Er det autentiserings-
eller kryptobibliotek, er de blant de mest kritiske filene i prosjektet.

Gjør derfor tre ting:

1. **Identifiser bibliotek og versjon.** Filnavn, versjonsstreng i toppen av fila,
   eller oppføring i `package.json`.
2. **Vurder kjente sårbarheter** for den versjonen ut fra det du vet. Nettoppslag
   er sperret på den delte VM-en; skriv at versjonen ikke er slått opp, og at
   det må gjøres før produksjonssetting.
3. **Vurder proveniens.** Finnes en integritetshash (SRI), og hvem har regnet den
   ut? En hash som er generert fra den samme fila den skal beskytte, er
   selvbekreftende — den beviser at fila ikke er endret siden hashen ble laget,
   ikke at fila stemmer med bibliotekets offisielle utgivelse. Den kontrollen må
   noen andre enn innsenderen gjøre.

Skriv i rapporten hvilke bibliotek som er selvhostet, hvilke versjoner, og at
innholdet ikke er skannet. Det er et funn om dekningen, ikke nødvendigvis om
appen.

### Nettverk og konfigurasjon

- Brukes HTTPS overalt, eller finnes det hardkodede `http://`-kall?
- Er CORS satt til å tillate alt (`*`)?
- Er sertifikatvalidering slått av noe sted? (Se etter `verify=False`, `rejectUnauthorized: false`, `ServerCertificateValidationCallback`.)
- Ligger konfigurasjon i koden i stedet for i miljøvariabler?

### Promptinjeksjon og AI-integrasjoner

Mange vibe-kodede apper kaller selv et AI-API. Da gjelder:

- Sendes brukerinput rett inn i en prompt uten skille mellom instruksjon og data?
- Kan modellens svar utløse handlinger i appen (kjøre kode, kalle API-er, skrive til database)?
- Sendes persondata til en AI-tjeneste, og hvor kjører den tjenesten geografisk?
- Ligger AI-nøkkelen i frontend?

## Vurdering av utnyttbarhet

For hvert funn av alvorlighet middels eller høyere: skriv én setning om hva en angriper faktisk kan oppnå, og hvem angriperen må være (uautentisert utenforstående, innlogget ansatt, administrator). Det er dette som skiller en brukbar rapport fra en liste med advarsler.

Ikke skriv eller kjør faktisk utnyttelseskode. Beskriv angrepet i klartekst.
