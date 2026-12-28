#!/usr/bin/env bash
# ==========================================================
#
# Firefox Lite Anti‑Tracking – v2.5.0 (2026-12-28)
#
# Author: Wael Isa  (https://www.wael.name)
# GitHub: https://github.com/waelisa
# License: MIT
#
# ██╗    ██╗ █████╗ ███████╗██╗         ██╗███████╗ █████╗
# ██║    ██║██╔══██╗██╔════╝██║         ██║██╔════╝██╔══██╗
# ██║ █╗ ██║███████║█████╗  ██║         ██║███████╗███████║
# ██║███╗██║██╔══██║██╔══╝  ██║         ██║╚════██║██╔══██║
# ╚███╔███╔╝██║  ██║███████╗███████╗    ██║███████╗██║  ██║
# ╚══╝╚══╝ ╚═╝  ╚═╝╚══════╝╚══════╝    ╚═╝╚══════╝╚═╝  ╚═╝
#
# Description:
#   LITE Firefox anti‑tracking script.
#   Stops telemetry, social trackers, cryptominers, etc.,
#   while leaving banking sites fully functional.
#
#   • Enhanced Tracking Protection (standard level)
#   • Do‑Not‑Track header
#   • Clears history/cache/formdata on shutdown (cookies & sessions preserved)
#   • Disables search suggestions, URL‑bar suggestions, sponsored content
#   • Turns off network prefetch/predictor
#
# Banking‑safe: cookies, sessions, WebRTC, geolocation,
# HTTPS‑Only mode, Safe Browsing, password manager,
# TLS versions, private browsing are untouched.
#
# Usage:
#   1. Quit Firefox completely.
#   2. chmod +x firefox-lite-harden.sh
#   3. ./firefox-lite-harden.sh          # normal run
#   4. ./firefox-lite-harden.sh --dry-run      # show plan, no changes
#   5. ./firefox-lite-harden.sh --undo <dir>    # restore a backup
#
# Verify:
#   • about:config – pref names appear bold.
#   • about:support → “Modified Preferences” lists all prefs.
#   • about:telemetry → Current Ping shows telemetry disabled.
#
# Changelog:
#   v2.5.0 – Added robust profile detection (handles spaces,
#            includes ~/.config/mozilla/firefox/wWkLUBYo.Profile 1/).
#   v2.4.1 – Fixed pref count report (was 21, correct is 23).
#   v2.4.0 – LITE rewrite – 23 prefs only.
#   … etc …
#
# ==========================================================

set -euo pipefail

# ------------------------------------------------------------------
# Colours for pretty output
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; NC='\033[0m'

SCRIPT_VERSION="v2.5.0"
PREF_COUNT=23

BACKUP_DIR=""
FIREFOX_PROFILE=""
DRY_RUN=false
BACKUP_TAKEN=false

# ------------------------------------------------------------------
print_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
print_error()   { echo -e "${RED}[ERROR]${NC} $1"; }

# ------------------------------------------------------------------
detect_os_sed() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        SED_INPLACE="sed -i ''"
    else
        SED_INPLACE="sed -i"
    fi
}

# ------------------------------------------------------------------
check_firefox() {
    command -v firefox &>/dev/null || { print_error "Firefox not installed."; exit 1; }
    local ver
    if ver=$(firefox --version 2>/dev/null); then
        print_success "Firefox: $ver"
    else
        print_warning "Firefox version unknown."
    fi
}

# ------------------------------------------------------------------
warn_if_firefox_running() {
    if pgrep -f firefox &>/dev/null; then
        print_warning "Firefox is currently running."
        print_warning "If you don't quit it now, it will overwrite user.js on exit and your settings will be lost."
        read -rp "Continue anyway? (y/N): " answer || answer="n"
        [[ "$answer" =~ ^[Yy]$ ]] || { print_info "Aborted."; exit 0; }
    fi
}

# ------------------------------------------------------------------
# Very robust profile detection – handles spaces and all known paths
detect_firefox_profile() {
    # All directories where Firefox may keep a profile on Linux
    local base_dirs=(
        "$HOME/.mozilla/firefox"
        "$XDG_DATA_HOME/mozilla/firefox"
        "$XDG_CONFIG_HOME/mozilla/firefox"
        "${MOZILLA_HOME:-$HOME/.config/mozilla/firefox}"   # <-- the path you mentioned
        "$HOME/.cache/mozilla/firefox"
        "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
        "$HOME/snap/firefox/common/.mozilla/firefox"
    )

    for base in "${base_dirs[@]}"; do
        [ -d "$base" ] || continue

        # Find any sub‑directory that contains prefs.js.
        # Using -print0 / read -d '' so names with spaces are handled correctly.
        while IFS= read -r -d '' dir; do
            if [[ -f "$dir/prefs.js" ]]; then
                FIREFOX_PROFILE="$dir"
                print_success "Detected profile: $FIREFOX_PROFILE"
                return 0
            fi
        done < <(find "$base" -maxdepth 1 -type d -print0)
    done

    print_error "No Firefox profile found. Please launch Firefox once to create a profile."
    return 1
}

# ------------------------------------------------------------------
backup_config() {
    BACKUP_DIR="$HOME/firefox-lite-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    local copied=0

    [ -f "$FIREFOX_PROFILE/prefs.js" ] && cp "$FIREFOX_PROFILE/prefs.js" "$BACKUP_DIR/" && copied=$((copied+1))
    [ -f "$FIREFOX_PROFILE/user.js"  ] && cp "$FIREFOX_PROFILE/user.js"  "$BACKUP_DIR/" && copied=$((copied+1))

    cat > "$BACKUP_DIR/README.txt" <<EOF
Firefox Lite Anti‑Tracking — Backup
Script version : $SCRIPT_VERSION
Date           : $(date)
Source profile : $FIREFOX_PROFILE
Files captured : $copied
Prefs applied  : $PREF_COUNT
EOF

    if [ "$copied" -gt 0 ]; then
        print_success "Backed up $copied file(s) → $BACKUP_DIR"
    else
        print_warning "Nothing to back up (fresh profile). Manifest written."
    fi

    BACKUP_TAKEN=true
}

# ------------------------------------------------------------------
declare -a PREFS=(
    # Tracking protection
    "browser.contentblocking.category standard string"
    "privacy.trackingprotection.enabled true bool"
    "privacy.trackingprotection.socialtracking.enabled true bool"
    "privacy.trackingprotection.cryptomining.enabled true bool"
    "privacy.donottrackheader.enabled true bool"

    # Shutdown cleanup (cookies/sessions preserved)
    "privacy.sanitize.sanitizeOnShutdown true bool"
    "privacy.clearOnShutdown.history true bool"
    "privacy.clearOnShutdown.cache true bool"
    "privacy.clearOnShutdown.cookies false bool"
    "privacy.clearOnShutdown.sessions false bool"
    "privacy.clearOnShutdown.offlineApps false bool"
    "privacy.clearOnShutdown.formdata true bool"

    # Anti‑tracking noise reduction
    "browser.search.suggest.enabled false bool"
    "browser.urlbar.suggest.history false bool"
    "browser.urlbar.suggest.topsites false bool"
    "browser.newtabpage.activity-stream.showSponsored false bool"
    "browser.newtabpage.activity-stream.showSponsoredTopSites false bool"

    # Telemetry off
    "datareporting.healthreport.uploadEnabled false bool"
    "datareporting.policy.dataSubmissionEnabled false bool"
    "toolkit.telemetry.enabled false bool"

    # Network prefetch/predictor off
    "network.prefetch-next false bool"
    "network.dns.disablePrefetch true bool"
    "network.predictor.enabled false bool"
)

# ------------------------------------------------------------------
set_pref() {
    local pref_name="$1" pref_value="$2" pref_type="$3"
    local user_js="$FIREFOX_PROFILE/user.js"
    local line
    case "$pref_type" in
        string) line="user_pref(\"$pref_name\", \"$pref_value\");" ;;
        *)      line="user_pref(\"$pref_name\", $pref_value);" ;;
    esac
    # Remove any existing definition of this pref
    $SED_INPLACE "/^\\s*user_pref(\\\"$pref_name\\\")/d" "$user_js" 2>/dev/null || true
    echo "$line" >> "$user_js"
}

# ------------------------------------------------------------------
apply_lite_hardening() {
    local user_js="$FIREFOX_PROFILE/user.js"
    print_info "Applying LITE anti‑tracking settings $SCRIPT_VERSION..."

    : > "$user_js"
    cat >> "$user_js" <<EOF
// Firefox Lite Anti‑Tracking — ${SCRIPT_VERSION}
// Applied: $(date)
// Author: Wael Isa (https://www.wael.name)
// Tracking + telemetry only. Banking sites unaffected.
// ${PREF_COUNT} prefs — see script header for full list.
EOF

    for pref_def in "${PREFS[@]}"; do
        local name value type
        read -r name value type <<< "$pref_def"
        set_pref "$name" "$value" "$type"
    done

    print_success "LITE hardening applied (${PREF_COUNT} prefs)."
}

# ------------------------------------------------------------------
validate_settings() {
    print_info "Validating..."
    local user_js="$FIREFOX_PROFILE/user.js"
    local ok=0 fail=0

    # Expected pref lines (name=value)
    local entries=(
        "browser.contentblocking.category=standard"
        "privacy.trackingprotection.enabled=true"
        "privacy.trackingprotection.socialtracking.enabled=true"
        "privacy.trackingprotection.cryptomining.enabled=true"
        "privacy.donottrackheader.enabled=true"
        "privacy.sanitize.sanitizeOnShutdown=true"
        "privacy.clearOnShutdown.history=true"
        "privacy.clearOnShutdown.cache=true"
        "privacy.clearOnShutdown.cookies=false"
        "privacy.clearOnShutdown.sessions=false"
        "privacy.clearOnShutdown.offlineApps=false"
        "privacy.clearOnShutdown.formdata=true"
        "browser.search.suggest.enabled=false"
        "browser.urlbar.suggest.history=false"
        "browser.urlbar.suggest.topsites=false"
        "browser.newtabpage.activity-stream.showSponsored=false"
        "browser.newtabpage.activity-stream.showSponsoredTopSites=false"
        "datareporting.healthreport.uploadEnabled=false"
        "datareporting.policy.dataSubmissionEnabled=false"
        "toolkit.telemetry.enabled=false"
        "network.prefetch-next=false"
        "network.dns.disablePrefetch=true"
        "network.predictor.enabled=false"
    )

    if [ "${#entries[@]}" -ne "$PREF_COUNT" ]; then
        print_warning "Internal count mismatch: array=${#entries[@]} expected=$PREF_COUNT"
    fi

    for entry in "${entries[@]}"; do
        local pref="${entry%%=*}"
        local expected="${entry#*=}"
        if grep -qE "^\\s*user_pref\\(\"${pref//./\\.}\",\\s?\"?$expected\"?\\);" "$user_js"; then
            ok=$((ok+1))
        else
            print_warning "✗ $pref = $expected (missing)"
            fail=$((fail+1))
        fi
    done

    if [ "$fail" -eq 0 ]; then
        print_success "All $ok prefs verified."
    else
        print_warning "$ok ok, $fail missing."
    fi
}

# ------------------------------------------------------------------
restore_backup() {
    local bdir="$1"
    if [ ! -d "$bdir" ]; then
        print_error "No backup at $bdir"
        return 1
    fi
    local n=0
    [ -f "$bdir/prefs.js" ] && cp "$bdir/prefs.js" "$FIREFOX_PROFILE/" && n=$((n+1))
    [ -f "$bdir/user.js"  ] && cp "$bdir/user.js"  "$FIREFOX_PROFILE/" && n=$((n+1))
    if [ "$n" -eq 0 ]; then
        rm -f "$FIREFOX_PROFILE/user.js"
    fi
    print_success "Restored ($n file(s))."
}

# ------------------------------------------------------------------
dry_run() {
    print_info "Dry‑run mode: No changes will be made."

    check_firefox
    warn_if_firefox_running

    echo -e "\n${YELLOW}Backup would be made to:${NC} $HOME/firefox-lite-backup-<YYYYMMDD-HHMMSS>"

    echo -e "\n${GREEN}Preferences that would be written:${NC}"
    for pref_def in "${PREFS[@]}"; do
        local name value type
        read -r name value type <<< "$pref_def"
        printf "  %-45s = %s (%s)\n" "$name" "$value" "$type"
    done

    echo -e "\n${GREEN}Dry run complete – no files were modified.${NC}"
    exit 0
}

# ------------------------------------------------------------------
usage() {
cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --undo <backup_dir>   Restore configuration from the specified backup directory.
  --dry-run             Show what would be done, but make no changes.
  -h, --help            Display this help message and exit.

If no options are given, the script will:
  • Verify Firefox is installed.
  • Warn if Firefox is running (unless you confirm to continue).
  • Find your default profile (searches .mozilla, .cache/mozilla,
    .config/mozilla, snap, flatpak, etc.).
  • Backup prefs.js & user.js into a timestamped directory under \$HOME/.
  • Apply the LITE anti‑tracking preferences.
  • Validate that all prefs were written.
  • Offer to undo by restoring the backup after completion.

EOF
}

# ------------------------------------------------------------------
main() {
    # Parse options
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --undo)
                shift
                if [ $# -lt 1 ]; then print_error "Missing backup directory for --undo."; exit 1; fi
                BACKUP_DIR="$1"
                restore_backup "$BACKUP_DIR"
                exit 0
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done

    if [ "$DRY_RUN" = true ]; then
        dry_run   # prints plan and exits
    fi

    echo -e "${GREEN}========================================${NC}"
    echo -e "${BLUE}  Firefox Lite Anti‑Tracking ${SCRIPT_VERSION}${NC}"
    echo -e "${GREEN}  (Banking‑Safe, Minimal — ${PREF_COUNT} prefs)${NC}"
    echo -e "${GREEN}  Build: 2026-12-28${NC}"
    echo -e "${GREEN}========================================${NC}"

    detect_os_sed
    check_firefox
    warn_if_firefox_running

    # ------------------------------------------------------------
    if ! detect_firefox_profile; then exit 1; fi
    # ------------------------------------------------------------

    print_info "Backing up first..."
    backup_config || { print_error "Backup failed."; exit 1; }

    apply_lite_hardening
    validate_settings

    echo -e "\n${GREEN}=== Done ===${NC}"
    print_success "Tracking blocked. Banking sites untouched."
    print_info "Restart Firefox to apply."

    echo -e "\n${BLUE}Kept working on purpose:${NC} cookies, sessions, WebRTC, geo, HTTPS‑Only mode, Safe Browsing, password manager, TLS versions, private browsing."

    echo -e "\n${BLUE}Verify after launch:${NC}"
    echo -e "  • about:config     → any pref from the list should show bold"
    echo -e "  • about:support    → \"Modified Preferences\" section"
    echo -e "  • about:telemetry  → \"Current Ping\" should say telemetry is disabled"

    if [ "$BACKUP_TAKEN" = true ] && [ -n "$BACKUP_DIR" ]; then
        echo -e "\n${YELLOW}Backup:${NC} $BACKUP_DIR"
        read -rp "Undo and restore? (y/N): " answer || answer="n"
        [[ "$answer" =~ ^[Yy]$ ]] && restore_backup "$BACKUP_DIR"
    fi
}

main "$@"
