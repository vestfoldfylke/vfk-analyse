# Brukerveiledning: kodegjennomgang på analyse-VM-en

Analyse-VM-en kjører en full kodegjennomgang med skanning for hemmeligheter,
statisk analyse, sårbare avhengigheter og en vurdering skrevet av Claude. Du
sender inn koden, og rapporten kommer på e-post.

Du trenger ikke Docker, Python eller noe annet på egen PC. De manuelle stegene
krever bare SSH, som allerede finnes i Windows og på Mac. Skriptene for PC-en
trenger i tillegg PowerShell 7 og Git for Windows, eller `zip` og `git` på Mac
og Linux.

---

## Kortversjon

I PowerShell på din PC (bytt ut stien i første linje):

```powershell
$mappe = "C:\Innsendt\MinApp"
$zip   = "$env:TEMP\$(Split-Path $mappe -Leaf).zip"
C:\Windows\System32\tar.exe -a -c -f $zip --exclude node_modules --exclude bin --exclude obj --exclude .venv -C $mappe .
scp $zip <bruker>@analyse01:~/inn/
```

Så på VM-en:

```
ssh <bruker>@analyse01
gjennomgang ~/inn/MinApp.zip
```

Rapporten kommer på e-post etter 10–30 minutter.

Enklere: [skriptene for PC-en](#skriptene-for-pc-en) gjør
alt dette i én kommando, også kloning fra GitHub.

---

## Første gang

### 1. Lag en SSH-nøkkel

I PowerShell på din PC:

```powershell
ssh-keygen -t ed25519
```

Trykk Enter på alle spørsmål, eller velg en passordfrase hvis du vil.

Send innholdet i den **offentlige** nøkkelen til den som drifter VM-en:

```powershell
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```

Det er en lang linje som begynner med `ssh-ed25519`. Send aldri fila uten `.pub`.
Det er den private nøkkelen din.

Linja som begynner med `SHA256:` i utskriften fra `ssh-keygen` er
fingeravtrykket, ikke nøkkelen. Det kan ikke brukes. Det tryggeste er å sende
`.pub`-fila som vedlegg:

```powershell
Copy-Item $env:USERPROFILE\.ssh\id_ed25519.pub $env:USERPROFILE\Desktop\
```

Du får tilbake beskjed om brukernavnet ditt, som regel det samme som på
Windows.

### 2. Logg inn i Claude Code

```
ssh <bruker>@analyse01
claude
```

Claude Code viser en lenke. Åpne den i nettleseren, logg inn med din egen
Claude-konto, og lim inn koden du får tilbake. Skriv `/exit` for å avslutte.

Dette gjøres én gang. Innloggingen er personlig. Ikke bruk andres konto, og ikke
del din.

### 3. Valgfritt: kortere kommandoer

Legg dette i `C:\Users\<deg>\.ssh\config` (lag fila om den ikke finnes):

```
Host analyse01
    User <bruker>
```

Da holder det med `ssh analyse01` og `scp ... analyse01:~/inn/`. Eksemplene
under bruker denne korte formen.

---

## Skriptene for PC-en

Mappa `klient/` i repoet har ett skript for Windows og ett for Mac og Linux. Det
kloner repoet fra GitHub (eller tar en mappe), pakker det som zip uten
`node_modules`, `bin`, `obj` og `.venv`, sender det til VM-en og starter `gjennomgang`.
Det gjør det samme som de manuelle stegene under, i én kommando.

Kloningen er ren: bare det som er i git, med historikken, uten `.env` og andre
filer utenfor git. Standard modus er `egen` når repoet klones fra GitHub, og
`mottak` når du oppgir en mappe. Brukernavnet på VM-en er brukernavnet ditt på
PC-en, med mindre du oppgir et annet.

### Windows: Start-Gjennomgang.ps1

Krever PowerShell 7, og Git for Windows for å klone fra GitHub. Sett VM-en én
gang per økt, eller i profilen din:

```powershell
$env:VFK_ANALYSE_HOST = "analyse01"
```

| Situasjon | Kommando |
|---|---|
| Eget prosjekt på GitHub | `.\Start-Gjennomgang.ps1 -Eier <eier> -Prosjekt <repo>` |
| Kode fra andre på GitHub, følg med | `.\Start-Gjennomgang.ps1 -Eier <eier> -Prosjekt <repo> -Modus mottak -Folg` |
| Kode fra andre i en mappe | `.\Start-Gjennomgang.ps1 -Prosjekt MinApp -Mappe C:\Innsendt\MinApp` |
| Grundig, eller med en annen modell | legg til `-Dybde grundig` eller `-Modell sonnet` |
| Annen gren, VM eller bruker | legg til `-Gren <gren>`, `-Vm <vert>` eller `-Bruker <navn>` |

### Mac og Linux: start-gjennomgang.sh

Krever `ssh`, `zip` og `git`. `zip` finnes på Mac. På Linux: `sudo apt install zip`.

Skriptet er ikke testet fra start til slutt på Mac ennå.

```sh
export VFK_ANALYSE_HOST=analyse01
```

| Situasjon | Kommando |
|---|---|
| Eget prosjekt på GitHub | `./start-gjennomgang.sh --eier <eier> --prosjekt <repo>` |
| Kode fra andre på GitHub, følg med | `./start-gjennomgang.sh --eier <eier> --prosjekt <repo> --modus mottak --folg` |
| Kode fra andre i en mappe | `./start-gjennomgang.sh --prosjekt MinApp --mappe ~/Innsendt/MinApp` |
| Grundig, eller med en annen modell | legg til `--dybde grundig` eller `--modell sonnet` |
| Annen gren, VM eller bruker | legg til `--gren <gren>`, `--vm <vert>` eller `--bruker <navn>` |

Kjører ikke skriptet, gi det kjørerett med `chmod +x start-gjennomgang.sh`.

### Passfrasen spørres om én gang

Skriptene bruker én SSH-tilkobling: zip-fila sendes som input til `ssh`, og
`gjennomgang --fra-stdin` på VM-en lagrer den, kontrollerer størrelsen og
starter jobben i samme tilkobling. Derfor spør SSH om passfrasen til nøkkelen
én gang. Kommer zip-fila ikke fram i sin helhet, stopper jobben før noe er
startet.

De manuelle stegene under bruker to tilkoblinger, `scp` og `ssh`, og da spørres
det to ganger. Følger du med i en tredje tilkobling, blir det tre. Hver
tilkobling bruker nøkkelen, og passfrasen er det som beskytter nøkkelen hvis
noen får tak i fila.

**Vi anbefaler ikke ssh-agent for å slippe passfrasen.** Agenten i Windows
(tjenesten `ssh-agent`) husker nøkkelen også etter omstart, til den slettes med
`ssh-add -D`, og den støtter ikke tidsbegrensning (`ssh-add -t`). Da er det
bare Windows-innloggingen som beskytter nøkkelen. Deling av én tilkobling
mellom flere kommandoer (`ControlMaster`) støttes ikke av OpenSSH i Windows.
Nøkkelen gir tilgang til en maskin som leser fremmed kode, så ett spørsmål om
passfrasen per gjennomgang er en rimelig pris.

Stopper sjekken av Claude-innloggingen jobben, blir zip-fila liggende som
`~/inn/<prosjekt>.zip`. Neste innsending overskriver den, og den slettes
automatisk etter 30 dager.

---

## Kjøre en gjennomgang

### 1. Hent koden til din PC

Legg kode fra andre i en egen mappe, for eksempel `C:\Innsendt`, ikke sammen
med dine egne prosjekter. Fremmed kode skal ikke havne i søk, VS Code eller
Claude-økter på PC-en din, der den ikke er isolert.

**Egne prosjekter:** pakk en ren klone, ikke arbeidsmappa. Arbeidsmappa har
gjerne filer som ikke er i git, som `.env` med passord og nøkler, byggeutdata og
lokale notater. Blir de med, havner hemmelighetene i skanneresultatene og kanskje
i rapporten. En klone har bare det som er i git, med historikken:

```powershell
git clone C:\Kode\MittProsjekt "$env:TEMP\MittProsjekt"
```

Bruk så `$env:TEMP\MittProsjekt` som mappe i neste steg.

Ligger koden på GitHub, klon den på din egen PC. Da kommer git-historikken med,
og den brukes i gjennomgangen, blant annet til å finne hemmeligheter som er
fjernet fra koden, men fortsatt ligger i historikken.

```
cd C:\Innsendt
git clone https://github.com/<eier>/<repo>.git
```

Ligger innsendingen på en annen gren enn `main`:

```
git clone -b <gren> https://github.com/<eier>/<repo>.git
```

VM-en har ikke tilgang til GitHub. Koden skal alltid kopieres inn.

### 2. Kopier koden til VM-en

**Pakk prosjektet som zip og send én fil.** `scp -r` sender hver fil for seg, og en
tilkobling som brytes midt i («client_loop: send disconnect: Connection reset»)
gir en halv kopi. Én zip-fil er raskere og mer robust.

Lim inn dette i PowerShell. Det eneste du bytter ut er stien til prosjektmappa i
første linje:

```powershell
$mappe = "C:\Innsendt\MinApp"
$zip   = "$env:TEMP\$(Split-Path $mappe -Leaf).zip"
C:\Windows\System32\tar.exe -a -c -f $zip --exclude node_modules --exclude bin --exclude obj --exclude .venv -C $mappe .
scp $zip analyse01:~/inn/
```

Linje for linje:

1. `$mappe` er prosjektmappa du vil sende inn.
2. `$zip` blir `C:\Users\<deg>\AppData\Local\Temp\MinApp.zip`, oppkalt etter mappa.
   Navnet på zip-fila blir navnet på jobben.
3. `tar.exe` pakker innholdet i mappa (`-C $mappe .`) til zip (`-a` velger format
   ut fra filendelsen). `node_modules`, `bin`, `obj` og `.venv` tas ikke med. Det er
   tredjepartskode og byggeutdata, ikke innsenderens kode, og de gjør fila mye
   større. `.git` tas med.
4. `scp` sender zip-fila til `~/inn/` på VM-en.

**Skriv full sti til `tar.exe`.** Windows har sin egen `tar`, men har du Git for
Windows, kan Git sin `tar` komme først. Den kan ikke lage zip, og feiler med
«Cannot connect to C: resolve failed».

Første gang `scp` kobler til, spør den om du stoler på VM-en. Svar `yes`.

Etter kopieringen kan du slette zip-fila: `Remove-Item $zip`.

Har du lastet ned koden som zip fra GitHub, kan du sende den direkte. Den har
ikke med `node_modules` og lignende, og det gjør ikke noe om alt ligger i en
toppmappe i zip-fila:

```
scp "C:\Users\<deg>\Downloads\MinApp.zip" analyse01:~/inn/
```

**Ikke send en zip du har laget selv i Utforsker** («Send til → Komprimert
mappe»), og ikke en zip du har fått fra innsender, uten å se på den først.
Inneholder den `node_modules`, `bin`, `obj` eller `.venv`, pakk den ut og pakk den
på nytt med kommandoene over. Slike mapper kan inneholde titusenvis av filer med
tredjepartskode. Overføringen og skanningen tar mye lengre tid, og Claude kan
bruke opp kvoten din på å lese kode som ikke er innsenderens.

Hele mapper kan også sendes med `scp -r`, men da må du rydde opp etter en brutt
overføring (`rm -rf ~/inn/MinApp` på VM-en) før du prøver igjen:

```
scp -r "C:\Innsendt\MinApp" analyse01:~/inn/
```

**Ingen backslash på slutten av stien.** `"C:\Innsendt\MinApp\"` gir
feilen «Invalid argument».

### 3. Start gjennomgangen

```
ssh analyse01
gjennomgang ~/inn/MinApp
```

Eller med zip-fil: `gjennomgang ~/inn/MinApp.zip`

Først sjekker kommandoen at du er logget inn i Claude Code, og at kvoten din ikke
er brukt opp. Det tar noen sekunder. Er noe galt, får du beskjed med en gang, og
koden blir liggende i `~/inn`. Ellers svarer den:

```
Sjekker innlogging og kvote i Claude Code ...
Gjennomgangen av MinApp er startet (mottak, standard, standardmodell).
Du får rapporten på ola.nordmann@example.no når den er ferdig, vanligvis 10-30 minutter.
Følg med:  tail -f --pid=48213 /srv/jobber/ola/20261028-104512-MinApp/jobb-logg.txt
Visningen stopper av seg selv når jobben er ferdig. Ctrl+C stopper bare visningen, ikke jobben.
```

Kopier `tail`-kommandoen for å følge med. Den stopper av seg selv når jobben er
ferdig, med siste linje `== … ferdig, rapporten er sendt til …. Jobben er
avsluttet.` (eller `== … FEILET: …`). Linja «innsendingen er renset før Claude
Code» er normal: `.git`, symlenker og eventuelt Claude-oppsett fra koden er
flyttet ut før Claude leser den. Du kan også logge ut. Jobben fortsetter.

**En gjennomgang bruker mye av Claude-kvoten din.** En stor kodebase (rundt
18 000 linjer) har brukt 29–43 % av bruksgrensen med standard dybde, og 59 %
med grundig. Små prosjekter bruker langt mindre: en app med rundt 600 linjer
egen kode brukte 10 % med standard. Ikke start flere store gjennomganger rett
etter hverandre: sjekken før start ser bare at kvoten ikke er brukt opp, ikke
hvor mye som er igjen, og da kan en jobb stoppe halvveis. Se
[BAKGRUNN.md](../BAKGRUNN.md#forbruk-av-claude-kvoten).

Mappa eller zip-fila **flyttes** inn i jobben, så den er borte fra `~/inn`
etterpå. Det er meningen.

### Velg riktig modus

| Situasjon | Kommando |
|---|---|
| Kode fra andre, som skal vurderes for drift | `gjennomgang ~/inn/MinApp` |
| Eget prosjekt, du vil vite hva som bør forbedres | `gjennomgang --modus egen ~/inn/MinApp` |
| Løsning som allerede er i drift, uansett hvem som skrev den | `gjennomgang --modus drift ~/inn/MinApp` |

Forskjellen ligger i hva rapporten svarer på. **Mottak** svarer på om løsningen
kan settes i drift, og «Neste steg» handler om eierskap, repo og hosting. **Egen** og
**drift** gir en prioritert liste over hva som bør rettes. Funnene er de samme.

### Velg dybde

| Dybde | Kommando | Passer til |
|---|---|---|
| Standard | `gjennomgang --modus egen ~/inn/MinApp` | Underveis i utviklingen, etter mindre endringer |
| Grundig | `gjennomgang --modus egen --dybde grundig ~/inn/MinApp` | Mottak, beslutning om produksjon, eller før en større utrulling |

**Grundig** fordeler lesingen på tre subagenter og lar en egen subagent
kontrollere funn og påstander mot koden før rapporten skrives. Den finner flere
funn, men bruker omtrent dobbelt så mye av Claude-kvoten. En stor kodebase kan
bruke over halve bruksgrensen. Start den når kvoten er nesten ubrukt.

**To gjennomganger av samme kode kan gi ulike funn**, også med samme dybde.
Rapporten er et utvalg av det som er feil, ikke en fullstendig liste. Se
[BAKGRUNN.md](../BAKGRUNN.md#dybde-standard-eller-grundig).

### Velg modell

Uten valg bruker jobben modellen i `CLAUDE_MODELL` på VM-en, og er den tom,
Claude Codes standardmodell. Med `--modell` velger du selv for én jobb:

| Modell | Kommando | Passer til |
|---|---|---|
| Standard (vanligvis Opus) | `gjennomgang ~/inn/MinApp` | Mottak og beslutning om drift |
| Rimeligere | `gjennomgang --modus egen --modell sonnet ~/inn/MinApp` | Egne prosjekter underveis, når kvoten er knapp. Brukte rundt en tredjedel av kvoten til Opus på en liten app |

Gyldige verdier er kortnavnene Claude Code kjenner, eller en full modell-id:

| Verdi | Modell |
|---|---|
| `opus`, `best` | Nyeste Opus |
| `sonnet` | Nyeste Sonnet |
| `haiku` | Nyeste Haiku. Rask og rimelig, men ikke laget for så store oppgaver |
| `fable` | Fable, for de tyngste og lengste oppgavene |
| `opus[1m]`, `sonnet[1m]` | Med stort kontekstvindu (1M), der modellen ikke har det fra før |
| `claude-opus-5-5` o.l. | Låser en bestemt versjon. Kortnavnene følger med når nye versjoner kommer |

I `Start-Gjennomgang.ps1` fullfører Tab kortnavnene etter `-Modell`.
Kortnavnene er dokumentert på
<https://code.claude.com/docs/en/model-config>. En feilstavet modell stoppes i
sjekken før koden skannes, med en melding om at modellen ikke finnes.

Den kraftigste modellen finner klart flest funn. Se
[BAKGRUNN.md](../BAKGRUNN.md#valg-av-modell). Modellen står i e-postemnet, i
forbrukslinja og i rapporthodet.

### Andre valg

| Valg | Virkning |
|---|---|
| `--folg` | Vis jobbloggen til jobben er ferdig. Ctrl+C stopper bare visningen, ikke jobben. Gjør det samme som `tail`-kommandoen i svaret |
| `--vent` | Kjør i forgrunnen og vis fremdriften, for feilsøking. Jobben avbrytes hvis SSH-økten brytes, eller hvis du trykker Ctrl+C. Vil du bare følge med, bruk `--folg` i stedet |
| `--behold` | Behold koden etter jobben, så du kan stille oppfølgingsspørsmål (se under) |
| `--help` | Vis hjelpeteksten |

`--fra-stdin` og `--storrelse` brukes av skriptene for PC-en, og trengs ikke
når du kjører `gjennomgang` selv.

---

## Rapporten

Du får en e-post med:

- **Rapporten** som `.md` og `.docx`
- **`skann-sammendrag.txt`**: hva skannerne fant, og hvilke versjoner som ble brukt
- **Forbruket** i selve e-posten: hvilke modeller som ble brukt, tokens,
  beregnet kostnad etter API-priser, antall runder og tid. Med abonnement
  trekkes det fra kvoten. Tallet gjør det mulig å sammenligne kjøringer, også
  mellom standard og grundig

**Les rapporten før du videresender den.** Hemmeligheter skannerne fant, er
erstattet med `[SENSURERT:<id>]` før Claude leser koden, men skannerne finner
ikke alt, og rapporten kan likevel vise nøkler og passord. Den gjelder også en
løsning som ikke er godkjent. Del den bare med dem som trenger den, og fjern
hemmeligheter først.

Rapporten oppgir hvor mange filer som ble lest, og hvilken modus som ble brukt.
Mangler dekningstallet, er noe galt med oppsettet. Si fra til den som drifter
VM-en.

**Treff er ikke det samme som funn.** Skannerne gir mange falske positiver.
Vurderingen i rapporten skiller mellom dem. Rådataene ligger på VM-en hvis du vil
se selv.

### Hente hele resultatmappa

Rådata og logger ligger i 30 dager. Resultatmappa har rapporten
(`vurdering-<navn>-<dato>.md` og `.docx`), `forbruk.txt`, skann-sammendraget og
skanneresultatene. Jobbloggen (`jobb-logg.txt`) ligger ett nivå opp, i
jobbmappa.

```
scp -r analyse01:/srv/jobber/<bruker>/20261028-104512-MinApp/analyse-ut "C:\Innsendt\analyse-ut"
```

Jobbene dine ser du med `ls /srv/jobber/$USER/` på VM-en.

Jobbene slettes automatisk etter 30 dager. Vil du slette en jobb før det, for
eksempel en som ble avbrutt:

```
rm -rf /srv/jobber/$USER/20261028-104512-MinApp
```

Skjermen i SSH-økten tømmer du med `clear` eller Ctrl+L.

### Oppfølgingsspørsmål

Vil du spørre Claude om noe i rapporten, start jobben med `--behold`. Da blir
koden liggende. Når e-posten har kommet:

```
cd /srv/jobber/$USER/20261028-104512-MinApp/MinApp
claude
```

Koden som blir liggende, er den sensurerte kopien: hemmeligheter skannerne fant,
står som `[SENSURERT:<id>]`, og `sensurert.txt` i resultatmappa sier hva slags
hemmelighet det var og hvor den sto. `.git` er flyttet til `../innsendt-git` og
er ikke sensurert. Ikke gi Claude lov til å lese den mappa.

Start med å si hvor resultatene ligger, så den ikke prøver å skanne på nytt:

```
Skanneresultatene og rapporten ligger i ../analyse-ut/. Ikke kjør skanningen på
nytt. Hvorfor vurderte du autentiseringen som kritisk?
```

Koden og `innsendt-git` slettes uansett sammen med resten av jobben etter 30
dager. Er du ferdig før det, slett jobben selv (se over), så ikke den
usensurerte historikken blir liggende.

---

## Hvis noe går galt

Feiler en jobb, får du en e-post med «FEILET» i emnet. Øverst står den
sannsynlige årsaken i klartekst, hvis den er kjent, og enten kommandoen for å
starte jobben på nytt eller beskjed om å sende inn koden på nytt (se under).
Under kommer de siste linjene fra loggen og fra Claude Code.

| Melding | Hva du gjør |
|---|---|
| «mangler e-postadresse» | Du er ikke registrert ferdig. Kontakt den som drifter VM-en |
| «skillen mangler» | Kontakt den som drifter VM-en |
| «fant ikke mappa» eller «fant ikke '….zip'» | Sjekk stien med `ls ~/inn/` |
| «Modellen finnes ikke, eller kontoen din har ikke tilgang til den» | Sjekk stavemåten i `--modell`. Gyldige verdier står i meldingen og under [Velg modell](#velg-modell) |
| «zip-fila kom ikke fram i sin helhet» | Overføringen fra skriptet ble brutt. Kjør skriptet på nytt |
| «skanningen feilet» | Kontakt den som drifter VM-en |
| «ikke logget inn i Claude Code» | Kjør `claude`, logg inn, avslutt med `/exit` og start jobben igjen |
| «brukt opp kvoten eller kredittene» | Vent til kvoten fornyes. Tidspunktet står i meldingen, for eksempel «resets 6pm». Store kodebaser kan bruke opp kvoten midt i en jobb, selv om sjekken før start var OK |
| «Claude Code avsluttet med feil» | Les linjene fra Claude Code i e-posten. Forstår du dem ikke, kontakt den som drifter VM-en |
| «... brukte mer enn 60 minutter» | Kodebasen er stor. Send inn en mindre del, eller be den som drifter VM-en om lengre tidsgrense |
| «skrev ingen rapportfil» | Kontakt den som drifter VM-en |
| «sensureringen av hemmeligheter feilet» | Kontakt den som drifter VM-en. Ikke start jobben på nytt fra jobbmappa |
| Ingen e-post etter en time | Se loggen med `tail -50 /srv/jobber/$USER/<jobb>/jobb-logg.txt` |

Etter en feil blir koden liggende i jobbmappa. Feilet jobben før sensureringen
startet, kan du starte den på nytt direkte, med samme modus, dybde og modell som
sist. Hele kommandoen står da i «FEILET»-e-posten, for eksempel:

```
gjennomgang --modus mottak --dybde standard /srv/jobber/$USER/20261028-104512-MinApp/MinApp
```

Feilet den senere, kan hemmelighetene i koden allerede være erstattet med
`[SENSURERT:<id>]`, og git-historikken kan være flyttet ut. En ny gjennomgang av
den kopien kunne gått glipp av hemmeligheter og historikk. E-posten sier da at
koden må sendes inn på nytt fra PC-en, og det gjør du som første gang.

---

## Gjør og ikke gjør

**Gjør:**

- Klon på egen PC og kopier inn. Da får du git-historikken med.
- Velg modus etter formål. Den styrer hva rapporten svarer på.
- Les rapporten før du deler den.

**Ikke gjør:**

- **Ikke bygg eller kjør innsendt kode på VM-en**, verken `npm install`,
  `dotnet build`, `npm test` eller lignende. Det kjører kode fra prosjektet før
  noen har vurdert den. Claude Code er sperret for dette, men gjør det heller
  ikke selv.
- **Ikke del Claude-kontoen** eller Linux-kontoen din.
- **Ikke legg kode andre steder enn `~/inn/`.** Koden i `~/inn/` blir flyttet inn
  i en jobb og slettet. Kode du legger andre steder blir liggende, og havner i
  backupen. Kode som blir liggende i `~/inn/` uten at du starter en
  gjennomgang, slettes automatisk etter 30 dager.
- **Ikke videresend rapporten uten å ha lest den.**
