{
  description = "Extempore live-coding environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          inherit (pkgs) lib;
          llvmPackages = pkgs.llvmPackages_22;
        in
        rec {
          extempore = pkgs.stdenv.mkDerivation (finalAttrs: {
            pname = "extempore";
            version = "0.10.1";

            src = lib.cleanSourceWith {
              src = ./.;
              filter = path: type:
                let
                  base = baseNameOf path;
                in
                !(base == ".git"
                  || base == "build"
                  || base == "result"
                  || lib.hasSuffix ".o" base);
            };

            nativeBuildInputs = [
              pkgs.cmake
              pkgs.ninja
              pkgs.pkg-config
              pkgs.python3
              pkgs.unzip
            ];

            buildInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
              pkgs.alsa-lib
              pkgs.libpulseaudio
              pkgs.portaudio
              llvmPackages.llvm.dev
              llvmPackages.llvm.lib
            ] ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
              pkgs.portaudio
              llvmPackages.llvm.dev
              llvmPackages.llvm.lib
              pkgs.darwin.apple_sdk.frameworks.AudioToolbox
              pkgs.darwin.apple_sdk.frameworks.AudioUnit
              pkgs.darwin.apple_sdk.frameworks.Cocoa
              pkgs.darwin.apple_sdk.frameworks.CoreAudio
            ];

            cmakeGenerator = "Ninja";

            postPatch = ''
              python3 - <<'PY'
              from pathlib import Path

              cmake = Path("CMakeLists.txt")
              text = cmake.read_text()

              def replace_checked(needle, replacement):
                  global text
                  if needle not in text:
                      raise SystemExit(f"expected CMake fragment not found:\n{needle}")
                  text = text.replace(needle, replacement, 1)

              replace_checked(r"""ExternalProject_Add(portaudio_static
                  PREFIX portaudio
                  URL https://github.com/PortAudio/portaudio/archive/''${DEP_PORTAUDIO_VERSION}.zip
                  URL_HASH SHA256=''${DEP_PORTAUDIO_SHA256}
                  CMAKE_ARGS
                      -DPA_BUILD_SHARED_LIBS=OFF
                      -DPA_USE_JACK=''${JACK}
                      -DCMAKE_BUILD_TYPE=''${CMAKE_BUILD_TYPE}
                      -DCMAKE_INSTALL_PREFIX=''${CMAKE_BINARY_DIR}/portaudio)
              """, r"""find_package(PkgConfig REQUIRED)
              pkg_check_modules(PORTAUDIO REQUIRED IMPORTED_TARGET portaudio-2.0)
              add_custom_target(portaudio_static)
              """)

              replace_checked(r"""FetchContent_Declare(LLVM
                  URL https://github.com/llvm/llvm-project/releases/download/llvmorg-''${DEP_LLVM_VERSION}/llvm-project-''${DEP_LLVM_VERSION}.src.tar.xz
                  SOURCE_SUBDIR llvm
                  EXCLUDE_FROM_ALL)

              FetchContent_MakeAvailable(LLVM)
              """, r"""find_package(LLVM REQUIRED CONFIG)
              message(STATUS "Using LLVMConfig from: ''${LLVM_DIR}")
              message(STATUS "Using LLVM version: ''${LLVM_PACKAGE_VERSION}")
              """)

              replace_checked(r"""# Target for building just LLVM (useful for CI caching)
              add_custom_target(llvm-libs DEPENDS ''${LLVM_LIBRARIES})

              set(LLVM_INCLUDE_DIRS
                  ''${llvm_SOURCE_DIR}/llvm/include
                  ''${llvm_BINARY_DIR}/include)
              """, r"""# LLVM is provided by nixpkgs; LLVM_INCLUDE_DIRS comes from LLVMConfig.cmake.
              add_custom_target(llvm-libs)
              """)

              replace_checked(r"""    ''${CMAKE_BINARY_DIR}/portaudio/include
                  ''${LLVM_INCLUDE_DIRS})

              target_link_directories(extempore PRIVATE ''${CMAKE_BINARY_DIR}/portaudio/lib)
              target_link_libraries(extempore PRIVATE s7_lib pcre portaudio''${CMAKE_STATIC_LIBRARY_SUFFIX} ''${LLVM_LIBRARIES})
              """, r"""    ''${PORTAUDIO_INCLUDE_DIRS}
                  ''${LLVM_INCLUDE_DIRS})

              target_link_libraries(extempore PRIVATE s7_lib pcre PkgConfig::PORTAUDIO ''${LLVM_LIBRARIES})
              """)

              cmake.write_text(text)
              PY
            '';

            cmakeFlags = [
              "-DEXTEMPORE_VERSION=${finalAttrs.version}"
              "-DEXT_SHARE_DIR=${placeholder "out"}/share/extempore"
              "-DLLVM_DIR=${llvmPackages.llvm.dev}/lib/cmake/llvm"
              "-DASSETS=OFF"
              "-DBUILD_TESTS=OFF"
              "-DEXTERNAL_SHLIBS_AUDIO=OFF"
              "-DEXTERNAL_SHLIBS_GRAPHICS=OFF"
              "-DEXTEMPORE_CCACHE=OFF"
            ];

            NIX_CFLAGS_COMPILE = lib.optionalString pkgs.stdenv.hostPlatform.isLinux "-I${pkgs.alsa-lib.dev}/include";

            postInstall = ''
              mkdir -p "$out/share/extempore"
              cp -R "$NIX_BUILD_TOP/$sourceRoot/runtime" "$NIX_BUILD_TOP/$sourceRoot/libs" "$NIX_BUILD_TOP/$sourceRoot/examples" "$out/share/extempore/"

              # Avoid shipping generated or host-specific build products from a dirty tree.
              rm -rf "$out/share/extempore/libs/aot-cache"
              mkdir -p "$out/share/extempore/libs/aot-cache"
            '';

            meta = {
              description = "A cyber-physical programming environment for live coding";
              homepage = "https://extemporelang.github.io/";
              license = lib.licenses.bsd2;
              platforms = lib.platforms.unix;
              mainProgram = "extempore";
            };
          });

          default = extempore;
        });

      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.cmake
              pkgs.ninja
              pkgs.pkg-config
              pkgs.python3
              pkgs.unzip
              pkgs.portaudio
              pkgs.llvmPackages_22.llvm
            ];
          };
        });
    };
}
