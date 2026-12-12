#!/usr/bin/env python3
import argparse
import os
import re
import sys
from datetime import date, timedelta

import openvino_genai as ov_genai

parser = argparse.ArgumentParser()
parser.add_argument("sent", nargs="?", type=date.fromisoformat, default=date.today(), help="date the email was sent, YYYY-MM-DD")
parser.add_argument("--model", default="~/.var/models/qwen3-8b")
parser.add_argument("--device", default="NPU")
args = parser.parse_args()
model = os.path.expanduser(args.model)
device = args.device

# 6000 chars is ~1500-3000 tokens, well under the NPU's 4096-token MAX_PROMPT_LEN with the system prompt.
body = re.sub(r"\s+", " ", sys.stdin.read()).strip()[:6000]

monday = args.sent - timedelta(days=args.sent.weekday())
weeks = {-1: "last week", 0: "this week", 1: "next week", 2: "the week after"}
calendar = "\n".join(
    f"{label}: " + ", ".join(f"{d:%a %Y-%m-%d}" for d in (monday + timedelta(weeks=w, days=i) for i in range(7)))
    for w, label in weeks.items()
)

SYSTEM = f"""This email was sent on {args.sent:%A %Y-%m-%d}. Resolve relative dates like "this Wednesday" with this calendar (weeks start on Monday):
{calendar}

You read an email and decide the date after which it is no longer relevant and can be archived.
- A daily digest or newsletter for a day: that day.
- An announcement for a weekly event or a week's schedule: the Sunday ending that week.
- An event, appointment or deadline: the day it happens.
- Anything else, or when no date is obviously correct (personal mail, receipts, account notices, ongoing discussions): NONE.
Reply with only the date as YYYY-MM-DD, or NONE."""

config = {"CACHE_DIR": os.path.join(model, ".cache-" + device.lower())}
if device == "NPU":
    config["MAX_PROMPT_LEN"] = 4096

print(f"loading {model} on {device}...", file=sys.stderr)
pipe = ov_genai.LLMPipeline(model, device, **config)


def propose(thinking):
    gen = pipe.get_generation_config()
    gen.max_new_tokens = 4096 if thinking else 32
    history = ov_genai.ChatHistory()
    history.append({"role": "system", "content": SYSTEM})
    history.append({"role": "user", "content": body if thinking else f"{body}\n\n/no_think"})
    raw = str(pipe.generate(history, gen))
    print(f"[{label(thinking)}] model said {raw!r}", file=sys.stderr)
    match = re.search(r"\d{4}-\d{2}-\d{2}", raw.rpartition("</think>")[2])
    try:
        return date.fromisoformat(match[0]) if match else None
    except ValueError:
        return None


def label(thinking):
    return "thinking" if thinking else "no thinking"


def confirm(thinking, proposed):
    with open("/dev/tty") as tty_in, open("/dev/tty", "w") as tty:
        while True:
            if proposed:
                tty.write(f"[{label(thinking)}] archive after {proposed}? [Enter = yes, n = no date, or type a date] ")
            else:
                tty.write(f"[{label(thinking)}] no date proposed. [Enter = no date, or type a date] ")
            tty.flush()
            answer = tty_in.readline().strip()
            if not answer:
                return proposed
            if answer.lower() == "n":
                return None
            try:
                return date.fromisoformat(answer)
            except ValueError:
                tty.write(f"not a YYYY-MM-DD date: {answer}\n")


for thinking in (False, True):
    chosen = confirm(thinking, propose(thinking))
    print(chosen or "")
