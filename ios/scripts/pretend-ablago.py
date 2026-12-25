#!/usr/bin/env python3
"""A made-up Ablago for UITests/ConnectionTests.swift: only what the app needs to deliver a letter, and it can be out of
reach or slow. POST /test/down, /test/up, /test/slow, /test/allow (the person allows the iPhone),
/test/letter (somebody else files one in the second library) and GET /test/state are for the test itself."""
import json
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

lock = threading.Lock()
mode = "up"
# Two libraries: one at the address itself and "Mama" under /mama, as behind a reverse proxy.
libraries = {"": [], "mama": []}
names = {"": "Zuhause", "mama": "Mama"}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def answer(self, value, status=200):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def body(self, slow=False):
        """Reads the body. On a slow line the end of it only arrives once the line is good again, or after 50 seconds:
        iOS gives up on a connection without a sign of life after 60."""
        left = int(self.headers.get("Content-Length") or 0)
        start = self.rfile.read(left // 2) if slow else b""
        for _ in range(500):
            if not slow or mode != "slow":
                break
            time.sleep(0.1)
        data = start + self.rfile.read(left - len(start))
        if len(data) < left:
            raise ConnectionError("the sender has gone")
        return data

    def handle_request(self):
        global mode
        url = urlsplit(self.path)
        if url.path.startswith("/test/"):
            self.body()
            word = url.path.removeprefix("/test/")
            posts = libraries[""]
            if word == "letter":
                letters = libraries["mama"]
                letters.append({"mappe": {"id": f"p-{len(letters) + 1}", "typId": "post", "titel": "Pflegekasse Beispiel", "werte": {}}, "dokumente": []})
            elif word != "state":
                mode = word
            with lock:
                return self.answer({"posts": len(posts), "files": sum(len(p["dokumente"]) for p in posts)})
        library, path = url.path.lstrip("/").split("api/v1/", 1) if "api/v1/" in url.path else ("", "")
        library = library.strip("/")
        posts = libraries.get(library, [])
        upload = re.fullmatch(r"mappen/(p-\d+)/dokumente", path)
        data = self.body(slow=mode == "slow" and upload is not None)
        if mode == "down":
            return self.answer({"fehler": "Wartung"}, 503)
        if path == "geraete/koppeln":
            if json.loads(data).get("einladung") == "once":
                return self.answer({"code": "47", "vergleich": "47", "abholen": "secret", "intervall": 1}, 201)
            return self.answer({"code": "K7PX-3MNA", "abholen": "secret", "intervall": 1}, 201)
        if path == "geraete/koppeln/abholen":
            return self.answer({"schluessel": "dms_test"}) if mode == "allow" else self.answer({"stand": "wartet"}, 202)
        if self.headers.get("Authorization") != "Bearer dms_test":
            return self.answer({"fehler": "Schlüssel"}, 401)
        with lock:
            if path == "ich":
                return self.answer({"benutzer": {"id": "lena", "name": "Lena Becker"}, "schluessel": {"name": "iPhone", "recht": "schreiben"}})
            if path == "konto/profil":
                picture = {"an": False, "selbst": False, "bild": None, "quelle": None}
                return self.answer({"id": "lena", "name": "Lena Becker", "email": None, "ablage": names.get(library, ""), "profilbild": picture})
            if path == "typen":
                return self.answer([{"id": "post", "name": "Post", "schluessel": "post", "system": "post", "felder": [], "register": []}])
            if path == "aufgaben":
                return self.answer([])
            if path == "mappen":
                found = [p["mappe"] for p in posts] if "stand=Neu" in parse_qs(url.query).get("link", [""])[0] else []
                return self.answer({"gesamt": len(found), "mappen": found})
            if path == "post" and self.command == "POST":
                folder = {"id": f"p-{len(posts) + 1}", "typId": "post", "titel": json.loads(data)["betreff"], "werte": {}}
                posts.append({"mappe": folder, "dokumente": []})
                return self.answer(folder, 201)
            for post in posts:
                if upload and upload[1] == post["mappe"]["id"]:
                    name = parse_qs(url.query)["name"][0]
                    post["dokumente"].append({"id": f"d-{len(posts)}", "name": name, "groesse": len(data)})
                    return self.answer({}, 201)
                if path == f"mappen/{post['mappe']['id']}":
                    return self.answer(post)
        self.answer({"fehler": "unbekannt"}, 404)

    do_GET = do_POST = do_PUT = do_DELETE = handle_request


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
