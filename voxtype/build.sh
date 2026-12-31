#!/bin/bash
# =============================================================================
#  voxtype/build.sh — Voxtype push-to-talk dictation, from source
#
#  Built with upstream's own Fedora spec (packaging/rpm/voxtype.spec in the
#  release), so its flags, features and file layout are upstream's: one daemon
#  that runs every engine itself and picks the CPU's and the GPU's (Vulkan)
#  code when it starts, the OSD and meetings windows, man pages, completions
#  and the user service. Release profile: fat LTO, one codegen unit,
#  opt-level 3; x86-64-v2 floor with an ISA check.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

URL=https://github.com/peteonrails/voxtype
WORKDIR=$(mktemp -d /tmp/voxtype.XXXXXX)

# which: upstream's tests symlink it into a fake PATH, and fedora-bootc has
# none (without it two %check tests fail). dbus-daemon: the tray tests run
# themselves under dbus-run-session, and fedora-bootc has dbus-broker
# only (without it four tray_protocol tests fail).
dnf install -y -q --setopt=install_weak_deps=False rpm-build which dbus-daemon binutils

# 1 — Source and upstream's spec
# =============================================================================
VERSION=$(gh_latest_release peteonrails/voxtype)
TAG="v$VERSION"
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
TARBALL="$RPMBUILD/SOURCES/voxtype-$VERSION.tar.gz"
fetch_tarball "$URL/archive/refs/tags/$TAG.tar.gz" "$TARBALL"
SPEC="$RPMBUILD/SPECS/voxtype.spec"
tar -xzOf "$TARBALL" "voxtype-$VERSION/packaging/rpm/voxtype.spec" >"$SPEC" ||
    die "the release has no packaging/rpm/voxtype.spec"
SPEC_VERSION=$(rpmspec -q --srpm --qf '%{version}\n' "$SPEC")
[[ $SPEC_VERSION == "$VERSION" ]] || die "upstream's spec is for $SPEC_VERSION, not $VERSION"
ok "voxtype $TAG"

# 2 — Build dependencies: the spec's own (-devel versions are recorded)
# =============================================================================
DEPS=$(rpmspec -q --buildrequires "$SPEC")
mapfile -t DEPS <<<"$DEPS"
((${#DEPS[@]} > 5)) || die "cannot read the spec's BuildRequires"
build_deps "${DEPS[@]}"

PKGS=$(rpmspec -q --qf '%{name}\n' "$SPEC")
mapfile -t PKGS <<<"$PKGS"
for pkg in "${PKGS[@]}"; do
    describe_rpm "$pkg" "$VERSION" "$NVR_ARCH"
done
describe_done
RELEASE=$(mink_release)

# 3 — Adapt the spec (each change is checked: a reworked upstream spec stops
#     the build instead of building something else)
# =============================================================================
edit() {
    local what=$1 expr=$2
    local before after
    before=$(sha256sum "$SPEC")
    sed -i -E "$expr" "$SPEC"
    after=$(sha256sum "$SPEC")
    [[ $after != "$before" ]] || die "spec edit did not apply: $what"
}
edit release "s/^Release:.*/Release:        ${RELEASE}%{?dist}/"
# The Codex jail test runs bwrap, which needs unprivileged user namespaces:
# build containers have none. Every other test runs.
edit "skip jail test" 's|^(%\{vt_build_env\} cargo test --release --locked)$|\1 -- --skip meeting::assistant::tests::codex_runs_in_a_jail_that_hides_home|'
# The preview tests put a stand-in OSD on PATH, but voxtype looks beside its own
# binary first and finds the one %build left there (voxtype issue 1272). It is
# already installed into the buildroot by the time the tests run.
edit "preview tests" 's|^(%\{vt_build_env\} cargo test --release .*)$|rm -f target/release/voxtype-osd-gtk4\n\1|'
# One test at a time: several write a script and run it at once, which fails
# with "Text file busy" when another test starts a process in between.
edit "serial tests" 's|^(%\{vt_build_env\} cargo test --release .* --) |\1 --test-threads=1 |'
# The tests link some twenty programs, each optimized as a whole like the shipped
# one, which takes longer than the build and more memory than a builder has.
# They need only the same code, not the same speed.
edit "light tests" 's|^(%\{vt_build_env\}) (cargo test --release .*)$|\1 CARGO_PROFILE_RELEASE_LTO=off CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 \2|'
# The overlay and the history window take their colors and style from Omarchy's
# theme folder; Reynard keeps the same files in its own.
cat >"$WORKDIR/theme-folder" <<'THEME'
#!/bin/bash
set -euo pipefail
for file in src/osd/theme.rs src/osd/shell_style.rs src/osd/style.rs quickshell/history.qml \
    quickshell/voxtype-shared/Theme.qml; do
    grep -qE '\.(local/state|config)/omarchy' "$file" || {
        printf '%s no longer names the theme folder\n' "$file" >&2
        exit 1
    }
    sed -i -E 's#\.(local/state|config)/omarchy#.\1/reynard#g' "$file"
done
THEME
# The speech engine refuses Parakeet 110M, the model of Reynard's Medium,
# for its encoder's biases, though its encoder reads and uses them for
# other models. Let it. The engine is a git dependency, patched once fetched.
cat >"$WORKDIR/encoder-biases" <<'BIASES'
#!/bin/bash
set -euo pipefail
cargo fetch --locked
files=("$CARGO_HOME"/git/checkouts/voxasr-*/*/crates/voxasr-core/src/parakeet.rs)
[[ ${#files[@]} -eq 1 && -f ${files[0]} ]] || {
    echo "no single copy of the speech engine to patch" >&2
    exit 1
}
sed -i -e 's/^    if g\.get_bool("stt\.parakeet\.encoder\.use_bias")? || /    let use_bias = g.get_bool("stt.parakeet.encoder.use_bias")?;\n    if /' \
    -e 's/att_window, use_bias: false }/att_window, use_bias }/' "${files[0]}"
[[ $(grep -cE 'let use_bias = |att_window, use_bias \}' "${files[0]}") -eq 2 ]] || {
    echo "the speech engine no longer refuses encoder biases the same way" >&2
    exit 1
}
BIASES
edit "encoder biases" "0,/^export CARGO_HOME=.*/s|^export CARGO_HOME=.*|&\nbash $WORKDIR/encoder-biases|"
# Moonshine, the models of Reynard's Tiny and Light, makes up text past about 35
# seconds, writes nothing after a quiet start and stops at a pause. Cut dictations
# at the pauses, and long ones at quiet points as is done for Cohere.
cat >"$WORKDIR/moonshine-pauses.patch" <<'PAUSES'
--- a/src/transcribe/cohere_chunking.rs
+++ b/src/transcribe/cohere_chunking.rs
@@ -21,6 +21,7 @@
 pub struct CohereChunking {
     max_samples: usize,
     search_samples: usize,
+    pauses: bool,
 }
 
 impl CohereChunking {
@@ -40,9 +41,31 @@
         Ok(Self {
             max_samples: config.max_chunk_secs as usize * SAMPLE_RATE,
             search_samples: (config.boundary_search_secs * SAMPLE_RATE as f32) as usize,
+            pauses: false,
         })
     }
 
+    /// Cut at every long pause as well, and leave out the quiet before speech.
+    pub fn at_pauses(mut self) -> Self {
+        self.pauses = true;
+        self
+    }
+
+    fn pieces(self, samples: &[f32]) -> Vec<Range<usize>> {
+        if !self.pauses {
+            return self.ranges(samples);
+        }
+        spoken(samples)
+            .into_iter()
+            .flat_map(|part| {
+                let start = part.start;
+                self.ranges(&samples[part])
+                    .into_iter()
+                    .map(move |range| start + range.start..start + range.end)
+            })
+            .collect()
+    }
+
     pub fn ranges(self, samples: &[f32]) -> Vec<Range<usize>> {
         if samples.is_empty() {
             return Vec::new();
@@ -74,7 +97,7 @@
     where
         F: FnMut(&[f32]) -> Result<String, TranscribeError>,
     {
-        let ranges = self.ranges(samples);
+        let ranges = self.pieces(samples);
         if ranges.len() <= 1 {
             let Some(range) = ranges.into_iter().next() else {
                 return Ok(String::new());
@@ -96,6 +119,60 @@
     }
 }
 
+// Frames of 20 ms: how long a pause has to be to cut, the least speech a piece
+// has, and what is kept around it.
+const PAUSE_FRAMES: usize = 50;
+const LEAST_FRAMES: usize = 100;
+const EDGE_FRAMES: usize = 10;
+
+/// The stretches with speech in them. Moonshine takes a quiet start for the end
+/// and writes nothing at all, or stops at a pause.
+fn spoken(samples: &[f32]) -> Vec<Range<usize>> {
+    let whole = vec![0..samples.len()];
+    let dbs = frame_dbs(samples);
+    if dbs.len() < SUSTAINED_FRAMES {
+        return whole;
+    }
+    let Some(threshold) = speech_threshold_db(std::slice::from_ref(&dbs)) else {
+        return whole;
+    };
+    let mut spans: Vec<Range<usize>> = Vec::new();
+    for (frame, _) in dbs.iter().enumerate().filter(|(_, db)| **db >= threshold) {
+        match spans.last_mut() {
+            Some(span) if frame - span.end < PAUSE_FRAMES => span.end = frame + 1,
+            _ => spans.push(frame..frame + 1),
+        }
+    }
+    spans.retain(|span| {
+        span.len() >= SUSTAINED_FRAMES
+            && sustained_windows(&dbs[span.clone()]).any(|level| level >= threshold)
+    });
+    let mut parts: Vec<Range<usize>> = Vec::new();
+    for span in spans {
+        match parts.last_mut() {
+            Some(part) if part.len() < LEAST_FRAMES => part.end = span.end,
+            _ => parts.push(span),
+        }
+    }
+    if parts.len() > 1 && parts[parts.len() - 1].len() < LEAST_FRAMES {
+        let end = parts.remove(parts.len() - 1).end;
+        let last = parts.len() - 1;
+        parts[last].end = end;
+    }
+    let Some(last) = parts.len().checked_sub(1) else {
+        return whole;
+    };
+    parts
+        .into_iter()
+        .enumerate()
+        .map(|(index, part)| {
+            let start = part.start.saturating_sub(EDGE_FRAMES) * FRAME_SAMPLES;
+            let end = (part.end + EDGE_FRAMES) * FRAME_SAMPLES;
+            start..if index == last { samples.len() } else { end.min(samples.len()) }
+        })
+        .collect()
+}
+
 fn active_chunks(samples: &[f32], ranges: &[Range<usize>]) -> Vec<bool> {
     let chunk_dbs: Vec<Vec<f32>> = ranges
         .iter()
--- a/src/transcribe/native.rs
+++ b/src/transcribe/native.rs
@@ -490,7 +490,15 @@
             path,
             language,
             text_normalization: false,
-            chunking: None,
+            chunking: (info.architecture == "moonshine")
+                .then(|| {
+                    CohereChunking::new(&CohereConfig {
+                        max_chunk_secs: 25,
+                        ..CohereConfig::default()
+                    })
+                    .map(CohereChunking::at_pauses)
+                })
+                .transpose()?,
             choice: device_choice(&config.gguf_backend, inference),
             gpu_required: false,
             threads,
PAUSES
edit "Moonshine pauses" "s|^(%autosetup .*)$|\1\npatch -p1 --fuzz=0 <$WORKDIR/moonshine-pauses.patch|"
edit "theme folder" "s|^(%autosetup .*)$|\1\nbash $WORKDIR/theme-folder|"
# The binaries must run on every AVX2 CPU, so AVX-512 (zmm registers) may only
# be in the speech engine's avx512 functions and the text cleanup's own two
# functions, which are used after asking the CPU, and in the standard library's
# helpers when only those call them.
# Function names tell; rpmbuild strips them from what is packaged.
cat >"$WORKDIR/check-isa" <<'CHECK'
#!/bin/bash
set -euo pipefail
for bin in "$@"; do
    stray=$(objdump -d --no-show-raw-insn "$bin" |
        awk '/^[0-9a-f]+ <.*>:$/ { fn = $2; next }
            fn !~ /10voxasr_x86(6avx512|8matvec_q[0-9]+avx512_)|15electra_cleanup[0-9]+dot[14]_u8_i8_avx512vnni|9core_arch3x86[0-9]*avx512/ &&
                /%zmm|<.*9core_arch3x86[0-9]*avx512/ { print fn }' | sort | uniq -c)
    [[ -z $stray ]] || {
        printf '%s uses AVX-512 outside its checked module:\n%s\n' "$bin" "$stray" >&2
        exit 1
    }
done
CHECK
edit "keep function names" 's|^(export CARGO_HOME=.*)$|\1 CARGO_PROFILE_RELEASE_STRIP=none|'
edit "ISA check" "s|^%install$|bash $WORKDIR/check-isa target/release/voxtype\n\n%install|"
ok "Spec adapted"

# 4 — Build
# =============================================================================
info "Building (upstream's spec: daemon, OSD, meetings window, tests)..."
TIMEFORMAT='[•] rpmbuild: %R s wall, %U s user, %S s system'
time rpmbuild --define "_topdir $RPMBUILD" -bb "$SPEC" 2>&1 | grep -v '^Wrote:'
for pkg in "${PKGS[@]}"; do
    f=$(find "$RPMBUILD/RPMS" -name "$pkg-$VERSION-*.rpm" -print -quit)
    [[ -f $f ]] || die "$pkg RPM not built"
    cp "$f" /output/
done

# 5 — Check and smoke test
# =============================================================================
info "Installing them..."
dnf install -y -q --setopt=install_weak_deps=False /output/voxtype-*.rpm
[[ $(voxtype --version) == "voxtype $VERSION" ]] || die "/usr/bin/voxtype is not $VERSION"

# Reynard's own models have to load and hear: a Voxtype that can't run them
# breaks dictation for everyone (default/voxtype/tiers.json there). The recording
# is played fourteen times over, each after a quiet second, which Moonshine only
# gets right in pieces.
tar -xzf "$TARBALL" -C "$WORKDIR" "voxtype-$VERSION/assets/sounds/meeting-announcement-kokoro.wav"
python3 - "$WORKDIR/voxtype-$VERSION/assets/sounds/meeting-announcement-kokoro.wav" "$WORKDIR/long.wav" <<'LONG'
import sys, wave

with wave.open(sys.argv[1]) as short, wave.open(sys.argv[2], "w") as long:
    long.setparams(short.getparams())
    pause = bytes(short.getframerate() * short.getsampwidth() * short.getnchannels())
    long.writeframes((pause + short.readframes(short.getnframes())) * 14)
LONG
mkdir -p "$WORKDIR/run"

# hears <tier> <architecture> <sha256> <url>
hears() {
    local model="$WORKDIR/${4##*/}" heard
    curl -fsSL --retry 3 -o "$model" "$4"
    echo "$3  $model" | sha256sum -c -
    printf 'engine = "gguf"\n[gguf]\nmodel = "%s"\narchitecture = "%s"\nlanguage = "en"\ngguf_backend = "cpu"\n' \
        "$model" "$2" >"$WORKDIR/$1.toml"
    heard=$(XDG_RUNTIME_DIR="$WORKDIR/run" voxtype -q -c "$WORKDIR/$1.toml" transcribe "$WORKDIR/long.wav")
    [[ $(grep -oi "being recorded" <<<"$heard" | wc -l) -eq 14 ]] || die "Reynard's $1 model heard: $heard"
    ok "$1 model works"
}
hears Tiny moonshine 8401eaf94ccb8d83f140079ac71ab1a73d9d1876689313382b18e5fc41995beb \
    https://models.voxtype.io/gguf/moonshine-tiny-q8_0-gguf/moonshine-tiny-Q8_0.gguf
hears Light moonshine 7e69e4b1d8ca1dfae4bf10c5b2e43400f4e485943d3fc8dc4adb10c750c32871 \
    https://models.voxtype.io/gguf/moonshine-base-q8_0-gguf/moonshine-base-Q8_0.gguf
hears Medium parakeet 7dd44c74a331d788a4e5f8b16913b3feb29ced22cf5613aad0e0f6cd30516296 \
    https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/1c3f0d5378fdd358905cc410a93ed9e64f52d170/parakeet-tdt_ctc-110m-Q8_0.gguf
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' "$f"
done
ok "voxtype RPMs ready"
