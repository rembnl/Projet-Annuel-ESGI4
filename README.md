# Projet Annuel - Provisionnement Automatisé avec Flask, Ansible et Docker Swarm

## Présentation

Ce projet a pour objectif de fournir une interface web permettant de déployer automatiquement un serveur web Apache ou Nginx sur une machine Ubuntu distante grâce à Ansible.

L'application est développée avec Flask et déployée dans un environnement conteneurisé Docker Swarm. Un répartiteur de charge HAProxy distribue les requêtes entre plusieurs instances de l'application.

---

## Fonctionnalités

* Création automatique de l'infrastructure par le script d'automatisation à choix.

  * 1) Déploiement complet / Mise à jour (Étapes 1 à 7).
  * 2) Afficher l'état (Services et Conteneurs).
  * 3) Modifier le nombre de conteneurs 'web' (Scale).
  * 4) Arrêter la stack et supprimer les conteneurs.
  * 5)
	* i) Activation de l'autoscaling.
	* ii) Désactivation de l'autoscaling.
  * 6) Quitter"

* Saisie des informations de connexion à une machine distante :

  * Adresse IP
  * Nom d'utilisateur
  * Mot de passe

* Choix du service à installer :

  * Apache
  * Nginx

* Exécution automatique d'un playbook Ansible

* Affichage du résultat du provisionnement dans l'interface web

* Déploiement de l'application dans un cluster Docker Swarm

* Répartition de charge via HAProxy


---

## Architecture du projet

```
.
├── app
│   ├── Ansible
│   │   └── playbook
│   │       ├── install_apache.yml
│   │       └── install_nginx.yml
│   ├── app.py
│   ├── Dockerfile
│   ├── requirements.txt
│   ├── static
│   │   └── style.css
│   └── templates
│       ├── index.html
│       └── result-ansible.html
├── compose.yml
├── haproxy.cfg
├── autoscaling.sg
├── Provisionnement-projet-annuel.txt
├── manage-swarm-autoscaling.sh
└── README.md
```

---

## Architecture technique

```
Utilisateur
      │
      ▼
manage-swarm-autoscaling
      │
      ▼
    HAProxy
      │
      ▼
 Docker Swarm
      │
      ▼
Application Flask
      │
      ▼
     Ansible
      │
      ▼
Machine Ubuntu distante
      │
      ├── Apache
      └── Nginx
```

---

## Technologies utilisées

* Python 3
* Flask
* Ansible
* Docker
* Docker Swarm
* HAProxy
* HTML5 / CSS3
* Ubuntu Server
* Script bash

---

## Playbooks Ansible

### Apache

```
app/Ansible/playbook/install_apache.yml
```

Installe et démarre le service Apache2 sur la machine distante.

### Nginx

```
app/Ansible/playbook/install_nginx.yml
```

Installe et démarre le service Nginx sur la machine distante.

---

## Déploiement automatique de l'infra

Depuis la racine du projet :

```bash
./manage-swarm-autoscaling.sh
```
---

## Méthode manuelle

### Construction de l'image Docker

Depuis la racine du projet :

```bash
docker build -t pannuel/flask-provisioning:latest ./app
```

---

### Initialisation du cluster Docker Swarm

```bash
docker swarm init
```

---

### Déploiement de la stack

```bash
docker stack deploy -c compose.yml provisioning
```

Vérification des services :

```bash
docker service ls
```

---

### Suppression de la stack

```bash
docker stack rm provisioning
```

---

### Vérification des logs

#### HAProxy

```bash
docker service logs provisioning_haproxy
```

#### Flask

```bash
docker service logs provisioning_flask
```

---

## Accès à l'application

Une fois la stack déployée :

```
http://127.0.0.1
```

ou

```
http://IP_DU_SERVEUR
```

---

## Fonctionnement

1. L'utilisateur renseigne :

   * l'adresse IP de la machine cible ;
   * le nom d'utilisateur ;
   * le mot de passe ;
   * le service à installer.

2. Flask récupère les informations du formulaire.

3. Flask exécute le playbook Ansible correspondant.

4. Ansible se connecte à la machine distante.

5. Apache ou Nginx est installé automatiquement.

6. Le résultat de l'exécution est affiché dans l'interface web.

---

## Auteur

Projet réalisé dans le cadre du projet annuel par le groupe Lucas EVERAËRE, Hugo GOURMELEN et Remi BONNEL
