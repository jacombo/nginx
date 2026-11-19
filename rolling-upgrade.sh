docker compose build app && \
OLD=$(docker compose ps -q app) && \
docker compose up -d --scale app=6 --no-recreate --wait app && \
echo "$OLD" | xargs -r docker stop -t 10 && \
echo "$OLD" | xargs -r docker rm
