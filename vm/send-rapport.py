#!/usr/bin/env python3
"""send-rapport.py — sender en ferdig gjennomgang på e-post.

Bruk:  send-rapport.py --til <adresse> --emne <emne> --tekst <fil> [--vedlegg <fil> ...]

SMTP-innstillingene leses fra /etc/vfk-analyse/vfk-analyse.conf. Rapporten
sendes bare til den som kjorte jobben: den kan inneholde hemmeligheter fra
koden, og den gjelder en app som ikke er godkjent.
"""

import argparse
import mimetypes
import smtplib
import ssl
import sys
from email.message import EmailMessage
from pathlib import Path

CONF = Path("/etc/vfk-analyse/vfk-analyse.conf")


def les_conf():
    conf = {}
    for linje in CONF.read_text(encoding="utf-8").splitlines():
        linje = linje.strip()
        if not linje or linje.startswith("#") or "=" not in linje:
            continue
        nokkel, verdi = linje.split("=", 1)
        conf[nokkel.strip()] = verdi.strip().strip('"')
    return conf


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--til", required=True)
    p.add_argument("--emne", required=True)
    p.add_argument("--tekst", required=True, type=Path)
    p.add_argument("--vedlegg", action="append", default=[], type=Path)
    a = p.parse_args()

    conf = les_conf()
    msg = EmailMessage()
    msg["From"] = conf["SMTP_FRA"]
    msg["To"] = a.til
    msg["Subject"] = a.emne
    msg.set_content(a.tekst.read_text(encoding="utf-8"))

    for f in a.vedlegg:
        if not f.is_file():
            continue
        type_, _ = mimetypes.guess_type(f.name)
        # Tekstvedlegg (.md, .txt) sendes som binaere. Ellers viser Outlook og
        # mobilklienter dem inline, under selve e-postteksten.
        if not type_ or type_.startswith("text/"):
            type_ = "application/octet-stream"
        hoved, under = type_.split("/", 1)
        msg.add_attachment(f.read_bytes(), maintype=hoved, subtype=under, filename=f.name)

    port = int(conf.get("SMTP_PORT", "25"))
    with smtplib.SMTP(conf["SMTP_SERVER"], port, timeout=60) as s:
        if conf.get("SMTP_STARTTLS", "ja") == "ja":
            s.starttls(context=ssl.create_default_context())
        if conf.get("SMTP_BRUKER"):
            s.login(conf["SMTP_BRUKER"], conf["SMTP_PASSORD"])
        s.send_message(msg)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # skal gi en lesbar linje i jobbloggen, ikke en stacktrace
        print(f"FEIL: e-post ble ikke sendt: {e}", file=sys.stderr)
        sys.exit(1)
