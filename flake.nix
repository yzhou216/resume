# SPDX-FileCopyrightText: 2022-2026 Yiyu Zhou <yiyu@yiyuzhou.io>
#
# SPDX-License-Identifier: 0BSD OR CC0-1.0

{
  description = "Yiyu Zhou's resume";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    systems.url = "github:nix-systems/default";
  };

  outputs =
    inputs@{ flake-parts, systems, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import systems;

      perSystem =
        { pkgs, ... }:
        with pkgs;
        let
          texPackages =
            packages: with packages; [
              enumitem
              fancyhdr
              geometry
              hyperref
              lm
              titlesec
            ];

          htmlTex = texliveBasic.withPackages (
            packages:
            texPackages packages
            ++ (with packages; [
              kastrup
              luacode
              luatexbase
              luaxml
              make4ht
              tex4ht
            ])
          );

          # Tectonic normally downloads its resource bundle at build time,
          # which the Nix sandbox forbids.  Instead, flatten a TeX Live tree
          # from nixpkgs into a local directory bundle.  Tectonic looks files
          # up by base name, so the first file found under a given name wins.
          tectonicBundle =
            let
              tree = texliveBasic.withPackages texPackages;
            in
            runCommand "tectonic-bundle" { } ''
              mkdir -p "$out"
              find -L ${tree}/share/texmf-var ${tree}/share/texmf \
                ${texlive.pkgs.xetex.tex} \
                -type f -not -name language.dat -print0 |
                while IFS= read -r -d "" file; do
                  name="''${file##*/}"
                  [ -e "$out/$name" ] || ln -s "$file" "$out/$name"
                done

              # Only English hyphenation patterns are installed
              cat > "$out/language.dat" <<'EOF'
              english hyphen.tex
              =usenglish
              =USenglish
              =american
              nohyphenation zerohyph.tex
              EOF

              # expl3 detects the platform by probing /dev/null, which
              # Tectonic refuses to open because it is an absolute path.
              # Every supported system is Unix, so take that branch directly.
              expl3="$(readlink "$out/expl3-code.tex")"
              rm "$out/expl3-code.tex"
              install -m644 "$expl3" "$out/expl3-code.tex"
              substituteInPlace "$out/expl3-code.tex" \
                --replace-fail '\file_if_exist:nT { /dev/null }' '\use:n'

              echo '\input xelatex.ini' > "$out/tectonic-format-latex.tex"
              printf '%s' "$out" | sha256sum | cut -c1-64 > "$out/SHA256SUM"
            '';

          # Each build sees only the files it reads, so editing the sources
          # of one output leaves the others cached
          sourceOf =
            files:
            lib.fileset.toSource {
              root = ./src;
              fileset = lib.fileset.unions (map (file: ./src + "/${file}") files);
            };

          pdf = stdenvNoCC.mkDerivation {
            name = "resume-pdf";
            src = sourceOf [
              "resume.tex"
              "resumelayout.sty"
            ];

            nativeBuildInputs = [ tectonic ];

            # Fonts come from the bundle, but XeTeX still initializes Fontconfig
            env.FONTCONFIG_FILE = makeFontsConf { fontDirectories = [ ]; };

            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR"
              tectonic -X compile --bundle ${tectonicBundle} resume.tex
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              install -Dm644 resume.pdf "$out/resume.pdf"
              runHook postInstall
            '';
          };

          html = stdenvNoCC.mkDerivation {
            name = "resume-html";
            src = sourceOf [
              "resume.tex"
              "resumelayout.sty"
              "resume.cfg"
            ];

            nativeBuildInputs = [ htmlTex ];

            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR"
              make4ht --lua --utf8 --config resume.cfg resume.tex
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              install -Dm644 -t "$out" resume.html resume.css
              runHook postInstall
            '';
          };

          # Resume converted by pandoc.  pandoc.tex stands in for
          # resumelayout.sty, which stays out of the source because pandoc
          # would read it and warn that pandoc.tex already defines its macros.
          pandocOutput =
            {
              name,
              to,
              file,
              args ? [ ],
              files ? [ ],
            }:
            stdenvNoCC.mkDerivation {
              name = "resume-${name}";
              src = sourceOf (
                [
                  "resume.tex"
                  "pandoc.tex"
                  "pandoc.lua"
                ]
                ++ files
              );

              nativeBuildInputs = [ pandoc ];

              buildPhase = ''
                runHook preBuild
                pandoc --from latex --to ${to} --wrap=none --lua-filter pandoc.lua \
                  ${lib.escapeShellArgs args} --output ${file} pandoc.tex resume.tex
                runHook postBuild
              '';

              installPhase = ''
                runHook preInstall
                install -Dm644 -t "$out" ${file}
                runHook postInstall
              '';
            };

          gemtext = pandocOutput {
            name = "gemtext";
            to = "./gemtext.lua";
            file = "resume.gmi";
            files = [ "gemtext.lua" ];
          };

          markdown = pandocOutput {
            name = "markdown";
            to = "commonmark";
            file = "resume.md";
          };

          text = pandocOutput {
            name = "text";
            to = "plain";
            file = "resume.txt";
          };

          # Info to read in Emacs or info(1), next to its Texinfo source
          texinfo =
            (pandocOutput {
              name = "texinfo";
              to = "texinfo";
              file = "resume.texi";
              args = [ "--standalone" ];
            }).overrideAttrs
              (previous: {
                nativeBuildInputs = previous.nativeBuildInputs ++ [ pkgs.texinfo ];
                postBuild = ''
                  makeinfo --no-split --output resume.info resume.texi
                '';
                postInstall = ''
                  install -Dm644 -t "$out" resume.info
                '';
              });
        in
        {
          packages = {
            inherit
              pdf
              html
              gemtext
              markdown
              text
              texinfo
              ;

            # One directory per output format
            default = linkFarm "resume" {
              inherit
                pdf
                html
                gemtext
                markdown
                text
                texinfo
                ;
            };
          };

          # Flake sources hold only tracked files, matching what reuse sees
          checks.reuse = runCommand "reuse-lint" { nativeBuildInputs = [ reuse ]; } ''
            reuse --root ${./.} lint
            touch "$out"
          '';

          devShells.default = mkShellNoCC {
            packages = [
              htmlTex
              pandoc
              pkgs.texinfo
              reuse
              tectonic
            ];
          };
        };
    };
}
