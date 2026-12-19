from __future__ import annotations

import logging
from pathlib import Path
from typing import Any

from aqt import gui_hooks, mw
from aqt.qt import QApplication, QTimer

from . import core

STARTUP_DELAY_MS = 5_000
POLL_INTERVAL_MS = 300_000

_logger = logging.getLogger("tutor_atsu_sync")
_startup_timer: QTimer | None = None
_poll_timer: QTimer | None = None
_running = False


def _can_run(window: Any, app_cls: Any = QApplication) -> bool:
    if window is None:
        return False
    if getattr(window, "col", None) is None or getattr(window, "pm", None) is None:
        return False
    if getattr(window, "state", None) != "deckBrowser":
        return False
    if app_cls.activeModalWidget() is not None:
        return False
    progress = getattr(window, "progress", None)
    if progress is not None and progress.busy():
        return False
    sync_auth = getattr(window.pm, "sync_auth", None)
    if not callable(sync_auth) or sync_auth() is None:
        return False
    profile_folder = getattr(window.pm, "profileFolder", None)
    if not callable(profile_folder):
        return False
    return core.is_enabled(profile_folder())


def _trigger_normal_sync(window: Any) -> bool:
    sync_auth = getattr(window.pm, "sync_auth", None)
    if not callable(sync_auth) or sync_auth() is None:
        return False
    sync_fn = getattr(window, "on_sync_button_clicked", None)
    if not callable(sync_fn):
        return False
    # Trigger normal GUI sync only; never auto-select full upload/download.
    sync_fn()
    return True


def run_once(
    window: Any = None,
    *,
    cron_dir: Path | None = None,
    translations_path: Path | None = None,
    app_cls: Any = QApplication,
) -> core.SyncResult | None:
    global _running
    target_mw = mw if window is None else window
    if _running or not _can_run(target_mw, app_cls):
        return None
    _running = True
    try:
        result = core.sync_tutor_atsu(
            target_mw.col,
            cron_dir=cron_dir,
            translations_path=translations_path,
        )
        if result.notetype_missing:
            _logger.warning("Tutor ATSU Sync: no existing Basic-compatible note type found")
        if result.added_numbers or result.updated_numbers:
            target_mw.reset()
            _trigger_normal_sync(target_mw)
        return result
    except Exception:
        _logger.exception("Tutor ATSU Sync failed")
        return None
    finally:
        _running = False


def _stop_timers() -> None:
    global _startup_timer, _poll_timer
    for timer in (_startup_timer, _poll_timer):
        if timer is not None:
            timer.stop()
    _startup_timer = None
    _poll_timer = None


def _on_profile_did_open() -> None:
    global _startup_timer, _poll_timer
    _stop_timers()
    if mw is None:
        return

    startup = QTimer(mw)
    startup.setSingleShot(True)
    startup.setInterval(STARTUP_DELAY_MS)
    startup.timeout.connect(run_once)
    startup.start()
    _startup_timer = startup

    poll = QTimer(mw)
    poll.setInterval(POLL_INTERVAL_MS)
    poll.timeout.connect(run_once)
    poll.start()
    _poll_timer = poll


def _on_profile_will_close() -> None:
    _stop_timers()


gui_hooks.profile_did_open.append(_on_profile_did_open)
gui_hooks.profile_will_close.append(_on_profile_will_close)
