# redmi-pad2-tweaks

Reversible debloat and storage fixes for the **Redmi Pad 2 9.7" 4G** (model `2603ARP14G`,
HyperOS 3, global build) over adb, without root.

> **Status: experimental. Use it at your own risk.** The package groups and the storage steps
> were applied by hand to one tablet (HyperOS `OS3.0.308.0.WDNMIXM`, Android 16) on 2026-12-22,
> and the tablet kept running normally through a restart. The script itself was written
> afterwards from that session and is tested offline against a fake adb. On 2026-12-24 its
> report was run on that tablet and matched the hand-made changes package for package, and
> `--animations off` / `--animations default` worked there. The removal, undo and storage
> modes have not been run on a tablet by the script itself.

This project is not affiliated with Xiaomi or Google.

## What it does

Without options the script only **reports**: the state of every package group, where shared
storage lives, the SD card, Private DNS and animation settings. Every change is opt-in.

| Option | Effect |
|---|---|
| `--remove GROUP` | Remove a package group for the current user (`pm uninstall -k --user 0`). Apps that refuse removal are disabled instead. |
| `--undo GROUP` | Bring a group back. |
| `--expert` | Needed for `--remove expert`. |
| `--storage-internal` | Move shared storage from an SD card set up as internal storage back to the tablet's memory. Copies the files, deletes nothing. |
| `--sd-portable DISK --confirm-erase` | **Erase** the SD card and make it a normal removable card. Refused while shared storage still lives on it. |
| `--private-dns HOST` / `off` | Android's Private DNS, e.g. `dns.adguard-dns.com`. |
| `--animations off` / `default` | Animation scales to 0, or back to 1. |

Removal applies to the current user only. The system copy stays, nothing is flashed, the
bootloader stays locked, and updates keep working. A HyperOS update may bring some apps back:
run the report again afterwards.

## Package groups

| Group | Contents |
|---|---|
| `ads` | Xiaomi analytics, the system ad service (`msa`), usage telemetry, feedback services, the partner-app auto-installer |
| `apps` | Mi Browser, Mi Music, Mi Video, Cleaner, Mi Cloud and its backup, YouTube Music, Google TV, Meet, Drive, Google One, Chromebook app streaming. FM radio is deliberately not included. |
| `account` | Mi Account and two helpers. Only for tablets with **no Xiaomi account** signed in. |
| `google-replaced` | File Manager, photo editor parts, quick phrases, scanner and QR, AI vision, calculator, each with a Google replacement. The calculator is skipped until Google Calculator is installed. |
| `expert` | Gallery (screenshot preview goes), Xiaomi Service Framework (Xiaomi apps and the Xiaomi clock's alarms break), Find device (factory reset from Settings stops working), Mi Cloud SDK (rated unsafe by UAD-NG). |

The script never touches a fixed list of packages, whatever is asked, including
`com.miui.powerkeeper` (reported to boot-loop Redmi Pads), the Security app and its parts, the
system updater, the launcher, `joyose`, Google Play services and the Play Store.

Package ratings follow [Universal Android Debloater Next Generation](https://github.com/Universal-Debloater-Alliance/universal-android-debloater-next-generation),
narrowed by what was seen on the test tablet.

## SD card as internal storage

If a card set up as internal storage (adopted storage) is removed or fails while shared
storage lives on it, apps can no longer save anything. HyperOS has no menu to undo this. The
order that worked on the test tablet:

```bash
./redmi-pad2-tweaks.sh --storage-internal                        # with the card still inserted
./redmi-pad2-tweaks.sh                                           # note the disk id in the report
./redmi-pad2-tweaks.sh --sd-portable disk:179,0 --confirm-erase  # erases the card
```

## Usage

1. Turn on Developer options (Settings → About tablet → tap the OS version 7 times) and
   **USB debugging**, or **Wireless debugging** and pair with `adb pair`.
2. Run the report, then the changes you want:
   ```bash
   ./redmi-pad2-tweaks.sh
   ./redmi-pad2-tweaks.sh --remove ads --remove apps
   ```
3. Wait 30 seconds before restarting: Android saves app state after a short delay.

Environment: `ADB=/path/to/adb`, `ANDROID_SERIAL` (to pick one device), `DEVICE_MODEL`
(default `2603ARP14G`). Exit codes: `0` ok, `1` error, `2` usage error.

## Tests

```bash
bash tests/test_tweaks.sh   # offline, against a fake adb
```

## License

MIT, see [LICENSE](LICENSE).
