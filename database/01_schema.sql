-- =====================================================================
-- ETAPE 1 : Structure de la base (tables, cles, contraintes)
-- Projet : Smart Parking - ISET Bizerte
-- A executer UNE fois (re-executable : repart de zero).
-- =====================================================================

DROP DATABASE IF EXISTS parking_db;
CREATE DATABASE parking_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE parking_db;

-- ---------------------------------------------------------------------
-- utilisateur : correspond a db.users du frontend (username, password, role)
-- Le mot de passe est stocke HASHE (bcrypt), jamais en clair.
-- ---------------------------------------------------------------------
CREATE TABLE utilisateur (
  id            INT AUTO_INCREMENT PRIMARY KEY,
  username      VARCHAR(50)  NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  role          ENUM('client','admin') NOT NULL DEFAULT 'client',
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- place : correspond a db.places (number, status)
-- statut : libre / reservee / occupee  (free / reserved / occupied)
-- ---------------------------------------------------------------------
CREATE TABLE place (
  id      INT AUTO_INCREMENT PRIMARY KEY,
  numero  VARCHAR(10) NOT NULL UNIQUE,
  statut  ENUM('libre','reservee','occupee') NOT NULL DEFAULT 'libre'
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- capteur : un capteur (PIR / infrarouge) par place, branche sur l'Arduino
-- ---------------------------------------------------------------------
CREATE TABLE capteur (
  id        INT AUTO_INCREMENT PRIMARY KEY,
  type      ENUM('PIR','infrarouge') NOT NULL DEFAULT 'infrarouge',
  broche    VARCHAR(10) NULL,                 -- ex : D2 (pin Arduino)
  place_id  INT NOT NULL UNIQUE,
  CONSTRAINT fk_capteur_place FOREIGN KEY (place_id)
    REFERENCES place(id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- tarif : on garde l'historique ; le tarif courant = la ligne la plus recente.
-- DECIMAL(8,3) car le frontend affiche 3 decimales (TND).
-- ---------------------------------------------------------------------
CREATE TABLE tarif (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  prix_heure  DECIMAL(8,3) NOT NULL CHECK (prix_heure >= 0),
  date_debut  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- reservation : une reservation active max par utilisateur et par place
-- (le frontend refuse "deja une place reservee ou occupee").
-- 'actif' vaut 1 si active, NULL sinon -> l'unicite ne joue que sur les actives.
-- ---------------------------------------------------------------------
CREATE TABLE reservation (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  utilisateur_id  INT NOT NULL,
  place_id        INT NOT NULL,
  statut          ENUM('active','annulee','utilisee') NOT NULL DEFAULT 'active',
  date_reservation DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  actif TINYINT GENERATED ALWAYS AS (IF(statut = 'active', 1, NULL)) STORED,
  CONSTRAINT fk_res_user  FOREIGN KEY (utilisateur_id) REFERENCES utilisateur(id) ON DELETE CASCADE,
  CONSTRAINT fk_res_place FOREIGN KEY (place_id)       REFERENCES place(id)       ON DELETE CASCADE,
  UNIQUE KEY uq_res_user_active  (utilisateur_id, actif),
  UNIQUE KEY uq_res_place_active (place_id, actif)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- stationnement : une ligne par passage (= db.history + places occupees)
--   heure_sortie IS NULL  -> voiture actuellement garee
--   utilisateur_id NULL   -> "invite" (voiture sans compte, comme dans le frontend)
-- ---------------------------------------------------------------------
CREATE TABLE stationnement (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  place_id        INT NOT NULL,
  utilisateur_id  INT NULL,
  reservation_id  INT NULL,
  heure_entree    DATETIME NOT NULL,
  heure_sortie    DATETIME NULL,
  duree_secondes  INT NULL,
  prix_heure      DECIMAL(8,3) NULL,          -- tarif applique au moment de la sortie
  montant         DECIMAL(10,3) NULL,
  en_cours TINYINT GENERATED ALWAYS AS (IF(heure_sortie IS NULL, 1, NULL)) STORED,
  CONSTRAINT fk_stat_place FOREIGN KEY (place_id)       REFERENCES place(id),
  CONSTRAINT fk_stat_user  FOREIGN KEY (utilisateur_id) REFERENCES utilisateur(id) ON DELETE SET NULL,
  CONSTRAINT fk_stat_res   FOREIGN KEY (reservation_id) REFERENCES reservation(id) ON DELETE SET NULL,
  UNIQUE KEY uq_stat_place_en_cours (place_id, en_cours)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- journal_barriere : correspond a db.gateLog (evenements de la barriere)
-- ---------------------------------------------------------------------
CREATE TABLE journal_barriere (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  date_event  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  message     VARCHAR(255) NOT NULL
) ENGINE=InnoDB;

CREATE INDEX idx_stat_entree ON stationnement(heure_entree);
CREATE INDEX idx_journal_date ON journal_barriere(date_event);
