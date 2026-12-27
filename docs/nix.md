# Nix package and NixOS module

Patchbay ships a native Nix flake. It builds the Python application itself
(CLI, web UI, poller, built-in collectors, MCP server and backups) as a
`buildPythonApplication`; it does **not** build or run the container stack
(LibreNMS, the config-backup engine, MariaDB, Redis or Caddy). Point patchbay at
those services through its normal settings, whether they run natively, in
Podman, or elsewhere.

## Quick run

From this repository:

```sh
nix run .#patchbay -- --help
nix run .#patchbay -- demo --db /tmp/demo.db
PATCHBAY_DB=/tmp/demo.db nix run .#patchbay -- web --host 127.0.0.1 --port 8080
```

The package contains `bin/patchbay`; choose it as a package in another flake:

```nix
{
  inputs.patchbay.url = "git+https://github.com/dsmorgan/patchbay";
  # or a local checkout:
  # inputs.patchbay.url = "path:/path/to/patchbay";

  outputs = { self, nixpkgs, patchbay, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        patchbay.nixosModules.default
        {
          services.patchbay = {
            enable = true;
            # optional env file with credentials / settings:
            environmentFile = "/run/secrets/patchbay.env";
            web = {
              host = "127.0.0.1";
              port = 8080;
            };
            poller.enable = true;
          };
        }
      ];
    };
  };
}
```

## NixOS module options

`services.patchbay` runs two systemd services, `patchbay-web` and
`patchbay-poller`, both as the dedicated **`patchbay`** system user by default
(not root).

| Option | Default | Meaning |
|---|---|---|
| `enable` | `false` | Enable the services |
| `package` | `patchbay.packages.${system}.patchbay` | Patchbay package to run |
| `plugins` | `[]` | Python plugin packages with `patchbay.collectors` entry points |
| `dataDir` | `/var/lib/patchbay` | Database, key file, snapshots and backups |
| `user` / `group` | `patchbay` | Service account |
| `environmentFile` | `null` | Optional env file (for example `/run/secrets/patchbay.env`) |
| `environment` | `{}` | Extra environment variables for both services |
| `web.enable` | `true` | Run `patchbay web` |
| `web.host` | `127.0.0.1` | Web listen address |
| `web.port` | `8080` | Web listen port |
| `poller.enable` | `true` | Run `patchbay poller` |
| `openFirewall` | `false` | Open `web.port` in the firewall |

The module sets `PATCHBAY_DB=${dataDir}/patchbay.db` and keeps
`/var/lib/patchbay` as systemd `StateDirectory` for the default `dataDir`. For a
custom `dataDir` it creates the directory with tmpfiles and uses it as
`WorkingDirectory`.

A minimal deployment with settings supplied by the NixOS module:

```nix
services.patchbay = {
  enable = true;
  environment = {
    PATCHBAY_AUTH = "password";
    PATCHBAY_ALLOWED_HOSTS = "patchbay.example.net";
    LIBRENMS_URL = "http://127.0.0.1:8080";
    LIBRENMS_TOKEN_FILE = "/run/secrets/librenms-token";
  };
};
```

For real credentials prefer `environmentFile = "/run/secrets/patchbay.env"` or
Patchbay's own settings in its database, rather than Nix store strings. See
[environment.md](environment.md) for every variable and [settings-file.md](settings-file.md)
for every setting.

## Plugins

Third-party collectors are normal Python packages that expose the
`patchbay.collectors` entry point (see [collectors.md](collectors.md)). Pass
them to `services.patchbay.plugins`; the module wrappers patchbay's console
script with their `site-packages` on `PYTHONPATH`.

```nix
services.patchbay.plugins = [
  (patchbay.lib.mkPatchbayPlugin pkgs {
    pname = "patchbay-powerline";
    version = "0.1.0";
    src = /path/to/patchbay-powerline;
  })
];
```

`mkPatchbayPlugin` is a small helper for a pyproject-based Python package:
`buildSystem` defaults to hatchling and `dependencies` can be set if the plugin
needs extra Python libraries. For a plugin already packaged as a Python
derivation, pass that derivation directly:

```nix
services.patchbay.plugins = [
  pkgs.python3Packages.callPackage ./patchbay-ssh/python-package.nix { }
];
```

Plugins run inside the same `patchbay` processes and as the same service user;
they have access to the same database, credentials and environment.

## Development shell

`nix develop` gives a shell with Python 3 and all runtime, web and dev
dependencies (`pytest`, `pytest-xdist`), plus `uv`, `ruff`, `shellcheck`,
`nixfmt`, `nodejs` (for the map drawing tests), `git`, `curl`, `jq`,
`openssh`, `sqlite`, `podman`/`podman-compose` and `docker`/`docker-compose` for
the stack scripts. `PYTHONPATH` includes `$PWD/src`, so tests exercise the
checkout:

```sh
nix develop
pytest -q -n auto
patchbay demo --db /tmp/demo.db
PATCHBAY_DB=/tmp/demo.db patchbay web
```

`uv sync --locked --all-extras` still works inside the shell if you prefer the
uv-managed `.venv`.
