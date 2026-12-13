#!/usr/bin/env python3
import os
import signal
import subprocess
import sys
import time

import numpy as np
import sherpa_onnx

model = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/.var/models/sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11")
provider = sys.argv[2] if len(sys.argv) > 2 else "openvino"

start = time.monotonic()


def log(msg):
    print(f"[{time.monotonic() - start:5.1f}s] {msg}", file=sys.stderr, flush=True)


recognizer = sherpa_onnx.OnlineRecognizer.from_transducer(
    tokens=os.path.join(model, "tokens.txt"),
    encoder=os.path.join(model, "encoder.int8.onnx"),
    decoder=os.path.join(model, "decoder.int8.onnx"),
    joiner=os.path.join(model, "joiner.int8.onnx"),
    provider=provider,
)
log(f"loaded {model} on {provider}")

rec = subprocess.Popen(["pw-record", "--raw", "--rate", "16000", "--channels", "1", "--format", "f32", "-"], stdout=subprocess.PIPE)
signal.signal(signal.SIGINT, signal.SIG_IGN)
log("recording, ^C to stop")

stream = recognizer.create_stream()
shown = ""


def decode():
    global shown
    while recognizer.is_ready(stream):
        recognizer.decode_stream(stream)
    text = recognizer.get_result_all(stream).text
    print(text[len(shown):] if text.startswith(shown) else "\n" + text, end="", file=sys.stderr, flush=True)
    shown = text


for block in iter(lambda: rec.stdout.read(6400), b""):
    stream.accept_waveform(16000, np.frombuffer(block, dtype=np.float32))
    decode()

stream.accept_waveform(16000, np.zeros(16000, dtype=np.float32))
stream.input_finished()
decode()
print(file=sys.stderr)
log("transcription ended")
text = shown.strip()
print(text)
subprocess.run(["wl-copy", "--", text])
