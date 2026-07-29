#!/bin/bash

# ==============================================================================
# TITRE       : manage-swarm.sh
# DESCRIPTION : Automatisation du déploiement et de la gestion de la stack Swarm
# ==============================================================================

# Nom de la stack unique pour éviter les conflits
STACK_NAME="projetannuel"

# Fichier contenant le script d'autoscaling
AUTOSCALE_SCRIPT="./autoscaling.sh"

# Couleurs pour l'affichage
GREEN='\033[;32m'
BLUE='\033[;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # Pas de couleur

echo -e "${BLUE}=== Gestionnaire de Stack Docker Swarm ===${NC}\n"

# ------------------------------------------------------------------------------
# FONCTIONS OUTILS
# ------------------------------------------------------------------------------

# 1. Récupération de l'interface réseau via l'IP 172.16.0.1
get_network_interface() {
    echo -e "${BLUE}[outil] Recherche de l'interface réseau pour l'IP 172.16.0.1...${NC}"
    INTERFACE=$(ip -o addr show | grep "172.16.0.1" | awk '{print $2}')

    if [ -z "$INTERFACE" ]; then
        echo -e "${RED}Erreur : Aucune interface réseau trouvée avec l'adresse IP 172.16.0.1.${NC}"
        echo -e "${YELLOW}Veuillez vérifier vos interfaces avec la commande 'ip addr'.${NC}"
        exit 1
    else
        echo -e "${GREEN}-> Interface trouvée : $INTERFACE${NC}"
    fi
}

# 2. Vérification et installation de Docker / Docker Compose
install_docker_if_missing() {
    echo -e "${BLUE}[1/6] Vérification des prérequis (Docker & Docker Compose)...${NC}"

    if command -v docker >/dev/null 2>&1; then
        echo -e "${GREEN}-> Docker est déjà installé ($(docker --version)).${NC}"
    else
        echo -e "${YELLOW}-> Docker non trouvé. Installation en cours...${NC}"
        sudo apt update -y >/dev/null 2>&1
        sudo apt install -y apt-transport-https ca-certificates curl software-properties-common >/dev/null 2>&1
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
        sudo apt update -y >/dev/null 2>&1
        sudo apt install -y docker-ce docker-ce-cli containerd.io >/dev/null 2>&1
        sudo systemctl enable docker
        sudo systemctl start docker
        echo -e "${GREEN}-> Docker installé avec succès.${NC}"
    fi

    if docker compose version >/dev/null 2>&1; then
        echo -e "${GREEN}-> Docker Compose est déjà installé ($(docker compose version)).${NC}"
    else
        echo -e "${YELLOW}-> Docker Compose non trouvé. Installation du plugin...${NC}"
        sudo apt update -y >/dev/null 2>&1
        sudo apt install -y docker-compose-plugin >/dev/null 2>&1
        echo -e "${GREEN}-> Docker Compose installé avec succès.${NC}"
    fi
}

# 3. Création de l'image pannuel avec docker
create_pannuel() {
    echo -e "${BLUE}[2/6] Vérification de l'image 'pannuel'...${NC}"
    if [ -n "$(sudo docker images ls -q pannuel/flask-provisioning:latest 2>/dev/null)" ]; then
        echo -e "${GREEN}Déjà existant${NC}"
    else
        echo -e "${YELLOW}Images non existante, création${NC}"
        sudo docker build -q -t pannuel/flask-provisioning:latest ./app >/dev/null 2>&1
    fi
}

# 4. Initialisation du mode Swarm (avec skip de la carte réseau si déjà fait)
init_swarm() {
    echo -e "${BLUE}[3/6] Vérification du statut Docker Swarm...${NC}"
    SWARM_STATUS=$(docker info --format '{{.Swarm.LocalNodeState}}')

    if [ "$SWARM_STATUS" = "active" ]; then
        echo -e "${GREEN}-> Le nœud est déjà actif dans un Swarm. Étape ignorée (Skip).${NC}"
    else
        echo -e "${YELLOW}-> Le nœud n'est pas dans un Swarm. Initialisation requise.${NC}"
        get_network_interface
        echo -e "${YELLOW}-> Initialisation du Swarm sur l'interface $INTERFACE...${NC}"
        sudo docker swarm init --advertise-addr "$INTERFACE" >/dev/null 2>&1
        if [ $? -eq 0 ]; then
            echo -e "${GREEN}-> Swarm initialisé avec succès.${NC}"
        else
            echo -e "${RED}Erreur lors de l'initialisation du Swarm.${NC}"
            exit 1
        fi
    fi
}

# 5. Déploiement de la stack
deploy_stack() {
    echo -e "${BLUE}[4/6] Déploiement de la Stack $STACK_NAME...${NC}"
    if [ ! -f "compose.yml" ]; then
        echo -e "${RED}Erreur : Le fichier compose.yml est introuvable dans le répertoire actuel.${NC}"
        exit 1
    fi

    sudo docker stack deploy -c compose.yml "$STACK_NAME" --detach=true
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}-> Stack déployée ou mise à jour avec succès.${NC}"
    else
        echo -e "${RED}Erreur lors du déploiement de la stack.${NC}"
        exit 1
    fi
}

# 6 & 7. Affichage des statuts
show_status() {
    echo -e "\n${BLUE}[5/6] Liste des services déployés :${NC}"
    sudo docker service ls

    echo -e "\n${BLUE}[6/6] Liste des conteneurs actifs en local :${NC}"
    sudo docker ps
}

# 8. Changement d'échelle (Scale)
scale_service() {
    echo -e "\n${BLUE}[8] Changement d'échelle du service web...${NC}"
    read -p "Combien de réplicas pour ${STACK_NAME}_web souhaitez-vous ? : " REPLICAS

    if [[ "$REPLICAS" =~ ^[0-9]+$ ]]; then
        sudo docker service scale "${STACK_NAME}_web"="$REPLICAS" --detach=true
        echo -e "${GREEN}-> Demande de mise à l'échelle envoyée.${NC}"
    else
        echo -e "${RED}Erreur : Veuillez entrer un nombre valide.${NC}"
    fi
}

# 9. Arrêt de la stack et nettoyage des conteneurs
stop_stack() {
    echo -e "\n${RED}[8] Arrêt et suppression de la stack $STACK_NAME...${NC}"

    # Arrêt forcé de l'autoscaling s'il est actif
    stop_autoscaling_silent

    sudo docker stack deploy -c compose.yml "$STACK_NAME" --detach=true 2>/dev/null
    sudo docker stack rm "$STACK_NAME"

    if [ $? -eq 0 ]; then
        echo -e "${GREEN}-> Stack supprimée de Swarm.${NC}"
        echo -e "${YELLOW}-> Nettoyage des conteneurs en cours...${NC}"
        sleep 2

        if [ -n "$(sudo docker ps -aq)" ]; then
            sudo docker rm -f $(sudo docker ps -aq)
            echo -e "${GREEN}-> Tous les conteneurs locaux ont été supprimés avec succès.${NC}"
        else
            echo -e "${GREEN}-> Aucun conteneurs restants détectés.${NC}"
        fi
    else
        echo -e "${RED}Erreur lors de la suppression de la stack.${NC}"
    fi

    echo -e "${YELLOW}-> Nettoyage des images en cours...${NC}"
    sleep 2
    if [ -n "$(sudo docker images -q)" ]; then
            sudo docker rmi $(sudo docker images -q)
            echo -e "${GREEN}-> Toutes les images ont été supprimées.${NC}"
    else
            echo -e "${GREEN}-> Aucune image restante.${NC}"
    fi

    sudo docker swarm leave --force
#    echo -e "${YELLOW}-> Suppression de l'image pannuel/flask-provisioning:latest.${NC}"
#    sudo docker rmi pannuel/flask-provisioning:latest
#    sudo docker rmi haproxy
#    sudo docker rmi nginx
#    echo -e "${GREEN}-> Image supprimée.${NC}"
}

# --- FONCTIONS AUTOSCALING (START / STOP) ---

# Arrêt silencieux utilisé par d'autres fonctions
stop_autoscaling_silent() {
    if pgrep -f "$AUTOSCALE_SCRIPT" > /dev/null; then
        pkill -f "$AUTOSCALE_SCRIPT"
    fi
}

# Arrêt interactif (Option 5 quand actif)
stop_autoscaling() {
    echo -e "\n${YELLOW}-> Arrêt du script d'autoscaling dynamique...${NC}"
    if pgrep -f "$AUTOSCALE_SCRIPT" > /dev/null; then
        pkill -f "$AUTOSCALE_SCRIPT"
        sleep 1
        echo -e "${GREEN}-> Autoscaling arrêté avec succès.${NC}"
    else
        echo -e "${RED}Aucun processus d'autoscaling actif trouvé.${NC}"
    fi
}

# Démarrage (Option 5 quand inactif)
start_autoscaling() {
    echo -e "\n${BLUE}=== Démarrage de l'Autoscaling Dynamique ===${NC}"

    if [ ! -f "$AUTOSCALE_SCRIPT" ]; then
        echo -e "${RED}Erreur : Le script '$AUTOSCALE_SCRIPT' est introuvable.${NC}"
        return
    fi

    if [ ! -x "$AUTOSCALE_SCRIPT" ]; then
        echo -e "${YELLOW}-> Ajout des droits d'exécution sur $AUTOSCALE_SCRIPT...${NC}"
        chmod +x "$AUTOSCALE_SCRIPT"
    fi

    echo -e "${YELLOW}-> Lancement de l'autoscaling en tâche de fond...${NC}"
    nohup "$AUTOSCALE_SCRIPT" > autoscaling.log 2>&1 &

    sleep 1
    if pgrep -f "$AUTOSCALE_SCRIPT" > /dev/null; then
        echo -e "${GREEN}-> Autoscaling démarré avec succès !${NC}"
        echo -e "${BLUE} Suivi des logs : tail -f autoscaling.log${NC}"
    else
        echo -e "${RED}Erreur lors du lancement. Vérifiez autoscaling.log.${NC}"
    fi
}
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# MENU INTERACTIF PRINCIPAL
# ------------------------------------------------------------------------------

while true; do
    # Détection dynamique de l'état pour adapter le texte du menu
    if pgrep -f "$AUTOSCALE_SCRIPT" > /dev/null; then
        AUTOSCALE_RUNNING=true
        TEXT_OPTION_5="DÉSACTIVER l'Autoscaling Dynamique ${GREEN}[ACTIF]${NC}"
    else
        AUTOSCALE_RUNNING=false
        TEXT_OPTION_5="ACTIVER l'Autoscaling Dynamique ${RED}[INACTIF]${NC}"
    fi

    echo -e "\n${YELLOW}--- MENU GENERAL ---${NC}"
    echo "1) Déploiement complet / Mise à jour (Étapes 1 à 6)"
    echo "2) Afficher l'état (Services et Conteneurs)"
    echo "3) Modifier le nombre de conteneurs 'web' (Scale)"
    echo "4) Arrêter la stack et supprimer les conteneurs"
    echo -e "5) $TEXT_OPTION_5"
    echo "6) Quitter"
    read -p "Choisissez une option (1-6) : " OPTION

    case $OPTION in
        1)
            install_docker_if_missing
            create_pannuel
            init_swarm
            deploy_stack
            show_status
            ;;
        2)
            show_status
            ;;
        3)
            scale_service
            ;;
        4)
            stop_stack
            ;;
        5)
            # Si le script tourne déjà, la case 5 l'arrête. Sinon, elle le démarre.
            if [ "$AUTOSCALE_RUNNING" = true ]; then
                stop_autoscaling
            else
                start_autoscaling
            fi
            ;;
        6)
            echo -e "${BLUE}Au revoir !${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Option invalide. Choisissez entre 1 et 6.${NC}"
            ;;
    esac
done
