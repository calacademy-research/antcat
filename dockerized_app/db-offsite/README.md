# Off-droplet database backups

Each night antcat-prod dumps the database at 02:15 to `/var/backups/antcat-db/antcat-YYYY-MM-DD.sql.gz` (8 kept on the droplet). At 02:45 `antcat-db-offsite` copies that dump to Amazon S3, so a copy survives the loss of the droplet or the DigitalOcean account. Decided by Brian Fisher on 25 Dec 2026; plan in the project document `claude/BACKUP_PLAN.md`.

## Where

- Bucket `antcat-db-backups`, AWS account 370417894082 (the one that holds the reference PDFs), region us-west-2.
- Versioning on, all public access blocked, Object Lock in governance mode: every object is locked for 35 days.
- Lifecycle: `daily/` removed after 36 days, `monthly/` (the dump of the 1st) after 400 days.
- Writer: IAM user `antcat-backup-writer`, one permission, `s3:PutObject` on this bucket. Its key is in `/root/.aws/credentials` on antcat-prod (profile `antcat-backup`, mode 600, never in git or project documents).

## Install on antcat-prod

```
install -m 755 dockerized_app/db-offsite/antcat-db-offsite /usr/local/sbin/antcat-db-offsite
install -m 644 dockerized_app/db-offsite/antcat-db-offsite.cron /etc/cron.d/antcat-db-offsite
```

Check: `cat /var/lib/antcat-db-offsite/last-run; journalctl -t antcat-db-offsite --since yesterday`. Off: `rm /etc/cron.d/antcat-db-offsite`.

## Restore

Reading needs an administrator's login (the writer key cannot read). In AWS CloudShell: `aws s3 cp s3://antcat-db-backups/daily/antcat-YYYY-MM-DD.sql.gz .`, compare `md5sum` with the object's `md5` metadata (`aws s3api head-object`), then load it as in the runbook, procedure 7.
