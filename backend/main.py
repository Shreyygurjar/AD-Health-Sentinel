from fastapi.responses import HTMLResponse, StreamingResponse, FileResponse
import os
import subprocess
import asyncio
import csv
import io
import json
from pathlib import Path
from typing import List
from fastapi import FastAPI, WebSocket, WebSocketDisconnect

from pydantic import BaseModel
from ollama_engine import OllamaEngine

app = FastAPI(title="AD Health Sentinel")
engine = OllamaEngine()

ROOT_DIR = Path(__file__).resolve().parent.parent
FRONTEND_FILE = ROOT_DIR / "frontend" / "index.html"

latest_state = {
    "Timestamp": "Awaiting first collector cycle...",
    "Mode": "INITIALIZING",
    "DCStatus": [],
    "ReplicationFailures": [],
    "DiagnosticChecks": [],
    "CriticalEvents": [],
    "AutoDiagnosis": "Waiting for collector telemetry..."
}

class WebSocketManager:
    def __init__(self):
        self.connections: List[WebSocket] = []

    async def connect(self, ws: WebSocket):
        await ws.accept()
        self.connections.append(ws)
        await ws.send_text(json.dumps({"type": "state_update", "data": latest_state}))

    def disconnect(self, ws: WebSocket):
        if ws in self.connections:
            self.connections.remove(ws)

    async def broadcast(self, message: dict):
        for ws in list(self.connections):
            try:
                await ws.send_text(json.dumps(message))
            except Exception:
                self.disconnect(ws)

ws_manager = WebSocketManager()

@app.get("/", response_class=HTMLResponse)
async def serve_ui():
    with open(FRONTEND_FILE, "r", encoding="utf-8") as f:
        return HTMLResponse(f.read())

@app.post("/ingest")
async def ingest_telemetry(payload: dict):
    global latest_state
    diagnosis = await asyncio.to_thread(engine.analyze_telemetry, payload)
    payload["AutoDiagnosis"] = diagnosis
    latest_state = payload
    await ws_manager.broadcast({"type": "state_update", "data": latest_state})
    return {"status": "ingested"}

class AdminQuery(BaseModel):
    prompt: str

@app.post("/ask")
async def ask_ai(query: AdminQuery):
    reply = await asyncio.to_thread(engine.answer_admin_command, query.prompt, latest_state)
    return {"reply": reply}

@app.websocket("/ws")
async def websocket_endpoint(ws: WebSocket):
    await ws_manager.connect(ws)
    try:
        while True:
            await ws.receive_text()
    except WebSocketDisconnect:
        ws_manager.disconnect(ws)
        
@app.get("/export/csv")
async def export_csv():
    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(["Timestamp", "Mode", "Category", "DomainController", "Item", "Status_or_Error", "Details"])

    ts = latest_state.get("Timestamp", "")
    mode = latest_state.get("Mode", "")

    for dc in latest_state.get("DCStatus", []):
        writer.writerow([
            ts, mode, "DC_Status", dc.get("DC", ""), dc.get("Role", ""),
            f"LDAP:{dc.get('LDAP_389')} KRB:{dc.get('Kerberos_88')} DNS:{dc.get('DNS_53')}", ""
        ])

    for rep in latest_state.get("ReplicationFailures", []):
        writer.writerow([
            ts, mode, "Replication_Failure", rep.get("Server", ""), rep.get("Partner", ""),
            rep.get("LastError", ""), f"Failures: {rep.get('FailureCount')} since {rep.get('FirstFailureTime')}"
        ])

    for diag in latest_state.get("DiagnosticChecks", []):
        writer.writerow([
            ts, mode, "Diagnostic_Check", diag.get("DC", ""), diag.get("Test", ""),
            diag.get("Status", ""), ""
        ])

    for ev in latest_state.get("CriticalEvents", []):
        writer.writerow([
            ts, mode, "Critical_Event", ev.get("DC", ""), f"Event {ev.get('Id', '')}",
            ev.get("ProviderName", ""), ev.get("Message", "")
        ])

    output.seek(0)
    return StreamingResponse(
        iter([output.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=AD_Health_Report.csv"}
    )       
@app.post("/shutdown")
def shutdown_sentinel():
    root_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    stop_script = os.path.join(root_dir, "Stop-Sentinel.bat")
    if os.path.exists(stop_script):
        subprocess.Popen(["cmd", "/c", stop_script], creationflags=subprocess.CREATE_NEW_CONSOLE)
        return {"status": "stopping"}
    return {"status": "error", "message": "Stop-Sentinel.bat not found"}
@app.get("/marked.min.js")
def get_marked_js():
    js_path = Path(__file__).parent.parent / "frontend" / "marked.min.js"
    return FileResponse(js_path, media_type="application/javascript")