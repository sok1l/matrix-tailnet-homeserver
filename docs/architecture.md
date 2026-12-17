# Architecture

```mermaid
flowchart LR
    subgraph Devices["My devices (tailnet members)"]
        P["Android work profile:<br/>Tailscale + Element"]
        L["Laptop: Element desktop"]
    end
    subgraph Host["Server"]
        N["nginx<br/>:80 → redirect<br/>:443 / :8448 TLS"]
        S["Synapse<br/>127.0.0.1:8009"]
        DB[("PostgreSQL<br/>postgresql@18-main")]
        M[/"media store<br/>/var/lib/matrix-synapse/media"/]
    end
    P -- WireGuard --> N
    L -- WireGuard --> N
    N -- "/_matrix, /_synapse/client" --> S
    S --> DB
    S --> M
```

## Request path

1. Element connects to `https://<machine>.<tailnet>.ts.net`. MagicDNS resolves the name
   to the server's Tailscale address, so traffic only travels inside the WireGuard tunnel.
2. nginx terminates TLS with the certificate from `tailscale cert`, a real Let's Encrypt
   certificate for the MagicDNS name. Element trusts it without any manual setup.
3. nginx forwards only `/_matrix` and `/_synapse/client` to Synapse on localhost.
   `/_synapse/admin` is never proxied.
4. Synapse stores rooms, users and events in PostgreSQL, and uploads in the media store.

## Trust boundaries

| Boundary | Protected by |
| --- | --- |
| Internet → server | No open ports on the router; the server is reachable only inside the tailnet |
| Tailnet → nginx | TLS, plus Tailscale ACLs if more people join the tailnet |
| nginx → Synapse | Synapse listens on 127.0.0.1 only |
| Synapse → PostgreSQL | Local connection, dedicated database user |
| Accounts | Registration disabled; users created on the server |

## Design decisions

- **No containers.** Synapse, PostgreSQL and nginx run as distro packages under systemd.
  Upgrades come from apt, logs go to journald, and there is one less layer to debug.
- **PostgreSQL, not SQLite.** SQLite is fine for testing but slows down badly with large
  rooms or federation; migrating later is harder than starting on PostgreSQL.
- **Separate listener port (8009).** 8008 was already used on this host.
- **One VPN per Android profile.** Android allows a single active VPN. Instead of forking
  Element X to switch VPNs on the fly (attempted; the build toolchain was incompatible),
  a work profile gives Tailscale its own slot.

## What this is not

- Not publicly federated. Port 8448 is kept only for federating with other tailnet servers.
- Not highly available: one machine, local backups.
