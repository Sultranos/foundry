#!/bin/bash

# Script d'installation Docker + Portainer + FoundryVTT pour Raspberry Pi 4
# Auteur: Assistant
# Date: $(date +%Y-%m-%d)

set -e  # Arrêter le script en cas d'erreur

# Couleurs pour l'affichage
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Fonction d'affichage coloré
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_header() {
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE} $1 ${NC}"
    echo -e "${BLUE}========================================${NC}"
}

# Vérifier si on est sur un Raspberry Pi
check_raspberry_pi() {
    if ! grep -q "Raspberry Pi" /proc/cpuinfo 2>/dev/null; then
        print_warning "Ce script est conçu pour Raspberry Pi. Continuer quand même ? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
}

# Fonction pour demander les informations utilisateur
get_user_input() {
    print_header "CONFIGURATION FOUNDRYVTT"
    
    echo -n "Nom d'utilisateur FoundryVTT: "
    read -r FOUNDRY_USERNAME
    
    echo -n "Mot de passe FoundryVTT: "
    read -rs FOUNDRY_PASSWORD
    echo
    
    echo -n "Clé d'administration (par défaut: atropos): "
    read -r FOUNDRY_ADMIN_KEY
    FOUNDRY_ADMIN_KEY=${FOUNDRY_ADMIN_KEY:-atropos}
    
    echo -n "Répertoire de données FoundryVTT (par défaut: /home/$USER/foundry-data): "
    read -r DATA_DIR
    DATA_DIR=${DATA_DIR:-/home/$USER/foundry-data}
    
    echo -n "Port pour FoundryVTT (par défaut: 30000): "
    read -r FOUNDRY_PORT
    FOUNDRY_PORT=${FOUNDRY_PORT:-30000}
    
    echo -n "Port pour Portainer (par défaut: 9000): "
    read -r PORTAINER_PORT
    PORTAINER_PORT=${PORTAINER_PORT:-9000}
}

# Mise à jour du système
update_system() {
    print_header "MISE À JOUR DU SYSTÈME"
    sudo apt update && sudo apt upgrade -y
    sudo apt install -y curl wget git vim nano htop
}

# Installation de Docker
install_docker() {
    print_header "INSTALLATION DE DOCKER"
    
    if command -v docker &> /dev/null; then
        print_status "Docker est déjà installé."
        docker --version
        return
    fi
    
    print_status "Téléchargement et installation de Docker..."
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    
    # Ajouter l'utilisateur au groupe docker
    sudo usermod -aG docker $USER
    
    # Nettoyer
    rm get-docker.sh
    
    print_status "Docker installé avec succès!"
}

# Installation de Docker Compose
install_docker_compose() {
    print_header "INSTALLATION DE DOCKER COMPOSE"
    
    if command -v docker-compose &> /dev/null; then
        print_status "Docker Compose est déjà installé."
        docker-compose --version
        return
    fi
    
    print_status "Installation de Docker Compose..."
    
    # Pour Raspberry Pi (ARM), utiliser pip pour installer docker-compose
    sudo apt install -y python3-pip libffi-dev libssl-dev
    sudo pip3 install docker-compose
    
    print_status "Docker Compose installé avec succès!"
}

# Création du répertoire de données
create_data_directory() {
    print_header "CRÉATION DU RÉPERTOIRE DE DONNÉES"
    
    if [ ! -d "$DATA_DIR" ]; then
        print_status "Création du répertoire: $DATA_DIR"
        mkdir -p "$DATA_DIR"
        sudo chown -R $USER:$USER "$DATA_DIR"
        chmod 755 "$DATA_DIR"
    else
        print_status "Le répertoire $DATA_DIR existe déjà."
    fi
}

# Création du fichier docker-compose.yml
create_docker_compose() {
    print_header "CRÉATION DU FICHIER DOCKER-COMPOSE"
    
    COMPOSE_DIR="/home/$USER/foundry-stack"
    mkdir -p "$COMPOSE_DIR"
    
    cat > "$COMPOSE_DIR/docker-compose.yml" << EOF
---
version: "3.8"

services:
  # Portainer pour la gestion des conteneurs
  portainer:
    image: portainer/portainer-ce:latest
    container_name: portainer
    restart: unless-stopped
    ports:
      - "${PORTAINER_PORT}:9000"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - portainer_data:/data
    command: --admin-password-file /data/admin_password

  # FoundryVTT
  foundry:
    image: felddy/foundryvtt:release
    container_name: foundryvtt
    hostname: my_foundry_host
    init: true
    restart: unless-stopped
    volumes:
      - type: bind
        source: ${DATA_DIR}
        target: /data
    environment:
      - FOUNDRY_PASSWORD=${FOUNDRY_PASSWORD}
      - FOUNDRY_USERNAME=${FOUNDRY_USERNAME}
      - FOUNDRY_ADMIN_KEY=${FOUNDRY_ADMIN_KEY}
    ports:
      - "${FOUNDRY_PORT}:30000"
    depends_on:
      - portainer

volumes:
  portainer_data:

networks:
  default:
    name: foundry-network
EOF
    
    print_status "Fichier docker-compose.yml créé dans: $COMPOSE_DIR"
}

# Configuration de Portainer
setup_portainer_password() {
    print_header "CONFIGURATION DU MOT DE PASSE PORTAINER"
    
    echo -n "Définir un mot de passe pour Portainer (admin): "
    read -rs PORTAINER_PASSWORD
    echo
    
    # Créer le hash du mot de passe pour Portainer
    PORTAINER_HASH=$(echo -n "$PORTAINER_PASSWORD" | sha256sum | cut -d' ' -f1)
    
    # Créer le répertoire de données Portainer temporaire
    TEMP_PORTAINER_DIR="/tmp/portainer_data"
    mkdir -p "$TEMP_PORTAINER_DIR"
    echo -n "$PORTAINER_PASSWORD" > "$TEMP_PORTAINER_DIR/admin_password"
    
    print_status "Mot de passe Portainer configuré."
}

# Démarrage des services
start_services() {
    print_header "DÉMARRAGE DES SERVICES"
    
    cd "/home/$USER/foundry-stack"
    
    print_status "Démarrage des conteneurs..."
    docker-compose up -d
    
    print_status "Attente que les services démarrent..."
    sleep 10
    
    # Vérifier le statut des conteneurs
    docker-compose ps
}

# Création d'un script de gestion
create_management_script() {
    print_header "CRÉATION DU SCRIPT DE GESTION"
    
    cat > "/home/$USER/foundry-manager.sh" << 'EOF'
#!/bin/bash

COMPOSE_DIR="/home/$USER/foundry-stack"

case "$1" in
    start)
        echo "Démarrage des services FoundryVTT..."
        cd "$COMPOSE_DIR" && docker-compose up -d
        ;;
    stop)
        echo "Arrêt des services FoundryVTT..."
        cd "$COMPOSE_DIR" && docker-compose down
        ;;
    restart)
        echo "Redémarrage des services FoundryVTT..."
        cd "$COMPOSE_DIR" && docker-compose restart
        ;;
    status)
        echo "Statut des services:"
        cd "$COMPOSE_DIR" && docker-compose ps
        ;;
    logs)
        echo "Logs FoundryVTT:"
        cd "$COMPOSE_DIR" && docker-compose logs -f foundry
        ;;
    update)
        echo "Mise à jour des images Docker..."
        cd "$COMPOSE_DIR" && docker-compose pull && docker-compose up -d
        ;;
    backup)
        echo "Sauvegarde des données FoundryVTT..."
        BACKUP_DIR="/home/$USER/foundry-backups"
        mkdir -p "$BACKUP_DIR"
        tar -czf "$BACKUP_DIR/foundry-backup-$(date +%Y%m%d-%H%M%S).tar.gz" -C "$(dirname $DATA_DIR)" "$(basename $DATA_DIR)"
        echo "Sauvegarde créée dans: $BACKUP_DIR"
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status|logs|update|backup}"
        echo ""
        echo "  start   - Démarrer les services"
        echo "  stop    - Arrêter les services"
        echo "  restart - Redémarrer les services"
        echo "  status  - Afficher le statut"
        echo "  logs    - Afficher les logs de FoundryVTT"
        echo "  update  - Mettre à jour les images Docker"
        echo "  backup  - Créer une sauvegarde des données"
        exit 1
        ;;
esac
EOF

    chmod +x "/home/$USER/foundry-manager.sh"
    print_status "Script de gestion créé: /home/$USER/foundry-manager.sh"
}

# Configuration du firewall (optionnel)
configure_firewall() {
    print_header "CONFIGURATION DU FIREWALL (OPTIONNEL)"
    
    echo -n "Voulez-vous configurer le firewall UFW ? (y/N): "
    read -r response
    
    if [[ "$response" =~ ^[Yy]$ ]]; then
        sudo apt install -y ufw
        sudo ufw default deny incoming
        sudo ufw default allow outgoing
        sudo ufw allow ssh
        sudo ufw allow "$FOUNDRY_PORT"
        sudo ufw allow "$PORTAINER_PORT"
        sudo ufw --force enable
        print_status "Firewall configuré."
    fi
}

# Affichage des informations finales
display_final_info() {
    print_header "INSTALLATION TERMINÉE"
    
    echo -e "${GREEN}✓ Docker installé${NC}"
    echo -e "${GREEN}✓ Docker Compose installé${NC}"
    echo -e "${GREEN}✓ Portainer configuré${NC}"
    echo -e "${GREEN}✓ FoundryVTT configuré${NC}"
    echo ""
    echo -e "${BLUE}ACCÈS AUX SERVICES:${NC}"
    echo -e "• Portainer: ${YELLOW}http://$(hostname -I | awk '{print $1}'):$PORTAINER_PORT${NC}"
    echo -e "• FoundryVTT: ${YELLOW}http://$(hostname -I | awk '{print $1}'):$FOUNDRY_PORT${NC}"
    echo ""
    echo -e "${BLUE}GESTION DES SERVICES:${NC}"
    echo -e "• Script de gestion: ${YELLOW}/home/$USER/foundry-manager.sh${NC}"
    echo -e "• Répertoire Docker Compose: ${YELLOW}/home/$USER/foundry-stack${NC}"
    echo -e "• Données FoundryVTT: ${YELLOW}$DATA_DIR${NC}"
    echo ""
    echo -e "${YELLOW}IMPORTANT:${NC}"
    echo -e "• Redémarrez votre session pour que les permissions Docker prennent effet"
    echo -e "• Ou exécutez: ${YELLOW}newgrp docker${NC}"
    echo ""
    echo -e "${BLUE}COMMANDES UTILES:${NC}"
    echo -e "• Voir les logs: ${YELLOW}~/foundry-manager.sh logs${NC}"
    echo -e "• Redémarrer: ${YELLOW}~/foundry-manager.sh restart${NC}"
    echo -e "• Sauvegarder: ${YELLOW}~/foundry-manager.sh backup${NC}"
}

# Fonction principale
main() {
    print_header "INSTALLATION FOUNDRY STACK SUR RASPBERRY PI"
    
    # Vérifications préliminaires
    check_raspberry_pi
    
    # Obtenir les informations utilisateur
    get_user_input
    
    # Installation
    update_system
    install_docker
    install_docker_compose
    
    # Configuration
    create_data_directory
    setup_portainer_password
    create_docker_compose
    create_management_script
    
    # Démarrage
    start_services
    
    # Configuration optionnelle
    configure_firewall
    
    # Informations finales
    display_final_info
    
    print_status "Installation terminée avec succès!"
}

# Vérifier si le script est exécuté en tant que root
if [ "$EUID" -eq 0 ]; then
    print_error "Ne pas exécuter ce script en tant que root!"
    print_error "Utilisez: bash $0"
    exit 1
fi

# Exécuter le script principal
main "$@"
