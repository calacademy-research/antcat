# Old manual database dumps

Every scripted write to production first saves a dump, `/var/backups/antcat-db/antcat-manual-pre-<tag>.sql.gz`, about 117 MB. Nothing removed them, and on 27 Dec 2026 39 of them had filled the disk to 84%. `antcat-db-prune` runs at 04:00 and deletes those last written more than 3 days ago. Decided by Brian Fisher on 27 Dec 2026.

- The nightly dumps (`antcat-YYYY-MM-DD.sql.gz`) are never touched.
- To keep one dump longer: `touch /var/backups/antcat-db/antcat-manual-pre-<tag>.sql.gz.keep`. Remove the `.keep` file to let it go.
- It deletes nothing while `/root/antcat-prod-hold` is not empty, or when last night's copy to S3 (`../db-offsite/`) did not end with `result=OK`.

## Install on antcat-prod

```
install -m 755 dockerized_app/db-prune/antcat-db-prune /usr/local/sbin/antcat-db-prune
/usr/local/sbin/antcat-db-prune --dry-run
install -m 644 dockerized_app/db-prune/antcat-db-prune.cron /etc/cron.d/antcat-db-prune
```

Check: `cat /var/lib/antcat-db-prune/last-run; journalctl -t antcat-db-prune --since yesterday`. Off: `rm /etc/cron.d/antcat-db-prune`.
