-- =====================================================================
-- ETAPE 3 : Logique metier (equivalent de l'objet "api" de script.js)
-- Chaque procedure = une action atomique. Le serveur Python fait juste
-- CALL sp_xxx(...). Les erreurs sont levees avec SIGNAL (message lisible).
-- =====================================================================
USE parking_db;
DROP PROCEDURE IF EXISTS sp_reserver;
DROP PROCEDURE IF EXISTS sp_annuler_reservation;
DROP PROCEDURE IF EXISTS sp_capteur_bascule;
DROP PROCEDURE IF EXISTS sp_demande_entree;
DROP PROCEDURE IF EXISTS sp_changer_tarif;
DROP PROCEDURE IF EXISTS sp_supprimer_place;
DELIMITER $$

-- api.reserve(placeId, username)
CREATE PROCEDURE sp_reserver(IN p_place_id INT, IN p_username VARCHAR(50))
BEGIN
  DECLARE v_user INT; DECLARE v_statut VARCHAR(10);
  SELECT id INTO v_user FROM utilisateur WHERE username = p_username;
  IF EXISTS (SELECT 1 FROM reservation WHERE utilisateur_id = v_user AND statut = 'active')
     OR EXISTS (SELECT 1 FROM stationnement WHERE utilisateur_id = v_user AND heure_sortie IS NULL) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Vous avez deja une place reservee ou occupee.';
  END IF;
  START TRANSACTION;
  SELECT statut INTO v_statut FROM place WHERE id = p_place_id FOR UPDATE;
  IF v_statut IS NULL OR v_statut <> 'libre' THEN
    ROLLBACK;
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cette place n''est plus libre.';
  END IF;
  UPDATE place SET statut = 'reservee' WHERE id = p_place_id;
  INSERT INTO reservation (utilisateur_id, place_id) VALUES (v_user, p_place_id);
  COMMIT;
END$$

-- api.cancelReservation(placeId, username)
CREATE PROCEDURE sp_annuler_reservation(IN p_place_id INT, IN p_username VARCHAR(50))
BEGIN
  DECLARE v_res INT;
  START TRANSACTION;
  SELECT r.id INTO v_res FROM reservation r JOIN utilisateur u ON u.id = r.utilisateur_id
   WHERE r.place_id = p_place_id AND r.statut = 'active' AND u.username = p_username FOR UPDATE;
  IF v_res IS NOT NULL THEN
    UPDATE reservation SET statut = 'annulee' WHERE id = v_res;
    UPDATE place SET statut = 'libre' WHERE id = p_place_id;
  END IF;
  COMMIT;
END$$

-- api.toggleSensor(placeId) : appelee par l'Arduino (via l'API Python)
--   place occupee  -> SORTIE : calcule duree + montant, libere la place
--   sinon          -> ENTREE : occupe la place (reservee -> au nom du client, libre -> invite)
CREATE PROCEDURE sp_capteur_bascule(IN p_place_id INT)
BEGIN
  DECLARE v_statut VARCHAR(10); DECLARE v_numero VARCHAR(10);
  DECLARE v_stat INT; DECLARE v_entree DATETIME; DECLARE v_prix DECIMAL(8,3);
  DECLARE v_duree INT; DECLARE v_res INT; DECLARE v_user INT;

  START TRANSACTION;
  SELECT statut, numero INTO v_statut, v_numero FROM place WHERE id = p_place_id FOR UPDATE;
  IF v_statut IS NULL THEN
    ROLLBACK; SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Place inconnue.';
  END IF;

  IF v_statut = 'occupee' THEN
    SELECT id, heure_entree INTO v_stat, v_entree FROM stationnement
      WHERE place_id = p_place_id AND heure_sortie IS NULL;
    SELECT prix_heure INTO v_prix FROM tarif ORDER BY date_debut DESC, id DESC LIMIT 1;
    SET v_duree = TIMESTAMPDIFF(SECOND, v_entree, NOW());
    UPDATE stationnement
       SET heure_sortie = NOW(), duree_secondes = v_duree, prix_heure = v_prix,
           montant = ROUND(v_duree / 3600 * v_prix, 3)
     WHERE id = v_stat;
    UPDATE place SET statut = 'libre' WHERE id = p_place_id;
    INSERT INTO journal_barriere (message)
      VALUES (CONCAT('Sortie : place ', v_numero, ' liberee'));
    COMMIT;
    -- resultat renvoye a l'API (equivalent du "record")
    SELECT s.id, p.numero AS place, u.username AS user, s.heure_entree, s.heure_sortie,
           s.duree_secondes, s.montant
      FROM stationnement s JOIN place p ON p.id = s.place_id
      LEFT JOIN utilisateur u ON u.id = s.utilisateur_id WHERE s.id = v_stat;
  ELSE
    SELECT id, utilisateur_id INTO v_res, v_user FROM reservation
      WHERE place_id = p_place_id AND statut = 'active';
    IF v_res IS NOT NULL THEN
      UPDATE reservation SET statut = 'utilisee' WHERE id = v_res;
    END IF;
    INSERT INTO stationnement (place_id, utilisateur_id, reservation_id, heure_entree)
      VALUES (p_place_id, v_user, v_res, NOW());
    UPDATE place SET statut = 'occupee' WHERE id = p_place_id;
    INSERT INTO journal_barriere (message)
      VALUES (CONCAT('Entree detectee : place ', v_numero));
    COMMIT;
    SELECT NULL AS id;   -- pas de facture a l'entree
  END IF;
END$$

-- api.requestEntry(withReservation) : la barriere s'ouvre-t-elle ? (renvoie 1 ou 0)
CREATE PROCEDURE sp_demande_entree(IN p_avec_reservation BOOLEAN)
BEGIN
  DECLARE v_ok BOOLEAN;
  IF p_avec_reservation THEN
    SET v_ok = EXISTS (SELECT 1 FROM place WHERE statut = 'reservee');
  ELSE
    SET v_ok = EXISTS (SELECT 1 FROM place WHERE statut = 'libre');
  END IF;
  INSERT INTO journal_barriere (message) VALUES (
    IF(v_ok, 'Entree autorisee : barriere ouverte',
       IF(p_avec_reservation, 'Entree refusee : aucune reservation', 'Entree refusee : parking complet')));
  SELECT v_ok AS autorise;
END$$

-- api.setTariff(value) : on ajoute une ligne (historique conserve)
CREATE PROCEDURE sp_changer_tarif(IN p_prix DECIMAL(8,3))
BEGIN
  IF p_prix < 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tarif invalide.';
  END IF;
  INSERT INTO tarif (prix_heure) VALUES (p_prix);
END$$

-- api.deletePlace(id) : seulement si libre
CREATE PROCEDURE sp_supprimer_place(IN p_place_id INT)
BEGIN
  IF EXISTS (SELECT 1 FROM place WHERE id = p_place_id AND statut <> 'libre') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Impossible : la place n''est pas libre.';
  END IF;
  DELETE FROM place WHERE id = p_place_id;
END$$

DELIMITER ;
