-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================
USE checkin_trailblazers;

-- 1. EXISTS subquery (students who were sent 'At the Clinic')
SELECT s.student_id, s.student_name
FROM student s
WHERE EXISTS (
  SELECT 1
  FROM enrollment e
  JOIN attendance a ON e.enrollment_id = a.enrollment_id
  WHERE e.student_id = s.student_id
    AND a.remarks = 'At the Clinic'
);

-- 2. Correlated subquery (classes each student is enrolled in)
SELECT
  s.student_number,
  s.student_name,
  (SELECT COUNT(*) FROM enrollment e WHERE e.student_id = s.student_id) AS enrolled_classes
FROM student s;

-- 3. CASE expression (standing of each attendance record)
SELECT
  s.student_name,
  ss.session_date,
  a.status,
  CASE
    WHEN a.status = 'Present' THEN 'On Time'
    WHEN a.status = 'Late'    THEN 'Tardy - Monitor'
    WHEN a.status = 'Excused' THEN 'Excused'
    WHEN a.status = 'Absent' AND a.remarks = 'At the Clinic' THEN 'Pending excuse - Medical'
    ELSE 'Unexcused Absence'
  END AS standing_label
FROM attendance a
JOIN enrollment e     ON a.enrollment_id = e.enrollment_id
JOIN student s        ON e.student_id    = s.student_id
JOIN class_session ss ON a.session_id    = ss.session_id;

-- 4. Set operators: UNION, INTERSECT, EXCEPT (INTERSECT/EXCEPT need MySQL 8.0.31+)
SELECT employee_number AS id_number, teacher_name AS full_name, 'Teacher' AS role FROM teacher
UNION
SELECT student_number AS id_number, student_name AS full_name, 'Student' AS role FROM student;

SELECT student_id FROM enrollment
INTERSECT
SELECT e.student_id FROM enrollment e JOIN attendance a ON e.enrollment_id = a.enrollment_id;

SELECT student_id FROM enrollment
EXCEPT
SELECT e.student_id FROM enrollment e JOIN attendance a ON e.enrollment_id = a.enrollment_id;

-- 5. Report view and low-attendance alert (the website shows the same list on the dashboards)
SELECT s.student_number, s.student_name, cs.section, v.present, v.late, v.excused, v.absent, v.rate_pct
FROM v_attendance_summary v
JOIN student s        ON s.student_id   = v.student_id
JOIN class_schedule cs ON cs.schedule_id = v.schedule_id
WHERE v.rate_pct < 75
ORDER BY v.rate_pct;

-- 6. Business report: CTE + RANK() window function (top attendance)
WITH student_attendance_summary AS (
  SELECT
    s.student_id,
    s.student_name,
    COALESCE(SUM(v.present), 0) AS total_present,
    COALESCE(SUM(v.late), 0)    AS total_late,
    COALESCE(SUM(v.excused), 0) AS total_excused,
    COALESCE(SUM(v.absent), 0)  AS total_absent
  FROM student s
  LEFT JOIN v_attendance_summary v ON v.student_id = s.student_id
  GROUP BY s.student_id, s.student_name
)
SELECT
  student_id, student_name, total_present, total_late, total_excused, total_absent,
  RANK() OVER (ORDER BY total_absent ASC, total_present DESC, total_late ASC) AS attendance_rank
FROM student_attendance_summary
ORDER BY attendance_rank, student_name;

-- 7. Requests waiting for a teacher's decision
SELECT r.request_id, s.student_name, ss.session_date, r.request_type, r.reason, r.status
FROM excuse_request r
JOIN enrollment e     ON e.enrollment_id = r.enrollment_id
JOIN student s        ON s.student_id    = e.student_id
JOIN class_session ss ON ss.session_id   = r.session_id
WHERE r.status = 'pending';
