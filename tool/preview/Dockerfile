FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates git curl unzip xz-utils zip libglu1-mesa

USER ubuntu
WORKDIR /home/ubuntu
ENV PATH="/home/ubuntu/flutter/bin:${PATH}" CI=true
# Ревизия stable, которой создан G1 (.metadata доверенной ветки).
RUN git clone --filter=blob:none --no-checkout https://github.com/flutter/flutter.git && \
    git -C flutter checkout -B stable ae9b586f34a8443573f82ef57c3bf914a908cbf7 && \
    flutter config --no-analytics && flutter precache --web

# Исходники доступны только во время docker run. В образе нет токенов Actions.
CMD set -eu; mkdir app; cd app; cp -R /src/. .; \
    flutter pub get --enforce-lockfile; \
    flutter build web --release --no-pub --base-href "$BASE_HREF"; \
    cp -R build/web/. /out/
