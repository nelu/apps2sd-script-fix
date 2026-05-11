# Apps2SD Script Fix

Magisk module and release pipeline for fixing Apps2SD Pro boot-time folder mounts on rooted Android devices where external SD storage becomes available too late for Apps2SD's generated mount script.

Repository: `https://github.com/nelu/apps2sd-script-fix`

## Problem

On the target device, Apps2SD Pro creates and runs a boot script at:

- `/data/adb/service.d/00000000apps2sd.sh`
- which launches `/data/adb/00000000apps2sd-main.sh`

The generated script is responsible for:

- mounting the second partition at `/data/sdext2`
- remounting Folder Mount targets such as:
  - `/storage/emulated/0/Android/data/com.twentyfourpay`
  - `/storage/emulated/0/WhatsApp`

The stock generated script failed because of two issues:

1. It could call `/apps2sd` instead of `/data/adb/apps2sd`
2. It ran before the external SD card was fully available through `vold`

On this device, `sys.boot_completed=1` was not enough. `vold` still delayed SD scanning because of secure keyguard / unlock timing, so Apps2SD saw errors like:

- `/dev/block/vold/public:179,1 not found`
- `Source directory doesn't exist`

## Device Context

The fix was developed against this environment:

- Sony `G8441`
- Android `9` / SDK `28`
- rooted with Magisk `30.6`
- external SD exposed as:
  - raw path: `/mnt/media_rw/3E22-9146`
  - user path: `/storage/3E22-9146`
- Android storage stack uses `sdcardfs`
- Apps2SD package: `in.co.pricealert.apps2sd`

Apps2SD folder mounts observed in the generated script:

- `com.twentyfourpay`
  - source: `/mnt/media_rw/3E22-9146/Apps2SD/Android/data/com.twentyfourpay`
  - target: `/mnt/runtime/default/emulated/0/Android/data/com.twentyfourpay`
- `WhatsApp`
  - source: `/mnt/media_rw/3E22-9146/Apps2SDFM/Android/other/.com.whatsapp`
  - target: `/mnt/runtime/default/emulated/0/WhatsApp`

## Key Findings

### Apps2SD boot stage

Apps2SD runs from Magisk `service.d`, which means it runs in Magisk `late_start service`.

That is:

- later than `post-fs-data`
- later than module mounting
- earlier than guaranteed external SD readiness on this device

### Apps2SD regeneration behavior

Apps2SD regenerates `/data/adb/00000000apps2sd-main.sh` when folder-mount configuration changes.

That means patching the file once is not enough if Apps2SD later recreates it.

### Why `post-fs-data` alone is insufficient

`post-fs-data.sh` can patch an early copy of the generated script, but Apps2SD may regenerate the script again later during its own `service.d` phase.

### Why `service.sh` is required

The reliable fix is to patch the final generated script after Apps2SD has written it, then execute the patched version.

That is why this module includes:

- `post-fs-data.sh`
- `service.sh`

The late `service.sh` path is the one that makes the final setup reliable.

## What This Module Does

The module patches `/data/adb/00000000apps2sd-main.sh` by pattern on every boot.

It does not replace Apps2SD's workflow. It lets Apps2SD generate the script, then repairs it.

### Patch behavior

The module:

1. removes any previously injected block marked by:
   - `# apps2sd-script-fix begin`
   - `# apps2sd-script-fix end`
2. normalizes helper path usage:
   - `/apps2sd sdcardfsm ...` -> `/data/adb/apps2sd sdcardfsm ...`
3. derives the active SD paths from the generated script itself
4. injects waits for:
   - `sys.boot_completed=1`
   - `/dev/block/vold/public:179,1`
   - `/mnt/media_rw/<UUID>`
   - `/storage/<UUID>`
   - every `sdcardfsm` source path found in the generated script
5. in the late-stage service path, executes the patched script

This makes the fix resilient to Apps2SD regeneration and additional folder mounts.

## Module Layout

Module root:

- `magisk/apps2sd-script-fix/`

Important files:

- `module.prop`
- `customize.sh`
- `post-fs-data.sh`
- `service.sh`
- `skip_mount`
- `META-INF/com/google/android/update-binary`
- `META-INF/com/google/android/updater-script`

## How It Works

### `post-fs-data.sh`

Early safety pass.

It:

- waits for the Apps2SD generated script to exist
- strips any prior injected block
- normalizes helper path references
- injects SD readiness waits
- writes the patched script back

This pass is useful, but not sufficient by itself if Apps2SD regenerates the script later.

### `service.sh`

Late corrective pass.

It:

- waits for the generated script to exist in its final form
- strips prior injected blocks
- normalizes helper path references
- injects SD readiness waits
- rewrites the final generated script
- executes the patched script

This is the stage that ensures the final folder mounts come up reliably after Apps2SD's own `service.d` processing.

## Logs

Module logs:

- `/data/local/tmp/apps2sd-script-fix.log`
- `/data/local/tmp/apps2sd-script-fix-service.log`

Apps2SD log:

- `/data/apps2sd-log/apps2sd-mount-script.log`

Typical successful service-stage log:

```text
patched and executing /data/adb/00000000apps2sd-main.sh using storage=/storage/3E22-9146 media=/mnt/media_rw/3E22-9146
script exit=0
```

## Installation

### Via Magisk app

Build or download the flashable zip, then install it from the Magisk app.

### Manual development install

During development, the module was copied into:

- `/data/adb/modules/apps2sd-script-fix`

and tested by rebooting the device.

## Verification

After reboot, verify:

```sh
adb shell su -c "mount | grep -E 'com.twentyfourpay|/WhatsApp'"
adb shell su -c "sed -n '1,120p' /data/local/tmp/apps2sd-script-fix-service.log"
adb shell su -c "sed -n '1,20p' /data/apps2sd-log/apps2sd-mount-script.log"
```

Expected result:

- both `com.twentyfourpay` and `WhatsApp` appear mounted through `sdcardfs`
- Apps2SD log no longer reports:
  - `/dev/block/vold/public:179,1 not found`
  - `Source directory doesn't exist`
  - `/apps2sd: not found`

## Release Pipeline

Workflow:

- `.github/workflows/release-magisk-module.yml`

Triggers:

- tag push matching `v*`
- manual `workflow_dispatch`

Pipeline steps:

1. checkout repository
2. read module metadata from `magisk/apps2sd-script-fix/module.prop`
3. build a flashable Magisk zip from the module root
4. upload the zip as a workflow artifact
5. publish the zip to the GitHub release on tag builds

Produced asset name:

- `apps2sd-script-fix-v<version>.zip`

## Publishing

1. update `version` and `versionCode` in `magisk/apps2sd-script-fix/module.prop`
2. commit changes
3. create and push a tag, for example:

```sh
git tag v1.0.1
git push origin v1.0.1
```

GitHub Actions will build and publish the release zip.

## Notes About Apps2SD Behavior

Classic Apps2SD app linking on the second partition is symlink-based.

Folder Mount / external data mounts like:

- `Android/data/...`
- `WhatsApp`
- `obb`

are bind-style remounts and, on this device, are implemented through `sdcardfsm` and show up as `sdcardfs` mounts.

## Limitations

- The module assumes Apps2SD still uses `/data/adb/00000000apps2sd-main.sh`
- The module derives current sources from `sdcardfsm` lines; if Apps2SD changes script structure significantly, the parser may need updates
- The fix is designed around the observed Android 9 + Magisk + Apps2SD behavior on this device

## Repository Status

This repository intentionally focuses on the module and its release pipeline.

It does not try to modify Apps2SD's internal database or replace Apps2SD's folder-mount model. It only patches the generated boot script at the correct time so Apps2SD can succeed on devices where SD readiness is delayed.
