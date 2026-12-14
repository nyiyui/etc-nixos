#!/usr/bin/env python3
import os
import signal
import subprocess
import sys
import tempfile
import threading
import time

import numpy as np
import openvino_genai as ov_genai

model = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/.var/models/whisper-large-v3-turbo-int8-ov")
device = sys.argv[2] if len(sys.argv) > 2 else "NPU"

start = time.monotonic()


def log(msg):
    print(f"[{time.monotonic() - start:5.1f}s] {msg}", file=sys.stderr, flush=True)


with tempfile.NamedTemporaryFile() as f:
    rec = subprocess.Popen(["pw-record", "--raw", "--rate", "16000", "--channels", "1", "--format", "f32", f.name])
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    notif = subprocess.Popen(["notify-send", "-p", "-a", "dictate", "-A", "default=Stop", "Transcribing…"], stdout=subprocess.PIPE, text=True)
    nid = notif.stdout.readline().strip()
    threading.Thread(target=lambda: (notif.wait(), rec.send_signal(signal.SIGINT)), daemon=True).start()
    log("recording, ^C or click the notification to stop")
    pipe = ov_genai.WhisperPipeline(model, device, CACHE_DIR=os.path.join(model, ".cache-" + device.lower()))
    log(f"loaded {model} on {device}")
    rec.wait()
    notif.terminate()
    log("recording ended")
    audio = np.fromfile(f.name, dtype=np.float32)

text = pipe.generate(audio.tolist(), streamer=lambda t: print(t, end="", file=sys.stderr, flush=True)).texts[0].strip()
print(file=sys.stderr)
log("transcription ended")
print(text)
subprocess.run(["systemd-run", "--user", "--collect", "--quiet", "wl-copy", "--foreground", "--", text])
subprocess.run(["notify-send", "-r", nid, "-a", "dictate", "-t", "5000", "Copied", text])
