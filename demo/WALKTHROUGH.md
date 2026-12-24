# Pipeline walkthrough

Three sanitized samples live in `demo/data/`. Addresses are documentation ranges (`192.0.2.0/24`, `198.51.100.0/24`, `2001:db8::/32`) and names are `host-N.example`. The same number in two files is not the same host. Broadcast and multicast addresses are unchanged.

## Zeek

Zeek watches a SPAN port and writes connection logs. `demo/zeek/` is the SPAN setup. The overlay in `demo/docker-compose.demo.yml` runs `zeek/zeek:6.0.4` as `zeek -i ${SPAN_INTERFACE:-eno2} -C local`, with `working_dir` `/zeek/logs` and that directory mounted from the host. `demo/zeek/local.zeek` is mounted over the image's site policy so logs rotate into `archive/`. `demo/data/conn.log` is 50 rows from a live sensor log on 2026-12-24, plus the Zeek header. The sensor's log that day was almost all DHCP to `255.255.255.255:67`, with a few ICMP router advertisements and four mDNS packets to `224.0.0.251:5353`. No TCP. A presenter who wants a richer log points the interface at real mirrored traffic; the file shows the shape either way.

## RITA

RITA imports those logs. `demo/rita/` holds the `config.hjson` (the presenter's knob is `filtering.internal_subnets`) and the import notes. The overlay does not read `RITA_INTERNAL_SUBNETS`. It runs `ghcr.io/activecm/rita:v5.1.2`. RITA has no scheduler of its own. The overlay service is one-shot and exits when the import finishes, so `docker exec` cannot drive it. The hourly import is the host crontab in `demo/rita/rita.cron`, which runs an installed `rita` against `logs/archive`. `demo/data/rita-beacons.csv` is the beacon export shape the CSV importer reads: titled headers, `Beacon Score` as the score, `Severity` lowercased. These seven rows are the whole `cse2018` result set loaded on the sensor, last seen 2018-01-30 to 2018-01-31, not today's traffic. `Severity` is the band of the highest of beacon, long-connection, and strobe scores (`high` from 0.75, `medium` from 0.40, otherwise `low`, or `info` when all three are zero). The top row is a perfect beacon on `443:tcp:ssl`. The last row is not a beacon; it is a DNS strobe, 86,600 connections, score 0.80.

## Wazuh

RITA's own logs stop at a local file. Nothing in this pipeline forwards them into the Wazuh manager, so a beacon does not become an alert by itself. Wazuh's alerts are the manager's own. `demo/wazuh/` is the manager excerpt: agent enrollment, indexer output, and the note that Vigil reads `wazuh-alerts-4.x-*` through the elastic-siem integration at `min_rule_level` 7 with a read-only indexer account. `demo/data/wazuh-alert.json` is one real level-7 alert from `wazuh-alerts-4.x-2026.12.24` (rule 533, listened-ports changed, 2026-12-24T03:29:44-0600). The log body is cut down to a few listeners. Hostnames, addresses, and the rest of that host's port list are not in the file.

## Vigil

Vigil ingests that index. An alert at level 7 or above becomes a finding; the elastic-siem integration is what the running deployment uses, with `index_pattern` `wazuh-alerts-4.x-*` and no Kibana URL. `demo/docker-compose.demo.yml` is the overlay that adds Zeek, RITA, and the Wazuh manager beside the Vigil stack so a visitor can stand the pipeline up. The CSV in `demo/data/` is also the file a presenter can upload when they want the RITA rows as findings without waiting for the manager path.
