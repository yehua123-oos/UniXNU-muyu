# UniXNU-muyu

Device repository for running [UniXNU](https://github.com/UniXNU/UniXNU) on the
**Xiaomi Pad 7 Pro** (codename `muyu`, Qualcomm SM8635 "cliffs", Adreno 735).

Two OS lines live here, both with an iPadOS root on `userdata`. The repository has one official
identity — the 27 line, format 2 — and the 17 line is preserved intact at a tag:

| Line | Where | State |
| --- | --- | --- |
| iPadOS **27.0.1** (24A446) | `board.toml` (format 2, `schema_version = 2`) | main line — userland runs from the shared cache; blocked on dyld's slide |
| iPadOS **17.7.11** (21H461) | tag `line-ipados-17` (format 1 board) | fallback — boots to the desktop, ~1.4 fps; GPU paused |

**Start with [`STATUS.md`](STATUS.md)** — it is the hand-off, and it says what is currently
on the tablet, which is not what either line's progress suggests.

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
| Display | works, CPU-composed framebuffer (~1.4 fps on the 17 line) |
| Input | physical buttons and the Novatek touch controller as native IOServices |
| GPU | **Adreno 735 GMU cold-starts and completes the full HFI startup** (2026-10-30); no CP/Metal yet — paused 2026-11-02 |
| Diagnostics | **panel only** since 2026-11-08: the USB debug console and the Linux/pstore reader are both out — and their code was deleted the same day (`docs/ABANDONED-CHANNELS.md`) |
| Thermal / DVFS | not implemented on either line; one read-only TSENS survey is written and has never been run |

Two things are tracked outside this table because they change every session: the flashed state of
the device and the current blocker. Both are in [`STATUS.md`](STATUS.md), and the per-area
evidence is in [`porting.toml`](porting.toml) — 13 areas, each with its status, findings and next
action.

### 27 line: the current blocker

dyld never requests a slide, so threaded pointers inside shared-cache pages are never rebased and
the first job that touches one dies. The shared-cache chain itself is done (16 KiB pager, 47-bit
`T0SZ_USER`, `map_with_linking_np` page-size fix); the evidence is in
`docs/HANDOFF-2026-11-07.md` §12 and the panel readouts transcribed in
`docs/HANDOFF-2026-11-08.md`.


## GPU

GPU work is **paused** (2026-11-02, maintainer's decision) in favour of getting the 27 line's
userland up. Everything below was hardware-verified before the pause, and the whole chain is kept
so it does not have to be re-derived:

- `docs/GPU-CLIFFS-MMIO.md` — the cliffs register map (this SoC is **not** register
  compatible with SM8550/SM8650; the devicetree node names are leftovers).
- `docs/GPU-GMU-MAP.md` — the GMU platform description derived from the device DTB.
- `docs/GPU-PROBE-RUNBOOK.md` — probe modes 1–17, expected values and judgement trees.
- `docs/GPU-PORT.md` — the phased plan and what is still missing.

Milestones reached on hardware:

1. CX power domain and the GPUCC clock tree (modes 4–6).
2. GPU SMMU identity and the GMU's stage-1 SMMU context (mode 9).
3. The five GMU memory blocks and the A735 firmware staged with its SHA verified (modes 7–8).
4. **GMU cold start + full HFI startup**: `cold=0 ph=7 proto=0 fw=0x00000100 hfi=0x00000001`
   (mode 11, 2026-10-30; the HFI startup's seven commands are acknowledged by the firmware).

Two facts worth keeping:

- The GMU firmware chip id is **`0x070b0000`**, recovered from the CM3 image itself
  (it compares the `GMU_GENERAL_10` mirror against that literal). The catalog-less
  formula gives `0x4303b000`, which the firmware rejects (`FW_INIT_RESULT=0x901`).
- The board OPP/BCM policy is generated from the device's own downstream devicetree
  (`qcom,gpu-pwrup-levels`-style nodes), not from another SKU.

Known blocker: GX rail power-up. `gpu_cc_gx_gdsc`'s parent supply is the RPMh ARC
voter `pm_v6c_s6_gfx_voter_level`; this port does not drive the RSC yet, so
`CFG_GDSCR.POWER_UP_COMPLETE` never sets.

## Build and boot

The build and flashing procedures are the UniXNU ones; this repository only adds the
board configuration and the device code under `package/`, `drivers/`, `kits/muyu` and
`patches/`. Two things to know before the first build:

**`unixnu` reads `board.toml`, and this repository has exactly one.** It is the 27 line's format 2
board; a build starts from a clean checkout with no file to copy first. The 17 line is a tag, not a
second board — take it out in a separate worktree when you need that image:

```bash
git worktree add ../UniXNU-muyu-17 line-ipados-17   # the 17 line, format 1 board inside
```

**One patch directory per line.** `patches/xnu-27/` is the current board's device layer and carries
its own `series`, which is nothing but the listing of that directory — a format 2 board writes the
list down instead of globbing. `patches/xnu/` is the 17 line's device layer, kept so the tag builds;
the board no longer names it, so nothing from it reaches a 27-line kernel. The framework layers
(arch, soc, os) are referenced by prefix, never copied in. Keep them apart in both directions: a
27-line patch in `patches/xnu/` would be applied to a 17-line kernel, and a 17-line patch moved out
of it disappears from that kernel, both silently.

**Every build carries a generated tag** (`27-scr-1108a`), not a hand-typed `u` number — the tags
are written into 23 separate `printf`s historically, which is why a u155 image once reported
u151. See `docs/BUILD-NAMING.md`:

```bash
python3 scripts/build-tag.py next --purpose scr --note "what this round is for"
```

Then build. One framework checkout (`UniXNU`), and the output directory is the resolver's —
`out/muyu/<os_profile>/<config>/`:

```bash
cd UniXNU && python3 unixnu defconfig muyu-userland_defconfig -D ../UniXNU-muyu
python3 unixnu build kernel -D ../UniXNU-muyu \
    --kernelcache out/ipsw/24A446/kernelcache.decompressed
python3 unixnu build payload -D ../UniXNU-muyu \
    --kernel out/muyu/ipados-27.0.1-24A446/muyu-userland/kernel/kernel.macho \
    --unique-chip-id 0000000000000001 --owner-trust-cache /tmp/muyu-static-system.bundle \
    --data-ramdisk ../fw/data-seed/muyu-data-200g.dbr
python3 ../UniXNU-muyu/scripts/patch-vendor-boot.py --base ../fw/vendor_boot_lite.img \
    --payload out/muyu/ipados-27.0.1-24A446/muyu-userland/payload/payload.img \
    --output ../fw/vendor_boot_muyu.img
```

Before trusting a 27-line build, run the hygiene gate. It exists because this line was carried by
many agents in sequence and the damage is quiet: a series file that was never committed (the build
then refuses to start — this repo could not build its own 27 line until 2026-11-08), a defconfig
that does not exist (the build falls back), a device patch that sits next to its series but is not
listed in it (it never gets applied), a patch of the other line sitting in this line's directory
(the 17 line globs `patches/xnu/*.patch`, so it applies whatever is in there), a boot argument
nothing parses (the option does nothing). `STATUS.md` lists what each check catches:

```bash
python3 scripts/audit-27-config.py          # exit 1 on a disconnect
```

Two official checks run on every push as well:

```bash
python3 ../UniXNU/scripts/porting-record.py check --device .   # 13 structured areas
```

`.github/workflows/porting-record.yml` runs the same command in CI. The board is format 2 and the
record matches it, which is what the device catalog reads to publish a record page instead of a
bare repository link.

The 17 line is archived (tag `line-ipados-17`); `docs/IPADOS17-ARCHIVE.md` has its build commands and
what would bring it back into `board.toml`.

Requirements: unlocked bootloader, a wall charger for the experiments, and a full
stock ROM for recovery. The iPadOS root image is **not** part of this repository.

## Documentation

**If you are new here, read in this order:** `STATE.md` (30 lines) → `FAILURES.md`
(symptom → cause, and the hypotheses already excluded) → `REPRODUCE.md` (the four inputs
that are not in this repository) → `STATUS.md`.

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
| `docs/SIBLINGS-2026-11-29.md` | what the two sibling repositories have that this one does not: the display driver here is a 533-line fork of a 1,230-line framework file, and the boot arguments sheng runs are absent here |
| `docs/AUDIT-2026-11-29.md` | **document-by-document check**: which of the 60 markdown files are current, which are historical, and how each one is now labelled |
| **`docs/OPERATIONS.md`** | **the one authority for paths, commands, order and hard limits**; every "run this" defers to it, and it lists historical aliases so old notes still resolve |
| `docs/OBSERVABILITY.md` | **which channel is primary**: automatic log reading through the 32 MiB window in userdata, not photographs; what the panel is still for, and how that squares with the 2026-11-08 "panel only" decision |
| `docs/EVIDENCE-INDEX.md` | where each key reading (`MUYU COLD`, `MUYU BEAT`, `launchd SIGKILL`, `offline scratch Data mount failed`, ...) appears in the docs, 21 kinds over 246 hits |
| `docs/PROVENANCE.md` | where every recovered file came from, with an evidence grade (device-measured / verbatim original / distilled) and a checksum list: `shasum -a 256 -c docs/PROVENANCE.sha256` |
| `tools/muyu-verify.py` | offline self-check: do the links resolve, are `tools/` and `tools/original/` identical, is every history file registered, do quoted hashes match |
| `docs/CONSISTENCY-2026-11-29.md` | **read this before trusting any status line**: six places where these documents disagree, which one is newer, and what was corrected |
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
