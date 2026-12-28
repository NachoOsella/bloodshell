#!/usr/bin/env bash
# hardware: sensors, fans and graphics cards of machines that are not this one, with a fake /sys.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export BLOODSHELL_SYS=$XDG_RUNTIME_DIR/sys
sys=$BLOODSHELL_SYS
put() { mkdir -p "$(dirname "$sys/$1")"; echo "$2" > "$sys/$1"; }
# A desktop with AMD: two drives, the fans on the board, and a second card that is off.
put class/hwmon/hwmon0/name acpitz; put class/hwmon/hwmon0/temp1_input 28000
put class/hwmon/hwmon1/name nvme; put class/hwmon/hwmon1/temp1_input 41000; put class/hwmon/hwmon1/temp1_label Composite
put class/hwmon/hwmon2/name k10temp; put class/hwmon/hwmon2/temp1_input 55500; put class/hwmon/hwmon2/temp1_label Tctl; put class/hwmon/hwmon2/temp3_input 51000; put class/hwmon/hwmon2/temp3_label Tccd1
put class/hwmon/hwmon3/name drivetemp; put class/hwmon/hwmon3/temp1_input 33000
put class/hwmon/hwmon4/name mt7921_phy0; put class/hwmon/hwmon4/temp1_input 47000
put class/hwmon/hwmon5/name amdgpu; put class/hwmon/hwmon5/temp1_input 60000; put class/hwmon/hwmon5/temp1_label edge
put class/hwmon/hwmon10/name nct6799; put class/hwmon/hwmon10/temp1_input 35000; put class/hwmon/hwmon10/fan1_input 0; put class/hwmon/hwmon10/fan2_input 1240; put class/hwmon/hwmon10/fan2_label CPU
card=class/drm/card1/device
put $card/vendor 0x1002; put $card/gpu_busy_percent 37; put $card/mem_info_vram_used 4000000000; put $card/mem_info_vram_total 16000000000
put $card/hwmon/hwmon5/temp1_input 60000; put $card/hwmon/hwmon5/power1_average 85500000; put $card/hwmon/hwmon5/freq1_input 2400000000
put class/drm/card0/device/vendor 0x10de; put class/drm/card0/device/power/runtime_status suspended
put class/drm/card1-DP-1/status connected
start "$root/tests/hardware" 1.5
check "one of each kind" "55.5 60 41 47 28" "$(call get main)"
until_is "all the temperatures" "board/acpitz:28 nvme/Composite:41 cpu/Tctl:55.5 cpu/Tccd1:51 nvme/drivetemp:33 wifi/mt7921_phy0:47 gpu/edge:60 board/nct6799:35" call get heat
check "the fans" "nct6799:0 CPU:1240" "$(call get fans)"
check "the cards, and one that is off is not woken up" "NVIDIA asleep ? ? ? ?, AMD 37 60 85.5 2400" "$(call get cards)"
check "the main one" "AMD 37 0.3" "$(call get gpu)"
check "the disks" "/* true" "$(call get disks)"
echo 80 > "$sys/$card/gpu_busy_percent"
until_is "and it follows the changes" "AMD 80 0.3" call get gpu
call show 0; sleep 0.3
check "it turns off by itself" "services: none" "$("$bs" stats | grep services)"
kill "$pid"; wait "$pid" 2>/dev/null

# A Raspberry Pi has no hwmon for its processor.
rm -r "$sys"
put class/thermal/thermal_zone0/type cpu-thermal; put class/thermal/thermal_zone0/temp 48300
start "$root/tests/hardware" 1.5
check "a board with thermal zones only" "48.3 ? ? ? ?" "$(call get main)"
check "without a card" " ? ?" "$(call get gpu)"
finish
