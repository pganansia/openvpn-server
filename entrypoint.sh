#!/bin/bash
##################################################################
# Point d'entrée du conteneur : attend l'autorité de certification,
# crée la configuration si besoin, prépare le réseau puis lance
# le serveur OpenVPN.
##################################################################
set -e

OVPN_DIR=/etc/openvpn
OVPN_SUBNET="${OVPN_SUBNET:-10.8.0.0/24}"
# Destinations autorisées aux clients (vide = toutes), par exemple
# "192.168.0.25,192.168.0.40" ou "192.168.0.0/24"
OVPN_ALLOW="${OVPN_ALLOW:-}"
STATUS_DIR="${OVPN_DIR}/status"

##################################################################
# Premier démarrage : l'autorité de certification est créée à la
# main, avec une phrase de passe, par « ovpn-init »
##################################################################
if [[ ! -f "${OVPN_DIR}/pki/issued/server.crt" || ! -f "${OVPN_DIR}/tc.key" ]]; then
    echo "No certificate authority found in ${OVPN_DIR}/pki."
    echo "Create it with: docker exec -it $(hostname) ovpn-init"
    echo "Waiting..."
    until [[ -f "${OVPN_DIR}/pki/issued/server.crt" && -f "${OVPN_DIR}/tc.key" ]]; do
        sleep 5
    done
fi

##################################################################
# Le serveur tourne en « nobody » après le démarrage : il doit pouvoir
# atteindre crl.pem pour relire la liste de révocation à chaque
# connexion. easy-rsa crée pki en 700 : on le rend traversable (711),
# sans droit de lecture. Les clés privées restent dans pki/private (700).
##################################################################
chmod 711 "${OVPN_DIR}/pki"

/usr/local/bin/ovpn-genconf

##################################################################
# Fichier d'état créé à l'avance, lisible par openvpn2mqtt qui
# tourne sans aucun privilège
##################################################################
mkdir -p "${STATUS_DIR}"
touch "${STATUS_DIR}/openvpn-status.log"
chown nobody:nobody "${STATUS_DIR}" "${STATUS_DIR}/openvpn-status.log"
chmod 755 "${STATUS_DIR}"
chmod 644 "${STATUS_DIR}/openvpn-status.log"
# Liste publique des clients (valides, révoqués, expirés) pour openvpn2mqtt
/usr/local/bin/ovpn-client export > /dev/null

##################################################################
# Réseau : traduction d'adresses vers le réseau local, et filtrage
# facultatif des destinations autorisées
##################################################################
iptables -t nat -C POSTROUTING -s "${OVPN_SUBNET}" -o eth0 -j MASQUERADE 2>/dev/null \
    || iptables -t nat -A POSTROUTING -s "${OVPN_SUBNET}" -o eth0 -j MASQUERADE

iptables -N OVPN_FORWARD 2>/dev/null || iptables -F OVPN_FORWARD
iptables -C FORWARD -s "${OVPN_SUBNET}" -j OVPN_FORWARD 2>/dev/null \
    || iptables -A FORWARD -s "${OVPN_SUBNET}" -j OVPN_FORWARD
if [[ -n "${OVPN_ALLOW}" ]]; then
    for destination in ${OVPN_ALLOW//,/ }; do
        iptables -A OVPN_FORWARD -d "${destination}" -j ACCEPT
    done
    iptables -A OVPN_FORWARD -j DROP
    echo "Clients restricted to: ${OVPN_ALLOW}"
fi

echo "Starting OpenVPN"
exec openvpn --config "${OVPN_DIR}/server.conf"
