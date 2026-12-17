# matrix-tailnet-homeserver

This is my private Matrix chat server. Only my own devices can reach it, through Tailscale.
It runs Synapse with PostgreSQL behind nginx, and it has a real HTTPS certificate,
but it has no public domain, no open ports on my router and no Docker.

I built it myself on my Kali laptop and later on my Debian PC. I broke it many times on the way,
so this README has every command I ran, in the right order, with an explanation for each one.
If you have never set up a server before, you should still be able to follow it from top to bottom.

**Just want to chat on someone's server?** You don't need any of this. Read [docs/joining.md](docs/joining.md).

```mermaid
flowchart LR
    A[Element on phone / laptop] -->|WireGuard tunnel| B(Tailscale)
    B -->|HTTPS :443| C[nginx]
    C -->|HTTP 127.0.0.1:8009| D[Synapse]
    D --> E[(PostgreSQL)]
```

In plain words: your phone or laptop talks to the server only through Tailscale's encrypted tunnel.
nginx receives the request, handles HTTPS, and passes it to Synapse (the actual Matrix server).
Synapse stores everything in PostgreSQL.

## Contents

- [What you need](#what-you-need)
- [Before you start: a few basics](#before-you-start-a-few-basics)
- [Step 1. Install Tailscale](#step-1-install-tailscale)
- [Step 2. Turn on MagicDNS and HTTPS certificates](#step-2-turn-on-magicdns-and-https-certificates)
- [Step 3. Get this repo onto the server](#step-3-get-this-repo-onto-the-server)
- [Step 4. Install Synapse, PostgreSQL and nginx](#step-4-install-synapse-postgresql-and-nginx)
- [Step 5. Create the database](#step-5-create-the-database)
- [Step 6. Configure Synapse](#step-6-configure-synapse)
- [Step 7. Get the HTTPS certificate](#step-7-get-the-https-certificate)
- [Step 8. Set up nginx](#step-8-set-up-nginx)
- [Step 9. Create your account](#step-9-create-your-account)
- [Step 10. Connect from Element](#step-10-connect-from-element)
- [Step 11. Automatic renewal, backups and health check](#step-11-automatic-renewal-backups-and-health-check)
- [Restoring from a backup](#restoring-from-a-backup)
- [Optional: a second server and federation](#optional-a-second-server-and-federation)
- [Everyday commands](#everyday-commands)
- [What went wrong for me](#what-went-wrong-for-me)
- [Why this setup](#why-this-setup)
- [Tested with](#tested-with)
- [Limitations and security notes](#limitations-and-security-notes)

## What you need

- A computer that stays on, running Debian or a Debian-based system (I used Kali rolling and Debian 14).
- A free Tailscale account.
- A terminal and about an evening of time.
- The Element app on the devices you want to chat from.

## Before you start: a few basics

These are the things I wish someone had told me before I started.

**`sudo`** runs a command as the administrator (root). It asks for your own login password.
Most commands here need it, because they change system files.

**Placeholders.** Anything written like `<this>` is a placeholder. Replace the whole thing,
*including the `<` and `>` brackets*. I once typed `OWNER <myname>` exactly like that and
PostgreSQL gave me a syntax error.

**Your server name.** Everywhere you see `<machine>.<tailnet>.ts.net`, it means the full
Tailscale name of your server, something like `homeserver.example-name.ts.net`. Step 2 shows how to find it.

**Commands vs config files.** Lines like `listen 443 ssl;` or `include ...;` are nginx config lines.
They go *inside a file*, not into the terminal. If you type them into the terminal, you get
`command not found`. I did this more than once.

**Editing files with nano.** `sudo nano <file>` opens a file in the terminal.
Save with `Ctrl+O` then `Enter`, and exit with `Ctrl+X`.

**Services are managed with `systemctl`.** Start, stop and restart services with
`sudo systemctl start|stop|restart <service>`. Don't start nginx by typing `sudo nginx`:
that runs a second copy outside of systemd, and then the real service fails with
`Address already in use`. That one cost me some time.

**When something fails, read the log.** Almost every problem I had was explained in the log:

```bash
sudo journalctl -u matrix-synapse -n 50 --no-pager
```

`journalctl` shows a service's log. `-u` picks the service, `-n 50` shows the last 50 lines,
and `--no-pager` prints them straight to the terminal.

## Step 1. Install Tailscale

Tailscale creates a private network (a "tailnet") between your devices.
Only devices logged into your account can reach each other.

```bash
curl -fsSL https://tailscale.com/install.sh | sh
```

This downloads Tailscale's official install script and runs it. It adds the Tailscale package
repository and installs Tailscale. If you want to see what it does first, open
https://tailscale.com/install.sh in a browser.

```bash
sudo tailscale up
```

This connects the machine to your tailnet. It prints a link: open it, log in,
and the machine appears in your Tailscale admin console.

```bash
tailscale status
```

This lists the devices in your tailnet. If you see your server there, it worked.

> On Debian 14 I got a signature error from apt for the Tailscale repository
> (an old SHA-1 key that newer apt rejects). See [docs/troubleshooting.md](docs/troubleshooting.md).

## Step 2. Turn on MagicDNS and HTTPS certificates

Open the Tailscale admin console in a browser: https://login.tailscale.com/admin/dns

1. Turn on **MagicDNS**. This gives every device a name like `<machine>.<tailnet>.ts.net`.
2. Scroll down to **HTTPS Certificates** and click **Enable HTTPS**.
   Tailscale will warn you that your machine names become visible in public certificate logs. Confirm it.

I skipped the second one at first, and getting the certificate failed with
`500 Internal Server Error: your Tailscale account does not support getting TLS certs`.

Now find your server's full name:

```bash
tailscale status --json | grep -m1 '"DNSName"'
```

This prints your machine's own name, for example `"DNSName": "homeserver.example-name.ts.net."`.
Your server name is everything inside the quotes **without the last dot**.
You can also see it on the **Machines** page of the admin console.

Save it in a variable so you don't have to type it again:

```bash
NAME=homeserver.example-name.ts.net    # use your own name here
echo "$NAME"
```

The variable only lives in this terminal window. If you open a new one, run the `NAME=...` line again.

> **The thing is, this name is permanent for your Matrix server.** It becomes part of every
> user ID (`@you:<machine>.<tailnet>.ts.net`). If you rename the machine or the tailnet later
> (I did), the old accounts and rooms stay on the old name, and the clean way out is a fresh database.
> So pick the machine name you want *before* you continue.

## Step 3. Get this repo onto the server

```bash
sudo apt update
sudo apt install -y git
git clone https://github.com/<your-github-user>/matrix-tailnet-homeserver.git
cd matrix-tailnet-homeserver
```

- `apt update` refreshes the list of available packages.
- `apt install -y git` installs git. `-y` answers "yes" automatically.
- `git clone` downloads this repo, and `cd` goes into its folder.

All the commands below that use `config/...` or `scripts/...` assume you are in this folder.

## Step 4. Install Synapse, PostgreSQL and nginx

Synapse comes from the matrix.org package repository, not from Debian itself.
First install the tools needed to add a repository:

```bash
sudo apt install -y lsb-release wget apt-transport-https
```

Download the key that matrix.org uses to sign its packages:

```bash
sudo wget -O /usr/share/keyrings/matrix-org-archive-keyring.gpg \
  https://packages.matrix.org/debian/matrix-org-archive-keyring.gpg
```

`wget -O <file> <url>` downloads the URL and saves it as that file. apt uses the key to check
that the packages really come from matrix.org.

Now add the repository:

```bash
echo "deb [signed-by=/usr/share/keyrings/matrix-org-archive-keyring.gpg] https://packages.matrix.org/debian/ trixie main" \
  | sudo tee /etc/apt/sources.list.d/matrix-org.list
```

This writes one line into a new file that tells apt where to find the Synapse packages.
`sudo tee` is used because a plain `>` redirect can't write into a system folder.

**Why `trixie` and not `$(lsb_release -cs)`?** The official guide uses `$(lsb_release -cs)`,
which inserts your system's release name. On Kali that's `kali-rolling`, and on Debian 14 it's `forky`.
matrix.org doesn't publish packages for either, so `apt update` failed with `404 Not Found`.
`trixie` (Debian 13) is the closest release they do publish, and it works fine on both.
If you are on Debian 13 or 12, you can use `$(lsb_release -cs)` instead.

Install everything:

```bash
sudo apt update
sudo apt install -y matrix-synapse-py3 postgresql nginx
```

During the install, Synapse asks two questions:

1. **Server name:** enter your full name from Step 2 (`<machine>.<tailnet>.ts.net`). It's saved in
   `/etc/matrix-synapse/conf.d/server_name.yaml`.
2. **Report anonymous statistics:** choose **No**. It's a private server.

If you typed the wrong name and Synapse hasn't run with it yet, you can ask again with:

```bash
sudo dpkg-reconfigure matrix-synapse-py3
```

Check the answers were saved:

```bash
cat /etc/matrix-synapse/conf.d/server_name.yaml
cat /etc/matrix-synapse/conf.d/report_stats.yaml
```

If `report_stats` says `true`, turn it off:

```bash
echo "report_stats: false" | sudo tee /etc/matrix-synapse/conf.d/report_stats.yaml
```

## Step 5. Create the database

By default Synapse uses SQLite, which is only meant for testing. PostgreSQL is what Synapse recommends
for real use, so that's what this server uses.

First, check that PostgreSQL is really running:

```bash
pg_lsclusters
```

This shows your PostgreSQL clusters. You should see a line like `18  main  5432  online`.
The first number is your PostgreSQL version. Remember it.

```bash
sudo systemctl enable --now postgresql@18-main    # use your version number
```

`enable` makes it start on every boot, and `--now` also starts it right away.

> **Important, this broke my server once.** `postgresql.service` is only a wrapper. It says
> `active (exited)` even when the database is not running at all. The real database service is
> `postgresql@<version>-main`. Synapse kept crashing and restarting (374 times) until I found this.
> Always check `postgresql@<version>-main`, not `postgresql`.

Create a database user for Synapse:

```bash
sudo -u postgres createuser --pwprompt synapse_user
```

- `sudo -u postgres` runs the command as the `postgres` system user, which is PostgreSQL's administrator.
- `createuser` creates a database user (PostgreSQL calls it a "role"). This is not a Linux user
  and not your Matrix account. It's only for Synapse to log into its database.
- `--pwprompt` asks you to type a password for it twice. Write it down, you need it in Step 6.

Use lowercase for the name. PostgreSQL turns unquoted names into lowercase, and when I used a capital
letter, the next command failed with `role does not exist`.

Now create the database:

```bash
sudo -u postgres psql -c "CREATE DATABASE synapse ENCODING 'UTF8' LC_COLLATE='C' LC_CTYPE='C' TEMPLATE=template0 OWNER synapse_user;"
```

- `psql -c "..."` runs one SQL command.
- `ENCODING 'UTF8'` stores text as UTF-8, so all languages and emoji work.
- `LC_COLLATE='C' LC_CTYPE='C'` sets how text is sorted and compared. Synapse **requires** `C`
  and refuses to start otherwise. My first database had the wrong collation, and I had to drop it and create it again.
- `TEMPLATE=template0` is needed to choose a different collation. The default template has the system's collation.
- `OWNER synapse_user` gives the database to the user you just created.

Check the result:

```bash
sudo -u postgres psql -c "\l synapse"
```

You should see `synapse | synapse_user | UTF8 | ... | C | C`.

## Step 6. Configure Synapse

The main config file is `/etc/matrix-synapse/homeserver.yaml`. Just in case, keep a copy of the
original one from the package:

```bash
sudo cp /etc/matrix-synapse/homeserver.yaml /etc/matrix-synapse/homeserver.yaml.orig
```

Copy the example from this repo over it:

```bash
sudo cp config/homeserver.yaml.example /etc/matrix-synapse/homeserver.yaml
```

Put your server name in it:

```bash
sudo sed -i "s/<machine>.<tailnet>.ts.net/$NAME/g" /etc/matrix-synapse/homeserver.yaml
```

`sed -i "s/old/new/g" <file>` replaces every `old` with `new` inside the file.
Here it replaces the placeholder with the name you saved in `$NAME`.

Fill in the two secrets with random values:

```bash
sudo sed -i "s/<random-secret>/$(openssl rand -hex 32)/" /etc/matrix-synapse/homeserver.yaml
sudo sed -i "s/<another-random-secret>/$(openssl rand -hex 32)/" /etc/matrix-synapse/homeserver.yaml
```

`openssl rand -hex 32` makes a random 64-character string. The first one,
`registration_shared_secret`, lets you create accounts from the server (Step 9). The second one,
`macaroon_secret_key`, signs login tokens. Without the first, account creation fails with
`No 'registration_shared_secret' ... defined in config`, and once I lost the second one by wiping
the config file and Synapse wouldn't start.

The database password is better typed by hand, because special characters can break `sed`:

```bash
sudo nano /etc/matrix-synapse/homeserver.yaml
```

Find `password: "<database-password>"` and put the password from Step 5 between the quotes.
While the file is open, read through it. Every setting has a comment explaining it.

A few things worth knowing about this config:

- Synapse listens on `127.0.0.1:8009`, which means only programs on the server itself can reach it.
  Everything from outside goes through nginx. The default port is 8008, but 8008 was already in use
  on my machine, so I moved Synapse to 8009. If you change it, change it in the nginx config too.
- `enable_registration: false` means nobody can sign up from the app. You create accounts on the server.
- **YAML cares about spaces.** Use spaces, never tabs, and keep items lined up exactly as in the example.
  A wrong indent or a second `listeners:` block in the same file will stop Synapse from starting.

The file now contains passwords, so only root and Synapse should be able to read it:

```bash
sudo chown root:matrix-synapse /etc/matrix-synapse/homeserver.yaml
sudo chmod 640 /etc/matrix-synapse/homeserver.yaml
```

- `chown root:matrix-synapse` makes root the owner and gives the file to Synapse's group.
- `chmod 640` means: the owner can read and write, the group can read, everyone else gets nothing.

Start Synapse and check it:

```bash
sudo systemctl enable matrix-synapse
sudo systemctl restart matrix-synapse
sudo systemctl status matrix-synapse --no-pager
```

You want to see `active (running)`. If it says `failed` or `activating (auto-restart)`, read the log:

```bash
sudo journalctl -u matrix-synapse -n 50 --no-pager
```

When it's running, ask Synapse if it's healthy:

```bash
curl http://127.0.0.1:8009/health
```

`curl` makes a web request from the terminal. The answer should be `OK`.

## Step 7. Get the HTTPS certificate

Element won't connect to a server without a trusted certificate. Tailscale can give you a real
Let's Encrypt certificate for your `ts.net` name, even though the server isn't public.

I first tried `certbot`, the usual Let's Encrypt tool. It doesn't work here: Let's Encrypt has to
reach your server from the internet to check it, and a tailnet-only server can't be reached.
`tailscale cert` solves this, because Tailscale proves the name for you.

The repo has a script that gets the certificate, puts it where nginx expects it and reloads nginx.
Install it and put your name in it:

```bash
sudo cp scripts/renew-cert.sh /usr/local/sbin/
sudo sed -i "s/<machine>.<tailnet>.ts.net/$NAME/" /usr/local/sbin/renew-cert.sh
sudo chmod 755 /usr/local/sbin/renew-cert.sh
```

- `/usr/local/sbin` is the standard folder for admin scripts you add yourself.
- `chmod 755` makes the script runnable.

Don't run it yet: it reloads nginx at the end, so it runs in the next step, once nginx is configured.
For now, get the certificate directly to make sure it works:

```bash
sudo mkdir -p /var/lib/tailscale/certs
sudo tailscale cert \
  --cert-file "/var/lib/tailscale/certs/$NAME.crt" \
  --key-file  "/var/lib/tailscale/certs/$NAME.key" \
  "$NAME"
```

- `--cert-file` is where the certificate is saved (the public part).
- `--key-file` is where the private key is saved. Never share this file.

If you get `500 Internal Server Error`, go back to Step 2 and check that HTTPS certificates are enabled.
If you get `node key does not exist`, run `sudo tailscale up --force-reauth` and try again.

Tailscale certificates expire after **90 days**. Step 11 sets up automatic renewal.

## Step 8. Set up nginx

nginx is the front door. It takes HTTPS connections on port 443, decrypts them with the certificate,
and passes the Matrix requests to Synapse on `127.0.0.1:8009`.

Copy the site config and put your name in it:

```bash
sudo cp config/nginx-matrix.conf.example /etc/nginx/sites-available/matrix
sudo sed -i "s/<machine>.<tailnet>.ts.net/$NAME/g" /etc/nginx/sites-available/matrix
```

On Debian, nginx only loads sites from `/etc/nginx/sites-enabled/`. You keep the real file in
`sites-available` and put a link to it in `sites-enabled`:

```bash
sudo ln -s /etc/nginx/sites-available/matrix /etc/nginx/sites-enabled/
```

`ln -s <target> <folder>` creates a symbolic link, like a shortcut. To turn a site off later,
remove the link (`sudo rm /etc/nginx/sites-enabled/matrix`) and the real file stays safe.

Remove the default site that comes with nginx:

```bash
sudo rm -f /etc/nginx/sites-enabled/default
```

It also wants to be the `default_server` on port 80, and two default servers on the same port is an error.

Test the config before applying it:

```bash
sudo nginx -t
```

`nginx -t` only checks the config files and tells you exactly which line is wrong. It changes nothing.
You want `syntax is ok` and `test is successful`. Run this after **every** change to nginx files.

Errors I got here and what they meant:

| Error | Meaning |
| --- | --- |
| `open() "/etc/nginx/sites-enabled/..." failed` | The link points to a file that doesn't exist (typo in the name). |
| `no "ssl_certificate" is defined` | A `listen ... ssl` line without a certificate. |
| `a duplicate listen 0.0.0.0:443` | Two sites both claim the same port as default. Usually the `default` site. |
| `cannot load certificate` | Wrong certificate path, or the certificate wasn't created yet (Step 7). |
| `the "listen ... http2" directive is deprecated` | Only a warning. Write `http2 on;` on its own line, like the example does. |

Start nginx and make it start on boot:

```bash
sudo systemctl enable --now nginx
sudo systemctl reload nginx
```

`reload` makes nginx read the new config without dropping connections.

Now run the renewal script once, to check that the full chain works:

```bash
sudo /usr/local/sbin/renew-cert.sh
```

It should end with `Certificate valid until: ...`.

If you use the `ufw` firewall (check with `sudo ufw status`), allow HTTPS but only from the tailnet:

```bash
sudo ufw allow in on tailscale0 to any port 443 proto tcp
```

`tailscale0` is Tailscale's network interface, so this opens port 443 only to your tailnet, not to your home network.

Test the whole path, from the outside in:

```bash
curl https://$NAME/_matrix/client/versions
```

This goes through Tailscale, nginx and HTTPS to Synapse. You should get JSON back, starting with `{"versions":[...`.
If you get `502 Bad Gateway`, nginx works but Synapse isn't answering: go back to Step 6 and check its status.

## Step 9. Create your account

```bash
sudo register_new_matrix_user -c /etc/matrix-synapse/homeserver.yaml --admin -u <your-username> http://127.0.0.1:8009
```

- `-c` points to the config, where the tool reads `registration_shared_secret`.
- `--admin` makes this account a server admin. Leave it out for other people's accounts.
- `-u` is the username. Your full Matrix ID becomes `@<your-username>:<machine>.<tailnet>.ts.net`.
- The URL at the end is Synapse itself on port 8009, not nginx. It asks for the password.

Repeat it without `--admin` for a friend's account. Their devices also need to reach the server
through Tailscale. [docs/joining.md](docs/joining.md) explains how to share the server with them,
and walks them through everything on their side, from installing Tailscale to their first chat.

## Step 10. Connect from Element

**Desktop:** install Element from https://element.io/download. On the login screen, click **Edit**
next to the homeserver (it says `matrix.org` by default) and enter `https://<machine>.<tailnet>.ts.net`.
Then log in with the account from Step 9.

On KDE, Element asked for the **KDE Wallet** the first time, and then showed an encryption error.
That's a desktop problem, not a server one: Element stores its encryption keys in the wallet,
so set up the wallet (or give it a password) and log in again.

**Android:** the problem here is that Android allows only one VPN at a time. I use a firewall VPN
(RethinkDNS) all the time, so Tailscale couldn't run next to it. My fix:

1. Install **Shelter** (from F-Droid) or **Island** and create a **work profile**.
   A work profile is a separate space on the phone with its own apps and its own VPN slot.
2. Install **Tailscale** and **Element** inside the work profile.
3. Log into Tailscale there, then log into Element with your server address.
4. Keep the firewall VPN running in the normal (personal) profile.

Now Element reaches the server through Tailscale, and everything else on the phone stays behind the firewall.

## Step 11. Automatic renewal, backups and health check

The repo has three scripts and two systemd timers. A timer is systemd's version of a scheduled task.

| Script | What it does |
| --- | --- |
| `scripts/renew-cert.sh` | Gets a fresh certificate, checks nginx, reloads it. |
| `scripts/backup.sh` | Dumps the database, packs the media and configs into `/var/backups/matrix/<date>/`, keeps 7 days. |
| `scripts/healthcheck.sh` | Checks every service, port, the API and the certificate's expiry date. |

Install the other two scripts and put your name in the health check:

```bash
sudo cp scripts/backup.sh scripts/healthcheck.sh /usr/local/sbin/
sudo sed -i "s/<machine>.<tailnet>.ts.net/$NAME/" /usr/local/sbin/healthcheck.sh
sudo chmod 755 /usr/local/sbin/backup.sh /usr/local/sbin/healthcheck.sh
```

Install and turn on the timers:

```bash
sudo cp scripts/systemd/*.service scripts/systemd/*.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now renew-cert.timer matrix-backup.timer
```

- `daemon-reload` makes systemd notice the new files.
- `renew-cert.timer` runs once a month, well before the 90 days are up.
- `matrix-backup.timer` runs every day at 03:30. If the computer was off then, it runs at the next start.

Check that they're scheduled:

```bash
systemctl list-timers renew-cert.timer matrix-backup.timer
```

Run a backup and the health check once by hand:

```bash
sudo /usr/local/sbin/backup.sh
sudo /usr/local/sbin/healthcheck.sh
```

Every line of the health check should say `OK`.

Backups on the same disk don't help if the disk dies. Copy `/var/backups/matrix` to another device from time to time.

## Restoring from a backup

```bash
sudo systemctl stop matrix-synapse
sudo -u postgres dropdb synapse
sudo -u postgres psql -c "CREATE DATABASE synapse ENCODING 'UTF8' LC_COLLATE='C' LC_CTYPE='C' TEMPLATE=template0 OWNER synapse_user;"
sudo -u postgres pg_restore -d synapse /var/backups/matrix/<date>/synapse.dump
sudo tar -xzf /var/backups/matrix/<date>/media.tar.gz -C /
sudo systemctl start matrix-synapse
```

1. Stop Synapse so nothing writes to the database.
2. `dropdb` deletes the current database. **This can't be undone**, so make sure the backup is there first.
3. Create an empty database with the same settings as in Step 5.
4. `pg_restore` loads the dump into it.
5. `tar -xzf ... -C /` unpacks the media files back to `/var/lib/matrix-synapse/media`.
6. Start Synapse again.

Try a restore at least once. A backup you have never restored is only a guess.

## Optional: a second server and federation

Federation means two Matrix servers talk to each other, so users on one can chat with users on the other.
I ran a second server on my Debian PC and federated it with the one on my Kali laptop, both inside the same tailnet.

1. On the second machine, do Steps 1–9 with **its own** Tailscale name.
2. Keep the `listen 8448` lines and the `/.well-known/matrix/server` block in the nginx config.
   Port 8448 is the standard federation port. If you use ufw, also run
   `sudo ufw allow in on tailscale0 to any port 8448 proto tcp`.
3. Leave `100.64.0.0/10` commented out in `ip_range_blocklist` in `homeserver.yaml`.
   That's the address range Tailscale uses. If it's blocked, the servers can't reach each other.
4. From each server, check the other one answers:

   ```bash
   curl https://<other-machine>.<tailnet>.ts.net:8448/_matrix/federation/v1/version
   ```

5. In Element, invite the other user by their full ID, `@user:<other-machine>.<tailnet>.ts.net`.

If you also want people on the other server to see your list of public rooms, set
`allow_public_rooms_over_federation: true` and restart Synapse. It's off by default here, for privacy.

## Everyday commands

| What | Command |
| --- | --- |
| Status of everything | `sudo systemctl status matrix-synapse nginx postgresql@18-main tailscaled --no-pager` |
| Synapse log, live | `sudo journalctl -u matrix-synapse -f` (stop with `Ctrl+C`) |
| Restart Synapse after a config change | `sudo systemctl restart matrix-synapse` |
| Check nginx config | `sudo nginx -t` |
| Apply nginx config | `sudo systemctl reload nginx` |
| What is listening on which port | `sudo ss -ltnp` |
| Who is using port 443 | `sudo ss -ltnp \| grep :443` |
| Is Tailscale connected | `tailscale status` |
| Can I reach a device over Tailscale | `tailscale ping <machine>` |
| Certificate expiry date | `sudo openssl x509 -enddate -noout -in /var/lib/tailscale/certs/$NAME.crt` |
| Health check | `sudo /usr/local/sbin/healthcheck.sh` |
| Update Synapse and everything else | `sudo apt update && sudo apt upgrade` |

Before a big update, run the backup first.

**Removing a user.** Matrix doesn't really delete users, because their messages are part of other
people's chat history. Instead you deactivate them with the admin API, from the server itself:

```bash
curl -X POST -H "Authorization: Bearer <admin-access-token>" \
  -d '{"erase": true}' \
  "http://127.0.0.1:8009/_synapse/admin/v1/deactivate/@<user>:<machine>.<tailnet>.ts.net"
```

You find the access token in Element under **Settings → Help & About → Access Token**.
It's as good as your password, so never paste it anywhere public. The admin API isn't passed through
nginx on purpose, so this only works on the server.

## What went wrong for me

[docs/troubleshooting.md](docs/troubleshooting.md) has every real problem I hit, how I found the cause and the fix.
The biggest ones:

- Element showed **"Connectivity to the server has been lost"** a day after everything worked.
  Synapse had restarted 374 times, because the real PostgreSQL service (`postgresql@<version>-main`) wasn't running.
- Element refused to connect until nginx served the certificate from `tailscale cert`.
- A bot account kept failing with `M_UNKNOWN_TOKEN`, because an old token was still saved in a second file.

[docs/architecture.md](docs/architecture.md) explains how the parts fit together and why.

## Why this setup

| Choice | Reason |
| --- | --- |
| Tailnet only | Only my own devices can reach the server, so there's nothing exposed to the internet. |
| Packages + systemd, no containers | Fewer moving parts, and that's how a lot of real Linux servers run. |
| PostgreSQL instead of SQLite | Synapse recommends it for anything more than testing. |
| nginx in front of Synapse | Handles HTTPS and upload limits, and only passes the Matrix paths through. |
| `tailscale cert` | A real certificate for a name that isn't public. Certbot can't do that. |
| Android work profile | Android allows one VPN at a time; this way Tailscale and my firewall both run. |

## Tested with

| Component | Version |
| --- | --- |
| OS | Kali Linux rolling (Debian-based); also Debian 14 |
| Synapse (`matrix-synapse-py3` from packages.matrix.org) | 1.160.0 |
| PostgreSQL | 18 |
| nginx | 1.30.4 |
| Tailscale | 1.106.6 |

## Limitations and security notes

- One machine, no failover. If it's off, the chat is down.
- No public federation, on purpose. Only servers inside the tailnet can federate.
- Certificates last 90 days, so renewal depends on the timer from Step 11.
- Backups stay on the same machine unless you copy them somewhere.
- One-to-one calls work, with camera and screen sharing. There's no TURN relay server, though,
  so a call can fail on a very strict network, and group calls aren't set up.
- Real configs stay on the server. This repo only has `.example` files with placeholders,
  and `.gitignore` blocks real configs, keys and dumps from being committed.
- Sign-up is off. Accounts are created on the server with `register_new_matrix_user`.

## Repository layout

```
config/    example Synapse and nginx configs (placeholders, no secrets)
docs/      guide for friends joining, architecture, troubleshooting log
scripts/   certificate renewal, backup, health check, and systemd timers
```
