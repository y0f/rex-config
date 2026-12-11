#!/usr/bin/env bash
# Live CPU, RAM, GPU and disk stats of a Linux host over SSH. Nothing to install
# on the host; reconnects by itself. Needs key login (ssh HOST without a password).
#
#   homeserver-stats.sh [HOST] [MOUNT]
#
# HOST   ssh host or user@host  (default: homeserver)
# MOUNT  second disk to show    (default: /mnt/storage, left out when not mounted)
case ${1:-} in -h|--help) sed -n '2,8s/^# \{0,1\}//p' "$0"; exit ;; esac
HOST=${1:-homeserver} MOUNT=${2:-/mnt/storage}
G=$'\e[38;2;74;222;128m' D=$'\e[38;2;120;120;120m' R=$'\e[0m'
trap 'tput cnorm; printf "\e[?7h"; exit' INT TERM
tput civis; printf '\e[?7l'; clear

while true; do
  ssh -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 -o BatchMode=yes -- "$HOST" "bash -s -- $(printf '%q' "$HOST") $(printf '%q' "$MOUNT")" <<'REMOTE'
G=$'\e[38;2;74;222;128m' W=$'\e[38;2;245;245;245m' D=$'\e[38;2;120;120;120m' R=$'\e[0m'
host=$1 mount=$2
gpu=$(lspci 2>/dev/null | sed -n 's/.*VGA compatible controller: NVIDIA Corporation [^[]*\[\(.*\)\].*/\1/p' | head -1)
cpu_model=$(sed -n 's/^model name\s*: //p' /proc/cpuinfo | head -1 | sed 's/ [0-9]*-Core Processor//')
threads=$(nproc)
temp_file=$(grep -lE 'k10temp|coretemp' /sys/class/hwmon/*/name 2>/dev/null | head -1 | sed 's/name$/temp1_input/')
bar() { local p=$1 w=16 f i out; (( p > 100 )) && p=100; (( p < 0 )) && p=0; f=$(( p * w / 100 ))
  out=$G; for ((i=0; i<w; i++)); do (( i == f )) && out+=$D; (( i < f )) && out+='■' || out+='·'; done; printf '%s%s' "$out" "$R"; }
row() { printf "  %s%-4s%s %s %s%3d%%%s  %s%s%s\e[K\n" "$D" "$1" "$R" "$(bar $2)" "$W" "$2" "$R" "$D" "$3" "$R"; }
disk() { df -kP "$1" | awk 'NR==2{printf "%d %.0f %.0f", $5, $3/1048576, $2/1048576}'; }
read -r _ u n s i rest < /proc/stat; prev_busy=$((u+n+s)); prev_total=$((u+n+s+i+${rest// /+}))
while true; do
  sleep 2
  read -r _ u n s i rest < /proc/stat; busy=$((u+n+s)); total=$((u+n+s+i+${rest// /+}))
  cpu=$(( (busy-prev_busy) * 100 / (total-prev_total) )); prev_busy=$busy; prev_total=$total
  load=$(cut -d' ' -f1-3 /proc/loadavg)
  temp=$([ -n "$temp_file" ] && echo "$(( $(cat "$temp_file") / 1000 ))°C")
  read -r mt ma < <(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{print t, a}' /proc/meminfo)
  memp=$(( (mt-ma) * 100 / mt )); memu=$(awk -v t=$mt -v a=$ma 'BEGIN{printf "%.1f/%.0f GB", (t-a)/1048576, t/1048576}')
  read -r sp su st <<< "$(disk /)"
  printf '\e[H'
  printf "  %s%s%s  %s%s, %s threads%s\e[K\n" "$G" "$host" "$R" "$D" "$cpu_model" "$threads" "$R"; printf '\e[K\n'
  row cpu $cpu "load ${load%% *}  $temp"
  row ram $memp "$memu"
  # GPU load needs NVIDIA's driver (nvidia-smi); the open nouveau driver reports none.
  # nvidia-smi exists once the package is installed, but only works with the module loaded.
  if g=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null) && [[ $g =~ ^[0-9] ]]; then
    IFS=', ' read -r gu gm gt gtemp <<< "$g"
    row gpu "$gu" "$(awk -v u=$gm -v t=$gt 'BEGIN{printf "%.1f/%.0f GB  ", u/1024, t/1024}')${gtemp}°C"
  elif [ -n "$gpu" ]; then
    # nouveau shows only the power state on this card (no load, memory or temperature).
    case $(cat /sys/class/drm/card0/device/power_state 2>/dev/null) in D0) ps=awake ;; D3*) ps=asleep ;; *) ps=unknown ;; esac
    printf "  %sgpu%s  %s%s%s  %s%s, no driver%s\e[K\n" "$D" "$R" "$W" "${gpu:-none}" "$R" "$D" "$ps" "$R"
  fi
  row disk $sp "$su/$st GB"
  if mountpoint -q "$mount"; then
    read -r hp hu ht <<< "$(disk "$mount")"; row data $hp "$hu/$ht GB"
  fi
  printf '\e[J'
done
REMOTE
  printf '\e[H\e[J\n  %s%s%s  %soffline, retrying%s\n' "$G" "$HOST" "$R" "$D" "$R"
  sleep 5
done
