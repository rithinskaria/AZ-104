#!/bin/sh
set -eu
umask 022
export DEBIAN_FRONTEND=noninteractive

installed=no
for attempt in 1 2 3; do
  if apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update &&
     apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=300 install -y --no-upgrade nginx curl jq; then
    installed=yes
    break
  fi
  echo "Package installation failed (attempt $attempt/3)." >&2
  if [ "$attempt" -lt 3 ]; then sleep 10; fi
done
if [ "$installed" != yes ]; then
  echo 'ERROR: could not install nginx and the web diagnostics tools.' >&2
  exit 1
fi

mkdir -p /var/www/html
printf '%s' '__PAGE_B64__' | base64 --decode > /var/www/html/index.html
# Preserve the demo data when preparing the same VM again.
if [ ! -e /var/www/html/demo-message.txt ]; then
  printf 'Version 1 - Welcome back, learners!\n' > /var/www/html/demo-message.txt
fi
chmod 644 /var/www/html/index.html /var/www/html/demo-message.txt

cat > /etc/nginx/sites-available/default <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /var/www/html;
    index index.html;
    add_header Cache-Control "no-store" always;
    location / {
        try_files $uri $uri/ =404;
    }
}
NGINX

cat > /usr/local/sbin/az104-recovery-metadata <<'SCRIPT'
#!/bin/sh
set -eu
umask 022
temporary=$(mktemp /var/www/html/instance.json.XXXXXX)
trap 'rm -f "$temporary"' EXIT
metadata=$(curl --fail --silent --show-error --noproxy '*' --retry 5 --retry-delay 2 \
  --connect-timeout 3 --max-time 15 -H Metadata:true \
  'http://169.254.169.254/metadata/instance?api-version=2021-02-01')
printf '%s' "$metadata" | jq -e '{
  vmName: .compute.name,
  region: .compute.location,
  privateIp: .network.interface[0].ipv4.ipAddress[0].privateIpAddress
} | if all(.[]; type == "string" and length > 0) then . else error("Incomplete instance metadata") end' > "$temporary"
chmod 644 "$temporary"
mv -f "$temporary" /var/www/html/instance.json
SCRIPT
chmod 750 /usr/local/sbin/az104-recovery-metadata

cat > /etc/systemd/system/az104-recovery-metadata.service <<'UNIT'
[Unit]
Description=Refresh AZ-104 recovery VM identity from Azure metadata on boot
Wants=network-online.target
After=network-online.target
Before=nginx.service

[Service]
Type=oneshot
ExecStartPre=/usr/bin/rm -f /var/www/html/instance.json
ExecStart=/usr/local/sbin/az104-recovery-metadata
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable az104-recovery-metadata.service
systemctl restart az104-recovery-metadata.service
nginx -t
systemctl enable nginx
systemctl restart nginx
curl --fail --silent --show-error http://127.0.0.1/ | grep -q 'AZ-104 Recovery Lab'
curl --fail --silent --show-error http://127.0.0.1/demo-message.txt
curl --fail --silent --show-error http://127.0.0.1/instance.json | jq -e '.region and .vmName and .privateIp'
printf 'AZ104_KERNEL:%s\n' "$(uname -r)"
printf 'AZ104_RECOVERY_WEB_READY\n'
