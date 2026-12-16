# AI packages: ollama, llama-cpp, whisper-cpp, voxtype

Status: design, ready to implement. Date: 2026-12-16.
Repos: `ferret-linux/packages` (phase 1), `ferret-linux/mink-os` (phase 2).

Legend: ✅ verified against the source named · 🔬 to confirm in the first build

---

## 0. Verified facts

| Fact | Value | Source |
|---|---|---|
| Build container | `quay.io/fedora/fedora-bootc:latest` (Fedora 45), the existing default | `run-recipe.sh:40`, `closure.sh:22` ✅ |
| New package = new folder | `describe-all.sh` globs `*/build.sh`; no runner entry | `describe-all.sh` ✅ |
| One recipe → several RPMs | `describe_rpm` per RPM; the build job asserts the exact set | `build.yml` "Assert exact expected RPM set" ✅ |
| Rebuild on library updates | `build_deps` records every `-devel`/`-static` version | `lib.sh` ✅ |
| Stable-only versions | `gh_latest_release` reads `/releases/latest`, which skips prereleases | `lib.sh` ✅ |
| ollama latest | `v0.40.22`; bundles llama.cpp `b13085` (`LLAMA_CPP_VERSION`), Go `1.26.11` | GitHub ✅ |
| llama.cpp versioning | stable `v1.x` releases (latest `v1.2.0`); `bNNNNN` builds are prereleases | GitHub releases API ✅ |
| whisper.cpp latest | `v1.9.6` (includes Parakeet + `parakeet-cli`) | GitHub ✅ |
| voxtype latest | `v1.3.2`; its RPM is 473 MB, has every variant, and `voxtype setup gpu` rewrites `/usr` | GitHub release assets, `docs/INSTALL.md` ✅ |
| CUDA (negativo17 `fedora-nvidia`) | CUDA 13.5.1, nvcc 13.5.79 at `/usr/bin/nvcc`, cuBLAS 13.11, cuDNN 9.29, driver 620.85 | repo metadata ✅ |
| NCCL | **not** in negativo17 or NVIDIA's Fedora 45 repo; **in NVIDIA's RHEL 10 repo**: `libnccl` 2.32.7-1+cuda13.5 (built for the same CUDA 13.5), ~203 MB installed, needs only glibc/libstdc++/libgcc | repo metadata ✅ |
| CUDA host compiler | `cuda-gcc` (multimedia repo) requires `gcc15-c++`; it only exports `NVCC_CCBIN='g++-15'` from `/etc/profile.d`, which non-login builds never read | RPM contents ✅ |
| Fedora 45 stable tools | gcc 16.2, golang 1.27.1, rust 1.100.1, cmake 4.3, glslc 2026.4, vulkan-loader 1.4.363 | mdapi ✅ |
| Fedora's llama-cpp | dynamic backends off, so every `GGML_AVX*` is OFF (plain x86-64); no web UI | Fedora spec ✅ |
| Fedora's whisper-cpp | SIMD off, **no CLI tools** (library only); ships `libggml*.so` into `/usr/lib64` like llama-cpp | Fedora spec ✅ |
| Fedora's ollama | Vulkan + ROCm, no CUDA; 0.24 in F45 stable | Fedora spec, F45 repo ✅ |

---

## 1. Pipeline changes (`packages` repo)

1. **`closure.sh`**: also add `https://negativo17.org/repos/fedora-nvidia.repo`. Without it every `*-nvidia`
   package fails the install check and is never published. That matches the script's own rule: check against
   the repos Mink adds while building (`cuda.sh` adds this one).
2. **`build.yml`, build job**: free disk space before the heavy recipes only:
   ```yaml
   - name: Free disk space
     if: contains(fromJSON('["ollama","llama-cpp","whisper-cpp","voxtype"]'), matrix.package)
     uses: jlumbroso/free-disk-space@ceedf095f4ec1a097402bc6bd80831f2e1a6fde6 # v2.0.0
     with: { tool-cache: true, android: true, dotnet: true, haskell: true, large-packages: true, docker-images: false, swap-storage: false }
   ```
   `docker-images: false` keeps the build container image's cache. No GitHub-official action exists; this is
   the most-used community one (v2.0.0, 2026-09-17), pinned by SHA like the other actions.
3. **`build.yml`, build job**: `timeout-minutes: 360`. GitHub-hosted runners stop every job at 6 h whatever the value says, so
   a longer limit would need a self-hosted runner. If a build gets near 6 h, reduce what it compiles.
4. **`build.yml`, schedule**: 12 runs a day → **2** (`0 0,12 * * *`). This applies to every package.

---

## 2. Conventions shared by all four recipes

**Recipe shape:** the existing `describe`/`build` contract.
- **Version:** `gh_latest_release`.
- **Source:** `fetch_tarball` of the tag's source archive, with its sha256 recorded.
- **Build requirements:** `build_deps`, so library updates trigger rebuilds.
- **RPMs:** `describe_rpm` for each one.
- **Spec:** written inline and built with `rpmbuild`, like `nerdctl`.

**Compiler flags:**
- C/C++: Fedora's hardening flags, set explicitly in each recipe (a bare Fedora container's `rpm --eval` gives
  only `-O2 -g`): `_FORTIFY_SOURCE=3`, `-fstack-protector-strong`, `-fstack-clash-protection`, `-fcf-protection`,
  `-mtls-dialect=gnu2`, PIE via `redhat-hardened-cc1`, and `_GLIBCXX_ASSERTIONS` for C++ (cheap bounds checks
  where llama.cpp parses model files from the internet). **`-O3 -DNDEBUG`** comes from the Release build type.
- Left out, against Fedora's set:
  - `-g` and annobin: they only serve Fedora's debuginfo and checks, and slow the compile.
  - `-flto`: ggml's hot loops are within one file, and LTO doesn't mix with the CPU variants' per-file `-march`.
  - `-fno-omit-frame-pointer`: it costs a little speed, and matters only for profiling.
- Linker: `-z relro -z now --as-needed` and `redhat-hardened-ld` (PIE executables).
- `-march`: never. The CPU variants below pick the ISA at runtime.

**ggml settings:** all three C++ recipes use the same ggml library, configured the same way:

| Option | Value | Why |
|---|---|---|
| `GGML_NATIVE` | OFF | ON tunes for the CI runner's CPU, which crashes with "illegal instruction" elsewhere |
| `GGML_BACKEND_DL` | ON | backends become loadable plugins; this is how `-nvidia` adds CUDA |
| `GGML_CPU_ALL_VARIANTS` | ON | every x86 level, from SSE4.2 up to AVX-512/AMX, chosen at runtime |
| `GGML_VULKAN` | ON | every GPU vendor |
| `GGML_OPENMP` | ON (upstream default); ollama keeps its preset's OFF | |
| `GGML_CCACHE` / `GGML_LTO` | OFF / OFF | nothing to cache between jobs (ollama's three passes do use ccache); see LTO above |

**CUDA settings (the `-nvidia` halves, built in the same job as the base package):**
- **Build-only repos:** negativo17 `fedora-nvidia` plus `fedora-multimedia` (for `cuda-gcc`), which the recipe adds
  and which never ship in the RPM.
- **build_deps:** `cuda-nvcc cuda-crt libnvvm-devel cuda-cudart-devel libcublas-devel cccl-devel
  nvidia-driver-cuda-libs cuda-gcc gcc15-c++`, plus `libnccl-devel = <EVR>` in llama-cpp.
  - ggml links `libcuda` at build time, so the build container needs `nvidia-driver-cuda-libs`.
  `libnccl-devel` comes from NVIDIA's RHEL 10 CUDA repo, added at build time with `includepkgs=libnccl*` so
  nothing else from that repo can be installed.
  - `cuda-cudart-devel` and `libcublas-devel` end in `-devel`, so `build_deps` records them. A CUDA update
    therefore rebuilds every `-nvidia` package automatically.
- **CMake flags:**
  ```
  -DGGML_CUDA=ON -DCMAKE_CUDA_COMPILER=/usr/bin/nvcc -DCMAKE_CUDA_HOST_COMPILER=/usr/bin/g++-15
  -DGGML_CUDA_NCCL=             # ON for llama-cpp (section 6a); OFF for ollama (as upstream) and whisper
  -DGGML_CUDA_FA_ALL_QUANTS=    # ON for llama-cpp only (its users can mix cache types); OFF for ollama and whisper (D2)
  -DCMAKE_CUDA_ARCHITECTURES="86-real;89-real;120a-real;90-virtual"
  ```
- **GPU coverage:** desktop GPUs get pre-compiled code (no JIT pause on first load):

  | Arch | GPUs | How |
  |---|---|---|
  | 86 | RTX 30 | real |
  | 89 | RTX 40 | real |
  | 120a | RTX 50, with native FP4 | real |
  | 90 and newer | H100, B200, future GPUs | `90-virtual` PTX, JIT-compiled on first load |
  | 75, 80 | RTX 20 / GTX 16, A100 | no CUDA: the Vulkan backend runs them |

  - Datacenter targets (80, 90, 100) and Turing (75) were dropped to keep the CUDA build inside a 4-core runner's
    6-hour job limit: with all eight, llama-cpp took about 23.5 CPU-hours, about 5.9 hours on 4 cores.
  - PTX only runs on GPUs at or above its own arch, so `90-virtual` can't cover 75 or 80.
  - The list matches upstream llama.cpp's own releases, which are real only for 86, 89 and 120a.
  - Upstream ollama ships only `-virtual` (everything JIT-compiled).
- **Runtime dependencies:** generated automatically from the ELF files: `libcublas.so.13`, `libcudart.so.13`,
  `libcuda.so.1` (and `libnccl.so.2` for llama-cpp). The `-nvidia` images get these from `nvidia.sh` and `cuda.sh`.
- **Build gates:** each recipe fails if the architecture list was not taken (`Using CMAKE_CUDA_ARCHITECTURES=` followed by the whole list
  in the configure log), if `libggml-cuda.so` doesn't link the CUDA libraries, or if CUDA libraries were bundled.
  llama-cpp also fails when ggml reports "NCCL not found", which it otherwise only warns about.

**ggml ownership:** llama.cpp and whisper.cpp each vendor a ggml copy, and ollama bundles a patched llama.cpp.
- `llama-cpp` owns the **system** ggml: `/usr/lib64/libggml*.so`, with backends in `/usr/lib64/ggml/`.
- `whisper-cpp` and `ollama` keep **private** copies (`/usr/lib64/whisper-cpp/`, `/usr/lib/ollama/`). Each runs
  the exact ggml it was released and tested with, so a release of one project can never break another. That's
  decision D1.

---

## 3. `ollama/build.sh` → `ollama`, `ollama-nvidia`

**Source:** `ollama/ollama` latest release tag, and the llama.cpp commit its `LLAMA_CPP_VERSION` pins (both
recorded tarballs). The llama.cpp tarball is handed to CMake as `FETCHCONTENT_SOURCE_DIR_LLAMA_CPP`, and Ollama's
CMake applies its compat patch to it with `git apply`.
- No Fedora patches: they add download-tuning variables and drop web-search plugins. Downstream patches would stop
  applying on new releases and block automatic updates.

**Build:** upstream's own release path (its `Dockerfile`), with our flags:
1. CPU: `cmake -S llama/server --preset cpu` (`GGML_CPU_ALL_VARIANTS=ON`), then build and
   `cmake --install … --component llama-server`.
2. Vulkan: `cmake -S llama/server --preset vulkan`.
3. CUDA: `cmake -S llama/server --preset llama_cuda_v13_user_arch -DCMAKE_CUDA_ARCHITECTURES=<list above>`. That
   preset exists for custom architecture lists. The bundled `libcublas*`/`libcudart*` copies are deleted: negativo17's
   are used.
   - ccache is on across the three passes, so the llama.cpp code they share is compiled once.
4. Go:
   ```
   GOTOOLCHAIN=auto CGO_ENABLED=1 go build -trimpath -buildmode=pie
     -ldflags "-s -w -linkmode=external -X github.com/ollama/ollama/version.Version=$VER -X github.com/ollama/ollama/server.mode=release"
   ```
   `GOAMD64` stays at its v1 default. The Go code isn't the hot path, and the binary must run on every CPU.
5. **MLX engine:** not built for now (D6): too niche for its build cost.
6. **NCCL:** off. Upstream ollama's CUDA build has none, and ollama splits models across GPUs by layer.

**Package layout** (the binary looks for `../lib/ollama`):

| Path | Package |
|---|---|
| `/usr/bin/ollama` | ollama |
| `/usr/lib/ollama/{llama-server,llama-quantize,libggml-base.so,libggml-cpu-*.so,…}` | ollama |
| `/usr/lib/ollama/vulkan/` | ollama |
| `/usr/lib/ollama/cuda_v13/` | **ollama-nvidia** |
| `/usr/lib/systemd/system/ollama.service`, `/usr/lib/sysusers.d/ollama.conf`, `/usr/lib/tmpfiles.d/ollama.conf` | ollama |

- **Upstream's `$ORIGIN` rpath stays**, since it's an internal payload. Fedora strips it only because of its
  packaging policy.
- **`ollama`:** `Provides`/`Obsoletes: ollama-base, ollama-vulkan`, replacing Fedora's split cleanly.
- **`ollama-nvidia`:** `Requires: ollama = %{version}-%{release}`.

**Model storage:** never under `/usr`, which is read-only on bootc. Upstream's install script uses
`/usr/share/ollama`.
- sysusers: `u ollama - "Ollama" /var/lib/ollama /usr/sbin/nologin`
- tmpfiles: `d /var/lib/ollama 0750 ollama ollama -` and `d /var/lib/ollama/models 0750 ollama ollama -`
- `/var` is wiped from the image at build time, so tmpfiles must create these directories at boot.

**`ollama.service`:**
```ini
[Unit]
Description=Ollama
After=network-online.target
Wants=network-online.target

[Service]
User=ollama
Group=ollama
SupplementaryGroups=render video
Environment=OLLAMA_HOST=127.0.0.1:11434
Environment=OLLAMA_MODELS=/var/lib/ollama/models
Environment=OLLAMA_IGPU_ENABLE=1
Environment=OLLAMA_FLASH_ATTENTION=1
Environment=OLLAMA_KV_CACHE_TYPE=q8_0
ExecStart=/usr/bin/ollama serve
Restart=always
RestartSec=3
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full

[Install]
WantedBy=multi-user.target
```

What each setting is for:
- **`SupplementaryGroups=render video`:** access to the GPU render nodes.
- **`OLLAMA_IGPU_ENABLE=1`:** use integrated GPUs too, as Fedora does.
- **`OLLAMA_FLASH_ATTENTION=1`:** upstream's default is off.
- **`OLLAMA_KV_CACHE_TYPE=q8_0`:** about half the context memory of f16, with near-identical quality. It needs
  flash attention, and ollama falls back to f16 by itself where flash attention is unsupported. ollama only
  accepts f16, q8_0 and q4_0, all covered by the default flash-attention kernels.
- **Vulkan:** already on by default (`OLLAMA_VULKAN` defaults to true), so nothing to set.

---

## 4. `llama-cpp/build.sh` → `llama-cpp`, `llama-cpp-devel`, `llama-cpp-nvidia`

**Source:** `ggml-org/llama.cpp` latest **stable** release (`v1.2.0` today). The b-builds are prereleases and are
skipped. A **blobless git clone** of the tag (about 60 MB, 30 s), recorded by `describe_git_tag`:
- From a tarball, llama.cpp's build info says "build 0, commit unknown".
- The web UI is fetched from Hugging Face by that build number (`b13368` for v1.2.0) and checksum-verified. With
  build 0 there's no UI to fetch.

**One configure, which builds all three backends:**
```
-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DCMAKE_INSTALL_LIBDIR=lib64
-DGGML_BACKEND_DIR=/usr/lib64/ggml
<shared ggml flags> <CUDA flags>
-DLLAMA_BUILD_IS_DEV=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF
-DLLAMA_BUILD_TOOLS=ON -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_APP=ON
-DLLAMA_OPENSSL=ON
-DLLAMA_USE_PREBUILT_UI=ON   # llama-server's web UI; Fedora removes it for policy only
-DLLAMA_CONNECT=OFF          # would download a prebuilt binary
-DLLAMA_LLGUIDANCE=ON        # fast, reliable JSON-schema/grammar output (Rust; built with Fedora cargo 🔬)
```

Carried over from Fedora: don't package the `libggml_shared` and `*.a` leftovers, or `test-*`.

**Gates:** at least 10 CPU variants; Vulkan, CUDA, `llama`, `llama-server` and `llama-cli` present; then the RPMs are
installed in the build container, and `llama --version`, `llama-cli --list-devices` and `ldd` of the CUDA backend
must succeed.

**Packages:**

| Package | Contents |
|---|---|
| `llama-cpp` | `/usr/bin/llama*` (the `llama` app, `llama-server`, `llama-cli`, `llama-bench`, `llama-quantize`, `llama-mtmd-cli`, …); `libllama`, `libllama-common`, `libmtmd`, `libggml`, `libggml-base`; `/usr/lib64/ggml/libggml-cpu-*.so`, `libggml-vulkan.so` |
| `llama-cpp-devel` | headers, `cmake/{llama,ggml}`, `llama.pc` (lets `llama-cpp-python` and similar build against the system library) |
| `llama-cpp-nvidia` | `/usr/lib64/ggml/libggml-cuda.so`; `Requires: llama-cpp = %{version}-%{release}` |

**Model cache:** `llama-server -hf …` downloads into `~/.cache/llama.cpp`, which is writable. Nothing to change.

---

## 5. `whisper-cpp/build.sh` → `whisper-cpp`, `whisper-cpp-nvidia`

**Source:** `ggml-org/whisper.cpp` latest release (`v1.9.6`).

**Private ggml:** `-DCMAKE_INSTALL_LIBDIR=lib64/whisper-cpp -DGGML_BACKEND_DIR=/usr/lib64/whisper-cpp/ggml`, with
`RUNPATH=/usr/lib64/whisper-cpp` on the binaries. There's no `-devel`, since its ggml is private.

**Configure:**
```
<shared ggml flags> <CUDA flags>
-DWHISPER_BUILD_IS_DEV=OFF -DWHISPER_BUILD_TESTS=OFF
-DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_BUILD_SERVER=ON
-DWHISPER_SDL2=ON            # whisper-stream (live captions), whisper-command (sdl2-compat-devel); talk-llama is removed from the examples: it fetches llama.cpp with git at configure time
-DWHISPER_CURL=ON            # download models by URL
-DWHISPER_COMMON_FFMPEG=ON   # decode mp3/m4a/… (ffmpeg-devel from negativo17 multimedia, already an image repo)
```

**Purpose:** the general speech toolkit, separate from voxtype's dictation, which has its own engine built in:
file transcription and subtitles, an HTTP transcription API for other apps, live captions, and Parakeet.
🔬 Check whether voxtype's remote backend can use `whisper-server`.

**Binaries:** `whisper-cli`, `whisper-server`, `whisper-stream`, `whisper-command`,
`whisper-bench`, `whisper-quantize`, `whisper-vad-speech-segments`, `parakeet-cli`, `parakeet-quantize`. Fedora
ships none of these.
- `whisper-download-model` wraps upstream's `download-ggml-model.sh`. That script saves beside itself by default,
  which here would be read-only `/usr`, so the wrapper defaults to `~/.local/share/whisper-cpp/models`.
- Headers, CMake and pkg-config files are removed, because they would clash with `llama-cpp-devel`.
- The private libraries are excluded from RPM's automatic Provides/Requires.

**`whisper-cpp-nvidia`:** `/usr/lib64/whisper-cpp/ggml/libggml-cuda.so`.

---

## 6. `voxtype/build.sh` → `voxtype`, `voxtype-osd-gtk4`, `voxtype-meetings-gtk4`

**Source:** `peteonrails/voxtype` latest release (`v1.3.2`).

**Built with upstream's own Fedora spec** (`packaging/rpm/voxtype.spec`, shipped in every release), so the flags,
features and layout are upstream's:
- An AVX2 CPU daemon and a Vulkan daemon, each with whisper.cpp built in.
- The Parakeet/Cohere GGUF workers, for CPU and Vulkan.
- The OSD (Quickshell and GTK4) and the GTK4 meetings window.
- Man pages (`cargo xtask man`), completions and desktop files.
- `/etc/voxtype/config.toml` and the user unit (not enabled, since each user binds a hotkey).
- `cargo test`.

**Build dependencies and subpackages** are read from that spec (`rpmspec -q --buildrequires` and `--qf %{name}`),
so they follow upstream automatically.

**Why not upstream's RPM:** it's 473 MB with every variant, and its GPU switch rewrites `/usr/bin/voxtype`, which
is read-only on bootc.

**One change:** `/usr/bin/voxtype` is a **packaged link to the Vulkan daemon**. Upstream's spec creates it at
install time pointing at the CPU daemon. Applied as three checked edits: Release, the link in `%install`, and
`%ghost` removed. If upstream reworks its spec, the build fails rather than silently building something else.
- **Vulkan by default:** the Vulkan daemon runs on the CPU when there's no GPU, and works on AMD, Intel and NVIDIA.
- **The CPU daemon stays as the fallback:** upstream's only crash case for Vulkan is an ancient GPU without 16-bit
  storage (Haswell's `hasvk`). There `/usr/lib/voxtype/voxtype-avx2` is the fallback, and
  `voxtype setup gpu --status` names the problem.
- **No `-nvidia` and no system whisper-cpp:** voxtype compiles whisper.cpp in statically.

**CPU floor:** x86-64-v3 (Haswell 2013 / Excavator 2015 or newer), upstream's floor for its distro packages.
Upstream's flags turn off AVX-512 and GFNI, and our build fails if any binary contains an AVX-512 (`zmm`)
instruction.

**Optimization:** upstream's release profile is already fat LTO, `codegen-units = 1`, `opt-level = 3`.

**Runtime:** `Requires: curl pipewire-alsa`; `Recommends: wtype wl-clipboard` (upstream's).

**Not built:** the ONNX engines (Moonshine, SenseVoice and others), which aren't in upstream's Fedora spec either.
GGUF Parakeet and Cohere cover the strongest engines.

---

## 6a. `libnccl/build.sh` → `libnccl`, `libnccl-devel` (republished)

**Source:** NVIDIA's official CUDA repo for RHEL 10
(`https://developer.download.nvidia.com/compute/cuda/repos/rhel10/x86_64/`).
- Its key is imported up front so the repo check doesn't prompt.
- The repo is limited to `includepkgs=libnccl,libnccl-devel`.

**Version:** the newest `libnccl` whose `+cudaX.Y` tag matches negativo17's **CUDA major version** (13 today).
- The recipe reads negativo17's `cuda-cudart` version to know that major.
- So CUDA 14 in negativo17 automatically moves NCCL to a `+cuda14.*` build.

**Build:** `republish_dnf libnccl libnccl-devel`, like the nvidia-container-toolkit recipe. The RPMs go out
unchanged, re-signed with the Ferret key at publish.

**Why republish rather than build:** NVIDIA's binary is the reference build, made for exactly negativo17's CUDA
13.5, and it only needs glibc/libstdc++/libgcc. Building NCCL ourselves would add another long CUDA build for no
difference.

**Effect:**
- `llama-cpp-nvidia` (and `ollama-nvidia`, if it uses NCCL) automatically requires `libnccl.so.2`, so the
  `-nvidia` ai/ax images pull it in (~200 MB).
- It only helps machines with two or more NVIDIA GPUs. Multi-GPU without it still works, just slower in
  tensor-parallel split mode.

---

## 7. Image side (`mink-os`, phase 2, after the packages are published)

**Images:** `ai` = mx + essentials + ai; `ax` = mx + essentials + dx + vx + ai. Each has a `-nvidia` variant
(+ nvidia + cuda), so 14 images in total.

**`build_files/ai-setup.sh`:**

| | Package set |
|---|---|
| All | `ollama llama-cpp whisper-cpp voxtype ramalama uv python3-pip python3-huggingface-hub aria2 nvtop clinfo wtype` |
| Non-NVIDIA only | `intel-level-zero oneapi-level-zero intel-npu-driver` 🔬 (confirm the split vs `intel-compute-runtime`) |
| NVIDIA only | `ollama-nvidia llama-cpp-nvidia whisper-cpp-nvidia cudnn` (plus `cuda.sh`) |

**`system_files/ai/`:**
- `modules-load.d/uinput.conf` and a udev rule giving the `input` group access to `/dev/uinput`, for voxtype.
- Helpers: `ai-info` (GPU, backends, VRAM, ollama status), `ai-webui` (Open WebUI as a rootless podman quadlet,
  off by default), `ai-cleanup`.

**`Containerfile`:**
- `*-ax*` added to every dx and vx case, including the rootless docker/nerdctl/BuildKit step.
- `ai-nvidia` and `ax-nvidia` added to the `cuda.sh` case.
- A new ai step, the `system_files/ai` copy, and `systemctl enable ollama.service`.
- `nvtop` kept in ai/ax images.

**Other files:** `add_users_to_groups.sh` gains `render` and `video`; `.build.yml` gains 4 matrix entries.

---

## 8. Verification

1. **Local, quick:** run `describe` for each recipe with `CONTAINER=podman`. It must print a version, a source
   sha256, and the expected RPM names.
2. **Local, CPU and Vulkan builds:** full `build` of `voxtype` and the non-CUDA parts. Then check:
   - `rpm -qpl`, `rpm -qpR` and `rpmlint` on each RPM.
   - `objdump` ISA gates.
   - `llama-cli --list-devices`, `whisper-cli --help`, `ollama --version`.
3. **CI, CUDA builds:** `workflow_dispatch` with `force_packages=ollama,llama-cpp,whisper-cpp`, run after you approve
   a push. Record each job's time and disk use.
4. **Install check:** the updated `closure.sh` must pass for all eight RPMs.
5. **On hardware, with the phase-2 images:**
   - NVIDIA: run `llama-bench` on CUDA and on Vulkan, `ollama run`, and `whisper-cli` on a sample.
   - AMD/Intel: the same on Vulkan.
   - voxtype dictation: one end-to-end run.

---

## 9. Decisions (settled 2026-12-16)

| # | Decision |
|---|---|
| D1 | **Private ggml** in whisper-cpp and ollama; llama-cpp owns the system ggml. |
| D2 | **`GGML_CUDA_FA_ALL_QUANTS=ON` for llama-cpp only.** It adds flash-attention kernels for unusual cache types; it doesn't speed up common ones. ollama (f16/q8_0/q4_0 only) and whisper don't need it, which keeps their CUDA builds faster and smaller. |
| D3 | **ollama K/V cache `q8_0` by default.** |
| D4 | **Keep `whisper-cpp-nvidia`.** |
| D5 | **LLGuidance ON** in llama-cpp. |
| D6 | **NCCL now:** republished from NVIDIA's RHEL 10 repo (section 6a), linked into the llama.cpp CUDA backend. **ollama's MLX engine: not for now**, too niche for its build cost. |
| D7 | **Cron 2×/day, job timeout 360 min** (the GitHub-hosted maximum). |
