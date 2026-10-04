#!/usr/bin/env python3
"""Rebuild the complete standing study, editable source and gallery on the SSD."""
from pathlib import Path
import os
import subprocess
import sys
from run import main, SCRATCH, ROOT

if __name__=='__main__':
    out=SCRATCH/'rebuilt'
    main(['--save','--out',str(out)])
    subprocess.run([sys.executable,str(Path(__file__).with_name('review.py')),
                    '--renders',str(out),'--out',str(out/'gallery')],
                   cwd=ROOT,env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1'),check=True)
    print('Open:',out/'gallery/index.html')
