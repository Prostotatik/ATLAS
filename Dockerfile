FROM debian:bookworm-slim AS build

RUN apt-get update && apt-get install -y \
    curl git unzip xz-utils zip libglu1-mesa && \
    rm -rf /var/lib/apt/lists/*

# Must ship Dart >= 3.11.4 (see pubspec.yaml). Older Flutter (e.g. 3.32)
# bundled Dart 3.8 and `flutter pub get` failed in Docker.
ARG FLUTTER_VERSION=3.41.7
RUN git clone --branch ${FLUTTER_VERSION} --depth 1 https://github.com/flutter/flutter.git /flutter
ENV PATH="/flutter/bin:/flutter/bin/cache/dart-sdk/bin:${PATH}"

RUN flutter doctor
RUN flutter precache --web

WORKDIR /app
COPY pubspec.* ./
RUN flutter pub get

COPY . .

ARG GOOGLE_MAPS_API_KEY=""
RUN if [ -n "$GOOGLE_MAPS_API_KEY" ]; then \
      sed -i "s/GOOGLE_MAPS_API_KEY_PLACEHOLDER/$GOOGLE_MAPS_API_KEY/g" web/index.html; \
    fi

# Firebase web config — all public identifiers, safe to bake into the
# build. If any is passed, overwrite the matching line in .env before
# `flutter build web` bundles the file as an asset.
ARG FIREBASE_API_KEY=""
ARG FIREBASE_APP_ID=""
ARG FIREBASE_MESSAGING_SENDER_ID=""
ARG FIREBASE_PROJECT_ID=""
ARG FIREBASE_AUTH_DOMAIN=""
ARG FIREBASE_STORAGE_BUCKET=""
ARG FIREBASE_MEASUREMENT_ID=""
ARG GEMINI_API_KEY=""
RUN set -eux; \
    for pair in \
      "FIREBASE_API_KEY=$FIREBASE_API_KEY" \
      "FIREBASE_APP_ID=$FIREBASE_APP_ID" \
      "FIREBASE_MESSAGING_SENDER_ID=$FIREBASE_MESSAGING_SENDER_ID" \
      "FIREBASE_PROJECT_ID=$FIREBASE_PROJECT_ID" \
      "FIREBASE_AUTH_DOMAIN=$FIREBASE_AUTH_DOMAIN" \
      "FIREBASE_STORAGE_BUCKET=$FIREBASE_STORAGE_BUCKET" \
      "FIREBASE_MEASUREMENT_ID=$FIREBASE_MEASUREMENT_ID" \
      "GEMINI_API_KEY=$GEMINI_API_KEY"; do \
      key="${pair%%=*}"; val="${pair#*=}"; \
      if [ -n "$val" ]; then \
        if grep -q "^${key}=" .env 2>/dev/null; then \
          sed -i "s|^${key}=.*|${key}=${val}|" .env; \
        else \
          echo "${key}=${val}" >> .env; \
        fi; \
      fi; \
    done

RUN flutter build web --release

FROM nginx:alpine

COPY --from=build /app/build/web /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]
