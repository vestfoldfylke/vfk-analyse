# Logikkfeil — feilklasser som må sjekkes

Skannerne finner usikre mønstre i én fil. Denne lista dekker feilene de ikke
finner: kode som ser riktig ut, kompilerer og består testene, men gir feil
resultat, feil data eller åpner noe den ikke skulle. Det er her de viktigste
funnene i en gjennomgang ofte ligger, og det er her to gjennomganger av samme
kode spriker mest. Lista gjør dem like.

**Lista gjelder all teknologi.** Eksemplene er bare eksempler. Finn tilsvarende
mekanisme i det appen faktisk er skrevet i — webapp, API, PowerShell-skript,
Python-jobb, mobilapp, Power Platform-løsning, Excel-makro eller
infrastrukturkode.

**Hver klasse skal ha et svar i rapporten** under «Hva ble faktisk undersøkt»:
sjekket (med eller uten funn), eller ikke relevant (med én setning om hvorfor).
«Ikke sjekket» er lov, men da står det der. En klasse uten svar er ikke en
klasse uten funn.

## 1. Tilstand som ikke følger med når inndata endres

Kode som henter eller beregner noe én gang og antar at grunnlaget aldri endres.

- Komponenter som laster data ved oppstart, men gjenbrukes når parameter eller
  rute endres: Blazor `OnInitialized` i stedet for `OnParametersSet`, React
  `useEffect` med manglende avhengigheter, Vue uten `watch`, Angular uten
  `ngOnChanges`, SwiftUI/Compose med tilstand som ikke nullstilles.
- Halvt oppdatert visning: noe lastes på nytt (timer, auto-refresh) med ny ID,
  mens resten fortsatt viser den gamle. Tilgangssjekker som bare kjøres ved
  første lasting, gjelder ikke for det som lastes senere.
- Skript og jobber: variabler fra forrige iterasjon som lekker inn i neste
  (`$result` settes bare i én gren av løkka), globale variabler i moduler,
  hurtigbuffer uten utløp.

**Slik leter du:** for hver side, komponent eller løkke — hva lastes, når, og
hva skjer hvis inndata endres uten at objektet lages på nytt?

## 2. Kontrakten med eksterne systemer

Koden antar mer om det andre systemet enn det lover.

- Webhooks og meldingskøer som får flere hendelsestyper til samme adresse
  (ChirpStack `?event=`, GitHub `X-GitHub-Event`, Graph-varsler med
  `lifecycleEvent`), men behandler alt som én type.
- Paginering: bare første side leses (Graph `@odata.nextLink`, REST med
  `next`/`cursor`, SharePoint-lister over 5000). Feilen er stille — appen
  virker, men mangler data.
- Begrensning og feil: 429/503 uten retry eller med retry uten grense, timeout
  som ikke er satt, svar som ikke sjekkes for statuskode før de leses.
- Manglende felt: valgfritt felt i svaret leses som påkrevd, og manglende verdi
  blir standardverdien (tidspunkt i år 1, 0, tom streng) i stedet for en feil.
- Idempotens: samme melding levert to ganger gir to rader eller dobbel
  handling. Finnes en meldings-ID som kunne vært brukt?
- API-versjon som ikke er låst, eller beta-endepunkter i produksjon.

**Slik leter du:** for hver integrasjon — les hva koden sender og mottar, og
sammenlign med det du vet om det andre systemets kontrakt. Er du usikker på
kontrakten, skriv funnet og si hva som må bekreftes (f.eks. i loggen).

## 3. «Ingen data» blir til en verdi

Fravær av data tolkes som en gyldig verdi, og resultatet ser riktig ut.

- Aggregater: gjennomsnitt, prosent eller sum over tomt grunnlag gir 0 i
  stedet for «ingen data», og havner i statistikk, topplister og grenseverdier.
- Tomt filter betyr «alle»: en tom liste med ID-er, en tom søkestreng eller en
  manglende gruppe gir ingen begrensning i stedet for ingen treff. Særlig
  farlig ved sletting, utsending og tilgang.
- `null`, `undefined`, `$null` og tom streng behandlet likt eller ulikt der det
  betyr noe. PowerShell: `$null -eq $x` mot `$x -eq $null` med lister; `if
  ($liste)` er usann for en liste med ett element som er 0.
- Divisjon med null, `NaN` og `Infinity` som går videre i beregningen.
- Dokumentasjonen sier noe annet enn koden: README lover «vises som ingen data»,
  koden gir 0. Sammenlign alltid påstander i README og brukerdokumentasjon med
  koden som gjør det.

**Slik leter du:** for hver beregning og hvert filter — hva skjer når
grunnlaget er tomt, og hva skjer når én verdi mangler?

## 4. Samtidighet og rekkefølge

- Sjekk-så-handle: les om noe finnes, og opprett det etterpå. To samtidige
  kall gir duplikat eller unntak. Fanges brudd på unik-krav?
- Asynkrone kall som ikke ventes på (`_ = DoAsync()`, `async void`, promise uten
  `await`, `Start-Job` uten `Receive-Job`): feil forsvinner og skjermen
  oppdateres ikke.
- Overlappende kjøringer: timer eller planlagt jobb som starter på nytt før
  forrige er ferdig, to skript som skriver samme fil, auto-refresh som kappløper
  med brukerens valg (den som blir ferdig sist, vinner).
- Delte objekter mellom forespørsler eller brukere (singleton med tilstand,
  statiske felt, modulvariabler i en webserver).

## 5. Feilhåndtering som skjuler feil

- `catch` som logger og fortsetter med halvferdig tilstand, eller som svelger
  alt (`catch {}`, `except: pass`, `On Error Resume Next`).
- Skript som fortsetter etter feil: PowerShell uten
  `$ErrorActionPreference = 'Stop'` eller `-ErrorAction Stop` (ikke-avsluttende
  feil), bash uten `set -euo pipefail`, exitkoder fra eksterne programmer som
  ikke sjekkes (`$LASTEXITCODE`).
- Delvis utførte operasjoner uten transaksjon eller opprydding: halve importen
  lagret, fil halvveis skrevet, e-post sendt før lagring feilet.
- Feilmeldinger som viser interne detaljer til brukeren, eller som er så
  generelle at ingen kan feilsøke («Uventet feil» uten referanse i loggen).
- Jobber som feiler stille: planlagt oppgave uten varsling, så ingen merker at
  den har stått i flere uker.

## 6. Grenseverdier og konfigurasjon

- Konfigurasjon som ikke valideres ved oppstart: 0, negative tall eller tom
  verdi gir evig løkke, ugyldig cron, ubegrenset batch eller «slett alt eldre
  enn 0 dager».
- Standardverdi når konfigurasjon mangler, som er farligere enn å stoppe
  (se også SKILL.md: `TryParse` som gir enum 0, null-koalescering).
- Grenser i datamodellen (feltlengde, heltall, filstørrelse) som ikke sjekkes
  før lagring, så én lang verdi får hele operasjonen til å feile.
- Test- og utviklingsoppsett som kan treffe produksjon: tilkoblingsstreng fra
  miljøvariabel i tester, mock-pålogging som kan slås på i produksjon,
  `DROP`/`TRUNCATE` i testoppsett uten sjekk av server.

## 7. Tid, språk og tegn

- Tidssoner og sommertid: lokal tid lagret uten sone, UTC vist som lokal tid,
  «i dag» beregnet på serverens sone, intervaller over omstillingen til
  sommertid.
- Kultur: datoer og desimaltall tolket med feil kultur (`nb-NO` bruker komma,
  CSV fra Excel bruker semikolon), sortering av æ, ø og å.
- Tegnsett: filer lest eller skrevet uten eksplisitt UTF-8, BOM i CSV,
  PowerShell 5.1 som skriver UTF-16 som standard.

## 8. Tilgang som standard

Feilen er ikke at noe er åpent i dag, men at det neste som legges til blir
åpent uten at noen merker det.

- Ingen standardpolicy som krever pålogging (ASP.NET `FallbackPolicy`,
  Express-middleware som må huskes per rute, Django-views uten
  `LoginRequiredMixin`). Lista over åpne ruter skal være eksplisitt.
- Tilgang sjekket bare i grensesnittet eller bare i ruten, ikke i laget som
  endrer data. Følg minst én endrende handling fra knapp til database.
- Mapper, filer og delte ressurser som arver tilgang fra forelder i stedet for
  å låses eksplisitt (skriptmapper som kjøres som SYSTEM eller root, backup av
  database, logger).
- Åpne økter som ikke sjekker tilgang på nytt når rollen fjernes eller
  påloggingen utløper (langlevde websocket-tilkoblinger, Blazor-kretser,
  refresh-token uten utløp).
- Testene viser at tilgang er *konfigurert*, men ingen test sender et kall som
  feil bruker og ser at det avvises.

## 9. Forsyningskjede i drift og bygg

Gjelder skript, CI, containere og installasjonsdokumentasjon, ikke bare
pakkefilene skannerne leser.

- Container-image, GitHub Actions eller verktøy hentet på tag eller `latest`,
  ikke på digest eller commit — særlig når de kjører med høye rettigheter
  (`docker.sock`, `--privileged`, root, secrets i miljøet).
- Nedlastinger uten kontroll av sjekksum (`curl | bash`, `Invoke-WebRequest`
  + kjøring, zip fra nettside), repoer klonet fra `main` uten fast versjon.
- Programvare uten vedlikehold eller med utløpt support (databaseversjon,
  runtime, verktøy) og unntakslister (`trivyignore`, `.snyk`, `NoWarn`) med én
  felles begrunnelse for mange ID-er.
- Standardpassord som ikke byttes i installasjonsprosedyren, og felles nøkler
  eller passord for mange enheter.

## 10. Drift: gjenoppretting og dokumentasjon

- Backup uten beskrevet og testet gjenoppretting.
- Installasjons- og driftsdokumentasjon som ikke stemmer med koden (versjoner,
  stier, hvor konfigurasjon ligger), eller som viser til filer som ikke er med.
- Kunnskap som bare finnes utenfor repoet (konfigurasjon som ikke er
  versjonert, driftsdokument som er git-ignorert).

**Driftsdokumentasjon leses i sin helhet ved dybde grundig**, også når den er
lang. Ved standard leses den der den angår funn og drift (se `dybde.md`). Det er der
standardpassord, manuelle steg og ulåste versjoner står.

## 11. Duplisert logikk som har sklidd fra hverandre

Samme regel implementert flere steder, med ulike standardverdier eller
kanttilfeller. Ofte er det nettopp der en feil fra klasse 3 eller 6 oppstår:
den ene kopien ble rettet, den andre ikke. Finner du en feil, søk etter andre
kopier av samme logikk.
