'use strict';
// Gives the demo accounts real bcrypt passwords. Run once after database/02_seed_data_and_inserts.sql:  npm run seed:passwords
// It only touches accounts whose password is still the '!...' placeholder, so it never overwrites a real password.
require('dotenv').config();
const mysql = require('mysql2/promise'), bcrypt = require('bcryptjs');
(async () => {
  const db = await mysql.createConnection({ host: process.env.DB_HOST || 'localhost', port: +process.env.DB_PORT || 3306,
    user: process.env.DB_USER, password: process.env.DB_PASSWORD, database: process.env.DB_NAME || 'go_trailblazers' });
  const demo = { admin: 'admin123', teacher: 'teacher123', student: 'student123' };
  for (const role of Object.keys(demo)) {
    const [r] = await db.execute("UPDATE user_account SET password_hash=?, must_change_password=0 WHERE role=? AND password_hash LIKE '!%'",
      [await bcrypt.hash(demo[role], 10), role]);
    console.log(role.padEnd(8), r.affectedRows, 'account(s) updated');
  }
  await db.end();
})().catch(e => { console.error('Could not set the demo passwords:', e.message); process.exit(1); });
