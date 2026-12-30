# Go-Trailblazers — Check In, Trailblazers!

A student attendance system for the *Fundamentals of Database Systems* course (IT2R2 – Group 2, instructor Cyfred Odarve).
Teachers record attendance as Present, Late, Excused or Absent; admins manage everything; students view their own data and send
excuse or dispute requests. The website talks to a Node.js server, which talks to MySQL.

```
web/index.html  →  server/server.js (Express API)  →  MySQL schema go_trailblazers
 (browser)            sign-in, roles, course rules          tables, constraints, view
```

## What is in this repository

| Path | What it is |
|---|---|
| `server/server.js` | The backend: sign-in, role and course checks, all data endpoints |
| `server/seed-passwords.js` | Sets the demo passwords once (bcrypt) |
| `web/index.html` | The website (needs the server running) |
| `web/demo.html` | The same website with everything in memory: open it in a browser, no server or database needed |
| `database/01 … 06` | Schema, sample data, SELECT/JOIN/subquery practice, transactions, constraint tests |
| `SAMPLE-VALUES.xlsx` | Sample tables and the logical/physical design, generated from the same data |
| `design/` | Static 1440px design mockups |
| `docs/` | The proposal and `DATA_MODEL.md` |
| `package.json`, `.env.example`, `.gitignore` | Node setup (the real `.env` is never committed) |

## Set it up (about 10 minutes)

You need **MySQL 8.0.31+** and **Node.js 18+**.

1. **Create the database.** In MySQL Workbench (or the `mysql` command line) run, in order:
   `database/01_checkin_trailblazers_ddl.sql`, then `database/02_seed_data_and_inserts.sql`.
2. **Create a limited MySQL user for the app** (don't use `root`). Use your own password:
   ```sql
   CREATE USER 'gt_app'@'localhost' IDENTIFIED BY 'choose-a-strong-password';
   GRANT SELECT, INSERT, UPDATE, DELETE ON go_trailblazers.* TO 'gt_app'@'localhost';
   ```
3. **Install the server packages** in this folder: `npm install`
4. **Create `.env`:** copy `.env.example` to `.env` and fill in `DB_USER`, `DB_PASSWORD` and a long random `SESSION_SECRET`.
5. **Set the demo passwords:** `npm run seed:passwords`
6. **Start it:** `npm start`, then open **http://localhost:3000**

Demo accounts (after step 5):

| Role | Username | Password |
|---|---|---|
| Admin | `admin` | `admin123` |
| Teacher (Maria Santos, IT212) | `msantos` | `teacher123` |
| Student (Niel Flores) | `nflores` | `student123` |

Every other teacher uses `teacher123` and every other student uses `student123`. Usernames are in `SAMPLE-VALUES.xlsx` (sheet USER_ACCOUNT).
Change these before anyone else can reach the server.

## Rules the system enforces (all on the server)

- Three roles with different data. Only teachers (and admins) record attendance; students cannot check themselves in.
- Every teacher and student belongs to a course. A class only has a teacher and students from its own course (also enforced by MySQL foreign keys).
- Teachers only see and change their own classes; students only see their own classes and records.
- One attendance record per student per class meeting; Absent has no time in; closed sessions are locked for teachers.
- Passwords are bcrypt hashes. Admin-given passwords must be changed at first sign-in. Five wrong passwords lock the account.
- Sessions end after 15 minutes idle. Users are deactivated, never deleted. Every change is written to `audit_log`.

## What the server offers

| Endpoint | Who |
|---|---|
| `POST /api/login`, `POST /api/logout` | everyone |
| `GET /api/bootstrap` (the data the user may see) | signed in |
| `/api/users`, `/api/courses`, `/api/subjects`, `/api/schedules`, `/api/enroll`, `/api/holidays` (create, update, delete) | admin |
| `/api/sessions`, `/api/att` (create, update, delete) | admin, teacher (own classes) |
| `POST /api/attendance/bulk`, `/api/sessions/close`, `/api/sessions/generate` | admin, teacher (own classes) |
| `POST /api/import/users`, `/api/import/enroll` | admin |
| `POST /api/requests` | student |
| `PUT /api/requests/:id` | admin, teacher (own classes) |
| `PUT /api/me`, `/api/me/password`, `/api/me/photo`, `/api/me/settings` | signed in |

## Troubleshooting

- **"Access denied for user"** — the `.env` user or password is wrong, or step 2 wasn't run.
- **`ECONNREFUSED`** — MySQL isn't running, or `DB_HOST`/`DB_PORT` is wrong.
- **"Unknown database"** — run script `01` first.
- **Sign-in says incorrect password for a demo account** — run `npm run seed:passwords` (it needs script `02` loaded first).
- **Blank page or API errors in the browser** — open the site through `http://localhost:3000`, not by double-clicking `web/index.html`.

## Team

Alberca, Kent Moody · Flores, Niel · Garcia, Prince Godwin · Plantas, Varren Jay · Sabunod, Ryan Josh
