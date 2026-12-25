#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ -x .tools/forge ] && [ -x .tools/solc ]; then
    exec .tools/forge test --offline --use "$PWD/.tools/solc" "$@"
fi
if ! command -v forge >/dev/null 2>&1; then
    echo "Install Foundry first: https://getfoundry.sh/introduction/installation/" >&2
    exit 1
fi
exec forge test "$@"
