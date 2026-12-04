"""Report and reclaim /data/local/tmp left by deploy, rollback and upgrade runs.

Those tools stage whole module trees and rollback archives under /data/local/tmp and
never remove them: the staging, the displaced previous runtime, the recovery snapshot,
and the uuid-named archives accumulate one per run. The largest are rollback archives
that embed the capture layer.

Every family below is opt-in per class. Staging and displaced runtimes are ordinary
leftovers and are removed with --apply; recovery snapshots are the deliberate escape
hatch for a rollback, so the newest one per family is kept unless --keep-recovery 0.
Nothing under /data/adb is touched.
"""
import os
import argparse
import shlex
from validate_release import Device

# Staging that is consumed by the run that made it: nothing to keep.
STAGING_FAMILIES = [
    '/data/local/tmp/parasite-api4-stage-*',       # verified staging input, moved into place
    '/data/local/tmp/parasite-realtime-update-*',  # bin refresh, copied in then abandoned
]
# A displaced module tree: the escape hatch for undoing whatever just ran. The newest
# entry of each group is kept unless --keep-recovery says otherwise, so deleting the rest
# is safe only because one emergency copy always survives.
#
# Each group is a set of patterns that name the *same* undo slot. deploy_release.py picks
# either parasite-old-runtime or parasite-rejected-api4-<time> for one slot, so lumping
# them together keeps exactly one displaced tree instead of one per name.
RECOVERY_FAMILIES = [
    ('/data/local/tmp/parasite-old-runtime',        # tree displaced by a deploy
     '/data/local/tmp/parasite-rejected-api4-*'),   # same slot, when old-runtime was taken
    ('/data/local/tmp/parasite-layer-rollback-*',),   # displaced before a layer rollback
    ('/data/local/tmp/parasite-realtime-rollback-*',),
    ('/data/local/tmp/parasite-rollback-*',),
    ('/data/local/tmp/parasite-live-rollback-*',),
]
# Baseline archives are re-pushable from the local bundle, so none are kept.
BASELINES = [
    '/data/local/tmp/parasite-layer-baseline.tar',
    '/data/local/tmp/parasite-p1-p3-baseline.tar',
    '/data/local/tmp/parasite-live-v07-baseline.tar',
    '/data/local/tmp/parasite-realtime-baseline-*.tar',
]


def listing(d, *patterns):
    """Newest-first paths matching any of patterns.

    One `ls` invocation takes several operands, which is what lets a recovery group share
    a single keep budget across the patterns that name the same slot.
    """
    out = d.root('ls -1dt ' + ' '.join(patterns) + ' 2>/dev/null', check=False).stdout
    return [line.strip() for line in out.splitlines() if line.strip()]


def size_bytes(d, path):
    out = d.root('du -sk ' + shlex.quote(path) + ' 2>/dev/null', check=False).stdout.split()
    if out and out[0].isdigit():
        return int(out[0]) * 1024
    return 0


def human(value):
    for unit in ('B', 'KiB', 'MiB', 'GiB'):
        if value < 1024 or unit == 'GiB':
            return f'{value:.0f} {unit}' if unit == 'B' else f'{value:.1f} {unit}'
        value /= 1024


def collect(d, keep_recovery=1, baselines=False):
    """Return (doomed, kept) paths without changing anything.

    Each recovery group shares one keep budget, so a group naming the same undo slot under
    two patterns still yields a single surviving tree.
    """
    doomed, kept = [], []
    for pattern in STAGING_FAMILIES:
        doomed.extend(listing(d, pattern))
    for group in RECOVERY_FAMILIES:
        entries = listing(d, *group)
        keep = max(keep_recovery, 0)
        doomed.extend(entries[keep:])
        kept.extend(entries[:keep])
    if baselines:
        for pattern in BASELINES:
            doomed.extend(listing(d, pattern))
    return doomed, kept


def clean(d, keep_recovery=1, baselines=False, log=print):
    """Delete the collected leftovers; return (count, bytes freed).

    Recovery snapshots are the escape hatch for a rollback, so the newest per family stays
    unless keep_recovery is 0.
    """
    doomed, kept = collect(d, keep_recovery, baselines)
    freed = 0
    for path in doomed:
        freed += size_bytes(d, path)
        d.root('rm -rf ' + shlex.quote(path))
    if kept and log is not None:
        log(f'clean: kept {len(kept)} recovery snapshot(s)')
    return len(doomed), freed


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', default=os.environ.get('ANDROID_SERIAL'))
    parser.add_argument('--apply', action='store_true', help='delete; without it this is a report')
    parser.add_argument('--keep-recovery', type=int, default=1,
                        help='recovery snapshots to keep per family (default 1, 0 = all)')
    parser.add_argument('--baselines', action='store_true', help='also remove baseline archives')
    args = parser.parse_args(argv)
    d = Device(args.device)

    doomed, kept = collect(d, args.keep_recovery, args.baselines)
    total = 0
    print(f'{"path":60} {"size":>10}')
    for path in doomed:
        size = size_bytes(d, path)
        total += size
        print(f'{path:60} {human(size):>10}')
    if kept:
        print('\nkept (recovery escape hatch):')
        for path in kept:
            print(f'  {path}')
    print(f'\n{len(doomed)} entries, {human(total)} reclaimable')
    if not args.apply:
        print('dry run: re-run with --apply to delete')
        return
    count, freed = clean(d, args.keep_recovery, args.baselines)
    print(f'CLEAN PASS: removed {count} entries, {human(freed)}')


if __name__ == '__main__':
    main()
