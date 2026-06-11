#!/bin/bash

# Configuration adaptée à l'infrastructure actuelle
SERVICE="projetannuel_flask"

# Limite CPU imposée dans le compose.yml (ex: 0.50 pour un demi-cœur)
LIMIT_CPU="1.00"

# --- SEUILS DE CONFIGURATION ---
CPU_THRESHOLD_UP=50    # Seuil haut : 50% du conteneur (25% hôte)
RAM_THRESHOLD_UP=80    # Seuil haut : 80% de la RAM du conteneur

CPU_THRESHOLD_DOWN=15  # Seuil bas pour réduction
RAM_THRESHOLD_DOWN=40  # Seuil bas pour réduction

# --- SÉCURITÉ CRITIQUE HÔTE ---
HOST_CRITICAL_THRESHOLD=90 # Si l'hôte dépasse 90%, on passe en mode KILL
# --------------------------------

MIN_REPLICAS=1
MAX_REPLICAS=10

CHECK_INTERVAL=1
COOLDOWN=15

LAST_SCALE=0

while true
do
    NOW=$(date +%s)
    TIME_DIFF=$((NOW - LAST_SCALE))

    # Récupération des conteneurs locaux liés au service Swarm
    CONTAINERS=$(docker ps -q \
        --filter label=com.docker.swarm.service.name=$SERVICE)

    if [ -z "$CONTAINERS" ]; then
        echo "Aucun conteneur trouvé pour le service $SERVICE"
        sleep $CHECK_INTERVAL
        continue
    fi

    CURRENT_REPLICAS=$(docker service ls \
        --filter name=$SERVICE \
        --format '{{.Replicas}}' \
        | cut -d/ -f1 | tr -d ' ')

    if [ -z "$CURRENT_REPLICAS" ] || ! [[ "$CURRENT_REPLICAS" =~ ^[0-9]+$ ]]; then
        CURRENT_REPLICAS=1
    fi

    # --- NOUVELLE MÉTHODE HÔTE : RECUPÉRATION VIA TOP ---
    # On récupère les valeurs 'us' (user) et 'sy' (system) de top, on remplace la virgule par un point
    TOP_CPU_RAW=$(top -bn1 | grep -E "^(%Cpu|%Cpu\(s\))" | sed 's/,/./g')
    
    # Extraction précise de la charge us + sy via awk, puis arrondi à l'entier le plus proche par bc
    HOST_CPU_FLOAT=$(echo "$TOP_CPU_RAW" | awk '{print $2 + $4}')
    HOST_CPU=$(echo "scale=0; ($HOST_CPU_FLOAT + 0.5) / 1" | bc 2>/dev/null)

    # Sécurité si la commande top échoue ou renvoie du vide
    if [ -z "$HOST_CPU" ]; then HOST_CPU=0; fi

    echo "===================================="
    echo "DATE     => $(date)"
    echo "SERVICE  => $SERVICE"
    echo "REPLICAS => $CURRENT_REPLICAS"
    echo "HOST CPU => ${HOST_CPU}% (Seuil Critique: ${HOST_CRITICAL_THRESHOLD}%)"
    echo "------------------------------------"

    # Variable pour détecter si l'hôte est en situation d'urgence
    HOST_EMERGENCY=false
    if [ "$HOST_CPU" -ge "$HOST_CRITICAL_THRESHOLD" ]; then
        echo "🚨 ATTENTION : L'hôte est saturé (> ${HOST_CRITICAL_THRESHOLD}%) ! Activation du mode protection."
        HOST_EMERGENCY=true
    fi

    TOTAL_CONTAINERS=0
    COUNT_OVER_UP=0
    COUNT_UNDER_DOWN=0

    for CONTAINER in $CONTAINERS
    do
        TOTAL_CONTAINERS=$((TOTAL_CONTAINERS + 1))

        # 1. Extraction CPU et RAM via docker stats
        STATS=$(docker stats --no-stream --format "{{.CPUPerc}},{{.MemPerc}}" $CONTAINER | tr -d '%')
        CPU_RAW=$(echo "$STATS" | cut -d, -f1)
        RAM_RAW=$(echo "$STATS" | cut -d, -f2)

        if [ -z "$CPU_RAW" ] || [ "$CPU_RAW" = "0.00" ]; then CPU_RAW="0.00"; fi
        if [ -z "$RAM_RAW" ] || [ "$RAM_RAW" = "0.00" ]; then RAM_RAW="0.00"; fi

        # 2. Calcul du CPU Réel du conteneur
        CPU_REAL_FLOAT=$(echo "scale=2; $CPU_RAW / $LIMIT_CPU" | bc 2>/dev/null)
        CPU_INT=${CPU_REAL_FLOAT%.*}
        if [ -z "$CPU_INT" ]; then CPU_INT=0; fi

        # 3. Traitement de la RAM
        RAM_INT=${RAM_RAW%.*}
        if [ -z "$RAM_INT" ]; then RAM_INT=0; fi

        NAME=$(docker inspect --format '{{.Name}}' $CONTAINER | tr -d '/')
        echo "Container [$NAME] => CPU: ${CPU_INT}% | RAM: ${RAM_INT}%"

        # Vérification des seuils individuels
        CONTAINER_OVER_LIMIT=false
        if [ "$CPU_INT" -ge "$CPU_THRESHOLD_UP" ] || [ "$RAM_INT" -ge "$RAM_THRESHOLD_UP" ]; then
            CONTAINER_OVER_LIMIT=true
            COUNT_OVER_UP=$((COUNT_OVER_UP + 1))
        fi

        if [ "$CPU_INT" -le "$CPU_THRESHOLD_DOWN" ] && [ "$RAM_INT" -le "$RAM_THRESHOLD_DOWN" ]; then
            COUNT_UNDER_DOWN=$((COUNT_UNDER_DOWN + 1))
        fi

        # --- CAS D'URGENCE CRITIQUE (RÈGLE DU COUPE-CIRCUIT) ---
        if [ "$HOST_EMERGENCY" = true ] && [ "$CPU_INT" -ge "$CPU_THRESHOLD_UP" ]; then
            echo "💀 CRITICAL KILL : Le conteneur [$NAME] dépasse son seuil CPU alors que l'hôte étouffe. Suppression immédiate."
            docker rm -f $CONTAINER
            TOTAL_CONTAINERS=$((TOTAL_CONTAINERS - 1))
            if [ "$CONTAINER_OVER_LIMIT" = true ]; then COUNT_OVER_UP=$((COUNT_OVER_UP - 1)); fi
        fi
    done

    echo "------------------------------------"
    echo "ANALYSE CLUSTER :"
    echo ">> Conteneurs surchargés : ${COUNT_OVER_UP} / ${TOTAL_CONTAINERS}"
    echo ">> Conteneurs au repos   : ${COUNT_UNDER_DOWN} / ${TOTAL_CONTAINERS}"
    echo "------------------------------------"

    # Si l'hôte était en urgence, on stoppe la logique d'autoscaling standard pour ce cycle
    if [ "$HOST_EMERGENCY" = true ]; then
        echo "⚠️ Logique d'autoscaling gelée pour protéger l'hôte."
        echo "Prochain contrôle dans ${CHECK_INTERVAL}s..."
        sleep $CHECK_INTERVAL
        continue
    fi

    # --- LOGIQUE DE DÉCISION UNIQUE DE SCALING ---
    SCALE_UP=false
    SCALE_DOWN=false

    # Condition d'unanimité pour le Scale Up
    if [ "$COUNT_OVER_UP" -eq "$TOTAL_CONTAINERS" ] && [ "$TOTAL_CONTAINERS" -gt 0 ]; then
        SCALE_UP=true
    fi

    # Condition d'unanimité pour le Scale Down
    if [ "$COUNT_UNDER_DOWN" -eq "$TOTAL_CONTAINERS" ] && [ "$TOTAL_CONTAINERS" -gt 0 ]; then
        SCALE_DOWN=true
    fi

    # Protection par Cooldown
    if [ "$TIME_DIFF" -lt "$COOLDOWN" ]; then
        REMAINING=$((COOLDOWN - TIME_DIFF))
        echo "Cooldown actif (${REMAINING}s restantes)..."
        sleep $CHECK_INTERVAL
        continue
    fi

    # APPLICATION SCALE UP
    if [ "$SCALE_UP" = true ]; then
        NEW_REPLICAS=$((CURRENT_REPLICAS + 1))
        if [ "$NEW_REPLICAS" -le "$MAX_REPLICAS" ]; then
            echo "🔥 UNANIMITÉ ATTEINTE : TOUS les conteneurs sont pleins. SCALE UP -> $NEW_REPLICAS replicas"
            docker service scale ${SERVICE}=${NEW_REPLICAS}
            LAST_SCALE=$NOW
        fi

    # APPLICATION SCALE DOWN
    elif [ "$SCALE_DOWN" = true ]; then
        NEW_REPLICAS=$((CURRENT_REPLICAS - 1))
        if [ "$NEW_REPLICAS" -ge "$MIN_REPLICAS" ]; then
            echo "❄️ RETOUR AU CALME GLOBAL : SCALE DOWN -> $NEW_REPLICAS replicas"
            docker service scale ${SERVICE}=${NEW_REPLICAS}
            LAST_SCALE=$NOW
        fi
    fi

    echo ""
    echo "Prochain contrôle dans ${CHECK_INTERVAL}s..."
    echo ""
    sleep $CHECK_INTERVAL
done
