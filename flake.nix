{
  description = "smol-ivan-web dev environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        # terraform is unfree (BSL), so legacyPackages can't be used here.
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            nodejs_24
            pnpm
            terraform
            tflint
            awscli2
            actionlint
            jq
          ];

          shellHook = ''
            echo "🚀 Smol Ivan Web dev environment loaded (Node.js $(node --version), pnpm $(pnpm --version), $(terraform version | head -n1))"
          '';
        };
      }
    );
}
