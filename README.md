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
- certificate revocation list, checked at each connection: a revoked client is
  refused immediately, without restarting the server;
- split tunneling by default: only the networks listed in `OVPN_ROUTES` go
  through the tunnel;
- optional full tunnel (`OVPN_REDIRECT_GATEWAY`): all the traffic of the clients
  goes through the VPN, with IPv6 and DNS leak protection;
- optional restriction of the destinations reachable by the clients (`OVPN_ALLOW`);
- status file and list of the clients for monitoring (see
  [openvpn2mqtt](https://github.com/pganansia/openvpn2mqtt)).

## Environment Variables

    OVPN_REMOTE (Default '' -> required to create client profiles: public name or IP of the server)
    OVPN_PROTO (Default 'tcp' -> 'tcp' or 'udp')
    OVPN_PORT (Default '1194')
    OVPN_SUBNET (Default '10.8.0.0/24' -> addresses given to the clients)
    OVPN_ROUTES (Default '' -> networks reachable through the tunnel, for instance '192.168.0.0/24')
    OVPN_DNS (Default '' -> DNS server pushed to the clients)
    OVPN_REDIRECT_GATEWAY (Default 'false' -> 'true': full tunnel, all the traffic of the clients goes through the VPN)
    OVPN_BLOCK_IPV6 (Default 'true' -> with the full tunnel, block the IPv6 of the clients so that it does not bypass the VPN)
    OVPN_REGENERATE (Default 'false' -> 'true': recreate server.conf from the variables at each start)
    OVPN_ALLOW (Default '' -> all destinations allowed; for instance '192.168.0.25,192.168.0.40')
    OVPN_CA_NAME (Default 'OpenVPN CA' -> name of the certificate authority)
    EASYRSA_CRL_DAYS (Default '3650' -> validity of the certificate revocation list, in days)
    TZ (Default 'Europe/Paris')

Boolean variables accept `true`/`false`, `yes`/`no` or `1`/`0`.

### Configuration file

`OVPN_PROTO`, `OVPN_PORT`, `OVPN_SUBNET`, `OVPN_ROUTES`, `OVPN_DNS`,
`OVPN_REDIRECT_GATEWAY` and `OVPN_BLOCK_IPV6` are used to create `server.conf`.
Two ways of working:

- **default** (`OVPN_REGENERATE=false`): the file is created on the first start
  and never overwritten afterwards. Edit it directly
  (`docker exec -it openvpn vim /etc/openvpn/server.conf`) then restart the
  container. To apply a change of the variables, delete `server.conf` and
  recreate the container (`docker compose up -d`);
- **variables only** (`OVPN_REGENERATE=true`): the file is recreated at each
  start, the previous version being saved to `server.conf.bak`. Manual edits are
  lost: change the variables instead, then recreate the container.

`OVPN_REMOTE`, `OVPN_PROTO` and `OVPN_PORT` are also written in the client
profiles: after changing them, generate the profiles again (see below).

### Split tunneling or full tunnel

| | Split tunneling (default) | Full tunnel (`OVPN_REDIRECT_GATEWAY=true`) |
|---|---|---|
| Through the VPN | networks of `OVPN_ROUTES` | all the traffic |
| Internet | directly from the client | through the server (public IP of the server) |
| DNS (`OVPN_DNS`) | pushed | pushed, and `block-outside-dns` for Windows clients |
| IPv6 | untouched | blocked if `OVPN_BLOCK_IPV6=true` (default) |

In full tunnel mode:

- set `OVPN_DNS`: otherwise the clients keep the DNS server of their local network;
- the server is IPv4 only. With `OVPN_BLOCK_IPV6=true`, the IPv6 traffic of the
  clients is sent into the tunnel and refused there, so that it cannot bypass
  the VPN (method of the OpenVPN manual: a private IPv6 address,
  `fd8f:6b1c:2d7e::2/64`, is given to the client only to install the routes).
  A client whose IPv6 is disabled may refuse the connection: set
  `OVPN_BLOCK_IPV6=false` in that case;
- non-Windows clients log `Options error: ... block-outside-dns`: this option
  only exists on Windows, the line is harmless and the connection goes on;
- `OVPN_ALLOW`, if set, also applies to Internet: only the listed destinations
  remain reachable;
- the speed is limited by the upload of the server's Internet connection; UDP
  (`OVPN_PROTO=udp`) behaves much better than TCP on lossy networks.

The full tunnel can also be used by a single client, with split tunneling for
the others: add `redirect-gateway def1 bypass-dhcp` to the profile of this client
only, after the `remote` line.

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
    docker exec openvpn ovpn-client export              # write status/clients.list

The profile `clients/<name>.ovpn` contains everything the client needs,
including its private key: transfer it securely and delete it once imported
(`ovpn-client show` can generate it again).

Export a profile without `-t`, which would add Windows line endings:

    docker exec openvpn ovpn-client show phone > phone.ovpn

`ovpn-client show` displays the existing file if there is one. To generate the
profiles again (after a change of `OVPN_REMOTE`, `OVPN_PROTO` or `OVPN_PORT`),
delete them first:

    docker exec openvpn sh -c 'rm -f /etc/openvpn/clients/*.ovpn'

A revoked client is refused at its next connection. If it is connected at that
moment, restart the container to disconnect it.

`ovpn-client list` shows the state (`valid`, `revoked` or `expired`, computed
from the expiration date) and the expiration date of each certificate. When a
name has been created again after a revocation, the most recent valid
certificate is shown.

`status/clients.list` contains the same information, one tab-separated line
per client (name, state, expiration date in UTC). It contains no secret and is
readable by any user, for monitoring tools such as openvpn2mqtt, which removes
the revoked clients from Home Assistant. It is written when the container
starts, after `ovpn-client add` and `ovpn-client revoke`, and on demand with
`ovpn-client export`.

## Network

The clients reach the networks of `OVPN_ROUTES` through NAT: for the machines
of these networks, connections come from the docker host. Broadcast and
multicast discovery (mDNS, SSDP) does not go through the tunnel.

## Files in the volume

    server.conf        server configuration (no secret)
    server.conf.bak    previous configuration (OVPN_REGENERATE=true)
    pki/               certificate authority and keys: KEEP PRIVATE
    tc.key             tls-crypt key: KEEP PRIVATE
    clients/           client profiles: KEEP PRIVATE
    status/            status file and list of the clients (clients.list), read by openvpn2mqtt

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
      - OVPN_REDIRECT_GATEWAY=false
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
