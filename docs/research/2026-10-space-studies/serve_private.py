"""Serves your own export to this Mac only, for scripts/space-check.sh.

Unlike `python3 -m http.server` it tells the browser not to keep a copy (`Cache-Control: no-store`), so
deleting the export really deletes it; it answers only requests addressed to 127.0.0.1 on its port, so no
web page can read the export through another host name; and it logs nothing.

    python3 -I serve_private.py FOLDER PORT"""
import functools, http.server, sys

folder, port = sys.argv[1], int(sys.argv[2])
host = f'127.0.0.1:{port}'


class Private(http.server.SimpleHTTPRequestHandler):
    def send_head(self):
        if self.headers.get('Host') != host:
            self.send_error(403)
            return None
        return super().send_head()

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

    def log_message(self, *args):
        pass


try:
    server = http.server.ThreadingHTTPServer(('127.0.0.1', port), functools.partial(Private, directory=folder))
except OSError as error:
    sys.exit(f"can't serve on port {port} ({error.strerror}). Is another space check still running?")
try:
    server.serve_forever()
except KeyboardInterrupt:
    pass
