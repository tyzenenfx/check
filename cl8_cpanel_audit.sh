#!/bin/bash
# Security audit for CloudLinux 8 + cPanel/WHM. Run as root.
# Changes no settings and installs nothing. Saves a report readable only by root.
[ "$(id -u)" -eq 0 ] || { echo "Run as root"; exit 1; }
umask 077
OUT="/root/security_audit_$(date +%F_%H%M).txt"
exec > >(tee "$OUT") 2>&1

sec(){ printf '\n===== %s =====\n' "$1"; }
have(){ command -v "$1" >/dev/null 2>&1; }

sec "Versions"
cat /etc/redhat-release; uname -r; uptime
/usr/local/cpanel/cpanel -V
grep -v '^#' /etc/cpupdate.conf

sec "Pending security updates"
dnf -q updateinfo list security 2>/dev/null | head -50
/usr/local/cpanel/scripts/check_cpanel_pkgs --list-only 2>&1 | tail -20

sec "KernelCare"
if have kcarectl; then kcarectl --info; kcarectl --patch-info | grep -i 'CVE-' | tail -30
else echo "KernelCare not installed: kernel fixes need dnf update + reboot"; fi

sec "CageFS / SELinux"
if have cagefsctl; then cagefsctl --cagefs-status; echo "Users with CageFS disabled:"; cagefsctl --list-disabled
else echo "CageFS not installed"; fi
getenforce

sec "Firewall, brute force, malware tools"
have csf && { csf -v; grep -E '^(TESTING|TCP_IN|LF_SSHD) ' /etc/csf/csf.conf; }
systemctl is-active firewalld lfd cphulkd imunify360 imunify-antivirus
have imunify360-agent && imunify360-agent version

sec "SSH settings"
sshd -T 2>/dev/null | grep -Ei '^(port|permitrootlogin|passwordauthentication|pubkeyauthentication|maxauthtries) '

sec "Listening ports"
ss -tulpn

sec "UID 0 accounts and login shells"
awk -F: '$3==0{print "UID0: "$1}' /etc/passwd
awk -F: '$7 ~ /(bash|sh)$/ {print $1" "$7}' /etc/passwd

sec "Root SSH keys (check you recognise every one)"
for f in /root/.ssh/authorized_keys*; do [ -f "$f" ] && { echo "$f"; ssh-keygen -lf "$f"; }; done

sec "WHM API tokens"
whmapi1 api_token_list

sec "Recent logins"
last -ai | head -20
grep 'Accepted' /var/log/secure | tail -20

sec "Cron jobs"
ls -la /etc/cron.d /var/spool/cron
grep -HvE '^\s*(#|$)' /var/spool/cron/* 2>/dev/null

sec "Processes running from temp directories"
ls -l /proc/[0-9]*/exe 2>/dev/null | grep -E '(/tmp/|/var/tmp/|/dev/shm/|deleted)'

sec "PHP files in temp directories"
find /tmp /var/tmp /dev/shm -type f -name '*.ph*' 2>/dev/null | head -30

sec "PHP files changed in web roots (7 days)"
find /home*/*/public_html -type f -name '*.ph*' -mtime -7 2>/dev/null | head -100

sec "Acronis plugin"
rpm -qa | grep -i acronis || echo "No Acronis package found by rpm"

echo; echo "Report saved to $OUT"
