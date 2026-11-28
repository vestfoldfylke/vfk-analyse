# vfk-analyse — kodegjennomgang med fast metode

vfk-analyse gir IT en fast løype for å gå gjennom kode, uansett hvem som har
skrevet den og hvilken teknologi den bruker:

- apper ansatte har laget selv med AI-verktøy (vibe-koding)
- kode fra leverandører, konsulenter eller andre avdelinger
- egen kode, før en release eller som en ekstra kontroll
- løsninger som allerede er i drift og skal vurderes på nytt

Koden skannes i et isolert miljø, og Claude Code leser den etter en fast
metode. Ved hver gjennomgang velger du hva rapporten skal svare på (modus),
hvor mye arbeid som legges i den (dybde) og hvilken modell som brukes. Du kan
velge en rask og rimelig kontroll av en liten app eller en grundig gjennomgang
før en beslutning om produksjon.

Ved mottak av kode fra andre gir rapporten én av tre anbefalinger:

- **kan settes i drift**
- **kan settes i drift etter utbedring**
- **anbefales ikke satt i drift**

For egen kode og løsninger i drift gir den i stedet en prioritert
utbedringsliste.

Rapporten dekker sikkerhet, personvern, universell utforming, visuell profil og
driftbarhet. Den oppgir hvilken versjon av koden som ble vurdert, hvilke verktøy
som kjørte i hvilke versjoner, og hvor mange filer som faktisk ble lest. Et
menneske tar beslutningen. Rapporten er beslutningsgrunnlag, ikke vedtak.

Løsningen er laget og brukt i Vestfold fylkeskommune. Hvorfor den ser ut som den
gjør, og hva den har funnet i praksis, står i [BAKGRUNN.md](BAKGRUNN.md).

## Slik henger det sammen

```text
            innsendt kode
                  │
                  ▼
  ┌──────────── isolert Ubuntu-VM ────────────┐
  │                                           │
  │  analyse-image  betterleaks, opengrep,    │  låste versjoner, uten nett
  │                 trivy, osv-scanner        │
  │        │                                  │
  │        ▼  rådata (JSON)                   │
  │  sensur.py                                │  hemmeligheter → [SENSURERT:<id>]
  │        │                                  │
  │        ▼                                  │
  │  Claude Code + skillen                    │  leser koden og rådataene
  │        │                                  │
  └────────┼──────────────────────────────────┘
           ▼
     vurderingsrapport (.md, .docx)
```

| Del | Mappe | Hva den gjør |
|---|---|---|
| Skillen | [`skill/`](skill/vfk-kodegjennomgang/SKILL.md) | Styrer selve vurderingen: hva som sjekkes, hvordan funn graderes, fast rapportstruktur |
| Analyse-imaget | [`analyse-image/`](analyse-image/README.md) | Container med skanneverktøyene i låste versjoner. Kjører uten nettverk |
| Kjøremiljøet | [`vm/`](vm/README.md) | Ubuntu-VM-en der fremmed kode leses, isolert fra arbeidsmaskinene. Brukerne kopierer inn koden, og rapporten kommer på e-post |
| Skriptene for PC-en | [`klient/`](vm/BRUKERVEILEDNING.md#skriptene-for-pc-en) | Pakker koden på brukerens Windows-, Mac- eller Linux-maskin, sender den til VM-en og starter gjennomgangen, med ett spørsmål om passfrasen |

Skannerne finner kjente usikre mønstre: hardkodede nøkler, sårbare pakker og
klassiske injeksjonsfeil. De finner ikke logikkfeil, manglende tilgangskontroll
eller feil standardverdier, og det er der de alvorligste funnene har ligget.
Derfor er kodelesingen hovedarbeidet, og skanningen grunnlaget.

## Verktøyene

| Verktøy | Hva det gir | Hvorfor dette |
|---|---|---|
| betterleaks | Hemmeligheter i git-historikken og i filer som ikke er committet | Etterfølgeren til gitleaks, med dobbelt så mange regler og færre kjente sårbarheter |
| opengrep | Kjente usikre kodemønstre, med regelsettet fra Semgrep og egne regler for ASP.NET Core og Blazor | Leser moderne C# og `@code` i `.razor`. Semgrep ga parsefeil i over 20 % av C#-filene |
| trivy | Sårbare pakker, lisenser og feilkonfigurasjon | Bredest dekning av pakkefiler og konfigurasjon |
| osv-scanner | Sårbare pakker, i tillegg til trivy | Leser `.csproj` uten låsefil, som trivy ikke ser |
| sensur.py | Erstatter hemmeligheter med `[SENSURERT:<id>]` i koden og resultatene før Claude Code leser dem | Claude Code sender det den leser til Anthropic |
| Claude Code + skillen | Leser koden og rådataene, og skriver rapporten etter en fast mal | Finner det skannerne ikke ser: logikk, tilgang og standardverdier |

Detaljer om hvert verktøy, versjoner og hva som er utelatt fra skanningen står
i [analyse-image/README.md](analyse-image/README.md). Hvordan sensureringen og
rensingen før Claude Code virker, står i [vm/DRIFT.md](vm/DRIFT.md#sikkerhetsmodellen).

## Tre valg ved hver gjennomgang

```text
gjennomgang --modus mottak --dybde standard --modell opus ~/inn/MinApp.zip
```

| Valg | Verdier | Hva det endrer |
|---|---|---|
| `--modus` | `mottak` (standard), `egen`, `drift` | Hva rapporten svarer på. Mottak gir én av de tre anbefalingene og spørsmål til innsender. Egen og drift gir en prioritert utbedringsliste. Prisen er den samme |
| `--dybde` | `standard` (standard), `grundig` | Hvor mye arbeid som legges i å finne og kontrollere funn. Grundig bruker omtrent dobbelt så mye kvote på store kodebaser |
| `--modell` | `opus`, `sonnet`, `haiku`, `fable`, `best`, `opus[1m]`, `sonnet[1m]` eller en full modell-id. Standard fra `CLAUDE_MODELL`, ellers Claude Codes standard | Den kraftigste modellen finner flest funn, særlig på store kodebaser. Sonnet brukte rundt en tredjedel av kvoten til Opus på en liten app |

## Hva det koster

Målt med en premium-plass i Claude Team, med standard dybde:

| Kodebase | Modell | Andel av bruksgrensen | Beregnet kostnad (API-priser) | Tid |
|---|---|---|---|---|
| Liten statisk webapp, rundt 600 linjer | Opus | 10 % | 2,2 USD | 5–6 min |
| Liten statisk webapp, rundt 600 linjer | Sonnet | ca. 3 % | 1,0 USD | 4 min |
| Blazor-app, rundt 18 000 linjer | Opus | 29–43 % (grundig 59 %) | ikke målt | ikke målt |

To kjøringer av samme kode gir ikke nøyaktig de samme funnene. Målingene,
modellvalget og hva hver dybde har funnet, står i
[BAKGRUNN.md](BAKGRUNN.md#forbruk-av-claude-kvoten).

## Kjøremiljøet

Gjennomgangene kjøres på en Ubuntu-VM, i vSphere eller tilsvarende. Samme
installasjon passer for én person og for flere kolleger. Hver bruker har sin
egen konto og sin egen innlogging i Claude Code, og ingen ser de andres jobber.

- **Isolasjon mellom innsendinger:** hver jobb får en engangsmappe, og koden
  slettes når rapporten er sendt.
- **Sikring rundt Claude Code:** hemmeligheter er sensurert i koden og i
  skanneresultatene, innstillinger fra den innsendte koden er fjernet, og
  `managed-settings.json` sperrer bygg, nett og docker.
- **Drift:** daglig helsesjekk, månedlig nybygg av imaget og automatisk rydding.

## Forutsetninger

- **Claude Code** med en Claude-konto for hver som skal kjøre gjennomganger.
  Kontoer skal ikke deles.
- **En Ubuntu-VM.** Innsendt kode leses aldri direkte på en arbeidsmaskin.
  Oppskriftene er skrevet for Ubuntu Server 26.04 LTS.
- **Nett ut** fra VM-en til Anthropic, og under installasjon og bygg til
  Ubuntu, Docker, Debian, GitHub, Google (databasene til osv-scanner, rundt
  300 MB) og databasekildene til trivy. Den fullstendige lista står i
  [vm/INSTALL.md](vm/INSTALL.md#nettverk).

## Innhold

```text
README.md            denne fila
BAKGRUNN.md          hvorfor løsningen finnes, hva den har funnet, modell, dybde og forbruk
TILPASNING.md        det du bør endre før løsningen tas i bruk hos dere
LICENSE              MIT
analyse-image/       Dockerfile, skanneskript, sensur og kjøreskript
skill/               skillen vfk-kodegjennomgang
vm/                  oppsett og drift av analyse-VM-en
klient/              skript som sender koden fra brukerens PC (Windows, Mac, Linux)
```

## Kom i gang

1. Les [TILPASNING.md](TILPASNING.md). Skillen er skrevet for Vestfold
   fylkeskommune og viser blant annet til fylkets designmanual og mottaksrutine.
2. Sett opp VM-en etter [vm/INSTALL.md](vm/INSTALL.md).
3. Kjør første gjennomgang mot et eget prosjekt du kjenner godt, enklest med
   [skriptene i `klient/`](vm/BRUKERVEILEDNING.md#skriptene-for-pc-en). Da ser du om
   funnene er rimelige før dere vurderer kode fra andre.

## Viktig å vite

- **Innsendt kode bygges eller kjøres aldri.** `npm install`, `dotnet build` og
  lignende kjører vilkårlig kode fra prosjektet. Skillen forbyr det, og på VM-en
  er Claude Code sperret for det.
- **Hemmeligheter sensureres før Claude Code leser dem, men ikke alle.**
  Verdier skannerne finner, erstattes med `[SENSURERT:<id>]` i koden og i
  skanneresultatene. `sensurert.txt` viser hva som ble sensurert, aldri
  verdien. Verdier under nøkkelnavn som `ApiKey`, `ClientSecret` og `Password`
  i konfigurasjonsfiler sensureres også. En nøkkel ingen skanner kjenner igjen,
  og som ikke står under et slikt navn (for eksempel en GUID i JavaScript),
  blir ikke sensurert.
- **Rapporten skal ikke publiseres.** Den kan likevel inneholde hemmeligheter
  fra koden, og beskriver svakheter i et system som ikke er sikret ennå. Del den
  bare med dem som trenger den.
- **Fravær av funn er ingen garanti.** «Ingen kritiske funn» betyr at ingen ble
  avdekket i denne gjennomgangen. For løsninger med reell risiko er det verdt å
  kjøre gjennomgangen to ganger.
- **Treff er ikke det samme som funn.** Skannerne gir falske positiver.
  Vurderingen i rapporten skiller mellom dem.

## Lisens

[MIT](LICENSE). Verktøyene i analyse-imaget (betterleaks, opengrep, trivy,
osv-scanner og regelsettet fra Semgrep) har egne lisenser og lastes ned fra kilden når imaget
bygges. De ligger ikke i dette repoet. Regelsettet fra Semgrep tillater bare
intern bruk, så hver virksomhet bygger sitt eget image og deler det ikke
videre. Se [analyse-image/README.md](analyse-image/README.md#lisenser).
