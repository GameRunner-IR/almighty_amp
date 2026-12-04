#!/bin/bash
#
# Runs the official F-Droid tooling inside
# registry.gitlab.com/fdroid/fdroidserver:buildserver.
#
# This is the in-container half of .github/workflows/fdroid-preflight.yml.
# All arguments are passed to `fdroid`. The script is run as root, then drops
# to the image's unprivileged `vagrant` user through sudo, matching the
# official F-Droid buildserver flow. `fdroid build --on-server` removes sudo
# inside this disposable container, so every invocation gets a fresh container.
#
set -euo pipefail

. /etc/profile

: "${home_vagrant:=/home/vagrant}"
: "${fdroidserver:=$home_vagrant/fdroidserver}"
export PATH="${fdroidserver}:${PATH}"
export PYTHONPATH="${fdroidserver}:${fdroidserver}/examples"
export GRADLE_USER_HOME="${home_vagrant}/.gradle"
export TERM="${TERM:-dumb}"

# `fdroid build` expects these directories to exist and be writable by the
# unprivileged build user. The fdroiddata checkout itself is bind-mounted.
mkdir -p /build/build /build/logs /build/repo /build/tmp /build/unsigned
mkdir -p "${home_vagrant}/.android" "${home_vagrant}/.gradle"
chown -R vagrant:vagrant \
    /build/build /build/logs /build/repo /build/tmp /build/unsigned \
    "${home_vagrant}/.android" "${home_vagrant}/.gradle" "${fdroidserver}"
# Let fdroid create any other top-level working directory it may need.
chown vagrant:vagrant /build
# Match the official CI, which hands the fdroiddata .git directory to the
# build user so any git command run there is not rejected as a dubious
# ownership repository.
if [ -d /build/.git ]; then
    chown -R vagrant:vagrant /build/.git
fi

cd /build
exec sudo --preserve-env --user vagrant \
    env PATH="${fdroidserver}:${PATH}" \
    env PYTHONPATH="${fdroidserver}:${fdroidserver}/examples" \
    env PYTHONUNBUFFERED=true \
    env TERM="${TERM}" \
    env HOME="${home_vagrant}" \
    env GRADLE_USER_HOME="${GRADLE_USER_HOME}" \
    env ANDROID_HOME="${ANDROID_HOME:-/opt/android-sdk}" \
    env ANDROID_SDK_ROOT="${ANDROID_HOME:-/opt/android-sdk}" \
    fdroid "$@"
