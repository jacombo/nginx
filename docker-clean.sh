#!/usr/bin/env bash
set -euo pipefail

docker compose down -v

echo "=== Current Docker Disk Usage ==="
docker system df

echo "Stopping and removing all containers..."
CONTAINERS=$(docker ps -aq)
if [ -n "$CONTAINERS" ]; then
    docker rm -f $CONTAINERS
else
    echo "No containers to remove."
fi

echo "Pruning all unused images, networks, build cache, and volumes..."
docker system prune -a --volumes -f

echo "=== Cleanup Complete ==="
docker system df
