ARG UBUNTU_IMAGE=ubuntu@sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214
FROM --platform=linux/amd64 ${UBUNTU_IMAGE}
ARG HTTP_PROXY
ARG HTTPS_PROXY
ARG ALL_PROXY
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential git curl ca-certificates unzip xz-utils zip file pkg-config \
    python2 python3 openjdk-8-jdk-headless zlib1g-dev libncurses5 lib32stdc++6 libc6-i386 \
    && rm -rf /var/lib/apt/lists/* && ln -s /usr/bin/python2 /usr/local/bin/python
ENV JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64
ENV ANDROID_HOME=/work/android-sdk ANDROID_SDK_ROOT=/work/android-sdk
ENV ANDROID_NDK_HOME=/work/android-ndk-r16b
ENV PATH=/work/cmake-3.25.3-linux-x86_64/bin:/work/android-sdk/tools/bin:$PATH
WORKDIR /work
CMD ["bash"]
