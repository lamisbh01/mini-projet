"""SMART PARKING - serveur Python (un seul fichier)

Relie le site (tempalate/), la base MySQL (database/) et l'Arduino (liaison serie).

Installation :   pip install flask flask-cors mysql-connector-python bcrypt pyserial
Lancer       :   python app.py        (test : http://localhost:5000/api/places)

Reglages : voir la partie 1 ci-dessous (mot de passe MySQL, port de l'Arduino...).
Ils peuvent aussi etre donnes par variables d'environnement, ex. sous PowerShell :
    $env:DB_PASSWORD = "mon_mot_de_passe"
    $env:SERIAL_PORT = "COM3"
"""
import json
import os
import threading
import time

import bcrypt
import mysql.connector
import serial  # pyserial
from flask import Flask, jsonify, request, send_from_directory
from flask_cors import CORS


# =====================================================================
# 1. REGLAGES
# =====================================================================

DB = {
    "host": os.getenv("DB_HOST", "localhost"),
    "user": os.getenv("DB_USER", "root"),
    "password": os.getenv("DB_PASSWORD", ""),
    "database": os.getenv("DB_NAME", "parking_db"),
}

# Port serie de l'Arduino (ex. COM3 sous Windows, /dev/ttyACM0 sous Linux).
# Laisser vide pour lancer le serveur SANS Arduino (mode demo avec les boutons du site).
SERIAL_PORT = os.getenv("SERIAL_PORT", "")
SERIAL_BAUD = 9600

PORT = int(os.getenv("PORT", "5000"))


# =====================================================================
# 2. BASE DE DONNEES : requetes + procedures stockees (03_procedures.sql)
# =====================================================================
def connect():
    # autocommit : les procedures gerent elles-memes leurs transactions (START TRANSACTION / COMMIT)
    return mysql.connector.connect(autocommit=True, **DB)


def query(sql, params=(), one=False):
    """SELECT -> liste de dictionnaires (ou un seul dictionnaire / None si one=True)."""
    conn = connect()
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        rows = cur.fetchall()
        return (rows[0] if rows else None) if one else rows
    finally:
        conn.close()


def execute(sql, params=()):
    """INSERT / UPDATE / DELETE -> id de la ligne creee."""
    conn = connect()
    try:
        cur = conn.cursor()
        cur.execute(sql, params)
        return cur.lastrowid
    finally:
        conn.close()


def call(proc, args=()):
    """CALL sp_xxx(...) -> liste des resultats ; chaque resultat = liste de dictionnaires."""
    conn = connect()
    try:
        cur = conn.cursor()
        cur.callproc(proc, args)
        results = []
        for r in cur.stored_results():
            cols = r.column_names
            results.append([dict(zip(cols, row)) for row in r.fetchall()])
        return results
    finally:
        conn.close()


def ms(dt):
    """datetime MySQL -> millisecondes (le format que le front-end attend)."""
    return int(dt.timestamp() * 1000) if dt else None


def toggle_place(place_id):
    """Appelle sp_capteur_bascule. Renvoie l'enregistrement d'historique si c'etait une SORTIE,
    sinon None (entree)."""
    results = call("sp_capteur_bascule", (place_id,))
    rows = results[0] if results else []
    row = rows[0] if rows else None
    if not row or row.get("id") is None:
        return None
    return {
        "id": row["id"],
        "place": row["place"],
        "user": row["user"] or "invité",
        "start": ms(row["heure_entree"]),
        "end": ms(row["heure_sortie"]),
        "duration": int(row["duree_secondes"]) * 1000,
        "cost": float(row["montant"]),
    }


# =====================================================================
# 3. ARDUINO : liaison serie
#    Recoit  : {"event":"place","place":1,"occupee":1}  (un capteur PIR a bascule)
#              {"libres":2,"places":[1,0,0]}             (rapport toutes les 2 s, ignore)
#    Envoie  : 'O' -> la barriere s'ouvre (elle se referme toute seule)
# =====================================================================




class ArduinoLink:
    def __init__(self, on_place_event):
        self.on_place_event = on_place_event
        self.ser = None
        self.lock = threading.Lock()

    def start(self):
        if not SERIAL_PORT:
            print("[arduino] SERIAL_PORT vide : mode demo, pas d'Arduino.")
            return
        threading.Thread(target=self._run, daemon=True).start()

    def send(self, char):
        """Envoie une commande a l'Arduino (ne fait rien s'il n'est pas connecte)."""
        with self.lock:
            if self.ser is None:
                print("[arduino] (pas connecte) commande ignoree :", char)
                return
            try:
                self.ser.write(char.encode())
            except serial.SerialException as e:
                print("[arduino] erreur d'envoi :", e)

    def _run(self):
        while True:
            try:
                with self.lock:
                    self.ser = serial.Serial(SERIAL_PORT, SERIAL_BAUD, timeout=1)
                print("[arduino] connecte sur", SERIAL_PORT)
                time.sleep(2)  # l'Arduino redemarre quand le port s'ouvre
                self._lire()
            except serial.SerialException as e:
                print("[arduino] port indisponible (", e, ") - nouvel essai dans 5 s")
            with self.lock:
                if self.ser:
                    self.ser.close()
                self.ser = None
            time.sleep(5)

    def _lire(self):
        while True:
            line = self.ser.readline().decode(errors="ignore").strip()
            if not line.startswith("{"):
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            if msg.get("event") == "place":
                try:
                    self.on_place_event(msg)
                except Exception as e:  # une erreur SQL ne doit pas arreter la lecture
                    print("[arduino] erreur evenement place :", e)


# =====================================================================
# 4. API FLASK : une route par fonction de l'objet `api` du front-end
# =====================================================================
# Frontend: ../tempalate/
FRONTEND_DIR = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "tempalate")
)

app = Flask(
    __name__,
    static_folder=FRONTEND_DIR,
    static_url_path=""
)

CORS(app)


@app.get("/")
def home():
    return send_from_directory(FRONTEND_DIR, "index.html")

# ------------------------------------------------------------------
# Arduino
# ------------------------------------------------------------------
def on_place_event(msg):
    """Un PIR a detecte quelque chose : on bascule la place SEULEMENT si la base n'est pas
    deja d'accord avec le capteur (evite d'inverser l'etat si un evenement est manque)."""
    numero = "A" + str(msg["place"])
    row = query("SELECT id, statut FROM place WHERE numero = %s", (numero,), one=True)
    if not row:
        return
    occupee_en_base = row["statut"] == "occupee"
    if occupee_en_base != bool(msg["occupee"]):
        record = toggle_place(row["id"])
        print("[arduino] place", numero, "->", "occupee" if msg["occupee"] else "libre")
        if record:  # une sortie : la barriere s'ouvre
            link.send("O")


link = ArduinoLink(on_place_event)


# ------------------------------------------------------------------
# Erreurs : le front-end affiche simplement le texte de {"error": "..."}
# ------------------------------------------------------------------
@app.errorhandler(mysql.connector.Error)
def erreur_sql(e):
    if e.errno == 1644:  # SIGNAL SQLSTATE '45000' des procedures = message lisible
        return jsonify(error=e.msg), 400
    if e.errno == 1062:  # doublon (UNIQUE)
        return jsonify(error="Cet élément existe déjà."), 409
    print("[sql]", e)
    return jsonify(error="Erreur de base de données."), 500


# ------------------------------------------------------------------
# Connexion
# ------------------------------------------------------------------
@app.post("/api/login")
def login():
    data = request.get_json()
    row = query(
        "SELECT id, username, role, password_hash FROM utilisateur WHERE username = %s",
        (data.get("username", ""),), one=True)
    ok = row and bcrypt.checkpw(data.get("password", "").encode(), row["password_hash"].encode())
    if not ok:
        return jsonify(error="Identifiants incorrects."), 401
    return jsonify(username=row["username"], role=row["role"])


# ------------------------------------------------------------------
# Places et reservations
# ------------------------------------------------------------------
@app.get("/api/places")
def get_places():
    rows = query("""
        SELECT p.id, p.numero AS number,
               CASE p.statut WHEN 'libre' THEN 'free' WHEN 'reservee' THEN 'reserved' ELSE 'occupied' END AS status,
               COALESCE(u_s.username, u_r.username, IF(p.statut='occupee','invité',NULL)) AS user,
               s.heure_entree AS since
        FROM place p
        LEFT JOIN stationnement s ON s.place_id = p.id AND s.heure_sortie IS NULL
        LEFT JOIN utilisateur u_s ON u_s.id = s.utilisateur_id
        LEFT JOIN reservation r ON r.place_id = p.id AND r.statut = 'active'
        LEFT JOIN utilisateur u_r ON u_r.id = r.utilisateur_id
        ORDER BY p.id""")
    for r in rows:
        r["since"] = ms(r["since"])
    return jsonify(rows)


@app.post("/api/reserve")
def reserve():
    d = request.get_json()
    call("sp_reserver", (d["placeId"], d["username"]))
    return jsonify(ok=True)


@app.post("/api/cancel")
def cancel():
    d = request.get_json()
    call("sp_annuler_reservation", (d["placeId"], d["username"]))
    return jsonify(ok=True)


@app.post("/api/sensor/<int:place_id>")
def sensor(place_id):
    """Bouton « Simuler capteur » du site (le vrai capteur passe par arduino.py)."""
    record = toggle_place(place_id)
    if record:
        link.send("O")
    return jsonify(record)  # null si c'etait une entree


# ------------------------------------------------------------------
# Tarif
# ------------------------------------------------------------------
@app.get("/api/tariff")
def get_tariff():
    row = query("SELECT prix_heure FROM tarif ORDER BY date_debut DESC, id DESC LIMIT 1", one=True)
    return jsonify(tariff=float(row["prix_heure"]))


@app.put("/api/tariff")
def set_tariff():
    call("sp_changer_tarif", (request.get_json()["value"],))
    return jsonify(ok=True)


# ------------------------------------------------------------------
# Gestion des places (admin)
# ------------------------------------------------------------------
@app.post("/api/places")
def add_place():
    numero = request.get_json()["number"]
    try:
        execute("INSERT INTO place (numero) VALUES (%s)", (numero,))
    except mysql.connector.IntegrityError:
        return jsonify(error="Ce numéro de place existe déjà."), 409
    return jsonify(ok=True)


@app.delete("/api/places/<int:place_id>")
def delete_place(place_id):
    call("sp_supprimer_place", (place_id,))
    return jsonify(ok=True)


# ------------------------------------------------------------------
# Utilisateurs (admin)
# ------------------------------------------------------------------
@app.get("/api/users")
def get_users():
    return jsonify(query("SELECT id, username, role FROM utilisateur ORDER BY id"))


@app.post("/api/users")
def add_user():
    d = request.get_json()
    hashed = bcrypt.hashpw(d["password"].encode(), bcrypt.gensalt()).decode()
    try:
        execute("INSERT INTO utilisateur (username, password_hash, role) VALUES (%s, %s, %s)",
                   (d["username"], hashed, d["role"]))
    except mysql.connector.IntegrityError:
        return jsonify(error="Ce nom existe déjà."), 409
    return jsonify(ok=True)


@app.delete("/api/users/<int:user_id>")
def delete_user(user_id):
    # une reservation active disparait avec l'utilisateur : on libere d'abord sa place
    execute("""UPDATE place SET statut = 'libre'
                  WHERE id IN (SELECT place_id FROM reservation
                               WHERE utilisateur_id = %s AND statut = 'active')""", (user_id,))
    execute("DELETE FROM utilisateur WHERE id = %s", (user_id,))
    return jsonify(ok=True)


# ------------------------------------------------------------------
# Historique et barriere
# ------------------------------------------------------------------
@app.get("/api/history")
def get_history():
    rows = query("""
        SELECT s.id, p.numero AS place, COALESCE(u.username,'invité') AS user,
               s.heure_entree AS start, s.heure_sortie AS end,
               s.duree_secondes AS duration, s.montant AS cost
        FROM stationnement s
        JOIN place p ON p.id = s.place_id
        LEFT JOIN utilisateur u ON u.id = s.utilisateur_id
        WHERE s.heure_sortie IS NOT NULL
        ORDER BY s.heure_sortie DESC""")
    for r in rows:
        r["start"] = ms(r["start"])
        r["end"] = ms(r["end"])
        r["duration"] = int(r["duration"]) * 1000
        r["cost"] = float(r["cost"])
    return jsonify(rows)


@app.get("/api/gate-log")
def gate_log():
    rows = query("""SELECT date_event AS time, message AS text FROM journal_barriere
                       ORDER BY date_event DESC, id DESC LIMIT 20""")
    for r in rows:
        r["time"] = ms(r["time"])
    return jsonify(rows)


@app.post("/api/gate/request")
def request_entry():
    """Une voiture arrive : la barriere s'ouvre-t-elle ? (avec ou sans reservation)"""
    avec = bool(request.get_json().get("withReservation"))
    rows = call("sp_demande_entree", (avec,))[0]
    allowed = bool(int(rows[0]["autorise"]))
    if allowed:
        link.send("O")
    return jsonify(allowed=allowed)


@app.post("/api/gate/open-manual")
def open_manual():
    execute("INSERT INTO journal_barriere (message) VALUES ('Ouverture manuelle par l''administrateur')")
    link.send("O")
    return jsonify(ok=True)


if __name__ == "__main__":
    link.start()
    app.run(host="0.0.0.0", port=PORT, debug=False)