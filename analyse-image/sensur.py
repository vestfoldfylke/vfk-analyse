"""Sensurerer hemmeligheter før Claude Code leser koden og skanneresultatene.

Bruk: sensur.py --ut <utmappe> [--kode <kodemappe>]

Kjøres i analysecontaineren etter skann.sh. Uten --kode sensureres bare
resultatfilene i utmappa. Med --kode sensureres også koden, IN PLACE. Det skal
bare gjøres på en kopi (den delte VM-en sensurerer jobbkopien).

Hva som sensureres:
  S<n>  Verdier betterleaks eller trivy fant. Erstattes overalt, i alle
        tekstfiler i koden og i alle resultatfiler.
  K<n>  Verdier for nøkler med navn som password, secret, token, key,
        connectionstring o.l. i konfigurasjonsfiler, passord- og
        kontonøkkel-ledd i tilkoblingsstrenger, og passord i URL-er
        (bruker:passord@vert). Ikke bekreftet av en skanner, men sensurert for
        sikkerhets skyld.
  Binære nøkkelfiler (.pfx, .p12, .jks, .keystore) byttes ut med en tekstlinje.

Resultatet står i <utmappe>/sensurert.txt: id, regel eller nøkkelnavn, fil,
linje og lengde. Aldri verdien. Til slutt sjekkes det at ingen av verdiene
finnes igjen; gjør de det, avslutter skriptet med kode 1, og Claude Code skal
ikke startes.
"""
import argparse
import json
import os
import re
import sys

PLASS = "[SENSURERT:{}]"
MAKS_FILSTORRELSE = 20 * 1024 * 1024
# Shorter values are only replaced where they were found. K values (found by
# key name only) can be ordinary words, so in the code they are replaced
# everywhere only when they are long.
MIN_GLOBAL = 8
MIN_GLOBAL_K = 16

NOKKELORD = (
    "password", "passwd", "pwd", "passphrase", "secret", "token", "apikey",
    "api_key", "api-key", "accesskey", "access_key", "privatekey",
    "private_key", "clientsecret", "client_secret", "connectionstring",
    "connection_string", "signingkey", "signing_key", "sas", "credential",
    "credentials", "accountkey", "sharedaccesskey", "subscriptionkey",
    "instrumentationkey", "webhook", "webhookurl",
)
# A key matches when its last part (after . _ - or :) ends with a key word,
# e.g. AzureAd:ClientSecret or DB_PASSWORD.
NOKKEL = re.compile(
    r"(?i)^(?:.*[._:\-])?[a-z0-9]*(?:" + "|".join(re.escape(k) for k in NOKKELORD) + r")s?$"
)

KONFIG_NAVN = re.compile(
    r"(?i)^(appsettings.*\.json|local\.settings\.json|secrets\.json|launchsettings\.json"
    r"|.*\.env|\.env.*|.*\.config|.*\.ya?ml|.*\.properties|.*\.ini|.*\.toml|.*\.conf"
    r"|.*\.tfvars|.*\.json)$"
)
LASEFILER = re.compile(
    r"(?i)^(package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml"
    r"|packages\.lock\.json|composer\.lock|poetry\.lock|uv\.lock|cargo\.lock"
    r"|gemfile\.lock|.*\.deps\.json|project\.assets\.json"
    # package names such as @org/msal-token are keys in package.json
    r"|package\.json|composer\.json)$"
)
BINAERE_NOKLER = re.compile(r"(?i)\.(pfx|p12|jks|keystore)$")

JSON_PAR = re.compile(r'"([^"\\\r\n]{1,200})"(\s*:\s*)"((?:[^"\\\r\n]|\\.)*)"')
LINJE_PAR = re.compile(
    r"^(\s*(?:export\s+)?-?\s*)([\"']?)([A-Za-z0-9_.:\-]{1,200})\2(\s*[:=]\s*)(.*?)(\s*)$"
)
XML_ADD = re.compile(r'(<add\s+key\s*=\s*")([^"]{1,200})("\s+value\s*=\s*")([^"]*)(")', re.I)
LEDD = "|".join(["password", "pwd", "accountkey", "sharedaccesskey", "sharedaccesssignature"])
# Only inside a connection string: the part starts after a semicolon or a quote
# and ends at a semicolon or a quote. A C# parameter named Password with a
# default value must not match.
TILKOBLING = re.compile(r"(?i)(?<=[;\"'])\s*(" + LEDD + r")(\s*=\s*)([^;\"'\s<>]+)(?=\s*[;\"'])")
URL_PASS = re.compile(r"([a-z][a-z0-9+.\-]*://[^/\s:@\"'<>]{1,100}:)([^@\s\"'/<>]{1,200})(@)", re.I)
PEM = re.compile(
    r"(-----BEGIN [A-Z ]*PRIVATE KEY-----)(.*?)(-----END [A-Z ]*PRIVATE KEY-----)", re.S
)

PLASSHOLDERE = {
    "changeme", "change-me", "change_me", "todo", "tbd", "null", "none", "true",
    "false", "secret", "password", "passord", "hemmelig", "example", "eksempel",
    "dummy", "test", "testing", "placeholder", "xxx", "redacted", "undefined",
}


def er_plassholder(v):
    """True for values that are clearly no real credential (empty, a reference
    to env or Key Vault, a template, a boolean or a number)."""
    s = v.strip().strip("\"'")
    if len(s) < 4:
        return True
    low = s.lower()
    if low in PLASSHOLDERE or low.startswith(("your", "din_", "ditt_", "<", "${", "$(", "%", "{{", "@microsoft.keyvault", "[sensurert")):
        return True
    if len(set(s)) == 1:
        return True
    if re.fullmatch(r"[0-9.,:\-]+", s):
        return True
    # Version numbers and ranges (^1.2.3, ~4.0, >=2.0.0, 1.x).
    if re.fullmatch(r"[\^~<>=v* ]*\d+(\.(\d+|x|\*))*([\-+][0-9A-Za-z.\-]+)?", s):
        return True
    return False


class Sensur:
    def __init__(self):
        self.verdier = {}  # value -> id
        self.info = {}  # id -> dict
        self.nS = 0
        self.nK = 0
        self.advarsler = []
        self.trivy_uplassert = []

    def samme_som(self, verdi):
        """The same secret is often found in different cuts by different rules
        (a private key with or without its BEGIN/END lines). One value inside
        another is treated as the same secret, so the report does not count it
        twice or guess that it was replaced."""
        if len(verdi) < 16:
            return None
        for v, i in self.verdier.items():
            if i.startswith("S") and len(v) >= 16 and (verdi in v or v in verdi):
                return i
        # Multi-line values formatted differently still share whole lines.
        for linje in verdi.splitlines():
            i = self.verdier.get(linje.strip())
            if i and i.startswith("S") and len(linje.strip()) >= 16:
                return i
        return None

    def id_for(self, verdi, type_, beskrivelse):
        if verdi in self.verdier:
            i = self.verdier[verdi]
        elif type_ == "S" and self.samme_som(verdi):
            i = self.samme_som(verdi)
            self.verdier[verdi] = i
            self.info[i]["lengde"] = max(self.info[i]["lengde"], len(verdi))
            for linje in verdi.splitlines():
                linje = linje.strip()
                if len(linje) >= 16 and linje not in self.verdier and "-----" not in linje:
                    self.verdier[linje] = i
        else:
            if type_ == "S":
                self.nS += 1
                i = f"S{self.nS}"
            else:
                self.nK += 1
                i = f"K{self.nK}"
            self.verdier[verdi] = i
            self.info[i] = {"lengde": len(verdi), "beskrivelser": set(), "steder": set()}
            # A multi-line value (a private key) can show up one line at a
            # time, e.g. in opengrep.json. Each line gets the same id.
            for linje in verdi.splitlines():
                linje = linje.strip()
                if len(linje) >= 16 and linje not in self.verdier and "-----" not in linje:
                    self.verdier[linje] = i
        self.info[i]["beskrivelser"].add(beskrivelse)
        return i

    def sted(self, i, sted):
        self.info[i]["steder"].add(sted)


def les_tekst(sti):
    """Returns the file as text, or None for binary files. surrogateescape
    keeps bytes that are not UTF-8 unchanged when the file is written back."""
    with open(sti, "rb") as f:
        data = f.read()
    if b"\x00" in data[:8192]:
        return None
    return data.decode("utf-8", errors="surrogateescape")


def skriv_tekst(sti, tekst):
    with open(sti, "wb") as f:
        f.write(tekst.encode("utf-8", errors="surrogateescape"))


def filer(rot):
    for mappe, undermapper, navn in os.walk(rot, followlinks=False):
        undermapper[:] = [d for d in undermapper
                          if d != ".git" and not os.path.islink(os.path.join(mappe, d))]
        for n in navn:
            sti = os.path.join(mappe, n)
            if os.path.islink(sti) or not os.path.isfile(sti):
                continue
            if os.path.getsize(sti) > MAKS_FILSTORRELSE:
                continue
            yield sti


def rel(sti, rot):
    return os.path.relpath(sti, rot).replace("\\", "/")


def linjenr(tekst, pos):
    return tekst.count("\n", 0, pos) + 1


def fra_betterleaks(ut, s):
    sti = os.path.join(ut, "betterleaks.json")
    try:
        funn = json.load(open(sti, encoding="utf-8"))
    except (OSError, ValueError):
        s.advarsler.append("betterleaks.json mangler eller er ugyldig; bare nøkkelnavn og trivy er brukt.")
        return []
    resultat = []
    # Betterleaks also reports a decoded form (base64) of the same value, at
    # the same file, line and rule. That is one secret, not two.
    per_sted = {}
    for f in funn:
        v = f.get("Secret") or ""
        if not v or v.startswith("[SENSURERT"):
            continue
        sted = (f.get("File"), f.get("StartLine"), f.get("RuleID"), f.get("Commit", ""))
        if sted in per_sted and v not in s.verdier:
            s.verdier[v] = per_sted[sted]
        i = s.id_for(v, "S", f"betterleaks {f.get('RuleID', '?')}")
        per_sted.setdefault(sted, i)
        if f.get("Kilde") == "historikk":
            s.sted(i, f"{f.get('File')}:{f.get('StartLine')} (historikk, commit "
                      f"{str(f.get('Commit', ''))[:8]}, {str(f.get('Date', ''))[:10]})")
        else:
            s.sted(i, f"{f.get('File')}:{f.get('StartLine')}")
        resultat.append((f.get("File"), f.get("StartLine"), v))
    return resultat


def fra_trivy(ut, kode, s):
    """Trivy masks the value with asterisks in Match. Lined up with the line
    in the file, the masked span gives the value."""
    sti = os.path.join(ut, "trivy.json")
    try:
        data = json.load(open(sti, encoding="utf-8"))
    except (OSError, ValueError):
        return
    for r in data.get("Results") or []:
        for f in r.get("Secrets") or []:
            fil = r.get("Target") or ""
            nr = f.get("StartLine") or 0
            maske = (f.get("Match") or "").strip()
            linje = None
            if kode and fil:
                p = os.path.join(kode, fil)
                if os.path.isfile(p) and not os.path.islink(p):
                    t = les_tekst(p)
                    if t is not None:
                        linjer = t.split("\n")
                        if 0 < nr <= len(linjer):
                            linje = linjer[nr - 1].rstrip("\r")
            if linje is None:
                # Without the code the value is unknown, but trivy never
                # writes it, so the result files hold nothing to censor.
                continue
            funnet = False
            forste = re.split(r"\*{4,}", maske, maxsplit=1)[0]
            start = linje.find(forste) if forste else -1
            if start >= 0:
                for mm in re.finditer(r"\*{4,}", maske):
                    v = linje[start + mm.start():start + mm.end()]
                    if v and "*" not in v:
                        i = s.id_for(v, "S", f"trivy {f.get('RuleID', '?')}")
                        s.sted(i, f"{fil}:{nr}")
                        funnet = True
            if not funnet:
                # Checked again after the code is censored: often another
                # rule has already covered the line (a private key spans lines).
                s.trivy_uplassert.append((fil, nr, f.get("RuleID", "?")))


def nokkelverdier(tekst, navn, sti_rel, s):
    """Finds values to censor by key name and pattern. Returns (start, end, id)."""
    treff = []
    konfig = KONFIG_NAVN.match(navn) and not LASEFILER.match(navn)

    def legg_til(start, slutt, verdi, beskrivelse):
        if er_plassholder(verdi):
            return
        i = s.id_for(verdi, "K", beskrivelse)
        s.sted(i, f"{sti_rel}:{linjenr(tekst, start)}")
        treff.append((start, slutt, i))

    if konfig:
        for m in JSON_PAR.finditer(tekst):
            if NOKKEL.match(m.group(1)):
                legg_til(m.start(3), m.end(3), m.group(3), f'nøkkel "{m.group(1)}"')
        for m in XML_ADD.finditer(tekst):
            if NOKKEL.match(m.group(2)):
                legg_til(m.start(4), m.end(4), m.group(4), f'nøkkel "{m.group(2)}"')
        if not navn.lower().endswith(".json"):
            pos = 0
            for linje in tekst.split("\n"):
                m = LINJE_PAR.match(linje.rstrip("\r"))
                if m and NOKKEL.match(m.group(3)):
                    v = m.group(5)
                    a = pos + m.start(5)
                    q = v[:1]
                    if q and q in "\"'" and len(v) >= 2 and v.endswith(q):
                        v, a = v[1:-1], a + 1
                    legg_til(a, a + len(v), v, f'nøkkel "{m.group(3)}"')
                pos += len(linje) + 1
    for m in TILKOBLING.finditer(tekst):
        legg_til(m.start(3), m.end(3), m.group(3), f"{m.group(1)}-ledd i tilkoblingsstreng")
    for m in URL_PASS.finditer(tekst):
        legg_til(m.start(2), m.end(2), m.group(2), "passord i URL")
    return treff


def erstatt_spenn(tekst, spenn):
    """Replaces (start, end, id) spans, last first, skipping overlaps."""
    spenn = sorted(set(spenn), key=lambda x: (x[0], -x[1]))
    filtrert = []
    slutt = -1
    for a, b, i in spenn:
        if a >= slutt:
            filtrert.append((a, b, i))
            slutt = b
    for a, b, i in reversed(filtrert):
        tekst = tekst[:a] + PLASS.format(i) + tekst[b:]
    return tekst


def global_i_kode(v, i):
    return len(v) >= (MIN_GLOBAL_K if i.startswith("K") else MIN_GLOBAL)


def erstatt_globalt(tekst, s, alle=False):
    """alle=True is for the result files, where every scanner value and every
    K value of six characters or more is replaced."""
    for v, i in sorted(s.verdier.items(), key=lambda x: -len(x[0])):
        bytt = (i.startswith("S") or len(v) >= 6) if alle else global_i_kode(v, i)
        if bytt and v in tekst:
            tekst = tekst.replace(v, PLASS.format(i))
    return tekst


def sensurer_kode(kode, funn_bl, s):
    endret = 0
    bl_per_fil = {}
    for fil, nr, v in funn_bl:
        if fil:
            bl_per_fil.setdefault(re.sub(r"^(\./)+", "", fil), []).append((nr, v))

    for sti in filer(kode):
        r = rel(sti, kode)
        navn = os.path.basename(sti)
        if BINAERE_NOKLER.search(navn):
            storrelse = os.path.getsize(sti)
            i = s.id_for(f"binærfil:{r}", "S", "binær nøkkelfil")
            s.sted(i, r)
            skriv_tekst(sti, f"{PLASS.format(i)} binær nøkkelfil, {storrelse} byte, byttet ut før gjennomgangen\n")
            endret += 1
            continue
        tekst = les_tekst(sti)
        if tekst is None:
            continue
        ny = tekst
        # PEM private keys: the whole body, also if no scanner flagged it.
        for m in list(PEM.finditer(ny)):
            if "[SENSURERT" not in m.group(2):
                i = s.id_for(m.group(2), "S", "privat nøkkel (PEM)")
                s.sted(i, f"{r}:{linjenr(ny, m.start())}")
        # Keep the line breaks, so line numbers from the scanners still fit.
        ny = PEM.sub(lambda m: m.group(1) + "\n" + PLASS.format(s.verdier[m.group(2)]) + "\n" + m.group(3)
                     if m.group(2) in s.verdier else m.group(0), ny)
        # Scanner values: always at the reported line, also short ones.
        if r in bl_per_fil:
            linjer = ny.split("\n")
            for nr, v in bl_per_fil[r]:
                if isinstance(nr, int) and 0 < nr <= len(linjer) and v in linjer[nr - 1]:
                    linjer[nr - 1] = linjer[nr - 1].replace(v, PLASS.format(s.verdier[v]))
            ny = "\n".join(linjer)
        ny = erstatt_spenn(ny, nokkelverdier(ny, navn, r, s))
        ny = erstatt_globalt(ny, s)
        if ny != tekst:
            skriv_tekst(sti, ny)
            endret += 1
    return endret


def sensurer_json(objekt, s):
    if isinstance(objekt, dict):
        return {k: sensurer_json(v, s) for k, v in objekt.items()}
    if isinstance(objekt, list):
        return [sensurer_json(v, s) for v in objekt]
    if isinstance(objekt, str):
        if objekt in s.verdier:
            return PLASS.format(s.verdier[objekt])
        return erstatt_globalt(objekt, s, alle=True)
    return objekt


def sensurer_ut(ut, s):
    for navn in sorted(os.listdir(ut)):
        sti = os.path.join(ut, navn)
        if not os.path.isfile(sti) or os.path.islink(sti) or navn == "sensurert.txt":
            continue
        if navn.endswith(".json"):
            try:
                data = json.load(open(sti, encoding="utf-8"))
            except ValueError:
                data = None
            if data is not None:
                with open(sti, "w", encoding="utf-8") as f:
                    json.dump(sensurer_json(data, s), f, ensure_ascii=False)
                continue
        tekst = les_tekst(sti)
        if tekst is not None:
            ny = erstatt_globalt(tekst, s, alle=True)
            if ny != tekst:
                skriv_tekst(sti, ny)


def kontroll(ut, kode, s):
    """Every censored value must be gone: all of them from the result files,
    and in the code those that are replaced everywhere."""
    rest = []
    ekte = [(v, i) for v, i in s.verdier.items() if not v.startswith("binærfil:")]
    for rot, sjekk in ((ut, [v for v, i in ekte if len(v) >= 6]),
                       (kode, [v for v, i in ekte if global_i_kode(v, i)])):
        if not rot:
            continue
        for sti in filer(rot):
            if os.path.basename(sti) == "sensurert.txt":
                continue
            tekst = les_tekst(sti)
            if tekst is None:
                continue
            for v in sjekk:
                if v in tekst:
                    rest.append(f"{s.verdier[v]} i {rel(sti, rot)}")
    return rest


def skriv_rapport(ut, s, kode_sensurert, endret):
    linjer = [
        "Sensurerte verdier",
        "",
        "Verdiene under er erstattet med [SENSURERT:<id>] "
        + ("i koden og i alle resultatfilene" if kode_sensurert else "i resultatfilene (ikke i koden)")
        + " før gjennomgangen.",
        "Selve verdiene står ikke noe sted. Lengden er tatt med som hjelp til å skille",
        "en ekte nøkkel fra en kort testverdi.",
        "",
        "S = funnet av en skanner (betterleaks eller trivy), eller en privat nøkkel.",
        "    Behandles som en ekte hemmelighet: må rulleres.",
        "K = sensurert etter nøkkelnavn eller mønster (passord i tilkoblingsstreng",
        "    eller URL), ikke bekreftet av en skanner. Vurder ut fra nøkkelnavn, fil",
        "    og lengde.",
        "",
    ]
    if not s.info:
        linjer.append("Ingen verdier ble sensurert.")
    for i in sorted(s.info, key=lambda x: (x[0], int(x[1:]))):
        d = s.info[i]
        binaer = any(b.startswith("binær") for b in d["beskrivelser"])
        lengde = "" if binaer else f", lengde {d['lengde']}"
        linjer.append(f"{i}  {'; '.join(sorted(d['beskrivelser']))}{lengde}")
        for st in sorted(d["steder"]):
            linjer.append(f"      {st}")
    if s.advarsler:
        linjer += ["", "Advarsler:"] + [f"  {a}" for a in s.advarsler]
    if kode_sensurert:
        linjer += ["", f"Filer i koden som ble endret: {endret}"]
    with open(os.path.join(ut, "sensurert.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(linjer) + "\n")

    sammendrag = os.path.join(ut, "skann-sammendrag.txt")
    if os.path.isfile(sammendrag):
        hvor = "koden og resultatfilene" if kode_sensurert else "resultatfilene (ikke koden)"
        with open(sammendrag, "a", encoding="utf-8") as f:
            f.write(f"\nSensurering ({hvor})\n  {s.nS} verdier funnet av skanner (S), "
                    f"{s.nK} etter nøkkelnavn (K). Se sensurert.txt.\n")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--ut", required=True)
    p.add_argument("--kode")
    a = p.parse_args()

    s = Sensur()
    funn_bl = fra_betterleaks(a.ut, s)
    fra_trivy(a.ut, a.kode, s)
    endret = 0
    if a.kode:
        endret = sensurer_kode(a.kode, funn_bl, s)
    for fil, nr, regel in s.trivy_uplassert:
        linje = ""
        t = les_tekst(os.path.join(a.kode, fil)) if a.kode and os.path.isfile(os.path.join(a.kode, fil)) else None
        if t is not None and 0 < nr <= len(t.split("\n")):
            linje = t.split("\n")[nr - 1]
        if "[SENSURERT" not in linje:
            s.advarsler.append(
                f"trivy fant {regel} i {fil}:{nr}, men verdien kunne ikke plasseres og linja er ikke "
                "sensurert av andre regler. Sjekk den manuelt.")
    sensurer_ut(a.ut, s)
    skriv_rapport(a.ut, s, bool(a.kode), endret)

    rest = kontroll(a.ut, a.kode, s)
    if rest:
        print("FEIL: sensurerte verdier finnes fortsatt:", file=sys.stderr)
        for r in rest[:20]:
            print(f"  {r}", file=sys.stderr)
        sys.exit(1)

    print(f"Sensurering: {s.nS} verdier fra skanner (S), {s.nK} etter nøkkelnavn (K), "
          f"{endret} filer i koden endret.")


if __name__ == "__main__":
    main()
