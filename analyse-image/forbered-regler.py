"""Gjør det offentlige regelsettet klart for opengrep. Kjøres når imaget bygges.

1. Fjerner YAML som ikke er regelsett (testfiler, statistikk, CI-oppsett,
   *.test.yaml).
   Opengrep avbryter hele kjøringen hvis én konfigurasjonsfil er ugyldig.
2. Gir regler med samme id i samme mappe unike id-er. Opengrep lager id-en av
   mappestien og id-feltet, beholder bare én av like id-er og hopper stille
   over resten (i semgrep-rules gjaldt det blant annet fire SSRF-regler for C#).

Bruk: forbered-regler.py <regelmappe>
"""
import os
import re
import sys

ID = re.compile(r'^( {0,2}- id:\s*)(\S+)\s*$', re.MULTILINE)

rot = sys.argv[1]
fjernet = omdøpt = 0
sett = {}

for mappe, _, navn in sorted(os.walk(rot)):
    for n in sorted(navn):
        if not n.endswith(('.yaml', '.yml')):
            continue

        sti = os.path.join(mappe, n)
        tekst = open(sti, encoding='utf-8', errors='replace').read()
        # *.test.yaml er eksempler for å teste reglene, også når de starter med
        # 'rules:'. Flere av dem har med vilje like id-er.
        if n.endswith(('.test.yaml', '.test.yml')) or not re.search(r'^rules:', tekst, re.MULTILINE):
            os.remove(sti)
            fjernet += 1
            continue

        stamme = os.path.splitext(n)[0]

        def unik(m):
            global omdøpt
            nøkkel = (mappe, m.group(2))
            if nøkkel not in sett:
                sett[nøkkel] = sti
                return m.group(0)

            omdøpt += 1
            return f'{m.group(1)}{m.group(2)}-{stamme}'

        ny = ID.sub(unik, tekst)
        if ny != tekst:
            with open(sti, 'w', encoding='utf-8') as f:
                f.write(ny)

# Tomme mapper etter fjerningen.
for mappe, undermapper, navn in sorted(os.walk(rot), reverse=True):
    if not undermapper and not navn:
        os.rmdir(mappe)

antall = sum(1 for _, _, navn in os.walk(rot) for n in navn if n.endswith(('.yaml', '.yml')))
print(f'Regelfiler installert: {antall} (fjernet {fjernet} som ikke er regler, '
      f'ga {omdøpt} like id-er nye navn)')
sys.exit(0 if antall > 1500 else 1)
