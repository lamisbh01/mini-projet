-- =====================================================================
-- ETAPE 4 : Requetes de lecture (une par fonction api.get... du frontend)
-- Les alias (AS) font correspondre les noms SQL aux champs JSON du frontend.
-- Les %s sont les parametres cote Python (requetes parametrees = pas d'injection SQL).
-- =====================================================================
USE parking_db;

-- api.login : on recupere le hash, Python verifie avec bcrypt.checkpw()
SELECT id, username, role, password_hash FROM utilisateur WHERE username = %s;

-- api.getPlaces : id, number, status, user, since
SELECT p.id, p.numero AS number,
       CASE p.statut WHEN 'libre' THEN 'free' WHEN 'reservee' THEN 'reserved' ELSE 'occupied' END AS status,
       COALESCE(u_s.username, u_r.username, IF(p.statut='occupee','invité',NULL)) AS user,
       s.heure_entree AS since
FROM place p
LEFT JOIN stationnement s ON s.place_id = p.id AND s.heure_sortie IS NULL
LEFT JOIN utilisateur u_s ON u_s.id = s.utilisateur_id
LEFT JOIN reservation r ON r.place_id = p.id AND r.statut = 'active'
LEFT JOIN utilisateur u_r ON u_r.id = r.utilisateur_id
ORDER BY p.id;

-- api.getTariff
SELECT prix_heure FROM tarif ORDER BY date_debut DESC, id DESC LIMIT 1;

-- api.getUsers
SELECT id, username, role FROM utilisateur ORDER BY id;

-- api.addUser (le hash est calcule en Python avec bcrypt)
INSERT INTO utilisateur (username, password_hash, role) VALUES (%s, %s, %s);

-- api.addPlace
INSERT INTO place (numero) VALUES (%s);

-- api.getHistory (admin : tout ; client : ajouter WHERE u.username = %s)
SELECT s.id, p.numero AS place, COALESCE(u.username,'invité') AS user,
       s.heure_entree AS start, s.heure_sortie AS end,
       s.duree_secondes AS duration, s.montant AS cost
FROM stationnement s
JOIN place p ON p.id = s.place_id
LEFT JOIN utilisateur u ON u.id = s.utilisateur_id
WHERE s.heure_sortie IS NOT NULL
ORDER BY s.heure_sortie DESC;

-- statistiques (page Historique)
SELECT COUNT(*) AS nb, COALESCE(SUM(montant),0) AS recette, COALESCE(AVG(duree_secondes),0) AS duree_moyenne
FROM stationnement WHERE heure_sortie IS NOT NULL;

-- api.getGateLog
SELECT date_event AS time, message AS text FROM journal_barriere ORDER BY date_event DESC, id DESC LIMIT 20;

-- api.openGateManually
INSERT INTO journal_barriere (message) VALUES ('Ouverture manuelle par l''administrateur');
