#!/bin/sh
set -eu

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
    libegl1 libgl1 libgl1-mesa-dri libgomp1 libice6 libsm6 \
    libx11-6 libxfixes3 libxi6 libxkbcommon0 libxrender1
rm -r /var/lib/apt/lists/*

python3 -m pip install --no-cache-dir \
    'python-dotenv>=1,<2' 'jsonschema>=4.23,<5' 'numpy>=2.1,<3' \
    'Pillow>=11,<12' 'scikit-image>=0.25,<1' 'scipy>=1.14,<2' \
    shapely==2.1.2 manifold3d==3.5.4 requests==2.32.5

runtime_tmp=$(mktemp -d)
trap 'rm -r "$runtime_tmp"' EXIT
curl -fsSL --retry 2 https://registry.npmjs.org/@anthropic-ai/claude-code-linux-x64/-/claude-code-linux-x64-2.1.268.tgz -o "$runtime_tmp/claude.tgz"
python3 - "$runtime_tmp/claude.tgz" <<'PY'
import base64
import hashlib
import sys

expected = base64.b64decode("jDLnHS2AjeU2dcencmLFSwOLoikSaekS5eIddKsGAWKrOW6sjs4nado+9L1S92nK+ll7SKEERt3uBLlwHZVeTA==")
with open(sys.argv[1], "rb") as archive:
    if hashlib.file_digest(archive, "sha512").digest() != expected:
        sys.exit("Claude Code archive checksum mismatch")
PY
tar -xzf "$runtime_tmp/claude.tgz" -C "$runtime_tmp" package/claude
install -m 0755 "$runtime_tmp/package/claude" /usr/local/bin/claude

blender_archive=blender-5.2.1-linux-x64.tar.xz
curl -fsSL --retry 2 "https://download.blender.org/release/Blender5.2/$blender_archive" -o "$runtime_tmp/$blender_archive"
(cd "$runtime_tmp" && printf '%s  %s\n' a31f524fa99a527d3d52b7f5aaa68c34e1a19d5a1c9473f79c5cc610fd5b10e9 "$blender_archive" | sha256sum -c -)
tar -xJf "$runtime_tmp/$blender_archive" -C /opt
ln -s /opt/blender-5.2.1-linux-x64/blender /usr/local/bin/blender

claude --version
blender --background --factory-startup --python-exit-code 1 --python-expr '
import bpy
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
scene.render.resolution_x = 32
scene.render.resolution_y = 32
scene.render.resolution_percentage = 100
scene.render.filepath = "'"$runtime_tmp"'/smoke.png"
bpy.ops.render.render(write_still=True)
'
test -s "$runtime_tmp/smoke.png"
