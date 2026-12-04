#!/usr/bin/env bash
# Runs one Drush command on a Pantheon multidev through Terminus.
#
# Usage: TERMINUS_TOKEN=<machine token> PANTHEON_SSH_KEY=<private key> \
#          drush.sh <site>.<env> <drush args...>
#
# Terminus logs in with the machine token, and Drush connects over SSH with the
# key, whose public half is added once to the same Pantheon account. Both stay
# in a temporary home folder that is deleted when the command ends, so nothing
# that gives access to Pantheon stays on the runner for the review to read.
set -euo pipefail

TERMINUS_VERSION=4.3.5
TERMINUS_SHA256=b5653c9e08329ab087d4b772a98e7a733e9a5b28f9101096d860e25fba91c8d2
SITE_ENV=$1
shift
# Only multidevs: the review must never run Drush on live, test or dev.
ENV_NAME=$(printf '%s' "${SITE_ENV#*.}" | tr '[:upper:]' '[:lower:]')
case "$ENV_NAME" in
  live|test|dev)
    echo "Refusing to run Drush on $SITE_ENV: only multidev environments are allowed." >&2
    exit 1
    ;;
esac
if [ -z "${TERMINUS_TOKEN:-}" ] || [ -z "${PANTHEON_SSH_KEY:-}" ]; then
  echo "TERMINUS_TOKEN and PANTHEON_SSH_KEY must be set." >&2
  exit 1
fi

DIR=$(cd "$(dirname "$0")" && pwd)
TERMINUS="$DIR/terminus.phar"
if [ ! -f "$TERMINUS" ]; then
  curl -fsSL "https://github.com/pantheon-systems/terminus/releases/download/$TERMINUS_VERSION/terminus.phar" \
    -o "$TERMINUS"
fi
# Terminus runs with the secrets, so it must be the release we checked.
if ! echo "$TERMINUS_SHA256  $TERMINUS" | sha256sum -c --status 2>/dev/null \
  && ! echo "$TERMINUS_SHA256  $TERMINUS" | shasum -a 256 -c --status 2>/dev/null; then
  echo "terminus.phar doesn't match the Terminus $TERMINUS_VERSION release." >&2
  rm -f "$TERMINUS"
  exit 1
fi

TEMP_HOME=$(mktemp -d)
eval "$(ssh-agent -s)" > /dev/null
cleanup() {
  HOME="$TEMP_HOME" php "$TERMINUS" -n auth:logout > /dev/null 2>&1 || true
  ssh-agent -k > /dev/null 2>&1 || true
  rm -rf "$TEMP_HOME"
}
trap cleanup EXIT

terminus() { HOME="$TEMP_HOME" php "$TERMINUS" -n "$@"; }

(umask 077 && printf '%s\n' "$PANTHEON_SSH_KEY" > "$TEMP_HOME/pantheon-key")
ssh-add -q "$TEMP_HOME/pantheon-key"
rm -f "$TEMP_HOME/pantheon-key"
terminus auth:login --machine-token="$TERMINUS_TOKEN" > /dev/null
terminus remote:drush "$SITE_ENV" --retry=3 -- "$@"
