#!/usr/bin/env python3
"""Servidor LSP falso de teste: JSON-RPC mínimo sobre stdio."""
import json
import sys


def send(payload):
    body = json.dumps(payload).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    sys.stdout.buffer.flush()


def read_message():
    length = None
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        line = line.strip()
        if not line:
            break
        if line.lower().startswith(b"content-length:"):
            length = int(line.split(b":", 1)[1])
    if length is None:
        return None
    return json.loads(sys.stdin.buffer.read(length))


documents = {}

while True:
    msg = read_message()
    if msg is None:
        break
    method = msg.get("method", "")
    msg_id = msg.get("id")
    params = msg.get("params") or {}

    if method == "initialize":
        send({"jsonrpc": "2.0", "id": msg_id, "result": {"capabilities": {
            "textDocumentSync": 1,
            "definitionProvider": True,
            "referencesProvider": True,
            "renameProvider": {"prepareProvider": True},
            "codeActionProvider": True,
            "hoverProvider": True,
            "signatureHelpProvider": {"triggerCharacters": ["("]},
            "documentSymbolProvider": True,
            "workspaceSymbolProvider": True,
            "completionProvider": {},
            "documentFormattingProvider": True,
        }}})
    elif method == "textDocument/didOpen":
        doc = params["textDocument"]
        documents[doc["uri"]] = doc["text"]
        send({"jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": {
            "uri": doc["uri"],
            "diagnostics": [{
                "range": {"start": {"line": 1, "character": 2},
                          "end": {"line": 1, "character": 8}},
                "severity": 2,
                "source": "fake-lsp",
                "message": "aviso de teste do servidor falso",
            }],
        }})
    elif method == "textDocument/didChange":
        uri = params["textDocument"]["uri"]
        if params.get("contentChanges"):
            documents[uri] = params["contentChanges"][-1].get("text", documents.get(uri, ""))
    elif method == "textDocument/definition":
        uri = params["textDocument"]["uri"]
        send({"jsonrpc": "2.0", "id": msg_id, "result": [{
            "uri": uri,
            "range": {"start": {"line": 0, "character": 13},
                      "end": {"line": 0, "character": 17}},
        }]})
    elif method == "textDocument/references":
        uri = params["textDocument"]["uri"]
        send({"jsonrpc": "2.0", "id": msg_id, "result": [
            {"uri": uri, "range": {"start": {"line": 0, "character": 13},
                                   "end": {"line": 0, "character": 17}}},
            {"uri": uri, "range": {"start": {"line": 2, "character": 4},
                                   "end": {"line": 2, "character": 8}}},
        ]})
    elif method == "textDocument/rename":
        uri = params["textDocument"]["uri"]
        new_name = params["newName"]
        edits = []
        for lnum, line in enumerate(documents.get(uri, "").splitlines()):
            start = 0
            while True:
                col = line.find("Main", start)
                if col < 0:
                    break
                edits.append({
                    "range": {"start": {"line": lnum, "character": col},
                              "end": {"line": lnum, "character": col + 4}},
                    "newText": new_name,
                })
                start = col + 4
        send({"jsonrpc": "2.0", "id": msg_id, "result": {"changes": {uri: edits}}})
    elif method == "textDocument/codeAction":
        uri = params["textDocument"]["uri"]
        send({"jsonrpc": "2.0", "id": msg_id, "result": [{
            "title": "Adicionar comentário de teste",
            "kind": "quickfix",
            "edit": {"changes": {uri: [{
                "range": {"start": {"line": 0, "character": 0},
                          "end": {"line": 0, "character": 0}},
                "newText": "// corrigido\n",
            }]}},
        }]})
    elif method == "textDocument/hover":
        send({"jsonrpc": "2.0", "id": msg_id, "result": {
            "contents": {"kind": "markdown", "value": "classe **Main** de teste"}}})
    elif method == "textDocument/documentSymbol":
        send({"jsonrpc": "2.0", "id": msg_id, "result": [{
            "name": "Main", "kind": 5, "detail": "classe",
            "range": {"start": {"line": 0, "character": 0},
                      "end": {"line": 3, "character": 1}},
            "selectionRange": {"start": {"line": 0, "character": 13},
                               "end": {"line": 0, "character": 17}},
            "children": [{
                "name": "main", "kind": 6, "detail": "método",
                "range": {"start": {"line": 1, "character": 2},
                          "end": {"line": 2, "character": 3}},
                "selectionRange": {"start": {"line": 1, "character": 21},
                                   "end": {"line": 1, "character": 25}},
            }],
        }]})
    elif method == "workspace/symbol":
        query = (params.get("query") or "").lower()
        symbols = []
        for uri in documents:
            if "main" in query:
                symbols.append({
                    "name": "Main", "kind": 5,
                    "location": {"uri": uri, "range": {
                        "start": {"line": 0, "character": 13},
                        "end": {"line": 0, "character": 17}}},
                })
        send({"jsonrpc": "2.0", "id": msg_id, "result": symbols})
    elif method == "textDocument/completion":
        send({"jsonrpc": "2.0", "id": msg_id, "result": [
            {"label": "println", "kind": 2},
            {"label": "print", "kind": 2},
        ]})
    elif method == "shutdown":
        send({"jsonrpc": "2.0", "id": msg_id, "result": None})
    elif method == "exit":
        break
    elif msg_id is not None:
        send({"jsonrpc": "2.0", "id": msg_id, "result": None})
