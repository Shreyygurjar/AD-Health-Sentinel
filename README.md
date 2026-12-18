# AD Health Sentinel

A local Active Directory health monitoring dashboard powered by FastAPI, PowerShell telemetry, and a local Ollama LLM (`qwen3.5:9b`).
<img width="1912" height="845" alt="Screenshot 2026-12-18 103442" src="https://github.com/user-attachments/assets/1a6a6723-aa59-4502-9384-24d8b17e763d" />

## Features

- **Live AD Telemetry:** Monitors Domain Controller ports (LDAP 389, Kerberos 88, DNS 53), replication failures, and critical AD Event IDs via PowerShell.
- **Local AI Root Cause Analysis:** Uses Ollama (`qwen3.5:9b` recommended for 16 GB RAM) to analyze failures, cross-check telemetry counts, and generate safe PowerShell/`repadmin`/`dcdiag` commands.
- **Interactive AI Ops Console:** Natural-language chat grounded in live telemetry, rendered with Markdown (`marked.js`) and backed by non-blocking `asyncio.to_thread` calls.
- **CSV Export:** One-click export of current DC statuses and telemetry snapshots.
- ![Python](https://img.shields.io/badge/Python-3776AB?style=for-the-badge&logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-009688?style=for-the-badge&logo=fastapi&logoColor=white)
![PowerShell](https://img.shields.io/badge/PowerShell-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![Ollama](https://img.shields.io/badge/Ollama-000000?style=for-the-badge&logo=ollama&logoColor=white)
![Windows Server](https://img.shields.io/badge/Windows_Server-0078D6?style=for-the-badge&logo=windows&logoColor=white)
### Tech Stack

![Tech Stack](https://skillicons.dev/icons?i=python,fastapi,powershell,html,js,windows,git,github)
[![Typing SVG](https://readme-typing-svg.demolab.com?font=Fira+Code&weight=600&size=22&pause=1000&color=38BDF8&center=true&vCenter=true&width=550&lines=Cloud+Support+%26+Azure+Administrator;AZ-104+Certified;Building+DevOps+%26+AI+Ops+Tools)](https://git.io/typing-svg)
### Skills & Tools

![Skills](https://skillicons.dev/icons?i=azure,aws,docker,kubernetes,terraform,jenkins,githubactions,linux,git,python,powershell,vscode)
## Quick Start (16 GB RAM Recommended)

1. Install [Ollama](https://ollama.com/) and Python 3.10+.
2. Clone the repository and launch:

```powershell
git clone https://github.com/Shreyygurjar/AD-Health-Sentinel.git
cd AD-Health-Sentinel
.\Start-Sentinel.bat
```
