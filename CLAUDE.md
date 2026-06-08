# CLAUDE.md

Guidance for Claude Code (and other AI assistants) working in this repository.

## Repository Overview

This repo (`bcm11-deploy`) contains the **Dell HPC Delivery — BCM 11.x Install
Package**: an interactive, prompt-driven Bash deployment toolkit that
provisions NVIDIA Base Command Manager (BCM) 11.x HPC clusters on Dell
PowerEdge hardware. It supports RHEL/Rocky 9 and Ubuntu 22.04+, and replaces
the legacy menu-driven BCM 10.x install scripts.

This is **not an application codebase** — it's an operational deployment
package: one large orchestration script plus ~100 standalone
utility/benchmark/BIOS/RACADM scripts, shipped together with offline package
repos and BCM config templates. It is copied to and run as root on a BCM head
node, after `cmfirstboot` completes, against real hardware and a live cluster
manager (`cmsh`).

## Directory Layout

```
dell/
├── dell_bright_deployment.sh   # Main orchestration script — the heart of the repo (~3,200 lines)
├── README.md                   # Reference doc: sections, script inventory, design decisions
├── README!                     # Plain-text mirror of README.md — keep both in sync
├── Bright_install_tips         # Free-form field notes / cmsh & ipmitool command cookbook
├── sed_mac_manipulation.txt    # MAC-address sed snippets
├── scripts/                    # Deployment, benchmark, BIOS-tuning, and RACADM utility scripts
├── repo/                       # Offline RPM/DEB bundle shipped inside the tarball (read-only at deploy time)
│   └── common/                 # OS-agnostic binaries: HPL/STREAM, AMD zen4 tarballs, iDRACTools, ixgbe
├── repo-live/                  # Mutable cache the script downloads into / prunes old versions from
├── partitions/                 # BCM disk-partition XML templates (RAID0/RAID1/diskless/big-RAID0/etc.)
└── files/                      # Reference data: HPL .dat files, AMD zen4 scripts+inputs, GPU sample .dat, slurm/MPI examples
```

Things worth knowing before navigating:
- `repo/` = data shipped with the tarball, read but never written by the
  deploy script. `repo-live/` = a cache the script populates at deploy time
  and prunes stale versions from (see `check_repo_live_component`).
- AMD Zen4 HPL scripts (`single-amd-zen4.sh`, `evaluate_hpl_singles_zen4.sh`,
  `evaluate_hpl_singles_zen5.sh`, etc.) live under `files/amd/zen4/`, **not**
  `scripts/` — even though `README.md`/`README!` list them in the `scripts/`
  benchmark-script tables.
- `README.md` and `README!` are two renderings (Markdown vs. plain text) of
  the same reference content — when you edit one, mirror the change in the
  other.

## The Deployment Script (`dell_bright_deployment.sh`)

This is the centerpiece: a library of helper functions plus 15 numbered,
independently runnable **sections** driven by a `SECTION_TABLE` array and a
`main()` dispatcher.

### Running it

```bash
bash dell_bright_deployment.sh         # run all 15 sections in order, prompting before each
bash dell_bright_deployment.sh -f 8    # start from section 8 (skip 1-7)
bash dell_bright_deployment.sh -s 11   # run only section 11
bash dell_bright_deployment.sh -l      # list sections
bash dell_bright_deployment.sh -h      # help
```

Sections 1–10 default to **Yes**; sections 11–15 (Slurm, network config, iDRAC
config, fail2ban, sshd hardening) default to **No** and must be explicitly
opted into — they're more site-specific / higher blast-radius.

### Conventions to follow when editing or extending the script

- **`set -uo pipefail`** is set at the top — undefined variables and pipeline
  failures are treated as errors. Don't write code that depends on unset
  variables or silently swallows pipeline failures.
- **All paths derive from `SCRIPT_DIR`** (resolved via `readlink -f "$0"`),
  with `SCRIPTS_DIR`, `FILES_DIR`, `REPO_DIR`, `REPO_LIVE_DIR` as derived
  globals. Never hardcode a path relative to the working directory.
- **Logging**: every run writes to `/var/log/dell_deploy/deploy_<TIMESTAMP>.log`
  (`$LOG_FILE`) via `log_info`/`log_err`, and stderr is `tee`'d into it. Wrap
  any command whose result should be logged/reported in
  `run "<description>" <command...>` — it logs output, prints `✔`/`✖`, and
  propagates the exit code.
- **Use the color/output helpers, not raw `echo`**, for user-facing text:
  `section()`, `info()`, `ok()`, `warn()`, `err()`, `skipped()` (backed by
  `C_SECTION`/`C_INFO`/`C_OK`/`C_WARN`/`C_ERR`/`C_SKIP`/`C_PROMPT` color
  constants). Each both prints and logs.
- **Section gating**: every `section_NN_*` function opens with
  `prompt_section "Section N: <title>" ["n"]` followed by `|| return 0`, so
  the user can skip it. Pass `"n"` as the second argument to make the prompt
  default to No (used for Sections 11–15).
- **Dual-OS awareness via `OS_FAMILY`**: `detect_os()` sets `OS_FAMILY` to
  `rhel` or `ubuntu` plus `PKG_MGR`/`PKG_INSTALL`/`PKG_LOCAL`/`PKG_CHROOT_FLAG`.
  Any package name, service name, path, or command that differs between
  RHEL/Rocky and Ubuntu must branch on `$OS_FAMILY`
  (`case "$OS_FAMILY" in rhel) ... ;; ubuntu) ... ;; esac`, used throughout).
  Use the `pkg_install` / `pkg_local` / `pkg_local_chroot` wrappers rather
  than calling `dnf`/`apt-get`/`dpkg` directly.
- **Idempotency**: sections that mutate cluster state (users, groups,
  categories, networks) check for existence first — e.g.
  `cmsh -c "user list" | awk '{print $2}' | grep -qx hpl` — before creating,
  so the script is safe to re-run.
- **`repo-live/` version-check framework**: `check_repo_live_component()` is
  the generic "compare cached vs. latest, prompt to download, prune old"
  helper; component-specific URL resolvers (`url_intel_oneapi`, `url_ixgbe`,
  `check_idrac_tools_version`, `check_hpcx_version`) plug into it. Follow this
  pattern for any new downloadable component instead of writing bespoke
  download logic.
- **Config-safe writes**: when rewriting a system config file (see
  `section_15_secure_sshd`), write to a `.new` staging file, validate it
  (e.g. `sshd -t`), then `mv` into place. Never edit live system config files
  in place without validating first.
- **No hardcoded credentials**: secrets (e.g. the iDRAC root password) are
  always prompted for interactively — never embedded in scripts.
- **Section ordering is load-bearing**: Section 3 (Local OS Repo) must run
  before Section 4 (DOCA-OFED) so the BCM ISO packagegroups exist; Section 7
  (GPU base image) must run before Section 8 (Node Categories) so GPU
  category images clone from a CUDA-preloaded base. Don't reorder
  `SECTION_TABLE` without preserving these dependencies.

### Key globals set early and threaded through later sections

- `OS_FAMILY`, `OS_ID`, `PKG_MGR`/`PKG_INSTALL`/`PKG_LOCAL`/`PKG_CHROOT_FLAG` — from `detect_os()`
- `INTERNET_AVAILABLE` — from `check_internet()`; gates all `repo-live` download/update logic
- `INTEL_NODES` / `AMD_NODES` — from `prompt_cluster_arch()`; consulted in Sections 1, 4, 7, and 11 to decide which BIOS/kernel-parameter/HPL scripts to deploy
- `BCM_IMAGE` / `BCM_IMAGE_PATH` — set in Section 1 (`dell-default-image` / `/cm/images/dell-default-image`); the target image for chroot/installroot operations

## Key Design Decisions (preserve these; don't undo casually)

- **Offline-first**: `repo/` ships inside the tarball; the deployment must
  work fully without internet access — connectivity only improves
  `repo-live/` freshness.
- **CUDA always uses the open kernel module** (`nvidia-open`), never the
  proprietary `nvidia-driver`.
- **GPU image build order**: CUDA + DCGM + FabricManager + Apptainer are
  baked into `dell-default-gpu-image` (Section 7) *before* node categories
  are created (Section 8), so GPU categories clone from a preloaded base.
- **GPU benchmark scripts deploy to `/cm/shared/apps/nvidia/benchmarks/`**,
  not `/home/hpl` — CPU/HPL benchmarks go to `/home/hpl` via Section 5.
- **iDRAC RACADM commands use integer booleans (`0`/`1`)** for compatibility
  across iDRAC9 (14G/15G) and iDRAC10 (17G).
- **Workload manager setup uses `cm-wlm-setup`** — BCM 11's replacement for
  the BCM 10 `wlm-setup`.

## Working in This Repo

- **There is no test suite, build step, or CI.** This is operational tooling
  for real hardware and a live cluster manager. "Verifying" a change means:
  syntax-checking (`bash -n dell_bright_deployment.sh`), shellcheck where
  practical (the script already carries `# shellcheck disable=...` /
  `# shellcheck source=...` directives at points where sourcing dynamic files
  is intentional — match that style rather than suppressing broadly), and
  careful manual review of each section's idempotency and OS-family branches.
- **You generally cannot execute this script** outside a live, post-`cmfirstboot`
  BCM 11 head node with `cmsh`, `racadm`, `dnf`/`apt-get`, etc. present — and
  many sections mutate cluster/hardware state irreversibly. When changing a
  section, read the surrounding sections for the established pattern rather
  than guessing or test-running cluster-mutating commands.
- **Treat Sections 11–15 (Slurm, networking, iDRAC, fail2ban, sshd) and any
  RACADM/firmware/BIOS script with extra care** — they mutate cluster-wide or
  hardware-level state and default to "No" for that reason.
- **Keep the three script inventories in sync**: `README.md`, `README!`, and
  the in-script `SECTION_TABLE` / `-h`/`-l` help text all describe the same
  sections and scripts independently and tend to drift — update all three
  together when section behavior or the script inventory changes.

## Known Issues to Be Aware Of

- `detect_os()` (~line 91) has a **duplicate `ubuntu|debian)` case pattern**:
  the first (empty-bodied) match wins, so `OS_FAMILY` is never actually set
  to `"ubuntu"` on Ubuntu/Debian systems — despite the script and README both
  documenting dual-OS support. Worth fixing if you touch `detect_os()`.

## Logs

Deployment runs log to `/var/log/dell_deploy/deploy_<TIMESTAMP>.log` on the
head node (the `$LOG_FILE` global, created fresh per run). Use
`log_info`/`log_err` — or, more commonly, the `run`/`info`/`ok`/`warn`/`err`
wrappers that call them — rather than writing to the log file directly.
