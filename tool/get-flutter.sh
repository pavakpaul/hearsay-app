#!/bin/sh
# Installs Flutter on GitHub's computers, in the version that the app is made with.
set -eu
git clone --quiet --depth 1 --branch 3.50.4 https://github.com/flutter/flutter "$RUNNER_TEMP/flutter"
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
"$RUNNER_TEMP/flutter/bin/flutter" --version
