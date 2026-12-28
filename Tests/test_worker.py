import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

spec = importlib.util.spec_from_file_location("worker", Path(__file__).parents[1] / "Resources/worker.py")
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)

class Fake:
    def __init__(self): self.calls = []
    def transcribe_partial(self, tensor):
        self.calls.append(len(tensor))
        return {"e2e": SimpleNamespace(text="Привет" if len(self.calls) == 1 else " мир")}
    def flush(self): return {"e2e": SimpleNamespace(text=".")}
    def reset_state(self): pass

class WorkerTest(unittest.TestCase):
    def test_tail_and_incremental_text(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            wav = p / "test.wav"
            wav.write_bytes(b"\x00"*44 + b"\x00"*(10240+100))
            done = p / "done"; done.touch()
            stream = Fake()
            output = io.StringIO(); original = worker.PROTOCOL
            try:
                worker.PROTOCOL = output
                worker.consume(wav, done, stream, lambda x:(x,.1))
            finally:
                worker.PROTOCOL = original
            events = [json.loads(line) for line in output.getvalue().splitlines()]
            self.assertEqual(stream.calls, [10240, 100])
            self.assertEqual(events[-1]["text"], "Привет мир.")
            self.assertEqual(events[-1]["event"], "final")
            self.assertAlmostEqual(events[-1]["seconds"], 10340/32000)
    def test_empty_recording(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            wav = p / "test.wav"; wav.write_bytes(b"\x00"*44)
            done = p / "done"; done.touch()
            output = io.StringIO(); original = worker.PROTOCOL
            try:
                worker.PROTOCOL = output
                worker.consume(wav, done, Fake(), lambda x:(x,.1))
            finally:
                worker.PROTOCOL = original
            self.assertEqual(json.loads(output.getvalue())["text"], "")

if __name__ == "__main__": unittest.main()
