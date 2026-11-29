# Status and how to continue

**Last updated:** 2026-11-29 · **Device:** Xiaomi Pad 7 Pro (`muyu`, SM8635 "cliffs", Adreno 735)
**Lines in flight:** iPadOS 17.7.11 (21H461) — **main line** since 2026-11-29 · iPadOS 27.0.1 (24A446) — paused, board kept in `board.27.toml`
**Ledger:** `porting.toml` — 13 areas, every status backed by a citation

**New here? Read `STATE.md`, then `docs/OPERATIONS.md` (paths, commands, order, hard limits),
then `FAILURES.md` before touching anything, and `REPRODUCE.md` before building.** This file is the
per-line status; those are the entry points that keep a fresh reader (human or AI) from starting at
the wrong place.

The hand-off documents are:

| Document | Why |
| --- | --- |
| `docs/HANDOFF-2026-11-08.md` | the last session: eight rebuilt rounds reconstructed from artefacts, and the restore to stock |
| `docs/SCREEN-ONLY.md` | the 2026-11-08 decision that removed the two real-time channels; the panel is what is left of those, not the only way to observe |
| `docs/BUILD-NAMING.md` | how builds are named and tagged from now on |
| `porting.toml` | per-area state, findings, limits and the next action for each |

## Where the device is right now

Stock `boot` / `vendor_boot` / `recovery` were flashed back at **2026-11-08 16:18** (local) and
nothing has been flashed since. Why is not recorded — `docs/HANDOFF-2026-11-08.md` §7 marks it
`unknown`, and it is the one open question in that file.

Nothing has been verified on the tablet after that restore. `userdata` still holds the iPadOS
root, so stock Android has no valid data partition to mount: treat the device as **parked**, not
recovered. Continuing means flashing a matched `boot` + `vendor_boot` pair for the same build to
slot a (see *Build and flash*).

## The two lines

| Line | Reaches | State |
| --- | --- | --- |
| **17.7.11 (21H461)** — **main** | the desktop, CPU-composed at ~1.4 fps; touch works | the display path's half-float graft is built into `fw/vendor_boot_halffloat.img` (2026-11-29) but **not flashed**; the compositor stop-frame, the rest of the display driver and thermal remain |
| **27.0.1 (24A446)** — paused | launchd runs boot tasks; `apfs` mounts `SystemCryptex`; the owner cache enumerates `dyld_shared_cache_arm64e` | dyld never requests a slide, so threaded pointers inside cache pages are never rebased — and the 24A446 OS/SystemOS images are not in this repository, so it cannot be built here |

The 17 line became the main line on 2026-11-29 because it is the only one that has reached a
working userland on this kernel and this panel. The 27 line's board is preserved whole in
`board.27.toml`; its device patches stay in `patches/xnu-27/`.

## An unrecorded stretch: 2026-11-11 → 11-22 (GPU)

Between this file's last update (2026-11-08) and today, roughly **278 GPU rounds (fix10 → fix307)**
ran on the 17 line. **They were never committed here** — the notes lived in a separate assistant's
cloud workspace, and the local tree was deleted on 2026-11-28 before they could be copied in.

What is known from the recovered index (`docs/history/SYNTHESIS-2026-11-29.md` §2, and the local
reconstruction `~/pad7pro-xnu/gpu/GPU-DEBUG-INDEX.md`):

| Round | Finding |
| --- | --- |
| fix15 | SpringBoard hit `45086 wakes / 37 s` because that build had **no Metal device** — it was software-rasterising |
| fix102–157 | The pixel-tracking campaign: RB MRT0 / UCHE / canary / SMMU StreamID. **fix157 (§69.125) declared the GPU link closed** |
| fix239 | The 14th submit never retired, and **hangCheck was blind to it** |
| fix266 | Disabling all 21 lite jobs still did not reach the desktop; the stop moved **from the XPC ring to the GPU render stack** |

**Until the original 993 KB `GPU-HANDOFF.md` is downloaded and committed, treat this table as a
pointer, not as the record.** Do not re-derive GPU conclusions from it.

## 27 line: what works

The shared-cache chain took roughly thirty rounds and four real fixes; they are the expensive
part of this port, so they are listed rather than summarised:

1. **`map_with_linking_np` rejected 16 KiB device pages** — the kernel compared
   `mwli_page_size != PAGE_SIZE`; the uke port compares `!= 4 * PAGE_SIZE`. (u91)
2. **dyld pager fixups at 16 KiB** — `vm_dyld_pager.c` carried over from uke: `seg->page_size`,
   `page_shift`, whole-page assembly, key 0 signed as well. (u92)
3. **`T0SZ_USER` at 47 bits** — the turn: the pager went 63 → 822 pages, `mwl` calls 1 → 24,
   and launchd started running boot tasks. (u98)
4. **Chain traversal verified correct**: `rb` from 21.7 k to 370 k rebases, `slid_error=0`. (u95/u101)

The 14:36 panel readout on u155 (transcribed in `docs/HANDOFF-2026-11-08.md` §5) shows the
further of the two: `apfs` mounting `SystemCryptex` on pid 1's request, owner cache walking the
dyld shared-cache file list. The kernel main line has been in userland for a while — the
diagnostic USB never was a prerequisite for that.

## 27 line: the current blocker

**dyld does not ask for a slide.** Cache pages therefore keep unresolved threaded pointers and
the first job that touches one dies. The last build (`kernel/kernel.json`, 16:13) also reports
`loadable=false` with `IOHIDFamily` missing — and u159 was flashed anyway. That decision is
recorded as a finding in `porting.toml` under `configuration`, because nobody wrote down why.

Two facts that bound the search: `-disable_aslr` is still in the live config (the uke line does
not use it, and it has not been re-tested without), and `DoNotUseSEP` from the `is-qian` fork is
still unwired (`[payload.adt] filesystems = false`) — without it an unencrypted Data-role volume
is refused once `/private/var` has to be mounted for real.

## 17 line: what works, and where it stopped

| Area | State |
| --- | --- |
| UEFI (`fastboot boot`), UniXNU menu, payload from `vendor_boot` | works |
| XNU → BSD init → iPadOS desktop | works |
| Display | works, CPU-composed (~1.4 fps) |
| Physical buttons, Novatek touch (`muyu-touch-drv=1`) | works (native IOService) |
| GPU: CX power, GPUCC clock tree, GPU SMMU | works (hardware-verified) |
| GPU: GMU cold start + full HFI startup | **works** (2026-10-30, `cold=0 ph=7 proto=0`) |
| GPU: GX rail, CP, command submission, Metal | renders on the 17 line (44 frames / 288 s in `fix219`); the stop-frame is in the **compositor**, not here. `dpu-scanout`/`vsync-fixed`/fences from the framework driver are still out |
| GPU: half-float surfaces (`RGhA`) | grafted 2026-11-29 (`sheng-fb-half`), in `fw/vendor_boot_halffloat.img`; not flashed |
| Thermal sensors (TSENS) | survey written and built (`muyu-thermal=<n>`); **never run on the device** |
| Thermal policy, DVFS, watchdog | **not implemented** |

**Correction (2026-11-29).** The GX-rail paragraph that used to be here was the 2026-10-30
position. The 11-13 → 11-19 campaign ran 278 rounds with the GPU actually rendering, so the rail
is no longer the blocker: `fix219` drew 44 frames over 288 s, and the stop-frame sits in
CoreAnimation/backboardd, with SpringBoard's main thread in `SBHIconManager`. What that campaign
did establish is on one page — `docs/GPU17-FINDINGS.md`: GMEM 3 MiB → 1.5 MiB is the one clean
fix (faults 7 → 0, frames 1 → 3), the "spinning thread" is `_idle_thread`, and the b3a8/BGRA mix is
this panel's 10-bit `csc-10bit`.

The 2026-10-30 register work is still accurate and still useful: `gpu_cc_gx_gdsc` is a support-cfg
GDSC whose parent is the RPMh ARC voter `pm_v6c_s6_gfx_voter_level`, the CPU-side RSC sender is
`package/MuyuRpmhRsc.{h,c}` (probe mode 17, host-tested), and nine register tables plus probe modes
1–17 remain in `docs/GPU-PROBE-RUNBOOK.md`.

## Diagnostics: automatic log reading is primary, the panel is secondary

**Correction (2026-11-29).** The 2026-11-08 decision removed the two *real-time* channels; it did
not make the panel the only way to observe. The **after-the-fact** channel — recovery pulls a
32 MiB window out of `userdata` and decodes it (`tools/muyu-autoloop.sh`) — was never removed, and
it carried every round of the 11-13 → 11-19 GPU work. The panel remains for what only exists on
screen for a few seconds. See `docs/OBSERVABILITY.md`.

Decided 2026-11-08 (`docs/SCREEN-ONLY.md`):

- **USB CDC ACM — abandoned.** About 29 rounds (u128–u159). `DEPCFG` is accepted and never
  starts executing; the UTMI/eUSB2 PHY appears to sit in suspend. Ordered SUSPHY clears after
  endpoint commands came too late.
- **Linux init_boot + pstore — built, never flashed, now shelved.** v1's hand-rolled boot header
  was rejected by ABL at 14:59; v3/v4 use the stock `init_boot` header and read ramoops at
  `0xa7000000`. v1–v4 appear in no ledger line at all.
- **Panel — device-verified, and the only *real-time* channel that has produced conclusions.** The after-the-fact window (32 MiB, recovery) is what the round-by-round work uses.

**Both dead channels were then removed, not just declared dead** (2026-11-08, `docs/ABANDONED-CHANNELS.md`):
the CDC ACM driver and its protocol header, the 17-line `MuyuUsbDebug.c` copy, the whole
`package/linux-log/` reader, both packer scripts, the `zzzzzzzzzzz-muyu-debug.patch` that registered
`muyu_usb.c`/`muyu_pstore.c`, the `libMuyuUsbDebug.a` force-load hook and the `-DXNU_MUYU_USB=1`
define in the legacy build, the three `muyu_usb*` boot arguments in both board files, and the last
copy of `muyu_usb_debug.c` inside the wip screen patch (its `files.arm64` registration went with it).
What deliberately survives: `muyu_debug.c`/`muyu_log_ring.h` (the console ring the panel uses), the
guarded `weak` hooks in `muyu_vc_status_paint()`, and the dated handoff narratives. Note that
`"sheng-log=1"` is **not** part of this removal — it is implemented by `package/BootLog.c` +
`package/BravearkLastLog.c`, not by the deleted `muyu_pstore.c`.

Everything the screen needs already exists on the 17 line: a single-source build tag, automatic
page rotation, previous-panic replay, crash-report painting, a watchdog. It was lost on the 27
line at the link and config layer — its `kernel.macho` keeps only `_boot_progress_poll`/`_tag`,
no `STACK64`, and 25 bootargs against the 17 line's 68. `docs/SCREEN-ONLY.md` §4 is a five-step
re-plant, not a rewrite.

## Build and flash

**One board file, and it is the 17 line.** `unixnu` reads `<device>/board.toml`; since 2026-11-29
that is the 17 line, and the 27 line's board sits beside it:

| File | Schema | Line |
| --- | --- | --- |
| `board.toml` | 1 | 21H461 — **the main line** |
| `board.27.toml` | 2, `schema_version = 2`, four-layer series | 24A446 — paused; copy it over `board.toml` to build that line |
| tag `line-ipados-17` | 1, dated 2026-11-08 | the 17 line as it stood on that date |

A 27-line build is `cp board.27.toml board.toml` plus the 27-line `unixnu.lock`, and it needs the
24A446 OS/SystemOS images, which this repository does not carry. The 17-line commands are the ones
in `docs/OPERATIONS.md`, and a first build must start with the `bootstrap_defconfig` pass so the
prelink candidate exists — `README.md` shows the loop.

Builds are tagged `<line>-<purpose>-<MMDD><letter>` — `17-scr-1129a` for the current line. The tag is generated, not
typed into `printf`s (that is how a u155 image once read u151):

```bash
python3 scripts/build-tag.py next --purpose scr --note "what this round is for"
python3 scripts/build-tag.py show        # the tag this build will carry
```

Then the steps, with the 21H461 kernelcache. One framework checkout (the merged `UniXNU`), and the
output directory is the resolver's — `out/muyu/` for a format 1 board:

```bash
cd UniXNU && python3 unixnu build kernel -D ../UniXNU-muyu \
    --kernelcache out/ipsw/21H461/kernelcache.decompressed
python3 unixnu build payload -D ../UniXNU-muyu \
    --kernel out/muyu/kernel/kernel.macho \
    --init-data --ipsw ../fw/iPad_Pro_HFR_17.7.11_21H461_Restore.ipsw \
    --unique-chip-id 0000000000000001 --kernel-arg pmgr=2
python3 unixnu bootimg -D ../UniXNU-muyu --uefi ../uefi-muyu --dtb ../fw/stock/dtb_3.dtb
python3 ../UniXNU-muyu/scripts/build-tag.py check out/muyu/kernel/kernel.macho
```

`vendor_boot` is assembled by `scripts/patch-vendor-boot.py` from a base image; the full sequence,
including the `set_active a` and the pair-flashing rule, is in `docs/OPERATIONS.md`. The stock base
is not in the repository, but `fw/vendor_boot_17-frag.img` (a 11-22 build) works as one, and that
is how `fw/vendor_boot_halffloat.img` was produced on 2026-11-29 (64,811,008 bytes, sha256
`30ab666a…`) — **built, not flashed**.

## Keeping the 27 line clean

This line was carried by many agents in sequence, so the failure mode is never a build error — it
is a silent disconnect: a series file that was declared but never committed, a defconfig that does
not exist, a boot argument whose parser was renamed or never committed. All of it builds fine and
all of it does nothing. `scripts/audit-27-config.py` checks for exactly those:

```bash
python3 scripts/audit-27-config.py          # exit 1 on any disconnect
```

What it enforces, and why each one earns its place:

| Check | The fault it catches |
| --- | --- |
| all four `patch_series` layers resolve | a series that does not exist (the build stops dead) and a layer pointing at nothing |
| `patches/xnu-27/series` == its directory, in filename order | a device patch present but never applied, or a series entry whose file is gone |
| `patches/xnu/` and `patches/xnu-27/` do not overlap | one line's patch being applied to the other — the 17 line globs its directory, so it takes whatever is in there |
| the applied set has no duplicates | the same patch reached through two layers (`patches.py` raises) |
| `kernel.defconfig` exists in `configs/` | a build silently falling back to another config |
| every `kernel_args` entry has a parser (this repo, the framework, or a justified XNU-native list) | the inert-option class of bug |
| `device:` / `scripts/` / `kits/` references resolve, here or in a framework checkout | paths to files deleted three hand-overs ago |
| no live mention of the 2026-11-08 removals | dangling references to the removed USB/Linux channels |
| wip patch copies == `drivers/MuyuDebug/` | two copies of one driver drifting apart |
| the soc layer resolves through `[board] soc_source` + `feeds.toml`, not by globbing a sibling repo | an audit that counts patches from a different SoC repository than the build uses |
| the audit's patch count equals `unixnu status --json` | the re-implementation above drifting away from the framework it models |

State at 2026-11-08 23:05: **13 ok, 9 external, 0 fail, 33 kernel_args, 74 patches** (the framework
resolver agrees: 74, soc `UniXNU-sm7675-common-01e86595`).

### The patch structure is the 17 line's, not a list somebody maintained

A `schema_version 1` board (the 17 line's `board.toml`) never names a series: the build script
globs `patches/xnu/*.patch` and `kits/XnuPrelink/patches/*.patch` and applies them in filename
order. **The directory is the series.** A `schema_version 2` board has to write the list down, so
the 27 line keeps the same rule in a form the framework can read:

```
board.toml
  arch:patches/xnu/series        64   UniXNU/profiles/arch/arm64e/…
  soc:patches/xnu-12377/series    2   UniXNU-sm7675-common/…  (sheng-platform-power, native-smp-secondary)
  os:patches/xnu/series           4   UniXNU/profiles/os/ipados-27.0.1-24A446/…
  device:patches/xnu-27/series    4   this repository
                                  ──
                                  74
```

The soc row used to say `UniXNU-sm8635-common` and 1 patch: the board has always selected
`sm7675`, and the audit was counting a sibling repository by glob instead of reading
`soc_source`. It reads `feeds.toml` now, and the number agrees with the resolver.

`patches/xnu-27/series` is nothing but the listing of `patches/xnu-27/`, in filename order — the
same shape as `UniXNU-uke`, and the audit fails if the two ever disagree. Nothing from another
layer is copied in: an earlier version of this file pasted 67 framework patches in as absolute
paths, which is exactly how it drifted out of step with the framework without anyone noticing.

**Two directories, but one live.** `patches/xnu-27/` is the board's device layer (4 patches).
`patches/xnu/` is the 17 line's (16 patches: video console, last-panic replay, watchdog policy,
hold-reboot, the launchd traces) and is kept so tag `line-ipados-17` builds; the board names it
nowhere, and the audit fails if a file appears in both. The direction that used to bite — a 27-line
patch parked in `patches/xnu/` applied to a 17-line kernel, or a 17-line patch moved out of it and
silently dropped — cannot happen with the 17 line archived.

**Against u159: 74 patches instead of 72.** Two additions, both real: `arm64e-threaded-starts.patch`
(the arch layer has carried it since and the pasted list missed it) and
`native-smp-secondary.patch` (the SM7675 SoC layer's second patch, absent from the 1-patch sm8635
checkout the old count came from).

The rest of the cleanup: the `configs/muyu-27_defconfig` reference now points at the
`muyu-userland_defconfig` the board actually names, and four inert arguments
(`native-source-storage`, `-bravearkdeferredconsole`, `muyu-ignition-trace`,
`braveark-hold-reboot`) became comments with the reason and the real name attached.

**`braveark-hold-reboot` is the one to notice.** It was live on the 17 line (u88 parked on its
panic screen), and on the 27 line it does nothing: its two patches live in `patches/xnu/`, which
this line does not read. So a 27-line panic reboots and the panel loses the text — the single
thing a panel-only channel cannot afford. Wiring those two patches in (they are a pair) is the
first item of the screen re-plant.

The framework deviation recorded here earlier is closed: `UniXNU` is now the one checkout. It was
unshallowed, merged onto upstream `f924843`, and the eight 27-line commits that had only ever
existed in the second clone were merged in on top, so the same series cannot build two different
kernels depending on which directory you `cd` into.

## Next steps, in order

1. **Flash `fw/vendor_boot_halffloat.img` and read one round.** It carries the half-float surface
   path (`sheng-fb-half`). Judge it on `MUYU FBW`'s frame count rising above the 1–3 it
   stalls at, and on `SWAPT` no longer showing `offered>0, delivered=0`. `tools/muyu-autoloop.sh`
   does the round unattended; the four readings to check are listed in `docs/DISPLAY-PORT-2026-11-29.md`.
2. **If the panel keeps a picture, lift the rest of the display driver** — `dpu-scanout`,
   `vsync-fixed` and the fence machinery — following the same porting-surface note. If it does not,
   the 533-line file is one `git checkout` away.
3. **Then the compositor.** The GPU renders; CoreAnimation/backboardd stop offering frames, and
   SpringBoard's main thread sits in `SBHIconManager`. `docs/GPU17-FINDINGS.md` carries the ten
   findings and, for each, the reading that would retire it.
4. **Thermal is unaddressed on both lines.** No zone, no DVFS, `wdt=-1`: the tablet cannot protect
   itself from sustained load. One read-only survey flash (`muyu-thermal=2`) settles whether the
   sensors are readable at all.
5. **The 27 line stays paused** until its OS/SystemOS images are supplied; its blocker is recorded
   below and in `docs/HANDOFF-2026-11-07.md` §12.

## The 27 line, for when it comes back

dyld never requests a slide, so threaded pointers inside shared-cache pages are never rebased and
the first job that touches one dies. The shared-cache chain itself is done (16 KiB pager, 47-bit
`T0SZ_USER`, `map_with_linking_np` page-size fix); the evidence is in `docs/HANDOFF-2026-11-07.md`
§12 and the panel readouts transcribed in `docs/HANDOFF-2026-11-08.md`.

## Hard limits to know

- No thermal management and no DVFS; long experiments heat the tablet.
- `memory` is `unknown` in `porting.toml` on purpose — there is no citable evidence yet, so it is
  not promoted to `implemented`.
- `ShengGmu.c`'s poll caps a single wait at 10 ms; the A735 firmware finishes well inside it.
- ACD and IFPC are off (they need AOSS/ACD and power-collapse prerequisites).
- GPLL0's GPU vote (GCC `0x52000` bit 15/16) does not stick; the GMU uses PLL1, so it only
  matters for hub/axi votes.

## Where things live

| Path | What |
| --- | --- |
| `fw/` | 353 images, including `fw/stock/` (the restore set) and the `vendor_boot_27-u1xx.img` series |
| `logs/flash-ledger.tsv` | 2651 lines: every flash, its sha256, and what was on screen |
| `logs/*.jpg` | panel photographs — the primary evidence of the whole project |
| `docs/` | 21 documents; `HANDOFF-2026-11-0{7,8}.md` are the two long ones |
| `drivers/MuyuDebug/` | the screen/USB sources, rescued out of `.cache/xnu-work` on 2026-11-08 |
| `patches/xnu/wip/` | `muyu-screen-wip-20261108.patch` — the full diff those sources came from, not yet split |
| `/tmp/spike27` and `/tmp/spike27-out` | the temp tree the 27 line was built from before 2026-11-08; no longer an input, kept only because its logs are cited |

## Syncing this repository

Two remotes: `muyu` → `yehua123-oos/UniXNU-muyu` (tracked by `main`), `origin` →
`tattwamashi/UniXNU-braveark` (the upstream this port derives from). Push goes to `muyu`:

```bash
git -c credential.helper=osxkeychain push muyu main
```

The credential lives in the macOS login keychain (`github.com`, account `yehua123-oos`). Note
that the 2026-11-07 handoff (§12.7) records a token being echoed in a session and recommends
revoking it — if that was done, store a fresh one before pushing.

## If you want to take over

Open an issue on this repository. Everything needed to reproduce the state is here: the register
tables, the probe modes, the generator scripts and their checks, the flashed-image hashes, the
photographs, and the reasoning behind each decision — including the ones that turned out wrong.
