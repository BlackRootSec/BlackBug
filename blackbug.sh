#!/usr/bin/env bash

# --- Color Definitions ---
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color


# --- BLACKBUG Branding ---
print_banner() {
    printf '\n%b' "$CYAN"
    cat <<'BLACKBUG_BANNER'
####  #       ###   #### #   # ####  #   #  ####
#   # #      #   # #     #  #  #   # #   # #
####  #      ##### #     ###   ####  #   # # ###
#   # #      #   # #     #  #  #   # #   # #   #
####  #####  #   #  #### #   # ####   ###   ####
BLACKBUG_BANNER
    printf '%b\n' "$NC"
    printf '%b  Developer: BlackRootSec%b\n' "$GREEN" "$NC"
    printf '%b  Kali Linux Security Toolkit%b\n\n' "$BLUE" "$NC"
}

# --- Global Configuration and Failure Log ---
# Log file to store installation failures. API credentials must be supplied
# through environment variables; never embed provider keys in this script.
FAILED_TOOLS_LOG="/root/OK-VPS/tools_installation_failures.log"
INSTALL_LOG_DIR="/root/OK-VPS/logs/installation"

# --- Logging Functions ---
log_start() {
    echo -e "${BLUE}[$1] ${YELLOW}$2 installation in progress ...${NC}"
}

log_done() {
    echo -e "${BLUE}[$1] ${GREEN}$2 installation is done!${NC}\n"
}

log_skip() {
    echo -e "${BLUE}[$1] ${GREEN}$2 is already installed. Skipping installation.${NC}\n"
}

log_fail() {
    local SECTION=$1
    local TOOL=$2
    local REASON=$3
    local SAFE_REASON

    # Keep the pipe-delimited failure summary parseable.
    SAFE_REASON=${REASON//$'\n'/ }
    SAFE_REASON=${SAFE_REASON//|/;}

    echo -e "${BLUE}[$SECTION] ${RED}$TOOL installation failed. Continuing with next tool. Reason: $SAFE_REASON${NC}"
    printf '%s|%s|%s\n' "$SECTION" "$TOOL" "$SAFE_REASON" >> "$FAILED_TOOLS_LOG"
    echo ""
}

# Run one installation command while preserving its complete stdout/stderr.
# The final lines are also copied into the failure summary for quick diagnosis.
run_logged() {
    local SECTION=$1
    local TOOL=$2
    shift 2

    local SAFE_TOOL LOG_FILE DETAILS RC
    SAFE_TOOL=$(printf '%s' "$TOOL" | tr -c '[:alnum:]_.-' '_')
    LOG_FILE="$INSTALL_LOG_DIR/${SAFE_TOOL}.log"

    if ! mkdir -p "$INSTALL_LOG_DIR"; then
        log_fail "$SECTION" "$TOOL" "Cannot create installation log directory: $INSTALL_LOG_DIR"
        return 1
    fi

    if "$@" > "$LOG_FILE" 2>&1; then
        return 0
    else
        RC=$?
    fi

    DETAILS=$(tail -n 8 "$LOG_FILE" 2>/dev/null | tr '\r\n' '  ' | sed 's/[[:space:]][[:space:]]*/ /g' | cut -c 1-220)
    log_fail "$SECTION" "$TOOL" "Command failed (exit $RC). ${DETAILS:-No diagnostic output.} Full log: $LOG_FILE"
    return 1
}

version_at_least() {
    local HAVE=$1 REQUIRED=$2
    [ "$(printf '%s\n' "$REQUIRED" "$HAVE" | sort -V | head -n 1)" = "$REQUIRED" ]
}

select_python_interpreter() {
    local MIN_VERSION=${1:-}
    local CANDIDATE PYTHON_PATH PYTHON_VERSION
    local CANDIDATES=(python3.14 python3.13 python3.12 python3.11 python3.10 python3)

    for CANDIDATE in "${CANDIDATES[@]}"; do
        PYTHON_PATH=$(command -v "$CANDIDATE" 2>/dev/null) || continue
        PYTHON_VERSION=$("$PYTHON_PATH" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) || continue
        if [ -z "$MIN_VERSION" ] || version_at_least "$PYTHON_VERSION" "$MIN_VERSION"; then
            printf '%s\n' "$PYTHON_PATH"
            return 0
        fi
    done
    return 1
}

install_pipx_tool() {
    local PACKAGE_SPEC=$1
    local COMMAND_NAME=$2
    local MIN_PYTHON=${3:-}
    local PYTHON_BIN

    command -v pipx >/dev/null 2>&1 || { echo "pipx is not installed; install the Kali pipx package first."; return 1; }
    PYTHON_BIN=$(select_python_interpreter "$MIN_PYTHON") || {
        echo "No Python interpreter meeting minimum version ${MIN_PYTHON:-3.x} was found.";
        return 1;
    }

    PIPX_HOME="$PIPX_HOME" PIPX_BIN_DIR="$PIPX_BIN_DIR" \
        pipx install --force --python "$PYTHON_BIN" "$PACKAGE_SPEC" || return 1

    [ -x "$PIPX_BIN_DIR/$COMMAND_NAME" ] || command -v "$COMMAND_NAME" >/dev/null 2>&1 || {
        echo "pipx completed but the expected command '$COMMAND_NAME' is not on PATH.";
        return 1;
    }
}

install_go_tool() {
    local MODULE_SPEC=$1
    local BINARY_NAME=$2
    local BINARY_PATH="$GOBIN/$BINARY_NAME"

    command -v go >/dev/null 2>&1 || { echo "Go is not available on PATH."; return 1; }
    GO111MODULE=on go install -v "$MODULE_SPEC" || return 1
    [ -x "$BINARY_PATH" ] || { echo "Go install returned success but $BINARY_PATH was not created."; return 1; }
    ln -sfn "$BINARY_PATH" "/usr/local/bin/$BINARY_NAME"
}

install_latest_go() {
    local GO_ARCH GO_JSON GO_VERSION GO_TARBALL GO_SHA256 TMP_DIR

    case "$(uname -m)" in
        x86_64) GO_ARCH="amd64" ;;
        aarch64|arm64) GO_ARCH="arm64" ;;
        armv7l|armv6l) GO_ARCH="armv6l" ;;
        i386|i686) GO_ARCH="386" ;;
        *) echo "Unsupported CPU architecture: $(uname -m)"; return 1 ;;
    esac

    GO_JSON=$(curl -fsSL 'https://go.dev/dl/?mode=json') || { echo "Unable to retrieve the official Go release index."; return 1; }
    GO_VERSION=$(printf '%s' "$GO_JSON" | jq -r '[.[] | select(.stable)][0].version // empty')
    [ -n "$GO_VERSION" ] || { echo "No stable Go release was returned by go.dev."; return 1; }

    GO_TARBALL="${GO_VERSION}.linux-${GO_ARCH}.tar.gz"
    GO_SHA256=$(printf '%s' "$GO_JSON" | jq -r --arg filename "$GO_TARBALL" '[.[] | select(.stable) | .files[] | select(.filename == $filename)][0].sha256 // empty')
    [ -n "$GO_SHA256" ] || { echo "Could not obtain the SHA-256 checksum for $GO_TARBALL."; return 1; }

    TMP_DIR=$(mktemp -d) || return 1
    if ! curl -fsSL "https://go.dev/dl/$GO_TARBALL" -o "$TMP_DIR/$GO_TARBALL"; then
        echo "Failed to download https://go.dev/dl/$GO_TARBALL"
        rm -rf "$TMP_DIR"
        return 1
    fi
    if ! printf '%s  %s\n' "$GO_SHA256" "$TMP_DIR/$GO_TARBALL" | sha256sum -c -; then
        echo "Go archive checksum verification failed."
        rm -rf "$TMP_DIR"
        return 1
    fi
    if ! tar -C "$TMP_DIR" -xzf "$TMP_DIR/$GO_TARBALL"; then
        echo "Unable to extract the Go archive."
        rm -rf "$TMP_DIR"
        return 1
    fi

    # Replace /usr/local/go only after the downloaded archive is verified and extracted.
    rm -rf /usr/local/go
    if ! mv "$TMP_DIR/go" /usr/local/go; then
        echo "Unable to install the verified Go toolchain under /usr/local/go."
        rm -rf "$TMP_DIR"
        return 1
    fi
    rm -rf "$TMP_DIR"
    [ -x /usr/local/go/bin/go ] || { echo "The Go binary is missing after installation."; return 1; }
    return 0
}

# --- Failure Display Function (for -f) ---
display_failures() {
    # Check if the log file exists and is not empty
    if [ ! -s "$FAILED_TOOLS_LOG" ]; then
        echo -e "\n${GREEN}=====================================================${NC}"
        echo -e "${GREEN}No installation failures were recorded in the last run!${NC}"
        echo -e "${GREEN}=====================================================${NC}"
        exit 0
    fi

    echo -e "\n${RED}========================================================================${NC}"
    echo -e "${RED} BLACKBUG FAILED TOOLS SUMMARY (Run './blackbug' to re-install) ${NC}"
    echo -e "${RED}========================================================================${NC}"
    
    # Header
    printf "%-30s %-20s %s\n" "SECTION" "TOOL NAME" "FAILURE REASON"
    echo "------------------------------------------------------------------------"

    # Read and format failures
    while IFS='|' read -r section tool reason; do
        # Truncate and sanitize reason for display
        display_reason=$(echo "$reason" | cut -c 1-110)
        printf "%-30s %-20s %s\n" "$section" "$tool" "$display_reason"
    done < "$FAILED_TOOLS_LOG"

    echo -e "${RED}========================================================================${NC}"
    echo -e "${YELLOW}Detailed command output is stored in: $INSTALL_LOG_DIR${NC}"
    echo -e "${YELLOW}Review the corresponding <tool-name>.log file for the complete error.${NC}"
    exit 0
}

# --- Help Display Function (for -h) ---
display_help() {
    echo -e "\n${GREEN}=====================================================${NC}"
    echo -e "${YELLOW}Usage: ./blackbug [OPTION]${NC}"
    echo -e "${GREEN}=====================================================${NC}"
    echo -e "  (No option) : Start or continue the full tool installation process."
    echo -e "  ${YELLOW}-f${NC}            : Display a summary of all tools that failed during the last installation attempt."
    echo -e "  ${YELLOW}-h${NC}            : Show this help message and exit."
    echo -e "  ${YELLOW}-p${NC}            : Publish existing root-installed Go and pipx tools to /usr/local/bin."
    echo -e "\n${YELLOW}Optional API environment variables: SHODAN_API_KEY, CENSYS_API_ID, CENSYS_API_SECRET, API_KEY_VIRUSTOTAL, API_KEY_SHODAN.${NC}"
    echo -e "${YELLOW}Knoxnl requires a separate valid KNOXSS API key in its own configuration.${NC}"
    echo -e "\n${YELLOW}Note: Before running again, ensure dependencies like 'Go', 'pipx', and Python virtual environments are functional.${NC}"
    exit 0
}

publish_installed_tools() {
    local source_bin="${GOBIN:-$HOME/go/bin}"
    local tool name target source_real target_real
    local published=0 failures=0

    if ! mkdir -p /usr/local/bin "$(dirname "$FAILED_TOOLS_LOG")"; then
        echo -e "${RED}Error: Unable to prepare shared binary/log directories.${NC}"
        return 1
    fi

    if [ -d "$source_bin" ]; then
        for tool in "$source_bin"/*; do
            [ -f "$tool" ] && [ -x "$tool" ] || continue
            name=${tool##*/}
            target="/usr/local/bin/$name"

            if [ -L "$target" ]; then
                source_real=$(readlink -f "$tool")
                target_real=$(readlink -f "$target")
                if [ -n "$source_real" ] && [ "$target_real" = "$source_real" ]; then
                    if ! rm -f -- "$target"; then
                        log_fail "PATH" "$name" "Unable to replace root-only Go symlink"
                        failures=$((failures + 1))
                        continue
                    fi
                fi
            fi

            if [ -e "$target" ] || [ -L "$target" ]; then
                continue
            fi

            if install -m 0755 "$tool" "$target"; then
                published=$((published + 1))
            else
                log_fail "PATH" "$name" "Unable to publish Go binary to /usr/local/bin"
                failures=$((failures + 1))
            fi
        done
    else
        echo -e "${YELLOW}No Go tool directory found at $source_bin.${NC}"
    fi

    if [ "$published" -gt 0 ]; then
        log_done "PATH" "$published Go tool(s) available in /usr/local/bin"
    elif [ ! -d "$source_bin" ]; then
        echo -e "${YELLOW}No Go binaries needed publishing.${NC}"
    fi

    if [ ! -x /usr/local/bin/uro ] && command -v uro &> /dev/null; then
        if command -v pipx &> /dev/null &&
           mkdir -p /opt/okvps/pipx /usr/local/bin &&
           PIPX_HOME=/opt/okvps/pipx PIPX_BIN_DIR=/usr/local/bin pipx install uro > /dev/null 2>&1; then
            log_done "PATH" "uro available in /usr/local/bin"
        else
            log_fail "PATH" "uro" "Unable to install root-local pipx app globally"
            failures=$((failures + 1))
        fi
    fi

    [ "$failures" -eq 0 ]
}

# Show BLACKBUG branding for every invocation.
print_banner

# --- Argument Check (Implementing the Flags -f and -h) ---
case "$1" in
    "-f")
        display_failures
        ;;
    "-h")
        display_help
        ;;
    "-p")
        if [[ $EUID -ne 0 ]]; then
            echo -e "${RED}Error: Run this option with sudo: sudo ./blackbug -p${NC}"
            exit 1
        fi
        publish_installed_tools
        exit $?
        ;;
    "")
        # No flag provided, proceed with installation
        ;;
    *)
        echo -e "\n${RED}Error: Unknown option '$1'. Use -h for help.${NC}"
        display_help
        ;;
esac

# --- ROOT CHECK (Ensures the script is run with necessary privileges on Debian/Ubuntu) ---
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}Error: Root privileges are required.${NC}"
   echo -e "${RED}Please run this script as root or with sudo: sudo ./blackbug${NC}"
   exit 1
fi
# --- End of ROOT CHECK ---

# --- Initial Setup and Dependencies (Crucial for a clean install) ---
echo -e "${BLUE}Starting initial setup and dependency installation...${NC}"

# Clear failure log file at the start of a new installation run
> "$FAILED_TOOLS_LOG"

# Preserve the existing tool/data directory for backward compatibility.
# BLACKBUG is the new launcher and user-facing project name.
mkdir -p /root/OK-VPS/tools /root/OK-VPS/tools/file /root/wordlist /root/templates


# Install core packages for current Kali/Debian systems.
# Python command-line applications are installed in isolated pipx environments;
# these libraries provide common native build prerequisites where required.
log_start "CORE" "Basic dependencies: git, curl, wget, build-essential, Python, Ruby, pipx"
if run_logged "CORE" "Basic dependencies" bash -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates git curl wget unzip xz-utils make build-essential jq nmap parallel libpcap-dev python3 python3-pip python3-venv python3-dev python3-setuptools python3-wheel pipx ruby ruby-dev apt-transport-https pkg-config libxml2-dev libxslt1-dev libffi-dev libssl-dev zlib1g-dev'; then
    log_done "CORE" "Basic dependencies"
fi

# Go configuration: do not hard-code GOROOT. Go detects its own root from the
# selected binary, whether it came from Kali APT or the official Go archive.
unset GOROOT
export GOPATH="$HOME/go"
export GOBIN="$GOPATH/bin"
export PATH="$GOBIN:$HOME/.local/bin:/usr/local/bin:$PATH"
export PIPX_HOME="/opt/okvps/pipx"
export PIPX_BIN_DIR="/usr/local/bin"
mkdir -p "$GOBIN" "$PIPX_HOME" "$PIPX_BIN_DIR" "$INSTALL_LOG_DIR"
chmod 755 "$PIPX_HOME" "$PIPX_BIN_DIR" 2>/dev/null || true

log_start "CORE" "Golang"
GO_CURRENT_VERSION=""
if command -v go >/dev/null 2>&1; then
    GO_CURRENT_VERSION=$(go version 2>/dev/null | sed -n 's/.*go\([0-9][0-9.]*\).*/\1/p')
fi

# Go 1.24+ is used as the baseline for current Go-based security utilities.
if [ -n "$GO_CURRENT_VERSION" ] && version_at_least "$GO_CURRENT_VERSION" "1.24"; then
    log_skip "CORE" "Golang (go$GO_CURRENT_VERSION)"
else
    if run_logged "CORE" "Golang" install_latest_go; then
        export PATH="/usr/local/go/bin:$GOBIN:$HOME/.local/bin:/usr/local/bin:$PATH"
        log_done "CORE" "Golang $(/usr/local/go/bin/go version | awk '{print $3}')"
    fi
fi

# Persist one deduplicated PATH/configuration block for future Bash sessions.
if [ -f "$HOME/.bashrc" ]; then
    sed -i -e '/^# >>> OK-VPS PATH >>>$/,/^# <<< OK-VPS PATH <<<$/d' -e '/^# >>> BLACKBUG PATH >>>$/,/^# <<< BLACKBUG PATH <<<$/d' "$HOME/.bashrc"
fi
cat >> "$HOME/.bashrc" <<'EOF'
# >>> BLACKBUG PATH >>>
export GOPATH="$HOME/go"
export GOBIN="${GOBIN:-$GOPATH/bin}"
export PATH="$GOBIN:$HOME/.local/bin:/usr/local/bin:$PATH"
[ -x /usr/local/go/bin/go ] && export PATH="/usr/local/go/bin:$PATH"
export PIPX_HOME="/opt/okvps/pipx"
export PIPX_BIN_DIR="/usr/local/bin"
# <<< BLACKBUG PATH <<<
EOF

# --- End of Initial Setup ---

SUBDOMAINS_ENUMERATION () {
    log_start "SUBDOMAINS ENUMERATION" "Subfinder"
    if ! command -v subfinder &> /dev/null; then
        if GO111MODULE=on go install -v github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/subfinder /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "Subfinder"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Subfinder" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Subfinder"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Assetfinder"
    if ! command -v assetfinder &> /dev/null; then
        if go install github.com/tomnomnom/assetfinder@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/assetfinder /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "Assetfinder"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Assetfinder" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Assetfinder"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Findomain"
    if ! command -v findomain &> /dev/null; then
        if cd /root/OK-VPS/tools/file && curl -LO https://github.com/findomain/findomain/releases/latest/download/findomain-linux-i386.zip > /dev/null 2>&1 && unzip findomain-linux-i386.zip > /dev/null 2>&1 && chmod +x findomain && cp findomain /usr/bin/ && chmod +x /usr/bin/findomain; then
            log_done "SUBDOMAINS ENUMERATION" "Findomain"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Findomain" "Binary download/setup failed"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Findomain"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Github-subdomains"
    if ! command -v github-subdomains &> /dev/null; then
        if go install github.com/gwen001/github-subdomains@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/github-subdomains /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "Github-subdomains"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Github-subdomains" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Github-subdomains"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Amass"
    if ! command -v amass &> /dev/null; then
        if (
            go install -v github.com/owasp-amass/amass/v4/...@master > /dev/null 2>&1 && 
            ln -s -f ~/go/bin/amass /usr/local/bin/ && 
            mkdir -p ~/.config/amass && 
            cd ~/.config/amass && 
            wget -q https://raw.githubusercontent.com/owasp-amass/amass/master/examples/config.yaml && 
            wget -q https://raw.githubusercontent.com/owasp-amass/amass/master/examples/datasources.yaml
        ); then
            log_done "SUBDOMAINS ENUMERATION" "Amass"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Amass" "Go install/Config download failed"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Amass"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Lilly"
    if [ ! -d "/root/OK-VPS/tools/Lilly" ]; then
        if cd /root/OK-VPS/tools && git clone https://github.com/Dheerajmadhukar/Lilly.git > /dev/null 2>&1 && cd Lilly && chmod +x lilly.sh; then
            log_done "SUBDOMAINS ENUMERATION" "Lilly"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Lilly" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Lilly"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Crobat"
    if ! command -v crobat &> /dev/null; then
        if go install github.com/cgboal/sonarsearch/cmd/crobat@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/crobat /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "Crobat"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Crobat" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Crobat"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Sudomy"
    if [ ! -d "/root/OK-VPS/tools/Sudomy" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone --recursive https://github.com/screetsec/Sudomy.git > /dev/null 2>&1 &&
            cd Sudomy &&
            pip3 install -r requirements.txt > /dev/null 2>&1 && # FIXED: Using pip3
            apt install -y npm chromium phantomjs > /dev/null 2>&1 && 
            npm install -g wappalyzer wscat > /dev/null 2>&1 &&
            cp -f sudomy /usr/local/bin/ &&
            cp -f sudomy.api /usr/local/bin/ &&
            cp -f slack.conf /usr/local/bin/ &&
            cp -f sudomy.conf /usr/local/bin/ &&
            ln -s -f /root/OK-VPS/tools/Sudomy/sudomy /usr/local/bin/
        ); then
            log_done "SUBDOMAINS ENUMERATION" "Sudomy"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Sudomy" "Git/Pip/NPM install failed (Complex dependencies)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Sudomy"
    fi

    log_start "SUBDOMAINS ENUMERATION" "AltDns"
    if [ ! -d "/root/OK-VPS/tools/file/altdns" ]; then
        if (
            cd /root/OK-VPS/tools/file && 
            git clone https://github.com/infosec-au/altdns.git > /dev/null 2>&1 && # Added redirection for clone output
            cd altdns &&
            pip3 install --upgrade pip setuptools pyopenssl requests urllib3 cachecontrol > /dev/null 2>&1 && # FIXED: Using pip3
            pip3 install -r requirements.txt > /dev/null 2>&1 # FIXED: Using pip3
        ); then
            log_done "SUBDOMAINS ENUMERATION" "AltDns"
        else
            log_fail "SUBDOMAINS ENUMERATION" "AltDns" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "AltDns"
    fi

    log_start "SUBDOMAINS ENUMERATION" "CertCrunchy"
    if [ ! -d "/root/OK-VPS/tools/file/CertCrunchy" ]; then
        if (
            cd /root/OK-VPS/tools/file && 
            git clone https://github.com/joda32/CertCrunchy.git > /dev/null 2>&1 &&
            cd CertCrunchy &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "SUBDOMAINS ENUMERATION" "CertCrunchy"
        else
            log_fail "SUBDOMAINS ENUMERATION" "CertCrunchy" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "CertCrunchy"
    fi

    log_start "SUBDOMAINS ENUMERATION" "chaos"
    if ! command -v chaos &> /dev/null; then
        if go install -v github.com/projectdiscovery/chaos-client/cmd/chaos@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/chaos /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "chaos"
        else
            log_fail "SUBDOMAINS ENUMERATION" "chaos" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "chaos"
    fi

    log_start "SUBDOMAINS ENUMERATION" "shodan-cli"
    if ! command -v shodan >/dev/null 2>&1; then
        if run_logged "SUBDOMAINS ENUMERATION" "shodan-cli" apt-get install -y python3-shodan; then
            if [ -n "${SHODAN_API_KEY:-}" ]; then
                if run_logged "SUBDOMAINS ENUMERATION" "shodan-cli API initialization" shodan init "$SHODAN_API_KEY"; then
                    log_done "SUBDOMAINS ENUMERATION" "shodan-cli"
                fi
            else
                log_done "SUBDOMAINS ENUMERATION" "shodan-cli (installed; SHODAN_API_KEY not set, API initialization skipped)"
            fi
        fi
    else
        if [ -n "${SHODAN_API_KEY:-}" ]; then
            if run_logged "SUBDOMAINS ENUMERATION" "shodan-cli API initialization" shodan init "$SHODAN_API_KEY"; then
                log_done "SUBDOMAINS ENUMERATION" "shodan-cli API initialized"
            fi
        else
            log_skip "SUBDOMAINS ENUMERATION" "shodan-cli (API initialization skipped; set SHODAN_API_KEY to enable it)"
        fi
    fi

    log_start "SUBDOMAINS ENUMERATION" "gotator"
    if ! command -v gotator &> /dev/null; then
        if go install github.com/Josue87/gotator@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gotator /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "gotator"
        else
            log_fail "SUBDOMAINS ENUMERATION" "gotator" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "gotator"
    fi

    log_start "SUBDOMAINS ENUMERATION" "ctfr"
    if [ ! -d "/root/OK-VPS/tools/ctfr" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/UnaPibaGeek/ctfr.git &&
            cd ctfr/ &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "SUBDOMAINS ENUMERATION" "ctfr"
        else
            log_fail "SUBDOMAINS ENUMERATION" "ctfr" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "ctfr"
    fi

    log_start "SUBDOMAINS ENUMERATION" "cero"
    if ! command -v cero &> /dev/null; then
        if go install github.com/glebarez/cero@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/cero /usr/local/bin/; then
            log_done "SUBDOMAINS ENUMERATION" "cero"
        else
            log_fail "SUBDOMAINS ENUMERATION" "cero" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "cero"
    fi

    log_start "SUBDOMAINS ENUMERATION" "AnalyticsRelationships"
    if [ ! -d "/root/OK-VPS/tools/AnalyticsRelationships" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/Josue87/AnalyticsRelationships.git > /dev/null 2>&1 &&
            cd AnalyticsRelationships &&
            go build -ldflags "-s -w" &&
            cp -f -r analyticsrelationships /usr/local/bin
        ); then
            log_done "SUBDOMAINS ENUMERATION" "AnalyticsRelationships"
        else
            log_fail "SUBDOMAINS ENUMERATION" "AnalyticsRelationships" "Go build/install failed"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "AnalyticsRelationships"
    fi

    log_start "SUBDOMAINS ENUMERATION" "knockpy"
    if ! command -v knockpy >/dev/null 2>&1; then
        # Current KnockPy is distributed as knock-subdomains. API keys are optional
        # and can be supplied at runtime through API_KEY_VIRUSTOTAL/API_KEY_SHODAN.
        if run_logged "SUBDOMAINS ENUMERATION" "knockpy" install_pipx_tool "knock-subdomains" "knockpy" "3.9"; then
            log_done "SUBDOMAINS ENUMERATION" "knockpy"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "knockpy"
    fi

    log_start "SUBDOMAINS ENUMERATION" "Censys-subdomain-finder"
    if [ ! -d "/root/OK-VPS/tools/censys-subdomain-finder" ]; then
        if (
            cd /root/OK-VPS/tools &&
            # Optional runtime credentials: CENSYS_API_ID and CENSYS_API_SECRET.
            git clone https://github.com/christophetd/censys-subdomain-finder.git > /dev/null 2>&1 &&
            cd censys-subdomain-finder &&
            python3 -m venv venv &&
            ./venv/bin/python -m pip install --upgrade pip &&
            ./venv/bin/python -m pip install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "SUBDOMAINS ENUMERATION" "Censys-subdomain-finder"
        else
            log_fail "SUBDOMAINS ENUMERATION" "Censys-subdomain-finder" "Pip3/Venv setup failed"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "Censys-subdomain-finder"
    fi

    log_start "SUBDOMAINS ENUMERATION" "quickcert"
    if ! command -v quickcert >/dev/null 2>&1; then
        if run_logged "SUBDOMAINS ENUMERATION" "quickcert" install_go_tool "github.com/c3l3si4n/quickcert@HEAD" "quickcert"; then
            log_done "SUBDOMAINS ENUMERATION" "quickcert"
        fi
    else
        log_skip "SUBDOMAINS ENUMERATION" "quickcert"
    fi
}

DNS_RESOLVER () {
    log_start "DNS RESOLVER" "MassDNS"
    if ! command -v massdns &> /dev/null; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/blechschmidt/massdns.git > /dev/null 2>&1 &&
            cd massdns &&
            make > /dev/null 2>&1 &&
            make install > /dev/null 2>&1 &&
            ln -s -f /root/OK-VPS/tools/massdns/bin/massdns /usr/local/bin/
        ); then
            log_done "DNS RESOLVER" "MassDNS"
        else
            log_fail "DNS RESOLVER" "MassDNS" "Make/Compilation failed (Need libpcap-dev? - now in CORE)"
        fi
    else
        log_skip "DNS RESOLVER" "MassDNS"
    fi

    log_start "DNS RESOLVER" "dnsx"
    if ! command -v dnsx &> /dev/null; then
        if GO111MODULE=on go install -v github.com/projectdiscovery/dnsx/cmd/dnsx@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/dnsx /usr/local/bin/; then
            log_done "DNS RESOLVER" "dnsx"
        else
            log_fail "DNS RESOLVER" "dnsx" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "DNS RESOLVER" "dnsx"
    fi

    log_start "DNS RESOLVER" "PureDNS"
    if ! command -v puredns &> /dev/null; then
        if GO111MODULE=on go install github.com/d3mondev/puredns/v2@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/puredns /usr/local/bin; then
            log_done "DNS RESOLVER" "PureDNS"
        else
            log_fail "DNS RESOLVER" "PureDNS" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "DNS RESOLVER" "PureDNS"
    fi

    log_start "DNS RESOLVER" "Shuffledns"
    if ! command -v shuffledns &> /dev/null; then
        if go install -v github.com/projectdiscovery/shuffledns/cmd/shuffledns@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/shuffledns /usr/local/bin; then
            log_done "DNS RESOLVER" "Shuffledns"
        else
            log_fail "DNS RESOLVER" "Shuffledns" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "DNS RESOLVER" "Shuffledns"
    fi

    log_start "DNS RESOLVER" "DNSvalidator"
    if [ ! -d "/root/OK-VPS/tools/dnsvalidator" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/vortexau/dnsvalidator.git &&
            cd dnsvalidator &&
            python3 setup.py install > /dev/null 2>&1 &&
            pip3 install contextvars > /dev/null 2>&1 &&
            pip3 install -e . > /dev/null 2>&1 &&
            ln -s -f /root/OK-VPS/tools/dnsvalidator/dnsvalidator /usr/local/bin/
        ); then
            log_done "DNS RESOLVER" "DNSvalidator"
        else
            log_fail "DNS RESOLVER" "DNSvalidator" "Python setup/Pip3 install failed"
        fi
    else
        log_skip "DNS RESOLVER" "DNSvalidator"
    fi

    log_start "DNS RESOLVER" "mapcidr"
    if ! command -v mapcidr &> /dev/null; then
        if go install -v github.com/projectdiscovery/mapcidr/cmd/mapcidr@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/mapcidr /usr/local/bin/; then
            log_done "DNS RESOLVER" "mapcidr"
        else
            log_fail "DNS RESOLVER" "mapcidr" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "DNS RESOLVER" "mapcidr"
    fi

    log_start "DNS RESOLVER" "Galer"
    if ! command -v galer &> /dev/null; then
        if GO111MODULE=on go install -v github.com/dwisiswant0/galer@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/galer /usr/local/bin/; then
            log_done "DNS RESOLVER" "Galer"
        else
            log_fail "DNS RESOLVER" "Galer" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "DNS RESOLVER" "Galer"
    fi

    log_start "DNS RESOLVER" "Haktrails"
    if ! command -v haktrails &> /dev/null; then
        if (
            GO111MODULE=on go install -v github.com/hakluke/haktrails@latest > /dev/null 2>&1 && 
            ln -s -f ~/go/bin/haktrails /usr/local/bin/ && 
            mkdir -p ~/.config/haktools && 
            touch ~/.config/haktools/haktrails-config.yml
        ); then
            log_done "DNS RESOLVER" "Haktrails"
        else
            log_fail "DNS RESOLVER" "Haktrails" "Go install/Config setup failed"
        fi
    else
        log_skip "DNS RESOLVER" "Haktrails"
    fi
}

VISUAL_tools () {
    log_start "VISUAL TOOLS" "Aquatone"
    # Aquatone is installed by binary copy, checking for binary existence
    if [ ! -f "/usr/local/bin/aquatone" ]; then
        AQUATONEVER="1.7.0" 
        if (
            cd /root/OK-VPS/tools/file &&
            wget -q https://github.com/michenriksen/aquatone/releases/download/v$AQUATONEVER/aquatone_linux_amd64_$AQUATONEVER.zip &&
            unzip -q aquatone_linux_amd64_$AQUATONEVER.zip &&
            cp -f aquatone /usr/local/bin/
        ); then
            log_done "VISUAL TOOLS" "Aquatone"
        else
            log_fail "VISUAL TOOLS" "Aquatone" "Binary download/setup failed"
        fi
    else
        log_skip "VISUAL TOOLS" "Aquatone"
    fi

    log_start "VISUAL TOOLS" "Gowitness"
    if ! command -v gowitness &> /dev/null; then
        if go install github.com/sensepost/gowitness@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gowitness /usr/local/bin/ && chmod +x /usr/local/bin/gowitness; then
            log_done "VISUAL TOOLS" "Gowitness"
        else
            log_fail "VISUAL TOOLS" "Gowitness" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VISUAL TOOLS" "Gowitness"
    fi
}

HTTP_PROBE () {
    log_start "HTTP PROBE" "httpx"
    if ! command -v httpx &> /dev/null; then
        if GO111MODULE=on go install -v github.com/projectdiscovery/httpx/cmd/httpx@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/httpx /usr/local/bin/; then
            log_done "HTTP PROBE" "httpx"
        else
            log_fail "HTTP PROBE" "httpx" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "HTTP PROBE" "httpx"
    fi

    log_start "HTTP PROBE" "httprobe"
    if ! command -v httprobe &> /dev/null; then
        if go install github.com/tomnomnom/httprobe@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/httprobe /usr/local/bin/; then
            log_done "HTTP PROBE" "httprobe"
        else
            log_fail "HTTP PROBE" "httprobe" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "HTTP PROBE" "httprobe"
    fi
}

WEB_CRAWLING () {
    log_start "WEB CRAWLING" "Gospider"
    if ! command -v gospider &> /dev/null; then
        if go install github.com/jaeles-project/gospider@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gospider /usr/local/bin/; then
            log_done "WEB CRAWLING" "Gospider"
        else
            log_fail "WEB CRAWLING" "Gospider" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "Gospider"
    fi

    log_start "WEB CRAWLING" "Hakrawler"
    if ! command -v hakrawler &> /dev/null; then
        if go install github.com/hakluke/hakrawler@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/hakrawler /usr/local/bin/; then
            log_done "WEB CRAWLING" "Hakrawler"
        else
            log_fail "WEB CRAWLING" "Hakrawler" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "Hakrawler"
    fi

    log_start "WEB CRAWLING" "ParamSpider"
    if [ ! -d "/root/OK-VPS/tools/paramspider" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/devanshbatham/paramspider > /dev/null 2>&1 &&
            cd paramspider &&
            python3 -m venv venv &&
            ./venv/bin/python -m pip install --upgrade pip &&
            ./venv/bin/python -m pip install . > /dev/null 2>&1
        ); then
            log_done "WEB CRAWLING" "ParamSpider"
        else
            log_fail "WEB CRAWLING" "ParamSpider" "Pip3 install failed (Dependency error)"
        fi
    else
        log_skip "WEB CRAWLING" "ParamSpider"
    fi

    log_start "WEB CRAWLING" "Waybackurls"
    if ! command -v waybackurls &> /dev/null; then
        if go install github.com/tomnomnom/waybackurls@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/waybackurls /usr/local/bin/; then
            log_done "WEB CRAWLING" "Waybackurls"
        else
            log_fail "WEB CRAWLING" "Waybackurls" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "Waybackurls"
    fi

    log_start "WEB CRAWLING" "Gauplus"
    if ! command -v gauplus &> /dev/null; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/bp0lr/gauplus.git &&
            cd gauplus &&
            go build &&
            cp -f gauplus /usr/local/bin/
        ); then
            log_done "WEB CRAWLING" "Gauplus"
        else
            log_fail "WEB CRAWLING" "Gauplus" "Go build/install failed"
        fi
    else
        log_skip "WEB CRAWLING" "Gauplus"
    fi

    log_start "WEB CRAWLING" "Katana"
    if ! command -v katana &> /dev/null; then
        if go install github.com/projectdiscovery/katana/cmd/katana@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/katana /usr/local/bin/; then
            log_done "WEB CRAWLING" "Katana"
        else
            log_fail "WEB CRAWLING" "Katana" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "Katana"
    fi

    log_start "WEB CRAWLING" "Waymore"
    if ! command -v waymore >/dev/null 2>&1; then
        if run_logged "WEB CRAWLING" "Waymore" install_pipx_tool "git+https://github.com/xnl-h4ck3r/waymore.git" "waymore"; then
            log_done "WEB CRAWLING" "Waymore"
        fi
    else
        log_skip "WEB CRAWLING" "Waymore"
    fi

    log_start "WEB CRAWLING" "Parameters"
    if ! command -v parameters &> /dev/null; then
        if go install github.com/mrco24/parameters@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/parameters /usr/local/bin/; then
            log_done "WEB CRAWLING" "Parameters"
        else
            log_fail "WEB CRAWLING" "Parameters" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "Parameters"
    fi

    log_start "WEB CRAWLING" "xnLinkFinder"
    if [ ! -d "/root/OK-VPS/tools/xnLinkFinder" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/xnl-h4ck3r/xnLinkFinder.git &&
            cd xnLinkFinder &&
            python setup.py install > /dev/null 2>&1
        ); then
            log_done "WEB CRAWLING" "xnLinkFinder"
        else
            log_fail "WEB CRAWLING" "xnLinkFinder" "Python setup/install failed"
        fi
    else
        log_skip "WEB CRAWLING" "xnLinkFinder"
    fi

    log_start "WEB CRAWLING" "GF"
    if ! command -v gf &> /dev/null; then
        if go install github.com/tomnomnom/gf@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gf /usr/local/bin/; then
            log_done "WEB CRAWLING" "GF"
        else
            log_fail "WEB CRAWLING" "GF" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "GF"
    fi

    log_start "WEB CRAWLING" "GF-Patterns"
    # Assuming patterns are installed if GF directory exists
    if [ ! -d "/root/OK-VPS/tools/file/Gf-Patterns" ]; then
        if (
            mkdir -p ~/.gf &&
            cd /root/OK-VPS/tools/file &&
            git clone https://github.com/tomnomnom/gf > /dev/null 2>&1 &&
            cp -f /root/OK-VPS/tools/file/gf/examples/*.json ~/.gf &&
            git clone https://github.com/1ndianl33t/Gf-Patterns > /dev/null 2>&1 &&
            cp -f /root/OK-VPS/tools/file/Gf-Patterns/*.json ~/.gf &&
            wget -q -O ~/.gf/my-lfi.json https://raw.githubusercontent.com/mrco24/Patterns/main/my-lfi.json
        ); then
            log_done "WEB CRAWLING" "GF-Patterns"
        else
            log_fail "WEB CRAWLING" "GF-Patterns" "Git clone/Config file download failed"
        fi
    else
        log_skip "WEB CRAWLING" "GF-Patterns"
    fi

    log_start "WEB CRAWLING" "Uro"
    if [ ! -x /usr/local/bin/uro ]; then
        if (
          apt-get update > /dev/null 2>&1 &&
          apt-get install -y pipx > /dev/null 2>&1 &&
          PIPX_HOME=/opt/okvps/pipx PIPX_BIN_DIR=/usr/local/bin pipx install uro > /dev/null 2>&1
        ); then
            log_done "WEB CRAWLING" "Uro"
        else
            log_fail "WEB CRAWLING" "Uro" "Python setup/install failed"
        fi
    else
        log_skip "WEB CRAWLING" "Uro"
    fi

    log_start "WEB CRAWLING" "freq"
    if ! command -v freq &> /dev/null; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/takshal/freq.git > /dev/null 2>&1 &&
            cd freq &&
            mv main.go freq.go &&
            go build freq.go &&
            cp -f freq /usr/bin
        ); then
            log_done "WEB CRAWLING" "freq"
        else
            log_fail "WEB CRAWLING" "freq" "Go build/install failed"
        fi
    else
        log_skip "WEB CRAWLING" "freq"
    fi

    log_start "WEB CRAWLING" "urlfounder"
    if ! command -v urlfounder &> /dev/null; then
        if (
            cd /root/OK-VPS/tools &&
            wget -q -N -c https://github.com/chainreactors/urlfounder/releases/download/v0.0.1/urlfounder_0.0.1_linux_amd64 &&
            chmod +x urlfounder_0.0.1_linux_amd64 &&
            mv urlfounder_0.0.1_linux_amd64 urlfounder &&
            cp -f urlfounder /usr/local/bin
        ); then
            log_done "WEB CRAWLING" "urlfounder"
        else
            log_fail "WEB CRAWLING" "urlfounder" "Binary download/setup failed"
        fi
    else
        log_skip "WEB CRAWLING" "urlfounder"
    fi

    log_start "WEB CRAWLING" "cmake"
    if ! command -v cmake &> /dev/null; then
        if wget -qO- "https://cmake.org/files/v3.22/cmake-3.22.1-linux-x86_64.tar.gz" | tar --strip-components=1 -xz -C /usr/local; then
            log_done "WEB CRAWLING" "cmake"
        else
            log_fail "WEB CRAWLING" "cmake" "Binary download/setup failed"
        fi
    else
        log_skip "WEB CRAWLING" "cmake"
    fi

    log_start "WEB CRAWLING" "web-archive"
    if ! command -v web-archive >/dev/null 2>&1; then
        # pb/v3 is a Go library dependency, not a standalone command; go install
        # resolves it automatically when building web-archive.
        if run_logged "WEB CRAWLING" "web-archive" install_go_tool "github.com/mrco24/web-archive@latest" "web-archive"; then
            log_done "WEB CRAWLING" "web-archive"
        fi
    else
        log_skip "WEB CRAWLING" "web-archive"
    fi

    log_start "WEB CRAWLING" "otx-url"
    if ! command -v otx-url &> /dev/null; then
        if go install github.com/mrco24/otx-url@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/otx-url /usr/local/bin/; then
            log_done "WEB CRAWLING" "otx-url"
        else
            log_fail "WEB CRAWLING" "otx-url" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "WEB CRAWLING" "otx-url"
    fi
}

VULNS_SCANNER () {
    log_start "VULNERABILITY SCANNER" "Nuclei"
    if ! command -v nuclei &> /dev/null; then
        if (
            go install -v github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest > /dev/null 2>&1 && 
            ln -s -f ~/go/bin/nuclei /usr/local/bin/ &&
            go install -v github.com/xm1k3/cent@latest > /dev/null 2>&1 && 
            ln -s -f ~/go/bin/cent /usr/local/bin/ && 
            cent init > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY SCANNER" "Nuclei"
        else
            log_fail "VULNERABILITY SCANNER" "Nuclei" "Go install/Cent setup failed"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "Nuclei"
    fi

    log_start "VULNERABILITY SCANNER" "Jaeles"
    if ! command -v jaeles &> /dev/null; then
        if (
            cd /root/OK-VPS/tools/file && 
            wget -q https://github.com/jaeles-project/jaeles/releases/download/beta-v0.17/jaeles-v0.17-linux.zip &&
            unzip -q jaeles-v0.17-linux.zip &&
            cp -f jaeles /usr/local/bin/ &&
            cd /root/templates &&
            git clone https://github.com/projectdiscovery/fuzzing-templates.git > /dev/null 2>&1 &&
            git clone https://github.com/jaeles-project/jaeles-signatures.git > /dev/null 2>&1 &&
            git clone https://github.com/ghsec/ghsec-jaeles-signatures > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY SCANNER" "Jaeles"
        else
            log_fail "VULNERABILITY SCANNER" "Jaeles" "Binary download/template clone failed"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "Jaeles"
    fi

    log_start "VULNERABILITY SCANNER" "Nikto"
    if ! command -v nikto &> /dev/null; then
        if apt install -y nikto > /dev/null 2>&1; then
            log_done "VULNERABILITY SCANNER" "Nikto"
        else
            log_fail "VULNERABILITY SCANNER" "Nikto" "Apt install failed (Package issue)"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "Nikto"
    fi

    log_start "VULNERABILITY SCANNER" "Xray"
    if [ ! -d "/root/OK-VPS/tools/xray" ]; then
        if (
            cd /root/OK-VPS/tools && 
            mkdir xray && 
            cd xray &&
            wget -q https://github.com/chaitin/xray/releases/download/1.9.11/xray_linux_amd64.zip &&
            unzip -q xray_linux_amd64.zip &&
            mv xray_linux_amd64 xray &&
            wget -q https://github.com/mrco24/xray-config/raw/main/n.zip &&
            unzip -q n.zip &&
            cd n &&
            cp -f -r *.yaml /root/OK-VPS/tools/xray
        ); then
            log_done "VULNERABILITY SCANNER" "Xray"
        else
            log_fail "VULNERABILITY SCANNER" "Xray" "Binary download/config failed"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "Xray"
    fi

    log_start "VULNERABILITY SCANNER" "Afrog"
    if ! command -v afrog &> /dev/null; then
        if go install -v github.com/zan8in/afrog/v2/cmd/afrog@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/afrog /usr/local/bin/; then
            log_done "VULNERABILITY SCANNER" "Afrog"
        else
            log_fail "VULNERABILITY SCANNER" "Afrog" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "Afrog"
    fi

    log_start "VULNERABILITY SCANNER" "POC-bomber"
    if [ ! -d "/root/OK-VPS/tools/POC-bomber" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/tr0uble-mAker/POC-bomber.git > /dev/null 2>&1 &&
            cd POC-bomber &&
            pip3 install -r requirements.txt > /dev/null 2>&1 # FIXED: Using pip3
        ); then
            log_done "VULNERABILITY SCANNER" "POC-bomber"
        else
            log_fail "VULNERABILITY SCANNER" "POC-bomber" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "VULNERABILITY SCANNER" "POC-bomber"
    fi
}

NETWORK_SCANNER () {
    log_start "NETWORK SCANNER" "Nmap"
    if ! command -v nmap &> /dev/null; then
        if apt install -y nmap libpcap-dev > /dev/null 2>&1; then
            log_done "NETWORK SCANNER" "Nmap"
        else
            log_fail "NETWORK SCANNER" "Nmap" "Apt install failed (Package issue)"
        fi
    else
        log_skip "NETWORK SCANNER" "Nmap"
    fi

    log_start "NETWORK SCANNER" "Masscan"
    if ! command -v masscan &> /dev/null; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/robertdavidgraham/masscan > /dev/null 2>&1 &&
            cd masscan &&
            make > /dev/null 2>&1 &&
            make install > /dev/null 2>&1 &&
            mv -f bin/masscan /usr/local/bin/
        ); then
            log_done "NETWORK SCANNER" "Masscan"
        else
            log_fail "NETWORK SCANNER" "Masscan" "Make/Compilation failed (libpcap-dev is installed in CORE)"
        fi
    else
        log_skip "NETWORK SCANNER" "Masscan"
    fi

    log_start "NETWORK SCANNER" "Naabu"
    if ! command -v naabu &> /dev/null; then
        if go install -v github.com/projectdiscovery/naabu/v2/cmd/naabu@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/naabu /usr/local/bin/; then
            log_done "NETWORK SCANNER" "Naabu"
        else
            log_fail "NETWORK SCANNER" "Naabu" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "NETWORK SCANNER" "Naabu"
    fi

    log_start "NETWORK SCANNER" "unimap"
    if ! command -v unimap &> /dev/null; then
        if (
            cd /root/OK-VPS/tools &&
            wget -q -N -c https://github.com/Edu4rdSHL/unimap/releases/download/0.5.1/unimap-linux &&
            chmod +x unimap-linux &&
            mv -f unimap-linux /usr/local/bin/unimap &&
            chmod 755 /usr/local/bin/unimap &&
            strip -s /usr/local/bin/unimap
        ); then
            log_done "NETWORK SCANNER" "unimap"
        else
            log_fail "NETWORK SCANNER" "unimap" "Binary download/setup failed"
        fi
    else
        log_skip "NETWORK SCANNER" "unimap"
    fi
}

HTTP_PARAMETER () {
    log_start "HTTP PARAMETER DISCOVERY" "Arjun"
    if ! command -v arjun >/dev/null 2>&1; then
        if run_logged "HTTP PARAMETER DISCOVERY" "Arjun" install_pipx_tool "arjun" "arjun"; then
            log_done "HTTP PARAMETER DISCOVERY" "Arjun"
        fi
    else
        log_skip "HTTP PARAMETER DISCOVERY" "Arjun"
    fi

    log_start "HTTP PARAMETER DISCOVERY" "x8"
    if ! command -v x8 &> /dev/null; then
        if (
            cd /root/OK-VPS/tools &&
            wget -q https://github.com/mrco24/x8/raw/main/x8 &&
            chmod +x x8 &&
            mv -f x8 /usr/local/bin/x8
        ); then
            log_done "HTTP PARAMETER DISCOVERY" "x8"
        else
            log_fail "HTTP PARAMETER DISCOVERY" "x8" "Binary download/setup failed"
        fi
    else
        log_skip "HTTP PARAMETER DISCOVERY" "x8"
    fi
}

FUZZING_TOOLS () {
    log_start "FUZZING TOOLS" "ffuf"
    if ! command -v ffuf &> /dev/null; then
        if go install github.com/ffuf/ffuf@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/ffuf /usr/local/bin/; then
            log_done "FUZZING TOOLS" "ffuf"
        else
            log_fail "FUZZING TOOLS" "ffuf" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "FUZZING TOOLS" "ffuf"
    fi

    log_start "FUZZING TOOLS" "Gobuster"
    if ! command -v gobuster &> /dev/null; then
        if go install github.com/OJ/gobuster/v3@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gobuster /usr/local/bin/; then
            log_done "FUZZING TOOLS" "Gobuster"
        else
            log_fail "FUZZING TOOLS" "Gobuster" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "FUZZING TOOLS" "Gobuster"
    fi

    log_start "FUZZING TOOLS" "wfuzz"
    if ! command -v wfuzz &> /dev/null; then
        if apt install -y wfuzz > /dev/null 2>&1; then
            log_done "FUZZING TOOLS" "wfuzz"
        else
            log_fail "FUZZING TOOLS" "wfuzz" "Apt install failed (Package issue)"
        fi
    else
        log_skip "FUZZING TOOLS" "wfuzz"
    fi

    log_start "FUZZING TOOLS" "dirsearch"
    if ! command -v dirsearch >/dev/null 2>&1; then
        if run_logged "FUZZING TOOLS" "dirsearch" install_pipx_tool "git+https://github.com/maurosoria/dirsearch.git" "dirsearch" "3.11"; then
            log_done "FUZZING TOOLS" "dirsearch"
        fi
    else
        log_skip "FUZZING TOOLS" "dirsearch"
    fi

    log_start "FUZZING TOOLS" "feroxbuster"
    if ! command -v feroxbuster &> /dev/null; then
        if curl -sL https://raw.githubusercontent.com/epi052/feroxbuster/master/install-nix.sh | bash > /dev/null 2>&1; then
            log_done "FUZZING TOOLS" "feroxbuster"
        else
            log_fail "FUZZING TOOLS" "feroxbuster" "Scripted install failed"
        fi
    else
        log_skip "FUZZING TOOLS" "feroxbuster"
    fi
}

LFI_TOOLS () {
    log_start "LFI TOOLS" "LFISuite"
    if [ ! -d "/root/OK-VPS/tools/LFISuite" ]; then
        if cd /root/OK-VPS/tools && git clone https://github.com/D35m0nd142/LFISuite.git > /dev/null 2>&1; then
            log_done "LFI TOOLS" "LFISuite"
        else
            log_fail "LFI TOOLS" "LFISuite" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "LFI TOOLS" "LFISuite"
    fi

    log_start "LFI TOOLS" "mrco24-lfi"
    if ! command -v mrco24-lfi &> /dev/null; then
        if go install github.com/mrco24/mrco24-lfi@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/mrco24-lfi /usr/local/bin/; then
            log_done "LFI TOOLS" "mrco24-lfi"
        else
            log_fail "LFI TOOLS" "mrco24-lfi" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "LFI TOOLS" "mrco24-lfi"
    fi
}

Open_Redirect () {
    log_start "OPEN REDIRECT" "open-redirect"
    if ! command -v open-redirect &> /dev/null; then
        if go install github.com/mrco24/open-redirect@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/open-redirect /usr/local/bin/; then
            log_done "OPEN REDIRECT" "open-redirect"
        else
            log_fail "OPEN REDIRECT" "open-redirect" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "OPEN REDIRECT" "open-redirect"
    fi
}

SSRF_TOOLS () {
    log_start "SSRF TOOLS" "SSRFmap"
    if [ ! -d "/root/OK-VPS/tools/SSRFmap" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/swisskyrepo/SSRFmap > /dev/null 2>&1 &&
            cd SSRFmap &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "SSRF TOOLS" "SSRFmap"
        else
            log_fail "SSRF TOOLS" "SSRFmap" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SSRF TOOLS" "SSRFmap"
    fi

    log_start "SSRF TOOLS" "Gopherus"
    if [ ! -d "/root/OK-VPS/tools/Gopherus" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/tarunkant/Gopherus.git > /dev/null 2>&1 &&
            cd Gopherus &&
            chmod +x install.sh &&
            ./install.sh > /dev/null 2>&1
        ); then
            log_done "SSRF TOOLS" "Gopherus"
        else
            log_fail "SSRF TOOLS" "Gopherus" "Scripted install failed"
        fi
    else
        log_skip "SSRF TOOLS" "Gopherus"
    fi

    log_start "SSRF TOOLS" "Interactsh-client"
    if ! command -v interactsh-client &> /dev/null; then
        if GO111MODULE=on go install -v github.com/projectdiscovery/interactsh/cmd/interactsh-client@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/interactsh-client /usr/local/bin/; then
            log_done "SSRF TOOLS" "Interactsh-client"
        else
            log_fail "SSRF TOOLS" "Interactsh-client" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "SSRF TOOLS" "Interactsh-client"
    fi
}

Http_Request_Smuggling () {
    log_start "HTTP REQUEST SMUGGLING" "http-request-smuggling"
    if [ ! -d "/root/OK-VPS/tools/http-request-smuggling" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/anshumanpattnaik/http-request-smuggling.git > /dev/null 2>&1 &&
            cd http-request-smuggling &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "HTTP REQUEST SMUGGLING" "http-request-smuggling"
        else
            log_fail "HTTP REQUEST SMUGGLING" "http-request-smuggling" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "HTTP REQUEST SMUGGLING" "http-request-smuggling"
    fi
}

SSTI_TOOLS () {
    log_start "SSTI TOOLS" "tplmap"
    if [ ! -d "/root/OK-VPS/tools/tplmap" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/epinna/tplmap.git > /dev/null 2>&1 &&
            cd tplmap &&
            pip3 install -r requirements.txt > /dev/null 2>&1 # FIXED: Using pip3
        ); then
            log_done "SSTI TOOLS" "tplmap"
        else
            log_fail "SSTI TOOLS" "tplmap" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SSTI TOOLS" "tplmap"
    fi
}

API_TOOLS () {
    log_start "API TOOLS" "Kiterunner"
    if ! command -v kr &> /dev/null; then
        KITERUNNERVER="1.0.2" # Assuming a working version for now
        if (
            cd /root/OK-VPS/tools/file &&
            wget -q https://github.com/assetnote/kiterunner/releases/download/v"$KITERUNNERVER"/kiterunner_"$KITERUNNERVER"_linux_amd64.tar.gz &&
            tar xvf kiterunner_"$KITERUNNERVER"_linux_amd64.tar.gz > /dev/null 2>&1 &&
            mv -f kr /usr/local/bin
        ); then
            log_done "API TOOLS" "Kiterunner"
        else
            log_fail "API TOOLS" "Kiterunner" "Binary download/setup failed"
        fi

        log_start "API TOOLS" "Kiterunner Wordlists"
        if (
            cd /root/OK-VPS/tools && 
            mkdir -p kiterunner-wordlists && 
            cd kiterunner-wordlists &&
            wget -q https://wordlists-cdn.assetnote.io/data/kiterunner/routes-large.kite.tar.gz &&
            wget -q https://wordlists-cdn.assetnote.io/data/kiterunner/routes-small.kite.tar.gz &&
            for f in *.tar.gz; do tar xf "$f" && rm -Rf "$f"; done
        ); then
            log_done "API TOOLS" "Kiterunner Wordlists"
        else
            log_fail "API TOOLS" "Kiterunner Wordlists" "Wordlist download/extract failed"
        fi
    else
        log_skip "API TOOLS" "Kiterunner"
        log_skip "API TOOLS" "Kiterunner Wordlists"
    fi
}

WORDLISTS () {
    log_start "WORDLISTS" "SecLists"
    if [ ! -d "/root/wordlist/SecLists" ]; then
        if cd /root/wordlist && git clone https://github.com/danielmiessler/SecLists.git > /dev/null 2>&1; then
            log_done "WORDLISTS" "SecLists"
        else
            log_fail "WORDLISTS" "SecLists" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "WORDLISTS" "SecLists"
    fi

    log_start "WORDLISTS" "orwagodfather/WordList"
    if [ ! -d "/root/wordlist/WordList" ]; then
        if cd /root/wordlist && git clone https://github.com/orwagodfather/WordList.git  > /dev/null 2>&1; then
            log_done "WORDLISTS" "orwagodfather/WordList"
        else
            log_fail "WORDLISTS" "orwagodfather/WordList" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "WORDLISTS" "orwagodfather/WordList"
    fi

    log_start "WORDLISTS" "mrco24-wordlist"
    if [ ! -d "/root/wordlist/mrco24-wordlist" ]; then
        if cd /root/wordlist && git clone https://github.com/mrco24/mrco24-wordlist.git > /dev/null 2>&1; then
            log_done "WORDLISTS" "mrco24-wordlist"
        else
            log_fail "WORDLISTS" "mrco24-wordlist" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "WORDLISTS" "mrco24-wordlist"
    fi
}

VULNS_XSS () {
    log_start "VULNERABILITY - XSS" "Dalfox"
    if ! command -v dalfox &> /dev/null; then
        if GO111MODULE=on go install -v github.com/hahwul/dalfox/v2@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/dalfox /usr/local/bin/; then
            log_done "VULNERABILITY - XSS" "Dalfox"
        else
            log_fail "VULNERABILITY - XSS" "Dalfox" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "Dalfox"
    fi

    log_start "VULNERABILITY - XSS" "Cookieless"
    if ! command -v cookieless &> /dev/null; then
        if GO111MODULE=on go install -v github.com/RealLinkers/cookieless@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/cookieless /usr/local/bin/; then
            log_done "VULNERABILITY - XSS" "Cookieless"
        else
            log_fail "VULNERABILITY - XSS" "Cookieless" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "Cookieless"
    fi

    log_start "VULNERABILITY - XSS" "XSStrike"
    if [ ! -d "/root/OK-VPS/tools/XSStrike" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/s0md3v/XSStrike > /dev/null 2>&1 &&
            cd XSStrike &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY - XSS" "XSStrike"
        else
            log_fail "VULNERABILITY - XSS" "XSStrike" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "XSStrike"
    fi

    log_start "VULNERABILITY - XSS" "XSS_VIBES"
    if [ ! -d "/root/OK-VPS/tools/xss_vibes" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/faiyazahmad07/xss_vibes.git > /dev/null 2>&1 &&
            cd xss_vibes &&
            pip3 install -r requirements > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY - XSS" "XSS_VIBES"
        else
            log_fail "VULNERABILITY - XSS" "XSS_VIBES" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "XSS_VIBES"
    fi

    log_start "VULNERABILITY - XSS" "kxss"
    if ! command -v kxss &> /dev/null; then
        if go install github.com/Emoe/kxss@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/kxss /usr/local/bin/; then
            log_done "VULNERABILITY - XSS" "kxss"
        else
            log_fail "VULNERABILITY - XSS" "kxss" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "kxss"
    fi

    log_start "VULNERABILITY - XSS" "Gxss"
    if ! command -v Gxss &> /dev/null; then
        if go install github.com/KathanP19/Gxss@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/Gxss /usr/local/bin/; then
            log_done "VULNERABILITY - XSS" "Gxss"
        else
            log_fail "VULNERABILITY - XSS" "Gxss" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "Gxss"
    fi

    log_start "VULNERABILITY - XSS" "findom-xss"
    if [ ! -d "/root/OK-VPS/tools/findom-xss" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/dwisiswant0/findom-xss.git > /dev/null 2>&1 &&
            cd findom-xss &&
            chmod +x findom-xss.sh &&
            rm -rf LinkFinder && # Clean up old LinkFinder just in case
            git clone https://github.com/GerbenJavado/LinkFinder.git > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY - XSS" "findom-xss"
        else
            log_fail "VULNERABILITY - XSS" "findom-xss" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "findom-xss"
    fi

    log_start "VULNERABILITY - XSS" "Knoxnl"
    if ! command -v knoxnl >/dev/null 2>&1; then
        if run_logged "VULNERABILITY - XSS" "Knoxnl" install_pipx_tool "git+https://github.com/xnl-h4ck3r/knoxnl.git" "knoxnl"; then
            log_done "VULNERABILITY - XSS" "Knoxnl"
        fi
    else
        log_skip "VULNERABILITY - XSS" "Knoxnl"
    fi

    log_start "VULNERABILITY - XSS" "Bxss"
    if ! command -v bxss &> /dev/null; then
        if go install -v github.com/ethicalhackingplayground/bxss/v2/cmd/bxss@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/bxss /usr/local/bin/; then
            log_done "VULNERABILITY - XSS" "Bxss"
        else
            log_fail "VULNERABILITY - XSS" "Bxss" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - XSS" "Bxss"
    fi
}

VULNS_SQLI () {
    log_start "VULNERABILITY - SQL Injection" "SQLmap"
    if ! command -v sqlmap &> /dev/null; then
        if apt install -y sqlmap > /dev/null 2>&1; then
            log_done "VULNERABILITY - SQL Injection" "SQLmap"
        else
            log_fail "VULNERABILITY - SQL Injection" "SQLmap" "Apt install failed (Package issue)"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "SQLmap"
    fi

    log_start "VULNERABILITY - SQL Injection" "NoSQLMap"
    if [ ! -d "/root/OK-VPS/tools/NoSQLMap" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/codingo/NoSQLMap.git > /dev/null 2>&1 &&
            cd NoSQLMap &&
            python setup.py install > /dev/null 2>&1
        ); then
            log_done "VULNERABILITY - SQL Injection" "NoSQLMap"
        else
            log_fail "VULNERABILITY - SQL Injection" "NoSQLMap" "Python setup/install failed"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "NoSQLMap"
    fi

    log_start "VULNERABILITY - SQL Injection" "Ghauri"
    if ! command -v ghauri >/dev/null 2>&1; then
        if run_logged "VULNERABILITY - SQL Injection" "Ghauri" install_pipx_tool "git+https://github.com/r0oth3x49/ghauri.git" "ghauri"; then
            log_done "VULNERABILITY - SQL Injection" "Ghauri"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "Ghauri"
    fi

    log_start "VULNERABILITY - SQL Injection" "Jeeves"
    if ! command -v Jeeves &> /dev/null; then
        if go install github.com/ferreiraklet/Jeeves@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/Jeeves /usr/local/bin/; then
            log_done "VULNERABILITY - SQL Injection" "Jeeves"
        else
            log_fail "VULNERABILITY - SQL Injection" "Jeeves" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "Jeeves"
    fi

    log_start "VULNERABILITY - SQL Injection" "time-sql"
    if ! command -v time-sql &> /dev/null; then
        if go install github.com/mrco24/time-sql@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/time-sql /usr/local/bin/; then
            log_done "VULNERABILITY - SQL Injection" "time-sql"
        else
            log_fail "VULNERABILITY - SQL Injection" "time-sql" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "time-sql"
    fi

    log_start "VULNERABILITY - SQL Injection" "mrco24-error-sql"
    if ! command -v mrco24-error-sql &> /dev/null; then
        if go install github.com/mrco24/mrco24-error-sql@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/mrco24-error-sql /usr/local/bin/; then
            log_done "VULNERABILITY - SQL Injection" "mrco24-error-sql"
        else
            log_fail "VULNERABILITY - SQL Injection" "mrco24-error-sql" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "VULNERABILITY - SQL Injection" "mrco24-error-sql"
    fi
}

CMS_SCANNER () {
    log_start "CMS SCANNER" "WPScan"
    # ruby and ruby-dev now installed in CORE section
    if ! command -v wpscan &> /dev/null; then
        if (
            gem install wpscan --no-document > /dev/null 2>&1
        ); then
            log_done "CMS SCANNER" "WPScan"
        else
            log_fail "CMS SCANNER" "WPScan" "Gem install failed (Ruby dependency issue - check core install)"
        fi
    else
        log_skip "CMS SCANNER" "WPScan"
    fi

    log_start "CMS SCANNER" "Droopescan"
    if ! command -v droopescan >/dev/null 2>&1; then
        if run_logged "CMS SCANNER" "Droopescan" install_pipx_tool "droopescan" "droopescan"; then
            log_done "CMS SCANNER" "Droopescan"
        fi
    else
        log_skip "CMS SCANNER" "Droopescan"
    fi

    log_start "CMS SCANNER" "Nrich"
    if ! command -v nrich &> /dev/null; then
        if (
            wget -q https://gitlab.com/api/v4/projects/33695681/packages/generic/nrich/latest/nrich_latest_amd64.deb &&
            DEBIAN_FRONTEND=noninteractive dpkg -i nrich_latest_amd64.deb > /dev/null 2>&1 || apt --fix-broken install -y > /dev/null 2>&1
        ); then
            log_done "CMS SCANNER" "Nrich"
        else
            log_fail "CMS SCANNER" "Nrich" "Debian package install failed"
        fi
    else
        log_skip "CMS SCANNER" "Nrich"
    fi

    log_start "CMS SCANNER" "AEM-Hacking"
    if [ ! -d "/root/OK-VPS/tools/aem-hacker" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/0ang3el/aem-hacker.git > /dev/null 2>&1 &&
            cd aem-hacker &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "CMS SCANNER" "AEM-Hacking"
        else
            log_fail "CMS SCANNER" "AEM-Hacking" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "CMS SCANNER" "AEM-Hacking"
    fi

    log_start "CMS SCANNER" "WhatWaf"
    if ! command -v whatwaf &> /dev/null; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/Ekultek/WhatWaf.git > /dev/null 2>&1 &&
            cp -f /root/OK-VPS/tools/WhatWaf/whatwaf /usr/local/bin
        ); then
            log_done "CMS SCANNER" "WhatWaf"
        else
            log_fail "CMS SCANNER" "WhatWaf" "Git clone/Binary copy failed"
        fi
    else
        log_skip "CMS SCANNER" "WhatWaf"
    fi
}

JS_HUNTING () {
    log_start "JS FILES HUNTING" "Linkfinder"
    if [ ! -d "/root/OK-VPS/tools/LinkFinder" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/GerbenJavado/LinkFinder.git > /dev/null 2>&1 &&
            cd LinkFinder &&
            pip3 install -r requirements.txt > /dev/null 2>&1 &&
            python3 setup.py install > /dev/null 2>&1
        ); then
            log_done "JS FILES HUNTING" "Linkfinder"
        else
            log_fail "JS FILES HUNTING" "Linkfinder" "Pip3 install/Python setup failed"
        fi
    else
        log_skip "JS FILES HUNTING" "Linkfinder"
    fi

    log_start "JS FILES HUNTING" "SecretFinder"
    if [ ! -d "/root/OK-VPS/tools/SecretFinder" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/m4ll0k/SecretFinder.git > /dev/null 2>&1 &&
            cd SecretFinder &&
            pip3 install -r requirements.txt jsbeautifier lxml > /dev/null 2>&1
        ); then
            log_done "JS FILES HUNTING" "SecretFinder"
        else
            log_fail "JS FILES HUNTING" "SecretFinder" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "JS FILES HUNTING" "SecretFinder"
    fi

    log_start "JS FILES HUNTING" "subjs"
    if ! command -v subjs &> /dev/null; then
        if (
            cd /root/OK-VPS/tools/file &&
            wget -q https://github.com/lc/subjs/releases/download/v1.0.1/subjs_1.0.1_linux_amd64.tar.gz &&
            tar xvf subjs_1.0.1_linux_amd64.tar.gz > /dev/null 2>&1 &&
            mv -f subjs /usr/bin/subjs
        ); then
            log_done "JS FILES HUNTING" "subjs"
        else
            log_fail "JS FILES HUNTING" "subjs" "Binary download/setup failed"
        fi
    else
        log_skip "JS FILES HUNTING" "subjs"
    fi

    log_start "JS FILES HUNTING" "Getjs"
    if ! command -v getJS &> /dev/null; then
        if go install github.com/003random/getJS/v2@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/getJS /usr/local/bin/; then
            log_done "JS FILES HUNTING" "Getjs"
        else
            log_fail "JS FILES HUNTING" "Getjs" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "JS FILES HUNTING" "Getjs"
    fi

    log_start "JS FILES HUNTING" "Jsscanner"
    if [ ! -d "/root/OK-VPS/tools/JSScanner" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/dark-warlord14/JSScanner > /dev/null 2>&1 &&
            cd JSScanner/ &&
            bash install.sh > /dev/null 2>&1
        ); then
            log_done "JS FILES HUNTING" "Jsscanner"
        else
            log_fail "JS FILES HUNTING" "Jsscanner" "Scripted install failed"
        fi
    else
        log_skip "JS FILES HUNTING" "Jsscanner"
    fi
}

GIT_HUNTING() {
    log_start "GIT HUNTING" "GitDorker"
    if [ ! -d "/root/OK-VPS/tools/GitDorker" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/obheda12/GitDorker.git > /dev/null 2>&1 &&
            cd GitDorker &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "GIT HUNTING" "GitDorker"
        else
            log_fail "GIT HUNTING" "GitDorker" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "GIT HUNTING" "GitDorker"
    fi

    log_start "GIT HUNTING" "gitGraber"
    if [ ! -d "/root/OK-VPS/tools/gitGraber" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/hisxo/gitGraber.git > /dev/null 2>&1 &&
            cd gitGraber &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "GIT HUNTING" "gitGraber"
        else
            log_fail "GIT HUNTING" "gitGraber" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "GIT HUNTING" "gitGraber"
    fi

    log_start "GIT HUNTING" "GitHacker"
    if ! command -v githacker >/dev/null 2>&1; then
        if run_logged "GIT HUNTING" "GitHacker" install_pipx_tool "githacker" "githacker" "3.12"; then
            log_done "GIT HUNTING" "GitHacker"
        fi
    else
        log_skip "GIT HUNTING" "GitHacker"
    fi

    log_start "GIT HUNTING" "GitTools"
    if [ ! -d "/root/OK-VPS/tools/GitTools" ]; then
        if cd /root/OK-VPS/tools && git clone https://github.com/internetwache/GitTools.git > /dev/null 2>&1; then
            log_done "GIT HUNTING" "GitTools"
        else
            log_fail "GIT HUNTING" "GitTools" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "GIT HUNTING" "GitTools"
    fi
}

SENSITIVE_FINDING() {
    log_start "SENSITIVE FINDING TOOLS" "DumpsterDiver"
    if [ ! -d "/root/OK-VPS/tools/DumpsterDiver" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/securing/DumpsterDiver.git > /dev/null 2>&1 &&
            cd DumpsterDiver &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "SENSITIVE FINDING TOOLS" "DumpsterDiver"
        else
            log_fail "SENSITIVE FINDING TOOLS" "DumpsterDiver" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "SENSITIVE FINDING TOOLS" "DumpsterDiver"
    fi

    log_start "SENSITIVE FINDING TOOLS" "EarlyBird"
    if [ ! -d "/root/OK-VPS/tools/earlybird" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/americanexpress/earlybird.git > /dev/null 2>&1 &&
            cd earlybird &&
            ./build.sh > /dev/null 2>&1 &&
            ./install.sh > /dev/null 2>&1
        ); then
            log_done "SENSITIVE FINDING TOOLS" "EarlyBird"
        else
            log_fail "SENSITIVE FINDING TOOLS" "EarlyBird" "Scripted build/install failed"
        fi
    else
        log_skip "SENSITIVE FINDING TOOLS" "EarlyBird"
    fi

    log_start "SENSITIVE FINDING TOOLS" "Ripgrep"
    if ! command -v rg &> /dev/null; then
        if apt install -y ripgrep > /dev/null 2>&1; then
            log_done "SENSITIVE FINDING TOOLS" "Ripgrep"
        else
            log_fail "SENSITIVE FINDING TOOLS" "Ripgrep" "Apt install failed (Package issue)"
        fi
    else
        log_skip "SENSITIVE FINDING TOOLS" "Ripgrep"
    fi

    log_start "SENSITIVE FINDING TOOLS" "Gau-Expose"
    if [ ! -d "/root/OK-VPS/tools/Gau-Expose" ]; then
        if cd /root/OK-VPS/tools && git clone https://github.com/tamimhasan404/Gau-Expose.git > /dev/null 2>&1; then
            log_done "SENSITIVE FINDING TOOLS" "Gau-Expose"
        else
            log_fail "SENSITIVE FINDING TOOLS" "Gau-Expose" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "SENSITIVE FINDING TOOLS" "Gau-Expose"
    fi

    log_start "SENSITIVE FINDING TOOLS" "Mantra"
    if ! command -v mantra >/dev/null 2>&1; then
        if run_logged "SENSITIVE FINDING TOOLS" "Mantra" install_go_tool "github.com/brosck/mantra@latest" "mantra"; then
            log_done "SENSITIVE FINDING TOOLS" "Mantra"
        fi
    else
        log_skip "SENSITIVE FINDING TOOLS" "Mantra"
    fi
}

Find_Web_Technologies(){
    log_start "USEFUL TOOLS" "wappalyzer-cli"
    if [ ! -d "/root/OK-VPS/tools/wappalyzer-cli" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/gokulapap/wappalyzer-cli  > /dev/null 2>&1 &&
            cd wappalyzer-cli &&
            pip3 install . > /dev/null 2>&1
        ); then
            log_done "USEFUL TOOLS" "wappalyzer-cli"
        else
            log_fail "USEFUL TOOLS" "wappalyzer-cli" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "USEFUL TOOLS" "wappalyzer-cli"
    fi
}

USEFUL_TOOLS () {
    log_start "USEFUL TOOLS" "Oralyzer"
    if [ ! -d "/root/OK-VPS/tools/Oralyzer" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/r0075h3ll/Oralyzer.git > /dev/null 2>&1 &&
            cd Oralyzer &&
            pip3 install -r requirements.txt > /dev/null 2>&1
        ); then
            log_done "USEFUL TOOLS" "Oralyzer"
        else
            log_fail "USEFUL TOOLS" "Oralyzer" "Pip3 install failed (Dependency/Compilation error)"
        fi
    else
        log_skip "USEFUL TOOLS" "Oralyzer"
    fi

    log_start "USEFUL TOOLS" "Cf-hero"
    if ! command -v cf-hero &> /dev/null; then
        if go install -v github.com/musana/cf-hero/cmd/cf-hero@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/cf-hero /usr/local/bin/; then
            log_done "USEFUL TOOLS" "Cf-hero"
        else
            log_fail "USEFUL TOOLS" "Cf-hero" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "Cf-hero"
    fi

    log_start "USEFUL TOOLS" "Notify"
    if ! command -v notify &> /dev/null; then
        if go install -v github.com/projectdiscovery/notify/cmd/notify@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/notify /usr/local/bin/; then
            log_done "USEFUL TOOLS" "Notify"
        else
            log_fail "USEFUL TOOLS" "Notify" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "Notify"
    fi

    log_start "USEFUL TOOLS" "tok"
    if ! command -v tok &> /dev/null; then
        if go install github.com/mrco24/tok@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/tok /usr/local/bin/; then
            log_done "USEFUL TOOLS" "tok"
        else
            log_fail "USEFUL TOOLS" "tok" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "tok"
    fi

    log_start "USEFUL TOOLS" "gau"
    if ! command -v gau &> /dev/null; then
        if GO111MODULE=on go install -v github.com/lc/gau@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gau /usr/local/bin/; then
            log_done "USEFUL TOOLS" "gau"
        else
            log_fail "USEFUL TOOLS" "gau" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "gau"
    fi

    log_start "USEFUL TOOLS" "anti-burl"
    if ! command -v anti-burl &> /dev/null; then
        if go install github.com/tomnomnom/hacks/anti-burl@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/anti-burl /usr/local/bin/; then
            log_done "USEFUL TOOLS" "anti-burl"
        else
            log_fail "USEFUL TOOLS" "anti-burl" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "anti-burl"
    fi

    log_start "USEFUL TOOLS" "unfurl"
    if ! command -v unfurl &> /dev/null; then
        if go install github.com/tomnomnom/unfurl@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/unfurl /usr/local/bin/; then
            log_done "USEFUL TOOLS" "unfurl"
        else
            log_fail "USEFUL TOOLS" "unfurl" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "unfurl"
    fi

    log_start "USEFUL TOOLS" "anew"
    if ! command -v anew &> /dev/null; then
        if go install github.com/tomnomnom/anew@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/anew /usr/local/bin/; then
            log_done "USEFUL TOOLS" "anew"
        else
            log_fail "USEFUL TOOLS" "anew" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "anew"
    fi

    log_start "USEFUL TOOLS" "fff"
    if ! command -v fff &> /dev/null; then
        if go install github.com/tomnomnom/fff@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/fff /usr/local/bin/; then
            log_done "USEFUL TOOLS" "fff"
        else
            log_fail "USEFUL TOOLS" "fff" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "fff"
    fi

    log_start "USEFUL TOOLS" "subzy"
    if ! command -v subzy &> /dev/null; then
        if go install -v github.com/PentestPad/subzy@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/subzy /usr/local/bin/; then
            log_done "USEFUL TOOLS" "subzy"
        else
            log_fail "USEFUL TOOLS" "subzy" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "subzy"
    fi

    log_start "USEFUL TOOLS" "gron"
    if ! command -v gron &> /dev/null; then
        if go install github.com/tomnomnom/gron@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/gron /usr/local/bin/; then
            log_done "USEFUL TOOLS" "gron"
        else
            log_fail "USEFUL TOOLS" "gron" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "gron"
    fi

    log_start "USEFUL TOOLS" "qsreplace"
    if ! command -v qsreplace &> /dev/null; then
        if go install github.com/tomnomnom/qsreplace@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/qsreplace /usr/local/bin/; then
            log_done "USEFUL TOOLS" "qsreplace"
        else
            log_fail "USEFUL TOOLS" "qsreplace" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "qsreplace"
    fi

    log_start "USEFUL TOOLS" "Interlace"
    if [ ! -d "/root/OK-VPS/tools/Interlace" ]; then
        if (
            cd /root/OK-VPS/tools && 
            git clone https://github.com/codingo/Interlace.git > /dev/null 2>&1 &&
            cd Interlace &&
            python3 setup.py install > /dev/null 2>&1
        ); then
            log_done "USEFUL TOOLS" "Interlace"
        else
            log_fail "USEFUL TOOLS" "Interlace" "Python setup/install failed"
        fi
    else
        log_skip "USEFUL TOOLS" "Interlace"
    fi

    log_start "USEFUL TOOLS" "jq"
    if ! command -v jq &> /dev/null; then
        if apt install -y jq > /dev/null 2>&1; then
            log_done "USEFUL TOOLS" "jq"
        else
            log_fail "USEFUL TOOLS" "jq" "Apt install failed (Package issue)"
        fi
    else
        log_skip "USEFUL TOOLS" "jq"
    fi

    log_start "USEFUL TOOLS" "cf_check"
    if ! command -v cf-check &> /dev/null; then
        if go install github.com/dwisiswant0/cf-check@latest > /dev/null 2>&1 && ln -s -f ~/go/bin/cf-check /usr/local/bin/; then
            log_done "USEFUL TOOLS" "cf_check"
        else
            log_fail "USEFUL TOOLS" "cf_check" "Go install failed (Compilation/Network error)"
        fi
    else
        log_skip "USEFUL TOOLS" "cf_check"
    fi

    log_start "USEFUL TOOLS" "Tmux"
    if ! command -v tmux &> /dev/null; then
        if apt install -y tmux > /dev/null 2>&1; then
            log_done "USEFUL TOOLS" "Tmux"
        else
            log_fail "USEFUL TOOLS" "Tmux" "Apt install failed (Package issue)"
        fi
    else
        log_skip "USEFUL TOOLS" "Tmux"
    fi

    log_start "USEFUL TOOLS" "SploitScan"
    if [ ! -d "/root/OK-VPS/tools/SploitScan" ]; then
        if cd /root/OK-VPS/tools && git clone https://github.com/xaitax/SploitScan.git > /dev/null 2>&1; then
            log_done "USEFUL TOOLS" "SploitScan"
        else
            log_fail "USEFUL TOOLS" "SploitScan" "Git clone failed (Network/Repository issue)"
        fi
    else
        log_skip "USEFUL TOOLS" "SploitScan"
    fi
}

# --- Execution Flow ---
echo -e "${YELLOW}Starting all tool installation functions...${NC}"
SUBDOMAINS_ENUMERATION
DNS_RESOLVER
VISUAL_tools
HTTP_PROBE
WEB_CRAWLING
NETWORK_SCANNER
HTTP_PARAMETER
FUZZING_TOOLS
LFI_TOOLS
Open_Redirect
SSRF_TOOLS
Http_Request_Smuggling
SSTI_TOOLS
API_TOOLS
WORDLISTS
VULNS_XSS
VULNS_SQLI
CMS_SCANNER
VULNS_SCANNER
JS_HUNTING
GIT_HUNTING
SENSITIVE_FINDING
Find_Web_Technologies
USEFUL_TOOLS
publish_installed_tools

echo -e "\n${GREEN}=====================================================${NC}"
echo -e "${GREEN}BLACKBUG INSTALLATION COMPLETE!${NC}"
echo -e "${GREEN}Run './blackbug -f' to see a list of failed tools.${NC}"
echo -e "${GREEN}Run './blackbug -h' for help and usage information.${NC}"
echo -e "${GREEN}=====================================================${NC}"
echo -e "${YELLOW}Commands installed in /usr/local/bin are available to all users. Open a new terminal if a command was previously cached as missing.${NC}"

# Exit cleanly
exit 0
