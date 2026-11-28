# Analyse-image for kodegjennomgang — Vestfold fylkeskommune
#
# Inneholder skanneverktøyene som brukes av vfk-kodegjennomgang-skillen,
# i låste versjoner slik at rapporter er sammenlignbare over tid.
#
# Bygg:  docker build -t vfk-analyse:1.0 .
# Bruk:  se README.md
#
# Versjonene under er verifisert mot gjeldende utgivelser 2026-11-27 (alle er
# nyeste stabile utgivelse). Se README, avsnittet «Versjoner», for hvordan de
# oppdateres.

FROM python:3.12-slim

# Verktøyversjoner og sjekksummer samlet ett sted. Endre her, ikke i
# kommandoene under. Sjekksummene er hentet fra utgivelsessidene (betterleaks:
# checksums.txt, trivy: *_checksums.txt, osv-scanner: osv-scanner_SHA256SUMS,
# opengrep: sha256 som GitHub viser for filen). Endres versjonen, må
# sjekksummene endres samtidig, ellers stopper bygget.
ARG BETTERLEAKS_VERSION=1.10.1
ARG BETTERLEAKS_SHA256_AMD64=c174b42d7aa60caf58c0c3e555c0e4bed01fe6b0d99a412bce777b5af4ce913e
ARG BETTERLEAKS_SHA256_ARM64=62a63199f9f61a6b5e5a6f58f048493db20fbc8c770014f4d903a4d97886e1bf
ARG TRIVY_VERSION=0.76.2
ARG TRIVY_SHA256_AMD64=bc0fc726e017b8927a62b2d3531d7a84ee01769daf5c99ed866dced54089fdbf
ARG TRIVY_SHA256_ARM64=ab9d51f86e6a5fb936f605faff6b593ac51bc378fff4d3e8b9d58358b9c367c3
ARG OSV_SCANNER_VERSION=2.7.1
ARG OSV_SCANNER_SHA256_AMD64=fb7dab19a8bd9bbe5c3189f09d4b7ee1820c9553a23bac202648a56efd2f6ee8
ARG OSV_SCANNER_SHA256_ARM64=983d22fbad9724514e3fcc6acc83b5fa64c5ffa6b0d9f510028f22c1b223ff81
ARG OPENGREP_VERSION=2.1.0
ARG OPENGREP_SHA256_AMD64=d6a68a84c01a3d8ee933f60847decf1b4d0fd7791a26833b32b95922baf28974
ARG OPENGREP_SHA256_ARM64=3abfc87d66f208efd143a1b408d489af934cea7d9968ab1f37dca001f9886092
ARG SEMGREP_RULES_COMMIT=a5ad1714f00c9f7fde980cab0ea1d6dc6d414fd2

ENV SEMGREP_RULES_COMMIT=${SEMGREP_RULES_COMMIT} \
    DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1

# Grunnpakker. git trengs for at betterleaks skal kunne lese historikk,
# jq for enkel behandling av JSON-rapporter. Python følger med grunnimaget og
# brukes av hjelpeskriptene (razor-til-cs.py og andre).
# upgrade: Debian-rettelser kommer med i bygget uten å vente på at
# python:3.12-slim bygges på nytt.
RUN apt-get update && apt-get upgrade -y \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        jq \
        tzdata \
    && rm -rf /var/lib/apt/lists/*

# --- betterleaks: hemmeligheter i kode og git-historikk ---
# Etterfølgeren til gitleaks, fra samme utvikler (MIT). Leser samme
# konfigurasjonsformat, har over dobbelt så mange regler (blant annet
# Azure Storage, Service Bus og passord i kode), og kjører ikke kommandoer fra
# git-konfigurasjonen i repoet den skanner. Gitleaks får ikke lenger nye
# versjoner, og binæren hadde over 70 kjente sårbarheter i Go og bibliotekene.
# v1 er vedlikeholdslinjen; skann.sh er skrevet for kommandolinjen i 1.x.
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in \
         amd64) BL_ARCH=x64;   BL_SHA="$BETTERLEAKS_SHA256_AMD64" ;; \
         arm64) BL_ARCH=arm64; BL_SHA="$BETTERLEAKS_SHA256_ARM64" ;; \
         *) echo "Ustøttet arkitektur: $ARCH" >&2; exit 1 ;; \
       esac \
    && curl -fsSL -o /tmp/betterleaks.tar.gz \
        "https://github.com/betterleaks/betterleaks/releases/download/v${BETTERLEAKS_VERSION}/betterleaks_${BETTERLEAKS_VERSION}_linux_${BL_ARCH}.tar.gz" \
    && echo "${BL_SHA}  /tmp/betterleaks.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/betterleaks.tar.gz -C /usr/local/bin betterleaks \
    && chmod +x /usr/local/bin/betterleaks \
    && rm /tmp/betterleaks.tar.gz \
    && betterleaks version

# --- osv-scanner: sårbare avhengigheter, i tillegg til trivy ---
# Leser .csproj direkte. Trivy trenger packages.lock.json eller obj/ fra et
# bygg, og ser ellers ingen NuGet-pakker i et .NET-prosjekt (Apache-2.0).
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in \
         amd64) OSV_SHA="$OSV_SCANNER_SHA256_AMD64" ;; \
         arm64) OSV_SHA="$OSV_SCANNER_SHA256_ARM64" ;; \
         *) echo "Ustøttet arkitektur: $ARCH" >&2; exit 1 ;; \
       esac \
    && curl -fsSL -o /usr/local/bin/osv-scanner \
        "https://github.com/google/osv-scanner/releases/download/v${OSV_SCANNER_VERSION}/osv-scanner_linux_${ARCH}" \
    && echo "${OSV_SHA}  /usr/local/bin/osv-scanner" | sha256sum -c - \
    && chmod +x /usr/local/bin/osv-scanner \
    && osv-scanner --version | head -1

# --- trivy: sårbare avhengigheter og lisenser ---
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in \
         amd64) TV_ARCH=64bit; TV_SHA="$TRIVY_SHA256_AMD64" ;; \
         arm64) TV_ARCH=ARM64; TV_SHA="$TRIVY_SHA256_ARM64" ;; \
         *) echo "Ustøttet arkitektur: $ARCH" >&2; exit 1 ;; \
       esac \
    && curl -fsSL -o /tmp/trivy.tar.gz \
        "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-${TV_ARCH}.tar.gz" \
    && echo "${TV_SHA}  /tmp/trivy.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/trivy.tar.gz -C /usr/local/bin trivy \
    && chmod +x /usr/local/bin/trivy \
    && rm /tmp/trivy.tar.gz \
    && trivy --version

# --- opengrep: statisk kodeanalyse ---
# Åpen fork av Semgrep (LGPL-2.1) med parser for C# 14. Semgrep Community
# Edition støtter C# bare til versjon 13 og ga parsefeil i en stor del av
# filene i moderne .NET-prosjekter. Én selvstendig binærfil, uten Python.
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in \
         amd64) OG_ARCH=x86;     OG_SHA="$OPENGREP_SHA256_AMD64" ;; \
         arm64) OG_ARCH=aarch64; OG_SHA="$OPENGREP_SHA256_ARM64" ;; \
         *) echo "Ustøttet arkitektur: $ARCH" >&2; exit 1 ;; \
       esac \
    && curl -fsSL -o /usr/local/bin/opengrep \
        "https://github.com/opengrep/opengrep/releases/download/v${OPENGREP_VERSION}/opengrep_linux_${OG_ARCH}" \
    && echo "${OG_SHA}  /usr/local/bin/opengrep" | sha256sum -c - \
    && chmod +x /usr/local/bin/opengrep \
    && opengrep --version

# --- Forhåndslast regelsett og databaser ---
# Poenget er at containeren skal kunne kjøre analysen UTEN nettverk.
# Alt som ellers ville blitt hentet ved kjøretid, hentes her under bygg.

ENV SEMGREP_RULES_DIR=/opt/semgrep-rules \
    TRIVY_CACHE_DIR=/opt/trivy-cache \
    OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY=/opt/osv-db \
    VFK_DIR=/opt/vfk

# Det offentlige regelsettet (semgrep-rules) hentes fra kilden og låses til en
# commit. Det klones i stedet for å hentes fra et register: da ligger reglene
# som filer i imaget, kan versjonsfestes, og krever ikke nett ved kjøring.
#
# Lisensen for regelsettet tillater bare internt bruk. Derfor ligger det ikke
# i repoet, men hentes av hver virksomhet når den bygger. Et ferdig bygget
# image med reglene skal ikke deles videre.
#
# forbered-regler.py fjerner YAML som ikke er regler, og gir like id-er nye
# navn (se fila).
COPY forbered-regler.py /tmp/forbered-regler.py
RUN git clone --depth 1 https://github.com/semgrep/semgrep-rules.git /tmp/rules \
    && cd /tmp/rules \
    && git fetch --depth 1 origin "${SEMGREP_RULES_COMMIT}" \
    && git checkout -q "${SEMGREP_RULES_COMMIT}" \
    && mkdir -p "$SEMGREP_RULES_DIR" \
    && cp -r /tmp/rules/* "$SEMGREP_RULES_DIR/" \
    && rm -rf /tmp/rules "$SEMGREP_RULES_DIR/.git" "$SEMGREP_RULES_DIR/.github" \
    && python3 -I /tmp/forbered-regler.py "$SEMGREP_RULES_DIR" \
    && rm /tmp/forbered-regler.py

# Egne regler for ASP.NET Core og Blazor, med testfiler, og skriptene for
# kodeanalysen.
COPY regler/ /opt/vfk/regler/
COPY razor-til-cs.py sjekk-regler.py sensur.py /opt/vfk/
COPY kodeskann.sh /usr/local/bin/kodeskann
RUN chmod +x /usr/local/bin/kodeskann

# Verifiser reglene før imaget tas i bruk. Bygget stopper hvis
#  - opengrep ikke laster regelsettet, eller ikke skanner filer
#  - noen regler blir hoppet over fordi id-en finnes fra før
#  - de egne reglene ikke gir nøyaktig treffene i testfilene, også i
#    @code-blokken i test/Side.razor
# Et image med ubrukelige regler er verre enn ingenting, fordi det gir tomme
# resultater som kan forveksles med «ingen funn».
RUN : > /tmp/verifiser.log \
    && kodeskann /opt/vfk/regler/test /tmp/verifiser.json /tmp/verifiser.log \
    && if grep -q "Duplicated rule id" /tmp/verifiser.log; then \
         grep "Duplicated rule id" /tmp/verifiser.log; exit 1; fi \
    && N="$(jq '.paths.scanned | length' /tmp/verifiser.json)" \
    && R="$(jq '.paths.razor_code | length' /tmp/verifiser.json)" \
    && echo "Verifisering: filer skannet = $N, razor-filer = $R" \
    && test "$N" -gt 0 && test "$R" -gt 0 \
    && python3 -I /opt/vfk/sjekk-regler.py /opt/vfk/regler/test /tmp/verifiser.json \
    && rm -f /tmp/verifiser.json /tmp/verifiser.log

# Trivy sårbarhetsdatabase.
RUN mkdir -p "$TRIVY_CACHE_DIR" \
    && trivy image --download-db-only --cache-dir "$TRIVY_CACHE_DIR"

# Misconfig-sjekkene (Rego-regler for Dockerfile, compose, k8s, terraform) ligger
# i en egen bundle som trivy henter ved forste kjoring. Den maa forhaandslastes,
# ellers feiler misconfig-skanningen naar containeren kjorer med --network none.
# En dummy-skanning tvinger nedlastingen inn i cachen.
RUN mkdir -p /tmp/miscfg \
    && printf 'FROM alpine\nUSER root\n' > /tmp/miscfg/Dockerfile \
    && trivy fs --cache-dir "$TRIVY_CACHE_DIR" --scanners misconfig \
        --format json --output /dev/null /tmp/miscfg \
    && rm -rf /tmp/miscfg \
    && echo "Misconfig-sjekker forhaandslastet"

# OSV-databasene for npm, PyPI, NuGet, Go, Maven, Packagist, RubyGems og
# crates.io (rundt 300 MB). Skriptet stopper bygget hvis en mangler.
COPY hent-osv-db.sh /tmp/hent-osv-db.sh
RUN bash /tmp/hent-osv-db.sh "$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" \
    && rm /tmp/hent-osv-db.sh

# Skanneskriptet og betterleaks-konfigurasjonen.
COPY skann.sh /usr/local/bin/skann
COPY betterleaks.toml /opt/betterleaks.toml
RUN chmod +x /usr/local/bin/skann \
    && betterleaks config check --config /opt/betterleaks.toml \
    && echo "betterleaks-konfigurasjon verifisert"

# Selvtest av hele skann.sh på en kopi av testfilene, som et git-repo med to
# commits og et web-prosjekt uten AnalysisModeSecurity. Bygget stopper hvis
#  - skann.sh skriver noe til stderr (en feil i et jq-uttrykk gikk ellers bare
#    til jobbloggen, og logglinja manglet tallet sitt)
#  - et verktøy ikke står som OK, også runden for @code i .razor
#  - sammendraget mangler commit, .NET-linja eller tallet for egne regler
#  - en fil med CRLF på disk (som etter kloning på Windows) ikke meldes som
#    bare linjeskift
#  - betterleaks ikke finner hemmeligheten både i historikken (en fil som er
#    slettet i siste commit) og i en fil som ikke er i git
#  - osv-scanner ikke finner sårbare pakker i Web.csproj (uten lockfil)
#  - git-konfigurasjonen i repoet får kjøre en kommando. Testen legger inn
#    fsmonitor, textconv og et clean-filter som alle prøver å lage en fil.
#  The test value is a random value in GitHub's token format, made here so
#  that no file in the repo looks like a real credential.
RUN set -e; T=/tmp/selvtest; mkdir -p "$T/src" "$T/out"; \
    cp -r /opt/vfk/regler/test/. "$T/src/"; \
    H="ghp_$(head -c 400 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | head -c 36)"; \
    git -C "$T/src" init -q -b main; \
    echo "$H" > "$T/src/slettet.txt"; \
    git -C "$T/src" add -A; \
    git -C "$T/src" -c user.name=Selvtest -c user.email=selvtest@example.invalid \
        commit -q -m "Selvtest"; \
    git -C "$T/src" rm -q slettet.txt; \
    git -C "$T/src" -c user.name=Selvtest -c user.email=selvtest@example.invalid \
        commit -q -m "Fjern hemmeligheten"; \
    echo "$H" > "$T/src/ikke-i-git.txt"; \
    K="$(head -c 400 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | head -c 24)"; \
    printf '{"AzureAd": {"TenantId": "common", "ClientSecret": "%s"}}\n' "$K" \
        > "$T/src/appsettings.Production.json"; \
    echo '*.json diff=x filter=y' > "$T/src/.git/info/attributes"; \
    git -C "$T/src" config diff.x.textconv "sh -c 'touch /tmp/selvtest-KJORT; cat \"\$1\"' -"; \
    git -C "$T/src" config filter.y.clean "sh -c 'touch /tmp/selvtest-KJORT; cat'"; \
    git -C "$T/src" config core.fsmonitor "sh -c 'touch /tmp/selvtest-KJORT' #"; \
    sed -i 's/$/\r/' "$T/src/appsettings.json"; \
    SKANN_SRC="$T/src" SKANN_OUT="$T/out" skann > "$T/stdout" 2> "$T/stderr" || true; \
    S="$T/out/skann-sammendrag.txt"; L="$T/out/skann-logg.txt"; \
    if [ -s "$T/stderr" ]; then echo "skann.sh skrev til stderr:"; cat "$T/stderr"; exit 1; fi; \
    if [ -e /tmp/selvtest-KJORT ]; then echo "git kjørte en kommando fra repoets konfigurasjon."; exit 1; fi; \
    if ! { test "$(grep -cE '^  (betterleaks|opengrep|trivy|osv-scanner) +OK' "$S")" -eq 4 \
        && grep -qE '^  opengrep +OK .*razor-filer: OK\)$' "$S" \
        && grep -qE '^  Commit: +[0-9a-f]{40}$' "$S" \
        && grep -q '^  Forfatter: Selvtest$' "$S" \
        && grep -qF '  Arbeidskopi: lik siste commit (bare linjeskift skiller i 1 filer' "$S" \
        && grep -qE '^  Web/Web\.csproj +web +MANGLER$' "$S" \
        && grep -qE 'av dem [0-9]+ fra egne regler' "$L" \
        && jq -e 'any(.[]; .Kilde == "historikk" and .File == "slettet.txt")' "$T/out/betterleaks.json" >/dev/null \
        && jq -e 'any(.[]; .Kilde == "arbeidskopi" and .File == "ikke-i-git.txt")' "$T/out/betterleaks.json" >/dev/null \
        && grep -qE '^  osv-scanner +OK [1-9][0-9]* sårbarheter i [1-9]' "$S" \
        && grep -qE 'bare funnet av osv-scanner: [1-9]' "$L"; }; then \
        echo "Selvtest av skann.sh feilet. Sammendrag og logg:"; cat "$S" "$L"; \
        jq -c '.[] | {Kilde, File, RuleID}' "$T/out/betterleaks.json" || true; exit 1; \
    fi; \
    echo "Selvtest av skann.sh: OK"; \
    python3 -I /opt/vfk/sensur.py --ut "$T/out" --kode "$T/src"; \
    if grep -rqF -e "$H" -e "$K" --exclude-dir=.git "$T/src" "$T/out"; then \
        echo "Sensur: verdier finnes fortsatt:"; grep -rlF -e "$H" -e "$K" --exclude-dir=.git "$T/src" "$T/out"; exit 1; \
    fi; \
    mkdir -p "$T/k/kode" "$T/k/ut"; echo '[]' > "$T/k/ut/betterleaks.json"; \
    printf '{"AzureAd": {"TenantId": "common", "ClientSecret": "%s"}}\n' "$K" \
        > "$T/k/kode/appsettings.Staging.json"; \
    python3 -I /opt/vfk/sensur.py --ut "$T/k/ut" --kode "$T/k/kode" > /dev/null; \
    if ! { grep -qF '[SENSURERT:S' "$T/src/ikke-i-git.txt" \
        && grep -qF '"ClientSecret": "[SENSURERT:' "$T/src/appsettings.Production.json" \
        && grep -qF '"TenantId": "common"' "$T/src/appsettings.Production.json" \
        && grep -qE '^S[0-9]+  betterleaks github-pat, lengde 40$' "$T/out/sensurert.txt" \
        && grep -qE 'slettet\.txt:1 \(historikk' "$T/out/sensurert.txt" \
        && grep -q '^Sensurering (koden og resultatfilene)' "$T/out/skann-sammendrag.txt" \
        && grep -qF '"ClientSecret": "[SENSURERT:K1]"' "$T/k/kode/appsettings.Staging.json" \
        && grep -qE '^K1  nøkkel "ClientSecret", lengde 24$' "$T/k/ut/sensurert.txt" \
        && ! grep -rqF "$K" "$T/k"; }; then \
        echo "Selvtest av sensur.py feilet:"; cat "$T/out/sensurert.txt" "$T/k/ut/sensurert.txt"; exit 1; \
    fi; \
    echo "Selvtest av sensur.py: OK"; \
    rm -rf "$T"

# Kjør som ikke-root. Innsendt kode skal aldri analyseres med root-rettigheter.
# a+rX: på den delte VM-en kjører containeren med brukerens uid, ikke som
# analyse, og må likevel kunne lese regler og database.
RUN useradd --create-home --shell /bin/bash analyse \
    && chown -R analyse:analyse /opt/semgrep-rules /opt/trivy-cache /opt/osv-db /opt/vfk \
    && chmod -R a+rX /opt/semgrep-rules /opt/trivy-cache /opt/osv-db /opt/vfk
# Git nekter aa lese repoer som eies av en annen bruker ("dubious ownership").
# Ved bind-mount fra verten eies filene av verten, ikke av analyse-brukeren, og
# betterleaks kan da ikke skanne historikken. Det er trygt fordi skann.sh aldri
# lar git lese konfigurasjonen i det innsendte repoet (se «renset git-katalog»).
#
# Konfigurasjonen skrives til /etc/gitconfig (--system) og ikke til brukerens
# hjemmemappe (--global). Grunnen: kjoreskriptet setter HOME=/tmp for at
# --read-only skal virke, og da leser git aldri /home/analyse/.gitconfig.
# /etc/gitconfig leses uansett hvor HOME peker.
RUN git config --system --add safe.directory '*' \
    && git config --system --add safe.directory /src \
    && test -f /etc/gitconfig \
    && echo "safe.directory satt paa systemnivaa"

USER analyse

# Git nekter aa operere paa repoer som eies av en annen bruker ("dubious
# ownership"). Ved bind-mount fra Windows eies filene av verten, ikke av
# analyse-brukeren, og betterleaks kunne derfor ikke skanne historikken i det hele
# tatt. /src er montert skrivebeskyttet, saa dette gir ingen ekstra risiko.
WORKDIR /src

ENTRYPOINT ["/usr/local/bin/skann"]
