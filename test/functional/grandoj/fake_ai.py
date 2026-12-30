#!/usr/bin/env python3
"""Provedor de IA falso (OpenAI-compatible) para os testes.

Sobe em 127.0.0.1 numa porta efêmera, grava a porta em argv[1] e
o estado (contagem, último corpo, presença de Authorization) em
argv[2] como JSON. Modelo fake-erro devolve HTTP 500 ecoando o
cabeçalho de autorização, para provar que o cliente mascara a
chave no erro. Modelo fake-lento segura o streaming, para
cancelamento e timeout.
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port_file, state_file = sys.argv[1], sys.argv[2]
state = {"count": 0, "last_body": None, "auth_present": False,
         "image_parts": 0, "last_text": ""}


def save():
    with open(state_file, "w", encoding="utf-8") as f:
        json.dump(state, f)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        state["count"] += 1
        state["last_body"] = body
        auth = self.headers.get("Authorization") or ""
        state["auth_present"] = auth.startswith("Bearer ") and len(auth) > 7
        save()
        model = body.get("model", "")
        texts, images = [], 0
        for m in body.get("messages", []):
            content = m.get("content", "")
            if isinstance(content, list):
                for part in content:
                    if part.get("type") == "text":
                        texts.append(part.get("text", ""))
                    elif part.get("type") == "image_url":
                        images += 1
                        url = (part.get("image_url") or {}).get("url", "")
                        texts.append("[image_url:" + url[:30] + "]")
            else:
                texts.append(content)
        prompt = "\n".join(texts)
        state["image_parts"] = images
        state["last_text"] = prompt
        save()
        if model == "fake-erro":
            payload = json.dumps({"error": {
                "message": "falha simulada ecoando " + auth}}).encode()
            self.send_response(500)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if "multi-hunk" in prompt:
            lines = ["L1"] + ["linha %d" % i for i in range(2, 10)] + ["L10"]
            parts = ["\n".join(lines)]
        elif "Refatore" in prompt:
            parts = ["local x = 2\n", "return x"]
        elif "Complete o código" in prompt:
            parts = [" + 1"]
        elif "Escreva testes" in prompt:
            parts = ["-- teste gerado\n", "assert(soma(1, 2) == 3)"]
        else:
            parts = ["resposta ", "falsa ", "em partes"]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()

        def send(obj):
            self.wfile.write(("data: " + json.dumps(obj) + "\n\n").encode())
            self.wfile.flush()

        try:
            for part in parts:
                send({"model": model, "choices": [
                    {"delta": {"content": part}}]})
                if model == "fake-lento":
                    time.sleep(30)
                else:
                    time.sleep(0.02)
            send({"model": model, "choices": [], "usage": {
                "prompt_tokens": 11, "completion_tokens": 7,
                "total_tokens": 18, "cost": 0.001}})
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w", encoding="utf-8") as f:
    f.write(str(server.server_address[1]))
save()
server.serve_forever()
