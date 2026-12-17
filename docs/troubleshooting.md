# Troubleshooting log

Real problems hit while building this server, newest first.
Each entry: the symptom, how it was diagnosed, the fix.

## Bot login fails with `M_UNKNOWN_TOKEN`

- **Symptom:** after rebuilding the database, a bot account got `401 M_UNKNOWN_TOKEN` on every request.
- **Diagnosis:** the client config had been updated, but `grep -r syt_ ~/.<app>/` found an old access token cached in a second credentials file.
- **Fix:** deleted the cached credentials file so the client did a fresh password login.
- **Lesson:** when a token "won't change", search for every place it is stored.

## Encryption broke after resetting a device's tokens

- **Symptom:** the bot could no longer decrypt messages; logs showed cross-signing bootstrap failing, then "one-time key already exists".
- **Diagnosis:** the server still held keys from the old device while the client generated new ones.
- **Fix:** rebuilt the database cleanly for this small test server. When recreating it, PostgreSQL rejected a hyphenated name (`matrix-synapse`) until it was quoted; the database is now simply `synapse`.

## Element disconnected a day after working

- **Symptom:** Element showed "Can't connect to homeserver".
- **Diagnosis:**
  1. `curl -vI https://<name>/_matrix/client/versions` returned **502**, so nginx was up but Synapse was not answering.
  2. `journalctl -u matrix-synapse` showed it had restarted **374 times**, each with `connection refused` on port 5432.
  3. `systemctl status postgresql` said `active (exited)`, which looked fine.
  4. That unit is only a wrapper. The real database runs as `postgresql@<version>-main`, which was stopped.
- **Fix:** `sudo systemctl enable --now postgresql@<version>-main`, then restart Synapse.
- **Lesson:** "active" on a wrapper unit says nothing about the service behind it. Check what is actually listening: `ss -tlnp | grep 5432`.

## Element: "homeserver's SSL certificate is not trusted"

- **Symptom:** a browser could open `/_matrix/client/versions`, but Element refused the server.
- **Diagnosis:** nginx was serving a certificate that did not match the MagicDNS name.
- **Fix:** issued a real certificate with `tailscale cert <name>` and pointed nginx at it. `nginx -t` also caught a mistyped directive (`ssl_proxy_certificate_key`).
- **Note:** `tailscale cert` writes the files to the current directory unless `--cert-file` / `--key-file` are given.

## `tailscale cert` returned a 500 error

- **Diagnosis:** HTTPS certificates were not enabled for the tailnet.
- **Fix:** admin console → DNS → enable MagicDNS and HTTPS Certificates.
- **Why not certbot:** Let's Encrypt cannot validate a made-up public domain, and the server is not on the internet.

## nginx would not start

`nginx -t` reported, at different times:

| Error | Cause | Fix |
| --- | --- | --- |
| `open() "/etc/nginx/sites-enabled/<site>" failed` | broken symlink to a deleted file | removed the symlink |
| `no "ssl_certificate" is defined for the "listen ... ssl"` | `listen 443 ssl` before a certificate existed | issued the certificate first |
| `duplicate listen options for 0.0.0.0:443` | two server blocks both marked `default_server` | removed the default site |
| `bind() to 0.0.0.0:80 failed (Address already in use)` (also 443, 8448) | an nginx started by hand with `sudo nginx` was still running beside the systemd one | found it with `ss -tulpn`, stopped the stray process, managed nginx only through `systemctl` |
| `cannot load certificate` | path in `ssl_certificate` pointed to where the cert was not | used the paths `tailscale cert` actually wrote |
| `the "listen ... http2" directive is deprecated` | old syntax | replaced with `http2 on;` |

## Tailscale apt repository rejected

- **Symptom:** `apt update` refused the Tailscale repository: the signing key used a SHA-1 binding signature, no longer accepted after 2026-02-01.
- **Fix:** installed the current `tailscale-archive-keyring` package and modernized the apt sources. Disabling signature checks (`trusted=yes`) was suggested online and deliberately not used.

## Synapse would not start after editing the config

- Two `listeners:` keys in `homeserver.yaml`: YAML keeps only the last one, so the intended listener silently vanished. Merged them into one.
- `ERROR: role "<user>" does not exist` when creating the database: the PostgreSQL user had not been created yet. Fixed with `createuser`.
- Most guides run `register_new_matrix_user` against `http://localhost:8008`; this server listens on 8009, so the command must use that port.
