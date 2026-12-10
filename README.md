<div align="center">
  <img src="assets/blackbug-banner.svg" alt="BLACKBUG — Security Toolkit Installer" width="100%" />
  <br />
  <p><strong>A single Bash entry point for setting up a broad web and network security toolkit.</strong></p>
  <p>
    <a href="https://github.com/BlackRootSec/blackbug/actions/workflows/validate.yml"><img alt="Validation" src="https://github.com/BlackRootSec/blackbug/actions/workflows/validate.yml/badge.svg" /></a>
    <a href="https://github.com/BlackRootSec/blackbug/stargazers"><img alt="Stars" src="https://img.shields.io/github/stars/BlackRootSec/blackbug?style=flat&color=8bd5e1" /></a>
    <a href="https://github.com/BlackRootSec/blackbug/issues"><img alt="Issues" src="https://img.shields.io/github/issues/BlackRootSec/blackbug?style=flat&color=b7f36b" /></a>
    <img alt="Bash" src="https://img.shields.io/badge/shell-Bash-1f425f?logo=gnubash&logoColor=white" />
    <img alt="Primary platform" src="https://img.shields.io/badge/primary%20platform-Kali%20Linux-557C94" />
  </p>
  <p><em>Built and maintained by <a href="https://github.com/BlackRootSec">BlackRootSec</a>.</em></p>
</div>

---

## What is BLACKBUG?

BLACKBUG is an automation script that installs and organizes a collection of third-party tools commonly used for **authorized security assessments, bug-bounty workflows, web application testing, and network reconnaissance**. It is an installer/bootstrapping script; it does not automatically scan a target when installation finishes.

The project groups setup tasks into functional areas and records individual installation failures so the rest of the installation can continue.

> [!IMPORTANT]
> **Use only on systems you own or administer, and test only targets for which you have explicit written authorization.** Some installed tools can generate intrusive traffic or modify remote application state. You are responsible for the tools you choose to run and for staying within the approved scope.

## At a glance

| Area | What the installer sets up |
|---|---|
| Asset discovery | Subdomain enumeration, DNS resolution, certificate and relationship discovery |
| Web mapping | HTTP probing, crawling, JavaScript and technology discovery |
| Network | Network scanners and service-discovery helpers |
| Web testing | Parameter discovery, fuzzing, LFI, open redirect, SSRF, request-smuggling and SSTI utilities |
| Vulnerability testing | XSS, SQL injection, CMS and general vulnerability-scanning tools |
| Exposure review | Git repository hunting, sensitive-data discovery and useful analysis utilities |
| Data | Wordlists and supporting command-line utilities |

The exact third-party tool set can change upstream. The script installs many projects from their current upstream Git branches/releases and Go `@latest` versions; it does not pin every dependency to a reproducible version.

## Platform support

| Environment | Status | Practical recommendation |
|---|---|---|
| Kali Linux (x86_64) | **Primary target** | Run natively in a dedicated VM or lab machine. |
| Debian / Ubuntu (x86_64) | Best-effort | Likely compatible with the APT-based setup, but individual tools may fail or behave differently. |
| Kali / Ubuntu on WSL 2 | Best-effort | Run inside the Linux distribution terminal, not PowerShell. |
| Other Linux distributions | Not directly supported | Use a Kali/Debian VM; package-manager commands are APT-specific. |
| Windows (native) | Not supported | Use WSL 2 or a Kali/Debian virtual machine. |
| macOS (native) | Not supported | Use an ARM64/x86_64 Linux VM. Some bundled binary downloads are amd64-only. |
| Docker / Podman | Not recommended as the normal install path | A full VM is more predictable for network tooling and system-level changes. |
| Android / Termux / iOS / BSD | Not supported | Use a supported Linux VM or a separate lab host. |

See the [platform guide](docs/PLATFORMS.md) for step-by-step commands and limitations.

## Quick start — Kali Linux

Run this in a fresh Kali Linux installation or a disposable VM snapshot. The installer needs root privileges and makes system-wide changes.

```bash
sudo apt update
sudo apt install -y git ca-certificates bash

git clone https://github.com/BlackRootSec/blackbug.git
cd blackbug
chmod +x blackbug.sh

# Check the script before installing anything:
bash -n ./blackbug.sh
./blackbug.sh -h

# Start the full installation:
sudo ./blackbug.sh
```

The full run can take a long time and needs network access. It may install a substantial number of packages, clone third-party repositories, build Go tools, and download wordlists. Keep the terminal open until it exits.

### If you already downloaded the script

```bash
chmod +x blackbug.sh
bash -n ./blackbug.sh
./blackbug.sh -h
sudo ./blackbug.sh
```

## Commands

| Command | Purpose |
|---|---|
| `sudo ./blackbug.sh` | Run the complete installation workflow. |
| `./blackbug.sh -h` | Show help and available options. This option does not need root. |
| `./blackbug.sh -f` | Display the last run's failed-tool summary. |
| `sudo ./blackbug.sh -p` | Publish/copy eligible Go and pipx binaries into `/usr/local/bin`. |

After an installation, inspect failures with:

```bash
./blackbug.sh -f
```

Detailed per-tool output is stored under `/root/OK-VPS/logs/installation/`.

## Configuration and API credentials

The script can use `SHODAN_API_KEY` to initialize the Shodan CLI when it is installed. The help text also mentions Censys and VirusTotal-related environment variables, but the current script does not automatically initialize every service from those variables. Configure each third-party tool according to its own current documentation. Knoxnl requires separate configuration.

Example for a one-time run (replace the placeholder locally; never commit a real key):

```bash
export SHODAN_API_KEY='REPLACE_WITH_YOUR_KEY'
sudo --preserve-env=SHODAN_API_KEY ./blackbug.sh
unset SHODAN_API_KEY
```

Do not place API keys in this repository, shell history, screenshots, issue reports, or public logs. Review `docs/PLATFORMS.md` and `SECURITY.md` before running the installer.

## What the installer changes

The current script:

- Requires an effective UID of `0` for the main installation and `-p` operation.
- Uses `apt-get` / `apt` to install system packages.
- Creates directories under `/root/OK-VPS/`, `/root/wordlist/`, and `/root/templates/`.
- Installs binaries or symlinks in `/usr/local/bin/` and uses `/root/go/bin/` for Go tools.
- Adds a managed BLACKBUG PATH block to `/root/.bashrc`.
- Can replace `/usr/local/go` after downloading and verifying the official Go archive checksum.
- Clones third-party projects and downloads tool data from their upstream sources.

There is no dry-run or uninstall mode in the current script. Use a VM snapshot or a clean lab system so you can roll back system changes.

## Validation

The repository's automated check is intentionally non-invasive: it checks Bash syntax and verifies the help path. It does **not** execute the installation or validate every external tool's current availability.

```bash
bash -n ./blackbug.sh
./tests/smoke-test.sh
```

## Documentation

- [Platform-by-platform installation guide](docs/PLATFORMS.md)
- [Create the GitHub repository and push this project](docs/GITHUB_PUBLISH.md)
- [Troubleshooting and logs](docs/TROUBLESHOOTING.md)
- [Security policy and safe-use requirements](SECURITY.md)
- [Contributing](CONTRIBUTING.md)

## Third-party software and licensing

BLACKBUG downloads and installs software maintained by independent third parties. Those projects retain their own names, copyrights, and licenses. Review their terms before use or redistribution. BLACKBUG itself currently has **no license file**; no permission to redistribute or modify this repository should be inferred until its maintainer adds a license.

---

<div align="center">
  <sub>BLACKBUG · Maintained by <a href="https://github.com/BlackRootSec">BlackRootSec</a> · Built for authorized security work</sub>
</div>
