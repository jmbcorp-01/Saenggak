import { AuroraRepository } from '../services/repository.js';

/** Retention promised in the privacy policy, and suspensions whose time is up. Runs every hour. */
export const CLEANUP_SQL = [
  // A suspension for a set time ends by itself; the log names no admin.
  `WITH lifted AS (
     UPDATE users SET suspended_at = NULL, suspended_reason = NULL, suspended_until = NULL
     WHERE suspended_until IS NOT NULL AND suspended_until <= now()
     RETURNING id
   )
   INSERT INTO admin_actions (admin_id, action, target_id, note)
   SELECT '00000000-0000-0000-0000-000000000000', 'unsuspend', id, '기간 만료' FROM lifted`,
  // Only the last hour matters for the write limit.
  `DELETE FROM write_log WHERE at < now() - interval '1 day'`,
  // The activity risk score looks back one hour.
  `DELETE FROM action_log WHERE at < now() - interval '1 day'`,
  // Repeat 공감 and follows are held back for a day.
  `DELETE FROM push_sent WHERE at < now() - interval '1 day'`,
  `DELETE FROM admin_actions WHERE at < now() - interval '1 year'`,
  `DELETE FROM reports WHERE resolved_at < now() - interval '1 year'`,
];

class Cleaner extends AuroraRepository {
  async run(): Promise<void> {
    for (const sql of CLEANUP_SQL) await this.query(sql);
  }
}

export async function handler(): Promise<{ ok: true }> {
  await new Cleaner().run();
  return { ok: true };
}
