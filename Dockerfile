FROM accio-agentic-rl-registry.ap-southeast-1.cr.aliyuncs.com/accio-agentic-rl/are:rollout-base-24.04-py3.12-v1

ARG MODEL_PROXY_VERSION=0.2.0

COPY install-runtime.sh /tmp/install-runtime.sh
RUN sh /tmp/install-runtime.sh && rm /tmp/install-runtime.sh

ENV THREEDBENCH_BLENDER=/usr/local/bin/blender
