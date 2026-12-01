-- =====================================================================
-- ETAPE 5 : Passer le parking de 8 places a 3 places (A1, A2, A3)
-- A executer APRES 01_schema.sql + 02_seed.sql (+ 03/04 si pas deja fait).
-- Re-executable sans danger.
-- =====================================================================
USE parking_db;

-- 1) Supprimer les places A4..A8 (leurs capteurs partent avec : ON DELETE CASCADE)
--    Echoue seulement si une de ces places a deja un historique de stationnement.
DELETE FROM place WHERE numero NOT IN ('A1','A2','A3');

-- 2) Aligner les broches des capteurs sur le montage de smart_parking.ino
UPDATE capteur c
JOIN place p ON p.id = c.place_id
SET c.broche = CASE p.numero
                 WHEN 'A1' THEN 'D6'
                 WHEN 'A2' THEN 'D7'
                 WHEN 'A3' THEN 'D8'
               END;

-- 3) Verification : doit afficher 3 lignes (A1/D6, A2/D7, A3/D8)
SELECT p.id, p.numero, p.statut, c.type, c.broche
FROM place p JOIN capteur c ON c.place_id = p.id
ORDER BY p.id;
