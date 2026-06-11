# Changelog

Toutes les évolutions notables du projet seront documentées dans ce fichier.

## [v1.1] - 2026-06-11

### Ajouté

- Intégration complète de Docker Swarm.

- Ajout d'une animation de chargement lors du provisionnement.

- Ajout du champ "Mot de passe sudo" pour le déploiement des applications 

### Ansible

- Désactivation du contrôle de clé SSH 

- Intégration du mot de passe sudo dans les commandes de déclanchement
  
  
  
### Corrigé

- Correction du lancement des commandes Ansible depuis le conteneur.

- Correction de la transmission des identifiants SSH et sudo.

---

## [v1.0] - 2026-06-01

### Initialisation

- Création du projet Flask.

- Création du formulaire de provisionnement.

- Création de l'interface HTML/CSS.

- Récupération des informations utilisateur :
  
  - Adresse IP
  
  - Nom d'utilisateur
  
  - Mot de passe
  
  - Service à installer

- Mise en place de l'exécution des playbooks Ansible.

- Ajout des boutons de test de charge CPU et RAM.
