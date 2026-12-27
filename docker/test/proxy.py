"""HTTP proxy for the smoke test. Answers all requests itself and logs them.

Serves the file given as argument as http://osm.test/data.osm.pbf, everything else is not found.
"""

import http.server
import sys


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        found = self.path == "http://osm.test/data.osm.pbf"
        body = open(sys.argv[1], "rb").read() if found else b""
        self.send_response(200 if found else 404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_CONNECT(self):
        self.send_error(403)

    def log_request(self, code="-", size="-"):
        print("REQUEST", self.command, self.path, flush=True)


http.server.ThreadingHTTPServer(("", 3128), Handler).serve_forever()
