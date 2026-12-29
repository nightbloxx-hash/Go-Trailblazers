-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================
USE checkin_trailblazers;

-- 1. Aliases, DISTINCT, ORDER BY, LIMIT & OFFSET
SELECT student_number AS `Student ID`, student_name AS `Full Name`, year_level AS `Year`
FROM student
ORDER BY student_name ASC
LIMIT 5 OFFSET 0;

SELECT DISTINCT status FROM attendance ORDER BY status;

-- 2. Comparison operators (=, <>, >, <, >=, <=)
SELECT a.attendance_id, a.enrollment_id, ss.session_date, a.status, a.time_in
FROM attendance a
JOIN class_session ss ON ss.session_id = a.session_id
WHERE a.status <> 'Present'
  AND ss.session_date >= '2026-09-28';

SELECT attendance_id, enrollment_id, session_id, time_in
FROM attendance
WHERE time_in > '08:10:00';

-- 3. Logical operators (AND, OR, NOT, XOR)
SELECT attendance_id, enrollment_id, status, remarks
FROM attendance
WHERE (status = 'Absent' OR status = 'Late')
  AND NOT (remarks IS NULL);

SELECT attendance_id, enrollment_id, status, remarks
FROM attendance
WHERE (status = 'Absent') XOR (remarks IS NOT NULL);

-- 4. Special operators (BETWEEN, IN, LIKE, REGEXP, IS NULL, <=>)
SELECT a.attendance_id, a.enrollment_id, ss.session_date, a.status
FROM attendance a
JOIN class_session ss ON ss.session_id = a.session_id
WHERE ss.session_date BETWEEN '2026-09-28' AND '2026-10-01';

SELECT student_id, student_number, student_name, year_level
FROM student
WHERE student_number IN ('2025305121', '2025304619', '2025300867', '2025301932', '2025301815');

SELECT teacher_id, teacher_name, email
FROM teacher
WHERE teacher_name LIKE '%Garcia%' OR email REGEXP '^[a-c]';

SELECT student_id, student_name, contact_number
FROM student
WHERE contact_number <=> NULL;

-- 5. Aggregates, arithmetic, GROUP BY & HAVING (student attendance summary)
--    Excused is left out of the rate, as in the Reports page of the website.
SELECT
  s.student_number,
  s.student_name,
  COUNT(a.attendance_id)    AS total_records,
  SUM(a.status = 'Present') AS present_days,
  SUM(a.status = 'Late')    AS late_days,
  SUM(a.status = 'Excused') AS excused_days,
  SUM(a.status = 'Absent')  AS absent_days,
  ROUND(100 * SUM(a.status IN ('Present','Late')) / NULLIF(SUM(a.status <> 'Excused'), 0), 2) AS attendance_pct
FROM student s
JOIN enrollment e ON e.student_id = s.student_id
JOIN attendance a ON a.enrollment_id = e.enrollment_id
GROUP BY s.student_id, s.student_number, s.student_name
HAVING COUNT(a.attendance_id) >= 1
ORDER BY attendance_pct DESC, s.student_name ASC;

-- 6. INNER JOIN (master attendance sheet, as on the teacher's Records page)
SELECT
  ss.session_date,
  sub.subject_code,
  cs.section,
  c.course_code,
  t.teacher_name,
  s.student_number,
  s.student_name,
  a.status,
  IFNULL(a.time_in, 'N/A')    AS arrival_time,
  COALESCE(a.remarks, 'None') AS remarks
FROM attendance a
INNER JOIN enrollment e       ON a.enrollment_id    = e.enrollment_id
INNER JOIN student s          ON e.student_id       = s.student_id
INNER JOIN class_session ss   ON a.session_id       = ss.session_id
INNER JOIN class_schedule cs  ON ss.schedule_id     = cs.schedule_id
INNER JOIN course c           ON cs.course_id       = c.course_id
INNER JOIN course_subject csu ON cs.course_subject_id = csu.course_subject_id
INNER JOIN subject sub        ON csu.subject_id     = sub.subject_id
INNER JOIN teacher t          ON cs.teacher_id      = t.teacher_id
ORDER BY ss.session_date DESC, s.student_name ASC;

-- 7. LEFT JOIN (students with no attendance records yet)
SELECT s.student_number, s.student_name, e.enrollment_id, a.attendance_id
FROM student s
LEFT JOIN enrollment e ON s.student_id = e.student_id
LEFT JOIN attendance a ON e.enrollment_id = a.enrollment_id
WHERE a.attendance_id IS NULL;

-- 8. RIGHT JOIN (all teachers, including any without a class) and classes with no students
SELECT t.teacher_id, t.teacher_name, cs.schedule_id, cs.section
FROM class_schedule cs
RIGHT JOIN teacher t ON cs.teacher_id = t.teacher_id;

SELECT cs.schedule_id, cs.section, COUNT(e.enrollment_id) AS students
FROM class_schedule cs
LEFT JOIN enrollment e ON e.schedule_id = cs.schedule_id
GROUP BY cs.schedule_id, cs.section
HAVING COUNT(e.enrollment_id) = 0;

-- 9. FULL OUTER JOIN simulation (MySQL UNION ALL pattern)
SELECT s.student_name, e.schedule_id
FROM student s
LEFT JOIN enrollment e ON s.student_id = e.student_id
UNION ALL
SELECT s.student_name, e.schedule_id
FROM student s
RIGHT JOIN enrollment e ON s.student_id = e.student_id
WHERE s.student_id IS NULL;

-- 10. SELF JOIN (pair classmates enrolled in the same class)
SELECT
  e1.schedule_id,
  s1.student_name AS student_1,
  s2.student_name AS student_2
FROM enrollment e1
JOIN enrollment e2 ON e1.schedule_id = e2.schedule_id AND e1.student_id < e2.student_id
JOIN student s1 ON e1.student_id = s1.student_id
JOIN student s2 ON e2.student_id = s2.student_id
ORDER BY e1.schedule_id;

-- 11. Course separation checks (every one of these must return NO rows)
SELECT cs.schedule_id AS teacher_in_other_course
FROM class_schedule cs
JOIN teacher t ON t.teacher_id = cs.teacher_id
WHERE t.course_id <> cs.course_id;

SELECT e.enrollment_id AS student_in_other_course
FROM enrollment e
JOIN student s ON s.student_id = e.student_id
JOIN class_schedule cs ON cs.schedule_id = e.schedule_id
WHERE s.course_id <> cs.course_id;
