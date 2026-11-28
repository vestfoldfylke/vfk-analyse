"""Sammenligner markørene i testfilene med resultatet av kodeskann.sh.

'ruleid: <regel>' betyr at neste linje skal gi treff, 'ok: <regel>' at den ikke
skal det. Bare egne regler (vfk-*) sjekkes. Kjøres når imaget bygges, og bygget
stopper hvis en regel mangler treff eller gir falske treff.

Bruk: sjekk-regler.py <testmappe> <resultat.json>
"""
import json
import os
import re
import sys

testmappe, resultat = sys.argv[1], sys.argv[2]


def rel(sti):
    return os.path.relpath(sti, testmappe).replace('\\', '/')


forventet, forbudt = set(), set()
for mappe, _, navn in os.walk(testmappe):
    for n in navn:
        sti = os.path.join(mappe, n)
        for nr, linje in enumerate(open(sti, encoding='utf-8'), start=1):
            for type_, regel in re.findall(r'\b(ruleid|ok):\s*(vfk-[\w-]+)', linje):
                nøkkel = (regel, rel(sti), nr + 1)
                (forventet if type_ == 'ruleid' else forbudt).add(nøkkel)

data = json.load(open(resultat, encoding='utf-8'))
funnet = set()
for r in data['results']:
    regel = r['check_id'].split('.')[-1]
    if regel.startswith('vfk-'):
        funnet.add((regel, rel(r['path']), r['start']['line']))

regler_med_test = {r for r, _, _ in forventet}
mangler = sorted(forventet - funnet)
falske = sorted(funnet & forbudt)
uventet = sorted(funnet - forventet - forbudt)

for tittel, liste in (('MANGLER', mangler), ('FALSKT TREFF', falske), ('UVENTET', uventet)):
    for x in liste:
        print(f'{tittel}: {x[0]} i {x[1]}:{x[2]}')

for e in data['errors']:
    print(f'FEIL: {e.get("path")}: {(e.get("message") or "")[:150]}')

print(f'Egne regler testet: {len(regler_med_test)}, forventede treff {len(forventet & funnet)}'
      f' av {len(forventet)}, falske {len(falske)}, uventede {len(uventet)}')
sys.exit(1 if mangler or falske or uventet or data['errors'] else 0)
