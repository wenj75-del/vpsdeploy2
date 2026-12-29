#!/bin/bash
set -x
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq strongswan >/dev/null 2>&1
cat > /etc/ipsec.conf <<'EOF'
config setup
conn ikev2-vpn
    auto=start
    keyexchange=ikev2
    ike=aes256gcm16-sha256-ecp256!
    esp=aes256gcm16-ecp256!
    left=%any
    leftid=192.129.134.236
    leftsubnet=0.0.0.0/0
    right=%any
    rightsourceip=10.9.0.0/24
    rightdns=1.1.1.1
    auth=psk
    eap=yes
    eap-server=mschapv2
    dpd=1
    rekey=yes
    ikelifetime=8h
    lifetime=1h
EOF
cat > /etc/ipsec.secrets <<'EOF'
192.129.134.236 %any : PSK "VpsPsk456"
vpnuser EAP-MSCHAPV2 "VpnPass123"
EOF
sysctl -w net.ipv4.ip_forward=1 >/dev/null
sysctl -w net.ipv4.conf.all.src_valid_mark=1 >/dev/null
iptables -t nat -A POSTROUTING -s 10.9.0.0/24 -o eth0 -j MASQUERADE
systemctl restart strongswan 2>/dev/null || systemctl restart ipsec 2>/dev/null || ip up
mkdir -p /usr/local/etc/xray /etc/ssl/private
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout /etc/ssl/private/xray.key -out /etc/ssl/certs/xray.crt -subj "/CN=localhost" 2>/dev/null
cat > /usr/local/etc/xray/config.json <<'EOF'
{
  "inbounds": [
    {
      "listen": "0.0.0.0",
      "port": 5900,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "a718c6c6-5e58-4dd3-a295-d2d946dbfdf6"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "security": "tls",
        "tlsSettings": {"certificates": [{"certificateFile": "/etc/ssl/certs/xray.crt", "keyFile": "/etc/ssl/private/xray.key"}]},
        "wsSettings": {"path": "/20945d94"}
      }
    }
  ],
  "outbounds": [{"protocol": "freedom"}]
}
EOF
if [ ! -f /usr/bin/xray ]; then
  curl -sL https://github.com/xtls/xray-core/releases/download/v1.8.4/xray-linux-64.zip -o /tmp/xray.zip
  python3 -m zipfile -e /tmp/xray.zip /tmp/xraydir 2>/dev/null || unzip -o /tmp/xray.zip -d /tmp/xraydir
  mv /tmp/xraydir/xray /usr/bin/xray; chmod +x /usr/bin/xray
fi
iptables -t nat -A PREROUTING -p tcp --dport 22 -j REDIRECT --to-port 5900
nohup /usr/bin/xray -config /usr/local/etc/xray/config.json >/var/log/xray.log 2>&1 &
sleep 2
ss -tlnp | grep -E ':5900|:500|:4500'
ipsec status 2>/dev/null | head -8
echo DEPLOY_DONE
