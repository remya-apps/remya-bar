"""Check the built bar's real window behavior in the current Hyprland session."""

from contextlib import contextmanager
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


def hyprctl(command):
    return json.loads(subprocess.check_output(['hyprctl', command, '-j']))


# A private bus keeps the application ID free while an installed bar runs. It has
# no service directories, so nothing is activated beside the user's services.
BUS_CONFIG = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/>
<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
"""


@contextmanager
def private_bus():
    with tempfile.NamedTemporaryFile('w', suffix='.conf') as config:
        config.write(BUS_CONFIG)
        config.flush()
        with subprocess.Popen(['dbus-daemon', f'--config-file={config.name}', '--nofork',
                               '--print-address'], stdout=subprocess.PIPE, text=True) as daemon:
            try:
                address = daemon.stdout.readline().strip()
                assert address, 'The private bus did not start'
                yield dict(os.environ, DBUS_SESSION_BUS_ADDRESS=address)
            finally:
                daemon.terminate()


def fullscreen(monitor, clients):
    workspaces = {monitor['activeWorkspace']['id'], monitor['specialWorkspace'].get('id')}
    return any(c['monitor'] == monitor['id'] and c['workspace'].get('id') in workspaces
               and c['mapped'] and not c['hidden'] and c['fullscreen'] & 2 for c in clients)


def check_bars(process, before):
    layers = hyprctl('layers')
    monitors = hyprctl('monitors')
    clients = hyprctl('clients')
    assert {m['name'] for m in monitors} == set(before), 'Outputs changed during test'
    for monitor in monitors:
        bars = [
            (level, layer)
            for level, entries in layers[monitor['name']]['levels'].items()
            for layer in entries
            if layer['pid'] == process.pid
        ]
        if fullscreen(monitor, clients):
            assert not bars and monitor['reserved'] == before[monitor['name']], monitor['name']
            continue
        assert len(bars) == 1, (monitor['name'], bars)
        level, bar = bars[0]
        width = monitor['height'] if monitor['transform'] % 2 else monitor['width']
        assert level == '2' and bar['h'] == 40, bar
        assert abs(bar['w'] - width / monitor['scale']) <= 1, bar
        assert bar['namespace'] == 'top.remya.bar', bar
        assert bar['x'] == monitor['x'], bar
        assert bar['y'] == monitor['y'] + before[monitor['name']][1], bar
        assert monitor['reserved'][1] == before[monitor['name']][1] + 40
    assert hyprctl('activewindow').get('pid') != process.pid, 'Bar took focus'
    assert all(c['pid'] != process.pid for c in clients)


def check_settings(binary, process, before, environment):
    for page in ('layout', 'calendar', 'notifications', 'tasks', 'material-theme', 'account'):
        forwarded = subprocess.run([str(binary), '--settings', page],
                                   capture_output=True, text=True, timeout=10,
                                   env=environment)
        assert forwarded.returncode == 0, (page, forwarded.returncode, process.poll(), forwarded.stderr)
        deadline = time.monotonic() + 10
        while True:
            all_clients = hyprctl('clients')
            clients = [c for c in all_clients if c['pid'] == process.pid]
            monitors = hyprctl('monitors')
            reserved = {m['name']: m['reserved'] for m in monitors}
            expected = {name: list(value) for name, value in before.items()}
            for monitor in monitors:
                if not fullscreen(monitor, all_clients):
                    expected[monitor['name']][1] += 40
            if (len(clients) == 1 and clients[0]['title'] == "Remy'a Bar Settings"
                    and reserved == expected):
                break
            assert time.monotonic() < deadline, (page, clients, reserved, expected)
            time.sleep(0.1)
        assert clients[0]['class'] == 'top.remya.bar', clients
    # Rapidly closing and reopening the secondary Flutter view exposed EGL crashes.
    for cycle in range(10):
        address = clients[0]['address']
        subprocess.run(['hyprctl', 'dispatch', f'hl.dsp.window.close({{window = "address:{address}"}})'],
                       check=True, capture_output=True)
        deadline = time.monotonic() + 10
        while any(c['pid'] == process.pid for c in hyprctl('clients')):
            assert time.monotonic() < deadline, ('Settings window did not close', cycle)
            time.sleep(0.025)
        assert process.poll() is None, ('Closing settings stopped Bar', cycle, process.returncode)
        result = subprocess.run([str(binary), '--settings'], timeout=10, env=environment)
        assert result.returncode == 0, ('Reopening settings failed', cycle, process.poll())
        deadline = time.monotonic() + 10
        while not (clients := [c for c in hyprctl('clients') if c['pid'] == process.pid]):
            assert process.poll() is None, ('Bar exited while reopening', cycle, process.returncode)
            assert time.monotonic() < deadline, ('Settings did not reopen', cycle)
            time.sleep(0.025)
    invalid = subprocess.run([str(binary), '--settings', '../invalid'],
                             capture_output=True, timeout=10, env=environment)
    assert invalid.returncode == 1
    print('PASS: forwarded settings command lines, one normal toplevel, 10 close/reopen cycles and invalid page')


def main():
    root = Path(__file__).resolve().parents[1]
    binary = root / 'build/linux/x64/debug/bundle/remya_bar'
    before = {m['name']: m['reserved'] for m in hyprctl('monitors')}
    assert before, 'No connected outputs'
    with (private_bus() as environment, tempfile.TemporaryDirectory() as state,
          tempfile.TemporaryFile(mode='w+') as log):
        environment.update(XDG_STATE_HOME=state, XDG_CACHE_HOME=state)
        process = subprocess.Popen([str(binary)], stdout=log, stderr=log, env=environment)
        try:
            deadline = time.monotonic() + 20
            while True:
                if process.poll() is not None:
                    log.seek(0)
                    raise AssertionError(log.read())
                try:
                    check_bars(process, before)
                    break
                except AssertionError:
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(0.2)
            print(f'PASS: checked visible and fullscreen bar placement on {len(before)} outputs; '
                  'reserved space, no keyboard focus, no normal windows.')
            check_settings(binary, process, before, environment)
        except AssertionError as error:
            log.seek(0)
            raise AssertionError(f'{error}\n{log.read()}') from error
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
    assert all(m['reserved'] == before[m['name']] for m in hyprctl('monitors'))


if __name__ == '__main__':
    main()
