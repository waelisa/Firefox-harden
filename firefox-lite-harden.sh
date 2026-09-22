#!/bin/bash

#############################################################################################################################
#
# Wael Isa
# Website:  https://www.wael.name
# GitHub:   https://github.com/waelisa
# Version:  v2.4.1
# Build Date: 2026-09-22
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
#   LITE Firefox anti-tracking script. Stops tracking and telemetry
#   that actually matters, and touches NOTHING that a bank site
#   depends on. This is deliberately NOT LibreWolf-style hardening.
#
#   ▸ Stop Firefox telemetry and tracking.
#   ▸ Keep banking sites fully functional.
#   ▸ 23 prefs, all tracking/telemetry only.
#
# What it does (all tracking-related):
#   • Enables Enhanced Tracking Protection (Firefox "standard" level)
#   • Blocks social trackers and cryptominers
#   • Sends Do Not Track header
#   • Disables telemetry (health report, policy submissions, toolkit)
#   • Disables search suggestions, history suggestions, sponsored content
#   • Disables prefetch / DNS prefetch / network predictor
#   • Wipes history, cache, formdata on shutdown
#
# What it deliberately does NOT touch (banking safety):
#   • Cookies and sessions — never cleared, bank 2FA survives
#   • Password manager — left at whatever the user has set
#   • WebRTC — left ON (bank chat / video verify)
#   • Geolocation — left ON (fraud checks)
#   • HTTPS-Only Mode — left OFF globally
#   • Safe Browsing — left ON
#   • resistFingerprinting, first-party isolate, DoH, TLS versions — untouched
#
# IMPORTANT — BEFORE RUNNING:
#   Quit Firefox completely, or it will overwrite user.js on exit and
#   your settings will vanish. Use:
#       pkill -f firefox 2>/dev/null || true
#
# Usage:
#   chmod +x firefox-lite-harden.sh
#   pkill -f firefox 2>/dev/null || true
#   ./firefox-lite-harden.sh
#   firefox &
#
# Verify:
#   about:config        → search any pref from the list, must show bold
#   about:support       → "Modified Preferences" section
#   about:telemetry     → "Current Ping" should say Telemetry is disabled
#
# Changelog:
#   v2.4.1 - Fixed pref count report (was 21, correct count is 23).
#            Header rewritten with pre-run instructions and verify
#            steps. Build date updated.
#   v2.4.0 - LITE rewrite. 23 prefs, all tracking/telemetry only.
#            Validation rewritten without associative arrays (fixes
#            false warnings on bash 3.2 / zsh-leaked-env systems).
#   v2.3.0 - Banking-safe audit (kept as reference)
#   v2.2.0 - Backup always first
#   v2.1.0 - Fixed profile timeout
#   v2.0.0 - Rewrite
#   v1.0.0 - Initial
#
#############################################################################################################################

set -e

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'

FIREFOX_PROFILE=""
BACKUP_DIR=""
BACKUP_TAKEN=false
SCRIPT_VERSION="v2.4.1"
PREF_COUNT=23

print_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
print_error()   { echo -e "${RED}[ERROR]${NC} $1"; }

detect_os_sed() {
    if [[ "$OSTYPE" == "darwin"* ]]; then SED_INPLACE="sed -i ''"; else SED_INPLACE="sed -i"; fi
}

check_firefox() {
    command -v firefox &>/dev/null || { print_error "Firefox not installed."; exit 1; }
    print_success "Firefox: $(firefox --version 2>/dev/null || echo unknown)"
}

warn_if_firefox_running() {
    if pgrep -f firefox &>/dev/null; then
        print_warning "Firefox is currently running."
        print_warning "If you don't quit it now, it will overwrite user.js on exit"
        print_warning "and your settings will be lost. Recommended:"
        print_warning "    pkill -f firefox"
        echo -n "Continue anyway? (y/N): "
        read -r answer || answer="n"
        [[ "$answer" =~ ^[Yy]$ ]] || { print_info "Aborted."; exit 0; }
    fi
}

find_firefox_profile() {
    shopt -s nullglob
    local candidates=(
        "$HOME/.mozilla/firefox/"*.default*
        "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox/"*.default*
        "$HOME/snap/firefox/common/.mozilla/firefox/"*.default*
    )
    for dir in "${candidates[@]}"; do
        if [ -d "$dir" ] && [ -f "$dir/prefs.js" ]; then
            FIREFOX_PROFILE="$dir"
            print_success "Profile: $FIREFOX_PROFILE"
            return 0
        fi
    done
    print_error "No Firefox profile found. Launch Firefox once first."
    return 1
}

backup_config() {
    BACKUP_DIR="$HOME/firefox-lite-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    local copied=0
    [ -f "$FIREFOX_PROFILE/prefs.js" ] && cp "$FIREFOX_PROFILE/prefs.js" "$BACKUP_DIR/" && copied=$((copied+1))
    [ -f "$FIREFOX_PROFILE/user.js" ]  && cp "$FIREFOX_PROFILE/user.js"  "$BACKUP_DIR/" && copied=$((copied+1))

    cat > "$BACKUP_DIR/README.txt" <<EOF
Firefox Lite Anti-Tracking — Backup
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

set_pref() {
    local pref_name="$1" pref_value="$2" pref_type="$3"
    local user_js="$FIREFOX_PROFILE/user.js"
    local line
    case "$pref_type" in
        string) line="user_pref(\"$pref_name\", \"$pref_value\");" ;;
        *)      line="user_pref(\"$pref_name\", $pref_value);" ;;
    esac
    $SED_INPLACE "/^user_pref(\"$pref_name\"/d" "$user_js" 2>/dev/null || true
    echo "$line" >> "$user_js"
}

apply_lite_hardening() {
    local user_js="$FIREFOX_PROFILE/user.js"
    print_info "Applying LITE anti-tracking settings ${SCRIPT_VERSION}..."

    : > "$user_js"
    cat >> "$user_js" <<EOF
// Firefox Lite Anti-Tracking — ${SCRIPT_VERSION}
// Applied: $(date)
// Author: Wael Isa (https://www.wael.name)
// Tracking + telemetry only. Banking sites unaffected.
// ${PREF_COUNT} prefs — see script header for full list.

EOF

    # --- Tracking protection ---
    set_pref "browser.contentblocking.category"                  "standard" bool
    set_pref "privacy.trackingprotection.enabled"                "true"  bool
    set_pref "privacy.trackingprotection.socialtracking.enabled" "true"  bool
    set_pref "privacy.trackingprotection.cryptomining.enabled"   "true"  bool
    set_pref "privacy.donottrackheader.enabled"                  "true"  bool

    # --- Shutdown cleanup (cookies/sessions preserved) ---
    set_pref "privacy.sanitize.sanitizeOnShutdown"  "true"  bool
    set_pref "privacy.clearOnShutdown.history"      "true"  bool
    set_pref "privacy.clearOnShutdown.cache"        "true"  bool
    set_pref "privacy.clearOnShutdown.cookies"      "false" bool
    set_pref "privacy.clearOnShutdown.sessions"     "false" bool
    set_pref "privacy.clearOnShutdown.offlineApps"  "false" bool
    set_pref "privacy.clearOnShutdown.formdata"     "true"  bool

    # --- Anti-tracking noise reduction ---
    set_pref "browser.search.suggest.enabled"                          "false" bool
    set_pref "browser.urlbar.suggest.history"                          "false" bool
    set_pref "browser.urlbar.suggest.topsites"                         "false" bool
    set_pref "browser.newtabpage.activity-stream.showSponsored"        "false" bool
    set_pref "browser.newtabpage.activity-stream.showSponsoredTopSites" "false" bool

    # --- Telemetry off ---
    set_pref "datareporting.healthreport.uploadEnabled"   "false" bool
    set_pref "datareporting.policy.dataSubmissionEnabled" "false" bool
    set_pref "toolkit.telemetry.enabled"                  "false" bool

    # --- Network prefetch/predictor off ---
    set_pref "network.prefetch-next"       "false" bool
    set_pref "network.dns.disablePrefetch" "true"  bool
    set_pref "network.predictor.enabled"   "false" bool

    print_success "LITE hardening applied (${PREF_COUNT} prefs)."
}

validate_settings() {
    print_info "Validating..."
    local user_js="$FIREFOX_PROFILE/user.js"
    local ok=0 fail=0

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

    local entry pref expected
    for entry in "${entries[@]}"; do
        pref="${entry%%=*}"
        expected="${entry#*=}"
        if grep -qE "^user_pref\(\"${pref//./\\.}\", \"?${expected}\"?\);" "$user_js"; then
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

restore_backup() {
    local bdir="$1"
    [ -d "$bdir" ] || { print_error "No backup at $bdir"; return 1; }
    local n=0
    [ -f "$bdir/prefs.js" ] && cp "$bdir/prefs.js" "$FIREFOX_PROFILE/" && n=$((n+1))
    [ -f "$bdir/user.js" ]  && cp "$bdir/user.js"  "$FIREFOX_PROFILE/" && n=$((n+1))
    [ "$n" -eq 0 ] && rm -f "$FIREFOX_PROFILE/user.js"
    print_success "Restored ($n file(s))."
}

main() {
    echo -e "${GREEN}========================================${NC}"
    echo -e "${BLUE}  Firefox Lite Anti-Tracking ${SCRIPT_VERSION}${NC}"
    echo -e "${GREEN}  (Banking-Safe, Minimal — ${PREF_COUNT} prefs)${NC}"
    echo -e "${GREEN}  Build: 2026-09-22${NC}"
    echo -e "${GREEN}========================================${NC}"

    detect_os_sed
    check_firefox
    warn_if_firefox_running

    if ! find_firefox_profile; then exit 1; fi

    print_info "Backing up first..."
    backup_config || { print_error "Backup failed."; exit 1; }

    apply_lite_hardening
    validate_settings

    echo -e "\n${GREEN}=== Done ===${NC}"
    print_success "Tracking blocked. Banking sites untouched."
    print_info "Restart Firefox to apply."
    echo -e "${BLUE}Kept working on purpose:${NC} cookies, sessions, WebRTC, geo, Safe Browsing, password manager."

    echo -e "\n${BLUE}Verify after launch:${NC}"
    echo -e "  • about:config     → any pref from the list should show bold"
    echo -e "  • about:support    → \"Modified Preferences\" section"
    echo -e "  • about:telemetry  → \"Current Ping\" should say Telemetry is disabled"

    if [ "$BACKUP_TAKEN" = true ] && [ -n "$BACKUP_DIR" ]; then
        echo -e "\n${YELLOW}Backup:${NC} $BACKUP_DIR"
        echo -n "Undo and restore? (y/N): "
        read -r answer || answer="n"
        [[ "$answer" =~ ^[Yy]$ ]] && restore_backup "$BACKUP_DIR"
    fi
}

main
