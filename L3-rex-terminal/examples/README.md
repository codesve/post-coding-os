# Generic remote host example

[`remote-host.lua`](remote-host.lua) is a **generic placeholder example**, not an active host declaration copied from a private setup. It declares one Rex Server called `remote-host` over an `ssh://` endpoint so that the local Mac, the CLI and Rex for iOS can refer to it by a short label.

## Replace the placeholder

1. On the machine that will run the server, install Rex Server and start it. On a Linux host with systemd, this can be done from the local Mac:

   ```sh
   rex server install --label remote-host ssh://remote-host
   ```

   This command installs the remote server and already registers the local host entry under the label `remote-host`. Read the confirmation output before approving each remote command. Do not add `--yes` unless the target is a host you control and the steps are already understood.

2. If you installed Rex Server with the command in step 1, skip directly to the host check below; do not add `remote-host` a second time. Otherwise, declare or add it on the local Mac. The Lua block in [`remote-host.lua`](remote-host.lua) belongs in the local Rex `init.lua` when you want the declaration in version control:

   ```lua
   rex.host{
     label = "remote-host",
     endpoints = { "ssh://remote-host" },
   }
   ```

   If you did not add the host through step 1, the CLI equivalent is:

   ```sh
   rex hosts add remote-host ssh://remote-host
   ```

   Check that the host answers and inspect its sessions:

   ```sh
   rex hosts check remote-host
   rex -S remote-host session ls
   ```

3. In the Mac app, use **Add Remote Host…** with the same address or label. For an iPhone or iPad, pair the Mac server from **Settings > Server > Pair from Another Device** and scan the QR code, or add `remote-host` under **Settings > Remote Hosts**. Rex for iOS has no bundled server, so it always connects to a server you add.

## Security notes

- Replace `remote-host` with your own SSH config alias; keep real hostnames, ports, user names, IP addresses and keys outside this repository.
- SSH is the recommended initial transport because it identifies the caller through the existing SSH login. Built-in Tailscale is available on Rex Server, but it is optional and makes no difference to the placeholder config here.
- Everyone who can reach a Rex Server can run programs as its account. Restrict listeners and review connected clients with `rex client ls`.
