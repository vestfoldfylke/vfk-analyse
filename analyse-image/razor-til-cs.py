"""Trekker @code- og @functions-blokkene i .razor- og .cshtml-filer ut som .cs,
slik at C#-reglene kan skanne dem.

Opengrep leser ikke Razor. Innholdet i @code er likevel vanlig C#. Alt utenfor
blokkene blir tomme linjer, og '@code {' blir 'class __Razor {'. Et treff på
linje N i den uttrukne fila er derfor linje N i .razor-fila.

Bruk: razor-til-cs.py <kilde> <mål> [mappe som utelates ...]
"""
import os
import re
import sys

START = re.compile(r'@(code|functions)\s*\{')

# Razor godtar direktiver som '@inject T x' inne i @code. Det gjør ikke C#.
DIREKTIV = re.compile(r'(?m)^[ \t]*@(inject|attribute|using|implements|inherits)\b[^\n]*')


def hopp_over_streng(s, i):
    """Gir indeksen etter en streng- eller tegnliteral som starter i s[i], eller None."""
    m = re.match(r'(\$*)(@?)(\$*)("""+|"|\')', s[i:])
    if not m:
        return None

    dollar = len(m.group(1)) + len(m.group(3))
    verbatim = m.group(2) == '@'
    quote = m.group(4)
    j = i + m.end()
    if len(quote) >= 3:
        slutt = s.find(quote, j)
        return len(s) if slutt < 0 else slutt + len(quote)

    # depth > 0: inne i et {uttrykk} i en interpolert streng, der det kan
    # ligge nye strenger.
    depth = 0
    while j < len(s):
        c = s[j]
        if dollar and c == '{':
            if s.startswith('{{', j) and dollar == 1:
                j += 2
                continue

            depth += 1
        elif dollar and c == '}' and depth:
            depth -= 1
        elif depth and c in '"\'':
            k = hopp_over_streng(s, j)
            if k:
                j = k
                continue
        elif not depth and c == '\\' and not verbatim:
            j += 2
            continue
        elif not depth and c == quote:
            if verbatim and s.startswith(quote * 2, j):
                j += 2
                continue

            return j + 1
        elif c == '\n' and not verbatim and quote != '"':
            return j

        j += 1

    return j


def blokkslutt(s, i):
    """s[i] er åpningsklammen. Gir indeksen til klammen som lukker den."""
    depth = 0
    while i < len(s):
        if s.startswith('//', i):
            i = s.find('\n', i)
            if i < 0:
                return len(s)

            continue

        if s.startswith('/*', i):
            i = s.find('*/', i)
            i = len(s) if i < 0 else i + 2
            continue

        k = hopp_over_streng(s, i) if s[i] in '"\'$@' else None
        if k:
            i = k
            continue

        if s[i] == '{':
            depth += 1
        elif s[i] == '}':
            depth -= 1
            if depth == 0:
                return i

        i += 1

    return len(s)


def blank(tekst):
    return re.sub(r'[^\n]', ' ', tekst)


def konverter(kilde):
    ut, pos, antall = [], 0, 0
    for m in START.finditer(kilde):
        if m.start() < pos:
            continue

        klamme = m.end() - 1
        slutt = blokkslutt(kilde, klamme)
        ut.append(blank(kilde[pos:m.start()]))
        # Linjeskift mellom '@code' og '{' beholdes, så linjenumrene stemmer.
        ut.append('class __Razor ' + blank(kilde[m.start():klamme]) + '{')
        ut.append(DIREKTIV.sub(lambda d: blank(d.group(0)), kilde[m.end():slutt + 1]))
        pos = slutt + 1
        antall += 1

    ut.append(blank(kilde[pos:]))

    return ''.join(ut), antall


def main(kilde_rot, mål_rot, utelat):
    filer = blokker = 0
    for mappe, undermapper, navn in os.walk(kilde_rot):
        undermapper[:] = [x for x in undermapper if x not in utelat and x != '.git']
        for n in navn:
            if not n.endswith(('.razor', '.cshtml')):
                continue

            sti = os.path.join(mappe, n)
            try:
                tekst = open(sti, encoding='utf-8-sig', errors='replace').read()
            except OSError as e:
                print(f'razor-til-cs: kunne ikke lese {sti}: {e}', file=sys.stderr)
                continue

            cs, antall = konverter(tekst)
            if not antall:
                continue

            mål = os.path.join(mål_rot, os.path.relpath(sti, kilde_rot) + '.cs')
            os.makedirs(os.path.dirname(mål), exist_ok=True)
            with open(mål, 'w', encoding='utf-8') as f:
                f.write(cs)

            filer += 1
            blokker += antall

    print(f'razor-til-cs: {filer} filer, {blokker} @code-blokker')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], set(sys.argv[3:]))
