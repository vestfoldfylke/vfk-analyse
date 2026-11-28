# Bakgrunn

Hvorfor løsningen finnes, hvordan den er tenkt brukt, og hva den har funnet i
praksis. Erfaringene er fra Vestfold fylkeskommune, høsten 2026.

## Problemet

Ansatte lager applikasjoner med AI-verktøy. Det er ikke lenger uvanlig, og
kvaliteten er ofte overraskende god. Så kommer spørsmålet: kan denne settes i
drift?

IT har i praksis hatt to svar. **Nei**, og da tas løsningene i bruk uten at noen
har sett på dem. Eller **ja**, og da eier virksomheten en applikasjon ingen har
vurdert, ingen er ansvarlig for og ingen forstår om to år.

Løsningen gir et tredje svar: en definert løype med kjente krav, som ender i et
beslutningsgrunnlag.

## Mottaksrutinen

Gjennomgangen er ett steg i en større rutine. Det er nødvendig å kjenne hele
løypa for å tolke rapportene riktig.

| Steg | Hva som skjer | Hvem |
|---|---|---|
| 1 | Innsender leverer koden, ofte på egen GitHub-konto | Innsender |
| 2 | Koden skannes | IT |
| 3 | **Gjennomgang: koden leses og rapporten skrives** | IT |
| 4 | Vurdering av nytte: skal dette implementeres? | Virksomheten |
| 5 | Koden flyttes til virksomhetens GitHub | IT eller utviklingsteamet |
| 6 | Eier utpekes | Linjeleder |
| 7 | Infrastruktur, logging og overvåking etableres, og løsningen settes i drift | IT |

Løsningen dekker steg 2 og 3. Steg 4–7 er beslutninger og arbeid som ligger hos
virksomheten.

At repoet ligger på en privat konto, at ingen eier er utpekt og at drift ikke er
bestilt, er derfor **ikke** funn ved koden. Det er steg som ikke er kommet ennå,
og skillen er instruert om å føre dem under «Spørsmål til innsender» og «Neste
steg». Bruker dere en annen rutine, se [TILPASNING.md](TILPASNING.md).

**Sporbarhet.** Rapporthodet oppgir gren, commit-hash, dato og forfatter for
siste commit, og skanningen beregner en kontrollsum av alle filene. Da kan flyttingen
i steg 5 skje fra nøyaktig den versjonen som ble vurdert, og man kan senere slå
fast om det som kjører, er det samme som ble godkjent. Gjennomgangen dekker
alltid hele kodebasen, aldri en diff.

### Hva steg 7 faktisk innebærer

Å sette en løsning i drift er mer enn å gi den et sted å kjøre. Tre ting må
normalt på plass, og de er sjelden med i det som sendes inn:

- **Autentisering foran applikasjonen.** Innsendte løsninger har enten ingen
  pålogging, eller en pålogging utvikleren har laget selv. Tenk deg en portal
  med egenlaget pålogging der feilhåndteringen slipper forespørselen gjennom
  når innloggingen feiler: da er den brukbar uten å være innlogget. Med
  autentisering på plattformnivå ville applikasjonen aldri sett en
  uautentisert forespørsel.
- **Logging** som andre enn utvikleren kan lese.
- **Overvåking og bruksmåling.** Da er «er denne fortsatt i bruk?» noe man kan
  slå opp, ikke noe man må spørre eieren om.

Å rette funnene fra en gjennomgang tar som regel timer. Å gjøre en løsning
driftbar kan ta mer, og det bør regnes inn i hva en overtakelse koster.

## Hva gjennomgangene har funnet

Typiske eksempler på hva slags funn det dreier seg om. Eksemplene er laget for
å illustrere, og gjelder ingen bestemt løsning:

- **En API-nøkkel som ligger i JavaScript-koden som sendes til nettleseren,**
  og dermed er synlig for enhver besøkende. Nøkkelen ser ut som en GUID, så
  hemmelighetsskanneren kjenner den ikke igjen.
- **En webserver som serverer hele prosjektmappa,** slik at kildekoden og
  konfigurasjonsfilene kan lastes ned av den som vet hvor de ligger.
- **Et skjema som lager offisielle dokumenter med virksomhetens logo,** og som
  kan brukes uten å logge inn, med et hvilket som helst navn.
- **Standardverdier som aldri trer i kraft.** En `Enum.TryParse` uten sjekk av
  returverdien gir det mest detaljerte loggnivået, og applikasjonen sender langt
  mer til en ekstern loggtjeneste enn noen har tenkt.
- **En side som sender titalls samtidige forespørsler** mot en ekstern
  leverandør ved hver visning, og stopper når leverandøren begrenser trafikken.
- **En databasemigrering som fjerner tilgangskontrollen** uten at noe erstatter
  den.

**Skannerne finner sjelden slikt.** Det kommer fram når koden leses og forstås i
sammenheng.

Det motsatte er også verdt å nevne: den AI-genererte koden var gjennomgående
velskrevet, og den best dokumenterte av kodebasene var vibe-kodet. Problemet er
ikke lenger dårlig kode. Det er kode som ser bra ut, og som ingen har vurdert.

## Hvorfor ikke bare spørre en AI

Man får en god analyse av å be et AI-verktøy se på et prosjekt. Forskjellen ble
målt med samme kode og samme modell, med og uten den faste metoden:

| | Uten metode | Med metode |
|---|---|---|
| Tidsbruk | 2 minutter | 15 minutter |
| Skanning kjørt | Nei | Ja |
| Rapport lagret | Nei | Ja |
| Sporbarhet til kodeversjon | Nei | Ja |
| Oppgir hva som *ikke* ble undersøkt | Nei | Ja |

Metoden tilfører fire ting:

- **Etterprøvbarhet.** Rapporten oppgir verktøy og versjoner, hvor mange filer
  som ble lest, og hva som ikke ble undersøkt.
- **Obligatoriske kontrollpunkter.** Hver gang en gjennomgang bommet på noe
  viktig, ble det gjort om til et fast punkt rapporten må svare på.
- **Sporbarhet** til nøyaktig den versjonen av koden som ble vurdert.
- **Isolasjon.** Fremmed kode åpnet på en arbeidsmaskin får tilgang til alt
  maskinen har tilgang til. Her leses den på en egen VM.

### Hvorfor ikke den innebygde sikkerhetsgjennomgangen

Claude Code har en innebygd sikkerhetsgjennomgang (`/security-review`, og en
tilsvarende GitHub Action). Den er diff-basert: den vurderer endringer mot en
annen gren. Ved mottak finnes det sjelden en relevant historikk, ofte ikke en
remote engang. Denne løsningen vurderer hele kodebasen, kjører låste verktøy i
en container, dekker mer enn sikkerhet og ender i en beslutning.

Den innebygde er fortsatt nyttig, men til noe annet: som kontroll av pull
requests i repoer som allerede er i drift.

## Kontrollpunkter i stedet for instruksjoner

Et funn av typen «uinnloggede kan bruke funksjonen» kom bare med i noen av
kjøringene så lenge skillen bare ba om å sjekke tilgang. Etter at «Tilgjengelig
uten pålogging» ble en seksjon i rapporten som ikke kan stå tom, kom det med hver
gang.

Prinsippet er verdt å gjenbruke når dere tilpasser skillen: **vil du at noe skal
bli undersøkt hver gang, gjør det til et felt som må fylles ut, ikke en
instruksjon om å huske det.**

Det motsatte gjelder også. Da mottaksrutine, arkivregler og publiseringsregler
ble lagt rett inn i `SKILL.md`, vokste den fra 127 til 459 linjer, og
kodelesingen havnet langt nede. Rapportene ble merkbart tynnere. Hold `SKILL.md`
kort, legg detaljene i referansefilene, og test etter hver endring.

## Hva rapporten er, og ikke er

**Gjennomgangen kjøres av IT, ikke av innsender.** Rapporten må tolkes: er en
gradering riktig, er et treff en falsk positiv, henger to funn sammen. Løypa har
både flagget forhold som viste seg å være greie, og gradert noe for lavt. Begge
deler ble fanget opp fordi noen med fagkompetanse leste rapporten.

**Gjennomgangen finner ikke nøyaktig det samme hver gang.** Skanningen og de
påkrevde seksjonene er stabile, men funn som krever et resonnement ingen har bedt
om på forhånd, varierer mellom kjøringer. Hver gang samme app er kjørt to ganger,
har den andre funnet noe den første ikke fant. For innsendinger med reell risiko
er en ekstra kjøring verdt tiden.

Rapporten forteller hvor man skal se. Den erstatter ikke at noen ser.

## Valg av modell

Skillen bestemmer hva som undersøkes. Modellen bestemmer hvor grundig. Målt på
samme kodebase, samme commit og samme skanneresultater, der eneste forskjell var
modellen:

| | Sonnet 5 | Opus 5 |
|---|---|---|
| Funn totalt | 5 | 17 |
| Kapasitetsproblem mot ekstern leverandør | Nei | Ja |
| Logikkfeil i en av visningene | Nei | Ja |
| Logostørrelse kontrollert mot designmanualen | Nei | Ja |

Begge fulgte rapportstrukturen og fylte ut alle påkrevde punkter. Det er
skillens fortjeneste. Forskjellen lå i hvor grundig koden ble lest.

Med Sonnet 5.5 og Opus 5.5 på en liten webapp (600 linjer) var forskjellen
mindre: samme anbefaling og like mange middels funn, men færre lave funn og en
kortere kontroll. Sonnet brukte rundt en tredjedel av kvoten. Se tabellen under
[Forbruk av Claude-kvoten](#forbruk-av-claude-kvoten).

**Anbefaling:** bruk den kraftigste modellen for vurderinger som skal ende i en
driftsbeslutning. For gjennomgang av egne prosjekter holder en rimeligere modell
godt.

**Slik velges modellen.** `CLAUDE_MODELL` i `vfk-analyse.conf` er standarden for
alle jobber. Er den tom, brukes Claude Codes egen standardmodell. Den som starter en jobb, kan overstyre for den ene jobben med
`gjennomgang --modell sonnet` (eller en full modell-id). Modellen står i
e-postemnet og i rapporthodet. Forbrukslinja viser alle modellene jobben
faktisk brukte, også subagentenes.

## Forbruk av Claude-kvoten

En grundig gjennomgang koster mye. Én gjennomgang av en Blazor-app på rundt
18 000 linjer brukte 29–43 % av bruksgrensen til en Claude-konto med standard
dybde og Claude Codes standardmodell (Opus). Det betyr bare et par store
gjennomganger per konto før grensen nås.

Alle prosentene i dette dokumentet er andeler av bruksgrensen til **en
premium-plass i Claude Team**, med modellen som er oppgitt (Opus der ingenting
annet står). Andre abonnement har andre grenser,
så prosentene kan ikke overføres direkte. Den beregnede kostnaden i USD kan
overføres: den regnes ut av Claude Code etter API-priser og står i e-posten og
i `forbruk.txt` for hver jobb.

Det er tre grunner til forbruket, og alle er bevisste valg:

- **All kode leses linje for linje.** Rapporten oppgir hvor mange filer som ble
  lest av hvor mange. Funnene som betyr mest, de som skannerne ikke ser, kom
  fram ved lesing (se [Hva gjennomgangene har funnet](#hva-gjennomgangene-har-funnet)).
- **Den kraftigste modellen gir flere funn.** Se tabellen over.
- **Skillen kan dele arbeidet på subagenter.** For store kodebaser gir det
  bedre dekning innenfor tidsgrensen, men hver subagent leser sin del med egen
  kontekst, og det koster ekstra. Med `--dybde grundig` er fordelingen fast, og
  forbruket omtrent dobbelt (se under).

**VM-en beholder full grundighet.** Vi har valgt ikke å spare kvote
ved å bytte modell eller sperre subagenter. En rapport som skal brukes som
beslutningsgrunnlag, er verdt forbruket. Planlegg heller bruken:

- Ikke start flere store gjennomganger rett etter hverandre på samme konto.
  Sjekken før start ser bare at kvoten ikke er brukt opp, ikke hvor mye som er
  igjen, og en jobb kan stoppe halvveis.
- Send bare koden som skal vurderes. Tredjepartskode (`node_modules`, `bin`,
  `obj`) og genererte filer øker forbruket uten å gi funn.
- Vil en virksomhet likevel bruke en rimeligere modell, settes det med
  `CLAUDE_MODELL` i `vfk-analyse.conf`. Det påvirker rapportkvaliteten.

## Dybde: standard eller grundig

Den som starter en gjennomgang, velger dybde med `--dybde`. Begge nivåene leser
all kode og svarer på de samme feilklassene (`references/logikk.md`):
tilstand, kontrakter med eksterne systemer, «ingen data» som blir 0,
samtidighet, feilhåndtering, grenseverdier, tid, språk og tegn, tilgang som
standard, forsyningskjede, gjenoppretting og duplisert logikk. Forskjellen er
hvor mye arbeid som legges i å finne og kontrollere funnene.

| | Standard | Grundig |
|---|---|---|
| Hvem leser | Hovedagenten, og subagenter etter eget valg | Fast fordeling: hovedagenten, og subagenter for logikk, grensesnitt og drift |
| Kontroll av funn og påstander | Hovedagenten selv | Egen subagent som ikke har lest koden før |
| Driftsdokumentasjon | Der den angår funn og drift | I sin helhet |
| Passer til | Underveis i utviklingen | Mottak og beslutning om produksjon |

**Målt på samme kodebase og commit** (Blazor-app, rundt 18 000 linjer, Opus).
Fasiten er 8 funn som er bekreftet i koden, samlet fra alle kjøringene:

| Kjøring | Kvote | Fasitfunn | Annet |
|---|---|---|---|
| Standard (1), uten sjekkliste | 29 % | 5 av 8 | Fant kontrastfeilen |
| Standard (2), uten sjekkliste | ikke målt | 3 av 8 | Fant kontrastfeilen. Påsto feilaktig at typografien var i orden |
| Grundig | 59 % | 8 av 8 | 4 nye funn fra kontrollen. Overså kontrastfeilen og påsto at kontrasten var i orden |
| Standard, med sjekkliste | ca. 34 % | 8 av 8 | Fant også to av de fire nye funnene fra grundig. Overså kontrastfeilen på samme måte |
| Standard, med sjekkliste og kontrasttabell | ca. 43 % | 7 av 8, og det siste nevnt som sovende | Fant kontrastfeilen (3,79:1) og et nytt funn i SVG-saneringen. Lengste rapport |

De to standardkjøringene uten sjekkliste brukte samme skill, men fant ulike
funn: den ene logikkfeilene i appen, den andre driftsfunnene. Sjekklista over
feilklasser ga standard samme dekning av fasiten som grundig, til litt over
halve prisen. Ingen av kjøringene var fullstendig.

Forbruket varierer også mellom kjøringer med samme dybde: standard har brukt
fra 29 til 43 % på samme kode. Regn med opptil halve bruksgrensen for en stor
kodebase med standard, og hele for grundig.

En liten løsning koster langt mindre. Samme statiske webapp i TypeScript (24
filer, av dem 20 kildefiler, rundt 600 linjer egen kode) ble kjørt tre ganger med standard, med
eksakt forbruk fra Claude Code:

| Kjøring | Modell | Kvote | Beregnet kostnad | Tid | Runder | Funn | Hva rapporten svarer på |
|---|---|---|---|---|---|---|---|
| `--modus egen` | Opus 5.5 | 10 % | 2,19 USD | 6 min | 47 | 3 middels, 11 lave | Prioritert liste over hva som bør rettes |
| `--modus mottak` | Opus 5.5 | 10 % | 2,24 USD | 5 min | 51 | 3 middels, 9 lave | «Kan settes i drift etter utbedring», 10 spørsmål til innsender, neste steg i mottaksrutinen |
| `--modus mottak --modell sonnet` | Sonnet 5.5 | ca. 3 % | 1,00 USD (0,97 i en ny kjøring) | 4 min | 46 | 3 middels, 5 lave og et samlepunkt med mindre forhold | Samme anbefaling, med spørsmål til innsender og neste steg |

Alle tre leste alle 20 kildefilene og besvarte alle 11 feilklassene, uten
subagenter. De to Opus-kjøringene hadde samme kjerne, men hver av dem hadde
to–tre funn den andre manglet. Det ene var middels i den ene kjøringen og ikke
med i den andre. Modusen endrer hva rapporten svarer på, ikke prisen.

Sonnet kostet under halvparten i USD og rundt en tredjedel av kvoten. Den
fulgte rapportstrukturen og kom til samme anbefaling, men rapporten var
kortere (276 mot rundt 360 linjer), kontrollen omfattet 11 mot 14 punkter, og
flere lave forhold var slått sammen i ett punkt. Den ga også rapportfila et
annet navn enn malen sier. Derfor bestemmer `gjennomgang` filnavnet, uansett modell.

Det betyr tre ting:

- **Ingen kjøring er fullstendig.** Rapporten er et utvalg av det som er feil.
  Positive påstander («i orden», «falsk positiv») bør leses like kritisk som
  funnene.
- **Grundig gir mest per kjøring**, men koster dobbelt. Start den når kvoten er
  nesten ubrukt, ellers kan jobben stoppe halvveis.
- **For innsendinger med reell risiko:** kjør grundig, eller kjør standard to
  ganger og les begge rapportene.

Små løsninger (under rundt 40 kildefiler eller 5 000 linjer) leses av
hovedagenten alene, også med grundig. Med standard velger agenten selv, og på
små løsninger leste den alt selv i målingene. Der er forskjellen bare
kontrollsteget, og grundig koster lite ekstra.

## Eierskap når ingen kan lese koden

Den vanskeligste konsekvensen av vibe-koding løses ikke av noen teknisk
gjennomgang.

En som ikke leser kode, kan be et AI-verktøy rette funnene, og rapporten er
skrevet med filnavn, linjenumre og konkrete forslag nettopp for det. Men
vedkommende kan ikke vurdere om rettingen ble riktig. En ny gjennomgang etter
retting er derfor ikke valgfri. Den er kontrollen som erstatter fagvurderingen.

En løsning i drift trenger noen som svarer når et sikkerhetsvarsel kommer om to
år. Tre måter å håndtere det på:

- **Fagmiljøet overtar eierskapet.** Tryggest, men utviklingsavdelingen påtar
  seg vedlikehold av løsninger den ikke har laget. Det må være en bevisst
  prioritering.
- **Innsender beholder eierskapet,** med en avtalt ordning for bistand.
- **Løsningen får begrenset levetid,** og avvikles når den ikke lenger
  vedlikeholdes.

## Beslutninger virksomheten bør ta

- **Hvilke plattformer tas imot?** Hver ny plattform er en ny drifts- og
  distribusjonsforpliktelse.
- **Hvem eier løsningene etter godkjenning?** Det er beslutningen med størst
  konsekvens over tid.
- **Hvem retter funnene?** Hovedregelen bør være at innsender retter selv, og at
  gjennomgangen kjøres på nytt. Tar IT over rettingen, blir IT flaskehalsen.
- **Skal løsninger ha utløpsdato?** For eksempel 12 måneder, der eier bekrefter
  at løsningen fortsatt er i bruk.
- **Hvor mange slike løsninger finnes allerede?** Det er verdt å kartlegge.

## Kostnad

Skanneverktøyene er åpen kildekode. Claude Code krever en betalt Claude-konto
for hver bruker. Det som trengs i tillegg, er en VM, nettverksregler og
arbeidstid. En gjennomgang tar 5–30 minutter. Den samme jobben gjort for hånd
er et dagsverk for en erfaren utvikler, og blir i praksis ikke prioritert.

Målt etter API-priser kostet en liten løsning (600 linjer) rundt 2,2 USD per
gjennomgang med standard og Opus, og rundt 1 USD med Sonnet. Med abonnement betales det ikke per jobb, men det
trekkes fra kvoten. Kjører dere via API i stedet for abonnement, er dette
tallet regningen.

En stor gjennomgang bruker en betydelig del av kvoten til kontoen. Se
[Forbruk av Claude-kvoten](#forbruk-av-claude-kvoten) før dere bestemmer
hvilke kontoer som skal brukes, og hvor mange.

## Utenfor løsningen

- **Bygging og kjøring av innsendt kode.** Bygging krever tilgang til
  pakkeregistre, og det er der `postinstall`-skript og lignende kjører. Dynamisk testing krever
  egne miljøer per teknologi med ulik nettilgang for analyse, bygg og kjøring.
- **Automatisk mottakskanal.** Koden sendes til VM-en med klientskriptene eller
  `scp`. Det er en definert kanal, men den startes for hånd.
