#!/usr/bin/env python3
"""Sends one test message by SMTP.

  --kind clean      a plain message
  --kind spam       the same with the GTUBE line, which SpamAssassin always
                    scores as spam
  --kind virus      the EICAR test file attached, which every virus scanner
                    reports
  --kind zip-virus  the EICAR test file in a ZIP archive
  --kind rar-virus  the same in a RAR archive (needs the "rar" program)
  --kind 7z-virus   the same in a 7z archive (needs 7zz, 7z or 7za)

Exit status: 0 sent and accepted, 1 not accepted, 3 the archive could not be
made because its program is not installed.
"""
import argparse
import io
import os
import shutil
import smtplib
import subprocess
import sys
import tempfile
import zipfile
from email.message import EmailMessage

GTUBE = "XJS*C4JDBQADN1.NSBN3*2IDNEN*" + "GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X"
EICAR = "X5O!P%@AP[4\\PZX54(P^)7CC)7}$" + "EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"


def packed(programs, arguments, suffix):
    """The EICAR file in an archive made by the first of PROGRAMS that is
    installed, or None."""
    program = next((p for p in programs if shutil.which(p)), None)
    if program is None:
        return None
    with tempfile.TemporaryDirectory() as folder:
        with open(os.path.join(folder, "eicar.com"), "w") as handle:
            handle.write(EICAR)
        archive = "test" + suffix
        subprocess.run([program] + arguments + [archive, "eicar.com"], cwd=folder, check=True,
                       stdout=subprocess.DEVNULL)
        with open(os.path.join(folder, archive), "rb") as handle:
            return handle.read()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=25)
    parser.add_argument("--from", dest="sender", default="sender@example.net")
    parser.add_argument("--to", required=True)
    parser.add_argument("--kind", default="clean",
                        choices=("clean", "spam", "virus", "zip-virus", "rar-virus", "7z-virus"))
    parser.add_argument("--subject", default="Maia test")
    args = parser.parse_args()

    message = EmailMessage()
    message["From"] = args.sender
    message["To"] = args.to
    message["Subject"] = args.subject
    body = "This is a test message for Maia Mailguard.\n"
    if args.kind == "spam":
        body += "\n" + GTUBE + "\n"
    message.set_content(body)

    attachment = None
    if args.kind == "virus":
        attachment = ("eicar.com", EICAR.encode("ascii"))
    elif args.kind == "zip-virus":
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("eicar.com", EICAR)
        attachment = ("test.zip", buffer.getvalue())
    elif args.kind == "rar-virus":
        attachment = ("test.rar", packed(["rar"], ["a", "-inul"], ".rar"))
    elif args.kind == "7z-virus":
        attachment = ("test.7z", packed(["7zz", "7z", "7za"], ["a", "-bso0", "-bsp0"], ".7z"))
    if attachment is not None:
        name, data = attachment
        if data is None:
            print(f"no program to make {name}", file=sys.stderr)
            return 3
        message.add_attachment(data, maintype="application", subtype="octet-stream", filename=name)

    try:
        with smtplib.SMTP(args.host, args.port, timeout=120) as smtp:
            refused = smtp.send_message(message)
    except (smtplib.SMTPException, OSError) as problem:
        print(f"not accepted: {problem}", file=sys.stderr)
        return 1
    if refused:
        print(f"not accepted: {refused}", file=sys.stderr)
        return 1
    return 0


sys.exit(main())
