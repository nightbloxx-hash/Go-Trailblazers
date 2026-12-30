-- =====================================================================
-- Check In, Trailblazers!  |  MySQL 8.0.31+ script
-- One data model for the whole project: the website in web/ uses these
-- same tables, roles and sample data. ("program" in the proposal = "course".)
-- Run on a disposable training database, never on production.
-- Run order: 01 DDL -> 02 seed -> 03, 04, 05 queries -> 06 tests (meant to fail).
-- =====================================================================
USE go_trailblazers;

-- Sample data. Passwords are placeholders ('!...'): run  npm run seed:passwords  once after this script to set the
-- demo passwords (admin123 / teacher123 / student123) as real bcrypt hashes.
-- Every teacher and student has a course; classes only link people of the same course.

-- 1. Courses (programs)
INSERT INTO course (course_id, course_code, course_name) VALUES
(1, 'BSIT', 'Bachelor of Science in Information Technology'),
(2, 'BSCS', 'Bachelor of Science in Computer Science'),
(3, 'BSIS', 'Bachelor of Science in Information Systems'),
(4, 'BSCE', 'Bachelor of Science in Civil Engineering'),
(5, 'BSEE', 'Bachelor of Science in Electrical Engineering'),
(6, 'BSME', 'Bachelor of Science in Mechanical Engineering'),
(7, 'BSTCM', 'Bachelor of Science in Technology Communication Management'),
(8, 'BSDS', 'Bachelor of Science in Data Science'),
(9, 'BSESM', 'Bachelor of Science in Environmental Science and Management'),
(10, 'BTLED', 'Bachelor of Technology and Livelihood Education');

-- 2. Academic terms
INSERT INTO academic_term (term_id, semester, academic_year, is_current) VALUES
(1, '1st Semester', '2026-2027', 1),
(2, '2nd Semester', '2026-2027', 0),
(3, 'Midyear', '2026-2027', 0),
(4, '1st Semester', '2025-2026', 0),
(5, '2nd Semester', '2025-2026', 0);

-- 3. Subjects
INSERT INTO subject (subject_id, subject_code, subject_title, subject_type, units) VALUES
(1, 'IT212', 'Database Systems', 'Lecture', 3),
(2, 'IT213', 'Platform Technologies', 'Lecture', 3),
(3, 'IT214', 'Human-Computer Interaction', 'Lecture', 3),
(4, 'IT221', 'Web Systems and Technologies', 'Lecture', 3),
(5, 'IT222', 'Networking 1', 'Laboratory', 3),
(6, 'IT223', 'Object-Oriented Programming', 'Laboratory', 3),
(7, 'IT215', 'Accounting Principles', 'Lecture', 3),
(8, 'ES201', 'Environmental Science', 'Lecture', 3),
(9, 'IM201', 'Information Management', 'Lecture', 3),
(10, 'GE108', 'Ethics', 'Lecture', 3);

-- 4. Accounts (1 admin, 10 teachers, 11 students)
INSERT INTO user_account (account_id, username, password_hash, role, status, must_change_password) VALUES
(1, 'admin', '!run-npm-run-seed-passwords', 'admin', 'active', 0),
(2, 'msantos', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(3, 'jdelacruz', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(4, 'areyes', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(5, 'mvillanueva', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(6, 'lgarcia', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(7, 'cmendoza', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(8, 'gramos', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(9, 'plim', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(10, 'nsandoval', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(11, 'ktan', '!run-npm-run-seed-passwords', 'teacher', 'active', 0),
(12, 'nflores', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(13, 'kalberca', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(14, 'pgarcia', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(15, 'vplantas', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(16, 'rsabunod', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(17, 'dpadilla', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(18, 'jgarcia', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(19, 'dramos', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(20, 'ganderson', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(21, 'arichards', '!run-npm-run-seed-passwords', 'student', 'active', 0),
(22, 'cmorales', '!run-npm-run-seed-passwords', 'student', 'active', 0);

-- 5. Admin
INSERT INTO admin (admin_id, account_id, admin_name) VALUES
(1, 1, 'Admin User');

-- 6. Teachers (each belongs to one course)
INSERT INTO teacher (teacher_id, account_id, course_id, employee_number, teacher_name, contact_number, email) VALUES
(1, 2, 1, '2025001', 'Maria Santos', '9171819201', 'maria.santos@ustp.edu.ph'),
(2, 3, 1, '2025002', 'Juan Dela Cruz', '9181920212', 'juan.delacruz@ustp.edu.ph'),
(3, 4, 1, '2025003', 'Ana Reyes', '9192021223', 'ana.reyes@ustp.edu.ph'),
(4, 5, 1, '2025004', 'Mark Villanueva', '9202122234', 'mark.villanueva@ustp.edu.ph'),
(5, 6, 1, '2025005', 'Liza Garcia', '9212223245', 'liza.garcia@ustp.edu.ph'),
(6, 7, 2, '2025006', 'Carlo Mendoza', '9222324256', 'carlo.mendoza@ustp.edu.ph'),
(7, 8, 3, '2025007', 'Grace Ramos', '9232425267', 'grace.ramos@ustp.edu.ph'),
(8, 9, 1, '2025008', 'Paul Lim', '9242526278', 'paul.lim@ustp.edu.ph'),
(9, 10, 1, '2025009', 'Nina Sandoval', '9252627123', 'nina.sandoval@ustp.edu.ph'),
(10, 11, 1, '2025010', 'Kevin Tan', '9262728654', 'kevin.tan@ustp.edu.ph');

-- 7. Students (each belongs to one course)
INSERT INTO student (student_id, account_id, course_id, student_number, student_name, year_level, contact_number) VALUES
(1, 12, 1, '2025304619', 'Niel Flores', 2, '9208645821'),
(2, 13, 1, '2025305121', 'Kent Alberca', 2, '9191674352'),
(3, 14, 1, '2025300867', 'Prince Garcia', 2, '9219840323'),
(4, 15, 1, '2025301932', 'Varren Plantas', 2, '9247840034'),
(5, 16, 1, '2025301815', 'Ryan Sabunod', 2, '9221257635'),
(6, 17, 1, '2025305022', 'Daniel Padilla', 2, '9279845626'),
(7, 18, 1, '2025307409', 'Joshua Garcia', 2, '9234675327'),
(8, 19, 2, '2025304336', 'Dwight Ramos', 2, '9269043178'),
(9, 20, 3, '2025307731', 'Gerald Anderson', 1, '9255437819'),
(10, 21, 1, '2025309003', 'Alden Richards', 2, '9290632110'),
(11, 22, 1, '2025309901', 'Clarissa Mae Morales', 2, NULL);

-- 8. Subjects offered by each course
INSERT INTO course_subject (course_subject_id, course_id, subject_id) VALUES
(1, 1, 1),
(2, 1, 2),
(3, 1, 3),
(4, 1, 4),
(5, 1, 5),
(6, 2, 6),
(7, 3, 7),
(8, 1, 8),
(9, 1, 9),
(10, 1, 10);

-- 9. Classes (term 1 = 2026-2027, 1st Semester)
INSERT INTO class_schedule (schedule_id, teacher_id, course_id, course_subject_id, term_id, section, meeting_days, start_time, end_time, room) VALUES
(1, 1, 1, 1, 1, 'IT2R2', 'Mon,Fri', '08:00:00', '10:00:00', 'Room 304'),
(2, 2, 1, 2, 1, 'IT2R1', 'Tue,Thu', '09:30:00', '11:00:00', 'Room 211'),
(3, 3, 1, 3, 1, 'IT2R3', 'Mon,Tue', '18:00:00', '19:30:00', 'Room 305'),
(4, 4, 1, 4, 1, 'IT2R4', 'Mon,Thu', '13:00:00', '14:30:00', 'Lab 1'),
(5, 5, 1, 5, 1, 'IT2R5', 'Sat', '14:00:00', '15:00:00', 'Lab 2'),
(6, 6, 2, 6, 1, 'IT2R6', 'Thu,Sat', '15:00:00', '16:30:00', 'Lab 3'),
(7, 7, 3, 7, 1, 'IT2R7', 'Mon', '15:00:00', '17:00:00', 'Room 102'),
(8, 8, 1, 8, 1, 'IT2R8', 'Tue,Thu', '08:00:00', '09:30:00', 'Room 210'),
(9, 9, 1, 9, 1, 'IT2R9', 'Mon,Fri', '10:00:00', '11:00:00', 'Room 301'),
(10, 10, 1, 10, 1, 'IT2R10', 'Tue,Thu', '11:00:00', '12:30:00', 'Room 108');

-- 10. Enrollments (a student may take several classes, all in their own course)
INSERT INTO enrollment (enrollment_id, student_id, schedule_id, course_id, enrollment_date, enrollment_status) VALUES
(1, 1, 1, 1, '2026-08-17', 'enrolled'),
(2, 2, 1, 1, '2026-08-17', 'enrolled'),
(3, 3, 2, 1, '2026-08-17', 'enrolled'),
(4, 3, 1, 1, '2026-08-17', 'enrolled'),
(5, 4, 2, 1, '2026-08-17', 'enrolled'),
(6, 4, 1, 1, '2026-08-17', 'enrolled'),
(7, 5, 3, 1, '2026-08-17', 'enrolled'),
(8, 5, 1, 1, '2026-08-17', 'enrolled'),
(9, 6, 4, 1, '2026-08-17', 'enrolled'),
(10, 7, 5, 1, '2026-08-17', 'enrolled'),
(11, 8, 6, 2, '2026-08-17', 'enrolled'),
(12, 9, 7, 3, '2026-08-17', 'enrolled'),
(13, 10, 8, 1, '2026-08-17', 'enrolled');

-- 11. Academic calendar
INSERT INTO holiday (holiday_id, holiday_date, name) VALUES
(1, '2026-11-01', 'All Saints’ Day'),
(2, '2026-11-30', 'Bonifacio Day'),
(3, '2026-12-25', 'Christmas Day');

-- 12. Class sessions for the week of 2026-09-28 (one per meeting day)
INSERT INTO class_session (session_id, schedule_id, session_date, status) VALUES
(1, 1, '2026-09-28', 'open'),
(2, 1, '2026-10-02', 'closed'),
(3, 2, '2026-09-29', 'closed'),
(4, 2, '2026-10-01', 'closed'),
(5, 3, '2026-09-28', 'open'),
(6, 3, '2026-09-29', 'closed'),
(7, 4, '2026-09-28', 'open'),
(8, 4, '2026-10-01', 'closed'),
(9, 5, '2026-10-03', 'closed'),
(10, 6, '2026-10-01', 'closed'),
(11, 6, '2026-10-03', 'closed'),
(12, 7, '2026-09-28', 'open'),
(13, 8, '2026-09-29', 'closed'),
(14, 8, '2026-10-01', 'closed'),
(15, 9, '2026-09-28', 'open'),
(16, 9, '2026-10-02', 'closed'),
(17, 10, '2026-09-29', 'closed'),
(18, 10, '2026-10-01', 'closed');

-- 13. Attendance (statuses follow the late/absent rules: late after 15 min, absent after 30 min)
INSERT INTO attendance (attendance_id, enrollment_id, session_id, time_in, status, remarks, recorded_by) VALUES
(1, 1, 1, '08:02:00', 'Present', NULL, 2),
(2, 2, 1, '08:18:00', 'Late', NULL, 2),
(3, 4, 1, '07:58:00', 'Present', NULL, 2),
(4, 6, 1, '08:00:00', 'Present', NULL, 2),
(5, 8, 1, '08:03:00', 'Present', NULL, 2),
(6, 1, 2, '07:55:00', 'Present', NULL, 2),
(7, 2, 2, '08:20:00', 'Late', NULL, 2),
(8, 4, 2, '07:59:00', 'Present', NULL, 2),
(9, 6, 2, NULL, 'Absent', 'Medical excuse', 2),
(10, 8, 2, '08:03:00', 'Present', NULL, 2),
(11, 3, 3, '09:01:00', 'Present', NULL, 3),
(12, 5, 3, '09:32:00', 'Present', NULL, 3),
(13, 7, 6, NULL, 'Absent', 'At the Clinic', 4),
(14, 9, 8, '13:20:00', 'Late', NULL, 5),
(15, 10, 9, '14:00:00', 'Present', NULL, 6),
(16, 11, 11, '14:58:00', 'Present', NULL, 7),
(17, 12, 12, '14:58:00', 'Present', NULL, 8),
(18, 13, 13, '08:20:00', 'Late', NULL, 9);

-- 14. A pending excuse request (Ryan was at the clinic)
INSERT INTO excuse_request (request_id, enrollment_id, session_id, request_type, reason, attachment_path, status) VALUES
(1, 7, 6, 'excuse', 'At the Clinic', 'uploads/clinic-slip.jpg', 'pending');

-- 15. Check the load
SELECT 'course' AS tbl, COUNT(*) AS n FROM course UNION ALL SELECT 'user_account', COUNT(*) FROM user_account
UNION ALL SELECT 'teacher', COUNT(*) FROM teacher UNION ALL SELECT 'student', COUNT(*) FROM student
UNION ALL SELECT 'class_schedule', COUNT(*) FROM class_schedule UNION ALL SELECT 'enrollment', COUNT(*) FROM enrollment
UNION ALL SELECT 'class_session', COUNT(*) FROM class_session UNION ALL SELECT 'attendance', COUNT(*) FROM attendance;
