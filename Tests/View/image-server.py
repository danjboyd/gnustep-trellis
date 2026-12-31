#!/usr/bin/env python3
"""Pictures for the async-images test, on this machine only. Prints its port,
writes each path it is asked for to the file named, and ends when its input
does. Every picture is made here."""
import http.server, struct, sys, threading, time, zlib

def png(w, h, colour):
    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body) & 0xffffffff)
    row = b'\0' + bytes(colour) * w
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(row * h)) + chunk(b'IEND', b''))

def tiff(w, h):
    tags = [(256, 3, w), (257, 3, h), (258, 3, 8), (259, 3, 1), (262, 3, 1), (273, 4, 8), (277, 3, 1), (278, 3, h), (279, 4, w * h)]
    body = b'\x80' * (w * h)
    ifd = struct.pack('<H', len(tags)) + b''.join(struct.pack('<HHII', t, k, 1, v) for t, k, v in tags) + struct.pack('<I', 0)
    return b'II*\0' + struct.pack('<I', 8 + len(body)) + body + ifd

class Pictures(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        path = self.path.split('?')[0]
        with open(sys.argv[1], 'a') as log: log.write(self.path + '\n')
        port = self.server.server_address[1]
        if path == '/slow': time.sleep(0.5)
        if path == '/missing': return self.send(404, png(4, 4, (255, 0, 0)))
        if path in ('/moved', '/away'):
            self.send_response(302)
            self.send_header('Location', 'http://%s:%d/red' % ('127.0.0.1' if path == '/moved' else 'localhost', port))
            self.send_header('Content-Length', '0')
            self.end_headers()
            return
        if path == '/text': return self.send(200, b'not a picture')
        if path == '/bomb':
            return self.send(200, png(10000, 5100, (255, 0, 0)))     # 51 million pixels in under 1 MB
        if path == '/tiff': return self.send(200, tiff(4, 4))
        if path == '/huge':
            self.send_response(200)
            self.end_headers()     # no length said
            try:
                self.wfile.write(png(40, 20, (255, 0, 0)))     # a good one, and then more
                for _ in range(40): self.wfile.write(b'\0' * (1 << 20))
            except OSError: pass
            return
        if path == '/wide': return self.send(200, png(1500, 1500, (0, 0, 255)))
        self.send(200, png(40, 20, (0, 0, 255) if path == '/blue' else (255, 0, 0)))
    def send(self, code, body, kind='image/png'):
        self.send_response(code)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try: self.wfile.write(body)
        except OSError: pass

s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Pictures)
s.daemon_threads = True
threading.Thread(target=s.serve_forever, daemon=True).start()
print(s.server_address[1], flush=True)
sys.stdin.read()
