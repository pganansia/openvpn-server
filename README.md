# openvpn-server

Minimal Alpine-based docker running an OpenVPN community server, with
easy-rsa to manage the certificate authority and the clients, and vim to edit
the configuration.

The image only contains the official Alpine packages and a few small scripts:
it is rebuilt and scanned for vulnerabilities by the CI workflow every week.

## Features

- certificate authority protected by a passphrase, one certificate per client;
- `tls-crypt`: the server does not answer any packet that is not signed with
  the shared key, which makes it invisible to port scanners;
- certificate revocation list, checked at each connection;
- split tunneling: only the networks listed in `OVPN_ROUTES` go through the tunnel;
- optional restriction of the destinations reachable by the clients (`OVPN_ALLOW`);
- status file for monitoring (see [openvpn2mqtt](https://github.com/pganansia/openvpn2mqtt)).

## Environment Variables

    OVPN_REMOTE (Default '' -> required to create client profiles: public name or IP of the server)
    OVPN_PROTO (Default 'tcp' -> 'tcp' or 'udp')
    OVPN_PORT (Default '1194')
    OVPN_SUBNET (Default '10.8.0.0/24' -> addresses given to the clients)
    OVPN_ROUTES (Default '' -> networks reachable through the tunnel, for instance '192.168.0.0/24')
    OVPN_DNS (Default '' -> DNS server pushed to the clients)
    OVPN_ALLOW (Default '' -> all destinations allowed; for instance '192.168.0.25,192.168.0.40')
    OVPN_CA_NAME (Default 'OpenVPN CA' -> name of the certificate authority)
    TZ (Default 'Europe/Paris')

`OVPN_PROTO`, `OVPN_PORT`, `OVPN_SUBNET`, `OVPN_ROUTES` and `OVPN_DNS` are only
used to create `server.conf` on the first start. The file is never overwritten
afterwards: edit it directly (`docker exec -it openvpn vim /etc/openvpn/server.conf`)
then restart the container.

## First start

1. Start the container: it waits for the certificate authority.
2. Create it (a passphrase is asked, keep it safe):

       docker exec -it openvpn ovpn-init

3. The server starts automatically a few seconds later.

## Managing clients

    docker exec -it openvpn ovpn-client add phone       # certificate and profile
    docker exec -it openvpn ovpn-client show phone      # display the .ovpn profile
    docker exec -it openvpn ovpn-client revoke phone    # revoke the certificate
    docker exec -it openvpn ovpn-client list            # list the clients

The profile `clients/<name>.ovpn` contains everything the client needs,
including its private key: transfer it securely and delete it once imported
(`ovpn-client show` can generate it again).

## Network

The clients reach the networks of `OVPN_ROUTES` through NAT: for the machines
of these networks, connections come from the docker host. Broadcast and
multicast discovery (mDNS, SSDP) does not go through the tunnel.

## Files in the volume

    server.conf        server configuration (no secret)
    pki/               certificate authority and keys: KEEP PRIVATE
    tc.key             tls-crypt key: KEEP PRIVATE
    clients/           client profiles: KEEP PRIVATE
    status/            status file, read by openvpn2mqtt

## Expiration dates

The server checks the certificate revocation list at each connection
(`crl-verify`): if the list expires, **every connection is refused**.
`ovpn-init` and `ovpn-client revoke` create it for 10 years
(`EASYRSA_CRL_DAYS`, default `3650`). Versions before this change used the
easy-rsa default of 180 days: renew the list once (the passphrase is asked):

    docker exec -it openvpn sh -c 'cd /etc/openvpn && EASYRSA_PKI=/etc/openvpn/pki EASYRSA_CRL_DAYS=3650 /usr/share/easy-rsa/easyrsa gen-crl && chmod 644 /etc/openvpn/pki/crl.pem'

No restart is needed. Check the dates with:

    docker exec openvpn openssl crl -in /etc/openvpn/pki/crl.pem -noout -nextupdate
    docker exec openvpn openssl x509 -in /etc/openvpn/pki/issued/server.crt -noout -enddate
    docker exec openvpn openssl x509 -in /etc/openvpn/pki/ca.crt -noout -enddate

The server certificate is valid for about 825 days and the certificate
authority for 10 years (easy-rsa defaults).

## Examples

#### docker-compose.yml

```
services:
  openvpn:
    image: pganansia/openvpn-server:latest
    container_name: openvpn
    hostname: openvpn
    cap_add:
      - NET_ADMIN
    devices:
      - /dev/net/tun:/dev/net/tun
    sysctls:
      - net.ipv4.ip_forward=1
    security_opt:
      - no-new-privileges:true
    ports:
      - "1194:1194/tcp"
    environment:
      - OVPN_REMOTE=vpn.example.org
      - OVPN_PROTO=tcp
      - OVPN_PORT=1194
      - OVPN_SUBNET=10.8.0.0/24
      - OVPN_ROUTES=192.168.0.0/24
      - OVPN_DNS=192.168.0.1
      - OVPN_CA_NAME=My VPN CA
    volumes:
      - <path config directory on host>:/etc/openvpn
    restart: unless-stopped
```

## Releasing a new version

1. Merge the changes into `main` (the `CI` workflow must succeed).
2. Create a GitHub release with a tag in the `vX.Y.Z` format (for instance `v1.0.0`).
3. The `Release` workflow builds the image for `linux/amd64`, `linux/arm64` and
   `linux/arm/v7`, pushes it to Docker Hub and GitHub Container Registry with
   the tags `X.Y.Z`, `X.Y` and `latest`, and signs it.
