# mise-herdr-plugins

A [mise package manager plugin](https://mise.jdx.dev/bootstrap/packages/plugins.html) for Herdr workflow plugins on Linux and macOS.
It installs missing plugins from GitHub. It leaves existing versions, local links, and enabled or disabled states in place.

## Requirements

- mise with bootstrap package plugins and Herdr with `plugin list --json` and `plugin install`. Tested with mise `2026.11.14` and Herdr `0.9.5`.
- `herdr`, `git`, `jq`, `sh`, and `flock` on `PATH`. Use util-linux `flock` on Linux and Homebrew `flock` on macOS.
- The Herdr user's `HOME`. A running Herdr server is optional.

## Declare and install plugins

Link this checkout under the manager name `herdr`:

```sh
mise plugins link herdr "$HOME/Work/omarchy-projects/mise-herdr-plugins"
```

Add these entries to a trusted `mise.toml`:

```toml
[bootstrap.packages]
"herdr:herdr-bar=jeffarese/herdr-bar" = "latest"
"herdr:ray.plugin-manager=speardragon/herdr-plugin-manager" = "latest"
"herdr:herdr-automatic-rename=qu8n/herdr-automatic-rename" = "latest"
```

Use `"herdr:<manifest-id>=<owner>/<repo>[/subdir]" = "latest"` for each plugin.
Copy the exact `id` from its `herdr-plugin.toml`.
Use one declaration per ID.
For a nested manifest, include its directory, as in `owner/repo/plugins/example`.

Run these commands as the Herdr user:

```sh
mise bootstrap packages status
mise bootstrap packages apply --manager herdr --dry-run
mise bootstrap packages apply --manager herdr
```

For unattended installs, pass `--yes` to mise.
For a committed local repository, you can use `[bootstrap.plugins]` in place of the link:

```toml
[bootstrap.plugins]
herdr = "file:///home/prepin/Work/omarchy-projects/mise-herdr-plugins"
```

Run `mise bootstrap plugins apply` before `mise bootstrap packages apply` with this configuration.

## Install behavior

`"latest"` accepts any installed version with the declared ID. For a missing ID, Herdr installs from the upstream default branch.
The adapter does not pin, upgrade, or remove plugins. Use Herdr directly to make those changes.

Status and dry runs read the Herdr inventory without installing plugins or changing the registry.
Herdr 0.9.5 can create its own lock file on the first offline inventory read.
Herdr 0.9.5 can also report an unreadable offline registry as an empty inventory. The CLI does not expose that read error.

The adapter holds a lock on `HOME` from the final inventory read through verification.
This serializes installs across bootstrap runs with the same `HOME`. Direct Herdr commands do not share this lock.

Herdr determines the installed ID from the fetched manifest.
If that ID differs from the declaration, the adapter reports an error after the install.
Herdr can leave the actual plugin installed or replace an existing GitHub copy under that ID.
Check the manifest ID before you retry.

## Run the integration tests

Run `bash tests/integration.sh` with mise, Git, jq, Bash, and `flock` installed.
The tests use a private mise profile and a fake Herdr CLI. They do not change the live registry.
