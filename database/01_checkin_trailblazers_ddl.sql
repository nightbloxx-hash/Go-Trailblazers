-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================

-- 1. Database ---------------------------------------------------------
SELECT VERSION();

CREATE DATABASE IF NOT EXISTS checkin_trailblazers
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE checkin_trailblazers;
SELECT DATABASE();

-- 2. Tables (dependency order) ----------------------------------------
-- Accounts and roles first, then people, then classes, enrollment and attendance.

CREATE TABLE user_account (
  account_id           INT NOT NULL AUTO_INCREMENT,
  username             VARCHAR(50)  NOT NULL,
  password_hash        VARCHAR(255) NOT NULL,                       -- hashed, never plain text
  role                 ENUM('admin','teacher','student') NOT NULL,  -- decides which screens a user sees
  status               ENUM('active','inactive') NOT NULL DEFAULT 'active',  -- deactivate instead of deleting
  must_change_password TINYINT(1) NOT NULL DEFAULT 1,               -- 1 until the user replaces the admin-given password
  password_changed_at  TIMESTAMP NULL,
  photo_path           VARCHAR(255) NULL,                           -- profile picture file path
  photo_consent_at     TIMESTAMP NULL,                              -- when the user agreed to show the photo
  last_login_at        TIMESTAMP NULL,
  failed_logins        TINYINT UNSIGNED NOT NULL DEFAULT 0,         -- account locks after repeated failures
  locked_until         TIMESTAMP NULL,
  PRIMARY KEY (account_id),
  UNIQUE KEY uq_username (username),
  CONSTRAINT chk_username CHECK (CHAR_LENGTH(TRIM(username)) >= 3)
) ENGINE=InnoDB;

CREATE TABLE admin (
  admin_id   INT NOT NULL AUTO_INCREMENT,
  account_id INT NOT NULL,
  admin_name VARCHAR(120) NOT NULL,
  PRIMARY KEY (admin_id),
  UNIQUE KEY uq_admin_account (account_id),
  CONSTRAINT fk_admin_account FOREIGN KEY (account_id)
    REFERENCES user_account(account_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE course (                                               -- called "program" in the proposal
  course_id   INT NOT NULL AUTO_INCREMENT,
  course_code VARCHAR(20)  NOT NULL,
  course_name VARCHAR(120) NOT NULL,
  PRIMARY KEY (course_id),
  UNIQUE KEY uq_course_code (course_code),
  CONSTRAINT chk_course_code CHECK (CHAR_LENGTH(TRIM(course_code)) > 0),
  CONSTRAINT chk_course_name CHECK (CHAR_LENGTH(TRIM(course_name)) > 0)
) ENGINE=InnoDB;

CREATE TABLE subject (
  subject_id    INT NOT NULL AUTO_INCREMENT,
  subject_code  VARCHAR(20)  NOT NULL,
  subject_title VARCHAR(120) NOT NULL,
  subject_type  ENUM('Lecture','Laboratory') NOT NULL,
  units         TINYINT NOT NULL DEFAULT 3,
  PRIMARY KEY (subject_id),
  UNIQUE KEY uq_subject_code (subject_code),
  CONSTRAINT chk_subject_title CHECK (CHAR_LENGTH(TRIM(subject_title)) > 0)
) ENGINE=InnoDB;

CREATE TABLE teacher (
  teacher_id      INT NOT NULL AUTO_INCREMENT,
  account_id      INT NOT NULL,
  course_id       INT NOT NULL,                                     -- the teacher's course (program)
  employee_number VARCHAR(30)  NOT NULL,                            -- e.g. 2025001 (the proposal's Teacher_ID)
  teacher_name    VARCHAR(120) NOT NULL,
  contact_number  VARCHAR(15)  DEFAULT NULL,
  email           VARCHAR(150) NOT NULL,
  PRIMARY KEY (teacher_id),
  UNIQUE KEY uq_teacher_account (account_id),
  UNIQUE KEY uq_teacher_employee (employee_number),
  UNIQUE KEY uq_teacher_email (email),
  UNIQUE KEY uq_teacher_course (teacher_id, course_id),             -- target of the composite keys below
  CONSTRAINT chk_teacher_name CHECK (CHAR_LENGTH(TRIM(teacher_name)) > 0),
  CONSTRAINT fk_teacher_account FOREIGN KEY (account_id)
    REFERENCES user_account(account_id) ON DELETE CASCADE,
  CONSTRAINT fk_teacher_course FOREIGN KEY (course_id)
    REFERENCES course(course_id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE student (
  student_id     INT NOT NULL AUTO_INCREMENT,
  account_id     INT NOT NULL,
  course_id      INT NOT NULL,                                      -- the student's course (program)
  student_number VARCHAR(30)  NOT NULL,                             -- e.g. 2025304619 (the proposal's Student_ID)
  student_name   VARCHAR(120) NOT NULL,
  year_level     TINYINT      NOT NULL,
  contact_number VARCHAR(15)  DEFAULT NULL,
  PRIMARY KEY (student_id),
  UNIQUE KEY uq_student_account (account_id),
  UNIQUE KEY uq_student_number (student_number),
  UNIQUE KEY uq_student_course (student_id, course_id),
  CONSTRAINT chk_student_name  CHECK (CHAR_LENGTH(TRIM(student_name)) > 0),
  CONSTRAINT chk_student_level CHECK (year_level BETWEEN 1 AND 6),
  CONSTRAINT fk_student_account FOREIGN KEY (account_id)
    REFERENCES user_account(account_id) ON DELETE CASCADE,
  CONSTRAINT fk_student_course FOREIGN KEY (course_id)
    REFERENCES course(course_id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE course_subject (                                       -- which subjects a course offers
  course_subject_id INT NOT NULL AUTO_INCREMENT,
  course_id  INT NOT NULL,
  subject_id INT NOT NULL,
  PRIMARY KEY (course_subject_id),
  UNIQUE KEY uq_course_subject (course_id, subject_id),
  UNIQUE KEY uq_course_subject_course (course_subject_id, course_id),
  CONSTRAINT fk_cs_course  FOREIGN KEY (course_id)  REFERENCES course(course_id),
  CONSTRAINT fk_cs_subject FOREIGN KEY (subject_id) REFERENCES subject(subject_id)
) ENGINE=InnoDB;

CREATE TABLE academic_term (
  term_id       INT NOT NULL AUTO_INCREMENT,
  semester      VARCHAR(20) NOT NULL,
  academic_year VARCHAR(9)  NOT NULL,
  is_current    TINYINT(1)  NOT NULL DEFAULT 0,
  PRIMARY KEY (term_id),
  UNIQUE KEY uq_term (academic_year, semester)
) ENGINE=InnoDB;

CREATE TABLE holiday (                                              -- skipped when sessions are generated
  holiday_id   INT NOT NULL AUTO_INCREMENT,
  holiday_date DATE NOT NULL,
  name         VARCHAR(100) NOT NULL,
  PRIMARY KEY (holiday_id),
  UNIQUE KEY uq_holiday_date (holiday_date)
) ENGINE=InnoDB;

CREATE TABLE class_schedule (                                       -- called "class" in the proposal
  schedule_id       INT NOT NULL AUTO_INCREMENT,
  teacher_id        INT NOT NULL,
  course_id         INT NOT NULL,                                   -- the course this class belongs to
  course_subject_id INT NOT NULL,
  term_id           INT NOT NULL,
  section           VARCHAR(20) NOT NULL,
  meeting_days      SET('Mon','Tue','Wed','Thu','Fri','Sat') NOT NULL,   -- MF = 'Mon,Fri'
  start_time        TIME NOT NULL,
  end_time          TIME NOT NULL,
  room              VARCHAR(50) DEFAULT NULL,
  PRIMARY KEY (schedule_id),
  UNIQUE KEY uq_schedule_course (schedule_id, course_id),
  UNIQUE KEY uq_class_offering (course_subject_id, term_id, section),
  UNIQUE KEY uq_teacher_slot (teacher_id, term_id, meeting_days, start_time),  -- exact double-booking; overlaps are checked in the app
  UNIQUE KEY uq_room_slot (room, term_id, meeting_days, start_time),
  CONSTRAINT chk_class_section CHECK (CHAR_LENGTH(TRIM(section)) > 0),
  CONSTRAINT chk_class_times   CHECK (end_time > start_time),
  CONSTRAINT fk_class_teacher FOREIGN KEY (teacher_id, course_id)           -- teacher must be in the same course
    REFERENCES teacher(teacher_id, course_id),
  CONSTRAINT fk_class_subject FOREIGN KEY (course_subject_id, course_id)    -- subject must belong to that course
    REFERENCES course_subject(course_subject_id, course_id),
  CONSTRAINT fk_class_term FOREIGN KEY (term_id)
    REFERENCES academic_term(term_id)
) ENGINE=InnoDB;

CREATE TABLE enrollment (
  enrollment_id     INT NOT NULL AUTO_INCREMENT,
  student_id        INT NOT NULL,
  schedule_id       INT NOT NULL,
  course_id         INT NOT NULL,                                   -- must match BOTH the student and the class
  enrollment_date   DATE NOT NULL,
  enrollment_status ENUM('enrolled','dropped') NOT NULL DEFAULT 'enrolled',
  PRIMARY KEY (enrollment_id),
  UNIQUE KEY uq_enrollment (student_id, schedule_id),
  CONSTRAINT fk_enroll_student FOREIGN KEY (student_id, course_id)
    REFERENCES student(student_id, course_id),
  CONSTRAINT fk_enroll_class FOREIGN KEY (schedule_id, course_id)
    REFERENCES class_schedule(schedule_id, course_id)
) ENGINE=InnoDB;

CREATE TABLE class_session (                                        -- one row per real class meeting
  session_id   INT NOT NULL AUTO_INCREMENT,
  schedule_id  INT NOT NULL,
  session_date DATE NOT NULL,
  status       ENUM('open','closed','cancelled') NOT NULL DEFAULT 'open',  -- closed locks attendance for teachers
  PRIMARY KEY (session_id),
  UNIQUE KEY uq_session (schedule_id, session_date),
  CONSTRAINT fk_session_class FOREIGN KEY (schedule_id)
    REFERENCES class_schedule(schedule_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE attendance (                                           -- recorded by teachers, corrected by admins; students cannot write
  attendance_id INT NOT NULL AUTO_INCREMENT,
  enrollment_id INT NOT NULL,
  session_id    INT NOT NULL,
  time_in       TIME DEFAULT NULL,                                  -- entered by the teacher; compared with the late/absent rules
  status        ENUM('Present','Late','Excused','Absent') NOT NULL,
  remarks       VARCHAR(255) DEFAULT NULL,
  recorded_by   INT NOT NULL,                                       -- teacher/admin account that saved it
  PRIMARY KEY (attendance_id),
  UNIQUE KEY uq_attendance_day (enrollment_id, session_id),         -- one record per student per class meeting
  CONSTRAINT chk_absent_no_time CHECK (status <> 'Absent' OR time_in IS NULL),
  CONSTRAINT fk_att_enrollment FOREIGN KEY (enrollment_id)
    REFERENCES enrollment(enrollment_id) ON DELETE CASCADE,
  CONSTRAINT fk_att_session FOREIGN KEY (session_id)
    REFERENCES class_session(session_id) ON DELETE CASCADE,
  CONSTRAINT fk_att_recorder FOREIGN KEY (recorded_by)
    REFERENCES user_account(account_id)
) ENGINE=InnoDB;

CREATE TABLE excuse_request (                                       -- a student asks; the teacher or admin decides
  request_id      INT NOT NULL AUTO_INCREMENT,
  enrollment_id   INT NOT NULL,
  session_id      INT NOT NULL,
  request_type    ENUM('excuse','dispute') NOT NULL,
  reason          VARCHAR(500) NOT NULL,
  attachment_path VARCHAR(255) NULL,                                -- e.g. medical certificate photo
  status          ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  decided_by      INT NULL,
  decided_at      TIMESTAMP NULL,
  created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (request_id),
  UNIQUE KEY uq_request (enrollment_id, session_id, request_type),
  CONSTRAINT fk_req_enrollment FOREIGN KEY (enrollment_id)
    REFERENCES enrollment(enrollment_id) ON DELETE CASCADE,
  CONSTRAINT fk_req_session FOREIGN KEY (session_id)
    REFERENCES class_session(session_id) ON DELETE CASCADE,
  CONSTRAINT fk_req_decider FOREIGN KEY (decided_by)
    REFERENCES user_account(account_id)
) ENGINE=InnoDB;

CREATE TABLE audit_log (                                            -- who changed what (shown on the admin Audit Log page)
  log_id     INT NOT NULL AUTO_INCREMENT,
  account_id INT NOT NULL,
  action     ENUM('create','update','delete','login','password_change','username_change','import','decision') NOT NULL,
  table_name VARCHAR(50) NOT NULL,
  record_id  VARCHAR(50) NOT NULL,
  logged_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (log_id),
  CONSTRAINT fk_audit_account FOREIGN KEY (account_id) REFERENCES user_account(account_id)
) ENGINE=InnoDB;

CREATE TABLE password_reset (                                       -- self-service "forgot password"
  reset_id   INT NOT NULL AUTO_INCREMENT,
  account_id INT NOT NULL,
  token_hash CHAR(64) NOT NULL,                                     -- store only a hash of the emailed token
  expires_at TIMESTAMP NOT NULL,
  used_at    TIMESTAMP NULL,
  PRIMARY KEY (reset_id),
  UNIQUE KEY uq_reset_token (token_hash),
  CONSTRAINT fk_reset_account FOREIGN KEY (account_id)
    REFERENCES user_account(account_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE user_setting (                                         -- Settings screen: late_after_minutes (15), absent_after_minutes (30), notifications
  account_id    INT NOT NULL,
  setting_key   VARCHAR(50)  NOT NULL,
  setting_value VARCHAR(100) NOT NULL,
  PRIMARY KEY (account_id, setting_key),
  CONSTRAINT fk_setting_account FOREIGN KEY (account_id)
    REFERENCES user_account(account_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 3. Report view: powers the Reports page and the low-attendance alert (rate_pct < 75).
--    Excused is not counted against the student.
CREATE VIEW v_attendance_summary AS
SELECT e.student_id, e.schedule_id,
       SUM(a.status = 'Present') AS present,
       SUM(a.status = 'Late')    AS late,
       SUM(a.status = 'Excused') AS excused,
       SUM(a.status = 'Absent')  AS absent,
       ROUND(100 * SUM(a.status IN ('Present','Late')) / NULLIF(SUM(a.status <> 'Excused'), 0)) AS rate_pct
FROM enrollment e
LEFT JOIN attendance a ON a.enrollment_id = e.enrollment_id
GROUP BY e.student_id, e.schedule_id;

SHOW TABLES;
