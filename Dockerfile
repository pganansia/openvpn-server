# syntax=docker/dockerfile:1
FROM alpine:3.25.0

ENV TZ=Europe/Paris

# Les labels de version et de date sont ajoutés par docker/metadata-action
LABEL org.opencontainers.image.authors="Pierre Ganansia" \
      org.opencontainers.image.title="openvpn-server" \
      org.opencontainers.image.description="Minimal OpenVPN community server with easy-rsa" \
      org.opencontainers.image.url="https://github.com/pganansia/openvpn-server" \
      org.opencontainers.image.source="https://github.com/pganansia/openvpn-server" \
      org.opencontainers.image.licenses="Apache-2.0"

# Mise à jour des paquets de l'image de base : intègre les correctifs de
# sécurité publiés par Alpine depuis la création de l'étiquette alpine:3.24.x.
# vim permet de modifier la configuration directement dans le conteneur.
# hadolint ignore=DL3017,DL3018
RUN apk upgrade --no-cache \
    && apk add --no-cache bash easy-rsa iptables openssl openvpn tzdata vim

COPY --chmod=755 entrypoint.sh /entrypoint.sh
COPY --chmod=755 ovpn-genconf ovpn-init ovpn-client /usr/local/bin/

VOLUME ["/etc/openvpn"]
EXPOSE 1194/tcp 1194/udp

# Le conteneur est sain tant que le serveur OpenVPN tourne
HEALTHCHECK --interval=1m --timeout=10s CMD ["pgrep", "-x", "openvpn"]

ENTRYPOINT ["/entrypoint.sh"]
