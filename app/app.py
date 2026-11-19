import os
import socket
import psycopg2
from psycopg2 import errors
from flask import Flask, jsonify

app = Flask(__name__)

def get_db_connection():
    return psycopg2.connect(
        host=os.environ.get("DB_HOST", "db"),
        database=os.environ.get("POSTGRES_DB"),
        user=os.environ.get("POSTGRES_USER"),
        password=os.environ.get("POSTGRES_PASSWORD"),
        connect_timeout=2
    )

def init_db():
    conn = get_db_connection()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute("""
                    CREATE TABLE IF NOT EXISTS visits (
                        id SERIAL PRIMARY KEY,
                        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                    );
                """)
    except errors.UniqueViolation:
        # Jiný worker/replika stihl tabulku vytvořit ve stejnou milisekundu
        pass
    finally:
        conn.close()

@app.route("/")
def index():
    conn = get_db_connection()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute("INSERT INTO visits DEFAULT VALUES RETURNING id;")
                visit_id = cur.fetchone()[0]
    finally:
        conn.close()

    return f"<h1>Hello {visit_id} from {socket.gethostname()} via Nginx v1</h1>"

@app.route("/health")
def health():
    return jsonify({"status": "healthy"}), 200

# Inicializace tabulky při startu
with app.app_context():
    init_db()
