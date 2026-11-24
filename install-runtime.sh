#!/bin/sh
set -eu

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
    libegl1 libgl1 libgl1-mesa-dri libgomp1 libice6 libsm6 \
    libx11-6 libxfixes3 libxi6 libxkbcommon0 libxrender1

python3 -m pip install --no-cache-dir \
    'python-dotenv>=1,<2' 'jsonschema>=4.23,<5' 'numpy>=2.1,<3' \
    'Pillow>=11,<12' 'scikit-image>=0.25,<1' 'scipy>=1.14,<2' \
    shapely==2.1.2 manifold3d==3.5.4 requests==2.32.5

runtime_tmp=$(mktemp -d)
trap 'rm -rf "$runtime_tmp"' EXIT
curl -fsSL --retry 3 https://accio-sg1-file.oss-ap-southeast-1.aliyuncs.com/wheelhouse/stable-model-proxy/install.sh -o "$runtime_tmp/model-proxy-install.sh"
XDG_DATA_HOME=/opt/model-proxy/share bash "$runtime_tmp/model-proxy-install.sh" \
    --version "${MODEL_PROXY_VERSION:-0.2.0}" --method venv \
    --python "$(command -v python3)" --bin-dir /usr/local/bin
model-proxy --version

install -d /opt/frontier3d
cat > /opt/frontier3d/start_model_proxy.py <<'MODEL_PROXY_PY'
"""Start the sandbox-local Phoenix proxy and print its Anthropic base URL."""
import json
import os
import subprocess
from pathlib import Path

import requests


def start():
    os.umask(0o077)
    credentials = json.loads(Path('/tmp/frontier3d-are/claude-provider.json').read_text())
    headers = {
        'tenant': credentials['tenant'],
        'empId': credentials['empId'],
        'iai-tag': 'gw-test',
        'x-eval-domain-proxy': 'https://iai.alibaba-inc.com',
        'x-eval-token': credentials['token'],
        'x-eval-timeout': '3600',
    }
    command = [
        'model-proxy', 'start',
        'https://phoenix-gw-eval.alibaba.com/eval/dashscope/chat/completions',
        '--name', 'frontier3d-deepseek', '--host', '127.0.0.1',
        '--upstream-protocol', 'openai-chat', '--retry', '3',
        '--body', '{"preserve_thinking":true}',
    ]
    for key, value in headers.items():
        command.extend(['-H', f'{key}: {value}'])
    result = subprocess.run(command, text=True, capture_output=True)
    if result.returncode:
        message = result.stderr
        for value in credentials.values():
            if value:
                message = message.replace(str(value), '[redacted]')
        raise RuntimeError('model-proxy start failed: ' + message[:500])
    url = result.stdout.strip()
    if not url.startswith('http://127.0.0.1:'):
        raise RuntimeError('model-proxy returned an unexpected local URL')
    requests.get(url + '/health', timeout=10).raise_for_status()
    return url


if __name__ == '__main__':
    print(start())
MODEL_PROXY_PY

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

# Match the paths and dependency versions used by ARE's prepare-verse step.
: "${VERSE_REV:=a2b42591f3f0404e6dec28fceb1b2197a21cf4ab}"
: "${VERSE_PYTHON_VERSION:=3.13.7}"
: "${NODE_VERSION:=22.16.0}"
: "${PUPPETEER_CACHE_DIR:=/opt/are/chrome}"
export PUPPETEER_CACHE_DIR
verse_dir=/opt/3dcodeverse
install -d "$verse_dir" "$PUPPETEER_CACHE_DIR"
curl -fsSL --retry 3 --max-time 180 \
    "https://codeload.github.com/gaoypeng/3dcodeverse/tar.gz/$VERSE_REV" \
    -o "$runtime_tmp/verse.tar.gz"
tar -xzf "$runtime_tmp/verse.tar.gz" --strip-components=1 -C "$verse_dir"

python3 - "$verse_dir/harness/claude-agents/3d-judge.md" <<'PY'
import sys
from pathlib import Path

judge = Path(sys.argv[1])
text = judge.read_text()
if 'model: opus\n' not in text:
    raise SystemExit('Unexpected 3DCodeVerse judge model declaration')
judge.write_text(text.replace('model: opus\n', 'model: inherit\n', 1))
PY

curl -fsSL --retry 3 --max-time 180 \
    "https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-linux-x64.tar.xz" \
    -o "$runtime_tmp/node.tar.xz"
tar -xJf "$runtime_tmp/node.tar.xz" --strip-components=1 -C /usr/local
node --version
npm --version

python3 -m venv "$runtime_tmp/bootstrap"
"$runtime_tmp/bootstrap/bin/python" -m pip install --no-cache-dir uv==0.9.7
export UV_PYTHON_INSTALL_DIR=/opt/are/python UV_CONCURRENT_DOWNLOADS=4 UV_HTTP_TIMEOUT=600
"$runtime_tmp/bootstrap/bin/uv" venv --python "$VERSE_PYTHON_VERSION" /opt/are/verse
"$runtime_tmp/bootstrap/bin/uv" pip install --no-cache --python /opt/are/verse/bin/python \
    -e "$verse_dir/harness[cad,mesh]"
/opt/are/verse/bin/python -c 'import cadquery; assert cadquery.Workplane("XY").box(1, 1, 1).val().isValid()'

(
    cd "$verse_dir/harness/runtime_js"
    PUPPETEER_SKIP_DOWNLOAD=true npm ci --no-audit --no-fund \
        --fetch-retries=5 --fetch-retry-mintimeout=1000 --fetch-retry-maxtimeout=10000 \
        --fetch-timeout=600000 --maxsockets=4
    npx --no-install puppeteer browsers install chrome --install-deps
    node - <<'JS'
const {launchBrowser} = require('./gpu_launch.cjs');
(async () => {
  const handle = await launchBrowser({gpu: 'off'});
  try {
    console.log('CAD renderer:', handle.renderer);
  } finally {
    await handle.release();
  }
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
JS
)

chmod -R a+rX /opt/are/python /opt/are/verse "$verse_dir" "$PUPPETEER_CACHE_DIR"
rm -rf /var/lib/apt/lists/*
