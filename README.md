# rex-config

My personal Rex config: one session per repo, with tabs for Claude, dev servers and a shell.

- `init.lua`: projects, dev control, SSH picker, key bindings (listed at the top)
- `homeserver-stats.sh`: live CPU, RAM, GPU and disk stats of a Linux host over SSH
- `themes/grayscale-green`: black, white, gray, and green as the only color

## Homeserver stats

Works on its own in any terminal, Rex not needed:

```sh
curl -fsSLo ~/.local/bin/homeserver-stats --create-dirs https://raw.githubusercontent.com/y0f/rex-config/main/homeserver-stats.sh
chmod +x ~/.local/bin/homeserver-stats
~/.local/bin/homeserver-stats user@host
```

The host needs Linux, Bash and SSH key login. A second argument picks an extra disk to show, such as `/mnt/data`.

## Use the config

Copy the files to `~/.config/rex`, edit the settings at the top of `init.lua` (projects and servers are examples), then:

```sh
rex config check && rex config reload
```

To have each pane's command typed at its first prompt, add this to `~/.zshrc`:

```sh
if [[ -o interactive && -n $REX_BLOCK ]] && (( $+commands[rex] )); then
  () {
    local cmd=$(rex do prefill block=$REX_BLOCK --timeout 2s 2>/dev/null)
    cmd=${${cmd#\"}%\"}
    [[ -n $cmd ]] && print -z -- "$cmd"
  }
fi
```
