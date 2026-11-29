ARG BASE=ubuntu:20.04@sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214
FROM ${BASE}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    python3 ca-certificates binutils libfontconfig1 libx11-6 libxcursor1 \
    libxinerama1 libxi6 libxrandr2 libasound2 libgl1 libgl1-mesa-dri \
    libglx-mesa0 libegl1 mesa-utils xvfb xauth \
    && rm -rf /var/lib/apt/lists/*
ENV GODOT_SILENCE_ROOT_WARNING=1
WORKDIR /checks
