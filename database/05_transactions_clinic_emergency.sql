-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================
USE checkin_trailblazers;
-- Every transaction below ends with ROLLBACK so the baseline sample data (and the website's
-- seed data) stay unchanged. Replace ROLLBACK with COMMIT only on a real system.

-- 1. A teacher approves a student's excuse request (website: Requests page)
START TRANSACTION;

UPDATE excuse_request
SET status = 'approved', decided_by = 4, decided_at = NOW()      -- account 4 = Ana Reyes, teacher of this class
WHERE request_id = 1 AND status = 'pending';

UPDATE attendance a
JOIN excuse_request r ON r.enrollment_id = a.enrollment_id AND r.session_id = a.session_id
SET a.status = 'Excused', a.remarks = CONCAT('Excused: ', r.reason)
WHERE r.request_id = 1;

INSERT INTO audit_log (account_id, action, table_name, record_id) VALUES (4, 'decision', 'excuse_request', '1 approved');

SELECT a.attendance_id, a.status, a.remarks FROM attendance a
JOIN excuse_request r ON r.enrollment_id = a.enrollment_id AND r.session_id = a.session_id
WHERE r.request_id = 1;
ROLLBACK;

-- 2. Close a session: everyone without a record becomes Absent, then the session locks
--    (website: "Close session" button on Take attendance)
START TRANSACTION;

SET @sid = (SELECT session_id FROM class_session WHERE schedule_id = 4 AND session_date = '2026-09-28');

INSERT IGNORE INTO attendance (enrollment_id, session_id, status, remarks, recorded_by)
SELECT e.enrollment_id, ss.session_id, 'Absent', 'No check-in', t.account_id
FROM class_session ss
JOIN class_schedule cs ON cs.schedule_id = ss.schedule_id
JOIN teacher t         ON t.teacher_id   = cs.teacher_id
JOIN enrollment e      ON e.schedule_id  = ss.schedule_id AND e.enrollment_status = 'enrolled'
WHERE ss.session_id = @sid;
SELECT ROW_COUNT() AS students_marked_absent;

UPDATE class_session SET status = 'closed' WHERE session_id = @sid;
ROLLBACK;

-- 3. Emergency headcount (proposal business rule): the teacher accounts for everyone present
START TRANSACTION;

INSERT IGNORE INTO attendance (enrollment_id, session_id, time_in, status, remarks, recorded_by)
SELECT e.enrollment_id, ss.session_id, CURTIME(), 'Present', 'Emergency Evacuation Headcount Verified', t.account_id
FROM class_session ss
JOIN class_schedule cs ON cs.schedule_id = ss.schedule_id
JOIN teacher t         ON t.teacher_id   = cs.teacher_id
JOIN enrollment e      ON e.schedule_id  = ss.schedule_id AND e.enrollment_status = 'enrolled'
WHERE ss.schedule_id = 4 AND ss.session_date = '2026-09-28';

SELECT ROW_COUNT() AS students_accounted_for;
ROLLBACK;

-- 4. Upsert: correct a record without creating a duplicate (unique key = enrollment + session)
START TRANSACTION;

INSERT INTO attendance (enrollment_id, session_id, time_in, status, remarks, recorded_by)
VALUES (
  (SELECT e.enrollment_id FROM enrollment e JOIN student s ON s.student_id = e.student_id
     WHERE s.student_number = '2025305121' AND e.schedule_id = 1),
  (SELECT session_id FROM class_session WHERE schedule_id = 1 AND session_date = '2026-09-28'),
  '08:25:00', 'Late', 'Corrected time in', 2)
ON DUPLICATE KEY UPDATE status = VALUES(status), time_in = VALUES(time_in), remarks = VALUES(remarks);
ROLLBACK;

-- 5. Role-based authorization (proposal rule: only the teacher or an authorized user records attendance).
--    The website enforces roles in the app; these grants add the same limits inside MySQL.
--    Replace CHANGE_ME with a strong password and never commit real passwords.
-- CREATE USER IF NOT EXISTS 'app_admin'@'%'   IDENTIFIED BY 'CHANGE_ME';
-- CREATE USER IF NOT EXISTS 'app_teacher'@'%' IDENTIFIED BY 'CHANGE_ME';
-- CREATE USER IF NOT EXISTS 'app_student'@'%' IDENTIFIED BY 'CHANGE_ME';
-- GRANT ALL PRIVILEGES ON checkin_trailblazers.* TO 'app_admin'@'%';
-- GRANT SELECT ON checkin_trailblazers.* TO 'app_teacher'@'%';
-- GRANT INSERT, UPDATE ON checkin_trailblazers.attendance TO 'app_teacher'@'%';
-- GRANT INSERT, UPDATE ON checkin_trailblazers.class_session TO 'app_teacher'@'%';
-- GRANT UPDATE ON checkin_trailblazers.excuse_request TO 'app_teacher'@'%';
-- GRANT SELECT ON checkin_trailblazers.v_attendance_summary TO 'app_student'@'%';
-- GRANT INSERT ON checkin_trailblazers.excuse_request TO 'app_student'@'%';   -- students may only send requests
-- FLUSH PRIVILEGES;
