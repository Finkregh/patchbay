{ self }:

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.patchbay;

  # When plugins are given, expose both patchbay's console script and the
  # plugins' `patchbay.collectors` entry points by prepending their
  # site-packages to PYTHONPATH. Without plugins, run the package directly.
  runtimePackage =
    if cfg.plugins == [ ] then
      cfg.package
    else
      let
        allPackages = [ cfg.package ] ++ cfg.plugins;
        closure = builtins.genericClosure {
          startSet = map (p: { key = p.outPath; pkg = p; }) allPackages;
          operator = item: map (d: { key = d.outPath; pkg = d; }) (item.pkg.propagatedBuildInputs or [ ]);
        };
        pythonPrefix = "python${pkgs.python3.pythonVersion}-";
        dependencyPackages = map (x: x.pkg) (
          builtins.filter (x: pkgs.lib.hasPrefix pythonPrefix (x.pkg.name or "")) closure
        );
        pythonPath = pkgs.lib.makeSearchPath "lib/python${pkgs.python3.pythonVersion}/site-packages" (
          pkgs.lib.unique (allPackages ++ dependencyPackages)
        );
      in
      pkgs.writeShellScriptBin "patchbay" ''
        export PYTHONPATH="${pythonPath}"''${PYTHONPATH:+:$PYTHONPATH}
        exec ${cfg.package}/bin/patchbay "$@"
      '';

  commonEnvironment = {
    PATCHBAY_DB = "${cfg.dataDir}/patchbay.db";
    PYTHONUNBUFFERED = "1";
  }
  // cfg.environment;

  commonServiceConfig = {
    User = cfg.user;
    Group = cfg.group;
    WorkingDirectory = cfg.dataDir;
    Environment = lib.mapAttrsToList (name: value: "${name}=${value}") commonEnvironment;
    EnvironmentFile = lib.optional (cfg.environmentFile != null) cfg.environmentFile;
    Restart = "on-failure";
    RestartSec = 5;
    NoNewPrivileges = true;
    PrivateTmp = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    ReadWritePaths = [ cfg.dataDir ];
  }
  // lib.optionalAttrs (cfg.dataDir == "/var/lib/patchbay") {
    StateDirectory = "patchbay";
  };
in
{
  options.services.patchbay = {
    enable = lib.mkEnableOption "Patchbay network console";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.system}.patchbay;
      defaultText = lib.literalExpression "patchbay.packages.\${system}.patchbay";
      description = "The Patchbay package to run.";
    };

    plugins = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      example = lib.literalExpression ''
        [
          (patchbay.lib.mkPatchbayPlugin pkgs {
            pname = "patchbay-powerline";
            version = "0.1.0";
            src = /path/to/patchbay-powerline;
          })
        ]
      '';
      description = ''
        Python plugin packages exposing the `patchbay.collectors` entry point.
        They are combined with Patchbay in a Python environment. Build them for
        the same Python interpreter (pkgs.python3) as Patchbay.
      '';
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/patchbay";
      description = "Directory holding patchbay.db, snapshots, and local state.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "patchbay";
      description = "User the Patchbay services run as.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "patchbay";
      description = "Group the Patchbay services run as.";
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/secrets/patchbay.env";
      description = "Optional env file with credentials and Patchbay settings.";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "Extra environment variables for both Patchbay services.";
    };

    web = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run the Patchbay web UI.";
      };

      host = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "Address `patchbay web` listens on.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 8080;
        description = "Port `patchbay web` listens on.";
      };
    };

    poller = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run the polling loop (`patchbay poller`).";
      };
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the web port in the firewall.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups = lib.mkIf (cfg.group == "patchbay") {
      patchbay = { };
    };

    users.users = lib.mkIf (cfg.user == "patchbay") {
      patchbay = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        description = "Patchbay service user";
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf (cfg.openFirewall && cfg.web.enable) [
      cfg.web.port
    ];

    systemd.tmpfiles.rules = lib.optional (
      cfg.dataDir != "/var/lib/patchbay"
    ) "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} - -";

    systemd.services.patchbay-web = lib.mkIf cfg.web.enable {
      description = "Patchbay web interface";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      serviceConfig = commonServiceConfig // {
        ExecStart = "${runtimePackage}/bin/patchbay web --host ${cfg.web.host} --port ${toString cfg.web.port}";
      };
    };

    systemd.services.patchbay-poller = lib.mkIf cfg.poller.enable {
      description = "Patchbay poller";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      serviceConfig = commonServiceConfig // {
        ExecStart = "${runtimePackage}/bin/patchbay poller";
      };
    };
  };
}
