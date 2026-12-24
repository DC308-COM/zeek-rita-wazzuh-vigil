# Zeek sensor

Zeek turns mirrored network traffic into the logs RITA reads.

```sh
SPAN_IFACE=<mirror-nic> docker compose -f demo/zeek/compose.yml up -d
```

Logs land in `demo/zeek/logs/` (override with `ZEEK_LOGS_DIR`).

## SPAN interface

`SPAN_IFACE` must be a NIC that receives a **copy** of the traffic, from a switch
port mirror or a tap. Check this before presenting:

```sh
sudo tcpdump -ni <mirror-nic> -c 50 tcp
```

If that shows no TCP between other hosts, the mirror is not working. A NIC that
only sees broadcast traffic still produces a `conn.log`, full of DHCP, and RITA
finds nothing in it.

## Log rotation (required)

RITA never re-reads a file it has already imported. `local.zeek` therefore
rotates hourly into `logs/archive/YYYY-MM-DD/`, with times in the container's
timezone (UTC). Point RITA at `logs/archive`, not at `logs`: the files at the top
level are still being written. The first importable file appears after the next
hour boundary.
