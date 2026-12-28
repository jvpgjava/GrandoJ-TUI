#!/usr/bin/env python3
"""Adaptador DAP falso para testes: fala o protocolo de verdade."""
import json
import sys

seq = 0


def send(msg):
    global seq
    seq += 1
    msg["seq"] = seq
    body = json.dumps(msg).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    sys.stdout.buffer.flush()


def respond(req, body=None, success=True, message=None):
    msg = {"type": "response", "request_seq": req["seq"],
           "command": req["command"], "success": success}
    if body is not None:
        msg["body"] = body
    if message:
        msg["message"] = message
    send(msg)


def event(name, body=None):
    msg = {"type": "event", "event": name}
    if body is not None:
        msg["body"] = body
    send(msg)


breakpoints = {}
program = ""


def main():
    global program
    while True:
        headers = {}
        while True:
            line = sys.stdin.buffer.readline()
            if not line:
                return
            line = line.strip()
            if not line:
                break
            key, _, value = line.partition(b":")
            headers[key.strip().lower()] = value.strip()
        length = int(headers.get(b"content-length", b"0"))
        if length == 0:
            continue
        req = json.loads(sys.stdin.buffer.read(length))
        cmd = req["command"]
        args = req.get("arguments") or {}
        if cmd == "initialize":
            respond(req, {"supportsConfigurationDoneRequest": True})
        elif cmd in ("launch", "attach"):
            program = args.get("program", "")
            respond(req, {})
            event("initialized", {})
        elif cmd == "setBreakpoints":
            source = args.get("source", {}).get("path", "")
            bps = args.get("breakpoints", [])
            breakpoints[source] = bps
            respond(req, {"breakpoints": [
                {"verified": True, "line": b["line"]} for b in bps]})
        elif cmd == "configurationDone":
            respond(req, {})
            event("output", {"category": "stdout",
                             "output": "programa de teste rodando\n"})
            event("stopped", {"reason": "breakpoint", "threadId": 1,
                              "allThreadsStopped": True})
        elif cmd == "threads":
            respond(req, {"threads": [{"id": 1, "name": "main"}]})
        elif cmd == "stackTrace":
            line = 3
            for bps in breakpoints.values():
                if bps:
                    line = bps[0]["line"]
            respond(req, {"stackFrames": [{
                "id": 10, "name": "main", "line": line, "column": 1,
                "source": {"path": program, "name": "app.py"}}],
                "totalFrames": 1})
        elif cmd == "scopes":
            respond(req, {"scopes": [
                {"name": "Locais", "variablesReference": 100}]})
        elif cmd == "variables":
            respond(req, {"variables": [
                {"name": "total", "value": "42", "type": "int"},
                {"name": "segredo", "value": "nao-persistir", "type": "str"}]})
        elif cmd == "evaluate":
            expr = args.get("expression", "")
            respond(req, {"result": "42" if expr == "total" else "ok",
                          "variablesReference": 0})
        elif cmd in ("next", "stepIn", "stepOut"):
            respond(req, {})
            event("stopped", {"reason": "step", "threadId": 1,
                              "allThreadsStopped": True})
        elif cmd == "continue":
            respond(req, {"allThreadsContinued": True})
            event("terminated", {})
            event("exited", {"exitCode": 0})
        elif cmd == "pause":
            respond(req, {})
            event("stopped", {"reason": "pause", "threadId": 1})
        elif cmd == "disconnect":
            respond(req, {})
            return
        else:
            respond(req, {}, success=False, message="desconhecido: " + cmd)


if __name__ == "__main__":
    main()
