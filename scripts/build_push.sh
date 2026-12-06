#!/usr/bin/env bash
# Megépíti a saját image-eket, és feltölti őket a Docker Hubra.
# Használat:  ./scripts/build_push.sh            (alapértelmezett verzió: 1.0)
#             ./scripts/build_push.sh 1.1        (új verzió)
set -euo pipefail

DOCKER_USER="${DOCKER_USER:-lizicskazsolt}"
VERSION="${1:-1.0}"
cd "$(dirname "$0")/.."

echo ">>> Backend image: $DOCKER_USER/taskapp-backend:$VERSION"
docker build -t "$DOCKER_USER/taskapp-backend:$VERSION" ./backend
docker push "$DOCKER_USER/taskapp-backend:$VERSION"

echo ">>> Frontend image: $DOCKER_USER/taskapp-frontend:$VERSION"
docker build -t "$DOCKER_USER/taskapp-frontend:$VERSION" ./frontend
docker push "$DOCKER_USER/taskapp-frontend:$VERSION"

echo ">>> Kész. Feltöltött image-ek:"
docker image ls | grep "$DOCKER_USER/taskapp" || true
