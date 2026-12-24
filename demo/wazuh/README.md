# Wazuh in the Demo Pipeline

Wazuh sits between RITA and Vigil in the zeek → rita → wazuh → vigil pipeline.
RITA exports beacon CSVs; those are ingested by Vigil directly (see
[`demo/rita/`](../rita/)). Wazuh's role is the **host-based and network-based
alert engine**: its agents (or the manager itself) produce alerts into the
Wazuh indexer, and Vigil reads those alerts through its built-in
**Elastic Security (elastic-siem)** integration.

## How Vigil reads Wazuh

Vigil does **not** use a custom Wazuh adapter. Instead, the upstream
`elastic-siem` integration is pointed at the Wazuh indexer:

| Setting | Value |
|---|---|
| Integration | `elastic-siem` |
| Index pattern | `wazuh-alerts-4.x-*` |
| `min_rule_level` | 7 (drop noise below this threshold) |
| Indexer URL | `https://<wazuh-indexer-host>:9200` |
| Auth | Read-only indexer account (not the manager API user) |

The Wazuh **manager API** (port 55000) is used separately by Vigil's built-in
`wazuh` integration for rules inventory, agent listing, and logtest. Configure
that in Vigil's Settings → Integrations → Wazuh. See
[`docs/wazuh-api-user.md`](../../docs/wazuh-api-user.md) for the API user role.

## This directory

- `ossec.conf` — sanitized production excerpt showing agent enrollment and
  indexer output. Copy to `/var/ossec/etc/ossec.conf` on the Wazuh manager host,
  then edit the `<address>` and indexer connection values.

## Standing up the pipeline

See [`demo/docker-compose.demo.yml`](../docker-compose.demo.yml) for the
overlay that adds zeek, rita, and wazuh-manager alongside the Vigil stack.
