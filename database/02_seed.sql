-- =====================================================================
-- ETAPE 2 : Donnees de depart (memes que defaultDb() du frontend)
-- Comptes demo : admin / admin123  et  client / client123
-- (mots de passe hashes en bcrypt)
-- =====================================================================
USE parking_db;

INSERT INTO utilisateur (username, password_hash, role) VALUES
  ('admin',  '$2b$10$KVVlR09Cbf88XTFcpAzfu.fqev0ze6Fq0L7U6uSxnlPyKvZruxnda', 'admin'),
  ('client', '$2b$10$vMVXGJOOCNwO1qIqV.H4r.v3Qca/Dk76y2igNI3A3FpisjKBTHtQy', 'client');

INSERT INTO place (numero) VALUES ('A1'),('A2'),('A3');

-- un capteur par place (broches D2..D4 de l'Arduino, a adapter a votre montage)
INSERT INTO capteur (type, broche, place_id)
SELECT 'infrarouge', CONCAT('D', id + 1), id FROM place;

INSERT INTO tarif (prix_heure) VALUES (2.000);
