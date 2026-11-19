#!/usr/bin/env bash
set -euo pipefail

# Výchozí konfigurace (lze přepsat argumenty: ./deploy.sh <sluzba> <pocet_replik>)
SERVICE="${1:-app}"
REPLICAS="${2:-3}"
HEALTH_TIMEOUT=60

echo "=== Zahajuji zero-downtime deployment pro službu: $SERVICE (cílový počet replik: $REPLICAS) ==="

# 1. Získání ID aktuálně běžících (starých) kontejnerů
OLD_CONTAINERS=$(docker compose ps -q "$SERVICE")
OLD_COUNT=$(echo "$OLD_CONTAINERS" | grep -c . || true)

if [ "$OLD_COUNT" -eq 0 ]; then
    echo "-> Neběží žádné předchozí repliky. Spouštím standardní start..."
    docker compose up -d --build --scale "$SERVICE=$REPLICAS"
    exit 0
fi

echo "-> Nalezeno $OLD_COUNT starých kontejnerů."

# 2. Sestavení nového Docker obrazu
echo "-> Sestavuji nový obraz pro '$SERVICE'..."
docker compose build "$SERVICE"

# 3. Škálování na dvojnásobek (staré + nové repliky současně)
TOTAL_REPLICAS=$((OLD_COUNT + REPLICAS))
echo "-> Škáluju '$SERVICE' na $TOTAL_REPLICAS replik (bez zásahu do starých)..."
docker compose up -d --no-deps --scale "$SERVICE=$TOTAL_REPLICAS" --no-recreate

# 4. Identifikace ID nově vzniklých kontejnerů
ALL_CONTAINERS=$(docker compose ps -q "$SERVICE")
NEW_CONTAINERS=$(comm -13 <(echo "$OLD_CONTAINERS" | sort) <(echo "$ALL_CONTAINERS" | sort))

if [ -z "$NEW_CONTAINERS" ]; then
    echo "CHYBA: Nepodařilo se vytvořit žádné nové kontejnery!"
    exit 1
fi

# 5. Čekání na healthcheck všech nových kontejnerů
echo "-> Čekám na stav 'healthy' u nových replik (timeout ${HEALTH_TIMEOUT}s)..."
START_TIME=$(date +%s)

while true; do
    HEALTHY_COUNT=0
    UNHEALTHY_FOUND=0

    for cid in $NEW_CONTAINERS; do
        STATUS=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$cid" 2>/dev/null || echo "missing")
        
        if [ "$STATUS" == "healthy" ] || [ "$STATUS" == "running" ]; then
            HEALTHY_COUNT=$((HEALTHY_COUNT + 1))
        elif [ "$STATUS" == "unhealthy" ] || [ "$STATUS" == "exited" ] || [ "$STATUS" == "dead" ]; then
            UNHEALTHY_FOUND=1
        fi
    done

    if [ "$HEALTHY_COUNT" -eq "$REPLICAS" ]; then
        echo "-> Všech $REPLICAS nových kontejnerů je zdravých!"
        break
    fi

    CURRENT_TIME=$(date +%s)
    ELAPSED=$((CURRENT_TIME - START_TIME))

    if [ "$UNHEALTHY_FOUND" -eq 1 ] || [ "$ELAPSED" -ge "$HEALTH_TIMEOUT" ]; then
        echo "CHYBA: Nové kontejnery nedosáhly stavu 'healthy' včas (uplynulo ${ELAPSED}s). Spouštím ROLLBACK..."
        docker stop $NEW_CONTAINERS >/dev/null 2>&1 || true
        docker rm $NEW_CONTAINERS >/dev/null 2>&1 || true
        docker compose up -d --no-deps --scale "$SERVICE=$OLD_COUNT" --no-recreate
        echo "-> Rollback dokončen. Původní verze běží dál."
        exit 1
    fi

    sleep 2
done

# 6. Krátká pauza (5s), aby Nginx DNS cache (valid=5s) zachytila nové IP adresy
echo "-> Čekám 6s na aktualizaci DNS cache v Nginxu..."
sleep 6

# 7. Graceful ukončení a odstranění starých kontejnerů
echo "-> Ukončuji a odstraňuji staré kontejnery..."
docker stop $OLD_CONTAINERS >/dev/null
docker rm $OLD_CONTAINERS >/dev/null

# 8. Dorovnání stavu v Docker Compose na cílový počet replik
docker compose up -d --no-deps --scale "$SERVICE=$REPLICAS" --no-recreate >/dev/null

echo "=== Nasazení úspěšně dokončeno bez výpadku! ==="
docker compose ps "$SERVICE"
