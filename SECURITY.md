# Security policy and safe use

## Intended use

BLACKBUG is intended as an installation helper for security professionals, students, and researchers working in authorized labs, owned assets, or explicitly approved assessment scopes.

**Do not use the installed tools against systems without permission.** Some components can perform high-volume discovery, fuzzing, vulnerability checks, or other intrusive actions. Follow written rules of engagement, rate limits, and applicable law.

## Installer trust and host safety

The installer runs with root privileges and performs system-wide changes. It installs system packages, downloads and builds third-party projects, modifies root's Bash PATH block, writes to `/usr/local/bin`, and may replace `/usr/local/go`. There is no dry-run or uninstall mode.

Recommended safeguards:

1. Read the script before execution.
2. Use a fresh Kali/Debian VM and snapshot it first.
3. Do not run it on a production workstation or server.
4. Review upstream projects and their licenses before relying on them.
5. Keep API credentials out of source code and public logs.
6. Treat downloaded tools and their output as untrusted until reviewed.

## Reporting a vulnerability in BLACKBUG

Please do not publish exploitable details in a public issue. Contact the maintainer through the contact method listed on the GitHub profile and include a concise description, affected revision, impact, and safe reproduction details. Do not include real credentials, private target data, or third-party secrets.

## Third-party tools

BLACKBUG downloads tools maintained by independent projects. Their security posture, update cadence, licenses, and behavior are outside this repository's control. Verify the source and version of each tool before use.
