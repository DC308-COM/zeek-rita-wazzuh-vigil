# RITA

RITA reads the Zeek logs and scores beacons, long connections and DNS
tunnelling. It is GPL-3.0; install it from upstream rather than from this repo.

1. Install [RITA v5.1.2](https://github.com/activecm/rita/releases/tag/v5.1.2)
   with its installer. It puts config in `/etc/rita/` and compose files in
   `/opt/rita/`.
2. Set `filtering.internal_subnets` in [`config.hjson`](config.hjson) and copy it
   to `/etc/rita/config.hjson`.
3. Compare `/opt/rita/.env` with [`.env.example`](.env.example).
4. Schedule the import from [`rita.cron`](rita.cron). RITA has no scheduler of
   its own.

Then look at the results:

```sh
rita view demo
rita view --stdout demo > beacons.csv
```

## About `demo/docker-compose.demo.yml`

Its `rita` service is a one-shot import that shows the shape of the pipeline. It
is **not** a continuous-ingestion recipe, and it has not been shown to run. Use
the installer and cron line above.

## If an import finds nothing

`could not find any viable max timestamp ... include your internal subnets` can
also mean the input held no internal-to-external traffic at all, for example only
DHCP broadcasts. Check the capture interface first (see `demo/zeek/README.md`).
