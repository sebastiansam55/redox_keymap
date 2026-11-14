"""
Windows supervisor for `qmk_hid_tool.py listen` — the equivalent of
qmk-hid-clipboard.service on Linux.

Run with pythonw.exe (no console window). Every argument is passed straight
through to qmk_hid_tool.py, e.g.:

    pythonw.exe qmk_hid_service.pyw --vid 0x4D44 --pid 0x5244 --timeout 8000 \
        --wait --log-file %LOCALAPPDATA%\\qmk_hid\\daemon.log \
        listen --config %USERPROFILE%\\.config\\qmk_buttons.json

Behaviour mirrors the systemd unit:
  * Restart=on-failure / RestartSec=5 -> the daemon is re-run 5 s after it
    crashes or exits non-zero; a clean exit (code 0) stops the supervisor.
  * Only one instance per user session (named mutex), so a manual launch
    can't fight the scheduled task over the HID interface.

It is started at logon by the Scheduled Task that install-service.ps1 creates.
"""

import ctypes
import os
import sys
import time
import traceback

RESTART_SEC = 5
MUTEX_NAME = "Local\\qmk_hid_clipboard_daemon"
ERROR_ALREADY_EXISTS = 183

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))  # repo root, where qmk_hid_tool.py lives


def single_instance() -> bool:
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.CreateMutexW.restype = ctypes.c_void_p
    handle = kernel32.CreateMutexW(None, False, MUTEX_NAME)
    # Keep the handle alive for the life of the process.
    single_instance.handle = handle
    return bool(handle) and ctypes.get_last_error() != ERROR_ALREADY_EXISTS


def main() -> int:
    if not single_instance():
        return 0

    import qmk_hid_tool

    argv = [os.path.join(os.path.dirname(HERE), "qmk_hid_tool.py")] + sys.argv[1:]
    while True:
        sys.argv = list(argv)
        try:
            qmk_hid_tool.main()
            code = 0
        except SystemExit as exc:
            code = exc.code if isinstance(exc.code, int) else (0 if exc.code is None else 1)
            if exc.code not in (None, 0):
                print(f"[supervisor] daemon exited: {exc.code}", file=sys.stderr)
        except BaseException:
            traceback.print_exc()
            code = 1

        if code == 0:
            return 0
        print(f"[supervisor] restarting in {RESTART_SEC}s", file=sys.stderr)
        try:
            sys.stderr.flush()
        except Exception:
            pass
        time.sleep(RESTART_SEC)


if __name__ == "__main__":
    sys.exit(main())
