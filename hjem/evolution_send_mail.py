import subprocess
import sys
import tempfile
from urllib.parse import quote

if sys.stdin.isatty():
    with tempfile.NamedTemporaryFile(suffix=".txt") as f:
        subprocess.run(["hx", f.name], check=True)
        with open(f.name) as edited:
            body = edited.read()
else:
    body = sys.stdin.read()

if not body.strip():
    sys.exit("empty message, not opening composer")

subprocess.Popen(["evolution", f"mailto:?body={quote(body)}"], start_new_session=True)
