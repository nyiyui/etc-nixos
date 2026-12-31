#!/nix/store/bcmxp0ig7a40ia2c7xa21w0djmn21r0d-python3-3.14.10-env/bin/python3.14
import html
import os
import signal
import subprocess
import sys
import threading
import time

import numpy as np
import openvino_genai as ov_genai

model = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/.var/models/whisper-large-v3-turbo-int8-ov")
device = sys.argv[2] if len(sys.argv) > 2 else "NPU"
notify = "/nix/store/ambbz0yazw6nlw24kw244vkd0dmm1kcy-libnotify-0.8.9/bin/notify-send"

rec = subprocess.Popen(["pw-record", "-P", "{ stream.capture.sink = true }", "--raw", "--rate", "16000", "--channels", "1", "--format", "f32", "-"], stdout=subprocess.PIPE)
signal.signal(signal.SIGINT, signal.SIG_IGN)
nid = subprocess.run([notify, "-p", "-a", "caption", "-t", "0", "Captions", "Loading…"], capture_output=True, text=True).stdout.strip()


def show(body, *args):
    subprocess.run([notify, "-r", nid, "-a", "caption", *args, "Captions", html.escape(body[-150:] or "…")])


buf = bytearray()
lock = threading.Lock()


def read():
    for block in iter(lambda: rec.stdout.read(3200), b""):
        with lock:
            buf.extend(block)


threading.Thread(target=read, daemon=True).start()
pipe = ov_genai.WhisperPipeline(model, device, CACHE_DIR=os.path.join(model, ".cache-" + device.lower()))
show("")

done = ""
shown = ""
while rec.poll() is None:
    with lock:
        audio = np.frombuffer(bytes(buf), dtype=np.float32)
    if len(audio) < 16000:
        time.sleep(0.2)
        continue
    if np.sqrt(np.mean(audio**2)) < 0.005:
        with lock:
            del buf[: audio.nbytes]
        continue
    current = pipe.generate(audio.tolist()).texts[0].strip()
    if len(audio) > 25 * 16000 or np.sqrt(np.mean(audio[-8000:] ** 2)) < 0.005:
        done = (done + " " + current).strip()[-150:]
        current = ""
        with lock:
            del buf[: audio.nbytes]
    text = (done + " " + current).strip()
    if text != shown:
        show(text)
        shown = text

show(shown, "-t", "3000")
