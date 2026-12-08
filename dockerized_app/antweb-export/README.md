# AntWeb export on antcat-prod

AntWeb loads the AntCat catalog every night from one tab-separated file, `antcat.antweb.txt`
(`rake antweb:export`). These files make antcat-prod write that file itself and serve it on the
DigitalOcean private network, so the separate `antcat-export` droplet (dump, load, export on a
second copy of the database) can be retired once seven nights of comparison pass and AntWeb is
pointed at `10.124.0.5`.

| File here | Installed on antcat-prod as | What it does |
|---|---|---|
| `antcat-antweb-export` | `/usr/local/sbin/antcat-antweb-export` (root 755) | runs `rake antweb:export` in a separate container `antcat-antweb-export-run` from antcat-app's image; logs with syslog tag `antcat-antweb-export`; writes `/var/lib/antcat-antweb-export/last-run` |
| `antcat-antweb-export.cron` | `/etc/cron.d/antcat-antweb-export` (root 644) | start time: see the file (host time, America/Los_Angeles) |
| `nginx.conf` | `/etc/antcat-export/nginx.conf` (root 644) | nginx that serves only `/antcat.antweb.txt`; every other path 404, no listing, GET/HEAD only |
| `antcat-export-http.service` | `/etc/systemd/system/antcat-export-http.service` (root 644) | runs that nginx (container `antcat-export-http`, image `nginx:1.30.7`, read-only, 64 MB) with the port published on `10.124.0.5:9090` only |

The result: `http://10.124.0.5:9090/antcat.antweb.txt`, reachable from the private network
only. It does not answer on the public address.

## How the export runs

- A separate container, not `docker exec` in antcat-app, so a deploy or the Sunday 03:00 app
  restart does not kill it. Image: the one antcat-app runs at that moment. Network:
  `dockerized_app_antcat-network`. User `antcat`. The checkout is mounted read-only; only
  `data/output/` is writable (`tmp/` and `log/` are tmpfs). Gems: `BUNDLE_PATH=vendor/bundle`
  (startup.sh installs them there). Database settings: copied from antcat-app's environment into
  a root-only file under `/run`, removed when the container has started. The export only reads.
- `nice -n 19`, at most one CPU (`--cpus 1`, `--cpu-shares 256`).
- Memory: a hard limit with no swap, sized from what is available at start:
  `limit = min(768 MB, MemAvailable - 1024 MB)`. The run is skipped when that is under 512 MB, so
  the host keeps at least 1 GB available for the web app even when the export uses its whole limit.
- Hold file: while `/root/antcat-prod-hold` is not empty the run waits, up to 15 minutes, then
  skips.
- The exporter writes `antcat.antweb.txt.tmp` and renames it over the old file only when the
  export is complete, so a failed or skipped night keeps the previous file and nginx never serves
  a partial one.

These are host files, not part of the compose stack: `script/deploy` does not install or change
them. After a change here, install by hand as below.

## Nightly order on antcat-prod (PST)

00:45 export · 02:15 local dump (`/etc/cron.d/antcat-db-dump`) · 03:00 droplet's dump over
ssh · Sunday 03:00 app restart, 04:00 nginx reload, 04:30 weekly reboot · 05:00 AntWeb fetch.

Measured on antcat-prod 2026-12-08 00:15:59-00:57:33 PST (this script, 2 vCPU, 3.9 GB RAM):
41 min 34 s; container memory peak 468 MB (limit 550 MB); host MemAvailable 1,574 MB at start,
1,216 MB lowest; 36,391 lines, 143,270,348 bytes. Started at 00:45 the run ends near 01:27, or near
01:42 after the longest hold-file wait, before the 02:15 dump.

## Install / update

As root on antcat-prod, from the checkout (`cd /var/www/antcat-2/dockerized_app/antweb-export`):

```
install -o root -g root -m 755 antcat-antweb-export      /usr/local/sbin/antcat-antweb-export
install -o root -g root -m 644 antcat-antweb-export.cron /etc/cron.d/antcat-antweb-export
install -o root -g root -m 755 -d /etc/antcat-export
install -o root -g root -m 644 nginx.conf                /etc/antcat-export/nginx.conf
install -o root -g root -m 644 antcat-export-http.service /etc/systemd/system/antcat-export-http.service
systemctl daemon-reload
systemctl enable --now antcat-export-http.service      # after an update: systemctl restart antcat-export-http
```

## Tests

`spec/dockerized_app/antweb_export_test.sh` (fake docker and temporary directories, no server). The
`ANTWEB_EXPORT_*` variables in the script exist only for it; cron sets none.

## Check

```
journalctl -t antcat-antweb-export --since today        # START ... then OK ... lines=N bytes=N seconds=N peak_mb=N
cat /var/lib/antcat-antweb-export/last-run
ss -ltn 'sport = :9090'                                 # one listener, 10.124.0.5:9090
curl -sI http://10.124.0.5:9090/antcat.antweb.txt       # 200, Last-Modified, Content-Length
curl -s -o /dev/null -w '%{http_code}\n' http://10.124.0.5:9090/   # 404
```

Run the export by hand (same as cron): `/usr/local/sbin/antcat-antweb-export`.

## Turn off

Stop the nightly run only: `rm /etc/cron.d/antcat-antweb-export`.
Stop serving the file only: `systemctl disable --now antcat-export-http.service`.

Remove everything:

```
systemctl disable --now antcat-export-http.service
rm /etc/systemd/system/antcat-export-http.service /etc/cron.d/antcat-antweb-export \
   /usr/local/sbin/antcat-antweb-export /etc/antcat-export/nginx.conf
rmdir /etc/antcat-export; systemctl daemon-reload
rm -r /var/lib/antcat-antweb-export
rm /var/www/antcat-2/data/output/antcat.antweb.txt
```
