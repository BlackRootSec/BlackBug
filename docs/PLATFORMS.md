# Platform installation guide

BLACKBUG is a Bash installer designed around Kali Linux and Debian-family systems. The instructions below distinguish environments that are a reasonable fit from those that need a Linux virtual machine.

> **Safety first:** use a disposable VM snapshot or dedicated lab system. The installer runs as root, installs packages, clones and executes third-party installation/build steps, writes system directories, and changes root's Bash PATH configuration. It has no dry-run or uninstall mode.

## 1. Kali Linux — recommended

Use a current Kali Rolling x86_64 installation. A VM is the safest starting point because it can be snapshotted and reverted.

```bash
sudo apt update
sudo apt install -y git ca-certificates bash

git clone https://github.com/BlackRootSec/blackbug.git
cd blackbug
chmod +x blackbug.sh

# Non-installing checks
bash -n ./blackbug.sh
./blackbug.sh -h

# Install
sudo ./blackbug.sh
```

The script performs an APT update and installs its core dependencies itself. It then installs the grouped toolset. Expect a large download and many individual install/build attempts.

When the run finishes:

```bash
sudo ./blackbug.sh -f
ls -lah /root/OK-VPS/logs/installation/
```

`-f` is read-only and does not require root. The logs contain the final command output for tools whose installation failed.

## 2. Debian or Ubuntu

These systems are **best-effort**, not separately certified. The script uses APT and Debian-style paths, so they are closer to the intended platform than Fedora, Arch, or macOS. Individual packages and third-party projects may still be Kali-specific.

```bash
sudo apt update
sudo apt install -y git ca-certificates bash

git clone https://github.com/BlackRootSec/blackbug.git
cd blackbug
chmod +x blackbug.sh
bash -n ./blackbug.sh
./blackbug.sh -h
sudo ./blackbug.sh
```

Recommended: use a clean Debian/Ubuntu VM and take a snapshot first. Do not assume every tool installed successfully just because the top-level script completes; inspect the failure summary and logs.

## 3. Windows 10/11 — use WSL 2 (recommended Windows route)

Do not run this file directly in PowerShell, Command Prompt, Git Bash, or ordinary Cygwin. Those environments do not provide the Linux package manager, root filesystem paths, or system layout expected by the installer.

In an elevated PowerShell window, install WSL if it is not already installed:

```powershell
wsl --install
wsl --list --online
```

Install Kali or Ubuntu from the available distributions. For example, when Kali is available in the list:

```powershell
wsl --install -d kali-linux
```

Open the installed distribution and run the Linux instructions from section 1 or 2. For an existing Kali WSL distribution:

```powershell
wsl -d kali-linux
```

Then inside the WSL terminal:

```bash
sudo apt update
sudo apt install -y git ca-certificates bash
git clone https://github.com/BlackRootSec/blackbug.git
cd blackbug
chmod +x blackbug.sh
bash -n ./blackbug.sh
./blackbug.sh -h
sudo ./blackbug.sh
```

Keep the repository and tool data inside the WSL Linux filesystem (for example, `~/projects/blackbug`) rather than `/mnt/c/...` for better Linux filesystem behavior. WSL networking and raw-packet capabilities differ from a full Linux VM; tools that need low-level network access may be limited. Use a full Kali VM for those workflows.

## 4. macOS — use a Linux VM

The script is not a native macOS installer. It calls APT, writes under `/root`, assumes Linux paths, and downloads some Linux-specific binaries. Homebrew does not make those assumptions compatible.

Create a Kali or Debian VM using a virtualization option supported by your Mac (for example, UTM, Parallels, or VMware Fusion). Choose an architecture matching the host where possible, then follow section 1 or 2 inside the guest.

On Apple Silicon (ARM64), the script's Go bootstrap recognizes ARM64, but some prebuilt downloads in the script explicitly target Linux amd64. Therefore, expect some components to fail on ARM64. An x86_64 Linux VM on Apple Silicon may require emulation and can be slower.

## 5. Fedora, RHEL, Rocky, AlmaLinux, Arch, Manjaro, openSUSE

These are not directly supported. The script issues `apt` / `apt-get` commands and assumes Debian package names and paths. Do not simply replace `apt` with `dnf`, `pacman`, or `zypper`; package names, dependencies, service behavior, and prebuilt binary availability differ.

Recommended path: run Kali or Debian in a VM on the host OS, then follow section 1 or 2. Porting the installer to another distribution requires deliberate package mapping and testing.

## 6. Docker / Podman

A normal unprivileged container is not a supported target. BLACKBUG modifies the guest's package database and `/usr/local`, and some installed network utilities may need capabilities or host-network access. Enabling `--privileged` or mounting the host filesystem to work around this can expose the host to substantial risk.

Prefer a disposable Linux VM. If you experiment in a container anyway, use a throwaway container with no sensitive mounts, no host Docker socket, no production credentials, and no assumption that every network tool will work.

## 7. Android, Termux, iOS, BSD, and other Unix-like systems

These are not supported as native environments. Rootless Termux/proot environments do not provide the same kernel privileges and system layout as a full Kali host; iOS does not provide the required Linux runtime. Use a supported Kali/Debian VM or dedicated Linux lab machine.

## Architecture notes

- The Go bootstrap recognizes `x86_64`, `aarch64`/`arm64`, ARMv6/7, and 32-bit x86 names.
- Recognition by the Go bootstrap does not mean every installed tool supports that architecture.
- Several downloaded release archives are explicitly named for `linux_amd64`; those will not work on ARM64 without a compatible upstream build.
- An x86_64 Kali VM is the most predictable path for the current script.

## Environment variables and API keys

The script actively reads `SHODAN_API_KEY` to initialize the Shodan CLI. Other API variables mentioned in help/comments may need to be set in the individual tool's own configuration. Check each upstream tool's current documentation. Do not hard-code secrets in `blackbug.sh` or commit them.

For a one-time Shodan setup:

```bash
export SHODAN_API_KEY='REPLACE_WITH_YOUR_KEY'
sudo --preserve-env=SHODAN_API_KEY ./blackbug.sh
unset SHODAN_API_KEY
```

## Before you run — checklist

- [ ] You own the host or have permission to administer it.
- [ ] You have explicit authorization for any later testing against remote targets.
- [ ] You created a VM snapshot or have a tested rollback plan.
- [ ] You reviewed the script and understand the system changes described in the README.
- [ ] You have enough disk space and a stable network connection.
- [ ] You will inspect the failure summary and per-tool logs after installation.
