#!/usr/bin/env python3
"""CreatingJ falso para os testes: login, conversa e SSE."""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port_file, state_file = sys.argv[1], sys.argv[2]
state = {"count": 0, "paths": [], "auth_present": False, "last_body": None,
         "last_attachments": []}


def save():
    with open(state_file, "w", encoding="utf-8") as f:
        json.dump(state, f)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, payload):
        data = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        state["count"] += 1
        state["paths"].append(self.path)
        # contrato de anexos: registra metadados e valida base64,
        # sem guardar megabytes no arquivo de estado
        import base64 as _b64
        meta = []
        for att in body.get("attachments") or []:
            raw = _b64.b64decode(att.get("dataBase64") or "",
                                 validate=True)
            meta.append({"name": att.get("name"),
                         "mime": att.get("mime"),
                         "bytes": len(raw),
                         "head": list(raw[:8])})
            att["dataBase64"] = "<base64 %d chars>" % len(
                att.get("dataBase64") or "")
        state["last_attachments"] = meta
        state["last_body"] = body
        auth = self.headers.get("Authorization") or ""
        state["auth_present"] = auth == "Bearer token-falso-de-teste"
        save()
        if self.path == "/api/v1/auth/login":
            if body.get("email") == "joao@creatingj.dev" \
                    and body.get("password") == "senha-falsa":
                self.reply(200, {
                    "accessToken": "token-falso-de-teste",
                    "tokenType": "Bearer",
                    "expiresAt": "2999-01-01T00:00:00Z",
                    "email": "joao@creatingj.dev",
                    "roles": ["MEMBER"],
                })
            else:
                self.reply(401, {"title": "Credenciais inválidas"})
            return
        if self.path == "/api/v1/auth/logout":
            self.reply(204, {})
            return
        if not state["auth_present"]:
            self.reply(401, {"title": "Não autenticado"})
            return
        if self.path == "/api/v1/conversations":
            self.reply(201, {
                "id": "conv-1", "title": body.get("title", ""),
                "modelId": body.get("modelId") or "modelo-padrao",
            })
            return
        if self.path == "/api/v1/conversations/conv-1/messages/stream":
            events = [
                {"generationId": "gen-1", "status": "STARTED"},
                {"generationId": "gen-1", "status": "DELTA",
                 "delta": "Resposta "},
                {"generationId": "gen-1", "status": "DELTA",
                 "delta": "CreatingJ"},
                {"generationId": "gen-1", "status": "COMPLETED",
                 "promptTokens": 10, "completionTokens": 2,
                 "totalTokens": 12},
            ]
            if "demora" in str(body.get("content", "")):
                time.sleep(3)
            data = "".join(
                "data: " + json.dumps(e) + "\n\n" for e in events).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        self.reply(404, {"title": "Não encontrado"})


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w", encoding="utf-8") as f:
    f.write(str(server.server_address[1]))
save()
server.serve_forever()
