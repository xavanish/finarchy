"""Read-only resource samples for the runner's own child process group only."""
import os
from pathlib import Path


def sample(group):
    processes = []
    for path in Path('/proc').iterdir():
        if not path.name.isdigit():
            continue
        try:
            text = (path / 'stat').read_text()
            fields = text[text.rfind(')') + 2:].split()
            if int(fields[2]) != group:
                continue
            status = dict(line.split(':', 1) for line in (path / 'status').read_text().splitlines() if ':' in line)
            processes.append({'pid': int(path.name), 'rssKiB': int(status.get('VmRSS', '0 kB').split()[0]),
                              'threads': int(status.get('Threads', '0')), 'fds': len(list((path / 'fd').iterdir())),
                              'cpuTicks': int(fields[11]) + int(fields[12])})
        except (OSError, ValueError, IndexError):
            continue  # An owned child may have exited during the read.
    return {'processes': processes, 'rssKiB': sum(p['rssKiB'] for p in processes),
            'fds': sum(p['fds'] for p in processes), 'threads': sum(p['threads'] for p in processes),
            'clockTicksPerSecond': os.sysconf('SC_CLK_TCK')}
