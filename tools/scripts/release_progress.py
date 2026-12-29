"""Small, dependency-free console progress for the owner's release commands."""

from contextlib import contextmanager
from datetime import datetime
import threading
import time


_running = 0
_running_lock = threading.Lock()


def stage_active():
    # Process-wide: a command run by a worker thread beside the stage that owns the
    # console must not add its own generic "still working" lines.
    return _running > 0


class Progress:
    def __init__(self, interval=20):
        self.interval = interval
        self._active = []
        self._lock = threading.RLock()

    def message(self, text):
        with self._lock:
            print(f"[{datetime.now():%H:%M:%S}] {text}", flush=True)

    @staticmethod
    def _elapsed(start):
        seconds = int(time.monotonic() - start)
        minutes, seconds = divmod(seconds, 60)
        return f"{minutes}m {seconds:02d}s" if minutes else f"{seconds}s"

    @contextmanager
    def stage(self, title):
        start = time.monotonic()
        global _running
        with _running_lock:
            _running += 1
        stopped = threading.Event()
        token = (threading.get_ident(), object())
        with self._lock:
            self._active.append(token)
            self.message(title)

        def heartbeat():
            while not stopped.wait(self.interval):
                with self._lock:
                    # Only the innermost stage of each thread reports, so lanes running side by side all do.
                    mine = [entry for entry in self._active if entry[0] == token[0]]
                    if mine and mine[-1] is token:
                        self.message(f"Still working: {title} ({self._elapsed(start)})")

        worker = threading.Thread(target=heartbeat, daemon=True)
        worker.start()
        result = "Stopped"
        try:
            yield
            result = "Done"
        finally:
            stopped.set()
            worker.join()
            with _running_lock:
                _running -= 1
            with self._lock:
                self._active.remove(token)
                self.message(f"{result}: {title} ({self._elapsed(start)})")

