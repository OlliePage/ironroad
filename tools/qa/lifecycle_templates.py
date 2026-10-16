"""Argument templates for the verified common CLI; no local cleanup implementation.

Call these from a separately trusted isolated launcher using the internal verifier's
verified_command(release, argv). Budget paths identify reviewed policy-derived
budgets; these templates never invent per-project caps or qualify arbitrary tools.
"""
from pathlib import Path
import math


def command(profile, *, project, source_head, branch, budget, arguments,
            interpreter=None, max_entries=None, max_depth=None, scan_seconds=None,
            runtime=None, device_type=None, udid=None, mutation_scope=None, lease_seconds=None):
    if profile not in ('run','pytest-run','device-run','borrow-run'):
        raise ValueError('Unknown common lifecycle profile')
    argv = [profile,'--project',project,'--source-head',source_head,
            '--branch',branch,'--budget',str(budget)]
    if profile == 'pytest-run':
        if interpreter is None or not Path(interpreter).is_absolute():
            raise ValueError('Select the qualified absolute payload venv interpreter')
        if (type(max_entries) is not int or max_entries <= 0 or type(max_depth) is not int
                or max_depth <= 0 or not isinstance(scan_seconds, (int,float))
                or not math.isfinite(scan_seconds) or scan_seconds <= 0):
            raise ValueError('Explicit producer entry/depth/deadline assessments required')
        argv += ['--interpreter',str(interpreter),'--max-entries',str(max_entries),
                 '--max-depth',str(max_depth),'--scan-seconds',str(scan_seconds)]
    elif profile == 'device-run':
        if not runtime or not device_type:
            raise ValueError('Exact private runtime/device type required')
        argv += ['--runtime',runtime,'--device-type',device_type]
    elif profile == 'borrow-run':
        if not udid or mutation_scope is None or lease_seconds is None:
            raise ValueError('Exact borrowed UUID/scope/lease required')
        argv += ['--udid',udid,'--mutation-scope',str(mutation_scope),
                 '--lease-seconds',str(lease_seconds)]
    if not arguments or not all(isinstance(arg,str) and arg for arg in arguments):
        raise ValueError('Explicit payload arguments required')
    return [*argv,'--',*arguments]
