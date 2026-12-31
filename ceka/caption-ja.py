#!/nix/store/bcmxp0ig7a40ia2c7xa21w0djmn21r0d-python3-3.14.10-env/bin/python3.14
import html
import os
import re
import signal
import subprocess
import sys

import numpy as np
import openvino as ov

model = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/.var/models/nemotron-3.5-asr-streaming-japanese-v0_1")
device = sys.argv[2] if len(sys.argv) > 2 else "NPU"
notify = "/nix/store/ambbz0yazw6nlw24kw244vkd0dmm1kcy-libnotify-0.8.9/bin/notify-send"

rec = subprocess.Popen(["pw-record", "-P", "{ stream.capture.sink = true }", "--raw", "--rate", "16000", "--channels", "1", "--format", "f32", "-"], stdout=subprocess.PIPE)
signal.signal(signal.SIGINT, signal.SIG_IGN)
nid = subprocess.run([notify, "-p", "-a", "caption", "-t", "0", "字幕", "Loading…"], capture_output=True, text=True).stdout.strip()


def show(body, *args):
    subprocess.run([notify, "-r", nid, "-a", "caption", *args, "字幕", html.escape(body[-150:] or "…")])


core = ov.Core()


def load(name, shapes, dev):
    m = core.read_model(os.path.join(model, name))
    m.reshape(shapes)
    return core.compile_model(m, dev, {"CACHE_DIR": os.path.join(model, ".cache-" + dev.lower())}).create_infer_request()


encoder = load("encoder.q8.onnx", {"audio_signal": [1, 128, 41], "length": [1], "cache_last_channel": [1, 24, 56, 1024], "cache_last_time": [1, 24, 1024, 8], "cache_last_channel_len": [1]}, device)
decoder = load("decoder.onnx", {"targets": [1, 1], "target_length": [1], "states.1": [2, 1, 640], "onnx::Slice_3": [2, 1, 640]}, "CPU")
joiner = load("joiner.onnx", {"encoder_outputs": [1, 1024, 1], "decoder_outputs": [1, 640, 1]}, "CPU")
enc_out = {o.any_name: o for o in encoder.model_outputs}
dec_out_ports = {o.any_name: o for o in decoder.model_outputs}

symbols = {}
with open(os.path.join(model, "tokens.txt")) as f:
    for line in f:
        sym, i = line.rstrip("\n").rsplit(" ", 1)
        symbols[int(i)] = "" if re.fullmatch(r"<.*>", sym) else sym
        if sym == "<blk>":
            blank = int(i)


def hz_to_mel(f):
    return np.where(f < 1000, 3 * f / 200, 15 + np.log(np.maximum(f, 1e-10) / 1000) / (np.log(6.4) / 27))


def mel_to_hz(m):
    return np.where(m < 15, 200 * m / 3, 1000 * np.exp((np.log(6.4) / 27) * (m - 15)))


mel_f = mel_to_hz(np.linspace(hz_to_mel(0), hz_to_mel(8000), 130))
ramps = mel_f[:, None] - np.linspace(0, 8000, 257)[None, :]
fdiff = np.diff(mel_f)
mel_banks = (np.maximum(0, np.minimum(-ramps[:-2] / fdiff[:-1, None], ramps[2:] / fdiff[1:, None])) * (2 / (mel_f[2:] - mel_f[:-2]))[:, None]).astype(np.float32)
window = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(400) / 400)).astype(np.float32)


def fbank(frames):
    frames = frames - 0.97 * np.concatenate([frames[:, :1], frames[:, :-1]], axis=1)
    power = np.abs(np.fft.rfft(frames * window, 512)) ** 2
    return np.log(power @ mel_banks.T + 2.0**-24).astype(np.float32)


def reset():
    global cache, tokens, trailing, frames_decoded, lstm, dec_out
    cache = [np.zeros([1, 24, 56, 1024], np.float32), np.zeros([1, 24, 1024, 8], np.float32), np.zeros([1], np.int64)]
    tokens, trailing, frames_decoded = [], 0, 0
    lstm = [np.zeros([2, 1, 640], np.float32), np.zeros([2, 1, 640], np.float32)]
    dec_out = run_decoder(blank)


def run_decoder(token):
    global lstm
    r = decoder.infer([np.array([[token]], np.int32), np.array([1], np.int32), *lstm])
    lstm = [r[dec_out_ports["states"]], r[dec_out_ports["162"]]]
    return r[dec_out_ports["outputs"]]


def decode(chunk):
    global cache, dec_out, trailing, frames_decoded
    r = encoder.infer([chunk.T[None], np.array([41], np.int64), *cache])
    cache = [r[enc_out["cache_last_channel_next"]], r[enc_out["cache_last_time_next"]], r[enc_out["cache_last_channel_next_len"]]]
    enc = r[enc_out["outputs"]]
    for t in range(enc.shape[2]):
        for _ in range(10):
            y = int(np.argmax(joiner.infer([enc[:, :, t : t + 1], dec_out])[joiner.model_outputs[0]]))
            if y == blank:
                trailing += 1
                break
            tokens.append(y)
            trailing = 0
            dec_out = run_decoder(y)
    frames_decoded += 32


reset()
show("")

samples = None
feats = np.zeros([0, 128], np.float32)
done = ""
shown = ""
for block in iter(lambda: rec.stdout.read(6400), b""):
    x = np.frombuffer(block, dtype=np.float32)
    samples = np.concatenate([x[:120][::-1], x]) if samples is None else np.concatenate([samples, x])
    n = max(0, (len(samples) - 400) // 160 + 1)
    if n:
        feats = np.concatenate([feats, fbank(samples[np.arange(400) + 160 * np.arange(n)[:, None]])])
        samples = samples[n * 160 :]
    while len(feats) > 41:
        decode(feats[:41])
        feats = feats[32:]
        current = "".join(symbols[t] for t in tokens).replace("▁", " ").strip()
        if (tokens and trailing * 8 >= 120) or trailing * 8 >= 240 or frames_decoded >= 2000:
            done = (done + current)[-150:]
            current = ""
            reset()
        text = done + current
        if text != shown:
            show(text)
            shown = text

show(shown, "-t", "3000")
