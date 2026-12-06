#!/usr/bin/env bash
set -euo pipefail

website_revision=a4c418c9c1157b53445a950e08a017efa83b52ef
publish_dir="$PWD/_site"
workspace="$(mktemp -d)"
trap 'rm -r -- "$workspace"' EXIT

mkdir "$workspace/source"
curl --fail --silent --show-error --location --retry 3 \
  "https://codeload.github.com/ish-app/ish.app/tar.gz/$website_revision" |
  tar -xz --strip-components=1 -C "$workspace/source"

cd "$workspace/source"
export BUNDLE_FROZEN=true BUNDLE_PATH="$workspace/gems"
bundle install --retry 2
bundle exec jekyll build --destination "$publish_dir"
