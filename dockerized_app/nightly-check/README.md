# Email when a nightly job fails

`antcat-nightly-check` runs on antcat-prod at 05:30. It checks that last night's AntWeb export, database dump, copy to S3 and deletion of old manual dumps all ended well, that the export's status column ("status act html") is filled for at least 13,000 names, and that at least 4 GB of disk are free. If not, it emails bfisher@calacademy.org. On Mondays it writes also when all is well: a missing Monday email means the check itself, or the app's email, has stopped. An outage of the site is watched separately (DigitalOcean uptime check).

The email goes out through the AntCat app, which holds the mail settings. No password is in these files.

## Install on antcat-prod

```
install -m 755 dockerized_app/nightly-check/antcat-nightly-check /usr/local/sbin/antcat-nightly-check
/usr/local/sbin/antcat-nightly-check --test
install -m 644 dockerized_app/nightly-check/antcat-nightly-check.cron /etc/cron.d/antcat-nightly-check
```

Look without sending: `antcat-nightly-check --print`. Log: `journalctl -t antcat-nightly-check`. Off: `rm /etc/cron.d/antcat-nightly-check`.
