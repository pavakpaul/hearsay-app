#!/bin/sh
# Installs Flutter on GitHub's computers, in the version that the app is made with.
set -eu
git clone --quiet --depth 1 --branch 3.50.4 https://github.com/flutter/flutter "$RUNNER_TEMP/flutter"
# A tag can be moved, but this can't.
test "$(git -C "$RUNNER_TEMP/flutter" rev-parse HEAD)" = fd84ba6db81a704a5cc59ea539c3ecc244c930b3
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
"$RUNNER_TEMP/flutter/bin/flutter" --version
