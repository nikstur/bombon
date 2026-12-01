{
  pkgs,
  buildBom,
  passthruVendoredSbom,
}:

let
  rustPassthru = pkg: passthruVendoredSbom.rust pkg { inherit pkgs; };
  npmPassthru = pkg: passthruVendoredSbom.npm pkg { inherit pkgs; };
  pnpmPassthru = pkg: passthruVendoredSbom.pnpm pkg { inherit pkgs; };
  goPassthru = pkg: passthruVendoredSbom.go pkg { inherit pkgs; };
  composerPassthru = pkg: passthruVendoredSbom.composer pkg { inherit pkgs; };

  # A license that is not in `lib.licenses`, like that of a company's own product.
  handRolledLicense = pkgs.runCommand "hand-rolled-license-1.0" {
    meta.license = {
      shortName = "acme-proprietary";
      fullName = "ACME proprietary";
      spdxId = "LicenseRef-acme-proprietary";
      free = true;
    };
  } "touch $out";

  buildtimeOptions = {
    includeBuildtimeDependencies = true;
  };

  # This list cannot grow indefinitely because building a Bom requires all
  # builtime dependencies to be downloaded or built. A lot of time is spent
  # evaluating, downloading, and building.
  testDerivations = with pkgs; [
    {
      name = "hello";
      drv = hello;
      options = { };
    }
    {
      name = "hello-buildtime";
      drv = hello;
      options = buildtimeOptions;
    }
    # A pattern with characters that are special to the shell and a leading dash
    {
      name = "hello-excludes";
      drv = hello;
      options = {
        excludes = [ "-(libunistring|libidn2)-[0-9.]*$" ];
      };
    }

    {
      name = "python3";
      drv = python3;
      options = { };
    }
    # Sacrificed to make space for the LLVM test
    # {
    #   name = "python3-buildtime";
    #   drv = python3;
    #   options = buildtimeOptions;
    # }

    # Takes too much storage for GitHub Actions
    # weird string license in buildtimeDependencies
    # {
    #   name = "poetry";
    #   drv = poetry;
    #   options = { };
    # }
    # Takes too much storage for GitHub Actions
    # {
    #   name = "poetry-buildtime";
    #   drv = poetry;
    #   options = buildtimeOptions;
    # }

    {
      name = "git";
      drv = git;
      options = { };
    }
    {
      name = "git-buildtime";
      drv = git;
      options = buildtimeOptions;
    }

    {
      name = "git-extra-paths";
      drv = git;
      options = {
        extraPaths = [ hello ];
      };
    }
    # Takes too much storage for GitHub Actions
    # {
    #   name = "git-extra-paths-buildtime";
    #   drv = git;
    #   options = buildtimeOptions // {
    #     extraPaths = [ poetry ];
    #   };
    # }

    {
      name = "cloud-hypervisor";
      drv = rustPassthru cloud-hypervisor;
      options = { };
    }
    {
      name = "cloud-hypervisor-buildtime";
      drv = rustPassthru cloud-hypervisor;
      options = buildtimeOptions;
    }

    {
      name = "pyright";
      drv = npmPassthru pyright;
      options = { };
    }
    {
      name = "pyright-buildtime";
      drv = npmPassthru pyright;
      options = buildtimeOptions;
    }

    {
      name = "taze";
      drv = pnpmPassthru taze;
      options = { };
    }
    {
      name = "taze-buildtime";
      drv = pnpmPassthru taze;
      options = buildtimeOptions;
    }

    # A store that is not writable, like a store used from the Nix store
    {
      name = "taze-read-only-store";
      drv = pnpmPassthru (
        taze.overrideAttrs {
          preConfigure = ''
            makeStoreReadOnly() {
              chmod -R a-w "$(pnpm config get store-dir)"
            }
            postConfigureHooks+=(makeStoreReadOnly)
          '';
        }
      );
      options = { };
    }

    {
      name = "lessc";
      drv = pnpmPassthru lessc;
      options = { };
    }

    {
      name = "age";
      drv = goPassthru age;
      options = { };
    }
    {
      name = "age-buildtime";
      drv = goPassthru age;
      options = buildtimeOptions;
    }

    {
      name = "psysh";
      drv = composerPassthru psysh;
      options = { };
    }

    # Multiple src urls
    {
      name = "kexec-tools";
      drv = kexec-tools;
      options = { };
    }

    # compound license
    {
      name = "llvm";
      drv = llvm;
      options = { };
    }
  ];

  cycloneDxVersion = "1.7";

  cycloneDxSpec = pkgs.fetchFromGitHub {
    owner = "CycloneDX";
    repo = "specification";
    # Potentially download a newer version than the one being checked because
    # it includes updated SPDX identifiers. They are stored in a file that just
    # lives alongside the CycloneDX schema file.
    rev = cycloneDxVersion;
    sha256 = "sha256-30u5dqNj3xgVO2MONdHJIoqwdgFSbyOwBQQc0AnoDWM=";
  };

  buildBomAndValidate =
    drv: options:
    pkgs.runCommand "${drv.name}-bom-validation" { nativeBuildInputs = [ pkgs.check-jsonschema ]; } ''
      sbom="${buildBom drv options}"
      check-jsonschema \
        --schemafile "${cycloneDxSpec}/schema/bom-${cycloneDxVersion}.schema.json" \
        --base-uri "${cycloneDxSpec}/schema/bom-${cycloneDxVersion}.schema.json" \
        "$sbom"
      ln -s $sbom $out
    '';

  genAttrsFromDrvs =
    drvs: f: builtins.listToAttrs (map (d: pkgs.lib.nameValuePair d.name (f d.drv d.options)) drvs);

  # Check the SBOM of `drv` with a jq expression that must evaluate to true.
  buildBomAndCheck =
    name: drv: options: check:
    pkgs.runCommand "${name}-bom-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
      jq --exit-status ${pkgs.lib.escapeShellArg check} "${buildBom drv options}"
      touch $out
    '';

  checks = {
    # Only the `bin` output is referenced directly, but it is merged into
    # `out`, so the edge to it must be redirected.
    openssl-outputs =
      buildBomAndCheck "openssl-outputs"
        (pkgs.runCommand "openssl-outputs" { inherit (pkgs) openssl; } ''
          mkdir $out
          ln -s ${pkgs.openssl.bin} $out/bin
        '')
        { }
        ''
          .metadata.component."bom-ref" as $root
          | [.components[] | select(.name == "openssl")] as $openssl
          | ($openssl | length) == 1
            and ($openssl[0]."bom-ref" | endswith("-bin") | not)
            and (.dependencies[] | select(.ref == $root) | .dependsOn | index($openssl[0]."bom-ref"))
        '';

    # The script has no version, so it is not a component, but what it runs
    # must still be connected to the root.
    versionless-script =
      buildBomAndCheck "versionless-script"
        (pkgs.runCommand "versionless-script"
          {
            script = pkgs.writeShellScript "run-hello" "exec ${pkgs.hello}/bin/hello";
          }
          ''
            mkdir $out
            ln -s $script $out/run-hello
          ''
        )
        { }
        ''
          .metadata.component."bom-ref" as $root
          | [.components[] | select(.name == "hello") | ."bom-ref"] as $hello
          | ($hello | length) == 1
            and (.components | map(.name) | index("run-hello") | not)
            and (.dependencies[] | select(.ref == $root) | .dependsOn | index($hello[0]))
        '';
  };
in
genAttrsFromDrvs testDerivations buildBomAndValidate
// checks
// {
  # The src of hello is fetched from a mirror:// URL.
  mirror-url = pkgs.runCommand "mirror-url" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom pkgs.hello { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url] | length > 0 and all(startswith("https://"))' "$sbom"
    touch $out
  '';

  # tzdata has `srcs` instead of a `src`.
  srcs-urls = pkgs.runCommand "srcs-urls" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom pkgs.tzdata { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url] | length == ${toString (builtins.length pkgs.tzdata.srcs)} and all(startswith("https://"))' "$sbom"
    touch $out
  '';

  hand-rolled-license =
    pkgs.runCommand "hand-rolled-license-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom handRolledLicense { }}"
        jq -e '[.metadata.component.licenses[].expression] | unique == ["LicenseRef-acme-proprietary"]' "$sbom"
        touch $out
      '';
}
