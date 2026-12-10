# Troubleshooting

## Check Bash syntax before running

```bash
bash -n ./blackbug.sh
```

No output and an exit status of `0` means Bash parsed the file. It does not prove that remote downloads or the installation process will succeed.

## Check the supported options

```bash
./blackbug.sh -h
```

## Review failed installations

```bash
./blackbug.sh -f
```

The summary file is `/root/OK-VPS/tools_installation_failures.log`. Full logs for individual commands are stored under `/root/OK-VPS/logs/installation/`.

## Common causes

| Symptom | What to check |
|---|---|
| `Root privileges are required` | Run the main installation with `sudo ./blackbug.sh` from a supported Linux distribution. |
| `apt` or `apt-get` not found | The host is not a Debian-family system; use a Kali/Debian VM or WSL 2 distribution. |
| Go tool compilation fails | Check network access, architecture support, available disk space, and the tool's current upstream build requirements. |
| Python package fails | Inspect its detailed log. Some older third-party packages may not support the current Python release or Debian packaging policy. |
| A prebuilt binary does not run | Check `uname -m`; some downloads in the current script are Linux amd64-only. |
| API-backed tool is not configured | Set the required key securely or use the tool's own configuration procedure. A key being listed in help does not mean every integration is automatically initialized. |
| Tool is installed but command is missing | Open a new terminal, check `/usr/local/bin` and `/root/go/bin`, and review the related installation log. |

## Go path and `-p`

The script uses `/root/go/bin` for Go binaries and `/usr/local/bin` for shared commands. `sudo ./blackbug.sh -p` attempts to copy eligible binaries into `/usr/local/bin`.

The script may replace `/usr/local/go` when it bootstraps a Go version older than its baseline. Back up a manually managed Go installation before running it.

## Re-run behavior

The script skips many tools when their command or installation directory already exists, but it is not a fully transactional package manager. A failed or partial install can leave files behind. Read logs before re-running; do not delete broad system directories as a generic fix.
