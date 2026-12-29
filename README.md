# Go-Trailblazers — Check In, Trailblazers!

A student attendance management system for the *Fundamentals of Database Systems* course
(IT2R2 – Group 2, instructor Cyfred Odarve). Teachers record attendance as Present, Late, Excused or
Absent; admins manage everything; students view their own data and send excuse requests.

## What is in this repository

| Path | What it is |
|---|---|
| `database/01_checkin_trailblazers_ddl.sql` | The schema: accounts and roles, courses, classes, enrollment, sessions, attendance, requests |
| `database/02_seed_data_and_inserts.sql` | Sample data (1 admin, 10 teachers, 11 students, 10 classes, 18 attendance records) |
| `database/03_select_operators_joins.sql` | SELECT, operators, aggregates and joins |
| `database/04_subqueries_sets_reports.sql` | Subqueries, set operators, report view, CTE + window function |
| `database/05_transactions_clinic_emergency.sql` | Transactions (excuse approval, close session, emergency headcount), role grants |
| `database/06_constraint_tests_and_alter.sql` | Constraint tests (meant to fail), ALTER practice, integrity checks |
| `web/index.html` | The working website prototype (open it in a browser) with the same sample data |
| `design/` | Static 1440px design mockups (login, dashboard, classes, settings) |
| `SAMPLE-VALUES.xlsx` | The sample tables and the logical/physical design, generated from the same data |
| `docs/` | The project proposal and `DATA_MODEL.md` (how the database and the website match) |

## Run the database

Needs MySQL 8.0.31 or newer. On a practice database, run the scripts in order:

```
SOURCE database/01_checkin_trailblazers_ddl.sql;
SOURCE database/02_seed_data_and_inserts.sql;
SOURCE database/03_select_operators_joins.sql;
SOURCE database/04_subqueries_sets_reports.sql;
SOURCE database/05_transactions_clinic_emergency.sql;
SOURCE database/06_constraint_tests_and_alter.sql;
```

## Try the website

Open `web/index.html`. Pick a role and sign in (demo accounts only, data resets on refresh):

| Role | Username | Password |
|---|---|---|
| Admin | `admin` | `admin123` |
| Teacher (Maria Santos, IT212) | `msantos` | `teacher123` |
| Student (Niel Flores) | `nflores` | `student123` |

Every other teacher uses `teacher123` and every other student uses `student123`
(usernames are in `SAMPLE-VALUES.xlsx`, sheet USER_ACCOUNT).

## Rules the system enforces

- Three roles with different screens. Only teachers (and admins) record attendance; students cannot check themselves in.
- Every teacher and student belongs to a course. A class only has a teacher and students from its own course.
- One attendance record per student per class meeting. Absent records have no time in.
- Users are deactivated, never deleted, so attendance history is kept.

## Team

Alberca, Kent Moody · Flores, Niel · Garcia, Prince Godwin · Plantas, Varren Jay · Sabunod, Ryan Josh
