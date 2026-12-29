# Security

## Reporting a problem

Please report a security problem privately, not in a public issue:

1. Go to <https://github.com/tedsluis/ha-app-piaware/security/advisories/new>
   ("Report a vulnerability" on the Security tab of the repository).
2. Describe what you found, the version of the app and how to reproduce it.

Do not include your feeder ID, the exact position of your receiver or tokens of
Home Assistant in the report.

This app is maintained by one person in spare time. You can expect a first
answer within a week. A fix is released as a new version of the app; the
changelog mentions it.

## Supported versions

Only the newest version receives fixes.

## What is in scope

The files in this repository and the image built from it: the service scripts,
the web server configuration, the AppArmor profile and the build. Problems in
the bundled software (piaware, dump1090-fa, tar1090, graphs1090, lighttpd and
others) are best reported to their own projects; tell us as well when this app
makes such a problem reachable.

## Known risks

The documentation describes the risks that are accepted by design, among them
the data of other receivers that the map of this app draws inside Home
Assistant. See "A map and graphs per receiver" and "Known limitations" in
[piaware/DOCS.md](piaware/DOCS.md).
