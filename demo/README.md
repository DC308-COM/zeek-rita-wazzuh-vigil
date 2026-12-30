# Demo pipeline: Zeek → RITA → Wazuh → Vigil

This directory holds the **sanitized, replicable configs** for the four-stage
pipeline this deployment runs, so you can stand up the same flow on your own
network. Each stage's config lives in its own folder; the pieces are meant to be
read as a set.

```
Zeek  ──▶  RITA  ──▶  Wazuh  ──▶  Vigil
(mirror)   (beacon    (alert       (case /
           analysis)  engine)      investigation)
```

## What's here

| Path | What it is |
|---|---|
| [`WALKTHROUGH.md`](WALKTHROUGH.md) | The pipeline story, one section per hop, with sample data references. |
| [`zeek/`](zeek/) | Sensor config: `local.zeek` (hourly log rotation into `archive/`), `compose.yml`, SPAN-interface notes. |
| [`rita/`](rita/) | `config.hjson` (presenter knob: `filtering.internal_subnets`), `.env.example`, `rita.cron` (the hourly import). |
| [`wazuh/`](wazuh/) | `ossec.conf` (manager: agent enrollment + indexer output) and how Vigil reads alerts back. |
| [`data/`](data/) | Sanitized sample logs: a Zeek `conn.log`, a RITA beacon CSV, one Wazuh alert JSON. |
| [`docker-compose.demo.yml`](docker-compose.demo.yml) | Overlay that adds Zeek + RITA + ClickHouse + Wazuh-manager around the Vigil stack. |
| [`install.sh`](install.sh) | One-command bring-up of the overlay beside a running Vigil stack, plus the RITA import crontab and (with `--with-backups`) the restic backup destination. |
| [`rita-import.sh`](rita-import.sh) | The crontab target: one rolling import through the repo's own `dc()` wrapper. |

## Quick start

From the repo root, with the Vigil stack already running (`./start.sh`):

```sh
./demo/install.sh --span <mirror-nic> --with-backups
```

That starts Zeek, ClickHouse and the Wazuh manager from the overlay, installs
the hourly RITA import into your crontab, and configures the nightly restic
snapshot destination. `--dry-run` prints what it would do. The remaining steps
are in the Vigil UI (the installer prints them at the end): enable the
**elastic-siem** integration against the indexer (`wazuh-alerts-4.x-*`,
`min_rule_level 7`, a read-only account), and enroll agents against the
manager. Confirm the mirror is real before trusting the data (see
`demo/zeek/README.md`): a NIC that only sees broadcast produces a `conn.log`
full of DHCP and nothing else.

<details>
<summary>Manual path (what the installer does, step by step)</summary>

1. **Zeek** — point a SPAN/mirror interface at a NIC and start the sensor:
   ```sh
   SPAN_IFACE=<mirror-nic> docker compose -f demo/zeek/compose.yml up -d
   ```
2. **RITA** — install RITA v5.1.2 from upstream, drop in `demo/rita/config.hjson`
   (set `filtering.internal_subnets` to your networks), and schedule the import
   from `demo/rita/rita.cron`. RITA has no scheduler of its own.
3. **Wazuh** — run the manager with `demo/wazuh/ossec.conf`; it writes alerts to
   the Wazuh indexer (`wazuh-alerts-4.x-*`).
4. **Vigil** — enable the **elastic-siem** integration pointed at the indexer
   (`wazuh-alerts-4.x-*`, `min_rule_level 7`, a read-only indexer account). Vigil
   reads the alerts as findings. See `demo/wazuh/README.md`.

</details>

## Notes for replicators

- **RITA reads by path.** It never re-imports a file it has already seen, so Zeek
  must rotate logs into dated files (`demo/zeek/local.zeek` does this) and RITA
  must point at the archive directory, not the live log.
- **The overlay is a shape, not the installer.** `docker-compose.demo.yml` shows
  how the services fit; the RITA HTTP-extension list, threat-intel feeds, and
  ClickHouse user XML come from RITA's own installer and are not vendored here.
- **Sample data is documentation-range.** Addresses in `demo/data/` are RFC 5737
  (`192.0.2.x`, `198.51.100.x`) — safe to publish, not your real subnets.
