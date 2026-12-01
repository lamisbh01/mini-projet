# Base de données - Smart Parking

Executer dans MySQL Workbench (File > Open SQL Script, puis l'éclair), dans l'ordre :

1. `01_schema.sql`      : crée `parking_db` et les 7 tables (ATTENTION : repart de zéro)
2. `02_seed.sql`        : places A1..A8, tarif 2 TND, comptes admin/client
3. `03_procedures.sql`  : logique métier (réserver, capteur, barrière, tarif)
4. `04_requetes_api.sql`: requêtes de lecture à copier dans l'API Python (%s = paramètres)

Comptes de démo : admin / admin123 et client / client123 (hashés en bcrypt).
Chaque membre exécute ces scripts sur sa machine ; la base elle-même n'est jamais commitée.
