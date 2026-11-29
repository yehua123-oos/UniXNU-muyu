# UniXNU-muyu

Device repository for running [UniXNU](https://github.com/UniXNU/UniXNU) on the
**Xiaomi Pad 7 Pro** (codename `muyu`, Qualcomm SM8635 "cliffs", Adreno 735).

Two OS lines live here, both with an iPadOS root on `userdata`.

**Since 2026-11-29 the 17 line is the main line.** It is the only one that has reached the iOS
desktop, so it is what `board.toml` builds; the 27 line's board is kept whole in `board.27.toml`
and its device patches in `patches/xnu-27/`.

| Line | Where | State |
| --- | --- | --- |
| iPadOS **17.7.11** (21H461) | `board.toml` (format 1) | **main line** — boots to the desktop (~1.4 fps, CPU-composed framebuffer); a half-float display path is built into `fw/vendor_boot_halffloat.img` (2026-11-29), not yet flashed |
| iPadOS **27.0.1** (24A446) | `board.27.toml` (format 2, `schema_version = 2`) | paused — userland runs from the shared cache but stops at launchd starting jobs; the 24A446 OS/SystemOS images are not in this repository |

**Start with [`STATE.md`](STATE.md), then [`docs/OPERATIONS.md`](docs/OPERATIONS.md)** — the first
says where the work stands, the second is the only authority for paths and commands.

Derived from [UniXNU-braveark](https://github.com/tattwamashi/UniXNU-braveark)
(same SM8635 SoC). Identifiers that came from that shared SM8635 work keep their
`braveark` names (`drivers/BravearkPreflight`, `package/BravearkLastLog.c`, the
`-bravearktextconsole` boot argument, the `BRAVEARK:` log prefix and two XNU
patches); names specific to this device use `muyu` (`kits/muyu`, the `muyu-*`
boot arguments). `board.toml` is the authority for the device identity.

## Status

| Stage | State |
| --- | --- |
| UEFI (fastboot boot) | works |
| UniXNU menu | works |
| Payload (`vendor_boot` ramdisk) | works |
| DarwinBoot / XNU | works on both lines: 17 reaches the desktop, 27 reaches launchd running boot tasks |
| Display | works, CPU-composed framebuffer (~1.4 fps). The driver here is a **533-line fork** of the framework's 1,230-line `NativeLegacyDisplay.cpp`; the half-float surface path was grafted from it on 2026-11-29 and compiles into the image |
| Input | physical buttons and the Novatek touch controller as native IOServices |
| GPU | **Adreno 735 GMU cold-starts and completes the full HFI startup** (2026-10-30); no CP/Metal yet — paused 2026-11-02 |
| Diagnostics | **automatic log reading is primary**: recovery pulls a 32 MiB window out of `userdata` and decodes it (`docs/OBSERVABILITY.md`). The real-time channels — USB CDC console and the Linux/pstore reader — were removed on 2026-11-08 (`docs/ABANDONED-CHANNELS.md`); the panel is kept for what text cannot capture |
| Thermal / DVFS | not implemented on either line; one read-only TSENS survey is written and has never been run |

Two things are tracked outside this table because they change every session: the flashed state of
the device and the current blocker. Both are in [`STATUS.md`](STATUS.md), and the per-area
evidence is in [`porting.toml`](porting.toml) — 13 areas, each with its status, findings and next
action.

### Current work (2026-11-29)

The 17-line display driver was lifted part-way toward the framework's: the half-float surface path
(`RGhA`), the one the framework added because "every Metal frame was refused while only BGRA was
taken", now compiles here behind `sheng-fb-half=<1|2>`. It is in
`fw/vendor_boot_halffloat.img` (64,811,008 bytes, sha256 `30ab666a…`) and **has not been flashed**.

`board.27.toml` keeps the 27 line exactly as it was: dyld never requests a slide, so threaded
pointers inside shared-cache pages are never rebased and the first job that touches one dies. The
shared-cache chain itself is done (16 KiB pager, 47-bit `T0SZ_USER`, `map_with_linking_np`
page-size fix); evidence in `docs/HANDOFF-2026-11-07.md` §12.


## GPU and display

> **Before any GPU or display work, read [`UniXNU/LLM-Docs`](https://github.com/UniXNU/LLM-Docs).** The
> official GPU page says so, and it is where the current boot-argument reference
> (`m2v/GPU_BOOT_ARGS_REFERENCE.md`), the optimisation roadmap and the archived native-Metal plan
> live. In that plan's own words, "当前主线交付仍采用 m2v + Turnip 架构": the native `Metal → Adreno
> 740` architecture is a long-term, archived direction, not the delivered path.

**Two campaigns, and the second one changed the answer.** Both are kept, because the first one's
register work is what made the second possible.

**2026-10-30 — the GMU came up.** CX power domain and the GPUCC clock tree, GPU SMMU identity and
the GMU's stage-1 context, the five GMU memory blocks with the A735 firmware staged and its SHA
verified, then **GMU cold start + full HFI startup**: `cold=0 ph=7 proto=0 fw=0x00000100
hfi=0x00000001`, the seven startup commands acknowledged. The GX rail was the blocker at the time
(`gpu_cc_gx_gdsc`'s parent is the RPMh ARC voter `pm_v6c_s6_gfx_voter_level`).

**2026-11-13 → 11-19 — 278 rounds on the 17 line, and the GPU turned out not to be the problem.**
With the GPU actually rendering (`fix219`: 44 frames over 288 s), the stop-frame was in the
compositor, not the driver or the hardware:

- **GMEM window 3 MiB → 1.5 MiB** is the one clean single-variable fix: `use-after-unmap` faults
  7 → 0, frames 1 → 3, `span=17f000`.
- **The "spinning kernel thread" is the idle thread** — the box stalls together, it does not wedge
  on a lock (`C=fffffff00732aab8` resolves to `_idle_thread`).
- **SpringBoard's main thread sits in `SBHIconManager` initialisation** — that is where "no
  desktop" lands.
- **b3a8 and BGRA both appearing is a 10-bit panel** (`csc-10bit`): the render server gives this
  panel 10-bit and gives sheng 8-bit.
- The `frames.trace` that "was never written" had not been flushed — `fsync` every 8 rounds makes
  it complete.

Full page: `docs/GPU17-FINDINGS.md` (ten findings, each with a section reference, and a
falsification condition per finding). The round harness is `tools/muyu-autoloop.sh`; the judgement
rules are in `docs/AUTOLOOP.md` and `docs/OBSERVABILITY.md`.

**2026-11-29 — the half-float display path.** The render server picks `RGhA` half float for this
panel once a Metal device renders, and the framework's display driver converts it; the 533-line fork
here refused it. That path was grafted (`sheng-fb-half=<1|2>`) and compiles into
`fw/vendor_boot_halffloat.img`, 64,811,008 bytes, sha256 `30ab666a…` — **built, not flashed**.

**Flashing it would not test the graft.** This image has no GPU path at all:
`CONFIG_XNU_NATIVE_ADRENO` is off, the board carries no `gpu-*` boot arguments, and there is no
Metal plugin bundle, so the display is the CPU-composed `offline-legacy-gop` path. The render
server only presents `RGhA` **once a Metal device renders** — without one, no half-float frame ever
arrives and the new code is a no-op. Exercising it needs the GPU stack: the Adreno driver enabled,
the campaign's `gpu-power`/`fb-gpu`/`gpu-metal` arguments, and the `NativeAdrenoMetal` plugin
packed by `scripts/make-gpu-addon.py`. That is the image worth building next, and the rest of the
framework driver (`dpu-scanout`, `vsync-fixed`, fences) belongs in the same push.

Register-level material from the first campaign, still accurate:

- `docs/GPU-CLIFFS-MMIO.md` — the cliffs register map (this SoC is **not** register compatible with
  SM8550/SM8650; the devicetree node names are leftovers).
- `docs/GPU-GMU-MAP.md` — the GMU platform description derived from the device DTB.
- `docs/GPU-PROBE-RUNBOOK.md` — probe modes 1–17, expected values, judgement trees.
- `docs/GPU-PORT.md` — the phased plan from that campaign.

Two facts worth keeping from it: the GMU firmware chip id is **`0x070b0000`** (recovered from the
CM3 image; the catalog-less formula gives `0x4303b000`, which the firmware rejects with
`FW_INIT_RESULT=0x901`), and the board OPP/BCM policy is generated from this device's own
downstream devicetree rather than another SKU's.

## Build and boot

The procedure is UniXNU's; this repository adds the board configuration and the device code under
`package/`, `drivers/`, `kits/muyu` and `patches/`. Paths, order and hard limits are stated once in
[`docs/OPERATIONS.md`](docs/OPERATIONS.md) — the commands below are the shape of a working first
build, not a substitute for it.

**A first build needs a bootstrap pass.** The archive list contains a step that wants
`build/native-prelink/native-owner-mobile-graphics-candidate.macho`, which only the prelink stage
produces, which only runs on an already linked kernel. `bootstrap_defconfig` breaks that: it carries
no archives, links a kernel on its own, and that kernel becomes the candidate. This is the sequence
`.github/workflows/build-kernel.yml` uses, and it is the only order that works from an empty `out/`.

```bash
cd UniXNU
python3 unixnu fetch -D ../UniXNU-muyu

# 1. bootstrap kernel, no archives, then its own prelink candidate
python3 unixnu defconfig bootstrap_defconfig -D ../UniXNU-muyu
python3 unixnu build kernel -D ../UniXNU-muyu --kernelcache out/ipsw/21H461/kernelcache.decompressed
mkdir -p out/muyu/tree/build/native-prelink out/muyu/tree/build/xnu-prelink
for name in native-owner-mobile-graphics-candidate native-owner-ufs-cpu-desktop-v9-hid-init-candidate; do
  cp out/muyu/kernel/kernel.macho out/muyu/tree/build/native-prelink/$name.macho
  cp out/muyu/kernel/kernel.json  out/muyu/tree/build/native-prelink/$name.json
  cp out/muyu/kernel/kernel.macho out/muyu/tree/build/xnu-prelink/$name.macho
  cp out/muyu/kernel/kernel.json  out/muyu/tree/build/xnu-prelink/$name.json
done

# 2. the real kernel
python3 unixnu defconfig muyu-userland_defconfig -D ../UniXNU-muyu
python3 unixnu build kernel -D ../UniXNU-muyu --kernelcache out/ipsw/21H461/kernelcache.decompressed

# 3. payload, boot image, flashable vendor_boot
python3 unixnu build payload -D ../UniXNU-muyu --kernel out/muyu/kernel/kernel.macho \
    --init-data --ipsw "$IPSW" --unique-chip-id 0000000000000001 --kernel-arg pmgr=2
python3 unixnu bootimg -D ../UniXNU-muyu --uefi ../uefi-muyu --dtb ../fw/stock/dtb_3.dtb
python3 ../UniXNU-muyu/scripts/patch-vendor-boot.py \
    --base ../fw/vendor_boot_17-frag.img \
    --payload out/muyu/payload/payload.img \
    --output ../fw/vendor_boot_halffloat.img
```

`muyu-userland_defconfig` requires real verified-root policies. For a build that only has to
compile, `configs/muyu-compile-check_defconfig` turns the owner cache off — **that image must not be
flashed** (`docs/OPERATIONS.md` ISSUE-1e).

Two host details cost hours and are recorded in `docs/OPERATIONS.md`: `python3` must be 3.11+
(macOS ships 3.9, under which the archive audits exit silently), and a stock Xcode SDK has no
`availability.pl`, so `prepare-xnu-source.py` teaches `make_symbol_aliasing.sh` the
`XNU_AVAILABILITY_PL` fallback.

**One patch directory per line.** `patches/xnu/` is the 17 line's device layer; `patches/xnu-27/`
carries the 27 line's `series`. Five of the 17-line patches no longer apply to the pinned XNU and
live in `patches/xnu/wip/stale-2026-11-29/` with the reason — they are kept for the diagnostics they
carry, not because they build.

**Every build carries a generated tag**, not a hand-typed `u` number — see
`docs/BUILD-NAMING.md`:

```bash
python3 scripts/build-tag.py next --purpose scr --note "what this round is for"
```

Two checks run on every push, plus the offline document check:

```bash
python3 scripts/audit-27-config.py                              # 27-line config hygiene
python3 ../UniXNU/scripts/porting-record.py check --device .    # 13 structured areas
python3 tools/muyu-verify.py                                    # links, hashes, doc agreement
```

Requirements: unlocked bootloader, a wall charger for the experiments, and a full stock ROM for
recovery. The iPadOS root image, the Data seed and the stock `vendor_boot` are **not** part of this
repository; `--init-data` regenerates the seed from the IPSW on a first installation, and
`fw/vendor_boot_17-frag.img` is a previously built vendor_boot usable as a patch base. The tag
`line-ipados-17` marks the 17-line tree as it stood on 2026-11-08 (`docs/IPADOS17-ARCHIVE.md`).

## Documentation

**If you are new here, read in this order:** `STATE.md` → `docs/OPERATIONS.md` (paths, commands,
order, hard limits) → `FAILURES.md` (symptom → cause, and the hypotheses already excluded) →
`REPRODUCE.md` (the inputs that are not in this repository) → `STATUS.md`.

| Document | What it covers |
| --- | --- |
| `STATE.md` | 30 lines: current line, blocker, next action, trusted hashes, the three readings that decide where a boot stopped, eight hard limits |
| `FAILURES.md` | every known symptom → cause → citation, plus the list of hypotheses already excluded |
| `REPRODUCE.md` | the Data seed, the owner trust cache, the vendor_boot base and the iPadOS root: how each is produced and the hash to check |
| `STATUS.md` | the hand-off: current device state, current blocker, next steps in order |
| `porting.toml` | 13 areas with status, findings, limits, next action and evidence |
| `docs/HANDOFF-2026-11-08.md` | the last session, reconstructed from artefacts when the narrative was missing |
| `docs/HANDOFF-2026-11-07.md` | ~4700 lines: 60 rounds of panel readouts and the reasoning between them |
| `docs/SCREEN-ONLY.md` | why USB and pstore are out, and the five-step re-plant of the 17-line screen stack |
| `docs/ABANDONED-CHANNELS.md` | the two removed log channels: what was measured, what was deleted, how to get it back |
| `docs/BUILD-NAMING.md` | the build tag scheme |
| `docs/GPU-PROBE-RUNBOOK.md` | probe modes 1–17, expected values, judgement trees |
| `docs/GPU-CLIFFS-MMIO.md` | the cliffs register map — this SoC is **not** register-compatible with SM8550/SM8650 |
| `docs/THERMAL-PORT.md`, `docs/TOUCH-PORT.md` | the peripheral ports that are still live |
| `docs/UKE-CODE-AUDIT.md`, `docs/UKE-FULL-WALKTHROUGH.md` | what the sibling SM7675 port (`UniXNU-uke`) has that this one lacks, and vice versa |
| `docs/AUTOLOOP.md` | the unattended round: flash, wait for the kernel to restart itself, pull 32 MiB from recovery, decode |
| `docs/DISPLAY-PORT-2026-11-29.md` | **porting-surface assessment** for lifting the display driver from 533 to 1,230 lines: headers and ABI match, but the 74 lines only this board has are the bring-up knowledge, and the 771 the framework adds are the scanout work |
| `docs/GPU-BASELINE-2026-11-29.md` | **the GPU material is text only now, so the old numbers and criteria do not carry over**: what is void, what still holds (source-level facts and method), and the three-step protocol for establishing a fresh baseline before any A/B |
| `docs/GPU-STACK-2026-11-29.md` | **what it would take to test the half-float path**: the four-stage dependency chain (mesa → Turnip → Rust bridge → plugin → addon), what already exists here and what does not, the machine-time estimate and the four risks |
| `docs/SIBLINGS-2026-11-29.md` | what the two sibling repositories have that this one does not: the display driver here is a 533-line fork of a 1,230-line framework file, and the boot arguments sheng runs are absent here |
| `docs/AUDIT-2026-11-29.md` | **document-by-document check**: which of the 60 markdown files are current, which are historical, and how each one is now labelled |
| **`docs/OPERATIONS.md`** | **the one authority for paths, commands, order and hard limits**; every "run this" defers to it, and it lists historical aliases so old notes still resolve |
| `docs/OBSERVABILITY.md` | **which channel is primary**: automatic log reading through the 32 MiB window in userdata, not photographs; what the panel is still for, and how that squares with the 2026-11-08 "panel only" decision |
| `docs/EVIDENCE-INDEX.md` | where each key reading (`MUYU COLD`, `MUYU BEAT`, `launchd SIGKILL`, `offline scratch Data mount failed`, ...) appears in the docs, 21 kinds over 246 hits |
| `docs/PROVENANCE.md` | where every recovered file came from, with an evidence grade (device-measured / verbatim original / distilled) and a checksum list: `shasum -a 256 -c docs/PROVENANCE.sha256` |
| `tools/muyu-verify.py` | offline self-check: do the links resolve, are `tools/` and `tools/original/` identical, is every history file registered, do quoted hashes match |
| `docs/CONSISTENCY-2026-11-29.md` | **read this before trusting any status line**: ten places where these documents disagreed, which is newer, and what was corrected — including a wrong claim of my own about a prelink "cycle" |
| `docs/RECOVERY-2026-11-29.md` | how this repository's missing history was recovered after the working tree was deleted: which local client stores hold `Write`/`Edit`/`Read` content, the recipes, and what could not be recovered |
| `docs/GPU17-FINDINGS.md` | **one page** on the 17-line GPU campaign: ten decisive findings with section references, and a per-round index |
| `docs/history/` | the hand-offs the repository did not keep: 2026-10-25 → 11-04, plus three reconstructions of the 17-line GPU record |

## Tools

`tools/` holds what makes a round cheap. `muyu-flash-mode.sh` is the only supported way to
flash this board; `muyu-preflight.sh` checks the four inputs before a flash;
`muyu-autoloop.sh` runs one round unattended and pulls the log;
`muyu-collect.sh` does the same for a device that hung; `muyu-round-report.py` turns one
round's msgbuf into a timeline; `muyu-boot-census.sh` measures boot determinism.

The loop scripts are **the originals**, recovered word for word from the tool-call traces of
the sessions that wrote them; `tools/original/` keeps a second copy.

## Hardware data

- SM8635 "cliffs", 12 GB RAM (device dependent), UFS, 4 KiB pages.
- Display 1840×2880; Novatek `NVT-ts-spi` on GENI SPI `0xa90000`.
- GPU: Adreno 735, `qcom,adreno-gpu-gen7-11-0`, GMU `gen71100` firmware.
- `userdata` is the iPadOS root; the Android user data is gone.

## Safety

This is an experimental port on a device with an unlocked bootloader. It has no
thermal management and no DVFS; long experiments raise the temperature. Read
`AGENTS.md` in the upstream workspace before flashing anything: it lists the
operations that have previously bricked or wedged this tablet.

## License

Same license as UniXNU (BSD-2-Clause-Patent), see `LICENSE`.
