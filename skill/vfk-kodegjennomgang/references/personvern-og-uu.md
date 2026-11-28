# Personvern og universell utforming

To lovpålagte krav som nesten alltid er oversett i vibe-kodet kode, fordi AI-verktøy optimaliserer for at noe skal virke, ikke for at det skal være lovlig.

## Del 1 — Personvern

Målet er ikke å gjøre en full personvernkonsekvensvurdering, men å avklare om appen behandler personopplysninger og om det utløser krav som må håndteres før drift.

### Kartlegg dataflyten

Følg dataene fra der de kommer inn til der de ender opp:

- **Hva samles inn?** Navn, e-post, telefonnummer, ansattnummer, elevopplysninger, fritekstfelt (som kan inneholde hva som helst), IP-adresser, posisjon, bilder.
- **Er noe av det særlige kategorier?** Helseopplysninger, fagforeningsmedlemskap, religiøs overbevisning, etnisitet, politisk oppfatning. Dette hever risikoen betydelig og bør alltid flagges eksplisitt.
- **Gjelder det elever?** Opplysninger om barn og unge krever særlig varsomhet i en fylkeskommunal kontekst.
- **Hvor lagres det?** Lokal database, skytjeneste, nettleserens lagring, en fil på disk.
- **Hvem sendes det til?** Hvert eksterne kall er en potensiell overføring. Analyseverktøy, feilrapportering, skrifttyper lastet fra eksterne CDN-er og AI-API-er teller alle med.
- **Hvor kjører mottakeren geografisk?** Overføring ut av EØS krever eget grunnlag.

### Sjekkpunkter

- Finnes det sletting? Vibe-kodede apper lagrer nesten alltid uten noen form for sletterutine. Uten det er lagringsminimering umulig.
- Kan en registrert få innsyn i eller retting av egne opplysninger?
- Samles det inn mer enn det appen faktisk trenger? Fritekstfelt uten begrensning er en typisk kilde til overskuddsinformasjon.
- Er det informert om behandlingen i appen?
- Ligger det reelle persondata i selve kodebasen — testfiler, eksporter, skjermbilder?

### Utfall

Skriv én av tre konklusjoner i rapporten:

- **Ingen personopplysninger** — begrunn kort hvorfor du er sikker.
- **Personopplysninger, ordinære** — appen må inn i behandlingsprotokollen, og de tekniske funnene over må lukkes.
- **Personopplysninger, forhøyet risiko** — særlige kategorier, opplysninger om barn, eller overføring ut av EØS. Krever egen vurdering før drift; flagg dette tydelig øverst i rapporten.

## Del 2 — Universell utforming

Offentlige nettløsninger skal være universelt utformet. Dette er et krav, ikke et forbedringspunkt — men det er også noe som lar seg rette relativt enkelt hvis det oppdages tidlig.

Vurder dette for webapper og webbaserte grensesnitt. For andre plattformer, noter at vurdering ikke er utført og hvorfor.

Du gjør en indikativ vurdering, ikke en full revisjon. Vær tydelig på det i rapporten.

### Sjekkpunkter i koden

- **Semantisk oppmerking**: brukes `<button>`, `<nav>`, `<main>`, `<label>`, eller er alt `<div>` med klikkhåndterere? Et `<div onclick>` er utilgjengelig for tastatur og skjermleser.
- **Tekstalternativer**: har bilder `alt`-attributt? Har ikonknapper tilgjengelig navn?
- **Skjemaer**: er hvert felt koblet til en `<label>`? Formidles feilmeldinger i tekst, ikke bare med farge?
- **Tastaturnavigasjon**: kan alt betjenes uten mus? Er fokusmarkering fjernet med `outline: none`?
- **Kontrast**: regn ut kontrastforholdet (WCAG-formelen, krav 4,5:1 for vanlig tekst) for de fargekombinasjonene grensesnittet faktisk bruker, ikke bare for hovedfargene i temaet. Ta med tekst som komponentbiblioteket farger selv (fylte knapper, chips, merkelapper og varsler med hvit tekst på temafarge), farger brukt som tekstfarge (advarsel, suksess), og mørkt tema hvis det finnes. Lys grå tekst på hvitt er et gjennomgående AI-mønster. En kommentar om at fargene er «justert for kontrast» er en påstand, ikke et bevis. Før opp 5–10 kombinasjoner i en tabell i rapporten: tekstfarge, bakgrunn, forhold, hvor den brukes. Er fargene ikke mulig å finne i koden, skriv det.
  Avgrens letingen: start i temaet eller fargevariablene (tema-fil, CSS-variabler, Tailwind- eller designsystem-konfigurasjon) og komponentene som legger tekst på temafarger. Gå ikke gjennom alle stilark og inline-stiler for å finne flere farger. Finnes det ikke noe felles tema, regn ut de 5–10 kombinasjonene som brukes mest, og skriv at kontrasten er stikkprøvekontrollert.
- **Språk**: er `lang="no"` (eller `nb`) satt på dokumentet? Skjermlesere trenger dette for riktig uttale.
- **Overskriftsstruktur**: følger overskriftene en logisk rekkefølge, eller er de valgt etter hvordan de ser ut?
- **Dynamisk innhold**: varsles brukeren om innhold som endrer seg uten sidelast?

### Anbefaling

Dersom appen har grafisk grensesnitt og skal brukes av andre enn utvikleren selv, anbefal at den bygges på fylkeskommunens standardoppsett med Designsystemet. Det løser de fleste punktene over uten ekstra arbeid, og er en langt bedre investering enn å rette opp punkt for punkt i en app som er bygget fra bunnen av.

## Del 3 — Visuell profil

Fylkeskommunen har en designmanual som gjelder for løsninger som skal brukes av
ansatte eller innbyggere. Den ligger åpent på
https://www.vestfoldfylke.no/no/Designmanual/ med undersider for logo, farger,
typografi og ikoner, samt en egen side for utviklere.

Nettoppslag er sperret på den delte VM-en, så manualen kan ikke hentes under
gjennomgangen. Vurder mot kravene under og det du vet om profilen, og skriv i
rapporten at fargekoder og logo ikke er kontrollert mot manualen.

Vurder dette for løsninger med grafisk grensesnitt. For bibliotek, skript og
API-tjenester er det ikke relevant; skriv det og gå videre.

### Kravene

Fylkeskommunen krever at tjenester som eksponeres for ansatte eller innbyggere
følger profilen. Dette er ikke veiledende — font og farger skal følges.

**Typografi.** Nunito er primærfonten: den runde varianten i overskrifter og
store ingresser, Nunito Sans i løpende tekst og små titler. Begge er gratis og
kan lastes ned fra manualen. Calibri erstatter Nunito i Office-dokumenter og
e-post, inkludert e-postsignaturer.

Er noe annet brukt — Arial, systemfont, eller en fritt valgt font — er det et
avvik. Unntaket manualen selv nevner er flater der fonten ikke kan påvirkes; det
gjelder sjelden en webapplikasjon man skriver selv.

**Farger.** Fargene skal hentes fra paletten i manualen, ikke plukkes fritt. En
palett som ser fylkeskommunal ut, men består av egne fargekoder, er et avvik —
sjekk verdiene mot manualen, ikke inntrykket.

**Logo.** Riktig logo fra godkjent kilde. Fylkesvåpenet og hovedlogoen har ulike
bruksområder, og skoler og tannklinikker har egne varianter. En logo lastet ned
fra et tilfeldig sted, skalert eller endret på, er et avvik.

**Ikoner.** Ikonsettet fra manualen, ikke et vilkårlig bibliotek.

**Lasting.** Skrifter og ikoner skal ligge lokalt, ikke lastes fra Google Fonts,
cdnjs eller tilsvarende. Det er både en ekstern avhengighet og en personvernsak,
siden brukerens IP-adresse sendes til tredjepart ved hver sidevisning. Nunito er
tilgjengelig for nedlasting nettopp for å unngå dette.

### Alvorlighet

**Feil font eller farger på en tjeneste som skal eksponeres: middels.** Ikke
fordi det er en sikkerhetsrisiko, men fordi det er et krav som må lukkes før
løsningen kan tas i bruk — på linje med universell utforming. Skriv det som et
funn med konkret utbedring, ikke som en merknad.

**Feil bruk av logo på noe som distribueres eksternt** — e-postsignaturer, brev,
publiserte dokumenter: middels til høy. Da representerer avviket fylkeskommunen
utad.

**Skrifter eller ikoner lastet fra ekstern tjeneste:** middels, og nevnes med
id-en under «Personvern».

**Små avvik på interne verktøy uten ekstern eksponering:** lav, kan samles i ett
funn.

Er løsningen bygget på fylkeskommunens standardoppsett med Designsystemet, er
mye av dette løst. Anbefal det for nye grensesnitt — langt mindre arbeid enn å
rette profil og universell utforming punkt for punkt i etterkant.
