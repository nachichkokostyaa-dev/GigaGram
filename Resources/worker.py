"""Local GigaAM stream; stdout contains JSON events only."""
import argparse
import contextlib
import gc
import json
import os
import pathlib
import sys
import time
import traceback

PROTOCOL = sys.stdout

def emit(event, **data):
    print(json.dumps({"event": event, **data}, ensure_ascii=False), file=PROTOCOL, flush=True)

def setup_paths():
    root = pathlib.Path.home() / "Library/Application Support/GigaDictaphone"
    return root, root / "models", root / "onnx-320"

def load_runner(prepare=False):
    import torch
    import gigaam
    torch.set_num_threads(4)
    torch.set_num_interop_threads(1)
    root, models, onnx = setup_paths()
    models.mkdir(parents=True, exist_ok=True)
    pointer = onnx / "prefix.txt"
    if prepare:
        onnx.mkdir(parents=True, exist_ok=True)
        emit("status", message="Загрузка официальной модели GigaAM v4")
        stream = gigaam.load_model("v4_rnnt", streaming=True, future_context_ms=320,
                                  device="cpu", download_root=str(models))
        try:
            emit("status", message="Подготовка ONNX для Apple Silicon")
            prefix = stream.to_onnx(str(onnx))
            stream = None
            gc.collect()
            from gigaam.onnx_utils import OnnxGigaAMStreaming, load_onnx
            sessions, config = load_onnx(str(onnx), prefix, provider="CPUExecutionProvider", num_threads=4)
            runner = OnnxGigaAMStreaming(config, sessions)
            pointer.write_text(prefix, encoding="utf-8")
            return runner, "ONNX"
        except Exception:
            traceback.print_exc(file=sys.stderr)
            # Installation remains useful with the official torch CPU backend.
            pointer.unlink(missing_ok=True)
            if stream is None:
                stream = gigaam.load_model("v4_rnnt", streaming=True, future_context_ms=320,
                                           device="cpu", download_root=str(models))
            return stream, "PyTorch CPU"
    if not (root / "model-ready.txt").exists():
        raise RuntimeError("Первичная настройка модели не завершена.")
    if pointer.exists():
        try:
            from gigaam.onnx_utils import OnnxGigaAMStreaming, load_onnx
            sessions, config = load_onnx(str(onnx), pointer.read_text().strip(),
                                         provider="CPUExecutionProvider", num_threads=4)
            return OnnxGigaAMStreaming(config, sessions), "ONNX"
        except Exception:
            traceback.print_exc(file=sys.stderr)
    # No automatic download during recording.
    if not (models / "v4_rnnt.ckpt").exists():
        raise RuntimeError("Модель не установлена. Нажмите «Настроить модель».")
    return gigaam.load_model("v4_rnnt", streaming=True, future_context_ms=320,
                            device="cpu", download_root=str(models)), "PyTorch CPU"

def consume(wav, done, runner, sample_to_tensor, sleep=time.sleep, parent=None):
    """The WAV is written by the app. Follow it in 320 ms PCM16 packets."""
    packet_bytes = 10240
    processed = 0
    segment_samples = 0
    silence_samples = 0
    text = ""
    def publish(result):
        nonlocal text
        part = result["e2e"].text if isinstance(result, dict) else result.text
        if part:
            text += part
        emit("partial", text=text, seconds=processed/16000)
    with open(wav, "rb") as f:
        f.seek(44)
        while True:
            end = done.exists() or (parent is not None and os.getppid() != parent)
            available = os.fstat(f.fileno()).st_size - f.tell()
            if available < packet_bytes and not end:
                sleep(.06)
                continue
            if available <= 0 and end:
                break
            block = f.read(min(packet_bytes, available - available % 2))
            if not block:
                if end:
                    break
                sleep(.06)
                continue
            tensor, rms = sample_to_tensor(block)
            count = len(block)//2
            processed += count
            segment_samples += count
            silence_samples = silence_samples + count if rms < .008 else 0
            publish(runner.transcribe_partial(tensor))
            # Bound streaming decoder history without resetting mid-speech unless needed.
            if (segment_samples >= 60*16000 and silence_samples >= 12800) or segment_samples >= 120*16000:
                publish(runner.flush())
                if text and not text[-1].isspace():
                    text += " "
                runner.reset_state()
                segment_samples = silence_samples = 0
        if segment_samples:
            publish(runner.flush())
    emit("final", text=text.strip(), seconds=processed/16000)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--prepare", action="store_true")
    parser.add_argument("--wav", type=pathlib.Path)
    parser.add_argument("--done", type=pathlib.Path)
    args = parser.parse_args()
    parent = os.getppid()
    with contextlib.redirect_stdout(sys.stderr):
        runner, engine = load_runner(args.prepare)
        if args.prepare:
            root, _, _ = setup_paths()
            (root / "model-ready.txt").write_text(engine, encoding="utf-8")
            emit("ready", engine=engine)
            return
        if args.wav is None or args.done is None:
            raise ValueError("Missing recording paths")
        import numpy as np
        import torch
        def convert(raw):
            values = np.frombuffer(raw, dtype="<i2").astype(np.float32)/32768.0
            return torch.from_numpy(values), float(np.sqrt(np.mean(values**2)))
        runner.reset_state()
        emit("ready", engine=engine)
        consume(args.wav, args.done, runner, convert, parent=parent)

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        traceback.print_exc(file=sys.stderr)
        emit("error", message=str(exc))
        sys.exit(1)
