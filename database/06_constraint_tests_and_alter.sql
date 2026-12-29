-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================
USE checkin_trailblazers;
-- Constraint tests, ALTER practice and referential integrity.
-- Run the error tests ONE AT A TIME; each one is meant to FAIL with the error shown.

-- 1. ERROR TESTS (uncomment one at a time)
-- Duplicate unique email (1062):
--   INSERT INTO teacher (account_id, course_id, employee_number, teacher_name, email)
--   VALUES (2, 1, '2025099', 'Test', 'maria.santos@ustp.edu.ph');
-- NULL in a required field (1048):
--   INSERT INTO course (course_code, course_name) VALUES (NULL, 'No Code');
-- Invalid ENUM, status not allowed (1265 or 3819 depending on SQL mode):
--   INSERT INTO attendance (enrollment_id, session_id, status, recorded_by) VALUES (1, 1, 'Sleeping', 2);
-- Absent with a time in breaks the CHECK (3819):
--   UPDATE attendance SET time_in = '08:00:00' WHERE status = 'Absent' LIMIT 1;
-- Invalid FK, course does not exist (1452):
--   INSERT INTO student (account_id, course_id, student_number, student_name, year_level)
--   VALUES (22, 999, '2025999999', 'Ghost', 1);
-- Duplicate attendance, same student + session (1062):
--   INSERT INTO attendance (enrollment_id, session_id, status, recorded_by) VALUES (1, 1, 'Present', 2);
-- Duplicate enrollment (1062):
--   INSERT INTO enrollment (student_id, schedule_id, course_id, enrollment_date) VALUES (1, 1, 1, CURDATE());
-- A BSIT student cannot join a BSCS class (1452, composite foreign key):
--   INSERT INTO enrollment (student_id, schedule_id, course_id, enrollment_date) VALUES (1, 6, 1, CURDATE());
-- A BSIT teacher cannot be given a BSCS class (1452, composite foreign key):
--   INSERT INTO class_schedule (teacher_id, course_id, course_subject_id, term_id, section, meeting_days, start_time, end_time, room)
--   VALUES (1, 2, 6, 1, 'IT2R11', 'Mon', '08:00:00', '09:00:00', 'Room 1');

-- 2. ALTER TABLE (applied, then reverted)
ALTER TABLE teacher ADD COLUMN department VARCHAR(80) NULL;
ALTER TABLE teacher MODIFY COLUMN department VARCHAR(150) NULL;
ALTER TABLE teacher RENAME COLUMN department TO teacher_department;
ALTER TABLE attendance ADD CONSTRAINT chk_remarks_len
  CHECK (remarks IS NULL OR CHAR_LENGTH(remarks) <= 200);
ALTER TABLE attendance DROP CHECK chk_remarks_len;
ALTER TABLE teacher DROP COLUMN teacher_department;

-- 3. Referential integrity (both should FAIL)
-- DELETE FROM course WHERE course_id = 1;   -- error 1451: students, teachers and classes use it
-- DROP TABLE teacher;                       -- error 3730: other tables reference it

-- 4. Soft delete: users are deactivated, never deleted, so their attendance history is kept
UPDATE user_account SET status = 'inactive' WHERE username = 'cmorales';
UPDATE user_account SET status = 'active'   WHERE username = 'cmorales';

-- 5. RENAME, TRUNCATE, DROP practice table
CREATE TABLE ddl_practice (
  id INT AUTO_INCREMENT PRIMARY KEY,
  remarks VARCHAR(100)
);
INSERT INTO ddl_practice (remarks) VALUES ('First'), ('Second');
RENAME TABLE ddl_practice TO ddl_experiment;
TRUNCATE TABLE ddl_experiment;
SELECT COUNT(*) FROM ddl_experiment;
DROP TABLE ddl_experiment;

-- 6. Final verification: every foreign key in the database
SHOW TABLES;
SELECT table_name, column_name, referenced_table_name, referenced_column_name
FROM information_schema.key_column_usage
WHERE table_schema = 'checkin_trailblazers'
  AND referenced_table_name IS NOT NULL
ORDER BY table_name, constraint_name, ordinal_position;
