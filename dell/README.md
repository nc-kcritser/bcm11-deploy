# Dell HPC Delivery — BCM 11.x Install Package

Interactive, prompt-driven deployment tooling for NVIDIA Base Command Manager (BCM) 11.x HPC clusters on Dell PowerEdge hardware. Supports RHEL/Rocky 9 and Ubuntu 22.04+. Replaces the legacy menu-driven BCM 10.x install scripts.

## Requirements

- BCM 11.x installed and `cmfirstboot` complete on the head node
- Root access on the head node
- Internet connectivity (for `repo-live/` component downloads; most installs can also run offline)
- BCM ISO available locally for Section 3 (Local OS Repository)

## Quick Start

```bash
# Copy this directory to the head node after cmfirstboot
scp -r dell_bright_11x_install/ root@<head-node>:/root/

# Run the deployment script
bash /root/dell_bright_11x_install/dell_bright_deployment.sh

# After deployment is complete
bash /root/dell_bright_11x_install/dell/scripts/cleanup.sh
```

The script prompts before each section — you can run all sections in sequence or skip any section and re-run it later.

## Directory Structure

```
dell_bright_11x_install/
└── dell/
    ├── scripts/               # All deployment and utility scripts
    ├── repo/                  # Offline RPM/DEB bundle (ships with the tarball)
    │   ├── EL9/x86_64/        # RHEL/Rocky 9 RPMs
    │   ├── ubuntu/amd64/      # Ubuntu 22.04 DEBs
    │   └── common/            # OS-agnostic files (HPL binaries, AMD tarballs, etc.)
    ├── repo-live/             # Downloaded/updated components (populated at deploy time)
    │   └── common/            # iDRACTools, HPC-X, Intel oneAPI, ixgbe, etc.
    ├── partitions/            # BCM disk partition XML templates
    ├── files/                 # Miscellaneous support files (HPL .dat, reference docs, AMD zen4 scripts)
    └── Bright_install_tips    # Field notes from prior deployments
```

## Deployment Script Sections

`dell_bright_deployment.sh` v1.3.0 — dual-OS (RHEL + Ubuntu), 15 sections.

| # | Name | Default | Description |
|---|---|---|---|
| 1 | Initial Setup | Y/n | Clone `dell-default-image`, install base packages, set hostname |
| 2 | Dell iDRACTools | Y/n | Install Dell iDRAC Tools (racadm + ipmitool); version-check against Dell CDN |
| 3 | Local OS Repository | Y/n | Mount BCM ISO as local DNF/APT repo; provides DOCA-OFED and CUDA packagegroups |
| 4 | DOCA-OFED | Y/n | Install Mellanox DOCA-OFED InfiniBand drivers; optional BlueField DPU packages |
| 5 | Create Users | Y/n | Create `dell` group, `hpl` benchmark user; populate `/home/hpl` with scripts and HPL input files |
| 6 | HPC-X | Y/n | Install NVIDIA HPC-X MPI stack to `/cm/shared/apps/mellanox/` |
| 7 | GPU Base Image | Y/n | Clone `dell-default-gpu-image`; install CUDA (open driver), DCGM, FabricManager, Apptainer |
| 8 | Node Categories | Y/n | Create compute, login, storage, and GPU node categories/images in BCM |
| 9 | Intel OneAPI | Y/n | Install Intel oneAPI HPC toolkit; create Lmod modulefile; write Intel HPL runner |
| 10 | CUDA Toolkit on Head Node | Y/n | Install CUDA on head node; create GPU benchmark scaffold in `/cm/shared/apps/nvidia/benchmarks/` |
| 11 | Slurm | **y/N** | Install and configure Slurm via `cm-wlm-setup` |
| 12 | Network Configuration | **y/N** | Configure management, BMC, IB, and optional HSE networks in cmsh |
| 13 | Configure iDRAC | **y/N** | Configure head node iDRAC network via RACADM (iDRAC9/10 compatible) |
| 14 | fail2ban | **y/N** | Install and configure fail2ban for SSH brute-force protection |
| 15 | Secure sshd | **y/N** | Harden `sshd_config`: key-only auth, post-quantum KEX, AEAD ciphers, ETM MACs |

Sections 1–10 default **Yes**. Sections 11–15 default **No** (optional/hardening — run explicitly).

> Section 7 (GPU base image) runs before Section 8 (node categories) so GPU category images clone from a CUDA-preloaded base.

## Utility Scripts

### General Deployment

| Script | Description |
|---|---|
| `cleanup.sh` | Post-install cleanup — removes Dell management IP from head node |
| `check_headnode.sh` | Pre-flight checks before deployment |
| `configure_nodes.sh` | Add and configure compute nodes in cmsh |
| `configure_node_ips.sh` | Set node IP assignments |
| `capture_bios_settings.sh` | Capture BIOS config via RACADM for documentation |
| `download_firmware.sh` | Download firmware updates from Dell CDN |
| `firmware_update.sh` | Run firmware updates via iDRAC/SUM |
| `cpld_update.sh` | Run CPLD firmware updates |
| `compile_mpi_hello.sh` | Compile and run MPI hello-world smoke test |
| `configure_lustre_clients.sh` | Configure Lustre client mounts on compute nodes |
| `configure_fattree_sm.sh` | Configure fat-tree InfiniBand subnet manager |
| `convert_disks_to_raid_capable.sh` | Convert drives from HBA to RAID mode via RACADM |
| `create_shared_benchmark_file.sh` | Create shared HPL input file on parallel filesystem |
| `create_tsr.sh` | Generate Dell TSR (Tech Support Report) bundle |
| `secure_sshd.sh` | Standalone sshd hardening (also covered by Section 15) |
| `slurm-install.sh` | Standalone Slurm install |
| `slurm-configure.sh` | Standalone Slurm queue/partition configuration |
| `import_ib_macs.sh` | Import InfiniBand MAC addresses into BCM |
| `net_fs_test.sh` | Network filesystem throughput test |
| `ping_sweep.sh` | Ping sweep across node range |
| `get_switch_firmware_inventory.sh` | Query switch firmware versions |
| `get_switch_running_config.sh` | Dump switch running configuration |
| `f1_error_prompt.sh` | Suppress F1 boot error prompt via RACADM |
| `PsbCheck_5.sh` | PSB (Platform Secure Boot) check |

### BIOS / Hardware Configuration

| Script | Description |
|---|---|
| `hpc_bios_settings.sh` | Intel HPC BIOS tuning via RACADM |
| `amd_hpc_bios_settings_step1-4.sh` | AMD HPC BIOS tuning (multi-step; reboot between each) |
| `amd_hpc_bios_settings_zen4.sh` | AMD Zen4-specific BIOS tuning |
| `set_AMD_params.sh` | Set AMD kernel parameters |
| `configure_amd_kernel_parameter.sh` | Configure AMD kernel parameters in BCM |
| `gpu_a100_settings.sh` | A100/H100 GPU persistence mode and ECC settings |
| `gpu_node_check.sh` | GPU node health check (driver, fabric, DCGM) |

### HPL / MPI Benchmark Scripts

Benchmark helper scripts are copied to `/home/hpl/` by Section 5. GPU benchmark scripts are deployed to `/cm/shared/apps/nvidia/benchmarks/` by Section 10.

| Script | Destination | Description |
|---|---|---|
| `single.sh` | `/home/hpl/` | Intel single-node HPL runner (also generated by Section 9) |
| `single-amd-no-rankfile.sh` | `/home/hpl/` | AMD single-node HPL runner (no rankfile) |
| `single-amd-zen4.sh` | `/home/hpl/` | AMD Zen4-specific single-node HPL runner |
| `runhpl.sh` | `/home/hpl/full/` | Full-cluster HPL runner |
| `execute_alltoall.sh` | `/home/hpl/alltoall/` | MPI alltoall test |
| `execute_bibw.sh` | `/home/hpl/` | IB bi-directional bandwidth test |
| `execute_stream.sh` | `/home/hpl/` | STREAM memory bandwidth test runner |
| `bibw.sh` | `/home/hpl/` | Single BIBW measurement |
| `evaluate_bibw.sh` / `evaluate_bibw_alt.sh` | `/home/hpl/` | Parse and evaluate BIBW results |
| `evaluate_hpl_singles.sh` / `evaluate_hpl_pairs.sh` | `/home/hpl/` | Evaluate CPU HPL results |
| `evaluate_hpl_singles_zen4.sh` / `evaluate_hpl_singles_zen5.sh` | `/home/hpl/` | AMD Zen4/5 HPL result evaluation |
| `evaluate_stream.sh` | `/home/hpl/` | Evaluate STREAM results |
| `hpl_calculate_N.sh` / `hpl_calculate_N.py` | `/home/hpl/` | HPL problem size (N) calculator |
| `hpl_pxq.sh` | `/home/hpl/` | HPL process grid (PxQ) calculator |
| `hpl_efficiency_calc.sh` | `/home/hpl/` | HPL efficiency percentage calculator |
| `hpl_theoretical_peak_calc.sh` | `/home/hpl/` | Theoretical peak FLOP/s calculator |
| `run_pairs.sh` | `/home/hpl/` | Run BIBW pairs across all nodes |
| `mpitest.slurm` / `.ge` / `.pbs` / `.torque` | `/home/hpl/` | MPI hello-world job scripts for multiple WLMs |
| `gpu_calculate_N.sh` / `gpu_calculate_N.py` | `scripts/` | GPU HPL problem size calculator |
| `nvidia_single.sh` | `/cm/shared/apps/nvidia/benchmarks/` | Single GPU HPL via Apptainer |
| `run_nvidia_gpu_single_hpl.sh` | `/cm/shared/apps/nvidia/benchmarks/` | GPU HPL benchmark launcher |
| `run_nvidia_gpu_nccl_single.sh` | `/cm/shared/apps/nvidia/benchmarks/` | NCCL all-reduce test |
| `run_nvidia_gpu_stream.sh` | `/cm/shared/apps/nvidia/benchmarks/` | GPU STREAM benchmark |
| `run_all_nvidia_benchmarks.sh` | `/cm/shared/apps/nvidia/benchmarks/` | Full GPU benchmark suite |
| `evaluate_nvidia_gpu_hpl_singles.sh` | `/cm/shared/apps/nvidia/benchmarks/` | Parse GPU HPL results |
| `evaluate_nvidia_gpu_nccl.sh` | `/cm/shared/apps/nvidia/benchmarks/` | Parse NCCL results |
| `evaluate_nvidia_gpu_stream.sh` | `/cm/shared/apps/nvidia/benchmarks/` | Parse GPU STREAM results |

### RACADM Utility Scripts

| Script | Description |
|---|---|
| `racadm_configure_idrac.sh` | Configure iDRAC full settings via RACADM |
| `racadm_configure_idrac_ip_only.sh` | Configure iDRAC network IP only |
| `racadm_configure_idrac_shared_LOM.sh` | Configure iDRAC shared LOM mode |
| `racadm_configure_boot_order.sh` | Set UEFI boot order via RACADM |
| `racadm_configure_amd_procs.sh` | Configure AMD processor settings via RACADM |
| `racadm_configure_raid.sh` | Configure RAID controller via RACADM |
| `racadm_clear_jobqueue.sh` | Clear iDRAC job queue |
| `racadm_enable_default_idrac_pass.sh` | Re-enable default iDRAC password |
| `racadm_enable_correctable_error_logging.sh` | Enable correctable memory error logging |
| `racadm_get_ServiceTag.sh` | Query system Service Tag |
| `racadm_get_bios_version.sh` | Query BIOS version |
| `racadm_get_boot_mode.sh` | Query UEFI/BIOS boot mode |
| `racadm_get_cpld_version.sh` | Query CPLD firmware version |
| `racadm_get_firmware_versions.sh` | Query all firmware component versions |
| `racadm_get_hbmmode.sh` | Query HBM mode (A100/H100) |
| `racadm_get_hyperthreading.sh` | Query hyperthreading state |
| `racadm_get_idrac_device.sh` | Query iDRAC device information |
| `racadm_get_idrac_version.sh` | Query iDRAC firmware version |
| `racadm_get_LED_status.sh` | Query chassis ID LED state |
| `racadm_get_nvme_disk_path.sh` | Query NVMe disk path assignments |
| `racadm_get_status.sh` | Query overall system health status |
| `racadm_get_subnumacluster.sh` | Query Sub-NUMA Clustering state |
| `racadm_get_uefi_boot_sequence.sh` | Query UEFI boot sequence |
| `racadm_set_led_blink.sh` | Enable/disable chassis ID LED blink |
| `racadm_set_password.sh` | Set iDRAC root password |
| `racadm_set_vlanid.sh` | Set iDRAC VLAN ID |

## Key Design Decisions

- **Offline-first**: `repo/` ships with the tarball; internet only needed for `repo-live/` component version updates
- **Dual-OS**: All package installs, paths, and service names are `OS_FAMILY`-aware (`rhel`/`ubuntu`)
- **GPU architecture**: CUDA is installed once into `dell-default-gpu-image` (Section 7) before node categories are created (Section 8); GPU category images clone from that CUDA-preloaded base
- **CUDA open drivers**: Always uses `nvidia-open` (open kernel module); never the proprietary `nvidia-driver`
- **CUDA package names**: `cuda<ver>-toolkit`, `cuda<ver>-sdk`, `nvidia-open`, `cuda-dcgm`, `cuda-drivers-fabricmanager` — confirmed from live BCM 11 repos
- **Local repo first**: Section 3 (Local OS Repo) runs before DOCA-OFED and CUDA to ensure BCM ISO packagegroups (`bcm-pg-doca_ofed`, `bcm-pg-cuda`) are available for all subsequent installs
- **iDRAC compatibility**: RACADM commands use integer boolean values (`0`/`1`) for compatibility with iDRAC9 (14G/15G) and iDRAC10 (17G)
- **No hardcoded credentials**: iDRAC password always prompted interactively
- **Config-safe writes**: sshd config written to `.new`, validated with `sshd -t`, then `mv`d into place
- **GPU benchmarks location**: GPU benchmark scripts live in `/cm/shared/apps/nvidia/benchmarks/` (deployed by Section 10); not in `/home/hpl`

## Logs

Deployment errors are logged to `/var/log/dell_deploy/deploy_<TIMESTAMP>.log` on the head node.
