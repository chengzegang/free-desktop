#!/usr/bin/env python3
"""Bounded Spyder 5 startup acceptance: real editor, Qt loop and kernel reply.

Run under the desktop display or with ``xvfb-run -a python3 spyder-smoke.py``.
The parent watchdog remains responsive when Spyder's GUI thread is blocked.
Only the probe's child process tree is terminated; other desktop apps are left
alone. This probe reads normal widgets after the original startup completes.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


def write_json(path: Path, value: dict) -> None:
    """Commit a complete report so the parent never reads partial JSON."""
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, indent=2) + '\n')
    temporary.replace(path)


def child(output: Path, fixture: Path, expected: str) -> None:
    """Observe real startup, then execute through the visible IPython widget."""
    if os.getuid() == 0:
        # Match the root-only production Spyder launcher.
        os.environ['QTWEBENGINE_DISABLE_SANDBOX'] = '1'
    # Spyder parses CLI arguments while importing start; establish its real
    # application arguments before importing any Spyder configuration module.
    sys.argv = ['spyder', '--new-instance', '--conf-dir', str(output / 'profile'),
                '--debug-info', 'verbose', '--debug-output', 'terminal', str(fixture)]
    from spyder.app import start
    from qtpy.QtCore import QTimer
    from spyder.api.plugins import Plugins
    from spyder.app import mainwindow

    original = mainwindow.MainWindow.post_visible_setup

    def checked_startup(window):
        result = original(window)
        timer = QTimer(window)
        window._free_desktop_probe_timer = timer
        state = {'ticks': 0, 'msg_id': None, 'reply': None, 'done': False}

        def finish(passed: bool, **evidence):
            if state['done']:
                return
            state['done'] = True
            timer.stop()
            screenshot_saved = window.grab().save(str(output / 'spyder.png'))
            passed = passed and screenshot_saved
            write_json(output / 'result.json', {
                'status': 'PASS' if passed else 'NOT_PASSED',
                'qt_timer_ticks': state['ticks'],
                'screenshot_saved': screenshot_saved,
                'uid': os.getuid(),
                **evidence,
            })

        def tick():
            try:
                state['ticks'] += 1
                editor_plugin = window.get_plugin(Plugins.Editor)
                editor = editor_plugin.get_current_editor()
                filename = editor_plugin.get_current_filename()
                if editor is None or not filename:
                    return
                if Path(filename).resolve() != fixture.resolve():
                    return
                if editor.toPlainText() != expected:
                    finish(False, reason='editor text mismatch', filename=filename)
                    return
                ipy = window.get_plugin(Plugins.IPythonConsole)
                client = ipy.get_current_client()
                shell = ipy.get_current_shellwidget()
                if not client or not shell or not client.start_successful:
                    return
                if not shell.is_running():
                    return
                if state['msg_id'] is None:
                    if shell._executing or shell._reading:
                        return

                    def executed(message):
                        if message.get('parent_header', {}).get('msg_id') == state['msg_id']:
                            state['reply'] = message

                    shell.executed.connect(executed)
                    before = set(shell._request_info['execute'])
                    # The full expected output never appears in the submitted
                    # input, so echoed source cannot satisfy the output check.
                    shell.execute('print("FREE_DESKTOP_KERNEL_" + str(6 * 7))',
                                  hidden=False, interactive=False)
                    added = set(shell._request_info['execute']) - before
                    if len(added) != 1:
                        finish(False, reason='unexpected execute request count', count=len(added))
                        return
                    state['msg_id'] = added.pop()
                    return
                if state['reply'] is not None:
                    status = state['reply']['content']['status']
                    text = shell._control.toPlainText()
                    passed = (status == 'ok' and
                              'FREE_DESKTOP_KERNEL_42' in text.splitlines() and
                              not shell._executing)
                    finish(passed, editor_text_matches=True, filename=filename,
                           request_id=state['msg_id'], reply_status=status,
                           console_text=text)
            except Exception as error:
                finish(False, reason=f'{type(error).__name__}: {error}')

        timer.timeout.connect(tick)
        timer.start(200)
        return result

    mainwindow.MainWindow.post_visible_setup = checked_startup
    start.main()


def process_tree(root_pid: int) -> dict[int, str]:
    """Snapshot descendants, including kernels which start separate sessions."""
    children: dict[int, list[int]] = {}
    identities: dict[int, str] = {}
    for item in Path('/proc').iterdir():
        if not item.name.isdigit():
            continue
        try:
            fields = (item / 'stat').read_text().rsplit(')', 1)[1].split()
            children.setdefault(int(fields[1]), []).append(int(item.name))
            identities[int(item.name)] = fields[19]
        except (OSError, ValueError, IndexError):
            continue
    found = {root_pid}
    pending = [root_pid]
    while pending:
        for pid in children.get(pending.pop(), []):
            if pid not in found:
                found.add(pid)
                pending.append(pid)
    return {pid: identities[pid] for pid in found if pid in identities}


def signal_owned(pids: dict[int, str], sig: int) -> None:
    """Do not signal a reused PID after a short-lived child has exited."""
    for pid, started in pids.items():
        try:
            current = Path(f'/proc/{pid}/stat').read_text().rsplit(')', 1)[1].split()[19]
            if current == started:
                os.kill(pid, sig)
        except (OSError, IndexError):
            pass


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=Path('/tmp/free-desktop-spyder-smoke'))
    parser.add_argument('--timeout', type=int, default=75)
    parser.add_argument('--child', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not 10 <= args.timeout <= 180:
        parser.error('--timeout must be between 10 and 180 seconds')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    expected = '# Free desktop Spyder acceptance.\nvalue = 6 * 7\nprint(value)\n'
    fixture = output / 'example.py'
    if args.child:
        child(output, fixture, expected)
        return 1
    if not os.environ.get('DISPLAY'):
        parser.error('DISPLAY is required; use xvfb-run -a for an ACR build probe')
    if (output / 'result.json').exists():
        parser.error('output already contains result.json; use a fresh output directory')
    fixture.write_text(expected)
    log = (output / 'spyder.log').open('wb')
    process = subprocess.Popen([
        sys.executable, str(Path(__file__).resolve()), '--child', '--output', str(output),
    ], stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    started = time.monotonic()
    cleanup_pids: dict[int, str] = {}
    try:
        deadline = started + args.timeout
        while time.monotonic() < deadline and process.poll() is None:
            if (output / 'result.json').exists():
                break
            time.sleep(0.2)
        if not (output / 'result.json').exists():
            write_json(output / 'result.json', {
                'status': 'NOT_PASSED', 'reason': 'startup deadline or child exit',
                'child_returncode': process.poll(), 'timeout_seconds': args.timeout,
            })
    finally:
        # Snapshot before signaling the main process, because detached kernels
        # would otherwise be reparented and become indistinguishable from peers.
        cleanup_pids = process_tree(process.pid)
        signal_owned(cleanup_pids, signal.SIGTERM)
        try:
            process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            pass
        signal_owned(cleanup_pids, signal.SIGKILL)
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        log.close()
    report = json.loads((output / 'result.json').read_text())
    report['elapsed_seconds'] = round(time.monotonic() - started, 3)
    report['cleanup_target_pids'] = sorted(cleanup_pids)
    write_json(output / 'result.json', report)
    print('SPYDER_SMOKE ' + json.dumps(report, sort_keys=True), flush=True)
    return 0 if report['status'] == 'PASS' else 1


if __name__ == '__main__':
    raise SystemExit(main())
