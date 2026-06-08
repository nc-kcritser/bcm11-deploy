#!/bin/bash

# ==================================================================================
#
# NVMe Disk Path Correlation Utility (v1.1) 
# - by Ken Critser,ken.critser@dell.com
# 
# v1.1 Added 'grep -v' to filter out partition paths (e.g., -part1, -part2)
#
# ==================================================================================

# --- Setup and Configuration ---
RAC="/opt/dell/srvadmin/sbin/racadm"
declare -A racadm_map

# --- Tool Checks ---
if [[ ! -x "$RAC" ]]; then
    echo "ERROR: 'racadm' not found at $RAC." >&2
    exit 1
fi
if [ ! -d "/dev/disk/by-path" ]; then
    echo "ERROR: Directory '/dev/disk/by-path' not found." >&2
    exit 1
fi

echo "INFO: Correlating iDRAC hardware inventory with OS NVMe disk paths..."
echo "INFO: This may take a few minutes..."

# ==============================================================================
# PHASE 1: Build the "Hardware Map" from racadm hwinventory
# Map[Full_PCI_Address] -> DeviceDescription
# ==============================================================================
racadm_inventory=$($RAC hwinventory 2>/dev/null)
if [[ -z "$racadm_inventory" ]]; then
    echo "ERROR: racadm hwinventory returned no data." >&2
    exit 1
fi

racadm_inventory+=$'\n[InstanceID: END]'
current_pci_addr=""
current_description="n/a"
is_pcidevice_block=false

while read -r line; do
    if [[ "$line" == *"[InstanceID:"* ]]; then
        # This is a new block. Process the *previous* block's data.
        if [[ "$is_pcidevice_block" == true && -n "$current_pci_addr" ]]; then
            # We map the PCI address to its description
            racadm_map["$current_pci_addr"]="$current_description"
        fi

        # Reset variables for the new block
        current_pci_addr=""
        current_description="n/a"
        current_seg=""
        current_bus=""
        current_dev=""
        current_func=""
        is_pcidevice_block=false

    elif [[ "$line" == *"Device Type = PCIDevice"* ]]; then
        # This is a block we might care about
        is_pcidevice_block=true

    elif [[ "$is_pcidevice_block" == true ]]; then
        # We are inside a PCIDevice block, gather components
        if [[ "$line" == *"SegmentNumber = "* ]]; then
            current_seg=$(echo "$line" | awk -F' = ' '{print $2}')
        elif [[ "$line" == *"BusNumber = "* ]]; then
            current_bus=$(echo "$line" | awk -F' = ' '{print $2}')
        elif [[ "$line" == *"DeviceNumber = "* ]]; then
            current_dev=$(echo "$line" | awk -F' = ' '{print $2}')
        elif [[ "$line" == *"FunctionNumber = "* ]]; then
            current_func=$(echo "$line" | awk -F' = ' '{print $2}')
        elif [[ "$line" == *"DeviceDescription = "* ]]; then
            current_description=$(echo "$line" | awk -F' = ' '{print $2}' | xargs)
        fi

        # Once we have all parts, build the full PCI address
        if [[ -n "$current_seg" && -n "$current_bus" && -n "$current_dev" && -n "$current_func" ]]; then
             current_pci_addr=$(printf "%04x:%02x:%02x.%x" "$current_seg" "$current_bus" "$current_dev" "$current_func")
        fi
    fi
done <<< "$racadm_inventory"


# ==============================================================================
# PHASE 2: Correlate and Print the Table
# ==============================================================================

printf "\n--- NVMe Device Path Correlation Table ---\n\n"
# --- CHANGED: Column order and widths ---
printf "%-40s | %-10s | %s\n" "iDRAC Description" "Device" "OS Path (/dev/disk/by-path)"
printf "%.s-" {1..100}; echo ""
# --- END CHANGE ---

# Use 'ls' to find all PCI-based NVMe devices, then use 'grep -v'
# to filter out any paths that contain the string "-part"
ls -1 /dev/disk/by-path/pci-*-nvme-* 2>/dev/null | grep -v -- "-part" | while read -r full_path; do

    # Extract the full path (e.g., pci-0000:41:00.0-nvme-1)
    path_name=$(basename "$full_path")

    # Extract the PCI address from the path
    # 'pci-0000:41:00.0-nvme-1' -> '0000:41:00.0'
    pci_addr=$(echo "$path_name" | cut -d'-' -f2)

    # Get the target device (e.g., ../../nvme0n1 -> nvme0n1)
    target_device=$(readlink -f "$full_path" | xargs basename)

    # Look up the PCI address in our hardware map
    description=${racadm_map[$pci_addr]}
    if [[ -z "$description" ]]; then
        description="-- Not found in iDRAC inventory --"
    fi

    # --- CHANGED: Column order ---
    printf "%-40s | %-10s | %s\n" "$description" "$target_device" "$path_name"
    # --- END CHANGE ---

done | sort # The sort command will now sort by the first column, which is the description

echo ""
echo "INFO: Correlation complete."
