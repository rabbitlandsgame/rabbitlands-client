# Debian 11 uses glibc 2.31, the Ubuntu 20.04 compatibility floor. Do not build
# the shipping library against the newer runner's libc and merely label it old.
FROM python:3.13-slim-bullseye@sha256:e98b521460ee75bca92175c16247bdf7275637a8faaeb2bcfa19d879ae5c4b9a
RUN sed -i 's|http://deb.debian.org/debian-security|https://archive.debian.org/debian-security|g' /etc/apt/sources.list \
    && apt-get -o Acquire::Check-Valid-Until=false update && apt-get install -y --no-install-recommends \
    g++ git ca-certificates ninja-build && rm -rf /var/lib/apt/lists/*
RUN printf '%s\n' 'cmake==4.1.2 --hash=sha256:7587a2b2ce48df1fd68a68657b6c5a711b467c346812e46dfb9cd996cd6e2352' \
    > /tmp/cmake.txt && python -m pip install --no-cache-dir --require-hashes \
    --no-deps --only-binary=:all: -r /tmp/cmake.txt && rm /tmp/cmake.txt
ENV CARGO_HOME=/opt/cargo RUSTUP_HOME=/opt/rustup
ENV PATH=/opt/cargo/bin:$PATH
RUN python -c "import hashlib,urllib.request; b=urllib.request.urlopen('https://static.rust-lang.org/rustup/archive/1.28.2/x86_64-unknown-linux-gnu/rustup-init').read(); assert hashlib.sha256(b).hexdigest()=='20a06e644b0d9bd2fbdbfd52d42540bdde820ea7df86e92e533c073da0cdd43c'; open('/tmp/rustup-init','wb').write(b)" \
    && chmod 755 /tmp/rustup-init \
    && /tmp/rustup-init -y --no-modify-path --profile minimal --default-toolchain 1.99.1 \
    && rm /tmp/rustup-init
WORKDIR /source
