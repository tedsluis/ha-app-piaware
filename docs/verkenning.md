# Verkenning (fase 0)

Uitgevoerd op 23-12-2026. Alleen leesacties; er is niets op de Yellow gewijzigd.
Elke regel hieronder is op het systeem, in de documentatie of in de broncode nagegaan.
"Opdracht" verwijst naar `~/ha-mgmt/piaware-app-prompt.md`.

## 1. Repository

`github.com/tedsluis/ha-app-piaware`, branch `main`, één commit (`b117c11 initial commit`)
met alleen `README.md` (één kopregel). Er is niets om op voort te bouwen en niets om te
verwijderen: de boom uit hoofdstuk 5.1 komt ernaast en `README.md` wordt in fase 1 herschreven.

## 2. Systeem (Yellow)

| Punt | Aangetroffen | Opdracht |
|---|---|---|
| HAOS / Core / Supervisor / Docker | 18.5 / 2026.12.3 / 2026.12.4 / 29.8.2, aarch64 | klopt |
| Schijf en geheugen | 823 GB vrij, 7848 MB geheugen | klopt |
| CLI | `ha apps` (aliassen `addons`, `app`), `ha store`, `ha apps rebuild` bestaat | klopt |
| Lokale apps | `/addons` bevat alleen `keycloak` en `linkding`; geen `piaware` | klopt |
| Stick | `0bda:2832` op `1-1.1`, serienummer gelijk aan de opdracht, 500 mA, achter hub `1a40:0101` | klopt |
| Kerneldriver | interface `1-1.1:1.0` is van `dvb_usb_rtl28xxu`; `rtl2832`, `rtl2832_sdr`, `r820t` geladen; `/dev/swradio0` en `/dev/dvb/adapter0` bestaan | klopt |
| Poorten 8080, 8081, 30003, 30005, 30104-30106 | vrij (de SSH-app draait op het hostnetwerk, dus dit is de host) | klopt |
| ADS-B-app | geen; 11 apps geïnstalleerd, alle gestart | klopt |
| API | `GET /api/config` geeft 200, Core 2026.12.3 `RUNNING`; `latitude`, `longitude` en `elevation` zijn aanwezig | klopt |
| `ha resolution info` | alleen het bekende `rpi_firmware_update_blocked` | - |
| Feature-flags Supervisor | `app_drop_net_raw: false`, `app_reduced_capabilities: false` | nieuw, zie 4 |
| `/run` in een app-container | geen tmpfs (gemeten in de SSH-container: alleen `/dev/shm` is tmpfs) | zie 4 |

Nieuw ten opzichte van de opdracht: op de hub hangt ook `10d7:b012` ("Actions general
adapter", pad `1-1.2`). Dat apparaat hoort niet bij deze app en wordt niet aangeraakt.

Werkplek: `podman` 6.2.0 en `skopeo` 1.25.1 aanwezig; `qemu-user-static`, `gh`, `hadolint`,
`shellcheck` en `yamllint` ontbreken (binfmt_misc bevat geen qemu-regels).

## 3. Documentatie

De paden in de opdracht bestaan niet meer als losse pagina's; de index
`contributors.home-assistant.io/apps/` verwijst naar `reference/` en `guides/`:
`reference/configuration`, `reference/security-rating`, `reference/files`,
`reference/environment`, `guides/dockerfile`, `guides/ingress`, `guides/options`,
`guides/services-discovery`, `guides/s6-overlay`, `guides/security`, `guides/communication`,
`guides/testing`, `guides/publishing`, `guides/presentation`, `guides/repository`,
`how-apps-work`, `first-app`.

Bevestigd zoals de opdracht het zegt: `build.yaml` verouderd; `BUILD_FROM` vervallen sinds
Supervisor 2026.04.0; labels bij een lokale build en `io.hass.type=app`; de drie
builder-acties en `apps-example`; `tmpfs: true` geeft alleen `/tmp`; interne hostnaam;
beveiligingsscore (start 5, ingress +2, eigen profiel +1, maximum 8); `services` kent alleen
`mqtt` en `mysql`; watchdog-notatie; `local_apps`; zoeken naar `config.yaml` op elke diepte;
`map` in lijstvorm; de linter `frenck/action-addon-linter@v2.21`.

### Afwijkingen en aanvullingen

| # | Opdracht | Aangetroffen | Bron | Gevolg |
|---|---|---|---|---|
| 1 | `arch`: alleen `aarch64` en `amd64` zijn geldig | `armhf`, `armv7` en `i386` worden nog aanvaard, met een waarschuwing | `reference/configuration` | geen; wij gebruiken alleen de twee geldige |
| 2 | Onbekend of de Supervisor iets doet met `unhealthy` | De Supervisor herstart een app waarvan de container `unhealthy` wordt, als de gebruiker Watchdog heeft aangezet (maximaal 5 pogingen met oplopende wachttijd). Een app met `HEALTHCHECK` heeft bovendien de toestand `startup` tot Docker hem gezond of ongezond noemt | Supervisor `apps/app.py` (`watchdog_container`, `_restart_after_problem`), `docker/monitor.py` | de `HEALTHCHECK` werkt dus naast de `watchdog`-URL; in fase 5 aantonen |
| 3 | Watchdog herstart bij geen antwoord onder 300 | Klopt, met twee details: de controle loopt alleen als de gebruiker Watchdog aanzet, en pas de tweede opeenvolgende mislukte controle leidt tot een herstart; time-out 10 s | Supervisor `misc/tasks.py`, `apps/app.py` | in `DOCS.md` vermelden dat Watchdog aan moet |
| 4 | Capabilities vervallen (aangekondigd) | Twee feature-flags: `app_drop_net_raw` (NET_RAW) en `app_reduced_capabilities` (AUDIT_WRITE, MKNOD, SETFCAP). Op de Yellow staan beide uit. Nieuwe installaties krijgen ze aan vanaf Supervisor 2026.12, alle installaties uiterlijk 2027.05 | blog 06-11-2026, Supervisor `docker/app.py`, `ha supervisor info` | de test "zonder deze capabilities" in fase 5 vraagt het aanzetten van de flags (systeembrede wijziging, dus akkoord nodig) of een proef met `podman --cap-drop` |
| 5 | `X-Forwarded-Prefix` vervangt `X-Ingress-Path` | Klopt; `X-Ingress-Path` verdwijnt in Core 2027.12. Wie de nieuwe header vertrouwt, zet `homeassistant: 2026.12.0` in `config.yaml`, omdat oudere Core-versies een waarde van de client doorlaten | blog 09-12-2026, `guides/ingress` | SkyAware met relatieve paden heeft geen van beide headers nodig; `homeassistant: 2026.12.0` alleen opnemen als we de header toch gebruiken |
| 6 | Ingress | De webserver moet alleen verbindingen van `172.30.32.2` aannemen | `guides/ingress` | botst met "de integratie bereikt de app via het interne netwerk"; opgelost in `decisions.md` D8 |
| 7 | Base image `bookworm` als uitwijk | De documentatie noemt alleen `trixie`; `docker-base` bouwt wel beide (`builder.yml`) | `guides/dockerfile`, `home-assistant/docker-base` | uitwijk blijft mogelijk |
| 8 | Base image bevat tempio | tempio 2026.07.0, s6-overlay 3.2.3.2, bashio 0.20.0 | `docker-base/debian/Dockerfile` | - |
| 9 | Optionele opties | Een lege optionele optie hoort niet in `options`; de documentatie zegt niet of hij in `options.json` ontbreekt of `null` is | `guides/options` | init-script behandelt ontbrekend, `null` en leeg gelijk; test in fase 3 |
| 10 | `image` | Eén naam voor de multi-arch-image, zonder tag en zonder `{arch}` | `guides/publishing` | fase 7 |
| 11 | CI | `apps-example` pint de builder-acties op een tag (`@2026.09.0`), de linter op `@v2.21`; `build-app.yaml` bevat een controle op de naam `home-assistant/apps-example` die je moet aanpassen | `apps-example` | wij pinnen op commit-SHA (opdracht fase 7) |
| 12 | Discovery voor een eigen servicenaam | De Supervisor weigert alleen een service die niet in `discovery` van de app staat; de naam zelf wordt niet tegen een lijst gecontroleerd. Wat Core met zo'n bericht doet, is nog niet nagegaan | Supervisor `api/discovery.py` | technisch mogelijk zonder wijziging in de Supervisor; uitwerken in fase 6 |

Niet gelezen: `build-a-real-app`, `bashio`, `supervisor-api` en het blog van 17-11-2026 over
de multicast-plugin. Die lees ik wanneer de betreffende fase erom vraagt.

## 4. FlightAware

- **Versies.** piaware, dump1090 en piaware_builder hebben tag `v11.1` als nieuwste.
  `piaware_builder/sensible-build.sh` pint piaware v11.1, tcllauncher v1.10, dump1090 v11.1,
  mlat-client v0.2.13 en dump978 v11.1 en kent `bullseye`, `bookworm` en `trixie`.
- **Apt-repository** (`flightaware.com/adsb/piaware/files/packages`, `Release` van 09-09-2026):
  `Architectures: armhf arm64` voor zowel `trixie` als `bookworm`. Voor arm64/trixie bestaan
  `piaware 11.1`, `dump1090-fa 11.1` en `piaware-web 11.1`. **Er is geen amd64.**
- **Installatieroute.** aarch64 uit de apt-repository; amd64 in een builder-stage uit de
  bron (`piaware_builder` en `dump1090`, tag `v11.1`).
- **librtlsdr.** Debian bouwt `rtl-sdr` 2.0.2-2 (trixie) en 0.6.0-4 (bookworm) met
  `-DDETACH_KERNEL_DRIVER=ON` (`debian/rules`). Een eigen build is naar verwachting niet nodig;
  in fase 4 aantonen op de stick.
- **Stickkeuze.** `dump1090-fa --device <index|serienummer>` zoekt op exact serienummer, dan
  op begin, dan op eind. `--ppm` en `--gain` zijn opdrachtregelopties; adaptieve gain via
  `--adaptive-range` en `--adaptive-burst`.
- **Externe bron.** dump1090-fa kan niet zelf naar een andere host verbinden: `--net-only`
  luistert alleen (Beast-invoer op 30004 en 30104). Zie `decisions.md` D6.
- **Feeder-ID.** piaware leest eerst `feeder-id` uit de configuratie en anders
  `<cachedir>/feeder_id`; een nieuw toegewezen ID schrijft het zelf naar dat bestand. Let op:
  `login.tcl` logt dan de regel `my feeder ID is <volledige ID>`. Zie `decisions.md` D9.
- **Afhankelijkheden van het pakket.** `piaware` hangt af van `rsyslog`, `net-tools` en
  `iproute2`. `rsyslog` is in de container niet nodig (we loggen met `-plainlog`); `net-tools`
  wel, want piaware kijkt met `netstat` of er op de ontvangerpoort wordt geluisterd.

### Roept piaware `systemctl` aan bij `receiver-type other`?

Alle aanroepen lopen via `package/fa_services.tcl`. `systemctl` wordt alleen gebruikt als
`/run/systemd/system` bestaat; anders zoekt piaware scripts in `/etc/init.d`.

| Aanleiding | Code | Bij `receiver-type other` in de container |
|---|---|---|
| Geen berichten of geen luisterende decoder | `faup.tcl` `check_traffic`, `adsb_program_alive` | Niet: de servicenaam voor `other` is leeg (`piaware.tcl` `receiver_local_service`), dus alleen een nieuwe verbindingspoging |
| FlightAware stuurt een nieuwe positie (meer dan ±250 m verschil) | `faup.tcl` `do_location_restart` | Wel, onvoorwaardelijk: `attempt_service_restart dump1090` en `skyaware978`. Zonder systemd en zonder `/etc/init.d/dump1090*` eindigt dat met de logregel `can't restart dump1090, no services that look like dump1090 found`. Onschadelijk, maar dump1090-fa wordt dus **niet** herstart en neemt de nieuwe positie niet over |
| Update-opdracht van FlightAware (ook `restart_receiver`, `reboot`, `halt`) | `update.tcl` | Niet: geweigerd zolang `allow-auto-updates` en `allow-manual-updates` op `no` staan (de standaard) |
| piaware herstart zichzelf | `helpers.tcl` `restart_piaware` | Alleen na een toegestane update, dus niet |

Gevolg: het apt-pakket mag geen init-scripts achterlaten die piaware kan vinden
(`/etc/init.d/dump1090-fa`); dat controleer ik in fase 2. De positie voor dump1090-fa komt uit
de opties of uit Home Assistant, niet van FlightAware.

## 5. Bouwen

- `amd64`: `podman build` op de werkplek.
- `aarch64`: keuze voor Ted, zie `PROGRESS.md` (qemu op de werkplek, of pas in fase 4 op de
  Yellow via de Supervisor).
- Linters als container met `podman`: `hadolint/hadolint`, `koalaman/shellcheck`,
  `cytopia/yamllint` en de image van `frenck/action-addon-linter`.
- Base image: `ghcr.io/home-assistant/base-debian:trixie`, digest van de multi-arch-index op
  23-12-2026 `sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e`
  (amd64 `2b66f602…`, arm64 `fb623ddf…`).

## 6. Bronnen

- Systeem: `ha info`, `ha apps`, `ha store`, `ha supervisor info`, `ha resolution info`,
  `/sys/bus/usb`, `/proc/mounts`, `lsmod` via `./harun`; `GET /api/config`.
- Documentatie: `contributors.home-assistant.io/apps/` en de blogs van 02-04, 06-11 en
  09-12-2026.
- Broncode: `home-assistant/supervisor` commit `96387b7` (23-12-2026),
  `home-assistant/docker-base` `eac3102`, `home-assistant/apps-example` `78c6864`,
  `flightaware/piaware`, `dump1090` en `piaware_builder` op `v11.1`.
- `sources.debian.org` voor `rtl-sdr/debian/rules`.
