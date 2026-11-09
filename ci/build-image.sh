#!/bin/sh
# Builds and pushes an image on the CI daemon, whose own build cache persists between jobs.
# Usage: ci/build-image.sh <context> <dockerfile dir> <image[,image...]> [ARG=value...]
# With "" as images it only builds, the check on merge requests.
set -eu

context=$1
dockerfile=$2
images=$3
shift 3

printf '%s' "$CI_REGISTRY_PASSWORD" | docker login -u "$CI_REGISTRY_USER" --password-stdin "$CI_REGISTRY"

count=$#
for arg; do set -- "$@" --build-arg "$arg"; done
shift "$count"

old_ifs=$IFS
IFS=,
for image in $images; do set -- "$@" --tag "$image"; done
IFS=$old_ifs
[ -z "$images" ] || set -- "$@" --push

# --pull, or the cached base images would never pick up their security updates.
docker build --pull --file "$dockerfile/Dockerfile" "$@" "$context"
