# F-Droid preflight

This directory contains the inputs for the manual
[`F-Droid preflight`](../workflows/fdroid-preflight.yml) GitHub Actions
workflow.

## What the workflow does

1. Verifies that the pinned metadata fixture matches Almighty Amp v2.1.0
   (versionCode 70) and that the `v2.1.0` tag still resolves to commit
   `07d036b2b05a02c19700761d7863f1d959a21c78`.
2. Fetches the official `fdroid/fdroiddata` and `fdroid/fdroidserver`
   repositories from GitLab at pinned commits.
3. Copies the fixture into the fdroiddata checkout. If upstream fdroiddata
   already contains `metadata/ir.gamerunner.almightyamp.yml`, the workflow
   requires it to be byte-identical instead of overwriting it.
4. Runs the official `registry.gitlab.com/fdroid/fdroidserver:buildserver`
   image and executes:
   - `fdroid readmeta`
   - `fdroid lint ir.gamerunner.almightyamp`
   - `fdroid fetchsrclibs --verbose ir.gamerunner.almightyamp:70`
   - a check that `build/srclib/flutter` exists and reports its Git revision
   - `fdroid build --verbose --on-server --no-tarball ir.gamerunner.almightyamp:70`
5. Uploads logs and diagnostics as the `fdroid-preflight-diagnostics` artifact.
   If the build succeeds, the unsigned APK is uploaded separately as the
   `fdroid-preflight-v2.1.0-unsigned-apk` artifact.

It never signs, tags, publishes, creates a release, pushes metadata, or opens an
F-Droid merge request.

## Why the metadata lives here

The intended metadata currently exists only on a local, unpublished branch in
the developer's fdroiddata checkout. It has not been pushed to fdroiddata
upstream. To make the preflight reproducible without inventing a second recipe,
the workflow uses a byte-for-byte copy of that exact intended file:

```
metadata/ir.gamerunner.almightyamp.yml
```

Do not edit this copy independently of the metadata intended for submission.
When the real fdroiddata file changes, update this fixture from that file and
keep the workflow's version, versionCode, commit, and tag assertions in sync.

## Why `--on-server` instead of `--server`

`fdroid build --server` starts the production build-server VM through
Vagrant/libvirt and requires nested virtualization. GitHub-hosted runners do
not provide that. `--on-server` is the flag F-Droid uses *inside* the
build-server VM; running it in the official buildserver image exercises the
same in-VM command path without Vagrant. It also allows F-Droid's
`auto_install_ndk` step to install the NDK required by the metadata.

## Why srclibs are fetched separately

`fdroid build --on-server` assumes `build/srclib/` has already been populated.
In the production flow the host runs `fdroid build --server`, which clones the
srclibs and copies them into the buildserver VM before invoking the in-VM
build. This workflow bypasses the host side, so it must perform that setup
itself. It uses the official `fetchsrclibs` plugin from fdroidserver's
`examples/` directory, which exists specifically to prepare srclibs for
`fdroid build --on-server`.

After fetching, the workflow verifies that `build/srclib/flutter` is a real Git
checkout and reports its path and revision before starting the build. Without
this step the metadata's prebuild command fails with
`fatal: cannot change to '/build/build/srclib/flutter': No such file or
directory`.

## Triggering

Run the workflow manually from the repository's **Actions** tab:

1. Select **F-Droid preflight**.
2. Choose **Run workflow** on the desired branch.
3. Optionally override the pinned fdroiddata or fdroidserver commit.

The workflow is intentionally `workflow_dispatch`-only.
