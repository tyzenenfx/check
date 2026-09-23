#!/bin/bash

# ============================================================
# cPanel Security CVE Verification Script
# CVE-2026-87899 - cPanel CalDAV/CardDAV
# CVE-2026-87900 - WP Toolkit
# CVE-2026-65639 - CSF
#
# Read-only verification script.
# Does NOT perform updates.
# ============================================================

PASS=0
WARN=0
FAIL=0

green() { echo -e "\033[32m$1\033[0m"; }
yellow() { echo -e "\033[33m$1\033[0m"; }
red() { echo -e "\033[31m$1\033[0m"; }

pass() {
    green "[PASS] $1"
    ((PASS++))
}

warn() {
    yellow "[WARN] $1"
    ((WARN++))
}

fail() {
    red "[FAIL] $1"
    ((FAIL++))
}

echo "============================================================"
echo " cPanel Security CVE Verification"
echo "============================================================"
echo "Hostname : $(hostname -f 2>/dev/null)"
echo "Date     : $(date)"
echo

# ------------------------------------------------------------
# CVE-2026-87899 - cPanel
# ------------------------------------------------------------

echo "============================================================"
echo "CVE-2026-87899 - cPanel CalDAV/CardDAV"
echo "============================================================"

CPANEL_VERSION=$(cat /usr/local/cpanel/version 2>/dev/null)

if [[ -z "$CPANEL_VERSION" ]]; then
    warn "cPanel installation not detected."
else
    echo "Installed cPanel version: $CPANEL_VERSION"

    # Extract numeric version
    CPANEL_NUM=$(echo "$CPANEL_VERSION" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)

    if [[ -n "$CPANEL_NUM" ]]; then
        echo "Detected version: $CPANEL_NUM"

        # Convert version to comparable integer
        version_ge() {
            [ "$(printf '%s\n' "$1" "$2" | sort -V | head -n1)" = "$2" ]
        }

        if version_ge "$CPANEL_NUM" "11.138.0.8"; then
            pass "cPanel version is patched for CVE-2026-87899."
        elif version_ge "$CPANEL_NUM" "11.136.0.41"; then
            pass "cPanel version is patched for CVE-2026-87899."
        elif version_ge "$CPANEL_NUM" "11.134.0.57"; then
            pass "cPanel version is patched for CVE-2026-87899."
        else
            fail "cPanel version may be vulnerable. Update required."
        fi
    else
        warn "Unable to determine cPanel version."
    fi
fi

echo

# ------------------------------------------------------------
# CVE-2026-87900 - WP Toolkit
# ------------------------------------------------------------

echo "============================================================"
echo "CVE-2026-87900 - WP Toolkit"
echo "============================================================"

WP_VERSION=""

if command -v rpm >/dev/null 2>&1; then
    WP_VERSION=$(rpm -qa | grep -iE 'wp.?toolkit|plesk.*wp' | head -1)
fi

if [[ -z "$WP_VERSION" ]]; then
    WP_BIN="/usr/local/cpanel/3rdparty/wp-toolkit/plesk/bin/product"

    if [[ -x "$WP_BIN" ]]; then
        WP_VERSION=$("$WP_BIN" --version 2>/dev/null | head -1)
    fi
fi

if [[ -z "$WP_VERSION" ]]; then
    warn "WP Toolkit not detected."
else
    echo "WP Toolkit detected:"
    echo "$WP_VERSION"

    # Try to extract semantic version
    WP_NUM=$(echo "$WP_VERSION" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)

    if [[ -n "$WP_NUM" ]]; then
        if [ "$(printf '%s\n' "$WP_NUM" "6.11.3" | sort -V | head -n1)" = "6.11.3" ]; then
            pass "WP Toolkit version is patched (6.11.3+)."
        else
            fail "WP Toolkit version is below 6.11.3. Update required."
        fi
    else
        warn "Unable to determine WP Toolkit version."
    fi
fi

echo

# ------------------------------------------------------------
# CVE-2026-65639 - CSF
# ------------------------------------------------------------

echo "============================================================"
echo "CVE-2026-65639 - CSF"
echo "============================================================"

CSF_VERSION=""

if command -v csf >/dev/null 2>&1; then
    CSF_VERSION=$(csf -v 2>/dev/null | head -1)
elif [[ -x /usr/sbin/csf ]]; then
    CSF_VERSION=$(/usr/sbin/csf -v 2>/dev/null | head -1)
fi

if [[ -z "$CSF_VERSION" ]]; then
    warn "CSF not installed/detected."
else
    echo "CSF version:"
    echo "$CSF_VERSION"

    CSF_NUM=$(echo "$CSF_VERSION" | grep -oE '[0-9]+\.[0-9]+' | head -1)

    if [[ -n "$CSF_NUM" ]]; then
        if [ "$(printf '%s\n' "$CSF_NUM" "16.30" | sort -V | head -n1)" = "16.30" ]; then
            pass "CSF version is patched (16.30+)."
        else
            fail "CSF version is below 16.30. Update required."
        fi
    else
        warn "Unable to determine CSF version."
    fi
fi

echo

# ------------------------------------------------------------
# CSF Remote Feed Check
# ------------------------------------------------------------

echo "============================================================"
echo "CSF Remote Allow/Deny Feed Configuration"
echo "============================================================"

CSF_CONFIG="/etc/csf/csf.conf"

if [[ -f "$CSF_CONFIG" ]]; then

    GLOBAL_DENY=$(grep -E '^GLOBAL_DENY[[:space:]]*=' "$CSF_CONFIG" 2>/dev/null)
    GLOBAL_ALLOW=$(grep -E '^GLOBAL_ALLOW[[:space:]]*=' "$CSF_CONFIG" 2>/dev/null)

    echo "GLOBAL_DENY : ${GLOBAL_DENY:-Not configured}"
    echo "GLOBAL_ALLOW: ${GLOBAL_ALLOW:-Not configured}"

    if [[ -n "$GLOBAL_DENY" || -n "$GLOBAL_ALLOW" ]]; then
        warn "CSF GLOBAL_ALLOW/GLOBAL_DENY configuration detected. Review configured feeds."
    else
        pass "No GLOBAL_ALLOW/GLOBAL_DENY remote feed configuration detected."
    fi

else
    warn "/etc/csf/csf.conf not found."
fi

echo

# ------------------------------------------------------------
# Service Status
# ------------------------------------------------------------

echo "============================================================"
echo "CSF / LFD Service Status"
echo "============================================================"

if systemctl is-active --quiet csf 2>/dev/null; then
    pass "CSF service is active."
else
    warn "CSF service is not active."
fi

if systemctl is-active --quiet lfd 2>/dev/null; then
    pass "LFD service is active."
else
    warn "LFD service is not active."
fi

echo

# ------------------------------------------------------------
# Summary
# ------------------------------------------------------------

echo "============================================================"
echo "AUDIT SUMMARY"
echo "============================================================"

echo "PASS : $PASS"
echo "WARN : $WARN"
echo "FAIL : $FAIL"

echo "============================================================"

if [[ "$FAIL" -gt 0 ]]; then
    red "RESULT: ACTION REQUIRED"
    exit 2
elif [[ "$WARN" -gt 0 ]]; then
    yellow "RESULT: REVIEW REQUIRED"
    exit 1
else
    green "RESULT: ALL CHECKS PASSED"
    exit 0
fi
