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

  fetchgitSource = pkgs.fetchgit {
    url = "https://example.org/hello.git";
    rev = "0123456789abcdef0123456789abcdef01234567";
    hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  # fetchFromGitHub downloads an archive, but still names its repository and rev.
  githubArchiveSource = pkgs.fetchFromGitHub {
    owner = "example";
    repo = "hello";
    tag = "v1.0";
    hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  # The attributes of the fetchers' derivations that bombon reads, without
  # making them inputs: building the Bom must neither fetch the source nor need
  # network access.
  gitSrc = {
    inherit (fetchgitSource)
      url
      gitRepoUrl
      rev
      outputHash
      ;
  };
  githubSrc = { inherit (githubArchiveSource) url gitRepoUrl rev; };

  # A fetcher with a rev that is not git, like fetchhg.
  hgSrc = {
    url = "https://example.org/hello";
    rev = "42";
  };

  sourceOf =
    name: src:
    pkgs.runCommand name {
      __structuredAttrs = true;
      inherit src;
    } "touch $out";

  fromGit = sourceOf "from-git-1.0" gitSrc;
  fromGithub = sourceOf "from-github-1.0" githubSrc;
  fromHg = sourceOf "from-hg-1.0" hgSrc;

  fromGitAndTarball = pkgs.runCommand "from-git-and-tarball-1.0" {
    __structuredAttrs = true;
    srcs = [
      gitSrc
      { urls = [ "https://example.org/hello.tar.gz" ]; }
    ];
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

    # A fetchgit source with a url and a rev
    {
      name = "from-git";
      drv = fromGit;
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
in
genAttrsFromDrvs testDerivations buildBomAndValidate
// {
  # The src of a fetchgit source has a url and a rev instead of urls.
  fetchgit-revision = pkgs.runCommand "fetchgit-revision" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom fromGit { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs")]
      | map(.url) == ["git+https://example.org/hello.git@0123456789abcdef0123456789abcdef01234567"]' "$sbom"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .hashes | length > 0] | all' "$sbom"
    touch $out
  '';

  # A GitHub archive names its repository and the tag it was fetched at.
  github-archive-revision =
    pkgs.runCommand "github-archive-revision" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom fromGithub { }}"
        jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url]
          == ["git+https://github.com/example/hello.git@refs/tags/v1.0"]' "$sbom"
        touch $out
      '';

  # A rev alone does not make a source a git repository.
  non-git-revision = pkgs.runCommand "non-git-revision" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom fromHg { }}"
    jq -e '.metadata.component | has("externalReferences") | not' "$sbom"
    touch $out
  '';

  # A fetchgit source next to a fetchurl source in srcs.
  srcs-fetchgit-revision =
    pkgs.runCommand "srcs-fetchgit-revision" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom fromGitAndTarball { }}"
        jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url]
          | length == 2 and (map(startswith("git+https://example.org/hello.git@0123456789abcdef0123456789abcdef01234567")) | any) and (map(startswith("https://")) | any)' "$sbom"
        touch $out
      '';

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
