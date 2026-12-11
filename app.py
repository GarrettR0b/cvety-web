import argparse
from datetime import datetime, timedelta
from decimal import Decimal
import os
from pathlib import Path
import re
import secrets
from threading import Lock
import time
from zoneinfo import ZoneInfo

from flask import Flask, abort, flash, g, redirect, render_template, request, session, url_for

# pgAdmin on Windows can load its PostgreSQL driver from the installed PostgreSQL bin directory.
pg_bin = Path(os.getenv("CVETY_PG_BIN", Path(os.getenv("ProgramFiles", "C:/Program Files")) / "PostgreSQL/18/bin"))
pg_dll_directory = os.add_dll_directory(str(pg_bin)) if os.name == "nt" and pg_bin.is_dir() else None
import psycopg
from psycopg.rows import dict_row


app = Flask(__name__)
app.config.update(
    SECRET_KEY=secrets.token_hex(32),
    MAX_CONTENT_LENGTH=64_000,
    PERMANENT_SESSION_LIFETIME=timedelta(minutes=30),
    SESSION_COOKIE_NAME="cvety_session",
    SESSION_COOKIE_SAMESITE="Strict",
    TRUSTED_HOSTS=["127.0.0.1", "localhost"],
)

# PostgreSQL stores the account credentials. Web sessions keep only an open connection.
connections = {}
connections_lock = Lock()
session_seconds = 1800
moscow = ZoneInfo("Europe/Moscow")

roles = {
    "cvety_admin": "Администратор",
    "cvety_menedzher": "Менеджер",
    "cvety_prodavec": "Продавец",
    "cvety_florist": "Флорист",
    "cvety_analitik": "Аналитик",
}
order_writers = {"cvety_admin", "cvety_menedzher", "cvety_prodavec"}
inventory_writers = {"cvety_admin", "cvety_menedzher"}
inventory_readers = inventory_writers | {"cvety_florist"}
report_readers = {"cvety_admin", "cvety_analitik"}
order_statuses = ("Новый", "В сборке", "Готов", "Завершён", "Отменён")


class UserInput(ValueError):
    pass


class LoginConnection:
    def __init__(self, connection, username):
        self.connection = connection
        self.username = username
        self.lock = Lock()
        self.expires = time.monotonic() + session_seconds


def forget_connection(key):
    with connections_lock:
        entry = connections.pop(key, None)
    if entry:
        with entry.lock:
            entry.connection.close()


def account(connection):
    row = connection.execute(
        """SELECT rolsuper,
                  ARRAY(SELECT rolname::text FROM pg_roles
                        WHERE rolname = ANY(%s) AND pg_has_role(session_user, oid, 'USAGE')) AS groups
           FROM pg_roles WHERE rolname = session_user""",
        (list(roles),),
    ).fetchone()
    return next((role for role in roles if role in row["groups"]), None) if not row["rolsuper"] else None


@app.before_request
def open_request():
    if request.endpoint == "static":
        return
    session.permanent = True
    session.setdefault("csrf", secrets.token_urlsafe(32))
    if request.method == "POST" and not secrets.compare_digest(
        session["csrf"], request.form.get("csrf", "")
    ):
        abort(400)

    with connections_lock:
        expired = [key for key, entry in connections.items() if entry.expires <= time.monotonic()]
    for key in expired:
        forget_connection(key)

    if request.endpoint in {"login", "logout"}:
        return
    with connections_lock:
        entry = connections.get(session.get("account"))
    if entry is None:
        return redirect(url_for("login"))
    entry.lock.acquire()
    g.connection_entry = entry
    if entry.connection.closed:
        return redirect(url_for("login"))
    entry.expires = time.monotonic() + session_seconds
    g.db = entry.connection
    g.username = entry.username
    try:
        g.role = account(g.db)
    except psycopg.OperationalError:
        return redirect(url_for("login"))
    if not g.role:
        abort(403)


@app.teardown_request
def release_request(_error):
    entry = g.pop("connection_entry", None)
    if entry:
        entry.lock.release()


@app.context_processor
def template_context():
    return dict(roles=roles, can_order=g.get("role") in order_writers,
                can_stock=g.get("role") in inventory_writers,
                can_report=g.get("role") in report_readers,
                sees_orders=g.get("role") != "cvety_analitik",
                sees_stock=g.get("role") in inventory_readers)


@app.after_request
def response_headers(response):
    if request.endpoint != "static":
        response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Security-Policy"] = (
        "default-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
    )
    return response


@app.template_filter("moment")
def moment(value):
    return value.astimezone(moscow).strftime("%d.%m.%Y, %H:%M")


@app.template_filter("money")
def money(value):
    return f"{value:,.2f}".replace(",", " ").replace(".", ",") + " ₽"


def rows(query, *args):
    return g.db.execute(query, args).fetchall()


def only(allowed):
    if g.role not in allowed:
        abort(403)


def shops():
    return rows("SELECT id, nazvanie FROM public.magaziny ORDER BY id")


def get_text(key, maximum=180):
    value = request.form.get(key, "").strip()
    if not value or len(value) > maximum:
        raise UserInput("Заполните обязательные поля и проверьте длину текста.")
    return value


def get_int(key, minimum=1, maximum=2_147_483_647):
    number = request.form.get(key, type=int)
    if number is None or not minimum <= number <= maximum:
        raise UserInput("Введите число в допустимом диапазоне.")
    return number


def get_number(key):
    raw = request.form.get(key, "").replace(",", ".")
    if not re.fullmatch(r"[0-9]{1,8}(\.[0-9]{1,2})?", raw) or Decimal(raw) <= 0:
        raise UserInput("Укажите положительное число с точностью до двух знаков.")
    return Decimal(raw)


def get_time():
    try:
        return datetime.strptime(request.form.get("when", ""), "%Y-%m-%dT%H:%M").replace(tzinfo=moscow)
    except ValueError:
        raise UserInput("Укажите дату и время по Москве.") from None


def phone():
    value = get_text("phone", 12)
    if not re.fullmatch(r"\+7[0-9]{10}", value):
        raise UserInput("Введите телефон в формате +7 и десять цифр.")
    return value


def show_error(error):
    if isinstance(error, UserInput):
        message = str(error)
    elif error.sqlstate in {"42501", "23514", "23505", "P4201", "P0001"} and not error.diag.constraint_name:
        message = error.diag.message_primary
    else:
        message = "Операция не выполнена. Проверьте введённые данные и права текущей роли."
    flash(message, "error")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        connection = None
        try:
            if not username or not password or len(username) > 63 or len(password) > 1024:
                raise UserInput("Введите логин и пароль PostgreSQL.")
            connection = psycopg.connect(
                host=os.getenv("CVETY_DB_HOST", "127.0.0.1"),
                port=os.getenv("CVETY_DB_PORT", "5432"),
                dbname=os.getenv("CVETY_DB_NAME", "cvety"),
                user=username,
                password=password,
                autocommit=True,
                connect_timeout=3,
                options="-c timezone=Europe/Moscow",
                row_factory=dict_row,
            )
            if not account(connection):
                raise UserInput("Этой учётной записи не назначена роль приложения.")
        except (psycopg.Error, UserInput) as error:
            if connection:
                connection.close()
            message = str(error) if isinstance(error, UserInput) else "Вход не выполнен. Проверьте логин, пароль и подключение к базе."
            flash(message, "error")
        else:
            forget_connection(session.get("account"))
            key = secrets.token_urlsafe(32)
            with connections_lock:
                connections[key] = LoginConnection(connection, username)
            session.clear()
            session["account"] = key
            return redirect(url_for("home"))
    return render_template("login.html")


@app.post("/logout")
def logout():
    forget_connection(session.get("account"))
    session.clear()
    return redirect(url_for("login"))


@app.get("/")
def home():
    return redirect(url_for("reports" if g.role == "cvety_analitik" else "orders"))


@app.route("/orders", methods=["GET", "POST"])
def orders():
    if g.role == "cvety_analitik":
        abort(403)
    if request.method == "POST":
        only(order_writers)
        try:
            store, product, amount = (get_int(name) for name in ("store", "product", "amount"))
            with g.db.transaction():
                client = rows("SELECT cvety_ops.oformit_klienta(%s,%s,%s) AS id",
                              store, get_text("client"), phone())[0]["id"]
                order = rows("SELECT cvety_ops.sozdat_zakaz(%s,%s,%s,'Самовывоз',NULL) AS id",
                             client, store, get_time())[0]["id"]
                g.db.execute("SELECT cvety_ops.ustanovit_poziciyu(%s,%s,%s)", (order, product, amount))
            flash(f"Заказ на самовывоз № {order} создан.", "success")
        except (psycopg.Error, UserInput) as error:
            show_error(error)
        return redirect(url_for("orders"))

    store = request.args.get("store", type=int)
    status = request.args.get("status", "")
    clauses, values = [], []
    if store:
        clauses.append("z.magazin_id = %s")
        values.append(store)
    if status:
        clauses.append("z.status = %s")
        values.append(status)
    where = "WHERE " + " AND ".join(clauses) if clauses else ""
    query = """SELECT z.id, m.nazvanie AS shop, z.status, z.data_polucheniya, items.summary
               {extra} FROM public.zakazy z JOIN public.magaziny m ON m.id = z.magazin_id
               LEFT JOIN LATERAL (
                   SELECT string_agg(t.nazvanie || ' × ' || p.kolichestvo, ', ' ORDER BY t.nazvanie) AS summary
                   FROM public.pozicii_zakaza p JOIN public.tovary t ON t.id = p.tovar_id
                   WHERE p.zakaz_id = z.id
               ) items ON true
               {client} {where} ORDER BY z.id DESC"""
    data = rows(query.format(
        extra="" if g.role == "cvety_florist" else ", z.sposob_polucheniya, k.fio",
        client="" if g.role == "cvety_florist" else "LEFT JOIN public.klienty k ON k.id = z.klient_id",
        where=where,
    ), *values)
    return render_template("orders.html", orders=data, stores=shops(), store=store, status=status,
                           products=products_on_sale() if g.role in order_writers else (),
                           status_options=order_statuses)


def products_on_sale():
    return rows("""SELECT DISTINCT t.id, t.nazvanie FROM public.tovary t
                  JOIN public.assortiment a ON a.tovar_id = t.id
                  WHERE a.v_prodazhe ORDER BY t.nazvanie""")


@app.get("/assortment")
def assortment():
    q = request.args.get("q", "").strip()[:100]
    store = request.args.get("store", type=int)
    category = request.args.get("category", type=int)
    available = request.args.get("available") == "1"
    products = rows("""SELECT m.nazvanie AS shop, t.nazvanie AS product, k.nazvanie AS category,
                              a.cena, d.dostupen
                       FROM public.assortiment a JOIN public.magaziny m ON m.id = a.magazin_id
                       JOIN public.tovary t ON t.id = a.tovar_id
                       JOIN public.kategorii k ON k.id = t.kategoriya_id
                       LEFT JOIN public.dostupnost d ON d.magazin_id = a.magazin_id AND d.tovar_id = a.tovar_id
                       WHERE (%s::integer IS NULL OR m.id = %s)
                         AND (%s::integer IS NULL OR k.id = %s)
                         AND position(lower(%s) in lower(t.nazvanie)) > 0
                         AND (NOT %s OR d.dostupen)
                       ORDER BY m.id, t.nazvanie""", store, store, category, category, q, available)
    return render_template("assortment.html", products=products, q=q, stores=shops(), store=store,
                           categories=rows("SELECT id,nazvanie FROM public.kategorii ORDER BY nazvanie"),
                           category=category, available=available)


@app.route("/delivery", methods=["GET", "POST"])
def delivery():
    only(order_writers)
    stores = shops()
    values = request.form if request.method == "POST" else request.args
    store = values.get("store", stores[0]["id"] if stores else None, type=int)
    product = values.get("product", type=int)
    when = values.get("when", "")
    variants = []
    contact = {name: request.form.get(name, "") for name in ("client", "phone", "address", "amount")}
    if request.method == "POST":
        try:
            store, product = get_int("store"), get_int("product")
            variants = rows("SELECT * FROM cvety_ops.varianty_dostavki(%s,%s,%s)",
                            store, get_time(), product)
            if "slot" in request.form:
                slot = get_int("slot")
                if not any(v["slot_id"] == slot and v["mozhno_oformit"] for v in variants):
                    raise UserInput("Этот вариант недоступен. Выберите время из обновлённого списка.")
                result = rows("SELECT cvety_ops.oformit_dostavku(%s,%s,%s,%s,%s,%s) AS id",
                              slot, get_text("client"), phone(), get_text("address"),
                              product, get_int("amount"))[0]["id"]
                flash(f"Заказ № {result} оформлен. Место на сборку и курьера забронировано.", "success")
                return redirect(url_for("orders"))
        except (psycopg.Error, UserInput) as error:
            show_error(error)
            if isinstance(error, psycopg.Error) and error.sqlstate == "P4201":
                variants = []
    return render_template("delivery.html", stores=stores, store=store, products=products_on_sale(),
                           product=product, when=when, variants=variants, contact=contact)


@app.route("/slots", methods=["GET", "POST"])
def slots():
    only(inventory_writers)
    if request.method == "POST":
        try:
            g.db.execute("SELECT cvety_ops.nastroit_slot(%s,%s,%s,%s)",
                         (get_int("store"), get_time(), get_int("assembly", 0, 1000), get_int("couriers", 0, 1000)))
            flash("Слот доставки сохранён.", "success")
        except (psycopg.Error, UserInput) as error:
            show_error(error)
        return redirect(url_for("slots"))
    return render_template("slots.html", stores=shops(), schedule=rows("SELECT * FROM cvety_ops.raspisanie_dostavki()"))


@app.route("/stock", methods=["GET", "POST"])
def stock():
    only(inventory_readers)
    if request.method == "POST":
        action = request.form.get("action")
        try:
            if action == "request":
                g.db.execute("SELECT cvety_ops.sozdat_zayavku(%s,%s,%s)",
                             (get_int("store"), get_int("material"), get_number("amount")))
            else:
                only(inventory_writers)
                if action == "receive":
                    g.db.execute("SELECT cvety_ops.prinyat_partiyu(%s,%s,%s,%s,%s::date,%s::date,%s,%s)",
                                 (get_int("store"), get_int("material"), get_int("supplier"), get_text("lot"),
                                  get_text("arrived", 10), request.form.get("expires") or None,
                                  get_number("amount"), get_number("price")))
                elif action == "expires":
                    g.db.execute("SELECT cvety_ops.utochnit_srok_partii(%s,%s::date)",
                                 (get_int("lot"), request.form.get("expires") or None))
                elif action == "writeoff":
                    g.db.execute("SELECT cvety_ops.spisat_partiyu(%s,%s,%s)",
                                 (get_int("lot"), get_number("amount"), get_text("reason")))
                elif action == "process":
                    g.db.execute("SELECT cvety_ops.obrabotat_zayavku(%s,%s)",
                                 (get_int("purchase"), get_text("status")))
                else:
                    abort(400)
            flash("Изменения сохранены.", "success")
        except (psycopg.Error, UserInput) as error:
            show_error(error)
        return redirect(url_for("stock"))
    lots = rows("""SELECT p.id,p.nomer_partii,m.nazvanie AS shop,a.nazvanie AS material,
                          p.ostatok, p.goden_do,
                          CASE WHEN p.data_postavki > CURRENT_DATE THEN 'Ожидается'
                               WHEN p.goden_do < CURRENT_DATE THEN 'Просрочена'
                               WHEN p.ostatok = 0 THEN 'Израсходована' ELSE 'Годна' END AS state
                   FROM public.partii p JOIN public.magaziny m ON m.id = p.magazin_id
                   JOIN public.materialy a ON a.id = p.material_id
                   ORDER BY p.id DESC""")
    purchases = rows("""SELECT z.id,m.nazvanie AS shop,a.nazvanie AS material,z.kolichestvo,z.status
                        FROM public.zayavki_na_zakupku z JOIN public.magaziny m ON m.id = z.magazin_id
                        JOIN public.materialy a ON a.id = z.material_id ORDER BY z.id DESC""")
    return render_template("stock.html", stores=shops(), lots=lots, purchases=purchases,
                           materials=rows("SELECT id,nazvanie FROM public.materialy ORDER BY nazvanie"),
                           suppliers=rows("SELECT id,nazvanie FROM public.postavshiki ORDER BY nazvanie")
                           if g.role in inventory_writers else ())


@app.get("/reports")
def reports():
    only(report_readers)
    return render_template("reports.html",
                           network=rows("SELECT zakazov,vyruchka FROM public.otchet_set")[0],
                           stores=rows("SELECT magazin,gorod,zakazov,vyruchka FROM public.otchet_magaziny ORDER BY magazin"),
                           products=rows("SELECT tovar,kategoriya,prodano,vyruchka FROM public.otchet_tovary ORDER BY prodano DESC,tovar"),
                           staff=rows("SELECT fio,dolzhnost,zaversheno,v_rabote FROM public.otchet_sotrudniki ORDER BY zaversheno DESC,fio"))


@app.route("/accounts", methods=["GET", "POST"])
def accounts():
    only({"cvety_admin"})
    if request.method == "POST":
        try:
            alias = get_text("username", 30)
            if not re.fullmatch(r"[a-z0-9_]{2,30}", alias):
                raise UserInput("В логине допустимы только строчные латинские буквы, цифры и подчёркивание.")
            username = "cvety_user_" + alias
            password = request.form.get("password", "")
            if not 10 <= len(password) <= 128:
                raise UserInput("Пароль должен содержать от 10 до 128 символов.")
            verifier = g.db.pgconn.encrypt_password(password.encode(), username.encode(), b"scram-sha-256")
            g.db.execute("SELECT cvety_ops.zaregistrirovat_login(%s,%s,%s,%s)",
                         (username, verifier.decode(), get_text("role"), request.form.get("employee", type=int)))
            flash(f"Учётная запись {username} создана.", "success")
        except (psycopg.Error, UserInput) as error:
            show_error(error)
        return redirect(url_for("accounts"))
    employees = rows("SELECT id,fio,dolzhnost FROM public.sotrudniki WHERE login IS NULL ORDER BY fio")
    return render_template("accounts.html", employees=employees)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Локальный интерфейс cvety")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    app.run(host="127.0.0.1", port=args.port, debug=False)
