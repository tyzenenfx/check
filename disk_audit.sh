
#!/bin/bash

# =====================================================
# LINUX SERVER DISK USAGE AUDIT
# Top 30 Directories and Files
# Interactive Y/N Confirmation
# Read-only audit
# =====================================================

export LC_ALL=C

run_check() {
    local title="$1"
    shift

    echo
    echo "===================================================="
    echo "$title"
    echo "===================================================="

    read -r -p "Proceed with this check? (Y/N): " choice

    case "$choice" in
        [Yy]|[Yy][Ee][Ss])
            echo
            eval "$*"
            ;;
        *)
            echo "SKIPPED: $title"
            ;;
    esac
}

echo
echo "===================================================="
echo "         LINUX DISK USAGE AUDIT"
echo "         TOP 30 ANALYSIS"
echo "===================================================="
echo "Date       : $(date)"
echo "Hostname   : $(hostname)"
echo "User       : $(whoami)"
echo "===================================================="

# 1. Filesystem usage
run_check "1. OVERALL FILESYSTEM USAGE" \
"df -hT"

# 2. Top 30 directories under root
run_check "2. TOP 30 DIRECTORIES UNDER ROOT (/)" \
"du -xhm --max-depth=1 / 2>/dev/null | sort -nr | head -30"

# 3. Top 30 directories under /home
run_check "3. TOP 30 DIRECTORIES UNDER /HOME" \
"du -xhm --max-depth=1 /home 2>/dev/null | sort -nr | head -30"

# 4. Top 30 directories under /var
run_check "4. TOP 30 DIRECTORIES UNDER /VAR" \
"du -xhm --max-depth=1 /var 2>/dev/null | sort -nr | head -30"

# 5. Top 30 directories under /usr
run_check "5. TOP 30 DIRECTORIES UNDER /USR" \
"du -xhm --max-depth=1 /usr 2>/dev/null | sort -nr | head -30"

# 6. Top 30 directories under /backup
run_check "6. TOP 30 DIRECTORIES UNDER /BACKUP" \
"if [ -d /backup ]; then du -xhm --max-depth=1 /backup 2>/dev/null | sort -nr | head -30; else echo '/backup directory not found'; fi"

# 7. Top 30 largest files in root filesystem
run_check "7. TOP 30 LARGEST FILES IN ROOT FILESYSTEM" \
"find / -xdev -type f -printf '%s %p\n' 2>/dev/null | sort -nr | head -30 | awk '{printf \"%10.2f GB  %s\n\", \$1/1073741824, \$2}'"

# 8. Top 30 largest log files
run_check "8. TOP 30 LARGEST LOG FILES" \
"if [ -d /var/log ]; then find /var/log -type f -printf '%s %p\n' 2>/dev/null | sort -nr | head -30 | awk '{printf \"%10.2f MB  %s\n\", \$1/1048576, \$2}'; else echo '/var/log not found'; fi"

# 9. Top 30 directories under /tmp
run_check "9. TOP 30 DIRECTORIES UNDER /TMP" \
"du -xhm --max-depth=1 /tmp 2>/dev/null | sort -nr | head -30"

# 10. Top 30 directories under /opt
run_check "10. TOP 30 DIRECTORIES UNDER /OPT" \
"if [ -d /opt ]; then du -xhm --max-depth=1 /opt 2>/dev/null | sort -nr | head -30; else echo '/opt directory not found'; fi"

# 11. Top 30 directories under /root
run_check "11. TOP 30 DIRECTORIES UNDER /ROOT" \
"if [ -d /root ]; then du -xhm --max-depth=1 /root 2>/dev/null | sort -nr | head -30; else echo '/root directory not found'; fi"

# 12. Inode usage
run_check "12. INODE USAGE" \
"df -ih"

echo
echo "===================================================="
echo "          DISK USAGE AUDIT COMPLETED"
echo "===================================================="
echo "Finished at: $(date)"
echo "===================================================="
