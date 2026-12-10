#!/bin/sh
# Builds the Debian packages of Hamster for KDE from this checkout:
# hamsterprojekt-kde (the Qt windows) and hamsterprojekt-plasma-widget
# (the Plasma panel widget). They need
# hamsterprojekt-service, the Hamster service, which is built from
# https://github.com/HamsterProjekt/hamster (its debian/build.sh) and is in
# HamsterProjekt's apt repository.
#
#   debian/build.sh [--version VERSION] [--podman IMAGE] [--out DIR]
#
#   --version  the version of the packages; default DATE~dev.COMMIT, which
#              is older than the releases CI builds that day
#   --podman   build inside a container of IMAGE (e.g. ubuntu:26.04), so
#              that no build dependencies are needed here
#   --out      where the .deb files go (default: dist/)
#
# Without --podman it needs dpkg-dev, debhelper and dh-python
# (`sudo apt build-dep ./` installs them). The checkout
# is copied first, with uncommitted changes; nothing is written into it
# except the packages. Install them with
#   sudo apt install ./dist/hamsterprojekt-kde_*.deb ./dist/hamsterprojekt-plasma-widget_*.deb
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
version=
image=
out="$here/dist"
while [ $# -gt 0 ]; do
    case "$1" in
        --version) version="$2"; shift 2 ;;
        --podman) image="$2"; shift 2 ;;
        --out) out="$2"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown argument: $1 (see --help)" >&2; exit 2 ;;
    esac
done
if [ -z "$version" ]; then
    commit="$(git -C "$here" rev-parse --short HEAD 2>/dev/null || echo local)"
    version="$(date -u +%Y.%m.%d)~dev.$commit"
fi
mkdir -p "$out"
out="$(cd "$out" && pwd)"

if [ -n "$image" ]; then
    exec podman run --rm -v "$here:/src:ro,z" -v "$out:/out:z" -e DEBIAN_FRONTEND=noninteractive \
        "$image" sh -c "apt-get update -qq && apt-get install -y -qq --no-install-recommends \
            git build-essential dpkg-dev debhelper dh-python python3 > /dev/null \
            && git config --global --add safe.directory /src \
            && sh /src/debian/build.sh --version '$version' --out /out"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
src="$work/hamsterprojekt-kde-$version"
mkdir "$src"
# the files of the checkout, committed or not, without the ignored ones
(cd "$here" && git ls-files -z --cached --others --exclude-standard \
    | xargs -0 -I{} sh -c 'test -e "{}" && echo "{}"' | tar -cf - -T -) | tar -xf - -C "$src"

# the widget's version, so that Plasma and the tracking settings see each
# package as newer than the last
python3 - "$src/plasmoid/metadata.json" "$version" <<'PY'
import json, sys
path, version = sys.argv[1], sys.argv[2]
with open(path) as f:
    data = json.load(f)
data["KPlugin"]["Version"] = version
with open(path, "w") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
PY
cat > "$src/debian/changelog" <<CHANGELOG
hamsterprojekt-kde ($version) stable; urgency=medium

  * Built from $(git -C "$here" rev-parse HEAD 2>/dev/null || echo "a checkout").

 -- HamsterProjekt <hamsterprojekt@users.noreply.github.com>  $(date -R -u)
CHANGELOG

(cd "$src" && dpkg-buildpackage -us -uc -b)
cp "$work"/*.deb "$out/"
echo "Packages in $out:"
for deb in "$work"/*.deb; do echo "    ${deb##*/}"; done
