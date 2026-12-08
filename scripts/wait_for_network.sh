#!/bin/bash
# ExecStartPre for docker.service: wait for the LAN gateway (required) and the Tailscale IP (best effort).

gwCycle=2
gwTimeout=120
tsCycle=2
tsTimeout=60
tsIface=tailscale0

elapsed=0
while true; do
    gateway=$(ip route | awk '/default/ {print $3; exit}')
    if [ -n "$gateway" ] && ping -c 1 -W 2 "$gateway" >/dev/null 2>&1; then
        break
    fi
    if [ "$elapsed" -ge "$gwTimeout" ]; then
        echo "wait_for_network: gateway not reachable after ${gwTimeout}s; letting systemd retry" >&2
        exit 1
    fi
    sleep "$gwCycle"
    elapsed=$((elapsed + gwCycle))
done

elapsed=0
while true; do
    if ip -4 addr show dev "$tsIface" 2>/dev/null | grep -q 'inet '; then
        exit 0
    fi
    if [ "$elapsed" -ge "$tsTimeout" ]; then
        echo "wait_for_network: ${tsIface} has no IPv4 after ${tsTimeout}s; starting Docker anyway (Tailscale-bound ports may fail until it comes up)" >&2
        exit 0
    fi
    sleep "$tsCycle"
    elapsed=$((elapsed + tsCycle))
done
