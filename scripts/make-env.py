#!/usr/bin/env python3
"""Write .env for your own server: asks for your Hevy key, makes up the rest.

Run it yourself in a terminal, so the key never passes through a chat. Git
ignores .env, and an existing one is never overwritten.
"""

import getpass
import os
import secrets
from pathlib import Path

path = Path(__file__).resolve().parents[1] / ".env"
if path.exists():
    raise SystemExit(".env already exists. Move it away first if you want a new one.")

hevy_key = getpass.getpass("Hevy API key (not shown as you type): ").strip()
weight = input("Your weight in kg: ").strip()
if not hevy_key or not 20 <= float(weight or 0) <= 400:
    raise SystemExit("A key and a weight in kilograms are both needed. Nothing was written.")

lines = {
    "HEVY_API_KEY": hevy_key,
    "BODY_MASS_KG": weight,
    "HEVY_WEBHOOK_SECRET": "Bearer " + secrets.token_hex(32),
    "READ_API_KEY": secrets.token_hex(32),
    "APP_WRITE_API_KEY": secrets.token_hex(32),
    "NOTIFICATION_WRITE_API_KEY": secrets.token_hex(32),
}
with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as file:
    file.writelines(f"{name}={value}\n" for name, value in lines.items())
print("Wrote .env, readable only by you.")
