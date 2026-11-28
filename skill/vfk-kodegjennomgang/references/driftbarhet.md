# Driftbarhet

Her vurderer du avstanden mellom «virker på maskinen til innsenderen» og «kan driftes av oss». Dette avgjør ofte om en app er verdt å ta imot i det hele tatt — en teknisk sikker app som ingen kan drifte, er fortsatt ikke klar for produksjon.

## Bygg og kjøring

- Finnes det en beskrivelse av hvordan appen bygges og startes, eller må det rekonstrueres?
- Kan appen bygges fra kildekoden uten manuelle steg på en bestemt maskin?
- Finnes låsefil for avhengigheter, slik at bygget er reproduserbart? Mangler den,
  er det et funn med to konsekvenser: bygget er ikke reproduserbart, og
  sårbarhetsskanneren finner ingen avhengigheter å sjekke — «0 sårbarheter» betyr
  da «ingenting undersøkt». Oppgi den konkrete rettingen:
  - **.NET:** `<RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>` i
    `.csproj`, deretter `dotnet restore`. Sjekk inn `packages.lock.json`.
  - **Node:** `package-lock.json` skal være committet, og `npm ci` brukes i bygg.
  - **Python:** `poetry.lock`, `Pipfile.lock` eller pinnet `requirements.txt`.
- Er det harde antakelser om miljøet — absolutte stier (`C:\Users\...`), en bestemt Windows-bruker, en mappe på skrivebordet, en lokal SQL-instans?
- Finnes det Dockerfile eller tilsvarende, eller må containerisering gjøres fra bunnen?

Bygg og start ikke appen i denne gjennomgangen (se `mottak-og-prosess.md`). Vurder byggbarheten ut fra dokumentasjon og prosjektfiler. Kan bygget ikke rekonstrueres fra det som finnes, er det et funn i seg selv.

## Konfigurasjon

- Er konfigurasjon skilt fra kode, eller ligger verdier hardkodet?
- Finnes det skille mellom test og produksjon, eller peker alt på ett miljø?
- Er det tydelig hvilke miljøvariabler eller innstillinger som må settes?

## Integrasjon med fylkeskommunens plattform

- **Pålogging**: kan appen kobles mot Entra ID, eller er den bygget rundt egen brukerhåndtering? Egen brukerhåndtering må erstattes før produksjon.
- **Datalagring**: bruker appen en lokal fil eller innebygd database som ikke lar seg sikkerhetskopiere? Kan den peke mot en driftet database?
- **Logging**: finnes strukturert logging, eller skrives det til konsoll og ingenting annet? Uten logg er feilsøking i drift umulig.
- **Helsesjekk**: finnes et endepunkt eller en mekanisme som viser om appen lever? Nødvendig for overvåking.
- **Metrikker**: kan appen eksponere metrikker som kan hentes inn i eksisterende dashbord?

## Vedlikeholdbarhet

Dette handler om risikoen fylkeskommunen påtar seg over tid.

- **Omfang**: hvor stor er kodebasen? En app på noen hundre linjer kan skrives om ved behov. Flere tusen linjer AI-generert kode ingen forstår, er en langvarig forpliktelse.
- **Struktur**: er koden organisert, eller ligger alt i én fil? Finnes det duplisert eller ubrukt kode?
- **Tester**: finnes det noen? Fravær av tester er normalt her og bør ikke overdrives som funn, men det påvirker hvor trygt appen kan endres senere.
- **Dokumentasjon**: finnes det noe som forklarer hva appen gjør og hvorfor?
- **Overlapp**: løser appen en oppgave som allerede dekkes av et system fylkeskommunen har? Dette er et av de sterkeste argumentene for å ikke ta imot en app, og det er verdt å flagge selv om det ligger litt utenfor det tekniske.

## Sporbarhet: hvilken versjon ble vurdert

Gjennomgangen gjelder én bestemt versjon av koden. Endres den etterpå, er det ikke
lenger den som ble vurdert — og da er rapporten ikke lenger gyldig for det som
faktisk settes i drift.

Finn og noter versjonen. Gren, commit, dato og forfatter står under «Git» i
`skann-sammendrag.txt`. Kjør ikke git selv; `.git` er flyttet ut av koden før
du starter.

Skriv gren, commit-hash, dato og forfatter i rapporthodet, sammen med
innholdshashen fra `skann-sammendrag.txt`. Innholdshashen gjelder innsendingen
slik den kom inn, før sensurering og rydding.

Linja «Arbeidskopi» under «Git» sier om filene er like siste commit:

- **«lik siste commit»**: commit og innholdshash beskriver det samme.
- **«bare linjeskift skiller»**: koden er klonet på Windows, som lagrer CRLF
  på disk og LF i git. Innholdet er likt commiten. Det er ikke et funn, og
  skal ikke stå som et avvik eller en merknad om versjonen.
- **«N filer har endret innhold»** eller **«filer er ikke i git»**: det som
  ble vurdert, er ikke det som er committet. Skriv det i rapporthodet. Under
  «Neste steg» skriver du at endringene må committes.

I mottak: skriv under «Neste steg» at flyttingen til fylkeskommunens GitHub skal skje fra
nøyaktig den vurderte commiten.

Gjennomgangen dekker alltid hele kodebasen på den grenen — aldri en diff.

## Eierskap og hosting — prosess, ikke funn

Se «Hvor i mottaksrutinen du står» i `mottak-og-prosess.md`. Kort oppsummert:

- **Navngitt eier** utpekes i steg 6, etter at gjennomgangen er ferdig
- **Flytting til fylkeskommunens GitHub** skjer i steg 5
- **Hosting** bestilles i steg 7

At ingen av delene er på plass når du vurderer, er normalt — det er stegene som
kommer etter. **Ikke rapporter dem som funn ved koden.** De hører hjemme under
«Spørsmål til innsender» og «Neste steg».

Det du derimot skal gjøre, er å avklare hva som trengs for at de stegene skal
kunne gjennomføres:

- Hvem er tiltenkt eier, og er det snakket med linjeleder?
- Hvilken driftsplattform passer appen, gitt hva den faktisk trenger?
- Er det noe ved appen som gjør drift vanskelig — uvanlige avhengigheter,
  manglende byggdokumentasjon, harde miljøantakelser?

Det siste er der du faktisk tilfører verdi: ikke å slå fast at eier mangler, men
å si hva den fremtidige eieren vil sitte igjen med.

## Levetid

Anbefal en utløpsdato — typisk 12 måneder — der eier aktivt må bekrefte at appen
fortsatt er i bruk. Dette er den enkleste beskyttelsen mot at fylkeskommunen om
noen år drifter apper ingen bruker og ingen tør å slå av.
