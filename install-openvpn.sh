#!/bin/bash

# Warna
GREEN="\033[0;32m"
NC="\033[0m"

echo -e "${GREEN}=== INSTALL OPENVPN SERVER ===${NC}"

# Update
apt update -y && apt upgrade -y

# Install paket
apt install openvpn easy-rsa ufw -y

# Setup Easy-RSA
make-cadir ~/openvpn-ca
cd ~/openvpn-ca

# Init PKI
./easyrsa init-pki

# Build CA
echo -ne "\n" | ./easyrsa build-ca nopass

# Generate server cert
./easyrsa gen-req server nopass
echo "yes" | ./easyrsa sign-req server server

# Generate client cert
CLIENT="client1"
./easyrsa gen-req $CLIENT nopass
echo "yes" | ./easyrsa sign-req client $CLIENT

# DH & TLS key
./easyrsa gen-dh
openvpn --genkey --secret ta.key

# Copy file
cp pki/ca.crt /etc/openvpn/
cp pki/private/server.key /etc/openvpn/
cp pki/issued/server.crt /etc/openvpn/
cp pki/dh.pem /etc/openvpn/
cp ta.key /etc/openvpn/

# Config server
cat > /etc/openvpn/server.conf <<EOF
port 1194
proto udp
dev tun

ca ca.crt
cert server.crt
key server.key
dh dh.pem

auth SHA256
tls-auth ta.key 0

topology subnet
server 10.8.0.0 255.255.255.0

push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 8.8.8.8"

keepalive 10 120
cipher AES-256-CBC

user nobody
group nogroup

persist-key
persist-tun

status openvpn-status.log
verb 3
EOF

# Enable IP Forward
sed -i 's/#net.ipv4.ip_forward=1/net.ipv4.ip_forward=1/' /etc/sysctl.conf
sysctl -p

# Detect interface
INTERFACE=$(ip route | grep default | awk '{print $5}')

# Setup NAT
cat > /etc/ufw/before.rules <<EOF
*nat
:POSTROUTING ACCEPT [0:0]
-A POSTROUTING -s 10.8.0.0/24 -o $INTERFACE -j MASQUERADE
COMMIT
EOF

# UFW config
ufw allow 1194/udp
ufw allow OpenSSH
ufw --force enable

# Start OpenVPN
systemctl start openvpn@server
systemctl enable openvpn@server

# Buat file client.ovpn
SERVER_IP=$(curl -s ifconfig.me)

cat > ~/$CLIENT.ovpn <<EOF
client
dev tun
proto udp
remote $SERVER_IP 1194

resolv-retry infinite
nobind

persist-key
persist-tun

remote-cert-tls server
cipher AES-256-CBC
auth SHA256

key-direction 1

<ca>
$(cat pki/ca.crt)
</ca>

<cert>
$(cat pki/issued/$CLIENT.crt)
</cert>

<key>
$(cat pki/private/$CLIENT.key)
</key>

<tls-auth>
$(cat ta.key)
</tls-auth>
EOF

echo -e "${GREEN}=== SELESAI ===${NC}"
echo "File client ada di: ~/$CLIENT.ovpn"