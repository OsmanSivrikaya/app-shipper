#!/usr/bin/env bash
# Bağımlılıkları kurar ve native projeyi build'e hazır hale getirir (Turbo CI modunda).
# usage: prepare.sh <android|ios>
# env: TYPE PM APP_DIR PREPARE_CMD BUILD_NUMBER VERSION SECRETS_JSON(ops.) SLUG(ops.)
set -euo pipefail
PLATFORM="$1"
cd "$APP_DIR"

# Proje .env'i: ENV_CONTENT veya SECRETS_JSON varsa .env olarak yazılır
if [ -n "${ENV_CONTENT:-}" ]; then
  printf '%s\n' "$ENV_CONTENT" > .env
  echo "✔ .env yazıldı"
elif [ -n "${SECRETS_JSON:-}" ] && [ -n "${SLUG:-}" ]; then
  EC="$(jq -r --arg k "ENV_$SLUG" '.[$k] // empty' <<<"$SECRETS_JSON")"
  if [ -n "$EC" ]; then printf '%s\n' "$EC" > .env; echo "✔ .env yazıldı (ENV_$SLUG)"; fi
fi

install_js() {
  [ -f package.json ] || return 0
  case "$PM" in
    pnpm) corepack enable; pnpm install --frozen-lockfile --prefer-offline ;;
    yarn) corepack enable; if [ -f .yarnrc.yml ]; then yarn install --immutable; else yarn install --frozen-lockfile --prefer-offline; fi ;;
    bun)  npm i -g bun; bun install --frozen-lockfile ;;
    *)    if [ -f package-lock.json ]; then npm ci --prefer-offline --no-audit --no-fund; else npm install --prefer-offline --no-audit --no-fund; fi ;;
  esac
}
run() { if [ "$PM" = npm ]; then npm run "$@"; else "$PM" run "$@"; fi; }
x()   { if [ "$PM" = npm ]; then npx --yes "$@"; else "$PM" exec "$@"; fi; }

# Klasörde gerçekten derlenebilir bir native proje var mı?
native_ready() {
  if [ "$1" = ios ]; then compgen -G 'ios/*.xcodeproj' >/dev/null
  else [ -f android/settings.gradle ] || [ -f android/settings.gradle.kts ]; fi
}

pods() {
  local dir="$1"
  [ -f "$dir/Podfile" ] || return 0
  ( cd "$dir"
    if [ -f Gemfile ]; then bundle install --quiet && bundle exec pod install; else pod install; fi )
}

case "$TYPE" in
  capacitor)
    install_js
    if [ -n "$PREPARE_CMD" ]; then bash -c "$PREPARE_CMD"; else run build; fi
    x cap sync "$PLATFORM"
    [ "$PLATFORM" = ios ] && pods ios/App
    ;;
  expo)
    install_js
    [ -n "$PREPARE_CMD" ] && bash -c "$PREPARE_CMD"
    # Önbellekten geri gelen ios/Pods veya android/ alt klasörleri "native proje var" sanılmasın
    native_ready "$PLATFORM" || rm -rf "$PLATFORM"
    if [ ! -d "$PLATFORM" ]; then x expo prebuild --platform "$PLATFORM" --no-install; fi
    [ "$PLATFORM" = ios ] && pods ios
    ;;
  react-native)
    install_js
    [ -n "$PREPARE_CMD" ] && bash -c "$PREPARE_CMD"
    [ "$PLATFORM" = ios ] && pods ios
    ;;
  flutter)
    flutter pub get
    [ -n "$PREPARE_CMD" ] && bash -c "$PREPARE_CMD"
    if [ "$PLATFORM" = ios ]; then
      flutter build ios --release --no-codesign --config-only --build-number "$BUILD_NUMBER" ${VERSION:+--build-name "$VERSION"}
      pods ios
    fi
    ;;
  unity)
    [ "$PLATFORM" = ios ] && pods "${IOS_DIR:-Builds/iOS}"
    ;;
  native)
    install_js
    [ -n "$PREPARE_CMD" ] && bash -c "$PREPARE_CMD"
    [ "$PLATFORM" = ios ] && pods "${IOS_DIR:-ios}"
    ;;
esac
echo "✔ prepare ($TYPE / $PLATFORM) tamam"
