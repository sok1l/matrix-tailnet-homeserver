# Joining someone's server and chatting

This guide is for the other side: you want to chat on someone else's private Matrix server
(built with this repo), not run your own. You don't need a server and you don't need a terminal.
You need about 15 minutes and two apps: **Tailscale** and **Element**.

The idea is simple. The server isn't on the internet, it's only inside its owner's Tailscale network.
So first you get access to that one machine through Tailscale, and then you log into Matrix on it with Element.

```mermaid
flowchart LR
    A[Your phone / laptop<br/>Tailscale + Element] -->|shared machine| B[Owner's server]
    C[Owner's devices] --> B
```

## Contents

- [Part 1. What the server owner does](#part-1-what-the-server-owner-does)
- [Part 2. Install Tailscale and accept the invite](#part-2-install-tailscale-and-accept-the-invite)
- [Part 3. Check that you can reach the server](#part-3-check-that-you-can-reach-the-server)
- [Part 4. Install Element and log in](#part-4-install-element-and-log-in)
- [Part 5. Secure your account](#part-5-secure-your-account)
- [Part 6. Start chatting](#part-6-start-chatting)
- [If something doesn't work](#if-something-doesnt-work)

## Part 1. What the server owner does

*This part is for the owner. If you're the friend, just wait until you get two things:
a Tailscale invite link, and a Matrix username with a temporary password.*

There are two ways to let someone in. I recommend the first one.

**Option A: share only the server (recommended).**
The friend keeps their own Tailscale account, and the only thing they can reach is the Matrix server.
They don't see any of your other devices, and the server can't connect to their devices either
(Tailscale "quarantines" shared machines). It's free and doesn't take a user seat.

1. Open the **Machines** page: https://login.tailscale.com/admin/machines
2. Click the **⋯** menu next to your server and choose **Share…**
3. Either enter your friend's email, or copy the invite link and send it to them.

**Option B: invite them into your whole tailnet.**
Go to the **Users** page and invite them. They become a member of your tailnet and can see all your
devices (unless you write access rules). The free Personal plan allows up to 6 users.
Use this only for people you'd trust with all your devices.

Then create their Matrix account on the server (sign-up is off, so they can't do it themselves):

```bash
sudo register_new_matrix_user -c /etc/matrix-synapse/homeserver.yaml -u <their-username> http://127.0.0.1:8009
```

Send them:

- the invite link (if you didn't use email),
- the server address: `https://<machine>.<tailnet>.ts.net`,
- their username and a temporary password. Send the password in a different place than the username,
  and tell them to change it after the first login.

## Part 2. Install Tailscale and accept the invite

1. Install Tailscale on every device you want to chat from: https://tailscale.com/download
   (Android, iPhone, Windows, macOS and Linux all work).
2. Open it and sign in. If you don't have an account yet, signing in with Google, Microsoft, Apple or GitHub creates one.
   It's free.
3. Open the invite link from the owner (or the email Tailscale sent you), sign in with the **same** account
   and click **Accept**.
4. Turn Tailscale on (the switch in the app, or "Connect").

Now the owner's server appears in your Tailscale app, in the list of machines.
It works on all your devices that are signed into that account.

**On Linux,** install and connect with:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

The first command installs Tailscale. The second connects it and prints a login link.

**Android and other VPNs.** Android only allows one VPN at a time, and Tailscale counts as one.
If you already use another VPN or a firewall app like RethinkDNS, they can't run together.
What I did: create a **work profile** with Shelter or Island (from F-Droid), and install Tailscale
and Element inside it. The work profile has its own VPN slot, so both can run.

## Part 3. Check that you can reach the server

Before installing Element, make sure Tailscale really connects you to the server.
With Tailscale turned on, open this address in your browser:

```
https://<machine>.<tailnet>.ts.net/_matrix/client/versions
```

You should see a block of text that starts with `{"versions":[`. That means the server answered.

Two things that matter here:

- **Use the full name**, with the `.ts.net` part. For a shared machine, the short name alone doesn't work.
- If the page doesn't load, check that Tailscale is switched on, and that the server shows up in your Tailscale app.

## Part 4. Install Element and log in

Install Element from https://element.io/download, or from your app store.

1. Open Element and choose **Sign in**.
2. The homeserver is set to `matrix.org` by default. Tap **Edit** (or **Change**) next to it
   and enter the server address: `https://<machine>.<tailnet>.ts.net`
3. Enter the username and temporary password the owner sent you.

If Element says it **can't reach the homeserver**, it's almost always Tailscale: it's switched off,
or the invite wasn't accepted on this account. Go back to Part 3.

Your full Matrix ID now looks like `@yourname:<machine>.<tailnet>.ts.net`. That's what other people
type to find you.

## Part 5. Secure your account

Do these once, right after the first login.

**Change your password.** Open **Settings → Account** (in some versions it's under **General**)
and choose **Change password**. Now even the owner doesn't know it.

**Set up recovery.** Messages are end-to-end encrypted, and the keys live on your devices.
Element will ask you to set up **recovery** (or "Secure Backup"). Do it and save the
**recovery key** somewhere safe, like a password manager. If you lose all your devices and the key,
your old messages can't be read anymore. Not even by the server owner.

**Log in on your other devices** the same way, and when Element asks, confirm the new device from
one you're already logged in on.

## Part 6. Start chatting

**Message one person.** Tap **+** (or **Start chat**), type their full Matrix ID, for example
`@owner:<machine>.<tailnet>.ts.net`, and send the first message. They get an invite and accept it.

**Verify each other.** It's worth doing once per person. Open their profile, choose **Verify**,
and compare the emojis on both screens (in person or on a call). If they match, you know nobody is
in the middle, and their messages get a green shield.

**Group chat.** Tap **+ → New room**, give it a name, and invite people by their Matrix IDs.
Keep **encryption** on.

**Files and photos.** Use the paperclip in a chat. Files up to 50 MB go through.

**Calls.** The phone and camera icons in a one-to-one chat start a call. Voice, camera and
screen sharing all worked for me in one-to-one calls. To share your screen, start a video call and
tap the screen-share button during the call.
Calls go directly between the two devices, so on a very strict network (some work or mobile networks)
a call might not connect. If that happens, the fix is a relay server (TURN) on the server side,
which this setup doesn't have yet. Group calls need extra server parts, so they're not covered here.

**Chatting with someone on a different server.** If your friend runs their own server
(see "Optional: a second server and federation" in the [README](../README.md)), you can still message them by their full ID,
for example `@friend:<their-machine>.<their-tailnet>.ts.net`. The two server owners need to set that up first.

## If something doesn't work

| Problem | What to check |
| --- | --- |
| Element: "can't reach homeserver" | Tailscale is on, the invite is accepted on *this* account, and the address has `https://` and the full `.ts.net` name. |
| Element worked, then "Connectivity to the server has been lost" | Turn Tailscale off and on. If it's still there, tell the owner: the server might be down. |
| The browser test in Part 3 doesn't load | The server's computer is off or asleep, or Tailscale isn't connected. |
| Login fails with the right password | Usernames are lowercase. Try just the username, not the full `@name:server` ID. |
| On Android, Tailscale turns another VPN off | Use a work profile (Part 2). |
| On Linux with KDE, Element asks for "KDE Wallet" and then shows an encryption error | Set up the KDE Wallet (give it a password), then log in again. |
| Old messages show "Unable to decrypt" | Enter your recovery key in **Settings → Encryption** (or "Security & Privacy"), or verify this device from another one. |

If you're stuck, send the owner the exact error text and what you clicked. That's how I fixed everything on my side too.
