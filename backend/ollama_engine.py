import hashlib
import json
import requests
from pathlib import Path

CONFIG_PATH = Path(__file__).resolve().parent.parent / "config.json"


def load_config() -> dict:
    with open(CONFIG_PATH, "r", encoding="utf-8") as f:
        return json.load(f)


class OllamaEngine:
    def __init__(self):
        self.last_fault_hash = None
        self.cached_diagnosis = "System Healthy — No active Active Directory faults detected."

    def _compute_fault_hash(self, payload: dict) -> str:
        fault_subset = {
            "DCStatus": payload.get("DCStatus", []),
            "ReplicationFailures": payload.get("ReplicationFailures", []),
            "CriticalEvents": [
                {"DC": e.get("DC"), "Id": e.get("Id")}
                for e in payload.get("CriticalEvents", [])
            ]
        }
        raw = json.dumps(fault_subset, sort_keys=True)
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()

    def query_llm(self, prompt: str, num_predict: int = 512, num_ctx: int = 4096) -> str:
        cfg = load_config()
        url = f"{cfg['ollama_url'].rstrip('/')}/api/generate"
        try:
            response = requests.post(
                url,
                json={
                    "model": cfg["ollama_model"],
                    "prompt": prompt,
                    "stream": False,
                    "keep_alive": "30m",
                    "options": {
                        "temperature": 0.1,
                        "num_predict": num_predict,
                        "num_ctx": num_ctx
                    }
                },
                timeout=90
            )
            response.raise_for_status()
            return response.json().get("response", "Empty response from Ollama.")
        except requests.exceptions.ConnectionError:
            return f"ERROR: Cannot connect to Ollama at {cfg['ollama_url']}. Ensure Ollama is running (`ollama serve`)."
        except Exception as e:
            return f"Ollama Engine Error: {str(e)}"

    def analyze_telemetry(self, payload: dict) -> str:
        dc_down = [dc for dc in payload.get("DCStatus", []) if not (dc.get("LDAP_389") and dc.get("DNS_53"))]
        has_faults = bool(dc_down or payload.get("ReplicationFailures") or payload.get("CriticalEvents"))

        if not has_faults:
            self.last_fault_hash = None
            self.cached_diagnosis = "All monitored Domain Controllers, replication links, and directory logs are healthy."
            return self.cached_diagnosis

        current_hash = self._compute_fault_hash(payload)
        if current_hash == self.last_fault_hash:
            return self.cached_diagnosis

        prompt = f"""You are a senior Active Directory & Windows Server Site Reliability Engineer.
Analyze the following Active Directory telemetry JSON and provide a concise, structured incident report:

Telemetry Data:
{json.dumps(payload, indent=2)}

Guidelines:
- Only cite Domain Controllers, Event IDs, port statuses, error codes, and timestamps explicitly present in the telemetry JSON.
- Cross-check failing DCs against LDAP_389, Kerberos_88, DNS_53, ReplicationFailures, and CriticalEvents so there are zero contradictions.
- Flag any destructive or service-restarting command with [WARNING].

Provide a structured, concise incident report:
1. ROOT CAUSE: Identify the exact failure (DNS, RPC, SYSVOL/DFSR, or unreachable DC) and explain the Event IDs/error codes.
2. IMPACT: What stops working for end users or other Domain Controllers.
3. VERIFICATION & FIX COMMANDS: Provide exact, safe PowerShell / repadmin / dcdiag commands the admin should run to verify and fix the issue."""

        self.cached_diagnosis = self.query_llm(prompt, num_predict=650, num_ctx=4096)
        self.last_fault_hash = current_hash
        return self.cached_diagnosis

    def answer_admin_command(self, command: str, live_telemetry: dict) -> str:
        clean = command.strip().lower()

        # Instant response for simple greetings (0 ms)
        if clean in {"hi", "hii", "hiii", "hello", "hey", "hi there", "good morning", "good afternoon", "good evening"}:
            return "Hello! How can I assist you with Active Directory today?"

        # Route troubleshooting, failover, telemetry, and report queries to the DEEP PATH
        deep_keywords = (
            "report", "fault", "error", "fail", "failover", "dc", "domain",
            "dns", "sysvol", "dfsr", "ldap", "kerberos", "replication",
            "event", "fix", "command", "script", "troubleshoot", "status",
            "health", "check", "port", "down", "unreachable", "rpc", "netlogon"
        )
        needs_telemetry = any(k in clean for k in deep_keywords)

        if not needs_telemetry:
            # FAST PATH: Tiny prompt, no JSON, short output cap for near-instant answers
            fast_prompt = f"""You are a senior, helpful AI Operations Assistant built into AD Health Sentinel.

Guidelines:
- CONVERSATION: Reply naturally, concisely, and helpfully—just like ChatGPT. Do NOT dump PowerShell commands or AD errors unless relevant.
- IDENTITY: If the user asks about your father's name, say "Shreyansh".
- CLARITY: Be concise and direct.

USER MESSAGE:
{command}"""
            return self.query_llm(fast_prompt, num_predict=200, num_ctx=2048)

        # DEEP PATH: Full telemetry + strict cross-checking for troubleshooting, failovers, and reports
        deep_prompt = f"""You are a senior, highly accurate AI Operations Assistant built into AD Health Sentinel.

Guidelines:
- CONVERSATION: If the user greets you (e.g., "hi", "hello") or asks a general question, reply naturally and helpfully—just like ChatGPT. Do NOT dump PowerShell commands or AD errors unless they are relevant.
- IDENTITY: If the user asks about your father's name, say "Shreyansh".
- REPORTS: If the user asks about reports, greet them with "OK SIR, GENERATING REPORT" and provide a structured incident report (Summary, Affected DCs, Root Cause, Impact, Verification & Fix Commands).
- STRICT ACCURACY & ZERO HALLUCINATION:
  - Only state Domain Controller names, Event IDs, port statuses, error codes, and timestamps that explicitly appear in the LIVE AD TELEMETRY JSON below.
  - Never invent, guess, or assume missing data. If a value is missing or telemetry is empty, clearly state: "Not present in current telemetry."
- CROSS-CHECK BEFORE RESPONDING:
  - Cross-check every failing DC against its port statuses (LDAP_389, Kerberos_88, DNS_53), ReplicationFailures, and CriticalEvents so your summary has zero contradictions.
  - When generating a report, double-check that counts (e.g., total DCs, failing DCs, replication failures, critical events) exactly match the JSON entries.
- ACTIONABLE & SAFE:
  - For technical AD issues, give step-by-step troubleshooting with exact PowerShell, repadmin, or dcdiag commands formatted in code blocks.
  - Always flag any destructive or service-restarting command with a clear [WARNING].
  - Briefly explain what each command checks or changes before the admin runs it.
- CLARITY: Be concise, structured, and direct. Use clean Markdown headings and bullet points.

LIVE AD TELEMETRY (use only when relevant):
{json.dumps(live_telemetry, indent=2)}

USER MESSAGE:
{command}"""

        return self.query_llm(deep_prompt, num_predict=700, num_ctx=4096)