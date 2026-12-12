import argparse
import os
import re
import sys

import openvino_genai as ov_genai
from beancount import loader
from beancount.core import data

parser = argparse.ArgumentParser(description="Fill in the missing side of single-posting beancount transactions using an LLM.")
parser.add_argument("ledger", help="beancount file to fill in place")
parser.add_argument("-m", "--model", default="~/.var/models/qwen3-8b", help="OpenVINO model directory (default: %(default)s)")
parser.add_argument("-d", "--device", default="NPU", help="OpenVINO device (default: %(default)s)")
args = parser.parse_args()

path = os.path.abspath(args.ledger)
model = os.path.expanduser(args.model)
device = args.device

entries, _, _ = loader.load_file(path)
closed = {e.account for e in entries if isinstance(e, data.Close)}
accounts = [e.account for e in entries if isinstance(e, data.Open) and e.account not in closed]
txns = [e for e in entries if isinstance(e, data.Transaction)]
examples = [t for t in txns if len(t.postings) == 2]
todo = [t for t in txns if len(t.postings) == 1 and t.meta["filename"] == path]


def show(t):
    p = t.postings[0]
    return f'{t.date} {t.flag} "{t.payee or ""}" "{t.narration}"\n  {p.account}  {p.units}'


def words(t):
    return set(re.findall(r"\w+", show(t).lower()))


print(f"{len(todo)} transactions to fill, {len(examples)} examples, {len(accounts)} accounts", file=sys.stderr)
if not todo:
    sys.exit()

with open(path) as f:
    lines = f.read().splitlines()

config = {"CACHE_DIR": os.path.join(model, ".cache-" + device.lower())}
if device == "NPU":
    config["MAX_PROMPT_LEN"] = 4096

print(f"loading {model} on {device}...", file=sys.stderr)
pipe = ov_genai.LLMPipeline(model, device, **config)
gen = pipe.get_generation_config()
gen.max_new_tokens = 64

system = (
    "You classify beancount transactions. Each transaction has one posting; "
    "reply with only the account for the balancing posting, chosen from the list. No other text."
)

for t in sorted(todo, key=lambda t: t.meta["lineno"], reverse=True):
    own = t.postings[0].account
    candidates = [a for a in accounts if a != own]
    w = words(t)
    near = sorted(examples, key=lambda e: len(w & words(e)), reverse=True)[:15]
    shots = "\n\n".join(show(e) + "\n=> " + e.postings[1].account for e in reversed(near))
    prompt = (
        "Accounts:\n" + "\n".join(candidates)
        + "\n\nExamples:\n\n" + shots
        + "\n\nClassify:\n\n" + show(t) + "\n=> /no_think"
    )
    history = ov_genai.ChatHistory()
    history.append({"role": "system", "content": system})
    history.append({"role": "user", "content": prompt})
    reply = re.sub(r"<think>.*?</think>", "", str(pipe.generate(history, gen)), flags=re.S).strip()
    if reply not in candidates:
        print(f"skip line {t.meta['lineno']}: {reply!r}", file=sys.stderr)
        continue
    posting = t.postings[0].meta["lineno"] - 1
    end = posting + 1
    while end < len(lines) and lines[end][:1] in (" ", "\t") and lines[end].strip():
        end += 1
    indent = lines[posting][: len(lines[posting]) - len(lines[posting].lstrip())]
    lines.insert(end, indent + reply)
    print(f"line {t.meta['lineno']}: {reply}", file=sys.stderr)
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
