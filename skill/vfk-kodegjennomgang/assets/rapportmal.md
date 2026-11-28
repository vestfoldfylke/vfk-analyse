# Rapportmal

Bruk denne strukturen uten å endre rekkefølge eller overskrifter. Fast struktur gjør rapporter sammenlignbare mellom apper og over tid, og lar mottakeren finne fram uten å lese alt.

Unntak: i egenvurdering og drift faller «Spørsmål til innsender» og raden «Tiltenkt eier» bort. Under «Samlet anbefaling» erstattes konklusjonslinjen og begrunnelsen av en prioritert liste. Tittelen blir «Vurdering av [appnavn]».

Tekst i `[…]` og avsnitt som gir instruksjoner, kopieres ikke inn i rapporten. Hvert felt med `**felt:**` står i eget avsnitt, med tom linje imellom. Uten tom linje slår markdown og Word-konverteringen feltene sammen til én blokk.

Skriv i klartekst. Rapporten leses av innsenderen, som ikke er utvikler. Forklar hva et funn betyr og hvorfor det har betydning, ikke bare hva det heter.

**Hvert funn beskrives fullt ett sted, under «Funn».** Alle andre seksjoner viser til funnets id (`M1`, `L4`) i stedet for å forklare det på nytt. En tabell står også bare ett sted. Det gjør rapporten kortere uten at noe går tapt, og leseren finner fram ved å søke etter id-en.

---

# Vurdering av innsendt løsning: [appnavn]

| | |
|---|---|
| **Dato** | [dato] |
| **Vurdert av** | Automatisk gjennomgang, [modell] via vfk-kodegjennomgang |
| **Dybde** | [standard / grundig] |
| **Grunnlag** | [mappe/zip/repo som ble gjennomgått] |
| **Gren** | [branch-navn, eller «ingen git-historikk»] |
| **Commit** | `[full hash]` |
| **Sist endret** | [dato] — [forfatter] |
| **Arbeidskopi** | [linja «Arbeidskopi» fra sammendraget, f.eks. «lik siste commit»] |
| **Innholdshash** | `[SHA-256 fra skann-sammendrag.txt]` (innsendingen før sensurering) |
| **Antall filer** | [N] |

[Bruk tabellen slik den står. En liste med `**felt:**` på hver linje kollapser til
én sammenhengende blokk når markdown rendres, og blir uleselig.]

## Samlet anbefaling

> **[Kan settes i drift / Kan settes i drift etter utbedring / Anbefales ikke satt i drift]**

[2–4 setninger som begrunner konklusjonen. Skriv dette slik at en leder kan lese kun denne seksjonen og forstå hva som er situasjonen. Vis til id-ene for funnene som avgjør konklusjonen.]

[I egenvurdering og drift: en nummerert prioritert liste, der hvert punkt er én setning om hva som skal gjøres, med id-ene i parentes (`M1 og L7`). Forklaringen står under funnet.]

| | |
|---|---|
| **Behandler personopplysninger** | [Nei / Ja, ordinære / Ja, forhøyet risiko] |
| **Tiltenkt eier** | [navn / ikke avklart — utpekes i steg 6] |

## Hva appen er

[App-profilen fra kartleggingen: type, teknologi, hva den gjør, hvem den er ment for, hvilke eksterne tjenester den bruker, hvordan den lagrer data. 5–10 linjer.]

## Funn

[Sorter etter alvorlighet, kritiske først. Gi hvert funn en id av forbokstaven i alvorligheten og et løpenummer innen den: K1, H1, M1, L1. Id-en står først i overskriften, slik at en henvisning kan finnes. Bruk denne formen for hvert funn:]

### [K1/H1/M1/L1] — [Kritisk/Høy/Middels/Lav] — [kort tittel]

**Hvor:** [fil og linjenummer]

**Hva:** [hva som er funnet, i klartekst]

**Hvorfor det har betydning:** [hva som kan skje, og hvem som må gjøre hva for at det skal skje]

**Anbefalt utbedring:** [konkret hva som må gjøres]

**Grunnlag:** [verktøy og versjon, eller «manuell gjennomgang»]

[Hemmeligheter: oppgi fil, linje, type og id fra `sensurert.txt` (f.eks. `S3`), aldri verdien, og skriv at den må rulleres.]

[Er det ingen funn, skriv det eksplisitt — «ingen funn» er også informasjon.]

[Henger to funn sammen, beskriv sammenhengen i det ene og vis til det andre («se M1»). Et kontrastfunn viser til tabellen under «Universell utforming» og gjentar ikke radene.]

[For seksjonene under: «Tilgjengelig uten pålogging», «Personvern», «Universell utforming», «Visuell profil» og «Driftbarhet» gir konklusjonen for temaet og det som er i orden. Det som er galt, nevnes med én linje og id-en («Ingen utlogging, se M1»), ikke med ny forklaring. Det som bare står her, for eksempel kontrasttabellen og personvernkonklusjonen, skrives fullt.]

## Tilgjengelig uten pålogging

[Obligatorisk. Hva ser og kan en besøkende gjøre før pålogging er fullført?
Skriv «ingen funksjonalitet tilgjengelig uten pålogging» hvis det er tilfellet,
eller «ikke relevant — appen har ingen pålogging». Aldri tomt.]

## Personvern

[Konklusjon og begrunnelse. Hvilke opplysninger behandles, hvor havner de, hva mangler av sletting, innsyn og informasjon. Ved forhøyet risiko: si tydelig hva som utløser det.]

## Universell utforming

[Indikativ vurdering. Presiser at dette ikke er en full revisjon. List de konkrete funnene.]

[Kontrast, utregnet fra fargekodene i koden (ikke målt i nettleser). Utelat for løsninger uten grafisk grensesnitt:]

| Tekst | Bakgrunn | Forhold | Brukt i |
|---|---|---|---|
| [#hex] | [#hex] | [x,x:1] | [komponent, fil:linje] |

## Visuell profil

[Samsvar med designmanualen: logo, farger, typografi, ikoner. Skriv «ikke
relevant — ingen grafisk grensesnitt» for bibliotek, skript og API-tjenester.]

## Nyttevurdering — bør dette bygges selv?

[Denne seksjonen svarer på noe annet enn resten av rapporten: ikke *kan* appen
driftes, men *bør* den. Beslutningen tas i steg 4 av mottaksrutinen, av
fylkeskommunen — men gjennomgangen er den eneste som har lest koden og forstått
hva appen faktisk gjør, og skal derfor gi grunnlaget.]

**Hvilket problem løser appen?** [I én setning, uavhengig av hvordan den løser det.]

**Finnes det en standard måte å løse dette på?** [Er dette et vanlig behov med
etablerte løsninger — innebygd funksjonalitet i plattformer organisasjonen
allerede har, kjente produkter, eller en tjeneste? Nevn dem konkret. Er svaret
nei, si det — det er i seg selv et argument for egen løsning.]

**Hva taler for egen løsning?** [Kostnad, at alternativet er prøvd og ikke virket,
et behov som er spesifikt for fylkeskommunen, eller at appen allerede finnes og
fungerer.]

**Hva taler mot?** [Vedlikeholdsansvar over tid, at løsningen dekker et smalere
behov enn alternativet, avhengighet av én person, eller at et etablert produkt
ville løst det uten egen kode.]

**Vurdering:** [To–tre setninger. Ikke en anbefaling om å kjøpe eller bygge — det
er ikke gjennomgangens beslutning — men et tydelig bilde av avveiningen, slik at
steg 4 kan tas på informert grunnlag.]

## Driftbarhet

[Hva som skal til for å drifte appen. Bruk gjerne punktliste: pålogging, datalagring, logging, konfigurasjon, containerisering. Anslå omfanget av arbeidet.]

## Hva ble faktisk undersøkt

[Denne seksjonen gjør rapporten etterprøvbar. Vær ærlig om det som ikke ble gjort. Tom linje mellom hvert felt.]

**Kildekode lest:** [N av M filer] — alle tekstfiler i prosjektet som ikke er ekskludert.

**Ikke lest linje for linje:** [fil + begrunnelse, eller «ingen»]

**Modus:** [mottak / egenvurdering / drift] — [hvorfor, når oppdraget ikke sa det direkte]

**Metode:** [standard: parallelt med subagenter / sekvensielt, og hvorfor — grundig: fast fordeling med subagenter A/B/C, eller alt lest av hovedagenten fordi kodebasen er liten, og hvilke subagenter som falt bort]

**Feilklasser (`logikk.md`):** [én linje per klasse 1–11: sjekket, funn (id-ene) / sjekket, ingen funn / ikke relevant fordi … / ikke sjekket. Funnene forklares ikke på nytt. Legg bare til det som ikke står andre steder, for eksempel hva som er riktig løst]

**Kontroll:** [N punkter kontrollert av hovedagenten (standard) eller av egen subagent (grundig): X bekreftet, Y avkreftet og rettet, Z uklare (under Usikkerhet), W nye funn]

**Verktøy kjørt:** [betterleaks, opengrep, trivy og osv-scanner med versjon fra «Verktøy og versjoner» og status fra «Status per verktøy» i `skann-sammendrag.txt`. FEILET skrives her, aldri som null funn]

**Git-historikk:** [skannet av betterleaks (N commits) / ikke skannet fordi …]. Git ble ikke kjørt under gjennomgangen; commit-informasjonen er fra sammendraget.

**Sensurering:** [antall S- og K-verdier fra `sensurert.txt`, og eventuelle advarsler]

**Fjernet før gjennomgangen:** [fra `innsending-merknader.txt`: symlenker, `.git`, `.claude/`, `CLAUDE.md`, `.mcp.json` — eller «ingenting»]

**Verktøy ikke tilgjengelig:** [liste]

**Bygget og kjørt:** [ja/nei — hvis nei, hvorfor]

**Ikke undersøkt:** [områder som ikke ble dekket, og hvorfor]

**Usikkerhet:** [ting du ikke kunne avklare]

## Spørsmål til innsender

[Nummerert liste med konkrete spørsmål. Dette er ofte den mest verdifulle delen av rapporten — den flytter arbeid tilbake dit kunnskapen finnes.]

## Neste steg

[Konkret hva som må skje, i rekkefølge, og hvem som gjør hva. Vis til funnene med id, ikke beskriv dem på nytt. I egenvurdering og drift står rekkefølgen for rettingene allerede i den prioriterte lista. Her står bare det lista ikke dekker: hvem som gjør hva, hva som må avklares først, og ny gjennomgang etter rettingene.]
