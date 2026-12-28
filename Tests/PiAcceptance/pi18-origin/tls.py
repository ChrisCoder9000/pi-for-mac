"""Loopback-only temporary HTTPS fixture. Chromium must never send a request."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import ssl
import socketserver

class Loopback(ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address

class Denied(BaseHTTPRequestHandler):
    def do_GET(self):
        print('unexpected request', flush=True)
        self.send_error(403)

ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain('certificate.pem', 'private.pem')
with Loopback(('127.0.0.1', 0), Denied) as server:
    server.socket = ctx.wrap_socket(server.socket, server_side=True)
    print(server.server_port, flush=True)
    server.serve_forever()
