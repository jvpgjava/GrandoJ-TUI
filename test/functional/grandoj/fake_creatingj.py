#!/usr/bin/env python3
"""CreatingJ falso no contrato real: login, conversa/SSE
(projectId/assistantMode/routingPreference AUTO|FAST|QUALITY|
PRIVATE; modelId/providerId no COMPLETED só quando o
conteúdo pede "com-modelo", para o caminho sem campo seguir
testado nos outros specs), cota (usedTokens/remainingTokens/
usedRequests/remainingRequests/recentRecords), projetos e
agente (goal/workspaceFiles/includeProjectRag/ragTopK,
propostas toolName/targetPath/commandText/rationale/
policyDecision/policyReason/approvalStatus/stepIndex,
decisão {action: APPROVE|REJECT}). Campo inventado é recusado."""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port_file, state_file = sys.argv[1], sys.argv[2]
state = {"count": 0, "paths": [], "auth_present": False, "last_body": None,
         "last_chat_body": None, "last_agent_body": None,
         "last_attachments": [], "decisions": [],
         "projects": [{"id": "proj-1", "name": "Projeto Existente"}]}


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

    def do_GET(self):
        state["count"] += 1
        state["paths"].append(self.path)
        auth = self.headers.get("Authorization") or ""
        state["auth_present"] = auth.startswith("Bearer token-falso")
        save()
        if not state["auth_present"]:
            self.reply(401, {"title": "Não autenticado"})
            return
        if self.path == "/api/v1/usage/me":
            self.reply(200, {
                "usedTokens": 1200, "remainingTokens": 48800,
                "usedRequests": 3, "remainingRequests": 97,
                "recentRecords": [{}, {}],
            })
            return
        if self.path.startswith("/api/v1/conversations?"):
            self.reply(200, {"items": [{
                "id": "conv-1", "title": "Conversa de teste",
                "modelId": "modelo-padrao",
                "createdAt": "2026-12-29T10:00:00Z",
                "updatedAt": "2026-12-29T10:05:00Z"}],
                "page": 0, "size": 30, "totalElements": 1})
            return
        if self.path == "/api/v1/conversations/conv-1":
            self.reply(200, {
                "conversation": {"id": "conv-1",
                    "title": "Conversa de teste"},
                "messages": [
                    {"id": "m1", "role": "USER",
                     "content": "pergunta anterior",
                     "sequenceNum": 1},
                    {"id": "m2", "role": "ASSISTANT",
                     "content": "resposta anterior",
                     "sequenceNum": 2}],
                "generations": []})
            return
        if self.path == "/api/v1/projects":
            self.reply(200, {"items": state["projects"]})
            return
        self.reply(404, {"title": "Não encontrado"})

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
            if "modelPreference" in body:
                self.reply(400, {"title": "modelPreference fora do contrato"})
                return
            if body.get("routingPreference") not in (
                    None, "AUTO", "FAST", "QUALITY", "PRIVATE"):
                self.reply(400, {"title": "routingPreference fora do contrato"})
                return
            state["last_chat_body"] = body
            save()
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
            if "com-modelo" in str(body.get("content", "")):
                events[-1]["modelId"] = "modelo-falso-1"
                events[-1]["providerId"] = "provedor-falso"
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
        if self.path == "/api/v1/projects":
            project = {"id": "proj-%d" % (len(state["projects"]) + 1),
                       "name": body.get("name") or "sem nome"}
            state["projects"].append(project)
            save()
            self.reply(201, project)
            return
        if self.path.endswith("/agent/runs"):
            # contrato real: campo inventado (instruction,
            # contextFiles, assistantMode...) é recusado
            if set(body) != {"goal", "workspaceFiles",
                             "includeProjectRag", "ragTopK"}:
                self.reply(400, {"title": "payload fora do contrato"})
                return
            state["last_agent_body"] = body
            save()
            goal = str(body.get("goal") or "")
            command = "rm -rf ." if "perigoso" in goal else "npm test"

            def proposal(pid, step, tool, target, cmd, why):
                return {"id": pid, "stepIndex": step,
                        "toolName": tool, "targetPath": target,
                        "commandText": cmd, "rationale": why,
                        "policyDecision": "REQUIRES_CONFIRMATION",
                        "policyReason": "execução local confirmada",
                        "approvalStatus": "PENDING"}

            proposals = [
                proposal("p1", 1, "RUN_COMMAND", "", command,
                         "rodar a suíte do projeto"),
                proposal("p2", 2, "READ_FILE", "nota.txt", "",
                         "ler a nota do workspace"),
                proposal("p3", 3, "SEARCH_CODE", ".", "conteudo",
                         "achar onde o conteúdo aparece"),
                proposal("p4", 4, "WRITE_FILE", "novo.txt", "",
                         "criar arquivo novo"),
                proposal("p5", 5, "E2E_RUN", "login", "",
                         "cenário de login de ponta a ponta"),
                proposal("p6", 6, "BROWSER_TEST",
                         "http://localhost:3000", "",
                         "conferir a tela inicial"),
                proposal("p7", 7, "DESKTOP_ACTION", "windows", "",
                         "listar janelas abertas"),
                proposal("p8", 8, "PERFORMANCE", "carga.js",
                         "k6 run carga.js", "medir carga"),
            ]
            # fora de ordem de propósito: quem ordena é o
            # stepIndex, não a ordem do JSON
            proposals.reverse()
            self.reply(201, {
                "id": "run-1", "status": "PLANNED",
                "proposals": proposals,
            })
            return
        if "/proposals/" in self.path and \
                self.path.endswith("/decision"):
            if set(body) != {"action"} or \
                    body.get("action") not in ("APPROVE", "REJECT"):
                self.reply(400, {"title": "decisão fora do contrato"})
                return
            state["decisions"].append(
                {"path": self.path, "body": body})
            save()
            self.reply(200, {"ok": True})
            return
        if self.path.endswith("/cancel"):
            self.reply(200, {"status": "CANCELLED"})
            return
        self.reply(404, {"title": "Não encontrado"})


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w", encoding="utf-8") as f:
    f.write(str(server.server_address[1]))
save()
server.serve_forever()
