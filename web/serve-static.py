#!/usr/bin/env python3
"""Serve a local SPA, including deep links, without third-party Python packages."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit


class SPAHandler(SimpleHTTPRequestHandler):
    """Fall back to index.html for application routes, but not missing assets."""

    def send_head(self):
        requested = Path(self.translate_path(self.path))
        if not requested.exists() and not Path(urlsplit(self.path).path).suffix:
            self.path = "/index.html"
        return super().send_head()

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=3000)
    args = parser.parse_args()
    directory = args.directory.resolve(strict=True)
    if not (directory / "index.html").is_file():
        parser.error(f"Missing SPA build: {directory}/index.html")
    handler = partial(SPAHandler, directory=str(directory))
    with ThreadingHTTPServer((args.bind, args.port), handler) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
