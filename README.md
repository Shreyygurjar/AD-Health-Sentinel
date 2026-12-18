# AD Health Sentinel

A local Active Directory health monitoring dashboard powered by FastAPI, PowerShell telemetry, and a local Ollama LLM (`qwen3.5:9b`).
<img width="1912" height="845" alt="Screenshot 2026-12-18 103442" src="https://github.com/user-attachments/assets/1a6a6723-aa59-4502-9384-24d8b17e763d" />

## Features

- **Live AD Telemetry:** Monitors Domain Controller ports (LDAP 389, Kerberos 88, DNS 53), replication failures, and critical AD Event IDs via PowerShell.
- **Local AI Root Cause Analysis:** Uses Ollama (`qwen3.5:9b` recommended for 16 GB RAM) to analyze failures, cross-check telemetry counts, and generate safe PowerShell/`repadmin`/`dcdiag` commands.
- **Interactive AI Ops Console:** Natural-language chat grounded in live telemetry, rendered with Markdown (`marked.js`) and backed by non-blocking `asyncio.to_thread` calls.
- **CSV Export:** One-click export of current DC statuses and telemetry snapshots.

## Quick Start (16 GB RAM Recommended)

1. Install [Ollama](https://ollama.com/) and Python 3.10+.
2. Clone the repository and launch:

```powershell
git clone https://github.com/Shreyygurjar/AD-Health-Sentinel.git
cd AD-Health-Sentinel
.\Start-Sentinel.bat
```
