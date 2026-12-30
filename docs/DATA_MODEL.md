# Data model: how the database and the website match

The database scripts, the spreadsheet and the website prototype all use one data model and one set of
sample data. This page lists the names that changed since the proposal and how the website maps to tables.

## Names that changed since the proposal

| Proposal | Now | Why |
|---|---|---|
| program | `course` | The website and the instructor's ERD both use "course" |
| class | `class_schedule` | It is a scheduled offering with days, time and room |
| `Student_ID` / `Teacher_ID` numbers (2025…) | `student_number` / `employee_number` | Surrogate integer keys are used for joins |
| `Class.Schedule` text ("MF 08:00-10:00 AM") | `meeting_days` (SET), `start_time`, `end_time` | Real time columns allow session generation and conflict checks |
| Statuses Present / Absent / Late | Present / Late / **Excused** / Absent | Approved excuses need a status of their own |
| (none) | `user_account`, `admin`, roles | Admins, teachers and students sign in separately |

## Business rules (proposal, updated)

1. Each student has a unique student number. (unchanged)
2. ~~A student belongs to only one class.~~ **A student may take several classes, but only classes of their own course.**
3. A teacher can handle one or more classes, all in the teacher's own course.
4. Each class is assigned to exactly one teacher.
5. One attendance record per student per class meeting. (`UNIQUE (enrollment_id, session_id)`)
6. Every attendance record belongs to a class session, which has a date.
7. Status can only be Present, Late, Excused or Absent. An Absent record has no time in.
8. **Only teachers and admins record or change attendance.** Students cannot check themselves in; they can send excuse or dispute requests, which a teacher decides.
9. Emergency headcount and the "At the Clinic" remark stay: see `database/05_transactions_clinic_emergency.sql`.

## Who can do what

| Area | Admin | Teacher | Student |
|---|---|---|---|
| Users, courses, subjects, schedules, calendar, enrollment | create, edit, deactivate | no access | no access |
| Class sessions | all classes | own classes | no access |
| Attendance | all records | own classes only | read own |
| Requests (excuse / dispute) | decide any | decide for own classes | send and view own |
| Reports and low-attendance alerts | all | own classes | own alert only |
| Audit log | read | no access | no access |
| Profile, photo, password, username | own | own | own |

## Website data to table mapping

| Website collection | Table(s) |
|---|---|
| `users` | `user_account` + `admin` / `teacher` / `student` |
| `courses` | `course` |
| `subjects` | `subject` (+ `course_subject`) |
| `schedules` | `class_schedule` (`day` = `meeting_days`, `time` = `start_time`–`end_time`) |
| `enroll` | `enrollment` |
| `sessions` | `class_session` |
| `att` | `attendance` |
| `excuses` | `excuse_request` |
| `holidays` | `holiday` |
| `audit` | `audit_log` |

## Where each rule is enforced

| Rule | Database | Website |
|---|---|---|
| Teacher and class in the same course | composite foreign key `fk_class_teacher` | check on save |
| Student and class in the same course | composite foreign keys `fk_enroll_student`, `fk_enroll_class` | check on save |
| No duplicate attendance or enrollment | `UNIQUE` keys | check on save |
| Overlapping times for a teacher or room | exact duplicates only | overlap check |
| Role permissions | grants in script 05 (optional) | menu and action checks |
| Late / absent time rules | `time_in` is stored | automatic status from time in |

Remember that checks in the website are for the demo. A real backend must repeat every one of them.

## Backend

`server/server.js` is the only code that talks to MySQL. It returns each user only the rows they may see
(`GET /api/bootstrap`) in the same shape the website used in its demo, so the website's screens didn't change.
Teacher and student ids in the API are `account_id` values; the server maps them to `teacher_id` / `student_id`.
The website keeps friendly checks for quick feedback, but the server repeats every rule and has the final say.
