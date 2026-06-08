#!/bin/bash
# Dell HPC Delivery — BCM 11.x deployment script
# Supports: RHEL/Rocky 9  |  Ubuntu 22.04+
# Version:  1.1.0  (2026-06-06)
# Written by Chad.Worsham@dell.com
# Adapted from original scripts witten by:
#  Aaron.Carr@dell.com
#  Ken.Critser@dell.com
# Special mention to Claude.AI for making the
#  development cycle shorter while also making
#  it far more annoying.

set -uo pipefail

# ---------------------------------------------------------------------------
# Paths — all file references are relative to this script
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
SCRIPTS_DIR="${SCRIPT_DIR}/scripts"
FILES_DIR="${SCRIPT_DIR}/files"
REPO_DIR="${SCRIPT_DIR}/repo"
REPO_LIVE_DIR="${SCRIPT_DIR}/repo-live"

# ---------------------------------------------------------------------------
# Error log
# ---------------------------------------------------------------------------
LOG_DIR="/var/log/dell_deploy"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/deploy_$(date +%Y%m%d_%H%M%S).log"
exec 2> >(tee -a "$LOG_FILE" >&2)
log_err() { echo "[$(date -Is)] ERROR: $*" >> "$LOG_FILE"; }
log_info() { echo "[$(date -Is)] INFO:  $*"  >> "$LOG_FILE"; }

# ---------------------------------------------------------------------------
# Color / output helpers
# ---------------------------------------------------------------------------
C_SECTION='\033[1;35m'   # bold magenta  — section headers
C_INFO='\033[0;36m'      # cyan          — informational
C_OK='\033[0;32m'        # green         — success
C_WARN='\033[0;33m'      # yellow        — warnings
C_ERR='\033[0;31m'       # red           — errors
C_PROMPT='\033[1;33m'    # bold yellow   — prompts
C_SKIP='\033[0;90m'      # dark grey     — skipped steps
C_RESET='\033[0m'

section()  { echo -e "\n${C_SECTION}══════════════════════════════════════════${C_RESET}";
             echo -e "${C_SECTION}  $*${C_RESET}";
             echo -e "${C_SECTION}══════════════════════════════════════════${C_RESET}"; log_info "SECTION: $*"; }
info()     { echo -e "${C_INFO}  --> $*${C_RESET}";    log_info "$*"; }
ok()       { echo -e "${C_OK}  ✔  $*${C_RESET}";      log_info "OK: $*"; }
warn()     { echo -e "${C_WARN}  ⚠  $*${C_RESET}";    log_info "WARN: $*"; }
err()      { echo -e "${C_ERR}  ✖  $*${C_RESET}";     log_err "$*"; }
skipped()  { echo -e "${C_SKIP}  --  $* (skipped)${C_RESET}"; }

# Run a command, log stderr on failure, return its exit code
run() {
    local desc="$1"; shift
    info "$desc"
    if "$@" >> "$LOG_FILE" 2>&1; then
        ok "$desc"
        return 0
    else
        local rc=$?
        err "$desc failed (exit $rc) — see $LOG_FILE"
        return $rc
    fi
}

# ---------------------------------------------------------------------------
# OS detection
# ---------------------------------------------------------------------------
detect_os() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS_ID="${ID,,}"           # rhel, rocky, ubuntu, debian, …
        OS_VERSION_ID="${VERSION_ID}"
        OS_MAJOR="${VERSION_ID%%.*}"
    else
        err "/etc/os-release not found — cannot detect OS"
        exit 1
    fi

    case "$OS_ID" in
        rhel|rocky|almalinux|centos)
            OS_FAMILY="rhel"
            PKG_MGR="dnf"
            PKG_INSTALL="dnf install -y"
            PKG_LOCAL="dnf localinstall -y"
            PKG_CHROOT_FLAG="--installroot"
            ;;
        ubuntu|debian)
            ;;
        ubuntu|debian)
            OS_FAMILY="ubuntu"
            PKG_MGR="apt-get"
            PKG_INSTALL="apt-get install -y"
            PKG_LOCAL="dpkg -i"
            PKG_CHROOT_FLAG="--root"
            export DEBIAN_FRONTEND=noninteractive
            ;;
        *)
            err "Unsupported OS: ${OS_ID}"
            exit 1
            ;;
    esac

    section "OS Detected: ${PRETTY_NAME:-${OS_ID} ${OS_VERSION_ID}}  [family: ${OS_FAMILY}]"
}

# ---------------------------------------------------------------------------
# cmfirstboot guard — must complete before any BCM configuration begins
# ---------------------------------------------------------------------------
wait_for_firstboot() {
    local fb="/usr/libexec/cm/cmfirstboot"

    if pgrep -f "$fb" >/dev/null 2>&1; then
        warn "cmfirstboot is still running — pausing until it completes"
        warn "Do NOT interrupt this script while waiting"
        echo ""
        while pgrep -f "$fb" >/dev/null 2>&1; do
            echo -e "${C_WARN}  ... waiting for cmfirstboot (PID: $(pgrep -f "$fb" | tr '\n' ' '))${C_RESET}"
            sleep 10
        done
        echo ""
        ok "cmfirstboot has completed — proceeding with deployment"
    else
        ok "cmfirstboot already complete — proceeding with deployment"
    fi
    log_info "cmfirstboot check passed"
}

# ---------------------------------------------------------------------------
# Prompt helper
# Prints a section banner, asks Y/n.  Returns 0 to run, 1 to skip.
# ---------------------------------------------------------------------------
prompt_section() {
    local title="$1"
    local default="${2:-y}"   # y = default yes (Y/n), n = default no (y/N)
    section "$title"
    if [[ "${default}" == "n" ]]; then
        echo -e "${C_PROMPT}Run this step? [y/N]: ${C_RESET}\c"
        read -r answer
        case "${answer,,}" in
            y|yes) return 0 ;;
            *)     skipped "$title"; return 1 ;;
        esac
    else
        echo -e "${C_PROMPT}Run this step? [Y/n]: ${C_RESET}\c"
        read -r answer
        case "${answer,,}" in
            n|no) skipped "$title"; return 1 ;;
            *)    return 0 ;;
        esac
    fi
}

# ---------------------------------------------------------------------------
# Package manager wrappers
# ---------------------------------------------------------------------------
pkg_install() {
    # pkg_install <desc> <pkg> [pkg…]
    local desc="$1"; shift
    run "$desc" $PKG_INSTALL "$@"
}

pkg_local() {
    # pkg_local <desc> <file> [file…]
    local desc="$1"; shift
    run "$desc" $PKG_LOCAL "$@"
}

pkg_local_chroot() {
    # pkg_local_chroot <desc> <chroot_path> <file> [file…]
    local desc="$1" chroot="$2"; shift 2
    run "$desc (chroot: $chroot)" $PKG_LOCAL "${PKG_CHROOT_FLAG}=${chroot}" "$@"
}

# ---------------------------------------------------------------------------
# Internet connectivity check
# Sets INTERNET_AVAILABLE=true/false — all download logic gates on this
# ---------------------------------------------------------------------------
check_internet() {
    section "Internet Connectivity Check"
    if curl -fsS --max-time 10 https://downloads.dell.com >/dev/null 2>&1; then
        INTERNET_AVAILABLE=true
        ok "Internet access confirmed"
    else
        INTERNET_AVAILABLE=false
        warn "No internet access detected — repo-live updates will be skipped"
        warn "All packages will be sourced from the local repo"
    fi
    log_info "INTERNET_AVAILABLE=${INTERNET_AVAILABLE}"
}

# ---------------------------------------------------------------------------
# repo-live version check and update-prompt framework
# For each component: compare cached version in repo-live/ against latest
# upstream. If INTERNET_AVAILABLE and newer exists, prompt to download.
# ---------------------------------------------------------------------------

# version_gte <v1> <v2> — returns 0 if v1 >= v2 using sort -V ordering
version_gte() { [ "$(printf '%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }

# extract_version <filename> — pulls the first x.y.z or x.y version from a filename
extract_version() { echo "$1" | grep -oP '\d+\.\d+(\.\d+)?' | head -1; }

# detect_latest_cuda_ver — queries dnf/apt for the highest available cuda*-toolkit version.
# Falls back to 13.1 when offline or no CUDA repo is configured.
detect_latest_cuda_ver() {
    local ver=""
    if command -v dnf &>/dev/null; then
        ver=$(dnf list available 'cuda*-toolkit' --quiet 2>/dev/null \
              | awk '/^cuda[0-9]/{print $1}' \
              | grep -oE '[0-9]+\.[0-9]+' \
              | sort -V | tail -1)
    elif command -v apt-cache &>/dev/null; then
        ver=$(apt-cache search 'cuda-toolkit' 2>/dev/null \
              | grep -oE 'cuda[0-9]+\.[0-9]+-toolkit' \
              | grep -oE '[0-9]+\.[0-9]+' \
              | sort -V | tail -1)
    fi
    echo "${ver:-13.1}"
}

# Usage: check_repo_live_component <label> <repo_live_dir> <url_latest_fn> [skip_note]
# url_latest_fn is a shell function that echoes the latest download URL
# skip_note (optional) overrides the default text shown next to option 3) Skip
check_repo_live_component() {
    local label="$1"
    local dest_dir="$2"
    local url_fn="$3"
    local skip_note="${4:-the install section will fail without this}"
    # Derive the corresponding repo/ (offline/shipped) directory from dest_dir
    local offline_dir="${REPO_DIR}${dest_dir#${REPO_LIVE_DIR}}"

    info "Checking ${label}..."

    # Show cached version from repo/ or repo-live/ upfront (like HPC-X)
    local cached_early
    cached_early=$( { ls "${offline_dir}"/ 2>/dev/null; ls "${dest_dir}"/ 2>/dev/null; } | sort -V | tail -1)
    if [ -n "$cached_early" ]; then
        info "  Cached : ${cached_early}"
    fi

    local latest_url
    latest_url=$("$url_fn" 2>/dev/null) || true

    if [ -z "$latest_url" ]; then
        if [ -n "$cached_early" ]; then
            ok "${label}: CDN unavailable — using cached version: ${cached_early}"
            return
        fi

        warn "${label}: CDN unavailable and no local installer found"
        echo ""
        echo -e "${C_INFO}  Options:${C_RESET}"
        echo -e "${C_INFO}    1) Paste a direct download URL${C_RESET}"
        echo -e "${C_INFO}    2) SCP installer to this node, then press Enter${C_RESET}"
        echo -e "${C_INFO}       Upload path: ${dest_dir}/${C_RESET}"
        echo -e "${C_INFO}    3) Skip (${skip_note})${C_RESET}"
        echo ""
        echo -e "${C_PROMPT}  Choice [1/2/3]: ${C_RESET}\c"
        read -r _acquire_choice
        case "${_acquire_choice}" in
            1)
                echo -e "${C_PROMPT}  Paste URL: ${C_RESET}\c"
                read -r _manual_url
                if [ -n "$_manual_url" ]; then
                    local _dl_file
                    _dl_file=$(basename "$_manual_url")
                    mkdir -p "$dest_dir"
                    run "Download ${label}" \
                        curl -L --progress-bar -o "${dest_dir}/${_dl_file}" "$_manual_url"
                else
                    skipped "${label} download (no URL entered)"
                fi
                ;;
            2)
                echo ""
                info "  SCP the installer to: ${dest_dir}/"
                local _wait_ans _uploaded
                while true; do
                    echo -e "${C_PROMPT}  Press Enter when upload is complete, or 's' to skip: ${C_RESET}\c"
                    read -r _wait_ans
                    if [[ "${_wait_ans,,}" == "s" ]]; then
                        skipped "${label}"
                        break
                    fi
                    _uploaded=$( { ls "${dest_dir}"/ 2>/dev/null; } | sort -V | tail -1)
                    if [ -n "$_uploaded" ]; then
                        ok "${label}: found ${_uploaded}"
                        break
                    fi
                    warn "No file found in ${dest_dir}/ — verify the upload completed, then press Enter again"
                done
                ;;
            *)
                skipped "${label}"
                ;;
        esac
        return
    fi

    local latest_file
    latest_file=$(basename "$latest_url")

    # Up to date if exact file exists in either repo/ or repo-live/
    if [ -f "${offline_dir}/${latest_file}" ] || [ -f "${dest_dir}/${latest_file}" ]; then
        info "  Latest : ${latest_file}"
        ok "${label}: up to date"
        return
    fi

    # Check both dirs for any cached version (for version comparison)
    local cached cached_ver latest_ver
    cached=$( { ls "${offline_dir}"/ 2>/dev/null; ls "${dest_dir}"/ 2>/dev/null; } | sort -V | tail -1)

    if [ -n "$cached" ]; then
        cached_ver=$(extract_version "$cached")
        latest_ver=$(extract_version "$latest_file")

        # If cached version is already >= what the upstream API reports, don't warn
        if [ -n "$cached_ver" ] && [ -n "$latest_ver" ] && version_gte "$cached_ver" "$latest_ver"; then
            ok "${label}: cached version (${cached}) is at or ahead of known release (${latest_file})"
            return
        fi

        warn "${label}: newer version available"
        info "  Cached : ${cached}"
        info "  Latest : ${latest_file}"
    else
        warn "${label}: not present in repo/ or repo-live/"
        info "  Latest : ${latest_file}"
    fi

    echo -e "${C_PROMPT}  Download latest ${label}? [Y/n]: ${C_RESET}\c"
    read -r dl_answer
    if [[ "${dl_answer,,}" != "n" ]]; then
        mkdir -p "$dest_dir"
        run "Download ${label}" \
            curl -L --progress-bar -o "${dest_dir}/${latest_file}" "$latest_url"
        # Only remove old file from repo-live/ (never touch shipped repo/)
        local live_cached
        live_cached=$(ls "${dest_dir}"/ 2>/dev/null | sort -V | grep -v "^${latest_file}$" | tail -1)
        if [ -n "$live_cached" ]; then
            rm -f "${dest_dir}/${live_cached}"
            info "Removed old cached file: ${live_cached}"
        fi
    else
        skipped "${label} download"
    fi
}

# -- URL resolver functions — one per repo-live component ------------------

check_idrac_tools_version() {
    local dest_dir="${REPO_LIVE_DIR}/common/dell"
    local cached
    cached=$(ls "${REPO_DIR}/common/dell"/Dell-iDRACTools-*.tar.gz \
                "${dest_dir}"/Dell-iDRACTools-*.tar.gz \
                2>/dev/null | sort -V | tail -1)
    local cached_file="${cached:+$(basename "$cached")}"

    info "Checking Dell iDRACTools version..."
    if [ -n "$cached_file" ]; then
        info "  Cached : ${cached_file}"
    else
        warn "  No Dell iDRACTools tarball found in repo/ or repo-live/"
    fi

    echo ""
    echo -e "${C_INFO}  To check for a newer version, visit:${C_RESET}"
    echo -e "${C_INFO}    https://www.dell.com/support/home/en-us/product-support/product/poweredge-r7725/drivers${C_RESET}"
    echo -e "${C_INFO}  Search for: Dell iDRAC Tools for Linux${C_RESET}"
    echo ""
    echo -e "${C_PROMPT}  Paste the dl.dell.com download URL (or press Enter to keep cached): ${C_RESET}\c"
    read -r new_url
    if [ -z "$new_url" ]; then
        if [ -n "$cached_file" ]; then
            ok "Dell iDRACTools: using cached ${cached_file}"
        else
            warn "Dell iDRACTools: no tarball in repo/ or repo-live/ — Section 2 will fail"
        fi
        return
    fi

    local new_file
    new_file=$(basename "$new_url")
    mkdir -p "$dest_dir"
    run "Download Dell iDRACTools" \
        curl -L --progress-bar \
            -A "Mozilla/5.0 (X11; Linux x86_64; rv:124.0) Gecko/20100101 Firefox/124.0" \
            -e "https://www.dell.com/" \
            -o "${dest_dir}/${new_file}" \
            "$new_url"
    if [ -n "$cached" ] && [ "$cached" != "${dest_dir}/${new_file}" ]; then
        rm -f "$cached"
        info "Removed old cached file: ${cached_file}"
    fi
}

check_hpcx_version() {
    local dest_dir="${REPO_LIVE_DIR}/common/mellanox/hpcx"
    local offline_dir="${REPO_DIR}/common/mellanox/hpcx"
    local api="https://downloaders.azurewebsites.net/downloaders/hpcx_downloader/helper.php"
    local cached latest_ver latest_file dl_info cached_file

    cached=$(ls "${offline_dir}"/hpcx-v*.tbz "${dest_dir}"/hpcx-v*.tbz \
             2>/dev/null | sort -V | tail -1)
    cached_file="${cached:+$(basename "$cached")}"

    info "Checking Mellanox HPC-X version..."
    if [ -n "$cached_file" ]; then
        info "  Cached : ${cached_file}"
    else
        warn "  No HPC-X tarball found in repo/ or repo-live/"
    fi

    # Query NVIDIA downloader API for latest RHEL9 / doca_ofed / CUDA13 / x86_64
    latest_ver=$(curl -fsS --max-time 10 -X POST -d "action=get_versions" "$api" 2>/dev/null \
        | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['latest'])" 2>/dev/null || true)

    if [ -n "$latest_ver" ]; then
        dl_info=$(curl -fsS --max-time 10 -X POST \
            --data-urlencode "action=get_download_info" \
            --data-urlencode "version=${latest_ver}" \
            --data-urlencode "ofed=doca_ofed" \
            --data-urlencode "ofedver=doca_ofed" \
            --data-urlencode "distro=RHEL/CentOS/Rocky" \
            --data-urlencode "os=9.0" \
            --data-urlencode "arch=x86_64" \
            "$api" 2>/dev/null || true)
        latest_file=$(echo "$dl_info" \
            | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['files'][0]['file'])" 2>/dev/null || true)
    fi

    if [ -n "$latest_file" ]; then
        info "  Latest : ${latest_file}"
        if [ "${cached_file}" = "${latest_file}" ]; then
            ok "HPC-X is up-to-date: ${cached_file}"
            return
        fi
    else
        warn "  Could not determine latest version from NVIDIA API"
    fi

    # If a cached version exists and we know the latest, ask before downloading
    if [ -n "$cached_file" ] && [ -n "$latest_file" ]; then
        echo ""
        echo -e "${C_PROMPT}  A newer version is available. Download ${latest_file}? [y/N]: ${C_RESET}\c"
        read -r dl_answer
        if [[ "${dl_answer,,}" != "y" ]]; then
            ok "HPC-X: keeping cached ${cached_file}"
            return
        fi
    fi

    echo ""
    echo -e "${C_INFO}  To download HPC-X:${C_RESET}"
    echo -e "${C_INFO}    1. Visit: https://developer.nvidia.com/networking/hpc-x${C_RESET}"
    if [ -n "$latest_ver" ]; then
        echo -e "${C_INFO}    2. Select: ${latest_ver} → doca_ofed → RHEL/CentOS/Rocky 9.0 → x86_64${C_RESET}"
    fi
    echo -e "${C_INFO}    3. Accept the EULA, then wget the file to:${C_RESET}"
    echo -e "${C_INFO}       ${dest_dir}/${C_RESET}"
    echo ""
    mkdir -p "$dest_dir"
    local new_cached hpcx_answer
    while true; do
        echo -e "${C_PROMPT}  Press Enter once the file is in place, or type 's' to skip: ${C_RESET}\c"
        read -r hpcx_answer
        if [[ "${hpcx_answer,,}" == "s" ]]; then
            warn "HPC-X: skipped — Section 6 will fail if no tarball is present"
            return
        fi
        new_cached=$(ls "${dest_dir}"/hpcx-v*.tbz 2>/dev/null | sort -V | tail -1)
        [ -n "$new_cached" ] && break
        warn "No HPC-X tarball found in ${dest_dir}/ — verify the file was copied, then press Enter again"
    done
    if [ -n "$cached" ] && [ "$cached" != "$new_cached" ]; then
        rm -f "$cached"
        info "Removed old cached file: ${cached_file}"
    fi
    ok "HPC-X: ready — $(basename "$new_cached")"
}

url_intel_oneapi() {
    # Latest Intel oneAPI unified offline installer (Base + HPC merged since 2024.x)
    # Falls back to base-toolkit filename if unified is not yet listed
    local index
    index=$(curl -fsS --max-time 15 \
        "https://registrationcenter-download.intel.com/akdlm/IRC_NAS/" 2>/dev/null)
    local file
    file=$(echo "${index}" \
        | grep -oP 'intel-oneapi-toolkit-[\d.]+_offline\.sh' \
        | sort -V | tail -1)
    if [ -z "${file}" ]; then
        file=$(echo "${index}" \
            | grep -oP 'intel-oneapi-base-toolkit-[\d.]+_offline\.sh' \
            | sort -V | tail -1)
    fi
    [ -n "${file}" ] && echo "https://registrationcenter-download.intel.com/akdlm/IRC_NAS/${file}" || true
}

url_ixgbe() {
    # Latest release asset from Intel's official GitHub repo
    curl -fsS --max-time 15 \
        "https://api.github.com/repos/intel/ethernet-linux-ixgbe/releases/latest" \
        | python3 -c "
import sys, json
d = json.load(sys.stdin)
assets = [a['browser_download_url'] for a in d.get('assets', []) if a['name'].endswith('.tar.gz')]
print(assets[0] if assets else '')
"
}


check_repo_live() {
    if [ "${INTERNET_AVAILABLE}" = false ]; then
        info "Skipping repo-live version checks — no internet access"
        return
    fi

    section "repo-live Component Version Checks"
    info "Checking for updated components — you will be prompted for each"
    echo ""

    check_idrac_tools_version
    check_hpcx_version
    check_repo_live_component \
        "Intel oneAPI"       "${REPO_LIVE_DIR}/common/intel/oneapi"   url_intel_oneapi \
        "required for HPL and MPI tests on Intel processors — install manually if needed"
    check_repo_live_component \
        "Intel ixgbe 10GbE"  "${REPO_LIVE_DIR}/common/ixgbe"          url_ixgbe



    ok "repo-live check complete"
}

# ---------------------------------------------------------------------------
# Cluster architecture — asked once at startup, stored as globals
# INTEL_NODES / AMD_NODES are referenced by Sections 1, 4, 7, and 11
# ---------------------------------------------------------------------------
INTEL_NODES=true
AMD_NODES=false

prompt_cluster_arch() {
    section "Cluster CPU Architecture"
    echo -e "${C_PROMPT}  Compute node CPU architecture?${C_RESET}"
    echo -e "${C_PROMPT}    1) Intel only  (default)${C_RESET}"
    echo -e "${C_PROMPT}    2) AMD only${C_RESET}"
    echo -e "${C_PROMPT}    3) Mixed Intel + AMD${C_RESET}"
    echo -e "${C_PROMPT}  Choice [1]: ${C_RESET}\c"
    read -r _arch_choice
    case "${_arch_choice}" in
        2|AMD|amd)
            INTEL_NODES=false
            AMD_NODES=true
            ok "Architecture: AMD only"
            ;;
        3|Both|both|Mixed|mixed)
            INTEL_NODES=true
            AMD_NODES=true
            ok "Architecture: Mixed Intel + AMD"
            ;;
        *)
            INTEL_NODES=true
            AMD_NODES=false
            ok "Architecture: Intel only"
            ;;
    esac
}

# ---------------------------------------------------------------------------
# SECTION 1 — Initial Setup
# ---------------------------------------------------------------------------
section_01_initial_setup() {
    prompt_section "Section 1: Initial Setup" || return 0

    # Target software image for all chroot/installroot operations
    BCM_IMAGE="dell-default-image"
    BCM_IMAGE_PATH="/cm/images/${BCM_IMAGE}"

    # -- Task 1: Disable graphical login / remove post-install artifacts ----
    run "Disable graphical login" systemctl set-default multi-user.target

    if [ "$OS_FAMILY" = "rhel" ]; then
        info "Removing RHEL post-install artifacts..."
        rm -f /root/original-ks.cfg
        rm -rf /root/rpmbuild
        ok "Post-install artifacts removed"
    fi
    # -----------------------------------------------------------------------

    # -- Task 2: Configure SSHD ---------------------------------------------
    info "Configuring SSHD..."
    SSHD_CFG="/etc/ssh/sshd_config"

    sed -i 's|^#*Port 22$|Port 22|'                              "$SSHD_CFG"
    sed -i 's|^#*LoginGraceTime.*|LoginGraceTime 1m|'            "$SSHD_CFG"
    sed -i 's|^#*MaxAuthTries.*|MaxAuthTries 5|'                 "$SSHD_CFG"
    sed -i 's|^#*UseDNS.*|UseDNS no|'                           "$SSHD_CFG"
    sed -i 's|^#*X11Forwarding.*|X11Forwarding yes|'            "$SSHD_CFG"
    sed -i 's|^#*X11DisplayOffset.*|X11DisplayOffset 10|'       "$SSHD_CFG"
    sed -i 's|^#*AllowTcpForwarding.*|AllowTcpForwarding yes|'  "$SSHD_CFG"

    case "$OS_FAMILY" in
        rhel)   SSHD_SVC="sshd" ;;
        ubuntu) SSHD_SVC="ssh"  ;;
    esac

    run "Restart SSHD" systemctl restart "$SSHD_SVC"
    ok "SSHD configured"
    # -----------------------------------------------------------------------

    # -- Task 3: Deploy firmware update scripts -----------------------------
    info "Deploying firmware update scripts..."
    DELL_FW_DST="/cm/shared/apps/dell/firmware/PowerEdge"
    mkdir -p "$DELL_FW_DST"

    for f in firmware_update.sh cpld_update.sh; do
        src="${SCRIPTS_DIR}/${f}"
        if [ -f "$src" ]; then
            cp "$src" "$DELL_FW_DST/"
            chmod +x "$DELL_FW_DST/${f}"
            ok "Deployed ${f}"
        else
            warn "${f} not found in ${SCRIPTS_DIR} — skipping"
        fi
    done
    # -----------------------------------------------------------------------

    # -- Task 4: Deploy Dell utility scripts --------------------------------
    DELL_DST="/cm/shared/apps/dell"
    mkdir -p "$DELL_DST"
    info "Deploying Dell utility scripts to ${DELL_DST}..."

    deploy_scripts=(
        racadm*.sh
        dell-collection*.sh
        create_tsr.sh
    )

    for pattern in "${deploy_scripts[@]}"; do
        # Expand glob relative to SCRIPT_DIR
        for src in "${SCRIPTS_DIR}"/${pattern}; do
            [ -f "$src" ] || { warn "No match for ${pattern} in ${SCRIPTS_DIR} — skipping"; break; }
            cp "$src" "$DELL_DST/"
            chmod +x "${DELL_DST}/$(basename "$src")"
            ok "Deployed $(basename "$src")"
        done
    done
    # -----------------------------------------------------------------------

    # -- Task 6: Deploy AMD scripts (if applicable) -------------------------
    if $AMD_NODES; then
        info "Deploying AMD BIOS and parameter scripts..."
        amd_scripts=(
            amd_hpc_bios_settings_step*.sh
            set_AMD_params.sh
            configure_amd_kernel_parameter.sh
        )
        for pattern in "${amd_scripts[@]}"; do
            for src in "${SCRIPTS_DIR}"/${pattern}; do
                [ -f "$src" ] || { warn "No match for ${pattern} in ${SCRIPTS_DIR} — skipping"; break; }
                cp "$src" "$DELL_DST/"
                chmod +x "${DELL_DST}/$(basename "$src")"
                ok "Deployed $(basename "$src")"
            done
        done
    else
        skipped "AMD scripts"
    fi
    # -----------------------------------------------------------------------

    # -- Task 7: Deploy Mellanox tools --------------------------------------
    info "Deploying Mellanox tools..."
    MLNX_DST="/cm/shared/apps/mellanox"
    mkdir -p "$MLNX_DST"

    # configure_fattree_sm.sh — updated for systemd (init.d ref removed)
    src="${SCRIPTS_DIR}/configure_fattree_sm.sh"
    if [ -f "$src" ]; then
        cp "$src" "$MLNX_DST/"
        chmod +x "${MLNX_DST}/configure_fattree_sm.sh"
        ok "Deployed configure_fattree_sm.sh"
    else
        warn "configure_fattree_sm.sh not found in ${SCRIPTS_DIR} — skipping"
    fi

    local splitport_src="${SCRIPTS_DIR}/splitport"
    if [ -d "$splitport_src" ]; then
        cp -r "$splitport_src" "$MLNX_DST/"
        chmod +x "${MLNX_DST}/splitport/"*.sh "${MLNX_DST}/splitport/"*.py 2>/dev/null || true
        ok "Deployed splitport scripts"
    else
        warn "splitport not found in ${SCRIPTS_DIR} — skipping"
    fi
    # -----------------------------------------------------------------------

    # -- Task 9: Set up Nvidia benchmark directory tree ---------------------
    info "Setting up Nvidia benchmark directory tree..."
    NV_BENCH="/cm/shared/apps/nvidia/benchmarks"
    mkdir -p "${NV_BENCH}/"{sampledat,hpl/logs,stream/logs,nccl/logs}

    # Benchmark scripts from SCRIPT_DIR
    bench_scripts=(
        create_shared_benchmark_file.sh
        run_nvidia_gpu*.sh
        evaluate_nvidia_gpu*.sh
        run_all_nvidia_benchmarks.sh
    )
    for pattern in "${bench_scripts[@]}"; do
        for src in "${SCRIPTS_DIR}"/${pattern}; do
            [ -f "$src" ] || { warn "No match for ${pattern} in ${SCRIPTS_DIR} — skipping"; break; }
            cp "$src" "${NV_BENCH}/"
            chmod +x "${NV_BENCH}/$(basename "$src")"
            ok "Deployed $(basename "$src")"
        done
    done

    # Supporting data files from repo
    for f in nodelist gpu_notes.txt; do
        src="${REPO_DIR}/common/nvidia/benchmarks/${f}"
        if [ -f "$src" ]; then
            cp "$src" "${NV_BENCH}/"
            ok "Deployed ${f}"
        else
            warn "${f} not found in repo — skipping"
        fi
    done

    # Sample HPL .dat files
    dat_count=0
    for src in "${FILES_DIR}/sampledat/"*.dat; do
        [ -f "$src" ] || break
        cp "$src" "${NV_BENCH}/sampledat/"
        dat_count=$(( dat_count + 1 ))
    done
    [ "$dat_count" -gt 0 ] && ok "Deployed ${dat_count} sample HPL .dat file(s)" \
                            || warn "No sample .dat files found in repo — skipping"
    # -----------------------------------------------------------------------

    # -- Task 16 (moved): Clone default-image → dell-default-image ----------
    # Must occur before any package installations into the image
    if cmsh -c "softwareimage; list" 2>/dev/null | grep -q "^${BCM_IMAGE}"; then
        info "${BCM_IMAGE} already exists — skipping clone"
    else
        info "Cloning default-image to ${BCM_IMAGE} (this may take several minutes)..."
        run "Clone default-image to ${BCM_IMAGE}" \
            cmsh -c "softwareimage; clone default-image ${BCM_IMAGE}; commit --wait"
        run "Set ${BCM_IMAGE} as default category image" \
            cmsh -c "category; use default; set softwareimage ${BCM_IMAGE}; commit"
        ok "${BCM_IMAGE} cloned and set as default category image"
    fi
    # -----------------------------------------------------------------------

    # -- Task 10: Install lshw, hwloc, ntpstat to head node and ${BCM_IMAGE}
    info "Installing lshw, hwloc, ntpstat..."
    case "$OS_FAMILY" in
        rhel)
            run "Install lshw/hwloc/ntpstat on head node" \
                dnf install -y lshw hwloc ntpstat
            run "Install lshw/hwloc/ntpstat in ${BCM_IMAGE}" \
                dnf install -y --installroot="${BCM_IMAGE_PATH}" --releasever=9 lshw hwloc ntpstat
            ;;
        ubuntu)
            run "Install lshw/hwloc/ntpstat on head node" \
                apt-get install -y lshw hwloc ntpstat
            run "Install lshw/hwloc/ntpstat in ${BCM_IMAGE}" \
                cm-chroot "${BCM_IMAGE_PATH}" apt-get install -y lshw hwloc ntpstat
            ;;
    esac
    ok "lshw, hwloc, ntpstat installed"
    # -----------------------------------------------------------------------

    # -- Task 11: Install screen on head node only --------------------------
    info "Installing screen..."
    case "$OS_FAMILY" in
        rhel)
            run "Install screen on head node" dnf install -y screen
            ;;
        ubuntu)
            run "Install screen on head node" apt-get install -y screen
            ;;
    esac
    ok "screen installed"
    # -----------------------------------------------------------------------

    # -- Task 12: Add aliases to /root/.bashrc ------------------------------
    info "Configuring /root/.bashrc aliases..."
    BASHRC="/root/.bashrc"

    declare -A aliases=(
        ["alias grep="]="alias grep='grep --color'"
        ["alias ipmi="]="alias ipmi='ipmitool -U root -P calvin -I lanplus -H '"
    )

    for guard in "${!aliases[@]}"; do
        if grep -q "$guard" "$BASHRC" 2>/dev/null; then
            info "  $(echo "${aliases[$guard]}" | cut -d= -f1) already set — skipping"
        else
            echo "${aliases[$guard]}" >> "$BASHRC"
            ok "  Added: ${aliases[$guard]}"
        fi
    done
    # -----------------------------------------------------------------------

    # -- Task 14: Set iDRAC credentials in CMDaemon -------------------------
    info "Setting iDRAC credentials in CMDaemon..."
    echo -e "${C_PROMPT}  Enter iDRAC username [root]: ${C_RESET}\c"
    read -r idrac_user
    idrac_user="${idrac_user:-root}"

    echo -e "${C_PROMPT}  Enter iDRAC password [calvin]: ${C_RESET}\c"
    read -rs idrac_pass
    echo
    idrac_pass="${idrac_pass:-calvin}"

    # username, userid, and password must all be set in a single commit
    run "Set iDRAC credentials in CMDaemon" \
        cmsh -c "partition; use base; bmcsettings; set username ${idrac_user}; set userid 2; set password ${idrac_pass}; commit"
    ok "iDRAC credentials configured in CMDaemon"
    # -----------------------------------------------------------------------

    # -- Task 15: Apply BCM configuration tweaks ----------------------------
    info "Applying BCM configuration tweaks..."

    run "Set boot loader protocol to TFTP on default category" \
        cmsh -c "category; use default; set bootloaderprotocol TFTP; commit"

    run "Set NTP fuzzy offset to 1" \
        cmsh -c "monitoring; setup; use ntp; set fuzzyoffset 1; commit"

    run "Disable MegaRAID monitoring" \
        cmsh -c "monitoring; setup; use megaraid; set disabled yes; commit"

    NODE_INSTALLER_CONF="/cm/node-installer/scripts/node-installer.conf"
    if [ -f "$NODE_INSTALLER_CONF" ]; then
        info "Reducing node-installer timeouts..."
        sed -i '/timeoutInstallMode/s/\b10\b/5/'        "$NODE_INSTALLER_CONF"
        sed -i '/timeoutConfirmNode/s/\b10\b/5/'        "$NODE_INSTALLER_CONF"
        sed -i '/timeoutNodeNotFoundNoPort/s/\b10\b/5/' "$NODE_INSTALLER_CONF"
        ok "Node-installer timeouts reduced (10→5)"
    else
        warn "${NODE_INSTALLER_CONF} not found — timeout tweaks skipped"
    fi
    # -----------------------------------------------------------------------

    # -- Task 17: Disable rsync extended attributes in dell-default-image ---
    info "Disabling rsync extended attributes in ${BCM_IMAGE}..."
    run "Set rsyncxattr no on ${BCM_IMAGE}" \
        cmsh -c "fspart; use ${BCM_IMAGE_PATH}; set rsyncxattr no; commit"
    ok "rsync extended attributes disabled on ${BCM_IMAGE}"
    # -----------------------------------------------------------------------

    # -- Task 21: Build and install Intel ixgbe 10GbE driver ----------------
    info "Installing Intel ixgbe 10GbE driver into ${BCM_IMAGE}..."

    ixgbe_tgz=$(ls "${REPO_DIR}/common/ixgbe/ixgbe-"*.tar.gz \
                   "${REPO_LIVE_DIR}/common/ixgbe/ixgbe-"*.tar.gz \
                   2>/dev/null | sort -V | tail -1)

    if [ -z "$ixgbe_tgz" ]; then
        warn "ixgbe tarball not found in repo/ or repo-live/common/ixgbe/"
        warn "Place ixgbe-*.tar.gz from https://github.com/intel/ethernet-linux-ixgbe/releases"
        warn "in ${REPO_LIVE_DIR}/common/ixgbe/ and re-run to install the driver"
    else
        IXGBE_VER=$(basename "$ixgbe_tgz" | grep -oP '[\d.]+(?=\.tar)')
        info "Found ixgbe ${IXGBE_VER} — building for ${BCM_IMAGE}"

        # Determine kernel version and header path from the image
        KVER=$(ls "${BCM_IMAGE_PATH}/lib/modules/" 2>/dev/null | sort -V | tail -1)
        if [ -z "$KVER" ]; then
            warn "No kernel found in ${BCM_IMAGE_PATH}/lib/modules/ — ixgbe build skipped"
        else
            case "$OS_FAMILY" in
                rhel)   KDIR="${BCM_IMAGE_PATH}/usr/src/kernels/${KVER}" ;;
                ubuntu) KDIR="${BCM_IMAGE_PATH}/usr/src/linux-headers-${KVER}" ;;
            esac

            # Install kernel headers into image if not already present
            if [ ! -d "$KDIR" ]; then
                info "Installing kernel headers for ${KVER} into ${BCM_IMAGE}..."
                case "$OS_FAMILY" in
                    rhel)
                        run "Install kernel-devel in ${BCM_IMAGE}" \
                            dnf install -y --installroot="${BCM_IMAGE_PATH}" \
                                "kernel-devel-${KVER}"
                        ;;
                    ubuntu)
                        mount --bind /proc "${BCM_IMAGE_PATH}/proc"
                        mount --bind /sys  "${BCM_IMAGE_PATH}/sys"
                        mount --bind /dev  "${BCM_IMAGE_PATH}/dev"
                        run "Install linux-headers in ${BCM_IMAGE}" \
                            chroot "${BCM_IMAGE_PATH}" \
                                apt-get install -y "linux-headers-${KVER}"
                        umount "${BCM_IMAGE_PATH}/proc" \
                               "${BCM_IMAGE_PATH}/sys"  \
                               "${BCM_IMAGE_PATH}/dev"
                        ;;
                esac
            fi

            if [ ! -d "$KDIR" ]; then
                err "Kernel headers still not found at ${KDIR} — ixgbe build aborted"
            else
                TMPBUILD=$(mktemp -d)
                # Ensure cleanup on exit
                trap 'rm -rf "$TMPBUILD"' EXIT

                tar -zxf "$ixgbe_tgz" -C "$TMPBUILD"
                pushd "${TMPBUILD}/ixgbe-${IXGBE_VER}/src" >/dev/null

                run "Build ixgbe ${IXGBE_VER} for kernel ${KVER}" \
                    make KERNELDIR="${KDIR}"
                run "Install ixgbe ${IXGBE_VER} into ${BCM_IMAGE}" \
                    make KERNELDIR="${KDIR}" INSTALL_MOD_PATH="${BCM_IMAGE_PATH}" install

                popd >/dev/null
                rm -rf "$TMPBUILD"
                trap - EXIT

                run "Update module dependencies in ${BCM_IMAGE}" \
                    chroot "${BCM_IMAGE_PATH}" depmod -a "${KVER}"

                ok "ixgbe ${IXGBE_VER} installed in ${BCM_IMAGE}"

                info "Generating ramdisk for ${BCM_IMAGE} (this may take a few minutes)..."
                run "Generate ramdisk for ${BCM_IMAGE}" \
                    cmsh -c "softwareimage; use ${BCM_IMAGE}; createramdisk"
                ok "Ramdisk generated for ${BCM_IMAGE}"
            fi
        fi
    fi
    # -----------------------------------------------------------------------

    # -- Task 18: Restart CMDaemon ------------------------------------------
    run "Restart CMDaemon" systemctl restart cmd
    ok "CMDaemon restarted — Section 1 complete"
    # -----------------------------------------------------------------------

}

# ---------------------------------------------------------------------------
# SECTION 2 — Dell iDRACTools (racadm + ipmitool)
# ---------------------------------------------------------------------------
section_02_idrac_tools() {
    prompt_section "Section 2: Dell iDRACTools (racadm + ipmitool)" || return 0

    local tarball
    tarball=$(ls "${REPO_DIR}/common/dell"/Dell-iDRACTools-*.tar.gz \
                 "${REPO_LIVE_DIR}/common/dell"/Dell-iDRACTools-*.tar.gz \
                 2>/dev/null | sort -V | tail -1)
    if [ -z "$tarball" ]; then
        err "No Dell iDRACTools tarball found in repo/ or repo-live/common/dell/ — skipping section"
        return 1
    fi
    info "Using tarball: $(basename "$tarball")"

    # Map OS family + major version to tarball subdirectory names
    local racadm_dir ipmitool_dir
    case "$OS_FAMILY" in
        rhel)
            racadm_dir="RHEL${OS_MAJOR}/x86_64"
            ipmitool_dir="RHEL${OS_MAJOR}_x86_64"
            ;;
        ubuntu)
            racadm_dir="UBUNTU${OS_MAJOR}/x86_64"
            ipmitool_dir="UBUNTU${OS_MAJOR}_x86_64"
            ;;
    esac

    local work_dir
    work_dir=$(mktemp -d /tmp/dell_idrac_XXXXXX)

    if ! tar -xzf "$tarball" -C "$work_dir" >> "$LOG_FILE" 2>&1; then
        err "Failed to extract iDRACTools tarball"
        rm -rf "${work_dir}"
        return 1
    fi
    ok "Extracted iDRACTools tarball"

    local idrac_root="${work_dir}/iDRACTools"

    # -- Validate package paths and file presence ----------------------------
    local racadm_pkgs="${idrac_root}/racadm/${racadm_dir}"
    local ipmitool_pkgs="${idrac_root}/ipmitool/${ipmitool_dir}"
    local pkg_ext
    case "$OS_FAMILY" in
        rhel)   pkg_ext="rpm" ;;
        ubuntu) pkg_ext="deb" ;;
    esac

    if [ ! -d "$racadm_pkgs" ]; then
        err "racadm path not found in tarball: ${racadm_pkgs}"
        rm -rf "${work_dir}"; return 1
    fi
    if [ -z "$(ls "${racadm_pkgs}"/*.${pkg_ext} 2>/dev/null)" ]; then
        err "No .${pkg_ext} files in ${racadm_pkgs} — tarball may be incomplete"
        rm -rf "${work_dir}"; return 1
    fi
    if [ ! -d "$ipmitool_pkgs" ]; then
        err "ipmitool path not found in tarball: ${ipmitool_pkgs}"
        rm -rf "${work_dir}"; return 1
    fi
    if [ -z "$(ls "${ipmitool_pkgs}"/*.${pkg_ext} 2>/dev/null)" ]; then
        err "No .${pkg_ext} files in ${ipmitool_pkgs} — tarball may be incomplete"
        rm -rf "${work_dir}"; return 1
    fi

    # -- Head node install (racadm + ipmitool) --------------------------------
    section "  Installing racadm + ipmitool to head node (${racadm_dir})"
    case "$OS_FAMILY" in
        rhel)
            run "Install racadm + ipmitool RPMs (head node)" \
                dnf localinstall -y --nogpgcheck \
                    "${racadm_pkgs}"/*.rpm \
                    "${ipmitool_pkgs}"/*.rpm
            ;;
        ubuntu)
            run "Install racadm + ipmitool debs (head node)" \
                dpkg -i \
                    "${racadm_pkgs}"/*.deb \
                    "${ipmitool_pkgs}"/*.deb
            ;;
    esac

    run "Set racadm PATH (head node)" \
        bash -c 'printf "export PATH=\"\$PATH:/opt/dell/srvadmin/sbin\"\n" > /etc/profile.d/dractools.sh'
    # shellcheck source=/dev/null
    source /etc/profile.d/dractools.sh 2>/dev/null || true

    # -- Image install — dnf/dpkg reads RPMs from host paths directly ---------
    section "  Installing racadm + ipmitool into ${BCM_IMAGE} (${racadm_dir})"
    case "$OS_FAMILY" in
        rhel)
            run "Install racadm + ipmitool RPMs (image)" \
                dnf localinstall -y --nogpgcheck \
                    --installroot="${BCM_IMAGE_PATH}" \
                    --releasever="${OS_MAJOR}" \
                    "${racadm_pkgs}"/*.rpm \
                    "${ipmitool_pkgs}"/*.rpm
            ;;
        ubuntu)
            run "Install racadm + ipmitool debs (image)" \
                dpkg --root="${BCM_IMAGE_PATH}" -i \
                    "${racadm_pkgs}"/*.deb \
                    "${ipmitool_pkgs}"/*.deb
            ;;
    esac

    run "Set racadm PATH (image)" \
        bash -c "mkdir -p \"${BCM_IMAGE_PATH}/etc/profile.d\" && \
                 printf 'export PATH=\"\$PATH:/opt/dell/srvadmin/sbin\"\n' \
                 > \"${BCM_IMAGE_PATH}/etc/profile.d/dractools.sh\""

    rm -rf "${work_dir}"
    ok "Section 2 complete — racadm and ipmitool installed to head node and ${BCM_IMAGE}"
}

# ---------------------------------------------------------------------------
# SECTION 3 — Mellanox DOCA-OFED
# ---------------------------------------------------------------------------
section_04_ofed() {
    prompt_section "Section 4: Mellanox DOCA-OFED" || return 0

    # Head node InfiniBand prompt — image always gets DOCA-OFED regardless
    echo -e "${C_PROMPT}  Does the head node have an InfiniBand card? [Y/n]: ${C_RESET}\c"
    read -r hn_answer
    local install_on_head=true
    [[ "${hn_answer,,}" == "n" ]] && install_on_head=false

    # BlueField DPU prompt — asked regardless of head node IB (GPU nodes may have DPUs)
    echo -e "${C_PROMPT}  Does this cluster use NVIDIA BlueField DPUs? [y/N]: ${C_RESET}\c"
    read -r bf_answer
    local use_bluefield=false
    [[ "${bf_answer,,}" == "y" ]] && use_bluefield=true

    # doca-all is a superset of doca-ofed; head node gets full stack if BlueField present
    local head_pkg="doca-ofed"
    $use_bluefield && head_pkg="doca-all"

    # Build distro path segment per wiki: rhel9/x86_64  or  ubuntu22.04/x86_64
    local doca_distro
    case "$OS_FAMILY" in
        rhel)   doca_distro="rhel${OS_MAJOR}/x86_64" ;;
        ubuntu) doca_distro="ubuntu${OS_VERSION_ID}/x86_64" ;;
    esac
    local doca_url="https://linux.mellanox.com/public/repo/doca/latest/${doca_distro}"

    if $install_on_head; then
        # -- Prerequisites (head node) -----------------------------------------
        section "  DOCA-OFED prerequisites (head node)"
        case "$OS_FAMILY" in
            rhel)
                run "Install EPEL" \
                    dnf install -y epel-release
                run "Install build prerequisites" \
                    dnf install -y dkms gcc make perl \
                        "kernel-devel-$(uname -r)" "kernel-headers-$(uname -r)"
                ;;
            ubuntu)
                run "Install build prerequisites" \
                    apt-get install -y dkms gcc make perl "linux-headers-$(uname -r)"
                ;;
        esac

        # -- Head node: DOCA repo ----------------------------------------------
        section "  Setting up DOCA repo (head node)"
        case "$OS_FAMILY" in
            rhel)
                info "Writing /etc/yum.repos.d/doca.repo"
                cat > /etc/yum.repos.d/doca.repo <<EOF
[doca]
name=NVIDIA DOCA
baseurl=${doca_url}/
enabled=1
gpgcheck=1
gpgkey=${doca_url}/GPG-KEY-Mellanox.pub
EOF
                run "Import Mellanox GPG key" \
                    rpm --import "${doca_url}/GPG-KEY-Mellanox.pub" || return 1
                run "Refresh DNF metadata" dnf makecache || return 1
                ;;
            ubuntu)
                info "Writing /etc/apt/sources.list.d/doca.list"
                echo "deb [trusted=yes] ${doca_url}/ ./" \
                    > /etc/apt/sources.list.d/doca.list
                run "Import Mellanox GPG key" bash -c \
                    "curl -fsSL '${doca_url}/GPG-KEY-Mellanox.pub' \
                     | gpg --dearmor -o /etc/apt/trusted.gpg.d/mellanox-doca.gpg" || return 1
                run "Update APT cache" apt-get update || return 1
                ;;
        esac

        # -- Head node: install ------------------------------------------------
        section "  Installing ${head_pkg} on head node"
        case "$OS_FAMILY" in
            rhel)
                if $use_bluefield; then
                    run "Install doca-all + BlueField tools" \
                        dnf install -y --nogpgcheck doca-all mlnx-fw-updater rshim doca-installer || return 1
                else
                    run "Install doca-ofed" \
                        dnf install -y --nogpgcheck doca-ofed mlnx-fw-updater || return 1
                fi
                ;;
            ubuntu)
                if $use_bluefield; then
                    run "Install doca-all + BlueField tools" \
                        apt-get install -y doca-all mlnx-fw-updater rshim doca-installer || return 1
                else
                    run "Install doca-ofed" \
                        apt-get install -y doca-ofed mlnx-fw-updater || return 1
                fi
                ;;
        esac

        if $use_bluefield; then
            run "Enable rshim service" systemctl enable rshim --now
            info "BFB flashing: bfb-install --rshim rshim0 --bfb <bundle.bfb>"
            info "Fleet flash:  doca-installer -b <bundle.bfb> -c <config-file>"
        fi
    else
        info "Skipping head node DOCA-OFED install (no InfiniBand card on head node)"
    fi

    # -- dell-default-image: DOCA repo ---------------------------------------
    # Image always gets doca-ofed; compute nodes need IB drivers, not DPU mgmt tools
    section "  Setting up DOCA repo in ${BCM_IMAGE}"
    case "$OS_FAMILY" in
        rhel)
            mkdir -p "${BCM_IMAGE_PATH}/etc/yum.repos.d"
            info "Writing doca.repo into image"
            cat > "${BCM_IMAGE_PATH}/etc/yum.repos.d/doca.repo" <<EOF
[doca]
name=NVIDIA DOCA
baseurl=${doca_url}/
enabled=1
gpgcheck=1
gpgkey=${doca_url}/GPG-KEY-Mellanox.pub
EOF
            run "Import Mellanox GPG key into image" \
                rpm --root "${BCM_IMAGE_PATH}" --import \
                    "${doca_url}/GPG-KEY-Mellanox.pub" || return 1
            ;;
        ubuntu)
            mkdir -p "${BCM_IMAGE_PATH}/etc/apt/sources.list.d" \
                     "${BCM_IMAGE_PATH}/etc/apt/trusted.gpg.d"
            echo "deb [trusted=yes] ${doca_url}/ ./" \
                > "${BCM_IMAGE_PATH}/etc/apt/sources.list.d/doca.list"
            run "Import Mellanox GPG key into image" bash -c \
                "curl -fsSL '${doca_url}/GPG-KEY-Mellanox.pub' \
                 | gpg --dearmor -o '${BCM_IMAGE_PATH}/etc/apt/trusted.gpg.d/mellanox-doca.gpg'" || return 1
            ;;
    esac

    # -- dell-default-image: kernel-devel + doca-ofed ------------------------
    local kver
    kver=$(ls "${BCM_IMAGE_PATH}/lib/modules/" | sort -V | tail -1)
    info "Image kernel version: ${kver}"

    section "  Installing doca-ofed into ${BCM_IMAGE}"
    case "$OS_FAMILY" in
        rhel)
            # kernel-devel in image lets DKMS build modules on first node boot
            run "Install kernel-devel into image" \
                dnf install -y --installroot="${BCM_IMAGE_PATH}" \
                    --releasever="${OS_MAJOR}" "kernel-devel-${kver}"
            run "Install doca-ofed into image" \
                dnf install -y --nogpgcheck --installroot="${BCM_IMAGE_PATH}" \
                    --releasever="${OS_MAJOR}" doca-ofed || return 1
            ;;
        ubuntu)
            run "Update APT cache in image" \
                chroot "${BCM_IMAGE_PATH}" apt-get update
            run "Install linux-headers into image" \
                chroot "${BCM_IMAGE_PATH}" apt-get install -y "linux-headers-${kver}"
            run "Install doca-ofed into image" \
                chroot "${BCM_IMAGE_PATH}" apt-get install -y doca-ofed || return 1
            ;;
    esac

    # -- Subnet manager (BCM preferred method) --------------------------------
    section "  Configuring InfiniBand subnet manager"
    if $install_on_head; then
        run "Assign subnetmanager role to head node" \
            cmsh -c "device roles master; assign subnetmanager; commit"
    else
        info "Head node has no IB — assign subnet manager manually to a compute node:"
        info "  cmsh -c \"device roles <nodename>; assign subnetmanager; commit\""
    fi

    if $install_on_head; then
        ok "Section 4 complete — DOCA-OFED installed on head node and in ${BCM_IMAGE}"
    else
        ok "Section 4 complete — DOCA-OFED installed in ${BCM_IMAGE} (head node skipped)"
    fi
}

# ---------------------------------------------------------------------------
# SECTION 4 — Create Users
# ---------------------------------------------------------------------------
section_05_create_users() {
    prompt_section "Section 5: Create Users (HPL benchmark user)" || return 0

    # -- dell group (idempotent) ---------------------------------------------
    section "  Creating 'dell' group in BCM"
    if cmsh -c "group list" 2>/dev/null | awk '{print $2}' | grep -qx "dell"; then
        ok "Group 'dell' already exists — skipping"
    else
        run "Add 'dell' group"    cmsh -c "group; add dell; commit"
        run "Set 'dell' GID 4995" cmsh -c "group; use dell; set id 4995; commit"
    fi

    # -- hpl user (idempotent) -----------------------------------------------
    section "  Creating 'hpl' user in BCM"
    if cmsh -c "user list" 2>/dev/null | awk '{print $2}' | grep -qx "hpl"; then
        ok "User 'hpl' already exists — skipping creation"
    else
        run "Add 'hpl' user"            cmsh -c "user; add hpl; commit"
        run "Set hpl UID 4999"          cmsh -c "user; use hpl; set id 4999; commit"
        run "Set hpl GID (dell group)"  cmsh -c "user; use hpl; set groupid 4995; commit"
        run "Remove auto-created hpl group" \
            bash -c "cmsh -c 'group list' | awk '{print \$2}' | grep -qx hpl && \
                     cmsh -c 'group; remove hpl; commit' || true"
        run "Clear hpl password"        cmsh -c "user; use hpl; clear password; commit"
        run "Set hpl common name" \
            cmsh -c "user; use hpl; set commonname \"High Performance Linpack\"; commit"
    fi

    # -- Resolve hpl home directory ------------------------------------------
    local hpl_home
    hpl_home=$(cmsh -c "user; use hpl; get homedirectory" 2>/dev/null | tail -1)
    if [ -z "$hpl_home" ]; then
        err "Could not determine hpl home directory from cmsh — aborting section"
        return 1
    fi
    info "HPL home directory: ${hpl_home}"

    # Back up .bashrc before modification
    [ -f "${hpl_home}/.bashrc" ] && cp -p "${hpl_home}/.bashrc" "${hpl_home}/.bashrc-bak"

    # -- Directory structure -------------------------------------------------
    section "  Creating HPL benchmark directory structure"
    run "Create HPL subdirectories" \
        mkdir -p \
            "${hpl_home}/bin" \
            "${hpl_home}/single/logs" \
            "${hpl_home}/pairs/logs" \
            "${hpl_home}/rack/logs" \
            "${hpl_home}/full/logs" \
            "${hpl_home}/alltoall" \
            "${hpl_home}/stream"

    # -- Copy benchmark scripts ----------------------------------------------
    section "  Copying benchmark scripts to HPL home"
    local s
    for s in \
        bibw.sh \
        execute_bibw.sh \
        evaluate_bibw.sh \
        evaluate_bibw_alt.sh \
        evaluate_hpl_singles.sh \
        evaluate_hpl_pairs.sh \
        evaluate_stream.sh \
        hpl_calculate_N.sh \
        hpl_efficiency_calc.sh \
        hpl_theoretical_peak_calc.sh \
        run_pairs.sh \
        mpitest.slurm \
        mpitest.ge \
        mpitest.pbs \
        mpitest.torque
    do
        if [ -f "${SCRIPTS_DIR}/${s}" ]; then
            cp "${SCRIPTS_DIR}/${s}" "${hpl_home}/"
            chmod +x "${hpl_home}/${s}"
        else
            skipped "${s} (not found in scripts/)"
        fi
    done

    # scripts that go into specific subdirectories
    if [ -f "${SCRIPTS_DIR}/execute_alltoall.sh" ]; then
        cp "${SCRIPTS_DIR}/execute_alltoall.sh" "${hpl_home}/alltoall/"
        chmod +x "${hpl_home}/alltoall/execute_alltoall.sh"
        ok "Copied execute_alltoall.sh → alltoall/"
    else
        skipped "execute_alltoall.sh (not found in scripts/)"
    fi
    if [ -f "${SCRIPTS_DIR}/runhpl.sh" ]; then
        cp "${SCRIPTS_DIR}/runhpl.sh" "${hpl_home}/full/"
        chmod +x "${hpl_home}/full/runhpl.sh"
        ok "Copied runhpl.sh → full/"
    else
        skipped "runhpl.sh (not found in scripts/)"
    fi

    # -- Copy HPL dat files from files/ ----------------------------------------
    section "  Copying HPL input files"
    local hpl_files="${FILES_DIR}/hplfiles"
    if [ -f "${hpl_files}/HPL.dat" ]; then
        cp "${hpl_files}/HPL.dat" "${hpl_home}/single/"
        ok "Copied HPL.dat (single)"
    else
        warn "HPL.dat not found in ${hpl_files}/"
    fi
    if [ -f "${hpl_files}/HPL.dat_full" ]; then
        cp "${hpl_files}/HPL.dat_full" "${hpl_home}/full/HPL.dat"
        ok "Copied HPL.dat_full → full/HPL.dat"
    else
        warn "HPL.dat_full not found in ${hpl_files}/ — skipping full HPL config"
    fi

    # -- Copy reference and MPI test files ------------------------------------
    section "  Copying reference files to HPL home"
    local f
    for f in mpitest.c Running_benchmarks.txt mpihello_commands slurm-sbatch-examples.txt; do
        if [ -f "${FILES_DIR}/${f}" ]; then
            cp "${FILES_DIR}/${f}" "${hpl_home}/"
            ok "Copied ${f}"
        else
            skipped "${f} (not found in files/)"
        fi
    done

    # -- Architecture-specific scripts and benchmark tarballs -----------------
    if $AMD_NODES; then
        local zen4_dir="${REPO_DIR}/common/amd/zen4"
        local zen5_dir="${REPO_DIR}/common/amd/zen5"
        local zen4_files="${FILES_DIR}/amd/zen4"

        # AMD-specific HPL runner scripts
        for s in single-amd-no-rankfile.sh hpl_pxq.sh set_AMD_params.sh; do
            if [ -f "${SCRIPTS_DIR}/${s}" ]; then
                cp "${SCRIPTS_DIR}/${s}" "${hpl_home}/"
                chmod +x "${hpl_home}/${s}"
                ok "Copied ${s}"
            else
                skipped "${s} (not found in scripts/)"
            fi
        done

        # AMD Zen4 evaluation scripts and HPL input
        for f in evaluate_hpl_singles_zen4.sh evaluate_hpl_singles_zen5.sh single-amd-zen4.sh; do
            if [ -f "${zen4_files}/${f}" ]; then
                cp "${zen4_files}/${f}" "${hpl_home}/"
                chmod +x "${hpl_home}/${f}"
                ok "Copied ${f}"
            else
                skipped "${f} (not found in files/amd/zen4/)"
            fi
        done
        if [ -f "${zen4_files}/HPL.dat.zen4" ]; then
            cp "${zen4_files}/HPL.dat.zen4" "${hpl_home}/single/"
            ok "Copied HPL.dat.zen4 → single/"
        else
            skipped "HPL.dat.zen4 (not found in files/amd/zen4/)"
        fi

        local zen4_hpl
        zen4_hpl=$(ls "${zen4_dir}"/amd-zen*hpl*.tar.gz 2>/dev/null | sort -V | tail -1)
        if [ -n "$zen4_hpl" ]; then
            run "Unpack AMD Zen4 HPL to HPL home" \
                tar -xzf "$zen4_hpl" -C "${hpl_home}/"
        else
            warn "AMD Zen4 HPL tarball not found in ${zen4_dir}/"
        fi

        local zen4_stream
        zen4_stream=$(ls "${zen4_dir}"/amd-zen*stream*.tar.gz 2>/dev/null | sort -V | tail -1)
        if [ -n "$zen4_stream" ]; then
            run "Unpack AMD Zen4 STREAM to HPL home" \
                tar -xzf "$zen4_stream" -C "${hpl_home}/stream/"
            # copy stream launch scripts into the unpacked directory
            local stream_dir
            stream_dir=$(ls -d "${hpl_home}"/amd-zen*stream*/ 2>/dev/null | head -1)
            if [ -n "$stream_dir" ]; then
                for f in node.sh run.sh; do
                    [ -f "${zen4_files}/${f}" ] && \
                        cp "${zen4_files}/${f}" "${stream_dir}" && \
                        chmod +x "${stream_dir}/${f}" && \
                        ok "Copied ${f} → $(basename "$stream_dir")/"
                done
            fi
        else
            warn "AMD Zen4 STREAM tarball not found in ${zen4_dir}/"
        fi

        local zen5_hpl
        zen5_hpl=$(ls "${zen5_dir}"/amd-zen*hpl*.tar.gz 2>/dev/null | sort -V | tail -1)
        if [ -z "$zen5_hpl" ]; then
            # Fall back to Zen4 tarball — AMD's HPL binaries are cross-generation compatible
            zen5_hpl="$zen4_hpl"
            [ -n "$zen5_hpl" ] && info "AMD Zen5 HPL: no zen5-specific tarball found — using Zen4 tarball"
        fi
        if [ -n "$zen5_hpl" ]; then
            run "Unpack AMD Zen5 HPL to HPL home" \
                tar -xzf "$zen5_hpl" -C "${hpl_home}/"
        else
            warn "AMD Zen5 HPL tarball not found in ${zen5_dir}/ and no Zen4 fallback available"
        fi
    else
        # Intel: copy single-node HPL runner (section 9 will overwrite with oneAPI-specific version)
        if [ -f "${SCRIPTS_DIR}/single.sh" ]; then
            cp "${SCRIPTS_DIR}/single.sh" "${hpl_home}/"
            chmod +x "${hpl_home}/single.sh"
            ok "Copied single.sh (Intel single-node HPL)"
        else
            skipped "single.sh (not found in scripts/)"
        fi
    fi

    # -- Fix ownership -------------------------------------------------------
    run "Set ownership of HPL home to hpl:dell" \
        chown -R hpl:dell "${hpl_home}/"

    ok "Section 5 complete — HPL user created, home directory populated"
}

# ---------------------------------------------------------------------------
# SECTION 5 — Mellanox HPC-X
# ---------------------------------------------------------------------------
section_06_hpcx() {
    prompt_section "Section 6: Mellanox HPC-X (AMD nodes — provides MPI and IB transport layer)" || return 0

    # Locate tarball — check repo/ (shipped) first, then repo-live/ (downloaded)
    local hpcx_tarball
    hpcx_tarball=$(ls "${REPO_DIR}/common/mellanox/hpcx"/hpcx-*.tbz \
                      "${REPO_LIVE_DIR}/common/mellanox/hpcx"/hpcx-*.tbz \
                      2>/dev/null | sort -V | tail -1)
    if [ -z "$hpcx_tarball" ]; then
        err "No HPC-X tarball found in repo/ or repo-live/common/mellanox/hpcx/ — skipping section"
        return 1
    fi
    local hpcx_file
    hpcx_file=$(basename "$hpcx_tarball")
    info "Using HPC-X tarball: ${hpcx_file}"

    # -- Install to /cm/shared/apps/mellanox/ --------------------------------
    local shared_mellanox="/cm/shared/apps/mellanox"
    run "Create shared HPC-X directory" mkdir -p "${shared_mellanox}"
    run "Extract HPC-X to shared apps" \
        tar -xf "$hpcx_tarball" -C "${shared_mellanox}"

    # Determine extracted directory name
    local hpcx_dir
    hpcx_dir=$(ls "${shared_mellanox}" | grep "^hpcx" | tail -1)
    if [ -z "$hpcx_dir" ]; then
        err "Could not find extracted HPC-X directory under ${shared_mellanox}"
        return 1
    fi
    info "HPC-X installed to: ${shared_mellanox}/${hpcx_dir}"

    # Extract version string from directory name: hpcx-v2.18.1-gcc-... → 2.18.1
    local hpcx_version
    hpcx_version=$(echo "$hpcx_dir" | grep -oP '(?<=hpcx-v)[\d.]+')

    # Write a VERSION file so the installed version is always easily discoverable
    cat > "${shared_mellanox}/VERSION" <<EOF
HPC-X Version : ${hpcx_version:-unknown}
Directory     : ${shared_mellanox}/${hpcx_dir}
Source tarball: ${hpcx_file}
Installed     : $(date '+%Y-%m-%d %H:%M:%S')
EOF
    ok "Version info written to ${shared_mellanox}/VERSION"
    info "  To check: cat ${shared_mellanox}/VERSION"

    # -- Add modulefiles path to head node /etc/profile ----------------------
    section "  Configuring HPC-X module path"
    local module_line="module use ${shared_mellanox}/${hpcx_dir}/modulefiles"

    if grep -qF "$module_line" /etc/profile 2>/dev/null; then
        ok "Module path already present in /etc/profile"
    else
        info "Adding HPC-X module path to /etc/profile"
        printf '\n# Mellanox HPC-X\n%s\n' "$module_line" >> /etc/profile
        ok "Updated /etc/profile"
    fi

    # -- Add modulefiles path to dell-default-image /etc/profile -------------
    local img_profile="${BCM_IMAGE_PATH}/etc/profile"
    if grep -qF "$module_line" "$img_profile" 2>/dev/null; then
        ok "Module path already present in image /etc/profile"
    else
        info "Adding HPC-X module path to image /etc/profile"
        printf '\n# Mellanox HPC-X\n%s\n' "$module_line" >> "$img_profile"
        ok "Updated image /etc/profile"
    fi

    # -- Patch AMD benchmark scripts in hpl home ----------------------------
    section "  Patching AMD benchmark scripts for shared HPC-X"
    local hpl_home
    hpl_home=$(cmsh -c "user; use hpl; get homedirectory" 2>/dev/null | tail -1)
    if [ -z "$hpl_home" ]; then
        warn "Could not determine hpl home directory — skipping AMD script patch"
        ok "Section 6 complete (shared install only)"
        return 0
    fi

    local hpcx_init="${shared_mellanox}/${hpcx_dir}/hpcx-init.sh"

    # AMD HPL scripts run compute nodes via: pdsh → ssh (root) → su - hpl -c "... mpirun ..."
    # "su -" starts a login shell, which sources /etc/profile then ~/.bash_profile.
    # Add HPC-X load to hpl's .bash_profile so mpirun finds the shared HPC-X regardless
    # of whether the script is run interactively or via pdsh.
    local bash_profile="${hpl_home}/.bash_profile"
    if grep -qF "hpcx-init.sh" "$bash_profile" 2>/dev/null; then
        ok "hpcx-init.sh already present in hpl .bash_profile"
    else
        info "Adding shared HPC-X to hpl .bash_profile (loaded by login shells / su -)"
        cat >> "$bash_profile" <<EOF

# Mellanox HPC-X (shared install — required for AMD HPL mpirun)
source ${hpcx_init}
hpcx_load
EOF
        ok "Updated hpl .bash_profile"
    fi

    # AMD STREAM run.sh contains a hardcoded version string (e.g. amd-zen-stream-2022_11)
    # that may not match the actual extracted directory. Fix it to the real dirname.
    local stream_dir stream_dirname run_sh
    for stream_dir in "${hpl_home}"/amd-zen-stream-*/; do
        [ -d "$stream_dir" ] || continue
        stream_dirname=$(basename "$stream_dir")
        run_sh="${stream_dir}run.sh"
        if [ -f "$run_sh" ]; then
            if grep -q "amd-zen-stream-" "$run_sh"; then
                sed -i "s|amd-zen-stream-[0-9_]*|${stream_dirname}|g" "$run_sh"
                ok "Updated STREAM run.sh → ${stream_dirname}"
            fi
        fi
    done

    # Fix ownership of any patched files
    chown hpl:dell "${bash_profile}" 2>/dev/null || true
    for stream_dir in "${hpl_home}"/amd-zen-stream-*/; do
        [ -d "$stream_dir" ] && chown -R hpl:dell "$stream_dir" 2>/dev/null || true
    done

    ok "Section 6 complete — HPC-X installed to ${shared_mellanox}/${hpcx_dir}"
}

# ---------------------------------------------------------------------------
# SECTION 6 — CUDA Base GPU Image
# ---------------------------------------------------------------------------
section_07_cuda_base_image() {
    prompt_section "Section 7: GPU Base Image — clone dell-default-gpu-image, install Apptainer + CUDA (toolkit, open drivers, DCGM, FabricManager)" || return 0

    local gpu_image="dell-default-gpu-image"
    local gpu_image_path="/cm/images/${gpu_image}"

    # Clone dell-default-gpu-image from dell-default-image (idempotent)
    if [ -d "${gpu_image_path}" ]; then
        ok "Image '${gpu_image}' already exists — skipping clone"
    else
        run "Clone '${gpu_image}' from ${BCM_IMAGE}" \
            cmsh -c "softwareimage; clone ${BCM_IMAGE} ${gpu_image}; commit --wait"
    fi

    # Standard image config
    run "Set multi-user default target in '${gpu_image}'" \
        chroot "${gpu_image_path}" systemctl set-default multi-user.target

    run "Disable rsyncxattr for '${gpu_image}'" \
        cmsh -c "fspart; use ${gpu_image_path}; set rsyncxattr no; commit"

    # Install Apptainer on head node
    info "Installing Apptainer on head node..."
    if [ "$OS_FAMILY" = "rhel" ]; then
        run "Enable EPEL on head node" \
            dnf -y install epel-release
        run "Install Apptainer on head node" \
            dnf -y install apptainer
    else
        run "Install Apptainer on head node" \
            apt-get install -y apptainer
    fi

    # Install Apptainer (container runtime) into GPU base image
    info "Installing Apptainer into ${gpu_image}..."
    if [ "$OS_FAMILY" = "rhel" ]; then
        run "Enable EPEL in ${gpu_image}" \
            dnf --installroot "${gpu_image_path}" \
                --releasever=9 \
                -y install epel-release
        run "Install Apptainer into ${gpu_image}" \
            dnf --installroot "${gpu_image_path}" \
                --releasever=9 \
                -y install apptainer
    else
        run "Install Apptainer into ${gpu_image}" \
            cm-chroot "${gpu_image_path}" \
                apt-get install -y apptainer
    fi

    # -- Install CUDA into GPU base image ------------------------------------
    local cuda_ver="" cuda_default
    cuda_default=$(detect_latest_cuda_ver)
    info "Latest available CUDA version: ${cuda_default}"
    while true; do
        echo -e "${C_PROMPT}  CUDA version to install into '${gpu_image}' [${cuda_default}], or 's' to skip: ${C_RESET}\c"
        read -r cuda_ver
        [ -z "${cuda_ver}" ] && cuda_ver="${cuda_default}"
        if [[ "${cuda_ver,,}" == "s" || "${cuda_ver,,}" == "skip" ]]; then
            warn "CUDA install skipped — GPU category images will not have CUDA pre-installed"
            cuda_ver=""
            break
        fi
        if [[ "${cuda_ver}" =~ ^[0-9]+\.[0-9]+ ]]; then
            break
        fi
        warn "Invalid version '${cuda_ver}' — enter a version like 12.6, or 's' to skip"
    done

    if [ -n "${cuda_ver}" ]; then
        local cuda_pkgs=("cuda${cuda_ver}-toolkit" "cuda${cuda_ver}-sdk" "nvidia-open" \
                         "cuda-dcgm" "cuda-drivers-fabricmanager")
        info "Installing CUDA ${cuda_ver} open packages into '${gpu_image}'..."
        if [ "$OS_FAMILY" = "rhel" ]; then
            run "Install CUDA open packages into ${gpu_image}" \
                dnf --installroot "${gpu_image_path}" \
                    --releasever=9 \
                    -y install \
                    "${cuda_pkgs[@]}"
        else
            run "Install CUDA open packages into ${gpu_image}" \
                cm-chroot "${gpu_image_path}" \
                    apt-get install -y \
                    "${cuda_pkgs[@]}"
        fi
        ok "CUDA ${cuda_ver} installed into '${gpu_image}'"
        info "  Packages: ${cuda_pkgs[*]}"
    fi
    # -----------------------------------------------------------------------

    ok "Section 7 complete — '${gpu_image}' ready with Apptainer and CUDA"
}

# ---------------------------------------------------------------------------
# SECTION 7 — Node Categories
# ---------------------------------------------------------------------------
section_08_node_categories() {
    prompt_section "Section 8: Node Categories" || return 0

    # Inner helper — clone category + image, configure, disable rsyncxattr
    # Usage: _make_category <cat_name> <img_name> <amd_iommu: true|false> [src_image]
    _make_category() {
        local cat_name="$1"
        local img_name="$2"
        local amd_iommu="$3"
        local src_image="${4:-${BCM_IMAGE}}"
        local img_path="/cm/images/${img_name}"

        info "  Setting up category '${cat_name}' / image '${img_name}'..."

        # Clone category from default (idempotent)
        if cmsh -c "category list" 2>/dev/null | awk '{print $2}' | grep -qx "${cat_name}"; then
            ok "  Category '${cat_name}' already exists — skipping"
        else
            run "Clone category '${cat_name}'" \
                cmsh -c "category; clone default ${cat_name}; commit"
        fi

        # Clone software image from source image (idempotent)
        if [ -d "${img_path}" ]; then
            ok "  Image '${img_name}' already exists — skipping clone"
        else
            run "Clone image '${img_name}' from ${src_image}" \
                cmsh -c "softwareimage; clone ${src_image} ${img_name}; commit --wait"
        fi

        # Link category to its image
        run "Set softwareimage '${img_name}' on category '${cat_name}'" \
            cmsh -c "category; use ${cat_name}; set softwareimage ${img_name}; commit"

        # Nodes do not need a graphical target
        run "Set multi-user default target in '${img_name}'" \
            chroot "${img_path}" systemctl set-default multi-user.target

        # Prevent rsync errors during provisioning (per wiki + HPC field notes)
        run "Disable rsyncxattr for '${img_name}'" \
            cmsh -c "fspart; use ${img_path}; set rsyncxattr no; commit"

        # AMD clusters require IOMMU passthrough kernel parameter
        if [ "${amd_iommu}" = "true" ]; then
            run "Append IOMMU=pt kernel parameter to '${cat_name}'" \
                cmsh -c "category; use ${cat_name}; append kernelparameters IOMMU=pt; commit"
        fi
    }

    # CPU architecture — set once at startup in prompt_cluster_arch()
    local intel_nodes=$INTEL_NODES amd_nodes=$AMD_NODES
    local mixed=false
    $intel_nodes && $amd_nodes && mixed=true
    info "Architecture: INTEL_NODES=${intel_nodes}  AMD_NODES=${amd_nodes}"

    # --- compute ---
    echo -e "${C_PROMPT}  Create 'compute' category (standard CPU compute nodes)? [Y/n]: ${C_RESET}\c"
    read -r ans
    if [[ ! "${ans,,}" == "n" ]]; then
        # Intel (or AMD-only) compute
        local compute_iommu=false
        $amd_nodes && ! $mixed && compute_iommu=true
        _make_category "compute" "compute" "$compute_iommu"

        # Mixed: offer a separate AMD compute category
        if $mixed; then
            echo -e "${C_PROMPT}    Create separate 'compute-amd' category for AMD compute nodes? [Y/n]: ${C_RESET}\c"
            read -r amd_ans
            if [[ ! "${amd_ans,,}" == "n" ]]; then
                _make_category "compute-amd" "compute-amd" "true"
            else
                skipped "compute-amd category"
            fi
        fi
    else
        skipped "compute category"
    fi
    echo ""

    # --- gpu ---
    # Use CUDA base image created in Section 7; fall back with a warning if absent
    local gpu_base_image="${BCM_IMAGE}"
    if [ -d "/cm/images/dell-default-gpu-image" ]; then
        gpu_base_image="dell-default-gpu-image"
        ok "Using '${gpu_base_image}' as GPU category source image (CUDA pre-installed in Section 7)"
    else
        warn "dell-default-gpu-image not found — GPU categories will clone from ${BCM_IMAGE} (no CUDA)"
        warn "Run Section 7 before Section 8 to create the GPU base image"
    fi

    echo -e "${C_PROMPT}  Create 'gpu' category (GPU-accelerated nodes)? [Y/n]: ${C_RESET}\c"
    read -r ans
    if [[ ! "${ans,,}" == "n" ]]; then
        local gpu_iommu=false
        $amd_nodes && ! $mixed && gpu_iommu=true
        _make_category "gpu" "gpu-compute" "$gpu_iommu" "${gpu_base_image}"

        if $mixed; then
            echo -e "${C_PROMPT}    Create separate 'gpu-amd' category for AMD GPU nodes? [Y/n]: ${C_RESET}\c"
            read -r amd_ans
            if [[ ! "${amd_ans,,}" == "n" ]]; then
                _make_category "gpu-amd" "gpu-amd-compute" "true" "${gpu_base_image}"
            else
                skipped "gpu-amd category"
            fi
        fi
    else
        skipped "gpu category"
    fi
    echo ""

    # --- bigmem ---
    echo -e "${C_PROMPT}  Create 'bigmem' category (high-memory nodes)? [Y/n]: ${C_RESET}\c"
    read -r ans
    if [[ ! "${ans,,}" == "n" ]]; then
        local bigmem_iommu=false
        if $mixed; then
            echo -e "${C_PROMPT}    Are bigmem nodes AMD? [y/N]: ${C_RESET}\c"
            read -r bm_amd; [[ "${bm_amd,,}" == "y" ]] && bigmem_iommu=true
        else
            $amd_nodes && bigmem_iommu=true
        fi
        _make_category "bigmem" "bigmem-compute" "$bigmem_iommu"
    else
        skipped "bigmem category"
    fi
    echo ""

    # --- login ---
    echo -e "${C_PROMPT}  Create 'login' category (login/interactive nodes)? [Y/n]: ${C_RESET}\c"
    read -r ans
    if [[ ! "${ans,,}" == "n" ]]; then
        local login_iommu=false
        if $mixed; then
            echo -e "${C_PROMPT}    Are login nodes AMD? [y/N]: ${C_RESET}\c"
            read -r ln_amd; [[ "${ln_amd,,}" == "y" ]] && login_iommu=true
        else
            $amd_nodes && login_iommu=true
        fi
        _make_category "login" "login" "$login_iommu"

        # Login nodes submit jobs but do not execute them — remove scheduler client role
        local sched_client
        sched_client=$(cmsh -c "category; use login; roles; list" 2>/dev/null \
            | awk '{print $2}' \
            | grep -E 'slurmclient|sgeclient|pbsproclient|lsfclient' | head -1 || true)
        if [ -n "$sched_client" ]; then
            run "Unassign scheduler client '${sched_client}' from login" \
                cmsh -c "category; use login; roles; unassign ${sched_client}; commit"
        fi
        run "Assign login role to login category" \
            cmsh -c "category; use login; roles; assign login; commit"

        # Shorewall provides firewall/NAT for login nodes that face the external network
        run "Add shorewall service to login category" \
            cmsh -c "category; use login; services; add shorewall; commit"
        run "Enable shorewall autostart on login category" \
            cmsh -c "category; use login; services; use shorewall; set autostart yes; commit"

        # Login nodes need a default route to reach the outside world
        local def_gw
        def_gw=$(cmsh -c "network; use externalnet; get gateway" 2>/dev/null || true)
        if [ -n "$def_gw" ]; then
            run "Set login category default gateway (${def_gw})" \
                cmsh -c "category; use login; set defaultgateway ${def_gw}; commit"
        else
            warn "Could not detect externalnet gateway — set login defaultgateway manually in cmsh"
        fi
    else
        skipped "login category"
    fi
    echo ""

    # --- storage ---
    echo -e "${C_PROMPT}  Create 'storage' category (storage/NFS nodes)? [Y/n]: ${C_RESET}\c"
    read -r ans
    if [[ ! "${ans,,}" == "n" ]]; then
        local storage_iommu=false
        if $mixed; then
            echo -e "${C_PROMPT}    Are storage nodes AMD? [y/N]: ${C_RESET}\c"
            read -r st_amd; [[ "${st_amd,,}" == "y" ]] && storage_iommu=true
        else
            $amd_nodes && storage_iommu=true
        fi
        _make_category "storage" "storage" "$storage_iommu"

        # Storage nodes serve data; they do not run compute jobs
        local sched_client
        sched_client=$(cmsh -c "category; use storage; roles; list" 2>/dev/null \
            | awk '{print $2}' \
            | grep -E 'slurmclient|sgeclient|pbsproclient|lsfclient' | head -1 || true)
        if [ -n "$sched_client" ]; then
            run "Unassign scheduler client '${sched_client}' from storage" \
                cmsh -c "category; use storage; roles; unassign ${sched_client}; commit"
        fi
    else
        skipped "storage category"
    fi

    ok "Section 8 complete — node categories configured"
}

# ---------------------------------------------------------------------------
# SECTION 8 — Slurm Workload Manager
# ---------------------------------------------------------------------------
section_11_slurm() {
    prompt_section "Section 11: Slurm Workload Manager" "n" || return 0

    local headnode
    headnode=$(hostname -s)

    # --- Pre-condition: warn if Section 8 categories are absent --------------
    local compute_cats_check
    compute_cats_check=$(cmsh -c "category; list" 2>/dev/null \
        | awk '{print $1}' | grep -Ev '^(default|storage|login|$)' || true)
    if [ -z "${compute_cats_check}" ]; then
        warn "No compute categories found — Section 8 should be run before Section 11"
        warn "cm-wlm-setup will succeed but overlay configuration will be skipped"
    fi

    # --- Step 1: cm-wlm-setup (idempotent) -----------------------------------
    echo -e "${C_PROMPT}  Slurm cluster name [slurm]: ${C_RESET}\c"
    read -r slurm_cluster_name
    slurm_cluster_name="${slurm_cluster_name:-slurm}"

    # Check if Slurm is already configured in BCM
    if cmsh -c "wlm; list" 2>/dev/null | awk 'NR>1{print $1}' | grep -qi "slurm"; then
        ok "Slurm already configured in BCM — skipping cm-wlm-setup"
    else
        info "Running cm-wlm-setup --server-nodes ${headnode} — output below and in ${LOG_FILE}..."
        echo ""
        # Tee to log so failures are captured; run directly so output is visible live
        if ! cm-wlm-setup \
                --wlm slurm \
                --setup \
                --wlm-cluster-name "${slurm_cluster_name}" \
                --server-nodes "${headnode}" \
                2>&1 | tee -a "${LOG_FILE}"; then
            err "cm-wlm-setup exited non-zero — review output above and in ${LOG_FILE}"
            echo -e "${C_PROMPT}  Continue anyway? [y/N]: ${C_RESET}\c"
            read -r cont_answer
            [[ "${cont_answer,,}" != "y" ]] && return 1
        fi
        echo ""
    fi

    # Reload environment so the slurm module is available
    # shellcheck disable=SC1091
    source /etc/profile 2>/dev/null || true
    run "Add slurm to default modules" module initadd slurm

    # --- Step 2: per-category jobqueue + configuration overlays ---
    info "Configuring Slurm overlays for node categories..."

    # Collect all categories that run jobs (exclude default, storage, login)
    local compute_cats
    compute_cats=$(cmsh -c "category; list" 2>/dev/null \
        | awk '{print $1}' \
        | grep -Ev '^(default|storage|login)$' \
        | grep -v '^$' || true)

    if [ -z "$compute_cats" ]; then
        warn "No compute categories found — skipping overlay configuration"
        warn "Create categories first (Section 8) then configure overlays manually"
    else
        for category in $compute_cats; do
            info "  Configuring category: ${category}"

            # Jobqueue (idempotent)
            if cmsh -c "wlm; jobqueue; list" 2>/dev/null \
                    | awk '{print $1}' | grep -qx "${category}"; then
                ok "  Jobqueue '${category}' already exists — skipping"
            else
                run "Add jobqueue '${category}'" \
                    cmsh -c "wlm; jobqueue; add ${category}; set default no; commit"
            fi

            # Configuration overlay (idempotent)
            if cmsh -c "wlm; configurationoverlay; list" 2>/dev/null \
                    | awk '{print $2}' | grep -qx "slurm-client-${category}"; then
                ok "  Overlay 'slurm-client-${category}' already exists — skipping"
            else
                run "Clone slurm-client overlay for '${category}'" \
                    cmsh -c "wlm; configurationoverlay; \
                        clone slurm-client slurm-client-${category}; \
                        set categories ${category}; \
                        roles; use slurmclient; set queues ${category}; commit"
            fi
        done
    fi

    # --- Step 3: login category as Slurm submit host ---
    if cmsh -c "category; list" 2>/dev/null | awk '{print $1}' | grep -qx "login"; then
        if cmsh -c "wlm; configurationoverlay; list" 2>/dev/null \
                | awk '{print $2}' | grep -qx "slurm-submit-login"; then
            ok "Overlay 'slurm-submit-login' already exists — skipping"
        else
            run "Configure login category as Slurm submit host" \
                cmsh -c "wlm; configurationoverlay; \
                    clone slurm-submit slurm-submit-login; \
                    set categories login; commit"
        fi
    else
        info "No 'login' category found — skipping submit host configuration"
    fi

    # --- Step 4: choose default queue ---
    echo ""
    info "Available Slurm queues:"
    cmsh -c "wlm; jobqueue; list" 2>/dev/null | awk '{print "    " $1}' || true
    echo ""
    echo -e "${C_PROMPT}  Set default queue name (Enter to skip): ${C_RESET}\c"
    read -r default_queue
    if [ -n "$default_queue" ]; then
        # Demote defq if it exists and isn't what the user chose
        if cmsh -c "wlm; jobqueue; list" 2>/dev/null \
                | awk '{print $1}' | grep -qx "defq" \
                && [ "$default_queue" != "defq" ]; then
            run "Unset 'defq' as default queue" \
                cmsh -c "wlm; jobqueue; use defq; set default no; commit"
        fi
        run "Set '${default_queue}' as default queue" \
            cmsh -c "wlm; jobqueue; use ${default_queue}; set default yes; commit"
    else
        warn "Default queue not set — configure with: cmsh wlm; jobqueue; use <q>; set default yes; commit"
    fi

    ok "Section 11 complete — Slurm installed and configured"
}

# ---------------------------------------------------------------------------
# section_12_network
# ---------------------------------------------------------------------------
section_12_network() {
    prompt_section "Section 12: Network Configuration (management, BMC, IB, HSE)" "n" || return 0

    local headnode
    headnode=$(hostname -s)

    # Discover all categories once (including default — safe to configure)
    local all_cats
    all_cats=$(cmsh -c "category; list" 2>/dev/null \
        | awk '{print $1}' | grep -v '^$' || true)

    # =========================================================================
    # Step 1: iDRAC / BMC Network
    # =========================================================================
    info "--- iDRAC / BMC Network ---"

    echo -e "${C_PROMPT}  iDRAC network base address [172.16.4.0]: ${C_RESET}\c"
    read -r idrac_base; idrac_base="${idrac_base:-172.16.4.0}"

    echo -e "${C_PROMPT}  iDRAC netmask bits [22] (e.g. 22 = /22 = 255.255.252.0): ${C_RESET}\c"
    read -r idrac_maskbits; idrac_maskbits="${idrac_maskbits:-22}"

    echo -e "${C_PROMPT}  iDRAC domain [idrac.cluster]: ${C_RESET}\c"
    read -r idrac_domain; idrac_domain="${idrac_domain:-idrac.cluster}"

    echo -e "${C_PROMPT}  Head node iDRAC interface name [eno8303:idrac]: ${C_RESET}\c"
    read -r idrac_hnode_iface; idrac_hnode_iface="${idrac_hnode_iface:-eno8303:idrac}"

    echo -e "${C_PROMPT}  Head node iDRAC IP [172.16.4.1]: ${C_RESET}\c"
    read -r idrac_hnode_ip; idrac_hnode_ip="${idrac_hnode_ip:-172.16.4.1}"

    echo -e "${C_PROMPT}  Node iDRAC IP offset [0.0.0.100]: ${C_RESET}\c"
    read -r idrac_node_offset; idrac_node_offset="${idrac_node_offset:-0.0.0.100}"

    # Create managementnet (idempotent)
    if cmsh -c "network; list" 2>/dev/null | awk '{print $1}' | grep -qx "managementnet"; then
        ok "Network 'managementnet' already exists — skipping"
    else
        run "Create managementnet network object" \
            cmsh -c "network; add managementnet; \
                set type Internal; \
                set baseaddress ${idrac_base}; \
                set netmaskbits ${idrac_maskbits}; \
                set domainname ${idrac_domain}; \
                commit"
    fi

    # Head node iDRAC interface (idempotent)
    if cmsh -c "device; use ${headnode}; interfaces; list" 2>/dev/null \
            | awk '{print $1}' | grep -qx "${idrac_hnode_iface}"; then
        ok "Head node interface '${idrac_hnode_iface}' already configured"
    else
        run "Add head node iDRAC interface ${idrac_hnode_iface}" \
            cmsh -c "device; use ${headnode}; interfaces; \
                add ${idrac_hnode_iface}; \
                set network managementnet; \
                set ip ${idrac_hnode_ip}; \
                commit"
    fi

    # All categories: add idrac0 interface template (idempotent)
    for cat in $all_cats; do
        if cmsh -c "category; use ${cat}; interfaces; list" 2>/dev/null \
                | awk '{print $1}' | grep -qx "idrac0"; then
            ok "Category '${cat}': idrac0 already configured"
        else
            run "Add idrac0 to category '${cat}'" \
                cmsh -c "category; use ${cat}; interfaces; \
                    add idrac0; \
                    set type bmc; \
                    set network managementnet; \
                    set ipoffset ${idrac_node_offset}; \
                    commit"
        fi
    done

    # =========================================================================
    # Step 2: InfiniBand Network
    # =========================================================================
    echo ""
    info "--- InfiniBand Network ---"
    echo -e "${C_PROMPT}  Does this cluster have InfiniBand? [Y/n]: ${C_RESET}\c"
    read -r has_ib

    if [[ ! "${has_ib,,}" == "n" ]]; then
        echo -e "${C_PROMPT}  IB network base address [172.16.8.0]: ${C_RESET}\c"
        read -r ib_base; ib_base="${ib_base:-172.16.8.0}"

        echo -e "${C_PROMPT}  IB netmask bits [22] (e.g. 22 = /22 = 255.255.252.0): ${C_RESET}\c"
        read -r ib_maskbits; ib_maskbits="${ib_maskbits:-22}"

        echo -e "${C_PROMPT}  IB domain [ibnet.cluster]: ${C_RESET}\c"
        read -r ib_domain; ib_domain="${ib_domain:-ibnet.cluster}"

        echo -e "${C_PROMPT}  Head node IB interface [ib0]: ${C_RESET}\c"
        read -r ib_hnode_iface; ib_hnode_iface="${ib_hnode_iface:-ib0}"

        echo -e "${C_PROMPT}  Head node IB IP [172.16.8.1]: ${C_RESET}\c"
        read -r ib_hnode_ip; ib_hnode_ip="${ib_hnode_ip:-172.16.8.1}"

        echo -e "${C_PROMPT}  Node IB interface name [ib0]: ${C_RESET}\c"
        read -r ib_node_iface; ib_node_iface="${ib_node_iface:-ib0}"

        echo -e "${C_PROMPT}  Node IB IP offset [0.0.0.100]: ${C_RESET}\c"
        read -r ib_node_offset; ib_node_offset="${ib_node_offset:-0.0.0.100}"

        echo -e "${C_PROMPT}  IB MTU [4092]: ${C_RESET}\c"
        read -r ib_mtu; ib_mtu="${ib_mtu:-4092}"

        # Create ibnet (idempotent)
        if cmsh -c "network; list" 2>/dev/null | awk '{print $1}' | grep -qx "ibnet"; then
            ok "Network 'ibnet' already exists — skipping"
        else
            run "Create ibnet network object" \
                cmsh -c "network; add ibnet; \
                    set type Internal; \
                    set baseaddress ${ib_base}; \
                    set netmaskbits ${ib_maskbits}; \
                    set domainname ${ib_domain}; \
                    set mtu ${ib_mtu}; \
                    commit"
        fi

        # Head node IB interface (idempotent)
        if cmsh -c "device; use ${headnode}; interfaces; list" 2>/dev/null \
                | awk '{print $1}' | grep -qx "${ib_hnode_iface}"; then
            ok "Head node interface '${ib_hnode_iface}' already configured"
        else
            run "Add head node IB interface ${ib_hnode_iface}" \
                cmsh -c "device; use ${headnode}; interfaces; \
                    add ${ib_hnode_iface}; \
                    set network ibnet; \
                    set ip ${ib_hnode_ip}; \
                    commit"
        fi

        # All categories: add IB interface template (idempotent)
        for cat in $all_cats; do
            if cmsh -c "category; use ${cat}; interfaces; list" 2>/dev/null \
                    | awk '{print $1}' | grep -qx "${ib_node_iface}"; then
                ok "Category '${cat}': ${ib_node_iface} already configured"
            else
                run "Add ${ib_node_iface} to category '${cat}'" \
                    cmsh -c "category; use ${cat}; interfaces; \
                        add ${ib_node_iface}; \
                        set network ibnet; \
                        set ipoffset ${ib_node_offset}; \
                        commit"
            fi
        done
    else
        info "Skipping InfiniBand network configuration"
    fi

    # =========================================================================
    # Step 3: High-Speed Ethernet (HSE) Network — optional
    # =========================================================================
    echo ""
    info "--- High-Speed Ethernet (HSE) Network ---"
    echo -e "${C_PROMPT}  Does this cluster have a dedicated HSE fabric (e.g., 25/100GbE)? [y/N]: ${C_RESET}\c"
    read -r has_hse

    if [[ "${has_hse,,}" == "y" ]]; then
        echo -e "${C_PROMPT}  HSE network name [hsenet]: ${C_RESET}\c"
        read -r hse_name; hse_name="${hse_name:-hsenet}"

        echo -e "${C_PROMPT}  HSE base address [10.0.0.0]: ${C_RESET}\c"
        read -r hse_base; hse_base="${hse_base:-10.0.0.0}"

        echo -e "${C_PROMPT}  HSE netmask bits [16] (e.g. 16 = /16 = 255.255.0.0): ${C_RESET}\c"
        read -r hse_maskbits; hse_maskbits="${hse_maskbits:-16}"

        echo -e "${C_PROMPT}  HSE domain [hse.cluster]: ${C_RESET}\c"
        read -r hse_domain; hse_domain="${hse_domain:-hse.cluster}"

        echo -e "${C_PROMPT}  HSE MTU [9000]: ${C_RESET}\c"
        read -r hse_mtu; hse_mtu="${hse_mtu:-9000}"

        echo -e "${C_PROMPT}  Head node HSE interface name [eth2]: ${C_RESET}\c"
        read -r hse_hnode_iface; hse_hnode_iface="${hse_hnode_iface:-eth2}"

        echo -e "${C_PROMPT}  Head node HSE IP: ${C_RESET}\c"
        read -r hse_hnode_ip

        echo -e "${C_PROMPT}  Node HSE interface name [eth1]: ${C_RESET}\c"
        read -r hse_node_iface; hse_node_iface="${hse_node_iface:-eth1}"

        echo -e "${C_PROMPT}  Node HSE IP offset [0.0.0.100]: ${C_RESET}\c"
        read -r hse_node_offset; hse_node_offset="${hse_node_offset:-0.0.0.100}"

        # Create HSE network (idempotent)
        if cmsh -c "network; list" 2>/dev/null | awk '{print $1}' | grep -qx "${hse_name}"; then
            ok "Network '${hse_name}' already exists — skipping"
        else
            run "Create ${hse_name} network object" \
                cmsh -c "network; add ${hse_name}; \
                    set type Internal; \
                    set baseaddress ${hse_base}; \
                    set netmaskbits ${hse_maskbits}; \
                    set domainname ${hse_domain}; \
                    set mtu ${hse_mtu}; \
                    commit"
        fi

        # Head node HSE interface (idempotent)
        if [ -n "${hse_hnode_ip}" ]; then
            if cmsh -c "device; use ${headnode}; interfaces; list" 2>/dev/null \
                    | awk '{print $1}' | grep -qx "${hse_hnode_iface}"; then
                ok "Head node interface '${hse_hnode_iface}' already configured"
            else
                run "Add head node HSE interface ${hse_hnode_iface}" \
                    cmsh -c "device; use ${headnode}; interfaces; \
                        add ${hse_hnode_iface}; \
                        set network ${hse_name}; \
                        set ip ${hse_hnode_ip}; \
                        commit"
            fi
        fi

        # All categories: add HSE interface template (idempotent)
        for cat in $all_cats; do
            if cmsh -c "category; use ${cat}; interfaces; list" 2>/dev/null \
                    | awk '{print $1}' | grep -qx "${hse_node_iface}"; then
                ok "Category '${cat}': ${hse_node_iface} already configured"
            else
                run "Add ${hse_node_iface} to category '${cat}'" \
                    cmsh -c "category; use ${cat}; interfaces; \
                        add ${hse_node_iface}; \
                        set network ${hse_name}; \
                        set ipoffset ${hse_node_offset}; \
                        commit"
            fi
        done
    else
        info "Skipping High-Speed Ethernet network configuration"
    fi

    ok "Section 12 complete — network objects and interface templates configured"
}

# ---------------------------------------------------------------------------
# section_03_local_repo
# ---------------------------------------------------------------------------
section_03_local_repo() {
    prompt_section "Section 3: Local OS Repository from ISO" || return 0

    local mount_dir="/cm/repos/os-iso"
    local img_root="/cm/images/${BCM_IMAGE}"

    local iso_path
    while true; do
        echo -e "${C_PROMPT}  Full path to ISO file (BCM installer ISO or OS DVD), or 's' to skip: ${C_RESET}\c"
        read -r iso_path
        if [[ "${iso_path,,}" == "s" ]]; then
            skipped "Local repo — no ISO path provided"
            return 0
        fi
        [ -f "${iso_path}" ] && break
        warn "ISO not found: ${iso_path} — check the path and try again"
    done

    mkdir -p "${mount_dir}"

    # Persistent loop mount via fstab (idempotent by mount point)
    if grep -qF "${mount_dir}" /etc/fstab; then
        ok "fstab entry already present for ${mount_dir}"
    else
        printf '%s\t%s\tiso9660\tloop,ro,nofail\t0\t0\n' \
            "${iso_path}" "${mount_dir}" >> /etc/fstab
        info "Added fstab entry: ${iso_path} → ${mount_dir}"
    fi

    if mountpoint -q "${mount_dir}"; then
        ok "${mount_dir} already mounted"
    else
        run "Mount ISO at ${mount_dir}" mount "${mount_dir}"
    fi

    if [ "${OS_FAMILY}" = "rhel" ]; then
        local repo_content=""
        local repo_ids=""

        # ---- Detect ISO type ----
        if [ -f "${mount_dir}/data/packages/dist/repodata/repomd.xml" ]; then
            # BCM Installer ISO layout
            info "Detected: BCM installer ISO"

            # Auto-detect BCM package version directory (e.g. 11.31.1)
            local bcm_ver_dir
            bcm_ver_dir=$(ls "${mount_dir}/data/packages/" \
                | grep -E '^[0-9]+\.' | sort -V | tail -1 || true)

            repo_content="[bcm-os]
name=BCM ISO - Rocky OS packages
baseurl=file://${mount_dir}/data/packages/dist
enabled=1
gpgcheck=0
"
            repo_ids="bcm-os"

            if [ -n "${bcm_ver_dir}" ] \
                    && [ -f "${mount_dir}/data/packages/${bcm_ver_dir}/repodata/repomd.xml" ]; then
                repo_content+="
[bcm-cm]
name=BCM ISO - BCM ${bcm_ver_dir} packages
baseurl=file://${mount_dir}/data/packages/${bcm_ver_dir}
enabled=1
gpgcheck=0
"
                repo_ids="${repo_ids} bcm-cm"
                info "  BCM packages: ${bcm_ver_dir}"
            fi

            # Auto-discover and add all packagegroup repos
            local pg_dir="${mount_dir}/data/packages/packagegroups"
            if [ -d "${pg_dir}" ]; then
                for pg in $(ls "${pg_dir}"); do
                    if [ -f "${pg_dir}/${pg}/repodata/repomd.xml" ]; then
                        local pg_id
                        pg_id="bcm-pg-$(echo "${pg}" | tr '.' '-')"
                        repo_content+="
[${pg_id}]
name=BCM ISO - ${pg}
baseurl=file://${pg_dir}/${pg}
enabled=1
gpgcheck=0
"
                        repo_ids="${repo_ids} ${pg_id}"
                        info "  Package group: ${pg}"
                    fi
                done
            fi

        elif [ -d "${mount_dir}/BaseOS" ] && [ -d "${mount_dir}/AppStream" ]; then
            # Standard Rocky / RHEL DVD ISO layout
            info "Detected: Standard Rocky/RHEL DVD ISO"
            repo_content="[local-os-baseos]
name=Local OS - BaseOS
baseurl=file://${mount_dir}/BaseOS
enabled=1
gpgcheck=0

[local-os-appstream]
name=Local OS - AppStream
baseurl=file://${mount_dir}/AppStream
enabled=1
gpgcheck=0
"
            repo_ids="local-os-baseos local-os-appstream"

        else
            err "Unrecognised ISO layout under ${mount_dir} — cannot auto-configure repos"
            warn "Mount verified but no repo files written; configure /etc/yum.repos.d/ manually"
            return 1
        fi

        # Write repo file to head node
        echo "${repo_content}" > /etc/yum.repos.d/local-os.repo
        ok "Wrote /etc/yum.repos.d/local-os.repo"

        # Write same repo file into BCM image
        mkdir -p "${img_root}/etc/yum.repos.d"
        echo "${repo_content}" > "${img_root}/etc/yum.repos.d/local-os.repo"
        ok "Wrote ${img_root}/etc/yum.repos.d/local-os.repo"

        # Build --repo flags for makecache
        local repo_flags=""
        for rid in $repo_ids; do
            repo_flags="${repo_flags} --repo=${rid}"
        done

        run "Refresh head node dnf cache (local-os)" \
            dnf makecache ${repo_flags}

        run "Refresh image dnf cache (local-os)" \
            dnf --installroot="${img_root}" --releasever=9 makecache ${repo_flags}

    elif [ "${OS_FAMILY}" = "ubuntu" ]; then
        # Ubuntu: standard ISO layout — detect codename from .disk/info
        local codename
        codename=$(grep -oi 'jammy\|focal\|noble\|bionic' \
            "${mount_dir}/.disk/info" 2>/dev/null | head -1 | tr '[:upper:]' '[:lower:]' || true)

        if [ -z "${codename}" ]; then
            echo -e "${C_PROMPT}  Ubuntu codename (e.g. jammy, noble) [jammy]: ${C_RESET}\c"
            read -r codename; codename="${codename:-jammy}"
        else
            info "  Detected Ubuntu codename: ${codename}"
        fi

        local src_content="deb [trusted=yes] file://${mount_dir} ${codename} main restricted"

        echo "${src_content}" > /etc/apt/sources.list.d/local-os.list
        ok "Wrote /etc/apt/sources.list.d/local-os.list"

        mkdir -p "${img_root}/etc/apt/sources.list.d"
        echo "${src_content}" > "${img_root}/etc/apt/sources.list.d/local-os.list"
        ok "Wrote ${img_root}/etc/apt/sources.list.d/local-os.list"

        run "Refresh head node apt cache (local-os)" \
            apt-get update \
                -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/local-os.list \
                -o Dir::Etc::sourceparts="-" \
                -o APT::Get::List-Cleanup=false

        run "Refresh image apt cache" \
            cm-chroot "${img_root}" apt-get update
    fi

    ok "Section 3 complete — local OS repo mounted at ${mount_dir}"
}

# ---------------------------------------------------------------------------
# section_09_intel_oneapi
# ---------------------------------------------------------------------------
section_09_intel_oneapi() {
    prompt_section "Section 9: Intel oneAPI Toolkit (Intel nodes — includes MKL, Intel MPI, compilers)" || return 0

    local oneapi_base_repo="${REPO_DIR}/common/intel/oneapi"
    local oneapi_live_repo="${REPO_LIVE_DIR}/common/intel/oneapi"
    local installer="" install_method="" ver install_dir

    # --- Step 1: Locate installer -------------------------------------------
    # Priority: repo/ (shipped) → repo-live/ (downloaded) → internet download
    _find_installer() {
        ls "$1"/intel-oneapi-toolkit-*_offline.sh \
           "$1"/intel-oneapi-base-toolkit-*_offline.sh \
           2>/dev/null | sort -V | tail -1 || true
    }

    installer=$(_find_installer "${oneapi_base_repo}")
    if [ -n "${installer}" ]; then
        info "Found offline installer in repo/: $(basename "${installer}")"
        install_method="offline"
    else
        installer=$(_find_installer "${oneapi_live_repo}")
        if [ -n "${installer}" ]; then
            info "Found offline installer in repo-live/: $(basename "${installer}")"
            install_method="offline"
        elif [ "${INTERNET_AVAILABLE}" = true ]; then
            info "No offline installer found — checking Intel CDN for download..."
            check_repo_live_component "Intel oneAPI" "${oneapi_live_repo}" url_intel_oneapi \
                "required for HPL and MPI tests on Intel processors — install manually if needed"
            installer=$(_find_installer "${oneapi_live_repo}")
            [ -n "${installer}" ] && install_method="offline"
        fi
    fi

    if [ -z "${install_method}" ]; then
        err "Intel oneAPI offline installer not found and could not be downloaded"
        err "The offline installer is required — package manager installs go to /opt/intel/oneapi"
        err "and cannot be safely relocated to the required path ${install_dir:-/cm/shared/apps/intel/oneapi}"
        warn "Download the HPC Toolkit offline installer (.sh) from:"
        warn "  https://www.intel.com/content/www/us/en/developer/tools/oneapi/hpc-toolkit-download.html"
        warn "Place it in ${REPO_DIR}/common/intel/oneapi/ and re-run this section"
        return 1
    fi

    # --- Step 2: Install -----------------------------------------------------
    install_dir="/cm/shared/apps/intel/oneapi"
    mkdir -p "${install_dir}"

    ver=$(basename "${installer}" | grep -oP '\d{4}\.\d+\.\d+' | head -1)
    if [ -z "${ver}" ]; then
        err "Could not extract version from: $(basename "${installer}")"
        return 1
    fi
    info "Installer : $(basename "${installer}")"
    info "Version   : ${ver}"
    info "Target    : ${install_dir}"

    if [ -f "${install_dir}/setvars.sh" ]; then
        ok "Intel oneAPI ${ver} already installed at ${install_dir}"
    else
        info "Installing Intel oneAPI Toolkit (10–20 min) — output logged to ${LOG_FILE}..."
        chmod +x "${installer}"
        # -a is a pass-through flag: ONE -a collects ALL remaining tokens for the bootstrapper.
        # Multiple -a flags send literal "-a" strings to the bootstrapper (rejected as unknown).
        # 2026+ bootstrapper requires -s for silent/non-interactive mode.
        # 2025.x bootstrapper does not support -s.
        mkdir -p "${install_dir}"
        local year="${ver%%.*}"
        if [ "${year}" -ge 2026 ]; then
            sh "${installer}" \
                -a -s --action install --eula accept --install-dir "${install_dir}" \
                2>&1 | tee -a "${LOG_FILE}"
        else
            sh "${installer}" \
                -a --action install --eula accept --install-dir "${install_dir}" \
                2>&1 | tee -a "${LOG_FILE}"
        fi
        local rc=${PIPESTATUS[0]}
        if [ "${rc}" -ne 0 ]; then
            err "Intel oneAPI install failed (exit ${rc}) — check ${LOG_FILE}"
            return 1
        fi
        ok "Intel oneAPI ${ver} installed to ${install_dir}"
    fi

    # --- Step 3: Lmod modulefile ---------------------------------------------
    local mod_dir="/cm/shared/modulefiles/intel/oneapi"
    local mod_file="${mod_dir}/${ver}.lua"
    mkdir -p "${mod_dir}"
    cat > "${mod_file}" <<MODEOF
local ver  = myModuleVersion()
local base = "${install_dir}"

help([[ Intel oneAPI Toolkit (MKL + Intel MPI + compilers) ]] .. ver)
whatis("Name: Intel oneAPI | Version: " .. ver)

prepend_path("PATH",            pathJoin(base, "compiler/latest/bin"))
prepend_path("PATH",            pathJoin(base, "mpi/latest/bin"))
prepend_path("PATH",            pathJoin(base, "mkl/latest/bin"))
prepend_path("LD_LIBRARY_PATH", pathJoin(base, "compiler/latest/lib"))
prepend_path("LD_LIBRARY_PATH", pathJoin(base, "mpi/latest/lib/release"))
prepend_path("LD_LIBRARY_PATH", pathJoin(base, "mkl/latest/lib"))
prepend_path("LD_LIBRARY_PATH", pathJoin(base, "tbb/latest/lib/intel64/gcc4.8"))
setenv("I_MPI_ROOT",        pathJoin(base, "mpi/latest"))
setenv("MKLROOT",           pathJoin(base, "mkl/latest"))
setenv("INTEL_ONEAPI_ROOT", base)
MODEOF
    ok "Wrote ${mod_file}"

    # Register module path with BCM (idempotent; append to existing paths)
    local _cur_paths
    _cur_paths=$(cmsh -c "main; get modulespaths" 2>/dev/null || true)
    if echo "${_cur_paths}" | grep -q "/cm/shared/modulefiles"; then
        ok "Module path /cm/shared/modulefiles already registered in BCM"
    else
        local _new_paths="/cm/shared/modulefiles"
        [ -n "${_cur_paths}" ] && _new_paths="${_cur_paths} /cm/shared/modulefiles"
        info "Registering /cm/shared/modulefiles with BCM..."
        if cmsh -c "main; set modulespaths \"${_new_paths}\"; commit" >> "${LOG_FILE}" 2>&1; then
            ok "Module path /cm/shared/modulefiles registered with BCM"
        else
            warn "cmsh modulespaths registration failed — run manually if needed:"
            warn "  cmsh -c \"main; set modulespaths '${_new_paths}'; commit\""
        fi
    fi

    # --- Step 4: Write /home/hpl/single.sh with actual installed paths -------
    local xhpl_bin="${install_dir}/mkl/latest/share/mkl/benchmarks/mp_linpack/xhpl_intel64_dynamic"
    local mpirun_bin="${install_dir}/mpi/latest/bin/mpirun"

    mkdir -p /home/hpl/single
    chown hpl:dell /home/hpl/single

    cat > /home/hpl/single.sh <<SINGLEEOF
#!/bin/bash
# Intel HPL single-node benchmark
# Generated by dell_bright_deployment.sh — paths set at install time

ONEAPI_DIR="${install_dir}"
MPIRUN="${mpirun_bin}"
XHPL="${xhpl_bin}"

config_dir=/home/hpl/single/\$(hostname -s)
log_dir=/home/hpl/single/logs
LOG=\${log_dir}/\$(hostname -s).log

mkdir -p "\${config_dir}" "\${log_dir}"
chown hpl:dell "\${config_dir}" "\${log_dir}"

# Archive previous run log
if [ -f "\${LOG}" ]; then
    mkdir -p "\${log_dir}/archive"
    mv "\${LOG}" "\${log_dir}/archive/\$(hostname -s).hpl.\$(date '+%F_%H%M').log"
fi

# Size HPL.dat to 92% of available RAM
cp /home/hpl/single/HPL.dat "\${config_dir}/HPL.dat"
chown hpl:dell "\${config_dir}/HPL.dat"
def_N=\$(awk '/Ns/{print \$1; exit}' "\${config_dir}/HPL.dat")
free_mem=\$(free -b | awk '/Mem:/{print \$2}')
nb=384
problem_size=\$(echo "sqrt (\${free_mem}/8*.92)/\${nb}*\${nb}" | bc)
sed -i "/Ns/s/\${def_N}/\${problem_size}/" "\${config_dir}/HPL.dat"

NT=\$(lscpu | awk '/per socket:/{print \$4}')
NR=2

su - hpl -c "
    source \${ONEAPI_DIR}/setvars.sh --force 2>/dev/null
    cd \${config_dir}
    \${MPIRUN} -np \${NR} -ppn 1 \\
        -host \$(hostname -s) \\
        -env I_MPI_FABRICS shm:ofi \\
        -env I_MPI_OFI_PROVIDER verbs \\
        \${XHPL} | tee \${LOG}
"
SINGLEEOF

    chmod +x /home/hpl/single.sh
    chown hpl:dell /home/hpl/single.sh
    ok "Wrote /home/hpl/single.sh (Intel single-node HPL)"

    # Copy HPL.dat template for single-node runs
    local hpl_dat="${FILES_DIR}/hplfiles/HPL.dat"
    if [ -f "${hpl_dat}" ]; then
        cp "${hpl_dat}" /home/hpl/single/HPL.dat
        chown hpl:dell /home/hpl/single/HPL.dat
        ok "Copied HPL.dat to /home/hpl/single/"
    else
        warn "HPL.dat not found at ${hpl_dat} — copy manually to /home/hpl/single/"
    fi

    ok "Section 9 complete — Intel oneAPI ${ver} (method: ${install_method})"
    info "  module load intel/oneapi/${ver}"
    info "  Intel single HPL: pdsh -w <nodelist> /home/hpl/single.sh"
}

# ---------------------------------------------------------------------------
# SECTION 12 — CUDA Toolkit on Head Node
# ---------------------------------------------------------------------------
section_10_cuda_head_node() {
    prompt_section "Section 10: CUDA Toolkit on Head Node" || return 0

    local cuda_ver="" cuda_default
    cuda_default=$(detect_latest_cuda_ver)
    info "Latest available CUDA version: ${cuda_default}"
    echo -e "${C_PROMPT}  CUDA version to install on head node [${cuda_default}]: ${C_RESET}\c"
    read -r cuda_ver
    echo ""
    [ -z "${cuda_ver}" ] && cuda_ver="${cuda_default}"

    # -- Install CUDA toolkit on head node via BCM package manager --------------
    # BCM registers modules at /cm/shared/modulefiles/cuda/<ver>/toolkit automatically
    info "Installing CUDA ${cuda_ver} open packages on head node..."
    if [ "$OS_FAMILY" = "rhel" ]; then
        run "Install CUDA ${cuda_ver} packages on head node" \
            dnf install -y "cuda${cuda_ver}-toolkit" "cuda${cuda_ver}-sdk" "nvidia-open" \
                           "cuda-dcgm" "cuda-drivers-fabricmanager"
    else
        run "Install CUDA ${cuda_ver} packages on head node" \
            apt-get install -y "cuda${cuda_ver}-toolkit" "cuda${cuda_ver}-sdk" "nvidia-open" \
                               "cuda-dcgm" "cuda-drivers-fabricmanager"
    fi

    # -- GPU benchmark scaffold --------------------------------------------------
    local bench_dir="/cm/shared/apps/nvidia/benchmarks"
    mkdir -p "${bench_dir}/sampledat" \
             "${bench_dir}/hpl/logs"  \
             "${bench_dir}/stream/logs" \
             "${bench_dir}/nccl/logs"
    ok "GPU benchmark directories created under ${bench_dir}"

    local gpu_scripts_deployed=0
    for pattern in \
            create_shared_benchmark_file.sh \
            "run_nvidia_gpu*.sh" \
            "evaluate_nvidia_gpu*.sh" \
            run_all_nvidia_benchmarks.sh \
            nvidia_single.sh \
            "gpu_calculate_N.*" \
            gpu_node_check.sh; do
        for src in ${SCRIPTS_DIR}/${pattern}; do
            [ -f "$src" ] || continue
            cp "$src" "${bench_dir}/"
            chmod +x "${bench_dir}/$(basename "$src")"
            gpu_scripts_deployed=$(( gpu_scripts_deployed + 1 ))
        done
    done
    local dat_count=0
    for dat in "${FILES_DIR}/sampledat/HPL-*.dat"; do
        [ -f "${dat}" ] && cp "${dat}" "${bench_dir}/sampledat/" && dat_count=$(( dat_count + 1 ))
    done
    if [ "${gpu_scripts_deployed}" -gt 0 ]; then
        ok "Deployed ${gpu_scripts_deployed} GPU benchmark script(s) and ${dat_count} sample .dat file(s)"
    else
        warn "No GPU benchmark scripts found in ${SCRIPTS_DIR} — deploy manually to ${bench_dir}/"
    fi

    # -- Verify nvcc is reachable via BCM module --------------------------------
    local mod_check
    mod_check=$(ls /cm/shared/modulefiles/cuda/ 2>/dev/null)
    if echo "${mod_check}" | grep -q "${cuda_ver}"; then
        ok "BCM CUDA module available: module load shared cuda${cuda_ver}/toolkit"
    else
        warn "BCM CUDA module not yet visible at /cm/shared/modulefiles/cuda/${cuda_ver}"
        warn "It may appear after a cmsh commit or package cache refresh"
    fi

    ok "Section 10 complete — CUDA ${cuda_ver} toolkit on head node"
    info "  module load shared cuda${cuda_ver}/toolkit"
    info "  nvcc --version"
    info "  GPU benchmark scaffold: ${bench_dir}/"
}

# ---------------------------------------------------------------------------
# SECTION 13 — Configure Head Node iDRAC
# ---------------------------------------------------------------------------
section_13_configure_idrac() {
    prompt_section "Section 13: Configure Head Node iDRAC" "n" || return 0

    if ! command -v racadm &>/dev/null; then
        err "racadm not found — run Section 2 (Dell iDRACTools) first"
        return 1
    fi

    # -- Detect iDRAC generation for informational purposes --------------------
    local idrac_ver_str idrac_gen
    idrac_ver_str=$(racadm get iDRAC.Info.Version 2>/dev/null | grep -oP '[\d.]+' | head -1)
    idrac_gen=$(echo "${idrac_ver_str}" | cut -d. -f1)
    if [ "${idrac_gen}" = "4" ] || [ "${idrac_gen}" = "3" ]; then
        info "Detected iDRAC9 (firmware ${idrac_ver_str})"
    elif [ -n "${idrac_gen}" ]; then
        info "Detected iDRAC generation: ${idrac_gen} (firmware ${idrac_ver_str})"
    else
        warn "Could not detect iDRAC firmware version — proceeding with iDRAC9/10 compatible commands"
    fi

    # -- Gather configuration values -------------------------------------------
    echo -e "${C_PROMPT}  iDRAC NIC selection:${C_RESET}"
    echo -e "${C_PROMPT}    1) Dedicated (default)${C_RESET}"
    echo -e "${C_PROMPT}    2) LOM1${C_RESET}"
    echo -e "${C_PROMPT}    3) LOM2${C_RESET}"
    echo -e "${C_PROMPT}    4) LOM3${C_RESET}"
    echo -e "${C_PROMPT}    5) LOM4${C_RESET}"
    echo -e "${C_PROMPT}  Choice [1-5]: ${C_RESET}\c"
    read -r nic_choice
    local idrac_nic
    case "${nic_choice}" in
        2) idrac_nic="LOM1" ;;
        3) idrac_nic="LOM2" ;;
        4) idrac_nic="LOM3" ;;
        5) idrac_nic="LOM4" ;;
        *) idrac_nic="Dedicated" ;;
    esac
    echo ""

    echo -e "${C_PROMPT}  iDRAC IP address [172.16.4.1]: ${C_RESET}\c"
    read -r idrac_ip; idrac_ip="${idrac_ip:-172.16.4.1}"

    echo -e "${C_PROMPT}  iDRAC netmask [255.255.252.0]: ${C_RESET}\c"
    read -r idrac_mask; idrac_mask="${idrac_mask:-255.255.252.0}"

    echo -e "${C_PROMPT}  iDRAC gateway [${idrac_ip}]: ${C_RESET}\c"
    read -r idrac_gw; idrac_gw="${idrac_gw:-${idrac_ip}}"

    echo -e "${C_PROMPT}  iDRAC VLAN tag (1-4094, blank for none): ${C_RESET}\c"
    read -r idrac_vlan

    echo -e "${C_PROMPT}  iDRAC root password: ${C_RESET}\c"
    read -rs idrac_passwd; echo ""
    if [ -z "${idrac_passwd}" ]; then
        err "iDRAC password cannot be empty — aborting Section 13"
        return 1
    fi

    echo ""
    info "Applying iDRAC configuration..."

    # Use integer values (0/1) for all booleans — accepted by both iDRAC9 and iDRAC10

    # -- Enable NIC LAN (required on iDRAC9; harmless on iDRAC10) -------------
    run "Enable iDRAC NIC LAN" \
        racadm set iDRAC.Nic.Enable 1

    # -- Relax password policy so any password can be set ----------------------
    run "Disable minimum password score check" \
        racadm set iDRAC.Security.MinimumPasswordScore 0
    run "Suppress default credential warning" \
        racadm set iDRAC.Tuning.DefaultCredentialWarning 0

    # -- Disable DHCP; static IPv4 only ----------------------------------------
    run "Disable IPv4 DHCP" \
        racadm set iDRAC.IPv4.DHCPEnable 0
    run "Disable DNS from DHCP" \
        racadm set iDRAC.IPv4.DNSFromDHCP 0
    run "Disable domain name from DHCP" \
        racadm set iDRAC.Nic.DNSDomainFromDHCP 0

    # -- Disable IPv6 ----------------------------------------------------------
    run "Disable IPv6 auto-config" \
        racadm set iDRAC.IPv6.AutoConfig 0
    run "Disable IPv6" \
        racadm set iDRAC.IPv6.Enable 0

    # -- Static IP, netmask, gateway -------------------------------------------
    run "Set iDRAC IP to ${idrac_ip}" \
        racadm set iDRAC.IPv4.Address "${idrac_ip}"
    run "Set iDRAC netmask to ${idrac_mask}" \
        racadm set iDRAC.IPv4.Netmask "${idrac_mask}"
    run "Set iDRAC gateway to ${idrac_gw}" \
        racadm set iDRAC.IPv4.Gateway "${idrac_gw}"

    # -- NIC selection ---------------------------------------------------------
    run "Set iDRAC NIC to ${idrac_nic}" \
        racadm set iDRAC.NIC.Selection "${idrac_nic}"

    # -- Optional VLAN (range 1-4094) ------------------------------------------
    if [ -n "${idrac_vlan}" ]; then
        run "Enable VLAN and set tag ${idrac_vlan}" \
            racadm set iDRAC.NIC.VLanMode 1
        run "Set VLAN ID to ${idrac_vlan}" \
            racadm set iDRAC.NIC.VLanID "${idrac_vlan}"
    fi

    # -- IPMI over LAN (required for ipmitool SOL and BCM power control) -------
    run "Enable IPMI over LAN" \
        racadm set iDRAC.IPMILan.Enable 1

    # -- Root password (user index 2 on all iDRAC generations) -----------------
    run "Set iDRAC root password" \
        racadm set iDRAC.Users.2.Password "${idrac_passwd}"

    # -- Copy racadm utility scripts to shared location ------------------------
    local dell_apps="/cm/shared/apps/dell"
    mkdir -p "${dell_apps}"
    local copied=0
    for f in "${SCRIPTS_DIR}"/racadm_*.sh; do
        [ -f "${f}" ] || continue
        cp "${f}" "${dell_apps}/"
        chmod +x "${dell_apps}/$(basename "${f}")"
        (( copied++ )) || true
    done
    if [ "${copied}" -gt 0 ]; then
        ok "Copied ${copied} racadm utility scripts to ${dell_apps}/"
    else
        warn "No racadm_*.sh scripts found in ${SCRIPTS_DIR} — copy manually to ${dell_apps}/"
    fi

    # -- Reset iDRAC to apply network changes (~60 seconds) --------------------
    info "Resetting iDRAC to apply network settings (takes ~60 seconds)..."
    run "Reset iDRAC" racadm racreset

    ok "Section 13 complete — iDRAC configured"
    info "  Generation: iDRAC${idrac_gen:-?} | NIC: ${idrac_nic}"
    info "  IP:         ${idrac_ip} / ${idrac_mask}"
    info "  Gateway:    ${idrac_gw}"
    info "  Access:     https://${idrac_ip} (available in ~60 seconds)"
    info "  Scripts:    ${dell_apps}/racadm_*.sh"
}

# ---------------------------------------------------------------------------
# section_14_fail2ban
# ---------------------------------------------------------------------------
section_14_fail2ban() {
    prompt_section "Section 14: Fail2Ban (SSH brute-force protection)" "n" || return 0

    # ── Install ──────────────────────────────────────────────────────────────
    # Package name is 'fail2ban' on both RHEL and Ubuntu
    run "Install fail2ban" ${PKG_INSTALL} fail2ban

    # ── Configure ────────────────────────────────────────────────────────────
    local jail_conf="/etc/fail2ban/jail.conf"
    local jail_local="/etc/fail2ban/jail.local"

    if [ ! -f "${jail_conf}" ]; then
        err "/etc/fail2ban/jail.conf not found after install — cannot configure"
        return 1
    fi

    run "Copy jail.conf → jail.local" cp "${jail_conf}" "${jail_local}"

    # Set bantime = 15m in [DEFAULT] block
    run "Set bantime = 15m" \
        sed -i 's/^\(bantime\s*=\s*\).*/\115m/' "${jail_local}"

    # On Ubuntu the SSH daemon service is 'ssh'; on RHEL it's 'sshd'.
    # fail2ban's built-in [sshd] jail references the service by name.
    local f2b_sshd_svc
    case "$OS_FAMILY" in
        rhel)   f2b_sshd_svc="sshd" ;;
        ubuntu) f2b_sshd_svc="ssh"  ;;
        *)      f2b_sshd_svc="sshd" ;;
    esac

    # Enable [sshd] jail and set correct service name.
    # jail.local may have no [sshd] block yet — append one unconditionally;
    # fail2ban merges with built-in defaults so duplicate keys are fine.
    cat >> "${jail_local}" <<EOF

[sshd]
enabled  = true
port     = ssh
filter   = sshd
backend  = systemd
bantime  = 15m
maxretry = 5
EOF

    # Ubuntu's fail2ban sshd filter uses 'backend = auto' by default which
    # works with systemd journald; set it explicitly on both.
    if [ "$OS_FAMILY" = "ubuntu" ]; then
        # Ensure the service name override is set for Ubuntu
        sed -i "/^\[sshd\]/a backend = systemd" "${jail_local}" 2>/dev/null || true
    fi

    # ── Enable + start ───────────────────────────────────────────────────────
    run "Enable and start fail2ban" systemctl enable --now fail2ban

    # ── Verify ───────────────────────────────────────────────────────────────
    if systemctl is-active --quiet fail2ban; then
        ok "fail2ban is running"
    else
        err "fail2ban failed to start — check: journalctl -u fail2ban"
        return 1
    fi

    local jail_status
    jail_status=$(fail2ban-client status sshd 2>&1) && \
        ok "SSH jail active: $(echo "${jail_status}" | grep 'Currently banned')" || \
        warn "SSH jail not yet visible (may take a moment to initialize)"

    ok "Section 14 complete — fail2ban protecting SSH (bantime=15m, maxretry=5)"
}

# ---------------------------------------------------------------------------
# section_15_secure_sshd
# ---------------------------------------------------------------------------
section_15_secure_sshd() {
    prompt_section "Section 15: Harden SSH Daemon" "n" || return 0

    local sshd_cfg="/etc/ssh/sshd_config"
    local sshd_new="/etc/ssh/sshd_config.new"

    if [ ! -f "${sshd_cfg}" ]; then
        err "${sshd_cfg} not found — is openssh-server installed?"
        return 1
    fi

    info "Writing hardened config to ${sshd_new} then validating before replacing"

    # On RHEL/Rocky 9 the system crypto-policy controls OpenSSH algorithm lists
    # via /etc/crypto-policies/back-ends/opensshserver.config.  We write our
    # own explicit Ciphers/MACs/Kex below (which take precedence), but we also
    # advance the system policy to DEFAULT:NO-SHA1 so other services stay
    # consistent and the policy file no longer contradicts our sshd settings.
    if [ "$OS_FAMILY" = "rhel" ] && command -v update-crypto-policies &>/dev/null; then
        run "Set system crypto policy to DEFAULT:NO-SHA1" \
            update-crypto-policies --set DEFAULT:NO-SHA1
    fi

    # Determine sftp-server path (differs between RHEL and Ubuntu)
    local sftp_server
    case "$OS_FAMILY" in
        rhel)   sftp_server="/usr/libexec/openssh/sftp-server" ;;
        ubuntu) sftp_server="/usr/lib/openssh/sftp-server"     ;;
        *)      sftp_server="/usr/lib/openssh/sftp-server"     ;;
    esac

    # Write the hardened config to a staging file.
    # Explicit algorithm lists — valid on OpenSSH 8.7+ (RHEL 9) and 8.9+ (Ubuntu 22.04+):
    #   KexAlgorithms: sntrup761x25519 (PQ-hybrid, OpenSSH 8.5+) → curve25519 → dh-group16/18
    #                  → dh-group-exchange (widely supported fallback)
    #   Ciphers:       AEAD modes only (GCM + ChaCha); no CTR modes (unauthenticated)
    #   MACs:          ETM variants only; omitted entirely when AEAD ciphers are used
    #                  (OpenSSH ignores MACs for AEAD), but listed for non-AEAD fallback paths
    # HPC note: X11Forwarding, AllowTcpForwarding, AllowAgentForwarding left enabled —
    #   users need visualization tools, Jupyter tunnels, and agent forwarding to compute nodes.
    cat > "${sshd_new}" <<SSHD_EOF
# Hardened sshd_config — generated by dell_bright_deployment.sh
# Compatible with OpenSSH 8.7+ (RHEL/Rocky 9) and 8.9+ (Ubuntu 22.04/24.04)

# ── Protocol & addressing ────────────────────────────────────────────────────
Port 22
AddressFamily inet
ListenAddress 0.0.0.0

# ── Authentication ───────────────────────────────────────────────────────────
PermitRootLogin no
PubkeyAuthentication yes
AuthorizedKeysFile .ssh/authorized_keys
PasswordAuthentication no
PermitEmptyPasswords no
KbdInteractiveAuthentication no
HostbasedAuthentication no
IgnoreRhosts yes
GSSAPIAuthentication no
UsePAM yes

# ── Cryptography ─────────────────────────────────────────────────────────────
# sntrup761x25519: post-quantum hybrid KEX (OpenSSH 8.5+, both RHEL 9 and Ubuntu 22.04+)
KexAlgorithms sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512,diffie-hellman-group-exchange-sha256
Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com
MACs hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com

# ── Session limits ───────────────────────────────────────────────────────────
LoginGraceTime 60
MaxAuthTries 4
MaxSessions 10
ClientAliveInterval 300
ClientAliveCountMax 2
TCPKeepAlive no

# ── Forwarding (HPC: enabled for tunnels, visualization, agent forwarding) ───
AllowAgentForwarding yes
AllowTcpForwarding yes
GatewayPorts no
X11Forwarding yes
X11DisplayOffset 10
PermitTunnel no

# ── Subsystems ───────────────────────────────────────────────────────────────
Subsystem sftp ${sftp_server}

# ── Logging ──────────────────────────────────────────────────────────────────
SyslogFacility AUTH
LogLevel VERBOSE

# ── Misc ─────────────────────────────────────────────────────────────────────
PrintMotd no
Banner none
AcceptEnv LANG LC_*
UseDNS no
SSHD_EOF

    # Validate before overwriting
    run "Validate new sshd config" sshd -t -f "${sshd_new}"

    cp -p "${sshd_cfg}" "${sshd_cfg}.bak"
    run "Replace sshd_config with hardened version" mv "${sshd_new}" "${sshd_cfg}"

    run "Restart ${SSHD_SVC}" systemctl restart "${SSHD_SVC}"

    if systemctl is-active --quiet "${SSHD_SVC}"; then
        ok "SSH daemon restarted successfully with hardened config"
    else
        err "SSH daemon failed to restart — original backed up at ${sshd_cfg}.bak"
        err "Check: journalctl -u ${SSHD_SVC}"
        return 1
    fi

    info "Settings applied:"
    info "  PermitRootLogin          no"
    info "  PasswordAuthentication   no  (key-only)"
    info "  KexAlgorithms            sntrup761x25519, curve25519, dh-group16/18, dh-gex"
    info "  Ciphers                  chacha20-poly1305, aes256-gcm, aes128-gcm"
    info "  MACs                     hmac-sha2-512/256-etm"
    info "  X11 / TCP / Agent fwd    yes  (HPC workloads)"
    info "  LoginGraceTime 60s  |  MaxAuthTries 4  |  ClientAlive 300s×2"
# ── Session limits ───────────────────────────────────────────────────────────
LoginGraceTime 60
MaxAuthTries 4
MaxSessions 10
ClientAliveInterval 300
ClientAliveCountMax 2
TCPKeepAlive no

# ── Forwarding (HPC: enabled for tunnels, visualization, agent forwarding) ───
AllowAgentForwarding yes
AllowTcpForwarding yes
GatewayPorts no
X11Forwarding yes
X11DisplayOffset 10
PermitTunnel no

# ── Subsystems ───────────────────────────────────────────────────────────────
Subsystem sftp ${sftp_server}

# ── Logging ──────────────────────────────────────────────────────────────────
SyslogFacility AUTH
LogLevel VERBOSE

# ── Misc ─────────────────────────────────────────────────────────────────────
PrintMotd no
Banner none
AcceptEnv LANG LC_*
UseDNS no
SSHD_EOF

    # Validate before overwriting
    run "Validate new sshd config" sshd -t -f "${sshd_new}"

    cp -p "${sshd_cfg}" "${sshd_cfg}.bak"
    run "Replace sshd_config with hardened version" mv "${sshd_new}" "${sshd_cfg}"

    run "Restart ${SSHD_SVC}" systemctl restart "${SSHD_SVC}"

    if systemctl is-active --quiet "${SSHD_SVC}"; then
        ok "SSH daemon restarted successfully with hardened config"
    else
        err "SSH daemon failed to restart — original backed up at ${sshd_cfg}.bak"
        err "Check: journalctl -u ${SSHD_SVC}"
        return 1
    fi

    info "Settings applied:"
    info "  PermitRootLogin          no"
    info "  PasswordAuthentication   no  (key-only)"
    info "  KexAlgorithms            sntrup761x25519, curve25519, dh-group16/18, dh-gex"
    info "  Ciphers                  chacha20-poly1305, aes256-gcm, aes128-gcm"
    info "  MACs                     hmac-sha2-512/256-etm"
    info "  X11 / TCP / Agent fwd    yes  (HPC workloads)"
    info "  LoginGraceTime 60s  |  MaxAuthTries 4  |  ClientAlive 300s×2"
    info "  Original config saved to ${sshd_cfg}.bak"
    warn "Ensure your SSH public key is in ~/.ssh/authorized_keys BEFORE logging out"
    warn "PasswordAuthentication is now DISABLED — key access required to re-enter"

    ok "Section 15 complete — sshd hardened"
}

# ---------------------------------------------------------------------------
# Section table — single source of truth for order, function names, descriptions
# ---------------------------------------------------------------------------
SECTION_TABLE=(
    "01:section_01_initial_setup:Initial Setup"
    "02:section_02_idrac_tools:Dell iDRACTools (racadm + ipmitool)"
    "03:section_03_local_repo:Local OS Repository from ISO"
    "04:section_04_ofed:Mellanox DOCA-OFED"
    "05:section_05_create_users:Create Users"
    "06:section_06_hpcx:Mellanox HPC-X"
    "07:section_07_cuda_base_image:GPU Base Image (clone + Apptainer + CUDA + DCGM + FabricManager)"
    "08:section_08_node_categories:Node Categories"
    "09:section_09_intel_oneapi:Intel OneAPI"
    "10:section_10_cuda_head_node:CUDA Toolkit on Head Node"
    "11:section_11_slurm:Slurm Workload Manager"
    "12:section_12_network:Network Configuration"
    "13:section_13_configure_idrac:Configure Head Node iDRAC"
    "14:section_14_fail2ban:fail2ban"
    "15:section_15_secure_sshd:Secure SSHD"
)

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
main() {
    local start_from=1
    local run_single=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -f|--from)
                start_from="${2:-}"; shift 2 ;;
            -s|--section)
                run_single="${2:-}"; shift 2 ;;
            -l|--list)
                echo ""
                printf "  %-4s  %-40s\n" "Sec" "Description"
                printf "  %-4s  %-40s\n" "---" "-----------"
                for _entry in "${SECTION_TABLE[@]}"; do
                    printf "  %-4s  %s\n" "${_entry%%:*}" "${_entry##*:}"
                done
                echo ""
                exit 0 ;;
            -h|--help)
                echo "Usage: $(basename "$0") [OPTIONS]"
                echo "  -f, --from N      Start from section N (skip earlier sections)"
                echo "  -s, --section N   Run only section N"
                echo "  -l, --list        List all sections and exit"
                echo "  -h, --help        Show this help and exit"
                exit 0 ;;
            *)
                echo "Unknown argument: $1" >&2; exit 1 ;;
        esac
    done

    detect_os
    wait_for_firstboot
    check_internet
    check_repo_live
    prompt_cluster_arch

    echo ""
    echo -e "${C_INFO}Deployment log: ${LOG_FILE}${C_RESET}"
    echo ""

    local _num _func _entry
    for _entry in "${SECTION_TABLE[@]}"; do
        _num=$(( 10#${_entry%%:*} ))
        _func="${_entry#*:}"; _func="${_func%%:*}"
        if [ -n "$run_single" ]; then
            [ "$_num" -eq "$(( 10#$run_single ))" ] && "$_func"
        elif [ "$_num" -ge "$(( 10#$start_from ))" ]; then
            "$_func"
        fi
    done
}

main "$@"
