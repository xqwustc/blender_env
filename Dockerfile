FROM accio-agentic-rl-registry-vpc.ap-southeast-1.cr.aliyuncs.com/accio-agentic-rl/are:rollout-base-24.04-py3.12-v1

ARG MODEL_PROXY_VERSION=0.2.0
ARG VERSE_REV=a2b42591f3f0404e6dec28fceb1b2197a21cf4ab
ARG VERSE_PYTHON_VERSION=3.13.7
ARG NODE_VERSION=22.16.0

RUN sed -i \
    -e 's|http://archive.ubuntu.com/ubuntu|http://mirrors.aliyun.com/ubuntu|g' \
    -e 's|http://security.ubuntu.com/ubuntu|http://mirrors.aliyun.com/ubuntu|g' \
    /etc/apt/sources.list.d/ubuntu.sources

ENV THREEDBENCH_BLENDER=/usr/local/bin/blender \
    C3D_RUNTIME_JS=/opt/3dcodeverse/harness/runtime_js \
    C3D_RENDER_GPU=off \
    PUPPETEER_CACHE_DIR=/opt/are/chrome

COPY install-runtime.sh /tmp/install-runtime.sh
RUN sh /tmp/install-runtime.sh && rm /tmp/install-runtime.sh
