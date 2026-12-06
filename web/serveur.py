"""F6 · Serveur de la carte web : sert web/ et relaie /tuiles/… vers pg_tileserv, sur une seule adresse · It6 · A

    .venv/Scripts/python web/serveur.py [port]        (défaut 8081 ; .venv/bin/python hors Windows)

Une seule origine pour la page et ses tuiles : la carte se partage par un tunnel (redirection de port de VS Code,
ngrok…) en ne transférant qu'un port. Ouverte ailleurs que sur localhost, la page demande ses tuiles à /tuiles/ ;
en local, elle les demande directement à pg_tileserv (http://localhost:7800). Bibliothèque standard seulement.
"""
from __future__ import annotations

import contextlib
import os
import socket
import sys
import urllib.error
import urllib.request
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DOSSIER = Path(__file__).resolve().parent
PG_TILESERV = os.environ.get("PG_TILESERV", "http://localhost:7800").rstrip("/")
PREFIXE = "/tuiles/"


class Gestionnaire(SimpleHTTPRequestHandler):
    def do_GET(self) -> None:
        if self.path.startswith(PREFIXE):
            self.relayer()
        else:
            super().do_GET()

    def relayer(self) -> None:
        """Transmet la requête à pg_tileserv (hôte fixe : seul le chemin vient du client)."""
        cible = PG_TILESERV + self.path[len(PREFIXE) - 1:]
        try:
            with urllib.request.urlopen(cible, timeout=60) as reponse:
                code, entetes, corps = reponse.status, reponse.headers, reponse.read()
        except urllib.error.HTTPError as e:
            code, entetes, corps = e.code, e.headers, e.read()
        except OSError as e:
            self.send_error(502, f"pg_tileserv injoignable ({PG_TILESERV}) : docker compose --profile web up -d", str(e))
            return
        self.send_response(code)
        self.send_header("Content-Type", entetes.get("Content-Type", "application/octet-stream"))
        self.send_header("Content-Length", str(len(corps)))
        self.send_header("Cache-Control", "no-store")   # les alertes changent : pas de copie en cache
        self.end_headers()
        self.wfile.write(corps)

    def log_request(self, code="-", size="-") -> None:   # journal des erreurs seulement, pas de chaque tuile
        if str(code).isdigit() and int(code) >= 400:
            super().log_request(code, size)


class ServeurDoublePile(ThreadingHTTPServer):
    """IPv4 et IPv6 sur le même port, comme python -m http.server : localhost répond quelle que soit sa résolution."""
    address_family = socket.AF_INET6

    def server_bind(self) -> None:
        with contextlib.suppress(OSError, AttributeError):
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8081
    serveur = ServeurDoublePile(("::", port), partial(Gestionnaire, directory=str(DOSSIER)))
    print(f"Carte : http://localhost:{port}  ·  tuiles relayées vers {PG_TILESERV}  ·  Ctrl+C pour arrêter", flush=True)
    with contextlib.suppress(KeyboardInterrupt):
        serveur.serve_forever()


if __name__ == "__main__":
    main()
