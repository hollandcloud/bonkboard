#!/usr/bin/env python3
"""Seed a simulator's copy of the app with sample buttons and two folders, for UI tests and screenshots.
usage: seed-simulator.py <app Documents dir> <dir of audio files> [--store]
--store files more buttons in the first folder, for App Store screenshots."""
import json, os, shutil, subprocess, sys, uuid
doc, src = sys.argv[1], sys.argv[2]
cols = ["#FF2D2D", "#FF8A00", "#FFD60A", "#2ECC40", "#00C2B8", "#1E90FF", "#9B4DFF", "#FF4FA3", "#F2F2F2", "#2B2B2B"]
shutil.rmtree(os.path.join(doc, "Sounds"), ignore_errors=True)
os.makedirs(os.path.join(doc, "Sounds"))
kids, work = str(uuid.uuid4()).upper(), str(uuid.uuid4()).upper()
store = "--store" in sys.argv
names = ["Airhorn", "Applause", "Drum Roll", "Ta-da!", "Boing", "Crickets", "Sad Trombone", "Ding", "Whoosh", "Bonk", "Big Laugh", "Buzzer", "Pop", "Yay!", "Rimshot", "Record Scratch", "Slide Whistle", "Wow"]
sounds = []
for i, f in enumerate(sorted(x for x in os.listdir(src) if x.endswith((".m4a", ".mp3", ".wav")))[:18]):
    u = str(uuid.uuid4()).upper()
    shutil.copy(os.path.join(src, f), os.path.join(doc, "Sounds", u + os.path.splitext(f)[1]))
    d = subprocess.run(["afinfo", "-b", os.path.join(src, f)], capture_output=True, text=True).stdout
    try: dur = float(d.split(" sec")[0].split()[-1])
    except Exception: dur = 1.0
    s = {"id": u, "name": names[i], "colorHex": cols[i % 10], "fileName": u + os.path.splitext(f)[1], "duration": dur, "trimStart": 0}
    if i in ((0, 1, 2, 3, 10, 13) if store else (3, 5)): s["folderID"] = kids
    sounds.append(s)
json.dump({"version": 1, "sounds": sounds, "folders": [{"id": kids, "name": "Party"}, {"id": work, "name": "Game Night"}]},
          open(os.path.join(doc, "library.json"), "w"))
print(len(sounds), "buttons seeded")
