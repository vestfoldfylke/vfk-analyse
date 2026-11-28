#!/usr/bin/env bash
# Laster ned sårbarhetsdatabasene til OSV-Scanner under bygget, slik at
# skanningen kan kjøre uten nett.
#
# OSV-Scanner henter bare databasene for økosystemene den finner i prosjektet
# den skanner. Derfor skannes en liten mappe med én manifestfil per økosystem
# vi skal dekke. Pakkene og versjonene er tilfeldige gamle versjoner; det
# eneste som betyr noe er at hvert økosystem blir gjenkjent.
#
# Bruk: hent-osv-db.sh <mappe-for-databasene>

set -euo pipefail

DB="$1"
D="$(mktemp -d)"
trap 'rm -rf "$D"' EXIT

mkdir -p "$D"/{npm,pypi,nuget,go,maven,packagist,rubygems,crates}

cat > "$D/npm/package-lock.json" <<'EOF'
{"name":"x","lockfileVersion":3,"packages":{"":{"name":"x"},"node_modules/left-pad":{"version":"1.0.0"}}}
EOF
echo 'six==1.0.0' > "$D/pypi/requirements.txt"
cat > "$D/nuget/packages.lock.json" <<'EOF'
{"version":1,"dependencies":{"net8.0":{"Newtonsoft.Json":{"type":"Direct","resolved":"12.0.1"}}}}
EOF
printf 'module x\n\ngo 1.22\n\nrequire golang.org/x/text v0.3.0\n' > "$D/go/go.mod"
cat > "$D/maven/pom.xml" <<'EOF'
<project><modelVersion>4.0.0</modelVersion><groupId>x</groupId><artifactId>x</artifactId><version>1</version>
<dependencies><dependency><groupId>junit</groupId><artifactId>junit</artifactId><version>4.12</version></dependency></dependencies></project>
EOF
echo '{"packages":[{"name":"a/b","version":"1.0.0"}],"packages-dev":[]}' > "$D/packagist/composer.lock"
printf 'GEM\n  remote: https://rubygems.org/\n  specs:\n    rack (2.0.0)\n\nPLATFORMS\n  ruby\n\nDEPENDENCIES\n  rack\n' \
    > "$D/rubygems/Gemfile.lock"
printf 'version = 3\n\n[[package]]\nname = "smallvec"\nversion = "1.0.0"\nsource = "registry+https://github.com/rust-lang/crates.io-index"\n' \
    > "$D/crates/Cargo.lock"

# Exit code 1 means vulnerabilities were found, which is expected here.
STATUS=0
OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$DB" osv-scanner scan source -r \
    --offline-vulnerabilities --download-offline-databases \
    --no-resolve --no-call-analysis=all \
    --format json --output "$D/resultat.json" "$D" > "$D/logg.txt" 2>&1 || STATUS=$?
if [ "$STATUS" -gt 1 ]; then
    cat "$D/logg.txt" >&2
    echo "FEIL: OSV-Scanner klarte ikke å hente databasene (kode $STATUS)." >&2
    exit 1
fi

# Every ecosystem must have a database. A database is only downloaded when its
# test file was recognized. Without it the scan finds nothing, and that looks
# like "no vulnerabilities".
MANGLER=""
for E in npm PyPI NuGet Go Maven Packagist RubyGems crates.io; do
    [ -s "$DB/osv-scalibr/$E/all.zip" ] || MANGLER="$MANGLER $E"
done
if [ -n "$MANGLER" ]; then
    echo "FEIL: mangler OSV-database for:$MANGLER" >&2
    exit 1
fi

# The JSON lists only vulnerable packages. A database per ecosystem (above)
# shows that each test file was recognized; this shows matching works.
TREFF="$(jq '[.results[]?.packages[]? | select((.vulnerabilities // []) | length > 0)] | length' "$D/resultat.json")"
if [ "$TREFF" -lt 1 ]; then
    echo "FEIL: databasene ga ingen treff på de gamle testpakkene." >&2
    exit 1
fi

echo "OSV-databaser lastet ned: 8 økosystemer, $(du -sh "$DB" | cut -f1)"
