import os
import secrets
from functools import wraps
from flask import Flask, jsonify, request
from flask_cors import CORS
import mysql.connector
from passlib.hash import sha512_crypt

app = Flask(__name__)
CORS(app)  # Local dev only; restrict origins before any real deployment

# In-memory session token store for local prototype testing
SESSIONS = {}

VALID_STATUSES = {"Present", "Late", "Excused", "Absent"}
VALID_REQUEST_TYPES = {"excuse", "dispute"}
VALID_DECISIONS = {"approved", "rejected"}
VALID_ROLES = {"admin", "teacher", "student"}
VALID_ACCT_STATUSES = {"active", "inactive"}


def get_db():
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        user=os.getenv("DB_USER", "root"),
        password=os.getenv("DB_PASS", "YOUR_MYSQL_PASSWORD"),
        database="checkin_trailblazers",
    )


def get_current_user():
    auth_header = request.headers.get("Authorization", "")
    if not auth_header.startswith("Bearer "):
        return None
    token = auth_header.split(" ", 1)[1].strip()
    return SESSIONS.get(token)


def require_auth(*allowed_roles):
    def decorator(fn):
        @wraps(fn)
        def wrapper(*args, **kwargs):
            user = get_current_user()
            if not user:
                return jsonify({"error": "Authentication required"}), 401
            if allowed_roles and user["role"] not in allowed_roles:
                return jsonify({"error": "Forbidden for your role"}), 403
            return fn(user, *args, **kwargs)
        return wrapper
    return decorator


def write_audit(cur, account_id, action, table_name, record_id):
    cur.execute(
        """
        INSERT INTO audit_log (account_id, action, table_name, record_id)
        VALUES (%s, %s, %s, %s)
        """,
        (account_id, action, table_name, str(record_id)),
    )


# ---------------------------------------------------------------------
# Health & Auth
# ---------------------------------------------------------------------

@app.get("/api/health")
def health():
    conn = get_db()
    cur = conn.cursor()
    try:
        cur.execute("SELECT COUNT(*) FROM student")
        students = cur.fetchone()[0]
        cur.execute("SELECT COUNT(*) FROM enrollment")
        enrollments = cur.fetchone()[0]
        return jsonify({"status": "ok", "students": students, "enrollments": enrollments})
    finally:
        cur.close()
        conn.close()


@app.post("/api/login")
def login():
    data = request.get_json(silent=True) or {}
    username = (data.get("username") or "").strip()
    password = data.get("password") or ""

    if not username or not password:
        return jsonify({"error": "Username and password are required"}), 400

    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT u.account_id, u.username, u.password_hash, u.role, u.status,
                   a.admin_id, a.admin_name,
                   t.teacher_id, t.teacher_name, t.course_id AS teacher_course_id,
                   s.student_id, s.student_name, s.course_id AS student_course_id
            FROM user_account u
            LEFT JOIN admin a   ON a.account_id = u.account_id
            LEFT JOIN teacher t ON t.account_id = u.account_id
            LEFT JOIN student s ON s.account_id = u.account_id
            WHERE u.username = %s
            """,
            (username,),
        )
        row = cur.fetchone()
        if not row or row["status"] != "active":
            return jsonify({"error": "Invalid credentials or inactive account"}), 401

        if not sha512_crypt.verify(password, row["password_hash"]):
            cur.execute(
                "UPDATE user_account SET failed_logins = failed_logins + 1 WHERE account_id = %s",
                (row["account_id"],),
            )
            conn.commit()
            return jsonify({"error": "Invalid credentials"}), 401

        cur.execute(
            "UPDATE user_account SET failed_logins = 0, last_login_at = NOW() WHERE account_id = %s",
            (row["account_id"],),
        )
        write_audit(cur, row["account_id"], "login", "user_account", row["account_id"])
        conn.commit()

        full_name = row["admin_name"] or row["teacher_name"] or row["student_name"] or row["username"]
        course_id = row["teacher_course_id"] or row["student_course_id"] or 0
        user_info = {
            "account_id": row["account_id"],
            "username": row["username"],
            "role": row["role"],
            "full_name": full_name,
            "course_id": course_id,
            "admin_id": row["admin_id"],
            "teacher_id": row["teacher_id"],
            "student_id": row["student_id"],
        }
        token = secrets.token_urlsafe(32)
        SESSIONS[token] = user_info
        return jsonify({"token": token, "user": user_info})
    finally:
        cur.close()
        conn.close()


@app.post("/api/logout")
def logout():
    auth_header = request.headers.get("Authorization", "")
    if auth_header.startswith("Bearer "):
        token = auth_header.split(" ", 1)[1].strip()
        SESSIONS.pop(token, None)
    return jsonify({"logged_out": True})


@app.get("/api/me")
@require_auth()
def me(user):
    return jsonify({"user": user})


# ---------------------------------------------------------------------
# Admin Users CRUD
# ---------------------------------------------------------------------

@app.get("/api/users")
@require_auth("admin")
def list_users(user):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT u.account_id AS id,
                   u.username,
                   u.role,
                   u.status,
                   COALESCE(a.admin_name, t.teacher_name, s.student_name, u.username) AS name,
                   COALESCE(t.course_id, s.course_id, 0) AS course_id,
                   c.course_code
            FROM user_account u
            LEFT JOIN admin a   ON a.account_id = u.account_id
            LEFT JOIN teacher t ON t.account_id = u.account_id
            LEFT JOIN student s ON s.account_id = u.account_id
            LEFT JOIN course c  ON c.course_id  = COALESCE(t.course_id, s.course_id)
            ORDER BY u.account_id DESC
            """
        )
        return jsonify(cur.fetchall())
    finally:
        cur.close()
        conn.close()


@app.post("/api/users")
@require_auth("admin")
def create_user(user):
    data = request.get_json(silent=True) or {}
    name = (data.get("name") or "").strip()
    username = (data.get("username") or "").strip()
    password = data.get("password") or ""
    role = (data.get("role") or "").strip()
    status = (data.get("status") or "active").strip()
    course_id = data.get("course_id")

    if not name or not username or len(password) < 8:
        return jsonify({"error": "Name, username, and a password (8+ chars) are required"}), 400
    if role not in VALID_ROLES:
        return jsonify({"error": "Role must be admin, teacher, or student"}), 400
    if status not in VALID_ACCT_STATUSES:
        return jsonify({"error": "Status must be active or inactive"}), 400
    if role in {"teacher", "student"} and not course_id:
        return jsonify({"error": "Course is required for teacher and student accounts"}), 400

    pw_hash = sha512_crypt.hash(password)
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            INSERT INTO user_account (username, password_hash, role, status, must_change_pw)
            VALUES (%s, %s, %s, %s, 1)
            """,
            (username, pw_hash, role, status),
        )
        account_id = cur.lastrowid

        if role == "admin":
            cur.execute(
                "INSERT INTO admin (account_id, admin_name) VALUES (%s, %s)",
                (account_id, name),
            )
        elif role == "teacher":
            cur.execute(
                "INSERT INTO teacher (account_id, course_id, teacher_name) VALUES (%s, %s, %s)",
                (account_id, int(course_id), name),
            )
        else:
            student_number = f"STU-{account_id:05d}"
            cur.execute(
                """
                INSERT INTO student (account_id, course_id, student_number, student_name)
                VALUES (%s, %s, %s, %s)
                """,
                (account_id, int(course_id), student_number, name),
            )

        write_audit(cur, user["account_id"], "create", "user_account", account_id)
        conn.commit()
        return jsonify({
            "id": account_id,
            "name": name,
            "username": username,
            "role": role,
            "status": status,
            "course_id": 0 if role == "admin" else int(course_id),
        }), 201
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


@app.patch("/api/users/<int:account_id>/status")
@require_auth("admin")
def set_user_status(user, account_id):
    data = request.get_json(silent=True) or {}
    status = data.get("status")
    if status not in VALID_ACCT_STATUSES:
        return jsonify({"error": "status must be 'active' or 'inactive'"}), 400
    if account_id == user["account_id"] and status != "active":
        return jsonify({"error": "You cannot deactivate your own account"}), 400

    conn = get_db()
    cur = conn.cursor()
    try:
        cur.execute(
            "UPDATE user_account SET status = %s WHERE account_id = %s",
            (status, account_id),
        )
        if cur.rowcount == 0:
            return jsonify({"error": "User not found"}), 404
        write_audit(cur, user["account_id"], "update", "user_account", f"{account_id} {status}")
        conn.commit()
        return jsonify({"id": account_id, "status": status})
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


@app.delete("/api/users/<int:account_id>")
@require_auth("admin")
def delete_user(user, account_id):
    if account_id == user["account_id"]:
        return jsonify({"error": "You cannot delete your own account"}), 400

    conn = get_db()
    cur = conn.cursor()
    try:
        cur.execute("DELETE FROM admin WHERE account_id = %s", (account_id,))
        cur.execute("DELETE FROM teacher WHERE account_id = %s", (account_id,))
        cur.execute("DELETE FROM student WHERE account_id = %s", (account_id,))
        cur.execute("DELETE FROM user_account WHERE account_id = %s", (account_id,))
        if cur.rowcount == 0:
            conn.rollback()
            return jsonify({"error": "User not found"}), 404
        write_audit(cur, user["account_id"], "delete", "user_account", account_id)
        conn.commit()
        return jsonify({"deleted": True, "id": account_id})
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": f"Cannot delete user (referenced by existing records): {err}"}), 409
    finally:
        cur.close()
        conn.close()


# ---------------------------------------------------------------------
# Attendance & Reports
# ---------------------------------------------------------------------

@app.get("/api/attendance-summary")
@require_auth()
def attendance_summary(user):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        base_sql = """
            SELECT s.student_number, s.student_name, cs.section,
                   v.present, v.late, v.excused, v.absent, v.rate_pct
            FROM v_attendance_summary v
            JOIN student s         ON s.student_id   = v.student_id
            JOIN class_schedule cs ON cs.schedule_id = v.schedule_id
        """
        if user["role"] == "admin":
            cur.execute(base_sql + " ORDER BY cs.section, s.student_name")
        elif user["role"] == "teacher":
            cur.execute(
                base_sql + " WHERE cs.teacher_id = %s ORDER BY cs.section, s.student_name",
                (user["teacher_id"],),
            )
        else:
            cur.execute(
                base_sql + " WHERE v.student_id = %s ORDER BY cs.section",
                (user["student_id"],),
            )
        return jsonify(cur.fetchall())
    finally:
        cur.close()
        conn.close()


@app.post("/api/attendance")
@require_auth("admin", "teacher")
def record_attendance(user):
    data = request.get_json(silent=True) or {}
    enrollment_id = data.get("enrollment_id")
    session_id = data.get("session_id")
    time_in = data.get("time_in") or None
    status = data.get("status")
    remarks = data.get("remarks")

    if not enrollment_id or not session_id or status not in VALID_STATUSES:
        return jsonify({"error": "Valid enrollment_id, session_id, and status are required"}), 400

    if status == "Absent":
        time_in = None

    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT e.schedule_id, cs.teacher_id, ss.status AS session_status
            FROM enrollment e
            JOIN class_session ss  ON ss.session_id = %s
            JOIN class_schedule cs ON cs.schedule_id = e.schedule_id
            WHERE e.enrollment_id = %s AND ss.schedule_id = e.schedule_id
            """,
            (session_id, enrollment_id),
        )
        match = cur.fetchone()
        if not match:
            return jsonify({"error": "Enrollment and session do not belong to the same class"}), 400
        if user["role"] == "teacher" and match["teacher_id"] != user["teacher_id"]:
            return jsonify({"error": "You can only record attendance for your own classes"}), 403
        if user["role"] == "teacher" and match["session_status"] == "closed":
            return jsonify({"error": "Session is closed and locked for teachers"}), 409

        cur.execute(
            """
            INSERT INTO attendance (enrollment_id, session_id, time_in, status, remarks, recorded_by)
            VALUES (%s, %s, %s, %s, %s, %s)
            ON DUPLICATE KEY UPDATE
              time_in = VALUES(time_in),
              status = VALUES(status),
              remarks = VALUES(remarks),
              recorded_by = VALUES(recorded_by)
            """,
            (enrollment_id, session_id, time_in, status, remarks, user["account_id"]),
        )
        write_audit(cur, user["account_id"], "update", "attendance", f"{enrollment_id}:{session_id}")
        conn.commit()
        return jsonify({"saved": True}), 200
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


# ---------------------------------------------------------------------
# Sessions: Close & Emergency Headcount
# ---------------------------------------------------------------------

@app.post("/api/sessions/<int:session_id>/close")
@require_auth("admin", "teacher")
def close_session(user, session_id):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT ss.session_id, ss.schedule_id, cs.teacher_id
            FROM class_session ss
            JOIN class_schedule cs ON cs.schedule_id = ss.schedule_id
            WHERE ss.session_id = %s
            """,
            (session_id,),
        )
        ss = cur.fetchone()
        if not ss:
            return jsonify({"error": "Session not found"}), 404
        if user["role"] == "teacher" and ss["teacher_id"] != user["teacher_id"]:
            return jsonify({"error": "You can only close your own class sessions"}), 403

        cur.execute(
            """
            INSERT IGNORE INTO attendance (enrollment_id, session_id, status, remarks, recorded_by)
            SELECT e.enrollment_id, %s, 'Absent', 'No check-in', %s
            FROM enrollment e
            WHERE e.schedule_id = %s AND e.enrollment_status = 'enrolled'
            """,
            (session_id, user["account_id"], ss["schedule_id"]),
        )
        marked_absent = cur.rowcount
        cur.execute("UPDATE class_session SET status = 'closed' WHERE session_id = %s", (session_id,))
        write_audit(cur, user["account_id"], "update", "class_session", f"{session_id} closed")
        conn.commit()
        return jsonify({"closed": True, "students_marked_absent": marked_absent})
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


@app.post("/api/sessions/<int:session_id>/emergency-headcount")
@require_auth("admin", "teacher")
def emergency_headcount(user, session_id):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT ss.session_id, ss.schedule_id, cs.teacher_id
            FROM class_session ss
            JOIN class_schedule cs ON cs.schedule_id = ss.schedule_id
            WHERE ss.session_id = %s
            """,
            (session_id,),
        )
        ss = cur.fetchone()
        if not ss:
            return jsonify({"error": "Session not found"}), 404
        if user["role"] == "teacher" and ss["teacher_id"] != user["teacher_id"]:
            return jsonify({"error": "Forbidden"}), 403

        cur.execute(
            """
            INSERT IGNORE INTO attendance (enrollment_id, session_id, time_in, status, remarks, recorded_by)
            SELECT e.enrollment_id, %s, CURTIME(), 'Present', 'Emergency Evacuation Headcount Verified', %s
            FROM enrollment e
            WHERE e.schedule_id = %s AND e.enrollment_status = 'enrolled'
            """,
            (session_id, user["account_id"], ss["schedule_id"]),
        )
        accounted_for = cur.rowcount
        write_audit(cur, user["account_id"], "create", "attendance", f"emergency:{session_id}")
        conn.commit()
        return jsonify({"students_accounted_for": accounted_for})
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


# ---------------------------------------------------------------------
# Excuse / Dispute Requests
# ---------------------------------------------------------------------

@app.get("/api/excuses")
@require_auth()
def list_excuses(user):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        base_sql = """
            SELECT r.request_id, r.enrollment_id, r.session_id, r.request_type,
                   r.reason, r.attachment_path, r.status, r.decided_by, r.decided_at,
                   s.student_name, cs.section, ss.session_date
            FROM excuse_request r
            JOIN enrollment e      ON e.enrollment_id = r.enrollment_id
            JOIN student s         ON s.student_id    = e.student_id
            JOIN class_session ss  ON ss.session_id   = r.session_id
            JOIN class_schedule cs ON cs.schedule_id  = e.schedule_id
        """
        if user["role"] == "admin":
            cur.execute(base_sql + " ORDER BY r.created_at DESC")
        elif user["role"] == "teacher":
            cur.execute(
                base_sql + " WHERE cs.teacher_id = %s ORDER BY r.created_at DESC",
                (user["teacher_id"],),
            )
        else:
            cur.execute(
                base_sql + " WHERE e.student_id = %s ORDER BY r.created_at DESC",
                (user["student_id"],),
            )
        return jsonify(cur.fetchall())
    finally:
        cur.close()
        conn.close()


@app.post("/api/excuses")
@require_auth("student")
def submit_excuse(user):
    data = request.get_json(silent=True) or {}
    enrollment_id = data.get("enrollment_id")
    session_id = data.get("session_id")
    request_type = data.get("request_type", "excuse")
    reason = (data.get("reason") or "").strip()
    attachment_path = data.get("attachment_path")

    if not enrollment_id or not session_id or request_type not in VALID_REQUEST_TYPES or not reason:
        return jsonify({"error": "enrollment_id, session_id, valid request_type, and reason are required"}), 400

    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            "SELECT student_id FROM enrollment WHERE enrollment_id = %s",
            (enrollment_id,),
        )
        enr = cur.fetchone()
        if not enr or enr["student_id"] != user["student_id"]:
            return jsonify({"error": "You can only submit requests for your own enrollments"}), 403

        cur.execute(
            """
            INSERT INTO excuse_request (enrollment_id, session_id, request_type, reason, attachment_path, status)
            VALUES (%s, %s, %s, %s, %s, 'pending')
            """,
            (enrollment_id, session_id, request_type, reason, attachment_path),
        )
        req_id = cur.lastrowid
        write_audit(cur, user["account_id"], "create", "excuse_request", req_id)
        conn.commit()
        return jsonify({"request_id": req_id, "status": "pending"}), 201
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


@app.patch("/api/excuses/<int:request_id>")
@require_auth("admin", "teacher")
def decide_excuse(user, request_id):
    data = request.get_json(silent=True) or {}
    decision = data.get("status")
    if decision not in VALID_DECISIONS:
        return jsonify({"error": "status must be 'approved' or 'rejected'"}), 400

    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT r.request_id, r.enrollment_id, r.session_id, r.reason, r.status, cs.teacher_id
            FROM excuse_request r
            JOIN enrollment e      ON e.enrollment_id = r.enrollment_id
            JOIN class_schedule cs ON cs.schedule_id  = e.schedule_id
            WHERE r.request_id = %s
            """,
            (request_id,),
        )
        req = cur.fetchone()
        if not req:
            return jsonify({"error": "Request not found"}), 404
        if req["status"] != "pending":
            return jsonify({"error": "Request has already been decided"}), 409
        if user["role"] == "teacher" and req["teacher_id"] != user["teacher_id"]:
            return jsonify({"error": "You can only decide requests for your own classes"}), 403

        cur.execute(
            """
            UPDATE excuse_request
            SET status = %s, decided_by = %s, decided_at = NOW()
            WHERE request_id = %s
            """,
            (decision, user["account_id"], request_id),
        )
        if decision == "approved":
            cur.execute(
                """
                UPDATE attendance
                SET status = 'Excused', remarks = %s
                WHERE enrollment_id = %s AND session_id = %s
                """,
                (f"Excused: {req['reason']}", req["enrollment_id"], req["session_id"]),
            )
        write_audit(cur, user["account_id"], "decision", "excuse_request", f"{request_id} {decision}")
        conn.commit()
        return jsonify({"request_id": request_id, "status": decision})
    except mysql.connector.Error as err:
        conn.rollback()
        return jsonify({"error": str(err)}), 400
    finally:
        cur.close()
        conn.close()


# ---------------------------------------------------------------------
# Admin Audit Log
# ---------------------------------------------------------------------

@app.get("/api/audit-log")
@require_auth("admin")
def audit_log(user):
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    try:
        cur.execute(
            """
            SELECT l.log_id, u.username, l.action, l.table_name, l.record_id, l.logged_at
            FROM audit_log l
            JOIN user_account u ON u.account_id = l.account_id
            ORDER BY l.logged_at DESC
            LIMIT 100
            """
        )
        return jsonify(cur.fetchall())
    finally:
        cur.close()
        conn.close()


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000, debug=True)