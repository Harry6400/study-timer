"""Seed only an empty preview directory, never a real study database."""
from datetime import datetime, timedelta
from pathlib import Path
import random
import sqlite3
import sys
import uuid

folder = Path(sys.argv[1])
if not folder.name.startswith("preview-031"):
    raise ValueError("Expected a separate 0.3.1 preview folder")
file = folder / "history.sqlite3"
if file.exists():
    sys.exit(0)
today = (datetime.now() - timedelta(hours=4)).replace(hour=4, minute=0, second=0, microsecond=0)
rng = random.Random(310)
with sqlite3.connect(file) as db:
    db.execute("CREATE TABLE intervals (id TEXT PRIMARY KEY, start REAL NOT NULL, end REAL NOT NULL, source TEXT NOT NULL)")
    for days in range(365, -1, -1):
        day = today - timedelta(days=days)
        if days > 7 and rng.random() < 0.12:
            continue
        slots = [(430, 49), (502, 64), (596, 71), (785, 38), (856, 52), (939, 67), (1115, 44), (1182, 73), (1365, 31)]
        if days != 1:
            slots = [(m+rng.randrange(-9, 9), rng.randrange(17, n+1)) for m,n in slots if rng.random() > 0.08 + 0.22*(days%5==0)]
        for minute, length in slots:
            start = day + timedelta(minutes=minute - 240)
            end = start + timedelta(minutes=length)
            if end < datetime.now():
                db.execute("INSERT INTO intervals VALUES (?,?,?,?)", (str(uuid.uuid4()).upper(),start.timestamp(),end.timestamp(),"timer"))
