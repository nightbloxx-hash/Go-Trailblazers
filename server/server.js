'use strict';
// Check In, Trailblazers! backend: Express + MySQL (go_trailblazers).
// Every permission rule is enforced HERE, on the server. The website only mirrors them for convenience.
require('dotenv').config();
const fs = require('fs'), path = require('path');
const express = require('express'), session = require('express-session');
const mysql = require('mysql2/promise'), bcrypt = require('bcryptjs');

const PORT = +process.env.PORT || 3000;
const LOCK_AFTER = 5, LOCK_MIN = +process.env.LOCK_MINUTES || 15;
const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const STATUS = ['Present', 'Late', 'Excused', 'Absent'];
const UPLOADS = path.join(__dirname, 'uploads');
fs.mkdirSync(UPLOADS, { recursive: true });
if (process.env.NODE_ENV === 'production' && !process.env.SESSION_SECRET) throw new Error('Set SESSION_SECRET in .env');

const pool = mysql.createPool({
  host: process.env.DB_HOST || 'localhost', port: +process.env.DB_PORT || 3306,
  user: process.env.DB_USER, password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME || 'go_trailblazers',
  waitForConnections: true, connectionLimit: 10, dateStrings: true
});
const Q = c => async (sql, p = []) => (await c.execute(sql, p))[0];
const q = Q(pool);
const get = async (c, sql, p) => (await Q(c)(sql, p))[0];
const one = (sql, p) => get(pool, sql, p);
async function tx(fn) {
  const c = await pool.getConnection();
  try { await c.beginTransaction(); const r = await fn(c); await c.commit(); return r; }
  catch (e) { await c.rollback(); throw e; } finally { c.release(); }
}
class HttpError extends Error { constructor(s, m) { super(m); this.status = s; } }
const bad = (m, s = 400) => { throw new HttpError(s, m); };
const wrap = fn => (req, res, next) => fn(req, res, next).catch(next);
const str = v => String(v == null ? '' : v).trim();
const audit = (c, uid, action, table, rec) =>
  Q(c || pool)('INSERT INTO audit_log (account_id, action, table_name, record_id) VALUES (?,?,?,?)', [uid, action, table, String(rec)]);

// ---------- helpers
const dayMask = l => l.reduce((m, d) => m | (1 << DAYS.indexOf(d)), 0);
function parseDays(s) {
  const l = str(s).split(',').map(x => x.trim()).filter(Boolean);
  if (!l.length || l.some(d => !DAYS.includes(d))) bad('Days must look like Mon,Fri.');
  return DAYS.filter(d => l.includes(d));
}
function parseTime(s) {
  const m = /^(\d{1,2}):(\d{2})\D+(\d{1,2}):(\d{2})$/.exec(str(s));
  if (!m) bad('Enter the time like 08:00\u201310:00.');
  const p = n => String(n).padStart(2, '0');
  const a = `${p(m[1])}:${m[2]}:00`, b = `${p(m[3])}:${m[4]}:00`;
  if (a >= b) bad('End time must be after the start time.');
  return [a, b];
}
const isDate = s => /^\d{4}-\d{2}-\d{2}$/.test(str(s)) && !isNaN(Date.parse(s));
async function ownsSchedule(c, u, schedule) {
  if (u.role === 'admin') return true;
  return !!(await get(c, 'SELECT 1 AS x FROM class_schedule WHERE schedule_id=? AND teacher_id=?', [schedule, u.teacherId]));
}
const upd = (c, table, key, id, m) => {
  const e = Object.entries(m).filter(([, v]) => v !== undefined && v !== null && v !== '' && v !== 0);
  if (!e.length) return null;
  return Q(c)(`UPDATE ${table} SET ${e.map(([k]) => k + '=?').join(',')} WHERE ${key}=?`, [...e.map(x => x[1]), id]);
};

async function putAttendance(c, u, { schedule, student, date, status, time, remarks }) {
  if (!(await ownsSchedule(c, u, +schedule))) bad('You can only record attendance for your own classes.', 403);
  if (!STATUS.includes(status)) bad('Choose a status.');
  const en = await get(c, `SELECT e.enrollment_id FROM enrollment e JOIN student s ON s.student_id=e.student_id
      WHERE e.schedule_id=? AND s.account_id=? AND e.enrollment_status='enrolled'`, [+schedule, +student]);
  if (!en) bad('That student isn\u2019t enrolled in this class.');
  const ss = await get(c, 'SELECT session_id, status FROM class_session WHERE schedule_id=? AND session_date=?', [+schedule, str(date)]);
  if (!ss || ss.status === 'cancelled') bad('There is no class session on that date for this class.');
  if (ss.status === 'closed' && u.role !== 'admin') bad('That session is closed. Ask an admin to change it.', 403);
  const t = status === 'Absent' ? null : (/^\d{2}:\d{2}/.test(str(time)) ? str(time).slice(0, 5) + ':00' : null);
  await Q(c)(`INSERT INTO attendance (enrollment_id, session_id, time_in, status, remarks, recorded_by) VALUES (?,?,?,?,?,?)
      ON DUPLICATE KEY UPDATE time_in=VALUES(time_in), status=VALUES(status), remarks=VALUES(remarks), recorded_by=VALUES(recorded_by)`,
    [en.enrollment_id, ss.session_id, t, status, str(remarks) || null, u.id]);
  const a = await get(c, 'SELECT attendance_id FROM attendance WHERE enrollment_id=? AND session_id=?', [en.enrollment_id, ss.session_id]);
  return { id: a.attendance_id, enrollment: en.enrollment_id, session: ss.session_id };
}

async function saveSchedule(c, b, id) {
  const t = await get(c, 'SELECT teacher_id, course_id FROM teacher WHERE account_id=?', [+b.teacher]);
  if (!t) bad('Choose a teacher.');
  const course = +b.course, subj = +b.subject;
  if (!course) bad('Choose a course.');
  if (!subj) bad('Choose a subject.');
  if (t.course_id !== course) bad('That teacher belongs to a different course.');
  const days = parseDays(b.day), [st, en] = parseTime(b.time), section = str(b.section), room = str(b.room);
  if (!section) bad('Section is required.');
  const term = await get(c, 'SELECT term_id FROM academic_term WHERE is_current=1 LIMIT 1');
  if (!term) bad('Set a current academic term first.');
  await Q(c)('INSERT IGNORE INTO course_subject (course_id, subject_id) VALUES (?,?)', [course, subj]);
  const cs = await get(c, 'SELECT course_subject_id FROM course_subject WHERE course_id=? AND subject_id=?', [course, subj]);
  const clash = await get(c, `SELECT cs.meeting_days, cs.start_time, cs.room, cs.teacher_id, t.teacher_name
      FROM class_schedule cs JOIN teacher t ON t.teacher_id=cs.teacher_id
      WHERE cs.term_id=? AND cs.schedule_id<>? AND cs.start_time<? AND ?<cs.end_time AND ((cs.meeting_days+0) & ?) <> 0
        AND (cs.teacher_id=? OR (cs.room IS NOT NULL AND cs.room=?)) LIMIT 1`,
    [term.term_id, id || 0, en, st, dayMask(days), t.teacher_id, room || '']);
  if (clash) bad((clash.teacher_id === t.teacher_id ? clash.teacher_name + ' already teaches' : clash.room + ' is already booked') +
    ' on ' + clash.meeting_days + ' at ' + clash.start_time.slice(0, 5) + '.');
  const vals = [t.teacher_id, course, cs.course_subject_id, term.term_id, section, days.join(','), st, en, room || null];
  if (id) {
    await Q(c)('UPDATE class_schedule SET teacher_id=?, course_id=?, course_subject_id=?, term_id=?, section=?, meeting_days=?, start_time=?, end_time=?, room=? WHERE schedule_id=?', [...vals, id]);
    return id;
  }
  return (await Q(c)('INSERT INTO class_schedule (teacher_id, course_id, course_subject_id, term_id, section, meeting_days, start_time, end_time, room) VALUES (?,?,?,?,?,?,?,?,?)', vals)).insertId;
}

// ---------- entities managed from the website (the key is the URL name: /api/<key>)
const ENT = {
  users: {
    table: 'user_account', roles: ['admin'],
    async create(c, b) {
      const name = str(b.name), username = str(b.username), role = b.role, pw = String(b.password || '');
      if (!name || !username) bad('Name and username are required.');
      if (username.length < 3) bad('Username must be at least 3 characters.');
      if (!['admin', 'teacher', 'student'].includes(role)) bad('Choose a role.');
      if (pw.length < 8) bad('The temporary password must be at least 8 characters.');
      const course = role === 'admin' ? null : +b.course;
      if (role !== 'admin' && !course) bad('Choose a course for teachers and students.');
      const r = await Q(c)('INSERT INTO user_account (username, password_hash, role, status, must_change_password) VALUES (?,?,?,?,1)',
        [username, await bcrypt.hash(pw, 10), role, b.status === 'inactive' ? 'inactive' : 'active']);
      const id = r.insertId, tail = String(Date.now()).slice(-7);
      if (role === 'admin') await Q(c)('INSERT INTO admin (account_id, admin_name) VALUES (?,?)', [id, name]);
      if (role === 'teacher') await Q(c)('INSERT INTO teacher (account_id, course_id, employee_number, teacher_name, email) VALUES (?,?,?,?,?)',
        [id, course, str(b.idno) || 'EMP-' + tail, name, str(b.email) || username + '@go-trailblazers.local']);
      if (role === 'student') await Q(c)('INSERT INTO student (account_id, course_id, student_number, student_name, year_level) VALUES (?,?,?,?,?)',
        [id, course, str(b.idno) || '2026' + tail.slice(-6), name, +b.year || 1]);
      return id;
    },
    async update(c, id, b) {
      const u = await get(c, 'SELECT * FROM user_account WHERE account_id=?', [id]);
      if (!u) bad('User not found.', 404);
      if (b.role && b.role !== u.role) bad('A role can\u2019t be changed. Deactivate this account and create a new one.');
      const sets = ['status=?'], p = [b.status === 'inactive' ? 'inactive' : 'active'];
      const un = str(b.username);
      if (un && un !== u.username) { if (un.length < 3) bad('Username must be at least 3 characters.'); sets.push('username=?'); p.push(un); }
      if (b.password) {
        if (String(b.password).length < 8) bad('The temporary password must be at least 8 characters.');
        sets.push('password_hash=?', 'must_change_password=1'); p.push(await bcrypt.hash(String(b.password), 10));
      }
      await Q(c)(`UPDATE user_account SET ${sets.join(',')} WHERE account_id=?`, [...p, id]);
      const name = str(b.name);
      if (u.role === 'admin') await upd(c, 'admin', 'account_id', id, { admin_name: name });
      if (u.role === 'teacher') await upd(c, 'teacher', 'account_id', id, { teacher_name: name, course_id: +b.course, employee_number: str(b.idno), email: str(b.email) });
      if (u.role === 'student') await upd(c, 'student', 'account_id', id, { student_name: name, course_id: +b.course, student_number: str(b.idno), year_level: +b.year });
    },
    async remove(c, id, b, u) {                       // users are deactivated, never deleted
      if (id === u.id) bad('You can\u2019t deactivate your own account.');
      await Q(c)("UPDATE user_account SET status='inactive' WHERE account_id=?", [id]);
    }
  },
  courses: {
    table: 'course', roles: ['admin'],
    async create(c, b) { if (!str(b.code) || !str(b.name)) bad('Code and name are required.'); return (await Q(c)('INSERT INTO course (course_code, course_name) VALUES (?,?)', [str(b.code), str(b.name)])).insertId; },
    async update(c, id, b) { await Q(c)('UPDATE course SET course_code=?, course_name=? WHERE course_id=?', [str(b.code), str(b.name), id]); },
    async remove(c, id) { await Q(c)('DELETE FROM course WHERE course_id=?', [id]); }
  },
  subjects: {
    table: 'subject', roles: ['admin'],
    async create(c, b) { if (!str(b.code) || !str(b.name)) bad('Code and name are required.'); return (await Q(c)('INSERT INTO subject (subject_code, subject_title, subject_type, units) VALUES (?,?,?,?)', [str(b.code), str(b.name), 'Lecture', +b.units || 3])).insertId; },
    async update(c, id, b) { await Q(c)('UPDATE subject SET subject_code=?, subject_title=?, units=? WHERE subject_id=?', [str(b.code), str(b.name), +b.units || 3, id]); },
    async remove(c, id) { await Q(c)('DELETE FROM subject WHERE subject_id=?', [id]); }
  },
  schedules: {
    table: 'class_schedule', roles: ['admin'],
    create: (c, b) => saveSchedule(c, b, 0),
    update: (c, id, b) => saveSchedule(c, b, id),
    async remove(c, id) { await Q(c)('DELETE FROM class_schedule WHERE schedule_id=?', [id]); }
  },
  enroll: {
    table: 'enrollment', roles: ['admin'],
    async create(c, b) {
      const s = await get(c, 'SELECT student_id, course_id FROM student WHERE account_id=?', [+b.student]);
      const cl = await get(c, 'SELECT schedule_id, course_id FROM class_schedule WHERE schedule_id=?', [+b.schedule]);
      if (!s || !cl) bad('Choose a student and a class.');
      if (s.course_id !== cl.course_id) bad('That student is in a different course than this class.');
      return (await Q(c)('INSERT INTO enrollment (student_id, schedule_id, course_id, enrollment_date, enrollment_status) VALUES (?,?,?,CURDATE(),?)',
        [s.student_id, cl.schedule_id, cl.course_id, b.status === 'dropped' ? 'dropped' : 'enrolled'])).insertId;
    },
    async update(c, id, b) { await Q(c)('UPDATE enrollment SET enrollment_status=? WHERE enrollment_id=?', [b.status === 'dropped' ? 'dropped' : 'enrolled', id]); },
    async remove(c, id) { await Q(c)('DELETE FROM enrollment WHERE enrollment_id=?', [id]); }
  },
  holidays: {
    table: 'holiday', roles: ['admin'],
    async create(c, b) { if (!isDate(b.date) || !str(b.name)) bad('Enter a date and a name.'); return (await Q(c)('INSERT INTO holiday (holiday_date, name) VALUES (?,?)', [str(b.date), str(b.name)])).insertId; },
    async update(c, id, b) { if (!isDate(b.date) || !str(b.name)) bad('Enter a date and a name.'); await Q(c)('UPDATE holiday SET holiday_date=?, name=? WHERE holiday_id=?', [str(b.date), str(b.name), id]); },
    async remove(c, id) { await Q(c)('DELETE FROM holiday WHERE holiday_id=?', [id]); }
  },
  sessions: {
    table: 'class_session', roles: ['admin', 'teacher'],
    async create(c, b, u) {
      if (!(await ownsSchedule(c, u, +b.schedule))) bad('You can only manage sessions of your own classes.', 403);
      if (!isDate(b.date)) bad('Enter a valid date.');
      return (await Q(c)('INSERT INTO class_session (schedule_id, session_date, status) VALUES (?,?,?)',
        [+b.schedule, str(b.date), ['open', 'closed', 'cancelled'].includes(b.status) ? b.status : 'open'])).insertId;
    },
    async update(c, id, b, u) {
      const s = await get(c, 'SELECT schedule_id FROM class_session WHERE session_id=?', [id]);
      if (!s) bad('Session not found.', 404);
      if (!(await ownsSchedule(c, u, s.schedule_id))) bad('You can only manage sessions of your own classes.', 403);
      if (!isDate(b.date)) bad('Enter a valid date.');
      await Q(c)('UPDATE class_session SET session_date=?, status=? WHERE session_id=?', [str(b.date), ['open', 'closed', 'cancelled'].includes(b.status) ? b.status : 'open', id]);
    },
    async remove(c, id, b, u) {
      const s = await get(c, 'SELECT schedule_id FROM class_session WHERE session_id=?', [id]);
      if (!s) bad('Session not found.', 404);
      if (!(await ownsSchedule(c, u, s.schedule_id))) bad('You can only manage sessions of your own classes.', 403);
      if (await get(c, 'SELECT 1 AS x FROM attendance WHERE session_id=? LIMIT 1', [id])) bad('This session has attendance records. Cancel it instead of deleting it.');
      await Q(c)('DELETE FROM class_session WHERE session_id=?', [id]);
    }
  },
  att: {
    table: 'attendance', roles: ['admin', 'teacher'],
    async create(c, b, u) { return (await putAttendance(c, u, b)).id; },
    async update(c, id, b, u) {
      const old = await get(c, 'SELECT a.enrollment_id, a.session_id, ss.schedule_id, ss.status FROM attendance a JOIN class_session ss ON ss.session_id=a.session_id WHERE a.attendance_id=?', [id]);
      if (!old) bad('Record not found.', 404);
      if (!(await ownsSchedule(c, u, old.schedule_id))) bad('You can only change records of your own classes.', 403);
      if (old.status === 'closed' && u.role !== 'admin') bad('That session is closed. Ask an admin to change it.', 403);
      const t = await putAttendance(c, u, b);
      if (t.enrollment !== old.enrollment_id || t.session !== old.session_id) await Q(c)('DELETE FROM attendance WHERE attendance_id=?', [id]);
    },
    async remove(c, id, b, u) {
      const old = await get(c, 'SELECT ss.schedule_id, ss.status FROM attendance a JOIN class_session ss ON ss.session_id=a.session_id WHERE a.attendance_id=?', [id]);
      if (!old) bad('Record not found.', 404);
      if (!(await ownsSchedule(c, u, old.schedule_id))) bad('You can only change records of your own classes.', 403);
      if (old.status === 'closed' && u.role !== 'admin') bad('That session is closed. Ask an admin to change it.', 403);
      await Q(c)('DELETE FROM attendance WHERE attendance_id=?', [id]);
    }
  }
};

// ---------- app + security
const app = express();
app.disable('x-powered-by');
app.use(express.json({ limit: '1mb' }));
app.use((req, res, next) => {
  res.set({ 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer' });
  if (req.method !== 'GET' && req.get('origin')) {                       // basic CSRF guard (plus SameSite=strict cookie)
    try { if (new URL(req.get('origin')).host !== req.get('host')) return res.status(403).json({ error: 'Blocked request origin.' }); } catch (e) { return res.status(403).json({ error: 'Blocked request origin.' }); }
  }
  next();
});
app.use(session({
  name: 'gt.sid', secret: process.env.SESSION_SECRET || 'dev-only-change-me', resave: false, saveUninitialized: false, rolling: true,
  cookie: { httpOnly: true, sameSite: 'strict', secure: process.env.NODE_ENV === 'production', maxAge: 15 * 60 * 1000 }   // 15 minutes idle
}));
app.use(express.static(path.join(__dirname, '..', 'web')));

const auth = (req, res, next) => req.session.user ? next() : res.status(401).json({ error: 'Please sign in.' });
const roles = (...r) => (req, res, next) => r.includes(req.session.user.role) ? next() : res.status(403).json({ error: 'Access denied.' });
const OPEN = ['/api/me/password', '/api/logout', '/api/bootstrap', '/api/me'];
app.use('/api', (req, res, next) => {                                    // admin-given passwords must be changed first
  if (req.session.user && req.session.user.must && !OPEN.includes(req.originalUrl.split('?')[0]) && req.path !== '/login')
    return res.status(403).json({ error: 'Change your password first.' });
  next();
});

const DUMMY = bcrypt.hashSync('not-a-real-password', 10);
async function sessionUser(u) {
  const s = { id: u.account_id, role: u.role, must: !!u.must_change_password };
  if (u.role === 'teacher') { const t = await one('SELECT teacher_id, course_id FROM teacher WHERE account_id=?', [u.account_id]); s.teacherId = t.teacher_id; s.course = t.course_id; }
  if (u.role === 'student') { const t = await one('SELECT student_id, course_id FROM student WHERE account_id=?', [u.account_id]); s.studentId = t.student_id; s.course = t.course_id; }
  return s;
}

app.post('/api/login', wrap(async (req, res) => {
  const username = str(req.body.username), password = String(req.body.password || ''), role = str(req.body.role);
  if (!username || !password) bad('Enter your username and password.');
  const u = await one('SELECT *, (locked_until IS NOT NULL AND locked_until > NOW()) AS is_locked FROM user_account WHERE username=?', [username]);
  if (u && u.is_locked) bad('Too many failed attempts. Try again later.', 429);
  const ok = await bcrypt.compare(password, u ? u.password_hash : DUMMY);
  if (!u || !ok) {
    if (u) {
      const f = u.failed_logins + 1;
      if (f >= LOCK_AFTER) await q('UPDATE user_account SET failed_logins=0, locked_until=DATE_ADD(NOW(), INTERVAL ? MINUTE) WHERE account_id=?', [LOCK_MIN, u.account_id]);
      else await q('UPDATE user_account SET failed_logins=? WHERE account_id=?', [f, u.account_id]);
    }
    bad('Incorrect username or password.', 401);
  }
  if (u.role !== role) bad(`This account isn\u2019t registered as ${role}.`, 403);
  if (u.status !== 'active') bad('This account is inactive. Contact an administrator.', 403);
  await q('UPDATE user_account SET failed_logins=0, locked_until=NULL, last_login_at=NOW() WHERE account_id=?', [u.account_id]);
  await new Promise((resolve, reject) => req.session.regenerate(e => e ? reject(e) : resolve()));
  req.session.user = await sessionUser(u);
  await audit(null, u.account_id, 'login', 'session', u.account_id);
  res.json({ ok: true });
}));
app.post('/api/logout', (req, res) => req.session.destroy(() => { res.clearCookie('gt.sid'); res.json({ ok: true }); }));

// ---------- everything the signed-in user is allowed to see, in the website's data shape
app.get('/api/bootstrap', auth, wrap(async (req, res) => {
  const me = req.session.user, A = me.role === 'admin', T = me.role === 'teacher';
  const csW = A ? ['1=1', []] : T ? ['cs.teacher_id=?', [me.teacherId]] : ['cs.schedule_id IN (SELECT schedule_id FROM enrollment WHERE student_id=?)', [me.studentId]];
  const enW = A ? ['1=1', []] : T ? ['cs.teacher_id=?', [me.teacherId]] : ['e.student_id=?', [me.studentId]];
  const usW = A ? ['1=1', []] : T ? ['(ua.account_id=? OR (ua.role=\'student\' AND s.course_id=?))', [me.id, me.course]]
    : ['(ua.account_id=? OR t.teacher_id IN (SELECT cs.teacher_id FROM class_schedule cs JOIN enrollment e ON e.schedule_id=cs.schedule_id WHERE e.student_id=?))', [me.id, me.studentId]];
  const users = (await q(`SELECT ua.account_id AS id, COALESCE(a.admin_name, t.teacher_name, s.student_name) AS name, ua.username, ua.role, ua.status,
        COALESCE(t.course_id, s.course_id, 0) AS course, (ua.photo_path IS NOT NULL) AS hasphoto, (ua.photo_consent_at IS NOT NULL) AS consent
      FROM user_account ua LEFT JOIN admin a ON a.account_id=ua.account_id LEFT JOIN teacher t ON t.account_id=ua.account_id
      LEFT JOIN student s ON s.account_id=ua.account_id WHERE ${usW[0]} ORDER BY name`, usW[1]))
    .map(r => ({ id: r.id, name: r.name, username: r.username, role: r.role, status: r.status, course: r.course, consent: !!r.consent,
      photo: r.hasphoto ? `/api/photo/${r.id}?v=${Date.now()}` : '' }));
  const data = {
    users,
    courses: await q('SELECT course_id AS id, course_code AS code, course_name AS name FROM course ORDER BY course_id'),
    subjects: await q('SELECT subject_id AS id, subject_code AS code, subject_title AS name, units FROM subject ORDER BY subject_id'),
    schedules: await q(`SELECT cs.schedule_id AS id, t.account_id AS teacher, csu.subject_id AS subject, cs.course_id AS course, cs.section,
        cs.meeting_days AS \`day\`, CONCAT(TIME_FORMAT(cs.start_time,'%H:%i'), '\u2013', TIME_FORMAT(cs.end_time,'%H:%i')) AS \`time\`, COALESCE(cs.room,'') AS room
      FROM class_schedule cs JOIN teacher t ON t.teacher_id=cs.teacher_id JOIN course_subject csu ON csu.course_subject_id=cs.course_subject_id
      WHERE ${csW[0]} ORDER BY cs.schedule_id`, csW[1]),
    enroll: await q(`SELECT e.enrollment_id AS id, s.account_id AS student, e.schedule_id AS schedule, e.enrollment_status AS status
      FROM enrollment e JOIN student s ON s.student_id=e.student_id JOIN class_schedule cs ON cs.schedule_id=e.schedule_id
      WHERE ${enW[0]} ORDER BY e.enrollment_id`, enW[1]),
    att: await q(`SELECT a.attendance_id AS id, ss.schedule_id AS schedule, s.account_id AS student, ss.session_date AS \`date\`, a.status,
        COALESCE(a.remarks,'') AS remarks, COALESCE(TIME_FORMAT(a.time_in,'%H:%i'),'') AS \`time\`
      FROM attendance a JOIN enrollment e ON e.enrollment_id=a.enrollment_id JOIN student s ON s.student_id=e.student_id
      JOIN class_session ss ON ss.session_id=a.session_id JOIN class_schedule cs ON cs.schedule_id=ss.schedule_id
      WHERE ${enW[0]} ORDER BY ss.session_date, a.attendance_id`, enW[1]),
    sessions: await q(`SELECT ss.session_id AS id, ss.schedule_id AS schedule, ss.session_date AS \`date\`, ss.status
      FROM class_session ss JOIN class_schedule cs ON cs.schedule_id=ss.schedule_id WHERE ${csW[0]} ORDER BY ss.session_date, ss.session_id`, csW[1]),
    holidays: await q('SELECT holiday_id AS id, holiday_date AS `date`, name FROM holiday ORDER BY holiday_date'),
    excuses: await q(`SELECT r.request_id AS id, r.request_type AS type, s.account_id AS student, ss.schedule_id AS schedule, ss.session_date AS \`date\`,
        r.reason AS note, COALESCE(SUBSTRING_INDEX(r.attachment_path,'/',-1),'') AS file, r.status
      FROM excuse_request r JOIN enrollment e ON e.enrollment_id=r.enrollment_id JOIN student s ON s.student_id=e.student_id
      JOIN class_session ss ON ss.session_id=r.session_id JOIN class_schedule cs ON cs.schedule_id=ss.schedule_id
      WHERE ${enW[0]} ORDER BY r.request_id`, enW[1]),
    audit: A ? await q(`SELECT l.log_id AS id, l.logged_at AS \`time\`, COALESCE(a.admin_name, t.teacher_name, s.student_name) AS \`user\`, l.action,
        l.table_name AS \`table\`, l.record_id AS rec
      FROM audit_log l LEFT JOIN admin a ON a.account_id=l.account_id LEFT JOIN teacher t ON t.account_id=l.account_id LEFT JOIN student s ON s.account_id=l.account_id
      ORDER BY l.log_id DESC LIMIT 200`) : []
  };
  const rules = { late: 15, absent: 30 };
  for (const r of await q('SELECT setting_key AS k, setting_value AS v FROM user_setting WHERE account_id=?', [me.id])) {
    if (r.k === 'late_after_minutes') rules.late = +r.v; if (r.k === 'absent_after_minutes') rules.absent = +r.v;
  }
  res.json({ me: { id: me.id, role: me.role, must: me.must, rules }, data });
}));

// ---------- generic management endpoints
for (const k of Object.keys(ENT)) {
  const E = ENT[k], g = roles(...E.roles);
  app.post('/api/' + k, auth, g, wrap(async (req, res) => {
    const u = req.session.user, id = await tx(c => E.create(c, req.body, u));
    await audit(null, u.id, 'create', E.table, id); res.json({ id });
  }));
  app.put('/api/' + k + '/:id', auth, g, wrap(async (req, res) => {
    const u = req.session.user, id = +req.params.id;
    await tx(c => E.update(c, id, req.body, u)); await audit(null, u.id, 'update', E.table, id); res.json({ ok: true });
  }));
  app.delete('/api/' + k + '/:id', auth, g, wrap(async (req, res) => {
    const u = req.session.user, id = +req.params.id;
    await tx(c => E.remove(c, id, req.body, u)); await audit(null, u.id, k === 'users' ? 'update' : 'delete', E.table, id); res.json({ ok: true });
  }));
}

// ---------- attendance actions (teacher or admin)
app.post('/api/attendance/bulk', auth, roles('admin', 'teacher'), wrap(async (req, res) => {
  const u = req.session.user, rows = Array.isArray(req.body.rows) ? req.body.rows : [];
  if (!rows.length) bad('Nothing to save.');
  await tx(async c => { for (const r of rows) await putAttendance(c, u, { schedule: req.body.schedule, date: req.body.date, ...r }); });
  await audit(null, u.id, 'update', 'attendance', `${req.body.schedule} \u00b7 ${req.body.date}`);
  res.json({ saved: rows.length });
}));
app.post('/api/sessions/close', auth, roles('admin', 'teacher'), wrap(async (req, res) => {
  const u = req.session.user, sch = +req.body.schedule, date = str(req.body.date);
  await tx(async c => {
    if (!(await ownsSchedule(c, u, sch))) bad('You can only close sessions of your own classes.', 403);
    const ss = await get(c, 'SELECT session_id, status FROM class_session WHERE schedule_id=? AND session_date=?', [sch, date]);
    if (!ss || ss.status !== 'open') bad('Only open sessions can be closed.');
    await Q(c)(`INSERT IGNORE INTO attendance (enrollment_id, session_id, status, remarks, recorded_by)
        SELECT e.enrollment_id, ?, 'Absent', 'No check-in', ? FROM enrollment e WHERE e.schedule_id=? AND e.enrollment_status='enrolled'`, [ss.session_id, u.id, sch]);
    await Q(c)("UPDATE class_session SET status='closed' WHERE session_id=?", [ss.session_id]);
  });
  await audit(null, u.id, 'update', 'class_session', `${sch} \u00b7 ${date} closed`);
  res.json({ ok: true });
}));
app.post('/api/sessions/generate', auth, roles('admin', 'teacher'), wrap(async (req, res) => {
  const u = req.session.user, sch = +req.body.schedule, from = str(req.body.from), to = str(req.body.to);
  if (!isDate(from) || !isDate(to) || from > to) bad('Choose a class and a valid date range.');
  const out = await tx(async c => {
    if (!(await ownsSchedule(c, u, sch))) bad('You can only generate sessions for your own classes.', 403);
    const cs = await get(c, 'SELECT (meeting_days+0) AS mask FROM class_schedule WHERE schedule_id=?', [sch]);
    if (!cs) bad('Class not found.', 404);
    const hol = new Set((await Q(c)('SELECT holiday_date FROM holiday')).map(r => r.holiday_date));
    const have = new Set((await Q(c)('SELECT session_date FROM class_session WHERE schedule_id=?', [sch])).map(r => r.session_date));
    let created = 0, skipped = 0, n = 0;
    for (let d = Date.parse(from); d <= Date.parse(to) && n++ < 400; d += 864e5) {
      const dt = new Date(d), idx = (dt.getUTCDay() + 6) % 7;
      if (idx > 5 || !(cs.mask & (1 << idx))) continue;
      const ds = dt.toISOString().slice(0, 10);
      if (hol.has(ds) || have.has(ds)) { skipped++; continue; }
      await Q(c)("INSERT INTO class_session (schedule_id, session_date, status) VALUES (?,?,'open')", [sch, ds]); created++;
    }
    return { created, skipped };
  });
  await audit(null, u.id, 'create', 'class_session', `${sch} x${out.created}`);
  res.json(out);
}));

// ---------- bulk import (admin)
app.post('/api/import/:kind', auth, roles('admin'), wrap(async (req, res) => {
  const kind = req.params.kind;
  if (!['users', 'enroll'].includes(kind)) bad('Unknown import.', 404);
  let ok = 0; const badLines = [];
  const lines = String(req.body.text || '').split(/\r?\n/);
  for (let i = 0; i < lines.length && i < 500; i++) {
    const l = lines[i].trim(); if (!l) continue;
    const c = l.split(',').map(x => x.trim());
    try {
      await tx(async conn => {
        if (kind === 'users') {
          if (c.length < 5) bad('needs 5 columns');
          const co = await get(conn, 'SELECT course_id FROM course WHERE course_code=?', [c[4].toUpperCase()]);
          if (c[3] !== 'admin' && !co) bad('unknown course');
          await ENT.users.create(conn, { name: c[0], username: c[1], password: c[2], role: c[3], course: co ? co.course_id : 0 });
        } else {
          if (c.length < 3) bad('needs 3 columns');
          const st = await get(conn, "SELECT account_id FROM user_account WHERE username=? AND role='student'", [c[0]]);
          const sh = await get(conn, `SELECT cs.schedule_id FROM class_schedule cs JOIN course_subject csu ON csu.course_subject_id=cs.course_subject_id
              JOIN subject sub ON sub.subject_id=csu.subject_id WHERE sub.subject_code=? AND cs.section=?`, [c[1], c[2]]);
          if (!st) bad('student not found'); if (!sh) bad('class not found');
          await ENT.enroll.create(conn, { student: st.account_id, schedule: sh.schedule_id });
        }
      });
      ok++;
    } catch (e) { badLines.push('Line ' + (i + 1) + ': ' + (e instanceof HttpError ? e.message : e.code === 'ER_DUP_ENTRY' ? 'already exists' : e.code === 'ER_NO_REFERENCED_ROW_2' ? 'different course' : 'could not be saved')); }
  }
  await audit(null, req.session.user.id, 'import', kind, `x${ok}`);
  res.json({ ok, bad: badLines });
}));

// ---------- excuse / dispute requests
app.post('/api/requests', auth, roles('student'), wrap(async (req, res) => {
  const me = req.session.user, b = req.body, type = b.type, note = str(b.note);
  if (!['excuse', 'dispute'].includes(type) || !+b.schedule || !isDate(b.date) || note.length < 5) bad('Choose a class and date, and give a reason of at least 5 characters.');
  const rec = await one(`SELECT a.status, a.enrollment_id, a.session_id FROM attendance a JOIN enrollment e ON e.enrollment_id=a.enrollment_id
      JOIN class_session ss ON ss.session_id=a.session_id WHERE e.student_id=? AND ss.schedule_id=? AND ss.session_date=?`, [me.studentId, +b.schedule, str(b.date)]);
  if (!rec) bad('There is no attendance record for you on that date.');
  if (type === 'excuse' && rec.status !== 'Absent') bad('You can only excuse a date you were marked absent.');
  if (type === 'dispute' && rec.status === 'Present') bad('That record already shows Present.');
  if (await one("SELECT 1 AS x FROM excuse_request WHERE enrollment_id=? AND session_id=? AND status='pending'", [rec.enrollment_id, rec.session_id])) bad('You already have a pending request for that date.');
  const file = str(b.file).replace(/[^\w.\- ]/g, '_').slice(0, 100);
  await q('INSERT INTO excuse_request (enrollment_id, session_id, request_type, reason, attachment_path) VALUES (?,?,?,?,?)',
    [rec.enrollment_id, rec.session_id, type, note.slice(0, 500), file ? 'uploads/' + file : null]);
  await audit(null, me.id, 'create', 'excuse_request', `${b.schedule} \u00b7 ${b.date}`);
  res.json({ ok: true });
}));
app.put('/api/requests/:id', auth, roles('admin', 'teacher'), wrap(async (req, res) => {
  const u = req.session.user, id = +req.params.id, st = req.body.status;
  if (!['approved', 'rejected'].includes(st)) bad('Choose approve or reject.');
  await tx(async c => {
    const r = await get(c, `SELECT r.*, ss.schedule_id FROM excuse_request r JOIN class_session ss ON ss.session_id=r.session_id WHERE r.request_id=?`, [id]);
    if (!r) bad('Request not found.', 404);
    if (r.status !== 'pending') bad('That request was already decided.');
    if (!(await ownsSchedule(c, u, r.schedule_id))) bad('You can only decide requests for your own classes.', 403);
    await Q(c)('UPDATE excuse_request SET status=?, decided_by=?, decided_at=NOW() WHERE request_id=?', [st, u.id, id]);
    if (st === 'approved') {
      const dispute = r.request_type === 'dispute';
      await Q(c)('UPDATE attendance SET status=?, time_in=IF(?, time_in, NULL), remarks=? WHERE enrollment_id=? AND session_id=?',
        [dispute ? 'Present' : 'Excused', dispute ? 1 : 0, ((dispute ? 'Corrected after dispute: ' : 'Excused: ') + r.reason).slice(0, 255), r.enrollment_id, r.session_id]);
    }
  });
  await audit(null, u.id, 'decision', 'excuse_request', `${id} ${st}`);
  res.json({ ok: true });
}));

// ---------- own profile, password, photo, time rules
app.get('/api/me', auth, (req, res) => res.json({ id: req.session.user.id, role: req.session.user.role }));
app.put('/api/me', auth, wrap(async (req, res) => {
  const me = req.session.user, name = str(req.body.name), un = str(req.body.username);
  if (!name || !un) bad('Name and username are required.');
  if (un.length < 3) bad('Username must be at least 3 characters.');
  const u = await one('SELECT username, password_hash FROM user_account WHERE account_id=?', [me.id]);
  if (un !== u.username) {
    if (!(await bcrypt.compare(String(req.body.currentPassword || ''), u.password_hash))) bad('Enter your current password to change your username.');
    if (await one('SELECT 1 AS x FROM user_account WHERE username=? AND account_id<>?', [un, me.id])) bad('That username is already taken.');
  }
  await tx(async c => {
    await Q(c)('UPDATE user_account SET username=? WHERE account_id=?', [un, me.id]);
    const t = { admin: ['admin', 'admin_name'], teacher: ['teacher', 'teacher_name'], student: ['student', 'student_name'] }[me.role];
    await Q(c)(`UPDATE ${t[0]} SET ${t[1]}=? WHERE account_id=?`, [name, me.id]);
  });
  if (un !== u.username) await audit(null, me.id, 'username_change', 'user_account', me.id);
  res.json({ ok: true });
}));
app.put('/api/me/password', auth, wrap(async (req, res) => {
  const me = req.session.user, cur = String(req.body.current || ''), nw = String(req.body.next || '');
  const u = await one('SELECT password_hash FROM user_account WHERE account_id=?', [me.id]);
  if (!(await bcrypt.compare(cur, u.password_hash))) bad('Current password is incorrect.');
  if (nw.length < 8) bad('New password must be at least 8 characters.');
  if (nw === cur) bad('New password must be different from the current one.');
  await q('UPDATE user_account SET password_hash=?, must_change_password=0, password_changed_at=NOW() WHERE account_id=?', [await bcrypt.hash(nw, 10), me.id]);
  me.must = false;
  await audit(null, me.id, 'password_change', 'user_account', me.id);
  res.json({ ok: true });
}));
app.put('/api/me/settings', auth, wrap(async (req, res) => {
  const late = Math.min(Math.max(+req.body.late || 15, 0), 120), absent = Math.min(Math.max(+req.body.absent || 30, 0), 240);
  const id = req.session.user.id;
  for (const [k, v] of [['late_after_minutes', late], ['absent_after_minutes', absent]])
    await q('INSERT INTO user_setting (account_id, setting_key, setting_value) VALUES (?,?,?) ON DUPLICATE KEY UPDATE setting_value=VALUES(setting_value)', [id, k, String(v)]);
  res.json({ ok: true });
}));
app.put('/api/me/photo', auth, wrap(async (req, res) => {
  const m = /^data:image\/jpeg;base64,([A-Za-z0-9+/=]+)$/.exec(String(req.body.image || ''));
  if (!m) bad('Send a JPEG image.');
  if (!req.body.consent) bad('Please accept the photo notice first.');
  const buf = Buffer.from(m[1], 'base64');
  if (buf.length > 500 * 1024) bad('That image is too large.');
  if (buf[0] !== 0xFF || buf[1] !== 0xD8) bad('That file is not a JPEG.');
  const f = `${req.session.user.id}.jpg`;
  fs.writeFileSync(path.join(UPLOADS, f), buf);
  await q('UPDATE user_account SET photo_path=?, photo_consent_at=COALESCE(photo_consent_at, NOW()) WHERE account_id=?', ['uploads/' + f, req.session.user.id]);
  res.json({ ok: true });
}));
app.delete('/api/me/photo', auth, wrap(async (req, res) => {
  fs.rmSync(path.join(UPLOADS, `${req.session.user.id}.jpg`), { force: true });
  await q('UPDATE user_account SET photo_path=NULL WHERE account_id=?', [req.session.user.id]);
  res.json({ ok: true });
}));
app.get('/api/photo/:id', auth, wrap(async (req, res) => {
  const id = +req.params.id, me = req.session.user;
  const t = await one(`SELECT ua.photo_path, COALESCE(t.course_id, s.course_id) AS course FROM user_account ua
      LEFT JOIN teacher t ON t.account_id=ua.account_id LEFT JOIN student s ON s.account_id=ua.account_id WHERE ua.account_id=?`, [id]);
  if (!t || !t.photo_path) return res.status(404).end();
  if (!(id === me.id || me.role === 'admin' || (t.course && t.course === me.course))) return res.status(403).end();
  res.set('Cache-Control', 'private, max-age=300');
  res.sendFile(path.join(UPLOADS, path.basename(t.photo_path)));
}));

// ---------- errors
app.use('/api', (req, res) => res.status(404).json({ error: 'Not found.' }));
app.use((err, req, res, next) => {
  if (err instanceof HttpError) return res.status(err.status).json({ error: err.message });
  if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'Bad request.' });
  const map = {
    ER_DUP_ENTRY: 'That record already exists (duplicate value).',
    ER_NO_REFERENCED_ROW_2: 'That combination isn\u2019t allowed (different course or a missing record).',
    ER_ROW_IS_REFERENCED_2: 'This record is still used elsewhere. Deactivate it instead.',
    ER_CHECK_CONSTRAINT_VIOLATED: 'A value breaks a database rule.'
  };
  if (map[err.code]) return res.status(409).json({ error: map[err.code] });
  console.error(err);
  res.status(500).json({ error: 'Something went wrong on the server.' });
});

app.listen(PORT, () => console.log(`Check In, Trailblazers! running on http://localhost:${PORT}`));
