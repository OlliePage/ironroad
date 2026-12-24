"""The external drive that builds and other bulky output go to on each Mac.

The UUID pins the mount point to that exact drive, so a folder that happens to
sit there never qualifies. Whoever writes to it checks the UUID first.
"""
from pathlib import Path

# M5 Mac mini: 2 TB; Ollie's other Mac: 1 TB.
APPROVED_VOLUMES = (('/Volumes/2TB_SSD_Storage', '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851'),
                    ('/Volumes/1TB_SSD_Storage', 'F4A058E2-EB97-4268-A3B0-E4D8147C3AD2'))


def approved_volume():
    """The approved drive that is mounted here, and its UUID; the first when neither is."""
    for path, volume_uuid in APPROVED_VOLUMES:
        if Path(path).is_mount():
            return Path(path), volume_uuid
    return Path(APPROVED_VOLUMES[0][0]), APPROVED_VOLUMES[0][1]
