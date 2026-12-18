#!/usr/bin/env bash
# cPanel Server Optimization & Health Audit
# Read-only audit: does not modify configuration, restart services, or kill processes.
# Run as root: bash cpanel_optimization_audit.sh
# Optional report path: bash cpanel_optimization_audit.sh /root/audit-report.txt

set -u
export LC_ALL=C
REPORT="${1:-/root/cpanel-optimization-audit-$(date +%F_%H%M%S).txt}"
HOST="$(hostname -f 2>/dev/null || hostname)"
START="$(date '+%F %T %Z')"

mkdir -p "$(dirname "$REPORT")" 2>/dev/null || true
exec > >(tee "$REPORT") 2>&1

section() { printf '\\n\\n================================================================\\n%s\\n================================================================\\n' "$1"; }
run() {
    printf '\\n$'
    printf ' %q' "$@"
    printf '\\n'
    "$@" 2>&1 || echo "[Command returned non-zero: $*]"
}
have() { command -v "$1" >/dev/null 2>&1; }
file_tail() {
    local f="$1" n="${2:-200}"
    if [[ -f "$f" ]]; then
        echo "--- $f (last $n lines) ---"
        tail -n "$n" "$f" 2>&1
    fi
}
grep_tail() {
    local f="$1" pattern="$2" n="${3:-3000}"
    if [[ -f "$f" ]]; then
        echo "--- Matches in $f (last $n lines scanned) ---"
        tail -n "$n" "$f" 2>/dev/null | grep -Ei "$pattern" | tail -n 150 || echo "No matching errors found in scanned lines."
    fi
}

section "1. AUDIT INFORMATION"
echo "Host: $HOST"
echo "Started: $START"
echo "Report: $REPORT"
echo "User: $(id)"
if [[ $EUID -ne 0 ]]; then
    echo "WARNING: Run as root for complete results."
fi
run date
run uname -a
run cat /etc/os-release
run uptime
run who -b

section "2. CPU, LOAD AND MEMORY"
run nproc
run lscpu
run free -h
run vmstat 1 5
run cat /proc/loadavg
run ps -eo pid,ppid,user,%cpu,%mem,rss,etime,stat,comm --sort=-%cpu
run ps -eo pid,ppid,user,%cpu,%mem,rss,etime,stat,comm --sort=-%mem
if have mpstat; then run mpstat -P ALL 1 3; fi
if have sar; then run sar -q 1 3; run sar -r 1 3; fi

section "3. DISK SPACE, INODES AND FILESYSTEM"
run df -hT
run df -ih
run lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT,MODEL
run findmnt
if have iostat; then run iostat -xz 1 3; else echo "iostat not installed (sysstat package)."; fi
if have smartctl; then
    echo "--- SMART device summary (where supported) ---"
    for d in /dev/sd[a-z] /dev/nvme[0-9]n[0-9]; do
        [[ -b "$d" ]] && smartctl -H "$d" 2>&1 | tail -n 8
    done
fi
echo "--- Filesystem usage above 80% ---"
df -Pkh | awk 'NR==1 || (NF>=6 && $5+0>=80)'
echo "--- Inode usage above 80% ---"
df -Pih | awk 'NR==1 || (NF>=6 && $5+0>=80)'

section "4. NETWORK AND CONNECTIONS"
run ip -brief address
run ip route
if have ss; then
    run ss -s
    run ss -lntup
    echo "--- TCP connection states ---"
    ss -ant 2>/dev/null | awk 'NR>1 {print $1}' | sort | uniq -c | sort -nr
    echo "--- Top remote IPs by established connections ---"
    ss -Hnt state established 2>/dev/null | awk '{print $5}' | sed 's/:[0-9]*$//' | sort | uniq -c | sort -nr | head -30
fi
if have ethtool; then
    for i in $(ip -o link show | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -v '^lo$'); do
        echo "--- Interface $i ---"
        ethtool "$i" 2>/dev/null | grep -E 'Speed:|Duplex:|Link detected:'
    done
fi

section "5. SERVICE STATUS"
SERVICES=(httpd apache2 mariadb mysql mysqld exim cpsrvd cpanel dovecot named pdns pure-ftpd proftpd lfd chronyd crond)
for s in "${SERVICES[@]}"; do
    if have systemctl; then
        systemctl is-active "$s" >/dev/null 2>&1 && state=active || state=inactive-or-not-found
        printf '%-15s %s\\n' "$s" "$state"
    fi
done
if have whmapi1; then
    run whmapi1 listaccts
fi
if have /usr/local/cpanel/scripts/restartsrv_httpd; then
    echo "cPanel Apache restart script exists (not executed)."
fi

section "6. APACHE CONFIGURATION AND PERFORMANCE"
if have apachectl; then run apachectl -t; run apachectl -V; run apachectl -M; run apachectl -S; fi
if have httpd; then run httpd -t -D DUMP_RUN_CFG; fi
for f in /usr/local/apache/conf/httpd.conf /etc/apache2/apache2.conf /etc/httpd/conf/httpd.conf; do
    if [[ -f "$f" ]]; then
        echo "--- Important Apache directives in $f ---"
        grep -Ein '^(ServerLimit|MaxRequestWorkers|MaxClients|ThreadsPerChild|ThreadLimit|StartServers|MinSpareServers|MaxSpareServers|MaxConnectionsPerChild|KeepAlive|KeepAliveTimeout|MaxKeepAliveRequests|Timeout|ProxyTimeout|LogLevel|ServerTokens|ServerSignature)' "$f" | head -100
    fi
done
for f in /usr/local/apache/logs/error_log /var/log/apache2/error.log /var/log/httpd/error_log; do
    file_tail "$f" 100
    grep_tail "$f" 'AH[0-9]+|segfault|server reached MaxRequestWorkers|MaxRequestWorkers|scoreboard|proxy_fcgi|timeout|timed out|resource temporarily unavailable|cannot allocate memory|no space left|too many open files|503|502' 5000
done
if [[ -d /usr/local/apache/logs ]]; then
    echo "--- Apache log sizes ---"
    du -sh /usr/local/apache/logs 2>/dev/null
    find /usr/local/apache/logs -maxdepth 1 -type f -printf '%s %p\\n' 2>/dev/null | sort -nr | head -20
fi
if have apachectl; then
    echo "--- Apache status endpoint check (localhost only) ---"
    if have curl; then curl -sk --max-time 5 http://127.0.0.1/whm-server-status?auto 2>&1 | head -40; fi
fi

section "7. PHP VERSIONS, PHP-FPM AND PHP ERRORS"
if have whmapi1; then
    run whmapi1 php_get_vhost_versions
    run whmapi1 php_get_installed_versions
fi
if have /usr/local/cpanel/bin/rebuild_phpconf; then
    run /usr/local/cpanel/bin/rebuild_phpconf --current
fi
echo "--- PHP binaries ---"
for p in /usr/bin/php /usr/local/bin/php /opt/cpanel/ea-php*/root/usr/bin/php; do
    [[ -x "$p" ]] && "$p" -v 2>&1 | head -2
done
echo "--- PHP-FPM services ---"
if have systemctl; then systemctl list-units --all --type=service 2>/dev/null | grep -Ei 'php.*fpm|ea-php.*php-fpm' | head -100; fi
echo "--- PHP-FPM configuration directives ---"
find /opt/cpanel /usr/local/etc -type f \\( -iname 'php-fpm.conf' -o -iname '*.conf' \\) 2>/dev/null \
    | grep -Ei 'php-fpm|php[0-9].*pool' | head -100 | while read -r f; do
        grep -HnE '^\\s*(pm\\s*=|pm\\.max_children|pm\\.start_servers|pm\\.min_spare_servers|pm\\.max_spare_servers|pm\\.max_requests|request_terminate_timeout|listen\\s*=|slowlog\\s*=|request_slowlog_timeout)' "$f" 2>/dev/null
    done
for d in /opt/cpanel/ea-php*/root/usr/var/log/php-fpm /usr/local/cpanel/logs/php-fpm /var/log/php-fpm; do
    [[ -d "$d" ]] || continue
    find "$d" -maxdepth 2 -type f 2>/dev/null | head -30 | while read -r f; do
        grep_tail "$f" 'WARNING|ERROR|NOTICE|server reached pm.max_children|child .* exited|slow request|pool .* seems busy|seems busy|out of memory|segfault|failed' 3000
    done
done
echo "--- PHP configuration values (CLI default only; per-domain PHP may differ) ---"
if have php; then php -i 2>/dev/null | grep -Ei '^(memory_limit|max_execution_time|max_input_time|post_max_size|upload_max_filesize|opcache.enable|opcache.memory_consumption|opcache.max_accelerated_files|date.timezone) =>' | head -50; fi

section "8. MYSQL / MARIADB STATUS AND ERRORS"
if have mysql; then
    run timeout 8 mysql --connect-timeout=5 -NBe "SELECT VERSION(); SHOW GLOBAL STATUS WHERE Variable_name IN ('Threads_connected','Max_used_connections','Connections','Aborted_connects','Slow_queries','Uptime','Questions','Created_tmp_disk_tables','Created_tmp_tables','Open_tables','Opened_tables','Innodb_buffer_pool_reads','Innodb_buffer_pool_read_requests');"
    run timeout 8 mysql --connect-timeout=5 -NBe "SHOW VARIABLES WHERE Variable_name IN ('max_connections','wait_timeout','interactive_timeout','innodb_buffer_pool_size','innodb_log_file_size','tmp_table_size','max_heap_table_size','table_open_cache','slow_query_log','long_query_time','log_error');"
    run timeout 8 mysql --connect-timeout=5 -e "SHOW FULL PROCESSLIST;"
else
    echo "mysql client not found."
fi
for f in /var/lib/mysql/*.err /var/log/mysqld.log /var/log/mysql/error.log /var/log/mariadb/mariadb.log; do
    [[ -f "$f" ]] && { file_tail "$f" 100; grep_tail "$f" 'ERROR|Warning|InnoDB|crash|corrupt|too many connections|aborted connection|out of memory|deadlock|temporary table' 5000; }
done
echo "--- MySQL slow query log locations (if configured) ---"
if have mysql; then timeout 8 mysql --connect-timeout=5 -NBe "SHOW VARIABLES LIKE 'slow_query_log_file'; SHOW VARIABLES LIKE 'slow_query_log';" 2>&1; fi

section "9. CLOUDLINUX / LVE RESOURCE LIMITS (IF INSTALLED)"
if have lvectl; then run lvectl list; fi
if have lveinfo; then run lveinfo --period=1d --display-username --by-fault any --limit=50; fi
if have lvetop; then echo "lvetop is interactive; not launched by this audit."; fi
if have cagefsctl; then run cagefsctl --sanity-check; fi
if have dbctl; then run dbctl list; fi

section "10. KERNEL, OOM, HARDWARE AND SYSTEM ERRORS"
if have journalctl; then
    run journalctl -p err..alert -n 250 --no-pager
    echo "--- Kernel warnings/errors from last 7 days ---"
    journalctl -k --since "7 days ago" --no-pager 2>/dev/null | grep -Ei 'oom|out of memory|killed process|I/O error|blk_update_request|nvme.*error|reset|segfault|hung task|call trace|EXT4-fs error|XFS.*error|read-only' | tail -200
fi
if have dmesg; then run dmesg -T; fi
if have last; then run last -x | head -40; fi

section "11. CPANEL / WHM LOG ERRORS"
for f in /usr/local/cpanel/logs/error_log /usr/local/cpanel/logs/access_log /usr/local/cpanel/logs/tailwatchd_log \
         /usr/local/cpanel/logs/queueprocd.log /var/cpanel/updatelogs/last; do
    [[ -f "$f" ]] && { file_tail "$f" 80; grep_tail "$f" 'error|failed|fatal|warning|timeout|cannot|denied|exception' 3000; }
done
if have /usr/local/cpanel/scripts/check_cpanel_rpms; then
    echo "cPanel RPM verification script available (not run; it may repair packages)."
fi

section "12. MAIL QUEUE AND MAIL SERVICE"
if have exim; then
    run exim -bpc
    run exim -bp
    run exim -bP | grep -Ei 'queue|timeout|smtp_accept_max|remote_max_parallel|log_file_path' | head -80
fi
for f in /var/log/exim_mainlog /var/log/exim_paniclog /var/log/exim_rejectlog; do
    [[ -f "$f" ]] && grep_tail "$f" 'temporarily rejected|retry time not reached|defer|failed|error|timeout|frozen' 3000
done

section "13. FILE DESCRIPTORS, LIMITS AND PROCESS COUNTS"
run cat /proc/sys/fs/file-nr
run cat /proc/sys/fs/file-max
run ulimit -a
echo "Process count: $(ps -e --no-headers | wc -l)"
echo "Processes in D state: $(ps -eo stat= | grep -c '^D' || true)"
echo "Zombie processes: $(ps -eo stat= | grep -c 'Z' || true)"
echo "--- Top processes by open file descriptors (if lsof installed) ---"
if have lsof; then lsof -n 2>/dev/null | awk 'NR>1 {c[$2]++} END {for (p in c) print c[p],p}' | sort -nr | head -20; fi

section "14. CRON, BACKUP AND SCHEDULED JOB SNAPSHOT"
run systemctl status crond --no-pager
echo "--- Root crontab ---"
crontab -l 2>&1 || true
echo "--- cPanel backup configuration ---"
if [[ -f /var/cpanel/backups/config ]]; then grep -Ev '^\\s*(#|$)' /var/cpanel/backups/config | head -100; fi
echo "--- Recent cron errors ---"
for f in /var/log/cron /var/log/messages; do
    [[ -f "$f" ]] && grep_tail "$f" 'CRON.*(error|failed)|crond.*(error|failed)|No space left|oom-killer' 3000
done

section "15. BASIC OPTIMIZATION FLAGS (REVIEW REQUIRED)"
echo "These are indicators only, not automatic tuning recommendations."
echo "Load average: $(awk '{print $1, $2, $3}' /proc/loadavg)"
echo "CPU cores: $(nproc 2>/dev/null || echo unknown)"
echo "Memory:"
free -h
echo "Disk:"
df -hP
echo "Apache worker-limit errors:"
for f in /usr/local/apache/logs/error_log /var/log/httpd/error_log; do
    [[ -f "$f" ]] && grep -Ei 'reached MaxRequestWorkers|server reached MaxClients|scoreboard is full' "$f" | tail -30
done
echo "PHP-FPM max_children errors:"
find /opt/cpanel/ea-php* /usr/local/cpanel/logs/php-fpm -type f 2>/dev/null \
    | xargs -r grep -HiE 'pm.max_children|seems busy' 2>/dev/null | tail -50
echo "OOM events:"
if have journalctl; then journalctl -k --since "7 days ago" --no-pager 2>/dev/null | grep -Ei 'out of memory|killed process' | tail -30; fi

section "16. AUDIT COMPLETED"
echo "Host: $HOST"
echo "Started: $START"
echo "Finished: $(date '+%F %T %Z')"
echo "Report saved to: $REPORT"
echo "NOTE: Review findings before changing Apache/PHP-FPM/MySQL settings. Establish a baseline and correlate errors with traffic and monitoring graphs."
